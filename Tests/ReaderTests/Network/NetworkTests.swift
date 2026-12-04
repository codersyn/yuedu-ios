import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func scriptNetwork() async throws {
        try await Task.detached {
            let base = URL(string: "https://fixture.invalid")!
            var requests: [URLRequest] = []
            let network = ScriptNetwork(base: base, headers: ["Authorization": "Fixture secret"]) { request, timeout in
                try check(timeout > 0 && timeout <= 15, "bounded host timeout")
                requests.append(request)
                return ReaderPage(html: "响应正文", url: request.url!, status: 503, headers: ["x-fixture": "yes"])
            }
            let variables = RuleVariables(); try variables.put("id", "book")
            let script = """
            var value=java.get('api',{'X-Request':'fixture'});
            [java.get('id'),value.code(),value.body(),value.header('X-Fixture'),java.ajax('/ajax'),java.post('/post','a=1',{}).body()]
            """
            let values = try ScriptRuntime.evaluate(script, baseURL: "https://fixture.invalid/dir/page", variables: variables, network: network) as! [Any]
            try check(values[0] as? String == "book" && values[1] as? Int == 503 && values[2] as? String == "响应正文" && values[3] as? String == "yes", "get response and variable overload")
            try check(requests[0].url?.path == "/dir/api" && requests[0].value(forHTTPHeaderField: "X-Request") == "fixture", "relative network URL and explicit headers")
            try check(requests[0].value(forHTTPHeaderField: "Authorization") == nil && requests[1].value(forHTTPHeaderField: "Authorization") == "Fixture secret", "direct get uses explicit headers; ajax includes same-origin source headers")
            try check(requests[2].httpMethod == "POST" && requests[2].httpBody == Data("a=1".utf8), "post host body")
            _ = try network.request("https://other.invalid/test", method: "GET", body: "", headersJSON: "{}")
            try check(requests.last!.value(forHTTPHeaderField: "Authorization") == nil, "default header not sent to different origin")
            let hosts = ScriptNetwork(base: base, headers: ["X-Source": "source"], directFetch: { request, _ in
                requests.append(request)
                return ReaderPage(html: "unused HEAD body", url: request.url!, status: 302, headers: ["location": "/redirect-target"])
            }, fetch: { request, _ in
                requests.append(request)
                return ReaderPage(html: "connected", url: request.url!, headers: [:])
            })
            let response = try ScriptRuntime.evaluate("[java.connect('/c','{\"X-Explicit\":\"connect\"}').body(),java.head('/h',{'X-Explicit':'head'}).header('Location'),java.head('/h',{}).body()]", network: hosts) as? [String]
            try check(response == ["connected", "/redirect-target", ""], "connect string headers and HEAD no-body redirect response")
            try check(requests[4].value(forHTTPHeaderField: "X-Source") == nil && requests[4].value(forHTTPHeaderField: "X-Explicit") == "connect", "connect explicit header map replaces source defaults")
            try check(requests[5].httpMethod == "HEAD" && requests[5].httpBody == nil && requests[5].value(forHTTPHeaderField: "X-Source") == nil, "direct HEAD method and headers")
            do { _ = try network.request("file:///etc/passwd", method: "GET", body: "", headersJSON: "{}"); throw NSError(domain: "host file URL accepted", code: 1) }
            catch ReaderError.invalidURL { }
            do { _ = try network.request("/x", method: "GET", body: "", headersJSON: #"{"Host":"other.invalid"}"#); throw NSError(domain: "host header accepted", code: 1) }
            catch is SourceHeaders.HeaderError { }
            let limited = ScriptNetwork(base: base, headers: [:]) { request, _ in ReaderPage(html: "ok", url: request.url!) }
            for _ in 0..<8 { _ = try limited.request("/x", method: "GET", body: "", headersJSON: "{}") }
            do { _ = try limited.request("/x", method: "GET", body: "", headersJSON: "{}"); throw NSError(domain: "request limit ignored", code: 1) }
            catch ReaderError.unsupported { }
            let large = ScriptNetwork(base: base, headers: [:]) { request, _ in ReaderPage(html: String(repeating: "x", count: 8 * 1024 * 1024 + 1), url: request.url!) }
            do { _ = try large.request("/x", method: "GET", body: "", headersJSON: "{}"); throw NSError(domain: "response limit ignored", code: 1) }
            catch ReaderError.unsupported { }
            let slow = ScriptNetwork(base: base, headers: [:]) { request, _ in
                Thread.sleep(forTimeInterval: 0.7)
                return ReaderPage(html: "slow", url: request.url!)
            }
            try check(ScriptRuntime.evaluate("java.ajax('/slow') + '-after'", network: slow) as? String == "slow-after", "network wait does not consume JS CPU allowance")
            print("PASS script HTTP hosts, response metadata, variable overload and request boundaries")

            let fields: [String: Any] = [
                "bookSourceUrl": base.absoluteString, "bookSourceName": "网络脚本夹具", "searchUrl": "/search?q={{key}}",
                "ruleSearch": ["bookList": "@js:JSON.parse(java.ajax('/search-data')).books", "name": "$.name", "bookUrl": "$.url"],
                "ruleBookInfo": ["init": "<js>JSON.parse(java.ajax('/detail-data'))</js>$.book", "tocUrl": "$.toc"],
                "ruleToc": ["chapterList": "@js:JSON.parse(java.get('/toc-data',{}).body()).chapters", "chapterName": "$.name", "chapterUrl": "$.url"],
                "ruleContent": ["content": "<js>JSON.parse(java.post('/content-data','id=1',{}).body())</js>$.body"]
            ]
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            let reader = BookReader(source: source, hostFetch: { request, _ in
                let value: String
                switch request.url!.path {
                case "/search-data": value = #"{"books":[{"name":"正确书","url":"/book"}]}"#
                case "/detail-data": value = #"{"book":{"toc":"/toc"}}"#
                case "/toc-data": value = #"{"chapters":[{"name":"正确章","url":"/read"}]}"#
                case "/content-data": value = #"{"body":"<p>正确正文</p>"}"#
                default: throw ReaderError.invalidURL
                }
                return ReaderPage(html: value, url: request.url!)
            }, fetch: { ReaderPage(html: "{}", url: $0.url!) })
            return reader
        }.value.networkFlowCheck()
    }
}

private extension BookReader {
    func networkFlowCheck() async throws {
        let books = try await search("正确书")
        let chapters = try await chapters(books[0])
        let text = try await content(chapters[0])
        try check(books[0].title == "正确书" && chapters[0].title == "正确章" && text == "正确正文", "network-backed full flow")
        print("PASS network-backed search/detail/catalog/content flow")
    }
}
