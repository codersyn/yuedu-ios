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

    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [SearchCandidate] = []
    @State private var searching = false
    @State private var searchedCount = 0
    @State private var totalCount = 0
    @State private var searchTask: Task<Void, Never>?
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
                            if let durationMs = MultiSourceSearch.displayDurationMs(
                                for: candidate.source,
                                reports: state.checkReports,
                                fallbackDurationMs: candidate.responseDurationMs
                            ), let formatted = SourceCheckReport.formatDuration(durationMs) {
                                let tint = latencyTint(for: durationMs)
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(tint)
                                        .frame(width: 6, height: 6)
                                    Text(formatted)
                                        .font(.caption2.weight(.medium).monospacedDigit())
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(tint.opacity(0.12))
                                .foregroundColor(tint)
                                .clipShape(Capsule())
                                .fixedSize()
                            }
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
                    candidates = MultiSourceSearch.sortCandidates(initialCandidates, reports: state.checkReports)
                    startSearch()
                }
            }
            .onDisappear { searchTask?.cancel() }
        }
    }

    private func latencyTint(for durationMs: Int) -> Color {
        if durationMs < 1500 { return .green }
        if durationMs < 4000 { return .orange }
        return .red
    }

    private func startSearch() {
        searchTask?.cancel()
        let reports = state.checkReports
        let searchable = MultiSourceSearch.searchableSources(state.enabledTextSources, reports: reports)
        let cookies = state.cookieStorages(for: searchable)
        let interaction = browser.automaticOnlyInteraction
        totalCount = searchable.count
        searchedCount = 0
        searching = true
        let targetTitle = AggregatedBook.normalizeTitle(title)
        let targetAuthor = AggregatedBook.normalizeAuthor(author)

        searchTask = Task {
            await MultiSourceSearch.run(
                keyword: title,
                sources: searchable,
                reports: reports,
                includeUnusable: false,
                maxConcurrency: 12,
                perSourceTimeout: 8,
                cookieStorages: cookies,
                interaction: interaction
            ) { source, books, elapsedMs in
                let matched = books.first { book in
                    let t = AggregatedBook.normalizeTitle(book.title)
                    let a = AggregatedBook.normalizeAuthor(book.author)
                    guard t == targetTitle else { return false }
                    return targetAuthor.isEmpty || a.isEmpty || a == targetAuthor
                } ?? books.first { book in
                    AggregatedBook.normalizeTitle(book.title) == targetTitle
                }
                await MainActor.run {
                    searchedCount += 1
                    if let matched, !candidates.contains(where: { $0.source.sourceURL == source.sourceURL }) {
                        candidates.append(SearchCandidate(source: source, book: matched, responseDurationMs: elapsedMs))
                        candidates = MultiSourceSearch.sortCandidates(candidates, reports: reports)
                    }
                }
            }
            await MainActor.run { searching = false }
        }
    }
}
