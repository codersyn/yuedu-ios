import Foundation

extension ReaderTests {
    static func listScripts() async throws {
        let base = URL(string: "https://fixture.invalid/base/")!
        let html = #"<h1 itemprop="name">夹具书</h1><span itemprop="author">作者</span><a href="/one">甲</a><a href="/two">乙</a>"#
        let root = try HTMLRules.document(html, base: base)
        let references = try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:"Tests/ReaderTests/ListScriptReferenceCases.json"))) as! [[String:Any]]
        try check(references.count == 9, "fixed original list/Jsoup coverage")
        for row in references.prefix(6) {
            let output = try HTMLRules.evaluate(row["code"] as! String,result:html,root:root,context:RuleContext()) as? String
            try check(output == row["expected"] as? String, "original wrapper/Jsoup result " + (row["id"] as! String))
        }
        let nodes = try ReaderRules.nodes("a<js>var list=result.toArray();list.map(function(e){return {name:e.text(),url:e.attr('href')};})</js>", in: .html(root), context: RuleContext())
        try check(nodes.count == 2 && ReaderRules.string("name", in:nodes[0], context:RuleContext()) == "甲"
                  && ReaderRules.string("url", in:nodes[1], context:RuleContext()) == "/two", "HTML elements reach script and return JSON book records")
        let chained = try ReaderRules.nodes("a<js>({items:result.toArray().map(function(e){return {name:e.text()};})})</js>$.items[*]", in:.html(root),context:RuleContext())
        try check(chained.count == 2, "HTML list prefix also survives a following JSON extraction")
        let json = try ReaderRules.document(#"{"items":[{"novelid":"7"},{"novelid":"8"}]}"#,base:base)
        let jsonList = try ReaderRules.nodes("$.items[*]<js>result.toArray().map(function(e){return {id:e.novelid};})</js>",in:json,context:RuleContext())
        try check(jsonList.count == 2 && ReaderRules.string("id",in:jsonList[1],context:RuleContext()) == "8", "JSON list prefix retains native-list toArray and object fields")
        try check(ScriptRuntime.evaluate("typeof [].toArray") as? String == "undefined", "ordinary JS arrays do not acquire a Java toArray method")
        let docValues = try HTMLRules.evaluate("var J=org.jsoup.Jsoup.parse(result);[String(J.select('h1[itemprop=name]').text()),String(J.select('span[itemprop=author]').text()),String(Packages.org.jsoup.Jsoup.parse(result,baseUrl).select('a').get(0).attr('abs:href'))]",result:html,root:root,context:RuleContext()) as? [String]
        try check(docValues == ["夹具书","作者","https://fixture.invalid/one"], "fixed original Jsoup parse/select and explicit base behavior")
        try check(HTMLRules.evaluate("[String(org.jsoup.Jsoup.parse(12).text()),String(org.jsoup.Jsoup.parse(undefined).text())]",result:html,root:root,context:RuleContext()) as? [String] == ["12","undefined"], "original Jsoup String conversions")
        for code in ["org.jsoup.Jsoup.parse()", "org.jsoup.Jsoup.parse(null)"] {
            let name = try ScriptRuntime.evaluate("try{" + code + ";'accepted'}catch(e){e.name}") as? String
            try check(name == "InternalError", "invalid original Jsoup overload remains an ordinary script error")
        }
        for code in ["try{org.jsoup.Jsoup.connect('https://fixture.invalid')}catch(e){};1",
                     "try{new org.jsoup.Jsoup()}catch(e){};1"] {
            do { _ = try ScriptRuntime.evaluate(code); throw NSError(domain:"unimplemented Jsoup capability hidden",code:1) }
            catch ScriptRuntime.ScriptError.unsupported { }
        }
        do {
            _ = try ReaderRules.nodes("a<js>try{result.toArray([])}catch(e){};[]</js>",in:.html(root),context:RuleContext())
            throw NSError(domain:"unsupported list overload hidden",code:1)
        } catch ScriptRuntime.ScriptError.unsupported { }
        print("PASS typed HTML/JSON list scripts, original Jsoup parse and explicit overload boundaries")

        let fields: [String:Any] = ["bookSourceUrl":base.absoluteString,"bookSourceName":"晋江列表夹具","searchUrl":"/search?q={{key}}",
            "ruleSearch":["bookList":"a<js>var list=result.toArray();list.map(function(e){var J=org.jsoup.Jsoup.parse(String(java.ajax(e.attr('href'))));return {name:J.select('h1').text(),author:J.select('.author').text(),url:e.attr('href')};})</js>","name":"name","author":"author","bookUrl":"url"],
            "ruleBookInfo":["name":"h1@text","author":".author@text","tocUrl":".toc@href"],
            "ruleToc":["chapterList":"a","chapterName":"text","chapterUrl":"href"],"ruleContent":["content":"#body@text"]]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        func page(_ request:URLRequest) throws -> ReaderPage {
            let url=request.url!,body:String
            switch url.path {
            case "/search": body="<a href='/book'>搜索节点</a>"
            case "/book": body="<h1>夹具书</h1><span class=author>作者</span><a class=toc href='/toc'>目录</a>"
            case "/toc": body="<a href='/read/1'>第一章</a><a href='/read/2'>第二章</a>"
            case "/read/1", "/read/2": body="<div id=body>"+String(repeating:url.lastPathComponent+"夹具正文。",count:40)+"</div>"
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html:body,url:url)
        }
        let report = await SourceValidator.check(source,keyword:"夹具书",expectedTitle:"夹具书",fetch:page,
                                                hostFetch:{request,_ in try page(request)})
        try check(report.outcome == .samplePassed && report.observations.count == 5, "original HTML-to-JSON search reaches matching identity and two distinct chapters")
        print("PASS Jinjiang-shaped HTML-list/Jsoup/JSON search, matching identity, catalog and two chapters")

        var identified = fields
        identified["bookSourceUrl"] = "https://fixture.invalid-By Fixture"
        identified["searchUrl"] = "https://fixture.invalid/search?q={{key}}"
        identified["header"] = "@js:if(source.getKey()!=='https://fixture.invalid-By Fixture')throw new Error('identity replaced');JSON.stringify({'X-Fixture':'identity'})"
        let opaque = try SourcePack.decode(JSONSerialization.data(withJSONObject:identified)).sources[0]
        let opaqueReport = await SourceValidator.check(opaque,keyword:"夹具书",expectedTitle:"夹具书",fetch:{request in
            try check(request.value(forHTTPHeaderField:"X-Fixture") == "identity", "opaque identity keeps declared source headers")
            return try page(request)
        },hostFetch:{request,_ in try page(request)})
        try check(opaqueReport.outcome == .samplePassed && opaque.sourceURL == "https://fixture.invalid-By Fixture"
                  && SourceValidator.storageKey(opaque) != SourceValidator.storageKey(source), "opaque source key runs absolute reading flow without changing identity or storage key")
        for invalidSearch in ["/search", "file:///search", "https://fixture:invalid@fixture.invalid/search", "@js:'https://fixture.invalid/search'"] {
            identified["searchUrl"] = invalidSearch
            let rejected = try SourcePack.decode(JSONSerialization.data(withJSONObject:identified)).sources[0]
            var requested = false
            do { _ = try await BookReader(source:rejected,fetch:{request in requested=true;return try page(request)}).search("夹具书");throw NSError(domain:"unresolved source base accepted",code:1) }
            catch ReaderError.unsupported { }
            try check(!requested, "unresolved source origin never sends a fabricated request")
        }
        print("PASS opaque source identity with explicit HTTP search origin and unresolved-origin boundaries")
        try importerFunctions()
        try await scriptTemplates()
    }

    static func importerFunctions() throws {
        let rows=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:"Tests/ReaderTests/ImporterFunctionCases.json"))) as! [[String:Any]]
        try check(rows.count == 6,"fixed original importer closure cases")
        for row in rows {
            let actual=try ScriptRuntime.evaluate(row["code"] as! String) as? String
            try check(actual == row["expected"] as? String,
                      "original importer function " + (row["id"] as! String) + " actual=" + (actual ?? "nil"))
        }
        print("PASS original importer function scope, recursion, replacement, isolation and AES decode")
    }

    static func scriptTemplates() async throws {
        let base = URL(string:"https://fixture.invalid")!
        let node = try ReaderRules.document(#"{"id":7,"value":"prefix"}"#,base:base)
        var context = RuleContext()
        context.variables = RuleVariables(["offset":"2"],store:try ScriptStateStore(fileURL:nil))
        try check(ReaderRules.string("@js:var params={id:{{$.id}}};params.id+@get:{offset}",in:node,context:context) == "9", "JSON rule and variable substituted before field script")
        try check(ReaderRules.string("$.value<js>String({{$.id}})+':'+String({{result.length}})</js>",in:node,context:context) == "7:6", "template rule uses original node and expression uses current prefix result")
        try check(ReaderRules.strings("@js:[String({{$.id}}),'second']",in:node,context:context) == ["7","second"], "string-list scripts expand templates")
        try check(ReaderRules.string("<js>({id:String({{$.id}})})</js>$.id",in:node,context:context) == "7", "field transform expands templates before following JSON extraction")
        let html = try HTMLRules.document("<a data-id='7'>prefix</a>",base:base)
        try check(ReaderRules.string("a@text<js>String({{@@a@data-id}})+':'+String({{result.length}})</js>",in:.html(html),context:context) == "7:6", "HTML field templates follow the same execution order")
        try check(ReaderRules.strings("@js:[String({{@@a@data-id}})]",in:.html(html),context:context) == ["7"], "HTML string-list template")
        let ordered = "@js:String({{java.put('order',java.get('order')+'A');1}})+String({{java.put('order',java.get('order')+'B');2}})"
        try check(ReaderRules.string(ordered,in:node,context:context) == "12" && context.variable("order") == "BA", "original makeUpRule evaluates parameters right to left")
        do { _ = try ReaderRules.string("@js:({id:{{$.id})",in:node,context:context);throw NSError(domain:"malformed script template accepted",code:1) }
        catch ReaderError.unsupported { }
        do { _ = try ReaderRules.nodes("@js:[{{$.id}}]",in:node,context:context);throw NSError(domain:"list template execution changed",code:1) }
        catch ScriptRuntime.ScriptError.failed { }
        do { _ = try ReaderRules.string("@js:try{org.jsoup.Jsoup.connect(String({{$.id}}))}catch(e){};1",in:node,context:context);throw NSError(domain:"template hides unsupported host",code:1) }
        catch ScriptRuntime.ScriptError.unsupported { }
        context.depth = 8
        do { _ = try ReaderRules.string("@js:{{$.id}}",in:node,context:context);throw NSError(domain:"script template recursion accepted",code:1) }
        catch ReaderError.unsupported { }
        print("PASS script template order, current result, variables and explicit list/error boundaries")

        let bookRule = "@js:var params={id:{{$.id}}};var sign=String(java.md5Encode(Object.keys(params).sort().reduce(function(pre,n){return pre+n+'='+params[n]},'')+'fixture-sign-key'));'/detail?id='+params.id+'&sign='+sign"
        let fields:[String:Any] = ["bookSourceUrl":base.absoluteString,"bookSourceName":"七猫签名模板夹具","searchUrl":"/search?q={{key}}",
            "ruleSearch":["bookList":"$.books","name":"$.name","author":"$.author","bookUrl":bookRule],
            "ruleBookInfo":["name":"$.name","author":"$.author","tocUrl":"/toc/{{$.id}}"],
            "ruleToc":["chapterList":"$.chapters","chapterName":"$.name","chapterUrl":"/read/{{$.id}}"],
            "ruleContent":["content":"$.text"]]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let encryptionCase=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:"Tests/ReaderTests/ImporterFunctionCases.json"))) as! [[String:Any]]
        let encryptCode=encryptionCase.last!["code"] as! String
        var encrypted:[String:String]=[:]
        for id in ["1","2"] {
            let text=String(repeating:id+"夹具正文。",count:40)
            let quoted=String(decoding:try JSONSerialization.data(withJSONObject:text,options:.fragmentsAllowed),as:UTF8.self)
            let code=encryptCode.replacingOccurrences(of:"'fixture正文'",with:quoted).replacingOccurrences(of:"String(decode(packed))",with:"String(packed)")
            encrypted[id]=try ScriptRuntime.evaluate(code) as? String
            try check(encrypted[id] != nil,"fixture encryption succeeds")
        }
        func page(_ request:URLRequest) throws -> ReaderPage {
            let url=request.url!,body:String
            switch url.path {
            case "/search": body = #"{"books":[{"id":7,"name":"签名夹具书","author":"作者"},{"id":8,"name":"另一本夹具书","author":"作者"}]}"#
            case "/detail":
                let query=URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!
                let id=query.first{$0.name == "id"}!.value!
                let expected=["7":"2088d19eee48c8ebaf9c89fca2f3aca6","8":"12af79629b9af042a097c8056fb5ef4b"]
                try check(query.first{$0.name == "sign"}?.value == expected[id], "each book ID has the expected signed URL")
                body = "{\"id\":\(id),\"name\":\"\(id == "7" ? "签名夹具书" : "另一本夹具书")\",\"author\":\"作者\"}"
            case "/toc/7", "/toc/8": body = #"{"chapters":[{"id":"1","name":"第一章"},{"id":"2","name":"第二章"}]}"#
            case "/read/1", "/read/2": body = "{\"text\":\""+String(repeating:url.lastPathComponent+"夹具正文。",count:40)+"\",\"encrypted\":\""+encrypted[url.lastPathComponent]!+"\"}"
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html:body,url:url)
        }
        let reader=BookReader(source:source,stateStore:try ScriptStateStore(fileURL:nil),fetch:page)
        let books=try await reader.search("签名夹具书")
        try check(books.count == 2 && books[0].url != books[1].url, "distinct search books retain their own IDs/signatures")
        for book in books { let details=try await reader.details(book);try check(details.name == book.title && details.chapters.count == 2,"signed detail belongs to selected book") }
        let report=await SourceValidator.check(source,keyword:"签名夹具书",expectedTitle:"签名夹具书",fetch:page)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "signed JSON template reaches identity, catalog and distinct chapters")
        print("PASS Qimao-shaped signed book URLs, per-book IDs, identity, catalog and two chapters")
        let end=encryptCode.range(of:"}var key=")!.lowerBound
        let decoder="@js:"+String(encryptCode[...end])+"}String(decode(JSON.parse(result).encrypted))"
        var encryptedFields=fields;encryptedFields["ruleContent"]=["content":decoder]
        let encryptedSource=try SourcePack.decode(JSONSerialization.data(withJSONObject:encryptedFields)).sources[0]
        let encryptedReport=await SourceValidator.check(encryptedSource,keyword:"签名夹具书",expectedTitle:"签名夹具书",fetch:page)
        try check(encryptedReport.outcome == .samplePassed && encryptedReport.observations.count == 5,"importer decrypt function reaches full reading flow")
        print("PASS Qimao-shaped importer AES decryption through two distinct chapters")
    }
}
