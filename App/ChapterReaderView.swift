import SwiftUI
import UIKit

@MainActor
struct ChapterReaderView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var settings: ReaderSettings
    @Environment(\.dismiss) private var dismiss

    @State private var source: SourceRecord?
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
    @State private var preloadTask: Task<Void, Never>?
    @StateObject private var browser = ReaderBrowserController()

    init(state: AppState, source: SourceRecord, book: ReaderBook, chapters: [ReaderChapter], initialIndex: Int) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
        self._source = State(initialValue: source)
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
    }

    init(state: AppState, savedBook: SavedBook) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
        let resolvedSource = state.source(forURL: savedBook.sourceURL)
        let cookies = state.cookieStorage(for: savedBook.sourceURL)
        let resolvedBook = savedBook.toReaderBook(cookies: cookies)
        let restoredChapters = savedBook.toReaderChapters(cookies: cookies)
        let readable = restoredChapters.filter { !$0.isVolume }
        let clamped = readable.isEmpty ? 0 : min(max(0, savedBook.currentChapterIndex), readable.count - 1)
        self._source = State(initialValue: resolvedSource)
        self._book = State(initialValue: resolvedBook)
        self._allChapters = State(initialValue: restoredChapters)
        self._readableChapters = State(initialValue: readable)
        self._currentIndex = State(initialValue: clamped)
        self._sliderValue = State(initialValue: Double(clamped))
        self._savedBookID = State(initialValue: savedBook.id)
        self._bookTitle = State(initialValue: savedBook.title)
        self._bookAuthor = State(initialValue: savedBook.author)
    }

    private var currentChapter: ReaderChapter? {
        guard readableChapters.indices.contains(currentIndex) else { return nil }
        return readableChapters[currentIndex]
    }

    private var displayedText: String {
        settings.transformText(contentText)
    }

    var body: some View {
        ZStack {
            settings.theme.backgroundColor.ignoresSafeArea()

            contentScrollView

            if showControls {
                controlsOverlay
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(settings.theme.colorScheme)
        .statusBarHidden(!showControls)
        .task {
            if readableChapters.isEmpty {
                await loadTOCAndOpen()
            } else {
                await loadCurrentChapter(bypassCache: false)
            }
        }
        .onChange(of: currentIndex) { newIndex in
            sliderValue = Double(newIndex)
            Task { await loadCurrentChapter(bypassCache: false) }
        }
        .onDisappear {
            preloadTask?.cancel()
        }
        .sheet(isPresented: $showTOC) {
            ReaderTOCSheet(
                chapters: allChapters,
                readableChapters: readableChapters,
                currentIndex: currentIndex,
                onSelect: { index in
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

    private var contentScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let chapter = currentChapter {
                    Text(settings.transformText(chapter.title))
                        .font(.system(size: settings.fontSize + 4, weight: .semibold))
                        .foregroundColor(settings.theme.textColor)
                        .padding(.top, 18)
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
                    VStack(spacing: 14) {
                        Text(error)
                            .font(.subheadline)
                            .foregroundColor(settings.theme.secondaryTextColor)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 12) {
                            Button("重试") {
                                Task {
                                    if readableChapters.isEmpty { await loadTOCAndOpen() }
                                    else { await loadCurrentChapter(bypassCache: true) }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            Button("换源") { showSwitchSource = true }
                                .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 260)
                    .padding(.horizontal, 16)
                } else {
                    Text(displayedText)
                        .font(.system(size: settings.fontSize))
                        .lineSpacing(settings.lineSpacing)
                        .foregroundColor(settings.theme.textColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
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

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                Button {
                    dismiss()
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
                        let saved = SavedBook(book: book, source: source, chapters: allChapters, currentIndex: currentIndex)
                        state.addToBookshelf(saved)
                        savedBookID = saved.id
                    } label: {
                        Image(systemName: "bookmark.badge.plus")
                    }
                    .accessibilityLabel("加入书架")
                }

                Button {
                    showSwitchSource = true
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .accessibilityLabel("换源")

                Button {
                    Task { await loadCurrentChapter(bypassCache: true) }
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
                                    if target != currentIndex { currentIndex = target }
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
            await loadCurrentChapter(bypassCache: false)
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
                state.updateProgress(bookID: savedBookID, chapterIndex: matched, chapterTitle: chapter.title, chapters: fetched)
            }
        } catch {
            self.error = ReaderFailure.message(error)
        }
    }

    private func loadCurrentChapter(bypassCache: Bool) async {
        guard let source, let chapter = currentChapter else {
            if source == nil { error = "当前书源已被移除，请点「换源」。" }
            loading = false
            return
        }
        error = ""
        let requestedIndex = currentIndex

        if let savedBookID {
            state.updateProgress(bookID: savedBookID, chapterIndex: requestedIndex, chapterTitle: chapter.title)
        }

        if !bypassCache, let cached = state.cachedChapter(sourceURL: source.sourceURL, chapterID: chapter.id) {
            contentText = cached
            loading = false
            preloadNextChapter(after: requestedIndex)
            return
        }

        loading = true
        contentText = ""
        do {
            let reader = state.reader(for: source, interaction: browser.interaction)
            let text = try await reader.content(chapter)
            guard !Task.isCancelled, requestedIndex == currentIndex else { return }
            contentText = text
            state.cacheChapter(text, sourceURL: source.sourceURL, chapterID: chapter.id)
            loading = false
            preloadNextChapter(after: requestedIndex)
        } catch {
            guard !Task.isCancelled, requestedIndex == currentIndex else { return }
            self.error = ReaderFailure.message(error)
            loading = false
        }
    }

    private func preloadNextChapter(after index: Int) {
        preloadTask?.cancel()
        guard let source, readableChapters.indices.contains(index + 1) else { return }
        let nextChapter = readableChapters[index + 1]
        if state.cachedChapter(sourceURL: source.sourceURL, chapterID: nextChapter.id) != nil { return }
        let reader = state.reader(for: source, interaction: nil)
        let sourceURL = source.sourceURL
        preloadTask = Task(priority: .utility) {
            guard let text = try? await reader.content(nextChapter), !Task.isCancelled else { return }
            state.cacheChapter(text, sourceURL: sourceURL, chapterID: nextChapter.id)
        }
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
            book = candidate.book
            allChapters = fetched
            readableChapters = readable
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
            await loadCurrentChapter(bypassCache: false)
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
