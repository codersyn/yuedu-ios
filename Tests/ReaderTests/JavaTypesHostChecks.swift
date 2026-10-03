#if JAVA_TYPES_HOST_CHECK
import Foundation
import JavaScriptCore

@main struct JavaTypesHostChecks {
    static func main() throws {
        try JavaTypesChecks.run { code in
            let context = JSContext()!
            let cryptoSession = ScriptCryptoSession(), typeSession = ScriptJavaTypesSession()
            var nativeError: Error?
            func fail(_ error: Error) {
                if nativeError == nil { nativeError = error }
                context.exception = JSValue(newErrorFromMessage: "Native Java type failure", in: context)
            }
            func exception(_ error: Error) -> String {
                String(decoding: try! JSONSerialization.data(withJSONObject: ["__javaException": error.localizedDescription]), as: UTF8.self)
            }
            let crypto: @convention(block) (String, String) -> String = { method, payload in
                do { return try cryptoSession.call(method, payload) }
                catch let error as ScriptCryptoError { return exception(error) }
                catch { fail(error); return "null" }
            }
            let type: @convention(block) (String, String) -> String = { method, payload in
                do { return try typeSession.call(method, payload) }
                catch let error as ScriptCodecs.DecodingError { return exception(error) }
                catch { fail(error); return "null" }
            }
            let utility: @convention(block) (String, String, String) -> String = { method, input, option in
                do { return try ScriptUtilities.call(method, input: input, option: option) }
                catch { fail(error); return "null" }
            }
            let unsupported: @convention(block) (String) -> Void = { name in fail(ReaderError.unsupported(name)) }
            context.setObject(crypto, forKeyedSubscript: "__javaCrypto" as NSString)
            context.setObject(type, forKeyedSubscript: "__javaType" as NSString)
            context.setObject(utility, forKeyedSubscript: "__utility" as NSString)
            context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
            context.evaluateScript("function __bytes(v){Object.defineProperty(v,'__byteArray',{value:true});return v;}")
            context.evaluateScript(ScriptJavaTypes.javascript)
            let value = context.evaluateScript(code)
            if let error = nativeError { throw error }
            if let error = context.exception { throw NSError(domain: "JSC Java types: " + error.toString(), code: 1) }
            guard let value, !value.isUndefined, !value.isNull else { return nil }
            let json = context.objectForKeyedSubscript("JSON")!
            let encoded = json.objectForKeyedSubscript("stringify")!.call(withArguments: [value])!
            if let error = nativeError { throw error }
            if let error = context.exception { throw NSError(domain: "JSC Java JSON conversion: " + error.toString(), code: 1) }
            return json.objectForKeyedSubscript("parse")!.call(withArguments: [encoded])?.toObject()
        }
        print("PASS native/JSC explicit Java type bridge matches committed original reference cases")
    }
}
#endif
