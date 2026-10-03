import Foundation
import JavaScriptCore

enum SymmetricObjectChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let context = JSContext()!
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("SymmetricObjectCases.json")
        context.setObject(String(decoding: try Data(contentsOf: url), as: UTF8.self), forKeyedSubscript: "fixtureJSON" as NSString)
        let cases = context.evaluateScript("JSON.parse(fixtureJSON)")!.toObject() as! [[String: Any]]
        for item in cases {
            let actual: Any?
            do { actual = try evaluate(item["code"] as! String) }
            catch { throw NSError(domain: "SymmetricObjectChecks: " + (item["id"] as! String) + ": " + String(describing: error), code: 1) }
            let value = try JSONSerialization.data(withJSONObject: actual ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
            guard value == expected else {
                throw NSError(domain: "SymmetricObjectChecks: " + (item["id"] as! String) + "\nactual: " + String(decoding: value, as: UTF8.self) + "\nexpected: " + String(decoding: expected, as: UTF8.self), code: 1)
            }
        }
        for code in ["try{var c=java.createSymmetricCrypto('AES','0123456789abcdef');for(var i=0;i<129;i++)c.getCipher();}catch(e){}'cannot hide shared budget';",
                     "try{var c=java.createSymmetricCrypto('AES','0123456789abcdef'),k=c.getSecretKey();for(var i=0;i<33;i++)c.init('AES',k);}catch(e){}'cannot hide replacement object budget';",
                     "java.createSymmetricCrypto('AES','0123456789abcdef').getCipher().getParameters();",
                     "java.createSymmetricCrypto('AES','0123456789abcdef').setMode(Packages.cn.hutool.crypto.CipherMode.wrap);",
                     "var c=java.createSymmetricCrypto('AES','0123456789abcdef');c.setMode(Packages.cn.hutool.crypto.CipherMode.encrypt);c.update(Array(1048577).fill(1));"] {
            do { _ = try evaluate(code); throw NSError(domain: "SymmetricObjectChecks: unsupported/budget accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
    }
}
