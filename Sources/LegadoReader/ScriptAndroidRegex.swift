import Foundation
import JavaScriptCore

/// Pure Swift NSRegularExpression bridge for Java Pattern / Matcher and String regex methods.
/// Uses Apple's built-in system ICU regex engine with per-VM resource and time bounds.
enum ScriptAndroidRegex {
    private final class Session {
        final class PatternEntry {
            let pattern: String
            let options: NSRegularExpression.Options
            let regex: NSRegularExpression
            let groupNames: [String: Int]
            private var cachedFullMatch: NSRegularExpression?

            init(pattern: String, options: NSRegularExpression.Options, regex: NSRegularExpression, groupNames: [String: Int]) {
                self.pattern = pattern
                self.options = options
                self.regex = regex
                self.groupNames = groupNames
            }

            func fullMatchRegex() -> NSRegularExpression {
                if let cached = cachedFullMatch { return cached }
                let effective = pattern.isEmpty ? "(?:)" : pattern
                let anchored = options.contains(.ignoreMetacharacters)
                    ? "\\A\\Q" + pattern.replacingOccurrences(of: "\\E", with: "\\E\\\\E\\Q") + "\\E\\z"
                    : "\\A(?:" + effective + (options.contains(.allowCommentsAndWhitespace) ? "\n" : "") + ")\\z"
                var fullOpts = options
                fullOpts.remove(.ignoreMetacharacters)
                let compiled = (try? NSRegularExpression(pattern: anchored, options: fullOpts)) ?? regex
                cachedFullMatch = compiled
                return compiled
            }
        }

        final class MatcherEntry {
            var pattern: PatternEntry
            let text: NSString
            var region: NSRange
            var cursor: Int
            var lastRanges: [NSRange]?
            var anchoringBounds = true
            var transparentBounds = false
            var hitEnd = false
            var requireEnd = false

            init(pattern: PatternEntry, text: NSString) {
                self.pattern = pattern
                self.text = text
                self.region = NSRange(location: 0, length: text.length)
                self.cursor = 0
            }

            func record(_ match: NSTextCheckingResult?, offset: Int = 0) {
                guard let match else { lastRanges = nil; return }
                var ranges: [NSRange] = []
                ranges.reserveCapacity(match.numberOfRanges)
                for i in 0..<match.numberOfRanges {
                    let r = match.range(at: i)
                    if r.location == NSNotFound { ranges.append(r) }
                    else { ranges.append(NSRange(location: r.location + offset, length: r.length)) }
                }
                lastRanges = ranges
            }
        }

        private let maxPattern = 8192
        private let maxInput = 4_194_304
        private let maxObjects = 4096
        private let maxWork: UInt64 = 67_108_864
        private let maxAllocation: UInt64 = 67_108_864
        private let maxCalls = 65536
        private var nextID: Int32 = 1
        private var created = 0
        private var calls = 0
        private var work: UInt64 = 0
        private var allocated: UInt64 = 0
        private var nativeTime: TimeInterval = 0
        private var exhausted = false
        private var patterns: [Int32: PatternEntry] = [:]
        private var matchers: [Int32: MatcherEntry] = [:]

        struct Reply {
            let kind: Int32      // 0 = ok, 1 = syntax error, 2 = argument error, 3 = resource boundary
            let status: Int32
            let value: Int32
            let index: Int32
            let message: String
        }

        private func ok(_ value: Int32 = 0) -> Reply { Reply(kind: 0, status: 0, value: value, index: -1, message: "") }
        private func syntax(_ message: String, index: Int32 = -1) -> Reply { Reply(kind: 1, status: 1, value: 0, index: index, message: message) }
        private func illegal(_ message: String) -> Reply { Reply(kind: 2, status: 2, value: 0, index: -1, message: message) }
        private func boundary() -> Reply { exhausted = true; return Reply(kind: 3, status: 3, value: 0, index: -1, message: "resource limit") }

        private func charge(_ amount: Int) -> (start: TimeInterval, deadline: TimeInterval)? {
            if exhausted || calls >= maxCalls || UInt64(max(0, amount)) > maxWork - work {
                exhausted = true
                return nil
            }
            calls += 1
            work += UInt64(max(0, amount))
            let start = ProcessInfo.processInfo.systemUptime
            let remaining = 0.5 - nativeTime
            if remaining <= 0 { exhausted = true; return nil }
            let deadline = start + min(0.15, remaining)
            return (start, deadline)
        }

        private func finish(_ start: TimeInterval, _ deadline: TimeInterval, _ reply: Reply) -> Reply {
            let now = ProcessInfo.processInfo.systemUptime
            nativeTime += max(0, now - start)
            if now >= deadline || nativeTime >= 0.5 || exhausted {
                return boundary()
            }
            return reply
        }

        func compile(_ patternNS: NSString, flags: Int32) -> Reply {
            let length = patternNS.length
            guard length <= maxPattern, created < maxObjects, let window = charge(length) else { return boundary() }
            var depth = 0
            for i in 0..<length {
                let unit = patternNS.character(at: i)
                if unit == 40 || unit == 91 { depth += 1; if depth > 128 { return boundary() } }
                else if unit == 41 || unit == 93 { if depth > 0 { depth -= 1 } }
            }
            var options: NSRegularExpression.Options = []
            if (flags & 1) != 0 { options.insert(.useUnixLineSeparators) }
            if (flags & 2) != 0 { options.insert(.caseInsensitive) }
            if (flags & 4) != 0 { options.insert(.allowCommentsAndWhitespace) }
            if (flags & 8) != 0 { options.insert(.anchorsMatchLines) }
            if (flags & 16) != 0 { options.insert(.ignoreMetacharacters) }
            if (flags & 32) != 0 { options.insert(.dotMatchesLineSeparators) }

            let pattern = patternNS as String
            let effective = pattern.isEmpty ? "(?:)" : pattern
            let regex: NSRegularExpression
            do {
                regex = try NSRegularExpression(pattern: effective, options: options)
            } catch {
                return finish(window.start, window.deadline, syntax(error.localizedDescription))
            }
            if regex.numberOfCaptureGroups > 256 { return boundary() }
            let names = JavaRegexReplacement.pattern(pattern).names
            let id = nextID; nextID += 1; created += 1
            patterns[id] = PatternEntry(pattern: pattern, options: options, regex: regex, groupNames: names)
            return finish(window.start, window.deadline, ok(id))
        }

        func matcher(patternID: Int32, text: NSString) -> Reply {
            guard let pattern = patterns[patternID] else { return illegal("Invalid pattern handle") }
            let length = text.length
            let bytes = UInt64(length + 1) * 2
            guard length <= maxInput, created < maxObjects, bytes <= maxAllocation - allocated, let window = charge(length) else { return boundary() }
            allocated += bytes
            let id = nextID; nextID += 1; created += 1
            matchers[id] = MatcherEntry(pattern: pattern, text: text)
            return finish(window.start, window.deadline, ok(id))
        }

        func groupName(id: Int32, name: String) -> Reply {
            guard let matcher = matchers[id] else { return illegal("Invalid matcher handle") }
            guard name.utf16.count <= maxPattern, let window = charge(name.utf16.count) else { return boundary() }
            let index = matcher.pattern.groupNames[name] ?? -1
            return finish(window.start, window.deadline, ok(Int32(index)))
        }

        func release(id: Int32) {
            patterns.removeValue(forKey: id)
            matchers.removeValue(forKey: id)
        }

        func action(id: Int32, op: Int32, a: Int32, b: Int32) -> Reply {
            guard let m = matchers[id] else {
                if op == 6, let p = patterns[id] { return ok(Int32(p.regex.numberOfCaptureGroups)) }
                return illegal("Invalid matcher handle")
            }
            let matching = op >= 0 && op <= 3
            guard let window = charge(matching ? m.text.length : 1) else { return boundary() }
            func baseOptions() -> NSRegularExpression.MatchingOptions {
                var opts: NSRegularExpression.MatchingOptions = [.reportProgress]
                if m.transparentBounds { opts.insert(.withTransparentBounds) }
                if !m.anchoringBounds { opts.insert(.withoutAnchoringBounds) }
                return opts
            }
            switch op {
            case 0: // matches()
                var matched: NSTextCheckingResult?
                var timedOut = false
                var hitEnd = false
                var requireEnd = false
                let isFullString = m.region.location == 0 && m.region.length == m.text.length
                if isFullString || !m.transparentBounds {
                    let target = isFullString ? (m.text as String) : m.text.substring(with: m.region)
                    let targetRange = NSRange(location: 0, length: (target as NSString).length)
                    var opts = baseOptions()
                    opts.insert(.anchored)
                    m.pattern.fullMatchRegex().enumerateMatches(in: target, options: opts, range: targetRange) { result, flags, stop in
                        if ProcessInfo.processInfo.systemUptime >= window.deadline { timedOut = true; stop.pointee = true; return }
                        if flags.contains(.hitEnd) { hitEnd = true }
                        if flags.contains(.requiredEnd) { requireEnd = true }
                        if let result {
                            if result.range == targetRange { matched = result }
                            stop.pointee = true
                        }
                    }
                    if timedOut { return boundary() }
                    m.record(matched, offset: isFullString ? 0 : m.region.location)
                } else {
                    var opts = baseOptions()
                    opts.insert(.anchored)
                    m.pattern.regex.enumerateMatches(in: m.text as String, options: opts, range: m.region) { result, flags, stop in
                        if ProcessInfo.processInfo.systemUptime >= window.deadline { timedOut = true; stop.pointee = true; return }
                        if flags.contains(.hitEnd) { hitEnd = true }
                        if flags.contains(.requiredEnd) { requireEnd = true }
                        if let result {
                            if result.range == m.region { matched = result }
                            stop.pointee = true
                        }
                    }
                    if timedOut { return boundary() }
                    m.record(matched)
                }
                m.hitEnd = hitEnd
                m.requireEnd = requireEnd
                return finish(window.start, window.deadline, ok(matched != nil ? 1 : 0))
            case 1: // lookingAt()
                var matched: NSTextCheckingResult?
                var timedOut = false
                var hitEnd = false
                var requireEnd = false
                var opts = baseOptions()
                opts.insert(.anchored)
                m.pattern.regex.enumerateMatches(in: m.text as String, options: opts, range: m.region) { result, flags, stop in
                    if ProcessInfo.processInfo.systemUptime >= window.deadline { timedOut = true; stop.pointee = true; return }
                    if flags.contains(.hitEnd) { hitEnd = true }
                    if flags.contains(.requiredEnd) { requireEnd = true }
                    if let result { matched = result; stop.pointee = true }
                }
                if timedOut { return boundary() }
                m.record(matched)
                m.hitEnd = hitEnd
                m.requireEnd = requireEnd
                if let matched {
                    m.cursor = matched.range.length == 0 ? matched.range.location + 1 : NSMaxRange(matched.range)
                }
                return finish(window.start, window.deadline, ok(matched != nil ? 1 : 0))
            case 2, 3: // find() / find(start)
                let startPos = op == 3 ? Int(a) : m.cursor
                let regionEnd = NSMaxRange(m.region)
                if startPos < m.region.location || startPos > regionEnd {
                    m.lastRanges = nil
                    return finish(window.start, window.deadline, ok(0))
                }
                var matched: NSTextCheckingResult?
                var timedOut = false
                var hitEnd = false
                var requireEnd = false
                let opts = baseOptions()
                m.pattern.regex.enumerateMatches(in: m.text as String, options: opts, range: m.region) { result, flags, stop in
                    if ProcessInfo.processInfo.systemUptime >= window.deadline { timedOut = true; stop.pointee = true; return }
                    if flags.contains(.hitEnd) { hitEnd = true }
                    if flags.contains(.requiredEnd) { requireEnd = true }
                    if let result, result.range.location >= startPos {
                        matched = result
                        stop.pointee = true
                    }
                }
                if timedOut { return boundary() }
                m.record(matched)
                m.hitEnd = hitEnd
                m.requireEnd = requireEnd
                if let matched {
                    m.cursor = matched.range.length == 0 ? matched.range.location + 1 : NSMaxRange(matched.range)
                } else {
                    m.cursor = regionEnd + 1
                }
                return finish(window.start, window.deadline, ok(matched != nil ? 1 : 0))
            case 4: // start(group)
                guard let ranges = m.lastRanges, Int(a) >= 0, Int(a) < ranges.count else { return illegal("Invalid group") }
                let range = ranges[Int(a)]
                return finish(window.start, window.deadline, ok(range.location == NSNotFound ? -1 : Int32(range.location)))
            case 5: // end(group)
                guard let ranges = m.lastRanges, Int(a) >= 0, Int(a) < ranges.count else { return illegal("Invalid group") }
                let range = ranges[Int(a)]
                return finish(window.start, window.deadline, ok(range.location == NSNotFound ? -1 : Int32(NSMaxRange(range))))
            case 6: // groupCount()
                return finish(window.start, window.deadline, ok(Int32(m.pattern.regex.numberOfCaptureGroups)))
            case 7: // region(start, end)
                m.region = NSRange(location: Int(a), length: Int(b - a))
                m.cursor = Int(a)
                m.lastRanges = nil
                return finish(window.start, window.deadline, ok())
            case 8: return finish(window.start, window.deadline, ok(Int32(m.region.location)))
            case 9: return finish(window.start, window.deadline, ok(Int32(NSMaxRange(m.region))))
            case 10: return finish(window.start, window.deadline, ok(m.hitEnd ? 1 : 0))
            case 11: return finish(window.start, window.deadline, ok(m.requireEnd ? 1 : 0))
            case 12: m.anchoringBounds = a != 0; return finish(window.start, window.deadline, ok())
            case 13: m.transparentBounds = a != 0; return finish(window.start, window.deadline, ok())
            case 14: return finish(window.start, window.deadline, ok(m.anchoringBounds ? 1 : 0))
            case 15: return finish(window.start, window.deadline, ok(m.transparentBounds ? 1 : 0))
            case 16: // reset()
                m.region = NSRange(location: 0, length: m.text.length)
                m.cursor = 0
                m.lastRanges = nil
                m.hitEnd = false
                m.requireEnd = false
                return finish(window.start, window.deadline, ok())
            default:
                return illegal("Unknown regex action")
            }
        }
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
            func number(_ index: Int) -> Int32? {
                guard let value = arguments.atIndex(index), value.isNumber else { return nil }
                let n = value.toDouble()
                guard n.isFinite, n.rounded(.towardZero) == n, n >= Double(Int32.min), n <= Double(Int32.max) else { return nil }
                return Int32(n)
            }
            func rawString(_ index: Int) -> NSString? {
                guard let value = arguments.atIndex(index), value.isString,
                      let raw = JSValueToStringCopy(context.jsGlobalContextRef, value.jsValueRef, nil) else { return nil }
                defer { JSStringRelease(raw) }
                let length = JSStringGetLength(raw)
                if length == 0 { return "" }
                guard let ptr = JSStringGetCharactersPtr(raw) else { return "" }
                return NSString(characters: ptr, length: length)
            }
            let reply: Session.Reply
            switch number(0) {
            case 0:
                guard let pattern = rawString(1), let flags = number(2) else { return invalid() }
                reply = session.compile(pattern, flags: flags)
            case 1:
                guard let id = number(1), let input = rawString(2) else { return invalid() }
                reply = session.matcher(patternID: id, text: input)
            case 2:
                guard let id = number(1), let action = number(2), let a = number(3), let b = number(4) else { return invalid() }
                reply = session.action(id: id, op: action, a: a, b: b)
            case 3:
                guard let id = number(1), let name = rawString(2) else { return invalid() }
                reply = session.groupName(id: id, name: name as String)
            case 4:
                guard let id = number(1) else { return invalid() }
                session.release(id: id)
                return JSValue(int32: 0, in: context)
            default: return invalid()
            }
            if reply.kind == 3 {
                failure("正则超过模式结构、匹配或累计资源限制")
                return nil
            }
            let rawContext = context.jsGlobalContextRef!
            guard let description = JSStringCreateWithUTF8CString(reply.message) else { return nil }
            defer { JSStringRelease(description) }
            var values: [JSValueRef?] = [
                JSValueMakeNumber(rawContext, Double(reply.kind)),
                JSValueMakeNumber(rawContext, Double(reply.status)),
                JSValueMakeNumber(rawContext, Double(reply.value)),
                JSValueMakeNumber(rawContext, Double(reply.index)),
                JSValueMakeString(rawContext, description)
            ]
            var exception: JSValueRef?
            let array = JSObjectMakeArray(rawContext, values.count, &values, &exception)
            if let exception {
                context.exception = JSValue(jsValueRef: exception, in: context)
                return nil
            }
            guard let array else {
                failure("正则返回数组分配失败")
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
        if(!r)unsupported('正则原生接口失败');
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
