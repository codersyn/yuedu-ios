import SwiftUI
import UIKit

@MainActor
struct ChapterReaderView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var settings: ReaderSettings
    @ObservedObject private var cacheManager: BookCacheManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var source: SourceRecord?
    @State private var sourceURL: String
    @State private var book: ReaderBook?
    @State private var allChapters: [ReaderChapter]
    @State private var readableChapters: [ReaderChapter]
    @State private var currentIndex: Int
    @State private var savedBookID: String?
    @State private var bookTitle: String
    @State private var bookAuthor: String

    @State private var contentText = ""
    @State private var loading = true
    @State private var loadingTOC = false
    @State private var error = ""
    @State private var showControls = false
    @State private var showTOC = false
    @State private var showSettings = false
    @State private var showSwitchSource = false
    @State private var sliderValue: Double = 0
    @StateObject private var browser = ReaderBrowserController()

    // Pagination state
    @State private var pages: [ChapterPage] = []
    @State private var formattedParagraphs: [String] = []
    @State private var currentPageIndex: Int
    @State private var targetCharOffset: Int
    @State private var openAtLastPage = false
    @State private var lastLayoutSize: CGSize = .zero
    @State private var dragOffset: CGFloat = 0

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
        self._settings = ObservedObject(wrappedValue: state.settings)
        self._cacheManager = ObservedObject(wrappedValue: state.cacheManager)
        self._source = State(initialValue: source)
        self._sourceURL = State(initialValue: source.sourceURL)
        self._book = State(initialValue: book)
        self._allChapters = State(initialValue: chapters)
        let readable = chapters.filter { !$0.isVolume }
        self._readableChapters = State(initialValue: readable)
        let clamped = readable.isEmpty ? 0 : min(max(0, initialIndex), readable.count - 1)
        self._currentIndex = State(initialValue: clamped)
        self._sliderValue = State(initialValue: Double(clamped))
        let existing = state.savedBook(title: book.title, author: book.author)
        self._savedBookID = State(initialValue: existing?.id)
        self._bookTitle = State(initialValue: book.title)
        self._bookAuthor = State(initialValue: book.author)
        self._currentPageIndex = State(initialValue: max(0, initialPageIndex))
        self._targetCharOffset = State(initialValue: max(0, initialCharOffset))
    }

    init(state: AppState, savedBook: SavedBook) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
        self._cacheManager = ObservedObject(wrappedValue: state.cacheManager)
        let resolvedSource = state.source(forURL: savedBook.sourceURL)
        let cookies = state.cookieStorage(for: savedBook.sourceURL)
        let resolvedBook = savedBook.toReaderBook(cookies: cookies)
        let restoredChapters = savedBook.toReaderChapters(cookies: cookies)
        let readable = restoredChapters.filter { !$0.isVolume }
        let clamped = readable.isEmpty ? 0 : min(max(0, savedBook.currentChapterIndex), readable.count - 1)
        self._source = State(initialValue: resolvedSource)
        self._sourceURL = State(initialValue: savedBook.sourceURL)
        self._book = State(initialValue: resolvedBook)
        self._allChapters = State(initialValue: restoredChapters)
        self._readableChapters = State(initialValue: readable)
        self._currentIndex = State(initialValue: clamped)
        self._sliderValue = State(initialValue: Double(clamped))
        let existing = state.savedBook(title: savedBook.title, author: savedBook.author)
        self._savedBookID = State(initialValue: existing?.id)
        self._bookTitle = State(initialValue: savedBook.title)
        self._bookAuthor = State(initialValue: savedBook.author)
        self._currentPageIndex = State(initialValue: max(0, savedBook.currentPageIndex))
        self._targetCharOffset = State(initialValue: max(0, savedBook.currentCharOffset))
    }

    private var effectiveBookID: String {
        if let savedBookID { return savedBookID }
        if let book {
            return SavedBook.makeID(sourceURL: sourceURL, bookURL: book.requestLink?.template ?? book.url.absoluteString)
        }
        return sourceURL
    }

    private var currentChapter: ReaderChapter? {
        guard readableChapters.indices.contains(currentIndex) else { return nil }
        return readableChapters[currentIndex]
    }

    private var displayedText: String {
        settings.transformText(contentText)
    }

    private var displayedChapterTitle: String {
        settings.transformText(currentChapter?.title ?? "")
    }

    private var layoutFingerprint: String {
        "\(settings.readingMode.rawValue)-\(Int(lastLayoutSize.width))x\(Int(lastLayoutSize.height))-\(settings.fontSize)-\(settings.lineSpacing)-\(settings.horizontalMargin)-\(settings.theme.rawValue)-\(settings.chineseMode.rawValue)"
    }

    var body: some View {
        ZStack {
            settings.theme.backgroundColor.ignoresSafeArea()

            if settings.readingMode == .page {
                paginatedReaderView
            } else {
                scrollReaderView
            }

            if showControls {
                controlsOverlay
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(settings.theme.colorScheme)
        .statusBarHidden(settings.readingMode == .page || !showControls)
        .task {
            if readableChapters.isEmpty {
                await loadTOCAndOpen()
            } else {
                await loadCurrentChapter(bypassCache: false, preserveSavedPage: true)
            }
        }
        .onChange(of: currentIndex) { newIndex in
            sliderValue = Double(newIndex)
            let goLast = openAtLastPage
            openAtLastPage = false
            Task {
                await loadCurrentChapter(bypassCache: false, preserveSavedPage: false, startAtLastPage: goLast)
            }
        }
        .onChange(of: layoutFingerprint) { _ in
            repaginate(preserveOffset: true, startAtLastPage: false)
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                persistCurrentPosition()
            }
        }
        .sheet(isPresented: $showTOC) {
            let _ = cacheManager.cacheRevision
            let cachedIDs = state.cachedChapterIDs(sourceURL: sourceURL, chapters: readableChapters)
            ReaderTOCSheet(
                chapters: allChapters,
                readableChapters: readableChapters,
                cachedIDs: cachedIDs,
                currentIndex: currentIndex,
                onSelect: { index in
                    openAtLastPage = false
                    currentPageIndex = 0
                    targetCharOffset = 0
                    currentIndex = index
                    showTOC = false
                    showControls = false
                },
                onRefresh: {
                    Task { await refreshTOC() }
                }
            )
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsSheet(settings: settings)
        }
        .sheet(isPresented: $showSwitchSource) {
            SwitchSourceSheet(
                state: state,
                title: bookTitle,
                author: bookAuthor,
                currentSourceURL: source?.sourceURL ?? "",
                initialCandidates: []
            ) { candidate in
                Task { await applySwitchedSource(candidate) }
            }
        }
        .sheet(item: $browser.session) { session in
            switch session {
            case .browser(let value): BrowserVerificationView(session: value, notice: browser.notice)
            case .verification(let value): VerificationCodeView(session: value)
            }
        }
    }

    // MARK: - Paginated Reading View

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var bookProgressText: String {
        guard !readableChapters.isEmpty else { return "" }
        let pageFraction = pages.isEmpty ? 0 : Double(currentPageIndex + 1) / Double(pages.count)
        let value = (Double(currentIndex) + pageFraction) / Double(readableChapters.count) * 100
        return String(format: "%.1f%%", min(100, max(0, value)))
    }

    private var paginatedReaderView: some View {
        GeometryReader { geometry in
            let horizontal = CGFloat(settings.horizontalMargin)
            let headerHeight: CGFloat = 32
            let footerHeight: CGFloat = 30
            let contentSize = CGSize(
                width: floor(max(120, geometry.size.width - horizontal * 2)),
                height: floor(max(120, geometry.size.height - headerHeight - footerHeight))
            )

            VStack(spacing: 0) {
                HStack {
                    Text(currentPageIndex == 0 || pages.isEmpty ? bookTitle : displayedChapterTitle)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12))
                .foregroundColor(settings.theme.secondaryTextColor)
                .frame(height: headerHeight)

                ZStack(alignment: .topLeading) {
                    if loadingTOC || loading {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text(loadingTOC ? "正在加载目录…" : "正在加载正文…")
                                .font(.subheadline)
                                .foregroundColor(settings.theme.secondaryTextColor)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if !error.isEmpty {
                        errorPlaceholderView
                    } else if pages.indices.contains(currentPageIndex) {
                        PageTextView(page: pages[currentPageIndex])
                            .frame(width: contentSize.width, height: contentSize.height)
                            .offset(x: dragOffset)
                    }
                }
                .frame(width: contentSize.width, height: contentSize.height, alignment: .topLeading)

                HStack(spacing: 10) {
                    if !readableChapters.isEmpty {
                        Text(bookProgressText)
                    }
                    Spacer(minLength: 8)
                    if !pages.isEmpty {
                        Text("\(currentPageIndex + 1) / \(pages.count)")
                    }
                    TimelineView(.everyMinute) { context in
                        Text(Self.clockFormatter.string(from: context.date))
                    }
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(settings.theme.secondaryTextColor)
                .frame(height: footerHeight)
            }
            .padding(.horizontal, horizontal)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard !showControls, !loading, error.isEmpty else { return }
                        if abs(value.translation.width) > 12 && abs(value.translation.width) > abs(value.translation.height) {
                            dragOffset = max(-80, min(80, value.translation.width * 0.35))
                        }
                    }
                    .onEnded { value in
                        let horizontalDelta = value.translation.width
                        let verticalDelta = value.translation.height
                        withAnimation(.easeOut(duration: 0.16)) {
                            dragOffset = 0
                        }
                        if abs(horizontalDelta) < 18 && abs(verticalDelta) < 18 {
                            handlePageTap(at: value.location.x, width: geometry.size.width)
                        } else if abs(horizontalDelta) > abs(verticalDelta) && abs(horizontalDelta) >= 30 {
                            if showControls {
                                withAnimation(.easeInOut(duration: 0.18)) { showControls = false }
                            } else if horizontalDelta < 0 {
                                turnToNextPage()
                            } else {
                                turnToPreviousPage()
                            }
                        }
                    }
            )
            .onAppear {
                updateLayoutSize(contentSize)
            }
            .onChange(of: contentSize) { newSize in
                updateLayoutSize(newSize)
            }
        }
    }

    private func updateLayoutSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if abs(size.width - lastLayoutSize.width) > 1 || abs(size.height - lastLayoutSize.height) > 1 {
            lastLayoutSize = size
        }
    }

    private func handlePageTap(at x: CGFloat, width: CGFloat) {
        if showControls {
            withAnimation(.easeInOut(duration: 0.18)) { showControls = false }
            return
        }
        guard !loading, error.isEmpty else {
            withAnimation(.easeInOut(duration: 0.18)) { showControls.toggle() }
            return
        }
        if x < width * 0.33 {
            turnToPreviousPage()
        } else if x > width * 0.67 {
            turnToNextPage()
        } else {
            withAnimation(.easeInOut(duration: 0.18)) { showControls.toggle() }
        }
    }

    private func turnToNextPage() {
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

    private func turnToPreviousPage() {
        if currentPageIndex > 0 {
            currentPageIndex -= 1
            targetCharOffset = pages[currentPageIndex].charOffset
            persistCurrentPosition()
        } else if currentIndex > 0 {
            openAtLastPage = true
            currentIndex -= 1
        }
    }

    private func repaginate(preserveOffset: Bool, startAtLastPage: Bool) {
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
            if pages.indices.contains(currentPageIndex) {
                anchorOffset = pages[currentPageIndex].charOffset
            } else {
                anchorOffset = targetCharOffset
            }
        } else {
            anchorOffset = targetCharOffset
        }

        let built = ChapterPaginator.paginate(
            title: displayedChapterTitle,
            paragraphs: formattedParagraphs,
            size: lastLayoutSize,
            fontSize: settings.fontSize,
            lineSpacing: settings.lineSpacing,
            textColor: settings.theme.uiTextColor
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

    // MARK: - Scroll Reading View

    private var scrollReaderView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !displayedChapterTitle.isEmpty {
                    Text(displayedChapterTitle)
                        .font(.system(size: settings.fontSize * 1.3, weight: .bold))
                        .foregroundColor(settings.theme.textColor)
                        .lineSpacing(settings.fontSize * 0.3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 28)
                        .padding(.bottom, settings.fontSize * 1.4)
                }

                if loadingTOC || loading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(loadingTOC ? "正在加载目录…" : "正在加载正文…")
                            .font(.subheadline)
                            .foregroundColor(settings.theme.secondaryTextColor)
                    }
                    .frame(maxWidth: .infinity, minHeight: 280)
                } else if !error.isEmpty {
                    errorPlaceholderView
                        .frame(minHeight: 260)
                } else {
                    LazyVStack(alignment: .leading, spacing: max(settings.fontSize * 0.55, settings.lineSpacing * 0.9)) {
                        ForEach(Array(formattedParagraphs.enumerated()), id: \.offset) { _, paragraph in
                            Text(ChapterTextFormatter.indent + paragraph)
                                .font(.system(size: settings.fontSize))
                                .kerning(settings.fontSize * 0.02)
                                .lineSpacing(settings.lineSpacing)
                                .foregroundColor(settings.theme.textColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .textSelection(.enabled)

                    chapterFooterNavigation
                }
            }
            .padding(.horizontal, settings.horizontalMargin)
            .padding(.bottom, 48)
        }
        .id("\(source?.sourceURL ?? "")-\(currentIndex)")
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.18)) {
                showControls.toggle()
            }
        }
    }

    private var errorPlaceholderView: some View {
        VStack(spacing: 14) {
            Text(error)
                .font(.subheadline)
                .foregroundColor(settings.theme.secondaryTextColor)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("重试") {
                    Task {
                        if readableChapters.isEmpty { await loadTOCAndOpen() }
                        else { await loadCurrentChapter(bypassCache: true, preserveSavedPage: false) }
                    }
                }
                .buttonStyle(.borderedProminent)
                Button("换源") { showSwitchSource = true }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 16)
    }

    private var chapterFooterNavigation: some View {
        HStack(spacing: 16) {
            Button {
                if currentIndex > 0 { currentIndex -= 1 }
            } label: {
                Text("上一章")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .disabled(currentIndex <= 0)

            Button {
                if currentIndex + 1 < readableChapters.count { currentIndex += 1 }
            } label: {
                Text(currentIndex + 1 < readableChapters.count ? "下一章" : "已是末章")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(currentIndex + 1 >= readableChapters.count)
        }
        .padding(.top, 24)
    }

    // MARK: - Overlay Controls

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                Button {
                    exitReader()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .padding(6)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(currentChapter?.title ?? bookTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if let source {
                        Text(source.name)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()

                if savedBookID == nil, let source, let book {
                    Button {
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
                    } label: {
                        Image(systemName: "bookmark.badge.plus")
                    }
                    .accessibilityLabel("加入书架")
                }

                Menu {
                    if let progress = cacheManager.progress(for: effectiveBookID) {
                        Text(progress.summary)
                        Button("停止缓存", role: .destructive) {
                            cacheManager.cancel(bookID: effectiveBookID)
                        }
                        Divider()
                    }
                    if let source, !readableChapters.isEmpty {
                        Button("缓存后 50 章") {
                            state.cacheBook(bookID: effectiveBookID, title: bookTitle, source: source, chapters: allChapters, startIndex: currentIndex, count: 50, isAuto: false)
                        }
                        Button("缓存后 200 章") {
                            state.cacheBook(bookID: effectiveBookID, title: bookTitle, source: source, chapters: allChapters, startIndex: currentIndex, count: 200, isAuto: false)
                        }
                        Button("缓存剩余全部") {
                            state.cacheBook(bookID: effectiveBookID, title: bookTitle, source: source, chapters: allChapters, startIndex: currentIndex, count: nil, isAuto: false)
                        }
                    } else {
                        Text("当前书源不可用")
                    }
                } label: {
                    if cacheManager.isCaching(bookID: effectiveBookID) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundColor(.accentColor)
                    } else {
                        Image(systemName: "arrow.down.circle")
                    }
                }
                .accessibilityLabel("离线缓存")

                Button {
                    showSwitchSource = true
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .accessibilityLabel("换源")

                Button {
                    Task { await loadCurrentChapter(bypassCache: true, preserveSavedPage: false) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新本章")
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
            .background(settings.theme.barColor.opacity(0.96))

            Spacer()
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.18)) { showControls = false }
                }

            // Bottom bar
            VStack(spacing: 12) {
                if readableChapters.count > 1 {
                    HStack(spacing: 10) {
                        Text("\(currentIndex + 1)/\(readableChapters.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                        Slider(
                            value: $sliderValue,
                            in: 0...Double(max(1, readableChapters.count - 1)),
                            step: 1,
                            onEditingChanged: { editing in
                                if !editing {
                                    let target = Int(sliderValue.rounded())
                                    if target != currentIndex {
                                        openAtLastPage = false
                                        currentPageIndex = 0
                                        targetCharOffset = 0
                                        currentIndex = target
                                    }
                                }
                            }
                        )
                        let pct = readableChapters.isEmpty ? 0 : Int((Double(currentIndex + 1) / Double(readableChapters.count)) * 100)
                        Text("\(pct)%")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)
                }

                HStack {
                    toolbarButton(title: "上一章", icon: "chevron.backward", disabled: currentIndex <= 0) {
                        openAtLastPage = false
                        currentPageIndex = 0
                        targetCharOffset = 0
                        currentIndex -= 1
                    }
                    Spacer()
                    toolbarButton(title: "目录", icon: "list.bullet", disabled: allChapters.isEmpty) {
                        showTOC = true
                    }
                    Spacer()
                    toolbarButton(title: "设置", icon: "textformat.size", disabled: false) {
                        showSettings = true
                    }
                    Spacer()
                    toolbarButton(title: "下一章", icon: "chevron.forward", disabled: currentIndex + 1 >= readableChapters.count) {
                        openAtLastPage = false
                        currentPageIndex = 0
                        targetCharOffset = 0
                        currentIndex += 1
                    }
                }
                .padding(.horizontal, 24)
            }
            .padding(.vertical, 14)
            .background(settings.theme.barColor.opacity(0.96))
        }
    }

    private func toolbarButton(title: String, icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2)
            }
        }
        .disabled(disabled)
    }

    // MARK: - Persistence & Lifecycle

    private func persistCurrentPosition() {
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

    private func exitReader() {
        persistCurrentPosition()
        state.clearActiveReadingSession()
        dismiss()
    }

    // MARK: - Loading & Caching

    private func loadTOCAndOpen() async {
        guard let source, let book else {
            error = "书源已被删除，请点右上角「换源」继续阅读。"
            loading = false
            return
        }
        loadingTOC = true
        loading = true
        error = ""
        do {
            let reader = state.reader(for: source, interaction: browser.interaction)
            let fetched = try await reader.chapters(book, refresh: false)
            guard !Task.isCancelled else { return }
            allChapters = fetched
            readableChapters = fetched.filter { !$0.isVolume }
            if !readableChapters.isEmpty {
                currentIndex = min(max(0, currentIndex), readableChapters.count - 1)
                sliderValue = Double(currentIndex)
            }
            loadingTOC = false
            await loadCurrentChapter(bypassCache: false, preserveSavedPage: true)
        } catch {
            guard !Task.isCancelled else { return }
            self.error = ReaderFailure.message(error)
            loadingTOC = false
            loading = false
        }
    }

    private func refreshTOC() async {
        guard let source, let book else { return }
        let oldTitle = currentChapter?.title ?? ""
        do {
            let reader = state.reader(for: source, interaction: browser.interaction)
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

    private func loadCurrentChapter(
        bypassCache: Bool,
        preserveSavedPage: Bool,
        startAtLastPage: Bool = false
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
            return
        }

        guard let source else {
            error = "当前书源已被移除，且本章尚未缓存，请点「换源」。"
            loading = false
            return
        }

        loading = true
        contentText = ""
        pages = []
        do {
            let reader = state.reader(for: source, interaction: browser.interaction)
            let text = try await reader.content(chapter)
            guard !Task.isCancelled, requestedIndex == currentIndex else { return }
            contentText = text
            state.cacheChapter(text, sourceURL: source.sourceURL, chapterID: chapter.id)
            loading = false
            repaginate(preserveOffset: false, startAtLastPage: startAtLastPage)
            persistCurrentPosition()
            preloadAhead(after: requestedIndex)
        } catch {
            guard !Task.isCancelled, requestedIndex == currentIndex else { return }
            self.error = ReaderFailure.message(error)
            loading = false
        }
    }

    private func preloadAhead(after index: Int) {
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

    private func applySwitchedSource(_ candidate: SearchCandidate) async {
        let oldTitle = currentChapter?.title ?? ""
        let oldIndex = currentIndex
        loading = true
        loadingTOC = true
        error = ""
        do {
            let reader = state.reader(for: candidate.source, interaction: browser.interaction)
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
            await loadCurrentChapter(bypassCache: false, preserveSavedPage: false)
        } catch {
            loadingTOC = false
            loading = false
            self.error = "换源失败：" + ReaderFailure.message(error)
        }
    }
}

@MainActor
struct ReaderTOCSheet: View {
    let chapters: [ReaderChapter]
    let readableChapters: [ReaderChapter]
    let cachedIDs: Set<String>
    let currentIndex: Int
    let onSelect: (Int) -> Void
    let onRefresh: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reverse = false
    @State private var query = ""

    private var filtered: [ReaderChapter] {
        let base = reverse ? Array(chapters.reversed()) : chapters
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(filtered) { chapter in
                    if chapter.isVolume {
                        Text(chapter.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)
                    } else {
                        let readableIdx = readableChapters.firstIndex(where: { $0.id == chapter.id }) ?? 0
                        let isCurrent = readableIdx == currentIndex
                        Button {
                            onSelect(readableIdx)
                        } label: {
                            HStack {
                                Text(chapter.title)
                                    .foregroundColor(isCurrent ? .accentColor : .primary)
                                    .fontWeight(isCurrent ? .semibold : .regular)
                                Spacer()
                                if cachedIDs.contains(chapter.id) {
                                    Text("已缓存")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                if chapter.isVip {
                                    Text("VIP").font(.caption2).foregroundColor(.orange)
                                }
                                if isCurrent {
                                    Image(systemName: "bookmark.fill")
                                        .font(.caption)
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .id(chapter.id)
                    }
                }
                .listStyle(.plain)
                .searchable(text: $query, prompt: "搜索章节")
                .onAppear {
                    if readableChapters.indices.contains(currentIndex) {
                        proxy.scrollTo(readableChapters[currentIndex].id, anchor: .center)
                    }
                }
            }
            .navigationTitle("目录（\(readableChapters.count) 章）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button(reverse ? "正序" : "倒序") { reverse.toggle() }
                    Button("刷新") { onRefresh() }
                }
            }
        }
    }
}

@MainActor
struct ReaderSettingsSheet: View {
    @ObservedObject var settings: ReaderSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("阅读方式") {
                    Picker("翻页模式", selection: $settings.readingMode) {
                        ForEach(ReadingMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    if settings.readingMode == .page {
                        Text("点击屏幕左侧上一页、右侧下一页、中间呼出菜单，也支持左右滑动翻页。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("阅读主题") {
                    HStack(spacing: 16) {
                        ForEach(ReaderTheme.allCases) { theme in
                            Button {
                                settings.theme = theme
                            } label: {
                                VStack(spacing: 6) {
                                    Circle()
                                        .fill(theme.backgroundColor)
                                        .frame(width: 40, height: 40)
                                        .overlay(
                                            Circle().stroke(
                                                settings.theme == theme ? Color.accentColor : Color.secondary.opacity(0.35),
                                                lineWidth: settings.theme == theme ? 3 : 1
                                            )
                                        )
                                    Text(theme.label)
                                        .font(.caption)
                                        .foregroundColor(settings.theme == theme ? .accentColor : .primary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section("排版") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("字号")
                            Spacer()
                            Text("\(Int(settings.fontSize)) pt").foregroundColor(.secondary)
                        }
                        Slider(value: $settings.fontSize, in: 14...32, step: 1)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("行距")
                            Spacer()
                            Text("\(Int(settings.lineSpacing)) pt").foregroundColor(.secondary)
                        }
                        Slider(value: $settings.lineSpacing, in: 4...20, step: 1)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("左右边距")
                            Spacer()
                            Text("\(Int(settings.horizontalMargin)) pt").foregroundColor(.secondary)
                        }
                        Slider(value: $settings.horizontalMargin, in: 10...36, step: 2)
                    }
                }

                Section("繁简转换") {
                    Picker("显示文字", selection: $settings.chineseMode) {
                        ForEach(ChineseConversionMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Picker("阅读时自动缓存", selection: $settings.autoCacheCount) {
                        Text("关闭").tag(0)
                        Text("后 5 章").tag(5)
                        Text("后 10 章").tag(10)
                        Text("后 20 章").tag(20)
                        Text("后 50 章").tag(50)
                        Text("全本").tag(-1)
                    }
                    Toggle("加入书架与启动时自动缓存", isOn: $settings.autoCacheOnShelf)
                } header: {
                    Text("离线缓存")
                } footer: {
                    Text("已缓存的章节会在本地保存，无网络时也能直接阅读。")
                }
            }
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

@MainActor
struct SwitchSourceSheet: View {
    @ObservedObject var state: AppState
    let title: String
    let author: String
    let currentSourceURL: String
    let initialCandidates: [SearchCandidate]
    let onSelect: (SearchCandidate) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [SearchCandidate] = []
    @State private var searching = false
    @State private var searchedCount = 0
    @State private var totalCount = 0
    @State private var searchTask: Task<Void, Never>?

    init(state: AppState, title: String, author: String, currentSourceURL: String,
         initialCandidates: [SearchCandidate], onSelect: @escaping (SearchCandidate) -> Void) {
        self.state = state
        self.title = title
        self.author = author
        self.currentSourceURL = currentSourceURL
        self.initialCandidates = initialCandidates
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在检索 \(searchedCount)/\(totalCount) 个书源…")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                if candidates.isEmpty && !searching {
                    Text("未在其他书源找到《\(title)》")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                ForEach(candidates) { candidate in
                    let isCurrent = candidate.source.sourceURL == currentSourceURL
                    Button {
                        onSelect(candidate)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(candidate.source.name)
                                        .font(.headline)
                                    if isCurrent {
                                        Text("当前")
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.16))
                                            .foregroundColor(.accentColor)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text("\(candidate.book.title) · \(candidate.book.author.isEmpty ? "未知作者" : candidate.book.author)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                if !candidate.book.lastChapter.isEmpty {
                                    Text("最新：\(candidate.book.lastChapter)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("换源 · \(title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if searching {
                        Button("停止") { searchTask?.cancel(); searching = false }
                    } else {
                        Button("重新搜索") { startSearch() }
                    }
                }
            }
            .onAppear {
                if candidates.isEmpty {
                    candidates = initialCandidates
                    startSearch()
                }
            }
            .onDisappear { searchTask?.cancel() }
        }
    }

    private func startSearch() {
        searchTask?.cancel()
        let enabled = state.enabledTextSources
        totalCount = enabled.count
        searchedCount = 0
        searching = true
        let targetTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let targetAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        searchTask = Task {
            await MultiSourceSearch.run(keyword: title, sources: enabled, maxConcurrency: 6) { source, books in
                let matched = books.first { book in
                    let t = book.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let a = book.author.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard t == targetTitle else { return false }
                    return targetAuthor.isEmpty || a.isEmpty || a == targetAuthor
                } ?? books.first { book in
                    book.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetTitle
                }
                await MainActor.run {
                    searchedCount += 1
                    if let matched, !candidates.contains(where: { $0.source.sourceURL == source.sourceURL }) {
                        candidates.append(SearchCandidate(source: source, book: matched))
                    }
                }
            }
            await MainActor.run { searching = false }
        }
    }
}
