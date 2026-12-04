import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func scriptSegments() async throws {
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("ScriptSegmentsCases.json"))) as! [[String: Any]]
        try check(cases.count == 28, "frozen original script segment coverage")
        for item in cases {
            let input = item["input"] as! String
            let expected = item["expected"] as! [[String: Any]]
            var remaining = input, actual: [[String: Any]] = []
            while let part = RuleSyntax.firstScript(remaining) {
                actual.append(["prefix": part.prefix, "code": part.code, "suffix": part.suffix, "inline": part.isInline])
                remaining = part.suffix
                try check(actual.count <= 64, "script segment cursor advances")
            }
            try check(JSONSerialization.data(withJSONObject: actual, options: .sortedKeys) == JSONSerialization.data(withJSONObject: expected, options: .sortedKeys),
                      "original JS_PATTERN segments: " + (item["name"] as! String))
            var urlExpected: [[String: String]] = []
            remaining = input
            for part in expected {
                let prefix = part["prefix"] as! String
                if !prefix.isEmpty { urlExpected.append(["kind": "literal", "text": prefix]) }
                urlExpected.append(["kind": "script", "text": part["code"] as! String])
                remaining = part["suffix"] as! String
            }
            if !remaining.isEmpty { urlExpected.append(["kind": "literal", "text": remaining]) }
            let urlActual = try URLScripts.segments(input).map { part -> [String: String] in
                switch part {
                case .literal(let text): return ["kind": "literal", "text": text]
                case .script(let text): return ["kind": "script", "text": text]
                }
            }
            try check(urlActual == urlExpected, "URL segments share the fixed original delimiters")
        }
        for mode in ["list", "url", "pure"] {
            var fields: [String: Any] = [
                "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "脚本分段自产夹具", "searchUrl": "/search?q={{key}}",
                "ruleSearch": ["bookList": ".book", "name": "a@text", "author": ".author@text", "bookUrl": "a@href"],
                "ruleBookInfo": ["name": "h1@text", "author": ".author@text", "tocUrl": ".toc@href"],
                "ruleToc": ["chapterList": "a", "chapterName": "text", "chapterUrl": "href"],
                "ruleContent": ["content": ".content@text"]
            ]
            if mode == "list" {
                var rules = fields["ruleSearch"] as! [String: String]
                rules["bookList"] = #"<js>var m=String(result).match(/data-id="([^"]+)"/);m?result:"";</js>.book"#
                fields["ruleSearch"] = rules
            } else if mode == "url" {
                fields["searchUrl"] = #"<js>var re=/data-id="([^"]+)"/;"/search?q="+encodeURIComponent(key);</js>"#
            } else {
                fields["ruleContent"] = ["content": "<js>var marker='@js:';java.getString('.content@text')</js>"]
            }
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            let fetch: BookReader.Fetch = { request in
                let body: String
                switch request.url!.path {
                case "/search":
                    try check(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "片段夹具书", "script URL retains the requested keyword")
                    body = #"<div data-id="7" class="book"><a href="/book">片段夹具书</a><span class="author">夹具作者</span></div>"#
                case "/book": body = #"<h1>片段夹具书</h1><span class="author">夹具作者</span><a class="toc" href="/toc">目录</a>"#
                case "/toc": body = #"<a href="/c1">第一章</a><a href="/c2">第二章</a>"#
                default: body = "<div class='content'>" + String(repeating: "自产正文" + request.url!.path, count: 80) + "</div>"
                }
                return ReaderPage(html: body, url: request.url!)
            }
            let report = await SourceValidator.check(source, keyword: "片段夹具书", expectedTitle: "片段夹具书",
                fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
            try check(report.outcome == .samplePassed && !report.issues.contains { $0.kind == .unsupported },
                      "regex/literal delimiters preserve identity and two chapters: " + mode)
        }
        print("PASS 28 original script segment inputs, URL parity and regex/literal-backed production identity/two-chapter flows")
    }
}
