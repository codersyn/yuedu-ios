import Foundation

public enum SourceHeaders {
    public static func decode(_ value: Any?) throws -> [String: String] {
        guard let value, !(value is NSNull) else { return [:] }
        let object: Any
        if let text = value as? String {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
            guard let parsed = try? SourceRuleJSON.decode(text) else {
                throw HeaderError.dynamicOrInvalid
            }
            object = parsed
        } else { object = value }
        guard let map = object as? [String: String] else { throw HeaderError.dynamicOrInvalid }
        let allowed = CharacterSet(charactersIn: "!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var names = Set<String>()
        for (name, value) in map {
            guard !name.isEmpty, name.unicodeScalars.allSatisfy(allowed.contains),
                  !value.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }),
                  !["host", "content-length", "transfer-encoding", "connection"].contains(name.lowercased()),
                  names.insert(name.lowercased()).inserted else { throw HeaderError.invalidField }
        }
        return map
    }

    public enum HeaderError: Error, LocalizedError {
        case dynamicOrInvalid, invalidField
        public var errorDescription: String? {
            switch self {
            case .dynamicOrInvalid: return "请求头未能解析为字符串键值对象，可能包含不支持的语法或非字符串值。"
            case .invalidField: return "header 包含无效、重复或由网络库管理的字段。"
            }
        }
    }
}
