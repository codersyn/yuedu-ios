import SwiftUI
import UIKit
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
final class ChapterReaderViewModel: ObservableObject {
    let state: AppState
    let settings: ReaderSettings
    let cacheManager: BookCacheManager

    @Published var source: SourceRecord?
    @Published var sourceURL: String
    @Published var book: ReaderBook?
    @Published var allChapters: [ReaderChapter]
    @Published var readableChapters: [ReaderChapter]
    @Published var currentIndex: Int
    @Published var savedBookID: String?
    @Published var bookTitle: String
    @Published var bookAuthor: String

    @Published var contentText = ""
    @Published var loading = true
    @Published var loadingTOC = false
    @Published var error = ""
    @Published var sliderValue: Double

    @Published var pages: [ChapterPage] = []
    @Published var formattedParagraphs: [String] = []
    @Published var currentPageIndex: Int
    @Published var targetCharOffset: Int
    @Published var openAtLastPage = false
    @Published var lastLayoutSize: CGSize = .zero
    var pendingAutoReadAloud = false

    init(
        state: AppState,
        source: SourceRecord,
        book: ReaderBook,
        chapters: [ReaderChapter],
        initialIndex: Int,
        initialPageIndex: Int = 0,
        initialCharOffset: Int = 0
    ) {
        self.state = state
        self.settings = state.settings
        self.cacheManager = state.cacheManager
        self.source = source
        self.sourceURL = source.sourceURL
        self.book = book
        self.allChapters = chapters
        let readable = chapters.filter { !$0.isVolume }
        self.readableChapters = readable
        let clamped = readable.isEmpty ? 0 : min(max(0, initialIndex), readable.count - 1)
        self.currentIndex = clamped
        self.sliderValue = Double(clamped)
        self.savedBookID = state.savedBook(title: book.title, author: book.author)?.id
        self.bookTitle = book.title
        self.bookAuthor = book.author
        self.currentPageIndex = max(0, initialPageIndex)
        self.targetCharOffset = max(0, initialCharOffset)
    }

    init(state: AppState, savedBook: SavedBook) {
        self.state = state
        self.settings = state.settings
        self.cacheManager = state.cacheManager
        let resolvedSource = state.source(forURL: savedBook.sourceURL)
        let cookies = state.cookieStorage(for: savedBook.sourceURL)
        let resolvedBook = savedBook.toReaderBook(cookies: cookies)
        let restoredChapters = savedBook.toReaderChapters(cookies: cookies)
        let readable = restoredChapters.filter { !$0.isVolume }
        let clamped = readable.isEmpty ? 0 : min(max(0, savedBook.currentChapterIndex), readable.count - 1)
        self.source = resolvedSource
        self.sourceURL = savedBook.sourceURL
        self.book = resolvedBook
        self.allChapters = restoredChapters
        self.readableChapters = readable
        self.currentIndex = clamped
        self.sliderValue = Double(clamped)
        self.savedBookID = state.savedBook(title: savedBook.title, author: savedBook.author)?.id
        self.bookTitle = savedBook.title
        self.bookAuthor = savedBook.author
        self.currentPageIndex = max(0, savedBook.currentPageIndex)
        self.targetCharOffset = max(0, savedBook.currentCharOffset)
    }

    var effectiveBookID: String {
        if let savedBookID { return savedBookID }
        if let book {
            return SavedBook.makeID(sourceURL: sourceURL, bookURL: book.canonicalURL)
        }
        return sourceURL
    }

    var currentChapter: ReaderChapter? {
        guard readableChapters.indices.contains(currentIndex) else { return nil }
        return readableChapters[currentIndex]
    }

    var displayedText: String {
        settings.transformText(contentText)
    }

    var displayedChapterTitle: String {
        settings.transformText(currentChapter?.title ?? "")
    }

    var layoutFingerprint: String {
        "\(settings.readingMode.rawValue)-\(Int(lastLayoutSize.width))x\(Int(lastLayoutSize.height))-\(settings.fontSize)-\(settings.lineSpacing)-\(settings.horizontalMargin)-\(settings.readerThemeFingerprint)-\(settings.chineseMode.rawValue)"
    }

    var bookProgressText: String {
        guard !readableChapters.isEmpty else { return "" }
        let pageFraction = pages.isEmpty ? 0 : Double(currentPageIndex + 1) / Double(pages.count)
        let value = (Double(currentIndex) + pageFraction) / Double(readableChapters.count) * 100
        return String(format: "%.1f%%", min(100, max(0, value)))
    }

    func updateLayoutSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if abs(size.width - lastLayoutSize.width) > 1 || abs(size.height - lastLayoutSize.height) > 1 {
            lastLayoutSize = size
        }
    }

    func turnToNextPage() {
        if currentPageIndex + 1 < pages.count {
            currentPageIndex += 1
            targetCharOffset = pages[currentPageIndex].charOffset
            persistCurrentPosition()
        } else if currentIndex + 1 < readableChapters.count {
            openAtLastPage = false
            currentPageIndex = 0
            targetCharOffset = 0
            currentIndex += 1
        }
    }

    func turnToPreviousPage() {
        if currentPageIndex > 0 {
            currentPageIndex -= 1
            targetCharOffset = pages[currentPageIndex].charOffset
            persistCurrentPosition()
        } else if currentIndex > 0 {
            openAtLastPage = true
            currentIndex -= 1
        }
    }

    func selectChapter(at index: Int) {
        openAtLastPage = false
        currentPageIndex = 0
        targetCharOffset = 0
        currentIndex = index
    }

    func stepChapter(by delta: Int) {
        let next = currentIndex + delta
        guard readableChapters.indices.contains(next) else { return }
        selectChapter(at: next)
    }

    func commitSliderSelection() {
        let target = Int(sliderValue.rounded())
        if target != currentIndex {
            selectChapter(at: target)
        }
    }

    func addToBookshelf() {
        guard savedBookID == nil, let source, let book else { return }
        let saved = SavedBook(
            book: book,
            source: source,
            chapters: allChapters,
            currentIndex: currentIndex,
            pageIndex: currentPageIndex,
            charOffset: targetCharOffset
        )
        state.addToBookshelf(saved)
        savedBookID = saved.id
    }

    func repaginate(preserveOffset: Bool, startAtLastPage: Bool) {
        formattedParagraphs = contentText.isEmpty
            ? []
            : ChapterTextFormatter.paragraphs(body: displayedText, title: displayedChapterTitle)
        guard settings.readingMode == .page,
              lastLayoutSize.width > 0, lastLayoutSize.height > 0,
              !contentText.isEmpty else {
            if contentText.isEmpty { pages = [] }
            return
        }
        let anchorOffset: Int
        if preserveOffset {
            anchorOffset = pages.indices.contains(currentPageIndex) ? pages[currentPageIndex].charOffset : targetCharOffset
        } else {
            anchorOffset = targetCharOffset
        }

        let built = ChapterPaginator.paginate(
            title: displayedChapterTitle,
            paragraphs: formattedParagraphs,
            size: lastLayoutSize,
            fontSize: settings.fontSize,
            lineSpacing: settings.lineSpacing,
            textColor: settings.readerUITextColor,
            typography: settings.typographyConfig
        )
        pages = built
        if startAtLastPage {
            currentPageIndex = max(0, built.count - 1)
        } else if anchorOffset > 0 {
            currentPageIndex = ChapterPaginator.pageIndex(forCharOffset: anchorOffset, in: built)
        } else {
            currentPageIndex = min(max(0, currentPageIndex), max(0, built.count - 1))
        }
        if built.indices.contains(currentPageIndex) {
            targetCharOffset = built[currentPageIndex].charOffset
        }
        persistCurrentPosition()
    }

    func persistCurrentPosition() {
        guard let chapter = currentChapter else { return }
        let charOffset = pages.indices.contains(currentPageIndex) ? pages[currentPageIndex].charOffset : targetCharOffset
        if let savedBookID {
            state.updateProgress(
                bookID: savedBookID,
                chapterIndex: currentIndex,
                chapterTitle: chapter.title,
                pageIndex: currentPageIndex,
                charOffset: charOffset
            )
        }
        if let source, let book {
            let snapshot = SavedBook(
                book: book,
                source: source,
                chapters: allChapters,
                currentIndex: currentIndex,
                pageIndex: currentPageIndex,
                charOffset: charOffset
            )
            state.saveActiveReadingSession(snapshot)
        }
    }

    func loadTOCAndOpen(interaction: ReaderInteraction) async {
        guard let source, let book else {
            error = "书源已被删除，请点右上角「换源」继续阅读。"
            loading = false
            return
        }
        loadingTOC = true
        loading = true
        error = ""
        do {
            let reader = state.reader(for: source, interaction: interaction)
            let fetched = try await reader.chapters(book, refresh: false)
            guard !Task.isCancelled else { return }
            allChapters = fetched
            readableChapters = fetched.filter { !$0.isVolume }
            if !readableChapters.isEmpty {
                currentIndex = min(max(0, currentIndex), readableChapters.count - 1)
                sliderValue = Double(currentIndex)
            }
            loadingTOC = false
            await loadCurrentChapter(bypassCache: false, preserveSavedPage: true, interaction: interaction)
        } catch {
            guard !Task.isCancelled else { return }
            self.error = ReaderFailure.message(error)
            loadingTOC = false
            loading = false
        }
    }

    func refreshTOC(interaction: ReaderInteraction) async {
        guard let source, let book else { return }
        let oldTitle = currentChapter?.title ?? ""
        do {
            let reader = state.reader(for: source, interaction: interaction)
            let fetched = try await reader.chapters(book, refresh: true)
            guard !Task.isCancelled else { return }
            allChapters = fetched
            readableChapters = fetched.filter { !$0.isVolume }
            let matched = BookshelfStore.matchChapterIndex(oldTitle: oldTitle, oldIndex: currentIndex, in: readableChapters)
            currentIndex = matched
            if let savedBookID, let chapter = currentChapter {
                state.updateProgress(
                    bookID: savedBookID,
                    chapterIndex: matched,
                    chapterTitle: chapter.title,
                    pageIndex: currentPageIndex,
                    charOffset: targetCharOffset,
                    chapters: fetched
                )
            }
        } catch {
            self.error = ReaderFailure.message(error)
        }
    }

    func loadCurrentChapter(
        bypassCache: Bool,
        preserveSavedPage: Bool,
        startAtLastPage: Bool = false,
        interaction: ReaderInteraction
    ) async {
        guard let chapter = currentChapter else {
            if source == nil { error = "当前书源已被移除，且暂无章节信息。" }
            loading = false
            return
        }
        error = ""
        let requestedIndex = currentIndex

        if !preserveSavedPage && !startAtLastPage {
            currentPageIndex = 0
            targetCharOffset = 0
        }

        if !bypassCache, let cached = state.cachedChapter(sourceURL: sourceURL, chapterID: chapter.id) {
            contentText = cached
            loading = false
            repaginate(preserveOffset: false, startAtLastPage: startAtLastPage)
            persistCurrentPosition()
            preloadAhead(after: requestedIndex)
            triggerPendingReadAloudIfNeeded()
            return
        }

        guard let source else {
            pendingAutoReadAloud = false
            error = "当前书源已被移除，且本章尚未缓存，请点「换源」。"
            loading = false
            return
        }

        loading = true
        contentText = ""
        pages = []
        do {
            let reader = state.reader(for: source, interaction: interaction)
            let text = try await reader.content(chapter)
            guard !Task.isCancelled, requestedIndex == currentIndex else { return }
            contentText = text
            state.cacheChapter(text, sourceURL: source.sourceURL, chapterID: chapter.id)
            loading = false
            repaginate(preserveOffset: false, startAtLastPage: startAtLastPage)
            persistCurrentPosition()
            preloadAhead(after: requestedIndex)
            triggerPendingReadAloudIfNeeded()
        } catch {
            guard !Task.isCancelled, requestedIndex == currentIndex else { return }
            pendingAutoReadAloud = false
            self.error = ReaderFailure.message(error)
            loading = false
        }
    }

    func startReadAloudFromCurrentChapter() {
        let speechText = displayedChapterTitle.isEmpty ? displayedText : "\(displayedChapterTitle)\n\(displayedText)"
        guard !speechText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if loading || loadingTOC {
                pendingAutoReadAloud = true
            }
            return
        }
        pendingAutoReadAloud = false
        state.readAloud.startChapter(
            bookTitle: bookTitle,
            chapterTitle: displayedChapterTitle,
            text: speechText,
            availableEngines: state.httpTTSEngines
        )
    }

    private func triggerPendingReadAloudIfNeeded() {
        guard pendingAutoReadAloud else { return }
        pendingAutoReadAloud = false
        startReadAloudFromCurrentChapter()
    }

    func preloadAhead(after index: Int) {
        guard let source, settings.autoCacheCount != 0 else { return }
        let nextIndex = index + 1
        guard readableChapters.indices.contains(nextIndex) else { return }
        let count: Int? = settings.autoCacheCount < 0 ? nil : settings.autoCacheCount
        state.cacheBook(
            bookID: effectiveBookID,
            title: bookTitle,
            source: source,
            chapters: allChapters,
            startIndex: nextIndex,
            count: count,
            isAuto: true
        )
    }

    func applySwitchedSource(_ candidate: SearchCandidate, interaction: ReaderInteraction) async {
        let oldTitle = currentChapter?.title ?? ""
        let oldIndex = currentIndex
        loading = true
        loadingTOC = true
        error = ""
        do {
            let reader = state.reader(for: candidate.source, interaction: interaction)
            let fetched = try await reader.chapters(candidate.book, refresh: false)
            let readable = fetched.filter { !$0.isVolume }
            let matched = BookshelfStore.matchChapterIndex(oldTitle: oldTitle, oldIndex: oldIndex, in: readable)
            source = candidate.source
            sourceURL = candidate.source.sourceURL
            book = candidate.book
            allChapters = fetched
            readableChapters = readable
            currentPageIndex = 0
            targetCharOffset = 0
            currentIndex = matched
            sliderValue = Double(matched)
            if let existingID = savedBookID {
                if let updated = state.switchBookSource(
                    bookID: existingID,
                    to: candidate.book,
                    source: candidate.source,
                    chapters: fetched,
                    chapterIndex: matched
                ) {
                    savedBookID = updated.id
                }
            }
            loadingTOC = false
            await loadCurrentChapter(bypassCache: false, preserveSavedPage: false, interaction: interaction)
        } catch {
            loadingTOC = false
            loading = false
            self.error = "换源失败：" + ReaderFailure.message(error)
        }
    }
}
