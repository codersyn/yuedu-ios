import Foundation
import SwiftSoup
#if canImport(LegadoImport)
import LegadoImport
#endif

public struct ReaderBook: Identifiable {
    public let title: String
    public let author: String
    public let url: URL
    public var id: String { url.absoluteString }
}
public struct ReaderChapter: Identifiable {
    public let title: String
    public let url: URL
    public var id: String { url.absoluteString }
}

public struct ReaderPage {
    public let html: String
    public let url: URL
    public init(html: String, url: URL) { self.html = html; self.url = url }
}

public struct BookReader {
    public typealias Fetch = (URLRequest) async throws -> ReaderPage
    private let source: SourceRecord
    private let fetch: Fetch
    public init(source: SourceRecord, fetch: @escaping Fetch = BookReader.download) {
        self.source = source; self.fetch = fetch
    }

    public static func download(_ request: URLRequest) async throws -> ReaderPage {
        let page = try await SourceDownload.page(request)
        let html = try ReaderRequest.decode(page.data, declared: page.encoding)
        return ReaderPage(html: html, url: page.url)
    }

    public enum Stage { case search, chapters, content }

    public func validateSource(stage: Stage = .search) throws {
        _ = try SourceHeaders.decode(source.fields["header"])
        if let type = source.fields["bookSourceType"] as? Int, type != 0 { throw ReaderError.unsupported("非文字书源") }
        let groups: [(String, [String])]
        switch stage {
        case .search: groups = [("ruleSearch", ["bookList", "name", "bookUrl", "author"])]
        case .chapters: groups = [("ruleBookInfo", ["tocUrl"]), ("ruleToc", ["chapterList", "chapterName", "chapterUrl", "nextTocUrl"])]
        case .content: groups = [("ruleContent", ["content", "nextContentUrl"])]
        }
        for (group, keys) in groups {
            for key in keys {
                do { try HTMLRules.validate(rule(group, key)) }
                catch { throw ReaderError.rule(group + "." + key, error.localizedDescription) }
            }
        }
        let hooks: [(String, [String])]
        switch stage {
        case .search: hooks = []
        case .chapters: hooks = [("ruleBookInfo", ["init"]), ("ruleToc", ["preUpdateJs"])]
        case .content: hooks = [("ruleContent", ["webJs", "sourceRegex"])]
        }
        for (group, keys) in hooks {
            for key in keys where !rule(group, key).isEmpty { throw ReaderError.unsupported(group + "." + key) }
        }
    }

    private func request(_ url: URL) async throws -> ReaderPage {
        var request = URLRequest(url: url)
        for (key, value) in try SourceHeaders.decode(source.fields["header"]) {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return try await fetch(request)
    }

    private func rule(_ group: String, _ key: String) -> String {
        (source.fields[group] as? [String: Any])?[key] as? String ?? ""
    }
    private func required(_ group: String, _ key: String) throws -> String {
        let value = rule(group, key)
        guard !value.isEmpty else { throw ReaderError.missing(group + "." + key) }
        return value
    }
    public static func resolve(_ value: String, base: URL) throws -> URL {
        guard !value.isEmpty, !value.contains("\n"),
              let url = URL(string: value, relativeTo: base)?.absoluteURL,
              let resolved = try? SourceLink.resolve(url.absoluteString) else { throw ReaderError.invalidURL }
        return resolved
    }

    public func search(_ keyword: String, page: Int = 1) async throws -> [ReaderBook] {
        try validateSource()
        guard !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, page > 0 else { throw ReaderError.empty("搜索词") }
        guard let template = source.fields["searchUrl"] as? String, !template.isEmpty else { throw ReaderError.missing("searchUrl") }
        let request = try ReaderRequest.search(template: template, keyword: keyword, page: page,
            base: SourceLink.resolve(source.sourceURL), headers: SourceHeaders.decode(source.fields["header"]))
        let response = try await fetch(request)
        let root = try HTMLRules.document(response.html, base: response.url)
        let list = try HTMLRules.nodes(required("ruleSearch", "bookList"), in: root)
        var seen = Set<URL>(); var books: [ReaderBook] = []
        for node in list {
            let title = try HTMLRules.string(required("ruleSearch", "name"), in: node)
            let link = try Self.resolve(HTMLRules.string(required("ruleSearch", "bookUrl"), in: node), base: response.url)
            guard !title.isEmpty else { throw ReaderError.empty("书名") }
            if seen.insert(link).inserted {
                books.append(ReaderBook(title: title, author: try HTMLRules.string(rule("ruleSearch", "author"), in: node), url: link))
            }
        }
        return books
    }

    public func chapters(_ book: ReaderBook) async throws -> [ReaderChapter] {
        try validateSource(stage: .chapters)
        let detail = try await request(book.url)
        let root = try HTMLRules.document(detail.html, base: detail.url)
        let tocRule = rule("ruleBookInfo", "tocUrl")
        var url = detail.url
        if !tocRule.isEmpty { url = try Self.resolve(HTMLRules.string(tocRule, in: root), base: detail.url) }
        var visited = Set<URL>(); var seen = Set<URL>(); var chapters: [ReaderChapter] = []
        for index in 0..<10 {
            guard visited.insert(url).inserted else { throw ReaderError.paginationLimit }
            let page: ReaderPage
            if index == 0 && url == detail.url { page = detail }
            else { page = try await request(url) }
            let document = try HTMLRules.document(page.html, base: page.url)
            for node in try HTMLRules.nodes(required("ruleToc", "chapterList"), in: document) {
                let title = try HTMLRules.string(required("ruleToc", "chapterName"), in: node)
                let link = try Self.resolve(HTMLRules.string(required("ruleToc", "chapterUrl"), in: node), base: page.url)
                guard !title.isEmpty else { throw ReaderError.empty("章节名") }
                if seen.insert(link).inserted { chapters.append(ReaderChapter(title: title, url: link)) }
            }
            let next = try HTMLRules.string(rule("ruleToc", "nextTocUrl"), in: document)
            if next.isEmpty {
                guard !chapters.isEmpty else { throw ReaderError.empty("目录") }
                return chapters
            }
            url = try Self.resolve(next, base: page.url)
        }
        throw ReaderError.paginationLimit
    }

    public func content(_ chapter: ReaderChapter) async throws -> String {
        try validateSource(stage: .content)
        var url = chapter.url; var visited = Set<URL>(); var result: [String] = []
        for _ in 0..<10 {
            guard visited.insert(url).inserted else { throw ReaderError.paginationLimit }
            let page = try await request(url)
            let document = try HTMLRules.document(page.html, base: page.url)
            var body = try HTMLRules.content(required("ruleContent", "content"), in: document)
            let replacement = rule("ruleContent", "replaceRegex")
            if !replacement.isEmpty {
                body = try RuleSyntax.replace(body, parts: RuleSyntax.regexParts("##" + replacement))
            }
            guard !body.isEmpty else { throw ReaderError.empty("正文") }
            result.append(body)
            let next = try HTMLRules.string(rule("ruleContent", "nextContentUrl"), in: document)
            if next.isEmpty { return result.joined(separator: "\n\n") }
            url = try Self.resolve(next, base: page.url)
        }
        throw ReaderError.paginationLimit
    }
}
