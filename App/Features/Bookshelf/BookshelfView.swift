import SwiftUI
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct BookshelfView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var cacheManager: BookCacheManager
    @AppStorage("bookshelf.gridLayout") private var isGridLayout = false
    @State private var selectedBook: SavedBook?
    @State private var detailBook: SavedBook?
    @State private var showClearCacheConfirm = false

    init(state: AppState) {
        self.state = state
        self._cacheManager = ObservedObject(wrappedValue: state.cacheManager)
    }

    var body: some View {
        NavigationStack {
            Group {
                if state.bookshelf.isEmpty {
                    emptyState
                } else if isGridLayout {
                    gridWorkspace
                } else {
                    listWorkspace
                }
            }
            .background(AppPalette.canvas)
            .navigationTitle("书架")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !state.bookshelf.isEmpty {
                        Button {
                            isGridLayout.toggle()
                        } label: {
                            Image(systemName: isGridLayout ? "list.bullet" : "square.grid.2x2")
                        }
                        .accessibilityLabel(isGridLayout ? "切换为列表视图" : "切换为书架网格")
                    }

                    Menu {
                        Button {
                            state.selectedTab = .search
                        } label: {
                            Label("搜索新书", systemImage: "magnifyingglass")
                        }
                        Button {
                            state.selectedTab = .sources
                        } label: {
                            Label("导入书源", systemImage: "square.and.arrow.down")
                        }
                        Divider()
                        Button {
                            state.showThemeManager = true
                        } label: {
                            Label("主题外观", systemImage: "paintpalette")
                        }
                        Button {
                            state.showReadConfigManager = true
                        } label: {
                            Label("阅读排版", systemImage: "textformat")
                        }
                        Button {
                            state.showTTSManager = true
                        } label: {
                            Label("朗读引擎", systemImage: "headphones")
                        }
                        Divider()
                        Button {
                            state.cacheAllBookshelfBooks(countPerBook: nil, isAuto: false)
                        } label: {
                            Label("缓存书架全部书籍", systemImage: "arrow.down.circle")
                        }
                        .disabled(state.bookshelf.isEmpty)
                        if !cacheManager.activeTasks.isEmpty {
                            Button(role: .destructive) {
                                cacheManager.cancelAll()
                            } label: {
                                Label("停止全部缓存", systemImage: "xmark.circle")
                            }
                        }
                        Divider()
                        Button(role: .destructive) {
                            showClearCacheConfirm = true
                        } label: {
                            let _ = cacheManager.cacheRevision
                            Label("清理章节缓存（\(state.cacheSizeDescription())）", systemImage: "trash")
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
                        Text("该书籍所属书源已不存在")
                            .font(AppTypography.body)
                            .foregroundColor(AppPalette.secondaryInk)
                        if let saved = detailBook {
                            Text(saved.sourceName)
                                .font(AppTypography.meta)
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppPalette.canvas)
                    .padding()
                }
            }
        }
    }

    private var listWorkspace: some View {
        List {
            if let lead = state.bookshelf.first {
                continueReadingSpotlight(lead)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            state.removeFromBookshelf(id: lead.id)
                        } label: {
                            Label("移除", systemImage: "trash")
                        }
                    }
                    .contextMenu { bookContextMenu(lead) }
            }

            let remaining = Array(state.bookshelf.dropFirst())
            if !remaining.isEmpty {
                Section {
                    ForEach(remaining) { book in
                        Button {
                            selectedBook = book
                        } label: {
                            bookshelfRow(book)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 12, leading: AppMetrics.pagePadding, bottom: 12, trailing: AppMetrics.pagePadding))
                        .listRowBackground(AppPalette.canvas)
                        .listRowSeparatorTint(AppPalette.divider)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                state.removeFromBookshelf(id: book.id)
                            } label: {
                                Label("移除", systemImage: "trash")
                            }
                        }
                        .contextMenu { bookContextMenu(book) }
                    }
                } header: {
                    Text("书架藏书")
                        .font(AppTypography.title)
                        .foregroundColor(AppPalette.ink)
                        .textCase(nil)
                        .padding(.top, 6)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var gridWorkspace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let lead = state.bookshelf.first {
                    continueReadingSpotlight(lead)
                        .contextMenu { bookContextMenu(lead) }
                }

                let columns = [
                    GridItem(.flexible(), spacing: 16),
                    GridItem(.flexible(), spacing: 16),
                    GridItem(.flexible(), spacing: 16)
                ]
                LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                    ForEach(state.bookshelf) { book in
                        Button {
                            selectedBook = book
                        } label: {
                            bookshelfGridItem(book)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { bookContextMenu(book) }
                    }
                }
                .padding(.horizontal, AppMetrics.pagePadding)
                .padding(.bottom, 24)
            }
        }
    }

    private func continueReadingSpotlight(_ book: SavedBook) -> some View {
        let ratio = book.totalChapters > 0
            ? min(1, max(0.02, Double(book.currentChapterIndex + 1) / Double(book.totalChapters)))
            : 0
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                Button {
                    detailBook = book
                } label: {
                    BookCoverView(
                        url: book.coverURL.flatMap(URL.init(string:)),
                        title: book.title,
                        width: 74,
                        height: 104
                    )
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 6) {
                    Text(book.title)
                        .font(AppTypography.bookDisplay)
                        .foregroundColor(AppPalette.ink)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if !book.author.isEmpty {
                            Text(book.author)
                        }
                        if !book.author.isEmpty && !book.sourceName.isEmpty {
                            Text("·")
                        }
                        if !book.sourceName.isEmpty {
                            Text(book.sourceName)
                        }
                    }
                    .font(AppTypography.meta)
                    .foregroundColor(AppPalette.secondaryInk)
                    .lineLimit(1)

                    if !book.currentChapterTitle.isEmpty {
                        Text("读至：\(book.currentChapterTitle)")
                            .font(AppTypography.body)
                            .foregroundColor(AppPalette.ink)
                            .lineLimit(1)
                    } else if !book.lastChapter.isEmpty {
                        Text("最新：\(book.lastChapter)")
                            .font(AppTypography.body)
                            .foregroundColor(AppPalette.secondaryInk)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if let progress = cacheManager.progress(for: book.id) {
                        Text(progress.summary)
                            .font(AppTypography.metaMedium.monospacedDigit())
                            .foregroundColor(AppPalette.accent)
                    } else if book.totalChapters > 0 {
                        let _ = cacheManager.cacheRevision
                        let cached = state.cachedCount(for: book)
                        VStack(alignment: .leading, spacing: 5) {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Rectangle()
                                        .fill(AppPalette.surfaceSubtle)
                                    Rectangle()
                                        .fill(AppPalette.accent)
                                        .frame(width: geo.size.width * ratio)
                                }
                            }
                            .frame(height: 3)
                            .clipShape(Capsule())

                            let progressText = "第 \(min(book.currentChapterIndex + 1, book.totalChapters)) / \(book.totalChapters) 章"
                            Text(cached > 0 ? "\(progressText) · 已缓存 \(cached) 章" : progressText)
                                .font(AppTypography.meta.monospacedDigit())
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                    }

                    Button {
                        selectedBook = book
                    } label: {
                        Text("继续阅读")
                            .font(AppTypography.bodyMedium)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(AppPalette.accent)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, AppMetrics.pagePadding)
            .padding(.vertical, 16)
            .background(AppPalette.surface)

            Rectangle()
                .fill(AppPalette.divider)
                .frame(height: AppMetrics.hairline)
        }
    }

    private func bookshelfRow(_ book: SavedBook) -> some View {
        HStack(alignment: .top, spacing: 14) {
            BookCoverView(url: book.coverURL.flatMap(URL.init(string:)), title: book.title, width: 58, height: 82)
            VStack(alignment: .leading, spacing: 5) {
                Text(book.title)
                    .font(AppTypography.title)
                    .foregroundColor(AppPalette.ink)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if !book.author.isEmpty {
                        Text(book.author)
                    }
                    if !book.author.isEmpty && !book.sourceName.isEmpty {
                        Text("·")
                    }
                    if !book.sourceName.isEmpty {
                        Text(book.sourceName)
                    }
                }
                .font(AppTypography.meta)
                .foregroundColor(AppPalette.secondaryInk)
                .lineLimit(1)

                if !book.currentChapterTitle.isEmpty {
                    Text("读至：\(book.currentChapterTitle)")
                        .font(AppTypography.body)
                        .foregroundColor(AppPalette.secondaryInk)
                        .lineLimit(1)
                } else if !book.lastChapter.isEmpty {
                    Text("最新：\(book.lastChapter)")
                        .font(AppTypography.body)
                        .foregroundColor(AppPalette.secondaryInk)
                        .lineLimit(1)
                }

                if let progress = cacheManager.progress(for: book.id) {
                    Text(progress.summary)
                        .font(AppTypography.metaMedium.monospacedDigit())
                        .foregroundColor(AppPalette.accent)
                } else if book.totalChapters > 0 {
                    let _ = cacheManager.cacheRevision
                    let cached = state.cachedCount(for: book)
                    let progressText = "第 \(min(book.currentChapterIndex + 1, book.totalChapters)) / \(book.totalChapters) 章"
                    Text(cached > 0 ? "\(progressText) · 已缓存 \(cached) 章" : progressText)
                        .font(AppTypography.meta.monospacedDigit())
                        .foregroundColor(AppPalette.secondaryInk)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func bookshelfGridItem(_ book: SavedBook) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            BookCoverView(
                url: book.coverURL.flatMap(URL.init(string:)),
                title: book.title,
                width: 96,
                height: 134
            )
            Text(book.title)
                .font(AppTypography.bodyMedium)
                .foregroundColor(AppPalette.ink)
                .lineLimit(1)

            if let progress = cacheManager.progress(for: book.id) {
                Text(progress.summary)
                    .font(AppTypography.meta.monospacedDigit())
                    .foregroundColor(AppPalette.accent)
                    .lineLimit(1)
            } else if book.totalChapters > 0 {
                Text("\(min(book.currentChapterIndex + 1, book.totalChapters))/\(book.totalChapters) 章")
                    .font(AppTypography.meta.monospacedDigit())
                    .foregroundColor(AppPalette.secondaryInk)
                    .lineLimit(1)
            } else if !book.author.isEmpty {
                Text(book.author)
                    .font(AppTypography.meta)
                    .foregroundColor(AppPalette.secondaryInk)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func bookContextMenu(_ book: SavedBook) -> some View {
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
        if cacheManager.isCaching(bookID: book.id) {
            Button("停止缓存") {
                cacheManager.cancel(bookID: book.id)
            }
        } else {
            Button {
                state.cacheSavedBook(book, count: 50, isAuto: false)
            } label: {
                Label("离线缓存后 50 章", systemImage: "arrow.down.circle")
            }
            Button {
                state.cacheSavedBook(book, count: nil, isAuto: false)
            } label: {
                Label("离线缓存剩余全部", systemImage: "icloud.and.arrow.down")
            }
        }
        Button(role: .destructive) {
            state.removeFromBookshelf(id: book.id)
        } label: {
            Label("移出书架", systemImage: "trash")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "books.vertical")
                .font(.system(size: 42, weight: .light))
                .foregroundColor(AppPalette.accent.opacity(0.75))
            Text("书架空置中")
                .font(AppTypography.emptyTitle)
                .foregroundColor(AppPalette.ink)
            Text(state.sources.isEmpty ? "先导入书源，随后即可全源搜书并加入书架。" : "前往搜书寻找感兴趣的作品，开启本地阅读。")
                .font(AppTypography.body)
                .foregroundColor(AppPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Button {
                if state.sources.isEmpty {
                    state.selectedTab = .sources
                } else {
                    state.selectedTab = .search
                }
            } label: {
                Text(state.sources.isEmpty ? "导入书源" : "去搜书")
                    .font(AppTypography.bodyMedium)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(AppPalette.accent)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
