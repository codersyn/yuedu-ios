import SwiftUI
import LegadoImport

@MainActor
struct ThemeManagerView: View {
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

    private var filteredBuiltIn: [LegadoThemeRecord] {
        filterThemes(LegadoThemeRecord.builtInPresets)
    }

    private var filteredCustom: [LegadoThemeRecord] {
        filterThemes(state.customThemes)
    }

    private func filterThemes(_ items: [LegadoThemeRecord]) -> [LegadoThemeRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return items }
        return items.filter { $0.themeName.localizedCaseInsensitiveContains(q) }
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

                Section("应用外观") {
                    defaultPaletteRow
                    ForEach(filteredBuiltIn) { theme in
                        themeRow(theme, allowDelete: false)
                    }
                }

                if !filteredCustom.isEmpty {
                    Section("已导入主题（\(filteredCustom.count)）") {
                        ForEach(filteredCustom) { theme in
                            themeRow(theme, allowDelete: true)
                        }
                    }
                } else if query.isEmpty {
                    Section {
                        Text("点击右上角菜单，可从 AOAOSTAR 主题库、粘贴 JSON 或本地文件导入更多 Legado 3.0 主题。")
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.secondaryInk)
                            .listRowBackground(AppPalette.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppPalette.canvas)
            .navigationTitle("主题外观")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选主题名称")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(AppPalette.accent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            state.showThemeImportSheet = true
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
                        if !state.customThemes.isEmpty {
                            Divider()
                            Button(role: .destructive) {
                                showClearConfirm = true
                            } label: {
                                Label("清空自定义主题", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("主题选项")
                    }
                }
            }
            .sheet(isPresented: $state.showThemeImportSheet) {
                ThemeNetworkImportSheet(state: state, initialLink: state.pendingThemeImportLink) { message in
                    state.pendingThemeImportLink = nil
                    toastMessage = message
                }
            }
            .sheet(item: $activeLocalSheet) { sheet in
                switch sheet {
                case .paste:
                    ThemePasteImportSheet(state: state) { message in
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
            .onChange(of: state.themeImportNotice) { _ in consumeNotice() }
            .alert("清空自定义主题", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    state.clearThemes()
                    toastMessage = "已清空全部自定义主题。"
                }
            } message: {
                Text("将删除本地保存的 \(state.customThemes.count) 套导入主题，内置主题仍保留。")
            }
        }
    }

    private var defaultPaletteRow: some View {
        let isAppSelected = settings.appThemeID.isEmpty
        return Button {
            state.applyAppTheme("", syncReader: false)
            toastMessage = "已恢复默认「墨韵青瓷（跟随系统）」。"
        } label: {
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    colorSwatch(Color(red: 0.965, green: 0.969, blue: 0.961))
                    colorSwatch(Color(red: 0.114, green: 0.369, blue: 0.310))
                    colorSwatch(Color(red: 0.078, green: 0.110, blue: 0.102))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("默认：墨韵青瓷")
                        .font(AppTypography.bodyMedium)
                        .foregroundColor(AppPalette.ink)
                    Text("跟随系统深浅色自动切换")
                        .font(AppTypography.meta)
                        .foregroundColor(AppPalette.secondaryInk)
                }
                Spacer()
                if isAppSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(AppPalette.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(AppPalette.surface)
    }

    private func themeRow(_ theme: LegadoThemeRecord, allowDelete: Bool) -> some View {
        let isAppSelected = settings.appThemeID == theme.id
        let isReaderSelected = settings.readerLegadoThemeID == theme.id
        return HStack(spacing: 12) {
            Button {
                state.applyAppTheme(theme.id, syncReader: false)
                toastMessage = "已切换应用外观为「\(theme.themeName)」。"
            } label: {
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        colorSwatch(hex: theme.backgroundColor)
                        colorSwatch(hex: theme.accentColor)
                        colorSwatch(hex: theme.bottomBackground)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(theme.themeName)
                                .font(AppTypography.bodyMedium)
                                .foregroundColor(AppPalette.ink)
                            if theme.isBuiltIn {
                                Text("内置")
                                    .font(AppTypography.meta)
                                    .foregroundColor(AppPalette.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(AppPalette.accentSoft)
                                    .clipShape(Capsule())
                            }
                        }
                        Text(theme.isNightTheme ? "夜间主题" : "日间主题")
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.secondaryInk)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                state.applyAppTheme(theme.id, syncReader: true)
                toastMessage = "已将「\(theme.themeName)」同时设为应用与阅读背景。"
            } label: {
                Text(isReaderSelected ? "阅读中" : "同步阅读")
                    .font(AppTypography.metaMedium)
                    .foregroundColor(isReaderSelected ? AppPalette.accent : AppPalette.secondaryInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(isReaderSelected ? AppPalette.accentSoft : AppPalette.surfaceSubtle)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)

            if isAppSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(AppPalette.accent)
            }
        }
        .listRowBackground(AppPalette.surface)
        .swipeActions(edge: .trailing) {
            if allowDelete {
                Button(role: .destructive) {
                    state.removeThemes([theme.id])
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        }
    }

    private func colorSwatch(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 16, height: 16)
            .overlay(Circle().stroke(AppPalette.divider, lineWidth: 0.8))
    }

    private func colorSwatch(hex: String) -> some View {
        let color = UIColor(legadoHex: hex).map(Color.init(uiColor:)) ?? AppPalette.surfaceSubtle
        return colorSwatch(color)
    }

    private func consumeNotice() {
        guard !state.themeImportNotice.isEmpty else { return }
        toastMessage = state.themeImportNotice
        state.themeImportNotice = ""
    }

    private func handlePickedFile(_ result: Result<Data, Error>) {
        switch result {
        case .success(let data):
            do {
                let pack = try ThemePack.decode(data)
                try state.mergeThemes(pack)
                toastMessage = "已从本地文件导入 \(pack.themes.count) 套主题。"
            } catch {
                toastMessage = "主题导入失败：" + error.localizedDescription
            }
        case .failure(let error):
            toastMessage = "读取文件失败：" + error.localizedDescription
        }
    }
}

@MainActor
private struct ThemeNetworkImportSheet: View {
    @ObservedObject var state: AppState
    let onComplete: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var link = "https://legado.aoaostar.com/"
    @State private var loading = false
    @State private var catalogEntries: [SourceCatalogEntry] = []
    @State private var selectedURLs: Set<URL> = []
    @State private var previewThemes: [LegadoThemeRecord] = []
    @State private var rejectedCount = 0
    @State private var errorMessage = ""

    init(state: AppState, initialLink: String? = nil, onComplete: @escaping (String) -> Void) {
        self.state = state
        self.onComplete = onComplete
        _link = State(initialValue: initialLink ?? "https://legado.aoaostar.com/")
    }

    var body: some View {
        NavigationStack {
            List {
                Section("主题链接 / 目录") {
                    TextField("https://... 或 legado://import/theme?src=...", text: $link, axis: .vertical)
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
                        Text("发现主题条目")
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

                if !previewThemes.isEmpty {
                    Section("预览（\(previewThemes.count) 套，跳过无效 \(rejectedCount) 条）") {
                        ForEach(previewThemes) { theme in
                            HStack {
                                Text(theme.themeName)
                                    .font(AppTypography.body)
                                Spacer()
                                Text(theme.isNightTheme ? "夜间" : "日间")
                                    .font(AppTypography.meta)
                                    .foregroundColor(AppPalette.secondaryInk)
                            }
                        }
                        Button("确认导入全部 \(previewThemes.count) 套") {
                            do {
                                let data = try JSONEncoder().encode(previewThemes)
                                let pack = try ThemePack.decode(data)
                                try state.mergeThemes(pack)
                                onComplete("已导入 \(pack.themes.count) 套主题。")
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
            .navigationTitle("网络导入主题")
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
        previewThemes = []
        rejectedCount = 0
        defer { loading = false }

        do {
            let page = try await SourceDownload.page(link, kind: .theme)
            let rawText = String(decoding: page.data, as: UTF8.self)
            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                let pack = try ThemePack.decode(page.data)
                previewThemes = pack.themes
                rejectedCount = pack.rejected.count
                if pack.themes.isEmpty { errorMessage = "未解析到有效的主题条目。" }
            } else {
                let entries = SourceCatalog.entries(in: rawText, kind: .theme)
                if entries.isEmpty {
                    errorMessage = "该网页中未检测到 `legado://import/theme` 导入链接。"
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

        var importedThemes: [LegadoThemeRecord] = []
        var failedCount = 0
        for entry in targets {
            do {
                let data = try await SourceDownload.page(URLRequest(url: entry.url)).data
                let pack = try ThemePack.decode(data)
                importedThemes.append(contentsOf: pack.themes)
            } catch {
                failedCount += 1
            }
        }
        guard !importedThemes.isEmpty else {
            errorMessage = "未能成功下载任何有效主题（失败 \(failedCount) 项）。"
            return
        }
        do {
            let mergedData = try JSONEncoder().encode(importedThemes)
            let pack = try ThemePack.decode(mergedData)
            try state.mergeThemes(pack)
            let suffix = failedCount > 0 ? "（另有 \(failedCount) 项读取失败）" : ""
            onComplete("已导入 \(pack.themes.count) 套主题\(suffix)。")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

@MainActor
private struct ThemePasteImportSheet: View {
    @ObservedObject var state: AppState
    let onComplete: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var jsonText = ""
    @State private var errorMessage = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("粘贴单条或数组格式的 Legado 主题 JSON：")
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
            .navigationTitle("粘贴主题 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        do {
                            let pack = try ThemePack.decode(Data(jsonText.utf8))
                            try state.mergeThemes(pack)
                            onComplete("已导入 \(pack.themes.count) 套主题。")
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
