import Foundation
import CoreFoundation
#if canImport(LegadoImport)
import LegadoImport
#endif

enum ReaderRequest {
    static let supportedOptions: Set<String> = ["method", "body", "headers", "charset", "js", "webView", "webJs", "webViewDelayTime"]
    private static let optionMarker = try! NSRegularExpression(pattern: #",\s*(?=\{)"#)
    private static let pageMarker = try! NSRegularExpression(pattern: #"<([^<>]*?)>"#)

    static func optionParts(_ text: String) -> (address: String, suffix: String) {
        guard let match = optionMarker.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return (text, "") }
        let ns = text as NSString
        return (ns.substring(to: match.range.location), ns.substring(from: match.range.location))
    }
    static func encoding(_ name: String) throws -> String.Encoding {
        switch name.lowercased().replacingOccurrences(of: "_", with: "-") {
        case "utf-8", "utf8": return .utf8
        case "us-ascii", "ascii": return .ascii
        case "utf-16", "utf16": return .utf16
        case "utf-16le", "utf16le": return .utf16LittleEndian
        case "utf-16be", "utf16be": return .utf16BigEndian
        case "iso-8859-1", "iso8859-1", "latin1", "latin-1": return .isoLatin1
        case "windows-1252", "cp1252": return .windowsCP1252
        case "shift-jis", "shiftjis", "sjis": return .shiftJIS
        case "euc-jp", "eucjp": return .japaneseEUC
        case "gbk", "gb2312", "gb18030":
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        case "big5", "big-5":
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5.rawValue)))
        default: throw ReaderError.unsupported("字符编码 \(name)")
        }
    }

    static func encoded(_ text: String, charset: String) throws -> Data {
        let encoding = try encoding(charset)
        if encoding == .ascii { return Data(text.unicodeScalars.map { $0.value < 128 ? UInt8($0.value) : 63 }) }
        if encoding == .isoLatin1 { return Data(text.unicodeScalars.map { $0.value < 256 ? UInt8($0.value) : 63 }) }
        if encoding == .utf16 {
            if text.isEmpty { return Data() }
            guard let bytes = text.data(using: .utf16BigEndian) else { throw ReaderError.encoding }
            return Data([0xfe, 0xff]) + bytes
        }
        guard let bytes = text.data(using: encoding) else { throw ReaderError.encoding }
        return bytes
    }
    static func decoded(_ data: Data, charset: String) throws -> String? {
        let encoding = try encoding(charset)
        if [.utf16, .utf16BigEndian, .utf16LittleEndian].contains(encoding) {
            var bytes = Array(data); var littleEndian = encoding == .utf16LittleEndian
            if encoding == .utf16 {
                if bytes.starts(with: [0xff, 0xfe]) { littleEndian = true; bytes.removeFirst(2) }
                else if bytes.starts(with: [0xfe, 0xff]) { bytes.removeFirst(2) }
            }
            var units: [UInt16] = []; units.reserveCapacity((bytes.count + 1) / 2)
            var index = 0
            while index + 1 < bytes.count {
                let first = UInt16(bytes[index]), second = UInt16(bytes[index + 1])
                units.append(littleEndian ? first | (second << 8) : (first << 8) | second)
                index += 2
            }
            if index < bytes.count { units.append(0xfffd) }
            var text = ""; var cursor = 0
            while cursor < units.count {
                let unit = UInt32(units[cursor]); cursor += 1
                let scalar: UInt32
                if (0xd800...0xdbff).contains(unit) {
                    if cursor < units.count, (0xdc00...0xdfff).contains(UInt32(units[cursor])) {
                        scalar = 0x10000 + ((unit - 0xd800) << 10) + UInt32(units[cursor]) - 0xdc00
                        cursor += 1
                    } else { scalar = 0xfffd }
                } else { scalar = (0xdc00...0xdfff).contains(unit) ? 0xfffd : unit }
                text.unicodeScalars.append(UnicodeScalar(scalar)!)
            }
            return text
        }
        return String(data: data, encoding: encoding)
    }

    static func decode(_ data: Data, declared: String?) throws -> String {
        if let declared, !declared.isEmpty, let decoded = try decoded(data, charset: declared) { return decoded }
        let prefix = String(decoding: data.prefix(4096), as: UTF8.self)
        let regex = try NSRegularExpression(pattern: #"(?i)<meta\b[^>]*charset\s*=\s*["']?\s*([a-zA-Z0-9_-]+)"#)
        if let match = regex.firstMatch(in: prefix, range: NSRange(prefix.startIndex..., in: prefix)) {
            let charset = (prefix as NSString).substring(with: match.range(at: 1))
            if let decoded = try decoded(data, charset: charset) { return decoded }
        }
        if let decoded = String(data: data, encoding: .utf8) { return decoded }
        throw ReaderError.encoding
    }

    static func search(template: String, keyword: String, page: Int, base: URL, headers: [String: String], context: RuleContext = RuleContext()) throws -> URLRequest {
        try make(template: template, keyword: keyword, page: page, base: base, headers: headers, context: context, field: "searchUrl")
    }

    static func make(template: String, keyword: String? = nil, page: Int? = nil, base: URL,
                     headers: [String: String], context: RuleContext = RuleContext(), field: String) throws -> URLRequest {
        try plan(template: template, keyword: keyword, page: page, base: base, headers: headers, context: context, field: field).request
    }
    static func plan(template: String, keyword: String? = nil, page: Int? = nil, base: URL,
                     headers: [String: String], context: RuleContext = RuleContext(), field: String) throws -> ReaderRequestPlan {
        guard template.utf8.count <= 1024 * 1024 else { throw ReaderError.unsupported(field + " 请求规则超过 1 MiB") }
        if let page, page < 1 { throw ReaderError.configuration(field + " 页码须大于零") }
        var bindings = context.bindings
        bindings["key"] = keyword.map { $0 as Any } ?? NSNull()
        bindings["page"] = page.map { $0 as Any } ?? NSNull()
        var template = template
        if URLScripts.containsScript(template) { template = try URLScripts.evaluate(template, base: base, bindings: bindings, context: context) }
        guard template.utf8.count <= 1024 * 1024 else { throw ReaderError.unsupported(field + " 请求规则超过 1 MiB") }
        let parts = optionParts(template)
        let urlText = parts.address
        var options: [String: Any] = [:]
        if !parts.suffix.isEmpty {
            let json = String(parts.suffix.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                guard let object = try SourceRuleJSON.decode(json) as? [String: Any] else { throw SourceRuleJSON.ParseError.invalid }
                options = object
            } catch { throw ReaderError.rule(field + " 请求参数", error) }
        }
        for key in options.keys.sorted() where !supportedOptions.contains(key) { throw ReaderError.unsupported(field + "." + key) }
        func stringOption(_ key: String, default fallback: String = "") throws -> String {
            guard let value = options[key], !(value is NSNull) else { return fallback }
            guard let text = value as? String else { throw ReaderError.configuration(field + "." + key + " 必须是字符串") }
            return text.isEmpty ? fallback : text
        }
        let charset = try stringOption("charset", default: "utf-8")
        let bytes = try encoded(keyword ?? "", charset: charset)
        let escaped = bytes.map { b -> String in
            if (65...90).contains(b) || (97...122).contains(b) || (48...57).contains(b) || [45,46,95,126].contains(b) {
                return String(UnicodeScalar(b))
            }
            return String(format: "%%%02X", b)
        }.joined()
        func expand(_ text: String, encodedKey: Bool = true) throws -> String {
            var value = text
            if let parts = try RuleTemplate.parse(text) {
                value = try RuleTemplate.render(parts, variable: context.variable) { code in
                    if code == "key" { return encodedKey ? escaped : keyword ?? "" }
                    if code == "page" { return page.map(String.init) ?? "" }
                    let result = try ScriptRuntime.evaluate(code, baseURL: base.absoluteString, bindings: bindings, library: context.library, libraryLoader: context.libraryLoader, variables: context.variables, network: context.network, cookies: context.cookies, interaction: context.interaction)
                    return try HTMLRules.scriptString(result)
                }
            }
            if let page {
                let original = value as NSString
                let expanded = NSMutableString(string: value)
                for match in pageMarker.matches(in: value, range: NSRange(value.startIndex..., in: value)).reversed() {
                    let choices = original.substring(with: match.range(at: 1)).components(separatedBy: ",")
                    expanded.replaceCharacters(in: match.range, with: choices[min(page, choices.count) - 1].trimmingCharacters(in: .whitespacesAndNewlines))
                }
                value = expanded as String
            }
            guard value.utf8.count <= 1024 * 1024 else { throw ReaderError.unsupported(field + " 请求参数超过 1 MiB") }
            return value
        }
        func expandJSON(_ value: Any) throws -> Any {
            if let text = value as? String { return try expand(text, encodedKey: false) }
            if let array = value as? [Any] { return try array.map(expandJSON) }
            if let map = value as? [String: Any] { return try map.mapValues(expandJSON) }
            return value
        }
        var request = URLRequest(url: try BookReader.resolve(expand(urlText.trimmingCharacters(in: .whitespacesAndNewlines)), base: base))
        let method = try stringOption("method", default: "GET").uppercased()
        guard ["GET", "POST"].contains(method) else { throw ReaderError.unsupported("HTTP 方法 \(method)") }
        request.httpMethod = method
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        var requestHeaders: [String: String] = [:]
        for (key, value) in try SourceHeaders.decode(options["headers"]) { requestHeaders[key] = try expand(value, encodedKey: false) }
        for (key, value) in try SourceHeaders.decode(requestHeaders) { request.setValue(value, forHTTPHeaderField: key) }
        if let body = options["body"], !(body is NSNull) {
            guard method == "POST" else { throw ReaderError.unsupported("GET 请求体") }
            let isJSON = !(body is String) || (request.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("application/json") ?? false)
                || (body as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") == true
                || (body as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") == true
            if isJSON {
                let object: Any
                if let text = body as? String {
                    do { object = try SourceRuleJSON.decode(text, maximumBytes: 1024 * 1024, fragmentsAllowed: true) }
                    catch { throw ReaderError.rule(field + ".body", error) }
                }
                else { object = body }
                let expanded = try expandJSON(object)
                let data = try JSONSerialization.data(withJSONObject: expanded, options: [.fragmentsAllowed])
                guard data.count <= 1024 * 1024 else { throw ReaderError.unsupported(field + " 请求体超过 1 MiB") }
                request.httpBody = data
                if request.value(forHTTPHeaderField: "Content-Type") == nil { request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type") }
            } else {
                guard let text = body as? String else { throw ReaderError.encoding }
                let data = try encoded(expand(text), charset: charset)
                request.httpBody = data
                if request.value(forHTTPHeaderField: "Content-Type") == nil {
                    request.setValue("application/x-www-form-urlencoded; charset=\(charset)", forHTTPHeaderField: "Content-Type")
                }
            }
        }
        let code = try stringOption("js")
        if !code.isEmpty {
            let address = request.url!.absoluteString
            var components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            components.path = ""; components.query = nil; components.fragment = nil
            let result = try ScriptRuntime.evaluate(code, result: address, baseURL: components.url!.absoluteString,
                bindings: bindings, library: context.library, libraryLoader: context.libraryLoader, variables: context.variables,
                network: context.network, cookies: context.cookies, interaction: context.interaction)
            if let result, !(result is NSNull) { request.url = try BookReader.resolve(HTMLRules.scriptString(result), base: base) }
        }
        let enabled: Bool
        if let value = options["webView"], !(value is NSNull) {
            if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() { enabled = number.boolValue }
            else if let text = value as? String { enabled = text != "" && text != "false" }
            else { enabled = true }
        } else { enabled = false }
        var web: ReaderWebOptions?
        if enabled {
            let delay: Int
            if let value = options["webViewDelayTime"], !(value is NSNull) {
                if let text = value as? String, let parsed = Int(text) { delay = parsed }
                else if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                        number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
                        number.doubleValue >= Double(Int32.min), number.doubleValue <= Double(Int32.max) { delay = number.intValue }
                else { throw ReaderError.configuration(field + ".webViewDelayTime 需要整数毫秒") }
            } else { delay = 0 }
            web = try ReaderWebOptions(javascript: stringOption("webJs"), delayMilliseconds: delay)
        }
        return ReaderRequestPlan(request: request, web: web, field: field, headerOverrides:Set(requestHeaders.keys.map { $0.lowercased() }))
    }
}
