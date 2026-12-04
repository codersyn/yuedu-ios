import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func javaSplits() async throws {
        let fields: [String: Any] = [
            "bookSourceUrl": "https://string-split.invalid", "bookSourceName": "原 String 分隔全链路夹具",
            "header": #"@js:var S=Packages.java.lang.String,a=S('a::b:').split(':'),b=S('x.y..').split('\\.'),e=S(':').split(':');JSON.stringify({'X-Split':[a.length,Array.isArray(a),a.join('|'),b.length,e===S('::').split(':'),e.equals(S(':').split(':')),S('😀:x').split(':')[0].charAt(0)].join(':')});"#,
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name@js:Packages.java.lang.String(result).split(':',2)[1]", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name@js:Packages.java.lang.String(result).split(':',2)[1]", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": #"$.name@js:Packages.java.lang.String(result).split('\\.')[1]"#, "chapterUrl": "$.url"],
            "ruleContent": ["content": #"$.body@js:Packages.java.lang.String(result).split('\\|',3)[1]"#]
        ]
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-Split") == "3:false:a||b:2:true:true:55357", "Original String[] type, limit/trailing empties, shared array and UTF-16 reach actual dynamic headers")
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value = ["books": [["name": "类别:分隔书", "author": "作者", "url": "/book/1"]]]
            case "/book/1": value = ["name": "类别:分隔书", "author": "作者", "toc": "/toc"]
            case "/toc": value = ["chapters": [["name": "一.第一章", "url": "/read/1"], ["name": "二.第二章", "url": "/read/2"]]]
            case "/read/1", "/read/2": value = ["body": "标记|" + String(repeating: "真实分隔正文" + request.url!.lastPathComponent, count: 40) + "|尾部"]
            default: throw NSError(domain: "String.split produced an incorrect request", code: 1)
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source, fetch: fetch)
        let books = try await reader.search("分隔书"), chapters = try await reader.chapters(books[0])
        try check(books[0].title == "分隔书" && chapters.map(\.title) == ["第一章", "第二章"], "Original split Java String elements reach actual book identity and chapter names")
        let text = try await reader.content(chapters[0])
        try check(text == String(repeating: "真实分隔正文1", count: 40), "Literal quoted metacharacter and positive limit extract actual body")
        let report = await SourceValidator.check(source, keyword: "分隔书", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "Original fastSplit flow passes title/author identity and two distinct bodies")
        print("PASS production Android fastSplit, typed String[] headers/book identity/catalog and two chapter bodies")

        // The original unsupported-regex input now has a real Android implementation.
        var supported = fields
        supported["ruleContent"] = ["content": #"$.body@js:try{Packages.java.lang.String(result).split('[|]');}catch(e){}result;"#]
        let supportedReport = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: supported)).sources[0], keyword: "分隔书", fetch: fetch)
        try check(supportedReport.outcome == .samplePassed, "Original complex split input no longer reports an engine gap")

        for code in [
            #"try{Packages.java.lang.String(':'.repeat(1048576)).split(':',-1);}catch(e){}result;"#,
            #"try{var s=Packages.java.lang.String('x');for(var i=0;i<4097;i++)s.split(':');}catch(e){}result;"#,
            #"try{var a=Packages.java.lang.String('x').split(':');for(var i=0;i<17;i++)a[0]='x'.repeat(1048576);}catch(e){}result;"#,
            #"try{var s=Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<33;i++)s.split(':');}catch(e){}result;"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let failure = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "分隔书", fetch: fetch)
            try check(failure.outcome == .compatibility && failure.stage == "正文第 1 章", "Caught regex/reflection gaps and split allocation/object/text/work limits retain actual engine evidence")
        }
        for code in [
            #"try{Packages.java.lang.String(result).split(':')[0].getClass();}catch(e){}result;"#,
            #"try{Packages.java.lang.String(result).split(':').getClass();}catch(e){}result;"#,
            #"({toJSON:function(){try{Packages.java.lang.String('x').split(':').getClass();}catch(e){}return result}});"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let report = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "分隔书", fetch: fetch)
            try check(report.outcome == .samplePassed, "Original reader String and array protected Class return, including JSON conversion")
        }
        for code in [
            #"Packages.java.lang.String(result).split('[')"#,
            #"Packages.java.lang.String(result).split(null)"#,
            #"Packages.java.lang.String(result).split(':',null)"#,
            #"Packages.java.lang.String(result).split(':',true)"#,
            #"Packages.java.lang.String(result).split(':',0,1)"#,
            #"Packages.java.lang.String(result).split(':').missingMethod()"#,
            #"var a=Packages.java.lang.String(result).split(':');a[-1]='x';"#,
            #"var a=Packages.java.lang.String(result).split(':');a[a.length]='x';"#,
            #"var a=Packages.java.lang.String(result).split(':');Packages.java.lang.String(a,0,1)"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let failure = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "分隔书", fetch: fetch)
            try check(failure.outcome == .uncertain && failure.stage == "正文第 1 章", "Original ordinary String[] parameter/member/write error is not a website or engine failure")
            changed["ruleContent"] = ["content": "$.body@js:try{" + code + "}catch(e){result};"]
            let recovery = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "分隔书", fetch: fetch)
            try check(recovery.outcome == .samplePassed, "Original recoverable split or typed array error can restore a valid body")
        }
        print("PASS production split failure classification/catch budgets and ordinary String[] error recovery")
    }
}
