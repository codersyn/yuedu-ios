import Foundation

/// Cache immutable syntax only; source responses and predicate results are never cached.
final class JSONPathCache {
    private let lock = NSLock()
    private let maximumEntries: Int
    private let maximumBytes: Int
    private var entries: [String: [JSONPath.Step]] = [:]
    private var order: [String] = []
    private var bytes = 0
    init(maximumEntries: Int = 128, maximumBytes: Int = 256 * 1024) {
        self.maximumEntries = max(0, maximumEntries); self.maximumBytes = max(0, maximumBytes)
    }
    func steps(_ path: String) throws -> [JSONPath.Step] {
        lock.lock()
        if let result = entries[path] { touch(path); lock.unlock(); return result }
        lock.unlock()
        let parsed = try JSONPath.parse(path)
        guard maximumEntries > 0, path.utf8.count <= maximumBytes else { return parsed }
        lock.lock(); defer { lock.unlock() }
        if let existing = entries[path] { touch(path); return existing }
        while order.count >= maximumEntries || bytes + path.utf8.count > maximumBytes {
            let oldest = order.removeFirst(); entries.removeValue(forKey: oldest); bytes -= oldest.utf8.count
        }
        entries[path] = parsed; order.append(path); bytes += path.utf8.count
        return parsed
    }
    private func touch(_ path: String) {
        if let index = order.firstIndex(of: path) { order.remove(at: index) }
        order.append(path)
    }
    var count: Int { lock.lock(); defer { lock.unlock() }; return entries.count }
}
