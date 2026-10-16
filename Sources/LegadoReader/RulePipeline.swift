import Foundation
import SwiftSoup

/// A tagged script can transform the input type before the next extraction rule.
enum RulePipeline {
    static func split(_ rule: String) throws -> (prefix: String, code: String, suffix: String)? {
        guard let script = RuleSyntax.firstScript(rule), !script.isInline else { return nil }
        let suffix = script.suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !suffix.isEmpty else { return nil }
        return (script.prefix, script.code, suffix)
    }

    static func transformed(_ code: String, prefix: String, node: RuleNode, context: RuleContext, listInput: Bool = false, isURL: Bool = false) throws -> RuleNode {
        let output: Any?
        let base: URL
        switch node {
        case .page(let text, let url):
            base = url
            let input = try prefix.isEmpty ? text : ReaderRules.string(prefix, in: node, context: context, isURL: isURL)
            let script = try listInput ? code : ReaderRules.scriptCode(code, result: input, node: node, context: context)
            output = try ReaderRules.evaluateText(script, result: input, text: text, base: base, context: context)
        case .captures(let groups, let url):
            base = url
            let input: Any = try prefix.isEmpty ? groups : ReaderRules.string(prefix, in: node, context: context)
            let script = try listInput ? code : ReaderRules.scriptCode(code, result: input, node: node, context: context)
            output = try ReaderRules.evaluateText(script, result: input, text: "", base: base, context: context)
        case .html(let element):
            guard let url = URL(string: element.getBaseUri()) else { throw ReaderError.invalidURL }
            base = url
            let input: Any
            if !prefix.isEmpty, listInput {
                input = ScriptRuleList.html(try HTMLRules.nodes(prefix, in: element, context: context).map { try $0.outerHtml() })
            } else { input = try prefix.isEmpty ? element.outerHtml() : ReaderRules.string(prefix, in: node, context: context, isURL: isURL) }
            let script = try listInput ? code : ReaderRules.scriptCode(code, result: input, node: node, context: context)
            output = try HTMLRules.evaluate(script, result: input, root: element, context: context)
        case .json(let value, let url, _):
            base = url
            let input: Any
            if !prefix.isEmpty, listInput {
                input = ScriptRuleList.json(try ReaderRules.nodes(prefix, in: node, context: context).map { selected in
                    guard case .json(let item, _, _) = selected else { throw ReaderError.unsupported("JSON 列表前置规则返回 HTML") }
                    return item
                })
            } else {
                input = try prefix.isEmpty ? String(decoding: JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
                    : ReaderRules.string(prefix, in: node, context: context)
            }
            let script = try listInput ? code : ReaderRules.scriptCode(code, result: input, node: node, context: context)
            output = try ReaderRules.evaluateJSON(script, result: input, base: base, context: context, source: value)
        }
        guard let output, !(output is NSNull) else { throw ReaderError.empty("JS 转换结果") }
        if let text = output as? String {
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ReaderError.empty("JS 转换结果") }
            return try ReaderRules.document(text, base: base)
        }
        return .json(output, base)
    }

    static func nested(_ context: RuleContext) throws -> RuleContext {
        guard context.depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
        var next = context; next.depth += 1
        return next
    }
}
