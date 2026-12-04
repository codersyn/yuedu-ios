import Foundation
import LegadoImport
@testable import LegadoReader

enum ProxyObjectChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let directory = readerFixturesDirectory()
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("ProxyObjectCases.json"))) as! [[String: Any]]
        let profile = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("ProxyReaderWrapped.json"))) as! [[String: Any]]
        let implemented = rows.filter { $0["productionImplemented"] as? Bool == true }
        guard rows.count == 120, implemented.count == 118, profile.count == rows.count,
              zip(rows, profile).allSatisfy({ $0.0["id"] as? String == $0.1["id"] as? String }) else {
            throw NSError(domain: "Proxy fixture coverage or identities changed", code: 1)
        }
        let outputs = Dictionary(uniqueKeysWithValues: profile.map { ($0["id"] as! String, $0["output"] as! [String: Any]) })
        for row in implemented {
            do {
                let output = outputs[row["id"] as! String]!
                guard output["accepted"] as? Bool == true else { throw NSError(domain: "Unexpected uncaught original Proxy error", code: 1) }
                let actual = try JSONSerialization.data(withJSONObject: evaluate(row["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
                let expected = try JSONSerialization.data(withJSONObject: output["value"] ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
                guard actual == expected else { throw NSError(domain: "Proxy object " + (row["id"] as! String) + ": " + String(decoding: actual, as: UTF8.self), code: 1) }
            } catch {
                print("FAIL ProxyObjectChecks", row["id"]!, String(reflecting: error))
                throw error
            }
        }
        print("PASS 118 original reader Proxy construction, revocation and Key effects; two ordinary-object call/construct differences remain unimplemented")
    }
}
