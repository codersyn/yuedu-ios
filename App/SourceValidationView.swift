import SwiftUI

@MainActor
private final class ValidationCursor {
    private let queue: [SourceRecord]
    private var index = 0
    init(_ queue: [SourceRecord]) { self.queue = queue }
    func next() -> SourceRecord? {
        guard index < queue.count else { return nil }
        defer { index += 1 }
        return queue[index]
    }
}

@MainActor
struct SourceValidationView: View {
    let sources: [SourceRecord]
    let initialReports: [String: SourceCheckReport]
    let onReport: (SourceRecord, SourceCheckReport) -> Void
    var onSetSourcesEnabled: ([String: Bool]) -> Void = { _ in }

    private enum Verdict { case usable, unusable, skipped }
    private static let concurrency = 4
    private static let perSourceTimeout: TimeInterval = 45

    @State private var keyword = ""
    @State private var autoDisableFailed = true
    @State private var reports: [String: SourceCheckReport] = [:]
    @State private var running = false
    @State private var task: Task<Void, Never>?
    @State private var active: [String] = []
    @State private var completed = 0
    @State private var passedCount = 0
    @State private var failedCount = 0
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

    /// Definite failures of the search → details → TOC → content chain. Sources that only need a
    /// human verification (captcha / login) are not disabled; they still work after verifying.
    private static func verdict(_ outcome: SourceCheckReport.Outcome) -> Verdict {
        switch outcome {
        case .samplePassed, .partial: return .usable
        case .compatibility, .configuration, .response, .network, .uncertain, .noResults: return .unusable
        case .interaction, .notRun, .cancelled: return .skipped
        }
    }

    private func report(for source: SourceRecord) -> SourceCheckReport? {
        let key = SourceValidator.storageKey(source)
        return reports[key] ?? initialReports[key]
    }

    private var failedCheckedURLs: [String] {
        sources.compactMap { source in
            guard source.isEnabled, let report = report(for: source), Self.verdict(report.outcome) == .unusable else { return nil }
            return source.sourceURL
        }
    }

    var body: some View {
        List {
            Section {
                TextField("检测关键词（可留空）", text: $keyword).disabled(running)
                Toggle("自动禁用不可用书源", isOn: $autoDisableFailed).disabled(running)
                Button(running ? "正在检测 \(completed)／\(sources.count)" : "开始检测 \(sources.count) 条源") { start() }
                    .disabled(running || inspections.count != sources.count)
                if !failedCheckedURLs.isEmpty && !running {
                    Button("禁用全部不可用书源（\(failedCheckedURLs.count) 条）", role: .destructive) {
                        let updates = Dictionary(uniqueKeysWithValues: failedCheckedURLs.map { ($0, false) })
                        onSetSourcesEnabled(updates)
                        disabledCount += updates.count
                    }
                }
                if completed > 0 {
                    Text("可用 \(passedCount) · 不可用 \(failedCount)\(autoDisableFailed ? "（已禁用 \(disabledCount)）" : "") · 需验证／跳过 \(skippedCount)")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                if !inspectionError.isEmpty { Text(inspectionError).font(.footnote) }
                if running {
                    ProgressView(value: Double(completed), total: Double(max(1, sources.count)))
                    if !active.isEmpty {
                        Text("正在检测：" + active.joined(separator: "、"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    Button("停止检测") { task?.cancel() }
                }
                if !browser.notice.isEmpty { Text(browser.notice).font(.footnote) }
            } header: {
                Text("检测设置")
            } footer: {
                Text("检测流程与原版阅读一致：用关键词搜索（自填 > 源内 checkKeyWord > 默认「我的」，无结果时再用默认词重试）→ 取匹配书籍（无完全匹配则取第一本）→ 详情 → 目录 → 读取首个可读章节正文。网络失败自动重试一次，单源 \(Int(Self.perSourceTimeout)) 秒超时，同时检测 \(Self.concurrency) 条。仅需人工验证（验证码／登录）的书源不会被禁用。")
            }

            ForEach(sources, id: \.sourceURL) { source in
                sourceSection(source)
            }
        }
        .navigationTitle("书源检测")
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
            flushPendingUpdates()
        }
    }

    @ViewBuilder
    private func sourceSection(_ source: SourceRecord) -> some View {
        Section {
            let inspection = inspections[source.sourceURL]
            if let host = URL(string: source.sourceURL)?.host { Text(host).font(.caption).foregroundColor(.secondary) }
            if let inspection, let report = reports[inspection.key] ?? initialReports[inspection.key] {
                let current = inspection.isCurrent(report)
                HStack {
                    Text(current ? report.outcome.label : "旧检测已过期，请重新检测")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(current ? color(for: Self.verdict(report.outcome)) : .secondary)
                    Spacer()
                    if !source.isEnabled {
                        Text("已禁用")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red.opacity(0.14))
                            .foregroundColor(.red)
                            .clipShape(Capsule())
                    }
                }
                Text(report.detail).font(.footnote)
                Text("关键词：\(report.keyword)\(report.bookName.isEmpty ? "" : "；样本：《\(report.bookName)》")")
                    .font(.caption).foregroundColor(.secondary)
                ForEach(report.observations) { item in
                    Text("\(item.stage)：\(item.detail)").font(.caption).foregroundColor(.secondary)
                }
                (Text(report.checkedAt, style: .date) + Text(" ") + Text(report.checkedAt, style: .time))
                    .font(.caption2).foregroundColor(.secondary)
            } else if inspection == nil {
                Text("正在检查规则…").font(.footnote).foregroundColor(.secondary)
            } else {
                Text("尚未检测").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(inspection?.issues.filter { $0.kind != .review } ?? []) { issue in
                Text("\(issue.field)：\(issue.detail)").font(.caption).foregroundColor(.orange)
            }
        } header: {
            Text(source.name)
        }
    }

    private func color(for verdict: Verdict) -> Color {
        switch verdict {
        case .usable: return .green
        case .unusable: return .red
        case .skipped: return .orange
        }
    }

    private func flushPendingUpdates() {
        guard !pendingUpdates.isEmpty else { return }
        let batch = pendingUpdates
        pendingUpdates = [:]
        onSetSourcesEnabled(batch)
    }

    nonisolated private static func checkOne(_ source: SourceRecord, requested: String,
                                             interaction: ReaderInteraction) async -> SourceCheckReport {
        let sourceKeyword = ((try? SourceRuleFields.string(source, "ruleSearch", "checkKeyWord")) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let query = requested.isEmpty ? sourceKeyword : requested
        return await SourceValidator.checkUsable(source, keyword: query, interaction: interaction, timeout: perSourceTimeout)
    }

    private func start() {
        running = true
        completed = 0
        passedCount = 0
        failedCount = 0
        disabledCount = 0
        skippedCount = 0
        pendingUpdates = [:]
        active = []
        browser.notice = ""
        let requested = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldAutoDisable = autoDisableFailed
        let interaction = browser.interaction
        let queue = sources

        task = Task {
            let cursor = ValidationCursor(queue)
            let workers = (0..<min(Self.concurrency, queue.count)).map { _ in
                Task { @MainActor in
                    while !Task.isCancelled, let source = cursor.next() {
                        active.append(source.name)
                        let report = await Self.checkOne(source, requested: requested, interaction: interaction)
                        if let index = active.firstIndex(of: source.name) { active.remove(at: index) }
                        handle(source, report, autoDisable: shouldAutoDisable)
                    }
                }
            }
            await withTaskCancellationHandler(operation: {
                for worker in workers { await worker.value }
            }, onCancel: {
                for worker in workers { worker.cancel() }
            })
            flushPendingUpdates()
            running = false
            active = []
        }
    }

    private func handle(_ source: SourceRecord, _ report: SourceCheckReport, autoDisable: Bool) {
        completed += 1
        guard report.outcome != .cancelled else { skippedCount += 1; return }
        reports[SourceValidator.storageKey(source)] = report
        onReport(source, report)
        switch Self.verdict(report.outcome) {
        case .usable:
            passedCount += 1
            if autoDisable && !source.isEnabled { pendingUpdates[source.sourceURL] = true }
        case .unusable:
            failedCount += 1
            if autoDisable {
                if source.isEnabled { disabledCount += 1 }
                pendingUpdates[source.sourceURL] = false
            }
        case .skipped:
            skippedCount += 1
        }
        if pendingUpdates.count >= 10 { flushPendingUpdates() }
    }
}
