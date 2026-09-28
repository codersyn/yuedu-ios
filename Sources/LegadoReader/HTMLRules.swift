import Foundation
import SwiftSoup

public enum ReaderError: Error, LocalizedError {
    case unsupported(String)
    case missing(String)
    case invalidURL
    case empty(String)
    case paginationLimit
    case encoding
    public var errorDescription: String? {
        switch self {
        case .unsupported(let field): return "暂不支持这条书源规则：\(field)。"
        case .missing(let field): return "书源缺少必要规则：\(field)。"
        case .invalidURL: return "规则没有得到有效的 HTTP／HTTPS 地址。"
        case .empty(let stage): return "\(stage)没有解析出内容，请检查书源规则或网站状态。"
        case .paginationLimit: return "分页出现循环或超过 10 页，已停止，避免显示不完整内容。"
        case .encoding: return "当前仅支持 UTF-8 网页，这个页面需要其他编码。"
        }
    }
}

/// Deliberately bounded HTML subset. Unsupported syntax throws, never evaluates JS.
public enum HTMLRules {
    public static func document(_ html: String, base: URL) throws -> Element {
        try SwiftSoup.parse(html, base.absoluteString)
    }

    public static func validate(_ rule: String) throws {
        let lower = rule.lowercased()
        for marker in ["@js:", "<js>", "{{", "@get:", "@put:", "##", "&&", "||", "%%", "@json:", "@xpath:"] {
            if lower.contains(marker) { throw ReaderError.unsupported(marker) }
        }
        if rule.hasPrefix("$") || rule.hasPrefix("/") || rule.hasPrefix("+") || rule.hasPrefix("-") {
            throw ReaderError.unsupported("JSONPath／XPath／列表修饰")
        }
    }

    // Split only at unquoted @ outside selector brackets/parentheses.
    private static func parts(_ rule: String) throws -> [String] {
        try validate(rule)
        var raw = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.lowercased().hasPrefix("@css:") { raw = String(raw.dropFirst(5)) }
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

    private static func selector(_ input: String) throws -> (String, Int?) {
        let rule = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if rule == "children" { throw ReaderError.unsupported("children") }
        for (prefix, css) in [("class.", "."), ("id.", "#"), ("tag.", "")] where rule.hasPrefix(prefix) {
            let value = String(rule.dropFirst(prefix.count))
            let fields = value.split(separator: ".", omittingEmptySubsequences: false)
            guard fields.count <= 2, let name = fields.first, !name.isEmpty,
                  name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
                throw ReaderError.unsupported("默认选择器")
            }
            if fields.count == 2 {
                guard let index = Int(fields[1]), index >= 0 else { throw ReaderError.unsupported("节点索引") }
                return (css + name, index)
            }
            return (css + name, nil)
        }
        return (rule, nil)
    }

    public static func nodes(_ rule: String, in root: Element) throws -> [Element] {
        guard !rule.isEmpty else { throw ReaderError.missing("列表选择器") }
        return try select(parts(rule), root: root)
    }

    private static func select(_ selectors: [String], root: Element) throws -> [Element] {
        var elements = [root]
        for part in selectors where !part.isEmpty {
            let (css, index) = try selector(part)
            elements = try elements.flatMap { parent -> [Element] in
                let matches = try parent.select(css).array()
                if let index { return index < matches.count ? [matches[index]] : [] }
                return matches
            }
            guard elements.count <= 10000 else { throw ReaderError.unsupported("单页节点超过 10000") }
        }
        return elements
    }

    public static func string(_ rule: String, in root: Element) throws -> String {
        guard !rule.isEmpty else { return "" }
        var tokens = try parts(rule)
        let accessor: String
        if tokens.count > 1 { accessor = tokens.removeLast() }
        else if ["text", "ownText", "html", "href", "src"].contains(tokens[0]) {
            accessor = tokens.removeLast()
        } else { accessor = "text" }
        let elements = try select(tokens, root: root)
        return try elements.map { element in
            switch accessor {
            case "text": return try element.text()
            case "ownText": return element.ownText()
            case "html": return try element.html()
            case "outerHtml": return try element.outerHtml()
            case "textNodes": return element.textNodes().map { $0.getWholeText() }.joined(separator: "\n")
            default:
                guard !accessor.isEmpty, accessor.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
                    throw ReaderError.unsupported("属性提取")
                }
                return try element.attr(accessor)
            }
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func content(_ rule: String, in root: Element) throws -> String {
        // Preserve paragraph and br boundaries without executing or retaining page scripts.
        guard let copy = root.copy() as? Element else { throw ReaderError.empty("正文") }
        let marker = "YUEDU_" + UUID().uuidString + "_BREAK"
        for element in try copy.select("br,p,div,li,section,article,blockquote,h1,h2,h3").array() {
            try element.appendText(marker)
        }
        var value = try string(rule, in: copy)
        let accessor = try parts(rule).last
        if accessor == "html" || accessor == "outerHtml" {
            value = try SwiftSoup.parse(value).text()
        }
        return value.replacingOccurrences(of: marker, with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
