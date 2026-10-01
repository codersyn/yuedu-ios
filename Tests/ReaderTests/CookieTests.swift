import Foundation

extension ReaderTests {
    static func cookies() async throws {
        let jar = URLSessionConfiguration.ephemeral.httpCookieStorage!
        let result = try ScriptRuntime.evaluate("""
        cookie.set('https://fixture.invalid','first=one; second=two');
        [cookie.getKey('https://fixture.invalid','first'),java.getCookie('https://fixture.invalid','second'),cookie.get('https://other.invalid')]
        """, cookies: jar) as! [String]
        try check(result == ["one", "two", ""], "cookie hosts and domains")
        let other = URLSessionConfiguration.ephemeral.httpCookieStorage!
        try check(ScriptCookies.call("get", url: "https://fixture.invalid", value: "", storage: other).isEmpty, "cookie containers isolated")
        _ = try ScriptCookies.call("remove", url: "https://fixture.invalid", value: "", storage: jar)
        try check(ScriptCookies.call("get", url: "https://fixture.invalid", value: "", storage: jar).isEmpty, "cookie removal")
        do {
            _ = try ScriptCookies.call("set", url: "https://fixture.invalid", value: "x=1\r\nInjected:yes", storage: jar)
            throw NSError(domain: "cookie header injection accepted", code: 1)
        } catch is SourceHeaders.HeaderError { }
        let fields: [String: Any] = [
            "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "会话夹具", "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books[*]", "name": "@js:cookie.set(baseUrl,'book=shared');JSON.parse(result).name", "bookUrl": "$.url"],
            "ruleBookInfo": ["tocUrl": "@js:'/toc/'+cookie.getKey(baseUrl,'book')"],
            "ruleToc": ["chapterList": "$.chapters[*]", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "@js:java.getCookie(baseUrl,'book')+'-'+JSON.parse(result).text"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let fetch: BookReader.Fetch = { request in
            let text: String
            switch request.url!.path {
            case "/search": text = #"{"books":[{"name":"目标书","url":"/book"}]}"#
            case "/book": text = "{}"
            case "/toc/shared": text = #"{"chapters":[{"name":"第一章","url":"/read"}]}"#
            case "/read": text = #"{"text":"正文"}"#
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: text, url: request.url!)
        }
        let books = try await BookReader(source: source, fetch: fetch).search("目标书")
        let chapters = try await BookReader(source: source, fetch: fetch).chapters(books[0])
        let body = try await BookReader(source: source, fetch: fetch).content(chapters[0])
        try check(body == "shared-正文", "source cookie session survives reader recreation across stages")
        var manual = fields; manual["enabledCookieJar"] = false
        let manualSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: manual)).sources[0]
        let manualReader = BookReader(source: manualSource, fetch: fetch)
        let manualBooks = try await manualReader.search("目标书"), manualChapters = try await manualReader.chapters(manualBooks[0])
        let manualBody = try await manualReader.content(manualChapters[0])
        try check(manualBody == "shared-正文" && !SourceCompatibility.inspect(manualSource).contains { $0.field == "enabledCookieJar" }, "disabling automatic cookies retains explicit cookie hosts and no obsolete boundary finding")
        print("PASS cookie host API, domains, unsafe input and cross-stage session")
    }
}
