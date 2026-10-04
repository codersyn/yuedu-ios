import Foundation
import JavaScriptCore

enum URLChecks {
    static func run(_ check: (Bool, String) throws -> Void) throws {
        for row in try rows("URLCases.json") {
            let expected = row["expected"] as! [String: Any]
            if row["gap"] as? Bool == true {
                var rejected = false
                do { _ = try ReaderSourceURL.convert(row["url"] as! String, base: row["base"] as? String) }
                catch ReaderError.unsupported { rejected = true }
                try check(rejected, "Original platform URL protocol must retain an engine gap")
            } else if expected["accepted"] as! Bool {
                let value = try ReaderSourceURL.convert(row["url"] as! String, base: row["base"] as? String)
                let map: Any = value.parameters.map { Dictionary(uniqueKeysWithValues: $0.map { ($0[0], $0[1]) }) } ?? (NSNull() as Any)
                let actual: [String: Any] = ["host": value.host, "origin": value.origin, "pathname": value.pathname, "searchParams": map]
                try check(NSDictionary(dictionary: actual).isEqual(to: expected["value"] as! [String: Any]), "Original URL fields: " + (row["id"] as! String))
            } else {
                var rejected = false
                do { _ = try ReaderSourceURL.convert(row["url"] as! String, base: row["base"] as? String) }
                catch ReaderSourceURL.ParseError.invalid { rejected = true }
                try check(rejected, "Original malformed URL/query rejection: " + (row["id"] as! String))
            }
        }
        do { _ = try ReaderSourceURL.convert(String(repeating: "a", count: ReaderSourceURL.maximumBytes + 1), base: nil); throw NSError(domain: "URL input budget accepted", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS original hierarchical URL fields, relative paths, query keys/UTF-8 and malformed input; platform protocols keep engine gaps")
    }
    static func bridge(_ evaluate: (String) throws -> Any?, check: (Bool, String) throws -> Void) throws {
        for row in try rows("URLRhinoCases.json") {
            let expected = row["expected"] as! [String: Any]
            if row["gap"] as? Bool == true {
                var rejected = false
                do { _ = try evaluate(row["code"] as! String) }
                catch {
                    #if URL_HOST_CHECK
                    if case ReaderError.unsupported = error { rejected = true }
                    #else
                    rejected = ReaderFailure.classify(error) == .engine
                    #endif
                }
                try check(rejected, "Original URL object gap must retain engine evidence")
                continue
            }
            if expected["accepted"] as! Bool {
                let value = try evaluate(row["code"] as! String) ?? NSNull()
                try check(NSDictionary(dictionary: ["value": value]).isEqual(to: ["value": expected["value"]!]), "Original Rhino URL result: " + (row["id"] as! String))
            } else {
                var rejected = false
                do { _ = try evaluate(row["code"] as! String) } catch { rejected = true }
                try check(rejected, "Original URL argument rejection: " + (row["id"] as! String))
            }
        }
        print("PASS actual JSC original toURL overloads, Java String fields and measured query Map methods")
    }
    private static func rows(_ name: String) throws -> [[String: Any]] {
        let context = JSContext()!
        context.setObject(String(decoding: try Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/" + name)), as: UTF8.self), forKeyedSubscript: "fixture" as NSString)
        return context.evaluateScript("JSON.parse(fixture)")!.toObject() as! [[String: Any]]
    }
}
