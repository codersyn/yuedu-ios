#if FONT_HOST_CHECK
import Foundation
import JavaScriptCore
enum ReaderRequest {
    static func encoding(_ name: String) throws -> String.Encoding { try ReaderCharset.encoding(name) }
    static func encoded(_ text: String, charset: String) throws -> Data { try ReaderCharset.encoded(text, charset: charset) }
}
@main struct FontHostChecks {
    static func main() throws {
        try FontChecks.run { value, message in
            if !value { throw NSError(domain: "FontChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        try FontBridgeChecks.run({ code, bindings in
            let context = JSContext()!, host = ScriptFontHost(cache: ReaderFontCache())
            var failure: Error?
            for (key, value) in bindings { context.setObject(value, forKeyedSubscript: key as NSString) }
            let native: @convention(block) (String, String, String) -> String = { method, payload, text in
                do { return try host.call(method, payload: payload, text: text) { _ in throw ReaderError.unsupported("No network in font host check") } }
                catch { failure = error; context.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context); return "null" }
            }
            context.setObject(native, forKeyedSubscript: "__font" as NSString)
            ScriptStringArrays.install(in: context) { name in
                failure = ReaderError.unsupported(name)
                context.exception = JSValue(newErrorFromMessage: name, in: context)
            }
            context.evaluateScript("var java={};function __unsupported(s){throw new Error(s);}function __bytes(value){Object.defineProperty(value,'__byteArray',{value:true});return value;}")
            context.evaluateScript(ScriptJavaTypes.javascript)
            context.evaluateScript(ScriptFontHost.javascript)
            let result = context.evaluateScript(code)
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "FontBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS exception"]) }
            guard let result, !result.isUndefined else { return nil }
            let json = context.objectForKeyedSubscript("JSON")!
            let encoded = json.objectForKeyedSubscript("stringify")!.call(withArguments: [result])!
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "FontResult", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS exception"]) }
            return json.objectForKeyedSubscript("parse")!.call(withArguments: [encoded])?.toObject()
        }, check: { value, message in
            if !value { throw NSError(domain: "FontBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        })
    }
}
#endif
