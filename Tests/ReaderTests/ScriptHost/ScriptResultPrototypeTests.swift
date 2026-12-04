import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func scriptResultPrototypes() async throws {
        let store = try ScriptStateStore(fileURL: nil)
        let variables = RuleVariables(store: store)
        let library = """
        Object.defineProperty(Object.prototype,'unexpected',{
          enumerable:true,get:function(){java.put('getterCalled','yes');throw new Error('inherited getter ran');}
        });
        Object.setPrototypeOf=function(){throw new Error('public setter ran');};
        """
        for code in [
            "({own:1,nested:{value:2},items:[{text:'正文'},null,3]})",
            "[{own:1},[2,{text:'正文'}],null]"
        ] {
            let actual = try ScriptRuntime.evaluate(code, library: library, variables: variables)
            let expected = try ScriptRuntime.evaluate(code)
            let actualJSON = try JSONSerialization.data(withJSONObject: [actual ?? NSNull()], options: .sortedKeys)
            let expectedJSON = try JSONSerialization.data(withJSONObject: [expected ?? NSNull()], options: .sortedKeys)
            try check(actualJSON == expectedJSON, "Only JSON own properties reach native objects at every depth")
            try check(variables.get("getterCalled").isEmpty, "Native result bridging never invokes inherited getters")
        }
        let own = try ScriptRuntime.evaluate(#"JSON.parse('{"__proto__":{"own":true},"text":"\ufeff正文🙂","empty":[]}')"#,
            library: library, variables: variables) as? [String: Any]
        try check((own?["__proto__"] as? [String: Bool])?["own"] == true && own?["text"] as? String == "\u{FEFF}正文🙂" && (own?["empty"] as? [Any])?.isEmpty == true,
                  "Own __proto__, leading BOM, Unicode and empty arrays survive the private clone")
        let scriptValue = try ScriptRuntime.evaluate("""
        Object.prototype.sourceMethod=function(){return 'source-object';};
        Array.prototype.sourceMethod=function(){return 'source-array';};
        [({}).sourceMethod(),[].sourceMethod(),Object.getPrototypeOf({})===Object.prototype]
        """, library: library, variables: variables) as? [Any]
        try check(scriptValue?.count == 3 && scriptValue?[0] as? String == "source-object" && scriptValue?[1] as? String == "source-array" && scriptValue?[2] as? Bool == true,
                  "Source objects retain their normal prototypes and source-defined methods")
        let ordinaryGetter = try ScriptRuntime.evaluate("({get own(){java.put('ownGetter','yes');return 'kept';}})", library: library, variables: variables) as? [String: String]
        try check(ordinaryGetter?["own"] == "kept" && variables.get("ownGetter") == "yes" && variables.get("getterCalled").isEmpty,
                  "Source own getter still runs within JSON serialization")

        let fields: [String: Any] = [
            "bookSourceUrl": "https://prototype-fixture.invalid", "bookSourceName": "自产返回原型",
            "jsLib": library,
            "header": "@js:({'X-Own':'fixture'})", "searchUrl": "/search",
            "ruleSearch": ["bookList": "@js:JSON.parse(result).books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "@js:JSON.parse(result).items", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "@js:JSON.parse(result).body"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let fetch: BookReader.Fetch = { request in
            try check(request.value(forHTTPHeaderField: "X-Own") == "fixture" && request.value(forHTTPHeaderField: "unexpected") == nil,
                      "Native request contains only intended dynamic headers")
            let url = request.url!, value: [String: Any]
            switch url.path {
            case "/search": value = ["books": [["name": "结果书", "author": "作者", "url": "/book"]]]
            case "/book": value = ["name": "结果书", "author": "作者", "toc": "/toc"]
            case "/toc": value = ["items": [["name": "一", "url": "/one"], ["name": "二", "url": "/two"]]]
            default: value = ["body": String(repeating: "返回原型不同正文" + url.path, count: 40)]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: url)
        }
        let report = await SourceValidator.check(source, keyword: "结果书", expectedTitle: "结果书", fetch: fetch, stateStore: store)
        try check(report.outcome == .samplePassed, "Private-clone bridging preserves strict identity, catalog and two distinct bodies: \(report.detail)")
        print("PASS private JSON clone prototypes, inherited getter isolation, own data/BOM/Unicode, source behavior and strict reading flow")
    }
}
