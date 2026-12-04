import Foundation

struct DefaultIndices {
    enum Entry { case item(Int), range(Int?, Int?, Int) }
    let entries: [Entry]
    let excluding: Bool
    static func parse(_ text: String) throws -> (String, DefaultIndices)? {
        if text.hasSuffix("]"), let opening = text.lastIndex(of: "[") {
            var body = String(text[text.index(after: opening)..<text.index(before: text.endIndex)]).trimmingCharacters(in: .whitespaces)
            let excluding = body.hasPrefix("!")
            if excluding { body.removeFirst() }
            guard !body.isEmpty, body.allSatisfy({ $0.isNumber || $0.isWhitespace || "-,:".contains($0) }) else { return nil }
            let values = body.components(separatedBy: ",")
            guard values.count <= 256 else { throw ReaderError.unsupported("选择器索引超过 256 项") }
            let entries = try values.map { value -> Entry in
                let parts = value.components(separatedBy: ":").map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.allSatisfy({ $0.isEmpty || Int($0) != nil }) else { throw ReaderError.unsupported("选择器索引无效") }
                if parts.count == 1, let i = Int(parts[0]) { return .item(i) }
                guard (2...3).contains(parts.count) else { throw ReaderError.unsupported("选择器区间无效") }
                return .range(Int(parts[0]), Int(parts[1]), parts.count == 3 ? Int(parts[2]) ?? 1 : 1)
            }
            var prefix = String(text[..<opening])
            if prefix.hasSuffix(".") && prefix.count > 1 { prefix.removeLast() }
            return (prefix, DefaultIndices(entries: entries, excluding: excluding))
        }
        let regex = try NSRegularExpression(pattern: #"([.!])(-?\d+(?::-?\d+)*)$"#)
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        let ns = text as NSString
        let parts = ns.substring(with: match.range(at: 2)).components(separatedBy: ":")
        guard parts.count <= 256, parts.allSatisfy({ Int($0) != nil }) else { throw ReaderError.unsupported("选择器索引无效或超限") }
        return (ns.substring(to: match.range.location), DefaultIndices(entries: parts.map { .item(Int($0)!) }, excluding: ns.substring(with: match.range(at: 1)) == "!"))
    }
    func resolve(_ count: Int) throws -> [Int] {
        guard count <= 10000 else { throw ReaderError.unsupported("选择器结果超过 10000 项") }
        guard count > 0 else { return [] }
        var seen = Set<Int>(), result: [Int] = []
        func normalized(_ value: Int) -> Int { value < 0 ? count + value : value }
        func append(_ value: Int) { if (0..<count).contains(value), seen.insert(value).inserted { result.append(value) } }
        for entry in entries {
            switch entry {
            case .item(let i): append(normalized(i))
            case .range(let a, let b, let step):
                let from = normalized(a ?? 0), to = normalized(b ?? -1)
                if from < 0 && to < 0 || from >= count && to >= count { continue }
                let start = min(count - 1, max(0, from)), end = min(count - 1, max(0, to))
                if start == end || step >= count { append(start); continue }
                let increment = step > 0 ? step : step > -count ? count + step : 1
                if start <= end { for i in stride(from: start, through: end, by: increment) { append(i) } }
                else { for i in stride(from: start, through: end, by: -increment) { append(i) } }
            }
        }
        return excluding ? (0..<count).filter { !seen.contains($0) } : result
    }
}
