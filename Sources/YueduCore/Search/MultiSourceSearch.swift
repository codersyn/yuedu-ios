import Foundation
import LegadoImport
import LegadoReader

public struct SearchCandidate: Identifiable {
    public let source: SourceRecord
    public let book: ReaderBook
    public let responseDurationMs: Int?
    public var id: String { source.sourceURL + "::" + book.id }

    public init(source: SourceRecord, book: ReaderBook, responseDurationMs: Int? = nil) {
        self.source = source
        self.book = book
        self.responseDurationMs = responseDurationMs
    }
}

public struct AggregatedBook: Identifiable {
    public let id: String
    public var title: String
    public var author: String
    public var coverURL: URL?
    public var intro: String
    public var kind: String
    public var lastChapter: String
    public var candidates: [SearchCandidate]

    public init(
        id: String,
        title: String,
        author: String,
        coverURL: URL? = nil,
        intro: String = "",
        kind: String = "",
        lastChapter: String = "",
        candidates: [SearchCandidate]
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.coverURL = coverURL
        self.intro = intro
        self.kind = kind
        self.lastChapter = lastChapter
        self.candidates = candidates
    }

    public static func normalizeTitle(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pairs: [(Character, Character)] = [
            ("《", "》"), ("〈", "〉"), ("【", "】"),
            ("[", "]"), ("「", "」"), ("『", "』")
        ]
        var changed = true
        while changed {
            changed = false
            for (open, close) in pairs where text.first == open && text.last == close && text.count > 2 {
                let inner = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty {
                    text = inner
                    changed = true
                    break
                }
            }
            if let range = text.range(of: #"(?:\s*[（(【\[][^）)\]】]{1,20}[）)\]】])+$"#, options: .regularExpression) {
                let prefix = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty {
                    text = prefix
                    changed = true
                }
            }
        }
        let simplified = (try? ReaderChinese.convert("t2s", text)) ?? text
        return simplified.filter { !$0.isWhitespace }.lowercased()
    }

    public static func normalizeAuthor(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["作者：", "作者:", "作 者：", "著：", "文/", "文：", "by "] {
            if text.lowercased().hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        for suffix in ["编著", "原著", "作品", "著", "撰"] where text.hasSuffix(suffix) {
            let prefix = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty {
                text = prefix
                break
            }
        }
        let simplified = (try? ReaderChinese.convert("t2s", text)) ?? text
        return simplified.filter { !$0.isWhitespace }.lowercased()
    }

    public static func groupKey(title: String, author: String) -> String {
        normalizeTitle(title) + "\n" + normalizeAuthor(author)
    }
}

public enum MultiSourceSearch {
    /// Lower (tier, durationMs) sorts earlier:
    /// 0 = verified usable with measured durationMs
    /// 1 = verified usable without durationMs
    /// 2 = unchecked (or cancelled / notRun)
    /// 3 = verified unusable
    public static func sourcePriorityKey(
        for source: SourceRecord,
        reports: [String: SourceCheckReport],
        fallbackDurationMs: Int? = nil
    ) -> (tier: Int, durationMs: Int) {
        let key = SourceValidator.storageKey(source)
        if let report = reports[key], report.outcome != .cancelled, report.outcome != .notRun {
            if report.isUsable {
                if let ms = report.durationMs {
                    return (0, ms)
                }
                return (1, fallbackDurationMs ?? Int.max)
            }
            return (3, report.durationMs ?? fallbackDurationMs ?? Int.max)
        }
        return (2, fallbackDurationMs ?? Int.max)
    }

    public static func displayDurationMs(
        for source: SourceRecord,
        reports: [String: SourceCheckReport],
        fallbackDurationMs: Int? = nil
    ) -> Int? {
        let key = SourceValidator.storageKey(source)
        if let report = reports[key],
           report.outcome != .cancelled,
           report.outcome != .notRun,
           report.isUsable,
           let ms = report.durationMs {
            return ms
        }
        return fallbackDurationMs
    }

    public static func searchableSources(
        _ sources: [SourceRecord],
        reports: [String: SourceCheckReport],
        includeUnusable: Bool = false
    ) -> [SourceRecord] {
        let eligible = sources.filter { $0.isEnabled && $0.isTextSource }
        let prioritized = prioritizedSources(eligible, reports: reports)
        guard !includeUnusable else { return prioritized }
        let filtered = prioritized.filter { sourcePriorityKey(for: $0, reports: reports).tier != 3 }
        return filtered.isEmpty ? prioritized : filtered
    }

    public static func prioritizedSources(
        _ sources: [SourceRecord],
        reports: [String: SourceCheckReport]
    ) -> [SourceRecord] {
        sources.enumerated().sorted { lhs, rhs in
            let lKey = sourcePriorityKey(for: lhs.element, reports: reports)
            let rKey = sourcePriorityKey(for: rhs.element, reports: reports)
            if lKey.tier != rKey.tier { return lKey.tier < rKey.tier }
            if lKey.durationMs != rKey.durationMs { return lKey.durationMs < rKey.durationMs }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    public static func sortCandidates(
        _ candidates: [SearchCandidate],
        reports: [String: SourceCheckReport]
    ) -> [SearchCandidate] {
        candidates.enumerated().sorted { lhs, rhs in
            let lKey = sourcePriorityKey(
                for: lhs.element.source,
                reports: reports,
                fallbackDurationMs: lhs.element.responseDurationMs
            )
            let rKey = sourcePriorityKey(
                for: rhs.element.source,
                reports: reports,
                fallbackDurationMs: rhs.element.responseDurationMs
            )
            if lKey.tier != rKey.tier { return lKey.tier < rKey.tier }
            if lKey.durationMs != rKey.durationMs { return lKey.durationMs < rKey.durationMs }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    public static func mergeBatch(
        into books: inout [AggregatedBook],
        source: SourceRecord,
        incoming: [ReaderBook],
        elapsedMs: Int,
        reports: [String: SourceCheckReport]
    ) {
        for book in incoming {
            let normTitle = AggregatedBook.normalizeTitle(book.title)
            guard !normTitle.isEmpty else { continue }
            let normAuthor = AggregatedBook.normalizeAuthor(book.author)
            let candidate = SearchCandidate(source: source, book: book, responseDurationMs: elapsedMs)

            var matchedIndex: Int?
            if let exactIdx = books.firstIndex(where: {
                AggregatedBook.normalizeTitle($0.title) == normTitle
                    && AggregatedBook.normalizeAuthor($0.author) == normAuthor
            }) {
                matchedIndex = exactIdx
            } else if normAuthor.isEmpty {
                let sameTitleIndices = books.indices.filter {
                    AggregatedBook.normalizeTitle(books[$0].title) == normTitle
                }
                if sameTitleIndices.count == 1 {
                    matchedIndex = sameTitleIndices[0]
                }
            } else if let emptyAuthorIdx = books.firstIndex(where: {
                AggregatedBook.normalizeTitle($0.title) == normTitle
                    && AggregatedBook.normalizeAuthor($0.author).isEmpty
            }) {
                matchedIndex = emptyAuthorIdx
                books[emptyAuthorIdx].author = book.author
            }

            if let idx = matchedIndex {
                if !books[idx].candidates.contains(where: { $0.source.sourceURL == source.sourceURL }) {
                    books[idx].candidates.append(candidate)
                    books[idx].candidates = sortCandidates(books[idx].candidates, reports: reports)
                }
                if books[idx].coverURL == nil { books[idx].coverURL = book.coverURL }
                if books[idx].intro.isEmpty { books[idx].intro = book.intro }
                if books[idx].kind.isEmpty { books[idx].kind = book.kind }
                if books[idx].lastChapter.isEmpty { books[idx].lastChapter = book.lastChapter }
            } else {
                books.append(AggregatedBook(
                    id: AggregatedBook.groupKey(title: book.title, author: book.author),
                    title: book.title,
                    author: book.author,
                    coverURL: book.coverURL,
                    intro: book.intro,
                    kind: book.kind,
                    lastChapter: book.lastChapter,
                    candidates: [candidate]
                ))
            }
        }
    }

    public static func sortBooks(
        _ books: [AggregatedBook],
        query: String,
        reports: [String: SourceCheckReport]
    ) -> [AggregatedBook] {
        let normQuery = AggregatedBook.normalizeTitle(query)
        func relevanceTier(_ book: AggregatedBook) -> Int {
            guard !normQuery.isEmpty else { return 0 }
            let normTitle = AggregatedBook.normalizeTitle(book.title)
            let normAuthor = AggregatedBook.normalizeAuthor(book.author)
            if normTitle == normQuery { return 0 }
            if !normAuthor.isEmpty && normAuthor == normQuery { return 1 }
            if normTitle.contains(normQuery) { return 2 }
            if !normAuthor.isEmpty && normAuthor.contains(normQuery) { return 3 }
            return 4
        }
        func bestKey(_ book: AggregatedBook) -> (tier: Int, durationMs: Int) {
            var best: (tier: Int, durationMs: Int) = (4, Int.max)
            for candidate in book.candidates {
                let key = sourcePriorityKey(
                    for: candidate.source,
                    reports: reports,
                    fallbackDurationMs: candidate.responseDurationMs
                )
                if key.tier < best.tier || (key.tier == best.tier && key.durationMs < best.durationMs) {
                    best = key
                }
            }
            return best
        }

        return books.sorted { lhs, rhs in
            let lRel = relevanceTier(lhs)
            let rRel = relevanceTier(rhs)
            if lRel != rRel { return lRel < rRel }
            let lKey = bestKey(lhs)
            let rKey = bestKey(rhs)
            if lKey.tier != rKey.tier { return lKey.tier < rKey.tier }
            if lKey.durationMs != rKey.durationMs { return lKey.durationMs < rKey.durationMs }
            if lhs.candidates.count != rhs.candidates.count { return lhs.candidates.count > rhs.candidates.count }
            return lhs.title < rhs.title
        }
    }

    /// Concurrently searches enabled text sources with bounded concurrency, dispatching lower-latency sources first.
    public static func run(
        keyword: String,
        sources: [SourceRecord],
        reports: [String: SourceCheckReport] = [:],
        includeUnusable: Bool = false,
        maxConcurrency: Int = 12,
        perSourceTimeout: TimeInterval = 8,
        cookieStorages: [String: HTTPCookieStorage] = [:],
        interaction: ReaderInteraction? = nil,
        onBatch: @escaping @Sendable (SourceRecord, [ReaderBook], Int) async -> Void
    ) async {
        let eligible = searchableSources(sources, reports: reports, includeUnusable: includeUnusable)
        guard !eligible.isEmpty else { return }
        let limit = max(1, min(maxConcurrency, eligible.count))
        let requestCap = min(6, max(1, perSourceTimeout))
        let timeoutNanos = UInt64(max(1, perSourceTimeout) * 1_000_000_000)
        await withTaskGroup(of: (SourceRecord, [ReaderBook], Int).self) { group in
            var nextIndex = 0
            func enqueue() {
                guard nextIndex < eligible.count, !Task.isCancelled else { return }
                let source = eligible[nextIndex]
                nextIndex += 1
                let cookies = cookieStorages[source.sourceURL] ?? URLSessionConfiguration.ephemeral.httpCookieStorage
                group.addTask {
                    let startedAt = DispatchTime.now().uptimeNanoseconds
                    let work = Task {
                        let reader = BookReader(
                            source: source,
                            cookieStorage: cookies,
                            interaction: interaction,
                            requestTimeout: requestCap
                        )
                        return (try? await reader.search(keyword, page: 1)) ?? []
                    }
                    let timer = Task {
                        try await Task.sleep(nanoseconds: timeoutNanos)
                        work.cancel()
                    }
                    let books = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
                    timer.cancel()
                    let now = DispatchTime.now().uptimeNanoseconds
                    let elapsedMs = max(1, Int((now >= startedAt ? now - startedAt : 0) / 1_000_000))
                    return (source, books, elapsedMs)
                }
            }
            for _ in 0..<limit { enqueue() }
            while let (source, books, elapsedMs) = await group.next() {
                if Task.isCancelled { group.cancelAll(); break }
                await onBatch(source, books, elapsedMs)
                enqueue()
            }
        }
    }
}
