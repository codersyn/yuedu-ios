import Foundation

enum ReaderFlow {
    static func truth(_ text: String) -> Bool {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text == "null" { return false }
        return !["false", "no", "not", "0"].contains(text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
    static func listRule(_ input: String) -> (rule: String, reverse: Bool) {
        var value = input
        let reverse = value.hasPrefix("-")
        if reverse { value.removeFirst() }
        if value.hasPrefix("+") { value.removeFirst() }
        return (value, reverse)
    }
    static func chapterValue(_ chapter: ReaderChapter) -> [String: Any] {
        ["title": chapter.title, "url": chapter.requestLink?.template ?? chapter.url.absoluteString,
         "index": chapter.index, "isVolume": chapter.isVolume, "isVip": chapter.isVip,
         "isPay": chapter.isPay, "tag": chapter.updateTime]
    }

    static func finish(_ input: [ReaderChapter], reverse: Bool, format: String, base: URL, context: RuleContext) throws -> [ReaderChapter] {
        // Original aggregation keeps the last duplicate normally, then restores display order.
        var seen = Set<String>()
        var chapters = (reverse ? input : Array(input.reversed())).filter { seen.insert($0.id).inserted }.reversed().map { $0 }
        for i in chapters.indices { chapters[i].index = i }
        if !format.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            do {
                let code = try HTMLRules.script(format)?.code ?? format
                let literal = String(decoding: try JSONSerialization.data(withJSONObject: [code]), as: UTF8.self)
                let wrapper = """
                (function(entries){var gInt=0,index,chapter,title;return entries.map(function(entry,i){
                  index=i+1;chapter=entry;title=entry.title;
                  var formatted=eval(\(literal)[0]);
                  return formatted==null ? title : String(formatted);
                });})(result)
                """
                let output = try ScriptRuntime.evaluate(wrapper, result: chapters.map(chapterValue), baseURL: base.absoluteString,
                    bindings: context.bindings, library: context.library, libraryLoader: context.libraryLoader,
                    variables: context.variables, network: context.network, cookies: context.cookies, interaction: context.interaction)
                guard let titles = output as? [String], titles.count == chapters.count else { throw ReaderError.configuration("标题格式脚本未返回完整标题列表") }
                for i in chapters.indices { chapters[i].title = titles[i] }
            } catch { throw ReaderError.rule("ruleToc.formatJs", error) }
        }
        let readable = chapters.indices.filter { !chapters[$0].isVolume }
        for (position, i) in readable.enumerated() {
            let next = readable[(position + 1) % readable.count]
            chapters[i].nextChapterLink = try chapters[next].requestLink ?? ReaderLink(chapters[next].url.absoluteString, base: base)
        }
        return chapters
    }

    static func replace(_ body: String, rule: String, base: URL, context: RuleContext) throws -> String {
        guard !rule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return body }
        do {
            let normalized = body.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "\n")
            let output: String
            if let js = try HTMLRules.script(rule), js.prefix.isEmpty {
                output = try HTMLRules.scriptString(ReaderRules.evaluateJSON(js.code, result: normalized, base: base, context: context))
            } else {
                var parts = try RuleSyntax.regexParts(rule)
                guard parts.count > 1 else { throw ReaderError.unsupported("正文替换需要 ## 或 JS 规则") }
                for i in 1..<min(3, parts.count) {
                    if let template = try RuleTemplate.parse(parts[i]) {
                        parts[i] = try RuleTemplate.render(template, variable: context.variables.get) { expression in
                            if RuleTemplate.isRule(expression) { return try ReaderRules.string(expression, in: ReaderRules.document(normalized, base: base), context: context) }
                            return try HTMLRules.scriptString(ReaderRules.evaluateJSON(expression, result: normalized, base: base, context: context))
                        }
                    }
                }
                guard parts[0].isEmpty else { throw ReaderError.unsupported("正文替换前置提取规则") }
                output = try RuleSyntax.replace(normalized, parts: parts)
            }
            guard output.utf8.count <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("正文替换输出超过 8 MiB") }
            guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ReaderError.empty("正文替换结果") }
            return output.components(separatedBy: "\n").map { "　　" + $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "\n")
        } catch { throw ReaderError.rule("ruleContent.replaceRegex", error) }
    }
}
