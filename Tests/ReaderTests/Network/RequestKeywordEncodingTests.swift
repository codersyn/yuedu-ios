import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func requestKeywordEncoding() async throws {
        let base = URL(string: "https://keyword-charset.invalid")!
        let traditional = "/search,{'method':'POST','body':'type=articlename&searchkey={{java.s2t(key)}}','charset':'big5','webView':true}"
        let request = try ReaderRequest.search(template: traditional, keyword: "斗罗大陆", page: 1, base: base, headers: [:])
        try check(try ReaderRequest.decoded(request.httpBody!, charset: "Big5") == "type=articlename&searchkey=斗羅大陸" && request.httpMethod == "POST", "Original template transforms the keyword before actual Big5 conversion")
        let unused = try ReaderRequest.search(template: "/search?fixed=1,{'charset':'big5'}", keyword: "🙂", page: 1, base: base, headers: [:])
        try check(unused.url?.query == "fixed=1", "Unused raw key is never converted")
        let jsonTemplate = "/search,{'method':'POST','body':{'query':'{{key}}'},'charset':'big5'}"
        let jsonRequest = try ReaderRequest.search(template: jsonTemplate, keyword: "🙂斗罗大陆", page: 1, base: base, headers: [:])
        let jsonBody = try JSONSerialization.jsonObject(with: jsonRequest.httpBody!) as! [String: String]
        try check(jsonBody["query"] == "🙂斗罗大陆", "JSON raw key retains Unicode and UTF8 body encoding")
        let repeated = try ReaderRequest.search(template: "/search?a={{key}}&b={{key}},{'charset':'GBK'}", keyword: "中文", page: 1, base: base, headers: [:])
        try check(repeated.url?.query == "a=%D6%D0%CE%C4&b=%D6%D0%CE%C4", "Repeated encoded key keeps original encoded bytes")
        do {
            _ = try ReaderRequest.search(template: "/search?q={{key}},{'charset':'big5'}", keyword: "🙂", page: 1, base: base, headers: [:])
            throw NSError(domain: "Unencodable used key accepted", code: 1)
        } catch ReaderError.encoding { }
        for json in [false, true] {
            let fields: [String: Any] = [
                "bookSourceUrl": base.absoluteString, "bookSourceName": "自产关键词编码",
                "searchUrl": json ? jsonTemplate : traditional.replacingOccurrences(of: ",'webView':true", with: ""),
                "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
                "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
                "ruleToc": ["chapterList": "$.items", "chapterName": "$.name", "chapterUrl": "$.url"],
                "ruleContent": ["content": "$.body"]
            ]
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            let fetch: BookReader.Fetch = { request in
                let url = request.url!, value: [String: Any]
                switch url.path {
                case "/search":
                    if json {
                        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String]
                        try check(body["query"] == "斗罗大陆", "Production JSON request preserves raw keyword")
                    } else {
                        try check(try ReaderRequest.decoded(request.httpBody!, charset: "Big5") == "type=articlename&searchkey=斗羅大陸", "Production request encodes transformed keyword")
                    }
                    value = ["books": [["name": "繁体书", "author": "作者", "url": "/book"]]]
                case "/book": value = ["name": "繁体书", "author": "作者", "toc": "/toc"]
                case "/toc": value = ["items": [["name": "一", "url": "/one"], ["name": "二", "url": "/two"]]]
                default: value = ["body": String(repeating: "自产不同正文" + url.path, count: 40)]
                }
                return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
            }
            let report = await SourceValidator.check(source, keyword: "斗罗大陆", expectedTitle: "繁体书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
            try check(report.outcome == .samplePassed, "Keyword transformation reaches strict identity and different chapters: \(report.detail)")
        }
        print("PASS lazy keyword conversion, transformed Big5, JSON raw keys, repeated bytes, failure boundary and reading flows")
    }
}
