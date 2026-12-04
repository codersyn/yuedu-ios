import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func requestCompatibility() async throws {
        try await requestURLWhitespace()
        let rows=try JSONSerialization.jsonObject(with:Data(contentsOf:readerFixtureURL("RuleJSONReferenceCases.json"))) as! [[String:String]]
        for row in rows {
            if let expected=row["normalized"] {
                let actual=try SourceRuleJSON.decode(row["input"]!,fragmentsAllowed:true)
                let value=try JSONSerialization.jsonObject(with:Data(expected.utf8),options:[.fragmentsAllowed])
                try check(NSDictionary(dictionary:["value":actual]).isEqual(to:["value":value]),"original Gson static JSON: "+row["input"]!)
            } else {
                do { _=try SourceRuleJSON.decode(row["input"]!,fragmentsAllowed:true);throw NSError(domain:"invalid static JSON accepted",code:1) }
                catch SourceRuleJSON.ParseError.invalid { }
            }
        }
        do { _=try SourceRuleJSON.decode("{field:'"+String(repeating:"x",count:100)+"'}",maximumBytes:16);throw NSError(domain:"static JSON size limit hidden",code:1) }
        catch SourceRuleJSON.ParseError.tooLarge { }
        let base = URL(string: "https://fixture.invalid")!
        let context = RuleContext()
        for (address, host) in [("https://fixture.invalid/a", "FIXTURE.invalid"), ("https://fixture.invalid/a", "fixture.invalid:443"),
            ("http://fixture.invalid:80/a", "fixture.invalid"), ("http://fixture.invalid:8080/a", "fixture.invalid:8080"),
            ("https://[::1]/a", "[::1]:443")] {
            let request = try ReaderRequest.plan(template:address,base:base,headers:["Host":host],context:context,field:"url").request
            try check(request.value(forHTTPHeaderField:"Host") == host,"same-authority source Host is preserved")
        }
        for host in ["other.invalid", "fixture.invalid:80", "fixture.invalid:8443"] {
            do { _ = try ReaderRequest.plan(template:"/a",base:base,headers:["Host":host],context:context,field:"url");throw NSError(domain:"different Host silently accepted",code:1) }
            catch SourceHeaders.HeaderError.unsupportedHost { }
        }
        for host in ["", "fixture.invalid/path", "user@fixture.invalid", "fixture.invalid?x", "fixture.invalid#x", "fixture.invalid:65536", "fixture.invalid\r\nInjected: yes", "fixture.invalid other.invalid"] {
            do { _ = try SourceHeaders.decode(["Host":host]);throw NSError(domain:"malformed Host accepted",code:1) }
            catch SourceHeaders.HeaderError.invalidField { }
        }
        for name in ["Content-Length","Transfer-Encoding"] {
            do { _ = try SourceHeaders.decode([name:"1"]);throw NSError(domain:"managed framing header accepted",code:1) }
            catch SourceHeaders.HeaderError.invalidField { }
        }
        let hostOverride = try ReaderRequest.plan(template:#"/a,{headers:{Host:'fixture.invalid'}}"#,base:base,headers:["Host":"old.invalid"],context:context,field:"url")
        try check(hostOverride.request.value(forHTTPHeaderField:"Host") == "fixture.invalid","Host is checked after request-specific overrides")
        let virtual = try ReaderRequest.plan(template:"http://127.0.0.1:8123/a",base:base,headers:["Host":"virtual.fixture.invalid"],context:context,field:"url")
        try check(virtual.request.url?.host == "127.0.0.1" && virtual.request.value(forHTTPHeaderField:"Host") == "virtual.fixture.invalid", "native HTTP retains separate connection destination and virtual Host")
        do { _ = try ReaderRequest.plan(template:#"http://127.0.0.1:8123/a,{webView:true}"#,base:base,headers:["Host":"virtual.fixture.invalid"],context:context,field:"url");throw NSError(domain:"unverified browser virtual Host accepted",code:1) }
        catch SourceHeaders.HeaderError.unsupportedHost { }
        try await Task.detached {
            let network = ScriptNetwork(base:base,headers:["Host":"other.invalid"],bytesFetch:{ _,_ in throw NSError(domain:"must not fetch bytes",code:1) },fetch:{ _,_ in throw NSError(domain:"must not fetch",code:1) })
            do { _ = try network.request("/a",method:"AUTO",body:"",headersJSON:"{}");throw NSError(domain:"late source Host accepted",code:1) }
            catch SourceHeaders.HeaderError.unsupportedHost { }
            do { _ = try network.binary("/font",context:RuleContext());throw NSError(domain:"late binary Host accepted",code:1) }
            catch SourceHeaders.HeaderError.unsupportedHost { }
        }.value
        print("PASS same-authority Host, default ports and IPv6, malformed/framing rejection and late script headers")
        let template = #"@js:url=baseUrl+"/so/{{key}}.html,{'method':'GET','headers':{'User-Agent':'FixtureAgent','Referer':'https://fixture.invalid/'}}";java.put('url',url);result=url;"#
        let request = try ReaderRequest.search(template: template, keyword: "测试 &", page: 1,
            base: base, headers: [:], context: context)
        try check(request.httpMethod == "GET" && request.value(forHTTPHeaderField: "User-Agent") == "FixtureAgent", "JS-generated single-quoted options and nested headers")
        try check(request.url?.absoluteString.contains("%E6%B5%8B%E8%AF%95%20%26.html") == true, "keyword expansion after script-generated options")
        try check(context.variables.get("url").contains("{{key}}"), "variable keeps the original script value")
        let mixed = try ReaderRequest.search(template: "/seed<js>result+'/first'</js>@result/second<js>result+'/{{key}}'</js>", keyword: "中文", page: 1, base: base, headers: [:])
        try check(mixed.url?.path == "/seed/first/second/中文", "literal and script URL segments pass the previous result in order")
        let inline = try ReaderRequest.make(template: "/before@js:result+'/after';", base: base, headers: [:], field: "ruleToc.chapterUrl")
        try check(inline.url?.path == "/before/after", "inline URL script receives the preceding literal")
        let postponed = try ReaderLink("/before<js>java.put('urlExecuted','yes');result+'/after'</js>", base: base)
        try check(postponed.url == base && context.variables.get("urlExecuted").isEmpty, "mixed link scripts are retained without execution while listing")
        let absent = try ReaderRequest.make(template: "@js:if(key!==null||page!==null)throw new Error('unexpected defaults');'/no-search';", base: base, headers: [:], field: "ruleToc.chapterUrl")
        try check(absent.url?.path == "/no-search", "non-search URL bindings preserve absent key and page")
        let unclosed = "/before<js>result"
        try check(!URLScripts.containsScript(unclosed), "original pattern does not execute an unclosed tag")
        if let supported = URL(string: unclosed, relativeTo: base)?.absoluteURL {
            let literal = try ReaderRequest.make(template: unclosed, base: base, headers: [:], field: "ruleToc.chapterUrl")
            try check(literal.url == supported, "unclosed URL marker remains a literal transport address")
        } else {
            do { _ = try ReaderRequest.make(template: unclosed, base: base, headers: [:], field: "ruleToc.chapterUrl"); throw NSError(domain: "invalid literal URL accepted", code: 1) }
            catch ReaderError.invalidURL { }
        }
        for body: Any in ["ignored={{key}}", "", ["nested": "unused"]] {
            let options: [String: Any] = ["method": "get", "body": body]
            let text = "/search?q={{key}}," + String(decoding: try JSONSerialization.data(withJSONObject: options), as: UTF8.self)
            let ignored = try ReaderRequest.search(template: text, keyword: "测试 &", page: 1, base: base, headers: [:])
            try check(ignored.httpMethod == "GET" && ignored.httpBody == nil && ignored.value(forHTTPHeaderField: "Content-Type") == nil
                      && URLComponents(url: ignored.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "测试 &",
                      "original GET body is ignored without changing its URL query or synthesizing entity headers")
        }
        do {
            _ = try ReaderRequest.make(template: #"/search,{method:'get',body:'unused'}"#, base: base,
                headers: ["Content-Length": "3"], field: "searchUrl")
            throw NSError(domain: "ignored GET body bypassed header validation", code: 1)
        } catch SourceHeaders.HeaderError.invalidField { }
        let options: [String: Any] = ["method": "POST", "body": "{'q':'{{key}}','page':'{{page}}'}"]
        let postTemplate = "/search," + String(decoding: try JSONSerialization.data(withJSONObject: options), as: UTF8.self)
        let post = try ReaderRequest.search(template: postTemplate, keyword: "it's 中文", page: 2, base: base, headers: [:])
        let body = try JSONSerialization.jsonObject(with: post.httpBody!) as! [String: String]
        try check(body == ["q": "it's 中文", "page": "2"], "single-quoted JSON body preserves values after safe substitution")
        let literalKeyword = "书名\"\\{{throw new Error('replayed')}}"
        for template in [#"/search,{"method":"POST","body":{"keyword":{{key}},"page_index":{{page}},"quoted_page":"{{page}}"}}"#,
                         #"/search,{'method':'POST','body':'{"keyword":"{{key}}","page_index":{{page}},"quoted_page":"{{page}}"}'}"#] {
            let request = try ReaderRequest.search(template:template,keyword:literalKeyword,page:3,base:base,headers:[:])
            let json = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            try check(json["keyword"] as? String == literalKeyword && (json["page_index"] as? NSNumber)?.intValue == 3
                      && json["quoted_page"] as? String == "3", "unquoted key/page body parameters retain typed values and never replay keyword text")
        }
        do {
            _ = try ReaderRequest.search(template:#"/search,{"method":"POST","body":{"page":{{unknownExpression()}}}}"#,keyword:"书",page:1,base:base,headers:[:])
            throw NSError(domain:"unknown body expression accepted",code:1)
        } catch ReaderError.rule { }
        for invalid in ["/search,{'method':'GET'", "/search,{'method':(()=> 'GET')()}"] {
            do {
                _ = try ReaderRequest.search(template: invalid, keyword: "x", page: 1, base: base, headers: [:])
                throw NSError(domain: "invalid request options accepted", code: 1)
            } catch ReaderError.rule(let field, let error) {
                try check(field == "searchUrl 请求参数" && error is SourceRuleJSON.ParseError, "request error retains the failing stage")
            }
        }
        print("PASS JS-generated single-quoted request options, JSON body and failure stages")

        let root = try HTMLRules.document("<a href='/one'>甲</a><a href='/two'>乙</a>", base: base)
        try check(HTMLRules.string("@js:var x=java.getElement('a');x.length+'|'+x.size()+'|'+x.text()+'|'+x.attr('href')", in: root) == "2|2|甲 乙|/one", "getElement is a collection with Jsoup aggregate methods")
        try check(HTMLRules.string("@js:java.getElement('.missing').length", in: root) == "0", "empty collection is not null")
        let selected = try HTMLRules.nodes("@js:java.getElement('a')", in: root)
        try check(selected.count == 2, "collection export preserves all list entries")
        let changed = try HTMLRules.string(#"@js:java.setContent('<a href="chapter">改后</a>','https://fixture.invalid/new/');java.getString('a@href',null,true)"#, in: root)
        try check(changed == "https://fixture.invalid/new/chapter", "setContent changes parsed content and URL base")
        try check(HTMLRules.string("@js:java.getElement('a').text()", in: root) == "甲 乙", "fresh VM does not retain changed parse content")
        try check(ScriptRuntime.evaluate("source.getKey()", bindings: ["source": ["bookSourceUrl": base.absoluteString]]) as? String == base.absoluteString, "source identity host")
        for invalid in ["java.setContent(undefined)", "java.setContent('x','file:///private/data')", "java.setContent('x'.repeat(8*1024*1024+1))"] {
            do { _ = try ScriptRuntime.evaluate(invalid); throw NSError(domain: "invalid parse content accepted", code: 1) }
            catch ScriptRuntime.ScriptError.failed { }
        }
        do {
            _ = try ScriptRuntime.evaluate("java.startBrowserAwait('https://fixture.invalid','验证')")
            throw NSError(domain: "browser verification silently accepted", code: 1)
        } catch let error as ReaderInteractionError {
            guard case .unavailable = error else { throw error }
            try check(ReaderFailure.classify(error) == .engine, "absent browser UI is an explicit engine boundary")
        }
        print("PASS element collection, changed parse content/base, isolation and explicit browser boundary")

        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "请求兼容夹具",
            "header": "{'User-Agent':'DefaultAgent'}", "searchUrl": template,
            "ruleSearch": ["bookList": "@js:if(key!=='目标书'||page!==1)throw new Error('lost search context');var c=java.getElement('class.res-book-item');if(!c.length){java.setContent(java.ajax('/resolved?key={{key}}&page={{page}}'));c=java.getElement('class.res-book-item');}c;", "name": "a@text", "bookUrl": "a@href"],
            "ruleBookInfo": ["tocUrl": "a@href"],
            "ruleToc": ["chapterList": "a", "chapterName": "text", "chapterUrl": "href"],
            "ruleContent": ["content": "p@text"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source, hostFetch: { request, _ in
            try check(request.url?.path == "/resolved", "fallback host request")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            try check(query.first(where: { $0.name == "key" })?.value == "目标书" && query.first(where: { $0.name == "page" })?.value == "1", "host request retains search keyword and page")
            return ReaderPage(html: "<li class=res-book-item><a href='/book'>目标书</a></li>", url: request.url!)
        }, fetch: { request in
            let html: String
            switch request.url!.path {
            case "/so/目标书.html":
                try check(request.value(forHTTPHeaderField: "User-Agent") == "FixtureAgent", "per-request headers override source defaults")
                html = "<p>需要重新取页</p>"
            case "/book": html = "<a href='/toc'>目录</a>"
            case "/toc": html = "<a href='/read'>第一章</a>"
            case "/read": html = "<p>正确正文</p>"
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: html, url: request.url!)
        })
        let books = try await reader.search("目标书")
        let chapters = try await reader.chapters(books[0])
        let content = try await reader.content(chapters[0])
        try check(books.count == 1 && books[0].title == "目标书" && content == "正确正文", "source-shaped config, collection and refreshed content reading flow")
        print("PASS single-quoted JS URL and refreshed-element search/detail/catalog/content flow")
    }
}
