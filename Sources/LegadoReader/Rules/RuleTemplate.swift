import Foundation

/// Field templates produce literal text. Explicit script rules insert their templates before execution.
enum RuleTemplate {
    enum Part { case literal(String), expression(String), variable(String) }

    static func isRule(_ expression: String) -> Bool {
        ["@", "$.", "$[", "//"].contains { expression.hasPrefix($0) }
    }

    static func parse(_ text: String) throws -> [Part]? {
        guard text.contains("{{") || text.contains("{$.") || text.contains("{$[") || text.contains("@get:{") || text.contains("{baseUrl}") else { return nil }
        guard text.utf8.count <= 256 * 1024 else { throw ReaderError.unsupported("字段模板过大") }
        let chars = Array(text)
        var parts: [Part] = []; var cursor = 0; var literalStart = 0
        while cursor + 1 < chars.count {
            if cursor + 9 <= chars.count, String(chars[cursor..<(cursor + 9)]) == "{baseUrl}" {
                parts.append(.literal(String(chars[literalStart..<cursor])))
                parts.append(.expression("baseUrl"))
                cursor += 9
                literalStart = cursor
                continue
            }
            let variable = cursor + 6 <= chars.count && String(chars[cursor..<min(cursor + 6, chars.count)]) == "@get:{"
            let doubleBrace = chars[cursor] == "{" && chars[cursor + 1] == "{"
            let jsonBrace = chars[cursor] == "{" && chars[cursor + 1] == "$" && cursor + 2 < chars.count
                && (chars[cursor + 2] == "." || chars[cursor + 2] == "[")
            guard doubleBrace || jsonBrace || variable else { cursor += 1; continue }
            let delimiter = variable ? 6 : doubleBrace ? 2 : 1
            parts.append(.literal(String(chars[literalStart..<cursor])))
            cursor += delimiter
            let start = cursor
            var braces = 0; var quote: Character?; var escaped = false; var closed = false
            while cursor < chars.count {
                let char = chars[cursor]
                if escaped { escaped = false; cursor += 1; continue }
                if let current = quote {
                    if char == "\\" { escaped = true }
                    else if char == current { quote = nil }
                } else if char == "\"" || char == "'" || char == "`" { quote = char }
                else if doubleBrace && char == "/" && isRegexLiteralStart(in: chars, at: cursor, expressionStart: start) {
                    if let regexEnd = scanRegexLiteralEnd(in: chars, from: cursor) {
                        cursor = regexEnd + 1
                        continue
                    }
                }
                else if char == "{" { braces += 1 }
                else if char == "}" {
                    if braces > 0 { braces -= 1 }
                    else if jsonBrace || variable || (cursor + 1 < chars.count && chars[cursor + 1] == "}") { closed = true; break }
                    else { throw ReaderError.unsupported("字段模板括号不匹配") }
                }
                cursor += 1
            }
            guard closed else { throw ReaderError.unsupported("字段模板未闭合") }
            let expression = String(chars[start..<cursor]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !expression.isEmpty else { throw ReaderError.unsupported("字段模板表达式为空") }
            parts.append(variable ? .variable(expression) : .expression(expression))
            guard parts.count <= 256 else { throw ReaderError.unsupported("字段模板表达式超过 128 项") }
            cursor += doubleBrace ? 2 : 1; literalStart = cursor
        }
        parts.append(.literal(String(chars[literalStart...])))
        return parts
    }

    private static func isRegexLiteralStart(in chars: [Character], at index: Int, expressionStart: Int) -> Bool {
        guard index + 1 < chars.count else { return false }
        let next = chars[index + 1]
        guard next != "/" && next != "*" else { return false }
        var back = index - 1
        while back >= expressionStart && chars[back].isWhitespace {
            back -= 1
        }
        guard back >= expressionStart else { return true }
        let prev = chars[back]
        if "(,=:[!&|?;{+-*%~^<>".contains(prev) { return true }
        if prev.isLetter || prev == "_" || prev == "$" {
            var wordStart = back
            while wordStart > expressionStart {
                let c = chars[wordStart - 1]
                if c.isLetter || c.isNumber || c == "_" || c == "$" { wordStart -= 1 }
                else { break }
            }
            let word = String(chars[wordStart...back])
            return ["return", "typeof", "void", "delete", "in", "instanceof", "case", "throw", "new", "else"].contains(word)
        }
        return false
    }

    private static func scanRegexLiteralEnd(in chars: [Character], from slashIndex: Int) -> Int? {
        var cursor = slashIndex + 1
        var inClass = false
        while cursor < chars.count {
            let c = chars[cursor]
            if c == "\\" {
                cursor += 2
                continue
            }
            if c == "[" { inClass = true }
            else if c == "]", inClass { inClass = false }
            else if c == "/", !inClass { return cursor }
            else if c == "\n" || c == "\r" { return nil }
            cursor += 1
        }
        return nil
    }

    static func render(_ parts: [Part], variable: ((String) throws -> String)? = nil, evaluate: (String) throws -> String) throws -> String {
        var output = ""
        for part in parts {
            let value: String
            switch part {
            case .literal(let text): value = text
            case .expression(let expression): value = try evaluate(expression)
            case .variable(let key):
                guard let variable else { throw ReaderError.unsupported("缺少变量上下文") }
                value = try variable(key)
            }
            guard output.utf8.count + value.utf8.count <= 8 * 1024 * 1024 else {
                throw ReaderError.unsupported("字段模板输出超过 8 MiB")
            }
            output += value
        }
        return output
    }
}
