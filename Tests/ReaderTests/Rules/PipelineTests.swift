import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func pipelines() async throws {
        let base = URL(string: "https://fixture.invalid/book")!
        let json = try ReaderRules.document(#"{"data":[{"toc":"/toc","name":"目标书"}],"outside":"保留"}"#, base: base)
        for rule in ["data[0]", "<js>JSON.parse(result)</js>$.data[0]", "@js: JSON.parse(result).data[0]"] {
            try ReaderRules.validate(rule)
            let node = try ReaderRules.initialized(rule, in: json, context: RuleContext())
            try check(ReaderRules.string("$.name", in: node, context: RuleContext()) == "目标书", "init preserves selected object")
        }
        let arrayRoot = try ReaderRules.initialized("$.data", in: json, context: RuleContext())
        try check(ReaderRules.string("[0].name", in: arrayRoot, context: RuleContext()) == "目标书", "init retains array root")
        try check(ReaderRules.string(".outside", in: json, context: RuleContext()) == "保留", "original leading-dot path finds the matching property")
        let html = try ReaderRules.document("<section><a href='/toc'>目录</a></section>", base: base)
        let scoped = try ReaderRules.initialized("tag.section", in: html, context: RuleContext())
        try check(ReaderRules.string("a@href", in: scoped, context: RuleContext()) == "/toc", "HTML init keeps element and base")
        let converted = "<js>({data:{body:'<p>甲</p><p>乙</p>'}})</js>$.data.body"
        try check(ReaderRules.content(converted, in: html, context: RuleContext()).contains("甲\n"), "HTML to JSON content chain preserves paragraphs")
        try check(ReaderRules.string("<js>'<b>转成网页</b>'</js>b@text", in: json, context: RuleContext()) == "转成网页", "JSON to HTML chain")
        do {
            _ = try ReaderRules.string("<js>({text:`</js>`, value:'正确'})</js>$.value", in: json, context: RuleContext())
            throw NSError(domain: "original first closing tag was ignored", code: 1)
        } catch ScriptRuntime.ScriptError.failed { }
        let list = try ReaderRules.nodes("$.data[*]@js:result.filter(x => x.name === '目标书')", in: json, context: RuleContext())
        try check(list.count == 1 && ReaderRules.string("$.name", in: list[0], context: RuleContext()) == "目标书", "JSON list prefix passes structured nodes")
        let chained = try ReaderRules.nodes("<js>JSON.parse(result)</js>$.data[*]", in: json, context: RuleContext())
        try check(chained.count == 1, "script-to-list chain")
        for rule in ["$.missing", "@js: null", "@js: ''"] {
            do {
                _ = try ReaderRules.initialized(rule, in: json, context: RuleContext())
                throw NSError(domain: "empty init accepted", code: 1)
            } catch ReaderError.empty { }
        }
        try check(HTMLRules.script("<js>1") == nil && !URLScripts.containsScript("<js>1"),
                  "The fixed original pattern leaves an unclosed marker as literal rule text")
        do {
            _ = try ReaderRules.string(String(repeating: "<js>result</js>", count: 10) + "$.data", in: json, context: RuleContext())
            throw NSError(domain: "unbounded chain accepted", code: 1)
        } catch ReaderError.unsupported { }
        do {
            _ = try ReaderRules.string("<js>throw new Error('stop')</js>$.data", in: json, context: RuleContext())
            throw NSError(domain: "script failure swallowed", code: 1)
        } catch ScriptRuntime.ScriptError.failed { }
        print("PASS detail init, typed rule chains and failure boundaries")

        var fields: [String: Any] = [
            "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "初始化夹具",
            "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.items[*]", "name": "$.name", "bookUrl": "$.url"],
            "ruleBookInfo": ["init": "$.data[0]", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters[*]", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "<js>JSON.parse(result)</js>$.body"]
        ]
        func reader(_ fields: [String: Any]) throws -> BookReader {
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            return BookReader(source: source) { request in
                let url = request.url!
                let response: String
                switch url.path {
                case "/search": response = #"{"items":[{"name":"目标书","url":"/book"}]}"#
                case "/book": response = #"{"data":[{"toc":"/toc"}],"chapters":[{"name":"原始目录","url":"/read"}]}"#
                case "/toc": response = #"{"chapters":[{"name":"第一章","url":"/read"}]}"#
                case "/read": response = #"{"body":"<p>正确正文</p>"}"#
                default: throw ReaderError.invalidURL
                }
                return ReaderPage(html: response, url: url)
            }
        }
        let engine = try reader(fields)
        let books = try await engine.search("目标书")
        let chapters = try await engine.chapters(books[0])
        let body = try await engine.content(chapters[0])
        try check(chapters[0].title == "第一章" && body == "正确正文", "init search-to-content flow")
        fields["ruleBookInfo"] = ["init": "$.data[0]"]
        let samePage = try await reader(fields).chapters(books[0])
        try check(samePage[0].title == "原始目录", "detail init must not replace raw toc page")
        print("PASS initialized detail to catalog and content with original-page isolation")
        let wrapped = ReaderError.rule("ruleBookInfo.init", ReaderError.unsupported("XPath"))
        try check(ReaderFailure.classify(wrapped) == .engine, "wrapped compatibility failure retains type")
        try check(ReaderFailure.classify(ScriptRuntime.ScriptError.failed("TypeError")) == .uncertain, "script failure does not establish invalid source")
        try check(ReaderFailure.classify(SearchResponseError.api(code: 100103, invalidParameters: true)) == .response, "API response classification")
        try check(ReaderFailure.classify(URLError(.timedOut)) == .network, "timeout is not invalid source")
        try check(ReaderFailure.classify(ReaderError.empty("目录")) == .uncertain, "empty extraction is not invalid source")
        print("PASS evidence-based failure classification through rule wrappers")
    }
}
