import Foundation
import LegadoImport
@testable import LegadoReader
@testable import YueduCore

extension ReaderTests {
    static func sourceValidation() async throws {
        let fields: [String: Any] = [
            "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "检测夹具", "enabled": true,
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "$.body"]
        ]
        func source(_ values: [String: Any]) throws -> SourceRecord {
            try SourcePack.decode(JSONSerialization.data(withJSONObject: values)).sources[0]
        }
        func fetch(_ mode: String = "good") -> BookReader.Fetch {
            { request in
                let url = request.url!
                if mode == "http" { throw SourceDownloadError.status(403) }
                if mode == "network" { throw URLError(.cannotFindHost) }
                if mode == "challenge" { return ReaderPage(html: "<form id=challenge-form></form>", url: url) }
                let value: [String: Any]
                switch url.path {
                case "/search": value = mode == "schema" ? ["other": []] : ["books": mode == "empty" ? [] : [["name":mode == "regex" ? "前正确书" : "正确书","author":"作者","url":"/book"]]]
                case "/book": value = ["name": mode == "identity" ? "另一书" : mode == "regex" ? "前正确书" : "正确书", "author":"作者", "toc":"/toc"]
                case "/toc": value = ["chapters": [["name":"第一章","url":"/read/1"], ["name":"第二章","url":"/read/2"]]]
                default: value = ["body": mode == "short" ? "请先登录" : String(repeating: (mode == "regex" ? "[" : "") + "正确正文" + (mode == "duplicate" ? "同章" : url.lastPathComponent), count: 50)]
                }
                return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
            }
        }
        let record = try source(fields)
        try check(SourceCompatibility.inspect(record).isEmpty, "ordinary supported syntax has no known finding, but is untested")
        let report = await SourceValidator.check(record, keyword: "正确书", expectedTitle: "正确书", fetch: fetch())
        try check(report.outcome == .samplePassed && report.observations.count == 5 && report.isCurrent(for: record), "search, identity, catalog and two distinct chapters required for sample pass")
        var authorityFields = fields; authorityFields["header"] = #"{"Host":"fixture.invalid"}"#
        let hostReadingReport = await SourceValidator.check(try source(authorityFields),keyword:"正确书",fetch:fetch())
        try check(hostReadingReport.outcome == .samplePassed && hostReadingReport.issues.isEmpty,"normal source Host does not invalidate an otherwise complete reading flow")
        authorityFields["header"] = #"{"Host":"other.invalid"}"#
        let hostBoundary = await SourceValidator.check(try source(authorityFields),keyword:"正确书",fetch:{ _ in throw NSError(domain:"different host must not request",code:1) })
        try check(hostBoundary.outcome == .compatibility && hostBoundary.stage == "搜索", "different virtual Host is a transport boundary, not invalid source configuration")
        for (mode, outcome, stage) in [("empty", SourceCheckReport.Outcome.noResults, "搜索"),
            ("schema", .uncertain, "搜索"), ("identity", .uncertain, "详情"), ("short", .uncertain, "正文第 1 章"),
            ("duplicate", .uncertain, "正文第 2 章"), ("http", .response, "搜索"), ("network", .network, "搜索")] {
            let failed = await SourceValidator.check(record, keyword: "书", fetch: fetch(mode))
            try check(failed.outcome == outcome && failed.stage == stage, "\(mode) cannot become usable or be called a dead source")
        }
        let absentKeyword = await SourceValidator.check(record, keyword: "", fetch: { _ in throw NSError(domain:"must not request",code:1) })
        var malformedChapter = fields
        malformedChapter["ruleToc"] = ["chapterList":"$.chapters","chapterName":"$.name","chapterUrl":#"$.url@js:result+",{method:(()=> 'GET')()}""#]
        let chapterFailure = await SourceValidator.check(try source(malformedChapter),keyword:"正确书",fetch:fetch())
        try check(chapterFailure.outcome == .uncertain && chapterFailure.stage == "正文第 1 章", "chapter request error retains content stage: " + chapterFailure.outcome.rawValue + " / " + chapterFailure.stage + " / " + chapterFailure.detail)
        try check(absentKeyword.outcome == .notRun && absentKeyword.observations.isEmpty, "missing test input is not an invalid source")
        var htmlFields = fields
        htmlFields["ruleSearch"] = ["bookList":".book", "name":"a@text", "bookUrl":"a@href"]
        let challenge = await SourceValidator.check(try source(htmlFields), keyword: "书", fetch: fetch("challenge"))
        try check(challenge.outcome == .interaction, "verification pages do not imply invalid rules or dead website")
        var noIdentity = fields; noIdentity["ruleBookInfo"] = ["tocUrl":"$.toc"]
        let partial = await SourceValidator.check(try source(noIdentity), keyword: "书", fetch: fetch())
        try check(partial.outcome == .partial, "content without detail identity is explicitly incomplete")
        var broken = fields; broken["ruleContent"] = ["content":"@js:java.queryTTF('x')"]
        let compatibility = await SourceValidator.check(try source(broken), keyword: "书", fetch: fetch())
        try check(compatibility.outcome == .uncertain && compatibility.stage == "正文第 1 章", "Original malformed font input retains its actual failure stage after parser implementation")
        for name in ["Error", "TypeError", "SyntaxError", "ReferenceError", "RangeError", "InternalError", "EvalError", "URIError", "JavaException", "fixture-private-error-name"] {
            var errorFields = fields
            errorFields["ruleContent"] = ["content":"@js:var e=new Error('fixture-sensitive-token');e.name='" + name + "';throw e;"]
            let failed = await SourceValidator.check(try source(errorFields), keyword:"书", fetch:fetch())
            try check(failed.outcome == .uncertain && failed.stage == "正文第 1 章", "observed JS error name cannot establish a dead source or a known engine gap")
            try check(failed.detail.contains("（" + name + "）") == (name != "fixture-private-error-name"), "only fixed JS exception names appear in the diagnostic")
            let saved = String(decoding:try JSONEncoder().encode(failed),as:UTF8.self)
            try check(!saved.contains("fixture-sensitive-token") && !saved.contains("fixture-private-error-name"), "stored reports omit arbitrary exception messages and names")
        }
        var thrownTextFields = fields
        thrownTextFields["ruleContent"] = ["content":"@js:throw 'fixture-sensitive-token';"]
        let thrownText = await SourceValidator.check(try source(thrownTextFields),keyword:"书",fetch:fetch())
        try check(thrownText.outcome == .uncertain && !thrownText.detail.contains("fixture-sensitive-token") && !thrownText.detail.contains("（"),
                  "untyped thrown strings remain uncertain without exposing the exception text")
        var missing = fields; missing["ruleToc"] = ["chapterName":"$.name", "chapterUrl":"$.url"]
        let configuration = await SourceValidator.check(try source(missing), keyword: "书", fetch: fetch())
        try check(configuration.outcome == .configuration, "missing necessary rule is not a website diagnosis")
        let cancelled = Task {
            await SourceValidator.check(record, keyword: "书", fetch: { _ in
                try await Task.sleep(nanoseconds: 10_000_000_000); throw URLError(.timedOut)
            })
        }
        cancelled.cancel()
        let cancellation = await cancelled.value
        try check(cancellation.outcome == .cancelled, "cancelled check is never stored as a dead source")
        print("PASS complete source checking, identity and two-chapter proof, incomplete and stage-specific failures")

        var serialized = fields
        for group in ["ruleSearch", "ruleBookInfo", "ruleToc", "ruleContent"] {
            serialized[group] = String(decoding: try JSONSerialization.data(withJSONObject: fields[group]!), as: UTF8.self)
        }
        let serializedRecord = try source(serialized)
        let stringReport = await SourceValidator.check(serializedRecord, keyword: "书", fetch: fetch())
        try check(stringReport.outcome == .samplePassed && serializedRecord.fields["ruleSearch"] is String, "original stage string form executes without changing imported fields")
        try check(RuleSyntax.replace("prefix id=12 suffix id=34", parts: RuleSyntax.regexParts("##id=(\\d+)##$1###")) == "12", "fourth segment extracts first match only")
        try check(RuleSyntax.replace("none", parts: RuleSyntax.regexParts("##id=(\\d+)##$1###")).isEmpty, "first-match extraction without a match is empty")
        try RegexRuleChecks.run()
        var regexFields = fields
        regexFields["ruleSearch"] = ["bookList":"$.books", "name":"$.name##(?<=前)正确书##错误###", "author":"$.author", "bookUrl":"$.url"]
        regexFields["ruleBookInfo"] = ["name":"$.name##(?<=前)正确书##错误###", "author":"$.author", "tocUrl":"$.toc"]
        regexFields["ruleToc"] = ["chapterList":"$.chapters", "chapterName":"$.name##第(?<idx>.)章##第${idx}章", "chapterUrl":"$.url"]
        regexFields["ruleContent"] = ["content":"$.body##[##完整正文"]
        let regexReport = await SourceValidator.check(try source(regexFields), keyword:"正确书", expectedTitle:"正确书", fetch:fetch("regex"))
        try check(regexReport.outcome == .samplePassed && regexReport.observations.count == 5,
                  "extracted lookbehind context, named captures and invalid-pattern literal fallback across two chapters")
        var fallbackFields = fields; fallbackFields["ruleContent"] = ["content":"$.body##正确正文##$$完整正文"]
        let fallbackReport = await SourceValidator.check(try source(fallbackFields), keyword:"正确书", expectedTitle:"正确书", fetch:fetch())
        try check(fallbackReport.outcome == .samplePassed, "original invalid replacement template uses literal fallback in production")
        var uncertainRegexFields = fields; uncertainRegexFields["ruleContent"] = ["content":"$.body##(?U)正文##文字"]
        let uncertainRegexReport = await SourceValidator.check(try source(uncertainRegexFields), keyword:"正确书", fetch:fetch())
        try check(uncertainRegexReport.outcome == .compatibility && uncertainRegexReport.stage == "正文第 1 章",
                  "Java/ICU syntax gap cannot be reported as an invalid rule or dead website")
        print("PASS 104 original replacement cases, two-chapter extraction/literal fallback and distinct regex compatibility failures")
        try check(ScriptRuntime.evaluate("java.put('x','value')") as? String == "value", "put expression returns saved value")
        try check(ScriptRuntime.evaluate("src", result:"original") as? String == "original", "src binding")
        let html = try HTMLRules.document("<a>甲</a><a>乙</a>", base:URL(string:"https://fixture.invalid")!)
        try check(HTMLRules.string("@@tag.a.1@text", in:html) == "乙", "@@ means default syntax, not explicit CSS")
        try check(HTMLRules.string("@js:java.setContent('<p>改后</p>').getString('p@text')", in:html) == "改后", "setContent returns the parser host for original chained calls")
        try check(HTMLRules.string("tag.a.0@text@js:result+'|'+String(src).includes('乙')", in:html) == "甲|true", "src is current parse input, not the preceding extracted result")
        let json = try ReaderRules.document(#"{"name":"甲","other":"乙"}"#, base:URL(string:"https://fixture.invalid")!)
        try check(ReaderRules.string("$.name@js:result+'|'+JSON.parse(src).other", in:json, context:RuleContext()) == "甲|乙", "JSON src/result remain distinct")
        for code in ["java.getVerificationCode('x')", "java.queryTTF('x')", "book.getReadConfig()"] {
            do { _ = try ScriptRuntime.evaluate(code, bindings:["source":["bookSourceUrl":"https://fixture.invalid"], "book": [:]]); throw NSError(domain:"missing host API silently accepted",code:1) }
            catch ScriptRuntime.ScriptError.unsupported { }
            catch ReaderInteractionError.unavailable where code == "java.getVerificationCode('x')" {
                try check(ReaderFailure.classify(ReaderInteractionError.unavailable) == .engine, "Implemented verification without a UI remains a distinct host boundary")
            }
            catch let error where code == "java.queryTTF('x')" {
                guard error is ScriptCodecs.DecodingError || (error as NSError).domain == "字体数据" else { throw error }
                try check(ReaderFailure.classify(error) == .uncertain, "Implemented font parser keeps malformed input as data uncertainty")
            }
        }
        try check(ScriptRuntime.evaluate("String(new Packages.java.lang.String('中文'))") as? String == "中文", "Java String adapter")
        try check(ScriptRuntime.evaluate("typeof new JavaImporter()") as? String == "object", "original importer constructor")
        try check(ScriptRuntime.evaluate("typeof importPackage") as? String == "undefined", "ScriptBindings standard scope has no global importPackage")
        for code in ["Packages.java.io.File", "android.os.Build"] {
            do { _ = try ScriptRuntime.evaluate(code); throw NSError(domain:"Java interop reported as website/script failure",code:1) }
            catch ScriptRuntime.ScriptError.unsupported { }
        }
        do { _ = try ScriptRuntime.evaluate("Packagez.java.lang.String"); throw NSError(domain:"unknown JS reference accepted",code:1) }
        catch ScriptRuntime.ScriptError.failed { }
        do { _ = try ScriptRuntime.evaluate("1", library:#"{"lib":"https://fixture.invalid/lib.js"}"#); throw NSError(domain:"remote library silently ignored",code:1) }
        catch ScriptRuntime.ScriptError.unsupported { }
        var hostFields = fields; hostFields["ruleContent"] = ["content":"@js:java.queryTTF('x')"]
        let hostReport = await SourceValidator.check(try source(hostFields), keyword: "书", fetch: fetch())
        try check(hostReport.outcome == .uncertain && hostReport.stage == "正文第 1 章", "The original malformed font fixture is a response-data uncertainty after host implementation")
        for owner in ["java", "source"] {
            for name in ["rsaEncode", "rsaDecode", "aesEncode", "aesDecode", "desEncode", "desDecode"] {
                let call = owner + "." + name + "('x')"
                var unknownFields = fields; unknownFields["ruleContent"] = ["content":"@js:" + call]
                let unknownSource = try source(unknownFields)
                let findings = SourceCompatibility.inspect(unknownSource).filter { $0.field == "ruleContent.content" }
                try check(findings.contains { $0.kind == .review } && !findings.contains { $0.kind == .unsupported },
                          "method absent from original host is uncertain rather than an invented compatibility gap")
                let unknownReport = await SourceValidator.check(unknownSource,keyword:"书",fetch:fetch())
                try check(unknownReport.outcome == .uncertain && unknownReport.stage == "正文第 1 章",
                          "undefined non-original method retains uncertain content failure")
                let custom = try ScriptRuntime.evaluate("typeof " + owner + "." + name + "==='undefined'",bindings:["source":["bookSourceUrl":"https://fixture.invalid"]])
                try check(custom as? Bool == true,"invented native stub must not mask library feature detection")
                let library = "if(typeof " + owner + "." + name + "==='undefined'){" + owner + "." + name + "=function(value){return value+'：库定义';};}"
                try check(ScriptRuntime.evaluate(call,bindings:["source":["bookSourceUrl":"https://fixture.invalid"]],library:library) as? String == "x：库定义",
                          "source library can define and call its own method without native placeholder interference")
            }
        }
        let network = ScriptNetwork(base: URL(string:"https://fixture.invalid")!, headers:[:]) { request, _ in
            ReaderPage(html: request.url!.path, url: request.url!, status:201)
        }
        let all = try ScriptRuntime.evaluate("java.ajaxAll(['/a','/b']).map(function(r){return r.body()+'|'+r.code();})", network:network)
        try check(all as? [String] == ["/a|201", "/b|201"], "ajaxAll returns response objects according to original contract")
        try check(ScriptCapabilities.calls(in: "'java.connect(x)'; // cache.get(x)\njava.ajax('/x');") == ["java.ajax"], "quoted examples and comments are not executable host references")
        print("PASS original stage formats, regex extraction, JS value bindings, response arrays and typed capability gaps")

        var auditFields = fields
        auditFields["ruleContent"] = ["content":"@js:java.queryTTF('x')", "webJs":"document.body"]
        auditFields["jsLib"] = #"{"lib":"https://fixture.invalid/lib.js"}"#
        auditFields["searchUrl"] = #"/search,{"webView":true}"#
        let issues = SourceCompatibility.inspect(try source(auditFields))
        try check(Set(issues.map(\.field)).isSuperset(of:["ruleContent.content","ruleContent.webJs","jsLib","searchUrl.webView"]), "static issues point to precise syntax/API/configuration fields")
        var inlineFields = fields
        inlineFields["jsLib"] = "var state={n:0};function take(){return ++state.n;}"
        let inlineRecord = try source(inlineFields)
        let inlineIssues = SourceCompatibility.inspect(inlineRecord).filter { $0.field == "jsLib" }
        try check(inlineIssues.count == 1 && inlineIssues[0].kind == .review,
                  "inline library scope differences receive the same review boundary as remote libraries")
        let inlineReport = await SourceValidator.check(inlineRecord, keyword:"正确书", expectedTitle:"正确书", fetch:fetch())
        try check(inlineReport.outcome == .samplePassed && inlineReport.observations.count == 5 && inlineReport.issues.contains { $0.field == "jsLib" && $0.kind == .review },
                  "library scope review remains visible while a sample completes identity and two chapters")
        let inlineEmpty = await SourceValidator.check(inlineRecord, keyword:"书", fetch:fetch("empty"))
        try check(inlineEmpty.outcome == .noResults && inlineEmpty.issues.contains { $0.field == "jsLib" && $0.kind == .review },
                  "empty search retains inline library uncertainty rather than establishing website failure")
        for library in ["", " \n\t", "{}", #"{"lib":"ignored-non-http-value"}"#] {
            inlineFields["jsLib"] = library
            try check(!SourceCompatibility.inspect(try source(inlineFields)).contains { $0.field == "jsLib" },
                      "empty library plans introduce no shared-scope finding")
        }
        var proxyFields = fields; proxyFields["header"] = #"{"proxy":"socks5://127.0.0.1:1080"}"#
        let proxy = await SourceValidator.check(try source(proxyFields), keyword:"书", fetch:{ _ in throw NSError(domain:"proxy configuration leaked as header",code:1) })
        try check(proxy.outcome == .compatibility && proxy.issues.contains { $0.field == "header.proxy" }, "transport option is explicit engine gap and never a header sent to a website")
        var invalidStage = fields; invalidStage["ruleSearch"] = "{broken"
        try check(SourceCompatibility.inspect(try source(invalidStage)).contains { $0.field == "ruleSearch" && $0.kind == .review }, "unparsed serialized group is uncertain, not silently empty or called a dead source")
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".tmp/reader-tests/source-check-store")
        let file = folder.appendingPathComponent(UUID().uuidString + ".json")
        let store = SourceCheckStore(file:file); try store.save(report, source:record)
        let reopened = SourceCheckStore(file:file); try reopened.load()
        try check(reopened.reports[SourceValidator.storageKey(record)] == report, "evidence persists exactly")
        var changed = fields; changed["searchUrl"] = "/changed"
        try check(!report.isCurrent(for: source(changed)), "rule update invalidates old successful evidence")
        let old = SourceCheckReport(sourceFingerprint:report.sourceFingerprint, engineRevision:"older", checkedAt:report.checkedAt,
            keyword:report.keyword, bookName:report.bookName, outcome:report.outcome, stage:report.stage, detail:report.detail,
            observations:report.observations, issues:report.issues)
        try check(!old.isCurrent(for: record), "engine update invalidates evidence")
        try Data("{broken".utf8).write(to:file)
        do { try reopened.load(); throw NSError(domain:"corrupt evidence silently accepted",code:1) } catch is DecodingError { }
        try check(reopened.reports[SourceValidator.storageKey(record)] == report, "corrupt read does not erase in-memory evidence")
        print("PASS static compatibility inventory, persisted evidence and rule/engine invalidation")
    }
}
