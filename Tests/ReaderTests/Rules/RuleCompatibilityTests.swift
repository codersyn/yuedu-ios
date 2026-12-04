import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func ruleCompatibility() async throws {
        let base = URL(string: "https://fixture.invalid/")!
        let object: [String: Any] = ["limit": 2, "items": [
            ["id": 1, "flag": false, "name": "Alpha", "tags": ["S"], "null": NSNull()],
            ["id": 2, "flag": true, "name": "beta", "tags": ["M", "L"]],
            ["id": 3, "name": "a]b", "tags": []]
        ]]
        let cases: [(String, [Int])] = [
            ("$.items[?(@.flag)].id", [1, 2]),
            ("$.items[?(@.flag == false)].id", [1]),
            ("$.items[?(@.null == null)].id", [1]),
            ("$.items[?(!@.null)].id", [2, 3]),
            ("$.items[?(@.id >= $.limit && !@.null)].id", [2, 3]),
            ("$.items[?((@.id == 1 || @.id == 2) && @.flag == true)].id", [2]),
            ("$.items[?(@.id == '1')].id", [1]),
            ("$.items[?(@.id === '1')].id", []),
            ("$.items[?(@.id == true)].id", []),
            ("$.items[?(@.id in [1,3])].id", [1, 3]),
            ("$.items[?(@.id nin [1,3])].id", [2]),
            ("$.items[?(@.tags subsetof ['S','M','L'])].id", [1, 2, 3]),
            ("$.items[?(@.tags anyof ['M','L'])].id", [2]),
            ("$.items[?(@.tags noneof ['M','L'])].id", [1, 3]),
            ("$.items[?(@.tags size 2)].id", [2]),
            ("$.items[?(@.tags empty true)].id", [3]),
            ("$.items[?(@.name =~ /alpha/i)].id", [1]),
            ("$.items[?(@.flag =~ /false/)].id", [1]),
            ("$.items[?(@.name =~ /a[\\]]b/)].id", [3]),
            ("$.items[?(@.name contains ']')].id", [3]),
            ("$..[?(@.flag)].id", [1, 2])
        ]
        let cache = JSONPathCache(maximumEntries: 4, maximumBytes: 8192)
        for (path, expected) in cases {
            let direct = try JSONPath.query(path, in: object) as? [Int]
            let cached = try JSONPath.query(path, in: object, cache: cache) as? [Int]
            try check(direct == expected && cached == direct, "filter semantics and cache agreement: " + path)
        }
        try check(cache.count == 4, "compiled plan cache evicts within its entry bound")
        try check(JSONPath.query("$['a\\'b']", in: ["a'b": 1]) as? [Int] == [1], "escaped property key")
        try check(JSONPath.query("$['a','b'].id", in: ["a": ["id": 1], "b": ["id": 2]]) as? [Int] == [1, 2], "nonterminal property union preserves declaration order")
        let mapped = try JSONPath.query("$['a','absent','b']", in: ["a": 1, "b": NSNull(), "other": 3], cache: cache)
        let map = mapped.first as? [String: Any]
        try check(mapped.count == 1 && map?.count == 2 && map?["a"] as? Int == 1 && map?["b"] is NSNull, "terminal property union merges existing keys and retains explicit null")
        let missing = try JSONPath.query("$['absent','missing']", in: ["a": 1]).first as? [String: Any]
        try check(missing?.isEmpty == true, "all missing terminal properties produce an empty map")
        let rows = try JSONPath.query("$[*]['name','id']", in: [["name": "甲", "id": 1], ["id": 2]]) as? [[String: Any]]
        try check(rows?.count == 2 && rows?[0]["name"] as? String == "甲" && rows?[1].count == 1, "indefinite parent path produces one merged map per object")
        try check(JSONPath.selectsEmptyArray("$.items[?(@.id < 0)]", in: object), "real filtered empty result is recognized")
        try check(!JSONPath.selectsEmptyArray("$.absent[?(@.id < 0)]", in: object), "missing response branch is not a legitimate empty result")
        try check(JSONPath.query("$.items[?(@.tags.length() > 0)].id", in: object) as? [Int] == [1, 2], "array length function inside filter")
        try check(JSONPath.query("$.items[0:3:2].id", in: object) as? [Int] == [1, 2, 3], "original slice parser ignores additional numeric fields")
        for path in ["$.items[?(@.id ==)]", "$.items[?(@.id + 1)]", "$.items[?(@.name =~ /x/unknown)]"] {
            do { _ = try JSONPath.query(path, in: object, cache: cache); throw NSError(domain: "unsupported filter accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        let oversized: [Any] = Array(repeating: ["id": 1], count: 30000)
        do { _ = try JSONPath.query("$[?(@.id == 1)]", in: oversized); throw NSError(domain: "filter exceeded operation/output bound", code: 1) }
        catch ReaderError.unsupported { }
        let changing = JSONPathCache()
        try check(JSONPath.query("$.name", in: ["name":"甲"], cache: changing) as? [String] == ["甲"], "initial cache input")
        try check(JSONPath.query("$.name", in: ["name":"乙"], cache: changing) as? [String] == ["乙"], "syntax cache never caches response values")
        print("PASS bounded JSONPath filters, existence/null/type rules, logical/recursive/membership/regex expressions and cache equivalence")

        let html = try HTMLRules.document("<p>&amp;amp;</p><a href='chapter'>甲</a>", base: base)
        try check(HTMLRules.string("@js:java.getString('p@text')", in: html) == "&", "default HTML 4 unescape")
        try check(HTMLRules.string("@js:java.getString('p@text',false)", in: html) == "&amp;", "Boolean second argument disables entity unescape")
        try check(HTMLRules.string("@js:java.getString('a@href',true)", in: html) == "chapter", "Boolean second argument is not a URL flag")
        try check(HTMLRules.string("@js:java.getString('a@href',null,true)", in: html) == base.appendingPathComponent("chapter").absoluteString, "URL flag is the third argument")
        try check(HTMLRules.string("@js:java.getString('p@text','<p>显式内容</p>')", in: html) == "显式内容", "explicit HTML content does not mutate current content")
        try check(HTMLRules.string("@js:java.getString('name',{name:'对象内容'})", in: html) == "对象内容", "NativeObject uses direct property access")
        try check(HTMLRules.string("@js:java.getString('$.name',{name:'对象内容'})", in: html).isEmpty, "NativeObject is not silently reinterpreted as JSON text")
        try check(HTMLRules.string("@js:java.getString('$.name',JSON.stringify({name:'JSON 内容'}))", in: html) == "JSON 内容", "explicit JSON text")
        try check(HTMLRules.string("@js:java.setContent({name:'新对象'}).getString('name')", in: html) == "新对象", "setContent retains the native object kind")
        try check(HTMLRules.string("a@text@js:java.getString('p@text',false)", in: html) == "&amp;", "java parser uses src rather than preceding result")
        try check(HTMLRules.string("@js:java.setContent('<p>新</p>');result.includes('chapter')", in: html) == "true", "setContent preserves already-bound result")
        try check(HTML4Entities.unescape("&apos; &copy; &nbsp; &#65; &#x42;") == "&apos; © \u{00a0} A B", "HTML 4 membership excludes HTML 5-only apos")
        try check(HTML4Entities.unescape("&lang;&rang;&#128;&#0;") == "\u{2329}\u{232a}\u{0080}\u{0000}", "HTML 4 angle brackets and numeric references avoid HTML 5 substitutions")
        do { _ = try HTML4Entities.unescape("&#xD800;"); throw NSError(domain: "unrepresentable entity accepted", code: 1) }
        catch ReaderError.unsupported { }
        let list = try HTMLRules.evaluate("java.getStringList('values',{values:['第一行\\n第二行','末项']})", result:"", root:html, context:RuleContext()) as? [String]
        try check(list == ["第一行\n第二行", "末项"], "list content retains embedded newlines")
        let urls = try HTMLRules.evaluate("java.getStringList('a@href','<a href=chapter></a><a href=chapter></a><a href=javascript:void(0)></a>',true)", result:"", root:html, context:RuleContext()) as? [String]
        try check(urls == [base.appendingPathComponent("chapter").absoluteString], "URL list resolution and deduplication")
        do { _ = try HTMLRules.string("@js:java.getString('href',{href:'data:text/plain,body'},true)",in:html); throw NSError(domain:"unsupported URL protocol accepted",code:1) }
        catch ReaderError.unsupported { }
        try check(ScriptRuntime.evaluate("java.getStringList('')") == nil, "empty rule returns the original null list")
        print("PASS original getString/getStringList overloads, HTML 4 unescape, explicit inputs, src/result isolation and URL lists")

        let library = #"{"z-first":"https://libs.invalid/one.js","a-second":"https://libs.invalid/two.js"}"#
        var requested: [String] = []
        let loader = ScriptLibraryLoader { request, timeout in
            try check(request.allHTTPHeaderFields?.isEmpty != false && timeout <= 10, "library requests carry no source headers and have bounded timeout")
            requested.append(request.url!.path)
            return ReaderPage(html: request.url!.path == "/one.js" ? "var trace=['first'];" : "trace.push('second');function decorate(x){return x;}", url:request.url!)
        }
        for _ in 0..<3 {
            try check(ScriptRuntime.evaluate("trace.join(',')", library:library, libraryLoader:loader) as? String == "first,second", "library declaration order and fresh VM")
        }
        try check(requested == ["/one.js", "/two.js"], "remote library code downloaded once per session")
        let independent = ScriptLibraryLoader { request, _ in
            ReaderPage(html:"var trace=['isolated'];function decorate(x){return x;}", url:request.url!)
        }
        try check(ScriptRuntime.evaluate("trace.join(',')", library:library, libraryLoader:independent) as? String == "isolated", "independent source cache")
        let rejected = ScriptLibraryLoader { request, _ in ReaderPage(html:"denied", url:request.url!, status:403) }
        do { _ = try ScriptRuntime.evaluate("1", library:library, libraryLoader:rejected); throw NSError(domain:"library failure ignored",code:1) }
        catch ReaderError.rule(let field, let underlying) { try check(field == "jsLib.z-first" && ReaderFailure.classify(underlying) == .response, "library error keeps its field and cause") }
        let oversizedLoader = ScriptLibraryLoader { request, _ in ReaderPage(html:String(repeating:"a",count:256*1024+1),url:request.url!) }
        do { _ = try oversizedLoader.resolve(library); throw NSError(domain:"large library accepted",code:1) }
        catch ReaderError.rule(_, let underlying) { try check(ReaderFailure.classify(underlying) == .engine,"library execution size boundary") }
        let inline = "{var trace=['inline'];}trace.push('block');"
        try check(ScriptRuntime.evaluate("trace.join(',')", library:inline) as? String == "inline,block", "a JS block is not misclassified as a resource mapping")
        var attempts = 0
        let bounded = ScriptLibraryLoader { request, _ in attempts += 1; throw URLError(.timedOut) }
        for _ in 0..<8 {
            do { _ = try bounded.resolve(library); throw NSError(domain:"timeout accepted",code:1) }
            catch ReaderError.rule(_, let underlying) { try check(ReaderFailure.classify(underlying) == .network, "download timeout remains a network observation") }
        }
        do { _ = try bounded.resolve(library); throw NSError(domain:"download limit accepted",code:1) }
        catch ReaderError.rule(_, let underlying) { try check(ReaderFailure.classify(underlying) == .engine && attempts == 8, "attempt limit does not make a ninth request") }
        print("PASS ordered remote JS libraries, per-source code cache, no credential headers and typed HTTP/size failures")

        let fields: [String: Any] = [
            "bookSourceUrl":base.absoluteString,"bookSourceName":"原规则兼容夹具","jsLib":library,
            "header":"@js:({'X-Fixture':trace.join(',')})", "searchUrl":"/search",
            "ruleSearch":["bookList":"items[?(@.enabled == true)]", "name":"$.name@js:decorate(result)", "author":"$.author", "bookUrl":"$.url"],
            "ruleBookInfo":["name":"$.name","author":"$.author","tocUrl":"$.toc"],
            "ruleToc":["chapterList":"$..[?(@.volume == false)]","chapterName":"$.name","chapterUrl":"$.url"],
            "ruleContent":["content":"$.parts[?(@.hasContent==1)].text@js:decorate(result)"]
        ]
        let record = try SourcePack.decode(JSONSerialization.data(withJSONObject:fields)).sources[0]
        var libraryCalls = 0
        let report = await SourceValidator.check(record, keyword:"书", fetch: { request in
            try check(request.value(forHTTPHeaderField:"X-Fixture") == "first,second", "dynamic header can use remote libraries before request context exists")
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value=["items":[["enabled":false,"name":"错误书","url":"/wrong"],["enabled":true,"name":"目标书","author":"作者","url":"/detail"]]]
            case "/detail": value=["name":"目标书","author":"作者","toc":"/toc"]
            case "/toc": value=["data":[["volume":true,"name":"卷","url":"/volume"],["volume":false,"name":"第一章","url":"/one"],["volume":false,"name":"第二章","url":"/two"]]]
            default: value=["parts":[["hasContent":0,"text":"错误页"],["hasContent":1,"text":String(repeating:request.url!.path == "/one" ? "甲正文" : "乙正文",count:50)]]]
            }
            return ReaderPage(html:String(decoding:try JSONSerialization.data(withJSONObject:value),as:UTF8.self),url:request.url!)
        }, hostFetch: { request, _ in
            libraryCalls += 1
            return ReaderPage(html:request.url!.path == "/one.js" ? "var trace=['first'];" : "trace.push('second');function decorate(x){return x;}",url:request.url!)
        })
        try check(report.outcome == .samplePassed && report.bookName == "目标书" && libraryCalls == 2, "filter and remote-library backed complete reading with identity/two chapters")
        let inspection = SourceInspection(record)
        try check(inspection.isCurrent(report) && inspection.issues == report.issues, "precomputed row metadata matches current report logic")
        var changed = fields; changed["searchUrl"] = "/new"
        let changedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:changed)).sources[0]
        try check(!SourceInspection(changedSource).isCurrent(report), "precomputed metadata never preserves a stale report after rules change")
        let cancelled = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try SourceInspection.collect([record])
        }
        do { _ = try await cancelled.value; throw NSError(domain:"cancelled inspection completed",code:1) }
        catch is CancellationError { }
        print("PASS filter/library-backed production search/detail/catalog/two-chapter flow and inspection freshness")
    }
}
