import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func contentPagination() async throws {
        let base = URL(string: "https://content-pages.invalid")!
        func json(_ value: [String: Any]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
        }
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "自产长章节分页", "searchUrl": "/search",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.items", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "$.body", "nextContentUrl": "$.next"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        func body(_ index: Int) -> String { "分节\(index)|" + String(repeating: "自产正文", count: 8) }
        for mode in ["chain", "listed", "post"] {
            for pages in [16, 256, 257] {
                func link(_ index: Int) -> String {
                    mode == "post" ? "/post,{'method':'POST','body':'part=\(index)'}" : "/parts/\(index)"
                }
                var fetched: [Int] = []
                let fetch: BookReader.Fetch = { request in
                    let url = request.url!, value: [String: Any]
                    switch url.path {
                    case "/search": value = ["books": [["name": "分页书", "author": "作者", "url": "/book"]]]
                    case "/book": value = ["name": "分页书", "author": "作者", "toc": "/toc"]
                    case "/toc": value = ["items": [["name": "第一章", "url": link(0)], ["name": "第二章", "url": "/read/two"]]]
                    case "/read/two": value = ["body": String(repeating: "第二章不同正文", count: 30)]
                    default:
                        let index: Int
                        if mode == "post" {
                            try check(url.path == "/post" && request.httpMethod == "POST", "POST content options survive every page")
                            let text = String(decoding: request.httpBody!, as: UTF8.self)
                            index = Int(text.dropFirst("part=".count))!
                        } else {
                            try check(url.path.hasPrefix("/parts/"), "Listed pages do not follow child links")
                            index = Int(url.lastPathComponent)!
                        }
                        fetched.append(index)
                        let next = mode == "listed" ? (index == 0 ? (1..<pages).map(link) + ["/read/two"] : ["/must-not-follow"])
                            : (index + 1 < pages ? [link(index + 1)] : ["/read/two"])
                        value = ["body": body(index), "next": next]
                    }
                    return ReaderPage(html: try json(value), url: url)
                }
                let store = try ScriptStateStore(fileURL: nil)
                let reader = BookReader(source: source, stateStore: store, fetch: fetch)
                let books = try await reader.search("分页书"), chapters = try await reader.chapters(books[0])
                if pages <= 256 {
                    let first = try await reader.content(chapters[0])
                    try check(first == (0..<pages).map(body).joined(separator: "\n\n") && fetched == Array(0..<pages),
                              "All content parts merge once in order: \(mode) \(pages)")
                    let second = try await reader.content(chapters[1])
                    try check(first != second && second.count >= 100, "Known next chapter stays outside the merged body")
                    if pages == 16 {
                        fetched.removeAll()
                        let report = await SourceValidator.check(source, keyword: "分页书", expectedTitle: "分页书", fetch: fetch, stateStore: store)
                        try check(report.outcome == .samplePassed && fetched == Array(0..<pages),
                                  "Long chapters retain strict identity and two-chapter verification: \(mode) \(report.detail)")
                    }
                } else {
                    do { _ = try await reader.content(chapters[0]); throw NSError(domain: "Partial over-limit chapter returned", code: 1) }
                    catch let error as ReaderError {
                        guard case .unsupported(let message) = error, message.contains("正文分页超过 256 页") else { throw error }
                        try check(ReaderFailure.classify(error) == .engine && fetched.count == (mode == "listed" ? 1 : 256),
                                  "257 pages stop at the limit without returning partial text")
                    }
                }
            }
        }
        print("PASS 16/256-page chained/listed/POST bodies, ordered complete merge, next chapter, strict identity and 257-page rejection")

        for overflow in [false, true] {
            var fetched = 0
            let chunk = 512 * 1024
            let reader = BookReader(source: source, stateStore: try ScriptStateStore(fileURL: nil), fetch: { request in
                let index = Int(request.url!.lastPathComponent)!
                fetched += 1
                let size = chunk - (overflow || index == 0 ? 0 : 2)
                let value: [String: Any] = ["body": String(repeating: "x", count: size), "next": index < 15 ? ["/bytes/\(index + 1)"] : []]
                return ReaderPage(html: try json(value), url: request.url!)
            })
            let chapter = ReaderChapter(title: "容量边界", url: base.appendingPathComponent("bytes/0"))
            if overflow {
                do { _ = try await reader.content(chapter); throw NSError(domain: "Content separators bypassed byte bound", code: 1) }
                catch let error as ReaderError {
                    guard case .unsupported(let message) = error, message.contains("正文汇总超过 8 MiB") else { throw error }
                    try check(fetched == 16, "Separators are included before an oversized merged chapter can return")
                }
            } else {
                let text = try await reader.content(chapter)
                try check(text.utf8.count == 8 * 1024 * 1024 && fetched == 16, "Exactly 8 MiB including separators remains valid")
            }
        }
        for cancelled in [false, true] {
            var fetched = 0
            let reader = BookReader(source: source, stateStore: try ScriptStateStore(fileURL: nil), fetch: { request in
                fetched += 1
                if cancelled && fetched == 2 { throw CancellationError() }
                let next = request.url!.path == "/cycle/0" ? "/cycle/1" : "/cycle/0"
                return ReaderPage(html: try json(["body": body(fetched), "next": [next]]), url: request.url!)
            })
            do { _ = try await reader.content(ReaderChapter(title: "取消及循环", url: base.appendingPathComponent("cycle/0"))); throw NSError(domain: "Incomplete cycle/cancellation body returned", code: 1) }
            catch is CancellationError { try check(cancelled && fetched == 2, "Cancelled long chapter keeps cancellation") }
            catch ReaderError.paginationLimit {
                try check(!cancelled && fetched == 2, "Repeated request is rejected before another download")
                try check(ReaderError.paginationLimit.localizedDescription.contains("请求重复"), "Cycle error is distinct from page capacity")
            }
        }
        print("PASS exact 8 MiB merged text, separator overflow, repeated request classification and cancellation without partial content")
    }
}
