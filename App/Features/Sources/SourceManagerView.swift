import SwiftUI
import UIKit
import UniformTypeIdentifiers
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct SourceManagerView: View {
    private enum LocalImportSheet: Identifiable {
        case paste
        case file
        var id: Int { self == .paste ? 0 : 1 }
    }

    @ObservedObject var state: AppState
    @State private var query = ""
    @State private var selectedGroup = ""
    @State private var activeLocalSheet: LocalImportSheet?
    @State private var importingFile = false
    @State private var showClearConfirm = false
    @State private var showBatchValidation = false
    @State private var toastMessage = ""

    init(state: AppState) {
        self.state = state
    }

    private var groups: [String] {
        Array(Set(state.sources.map(\.group).filter { !$0.isEmpty })).sorted()
    }

    private var filtered: [SourceRecord] {
        state.sources.filter { source in
            if !selectedGroup.isEmpty && source.group != selectedGroup { return false }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return true }
            return source.name.localizedCaseInsensitiveContains(trimmed)
                || source.host.localizedCaseInsensitiveContains(trimmed)
                || source.group.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var groupTabItems: [EditorialUnderlineTabs.Item] {
        [EditorialUnderlineTabs.Item(title: "全部 (\(state.sources.count))", value: "")]
            + groups.map { EditorialUnderlineTabs.Item(title: $0, value: $0) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !groups.isEmpty {
                    EditorialUnderlineTabs(items: groupTabItems, selection: $selectedGroup)
                }

                if importingFile {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(AppPalette.accent)
                        Text("正在导入本地书源…")
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.secondaryInk)
                        Spacer()
                    }
                    .padding(.horizontal, AppMetrics.pagePadding)
                    .padding(.vertical, 9)
                    .background(AppPalette.accentSoft)
                    Rectangle()
                        .fill(AppPalette.divider)
                        .frame(height: AppMetrics.hairline)
                }

                if !toastMessage.isEmpty {
                    HStack(spacing: 10) {
                        Text(toastMessage)
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.ink)
                        Spacer()
                        Button("关闭") { toastMessage = "" }
                            .font(AppTypography.metaMedium)
                            .foregroundColor(AppPalette.accent)
                    }
                    .padding(.horizontal, AppMetrics.pagePadding)
                    .padding(.vertical, 9)
                    .background(AppPalette.accentSoft)
                    Rectangle()
                        .fill(AppPalette.divider)
                        .frame(height: AppMetrics.hairline)
                }

                if state.sources.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(filtered, id: \.sourceURL) { source in
                            NavigationLink {
                                SingleSourceView(state: state, source: source)
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(source.name)
                                            .font(AppTypography.bodyMedium)
                                            .foregroundColor(source.isEnabled ? AppPalette.ink : AppPalette.secondaryInk)
                                            .lineLimit(1)
                                        HStack(spacing: 6) {
                                            Text(source.host)
                                            if !source.group.isEmpty {
                                                Text("·")
                                                Text(source.group)
                                            }
                                        }
                                        .font(AppTypography.meta)
                                        .foregroundColor(AppPalette.secondaryInk)
                                        .lineLimit(1)
                                    }
                                    Spacer()
                                    sourceLatencyBadge(for: source)
                                    Toggle("", isOn: Binding(
                                        get: { source.isEnabled },
                                        set: { state.setSourceEnabled($0, sourceURL: source.sourceURL) }
                                    ))
                                    .labelsHidden()
                                    .tint(AppPalette.accent)
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 11, leading: AppMetrics.pagePadding, bottom: 11, trailing: AppMetrics.pagePadding))
                            .listRowBackground(AppPalette.canvas)
                            .listRowSeparatorTint(AppPalette.divider)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    state.removeSources([source.sourceURL])
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(AppPalette.canvas)
            .navigationTitle("书源（\(state.enabledTextSources.count)/\(state.sources.count)）")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选名称、域名或分组")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            state.showImportSheet = true
                        } label: {
                            Label("网络链接导入", systemImage: "link")
                        }
                        Button {
                            activeLocalSheet = .paste
                        } label: {
                            Label("粘贴 JSON 导入", systemImage: "doc.on.clipboard")
                        }
                        Button {
                            activeLocalSheet = .file
                        } label: {
                            Label("本地 JSON 文件", systemImage: "folder")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }

                    Menu {
                        if !filtered.isEmpty {
                            Button {
                                showBatchValidation = true
                            } label: {
                                Label("批量检测当前列表", systemImage: "checkmark.shield")
                            }
                            Divider()
                        }
                        Button { state.setAllSourcesEnabled(true) } label: {
                            Label("全部启用", systemImage: "checkmark.circle")
                        }
                        Button { state.setAllSourcesEnabled(false) } label: {
                            Label("全部禁用", systemImage: "slash.circle")
                        }
                        Button(role: .destructive) {
                            let disabled = Set(state.sources.filter { !$0.isEnabled }.map(\.sourceURL))
                            state.removeSources(disabled)
                            toastMessage = "已清理 \(disabled.count) 条已禁用书源。"
                        } label: {
                            Label("删除已禁用书源", systemImage: "trash")
                        }
                        Divider()
                        Button(role: .destructive) {
                            showClearConfirm = true
                        } label: {
                            Label("清空全部书源", systemImage: "trash.fill")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .navigationDestination(isPresented: $showBatchValidation) {
                SourceValidationView(
                    sources: filtered,
                    initialReports: state.checkReports,
                    onRecordChecksBatch: { state.recordChecksBatch($0) },
                    onSetSourcesEnabled: { state.setSourcesEnabledBatch($0) }
                )
            }
            .sheet(isPresented: $state.showImportSheet) {
                NetworkImportSheet(state: state, initialLink: state.pendingImportLink) { message in
                    state.pendingImportLink = nil
                    toastMessage = message
                }
            }
            .sheet(item: $activeLocalSheet) { sheet in
                switch sheet {
                case .paste:
                    PasteJSONImportSheet(state: state) { message in
                        toastMessage = message
                    }
                case .file:
                    LocalJSONDocumentPicker(
                        onPick: { result in
                            activeLocalSheet = nil
                            handlePickedFileData(result)
                        },
                        onCancel: {
                            activeLocalSheet = nil
                        }
                    )
                    .ignoresSafeArea()
                }
            }
            .onAppear { consumeImportNotice() }
            .onChange(of: state.sourceImportNotice) { _ in consumeImportNotice() }
            .alert("清空全部书源", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { state.clearSources() }
            } message: {
                Text("将删除本地保存的全部 \(state.sources.count) 条书源，此操作不可撤销。")
            }
        }
    }

    @ViewBuilder
    private func sourceLatencyBadge(for source: SourceRecord) -> some View {
        if let report = state.checkReports[SourceValidator.storageKey(source)],
           report.outcome != .cancelled,
           report.outcome != .notRun {
            if report.isUsable {
                LatencyStatusView(
                    durationText: report.formattedDuration ?? "可用",
                    tint: AppPalette.latencyColor(for: report.durationMs)
                )
            } else {
                Text("不可用")
                    .font(AppTypography.metaMedium)
                    .foregroundColor(AppPalette.statusSlow)
                    .fixedSize()
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(AppPalette.accent.opacity(0.75))
            Text("还没有书源")
                .font(AppTypography.emptyTitle)
                .foregroundColor(AppPalette.ink)
            Text("支持原版 Legado 3.0 书源链接、JSON 文本或本地 JSON 文件。")
                .font(AppTypography.body)
                .foregroundColor(AppPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Button {
                state.showImportSheet = true
            } label: {
                Text("网络链接导入")
                    .font(AppTypography.bodyMedium)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(AppPalette.accent)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)

            HStack(spacing: 18) {
                Button("粘贴 JSON") { activeLocalSheet = .paste }
                Text("·").foregroundColor(AppPalette.divider)
                Button("本地文件") { activeLocalSheet = .file }
            }
            .font(AppTypography.metaMedium)
            .foregroundColor(AppPalette.accent)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding()
    }

    private func consumeImportNotice() {
        guard !state.sourceImportNotice.isEmpty else { return }
        toastMessage = state.sourceImportNotice
        state.sourceImportNotice = ""
    }

    private func handlePickedFileData(_ result: Result<Data, Error>) {
        switch result {
        case .success(let data):
            importingFile = true
            Task {
                do {
                    let pack = try await Task.detached(priority: .userInitiated) {
                        try SourcePack.decode(data)
                    }.value
                    try state.mergeSources(pack)
                    toastMessage = "已导入 \(pack.sources.count) 条书源（总计 \(state.sources.count) 条）。"
                } catch {
                    toastMessage = "导入失败：" + error.localizedDescription
                }
                importingFile = false
            }
        case .failure(let error):
            toastMessage = "读取文件失败：" + error.localizedDescription
        }
    }
}

private struct LocalJSONDocumentPicker: UIViewControllerRepresentable {
    let onPick: (Result<Data, Error>) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.json, .plainText, .text, .data, .item],
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (Result<Data, Error>) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (Result<Data, Error>) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onCancel()
                return
            }
            do {
                let data = try AppState.readBoundedSourceData(from: url)
                onPick(.success(data))
            } catch {
                onPick(.failure(error))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

@MainActor
struct NetworkImportSheet: View {
    @ObservedObject var state: AppState
    let initialLink: String?
    let onImported: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var link = "https://legado.aoaostar.com/"
    @State private var groups: [SourceCatalogEntry] = []
    @State private var preview: SourcePack?
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        NavigationStack {
            List {
                Section("书源链接") {
                    TextField("输入 JSON 直链、目录网址或 legado:// 链接", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(busy)
                    Button {
                        fetch(link)
                    } label: {
                        HStack {
                            Text(busy ? "正在下载解析…" : "获取书源")
                            if busy { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(busy || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if !message.isEmpty {
                        Text(message).font(.footnote).foregroundColor(.secondary)
                    }
                }

                if !groups.isEmpty {
                    Section("选择书源分组") {
                        ForEach(groups, id: \.url) { group in
                            Button(group.name) { fetch(group.url.absoluteString) }
                        }
                    }
                }

                if let preview {
                    Section("导入预览") {
                        Text("可导入书源：\(preview.sources.count) 条")
                        if preview.duplicateCount > 0 || !preview.rejected.isEmpty {
                            Text("包内去重 \(preview.duplicateCount) 条，跳过格式错误 \(preview.rejected.count) 条")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Button("保存到本地书源") {
                            do {
                                try state.mergeSources(preview)
                                onImported("已保存 \(preview.sources.count) 条书源（共 \(state.sources.count) 条）。")
                                dismiss()
                            } catch {
                                message = error.localizedDescription
                            }
                        }
                        .disabled(preview.sources.isEmpty)
                    }
                }
            }
            .navigationTitle("网络导入书源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                if let initialLink, !initialLink.isEmpty { link = initialLink }
            }
        }
    }

    private func fetch(_ input: String) {
        guard !busy else { return }
        busy = true; preview = nil; groups = []; message = ""
        Task {
            defer { busy = false }
            do {
                let data = try await SourceDownload.fetch(input)
                let result = try await Task.detached(priority: .userInitiated) {
                    () throws -> (SourcePack?, [SourceCatalogEntry]) in
                    if let html = String(data: data, encoding: .utf8),
                       html.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
                        let entries = SourceCatalog.entries(in: html)
                        if !entries.isEmpty { return (nil, entries) }
                    }
                    return (try SourcePack.decode(data), [])
                }.value
                preview = result.0
                groups = result.1
                if result.0?.sources.isEmpty == true {
                    message = "未解析出有效书源记录。"
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

@MainActor
struct PasteJSONImportSheet: View {
    @ObservedObject var state: AppState
    let onImported: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var rawJSON = ""
    @State private var error = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Button("从剪贴板粘贴") {
                        if let text = UIPasteboard.general.string { rawJSON = text }
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("清空") { rawJSON = ""; error = "" }
                        .font(.footnote)
                }
                .padding(.horizontal)

                TextEditor(text: $rawJSON)
                    .font(.system(.footnote, design: .monospaced))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                    .padding(.horizontal)

                if !error.isEmpty {
                    Text(error).font(.footnote).foregroundColor(.red).padding(.horizontal)
                }
            }
            .padding(.vertical)
            .navigationTitle("粘贴 JSON 导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") { importText() }
                        .disabled(rawJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func importText() {
        do {
            let pack = try SourcePack.decode(Data(rawJSON.utf8))
            try state.mergeSources(pack)
            onImported("已导入 \(pack.sources.count) 条书源（共 \(state.sources.count) 条）。")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

@MainActor
struct SingleSourceView: View {
    @ObservedObject var state: AppState
    let source: SourceRecord

    @State private var keyword = ""
    @State private var books: [ReaderBook] = []
    @State private var error = ""
    @State private var busy = false
    @State private var page = 1
    @State private var searched = ""
    @State private var searchTask: Task<Void, Never>?
    @StateObject private var browser = ReaderBrowserController()

    private var reader: BookReader {
        state.reader(for: source, interaction: browser.interaction)
    }

    var body: some View {
        List {
            Section("单源搜索") {
                HStack {
                    TextField("输入书名或作者", text: $keyword)
                        .disabled(busy)
                        .submitLabel(.search)
                        .onSubmit { search(next: false) }
                    Button("搜索") { search(next: false) }
                        .disabled(busy || keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if busy { ProgressView("正在请求…") }
                if !browser.notice.isEmpty { Text(browser.notice).font(.footnote).foregroundColor(.secondary) }
                if !error.isEmpty { Text(error).font(.footnote).foregroundColor(.secondary) }
            }

            if !books.isEmpty {
                Section("搜索结果（\(books.count)）") {
                    ForEach(books) { book in
                        NavigationLink {
                            BookDetailView(state: state, source: source, book: book)
                        } label: {
                            HStack(spacing: 12) {
                                BookCoverView(url: book.coverURL, title: book.title, width: 46, height: 64)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(book.title)
                                        .font(AppTypography.title)
                                        .foregroundColor(AppPalette.ink)
                                        .lineLimit(1)
                                    if !book.author.isEmpty {
                                        Text(book.author)
                                            .font(AppTypography.meta)
                                            .foregroundColor(AppPalette.secondaryInk)
                                    }
                                    if !book.lastChapter.isEmpty {
                                        Text(book.lastChapter)
                                            .font(AppTypography.meta)
                                            .foregroundColor(AppPalette.secondaryInk)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                    Button("加载下一页") { search(next: true) }.disabled(busy)
                }
            }

            Section("书源工具") {
                if reader.hasLoginUI {
                    NavigationLink("书源登录") { SourceLoginView(reader: reader, browser: browser) }
                } else {
                    Button("网页登录 / 人工验证") { verify() }.disabled(busy)
                }
                NavigationLink {
                    SourceValidationView(
                        sources: [source],
                        initialReports: state.checkReports,
                        onRecordChecksBatch: { state.recordChecksBatch($0) },
                        onSetSourcesEnabled: { state.setSourcesEnabledBatch($0) }
                    )
                } label: {
                    HStack {
                        Text("测试此书源")
                        Spacer()
                        if let report = state.checkReports[SourceValidator.storageKey(source)],
                           report.outcome != .cancelled,
                           report.outcome != .notRun {
                            if report.isUsable {
                                LatencyStatusView(
                                    durationText: report.formattedDuration ?? "可用",
                                    tint: AppPalette.latencyColor(for: report.durationMs)
                                )
                            } else {
                                Text("不可用")
                                    .font(AppTypography.metaMedium)
                                    .foregroundColor(AppPalette.statusSlow)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppPalette.canvas)
        .navigationTitle(source.name)
        .sheet(item: $browser.session) { session in
            switch session {
            case .browser(let value): BrowserVerificationView(session: value, notice: browser.notice)
            case .verification(let value): VerificationCodeView(session: value)
            }
        }
        .onDisappear { searchTask?.cancel() }
    }

    private func search(next: Bool) {
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        busy = true; error = ""; browser.notice = ""
        if !next { books = []; page = 1; searched = query }
        let requested = next ? page + 1 : 1
        let activeReader = reader
        searchTask = Task {
            defer { busy = false }
            do {
                let results = try await activeReader.search(searched, page: requested)
                var ids = Set(books.map(\.id))
                books += results.filter { ids.insert($0.id).inserted }
                page = requested
                if results.isEmpty { error = "本页没有搜索结果，可更换关键词重试。" }
            } catch {
                self.error = ReaderFailure.message(error)
            }
        }
    }

    private func verify() {
        busy = true; error = ""; browser.notice = ""
        let url = (source.fields["loginUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? source.sourceURL
        let activeReader = reader
        searchTask = Task {
            defer { busy = false }
            do {
                if activeReader.usesLoginScript {
                    try await activeReader.login()
                    error = "登录脚本已执行，可重新搜索。"
                } else {
                    try await activeReader.verifyWebsite(url)
                    error = "网页验证已完成，可重新搜索。"
                }
            } catch {
                self.error = ReaderFailure.message(error)
            }
        }
    }
}
