import Foundation

enum RegexRules {
    private static let capture = try! NSRegularExpression(pattern: #"\$[0-9]{1,2}"#)
    static func hasCapture(_ rule: String) -> Bool {
        capture.firstMatch(in: rule, range: NSRange(rule.startIndex..., in: rule)) != nil
    }
    static func validate(_ rule: String) throws {
        let text = String(rule.dropFirst())
        let script = try HTMLRules.script(text)
        let patterns = (script?.prefix ?? text).components(separatedBy: "&&").filter { !$0.isEmpty }
        guard !patterns.isEmpty, patterns.count <= 32 else { throw ReaderError.unsupported("正则列表段数须为 1 至 32") }
        for pattern in patterns {
            guard pattern.utf8.count <= 8192 else { throw ReaderError.unsupported("正则列表模式超过 8 KiB") }
            _ = try NSRegularExpression(pattern: pattern)
        }
    }
    static func nodes(_ rule: String, text: String, base: URL, context: RuleContext) throws -> [RuleNode] {
        try validate(rule)
        guard text.utf8.count <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("正则列表输入超过 8 MiB") }
        let body = String(rule.dropFirst()), script = try HTMLRules.script(body)
        let patterns = (script?.prefix ?? body).components(separatedBy: "&&").filter { !$0.isEmpty }
        var input = text; var rows: [[String]] = []; var outputBytes = 0
        let deadline = Date().addingTimeInterval(2)
        for (index, pattern) in patterns.enumerated() {
            let regex = try NSRegularExpression(pattern: pattern)
            let source = input as NSString
            var exceeded = false; var count = 0; var intermediate = ""; var intermediateBytes = 0
            regex.enumerateMatches(in: input, options: [.reportProgress], range: NSRange(input.startIndex..., in: input)) { match, _, stop in
                if Date() > deadline || count >= 10000 { exceeded = true; stop.pointee = true; return }
                guard let match else { return }; count += 1
                if index == patterns.count - 1 {
                    let row = (0..<match.numberOfRanges).map { i in
                        let range = match.range(at: i)
                        return range.location == NSNotFound ? "" : source.substring(with: range)
                    }
                    outputBytes += row.reduce(0) { $0 + $1.utf8.count }
                    if outputBytes > 8 * 1024 * 1024 { exceeded = true; stop.pointee = true }
                    else { rows.append(row) }
                } else {
                    let value = source.substring(with: match.range)
                    intermediateBytes += value.utf8.count
                    if intermediateBytes > 8 * 1024 * 1024 { exceeded = true; stop.pointee = true }
                    else { intermediate += value }
                }
            }
            guard !exceeded else { throw ReaderError.unsupported("正则列表执行时间／匹配数量／输出超限") }
            input = intermediate
        }
        if let script {
            guard let output = try ReaderRules.evaluateText(script.code, result: rows, text: text, base: base, context: context) else { return [] }
            guard let transformed = output as? [[String]], transformed.count <= 10000 else { throw ReaderError.unsupported("正则列表 JS 必须返回捕获组列表") }
            rows = transformed
        }
        return rows.map { .captures($0, base) }
    }

    static func string(_ rule: String, groups: [String]?, base: URL, context: RuleContext) throws -> String {
        if let script = try HTMLRules.script(rule) {
            let input: Any = script.prefix.isEmpty ? groups ?? [] : try string(script.prefix, groups: groups, base: base, context: context)
            return try HTMLRules.scriptString(ReaderRules.evaluateText(script.code, result: input, text: "", base: base, context: context))
        }
        var parts = try RuleSyntax.regexParts(rule)
        for i in 0..<min(parts.count, 3) {
            func substitute(_ text: String) -> String {
                let raw = text as NSString, output = NSMutableString(string: text)
                for match in capture.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                    let token = raw.substring(with: match.range), index = Int(token.dropFirst())!
                    if let groups, index > 0 { output.replaceCharacters(in: match.range, with: index < groups.count ? groups[index] : "") }
                }
                return output as String
            }
            if let template = try RuleTemplate.parse(parts[i]) {
                let literalParts = template.map { part -> RuleTemplate.Part in
                    if case .literal(let text) = part { return .literal(substitute(text)) }
                    return part
                }
                parts[i] = try RuleTemplate.render(literalParts, variable: context.variables.get) { code in
                    try HTMLRules.scriptString(ReaderRules.evaluateText(code, result: groups ?? [], text: "", base: base, context: context))
                }
            } else { parts[i] = substitute(parts[i]) }
        }
        return try RuleSyntax.replace(parts[0], parts: parts)
    }
}
