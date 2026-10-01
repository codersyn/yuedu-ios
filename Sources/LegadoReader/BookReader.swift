import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

public struct ReaderBook: Identifiable {
    public let title: String
    public let author: String
    public let url: URL
    public var id: String { url.absoluteString }
    var variables: [String: String] = [:]
    var sourceVariables: [String: String] = [:]
    var sourceID = ""
    var cookies: HTTPCookieStorage?
}
public struct ReaderChapter: Identifiable {
    public let title: String
    public let url: URL
    public var id: String { url.absoluteString }
    var variables: [String: String] = [:]
    var book: ReaderBook? = nil
}

public struct ReaderPage {
    public let html: String
    public let url: URL
    public let status: Int
    public let headers: [String: String]
    public init(html: String, url: URL, status: Int = 200, headers: [String: String] = [:]) {
        self.html = html; self.url = url; self.status = status; self.headers = headers
    }
}

public struct ReaderBookDetails {
    public let name: String
    public let author: String
    public let hasNameRule: Bool
    public let hasAuthorRule: Bool
    public let chapters: [ReaderChapter]
}

public struct BookReader {
    public typealias Fetch = (URLRequest) async throws -> ReaderPage
    private let source: SourceRecord
    private let fetch: Fetch?
    private let sourceVariables = RuleVariables()
    private let hostFetch: ((URLRequest, TimeInterval) throws -> ReaderPage)?
    private let cookies: HTTPCookieStorage?
    private let interaction: ReaderInteraction?
    private let scriptLibraries: ScriptLibraryLoader
    private let rulePaths = JSONPathCache()
    public init(source: SourceRecord,
                cookieStorage: HTTPCookieStorage? = URLSessionConfiguration.ephemeral.httpCookieStorage,
                hostFetch: ((URLRequest, TimeInterval) throws -> ReaderPage)? = nil,
                interaction: ReaderInteraction? = nil,
                fetch: Fetch? = nil) {
        self.source = source; self.fetch = fetch; self.hostFetch = hostFetch
        cookies = cookieStorage; self.interaction = interaction
        scriptLibraries = ScriptLibraryLoader(fetch: hostFetch ?? { request, timeout in
            let page = try SourceDownload.pageSynchronously(request, timeout: timeout, maximumBytes: 256 * 1024)
            return ReaderPage(html: try ReaderRequest.decode(page.data, declared: page.encoding), url: page.url, status: page.status, headers: page.headers)
        })
    }

    public static func download(_ request: URLRequest, cookieStorage: HTTPCookieStorage? = nil) async throws -> ReaderPage {
        let page = try await SourceDownload.page(request, cookieStorage: cookieStorage)
        let html = try ReaderRequest.decode(page.data, declared: page.encoding)
        return ReaderPage(html: html, url: page.url, status: page.status, headers: page.headers)
    }

    public static func downloadSynchronously(_ request: URLRequest, timeout: TimeInterval, cookieStorage: HTTPCookieStorage? = nil) throws -> ReaderPage {
        let page = try SourceDownload.pageSynchronously(request, timeout: timeout, acceptHTTPError: true, cookieStorage: cookieStorage)
        return ReaderPage(html: try ReaderRequest.decode(page.data, declared: page.encoding), url: page.url,
            status: page.status, headers: page.headers)
    }

    private func readingContext(context supplied: RuleContext) throws -> RuleContext {
        var context = supplied
        let jar = context.cookies
        let headers = try headers(context: context)
        context.interaction?.headers = headers
        context.network = ScriptNetwork(base: try SourceLink.resolve(source.sourceURL), headers: headers,
            fetch: hostFetch ?? { try Self.downloadSynchronously($0, timeout: $1, cookieStorage: jar) })
        return context
    }

    public enum Stage { case search, chapters, content }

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
        case .chapters: groups = [("ruleBookInfo", ["init", "name", "author", "tocUrl"]), ("ruleToc", ["chapterList", "chapterName", "chapterUrl", "nextTocUrl"])]
        case .content: groups = [("ruleContent", ["content", "nextContentUrl"])]
        }
        for (group, keys) in groups {
            for key in keys {
                do {
                    let value = try rule(group, key)
                    if (key == "bookList" || key == "chapterList"), value.hasPrefix(":") { throw ReaderError.unsupported("正则列表／捕获组模式") }
                    try ReaderRules.validate(value)
                }
                catch { throw ReaderError.rule(group + "." + key, error) }
            }
        }
        let hooks: [(String, [String])]
        switch stage {
        case .search: hooks = []
        case .chapters: hooks = [("ruleToc", ["preUpdateJs", "formatJs", "isVolume", "isVip", "isPay"])]
        case .content: hooks = [("ruleContent", ["webJs", "sourceRegex"])]
        }
        for (group, keys) in hooks {
            for key in keys where !(try rule(group, key)).isEmpty { throw ReaderError.rule(group + "." + key, ReaderError.unsupported("此阶段宿主／章节属性尚未实现")) }
        }
    }

    private func context(book: ReaderBook? = nil, chapter: ReaderChapter? = nil) -> RuleContext {
        var context = RuleContext()
        context.jsonPaths = rulePaths
        context.interaction = ScriptInteraction(host: interaction, base: try? SourceLink.resolve(source.sourceURL))
        let book = book ?? chapter?.book
        context.cookies = book?.sourceID == source.sourceURL ? book?.cookies : cookies
        context.variables = sourceVariables
        if let book, book.sourceID.isEmpty || book.sourceID == source.sourceURL {
            let inherited = RuleVariables(book.sourceVariables, parent: sourceVariables)
            context.variables = RuleVariables(book.variables, parent: inherited)
        }
        if let chapter, book == nil || book?.sourceID == "" || book?.sourceID == source.sourceURL {
            context.variables = RuleVariables(chapter.variables, parent: context.variables)
        }
        context.bindings["source"] = source.fields
        if let book { context.bindings["book"] = ["name": book.title, "author": book.author, "bookUrl": book.url.absoluteString] }
        if let chapter {
            context.bindings["chapter"] = ["title": chapter.title, "url": chapter.url.absoluteString]
            context.bindings["title"] = chapter.title
        }
        context.library = source.fields["jsLib"] as? String ?? ""
        context.libraryLoader = scriptLibraries
        return context
    }

    private func headers(context suppliedContext: RuleContext? = nil) throws -> [String: String] {
        if let text = source.fields["header"] as? String, let js = try HTMLRules.script(text) {
            guard js.prefix.isEmpty else { throw ReaderError.unsupported("header 混合规则") }
            let ctx = suppliedContext ?? context()
            guard let value = try ScriptRuntime.evaluate(js.code, baseURL: source.sourceURL,
                bindings: ctx.bindings, library: ctx.library, libraryLoader: ctx.libraryLoader, variables: ctx.variables, cookies: ctx.cookies, interaction: ctx.interaction) else { throw ReaderError.unsupported("header JS 未返回请求头") }
            return try SourceHeaders.decode(value)
        }
        return try SourceHeaders.decode(source.fields["header"])
    }

    private func request(_ url: URL, context: RuleContext) async throws -> ReaderPage {
        var request = URLRequest(url: url)
        for (key, value) in try headers(context: context) {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return try await fetchPage(request, context: context)
    }

    private func fetchPage(_ request: URLRequest, context: RuleContext) async throws -> ReaderPage {
        if let fetch { return try await fetch(request) }
        return try await Self.download(request, cookieStorage: context.cookies)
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

    private func list(_ group: String, _ key: String, in node: RuleNode, context: RuleContext) throws -> [RuleNode] {
        do { return try ReaderRules.nodes(required(group, key), in: node, context: context) }
        catch { throw ReaderError.rule(group + "." + key, error) }
    }

    public static func resolve(_ value: String, base: URL) throws -> URL {
        guard !value.isEmpty, !value.contains("\n"),
              let url = URL(string: value, relativeTo: base)?.absoluteURL,
              let resolved = try? SourceLink.resolve(url.absoluteString) else { throw ReaderError.invalidURL }
        return resolved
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
        let request = try ReaderRequest.search(template: template, keyword: keyword, page: page,
            base: SourceLink.resolve(source.sourceURL), headers: headers(context: ctx), context: ctx)
        let response = try await fetchPage(request, context: ctx)
        let root = try ReaderRules.document(response.html, base: response.url)
        let found = try list("ruleSearch", "bookList", in: root, context: ctx)
        if found.isEmpty { try SearchResponse.checkEmpty(root, rule: required("ruleSearch", "bookList")) }
        var seen = Set<URL>(); var books: [ReaderBook] = []
        for node in found {
            var itemContext = ctx
            itemContext.variables = RuleVariables(parent: ctx.variables)
            let title = try field("ruleSearch", "name", in: node, context: itemContext, required: true)
            let link = try Self.resolve(field("ruleSearch", "bookUrl", in: node, context: itemContext, required: true), base: response.url)
            guard !title.isEmpty else { throw ReaderError.empty("书名") }
            if seen.insert(link).inserted {
                let author = try field("ruleSearch", "author", in: node, context: itemContext, required: false)
                books.append(ReaderBook(title: title, author: author, url: link,
                    variables: itemContext.variables.snapshot, sourceVariables: ctx.variables.snapshot,
                    sourceID: source.sourceURL, cookies: ctx.cookies))
            }
        }
        return books
    }

    public func chapters(_ book: ReaderBook) async throws -> [ReaderChapter] {
        try await details(book).chapters
    }
    public func details(_ book: ReaderBook, progress: ((String) -> Void)? = nil) async throws -> ReaderBookDetails {
        try validateSource(stage: .chapters)
        let ctx = context(book: book)
        return try await perform(context: ctx) { try await chapters(book, context: ctx, progress: progress) }
    }
    private func chapters(_ book: ReaderBook, context: RuleContext, progress: ((String) -> Void)?) async throws -> ReaderBookDetails {
        let ctx = try readingContext(context: context)
        progress?("详情")
        let detail = try await request(book.url, context: ctx)
        let root: RuleNode
        do {
            root = try ReaderRules.initialized(rule("ruleBookInfo", "init"),
                in: ReaderRules.document(detail.html, base: detail.url), context: ctx)
        } catch { throw ReaderError.rule("ruleBookInfo.init", error) }
        let nameRule = try rule("ruleBookInfo", "name"), authorRule = try rule("ruleBookInfo", "author")
        let name = try field("ruleBookInfo", "name", in: root, context: ctx)
        let author = try field("ruleBookInfo", "author", in: root, context: ctx)
        let tocRule = try rule("ruleBookInfo", "tocUrl")
        var url = detail.url
        if !tocRule.isEmpty {
            let link = try field("ruleBookInfo", "tocUrl", in: root, context: ctx)
            if !link.isEmpty { url = try Self.resolve(link, base: detail.url) }
        }
        var visited = Set<URL>(); var seen = Set<URL>(); var chapters: [ReaderChapter] = []
        progress?("目录")
        for index in 0..<10 {
            guard visited.insert(url).inserted else { throw ReaderError.paginationLimit }
            let page: ReaderPage
            if index == 0 && url == detail.url { page = detail }
            else { page = try await request(url, context: ctx) }
            let document = try ReaderRules.document(page.html, base: page.url)
            for node in try list("ruleToc", "chapterList", in: document, context: ctx) {
                var itemContext = ctx
                itemContext.variables = RuleVariables(parent: ctx.variables)
                let title = try field("ruleToc", "chapterName", in: node, context: itemContext, required: true)
                let link = try Self.resolve(field("ruleToc", "chapterUrl", in: node, context: itemContext, required: true), base: page.url)
                guard !title.isEmpty else { throw ReaderError.empty("章节名") }
                if seen.insert(link).inserted {
                    var currentBook = book; currentBook.variables = ctx.variables.snapshot
                    chapters.append(ReaderChapter(title: title, url: link, variables: itemContext.variables.snapshot, book: currentBook))
                }
            }
            let next = try field("ruleToc", "nextTocUrl", in: document, context: ctx, required: false)
            if next.isEmpty {
                guard !chapters.isEmpty else { throw ReaderError.empty("目录") }
                return ReaderBookDetails(name: name, author: author, hasNameRule: !nameRule.isEmpty,
                    hasAuthorRule: !authorRule.isEmpty, chapters: chapters)
            }
            url = try Self.resolve(next, base: page.url)
        }
        throw ReaderError.paginationLimit
    }

    public func content(_ chapter: ReaderChapter) async throws -> String {
        try validateSource(stage: .content)
        let ctx = context(chapter: chapter)
        return try await perform(context: ctx) { try await content(chapter, context: ctx) }
    }
    private func content(_ chapter: ReaderChapter, context: RuleContext) async throws -> String {
        let ctx = try readingContext(context: context)
        var url = chapter.url; var visited = Set<URL>(); var result: [String] = []
        for _ in 0..<10 {
            guard visited.insert(url).inserted else { throw ReaderError.paginationLimit }
            let page = try await request(url, context: ctx)
            let document = try ReaderRules.document(page.html, base: page.url)
            var body: String
            do { body = try ReaderRules.content(required("ruleContent", "content"), in: document, context: ctx) }
            catch { throw ReaderError.rule("ruleContent.content", error) }
            let replacement = try rule("ruleContent", "replaceRegex")
            if !replacement.isEmpty {
                body = try RuleSyntax.replace(body, parts: RuleSyntax.regexParts("##" + replacement))
            }
            guard !body.isEmpty else { throw ReaderError.empty("正文") }
            result.append(body)
            let next = try field("ruleContent", "nextContentUrl", in: document, context: ctx, required: false)
            if next.isEmpty { return result.joined(separator: "\n\n") }
            url = try Self.resolve(next, base: page.url)
        }
        throw ReaderError.paginationLimit
    }
}
