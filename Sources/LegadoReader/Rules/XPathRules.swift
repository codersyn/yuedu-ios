import Foundation
import SwiftSoup
import CXPath

enum XPathRules {
    static func expression(_ rule: String) -> String? {
        let trimmed = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("@xpath:") { return String(trimmed.dropFirst(7)) }
        return trimmed.hasPrefix("/") || trimmed.hasPrefix("./") ? trimmed : nil
    }
    static func values(_ rule: String, root: Element, markup: Bool) throws -> [(String, Bool)] {
        guard ydXPathAvailable() != 0 else { throw ReaderError.unsupported("XPath 有界执行需要 iOS 16／macOS 13 或更新系统") }
        guard let expression = expression(rule), !expression.isEmpty else { throw ReaderError.unsupported("XPath 表达式为空") }
        let html = try root.outerHtml()
        guard html.utf8.count <= 32 * 1024 * 1024, expression.utf8.count <= 65536,
              !html.utf8.contains(0), !expression.utf8.contains(0) else { throw ReaderError.unsupported("XPath 输入超过限制或包含空字符") }
        let tag = root is Document ? "" : root.tagName()
        guard let handle = ydXPathCreate(html, Int32(html.utf8.count), expression, tag) else {
            throw ReaderError.unsupported("XPath 语法、函数或执行限制")
        }
        defer { ydXPathFree(handle) }
        var values: [(String, Bool)] = []; var size = 0
        for i in 0..<ydXPathCount(handle) {
            guard let pointer = ydXPathCopy(handle, i, markup ? 1 : 0) else { throw ReaderError.unsupported("XPath 节点类型或大小限制") }
            let text = String(cString: pointer); ydXPathFreeText(pointer)
            size += text.utf8.count
            guard size <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("XPath 输出超过 8 MiB") }
            values.append((text, ydXPathElement(handle, i) != 0))
        }
        return values
    }
    static func nodes(_ rule: String, root: Element) throws -> [Element] {
        try values(rule, root: root, markup: true).map { text, element in
            guard element else { throw ReaderError.unsupported("XPath 列表需要元素节点") }
            let document = try SwiftSoup.parseXML(text, root.getBaseUri())
            guard let node = document.children().first() else { throw ReaderError.empty("XPath 节点") }
            return node
        }
    }
    static func string(_ rule: String, root: Element) throws -> String {
        try values(rule, root: root, markup: false).map { $0.0 }.joined(separator: "\n")
    }
}
