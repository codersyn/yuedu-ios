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
    private static func declaredRespondTimeMs(for source: SourceRecord) -> Int? {
        let value: Int?
        if let intValue = source.fields["respondTime"] as? Int {
            value = intValue
        } else if let doubleValue = source.fields["respondTime"] as? Double, doubleValue.isFinite {
            value = Int(doubleValue)
        } else {
            value = nil
        }
        guard let ms = value, (1...60_000).contains(ms) else { return nil }
        return ms
    }

    /// Lower (tier, durationMs) sorts earlier:
    /// 0 = verified usable with measured durationMs
    /// 1 = verified usable without durationMs
    /// 2 = unchecked (or cancelled / notRun), ordered by fallback/declared respondTime when available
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
        return (2, fallbackDurationMs ?? declaredRespondTimeMs(for: source) ?? Int.max)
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

    /// Strict title + author match for source switching: rejects different non-empty authors with the same title.
    public static func matchesBook(_ book: ReaderBook, title: String, author: String) -> Bool {
        let targetTitle = AggregatedBook.normalizeTitle(title)
        guard !targetTitle.isEmpty else { return false }
        let bookTitle = AggregatedBook.normalizeTitle(book.title)
        guard bookTitle == targetTitle else { return false }
        let targetAuthor = AggregatedBook.normalizeAuthor(author)
        if !targetAuthor.isEmpty {
            let bookAuthor = AggregatedBook.normalizeAuthor(book.author)
            return bookAuthor == targetAuthor || bookAuthor.isEmpty
        }
        return true
    }

    public static func filterMatchingCandidates(
        _ candidates: [SearchCandidate],
        title: String,
        author: String,
        reports: [String: SourceCheckReport]
    ) -> [SearchCandidate] {
        var seen = Set<String>()
        let filtered = candidates.filter { candidate in
            guard matchesBook(candidate.book, title: title, author: author) else { return false }
            return seen.insert(candidate.source.sourceURL).inserted
        }
        return sortCandidates(filtered, reports: reports)
    }

    /// Splits unsearched enabled sources into author-related sources (searched first) and remaining fallback sources.
    public static func switchSourceQueue(
        allSources: [SourceRecord],
        authorSourceURLs: Set<String>,
        preferredGroup: String = "",
        excludedURLs: Set<String> = [],
        reports: [String: SourceCheckReport]
    ) -> (authorRelated: [SourceRecord], fallback: [SourceRecord]) {
        let searchable = searchableSources(allSources, reports: reports)
            .filter { !excludedURLs.contains($0.sourceURL) }
        let authorRelated = searchable.filter { authorSourceURLs.contains($0.sourceURL) }
        let remaining = searchable.filter { !authorSourceURLs.contains($0.sourceURL) }
        if preferredGroup.isEmpty {
            return (authorRelated, remaining)
        }
        let sameGroup = remaining.filter { $0.group == preferredGroup }
        let otherGroup = remaining.filter { $0.group != preferredGroup }
        return (authorRelated, sameGroup + otherGroup)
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
        let keys = sources.map { sourcePriorityKey(for: $0, reports: reports) }
        return sources.indices.sorted { lhs, rhs in
            let lKey = keys[lhs]
            let rKey = keys[rhs]
            if lKey.tier != rKey.tier { return lKey.tier < rKey.tier }
            if lKey.durationMs != rKey.durationMs { return lKey.durationMs < rKey.durationMs }
            return lhs < rhs
        }.map { sources[$0] }
    }

    public static func sortCandidates(
        _ candidates: [SearchCandidate],
        reports: [String: SourceCheckReport]
    ) -> [SearchCandidate] {
        let keys = candidates.map {
            sourcePriorityKey(
                for: $0.source,
                reports: reports,
                fallbackDurationMs: $0.responseDurationMs
            )
        }
        return candidates.indices.sorted { lhs, rhs in
            let lKey = keys[lhs]
            let rKey = keys[rhs]
            if lKey.tier != rKey.tier { return lKey.tier < rKey.tier }
            if lKey.durationMs != rKey.durationMs { return lKey.durationMs < rKey.durationMs }
            return lhs < rhs
        }.map { candidates[$0] }
    }

    public static func mergeBatch(
        into books: inout [AggregatedBook],
        source: SourceRecord,
        incoming: [ReaderBook],
        elapsedMs: Int,
        reports: [String: SourceCheckReport]
    ) {
        var normTitles = books.map { AggregatedBook.normalizeTitle($0.title) }
        var normAuthors = books.map { AggregatedBook.normalizeAuthor($0.author) }
        var exactIndex: [String: Int] = [:]
        var titleIndices: [String: [Int]] = [:]
        exactIndex.reserveCapacity(books.count + incoming.count)
        titleIndices.reserveCapacity(books.count + incoming.count)
        for idx in books.indices {
            exactIndex["\(normTitles[idx])\n\(normAuthors[idx])"] = idx
            titleIndices[normTitles[idx], default: []].append(idx)
        }

        for book in incoming {
            let normTitle = AggregatedBook.normalizeTitle(book.title)
            guard !normTitle.isEmpty else { continue }
            let normAuthor = AggregatedBook.normalizeAuthor(book.author)
            let candidate = SearchCandidate(source: source, book: book, responseDurationMs: elapsedMs)
            let exactKey = "\(normTitle)\n\(normAuthor)"

            var matchedIndex: Int?
            if let exactIdx = exactIndex[exactKey] {
                matchedIndex = exactIdx
            } else if normAuthor.isEmpty {
                if let sameTitle = titleIndices[normTitle], sameTitle.count == 1 {
                    matchedIndex = sameTitle[0]
                }
            } else if let emptyAuthorIdx = exactIndex["\(normTitle)\n"] {
                matchedIndex = emptyAuthorIdx
                exactIndex.removeValue(forKey: "\(normTitle)\n")
                let existing = books[emptyAuthorIdx]
                books[emptyAuthorIdx] = AggregatedBook(
                    id: exactKey,
                    title: existing.title,
                    author: book.author,
                    coverURL: existing.coverURL,
                    intro: existing.intro,
                    kind: existing.kind,
                    lastChapter: existing.lastChapter,
                    candidates: existing.candidates
                )
                normAuthors[emptyAuthorIdx] = normAuthor
                exactIndex[exactKey] = emptyAuthorIdx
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
                let newIndex = books.count
                books.append(AggregatedBook(
                    id: exactKey,
                    title: book.title,
                    author: book.author,
                    coverURL: book.coverURL,
                    intro: book.intro,
                    kind: book.kind,
                    lastChapter: book.lastChapter,
                    candidates: [candidate]
                ))
                normTitles.append(normTitle)
                normAuthors.append(normAuthor)
                exactIndex[exactKey] = newIndex
                titleIndices[normTitle, default: []].append(newIndex)
            }
        }
    }

    public static func normalizedQueryTokens(_ query: String) -> [String] {
        query
            .split(whereSeparator: { $0.isWhitespace })
            .map { AggregatedBook.normalizeTitle(String($0)) }
            .filter { !$0.isEmpty }
    }

    static func relevanceTier(
        normTitle: String,
        normAuthor: String,
        normQuery: String,
        queryTokens: [String] = []
    ) -> Int? {
        guard !normQuery.isEmpty else { return 0 }
        if normTitle == normQuery { return 0 }
        if normTitle.hasPrefix(normQuery) { return 1 }
        if !normAuthor.isEmpty && normAuthor == normQuery { return 2 }
        if normTitle.contains(normQuery) { return 3 }
        if !normAuthor.isEmpty && normAuthor.contains(normQuery) { return 4 }

        if queryTokens.count >= 2 {
            let allMatched = queryTokens.allSatisfy { token in
                normTitle.contains(token) || (!normAuthor.isEmpty && normAuthor.contains(token))
            }
            if allMatched {
                let exactTitleMatch = queryTokens.contains { $0 == normTitle }
                let exactAuthorMatch = !normAuthor.isEmpty && queryTokens.contains { $0 == normAuthor }
                if exactTitleMatch && exactAuthorMatch { return 0 }
                if queryTokens.contains(where: { normTitle == $0 || normTitle.hasPrefix($0) }) { return 1 }
                return 2
            }
        } else if normQuery.count >= 4, normTitle.count >= 2, normQuery.contains(normTitle) {
            return 5
        }
        return nil
    }

    public static func isRelevant(title: String, author: String, query: String) -> Bool {
        let normQuery = AggregatedBook.normalizeTitle(query)
        let normTitle = AggregatedBook.normalizeTitle(title)
        let normAuthor = AggregatedBook.normalizeAuthor(author)
        let tokens = normalizedQueryTokens(query)
        return relevanceTier(normTitle: normTitle, normAuthor: normAuthor, normQuery: normQuery, queryTokens: tokens) != nil
    }

    public static func sortBooks(
        _ books: [AggregatedBook],
        query: String,
        reports: [String: SourceCheckReport]
    ) -> [AggregatedBook] {
        let normQuery = AggregatedBook.normalizeTitle(query)
        let tokens = normalizedQueryTokens(query)
        let decorated = books.enumerated().map { (offset, book) in
            let normTitle = AggregatedBook.normalizeTitle(book.title)
            let normAuthor = AggregatedBook.normalizeAuthor(book.author)
            return (
                book: book,
                rel: relevanceTier(normTitle: normTitle, normAuthor: normAuthor, normQuery: normQuery, queryTokens: tokens) ?? Int.max,
                count: book.candidates.count,
                titleLen: normTitle.count,
                offset: offset
            )
        }
        return decorated.sorted { lhs, rhs in
            if lhs.rel != rhs.rel { return lhs.rel < rhs.rel }
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            if lhs.titleLen != rhs.titleLen { return lhs.titleLen < rhs.titleLen }
            if lhs.book.title != rhs.book.title { return lhs.book.title < rhs.book.title }
            return lhs.offset < rhs.offset
        }.map(\.book)
    }

    /// Concurrently searches enabled text sources with bounded concurrency, dispatching lower-latency sources first.
    public static func run(
        keyword: String,
        sources: [SourceRecord],
        reports: [String: SourceCheckReport] = [:],
        includeUnusable: Bool = false,
        maxConcurrency: Int = 8,
        perSourceTimeout: TimeInterval = 6,
        cookieStorages: [String: HTTPCookieStorage] = [:],
        interaction: ReaderInteraction? = nil,
        onBatch: @escaping @Sendable (SourceRecord, [ReaderBook], Int) async -> Void
    ) async {
        let eligible = searchableSources(sources, reports: reports, includeUnusable: includeUnusable)
        guard !eligible.isEmpty else { return }
        let limit = max(1, min(maxConcurrency, eligible.count))
        let requestCap = min(5, max(1, perSourceTimeout))
        let timeoutNanos = UInt64(max(1, perSourceTimeout) * 1_000_000_000)
        await withTaskGroup(of: (SourceRecord, [ReaderBook], Int).self) { group in
            var nextIndex = 0
            func enqueue() {
                guard nextIndex < eligible.count, !Task.isCancelled else { return }
                let source = eligible[nextIndex]
                nextIndex += 1
                let existingCookie = cookieStorages[source.sourceURL]
                group.addTask {
                    let startedAt = DispatchTime.now().uptimeNanoseconds
                    let work = Task {
                        let cookies = existingCookie ?? URLSessionConfiguration.ephemeral.httpCookieStorage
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

public struct SearchSnapshot {
    public let searchedCount: Int
    public let totalMatchedBooks: Int
    public let books: [AggregatedBook]

    public init(searchedCount: Int, totalMatchedBooks: Int, books: [AggregatedBook]) {
        self.searchedCount = searchedCount
        self.totalMatchedBooks = totalMatchedBooks
        self.books = books
    }
}

/// Offloads search result normalization, O(1) deduplication and sorting off the main thread.
public actor SearchAggregator {
    private struct Entry {
        var book: AggregatedBook
        var normTitle: String
        var normAuthor: String
        var relevanceTier: Int
    }

    private let normQuery: String
    private let queryTokens: [String]
    private let reports: [String: SourceCheckReport]
    private var sourcePriorityCache: [String: (tier: Int, durationMs: Int)]
    private let maxVisibleResults: Int
    private let maxBooksPerSource: Int

    private var entries: [Entry] = []
    private var exactIndex: [String: Int] = [:]
    private var titleIndices: [String: [Int]] = [:]
    private var completedSources = 0
    private var dirty = false
    private var hasPublishedFirst = false

    public init(
        query: String,
        sources: [SourceRecord],
        reports: [String: SourceCheckReport],
        maxVisibleResults: Int = 200,
        maxBooksPerSource: Int = 50
    ) {
        self.normQuery = AggregatedBook.normalizeTitle(query)
        self.queryTokens = MultiSourceSearch.normalizedQueryTokens(query)
        self.reports = reports
        self.maxVisibleResults = max(1, maxVisibleResults)
        self.maxBooksPerSource = max(1, maxBooksPerSource)
        var cache: [String: (tier: Int, durationMs: Int)] = [:]
        cache.reserveCapacity(sources.count)
        for source in sources {
            cache[source.sourceURL] = MultiSourceSearch.sourcePriorityKey(for: source, reports: reports)
        }
        self.sourcePriorityCache = cache
    }

    private func priorityKey(for source: SourceRecord, fallbackDurationMs: Int?) -> (tier: Int, durationMs: Int) {
        let base: (tier: Int, durationMs: Int)
        if let cached = sourcePriorityCache[source.sourceURL] {
            base = cached
        } else {
            let computed = MultiSourceSearch.sourcePriorityKey(for: source, reports: reports)
            sourcePriorityCache[source.sourceURL] = computed
            base = computed
        }
        if base.tier != 0 && base.durationMs == Int.max, let fallbackDurationMs {
            return (base.tier, fallbackDurationMs)
        }
        return base
    }

    private func computeRelevanceTier(normTitle: String, normAuthor: String) -> Int? {
        MultiSourceSearch.relevanceTier(
            normTitle: normTitle,
            normAuthor: normAuthor,
            normQuery: normQuery,
            queryTokens: queryTokens
        )
    }

    private func sortedCandidates(_ candidates: [SearchCandidate]) -> [SearchCandidate] {
        let keys = candidates.map { priorityKey(for: $0.source, fallbackDurationMs: $0.responseDurationMs) }
        return candidates.indices.sorted { lhs, rhs in
            let lKey = keys[lhs]
            let rKey = keys[rhs]
            if lKey.tier != rKey.tier { return lKey.tier < rKey.tier }
            if lKey.durationMs != rKey.durationMs { return lKey.durationMs < rKey.durationMs }
            return lhs < rhs
        }.map { candidates[$0] }
    }

    /// Ingests one source batch, filtering unrelated recommendations and returning `true` on the first relevant hit.
    @discardableResult
    public func ingest(source: SourceRecord, books: [ReaderBook], elapsedMs: Int) -> Bool {
        completedSources += 1
        guard !books.isEmpty else { return false }

        for book in books.prefix(maxBooksPerSource) {
            let normTitle = AggregatedBook.normalizeTitle(book.title)
            guard !normTitle.isEmpty else { continue }
            let normAuthor = AggregatedBook.normalizeAuthor(book.author)
            guard let tier = computeRelevanceTier(normTitle: normTitle, normAuthor: normAuthor) else { continue }
            let candidate = SearchCandidate(source: source, book: book, responseDurationMs: elapsedMs)
            let exactKey = "\(normTitle)\n\(normAuthor)"

            var matchedIndex: Int?
            if let exactIdx = exactIndex[exactKey] {
                matchedIndex = exactIdx
            } else if normAuthor.isEmpty {
                if let sameTitle = titleIndices[normTitle], sameTitle.count == 1 {
                    matchedIndex = sameTitle[0]
                }
            } else if let emptyAuthorIdx = exactIndex["\(normTitle)\n"] {
                matchedIndex = emptyAuthorIdx
                exactIndex.removeValue(forKey: "\(normTitle)\n")
                let prev = entries[emptyAuthorIdx].book
                entries[emptyAuthorIdx].book = AggregatedBook(
                    id: exactKey,
                    title: prev.title,
                    author: book.author,
                    coverURL: prev.coverURL,
                    intro: prev.intro,
                    kind: prev.kind,
                    lastChapter: prev.lastChapter,
                    candidates: prev.candidates
                )
                entries[emptyAuthorIdx].normAuthor = normAuthor
                entries[emptyAuthorIdx].relevanceTier = tier
                exactIndex[exactKey] = emptyAuthorIdx
            }

            if let idx = matchedIndex {
                if !entries[idx].book.candidates.contains(where: { $0.source.sourceURL == source.sourceURL }) {
                    var updated = entries[idx].book.candidates
                    updated.append(candidate)
                    entries[idx].book.candidates = sortedCandidates(updated)
                }
                if entries[idx].book.coverURL == nil { entries[idx].book.coverURL = book.coverURL }
                if entries[idx].book.intro.isEmpty { entries[idx].book.intro = book.intro }
                if entries[idx].book.kind.isEmpty { entries[idx].book.kind = book.kind }
                if entries[idx].book.lastChapter.isEmpty { entries[idx].book.lastChapter = book.lastChapter }
            } else {
                let newIndex = entries.count
                let agg = AggregatedBook(
                    id: exactKey,
                    title: book.title,
                    author: book.author,
                    coverURL: book.coverURL,
                    intro: book.intro,
                    kind: book.kind,
                    lastChapter: book.lastChapter,
                    candidates: [candidate]
                )
                entries.append(Entry(
                    book: agg,
                    normTitle: normTitle,
                    normAuthor: normAuthor,
                    relevanceTier: tier
                ))
                exactIndex[exactKey] = newIndex
                titleIndices[normTitle, default: []].append(newIndex)
            }
            dirty = true
        }
        if !hasPublishedFirst && !entries.isEmpty {
            hasPublishedFirst = true
            return true
        }
        return false
    }

    public func progressCount() -> Int {
        completedSources
    }

    public func snapshot(force: Bool = false) -> SearchSnapshot? {
        guard force || dirty else { return nil }
        dirty = false
        let sorted = entries.sorted { lhs, rhs in
            if lhs.relevanceTier != rhs.relevanceTier { return lhs.relevanceTier < rhs.relevanceTier }
            if lhs.book.candidates.count != rhs.book.candidates.count {
                return lhs.book.candidates.count > rhs.book.candidates.count
            }
            if lhs.normTitle.count != rhs.normTitle.count { return lhs.normTitle.count < rhs.normTitle.count }
            return lhs.book.title < rhs.book.title
        }
        hasPublishedFirst = !entries.isEmpty
        return SearchSnapshot(
            searchedCount: completedSources,
            totalMatchedBooks: entries.count,
            books: Array(sorted.prefix(maxVisibleResults).map(\.book))
        )
    }
}
