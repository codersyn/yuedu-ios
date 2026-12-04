import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func extractions() async throws {
        let base = URL(string: "https://fixture.invalid")!, context = RuleContext()
        let raw = "before<row>甲|/a|作者</row><row>乙|/b|</row>after"
        let rows = try ReaderRules.nodes(":<row>([^|]+)\\|([^|]+)\\|([^<]*)</row>", in: .page(raw, base), context: context)
        try check(rows.count == 2 && ReaderRules.string("$1", in: rows[0], context: context) == "甲", "regex list captures raw original response")
        try check(ReaderRules.string("作者：$3，书名：$1##甲##改", in: rows[0], context: context) == "作者：作者，书名：改", "capture substitution and replacement")
        try check(ReaderRules.string("$3/$99", in: rows[1], context: context) == "/", "unmatched and out-of-range groups become empty")
        let narrowed = try ReaderRules.nodes(":<row>.*?</row>&&<row>([^|]+)\\|([^|]+)\\|([^<]*)</row>", in: .page(raw, base), context: context)
        try check(narrowed.count == 2, "regex list patterns concatenate matches before next stage")
        let filtered = try ReaderRules.nodes(":<row>([^|]+)\\|([^|]+)\\|([^<]*)</row>@js:result.filter(function(x){return x[1]==='乙';})", in: .page(raw, base), context: context)
        try check(filtered.count == 1 && ReaderRules.string("$1", in: filtered[0], context: context) == "乙", "structured capture groups pass through list JS")
        let literal = RuleNode.captures(["whole", "{{throw new Error('data executed')}}"], base)
        try check(ReaderRules.string("$1{{' literal'}}", in: literal, context: context) == "{{throw new Error('data executed')}} literal", "captured values never become executable templates")
        let fields: [String: Any] = ["bookSourceUrl": base.absoluteString, "bookSourceName": "正则阅读夹具", "searchUrl": "/search",
            "ruleSearch": ["bookList": ":<row>([^|]+)\\|([^|]+)\\|([^<]*)</row>", "name": "$1", "bookUrl": "$2", "author": "$3"],
            "ruleBookInfo": ["name": "h1@text", "author": "small@text", "tocUrl": "a@href"],
            "ruleToc": ["chapterList": ":<c name='(.*?)' url='(.*?)' />", "chapterName": "$1", "chapterUrl": "$2"],
            "ruleContent": ["content": "p@text"]]
        let record = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let report = await SourceValidator.check(record, keyword: "甲", fetch: { request in
            let text: String
            switch request.url!.path {
            case "/search": text = raw
            case "/a": text = "<h1>甲</h1><small>作者</small><a href='/toc'>目录</a>"
            case "/toc": text = "<c name='第一章' url='/read/1' /><c name='第二章' url='/read/2' />"
            default: text = "<p>" + String(repeating: "正确正文" + request.url!.lastPathComponent, count: 30) + "</p>"
            }
            return ReaderPage(html: text, url: request.url!)
        })
        try check(report.outcome == .samplePassed, "regex search/catalog passes identity and two chapters using raw quote-preserving data")
        print("PASS regex list/captures, chained matching, literal data and complete reading validation")

        let root = try HTMLRules.document((0..<6).map { "<p>\($0)</p>" }.joined(), base: base)
        for (rule, expected) in [("tag.p[0:3]", ["0","1","2","3"]), ("tag.p[1:5:2]", ["1","3","5"]),
            ("tag.p[-1:0]", ["5","4","3","2","1","0"]), ("tag.p[!0:2,5]", ["3","4"]),
            ("tag.p[-1,1:3,1]", ["5","1","2","3"]), ("tag.p[99:-99:0]", ["5"]), ("tag.p.0:2", ["0","2"])] {
            let selected = try HTMLRules.nodes(rule, in: root).map { try $0.text() }
            try check(selected == expected, "original inclusive default-selector range \(rule)")
        }
        let empty = try HTMLRules.nodes("tag.p[99:100]", in: root); try check(empty.isEmpty, "same-side out of range stays empty")
        do { _ = try DefaultIndices.parse("tag.p[9223372036854775808]"); throw NSError(domain: "overflowing selector accepted", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS default selector inclusive ranges, direction/step/exclusion/order and boundaries")
    }
}
