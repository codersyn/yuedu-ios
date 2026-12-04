import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func sourceBaseFragments() async throws {
        let cases = [
            ("https://base-fixture.invalid##备注", "/search"),
            ("https://base-fixture.invalid#grid tr!0#备注", "/search"),
            ("https://base-fixture.invalid/books/base.html?old=1##备注", "/books/search"),
            ("https://base-fixture.invalid/#备注", "/search"),
            ("https://base-fixture.invalid/books/base.html#plain", "/books/search")
        ]
        func fields(_ key: String) throws -> [String: Any] {
            let literal = String(decoding: try JSONSerialization.data(withJSONObject: key, options: [.fragmentsAllowed]), as: UTF8.self)
            return [
                "bookSourceUrl": key, "bookSourceName": "自产基址备注",
                "searchUrl": "search?q={{key}}",
                "ruleSearch": ["bookList": "$.books", "name": "$.name@js:if(source.bookSourceUrl!==" + literal + ")throw new Error('source key changed');result", "author": "$.author", "bookUrl": "$.url"],
                "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
                "ruleToc": ["chapterList": "$.items", "chapterName": "$.name", "chapterUrl": "$.url"],
                "ruleContent": ["content": "$.body"]
            ]
        }
        for (key, path) in cases {
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields(key))).sources[0]
            try check(source.sourceURL == key, "Import preserves the original source identity including fragment")
            let fetch: BookReader.Fetch = { request in
                let url = request.url!, value: [String: Any]
                try check(url.host == "base-fixture.invalid" && url.fragment == nil, "Fragment remarks never reach network requests")
                switch url.path {
                case path:
                    try check(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "备注书", "Relative search uses the source path and actual keyword")
                    value = ["books": [["name": "备注书", "author": "作者", "url": "/book"]]]
                case "/book": value = ["name": "备注书", "author": "作者", "toc": "/toc"]
                case "/toc": value = ["items": [["name": "一", "url": "/one"], ["name": "二", "url": "/two"]]]
                default: value = ["body": String(repeating: "基址备注不同正文" + url.path, count: 40)]
                }
                return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
            }
            let report = await SourceValidator.check(source, keyword: "备注书", expectedTitle: "备注书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
            try check(report.outcome == .samplePassed, "Fragment fallback preserves source key, strict identity and different bodies: \(report.detail)")
        }
        for key in ["file:///private/source##备注", "https://user:pass@base-fixture.invalid##备注", "https://##备注", "不是地址##备注"] {
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields(key))).sources[0]
            let report = await SourceValidator.check(source, keyword: "备注书", fetch: { _ in
                throw NSError(domain: "Invalid base reached transport", code: 1)
            }, stateStore: try ScriptStateStore(fileURL: nil))
            try check(report.outcome == .compatibility && report.stage == "搜索", "Invalid fragment prefix still fails before transport")
        }
        print("PASS original fragment-marked source bases, relative paths, raw script identity, rejected prefixes and strict two-chapter flows")
    }
}
