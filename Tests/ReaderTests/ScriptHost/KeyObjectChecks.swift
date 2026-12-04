import Foundation
import LegadoImport
@testable import LegadoReader

enum KeyObjectChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let directory = readerFixturesDirectory()
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("KeyObjectCases.json"))) as! [[String: Any]]
        let profile = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("KeyReaderWrapped.json"))) as! [[String: Any]]
        let implemented = rows.filter { $0["productionImplemented"] as? Bool == true }
        guard rows.count == 208, implemented.count == 204, profile.count == rows.count,
              zip(rows, profile).allSatisfy({ $0.0["id"] as? String == $0.1["id"] as? String }) else {
            throw NSError(domain: "Key object fixture coverage or identities changed", code: 1)
        }
        let outputs = Dictionary(uniqueKeysWithValues: profile.map { ($0["id"] as! String, $0["output"] as! [String: Any]) })
        for row in implemented {
            do {
                let output = outputs[row["id"] as! String]!
                guard output["accepted"] as? Bool == true else { throw NSError(domain: "Unexpected uncaught original Key error", code: 1) }
                let actual = try JSONSerialization.data(withJSONObject: evaluate(row["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
                let expected = try JSONSerialization.data(withJSONObject: output["value"] ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
                guard actual == expected else { throw NSError(domain: "Key object " + (row["id"] as! String) + ": " + String(decoding: actual, as: UTF8.self), code: 1) }
            } catch {
                print("FAIL KeyObjectChecks", row["id"]!, String(reflecting: error))
                throw error
            }
        }
        print("PASS 204 original reader Key conversions and getter effects; four Error/Promise instance differences remain unimplemented")
    }
}
