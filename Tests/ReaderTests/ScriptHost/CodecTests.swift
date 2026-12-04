import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func codecs() throws {
        let forms = try ScriptRuntime.evaluate("[java.encodeURI('中 &/~!*()'),java.encodeURI('中文','GBK'),java.encodeURI('A中B文','UTF-16'),source.encodeURI('x y')]", bindings: ["source": ["bookSourceUrl": "https://fixture.invalid"]]) as! [String]
        try check(forms == ["%E4%B8%AD+%26%2F%7E%21*%28%29", "%D6%D0%CE%C4", "A%FE%FF%4E%2DB%FE%FF%65%87", "x+y"],
                  "java/source encodeURI uses Java form encoding and groups charset conversions")
        let times = try ScriptRuntime.evaluate("[java.timeFormatUTC(0,'yyyy-MM-dd HH:mm:ss Z',28800000),java.timeFormatUTC(0,'HH:mm:ss',-3600000),java.timeFormatUTC(0,'ss.SSS',1),java.timeFormatUTC(0,'ss.SSS',-1)]") as! [String]
        try check(times == ["1970-01-01 08:00:00 +0800", "23:00:00", "00.001", "59.999"], "SimpleTimeZone offset is milliseconds, including sign and subsecond precision")
        try check(ScriptRuntime.evaluate("[java.base64Encode('f'),java.base64Encode('f',0),java.base64Encode('f',1),java.base64Encode('f',3),java.base64Encode('f',4),java.base64Encode('f',7),java.base64Encode('\\uFFFF',10),java.base64Encode('',0)]") as? [String]
            == ["Zg==", "Zg==\n", "Zg\n", "Zg", "Zg==\r\n", "Zg", "77-_", ""], "Base64 wrap/padding/CRLF/URL-safe/empty flags")
        let long = String(repeating: "a", count: 58)
        try check(ScriptCodecs.encode(Data(long.utf8), flags: 0) == String(repeating: "YWFh", count: 19) + "\nYQ==\n", "Android Base64 wraps at 76 columns and terminates final line")
        try check(ScriptRuntime.evaluate("[java.base64Decode('5Lit'),java.base64Decode('1tDOxA==','GBK'),java.base64Decode('Zg',0),java.base64Decode('gA=='),java.base64Decode('!'),java.base64Decode('77-_'),java.base64Decode('A')]") as? [String]
            == ["中", "中文", "f", "�", "", "\u{ffff}", ""], "Hutool text decoding preserves permissive alphabet, charset, tails and UTF8 replacement")
        try check(ScriptRuntime.evaluate("[java.base64DecodeToByteArray('-_8',8),java.base64DecodeToByteArray('+/8',0),java.base64DecodeToByteArray('!'),java.base64DecodeToByteArray('--__',0)]") as? [[Int]]
            == [[-5,-1],[-5,-1],[],[]], "byte overload selects Android alphabet and skips nonalphabet bytes")
        let nullable = try ScriptRuntime.evaluate("[java.base64Decode(null),java.base64DecodeToByteArray(null),java.base64DecodeToByteArray('  '),java.base64Decode('')]") as! [Any]
        try check(nullable.prefix(3).allSatisfy { $0 is NSNull } && nullable[3] as? String == "", "null/blank byte inputs and empty text retain distinct results")
        for script in ["java.base64DecodeToByteArray('A')", "java.base64DecodeToByteArray('Zg=')", "java.base64DecodeToByteArray('Zg===')", "java.base64Decode('Zg==Zg==',0)"] {
            do { _ = try ScriptRuntime.evaluate(script); throw NSError(domain: "invalid codec input accepted", code: 1) }
            catch ScriptCodecs.DecodingError.invalidBase64 { }
        }
        for script in ["java.base64Encode('f',1.5)", "java.base64Encode('f',2147483648)"] {
            do { _ = try ScriptRuntime.evaluate(script); throw NSError(domain: "invalid codec flags accepted", code: 1) }
            catch ReaderError.configuration { }
        }
        for script in ["java.base64Decode('Zg==',true)", "java.base64Encode('f','GBK')", "java.encodeURI('text',2)"] {
            do { _ = try ScriptRuntime.evaluate(script); throw NSError(domain: "invalid codec signature accepted", code: 1) }
            catch ScriptRuntime.ScriptError.failed { }
        }
        print("PASS exact form encoding, millisecond timezones and Base64 overloads/flags")
    }

    static func codecFlow() async throws {
        let base = URL(string: "https://fixture.invalid")!
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "自产编码链路",
            "searchUrl": "@js:'/search?q='+java.encodeURI(key,'GBK')",
            "ruleSearch": ["bookList": "$.books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "$.chapters", "chapterName": "$.title", "chapterUrl": "$.url"],
            "ruleContent": ["content": "@js:java.base64Decode(JSON.parse(src).body,'GBK')"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let chapterOne = String(repeating: "第一章内容。", count: 25)
        let chapterTwo = String(repeating: "第二章情节。", count: 25)
        let fetch: BookReader.Fetch = { request in
            let html: String
            switch request.url!.path {
            case "/search":
                try check(request.url!.absoluteString.hasSuffix("?q=%D6%D0%CE%C4"), "production search uses explicit source charset")
                html = #"{"books":[{"name":"中文","author":"自产作者","url":"/book"}]}"#
            case "/book": html = #"{"name":"中文","author":"自产作者","toc":"/toc"}"#
            case "/toc": html = #"{"chapters":[{"title":"第一章","url":"/c1"},{"title":"第二章","url":"/c2"}]}"#
            case "/c1", "/c2":
                let body = request.url!.path == "/c1" ? chapterOne : chapterTwo
                let encoded = ScriptCodecs.encode(try ReaderRequest.encoded(body, charset: "GBK"), flags: 0)
                html = String(decoding: try JSONSerialization.data(withJSONObject: ["body": encoded]), as: UTF8.self)
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: html, url: request.url!)
        }
        let report = await SourceValidator.check(source, keyword: "中文", expectedTitle: "中文", fetch: fetch)
        try check(report.outcome == .samplePassed && report.observations.count == 5,
                  "production validator reads identity, toc and two distinct charset-decoded chapters")
        var damaged = fields
        damaged["ruleContent"] = ["content": "@js:java.bytesToStr(java.base64DecodeToByteArray(JSON.parse(src).body,0))"]
        let damagedSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: damaged)).sources[0]
        let failed = await SourceValidator.check(damagedSource, keyword: "中文", expectedTitle: "中文", fetch: { request in
            if request.url!.path == "/c1" { return ReaderPage(html: #"{"body":"Zg==Zg=="}"#, url: request.url!) }
            return try await fetch(request)
        })
        try check(failed.outcome == .uncertain && failed.stage == "正文第 1 章" && failed.detail.contains("Base64"),
                  "damaged response data is not falsely attributed to source configuration, compatibility or website availability")
        print("PASS production source validation with form search and charset Base64 chapters")
    }
}
