import Foundation

public enum SourceHeaders {
    public static func decode(_ value: Any?) throws -> [String: String] {
        guard let value, !(value is NSNull) else { return [:] }
        let object: Any
        if let text = value as? String {
            let trimChars = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}\u{200b}"))
            let trimmed = text.trimmingCharacters(in: trimChars)
            if trimmed.isEmpty { return [:] }
            var decodedPairs: [[Any]]?
            if let json = try? SourceStringMap.pairsJSON(trimmed),
               let data = json.data(using: .utf8),
               let pairs = try? JSONSerialization.jsonObject(with: data) as? [[Any]] {
                decodedPairs = pairs
            } else if !trimmed.hasPrefix("{"), (trimmed.hasPrefix("\"") || trimmed.hasPrefix("'")), trimmed.contains(":"),
                      let json = try? SourceStringMap.pairsJSON("{" + trimmed + "}"),
                      let data = json.data(using: .utf8),
                      let pairs = try? JSONSerialization.jsonObject(with: data) as? [[Any]] {
                decodedPairs = pairs
            } else if trimmed.hasPrefix("Mozilla/"),
                      !trimmed.unicodeScalars.contains(where: { ($0.value < 32 && $0.value != 9) || $0.value == 127 }) {
                decodedPairs = [["User-Agent", trimmed]]
            } else if trimmed.hasPrefix("{"), trimmed.hasSuffix("}"),
                      !trimmed.unicodeScalars.contains(where: { ($0.value < 32 && $0.value != 9) || $0.value == 127 }),
                      let colon = trimmed.firstIndex(of: ":") {
                let rawKey = trimmed[trimmed.index(after: trimmed.startIndex)..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
                let rawValue = trimmed[trimmed.index(after: colon)..<trimmed.index(before: trimmed.endIndex)].trimmingCharacters(in: .whitespacesAndNewlines)
                if !rawKey.contains("\""), !rawKey.contains("'"), rawKey == "User-Agent", rawValue.hasPrefix("Mozilla/") {
                    decodedPairs = [["User-Agent", rawValue]]
                }
            }
            guard let pairs = decodedPairs else {
                throw HeaderError.dynamicOrInvalid
            }
            var fields: [String: String] = [:]
            for pair in pairs {
                guard pair.count == 2, let name = pair[0] as? String, let value = pair[1] as? String else { throw HeaderError.dynamicOrInvalid }
                fields[name] = value
            }
            object = fields
        } else { object = value }
        guard let map = object as? [String: String] else { throw HeaderError.dynamicOrInvalid }
        let allowed = CharacterSet(charactersIn: "!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var names = Set<String>()
        for (name, value) in map {
            // Legado consumes this as a transport setting, never as an HTTP header.
            if name == "proxy" { throw HeaderError.unsupportedProxy }
            guard !name.isEmpty, name.unicodeScalars.allSatisfy(allowed.contains),
                  !value.unicodeScalars.contains(where: { ($0.value < 32 && $0.value != 9) || $0.value == 127 }),
                  !["content-length", "transfer-encoding"].contains(name.lowercased()),
                  names.insert(name.lowercased()).inserted else { throw HeaderError.invalidField }
            if name.lowercased() == "host" { _ = try authority(value) }
            if name.lowercased() == "connection",
               !["keep-alive", "close"].contains(value.trimmingCharacters(in: .whitespaces).lowercased()) {
                throw HeaderError.unsupportedConnection
            }
        }
        return map
    }

    /// Native plain HTTP can send a virtual Host; TLS and browser transports
    /// require separate verification. All paths retain field syntax checks.
    public static func validateRequest(_ request: URLRequest, allowHTTPVirtualHost: Bool = false) throws {
        let fields = try decode(request.allHTTPHeaderFields)
        guard let value = fields.first(where: { $0.key.lowercased() == "host" })?.value else { return }
        let specified = try authority(value)
        guard let url = request.url,
              let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?.host else { throw HeaderError.invalidField }
        if allowHTTPVirtualHost, url.scheme?.lowercased() == "http" { return }
        let defaultPort = url.scheme?.lowercased() == "https" ? 443 : 80
        guard specified.host?.lowercased() == target.lowercased(),
              (specified.port ?? defaultPort) == (url.port ?? defaultPort) else { throw HeaderError.unsupportedHost }
    }

    private static func authority(_ value: String) throws -> URLComponents {
        guard !value.isEmpty, !value.contains("%"),
              !value.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }),
              let parsed = URLComponents(string: "//" + value), let host = parsed.host, !host.isEmpty,
              parsed.user == nil, parsed.password == nil, parsed.path.isEmpty,
              parsed.query == nil, parsed.fragment == nil,
              parsed.port.map({ (0...65535).contains($0) }) ?? true else { throw HeaderError.invalidField }
        return parsed
    }

    public enum HeaderError: Error, LocalizedError {
        case dynamicOrInvalid, invalidField, unsupportedProxy, unsupportedConnection, unsupportedHost
        public var errorDescription: String? {
            switch self {
            case .dynamicOrInvalid: return "请求头未能解析为字符串键值对象，可能包含不支持的语法或非字符串值。"
            case .invalidField: return "header 包含无效、重复或由网络库管理的字段。"
            case .unsupportedProxy: return "header.proxy 是阅读的代理配置，当前尚未实现；不会将代理地址作为请求头发送。"
            case .unsupportedConnection: return "Connection 目前只支持 keep-alive 或 close；其他连接指令尚未兼容。"
            case .unsupportedHost: return "Host 与最终请求主机或端口不同；HTTPS 或网页宿主的自定义虚拟主机尚未兼容，不能据此判定书源规则无效。"
            }
        }
    }
}
