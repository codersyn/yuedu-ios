import SwiftUI
import UIKit
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct ChapterReaderView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var settings: ReaderSettings
    @ObservedObject private var cacheManager: BookCacheManager
    @StateObject private var viewModel: ChapterReaderViewModel
    @StateObject private var browser = ReaderBrowserController()

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showControls = false
    @State private var showTOC = false
    @State private var showSettings = false
    @State private var showSwitchSource = false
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
        self._viewModel = StateObject(wrappedValue: ChapterReaderViewModel(
            state: state,
            source: source,
            book: book,
            chapters: chapters,
            initialIndex: initialIndex,
            initialPageIndex: initialPageIndex,
            initialCharOffset: initialCharOffset
        ))
    }

    init(state: AppState, savedBook: SavedBook) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
        self._cacheManager = ObservedObject(wrappedValue: state.cacheManager)
        self._viewModel = StateObject(wrappedValue: ChapterReaderViewModel(state: state, savedBook: savedBook))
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
            if viewModel.readableChapters.isEmpty {
                await viewModel.loadTOCAndOpen(interaction: browser.interaction)
            } else {
                await viewModel.loadCurrentChapter(
                    bypassCache: false,
                    preserveSavedPage: true,
                    interaction: browser.interaction
                )
            }
        }
        .onChange(of: viewModel.currentIndex) { newIndex in
            viewModel.sliderValue = Double(newIndex)
            let goLast = viewModel.openAtLastPage
            viewModel.openAtLastPage = false
            Task {
                await viewModel.loadCurrentChapter(
                    bypassCache: false,
                    preserveSavedPage: false,
                    startAtLastPage: goLast,
                    interaction: browser.interaction
                )
            }
        }
        .onChange(of: viewModel.layoutFingerprint) { _ in
            viewModel.repaginate(preserveOffset: true, startAtLastPage: false)
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                viewModel.persistCurrentPosition()
            }
        }
        .sheet(isPresented: $showTOC) {
            let _ = cacheManager.cacheRevision
            let cachedIDs = state.cachedChapterIDs(sourceURL: viewModel.sourceURL, chapters: viewModel.readableChapters)
            ReaderTOCSheet(
                chapters: viewModel.allChapters,
                readableChapters: viewModel.readableChapters,
                cachedIDs: cachedIDs,
                currentIndex: viewModel.currentIndex,
                onSelect: { index in
                    viewModel.selectChapter(at: index)
                    showTOC = false
                    showControls = false
                },
                onRefresh: {
                    Task { await viewModel.refreshTOC(interaction: browser.interaction) }
                }
            )
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsSheet(settings: settings)
        }
        .sheet(isPresented: $showSwitchSource) {
            SwitchSourceSheet(
                state: state,
                title: viewModel.bookTitle,
                author: viewModel.bookAuthor,
                currentSourceURL: viewModel.source?.sourceURL ?? "",
                initialCandidates: []
            ) { candidate in
                Task { await viewModel.applySwitchedSource(candidate, interaction: browser.interaction) }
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
                    Text(viewModel.currentPageIndex == 0 || viewModel.pages.isEmpty ? viewModel.bookTitle : viewModel.displayedChapterTitle)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12))
                .foregroundColor(settings.theme.secondaryTextColor)
                .frame(height: headerHeight)

                ZStack(alignment: .topLeading) {
                    if viewModel.loadingTOC || viewModel.loading {
                        loadingPlaceholderView
                    } else if !viewModel.error.isEmpty {
                        errorPlaceholderView
                    } else if viewModel.pages.indices.contains(viewModel.currentPageIndex) {
                        PageTextView(page: viewModel.pages[viewModel.currentPageIndex])
                            .frame(width: contentSize.width, height: contentSize.height)
                            .offset(x: dragOffset)
                    }
                }
                .frame(width: contentSize.width, height: contentSize.height, alignment: .topLeading)

                HStack(spacing: 10) {
                    if !viewModel.readableChapters.isEmpty {
                        Text(viewModel.bookProgressText)
                    }
                    Spacer(minLength: 8)
                    if !viewModel.pages.isEmpty {
                        Text("\(viewModel.currentPageIndex + 1) / \(viewModel.pages.count)")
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
                        guard !showControls, !viewModel.loading, viewModel.error.isEmpty else { return }
                        if abs(value.translation.width) > 12 && abs(value.translation.width) > abs(value.translation.height) {
                            dragOffset = max(-80, min(80, value.translation.width * 0.35))
                        }
                    }
                    .onEnded { value in
                        let horizontalDelta = value.translation.width
                        let verticalDelta = value.translation.height
                        let resetDrag = { dragOffset = 0 }
                        if reduceMotion { resetDrag() }
                        else { withAnimation(.easeOut(duration: 0.16), resetDrag) }
                        if abs(horizontalDelta) < 18 && abs(verticalDelta) < 18 {
                            handlePageTap(at: value.location.x, width: geometry.size.width)
                        } else if abs(horizontalDelta) > abs(verticalDelta) && abs(horizontalDelta) >= 30 {
                            if showControls {
                                toggleControls(false)
                            } else if horizontalDelta < 0 {
                                viewModel.turnToNextPage()
                            } else {
                                viewModel.turnToPreviousPage()
                            }
                        }
                    }
            )
            .onAppear { viewModel.updateLayoutSize(contentSize) }
            .onChange(of: contentSize) { viewModel.updateLayoutSize($0) }
        }
    }

    private func toggleControls(_ visible: Bool? = nil) {
        let update = {
            if let visible { showControls = visible }
            else { showControls.toggle() }
        }
        if reduceMotion {
            update()
        } else {
            withAnimation(.easeOut(duration: 0.18), update)
        }
    }

    private func handlePageTap(at x: CGFloat, width: CGFloat) {
        if showControls {
            toggleControls(false)
            return
        }
        guard !viewModel.loading, viewModel.error.isEmpty else {
            toggleControls()
            return
        }
        if x < width * 0.33 {
            viewModel.turnToPreviousPage()
        } else if x > width * 0.67 {
            viewModel.turnToNextPage()
        } else {
            toggleControls()
        }
    }

    // MARK: - Scroll Reading View

    private var scrollReaderView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !viewModel.displayedChapterTitle.isEmpty {
                    Text(viewModel.displayedChapterTitle)
                        .font(.system(size: settings.fontSize * 1.3, weight: .bold))
                        .foregroundColor(settings.theme.textColor)
                        .lineSpacing(settings.fontSize * 0.3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 28)
                        .padding(.bottom, settings.fontSize * 1.4)
                }

                if viewModel.loadingTOC || viewModel.loading {
                    loadingPlaceholderView.frame(minHeight: 280)
                } else if !viewModel.error.isEmpty {
                    errorPlaceholderView.frame(minHeight: 260)
                } else {
                    LazyVStack(alignment: .leading, spacing: max(settings.fontSize * 0.55, settings.lineSpacing * 0.9)) {
                        ForEach(Array(viewModel.formattedParagraphs.enumerated()), id: \.offset) { _, paragraph in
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
        .id("\(viewModel.source?.sourceURL ?? "")-\(viewModel.currentIndex)")
        .contentShape(Rectangle())
        .onTapGesture {
            toggleControls()
        }
    }

    private var loadingPlaceholderView: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(viewModel.loadingTOC ? "正在加载目录…" : "正在加载正文…")
                .font(.subheadline)
                .foregroundColor(settings.theme.secondaryTextColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var errorPlaceholderView: some View {
        VStack(spacing: 14) {
            Text(viewModel.error)
                .font(.subheadline)
                .foregroundColor(settings.theme.secondaryTextColor)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("重试") {
                    Task {
                        if viewModel.readableChapters.isEmpty {
                            await viewModel.loadTOCAndOpen(interaction: browser.interaction)
                        } else {
                            await viewModel.loadCurrentChapter(
                                bypassCache: true,
                                preserveSavedPage: false,
                                interaction: browser.interaction
                            )
                        }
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
                viewModel.stepChapter(by: -1)
            } label: {
                Text("上一章")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.currentIndex <= 0)

            Button {
                viewModel.stepChapter(by: 1)
            } label: {
                Text(viewModel.currentIndex + 1 < viewModel.readableChapters.count ? "下一章" : "已是末章")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.currentIndex + 1 >= viewModel.readableChapters.count)
        }
        .padding(.top, 24)
    }

    // MARK: - Overlay Controls

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            topControlBar
            Spacer()
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleControls(false)
                }
            bottomControlBar
        }
    }

    private var topControlBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button {
                    viewModel.persistCurrentPosition()
                    state.clearActiveReadingSession()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(settings.theme.textColor)
                        .padding(6)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.currentChapter?.title ?? viewModel.bookTitle)
                        .font(AppTypography.bodyMedium)
                        .foregroundColor(settings.theme.textColor)
                        .lineLimit(1)
                    if let source = viewModel.source {
                        Text(source.name)
                            .font(AppTypography.meta)
                            .foregroundColor(settings.theme.secondaryTextColor)
                            .lineLimit(1)
                    }
                }
                Spacer()

                if viewModel.savedBookID == nil, viewModel.source != nil, viewModel.book != nil {
                    Button {
                        viewModel.addToBookshelf()
                    } label: {
                        Image(systemName: "bookmark.badge.plus")
                            .foregroundColor(settings.theme.textColor)
                    }
                    .accessibilityLabel("加入书架")
                }

                cacheMenu

                Button { showSwitchSource = true } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundColor(settings.theme.textColor)
                }
                .accessibilityLabel("换源")

                Button {
                    Task {
                        await viewModel.loadCurrentChapter(
                            bypassCache: true,
                            preserveSavedPage: false,
                            interaction: browser.interaction
                        )
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundColor(settings.theme.textColor)
                }
                .accessibilityLabel("刷新本章")
            }
            .padding(.horizontal, AppMetrics.pagePadding)
            .padding(.vertical, 12)
            Rectangle()
                .fill(settings.theme.secondaryTextColor.opacity(0.18))
                .frame(height: AppMetrics.hairline)
        }
        .background(settings.theme.barColor.opacity(0.97))
    }

    private var cacheMenu: some View {
        Menu {
            if let progress = cacheManager.progress(for: viewModel.effectiveBookID) {
                Text(progress.summary)
                Button("停止缓存", role: .destructive) {
                    cacheManager.cancel(bookID: viewModel.effectiveBookID)
                }
                Divider()
            }
            if let source = viewModel.source, !viewModel.readableChapters.isEmpty {
                Button("缓存后 50 章") {
                    state.cacheBook(bookID: viewModel.effectiveBookID, title: viewModel.bookTitle, source: source, chapters: viewModel.allChapters, startIndex: viewModel.currentIndex, count: 50, isAuto: false)
                }
                Button("缓存后 200 章") {
                    state.cacheBook(bookID: viewModel.effectiveBookID, title: viewModel.bookTitle, source: source, chapters: viewModel.allChapters, startIndex: viewModel.currentIndex, count: 200, isAuto: false)
                }
                Button("缓存剩余全部") {
                    state.cacheBook(bookID: viewModel.effectiveBookID, title: viewModel.bookTitle, source: source, chapters: viewModel.allChapters, startIndex: viewModel.currentIndex, count: nil, isAuto: false)
                }
            } else {
                Text("当前书源不可用")
            }
        } label: {
            Image(systemName: cacheManager.isCaching(bookID: viewModel.effectiveBookID) ? "arrow.down.circle.fill" : "arrow.down.circle")
                .foregroundColor(cacheManager.isCaching(bookID: viewModel.effectiveBookID) ? .accentColor : .primary)
        }
        .accessibilityLabel("离线缓存")
    }

    private var bottomControlBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(settings.theme.secondaryTextColor.opacity(0.18))
                .frame(height: AppMetrics.hairline)

            VStack(spacing: 12) {
                if viewModel.readableChapters.count > 1 {
                    HStack(spacing: 10) {
                        Text("\(viewModel.currentIndex + 1)/\(viewModel.readableChapters.count)")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(settings.theme.secondaryTextColor)
                        Slider(
                            value: $viewModel.sliderValue,
                            in: 0...Double(max(1, viewModel.readableChapters.count - 1)),
                            step: 1,
                            onEditingChanged: { editing in
                                if !editing { viewModel.commitSliderSelection() }
                            }
                        )
                        .tint(AppPalette.accent)
                        let pct = Int((Double(viewModel.currentIndex + 1) / Double(viewModel.readableChapters.count)) * 100)
                        Text("\(pct)%")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(settings.theme.secondaryTextColor)
                    }
                    .padding(.horizontal, AppMetrics.pagePadding)
                }

                HStack {
                    toolbarButton(title: "上一章", icon: "chevron.backward", disabled: viewModel.currentIndex <= 0) {
                        viewModel.stepChapter(by: -1)
                    }
                    Spacer()
                    toolbarButton(title: "目录", icon: "list.bullet", disabled: viewModel.allChapters.isEmpty) {
                        showTOC = true
                    }
                    Spacer()
                    toolbarButton(title: "设置", icon: "textformat.size", disabled: false) {
                        showSettings = true
                    }
                    Spacer()
                    toolbarButton(title: "下一章", icon: "chevron.forward", disabled: viewModel.currentIndex + 1 >= viewModel.readableChapters.count) {
                        viewModel.stepChapter(by: 1)
                    }
                }
                .padding(.horizontal, 26)
            }
            .padding(.vertical, 14)
        }
        .background(settings.theme.barColor.opacity(0.97))
    }

    private func toolbarButton(title: String, icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                Text(title)
                    .font(AppTypography.meta)
            }
            .foregroundColor(disabled ? settings.theme.secondaryTextColor.opacity(0.4) : settings.theme.textColor)
        }
        .disabled(disabled)
    }
}
