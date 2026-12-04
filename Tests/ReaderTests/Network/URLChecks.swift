import Foundation
import JavaScriptCore
import LegadoImport
@testable import LegadoReader

enum URLChecks {
    static func run(_ check: (Bool, String) throws -> Void) throws {
        for row in try rows("URLCases.json") {
            let expected = (row["androidExpected"] ?? row["expected"]) as! [String: Any]
            if row["gap"] as? Bool == true {
                var rejected = false
                do { _ = try ReaderSourceURL.convert(row["url"] as! String, base: row["base"] as? String) }
                catch ReaderError.unsupported { rejected = true }
                try check(rejected, "Original Android input beyond an explicit budget must retain engine evidence")
            } else if expected["accepted"] as! Bool {
                let value = try ReaderSourceURL.convert(row["url"] as! String, base: row["base"] as? String)
                let actual: [String: Any] = ["host": value.host, "origin": value.origin, "pathname": value.pathname]
                var fields = expected["value"] as! [String: Any]; fields.removeValue(forKey: "searchParams")
                try check(NSDictionary(dictionary: actual).isEqual(to: fields), "Original Android URL fields: " + (row["id"] as! String))
                let pairs = row["__expectedParameters"] as? [[String]]
                try check((pairs == nil) == (value.parameters == nil) && exactPairs(pairs ?? []) == exactPairs(value.parameters ?? []), "Original UTF-16 query key/value identity: " + (row["id"] as! String))
            } else {
                var rejected = false
                do { _ = try ReaderSourceURL.convert(row["url"] as! String, base: row["base"] as? String) }
                catch ReaderSourceURL.ParseError.invalid { rejected = true }
                try check(rejected, "Original malformed URL/query rejection: " + (row["id"] as! String))
            }
        }
        do { _ = try ReaderSourceURL.convert(String(repeating: "a", count: ReaderSourceURL.maximumBytes + 1), base: nil); throw NSError(domain: "URL input budget accepted", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try ReaderSourceURL.convert(String(repeating: "a/../", count: 4097), base: "jar:file:/tmp/data.jar!/dir/page"); throw NSError(domain: "URL archive path budget accepted", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS original Android URL paths, ports, IPv6, jar, UTF-16 query identities and malformed input; budgets retain engine evidence")
    }
    static func bridge(_ evaluate: (String) throws -> Any?, check: (Bool, String) throws -> Void) throws {
        for row in try rows("URLRhinoCases.json") {
            let expected = (row["readerExpected"] ?? row["androidExpected"] ?? row["expected"]) as! [String: Any]
            if (row["readerGap"] ?? row["gap"]) as? Bool == true {
                var rejected = false
                do { _ = try evaluate(row["code"] as! String) }
                catch {
                    #if URL_HOST_CHECK
                    if case ReaderError.unsupported = error { rejected = true }
                    #else
                    rejected = ReaderFailure.classify(error) == .engine
                    #endif
                }
                try check(rejected, "Original URL object gap must retain engine evidence: " + (row["id"] as! String))
                continue
            }
            if expected["accepted"] as! Bool {
                let value = try evaluate(row["code"] as! String) ?? NSNull()
                try check(NSDictionary(dictionary: ["value": value]).isEqual(to: ["value": expected["value"]!]), "Original Rhino URL result: " + (row["id"] as! String))
            } else {
                var rejected = false
                do { _ = try evaluate(row["code"] as! String) } catch {
                    #if URL_HOST_CHECK
                    if row["readerExpected"] != nil, case ReaderError.unsupported = error { rejected = false }
                    else { rejected = true }
                    #else
                    rejected = row["readerExpected"] == nil || ReaderFailure.classify(error) != .engine
                    #endif
                }
                try check(rejected, "Original URL argument rejection: " + (row["id"] as! String))
            }
        }
        print("PASS actual JSC original toURL overloads, Java String fields and measured query Map methods")
    }
    private static func rows(_ name: String) throws -> [[String: Any]] {
        let context = JSContext()!
        context.setObject(String(decoding: try Data(contentsOf: readerFixtureURL(name)), as: UTF8.self), forKeyedSubscript: "fixture" as NSString)
        return context.evaluateScript("var rows=JSON.parse(fixture);rows.forEach(function(r){var e=r.androidExpected||r.expected;if(e.accepted&&e.value&&e.value.searchParams!==undefined){var p=e.value.searchParams;r.__expectedParameters=p===null?null:Object.keys(p).map(function(k){return [k,p[k]];});}});rows;")!.toObject() as! [[String: Any]]
    }
    private static func exactPairs(_ pairs: [[String]]) -> [[Data]] {
        pairs.map { $0.map { Data($0.utf16.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] }) } }
            .sorted { $0[0].lexicographicallyPrecedes($1[0]) }
    }
}
