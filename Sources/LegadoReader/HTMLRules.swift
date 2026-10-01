import Foundation
import SwiftSoup

public enum ReaderError: Error, LocalizedError {
    case unsupported(String)
    case configuration(String)
    case rule(String, Error)
    case missing(String)
    case invalidURL
    case empty(String)
    case paginationLimit
    case encoding
    public var errorDescription: String? {
        switch self {
        case .rule(let field, let reason): return "\(field)：\(reason.localizedDescription)"
        case .unsupported(let field): return "暂不支持这条书源规则：\(field)。"
        case .configuration(let field): return "书源规则配置有问题：\(field)。"
        case .missing(let field): return "书源缺少必要规则：\(field)。"
        case .invalidURL: return "规则没有得到有效的 HTTP／HTTPS 地址。"
        case .empty(let stage): return "\(stage)没有解析出内容，请检查书源规则或网站状态。"
        case .paginationLimit: return "分页出现循环或超过 10 页，已停止，避免显示不完整内容。"
        case .encoding: return "页面内容与声明的字符编码不匹配，无法可靠解码。"
        }
    }
}

/// Bounded HTML rules with explicit, time-limited script evaluation.
public enum HTMLRules {
    public static func document(_ html: String, base: URL) throws -> Element {
        try SwiftSoup.parse(html, base.absoluteString)
    }

    public static func validate(_ rule: String) throws {
        if try script(rule) != nil { return }
        let extraction = try RuleSyntax.regexParts(rule)[0]
        if try RuleTemplate.parse(extraction) != nil { try ReaderRules.validate(rule); return }
        if XPathRules.expression(extraction) != nil { return }
        let lower = extraction.lowercased()
        for marker in ["@js:", "<js>", "{{", "@get:", "@put:", "@json:", "@xpath:"] {
            if lower.contains(marker) { throw ReaderError.unsupported(marker) }
        }
        if rule.hasPrefix("$") || rule.hasPrefix("/") || rule.hasPrefix("+") {
            throw ReaderError.unsupported("JSONPath／XPath／列表修饰")
        }
    }

    // Split only at unquoted @ outside selector brackets/parentheses.
    private static func parts(_ rule: String) throws -> [String] {
        try validate(rule)
        var raw = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.lowercased().hasPrefix("@css:") { raw = String(raw.dropFirst(5)) }
        else if raw.hasPrefix("@@") { raw = String(raw.dropFirst(2)) }
        var values: [String] = []; var part = ""; var depth = 0; var quote: Character?
        var escaped = false
        for char in raw {
            if escaped { part.append(char); escaped = false; continue }
            if char == "\\" { part.append(char); escaped = true; continue }
            if let current = quote {
                if char == current { quote = nil }
            } else if char == "\"" || char == "'" { quote = char }
            else if char == "[" || char == "(" { depth += 1 }
            else if char == "]" || char == ")" { depth -= 1 }
            if char == "@", quote == nil, depth == 0 { values.append(part); part = "" }
            else { part.append(char) }
        }
        guard quote == nil, depth == 0 else { throw ReaderError.unsupported("选择器括号或引号不完整") }
        values.append(part)
        return values
    }

    private static func selectStep(_ raw: String, parent: Element, explicitCSS: Bool) throws -> [Element] {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var indices: [Int]?; var exclude = false
        if !explicitCSS {
            let pattern = try NSRegularExpression(pattern: #"([.!])(-?\d+(?::-?\d+)*)$|\[(!?)(-?\d+(?:,-?\d+)*)\]$"#)
            if let match = pattern.firstMatch(in: base, range: NSRange(base.startIndex..., in: base)) {
                let ns = base as NSString
                if match.range(at: 1).location != NSNotFound {
                    exclude = ns.substring(with: match.range(at: 1)) == "!"
                    indices = ns.substring(with: match.range(at: 2)).split(separator: ":").compactMap { Int($0) }
                } else {
                    exclude = ns.substring(with: match.range(at: 3)) == "!"
                    indices = ns.substring(with: match.range(at: 4)).split(separator: ",").compactMap { Int($0) }
                }
                base = ns.substring(to: match.range.location)
            }
        }
        let elements: [Element]
        if !explicitCSS, base == "children" || base.isEmpty { elements = parent.children().array() }
        else if !explicitCSS, base.hasPrefix("class.") {
            let names = base.dropFirst(6).split(separator: " ")
            guard !names.isEmpty, names.allSatisfy({ $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } }) else {
                throw ReaderError.unsupported("class 选择器")
            }
            elements = try parent.select("." + names.joined(separator: ".")).array()
        } else if !explicitCSS, base.hasPrefix("tag.") { elements = try parent.getElementsByTag(String(base.dropFirst(4))).array() }
        else if !explicitCSS, base.hasPrefix("id.") { elements = try parent.getElementById(String(base.dropFirst(3))).map { [$0] } ?? [] }
        else if !explicitCSS, base.hasPrefix("text.") { elements = try parent.getElementsContainingOwnText(String(base.dropFirst(5))).array() }
        else { elements = try parent.select(base).array() }
        guard let indices else { return elements }
        let resolved = indices.map { $0 < 0 ? elements.count + $0 : $0 }.filter { $0 >= 0 && $0 < elements.count }
        if exclude { let excluded = Set(resolved); return elements.enumerated().filter { !excluded.contains($0.offset) }.map(\.element) }
        var seen = Set<Int>()
        return resolved.filter { seen.insert($0).inserted }.map { elements[$0] }
    }

    public static func nodes(_ rule: String, in root: Element, context: RuleContext = RuleContext()) throws -> [Element] {
        if try VariableRules.extract(rule).rule != rule {
            return try ReaderRules.nodes(rule, in: .html(root), context: context).map {
                guard case .html(let node) = $0 else { throw ReaderError.unsupported("HTML 节点规则返回 JSON") }
                return node
            }
        }
        guard !rule.isEmpty else { throw ReaderError.missing("列表选择器") }
        if let js = try script(rule) {
            let input: Any = js.prefix.isEmpty ? try root.outerHtml() : try nodes(js.prefix, in: root, context: context).map { try $0.outerHtml() }
            guard let value = try evaluate(js.code, result: input, root: root, context: context) else { return [] }
            let html: [String]
            if let array = value as? [String] { html = array }
            else if let text = value as? String { html = [text] }
            else { throw ReaderError.unsupported("JS 列表必须返回 HTML 字符串或数组") }
            return try html.map { value in
                let doc = try SwiftSoup.parse(value, root.getBaseUri())
                return doc.body()?.children().first() ?? doc
            }
        }
        if rule.hasPrefix("-") { return try nodes(String(rule.dropFirst()), in: root, context: context).reversed() }
        for op in ["||", "&&", "%%"] {
            let rules = RuleSyntax.split(rule, by: op)
            if rules.count > 1 {
                var groups: [[Element]] = []
                for item in rules {
                    let values = try nodes(item, in: root, context: context)
                    if op == "||", !values.isEmpty { return values }
                    groups.append(values)
                }
                if op == "||" { return [] }
                if op == "&&" { return groups.flatMap { $0 } }
                return (0..<(groups.map(\.count).max() ?? 0)).flatMap { index in groups.compactMap { index < $0.count ? $0[index] : nil } }
            }
        }
        guard try RuleSyntax.regexParts(rule).count == 1 else { throw ReaderError.unsupported("列表上的正则后处理") }
        if XPathRules.expression(rule) != nil { return try XPathRules.nodes(rule, root: root) }
        return try select(parts(rule), root: root, explicitCSS: rule.lowercased().hasPrefix("@css:"))
    }

    private static func select(_ selectors: [String], root: Element, explicitCSS: Bool) throws -> [Element] {
        var elements = [root]
        for part in selectors where !part.isEmpty {
            elements = try elements.flatMap { try selectStep(part, parent: $0, explicitCSS: explicitCSS) }
            guard elements.count <= 10000 else { throw ReaderError.unsupported("单页节点超过 10000") }
        }
        return elements
    }

    public static func string(_ rule: String, in root: Element, context: RuleContext = RuleContext()) throws -> String {
        guard !rule.isEmpty else { return "" }
        if try VariableRules.extract(rule).rule != rule { return try ReaderRules.string(rule, in: .html(root), context: context) }
        if let js = try script(rule) {
            let input: Any = js.prefix.isEmpty ? try root.outerHtml() : try string(js.prefix, in: root, context: context)
            return try scriptString(evaluate(js.code, result: input, root: root, context: context))
        }
        let regex = try RuleSyntax.regexParts(rule)
        if regex.count > 1 {
            let text = try (regex[0].isEmpty ? root.text() : string(regex[0], in: root, context: context))
            return try RuleSyntax.replace(text, parts: regex)
        }
        for op in ["||", "&&", "%%"] {
            let rules = RuleSyntax.split(rule, by: op)
            if rules.count > 1 {
                var values: [String] = []
                for item in rules {
                    let value = try string(item, in: root, context: context)
                    if op == "||", !value.isEmpty { return value }
                    if !value.isEmpty { values.append(value) }
                }
                if op == "||" { return "" }
                if op == "%%" {
                    let groups = values.map { $0.components(separatedBy: "\n") }
                    return (0..<(groups.map(\.count).max() ?? 0)).flatMap { i in groups.compactMap { i < $0.count ? $0[i] : nil } }.joined(separator: "\n")
                }
                return values.joined(separator: "\n")
            }
        }
        if let template = try RuleTemplate.parse(rule) {
            guard context.depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
            var nested = context; nested.depth += 1
            return try RuleTemplate.render(template, variable: context.variables.get) { expression in
                if RuleTemplate.isRule(expression) { return try string(expression, in: root, context: nested) }
                return try scriptString(evaluate(expression, result: root.outerHtml(), root: root, context: nested))
            }
        }
        if XPathRules.expression(rule) != nil { return try XPathRules.string(rule, root: root) }
        return try plainStrings(rule, in: root).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func strings(_ rule: String, in root: Element, context: RuleContext) throws -> [String] {
        guard !rule.isEmpty else { return [] }
        if let js = try script(rule) {
            let input: Any = js.prefix.isEmpty ? try root.outerHtml() : try string(js.prefix, in: root, context: context)
            guard let value = try evaluate(js.code, result: input, root: root, context: context) else { return [] }
            if let array = value as? [Any] { return try array.map(scriptString) }
            return try scriptString(value).components(separatedBy: "\n")
        }
        let regex = try RuleSyntax.regexParts(rule)
        if regex.count > 1 {
            let values = regex[0].isEmpty ? [try root.text()] : try strings(regex[0], in: root, context: context)
            return try values.map { try RuleSyntax.replace($0, parts: regex) }
        }
        for op in ["||", "&&", "%%"] {
            let parts = RuleSyntax.split(rule, by: op)
            if parts.count > 1 {
                var groups: [[String]] = []; var count = 0
                for part in parts {
                    let values = try strings(part, in: root, context: context)
                    if op == "||", !values.isEmpty { return values }
                    count += values.count
                    guard count <= 10000 else { throw ReaderError.unsupported("字符串列表超过 10000 项") }
                    groups.append(values)
                }
                if op == "||" { return [] }
                if op == "&&" { return groups.flatMap { $0 } }
                return (0..<(groups.map(\.count).max() ?? 0)).flatMap { i in groups.compactMap { i < $0.count ? $0[i] : nil } }
            }
        }
        if try RuleTemplate.parse(rule) != nil { return try string(rule, in: root, context: context).components(separatedBy: "\n") }
        if XPathRules.expression(rule) != nil { return try XPathRules.values(rule, root: root, markup: false).map(\.0) }
        return try plainStrings(rule, in: root)
    }

    private static func plainStrings(_ rule: String, in root: Element) throws -> [String] {
        var tokens = try parts(rule)
        let accessor: String
        if tokens.count > 1 { accessor = tokens.removeLast() }
        else if ["text", "ownText", "textNodes", "html", "outerHtml", "all", "href", "src"].contains(tokens[0]) {
            accessor = tokens.removeLast()
        } else { accessor = "text" }
        let elements = try select(tokens, root: root, explicitCSS: rule.lowercased().hasPrefix("@css:"))
        return try elements.map { element in
            switch accessor {
            case "text": return try element.text()
            case "ownText": return element.ownText()
            case "html": return try element.html()
            case "outerHtml", "all": return try element.outerHtml()
            case "textNodes": return element.textNodes().map { $0.getWholeText() }.joined(separator: "\n")
            default:
                guard !accessor.isEmpty, accessor.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
                    throw ReaderError.unsupported("属性提取")
                }
                return try element.attr(accessor)
            }
        }
    }

    public static func content(_ rule: String, in root: Element, context: RuleContext = RuleContext()) throws -> String {
        // Preserve paragraph and br boundaries without executing or retaining page scripts.
        guard let copy = root.copy() as? Element else { throw ReaderError.empty("正文") }
        let marker = "YUEDU_" + UUID().uuidString + "_BREAK"
        for element in try copy.select("br,p,div,li,section,article,blockquote,h1,h2,h3").array() {
            try element.appendText(marker)
        }
        var value = try string(rule, in: copy, context: context)
        let accessor = try script(rule) == nil ? parts(RuleSyntax.regexParts(rule)[0]).last : nil
        if accessor == "html" || accessor == "outerHtml" || accessor == "all" {
            value = try SwiftSoup.parse(value).text()
        }
        return value.replacingOccurrences(of: marker, with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
