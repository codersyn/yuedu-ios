import Foundation

/// Shared by the complete reader regression and the isolated native/JSC host check.
enum SignatureChecks {
    typealias Evaluate = (String, [String: Any]) throws -> Any?
    static func require(_ value: Bool, _ reason: String) throws {
        if !value { throw NSError(domain: "SignatureChecks: " + reason, code: 1) }
    }
    static func run(_ evaluate: Evaluate) throws -> [String: Any] {
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/CryptoReferenceCases.json"))) as! [String: Any]
        let curves = fixture["ec"] as! [[String: Any]]
        var signatures = [[String: Any]]()
        for curve in curves {
            for item in curve["cases"] as! [[String: String]] {
                let result = try evaluate("""
                var s=source.createSign(f.algorithm).setPrivateKey(java.hexDecodeToByteArray(k.privateKey)).setPublicKey(java.hexDecodeToByteArray(k.publicKey));
                var plain=java.hexDecodeToByteArray(f.plain),reference=java.hexDecodeToByteArray(f.signature);
                var signature=s.sign(plain),encoded=s.signHex(plain),privateKey=s.getPrivateKey(),publicKey=s.getPublicKey();
                var changed=plain.slice();if(changed.length)changed[0]^=1;else changed.push(1);
                [s.verify(plain,reference),s.verify(plain,signature),s.verify(plain,java.hexDecodeToByteArray(encoded)),s.verify(changed,reference),
                 privateKey.getAlgorithm(),privateKey.getFormat(),publicKey.getAlgorithm(),publicKey.getFormat(),
                 privateKey.getEncoded(),publicKey.getEncoded(),encoded,s.verify(plain,[48,6,2,1,0,2,1,0]),s.getPrivateKeyBase64(),s.getPublicKeyBase64()];
                """, ["f": item, "k": curve, "source": ["bookSourceUrl": "https://fixture.invalid"]]) as! [Any]
                try require(result[0] as? Bool == true && result[1] as? Bool == true && result[2] as? Bool == true,
                            "original and native ECDSA verify: " + item["algorithm"]!)
                try require(result[3] as? Bool == false && result[11] as? Bool == false, "modified message / valid zero signature rejected")
                try require(result[4] as? String == curve["privateAlgorithm"] as? String && result[5] as? String == curve["privateFormat"] as? String &&
                            result[6] as? String == curve["publicAlgorithm"] as? String && result[7] as? String == curve["publicFormat"] as? String, "original key metadata")
                try require(result[8] as? [Int] == ScriptCryptoSession.signed(ScriptUtilities.unhex(curve["privateKey"] as! String)) &&
                            result[9] as? [Int] == ScriptCryptoSession.signed(ScriptUtilities.unhex(curve["publicKey"] as! String)), "PKCS8 / X509 key round trip")
                try require(result[12] as? String == ScriptUtilities.unhex(curve["privateKey"] as! String).base64EncodedString() &&
                            result[13] as? String == ScriptUtilities.unhex(curve["publicKey"] as! String).base64EncodedString(), "key Base64 getters")
                signatures.append(["algorithm": item["algorithm"]!, "plain": item["plain"]!, "signature": result[10], "publicKey": curve["publicKey"]!])
            }
        }
        for name in ["SHA1withECDSA", "SHA224withECDSA", "SHA256withECDSA", "SHA384withECDSA", "SHA512withECDSA", "NONEwithECDSA"] {
            let result = try evaluate("""
            var s=java.createSign(name),privateKey=s.getPrivateKey(),publicKey=s.getPublicKey(),original=privateKey.getEncoded();
            var mutated=privateKey.getEncoded();mutated[0]=0;
            s.setPrivateKey(java.hexDecodeToByteArray(k.privateKey));
            var same=JSON.stringify(original)===JSON.stringify(privateKey.getEncoded());
            s.setPrivateKey(original);
            var other=java.createSign(name).setPrivateKey(privateKey.getEncoded()).setPublicKey(publicKey.getEncoded());
            var plain=java.hexDecodeToByteArray('e4b8ade69687'),signature=other.sign(plain);
            [original,publicKey.getEncoded(),signature,other.verify(plain,signature),same,privateKey.getAlgorithm(),privateKey.getFormat()];
            """, ["name": name, "k": curves[0]]) as! [Any]
            try require(result[3] as? Bool == true && result[4] as? Bool == true, "generated keys / immutable key snapshots")
            try require(result[5] as? String == "EC" && result[6] as? String == "PKCS#8", "generated key metadata")
            func hex(_ value: Any) -> String { ScriptUtilities.hex(Data((value as! [Int]).map { UInt8(truncatingIfNeeded: $0) })) }
            signatures.append(["algorithm": name, "plain": "e4b8ade69687", "privateKey": hex(result[0]), "publicKey": hex(result[1]), "signature": hex(result[2])])
            for bad in ["[]", "[0,1,2]"] {
                do { _ = try evaluate("java.createSign(name).verify([1]," + bad + ")", ["name": name]); throw NSError(domain: "malformed DER signature accepted", code: 1) }
                catch ScriptCryptoError.failed { }
            }
        }
        for code in ["java.createSign('SHA256withECDSAinP1363Format')",
                     "java.createSign('SHA256withECDSA').setCertificate(null)",
                     "java.createSign('SHA256withECDSA').setParameter(null)",
                     "for(var i=0;i<33;i++)java.createSign('SHA256withECDSA');",
                     "var s=java.createSign('SHA256withECDSA');for(var i=0;i<128;i++)s.getPrivateKey();",
                     "var s=java.createSign('SHA256withECDSA');try{for(var i=0;i<128;i++)s.getSignature();}catch(e){}'cannot hide shared crypto budget';"] {
            do { _ = try evaluate(code, [:]); throw NSError(domain: "unsupported algorithm / object budget accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        let objects = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/SignatureObjectCases.json"))) as! [[String: Any]]
        for item in objects {
            let result: Any?
            do { result = try evaluate(item["code"] as! String, [:]) }
            catch { throw NSError(domain: "SignatureObjectChecks: " + (item["id"] as! String) + ": " + String(describing: error), code: 1) }
            let actual = try JSONSerialization.data(withJSONObject: result ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
            try require(actual == expected, "original Hutool/Java Signature object: " + (item["id"] as! String))
        }
        try SymmetricObjectChecks.run { try evaluate($0, [:]) }
        try ParametersObjectChecks.run { try evaluate($0, [:]) }
        let javaCases = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath:"Tests/ReaderTests/JavaTypesReferenceCases.json"))) as! [[String:Any]]
        let malformedRSA = javaCases.filter { ($0["id"] as! String).hasPrefix("rsa-cipher-strict-") }
        try require(malformedRSA.count == 4, "four original malformed PKCS1 block cases are retained")
        for item in malformedRSA {
            let script = (item["code"] as! String).replacingOccurrences(of:"c.doFinal(cipher)",with:"java.createAsymmetricCrypto('RSA').setPrivateKey(pr).decrypt(cipher,false)")
            try require(try evaluate(script,[:]) as? Bool == true, "Hutool RSA also rejects original bad padding: " + (item["id"] as! String))
        }
        for setter in ["setPrivateKey", "setPublicKey"] {
            for value in ["[0,1,2]", "'not DER or implicit Base64'", "java.hexDecodeToByteArray(rsaKey)"] {
                do {
                    _ = try evaluate("java.createSign('SHA256withECDSA')." + setter + "(" + value + ")",
                                     ["rsaKey": (fixture["rsa"] as! [String: String])[setter == "setPrivateKey" ? "privateKey" : "publicKey"]!])
                    throw NSError(domain: "wrong EC key accepted", code: 1)
                } catch ScriptCryptoError.invalid { }
            }
        }
        let unsupportedCurve = (curves[0]["publicKey"] as! String).replacingOccurrences(of: "06082a8648ce3d030107", with: "06082a8648ce3d030108")
        do {
            _ = try evaluate("java.createSign('SHA256withECDSA').setPublicKey(java.hexDecodeToByteArray(key))", ["key": unsupportedCurve])
            throw NSError(domain: "unknown EC curve accepted", code: 1)
        } catch ReaderError.unsupported { }
        for operation in ["sign(Array(65).fill(1))", "verify(Array(65).fill(1),[48,6,2,1,0,2,1,0])"] {
            do { _ = try evaluate("java.createSign('NONEwithECDSA')." + operation, [:]); throw NSError(domain: "raw input limit ignored", code: 1) }
            catch ScriptCryptoError.failed { }
        }
        let rawBoundary = try evaluate("var s=java.createSign('NONEwithECDSA'),b=Array(64).fill(1);s.verify(b,s.sign(b));", [:])
        try require(rawBoundary as? Bool == true, "64-byte raw digest boundary is accepted")
        do {
            _ = try evaluate("java.createSign('NONEwithECDSA').sign('中'.repeat(22))", [:])
            throw NSError(domain: "raw limit counted characters instead of UTF-8 bytes", code: 1)
        } catch ScriptCryptoError.failed { }
        return ["signatures": signatures]
    }
}
