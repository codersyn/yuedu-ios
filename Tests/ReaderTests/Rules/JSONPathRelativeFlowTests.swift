import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func jsonPathRelativeFlow() async throws {
        let fields: [String: Any] = [
            "bookSourceUrl": "https://relative-json.invalid", "bookSourceName": "自产递归裸路径",
            "searchUrl": "/search", "ruleSearch": ["bookList": ".bookList[*]", "name": ".title", "author": ".author", "bookUrl": ".url"],
            "ruleBookInfo": ["init": ".info", "name": ".title", "author": ".author", "tocUrl": ".toc"],
            "ruleToc": ["chapterList": ".chapters[*]", "chapterName": ".title", "chapterUrl": ".url"],
            "ruleContent": ["content": ".content"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let fetch: BookReader.Fetch = { request in
            let url = request.url!, value: [String: Any]
            switch url.path {
            case "/search": value = ["code": 0, "data": ["bookList": [["title": "递归书", "author": "作者", "url": "/book"]]]]
            case "/book": value = ["title": "未选中的标题", "data": ["info": ["title": "递归书", "author": "作者", "toc": "/toc"]]]
            case "/toc": value = ["data": ["chapters": [["title": "第一章", "url": "/one"], ["title": "第二章", "url": "/two"]]]]
            default: value = ["data": ["content": String(repeating: "递归路径不同正文" + url.path, count: 40)]]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
        }
        let passed = await SourceValidator.check(source, keyword: "递归书", expectedTitle: "递归书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
        try check(passed.outcome == .samplePassed, "Original leading-dot paths traverse nested search/info/catalog/body: \(passed.detail)")
        let wrongSchema = await SourceValidator.check(source, keyword: "递归书", fetch: { request in
            if request.url!.path == "/search" { return ReaderPage(html: #"{"data":{"different":[]}}"#, url: request.url!) }
            return try await fetch(request)
        }, stateStore: try ScriptStateStore(fileURL: nil))
        try check(wrongSchema.outcome != .samplePassed && wrongSchema.stage == "搜索", "Recursive path still rejects an unrelated response schema")
        print("PASS original relative JSON paths through nested lists, indefinite detail init, fields and strict two-chapter validation")
    }
}
