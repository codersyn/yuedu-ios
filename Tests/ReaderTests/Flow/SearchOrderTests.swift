import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func searchOrdering() async throws {
        for json in [false, true] {
            for marker in ["", "+", "-", "-+"] {
                let reversed = marker.hasPrefix("-")
                let selection = json ? "$.books[*]" : "@css:.book"
                let name = json ? "$.name" : "a@text"
                let countName = name + "<js>var n=Number(source.get('counter')||'0')+1;source.put('counter',String(n));'第'+n+'书';</js>"
                let fields: [String: Any] = [
                    "bookSourceUrl": "https://fixture.invalid", "bookSourceName": "搜索顺序自产夹具", "searchUrl": "/search?q={{key}}",
                    "ruleSearch": ["bookList": marker + selection, "name": countName, "author": json ? "$.author" : ".author@text", "bookUrl": json ? "$.url" : "a@href"],
                    "ruleBookInfo": ["name": "h1@text", "author": ".author@text", "tocUrl": ".toc@href"],
                    "ruleToc": ["chapterList": "a", "chapterName": "text", "chapterUrl": "href"],
                    "ruleContent": ["content": ".content@text"]
                ]
                let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
                let fetch: BookReader.Fetch = { request in
                    let path = request.url!.path
                    let body: String
                    if path == "/search" {
                        if json {
                            body = String(decoding: try JSONSerialization.data(withJSONObject: ["books": (1...3).map { ["name": "第\($0)书", "author": "夹具作者", "url": "/book/\($0)"] }]), as: UTF8.self)
                        } else {
                            body = (1...3).map { "<div class='book'><a href='/book/\($0)'>第\($0)书</a><span class='author'>夹具作者</span></div>" }.joined()
                        }
                    } else if path.hasPrefix("/book/") {
                        body = "<h1>第\(path.split(separator: "/").last!)书</h1><span class='author'>夹具作者</span><a class='toc' href='/toc'>目录</a>"
                    } else if path == "/toc" {
                        body = "<a href='/c1'>第一章</a><a href='/c2'>第二章</a>"
                    } else {
                        body = "<div class='content'>" + String(repeating: "自产正文" + path, count: 80) + "</div>"
                    }
                    return ReaderPage(html: body, url: request.url!)
                }
                let store = try ScriptStateStore(fileURL: nil)
                let books = try await BookReader(source: source, stateStore: store, fetch: fetch).search("第3书")
                let order = reversed ? [3, 2, 1] : [1, 2, 3]
                try check(books.map(\.title) == order.map { "第\($0)书" } && books.map { $0.url.path } == order.map { "/book/\($0)" },
                          "search fields bind before final reversal: " + marker)
                let variables = RuleVariables(store: store, owner: "source", namespace: ScriptStateStore.namespace("source", source.sourceURL))
                try check(variables.get("counter") == "3", "search state executes once per original node")
                let report = await SourceValidator.check(source, keyword: "第3书", expectedTitle: "第3书", fetch: fetch,
                    stateStore: try ScriptStateStore(fileURL: nil))
                try check(report.outcome == .samplePassed && !report.issues.contains { $0.field == "ruleSearch.bookList" && $0.kind == .unsupported },
                          "original search modifiers preserve correct identity and two chapters")
                var unknown = fields
                unknown["ruleSearch"] = ["bookList": marker + "<js>book.getReadConfig()</js>", "name": "text", "bookUrl": "href"]
                let unsupported = try SourcePack.decode(JSONSerialization.data(withJSONObject: unknown)).sources[0]
                try check(SourceCompatibility.inspect(unsupported).contains { $0.field == "ruleSearch.bookList" && $0.kind == .unsupported },
                          "normalizing list prefixes retains unsupported host findings")
            }
        }
        print("PASS original HTML/JSON search modifiers, field evaluation order, correct identity/two chapters and retained host failures")
    }
}
