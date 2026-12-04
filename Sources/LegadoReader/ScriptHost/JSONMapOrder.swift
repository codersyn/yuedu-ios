import Foundation

/// Keeps JSON insertion order used by JsonSmartJsonProvider's DEFAULT_ORDERED mapper.
/// Entries retain their dictionaries, so object identities cannot be reused during a query.
final class JSONMapOrder {
    private var entries: [ObjectIdentifier: (NSDictionary, [String])] = [:]
    init(text: String, value: Any) throws {
        guard text.utf8.count <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("JSON 顺序输入超过 8 MiB") }
        var scanner = Scanner(bytes: Array(text.utf8), owner: self)
        try scanner.read(value, depth: 0)
    }
    func merge(_ other: JSONMapOrder) { entries.merge(other.entries) { _, new in new } }
    func keys(_ value: Any) throws -> [String] {
        if let object = value as? NSDictionary, let entry = entries[ObjectIdentifier(object)] { return entry.1 }
        // Programmatic objects have no source insertion order. Their deterministic fallback is explicit.
        return (value as? [String: Any])?.keys.sorted() ?? []
    }
    func register(_ object: NSDictionary, keys: [String]) {
        var seen: Set<String> = []
        entries[ObjectIdentifier(object)] = (object, keys.filter { seen.insert($0).inserted })
    }
    private struct Scanner {
        let bytes: [UInt8]
        let owner: JSONMapOrder
        var index = 0
        var nodes = 0
        mutating func spaces() { while index < bytes.count, [9, 10, 13, 32].contains(bytes[index]) { index += 1 } }
        mutating func quoted() throws -> String {
            let start = index; index += 1
            while index < bytes.count {
                if bytes[index] == 92 { index += 2; continue }
                if bytes[index] == 34 {
                    index += 1
                    guard let text = try JSONSerialization.jsonObject(with: Data(bytes[start..<index]), options: .fragmentsAllowed) as? String else {
                        throw ReaderError.empty("JSON 属性名称无法解码")
                    }
                    return text
                }
                index += 1
            }
            throw ReaderError.empty("JSON 属性名称未闭合")
        }
        mutating func read(_ value: Any?, depth: Int) throws {
            nodes += 1; spaces()
            guard depth < 512, nodes <= 1_000_000 else { throw ReaderError.unsupported("JSON 顺序结构超过执行限制") }
            guard index < bytes.count else { throw ReaderError.empty("JSON 顺序输入不完整") }
            if bytes[index] == 123 {
                index += 1; spaces(); let object = value as? NSDictionary; var keys: [String] = []
                while index < bytes.count, bytes[index] != 125 {
                    guard bytes[index] == 34 else { throw ReaderError.empty("JSON 对象键无法识别") }
                    let key = try quoted(); keys.append(key); spaces()
                    guard index < bytes.count, bytes[index] == 58 else { throw ReaderError.empty("JSON 对象缺少分隔符") }
                    index += 1; try read(object?[key], depth: depth + 1); spaces()
                    if index < bytes.count, bytes[index] == 44 { index += 1; spaces() } else { break }
                }
                guard index < bytes.count, bytes[index] == 125 else { throw ReaderError.empty("JSON 对象未闭合") }
                index += 1
                if let object { owner.register(object, keys: keys) }
            } else if bytes[index] == 91 {
                index += 1; spaces(); let array = value as? NSArray; var position = 0
                while index < bytes.count, bytes[index] != 93 {
                    try read(array.flatMap { position < $0.count ? $0[position] : nil }, depth: depth + 1)
                    position += 1; spaces()
                    if index < bytes.count, bytes[index] == 44 { index += 1; spaces() } else { break }
                }
                guard index < bytes.count, bytes[index] == 93 else { throw ReaderError.empty("JSON 数组未闭合") }
                index += 1
            } else if bytes[index] == 34 { _ = try quoted() }
            else {
                while index < bytes.count, ![9,10,13,32,44,93,125].contains(bytes[index]) { index += 1 }
            }
        }
    }
}
