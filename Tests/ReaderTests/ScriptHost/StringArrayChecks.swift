import Foundation
import JavaScriptCore
import LegadoImport
@testable import LegadoReader

enum StringArrayChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        try storageBoundaries()
        guard try evaluate("typeof globalThis.__characterArrayData === 'undefined'") as? Bool == true else {
            throw NSError(domain: "StringArrayChecks: native storage helper leaked to source scripts", code: 1)
        }
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("StringArrayReferenceCases.json"))) as! [[String: Any]]
        for item in cases {
            let actual = try JSONSerialization.data(withJSONObject: evaluate(item["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["androidExpected"] ?? item["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
            guard actual == expected else { throw NSError(domain: "StringArrayChecks: " + (item["id"] as! String) + " actual=" + String(decoding: actual, as: UTF8.self) + " expected=" + String(decoding: expected, as: UTF8.self), code: 1) }
        }
        let capacity = try evaluate("""
        (function(){
          var S=Packages.java.lang.String,s=S('x'.repeat(1048576)),arrays=[];
          for(var i=0;i<16;i++)arrays.push(s.toCharArray());
          arrays[0][1048575]=65535;
          return [arrays.length,arrays[0].length,arrays[0][1048575],arrays[15][1048575],s.charAt(1048575),Object.getOwnPropertyDescriptor(arrays[0],'1048575').value];
        })()
        """)
        let actual = try JSONSerialization.data(withJSONObject: capacity ?? NSNull(), options: [.fragmentsAllowed])
        let expected = try JSONSerialization.data(withJSONObject: [16,1048576,65535,120,120,65535])
        guard actual == expected else { throw NSError(domain: "StringArrayChecks: capacity boundary or independent snapshots", code: 1) }
    }

    private static func storageBoundaries() throws {
        for (code, expectsBoundary) in [
            ("var coerced=false; __characterArrayData({toString:function(){coerced=true;return 'x';}});", false),
            ("__characterArrayData('x'.repeat(1048577));", true),
            ("for(var i=0;i<17;i++)__characterArrayData('x'.repeat(1048576));", true),
            ("for(var i=0;i<4097;i++)__characterArrayData('');", true)
        ] {
            let context = JSContext()!
            var boundary = false
            ScriptStringArrays.install(in: context) { [weak context] message in
                boundary = true
                if let context { context.exception = JSValue(newErrorFromMessage: message, in: context) }
            }
            context.evaluateScript(code)
            guard context.exception != nil, boundary == expectsBoundary,
                  context.objectForKeyedSubscript("coerced")?.toBool() != true else {
                throw NSError(domain: "StringArrayChecks: native storage input or allocation boundary", code: 1)
            }
        }
    }
}
