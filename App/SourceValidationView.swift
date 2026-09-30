import SwiftUI

@MainActor
struct SourceValidationView: View {
    let sources: [SourceRecord]
    let initialReports: [String: SourceCheckReport]
    let onReport: (SourceRecord, SourceCheckReport) -> Void
    @State private var keyword = ""
    @State private var reports: [String: SourceCheckReport] = [:]
    @State private var running = false
    @State private var task: Task<Void, Never>?
    @State private var current = ""
    @State private var completed = 0
    @StateObject private var browser = ReaderBrowserController()

    var body: some View {
        List {
            Section("实测设置") {
                TextField("检测关键词；留空用源内 checkKeyWord", text: $keyword).disabled(running)
                Text("没有指定关键词的源不会联网检测。搜索首项只作为抽查样本；每条源依次验证详情身份、目录和前两章。")
                    .font(.footnote).foregroundColor(.secondary)
                Button(running ? "正在检测 \(completed)／\(sources.count)" : "开始检测 \(sources.count) 条源") { start() }.disabled(running)
                if running {
                    ProgressView(current)
                    Button("停止检测") { task?.cancel() }
                }
                if !browser.notice.isEmpty { Text(browser.notice).font(.footnote) }
            }
            ForEach(sources, id: \.sourceURL) { source in
                Section(source.name) {
                    let issues = SourceCompatibility.inspect(source)
                    if let host = URL(string: source.sourceURL)?.host { Text(host).font(.caption).foregroundColor(.secondary) }
                    Text("静态规则检查不会执行脚本，也不能证明网站可用。")
                        .font(.caption).foregroundColor(.secondary)
                    ForEach(issues) { issue in
                        Text("\(issue.field)：\(issue.detail)").font(.footnote)
                    }
                    if issues.isEmpty { Text("未发现已知静态问题，仍需完整实测。").font(.footnote) }
                    let report = reports[SourceValidator.storageKey(source)] ?? initialReports[SourceValidator.storageKey(source)]
                    if let report {
                        Text(report.isCurrent(for: source) ? report.summary : "旧检测已过期：规则或引擎版本已变更")
                        Text(report.checkedAt, style: .date) + Text(" ") + Text(report.checkedAt, style: .time)
                        Text("关键词：\(report.keyword)；样本：\(report.bookName.isEmpty ? "尚未取得" : report.bookName)").font(.footnote)
                        Text(report.detail).font(.footnote)
                        ForEach(report.observations) { item in
                            Text("\(item.stage)：\(item.detail)").font(.caption).foregroundColor(.secondary)
                        }
                    } else { Text("尚未实测，不能判断能否阅读。") }
                }
            }
        }.navigationTitle("书源检测")
            .sheet(item: $browser.session) { BrowserVerificationView(session: $0, notice: browser.notice) }
            .onDisappear { task?.cancel() }
    }

    private func start() {
        running = true; completed = 0; browser.notice = ""
        let requested = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        task = Task {
            defer { running = false; current = "" }
            for source in sources {
                guard !Task.isCancelled else { break }
                let sourceKeyword = (try? SourceRuleFields.string(source, "ruleSearch", "checkKeyWord")) ?? ""
                let query = requested.isEmpty ? sourceKeyword : requested
                current = source.name + "：正在检测"
                let report = await SourceValidator.check(source, keyword: query, interaction: browser.interaction,
                    progress: { stage in
                        Task { @MainActor in current = source.name + "：" + stage }
                    })
                reports[SourceValidator.storageKey(source)] = report
                onReport(source, report)
                completed += 1
                if Task.isCancelled { break }
            }
        }
    }
}
