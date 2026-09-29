import Foundation
import SwiftSoup

enum RuleNode {
    case html(Element)
    case json(Any, URL)
}

enum ReaderRules {
    static func document(_ text: String, base: URL) throws -> RuleNode {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            return .json(try JSONSerialization.jsonObject(with: Data(text.utf8)), base)
        }
        return .html(try HTMLRules.document(text, base: base))
    }
    static func validate(_ rule: String) throws {
        if let js = try HTMLRules.script(rule) {
            if !js.prefix.isEmpty { try validate(js.prefix) }
            return
        }
        let extraction = try RuleSyntax.regexParts(rule)[0]
        if let template = try RuleTemplate.parse(extraction) {
            for case .expression(let expression) in template where RuleTemplate.isRule(expression) {
                try validate(expression)
            }
            return
        }
        for op in ["||", "&&", "%%"] {
            let parts = RuleSyntax.split(extraction, by: op)
            if parts.count > 1 { for part in parts { try validate(part) }; return }
        }
        if extraction.hasPrefix("$") || extraction.lowercased().hasPrefix("@json:") {
            for part in RuleSyntax.split(extraction, by: "||") { _ = try JSONPath.parse(part) }
        } else { try HTMLRules.validate(rule) }
    }
    static func nodes(_ rule: String, in node: RuleNode, context: RuleContext) throws -> [RuleNode] {
        switch node {
        case .html(let element): return try HTMLRules.nodes(rule, in: element, context: context).map(RuleNode.html)
        case .json(let value, let base):
            guard !rule.isEmpty else { throw ReaderError.missing("JSON 列表规则") }
            let selected: [Any]
            if let js = try HTMLRules.script(rule) {
                guard js.prefix.isEmpty else { throw ReaderError.unsupported("JSON 列表 JS 前置链") }
                let raw = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
                let output = try evaluateJSON(js.code, result: raw, base: base, context: context)
                selected = output.map { $0 as? [Any] ?? [$0] } ?? []
            } else {
                for op in ["||", "&&", "%%"] {
                    let parts = RuleSyntax.split(rule, by: op)
                    if parts.count > 1 {
                        var groups: [[RuleNode]] = []; var count = 0
                        for part in parts {
                            let group = try nodes(part, in: node, context: context)
                            if op == "||", !group.isEmpty { return group }
                            count += group.count
                            guard count <= 10000 else { throw ReaderError.unsupported("JSON 列表过大") }
                            groups.append(group)
                        }
                        if op == "||" { return [] }
                        if op == "&&" { return groups.flatMap { $0 } }
                        return (0..<(groups.map(\.count).max() ?? 0)).flatMap { i in groups.compactMap { i < $0.count ? $0[i] : nil } }
                    }
                }
                selected = try JSONPath.query(rule, in: value).flatMap { $0 as? [Any] ?? [$0] }
            }
            guard selected.count <= 10000 else { throw ReaderError.unsupported("JSON 列表过大") }
            return selected.map { .json($0, base) }
        }
    }
    static func string(_ rule: String, in node: RuleNode, context: RuleContext) throws -> String {
        guard !rule.isEmpty else { return "" }
        switch node {
        case .html(let element): return try HTMLRules.string(rule, in: element, context: context)
        case .json(let value, let base):
            if let js = try HTMLRules.script(rule) {
                let input: String
                if js.prefix.isEmpty { input = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self) }
                else { input = try string(js.prefix, in: node, context: context) }
                return try HTMLRules.scriptString(evaluateJSON(js.code, result: input, base: base, context: context))
            }
            let regex = try RuleSyntax.regexParts(rule)
            if regex.count > 1 { return try RuleSyntax.replace(string(regex[0], in: node, context: context), parts: regex) }
            for op in ["||", "&&"] {
                let parts = RuleSyntax.split(rule, by: op)
                if parts.count > 1 {
                    var values: [String] = []
                    for part in parts {
                        let result = try string(part, in: node, context: context)
                        if op == "||", !result.isEmpty { return result }
                        values.append(result)
                    }
                    return op == "||" ? "" : values.joined(separator: "\n")
                }
            }
            if let template = try RuleTemplate.parse(rule) {
                guard context.depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
                var nested = context; nested.depth += 1
                let raw = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
                return try RuleTemplate.render(template) { expression in
                    if RuleTemplate.isRule(expression) { return try string(expression, in: node, context: nested) }
                    return try HTMLRules.scriptString(evaluateJSON(expression, result: raw, base: base, context: nested))
                }
            }
            return try HTMLRules.scriptString(JSONPath.query(rule, in: value))
        }
    }
    private static func evaluateJSON(_ code: String, result: String, base: URL, context: RuleContext) throws -> Any? {
        guard context.depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
        var nested = context; nested.depth += 1
        return try ScriptRuntime.evaluate(code, result: result, baseURL: base.absoluteString,
            bindings: context.bindings, library: context.library,
            extract: { rule, text, _ in
                let value = (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])) ?? text
                return try string(rule, in: .json(value, base), context: nested)
            })
    }

    static func content(_ rule: String, in node: RuleNode, context: RuleContext) throws -> String {
        if case .html(let element) = node { return try HTMLRules.content(rule, in: element, context: context) }
        let value = try string(rule, in: node, context: context)
        if value.contains("<p") || value.contains("<br") || value.contains("<div") {
            return try HTMLRules.content("body@text", in: SwiftSoup.parse(value), context: context)
        }
        return value
    }
}
