import Foundation

/// The original Kotlin String adapter inside Gson's saved Map<String,String> data.
/// Pairs preserve declaration order, numeric spellings and raw UTF-16, including lone surrogates.
public enum SourceStringMap {
    /// Normalize Gson-compatible static JSON without converting its values to String.
    public static func normalizedJSON(_ text: String, maximumBytes: Int = 65536,
                                      transformString: ((String) throws -> String)? = nil) throws -> String {
        guard text.utf8.count <= maximumBytes else { throw ParseError.tooLarge }
        var parser = Parser(units: Array(text.utf16), transformString: transformString)
        if parser.units.first == 0xfeff { parser.position = 1 }
        let value = try parser.element(depth: 0)
        try parser.space()
        guard parser.position == parser.units.count else { throw ParseError.invalid }
        return try string(value)
    }

    public static func pairsJSON(_ text: String, maximumBytes: Int = 65536) throws -> String? {
        guard text.utf8.count <= maximumBytes else { throw ParseError.tooLarge }
        var parser = Parser(units: Array(text.utf16))
        return try parser.read()
    }

    public static func value(_ text: String, key: String, maximumBytes: Int = 65536) throws -> String? {
        guard text.utf8.count <= maximumBytes else { throw ParseError.tooLarge }
        var parser = Parser(units: Array(text.utf16))
        guard try parser.read() != nil, let value = parser.rows.first(where: { $0.key == Array(key.utf16) })?.value else { return nil }
        return try string(value)
    }

    /// Select UI fields without decoding unrelated UTF-16 or collapsing canonically equivalent keys.
    public static func values(_ text: String, keys: [String], maximumBytes: Int = 65536) throws -> [String?]? {
        guard text.utf8.count <= maximumBytes, keys.count <= 16384 else { throw ParseError.tooLarge }
        var requestedUnits = 0
        for key in keys {
            let count = key.utf16.count
            guard count <= 262144 - requestedUnits else { throw ParseError.tooLarge }
            requestedUnits += count
        }
        var parser = Parser(units: Array(text.utf16))
        guard try parser.read() != nil else { return nil }
        return try keys.map { key in
            let identity = Data(key.utf16.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] })
            guard let index = parser.positions[identity], let value = parser.rows[index].value else { return nil }
            return try string(value)
        }
    }

    private static func string(_ value: [UInt16]) throws -> String {
        var index = 0
        while index < value.count {
            let unit = value[index]
            if (0xd800...0xdbff).contains(unit) {
                guard index + 1 < value.count, (0xdc00...0xdfff).contains(value[index + 1]) else { throw ParseError.unsupportedUTF16 }
                index += 1
            } else if (0xdc00...0xdfff).contains(unit) { throw ParseError.unsupportedUTF16 }
            index += 1
        }
        return String(decoding: value, as: UTF16.self)
    }

    public enum ParseError: Error { case invalid, tooLarge, unsupportedUTF16 }

    private struct Parser {
        let units: [UInt16]
        var transformString: ((String) throws -> String)? = nil
        var position = 0
        var rows: [(key: [UInt16], value: [UInt16]?)] = []
        var positions: [Data: Int] = [:]
        var nodes = 0
        static let number = try! NSRegularExpression(pattern: #"^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$"#)

        mutating func whitespace() {
            while position < units.count, [9, 10, 13, 32].contains(units[position]) { position += 1 }
        }
        mutating func space() throws {
            while true {
                whitespace()
                guard position < units.count else { return }
                if units[position] == 35 {
                    position += 1
                    while position < units.count, ![10, 13].contains(units[position]) { position += 1 }
                } else if units[position] == 47, position + 1 < units.count, units[position + 1] == 47 {
                    position += 2
                    while position < units.count, ![10, 13].contains(units[position]) { position += 1 }
                } else if units[position] == 47, position + 1 < units.count, units[position + 1] == 42 {
                    position += 2
                    while position + 1 < units.count, !(units[position] == 42 && units[position + 1] == 47) { position += 1 }
                    guard position + 1 < units.count else { throw ParseError.invalid }
                    position += 2
                } else { return }
            }
        }
        mutating func take(_ unit: UInt16) throws {
            try space()
            guard position < units.count, units[position] == unit else { throw ParseError.invalid }
            position += 1
        }
        mutating func token() throws -> (text: [UInt16], quoted: Bool) {
            try space()
            guard position < units.count else { throw ParseError.invalid }
            let quote = units[position]
            if quote == 34 || quote == 39 {
                position += 1
                var result: [UInt16] = []
                while position < units.count {
                    let unit = units[position]; position += 1
                    if unit == quote { return (result, true) }
                    if unit != 92 { result.append(unit); continue }
                    guard position < units.count else { throw ParseError.invalid }
                    let escaped = units[position]; position += 1
                    switch escaped {
                    case 34, 39, 47, 92, 10: result.append(escaped)
                    case 98: result.append(8)
                    case 102: result.append(12)
                    case 110: result.append(10)
                    case 114: result.append(13)
                    case 116: result.append(9)
                    case 117:
                        guard position + 4 <= units.count else { throw ParseError.invalid }
                        var value: UInt16 = 0
                        for digit in units[position..<(position + 4)] {
                            let n: UInt16
                            switch digit {
                            case 48...57: n = digit - 48
                            case 65...70: n = digit - 55
                            case 97...102: n = digit - 87
                            default: throw ParseError.invalid
                            }
                            value = value * 16 + n
                        }
                        position += 4; result.append(value)
                    default: throw ParseError.invalid
                    }
                }
                throw ParseError.invalid
            }
            let start = position
            let delimiters: [UInt16] = [9, 10, 12, 13, 32, 35, 44, 47, 58, 59, 61, 91, 92, 93, 123, 125]
            while position < units.count, !delimiters.contains(units[position]) { position += 1 }
            guard position > start else { throw ParseError.invalid }
            return (Array(units[start..<position]), false)
        }
        func lower(_ text: [UInt16]) -> [UInt16] { text.map { (65...90).contains($0) ? $0 + 32 : $0 } }
        mutating func scalar() throws -> [UInt16]? {
            try space()
            if position < units.count, units[position] == 123 || units[position] == 91 { return try element(depth: 0) }
            let value = try token()
            if value.quoted { return value.text }
            let keyword = lower(value.text)
            if keyword == Array("null".utf16) { return nil }
            if keyword == Array("true".utf16) || keyword == Array("false".utf16) { return keyword }
            return value.text
        }
        mutating func element(depth: Int) throws -> [UInt16] {
            nodes += 1
            guard depth <= 512, nodes <= 32768 else { throw ParseError.tooLarge }
            try space()
            guard position < units.count else { throw ParseError.invalid }
            if units[position] == 123 {
                position += 1; try space()
                var fields: [(key: [UInt16], value: [UInt16])] = []
                var names: [Data: Int] = [:]
                if position < units.count, units[position] != 125 {
                    while true {
                        let key = try token().text
                        try space()
                        guard position < units.count, units[position] == 58 || units[position] == 61 else { throw ParseError.invalid }
                        let delimiter = units[position]; position += 1
                        if delimiter == 61, position < units.count, units[position] == 62 { position += 1 }
                        let value = try element(depth: depth + 1)
                        let identity = Data(key.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] })
                        if let old = names[identity] { fields[old].value = value }
                        else { names[identity] = fields.count; fields.append((key, value)) }
                        try space()
                        if position < units.count, units[position] == 125 { break }
                        try separator()
                    }
                }
                try take(125)
                var result: [UInt16] = [123]
                for (index, field) in fields.enumerated() {
                    if index > 0 { result.append(44) }
                    result += jsonQuoted(field.key); result.append(58); result += field.value
                }
                result.append(125); return result
            }
            if units[position] == 91 {
                position += 1; try space()
                var result: [UInt16] = [91], count = 0
                if position < units.count, units[position] == 93 { position += 1; return [91, 93] }
                while true {
                    try space()
                    guard position < units.count else { throw ParseError.invalid }
                    if count > 0 { result.append(44) }; count += 1
                    if [44, 59, 93].contains(units[position]) {
                        nodes += 1
                        guard nodes <= 32768 else { throw ParseError.tooLarge }
                        result += Array("null".utf16)
                    }
                    else { result += try element(depth: depth + 1) }
                    try space()
                    if position < units.count, units[position] == 93 { break }
                    try separator()
                }
                try take(93); result.append(93); return result
            }
            let value = try token()
            if value.quoted { return try transformedString(value.text) }
            let keyword = lower(value.text)
            if [Array("null".utf16), Array("true".utf16), Array("false".utf16)].contains(keyword) { return keyword }
            if value.text.allSatisfy({ $0 < 128 }) {
                let literal = String(decoding: value.text, as: UTF16.self)
                let range = NSRange(location: 0, length: literal.utf16.count)
                if Self.number.firstMatch(in: literal, range: range)?.range == range { return value.text }
            }
            return try transformedString(value.text)
        }
        func transformedString(_ text: [UInt16]) throws -> [UInt16] {
            guard let transformString else { return jsonQuoted(text) }
            return jsonQuoted(Array(try transformString(SourceStringMap.string(text)).utf16))
        }
        func jsonQuoted(_ text: [UInt16]) -> [UInt16] {
            var result: [UInt16] = [34]
            for unit in text {
                switch unit {
                case 34, 92: result += [92, unit]
                case 8: result += [92, 98]
                case 9: result += [92, 116]
                case 10: result += [92, 110]
                case 12: result += [92, 102]
                case 13: result += [92, 114]
                case 0...31, 0x2028, 0x2029: result += Array(String(format: "\\u%04x", unit).utf16)
                default: result.append(unit)
                }
            }
            result.append(34); return result
        }
        mutating func append(_ key: [UInt16]?, _ value: [UInt16]?) throws {
            guard let key else { throw ParseError.invalid }
            let identity = Data(key.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] })
            if let old = positions[identity] {
                guard rows[old].value == nil else { throw ParseError.invalid }
                rows[old].value = value
            } else {
                guard rows.count < 16384 else { throw ParseError.tooLarge }
                positions[identity] = rows.count; rows.append((key, value))
            }
        }
        mutating func separator() throws {
            try space()
            guard position < units.count, units[position] == 44 || units[position] == 59 else { throw ParseError.invalid }
            position += 1
        }
        mutating func read() throws -> String? {
            if units.first == 0xfeff { position = 1 }
            try space()
            let prefix = Array(")]}'\n".utf16)
            if position + prefix.count <= units.count, Array(units[position..<(position + prefix.count)]) == prefix { position += prefix.count; try space() }
            guard position < units.count else { return nil }
            let root = units[position]
            if root != 123 && root != 91 {
                guard try scalar() == nil else { throw ParseError.invalid }
                // Gson skips full-consumption checking when the returned root is null.
                return nil
            }
            position += 1; try space()
            let close: UInt16 = root == 123 ? 125 : 93
            if position < units.count, units[position] != close {
                while true {
                    if root == 123 {
                        let key = try token().text
                        try space()
                        guard position < units.count, units[position] == 58 || units[position] == 61 else { throw ParseError.invalid }
                        let separator = units[position]; position += 1
                        if separator == 61, position < units.count, units[position] == 62 { position += 1 }
                        let value = try scalar()
                        try append(key, value)
                    } else {
                        try take(91)
                        let key = try scalar(); try separator()
                        let value = try scalar(); try take(93)
                        try append(key, value)
                    }
                    try space()
                    if position < units.count, units[position] == close { break }
                    try separator()
                }
            }
            try take(close)
            // The pinned Gson restores strict mode before its non-null trailing-input check.
            whitespace()
            guard position == units.count else { throw ParseError.invalid }
            var encoded: [String] = []
            for row in rows {
                let value = row.value.map { quoted($0) } ?? "null"
                encoded.append("[" + quoted(row.key) + "," + value + "]")
            }
            let output = "[" + encoded.joined(separator: ",") + "]"
            guard output.utf8.count <= 524288 else { throw ParseError.tooLarge }
            return output
        }
        func quoted(_ text: [UInt16]) -> String {
            var result = "\""
            for unit in text {
                if unit == 34 { result += "\\\"" }
                else if unit == 92 { result += "\\\\" }
                else if (32...126).contains(unit) { result.append(Character(UnicodeScalar(unit)!)) }
                else { result += String(format: "\\u%04x", unit) }
            }
            return result + "\""
        }
    }
}
