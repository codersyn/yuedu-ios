import Foundation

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
            for part in components(query, separator: "&") {
                guard let equal = delimiter(part, "=") else { throw ParseError.invalid("查询项缺少等号") }
                let key = String(part[..<equal]), value = try decode(String(part[advance(part, equal)...]))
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
    private static func parse(_ input: String, context: Parsed?, deadline: TimeInterval, depth: Int = 0) throws -> Parsed {
        guard depth <= 32, ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("toURL 嵌套或时间超过处理预算") }
        let chars = Array(input.utf16)
        var first = 0, last = chars.count
        while first < last && chars[first] <= 32 { first += 1 }
        while last > first && chars[last - 1] <= 32 { last -= 1 }
        var text = String(decoding: chars[first..<last], as: UTF16.self)
        if starts(text.lowercased(), "url:") { text = removingPrefixUnits(text, 4) }
        var scheme: String?, remainder = text
        if !starts(text, "#"), let colon = delimiter(text, ":"), delimiter(String(text[..<colon]), "/") == nil {
            let proposed = text[..<colon].lowercased()
            if let first = proposed.utf16.first, protocolLetter(first), proposed.utf16.allSatisfy({ protocolLetter($0) || ReaderChapterNumber.decimalDigit($0) >= 0 || [43,45,46].contains($0) }) {
                scheme = proposed; remainder = String(text[advance(text, colon)...])
            }
        }
        var result = Parsed(), inherited = false
        if let context, scheme == nil || scheme == context.scheme {
            if scheme == nil || starts(context.path, "/") { result = context; result.query = nil; inherited = true }
        }
        if result.scheme.isEmpty { result.scheme = scheme ?? "" }
        guard !result.scheme.isEmpty else { throw ParseError.invalid("没有协议") }
        if result.scheme == "jar" {
            return try archive(remainder, original: input, context: inherited ? context : nil, deadline: deadline, depth: depth)
        }
        guard ["http", "https", "file", "ftp"].contains(result.scheme) else { throw ParseError.invalid("未知协议") }
        if let hash = delimiter(remainder, "#") { remainder = String(remainder[..<hash]) }
        if inherited && remainder.isEmpty { result.query = context?.query }
        if let question = delimiter(remainder, "?") {
            result.query = String(remainder[advance(remainder, question)...]); remainder = String(remainder[..<question])
        }
        if starts(remainder, "//") {
            let authorityAndPath = removingPrefixUnits(remainder, 2)
            let slash = [delimiter(authorityAndPath, "/"), delimiter(authorityAndPath, "\\")].compactMap { $0 }.min() ?? authorityAndPath.endIndex
            let authority = String(authorityAndPath[..<slash])
            result.authority = authority
            remainder = String(authorityAndPath[slash...])
            let user = components(authority, separator: "@")
            var host = user.count > 2 ? "" : user.last!
            result.port = -1
            if starts(host, "[") {
                guard let bracket = delimiter(host, "]"), host.utf16.distance(from: host.startIndex, to: bracket) > 2 else { throw ParseError.invalid("IPv6 地址无效") }
                let tail = String(host[advance(host, bracket)...])
                let address = String(host[advance(host, host.startIndex)..<bracket])
                guard validIPv6(address) else { throw ParseError.invalid("IPv6 地址无效") }
                host = String(host[..<advance(host, bracket)])
                if !tail.isEmpty {
                    guard starts(tail, ":") else { throw ParseError.invalid("IPv6 端口无效") }
                    if tail.utf16.count > 1 { result.port = try integer(removingPrefixUnits(tail, 1), radix: 10) }
                }
            } else if let colon = delimiter(host, ":") {
                let port = String(host[advance(host, colon)...])
                if !port.isEmpty {
                    guard let first = port.utf16.first, (48...57).contains(first) else { throw ParseError.invalid("普通域名端口必须以 ASCII 数字开头") }
                    result.port = try integer(port, radix: 10)
                }
                host = String(host[..<colon])
            }
            guard result.port >= -1 else { throw ParseError.invalid("端口小于 -1") }
            result.host = host
            result.path = ""
        }
        if !remainder.isEmpty {
            if starts(remainder, "/") || starts(remainder, "\\") { result.path = remainder }
            else if !result.path.isEmpty {
                if let slash = delimiter(result.path, "/", backwards: true) { result.path = String(result.path[..<advance(result.path, slash)]) + remainder }
                else { result.path = (result.authority == nil ? "" : "/") + remainder }
            } else { result.path = (result.authority == nil ? "" : "/") + remainder }
        }
        result.path = try normalize(result.path, deadline: deadline)
        return result
    }
    private static func delimiter(_ text: String, _ token: String, backwards: Bool = false) -> String.Index? {
        text.range(of: token, options: backwards ? [.literal, .backwards] : .literal)?.lowerBound
    }
    private static func components(_ text: String, separator: String) -> [String] {
        let ns = text as NSString
        var values: [String] = [], offset = 0
        while offset <= ns.length {
            let range = ns.range(of: separator, options: .literal, range: NSRange(location: offset, length: ns.length - offset))
            if range.location == NSNotFound { values.append(ns.substring(from: offset)); break }
            values.append(ns.substring(with: NSRange(location: offset, length: range.location - offset)))
            offset = range.location + range.length
        }
        return values
    }
    private static func advance(_ text: String, _ index: String.Index, _ count: Int = 1) -> String.Index { text.utf16.index(index, offsetBy: count) }
    private static func removingPrefixUnits(_ text: String, _ count: Int) -> String { String(decoding: text.utf16.dropFirst(count), as: UTF16.self) }
    private static func starts(_ text: String, _ prefix: String) -> Bool { text.utf16.starts(with: prefix.utf16) }
    private static func ends(_ text: String, _ suffix: String) -> Bool { text.utf16.suffix(suffix.utf16.count).elementsEqual(suffix.utf16) }
    private static func protocolLetter(_ value: UInt16) -> Bool {
        guard let scalar = UnicodeScalar(Int(value)) else { return false }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }
    // Validate the measured URL grammar without normalizing the original host spelling.
    private static func validIPv6(_ address: String) -> Bool {
        let zone = delimiter(address, "%")
        if let zone, advance(address, zone) == address.endIndex { return false }
        let literal = zone.map { String(address[..<$0]) } ?? address
        let halves = components(literal, separator: "::")
        guard halves.count <= 2 else { return false }
        var groups: [String] = []
        for half in halves where !half.isEmpty {
            let parts = components(half, separator: ":")
            guard !parts.contains("") else { return false }
            groups += parts
        }
        var width = 0
        for (index, group) in groups.enumerated() {
            if delimiter(group, ".") != nil {
                guard index == groups.count - 1, ends(literal, group), group.utf16.count <= 15 else { return false }
                let octets = components(group, separator: ".")
                guard octets.count == 4 else { return false }
                for octet in octets {
                    guard !octet.isEmpty else { return false }
                    var value = 0
                    for digit in octet.utf16 {
                        let number = ReaderChapterNumber.decimalDigit(digit)
                        guard number >= 0 else { return false }
                        value = value * 10 + number
                        guard value <= 255 else { return false }
                    }
                }
                width += 2
            } else {
                var value = 0
                for digit in group.utf16 {
                    let number: Int
                    if ReaderChapterNumber.decimalDigit(digit) >= 0 { number = ReaderChapterNumber.decimalDigit(digit) }
                    else if (65...70).contains(digit) { number = Int(digit - 65) + 10 }
                    else if (97...102).contains(digit) { number = Int(digit - 97) + 10 }
                    else if (65313...65318).contains(digit) { number = Int(digit - 65313) + 10 }
                    else if (65345...65350).contains(digit) { number = Int(digit - 65345) + 10 }
                    else { return false }
                    value = value * 16 + number
                    guard value <= 65535 else { return false }
                }
                width += 1
            }
        }
        return halves.count == 2 ? width < 8 : width == 8
    }
    private static func opaque(_ scheme: String, file: String) -> Parsed {
        var result = Parsed(); result.scheme = scheme
        // These original handlers use the legacy last-question-mark file split.
        if let question = delimiter(file, "?", backwards: true) {
            result.path = String(file[..<question]); result.query = String(file[advance(file, question)...])
        } else { result.path = file }
        return result
    }
    private static func archive(_ remainder: String, original: String, context: Parsed?, deadline: TimeInterval, depth: Int) throws -> Parsed {
        guard ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("toURL 超过执行时间限制") }
        let fragmentOnly = starts(remainder, "#"), spec = delimiter(remainder, "#").map { String(remainder[..<$0]) } ?? remainder
        let contextFile = context.map { $0.path + ($0.query.map { "?" + $0 } ?? "") } ?? ""
        var file: String
        if starts(original.lowercased(), "jar:") {
            guard let separator = spec.range(of: "!/", options: [.literal, .backwards]) else { throw ParseError.invalid("jar 缺少入口分隔符") }
            _ = try parse(String(spec[..<separator.lowerBound]), context: nil, deadline: deadline, depth: depth + 1)
            file = spec
        } else if fragmentOnly { file = contextFile }
        else {
            let prefix: String
            if starts(spec, "/") {
                guard let separator = contextFile.range(of: "!/", options: [.literal, .backwards]) else { throw ParseError.invalid("jar 基址缺少入口分隔符") }
                prefix = String(contextFile[..<advance(contextFile, separator.lowerBound)])
            } else {
                guard let slash = delimiter(contextFile, "/", backwards: true) else { throw ParseError.invalid("jar 基址没有目录") }
                prefix = String(contextFile[..<advance(contextFile, slash)])
            }
            file = prefix + spec
            if let separator = file.range(of: "!/", options: [.literal, .backwards]) {
                let slash = advance(file, separator.lowerBound)
                file = String(file[..<slash]) + (try normalizeArchive(String(file[slash...]), deadline: deadline))
            }
        }
        return opaque("jar", file: file)
    }
    private static func normalizeArchive(_ input: String, deadline: TimeInterval) throws -> String {
        var path = input, operations = 0
        func ensure() throws {
            operations += 1
            guard operations <= 4096, ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("toURL jar 路径超过处理预算") }
        }
        while let range = path.range(of: "/../", options: .literal) {
            try ensure()
            if let slash = path.range(of: "/", options: [.literal, .backwards], range: path.startIndex..<range.lowerBound)?.lowerBound { path = String(path[..<slash]) + String(path[advance(path, range.lowerBound, 3)...]) }
            else { path = String(path[advance(path, range.lowerBound, 3)...]) }
        }
        while let range = path.range(of: "/./", options: .literal) { try ensure(); path.replaceSubrange(range, with: "/") }
        while ends(path, "/..") {
            try ensure()
            let range = path.range(of: "/..", options: .literal)!
            if let slash = path.range(of: "/", options: [.literal, .backwards], range: path.startIndex..<range.lowerBound)?.lowerBound { path = String(path[..<advance(path, slash)]) }
            else { path = String(path[..<range.lowerBound]) }
        }
        if ends(path, "/.") { path = String(decoding: path.utf16.dropLast(), as: UTF16.self) }
        return path
    }
    private static func normalize(_ input: String, deadline: TimeInterval) throws -> String {
        var path = input, operations = 0
        func ensure() throws {
            operations += 1
            guard operations <= 4096, ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("toURL 相对路径超过处理预算") }
        }
        while let range = path.range(of: "/./", options: .literal) { try ensure(); path.replaceSubrange(range, with: "/") }
        var offset = 0
        while true {
            let ns = path as NSString
            let range = ns.range(of: "/../", options: .literal, range: NSRange(location: offset, length: ns.length - offset))
            if range.location == NSNotFound { break }
            try ensure()
            let prefix = ns.substring(to: range.location) as NSString
            let slash = prefix.range(of: "/", options: [.literal, .backwards]).location
            if range.location == 0 { path = ns.substring(from: 3); offset = 0 }
            else if slash != NSNotFound && ns.range(of: "/../", options: .literal, range: NSRange(location: slash, length: ns.length - slash)).location != 0 {
                path = ns.substring(to: slash) + ns.substring(from: range.location + 3); offset = 0
            } else { offset = range.location + 3 }
        }
        while ends(path, "/..") {
            try ensure()
            let ns = path as NSString, position = ns.range(of: "/..", options: .literal).location
            let prefix = ns.substring(to: position) as NSString
            let slash = prefix.range(of: "/", options: [.literal, .backwards]).location
            if slash == NSNotFound { break }
            path = ns.substring(to: slash + 1)
        }
        if starts(path, "./") && path.utf16.count > 2 { path = removingPrefixUnits(path, 2) }
        if ends(path, "/.") { path = String(decoding: path.utf16.dropLast(), as: UTF16.self) }
        if ends(path, "?") { path = String(decoding: path.utf16.dropLast(), as: UTF16.self) }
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
    (function(wrapJavaObject){
      var NativeString=String,NativeMap=Map,NativeProxy=Proxy,create=Object.create,parse=JSON.parse;
      var hasOwn=Function.prototype.call.bind(Object.prototype.hasOwnProperty),functionText=Function.prototype.call.bind(Function.prototype.toString);
      var mapGet=Function.prototype.call.bind(Map.prototype.get),mapSet=Function.prototype.call.bind(Map.prototype.set),mapHas=Function.prototype.call.bind(Map.prototype.has);
      var mapDelete=Function.prototype.call.bind(Map.prototype.delete),mapClear=Function.prototype.call.bind(Map.prototype.clear),mapEach=Function.prototype.call.bind(Map.prototype.forEach);
      var mapSize=Function.prototype.call.bind(Object.getOwnPropertyDescriptor(Map.prototype,'size').get);
      var parseURL=__sourceURL,isJavaString=__javaIsString,boundary=__unsupported,JavaString=Packages.java.lang.String;
      var calls=0,units=0,entries=0;
      function budget(){if(++calls>65536)boundary('toURL 对象调用超过 65536 次');}
      function string(value){return isJavaString(value)?NativeString(value):undefined;}
      function valueUnits(value){return value===null?0:typeof value==='function'?functionText(value).length:NativeString(value).length;}
      function map(pairs){
        if(pairs===null)return null;
        var values=new NativeMap();
        function put(key,value){
          budget();
          var k=key===null?null:string(key),v=value===null?null:string(value);
          if(k===undefined||(v===undefined&&typeof value!=='function'))boundary('toURL Map 的非 String／null／函数修改尚未兼容');
          var present=mapHas(values,k),old=present?mapGet(values,k):null;
          var nextUnits=units+(k===null||present?0:k.length)+valueUnits(value)-valueUnits(old);
          if(nextUnits>4194304||(!present&&entries>=65536)||(!present&&mapSize(values)>=16384))boundary('toURL Map 超过容量限制');
          units=nextUnits;if(!present)entries++;
          mapSet(values,k,value===null?null:(typeof value==='string'?JavaString(value):value));
          return old;
        }
        for(var i=0;i<pairs.length;i++)put(pairs[i][0],pairs[i][1]);
        var methods={
          get:function(key){budget();var k=key===null?null:string(key);return k===undefined||!mapHas(values,k)?null:mapGet(values,k);},
          containsKey:function(key){budget();var k=key===null?null:string(key);return k!==undefined&&mapHas(values,k);},
          containsValue:function(value){budget();var v=value===null?null:string(value);if(v===undefined&&typeof value!=='function')return false;var found=false;mapEach(values,function(item){if(typeof value==='function'?item===value:item===null?v===null:v!==null&&typeof item!=='function'&&NativeString(item)===v)found=true;});return found;},
          size:function(){budget();return mapSize(values);},isEmpty:function(){budget();return mapSize(values)===0;},put:put,
          remove:function(key){budget();var k=key===null?null:string(key);if(k===undefined||!mapHas(values,k))return null;var old=mapGet(values,k);mapDelete(values,k);entries--;units-=(k===null?0:k.length)+valueUnits(old);return old;},
          clear:function(){budget();mapEach(values,function(value,key){units-=(key===null?0:key.length)+valueUnits(value);entries--;});mapClear(values);}
        };
        return wrapJavaObject(new NativeProxy(create(null),{get:function(target,key){
          if(typeof key==='symbol'||key==='__html'||key==='then')return undefined;
          if(mapHas(values,key)){budget();return mapGet(values,key);}
          if(key==='getClass')return target.getClass;
          if(hasOwn(methods,key))return methods[key];
          boundary('toURL Map.'+NativeString(key)+' 尚未兼容');
        },set:function(_,key,value){if(typeof key!=='string')boundary('toURL Map 非字符串属性尚未兼容');put(key,value);return true;}}),'toURL Map');
      }
      java.toURL=function(url,base){
        if(arguments.length<1||arguments.length>2||url===null)throw new Error('toURL 需要一或两个参数，地址不能为 null');
        if(arguments.length===2&&base===undefined)throw new Error('toURL 的显式 undefined 基址没有匹配重载');
        url=NativeString(url);base=base==null?null:NativeString(base);
        for(var t=0;t<2;t++){var text=t===0?url:base;if(text===null)continue;for(var i=0;i<text.length;i++){
          var c=text.charCodeAt(i);if(c>=0xd800&&c<=0xdbff){var next=text.charCodeAt(++i);if(!(next>=0xdc00&&next<=0xdfff))boundary('toURL 未配对 UTF-16 尚未兼容');}
          else if(c>=0xdc00&&c<=0xdfff)boundary('toURL 未配对 UTF-16 尚未兼容');
        }}
        var parsed=parse(parseURL(url,base===null?'':base));
        if(parsed&&parsed.__javaException)throw new Error(parsed.__javaException);
        var fields={host:JavaString(parsed.host),origin:JavaString(parsed.origin),pathname:JavaString(parsed.pathname),searchParams:map(parsed.parameters)};
        var getters={getHost:function(){return fields.host;},getOrigin:function(){return fields.origin;},getPathname:function(){return fields.pathname;},getSearchParams:function(){return fields.searchParams;}};
        return wrapJavaObject(new NativeProxy(create(null),{get:function(target,key){
          if(typeof key==='symbol'||key==='__html'||key==='then')return undefined;
          if(hasOwn(fields,key))return fields[key];
          if(hasOwn(getters,key))return getters[key];
          if(key==='getClass')return target.getClass;
          boundary('JsURL.'+NativeString(key)+' 尚未兼容');
        },set:function(target,key,value){if(key==='getClass'){target.getClass=value;return true;}throw new Error('JsURL 属性只读');}}),'JsURL');
      };
    })
    """#
}
