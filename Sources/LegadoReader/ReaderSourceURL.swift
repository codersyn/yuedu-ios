import Foundation
import Darwin

/// Measured JsURL fields and hierarchical URL parsing; this utility never opens a connection.
enum ReaderSourceURL {
    enum ParseError: Error, LocalizedError {
        case invalid(String)
        var errorDescription: String? {
            if case .invalid(let detail) = self { return "toURL 地址或查询参数格式无效：" + detail }
            return nil
        }
    }
    static let maximumBytes = 65536
    struct Value {
        let host: String, origin: String, pathname: String
        // Pairs preserve UTF-16 key identity; Swift String dictionaries merge canonical equivalents.
        let parameters: [[String]]?
    }
    private struct Parsed {
        var scheme = "", host = "", port = -1, path = "", query: String?, authority: String?
    }
    static func convert(_ input: String, base: String?) throws -> Value {
        guard input.utf8.count <= maximumBytes, (base?.utf8.count ?? 0) <= maximumBytes else { throw ReaderError.unsupported("toURL 输入超过 64 KiB") }
        let deadline = ProcessInfo.processInfo.systemUptime + 2.5
        let context = try base.flatMap { $0.isEmpty ? nil : try parse($0, context: nil, deadline: deadline) }
        let url = try parse(input, context: context, deadline: deadline)
        var parameters: [[String]]?, indexes: [Data: Int] = [:]
        if let query = url.query {
            parameters = []
            for part in query.components(separatedBy: "&") {
                guard let equal = part.firstIndex(of: "=") else { throw ParseError.invalid("查询项缺少等号") }
                let key = String(part[..<equal]), value = try decode(String(part[part.index(after: equal)...]))
                let identity = Data(key.utf16.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] })
                if let index = indexes[identity] { parameters![index][1] = value }
                else {
                    guard parameters!.count < 16384 else { throw ReaderError.unsupported("toURL 查询项超过 16384 个") }
                    indexes[identity] = parameters!.count; parameters!.append([key, value])
                }
                guard ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("toURL 超过执行时间限制") }
            }
        }
        guard ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("toURL 超过执行时间限制") }
        return Value(host: url.host, origin: url.scheme + "://" + url.host + (url.port > 0 ? ":" + String(url.port) : ""), pathname: url.path, parameters: parameters)
    }
    private static func parse(_ input: String, context: Parsed?, deadline: TimeInterval) throws -> Parsed {
        let chars = Array(input.utf16)
        var first = 0, last = chars.count
        while first < last && chars[first] <= 32 { first += 1 }
        while last > first && chars[last - 1] <= 32 { last -= 1 }
        var text = String(decoding: chars[first..<last], as: UTF16.self)
        if text.lowercased().hasPrefix("url:") { text = String(text.dropFirst(4)) }
        var scheme: String?, remainder = text
        if !text.hasPrefix("#"), let colon = text.firstIndex(of: ":"), text[..<colon].firstIndex(of: "/") == nil {
            let proposed = text[..<colon].lowercased()
            if !proposed.isEmpty && proposed.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || [43,45,46].contains($0) }), let letter = proposed.utf8.first, (97...122).contains(letter) {
                scheme = proposed; remainder = String(text[text.index(after: colon)...])
            }
        }
        var result = Parsed(), inherited = false
        if let context, scheme == nil || scheme == context.scheme {
            if scheme == nil || context.path.hasPrefix("/") { result = context; result.query = nil; inherited = true }
        }
        if result.scheme.isEmpty { result.scheme = scheme ?? "" }
        guard !result.scheme.isEmpty else { throw ParseError.invalid("没有协议") }
        if ["mailto", "jar", "jrt"].contains(result.scheme) { throw ReaderError.unsupported("toURL 的 " + result.scheme + " 协议处理器尚未兼容") }
        guard ["http", "https", "file", "ftp"].contains(result.scheme) else { throw ParseError.invalid("未知协议") }
        if let hash = remainder.firstIndex(of: "#") { remainder = String(remainder[..<hash]) }
        if inherited && remainder.isEmpty { result.query = context?.query }
        let queryOnly = remainder.hasPrefix("?")
        if let question = remainder.firstIndex(of: "?") {
            result.query = String(remainder[remainder.index(after: question)...]); remainder = String(remainder[..<question])
        }
        if remainder.hasPrefix("//") && !remainder.hasPrefix("////") {
            let authorityAndPath = String(remainder.dropFirst(2))
            let slash = authorityAndPath.firstIndex(of: "/") ?? authorityAndPath.endIndex
            let authority = String(authorityAndPath[..<slash])
            result.authority = authority
            remainder = String(authorityAndPath[slash...])
            let user = authority.components(separatedBy: "@")
            var host = user.count > 2 ? "" : user.last!
            result.port = -1
            if host.hasPrefix("[") {
                guard let bracket = host.firstIndex(of: "]"), host.distance(from: host.startIndex, to: bracket) > 2 else { throw ParseError.invalid("IPv6 地址无效") }
                let tail = String(host[host.index(after: bracket)...])
                let address = String(host[host.index(after: host.startIndex)..<bracket])
                let literal = address.components(separatedBy: "%")[0]
                var buffer = in6_addr()
                guard !address.hasSuffix("%"), inet_pton(AF_INET6, literal, &buffer) == 1 else { throw ParseError.invalid("IPv6 地址无效") }
                host = String(host[...bracket])
                if !tail.isEmpty {
                    guard tail.hasPrefix(":") else { throw ParseError.invalid("IPv6 端口无效") }
                    if tail.count > 1 { result.port = try integer(String(tail.dropFirst()), radix: 10) }
                }
            } else if let colon = host.firstIndex(of: ":") {
                let port = String(host[host.index(after: colon)...])
                if !port.isEmpty { result.port = try integer(port, radix: 10) }
                host = String(host[..<colon])
            }
            guard result.port >= -1 else { throw ParseError.invalid("端口小于 -1") }
            result.host = host
            if !authority.isEmpty { result.path = "" }
        }
        var relative = false
        if !remainder.isEmpty {
            if remainder.hasPrefix("/") { result.path = remainder }
            else if !result.path.isEmpty {
                relative = true
                if let slash = result.path.lastIndex(of: "/") { result.path = String(result.path[...slash]) + remainder }
                else { result.path = (result.authority == nil ? "" : "/") + remainder }
            } else { result.path = (result.authority == nil ? "" : "/") + remainder }
        } else if queryOnly {
            if let slash = result.path.lastIndex(of: "/") { result.path = String(result.path[..<slash]) + "/" }
            else { result.path = "/" }
        }
        if relative { result.path = try normalize(result.path, deadline: deadline) }
        return result
    }
    private static func normalize(_ input: String, deadline: TimeInterval) throws -> String {
        var path = input, operations = 0
        func ensure() throws {
            operations += 1
            guard operations <= 4096, ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("toURL 相对路径超过处理预算") }
        }
        while let range = path.range(of: "/./") { try ensure(); path.replaceSubrange(range, with: "/") }
        var offset = 0
        while true {
            let ns = path as NSString
            let range = ns.range(of: "/../", options: [], range: NSRange(location: offset, length: ns.length - offset))
            if range.location == NSNotFound { break }
            try ensure()
            let prefix = ns.substring(to: range.location) as NSString
            let slash = prefix.range(of: "/", options: .backwards).location
            if range.location > 0 && slash != NSNotFound && ns.range(of: "/../", options: [], range: NSRange(location: slash, length: ns.length - slash)).location != 0 {
                path = ns.substring(to: slash) + ns.substring(from: range.location + 3); offset = 0
            } else { offset = range.location + 3 }
        }
        while path.hasSuffix("/..") {
            try ensure()
            let ns = path as NSString, position = ns.range(of: "/..").location
            let prefix = ns.substring(to: position) as NSString
            let slash = prefix.range(of: "/", options: .backwards).location
            if slash == NSNotFound { break }
            path = ns.substring(to: slash + 1)
        }
        if path.hasPrefix("./") && path.utf16.count > 2 { path = String(path.dropFirst(2)) }
        if path.hasSuffix("/.") { path.removeLast() }
        return path
    }
    private static func integer(_ text: String, radix: Int) throws -> Int {
        let chars = Array(text.utf16)
        guard !chars.isEmpty else { throw ParseError.invalid("空整数") }
        let signed = chars[0] == 43 || chars[0] == 45, negative = chars[0] == 45
        guard chars.count > (signed ? 1 : 0) else { throw ParseError.invalid("整数只有符号") }
        let limit = negative ? 2147483648 : 2147483647
        var value = 0
        for char in chars.dropFirst(signed ? 1 : 0) {
            var digit = ReaderChapterNumber.decimalDigit(char)
            if radix == 16 {
                if (65...70).contains(char) { digit = Int(char - 65) + 10 }
                if (97...102).contains(char) { digit = Int(char - 97) + 10 }
                if (65313...65318).contains(char) { digit = Int(char - 65313) + 10 }
                if (65345...65350).contains(char) { digit = Int(char - 65345) + 10 }
            }
            guard digit >= 0 && digit < radix && value <= (limit - digit) / radix else { throw ParseError.invalid("整数位数或数值无效") }
            value = value * radix + digit
        }
        return negative ? -value : value
    }
    private static func decode(_ text: String) throws -> String {
        let chars = Array(text.utf16)
        var output: [UInt16] = [], index = 0
        while index < chars.count {
            if chars[index] == 43 { output.append(32); index += 1 }
            else if chars[index] == 37 {
                var bytes: [UInt8] = []
                while index < chars.count && chars[index] == 37 {
                    guard index + 2 < chars.count else { throw ParseError.invalid("百分号编码不完整") }
                    let value = try integer(String(decoding: chars[(index + 1)...(index + 2)], as: UTF16.self), radix: 16)
                    guard value >= 0 else { throw ParseError.invalid("百分号编码为负值") }
                    bytes.append(UInt8(truncatingIfNeeded: value)); index += 3
                }
                output.append(contentsOf: utf8(bytes).utf16)
            } else { output.append(chars[index]); index += 1 }
        }
        return String(decoding: output, as: UTF16.self)
    }
    // JDK UTF-8 malformed-sequence grouping, including one replacement for encoded surrogates.
    private static func utf8(_ bytes: [UInt8]) -> String {
        var output = "", index = 0
        while index < bytes.count {
            let first = Int(bytes[index]); index += 1
            if first < 128 { output.unicodeScalars.append(UnicodeScalar(first)!); continue }
            let length = (0xc2...0xdf).contains(first) ? 2 : (0xe0...0xef).contains(first) ? 3 : (0xf0...0xf4).contains(first) ? 4 : 0
            if length == 0 { output.unicodeScalars.append("\u{fffd}"); continue }
            var scalar = first & (length == 2 ? 31 : length == 3 ? 15 : 7), valid = true
            for step in 1..<length {
                guard index < bytes.count else { valid = false; break }
                let byte = Int(bytes[index])
                if !(128...191).contains(byte) || (step == 1 && ((first == 0xe0 && byte < 160) || (first == 0xf0 && byte < 144) || (first == 0xf4 && byte > 143))) { valid = false; break }
                scalar = (scalar << 6) | (byte & 63); index += 1
            }
            if !valid || (0xd800...0xdfff).contains(scalar) { output.unicodeScalars.append("\u{fffd}") }
            else { output.unicodeScalars.append(UnicodeScalar(scalar)!) }
        }
        return output
    }
    static let javascript = #"""
    (function(){
      var calls=0,units=0,entries=0;
      function budget(){if(++calls>65536)__unsupported('toURL 对象调用超过 65536 次');}
      function string(value){return __javaIsString(value)?String(value):undefined;}
      function map(pairs){
        if(pairs===null)return null;
        var values=new Map();
        function put(key,value){
          budget();
          var k=key===null?null:string(key),v=value===null?null:string(value);
          if(k===undefined||v===undefined)__unsupported('toURL Map 的非 String／null 修改尚未兼容');
          var present=values.has(k),old=present?values.get(k):null;
          var nextUnits=units+(k===null||present?0:k.length)+(v===null?0:v.length)-(old===null?0:String(old).length);
          if(nextUnits>4194304||(!present&&entries>=65536)||(!present&&values.size>=16384))__unsupported('toURL Map 超过容量限制');
          units=nextUnits;if(!present)entries++;
          values.set(k,value===null?null:(typeof value==='string'?Packages.java.lang.String(value):value));
          return old;
        }
        pairs.forEach(function(pair){put(pair[0],pair[1]);});
        var methods={
          get:function(key){budget();var k=key===null?null:string(key);return k===undefined||!values.has(k)?null:values.get(k);},
          containsKey:function(key){budget();var k=key===null?null:string(key);return k!==undefined&&values.has(k);},
          containsValue:function(value){budget();var v=value===null?null:string(value);if(v===undefined)return false;var found=false;values.forEach(function(item){if(item===null?v===null:v!==null&&String(item)===v)found=true;});return found;},
          size:function(){budget();return values.size;},isEmpty:function(){budget();return values.size===0;},put:put,
          remove:function(key){budget();var k=key===null?null:string(key);if(k===undefined||!values.has(k))return null;var old=values.get(k);values.delete(k);entries--;units-=(k===null?0:k.length)+(old===null?0:String(old).length);return old;},
          clear:function(){budget();values.forEach(function(value,key){units-=(key===null?0:key.length)+(value===null?0:String(value).length);entries--;});values.clear();}
        };
        return new Proxy(Object.create(null),{get:function(_,key){
          if(typeof key==='symbol'||key==='__html'||key==='then')return undefined;
          if(Object.prototype.hasOwnProperty.call(methods,key))return methods[key];
          __unsupported('toURL Map.'+String(key)+' 尚未兼容');
        }});
      }
      java.toURL=function(url,base){
        if(arguments.length<1||arguments.length>2||url===null)throw new Error('toURL 需要一或两个参数，地址不能为 null');
        if(arguments.length===2&&base===undefined)throw new Error('toURL 的显式 undefined 基址没有匹配重载');
        url=String(url);base=base==null?null:String(base);
        [url,base].forEach(function(text){if(text===null)return;for(var i=0;i<text.length;i++){
          var c=text.charCodeAt(i);if(c>=0xd800&&c<=0xdbff){var next=text.charCodeAt(++i);if(!(next>=0xdc00&&next<=0xdfff))__unsupported('toURL 未配对 UTF-16 尚未兼容');}
          else if(c>=0xdc00&&c<=0xdfff)__unsupported('toURL 未配对 UTF-16 尚未兼容');
        }});
        var parsed=JSON.parse(__sourceURL(url,base===null?'':base));
        if(parsed&&parsed.__javaException)throw new Error(parsed.__javaException);
        var fields={host:Packages.java.lang.String(parsed.host),origin:Packages.java.lang.String(parsed.origin),pathname:Packages.java.lang.String(parsed.pathname),searchParams:map(parsed.parameters)};
        var getters={getHost:function(){return fields.host;},getOrigin:function(){return fields.origin;},getPathname:function(){return fields.pathname;},getSearchParams:function(){return fields.searchParams;}};
        return new Proxy(Object.create(null),{get:function(_,key){
          if(typeof key==='symbol'||key==='__html'||key==='then')return undefined;
          if(Object.prototype.hasOwnProperty.call(fields,key))return fields[key];
          if(Object.prototype.hasOwnProperty.call(getters,key))return getters[key];
          __unsupported('JsURL.'+String(key)+' 尚未兼容');
        },set:function(){throw new Error('JsURL 属性只读');}});
      };
    })();
    """#
}
