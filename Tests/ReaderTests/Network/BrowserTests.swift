import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func browsers() async throws {
        try await Task.detached { try browserHosts() }.value
        let base = URL(string: "https://fixture.invalid")!
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "网页验证夹具",
            "header": "{'User-Agent':'FixtureAgent'}", "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "@js:var c=java.getElement('.book');if(!c.length && result.includes('var buid')){cookie.removeCookie(source.getKey());java.toast('完成后确认');java.startBrowserAwait('/login','网页验证');java.setContent(java.ajax('/search-data?q={{key}}'));java.getElement('.book');}else{c;}", "name": "a@text", "bookUrl": "a@href"],
            "ruleBookInfo": ["tocUrl": "a@href"],
            "ruleToc": ["chapterList": "a", "chapterName": "text", "chapterUrl": "href"],
            "ruleContent": ["content": "p@text"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let storage = URLSessionConfiguration.ephemeral.httpCookieStorage!
        let interaction = ReaderInteraction(present: { request, completion in
            do {
                try check(request.isActive && request.cookies.isEmpty, "source removed old verification cookies before browsing")
                try check(request.request.url?.path == "/login" && request.request.value(forHTTPHeaderField: "User-Agent") == "FixtureAgent", "browser request preserves same-origin UA")
                completion(.success(ReaderBrowserResult(page: ReaderPage(html: "<p>验证完成</p>", url: request.request.url!), cookies: [browserCookie("session", "verified")])))
            } catch { completion(.failure(error)) }
        }, dismiss: { _ in }, notify: { _ in })
        let reader = BookReader(source: source, cookieStorage: storage, hostFetch: { request, _ in
            try check(ScriptCookies.call("getKey", url: base.absoluteString, value: "session", storage: storage) == "verified", "script fetch sees confirmed browser cookies")
            if request.url!.path == "/login" { return ReaderPage(html: "<p>重取验证页</p>", url: request.url!) }
            try check(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "正确书", "verification retry retains search keyword")
            return ReaderPage(html: "<div class=book><a href='/book'>正确书</a></div>", url: request.url!)
        }, interaction: interaction, fetch: { request in
            let html: String
            switch request.url!.path {
            case "/search": html = "<script>var buid='fixture';</script>"
            case "/book": html = "<a href='/toc'>目录</a>"
            case "/toc": html = "<a href='/chapter'>正确章</a>"
            case "/chapter": html = "<p>正确书的正文</p>"
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: html, url: request.url!)
        })
        let books = try await reader.search("正确书")
        let chapters = try await BookReader(source: source, interaction: interaction, fetch: { request in
            let jar = books[0].cookies
            try check(ScriptCookies.call("getKey", url: base.absoluteString, value: "session", storage: jar) == "verified", "browser cookies carried to a fresh chapter reader")
            return ReaderPage(html: request.url!.path == "/book" ? "<a href='/toc'>目录</a>" : "<a href='/chapter'>正确章</a>", url: request.url!)
        }).chapters(books[0])
        let text = try await reader.content(chapters[0])
        try check(books.count == 1 && books[0].title == "正确书" && text == "正确书的正文", "browser verification resumes the correct full reading chain")
        print("PASS confirmed browser-cookie search/detail/catalog/content flow")

        // Keep the original source shape: a final if with no artificial else.
        var originalShape = fields
        var listRules = fields["ruleSearch"] as! [String: String]
        listRules["bookList"] = "@js:c=java.getElement('.book');if(!c.length && result.includes('var buid')){java.startBrowserAwait('/login','网页验证');java.setContent(java.ajax('/search-data?q={{key}}'));java.getElement('.book');}"
        originalShape["ruleSearch"] = listRules
        let faithfulSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: originalShape)).sources[0]
        let normalReader = BookReader(source: faithfulSource, fetch: { request in
            let html: String
            switch request.url!.path {
            case "/search": html = "<div class=book><a href='/book'>正确书</a></div>"
            case "/book": html = "<a href='/toc'>目录</a>"
            case "/toc": html = "<a href='/chapter'>正确章</a>"
            case "/chapter": html = "<p>没有验证码时仍能读取正确书的正文</p>"
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: html, url: request.url!)
        })
        let normalBooks = try await normalReader.search("正确书")
        try check(normalBooks.count == 1 && normalBooks[0].title == "正确书", "original trailing-if list survives without challenge")
        let normalChapters = try await normalReader.chapters(normalBooks[0])
        let normalContent = try await normalReader.content(normalChapters[0])
        try check(normalContent == "没有验证码时仍能读取正确书的正文", "original trailing-if search reaches actual content")
        let verifiedReader = BookReader(source: faithfulSource, cookieStorage: storage, hostFetch: { request, _ in
            return ReaderPage(html: "<div class=book><a href='/book'>正确书</a></div>", url: request.url!)
        }, interaction: ReaderInteraction(present: { request, completion in
            completion(.success(ReaderBrowserResult(page: ReaderPage(html: "已验证", url: request.request.url!), cookies: request.cookies)))
        }, dismiss: { _ in }, notify: { _ in }), fetch: { ReaderPage(html: "<script>var buid='fixture';</script>", url: $0.url!) })
        let verifiedBooks = try await verifiedReader.search("正确书")
        try check(verifiedBooks.count == 1, "original trailing-if retains post-verification list")
        print("PASS original trailing-if list, normal content and verification retry")

        let opened = DispatchSemaphore(value: 0)
        let cancelled = ReaderInteraction(present: { _, _ in opened.signal() }, dismiss: { _ in }, notify: { _ in })
        let waiting = BookReader(source: source, interaction: cancelled, fetch: { ReaderPage(html: "<script>var buid='fixture';</script>", url: $0.url!) })
        let task = Task.detached { try await waiting.search("正确书") }
        let didOpen = await Task.detached { browserOpened(opened) }.value
        try check(didOpen, "cancellable reader opened its browser")
        task.cancel()
        do { _ = try await task.value; throw NSError(domain: "task cancellation ignored", code: 1) }
        catch let error {
            try check(ReaderFailure.classify(error) == .interaction && error.localizedDescription.contains("取消"), "task cancellation closes browser wait without marking source invalid")
        }
        print("PASS reader task cancellation during browser verification")
    }

    static func browserHosts() throws {
        let base = URL(string: "https://fixture.invalid")!
        let storage = URLSessionConfiguration.ephemeral.httpCookieStorage!
        let isolated = URLSessionConfiguration.ephemeral.httpCookieStorage!
        storage.setCookie(browserCookie("old", "remove"))
        isolated.setCookie(browserCookie("other", "untouched"))
        var notices: [String] = []
        let host = ReaderInteraction(present: { request, completion in
            completion(.success(ReaderBrowserResult(page: ReaderPage(html: "<p>已确认</p>", url: URL(string: "https://fixture.invalid/done")!), cookies: [browserCookie("session", "confirmed")])))
        }, dismiss: { _ in }, notify: { notices.append($0) })
        let interaction = ScriptInteraction(host: host, base: base)
        interaction.headers = ["Authorization": "FixtureSecret"]
        let values = try ScriptRuntime.evaluate("java.toast('完成后确认');var r=java.startBrowserAwait('/login','验证',false);[r.body(),r.url,r.urlString(),r.code(),r.isSuccessful(),cookie.getKey(baseUrl,'session')];",
            baseURL: base.absoluteString, cookies: storage, interaction: interaction) as! [Any]
        try check(values[0] as? String == "<p>已确认</p>" && values[1] as? String == "https://fixture.invalid/done" && values[2] as? String == "https://fixture.invalid/done" && values[3] as? Int == 200 && values[4] as? Bool == true && values[5] as? String == "confirmed", "browser response has body and final URL; cookie visible before script resumes")
        try check(notices == ["完成后确认"] && storage.cookies?.contains(where: { $0.name == "old" }) == false, "toast forwarded and browser cookie deletion synchronized")
        try check(isolated.cookies?.count == 1 && isolated.cookies?.first?.name == "other", "browser never touches another source jar")
        var fetched: [String] = []
        let refetchNetwork = ScriptNetwork(base: base, headers: [:]) { request, _ in
            try check(ScriptCookies.call("getKey", url: base.absoluteString, value: "session", storage: storage) == "confirmed", "confirmed cookies are synchronized before refetch")
            fetched.append(request.url!.path)
            return ReaderPage(html: "重取正文", url: request.url!, status: 201)
        }
        let refetchHost = ScriptInteraction(host: host, base: base)
        let refetched = try ScriptRuntime.evaluate("var r=java.startBrowserAwait('/login','验证');[r.body(),r.code(),r.url];", baseURL: base.absoluteString,
            network: refetchNetwork, cookies: storage, interaction: refetchHost) as? [Any]
        try check(refetched?[0] as? String == "重取正文" && refetched?[1] as? Int == 201 && refetched?[2] as? String == "https://fixture.invalid/login" && fetched == ["/login"], "default browser verification refetches original URL with actual HTTP metadata")
        let noRefetch = try ScriptRuntime.evaluate("java.startBrowserAwait('/login','验证',false).body()", baseURL: base.absoluteString,
            network: refetchNetwork, cookies: storage, interaction: refetchHost)
        try check(noRefetch as? String == "<p>已确认</p>" && fetched.count == 1, "explicit false returns browser HTML without a network retry")
        let failingNetwork = ScriptNetwork(base: base, headers: [:]) { _, _ in throw URLError(.cannotConnectToHost) }
        do { _ = try ScriptRuntime.evaluate("java.startBrowserAwait('/login','验证',true)", baseURL: base.absoluteString,
            network: failingNetwork, cookies: storage, interaction: refetchHost); throw NSError(domain: "refetch failure hidden by browser success", code: 1) }
        catch let error as URLError { try check(error.code == .cannotConnectToHost, "network failure retains its category after successful verification") }
        print("PASS default and explicit browser refetch, confirmed cookies, original URL and retry failure")
        let cross = ScriptInteraction(host: ReaderInteraction(present: { request, completion in
            do {
                try check(request.request.value(forHTTPHeaderField: "Authorization") == nil, "source header not sent to a different browser origin")
                completion(.success(ReaderBrowserResult(page: ReaderPage(html: "ok", url: request.request.url!), cookies: [])))
            } catch { completion(.failure(error)) }
        }, dismiss: { _ in }, notify: { _ in }), base: base)
        cross.headers = interaction.headers
        _ = try cross.browse("https://other.invalid/login", title: "验证", base: base.absoluteString, storage: storage)
        for input in ["file:///private/data", "javascript:alert(1)"] {
            do { _ = try interaction.browse(input, title: "验证", base: base.absoluteString, storage: storage); throw NSError(domain: "unsafe browser URL accepted", code: 1) }
            catch ReaderError.invalidURL { }
        }
        for _ in 0..<2 { _ = try interaction.browse("/login", title: "验证", base: base.absoluteString, storage: storage) }
        do { _ = try interaction.browse("/login", title: "验证", base: base.absoluteString, storage: storage); throw NSError(domain: "browser count limit ignored", code: 1) }
        catch ReaderInteractionError.timedOut { }
        print("PASS browser response, toast, cookie synchronization, source isolation and URL/count boundaries")

        var late: ReaderInteraction.Completion?
        var expired: ReaderBrowserRequest?
        var dismissals = 0
        let timed = ScriptInteraction(host: ReaderInteraction(present: { request, completion in expired = request; late = completion }, dismiss: { _ in dismissals += 1 }, notify: { _ in }), timeout: 0.05)
        do { _ = try ScriptRuntime.evaluate("java.startBrowserAwait('/login','验证')", baseURL: base.absoluteString, cookies: storage, interaction: timed); throw NSError(domain: "browser timeout ignored", code: 1) }
        catch ReaderInteractionError.timedOut { }
        late?(.success(ReaderBrowserResult(page: ReaderPage(html: "late", url: base), cookies: [browserCookie("late", "forbidden")])))
        try check(expired?.isActive == false && dismissals == 1 && storage.cookies?.contains(where: { $0.name == "late" }) == false, "late browser completion cannot change cookies")
        let cancelled = ScriptInteraction(host: ReaderInteraction(present: { _, completion in completion(.failure(ReaderInteractionError.cancelled)) }, dismiss: { _ in }, notify: { _ in }))
        do { _ = try ScriptRuntime.evaluate("java.startBrowserAwait('/login','验证')", baseURL: base.absoluteString, cookies: storage, interaction: cancelled); throw NSError(domain: "browser cancellation ignored", code: 1) }
        catch ReaderInteractionError.cancelled { }
        let caught = try ScriptRuntime.evaluate("try{java.startBrowserAwait('/login','验证');'bad';}catch(e){'cancelled';}", baseURL: base.absoluteString, cookies: storage, interaction: cancelled)
        try check(caught as? String == "cancelled", "source script can handle cancelled verification without saving empty page")
        do {
            _ = try ScriptRuntime.evaluate("try{java.startBrowserAwait('/login','验证');}catch(e){}throw new Error('different failure');", baseURL: base.absoluteString, cookies: storage, interaction: cancelled)
            throw NSError(domain: "unrelated exception hidden", code: 1)
        } catch ScriptRuntime.ScriptError.failed(let message) { try check(message.contains("different failure"), "handled cancellation does not mask later script errors") }
        let large = ScriptInteraction(host: ReaderInteraction(present: { _, completion in
            completion(.success(ReaderBrowserResult(page: ReaderPage(html: String(repeating: "x", count: 8 * 1024 * 1024 + 1), url: base), cookies: [browserCookie("late", "forbidden")])))
        }, dismiss: { _ in }, notify: { _ in }))
        do { _ = try large.browse("/login", title: "验证", base: base.absoluteString, storage: storage); throw NSError(domain: "oversized browser page accepted", code: 1) }
        catch ReaderInteractionError.invalid { }
        try check(storage.cookies?.contains(where: { $0.name == "late" }) == false, "invalid result does not partially sync cookies")
        let slow = ScriptInteraction(host: ReaderInteraction(present: { request, completion in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) { completion(.success(ReaderBrowserResult(page: ReaderPage(html: "human-wait", url: request.request.url!), cookies: []))) }
        }, dismiss: { _ in }, notify: { _ in }))
        try check(ScriptRuntime.evaluate("java.startBrowserAwait('/login','验证',false).body()+'-resumed'", baseURL: base.absoluteString, cookies: storage, interaction: slow) as? String == "human-wait-resumed", "human wait does not consume JS CPU budget")
        var time: TimeInterval = 0
        let network = ScriptNetwork(base: base, headers: [:], clock: { time }) { request, _ in ReaderPage(html: "ok", url: request.url!) }
        _ = try network.request("/before", method: "GET", body: "", headersJSON: "{}")
        time = 90; network.excludeBrowserWait(90)
        _ = try network.request("/after", method: "GET", body: "", headersJSON: "{}")
        time += 31
        do { _ = try network.request("/expired", method: "GET", body: "", headersJSON: "{}"); throw NSError(domain: "network deadline bypassed", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS browser timeout, late callback, cancellation, page bounds and JS CPU budget")
    }
}

private func browserCookie(_ name: String, _ value: String) -> HTTPCookie {
    HTTPCookie(properties: [.name: name, .value: value, .domain: "fixture.invalid", .path: "/", .secure: "TRUE"])!
}

private func browserOpened(_ signal: DispatchSemaphore) -> Bool { signal.wait(timeout: .now() + 5) == .success }
