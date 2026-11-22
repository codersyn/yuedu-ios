import SwiftUI
import UIKit

@MainActor
struct DiscoverSearchView: View {
    @ObservedObject var state: AppState
    @State private var keyword = ""
    @State private var searching = false
    @State private var searchedCount = 0
    @State private var totalCount = 0
    @State private var results: [AggregatedBook] = []
    @State private var indexByKey: [String: Int] = [:]
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedGroup: String = ""
    @FocusState private var searchFocused: Bool

    init(state: AppState) {
        self.state = state
    }

    private var availableGroups: [String] {
        Array(Set(state.enabledTextSources.map(\.group).filter { !$0.isEmpty })).sorted()
    }

    private var targetSources: [SourceRecord] {
        let enabled = state.enabledTextSources
        if selectedGroup.isEmpty { return enabled }
        return enabled.filter { $0.group == selectedGroup }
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

    private func searchRow(_ item: AggregatedBook) -> some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(url: item.coverURL, title: item.title, width: 52, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text("\(item.candidates.count) 源")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.14))
                        .foregroundColor(.accentColor)
                        .clipShape(Capsule())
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
                if !item.lastChapter.isEmpty {
                    Text("最新：\(item.lastChapter)")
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
        searching = false
    }

    private func startSearch() {
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        stopSearch()
        let sources = targetSources
        guard !sources.isEmpty else { return }

        results = []
        indexByKey = [:]
        searchedCount = 0
        totalCount = sources.count
        searching = true

        searchTask = Task {
            await MultiSourceSearch.run(keyword: query, sources: sources, maxConcurrency: 6) { source, books in
                await MainActor.run {
                    searchedCount += 1
                    mergeResults(source: source, books: books, query: query)
                }
            }
            await MainActor.run {
                searching = false
            }
        }
    }

    private func mergeResults(source: SourceRecord, books: [ReaderBook], query: String) {
        let loweredQuery = query.lowercased()
        for book in books {
            let key = AggregatedBook.groupKey(title: book.title, author: book.author)
            let candidate = SearchCandidate(source: source, book: book)
            if let existingIndex = indexByKey[key] {
                if !results[existingIndex].candidates.contains(where: { $0.source.sourceURL == source.sourceURL }) {
                    results[existingIndex].candidates.append(candidate)
                }
                if results[existingIndex].coverURL == nil { results[existingIndex].coverURL = book.coverURL }
                if results[existingIndex].intro.isEmpty { results[existingIndex].intro = book.intro }
                if results[existingIndex].kind.isEmpty { results[existingIndex].kind = book.kind }
                if results[existingIndex].lastChapter.isEmpty { results[existingIndex].lastChapter = book.lastChapter }
            } else {
                let item = AggregatedBook(
                    id: key,
                    title: book.title,
                    author: book.author,
                    coverURL: book.coverURL,
                    intro: book.intro,
                    kind: book.kind,
                    lastChapter: book.lastChapter,
                    candidates: [candidate]
                )
                indexByKey[key] = results.count
                results.append(item)
            }
        }
        results.sort { lhs, rhs in
            let lExact = lhs.title.lowercased() == loweredQuery
            let rExact = rhs.title.lowercased() == loweredQuery
            if lExact != rExact { return lExact }
            let lContains = lhs.title.lowercased().contains(loweredQuery)
            let rContains = rhs.title.lowercased().contains(loweredQuery)
            if lContains != rContains { return lContains }
            if lhs.candidates.count != rhs.candidates.count { return lhs.candidates.count > rhs.candidates.count }
            return lhs.title < rhs.title
        }
        indexByKey = Dictionary(uniqueKeysWithValues: results.enumerated().map { ($0.element.id, $0.offset) })
    }
}
