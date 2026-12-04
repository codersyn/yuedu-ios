import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func sourceURLs() async throws {
        try URLChecks.run { value, message in try check(value, message) }
        try URLChecks.bridge({ code in try ScriptRuntime.evaluate(code) }, check: { value, message in try check(value, message) })
        let base = URL(string: "https://url-utility.invalid")!
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "URL 全链路夹具",
            "header": #"@js:var ip=source.toURL('https://[::ffff:192.168.001.001%eth0%]:80/p');var query=java.toURL('?x=2','https://EXAMPLE.invalid/dir/book');var jar=java.toURL('../book','jar:https://EXAMPLE.invalid/a.jar!/dir/page');JSON.stringify({'X-URL':String(source.toURL('https://EXAMPLE.invalid:81/a?x=1&x=2').searchParams.get('x').concat('!')),'X-URL-Fields':String(ip.host)+'|'+String(query.pathname)+'|'+String(jar.pathname),'X-URL-Class':String(ip.getClass()===null && query.searchParams.getClass()===null)});"#,
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": #"$.url@js:var u=java.toURL(result,baseUrl);u.origin.concat(u.pathname).concat('?book_id=').concat(u.searchParams.get('book_id'));"#],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": #"$.body@js:var u=source.toURL('../book?sig=%E9%BE%99+%2B',baseUrl);var p=u.searchParams;var old=p.put('sig','换过');if(u.getClass()!==null || p.getClass()!==null)throw Error('URL class');p.extra='附加';p.getClass=function(){return 9};u.origin.concat(u.pathname).concat('|').concat(old).concat('|').concat(p.get('sig')).concat('|').concat(p.extra).concat('|').concat(String(p.getClass())).concat('|').concat(result);"#]
        ]
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-URL") == "2!", "Original toURL query String methods work in dynamic headers")
            try check(request.value(forHTTPHeaderField: "X-URL-Class") == "true", "Original protected URL and query Map class returns reach actual requests")
            try check(request.value(forHTTPHeaderField: "X-URL-Fields") == "[::ffff:192.168.001.001%eth0%]|/dir/book|https://EXAMPLE.invalid/a.jar!/book", "Original Android IPv6, query-only and jar relative path reach actual requests")
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value = ["books": [["name": "地址测试书", "author": "作者", "url": "/book?book_id=7&sig=%E9%BE%99+%2B"]]]
            case "/book":
                try check(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first?.value == "7", "Parsed original query builds the actual book request")
                value = ["name": "地址测试书", "author": "作者", "toc": "/toc"]
            case "/toc": value = ["chapters": [["name": "第一章", "url": "/read/1"], ["name": "第二章", "url": "/read/2"]]]
            default: value = ["body": String(repeating: "正确地址正文" + request.url!.lastPathComponent, count: 40)]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source, fetch: fetch)
        let books = try await reader.search("地址测试书"), chapters = try await reader.chapters(books[0])
        let text = try await reader.content(chapters[0])
        try check(text == "https://url-utility.invalid/book|龙 +|换过|附加|9|" + String(repeating: "正确地址正文1", count: 40), "Actual body uses relative URL, decoded query, old/new Java String Map values and original property/method shadowing")
        let report = await SourceValidator.check(source, keyword: "地址测试书", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "Original URL flow passes identity and two distinct chapters")
        try check(!SourceCompatibility.inspect(source).contains { $0.kind == .unsupported && $0.detail.contains("toURL") }, "Implemented URL signature is removed from missing-host findings")
        print("PASS production toURL headers, parsed book requests, relative/query/String/Map body and identity/two-chapter checking")
        for code in [
            #"try{java.toURL('https://a.invalid/'+ 'a'.repeat(65537));}catch(e){}result;"#,
            #"try{for(var i=0;i<513;i++)java.toURL('https://a.invalid');}catch(e){}result;"#,
            #"try{java.toURL('https://a.invalid/'+String.fromCharCode(0xd800));}catch(e){}result;"#,
            #"try{java.toURL('jar:'.repeat(34)+'file:/tmp/a.jar'+'!/a'.repeat(34));}catch(e){}result;"#,
            #"try{java.toURL('https://a.invalid/?x=1').searchParams.put(1,2);}catch(e){}result;"#,
            #"try{var p=java.toURL('https://a.invalid/?x=1').searchParams;for(var i=0;i<65537;i++)p.extra='x';}catch(e){}result;"#,
            #"try{var p=java.toURL('https://a.invalid/?x=1').searchParams;p.getClass=new Function('return '+JSON.stringify('x'.repeat(4194305)));}catch(e){}result;"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let bad = try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0]
            let failed = await SourceValidator.check(bad, keyword: "地址测试书", fetch: fetch)
            try check(failed.outcome == .compatibility && failed.stage == "正文第 1 章", "Caught URL limits and explicit protocol/Map/reflection gaps retain engine body evidence")
        }
        var protectedClass = fields; protectedClass["ruleContent"] = ["content": #"$.body@js:try{java.toURL('https://a.invalid').getClass();}catch(e){}result;"#]
        let protectedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: protectedClass)).sources[0]
        let protectedReport = await SourceValidator.check(protectedSource, keyword: "地址测试书", fetch: fetch)
        try check(protectedReport.outcome == .samplePassed, "Original valid URL getClass input no longer produces false compatibility evidence")
        for code in [
            #"java.toURL('https://a.invalid').getClass(1)"#,
            #"java.toURL('https://a.invalid').getClass.call({})"#,
            #"java.toURL('https://a.invalid').getClass().getName()"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let failed = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "地址测试书", fetch: fetch)
            try check(failed.outcome == .uncertain && failed.stage == "正文第 1 章", "Original URL access error is ordinary uncertainty, not a false compatibility gap")
            changed["ruleContent"] = ["content": "$.body@js:try{" + code + "}catch(e){result};"]
            let recovered = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "地址测试书", fetch: fetch)
            try check(recovered.outcome == .samplePassed, "Ordinary protected URL access errors remain recoverable with two valid bodies")
        }
        var malformed = fields; malformed["ruleContent"] = ["content": #"$.body@js:java.toURL('https://a.invalid/?flag').host"#]
        let invalid = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: malformed)).sources[0], keyword: "地址测试书", fetch: fetch)
        try check(invalid.outcome == .uncertain && invalid.stage == "正文第 1 章", "Original malformed query preserves uncertain data cause instead of a dead website")
        var bom = fields; bom["ruleContent"] = ["content": #"$.body@js:java.toURL('\ufeffhttps://a.invalid').host"#]
        let bomFailure = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: bom)).sources[0], keyword: "地址测试书", fetch: fetch)
        try check(bomFailure.outcome == .uncertain && bomFailure.stage == "正文第 1 章", "Original invalid BOM prefix is preserved by the raw URL bridge")
        var caught = fields; caught["ruleContent"] = ["content": #"$.body@js:try{java.toURL('https://a.invalid/?flag')}catch(e){result}"#]
        let recovered = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: caught)).sources[0], keyword: "地址测试书", fetch: fetch)
        try check(recovered.outcome == .samplePassed, "Ordinary original URL parsing failure remains recoverable with valid body")
        for address in ["https://[::10000]/p", "mailto:a@example.invalid", "jrt:/java.base", "jar:unknown:abc!/a", "url:jar:file:/tmp/a.jar!/b", "https://a.invalid:+80/p"] {
            let literal = String(decoding: try JSONSerialization.data(withJSONObject: [address]), as: UTF8.self)
            var failedFields = fields; failedFields["ruleContent"] = ["content": "$.body@js:java.toURL(" + literal + "[0]).pathname;"]
            let failedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: failedFields)).sources[0]
            let failure = await SourceValidator.check(failedSource, keyword: "地址测试书", fetch: fetch)
            try check(failure.outcome == .uncertain && failure.stage == "正文第 1 章", "Original protocol/address errors are uncertain, not an engine gap or dead website")
            failedFields["ruleContent"] = ["content": "$.body@js:try{java.toURL(" + literal + "[0])}catch(e){result};"]
            let recoveredSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: failedFields)).sources[0]
            let recovery = await SourceValidator.check(recoveredSource, keyword: "地址测试书", fetch: fetch)
            try check(recovery.outcome == .samplePassed, "Original malformed protocol/IPv6 errors can recover without false engine evidence")
        }
        print("PASS URL limits and caught explicit gaps; malformed query stays uncertain and ordinary failure can recover")
    }
}
