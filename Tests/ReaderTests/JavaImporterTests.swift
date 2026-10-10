import Foundation

extension ReaderTests {
    static func javaImporterCalls() async throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("JavaTypesReferenceCases.json")
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [[String: Any]]
        let selected = cases.filter { ($0["id"] as! String).hasPrefix("importer-trusted-") }
        try check(selected.count == 6, "All frozen original importer mutations are present")
        for row in selected {
            let code = row["code"] as! String
            guard let start = code.range(of: "var imports=") else { throw NSError(domain: "Importer fixture shape changed", code: 1) }
            let library = String(code[code.index(code.startIndex, offsetBy: "(function(){".count)..<start.lowerBound])
            let fields: [String: Any] = [
                "bookSourceUrl": "https://importer.invalid", "bookSourceName": "Java 导入全链路夹具",
                "jsLib": library,
                "header": "@js:with(JavaImporter(Packages.java.lang)){var s=new String('fixture');JSON.stringify({'X-Importer':s.length()+':'+s.charAt(0)});}",
                "searchUrl": "/search?q={{key}}",
                "ruleSearch": ["bookList": "$.books", "name": "$.name@js:with(JavaImporter(Packages.java.lang)){new String(result).trim();}", "author": "$.author", "bookUrl": "$.url"],
                "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
                "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.name", "chapterUrl": "$.url"],
                "ruleContent": ["content": "$.body@js:with(JavaImporter(Packages.java.lang)){new String(result).trim().concat(':validated');}"]
            ]
            let fetch: BookReader.Fetch = { request in
                try check(request.value(forHTTPHeaderField: "X-Importer") == "7:102", "Actual importer-built request header after " + (row["id"] as! String))
                let body: [String: Any]
                switch request.url!.path {
                case "/search": body = ["books": [["name": " Java 导入书 ", "author": "夹具作者", "url": "/book"]]]
                case "/book": body = ["name": "Java 导入书", "author": "夹具作者", "toc": "/toc"]
                case "/toc": body = ["chapters": [["name": "第一章", "url": "/read/1"], ["name": "第二章", "url": "/read/2"]]]
                case "/read/1", "/read/2": body = ["body": " " + String(repeating: "导入后的正文" + request.url!.lastPathComponent, count: 40) + " "]
                default: throw ReaderError.invalidURL
                }
                return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self), url: request.url!)
            }
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            let report = await SourceValidator.check(source, keyword: "Java 导入书", fetch: fetch)
            try check(report.outcome == .samplePassed && report.observations.count == 5,
                      "Original importer survives source overrides through identity, catalog and two distinct bodies: " + (row["id"] as! String))
        }
        try check(ScriptRuntime.evaluate("Reflect.construct()", library: "Reflect.construct=function(){return 'source-construct';};") as? String == "source-construct",
                  "Trusted construction preserves the source's own Reflect method")
        print("PASS six original importer prototype mutations through actual headers/search/detail/catalog/two chapters, preserving source-defined Reflect")
    }
}
