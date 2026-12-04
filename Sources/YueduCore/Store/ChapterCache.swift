import Foundation
import CryptoKit

public final class ChapterCache {
    private let directory: URL
    private let lock = NSLock()
    private var memory: [String: String] = [:]
    private var order: [String] = []
    private let memoryLimit = 64

    public init(directory: URL) { self.directory = directory }

    private func key(sourceURL: String, chapterID: String) -> String {
        SHA256.hash(data: Data((sourceURL + "\n" + chapterID).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public func read(sourceURL: String, chapterID: String) -> String? {
        let k = key(sourceURL: sourceURL, chapterID: chapterID)
        lock.lock()
        if let cached = memory[k] { lock.unlock(); return cached }
        lock.unlock()
        let file = directory.appendingPathComponent(k + ".txt")
        guard let data = try? Data(contentsOf: file), data.count <= 8 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        storeInMemory(k, text)
        return text
    }

    public func write(_ text: String, sourceURL: String, chapterID: String) {
        guard !text.isEmpty, text.utf8.count <= 8 * 1024 * 1024 else { return }
        let k = key(sourceURL: sourceURL, chapterID: chapterID)
        storeInMemory(k, text)
        let file = directory.appendingPathComponent(k + ".txt")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: file, options: .atomic)
    }

    public func remove(sourceURL: String, chapterID: String) {
        let k = key(sourceURL: sourceURL, chapterID: chapterID)
        lock.lock()
        memory.removeValue(forKey: k)
        order.removeAll { $0 == k }
        lock.unlock()
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(k + ".txt"))
    }

    public func contains(sourceURL: String, chapterID: String) -> Bool {
        let k = key(sourceURL: sourceURL, chapterID: chapterID)
        lock.lock()
        let inMemory = memory[k] != nil
        lock.unlock()
        if inMemory { return true }
        let file = directory.appendingPathComponent(k + ".txt")
        return FileManager.default.fileExists(atPath: file.path)
    }

    public func cachedChapterIDs(sourceURL: String, chapterIDs: [String]) -> Set<String> {
        var result = Set<String>()
        result.reserveCapacity(chapterIDs.count)
        for id in chapterIDs where contains(sourceURL: sourceURL, chapterID: id) {
            result.insert(id)
        }
        return result
    }

    public func cachedCount(sourceURL: String, chapterIDs: [String]) -> Int {
        var count = 0
        for id in chapterIDs where contains(sourceURL: sourceURL, chapterID: id) {
            count += 1
        }
        return count
    }

    public func removeBook(sourceURL: String, chapterIDs: [String]) {
        for id in chapterIDs {
            remove(sourceURL: sourceURL, chapterID: id)
        }
    }

    public func totalSizeBytes() -> Int64 {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for url in urls where url.pathExtension == "txt" {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    public func clearAll() {
        lock.lock()
        memory.removeAll()
        order.removeAll()
        lock.unlock()
        try? FileManager.default.removeItem(at: directory)
    }

    private func storeInMemory(_ key: String, _ text: String) {
        lock.lock()
        defer { lock.unlock() }
        if memory[key] == nil {
            order.append(key)
            if order.count > memoryLimit {
                let evicted = order.removeFirst()
                memory.removeValue(forKey: evicted)
            }
        }
        memory[key] = text
    }
}
