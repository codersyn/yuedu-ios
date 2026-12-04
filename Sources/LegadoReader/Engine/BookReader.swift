import Foundation
import LegadoImport

public struct ReaderBook: Identifiable {
    public let title: String
    public let author: String
    public let url: URL
    public var coverURL: URL? = nil
    public var intro: String = ""
    public var kind: String = ""
    public var lastChapter: String = ""
    public var wordCount: String = ""
    public var sourceName: String = ""
    public var id: String { requestLink?.id ?? url.absoluteString }
    public var canonicalURL: String { requestLink?.template ?? url.absoluteString }
    public var canonicalBaseURL: String { requestLink?.base.absoluteString ?? url.absoluteString }
    var requestLink: ReaderLink? = nil
    var variables: [String: String] = [:]
    var sourceVariables: [String: String] = [:]
    var sourceID = ""
    var cookies: HTTPCookieStorage?

    public static func restored(
        title: String,
        author: String,
        bookURL: String,
        bookBaseURL: String,
        coverURL: URL? = nil,
        intro: String = "",
        kind: String = "",
        lastChapter: String = "",
        wordCount: String = "",
        sourceName: String = "",
        sourceID: String = "",
        cookies: HTTPCookieStorage? = nil
    ) -> ReaderBook? {
        guard let base = URL(string: bookBaseURL) ?? URL(string: bookURL) else { return nil }
        let link = try? ReaderLink(bookURL, base: base)
        let resolvedURL = link?.url ?? base
        return ReaderBook(
            title: title,
            author: author,
            url: resolvedURL,
            coverURL: coverURL,
            intro: intro,
            kind: kind,
            lastChapter: lastChapter,
            wordCount: wordCount,
            sourceName: sourceName,
            requestLink: link,
            variables: [:],
            sourceVariables: [:],
            sourceID: sourceID,
            cookies: cookies
        )
    }
}
public struct ReaderChapter: Identifiable {
    public var title: String
    public let url: URL
    public var id: String { isVolume ? volumeID : requestLink?.id ?? url.absoluteString }
    public var canonicalBaseURL: String { requestLink?.base.absoluteString ?? url.absoluteString }
    public var canonicalTemplate: String? { requestLink?.template }
    public var isVolume = false
    public var isVip = false
    public var isPay = false
    public var updateTime = ""
    public var index = 0
    var volumeID = ""
    var nextChapterLink: ReaderLink? = nil
    var requestLink: ReaderLink? = nil
    var variables: [String: String] = [:]
    var book: ReaderBook? = nil

    public static func restored(
        id: String,
        title: String,
        url: String,
        baseURL: String,
        template: String? = nil,
        isVolume: Bool = false,
        isVip: Bool = false,
        isPay: Bool = false,
        updateTime: String = "",
        index: Int = 0,
        book: ReaderBook? = nil,
        nextURL: String? = nil,
        nextBaseURL: String? = nil,
        nextTemplate: String? = nil
    ) -> ReaderChapter? {
        guard let chapterURL = URL(string: url) else { return nil }
        let base = URL(string: baseURL) ?? chapterURL
        let reqLink = template.flatMap { try? ReaderLink($0, base: base) }
        var nextLink: ReaderLink?
        if let nextURL, let resolvedNextURL = URL(string: nextURL) {
            let nextBase = nextBaseURL.flatMap(URL.init(string:)) ?? resolvedNextURL
            nextLink = nextTemplate.flatMap { try? ReaderLink($0, base: nextBase) }
                ?? (try? ReaderLink(nextURL, base: nextBase))
        }
        return ReaderChapter(
            title: title,
            url: chapterURL,
            isVolume: isVolume,
            isVip: isVip,
            isPay: isPay,
            updateTime: updateTime,
            index: index,
            volumeID: id,
            nextChapterLink: nextLink,
            requestLink: reqLink,
            variables: [:],
            book: book
        )
    }
}

public struct ReaderBookDetails {
    public let name: String
    public let author: String
    public let hasNameRule: Bool
    public let hasAuthorRule: Bool
    public let chapters: [ReaderChapter]
    public var coverURL: URL? = nil
    public var intro: String = ""
    public var kind: String = ""
    public var lastChapter: String = ""
    public var wordCount: String = ""
}

public struct BookReader {
    public typealias Fetch = (URLRequest) async throws -> ReaderPage
    private let source: SourceRecord
    private let fetch: Fetch?
    private let sourceVariables: RuleVariables
    private let hostFetch: ((URLRequest, TimeInterval) throws -> ReaderPage)?
    private let cookies: HTTPCookieStorage?
    private let interaction: ReaderInteraction?
    private let requestTimeout: TimeInterval?
    private let scriptLibraries: ScriptLibraryLoader
    private let rulePaths = JSONPathCache()
    private let hostBytes: ScriptNetwork.BytesFetch?
    private var automaticCookies: Bool {
        source.fields["enabledCookieJar"] == nil || source.fields["enabledCookieJar"] as? Bool == true
    }
    private func sourceBase() throws -> URL {
        if let url = try? SourceLink.resolve(source.sourceURL) { return url }
        if let fragment = source.sourceURL.firstIndex(of: "#"),
           let url = try? SourceLink.resolve(String(source.sourceURL[..<fragment])) { return url }
        if let search = source.fields["searchUrl"] as? String, !URLScripts.containsScript(search) {
            let address = ReaderRequest.optionParts(search).address.trimmingCharacters(in: .whitespacesAndNewlines)
            if let authority = address.range(of: #"(?i)^https?://[^/?#\s]+"#, options: .regularExpression),
               let url = try? SourceLink.resolve(String(address[authority])) { return url }
        }
        throw ReaderError.unsupported("书源标识不能作为请求基址，且静态搜索入口没有提供有效 HTTP／HTTPS 源站")
    }
    public init(source: SourceRecord,
                cookieStorage: HTTPCookieStorage? = URLSessionConfiguration.ephemeral.httpCookieStorage,
                stateStore: ScriptStateStore = .shared,
                hostFetch: ((URLRequest, TimeInterval) throws -> ReaderPage)? = nil,
                hostBytes: ((URLRequest, TimeInterval) throws -> Data)? = nil,
                interaction: ReaderInteraction? = nil,
                requestTimeout: TimeInterval? = nil,
                fetch: Fetch? = nil) {
        self.source = source; self.fetch = fetch; self.hostFetch = hostFetch
        self.hostBytes = hostBytes
        self.requestTimeout = requestTimeout
        sourceVariables = RuleVariables(store: stateStore, owner: "source", namespace: ScriptStateStore.namespace("source", source.sourceURL))
        cookies = cookieStorage; self.interaction = interaction
        scriptLibraries = ScriptLibraryLoader(fetch: hostFetch ?? { request, timeout in
            let page = try SourceDownload.pageSynchronously(request, timeout: timeout, maximumBytes: 256 * 1024)
            return ReaderPage(html: try ReaderRequest.decode(page.data, declared: page.encoding), url: page.url, status: page.status, headers: page.headers)
        })
    }

    public static func download(_ request: URLRequest, cookieStorage: HTTPCookieStorage? = nil, acceptHTTPError: Bool = false, timeout: TimeInterval? = nil) async throws -> ReaderPage {
        let page = try await SourceDownload.page(request, cookieStorage: cookieStorage, acceptHTTPError: acceptHTTPError, allowHTTPSDowngrade: true, timeout: timeout)
        let html = try ReaderRequest.decode(page.data, declared: page.encoding)
        return ReaderPage(html: html, url: page.url, status: page.status, headers: page.headers)
    }

    public static func downloadSynchronously(_ request: URLRequest, timeout: TimeInterval, cookieStorage: HTTPCookieStorage? = nil,
                                            followRedirects: Bool = true) throws -> ReaderPage {
        let page = try SourceDownload.pageSynchronously(request, timeout: timeout, acceptHTTPError: true,
            cookieStorage: cookieStorage, followRedirects: followRedirects, allowHTTPSDowngrade: true)
        return ReaderPage(html: try ReaderRequest.decode(page.data, declared: page.encoding), url: page.url,
            status: page.status, headers: page.headers)
    }

    private func readingContext(context supplied: RuleContext) throws -> RuleContext {
        var context = supplied
        let rate = try source.concurrentRateValue()
        guard (rate?.utf8.count ?? 0) <= 16384 else { throw ReaderError.unsupported("concurrentRate 配置超过 16 KiB") }
        var typedSource = source.fields; typedSource["concurrentRate"] = rate ?? (NSNull() as Any)
        context.bindings["source"] = typedSource
        let jar = automaticCookies ? context.cookies : nil
        let headers = try headers(context: context)
        context.interaction?.headers = headers
        let headerContext = context
        let cap = requestTimeout
        context.network = ScriptNetwork(base: try sourceBase(), headers: headers,
            rateLimit: (source.sourceURL, rate),
            headersProvider: { try self.headers(context: headerContext) },
            directFetch: hostFetch ?? { try Self.downloadSynchronously($0, timeout: min($1, cap ?? $1), cookieStorage: jar, followRedirects: false) },
            bytesFetch: hostBytes ?? { request, timeout in
                try SourceDownload.pageSynchronously(request, timeout: min(timeout, cap ?? timeout), acceptHTTPError: true,
                    cookieStorage: jar, maximumBytes: ReaderFont.maximumBytes).data
            },
            fetch: hostFetch ?? { try Self.downloadSynchronously($0, timeout: min($1, cap ?? $1), cookieStorage: jar) })
        return context
    }

    public enum Stage { case search, chapters, content }

    public var hasLoginUI: Bool { (source.fields["loginUi"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
    public func loginRows() throws -> [SourceLoginRow] { try SourceLoginRow.decode(source.fields["loginUi"]) }
    public func loginValues() throws -> [String: String] {
        guard let text = try sourceVariables.store.loginInfo(source.sourceURL) else { return [:] }
        let names = try SourceLoginRow.inputNames(loginRows())
        do {
            guard let values = try SourceStringMap.values(text, keys: names) else { return [:] }
            var data: [String: String] = [:]
            for (name, value) in zip(names, values) { if let value { data[name] = value } }
            return data
        } catch SourceStringMap.ParseError.invalid {
            return [:]
        } catch SourceStringMap.ParseError.unsupportedUTF16 {
            throw ReaderError.unsupported("登录输入值包含 Swift 尚不能表达的未配对 UTF-16")
        } catch SourceStringMap.ParseError.tooLarge {
            throw ReaderError.unsupported("登录信息解析超过原生资源边界")
        }
    }
    public func login(values: [String: String], action: String? = nil) async throws {
        let data = try SourceLoginRow.values(values, rows: loginRows())
        let ctx = context()
        try await perform(context: ctx) {
            let ready = try readingContext(context: ctx)
            if let action {
                guard action.utf8.count <= 65536 else { throw ReaderError.configuration("登录按钮脚本过长") }
                let login = source.fields["loginUrl"] as? String ?? ""
                let code = try HTMLRules.script(login)?.code ?? login
                var bindings = ready.bindings; bindings["__loginForm"] = true
                _ = try ScriptRuntime.evaluate(code + "\n" + action, result: data, baseURL: source.sourceURL,
                    bindings: bindings, library: ready.library, libraryLoader: ready.libraryLoader, variables: ready.variables,
                    network: ready.network, cookies: ready.cookies, interaction: ready.interaction)
            } else {
                let saved = data.isEmpty ? nil : String(decoding: try JSONSerialization.data(withJSONObject: data), as: UTF8.self)
                try sourceVariables.store.putLoginInfo(source.sourceURL, saved)
                if !data.isEmpty { try await login() }
            }
        }
    }

    public var usesLoginScript: Bool {
        guard let text = source.fields["loginUrl"] as? String else { return false }
        return (try? HTMLRules.script(text)) != nil || text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("function ")
    }
    public func login() async throws {
        let ctx = context()
        try await perform(context: ctx) {
            let ready = try readingContext(context: ctx)
            _ = try ScriptRuntime.evaluate("source.login()", baseURL: source.sourceURL, bindings: ready.bindings,
                library: ready.library, libraryLoader: ready.libraryLoader, variables: ready.variables,
                network: ready.network, cookies: ready.cookies, interaction: ready.interaction)
        }
    }

    public func verifyWebsite(_ url: String, title: String = "网页登录／验证") async throws {
        let ctx = context()
        try await perform(context: ctx) {
            let ready = try readingContext(context: ctx)
            _ = try ready.interaction!.browse(url, title: title, base: source.sourceURL, storage: ready.cookies)
        }
    }

    public func validateSource(stage: Stage = .search) throws {
        if let type = source.fields["bookSourceType"] as? Int, type != 0 { throw ReaderError.unsupported("非文字书源") }
        let groups: [(String, [String])]
        switch stage {
        case .search: groups = [("ruleSearch", ["bookList", "name", "bookUrl", "author"])]
        case .chapters: groups = [("ruleBookInfo", ["init", "name", "author", "tocUrl"]), ("ruleToc", ["chapterList", "chapterName", "chapterUrl", "nextTocUrl", "isVolume", "isVip", "isPay", "updateTime"])]
        case .content: groups = [("ruleContent", ["content", "title", "nextContentUrl"])]
        }
        for (group, keys) in groups {
            for key in keys {
                do {
                    let value = try rule(group, key)
                    let extraction = key == "chapterList" || (group == "ruleSearch" && key == "bookList") ? ReaderFlow.listRule(value).rule : value
                    try ReaderRules.validate(extraction)
                }
                catch { throw ReaderError.rule(group + "." + key, error) }
            }
        }
    }

    private func context(book: ReaderBook? = nil, chapter: ReaderChapter? = nil) -> RuleContext {
        var context = RuleContext()
        context.jsonPaths = rulePaths
        context.interaction = ScriptInteraction(host: interaction, base: try? sourceBase())
        let book = book ?? chapter?.book
        context.cookies = book?.sourceID == source.sourceURL ? book?.cookies : cookies
        context.variables = sourceVariables
        if let book, book.sourceID.isEmpty || book.sourceID == source.sourceURL {
            let inherited = RuleVariables(book.sourceVariables, parent: sourceVariables, owner: "source",
                                          namespace: ScriptStateStore.namespace("source", source.sourceURL))
            context.variables = RuleVariables(book.variables, parent: inherited, owner: "book",
                                              namespace: ScriptStateStore.namespace("book", source.sourceURL, book.id))
        }
        if let chapter, book == nil || book?.sourceID == "" || book?.sourceID == source.sourceURL {
            context.variables = RuleVariables(chapter.variables, parent: context.variables, owner: "chapter",
                                              namespace: ScriptStateStore.namespace("chapter", source.sourceURL, book?.id ?? "", chapter.id))
        }
        context.bindings["source"] = source.fields
        if let book { context.bindings["book"] = ["name": book.title, "author": book.author, "bookUrl": book.requestLink?.template ?? book.url.absoluteString] }
        if let chapter {
            context.bindings["chapter"] = ReaderFlow.chapterValue(chapter)
            context.bindings["title"] = chapter.title
            context.bindings["nextChapterUrl"] = chapter.nextChapterLink?.template ?? ""
            var current = context.bindings["book"] as? [String: Any] ?? [:]
            current["durChapterTitle"] = chapter.title
            context.bindings["book"] = current
        }
        context.library = source.fields["jsLib"] as? String ?? ""
        context.libraryLoader = scriptLibraries
        return context
    }

    private func headers(context suppliedContext: RuleContext? = nil) throws -> [String: String] {
        let ctx = suppliedContext ?? context()
        return try ScriptHeaders.map(source: source.fields, bindings: ctx.bindings, variables: ctx.variables,
            library: ctx.library, loader: ctx.libraryLoader, cookies: ctx.cookies, interaction: ctx.interaction, login: true)
    }

    private func request(_ link: ReaderLink, context: RuleContext, field: String) throws -> ReaderRequestPlan {
        do {
            return try ReaderRequest.plan(template: link.template, base: link.base,
                headers: headers(context: context), context: context, field: field)
        } catch { throw ReaderError.rule(field, error) }
    }

    private func link(_ group: String, _ key: String, in node: RuleNode, context: RuleContext, base: URL) throws -> ReaderLink? {
        do {
            let value = try ReaderRules.string(rule(group, key), in: node, context: context, isURL: true)
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return try ReaderLink(value, base: base)
        }
        catch { throw ReaderError.rule(group + "." + key, error) }
    }

    private func links(_ group: String, _ key: String, in node: RuleNode, context: RuleContext, base: URL) throws -> [ReaderLink] {
        do {
            var seen = Set<String>()
            return try ReaderRules.strings(rule(group, key), in: node, context: context).compactMap { text in
                let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty || text.hasPrefix("javascript") { return nil }
                let link = try ReaderLink(text, base: base)
                return seen.insert(link.id).inserted ? link : nil
            }
        } catch { throw ReaderError.rule(group + "." + key, error) }
    }

    private func fetchNative(_ request: URLRequest, context: RuleContext) async throws -> ReaderPage {
        try Task.checkCancellation()
        if let fetch { return try await fetch(request) }
        return try await Self.download(request, cookieStorage: automaticCookies ? context.cookies : nil,
            acceptHTTPError: (source.fields["loginCheckJs"] as? String)?.isEmpty == false, timeout: requestTimeout)
    }
    private func fetchPage(_ plan: ReaderRequestPlan, context: RuleContext, webScript: String = "", sourceRegex: String = "") async throws -> ReaderPage {
        let page: ReaderPage
        do {
            let ticket = try await SourceRateLimiter.shared.acquire(key: source.sourceURL,
                rate: source.concurrentRateValue(),
                checkCancellation: { try context.interaction?.checkCancellation() })
            defer { ticket?.finish() }
            if plan.web != nil {
                do { page = try await fetchWebPage(plan, context: context, webScript: webScript, sourceRegex: sourceRegex) }
                catch { throw ReaderError.rule(plan.field, error) }
            } else { page = try await fetchNative(plan.request, context: context) }
        }
        guard let check = source.fields["loginCheckJs"] as? String, !check.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return page }
        do {
            var bindings = context.bindings; bindings["__checkResponse"] = true
            let initialHeaders = try headers(context: context)
            let code = try HTMLRules.script(check)?.code ?? check
            let result = try ScriptRuntime.evaluate(code, result: ScriptResponse.value(page), baseURL: page.url.absoluteString,
                bindings: bindings, library: context.library, libraryLoader: context.libraryLoader, variables: context.variables,
                network: context.network, cookies: context.cookies, interaction: context.interaction, reload: { js, regex in
                    var page: ReaderPage
                    var currentRequest = plan.request
                    let refreshedHeaders = try headers(context: context)
                    for key in initialHeaders.keys where !plan.headerOverrides.contains(key.lowercased()) && !refreshedHeaders.keys.contains(where:{ $0.lowercased() == key.lowercased() }) {
                        currentRequest.setValue(nil, forHTTPHeaderField:key)
                    }
                    for (key, value) in refreshedHeaders {
                        if !plan.headerOverrides.contains(key.lowercased()) {
                            currentRequest.setValue(value, forHTTPHeaderField: key)
                        }
                    }
                    try SourceHeaders.validateRequest(currentRequest, allowHTTPVirtualHost: plan.web == nil)
                    let ticket = try SourceRateLimiter.shared.acquireBlocking(key: source.sourceURL,
                        rate: source.concurrentRateValue(),
                        checkCancellation: { try context.interaction?.checkCancellation() })
                    defer { ticket?.finish() }
                    if let web = plan.web {
                        let options = try ReaderWebOptions(javascript: js ?? (web.javascript.isEmpty ? webScript : web.javascript),
                            delayMilliseconds: web.delayMilliseconds, sourceURLRegex: regex ?? sourceRegex)
                        guard let interaction = context.interaction else { throw ReaderInteractionError.unavailable }
                        var request = currentRequest; var html: String?
                        if request.httpMethod == "POST" {
                            let loaded = try (hostFetch ?? { try Self.downloadSynchronously($0, timeout: $1, cookieStorage: automaticCookies ? context.cookies : nil) })(request, 15)
                            html = loaded.html
                            if request.url?.host != loaded.url.host || request.url?.scheme != loaded.url.scheme || request.url?.port != loaded.url.port {
                                for key in (request.allHTTPHeaderFields ?? [:]).keys where key.lowercased() != "user-agent" { request.setValue(nil, forHTTPHeaderField: key) }
                            }
                            request.url = loaded.url; request.httpMethod = "GET"; request.httpBody = nil
                        }
                        page = try interaction.webView(request, html: html, options: options, storage: context.cookies)
                    } else { page = try (hostFetch ?? { try Self.downloadSynchronously($0, timeout: $1, cookieStorage: automaticCookies ? context.cookies : nil) })(currentRequest, 15) }
                    return page
                })
            let checked = try ScriptResponse.page(result)
            guard (200...299).contains(checked.status) else { throw SourceDownloadError.status(checked.status) }
            return checked
        } catch { throw ReaderError.rule("loginCheckJs", error) }
    }
    private func fetchWebPage(_ plan: ReaderRequestPlan, context: RuleContext, webScript: String, sourceRegex: String) async throws -> ReaderPage {
        let web = plan.web!
        try Task.checkCancellation()
        let options = try ReaderWebOptions(javascript: web.javascript.isEmpty ? webScript : web.javascript,
                                           delayMilliseconds: web.delayMilliseconds, sourceURLRegex: sourceRegex)
        var request = plan.request; var html: String?
        if request.httpMethod == "POST" {
            let page = try await fetchNative(request, context: context)
            html = page.html
            if let original = request.url, original.scheme != page.url.scheme || original.host != page.url.host || original.port != page.url.port {
                for key in (request.allHTTPHeaderFields ?? [:]).keys where key.lowercased() != "user-agent" { request.setValue(nil, forHTTPHeaderField: key) }
            }
            request.url = page.url; request.httpMethod = "GET"; request.httpBody = nil
        }
        guard let interaction = context.interaction else { throw ReaderInteractionError.unavailable }
        let page = try interaction.webView(request, html: html, options: options, storage: context.cookies)
        if (source.fields["loginCheckJs"] as? String)?.isEmpty != false {
            guard (200...299).contains(page.status) else { throw SourceDownloadError.status(page.status) }
        }
        return page
    }

    private func rule(_ group: String, _ key: String) throws -> String {
        try SourceRuleFields.string(source, group, key)
    }
    private func required(_ group: String, _ key: String) throws -> String {
        let value = try rule(group, key)
        guard !value.isEmpty else { throw ReaderError.missing(group + "." + key) }
        return value
    }
    private func field(_ group: String, _ key: String, in node: RuleNode, context: RuleContext, required mandatory: Bool = false) throws -> String {
        do {
            let value = try (mandatory ? required(group, key) : rule(group, key))
            return try ReaderRules.string(value, in: node, context: context)
        } catch { throw ReaderError.rule(group + "." + key, error) }
    }
    private func optionalText(_ group: String, _ key: String, in node: RuleNode, context: RuleContext) -> String {
        guard let raw = try? rule(group, key), !raw.isEmpty else { return "" }
        return ((try? ReaderRules.string(raw, in: node, context: context)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private func optionalURL(_ group: String, _ key: String, in node: RuleNode, context: RuleContext, base: URL) -> URL? {
        guard let raw = try? rule(group, key), !raw.isEmpty,
              let value = try? ReaderRules.string(raw, in: node, context: context, isURL: true) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try? Self.resolve(trimmed, base: base)
    }

    public static func resolve(_ value: String, base: URL) throws -> URL {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !value.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) else {
            throw ReaderError.invalidURL
        }
        if let url = URL(string: value, relativeTo: base)?.absoluteURL,
           let resolved = try? SourceLink.resolve(url.absoluteString) {
            return resolved
        }
        if let sanitized = SourceLink.sanitizeURLString(value),
           let url = URL(string: sanitized, relativeTo: base)?.absoluteURL,
           let resolved = try? SourceLink.resolve(url.absoluteString) {
            return resolved
        }
        throw ReaderError.invalidURL
    }

    public func search(_ keyword: String, page: Int = 1) async throws -> [ReaderBook] {
        try validateSource()
        let ctx = context()
        return try await perform(context: ctx) { try await search(keyword, page: page, context: ctx) }
    }
    private func perform<T>(context: RuleContext, operation: () async throws -> T) async throws -> T {
        try await withTaskCancellationHandler(operation: {
            try Task.checkCancellation()
            return try await operation()
        }, onCancel: { context.interaction?.cancel() })
    }
    private func search(_ keyword: String, page: Int, context: RuleContext) async throws -> [ReaderBook] {
        guard !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, page > 0 else { throw ReaderError.empty("搜索词") }
        guard let template = source.fields["searchUrl"] as? String, !template.isEmpty else { throw ReaderError.missing("searchUrl") }
        var ctx = context
        ctx.bindings["key"] = keyword
        ctx.bindings["page"] = page
        ctx = try readingContext(context: ctx)
        let request = try ReaderRequest.plan(template: template, keyword: keyword, page: page,
            base: sourceBase(), headers: headers(context: ctx), context: ctx, field: "searchUrl")
        let response = try await fetchPage(request, context: ctx)
        let root = RuleNode.page(response.html, response.url)
        let listRule = ReaderFlow.listRule(try required("ruleSearch", "bookList"))
        let found: [RuleNode]
        do { found = try ReaderRules.nodes(listRule.rule, in: root, context: ctx) }
        catch { throw ReaderError.rule("ruleSearch.bookList", error) }
        if found.isEmpty {
            if let redirected = try tryDetailFromSearchRedirect(root: root, responseURL: response.url, requestURL: request.request.url, context: ctx) {
                return redirected
            }
            try SearchResponse.checkEmpty(root, rule: listRule.rule)
        }
        let stageNetwork = ctx.network
        var seen = Set<String>(); var books: [ReaderBook] = []
        for node in found {
            var itemContext = ctx
            itemContext.network = stageNetwork?.childForListItem()
            itemContext.variables = RuleVariables(parent: ctx.variables, owner: "book")
            itemContext.bindings["book"] = ["name": "", "author": "", "bookUrl": ""]
            let title = try ReaderBookMetadata.name(field("ruleSearch", "name", in: node, context: itemContext, required: true))
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            itemContext.bindings["book"] = ["name": title, "author": "", "bookUrl": ""]
            let author = try ReaderBookMetadata.author(field("ruleSearch", "author", in: node, context: itemContext, required: false))
            itemContext.bindings["book"] = ["name": title, "author": author, "bookUrl": ""]
            let link = try link("ruleSearch", "bookUrl", in: node, context: itemContext, base: response.url)
                ?? ReaderLink(response.url.absoluteString, base: response.url)
            try itemContext.variables.bind(ScriptStateStore.namespace("book", source.sourceURL, link.id))
            itemContext.bindings["book"] = ["name": title, "author": author, "bookUrl": link.template]
            if seen.insert(link.id).inserted {
                let cover = optionalURL("ruleSearch", "coverUrl", in: node, context: itemContext, base: response.url)
                let intro = optionalText("ruleSearch", "intro", in: node, context: itemContext)
                let kind = optionalText("ruleSearch", "kind", in: node, context: itemContext)
                let lastChapter = optionalText("ruleSearch", "lastChapter", in: node, context: itemContext)
                let wordCount = optionalText("ruleSearch", "wordCount", in: node, context: itemContext)
                books.append(ReaderBook(title: title, author: author, url: link.url,
                    coverURL: cover, intro: intro, kind: kind, lastChapter: lastChapter, wordCount: wordCount,
                    sourceName: source.name, requestLink: link,
                    variables: itemContext.variables.snapshot, sourceVariables: ctx.variables.snapshot,
                    sourceID: source.sourceURL, cookies: ctx.cookies))
            }
        }
        return listRule.reverse ? Array(books.reversed()) : books
    }

    private func tryDetailFromSearchRedirect(root: RuleNode, responseURL: URL, requestURL: URL?, context: RuleContext) throws -> [ReaderBook]? {
        guard case .page = root else { return nil }
        let pattern = (source.fields["bookUrlPattern"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var matchesPattern = false
        if !pattern.isEmpty, let regex = try? NSRegularExpression(pattern: pattern) {
            let full = responseURL.absoluteString
            matchesPattern = regex.firstMatch(in: full, range: NSRange(full.startIndex..., in: full)) != nil
        }
        let redirected = responseURL.absoluteString != requestURL?.absoluteString
        let nameRule = ((try? rule("ruleBookInfo", "name")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard matchesPattern || (redirected && !nameRule.isEmpty) else { return nil }
        guard let detailRoot = try? ReaderRules.initialized(rule("ruleBookInfo", "init"), in: root, context: context),
              let rawName = try? field("ruleBookInfo", "name", in: detailRoot, context: context),
              let title = try? ReaderBookMetadata.name(rawName),
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let author = (try? ReaderBookMetadata.author(field("ruleBookInfo", "author", in: detailRoot, context: context))) ?? ""
        let cover = optionalURL("ruleBookInfo", "coverUrl", in: detailRoot, context: context, base: responseURL)
        let intro = optionalText("ruleBookInfo", "intro", in: detailRoot, context: context)
        let kind = optionalText("ruleBookInfo", "kind", in: detailRoot, context: context)
        let lastChapter = optionalText("ruleBookInfo", "lastChapter", in: detailRoot, context: context)
        let wordCount = optionalText("ruleBookInfo", "wordCount", in: detailRoot, context: context)
        let link = try ReaderLink(responseURL.absoluteString, base: responseURL)
        return [ReaderBook(title: title, author: author, url: link.url,
            coverURL: cover, intro: intro, kind: kind, lastChapter: lastChapter, wordCount: wordCount,
            sourceName: source.name, requestLink: link,
            variables: context.variables.snapshot, sourceVariables: context.variables.snapshot,
            sourceID: source.sourceURL, cookies: context.cookies)]
    }

    public func chapters(_ book: ReaderBook, refresh: Bool = false) async throws -> [ReaderChapter] {
        try await details(book, refresh: refresh).chapters
    }
    public func details(_ book: ReaderBook, refresh: Bool = false, maxPages: Int? = nil, progress: ((String) -> Void)? = nil) async throws -> ReaderBookDetails {
        try validateSource(stage: .chapters)
        let ctx = context(book: book)
        return try await perform(context: ctx) { try await chapters(book, refresh: refresh, maxPages: maxPages, context: ctx, progress: progress) }
    }
    private func chapters(_ book: ReaderBook, refresh: Bool, maxPages: Int?, context: RuleContext, progress: ((String) -> Void)?) async throws -> ReaderBookDetails {
        var ctx = try readingContext(context: context)
        progress?("详情")
        let bookLink = try book.requestLink ?? ReaderLink(book.url.absoluteString, base: book.url)
        let detailRequest = try request(bookLink, context: ctx, field: "ruleSearch.bookUrl")
        let detail = try await fetchPage(detailRequest, context: ctx)
        let root: RuleNode
        do {
            root = try ReaderRules.initialized(rule("ruleBookInfo", "init"),
                in: .page(detail.html, detail.url), context: ctx)
        } catch { throw ReaderError.rule("ruleBookInfo.init", error) }
        let nameRule = try rule("ruleBookInfo", "name"), authorRule = try rule("ruleBookInfo", "author")
        let name = try ReaderBookMetadata.name(field("ruleBookInfo", "name", in: root, context: ctx))
        let author = try ReaderBookMetadata.author(field("ruleBookInfo", "author", in: root, context: ctx))
        let detailCover = optionalURL("ruleBookInfo", "coverUrl", in: root, context: ctx, base: detail.url) ?? book.coverURL
        let detailIntro = {
            let value = optionalText("ruleBookInfo", "intro", in: root, context: ctx)
            return value.isEmpty ? book.intro : value
        }()
        let detailKind = {
            let value = optionalText("ruleBookInfo", "kind", in: root, context: ctx)
            return value.isEmpty ? book.kind : value
        }()
        let detailLastChapter = {
            let value = optionalText("ruleBookInfo", "lastChapter", in: root, context: ctx)
            return value.isEmpty ? book.lastChapter : value
        }()
        let detailWordCount = {
            let value = optionalText("ruleBookInfo", "wordCount", in: root, context: ctx)
            return value.isEmpty ? book.wordCount : value
        }()
        let tocRule = try rule("ruleBookInfo", "tocUrl")
        var tocLink = try tocRule.isEmpty ? nil : link("ruleBookInfo", "tocUrl", in: root, context: ctx, base: detail.url)
        if refresh {
            let hook = try rule("ruleToc", "preUpdateJs")
            if !hook.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                do {
                    var value = ctx.bindings["book"] as? [String: Any] ?? [:]
                    value["tocUrl"] = tocLink?.template ?? detail.url.absoluteString
                    ctx.bindings["book"] = value
                    let code = try HTMLRules.script(hook)?.code ?? hook
                    let output = try ScriptRuntime.evaluate(code + "\n;book.tocUrl", baseURL: detail.url.absoluteString,
                        bindings: ctx.bindings, library: ctx.library, libraryLoader: ctx.libraryLoader, variables: ctx.variables,
                        network: ctx.network, cookies: ctx.cookies, interaction: ctx.interaction)
                    if let text = output as? String, !text.isEmpty { tocLink = try ReaderLink(text, base: detail.url) }
                } catch { throw ReaderError.rule("ruleToc.preUpdateJs", error) }
            }
        }
        let listRule = ReaderFlow.listRule(try required("ruleToc", "chapterList"))
        let maximumPages = 256, maximumBytes = 64 * 1024 * 1024
        let pageLimit = maxPages.map { max(1, min(maximumPages, $0)) }
        var queue: [(ReaderLink?, Bool, String)] = [(tocLink, true, "ruleBookInfo.tocUrl")]
        var visited = Set<ReaderRequestIdentity>(); var chapters: [ReaderChapter] = []
        progress?("目录")
        var cursor = 0, bytes = 0
        while cursor < queue.count, pageLimit.map({ cursor < $0 }) ?? true {
            try Task.checkCancellation()
            guard cursor < maximumPages else { throw ReaderError.unsupported("目录分页超过 256 页") }
            let (tocLink, follow, requestField) = queue[cursor]
            let pageRequest: URLRequest
            let page: ReaderPage
            if cursor == 0 && (tocLink == nil || tocLink?.template == detail.url.absoluteString) {
                pageRequest = detailRequest.request; page = detail
            } else {
                guard let tocLink else { throw ReaderError.invalidURL }
                let plan = try request(tocLink, context: ctx, field: requestField)
                pageRequest = plan.request
                guard !visited.contains(ReaderRequestIdentity(pageRequest)) else { throw ReaderError.paginationLimit }
                page = try await fetchPage(plan, context: ctx)
            }
            guard visited.insert(ReaderRequestIdentity(pageRequest)).inserted else { throw ReaderError.paginationLimit }
            let pageBytes = page.html.utf8.count
            guard pageBytes <= maximumBytes - bytes else { throw ReaderError.unsupported("目录页面汇总超过 64 MiB") }
            bytes += pageBytes
            let document = RuleNode.page(page.html, page.url)
            let nodes: [RuleNode]
            do { nodes = try ReaderRules.nodes(listRule.rule, in: document, context: ctx) }
            catch { throw ReaderError.rule("ruleToc.chapterList", error) }
            for node in nodes {
                var itemContext = ctx
                itemContext.variables = RuleVariables(parent: ctx.variables, owner: "chapter")
                itemContext.bindings["chapter"] = ["title": "", "url": "", "index": chapters.count,
                                                  "baseUrl": page.url.absoluteString, "bookUrl": book.id]
                let title = try field("ruleToc", "chapterName", in: node, context: itemContext, required: true)
                itemContext.bindings["title"] = title
                var chapterValue = itemContext.bindings["chapter"] as! [String: Any]
                chapterValue["title"] = title; itemContext.bindings["chapter"] = chapterValue
                let volume = ReaderFlow.truth(try field("ruleToc", "isVolume", in: node, context: itemContext))
                let chapterLink = try link("ruleToc", "chapterUrl", in: node, context: itemContext, base: page.url)
                if title.isEmpty {
                    _ = try field("ruleToc", "updateTime", in: node, context: itemContext)
                    continue
                }
                let chapterID = volume ? book.id + "#volume-\(chapters.count)-" + title : chapterLink?.id ?? page.url.absoluteString
                try itemContext.variables.bind(ScriptStateStore.namespace("chapter", source.sourceURL, book.id, chapterID))
                chapterValue["url"] = chapterLink?.template ?? page.url.absoluteString
                itemContext.bindings["chapter"] = chapterValue
                var currentBook = book; currentBook.variables = ctx.variables.snapshot
                chapters.append(ReaderChapter(title: title, url: chapterLink?.url ?? page.url, isVolume: volume,
                    isVip: ReaderFlow.truth(try field("ruleToc", "isVip", in: node, context: itemContext)),
                    isPay: ReaderFlow.truth(try field("ruleToc", "isPay", in: node, context: itemContext)),
                    updateTime: try field("ruleToc", "updateTime", in: node, context: itemContext),
                    volumeID: book.id + "#volume-\(chapters.count)-" + title,
                    requestLink: chapterLink, variables: itemContext.variables.snapshot, book: currentBook))
                guard chapters.count <= 50000 else { throw ReaderError.unsupported("目录汇总超过 50000 项") }
            }
            if follow, pageLimit.map({ cursor + 1 < $0 }) ?? true {
                let next = try links("ruleToc", "nextTocUrl", in: document, context: ctx, base: page.url)
                    .filter { $0.template != page.url.absoluteString }
                guard next.count <= maximumPages - queue.count else { throw ReaderError.unsupported("目录分页超过 256 页") }
                queue += next.map { (Optional($0), next.count == 1, "ruleToc.nextTocUrl") }
            }
            cursor += 1
        }
        guard !chapters.isEmpty else { throw ReaderError.empty("目录") }
        chapters = try ReaderFlow.finish(chapters, reverse: listRule.reverse, format: rule("ruleToc", "formatJs"), base: detail.url, context: ctx)
        return ReaderBookDetails(name: name, author: author, hasNameRule: !nameRule.isEmpty,
            hasAuthorRule: !authorRule.isEmpty, chapters: chapters,
            coverURL: detailCover, intro: detailIntro, kind: detailKind,
            lastChapter: detailLastChapter, wordCount: detailWordCount)
    }

    public func content(_ chapter: ReaderChapter, maxPages: Int? = nil) async throws -> String {
        if chapter.isVolume { return "" }
        try validateSource(stage: .content)
        let ctx = context(chapter: chapter)
        return try await perform(context: ctx) { try await content(chapter, maxPages: maxPages, context: ctx) }
    }
    private func content(_ chapter: ReaderChapter, maxPages: Int?, context: RuleContext) async throws -> String {
        let maximumPages = 256
        let pageLimit = maxPages.map { max(1, min(maximumPages, $0)) }
        var ctx = try readingContext(context: context)
        let first = try chapter.requestLink ?? ReaderLink(chapter.url.absoluteString, base: chapter.url)
        var queue: [(ReaderLink, Bool, String)] = [(first, true, "ruleToc.chapterUrl")]
        var visited = Set<ReaderRequestIdentity>(); var result: [String] = []
        var cursor = 0; var bytes = 0; var base = chapter.url
        while cursor < queue.count, pageLimit.map({ cursor < $0 }) ?? true {
            try Task.checkCancellation()
            guard cursor < maximumPages else { throw ReaderError.unsupported("正文分页超过 256 页") }
            let (contentLink, follow, requestField) = queue[cursor]
            let pageRequest = try request(contentLink, context: ctx, field: requestField)
            guard visited.insert(ReaderRequestIdentity(pageRequest.request)).inserted else { throw ReaderError.paginationLimit }
            let page = try await fetchPage(pageRequest, context: ctx, webScript: rule("ruleContent", "webJs"), sourceRegex: rule("ruleContent", "sourceRegex"))
            base = page.url
            let document = RuleNode.page(page.html, page.url)
            if cursor == 0 {
                let title = try field("ruleContent", "title", in: document, context: ctx)
                if !title.isEmpty {
                    ctx.bindings["title"] = title
                    var value = ctx.bindings["chapter"] as? [String: Any] ?? [:]; value["title"] = title; ctx.bindings["chapter"] = value
                    var book = ctx.bindings["book"] as? [String: Any] ?? [:]; book["durChapterTitle"] = title; ctx.bindings["book"] = book
                }
            }
            let body: String
            do { body = try ReaderRules.content(required("ruleContent", "content"), in: document, context: ctx) }
            catch { throw ReaderError.rule("ruleContent.content", error) }
            if body.isEmpty {
                try SearchResponse.checkEmptyContent(document)
                throw ReaderError.empty("正文")
            }
            bytes += body.utf8.count + (result.isEmpty ? 0 : 2)
            guard bytes <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("正文汇总超过 8 MiB") }
            result.append(body)
            if follow, pageLimit.map({ cursor + 1 < $0 }) ?? true {
                let next = try links("ruleContent", "nextContentUrl", in: document, context: ctx, base: page.url)
                    .filter { $0.id != chapter.nextChapterLink?.id }
                guard next.count <= maximumPages - queue.count else { throw ReaderError.unsupported("正文分页超过 256 页") }
                queue += next.map { ($0, next.count == 1, "ruleContent.nextContentUrl") }
            }
            cursor += 1
        }
        return try ReaderFlow.replace(result.joined(separator: "\n\n"), rule: rule("ruleContent", "replaceRegex"), base: base, context: ctx)
    }
}
