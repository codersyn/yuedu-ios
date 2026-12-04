import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func htmlInitialization() async throws {
        let base = URL(string: "https://init-fixture.invalid/books/item")!
        let metadata = "<meta charset=utf8><meta property='og:novel:book_name' content='初始化书'><meta property='og:novel:author' content='作者'><meta property='og:novel:toc' content='/toc'>"
        let root = try ReaderRules.document(metadata + "<main>外部内容</main>", base: base)
        let selected = try ReaderRules.initialized("meta", in: root, context: RuleContext())
        try check(try ReaderRules.string("[property=og:novel:book_name]@content", in: selected, context: RuleContext()) == "初始化书", "HTML init includes name after unrelated first meta")
        try check(try ReaderRules.string("[property=og:novel:author]@content", in: selected, context: RuleContext()) == "作者", "HTML init includes author from subsequent meta")
        if case .page(let text, let selectedBase) = selected {
            try check(text.contains("og:novel:book_name") && text.contains("og:novel:author") && !text.contains("外部内容") && selectedBase == base, "Init serializes selected collection and preserves base")
        } else { throw NSError(domain: "Multiple HTML init nodes discarded", code: 1) }
        let blocks = try ReaderRules.document("<section class=part><b>第一</b></section><section class=part><b>第二</b></section><aside><b>外部</b></aside>", base: base)
        let both = try ReaderRules.initialized(".part", in: blocks, context: RuleContext())
        try check(try ReaderRules.string("b@text", in: both, context: RuleContext()) == "第一\n第二", "Multiple HTML init nodes retain order and scope")
        let indexed = try ReaderRules.initialized(".part.1", in: blocks, context: RuleContext())
        try check(try ReaderRules.string("b@text", in: indexed, context: RuleContext()) == "第二", "Single/indexed init keeps its original scope")
        do { _ = try ReaderRules.initialized(".missing", in: blocks, context: RuleContext()); throw NSError(domain: "Empty init accepted", code: 1) }
        catch ReaderError.empty { }
        let large = try ReaderRules.document("<div class=part><div class=part>" + String(repeating: "A", count: 4 * 1024 * 1024) + "</div></div>", base: base)
        do { _ = try ReaderRules.initialized(".part", in: large, context: RuleContext()); throw NSError(domain: "Overlapping init bypassed output bound", code: 1) }
        catch ReaderError.unsupported(let message) { try check(message.contains("8 MiB"), "HTML init reports aggregate boundary") }
        for meta in [false, true] {
            let fields: [String: Any] = [
                "bookSourceUrl": "https://init-fixture.invalid", "bookSourceName": "自产集合初始化",
                "searchUrl": "/search",
                "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
                "ruleBookInfo": meta ? ["init": "meta", "name": "[property=og:novel:book_name]@content", "author": "[property=og:novel:author]@content"] : ["init": ".part", "name": "h1@text", "author": ".author@text", "tocUrl": ".toc@href"],
                "ruleToc": ["chapterList": ".chapters a", "chapterName": "text", "chapterUrl": "href"],
                "ruleContent": ["content": "#body@text"]
            ]
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            let fetch: BookReader.Fetch = { request in
                let url = request.url!, html: String
                switch url.path {
                case "/search": html = #"{"books":[{"name":"初始化书","author":"作者","url":"/book"}]}"#
                case "/book":
                    let toc = "<div class=chapters><a href='/one'>第一章</a><a href='/two'>第二章</a></div>"
                    html = meta ? metadata + toc : "<h1>外部书</h1><section class=part><h1>初始化书</h1></section><section class=part><span class=author>作者</span><a class=toc href='/toc'>目录</a></section>"
                case "/toc": html = "<div class=chapters><a href='/one'>第一章</a><a href='/two'>第二章</a></div>"
                default: html = "<div id=body>" + String(repeating: "集合初始化正常正文" + url.path, count: 30) + "</div>"
                }
                return ReaderPage(html: html, url: url)
            }
            let report = await SourceValidator.check(source, keyword: "初始化书", expectedTitle: "初始化书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
            try check(report.outcome == .samplePassed, "All selected metadata/blocks yield identity and two chapters without replacing raw toc: \(report.detail)")
        }
        print("PASS all HTML init nodes, ordered scope/base, indexed/empty/8 MiB boundaries and strict two-chapter flows")
    }
}
