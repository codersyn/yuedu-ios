import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func stateStore() throws {
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".tmp/reader-tests/state-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("state.json")
        var time = Date(timeIntervalSince1970: 1000)
        let store = try ScriptStateStore(fileURL: file, clock: { time })
        let sourceKey = ScriptStateStore.namespace("source", "https://fixture.invalid")
        let source = RuleVariables(store: store, owner: "source", namespace: sourceKey)
        let bookKey = ScriptStateStore.namespace("book", "https://fixture.invalid", "book1")
        let book = RuleVariables(parent: source, owner: "book", namespace: bookKey)
        try source.put("shared", "source"); try book.put("shared", "book")
        try check(book.get("shared") == "book" && source.get("shared") == "source", "object scopes share normal variables without overwriting parents")
        let reopened = try ScriptStateStore(fileURL: file, clock: { time })
        let restored = RuleVariables(["shared": "stale"], store: reopened, owner: "book", namespace: bookKey)
        try check(restored.own("shared") == "book", "restart reads latest state instead of stale book snapshot")
        try restored.remove("shared")
        let afterDelete = try ScriptStateStore(fileURL: file)
        try check(RuleVariables(["shared": "stale"], store: afterDelete, owner: "book", namespace: bookKey).own("shared").isEmpty,
                  "deletion survives restart without snapshot resurrection")
        try check(RuleVariables(store: afterDelete, owner: "book", namespace: ScriptStateStore.namespace("book", "other", "book1")).get("shared").isEmpty,
                  "same book identifier in another source is isolated")
        try store.write("cache", "ttl", value: ScriptStateStore.value("value"), seconds: 2)
        time = Date(timeIntervalSince1970: 1001)
        try check(ScriptStateStore.object(store.read("cache", "ttl")) as? String == "value", "cache is present before expiry")
        time = Date(timeIntervalSince1970: 1002)
        try check(store.read("cache", "ttl") == nil, "cache expires at the exact deadline")
        try store.write("cache", "empty", value: ScriptStateStore.value(""))
        try check(ScriptStateStore.object(store.read("cache", "empty")) as? String == "" && store.read("cache", "missing") == nil, "empty cache value differs from absence")
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        try check((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600, "persistent script file is private")
        do { try store.write("cache", "bad", value: ScriptStateStore.value("bad"), seconds: -1); throw NSError(domain: "negative TTL accepted", code: 1) }
        catch ReaderError.unsupported { }
        do { try source.put("large", String(repeating: "x", count: 1024 * 1024 + 1)); throw NSError(domain: "state limit ignored", code: 1) }
        catch ReaderError.unsupported { }
        try Data("corrupt".utf8).write(to: directory.appendingPathComponent("corrupt.json"))
        do { _ = try ScriptStateStore(fileURL: directory.appendingPathComponent("corrupt.json")); throw NSError(domain: "corrupt state silently discarded", code: 1) }
        catch ReaderError.rule { }
        let obstruction = directory.appendingPathComponent("not-a-directory")
        try Data("obstruction".utf8).write(to: obstruction)
        let brokenStore = try ScriptStateStore(fileURL: obstruction.appendingPathComponent("state.json"))
        let broken = RuleVariables(store: brokenStore, owner: "source", namespace: "source")
        do { try broken.put("x", "lost"); throw NSError(domain: "failed write hidden", code: 1) }
        catch ReaderError.rule { }
        try check(broken.get("x").isEmpty, "failed write does not change the in-memory state")
        print("PASS persistent object scopes, restart, deletion, exact TTL, empty values, privacy and corrupt/write failure paths")
    }
}
