#if URL_HOST_CHECK
import Foundation
import JavaScriptCore

private func checkURL(_ value: Bool, _ message: String) throws {
    if !value { throw NSError(domain: "URLChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
@main struct URLHostChecks {
    static func main() throws {
        try URLChecks.run(checkURL)
        try URLChecks.bridge({ code in
            let context = JSContext()!
            var failure: Error?
            let parse: @convention(block) (String, String) -> String = { input, base in
                do {
                    let value = try ReaderSourceURL.convert(input, base: base.isEmpty ? nil : base)
                    let data: [String: Any] = ["host": value.host, "origin": value.origin, "pathname": value.pathname, "parameters": value.parameters ?? (NSNull() as Any)]
                    return String(decoding: try JSONSerialization.data(withJSONObject: data), as: UTF8.self)
                } catch let error as ReaderSourceURL.ParseError {
                    return String(decoding: try! JSONSerialization.data(withJSONObject: ["__javaException": error.localizedDescription]), as: UTF8.self)
                } catch { failure = error; context.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context); return "null" }
            }
            let unsupported: @convention(block) (String) -> Void = { name in
                failure = ReaderError.unsupported(name); context.exception = JSValue(newErrorFromMessage: name, in: context)
            }
            context.setObject(parse, forKeyedSubscript: "__sourceURL" as NSString)
            context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
            ScriptJavaTypes.install(in: context) { name in unsupported("Java 类／对象 " + name) }
            context.evaluateScript("var java={};function __bytes(value){Object.defineProperty(value,'__byteArray',{value:true});return value;}")
            let javaObjectWrapper = context.evaluateScript(ScriptJavaTypes.javascript)!
            context.evaluateScript(ReaderSourceURL.javascript)!.call(withArguments: [javaObjectWrapper])
            let result = context.evaluateScript(code)
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "URLBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS error"]) }
            guard let result, !result.isUndefined else { return nil }
            let json = context.objectForKeyedSubscript("JSON")!
            let encoded = json.objectForKeyedSubscript("stringify")!.call(withArguments: [result])!
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "URLResult", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS error"]) }
            return json.objectForKeyedSubscript("parse")!.call(withArguments: [encoded])?.toObject()
        }, check: checkURL)
    }
}
#endif
