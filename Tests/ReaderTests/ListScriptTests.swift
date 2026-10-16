import Foundation

extension ReaderTests {
    static func listScripts() async throws {
        try await scriptSegments()
        try await searchOrdering()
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
        try await searchLinks()
        try await jsonHTMLFallback()
        try await unnamedChapters()
    }

    static func unnamedChapters() async throws {
        var fields: [String:Any] = ["bookSourceUrl":"https://unnamed.invalid","bookSourceName":"空目录节点夹具","searchUrl":"/search",
            "ruleSearch":["bookList":"$.books","name":"$.name","author":"$.author","bookUrl":"$.url"],
            "ruleBookInfo":["name":"$.name","author":"$.author","tocUrl":"$.toc"],
            "ruleToc":["chapterList":"$.chapters","chapterName":"$.name","chapterUrl":"$.url","isVolume":"$.volume"],"ruleContent":["content":"$.body"]]
        func source() throws -> SourceRecord { try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0] }
        func page(_ allBlank: Bool = false) -> BookReader.Fetch { { request in
            try check(request.url?.path != "/ignored","unnamed catalog row must never be fetched as a chapter")
            let value: [String:Any]
            switch request.url!.path {
            case "/search": value = ["books":[["name":"目录书","author":"夹具作者","url":"/book"]]]
            case "/book": value = ["name":"目录书","author":"夹具作者","toc":"/toc"]
            case "/toc":
                let blank: [String:Any] = ["type":"more","url":"/ignored"]
                value = ["chapters":allBlank ? [blank] : [["name":"分卷标题","volume":true],blank,["name":"第一章","url":"/c1"],["name":"第二章","url":"/c2"]]]
            default: value = ["body":String(repeating:"自产测试正文" + request.url!.path,count:40)]
            }
            return ReaderPage(html:String(decoding:try JSONSerialization.data(withJSONObject:value),as:UTF8.self),url:request.url!)
        } }
        let record = try source()
        let report = await SourceValidator.check(record,keyword:"目录书",expectedTitle:"目录书",fetch:page())
        try check(report.outcome == .samplePassed && report.observations.contains { $0.stage == "目录" && $0.detail == "解析到 3 章" },"original empty-title skip retains the volume and two actual chapters")
        let empty = await SourceValidator.check(record,keyword:"目录书",fetch:page(true))
        try check(empty.outcome == .uncertain && empty.stage == "目录","all-unnamed catalog cannot become a passing reading sample")
        fields["ruleToc"] = ["chapterList":"$.chapters","chapterName":"$.name","chapterUrl":"$.url","isVolume":"$.volume", "updateTime":"@js:if(java.getString('$.type')==='more')book.getReadConfig();''"]
        let failed = await SourceValidator.check(try source(),keyword:"目录书",fetch:page())
        try check(failed.outcome == .compatibility && failed.stage == "目录","original metadata evaluation before unnamed-row removal retains actual engine failures")
        fields["ruleToc"] = ["chapterList":"$.chapters","chapterName":"$.name<js>result</js>##第章\\s*","chapterUrl":"$.url"]
        try check(!SourceCompatibility.inspect(try source()).contains { $0.field == "ruleToc.chapterName" && $0.kind == .unsupported },"supported script plus regex chain is not a static unsupported finding")
        fields["ruleToc"] = ["chapterList":"$.chapters","chapterName":"$.name<js>result</js>$.name<js>book.getReadConfig()</js>","chapterUrl":"$.url"]
        try check(SourceCompatibility.inspect(try source()).contains { $0.field == "ruleToc.chapterName" && $0.kind == .unsupported && $0.detail.contains("book.getReadConfig") },"static inspection still finds unavailable hosts in a later script stage")
        print("PASS original unnamed catalog removal, volume/two-chapter proof, metadata failures and complete chain inspection")
    }

    static func jsonHTMLFallback() async throws {
        let base=URL(string:"https://fixture.invalid/")!,ctx=RuleContext()
        let node=try ReaderRules.document(#"{"items":[{"name":"夹具书","url":"/book"}]}"#,base:base)
        let mixed="class.cytable@tag.tr[1:20]@tag.a[1]||$.items[:20]"
        try ReaderRules.validate(mixed)
        let selected=try ReaderRules.nodes(mixed,in:node,context:ctx)
        try check(selected.count == 1,"JSON response reaches valid alternative after incompatible HTML selector")
        let field="tag.a[1]@text||$.name"
        try check(ReaderRules.string(field,in:selected[0],context:ctx) == "夹具书"
                  && ReaderRules.strings(field,in:selected[0],context:ctx) == ["夹具书"],"single/list string JSON alternatives share deferred configuration failures")
        for rule in ["$.[||$.items[*]",String(repeating:".k",count:66)+"||$.items[*]"] {
            do {
                _=try ReaderRules.nodes(rule,in:node,context:ctx)
                throw NSError(domain:"non-configuration boundary hidden by fallback",code:1)
            } catch ReaderError.unsupported { }
            catch ReaderError.configuration where rule.hasPrefix("$.[") { }
        }
        let empty=try ReaderRules.document(#"{"items":[]}"#,base:base)
        try check(ReaderRules.nodes(mixed,in:empty,context:ctx).isEmpty,"valid empty JSON alternative does not become a configuration error")
        do { _=try ReaderRules.nodes("$.unknownFunction()||$.secondUnknown()",in:empty,context:ctx);throw NSError(domain:"all-invalid fallback hid invalid path",code:1) }
        catch ReaderError.configuration { }
        try SearchResponse.checkEmpty(empty,rule:mixed)
        let scope=try ReaderRules.evaluateJSON("var J=org.jsoup.Jsoup.parse('<section><a>甲</a><a>乙</a></section>');String(J.select('a').get(0).text())",result:"",base:base,context:ctx) as? String
        try check(scope == "甲","JSON script HTML element callback retains selected fragment scope")
        let source=try SourcePack.decode(JSONSerialization.data(withJSONObject:["bookSourceUrl":base.absoluteString,"bookSourceName":"晋江 API 形状夹具","searchUrl":"/search?q={{key}}",
            "ruleSearch":["bookList":mixed+"<js>result.toArray().map(function(e){var html=String(java.ajax(e.url));java.setContent(html);var J=org.jsoup.Jsoup.parse(html);return {name:J.select('h1').text(),url:e.url,toc:java.getElement('.toc').attr('href')};})</js>","name":"name","bookUrl":"url"],
            "ruleBookInfo":["name":"h1@text","tocUrl":".toc@href"],"ruleToc":["chapterList":"a","chapterName":"text","chapterUrl":"href"],"ruleContent":["content":"#body@text"]])).sources[0]
        func fetch(_ request:URLRequest)throws->ReaderPage {
            let url=request.url!,text:String
            switch url.path {
            case "/search":text=#"{"items":[{"url":"/book"}]}"#
            case "/book":text="<h1>夹具书</h1><a class=toc href='/toc'>目录</a>"
            case "/toc":text="<a href='/read/1'>第一章</a><a href='/read/2'>第二章</a>"
            case "/read/1","/read/2":text="<div id=body>"+String(repeating:url.lastPathComponent+"自产正文。",count:40)+"</div>"
            default:throw ReaderError.invalidURL
            }
            return ReaderPage(html:text,url:url)
        }
        let report=await SourceValidator.check(source,keyword:"夹具书",expectedTitle:"夹具书",fetch:fetch,hostFetch:{request,_ in try fetch(request)})
        try check(report.outcome == .samplePassed,"JSON initial response, mixed fallback, Jsoup/setContent metadata and two distinct chapters")
        print("PASS JSON/HTML fallback, selected DOM scope and API-shaped full reading flow")
    }

    static func searchLinks() async throws {
        let base = URL(string:"https://fixture.invalid/search")!
        let html = "<ul><a href='/book'>夹具书</a><a href='/wrong'>备用链接</a></ul><ul></ul>"
        let root = try HTMLRules.document(html,base:base)
        let ctx = RuleContext()
        try check(ReaderRules.string("tag.a@href",in:.html(root),context:ctx) == "/book\n/wrong", "ordinary strings retain all HTML matches")
        for rule in ["tag.a@href", "tag.a@href##book##detail", "tag.a@href<js>result</js>",
                     "tag.a@href<js>({url:result})</js>$.url", "@put:{saved:tag.a@text}tag.a@href"] {
            let expected = rule.contains("##") ? "/detail" : "/book"
            try check(ReaderRules.string(rule,in:.html(root),context:ctx,isURL:true) == expected, "HTML URL first value before regex/script/variable/pipeline: " + rule)
        }
        try check(ReaderRules.string("tag.a@href&&tag.a@text",in:.html(root),context:ctx,isURL:true) == "/book", "URL default combination selects first value")
        try check(ReaderRules.string("{{@@tag.a@href}}",in:.html(root),context:ctx,isURL:true) == "/book\n/wrong", "template parameters retain ordinary extraction mode")
        let missing = try HTMLRules.document("<a>空链接</a><a href='/book'>后项</a>",base:base)
        try check(ReaderRules.string("tag.a@href",in:.html(missing),context:ctx,isURL:true) == "/book", "original attribute extraction skips blank matches before choosing first value")
        let duplicate = try HTMLRules.document("<a href='/book'>甲</a><a href=' '>空</a><a href='/book'>乙</a><a href='/wrong'>丙</a>",base:base)
        try check(ReaderRules.strings("tag.a@href",in:.html(duplicate),context:ctx) == ["/book","/wrong"], "original attribute extraction removes duplicate and blank values in order")
        let json = try ReaderRules.document(#"{"urls":["/book","/wrong"]}"#,base:base)
        try check(ReaderRules.string("$.urls[*]",in:json,context:ctx,isURL:true) == "/book\n/wrong", "JSON URL mode retains original joined-string semantics")
        let value = try HTMLRules.evaluate("java.getString('tag.a@href',null,true)",result:html,root:root,context:ctx) as? String
        try check(value == "https://fixture.invalid/book", "java.getString URL overload shares first-match extraction")
        try check(ReaderRules.evaluateJSON("java.getString('tag.a@href','<a href=\"/book\">书</a><a href=\"/wrong\">备用</a>',true)",result:"",base:base,context:ctx) as? String == value, "JSON-script host supports HTML URL extraction")

        var fields:[String:Any] = ["bookSourceUrl":"https://fixture.invalid/","bookSourceName":"SF 形状链接夹具","searchUrl":"/search?q={{key}}",
            "ruleSearch":["bookList":"tag.ul","name":"tag.a.0@text","bookUrl":"tag.a@href","author":"@js:if(!book.name)throw new Error('empty node executed');''"],
            "ruleBookInfo":["name":"h1@text","tocUrl":".toc@href"],
            "ruleToc":["chapterList":"a","chapterName":"text","chapterUrl":"href"],"ruleContent":["content":"#body@text"]]
        func fetch(_ request:URLRequest) throws -> ReaderPage {
            try check(request.value(forHTTPHeaderField:"User-Agent") == "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36", "default source UA follows fixed original desktop configuration")
            let url=request.url!; let body:String
            switch url.path {
            case "/search":body=html
            case "/book":body="<h1>夹具书</h1><a class=toc href='/toc'>目录</a><a class=toc href='/wrong'>备用目录</a>"
            case "/toc":body="<a href='/read/1'>第一章</a><a href='/read/2'>第二章</a>"
            case "/read/1", "/read/2":body="<div id=body>"+String(repeating:url.lastPathComponent+"自产正文。",count:45)+"</div>"
            default:throw ReaderError.invalidURL
            }
            return ReaderPage(html:body,url:url)
        }
        let source=try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let report=await SourceValidator.check(source,keyword:"夹具书",expectedTitle:"夹具书",fetch:fetch)
        try check(report.outcome == .samplePassed, "SF-shaped empty trailing row and multiple book/toc links reach two distinct chapters")
        for (page, expected) in [("<title>出错了</title><p>章节内容当前不可用</p>", SourceCheckReport.Outcome.response),
                                 ("<title>未知页面</title><p>待确认</p>", .uncertain),
                                 ("<form id='challenge-form'></form>", .interaction)] {
            let failed=await SourceValidator.check(source,keyword:"夹具书",expectedTitle:"夹具书",fetch:{request in
                if request.url!.path.hasPrefix("/read/") { return ReaderPage(html:page,url:request.url!) }
                return try fetch(request)
            })
            try check(failed.outcome == expected && failed.stage == "正文第 1 章", "empty content preserves observed website/challenge/unknown evidence")
        }
        let ordinary=await SourceValidator.check(source,keyword:"夹具书",expectedTitle:"夹具书",fetch:{request in
            if request.url!.path.hasPrefix("/read/") {
                return ReaderPage(html:"<title>出错了</title><div id=body>章节内容当前不可用"+String(repeating:request.url!.lastPathComponent+"正常自产小说。",count:35)+"</div>",url:request.url!)
            }
            return try fetch(request)
        })
        try check(ordinary.outcome == .samplePassed, "populated content takes precedence over error-page words")
        fields["ruleSearch"]=["bookList":"tag.ul","name":"tag.a.0@text","bookUrl":".missing@href"]
        let fallback=try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let books=try await BookReader(source:fallback,fetch:fetch).search("夹具书")
        try check(books.count == 1 && books[0].url.path == base.path && books[0].url.query?.hasPrefix("q=") == true, "named search row with empty URL falls back to response address including query")
        fields["ruleSearch"]=["bookList":"tag.ul","name":"tag.a.0@text","bookUrl":"@js:'javascript:alert(1)'"]
        let unsafe=try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        do { _=try await BookReader(source:unsafe,fetch:fetch).search("夹具书");throw NSError(domain:"unsafe book URL hidden",code:1) }
        catch ReaderError.rule { }
        print("PASS original single-HTML-URL extraction, host overload, empty search rows and distinct chapters")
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
