import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func htmlFormatting() async throws {
        try HTMLFormatChecks.run { value, message in try check(value, message) }
        try HTMLFormatChecks.bridge({ code in try ScriptRuntime.evaluate(code) }, check: { value, message in try check(value, message) })
        let base = URL(string: "https://html-format.invalid")!
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "HTML 格式化全链路夹具",
            "header": #"@js:JSON.stringify({'X-HTML':String(source.htmlFormat('<b>原请求头</b>'))})"#,
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name@js:java.htmlFormat(result)", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name@js:source.htmlFormat(result)", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name@js:source.htmlFormat(result).concat('·格式')", "chapterUrl": "$.url"],
            "ruleContent": ["content": "$.body@js:java.htmlFormat(result).substring(0)"]
        ]
        func body(_ chapter: String) -> String {
            "<p>" + String(repeating: "正确段落正文" + chapter, count: 40) + "</p><img src='/" + chapter + ".jpg' data-src=' /lazy-" + chapter + ".jpg '><b>图片之后</b>"
        }
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-HTML") == "原请求头", "Original HTML formatter is available in dynamic source headers")
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value = ["books": [["name": "<b>格式测试书</b>", "author": "作者", "url": "/book"]]]
            case "/book": value = ["name": "<b>格式测试书</b>", "author": "作者", "toc": "/toc"]
            case "/toc": value = ["chapters": [["name": "<b>第一章</b>", "url": "/read/1"], ["name": "<b>第二章</b>", "url": "/read/2"]]]
            default: value = ["body": body(request.url!.lastPathComponent)]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source, fetch: fetch)
        let books = try await reader.search("格式测试书"), chapters = try await reader.chapters(books[0])
        try check(books[0].title == "格式测试书" && chapters.map(\.title) == ["第一章·格式", "第二章·格式"], "Original HTML formatting works in search, detail and catalog extraction")
        let text = try await reader.content(chapters[0])
        let expected = "　　　　" + String(repeating: "正确段落正文1", count: 40) + "\n　　<img src=\"/lazy-1.jpg\">图片之后"
        try check(text == expected, "Actual chapter body retains original paragraph indentation, selected image and surrounding text")
        let report = await SourceValidator.check(source, keyword: "格式测试书", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "Original HTML flow passes identity and two distinct chapters")
        try check(!SourceCompatibility.inspect(source).contains { $0.kind == .unsupported && $0.detail.contains("htmlFormat") }, "Implemented HTML formatting is removed from missing-host findings")
        print("PASS production HTML headers, search/detail/catalog, Java String body, images and identity/two-chapter checking")
        for code in [
            #"try{java.htmlFormat('甲'.repeat(700000));}catch(e){}result;"#,
            #"try{java.htmlFormat('<br>'.repeat(16385));}catch(e){}result;"#,
            #"try{for(var i=0;i<513;i++)source.htmlFormat('正文');}catch(e){}result;"#,
            #"try{java.htmlFormat(String.fromCharCode(0xd800));}catch(e){}result;"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let bad = try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0]
            let failed = await SourceValidator.check(bad, keyword: "格式测试书", fetch: fetch)
            try check(failed.outcome == .compatibility && failed.stage == "正文第 1 章", "Caught HTML limits and object/UTF-16 gaps retain engine evidence in the body stage")
        }
        var protectedClass = fields
        protectedClass["ruleContent"] = ["content": #"$.body@js:try{java.htmlFormat(result).getClass();}catch(e){}result;"#]
        let classReport = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: protectedClass)).sources[0], keyword: "格式测试书", fetch: fetch)
        try check(classReport.outcome == .samplePassed, "Original reader HTML String Class is protected rather than an engine gap")
        // The host's ordinary non-null parameter exception remains catchable, unlike engine limits.
        var caught = fields; caught["ruleContent"] = ["content": #"$.body@js:try{java.htmlFormat(null)}catch(e){java.htmlFormat(result)}"#]
        let recovered = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: caught)).sources[0], keyword: "格式测试书", fetch: fetch)
        try check(recovered.outcome == .samplePassed, "Ordinary HTML argument failure can be handled by a valid source fallback")
        print("PASS caught HTML text/match/call limits, object/UTF-16 gaps and ordinary argument recovery classification")
    }
}
