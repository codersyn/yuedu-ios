#if JAVA_TYPES_HOST_CHECK
import Foundation
import JavaScriptCore

@main struct JavaTypesHostChecks {
    static func main() throws {
        func evaluate(_ code: String) throws -> Any? {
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
            ScriptJavaTypes.install(in: context) { name in unsupported("Java 类／对象 " + name) }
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
        try StringArrayChecks.run { try evaluate($0) }
        try StringSplitChecks.run { try evaluate($0) }
        try StringRegexChecks.run { try evaluate($0) }
        try StringRegexChecks.boundaries({ try evaluate($0) }) { if case ReaderError.unsupported = $0 { return true }; return false }
        print("PASS native/JSC fixed Android regex 261/state 12/objects 19 and caught budgets")
        print("PASS native/JSC original Android String fastSplit and typed String[]")
        print("PASS native/JSC original String typed char arrays, copy and encoding overloads")
        try JavaAccessChecks.run { try evaluate($0) }
        try JavaTypesChecks.run { try evaluate($0) }
        try KeyObjectChecks.run { try evaluate($0) }
        try ClassObjectChecks.run { try evaluate($0) }
        try ProxyObjectChecks.run { try evaluate($0) }
        try BrandObjectChecks.run { try evaluate($0) }
        try StringNormalizationChecks.run { try evaluate($0) }
        try StringCaseChecks.run { try evaluate($0) }
        try StringSpaceChecks.run { try evaluate($0) }
        print("PASS native/JSC AOSP String whitespace/repeat and exhaustive all-codepoint whitespace")
        print("PASS native/JSC AOSP String comparisons and exhaustive fixed ICU BMP mappings")
        if CommandLine.arguments.count == 2 {
            let fixtures = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath:"Tests/ReaderTests/JavaTypesReferenceCases.json"))) as! [[String:Any]]
            let reciprocal = try fixtures.filter { ($0["id"] as! String).hasPrefix("rsa-oaep-") && ($0["id"] as! String).hasSuffix("-parameters-roundtrip") }.map { item -> [String:Any] in
                let code = item["code"] as! String
                guard let begin = code.range(of:"var a=c.doFinal(S('自产中文 OAEP 正文').getBytes('UTF-8'));"),
                      let decrypt = code.range(of:"c.init(2,pr,params);", range:begin.upperBound..<code.endIndex) else { throw NSError(domain:"OAEP reciprocal fixture shape",code:1) }
                let encodedScript = String(code[..<decrypt.lowerBound]) + "return ''+Packages.java.util.Base64.getEncoder().encodeToString(a);})()"
                let ciphertext = try evaluate(encodedScript) as! String
                let quoted = String(decoding:try JSONSerialization.data(withJSONObject:ciphertext,options:.fragmentsAllowed),as:UTF8.self)
                let decodeScript = String(code[..<begin.lowerBound]) + "c.init(2,pr,params);return ''+S(c.doFinal(B.decode(" + quoted + ")), 'UTF-8');})()"
                return ["id":item["id"]!, "code":decodeScript, "expected":"自产中文 OAEP 正文"]
            }
            guard reciprocal.count == 6 else { throw NSError(domain:"OAEP reciprocal case count",code:1) }
            try JSONSerialization.data(withJSONObject:reciprocal,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[1]),options:.atomic)
        }
        print("PASS native/JSC explicit Java type bridge matches committed original reference cases")
    }
}
#endif
