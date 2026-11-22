import SwiftUI

@MainActor
struct SourceValidationView: View {
    let sources: [SourceRecord]
    let initialReports: [String: SourceCheckReport]
    let onReport: (SourceRecord, SourceCheckReport) -> Void
    var onSetSourcesEnabled: ([String: Bool]) -> Void = { _ in }

    @State private var keyword = ""
    @State private var autoDisableFailed = true
    @State private var reports: [String: SourceCheckReport] = [:]
    @State private var running = false
    @State private var task: Task<Void, Never>?
    @State private var current = ""
    @State private var completed = 0
    @State private var passedCount = 0
    @State private var disabledCount = 0
    @State private var skippedCount = 0
    @State private var pendingUpdates: [String: Bool] = [:]
    @State private var inspections: [String: SourceInspection] = [:]
    @State private var inspectionError = ""
    @StateObject private var browser = ReaderBrowserController()

    init(
        sources: [SourceRecord],
        initialReports: [String: SourceCheckReport],
        onReport: @escaping (SourceRecord, SourceCheckReport) -> Void,
        onSetSourcesEnabled: @escaping ([String: Bool]) -> Void = { _ in }
    ) {
        self.sources = sources
        self.initialReports = initialReports
        self.onReport = onReport
        self.onSetSourcesEnabled = onSetSourcesEnabled
    }

    private func isUnusable(_ outcome: SourceCheckReport.Outcome) -> Bool {
        switch outcome {
        case .samplePassed, .partial, .notRun, .cancelled:
            return false
        case .compatibility, .configuration, .response, .network, .interaction, .uncertain, .noResults:
            return true
        }
    }

    private var failedCheckedURLs: [String] {
        sources.compactMap { source in
            let key = SourceValidator.storageKey(source)
            guard let report = reports[key] ?? initialReports[key], isUnusable(report.outcome) else { return nil }
            return source.sourceURL
        }
    }

    var body: some View {
        List {
            Section("检测设置") {
                TextField("检测关键词；留空使用源内 checkKeyWord", text: $keyword).disabled(running)
                Toggle("自动禁用不可用书源", isOn: $autoDisableFailed).disabled(running)
                Text("未填关键词且源内无 checkKeyWord 的书源不会联网检测。检测失败、无结果或无法解析正文的不可用书源将自动禁用。")
                    .font(.footnote).foregroundColor(.secondary)
                Button(running ? "正在检测 \(completed)／\(sources.count)" : "开始检测 \(sources.count) 条源") { start() }
                    .disabled(running || inspections.count != sources.count)
                if !failedCheckedURLs.isEmpty && !running {
                    Button("禁用全部不可用书源（\(failedCheckedURLs.count) 条）", role: .destructive) {
                        let updates = Dictionary(uniqueKeysWithValues: failedCheckedURLs.map { ($0, false) })
                        onSetSourcesEnabled(updates)
                        disabledCount = max(disabledCount, failedCheckedURLs.count)
                    }
                }
                if completed > 0 {
                    Text("可用 \(passedCount) · 已禁用不可用 \(disabledCount) · 跳过 \(skippedCount)")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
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
                    ForEach(issues) { issue in
                        Text("\(issue.field)：\(issue.detail)").font(.footnote)
                    }
                    if inspection == nil { Text("正在检查规则与检测记录…").font(.footnote) }
                    if let inspection, let report = reports[inspection.key] ?? initialReports[inspection.key] {
                        HStack {
                            Text(inspection.isCurrent(report) ? report.summary : "旧检测已过期")
                            Spacer()
                            if isUnusable(report.outcome) && autoDisableFailed && reports[inspection.key] != nil {
                                Text("已禁用")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.red.opacity(0.14))
                                    .foregroundColor(.red)
                                    .clipShape(Capsule())
                            }
                        }
                        Text(report.checkedAt, style: .date) + Text(" ") + Text(report.checkedAt, style: .time)
                        Text("关键词：\(report.keyword)；样本：\(report.bookName.isEmpty ? "尚未取得" : report.bookName)").font(.footnote)
                        Text(report.detail).font(.footnote)
                        ForEach(report.observations) { item in
                            Text("\(item.stage)：\(item.detail)").font(.caption).foregroundColor(.secondary)
                        }
                    } else { Text("尚未检测").font(.footnote).foregroundColor(.secondary) }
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
            .onDisappear {
                task?.cancel()
                flushPendingDisableUpdates()
            }
    }

    private func flushPendingDisableUpdates() {
        guard !pendingUpdates.isEmpty else { return }
        let batch = pendingUpdates
        pendingUpdates = [:]
        onSetSourcesEnabled(batch)
    }

    private func start() {
        running = true
        completed = 0
        passedCount = 0
        disabledCount = 0
        skippedCount = 0
        pendingUpdates = [:]
        browser.notice = ""
        let requested = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldAutoDisable = autoDisableFailed

        task = Task {
            defer {
                flushPendingDisableUpdates()
                running = false
                current = ""
            }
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

                if report.outcome == .samplePassed || report.outcome == .partial {
                    passedCount += 1
                    if shouldAutoDisable && !source.isEnabled {
                        pendingUpdates[source.sourceURL] = true
                    }
                } else if isUnusable(report.outcome) {
                    if shouldAutoDisable {
                        pendingUpdates[source.sourceURL] = false
                        disabledCount += 1
                        if pendingUpdates.count >= 10 {
                            flushPendingDisableUpdates()
                        }
                    }
                } else {
                    skippedCount += 1
                }

                completed += 1
                if Task.isCancelled { break }
            }
        }
    }
}
