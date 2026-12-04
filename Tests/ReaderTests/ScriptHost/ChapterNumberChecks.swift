import Foundation
import CryptoKit
import JavaScriptCore
import LegadoImport
@testable import LegadoReader

enum ChapterNumberChecks {
    static func run(_ check: (Bool, String) throws -> Void) throws {
        let rows = try rows("ChapterNumberCases.json")
        for row in rows {
            let input = row["input"] as? String, kind = row["kind"] as! String
            let actual: Any
            switch kind {
            case "chapter": actual = try ReaderChapterNumber.convert(input) ?? (NSNull() as Any)
            case "number": actual = Int(ReaderChapterNumber.number(input))
            case "half": actual = ReaderChapterNumber.fullToHalf(input!)
            default: throw NSError(domain: "Unknown chapter fixture", code: 1)
            }
            try check(NSDictionary(dictionary: ["value": actual]).isEqual(to: ["value": row["expected"]!]), "Original chapter numbers: " + (row["id"] as! String))
        }
        let lock = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("ChapterNumberReference.lock.json"))) as! [String: Any]
        let digits = (0..<65536).map { String(ReaderChapterNumber.decimalDigit(UInt16($0))) + "\n" }.joined()
        let hash = SHA256.hash(data: Data(digits.utf8)).map { String(format: "%02x", $0) }.joined()
        try check(hash == lock["decimalDigitDigest"] as? String, "All 65536 original Java char decimal digits")
        do { _ = try ReaderChapterNumber.convert(String(repeating: "第", count: ReaderChapterNumber.maximumBytes)); throw NSError(domain: "Chapter budget accepted", code: 1) }
        catch ReaderError.unsupported { }
        let linear = String(repeating: "第", count: 100000)
        try check(try ReaderChapterNumber.convert(linear) == linear, "Repeated chapter prefixes with no end stay unchanged")
        print("PASS original Kotlin chapter numbers/fullwidth/overflow, exhaustive Java digits and bounded linear matching")
    }
    static func bridge(_ evaluate: (String) throws -> Any?, check: (Bool, String) throws -> Void) throws {
        let rows = try rows("ChapterNumberRhinoCases.json")
        for row in rows {
            let expected = row["expected"] as! [String: Any]
            if row["gap"] as? Bool == true {
                var rejected = false
                do { _ = try evaluate(row["code"] as! String) }
                catch {
                    #if CHAPTER_NUMBER_HOST_CHECK
                    if case ReaderError.unsupported = error { rejected = true }
                    #else
                    rejected = ReaderFailure.classify(error) == .engine
                    #endif
                }
                try check(rejected, "Original unpaired chapter text must retain an engine gap")
                continue
            }
            if expected["accepted"] as! Bool {
                let value = try evaluate(row["code"] as! String) ?? NSNull()
                try check(NSDictionary(dictionary: ["value": value]).isEqual(to: ["value": expected["value"]!]), "Original Rhino chapter strings: " + (row["id"] as! String))
            } else {
                var rejected = false
                do { _ = try evaluate(row["code"] as! String) } catch { rejected = true }
                try check(rejected, "Original chapter argument rejection: " + (row["id"] as! String))
            }
        }
        print("PASS actual JSC original chapter argument conversion, Java String results and method calls")
    }
    private static func rows(_ name: String) throws -> [[String: Any]] {
        let context = JSContext()!
        context.setObject(String(decoding: try Data(contentsOf: readerFixtureURL(name)), as: UTF8.self), forKeyedSubscript: "fixture" as NSString)
        return context.evaluateScript("JSON.parse(fixture)")!.toObject() as! [[String: Any]]
    }
}
