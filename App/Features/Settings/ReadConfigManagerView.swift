import SwiftUI
import UIKit
import LegadoImport

@MainActor
struct ReadConfigManagerView: View {
    private enum LocalImportSheet: Identifiable {
        case paste
        case file
        var id: Int { self == .paste ? 0 : 1 }
    }

    @ObservedObject var state: AppState
    @ObservedObject private var settings: ReaderSettings
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var activeLocalSheet: LocalImportSheet?
    @State private var showClearConfirm = false
    @State private var toastMessage = ""

    init(state: AppState) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
    }

    private var filteredBuiltIn: [ReadConfigRecord] {
        filterConfigs(ReadConfigRecord.builtInPresets)
    }

    private var filteredCustom: [ReadConfigRecord] {
        filterConfigs(state.customReadConfigs)
    }

    private func filterConfigs(_ items: [ReadConfigRecord]) -> [ReadConfigRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return items }
        return items.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !toastMessage.isEmpty {
                    Section {
                        Text(toastMessage)
                            .font(AppTypography.body)
                            .foregroundColor(AppPalette.accent)
                            .listRowBackground(AppPalette.surface)
                    }
                }

                Section("内置与默认排版") {
                    defaultConfigRow
                    ForEach(filteredBuiltIn) { config in
                        configRow(config, allowDelete: false)
                    }
                }

                if !filteredCustom.isEmpty {
                    Section("已导入排版（\(filteredCustom.count)）") {
                        ForEach(filteredCustom) { config in
                            configRow(config, allowDelete: true)
                        }
                    }
                } else if query.isEmpty {
                    Section {
                        Text("点击右上角菜单，可从 AOAOSTAR（支持 .zip 压缩包）、粘贴 JSON 或本地 .zip / .json 文件导入更多阅读排版。")
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.secondaryInk)
                            .listRowBackground(AppPalette.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppPalette.canvas)
            .navigationTitle("阅读排版")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选排版名称")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(AppPalette.accent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            state.showReadConfigImportSheet = true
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
                            Label("本地 ZIP / JSON 文件", systemImage: "folder")
                        }
                        if !state.customReadConfigs.isEmpty {
                            Divider()
                            Button(role: .destructive) {
                                showClearConfirm = true
                            } label: {
                                Label("清空自定义排版", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("排版选项")
                    }
                }
            }
            .sheet(isPresented: $state.showReadConfigImportSheet) {
                ReadConfigNetworkImportSheet(state: state, initialLink: state.pendingReadConfigImportLink) { message in
                    state.pendingReadConfigImportLink = nil
                    toastMessage = message
                }
            }
            .sheet(item: $activeLocalSheet) { sheet in
                switch sheet {
                case .paste:
                    ReadConfigPasteImportSheet(state: state) { message in
                        toastMessage = message
                    }
                case .file:
                    LocalJSONDocumentPicker(
                        onPick: { result in
                            activeLocalSheet = nil
                            handlePickedFile(result)
                        },
                        onCancel: {
                            activeLocalSheet = nil
                        }
                    )
                    .ignoresSafeArea()
                }
            }
            .onAppear { consumeNotice() }
            .onChange(of: state.readConfigImportNotice) { _ in consumeNotice() }
            .alert("清空自定义排版", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    state.clearReadConfigs()
                    toastMessage = "已清空全部自定义阅读排版。"
                }
            } message: {
                Text("将删除本地保存的 \(state.customReadConfigs.count) 套导入排版，内置排版仍保留。")
            }
        }
    }

    private var defaultConfigRow: some View {
        let isDefault = settings.activeReadConfigID.isEmpty
        return Button {
            state.resetReadConfigDefaults()
            toastMessage = "已恢复默认阅读排版与纸色设置。"
        } label: {
            HStack(spacing: 12) {
                miniPagePreview(
                    bg: settings.theme.backgroundColor,
                    ink: Color(settings.theme.uiTextColor),
                    showFooterLine: false
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text("默认排版")
                        .font(AppTypography.bodyMedium)
                        .foregroundColor(AppPalette.ink)
                    Text("19pt · 标准行段距 · 独立主题配色")
                        .font(AppTypography.meta)
                        .foregroundColor(AppPalette.secondaryInk)
                }
                Spacer()
                if isDefault {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(AppPalette.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(AppPalette.surface)
    }

    private func configRow(_ config: ReadConfigRecord, allowDelete: Bool) -> some View {
        let selected = settings.activeReadConfigID == config.id
        let bg = UIColor(legadoHex: config.bgStr).map(Color.init(uiColor:)) ?? AppPalette.surfaceSubtle
        let ink = UIColor(legadoHex: config.textColor).map(Color.init(uiColor:)) ?? AppPalette.ink
        return HStack(spacing: 12) {
            Button {
                state.applyReadConfig(config.id, applyColors: true)
                toastMessage = "已应用「\(config.name)」排版及配色。"
            } label: {
                HStack(spacing: 12) {
                    miniPagePreview(bg: bg, ink: ink, showFooterLine: config.showFooterLine)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(config.name)
                                .font(AppTypography.bodyMedium)
                                .foregroundColor(AppPalette.ink)
                            if config.isBuiltIn {
                                Text("内置")
                                    .font(AppTypography.meta)
                                    .foregroundColor(AppPalette.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(AppPalette.accentSoft)
                                    .clipShape(Capsule())
                            }
                        }
                        Text(config.summaryDescription)
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.secondaryInk)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                state.applyReadConfig(config.id, applyColors: false)
                toastMessage = "已应用「\(config.name)」字号与间距（保留当前配色）。"
            } label: {
                Text("仅排版")
                    .font(AppTypography.metaMedium)
                    .foregroundColor(AppPalette.secondaryInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppPalette.surfaceSubtle)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)

            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(AppPalette.accent)
            }
        }
        .listRowBackground(AppPalette.surface)
        .swipeActions(edge: .trailing) {
            if allowDelete {
                Button(role: .destructive) {
                    state.removeReadConfigs([config.id])
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        }
    }

    private func miniPagePreview(bg: Color, ink: Color, showFooterLine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            RoundedRectangle(cornerRadius: 1)
                .fill(ink.opacity(0.85))
                .frame(width: 16, height: 2.5)
            RoundedRectangle(cornerRadius: 1)
                .fill(ink.opacity(0.65))
                .frame(width: 24, height: 2)
            RoundedRectangle(cornerRadius: 1)
                .fill(ink.opacity(0.65))
                .frame(width: 22, height: 2)
            Spacer(minLength: 0)
            if showFooterLine {
                Rectangle()
                    .fill(ink.opacity(0.35))
                    .frame(height: 0.6)
            }
        }
        .padding(5)
        .frame(width: 36, height: 44)
        .background(bg)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(AppPalette.divider, lineWidth: 0.8))
    }

    private func consumeNotice() {
        guard !state.readConfigImportNotice.isEmpty else { return }
        toastMessage = state.readConfigImportNotice
        state.readConfigImportNotice = ""
    }

    private func handlePickedFile(_ result: Result<Data, Error>) {
        switch result {
        case .success(let data):
            do {
                let pack = try ReadConfigPack.decode(data)
                try state.mergeReadConfigs(pack)
                toastMessage = "已从本地文件导入 \(pack.configs.count) 套阅读排版。"
            } catch {
                toastMessage = "排版导入失败：" + error.localizedDescription
            }
        case .failure(let error):
            toastMessage = "读取文件失败：" + error.localizedDescription
        }
    }
}

@MainActor
private struct ReadConfigNetworkImportSheet: View {
    @ObservedObject var state: AppState
    let onComplete: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var link = "https://legado.aoaostar.com/"
    @State private var loading = false
    @State private var catalogEntries: [SourceCatalogEntry] = []
    @State private var selectedURLs: Set<URL> = []
    @State private var previewConfigs: [ReadConfigRecord] = []
    @State private var errorMessage = ""

    init(state: AppState, initialLink: String? = nil, onComplete: @escaping (String) -> Void) {
        self.state = state
        self.onComplete = onComplete
        _link = State(initialValue: initialLink ?? "https://legado.aoaostar.com/")
    }

    var body: some View {
        NavigationStack {
            List {
                Section("阅读排版链接 / 目录") {
                    TextField("https://... 或 legado://import/readConfig?src=...", text: $link, axis: .vertical)
                        .font(AppTypography.body)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(loading ? "正在获取…" : "读取内容") {
                        Task { await loadRemote() }
                    }
                    .disabled(loading || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .foregroundColor(AppPalette.accent)
                }

                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(AppTypography.body)
                            .foregroundColor(AppPalette.statusSlow)
                    }
                }

                if !catalogEntries.isEmpty {
                    Section {
                        Button(selectedURLs.count == catalogEntries.count ? "取消全选" : "全选目录（\(catalogEntries.count)）") {
                            if selectedURLs.count == catalogEntries.count { selectedURLs.removeAll() }
                            else { selectedURLs = Set(catalogEntries.map(\.url)) }
                        }
                        .foregroundColor(AppPalette.accent)

                        ForEach(catalogEntries, id: \.url) { entry in
                            Button {
                                if selectedURLs.contains(entry.url) { selectedURLs.remove(entry.url) }
                                else { selectedURLs.insert(entry.url) }
                            } label: {
                                HStack {
                                    Text(entry.name)
                                        .font(AppTypography.body)
                                        .foregroundColor(AppPalette.ink)
                                    Spacer()
                                    Image(systemName: selectedURLs.contains(entry.url) ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(selectedURLs.contains(entry.url) ? AppPalette.accent : AppPalette.secondaryInk)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text("发现阅读排版")
                    } footer: {
                        Button(loading ? "正在导入…" : "导入已选（\(selectedURLs.count)）") {
                            Task { await importSelectedCatalog() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppPalette.accent)
                        .disabled(loading || selectedURLs.isEmpty)
                        .padding(.top, 8)
                    }
                }

                if !previewConfigs.isEmpty {
                    Section("预览（\(previewConfigs.count) 套）") {
                        ForEach(previewConfigs) { cfg in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(cfg.name)
                                    .font(AppTypography.bodyMedium)
                                Text(cfg.summaryDescription)
                                    .font(AppTypography.meta)
                                    .foregroundColor(AppPalette.secondaryInk)
                            }
                        }
                        Button("确认导入并立即应用") {
                            do {
                                let data = try JSONEncoder().encode(previewConfigs)
                                let pack = try ReadConfigPack.decode(data)
                                try state.mergeReadConfigs(pack)
                                if let first = pack.configs.first {
                                    state.applyReadConfig(first.id, applyColors: true)
                                }
                                onComplete("已导入并应用「\(pack.configs.first?.name ?? "阅读排版")」。")
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                        .foregroundColor(AppPalette.accent)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppPalette.canvas)
            .navigationTitle("网络导入阅读排版")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func loadRemote() async {
        loading = true
        errorMessage = ""
        catalogEntries = []
        previewConfigs = []
        defer { loading = false }

        do {
            let page = try await SourceDownload.page(link, kind: .readConfig)
            if ZipReader.isZip(page.data) {
                let pack = try ReadConfigPack.decode(page.data)
                previewConfigs = pack.configs
                if pack.configs.isEmpty { errorMessage = "ZIP 压缩包中未发现有效阅读排版。" }
                return
            }
            let rawText = String(decoding: page.data, as: UTF8.self)
            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                let pack = try ReadConfigPack.decode(page.data)
                previewConfigs = pack.configs
                if pack.configs.isEmpty { errorMessage = "未解析到有效的阅读排版条目。" }
            } else {
                let entries = SourceCatalog.entries(in: rawText, kind: .readConfig)
                if entries.isEmpty {
                    errorMessage = "该网页中未检测到 `legado://import/readConfig` 导入链接。"
                } else {
                    catalogEntries = entries
                    selectedURLs = Set(entries.map(\.url))
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importSelectedCatalog() async {
        let targets = catalogEntries.filter { selectedURLs.contains($0.url) }
        guard !targets.isEmpty else { return }
        loading = true
        errorMessage = ""
        defer { loading = false }

        var imported: [ReadConfigRecord] = []
        var failedCount = 0
        for entry in targets {
            do {
                let data = try await SourceDownload.page(URLRequest(url: entry.url)).data
                let pack = try ReadConfigPack.decode(data)
                imported.append(contentsOf: pack.configs)
            } catch {
                failedCount += 1
            }
        }
        guard !imported.isEmpty else {
            errorMessage = "未能成功下载任何有效阅读排版（失败 \(failedCount) 项）。"
            return
        }
        do {
            let data = try JSONEncoder().encode(imported)
            let pack = try ReadConfigPack.decode(data)
            try state.mergeReadConfigs(pack)
            if let first = pack.configs.first {
                state.applyReadConfig(first.id, applyColors: true)
            }
            let suffix = failedCount > 0 ? "（另有 \(failedCount) 项读取失败）" : ""
            onComplete("已导入并应用 \(pack.configs.count) 套阅读排版\(suffix)。")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

@MainActor
private struct ReadConfigPasteImportSheet: View {
    @ObservedObject var state: AppState
    let onComplete: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var jsonText = ""
    @State private var errorMessage = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("粘贴 readConfig.json 内容：")
                    .font(AppTypography.meta)
                    .foregroundColor(AppPalette.secondaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextEditor(text: $jsonText)
                    .font(.system(size: 13, design: .monospaced))
                    .padding(8)
                    .background(AppPalette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppPalette.divider, lineWidth: 1))
                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(AppTypography.meta)
                        .foregroundColor(AppPalette.statusSlow)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
            .background(AppPalette.canvas)
            .navigationTitle("粘贴阅读排版 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        do {
                            let pack = try ReadConfigPack.decode(Data(jsonText.utf8))
                            try state.mergeReadConfigs(pack)
                            if let first = pack.configs.first {
                                state.applyReadConfig(first.id, applyColors: true)
                            }
                            onComplete("已导入并应用「\(pack.configs.first?.name ?? "阅读排版")」。")
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .foregroundColor(AppPalette.accent)
                }
            }
        }
    }
}
