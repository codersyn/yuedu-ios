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
    public typealias Fetch = (URL) async throws -> ReaderPage
    private let source: SourceRecord
    private let fetch: Fetch
    public init(source: SourceRecord, fetch: @escaping Fetch = BookReader.download) {
        self.source = source; self.fetch = fetch
    }

    public static func download(_ url: URL) async throws -> ReaderPage {
        let page = try await SourceDownload.page(url.absoluteString)
        if let encoding = page.encoding?.lowercased(), !["utf-8", "utf8", "us-ascii"].contains(encoding) {
            throw ReaderError.encoding
        }
        guard let html = String(data: page.data, encoding: .utf8) else { throw ReaderError.encoding }
        return ReaderPage(html: html, url: page.url)
    }

    public func validateSource() throws {
        for field in ["header", "jsLib", "loginUrl"] {
            if let value = source.fields[field], !(value is NSNull), String(describing: value).trimmingCharacters(in: .whitespacesAndNewlines) != "" {
                throw ReaderError.unsupported(field)
            }
        }
        if let type = source.fields["bookSourceType"] as? Int, type != 0 { throw ReaderError.unsupported("非文字书源") }
        for (group, keys) in [("ruleSearch", ["bookList", "name", "bookUrl", "author"]),
                              ("ruleBookInfo", ["tocUrl"]),
                              ("ruleToc", ["chapterList", "chapterName", "chapterUrl", "nextTocUrl"]),
                              ("ruleContent", ["content", "nextContentUrl"])] {
            for key in keys { try HTMLRules.validate(rule(group, key)) }
        }
        for (group, keys) in [("ruleBookInfo", ["init"]), ("ruleContent", ["replaceRegex", "webJs", "sourceRegex"])] {
            for key in keys where !rule(group, key).isEmpty { throw ReaderError.unsupported(group + "." + key) }
        }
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
        var url = template.replacingOccurrences(of: "{{key}}", with: keyword.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
            .replacingOccurrences(of: "{{page}}", with: String(page))
        url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.contains("{{"), !url.contains("}"), !url.contains("@js:"), !url.contains("<js>") else { throw ReaderError.unsupported("searchUrl 模板或请求配置") }
        let base = try SourceLink.resolve(source.sourceURL)
        let response = try await fetch(Self.resolve(url, base: base))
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
        try validateSource()
        let detail = try await fetch(book.url)
        let root = try HTMLRules.document(detail.html, base: detail.url)
        let tocRule = rule("ruleBookInfo", "tocUrl")
        var url = detail.url
        if !tocRule.isEmpty { url = try Self.resolve(HTMLRules.string(tocRule, in: root), base: detail.url) }
        var visited = Set<URL>(); var seen = Set<URL>(); var chapters: [ReaderChapter] = []
        for index in 0..<10 {
            guard visited.insert(url).inserted else { throw ReaderError.paginationLimit }
            let page: ReaderPage
            if index == 0 && url == detail.url { page = detail }
            else { page = try await fetch(url) }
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
        try validateSource()
        var url = chapter.url; var visited = Set<URL>(); var result: [String] = []
        for _ in 0..<10 {
            guard visited.insert(url).inserted else { throw ReaderError.paginationLimit }
            let page = try await fetch(url)
            let document = try HTMLRules.document(page.html, base: page.url)
            let body = try HTMLRules.content(required("ruleContent", "content"), in: document)
            guard !body.isEmpty else { throw ReaderError.empty("正文") }
            result.append(body)
            let next = try HTMLRules.string(rule("ruleContent", "nextContentUrl"), in: document)
            if next.isEmpty { return result.joined(separator: "\n\n") }
            url = try Self.resolve(next, base: page.url)
        }
        throw ReaderError.paginationLimit
    }
}
