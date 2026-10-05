import Foundation

enum FontBridgeChecks {
    static func run(_ evaluate: (String, [String: Any]) throws -> Any?, check: (Bool, String) throws -> Void) throws {
        func evaluated(_ code: String, _ bindings: [String: Any], _ id: String) throws -> Any? {
            do { return try evaluate(code, bindings) }
            catch { throw NSError(domain: "FontBridgeChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: "Original font case " + id + " failed: " + error.localizedDescription, NSUnderlyingErrorKey: error]) }
        }
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/FontCases.json"))) as! [[String: Any]]
        let fonts = Dictionary(uniqueKeysWithValues: rows.map { ($0["id"] as! String, $0["font"] as! String) })
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/FontReplaceCases.json"))) as! [[String: Any]]
        for row in cases {
            let points = row["codepoints"] as! [UInt32], text = String(String.UnicodeScalarView(points.map { UnicodeScalar($0)! }))
            let bindings: [String: Any] = ["text": text, "errorData": (row["errorFont"] as? String).flatMap { fonts[$0] } ?? (NSNull() as Any), "correctData": (row["correctFont"] as? String).flatMap { fonts[$0] } ?? (NSNull() as Any), "filter": row["filter"]!]
            let result = try evaluated("java.replaceFont(text,java.queryTTF(errorData),java.queryTTF(correctData),filter)", bindings, row["id"] as! String) as? String
            try check(result?.unicodeScalars.map(\.value) == (row["expected"] as! [UInt32]), "Actual font JS bridge retains original codepoints: " + (row["id"] as! String))
        }
        let basic = fonts["cmap-0-loca-0"]!
        let rhino = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/FontRhinoCases.json"))) as! [[String: Any]]
        for row in rhino where row["gap"] as? Bool != true {
            let expected = row["expected"] as! [String: Any]
            let code = "var font=java.queryTTF(data);" + (row["code"] as! String)
            if expected["accepted"] as! Bool {
                let value = try evaluated(code, ["data": basic], row["id"] as! String) ?? NSNull()
                try check(NSDictionary(dictionary: ["value": value]).isEqual(to: ["value": expected["value"]!]), "Pinned original Rhino font map/int conversion: " + (row["id"] as! String))
            } else {
                var rejected = false
                do { _ = try evaluate(code, ["data": basic]) } catch { rejected = true }
                try check(rejected, "Pinned original rejects font parameter: " + (row["id"] as! String))
            }
        }
        let result = try evaluate(#"var a=java.queryTTF(data),b=java.queryBase64TTF(data),c=java.queryTTF(data,false);[a===b,a!==c,a.getGlyfIdByUnicode(65),a.getGlyfByUnicode(65),a.getUnicodeByGlyf(a.getGlyfById(2)),java.queryTTF(null),java.queryTTF({}),java.queryTTF([]),java.queryTTF(''),a.isBlankUnicode(32)]"#, ["data": basic]) as? [Any]
        try check(result?.count == 10 && result?[0] as? Bool == true && result?[1] as? Bool == true && result?[2] as? Int == 1 && result?[3] as? String == "0,0|10,-20|-300,400" && result?[4] as? Int == 66 && result?[5] is NSNull && result?[6] is NSNull && result?[7] is NSNull && result?[8] is NSNull && result?[9] as? Bool == true, "Font cached identity, fresh object, real queries, blank and non-font inputs")
        let bom = try evaluate("java.replaceFont(text,null,null)", ["text":"\u{feff}ABC"]) as? String
        try check(bom?.unicodeScalars.first?.value == 0xfeff, "Raw replacement text does not lose a leading BOM to Foundation JSON")
        print("PASS actual font bridge original replacements/Rhino conversions, source-session identity and fresh/null/raw-text inputs")
    }
}
