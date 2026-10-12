import Foundation

extension ReaderTests {
    static func cryptography() throws {
        let fixtures = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/CryptoReferenceCases.json"))) as! [String: Any]
        let cases = fixtures["symmetric"] as! [[String: Any]]
        for item in cases {
            let script = """
            var c=source.createSymmetricCrypto(f.transformation,java.hexDecodeToByteArray(f.key),java.hexDecodeToByteArray(f.iv));
            var data=java.hexDecodeToByteArray(f.plain),encrypted=c.encryptHex(data);
            [encrypted,c.decrypt(encrypted),c.encryptBase64(data)];
            """
            do {
                let value = try ScriptRuntime.evaluate(script, bindings: ["f":item,"source":["bookSourceUrl":"https://fixture.invalid"]]) as! [Any]
                try check(item["error"] == nil, "reference rejects a non-aligned block input")
                try check(value[0] as? String == item["cipher"] as? String, "actual JS crypto \(item["transformation"]!) matches Hutool cipher vector")
                try check(value[1] as? [Int] == ScriptCryptoSession.signed(ScriptUtilities.unhex(item["decrypted"] as! String)), "actual JS decryption preserves signed bytes")
                try check(Data(base64Encoded: value[2] as! String) == ScriptUtilities.unhex(item["cipher"] as! String), "Android Base64 override remains unwrapped")
            } catch ScriptCryptoError.failed { try check(item["error"] as? Bool == true, "unexpected crypto failure") }
        }
        let fixture = fixtures["rsa"] as! [String:String]
        let rsa = try ScriptRuntime.evaluate("""
        var r=java.createAsymmetricCrypto('RSA').setPrivateKey(java.hexDecodeToByteArray(f.privateKey)).setPublicKey(java.hexDecodeToByteArray(f.publicKey));
        var data=java.hexDecodeToByteArray(f.plain);
        var s=source.createSign('SHA256withRSA').setPrivateKey(java.hexDecodeToByteArray(f.privateKey)).setPublicKey(java.hexDecodeToByteArray(f.publicKey));
        [r.encryptHex(data,false),r.decrypt(f.publicCipher,false),r.decrypt(r.encrypt(data,false),true),s.signHex(data),s.verify(data,s.sign(data)),s.verify(java.strToBytes('wrong'),s.sign(data))];
        """, bindings: ["f":fixture,"source":["bookSourceUrl":"https://fixture.invalid"]]) as! [Any]
        try check(rsa[0] as? String == fixture["privateCipher"] && rsa[3] as? String == fixture["signature"], "actual RSA private encryption and SHA256 signature match original Hutool")
        let plain = try ScriptCryptoSession.signed(ScriptUtilities.unhex(fixture["plain"]!))
        try check(rsa[1] as? [Int] == plain && rsa[2] as? [Int] == plain && rsa[4] as? Bool == true && rsa[5] as? Bool == false,
                  "original ciphertext crosses native RSA directions and signature verification rejects changed content")
        let legacy = try ScriptRuntime.evaluate("""
        var key='0123456789abcdef',iv='abcdef0123456789',plain='Hello';
        var c=java.createSymmetricCrypto('AES/CBC/PKCS5Padding',key,iv);
        var encoded=java.aesEncodeToBase64String(plain,key,'AES/CBC/PKCS5Padding',iv);
        [encoded,java.aesEncodeToString(encoded,key,'AES/CBC/PKCS5Padding',iv),java.aesDecodeArgsBase64Str(encoded,java.base64Encode(key),'CBC','PKCS5Padding',java.base64Encode(iv)),java.aesEncodeArgsBase64Str(plain,key,'CBC','PKCS5Padding',iv)];
        """) as! [String]
        try check(legacy == ["AVUgmf1PdNFAgiKbNJ2C6g==","Hello","Hello","AVUgmf1PdNFAgiKbNJ2C6g=="], "legacy EncodeToString decrypts and Args variants preserve original parameter conversions")
        let random = try ScriptRuntime.evaluate("""
        var c=java.createSymmetricCrypto('AES',null,null),key=c.getSecretKey().getEncoded();
        var other=java.createSymmetricCrypto('AES',key,null);
        [key.length,other.decryptStr(c.encrypt('中文'))];
        """) as! [Any]
        try check(random[0] as? Int == 16 && random[1] as? String == "中文", "random per-object keys are stable and export real bytes")
        let modern = try ScriptRuntime.evaluate("""
        var ctr=java.createSymmetricCrypto('AES/CTR/NoPadding',java.hexDecodeToByteArray('2b7e151628aed2a6abf7158809cf4f3c'),java.hexDecodeToByteArray('f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff'));
        var gcm=java.createSymmetricCrypto('AES/GCM/NoPadding',Array(16).fill(0),Array(12).fill(0));
        var sealed=gcm.encryptHex(Array(16).fill(0));
        [ctr.encryptHex(java.hexDecodeToByteArray('6bc1bee22e409f96e93d7e117393172a')),sealed,gcm.decrypt(sealed)];
        """) as! [Any]
        try check(modern[0] as? String == "874d6191b620e3261bef6864990db6ce" && modern[1] as? String == "0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf",
                  "NIST SP800-38A CTR and CAVP GCM known ciphertext/tag vectors")
        try check(modern[2] as? [Int] == Array(repeating:0,count:16), "GCM tag is stripped and verified during decryption")
        for code in ["java.createSymmetricCrypto('SM4','x')", "java.createSign('SHA256withDSA')", "java.createAsymmetricCrypto('RSA/ECB/OAEPWithSHA256AndMGF1Padding')"] {
            do { _ = try ScriptRuntime.evaluate(code); throw NSError(domain: "unknown crypto algorithm accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        do { _ = try ScriptRuntime.evaluate("java.createSymmetricCrypto('AES','short').decrypt('00')"); throw NSError(domain: "invalid key accepted", code: 1) }
        catch let error as ScriptCryptoError { try check(ReaderFailure.classify(error) == .uncertain, "unknown key provenance never becomes source invalidation") }
        print("PASS 180 Hutool cipher vectors, original RSA directions/signatures, crypto objects and legacy parameter quirks through production JS")
    }

    static func cryptoFlow() async throws {
        let fixtures = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/CryptoReferenceCases.json"))) as! [String: Any]
        let ec = (fixtures["ec"] as! [[String: Any]])[0]
        let privateHex = ec["privateKey"] as! String, publicHex = ec["publicKey"] as! String
        let javaFixtures = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath:"Tests/ReaderTests/JavaTypesReferenceCases.json"))) as! [[String:Any]]
        let wrappedKey = javaFixtures.first { $0["id"] as? String == "cipher-wrap-production-key" }!["expected"] as! String
        let rsaWrappedKey = javaFixtures.first { $0["id"] as? String == "rsa-cipher-original-production-wrapped-key" }!["expected"] as! String
        let oaepWrappedKey = (javaFixtures.first { $0["id"] as? String == "rsa-oaep-original-production-key" }!["expected"] as! [String])[1]
        let oaepCustomKey = (javaFixtures.first { $0["id"] as? String == "rsa-oaep-original-production-custom-key" }!["expected"] as! [String])[1]
        let oaepKeys = javaFixtures.first { $0["id"] as? String == "rsa-oaep-original-production-metadata" }!["expected"] as! [String:String]
        var fields: [String:Any] = ["bookSourceUrl":"https://fixture.invalid","bookSourceName":"自产加密阅读",
            "searchUrl":"/search?q={{key}}", "ruleSearch":["bookList":"$.books","name":"$.name","author":"$.author","bookUrl":"$.url"],
            "ruleBookInfo":["name":"$.name","author":"$.author","tocUrl":"$.toc"],
            "ruleToc":["chapterList":"$.chapters","chapterName":"$.name","chapterUrl":"$.url"],
            "ruleContent":["content":"$.cipher@js:java.createSymmetricCrypto('AES/CBC/PKCS5Padding','0123456789abcdef','abcdef0123456789').decryptStr(result)"]]
        fields["header"] = """
        @js:var signer=source.createSign('SHA256withECDSA').setPrivateKey(java.hexDecodeToByteArray('\(privateHex)'));
        signer.setSignature(Packages.java.security.Signature.getInstance('SHA256withECDSA'));
        var signature=signer.getSignature();signature.initSign(signer.getPrivateKey());signature.update(java.strToBytes('自产请求签名'));
        JSON.stringify({'X-Fixture-Signature':signature.sign().map(function(b){return ('0'+(b&255).toString(16)).slice(-2);}).join('')});
        """
        let fetch: BookReader.Fetch = { request in
            let verifier = try ScriptECSign("SHA256withECDSA")
            try verifier.setKey(ScriptUtilities.unhex(publicHex), privateKey: false)
            try check(verifier.verify(Data("自产请求签名".utf8), signature: ScriptUtilities.unhex(request.value(forHTTPHeaderField: "X-Fixture-Signature") ?? "")),
                      "production request header carries a verifiable ECDSA signature at every stage")
            let value: [String:Any]
            switch request.url!.path {
            case "/search": value = ["books":[["name":"加密书","author":"自产作者","url":"/book"]]]
            case "/book": value = ["name":"加密书","author":"自产作者","toc":"/toc"]
            case "/toc": value = ["chapters":[["name":"第一章","url":"/c1"],["name":"第二章","url":"/c2"]]]
            default:
                let crypto = try ScriptSymmetricCrypto("AES/CBC/PKCS5Padding", key: Data("0123456789abcdef".utf8), iv: Data("abcdef0123456789".utf8))
                let plain = String(repeating: "自产正文" + request.url!.lastPathComponent, count: 30)
                value = ["cipher":try crypto.crypt(Data(plain.utf8), encrypt:true).base64EncodedString(),"wrappedKey":wrappedKey,"rsaWrappedKey":rsaWrappedKey,"oaepWrappedKey":oaepWrappedKey,"oaepCustomKey":oaepCustomKey]
            }
            return ReaderPage(html:String(decoding:try JSONSerialization.data(withJSONObject:value),as:UTF8.self),url:request.url!)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let passed = await SourceValidator.check(source, keyword:"加密书", expectedTitle:"加密书",fetch:fetch)
        try check(passed.outcome == .samplePassed, "actual object decrypts two distinct chapters in production validation")
        fields["header"] = """
        @js:var signer=source.createSign('SHA256withECDSA').setPrivateKey(java.hexDecodeToByteArray('\(privateHex)'));
        JSON.stringify({'X-Fixture-Signature':signer.signHex('自产请求签名',Packages.java.nio.charset.StandardCharsets.UTF_8)});
        """
        let charsetSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let charsetPassed = await SourceValidator.check(charsetSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(charsetPassed.outcome == .samplePassed, "original Charset signing overload authenticates search through two chapters")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var imports=new JavaImporter();imports.importPackage(Packages.java.lang,Packages.javax.crypto,Packages.javax.crypto.spec,Packages.android.util);
        with(imports){var c=Cipher.getInstance('AES/CBC/PKCS5Padding');
          c.init(Cipher.DECRYPT_MODE,SecretKeySpec(String('0123456789abcdef').getBytes(),'AES'),IvParameterSpec(String('abcdef0123456789').getBytes()));
          ''+String(c.doFinal(Base64.decode(result,Base64.NO_WRAP)));
        }
        """]
        fields["header"] = """
        @js:var imports=new JavaImporter(Packages.java.security,Packages.java.security.spec,Packages.android.util,Packages.java.lang);
        with(imports){var key=KeyFactory.getInstance('EC').generatePrivate(PKCS8EncodedKeySpec(Base64.decode('\(try ScriptUtilities.unhex(privateHex).base64EncodedString())',2)));
          var s=Signature.getInstance('SHA256withECDSA');s.initSign(key);s.update(String('自产请求签名').getBytes());
          var signed=s.sign(),hex='';for(var i=0;i<signed.length;i++)hex+=('0'+(signed[i]&255).toString(16)).slice(-2);
          JSON.stringify({'X-Fixture-Signature':hex});
        }
        """
        let javaSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let javaPassed = await SourceValidator.check(javaSource, keyword:"加密书", expectedTitle:"加密书",fetch:fetch)
        try check(javaPassed.outcome == .samplePassed, "original JavaImporter/Cipher/Base64/String pattern decrypts both chapters through production rules")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var c=java.createSymmetricCrypto('AES/CBC/PKCS5Padding','0123456789abcdef'),raw=c.getCipher();
        c.setParams(Packages.javax.crypto.spec.IvParameterSpec(java.strToBytes('abcdef0123456789')));
        c.setMode(Packages.cn.hutool.crypto.CipherMode.decrypt);
        var data=Packages.android.util.Base64.decode(result,2),arrays=Packages.java.util.Arrays;
        var first=c.update(arrays.copyOfRange(data,0,16)),last=raw.doFinal(data,16,data.length-16);
        var n=first?first.length:0,all=arrays.copyOf(first||last,n+last.length);for(var i=0;i<last.length;i++)all[n+i]=last[i];
        ''+new Packages.java.lang.String(all,Packages.java.nio.charset.StandardCharsets.UTF_8);
        """]
        let sharedCipherSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let sharedCipherPassed = await SourceValidator.check(sharedCipherSource, keyword:"加密书", expectedTitle:"加密书",fetch:fetch)
        try check(sharedCipherPassed.outcome == .samplePassed && sharedCipherPassed.observations.count == 5,
                  "Hutool update and exposed live Cipher decrypt two chapters with original params/mode/Charset")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var c=java.createSymmetricCrypto('AES','0000000000000000'),old=c.getCipher(),key=c.getSecretKey();
        var k=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES');
        c.init('AES/CBC/PKCS5Padding',k);
        if(c.getCipher()===old||c.getSecretKey()!==k||key===k)throw new Error('初始化没有替换对象');
        c.setIv(Packages.javax.crypto.spec.IvParameterSpec(java.strToBytes('abcdef0123456789')));
        ''+new Packages.java.lang.String(c.decrypt(Packages.android.util.Base64.decode(result,2)));
        """]
        let reinitializedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let reinitialized = await SourceValidator.check(reinitializedSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(reinitialized.outcome == .samplePassed && reinitialized.observations.count == 5,
                  "algorithm/key replacement with old snapshots and reset params decrypts two production chapters")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        c.init(2,key,I(java.strToBytes('0000000000000000')));
        if(''+new Packages.java.lang.String(original.getParameterSpec(I).getIV())!=='abcdef0123456789')throw new Error('参数快照被改写');
        c.init(2,key,copy);
        ''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let parametersSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let parametersPassed = await SourceValidator.check(parametersSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(parametersPassed.outcome == .uncertain && parametersPassed.stage.contains("正文") && parametersPassed.detail.contains("JavaException"),
                  "original reader rejects Class parameter conversion at the actual content stage without invalidating the source")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        c.init(2,key,I(java.strToBytes('0000000000000000')));
        var errorName;try{original.getParameterSpec(I);}catch(e){errorName=e.name;}
        if(errorName!=='JavaException')throw new Error('原 Class 参数错误未保留');
        if(!Packages.java.util.Arrays.equals(encoded,original.getEncoded()))throw new Error('参数快照被改写');
        c.init(2,key,copy);
        ''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let recoveredParametersSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let recoveredParameters = await SourceValidator.check(recoveredParametersSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(recoveredParameters.outcome == .samplePassed && recoveredParameters.observations.count == 5,
                  "caught original Class error preserves encoded snapshots and decrypts two distinct chapters through the complete production flow")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        var method=original.getParameterSpec;
        if(method!==copy.getParameterSpec||method.name!=='getParameterSpec'||method.length!==0)throw new Error('参数方法身份不符');
        var receiverError,assignmentError,inheritedError;
        try{method.call({},I);}catch(e){receiverError=e.name;}
        try{original.getParameterSpec=function(){};}catch(e){assignmentError=e.name;}
        try{method.call(Object.create(original),I);}catch(e){inheritedError=e.name;}
        if(receiverError!=='InternalError'||assignmentError!=='InternalError'||inheritedError!=='JavaException')throw new Error('参数方法异常不符');
        if(delete original.getParameterSpec||original.getParameterSpec!==method)throw new Error('参数方法被删除');
        var F=Packages.java.security.KeyFactory,K=Packages.javax.crypto.SecretKeyFactory;
        var factory=F.getInstance('RSA'),secret=K.getInstance('DES');
        if(factory.getKeySpec!==F.getInstance('EC').getKeySpec||secret.getKeySpec!==K.getInstance('DESede').getKeySpec||factory.getKeySpec===secret.getKeySpec)throw new Error('工厂方法身份不符');
        if(!Packages.java.util.Arrays.equals(encoded,original.getEncoded()))throw new Error('参数快照被改写');
        c.init(2,key,copy);
        ''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let receiverParametersSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let receiverParameters = await SourceValidator.check(receiverParametersSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(receiverParameters.outcome == .samplePassed && receiverParameters.observations.count == 5,
                  "original method identity, assignment, deletion and receiver failures preserve snapshots and two distinct production chapters")
        fields["ruleContent"] = ["content":"@js:Packages.java.security.KeyFactory.getInstance('RSA').getKeySpec(1,Packages.javax.crypto.spec.IvParameterSpec)"]
        let badKeySource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let badKeyReport = await SourceValidator.check(badKeySource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(badKeyReport.outcome == .uncertain && badKeyReport.stage.contains("正文") && badKeyReport.detail.contains("InternalError"),
                  "original invalid Key error remains uncertain at the actual content stage without invalidating the source")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        var F=Packages.java.security.KeyFactory,K=Packages.javax.crypto.SecretKeyFactory,factory=F.getInstance('RSA'),secret=K.getInstance('DES'),calls=0;
        var receiver=new Proxy({},{getPrototypeOf:function(){calls++;return factory;}}),wrongClass,wrongKey,wrongSpec,validKey;
        try{factory.getKeySpec.call(receiver,null,'x');}catch(e){wrongClass=e.name;}
        try{factory.getKeySpec.call(receiver,1,I);}catch(e){wrongKey=e.name;}
        try{secret.getKeySpec(I(java.strToBytes('abcdef0123456789')),I);}catch(e){wrongSpec=e.name;}
        try{factory.getKeySpec(key,I);}catch(e){validKey=e.name;}
        if(calls!==0||wrongClass!=='InternalError'||wrongKey!=='InternalError'||wrongSpec!=='InternalError'||validKey!=='JavaException')throw new Error('Key 转换或重载检查顺序不符');
        if(!Packages.java.util.Arrays.equals(encoded,original.getEncoded()))throw new Error('参数快照被改写');
        c.init(2,key,copy);
        ''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let keyParametersSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let keyParameters = await SourceValidator.check(keyParametersSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(keyParameters.outcome == .samplePassed && keyParameters.observations.count == 5,
                  "original Key conversion and overload selection preserve parameter snapshots and two distinct production chapters")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        var factory=Packages.java.security.KeyFactory.getInstance('RSA'),reads=0;
        var plain=Object.defineProperty({},Symbol.toStringTag,{get:function(){reads++;throw new Error('tag getter');}});
        var date=Object.defineProperty(new Date(0),Symbol.toStringTag,{get:function(){reads++;throw new Error('tag getter');}});
        var shaped={get getAlgorithm(){reads++;throw new Error('key getter');}};
        var map=new Map([['marker','kept']]),bytes=new Uint8Array([7,8]),values=[plain,date,shaped,map,bytes,Object.create(Map.prototype),Map.prototype],names=[];
        for(var i=0;i<values.length;i++){try{factory.getKeySpec(values[i],I);}catch(e){names.push(e.name);}}
        if(JSON.stringify(names)!==JSON.stringify(['JavaException','InternalError','JavaException','InternalError','InternalError','JavaException','InternalError']))throw new Error('原生 Key 类型转换不符');
        if(reads!==0||map.get('marker')!=='kept'||map.size!==1||bytes[0]!==7||bytes[1]!==8)throw new Error('Key 检查触发 getter 或改变数据');
        if(!Packages.java.util.Arrays.equals(encoded,original.getEncoded()))throw new Error('参数快照被改写');
        c.init(2,key,copy);
        ''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let nativeKeySource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let nativeKeyReport = await SourceValidator.check(nativeKeySource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(nativeKeyReport.outcome == .samplePassed && nativeKeyReport.observations.count == 5,
                  "native Key checks preserve custom getter counts, collection data, parameter snapshots and two distinct production chapters")
        fields["ruleContent"] = ["content":"$.cipher@js:new Packages.javax.crypto.Cipher();"]
        let classErrorSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let classErrorReport = await SourceValidator.check(classErrorSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(classErrorReport.outcome == .uncertain && classErrorReport.stage.contains("正文") &&
                  classErrorReport.detail.contains("InternalError"),
                  "original unavailable class constructor is ordinary content uncertainty, not source expiry")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        var K=Packages.java.security.KeyFactory,F=Packages.javax.crypto.SecretKeyFactory,M=Packages.javax.crypto.Mac;
        var classes=[C,A,K,F,M],objects=[c,original,K.getInstance('RSA'),F.getInstance('DES'),M.getInstance('HmacSHA256')];
        for(var i=0;i<objects.length;i++){
          var inherited=Object.create(objects[i]);
          if(classes[i](objects[i])!==objects[i]||classes[i](inherited)!==objects[i]||!(objects[i] instanceof classes[i])||inherited instanceof classes[i])throw new Error('Java 类转换或身份不符');
          try{new classes[i](objects[i]);throw new Error('非法构造被接受');}catch(e){if(e.name!=='InternalError')throw e;}
        }
        var reads=0,proxy=new Proxy({}, {getPrototypeOf:function(){reads++;return c;}});
        if(C(proxy)!==c||reads!==1)throw new Error('类转换原型回调不符');reads=0;
        try{C(proxy,c);}catch(e){if(e.name!=='InternalError')throw e;}
        try{new C(proxy);}catch(e){if(e.name!=='InternalError')throw e;}
        var forged={get __javaClass(){reads++;throw new Error('class getter');},get getClass(){reads++;throw new Error('method getter');}};
        try{C(forged);}catch(e){if(e.name!=='InternalError')throw e;}
        if(reads!==0||!Packages.java.util.Arrays.equals(encoded,original.getEncoded()))throw new Error('类转换触发 getter 或改写参数');
        c=C(Object.create(c));c.init(2,key,A(Object.create(copy)));
        ''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let classCastSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let classCastReport = await SourceValidator.check(classCastSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(classCastReport.outcome == .samplePassed && classCastReport.observations.count == 5,
                  "original concrete Java casts preserve instances, receiver effects, parameter snapshots and two distinct production chapters")
        fields["ruleContent"] = ["content":"@js:new Proxy(Packages.java.security.KeyFactory.getInstance('RSA'),{})"]
        let javaProxySource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let javaProxyError = await SourceValidator.check(javaProxySource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(javaProxyError.outcome == .uncertain && javaProxyError.stage.contains("正文") && javaProxyError.detail.contains("TypeError"),
                  "original rejected Java Proxy target remains ordinary content uncertainty without invalidating the source")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        var factory=Packages.java.security.KeyFactory.getInstance('RSA'),reads=0,names=[];
        try{new Proxy(c,{});}catch(e){names.push(e.name);}
        try{Proxy.revocable({},factory);}catch(e){names.push(e.name);}
        var symbol=Object.defineProperty(Object(Symbol('x')),Symbol.toStringTag,{get:function(){reads++;throw new Error('tag');}});
        try{new Proxy(symbol,{});}catch(e){names.push(e.name);}
        var record=Proxy.revocable({}, {get:function(){reads++;throw new Error('get');},getPrototypeOf:function(){reads++;throw new Error('prototype');}});
        try{factory.getKeySpec(record.proxy,I);}catch(e){names.push(e.name);}
        record.revoke();record.revoke();
        try{factory.getKeySpec(record.proxy,I);}catch(e){names.push(e.name);}
        if(reads!==0||JSON.stringify(names)!==JSON.stringify(['TypeError','TypeError','TypeError','InternalError','InternalError']))throw new Error('Proxy 转换或 getter 次数不符');
        if(!Packages.java.util.Arrays.equals(encoded,original.getEncoded()))throw new Error('参数快照被改写');
        Proxy=function(){throw new Error('book source replaced Proxy');};
        var s=Packages.java.lang.String('x,y'),p=Packages.java.util.regex.Pattern.compile('x');
        if(s.toCharArray().length!==3||s.split(',').length!==2||!p.matcher('x').find())throw new Error('内部 Java 桥读取被改写的 Proxy');
        c.init(2,key,copy);
        ''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let proxyRecoverySource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let proxyRecovery = await SourceValidator.check(proxyRecoverySource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(proxyRecovery.outcome == .samplePassed && proxyRecovery.observations.count == 5,
                  "Proxy rejection, live/revoked Key errors and replaced global preserve getters, Java bridges, snapshots and two distinct production chapters")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        var hasError=typeof Error.isError==='function',hasPromise=typeof Promise.isPromise==='function',nativeError;
        try{JSON.parse('{');}catch(e){nativeError=e;}
        var inputs=[new Error('x'),nativeError,Object.create(Error.prototype),Object.setPrototypeOf(new TypeError('x'),null),new Promise(function(){}),Object.create(Promise.prototype)];
        var expected=[hasError?'InternalError':'JavaException',hasError?'InternalError':'JavaException','JavaException',hasError?'InternalError':'JavaException',hasPromise?'InternalError':'JavaException','JavaException'];
        var factory=Packages.java.security.KeyFactory.getInstance('RSA'),reads=0;
        Error.isError=Promise.isPromise=function(){reads++;throw new Error('modified builtin');};
        for(var i=0;i<inputs.length;i++){
          Object.defineProperty(inputs[i],Symbol.toStringTag,{get:function(){reads++;throw new Error('tag');}});
          Object.defineProperty(inputs[i],'constructor',{get:function(){reads++;throw new Error('constructor');}});
          var name;try{factory.getKeySpec(inputs[i],I);}catch(e){name=e.name;}
          if(name!==expected[i])throw new Error('真实品牌或普通继承对象转换不符');
        }
        if(reads!==0||!Packages.java.util.Arrays.equals(encoded,original.getEncoded()))throw new Error('品牌检查触发 getter 或改写参数');
        c.init(2,key,copy);''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let brandRecoverySource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let brandRecovery = await SourceValidator.check(brandRecoverySource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(brandRecovery.outcome == .samplePassed && brandRecovery.observations.count == 5,
                  "native brand capability paths preserve ordinary errors, fake prototypes, zero getters, snapshots and two distinct production chapters")
        fields["ruleContent"] = ["content":"@js:String.prototype.normalize.call(null,'INVALID')"]
        let normalizationErrorSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let normalizationError = await SourceValidator.check(normalizationErrorSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(normalizationError.outcome == .uncertain && normalizationError.stage.contains("正文") && normalizationError.detail.contains("RangeError"),
                  "original form-first normalization error remains ordinary content uncertainty without invalidating the source")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,I=Packages.javax.crypto.spec.IvParameterSpec,A=Packages.java.security.AlgorithmParameters;
        var key=Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,key,I(java.strToBytes('abcdef0123456789')));
        var original=c.getParameters(),encoded=original.getEncoded(),copy=A.getInstance('AES');copy.init(encoded,'asn.1');
        var events=[],receiver={toString:function(){events.push('receiver');return 'Ｆixture';}},form={toString:function(){events.push('form');return 'NFKC';}};
        if(String.prototype.normalize.call(receiver,form)!=='Fixture'||events.join(',')!=='form,receiver')throw new Error('normalize 原转换顺序不符');
        var reads=0,name;try{String.prototype.normalize.call({toString:function(){reads++;throw new Error('receiver');}},'INVALID');}catch(e){name=e.name;}
        if(name!=='RangeError'||reads!==0)throw new Error('非法格式提前读取接收者');
        var raw=String.fromCharCode(0xd800,0x78,0xdc00).normalize('NFKC');
        if(raw.length!==3||raw.charCodeAt(0)!==0xd800||raw.charCodeAt(2)!==0xdc00)throw new Error('UTF-16 被修复');
        var s=Packages.java.lang.String('text'),names=[];
        try{s.toString=function(){reads++;return 'wrong';};}catch(e){names.push(e.name);}
        try{s[Symbol.toPrimitive]=function(){reads++;return 'wrong';};}catch(e){names.push(e.name);}
        if(reads!==0||names.join(',')!=='InternalError,InternalError'||''+s!=='text')throw new Error('Java String 转换赋值不符');
        if(!Packages.java.util.Arrays.equals(encoded,original.getEncoded()))throw new Error('参数快照被改写');
        c.init(2,key,copy);''+new Packages.java.lang.String(c.doFinal(Packages.android.util.Base64.decode(result,2)));
        """]
        let normalizationRecoverySource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let normalizationRecovery = await SourceValidator.check(normalizationRecoverySource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(normalizationRecovery.outcome == .samplePassed && normalizationRecovery.observations.count == 5,
                  "original normalization order, raw UTF-16 and Java String assignment errors preserve snapshots and two distinct production chapters")
        fields["ruleContent"] = ["content":"""
        $.cipher@js:var C=Packages.javax.crypto.Cipher,A=Packages.java.util.Arrays,c=C.getInstance('AES/CBC/PKCS5Padding');
        c.init(2,Packages.javax.crypto.spec.SecretKeySpec(java.strToBytes('0123456789abcdef'),'AES'),Packages.javax.crypto.spec.IvParameterSpec(java.strToBytes('abcdef0123456789')));
        var data=Packages.android.util.Base64.decode(result,2),out=A.copyOf(data,c.getOutputSize(data.length)+6);A.fill(out,77);
        var n=c.update(data,0,16,out,3);n+=c.doFinal(data,16,data.length-16,out,3+n);
        ''+new Packages.java.lang.String(A.copyOfRange(out,3,3+n),Packages.java.nio.charset.StandardCharsets.UTF_8);
        """]
        let bufferSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let bufferPassed = await SourceValidator.check(bufferSource, keyword:"加密书",expectedTitle:"加密书",fetch:fetch)
        try check(bufferPassed.outcome == .samplePassed && bufferPassed.observations.count == 5,
                  "Cipher writes update/final into one offset output buffer while decrypting two production chapters")
        let rsaFixture = fixtures["rsa"] as! [String: String]
        let signatureObjects = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/SignatureObjectCases.json"))) as! [[String: Any]]
        let md5Expected = signatureObjects.first { $0["id"] as? String == "md5-production-header" }!["expected"] as! String
        fields["header"] = """
        @js:var ec=source.createSign('SHA256withECDSA').setPrivateKey(java.hexDecodeToByteArray('\(privateHex)'));
        var rsa=source.createSign('MD5withRSA').setPrivateKey(java.hexDecodeToByteArray('\(rsaFixture["privateKey"]!)'));
        JSON.stringify({'X-Fixture-Signature':ec.signHex('自产请求签名'),'X-Fixture-MD5RSA':rsa.signHex('自产请求签名',Packages.java.nio.charset.StandardCharsets.UTF_8)});
        """
        let md5Fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField:"X-Fixture-MD5RSA") == md5Expected,
                      "MD5withRSA request header matches original Hutool/JDK bytes at every stage")
            let verifier = try ScriptRSA("MD5withRSA", signature:true, generateKeys:false)
            try verifier.setKey(ScriptUtilities.unhex(rsaFixture["publicKey"]!), privateKey:false)
            try check(verifier.verify(Data("自产请求签名".utf8),signature:ScriptUtilities.unhex(md5Expected)), "native MD5withRSA verifies the original header")
            return try await fetch(request)
        }
        let md5Source = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let md5Passed = await SourceValidator.check(md5Source,keyword:"加密书",expectedTitle:"加密书",fetch:md5Fetch)
        try check(md5Passed.outcome == .samplePassed && md5Passed.observations.count == 5,
                  "original MD5withRSA signature headers authenticate search/detail/toc and two buffer-decrypted chapters")
        let unwrapScript = """
        var C=Packages.javax.crypto.Cipher,S=Packages.javax.crypto.spec.SecretKeySpec,I=Packages.javax.crypto.spec.IvParameterSpec,B=Packages.java.util.Base64.getDecoder();
        var value=JSON.parse(result),wrapper=C.getInstance('AES/CBC/PKCS5Padding');
        wrapper.init(C.UNWRAP_MODE,S(java.strToBytes('fedcba9876543210'),'AES'),I(java.strToBytes('0000000000000000')));
        var key=wrapper.unwrap(B.decode(value.wrappedKey),'AES',C.SECRET_KEY),body=C.getInstance('AES/CBC/PKCS5Padding');
        body.init(C.DECRYPT_MODE,key,I(java.strToBytes('abcdef0123456789')));
        ''+new Packages.java.lang.String(body.doFinal(B.decode(value.cipher)),Packages.java.nio.charset.StandardCharsets.UTF_8);
        """
        fields["ruleContent"] = ["content":"@js:" + unwrapScript]
        let wrappedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let wrappedPassed = await SourceValidator.check(wrappedSource,keyword:"加密书",expectedTitle:"加密书",fetch:md5Fetch)
        try check(wrappedPassed.outcome == .samplePassed && wrappedPassed.observations.count == 5,
                  "original JDK wrapped key becomes a registered SecretKey and decrypts two signed production chapters")
        fields["ruleContent"] = ["content":"@js:" + unwrapScript.replacingOccurrences(of:"B.decode(value.wrappedKey)",with:"B.decode('AQID')")]
        let malformedWrappedKey = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:md5Fetch)
        try check(malformedWrappedKey.outcome == .uncertain && malformedWrappedKey.stage.contains("正文"),
                  "malformed wrapped key stays uncertain at the content stage")
        fields["ruleContent"] = ["content":"@js:" + unwrapScript.replacingOccurrences(of:"'AES',C.SECRET_KEY",with:"'DSA',C.PUBLIC_KEY")]
        let unsupportedWrappedKey = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:md5Fetch)
        try check(unsupportedWrappedKey.outcome == .compatibility && unsupportedWrappedKey.stage.contains("正文") && unsupportedWrappedKey.detail.contains("DSA"),
                  "unimplemented wrapped key factory stays an engine compatibility gap")
        let rsaUnwrapScript = """
        var C=Packages.javax.crypto.Cipher,F=Packages.java.security.KeyFactory,U=Packages.java.security.spec.X509EncodedKeySpec,I=Packages.javax.crypto.spec.IvParameterSpec,B=Packages.java.util.Base64.getDecoder();
        var value=JSON.parse(result),wrapper=C.getInstance('RSA/ECB/PKCS1Padding');
        var publicKey=F.getInstance('RSA').generatePublic(U(java.hexDecodeToByteArray('\(rsaFixture["publicKey"]!)')));
        wrapper.init(C.UNWRAP_MODE,publicKey);
        var key=wrapper.unwrap(B.decode(value.rsaWrappedKey),'AES',C.SECRET_KEY),body=C.getInstance('AES/CBC/PKCS5Padding');
        body.init(C.DECRYPT_MODE,key,I(java.strToBytes('abcdef0123456789')));
        ''+new Packages.java.lang.String(body.doFinal(B.decode(value.cipher)),Packages.java.nio.charset.StandardCharsets.UTF_8);
        """
        fields["ruleContent"] = ["content":"@js:" + rsaUnwrapScript]
        let rsaWrappedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let rsaWrappedPassed = await SourceValidator.check(rsaWrappedSource,keyword:"加密书",expectedTitle:"加密书",fetch:md5Fetch)
        try check(rsaWrappedPassed.outcome == .samplePassed && rsaWrappedPassed.observations.count == 5,
                  "original JDK private RSA ciphertext unwraps with its registered public key and decrypts two AES chapters")
        fields["ruleContent"] = ["content":"@js:" + rsaUnwrapScript.replacingOccurrences(of:"B.decode(value.rsaWrappedKey)",with:"B.decode('AQID')")]
        let malformedRSAKey = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:md5Fetch)
        try check(malformedRSAKey.outcome == .uncertain && malformedRSAKey.stage.contains("正文"),
                  "malformed RSA wrapped ciphertext stays uncertain at the content stage")
        let oaepUnwrapScript = """
        var C=Packages.javax.crypto.Cipher,F=Packages.java.security.KeyFactory.getInstance('RSA'),U=Packages.java.security.spec.X509EncodedKeySpec,R=Packages.java.security.spec.PKCS8EncodedKeySpec;
        var O=Packages.javax.crypto.spec.OAEPParameterSpec,M=Packages.java.security.spec.MGF1ParameterSpec,P=Packages.javax.crypto.spec.PSource.PSpecified,A=Packages.java.security.AlgorithmParameters,B=Packages.java.util.Base64.getDecoder();
        var value=JSON.parse(result),wrapper=C.getInstance('RSA/ECB/OAEPPadding');
        wrapper.init(C.ENCRYPT_MODE,F.generatePublic(U(B.decode('\(oaepKeys["publicKey"]!)'))),O.DEFAULT);
        var parameters=A.getInstance('OAEP');parameters.init(wrapper.getParameters().getEncoded(),'ASN.1');
        wrapper.init(C.UNWRAP_MODE,F.generatePrivate(R(B.decode('\(oaepKeys["privateKey"]!)'))),parameters);
        var key=wrapper.unwrap(B.decode(value.oaepWrappedKey),'AES',C.SECRET_KEY),body=C.getInstance('AES/CBC/PKCS5Padding');
        body.init(C.DECRYPT_MODE,key,Packages.javax.crypto.spec.IvParameterSpec(java.strToBytes('abcdef0123456789')));
        ''+new Packages.java.lang.String(body.doFinal(B.decode(value.cipher)),Packages.java.nio.charset.StandardCharsets.UTF_8);
        """
        for (custom, script) in [false:oaepUnwrapScript, true:oaepUnwrapScript
            .replacingOccurrences(of:"O.DEFAULT",with:"O('SHA-256','MGF1',M.SHA384,P(B.decode('AAH//g==')))")
            .replacingOccurrences(of:"value.oaepWrappedKey",with:"value.oaepCustomKey")] {
            fields["ruleContent"] = ["content":"@js:" + script]
            let oaepPassed = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",expectedTitle:"加密书",fetch:md5Fetch)
            try check(oaepPassed.outcome == .samplePassed && oaepPassed.observations.count == 5,
                      "original OAEP wrapped key with custom=\(custom) survives read/encode/rebuild/reuse parameters and decrypts two production chapters")
        }
        fields["ruleContent"] = ["content":"@js:" + oaepUnwrapScript.replacingOccurrences(of:"O.DEFAULT",with:"O('SHA-1','MGF1',M.SHA1,P(B.decode('AQID')))")]
        let wrongOAEPLabel = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:md5Fetch)
        try check(wrongOAEPLabel.outcome == .uncertain && wrongOAEPLabel.stage.contains("正文"),
                  "an implemented OAEP algorithm with mismatched label is uncertain data failure, not a compatibility or dead-site diagnosis")
        fields["ruleContent"] = ["content":"@js:try{Packages.javax.crypto.Cipher.getInstance('RSA/ECB/OAEPWithSHA3-256AndMGF1Padding');}catch(e){}'自产回退正文'.repeat(100);"]
        let rsaDigestGap = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:md5Fetch)
        try check(rsaDigestGap.outcome == .compatibility && rsaDigestGap.stage.contains("正文") && rsaDigestGap.detail.contains("SHA3"),
                  "unimplemented OAEP digest cannot be hidden by a fallback body")
        fields["ruleContent"] = ["content":"@js:java.createSymmetricCrypto('AES','0123456789abcdef').getCipher().getProvider()"]
        let cipherUnavailable = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:fetch)
        try check(cipherUnavailable.outcome == .compatibility && cipherUnavailable.stage.contains("正文") && cipherUnavailable.detail.contains("getProvider"),
                  "remaining Cipher provider gap is precise rather than a website diagnosis")
        fields["ruleContent"] = ["content":"@js:try{Packages.javax.crypto.Cipher.getInstance('AES').getProvider();}catch(e){}'自产回退正文'.repeat(100);"]
        let hiddenProvider = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:fetch)
        try check(hiddenProvider.outcome == .compatibility && hiddenProvider.stage.contains("正文") && hiddenProvider.detail.contains("getProvider"),
                  "catching an unavailable provider cannot turn fallback text into a passed source")
        fields["ruleContent"] = ["content":"@js:var p=Packages.java.security.AlgorithmParameters.getInstance('AES');p.init([0,1,2]);p.getEncoded()"]
        let badParameters = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:fetch)
        try check(badParameters.outcome == .uncertain && badParameters.stage.contains("正文"),
                  "malformed parameter data remains uncertain at its actual content stage")
        fields["ruleContent"] = ["content":"@js:Packages.java.io.File"]
        let javaUnavailable = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0],keyword:"加密书",fetch:fetch)
        try check(javaUnavailable.outcome == .compatibility && javaUnavailable.stage.contains("正文") && javaUnavailable.detail.contains("File"), "unknown Java class stays an explicit engine failure at its actual stage")
        fields["ruleContent"] = ["content":"@js:java.createSymmetricCrypto('AES','0123456789abcdef').decryptStr('broken')"]
        let malformed = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let failure = await SourceValidator.check(malformed, keyword:"加密书",fetch:fetch)
        try check(failure.outcome == .uncertain && failure.stage.contains("正文"), "bad ciphertext remains a concrete uncertain content-stage failure")
        fields["ruleContent"] = ["content":"@js:java.createSign('SHA256withECDSA').verify([1],[0,1,2])"]
        let badSignature = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let signatureFailure = await SourceValidator.check(badSignature, keyword:"加密书",fetch:fetch)
        try check(signatureFailure.outcome == .uncertain && signatureFailure.stage.contains("正文"), "malformed signature stays uncertain at the observed content stage")
        fields["ruleContent"] = ["content":"@js:java.createSign('SHA256withECDSA').setCertificate(null)"]
        let unavailable = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let boundary = await SourceValidator.check(unavailable, keyword:"加密书",fetch:fetch)
        try check(boundary.outcome == .compatibility && boundary.stage.contains("正文") && boundary.detail.contains("setCertificate"),
                  "known unavailable Signature object is an explicit engine boundary, never a dead website")
        print("PASS signed production search/detail/toc/two-chapter requests and distinct ciphertext/signature/host failure categories")
    }

    static func signatures() throws {
        _ = try SignatureChecks.run { script, bindings in
            do { return try ScriptRuntime.evaluate(script, bindings: bindings) }
            catch ScriptRuntime.ScriptError.unsupported(let detail) { throw ReaderError.unsupported(detail) }
        }
        print("BEGIN JavaTypesChecks")
        try JavaTypesChecks.run {
            do { return try ScriptRuntime.evaluate($0) }
            catch ScriptRuntime.ScriptError.unsupported(let detail) { throw ReaderError.unsupported(detail) }
        }
        try KeyObjectChecks.run { try ScriptRuntime.evaluate($0) }
        try ClassObjectChecks.run { try ScriptRuntime.evaluate($0) }
        try ProxyObjectChecks.run { try ScriptRuntime.evaluate($0) }
        try BrandObjectChecks.run { try ScriptRuntime.evaluate($0) }
        try StringNormalizationChecks.run { try ScriptRuntime.evaluate($0) }
        print("BEGIN StringCaseChecks")
        try StringCaseChecks.run { try ScriptRuntime.evaluate($0) }
        print("BEGIN StringSpaceChecks")
        try StringSpaceChecks.run { try ScriptRuntime.evaluate($0) }
        print("BEGIN StringArrayChecks")
        try StringArrayChecks.run { try ScriptRuntime.evaluate($0) }
        print("BEGIN StringSplitChecks")
        try StringSplitChecks.run { try ScriptRuntime.evaluate($0) }
        print("BEGIN StringRegexChecks")
        try StringRegexChecks.run { try ScriptRuntime.evaluate($0) }
        try StringRegexChecks.boundaries({ try ScriptRuntime.evaluate($0) }) { ReaderFailure.classify($0) == .engine }
        do {
            _ = try ScriptRuntime.evaluate("'main must not run';", library: "try{for(var i=0;i<129;i++)Packages.java.util.Base64.getDecoder().decode('AA==');}catch(e){}")
            throw NSError(domain: "Java library swallowed native budget", code: 1)
        } catch ReaderError.unsupported { }
        for library in ["try{Packages.javax.crypto.Cipher.getInstance('AES').getProvider();}catch(e){}",
                        "try{java.getVerificationCode('fixture');}catch(e){}",
                        "try{for(var i=0;i<513;i++)java.get('budget-fixture');}catch(e){}"] {
            do {
                _ = try ScriptRuntime.evaluate("throw new Error('main must not run');", library:library)
                throw NSError(domain:"explicit library boundary swallowed",code:1)
            } catch ScriptRuntime.ScriptError.unsupported { }
            catch ReaderInteractionError.unavailable where library == "try{java.getVerificationCode('fixture');}catch(e){}" {
                try check(ReaderFailure.classify(ReaderInteractionError.unavailable) == .engine, "Caught missing verification UI remains an explicit engine boundary before the main script")
            }
        }
        try check(ReaderFailure.classify(ScriptCryptoError.invalid) == .uncertain, "malformed signing key remains uncertain, without invalidating its source")
        print("PASS 54 original ECDSA cases, 6 generated-key signatures, 88 original signature/Charset/MD5RSA, 52 Cipher and 99 AlgorithmParameters object cases, metadata and failure/budget paths through production JS")
    }
}
