import SwiftUI

struct SourceSearchView: View {
    let source: SourceRecord
    var onStatus: (String) -> Void = { _ in }
    @State private var keyword = ""
    @State private var books: [ReaderBook] = []
    @State private var error = ""
    @State private var busy = false
    @State private var page = 1
    @State private var searched = ""
    @State private var reader: BookReader
    init(source: SourceRecord, onStatus: @escaping (String) -> Void = { _ in }) {
        self.source = source; self.onStatus = onStatus
        _reader = State(initialValue: BookReader(source: source))
    }
    var body: some View {
        List {
            Section {
                TextField("书名或作者", text: $keyword).disabled(busy)
                Button("搜索") { search(next: false) }.disabled(busy || keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if busy { ProgressView("正在搜索…") }
                if !error.isEmpty { Text(error).foregroundColor(.secondary) }
            }
            ForEach(books) { book in
                NavigationLink {
                    ChapterListView(source: source, book: book, onStatus: onStatus)
                } label: {
                    VStack(alignment: .leading) {
                        Text(book.title)
                        Text(book.author).font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            if !books.isEmpty {
                Button("加载下一页") { search(next: true) }.disabled(busy)
            }
        }.navigationTitle(source.name)
    }
    private func search(next: Bool) {
        busy = true; error = ""
        onStatus("正在验证搜索")
        if !next { books = []; page = 1; searched = keyword }
        let requested = next ? page + 1 : 1
        Task {
            defer { busy = false }
            do {
                let results = try await reader.search(searched, page: requested)
                var ids = Set(books.map(\.id))
                books += results.filter { ids.insert($0.id).inserted }
                page = requested
                if results.isEmpty { error = "书源返回的本页书籍列表为空，可更换关键词后重试。" }
                onStatus(results.isEmpty ? "本次搜索列表为空" : "本次搜索成功，目录与正文待验证")
            } catch { self.error = ReaderFailure.message(error); onStatus("搜索：" + ReaderFailure.classify(error).rawValue) }
        }
    }
}

struct ChapterListView: View {
    let source: SourceRecord
    let book: ReaderBook
    var onStatus: (String) -> Void = { _ in }
    @State private var chapters: [ReaderChapter] = []
    @State private var busy = true
    @State private var error = ""
    var body: some View {
        List {
            if busy { ProgressView("正在读取目录…") }
            if !error.isEmpty {
                Text(error)
                Button("重试") { Task { await load() } }.disabled(busy)
            }
            ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                NavigationLink(chapter.title) {
                    ChapterReaderView(source: source, chapters: chapters, index: index, onStatus: onStatus)
                }
            }
        }.navigationTitle(book.title).task { await load() }
    }
    private func load() async {
        busy = true; error = ""
        defer { busy = false }
        do {
            chapters = try await BookReader(source: source).chapters(book)
            onStatus("本次目录成功，正文待验证")
        }
        catch { self.error = ReaderFailure.message(error); onStatus("目录：" + ReaderFailure.classify(error).rawValue) }
    }
}

struct ChapterReaderView: View {
    let source: SourceRecord
    let chapters: [ReaderChapter]
    @State var index: Int
    var onStatus: (String) -> Void = { _ in }
    @State private var text = ""
    @State private var error = ""
    @State private var busy = true
    @State private var fontSize = 20.0
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if busy { ProgressView("正在读取正文…").padding() }
                if !error.isEmpty {
                    Text(error).padding()
                    Button("重试") { Task { await load() } }.disabled(busy)
                }
                Text(text).font(.system(size: fontSize)).lineSpacing(8)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    .textSelection(.enabled)
            }.id(index)
            HStack {
                Button("上一章") { index -= 1 }.disabled(busy || index == 0)
                Spacer()
                Button("小字") { fontSize = max(14, fontSize - 2) }
                Button("大字") { fontSize = min(32, fontSize + 2) }
                Spacer()
                Button("下一章") { index += 1 }.disabled(busy || index + 1 >= chapters.count)
            }.padding()
        }.navigationTitle(chapters[index].title).navigationBarTitleDisplayMode(.inline)
            .task(id: index) { await load() }
    }
    private func load() async {
        busy = true; error = ""; text = ""
        let requested = index
        do {
            let content = try await BookReader(source: source).content(chapters[requested])
            guard !Task.isCancelled, requested == index else { return }
            text = content
            onStatus("本次已读到正文：\(chapters[requested].title)")
        } catch {
            guard !Task.isCancelled, requested == index else { return }
            self.error = ReaderFailure.message(error)
            onStatus("正文：" + ReaderFailure.classify(error).rawValue)
        }
        busy = false
    }
}
