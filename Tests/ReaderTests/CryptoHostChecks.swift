#if CRYPTO_HOST_CHECK || JAVA_TYPES_HOST_CHECK
import Foundation
import JavaScriptCore

// The host check isolates production crypto code from SwiftSoup and the complete reader runtime.
// Its request scaffold supports only the UTF-8 / ASCII inputs used by host fixtures.
enum ReaderError: Error { case unsupported(String), configuration(String), encoding }
enum ReaderRequest {
    static func encoding(_ name: String) throws -> String.Encoding {
        switch name.lowercased() {
        case "utf-8", "utf8": return .utf8
        case "us-ascii", "ascii": return .ascii
        default: throw ReaderError.unsupported("Host fixture charset")
        }
    }
    static func encoded(_ text: String, charset: String) throws -> Data {
        if try encoding(charset) == .ascii { return Data(text.utf16.map { $0 <= 127 ? UInt8($0) : 63 }) }
        return Data(text.utf8)
    }
    static func decoded(_ data: Data, charset: String) throws -> String? {
        if try encoding(charset) == .ascii { return String(decoding: data.map { $0 <= 127 ? $0 : 63 }, as: UTF8.self) }
        return String(data: data, encoding: .utf8)
    }
}

#if CRYPTO_HOST_CHECK
@main struct CryptoHostChecks {
    static func main() throws {
        let output = try SignatureChecks.run { script, bindings in
            let context = JSContext()!
            let session = ScriptCryptoSession()
            let typeSession = ScriptJavaTypesSession()
            var nativeError: Error?
            var boundaryError: Error?
            func fail(_ error: Error) {
                if !(error is ScriptCryptoError), boundaryError == nil { boundaryError = error }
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
            let javaCrypto: @convention(block) (String, String) -> String = { method, payload in
                do { return try session.call(method, payload) }
                catch let error as ScriptCryptoError { return String(decoding: try! JSONSerialization.data(withJSONObject: ["__javaException": error.localizedDescription]), as: UTF8.self) }
                catch { fail(error); return "null" }
            }
            let javaType: @convention(block) (String, String) -> String = { method, payload in
                do { return try typeSession.call(method, payload) }
                catch { fail(error); return "null" }
            }
            let utility: @convention(block) (String, String, String) -> String = { method, input, option in
                do { return try ScriptUtilities.call(method, input: input, option: option) }
                catch { fail(error); return "null" }
            }
            let unsupported: @convention(block) (String) -> Void = { name in fail(ReaderError.unsupported(name)) }
            context.setObject(javaCrypto, forKeyedSubscript: "__javaCrypto" as NSString)
            context.setObject(javaType, forKeyedSubscript: "__javaType" as NSString)
            context.setObject(utility, forKeyedSubscript: "__utility" as NSString)
            context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
            context.setObject(unhex, forKeyedSubscript: "__unhex" as NSString)
            context.evaluateScript("var java={hexDecodeToByteArray:function(s){return __bytes(__unhex(s));}};function __bytes(v){Object.defineProperty(v,'__byteArray',{value:true});return v;}")
            context.evaluateScript(ScriptCryptoSession.javascript)
            context.evaluateScript(ScriptJavaTypes.javascript)
            context.evaluateScript("var source=Object.create(java);")
            for (name, value) in bindings where name != "source" { context.setObject(value, forKeyedSubscript: name as NSString) }
            let result = context.evaluateScript(script)
            if let error = boundaryError { throw error }
            if let error = context.exception {
                if let nativeError { throw nativeError }
                throw NSError(domain: "JSC signature check: " + error.toString(), code: 1)
            }
            return result?.toObject()
        }
        try JSONSerialization.data(withJSONObject: output).write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
        print("PASS native/JSC crypto bridge: 54 original ECDSA cases, 6 generated-key cases, 19 original signature-object cases and failure/budget paths")
    }
}
#endif
#endif
