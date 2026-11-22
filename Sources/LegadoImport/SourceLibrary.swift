import Foundation

public enum SourceLibraryError: Error, LocalizedError {
    case damagedStore
    case emptyImport
    public var errorDescription: String? {
        switch self {
        case .damagedStore: return "本地书源文件损坏，已保留原文件，停止写入。"
        case .emptyImport: return "没有可保存的有效书源。"
        }
    }
}

/// Access from a single serial executor. Write to disk before publishing state.
public final class SourceLibrary {
    public private(set) var sources: [SourceRecord] = []
    private let file: URL
    private var loaded = false

    public init(file: URL) { self.file = file }

    public func load() throws {
        loaded = false
        guard FileManager.default.fileExists(atPath: file.path) else {
            sources = []
            loaded = true
            return
        }
        let pack = try SourcePack.decode(Data(contentsOf: file))
        guard pack.rejected.isEmpty, pack.duplicateCount == 0 else {
            throw SourceLibraryError.damagedStore
        }
        sources = pack.sources
        loaded = true
    }

    /// Same source ID updates rules; new IDs append, preserving other sources.
    public func merge(_ pack: SourcePack) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        guard !pack.sources.isEmpty else { throw SourceLibraryError.emptyImport }
        var next = sources
        var indices = Dictionary(uniqueKeysWithValues: next.enumerated().map { ($0.element.sourceURL, $0.offset) })
        for source in pack.sources {
            if let index = indices[source.sourceURL] { next[index] = source }
            else { indices[source.sourceURL] = next.count; next.append(source) }
        }
        try persist(next)
    }

    public func remove(sourceURLs: Set<String>) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        let next = sources.filter { !sourceURLs.contains($0.sourceURL) }
        try persist(next)
    }

    public func setEnabled(_ enabled: Bool, for sourceURL: String) throws {
        try setEnabledBatch([sourceURL: enabled])
    }

    public func setEnabledBatch(_ updates: [String: Bool]) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        guard !updates.isEmpty else { return }
        var next = sources
        var changed = false
        for index in next.indices {
            if let enabled = updates[next[index].sourceURL], next[index].isEnabled != enabled {
                next[index] = next[index].withEnabled(enabled)
                changed = true
            }
        }
        guard changed else { return }
        try persist(next)
    }

    public func clear() throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        try persist([])
    }

    private func persist(_ next: [SourceRecord]) throws {
        var data = Data("[".utf8)
        for (index, source) in next.enumerated() {
            let record = try source.encoded()
            guard record.count + data.count + 2 <= SourcePack.maximumBytes else { throw SourceImportError.tooLarge }
            if index > 0 { data.append(44) }
            data.append(record)
        }
        data.append(93)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        sources = next
    }
}
