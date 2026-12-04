import Foundation

enum VariableRules {
    static func extract(_ rule: String) throws -> (rule: String, values: [(String, String)]) {
        guard rule.contains("@put:") else { return (rule, []) }
        // Directives inside JavaScript are handled when its prefix is evaluated.
        let head = RuleSyntax.split(rule, by: "@js:", limit: 2)
        let tagged = RuleSyntax.split(head[0], by: "<js>", limit: 2)
        var remaining = tagged[0]; var cleaned = ""; var values: [(String, String)] = []
        while true {
            let parts = RuleSyntax.split(remaining, by: "@put:", limit: 2)
            cleaned += parts[0]
            guard parts.count == 2 else { break }
            let body = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard body.first == "{" else { throw ReaderError.unsupported("@put 对象未开始") }
            // Split at the outer closing brace, ignoring quoted selectors and JS objects.
            let segments = RuleSyntax.split(String(body.dropFirst()), by: "}", limit: 2)
            guard segments.count == 2 else { throw ReaderError.unsupported("@put 对象未闭合") }
            for entry in RuleSyntax.split(segments[0], by: ",") where !entry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let pair = RuleSyntax.split(entry, by: ":", limit: 2)
                guard pair.count == 2 else { throw ReaderError.unsupported("@put 需要键和提取规则") }
                func decoded(_ input: String) throws -> String {
                    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.hasPrefix("\"") {
                        guard let value = try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]) as? String else {
                            throw ReaderError.unsupported("@put 字符串")
                        }
                        return value
                    }
                    if text.hasPrefix("'") {
                        guard text.hasSuffix("'"), text.count >= 2, !text.dropFirst().dropLast().contains("'") else { throw ReaderError.unsupported("@put 单引号字符串") }
                        return String(text.dropFirst().dropLast())
                    }
                    return text
                }
                let key = try decoded(pair[0]); let value = try decoded(pair[1])
                guard !key.isEmpty, key.utf8.count <= 1024, values.count < 256 else { throw ReaderError.unsupported("@put 键或数量超过限制") }
                values.append((key, value))
            }
            remaining = segments[1]
        }
        if tagged.count == 2 { cleaned += "<js>" + tagged[1] }
        if head.count == 2 { cleaned += "@js:" + head[1] }
        return (cleaned, values)
    }

    static func apply(_ values: [(String, String)], in node: RuleNode, context: RuleContext) throws {
        let nested = try RulePipeline.nested(context)
        for (key, rule) in values { try context.variables.put(key, ReaderRules.string(rule, in: node, context: nested)) }
    }
}
