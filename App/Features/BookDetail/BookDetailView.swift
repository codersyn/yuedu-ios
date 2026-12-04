import SwiftUI
import UIKit
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct BookDetailView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var cacheManager: BookCacheManager
    @State private var source: SourceRecord
    @State private var book: ReaderBook
    let alternateCandidates: [SearchCandidate]

    init(state: AppState, source: SourceRecord, book: ReaderBook, alternateCandidates: [SearchCandidate] = []) {
        self.state = state
        self._cacheManager = ObservedObject(wrappedValue: state.cacheManager)
        self._source = State(initialValue: source)
        self._book = State(initialValue: book)
        self.alternateCandidates = alternateCandidates
    }

    @State private var details: ReaderBookDetails?
    @State private var chapters: [ReaderChapter] = []
    @State private var loading = true
    @State private var error = ""
    @State private var offlineNotice = ""
    @State private var reverseOrder = false
    @State private var chapterFilter = ""
    @State private var introExpanded = false
    @State private var showSwitchSource = false
    @State private var readerLaunch: ReaderLaunch?
    @StateObject private var browser = ReaderBrowserController()

    private struct ReaderLaunch: Identifiable {
        let id = UUID()
        let index: Int
        let pageIndex: Int
        let charOffset: Int
    }

    private var readableChapters: [ReaderChapter] {
        chapters.filter { !$0.isVolume }
    }

    private var displayedChapters: [ReaderChapter] {
        let base = reverseOrder ? Array(chapters.reversed()) : chapters
        let query = chapterFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    private var currentBookID: String {
        savedEntry?.id ?? SavedBook.makeID(
            sourceURL: source.sourceURL,
            bookURL: book.canonicalURL
        )
    }

    private var cachedChapterIDs: Set<String> {
        let _ = cacheManager.cacheRevision
        return state.cachedChapterIDs(sourceURL: source.sourceURL, chapters: readableChapters)
    }

    private var savedEntry: SavedBook? {
        state.savedBook(title: displayTitle, author: displayAuthor)
    }

    private var displayTitle: String {
        if let name = details?.name, !name.isEmpty { return name }
        return book.title
    }

    private var displayAuthor: String {
        if let author = details?.author, !author.isEmpty { return author }
        return book.author
    }

    private var displayCover: URL? {
        details?.coverURL ?? book.coverURL
    }

    private var displayIntro: String {
        let text = details?.intro ?? ""
        return text.isEmpty ? book.intro : text
    }

    private var displayKind: String {
        let text = details?.kind ?? ""
        return text.isEmpty ? book.kind : text
    }

    private var displayWordCount: String {
        let text = details?.wordCount ?? ""
        return text.isEmpty ? book.wordCount : text
    }

    var body: some View {
        List {
            Section {
                heroHeader
                actionButtons
                if let progress = cacheManager.progress(for: currentBookID) {
                    HStack(spacing: 8) {
                        ProgressView(value: Double(progress.completed), total: Double(max(1, progress.total)))
                        Text("正在缓存 \(progress.completed)/\(progress.total)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                        Button("停止") {
                            cacheManager.cancel(bookID: currentBookID)
                        }
                        .font(.caption)
                    }
                }
                if !offlineNotice.isEmpty {
                    Text(offlineNotice)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
                if !displayIntro.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(displayIntro)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .lineLimit(introExpanded ? nil : 4)
                        Button(introExpanded ? "收起简介" : "展开全部") {
                            introExpanded.toggle()
                        }
                        .font(.caption)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在加载目录…").foregroundColor(.secondary)
                    }
                } else if !error.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).font(.footnote).foregroundColor(.secondary)
                        HStack {
                            Button("重试") { Task { await loadDetails(refresh: true) } }
                                .buttonStyle(.bordered)
                            Button("换一个书源") { showSwitchSource = true }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 4)
                } else {
                    let cachedIDs = cachedChapterIDs
                    if chapters.count > 20 {
                        TextField("搜索章节名", text: $chapterFilter)
                            .textFieldStyle(.roundedBorder)
                    }
                    ForEach(displayedChapters) { chapter in
                        if chapter.isVolume {
                            Text(chapter.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.secondary)
                        } else {
                            let readableIdx = readableChapters.firstIndex(where: { $0.id == chapter.id }) ?? 0
                            let isCurrent = savedEntry?.currentChapterIndex == readableIdx && savedEntry?.sourceURL == source.sourceURL
                            let isCached = cachedIDs.contains(chapter.id)
                            Button {
                                readerLaunch = ReaderLaunch(index: readableIdx, pageIndex: 0, charOffset: 0)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(chapter.title)
                                            .foregroundColor(isCurrent ? .accentColor : .primary)
                                            .fontWeight(isCurrent ? .semibold : .regular)
                                        if chapter.isVip {
                                            Text(chapter.isPay ? "VIP · 已购" : "VIP")
                                                .font(.caption2)
                                                .foregroundColor(.orange)
                                        }
                                    }
                                    Spacer()
                                    if isCached {
                                        Text("已缓存")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    if isCurrent {
                                        Text("上次阅读")
                                            .font(.caption2)
                                            .foregroundColor(.accentColor)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } header: {
                let cachedCount = cachedChapterIDs.count
                HStack {
                    if cachedCount > 0 {
                        Text("目录（共 \(readableChapters.count) 章 · 已缓存 \(cachedCount) 章）")
                    } else {
                        Text("目录（共 \(readableChapters.count) 章）")
                    }
                    Spacer()
                    Button(reverseOrder ? "倒序" : "正序") {
                        reverseOrder.toggle()
                    }
                    .font(.caption)
                    Button("刷新") {
                        Task { await loadDetails(refresh: true) }
                    }
                    .font(.caption)
                    .disabled(loading)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: source.sourceURL + "::" + book.id) {
            await loadDetails(refresh: false)
        }
        .sheet(isPresented: $showSwitchSource) {
            SwitchSourceSheet(
                state: state,
                title: displayTitle,
                author: displayAuthor,
                currentSourceURL: source.sourceURL,
                initialCandidates: alternateCandidates
            ) { candidate in
                self.source = candidate.source
                self.book = candidate.book
                self.details = nil
                self.chapters = []
            }
        }
        .sheet(item: $browser.session) { session in
            switch session {
            case .browser(let value): BrowserVerificationView(session: value, notice: browser.notice)
            case .verification(let value): VerificationCodeView(session: value)
            }
        }
        .fullScreenCover(item: $readerLaunch) { launch in
            ChapterReaderView(
                state: state,
                source: source,
                book: enrichedBook(),
                chapters: chapters,
                initialIndex: launch.index,
                initialPageIndex: launch.pageIndex,
                initialCharOffset: launch.charOffset
            )
        }
    }

    private var heroHeader: some View {
        HStack(alignment: .top, spacing: 14) {
            BookCoverView(url: displayCover, title: displayTitle, width: 80, height: 112)
            VStack(alignment: .leading, spacing: 6) {
                Text(displayTitle)
                    .font(.title3.weight(.bold))
                    .lineLimit(2)
                if !displayAuthor.isEmpty {
                    Label(displayAuthor, systemImage: "person")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                HStack(spacing: 6) {
                    if !displayKind.isEmpty {
                        Text(displayKind)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(UIColor.secondarySystemFill))
                            .clipShape(Capsule())
                    }
                    if !displayWordCount.isEmpty {
                        Text(displayWordCount)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                Text("当前书源：\(source.name)")
                    .font(.caption)
                    .foregroundColor(.accentColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button {
                let sameSource = savedEntry?.sourceURL == source.sourceURL
                let startIndex = sameSource ? (savedEntry?.currentChapterIndex ?? 0) : 0
                let startPage = sameSource ? (savedEntry?.currentPageIndex ?? 0) : 0
                let startOffset = sameSource ? (savedEntry?.currentCharOffset ?? 0) : 0
                readerLaunch = ReaderLaunch(
                    index: min(startIndex, max(0, readableChapters.count - 1)),
                    pageIndex: startPage,
                    charOffset: startOffset
                )
            } label: {
                Text(savedEntry != nil ? "继续阅读" : "开始阅读")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(readableChapters.isEmpty)

            Button {
                toggleBookshelf()
            } label: {
                Label(savedEntry != nil ? "已在书架" : "加入书架", systemImage: savedEntry != nil ? "checkmark" : "plus")
            }
            .buttonStyle(.bordered)

            Menu {
                let start = (savedEntry?.sourceURL == source.sourceURL ? savedEntry?.currentChapterIndex : nil) ?? 0
                if cacheManager.isCaching(bookID: currentBookID) {
                    Button("停止缓存", role: .destructive) {
                        cacheManager.cancel(bookID: currentBookID)
                    }
                }
                Button("缓存后 50 章") {
                    state.cacheBook(bookID: currentBookID, title: displayTitle, source: source, chapters: chapters, startIndex: start, count: 50, isAuto: false)
                }
                Button("缓存剩余全部") {
                    state.cacheBook(bookID: currentBookID, title: displayTitle, source: source, chapters: chapters, startIndex: start, count: nil, isAuto: false)
                }
                Button("缓存全本（从第 1 章）") {
                    state.cacheBook(bookID: currentBookID, title: displayTitle, source: source, chapters: chapters, startIndex: 0, count: nil, isAuto: false)
                }
                if !cachedChapterIDs.isEmpty {
                    Divider()
                    Button("清除本书缓存", role: .destructive) {
                        state.removeCachedBook(bookID: currentBookID, sourceURL: source.sourceURL, chapters: readableChapters)
                    }
                }
            } label: {
                Image(systemName: cacheManager.isCaching(bookID: currentBookID) ? "arrow.down.circle.fill" : "arrow.down.circle")
            }
            .buttonStyle(.bordered)
            .disabled(readableChapters.isEmpty)
            .accessibilityLabel("离线缓存")

            Button {
                showSwitchSource = true
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("换源")
        }
        .padding(.vertical, 4)
    }

    private func enrichedBook() -> ReaderBook {
        var updated = book
        if let cover = displayCover { updated.coverURL = cover }
        if !displayIntro.isEmpty { updated.intro = displayIntro }
        if !displayKind.isEmpty { updated.kind = displayKind }
        if let last = details?.lastChapter, !last.isEmpty { updated.lastChapter = last }
        if !displayWordCount.isEmpty { updated.wordCount = displayWordCount }
        updated.sourceName = source.name
        return updated
    }

    private func toggleBookshelf() {
        if let existing = savedEntry {
            state.removeFromBookshelf(id: existing.id)
        } else {
            let saved = SavedBook(book: enrichedBook(), source: source, chapters: chapters, currentIndex: 0)
            state.addToBookshelf(saved)
        }
    }

    private func loadDetails(refresh: Bool) async {
        offlineNotice = ""
        error = ""
        if !refresh,
           let existing = savedEntry,
           existing.sourceURL == source.sourceURL,
           !existing.chapters.isEmpty,
           chapters.isEmpty {
            let offlineChapters = existing.toReaderChapters(cookies: state.cookieStorage(for: source.sourceURL))
            if !offlineChapters.isEmpty {
                self.chapters = offlineChapters
                self.loading = false
            }
        }
        if chapters.isEmpty {
            loading = true
        }
        do {
            let reader = state.reader(for: source, interaction: browser.interaction)
            let fetched = try await reader.details(book, refresh: refresh)
            guard !Task.isCancelled else { return }
            self.details = fetched
            self.chapters = fetched.chapters
            self.offlineNotice = ""
            if let existing = savedEntry, existing.sourceURL == source.sourceURL {
                state.updateProgress(
                    bookID: existing.id,
                    chapterIndex: existing.currentChapterIndex,
                    chapterTitle: existing.currentChapterTitle,
                    pageIndex: existing.currentPageIndex,
                    charOffset: existing.currentCharOffset,
                    chapters: fetched.chapters
                )
            }
        } catch {
            guard !Task.isCancelled else { return }
            if self.chapters.isEmpty {
                self.error = ReaderFailure.message(error)
            } else {
                self.offlineNotice = "当前无法连接网络，已显示本地缓存目录"
            }
        }
        loading = false
    }
}
