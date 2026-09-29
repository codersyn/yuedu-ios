import Foundation

/// In-memory strings only. Each book/chapter owns a child scope.
final class RuleVariables {
    private var values: [String: String]
    private let parent: RuleVariables?
    private let lock = NSLock()
    init(_ values: [String: String] = [:], parent: RuleVariables? = nil) {
        self.values = values; self.parent = parent
    }
    func get(_ key: String) -> String {
        lock.lock(); let value = values[key]; lock.unlock()
        if let value, !value.isEmpty { return value }
        return parent?.get(key) ?? ""
    }
    func put(_ key: String, _ value: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard !key.isEmpty, key.utf8.count <= 1024, value.utf8.count <= 1024 * 1024,
              values[key] != nil || values.count < 256 else { throw ReaderError.unsupported("变量大小或数量超过限制") }
        let size = values.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
            - (values[key].map { key.utf8.count + $0.utf8.count } ?? 0) + key.utf8.count + value.utf8.count
        guard size <= 4 * 1024 * 1024 else { throw ReaderError.unsupported("变量总量超过 4 MiB") }
        values[key] = value
    }
    var snapshot: [String: String] { lock.lock(); defer { lock.unlock() }; return values }
}
