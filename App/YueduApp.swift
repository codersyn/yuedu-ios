import SwiftUI
import UIKit

enum AppTab: Hashable {
    case bookshelf
    case search
    case sources
}

enum ReadingMode: String, CaseIterable, Identifiable {
    case page, scroll
    var id: String { rawValue }
    var label: String {
        switch self {
        case .page: return "翻页"
        case .scroll: return "滚动"
        }
    }
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case day, sepia, green, night
    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "日间"
        case .sepia: return "护眼"
        case .green: return "豆沙绿"
        case .night: return "夜间"
        }
    }

    var backgroundColor: Color {
        switch self {
        case .day: return Color(red: 0.99, green: 0.99, blue: 0.99)
        case .sepia: return Color(red: 0.96, green: 0.93, blue: 0.85)
        case .green: return Color(red: 0.80, green: 0.91, blue: 0.81)
        case .night: return Color(red: 0.10, green: 0.10, blue: 0.12)
        }
    }

    var uiTextColor: UIColor {
        switch self {
        case .day: return UIColor(red: 0.13, green: 0.13, blue: 0.15, alpha: 1)
        case .sepia: return UIColor(red: 0.24, green: 0.19, blue: 0.13, alpha: 1)
        case .green: return UIColor(red: 0.15, green: 0.22, blue: 0.16, alpha: 1)
        case .night: return UIColor(red: 0.78, green: 0.80, blue: 0.83, alpha: 1)
        }
    }

    var textColor: Color { Color(uiTextColor) }

    var secondaryTextColor: Color {
        switch self {
        case .night: return Color(red: 0.55, green: 0.57, blue: 0.62)
        default: return textColor.opacity(0.6)
        }
    }

    var barColor: Color {
        switch self {
        case .night: return Color(red: 0.15, green: 0.15, blue: 0.18)
        default: return Color(UIColor.systemBackground)
        }
    }

    var colorScheme: ColorScheme? {
        self == .night ? .dark : .light
    }
}

enum ChineseConversionMode: String, CaseIterable, Identifiable {
    case none, t2s, s2t
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "原样"
        case .t2s: return "繁转简"
        case .s2t: return "简转繁"
        }
    }
}

@MainActor
final class ReaderSettings: ObservableObject {
    @Published var readingMode: ReadingMode {
        didSet { UserDefaults.standard.set(readingMode.rawValue, forKey: "reader.mode") }
    }
    @Published var theme: ReaderTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "reader.theme") }
    }
    @Published var fontSize: Double {
        didSet { UserDefaults.standard.set(fontSize, forKey: "reader.fontSize") }
    }
    @Published var lineSpacing: Double {
        didSet { UserDefaults.standard.set(lineSpacing, forKey: "reader.lineSpacing") }
    }
    @Published var horizontalMargin: Double {
        didSet { UserDefaults.standard.set(horizontalMargin, forKey: "reader.margin") }
    }
    @Published var chineseMode: ChineseConversionMode {
        didSet { UserDefaults.standard.set(chineseMode.rawValue, forKey: "reader.chineseMode") }
    }
    /// Number of chapters to pre-cache ahead while reading (0 = off, -1 = entire book).
    @Published var autoCacheCount: Int {
        didSet { UserDefaults.standard.set(autoCacheCount, forKey: "reader.autoCacheCount") }
    }
    /// Automatically pre-cache bookshelf books on add and app launch.
    @Published var autoCacheOnShelf: Bool {
        didSet { UserDefaults.standard.set(autoCacheOnShelf, forKey: "reader.autoCacheOnShelf") }
    }

    init() {
        let defaults = UserDefaults.standard
        readingMode = ReadingMode(rawValue: defaults.string(forKey: "reader.mode") ?? "") ?? .page
        theme = ReaderTheme(rawValue: defaults.string(forKey: "reader.theme") ?? "") ?? .sepia
        let savedFont = defaults.double(forKey: "reader.fontSize")
        fontSize = savedFont > 0 ? savedFont : 19
        let savedSpacing = defaults.double(forKey: "reader.lineSpacing")
        lineSpacing = savedSpacing > 0 ? savedSpacing : 10
        let savedMargin = defaults.double(forKey: "reader.margin")
        horizontalMargin = savedMargin > 0 ? savedMargin : 20
        chineseMode = ChineseConversionMode(rawValue: defaults.string(forKey: "reader.chineseMode") ?? "") ?? .none
        autoCacheCount = (defaults.object(forKey: "reader.autoCacheCount") as? Int) ?? 10
        autoCacheOnShelf = (defaults.object(forKey: "reader.autoCacheOnShelf") as? Bool) ?? true
    }

    func transformText(_ text: String) -> String {
        switch chineseMode {
        case .none: return text
        case .t2s: return (try? ReaderChinese.convert("t2s", text)) ?? text
        case .s2t: return (try? ReaderChinese.convert("s2t", text)) ?? text
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .bookshelf
    @Published var sources: [SourceRecord] = []
    @Published var bookshelf: [SavedBook] = []
    @Published var checkReports: [String: SourceCheckReport] = [:]
    @Published var pendingImportLink: String?
    @Published var showImportSheet = false
    @Published var resumeBook: SavedBook?
    @Published var statusError = ""
    @Published var writable = false

    let settings = ReaderSettings()
    let cacheManager = BookCacheManager()

    private var library: SourceLibrary?
    private var bookshelfStore: BookshelfStore?
    private var lastSessionStore: LastReadingSessionStore?
    private var checkStore: SourceCheckStore?
    private var chapterCache: ChapterCache?
    var chapterCacheInstance: ChapterCache? { chapterCache }
    private var cookieJars: [String: HTTPCookieStorage] = [:]

    init() {
        do {
            let folder = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let library = SourceLibrary(file: folder.appendingPathComponent("sources.json"))
            try library.load()
            self.library = library
            self.sources = library.sources
            self.writable = true

            let shelf = BookshelfStore(file: folder.appendingPathComponent("bookshelf.json"))
            self.bookshelfStore = shelf
            if (try? shelf.load()) != nil {
                self.bookshelf = shelf.books
            }

            let lastStore = LastReadingSessionStore(file: folder.appendingPathComponent("last-reading.json"))
            self.lastSessionStore = lastStore
            if let last = lastStore.load() {
                // Prefer fresher bookshelf copy if it matches, while keeping exact page offset.
                if let shelfBook = shelf.find(id: last.id), shelfBook.lastReadAt > last.lastReadAt {
                    self.resumeBook = shelfBook
                } else {
                    self.resumeBook = last
                }
            }

            self.chapterCache = ChapterCache(directory: folder.appendingPathComponent("chapter-cache", isDirectory: true))

            let checks = SourceCheckStore(file: folder.appendingPathComponent("source-checks.json"))
            self.checkStore = checks
            if (try? checks.load()) != nil {
                self.checkReports = checks.reports
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self?.warmupBookshelfCache()
            }
        } catch {
            statusError = error.localizedDescription
        }
    }

    var enabledTextSources: [SourceRecord] {
        sources.filter { $0.isEnabled && $0.isTextSource }
    }

    func source(forURL url: String) -> SourceRecord? {
        sources.first { $0.sourceURL == url }
    }

    func cookieStorage(for sourceURL: String) -> HTTPCookieStorage {
        if let existing = cookieJars[sourceURL] { return existing }
        let jar = URLSessionConfiguration.ephemeral.httpCookieStorage!
        cookieJars[sourceURL] = jar
        return jar
    }

    func reader(for source: SourceRecord, interaction: ReaderInteraction? = nil) -> BookReader {
        BookReader(source: source, cookieStorage: cookieStorage(for: source.sourceURL), interaction: interaction)
    }

    func openExternalURL(_ url: URL) {
        pendingImportLink = url.absoluteString
        selectedTab = .sources
        showImportSheet = true
    }

    // MARK: - Source Management

    func mergeSources(_ pack: SourcePack) throws {
        guard let library, writable else { throw SourceLibraryError.damagedStore }
        try library.merge(pack)
        sources = library.sources
    }

    func removeSources(_ urls: Set<String>) {
        guard let library, writable else { return }
        do {
            try library.remove(sourceURLs: urls)
            sources = library.sources
        } catch { statusError = error.localizedDescription }
    }

    func setSourceEnabled(_ enabled: Bool, sourceURL: String) {
        setSourcesEnabledBatch([sourceURL: enabled])
    }

    func setSourcesEnabledBatch(_ updates: [String: Bool]) {
        guard let library, writable, !updates.isEmpty else { return }
        do {
            try library.setEnabledBatch(updates)
            sources = library.sources
        } catch { statusError = error.localizedDescription }
    }

    func setAllSourcesEnabled(_ enabled: Bool) {
        let updates = Dictionary(uniqueKeysWithValues: sources.map { ($0.sourceURL, enabled) })
        setSourcesEnabledBatch(updates)
    }

    func clearSources() {
        guard let library, writable else { return }
        do {
            try library.clear()
            sources = library.sources
        } catch { statusError = error.localizedDescription }
    }

    func recordCheck(_ source: SourceRecord, report: SourceCheckReport) {
        do {
            try checkStore?.save(report, source: source)
            checkReports[SourceValidator.storageKey(source)] = report
        } catch { statusError = error.localizedDescription }
    }

    // MARK: - Bookshelf, Last Session & Cache

    func isInBookshelf(title: String, author: String) -> Bool {
        bookshelfStore?.contains(title: title, author: author) ?? false
    }

    func savedBook(title: String, author: String) -> SavedBook? {
        bookshelfStore?.find(title: title, author: author)
    }

    func addToBookshelf(_ book: SavedBook) {
        guard let bookshelfStore else { return }
        do {
            try bookshelfStore.addOrUpdate(book)
            bookshelf = bookshelfStore.books
            if settings.autoCacheOnShelf && settings.autoCacheCount != 0 {
                let targetCount: Int? = settings.autoCacheCount < 0 ? nil : settings.autoCacheCount
                cacheSavedBook(book, count: targetCount, isAuto: true)
            }
        } catch { statusError = error.localizedDescription }
    }

    func removeFromBookshelf(id: String) {
        guard let bookshelfStore else { return }
        do {
            try bookshelfStore.remove(id: id)
            bookshelf = bookshelfStore.books
        } catch { statusError = error.localizedDescription }
    }

    func updateProgress(bookID: String, chapterIndex: Int, chapterTitle: String,
                        pageIndex: Int = 0, charOffset: Int = 0,
                        chapters: [ReaderChapter]? = nil) {
        guard let bookshelfStore else { return }
        try? bookshelfStore.updateProgress(
            id: bookID,
            chapterIndex: chapterIndex,
            chapterTitle: chapterTitle,
            pageIndex: pageIndex,
            charOffset: charOffset,
            chapters: chapters
        )
        bookshelf = bookshelfStore.books
    }

    func saveActiveReadingSession(_ book: SavedBook) {
        lastSessionStore?.save(book)
    }

    func clearActiveReadingSession() {
        lastSessionStore?.clear()
        resumeBook = nil
    }

    @discardableResult
    func switchBookSource(bookID: String, to newBook: ReaderBook, source: SourceRecord, chapters: [ReaderChapter], chapterIndex: Int) -> SavedBook? {
        guard let bookshelfStore else { return nil }
        let updated = try? bookshelfStore.switchSource(bookID: bookID, to: newBook, source: source, chapters: chapters, chapterIndex: chapterIndex)
        bookshelf = bookshelfStore.books
        return updated
    }

    func cachedChapter(sourceURL: String, chapterID: String) -> String? {
        chapterCache?.read(sourceURL: sourceURL, chapterID: chapterID)
    }

    func cacheChapter(_ text: String, sourceURL: String, chapterID: String) {
        chapterCache?.write(text, sourceURL: sourceURL, chapterID: chapterID)
        cacheManager.bumpRevision()
    }

    func isChapterCached(sourceURL: String, chapterID: String) -> Bool {
        chapterCache?.contains(sourceURL: sourceURL, chapterID: chapterID) ?? false
    }

    func cachedCount(for book: SavedBook) -> Int {
        guard let chapterCache else { return 0 }
        let ids = book.chapters.filter { !$0.isVolume }.map(\.id)
        return chapterCache.cachedCount(sourceURL: book.sourceURL, chapterIDs: ids)
    }

    func cachedChapterIDs(sourceURL: String, chapters: [ReaderChapter]) -> Set<String> {
        guard let chapterCache else { return [] }
        let ids = chapters.filter { !$0.isVolume }.map(\.id)
        return chapterCache.cachedChapterIDs(sourceURL: sourceURL, chapterIDs: ids)
    }

    func cacheSizeDescription() -> String {
        let bytes = chapterCache?.totalSizeBytes() ?? 0
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    func removeCachedChapter(sourceURL: String, chapterID: String) {
        chapterCache?.remove(sourceURL: sourceURL, chapterID: chapterID)
        cacheManager.bumpRevision()
    }

    func removeCachedBook(bookID: String? = nil, sourceURL: String, chapters: [ReaderChapter]) {
        if let bookID {
            cacheManager.cancel(bookID: bookID)
        }
        let ids = chapters.filter { !$0.isVolume }.map(\.id)
        chapterCache?.removeBook(sourceURL: sourceURL, chapterIDs: ids)
        cacheManager.bumpRevision()
    }

    func clearChapterCache() {
        cacheManager.cancelAll()
        chapterCache?.clearAll()
        cacheManager.bumpRevision()
    }

    func cacheBook(
        bookID: String,
        title: String,
        source: SourceRecord,
        chapters: [ReaderChapter],
        startIndex: Int,
        count: Int?,
        isAuto: Bool
    ) {
        guard let chapterCache else { return }
        cacheManager.startCaching(
            bookID: bookID,
            title: title,
            source: source,
            chapters: chapters,
            startIndex: startIndex,
            count: count,
            isAuto: isAuto,
            readerFactory: { [weak self, source] in
                guard let self else { return BookReader(source: source) }
                return self.reader(for: source, interaction: nil)
            },
            cache: chapterCache
        )
    }

    func cacheSavedBook(_ saved: SavedBook, count: Int?, isAuto: Bool) {
        cacheManager.startShelfBatch(books: [saved], state: self, countPerBook: count, isAuto: isAuto)
    }

    func cacheAllBookshelfBooks(countPerBook: Int?, isAuto: Bool) {
        cacheManager.startShelfBatch(books: bookshelf, state: self, countPerBook: countPerBook, isAuto: isAuto)
    }

    func warmupBookshelfCache() {
        guard settings.autoCacheOnShelf, settings.autoCacheCount != 0, !bookshelf.isEmpty else { return }
        let count = settings.autoCacheCount < 0 ? 50 : settings.autoCacheCount
        let recent = Array(bookshelf.prefix(3))
        cacheManager.startShelfBatch(books: recent, state: self, countPerBook: count, isAuto: true)
    }
}

@main
struct YueduApp: App {
    @StateObject private var state = AppState()
    var body: some Scene {
        WindowGroup {
            MainTabView(state: state)
                .onOpenURL { state.openExternalURL($0) }
        }
    }
}

@MainActor
struct MainTabView: View {
    @ObservedObject var state: AppState
    var body: some View {
        TabView(selection: $state.selectedTab) {
            BookshelfView(state: state)
                .tabItem { Label("书架", systemImage: "books.vertical") }
                .tag(AppTab.bookshelf)
            DiscoverSearchView(state: state)
                .tabItem { Label("搜书", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            SourceManagerView(state: state)
                .tabItem { Label("书源", systemImage: "tray.full") }
                .tag(AppTab.sources)
        }
        .fullScreenCover(item: $state.resumeBook) { saved in
            ChapterReaderView(state: state, savedBook: saved)
        }
    }
}

struct BookCoverView: View {
    let url: URL?
    let title: String
    var width: CGFloat = 56
    var height: CGFloat = 78

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    private var placeholder: some View {
        let palette: [Color] = [
            Color(red: 0.24, green: 0.36, blue: 0.48),
            Color(red: 0.39, green: 0.32, blue: 0.45),
            Color(red: 0.25, green: 0.42, blue: 0.36),
            Color(red: 0.48, green: 0.33, blue: 0.26),
            Color(red: 0.32, green: 0.37, blue: 0.44)
        ]
        let hash = abs(title.hashValue)
        let color = palette[hash % palette.count]
        return ZStack {
            LinearGradient(colors: [color, color.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(title.prefix(6)))
                .font(.system(size: max(10, width * 0.2), weight: .semibold, design: .serif))
                .foregroundColor(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .padding(4)
                .lineLimit(3)
        }
    }
}
