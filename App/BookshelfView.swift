import SwiftUI

@MainActor
struct BookshelfView: View {
    @ObservedObject var state: AppState
    @State private var selectedBook: SavedBook?
    @State private var detailBook: SavedBook?
    @State private var showClearCacheConfirm = false

    init(state: AppState) {
        self.state = state
    }

    var body: some View {
        NavigationStack {
            Group {
                if state.bookshelf.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(state.bookshelf) { book in
                            Button {
                                selectedBook = book
                            } label: {
                                bookshelfRow(book)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    state.removeFromBookshelf(id: book.id)
                                } label: {
                                    Label("移除", systemImage: "trash")
                                }
                            }
                            .contextMenu {
                                Button {
                                    selectedBook = book
                                } label: {
                                    Label("继续阅读", systemImage: "book")
                                }
                                Button {
                                    detailBook = book
                                } label: {
                                    Label("书籍详情 / 目录", systemImage: "list.bullet")
                                }
                                Button(role: .destructive) {
                                    state.removeFromBookshelf(id: book.id)
                                } label: {
                                    Label("移出书架", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("书架")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            state.selectedTab = .search
                        } label: {
                            Label("搜索新书", systemImage: "magnifyingglass")
                        }
                        Button {
                            state.selectedTab = .sources
                            state.showImportSheet = true
                        } label: {
                            Label("导入书源", systemImage: "square.and.arrow.down")
                        }
                        Divider()
                        Button(role: .destructive) {
                            showClearCacheConfirm = true
                        } label: {
                            Label("清理章节缓存", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .alert("清理章节缓存", isPresented: $showClearCacheConfirm) {
                Button("取消", role: .cancel) {}
                Button("清理", role: .destructive) { state.clearChapterCache() }
            } message: {
                Text("将清空已缓存的正文内容，不影响书架、阅读进度和已保存书源。")
            }
            .fullScreenCover(item: $selectedBook) { saved in
                ChapterReaderView(state: state, savedBook: saved)
            }
            .navigationDestination(isPresented: Binding(
                get: { detailBook != nil },
                set: { if !$0 { detailBook = nil } }
            )) {
                if let saved = detailBook,
                   let source = state.source(forURL: saved.sourceURL),
                   let readerBook = saved.toReaderBook(cookies: state.cookieStorage(for: saved.sourceURL)) {
                    BookDetailView(state: state, source: source, book: readerBook)
                } else {
                    VStack(spacing: 12) {
                        Text("该书籍所属书源已不存在").foregroundColor(.secondary)
                        if let saved = detailBook {
                            Text(saved.sourceName).font(.caption).foregroundColor(.secondary)
                        }
                    }.padding()
                }
            }
        }
    }

    private func bookshelfRow(_ book: SavedBook) -> some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(url: book.coverURL.flatMap(URL.init(string:)), title: book.title)
            VStack(alignment: .leading, spacing: 5) {
                Text(book.title)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if !book.author.isEmpty {
                        Text(book.author)
                    }
                    if !book.sourceName.isEmpty {
                        Text("·")
                        Text(book.sourceName)
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)

                if !book.currentChapterTitle.isEmpty {
                    Text("读至：\(book.currentChapterTitle)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                } else if !book.lastChapter.isEmpty {
                    Text("最新：\(book.lastChapter)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                if book.totalChapters > 0 {
                    Text("第 \(min(book.currentChapterIndex + 1, book.totalChapters)) / \(book.totalChapters) 章")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "books.vertical")
                .font(.system(size: 48))
                .foregroundColor(.secondary.opacity(0.6))
            Text("书架还是空的")
                .font(.headline)
            Text(state.sources.isEmpty ? "先导入书源，然后搜索你喜欢的书籍开始阅读。" : "点击下方按钮搜索全源书籍并加入书架。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            HStack(spacing: 12) {
                if state.sources.isEmpty {
                    Button("导入书源") {
                        state.selectedTab = .sources
                        state.showImportSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("去搜书") {
                        state.selectedTab = .search
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding()
    }
}
