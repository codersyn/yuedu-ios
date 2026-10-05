import Foundation

enum StringArrayChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/StringArrayReferenceCases.json"))) as! [[String: Any]]
        for item in cases {
            let actual = try JSONSerialization.data(withJSONObject: evaluate(item["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["androidExpected"] ?? item["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
            guard actual == expected else { throw NSError(domain: "StringArrayChecks: " + (item["id"] as! String) + " actual=" + String(decoding: actual, as: UTF8.self) + " expected=" + String(decoding: expected, as: UTF8.self), code: 1) }
        }
    }
}
