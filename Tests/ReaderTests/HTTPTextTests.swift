import Foundation
import CAndroidRegex

extension ReaderTests {
    static func httpText() async throws {
        let path = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Tests/ReaderTests/HTTPTextReferenceCases.json")
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as! [[String: Any]]
        for row in rows {
            let bytes = (row["bytes"] as! [Int]).map(UInt8.init)
            let text = try ReaderHTTPText.decode(Data(bytes), charset: row["charset"] as! String)
            try check(text.utf16.map(Int.init) == row["expected"] as! [Int], "Original HTTP decoder: \(row["id"]!)")
        }
        let bom = Data([0xef, 0xbb, 0xbf])
        try check(try ReaderRequest.decode(bom + Data("正文".utf8), declared: "UTF-8") == "正文", "Original HTTP removes UTF8 BOM")
        try check(try ReaderRequest.decode(bom, declared: "UTF-8").isEmpty, "BOM-only page is empty")
        try check(try ReaderRequest.decode(Data("<meta charset=gbk>中文".utf8), declared: "UTF-8").hasSuffix("中文"), "HTTP header charset precedes conflicting meta")
        try check(try ReaderRequest.decoded(Data([0xe2, 65]), charset: "UTF-8") == nil, "Page tolerance does not change script/signature codec")
        do { _ = try ReaderHTTPText.decode(Data([65]), charset: "unknown-source-codec"); throw NSError(domain: "unknown page charset accepted", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try ReaderHTTPText.decode(Data(repeating: 65, count: SourcePack.maximumBytes + 1), charset: "UTF-8"); throw NSError(domain: "oversized page accepted", code: 1) }
        catch ReaderError.unsupported { }
        var byte: UInt8 = 65
        try withUnsafePointer(to: &byte) { pointer in
            try check(yr_decode_http("UTF-8", pointer, Int32(SourcePack.maximumBytes + 1), nil, 0).kind == 3, "Native decoder rejects input boundary before reading")
            var unit: UInt16 = 0
            try withUnsafeMutablePointer(to: &unit) { output in
                try check(yr_decode_http("UTF-8", pointer, 1, output, Int32(SourcePack.maximumBytes + 1)).kind == 3, "Native decoder rejects output boundary before writing")
            }
        }
        for json in [false, true] {
            let fields: [String: Any] = [
                "bookSourceUrl": "https://http-text.invalid", "bookSourceName": "自产页面编码",
                "searchUrl": "/search",
                "ruleSearch": json ? ["bookList": "$.items", "name": "$.name", "author": "$.author", "bookUrl": "$.url"] : ["bookList": ".book", "name": "a@text", "author": ".author@text", "bookUrl": "a@href"],
                "ruleBookInfo": ["name": "h1@text", "author": ".author@text", "tocUrl": ".toc@href"],
                "ruleToc": ["chapterList": "a", "chapterName": "text", "chapterUrl": "href"],
                "ruleContent": ["content": "#body@text"]
            ]
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            var badJSON = false
            let fetch: BookReader.Fetch = { request in
                let url = request.url!
                let bytes: Data, charset: String?
                switch url.path {
                case "/search":
                    let text = json ? (badJSON ? "{broken" : #"{"items":[{"name":"编码书","author":"作者","url":"/book"}],"noise":""#) : "<div class=book><a href='/book'>编码书</a><span class=author>作者</span></div><aside>"
                    bytes = Data(text.utf8) + Data([0xe2, 65]) + Data((json ? "\"}" : "</aside>").utf8); charset = "UTF-8"
                case "/book":
                    bytes = bom + Data("<meta charset=gbk><h1>编码书</h1><span class=author>作者</span><a class=toc href='/toc'>目录</a>".utf8); charset = "UTF-8"
                case "/toc":
                    bytes = try ReaderRequest.encoded("<meta charset=gbk><a href='/one'>第一章</a><a href='/two'>第二章</a>", charset: "GBK") + Data([0x80]); charset = nil
                default:
                    bytes = try ReaderRequest.encoded("<div id=body>" + String(repeating: url.path == "/one" ? "第一章正常内容" : "第二章不同内容", count: 30), charset: "GB2312") + Data([0xc4, 0x3c]) + Data("/div>".utf8); charset = "GB2312"
                }
                return ReaderPage(html: try ReaderRequest.decode(bytes, declared: charset), url: url)
            }
            let report = await SourceValidator.check(source, keyword: "编码书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
            try check(report.outcome == .samplePassed, "Malformed HTTP bytes retain actual identity, catalog and two distinct chapters: \(report.detail)")
            if json {
                badJSON = true
                let failed = await SourceValidator.check(source, keyword: "编码书", fetch: fetch, stateStore: try ScriptStateStore(fileURL: nil))
                try check(failed.outcome != .samplePassed && failed.stage == "搜索", "Byte replacement does not turn broken JSON into readable source")
            }
        }
        print("PASS original HTTP byte replacement, BOM, limits and strict HTML/JSON reading flows")
    }
}
