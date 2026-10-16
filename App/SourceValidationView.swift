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
    @State private var inspections: [String: SourceInspection] = [:]
    @State private var inspectionError = ""
    @StateObject private var browser = ReaderBrowserController()

    var body: some View {
        List {
            Section("实测设置") {
                TextField("检测关键词；留空用源内 checkKeyWord", text: $keyword).disabled(running)
                Text("没有指定关键词的源不会联网检测。先选取书名或作者与关键词相关的样本，再验证详情身份、目录和前两章；无关搜索结果不能判为通过。")
                    .font(.footnote).foregroundColor(.secondary)
                Button(running ? "正在检测 \(completed)／\(sources.count)" : "开始检测 \(sources.count) 条源") { start() }.disabled(running || inspections.count != sources.count)
                if !inspectionError.isEmpty { Text(inspectionError).font(.footnote) }
                if running {
                    ProgressView(current)
                    Button("停止检测") { task?.cancel() }
                }
                if !browser.notice.isEmpty { Text(browser.notice).font(.footnote) }
            }
            ForEach(sources, id: \.sourceURL) { source in
                Section(source.name) {
                    let inspection = inspections[source.sourceURL]
                    let issues = inspection?.issues ?? []
                    if let host = URL(string: source.sourceURL)?.host { Text(host).font(.caption).foregroundColor(.secondary) }
                    Text("静态规则检查不会执行脚本，也不能证明网站可用。")
                        .font(.caption).foregroundColor(.secondary)
                    ForEach(issues) { issue in
                        Text("\(issue.field)：\(issue.detail)").font(.footnote)
                    }
                    if inspection == nil { Text("正在检查规则与检测记录…").font(.footnote) }
                    else if issues.isEmpty { Text("未发现已知静态问题，仍需完整实测。").font(.footnote) }
                    if let inspection, let report = reports[inspection.key] ?? initialReports[inspection.key] {
                        Text(inspection.isCurrent(report) ? report.summary : "旧检测已过期：规则或引擎版本已变更")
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
            .task {
                let records = sources
                let work = Task.detached(priority: .utility) { try SourceInspection.collect(records) }
                do {
                    let values = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
                    if !Task.isCancelled { inspections = values }
                } catch { if !Task.isCancelled { inspectionError = "静态检查未完成：" + error.localizedDescription } }
            }
            .sheet(item: $browser.session) { session in
                switch session {
                case .browser(let value): BrowserVerificationView(session: value, notice: browser.notice)
                case .verification(let value): VerificationCodeView(session: value)
                }
            }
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
