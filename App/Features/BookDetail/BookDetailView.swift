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
                VStack(alignment: .leading, spacing: 0) {
                    heroHeader
                    actionBar
                        .padding(.top, 14)

                    if let progress = cacheManager.progress(for: currentBookID) {
                        HStack(spacing: 10) {
                            ProgressView(value: Double(progress.completed), total: Double(max(1, progress.total)))
                                .tint(AppPalette.accent)
                            Text("正在缓存 \(progress.completed)/\(progress.total)")
                                .font(AppTypography.meta.monospacedDigit())
                                .foregroundColor(AppPalette.secondaryInk)
                            Button("停止") {
                                cacheManager.cancel(bookID: currentBookID)
                            }
                            .font(AppTypography.metaMedium)
                            .foregroundColor(AppPalette.accent)
                        }
                        .padding(.top, 12)
                    }

                    if !offlineNotice.isEmpty {
                        Text(offlineNotice)
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.statusMedium)
                            .padding(.top, 10)
                    }
                }
                .padding(.horizontal, AppMetrics.pagePadding)
                .padding(.vertical, 16)
                .background(AppPalette.surface)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

                if !displayIntro.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(displayIntro)
                            .font(AppTypography.body)
                            .foregroundColor(AppPalette.secondaryInk)
                            .lineSpacing(5)
                            .lineLimit(introExpanded ? nil : 4)
                        Button(introExpanded ? "收起简介" : "展开全部") {
                            introExpanded.toggle()
                        }
                        .font(AppTypography.metaMedium)
                        .foregroundColor(AppPalette.accent)
                    }
                    .padding(.horizontal, AppMetrics.pagePadding)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppPalette.canvas)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparatorTint(AppPalette.divider)
                }
            }

            Section {
                if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(AppPalette.accent)
                        Text("正在加载目录…")
                            .font(AppTypography.body)
                            .foregroundColor(AppPalette.secondaryInk)
                    }
                    .padding(.vertical, 12)
                    .listRowBackground(AppPalette.canvas)
                } else if !error.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(error)
                            .font(AppTypography.body)
                            .foregroundColor(AppPalette.secondaryInk)
                        HStack(spacing: 10) {
                            Button {
                                Task { await loadDetails(refresh: true) }
                            } label: {
                                Text("重试")
                                    .font(AppTypography.bodyMedium)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(AppPalette.accent)
                                    .foregroundColor(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button {
                                showSwitchSource = true
                            } label: {
                                Text("换一个书源")
                                    .font(AppTypography.bodyMedium)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(AppPalette.surfaceSubtle)
                                    .foregroundColor(AppPalette.ink)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(AppPalette.canvas)
                } else {
                    let cachedIDs = cachedChapterIDs
                    if chapters.count > 20 {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14))
                                .foregroundColor(AppPalette.secondaryInk)
                            TextField("搜索章节名", text: $chapterFilter)
                                .font(AppTypography.body)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AppPalette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(AppPalette.divider, lineWidth: 1)
                        )
                        .listRowInsets(EdgeInsets(top: 8, leading: AppMetrics.pagePadding, bottom: 8, trailing: AppMetrics.pagePadding))
                        .listRowBackground(AppPalette.canvas)
                        .listRowSeparatorTint(AppPalette.divider)
                    }
                    ForEach(displayedChapters) { chapter in
                        if chapter.isVolume {
                            Text(chapter.title)
                                .font(AppTypography.title)
                                .foregroundColor(AppPalette.secondaryInk)
                                .listRowInsets(EdgeInsets(top: 12, leading: AppMetrics.pagePadding, bottom: 8, trailing: AppMetrics.pagePadding))
                                .listRowBackground(AppPalette.surfaceSubtle)
                                .listRowSeparatorTint(AppPalette.divider)
                        } else {
                            let readableIdx = readableChapters.firstIndex(where: { $0.id == chapter.id }) ?? 0
                            let isCurrent = savedEntry?.currentChapterIndex == readableIdx && savedEntry?.sourceURL == source.sourceURL
                            let isCached = cachedIDs.contains(chapter.id)
                            Button {
                                readerLaunch = ReaderLaunch(index: readableIdx, pageIndex: 0, charOffset: 0)
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(chapter.title)
                                            .font(isCurrent ? AppTypography.bodyMedium : AppTypography.body)
                                            .foregroundColor(isCurrent ? AppPalette.accent : AppPalette.ink)
                                        if chapter.isVip {
                                            Text(chapter.isPay ? "VIP · 已购" : "VIP")
                                                .font(AppTypography.meta)
                                                .foregroundColor(AppPalette.statusMedium)
                                        }
                                    }
                                    Spacer()
                                    if isCached {
                                        Text("已缓存")
                                            .font(AppTypography.meta)
                                            .foregroundColor(AppPalette.secondaryInk)
                                    }
                                    if isCurrent {
                                        Text("上次阅读")
                                            .font(AppTypography.metaMedium)
                                            .foregroundColor(AppPalette.accent)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 11, leading: AppMetrics.pagePadding, bottom: 11, trailing: AppMetrics.pagePadding))
                            .listRowBackground(AppPalette.canvas)
                            .listRowSeparatorTint(AppPalette.divider)
                        }
                    }
                }
            } header: {
                let cachedCount = cachedChapterIDs.count
                HStack {
                    Text(cachedCount > 0 ? "目录（\(readableChapters.count) 章 · 已缓存 \(cachedCount)）" : "目录（\(readableChapters.count) 章）")
                        .font(AppTypography.title)
                        .foregroundColor(AppPalette.ink)
                        .textCase(nil)
                    Spacer()
                    Button(reverseOrder ? "正序" : "倒序") {
                        reverseOrder.toggle()
                    }
                    .font(AppTypography.metaMedium)
                    .foregroundColor(AppPalette.accent)
                    Button("刷新") {
                        Task { await loadDetails(refresh: true) }
                    }
                    .font(AppTypography.metaMedium)
                    .foregroundColor(AppPalette.accent)
                    .disabled(loading)
                }
                .padding(.vertical, 6)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(AppPalette.canvas)
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: source.sourceURL + "::" + book.id) {
            state.recordBookCandidates(title: displayTitle, author: displayAuthor, candidates: alternateCandidates)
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
        HStack(alignment: .top, spacing: 16) {
            BookCoverView(url: displayCover, title: displayTitle, width: 92, height: 130)
            VStack(alignment: .leading, spacing: 7) {
                Text(displayTitle)
                    .font(AppTypography.bookDisplay)
                    .foregroundColor(AppPalette.ink)
                    .lineLimit(2)

                let metadataParts = [displayAuthor, displayKind, displayWordCount].filter { !$0.isEmpty }
                if !metadataParts.isEmpty {
                    Text(metadataParts.joined(separator: " · "))
                        .font(AppTypography.meta)
                        .foregroundColor(AppPalette.secondaryInk)
                        .lineLimit(2)
                }

                Spacer(minLength: 4)

                Button {
                    showSwitchSource = true
                } label: {
                    HStack(spacing: 4) {
                        Text("当前书源：\(source.name)")
                            .font(AppTypography.metaMedium)
                            .foregroundColor(AppPalette.accent)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AppPalette.accent)
                    }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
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
                    .font(AppTypography.bodyMedium)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(readableChapters.isEmpty ? AppPalette.surfaceSubtle : AppPalette.accent)
                    .foregroundColor(readableChapters.isEmpty ? AppPalette.secondaryInk : .white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(readableChapters.isEmpty)

            HStack(spacing: 0) {
                Button {
                    toggleBookshelf()
                } label: {
                    Label(savedEntry != nil ? "已在书架" : "加入书架", systemImage: savedEntry != nil ? "checkmark" : "plus")
                        .font(AppTypography.metaMedium)
                        .foregroundColor(savedEntry != nil ? AppPalette.accent : AppPalette.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(AppPalette.divider)
                    .frame(width: AppMetrics.hairline, height: 18)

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
                    Label("离线缓存", systemImage: cacheManager.isCaching(bookID: currentBookID) ? "arrow.down.circle.fill" : "arrow.down.circle")
                        .font(AppTypography.metaMedium)
                        .foregroundColor(readableChapters.isEmpty ? AppPalette.secondaryInk : AppPalette.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                }
                .disabled(readableChapters.isEmpty)

                Rectangle()
                    .fill(AppPalette.divider)
                    .frame(width: AppMetrics.hairline, height: 18)

                Button {
                    showSwitchSource = true
                } label: {
                    Label("换源", systemImage: "arrow.triangle.2.circlepath")
                        .font(AppTypography.metaMedium)
                        .foregroundColor(AppPalette.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .background(AppPalette.surfaceSubtle)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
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
