import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func scriptResults() async throws {
        let cases: [(id: String, library: String, rule: String, expected: Any)] = [
            ("library-array-map", "Array.prototype.map=function(){return ['wrong'];};", "['a','b']", ["a", "b"]),
            ("library-keys-foreach", "Object.keys=function(){return [];};Array.prototype.forEach=function(){};", "({k:'v'})", ["k": "v"]),
            ("library-array-stack", "Array.prototype.push=function(){return 0;};Array.prototype.pop=function(){return null;};", "({nested:[1,2]})", ["nested": [1, 2]]),
            ("library-private-value-name", "const __value=5;", "({v:__value})", ["v": 5])
        ]
        for row in cases {
            let actual = try ScriptRuntime.evaluate(row.rule, library: row.library)
            let encoded = try JSONSerialization.data(withJSONObject: [actual ?? NSNull()], options: .sortedKeys)
            let original = try JSONSerialization.data(withJSONObject: [row.expected], options: .sortedKeys)
            try check(encoded == original, "Return output: " + row.id)
        }
        try check(ScriptRuntime.evaluate("Array.prototype.map()", library: "Array.prototype.map=function(){return ['wrong'];};") as? [String] == ["wrong"],
                  "Private conversion preserves source-defined methods")
        try check(ScriptRuntime.evaluate("__value", library: "const __value=5;") as? Int == 5,
                  "Source binding is preserved")
        let elements = try ScriptRuntime.evaluate("[{__html:'<p>first</p>'},,{__html:'<p>last</p>'}]",
            library: "Array.prototype.map=function(){return ['wrong'];};") as? [Any]
        try check(elements?.count == 3 && elements?[0] as? String == "<p>first</p>" && elements?[1] is NSNull && elements?[2] as? String == "<p>last</p>",
                  "Element wrappers and sparse array positions are preserved")
        let response = try ScriptRuntime.evaluate("({toJSON:function(){return {body:'response'};}})",
            result: ["url": "https://result.invalid/", "body": "fixture", "code": 200, "headers": [String: String]()],
            bindings: ["__checkResponse": true], library: "const __value=5;") as? [String: Any]
        try check(response?["body"] as? String == "response", "Response conversion uses the actual value")
        do {
            _ = try ScriptRuntime.evaluate("({get __html(){throw new Error('conversion-fixture');}})")
            throw NSError(domain: "Result getter error was hidden", code: 1)
        } catch let error as ScriptRuntime.ScriptError {
            guard case .failed(let message) = error else { throw error }
            try check(message.contains("conversion-fixture") && ReaderFailure.classify(error) == .uncertain,
                      "Ordinary getter errors retain their classification")
        }
        do {
            _ = try ScriptRuntime.evaluate("var root={},node=root;for(var i=0;i<514;i++){node.next={};node=node.next;}root",
                library: "Object.keys=function(){return [];};Array.prototype.forEach=function(){};")
            throw NSError(domain: "Prototype overrides bypassed JSON depth", code: 1)
        } catch ScriptRuntime.ScriptError.tooLarge { }
        print("PASS JS return values, source bindings, sparse elements, response conversion and depth/error boundaries")

        for row in cases {
            let fields: [String: Any] = [
                "bookSourceName": "返回转换回归", "bookSourceUrl": "https://result.invalid",
                "jsLib": row.library, "header": "@js:JSON.stringify({'X-Result':'fixture'})",
                "searchUrl": "/search?q={{key}}",
                "ruleSearch": ["bookList": "@js:JSON.parse(result).items", "name": "$.name", "bookUrl": "$.url"],
                "ruleBookInfo": ["tocUrl": "@js:JSON.parse(result).toc"],
                "ruleToc": ["chapterList": "@js:JSON.parse(result).chapters", "chapterName": "$.name", "chapterUrl": "$.url"],
                "ruleContent": ["content": "@js:JSON.parse(result).content"]
            ]
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            let reader = BookReader(source: source, fetch: { request in
                try check(request.value(forHTTPHeaderField: "X-Result") == "fixture", "Dynamic header after source overrides")
                let body: String
                switch request.url!.path {
                case "/search": body = #"{"items":[{"name":"原版返回书籍","url":"/book"}]}"#
                case "/book": body = #"{"toc":"/toc"}"#
                case "/toc": body = #"{"chapters":[{"name":"第一章","url":"/read/1"},{"name":"第二章","url":"/read/2"}]}"#
                case "/read/1": body = #"{"content":"第一章正文内容。"}"#
                case "/read/2": body = #"{"content":"第二章不同正文。"}"#
                default: throw ReaderError.invalidURL
                }
                return ReaderPage(html: body, url: request.url!)
            })
            let books = try await reader.search("原版返回书籍")
            try check(books.count == 1 && books[0].title == "原版返回书籍", "Search book identity after source overrides")
            let chapters = try await reader.chapters(books[0])
            try check(chapters.map(\.title) == ["第一章", "第二章"], "Catalog after source overrides")
            let first = try await reader.content(chapters[0]), second = try await reader.content(chapters[1])
            try check(first == "第一章正文内容。" && second == "第二章不同正文。" && first != second,
                      "Two actual chapter bodies after source overrides")
        }
        print("PASS library overrides through dynamic headers, search identity, detail, catalog and two different chapters")
    }
}
