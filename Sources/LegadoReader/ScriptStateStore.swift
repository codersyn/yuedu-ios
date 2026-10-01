import Foundation
import CryptoKit

/// App-private script state. Keys are data, never file paths.
public final class ScriptStateStore {
    struct Value: Codable {
        let kind: String
        let data: Data
        var deadline: TimeInterval = 0
    }
    private struct Archive: Codable { let version: Int; let entries: [String: Value] }
    private let file: URL?
    private let now: () -> Date
    private let lock = NSLock()
    private var entries: [String: Value] = [:]
    private var memory: [String: Value] = [:]
    private var startupError: Error?
    private var keychain = false
    private var secrets: [String: String] = [:]
    func loginInfo(_ source: String) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        if let startupError { throw ReaderError.rule("登录信息读取", startupError) }
        return keychain ? try ScriptCredentials.read(source) : secrets[source]
    }
    func putLoginInfo(_ source: String, _ value: String?) throws {
        lock.lock(); defer { lock.unlock() }
        if let startupError { throw ReaderError.rule("登录信息写入", startupError) }
        guard source.utf8.count <= 65536, (value?.utf8.count ?? 0) <= 65536,
              secrets[source] != nil || secrets.count < 256 else { throw ReaderError.unsupported("登录信息大小或数量超过限制") }
        if keychain { try ScriptCredentials.write(source, value: value) }
        else { secrets[source] = value }
    }
    private var logs: [String] = []
    func log(_ text: String) {
        lock.lock(); defer { lock.unlock() }
        logs.append(String(text.prefix(2048)))
        if logs.count > 32 { logs.removeFirst(logs.count - 32) }
    }
    var debugMessages: [String] { lock.lock(); defer { lock.unlock() }; return logs }
    public static let shared: ScriptStateStore = {
        #if os(iOS)
        do {
            let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
            let store = try ScriptStateStore(fileURL: root.appendingPathComponent("ReaderScriptState/state.json"))
            store.keychain = true
            return store
        } catch { return ScriptStateStore(failure: error) }
        #else
        return try! ScriptStateStore()
        #endif
    }()

    /// A nil URL provides an isolated, memory-only store for tests and probes.
    public init(fileURL: URL? = nil, clock: @escaping () -> Date = Date.init) throws {
        file = fileURL; now = clock
        if let fileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
                guard attributes[.type] as? FileAttributeType == .typeRegular,
                      (attributes[.size] as? NSNumber)?.intValue ?? Int.max <= 4 * 1024 * 1024 else {
                    throw ReaderError.unsupported("脚本状态文件类型或大小超过限制")
                }
                let archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: fileURL))
                guard archive.version == 1, archive.entries.count <= 4096 else {
                    throw ReaderError.unsupported("脚本状态文件版本或数量不受支持")
                }
                for (key, value) in archive.entries {
                    guard key.utf8.count <= 8192, value.data.count <= 1024 * 1024,
                          ["string", "bytes", "json", "null"].contains(value.kind), value.deadline.isFinite else {
                        throw ReaderError.unsupported("脚本状态文件包含无效记录")
                    }
                    let object = try JSONSerialization.jsonObject(with: value.data, options: [.fragmentsAllowed])
                    switch value.kind {
                    case "string": guard object is String else { throw ReaderError.configuration("脚本状态字符串类型无效") }
                    case "null": guard object is NSNull else { throw ReaderError.configuration("脚本状态删除标记无效") }
                    case "bytes":
                        guard let bytes = object as? [Int], bytes.allSatisfy({ (-128...255).contains($0) }) else { throw ReaderError.configuration("脚本状态字节类型无效") }
                    default: break
                    }
                }
                entries = archive.entries
            } catch { throw ReaderError.rule("脚本状态读取", error) }
        }
    }
    private init(failure: Error) { file = nil; now = Date.init; startupError = failure }

    static func namespace(_ parts: String...) -> String {
        let data = try! JSONSerialization.data(withJSONObject: parts)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    private func storageKey(_ namespace: String, _ key: String) throws -> String {
        guard namespace.utf8.count <= 6144, key.utf8.count <= 1024 else {
            throw ReaderError.unsupported("脚本状态键超过限制")
        }
        return Self.namespace(namespace, key)
    }
    func read(_ namespace: String, _ key: String, memoryOnly: Bool = false) throws -> Value? {
        lock.lock(); defer { lock.unlock() }
        if let startupError { throw ReaderError.rule("脚本状态读取", startupError) }
        let value = (memoryOnly ? memory : entries)[try storageKey(namespace, key)]
        guard let value, value.deadline == 0 || value.deadline > now().timeIntervalSince1970 else { return nil }
        return value
    }
    func write(_ namespace: String, _ key: String, value: Value?, seconds: Int = 0, memoryOnly: Bool = false) throws {
        lock.lock(); defer { lock.unlock() }
        if let startupError { throw ReaderError.rule("脚本状态写入", startupError) }
        guard seconds >= 0, seconds <= Int(Int32.max) else { throw ReaderError.unsupported("缓存有效期超出范围") }
        let key = try storageKey(namespace, key)
        var updated = memoryOnly ? memory : entries
        updated = updated.filter { $0.value.deadline == 0 || $0.value.deadline > now().timeIntervalSince1970 }
        if var value {
            guard value.data.count <= 1024 * 1024 else { throw ReaderError.unsupported("脚本状态值超过 1 MiB") }
            value.deadline = seconds == 0 ? 0 : now().timeIntervalSince1970 + Double(seconds)
            updated[key] = value
        } else { updated.removeValue(forKey: key) }
        guard updated.count <= 4096 else { throw ReaderError.unsupported("脚本状态超过 4096 项") }
        let encoded = try JSONEncoder().encode(Archive(version: 1, entries: updated))
        guard encoded.count <= 4 * 1024 * 1024 else { throw ReaderError.unsupported("脚本状态总量超过 4 MiB") }
        if !memoryOnly, let file {
            do {
                let directory = file.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                try encoded.write(to: file, options: [.atomic])
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
                #if os(iOS)
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file.path)
                #endif
            } catch { throw ReaderError.rule("脚本状态写入", error) }
        }
        if memoryOnly { memory = updated } else { entries = updated }
    }
    static func value(_ object: Any, kind: String = "string") throws -> Value {
        Value(kind: kind, data: try JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed]))
    }
    static func object(_ value: Value?) throws -> Any {
        guard let value else { return NSNull() }
        return try JSONSerialization.jsonObject(with: value.data, options: [.fragmentsAllowed])
    }
}
