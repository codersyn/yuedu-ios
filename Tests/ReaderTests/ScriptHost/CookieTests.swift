import Foundation
import LegadoImport
@testable import LegadoReader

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
        let tokens = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("CookieTokenCases.json"))) as! [[String: Any]]
        for item in tokens {
            let tokenJar = URLSessionConfiguration.ephemeral.httpCookieStorage!
            _ = try ScriptCookies.call("set", url: "https://fixture.invalid", value: item["input"] as! String, storage: tokenJar)
            let expected = item["expected"] as! [String: String]
            let actual = Dictionary(uniqueKeysWithValues: (tokenJar.cookies ?? []).map { ($0.name, $0.value) })
            try check(actual == expected, "original CookieStore token conversion")
        }
        _ = try ScriptCookies.call("set", url: "https://fixture.invalid", value: "session=old", storage: jar)
        _ = try ScriptCookies.call("set", url: "https://fixture.invalid", value: "session=", storage: jar)
        try check(ScriptCookies.call("getKey", url: "https://fixture.invalid", value: "session", storage: jar).isEmpty,
                  "empty value still clears the previous native session value")
        for method in ["set", "replace"] {
            for invalid in ["valid=one; \r\nInjected:yes", "=bad", String(repeating: "x", count: 65537), (0...128).map { "n\($0)=v" }.joined(separator: ";")] {
                let unsafeJar = URLSessionConfiguration.ephemeral.httpCookieStorage!
                do {
                    _ = try ScriptCookies.call(method, url: "https://fixture.invalid", value: invalid, storage: unsafeJar)
                    throw NSError(domain: "unsafe cookie input accepted", code: 1)
                } catch is SourceHeaders.HeaderError { }
                  catch is ReaderError { }
                try check((unsafeJar.cookies ?? []).isEmpty, "cookie validation precedes mutation")
            }
        }
        let fields: [String: Any] = [
            "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "会话夹具", "searchUrl": "/search?q={{key}}",
            "loginCheckJs": "SU=source.getKey();cookies=cookie.getCookie(SU);cookies=String(cookies).replace(/sotime=1;*/,'').replace(/;$/,'');cookie.removeCookie(SU);cookie.setCookie(SU,cookies);result",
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
            case "/toc/shared": text = #"{"chapters":[{"name":"第一章","url":"/read"},{"name":"第二章","url":"/read2"}]}"#
            case "/read": text = #"{"text":"正文"}"#
            case "/read2": text = #"{"text":"后续正文"}"#
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: text, url: request.url!)
        }
        _ = try ScriptCookies.call("set", url: "https://fixture.invalid", value: "session=fixture; sotime=1", storage: jar)
        let books = try await BookReader(source: source, cookieStorage: jar, fetch: fetch).search("目标书")
        let chapters = try await BookReader(source: source, fetch: fetch).chapters(books[0])
        let body = try await BookReader(source: source, fetch: fetch).content(chapters[0])
        let nextBody = try await BookReader(source: source, fetch: fetch).content(chapters[1])
        try check(body == "shared-正文" && nextBody == "shared-后续正文", "original login Cookie cleanup survives reader recreation and two chapters")
        var manual = fields; manual["enabledCookieJar"] = false
        let manualSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: manual)).sources[0]
        let manualReader = BookReader(source: manualSource, fetch: fetch)
        let manualBooks = try await manualReader.search("目标书"), manualChapters = try await manualReader.chapters(manualBooks[0])
        let manualBody = try await manualReader.content(manualChapters[0])
        try check(manualBody == "shared-正文" && !SourceCompatibility.inspect(manualSource).contains { $0.field == "enabledCookieJar" }, "disabling automatic cookies retains explicit cookie hosts and no obsolete boundary finding")
        print("PASS cookie host API, domains, unsafe input and cross-stage session")
    }
}
