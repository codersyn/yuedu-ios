#if CRYPTO_HOST_CHECK
import Foundation
import JavaScriptCore

// The host check isolates production crypto code from SwiftSoup and the complete reader runtime.
// Its request scaffold supports only the UTF-8 inputs used by these signing fixtures.
enum ReaderError: Error { case unsupported(String), configuration(String), encoding }
enum ReaderRequest {
    static func encoding(_ name: String) throws -> String.Encoding {
        guard ["utf-8", "utf8"].contains(name.lowercased()) else { throw ReaderError.unsupported("Host fixture charset") }
        return .utf8
    }
    static func encoded(_ text: String, charset: String) throws -> Data {
        _ = try encoding(charset); return Data(text.utf8)
    }
    static func decoded(_ data: Data, charset: String) throws -> String? {
        String(data: data, encoding: try encoding(charset))
    }
}

@main struct CryptoHostChecks {
    static func main() throws {
        let output = try SignatureChecks.run { script, bindings in
            let context = JSContext()!
            let session = ScriptCryptoSession()
            var nativeError: Error?
            func fail(_ error: Error) {
                if nativeError == nil { nativeError = error }
                context.exception = JSValue(newErrorFromMessage: "Native crypto failure", in: context)
            }
            let crypto: @convention(block) (String, String) -> String = { method, payload in
                do { return try session.call(method, payload) }
                catch { fail(error); return "null" }
            }
            let unhex: @convention(block) (String) -> [Int] = { text in
                do { return try ScriptCryptoSession.signed(ScriptUtilities.unhex(text)) }
                catch { fail(error); return [] }
            }
            context.setObject(crypto, forKeyedSubscript: "__crypto" as NSString)
            context.setObject(unhex, forKeyedSubscript: "__unhex" as NSString)
            context.evaluateScript("var java={hexDecodeToByteArray:function(s){return __bytes(__unhex(s));}};function __bytes(v){Object.defineProperty(v,'__byteArray',{value:true});return v;}")
            context.evaluateScript(ScriptCryptoSession.javascript)
            context.evaluateScript("var source=Object.create(java);")
            for (name, value) in bindings where name != "source" { context.setObject(value, forKeyedSubscript: name as NSString) }
            let result = context.evaluateScript(script)
            if let error = nativeError { throw error }
            if let error = context.exception { throw NSError(domain: "JSC signature check: " + error.toString(), code: 1) }
            return result?.toObject()
        }
        try JSONSerialization.data(withJSONObject: output).write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
        print("PASS native/JSC crypto bridge: 54 original ECDSA cases, 6 generated-key cases, key metadata and failure/budget paths")
    }
}
#endif
