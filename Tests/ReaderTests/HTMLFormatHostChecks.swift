#if HTML_FORMAT_HOST_CHECK
import Foundation
import JavaScriptCore

private func checkHTMLFormat(_ value: Bool, _ message: String) throws {
    if !value { throw NSError(domain: "HTMLFormatChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
@main struct HTMLFormatHostChecks {
    static func main() throws {
        try HTMLFormatChecks.run(checkHTMLFormat)
        try HTMLFormatChecks.bridge({ code in
            let context = JSContext()!
            var failure: Error?
            let format: @convention(block) (String) -> String = { input in
                do {
                    return String(decoding: try JSONSerialization.data(withJSONObject: ReaderHTMLFormat.convert(input), options: [.fragmentsAllowed]), as: UTF8.self)
                } catch { failure = error; context.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context); return "null" }
            }
            let unsupported: @convention(block) (String) -> Void = { name in
                failure = ReaderError.unsupported(name); context.exception = JSValue(newErrorFromMessage: name, in: context)
            }
            context.setObject(format, forKeyedSubscript: "__htmlFormat" as NSString)
            context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
            ScriptStringArrays.install(in: context) { name in unsupported("Java 类／对象 " + name) }
            context.evaluateScript("var java={};function __bytes(value){Object.defineProperty(value,'__byteArray',{value:true});return value;}")
            context.evaluateScript(ScriptJavaTypes.javascript)
            context.evaluateScript(ReaderHTMLFormat.javascript)
            let result = context.evaluateScript(code)
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "HTMLFormatBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS error"]) }
            guard let result, !result.isUndefined else { return nil }
            let json = context.objectForKeyedSubscript("JSON")!
            let encoded = json.objectForKeyedSubscript("stringify")!.call(withArguments: [result])!
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "HTMLFormatResult", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS error"]) }
            return json.objectForKeyedSubscript("parse")!.call(withArguments: [encoded])?.toObject()
        }, check: checkHTMLFormat)
    }
}
#endif
