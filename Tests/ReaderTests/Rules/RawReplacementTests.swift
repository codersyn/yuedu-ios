import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func rawReplacement() async throws {
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("BookMetadataReferenceCases.json"))) as! [[String: String]]
        try check(cases.count == 42, "Frozen original book formatting coverage")
        for row in cases {
            let actual = try row["kind"] == "name" ? ReaderBookMetadata.name(row["input"]!) : ReaderBookMetadata.author(row["input"]!)
            try check(actual == row["androidExpected"], "Original Android metadata formatting: " + row["kind"]!)
        }
        try check(ReaderBookMetadata.author("甲") != ReaderBookMetadata.author("乙"), "Distinct authors are never merged")
        let base = URL(string: "https://fixture.invalid")!, context = RuleContext()
        let html = #"<meta property = "og:novel:book_name" content = "正确书"><section data-id="7"><b>可见文字</b></section>"#
        let page = RuleNode.page(html, base)
        let name = #"##:book_name"[^"]*"([^"]*)##$1###"#
        try check(ReaderRules.string(name, in: page, context: context) == "正确书", "Blank regex prefix retains raw metadata")
        try check(ReaderRules.string(###"##property = "([^"]*)"##$1###"###, in: page, context: context) == "og:novel:book_name",
                  "Page regex sees original attribute spacing")
        let selected = try ReaderRules.nodes("section", in: page, context: context)[0]
        try check(ReaderRules.string(###"##data-id="([^"]*)"##$1###"###, in: selected, context: context) == "7", "Selected elements retain their markup")
        try check(ReaderRules.string("b@text##文字##内容", in: selected, context: context) == "可见内容", "Nonempty extraction still replaces field text")
        let json = RuleNode.page(#"{ "name" : "JSON 原文" }"#, base)
        try check(ReaderRules.string(###"##"name" : "([^"]*)"##$1###"###, in: json, context: context) == "JSON 原文", "Raw JSON replacement does not discard the input")
        let links = RuleNode.page("<i data-next=\"/toc/2\n/toc/3\"></i>", base)
        let next = #"##(?s).*?data-next="([^"]*)".*##$1"#
        try check(ReaderRules.strings(next, in: links, context: context) == ["/toc/2", "/toc/3"], "Raw replacement lists split the resulting string")
        let entities = RuleNode.page(#"<i data-name="甲&amp;乙"></i>"#, base)
        let entity = ###"##data-name="([^"]*)"##$1###"###
        try check(ReaderRules.string(entity, in: entities, context: context) == "甲&乙" && ReaderRules.strings(entity, in: entities, context: context) == ["甲&amp;乙"],
                  "Original scalar HTML unescape remains distinct from string-list replacement")
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "元数据正则夹具", "searchUrl": "/search",
            "ruleSearch": ["bookList": "+@css:.book", "name": ".name@text", "author": ".author@text", "bookUrl": "a@href"],
            "ruleBookInfo": ["name": name, "author": #"##:author"[^"]*"([^"]*)##$1###"#, "tocUrl": ".toc@href"],
            "ruleToc": ["chapterList": "a", "chapterName": "text", "chapterUrl": "href"],
            "ruleContent": ["content": ".body@text"]
        ])).sources[0]
        let fetch: BookReader.Fetch = { request in
            let url = request.url!, body: String
            switch url.path {
            case "/search": body = #"<div class="book"><a class="name" href="/book">正确书 作者：作者</a><span class="author">作者：作者</span></div>"#
            case "/book": body = html + #"<meta property="og:novel:author" content="作者"><a class="toc" href="/toc">目录</a>"#
            case "/toc": body = #"<a href="/read/1">第一章</a><a href="/read/2">第二章</a>"#
            default: body = "<div class='body'>" + String(repeating: "自产不同正文" + url.path, count: 80) + "</div>"
            }
            return ReaderPage(html: body, url: url)
        }
        let report = await SourceValidator.check(source, keyword: "正确书", expectedTitle: "正确书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
        try check(report.outcome == .samplePassed, "Metadata regex restores strict title/author identity and distinct chapters")
        print("PASS 42 original metadata cases, raw HTML/JSON/selected-node replacement, list/entity behavior and strict identity/two chapters")
    }
}
