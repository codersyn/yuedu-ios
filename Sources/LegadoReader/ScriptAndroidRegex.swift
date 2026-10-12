/*
 * Copyright (C) 2014 The Android Open Source Project
 * Copyright (c) 1999, 2021, Oracle and/or its affiliates. All rights reserved.
 * Copyright (c) 1999, 2020, Oracle and/or its affiliates. All rights reserved.
 * SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
 * Modified 2026-10-08: bounded JSC / UTF-16 adaptation of Pattern / Matcher.
 * The Classpath exception is retained. See Vendor/AndroidRegex for full terms.
 */
import Foundation
import JavaScriptCore
import CAndroidRegex

/// Private per-VM handles. Text never crosses the Swift String / JSON bridge.
enum ScriptAndroidRegex {
    private final class Session {
        let pointer: OpaquePointer?
        init() { pointer = yr_create() }
        deinit { yr_destroy(pointer) }
    }

    static func install(in context: JSContext, failure: @escaping (String) -> Void) {
        let session = Session()
        let block: @convention(block) (JSValue) -> JSValue? = { [weak context] arguments in
            guard let context else { return nil }
            func invalid() -> JSValue? {
                context.exception = JSValue(newErrorFromMessage: "正则私有接口参数无效", in: context)
                return nil
            }
            guard arguments.isArray, let operation = arguments.atIndex(0), operation.isNumber else { return invalid() }
            guard let pointer = session.pointer else {
                failure("固定 Android 正则内核初始化或版本校验失败")
                return nil
            }
            func number(_ index: Int) -> Int32? {
                guard let value = arguments.atIndex(index), value.isNumber else { return nil }
                let n = value.toDouble()
                guard n.isFinite, n.rounded(.towardZero) == n, n >= Double(Int32.min), n <= Double(Int32.max) else { return nil }
                return Int32(n)
            }
            func text(_ index: Int, _ body: (UnsafePointer<UInt16>?, Int32) -> YRResult) -> YRResult? {
                guard let value = arguments.atIndex(index), value.isString,
                      let raw = JSValueToStringCopy(context.jsGlobalContextRef, value.jsValueRef, nil) else { return nil }
                defer { JSStringRelease(raw) }
                let length = JSStringGetLength(raw)
                guard length <= Int(Int32.max) else { return nil }
                return body(JSStringGetCharactersPtr(raw), Int32(length))
            }
            let reply: YRResult?
            switch number(0) {
            case 0:
                guard let flags = number(2) else { return invalid() }
                reply = text(1) { yr_compile(pointer, $0, $1, flags) }
            case 1:
                guard let id = number(1) else { return invalid() }
                reply = text(2) { yr_matcher(pointer, id, $0, $1) }
            case 2:
                guard let id = number(1), let action = number(2), let a = number(3), let b = number(4) else { return invalid() }
                reply = yr_action(pointer, id, action, a, b)
            case 3:
                guard let id = number(1) else { return invalid() }
                reply = text(2) { yr_group_name(pointer, id, $0, $1) }
            case 4:
                guard let id = number(1) else { return invalid() }
                yr_release(pointer, id)
                return JSValue(int32: 0, in: context)
            default: return invalid()
            }
            guard let reply else { return invalid() }
            if reply.kind == 3 {
                failure("Android 正则超过模式结构、原生分配、匹配或累计资源限制")
                return nil
            }
            let rawContext = context.jsGlobalContextRef!
            guard let description = JSStringCreateWithUTF8CString(yr_description(reply.status)) else { return nil }
            defer { JSStringRelease(description) }
            var values: [JSValueRef?] = [
                JSValueMakeNumber(rawContext, Double(reply.kind)),
                JSValueMakeNumber(rawContext, Double(reply.status)),
                JSValueMakeNumber(rawContext, Double(reply.value)),
                JSValueMakeNumber(rawContext, Double(reply.index)),
                JSValueMakeString(rawContext, description)
            ]
            var exception: JSValueRef?
            // NSArray conversion creates an empty JS array, then sets properties without
            // checking failed allocation / pending termination. Build it atomically instead.
            let array = JSObjectMakeArray(rawContext, values.count, &values, &exception)
            if let exception {
                context.exception = JSValue(jsValueRef: exception, in: context)
                return nil
            }
            guard let array else {
                failure("Android 正则返回数组分配失败")
                return nil
            }
            return JSValue(jsValueRef: array, in: context)
        }
        context.setObject(block, forKeyedSubscript: "__androidRegex" as NSString)
    }

    static let javascript = #"""
      var AndroidRegex=__androidRegex,regexPatterns=new WeakMap(),regexMatchers=new WeakMap();
      delete globalThis.__androidRegex;
      function regexError(type,message,details){
        var error=new Error(message),name=type.indexOf('.')<0?'java.lang.'+type:type;
        var cls={getName:function(){return JavaString(name);}};
        var javaException={getClass:function(){return cls;},getMessage:function(){return JavaString(message);},toString:function(){return JavaString(name+': '+message);}};
        if(details){javaException.getPattern=function(){return JavaString(details.pattern);};javaException.getIndex=function(){return details.index;};javaException.getDescription=function(){return JavaString(message);};}
        Object.defineProperty(error,'javaException',{value:javaException});throw error;
      }
      function regexText(value){if(value===null)regexError('NullPointerException','正则字符串不能为 null');return stringText(value);}
      function regexConversion(){var error=new Error('Java 正则没有匹配的参数转换');error.name='InternalError';throw error;}
      function regexSequence(value){if(value===null)regexError('NullPointerException','input is null');if(typeof value!=='string'&&!strings.has(value))regexConversion();return stringText(value);}
      function regexInt(value){try{return rhinoInt(value);}catch(error){regexConversion();}}
      function regexCall(args,pattern){
        var r=AndroidRegex(args);
        if(!r)unsupported('Android 正则原生接口失败');
        if(r[0]===1)regexError('java.util.regex.PatternSyntaxException',r[4],{pattern:pattern,index:r[3]});
        if(r[0]!==0)regexError('IllegalArgumentException',r[4]);
        return r[2];
      }
      function regexArity(actual,min,max){if(actual<min||actual>max)throw new Error('Java 正则没有匹配的重载');}
      function regexQuote(text){text=regexText(text);stringCost(text.length);return '\\Q'+text.split('\\E').join('\\E\\\\E\\Q')+'\\E';}
      function regexCompile(pattern,flags){
        pattern=regexText(pattern);flags=rhinoInt(flags);stringCost(pattern.length);
        if((flags&~127)!==0||(flags&128)!==0)regexError('IllegalArgumentException','不支持的正则标志');
        var compiled=(flags&16)?regexQuote(pattern):pattern;
        var id=regexCall([0,compiled,flags&47],compiled),object;
        var methods={pattern:function(){regexArity(arguments.length,0,0);return JavaString(pattern);},
          flags:function(){regexArity(arguments.length,0,0);return flags;},
          toString:function(){regexArity(arguments.length,0,0);return JavaString(pattern);},
          matcher:function(input){regexArity(arguments.length,1,1);return regexMatcher(object,input);},
          split:function(input,limit){regexArity(arguments.length,1,2);var original=input;input=regexSequence(input);return stringFastSplit(input,pattern,arguments.length===2?rhinoInt(limit):0,function(a,b){return a===0&&b===input.length&&strings.has(original)?original:stringResult(input.substring(a,b));},object);}};
        javaObject(methods,'Pattern');object=regexObject(methods,'Pattern');javaObjectAdd(object);regexPatterns.set(object,{id:id,text:pattern,flags:flags});return object;
      }
      function regexObject(methods,type){return new NativeProxy(methods,{get:function(target,key){
        if(key===Symbol.toPrimitive)return function(){return NativeString(target.toString());};
        if(key===Symbol.toStringTag)return 'JavaObject';if(key in target)return target[key];
        if(typeof key==='symbol'||key==='then'||key==='toJSON'||key==='__html')return undefined;
        unsupported('java.util.regex.'+type+'.'+key);
      },set:function(){throw new Error('Java 正则对象不能定义成员');},defineProperty:function(){throw new Error('Java 正则对象不能定义成员');},setPrototypeOf:function(){throw new Error('Java 正则对象不能修改原型');}});}
      function regexMatcher(pattern,input){
        var p=regexPatterns.get(pattern);if(!p)throw new Error('需要 Pattern');
        var original=input,text=regexSequence(input),id=regexCall([1,p.id,text]);
        var matched=false,object;
        function action(op,a,b){return regexCall([2,id,op,a===undefined?0:a,b===undefined?0:b]);}
        function check(){if(!matched)regexError('IllegalStateException','No successful match so far');}
        function groupIndex(group){
          if(typeof group==='string'||strings.has(group)){group=regexText(group);var n=regexCall([3,id,group]);if(n<0)regexError('IllegalArgumentException','No group with name '+group);return n;}
          if(group===null)regexError('NullPointerException','group name is null');
          var n=rhinoInt(group);if(n<0||n>action(6))regexError('IndexOutOfBoundsException','No group '+n);return n;
        }
        function offsets(group){check();var n=groupIndex(group);return [action(4,n),action(5,n)];}
        function reset(value,supplied){
          if(supplied){var next=regexSequence(value),anchoring=action(14),transparent=action(15),nextId=regexCall([1,p.id,next]);AndroidRegex([4,id]);id=nextId;text=next;original=value;action(12,anchoring);action(13,transparent);}
          else action(16);
          matched=false;return object;
        }
        function snapshot(){
          check();var count=action(6),savedText=text,bounds=[];stringCost(savedText.length+(count+1)*2);
          if(++regexSnapshots>4096)unsupported('MatchResult 快照对象超过累计限制');
          for(var i=0;i<=count;i++)bounds.push([action(4,i),action(5,i)]);
          function index(value){var n=regexInt(value);if(n<0||n>count)regexError('IndexOutOfBoundsException','No group '+n);return n;}
          return regexObject({
            groupCount:function(){regexArity(arguments.length,0,0);return count;},
            start:function(group){regexArity(arguments.length,0,1);return bounds[arguments.length?index(group):0][0];},
            end:function(group){regexArity(arguments.length,0,1);return bounds[arguments.length?index(group):0][1];},
            group:function(group){regexArity(arguments.length,0,1);var b=bounds[arguments.length?index(group):0];return b[0]<0||b[1]<0?null:stringResult(savedText.substring(b[0],b[1]));},
            toString:function(){unsupported('java.util.regex.MatchResult.toString 的对象身份');}
          },'MatchResult');
        }
        function replacement(value,first){
          if(first&&value===null)regexError('NullPointerException','replacement is null');
          reset();if(!(matched=!!action(2)))return strings.has(original)?original:JavaString(text);
          value=regexText(value);stringCost(value.length);
          var pieces=[],units=0,last=0;
          function append(part){if(units+part.length>4194304)unsupported('String 正则替换输出超过 UTF-16 限制');units+=part.length;stringCost(part.length);pieces.push(part);}
          do{
            var begin=action(4,0),end=action(5,0);append(text.substring(last,begin));
            append(regexExpand(value,function(group){var bounds=offsets(group);return bounds[0]<0?'':text.substring(bounds[0],bounds[1]);},action(6)));
            last=end;if(first)break;
          }while(matched=!!action(2));
          append(text.substring(last));return stringResult(pieces.join(''));
        }
        var methods={pattern:function(){regexArity(arguments.length,0,0);return pattern;},
          toMatchResult:function(){regexArity(arguments.length,0,0);return snapshot();},
          usePattern:function(next){regexArity(arguments.length,1,1);if(next===null)regexError('IllegalArgumentException','Pattern cannot be null');var nextPattern=regexPatterns.get(next);if(!nextPattern)regexConversion();var start=action(8),end=action(9),anchoring=action(14),transparent=action(15),nextId=regexCall([1,nextPattern.id,text]);AndroidRegex([4,id]);id=nextId;p=nextPattern;pattern=next;action(7,start,end);action(12,anchoring);action(13,transparent);matched=false;return object;},
          matches:function(){regexArity(arguments.length,0,0);matched=!!action(0);return matched;},
          lookingAt:function(){regexArity(arguments.length,0,0);matched=!!action(1);return matched;},
          find:function(start){regexArity(arguments.length,0,1);if(arguments.length){start=rhinoInt(start);if(start<0||start>text.length)regexError('IndexOutOfBoundsException','Illegal start index');reset();matched=!!action(3,start);}else matched=!!action(2);return matched;},
          group:function(group){regexArity(arguments.length,0,1);var bounds=offsets(arguments.length?group:0);return bounds[0]<0?null:stringResult(text.substring(bounds[0],bounds[1]));},
          start:function(group){regexArity(arguments.length,0,1);return offsets(arguments.length?group:0)[0];},
          end:function(group){regexArity(arguments.length,0,1);return offsets(arguments.length?group:0)[1];},
          groupCount:function(){regexArity(arguments.length,0,0);return action(6);},
          region:function(start,end){regexArity(arguments.length,2,2);start=rhinoInt(start);end=rhinoInt(end);if(start<0||end<start||end>text.length)regexError('IndexOutOfBoundsException','Invalid region');action(7,start,end);matched=false;return object;},
          regionStart:function(){regexArity(arguments.length,0,0);return action(8);},regionEnd:function(){regexArity(arguments.length,0,0);return action(9);},
          hitEnd:function(){regexArity(arguments.length,0,0);return !!action(10);},requireEnd:function(){regexArity(arguments.length,0,0);return !!action(11);},
          useAnchoringBounds:function(value){regexArity(arguments.length,1,1);action(12,value?1:0);return object;},useTransparentBounds:function(value){regexArity(arguments.length,1,1);action(13,value?1:0);return object;},
          hasAnchoringBounds:function(){regexArity(arguments.length,0,0);return !!action(14);},hasTransparentBounds:function(){regexArity(arguments.length,0,0);return !!action(15);},
          reset:function(value){regexArity(arguments.length,0,1);return reset(value,arguments.length===1);},
          replaceAll:function(value){regexArity(arguments.length,1,1);return replacement(value,false);},replaceFirst:function(value){regexArity(arguments.length,1,1);return replacement(value,true);},
          toString:function(){regexArity(arguments.length,0,0);return stringResult('java.util.regex.Matcher[pattern='+p.text+' region='+action(8)+','+action(9)+' lastmatch='+(matched?text.substring(action(4,0),action(5,0)):'')+']');}};
        javaObject(methods,'Matcher');object=regexObject(methods,'Matcher');javaObjectAdd(object);regexMatchers.set(object,function(){AndroidRegex([4,id]);});return object;
      }
      function regexExpand(template,group,count){
        var parts=[],length=0;
        function append(text){if(length+text.length>4194304)unsupported('String 正则模板展开超过 UTF-16 限制');length+=text.length;parts.push(text);}
        for(var i=0;i<template.length;i++){
          var c=template.charAt(i);
          if(c==='\\'){if(++i===template.length)regexError('IllegalArgumentException','character to be escaped is missing');append(template.charAt(i));}
          else if(c==='$'){
            if(++i===template.length)regexError('IllegalArgumentException','group index is missing');
            c=template.charAt(i);var ref;
            if(c==='{'){
              var start=++i;while(i<template.length&&/[A-Za-z0-9]/.test(template.charAt(i)))i++;
              ref=template.substring(start,i);if(!ref.length||template.charAt(i)!=='}'||/^[0-9]/.test(ref))regexError('IllegalArgumentException','Invalid named capturing group');
            }else{
              if(c<'0'||c>'9')regexError('IllegalArgumentException','Illegal group reference');
              ref=c.charCodeAt(0)-48;
              while(i+1<template.length){var digit=template.charCodeAt(i+1)-48;if(digit<0||digit>9||ref*10+digit>count)break;ref=ref*10+digit;i++;}
            }
            append(group(ref));
          }else append(c);
        }
        return parts.join('');
      }
      function regexSplit(text,pattern,limit,range){
        var p=regexPatterns.get(pattern),index=0,list=[],matcher=regexMatcher(pattern,text);
        try{
          while(matcher.find()){
            var start=matcher.start(),end=matcher.end();
            if(limit<=0||list.length<limit-1){
              if(index===0&&start===0&&end===0)continue;
              if(list.length>=1048576)unsupported('String 正则 split 结果过多');list.push([index,start]);index=end;
            }else if(list.length===limit-1){list.push([index,text.length]);index=end;}
          }
          if(index===0){arrayReserve(1);return stringArray([range(0,text.length)]);}
          if(limit<=0||list.length<limit)list.push([index,text.length]);
          if(limit===0)while(list.length&&list[list.length-1][0]===list[list.length-1][1])list.pop();
          arrayReserve(list.length);return stringArray(list.map(function(bounds){return range(bounds[0],bounds[1]);}));
        }finally{regexMatchers.get(matcher)();}
      }
      function stringRegex(value,pattern,replacement,first){
        var matchOnly=arguments.length===2,p=regexCompile(pattern,0),m=regexMatcher(p,value);
        try{return matchOnly?m.matches():(first?m.replaceFirst(replacement):m.replaceAll(replacement));}
        finally{regexMatchers.get(m)();AndroidRegex([4,regexPatterns.get(p).id]);}
      }
      var Pattern={compile:function(pattern,flags){regexArity(arguments.length,1,2);return regexCompile(pattern,arguments.length===2?flags:0);},
        matches:function(pattern,input){regexArity(arguments.length,2,2);return stringRegex(input,pattern);},quote:function(text){regexArity(arguments.length,1,1);return JavaString(regexQuote(text));},
        UNIX_LINES:1,CASE_INSENSITIVE:2,COMMENTS:4,MULTILINE:8,LITERAL:16,DOTALL:32,UNICODE_CASE:64,CANON_EQ:128,UNICODE_CHARACTER_CLASS:256};
      var Matcher={quoteReplacement:function(text){regexArity(arguments.length,1,1);var original=text;text=regexText(text);stringCost(text.length);if(text.indexOf('\\')<0&&text.indexOf('$')<0&&strings.has(original))return original;return JavaString(text.replace(/[\\$]/g,'\\$&'));}};
      var regexSnapshots=0;
    """#
}
