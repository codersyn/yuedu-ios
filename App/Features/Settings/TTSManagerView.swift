import SwiftUI
import LegadoImport
import LegadoReader
import YueduCore

@MainActor
struct TTSManagerView: View {
    private enum LocalImportSheet: Identifiable {
        case paste
        case file
        var id: Int { self == .paste ? 0 : 1 }
    }

    @ObservedObject var state: AppState
    @ObservedObject private var readAloud: ReadAloudController
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var activeLocalSheet: LocalImportSheet?
    @State private var showClearConfirm = false
    @State private var toastMessage = ""
    @State private var testingID: String?
    @State private var testStatusByID: [String: String] = [:]
    @State private var testErrorByID: [String: Bool] = [:]

    init(state: AppState) {
        self.state = state
        self._readAloud = ObservedObject(wrappedValue: state.readAloud)
    }

    private var filteredEngines: [HttpTTSRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return state.httpTTSEngines }
        return state.httpTTSEngines.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.hostDisplay.localizedCaseInsensitiveContains(q)
        }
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

                Section("朗读语速（\(String(format: "%.1fx", readAloud.speed))）") {
                    Slider(
                        value: Binding(
                            get: { readAloud.speed },
                            set: { readAloud.updateSpeed($0, availableEngines: state.httpTTSEngines) }
                        ),
                        in: 0.5...2.5,
                        step: 0.1
                    )
                    .tint(AppPalette.accent)
                    .listRowBackground(AppPalette.surface)
                }

                Section("默认离线引擎") {
                    systemEngineRow
                }

                Section("在线朗读引擎（\(filteredEngines.count)/\(state.httpTTSEngines.count)）") {
                    if state.httpTTSEngines.isEmpty {
                        Text("点击右上角菜单，可从 AOAOSTAR 听书源、粘贴 JSON 或本地文件批量导入 HTTP TTS 引擎。")
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.secondaryInk)
                            .listRowBackground(AppPalette.surface)
                    } else if filteredEngines.isEmpty {
                        Text("没有匹配「\(query)」的在线朗读引擎。")
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.secondaryInk)
                            .listRowBackground(AppPalette.surface)
                    } else {
                        ForEach(filteredEngines) { engine in
                            httpEngineRow(engine)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppPalette.canvas)
            .navigationTitle("朗读引擎")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选名称或接口域名")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(AppPalette.accent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            state.showTTSImportSheet = true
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
                        if !state.httpTTSEngines.isEmpty {
                            Divider()
                            Button(role: .destructive) {
                                showClearConfirm = true
                            } label: {
                                Label("清空在线引擎", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("朗读引擎选项")
                    }
                }
            }
            .sheet(isPresented: $state.showTTSImportSheet) {
                TTSNetworkImportSheet(state: state, initialLink: state.pendingTTSImportLink) { message in
                    state.pendingTTSImportLink = nil
                    toastMessage = message
                }
            }
            .sheet(item: $activeLocalSheet) { sheet in
                switch sheet {
                case .paste:
                    TTSPasteImportSheet(state: state) { message in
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
            .onChange(of: state.ttsImportNotice) { _ in consumeNotice() }
            .alert("清空在线朗读引擎", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    state.clearHttpTTS()
                    toastMessage = "已清空全部在线朗读引擎，已回退系统语音。"
                }
            } message: {
                Text("将删除本地保存的 \(state.httpTTSEngines.count) 条 HTTP TTS 引擎。")
            }
        }
    }

    private var systemEngineRow: some View {
        let selected = readAloud.selectedEngineID == ReadAloudController.systemEngineID
        return Button {
            readAloud.selectEngine(ReadAloudController.systemEngineID, availableEngines: state.httpTTSEngines)
            toastMessage = "已切换为系统语音（离线可用）。"
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(AppPalette.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("系统语音（离线可用）")
                        .font(AppTypography.bodyMedium)
                        .foregroundColor(AppPalette.ink)
                    Text("使用设备内置中文语音合成，不依赖第三方接口")
                        .font(AppTypography.meta)
                        .foregroundColor(AppPalette.secondaryInk)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(AppPalette.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(AppPalette.surface)
    }

    private func httpEngineRow(_ engine: HttpTTSRecord) -> some View {
        let selected = readAloud.selectedEngineID == engine.id
        let testing = testingID == engine.id
        return HStack(spacing: 10) {
            Button {
                readAloud.selectEngine(engine.id, availableEngines: state.httpTTSEngines)
                toastMessage = "已设为当前朗读引擎：\(engine.name)"
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(engine.name)
                        .font(AppTypography.bodyMedium)
                        .foregroundColor(AppPalette.ink)
                        .lineLimit(2)
                    Text(engine.hostDisplay)
                        .font(AppTypography.meta)
                        .foregroundColor(AppPalette.secondaryInk)
                        .lineLimit(1)
                    if let status = testStatusByID[engine.id] {
                        Text(status)
                            .font(AppTypography.meta)
                            .foregroundColor(testErrorByID[engine.id] == true ? AppPalette.statusSlow : AppPalette.statusFast)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                Task { await runEngineTest(engine) }
            } label: {
                if testing {
                    ProgressView()
                        .tint(AppPalette.accent)
                        .frame(width: 44)
                } else {
                    Text("试听")
                        .font(AppTypography.metaMedium)
                        .foregroundColor(AppPalette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AppPalette.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
            .buttonStyle(.plain)
            .disabled(testing)

            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(AppPalette.accent)
            }
        }
        .listRowBackground(AppPalette.surface)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                state.removeHttpTTS([engine.id])
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func runEngineTest(_ engine: HttpTTSRecord) async {
        testingID = engine.id
        defer { testingID = nil }
        let result = await readAloud.testEngine(engine)
        switch result {
        case .success(let ms):
            testErrorByID[engine.id] = false
            testStatusByID[engine.id] = "试听可用 · \(ms) ms"
        case .failure(let error):
            testErrorByID[engine.id] = true
            testStatusByID[engine.id] = error.localizedDescription
        }
    }

    private func consumeNotice() {
        guard !state.ttsImportNotice.isEmpty else { return }
        toastMessage = state.ttsImportNotice
        state.ttsImportNotice = ""
    }

    private func handlePickedFile(_ result: Result<Data, Error>) {
        switch result {
        case .success(let data):
            do {
                let pack = try HttpTTSPack.decode(data)
                try state.mergeHttpTTS(pack)
                let skipped = pack.rejected.isEmpty ? "" : "（自动跳过 \(pack.rejected.count) 条说明项）"
                toastMessage = "已从本地文件导入 \(pack.engines.count) 个在线朗读引擎\(skipped)。"
            } catch {
                toastMessage = "朗读引擎导入失败：" + error.localizedDescription
            }
        case .failure(let error):
            toastMessage = "读取文件失败：" + error.localizedDescription
        }
    }
}

@MainActor
private struct TTSNetworkImportSheet: View {
    @ObservedObject var state: AppState
    let onComplete: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var link = "https://legado.aoaostar.com/"
    @State private var loading = false
    @State private var catalogEntries: [SourceCatalogEntry] = []
    @State private var selectedURLs: Set<URL> = []
    @State private var previewEngines: [HttpTTSRecord] = []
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
                Section("在线朗读合集 / 目录链接") {
                    TextField("https://... 或 legado://import/httpTTS?src=...", text: $link, axis: .vertical)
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
                        Button(selectedURLs.count == catalogEntries.count ? "取消全选" : "全选合集（\(catalogEntries.count)）") {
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
                        Text("发现朗读合集")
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

                if !previewEngines.isEmpty {
                    Section("预览（有效 \(previewEngines.count) 条，已过滤说明/无效 \(rejectedCount) 条）") {
                        ForEach(previewEngines.prefix(40)) { engine in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(engine.name)
                                    .font(AppTypography.body)
                                    .lineLimit(1)
                                Text(engine.hostDisplay)
                                    .font(AppTypography.meta)
                                    .foregroundColor(AppPalette.secondaryInk)
                            }
                        }
                        if previewEngines.count > 40 {
                            Text("其余 \(previewEngines.count - 40) 条将在确认后一并导入。")
                                .font(AppTypography.meta)
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                        Button("确认导入全部 \(previewEngines.count) 条") {
                            do {
                                let data = try JSONEncoder().encode(previewEngines)
                                let pack = try HttpTTSPack.decode(data)
                                try state.mergeHttpTTS(pack)
                                onComplete("已导入 \(pack.engines.count) 个在线朗读引擎。")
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
            .navigationTitle("网络导入朗读引擎")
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
        previewEngines = []
        rejectedCount = 0
        defer { loading = false }

        do {
            let page = try await SourceDownload.page(link, kind: .httpTTS)
            let rawText = String(decoding: page.data, as: UTF8.self)
            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                let pack = try HttpTTSPack.decode(page.data)
                previewEngines = pack.engines
                rejectedCount = pack.rejected.count
                if pack.engines.isEmpty { errorMessage = "未解析到有效的 HTTP TTS 引擎。" }
            } else {
                let entries = SourceCatalog.entries(in: rawText, kind: .httpTTS)
                if entries.isEmpty {
                    errorMessage = "该网页中未检测到 `legado://import/httpTTS` 导入链接。"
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

        var imported: [HttpTTSRecord] = []
        var skippedTotal = 0
        var failedPacks = 0
        for entry in targets {
            do {
                let data = try await SourceDownload.page(URLRequest(url: entry.url)).data
                let pack = try HttpTTSPack.decode(data)
                imported.append(contentsOf: pack.engines)
                skippedTotal += pack.rejected.count
            } catch {
                failedPacks += 1
            }
        }
        guard !imported.isEmpty else {
            errorMessage = "未能成功下载任何有效朗读引擎（失败 \(failedPacks) 个合集）。"
            return
        }
        do {
            let data = try JSONEncoder().encode(imported)
            let pack = try HttpTTSPack.decode(data)
            try state.mergeHttpTTS(pack)
            let note = failedPacks > 0 ? "（\(failedPacks) 个合集读取失败，已过滤 \(skippedTotal) 条说明项）" : "（已自动过滤 \(skippedTotal) 条说明项）"
            onComplete("已导入 \(pack.engines.count) 个在线朗读引擎\(note)。")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

@MainActor
private struct TTSPasteImportSheet: View {
    @ObservedObject var state: AppState
    let onComplete: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var jsonText = ""
    @State private var errorMessage = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("粘贴单条或数组格式的 Legado HTTP TTS JSON：")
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
            .navigationTitle("粘贴朗读引擎 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        do {
                            let pack = try HttpTTSPack.decode(Data(jsonText.utf8))
                            try state.mergeHttpTTS(pack)
                            let skipped = pack.rejected.isEmpty ? "" : "（跳过 \(pack.rejected.count) 条说明项）"
                            onComplete("已导入 \(pack.engines.count) 个在线朗读引擎\(skipped)。")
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
