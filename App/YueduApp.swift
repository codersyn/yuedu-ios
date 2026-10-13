import SwiftUI

@main
struct YueduApp: App {
    @StateObject private var model = ImportModel()
    var body: some Scene {
        WindowGroup {
            SourceHome(model: model)
                .onOpenURL { model.open($0) }
        }
    }
}

@MainActor
final class ImportModel: ObservableObject {
    @Published var link = "https://legado.aoaostar.com/"
    @Published var sources: [SourceRecord] = []
    @Published var groups: [SourceCatalogEntry] = []
    @Published var preview: SourcePack?
    @Published var busy = false
    @Published var message = ""
    @Published var writable = false
    @Published var readingStatus: [String: String] = [:]
    @Published var checkReports: [String: SourceCheckReport] = [:]
    @Published var compatibility: [String: [SourceCompatibilityIssue]] = [:]
    private var inspections: [String: SourceInspection] = [:]
    private var library: SourceLibrary?
    private var checkStore: SourceCheckStore?
    private var auditTask: Task<Void, Never>?

    init() {
        do {
            let folder = try FileManager.default.url(for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true)
            let library = SourceLibrary(file: folder.appendingPathComponent("sources.json"))
            try library.load()
            self.library = library
            sources = library.sources
            writable = true
            let checkStore = SourceCheckStore(file: folder.appendingPathComponent("source-checks.json"))
            self.checkStore = checkStore
            do { try checkStore.load(); checkReports = checkStore.reports }
            catch { message = "书源已加载，检测记录读取失败：" + error.localizedDescription }
            audit()
        } catch { message = error.localizedDescription }
    }

    func open(_ url: URL) {
        guard !busy else { message = "正在下载，请完成后再次打开链接。"; return }
        link = url.absoluteString
        // External links populate the form; the user explicitly starts the request.
        groups = []; preview = nil
        message = "链接已填入，点击解析链接继续。"
    }

    func fetch(_ input: String) {
        guard !busy else { return }
        busy = true; preview = nil; groups = []; message = ""
        Task {
            defer { busy = false }
            do {
                let data = try await SourceDownload.fetch(input)
                // Parsing large source packs stays off the main thread.
                let result = try await Task.detached(priority: .userInitiated) {
                    () throws -> (SourcePack?, [SourceCatalogEntry]) in
                    if let html = String(data: data, encoding: .utf8),
                       html.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
                        let entries = SourceCatalog.entries(in: html)
                        if !entries.isEmpty { return (nil, entries) }
                    }
                    return (try SourcePack.decode(data), [])
                }.value
                preview = result.0; groups = result.1
                if result.0?.sources.isEmpty == true { message = "没有格式正确、可导入的书源记录。" }
            } catch { message = error.localizedDescription }
        }
    }

    func save() {
        guard let preview, let library, writable, !busy else { return }
        do {
            try library.merge(preview)
            for source in preview.sources { readingStatus.removeValue(forKey: source.sourceURL) }
            sources = library.sources
            audit()
            self.preview = nil
            message = "已保存，现在共有 \(sources.count) 个书源。"
        } catch { message = error.localizedDescription }
    }

    func record(_ source: SourceRecord, report: SourceCheckReport) {
        do {
            try checkStore?.save(report, source: source)
            checkReports[SourceValidator.storageKey(source)] = report
            readingStatus.removeValue(forKey: source.sourceURL)
        } catch { message = "检测已完成，记录保存失败：" + error.localizedDescription }
    }
    func status(_ source: SourceRecord) -> String {
        if let current = readingStatus[source.sourceURL] { return current }
        guard let inspection = inspections[source.sourceURL] else { return "正在核对规则与检测记录" }
        if let report = checkReports[inspection.key] {
            return inspection.isCurrent(report) ? report.summary : "旧检测已过期，需重新实测"
        }
        let issues = compatibility[source.sourceURL] ?? []
        return issues.isEmpty ? "未实测阅读" : "未实测；静态发现 \(issues.count) 项配置／兼容问题"
    }
    private func audit() {
        auditTask?.cancel()
        inspections = [:]; compatibility = [:]
        let records = sources
        auditTask = Task {
            let work = Task.detached(priority: .utility) { try SourceInspection.collect(records) }
            do {
                let inspected = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
                guard !Task.isCancelled else { return }
                inspections = inspected
                compatibility = inspected.mapValues(\.issues)
            } catch { if !Task.isCancelled { message = "静态规则检查未完成：" + error.localizedDescription } }
        }
    }
}

struct SourceHome: View {
    @ObservedObject var model: ImportModel
    @State private var query = ""
    private var filtered: [SourceRecord] {
        query.isEmpty ? model.sources : model.sources.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        NavigationView {
            List {
                Section("导入书源") {
                    TextField("书源网址或阅读导入链接", text: $model.link)
                        .keyboardType(.URL).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().disabled(model.busy)
                    Button { model.fetch(model.link) } label: {
                        HStack {
                            Text(model.busy ? "正在下载…" : "解析链接")
                            if model.busy { Spacer(); ProgressView() }
                        }
                    }.disabled(model.busy || !model.writable)
                    if !model.message.isEmpty { Text(model.message).font(.footnote) }
                }
                if !model.groups.isEmpty {
                    Section("选择书源分组") {
                        ForEach(model.groups, id: \.url) { group in
                            Button(group.name) { model.fetch(group.url.absoluteString) }
                        }
                    }
                }
                if let preview = model.preview {
                    Section("导入预览") {
                        Text("格式正确：\(preview.sources.count) 个，尚未验证能否阅读")
                        Text("包内重复：\(preview.duplicateCount) 项；格式错误：\(preview.rejected.count) 项")
                            .font(.footnote)
                        ForEach(preview.rejected, id: \.position) { item in
                            Text("第 \(item.position) 项：\(item.reason)").font(.caption)
                        }
                        Text("同标识书源将更新规则，其余已保存书源保留。")
                            .font(.footnote).foregroundColor(.secondary)
                        Button("保存书源") { model.save() }
                            .disabled(preview.sources.isEmpty || !model.writable)
                    }
                }
                Section("已保存书源（\(model.sources.count)）") {
                    TextField("按名称筛选", text: $query)
                    if !filtered.isEmpty {
                        NavigationLink("检测筛选结果（\(filtered.count) 条）") {
                            SourceValidationView(sources: filtered, initialReports: model.checkReports,
                                onReport: { model.record($0, report: $1) })
                        }
                    }
                    ForEach(filtered, id: \.sourceURL) { source in
                        NavigationLink {
                            SourceSearchView(source: source, checkReports: model.checkReports,
                                onReport: { model.record(source, report: $0) },
                                onStatus: { model.readingStatus[source.sourceURL] = $0 })
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.name)
                                if let host = URL(string: source.sourceURL)?.host {
                                    Text(host).font(.caption).foregroundColor(.secondary)
                                }
                                Text(model.status(source))
                                    .font(.caption).foregroundColor(.secondary)
                                if let issues = model.compatibility[source.sourceURL], !issues.isEmpty,
                                   model.readingStatus[source.sourceURL] != nil || model.checkReports[SourceValidator.storageKey(source)] != nil {
                                    Text("规则检查：\(issues.count) 项配置／兼容问题待查")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                if let group = source.fields["bookSourceGroup"] as? String, !group.isEmpty {
                                    Text(group).font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    if model.sources.isEmpty { Text("从上方链接导入书源后，会保存在这台设备上。") }
                }
                Section {
                    Text("当前版本：" + SourceCompatibility.engineRevision)
                        .font(.caption).foregroundColor(.secondary)
                    Text("导入只证明格式。主动检测会核对搜索、详情身份、目录和两章正文，报告保存在本机；规则或引擎更新后显示过期。失败区分兼容边界、配置、网站响应、网络及待确认原因，不据此将整源判为失效。")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }.navigationTitle("书源")
        }.navigationViewStyle(.stack)
    }
}
