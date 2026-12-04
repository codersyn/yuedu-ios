import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func requestTemplateOrder() async throws {
        try jsoupStandalone()
        let base = URL(string: "https://template-order.invalid")!
        let context = RuleContext()
        let input = #"/search,{'zdy':'{{java.put("order", "first")}}','method':'POST','headers':{'X-Order':'{{java.get("order")}}'},'body':'q={{java.put("order",java.get("order")+"-body")}}&key={{key}}','extra':['{{java.put("order",java.get("order")+"-last")}}'] }"#
        let request = try ReaderRequest.search(template: input, keyword: "中文", page: 1, base: base, headers: [:], context: context)
        try check(request.value(forHTTPHeaderField: "X-Order") == "first", "Headers capture the declaration-time value")
        try check(String(decoding: request.httpBody!, as: UTF8.self) == "q=first-body&key=%E4%B8%AD%E6%96%87", "Custom prelude runs before the body and its result is evaluated once")
        try check(context.variables.get("order") == "first-body-last", "Nested ignored option executes in declaration order")
        let reversed = try ReaderRequest.search(template: #"/search,{'method':'POST','body':'q={{java.put("order","body-first")}}','zdy':'{{java.put("order","after-body")}}'}"#,
            keyword: "书", page: 1, base: base, headers: [:], context: context)
        try check(String(decoding: reversed.httpBody!, as: UTF8.self) == "q=body-first" && context.variables.get("order") == "after-body", "Custom fields are not all moved before the body")
        _ = try ReaderRequest.search(template: #"/search,{'zdy':'{{java.put("dup","first")}}','zdy':'{{java.put("dup",java.get("dup")+"-second")}}'}"#,
            keyword: "书", page: 1, base: base, headers: [:], context: context)
        try check(context.variables.get("dup") == "first-second", "Duplicate field templates execute before JSON last-value handling")
        let ignored = try ReaderRequest.search(template: #"/search,{'method':'GET','body':'{{java.put("get-body","executed")}}','extra':{'nested':'{{java.put("nested","yes")}}'}}"#,
            keyword: "🙂", page: 1, base: base, headers: [:], context: context)
        try check(ignored.httpBody == nil && context.variables.get("get-body") == "executed" && context.variables.get("nested") == "yes", "GET ignores its body after template side effects")
        let literal = try ReaderRequest.search(template: #"/search,{'method':'POST','body':{'text':'{{String.fromCharCode(123,123)+"throw new Error(1)"+String.fromCharCode(125,125)}}','key':'{{key}}'}}"#,
            keyword: "书\"\\{{throw new Error('keyword replay')}}", page: 1, base: base, headers: [:])
        let json = try JSONSerialization.jsonObject(with: literal.httpBody!) as! [String: String]
        try check(json["text"] == "{{throw new Error(1)}}" && json["key"] == "书\"\\{{throw new Error('keyword replay')}}", "Private interpolation results and key data are restored without script replay")
        for option in ["retry", "type", "serverID", "origin"] {
            do { _ = try ReaderRequest.search(template: "/search,{\"" + option + "\":1}", keyword: "书", page: 1, base: base, headers: [:]); throw NSError(domain: "Original unimplemented option ignored", code: 1) }
            catch ReaderError.unsupported { }
        }
        for code in ["while(true){}", "java.readFile('fixture')", "(function(){try{java.readFile('fixture')}catch(e){}return 'fallback'})()"] {
            do { _ = try ReaderRequest.search(template: "/search,{'custom':'{{" + code + "}}'}", keyword: "书", page: 1, base: base, headers: [:]); throw NSError(domain: "Ignored option hid an engine failure", code: 1) }
            catch { try check(ReaderFailure.classify(error) == .engine, "Custom template retains engine evidence") }
        }
        for extra in ["['" + Array(repeating: "{{1}}", count: 129).joined(separator: "','") + "']",
                      "['{{\"x\".repeat(600000)}}','{{\"y\".repeat(600000)}}']"] {
            do { _ = try ReaderRequest.search(template: "/search,{'custom':" + extra + "}", keyword: "书", page: 1, base: base, headers: [:]); throw NSError(domain: "Custom template aggregate bound ignored", code: 1) }
            catch { try check(ReaderFailure.classify(error) == .engine, "Custom template aggregate work and memory remain bounded") }
        }
        do {
            let deep = "/search,{'custom':" + String(repeating: "[", count: 513) + "0" + String(repeating: "]", count: 513) + "}"
            _ = try ReaderRequest.search(template: deep, keyword: "书", page: 1, base: base, headers: [:])
            throw NSError(domain: "Ordered request parser depth bound lost", code: 1)
        } catch { try check(ReaderFailure.classify(error) == .engine, "Parser depth remains an engine bound after ordered transformation") }
        print("PASS declaration-ordered custom/nested/duplicate/GET templates, literal results and preserved execution boundaries")

        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "自产清会话请求",
            "searchUrl": "/search,{\"zdy\":\"{{cookie.removeCookie(source.getKey())}}\",\"method\":\"POST\",\"body\":\"act={{org.jsoup.Jsoup.parse(java.ajax(source.getKey()+'/form')).select('#searchForm').select('[name=act]').attr('value')}}&q={{key}}\"}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.items", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "$.body"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        try check(!SourceCompatibility.inspect(source).contains { $0.field == "searchUrl.zdy" && $0.kind == .unsupported }, "Static inspection no longer calls the custom field unsupported")
        let host: (URLRequest, TimeInterval) throws -> ReaderPage = { request, _ in
            try check(request.url?.path == "/form" && request.value(forHTTPHeaderField: "Cookie")?.contains("stale=") != true, "Cookie clear precedes the real host request")
            return ReaderPage(html: "<form id=searchForm><input name=act value=fresh-act></form>", url: request.url!)
        }
        let fetch: BookReader.Fetch = { request in
            let url = request.url!, value: [String: Any]
            switch url.path {
            case "/search":
                try check(String(decoding: request.httpBody!, as: UTF8.self) == "act=fresh-act&q=%E7%9B%AE%E6%A0%87%E4%B9%A6", "Host result enters the POST body exactly once")
                value = ["books": [["name": "目标书", "author": "作者", "url": "/book"]]]
            case "/book": value = ["name": "目标书", "author": "作者", "toc": "/toc"]
            case "/toc": value = ["items": [["name": "一", "url": "/one"], ["name": "二", "url": "/two"]]]
            default: value = ["body": String(repeating: "自产不同正文" + url.path, count: 40)]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
        }
        let jar = URLSessionConfiguration.ephemeral.httpCookieStorage!
        _ = try ScriptCookies.call("set", url: base.absoluteString, value: "stale=old", storage: jar)
        let reader = BookReader(source: source, cookieStorage: jar, stateStore: try ScriptStateStore(fileURL: nil), hostFetch: host, fetch: fetch)
        let books = try await reader.search("目标书")
        try check(ScriptCookies.call("get", url: base.absoluteString, value: "", storage: jar).isEmpty, "The existing source cookie is cleared")
        let chapters = try await reader.chapters(books[0])
        try check(chapters.count == 2, "Cookie prelude reaches the catalog")
        let first = try await reader.content(chapters[0]), second = try await reader.content(chapters[1])
        try check(first != second, "Cookie prelude reaches different chapter bodies")
        let report = await SourceValidator.check(source, keyword: "目标书", fetch: fetch, hostFetch: host, stateStore: try ScriptStateStore(fileURL: nil))
        try check(report.outcome == .samplePassed, "Ordered request templates reach strict identity and two chapters: " + report.detail)
        print("PASS cookie prelude before AJAX/POST and strict production identity/catalog/two-chapter flow")
    }
}
