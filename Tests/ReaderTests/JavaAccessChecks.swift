import Foundation

enum JavaAccessChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("JavaAccessReferenceCases.json")
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        let implemented = rows.filter { $0["productionImplemented"] as? Bool == true }
        guard rows.count == 62, implemented.count == 56 else { throw NSError(domain: "Java access fixture coverage changed", code: 1) }
        for row in implemented {
            do {
                let actual = try JSONSerialization.data(withJSONObject: evaluate(row["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
                let expected = try JSONSerialization.data(withJSONObject: row["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
                guard actual == expected else { throw NSError(domain: "Java access " + (row["id"] as! String) + ": " + String(decoding: actual, as: UTF8.self), code: 1) }
            } catch {
                print("FAIL JavaAccessChecks", row["id"]!, String(reflecting: error))
                throw error
            }
        }
        print("PASS 56 original reader Java object access outputs; 6 package/Class-parameter differences remain unimplemented")
    }
}

#if !JAVA_TYPES_HOST_CHECK
extension ReaderTests {
    static func javaAccess() throws {
        try JavaAccessChecks.run { try ScriptRuntime.evaluate($0, result: "fixture", baseURL: "https://java-access.invalid/") }
    }
}
#endif
