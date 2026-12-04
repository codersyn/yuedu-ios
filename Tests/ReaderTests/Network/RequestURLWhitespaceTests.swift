import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func requestURLWhitespace() async throws {
        let base = URL(string: "https://fixture.invalid")!, context = RuleContext()
        let count = "{{java.put('expansions',String(Number(java.get('expansions')||'0')+1));''}}"
        for target in ["/search", "https://fixture.invalid/search"] {
            let before = Int(try context.variables.get("expansions")) ?? 0
            let request = try ReaderRequest.search(template: count + "\n\t" + target + "?q={{key}}{{'  '}}",
                keyword: "空白 &", page: 1, base: base, headers: [:], context: context)
            try check(request.url?.path == "/search" && request.url?.query?.contains("%20%26") == true,
                      "URL expansion trims only surrounding whitespace and preserves encoded queries")
            try check(context.variables.get("expansions") == String(before + 1), "Side effects run once before trimming")
        }
        do {
            _ = try ReaderRequest.make(template: "/se{{'\\n'}}arch", base: base, headers: [:], field: "searchUrl")
            throw NSError(domain: "Internal URL newline accepted", code: 1)
        } catch ReaderError.invalidURL { }
        for post in [false, true] {
            let options = post ? ",{method:'POST',body:'  q={{key}}  ',headers:{'X-Padding':' value '}}" : ""
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: [
                "bookSourceUrl": base.absoluteString, "bookSourceName": "URL 空白自产夹具",
                "searchUrl": "{{cookie.removeCookie(source.getKey())}}\n/search?q={{key}}" + options,
                "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
                "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
                "ruleToc": ["chapterList": "$.items", "chapterName": "$.name", "chapterUrl": "$.url"],
                "ruleContent": ["content": "$.body"]
            ])).sources[0]
            let fetch: BookReader.Fetch = { request in
                let url = request.url!, value: [String: Any]
                switch url.path {
                case "/search":
                    try check(request.httpMethod == (post ? "POST" : "GET") && url.query == "q=%E7%A9%BA%E7%99%BD%E4%B9%A6", "Cleanup template preserves method/query")
                    if post {
                        try check(String(data: request.httpBody ?? Data(), encoding: .utf8) == "  q=%E7%A9%BA%E7%99%BD%E4%B9%A6  " && request.value(forHTTPHeaderField: "X-Padding") == " value ", "URL trimming preserves body/header whitespace")
                    }
                    value = ["books": [["name": "空白书", "author": "作者", "url": "/book"]]]
                case "/book": value = ["name": "空白书", "author": "作者", "toc": "/toc"]
                case "/toc": value = ["items": [["name": "第一章", "url": "/read/1"], ["name": "第二章", "url": "/read/2"]]]
                default: value = ["body": String(repeating: "自产不同正文" + url.path, count: 80)]
                }
                return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
            }
            let report = await SourceValidator.check(source, keyword: "空白书", expectedTitle: "空白书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
            try check(report.outcome == .samplePassed, "Cookie cleanup/newline template completes identity and distinct chapters")
        }
        print("PASS post-expansion URL whitespace, once-only side effects, query/body/header preservation, internal-newline rejection and two-chapter flows")
    }
}
