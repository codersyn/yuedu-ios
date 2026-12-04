import Foundation
import SwiftSoup
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func templates() async throws {
        let base = URL(string: "https://fixture.invalid")!
        let node = try ReaderRules.document(#"{"book_id":"123","title":"{{throw new Error('must not run')}}"}"#, base: base)
        let rule = "https://fixture.invalid/reading/bookapi/multi-detail/v/?aid=1967&iid=1&version_code=999&book_id={{$.book_id}}"
        try ReaderRules.validate(rule)
        let legacy = "https://fixture.invalid/b/{$.book_id}.html"
        try ReaderRules.validate(legacy)
        try check(try ReaderRules.string(legacy, in: node, context: RuleContext()) == "https://fixture.invalid/b/123.html", "single-brace JSON URL template")
        try check(try ReaderRules.string("{$['book_id']}/{{$.book_id}}", in: node, context: RuleContext()) == "123/123", "mixed JSON templates")
        let braceNode = try ReaderRules.document(#"{"key}":"value"}"#, base: base)
        try check(try ReaderRules.string("{$['key}']}", in: braceNode, context: RuleContext()) == "value", "quoted closing brace in JSON template")
        try check(try ReaderRules.string(rule, in: node, context: RuleContext()) == "https://fixture.invalid/reading/bookapi/multi-detail/v/?aid=1967&iid=1&version_code=999&book_id=123", "bookUrl JSONPath template")
        try check(try ReaderRules.string("{{$.missing}}", in: node, context: RuleContext()).isEmpty, "missing field yields empty value")
        try check(try ReaderRules.string("{{$.title}}", in: node, context: RuleContext()) == "{{throw new Error('must not run')}}", "extracted template stays literal")
        try check(try ReaderRules.string("/{{$.book_id}}/{{$.book_id}}##123##456", in: node, context: RuleContext()) == "/456/456", "multiple templates and replacement")
        try check(try ReaderRules.string(#"{{({name: '}}'}).name}}/{{JSON.parse(result).book_id}}"#, in: node, context: RuleContext()) == "}}/123", "balanced object and quoted template terminator")
        var context = RuleContext(); context.bindings["book"] = ["name": "Fixture"]
        try check(try ReaderRules.string("{{book.name}}", in: node, context: context) == "Fixture", "template JS bindings")
        let html = try HTMLRules.document("<a data-id='42'>测试</a>", base: base)
        try HTMLRules.validate("/book/{{@@a@data-id}}")
        try check(try HTMLRules.string("/book/{{@@a@data-id}}", in: html) == "/book/42", "HTML field template")
        try check(try ReaderRules.string("{{java.getString('$.book_id')}}", in: node, context: RuleContext()) == "123", "template JS extraction bridge")
        let filtered = try ReaderRules.document(#"{"items":[{"enabled":false,"book_id":"wrong"},{"enabled":true,"book_id":"123"}]}"#, base: base)
        let filterTemplate = "/book/{{$.items[?(@.enabled == true)].book_id}}"
        try ReaderRules.validate(filterTemplate)
        try check(ReaderRules.string(filterTemplate, in: filtered, context: RuleContext()) == "/book/123", "supported JSONPath filters work inside field templates")
        for invalid in ["{{}}", "{{   }}", "a{{$.id", "{{'broken}}", "{{({a:1)}}", "{{$.x[?(@.id + 1)]}}", "{$.id"] {
            do { try ReaderRules.validate(invalid); throw NSError(domain: "Malformed template accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        do { try ReaderRules.validate("{$.}"); throw NSError(domain: "empty JSONPath property accepted", code: 1) }
        catch ReaderError.configuration { }
        do {
            _ = try ReaderRules.string("{{throw new Error('fixture failure')}}", in: node, context: RuleContext())
            throw NSError(domain: "Template JS failure swallowed", code: 1)
        } catch ScriptRuntime.ScriptError.failed { }
        do {
            _ = try ReaderRules.string("{{while(true){}}}", in: node, context: RuleContext())
            throw NSError(domain: "Template infinite loop accepted", code: 1)
        } catch ScriptRuntime.ScriptError.executionLimit { }
        context.depth = 8
        do { _ = try ReaderRules.string("{{$.book_id}}", in: node, context: context); throw NSError(domain: "Template depth accepted", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try RuleTemplate.parse(String(repeating: "{{1}}", count: 129)); throw NSError(domain: "Template count accepted", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try RuleTemplate.render([.expression("x")]) { _ in String(repeating: "x", count: 8 * 1024 * 1024 + 1) }; throw NSError(domain: "Template output size accepted", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS field templates, malformed input, literal outputs and bounded JS")

        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "模板回归", "searchUrl": "/search?key={{key}}",
            "ruleSearch": ["bookList": "$..book_data[0]&&$.data[*]", "name": "$.book_name", "bookUrl": rule, "author": "$.author"],
            "ruleBookInfo": ["tocUrl": "/toc/{{$.id}}"],
            "ruleToc": ["chapterList": "$.items", "chapterName": "$.name", "chapterUrl": "/content/{{$.id}}"],
            "ruleContent": ["content": "{{$.text}}"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let reader = BookReader(source: source) { request in
            let url = request.url!; let body: String
            if url.path == "/search" {
                body = #"{"group":{"book_data":[{"book_id":"123","book_name":"甲","author":"A"}]},"data":[{"book_id":"456","book_name":"乙","author":"B"}]}"#
            } else if URLComponents(url: url, resolvingAgainstBaseURL: false)?.path == "/reading/bookapi/multi-detail/v/" {
                let id = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "book_id" }!.value!
                body = "{\"id\":\"\(id)\"}"
            } else if url.path.hasPrefix("/toc/") {
                body = "{\"items\":[{\"id\":\"\(url.lastPathComponent)\",\"name\":\"第一章\"}]}"
            } else if url.path.hasPrefix("/content/") { body = "{\"text\":\"正文 \(url.lastPathComponent)\"}" }
            else { throw NSError(domain: "Unexpected template request: \(url.absoluteString)", code: 1) }
            return ReaderPage(html: body, url: url)
        }
        let books = try await reader.search("测试")
        try check(books.map(\.title) == ["甲", "乙"], "JSON concatenated book list")
        for (book, id) in zip(books, ["123", "456"]) {
            let chapters = try await reader.chapters(book)
            try check(chapters.count == 1 && chapters[0].url.path == "/content/\(id)", "per-book template binding")
            let text = try await reader.content(chapters[0])
            try check(text == "正文 \(id)", "template end-to-end content")
        }
        let lists = try ReaderRules.document(#"{"a":[{"id":"a"},{"id":"c"}],"b":[{"id":"b"}]}"#, base: base)
        let interleaved = try ReaderRules.nodes("$.a%%$.b", in: lists, context: RuleContext())
        try check(try interleaved.map { try ReaderRules.string("$.id", in: $0, context: RuleContext()) } == ["a", "b", "c"], "JSON interleaved lists")
        let fallback = try ReaderRules.nodes("$.missing||$.b", in: lists, context: RuleContext())
        try check(fallback.count == 1, "JSON list fallback")
        print("PASS source-shaped JSON list and templated search-to-content flow")
    }
}
