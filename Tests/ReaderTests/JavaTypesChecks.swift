import Foundation
import JavaScriptCore

enum JavaTypesChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        func evaluateCase(_ code: String, id: String, expectsUnsupported: Bool = false) throws -> Any? {
            do { return try evaluate(code) }
            catch {
                if expectsUnsupported, case ReaderError.unsupported = error { throw error }
                print("FAIL JavaTypesChecks \(id): \(String(reflecting: error))")
                throw error
            }
        }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("JavaTypesReferenceCases.json")
        // Foundation strips an initial U+FEFF inside JSON strings on the current Mac.
        // Preserve the original oracle's BOM with the same JSC parser used in production.
        let context = JSContext()!
        context.setObject(String(decoding: try Data(contentsOf: url), as: UTF8.self), forKeyedSubscript: "fixtureJSON" as NSString)
        let cases = context.evaluateScript("JSON.parse(fixtureJSON)")!.toObject() as! [[String: Any]]
        let profileURL = url.deletingLastPathComponent().appendingPathComponent("JavaTypesReaderWrapped.json")
        context.setObject(String(decoding: try Data(contentsOf: profileURL), as: UTF8.self), forKeyedSubscript: "readerProfileJSON" as NSString)
        let profile = context.evaluateScript("JSON.parse(readerProfileJSON)")!.toObject() as! [[String: Any]]
        guard cases.count == 995, cases.count == profile.count, zip(cases, profile).allSatisfy({ $0.0["id"] as? String == $0.1["id"] as? String }) else {
            throw NSError(domain: "Reader wrapped Java fixture identities differ", code: 1)
        }
        let outputs = Dictionary(uniqueKeysWithValues: profile.map { ($0["id"] as! String, $0["output"] as! [String: Any]) })
        for item in cases {
            if item["gap"] as? Bool == true {
                do { _ = try evaluateCase(item["code"] as! String, id: item["id"] as! String, expectsUnsupported: true); throw NSError(domain: "Unimplemented Java object silently accepted", code: 1) }
                catch ReaderError.unsupported { }
                continue
            }
            let output = outputs[item["id"] as! String]!
            if output["accepted"] as? Bool == false {
                var rejected = false
                do { _ = try evaluate(item["code"] as! String) }
                catch {
                    #if JAVA_TYPES_HOST_CHECK
                    let engine: Bool
                    if case ReaderError.unsupported = error { engine = true } else { engine = false }
                    #else
                    let engine = ReaderFailure.classify(error) == .engine
                    #endif
                    rejected = !engine && String(reflecting: error).contains((output["name"] as! String) + ":")
                }
                guard rejected else { throw NSError(domain: "Original reader Class-argument failure silently accepted or misclassified: " + (item["id"] as! String), code: 1) }
                continue
            }
            let value = try evaluateCase(item["code"] as! String, id: item["id"] as! String)
            let actual = try JSONSerialization.data(withJSONObject: value ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["readerExpected"] ?? item["androidExpected"] ?? output["value"] ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            guard actual == expected else {
                throw NSError(domain: "JavaTypesChecks: " + (item["id"] as! String) + "\nactual: " + String(decoding: actual, as: UTF8.self) + "\nexpected: " + String(decoding: expected, as: UTF8.self), code: 1)
            }
        }
        for (index, code) in [
            "for(var i=0;i<33;i++)Packages.java.security.MessageDigest.getInstance('SHA-256');",
            "for(var i=0;i<33;i++)Packages.java.security.Signature.getInstance('SHA256withRSA');",
            "for(var i=0;i<16;i++)Packages.java.security.MessageDigest.getInstance('SHA-256');for(var i=0;i<17;i++)Packages.java.security.Signature.getInstance('SHA256withECDSA');",
            "var d=Packages.java.security.MessageDigest.getInstance('SHA-256');for(var i=0;i<128;i++)d.reset();",
            "for(var i=0;i<129;i++)Packages.android.util.Base64.decode('AA==',2);",
            "try{for(var i=0;i<129;i++)Packages.java.util.Base64.getDecoder().decode('AA==');}catch(e){}'cannot swallow a native budget';",
            "try{for(var i=0;i<33;i++)Packages.java.security.Signature.getInstance('SHA256withRSA');}catch(e){}null;",
            "try{for(var i=0;i<33;i++)Packages.javax.crypto.Cipher.getInstance('RSA');}catch(e){}'cannot hide RSA object budget';",
            "try{Packages.javax.crypto.Cipher.getInstance('RSA').update(Array(1048577).fill(1));}catch(e){}'cannot hide RSA byte limit';",
            "try{Packages.javax.crypto.Cipher.getInstance('RSA/ECB/OAEPWithSHA3-256AndMGF1Padding');}catch(e){}'cannot hide unimplemented OAEP digest';",
            "try{var C=Packages.javax.crypto.Cipher,c=C.getInstance('AES'),key=Packages.javax.crypto.spec.SecretKeySpec(Array(16).fill(1),'AES');c.init(1,key);c.update(Array(1048577).fill(1),0,1,[0]);}catch(e){}'cannot hide output buffer byte limit';",
            "try{var C=Packages.javax.crypto.Cipher,c=C.getInstance('AES'),key=Packages.javax.crypto.spec.SecretKeySpec(Array(16).fill(1),'AES');c.init(1,key);c.doFinal([1],0,1,Array(1048577).fill(1));}catch(e){}'cannot hide destination byte limit';",
            "try{var C=Packages.javax.crypto.Cipher,c=C.getInstance('AES'),key=Packages.javax.crypto.spec.SecretKeySpec(Array(16).fill(1),'AES');c.init(1,key);for(var i=0;i<129;i++)c.update([],0,0,[]);}catch(e){}'cannot hide output buffer call budget';",
            "try{Packages.java.io.File;}catch(e){}'cannot hide an unknown Java class';",
            "try{Packages.javax.crypto.Cipher.getInstance('AES').getProvider();}catch(e){}'cannot hide an unavailable provider';",
            "try{for(var i=0;i<4097;i++)new Packages.java.lang.Integer(i);}catch(e){}'cannot hide Integer object budget';",
            "try{Packages.java.lang.Integer.parseInt('0'.repeat(65537));}catch(e){}'cannot hide Integer text budget';",
            "try{new Packages.java.lang.String('x'.repeat(4194305));}catch(e){}'cannot hide String input limit';",
            "try{var S=Packages.java.lang.String;for(var i=0;i<4097;i++)new S('x');}catch(e){}'cannot hide String object budget';",
            "try{var S=Packages.java.lang.String,s=new S('x'.repeat(1048576));for(var i=0;i<17;i++)s.substring(1);}catch(e){}'cannot hide cumulative String output';",
            "try{var S=Packages.java.lang.String,s=new S('x'.repeat(1048576));for(var i=0;i<65;i++)s.indexOf('y');}catch(e){}'cannot hide cumulative String work';",
            "try{new Packages.java.lang.String('ab').replace('b','x'.repeat(4194304));}catch(e){}'cannot hide String replacement output';",
            "try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<63;i++)s.indexOf('y');s.codePointCount(0,s.length());}catch(e){}'cannot hide code point scan budget';",
            "try{new Packages.java.lang.String('x').repeat(4194305);}catch(e){}'cannot hide repeat output limit';",
            "try{new Packages.java.lang.String('xx').repeat(2147483647);}catch(e){}'cannot hide repeat allocation limit';",
            "try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<5;i++)s.repeat(4);}catch(e){}'cannot hide cumulative repeat output';",
            "try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<63;i++)s.indexOf('y');s.strip();}catch(e){}'cannot hide whitespace scan budget';",
            "try{new Packages.java.lang.String('x'.repeat(1048577)).toCharArray();}catch(e){}'cannot hide char array allocation';",
            "try{new Packages.java.lang.String('中'.repeat(400000)).getBytes();}catch(e){}'cannot hide encoded byte array allocation';",
            "try{var s=new Packages.java.lang.String('');for(var i=0;i<4097;i++)s.toCharArray();}catch(e){}'cannot hide char array object budget';",
            "try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<17;i++)s.toCharArray();}catch(e){}'cannot hide aggregate char array capacity';",
            "try{new Packages.java.lang.String('x').getChars(0,1,Array(1048577).fill(0),0);}catch(e){}'cannot hide temporary array conversion budget';",
            "try{new Packages.java.lang.String('x').toCharArray().getClass();}catch(e){}'cannot hide array reflection gap';",
            "({toJSON:function(){try{Packages.javax.crypto.Cipher.getInstance('AES').getProvider();}catch(e){}return 'cannot hide an unavailable provider in toJSON';}});",
            "({toJSON:function(){try{for(var i=0;i<129;i++)Packages.android.util.Base64.decode('AA==',2);}catch(e){}return 'cannot hide budget in toJSON';}});",
            "try{Packages.java.security.AlgorithmParameters.getInstance('AES').getParameterSpec(Packages.javax.crypto.spec.IvParameterSpec);}catch(e){}try{for(var i=0;i<129;i++)Packages.android.util.Base64.decode('AA==',2);}catch(e){}'ordinary Class error cannot clear a later native budget';",
            "try{Packages.java.security.KeyFactory.getInstance('RSA').getKeySpec.call({},null,Packages.javax.crypto.spec.IvParameterSpec);}catch(e){}try{for(var i=0;i<129;i++)Packages.android.util.Base64.decode('AA==',2);}catch(e){}'ordinary receiver error cannot hide a later native budget';",
            "try{Packages.java.security.KeyFactory.getInstance('RSA').getKeySpec(1,Packages.javax.crypto.spec.IvParameterSpec);}catch(e){}try{for(var i=0;i<129;i++)Packages.android.util.Base64.decode('AA==',2);}catch(e){}'ordinary Key argument error cannot clear a later native budget';",
            "try{new Packages.javax.crypto.Cipher();}catch(e){}try{for(var i=0;i<33;i++)Packages.javax.crypto.Cipher.getInstance('AES');}catch(e){}'ordinary class constructor error cannot clear a later native object budget';",
            "try{new Proxy(Packages.java.security.KeyFactory.getInstance('RSA'),{});}catch(e){}try{for(var i=0;i<129;i++)Packages.android.util.Base64.decode('AA==',2);}catch(e){}'ordinary Proxy target error cannot clear a later native budget';",
            "try{Packages.java.security.KeyFactory.getInstance('RSA').getKeySpec(new Error('fixture'),Packages.javax.crypto.spec.IvParameterSpec);}catch(e){}try{for(var i=0;i<129;i++)Packages.android.util.Base64.decode('AA==',2);}catch(e){}'ordinary native brand error cannot clear a later native budget';",
            "try{'x'.repeat(4194305).normalize();}catch(e){}'cannot hide normalize input capacity';",
            "try{'\\uFDFA'.repeat(250000).normalize('NFKC');}catch(e){}'cannot hide normalize expanded output capacity';",
            "try{for(var i=0;i<4097;i++)''.normalize();}catch(e){}'cannot hide normalize call capacity';",
            "try{for(var i=0;i<9;i++)'x'.repeat(1048576).normalize();}catch(e){}'cannot hide normalize aggregate UTF-16 capacity';",
            "try{String.prototype.normalize.call(null,'INVALID');}catch(e){}try{for(var i=0;i<4097;i++)''.normalize();}catch(e){}'ordinary normalize error cannot clear a later native budget';"
        ].enumerated() {
            if code == "try{new Packages.java.lang.String('x').toCharArray().getClass();}catch(e){}'cannot hide array reflection gap';" {
                let value = try evaluateCase(code, id: "host-budget-\(index + 1)")
                guard value as? String == "cannot hide array reflection gap" else { throw NSError(domain: "Original reader getClass null return", code: 1) }
                continue
            }
            do { _ = try evaluateCase(code, id: "host-budget-\(index + 1)", expectsUnsupported: true); throw NSError(domain:"JavaTypesChecks: host budget accepted at case \(index + 1)",code:1) }
            catch ReaderError.unsupported { }
        }
    }
}
