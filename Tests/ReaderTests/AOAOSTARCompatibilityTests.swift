import Foundation
import SwiftSoup
import LegadoImport
@testable import LegadoReader
import YueduCore

extension ReaderTests {
    static func aoaostarCompatibility() async throws {
        let base = URL(string: "https://fixture.invalid/")!

        // 1. SourceLink & SourceHeaders
        try check(SourceLink.resolve("https://www.qidian.com/女频标签").host == "www.qidian.com", "non-ASCII path URL resolves cleanly")
        let encoded = try SourceLink.resolve("https://fixture.invalid/a b?k=中%20文").absoluteString
        try check(encoded == "https://fixture.invalid/a%20b?k=%E4%B8%AD%20%E6%96%87", "sanitizeURLString encodes spaces/UTF-8 while preserving %20")
        try check(SourceLink.sanitizeURLString("https://fixture.invalid/\n") == nil, "control chars remain rejected")

        let bomHeader = "\u{feff}\u{200b}'User-Agent':'TestAgent'"
        try check(SourceHeaders.decode(bomHeader)["User-Agent"] == "TestAgent", "BOM/ZWSP and unbraced header map decode")
        try check(SourceHeaders.decode("Mozilla/5.0 (iPhone) AppleWebKit/605.1.15")["User-Agent"] == "Mozilla/5.0 (iPhone) AppleWebKit/605.1.15", "bare Mozilla UA string decodes as User-Agent")
        try check(SourceHeaders.decode("{\"Cookie\":\"a=1\tb=2\"}")["Cookie"] == "a=1\tb=2", "HTAB allowed inside header value")

        // 2. Charset, 16KB meta scan, escape keyword & ScriptNetwork stage budget
        try check(try ReaderRequest.decoded(Data("测试".utf8), charset: "uft8") == "测试", "uft8 alias")
        try check(try ReaderRequest.decoded(Data("测试".utf8), charset: "uft-8") == "测试", "uft-8 alias")
        let paddedMeta = Data((String(repeating: " ", count: 5000) + "<meta charset=\"gbk\">").utf8)
            + ("测试中文".data(using: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))) ?? Data())
        try check(try ReaderRequest.decode(paddedMeta, declared: nil).contains("测试中文"), "16KB meta charset scan decodes GBK body")

        let ctx = RuleContext()
        let escPlan = try ReaderRequest.plan(template: "/s?q={{key}},{'charset':'escape'}", keyword: "测试a", page: 1, base: base, headers: [:], context: ctx, field: "searchUrl")
        try check(escPlan.request.url?.absoluteString.contains("6D4B") == true, "charset escape encodes keyword with %uXXXX")

        // 3. RuleTemplate {baseUrl}, JS regex literal skipping, ##{{...}} template-in-regex
        let tpl = try ReaderRules.document(#"{"k":"v"}"#, base: base)
        var tplCtx = RuleContext()
        tplCtx.bindings["key"] = "书"
        try check(try ReaderRules.string("{baseUrl}s?q={{key}}", in: tpl, context: tplCtx) == "https://fixture.invalid/s?q=书", "{baseUrl} template expands")

        let htmlWithToken = try HTMLRules.document(#"<input name="_token" value="tok_42"><div class="card">广告标题正文内容</div>"#, base: base)
        let regexTemplate = #"{{String(src).match(/_token" value="(.*?)"/)[1]}}"#
        try ReaderRules.validate(regexTemplate)
        try check(try HTMLRules.string(regexTemplate, in: htmlWithToken, context: ctx) == "tok_42", "JS regex literal containing quotes inside {{...}} parses cleanly")

        var regexCtx = RuleContext()
        regexCtx.bindings["title"] = "广告标题"
        try check(try HTMLRules.string("class.card@text##{{title}}", in: htmlWithToken, context: regexCtx) == "正文内容", "##{{title}} template inside regex expands before matching")
        let tplContent = try HTMLRules.content("{{'评分：5 '}}{{@@div.card@html}}", in: htmlWithToken, context: ctx)
        try check(tplContent.contains("评分：5") && tplContent.contains("正文内容"), "HTMLRules.content renders template rules without choking on JS braces/quotes")

        // 4. DefaultIndices trailing dot, dotted class selectors & CSS pseudo-selector pipeline
        let dom = try HTMLRules.document("""
        <section>
          <h2>分卷一</h2>
          <div><div><div><div><span class="chapter">第一章</span></div></div></div></div>
        </section>
        <div class="block">A</div><div class="block">B</div><div class="block">C</div>
        <div class="tits"><h1>大标题</h1></div>
        <div class="des"><p>p0</p><p>目标简介</p></div>
        <div class="top clearfix">顶部栏</div>
        <ul><li class="row"><a class="isvip" href="/1">VIP</a></li></ul>
        <div><span>搜索结果</span></div><div class="B">命中条目</div>
        """, base: base)

        let blocks = try HTMLRules.nodes("class.block.[0:-1]", in: dom, context: ctx)
        try check(blocks.count == 3, "trailing dot before bracket inclusive slice [0:-1] returns all 3 items")
        let trimmedBlocks = try HTMLRules.nodes("class.block.[0:-2]", in: dom, context: ctx)
        try check(trimmedBlocks.count == 2, "trailing dot before bracket slice [0:-2] returns first 2 items")
        try check(try HTMLRules.string("class.tits.h1@text", in: dom) == "大标题", "dotted class+tag selector")
        try check(try HTMLRules.string("class.des.p.1@text", in: dom) == "目标简介", "dotted class+tag+index selector")
        try check(try HTMLRules.string("class.top.clearfix@text", in: dom) == "顶部栏", "dotted multi-class selector")

        let pseudoRule = "<js>result</js>:contains(搜索结果) ~ .B"
        try ReaderRules.validate(pseudoRule)
        let pseudoNodes = try ReaderRules.nodes(pseudoRule, in: .html(dom), context: ctx)
        try check(pseudoNodes.count == 1 && (try ReaderRules.string("text", in: pseudoNodes[0], context: ctx) == "命中条目"), "CSS :contains pipeline is not misrouted to RegexRules")

        // 5. ScriptHost: JSON.parse(result), element select().hasClass() & parentNode(), raw().request().url(), UUID/Build, timeFormat
        let jsonDoc = try ReaderRules.document(#"{"data":{"books":[{"title":"甲书"}]}}"#, base: base)
        let jsonNodes = try ReaderRules.nodes("data.books[*]\n@js:JSON.parse(result).map(function(o){return {name:o.title};})", in: jsonDoc, context: ctx)
        try check(jsonNodes.count == 1 && (try ReaderRules.string("name", in: jsonNodes[0], context: ctx) == "甲书"), "JSON list supports JSON.parse(result)")

        let li = try HTMLRules.nodes("li.row", in: dom, context: ctx)[0]
        try check(try HTMLRules.string("@js:result.select('a').hasClass('isvip')", in: li, context: ctx) == "true", "HTML element result supports select().hasClass()")
        try check(try HTMLRules.string("@js:result.outerHtml().includes('isvip')", in: li, context: ctx) == "true", "HTML element result supports outerHtml()")
        let span = try HTMLRules.nodes("span.chapter", in: dom, context: ctx)[0]
        let chapterTitle = try HTMLRules.string("@js:var p=result.parentNode().parentNode().parentNode().parentNode().parentNode(); p.select('h2').text() + ':' + result.text()", in: span, context: ctx)
        try check(chapterTitle == "分卷一:第一章", "HTML element result supports chained parentNode() + select()")

        let hostScript = """
        [
          String(Packages.java.util.UUID.randomUUID()).length === 36,
          java.timeFormat(''),
          java.timeFormat('2024-01-01 12:00')
        ]
        """
        let hostValues = try ScriptRuntime.evaluate(hostScript) as? [Any]
        try check(hostValues?.count == 3 && (hostValues?[0] as? Bool == true)
            && (hostValues?[1] as? String == "") && (hostValues?[2] as? String == "2024-01-01 12:00"), "UUID, empty/ISO timeFormat")

        let stageNet = ScriptNetwork(base: base, headers: [:], fetch: { req, _ in
            ReaderPage(html: "ok", url: req.url!, status: 302, headers: ["Location": "https://fixture.invalid/redirected"])
        })
        var netCtx = RuleContext()
        netCtx.network = stageNet
        let rawURL = try ScriptRuntime.evaluate("String(java.connect('/go').raw().request().url()) + '|' + java.connect('/go').headers('Location')[0]", baseURL: base.absoluteString, network: stageNet) as? String
        try check(rawURL == "https://fixture.invalid/go|https://fixture.invalid/redirected", "response.raw().request().url() and response.headers(name)")

        for _ in 0..<10 {
            let child = stageNet.childForListItem()
            _ = try child.request("/item", method: "GET", body: "", headersJSON: "{}", baseURL: nil, context: netCtx)
        }
        try check(true, "per-item child budget allows 10 search items without hitting 8-request single-script cap")

        // 6. Search redirect directly to detail page
        let redirectFields: [String: Any] = [
            "bookSourceUrl": base.absoluteString,
            "bookSourceName": "跳转详情夹具",
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": ".missing", "name": "a@text", "bookUrl": "a@href"],
            "ruleBookInfo": ["name": "h1@text", "author": ".author@text", "tocUrl": ".toc@href"],
            "ruleToc": ["chapterList": ".ch a", "chapterName": "text", "chapterUrl": "href"],
            "ruleContent": ["content": "#body@text"]
        ]
        let redirectSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: redirectFields)).sources[0]
        let redirectReader = BookReader(source: redirectSource) { req in
            switch req.url!.path {
            case "/search":
                return ReaderPage(html: "<h1>直达详情书</h1><span class=author>作者A</span><a class=toc href='/toc'>目录</a>",
                                  url: URL(string: "https://fixture.invalid/book/42")!)
            default:
                throw ReaderError.invalidURL
            }
        }
        let redirectedBooks = try await redirectReader.search("直达详情书")
        try check(redirectedBooks.count == 1 && redirectedBooks[0].title == "直达详情书" && redirectedBooks[0].url.path == "/book/42",
                  "search redirecting to detail page yields book record")

        // 7. Round-2 fixes: SearchResponse multi-stage script, @js:##regex, JSON getElements, XPath trim, response.cookies(), unquoted UA header
        let emptyJsonPage = try ReaderRules.document(#"{"items":[]}"#, base: base)
        do {
            try SearchResponse.checkEmpty(emptyJsonPage, rule: "<js>result</js>\n$.[*]")
            throw NSError(domain: "SearchResponse", code: 1, userInfo: [NSLocalizedDescriptionKey: "expected unmatched"])
        } catch SearchResponseError.unmatched { }

        try check(try HTMLRules.string("div.card@text@js:result.replace('正文','内容')##广告标题", in: htmlWithToken, context: ctx) == "内容内容",
                  "@js trailing ##regex runs after JS evaluation")
        try check(try HTMLRules.string("div.card@text@js:##广告标题##已替换###", in: htmlWithToken, context: ctx) == "已替换",
                  "@js:##pattern##replacement### runs regex without empty JS failure")

        let bookListDoc = try ReaderRules.document(#"{"book":{"name":"书单甲","docs":[{"id":1},{"id":2}],"contributors":[{"name":"A"},{"name":"B"}]},"content":"密文ABC"}"#, base: base)
        try check(try ReaderRules.string("@js:java.getElements('$.book.docs').length + '|' + java.getElements('$.book.contributors').map(function(v){return v.name;}).join(',') + '|' + String(java.getElement('$.content'))", in: bookListDoc, context: ctx) == "2|A,B|密文ABC",
                  "JSON java.getElements/getElement returns array and scalar values cleanly")

        try check(XPathRules.expression("\n  //div[@class='chapter-more']/a/@href ") == "//div[@class='chapter-more']/a/@href",
                  "XPathRules trims leading/trailing newlines")

        let cookieNet = ScriptNetwork(base: base, headers: [:], fetch: { req, _ in
            ReaderPage(html: "ok", url: req.url!, status: 200, headers: ["Set-Cookie": "sid=abc123; Path=/; HttpOnly, uid=42; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/"])
        })
        let cookieVal = try ScriptRuntime.evaluate("var c=java.connect('/ck').cookies(); c.sid + ':' + c.uid", baseURL: base.absoluteString, network: cookieNet) as? String
        try check(cookieVal == "abc123:42", "response.cookies() parses Set-Cookie pairs")

        try check(SourceHeaders.decode("{User-Agent: Mozilla/5.0 (Windows NT 10.0)}")["User-Agent"] == "Mozilla/5.0 (Windows NT 10.0)",
                  "unquoted {User-Agent: Mozilla/...} decodes cleanly")

        // 8. Fast usability validation & batch store persistence
        var visitedPaths: [String] = []
        let paginatedFields: [String: Any] = [
            "bookSourceUrl": base.absoluteString,
            "bookSourceName": "分页快速检测夹具",
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": ".book", "name": "a@text", "bookUrl": "a@href"],
            "ruleBookInfo": ["name": "h1@text", "tocUrl": ".toc@href"],
            "ruleToc": ["chapterList": ".ch a", "chapterName": "text", "chapterUrl": "href", "nextTocUrl": ".next@href"],
            "ruleContent": ["content": "#body@text", "nextContentUrl": ".next@href"]
        ]
        let paginatedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: paginatedFields)).sources[0]
        let pagedReader = BookReader(source: paginatedSource, fetch: { req in
            visitedPaths.append(req.url!.path)
            switch req.url!.path {
            case "/search": return ReaderPage(html: "<div class=book><a href='/book'>书A</a></div>", url: req.url!)
            case "/book": return ReaderPage(html: "<h1>书A</h1><a class=toc href='/toc/1'>目录</a>", url: req.url!)
            case "/toc/1": return ReaderPage(html: "<div class=ch><a href='/read/1'>第一章</a></div><a class=next href='/toc/2'>下页</a>", url: req.url!)
            case "/toc/2": throw NSError(domain: "UnexpectedPage2Fetch", code: 1)
            case "/read/1": return ReaderPage(html: "<div id=body>第一页足够的自产测试正文内容。</div><a class=next href='/read/2'>下页</a>", url: req.url!)
            case "/read/2": throw NSError(domain: "UnexpectedContentPage2Fetch", code: 1)
            default: throw ReaderError.invalidURL
            }
        })
        let foundBooks = try await pagedReader.search("书A")
        let pagedDetails = try await pagedReader.details(foundBooks[0], maxPages: 1)
        let pagedText = try await pagedReader.content(pagedDetails.chapters[0], maxPages: 1)
        try check(pagedDetails.chapters.count == 1 && pagedText.contains("第一页"), "maxPages=1 returns page 1 TOC and content")
        try check(!visitedPaths.contains("/toc/2") && !visitedPaths.contains("/read/2"), "maxPages=1 skips nextTocUrl and nextContentUrl")

        var fastFailAttempts = 0
        let failReport = await SourceValidator.checkUsable(paginatedSource, keyword: "书A", timeout: 5, fetch: { _ in
            fastFailAttempts += 1
            throw URLError(.cannotConnectToHost)
        })
        try check(!failReport.isUsable && failReport.detail == "不可用" && failReport.issues.isEmpty && failReport.observations.isEmpty && fastFailAttempts == 1,
                  "checkUsable skips retries, static inspection and verbose observations")
        try check((failReport.durationMs ?? 0) >= 1 && failReport.formattedDuration != nil,
                  "checkUsable records durationMs on failure")

        let fastPassReport = await SourceValidator.checkUsable(paginatedSource, keyword: "书A", timeout: 5, fetch: { req in
            switch req.url!.path {
            case "/search": return ReaderPage(html: "<div class=book><a href='/book'>书A</a></div>", url: req.url!)
            case "/book": return ReaderPage(html: "<h1>书A</h1><a class=toc href='/toc/1'>目录</a>", url: req.url!)
            case "/toc/1": return ReaderPage(html: "<div class=ch><a href='/read/1'>第一章</a></div><a class=next href='/toc/2'>下页</a>", url: req.url!)
            case "/read/1": return ReaderPage(html: "<div id=body>快速检测通过的自产测试正文。</div><a class=next href='/read/2'>下页</a>", url: req.url!)
            default: throw ReaderError.invalidURL
            }
        })
        try check(fastPassReport.isUsable && fastPassReport.detail == "可用" && fastPassReport.issues.isEmpty && fastPassReport.observations.isEmpty,
                  "checkUsable reports binary 可用 cleanly")
        try check((fastPassReport.durationMs ?? 0) >= 1 && fastPassReport.formattedDuration != nil,
                  "checkUsable records durationMs and formattedDuration on pass")

        let shortReport = SourceCheckReport(
            sourceFingerprint: "fp", engineRevision: "rev", checkedAt: Date(),
            keyword: "k", bookName: "b", outcome: .samplePassed, stage: "s", detail: "可用",
            observations: [], issues: [], durationMs: 320
        )
        let slowReport = SourceCheckReport(
            sourceFingerprint: "fp", engineRevision: "rev", checkedAt: Date(),
            keyword: "k", bookName: "b", outcome: .samplePassed, stage: "s", detail: "可用",
            observations: [], issues: [], durationMs: 1540
        )
        let nilReport = SourceCheckReport(
            sourceFingerprint: "fp", engineRevision: "rev", checkedAt: Date(),
            keyword: "k", bookName: "b", outcome: .samplePassed, stage: "s", detail: "可用",
            observations: [], issues: []
        )
        try check(shortReport.formattedDuration == "320ms"
            && slowReport.formattedDuration == "1.5s"
            && nilReport.formattedDuration == nil,
            "formattedDuration formats milliseconds, seconds and nil properly")

        let legacyJSON = """
        {"sourceFingerprint":"fp","engineRevision":"rev","checkedAt":0,"keyword":"我的","bookName":"书","outcome":"samplePassed","stage":"搜索","detail":"可用","observations":[],"issues":[]}
        """.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(SourceCheckReport.self, from: legacyJSON)
        try check(decodedLegacy.isUsable && decodedLegacy.durationMs == nil && decodedLegacy.formattedDuration == nil,
                  "SourceCheckReport decodes legacy JSON without durationMs")

        let batchStoreDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".tmp/reader-tests/batch-check-store")
        let batchStoreFile = batchStoreDir.appendingPathComponent(UUID().uuidString + ".json")
        let batchStore = SourceCheckStore(file: batchStoreFile)
        var secondFields = paginatedFields
        secondFields["bookSourceUrl"] = "https://second.fixture.invalid/"
        let secondSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: secondFields)).sources[0]
        try batchStore.saveBatch([(paginatedSource, fastPassReport), (secondSource, SourceCheckReport(
            sourceFingerprint: SourceValidator.fingerprint(secondSource), engineRevision: SourceCompatibility.engineRevision,
            checkedAt: Date(), keyword: "我的", bookName: "", outcome: .network, stage: "搜索", detail: "不可用", observations: [], issues: []
        ))])
        let reloadedBatch = SourceCheckStore(file: batchStoreFile)
        try reloadedBatch.load()
        try check(reloadedBatch.reports.count == 2
            && reloadedBatch.reports[SourceValidator.storageKey(paginatedSource)]?.isUsable == true
            && reloadedBatch.reports[SourceValidator.storageKey(paginatedSource)]?.durationMs == fastPassReport.durationMs
            && reloadedBatch.reports[SourceValidator.storageKey(secondSource)]?.isUsable == false,
            "SourceCheckStore.saveBatch persists multiple verdicts and durationMs atomically")

        func makeSource(_ url: String, name: String) throws -> SourceRecord {
            var fields = paginatedFields
            fields["bookSourceUrl"] = url
            fields["bookSourceName"] = name
            return try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        }
        let fastVerifiedSource = try makeSource("https://fast-verified.fixture.invalid/", name: "极速源")
        let slowVerifiedSource = try makeSource("https://slow-verified.fixture.invalid/", name: "慢速源")
        let noDurationVerifiedSource = try makeSource("https://noduration.fixture.invalid/", name: "已检无耗时源")
        let uncheckedSourceFast = try makeSource("https://unchecked-fast.fixture.invalid/", name: "未检快响应源")
        let uncheckedSourceSlow = try makeSource("https://unchecked-slow.fixture.invalid/", name: "未检慢响应源")
        let failedSource = try makeSource("https://failed.fixture.invalid/", name: "不可用源")

        let searchReports: [String: SourceCheckReport] = [
            SourceValidator.storageKey(fastVerifiedSource): SourceCheckReport(
                sourceFingerprint: SourceValidator.fingerprint(fastVerifiedSource), engineRevision: SourceCompatibility.engineRevision,
                checkedAt: Date(), keyword: "书", bookName: "书", outcome: .samplePassed, stage: "s", detail: "可用",
                observations: [], issues: [], durationMs: 250
            ),
            SourceValidator.storageKey(slowVerifiedSource): SourceCheckReport(
                sourceFingerprint: SourceValidator.fingerprint(slowVerifiedSource), engineRevision: SourceCompatibility.engineRevision,
                checkedAt: Date(), keyword: "书", bookName: "书", outcome: .samplePassed, stage: "s", detail: "可用",
                observations: [], issues: [], durationMs: 1800
            ),
            SourceValidator.storageKey(noDurationVerifiedSource): SourceCheckReport(
                sourceFingerprint: SourceValidator.fingerprint(noDurationVerifiedSource), engineRevision: SourceCompatibility.engineRevision,
                checkedAt: Date(), keyword: "书", bookName: "书", outcome: .samplePassed, stage: "s", detail: "可用",
                observations: [], issues: []
            ),
            SourceValidator.storageKey(failedSource): SourceCheckReport(
                sourceFingerprint: SourceValidator.fingerprint(failedSource), engineRevision: SourceCompatibility.engineRevision,
                checkedAt: Date(), keyword: "书", bookName: "", outcome: .network, stage: "s", detail: "不可用",
                observations: [], issues: [], durationMs: 50
            )
        ]

        let prioritized = MultiSourceSearch.prioritizedSources(
            [failedSource, slowVerifiedSource, uncheckedSourceSlow, noDurationVerifiedSource, fastVerifiedSource],
            reports: searchReports
        )
        try check(prioritized.map(\.sourceURL) == [
            fastVerifiedSource.sourceURL,
            slowVerifiedSource.sourceURL,
            noDurationVerifiedSource.sourceURL,
            uncheckedSourceSlow.sourceURL,
            failedSource.sourceURL
        ], "prioritizedSources dispatches verified low-latency sources first")

        let sampleBookFast = ReaderBook(title: "测试书", author: "甲", url: URL(string: "https://fixture.invalid/b/1")!)
        let sampleBookSlow = ReaderBook(title: "测试书", author: "甲", url: URL(string: "https://fixture.invalid/b/2")!)
        let sampleBookExactSlow = ReaderBook(title: "测试书", author: "乙", url: URL(string: "https://fixture.invalid/b/3")!)
        let sampleBookPartialFast = ReaderBook(title: "测试书外传", author: "丙", url: URL(string: "https://fixture.invalid/b/4")!)
        let sortedCands = MultiSourceSearch.sortCandidates([
            SearchCandidate(source: uncheckedSourceSlow, book: sampleBookSlow, responseDurationMs: 950),
            SearchCandidate(source: slowVerifiedSource, book: sampleBookSlow, responseDurationMs: 120),
            SearchCandidate(source: uncheckedSourceFast, book: sampleBookFast, responseDurationMs: 180),
            SearchCandidate(source: fastVerifiedSource, book: sampleBookFast, responseDurationMs: 600)
        ], reports: searchReports)
        try check(sortedCands.map(\.source.sourceURL) == [
            fastVerifiedSource.sourceURL,
            slowVerifiedSource.sourceURL,
            uncheckedSourceFast.sourceURL,
            uncheckedSourceSlow.sourceURL
        ], "sortCandidates prioritizes verified low-latency then unchecked responseDurationMs")

        try check(MultiSourceSearch.displayDurationMs(for: fastVerifiedSource, reports: searchReports, fallbackDurationMs: 900) == 250
            && MultiSourceSearch.displayDurationMs(for: uncheckedSourceFast, reports: searchReports, fallbackDurationMs: 180) == 180
            && MultiSourceSearch.displayDurationMs(for: failedSource, reports: searchReports, fallbackDurationMs: 50) == 50,
            "displayDurationMs prefers verified usable durationMs and falls back cleanly")

        let aggFastPartial = AggregatedBook(
            id: "partial-fast", title: "测试书外传", author: "丙",
            candidates: [SearchCandidate(source: fastVerifiedSource, book: sampleBookPartialFast, responseDurationMs: 250)]
        )
        let aggSlowExact = AggregatedBook(
            id: "exact-slow", title: "测试书", author: "乙",
            candidates: [
                SearchCandidate(source: slowVerifiedSource, book: sampleBookExactSlow),
                SearchCandidate(source: noDurationVerifiedSource, book: sampleBookExactSlow)
            ]
        )
        let aggFastExact = AggregatedBook(
            id: "exact-fast", title: "测试书", author: "甲",
            candidates: [SearchCandidate(source: fastVerifiedSource, book: sampleBookFast)]
        )
        let sortedBooks = MultiSourceSearch.sortBooks([aggFastPartial, aggFastExact, aggSlowExact], query: "测试书", reports: searchReports)
        try check(sortedBooks.map(\.id) == ["exact-slow", "exact-fast", "partial-fast"],
                  "sortBooks ranks by keyword relevance and source consensus rather than latency")

        try check(AggregatedBook.normalizeTitle("《诡秘之主》（精校版）") == "诡秘之主"
            && AggregatedBook.normalizeTitle("凡人修仙傳") == "凡人修仙传"
            && AggregatedBook.normalizeAuthor("作者：忘语 著") == "忘语",
            "normalizeTitle and normalizeAuthor strip brackets, prefixes and convert t2s")

        let searchableFiltered = MultiSourceSearch.searchableSources(
            [fastVerifiedSource, uncheckedSourceFast, failedSource],
            reports: searchReports
        )
        try check(searchableFiltered.map(\.sourceURL) == [fastVerifiedSource.sourceURL, uncheckedSourceFast.sourceURL],
                  "searchableSources excludes verified unusable sources by default")
        let searchableAll = MultiSourceSearch.searchableSources(
            [fastVerifiedSource, uncheckedSourceFast, failedSource],
            reports: searchReports,
            includeUnusable: true
        )
        try check(searchableAll.count == 3 && searchableAll.last?.sourceURL == failedSource.sourceURL,
                  "searchableSources keeps unusable sources when includeUnusable is true")
        let fallbackOnlyFailed = MultiSourceSearch.searchableSources([failedSource], reports: searchReports)
        try check(fallbackOnlyFailed.map(\.sourceURL) == [failedSource.sourceURL],
                  "searchableSources falls back to all enabled sources if all are marked unusable")

        var mergedBooks: [AggregatedBook] = []
        let bEmptyAuthor = ReaderBook(title: "《凡人修仙傳》", author: "", url: URL(string: "https://fixture.invalid/m/1")!)
        let bWithAuthor = ReaderBook(title: "凡人修仙传（精校）", author: "作者：忘语 著", url: URL(string: "https://fixture.invalid/m/2")!, lastChapter: "第100章")
        MultiSourceSearch.mergeBatch(into: &mergedBooks, source: slowVerifiedSource, incoming: [bEmptyAuthor], elapsedMs: 1800, reports: searchReports)
        MultiSourceSearch.mergeBatch(into: &mergedBooks, source: fastVerifiedSource, incoming: [bWithAuthor], elapsedMs: 250, reports: searchReports)
        try check(mergedBooks.count == 1
            && mergedBooks[0].candidates.count == 2
            && mergedBooks[0].candidates.first?.source.sourceURL == fastVerifiedSource.sourceURL
            && AggregatedBook.normalizeAuthor(mergedBooks[0].author) == "忘语"
            && mergedBooks[0].lastChapter == "第100章",
            "mergeBatch merges normalized t2s/bracketed titles, empty-author hit and keeps fastest primary source")

        let bookByExactAuthor = AggregatedBook(
            id: "by-author", title: "其他书名", author: "作者：忘语",
            candidates: [SearchCandidate(source: fastVerifiedSource, book: ReaderBook(title: "其他书名", author: "作者：忘语", url: URL(string: "https://fixture.invalid/a/1")!))]
        )
        let bookByTitlePrefix = AggregatedBook(
            id: "by-title-prefix", title: "忘语集", author: "别人",
            candidates: [SearchCandidate(source: fastVerifiedSource, book: ReaderBook(title: "忘语集", author: "别人", url: URL(string: "https://fixture.invalid/a/2")!))]
        )
        let bookByTitleContains = AggregatedBook(
            id: "by-title-contains", title: "新忘语集", author: "别人",
            candidates: [SearchCandidate(source: fastVerifiedSource, book: ReaderBook(title: "新忘语集", author: "别人", url: URL(string: "https://fixture.invalid/a/3")!))]
        )
        let authorRanked = MultiSourceSearch.sortBooks([bookByTitleContains, bookByExactAuthor, bookByTitlePrefix], query: "忘语", reports: searchReports)
        try check(authorRanked.map(\.id) == ["by-title-prefix", "by-author", "by-title-contains"],
                  "sortBooks ranks prefix title > exact author > contains title")

        let aggregator = SearchAggregator(
            query: "凡人修仙传",
            sources: [slowVerifiedSource, fastVerifiedSource],
            reports: searchReports,
            maxVisibleResults: 10
        )
        let publish1 = await aggregator.ingest(source: slowVerifiedSource, books: [bEmptyAuthor], elapsedMs: 1800)
        let publish2 = await aggregator.ingest(source: fastVerifiedSource, books: [bWithAuthor], elapsedMs: 250)
        let snap1 = await aggregator.snapshot(force: true)
        try check(publish1 && !publish2
            && snap1?.searchedCount == 2
            && snap1?.totalMatchedBooks == 1
            && snap1?.books.count == 1
            && snap1?.books[0].candidates.first?.source.sourceURL == fastVerifiedSource.sourceURL
            && AggregatedBook.normalizeAuthor(snap1?.books[0].author ?? "") == "忘语",
            "SearchAggregator deduplicates off main thread and signals first publish once")

        let stressCap = 5
        let stressAgg = SearchAggregator(
            query: "测试书",
            sources: [fastVerifiedSource],
            reports: searchReports,
            maxVisibleResults: stressCap,
            maxBooksPerSource: 30
        )
        for sIdx in 0..<25 {
            let src = try makeSource("https://stress-\(sIdx).fixture.invalid/", name: "压测源\(sIdx)")
            let items = (0..<20).map { bIdx in
                ReaderBook(title: "测试书\(bIdx)", author: "作者\(bIdx)", url: URL(string: "https://fixture.invalid/s/\(sIdx)/\(bIdx)")!)
            }
            _ = await stressAgg.ingest(source: src, books: items, elapsedMs: 100 + sIdx)
        }
        let stressSnap = await stressAgg.snapshot(force: true)
        try check(stressSnap?.searchedCount == 25
            && stressSnap?.totalMatchedBooks == 20
            && stressSnap?.books.count == stressCap
            && stressSnap?.books.first?.title == "测试书0",
            "SearchAggregator handles 500 books across 25 sources cleanly and caps visible results")

        let matchingBookSameAuthor = ReaderBook(title: "《凡人修仙傳》", author: "作者：忘语 著", url: URL(string: "https://fixture.invalid/sw/1")!)
        let matchingBookEmptyAuthor = ReaderBook(title: "凡人修仙传（精校）", author: "", url: URL(string: "https://fixture.invalid/sw/2")!)
        let wrongAuthorBook = ReaderBook(title: "凡人修仙传", author: "别人", url: URL(string: "https://fixture.invalid/sw/3")!)
        try check(MultiSourceSearch.matchesBook(matchingBookSameAuthor, title: "凡人修仙传", author: "忘语")
            && MultiSourceSearch.matchesBook(matchingBookEmptyAuthor, title: "凡人修仙传", author: "忘语")
            && !MultiSourceSearch.matchesBook(wrongAuthorBook, title: "凡人修仙传", author: "忘语"),
            "matchesBook enforces strict author matching and rejects different authors with the same title")

        let filteredSwitch = MultiSourceSearch.filterMatchingCandidates([
            SearchCandidate(source: slowVerifiedSource, book: matchingBookSameAuthor, responseDurationMs: 1800),
            SearchCandidate(source: uncheckedSourceFast, book: wrongAuthorBook, responseDurationMs: 50),
            SearchCandidate(source: fastVerifiedSource, book: matchingBookEmptyAuthor, responseDurationMs: 250)
        ], title: "凡人修仙传", author: "忘语", reports: searchReports)
        try check(filteredSwitch.map(\.source.sourceURL) == [fastVerifiedSource.sourceURL, slowVerifiedSource.sourceURL],
                  "filterMatchingCandidates drops wrong-author entries and sorts by lowest latency")

        var sameGroupSrcFields = paginatedFields
        sameGroupSrcFields["bookSourceUrl"] = "https://same-group.fixture.invalid/"
        sameGroupSrcFields["bookSourceName"] = "同分组源"
        sameGroupSrcFields["bookSourceGroup"] = "优质"
        let sameGroupSrc = try SourcePack.decode(JSONSerialization.data(withJSONObject: sameGroupSrcFields)).sources[0]
        var otherGroupSrcFields = paginatedFields
        otherGroupSrcFields["bookSourceUrl"] = "https://other-group.fixture.invalid/"
        otherGroupSrcFields["bookSourceName"] = "其他分组源"
        otherGroupSrcFields["bookSourceGroup"] = "其他"
        let otherGroupSrc = try SourcePack.decode(JSONSerialization.data(withJSONObject: otherGroupSrcFields)).sources[0]
        let queued = MultiSourceSearch.switchSourceQueue(
            allSources: [otherGroupSrc, fastVerifiedSource, slowVerifiedSource, sameGroupSrc],
            authorSourceURLs: [slowVerifiedSource.sourceURL, fastVerifiedSource.sourceURL],
            preferredGroup: "优质",
            excludedURLs: [fastVerifiedSource.sourceURL],
            reports: searchReports
        )
        try check(queued.authorRelated.map(\.sourceURL) == [slowVerifiedSource.sourceURL]
            && queued.fallback.map(\.sourceURL) == [sameGroupSrc.sourceURL, otherGroupSrc.sourceURL],
            "switchSourceQueue separates author-related sources, excludes already-found sources, and prioritizes preferredGroup")

        // 1. Relevance filtering: drop unrelated recommendations, support Traditional/Simplified, same-title diff authors, and empty-author ID promotion.
        let srcExtra1 = try makeSource("https://extra1.fixture.invalid/", name: "综合源1")
        let srcExtra2 = try makeSource("https://extra2.fixture.invalid/", name: "综合源2")
        let srcExtra3 = try makeSource("https://extra3.fixture.invalid/", name: "综合源3")
        let filterAgg = SearchAggregator(
            query: "捞尸人",
            sources: [fastVerifiedSource, srcExtra1, srcExtra2, srcExtra3],
            reports: searchReports,
            maxVisibleResults: 50
        )
        let publishUnrelated = await filterAgg.ingest(
            source: fastVerifiedSource,
            books: [
                ReaderBook(title: "斗破苍穹", author: "天蚕土豆", url: URL(string: "https://fixture.invalid/junk/1")!),
                ReaderBook(title: "诡秘之主", author: "爱潜水的乌贼", url: URL(string: "https://fixture.invalid/junk/2")!)
            ],
            elapsedMs: 120
        )
        try check(!publishUnrelated, "unrelated recommendations never trigger first-publish notification")
        let srcExtra4 = try makeSource("https://extra4.fixture.invalid/", name: "综合源4")
        let publishRelevant = await filterAgg.ingest(
            source: srcExtra1,
            books: [
                ReaderBook(title: "斗破苍穹", author: "天蚕土豆", url: URL(string: "https://fixture.invalid/junk/3")!),
                ReaderBook(title: "捞尸人", author: "", url: URL(string: "https://fixture.invalid/book/empty-first")!)
            ],
            elapsedMs: 200
        )
        try check(publishRelevant, "first relevant hit triggers first-publish notification")
        _ = await filterAgg.ingest(
            source: srcExtra2,
            books: [
                ReaderBook(title: "撈屍人", author: "纯洁滴小龙", url: URL(string: "https://fixture.invalid/book/xiaolong-1")!)
            ],
            elapsedMs: 210
        )
        _ = await filterAgg.ingest(
            source: srcExtra3,
            books: [
                ReaderBook(title: "捞尸人", author: "纯洁滴小龙", url: URL(string: "https://fixture.invalid/book/xiaolong-2")!),
                ReaderBook(title: "捞尸人", author: "其他作者", url: URL(string: "https://fixture.invalid/book/other")!)
            ],
            elapsedMs: 220
        )
        _ = await filterAgg.ingest(
            source: srcExtra4,
            books: [
                ReaderBook(title: "捞尸人", author: "", url: URL(string: "https://fixture.invalid/book/empty-after-multi")!)
            ],
            elapsedMs: 230
        )
        let filterSnap = await filterAgg.snapshot(force: true)
        let filteredTitles = filterSnap?.books.map(\.title) ?? []
        let filteredIDs = filterSnap?.books.map(\.id) ?? []
        try check(filterSnap?.totalMatchedBooks == 3
            && Set(filteredIDs).count == 3
            && !filteredTitles.contains("斗破苍穹")
            && !filteredTitles.contains("诡秘之主")
            && AggregatedBook.normalizeAuthor(filterSnap?.books.first?.author ?? "") == "纯洁滴小龙"
            && filterSnap?.books.first?.candidates.count == 3,
            "SearchAggregator drops unrelated hits, preserves unique IDs after empty-author promotion, converts t2s, and ranks consensus target author first")

        // 2. Multi-token query ("捞尸人 纯洁滴小龙"): matches exact title+author and filters wrong authors.
        let multiTokenAgg = SearchAggregator(
            query: "捞尸人 纯洁滴小龙",
            sources: [srcExtra1, srcExtra2],
            reports: searchReports,
            maxVisibleResults: 20
        )
        _ = await multiTokenAgg.ingest(
            source: srcExtra1,
            books: [
                ReaderBook(title: "捞尸人", author: "其他作者", url: URL(string: "https://fixture.invalid/mt/wrong")!),
                ReaderBook(title: "捞尸人", author: "", url: URL(string: "https://fixture.invalid/mt/empty")!),
                ReaderBook(title: "斗破苍穹", author: "天蚕土豆", url: URL(string: "https://fixture.invalid/mt/junk")!),
                ReaderBook(title: "捞尸人", author: "纯洁滴小龙", url: URL(string: "https://fixture.invalid/mt/right")!)
            ],
            elapsedMs: 180
        )
        let multiSnap = await multiTokenAgg.snapshot(force: true)
        try check(multiSnap?.books.count == 1
            && multiSnap?.books[0].title == "捞尸人"
            && multiSnap?.books[0].author == "纯洁滴小龙",
            "Multi-token title+author query filters wrong/empty authors and returns exact match")

        // 3. Unchecked sources dispatch sorted by valid respondTime (1...60_000) while verified sources stay ahead.
        func makeSourceWithRespondTime(_ url: String, name: String, respondTime: Int?) throws -> SourceRecord {
            var fields = paginatedFields
            fields["bookSourceUrl"] = url
            fields["bookSourceName"] = name
            if let respondTime { fields["respondTime"] = respondTime }
            return try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        }
        let rtFast = try makeSourceWithRespondTime("https://rt-fast.fixture.invalid/", name: "快响未检", respondTime: 180)
        let rtSlow = try makeSourceWithRespondTime("https://rt-slow.fixture.invalid/", name: "慢响未检", respondTime: 3200)
        let rtPlaceholder = try makeSourceWithRespondTime("https://rt-180s.fixture.invalid/", name: "占位未检", respondTime: 180_000)
        let rtPriority = MultiSourceSearch.prioritizedSources([rtPlaceholder, rtSlow, slowVerifiedSource, rtFast], reports: searchReports)
        try check(rtPriority.map(\.sourceURL) == [
            slowVerifiedSource.sourceURL,
            rtFast.sourceURL,
            rtSlow.sourceURL,
            rtPlaceholder.sourceURL
        ], "prioritizedSources keeps verified sources first and orders unchecked sources by valid respondTime")

        // 4. HttpTTSEngine request generation (GET double encodeURI, POST speakSpeed formula, SSML XML + JSON header).
        let duiEngine = HttpTTSRecord(
            id: "dui-1",
            name: "思必驰",
            url: "https://dds.dui.ai/runtime/v1/synthesize?voiceId=yukaimp&text={{java.encodeURI(java.encodeURI(speakText))}}&speed=0.9"
        )
        let duiReq = try HttpTTSEngine.buildRequest(for: duiEngine, text: "你好", speakSpeed: 10)
        try check(duiReq.httpMethod == "GET"
            && (duiReq.url?.absoluteString.contains("%25E4%25BD%25A0%25E5%25A5%25BD") == true),
            "HttpTTSEngine builds double encodeURI GET URL matching AOAOSTAR思必驰")

        let baiduEngine = HttpTTSRecord(
            id: "baidu-1",
            name: "百度",
            url: #"http://tsn.baidu.com/text2audio,{"method":"POST","body":"tex={{java.encodeURI(speakText)}}&spd={{(speakSpeed + 5) / 10 + 4}}&per=5118"}"#
        )
        let baiduReq = try HttpTTSEngine.buildRequest(for: baiduEngine, text: "你好", speakSpeed: 15)
        let baiduBody = String(decoding: baiduReq.httpBody ?? Data(), as: UTF8.self)
        try check(baiduReq.httpMethod == "POST"
            && baiduBody.contains("tex=%E4%BD%A0%E5%A5%BD")
            && baiduBody.contains("spd=6"),
            "HttpTTSEngine builds POST body with speakSpeed arithmetic")

        let ssmlEngine = HttpTTSRecord(
            id: "azure-1",
            name: "云希",
            url: #"https://tts.example.invalid/api/ra,{"method":"POST","body":"<speak><prosody rate=\"{{speakSpeed + 55}}%\">{{speakText}}</prosody></speak>"}"#,
            contentType: "audio/mpeg",
            header: #"{"Content-Type":"text/plain","Format":"audio-24khz-48kbitrate-mono-mp3"}"#
        )
        let ssmlReq = try HttpTTSEngine.buildRequest(for: ssmlEngine, text: "测试", speakSpeed: 20)
        let ssmlBody = String(decoding: ssmlReq.httpBody ?? Data(), as: UTF8.self)
        try check(ssmlReq.value(forHTTPHeaderField: "Format") == "audio-24khz-48kbitrate-mono-mp3"
            && ssmlBody.contains("rate=\"75%\"")
            && ssmlBody.contains(">测试<"),
            "HttpTTSEngine forwards custom JSON headers and renders SSML POST body")

        let wavAudio = try await HttpTTSEngine.synthesize(engine: duiEngine, text: "你好") { _ in
            (Data([0x52, 0x49, 0x46, 0x46, 0x24, 0x00]), 200, "audio/wav")
        }
        try check(wavAudio.data.count == 6 && wavAudio.contentType == "audio/wav",
                  "HttpTTSEngine accepts valid audio/wav payload")

        var rejectedJSON = false
        do {
            _ = try await HttpTTSEngine.synthesize(engine: baiduEngine, text: "你好") { _ in
                (Data(#"{"err_no":502}"#.utf8), 200, "application/json")
            }
        } catch HttpTTSError.nonAudioResponse {
            rejectedJSON = true
        }
        try check(rejectedJSON, "HttpTTSEngine rejects 200 application/json responses")

        var rejectedHTML = false
        do {
            _ = try await HttpTTSEngine.synthesize(engine: duiEngine, text: "你好") { _ in
                (Data("<!doctype html><html>error</html>".utf8), 200, "")
            }
        } catch HttpTTSError.nonAudioResponse {
            rejectedHTML = true
        }
        try check(rejectedHTML, "HttpTTSEngine sniffs and rejects HTML disguised without Content-Type")

        var rejectedEmpty = false
        do {
            _ = try await HttpTTSEngine.synthesize(engine: duiEngine, text: "你好") { _ in
                (Data(), 200, "audio/mpeg")
            }
        } catch HttpTTSError.emptyAudio {
            rejectedEmpty = true
        }
        try check(rejectedEmpty, "HttpTTSEngine rejects empty audio response")

        let splitChunks = HttpTTSEngine.splitParagraphs("第一段短句。\n\n" + String(repeating: "这是一句比较长的测试文本。", count: 15), maxLength: 60)
        try check(splitChunks.count >= 4 && splitChunks.first == "第一段短句。" && splitChunks.allSatisfy { $0.count <= 60 },
                  "HttpTTSEngine.splitParagraphs splits blank lines and breaks long paragraphs on punctuation")

        print("PASS AOAOSTAR compatibility fixes & fast binary validation (maxPages=1, no-retry checkUsable, saveBatch)")
    }
}
