import Foundation

public enum SourceHeaders {
    public static func decode(_ value: Any?) throws -> [String: String] {
        guard let value, !(value is NSNull) else { return [:] }
        let object: Any
        if let text = value as? String {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
            guard let data = text.data(using: .utf8), let parsed = try? JSONSerialization.jsonObject(with: data) else {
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
            case .dynamicOrInvalid: return "header 需要静态 JSON 字符串对象；动态脚本请求头尚未支持。"
            case .invalidField: return "header 包含无效、重复或由网络库管理的字段。"
            }
        }
    }
}
