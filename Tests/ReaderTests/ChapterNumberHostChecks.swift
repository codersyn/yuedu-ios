#if CHAPTER_NUMBER_HOST_CHECK
import Foundation
import JavaScriptCore

private func checkChapterNumber(_ value: Bool, _ message: String) throws {
    if !value { throw NSError(domain: "ChapterNumberChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
@main struct ChapterNumberHostChecks {
    static func main() throws {
        try ChapterNumberChecks.run(checkChapterNumber)
        try ChapterNumberChecks.bridge({ code in
            let context = JSContext()!
            var failure: Error?
            let chapter: @convention(block) (String) -> String = { input in
                do {
                    return String(decoding: try JSONSerialization.data(withJSONObject: ReaderChapterNumber.convert(input) ?? "", options: [.fragmentsAllowed]), as: UTF8.self)
                } catch { failure = error; context.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context); return "null" }
            }
            let unsupported: @convention(block) (String) -> Void = { name in
                failure = ReaderError.unsupported(name); context.exception = JSValue(newErrorFromMessage: name, in: context)
            }
            context.setObject(chapter, forKeyedSubscript: "__chapterNumber" as NSString)
            context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
            ScriptStringArrays.install(in: context) { name in unsupported("Java 类／对象 " + name) }
            context.evaluateScript("var java={};function __bytes(value){Object.defineProperty(value,'__byteArray',{value:true});return value;}")
            context.evaluateScript(ScriptJavaTypes.javascript)
            context.evaluateScript(ReaderChapterNumber.javascript)
            let result = context.evaluateScript(code)
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "ChapterNumberBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS error"]) }
            guard let result, !result.isUndefined else { return nil }
            let json = context.objectForKeyedSubscript("JSON")!
            let encoded = json.objectForKeyedSubscript("stringify")!.call(withArguments: [result])!
            if let failure { throw failure }
            if let error = context.exception { throw NSError(domain: "ChapterNumberResult", code: 1, userInfo: [NSLocalizedDescriptionKey: error.toString() ?? "Unknown JS error"]) }
            return json.objectForKeyedSubscript("parse")!.call(withArguments: [encoded])?.toObject()
        }, check: checkChapterNumber)
    }
}
#endif
