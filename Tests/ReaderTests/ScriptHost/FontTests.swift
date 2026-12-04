import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func fontRules() async throws {
        try FontChecks.run { value, message in try check(value, message) }
        try FontBridgeChecks.run({ code, bindings in try ScriptRuntime.evaluate(code, bindings: bindings) }, check: { value, message in try check(value, message) })
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("FontCases.json"))) as! [[String:Any]]
        let fonts = Dictionary(uniqueKeysWithValues:cases.map { ($0["id"] as! String,Data(base64Encoded:$0["font"] as! String)!) })
        let rhino = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("FontRhinoCases.json"))) as! [[String:Any]]
        for row in rhino where row["gap"] as? Bool == true {
            do { _ = try ScriptRuntime.evaluate("var font=java.queryTTF(data);" + (row["code"] as! String),bindings:["data":fonts["cmap-0-loca-0"]!.base64EncodedString()]); throw NSError(domain:"unverified font Map silently accepted",code:1) }
            catch let error { try check(ReaderFailure.classify(error) == .engine,"Original dynamic Map gap is explicit engine evidence") }
        }
        let base = URL(string:"https://font-flow.invalid")!
        let errorAddress = base.absoluteString + #"/error.ttf,{"method":"POST","body":"kind=error","headers":{"X-Font":"explicit"}}"#
        let correctAddress = base.absoluteString + "/correct.ttf"
        let bodyRule = #"$.body@js:var error=source.queryTTF("# + String(decoding:try JSONSerialization.data(withJSONObject:errorAddress,options:.fragmentsAllowed),as:UTF8.self) + "),correct=source.queryTTF('" + correctAddress + #"');var outline=error.getGlyfByUnicode(0xe001),point=correct.glyphToUnicode.get(outline);if(typeof outline!=='object'||outline.length()!==19||String(outline.substring(0,3))!=='0,0'||typeof point!=='object'||point.intValue()!==65||error.unicodeToGlyphId.get(Packages.java.lang.Integer(0xe001)).intValue()!==1)throw new Error('Font Java object behavior differs');source.replaceFont(result,error,correct,false).concat('')"#
        let fields:[String:Any] = [
            "bookSourceUrl":base.absoluteString,"bookSourceName":"字体全链路夹具","header":"{'X-Source':'fixture'}","concurrentRate":"1/1",
            "searchUrl":"/search?q={{key}}",
            "ruleSearch":["bookList":"$.books","name":"$.name","author":"$.author","bookUrl":"$.url"],
            "ruleBookInfo":["name":"$.name","author":"$.author","tocUrl":"$.toc"],
            "ruleToc":["chapterList":"$.chapters","chapterName":"$.name","chapterUrl":"$.url"],
            "ruleContent":["content":bodyRule]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let fetch:BookReader.Fetch = { request in
            let object:[String:Any]
            switch request.url!.path {
            case "/search":object=["books":[["name":"字体测试书","author":"作者","url":"/book"]]]
            case "/book":object=["name":"字体测试书","author":"作者","toc":"/toc"]
            case "/toc":object=["chapters":[["name":"第一章","url":"/read/1"],["name":"第二章","url":"/read/2"]]]
            case "/read/1":object=["body":String(repeating:"\u{e001} 第一章解码正文。",count:30)]
            case "/read/2":object=["body":String(repeating:"\u{e001}B 第二章不同解码正文。",count:30)]
            default:throw ReaderError.invalidURL
            }
            return ReaderPage(html:String(decoding:try JSONSerialization.data(withJSONObject:object),as:UTF8.self),url:request.url!)
        }
        var downloads = 0
        let bytes: (URLRequest,TimeInterval)throws->Data = { request, timeout in
            downloads += 1
            try check(request.value(forHTTPHeaderField:"X-Source") == "fixture" && timeout > 0 && timeout <= 15,"Font download retains source headers and network time bound")
            if request.url!.path == "/error.ttf" {
                try check(request.httpMethod == "POST" && String(data:request.httpBody!,encoding:.utf8) == "kind=error" && request.value(forHTTPHeaderField:"X-Font") == "explicit","Original binary font keeps its POST body and explicit options")
                return fonts["cmap-4-loca-0"]!
            }
            try check(request.url!.path == "/correct.ttf" && request.httpMethod == "GET","Correct font uses binary GET")
            return fonts["cmap-0-loca-0"]!
        }
        let report = await SourceValidator.check(source,keyword:"字体测试书",fetch:fetch,hostBytes:bytes)
        try check(report.outcome == .samplePassed && downloads == 2,"Source-session cached binary fonts decode two distinct chapters after identity verification")
        let reader = BookReader(source:source,hostBytes:bytes,fetch:fetch)
        let book = try await reader.search("字体测试书"), chapters = try await reader.chapters(book[0])
        let content = try await reader.content(chapters[0])
        try check(content == String(repeating:"A 第一章解码正文。",count:30),"Exact readable content comes from original glyph equivalence")
        print("PASS production binary font POST/options, shared source cache, identity/two-chapter checking and exact decoded content")
        let boxed = try ScriptRuntime.evaluate("java.queryTTF(Packages.java.lang.String(data)).getGlyfByUnicode(65).length()", bindings: ["data": fonts["cmap-0-loca-0"]!.base64EncodedString()])
        try check(boxed as? Int == 19, "Boxed Java String font input reaches the actual binary parser")
        let binary = try ScriptRuntime.evaluate("var bytes=Packages.java.util.Base64.getDecoder().decode(data);java.queryTTF(bytes).unicodeToGlyphId.get(Packages.java.lang.Integer(65)).intValue()", bindings: ["data": fonts["cmap-0-loca-0"]!.base64EncodedString()])
        try check(binary as? Int == 1, "Actual Java decoded byte[] reaches the font parser and boxed Map result")
        for script in [
            #"try{java.queryTTF(data).unicodeToGlyphId.put(65,3);}catch(e){}'cannot hide Map gap';"#
        ] {
            do { _ = try ScriptRuntime.evaluate(script, bindings: ["data": fonts["cmap-0-loca-0"]!.base64EncodedString()]); throw NSError(domain: "Font object boundary hidden", code: 1) }
            catch let error { try check(ReaderFailure.classify(error) == .engine, "Caught font Map/reflection gaps remain engine evidence") }
        }
        for (script, expected) in [
            (#"try{java.queryTTF(data).getGlyfByUnicode(65).getClass();}catch(e){}'cannot hide reflection gap';"#, "cannot hide reflection gap"),
            (#"try{java.queryTTF(data).glyphToUnicode.get('0,0|10,-20|-300,400').getClass();}catch(e){}'cannot hide Integer reflection gap';"#, "cannot hide Integer reflection gap")
        ] {
            let value = try ScriptRuntime.evaluate(script, bindings: ["data": fonts["cmap-0-loca-0"]!.base64EncodedString()])
            try check(value as? String == expected, "Original reader protected Class return from real font String and Integer objects")
        }
        print("PASS production boxed font inputs/results, actual decoded byte arrays and preserved caught object boundaries")
        let broken = await SourceValidator.check(source,keyword:"字体测试书",fetch:fetch,hostBytes:{_,_ in Data("<html>blocked</html>".utf8)})
        try check(broken.outcome == .uncertain && broken.stage == "正文第 1 章", "A non-font response is data uncertainty, not proven invalid source")
        var caughtFields = fields
        caughtFields["ruleContent"] = ["content":"$.body@js:try{java.queryTTF('https://font-flow.invalid/bad');}catch(e){}result;"]
        let caughtSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:caughtFields)).sources[0]
        let oversized = await SourceValidator.check(caughtSource,keyword:"字体测试书",fetch:fetch,hostBytes:{_,_ in Data(repeating:0,count:ReaderFont.maximumBytes+1)})
        try check(oversized.outcome == .compatibility && oversized.stage == "正文第 1 章","Caught binary font response budget cannot become a passed website")
        print("PASS font response damage and caught binary budgets retain exact stage and separate failure evidence")
    }
}
