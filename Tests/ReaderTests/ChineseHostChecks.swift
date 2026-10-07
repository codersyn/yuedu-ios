#if CHINESE_HOST_CHECK
import Foundation
import JavaScriptCore

private func checkChinese(_ value: Bool, _ message: String) throws {
    if !value { throw NSError(domain: "ChineseChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
@main struct ChineseHostChecks {
    static func main() throws {
        if CommandLine.arguments.dropFirst().first == "--missing-resources" {
            do { _ = try ReaderChinese.convert("s2t", "龙"); throw NSError(domain: "Missing Chinese resource silently accepted", code: 1) }
            catch ReaderError.unsupported { print("PASS missing bundled dictionary preserves an engine error without system fallback") }
            return
        }
        try ChineseChecks.run(checkChinese)
        try ChineseChecks.bridge({ code in
            let context = JSContext()!
            var failure: Error?
            let format: @convention(block) (String, String) -> String = { method, input in
                do {
                    return String(decoding: try JSONSerialization.data(withJSONObject: ReaderChinese.convert(method, input), options: [.fragmentsAllowed]), as: UTF8.self)
                } catch { failure = error; context.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context); return "null" }
            }
            let unsupported: @convention(block) (String) -> Void = { name in
                failure = ReaderError.unsupported(name); context.exception = JSValue(newErrorFromMessage: name, in: context)
            }
            context.setObject(format, forKeyedSubscript: "__chinese" as NSString)
            context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
            ScriptStringArrays.install(in: context) { name in unsupported("Java 类／对象 " + name) }
            context.evaluateScript("var java={};function __bytes(value){Object.defineProperty(value,'__byteArray',{value:true});return value;}")
            context.evaluateScript(ScriptJavaTypes.javascript)
            context.evaluateScript(ReaderChinese.javascript)
            let result = context.evaluateScript(code)
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "ChineseBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS error"]) }
            guard let result, !result.isUndefined else { return nil }
            let json = context.objectForKeyedSubscript("JSON")!
            let encoded = json.objectForKeyedSubscript("stringify")!.call(withArguments: [result])!
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "ChineseResult", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS error"]) }
            return json.objectForKeyedSubscript("parse")!.call(withArguments: [encoded])?.toObject()
        }, check: checkChinese)
    }
}
#endif
