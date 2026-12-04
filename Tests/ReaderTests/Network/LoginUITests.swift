import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func loginUI() async throws {
        let metadata = ReaderPage(html:"fixture",url:URL(string:"https://fixture.invalid")!,headers:["Content-Length":"7","Transfer-Encoding":"chunked","Connection":"upgrade","Proxy-Authenticate":"fixture","proxy":"response-metadata"])
        try check(ScriptResponse.page(ScriptResponse.value(metadata)).headers == metadata.headers,"response headers round-trip without request-only field restrictions")
        for name in ["Content-Length","Transfer-Encoding"] {
            do { _ = try SourceHeaders.decode([name:"7"]);throw NSError(domain:"response headers weakened request framing checks",code:1) }
            catch SourceHeaders.HeaderError.invalidField { }
        }
        var tooLarge = ScriptResponse.value(metadata); tooLarge["headers"] = ["X-Fixture":String(repeating:"x",count:65536)]
        do { _ = try ScriptResponse.page(tooLarge);throw NSError(domain:"unbounded response headers accepted",code:1) }
        catch ReaderError.unsupported { }
        var malformed = ScriptResponse.value(metadata);malformed["headers"] = ["Content-Length":7]
        do { _ = try ScriptResponse.page(malformed);throw NSError(domain:"malformed response header accepted",code:1) }
        catch ScriptRuntime.ScriptError.failed { }
        print("PASS response metadata headers, unchanged framing rejection, bounded and malformed hook returns")
        let store = try ScriptStateStore()
        let ui = """
        [{"name":"username","type":"text"},{"name":"password","type":"password"},
         {"name":"preview","type":"button","action":"preview()","style":{"layout_flexGrow":1}}]
        """
        var fields: [String:Any] = ["bookSourceUrl":"https://fixture.invalid","bookSourceName":"自产登录表单",
            "concurrentRate":"5",
            "loginUi":ui,"loginUrl":"@js:function login(){var m=source.getLoginInfoMap();source.put('logged','yes');source.putLoginHeader(JSON.stringify({'X-Login':m.get('username')+':'+m.password}));} function preview(){java.put('preview',result.get('username')+':'+result.password);}",
            "header":"@js:JSON.stringify(source.get('logged')==='yes'?{}:{'X-Removed':'old'})",
            "loginCheckJs":"source.put('checked',String(Number(source.get('checked')||0)+1));if(result.code()===401){source.login();java.getStrResponse();}else{result;}",
            "searchUrl":"/search,{'headers':{'User-Agent':'ExplicitAgent'}}", "ruleSearch":["bookList":"$.books","name":"$.name","author":"$.author","bookUrl":"$.url"],
            "ruleBookInfo":["name":"$.name","author":"$.author","tocUrl":"$.toc"],
            "ruleToc":["chapterList":"$.chapters","chapterName":"$.name","chapterUrl":"$.url"],"ruleContent":["content":"$.body@js:var m=source.getLoginInfoMap(),get=m.get;if(typeof get.call(m,'username')!=='object'||get.call(m,'username').length()!==1)throw new Error('login String wrapper');m.put('get','literal');delete m.username;if(String(get.call(m,'get'))!=='literal'||!m.containsKey('username'))throw new Error('login Map precedence');var v=m.values();m.put('extra','value');if(v.size()!==4||!v.contains('value'))throw new Error('live Java collection');result;"]]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let page: (URLRequest)throws->ReaderPage = { request in
            try check(request.value(forHTTPHeaderField:"Content-Length") == nil && request.value(forHTTPHeaderField:"Proxy-Authenticate") == nil,"response metadata is never replayed as request headers")
            let value: [String:Any]
            switch request.url!.path {
            case "/search": value = ["books":[["name":"登录书","author":"自产作者","url":"/book"]]]
            case "/book": value = ["name":"登录书","author":"自产作者","toc":"/toc"]
            case "/toc": value = ["chapters":[["name":"一","url":"/c1"],["name":"二","url":"/c2"]]]
            default: value = ["body":String(repeating:"登录测试正文"+request.url!.lastPathComponent,count:30)]
            }
            let text = String(decoding:try JSONSerialization.data(withJSONObject:value),as:UTF8.self)
            return ReaderPage(html:text,url:request.url!,headers:["Content-Length":String(text.utf8.count),"Connection":"keep-alive","Proxy-Authenticate":"response-only-fixture"])
        }
        var retries = 0
        let reader = BookReader(source:source,stateStore:store,hostFetch:{ request,_ in
            retries += 1
            try check(request.value(forHTTPHeaderField:"X-Login") == "u:p", "login re-fetch includes freshly written source headers")
            try check(request.value(forHTTPHeaderField:"User-Agent") == "ExplicitAgent" && request.value(forHTTPHeaderField:"X-Removed") == nil,
                      "re-fetch preserves explicit request header and removes obsolete source header")
            return try page(request)
        },fetch:{ request in
            if request.url!.path == "/search", request.value(forHTTPHeaderField:"X-Login") == nil {
                return ReaderPage(html:"unauthorized",url:request.url!,status:401)
            }
            return try page(request)
        })
        let rows = try reader.loginRows()
        try check(rows.map(\.type) == ["text","password","button"] && rows[2].action == "preview()", "original login row types and button action parse")
        try store.putLoginInfo(source.sourceURL, #"{username:1e400,password:false,preview:'\ud800',unused:'\udfff'}"#)
        try check(reader.loginValues() == ["username":"1e400","password":"false"], "prefill uses original numeric spelling and Boolean text while ignoring button and unrelated UTF-16")
        try store.putLoginInfo(source.sourceURL, #"[["username",{"a":1,"b":null}],["password",[true,"x"]]]"#)
        try check(reader.loginValues() == ["username":#"{"a":1,"b":null}"#,"password":#"[true,"x"]"#], "prefill accepts original pairs and nested String adapter values")
        try store.putLoginInfo(source.sourceURL, #"{username:null,password:'',unused:'\ud800'}"#)
        try check(reader.loginValues() == ["password":""], "nullable and missing prefill remain empty while explicit empty text stays a field")
        for text in ["not-json", "null", "", #"{"username":"first","username":"second"}"#] {
            try store.putLoginInfo(source.sourceURL, text)
            try check(reader.loginValues().isEmpty, "malformed or nullable original saved Map does not prevent login form initialization")
        }
        try store.putLoginInfo(source.sourceURL, #"{username:'\ud800'}"#)
        do { _ = try reader.loginValues(); throw NSError(domain:"selected UTF-16 silently repaired",code:1) }
        catch ReaderError.unsupported { }
        let collision = #"[{"name":"é","type":"text"},{"name":"e\u0301","type":"password"}]"#
        do { _ = try SourceLoginRow.decode(collision); throw NSError(domain:"canonical input keys silently merged",code:1) }
        catch ReaderError.unsupported { }
        let repeated = try SourceLoginRow.decode(#"[{"name":"same","type":"text"},{"name":"same","type":"password"}]"#)
        try check(SourceLoginRow.values(["same":"value"],rows:repeated) == ["same":"value"], "identical original input names remain legal")
        try store.putLoginInfo(source.sourceURL, nil)
        try await reader.login(values:["username":"u","password":"p","ignored":"extra"],action:"preview()")
        try check(reader.loginValues().isEmpty, "button result does not automatically overwrite private login data")
        let scope = RuleVariables(store:store,owner:"source",namespace:ScriptStateStore.namespace("source",source.sourceURL))
        try check(scope.get("preview") == "u:p", "button receives current text and password values in result")
        try await reader.login(values:["username":"u","password":"p","ignored":"extra"])
        try check(reader.loginValues() == ["username":"u","password":"p"], "default login persists only original named inputs")
        try store.write(ScriptStateStore.namespace("loginHeader",source.sourceURL),"header",value:nil)
        try scope.put("logged","")
        let books = try await reader.search("登录书")
        let details = try await reader.details(books[0])
        let body1 = try await reader.content(details.chapters[0]), body2 = try await reader.content(details.chapters[1])
        try check(retries == 1 && scope.get("checked") == "5" && body1 != body2, "check executes once after every stage and retries only expired login")
        var otherFields = fields; otherFields["bookSourceUrl"] = "https://other.invalid"
        let otherSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:otherFields)).sources[0]
        let other = BookReader(source:otherSource,stateStore:store)
        try check(other.loginValues().isEmpty, "source credentials never cross account namespaces")
        for value: Any in ["not-json", "{}", "[{\"name\":5}]", 1] {
            do { _ = try SourceLoginRow.decode(value); throw NSError(domain:"malformed login UI accepted",code:1) }
            catch { try check((error as NSError).domain != "malformed login UI accepted", "invalid login UI surfaces a failure") }
        }
        fields["loginCheckJs"] = "'wrong type'"
        let invalid = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        let failure = await SourceValidator.check(invalid,keyword:"书",fetch:{ try page($0) })
        try check(failure.outcome == .uncertain && failure.detail.contains("loginCheckJs"), "invalid response return retains login field and unknown cause")
        try await reader.login(values:[:])
        try check(reader.loginValues() == ["username":"","password":""], "empty text values remain fields instead of being silently removed")
        print("PASS original login form/button semantics, private isolation, post-response checks and authenticated production re-fetch across two chapters")
    }
}
