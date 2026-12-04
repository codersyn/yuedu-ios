import SwiftUI
import UIKit
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct DiscoverSearchView: View {
    private static let batchSize = 500
    private static let maxVisibleResults = 200
    private static let maxConcurrency = 12
    private static let perSourceTimeout: TimeInterval = 5

    @ObservedObject var state: AppState
    @State private var keyword = ""
    @State private var searching = false
    @State private var searchedCount = 0
    @State private var totalCount = 0
    @State private var results: [AggregatedBook] = []
    @State private var totalMatchedBooks = 0
    @State private var cachedGroups: [String] = []
    @State private var cachedTargetSources: [SourceRecord] = []
    @State private var searchQueue: [SourceRecord] = []
    @State private var nextBatchStart = 0
    @State private var activeQuery = ""
    @State private var activeReports: [String: SourceCheckReport] = [:]
    @State private var activeAggregator: SearchAggregator?
    @State private var uiRefreshTask: Task<Void, Never>?
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedGroup: String = ""
    @FocusState private var searchFocused: Bool
    @StateObject private var browser = ReaderBrowserController()

    init(state: AppState) {
        self.state = state
    }

    private func refreshSourceMetadata() {
        let enabled = state.enabledTextSources
        cachedGroups = Array(Set(enabled.map(\.group).filter { !$0.isEmpty })).sorted()
        let filtered = selectedGroup.isEmpty ? enabled : enabled.filter { $0.group == selectedGroup }
        cachedTargetSources = MultiSourceSearch.searchableSources(filtered, reports: state.checkReports)
    }

    private var groupTabItems: [EditorialUnderlineTabs.Item] {
        [EditorialUnderlineTabs.Item(title: "全部书源", value: "")]
            + cachedGroups.map { EditorialUnderlineTabs.Item(title: $0, value: $0) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                Rectangle()
                    .fill(AppPalette.divider)
                    .frame(height: AppMetrics.hairline)

                if !cachedGroups.isEmpty {
                    EditorialUnderlineTabs(items: groupTabItems, selection: $selectedGroup)
                }

                if searching {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(AppPalette.accent)
                        Text("正在搜索 \(searchedCount)/\(totalCount) 个书源 · 已匹配 \(results.count) 本")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(AppPalette.secondaryInk)
                        Spacer()
                        Button("停止") { stopSearch() }
                            .font(AppTypography.metaMedium)
                            .foregroundColor(AppPalette.accent)
                    }
                    .padding(.horizontal, AppMetrics.pagePadding)
                    .padding(.vertical, 9)
                    .background(AppPalette.surfaceSubtle)

                    Rectangle()
                        .fill(AppPalette.divider)
                        .frame(height: AppMetrics.hairline)
                } else if nextBatchStart < searchQueue.count {
                    HStack(spacing: 10) {
                        Text("已搜索前 \(nextBatchStart) 个书源，还有 \(searchQueue.count - nextBatchStart) 个未搜索")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(AppPalette.secondaryInk)
                        Spacer()
                        Button("继续搜索") { runNextBatch() }
                            .font(AppTypography.metaMedium)
                            .foregroundColor(AppPalette.accent)
                    }
                    .padding(.horizontal, AppMetrics.pagePadding)
                    .padding(.vertical, 9)
                    .background(AppPalette.surfaceSubtle)

                    Rectangle()
                        .fill(AppPalette.divider)
                        .frame(height: AppMetrics.hairline)
                }

                if state.enabledTextSources.isEmpty {
                    emptySourcesState
                } else if results.isEmpty && !searching {
                    emptyResultsState
                } else {
                    List {
                        ForEach(results) { item in
                            if let primary = item.candidates.first {
                                NavigationLink {
                                    BookDetailView(
                                        state: state,
                                        source: primary.source,
                                        book: primary.book,
                                        alternateCandidates: item.candidates
                                    )
                                } label: {
                                    searchRow(item)
                                }
                                .listRowInsets(EdgeInsets(top: 12, leading: AppMetrics.pagePadding, bottom: 12, trailing: AppMetrics.pagePadding))
                                .listRowBackground(AppPalette.canvas)
                                .listRowSeparatorTint(AppPalette.divider)
                            }
                        }
                        if !searching && totalMatchedBooks > results.count {
                            Text("已按关键词相关性优先展示前 \(results.count) 本（共匹配 \(totalMatchedBooks) 本）")
                                .font(AppTypography.meta.monospacedDigit())
                                .foregroundColor(AppPalette.secondaryInk)
                                .listRowBackground(AppPalette.canvas)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(AppPalette.canvas)
            .navigationTitle("搜书")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { refreshSourceMetadata() }
            .onChange(of: state.sources.count) { _ in refreshSourceMetadata() }
            .onChange(of: state.checkReports.count) { _ in refreshSourceMetadata() }
            .onChange(of: selectedGroup) { _ in refreshSourceMetadata() }
            .onDisappear { stopSearch() }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(searchFocused ? AppPalette.accent : AppPalette.secondaryInk)
                TextField("输入书名或作者", text: $keyword)
                    .font(AppTypography.body)
                    .foregroundColor(AppPalette.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        searchFocused = false
                        startSearch()
                    }
                if !keyword.isEmpty {
                    Button {
                        keyword = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(AppPalette.secondaryInk)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(AppPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(searchFocused ? AppPalette.accent : AppPalette.divider, lineWidth: 1)
            )

            if searching {
                Button {
                    searchFocused = false
                    stopSearch()
                } label: {
                    Text("停止")
                        .font(AppTypography.bodyMedium)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(AppPalette.surfaceSubtle)
                        .foregroundColor(AppPalette.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                let disabled = keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cachedTargetSources.isEmpty
                Button {
                    searchFocused = false
                    startSearch()
                } label: {
                    Text("搜索")
                        .font(AppTypography.bodyMedium)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(disabled ? AppPalette.surfaceSubtle : AppPalette.accent)
                        .foregroundColor(disabled ? AppPalette.secondaryInk : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(disabled)
            }
        }
        .padding(.horizontal, AppMetrics.pagePadding)
        .padding(.vertical, 10)
        .background(AppPalette.canvas)
    }

    private func searchRow(_ item: AggregatedBook) -> some View {
        HStack(alignment: .top, spacing: 14) {
            BookCoverView(url: item.coverURL, title: item.title, width: 54, height: 76)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.title)
                        .font(AppTypography.title)
                        .foregroundColor(AppPalette.ink)
                        .lineLimit(1)
                    Spacer()
                    Text("\(item.candidates.count) 源")
                        .font(AppTypography.metaMedium.monospacedDigit())
                        .foregroundColor(AppPalette.accent)
                        .fixedSize()
                }
                if !item.author.isEmpty || !item.kind.isEmpty {
                    HStack(spacing: 6) {
                        if !item.author.isEmpty { Text(item.author) }
                        if !item.author.isEmpty && !item.kind.isEmpty { Text("·") }
                        if !item.kind.isEmpty { Text(item.kind) }
                    }
                    .font(AppTypography.meta)
                    .foregroundColor(AppPalette.secondaryInk)
                    .lineLimit(1)
                }

                if !item.intro.isEmpty {
                    Text(item.intro)
                        .font(AppTypography.body)
                        .foregroundColor(AppPalette.secondaryInk)
                        .lineLimit(2)
                }
                if !item.lastChapter.isEmpty {
                    Text("最新：\(item.lastChapter)")
                        .font(AppTypography.meta)
                        .foregroundColor(AppPalette.secondaryInk)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var emptySourcesState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "tray")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(AppPalette.accent.opacity(0.75))
            Text("没有启用的书源")
                .font(AppTypography.emptyTitle)
                .foregroundColor(AppPalette.ink)
            Text("先在「书源」页面导入并启用书源，再开始聚合搜书。")
                .font(AppTypography.body)
                .foregroundColor(AppPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Button {
                state.selectedTab = .sources
            } label: {
                Text("前往导入书源")
                    .font(AppTypography.bodyMedium)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(AppPalette.accent)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding()
    }

    private var emptyResultsState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 36, weight: .light))
                .foregroundColor(AppPalette.secondaryInk.opacity(0.6))
            Text(searchedCount > 0 ? "未找到与「\(activeQuery)」相关的书籍，请检查书名或更换关键词" : "输入书名或作者，聚合搜索 \(cachedTargetSources.count) 个书源")
                .font(AppTypography.body)
                .foregroundColor(AppPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func stopSearch() {
        searchTask?.cancel()
        searchTask = nil
        uiRefreshTask?.cancel()
        uiRefreshTask = nil
        searching = false
        if !results.isEmpty {
            state.recordAggregatedBooks(results)
        }
    }

    private func startSearch() {
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        stopSearch()
        refreshSourceMetadata()
        let queue = cachedTargetSources
        guard !queue.isEmpty else { return }

        searchQueue = queue
        nextBatchStart = 0
        results = []
        searchedCount = 0
        totalMatchedBooks = 0
        activeQuery = query
        activeReports = state.checkReports
        activeAggregator = SearchAggregator(
            query: query,
            sources: queue,
            reports: activeReports,
            maxVisibleResults: Self.maxVisibleResults
        )
        runNextBatch()
    }

    private func runNextBatch() {
        guard let aggregator = activeAggregator, nextBatchStart < searchQueue.count else { return }
        searchTask?.cancel()
        uiRefreshTask?.cancel()

        let end = min(nextBatchStart + Self.batchSize, searchQueue.count)
        let batch = Array(searchQueue[nextBatchStart..<end])
        nextBatchStart = end
        totalCount = end
        searching = true

        let query = activeQuery
        let reports = activeReports
        let cookies = state.existingCookieStorages(for: batch)
        let interaction = browser.automaticOnlyInteraction

        uiRefreshTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { break }
                let progress = await aggregator.progressCount()
                let snap = await aggregator.snapshot()
                searchedCount = progress
                if let snap {
                    results = snap.books
                    totalMatchedBooks = snap.totalMatchedBooks
                }
            }
        }

        searchTask = Task.detached(priority: .userInitiated) {
            await MultiSourceSearch.run(
                keyword: query,
                sources: batch,
                reports: reports,
                includeUnusable: true,
                maxConcurrency: Self.maxConcurrency,
                perSourceTimeout: Self.perSourceTimeout,
                cookieStorages: cookies,
                interaction: interaction
            ) { source, books, elapsedMs in
                let publishNow = await aggregator.ingest(source: source, books: books, elapsedMs: elapsedMs)
                if publishNow, !Task.isCancelled, let snap = await aggregator.snapshot(force: true) {
                    await MainActor.run {
                        guard searchTask != nil else { return }
                        searchedCount = snap.searchedCount
                        results = snap.books
                        totalMatchedBooks = snap.totalMatchedBooks
                        state.recordAggregatedBooks(snap.books)
                    }
                }
            }
            guard !Task.isCancelled else { return }
            let finalProgress = await aggregator.progressCount()
            let finalSnap = await aggregator.snapshot(force: true)
            await MainActor.run {
                uiRefreshTask?.cancel()
                uiRefreshTask = nil
                searchedCount = finalSnap?.searchedCount ?? finalProgress
                if let finalSnap {
                    results = finalSnap.books
                    totalMatchedBooks = finalSnap.totalMatchedBooks
                    state.recordAggregatedBooks(finalSnap.books)
                }
                searching = false
            }
        }
    }
}
