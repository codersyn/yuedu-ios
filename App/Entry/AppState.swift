import Foundation
import SwiftUI
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .bookshelf
    @Published var sources: [SourceRecord] = []
    @Published var bookshelf: [SavedBook] = []
    @Published var checkReports: [String: SourceCheckReport] = [:]
    @Published var pendingImportLink: String?
    @Published var showImportSheet = false
    @Published var sourceImportNotice = ""
    @Published var customThemes: [LegadoThemeRecord] = []
    @Published var showThemeManager = false
    @Published var pendingThemeImportLink: String?
    @Published var showThemeImportSheet = false
    @Published var themeImportNotice = ""
    @Published var httpTTSEngines: [HttpTTSRecord] = []
    @Published var showTTSManager = false
    @Published var pendingTTSImportLink: String?
    @Published var showTTSImportSheet = false
    @Published var ttsImportNotice = ""
    @Published var customReadConfigs: [ReadConfigRecord] = []
    @Published var showReadConfigManager = false
    @Published var pendingReadConfigImportLink: String?
    @Published var showReadConfigImportSheet = false
    @Published var readConfigImportNotice = ""
    @Published var resumeBook: SavedBook?
    @Published var statusError = ""
    @Published var writable = false

    let settings = ReaderSettings()
    let cacheManager = BookCacheManager()
    let readAloud = ReadAloudController()

    private var library: SourceLibrary?
    private var themeLibrary: ThemeLibrary?
    private var httpTTSLibrary: HttpTTSLibrary?
    private var readConfigLibrary: ReadConfigLibrary?
    private var bookshelfStore: BookshelfStore?
    private var lastSessionStore: LastReadingSessionStore?
    private var checkStore: SourceCheckStore?
    private var chapterCache: ChapterCache?
    var chapterCacheInstance: ChapterCache? { chapterCache }
    private var cookieJars: [String: HTTPCookieStorage] = [:]
    private var knownBookCandidates: [String: [SearchCandidate]] = [:]
    private var knownAuthorSourceURLs: [String: Set<String>] = [:]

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

            let themes = ThemeLibrary(file: folder.appendingPathComponent("themes.json"))
            self.themeLibrary = themes
            if (try? themes.load()) != nil {
                self.customThemes = themes.themes
            }

            let tts = HttpTTSLibrary(file: folder.appendingPathComponent("http_tts.json"))
            self.httpTTSLibrary = tts
            if (try? tts.load()) != nil {
                self.httpTTSEngines = tts.engines
            }

            let readConfigs = ReadConfigLibrary(file: folder.appendingPathComponent("read_configs.json"))
            self.readConfigLibrary = readConfigs
            if (try? readConfigs.load()) != nil {
                self.customReadConfigs = readConfigs.configs
            }

            self.settings.syncThemeRuntime(allThemes: self.allThemes, allReadConfigs: self.allReadConfigs)
            self.readAloud.updateAvailableEngines(self.httpTTSEngines)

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

    var allThemes: [LegadoThemeRecord] {
        LegadoThemeRecord.builtInPresets + customThemes
    }

    var allReadConfigs: [ReadConfigRecord] {
        ReadConfigRecord.builtInPresets + customReadConfigs
    }

    func applyAppTheme(_ id: String, syncReader: Bool = false) {
        settings.appThemeID = id
        if syncReader {
            settings.readerLegadoThemeID = id
            settings.useReadConfigColors = false
        }
        settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
    }

    func applyReaderLegadoTheme(_ id: String) {
        settings.readerLegadoThemeID = id
        settings.useReadConfigColors = false
        settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
    }

    func applyReaderPaperTheme(_ theme: ReaderTheme) {
        settings.theme = theme
        settings.readerLegadoThemeID = ""
        settings.useReadConfigColors = false
        settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
    }

    func applyReadConfig(_ id: String, applyColors: Bool = true) {
        guard let config = allReadConfigs.first(where: { $0.id == id }) else { return }
        settings.applyReadConfig(config, applyColors: applyColors, allThemes: allThemes, allReadConfigs: allReadConfigs)
    }

    func resetReadConfigDefaults() {
        settings.resetTypographyDefaults(allThemes: allThemes, allReadConfigs: allReadConfigs)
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

    func existingCookieStorages(for sources: [SourceRecord]) -> [String: HTTPCookieStorage] {
        var result: [String: HTTPCookieStorage] = [:]
        for source in sources {
            if let existing = cookieJars[source.sourceURL] {
                result[source.sourceURL] = existing
            }
        }
        return result
    }

    func recordAggregatedBooks(_ books: [AggregatedBook]) {
        for book in books {
            recordBookCandidates(title: book.title, author: book.author, candidates: book.candidates)
        }
    }

    func recordBookCandidates(title: String, author: String, candidates: [SearchCandidate]) {
        guard !candidates.isEmpty else { return }
        let key = AggregatedBook.groupKey(title: title, author: author)
        var merged = knownBookCandidates[key] ?? []
        var existingURLs = Set(merged.map(\.source.sourceURL))
        for candidate in candidates where existingURLs.insert(candidate.source.sourceURL).inserted {
            merged.append(candidate)
        }
        knownBookCandidates[key] = merged

        var authorKeys = Set<String>()
        let baseAuthor = AggregatedBook.normalizeAuthor(author)
        if !baseAuthor.isEmpty { authorKeys.insert(baseAuthor) }
        for candidate in candidates {
            let candidateAuthor = AggregatedBook.normalizeAuthor(candidate.book.author)
            if !candidateAuthor.isEmpty { authorKeys.insert(candidateAuthor) }
        }
        for authorKey in authorKeys {
            var urls = knownAuthorSourceURLs[authorKey] ?? []
            for candidate in candidates {
                urls.insert(candidate.source.sourceURL)
            }
            knownAuthorSourceURLs[authorKey] = urls
        }
    }

    func cachedCandidates(title: String, author: String) -> [SearchCandidate] {
        let normTitle = AggregatedBook.normalizeTitle(title)
        guard !normTitle.isEmpty else { return [] }
        let normAuthor = AggregatedBook.normalizeAuthor(author)
        var combined = knownBookCandidates["\(normTitle)\n\(normAuthor)"] ?? []
        if !normAuthor.isEmpty, let emptyAuthorBucket = knownBookCandidates["\(normTitle)\n"] {
            combined.append(contentsOf: emptyAuthorBucket)
        }
        return MultiSourceSearch.filterMatchingCandidates(
            combined,
            title: title,
            author: author,
            reports: checkReports
        )
    }

    func authorRelatedSourceURLs(for author: String) -> Set<String> {
        let normAuthor = AggregatedBook.normalizeAuthor(author)
        guard !normAuthor.isEmpty else { return [] }
        var urls = knownAuthorSourceURLs[normAuthor] ?? []
        for saved in bookshelf where AggregatedBook.normalizeAuthor(saved.author) == normAuthor {
            urls.insert(saved.sourceURL)
        }
        return urls
    }

    func reader(for source: SourceRecord, interaction: ReaderInteraction? = nil) -> BookReader {
        BookReader(source: source, cookieStorage: cookieStorage(for: source.sourceURL), interaction: interaction)
    }

    static func readBoundedSourceData(from url: URL) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size > SourcePack.maximumBytes {
            throw SourceImportError.tooLarge
        }
        let data = try Data(contentsOf: url)
        guard data.count <= SourcePack.maximumBytes else {
            throw SourceImportError.tooLarge
        }
        return data
    }

    func openExternalURL(_ url: URL) {
        if url.isFileURL {
            do {
                let data = try Self.readBoundedSourceData(from: url)
                let detected = Self.detectLocalJSONImportKind(data)
                switch detected {
                case .theme:
                    let pack = try ThemePack.decode(data)
                    try mergeThemes(pack)
                    showThemeManager = true
                    themeImportNotice = "已导入 \(pack.themes.count) 套主题。"
                case .httpTTS:
                    let pack = try HttpTTSPack.decode(data)
                    try mergeHttpTTS(pack)
                    showTTSManager = true
                    ttsImportNotice = "已导入 \(pack.engines.count) 个在线朗读引擎。"
                case .readConfig:
                    let pack = try ReadConfigPack.decode(data)
                    try mergeReadConfigs(pack)
                    if let first = pack.configs.first {
                        applyReadConfig(first.id, applyColors: true)
                    }
                    showReadConfigManager = true
                    readConfigImportNotice = "已导入 \(pack.configs.count) 套阅读排版。"
                case .bookSource:
                    let pack = try SourcePack.decode(data)
                    try mergeSources(pack)
                    selectedTab = .sources
                    sourceImportNotice = "已导入 \(pack.sources.count) 条书源（总计 \(sources.count) 条）。"
                }
            } catch {
                selectedTab = .sources
                sourceImportNotice = "导入失败：" + error.localizedDescription
            }
            return
        }
        if let deep = SourceLink.detectDeepLink(url.absoluteString) {
            switch deep.kind {
            case .bookSource:
                pendingImportLink = url.absoluteString
                selectedTab = .sources
                showImportSheet = true
            case .theme:
                pendingThemeImportLink = url.absoluteString
                showThemeManager = true
                showThemeImportSheet = true
            case .httpTTS:
                pendingTTSImportLink = url.absoluteString
                showTTSManager = true
                showTTSImportSheet = true
            case .readConfig:
                pendingReadConfigImportLink = url.absoluteString
                showReadConfigManager = true
                showReadConfigImportSheet = true
            }
            return
        }
        pendingImportLink = url.absoluteString
        selectedTab = .sources
        showImportSheet = true
    }

    private static func detectLocalJSONImportKind(_ data: Data) -> LegadoImportKind {
        if ZipReader.isZip(data) {
            return .readConfig
        }
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return .bookSource
        }
        let sample: [String: Any]?
        if let dict = root as? [String: Any] {
            if dict["bookSources"] != nil || dict["bookSourceUrl"] != nil { return .bookSource }
            sample = dict
        } else if let array = root as? [Any] {
            sample = array.compactMap { $0 as? [String: Any] }.first
        } else {
            sample = nil
        }
        guard let sample else { return .bookSource }
        if sample["bookSourceUrl"] != nil { return .bookSource }
        if sample["themeName"] != nil, sample["backgroundColor"] != nil { return .theme }
        if sample["url"] != nil, sample["name"] != nil { return .httpTTS }
        if sample["name"] != nil,
           (sample["lineSpacingExtra"] != nil || sample["paragraphIndent"] != nil || sample["paragraphSpacing"] != nil) {
            return .readConfig
        }
        return .bookSource
    }

    // MARK: - Theme, ReadConfig & HttpTTS Management

    func mergeThemes(_ pack: ThemePack) throws {
        guard let themeLibrary, writable else { throw SourceLibraryError.damagedStore }
        try themeLibrary.merge(pack)
        customThemes = themeLibrary.themes
        settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
    }

    func removeThemes(_ ids: Set<String>) {
        guard let themeLibrary, writable else { return }
        do {
            try themeLibrary.remove(ids: ids)
            customThemes = themeLibrary.themes
            settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
        } catch { statusError = error.localizedDescription }
    }

    func clearThemes() {
        guard let themeLibrary, writable else { return }
        do {
            try themeLibrary.clear()
            customThemes = themeLibrary.themes
            settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
        } catch { statusError = error.localizedDescription }
    }

    func mergeReadConfigs(_ pack: ReadConfigPack) throws {
        guard let readConfigLibrary, writable else { throw SourceLibraryError.damagedStore }
        try readConfigLibrary.merge(pack)
        customReadConfigs = readConfigLibrary.configs
        settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
    }

    func removeReadConfigs(_ ids: Set<String>) {
        guard let readConfigLibrary, writable else { return }
        do {
            try readConfigLibrary.remove(ids: ids)
            customReadConfigs = readConfigLibrary.configs
            settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
        } catch { statusError = error.localizedDescription }
    }

    func clearReadConfigs() {
        guard let readConfigLibrary, writable else { return }
        do {
            try readConfigLibrary.clear()
            customReadConfigs = readConfigLibrary.configs
            settings.syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
        } catch { statusError = error.localizedDescription }
    }

    func mergeHttpTTS(_ pack: HttpTTSPack) throws {
        guard let httpTTSLibrary, writable else { throw SourceLibraryError.damagedStore }
        try httpTTSLibrary.merge(pack)
        httpTTSEngines = httpTTSLibrary.engines
        readAloud.updateAvailableEngines(httpTTSEngines)
    }

    func removeHttpTTS(_ ids: Set<String>) {
        guard let httpTTSLibrary, writable else { return }
        do {
            try httpTTSLibrary.remove(ids: ids)
            httpTTSEngines = httpTTSLibrary.engines
            if !httpTTSEngines.contains(where: { $0.id == readAloud.selectedEngineID }) {
                readAloud.selectedEngineID = ReadAloudController.systemEngineID
            }
            readAloud.updateAvailableEngines(httpTTSEngines)
        } catch { statusError = error.localizedDescription }
    }

    func clearHttpTTS() {
        guard let httpTTSLibrary, writable else { return }
        do {
            try httpTTSLibrary.clear()
            httpTTSEngines = httpTTSLibrary.engines
            readAloud.selectedEngineID = ReadAloudController.systemEngineID
            readAloud.updateAvailableEngines(httpTTSEngines)
        } catch { statusError = error.localizedDescription }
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
        recordChecksBatch([(source, report)])
    }

    func recordChecksBatch(_ entries: [(SourceRecord, SourceCheckReport)]) {
        guard !entries.isEmpty else { return }
        do {
            try checkStore?.saveBatch(entries)
            for (source, report) in entries {
                checkReports[SourceValidator.storageKey(source)] = report
            }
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

    func updateProgress(
        bookID: String,
        chapterIndex: Int,
        chapterTitle: String,
        pageIndex: Int = 0,
        charOffset: Int = 0,
        chapters: [ReaderChapter]? = nil
    ) {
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

    private func makeShelfCacheContext() -> ShelfCacheContext? {
        guard let chapterCache else { return nil }
        return ShelfCacheContext(
            cache: chapterCache,
            sourceForURL: { [weak self] url in self?.source(forURL: url) },
            cookieStorageForURL: { [weak self] url in
                self?.cookieStorage(for: url) ?? URLSessionConfiguration.ephemeral.httpCookieStorage!
            },
            readerFactory: { [weak self] source in
                self?.reader(for: source, interaction: nil) ?? BookReader(source: source)
            },
            onChaptersFetched: { [weak self] saved, fetched in
                self?.updateProgress(
                    bookID: saved.id,
                    chapterIndex: saved.currentChapterIndex,
                    chapterTitle: saved.currentChapterTitle,
                    pageIndex: saved.currentPageIndex,
                    charOffset: saved.currentCharOffset,
                    chapters: fetched
                )
            }
        )
    }

    func cacheSavedBook(_ saved: SavedBook, count: Int?, isAuto: Bool) {
        guard let context = makeShelfCacheContext() else { return }
        cacheManager.startShelfBatch(books: [saved], context: context, countPerBook: count, isAuto: isAuto)
    }

    func cacheAllBookshelfBooks(countPerBook: Int?, isAuto: Bool) {
        guard let context = makeShelfCacheContext() else { return }
        cacheManager.startShelfBatch(books: bookshelf, context: context, countPerBook: countPerBook, isAuto: isAuto)
    }

    func warmupBookshelfCache() {
        guard settings.autoCacheOnShelf, settings.autoCacheCount != 0, !bookshelf.isEmpty else { return }
        guard let context = makeShelfCacheContext() else { return }
        let count = settings.autoCacheCount < 0 ? 50 : settings.autoCacheCount
        let recent = Array(bookshelf.prefix(3))
        cacheManager.startShelfBatch(books: recent, context: context, countPerBook: count, isAuto: true)
    }
}
