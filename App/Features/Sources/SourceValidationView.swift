import SwiftUI
import LegadoImport
import LegadoReader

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
    let onRecordChecksBatch: ([(SourceRecord, SourceCheckReport)]) -> Void
    var onSetSourcesEnabled: ([String: Bool]) -> Void = { _ in }

    private enum Verdict { case usable, unusable, untested }
    private enum Filter: String, CaseIterable {
        case all = "全部"
        case usable = "可用"
        case unusable = "不可用"
        case untested = "未检测"
    }

    private static let concurrency = 16
    private static let perSourceTimeout: TimeInterval = 12
    private static let flushBatchSize = 16

    @State private var keyword = ""
    @State private var autoDisableFailed = true
    @State private var filter: Filter = .all
    @State private var reports: [String: SourceCheckReport] = [:]
    @State private var running = false
    @State private var task: Task<Void, Never>?
    @State private var activeIDs: Set<String> = []
    @State private var completed = 0
    @State private var usableCount = 0
    @State private var unusableCount = 0
    @State private var pendingReports: [(SourceRecord, SourceCheckReport)] = []
    @State private var pendingUpdates: [String: Bool] = [:]
    @StateObject private var browser = ReaderBrowserController()

    init(
        sources: [SourceRecord],
        initialReports: [String: SourceCheckReport],
        onRecordChecksBatch: @escaping ([(SourceRecord, SourceCheckReport)]) -> Void,
        onSetSourcesEnabled: @escaping ([String: Bool]) -> Void = { _ in }
    ) {
        self.sources = sources
        self.initialReports = initialReports
        self.onRecordChecksBatch = onRecordChecksBatch
        self.onSetSourcesEnabled = onSetSourcesEnabled
    }

    private func report(for source: SourceRecord) -> SourceCheckReport? {
        let key = SourceValidator.storageKey(source)
        return reports[key] ?? initialReports[key]
    }

    private func verdict(for source: SourceRecord) -> Verdict {
        guard let report = report(for: source), report.outcome != .cancelled, report.outcome != .notRun else {
            return .untested
        }
        return report.isUsable ? .usable : .unusable
    }

    private var filteredSources: [SourceRecord] {
        switch filter {
        case .all: return sources
        case .usable:
            return sources
                .filter { verdict(for: $0) == .usable }
                .sorted { (report(for: $0)?.durationMs ?? Int.max) < (report(for: $1)?.durationMs ?? Int.max) }
        case .unusable: return sources.filter { verdict(for: $0) == .unusable }
        case .untested: return sources.filter { verdict(for: $0) == .untested }
        }
    }

    private var enabledUnusableURLs: [String] {
        sources.compactMap { source in
            guard source.isEnabled, verdict(for: source) == .unusable else { return nil }
            return source.sourceURL
        }
    }

    var body: some View {
        List {
            Section {
                TextField("检测关键词（留空默认「我的」）", text: $keyword)
                    .font(AppTypography.body)
                    .disabled(running)
                    .listRowBackground(AppPalette.surface)
                    .listRowSeparatorTint(AppPalette.divider)

                Toggle("自动禁用不可用书源", isOn: $autoDisableFailed)
                    .font(AppTypography.body)
                    .tint(AppPalette.accent)
                    .disabled(running)
                    .listRowBackground(AppPalette.surface)
                    .listRowSeparatorTint(AppPalette.divider)

                Button {
                    if running { task?.cancel() }
                    else { start() }
                } label: {
                    Text(running ? "停止检测（\(completed)／\(sources.count)）" : "开始检测（\(sources.count) 条）")
                        .font(AppTypography.bodyMedium)
                        .foregroundColor(running ? AppPalette.statusSlow : AppPalette.accent)
                }
                .disabled(sources.isEmpty)
                .listRowBackground(AppPalette.surface)
                .listRowSeparatorTint(AppPalette.divider)

                if !enabledUnusableURLs.isEmpty && !running {
                    Button {
                        let updates = Dictionary(uniqueKeysWithValues: enabledUnusableURLs.map { ($0, false) })
                        onSetSourcesEnabled(updates)
                    } label: {
                        Text("一键禁用不可用书源（\(enabledUnusableURLs.count) 条）")
                            .font(AppTypography.bodyMedium)
                            .foregroundColor(AppPalette.statusSlow)
                    }
                    .listRowBackground(AppPalette.surface)
                    .listRowSeparatorTint(AppPalette.divider)
                }

                if running {
                    ProgressView(value: Double(completed), total: Double(max(1, sources.count)))
                        .tint(AppPalette.accent)
                        .listRowBackground(AppPalette.surface)
                        .listRowSeparatorTint(AppPalette.divider)
                }

                if running || completed > 0 {
                    Text("已检 \(completed)／\(sources.count) · 可用 \(usableCount) · 不可用 \(unusableCount)")
                        .font(AppTypography.meta.monospacedDigit())
                        .foregroundColor(AppPalette.secondaryInk)
                        .listRowBackground(AppPalette.surface)
                        .listRowSeparatorTint(AppPalette.divider)
                }

                Picker("筛选", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(AppPalette.surface)
            } header: {
                Text("快速检测 · \(Self.concurrency) 并发 · \(Int(Self.perSourceTimeout)) 秒超时")
                    .font(AppTypography.metaMedium)
                    .foregroundColor(AppPalette.secondaryInk)
                    .textCase(nil)
            }

            Section {
                ForEach(filteredSources, id: \.sourceURL) { source in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(source.name)
                                .font(AppTypography.bodyMedium)
                                .foregroundColor(AppPalette.ink)
                                .lineLimit(1)
                            if !source.host.isEmpty {
                                Text(source.host)
                                    .font(AppTypography.meta)
                                    .foregroundColor(AppPalette.secondaryInk)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        statusBadge(for: source)
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: AppMetrics.pagePadding, bottom: 10, trailing: AppMetrics.pagePadding))
                    .listRowBackground(AppPalette.canvas)
                    .listRowSeparatorTint(AppPalette.divider)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(AppPalette.canvas)
        .navigationTitle("书源检测")
        .onDisappear {
            task?.cancel()
            flushPending()
        }
    }

    @ViewBuilder
    private func statusBadge(for source: SourceRecord) -> some View {
        if activeIDs.contains(source.sourceURL) {
            ProgressView()
                .tint(AppPalette.accent)
        } else {
            let currentReport = report(for: source)
            switch verdict(for: source) {
            case .usable:
                LatencyStatusView(
                    durationText: currentReport?.formattedDuration ?? "可用",
                    tint: AppPalette.latencyColor(for: currentReport?.durationMs)
                )
            case .unusable:
                HStack(spacing: 6) {
                    if let latency = currentReport?.formattedDuration {
                        Text(latency)
                            .font(AppTypography.meta.monospacedDigit())
                            .foregroundColor(AppPalette.secondaryInk)
                    }
                    Text("不可用")
                        .font(AppTypography.metaMedium)
                        .foregroundColor(AppPalette.statusSlow)
                }
                .fixedSize()
            case .untested:
                Text("未检测")
                    .font(AppTypography.meta)
                    .foregroundColor(AppPalette.secondaryInk)
            }
        }
    }

    private func flushPending() {
        if !pendingReports.isEmpty {
            let batch = pendingReports
            pendingReports = []
            onRecordChecksBatch(batch)
        }
        if !pendingUpdates.isEmpty {
            let updates = pendingUpdates
            pendingUpdates = [:]
            onSetSourcesEnabled(updates)
        }
    }

    nonisolated private static func checkOne(
        _ source: SourceRecord,
        requested: String,
        interaction: ReaderInteraction
    ) async -> SourceCheckReport {
        let sourceKeyword = SourceValidator.checkKeyword(for: source)
        let query = requested.isEmpty ? sourceKeyword : requested
        return await SourceValidator.checkUsable(
            source,
            keyword: query,
            interaction: interaction,
            timeout: perSourceTimeout
        )
    }

    private func start() {
        running = true
        completed = 0
        usableCount = 0
        unusableCount = 0
        pendingReports = []
        pendingUpdates = [:]
        activeIDs = []
        let requested = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldAutoDisable = autoDisableFailed
        let interaction = browser.automaticOnlyInteraction
        let queue = sources

        task = Task {
            let cursor = ValidationCursor(queue)
            let workers = (0..<min(Self.concurrency, queue.count)).map { _ in
                Task { @MainActor in
                    while !Task.isCancelled, let source = cursor.next() {
                        activeIDs.insert(source.sourceURL)
                        let report = await Task.detached(priority: .utility) {
                            await Self.checkOne(source, requested: requested, interaction: interaction)
                        }.value
                        activeIDs.remove(source.sourceURL)
                        handle(source, report, autoDisable: shouldAutoDisable)
                    }
                }
            }
            await withTaskCancellationHandler(operation: {
                for worker in workers { await worker.value }
            }, onCancel: {
                for worker in workers { worker.cancel() }
            })
            flushPending()
            running = false
            activeIDs = []
        }
    }

    private func handle(_ source: SourceRecord, _ report: SourceCheckReport, autoDisable: Bool) {
        completed += 1
        guard report.outcome != .cancelled else { return }
        reports[SourceValidator.storageKey(source)] = report
        pendingReports.append((source, report))
        if report.isUsable {
            usableCount += 1
            if autoDisable && !source.isEnabled { pendingUpdates[source.sourceURL] = true }
        } else {
            unusableCount += 1
            if autoDisable && source.isEnabled { pendingUpdates[source.sourceURL] = false }
        }
        if pendingReports.count >= Self.flushBatchSize {
            flushPending()
        }
    }
}
