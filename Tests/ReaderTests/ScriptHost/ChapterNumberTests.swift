import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func chapterNumbers() async throws {
        try ChapterNumberChecks.run { value, message in try check(value, message) }
        try ChapterNumberChecks.bridge({ code in try ScriptRuntime.evaluate(code) }, check: { value, message in try check(value, message) })
        let base = URL(string: "https://chapter-numbers.invalid")!
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "章节数字全链路夹具",
            "header": #"@js:JSON.stringify({'X-Chapter':String(source.toNumChapter('序 第十二章 标题'))})"#,
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name@js:java.toNumChapter(result)", "chapterUrl": "$.url", "formatJs": "source.toNumChapter(title).concat('·原格式')"],
            "ruleContent": ["content": "$.body@js:java.toNumChapter('第一千二章').concat(' ').concat(result)"]
        ]
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-Chapter") == "第12章", "Original chapter conversion is available in dynamic source headers")
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value = ["books": [["name": "数字测试书", "author": "作者", "url": "/book"]]]
            case "/book": value = ["name": "数字测试书", "author": "作者", "toc": "/toc"]
            case "/toc": value = ["chapters": [["name": "卷一 第一章 开始", "url": "/read/1"], ["name": "第二章 后续", "url": "/read/2"]]]
            default: value = ["body": String(repeating: "正确章节正文" + request.url!.lastPathComponent, count: 40)]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source, fetch: fetch)
        let books = try await reader.search("数字测试书"), chapters = try await reader.chapters(books[0])
        try check(chapters.map(\.title) == ["第1章·原格式", "第2章·原格式"], "Original extraction and global chapter formatting share the real Java String results")
        let text = try await reader.content(chapters[0])
        try check(text.hasPrefix("第1200章 正确章节正文1"), "Converted Java String methods produce the actual chapter body")
        let report = await SourceValidator.check(source, keyword: "数字测试书", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "Original chapter conversion passes identity and two distinct chapters")
        try check(!SourceCompatibility.inspect(source).contains { $0.kind == .unsupported && $0.detail.contains("toNumChapter") }, "Implemented chapter conversion is no longer advertised as missing")
        print("PASS production chapter-number headers, extraction/global formatting, Java String body and identity/two-chapter checking")
        for code in [
            #"try{java.toNumChapter('第'.repeat(700000));}catch(e){}result;"#,
            #"try{for(var i=0;i<513;i++)java.toNumChapter('第一章');}catch(e){}result;"#,
            #"try{java.toNumChapter(String.fromCharCode(0xd800));}catch(e){}result;"#,
            #"try{java.toNumChapter('\ud800');}catch(e){}result;"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let badSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0]
            let failed = await SourceValidator.check(badSource, keyword: "数字测试书", fetch: fetch)
            try check(failed.outcome == .compatibility && failed.stage == "正文第 1 章", "Caught chapter budgets and UTF-16 gaps retain their exact engine stage")
        }
        var unchanged = fields; unchanged["ruleContent"] = ["content": "$.body@js:java.toNumChapter(result)"]
        let plain = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: unchanged)).sources[0], keyword: "数字测试书", fetch: fetch)
        try check(plain.outcome == .samplePassed, "A body without chapter pattern remains usable and unchanged")
        print("PASS caught chapter text/call limits and UTF-16 gaps keep engine evidence; no-match content stays unchanged")
    }
}
