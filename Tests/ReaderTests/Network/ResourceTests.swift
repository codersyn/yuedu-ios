import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func resources() async throws {
        let base = URL(string:"https://fixture.invalid")!
        let regex = try ReaderWebOptions(sourceURLRegex:#"https://cdn\.invalid/.*\.bin"#)
        try check(regex.matchesSource("https://cdn.invalid/one.bin") && !regex.matchesSource("https://cdn.invalid/one.bin?extra=1"), "source regex matches the complete resource URL")
        var captured = 0
        let host = ReaderInteraction(present:{ _,_ in },dismiss:{ _ in },notify:{ _ in },automatic:{ request,done in
            do {
                try check(request.web?.sourceURLRegex != nil && request.web?.overrideURLRegex == nil, "sniffing is distinct from navigation interception")
                captured += 1
                let path = request.request.url!.path
                done(.success(ReaderBrowserResult(page:ReaderPage(html:"https://cdn.invalid/\(path.dropFirst()).bin",url:request.request.url!),cookies:request.cookies)))
            } catch { done(.failure(error)) }
        })
        let value = try await Task.detached {
            try ScriptRuntime.evaluate("source.webViewGetSource(null,'/resource',null,'https://cdn\\\\.invalid/.*\\\\.bin')",
                baseURL:base.absoluteString,bindings:["source":["bookSourceUrl":base.absoluteString]],
                cookies:URLSessionConfiguration.ephemeral.httpCookieStorage,interaction:ScriptInteraction(host:host,base:base))
        }.value
        try check(value as? String == "https://cdn.invalid/resource.bin" && captured == 1, "original four-argument resource helper reaches the production browser bridge")
        let observer = try ReaderResourceScript.source(handler:"fixture")
        let observation = try ScriptRuntime.evaluate("""
        var posted=[],window={webkit:{messageHandlers:{fixture:{postMessage:function(v){posted.push(v);}}}}};
        var listener;function PerformanceObserver(fn){listener=fn;this.observe=function(o){};}
        var performance={setResourceTimingBufferSize:function(n){},getEntriesByType:function(t){return [{entryType:'resource',name:'https://cdn.invalid/one.bin'}];}};
        \(observer)
        listener({getEntries:function(){return [{entryType:'resource',name:'https://cdn.invalid/one.bin'},{entryType:'mark',name:'https://cdn.invalid/fake.bin'},{entryType:'resource',name:'https://cdn.invalid/two.bin'}];}});
        posted.map(function(v){return v.url;});
        """) as! [String]
        try check(observation == ["https://cdn.invalid/one.bin","https://cdn.invalid/two.bin"], "observer ignores duplicate and non-resource entries instead of guessing DOM addresses")
        let failure = try await Task.detached {
            let silent = ReaderInteraction(present:{_,_ in},dismiss:{_ in},notify:{_ in},automatic:{_,_ in})
            do {
                _ = try ScriptInteraction(host:silent,base:base,timeout:0.02).webView(URLRequest(url:base),options:regex,storage:URLSessionConfiguration.ephemeral.httpCookieStorage)
                throw NSError(domain:"missing resource accepted",code:1)
            } catch {
                try check(ReaderFailure.classify(error) == .uncertain && error.localizedDescription.contains("未观察"), "unobserved resources never become proven website failure")
                return true
            }
        }.value
        try check(failure, "resource timeout classified")
        let fields: [String:Any] = ["bookSourceUrl":base.absoluteString,"bookSourceName":"自产正文嗅探",
            "searchUrl":"/search", "ruleSearch":["bookList":"$.books","name":"$.name","author":"$.author","bookUrl":"$.url"],
            "ruleBookInfo":["name":"$.name","author":"$.author","tocUrl":"$.toc"],
            "ruleToc":["chapterList":"$.chapters","chapterName":"$.name","chapterUrl":"$.url"],
            "ruleContent":["content":"@js:result+'：'+('自产正文'.repeat(50))","sourceRegex":#"https://cdn\.invalid/.*\.bin"#]]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        var encodedFields = fields
        encodedFields["ruleContent"] = String(decoding:try JSONSerialization.data(withJSONObject:fields["ruleContent"]!),as:UTF8.self)
        let encodedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:encodedFields)).sources[0]
        try check(SourceCompatibility.inspect(encodedSource).contains { $0.field == "ruleContent.sourceRegex" && $0.kind == .review },
                  "stringified original rule group preserves resource platform review")
        let report = await SourceValidator.check(source,keyword:"嗅探书",expectedTitle:"嗅探书",interaction:host,fetch:{ request in
            let value: [String:Any]
            switch request.url!.path {
            case "/search": value = ["books":[["name":"嗅探书","author":"自产作者","url":"/book"]]]
            case "/book": value = ["name":"嗅探书","author":"自产作者","toc":"/toc"]
            default: value = ["chapters":[["name":"第一章","url":"/c1,{'webView':true}"],["name":"第二章","url":"/c2,{'webView':true}"]]]
            }
            return ReaderPage(html:String(decoding:try JSONSerialization.data(withJSONObject:value),as:UTF8.self),url:request.url!)
        })
        try check(report.outcome == .samplePassed && captured == 3, "sourceRegex propagates only for enabled WebView and two chapter results stay distinct")
        print("PASS actual resource entry observer, original helper signature, complete URL matching, uncertain timeout and production content propagation")
    }
}
