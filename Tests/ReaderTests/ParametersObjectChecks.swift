import Foundation

enum ParametersObjectChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("ParametersObjectCases.json")
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        for item in cases {
            let actual: Any?
            do { actual = try evaluate(item["code"] as! String) }
            catch { throw NSError(domain: "ParametersObjectChecks: " + (item["id"] as! String) + ": " + String(describing: error), code: 1) }
            let value = try JSONSerialization.data(withJSONObject: actual ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
            guard value == expected else {
                throw NSError(domain: "ParametersObjectChecks: " + (item["id"] as! String) + "\nactual: " + String(decoding: value, as: UTF8.self) + "\nexpected: " + String(decoding: expected, as: UTF8.self), code: 1)
            }
        }
        for code in ["try{for(var i=0;i<33;i++)Packages.java.security.AlgorithmParameters.getInstance('AES');}catch(e){}'cannot hide object budget';",
                     "try{var p=Packages.java.security.AlgorithmParameters.getInstance('AES');p.init(Packages.javax.crypto.spec.IvParameterSpec(Array(16).fill(0)));for(var i=0;i<129;i++)p.getEncoded();}catch(e){}'cannot hide parameter call budget';",
                     "try{var c=Packages.javax.crypto.Cipher.getInstance('AES/CBC/PKCS5Padding');c.init(1,Packages.javax.crypto.spec.SecretKeySpec(Array(16).fill(1),'AES'));for(var i=0;i<33;i++)c.getParameters();}catch(e){}'cannot hide snapshot budget';",
                     "try{var p=Packages.java.security.AlgorithmParameters.getInstance('GCM');p.init(Packages.javax.crypto.spec.GCMParameterSpec(128,Array(16385).fill(0)));}catch(e){}'cannot hide IV limit';",
                     "Packages.java.security.AlgorithmParameters.getInstance('RC2');",
                     "try{Packages.javax.crypto.spec.PSource.PSpecified(Array(16385).fill(0));}catch(e){}'cannot hide OAEP label budget';",
                     "try{var p=Packages.java.security.AlgorithmParameters.getInstance('OAEP'),O=Packages.javax.crypto.spec.OAEPParameterSpec,M=Packages.java.security.spec.MGF1ParameterSpec,P=Packages.javax.crypto.spec.PSource.PSpecified;p.init(O('SHA-1','MGF1',M.SHA1,P(Array(16384).fill(0))));p.getEncoded();}catch(e){}'cannot hide OAEP encoded budget';",
                     "Packages.java.security.AlgorithmParameters.getInstance('AES').getProvider();"] {
            do { _ = try evaluate(code); throw NSError(domain: "ParametersObjectChecks: engine/budget boundary accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
    }
}
