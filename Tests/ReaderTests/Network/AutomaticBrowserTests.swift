import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func automaticBrowsers() async throws {
        try await Task.detached {
            let base = URL(string: "https://automatic.invalid")!
            let options = try ReaderWebOptions(javascript: "document.body.textContent", delayMilliseconds: 50,
                                               overrideURLRegex: "https://automatic.invalid/(a|ab)")
            try check(options.matchesOverride("https://automatic.invalid/ab") && !options.matchesOverride("https://automatic.invalid/ab/extra"), "override regex uses full matching with alternative backtracking")
            let context = RuleContext()
            let originalLoose = try ReaderRequest.plan(template:"/chapter,{webView:“true”}",base:base,headers:[:],context:context,field:"ruleToc.chapterUrl")
            try check(originalLoose.web != nil,"original Gson bare key and literal curved-quote value enable automatic WebView")
            for value in ["false", "", false] as [Any] {
                let suffix = String(decoding: try JSONSerialization.data(withJSONObject: ["webView": value]), as: UTF8.self)
                try check(ReaderRequest.plan(template: "/x," + suffix, base: base, headers: [:], context: context, field: "url").web == nil, "original false/empty webView options disable rendering")
            }
            let plan = try ReaderRequest.plan(template: #"/x,{'webView':'true','webJs':'document.body.textContent','webViewDelayTime':'50'}"#,
                base: base, headers: [:], context: context, field: "url")
            try check(plan.web?.javascript == options.javascript && plan.web?.delayMilliseconds == 50, "original URL browser options and string delay")
            let noHost = ScriptInteraction(host: ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }))
            let jar = URLSessionConfiguration.ephemeral.httpCookieStorage!
            do { _ = try noHost.webView(plan.request, options: options, storage: jar); throw NSError(domain: "missing automatic backend hidden", code: 1) }
            catch ReaderInteractionError.unavailable { }
            var captured: ReaderBrowserRequest?
            let host = ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, automatic: { request, done in
                captured = request
                done(.success(ReaderBrowserResult(page: ReaderPage(html: "rendered", url: request.request.url!), cookies: [])))
            })
            let interaction = ScriptInteraction(host: host, base: base)
            let value = try ScriptRuntime.evaluate("java.webView('<p>inline</p>', '/page', 'document.body.textContent')",
                baseURL: base.absoluteString, cookies: jar, interaction: interaction)
            try check(value as? String == "rendered" && captured?.html == "<p>inline</p>" && captured?.web?.javascript == options.javascript,
                      "webView passes inline HTML, URL and JS to the automatic host")
            _ = try ScriptRuntime.evaluate("java.webViewGetOverrideUrl(null,'/page',null,'https://automatic.invalid/target')", baseURL: base.absoluteString, cookies: jar, interaction: interaction)
            try check(captured?.web?.overrideURLRegex == "https://automatic.invalid/target", "override URL mode is distinct from HTML capture")
            let lateCookie = HTTPCookie(properties: [.name:"late", .value:"bad", .domain:"automatic.invalid", .path:"/"])!
            let lateHost = ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, automatic: { request, done in
                let url = request.request.url!
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.08) {
                    done(.success(ReaderBrowserResult(page: ReaderPage(html: "late", url: url), cookies: [lateCookie])))
                }
            })
            let timeout = ScriptInteraction(host: lateHost, base: base, timeout: 0.02)
            do { _ = try timeout.webView(plan.request, options: options, storage: jar); throw NSError(domain: "automatic timeout hidden", code: 1) }
            catch ReaderInteractionError.timedOut { }
            try await Task.sleep(nanoseconds: 100_000_000)
            try check(ScriptCookies.call("getKey", url: base.absoluteString, value: "late", storage: jar).isEmpty, "late automatic callback cannot mutate cookies")
            let blockedHost = ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, automatic: { request, done in
                Thread.sleep(forTimeInterval: 0.08)
                done(.success(ReaderBrowserResult(page: ReaderPage(html: "late-sync", url: request.request.url!), cookies: [lateCookie])))
            })
            let blocked = ScriptInteraction(host: blockedHost, base: base, timeout: 0.02)
            do { _ = try blocked.webView(plan.request, options: options, storage: jar); throw NSError(domain: "synchronous host extended the fixed deadline", code: 1) }
            catch ReaderInteractionError.timedOut { }
            try check(ScriptCookies.call("getKey", url: base.absoluteString, value: "late", storage: jar).isEmpty, "synchronous late completion cannot mutate source cookies")
            let cancelled = ScriptInteraction(host: host, base: base); cancelled.cancel()
            do { _ = try cancelled.webView(plan.request, options: options, storage: jar); throw NSError(domain: "automatic cancellation ignored", code: 1) }
            catch ReaderInteractionError.cancelled { }
            var uaQueries = 0
            let uaHost = ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, automatic: { request, done in
                uaQueries += 1
                do {
                    try check(request.web?.javascript == "navigator.userAgent" && request.request.value(forHTTPHeaderField: "User-Agent") == nil && request.html != nil,
                              "device UA query renders offline with default WebKit UA")
                    done(.success(ReaderBrowserResult(page: ReaderPage(html: "FixtureWebKitAgent", url: request.request.url!), cookies: [])))
                } catch { done(.failure(error)) }
            })
            let uaVariables = RuleVariables(store: try ScriptStateStore())
            let uaInteraction = ScriptInteraction(host: uaHost, base: base)
            let ua = try ScriptRuntime.evaluate("[java.getWebViewUA(),java.getWebViewUA()]", baseURL: base.absoluteString,
                variables: uaVariables, cookies: jar, interaction: uaInteraction) as? [String]
            try check(ua == ["FixtureWebKitAgent","FixtureWebKitAgent"] && uaQueries == 1, "device UA is cached only in the current store's memory")
            print("PASS automatic URL options and script hosts, full override matching, missing backend, cancellation, timeout and late callback isolation")

            var visited: [String] = []; var nativePOST = 0
            let body1 = String(repeating: "第一章测试正文", count: 30), body2 = String(repeating: "第二章另一正文", count: 30)
            let fields: [String: Any] = ["bookSourceUrl": base.absoluteString, "bookSourceName": "自动网页全流程夹具",
                "concurrentRate": "5",
                "searchUrl": "/search,{'webView':true,'webJs':'search-script'}",
                "ruleSearch": ["bookList":"$.items[*]", "name":"$.name", "author":"$.author", "bookUrl":"$.url"],
                "ruleBookInfo": ["name":"$.name", "author":"$.author", "tocUrl":"$.toc"],
                "ruleToc": ["chapterList":"$.chapters[*]", "chapterName":"$.name", "chapterUrl":"$.url"],
                "ruleContent": ["content":"$.body", "webJs":"content-fallback"]]
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            let productionHost = ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, automatic: { request, done in
                do {
                    let url = request.request.url!; visited.append(url.path)
                    try check(SourceRateLimiter.shared.snapshot(key: base.absoluteString)?.frequency == 1, "Automatic browser holds exactly one source ticket")
                    let object: [String: Any]
                    switch url.path {
                    case "/search":
                        try check(request.web?.javascript == "search-script" && request.html == nil, "GET loads URL directly with explicit webJs")
                        object = ["items":[["name":"测试书", "author":"作者", "url":"/book,{'webView':true}"]]]
                    case "/book": object = ["name":"测试书", "author":"作者", "toc":"/toc,{'method':'POST','body':'book=b','webView':true}"]
                    case "/toc":
                        try check(request.html == "native-post-html" && request.request.httpMethod == "GET" && request.request.httpBody == nil, "POST response renders inline without submitting twice")
                        object = ["chapters":[["name":"第一章","url":"/read/1,{'webView':true}"], ["name":"第二章","url":"/read/2,{'webView':true,'webJs':'content-explicit'}"]]]
                    case "/read/1":
                        try check(request.web?.javascript == "content-fallback", "content rule webJs is fallback for enabled browser requests")
                        object = ["body":body1]
                    case "/read/2":
                        try check(request.web?.javascript == "content-explicit", "URL webJs overrides content default")
                        object = ["body":body2]
                    default: throw ReaderError.invalidURL
                    }
                    done(.success(ReaderBrowserResult(page: ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self), url: url), cookies: [])))
                } catch { done(.failure(error)) }
            })
            let fetch: BookReader.Fetch = { request in
                try check(SourceRateLimiter.shared.snapshot(key: base.absoluteString)?.frequency == 1, "Native POST and its browser render share one source ticket")
                try check(request.url?.path == "/toc" && request.httpMethod == "POST" && request.httpBody == Data("book=b".utf8), "only browser POST uses native fetch first")
                nativePOST += 1
                return ReaderPage(html: "native-post-html", url: request.url!)
            }
            let report = await SourceValidator.check(source, keyword: "测试书", interaction: productionHost, fetch: fetch)
            try check(report.outcome == .samplePassed && nativePOST == 1 && visited == ["/search","/book","/toc","/read/1","/read/2"],
                      "production validator verifies identity and two chapters through automatic GET and inline POST")
            print("PASS production automatic search/detail/POST catalog/two-content flow, webJs precedence and strong source checking")
        }.value
    }
}
