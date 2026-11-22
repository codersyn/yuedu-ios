import Foundation

public struct SourceRecord {
    public let sourceURL: String
    public let name: String
    /// Keep every rule and unknown field; importing must not rewrite scripts.
    public let fields: [String: Any]
    fileprivate var originalJSON: Data? = nil
    fileprivate var rateJSON: Data? = nil

    public var isEnabled: Bool {
        if let flag = fields["enabled"] as? Bool { return flag }
        if let number = fields["enabled"] as? Int { return number != 0 }
        return true
    }
    public var group: String {
        (fields["bookSourceGroup"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    public var isTextSource: Bool {
        (fields["bookSourceType"] as? Int ?? 0) == 0
    }
    public var host: String {
        URL(string: sourceURL)?.host ?? sourceURL
    }
    public func withEnabled(_ enabled: Bool) -> SourceRecord {
        var updated = fields
        updated["enabled"] = enabled
        return SourceRecord(sourceURL: sourceURL, name: name, fields: updated, originalJSON: nil, rateJSON: rateJSON)
    }

    public func encoded() throws -> Data {
        if let originalJSON { return originalJSON }
        return try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
    }
    public func concurrentRateValue() throws -> String? {
        if let text = fields["concurrentRate"] as? String { return text }
        guard let rateJSON else { return fields["concurrentRate"] as? String }
        guard rateJSON.count <= 16384 else { throw SourceRuleJSON.ParseError.tooLarge }
        return try SourceJSON.stringValue(rateJSON)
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
        let document = try SourceJSON(data)
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: Data(document.bytes), options: [.fragmentsAllowed])
        } catch {
            guard let view = try document.stringNumberView(),
                  let object = try? JSONSerialization.jsonObject(with: view, options: [.fragmentsAllowed]) else { throw SourceImportError.invalidJSON }
            root = object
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

        let original = try document.sources()
        guard original.count == entries.count else { throw SourceImportError.invalidJSON }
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
            let record = SourceRecord(sourceURL: url, name: name, fields: fields,
                originalJSON: original[offset].data, rateJSON: original[offset].rate)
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
