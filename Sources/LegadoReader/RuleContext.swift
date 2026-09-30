import Foundation
import CoreFoundation
import SwiftSoup

public struct RuleContext {
    var bindings: [String: Any] = [:]
    var library = ""
    var depth = 0
    var variables = RuleVariables()
    var network: ScriptNetwork?
    var cookies: HTTPCookieStorage?
    var interaction: ScriptInteraction?
    public init() {}
}

extension HTMLRules {
    static func script(_ rule: String) throws -> (prefix: String, code: String)? {
        for marker in ["@js:", "<js>"] {
            let parts = RuleSyntax.split(rule, by: marker, limit: 2)
            if parts.count == 2 {
                var code = parts[1]
                if marker == "<js>" {
                    guard code.hasSuffix("</js>") else { throw ReaderError.unsupported("JS 标签之后的规则链") }
                    code = String(code.dropLast(5))
                }
                return (parts[0], code)
            }
        }
        return nil
    }

    static func evaluate(_ code: String, result: Any, root: Element, context: RuleContext) throws -> Any? {
        guard context.depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
        var nested = context; nested.depth += 1
        let base = root.getBaseUri()
        func parse(_ html: String, element: Bool, base: String) throws -> Element {
            let doc = try SwiftSoup.parse(html, base)
            return element ? (doc.body()?.children().first() ?? doc) : doc
        }
        var bindings = context.bindings
        bindings["src"] = try root.outerHtml()
        return try ScriptRuntime.evaluate(code, result: result, baseURL: base,
            bindings: bindings, library: context.library, variables: context.variables, network: context.network, cookies: context.cookies, interaction: context.interaction,
            extract: { rule, html, element, base in try string(rule, in: parse(html, element: element, base: base), context: nested) },
            elements: { rule, html, element, base in try nodes(rule, in: parse(html, element: element, base: base), context: nested).map { try $0.outerHtml() } })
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
