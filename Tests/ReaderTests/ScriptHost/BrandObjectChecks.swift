import Foundation
import LegadoImport
@testable import LegadoReader

enum BrandObjectChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let directory = readerFixturesDirectory()
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("BrandObjectCases.json"))) as! [[String: Any]]
        let profile = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("BrandReaderWrapped.json"))) as! [[String: Any]]
        guard rows.count == 76, profile.count == rows.count,
              rows.filter({ $0["requiredBuiltin"] as? String == "Error.isError" }).count == 64,
              rows.filter({ $0["requiredBuiltin"] as? String == "Promise.isPromise" }).count == 12,
              zip(rows, profile).allSatisfy({ $0.0["id"] as? String == $0.1["id"] as? String }) else {
            throw NSError(domain: "Native brand fixture coverage or identities changed", code: 1)
        }
        let capabilities = try evaluate("({'Error.isError':typeof Error.isError==='function','Promise.isPromise':typeof Promise.isPromise==='function'})") as! [String: Bool]
        let outputs = Dictionary(uniqueKeysWithValues: profile.map { ($0["id"] as! String, $0["output"] as! [String: Any]) })
        for builtin in ["Error.isError", "Promise.isPromise"] {
            let family = rows.filter { $0["requiredBuiltin"] as? String == builtin }
            guard capabilities[builtin] == true else {
                print("UNVERIFIED native brand", builtin, "unavailable;", family.count, "original reader inputs require platform verification")
                continue
            }
            for row in family {
                do {
                    let output = outputs[row["id"] as! String]!
                    guard output["accepted"] as? Bool == true else { throw NSError(domain: "Unexpected uncaught original brand error", code: 1) }
                    let actual = try JSONSerialization.data(withJSONObject: evaluate(row["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
                    let expected = try JSONSerialization.data(withJSONObject: output["value"] ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
                    guard actual == expected else { throw NSError(domain: "Native brand " + (row["id"] as! String) + ": " + String(decoding: actual, as: UTF8.self), code: 1) }
                } catch {
                    print("FAIL BrandObjectChecks", row["id"]!, String(reflecting: error))
                    throw error
                }
            }
            print("PASS", family.count, "original reader inputs with captured native brand", builtin)
        }
    }
}
