import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func loginHosts() async throws {
        let store = try ScriptStateStore()
        let jar = URLSessionConfiguration.ephemeral.httpCookieStorage!
        let source: [String: Any] = ["bookSourceUrl": "https://login.invalid", "bookSourceName": "登录夹具",
            "header": "@js:JSON.stringify({'User-Agent':'FixtureAgent','X-State':source.get('state')})",
            "loginUrl": "@js:function login(){source.put('state','logged-in');source.putLoginInfo('{\"username\":\"fixture\"}');source.putLoginHeader('{\"Cookie\":\"session=token\",\"user-agent\":\"LoginAgent\",\"X-Login\":\"ready\"}');}"]
        let vars = RuleVariables(store: store, owner: "source", namespace: ScriptStateStore.namespace("source", "https://login.invalid"))
        func evaluate(_ code: String) throws -> Any? { try ScriptRuntime.evaluate(code, bindings: ["source": source], variables: vars, cookies: jar) }
        _ = try ScriptCookies.call("set", url: "https://login.invalid", value: "obsolete=old", storage: jar)
        try check(evaluate("source.getLoginHeader()===null && source.getLoginInfo()===null") as? Bool == true, "missing login values remain null")
        _ = try evaluate("source.login()")
        try check(evaluate("source.getLoginInfoMap().username+'|'+source.getHeaderMap(false)['X-State']+'|'+source.getHeaderMap(true)['X-Login']") as? String == "fixture|logged-in|ready",
                  "login function, credential map, dynamic variables and opt-in login headers")
        try check(evaluate("source.getLoginInfoMap().get('username')+'|'+source.getHeaderMap(false).get('X-State')+'|'+source.getLoginHeaderMap().get('X-Login')") as? String == "fixture|logged-in|ready",
                  "original Map get works on credentials, dynamic headers and saved login headers")
        try check(evaluate("try{var m=source.getLoginInfoMap();m.username='changed';var old=m.put('username','next');m.put('__proto__','safe');m.put('get','literal');delete m.username;JSON.stringify([old,m.get('missing'),m.get('get'),m.get('__proto__'),m.containsKey('username'),m.size(),m.keySet().contains('get'),m.values().size(),m.keySet().iterator().hasNext(),JSON.parse(JSON.stringify(m)).get]);}catch(e){e.name}") as? String == "TypeError",
                  "the unchanged legacy get collision fails just as the original Map; delete does not restore the method")
        try check(evaluate("var m=source.getLoginInfoMap();var get=m.get;m.username='changed';var old=m.put('username','next');m.put('__proto__','safe');m.put('get','literal');delete m.username;JSON.stringify([old,get.call(m,'missing'),get.call(m,'get'),get.call(m,'__proto__'),m.containsKey('username'),m.size(),m.keySet().contains('get'),m.values().size(),m.keySet().iterator().hasNext(),JSON.parse(JSON.stringify(m)).get]);") as? String == #"["changed",null,"literal","safe",true,3,true,3,true,"literal"]"#,
                  "original Map keeps colliding keys before methods and ignores property deletion")
        try check(evaluate("var m=source.getLoginInfoMap();var removed=m.remove('username');m.putAll({'a':'b'});var contains=m.containsValue('b');m.clear();JSON.stringify([removed,contains,m.isEmpty(),m.size()])") as? String == #"["fixture",true,true,0]"#,
                  "Map remove, putAll, values and clear remain serializable")
        _ = try evaluate(#"source.putLoginInfo("{username:'fixture',flag:false,n:1e400,nil:null,'1':1,nested:{x:[1,false,null]},bad:'\\ud800'}")"#)
        try check(evaluate(#"var m=source.getLoginInfoMap();JSON.stringify([typeof m.get('username'),m.get('username').length(),String(m.flag),String(m.n),m.nil,m.get(1),String(m.get('1')),String(m.nested),m.bad.charAt(0),JSON.stringify(m)])"#) as? String == #"["object",7,"false","1e400",null,null,"1","{\"x\":[1,false,null]}",55296,"{\"username\":\"fixture\",\"flag\":\"false\",\"n\":\"1e400\",\"nil\":null,\"1\":\"1\",\"nested\":\"{\\\"x\\\":[1,false,null]}\",\"bad\":\"\\ud800\"}"]"#,
                  "original String adapter, ordered login keys, raw number spelling and lone UTF-16 reach production hosts")
        _ = try evaluate(#"source.putLoginHeader('{"X-Flag":false,"X-Number":1e400,"X-Nested":{"n":1}}')"#)
        let scalarHeaders = try ScriptHeaders.map(source: source, bindings: ["source": source], variables: vars,
            library: "", loader: nil, cookies: jar, interaction: nil, login: true)
        try check(scalarHeaders["X-Flag"] == "false" && scalarHeaders["X-Number"] == "1e400" && scalarHeaders["X-Nested"] == #"{"n":1}"#,
                  "configured String header adapter preserves scalar spellings and compact nested data for actual requests")
        _ = try evaluate(#"source.putLoginHeader('{"Cookie":"session=new-token","Other":"\\ud800"}')"#)
        try check(ScriptCookies.call("getKey", url: "https://login.invalid", value: "session", storage: jar) == "new-token"
                  && evaluate("source.getLoginHeaderMap().get('Other').charAt(0)") as? Int == 55296,
                  "an unrelated lone UTF-16 header does not erase an otherwise valid Cookie")
        _ = try evaluate(#"source.putLoginHeader('{"X-Test":"line\\nbreak"}')"#)
        try check(evaluate("source.getLoginHeaderMap().get('X-Test').length()") as? Int == 10,
                  "saved Map parsing is independent of HTTP field validation")
        do { _ = try ScriptHeaders.map(source: source, bindings: ["source": source], variables: vars,
            library: "", loader: nil, cookies: jar, interaction: nil, login: true); throw NSError(domain: "invalid HTTP field accepted", code: 1) }
        catch SourceHeaders.HeaderError.invalidField { }
        _ = try evaluate("source.putLoginHeader('not-json')")
        try check(evaluate("source.getLoginHeader()==='not-json' && source.getLoginHeaderMap()===null") as? Bool == true,
                  "original stores malformed login text while its nullable Map getter fails")
        _ = try evaluate(#"source.putLoginInfo('{"username":"fixture"}');source.putLoginHeader('{"Cookie":"session=token","user-agent":"LoginAgent","X-Login":"ready"}')"#)
        let headers = try ScriptHeaders.map(source: source, bindings: ["source": source], variables: vars,
            library: "", loader: nil, cookies: jar, interaction: nil, login: true)
        try check(headers["user-agent"] == "LoginAgent" && headers["User-Agent"] == nil, "login header override is case-insensitive without duplicate UA")
        try check(ScriptCookies.call("getKey", url: "https://login.invalid", value: "session", storage: jar) == "token" && ScriptCookies.call("getKey", url: "https://login.invalid", value: "obsolete", storage: jar).isEmpty,
                  "putLoginHeader replaces prior source cookies")
        try check(store.loginInfo("https://other.invalid") == nil, "login info is isolated from another source")
        try check(evaluate("source.md5Encode('abc')") as? String == "900150983cd24fb0d6963f7d28e17f72", "source inherits actual JsExtensions helpers")
        _ = try evaluate("source.removeLoginInfo();source.removeLoginHeader()")
        try check(evaluate("source.getLoginInfo()===null && source.getLoginHeader()===null") as? Bool == true,
                  "login credentials and headers can be explicitly cleared")
        try check(ScriptCookies.call("get", url: "https://login.invalid", value: "", storage: jar).isEmpty, "removeLoginHeader clears source cookies")
        let recursive: [String: Any] = ["bookSourceUrl": "https://recursive.invalid", "header": "@js:source.getHeaderMap()"]
        do { _ = try ScriptRuntime.evaluate("source.getHeaderMap()", bindings: ["source": recursive], variables: vars); throw NSError(domain: "unbounded header recursion", code: 1) }
        catch ReaderError.unsupported { }
        let missingFunction: [String: Any] = ["bookSourceUrl": "https://login.invalid", "loginUrl": "@js:var x=1;"]
        do { _ = try ScriptRuntime.evaluate("source.login()", bindings: ["source": missingFunction], variables: vars); throw NSError(domain: "missing login accepted", code: 1) }
        catch ScriptRuntime.ScriptError.failed { }
        print("PASS login script, dynamic/default/overridden headers, private credentials, inherited helpers, cookie replacement and recursion failure")

        let fields: [String: Any] = ["bookSourceUrl": "https://login.invalid", "bookSourceName": "登录全流程夹具", "searchUrl": "/search",
            "header": "@js:JSON.stringify({'X-State':source.get('state')})", "loginUrl": source["loginUrl"]!,
            "ruleSearch": ["bookList": "$.items[*]", "name": "$.name", "bookUrl": "$.url"]]
        let record = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: record, cookieStorage: jar, stateStore: store, hostFetch: { request, _ in
            try check(request.value(forHTTPHeaderField: "X-Login") == "ready", "script ajax sees freshly saved login headers")
            return ReaderPage(html: "ok", url: request.url!)
        }, fetch: { request in
            try check(request.value(forHTTPHeaderField: "X-State") == "logged-in" && request.value(forHTTPHeaderField: "X-Login") == "ready",
                      "ordinary reading request merges persisted login headers and reevaluated source header")
            return ReaderPage(html: #"{"items":[{"name":"书","url":"/book"}]}"#, url: request.url!)
        })
        try await reader.login()
        let results = try await reader.search("书")
        try check(results.count == 1, "login succeeds before production search")
        let network = ScriptNetwork(base: URL(string: "https://login.invalid")!, headers: [:], headersProvider: {
            try ScriptHeaders.map(source: fields, bindings: ["source": fields], variables: vars, library: "", loader: nil, cookies: jar, interaction: nil, login: true)
        }) { request, _ in
            try check(request.value(forHTTPHeaderField: "X-Login") == "changed", "same VM network reevaluates headers after login mutation")
            return ReaderPage(html: "ok", url: request.url!)
        }
        let output = try await Task.detached {
            try ScriptRuntime.evaluate("source.putLoginHeader('{\"X-Login\":\"changed\"}');java.ajax('/next')", bindings: ["source": fields], variables: vars, network: network, cookies: jar)
        }.value
        try check(output as? String == "ok", "updated login headers affect the immediately following script request")
        print("PASS production login/search and immediate script network header refresh")
    }
}
