import Foundation

enum ReaderBookMetadata {
    static func name(_ value: String) throws -> String {
        try format(value, pattern: #"\s+作\s*者.*|\s+\S+\s+著"#)
    }
    static func author(_ value: String) throws -> String {
        try format(value, pattern: #"^\s*作\s*者[:：\s]+|\s+著"#)
    }
    private static func format(_ value: String, pattern: String) throws -> String {
        let result = try RuleSyntax.replace(value, parts: ["", pattern, ""]) as NSString
        var start = 0, end = result.length
        while start < end, result.character(at: start) <= 32 { start += 1 }
        while end > start, result.character(at: end - 1) <= 32 { end -= 1 }
        return result.substring(with: NSRange(location: start, length: end - start))
    }
}
