import Foundation
import CryptoKit
#if canImport(LegadoImport)
import LegadoImport
#endif

public struct SavedChapter: Codable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var url: String
    public var baseURL: String
    public var template: String?
    public var isVolume: Bool
    public var isVip: Bool
    public var isPay: Bool
    public var updateTime: String
    public var index: Int

    public init(id: String, title: String, url: String, baseURL: String, template: String? = nil,
                isVolume: Bool = false, isVip: Bool = false, isPay: Bool = false,
                updateTime: String = "", index: Int = 0) {
        self.id = id
        self.title = title
        self.url = url
        self.baseURL = baseURL
        self.template = template
        self.isVolume = isVolume
        self.isVip = isVip
        self.isPay = isPay
        self.updateTime = updateTime
        self.index = index
    }

    public init(from chapter: ReaderChapter) {
        self.id = chapter.id
        self.title = chapter.title
        self.url = chapter.url.absoluteString
        self.baseURL = chapter.requestLink?.base.absoluteString ?? chapter.url.absoluteString
        self.template = chapter.requestLink?.template
        self.isVolume = chapter.isVolume
        self.isVip = chapter.isVip
        self.isPay = chapter.isPay
        self.updateTime = chapter.updateTime
        self.index = chapter.index
    }

    public func toReaderChapter(book: ReaderBook, nextChapter: SavedChapter? = nil) -> ReaderChapter? {
        guard let chapterURL = URL(string: url) else { return nil }
        let base = URL(string: baseURL) ?? chapterURL
        let reqLink = template.flatMap { try? ReaderLink($0, base: base) }
        var nextLink: ReaderLink?
        if let nextChapter, let nextURL = URL(string: nextChapter.url) {
            let nextBase = URL(string: nextChapter.baseURL) ?? nextURL
            nextLink = nextChapter.template.flatMap { try? ReaderLink($0, base: nextBase) }
                ?? (try? ReaderLink(nextChapter.url, base: nextBase))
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

public struct SavedBook: Codable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var author: String
    public var coverURL: String?
    public var intro: String
    public var kind: String
    public var lastChapter: String
    public var wordCount: String
    public var sourceURL: String
    public var sourceName: String
    public var bookURL: String
    public var bookBaseURL: String
    public var currentChapterIndex: Int
    public var currentChapterTitle: String
    public var currentPageIndex: Int
    public var currentCharOffset: Int
    public var totalChapters: Int
    public var addedAt: Date
    public var lastReadAt: Date
    public var chapters: [SavedChapter]

    enum CodingKeys: String, CodingKey {
        case id, title, author, coverURL, intro, kind, lastChapter, wordCount
        case sourceURL, sourceName, bookURL, bookBaseURL
        case currentChapterIndex, currentChapterTitle, currentPageIndex, currentCharOffset
        case totalChapters, addedAt, lastReadAt, chapters
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decode(String.self, forKey: .author)
        coverURL = try c.decodeIfPresent(String.self, forKey: .coverURL)
        intro = try c.decodeIfPresent(String.self, forKey: .intro) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        lastChapter = try c.decodeIfPresent(String.self, forKey: .lastChapter) ?? ""
        wordCount = try c.decodeIfPresent(String.self, forKey: .wordCount) ?? ""
        sourceURL = try c.decode(String.self, forKey: .sourceURL)
        sourceName = try c.decode(String.self, forKey: .sourceName)
        bookURL = try c.decode(String.self, forKey: .bookURL)
        bookBaseURL = try c.decode(String.self, forKey: .bookBaseURL)
        currentChapterIndex = try c.decodeIfPresent(Int.self, forKey: .currentChapterIndex) ?? 0
        currentChapterTitle = try c.decodeIfPresent(String.self, forKey: .currentChapterTitle) ?? ""
        currentPageIndex = try c.decodeIfPresent(Int.self, forKey: .currentPageIndex) ?? 0
        currentCharOffset = try c.decodeIfPresent(Int.self, forKey: .currentCharOffset) ?? 0
        totalChapters = try c.decodeIfPresent(Int.self, forKey: .totalChapters) ?? 0
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        lastReadAt = try c.decodeIfPresent(Date.self, forKey: .lastReadAt) ?? Date()
        chapters = try c.decodeIfPresent([SavedChapter].self, forKey: .chapters) ?? []
    }

    public static func makeID(sourceURL: String, bookURL: String) -> String {
        let raw = sourceURL + "\n" + bookURL
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public init(book: ReaderBook, source: SourceRecord, chapters: [ReaderChapter] = [],
                currentIndex: Int = 0, pageIndex: Int = 0, charOffset: Int = 0) {
        let template = book.requestLink?.template ?? book.url.absoluteString
        let base = book.requestLink?.base.absoluteString ?? book.url.absoluteString
        self.id = Self.makeID(sourceURL: source.sourceURL, bookURL: template)
        self.title = book.title
        self.author = book.author
        self.coverURL = book.coverURL?.absoluteString
        self.intro = book.intro
        self.kind = book.kind
        self.lastChapter = book.lastChapter
        self.wordCount = book.wordCount
        self.sourceURL = source.sourceURL
        self.sourceName = source.name
        self.bookURL = template
        self.bookBaseURL = base
        let readable = chapters.filter { !$0.isVolume }
        let clamped = readable.isEmpty ? 0 : min(max(0, currentIndex), readable.count - 1)
        self.currentChapterIndex = clamped
        self.currentChapterTitle = readable.isEmpty ? "" : readable[clamped].title
        self.currentPageIndex = max(0, pageIndex)
        self.currentCharOffset = max(0, charOffset)
        self.totalChapters = readable.count
        self.addedAt = Date()
        self.lastReadAt = Date()
        self.chapters = chapters.map(SavedChapter.init(from:))
    }

    public func toReaderBook(cookies: HTTPCookieStorage? = nil) -> ReaderBook? {
        guard let base = URL(string: bookBaseURL) ?? URL(string: bookURL) else { return nil }
        let link = try? ReaderLink(bookURL, base: base)
        let resolvedURL = link?.url ?? base
        return ReaderBook(
            title: title,
            author: author,
            url: resolvedURL,
            coverURL: coverURL.flatMap(URL.init(string:)),
            intro: intro,
            kind: kind,
            lastChapter: lastChapter,
            wordCount: wordCount,
            sourceName: sourceName,
            requestLink: link,
            variables: [:],
            sourceVariables: [:],
            sourceID: sourceURL,
            cookies: cookies
        )
    }

    public func toReaderChapters(cookies: HTTPCookieStorage? = nil) -> [ReaderChapter] {
        guard let book = toReaderBook(cookies: cookies) else { return [] }
        let readableIndices = chapters.indices.filter { !chapters[$0].isVolume }
        var nextByIndex: [Int: SavedChapter] = [:]
        for (pos, idx) in readableIndices.enumerated() where pos + 1 < readableIndices.count {
            nextByIndex[idx] = chapters[readableIndices[pos + 1]]
        }
        return chapters.enumerated().compactMap { idx, saved in
            saved.toReaderChapter(book: book, nextChapter: nextByIndex[idx])
        }
    }
}

public final class BookshelfStore {
    public private(set) var books: [SavedBook] = []
    private let file: URL

    public init(file: URL) { self.file = file }

    public func load() throws {
        guard FileManager.default.fileExists(atPath: file.path) else { books = []; return }
        let data = try Data(contentsOf: file)
        guard data.count <= 32 * 1024 * 1024 else { throw ReaderError.configuration("书架数据超过 32 MiB") }
        let decoded = try JSONDecoder().decode([SavedBook].self, from: data)
        books = decoded.sorted { $0.lastReadAt > $1.lastReadAt }
    }

    public func contains(title: String, author: String) -> Bool {
        find(title: title, author: author) != nil
    }

    public func find(id: String) -> SavedBook? {
        books.first { $0.id == id }
    }

    public func find(title: String, author: String) -> SavedBook? {
        let keyTitle = Self.normalize(title)
        let keyAuthor = Self.normalize(author)
        return books.first {
            Self.normalize($0.title) == keyTitle && (keyAuthor.isEmpty || Self.normalize($0.author).isEmpty || Self.normalize($0.author) == keyAuthor)
        }
    }

    public func addOrUpdate(_ book: SavedBook) throws {
        var next = books
        if let index = next.firstIndex(where: { $0.id == book.id }) {
            var updated = book
            updated.addedAt = next[index].addedAt
            next[index] = updated
        } else if let index = next.firstIndex(where: {
            Self.normalize($0.title) == Self.normalize(book.title) &&
            (Self.normalize($0.author) == Self.normalize(book.author) || $0.author.isEmpty || book.author.isEmpty)
        }) {
            var updated = book
            updated.addedAt = next[index].addedAt
            next[index] = updated
        } else {
            next.insert(book, at: 0)
        }
        next.sort { $0.lastReadAt > $1.lastReadAt }
        try persist(next)
    }

    public func remove(id: String) throws {
        let next = books.filter { $0.id != id }
        try persist(next)
    }

    public func updateProgress(id: String, chapterIndex: Int, chapterTitle: String,
                               pageIndex: Int = 0, charOffset: Int = 0,
                               chapters: [ReaderChapter]? = nil) throws {
        guard let idx = books.firstIndex(where: { $0.id == id }) else { return }
        var next = books
        next[idx].currentChapterIndex = max(0, chapterIndex)
        next[idx].currentChapterTitle = chapterTitle
        next[idx].currentPageIndex = max(0, pageIndex)
        next[idx].currentCharOffset = max(0, charOffset)
        next[idx].lastReadAt = Date()
        if let chapters, !chapters.isEmpty {
            next[idx].chapters = chapters.map(SavedChapter.init(from:))
            next[idx].totalChapters = chapters.filter { !$0.isVolume }.count
        }
        next.sort { $0.lastReadAt > $1.lastReadAt }
        try persist(next)
    }

    public func switchSource(bookID: String, to newBook: ReaderBook, source: SourceRecord, chapters: [ReaderChapter], chapterIndex: Int) throws -> SavedBook? {
        guard let idx = books.firstIndex(where: { $0.id == bookID }) else { return nil }
        var next = books
        var replacement = SavedBook(book: newBook, source: source, chapters: chapters, currentIndex: chapterIndex)
        replacement.addedAt = next[idx].addedAt
        replacement.lastReadAt = Date()
        if replacement.coverURL == nil { replacement.coverURL = next[idx].coverURL }
        if replacement.intro.isEmpty { replacement.intro = next[idx].intro }
        next[idx] = replacement
        next.sort { $0.lastReadAt > $1.lastReadAt }
        try persist(next)
        return replacement
    }

    private func persist(_ next: [SavedBook]) throws {
        let data = try JSONEncoder().encode(next)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        books = next
    }

    public static func matchChapterIndex(oldTitle: String, oldIndex: Int, in readableChapters: [ReaderChapter]) -> Int {
        guard !readableChapters.isEmpty else { return 0 }
        let target = normalize(oldTitle)
        if !target.isEmpty {
            if let exact = readableChapters.firstIndex(where: { normalize($0.title) == target }) { return exact }
            if let partial = readableChapters.firstIndex(where: {
                let candidate = normalize($0.title)
                return !candidate.isEmpty && (candidate.contains(target) || target.contains(candidate))
            }) { return partial }
        }
        return min(max(0, oldIndex), readableChapters.count - 1)
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }
    }
}

/// Persists the currently open reading session so relaunching the app resumes the exact last page.
public final class LastReadingSessionStore {
    private let file: URL

    public init(file: URL) { self.file = file }

    public func load() -> SavedBook? {
        guard FileManager.default.fileExists(atPath: file.path),
              let data = try? Data(contentsOf: file),
              data.count <= 16 * 1024 * 1024 else { return nil }
        return try? JSONDecoder().decode(SavedBook.self, from: data)
    }

    public func save(_ book: SavedBook) {
        guard let data = try? JSONEncoder().encode(book), data.count <= 16 * 1024 * 1024 else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: file)
    }
}

public final class ChapterCache {
    private let directory: URL
    private let lock = NSLock()
    private var memory: [String: String] = [:]
    private var order: [String] = []
    private let memoryLimit = 64

    public init(directory: URL) { self.directory = directory }

    private func key(sourceURL: String, chapterID: String) -> String {
        SHA256.hash(data: Data((sourceURL + "\n" + chapterID).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public func read(sourceURL: String, chapterID: String) -> String? {
        let k = key(sourceURL: sourceURL, chapterID: chapterID)
        lock.lock()
        if let cached = memory[k] { lock.unlock(); return cached }
        lock.unlock()
        let file = directory.appendingPathComponent(k + ".txt")
        guard let data = try? Data(contentsOf: file), data.count <= 8 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        storeInMemory(k, text)
        return text
    }

    public func write(_ text: String, sourceURL: String, chapterID: String) {
        guard !text.isEmpty, text.utf8.count <= 8 * 1024 * 1024 else { return }
        let k = key(sourceURL: sourceURL, chapterID: chapterID)
        storeInMemory(k, text)
        let file = directory.appendingPathComponent(k + ".txt")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: file, options: .atomic)
    }

    public func remove(sourceURL: String, chapterID: String) {
        let k = key(sourceURL: sourceURL, chapterID: chapterID)
        lock.lock()
        memory.removeValue(forKey: k)
        order.removeAll { $0 == k }
        lock.unlock()
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(k + ".txt"))
    }

    public func contains(sourceURL: String, chapterID: String) -> Bool {
        let k = key(sourceURL: sourceURL, chapterID: chapterID)
        lock.lock()
        let inMemory = memory[k] != nil
        lock.unlock()
        if inMemory { return true }
        let file = directory.appendingPathComponent(k + ".txt")
        return FileManager.default.fileExists(atPath: file.path)
    }

    public func cachedChapterIDs(sourceURL: String, chapterIDs: [String]) -> Set<String> {
        var result = Set<String>()
        result.reserveCapacity(chapterIDs.count)
        for id in chapterIDs where contains(sourceURL: sourceURL, chapterID: id) {
            result.insert(id)
        }
        return result
    }

    public func cachedCount(sourceURL: String, chapterIDs: [String]) -> Int {
        var count = 0
        for id in chapterIDs where contains(sourceURL: sourceURL, chapterID: id) {
            count += 1
        }
        return count
    }

    public func removeBook(sourceURL: String, chapterIDs: [String]) {
        for id in chapterIDs {
            remove(sourceURL: sourceURL, chapterID: id)
        }
    }

    public func totalSizeBytes() -> Int64 {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for url in urls where url.pathExtension == "txt" {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    public func clearAll() {
        lock.lock()
        memory.removeAll()
        order.removeAll()
        lock.unlock()
        try? FileManager.default.removeItem(at: directory)
    }

    private func storeInMemory(_ key: String, _ text: String) {
        lock.lock()
        defer { lock.unlock() }
        if memory[key] == nil {
            order.append(key)
            if order.count > memoryLimit {
                let evicted = order.removeFirst()
                memory.removeValue(forKey: evicted)
            }
        }
        memory[key] = text
    }
}

public struct SearchCandidate: Identifiable {
    public let source: SourceRecord
    public let book: ReaderBook
    public var id: String { source.sourceURL + "::" + book.id }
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

    public static func groupKey(title: String, author: String) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let a = author.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t + "\n" + a
    }
}

public enum MultiSourceSearch {
    /// Concurrently searches enabled text sources with bounded concurrency.
    public static func run(
        keyword: String,
        sources: [SourceRecord],
        maxConcurrency: Int = 6,
        onBatch: @escaping @Sendable (SourceRecord, [ReaderBook]) async -> Void
    ) async {
        let eligible = sources.filter { $0.isEnabled && $0.isTextSource }
        guard !eligible.isEmpty else { return }
        let limit = max(1, min(maxConcurrency, eligible.count))
        await withTaskGroup(of: (SourceRecord, [ReaderBook]).self) { group in
            var nextIndex = 0
            func enqueue() {
                guard nextIndex < eligible.count, !Task.isCancelled else { return }
                let source = eligible[nextIndex]
                nextIndex += 1
                group.addTask {
                    let reader = BookReader(source: source)
                    let books = (try? await reader.search(keyword, page: 1)) ?? []
                    return (source, books)
                }
            }
            for _ in 0..<limit { enqueue() }
            while let (source, books) = await group.next() {
                if Task.isCancelled { group.cancelAll(); break }
                await onBatch(source, books)
                enqueue()
            }
        }
    }
}
