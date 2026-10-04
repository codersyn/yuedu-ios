import Foundation

/// Each source/book/chapter owns a scope; persisted nulls prevent stale snapshots resurrecting deleted values.
final class RuleVariables {
    private var values: [String: String]
    private let parent: RuleVariables?
    private let lock = NSLock()
    let store: ScriptStateStore
    let owner: String
    let fonts: ReaderFontCache
    private var namespace: String?
    private var deleted = Set<String>()
    init(_ values: [String: String] = [:], parent: RuleVariables? = nil,
         store: ScriptStateStore? = nil, owner: String = "", namespace: String? = nil) {
        self.values = values; self.parent = parent; self.store = store ?? parent?.store ?? ScriptStateStore.shared
        self.owner = owner; self.namespace = namespace
        fonts = parent?.fonts ?? ReaderFontCache()
    }
    func scope(_ owner: String) -> RuleVariables? { self.owner == owner ? self : parent?.scope(owner) }
    static func lookup(_ key: String, bindings: [String: Any], variables: RuleVariables) throws -> String {
        if key == "bookName", let book = bindings["book"] as? [String: Any] { return book["name"] as? String ?? "" }
        if key == "title", let chapter = bindings["chapter"] as? [String: Any] { return chapter["title"] as? String ?? "" }
        return try variables.get(key)
    }
    func own(_ key: String) throws -> String {
        lock.lock(); defer { lock.unlock() }
        if let namespace {
            if let stored = try store.read(namespace, key) { return try ScriptStateStore.object(stored) as? String ?? "" }
            if let value = values[key] { try store.write(namespace, key, value: ScriptStateStore.value(value)); return value }
        }
        return values[key] ?? ""
    }
    func get(_ key: String) throws -> String {
        let value = try own(key)
        if !value.isEmpty { return value }
        return try parent?.get(key) ?? ""
    }
    func bind(_ namespace: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard self.namespace == nil else { return }
        for (key, value) in values { try store.write(namespace, key, value: ScriptStateStore.value(value)) }
        for key in deleted { try store.write(namespace, key, value: ScriptStateStore.value(NSNull(), kind: "null")) }
        self.namespace = namespace
    }
    func remove(_ key: String) throws {
        lock.lock(); defer { lock.unlock() }
        if let namespace { try store.write(namespace, key, value: ScriptStateStore.value(NSNull(), kind: "null")) }
        values.removeValue(forKey: key)
        deleted.insert(key)
    }
    func put(_ key: String, _ value: String) throws {
        try putChecked(key, value: value)
    }
    private func putChecked(_ key: String, value: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard key.utf8.count <= 1024, value.utf8.count <= 1024 * 1024,
              values[key] != nil || values.count < 256 else { throw ReaderError.unsupported("变量大小或数量超过限制") }
        let total = values.reduce(0) { total, item in total + item.key.utf8.count + item.value.utf8.count }
        let previous = values[key].map { key.utf8.count + $0.utf8.count } ?? 0
        let size = total - previous + key.utf8.count + value.utf8.count
        guard size <= 4 * 1024 * 1024 else { throw ReaderError.unsupported("变量总量超过 4 MiB") }
        if let namespace { try store.write(namespace, key, value: ScriptStateStore.value(value)) }
        values[key] = value
        deleted.remove(key)
    }
    var snapshot: [String: String] { lock.lock(); defer { lock.unlock() }; return values }
}
