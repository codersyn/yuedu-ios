import SwiftUI
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct SwitchSourceSheet: View {
    @ObservedObject var state: AppState
    let title: String
    let author: String
    let currentSourceURL: String
    let initialCandidates: [SearchCandidate]
    let onSelect: (SearchCandidate) -> Void

    private static let fallbackBatchSize = 40
    private static let maxConcurrency = 8
    private static let perSourceTimeout: TimeInterval = 6

    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [SearchCandidate] = []
    @State private var searching = false
    @State private var searchedCount = 0
    @State private var totalCount = 0
    @State private var authorRelatedQueue: [SourceRecord] = []
    @State private var fallbackQueue: [SourceRecord] = []
    @State private var initialized = false
    @State private var searchTask: Task<Void, Never>?
    @State private var uiRefreshTask: Task<Void, Never>?
    @StateObject private var browser = ReaderBrowserController()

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
                            .tint(AppPalette.accent)
                        Text("正在检索 \(searchedCount)/\(totalCount) 个关联书源…")
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(AppPalette.secondaryInk)
                    }
                    .listRowBackground(AppPalette.surfaceSubtle)
                    .listRowSeparatorTint(AppPalette.divider)
                }
                if candidates.isEmpty && !searching {
                    Text("未找到与《\(title)》（\(author.isEmpty ? "未知作者" : author)）匹配的书源")
                        .font(AppTypography.body)
                        .foregroundColor(AppPalette.secondaryInk)
                        .listRowBackground(AppPalette.canvas)
                }
                if !candidates.isEmpty {
                    Section {
                        ForEach(candidates) { candidate in
                            let isCurrent = candidate.source.sourceURL == currentSourceURL
                            Button {
                                onSelect(candidate)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 8) {
                                            Text(candidate.source.name)
                                                .font(AppTypography.title)
                                                .foregroundColor(isCurrent ? AppPalette.accent : AppPalette.ink)
                                                .lineLimit(1)
                                            if isCurrent {
                                                Text("当前使用")
                                                    .font(AppTypography.metaMedium)
                                                    .foregroundColor(AppPalette.accent)
                                            }
                                        }
                                        Text("\(candidate.book.title) · \(candidate.book.author.isEmpty ? "未知作者" : candidate.book.author)")
                                            .font(AppTypography.meta)
                                            .foregroundColor(AppPalette.secondaryInk)
                                            .lineLimit(1)
                                        if !candidate.book.lastChapter.isEmpty {
                                            Text("最新：\(candidate.book.lastChapter)")
                                                .font(AppTypography.meta)
                                                .foregroundColor(AppPalette.secondaryInk)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if let durationMs = MultiSourceSearch.displayDurationMs(
                                        for: candidate.source,
                                        reports: state.checkReports,
                                        fallbackDurationMs: candidate.responseDurationMs
                                    ), let formatted = SourceCheckReport.formatDuration(durationMs) {
                                        LatencyStatusView(
                                            durationText: formatted,
                                            tint: AppPalette.latencyColor(for: durationMs)
                                        )
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 11, leading: AppMetrics.pagePadding, bottom: 11, trailing: AppMetrics.pagePadding))
                            .listRowBackground(AppPalette.canvas)
                            .listRowSeparatorTint(AppPalette.divider)
                        }
                    } header: {
                        Text(author.isEmpty ? "已匹配书源（按延迟排序）" : "已匹配「\(author)」书源（按延迟排序）")
                            .font(AppTypography.metaMedium)
                            .foregroundColor(AppPalette.secondaryInk)
                            .textCase(nil)
                    }
                }
                if !searching && !authorRelatedQueue.isEmpty {
                    Button {
                        searchAuthorRelatedQueue()
                    } label: {
                        HStack {
                            Spacer()
                            Text("搜索该作者其他关联源（\(authorRelatedQueue.count) 个）")
                                .font(AppTypography.bodyMedium)
                                .foregroundColor(AppPalette.accent)
                            Spacer()
                        }
                    }
                    .listRowBackground(AppPalette.canvas)
                    .listRowSeparatorTint(AppPalette.divider)
                }
                if !searching && !fallbackQueue.isEmpty {
                    Button {
                        searchNextFallbackBatch()
                    } label: {
                        HStack {
                            Spacer()
                            Text("扩展搜索其他书源（剩余 \(fallbackQueue.count) 个）")
                                .font(AppTypography.bodyMedium)
                                .foregroundColor(AppPalette.accent)
                            Spacer()
                        }
                    }
                    .listRowBackground(AppPalette.canvas)
                    .listRowSeparatorTint(AppPalette.divider)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(AppPalette.canvas)
            .navigationTitle("换源 · \(title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if searching {
                        Button("停止") { stopSearch() }
                    } else if !authorRelatedQueue.isEmpty {
                        Button("搜同作者源") { searchAuthorRelatedQueue() }
                    } else if !fallbackQueue.isEmpty {
                        Button("扩展搜索") { searchNextFallbackBatch() }
                    }
                }
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                setupInitialCandidatesAndQueues()
            }
            .onDisappear { stopSearch() }
        }
    }

    private func stopSearch() {
        searchTask?.cancel()
        searchTask = nil
        uiRefreshTask?.cancel()
        uiRefreshTask = nil
        searching = false
    }

    private func setupInitialCandidatesAndQueues() {
        let reports = state.checkReports
        let combined = initialCandidates + state.cachedCandidates(title: title, author: author)
        candidates = MultiSourceSearch.filterMatchingCandidates(
            combined,
            title: title,
            author: author,
            reports: reports
        )
        let excluded = Set(candidates.map(\.source.sourceURL))
        let preferredGroup = state.source(forURL: currentSourceURL)?.group ?? ""
        let queues = MultiSourceSearch.switchSourceQueue(
            allSources: state.enabledTextSources,
            authorSourceURLs: state.authorRelatedSourceURLs(for: author),
            preferredGroup: preferredGroup,
            excludedURLs: excluded,
            reports: reports
        )
        authorRelatedQueue = queues.authorRelated
        fallbackQueue = queues.fallback

        let hasAlternate = candidates.contains { $0.source.sourceURL != currentSourceURL }
        if hasAlternate {
            return
        }
        if !authorRelatedQueue.isEmpty {
            searchAuthorRelatedQueue()
        } else if !fallbackQueue.isEmpty {
            searchNextFallbackBatch()
        }
    }

    private func searchAuthorRelatedQueue() {
        guard !authorRelatedQueue.isEmpty else { return }
        let batch = authorRelatedQueue
        authorRelatedQueue = []
        runSearchBatch(batch)
    }

    private func searchNextFallbackBatch() {
        guard !fallbackQueue.isEmpty else { return }
        let count = min(Self.fallbackBatchSize, fallbackQueue.count)
        let batch = Array(fallbackQueue.prefix(count))
        fallbackQueue.removeFirst(count)
        runSearchBatch(batch)
    }

    private func runSearchBatch(_ batch: [SourceRecord]) {
        guard !batch.isEmpty else { return }
        stopSearch()

        let reports = state.checkReports
        searchedCount = 0
        totalCount = batch.count
        searching = true

        let cookies = state.existingCookieStorages(for: batch)
        let interaction = browser.automaticOnlyInteraction
        let queryTitle = title
        let bookTitle = title
        let bookAuthor = author
        let collector = SwitchSourceCollector()

        uiRefreshTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { break }
                let (progress, newMatches) = await collector.drain()
                searchedCount += progress
                if !newMatches.isEmpty {
                    appendAndSortCandidates(newMatches, reports: reports)
                }
            }
        }

        searchTask = Task.detached(priority: .userInitiated) {
            await MultiSourceSearch.run(
                keyword: queryTitle,
                sources: batch,
                reports: reports,
                includeUnusable: true,
                maxConcurrency: Self.maxConcurrency,
                perSourceTimeout: Self.perSourceTimeout,
                cookieStorages: cookies,
                interaction: interaction
            ) { source, books, elapsedMs in
                let matched = books.first {
                    MultiSourceSearch.matchesBook($0, title: bookTitle, author: bookAuthor)
                }
                let candidate = matched.map {
                    SearchCandidate(source: source, book: $0, responseDurationMs: elapsedMs)
                }
                if !Task.isCancelled, await collector.record(candidate) {
                    let (progress, immediateMatches) = await collector.drain()
                    await MainActor.run {
                        guard searchTask != nil else { return }
                        searchedCount += progress
                        appendAndSortCandidates(immediateMatches, reports: reports)
                    }
                }
            }
            guard !Task.isCancelled else { return }
            let (remainingProgress, remainingMatches) = await collector.drain()
            await MainActor.run {
                uiRefreshTask?.cancel()
                uiRefreshTask = nil
                searchedCount += remainingProgress
                if !remainingMatches.isEmpty {
                    appendAndSortCandidates(remainingMatches, reports: reports)
                }
                searching = false
            }
        }
    }

    private func appendAndSortCandidates(_ incoming: [SearchCandidate], reports: [String: SourceCheckReport]) {
        var existingURLs = Set(candidates.map(\.source.sourceURL))
        var appended = false
        for item in incoming where existingURLs.insert(item.source.sourceURL).inserted {
            candidates.append(item)
            appended = true
        }
        if appended {
            candidates = MultiSourceSearch.sortCandidates(candidates, reports: reports)
            state.recordBookCandidates(title: title, author: author, candidates: candidates)
        }
    }
}

private actor SwitchSourceCollector {
    private var completed = 0
    private var pending: [SearchCandidate] = []
    private var publishedFirst = false

    func record(_ candidate: SearchCandidate?) -> Bool {
        completed += 1
        guard let candidate else { return false }
        pending.append(candidate)
        if !publishedFirst {
            publishedFirst = true
            return true
        }
        return false
    }

    func drain() -> (Int, [SearchCandidate]) {
        let count = completed
        let items = pending
        completed = 0
        pending = []
        return (count, items)
    }
}
