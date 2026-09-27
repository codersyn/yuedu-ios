import Foundation

public struct SourceRecord {
    public let sourceURL: String
    public let name: String
    /// Keep every rule and unknown field; importing must not rewrite scripts.
    public let fields: [String: Any]

    public func encoded() throws -> Data {
        try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
    }
}

public struct RejectedSource: Codable {
    /// One-based position in the original JSON array, before deduplication.
    public let position: Int
    public let reason: String
}

public struct SourcePack {
    public static let maximumBytes = 32 * 1024 * 1024
    public let inputCount: Int
    public let sources: [SourceRecord]
    public let rejected: [RejectedSource]
    public let duplicateCount: Int

    public static func decode(_ data: Data) throws -> SourcePack {
        guard data.count <= maximumBytes else { throw SourceImportError.tooLarge }
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw SourceImportError.invalidJSON
        }
        let entries: [Any]
        if let array = root as? [Any] {
            entries = array
        } else if let object = root as? [String: Any] {
            if let wrapped = object["bookSources"] {
                guard let array = wrapped as? [Any] else { throw SourceImportError.invalidRoot }
                entries = array
            } else if object["bookSourceUrl"] != nil {
                entries = [object]
            } else {
                throw SourceImportError.invalidRoot
            }
        } else {
            throw SourceImportError.invalidRoot
        }

        var records: [SourceRecord] = []
        var positions: [String: Int] = [:]
        var rejected: [RejectedSource] = []
        var duplicates = 0
        for (offset, entry) in entries.enumerated() {
            guard let fields = entry as? [String: Any],
                  let url = fields["bookSourceUrl"] as? String,
                  let name = fields["bookSourceName"] as? String,
                  !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                rejected.append(RejectedSource(position: offset + 1,
                    reason: "缺少非空字符串 bookSourceUrl 或 bookSourceName。"))
                continue
            }
            let record = SourceRecord(sourceURL: url, name: name, fields: fields)
            if let existing = positions[url] {
                records[existing] = record
                duplicates += 1
            } else {
                positions[url] = records.count
                records.append(record)
            }
        }
        return SourcePack(inputCount: entries.count, sources: records,
                          rejected: rejected, duplicateCount: duplicates)
    }
}
