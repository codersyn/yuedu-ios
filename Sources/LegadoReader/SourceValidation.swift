import Foundation
import CryptoKit
#if canImport(LegadoImport)
import LegadoImport
#endif

public struct SourceCheckObservation: Codable, Equatable, Identifiable {
    public let stage: String
    public let detail: String
    public var id: String { stage + detail }
}

public struct SourceCheckReport: Codable, Equatable {
    public enum Outcome: String, Codable {
        case samplePassed, partial, compatibility, configuration, response, network, interaction, uncertain, noResults, cancelled, notRun
        public var label: String {
            switch self {
            case .samplePassed: return "样本阅读链路通过"
            case .partial: return "正文抽查通过，身份未完整核对"
            case .compatibility: return "引擎兼容／执行边界"
            case .configuration: return "书源规则配置有问题"
            case .response: return "网站／接口本次请求失败"
            case .network: return "网络请求失败"
            case .interaction: return "需要完成人工验证"
            case .uncertain: return "规则／响应不匹配，原因待确认"
            case .noResults: return "本次关键词没有结果"
            case .cancelled: return "检测已取消"
            case .notRun: return "尚未实测，缺少检测关键词"
            }
        }
    }
    public let sourceFingerprint: String
    public let engineRevision: String
    public let checkedAt: Date
    public var keyword: String
    public var bookName: String
    public var outcome: Outcome
    public var stage: String
    public var detail: String
    public var observations: [SourceCheckObservation]
    public var issues: [SourceCompatibilityIssue]
    public var summary: String { outcome.label + " · " + stage + (issues.isEmpty ? "" : " · 规则仍有待查项") }
    public func isCurrent(for source: SourceRecord) -> Bool {
        engineRevision == SourceCompatibility.engineRevision && sourceFingerprint == SourceValidator.fingerprint(source)
    }
}

public enum SourceValidator {
    public static func fingerprint(_ source: SourceRecord) -> String {
        guard let data = try? source.encoded() else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    public static func storageKey(_ source: SourceRecord) -> String {
        SHA256.hash(data: Data(source.sourceURL.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private static func normalized(_ text: String) -> String { text.filter { !$0.isWhitespace } }
    private static func matchingBook(_ books: [ReaderBook], keyword: String, simplify: Bool = false) throws -> ReaderBook? {
        func key(_ text: String) throws -> String {
            normalized(simplify ? try ReaderChinese.convert("t2s", text) : text).lowercased()
        }
        let query = try key(keyword)
        let candidates = try books.map { (book: $0, title: try key($0.title), author: try key($0.author)) }
        return candidates.first { $0.title == query }?.book
            ?? candidates.first { $0.title.contains(query) }?.book
            ?? candidates.first { $0.author.contains(query) }?.book
    }

    /// `.strict` is the engine-regression detector (identity + two distinct long chapters).
    /// `.usability` mirrors Legado's own source check: search → details → TOC → one readable chapter,
    /// tolerant of fuzzy search matches, cosmetic detail-name differences and short chapters.
    public enum CheckMode: Sendable { case strict, usability }
    /// Legado's built-in fallback keyword (CheckSource.keyword).
    public static let defaultKeyword = "我的"

    /// Usability check used by the app: bounded per-source time, one retry on transient network failures.
    public static func checkUsable(_ source: SourceRecord, keyword: String, interaction: ReaderInteraction? = nil,
                                   timeout: TimeInterval = 45, fetch: BookReader.Fetch? = nil,
                                   progress: ((String) -> Void)? = nil) async -> SourceCheckReport {
        var attempt = 0
        while true {
            let work = Task {
                await check(source, keyword: keyword, interaction: interaction, fetch: fetch, progress: progress, mode: .usability)
            }
            let nanos = UInt64(max(1, timeout) * 1_000_000_000)
            let timer = Task { try await Task.sleep(nanoseconds: nanos); work.cancel() }
            var report = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
            timer.cancel()
            if Task.isCancelled { return report }
            if report.outcome == .cancelled {
                // Only the timer can cancel the work while the caller is still running.
                report.outcome = .network
                report.detail = "检测超时：\(Int(timeout)) 秒内未完成搜索→详情→目录→正文。"
                report.observations.append(SourceCheckObservation(stage: report.stage, detail: report.detail))
                return report
            }
            if attempt == 0, report.outcome == .network || report.outcome == .response {
                attempt += 1
                try? await Task.sleep(nanoseconds: 800_000_000)
                if Task.isCancelled { return report }
                continue
            }
            if attempt > 0 {
                report.observations.insert(SourceCheckObservation(stage: "重试", detail: "首次网络失败后已自动重试一次"), at: 0)
            }
            return report
        }
    }

    public static func check(_ source: SourceRecord, keyword: String, expectedTitle: String? = nil,
                             interaction: ReaderInteraction? = nil, fetch: BookReader.Fetch? = nil,
                             hostFetch: ((URLRequest, TimeInterval) throws -> ReaderPage)? = nil,
                             hostBytes: ((URLRequest, TimeInterval) throws -> Data)? = nil,
                             stateStore: ScriptStateStore = .shared,
                             progress: ((String) -> Void)? = nil,
                             mode: CheckMode = .strict) async -> SourceCheckReport {
        let usability = mode == .usability
        var report = SourceCheckReport(sourceFingerprint: fingerprint(source), engineRevision: SourceCompatibility.engineRevision,
            checkedAt: Date(), keyword: String(keyword.prefix(200)), bookName: "", outcome: .uncertain,
            stage: "搜索", detail: "尚未执行", observations: [], issues: SourceCompatibility.inspect(source))
        func record(_ stage: String, _ detail: String) {
            report.observations.append(SourceCheckObservation(stage: stage, detail: detail))
        }
        let reader = BookReader(source: source, stateStore: stateStore, hostFetch: hostFetch, hostBytes: hostBytes, interaction: interaction, fetch: fetch)
        var query = keyword
        if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if usability {
                query = defaultKeyword; report.keyword = defaultKeyword
            } else {
                report.outcome = .notRun; report.stage = "检测参数"; report.detail = "请填写检测关键词，或使用源内的 checkKeyWord；尚未请求网站。"
                return report
            }
        }
        do {
            try Task.checkCancellation()
            guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, query.utf8.count <= 2048 else {
                throw ReaderError.configuration("检测关键词不能为空或超过 2048 字节")
            }
            progress?(report.stage)
            var books = try await reader.search(query)
            try Task.checkCancellation()
            if books.isEmpty, usability, normalized(query) != defaultKeyword {
                record("搜索", "关键词「\(query.prefix(40))」没有结果，改用默认关键词「\(defaultKeyword)」重试")
                query = defaultKeyword; report.keyword = defaultKeyword
                books = try await reader.search(query)
                try Task.checkCancellation()
            }
            record("搜索", "解析到 \(books.count) 本书")
            guard !books.isEmpty else {
                report.outcome = .noResults
                report.detail = usability
                    ? "搜索列表为空（已尝试默认关键词），搜索接口或 ruleSearch 规则可能已失效。"
                    : "只有本次搜索列表为空，尚未检测详情、目录和正文；不能判定书源失效。"
                return report
            }
            let book: ReaderBook
            if let expectedTitle {
                guard let matched = books.first(where: { normalized($0.title) == normalized(expectedTitle) }) else {
                    throw ReaderError.empty("搜索结果没有精确匹配指定书名")
                }
                book = matched
            } else if let matched = try matchingBook(books, keyword: query)
                        ?? matchingBook(books, keyword: query, simplify: true) {
                book = matched
            } else if usability {
                book = books[0]
                record("搜索", "结果与关键词不完全相关，改用首个结果《\(book.title.prefix(40))》继续检测")
            } else {
                report.outcome = .uncertain
                report.detail = "已解析到搜索结果，但书名和作者均未确认与关键词相关；未读取无关书籍。可能是网站忽略了关键词、搜索规则不匹配或需要其他检索词，不能据此认定书源失效。"
                record("搜索", report.detail)
                return report
            }
            report.bookName = String(book.title.prefix(200))
            report.stage = "详情"; progress?(report.stage)
            let details = try await reader.details(book, progress: { stage in report.stage = stage; progress?(stage) })
            try Task.checkCancellation()
            if details.hasNameRule, normalized(details.name) != normalized(book.title) {
                report.stage = "详情"
                if usability { record("详情", "详情书名「\(details.name.prefix(40))」与搜索结果不同（仅提示）") }
                else { throw ReaderError.empty("详情书名与搜索结果不一致") }
            }
            if details.hasAuthorRule, !book.author.isEmpty, normalized(details.author) != normalized(book.author) {
                report.stage = "详情"
                if usability { record("详情", "详情作者与搜索结果不同（仅提示）") }
                else { throw ReaderError.empty("详情作者与搜索结果不一致") }
            }
            let identity = details.hasNameRule && (book.author.isEmpty || details.hasAuthorRule)
            if !usability { record("详情", identity ? "书名与已有作者身份一致" : "缺少完整身份核对规则，无法确认是否为同一本书") }
            record("目录", "解析到 \(details.chapters.count) 章")
            let readable = details.chapters.filter { !$0.isVolume }
            report.stage = "目录"
            if usability {
                guard !readable.isEmpty else { throw ReaderError.empty("目录为空，没有可阅读的章节") }
            } else {
                guard readable.count >= 2 else { throw ReaderError.empty("不足两章正文，卷标题不计入连续正文抽查") }
            }
            let samples = usability
                ? [readable.first(where: { !$0.isVip && !$0.isPay }) ?? readable[0]]
                : Array(readable.prefix(2))
            var previous = ""
            for (index, chapter) in samples.enumerated() {
                report.stage = "正文第 \(index + 1) 章"; progress?(report.stage)
                try Task.checkCancellation()
                let text = try await reader.content(chapter)
                try Task.checkCancellation()
                let clean = normalized(text)
                if usability {
                    guard clean.count >= 10 else { throw ReaderError.empty("正文为空或不足 10 个字符，ruleContent 规则可能已失效") }
                    record("正文", "《\(chapter.title.prefix(30))》\(clean.count) 个字符")
                } else {
                    guard clean.count >= 100 else { throw ReaderError.empty("正文不足 100 个非空白字符，需人工确认短章节或错误页") }
                    guard clean != previous else { throw ReaderError.empty("不同章节得到相同正文，不能视为阅读成功") }
                    previous = clean
                    record(report.stage, "\(clean.count) 个非空白字符；与前章不同")
                }
            }
            if usability {
                report.outcome = .samplePassed
                report.stage = "搜索→详情→目录→正文"
                report.detail = "已读取《\(book.title.prefix(40))》的目录（\(readable.count) 章）与正文样章，书源可正常使用。"
            } else {
                report.outcome = identity ? .samplePassed : .partial
                report.stage = "搜索→详情→目录→两章正文"
                report.detail = "仅证明所列书籍和两章的本次结果，不代表整源、其他章节或所有规则已兼容。静态引用和未实现配置见下方。"
            }
        } catch {
            if !report.stage.hasPrefix("正文"), let wrapped = error as? ReaderError, case .rule(let field, _) = wrapped {
                if field.hasPrefix("ruleToc.") { report.stage = "目录" }
                else if field.hasPrefix("ruleBookInfo.") { report.stage = "详情" }
            }
            if error is CancellationError || Task.isCancelled {
                report.outcome = .cancelled; report.detail = "检测未完成，没有将书源判为失效。"
            } else {
                switch ReaderFailure.classify(error) {
                case .engine: report.outcome = .compatibility
                case .configuration: report.outcome = .configuration
                case .response: report.outcome = .response
                case .network: report.outcome = .network
                case .interaction: report.outcome = .interaction
                case .uncertain: report.outcome = .uncertain
                }
                report.detail = safeDetail(error) + (usability ? "" : " 本次失败不能据此认定整条书源已失效。")
            }
            record(report.stage, report.detail)
        }
        return report
    }

    private static func safeDetail(_ error: Error) -> String {
        if let error = error as? URLError {
            switch error.code {
            case .cannotFindHost, .dnsLookupFailed: return "域名解析失败；也可能由设备 DNS 或网络环境导致。"
            case .timedOut: return "网络请求超时；未证明网站永久不可用。"
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: return "TLS／证书校验失败。"
            case .notConnectedToInternet, .networkConnectionLost: return "设备网络未连接或连接中断。"
            default: return "网络请求未完成（URL 错误码 \(error.errorCode)）。"
            }
        }
        if let wrapped = error as? ReaderError, case .rule(let field, let underlying) = wrapped { return field + "：" + safeDetail(underlying) }
        if let script = error as? ScriptRuntime.ScriptError, case .failed(let message) = script {
            let names = ["Error", "TypeError", "SyntaxError", "ReferenceError", "RangeError", "InternalError", "EvalError", "URIError", "JavaException"]
            let name = names.first { message.hasPrefix($0 + ":") }
            return "JS 执行失败" + (name.map { "（" + $0 + "）" } ?? "") + "；脚本错误或未覆盖的 Rhino 行为仍需对照确认。"
        }
        return String(error.localizedDescription.prefix(400))
    }
}

/// Reports are local evidence only. Never store response bodies, headers or cookies.
public final class SourceCheckStore {
    private let file: URL
    public private(set) var reports: [String: SourceCheckReport] = [:]
    public init(file: URL) { self.file = file }
    public func load() throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard let size = attributes[.size] as? NSNumber, size.int64Value <= 16 * 1024 * 1024 else {
            throw ReaderError.configuration("检测记录文件超过 16 MiB")
        }
        let data = try Data(contentsOf: file)
        guard data.count <= 16 * 1024 * 1024 else { throw ReaderError.configuration("检测记录文件超过 16 MiB") }
        let decoded = try JSONDecoder().decode([String: SourceCheckReport].self, from: data)
        guard decoded.count <= 5000 else { throw ReaderError.configuration("检测记录超过 5000 条") }
        reports = decoded
    }
    public func save(_ report: SourceCheckReport, source: SourceRecord) throws {
        guard report.sourceFingerprint == SourceValidator.fingerprint(source) else { throw ReaderError.configuration("检测记录与规则不一致") }
        var updated = reports
        updated[SourceValidator.storageKey(source)] = report
        if updated.count > 5000 {
            for entry in updated.sorted(by: { $0.value.checkedAt < $1.value.checkedAt }).prefix(updated.count - 5000) {
                updated.removeValue(forKey: entry.key)
            }
        }
        let data = try JSONEncoder().encode(updated)
        guard data.count <= 16 * 1024 * 1024 else { throw ReaderError.configuration("检测记录超过存储上限") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        reports = updated
    }
}
