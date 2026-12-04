import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func javaStrings() async throws {
        var fields: [String: Any] = [
            "bookSourceUrl": "https://string-utility.invalid", "bookSourceName": "Java 字符串全链路夹具",
            "header": #"@js:var S=Packages.java.lang.String,s=new S('  abc😀abc  ').trim(),u=new S('a😀b');JSON.stringify({'X-String':String(s.substring(0,3).concat(':').concat(new S('abc').hashCode()).concat(':').concat(s.indexOf(0x1f600)).concat(':').concat(s.lastIndexOf('abc'))),'X-String-Identity':String(s.replace('abc','abc')===s),'X-Points':[u.codePointAt(1),u.codePointBefore(3),u.codePointCount(0,u.length()),u.offsetByCodePoints(1,1),u.compareTo(new S('a😀c'))].join(':'),'X-Cases':[new S('İ').equalsIgnoreCase('i'),new S('ΟΣ').equalsIgnoreCase('οσ'),new S('aİß').regionMatches(true,1,'iß',0,2),new S('\u1c89').compareToIgnoreCase('\u1c8a'),new S('\ud801\udc00').equalsIgnoreCase('\ud801\udc28')].join(':'),'X-Space':[new S('\u180e').isBlank(),new S('\ufeff').isBlank(),String(new S('\u180e abc\u3000').strip()),String(new S('x').repeat(3))].join(':')});"#,
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name@js:var S=Packages.java.lang.String;S(S(result).toCharArray()).strip()", "author": "$.author", "bookUrl": "$.url@js:var s=new Packages.java.lang.String(result);s.substring(s.offsetByCodePoints(0,1))"],
            "ruleBookInfo": ["name": "$.name@js:var S=Packages.java.lang.String;S.valueOf(S(result).toCharArray()).strip()", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name@js:new Packages.java.lang.String(result).strip().replace(32,95)", "chapterUrl": "$.url"],
            "ruleContent": ["content": #"$.body@js:var S=Packages.java.lang.String,s=new S(result).stripLeading().stripTrailing();if(!s.regionMatches(0,'前缀|',0,3)||!new S('ΟΣ').equalsIgnoreCase('οσ'))throw new Error('错误的原字符比较');var out=s.subSequence(s.indexOf('|')+1,s.offsetByCodePoints(s.length(),-3)).replace('占位','正确').replace('😀','[表情]').concat(new S('|').repeat(1)).concat(new S('abc').hashCode());S.copyValueOf(out.toCharArray());"#]
        ]
        let arrayHeader = #"var a=u.toCharArray(),b=new S('----').getBytes(),r=new S('中😀A').getBytes(0,4,b,0);var copied=new S('----').toCharArray();u.getChars(0,4,copied,0);"#
        fields["header"] = (fields["header"] as! String).replacingOccurrences(of: "JSON.stringify({", with: arrayHeader + "JSON.stringify({'X-Arrays':[a.length,a[1],a[2],String(S(a,0,1)),b.join(','),r===undefined,String(S(copied))==='a😀b',new S('\\ud800').getBytes()[0]].join(':'),")
        func body(_ chapter: String) -> String { String(repeating: "字符串占位正文" + chapter, count: 40) + "😀" }
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-String") == "abc:96354:3:5", "Java trim, UTF-16 indices, substring, concat and hash build actual dynamic headers")
            try check(request.value(forHTTPHeaderField: "X-String-Identity") == "false", "Matched CharSequence replacement retains the measured distinct returned object")
            try check(request.value(forHTTPHeaderField: "X-Points") == "128512:128512:3:3:-1", "Original code points, backward reads, counts, offsets and UTF-16 comparison reach actual headers")
            try check(request.value(forHTTPHeaderField: "X-Cases") == "true:true:true:0:false", "Original Android case mappings, region comparison, Unicode 16 and char-based supplementary behavior reach actual headers")
            try check(request.value(forHTTPHeaderField: "X-Space") == "true:false:abc:xxx", "Original Android whitespace exclusions and repetition reach actual dynamic headers")
            try check(request.value(forHTTPHeaderField: "X-Arrays") == "4:55357:56832:a:45,61,0,65:true:true:63", "Typed char arrays, low-byte copy, void return and malformed UTF-8 replacement reach actual dynamic headers")
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value = ["books": [["name": "\u{180e}　字符串书　\u{180e}", "author": "作者", "url": "😀/book/7"]]]
            case "/book/7": value = ["name": "\u{180e}　字符串书　\u{180e}", "author": "作者", "toc": "/toc"]
            case "/toc": value = ["chapters": [["name": "　第一 章　", "url": "/read/1"], ["name": "　第二 章　", "url": "/read/2"]]]
            case "/read/1", "/read/2": value = ["body": "\u{180e}前缀|" + body(request.url!.lastPathComponent) + "|尾部　"]
            default: throw NSError(domain: "Java String produced an incorrect actual request", code: 1)
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source, fetch: fetch)
        let books = try await reader.search("字符串书"), chapters = try await reader.chapters(books[0])
        try check(books[0].title == "字符串书" && chapters.map(\.title) == ["第一_章", "第二_章"], "Actual search/detail/catalog preserve Java String values and numeric char replacement")
        let text = try await reader.content(chapters[0])
        try check(text == String(repeating: "字符串正确正文1", count: 40) + "[表情]|96354", "Actual body strips markers and performs literal sequence replacement")
        let report = await SourceValidator.check(source, keyword: "字符串书", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "Java String flow passes title/author identity and two distinct chapter bodies")
        print("PASS production Java String headers, actual book URL, search/detail/catalog and literal body with identity/two-chapter checking")

        var supported = fields
        supported["ruleContent"] = ["content": #"$.body@js:try{new Packages.java.lang.String(result).replaceAll('正文','text');}catch(e){}result;"#]
        let supportedReport = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: supported)).sources[0], keyword: "字符串书", fetch: fetch)
        try check(supportedReport.outcome == .samplePassed, "Original replaceAll input now executes and no longer reports an engine gap")

        for code in [
            #"try{new Packages.java.lang.String('x'.repeat(4194305));}catch(e){}result;"#,
            #"try{var S=Packages.java.lang.String;for(var i=0;i<4097;i++)new S('x');}catch(e){}result;"#,
            #"try{var S=Packages.java.lang.String,s=new S('x'.repeat(1048576));for(var i=0;i<17;i++)s.substring(1);}catch(e){}result;"#,
            #"try{var S=Packages.java.lang.String,s=new S('x'.repeat(1048576));for(var i=0;i<65;i++)s.indexOf('y');}catch(e){}result;"#,
            #"try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<63;i++)s.indexOf('y');s.codePointCount(0,s.length());}catch(e){}result;"#,
            #"try{new Packages.java.lang.String('ab').replace('b','x'.repeat(4194304));}catch(e){}result;"#,
            #"try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<63;i++)s.indexOf('y');s.equalsIgnoreCase(s);}catch(e){}result;"#,
            #"try{Packages.java.lang.String.format('未接通');}catch(e){}result;"#,
            #"try{new Packages.java.lang.String('x').repeat(4194305);}catch(e){}result;"#,
            #"try{new Packages.java.lang.String('xx').repeat(2147483647);}catch(e){}result;"#,
            #"try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<5;i++)s.repeat(4);}catch(e){}result;"#,
            #"try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<63;i++)s.indexOf('y');s.strip();}catch(e){}result;"#,
            #"try{new Packages.java.lang.String('x'.repeat(1048577)).toCharArray();}catch(e){}result;"#,
            #"try{new Packages.java.lang.String('中'.repeat(400000)).getBytes();}catch(e){}result;"#,
            #"try{var s=new Packages.java.lang.String('');for(var i=0;i<4097;i++)s.toCharArray();}catch(e){}result;"#,
            #"try{var s=new Packages.java.lang.String('x'.repeat(1048576));for(var i=0;i<17;i++)s.toCharArray();}catch(e){}result;"#,
            #"try{new Packages.java.lang.String('x').getChars(0,1,Array(1048577).fill(0),0);}catch(e){}result;"#,
            #"try{while(true){}}catch(e){}result;"#,
            #"({toJSON:function(){while(true){}}});"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let failure = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "字符串书", fetch: fetch)
            try check(failure.outcome == .compatibility && failure.stage == "正文第 1 章", "Caught String limits and remaining regex/reflection gaps retain engine evidence in the actual body stage")
        }
        for code in [
            #"try{new Packages.java.lang.String(result).getClass();}catch(e){}result;"#,
            #"try{new Packages.java.lang.String('x').toCharArray().getClass();}catch(e){}result;"#
        ] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:" + code]
            let report = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "字符串书", fetch: fetch)
            try check(report.outcome == .samplePassed, "Original reader protected Class return no longer reports a reflection gap")
        }
        for expression in ["substring(-1)", "contains(null)", "startsWith('x',null)", "replace(-1,98)", "trim(1)", "codePointAt(-1)", "codePointBefore(0)", "codePointCount(3,1)", "offsetByCodePoints(0,-1)", "compareTo([])", "regionMatches(1,0,'x',0,1)", "compareToIgnoreCase(null)", "equalsIgnoreCase()", "repeat(-1)", "repeat(null)", "repeat(1,2)", "strip(1)", "isBlank(1)", "getBytes('UTF-8',1)", "getBytes(null)", "getChars(-1,1,null,0)", "getBytes(0,1,null,0)", "toCharArray(1)", "toCharArray().missingMethod()"] {
            var changed = fields; changed["ruleContent"] = ["content": "$.body@js:new Packages.java.lang.String(result)." + expression]
            let failure = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "字符串书", fetch: fetch)
            try check(failure.outcome == .uncertain && failure.stage == "正文第 1 章", "Ordinary String argument/bounds errors cannot be called a broken website or engine gap")
            changed["ruleContent"] = ["content": "$.body@js:try{new Packages.java.lang.String(result)." + expression + "}catch(e){result};"]
            let recovery = await SourceValidator.check(try SourcePack.decode(JSONSerialization.data(withJSONObject: changed)).sources[0], keyword: "字符串书", fetch: fetch)
            try check(recovery.outcome == .samplePassed, "Original recoverable String errors can return a valid source body")
        }
        print("PASS caught Java String input/object/output/work limits and explicit gaps; ordinary argument failure/recovery stays distinct")
    }
}
