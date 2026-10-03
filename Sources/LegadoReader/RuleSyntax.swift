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
        let replacement = parts.count > 2 ? parts[2] : ""
        let onlyFirst = parts.count > 3
        guard parts[1].utf8.count <= 8192, text.utf8.count <= 8 * 1024 * 1024,
              replacement.utf8.count <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("正则模式、输入或替换文本超过限制") }
        let deadline = Date().addingTimeInterval(2)
        let info = JavaRegexReplacement.pattern(parts[1])
        func fallback() throws -> String {
            onlyFirst ? replacement : try JavaRegexReplacement.literal(text, pattern: parts[1], replacement: replacement, deadline: deadline)
        }
        if info.invalid { return try fallback() }
        let regex: NSRegularExpression
        do { regex = try NSRegularExpression(pattern: parts[1]) }
        catch { throw ReaderError.unsupported("Java／ICU 正则语法差异尚待对照，不能将此模式认定为无效") }
        var matches: [NSTextCheckingResult] = []; var expired = false
        regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            if Date() > deadline { expired = true; stop.pointee = true; return }
            if let match {
                guard matches.count < 100000 else { expired = true; stop.pointee = true; return }
                matches.append(match); if onlyFirst { stop.pointee = true }
            }
        }
        guard !expired else { throw ReaderError.unsupported("正则执行超时或匹配数量超限") }
        if onlyFirst {
            guard let match = matches.first else { return "" }
            let extracted = (text as NSString).substring(with: match.range)
            var inner: NSTextCheckingResult?
            regex.enumerateMatches(in: extracted, options: [.reportProgress], range: NSRange(extracted.startIndex..., in: extracted)) { match, _, stop in
                if Date() > deadline { expired = true; stop.pointee = true }
                else if let match { inner = match; stop.pointee = true }
            }
            guard !expired else { throw ReaderError.unsupported("子串正则执行超时") }
            guard let inner else { return extracted }
            do {
                let expanded = try JavaRegexReplacement.expand(replacement, match: inner, source: extracted as NSString, info: info, deadline: deadline)
                let output = NSMutableString(string: extracted)
                guard output.length - inner.range.length + (expanded as NSString).length <= 16 * 1024 * 1024 else { throw ReaderError.unsupported("替换结果过大") }
                output.replaceCharacters(in: inner.range, with: expanded); return output as String
            } catch JavaRegexReplacement.Invalid.template { return try fallback() }
        }
        let output = NSMutableString(string: text)
        do {
            for match in matches.reversed() {
                let expanded = try JavaRegexReplacement.expand(replacement, match: match, source: text as NSString, info: info, deadline: deadline)
                guard output.length - match.range.length + (expanded as NSString).length <= 16 * 1024 * 1024 else { throw ReaderError.unsupported("替换结果过大") }
                output.replaceCharacters(in: match.range, with: expanded)
            }
        } catch JavaRegexReplacement.Invalid.template { return try fallback() }
        return output as String
    }
}
