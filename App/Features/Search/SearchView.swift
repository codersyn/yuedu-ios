import SwiftUI
import UIKit
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct DiscoverSearchView: View {
    @ObservedObject var state: AppState
    @State private var keyword = ""
    @State private var searching = false
    @State private var searchedCount = 0
    @State private var totalCount = 0
    @State private var results: [AggregatedBook] = []
    @State private var pendingBatches: [(SourceRecord, [ReaderBook], Int)] = []
    @State private var flushTask: Task<Void, Never>?
    @State private var hasPublishedFirstResult = false
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedGroup: String = ""
    @FocusState private var searchFocused: Bool
    @StateObject private var browser = ReaderBrowserController()

    init(state: AppState) {
        self.state = state
    }

    private var availableGroups: [String] {
        Array(Set(state.enabledTextSources.map(\.group).filter { !$0.isEmpty })).sorted()
    }

    private var targetSources: [SourceRecord] {
        let enabled = state.enabledTextSources
        let filtered = selectedGroup.isEmpty ? enabled : enabled.filter { $0.group == selectedGroup }
        return MultiSourceSearch.searchableSources(filtered, reports: state.checkReports)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                Divider()

                if !availableGroups.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            groupChip(title: "全部书源", value: "")
                            ForEach(availableGroups, id: \.self) { group in
                                groupChip(title: group, value: group)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }
                    Divider()
                }

                if searching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在搜索 \(searchedCount)/\(totalCount) 个书源，已找到 \(results.count) 本")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("停止") { stopSearch() }
                            .font(.caption)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(Color(UIColor.secondarySystemBackground))
                }

                if state.enabledTextSources.isEmpty {
                    emptySourcesState
                } else if results.isEmpty && !searching {
                    emptyResultsState
                } else {
                    List(results) { item in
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
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("搜书")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { stopSearch() }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("输入书名或作者", text: $keyword)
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
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(UIColor.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            if searching {
                Button("停止") {
                    searchFocused = false
                    stopSearch()
                }
                .buttonStyle(.bordered)
            } else {
                Button("搜索") {
                    searchFocused = false
                    startSearch()
                }
                .buttonStyle(.borderedProminent)
                .disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || targetSources.isEmpty)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private func groupChip(title: String, value: String) -> some View {
        let active = selectedGroup == value
        return Button {
            selectedGroup = value
        } label: {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? Color.accentColor : Color(UIColor.secondarySystemFill))
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
        }
    }

    private func latencyTint(for durationMs: Int) -> Color {
        if durationMs < 1500 { return .green }
        if durationMs < 4000 { return .orange }
        return .red
    }

    private func searchRow(_ item: AggregatedBook) -> some View {
        let primary = item.candidates.first
        let durationMs = primary.flatMap {
            MultiSourceSearch.displayDurationMs(
                for: $0.source,
                reports: state.checkReports,
                fallbackDurationMs: $0.responseDurationMs
            )
        }
        return HStack(alignment: .top, spacing: 12) {
            BookCoverView(url: item.coverURL, title: item.title, width: 52, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 6) {
                    Text(item.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    if let durationMs, let formatted = SourceCheckReport.formatDuration(durationMs) {
                        let tint = latencyTint(for: durationMs)
                        HStack(spacing: 3) {
                            Circle()
                                .fill(tint)
                                .frame(width: 5, height: 5)
                            Text(formatted)
                                .font(.caption2.weight(.medium).monospacedDigit())
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(tint.opacity(0.12))
                        .foregroundColor(tint)
                        .clipShape(Capsule())
                        .fixedSize()
                    }
                    Text("\(item.candidates.count) 源")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.14))
                        .foregroundColor(.accentColor)
                        .clipShape(Capsule())
                        .fixedSize()
                }
                HStack(spacing: 6) {
                    if !item.author.isEmpty { Text(item.author) }
                    if !item.kind.isEmpty {
                        Text("·")
                        Text(item.kind)
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)

                if !item.intro.isEmpty {
                    Text(item.intro)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                if let primary {
                    let suffix = item.lastChapter.isEmpty ? "" : " · 最新：\(item.lastChapter)"
                    Text(primary.source.name + suffix)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var emptySourcesState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "tray")
                .font(.system(size: 44))
                .foregroundColor(.secondary.opacity(0.6))
            Text("没有启用的书源")
                .font(.headline)
            Text("请先在「书源」标签导入并启用书源。")
                .font(.subheadline)
                .foregroundColor(.secondary)
            Button("前往导入书源") {
                state.selectedTab = .sources
                state.showImportSheet = true
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding()
    }

    private var emptyResultsState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 40))
                .foregroundColor(.secondary.opacity(0.5))
            Text(searchedCount > 0 ? "未找到相关书籍，请尝试更换关键词" : "输入书名或作者，聚合搜索 \(targetSources.count) 个书源")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
    }

    private func stopSearch() {
        searchTask?.cancel()
        searchTask = nil
        flushTask?.cancel()
        flushTask = nil
        pendingBatches = []
        searching = false
    }

    private func startSearch() {
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        stopSearch()
        let sources = targetSources
        guard !sources.isEmpty else { return }

        results = []
        pendingBatches = []
        hasPublishedFirstResult = false
        searchedCount = 0
        totalCount = sources.count
        searching = true
        let reports = state.checkReports
        let cookies = state.cookieStorages(for: sources)
        let interaction = browser.automaticOnlyInteraction

        searchTask = Task {
            await MultiSourceSearch.run(
                keyword: query,
                sources: sources,
                reports: reports,
                includeUnusable: false,
                maxConcurrency: 12,
                perSourceTimeout: 8,
                cookieStorages: cookies,
                interaction: interaction
            ) { source, books, elapsedMs in
                await MainActor.run {
                    searchedCount += 1
                    guard !books.isEmpty else { return }
                    pendingBatches.append((source, books, elapsedMs))
                    if !hasPublishedFirstResult {
                        flushPendingResults(query: query, reports: reports)
                    } else if flushTask == nil {
                        flushTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 200_000_000)
                            guard !Task.isCancelled else { return }
                            flushPendingResults(query: query, reports: reports)
                        }
                    }
                }
            }
            await MainActor.run {
                flushTask?.cancel()
                flushTask = nil
                flushPendingResults(query: query, reports: reports)
                searching = false
            }
        }
    }

    private func flushPendingResults(query: String, reports: [String: SourceCheckReport]) {
        flushTask = nil
        guard !pendingBatches.isEmpty else { return }
        let batches = pendingBatches
        pendingBatches = []
        var merged = results
        for (source, books, elapsedMs) in batches {
            MultiSourceSearch.mergeBatch(
                into: &merged,
                source: source,
                incoming: books,
                elapsedMs: elapsedMs,
                reports: reports
            )
        }
        results = MultiSourceSearch.sortBooks(merged, query: query, reports: reports)
        hasPublishedFirstResult = !results.isEmpty
    }
}
