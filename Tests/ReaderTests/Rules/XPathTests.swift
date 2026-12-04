import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func xpath() async throws {
        let base = URL(string: "https://fixture.invalid")!
        let root = try HTMLRules.document("<div><a href='/a'>甲</a><a href='/b'>乙</a></div><table><tr><td>单元格</td></tr></table>", base: base)
        try check(HTMLRules.string("//a[2]/@href", in: root) == "/b", "XPath predicate and attribute")
        try check(HTMLRules.string("@xpath:count(//a)", in: root) == "2", "XPath numeric result")
        try check(HTMLRules.string("//a/text()", in: root) == "甲\n乙", "XPath text nodes")
        let nodes = try HTMLRules.nodes("//div", in: root)
        try check(HTMLRules.string(".//a[1]/text()", in: nodes[0]) == "甲", "XPath relative node context")
        let rows = try HTMLRules.nodes("//tr", in: root)
        try check(HTMLRules.string(".//td/text()", in: rows[0]) == "单元格", "table row remains a row after extraction")
        let body = try HTMLRules.nodes("//body", in: root)
        try check(body.first?.tagName() == "body", "body extraction preserves selected node")
        for invalid in ["//a[", "@xpath:document('file:///etc/passwd')"] {
            do { _ = try HTMLRules.string(invalid, in: root); throw NSError(domain: "invalid XPath accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".tmp/reader-tests/xpath-entity.txt")
        try "SYNTHETIC_ENTITY_MUST_NOT_LOAD".write(to: fixture, atomically: true, encoding: .utf8)
        let entityHTML = "<!DOCTYPE html [<!ENTITY secret SYSTEM '\(fixture.absoluteString)'>]><html><body><p>&secret;</p></body></html>"
        let entityRoot = try HTMLRules.document(entityHTML, base: base)
        try check(!HTMLRules.string("//p", in: entityRoot).contains("SYNTHETIC_ENTITY_MUST_NOT_LOAD"), "external entity not loaded")
        let large = try HTMLRules.document("<main>" + String(repeating: "<i>x</i>", count: 3000) + "</main>", base: base)
        do {
            _ = try HTMLRules.string("//*[count(//*) > 0]", in: large)
            throw NSError(domain: "XPath operation limit not enforced", code: 1)
        } catch ReaderError.unsupported { }
        print("PASS XPath nodes, relative context, scalars, external resources and execution bounds")

        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "XPath 夹具", "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "//div[@class='book']", "name": ".//a/text()", "bookUrl": ".//a/@href"],
            "ruleBookInfo": ["tocUrl": "//a[@id='toc']/@href"],
            "ruleToc": ["chapterList": "//li", "chapterName": ".//a/text()", "chapterUrl": ".//a/@href"],
            "ruleContent": ["content": "//div[@id='body']"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source) { request in
            let html: String
            switch request.url!.path {
            case "/search": html = "<div class=book><a href='/book'>目标书</a></div>"
            case "/book": html = "<a id=toc href='/toc'>目录</a>"
            case "/toc": html = "<ul><li><a href='/chapter'>第一章</a></li></ul>"
            default: html = "<div id=body><p>第一段</p><p>第二段</p></div>"
            }
            return ReaderPage(html: html, url: request.url!)
        }
        let books = try await reader.search("目标书")
        let chapters = try await reader.chapters(books[0])
        let text = try await reader.content(chapters[0])
        try check(books[0].title == "目标书" && chapters[0].title == "第一章" && text.contains("第一段\n") && text.contains("第二段"), "XPath search-to-content with paragraphs")
        print("PASS XPath full search/detail/catalog/content flow")
    }
}
