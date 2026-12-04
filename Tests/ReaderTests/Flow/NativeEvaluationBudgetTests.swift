import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func nativeEvaluationBudgets() throws {
        func boundary(_ body: () throws -> Void) throws {
            do { try body(); throw NSError(domain: "Native evaluation budget was accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        let crypto = ScriptCryptoSession()
        let digest = try crypto.call("createDigest", "[\"SHA-256\",false]")
        _ = try crypto.call("digest.update", "[\(digest),\"shared-\"]")
        for _ in 0..<126 { _ = try crypto.call("digest.getLength", "[\(digest)]") }
        try boundary { _ = try crypto.call("digest.getLength", "[\(digest)]") }
        crypto.beginEvaluation()
        let encoded = try crypto.call("digest.doFinal", "[\(digest),\"message\"]")
        let bytes = try JSONSerialization.jsonObject(with: Data(encoded.utf8)) as! [Int]
        try check(bytes.count == 32 && bytes.allSatisfy { (-128...127).contains($0) },
                  "Persistent digest keeps the real signed byte return")
        let hex = bytes.map { String(format: "%02x", UInt8(truncatingIfNeeded: $0)) }.joined()
        try check(hex == "fb45fb8ed2f77910f197a2c198f34344796ff2dc5953a40551ef2a76fe82e712",
                  "Trusted rule entry preserves the existing digest handle and unfinished message")
        for _ in 0..<127 { _ = try crypto.call("digest.getLength", "[\(digest)]") }
        try boundary { _ = try crypto.call("digest.getLength", "[\(digest)]") }

        let objects = ScriptCryptoSession()
        for expected in 1...32 {
            objects.beginEvaluation()
            let handle = try objects.call("createDigest", "[\"SHA-256\",false]")
            try check(handle == String(expected), "New rule preserves unique existing native handles")
        }
        objects.beginEvaluation()
        try boundary { _ = try objects.call("createDigest", "[\"SHA-256\",false]") }
        try check(objects.call("digest.getLength", "[1]") == "32", "Object quota failure preserves old handles")

        let codecs = ScriptJavaTypesSession()
        for _ in 0..<128 { try check(codecs.call("base64.decode", "[[65,65,61,61],2]") == "[0]", "Real codec output before limit") }
        try boundary { _ = try codecs.call("base64.decode", "[[65,65,61,61],2]") }
        codecs.beginEvaluation()
        for _ in 0..<128 { _ = try codecs.call("base64.decode", "[[65,65,61,61],2]") }
        try boundary { _ = try codecs.call("base64.decode", "[[65,65,61,61],2]") }

        let invalid = String(repeating: " ", count: 1024 * 1024)
        for call in [ScriptCryptoSession().call, ScriptJavaTypesSession().call] {
            for _ in 0..<16 {
                do { _ = try call("invalid", invalid); throw NSError(domain: "Invalid native JSON accepted", code: 1) }
                catch ReaderError.unsupported { throw NSError(domain: "Native payload total rejected too early", code: 1) }
                catch {
                    let failure = error as NSError
                    guard failure.domain == NSCocoaErrorDomain, failure.code == 3840 else { throw error }
                }
            }
            try boundary { _ = try call("invalid", " ") }
        }
        print("PASS trusted native rule budgets preserve message/handles, 128 calls, 16 MiB aggregate and 32 objects; shared runtime integration remains separate")
    }
}
