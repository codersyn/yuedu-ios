import Foundation
import CoreFoundation
import SwiftSoup

enum ScriptRuleList {
    case html([String])
    case json([Any])
}

struct ScriptRuleElement {
    let element: Element
}

private struct ScriptHTMLInput: Hashable {
    let html: String
    let element: Bool
    let base: String
}

final class ScriptParseCache {
    private var parsed: [ScriptHTMLInput: RuleNode] = [:]
    private var cachedBytes = 0

    func node(_ text: String, element: Bool, base: String) throws -> RuleNode {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !element, trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            guard let url = URL(string: base) else { throw ReaderError.invalidURL }
            return try ReaderRules.document(text, base: url)
        }
        let key = ScriptHTMLInput(html: text, element: element, base: base)
        if let node = parsed[key] { return node }
        let doc = try SwiftSoup.parse(text, base)
        let node = RuleNode.html(element ? (doc.body()?.children().first() ?? doc) : doc)
        let bytes = text.utf8.count + base.utf8.count
        if parsed.count < 32, bytes <= 2 * 1024 * 1024 - cachedBytes {
            parsed[key] = node; cachedBytes += bytes
        }
        return node
    }
}

public struct RuleContext {
    var bindings: [String: Any] = [:]
    var library = ""
    var libraryLoader: ScriptLibraryLoader?
    var jsonPaths = JSONPathCache()
    var depth = 0
    var variables = RuleVariables()
    var network: ScriptNetwork?
    var cookies: HTTPCookieStorage?
    var interaction: ScriptInteraction?
    func variable(_ key: String) throws -> String {
        try RuleVariables.lookup(key, bindings: bindings, variables: variables)
    }
    public init() {}
}

extension HTMLRules {
    static func script(_ rule: String) throws -> (prefix: String, code: String)? {
        guard let script = RuleSyntax.firstScript(rule) else { return nil }
        guard script.suffix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ReaderError.unsupported("JS 标签之后的规则链")
        }
        return (script.prefix, script.code)
    }

    static func evaluate(_ code: String, result: Any, root: Element, context: RuleContext, preserveListCompletion: Bool = false) throws -> Any? {
        guard context.depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
        var nested = context; nested.depth += 1
        let base = root.getBaseUri()
        let parser = ScriptParseCache()
        var bindings = context.bindings
        bindings["src"] = try root.outerHtml()
        return try ScriptRuntime.evaluate(code, result: result, baseURL: base,
            bindings: bindings, library: context.library, libraryLoader: context.libraryLoader, variables: context.variables, network: context.network, cookies: context.cookies, interaction: context.interaction,
            extract: { rule, html, element, base in try ReaderRules.string(rule, in: parser.node(html, element: element, base: base), context: nested) },
            extractURL: { rule, html, element, base in try ReaderRules.string(rule, in: parser.node(html, element: element, base: base), context: nested, isURL: true) },
            strings: { rule, html, element, base in try ReaderRules.strings(rule, in: parser.node(html, element: element, base: base), context: nested) },
            elements: { rule, html, element, base in
                guard case .html(let root) = try parser.node(html, element: element, base: base) else { throw ScriptRuntime.ScriptError.unsupported("JSON Element 宿主尚未实现") }
                return try nodes(rule, in: root, context: nested).map { try $0.outerHtml() }
            },
            jsonElements: { rule, html, element, base in
                try ReaderRules.jsonElements(rule, text: html, element: element, base: base, parser: parser, context: nested)
            }, preserveListCompletion: preserveListCompletion)
    }

    static func scriptString(_ value: Any?) throws -> String {
        guard let value, !(value is NSNull) else { return "" }
        if let text = value as? String { return text }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
            return number.stringValue
        }
        if let array = value as? [Any] { return try array.map { try scriptString($0) }.joined(separator: "\n") }
        guard JSONSerialization.isValidJSONObject(value) else { throw ReaderError.unsupported("JS 返回类型") }
        return String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
    }
}
