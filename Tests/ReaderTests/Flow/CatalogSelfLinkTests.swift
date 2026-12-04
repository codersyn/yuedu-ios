import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func catalogSelfLinks() async throws {
        let base = URL(string: "https://catalog-self.invalid")!
        for mode in ["single", "chain", "listed", "post", "redirect"] {
            let fields: [String: Any] = [
                "bookSourceUrl": base.absoluteString, "bookSourceName": "自产末页链接",
                "searchUrl": "/search", "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
                "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
                "ruleToc": ["chapterList": "$.items", "chapterName": "$.name", "chapterUrl": "$.url", "nextTocUrl": "$.next"],
                "ruleContent": ["content": "$.body"]
            ]
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            var catalogs = 0
            let fetch: BookReader.Fetch = { request in
                let url = request.url!, value: [String: Any], responseURL: URL
                switch url.path {
                case "/search": value = ["books": [["name": "末页书", "author": "作者", "url": "/book"]]]; responseURL = url
                case "/book":
                    if mode == "redirect" {
                        catalogs += 1; responseURL = base.appendingPathComponent("catalog/final")
                        value = ["name": "末页书", "author": "作者", "items": [["name": "第一章", "url": "/read/one"], ["name": "第二章", "url": "/read/two"]], "next": [responseURL.absoluteString]]
                    } else {
                        responseURL = url
                        value = ["name": "末页书", "author": "作者", "toc": mode == "post" ? "/toc,{'method':'POST','body':'page=1'}" : "/toc/0"]
                    }
                case "/toc":
                    try check(mode == "post" && request.httpMethod == "POST", "Options on same URL stay actual POST requests")
                    catalogs += 1; responseURL = url
                    let first = String(data: request.httpBody!, encoding: .utf8) == "page=1"
                    value = ["items": [["name": first ? "第一章" : "第二章", "url": first ? "/read/one" : "/read/two"]], "next": first ? ["/toc,{'method':'POST','body':'page=2'}"] : ["/toc"]]
                case "/toc/0", "/toc/1", "/toc/2":
                    catalogs += 1; responseURL = url
                    let position = Int(url.lastPathComponent)!
                    let items = mode == "single" ? [["name": "第一章", "url": "/read/one"], ["name": "第二章", "url": "/read/two"]] : [["name": "第\(position + 1)章", "url": "/read/\(position)"]]
                    var next = [url.absoluteString]
                    if mode == "chain", position < 2 { next.append("/toc/\(position + 1)") }
                    if mode == "listed" { next += position == 0 ? ["/toc/1", "/toc/2"] : ["/unreachable"] }
                    value = ["items": items, "next": next]
                default:
                    try check(url.path.hasPrefix("/read/"), "Self filtering chooses correct single/multiple page traversal")
                    responseURL = url; value = ["body": String(repeating: "末页链接不同正文" + url.path, count: 40)]
                }
                return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: responseURL)
            }
            let report = await SourceValidator.check(source, keyword: "末页书", expectedTitle: "末页书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
            try check(report.outcome == .samplePassed, "Original self-link exclusion yields identity and two distinct chapters: \(mode) \(report.detail)")
            try check(catalogs == (mode == "chain" || mode == "listed" ? 3 : mode == "post" ? 2 : 1), "Catalogs fetched once with correct post-filter traversal: \(mode)")
        }
        print("PASS original catalog self links, pre-filtered branching, redirected response, distinct POST bodies and strict two chapters")
    }
}
