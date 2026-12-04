import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func stageRequests() async throws {
        let base = URL(string: "https://fixture.invalid/search/")!
        func options(_ address: String, _ body: [String: String], headers: [String: String] = [:], js: String = "") throws -> String {
            address + "," + String(decoding: try JSONSerialization.data(withJSONObject:
                ["method": "POST", "body": body, "headers": headers, "js": js], options: [.sortedKeys]), as: UTF8.self)
        }
        func json(_ value: [String: Any]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
        }
        let bookURL = try options("/book", ["book": "one"], headers: ["X-Stage": "detail"],
            js: "if(key!==null||page!==null)throw new Error('search context leaked');java.put('token','signed');result+'?signature='+java.get('token')")
        let chapterOne = try options("read", ["id": "1", "part": "1", "book": "{{book.name}}", "title": "{{title}}"], headers: ["X-Stage": "content", "X-Title": "{{chapter.title}}"])
        let chapterTwo = try options("read", ["id": "2", "part": "1", "book": "{{book.name}}", "title": "{{title}}"], headers: ["X-Stage": "content", "X-Title": "{{chapter.title}}"])
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "阶段请求夹具",
            "header": "{'X-Default':'kept','X-Stage':'default'}", "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name", "chapterUrl": "$.url", "nextTocUrl": "$.next"],
            "ruleContent": ["content": "$.body", "nextContentUrl": "$.next"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let fetch: BookReader.Fetch = { request in
            let url = request.url!
            try check(request.value(forHTTPHeaderField: "X-Default") == "kept", "source headers survive every stage")
            let body = try request.httpBody.map { try JSONSerialization.jsonObject(with: $0) as! [String: String] } ?? [:]
            let data: [String: Any]
            var redirect = url
            switch url.path {
            case "/search":
                data = ["books": [["name": "正确书", "author": "作者", "url": bookURL],
                    ["name": "第二书", "author": "作者", "url": try options("/book", ["book": "two"])]]]
            case "/book":
                try check(request.httpMethod == "POST" && body["book"] == "one", "detail preserves POST body")
                try check(request.value(forHTTPHeaderField: "X-Stage") == "detail" && url.query == "signature=signed", "option JS after resolution and per-request header override")
                redirect = URL(string: "https://fixture.invalid/directory/book")!
                data = ["name": "正确书", "author": "作者", "toc": try options("toc", ["page": "1"], headers: ["X-Stage": "toc"])]
            case "/directory/toc":
                try check(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "X-Stage") == "toc", "catalog request options and redirected relative base")
                if body["page"] == "1" {
                    data = ["chapters": [["name": "第一章", "url": chapterOne]],
                        "next": try options("toc", ["page": "2"], headers: ["X-Stage": "toc"])]
                } else {
                    try check(body["page"] == "2", "catalog POST page identity")
                    data = ["chapters": [["name": "第一章", "url": chapterOne], ["name": "第二章", "url": chapterTwo]]]
                }
            case "/directory/read":
                try check(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "X-Stage") == "content", "chapter and content pagination use POST")
                let title = body["id"] == "1" ? "第一章" : "第二章"
                if body["part"] == "1" {
                    try check(body["book"] == "正确书" && body["title"] == title && request.value(forHTTPHeaderField: "X-Title") == title, "stage bindings expanded safely in body and headers")
                    data = ["body": String(repeating: title + "正确正文", count: 30),
                        "next": try options("read", ["id": body["id"]!, "part": "2"], headers: ["X-Stage": "content"])]
                } else {
                    try check(body["part"] == "2", "body distinguishes same-endpoint content pages")
                    data = ["body": title + "续页内容"]
                }
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: try json(data), url: redirect)
        }
        let reader = BookReader(source: source, fetch: fetch)
        let books = try await reader.search("正确书")
        try check(books.count == 2 && books[0].url == books[1].url && books[0].id != books[1].id, "same POST endpoint keeps different books")
        let chapters = try await reader.chapters(books[0])
        try check(chapters.map(\.title) == ["第一章", "第二章"] && chapters[0].url == chapters[1].url && chapters[0].id != chapters[1].id, "catalog dedup retains different POST chapter bodies")
        let content = try await reader.content(chapters[0])
        try check(content.hasSuffix("第一章续页内容"), "same-endpoint POST content pagination")
        let report = await SourceValidator.check(source, keyword: "正确书", expectedTitle: "正确书", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "production detector requires identity and two distinct POST chapters")
        print("PASS POST detail/catalog/content, redirected bases, option JS, distinct endpoints and full detection")

        for (page, path) in [(1, "/first"), (2, "/next"), (4, "/next")] {
            let request = try ReaderRequest.search(template: "/<first,next>?n={{({x:{n:page}}).x.n}}", keyword: "x", page: page, base: base, headers: [:])
            try check(request.url?.path == path && request.url?.query == "n=\(page)", "balanced JS runs before page alternatives")
        }
        let literalKey = "{{throw new Error('never execute keyword')}}"
        let safe = try ReaderRequest.search(template: "/post,{'method':'POST','body':{'q':'{{key}}'}}", keyword: literalKey, page: 1, base: base, headers: [:])
        let safeBody = try JSONSerialization.jsonObject(with: safe.httpBody!) as! [String: String]
        try check(safeBody["q"] == literalKey, "expanded values never execute as a second template")
        let withNewline = try ReaderLink("/post,{'method':'POST','body':'line1\\nline2'}", base: base)
        let newlineRequest = try ReaderRequest.make(template: withNewline.template, base: withNewline.base, headers: [:], field: "ruleToc.chapterUrl")
        try check(String(data: newlineRequest.httpBody!, encoding: .utf8) == "line1\nline2", "newlines in bodies are not URL validation failures")
        var scriptContext = RuleContext(); scriptContext.bindings["book"] = ["name": "正确书"]
        let scripted = try ReaderLink("@js:java.put('requested','yes');'/late?name='+encodeURIComponent(book.name)", base: base)
        try check(scriptContext.variables.get("requested").isEmpty, "link construction does not execute JS")
        let late = try ReaderRequest.make(template: scripted.template, base: scripted.base, headers: [:], context: scriptContext, field: "ruleToc.chapterUrl")
        try check(late.url?.path == "/late" && scriptContext.variables.get("requested") == "yes", "whole URL script executes only on request")
        print("PASS balanced URL templates, page alternatives, literal substitution and deferred link scripts")

        for (rule, outcome) in [("/book,{'method':'POST'", SourceCheckReport.Outcome.uncertain),
            ("/book,{'method':1}", .configuration), ("/book,{'charset':false}", .configuration),
            ("/book,{'webView':true}", .compatibility), ("/book,{'method':'POST','js':'result=\"file:///private/data\"'}", .uncertain)] {
            let failed = await SourceValidator.check(source, keyword: "正确书", fetch: { request in
                try check(request.url?.path == "/search", "invalid detail rule must stop before website request")
                return ReaderPage(html: try json(["books": [["name": "正确书", "author": "作者", "url": rule]]]), url: request.url!)
            })
            try check(failed.outcome == outcome && failed.stage == "详情" && failed.detail.contains("ruleSearch.bookUrl"), "request failures retain category, stage and source field")
        }
        for invalid in ["/x,{'method':'POST','headers':{'X-Test':'{{String.fromCharCode(13,10)}}'}}", String(repeating: "x", count: 1024 * 1024 + 1)] {
            do {
                _ = try ReaderRequest.make(template: invalid, base: base, headers: [:], field: "ruleToc.chapterUrl")
                throw NSError(domain: "invalid request accepted", code: 1)
            } catch let error where ReaderFailure.classify(error) == .configuration || ReaderFailure.classify(error) == .engine { }
        }
        let cycle = BookReader(source: source, fetch: { request in
            let body = try options("read", ["id": "1"], headers: ["X-Stage": "content"])
            return ReaderPage(html: try json(["body": "非空正文", "next": body]), url: request.url!)
        })
        do { _ = try await cycle.content(chapters[0]); throw NSError(domain: "POST pagination cycle accepted", code: 1) }
        catch ReaderError.paginationLimit { }
        let cancellable = BookReader(source: source, fetch: { _ in
            try await Task.sleep(nanoseconds: 10_000_000_000)
            throw URLError(.timedOut)
        })
        let cancellation = Task { try await cancellable.content(chapters[0]) }
        cancellation.cancel()
        do { _ = try await cancellation.value; throw NSError(domain: "cancelled reading continued", code: 1) }
        catch is CancellationError { }
        print("PASS staged request failures, invalid headers, size limits, POST cycles and cancellation")
    }
}
