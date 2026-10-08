#if STRING_REGEX_HOST_CHECK
import Foundation
import JavaScriptCore

@main
struct StringRegexHostChecks {
    static func main() throws {
        let evaluate: (String) throws -> Any? = { code in
            let context = JSContext()!
            var boundary: String?
            let unsupported: @convention(block) (String) -> Void = { [weak context] text in
                boundary = text
                if let context { context.exception = JSValue(newErrorFromMessage: text, in: context) }
            }
            context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
            ScriptJavaTypes.install(in: context) { unsupported($0) }
            context.evaluateScript("function __bytes(v){Object.defineProperty(v,'__byteArray',{value:true});return v;}")
            context.evaluateScript(ScriptJavaTypes.javascript)
            if let error = context.exception { throw NSError(domain: "Regex bootstrap: " + error.toString(), code: 1) }
            let value = context.evaluateScript(code)
            if let boundary { throw NSError(domain: "Regex engine boundary: " + boundary, code: 1) }
            if let error = context.exception { throw NSError(domain: "Regex JS: " + error.toString(), code: 1) }
            return value?.toObject()
        }
        try StringRegexChecks.run(evaluate)
        try StringSplitChecks.run(evaluate)
        try StringRegexChecks.boundaries(evaluate) { ($0 as NSError).domain.hasPrefix("Regex engine boundary: ") }
        print("PASS native/JSC fixed Android regex 261, state 12, objects 19, fastSplit 154 and caught budgets")
    }
}
#endif
