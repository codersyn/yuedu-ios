import Foundation

/// Fixed historical QueryTTF behavior, including its relative-coordinate fingerprints.
final class ReaderFont {
    static let maximumBytes = 8 * 1024 * 1024
    private(set) var glyphs: [String?] = []
    private(set) var unicodeToGlyphId: [Int: Int] = [:]
    private(set) var unicodeToGlyph: [Int: String?] = [:]
    private(set) var glyphToUnicode: [String: Int] = [:]
    var weight: Int { fingerprintBytes + (unicodeToGlyphId.count + unicodeToGlyph.count + glyphToUnicode.count) * 64 }
    private var operations = 0
    private var fingerprintBytes = 0
    private struct Table { let offset: Int; let length: Int }
    private final class Input {
        let bytes: [UInt8]
        var offset = 0
        init(_ data: Data) { bytes = Array(data) }
        func seek(_ value: Int) throws {
            guard value >= 0, value <= bytes.count else { throw ReaderFont.invalidData() }
            offset = value
        }
        func skip(_ length: Int) throws {
            guard length >= 0, length <= bytes.count - offset else { throw ReaderFont.invalidData() }
            offset += length
        }
        func byte() throws -> Int {
            guard offset < bytes.count else { throw ReaderFont.invalidData() }
            defer { offset += 1 }; return Int(bytes[offset])
        }
        func word(signed: Bool = false) throws -> Int {
            let value = try byte() * 256 + byte()
            return signed ? Int(Int16(bitPattern: UInt16(value))) : value
        }
        func integer() throws -> Int {
            let value = try UInt32(word()) << 16 | UInt32(word())
            return Int(Int32(bitPattern: value))
        }
        func words(_ count: Int, signed: Bool = false) throws -> [Int] {
            guard count >= 0, count <= (bytes.count - offset) / 2 else { throw ReaderFont.invalidData() }
            return try (0..<count).map { _ in try word(signed: signed) }
        }
    }
    static func invalidData() -> NSError {
        NSError(domain: "字体数据", code: 1, userInfo: [NSLocalizedDescriptionKey: "字体数据缺少原解析器需要的表、索引或轮廓字节，原因待确认。"])
    }
    private func spend(_ amount: Int) throws {
        guard amount >= 0, amount <= 4 * 1024 * 1024 - operations else { throw ReaderError.unsupported("字体解析超过 4194304 次操作") }
        operations += amount
    }
    init(_ data: Data) throws {
        guard data.count <= Self.maximumBytes else { throw ReaderError.unsupported("字体数据超过 8 MiB") }
        let input = Input(data)
        _ = try input.integer(); let count = try input.word(); try input.skip(6)
        var tables: [String: Table] = [:]
        try spend(count)
        for _ in 0..<count {
            var tag = ""
            for _ in 0..<4 {
                let byte = try input.byte(); tag.unicodeScalars.append(UnicodeScalar(byte < 128 ? byte : 0xfffd)!)
            }
            _ = try input.integer()
            tables[tag] = Table(offset: try input.integer(), length: try input.integer())
        }
        func table(_ name: String) throws -> Table {
            guard let value = tables[name] else { throw Self.invalidData() }
            try input.seek(value.offset); return value
        }
        _ = try table("name")
        _ = try input.word(); let names = try input.word(); _ = try input.word(); try input.skip(names * 12)
        _ = try table("head"); try input.skip(50)
        let longOffsets = try input.word(signed: true) != 0; try input.skip(2)
        let cmap = try table("cmap"), mappings = FontIntegerMap()
        _ = try input.word(); let cmapCount = try input.word()
        var offsets: [Int] = []
        try spend(cmapCount)
        for _ in 0..<cmapCount { try input.skip(4); offsets.append(try input.integer()) }
        var seen: Set<Int> = []
        for offset in offsets where seen.insert(offset).inserted {
            try input.seek(cmap.offset + offset)
            let format = try input.word(), length = try input.word(); _ = try input.word()
            switch format {
            case 0:
                guard length >= 6 else { throw Self.invalidData() }; try spend(length - 6)
                for point in 0..<(length - 6) {
                    let glyph = try input.byte(); if glyph != 0 { mappings.put(point, glyph) }
                }
            case 4:
                let segments = try input.word() / 2; try input.skip(6)
                let end = try input.words(segments); _ = try input.word()
                let start = try input.words(segments), delta = try input.words(segments, signed: true), ranges = try input.words(segments)
                let arrayCount = (length - 16 - segments * 8) / 2
                let array = try input.words(arrayCount)
                for segment in 0..<segments where start[segment] <= end[segment] {
                    try spend(end[segment] - start[segment] + 1)
                    for point in start[segment]...end[segment] {
                        var glyph = 0
                        if ranges[segment] == 0 { glyph = (point + delta[segment]) & 65535 }
                        else {
                            let position = ranges[segment] / 2 + point - start[segment] + segment - segments
                            if position < arrayCount {
                                guard position >= 0 else { throw Self.invalidData() }
                                glyph = array[position] + delta[segment]
                            }
                        }
                        if glyph != 0 { mappings.put(point, glyph) }
                    }
                }
            case 6:
                let start = try input.word(), count = try input.word(); try spend(count)
                for i in 0..<count { mappings.put(start + i, try input.word()) }
            default: break
            }
        }
        let locations = try table("loca")
        let locationCount = locations.length / (longOffsets ? 4 : 2)
        guard locationCount >= 0, locationCount <= data.count / (longOffsets ? 4 : 2) else { throw Self.invalidData() }
        var positions: [Int] = []; positions.reserveCapacity(locationCount); try spend(locationCount)
        for _ in 0..<locationCount { positions.append(try longOffsets ? input.integer() : input.word() * 2) }
        _ = try table("maxp"); try input.skip(4)
        let glyphCount = try input.word(); _ = try input.word(); let maxContours = try input.word(); try input.skip(22)
        let outlines = try table("glyf")
        glyphs = Array(repeating: nil, count: glyphCount); try spend(glyphCount)
        guard glyphCount == 0 || positions.count > glyphCount else { throw Self.invalidData() }
        for index in 0..<glyphCount where positions[index] != positions[index + 1] {
            try input.seek(outlines.offset + positions[index])
            let contours = try input.word(signed: true)
            if contours > maxContours { continue }
            try input.skip(8)
            if contours == 0 { continue }
            let fingerprint: String
            if contours > 0 {
                let ends = try input.words(contours), instructionCount = try input.word()
                try input.skip(instructionCount)
                let points = ends.last! + 1; try spend(points * 3)
                var flags: [Int] = []; flags.reserveCapacity(points)
                while flags.count < points {
                    let flag = try input.byte(), repeatCount = flag & 8 != 0 ? try input.byte() : 0
                    guard repeatCount < points - flags.count else { throw Self.invalidData() }
                    flags.append(contentsOf: repeatElement(flag, count: repeatCount + 1))
                }
                func coordinates(short: Int, same: Int) throws -> [Int] {
                    try flags.map { flag in
                        if flag & short != 0 { let value = try input.byte(); return flag & same != 0 ? value : -value }
                        return flag & same != 0 ? 0 : try input.word(signed: true)
                    }
                }
                let x = try coordinates(short: 2, same: 16), y = try coordinates(short: 4, same: 32)
                fingerprint = (0..<points).map { "\(x[$0]),\(y[$0])" }.joined(separator: "|")
            } else {
                var components: [String] = []
                while true {
                    try spend(1)
                    let flags = try input.word(), glyph = try input.word(), wordArguments = flags & 1 != 0, signed = flags & 2 != 0
                    func argument() throws -> Int {
                        if wordArguments { return try input.word(signed: signed) }
                        let value = try input.byte(); return signed ? Int(Int8(bitPattern: UInt8(value))) : value
                    }
                    let a = try argument(), b = try argument()
                    var x = "0.0", y = "0.0", xy = "0.0", yx = "0.0"
                    switch flags & 0xc8 {
                    case 8: x = Self.scale(try input.word()); y = x
                    case 64: x = Self.scale(try input.word()); y = Self.scale(try input.word())
                    case 128: x = Self.scale(try input.word()); xy = Self.scale(try input.word()); yx = Self.scale(try input.word()); y = Self.scale(try input.word())
                    default: break
                    }
                    components.append("{flags:\(flags),glyphIndex:\(glyph),arg1:\(a),arg2:\(b),xScale:\(x),scale01:\(xy),scale10:\(yx),yScale:\(y)}")
                    if flags & 32 == 0 { break }
                }
                fingerprint = "[" + components.joined(separator: ",") + "]"
            }
            guard fingerprint.utf8.count <= Self.maximumBytes - fingerprintBytes else { throw ReaderError.unsupported("字体轮廓字符串超过 8 MiB") }
            fingerprintBytes += fingerprint.utf8.count; glyphs[index] = fingerprint
        }
        for (point, glyph) in mappings.entries() {
            unicodeToGlyphId[point] = glyph
            if glyph >= glyphs.count { continue }
            guard glyph >= 0 else { throw Self.invalidData() }
            unicodeToGlyph.updateValue(glyphs[glyph], forKey: point)
            if let outline = glyphs[glyph] { glyphToUnicode[outline] = point }
        }
    }
    func glyph(id: Int) throws -> String? {
        guard glyphs.indices.contains(id) else { throw Self.invalidData() }; return glyphs[id]
    }
    func reverse(_ glyph: String?) -> Int { glyph.flatMap { glyphToUnicode[$0] } ?? 0 }
    static func blank(_ point: Int) -> Bool { [9, 32, 160, 0x2002, 0x2003, 0x2007, 0x200a, 0x200b, 0x200c, 0x200d, 0x202f, 0x205f].contains(point) }
    static func replace(_ text: String, error: ReaderFont?, correct: ReaderFont?, filter: Bool) throws -> String {
        guard let error, let correct else { return text }
        guard text.utf8.count <= maximumBytes else { throw ReaderError.unsupported("字体替换文本超过 8 MiB") }
        var output = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            let point = Int(scalar.value)
            if blank(point) { output.append(scalar); continue }
            let glyph = error.unicodeToGlyphId[point, default: 0] == 0 ? nil : error.unicodeToGlyph[point] ?? nil
            if filter && glyph == nil { continue }
            let replacement = correct.reverse(glyph)
            if replacement != 0 {
                guard let value = UnicodeScalar(replacement) else { throw ReaderError.unsupported("原字体替换产生未配对 UTF-16 代理，尚未兼容") }; output.append(value)
            } else { output.append(scalar) }
        }
        return String(output)
    }
    func map(_ name: String, method: String, key: Any = NSNull(), value: Any = NSNull()) throws -> Any {
        guard ["unicodeToGlyphId", "unicodeToGlyph", "glyphToUnicode"].contains(name) else { throw ReaderError.unsupported("未知字体 Map") }
        let count = name == "unicodeToGlyphId" ? unicodeToGlyphId.count : name == "unicodeToGlyph" ? unicodeToGlyph.count : glyphToUnicode.count
        if method == "size" { return count }
        if method == "isEmpty" { return count == 0 }
        guard let key = key as? [String: Any], let kind = key["kind"] as? String else { throw ReaderError.unsupported("字体 Map 的键类型尚未兼容") }
        let point: Int?
        if kind == "integer" { point = try ScriptCodecs.integer(key["value"] ?? NSNull(), name: "字体 Map Integer") }
        else { point = nil }
        let text = kind == "string" ? key["value"] as? String : nil
        if kind == "other" { throw ReaderError.unsupported("字体 Map 的 Java 对象键／值尚未兼容") }
        if method == "get" || method == "containsKey" {
            let item: Any?
            if name == "glyphToUnicode", let text { item = glyphToUnicode[text] }
            else if name == "unicodeToGlyphId", let point { item = unicodeToGlyphId[point] }
            else if name == "unicodeToGlyph", let point {
                if let glyph = unicodeToGlyph[point] { item = glyph ?? (NSNull() as Any) }
                else { item = nil }
            } else { item = nil }
            return method == "get" ? item ?? NSNull() : item != nil
        }
        if method == "containsValue" {
            if kind == "null" { return name == "unicodeToGlyph" && unicodeToGlyph.values.contains(where: { $0 == nil }) }
            if let point { return name == "unicodeToGlyphId" ? unicodeToGlyphId.values.contains(point) : name == "glyphToUnicode" && glyphToUnicode.values.contains(point) }
            return name == "unicodeToGlyph" && text != nil && unicodeToGlyph.values.contains(where: { $0 == text })
        }
        throw ReaderError.unsupported("字体 Map 的动态类型、修改及遍历顺序尚未完成原版对照")
    }
    static func scale(_ value: Int) -> String {
        let number = Float(value) / 16384, text = String(number)
        if number == 0 { return "0.0" }
        if number >= 0.001 { return text }
        if let e = text.firstIndex(of: "e"), let exponent = Int(text[text.index(after: e)...]) {
            let mantissa = String(text[..<e]); return mantissa + (mantissa.contains(".") ? "" : ".0") + "E" + String(exponent)
        }
        let fractional = String(text.dropFirst(2)), first = fractional.firstIndex(where: { $0 != "0" })!
        let digits = String(fractional[first...]), exponent = fractional.distance(from: fractional.startIndex, to: first) + 1
        return String(digits.prefix(1)) + "." + (digits.count > 1 ? String(digits.dropFirst()) : "0") + "E-" + String(exponent)
    }
}
