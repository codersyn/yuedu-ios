import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func sourceSearchSelection() async throws {
        let fields: [String: Any] = [
            "bookSourceUrl": "https://selection.invalid", "bookSourceName": "自产搜索选择夹具",
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "$.body"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        func run(_ keyword: String, entries: [(String, String)], selected: Int?, expectedTitle: String? = nil,
                 short: Bool = false) async throws -> SourceCheckReport {
            var paths: [String] = []
            let report = await SourceValidator.check(source, keyword: keyword, expectedTitle: expectedTitle, fetch: { request in
                let url = request.url!, path = url.path
                paths.append(path)
                let value: [String: Any]
                if path == "/search" {
                    value = ["books": entries.enumerated().map { index, entry in
                        ["name": entry.0, "author": entry.1, "url": "/book/\(index)"]
                    }]
                } else {
                    guard let selected, path.contains("/\(selected)") else {
                        throw NSError(domain: "Unrelated search result was fetched", code: 1)
                    }
                    if path.hasPrefix("/book/") {
                        value = ["name": entries[selected].0, "author": entries[selected].1, "toc": "/toc/\(selected)"]
                    } else if path.hasPrefix("/toc/") {
                        value = ["chapters": [["name": "一", "url": "/read/\(selected)/one"], ["name": "二", "url": "/read/\(selected)/two"]]]
                    } else {
                        value = ["body": short ? "短章" : String(repeating: "自产不同正文" + path, count: 40)]
                    }
                }
                return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
            }, stateStore: try ScriptStateStore(fileURL: nil))
            try check(paths.count == (selected == nil ? 1 : short ? 4 : 5), "Only the selected search result is read")
            return report
        }
        let unrelated = try await run("目标小说", entries: [("无关样本", "测试作者")], selected: nil)
        try check(unrelated.outcome == .uncertain && unrelated.stage == "搜索" && unrelated.bookName.isEmpty,
                  "Unrelated search results never become a passing sample or a dead-source verdict")
        let second = try await run("目标小说", entries: [("广告样本", "其他作者"), ("目标小说", "目标作者")], selected: 1)
        try check(second.outcome == .samplePassed && second.bookName == "目标小说", "A later matching result replaces the unrelated first result")
        let exact = try await run("目标小说", entries: [("目标小说同人", "作者"), ("目标小说", "作者")], selected: 1)
        try check(exact.outcome == .samplePassed && exact.bookName == "目标小说", "Exact book title is preferred to a partial title")
        let title = try await run("目标小说", entries: [("无关样本", "目标小说作者"), ("目标小说续集", "其他作者")], selected: 1)
        try check(title.outcome == .samplePassed, "Relevant title is preferred to an author match")
        let author = try await run("目标作者", entries: [("无关样本", "其他作者"), ("作者的书", "目标作者")], selected: 1)
        try check(author.outcome == .samplePassed && author.bookName == "作者的书", "Author searches remain valid")
        let traditional = try await run("斗罗大陆", entries: [("无关样本", "其他作者"), ("斗羅大陸", "作者")], selected: 1)
        try check(traditional.outcome == .samplePassed, "Pinned Chinese conversion matches traditional titles")
        let traditionalQuery = try await run("鬥羅大陸", entries: [("斗罗大陆", "作者")], selected: 0)
        try check(traditionalQuery.outcome == .samplePassed, "Pinned Chinese conversion matches traditional queries")
        let casing = try await run(" reader 27 ", entries: [("READER\t27", "作者")], selected: 0)
        try check(casing.outcome == .samplePassed, "Whitespace and case do not force unrelated fallback")
        let explicit = try await run("主题检索", entries: [("无关样本", "作者"), ("指定样本", "作者")], selected: 1, expectedTitle: "指定样本")
        try check(explicit.outcome == .samplePassed && explicit.bookName == "指定样本", "Explicit exact title remains authoritative for a supplied probe")
        let missing = try await run("目标小说", entries: [("目标小说续集", "作者")], selected: nil, expectedTitle: "目标小说")
        try check(missing.outcome == .uncertain && missing.stage == "搜索", "Explicit title cannot fall back to a partial match")
        let short = try await run("目标小说", entries: [("目标小说", "作者")], selected: 0, short: true)
        try check(short.outcome == .uncertain && short.stage == "正文第 1 章", "Relevance does not weaken body validation")
        let store = try ScriptStateStore(fileURL: nil)
        let task = Task { await SourceValidator.check(source, keyword: "目标小说", fetch: { _ in
            try await Task.sleep(nanoseconds: 10_000_000_000)
            throw URLError(.timedOut)
        }, stateStore: store) }
        task.cancel()
        let cancelled = await task.value
        try check(cancelled.outcome == .cancelled, "Cancelled search selection cannot become passed or dead")

        // App usability mode: Legado-style search → details → TOC → one readable chapter.
        func usable(_ keyword: String, results: @escaping (String) -> [(String, String)], body: String = "这是一段足够长的自产正文内容用于检测",
                    detailName: String? = nil, timeout: TimeInterval = 45, slow: Bool = false) async -> SourceCheckReport {
            await SourceValidator.checkUsable(source, keyword: keyword, timeout: timeout, fetch: { request in
                let url = request.url!, path = url.path
                if slow { try await Task.sleep(nanoseconds: 5_000_000_000) }
                let value: [String: Any]
                if path == "/search" {
                    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value ?? ""
                    value = ["books": results(query).enumerated().map { ["name": $0.element.0, "author": $0.element.1, "url": "/book/\($0.offset)"] }]
                } else if path.hasPrefix("/book/") {
                    value = ["name": detailName ?? results(SourceValidator.defaultKeyword).first?.0 ?? "", "author": "作者", "toc": "/toc/0"]
                } else if path.hasPrefix("/toc/") {
                    value = ["chapters": [["name": "唯一章", "url": "/read/0"]]]
                } else {
                    value = ["body": body]
                }
                return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
            })
        }
        let fallbackFirst = await usable("目标小说", results: { _ in [("无关样本", "作者")] }, detailName: "无关样本（精校版）")
        try check(fallbackFirst.outcome == .samplePassed && fallbackFirst.bookName == "无关样本",
                  "Usability check falls back to the first result, tolerates detail-name differences and single-chapter books: \(fallbackFirst.detail)")
        let defaultKeyword = await usable("", results: { $0 == SourceValidator.defaultKeyword ? [("我的书", "作者")] : [] })
        try check(defaultKeyword.outcome == .samplePassed && defaultKeyword.keyword == SourceValidator.defaultKeyword,
                  "Missing checkKeyWord uses Legado's default keyword")
        let retried = await usable("冷门词", results: { $0 == SourceValidator.defaultKeyword ? [("我的书", "作者")] : [] })
        try check(retried.outcome == .samplePassed, "Empty results for a custom keyword retry with the default keyword")
        let empty = await usable("冷门词", results: { _ in [] })
        try check(empty.outcome == .noResults, "Sources returning nothing even for the default keyword are unusable")
        let blank = await usable("我的", results: { _ in [("我的书", "作者")] }, body: "  ")
        try check(blank.outcome != .samplePassed && blank.outcome != .cancelled, "Blank chapter text is never usable")
        let slow = await usable("我的", results: { _ in [("我的书", "作者")] }, timeout: 1, slow: true)
        try check(slow.outcome == .network && slow.detail.contains("超时"), "Per-source timeout reports a network failure instead of hanging")
        print("PASS relevant search sample selection, exact/author/Chinese/case matching, unrelated rejection, body validation and cancellation")
    }
}
