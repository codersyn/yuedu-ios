import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func javaRegex() async throws {
        let fields: [String: Any] = [
            "bookSourceUrl": "https://android-regex.invalid", "bookSourceName": "Android 正则全链路夹具",
            "header": #"@js:var S=Packages.java.lang.String,P=Packages.java.util.regex.Pattern;var m=P.compile('(?<x>a+)').matcher('bbaaac');var h=[S('ab').matches('(a|ab)'),m.find(),String(m.group('x')),m.start(),m.end(),Array.isArray(S('a1b2').split('[0-9]+')),S('\ud800').matches('.')].join(':');var r=m.toMatchResult();m.usePattern(P.compile('b+'));JSON.stringify({'X-Regex':h,'X-Regex-State':[String(r.group()),r.start(),r.end(),m.find(),m.start(),String(m.group())].join(':')});"#,
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": #"$.name@js:Packages.java.lang.String(result).replaceFirst('^分类[0-9]+：','')"#, "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": #"$.name@js:Packages.java.lang.String(result).replaceAll('^分类[0-9]+：','')"#, "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": #"$.name@js:Packages.java.lang.String(result).split('[0-9]+：')[1]"#, "chapterUrl": "$.url"],
            "ruleContent": ["content": #"$.body@js:var P=Packages.java.util.regex.Pattern,m=P.compile('(.*)').matcher(Packages.java.lang.String(result).replaceAll('^前缀：|：后缀$',''));m.matches();var r=m.toMatchResult();m.reset('ignored');r.group(1);"#]
        ]
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-Regex") == "true:true:aaa:2:5:false:true", "Android matches, named captures, UTF-16 and String[] reach actual headers")
            try check(request.value(forHTTPHeaderField: "X-Regex-State") == "aaa:2:5:true:0:bb", "Immutable snapshots and original Android usePattern reach actual headers")
            let object: [String: Any]
            switch request.url!.path {
            case "/search": object = ["books": [["name": "分类123：正则书", "author": "作者", "url": "/book"]]]
            case "/book": object = ["name": "分类123：正则书", "author": "作者", "toc": "/toc"]
            case "/toc": object = ["chapters": [["name": "1：第一章", "url": "/read/1"], ["name": "2：第二章", "url": "/read/2"]]]
            case "/read/1", "/read/2": object = ["body": "前缀：" + String(repeating: "实际正则正文" + request.url!.lastPathComponent, count: 40) + "：后缀"]
            default: throw NSError(domain: "Regex flow unexpected request", code: 1)
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self), url: request.url!)
        }
        func validate(_ content: String?) async throws -> SourceCheckReport {
            var copy = fields
            if let content { copy["ruleContent"] = ["content": "$.body@js:" + content] }
            return await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: copy)).sources[0], keyword: "正则书", fetch: fetch)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source, fetch: fetch)
        let books = try await reader.search("正则书")
        let chapters = try await reader.chapters(books[0])
        try check(books[0].title == "正则书" && chapters.map(\.title) == ["第一章", "第二章"], "Actual regex Java returns preserve identity and catalog")
        let body = try await reader.content(chapters[0])
        try check(body == String(repeating: "实际正则正文1", count: 40), "Actual regex replacement extracts the correct body")
        let report = try await validate(nil)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "Android regex flow verifies identity and two distinct chapter bodies")
        print("PASS production Android regex headers/book identity/catalog and two distinct bodies")

        for code in [
            #"Packages.java.lang.String(result).matches('[')"#,
            #"Packages.java.lang.String(result).replaceAll('.', '${missing}')"#,
            #"Packages.java.util.regex.Pattern.compile('(a)').matcher(result).group(1)"#,
            #"Packages.java.util.regex.Pattern.compile('(a)').matcher(result).toMatchResult()"#,
            #"Packages.java.util.regex.Pattern.compile('(a)').matcher(result).usePattern(null)"#,
            #"Packages.java.util.regex.Pattern.compile('(a)').matcher(result).reset(undefined)"#
        ] {
            let failure = try await validate(code)
            try check(failure.outcome == .uncertain && failure.stage == "正文第 1 章", "Ordinary regex syntax/template/state errors do not mark a website invalid")
            let recovery = try await validate("try{" + code + "}catch(e){result}")
            try check(recovery.outcome == .samplePassed, "Ordinary Java regex errors can recover without engine evidence")
        }
        for code in StringRegexChecks.boundaryInputs {
            let failure = try await validate("try{" + code + "}catch(e){}result;")
            try check(failure.outcome == .compatibility && failure.stage == "正文第 1 章", "Caught native regex limits retain production engine evidence")
        }
        let conversion = try await validate(#"({toJSON:function(){try{Packages.java.util.regex.Pattern.compile('a'.repeat(8193));}catch(e){}return result}})"#)
        try check(conversion.outcome == .compatibility && conversion.stage == "正文第 1 章", "Regex limit in JSON conversion is remembered")
        print("PASS production Android regex ordinary errors/recovery and caught resource classification")
    }
}
