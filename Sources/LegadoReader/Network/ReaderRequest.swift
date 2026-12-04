import Foundation
import CoreFoundation
import LegadoImport

enum ReaderRequest {
    static let supportedOptions: Set<String> = ["method", "body", "headers", "charset", "js", "webView", "webJs", "webViewDelayTime"]
    static let originalOptions = supportedOptions.union(["origin", "retry", "type", "serverID"])
    private static let optionMarker = try! NSRegularExpression(pattern: #",\s*(?=\{)"#)
    private static let pageMarker = try! NSRegularExpression(pattern: #"<([^<>]*?)>"#)

    static func optionParts(_ text: String) -> (address: String, suffix: String) {
        guard let match = optionMarker.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return (text, "") }
        let ns = text as NSString
        return (ns.substring(to: match.range.location), ns.substring(from: match.range.location))
    }
    static func encoding(_ name: String) throws -> String.Encoding { try ReaderCharset.encoding(name) }
    static func encoded(_ text: String, charset: String) throws -> Data { try ReaderCharset.encoded(text, charset: charset) }
    static func decoded(_ data: Data, charset: String) throws -> String? { try ReaderCharset.decoded(data, charset: charset) }

    static func decode(_ data: Data, declared: String?) throws -> String {
        let data = data.starts(with: [0xef, 0xbb, 0xbf]) ? Data(data.dropFirst(3)) : data
        if let declared, !declared.isEmpty { return try ReaderHTTPText.decode(data, charset: declared) }
        let prefix = String(decoding: data.prefix(16384), as: UTF8.self)
        let regex = try NSRegularExpression(pattern: #"(?i)<meta\b[^>]*charset\s*=\s*["']?\s*([a-zA-Z0-9_-]+)"#)
        if let match = regex.firstMatch(in: prefix, range: NSRange(prefix.startIndex..., in: prefix)) {
            let charset = (prefix as NSString).substring(with: match.range(at: 1))
            return try ReaderHTTPText.decode(data, charset: charset)
        }
        if let decoded = String(data: data, encoding: .utf8) { return decoded }
        if let gbEncoding = try? ReaderCharset.encoding("gb18030"),
           let gbText = String(data: data, encoding: gbEncoding) { return gbText }
        return String(decoding: data, as: UTF8.self)
    }

    private static func jsonParameters(_ text: String, page: Int?) -> String {
        // Preserve quoted templates for the existing single-pass substitution.
        // Bare page placeholders are numeric; bare key placeholders are strings.
        var output = "", index = text.startIndex
        var quote: Character?, escaped = false
        while index < text.endIndex {
            let char = text[index]
            if let current = quote {
                output.append(char)
                if escaped { escaped = false }
                else if char == "\\" { escaped = true }
                else if char == current { quote = nil }
                index = text.index(after: index)
            } else if text[index...].hasPrefix("{{page}}") {
                output += page.map(String.init) ?? "null"
                index = text.index(index, offsetBy: 8)
            } else if text[index...].hasPrefix("{{key}}") {
                output += "\"{{key}}\""
                index = text.index(index, offsetBy: 7)
            } else {
                output.append(char)
                if char == "\"" || char == "'" { quote = char }
                index = text.index(after: index)
            }
        }
        return output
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
        let tokenPrefix = "\u{e000}" + UUID().uuidString + ":"
        let tokenPattern = try NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: tokenPrefix) + #"\d+\x{e001}"#)
        var values: [String: String] = [:]
        var valueBytes = 0
        func prepare(_ text: String) throws -> String {
            guard let parts = try RuleTemplate.parse(text) else { return text }
            func store(_ value: String) throws -> String {
                let bytes = value.utf8.count
                guard values.count < 128, bytes <= 1024 * 1024 - valueBytes else {
                    throw ReaderError.unsupported(field + " 请求模板求值超过限制")
                }
                let token = tokenPrefix + String(values.count) + "\u{e001}"
                valueBytes += bytes; values[token] = value; return token
            }
            return try RuleTemplate.render(parts, variable: { try store(context.variable($0)) }) { code in
                if code == "key" || code == "page" { return "{{" + code + "}}" }
                let result = try ScriptRuntime.evaluate(code, baseURL: base.absoluteString, bindings: bindings,
                    library: context.library, libraryLoader: context.libraryLoader, variables: context.variables,
                    network: context.network, cookies: context.cookies, interaction: context.interaction)
                return try store(HTMLRules.scriptString(result))
            }
        }
        func restore(_ text: String) -> String {
            let original = text as NSString, output = NSMutableString(string: text)
            for match in tokenPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                if let value = values[original.substring(with: match.range)] { output.replaceCharacters(in: match.range, with: value) }
            }
            return output as String
        }
        let urlText = try prepare(parts.address)
        var options: [String: Any] = [:]
        if !parts.suffix.isEmpty {
            let json = String(parts.suffix.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                guard let object = try SourceRuleJSON.decode(jsonParameters(json, page: page), transformString: prepare) as? [String: Any] else { throw SourceRuleJSON.ParseError.invalid }
                options = object
            } catch { throw ReaderError.rule(field + " 请求参数", error) }
        }
        for key in options.keys.sorted() where originalOptions.contains(key) && !supportedOptions.contains(key) { throw ReaderError.unsupported(field + "." + key) }
        var charset = "utf-8"
        func stringOption(_ key: String, default fallback: String = "") throws -> String {
            guard let value = options[key], !(value is NSNull) else { return fallback }
            guard let text = value as? String else { throw ReaderError.configuration(field + "." + key + " 必须是字符串") }
            return text.isEmpty ? fallback : try expand(text, encodedKey: false)
        }
        var escapedKey: String?
        func encodedKeyword() throws -> String {
            if let escapedKey { return escapedKey }
            let value: String
            if charset.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "escape" {
                let unescaped = Set<UInt16>("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789@*_+-./".utf16)
                value = (keyword ?? "").utf16.map { unit -> String in
                    if unescaped.contains(unit) { return String(UnicodeScalar(unit)!) }
                    return unit <= 0xff ? String(format: "%%%02X", unit) : String(format: "%%u%04X", unit)
                }.joined()
            } else {
                let bytes = try encoded(keyword ?? "", charset: charset)
                value = bytes.map { b -> String in
                    if (65...90).contains(b) || (97...122).contains(b) || (48...57).contains(b) || [45,46,95,126].contains(b) {
                        return String(UnicodeScalar(b))
                    }
                    return String(format: "%%%02X", b)
                }.joined()
            }
            escapedKey = value
            return value
        }
        func expand(_ text: String, encodedKey: Bool = true) throws -> String {
            var value = text
            if let parts = try RuleTemplate.parse(text) {
                value = try RuleTemplate.render(parts, variable: context.variable) { code in
                    if code == "key" { return encodedKey ? try encodedKeyword() : keyword ?? "" }
                    if code == "page" { return page.map(String.init) ?? "" }
                    let result = try ScriptRuntime.evaluate(code, baseURL: base.absoluteString, bindings: bindings, library: context.library, libraryLoader: context.libraryLoader, variables: context.variables, network: context.network, cookies: context.cookies, interaction: context.interaction)
                    return try HTMLRules.scriptString(result)
                }
            }
            value = restore(value)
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
        charset = try stringOption("charset", default: "utf-8")
        var address = try expand(urlText.trimmingCharacters(in: .whitespacesAndNewlines))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if address.isEmpty, ["http", "https"].contains(base.scheme?.lowercased() ?? ""), base.host != "invalid.local" {
            address = base.absoluteString
        }
        var request = URLRequest(url: try BookReader.resolve(address, base: base))
        let method = try stringOption("method", default: "GET").uppercased()
        guard ["GET", "POST"].contains(method) else { throw ReaderError.unsupported("HTTP 方法 \(method)") }
        request.httpMethod = method
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        var requestHeaders: [String: String] = [:]
        for (key, value) in try SourceHeaders.decode(options["headers"]) { requestHeaders[key] = try expand(value, encodedKey: false) }
        for (key, value) in try SourceHeaders.decode(requestHeaders) { request.setValue(value, forHTTPHeaderField: key) }
        if method == "POST", let body = options["body"], !(body is NSNull) {
            let isJSON = !(body is String) || (request.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("application/json") ?? false)
                || (body as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") == true
                || (body as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") == true
            if isJSON {
                let object: Any
                if let text = body as? String {
                    do { object = try SourceRuleJSON.decode(jsonParameters(text, page: page), maximumBytes: 1024 * 1024, fragmentsAllowed: true) }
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
            else if let text = value as? String {
                let text = try expand(text, encodedKey: false)
                enabled = text != "" && text != "false"
            }
            else { enabled = true }
        } else { enabled = false }
        var web: ReaderWebOptions?
        if enabled {
            let delay: Int
            if let value = options["webViewDelayTime"], !(value is NSNull) {
                if let text = value as? String, let parsed = Int(try expand(text, encodedKey: false)) { delay = parsed }
                else if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                        number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
                        number.doubleValue >= Double(Int32.min), number.doubleValue <= Double(Int32.max) { delay = number.intValue }
                else { throw ReaderError.configuration(field + ".webViewDelayTime 需要整数毫秒") }
            } else { delay = 0 }
            web = try ReaderWebOptions(javascript: stringOption("webJs"), delayMilliseconds: delay)
        }
        try SourceHeaders.validateRequest(request, allowHTTPVirtualHost: web == nil)
        return ReaderRequestPlan(request: request, web: web, field: field, headerOverrides:Set(requestHeaders.keys.map { $0.lowercased() }))
    }
}
