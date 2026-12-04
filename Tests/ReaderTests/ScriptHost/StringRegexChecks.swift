import Foundation
import JavaScriptCore
import LegadoImport
@testable import LegadoReader

enum StringRegexChecks {
    static let boundaryInputs = [
        #"Packages.java.util.regex.Pattern.compile('a'.repeat(8193));"#,
        #"Packages.java.util.regex.Pattern.compile('('.repeat(129)+'a'+')'.repeat(129));"#,
        #"Packages.java.util.regex.Pattern.compile('()'.repeat(257));"#,
        #"Packages.java.util.regex.Pattern.compile('.').matcher('x'.repeat(4194305));"#,
        #"var P=Packages.java.util.regex.Pattern;for(var i=0;i<4097;i++)P.compile('x');"#,
        #"var p=Packages.java.util.regex.Pattern.compile('x');for(var i=0;i<33;i++)p.matcher('x'.repeat(1048576));"#,
        #"var m=Packages.java.util.regex.Pattern.compile('x').matcher('x');for(var i=0;i<65537;i++)m.groupCount();"#,
        #"Packages.java.util.regex.Pattern.compile('^(a+)+$').matcher('a'.repeat(100000)+'!').matches();"#,
        #"Packages.java.lang.String('a'.repeat(65536)).replaceAll('(a+)','$1'.repeat(65));"#,
        #"Packages.java.util.regex.Pattern.compile('a').matcher('a').results();"#,
        #"var m=Packages.java.util.regex.Pattern.compile('a').matcher('a');m.matches();for(var i=0;i<4097;i++)m.toMatchResult();"#,
        #"var m=Packages.java.util.regex.Pattern.compile('a+').matcher('a'.repeat(65536));m.matches();for(var i=0;i<1025;i++)m.toMatchResult();"#
    ]
    static func boundaries(_ evaluate: (String) throws -> Any?, isBoundary: (Error) -> Bool) throws {
        for (index, code) in boundaryInputs.enumerated() {
            do {
                _ = try evaluate("try{" + code + "}catch(e){}'caught limit';")
                throw NSError(domain: "StringRegexChecks missing boundary " + String(index), code: 1)
            } catch {
                guard isBoundary(error) else { throw error }
            }
        }
    }
    static func run(_ evaluate: (String) throws -> Any?) throws {
        for name in ["StringRegexReferenceCases.json", "StringRegexStateReferenceCases.json", "StringRegexObjectReferenceCases.json"] {
            try reference(name, evaluate)
        }
        guard try evaluate("typeof __androidRegex") as? String == "undefined" else {
            throw NSError(domain: "StringRegexChecks private native interface leaked", code: 1)
        }
        guard try evaluate("Object.defineProperty(Array.prototype,'0',{set:function(){throw new Error('prototype setter')}});Packages.java.util.regex.Pattern.matches('a','a');") as? Bool == true else {
            throw NSError(domain: "StringRegexChecks native metadata changed by prototype", code: 1)
        }
    }

    private static func reference(_ name: String, _ evaluate: (String) throws -> Any?) throws {
        let oracle = JSContext()!
        oracle.setObject(String(decoding: try Data(contentsOf: readerFixtureURL(name)), as: UTF8.self), forKeyedSubscript: "fixtureJSON" as NSString)
        let cases = oracle.evaluateScript("var fixtures=JSON.parse(fixtureJSON);fixtures")!
        for index in 0..<cases.objectForKeyedSubscript("length")!.toInt32() {
            let item = cases.atIndex(Int(index))!
            let literal = oracle.evaluateScript("JSON.stringify(fixtures[" + String(index) + "].code)")!.toString()!
            let actual = try evaluate("var Pattern=Packages.java.util.regex.Pattern,Matcher=Packages.java.util.regex.Matcher;JSON.stringify(eval(" + literal + "))") as? String
            let expected = oracle.evaluateScript("JSON.stringify(fixtures[" + String(index) + "].androidExpected===undefined?fixtures[" + String(index) + "].expected:fixtures[" + String(index) + "].androidExpected)")!.toString()!
            guard actual == expected else {
                throw NSError(domain: "StringRegexChecks: " + item.objectForKeyedSubscript("id")!.toString() + " actual=" + (actual ?? "nil") + " expected=" + expected, code: 1)
            }
        }
    }
}
