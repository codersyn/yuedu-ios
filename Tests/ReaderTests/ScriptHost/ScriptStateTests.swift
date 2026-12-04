import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func scriptState() async throws {
        let store = try ScriptStateStore()
        let source = RuleVariables(store: store, owner: "source", namespace: "source")
        let book = RuleVariables(parent: source, owner: "book", namespace: "book")
        let chapter = RuleVariables(parent: book, owner: "chapter", namespace: "chapter")
        let bindings: [String: Any] = ["source": ["bookSourceUrl": "https://fixture.invalid", "bookSourceName": "夹具"],
                                       "book": ["name": "书名", "bookUrl": "book"], "chapter": ["title": "章名", "url": "chapter"]]
        func evaluate(_ code: String) throws -> Any? { try ScriptRuntime.evaluate(code, bindings: bindings, variables: chapter) }
        let output = try evaluate("""
        source.put('x','source');book.putVariable('x','book');chapter.putVariable('x','chapter');
        source.setVariable('custom');book.put('bookCustom');
        [java.get('x'),source.get('x'),book.getVariable('x'),chapter.getVariable('x'),
         source.getVariable(),book.get(),source.getTag(),java.get('bookName'),java.get('title')]
        """) as? [String]
        try check(output == ["chapter", "source", "book", "chapter", "custom", "bookCustom", "夹具", "书名", "章名"], "distinct object hosts, custom strings and special variables")
        try check(evaluate("[chapter.putVariable('x',null),chapter.putVariable('absent',null),java.get('x'),chapter.getVariable('x')]") as? [Any] != nil,
                  "deletion returns a value and remains serializable")
        try check(evaluate("chapter.putVariable('absent',null)===true && chapter.getVariable('x')==='' && java.get('x')==='book'") as? Bool == true,
                  "BookChapter delete always returns true and java.get falls back to book")
        try check(evaluate("source.setVariable(null);source.getVariable()") as? String == "", "source custom deletion")
        try check(evaluate("source.setVariable('value')===undefined && book.put('value')===undefined && cache.put('void','value')===undefined && cache.delete('void')===undefined") as? Bool == true,
                  "void source/book/cache methods return undefined rather than null")
        try check(evaluate("java.put('','empty-key');java.get('')") as? String == "empty-key", "empty string variable keys are valid")
        try check(evaluate("cache.put('number',123);cache.getInt('number')===123 && cache.getFromMemory('number')===123") as? Bool == true, "string persistence and original primitive memory type")
        try check(evaluate("cache.put('fraction','12.5');cache.getInt('fraction')===null && cache.getDouble('fraction')===12.5") as? Bool == true, "typed numeric conversions reject invalid integers")
        try check(evaluate("cache.putFile('number','file');cache.get('number')==='123' && cache.getFile('number')==='file'") as? Bool == true, "file cache is separate from normal cache")
        try check(evaluate("cache.put('bytes',java.strToBytes('正文'));java.bytesToStr(cache.getByteArray('bytes'))") as? String == "正文", "signed bytes persist with their type marker")
        try check(evaluate("cache.put('bytes-copy',cache.getFromMemory('bytes'));java.bytesToStr(cache.getByteArray('bytes-copy'))") as? String == "正文", "memory reads retain byte-array type for another cache write")
        try check(evaluate("java.bytesToStr([-1])") as? String == "�", "UTF-8 invalid bytes use replacement like Java String")
        for code in ["java.bytesToStr([true])", "java.bytesToStr([1.5])", "java.bytesToStr([256])"] {
            do { _ = try evaluate(code); throw NSError(domain: "invalid byte array accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        var context = RuleContext(); context.bindings = bindings; context.variables = chapter
        let node = try ReaderRules.document("{}", base: URL(string: "https://fixture.invalid")!)
        try check(ReaderRules.string("@get:{bookName}|@get:{title}", in: node, context: context) == "书名|章名", "directive special variables match java.get")
        try check(evaluate("cache.putMemory('object',{value:'memory'});cache.getFromMemory('object').value") as? String == "memory", "memory-only JSON objects")
        try check(evaluate("cache.deleteMemory('object');cache.getFromMemory('object')===null") as? Bool == true, "memory-only deletion")
        try check(evaluate("cache.delete('number');cache.get('number')===null && cache.getFile('number')===null && cache.getFromMemory('number')===null") as? Bool == true, "cache deletion clears all associated types")
        try check(evaluate("var value={x:1};java.log(value)===value") as? Bool == true, "log returns the exact original JS value")
        for index in 0..<40 { _ = try evaluate("java.log('line\(index)')") }
        try check(store.debugMessages.count == 32 && store.debugMessages.last == "line39", "debug messages are bounded and retained privately")
        do { _ = try evaluate("cache.put('bad','v',-1)"); throw NSError(domain: "negative JS TTL accepted", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try evaluate("for(var i=0;i<513;i++)cache.get('missing')"); throw NSError(domain: "state host budget ignored", code: 1) }
        catch ScriptRuntime.ScriptError.unsupported { }
        do { _ = try evaluate("cache.put('long','9007199254740992');cache.getLong('long')"); throw NSError(domain: "unsafe Int64 rounded", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS source/book/chapter hosts, cache types, numeric bounds, byte decoding and private bounded logging")

        let fields: [String: Any] = ["bookSourceUrl":"https://state.invalid", "bookSourceName":"状态完整阅读夹具", "searchUrl":"/search",
            "ruleSearch":["bookList":"$.items[*]", "name":"$.name@js:source.put('global','shared');book.putVariable('id','b');result", "author":"$.author", "bookUrl":"@js:'/book/'+book.getVariable('id')"],
            "ruleBookInfo":["name":"$.name", "author":"$.author", "tocUrl":"@js:book.putVariable('detail','ready');'/toc'"],
            "ruleToc":["chapterList":"$.chapters[*]", "chapterName":"$.name@js:chapter.putVariable('id',JSON.parse(src).id);result", "chapterUrl":"@js:'/read/'+chapter.getVariable('id')"],
            "ruleContent":["content":"@js:java.get('bookName')+'|'+java.get('title')+'|'+book.getVariable('detail')+'|'+source.get('global')+'|'+JSON.parse(result).body"]]
        let record = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let fetch: BookReader.Fetch = { request in
            let url = request.url!; let response: String
            switch url.path {
            case "/search": response = #"{"items":[{"name":"测试书","author":"作者"}]}"#
            case "/book/b": response = #"{"name":"测试书","author":"作者"}"#
            case "/toc": response = #"{"chapters":[{"id":"1","name":"第一章"},{"id":"2","name":"第二章"}]}"#
            default: response = #"{"body":"正文"}"#
            }
            return ReaderPage(html: response, url: url)
        }
        let books = try await BookReader(source: record, stateStore: store, fetch: fetch).search("测试书")
        let chapters = try await BookReader(source: record, stateStore: store, fetch: fetch).chapters(books[0])
        for chapter in chapters {
            let content = try await BookReader(source: record, stateStore: store, fetch: fetch).content(chapter)
            try check(content == "测试书|\(chapter.title)|ready|shared|正文", "native object variables drive the entire flow across reader instances")
        }
        print("PASS native object variables in search, details, catalog and content across reader instances")
    }
}
