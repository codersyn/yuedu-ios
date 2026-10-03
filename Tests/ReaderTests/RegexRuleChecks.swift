import Foundation
import JavaScriptCore

enum RegexRuleChecks {
    static func run() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("RegexRuleReferenceCases.json")
        let context = JSContext()!
        context.setObject(String(decoding: try Data(contentsOf: url), as: UTF8.self), forKeyedSubscript: "fixtureJSON" as NSString)
        let cases = context.evaluateScript("JSON.parse(fixtureJSON)")!.toObject() as! [[String: Any]]
        for item in cases {
            var parts = ["", item["pattern"] as! String, item["replacement"] as! String]
            if item["first"] as! Bool { parts.append("") }
            let value = try RuleSyntax.replace(item["text"] as! String, parts: parts)
            guard value.utf16.elementsEqual((item["expected"] as! String).utf16) else {
                throw NSError(domain: "RegexRuleChecks: " + (item["id"] as! String) + " actual=" + value + " expected=" + (item["expected"] as! String), code: 1)
            }
        }
        for pattern in ["(?U)a", "(?x)(?<name>a)"] {
            do {
                _ = try RuleSyntax.replace("a", parts: ["", pattern, "${name}"])
                throw NSError(domain: "RegexRuleChecks: unproved syntax accepted", code: 1)
            } catch ReaderError.unsupported { }
        }
        for (text, parts) in [("text", ["", String(repeating: "a", count: 8193), ""]),
                              (String(repeating: "a", count: 100001), ["", "a", ""]),
                              (String(repeating: "a", count: 10), ["", "a", String(repeating: "b", count: 2 * 1024 * 1024)]),
                              (String(repeating: "[", count: 10), ["", "[", String(repeating: "b", count: 2 * 1024 * 1024)])] {
            do { _ = try RuleSyntax.replace(text, parts: parts); throw NSError(domain: "RegexRuleChecks: bound accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
    }
}
