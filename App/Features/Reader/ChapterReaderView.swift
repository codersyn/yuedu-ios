import SwiftUI
import UIKit
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct ChapterReaderView: View {
    private enum ReaderSheet: Identifiable {
        case toc
        case settings
        case switchSource
        case themes
        case tts
        case readConfigs

        var id: Int {
            switch self {
            case .toc: return 0
            case .settings: return 1
            case .switchSource: return 2
            case .themes: return 3
            case .tts: return 4
            case .readConfigs: return 5
            }
        }
    }

    @ObservedObject var state: AppState
    @ObservedObject private var settings: ReaderSettings
    @ObservedObject private var cacheManager: BookCacheManager
    @ObservedObject private var readAloud: ReadAloudController
    @StateObject private var viewModel: ChapterReaderViewModel
    @StateObject private var browser = ReaderBrowserController()

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showControls = false
    @State private var activeSheet: ReaderSheet?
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
        self._readAloud = ObservedObject(wrappedValue: state.readAloud)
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
        self._readAloud = ObservedObject(wrappedValue: state.readAloud)
        self._viewModel = StateObject(wrappedValue: ChapterReaderViewModel(state: state, savedBook: savedBook))
    }

    var body: some View {
        ZStack {
            settings.readerBackgroundColor.ignoresSafeArea()

            if settings.useReadConfigColors, let bgImage = settings.activeReadConfigBgImage {
                Image(uiImage: bgImage)
                    .resizable()
                    .scaledToFill()
                    .opacity(settings.activeReadConfigBgAlpha)
                    .ignoresSafeArea()
            }

            if settings.readingMode == .page {
                paginatedReaderView
            } else {
                scrollReaderView
            }

            if readAloud.isActive && !showControls {
                VStack {
                    Spacer()
                    readAloudFloatingBar
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if showControls {
                controlsOverlay
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(settings.readerColorScheme)
        .statusBarHidden(settings.readingMode == .page || !showControls)
        .onAppear {
            state.readAloud.onChapterFinished = { [weak viewModel, weak state] in
                guard let viewModel, let state else { return }
                if viewModel.currentIndex + 1 < viewModel.readableChapters.count {
                    viewModel.pendingAutoReadAloud = true
                    viewModel.stepChapter(by: 1)
                } else {
                    state.readAloud.stop()
                }
            }
        }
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
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .toc:
                let _ = cacheManager.cacheRevision
                let cachedIDs = state.cachedChapterIDs(sourceURL: viewModel.sourceURL, chapters: viewModel.readableChapters)
                ReaderTOCSheet(
                    chapters: viewModel.allChapters,
                    readableChapters: viewModel.readableChapters,
                    cachedIDs: cachedIDs,
                    currentIndex: viewModel.currentIndex,
                    onSelect: { index in
                        if readAloud.isActive {
                            viewModel.pendingAutoReadAloud = true
                        }
                        viewModel.selectChapter(at: index)
                        activeSheet = nil
                        showControls = false
                    },
                    onRefresh: {
                        Task { await viewModel.refreshTOC(interaction: browser.interaction) }
                    }
                )
            case .settings:
                ReaderSettingsSheet(
                    state: state,
                    onOpenThemes: { activeSheet = .themes },
                    onOpenTTS: { activeSheet = .tts },
                    onOpenReadConfigs: { activeSheet = .readConfigs }
                )
            case .switchSource:
                SwitchSourceSheet(
                    state: state,
                    title: viewModel.bookTitle,
                    author: viewModel.bookAuthor,
                    currentSourceURL: viewModel.source?.sourceURL ?? "",
                    initialCandidates: []
                ) { candidate in
                    Task { await viewModel.applySwitchedSource(candidate, interaction: browser.interaction) }
                }
            case .themes:
                ThemeManagerView(state: state)
            case .tts:
                TTSManagerView(state: state)
            case .readConfigs:
                ReadConfigManagerView(state: state)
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
            let headerHeight = CGFloat(24 + settings.paddingTop)
            let footerHeight = CGFloat(24 + settings.paddingBottom)
            let contentSize = CGSize(
                width: floor(max(120, geometry.size.width - horizontal * 2)),
                height: floor(max(120, geometry.size.height - headerHeight - footerHeight))
            )

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    HStack {
                        Text(viewModel.currentPageIndex == 0 || viewModel.pages.isEmpty ? viewModel.bookTitle : viewModel.displayedChapterTitle)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 12))
                    .foregroundColor(settings.readerSecondaryTextColor)
                    .padding(.bottom, 6)
                    if settings.showHeaderLine {
                        Rectangle()
                            .fill(settings.readerSecondaryTextColor.opacity(0.25))
                            .frame(height: AppMetrics.hairline)
                    }
                }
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

                VStack(spacing: 0) {
                    if settings.showFooterLine {
                        Rectangle()
                            .fill(settings.readerSecondaryTextColor.opacity(0.25))
                            .frame(height: AppMetrics.hairline)
                    }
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
                    .foregroundColor(settings.readerSecondaryTextColor)
                    .padding(.top, 6)
                    Spacer(minLength: 0)
                }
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
        let typography = settings.typographyConfig
        let titlePointSize = max(settings.fontSize, settings.fontSize + settings.titleSizeOffset)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !viewModel.displayedChapterTitle.isEmpty, typography.titleMode != 2 {
                    Text(viewModel.displayedChapterTitle)
                        .font(.system(size: titlePointSize, weight: .bold))
                        .foregroundColor(settings.readerTextColor)
                        .lineSpacing(settings.fontSize * 0.28)
                        .multilineTextAlignment(typography.titleMode == 1 ? .center : .leading)
                        .frame(maxWidth: .infinity, alignment: typography.titleMode == 1 ? .center : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, CGFloat(12 + settings.titleTopSpacing))
                        .padding(.bottom, CGFloat(max(8, settings.titleBottomSpacing > 0 ? Int(settings.titleBottomSpacing) : Int(settings.fontSize * 1.1))))
                }

                if viewModel.loadingTOC || viewModel.loading {
                    loadingPlaceholderView.frame(minHeight: 280)
                } else if !viewModel.error.isEmpty {
                    errorPlaceholderView.frame(minHeight: 260)
                } else {
                    LazyVStack(alignment: .leading, spacing: CGFloat(settings.paragraphSpacing)) {
                        ForEach(Array(viewModel.formattedParagraphs.enumerated()), id: \.offset) { _, paragraph in
                            Text(settings.paragraphIndent + paragraph)
                                .font(.system(size: settings.fontSize, weight: typography.swiftUIBodyWeight))
                                .kerning(settings.fontSize * settings.letterSpacing)
                                .lineSpacing(settings.lineSpacing)
                                .foregroundColor(settings.readerTextColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .textSelection(.enabled)

                    chapterFooterNavigation
                }
            }
            .padding(.horizontal, settings.horizontalMargin)
            .padding(.bottom, readAloud.isActive ? 130 : 48)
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
                .foregroundColor(settings.readerSecondaryTextColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var errorPlaceholderView: some View {
        VStack(spacing: 14) {
            Text(viewModel.error)
                .font(.subheadline)
                .foregroundColor(settings.readerSecondaryTextColor)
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
                Button("换源") { activeSheet = .switchSource }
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

    // MARK: - Read Aloud Floating Bar

    private var readAloudFloatingBar: some View {
        VStack(spacing: 8) {
            Rectangle()
                .fill(settings.readerSecondaryTextColor.opacity(0.18))
                .frame(height: AppMetrics.hairline)

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        activeSheet = .tts
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "headphones")
                                .font(.system(size: 13))
                            Text(readAloud.currentEngineName(using: state.httpTTSEngines))
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11))
                        }
                        .font(AppTypography.metaMedium)
                        .foregroundColor(settings.readerAccentColor)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if readAloud.totalParagraphs > 0 {
                        Text("第 \(readAloud.currentParagraphIndex + 1)/\(readAloud.totalParagraphs) 段")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(settings.readerSecondaryTextColor)
                    }

                    if readAloud.remainingSleepSeconds > 0 {
                        let mins = (readAloud.remainingSleepSeconds + 59) / 60
                        Text("\(mins)分")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(settings.readerAccentColor)
                    }
                }

                if !readAloud.errorMessage.isEmpty {
                    HStack(spacing: 8) {
                        Text(readAloud.errorMessage)
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.statusSlow)
                            .lineLimit(2)
                        Spacer()
                        if readAloud.selectedEngineID != ReadAloudController.systemEngineID {
                            Button("改用系统语音") {
                                readAloud.selectEngine(ReadAloudController.systemEngineID, availableEngines: state.httpTTSEngines)
                            }
                            .font(AppTypography.metaMedium)
                            .foregroundColor(settings.readerAccentColor)
                        }
                    }
                }

                HStack(spacing: 0) {
                    Button {
                        readAloud.previousParagraph()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 16))
                            .frame(width: 40, height: 34)
                    }
                    .disabled(readAloud.currentParagraphIndex <= 0)

                    Spacer()

                    Button {
                        readAloud.togglePlayPause()
                    } label: {
                        Group {
                            if readAloud.isLoadingAudio {
                                ProgressView()
                                    .tint(settings.readerAccentColor)
                            } else {
                                Image(systemName: readAloud.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 28))
                            }
                        }
                        .foregroundColor(settings.readerAccentColor)
                        .frame(width: 44, height: 36)
                    }

                    Spacer()

                    Button {
                        readAloud.nextParagraph()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 16))
                            .frame(width: 40, height: 34)
                    }

                    Spacer()

                    Menu {
                        ForEach([0.8, 1.0, 1.2, 1.5, 1.8, 2.0, 2.2], id: \.self) { value in
                            Button {
                                readAloud.updateSpeed(value, availableEngines: state.httpTTSEngines)
                            } label: {
                                HStack {
                                    Text(String(format: "%.1fx", value))
                                    if abs(readAloud.speed - value) < 0.05 {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Text(String(format: "%.1fx", readAloud.speed))
                            .font(AppTypography.metaMedium.monospacedDigit())
                            .foregroundColor(settings.readerTextColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(settings.readerSecondaryTextColor.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }

                    Spacer()

                    Menu {
                        Button("关闭定时") { readAloud.setSleepTimer(minutes: 0) }
                        Button("15 分钟") { readAloud.setSleepTimer(minutes: 15) }
                        Button("30 分钟") { readAloud.setSleepTimer(minutes: 30) }
                        Button("60 分钟") { readAloud.setSleepTimer(minutes: 60) }
                    } label: {
                        Image(systemName: readAloud.remainingSleepSeconds > 0 ? "moon.zzz.fill" : "moon.zzz")
                            .font(.system(size: 16))
                            .foregroundColor(readAloud.remainingSleepSeconds > 0 ? settings.readerAccentColor : settings.readerTextColor)
                            .frame(width: 36, height: 34)
                    }

                    Spacer()

                    Button {
                        viewModel.pendingAutoReadAloud = false
                        readAloud.stop()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(settings.readerSecondaryTextColor)
                            .frame(width: 36, height: 34)
                    }
                    .accessibilityLabel("停止朗读")
                }
                .foregroundColor(settings.readerTextColor)
            }
            .padding(.horizontal, AppMetrics.pagePadding)
            .padding(.bottom, 10)
        }
        .background(settings.readerBarColor.opacity(0.97))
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
                    viewModel.pendingAutoReadAloud = false
                    readAloud.stop()
                    readAloud.onChapterFinished = nil
                    viewModel.persistCurrentPosition()
                    state.clearActiveReadingSession()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(settings.readerTextColor)
                        .padding(6)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.currentChapter?.title ?? viewModel.bookTitle)
                        .font(AppTypography.bodyMedium)
                        .foregroundColor(settings.readerTextColor)
                        .lineLimit(1)
                    if let source = viewModel.source {
                        Text(source.name)
                            .font(AppTypography.meta)
                            .foregroundColor(settings.readerSecondaryTextColor)
                            .lineLimit(1)
                    }
                }
                Spacer()

                if viewModel.savedBookID == nil, viewModel.source != nil, viewModel.book != nil {
                    Button {
                        viewModel.addToBookshelf()
                    } label: {
                        Image(systemName: "bookmark.badge.plus")
                            .foregroundColor(settings.readerTextColor)
                    }
                    .accessibilityLabel("加入书架")
                }

                cacheMenu

                Button { activeSheet = .switchSource } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundColor(settings.readerTextColor)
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
                        .foregroundColor(settings.readerTextColor)
                }
                .accessibilityLabel("刷新本章")
            }
            .padding(.horizontal, AppMetrics.pagePadding)
            .padding(.vertical, 12)
            Rectangle()
                .fill(settings.readerSecondaryTextColor.opacity(0.18))
                .frame(height: AppMetrics.hairline)
        }
        .background(settings.readerBarColor.opacity(0.97))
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
                .foregroundColor(cacheManager.isCaching(bookID: viewModel.effectiveBookID) ? settings.readerAccentColor : settings.readerTextColor)
        }
        .accessibilityLabel("离线缓存")
    }

    private var bottomControlBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(settings.readerSecondaryTextColor.opacity(0.18))
                .frame(height: AppMetrics.hairline)

            VStack(spacing: 12) {
                if viewModel.readableChapters.count > 1 {
                    HStack(spacing: 10) {
                        Text("\(viewModel.currentIndex + 1)/\(viewModel.readableChapters.count)")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(settings.readerSecondaryTextColor)
                        Slider(
                            value: $viewModel.sliderValue,
                            in: 0...Double(max(1, viewModel.readableChapters.count - 1)),
                            step: 1,
                            onEditingChanged: { editing in
                                if !editing { viewModel.commitSliderSelection() }
                            }
                        )
                        .tint(settings.readerAccentColor)
                        let pct = Int((Double(viewModel.currentIndex + 1) / Double(viewModel.readableChapters.count)) * 100)
                        Text("\(pct)%")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(settings.readerSecondaryTextColor)
                    }
                    .padding(.horizontal, AppMetrics.pagePadding)
                }

                HStack {
                    toolbarButton(title: "上一章", icon: "chevron.backward", disabled: viewModel.currentIndex <= 0) {
                        viewModel.stepChapter(by: -1)
                    }
                    Spacer()
                    toolbarButton(title: "目录", icon: "list.bullet", disabled: viewModel.allChapters.isEmpty) {
                        activeSheet = .toc
                    }
                    Spacer()
                    toolbarButton(
                        title: readAloud.isActive ? "朗读中" : "朗读",
                        icon: readAloud.isActive ? "headphones.circle.fill" : "headphones",
                        disabled: viewModel.contentText.isEmpty && !viewModel.loading,
                        highlighted: readAloud.isActive
                    ) {
                        if readAloud.isActive {
                            toggleControls(false)
                        } else {
                            viewModel.startReadAloudFromCurrentChapter()
                            toggleControls(false)
                        }
                    }
                    Spacer()
                    toolbarButton(title: "设置", icon: "textformat.size", disabled: false) {
                        activeSheet = .settings
                    }
                    Spacer()
                    toolbarButton(title: "下一章", icon: "chevron.forward", disabled: viewModel.currentIndex + 1 >= viewModel.readableChapters.count) {
                        viewModel.stepChapter(by: 1)
                    }
                }
                .padding(.horizontal, 18)
            }
            .padding(.vertical, 14)
        }
        .background(settings.readerBarColor.opacity(0.97))
    }

    private func toolbarButton(
        title: String,
        icon: String,
        disabled: Bool,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                Text(title)
                    .font(AppTypography.meta)
            }
            .foregroundColor(
                disabled
                    ? settings.readerSecondaryTextColor.opacity(0.4)
                    : (highlighted ? settings.readerAccentColor : settings.readerTextColor)
            )
        }
        .disabled(disabled)
    }
}
