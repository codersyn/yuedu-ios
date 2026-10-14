import Foundation

public enum SourceHeaders {
    public static func decode(_ value: Any?) throws -> [String: String] {
        guard let value, !(value is NSNull) else { return [:] }
        let object: Any
        if let text = value as? String {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
            guard let json = try? SourceStringMap.pairsJSON(text),
                  let data = json.data(using: .utf8),
                  let pairs = try? JSONSerialization.jsonObject(with: data) as? [[Any]] else {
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
                  !value.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }),
                  !["host", "content-length", "transfer-encoding"].contains(name.lowercased()),
                  names.insert(name.lowercased()).inserted else { throw HeaderError.invalidField }
            if name.lowercased() == "connection",
               !["keep-alive", "close"].contains(value.trimmingCharacters(in: .whitespaces).lowercased()) {
                throw HeaderError.unsupportedConnection
            }
        }
        return map
    }

    public enum HeaderError: Error, LocalizedError {
        case dynamicOrInvalid, invalidField, unsupportedProxy, unsupportedConnection
        public var errorDescription: String? {
            switch self {
            case .dynamicOrInvalid: return "请求头未能解析为字符串键值对象，可能包含不支持的语法或非字符串值。"
            case .invalidField: return "header 包含无效、重复或由网络库管理的字段。"
            case .unsupportedProxy: return "header.proxy 是阅读的代理配置，当前尚未实现；不会将代理地址作为请求头发送。"
            case .unsupportedConnection: return "Connection 目前只支持 keep-alive 或 close；其他连接指令尚未兼容。"
            }
        }
    }
}
