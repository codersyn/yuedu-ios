import Foundation
import CryptoKit
import LegadoImport
@testable import LegadoReader

enum StringSpaceChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("StringSpaceReferenceCases.json"))) as! [[String: Any]]
        for item in cases {
            let actual = try JSONSerialization.data(withJSONObject: evaluate(item["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["androidExpected"] ?? item["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
            guard actual == expected else { throw NSError(domain: "StringSpaceChecks: " + (item["id"] as! String) + " actual=" + String(decoding: actual, as: UTF8.self) + " expected=" + String(decoding: expected, as: UTF8.self), code: 1) }
        }
        let script = "(function(){" + ScriptStringWhitespace.javascript + ";var bits=[];for(var i=0;i<1114112;i++)bits.push(stringWhitespace(i)?'1':'0');return bits.join('');})()"
        let value = try evaluate(script) as! String
        guard value.utf8.count == 1114112 else { throw NSError(domain: "String whitespace code point count", code: 1) }
        let digest = SHA256.hash(data: Data(value.utf8.map { $0 == 49 ? 1 : 0 })).map { String(format: "%02x", $0) }.joined()
        let lock = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("StringSpaceReference.lock.json"))) as! [String: Any]
        guard digest == (lock["whitespace"] as! [String: Any])["sha256"] as? String else { throw NSError(domain: "Actual JSC whitespace differs from original AOSP Character", code: 1) }
    }
}
