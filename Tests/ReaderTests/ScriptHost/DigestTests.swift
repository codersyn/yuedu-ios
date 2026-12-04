import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func digests() throws {
        let vectors = [
            ("MD5", "900150983cd24fb0d6963f7d28e17f72", "750c783e6ab0b503eaa86e310a5db738"),
            ("SHA1", "a9993e364706816aba3e25717850c26c9cd0d89d", "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79"),
            ("SHA224", "23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7", "a30e01098bc6dbbf45690f3a7e9e6d0f8bbea2a39e6148008fd05e44"),
            ("SHA256", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"),
            ("SHA384", "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7", "af45d2e376484031617f78d2b58a6b1b9c7ef464f5a01b47e42ec3736322445e8e2240ca5e69e2c78b3239ecfab21649"),
            ("SHA512", "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f", "164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737")
        ]
        for (algorithm, digest, mac) in vectors {
            try check(ScriptDigests.call("digestHex", text: "abc", options: [algorithm]) == digest, "known \(algorithm) digest")
            try check(ScriptDigests.call("HMacHex", text: "what do ya want for nothing?", options: ["Hmac" + algorithm, "Jefe"]) == mac, "published \(algorithm) HMAC vector")
        }
        let value = try ScriptRuntime.evaluate("[java.digestHex('abc','SHA-256'),source.digestBase64Str('abc','SHA256'),java.HMacHex('what do ya want for nothing?','HmacSHA256','Jefe'),java.HMacBase64('what do ya want for nothing?','HmacSHA256','Jefe')]", bindings: ["source": ["bookSourceUrl": "https://fixture.invalid"]]) as! [String]
        try check(value[0] == vectors[3].1 && value[1] == "ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=" && value[2] == vectors[3].2,
                  "native digest/HMAC signatures and inherited source helpers")
        try check(Data(base64Encoded: value[3]) == ScriptUtilities.unhex(vectors[3].2), "HMAC Base64 is unwrapped and preserves digest bytes")
        for code in ["java.digestHex('x','SHA3-256')", "java.HMacHex('x','SM3','key')", "java.createSymmetricCrypto('SM4','key')", "source.createSign('SHA256withDSA')"] {
            do { _ = try ScriptRuntime.evaluate(code, bindings: ["source": ["bookSourceUrl": "https://fixture.invalid"]]); throw NSError(domain: "missing crypto host silently accepted", code: 1) }
            catch ReaderError.unsupported { }
            catch ScriptRuntime.ScriptError.unsupported { }
        }
        do { _ = try ScriptRuntime.evaluate("java.HMacHex('x','HmacSHA256','')"); throw NSError(domain: "empty HMAC key accepted", code: 1) }
        catch ReaderError.configuration { }
        do { _ = try ScriptRuntime.evaluate("java.digestHex('x')"); throw NSError(domain: "missing digest algorithm accepted", code: 1) }
        catch ScriptRuntime.ScriptError.failed { }
        try check(ScriptCapabilities.extensionSupported.isDisjoint(with: ScriptCapabilities.extensionUnavailable)
            && ScriptCapabilities.javaSupported.isDisjoint(with: ScriptCapabilities.unavailable["java"]!), "implemented crypto names never retain stale unsupported declarations")
        print("PASS digest/HMAC vectors, original signatures, algorithm and known host boundaries")
    }

    static func digestFlow() async throws {
        let fields: [String: Any] = [
            "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "自产签名链路",
            "header": "@js:JSON.stringify({'X-Test':java.HMacHex('what do ya want for nothing?','HmacSHA256','Jefe')})",
            "searchUrl": "/search?q={{key}}", "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "$.body"]
        ]
        let record = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-Test") == "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843", "dynamic source signing is identical in every reading stage")
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value = ["books": [["name":"签名书", "author":"自产作者", "url":"/book"]]]
            case "/book": value = ["name":"签名书", "author":"自产作者", "toc":"/toc"]
            case "/toc": value = ["chapters": [["name":"第一章", "url":"/c1"], ["name":"第二章", "url":"/c2"]]]
            default: value = ["body": String(repeating: "签名正文" + request.url!.lastPathComponent, count: 25)]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let report = await SourceValidator.check(record, keyword: "签名书", expectedTitle: "签名书", fetch: fetch)
        try check(report.outcome == .samplePassed, "signed source passes production identity/toc/two-chapter verification")
        var unsupported = fields
        unsupported["searchUrl"] = "@js:java.createSymmetricCrypto('SM4','key')"
        let bad = try SourcePack.decode(JSONSerialization.data(withJSONObject: unsupported)).sources[0]
        let failure = await SourceValidator.check(bad, keyword: "书", fetch: { _ in throw NSError(domain: "missing crypto requested website", code: 1) })
        try check(failure.outcome == .compatibility && failure.stage == "搜索" && failure.detail.contains("SM4"),
                  "actually invoked known crypto gap is distinguished from a website failure")
        print("PASS signed production reading flow and precise crypto gap classification")
    }
}
