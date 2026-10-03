import Foundation

/// Preserve source JSON and number spellings for the pinned String adapter.
/// Accepted documents are always validated by Foundation. A numeric fallback
/// also proves each replaced token matches JSON grammar before revalidation.
struct SourceJSON {
    let bytes: [UInt8]
    init(_ data: Data) throws {
        let prefix = Array(data.prefix(4))
        let encoding: String.Encoding?
        if prefix.starts(with: [0, 0, 254, 255]) || (prefix.count == 4 && Array(prefix.prefix(3)) == [0, 0, 0]) { encoding = .utf32BigEndian }
        else if prefix.starts(with: [255, 254, 0, 0]) || (prefix.count == 4 && Array(prefix.suffix(3)) == [0, 0, 0]) { encoding = .utf32LittleEndian }
        else if prefix.starts(with: [254, 255]) || (prefix.count >= 2 && prefix[0] == 0) { encoding = .utf16BigEndian }
        else if prefix.starts(with: [255, 254]) || (prefix.count >= 2 && prefix[1] == 0) { encoding = .utf16LittleEndian }
        else { encoding = nil }
        if let encoding {
            guard let text = String(data: data, encoding: encoding) else { throw SourceImportError.invalidJSON }
            bytes = Array(text.utf8)
        } else { bytes = Array(data) }
    }
    private func space(_ start: Int) -> Int {
        var i = start
        while i < bytes.count, [9, 10, 13, 32].contains(bytes[i]) { i += 1 }
        return i
    }
    private func stringEnd(_ start: Int) throws -> Int {
        var i = start + 1
        while i < bytes.count {
            if bytes[i] == 34 { return i + 1 }
            i += bytes[i] == 92 ? 2 : 1
        }
        throw SourceImportError.invalidJSON
    }
    private func end(_ start: Int) throws -> Int {
        guard start < bytes.count else { throw SourceImportError.invalidJSON }
        if bytes[start] == 34 { return try stringEnd(start) }
        if bytes[start] == 123 || bytes[start] == 91 {
            var i = start + 1, depth = 1
            while i < bytes.count {
                switch bytes[i] {
                case 34: i = try stringEnd(i); continue
                case 123, 91: depth += 1
                case 125, 93: depth -= 1; if depth == 0 { return i + 1 }
                default: break
                }
                i += 1
            }
            throw SourceImportError.invalidJSON
        }
        var i = start
        while i < bytes.count, ![9, 10, 13, 32, 44, 93, 125].contains(bytes[i]) { i += 1 }
        guard i > start else { throw SourceImportError.invalidJSON }
        return i
    }
    private func text(_ range: Range<Int>) throws -> String {
        if !bytes[range].contains(92) { return String(decoding: bytes[(range.lowerBound + 1)..<(range.upperBound - 1)], as: UTF8.self) }
        guard let value = try JSONSerialization.jsonObject(with: Data(bytes[range]), options: [.fragmentsAllowed]) as? String else { throw SourceImportError.invalidJSON }
        return value
    }
    private func fields(_ range: Range<Int>) throws -> [(String, Range<Int>)] {
        guard bytes[range.lowerBound] == 123 else { return [] }
        var i = space(range.lowerBound + 1), result: [(String, Range<Int>)] = []
        while i < range.upperBound, bytes[i] != 125 {
            guard bytes[i] == 34 else { throw SourceImportError.invalidJSON }
            let keyEnd = try stringEnd(i), name = try text(i..<keyEnd)
            i = space(keyEnd)
            guard i < range.upperBound, bytes[i] == 58 else { throw SourceImportError.invalidJSON }
            i = space(i + 1)
            let valueEnd = try end(i); result.append((name, i..<valueEnd)); i = space(valueEnd)
            if i < range.upperBound, bytes[i] == 44 { i = space(i + 1) } else { break }
        }
        return result
    }
    private func values(_ range: Range<Int>) throws -> [Range<Int>] {
        var i = space(range.lowerBound + 1), result: [Range<Int>] = []
        while i < range.upperBound, bytes[i] != 93 {
            let valueEnd = try end(i); result.append(i..<valueEnd); i = space(valueEnd)
            if i < range.upperBound, bytes[i] == 44 { i = space(i + 1) } else { break }
        }
        return result
    }
    private func compact(_ range: Range<Int>) throws -> Data {
        var output = Data(), i = range.lowerBound
        while i < range.upperBound {
            if bytes[i] == 34 {
                let next = try stringEnd(i); output.append(contentsOf: bytes[i..<next]); i = next
            } else {
                if ![9, 10, 13, 32].contains(bytes[i]) { output.append(bytes[i]) }
                i += 1
            }
        }
        return output
    }
    private func sourceRanges() throws -> [Range<Int>] {
        let start = space(bytes.starts(with: [239, 187, 191]) ? 3 : 0), root = start..<(try end(start))
        let entries: [Range<Int>]
        if bytes[start] == 91 { entries = try values(root) }
        else if let wrapped = try fields(root).last(where: { $0.0 == "bookSources" })?.1 { entries = try values(wrapped) }
        else { entries = [root] }
        return entries
    }
    func sources() throws -> [(data: Data, rate: Data?)] {
        return try sourceRanges().map { entry in
            let rate = try fields(entry).last(where: { $0.0 == "concurrentRate" })?.1
            return (try compact(entry), rate.map { Data(bytes[$0]) })
        }
    }
    func stringNumberView() throws -> Data? {
        let numeric = try NSRegularExpression(pattern: #"-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?"#)
        var replacements: [Range<Int>] = []
        func collect(_ range: Range<Int>, depth: Int) throws {
            guard depth <= 512 else { throw SourceRuleJSON.ParseError.tooLarge }
            switch bytes[range.lowerBound] {
            case 34: return
            case 123: for (_, value) in try fields(range) { try collect(value, depth: depth + 1) }
            case 91: for value in try values(range) { try collect(value, depth: depth + 1) }
            default:
                let token = String(decoding: bytes[range], as: UTF8.self), full = NSRange(location: 0, length: token.utf16.count)
                if numeric.firstMatch(in: token, range: full)?.range == full,
                   (try? JSONSerialization.jsonObject(with: Data(bytes[range]), options: [.fragmentsAllowed])) == nil { replacements.append(range) }
            }
        }
        for source in try sourceRanges() {
            for (key, range) in try fields(source) where key == "concurrentRate" {
                try collect(range, depth: 0)
            }
        }
        guard !replacements.isEmpty else { return nil }
        var result = Data(), position = 0
        for range in replacements {
            result.append(contentsOf: bytes[position..<range.lowerBound]); result.append(34)
            result.append(contentsOf: bytes[range]); result.append(34); position = range.upperBound
        }
        result.append(contentsOf: bytes[position...])
        return result
    }
    static func stringValue(_ data: Data) throws -> String? {
        let json = try SourceJSON(data), start = json.space(0)
        let range = start..<(try json.end(start))
        if json.bytes[start] == 34 { return try json.text(range) }
        if String(decoding: json.bytes[range], as: UTF8.self) == "null" { return nil }
        return try json.render(range, depth: 0)
    }
    private static func quote(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 34: result += "\\\""
            case 92: result += "\\\\"
            case 8: result += "\\b"
            case 9: result += "\\t"
            case 10: result += "\\n"
            case 12: result += "\\f"
            case 13: result += "\\r"
            case 0..<32, 0x2028, 0x2029: result += String(format: "\\u%04x", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
    private func render(_ range: Range<Int>, depth: Int) throws -> String {
        guard depth <= 512 else { throw SourceRuleJSON.ParseError.tooLarge }
        switch bytes[range.lowerBound] {
        case 34: return Self.quote(try text(range))
        case 91: return "[" + (try values(range).map { try render($0, depth: depth + 1) }).joined(separator: ",") + "]"
        case 123:
            var result: [(String, String)] = [], positions: [[UInt16]: Int] = [:]
            for (key, value) in try fields(range) {
                let rendered = try render(value, depth: depth + 1), identity = Array(key.utf16)
                if let index = positions[identity] { result[index].1 = rendered }
                else { positions[identity] = result.count; result.append((key, rendered)) }
            }
            return "{" + result.map { Self.quote($0.0) + ":" + $0.1 }.joined(separator: ",") + "}"
        default: return String(decoding: bytes[range], as: UTF8.self)
        }
    }
}
