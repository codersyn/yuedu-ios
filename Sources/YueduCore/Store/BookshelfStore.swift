import Foundation
import CryptoKit
import LegadoImport
import LegadoReader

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
        self.baseURL = chapter.canonicalBaseURL
        self.template = chapter.canonicalTemplate
        self.isVolume = chapter.isVolume
        self.isVip = chapter.isVip
        self.isPay = chapter.isPay
        self.updateTime = chapter.updateTime
        self.index = chapter.index
    }

    public func toReaderChapter(book: ReaderBook, nextChapter: SavedChapter? = nil) -> ReaderChapter? {
        ReaderChapter.restored(
            id: id,
            title: title,
            url: url,
            baseURL: baseURL,
            template: template,
            isVolume: isVolume,
            isVip: isVip,
            isPay: isPay,
            updateTime: updateTime,
            index: index,
            book: book,
            nextURL: nextChapter?.url,
            nextBaseURL: nextChapter?.baseURL,
            nextTemplate: nextChapter?.template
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
        let template = book.canonicalURL
        let base = book.canonicalBaseURL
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
        ReaderBook.restored(
            title: title,
            author: author,
            bookURL: bookURL,
            bookBaseURL: bookBaseURL,
            coverURL: coverURL.flatMap(URL.init(string:)),
            intro: intro,
            kind: kind,
            lastChapter: lastChapter,
            wordCount: wordCount,
            sourceName: sourceName,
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
