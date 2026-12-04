import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func variables() async throws {
        let parent = RuleVariables(); try parent.put("key", "parent")
        let child = RuleVariables(parent: parent); try child.put("key", "")
        try check(child.get("key") == "parent" && child.get("missing").isEmpty, "empty and absent variable fallback")
        let context = RuleContext()
        _ = try ScriptRuntime.evaluate("java.put('id','123')", variables: context.variables)
        try check(ScriptRuntime.evaluate("java.get('id')", variables: context.variables) as? String == "123", "variables survive fresh JS VM")
        do {
            _ = try ScriptRuntime.evaluate("java.get('https://fixture.invalid', {})", variables: context.variables)
            throw NSError(domain: "HTTP overload misread as variable", code: 1)
        } catch ReaderError.unsupported { }
        do { try child.put("large", String(repeating: "x", count: 1024 * 1024 + 1)); throw NSError(domain: "variable bound", code: 1) }
        catch ReaderError.unsupported { }
        let base = URL(string: "https://fixture.invalid")!
        let node = try ReaderRules.document(#"{"id":"{{throw new Error('literal')}}","name":"名称"}"#, base: base)
        try check(ReaderRules.string("$.name@put:{id:$.id}", in: node, context: context) == "名称", "unquoted put mapping is extraction rule")
        try check(ReaderRules.string("value=@get:{id}", in: node, context: context) == "value={{throw new Error('literal')}}", "get value is literal, not evaluated")
        try check(ReaderRules.string("@get:{missing}", in: node, context: context).isEmpty, "missing get variable")
        for invalid in ["@put:{id}", "@put:{id:$.id", "@get:{}", "@get:{id"] {
            do { _ = try ReaderRules.string(invalid, in: node, context: context); throw NSError(domain: "invalid directive accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        print("PASS variable host API, directives, literal values and bounds")

        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "变量隔离夹具", "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "$.items[*]@put:{global:$.global}", "name": "$.name@put:{bid:$.id}", "bookUrl": "@js:'/book/'+java.get('bid')"],
            "ruleBookInfo": ["init": "@put:{detail:$.stamp}", "tocUrl": "@js:'/toc/'+java.get('bid')"],
            "ruleToc": ["chapterList": "$.chapters[*]", "chapterName": "$.name@put:{cid:$.id}", "chapterUrl": "@js:'/read/'+java.get('bid')+'/'+java.get('cid')"],
            "ruleContent": ["content": "@js:java.get('bid')+':'+java.get('cid')+':'+java.get('detail')+':'+java.get('global')+'|'+JSON.parse(result).body"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let fetch: BookReader.Fetch = { request in
            let url = request.url!
            let response: String
            if url.path == "/search" { response = #"{"global":"source","items":[{"id":"1","name":"甲"},{"id":"2","name":"乙"}]}"# }
            else if url.path.hasPrefix("/book/") { response = "{\"stamp\":\"detail\(url.lastPathComponent)\"}" }
            else if url.path.hasPrefix("/toc/") { response = #"{"chapters":[{"id":"a","name":"第一章"},{"id":"b","name":"第二章"}]}"# }
            else { response = #"{"body":"正文"}"# }
            return ReaderPage(html: response, url: url)
        }
        let books = try await BookReader(source: source, fetch: fetch).search("书")
        for book in books {
            let chapters = try await BookReader(source: source, fetch: fetch).chapters(book)
            let id = book.url.lastPathComponent
            for chapter in chapters {
                let body = try await BookReader(source: source, fetch: fetch).content(chapter)
                try check(body == "\(id):\(chapter.url.lastPathComponent):detail\(id):source|正文", "book/chapter variables survive across reader instances without leaking")
            }
        }
        try check(RuleContext().variables.get("bid").isEmpty, "independent context has no previous book variables")
        print("PASS two-book search/detail/catalog/content variable isolation")
    }
}
