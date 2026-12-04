import Foundation
import CryptoKit
import JavaScriptCore
import LegadoImport
@testable import LegadoReader

enum ChineseChecks {
    static func run(_ check: (Bool, String) throws -> Void) throws {
        for row in try rows("ChineseCases.json") {
            try check(try ReaderChinese.convert(row["method"] as! String, row["input"] as! String) == row["expected"] as? String, "Original Chinese conversion: " + (row["id"] as! String))
        }
        let lock = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("ChineseReference.lock.json"))) as! [String: Any]
        let expected = lock["dictionaryDigests"] as! [String: [String: Any]]
        for method in ["s2t", "t2s"] {
            let data = try String(contentsOfFile: "Vendor/ChineseTransfer/" + method + ".txt", encoding: .utf8)
            var digest = SHA256(), count = 0
            for line in data.split(separator: "\n", omittingEmptySubsequences: false) where !line.isEmpty && !line.hasPrefix("#") {
                guard let equal = line.firstIndex(of: "=") else { continue }
                let output = try ReaderChinese.convert(method, String(line[..<equal]))
                digest.update(data: Data((String(count) + "\t" + output + "\n").utf8)); count += 1
            }
            let hash = digest.finalize().map { String(format: "%02x", $0) }.joined()
            try check(hash == expected[method]!["sha256"] as? String && count == expected[method]!["count"] as? Int, "Original exhaustive dictionary outputs: " + method)
        }
        do { _ = try ReaderChinese.convert("s2t", String(repeating: "a", count: ReaderChinese.maximumBytes + 1)); throw NSError(domain: "Chinese input budget accepted", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try ReaderChinese.convert("t2s", "龍", timeout: 0); throw NSError(domain: "Chinese deadline accepted", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS original Kotlin Chinese conversions/exclusions, all 62804 dictionary keys, UTF-16 longest matching and limits")
    }
    static func bridge(_ evaluate: (String) throws -> Any?, check: (Bool, String) throws -> Void) throws {
        for row in try rows("ChineseRhinoCases.json") {
            let expected = row["expected"] as! [String: Any]
            if expected["accepted"] as! Bool {
                let value = try evaluate(row["code"] as! String) ?? NSNull()
                try check(NSDictionary(dictionary: ["value": value]).isEqual(to: ["value": expected["value"]!]), "Original Rhino Chinese result: " + (row["id"] as! String))
            } else {
                var rejected = false
                do { _ = try evaluate(row["code"] as! String) } catch { rejected = true }
                try check(rejected, "Original Chinese argument rejection: " + (row["id"] as! String))
            }
        }
        print("PASS actual JSC original Chinese argument conversion, Java String results and method calls")
    }
    private static func rows(_ name: String) throws -> [[String: Any]] {
        let context = JSContext()!
        context.setObject(String(decoding: try Data(contentsOf: readerFixtureURL(name)), as: UTF8.self), forKeyedSubscript: "fixture" as NSString)
        return context.evaluateScript("JSON.parse(fixture)")!.toObject() as! [[String: Any]]
    }
}
