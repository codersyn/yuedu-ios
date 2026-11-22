import Foundation

/// Static rule configuration only. Source packs and website responses remain strict JSON.
public enum SourceRuleJSON {
    public static func decode(_ text: String, maximumBytes: Int = 65536,
                              fragmentsAllowed: Bool = false,
                              transformString: ((String) throws -> String)? = nil) throws -> Any {
        guard text.utf8.count <= maximumBytes else { throw ParseError.tooLarge }
        var output = ""
        var quote: Character?
        var escaped = false
        for character in text {
            if escaped {
                if quote == "'", character == "'" { output.append(character) }
                else { output.append("\\"); output.append(character) }
                escaped = false
            } else if let delimiter = quote {
                if character == "\\" { escaped = true }
                else if character == delimiter { output.append("\""); quote = nil }
                else if delimiter == "'", character == "\"" { output += "\\\"" }
                else { output.append(character) }
            } else if character == "'" || character == "\"" {
                output.append("\""); quote = character
            } else { output.append(character) }
        }
        if transformString == nil, quote == nil, !escaped,
           let object = try? JSONSerialization.jsonObject(with: Data(output.utf8),
               options: fragmentsAllowed ? [.fragmentsAllowed] : []) { return object }
        let normalized: String
        do { normalized = try SourceStringMap.normalizedJSON(text, maximumBytes: maximumBytes, transformString: transformString) }
        catch SourceStringMap.ParseError.tooLarge { throw ParseError.tooLarge }
        catch is SourceStringMap.ParseError { throw ParseError.invalid }
        do { return try JSONSerialization.jsonObject(with: Data(normalized.utf8),
                options: fragmentsAllowed ? [.fragmentsAllowed] : []) }
        catch { throw ParseError.invalid }
    }

    public enum ParseError: Error, LocalizedError {
        case invalid, tooLarge
        public var errorDescription: String? {
            switch self {
            case .invalid: return "静态规则参数格式无效或包含尚未支持的语法。"
            case .tooLarge: return "静态规则参数超过大小限制。"
            }
        }
    }
}
