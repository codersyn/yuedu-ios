/*
 * Copyright (C) 2010 The Android Open Source Project
 * SPDX-License-Identifier: Apache-2.0
 * Licensed under the Apache License, Version 2.0.
 * Modified 2026-10-08: private ICU C bridge with per-VM resource bounds.
 * Android error descriptions are retained; see Vendor/AndroidRegex/Apache-2.0.txt.
 */
#include "AndroidRegex.h"
#include <unicode/uregex.h>
#include <unicode/uclean.h>
#include <unicode/uversion.h>
#include <unicode/unorm2.h>
#include <unicode/ucnv.h>
#include <unicode/ucnv_err.h>
#include <unicode/ucnv_cb.h>
#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <memory>
#include <mutex>
#include <unordered_map>
#include <vector>

namespace {
constexpr int32_t maxPattern = 8192, maxInput = 4194304, maxObjects = 4096;
constexpr uint64_t maxWork = 67108864, maxAllocation = 67108864;
struct Handle {
    URegularExpression *regex;
    std::vector<UChar> input;
    bool matcher;
    explicit Handle(URegularExpression *r, bool m): regex(r), matcher(m) {}
    ~Handle() { uregex_close(regex); }
};
struct Budget {
    uint64_t allocated = 0;
    bool exhausted = false;
};
thread_local Budget *activeBudget = nullptr;
bool reserve(size_t size) {
    if (!activeBudget) return true;
    if (size > 33554432 || size > maxAllocation - activeBudget->allocated) {
        activeBudget->exhausted = true; return false;
    }
    activeBudget->allocated += size; return true;
}
void *U_CALLCONV boundedMalloc(const void *, size_t n) { return reserve(n) ? std::malloc(n) : nullptr; }
void *U_CALLCONV boundedRealloc(const void *, void *p, size_t n) { return reserve(n) ? std::realloc(p,n) : nullptr; }
void U_CALLCONV boundedFree(const void *, void *p) { std::free(p); }
struct AllocationScope {
    Budget *previous;
    explicit AllocationScope(Budget &b): previous(activeBudget) { activeBudget = &b; }
    ~AllocationScope() { activeBudget = previous; }
};
bool initialize() {
    static std::once_flag once;
    static bool okay = false;
    std::call_once(once, [] {
        UErrorCode error = U_ZERO_ERROR;
        u_setMemoryFunctions(nullptr, boundedMalloc, boundedRealloc, boundedFree, &error);
        u_init(&error);
        UVersionInfo version, unicode;
        u_getVersion(version); u_getUnicodeVersion(unicode);
        okay = U_SUCCESS(error) && version[0] == 76 && version[1] == 1 && unicode[0] == 16;
    });
    return okay;
}
YRResult result(UErrorCode status, int32_t value = 0, int32_t index = -1, bool syntax = false) {
    int32_t kind = 0;
    if (U_FAILURE(status)) {
        if (status == U_MEMORY_ALLOCATION_ERROR || status == U_REGEX_TIME_OUT ||
            status == U_REGEX_STACK_OVERFLOW || status == U_REGEX_STOPPED_BY_CALLER ||
            status == U_REGEX_INTERNAL_ERROR) kind = 3;
        else kind = syntax ? 1 : 2;
    }
    return {kind, static_cast<int32_t>(status), value, index};
}
YRResult boundary() { return {3, U_REGEX_STOPPED_BY_CALLER, 0, -1}; }
void U_CALLCONV replaceHTTPByte(const void *, UConverterToUnicodeArgs *args, const char *, int32_t,
                              UConverterCallbackReason reason, UErrorCode *error) {
    if(reason<=UCNV_IRREGULAR) {
        const UChar replacement=0xfffd;
        *error=U_ZERO_ERROR;
        ucnv_cbToUWriteUChars(args,&replacement,1,0,error);
    }
}
}

struct YRSession {
    Budget budget;
    std::unordered_map<int32_t,std::unique_ptr<Handle>> objects;
    int32_t next = 1, created = 0, calls = 0;
    uint64_t work = 0;
    std::chrono::steady_clock::time_point deadline, operationStart;
    std::chrono::steady_clock::duration nativeTime{};
    bool charge(uint64_t amount) {
        if (budget.exhausted || ++calls > 65536 || amount > maxWork - work) {
            budget.exhausted = true; return false;
        }
        work += amount;
        operationStart = std::chrono::steady_clock::now();
        auto remaining = std::chrono::milliseconds(500) - nativeTime;
        if (remaining <= std::chrono::steady_clock::duration::zero()) { budget.exhausted=true; return false; }
        deadline = operationStart + std::min(std::chrono::steady_clock::duration(std::chrono::milliseconds(100)),remaining);
        return true;
    }
    YRResult finish(YRResult r) {
        auto now=std::chrono::steady_clock::now();
        nativeTime += now-operationStart;
        if(now>=deadline || nativeTime>=std::chrono::milliseconds(500) || budget.exhausted) {
            budget.exhausted=true; return boundary();
        }
        return r;
    }
    Handle *get(int32_t id) {
        auto found = objects.find(id); return found == objects.end() ? nullptr : found->second.get();
    }
    YRResult add(std::unique_ptr<Handle> h) {
        if (created >= maxObjects) return boundary();
        const int32_t id = next++; created++; objects.emplace(id,std::move(h));
        return result(U_ZERO_ERROR,id);
    }
};
namespace {
UBool U_CALLCONV matchProgress(const void *context, int32_t) {
    auto *s = static_cast<YRSession *>(const_cast<void *>(context));
    return !s->budget.exhausted && std::chrono::steady_clock::now() < s->deadline;
}
UBool U_CALLCONV findProgress(const void *context, int64_t) { return matchProgress(context,0); }
void limits(YRSession *s, URegularExpression *r, UErrorCode &error) {
    uregex_setStackLimit(r,1048576,&error);
    uregex_setTimeLimit(r,100,&error);
    uregex_setMatchCallback(r,matchProgress,s,&error);
    uregex_setFindProgressCallback(r,findProgress,s,&error);
}
}
YRSession *yr_create() { return initialize() ? new (std::nothrow) YRSession : nullptr; }
void yr_destroy(YRSession *s) { delete s; }
YRResult yr_compile(YRSession *s, const uint16_t *text, int32_t length, int32_t flags) try {
    if (!s || length < 0 || (!text && length)) return result(U_ILLEGAL_ARGUMENT_ERROR);
    if (length > maxPattern || s->created >= maxObjects || !s->charge(length)) return boundary();
    // ICU compilation is not callback-driven. Bound nested syntax before entering its parser.
    // Counting all delimiters is deliberately conservative, including quoted / escaped ones.
    int depth = 0;
    for (int32_t i=0;i<length;i++) {
        if (text[i]=='(' || text[i]=='[') { if (++depth > 128) return boundary(); }
        else if (text[i]==')' || text[i]==']') { if (depth>0) --depth; }
    }
    AllocationScope scope(s->budget);
    UErrorCode error=U_ZERO_ERROR;
    UParseError parse{}; parse.offset=-1;
    // The C API rejects a zero-length pattern before reaching RegexPattern::compile.
    // An empty non-capturing group has exactly the empty Android pattern's semantics.
    const UChar emptyPattern[]={u'(',u'?',u':',u')'};
    auto *r=uregex_open(length ? reinterpret_cast<const UChar *>(text) : emptyPattern,length ? length : 4,flags|UREGEX_ERROR_ON_UNKNOWN_ESCAPES,&parse,&error);
    if (U_FAILURE(error) || !r) { if(r)uregex_close(r); return s->finish(result(error,0,parse.offset,true)); }
    auto h=std::unique_ptr<Handle>(new (std::nothrow) Handle(r,false));
    if(!h) { uregex_close(r); return boundary(); }
    if(uregex_groupCount(r,&error)>256 || s->budget.exhausted) return boundary();
    if(U_FAILURE(error)) return s->finish(result(error));
    return s->finish(s->add(std::move(h)));
} catch (const std::bad_alloc &) { if(s)s->budget.exhausted=true; return boundary(); }
YRResult yr_matcher(YRSession *s, int32_t id, const uint16_t *input, int32_t length) try {
    if (!s || length<0 || (!input && length)) return result(U_ILLEGAL_ARGUMENT_ERROR);
    Handle *pattern=s->get(id);
    if(!pattern || pattern->matcher) return result(U_ILLEGAL_ARGUMENT_ERROR);
    if(length>maxInput || s->created>=maxObjects || !s->charge(length)) return boundary();
    AllocationScope scope(s->budget);
    if(!reserve(static_cast<size_t>(length+1)*sizeof(UChar)))return boundary();
    UErrorCode error=U_ZERO_ERROR;
    auto *r=uregex_clone(pattern->regex,&error);
    if(U_FAILURE(error)||!r) return s->finish(result(error));
    auto h=std::unique_ptr<Handle>(new (std::nothrow) Handle(r,true));
    if(!h) { uregex_close(r); return boundary(); }
    if(length)h->input.assign(input,input+length);
    h->input.push_back(0); // ICU retains this raw UTF-16 until matcher destruction.
    uregex_setText(r,h->input.data(),length,&error); limits(s,r,error);
    if(U_FAILURE(error))return s->finish(result(error));
    return s->finish(s->add(std::move(h)));
} catch (const std::bad_alloc &) { if(s)s->budget.exhausted=true; return boundary(); }
YRResult yr_action(YRSession *s, int32_t id, int32_t op, int32_t a, int32_t b) {
    if(!s)return result(U_ILLEGAL_ARGUMENT_ERROR);
    auto *h=s->get(id); if(!h)return result(U_ILLEGAL_ARGUMENT_ERROR);
    const bool matching=op>=0&&op<=3;
    if(!s->charge(matching ? h->input.size() : 1))return boundary();
    AllocationScope scope(s->budget);
    UErrorCode error=U_ZERO_ERROR;
    int32_t value=0;
    if(!h->matcher && op!=6) return result(U_ILLEGAL_ARGUMENT_ERROR);
    switch(op) {
      case 0: value=uregex_matches(h->regex,-1,&error); break;
      case 1: value=uregex_lookingAt(h->regex,-1,&error); break;
      case 2: value=uregex_findNext(h->regex,&error); break;
      case 3: value=uregex_find(h->regex,a,&error); break;
      case 4: value=uregex_start(h->regex,a,&error); break;
      case 5: value=uregex_end(h->regex,a,&error); break;
      case 6: value=uregex_groupCount(h->regex,&error); break;
      case 7: uregex_setRegion(h->regex,a,b,&error); break;
      case 8: value=uregex_regionStart(h->regex,&error); break;
      case 9: value=uregex_regionEnd(h->regex,&error); break;
      case 10: value=uregex_hitEnd(h->regex,&error); break;
      case 11: value=uregex_requireEnd(h->regex,&error); break;
      case 12: uregex_useAnchoringBounds(h->regex,a!=0,&error); break;
      case 13: uregex_useTransparentBounds(h->regex,a!=0,&error); break;
      case 14: value=uregex_hasAnchoringBounds(h->regex,&error); break;
      case 15: value=uregex_hasTransparentBounds(h->regex,&error); break;
      case 16: uregex_reset(h->regex,0,&error); uregex_setRegion(h->regex,0,static_cast<int32_t>(h->input.size()-1),&error); break;
      default: return result(U_ILLEGAL_ARGUMENT_ERROR);
    }
    return s->finish(result(error,value));
}
YRResult yr_group_name(YRSession *s, int32_t id, const uint16_t *name, int32_t length) {
    if(!s || length<0 || (!name && length))return result(U_ILLEGAL_ARGUMENT_ERROR);
    auto *h=s->get(id);if(!h)return result(U_ILLEGAL_ARGUMENT_ERROR);
    if(length>maxPattern || !s->charge(length))return boundary();
    AllocationScope scope(s->budget);
    UErrorCode error=U_ZERO_ERROR;
    int32_t group=uregex_groupNumberFromName(h->regex,reinterpret_cast<const UChar *>(name),length,&error);
    return s->finish(result(error,group));
}
void yr_release(YRSession *s,int32_t id) { if(s)s->objects.erase(id); }
YRResult yr_normalize(int32_t form, const uint16_t *input, int32_t length, uint16_t *output, int32_t capacity) {
    if(form<0 || form>3 || length<0 || capacity<0 || (!input && length) || (!output && capacity))return result(U_ILLEGAL_ARGUMENT_ERROR);
    if(length>maxInput || capacity>maxInput || !initialize())return boundary();
    Budget budget;
    AllocationScope scope(budget);
    UErrorCode error=U_ZERO_ERROR;
    const UNormalizer2 *normalizer=nullptr;
    switch(form) {
      case 0:normalizer=unorm2_getNFCInstance(&error);break;
      case 1:normalizer=unorm2_getNFDInstance(&error);break;
      case 2:normalizer=unorm2_getNFKCInstance(&error);break;
      case 3:normalizer=unorm2_getNFKDInstance(&error);break;
    }
    if(U_FAILURE(error) || !normalizer)return result(error==U_ZERO_ERROR?U_INTERNAL_PROGRAM_ERROR:error);
    const UChar empty=0;
    int32_t needed=unorm2_normalize(normalizer,input?reinterpret_cast<const UChar *>(input):&empty,length,
        reinterpret_cast<UChar *>(output),capacity,&error);
    if(budget.exhausted || needed>maxInput)return boundary();
    if(capacity==0 && error==U_BUFFER_OVERFLOW_ERROR)error=U_ZERO_ERROR;
    return result(error,needed);
}
YRResult yr_decode_http(const char *charset, const uint8_t *input, int32_t length, uint16_t *output, int32_t capacity) {
    constexpr int32_t maximum = 33554432;
    if(!charset || length<0 || capacity<0 || (!input && length) || (!output && capacity))return result(U_ILLEGAL_ARGUMENT_ERROR);
    if(length>maximum || capacity>maximum || !initialize())return boundary();
    Budget budget;
    AllocationScope scope(budget);
    UErrorCode error=U_ZERO_ERROR;
    UConverter *converter=ucnv_open(charset,&error);
    if(U_FAILURE(error) || !converter)return result(error==U_ZERO_ERROR?U_INTERNAL_PROGRAM_ERROR:error);
    ucnv_setToUCallBack(converter,replaceHTTPByte,nullptr,nullptr,nullptr,&error);
    int32_t needed=0;
    if(U_SUCCESS(error))needed=ucnv_toUChars(converter,reinterpret_cast<UChar *>(output),capacity,
        input?reinterpret_cast<const char *>(input):"",length,&error);
    ucnv_close(converter);
    if(budget.exhausted || needed>maximum)return boundary();
    if(capacity==0 && error==U_BUFFER_OVERFLOW_ERROR)error=U_ZERO_ERROR;
    return result(error,needed);
}
const char *yr_description(int32_t code) {
    switch(static_cast<UErrorCode>(code)) {
      case U_REGEX_MISMATCHED_PAREN:return "Incorrectly nested parentheses in regexp pattern";
      case U_REGEX_BAD_ESCAPE_SEQUENCE:return "Unrecognized backslash escape sequence in pattern";
      case U_REGEX_PROPERTY_SYNTAX:return "Incorrect Unicode property";
      case U_REGEX_RULE_SYNTAX:return "Syntax error in regexp pattern";
      case U_REGEX_BAD_INTERVAL:return "Error in {min,max} interval";
      case U_REGEX_MAX_LT_MIN:return "In {min,max}, max is less than min";
      case U_REGEX_LOOK_BEHIND_LIMIT:return "Look-behind pattern matches must have a bounded maximum length";
      case U_REGEX_INVALID_BACK_REF:return "Back-reference to a non-existent capture group";
      case U_REGEX_MISSING_CLOSE_BRACKET:return "Missing closing bracket in character class";
      case U_REGEX_INVALID_RANGE:return "In a character range [x-y], x is greater than y";
      case U_REGEX_NUMBER_TOO_BIG:return "Decimal number is too large";
      case U_REGEX_UNIMPLEMENTED:return "Use of unimplemented feature";
      case U_REGEX_INVALID_FLAG:return "Invalid value for match mode flags";
      case U_REGEX_SET_CONTAINS_STRING:return "Regular expressions cannot have UnicodeSets containing strings";
      case U_REGEX_OCTAL_TOO_BIG:return "Octal character constants must be <= 0377.";
      default:return u_errorName(static_cast<UErrorCode>(code));
    }
}
