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
    private var library: SourceLibrary?

    init() {
        do {
            let folder = try FileManager.default.url(for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true)
            let library = SourceLibrary(file: folder.appendingPathComponent("sources.json"))
            try library.load()
            self.library = library
            sources = library.sources
            writable = true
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
            self.preview = nil
            message = "已保存，现在共有 \(sources.count) 个书源。"
        } catch { message = error.localizedDescription }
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
                    ForEach(filtered, id: \.sourceURL) { source in
                        NavigationLink {
                            SourceSearchView(source: source, onStatus: { model.readingStatus[source.sourceURL] = $0 })
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.name)
                                if let host = URL(string: source.sourceURL)?.host {
                                    Text(host).font(.caption).foregroundColor(.secondary)
                                }
                                Text(model.readingStatus[source.sourceURL] ?? "未验证阅读")
                                    .font(.caption).foregroundColor(.secondary)
                                if let group = source.fields["bookSourceGroup"] as? String, !group.isEmpty {
                                    Text(group).font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    if model.sources.isEmpty { Text("从上方链接导入书源后，会保存在这台设备上。") }
                }
                Section {
                    Text("格式正确仅代表可以导入。每条源会记录本次使用中实际完成的阶段，重启或更新规则后需重新验证；读到某章不代表所有书籍都可用。")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }.navigationTitle("书源")
        }.navigationViewStyle(.stack)
    }
}
