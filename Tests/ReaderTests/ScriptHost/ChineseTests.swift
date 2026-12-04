import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func chineseConversion() async throws {
        try ChineseChecks.run { value, message in try check(value, message) }
        try ChineseChecks.bridge({ code in try ScriptRuntime.evaluate(code) }, check: { value, message in try check(value, message) })
        let base = URL(string: "https://chinese-conversion.invalid")!
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "繁简转换全链路夹具",
            "header": #"@js:JSON.stringify({'X-Chinese':String(source.s2t('龙门规则'))})"#,
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name@js:java.t2s(result)", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name@js:source.t2s(result)", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name@js:java.t2s(result).concat('·转换')", "chapterUrl": "$.url"],
            "ruleContent": ["content": "$.body@js:source.t2s(result).substring(0)"]
        ]
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-Chinese") == "龍門規則", "Original s2t is available in dynamic source headers")
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value = ["books": [["name": "龍門規則", "author": "作者", "url": "/book"]]]
            case "/book": value = ["name": "龍門規則", "author": "作者", "toc": "/toc"]
            case "/toc": value = ["chapters": [["name": "第一章龍門", "url": "/read/1"], ["name": "第二章龍門", "url": "/read/2"]]]
            default: value = ["body": String(repeating: "龍門故事正文" + request.url!.lastPathComponent, count: 40) + "新力槃周杰倫"]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        // Original t2s excludes 規則; keep that original mixed-script book identity.
        let reader = BookReader(source: source, fetch: fetch)
        let books = try await reader.search("龙门規則"), chapters = try await reader.chapters(books[0])
        try check(books[0].title == "龙门規則" && chapters.map(\.title) == ["第一章龙门·转换", "第二章龙门·转换"], "Original t2s and Java String methods work in search, detail and catalog")
        let text = try await reader.content(chapters[0])
        try check(text == String(repeating: "龙门故事正文1", count: 40) + "新力槃周杰倫", "Actual body uses the original dictionary and Legado exclusions")
        let report = await SourceValidator.check(source, keyword: "龙门規則", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "Original Chinese flow passes identity and two distinct chapters")
        try check(!SourceCompatibility.inspect(source).contains { $0.kind == .unsupported && ($0.detail.contains("s2t") || $0.detail.contains("t2s")) }, "Implemented Chinese conversion is removed from missing-host findings")
        print("PASS production s2t headers, t2s search/detail/catalog/body, Java String, exclusions and identity/two-chapter checking")
        for code in [
            #"try{java.s2t('龙'.repeat(700000));}catch(e){}result;"#,
            #"try{for(var i=0;i<513;i++)java.t2s('龍');}catch(e){}result;"#,
            #"try{java.t2s(String.fromCharCode(0xd800));}catch(e){}result;"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let bad = try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0]
            let failed = await SourceValidator.check(bad, keyword: "龙门規則", fetch: fetch)
            try check(failed.outcome == .compatibility && failed.stage == "正文第 1 章", "Caught Chinese limits and object/UTF-16 gaps retain engine evidence in body checking")
        }
        var protectedClass = fields
        protectedClass["ruleContent"] = ["content": #"$.body@js:try{source.s2t(result).getClass();}catch(e){}result;"#]
        let classReport = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: protectedClass)).sources[0], keyword: "龙门規則", fetch: fetch)
        try check(classReport.outcome == .samplePassed, "Original reader Chinese String Class is protected rather than an engine gap")
        var caught = fields; caught["ruleContent"] = ["content": #"$.body@js:try{java.t2s(null)}catch(e){java.t2s(result)}"#]
        let recovered = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: caught)).sources[0], keyword: "龙门規則", fetch: fetch)
        try check(recovered.outcome == .samplePassed, "Ordinary Chinese argument failures remain recoverable with valid output")
        print("PASS caught Chinese text/call limits, object/UTF-16 gaps and ordinary argument recovery classification")
    }
}
