import Foundation
import CryptoKit
import LegadoImport
@testable import LegadoReader

enum StringCaseChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("StringCaseReferenceCases.json"))) as! [[String: Any]]
        for item in cases {
            let actual = try JSONSerialization.data(withJSONObject: evaluate(item["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["androidExpected"] ?? item["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
            guard actual == expected else { throw NSError(domain: "StringCaseChecks: " + (item["id"] as! String) + " actual=" + String(decoding: actual, as: UTF8.self) + " expected=" + String(decoding: expected, as: UTF8.self), code: 1) }
        }
        let script = "(function(){" + ScriptStringCase.javascript + ";var upper=[],lower=[];for(var i=0;i<65536;i++){upper.push(caseUpper(i));lower.push(caseLower(i));}return [upper,lower];})()"
        let values = try evaluate(script) as! [[Int]]
        let lock = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("StringCaseReference.lock.json"))) as! [String: Any]
        let digests = lock["bmpDigests"] as! [String: String]
        for (index, name) in ["upper", "lower"].enumerated() {
            guard values[index].count == 65536, values[index].allSatisfy({ (0...65535).contains($0) }) else { throw NSError(domain: "String case BMP count/range", code: 1) }
            let data = Data(values[index].flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] })
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == digests[name] else { throw NSError(domain: "Actual JSC BMP " + name + " differs from fixed ICU", code: 1) }
        }
    }
}
