import Foundation

/// Split operators outside quoted selectors and bracketed expressions.
enum RuleSyntax {
    static func split(_ text: String, by separator: String, limit: Int = Int.max) -> [String] {
        let chars = Array(text), token = Array(separator)
        var result: [String] = []; var start = 0; var i = 0
        var depth = 0; var quote: Character?; var escaped = false
        while i < chars.count {
            let c = chars[i]
            if escaped { escaped = false; i += 1; continue }
            if c == "\\" { escaped = true; i += 1; continue }
            if let q = quote { if c == q { quote = nil }; i += 1; continue }
            if c == "\"" || c == "'" || c == "`" { quote = c; i += 1; continue }
            if depth == 0, result.count + 1 < limit, i + token.count <= chars.count,
               Array(chars[i..<(i + token.count)]) == token {
                result.append(String(chars[start..<i])); i += token.count; start = i; continue
            }
            if c == "[" || c == "(" || c == "{" { depth += 1 }
            if c == "]" || c == ")" || c == "}" { depth -= 1 }
            i += 1
        }
        result.append(String(chars[start..<chars.count])); return result
    }

    static func regexParts(_ rule: String) throws -> [String] {
        let first = split(rule, by: "##", limit: 2)
        guard first.count == 2 else { return first }
        let parts = [first[0]] + first[1].components(separatedBy: "##")
        guard parts.count <= 4 else { throw ReaderError.unsupported("正则替换分隔符") }
        return parts
    }

    static func replace(_ text: String, parts: [String]) throws -> String {
        guard parts.count > 1, !parts[1].isEmpty else { return text }
        let regex = try NSRegularExpression(pattern: parts[1])
        let replacement = parts.count > 2 ? parts[2] : ""
        let onlyFirst = parts.count > 3
        var matches: [NSTextCheckingResult] = []; var expired = false
        let deadline = Date().addingTimeInterval(2)
        regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            if Date() > deadline || matches.count >= 100000 { expired = true; stop.pointee = true; return }
            if let match { matches.append(match); if onlyFirst { stop.pointee = true } }
        }
        guard !expired else { throw ReaderError.unsupported("正则执行超时或匹配数量超限") }
        if onlyFirst {
            guard let match = matches.first else { return "" }
            // Legado's fourth segment extracts the match before replacing it.
            return regex.replacementString(for: match, in: text, offset: 0, template: replacement)
        }
        let output = NSMutableString(string: text)
        for match in matches.reversed() {
            output.replaceCharacters(in: match.range,
                with: regex.replacementString(for: match, in: text, offset: 0, template: replacement))
            guard output.length <= 16 * 1024 * 1024 else { throw ReaderError.unsupported("替换结果过大") }
        }
        return output as String
    }
}
