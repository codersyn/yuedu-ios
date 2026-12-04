import Foundation
import JavaScriptCore
import LegadoImport
@testable import LegadoReader

enum StringSplitChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        // Keep the original oracle's leading BOM and UTF-16 through JSC's parser.
        let context = JSContext()!
        context.setObject(String(decoding: try Data(contentsOf: readerFixtureURL("StringSplitReferenceCases.json")), as: UTF8.self), forKeyedSubscript: "fixtureJSON" as NSString)
        let cases = context.evaluateScript("var fixtures=JSON.parse(fixtureJSON);fixtures")!
        for index in 0..<cases.objectForKeyedSubscript("length")!.toInt32() {
            let item = cases.atIndex(Int(index))!
            // Foundation cannot serialize NSString's lone surrogate as UTF-8.
            // Compare actual JSC JSON strings, including their original escaped code units.
            let scriptLiteral = context.evaluateScript("JSON.stringify(fixtures[" + String(index) + "].code)")!.toString()!
            let actual = try evaluate("JSON.stringify(eval(" + scriptLiteral + "))") as? String
            let expected = context.evaluateScript("JSON.stringify(fixtures[" + String(index) + "].androidExpected===undefined?fixtures[" + String(index) + "].expected:fixtures[" + String(index) + "].androidExpected)")!.toString()!
            guard actual == expected else { throw NSError(domain: "StringSplitChecks: " + item.objectForKeyedSubscript("id")!.toString() + " actual=" + (actual ?? "nil") + " expected=" + expected, code: 1) }
        }
    }
}
