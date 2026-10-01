import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

enum ScriptLibrary {
    struct Resource { let name: String; let url: URL }
    enum Plan { case inline(String), resources([Resource]) }
    static func plan(_ input: String) throws -> Plan {
        guard input.utf8.count <= 256 * 1024 else { throw ScriptRuntime.ScriptError.tooLarge }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("{"), text.hasSuffix("}") else { return .inline(input) }
        guard let map = try SourceRuleJSON.decode(text, maximumBytes: 256 * 1024) as? [String: Any],
              map.values.allSatisfy({ $0 is String }) else { throw ReaderError.configuration("jsLib 需要名称到 URL 字符串对象") }
        guard map.count <= 8 else { throw ReaderError.unsupported("jsLib 超过 8 项执行限制") }
        // Foundation dictionaries do not retain declaration order. Read the already-validated pairs.
        let chars = Array(text); var index = 1; var names = Set<String>(); var resources: [Resource] = []
        func spaces() { while index < chars.count, chars[index].isWhitespace { index += 1 } }
        func quoted() throws -> String {
            spaces(); let start = index
            guard index < chars.count, chars[index] == "'" || chars[index] == "\"" else { throw ReaderError.configuration("jsLib 需要字符串键值") }
            let quote = chars[index]; index += 1
            while index < chars.count {
                if chars[index] == "\\" { index += 2; continue }
                if chars[index] == quote {
                    index += 1
                    guard let value = try SourceRuleJSON.decode(String(chars[start..<index]), fragmentsAllowed: true) as? String else { throw ReaderError.configuration("jsLib 字符串无效") }
                    return value
                }
                index += 1
            }
            throw ReaderError.configuration("jsLib 字符串未闭合")
        }
        spaces()
        while index < chars.count, chars[index] != "}" {
            let name = try quoted(); spaces()
            guard name.utf8.count <= 256 else { throw ReaderError.unsupported("jsLib 库名超过 256 字节") }
            guard names.insert(name).inserted, index < chars.count, chars[index] == ":" else { throw ReaderError.configuration("jsLib 库名重复或对象无效") }
            index += 1; let value = try quoted()
            if value.hasPrefix("http://") || value.hasPrefix("https://") {
                resources.append(Resource(name: name, url: try SourceLink.resolve(value)))
            }
            spaces()
            if index < chars.count, chars[index] == "," { index += 1; spaces() }
            else { break }
        }
        return .resources(resources)
    }
}

/// Code cache is isolated to a reader/source session; no disk or credentials.
final class ScriptLibraryLoader {
    typealias Fetch = (URLRequest, TimeInterval) throws -> ReaderPage
    private let fetch: Fetch
    private let clock: () -> TimeInterval
    private let lock = NSLock()
    private var cache: [URL: String] = [:]
    private var count = 0
    init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }, fetch: @escaping Fetch) {
        self.clock = clock; self.fetch = fetch
    }
    func resolve(_ input: String) throws -> [String] {
        switch try ScriptLibrary.plan(input) {
        case .inline(let code): return code.isEmpty ? [] : [code]
        case .resources(let resources):
            if resources.isEmpty { return [] }
            guard !Thread.isMainThread else { throw ReaderError.unsupported("脚本库下载不能阻塞主线程") }
            lock.lock(); defer { lock.unlock() }
            let started = clock(); var output: [String] = []
            for resource in resources {
                do {
                    if let code = cache[resource.url] { output.append(code); continue }
                    let remaining = 30 - (clock() - started)
                    guard count < 8, remaining > 0 else { throw ReaderError.unsupported("脚本库下载超过 8 次或 30 秒") }
                    count += 1
                    var request = URLRequest(url: resource.url); request.timeoutInterval = min(10, remaining)
                    let page = try fetch(request, request.timeoutInterval)
                    guard (200..<300).contains(page.status) else { throw SourceDownloadError.status(page.status) }
                    guard page.html.utf8.count + cache.values.reduce(0, { $0 + $1.utf8.count }) <= 256 * 1024 else { throw ScriptRuntime.ScriptError.tooLarge }
                    cache[resource.url] = page.html
                    output.append(page.html)
                } catch { throw ReaderError.rule("jsLib." + resource.name, error) }
            }
            return output
        }
    }
}
