import Foundation
import CryptoKit

enum FontChecks {
    static func run(_ check: (Bool, String) throws -> Void) throws {
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/FontCases.json"))) as! [[String: Any]]
        var fonts: [String: ReaderFont] = [:]
        for row in rows {
            let id = row["id"] as! String, expected = row["expected"] as! [String: Any]
            let data = Data(base64Encoded: row["font"] as! String)!
            if expected["error"] != nil {
                do { _ = try ReaderFont(data); throw NSError(domain: "accepted bad font", code: 1) }
                catch let error as NSError { try check(error.domain == "字体数据", "Pinned original font failure remains data uncertainty: " + id) }
                continue
            }
            let font = try ReaderFont(data); fonts[id] = font
            let queries: [[String: Any]] = (row["queries"] as! [Int]).map { point in
                let glyph = font.unicodeToGlyph[point] ?? nil
                return ["point": point, "id": font.unicodeToGlyphId[point, default: 0], "glyf": glyph ?? (NSNull() as Any),
                        "blank": ReaderFont.blank(point), "reverse": glyph.flatMap { font.glyphToUnicode[$0] } ?? 0]
            }
            let mapping = font.unicodeToGlyphId.keys.sorted().map { [$0, font.unicodeToGlyphId[$0]!] }
            let glyphs = try (0..<3).map { try font.glyph(id: $0) ?? (NSNull() as Any) }
            let actual: [String: Any] = ["queries": queries, "mapping": mapping, "glyphs": glyphs]
            try check(NSDictionary(dictionary: actual).isEqual(to: expected), "Pinned original QueryTTF mappings/outlines: " + id)
        }
        let replacements = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/FontReplaceCases.json"))) as! [[String: Any]]
        for row in replacements {
            let points = row["codepoints"] as! [UInt32], text = String(String.UnicodeScalarView(points.map { UnicodeScalar($0)! }))
            let error = (row["errorFont"] as? String).flatMap { fonts[$0] }, correct = (row["correctFont"] as? String).flatMap { fonts[$0] }
            let value = try ReaderFont.replace(text, error: error, correct: correct, filter: row["filter"] as! Bool)
            try check(value.unicodeScalars.map(\.value) == row["expected"] as! [UInt32], "Pinned original replaceFont: " + (row["id"] as! String))
        }
        let lock = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/FontReference.lock.json"))) as! [String: Any]
        let scales = (0..<65536).map(ReaderFont.scale).joined(separator: "\n") + "\n"
        let digest = SHA256.hash(data: Data(scales.utf8)).map { String(format: "%02x", $0) }.joined()
        try check(digest == lock["scaleDigest"] as! String, "All 65536 original Java float spellings match")
        print("PASS 38 original binary fonts, 21 Kotlin replacements and all 65536 compound scale spellings")
        for id in [-1, 3, Int.max] {
            do { _ = try fonts["cmap-0-loca-0"]!.glyph(id: id); throw NSError(domain: "accepted glyph index", code: 1) }
            catch let error as NSError { try check(error.domain == "字体数据", "Out-of-range glyph lookup is a data failure") }
        }
        do { _ = try ReaderFont(Data(repeating: 0, count: ReaderFont.maximumBytes + 1)); throw NSError(domain: "font bytes unbounded", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try ReaderFont.replace(String(repeating: "x", count: ReaderFont.maximumBytes + 1), error: fonts["cmap-0-loca-0"], correct: fonts["cmap-0-loca-0"], filter: true); throw NSError(domain: "font text unbounded", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS font byte/text bounds and ordinary data failures remain distinct")
    }
}
