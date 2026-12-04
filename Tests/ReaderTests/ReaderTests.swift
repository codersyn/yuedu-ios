import Foundation
import Darwin
import SwiftSoup
import LegadoImport
@testable import LegadoReader

func check(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    if try !value() { throw NSError(domain: "ReaderTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

@main
struct ReaderTests {
    static func main() async throws {
        setbuf(stdout, nil)
        let fields: [String: Any] = [
            "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "自产测试书源",
            "searchUrl": "/search?q={{key}}&page={{page}}",
            "ruleSearch": ["bookList": ".book", "name": "a@text", "bookUrl": "a@href", "author": ".author@text"],
            "ruleBookInfo": ["tocUrl": ".toc@href"],
            "ruleToc": ["chapterList": ".chapters a", "chapterName": "text", "chapterUrl": "href", "nextTocUrl": ".next@href"],
            "ruleContent": ["content": "#body@text", "nextContentUrl": ".next@href"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source) { request in
            let url = request.url!
            let html: String
            switch url.path {
            case "/search":
                try check(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "测试 &", "search percent encoding")
                html = "<div class=book><a href='/book'>测试书</a><span class=author>作者</span></div>"
            case "/book": html = "<a class=toc href='/toc/1'>目录</a>"
            case "/toc/1": html = "<div class=chapters><a href='/read/1'>第一章</a></div><a class=next href='2'>下一页</a>"
            case "/toc/2": html = "<div class=chapters><a href='/read/1'>重复章</a><a href='/read/2'>第二章</a></div>"
            case "/read/1": html = "<div id=body><p>第一段</p><p>第二段<br>换行</p></div><a class=next href='1b'>下一页</a>"
            case "/read/1b": html = "<div id=body>续页</div>"
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: html, url: url)
        }
        let books = try await reader.search("测试 &")
        try check(books.count == 1 && books[0].author == "作者", "search results")
        let chapters = try await reader.chapters(books[0])
        try check(chapters.map(\.title) == ["重复章", "第二章"], "toc pagination and original last-duplicate retention")
        let content = try await reader.content(chapters[0])
        try check(content.contains("第一段\n") && content.contains("第二段") && content.hasSuffix("续页"), "paragraphs and page merge")
        print("PASS search, detail, paginated toc and content")

        let root = try HTMLRules.document("<a data-mail='a@b'>One</a><a>Two</a>", base: URL(string: "https://fixture.invalid")!)
        try check(tryString("@CSS:a[data-mail='a@b']@text", root) == "One", "quoted at sign")
        try check(tryString("tag.a.1@text", root) == "Two", "default index")
        let indexed = try HTMLRules.document("<p>skip</p><span class=x>first</span><p>skip</p><span class=x>second</span>", base: URL(string: "https://fixture.invalid")!)
        try check(tryString("class.x.0@text", indexed) == "first", "default index counts matches, not siblings")
        let htmlBody = try HTMLRules.document("<div id=body><p>甲</p><p>乙</p></div>", base: URL(string: "https://fixture.invalid")!)
        let plainBody = try HTMLRules.content("#body@html", in: htmlBody)
        try check(!plainBody.contains("<p>") && plainBody.contains("甲\n"), "HTML content renders plain paragraphs")
        do { _ = try HTMLRules.string("$.data", in: root); throw NSError(domain: "JSON response mismatch accepted", code: 1) }
        catch ReaderResponseError.expectedJSON { }
        do { _ = try HTMLRules.string("@xpath:unknown-function()", in: root); throw NSError(domain: "unsupported accepted", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try HTMLRules.string("{{java.get()}}", in: root); throw NSError(domain: "unsupported host API accepted", code: 1) }
        catch ScriptRuntime.ScriptError.failed { }
        print("PASS selector subset and unsupported rules")


        let compatibilityHTML = try HTMLRules.document("<ul><li class='x y'>广告</li><li class='x y'>章节 12</li><li class=x>末章</li></ul>", base: books[0].url)
        try check(tryString("class.x y.1@text##章节 (\\d+)##第$1章", compatibilityHTML) == "第12章", "multi-class, selected index and regex capture")
        try check(tryString("tag.li.-1@text", compatibilityHTML) == "末章", "negative index")
        try check(tryString("tag.li!0@text", compatibilityHTML) == "章节 12\n末章", "exclude first index")
        try check(tryString(".missing@text||tag.li.-1@text", compatibilityHTML) == "末章", "fallback")
        try check(tryString("tag.li.1@text&&tag.li.-1@text", compatibilityHTML) == "章节 12\n末章", "concatenation")
        let interleaved = try HTMLRules.nodes("tag.li.0:2%%tag.li.1", in: compatibilityHTML)
        try check(try interleaved.map { try $0.text() } == ["广告", "章节 12", "末章"], "interleaving")
        print("PASS real-world default selectors, rule combinations and regex")

        var stagedFields = fields
        stagedFields["header"] = #"{"User-Agent":"FixtureAgent"}"#
        stagedFields["loginUrl"] = "https://fixture.invalid/login"
        stagedFields["ruleContent"] = ["content": "$.items[?(@.x)]"]
        let stagedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: stagedFields)).sources[0]
        let staged = BookReader(source: stagedSource) { request in
            try check(request.value(forHTTPHeaderField: "User-Agent") == "FixtureAgent", "source header not applied")
            return ReaderPage(html: "<div class=book><a href='/book'>Public search</a></div>", url: request.url!)
        }
        let stagedBooks = try await staged.search("anything")
        try check(stagedBooks.count == 1, "content rule incorrectly blocked search")
        do { _ = try await staged.content(chapters[0]); throw NSError(domain: "unsupported JSON filter accepted", code: 1) }
        catch ReaderError.rule(let field, _) { try check(field == "ruleContent.content", "missing field context") }
        print("PASS optional login metadata and phase-specific validation")

        let post = try ReaderRequest.search(template: #"/search,{"method":"POST","body":"q={{key}}&page={{page}}","charset":"gbk","headers":{"X-Test":"value"}}"#,
            keyword: "中文", page: 2, base: books[0].url, headers: ["User-Agent": "Fixture"])
        try check(post.httpMethod == "POST" && post.value(forHTTPHeaderField: "X-Test") == "value", "POST options")
        try check(String(data: post.httpBody!, encoding: .utf8) == "q=%D6%D0%CE%C4&page=2", "GBK form encoding")
        let gbk = Data([0xD6, 0xD0, 0xCE, 0xC4])
        try check(try ReaderRequest.decode(gbk, declared: "gbk") == "中文", "GBK response")
        let big5 = "中文".data(using: try ReaderRequest.encoding("big5"))!
        try check(try ReaderRequest.decode(big5, declared: "big5") == "中文", "Big5 response")
        print("PASS POST parameters and Chinese encodings")

        let jsRoot = try HTMLRules.document("<a href='/chapter'>第一章</a><a href='/second'>第二章</a>", base: books[0].url)
        try check(try HTMLRules.string("tag.a.0@text@js:result + '·JS'", in: jsRoot) == "第一章·JS", "JS postprocessor")
        try check(try HTMLRules.string("@js:java.getString('tag.a.0@href', null, true)", in: jsRoot) == "https://fixture.invalid/chapter", "JS URL extraction uses the third argument")
        let jsNodes = try HTMLRules.nodes("@js:java.getElements('a').filter(function(x){return x.text()==='第二章';})", in: jsRoot)
        try check(jsNodes.count == 1 && (try jsNodes[0].text()) == "第二章", "JS element bridge")
        try check(try HTMLRules.string("<js>java.base64Decode('5Lit5paH')</js>", in: jsRoot) == "中文", "JS tag and base64")
        let clock = Date()
        do { _ = try ScriptRuntime.evaluate("while(true){}"); throw NSError(domain: "JS timeout failed", code: 1) }
        catch ScriptRuntime.ScriptError.executionLimit { try check(Date().timeIntervalSince(clock) < 3, "JS execution not terminated") }
        try check(try ScriptRuntime.evaluate("1+2") as? Int == 3, "fresh VM after timeout")
        print("PASS JS rule transforms, element bridge and actual loop termination")
        try await runStage("executionBudgets") { try executionBudgets() }
        try await runStage("cumulativeExecutionBudgets") { try cumulativeExecutionBudgets() }
        try await runStage("nativeEvaluationBudgets") { try nativeEvaluationBudgets() }
        try await runStage("javaImporterCalls") { try await javaImporterCalls() }
        try await runStage("javaAccess") { try javaAccess() }
        try await runStage("scriptResults") { try await scriptResults() }

        var dynamic = fields
        dynamic["header"] = #"@js:JSON.stringify({"User-Agent":"DynamicFixture"})"#
        dynamic["searchUrl"] = "/search?page={{page-1}}&key={{key}}"
        let dynamicSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: dynamic)).sources[0]
        let dynamicReader = BookReader(source: dynamicSource) { request in
            try check(request.value(forHTTPHeaderField: "User-Agent") == "DynamicFixture", "dynamic header")
            try check(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "0", "JS URL expression")
            return ReaderPage(html: "<div class=book><a href='/book'>JS search</a></div>", url: request.url!)
        }
        let dynamicBooks = try await dynamicReader.search("key")
        try check(dynamicBooks.count == 1, "dynamic request search")
        print("PASS JS request headers and URL expressions")

        var jsonFields = fields
        jsonFields["ruleSearch"] = ["bookList": "$.items[*]", "name": "$.title", "bookUrl": "$.url", "author": "$.author"]
        jsonFields["ruleBookInfo"] = ["tocUrl": "$.toc"]
        jsonFields["ruleToc"] = ["chapterList": "$.chapters", "chapterName": "$.name", "chapterUrl": "$.url"]
        jsonFields["ruleContent"] = ["content": "$.content"]
        let jsonSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: jsonFields)).sources[0]
        let jsonReader = BookReader(source: jsonSource) { request in
            let data: String
            switch request.url!.path {
            case "/search": data = #"{"items":[{"title":"JSON book","url":"/detail","author":"writer"}]}"#
            case "/detail": data = #"{"toc":"/toc"}"#
            case "/toc": data = #"{"chapters":[{"name":"JSON chapter","url":"/content"}]}"#
            default: data = #"{"content":"<p>JSON 第一段</p><p>第二段</p>"}"#
            }
            return ReaderPage(html: data, url: request.url!)
        }
        let jsonBooks = try await jsonReader.search("key")
        let jsonChapters = try await jsonReader.chapters(jsonBooks[0])
        let jsonContent = try await jsonReader.content(jsonChapters[0])
        try check(jsonBooks[0].title == "JSON book" && jsonContent.contains("JSON 第一段\n"), "JSON reader pipeline")
        let object: [String: Any] = ["items": [["name": "a"], ["name": "b"], ["name": "c"]], "flag": true]
        try check(try JSONPath.query("$.items[-1].name", in: object) as? [String] == ["c"], "JSON negative index")
        try check(try JSONPath.query("$.items[0:2].name", in: object) as? [String] == ["a", "b"], "JSON slice")
        try check(try JSONPath.query("$..name", in: object) as? [String] == ["a", "b", "c"], "JSON recursive field")
        for invalid in ["$.items[", "$.items[abc]", "$.items."] {
            do { _ = try JSONPath.query(invalid, in: object); throw NSError(domain: "invalid JSONPath accepted", code: 1) }
            catch ReaderError.configuration { }
        }
        do { _ = try JSONPath.query("$.items[?(@.name + 1)]", in: object); throw NSError(domain: "unsupported arithmetic accepted", code: 1) }
        catch ReaderError.unsupported { }
        let jsonNode = try ReaderRules.document(#"{"title":"JSON bridge"}"#, base: books[0].url)
        try check(try ReaderRules.string("@js:java.getString('$.title')", in: jsonNode, context: RuleContext()) == "JSON bridge", "JSON Java string bridge")
        let jsonPost = try ReaderRequest.search(template: #"/search,{"method":"POST","body":{"query":"{{key}}","page":"{{page}}"}}"#,
            keyword: "中文\"&", page: 2, base: books[0].url, headers: [:])
        let postObject = try JSONSerialization.jsonObject(with: jsonPost.httpBody!) as! [String: String]
        try check(postObject["query"] == "中文\"&", "JSON POST escaping")
        print("PASS JSON search-to-content flow, JSONPath and JSON POST")

        try await runStage("templates") { try await templates() }
        try await runStage("searchResponses") { try await searchResponses() }
        try await runStage("pipelines") { try await pipelines() }
        try await runStage("variables") { try await variables() }
        try await runStage("stateStore") { try stateStore() }
        try await runStage("scriptState") { try await scriptState() }
        try await runStage("scriptResultPrototypes") { try await scriptResultPrototypes() }
        try await runStage("sourceBaseFragments") { try await sourceBaseFragments() }
        try await runStage("genericMaps") { try GenericMapChecks.run() }
        try await runStage("loginHosts") { try await loginHosts() }
        try await runStage("loginUI") { try await loginUI() }
        if #available(macOS 13.0, *) {
            try await runStage("xpath") { try await xpath() }
        } else {
            print("SKIP xpath (requires macOS 13+)")
        }
        try await runStage("bookshelfAndMetadata") { try await bookshelfAndMetadata() }
        try await runStage("scriptNetwork") { try await scriptNetwork() }
        try await runStage("sourceRates") { try await sourceRates() }
        try await runStage("utilities") { try utilities() }
        try await runStage("codecs") { try codecs() }
        try await runStage("codecFlow") { try await codecFlow() }
        try await runStage("digests") { try digests() }
        try await runStage("digestFlow") { try await digestFlow() }
        try await runStage("cryptography") { try cryptography() }
        try await runStage("signatures") { try signatures() }
        try await runStage("cryptoFlow") { try await cryptoFlow() }
        try await runStage("cookies") { try await cookies() }
        try await runStage("requestCompatibility") { try await requestCompatibility() }
        try await runStage("requestTemplateOrder") { try await requestTemplateOrder() }
        try await runStage("stageRequests") { try await stageRequests() }
        try await runStage("aggregation") { try await aggregation() }
        try await runStage("contentPagination") { try await contentPagination() }
        try await runStage("extractions") { try await extractions() }
        try await runStage("browsers") { try await browsers() }
        try await runStage("listScripts") { try await listScripts() }
        try await runStage("verificationCodes") { try await verificationCodes() }
        try await runStage("fontRules") { try await fontRules() }
        try await runStage("chapterNumbers") { try await chapterNumbers() }
        try await runStage("htmlFormatting") { try await htmlFormatting() }
        try await runStage("chineseConversion") { try await chineseConversion() }
        try await runStage("sourceURLs") { try await sourceURLs() }
        try await runStage("javaStrings") { try await javaStrings() }
        try await runStage("javaSplits") { try await javaSplits() }
        try await runStage("javaRegex") { try await javaRegex() }
        try await runStage("automaticBrowsers") { try await automaticBrowsers() }
        try await runStage("resources") { try await resources() }
        try await runStage("rawReplacement") { try await rawReplacement() }
        try await runStage("httpText") { try await httpText() }
        try await runStage("requestKeywordEncoding") { try await requestKeywordEncoding() }
        try await runStage("htmlInitialization") { try await htmlInitialization() }
        try await runStage("catalogSelfLinks") { try await catalogSelfLinks() }
        try await runStage("jsonPathRelativeFlow") { try await jsonPathRelativeFlow() }
        try await runStage("sourceValidation") { try await sourceValidation() }
        try await runStage("sourceSearchSelection") { try await sourceSearchSelection() }
        try await runStage("ruleCompatibility") { try await ruleCompatibility() }
        try await runStage("jsonPathReference") { try jsonPathReference() }
        try await runStage("jsonPathFlow") { try await jsonPathFlow() }
        try await runStage("aoaostarCompatibility") { try await aoaostarCompatibility() }

        let cyclic = BookReader(source: source) { request in
            let url = request.url!
            return ReaderPage(html: "<div id=body>loop</div><a class=next href='\(url.absoluteString)'>next</a>", url: url)
        }
        do { _ = try await cyclic.content(chapters[0]); throw NSError(domain: "cycle accepted", code: 1) }
        catch ReaderError.paginationLimit { }
        let blank = BookReader(source: source) { ReaderPage(html: "<html></html>", url: $0.url!) }
        do { _ = try await blank.content(chapters[0]); throw NSError(domain: "blank accepted", code: 1) }
        catch ReaderError.empty { }
        do { _ = try BookReader.resolve("javascript:alert(1)", base: books[0].url); throw NSError(domain: "scheme accepted", code: 1) }
        catch ReaderError.invalidURL { }
        print("PASS cyclic pagination, empty content and invalid URL")
    }
    static func runStage(_ name: String, _ run: () async throws -> Void) async throws {
        print("BEGIN \(name)")
        do { try await run() }
        catch {
            fputs("FAIL \(name): \(String(reflecting: error))\n\(error.localizedDescription)\n", stderr)
            throw error
        }
    }
    static func tryString(_ rule: String, _ root: SwiftSoup.Element) -> String? { try? HTMLRules.string(rule, in: root) }
}
