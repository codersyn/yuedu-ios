import Foundation
import JavaScriptCore

/// Uses the production modules in an isolated realm, never live credentials or book sites.
enum GenericMapChecks {
    private final class Boundary { var error: Error? }

    static func run() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("GenericMapCases.json"))) as! [[String: Any]]
        let profiles = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("GenericMapReaderWrapped.json"))) as! [[String: Any]]
        guard rows.count == 82, profiles.count == rows.count, rows.filter({ $0["implemented"] as? Bool == true }).count == 76 else { throw failure("Map coverage changed") }
        for (row, profile) in zip(rows, profiles) {
            guard row["id"] as? String == profile["id"] as? String else { throw failure("Map profile identity") }
            let id = row["id"] as! String
            let expected = profile["output"] as! [String: Any]
            let (context, boundary) = try realm()
            let kind = quote(row["kind"] as! String)
            context.evaluateScript("var m=__fixtureMap([['username','fixture'],['1','text'],['nil',null]]," + kind + "),other=__fixtureMap([['username','other']]," + kind + ");")
            let value = context.evaluateScript((row["code"] as! String))
            if row["implemented"] as? Bool == false {
                guard case ReaderError.unsupported(let reason)? = boundary.error,
                      reason == "Map 非 String／null／函数值尚未兼容" else { throw failure(id + " lost the explicit type gap") }
                continue
            }
            if let error = boundary.error { throw error }
            if expected["accepted"] as? Bool == false {
                guard let error = context.exception,
                      error.objectForKeyedSubscript("name")?.toString() == expected["name"] as? String else { throw failure(id + " exception name") }
                continue
            }
            guard context.exception == nil, let value else { throw failure(id + " unexpectedly threw") }
            let type = context.evaluateScript("(function(v){return typeof v})")!.call(withArguments: [value])!.toString()
            guard type == expected["type"] as? String else { throw failure(id + " result type") }
            if let expectedValue = expected["value"] {
                let text = String(decoding: try JSONSerialization.data(withJSONObject: expectedValue, options: [.fragmentsAllowed]), as: UTF8.self)
                context.setObject(text, forKeyedSubscript: "expectedJSON" as NSString)
                let original = context.evaluateScript("JSON.stringify(JSON.parse(expectedJSON))")!.toString()
                let actual = context.objectForKeyedSubscript("JSON")!.objectForKeyedSubscript("stringify")!.call(withArguments: [value])!.toString()
                guard actual == original else { throw failure(id + " visible value") }
            }
        }
        print("PASS 76 original wrapped Map inputs, types, key/method precedence and receivers")
        print("UNVERIFIED 6 original Map numeric/Boolean mutations; explicit compatibility failures retained")
        try stringMaps(directory)
        try boundaries()
    }


    private static func boundaries() throws {
        let inputs = [
            ("var m=__fixtureMap([], 'linked-tree');try{for(var i=0;i<65537;i++)m.size();}catch(e){'caught'}", "Map 对象调用超过 65536 次"),
            ("var m=__fixtureMap([], 'linked-tree');try{for(var i=0;i<4097;i++)m.keySet();}catch(e){'caught'}", "Map／集合对象超过 4096 个"),
            ("var a=[];for(var i=0;i<16385;i++)a.push([String(i),null]);try{__fixtureMap(a,'linked-tree')}catch(e){'caught'}", "Map 内容超过容量限制"),
            ("var m=__fixtureMap([['a','b']], 'linked-tree');try{m.put('large','x'.repeat(4194304))}catch(e){'caught'}", "Map 内容超过容量限制"),
            ("var m=__fixtureMap([], 'linked-tree');try{m.put(null,null)}catch(e){if(e.name!=='JavaException')throw e;}try{for(var i=0;i<65537;i++)m.size();}catch(e){'caught'}", "Map 对象调用超过 65536 次")
        ]
        for (code, reason) in inputs {
            let (context, boundary) = try realm()
            context.evaluateScript(code)
            guard case ReaderError.unsupported(let actual)? = boundary.error, actual == reason else { throw failure("Map boundary or catch continuation") }
        }
        print("PASS native Map call/object/entry/UTF-16 limits and ordinary-error continuation")
    }

    private static func stringMaps(_ directory: URL) throws {
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("StringMapCases.json"))) as! [[String: Any]]
        let context = JSContext()!
        let original = String(decoding: try Data(contentsOf: directory.appendingPathComponent("StringMapReaderWrapped.json")), as: UTF8.self)
        context.setObject(original, forKeyedSubscript: "originalJSON" as NSString)
        context.evaluateScript("var originalProfiles=JSON.parse(originalJSON)")
        guard rows.count == 125, context.exception == nil else { throw failure("String Map profile coverage") }
        for (index, row) in rows.enumerated() {
            let expected = context.evaluateScript("originalProfiles[" + String(index) + "].output")!
            guard expected.objectForKeyedSubscript("id")!.toString() == row["id"] as? String else { throw failure("String Map identity") }
            do {
                let actual = try SourceStringMap.pairsJSON(row["text"] as! String) ?? "null"
                guard expected.objectForKeyedSubscript("accepted")!.toBool() else { throw failure("String Map accepted invalid input") }
                context.setObject(actual, forKeyedSubscript: "actualJSON" as NSString)
                let result = context.evaluateScript("JSON.stringify(JSON.parse(actualJSON))")!.toString()
                let frozen = context.evaluateScript("JSON.stringify(originalProfiles[" + String(index) + "].output.pairs||null)")!.toString()
                guard context.exception == nil, result == frozen else { throw failure("String Map " + (row["id"] as! String)) }
            } catch SourceStringMap.ParseError.invalid {
                guard !expected.objectForKeyedSubscript("accepted")!.toBool() else { throw failure("String Map rejected original input") }
            }
        }
        for text in [String(repeating: "x", count: 65537), "{a:" + String(repeating: "[", count: 514) + "0" + String(repeating: "]", count: 514) + "}", "{a:[" + String(repeating: ",", count: 32768) + "]}"] {
            do { _ = try SourceStringMap.pairsJSON(text); throw failure("String Map capacity bypass") }
            catch SourceStringMap.ParseError.tooLarge { }
        }
        guard try SourceStringMap.value(#"{Cookie:'a=b',other:'\ud800'}"#, key: "Cookie") == "a=b" else { throw failure("Unrelated UTF-16 erased selected value") }
        do { _ = try SourceStringMap.value(#"{Cookie:'\ud800'}"#, key: "Cookie"); throw failure("Selected UTF-16 silently repaired") }
        catch SourceStringMap.ParseError.unsupportedUTF16 { }
        print("PASS 125 original configured Gson String map inputs and UTF-16/size/depth/node boundaries")
    }

    private static func realm() throws -> (JSContext, Boundary) {
        let context = JSContext()!, boundary = Boundary()
        let cryptoSession = ScriptCryptoSession(), types = ScriptJavaTypesSession()
        let fail: (Error) -> Void = { [weak context] error in
            if boundary.error == nil { boundary.error = error }
            context?.exception = JSValue(newErrorFromMessage: "Native Map boundary", in: context)
        }
        let crypto: @convention(block) (String, String) -> String = { method, payload in
            do { return try cryptoSession.call(method, payload) } catch { fail(error); return "null" }
        }
        let type: @convention(block) (String, String) -> String = { method, payload in
            do { return try types.call(method, payload) } catch { fail(error); return "null" }
        }
        let utility: @convention(block) (String, String, String) -> String = { method, input, option in
            do { return try ScriptUtilities.call(method, input: input, option: option) } catch { fail(error); return "null" }
        }
        let unsupported: @convention(block) (String) -> Void = { fail(ReaderError.unsupported($0)) }
        context.setObject(crypto, forKeyedSubscript: "__javaCrypto" as NSString)
        context.setObject(type, forKeyedSubscript: "__javaType" as NSString)
        context.setObject(utility, forKeyedSubscript: "__utility" as NSString)
        context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
        ScriptJavaTypes.install(in: context) { unsupported($0) }
        context.evaluateScript("function __bytes(v){Object.defineProperty(v,'__byteArray',{value:true});return v;}")
        let initialize = context.evaluateScript(ScriptMaps.javascript)!
        let wrapper = context.evaluateScript(ScriptJavaTypes.javascript)!
        let factory = initialize.call(withArguments: [wrapper])!
        guard context.exception == nil, boundary.error == nil else { throw failure("Map realm setup") }
        context.setObject(factory, forKeyedSubscript: "__fixtureMap" as NSString)
        return (context, boundary)
    }
    private static func quote(_ text: String) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed]), as: UTF8.self) }
    private static func failure(_ text: String) -> Error { NSError(domain: "GenericMapChecks " + text, code: 1) }
}
