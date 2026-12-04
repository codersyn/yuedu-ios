import Foundation
import LegadoImport
import LegadoReader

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
        try saveBatch([(source, report)])
    }

    public func saveBatch(_ entries: [(SourceRecord, SourceCheckReport)]) throws {
        guard !entries.isEmpty else { return }
        var updated = reports
        for (source, report) in entries {
            guard report.sourceFingerprint == SourceValidator.fingerprint(source) else {
                throw ReaderError.configuration("检测记录与规则不一致")
            }
            updated[SourceValidator.storageKey(source)] = report
        }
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
