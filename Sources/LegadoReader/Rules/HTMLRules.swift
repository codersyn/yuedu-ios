import Foundation
import SwiftSoup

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
        let extraction = try RuleSyntax.regexParts(rule)[0].trimmingCharacters(in: .whitespacesAndNewlines)
        if extraction == "$" || extraction.hasPrefix("$.") || extraction.hasPrefix("$[") || extraction.lowercased().hasPrefix("@json:") {
            // This is an execution on an HTML response, not a missing JSON rule feature.
            // Validate first so genuinely unsupported syntax keeps its original category.
            try ReaderRules.validate(rule)
            throw ReaderResponseError.expectedJSON
        }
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
        var indices: DefaultIndices?
        if !explicitCSS {
            if let parsed = try DefaultIndices.parse(base) { base = parsed.0; indices = parsed.1 }
        }
        let elements: [Element]
        if !explicitCSS, base == "children" || base.isEmpty { elements = parent.children().array() }
        else if !explicitCSS, base.hasPrefix("class.") {
            let rawClasses = String(base.dropFirst(6))
            let segments = rawClasses.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            if segments.count > 1 {
                guard segments.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } }) else {
                    throw ReaderError.unsupported("class 选择器")
                }
                let compound = try parent.select("." + segments.joined(separator: ".")).array()
                if !compound.isEmpty {
                    elements = compound
                } else {
                    let tail = segments.dropFirst().filter { $0 != "tag" }
                    let selector = tail.isEmpty ? "." + segments[0] : "." + segments[0] + " " + tail.joined(separator: " ")
                    elements = try parent.select(selector).array()
                }
            } else {
                let names = rawClasses.split(separator: " ")
                guard !names.isEmpty, names.allSatisfy({ $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } }) else {
                    throw ReaderError.unsupported("class 选择器")
                }
                elements = try parent.select("." + names.joined(separator: ".")).array()
            }
        } else if !explicitCSS, base.hasPrefix("tag.") { elements = try parent.getElementsByTag(String(base.dropFirst(4))).array() }
        else if !explicitCSS, base.hasPrefix("id.") { elements = try parent.getElementById(String(base.dropFirst(3))).map { [$0] } ?? [] }
        else if !explicitCSS, base.hasPrefix("text.") { elements = try parent.getElementsContainingOwnText(String(base.dropFirst(5))).array() }
        else { elements = try parent.select(base).array() }
        guard let indices else { return elements }
        return try indices.resolve(elements.count).map { elements[$0] }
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
            return try scriptNodes(js, root: root, context: context).map { node in
                guard case .html(let element) = node else { throw ReaderError.unsupported("HTML Element 宿主不能返回 JSON 节点") }
                return element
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

    static func scriptNodes(_ script: (prefix: String, code: String), root: Element, context: RuleContext) throws -> [RuleNode] {
        let input: Any = script.prefix.isEmpty ? try root.outerHtml()
            : ScriptRuleList.html(try nodes(script.prefix, in: root, context: context).map { try $0.outerHtml() })
        guard let value = try evaluate(script.code, result: input, root: root, context: context, preserveListCompletion: true) else { return [] }
        guard let base = URL(string: root.getBaseUri()) else { throw ReaderError.invalidURL }
        let values: [Any]
        if let list = value as? [Any] { values = list }
        else if let html = value as? String { values = [html] }
        else { throw ReaderError.unsupported("JS 列表必须返回 HTML 字符串或列表") }
        guard values.count <= 10000 else { throw ReaderError.unsupported("JS 列表超过 10000 项") }
        return try values.map { item in
            if let html = item as? String {
                let doc = try SwiftSoup.parse(html, root.getBaseUri())
                return .html(doc.body()?.children().first() ?? doc)
            }
            return .json(item, base)
        }
    }

    private static func select(_ selectors: [String], root: Element, explicitCSS: Bool) throws -> [Element] {
        var elements = [root]
        for part in selectors where !part.isEmpty {
            elements = try elements.flatMap { try selectStep(part, parent: $0, explicitCSS: explicitCSS) }
            guard elements.count <= 10000 else { throw ReaderError.unsupported("单页节点超过 10000") }
        }
        return elements
    }

    public static func string(_ rule: String, in root: Element, context: RuleContext = RuleContext(), isURL: Bool = false) throws -> String {
        guard !rule.isEmpty else { return "" }
        if try VariableRules.extract(rule).rule != rule { return try ReaderRules.string(rule, in: .html(root), context: context, isURL: isURL) }
        if let js = try script(rule) {
            let rawInput = js.prefix.isEmpty ? try root.outerHtml() : try string(js.prefix, in: root, context: context, isURL: isURL)
            let split = RuleSyntax.splitTrailingRegex(js.code)
            let baseOutput: String
            if split.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                baseOutput = rawInput
            } else {
                let input: Any = js.prefix.isEmpty ? ScriptRuleElement(element: root) : rawInput
                let code = try ReaderRules.scriptCode(split.code, result: rawInput, node: .html(root), context: context)
                baseOutput = try scriptString(evaluate(code, result: input, root: root, context: context))
            }
            if let suffix = split.regexSuffix {
                return try ReaderRules.applyTrailingRegex(baseOutput, regexSuffix: suffix, result: rawInput, node: .html(root), context: context)
            }
            return baseOutput
        }
        let regex = try RuleSyntax.regexParts(rule)
        if regex.count > 1 {
            let rawHTML = try root.outerHtml()
            let resolved = try ReaderRules.resolveRegexParts(regex, result: rawHTML, node: .html(root), context: context)
            let text = try (resolved[0].isEmpty ? rawHTML : string(resolved[0], in: root, context: context, isURL: isURL))
            let value = try RuleSyntax.replace(text, parts: resolved)
            return try resolved[0].isEmpty ? HTML4Entities.unescape(value) : value
        }
        // AnalyzeRule's URL flag uses Jsoup.getString0 for the default mode;
        // scripts, templates, JSONPath and XPath keep their own string result.
        if isURL, try RuleTemplate.parse(rule) == nil, XPathRules.expression(rule) == nil {
            return try strings(rule, in: root, context: context).first ?? ""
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
            return try RuleTemplate.render(template, variable: context.variable) { expression in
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
            let rawInput = js.prefix.isEmpty ? try root.outerHtml() : try string(js.prefix, in: root, context: context)
            let split = RuleSyntax.splitTrailingRegex(js.code)
            let baseValues: [String]
            if split.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                baseValues = [rawInput]
            } else {
                let input: Any = js.prefix.isEmpty ? ScriptRuleElement(element: root) : rawInput
                let code = try ReaderRules.scriptCode(split.code, result: rawInput, node: .html(root), context: context)
                guard let value = try evaluate(code, result: input, root: root, context: context) else { return [] }
                if let array = value as? [Any] { baseValues = try array.map(scriptString) }
                else { baseValues = try scriptString(value).components(separatedBy: "\n") }
            }
            guard let suffix = split.regexSuffix else { return baseValues }
            return try baseValues.map { try ReaderRules.applyTrailingRegex($0, regexSuffix: suffix, result: rawInput, node: .html(root), context: context) }
        }
        let regex = try RuleSyntax.regexParts(rule)
        if regex.count > 1 {
            let rawHTML = try root.outerHtml()
            let resolved = try ReaderRules.resolveRegexParts(regex, result: rawHTML, node: .html(root), context: context)
            if resolved[0].isEmpty { return try RuleSyntax.replace(rawHTML, parts: resolved).components(separatedBy: "\n") }
            let values = try strings(resolved[0], in: root, context: context)
            return try values.map { try RuleSyntax.replace($0, parts: resolved) }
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
        var seenAttributes = Set<String>()
        return try elements.compactMap { element -> String? in
            switch accessor {
            case "text": let text = try element.text(); return text.isEmpty ? nil : text
            case "ownText": let text = element.ownText(); return text.isEmpty ? nil : text
            case "html": return try element.html()
            case "outerHtml", "all": return try element.outerHtml()
            case "textNodes": return element.textNodes().map { $0.getWholeText() }.joined(separator: "\n")
            default:
                let name = accessor.hasPrefix("abs:") ? String(accessor.dropFirst(4)) : accessor
                guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
                    throw ReaderError.unsupported("属性提取")
                }
                let value = try element.attr(accessor)
                guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, seenAttributes.insert(value).inserted else { return nil }
                return value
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
        let extraction = try RuleSyntax.regexParts(rule)[0]
        let hasTemplate = try RuleTemplate.parse(extraction) != nil
        let accessor = try script(rule) == nil && !hasTemplate ? parts(extraction).last : nil
        if accessor == "html" || accessor == "outerHtml" || accessor == "all" || (hasTemplate && value.contains("<")) {
            value = try SwiftSoup.parse(value).text()
        }
        return value.replacingOccurrences(of: marker, with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
