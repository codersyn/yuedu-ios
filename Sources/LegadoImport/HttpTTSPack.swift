import Foundation

public struct HttpTTSRecord: Codable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let url: String
    public let contentType: String
    public let header: String
    public let concurrentRate: String
    public let enabledCookieJar: Bool
    public let loginUrl: String
    public let loginUi: String
    public let loginCheckJs: String
    public let lastUpdateTime: Int64

    public init(
        id: String? = nil,
        name: String,
        url: String,
        contentType: String = "",
        header: String = "",
        concurrentRate: String = "0",
        enabledCookieJar: Bool = false,
        loginUrl: String = "",
        loginUi: String = "",
        loginCheckJs: String = "",
        lastUpdateTime: Int64 = 0
    ) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id.flatMap { $0.isEmpty ? nil : $0 } ?? "\(cleanName)::\(cleanURL)"
        self.name = cleanName
        self.url = cleanURL
        self.contentType = contentType.trimmingCharacters(in: .whitespacesAndNewlines)
        self.header = header.trimmingCharacters(in: .whitespacesAndNewlines)
        self.concurrentRate = concurrentRate.trimmingCharacters(in: .whitespacesAndNewlines)
        self.enabledCookieJar = enabledCookieJar
        self.loginUrl = loginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        self.loginUi = loginUi.trimmingCharacters(in: .whitespacesAndNewlines)
        self.loginCheckJs = loginCheckJs.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastUpdateTime = lastUpdateTime
    }

    public var hostDisplay: String {
        if let schemeRange = url.range(of: "://") {
            let after = url[schemeRange.upperBound...]
            let end = after.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "," || $0.isWhitespace }) ?? after.endIndex
            let host = String(after[..<end])
            if !host.isEmpty { return host }
        }
        return "在线语音"
    }

    public static func isPlausibleURLRule(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return lower.contains("http://")
            || lower.contains("https://")
            || lower.contains("<js>")
            || lower.contains("@js:")
    }
}

public struct HttpTTSPack {
    public static let maximumBytes = 8 * 1024 * 1024
    public let inputCount: Int
    public let engines: [HttpTTSRecord]
    public let rejected: [RejectedSource]
    public let duplicateCount: Int

    public static func decode(_ data: Data) throws -> HttpTTSPack {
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
            entries = [object]
        } else {
            throw SourceImportError.invalidRoot
        }

        var records: [HttpTTSRecord] = []
        var positions: [String: Int] = [:]
        var rejected: [RejectedSource] = []
        var duplicates = 0

        for (offset, entry) in entries.enumerated() {
            guard let fields = entry as? [String: Any],
                  let name = (fields["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let url = (fields["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty,
                  HttpTTSRecord.isPlausibleURLRule(url) else {
                rejected.append(RejectedSource(position: offset + 1, reason: "缺少有效朗读名称或请求 URL 规则（说明文本条目已跳过）。"))
                continue
            }

            let record = HttpTTSRecord(
                id: parseID(fields["id"]),
                name: name,
                url: url,
                contentType: fields["contentType"] as? String ?? "",
                header: fields["header"] as? String ?? "",
                concurrentRate: parseString(fields["concurrentRate"]) ?? "0",
                enabledCookieJar: parseBool(fields["enabledCookieJar"]),
                loginUrl: fields["loginUrl"] as? String ?? "",
                loginUi: fields["loginUi"] as? String ?? "",
                loginCheckJs: fields["loginCheckJs"] as? String ?? "",
                lastUpdateTime: parseInt64(fields["lastUpdateTime"])
            )
            if let existing = positions[record.id] {
                records[existing] = record
                duplicates += 1
            } else {
                positions[record.id] = records.count
                records.append(record)
            }
        }

        return HttpTTSPack(inputCount: entries.count, engines: records, rejected: rejected, duplicateCount: duplicates)
    }

    private static func parseID(_ value: Any?) -> String? {
        if let s = value as? String {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let n = value as? Int64 { return String(n) }
        if let n = value as? Int { return String(n) }
        if let d = value as? Double, d.isFinite {
            if d.rounded() == d, d >= Double(Int64.min), d <= Double(Int64.max) {
                return String(Int64(d))
            }
            return String(d)
        }
        return nil
    }

    private static func parseString(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? Int { return String(n) }
        if let d = value as? Double, d.isFinite { return String(d) }
        return nil
    }

    private static func parseBool(_ value: Any?) -> Bool {
        if let flag = value as? Bool { return flag }
        if let num = value as? Int { return num != 0 }
        return false
    }

    private static func parseInt64(_ value: Any?) -> Int64 {
        if let n = value as? Int64 { return n }
        if let n = value as? Int { return Int64(n) }
        if let d = value as? Double, d.isFinite, d >= Double(Int64.min), d <= Double(Int64.max) { return Int64(d) }
        return 0
    }
}

public final class HttpTTSLibrary {
    public private(set) var engines: [HttpTTSRecord] = []
    private let file: URL
    private var loaded = false

    public init(file: URL) { self.file = file }

    public func load() throws {
        loaded = false
        guard FileManager.default.fileExists(atPath: file.path) else {
            engines = []
            loaded = true
            return
        }
        let data = try Data(contentsOf: file)
        engines = try JSONDecoder().decode([HttpTTSRecord].self, from: data)
        loaded = true
    }

    public func merge(_ pack: HttpTTSPack) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        guard !pack.engines.isEmpty else { throw SourceLibraryError.emptyImport }
        var next = engines
        var indices = Dictionary(uniqueKeysWithValues: next.enumerated().map { ($0.element.id, $0.offset) })
        for engine in pack.engines {
            if let index = indices[engine.id] { next[index] = engine }
            else { indices[engine.id] = next.count; next.append(engine) }
        }
        try persist(next)
    }

    public func remove(ids: Set<String>) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        let next = engines.filter { !ids.contains($0.id) }
        try persist(next)
    }

    public func clear() throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        try persist([])
    }

    private func persist(_ next: [HttpTTSRecord]) throws {
        let data = try JSONEncoder().encode(next)
        guard data.count <= HttpTTSPack.maximumBytes else { throw SourceImportError.tooLarge }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        engines = next
    }
}
