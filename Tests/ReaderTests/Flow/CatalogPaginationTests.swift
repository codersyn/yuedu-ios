import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func catalogPagination() async throws {
        func json(_ value: [String: Any]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: [
            "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "目录分页夹具", "searchUrl": "/search",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.items", "chapterName": "$.name", "chapterUrl": "$.url", "nextTocUrl": "$.next"],
            "ruleContent": ["content": "$.body"]
        ])).sources[0]
        for listed in [false, true] {
            for pages in [45, 256, 257] {
                var fetched: [Int] = []
                let reader = BookReader(source: source, fetch: { request in
                    let url = request.url!, value: [String: Any]
                    switch url.path {
                    case "/search": value = ["books": [["name": "分页书", "author": "作者", "url": "/book"]]]
                    case "/book": value = ["name": "分页书", "author": "作者", "toc": "/toc/0"]
                    case let path where path.hasPrefix("/toc/"):
                        let index = Int(url.lastPathComponent)!
                        fetched.append(index)
                        let next = listed ? (index == 0 ? (1..<pages).map { "/toc/\($0)" } : ["/must-not-follow"])
                            : (index + 1 < pages ? ["/toc/\(index + 1)"] : [])
                        value = ["items": [["name": "第\(index + 1)章", "url": "/read/\(index)"]], "next": next]
                    case let path where path.hasPrefix("/read/"):
                        value = ["body": String(repeating: "自产正文" + path, count: 80)]
                    default: throw NSError(domain: "Unexpected catalog continuation", code: 1)
                    }
                    return ReaderPage(html: try json(value), url: url)
                })
                let book = try await reader.search("分页书")[0]
                if pages <= 256 {
                    let details = try await reader.details(book)
                    try check(details.name == "分页书" && details.author == "作者", "Long catalogs retain book identity")
                    let chapters = details.chapters
                    try check(chapters.count == pages && fetched == Array(0..<pages), "Listed/chained catalogs finish in original order")
                    let first = try await reader.content(chapters[0]), second = try await reader.content(chapters[1])
                    try check(first != second && first.count >= 200 && second.count >= 200, "Long catalogs retain distinct readable chapters")
                } else {
                    do { _ = try await reader.chapters(book); throw NSError(domain: "Catalog page bound accepted", code: 1) }
                    catch let error as ReaderError {
                        guard case .unsupported(let message) = error, message.contains("256") else { throw error }
                        try check(ReaderFailure.classify(error) == .engine && fetched.count == (listed ? 1 : 256), "Page bound rejects without returning a partial catalog")
                    }
                }
            }
        }
        let block = String(repeating: "x", count: 8 * 1024 * 1024 - 1024)
        var pages = 0
        let limited = BookReader(source: source, fetch: { request in
            let url = request.url!, text: String
            if url.path == "/book" { text = try json(["name": "分页书", "author": "作者", "toc": "/toc/0"]) }
            else {
                pages += 1
                text = try json(["items": [["name": "第\(pages)章", "url": "/read/\(pages)"]], "next": ["/toc/\(pages)"], "padding": block])
            }
            return ReaderPage(html: text, url: url)
        })
        do {
            _ = try await limited.chapters(ReaderBook(title: "分页书", author: "作者", url: URL(string: "https://fixture.invalid/book")!))
            throw NSError(domain: "Catalog byte bound accepted", code: 1)
        } catch let error as ReaderError {
            guard case .unsupported(let message) = error, message.contains("64 MiB") else { throw error }
            try check(pages == 9 && ReaderFailure.classify(error) == .engine, "Aggregate catalog bytes remain bounded")
        }
        for cancelled in [false, true] {
            var fetched = 0
            let reader = BookReader(source: source, fetch: { request in
                let url = request.url!, value: [String: Any]
                if url.path == "/book" { value = ["name": "分页书", "author": "作者", "toc": "/toc/0"] }
                else {
                    fetched += 1
                    if cancelled && fetched == 2 { throw CancellationError() }
                    value = ["items": [["name": "第\(fetched)章", "url": "/read/\(fetched)"]], "next": [url.path == "/toc/0" ? "/toc/1" : "/toc/0"]]
                }
                return ReaderPage(html: try json(value), url: url)
            })
            do {
                _ = try await reader.chapters(ReaderBook(title: "分页书", author: "作者", url: URL(string: "https://fixture.invalid/book")!))
                throw NSError(domain: "Catalog cycle/cancellation returned a partial list", code: 1)
            } catch is CancellationError { try check(cancelled && fetched == 2, "Catalog cancellation propagates") }
            catch ReaderError.paginationLimit { try check(!cancelled && fetched == 2, "Catalog loops stop before repeated requests") }
        }
        print("PASS 45/256-page listed/chained catalogs, identity/two chapters, 257-page/64 MiB bounds, loops and cancellation")
    }
}
