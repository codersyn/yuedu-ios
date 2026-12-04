import Foundation
import JavaScriptCore
import LegadoImport
@testable import LegadoReader

enum HTMLFormatChecks {
    static func run(_ check: (Bool, String) throws -> Void) throws {
        for row in try rows("HTMLFormatCases.json") {
            try check(try ReaderHTMLFormat.convert(row["input"] as? String) == row["expected"] as? String, "Original HTML formatting: " + (row["id"] as! String))
        }
        for input in [String(repeating: "a", count: ReaderHTMLFormat.maximumBytes + 1), String(repeating: "<br>", count: 16385)] {
            do { _ = try ReaderHTMLFormat.convert(input); throw NSError(domain: "HTML format budget accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        do { _ = try ReaderHTMLFormat.convert("body", timeout: 0); throw NSError(domain: "HTML deadline accepted", code: 1) }
        catch ReaderError.unsupported { }
        let start = ProcessInfo.processInfo.systemUptime
        do { _ = try ReaderHTMLFormat.convert(String(repeating: " ", count: 200000), timeout: 0.02); throw NSError(domain: "HTML pathological regex accepted", code: 1) }
        catch ReaderError.unsupported { }
        try check(ProcessInfo.processInfo.systemUptime - start < 1.5, "Native regex progress interrupts repeated spaces without LF")
        print("PASS original Kotlin HTML paragraphs, whitespace, tags, image attributes/parameters and interruptible limits")
    }
    static func bridge(_ evaluate: (String) throws -> Any?, check: (Bool, String) throws -> Void) throws {
        for row in try rows("HTMLFormatRhinoCases.json") {
            let expected = row["expected"] as! [String: Any]
            if expected["accepted"] as! Bool {
                let value = try evaluate(row["code"] as! String) ?? NSNull()
                try check(NSDictionary(dictionary: ["value": value]).isEqual(to: ["value": expected["value"]!]), "Original Rhino HTML result: " + (row["id"] as! String))
            } else {
                var rejected = false
                do { _ = try evaluate(row["code"] as! String) } catch { rejected = true }
                try check(rejected, "Original HTML argument rejection: " + (row["id"] as! String))
            }
        }
        print("PASS actual JSC original HTML argument conversion and Java String result methods")
    }
    private static func rows(_ name: String) throws -> [[String: Any]] {
        let context = JSContext()!
        context.setObject(String(decoding: try Data(contentsOf: readerFixtureURL(name)), as: UTF8.self), forKeyedSubscript: "fixture" as NSString)
        return context.evaluateScript("JSON.parse(fixture)")!.toObject() as! [[String: Any]]
    }
}
