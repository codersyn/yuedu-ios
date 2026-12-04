import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func aggregation() async throws {
        try await catalogPagination()
        let base = URL(string: "https://fixture.invalid")!
        func json(_ value: [String: Any]) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self) }
        let fields: [String: Any] = ["bookSourceUrl": base.absoluteString, "bookSourceName": "汇总夹具", "searchUrl": "/search",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "+$.items", "chapterName": "$.name", "chapterUrl": "$.url", "nextTocUrl": "$.next",
                "isVolume": "$.volume", "isVip": "$.vip", "isPay": "$.pay", "updateTime": "$.stamp",
                "formatJs": "gInt+=2;title+'-'+index+'-'+gInt", "preUpdateJs": "java.put('refreshed','1');book.tocUrl='/toc-refresh';"],
            "ruleContent": ["content": "$.body", "title": "$.title", "nextContentUrl": "$.next", "replaceRegex": "##{{book.durChapterTitle}}|删\\s*除##"]]
        func source(_ fields: [String: Any]) throws -> SourceRecord { try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0] }
        let fetch: BookReader.Fetch = { request in
            let url = request.url!
            let value: [String: Any]
            switch url.path {
            case "/search": value = ["books": [["name": "正确书", "author": "作者", "url": "/book"]]]
            case "/book": value = ["name": "正确书", "author": "作者", "toc": "/toc"]
            case "/toc", "/toc-refresh": value = ["items": [["name": "卷一", "volume": true, "url": ""], ["name": "旧章", "url": "/read/1"]], "next": ["/toc2", "/toc3", "/toc2"]]
            case "/toc2": value = ["items": [["name": "新章", "url": "/read/1", "vip": "yes", "pay": "1", "stamp": "今天"], ["name": "第二章", "url": "/read/2"]], "next": ["/must-not-follow"]]
            case "/toc3": value = ["items": [["name": "第三章", "url": "/read/3"]]]
            case "/read/1": value = ["title": "正文标题", "body": "正文标题" + String(repeating: "第一章正文", count: 30) + "删", "next": ["/read/1b", "/read/1c", "/read/2"]]
            case "/read/1b": value = ["body": "除续页乙", "next": "/must-not-follow"]
            case "/read/1c": value = ["body": "续页丙", "next": "/must-not-follow"]
            case "/read/2": value = ["body": String(repeating: "第二章正文", count: 30), "next": "/read/3"]
            default: throw NSError(domain: "unexpected pagination request", code: 1)
            }
            return ReaderPage(html: try json(value), url: url)
        }
        let record = try source(fields), reader = BookReader(source: try source(fields), fetch: fetch)
        let books = try await reader.search("正确书"), chapters = try await reader.chapters(books[0])
        try check(chapters.map(\.title) == ["卷一-1-2", "新章-2-4", "第二章-3-6", "第三章-4-8"], "global dedup retains last duplicate and shared title counter")
        try check(chapters[0].isVolume && chapters[1].isVip && chapters[1].isPay && chapters[1].updateTime == "今天", "volume, VIP, purchased and timestamp attributes")
        let volume = try await reader.content(chapters[0]); try check(volume.isEmpty, "volume is not fetched as content")
        let first = try await reader.content(chapters[1])
        try check(!first.contains("正文标题") && !first.contains("删") && !first.contains("除") && first.contains("续页乙") && first.contains("续页丙"), "replacement executes after all pages with updated title")
        let second = try await reader.content(chapters[2]); try check(second.contains("第二章正文"), "single next link to next chapter terminates pagination")
        let report = await SourceValidator.check(record, keyword: "正确书", expectedTitle: "正确书", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "detector skips volumes and samples two readable chapters")
        let refreshed = try await reader.chapters(books[0], refresh: true)
        try check(refreshed.count == chapters.count && refreshed[1].book?.variables["refreshed"] == "1", "pre-update only on explicit refresh and variables survive")
        var reversed = fields; var toc = fields["ruleToc"] as! [String: Any]; toc["chapterList"] = "-$.items"; toc["formatJs"] = ""; reversed["ruleToc"] = toc
        let reverseReader = BookReader(source: try source(reversed), fetch: fetch)
        let reverse = try await reverseReader.chapters(books[0])
        try check(reverse.map(\.title) == ["第三章", "第二章", "旧章", "卷一"], "minus applies after complete aggregation and retains first duplicate")
        try check(["false", "NO", " not ", "0", "", "null"].allSatisfy { !ReaderFlow.truth($0) } && ReaderFlow.truth("yes"), "original chapter boolean string semantics")
        print("PASS global catalog order/dedup, volumes/flags, shared format, refresh and multi-page reading")

        var javascript = fields; javascript["ruleContent"] = ["content": "$.body", "nextContentUrl": "$.next", "replaceRegex": "@js:result.replace(/删\\s*除/g,'合并后替换')"]
        let jsReader = BookReader(source: try source(javascript), fetch: fetch)
        let jsChapters = try await jsReader.chapters(books[0])
        let output = try await jsReader.content(jsChapters[1]); try check(output.contains("合并后替换"), "JS replacement receives the whole merged content")
        for (group, key, script) in [("ruleToc", "formatJs", "throw new Error('format failed')"), ("ruleContent", "replaceRegex", "@js:''")] {
            var broken = fields; var rules = fields[group] as! [String: Any]; rules[key] = script; broken[group] = rules
            let failed = await SourceValidator.check(try source(broken), keyword: "书", fetch: fetch)
            try check(failed.outcome == .uncertain && failed.detail.contains(group + "." + key), "script failure retains field rather than passing or declaring a dead source")
        }
        print("PASS merged JS replacement, empty outputs and format script failures")
    }
}
