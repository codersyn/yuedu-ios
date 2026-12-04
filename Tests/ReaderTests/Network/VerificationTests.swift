import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func verificationCodes() async throws {
        try await Task.detached { try VerificationChecks.run { value, message in try check(value, message) } }.value
        let base = URL(string: "https://code-flow.invalid")!
        let jar = URLSessionConfiguration.ephemeral.httpCookieStorage!
        let verified = HTTPCookie(properties: [.name:"challenge",.value:"verified",.domain:"code-flow.invalid",.path:"/"])!
        let fields: [String: Any] = [
            "bookSourceUrl":base.absoluteString, "bookSourceName":"验证码全链路夹具", "header":"{'X-Source':'fixture'}",
            "searchUrl": #"@js:var code=source.getVerificationCode('/code.png,{"method":"POST","body":"ignored=1","headers":{"X-Image":"fixture"}}');if(cookie.getKey(source.getKey(),'challenge')!=='verified')throw new Error('Confirmed image cookie missing');'/search?q='+encodeURIComponent(key)+'&code='+encodeURIComponent(code);"#,
            "ruleSearch":["bookList":"$.books", "name":"$.name", "author":"$.author", "bookUrl":"$.url"],
            "ruleBookInfo":["name":"$.name", "author":"$.author", "tocUrl":"$.toc"],
            "ruleToc":["chapterList":"$.chapters", "chapterName":"$.name", "chapterUrl":"$.url"],
            "ruleContent":["content":"$.body"]
        ]
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let imageHost = ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, verification: { request, done in
            do {
                guard case .remote(let image) = request.image else { throw NSError(domain:"wrong image mode",code:1) }
                try check(image.url?.path == "/code.png" && image.httpMethod == "GET" && image.httpBody == nil,
                          "Original Glide image uses GET even with POST options")
                try check(image.value(forHTTPHeaderField:"X-Source") == "fixture" && image.value(forHTTPHeaderField:"X-Image") == "fixture" && image.value(forHTTPHeaderField:"Content-Type") == nil,
                          "Image preserves source and explicit headers without invented POST Content-Type")
                done(.success(ReaderVerificationResult(text:" Ab 12 ", cookies:[verified])))
            } catch { done(.failure(error)) }
        })
        let fetch: BookReader.Fetch = { request in
            let object: [String: Any]
            switch request.url!.path {
            case "/search":
                let query = URLComponents(url:request.url!,resolvingAgainstBaseURL:false)!.queryItems!
                try check(query.first(where:{$0.name == "code"})?.value == " Ab 12 " && query.first(where:{$0.name == "q"})?.value == "验证码测试书", "Server receives raw entered code and original keyword")
                object = ["books":[["name":"验证码测试书","author":"作者","url":"/book"]]]
            case "/book": object = ["name":"验证码测试书","author":"作者","toc":"/toc"]
            case "/toc": object = ["chapters":[["name":"第一章","url":"/read/1"],["name":"第二章","url":"/read/2"]]]
            case "/read/1": object = ["body":String(repeating:"验证码验证后的第一章正文。",count:30)]
            case "/read/2": object = ["body":String(repeating:"验证码验证后的第二章不同正文。",count:30)]
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html:String(decoding:try JSONSerialization.data(withJSONObject:object),as:UTF8.self),url:request.url!)
        }
        let report = await SourceValidator.check(source,keyword:"验证码测试书",interaction:imageHost,fetch:fetch)
        try check(report.outcome == .samplePassed && !SourceCompatibility.inspect(source).contains(where:{$0.kind == .unsupported && $0.detail.contains("getVerificationCode")}), "Production image code leads to identity-consistent two chapters without a stale API-gap finding")
        print("PASS production source/Java verification code, original image GET/options, confirmed cookies and identity/two-chapter flow")

        try await Task.detached {
            let strings = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("VerificationCodeCases.json"))) as! [[String: Any]]
            for item in strings where (item["expected"] as! [String: Any])["accepted"] as? Bool == true {
                let points = item["codepoints"] as! [UInt32]
                let text = String(String.UnicodeScalarView(points.map { UnicodeScalar($0)! }))
                let host = ScriptInteraction(host: ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, verification: { _, done in
                    done(.success(ReaderVerificationResult(text: text, cookies: [])))
                }), base: base)
                let returned = try ScriptRuntime.evaluate("java.getVerificationCode('/code.png')", baseURL: base.absoluteString, cookies: jar, interaction: host) as? String
                try check(returned?.unicodeScalars.map(\.value) == points, "Actual JSC returns original Unicode codepoints including BOM and whitespace")
            }
            let imageData = Data(base64Encoded:(try JSONSerialization.jsonObject(with:Data(contentsOf:readerFixtureURL("VerificationImages.json"))) as! [[String:Any]])[0]["data"] as! String)!
            let embedded = ScriptInteraction(host:ReaderInteraction(present:{_,_ in},dismiss:{_ in},notify:{_ in},verification:{ request,done in
                if case .embedded(let bytes) = request.image, bytes == imageData { done(.success(ReaderVerificationResult(text:"0012",cookies:[]))) }
                else { done(.failure(NSError(domain:"embedded image lost",code:1))) }
            }),base:base)
            let result = try ScriptRuntime.evaluate("java.getVerificationCode('data:image/png;base64,"+imageData.base64EncodedString()+"')",baseURL:base.absoluteString,cookies:jar,interaction:embedded)
            try check(result as? String == "0012", "Embedded image and leading-zero code pass the actual JSC bridge")
            let cross = ScriptInteraction(host:ReaderInteraction(present:{_,_ in},dismiss:{_ in},notify:{_ in},verification:{ request,done in
                do {
                    guard case .remote(let image) = request.image else { throw ReaderError.invalidURL }
                    try check(image.value(forHTTPHeaderField:"Authorization") == nil && image.value(forHTTPHeaderField:"X-Image") == "explicit", "Source credentials are not sent to a foreign image; explicit options remain")
                    done(.success(ReaderVerificationResult(text:"cross",cookies:[])))
                } catch { done(.failure(error)) }
            }),base:base)
            cross.headers = ["Authorization":"FixtureSecret"]
            try check(ScriptRuntime.evaluate(#"java.getVerificationCode('https://foreign.invalid/img,{"headers":{"X-Image":"explicit"}}')"#,baseURL:base.absoluteString,bindings:["source":["bookSourceUrl":base.absoluteString]],cookies:jar,interaction:cross) as? String == "cross", "Cross-origin image bridge resumes")
            let slow = ScriptInteraction(host:ReaderInteraction(present:{_,_ in},dismiss:{_ in},notify:{_ in},verification:{_,done in
                Thread.sleep(forTimeInterval:0.7)
                done(.success(ReaderVerificationResult(text:"human",cookies:[])))
            }),base:base)
            try check(ScriptRuntime.evaluate("java.getVerificationCode('/code.png')+'-resumed'",baseURL:base.absoluteString,cookies:jar,interaction:slow) as? String == "human-resumed", "Human input wait does not consume the independent JS CPU budget")
        }.value
        print("PASS actual verification JSC embedded/foreign images, raw code and human wait separate from JS CPU time")

        for text in ["", " \u{00a0}"] {
            let empty = ReaderInteraction(present:{_,_ in},dismiss:{_ in},notify:{_ in},verification:{_,done in done(.success(ReaderVerificationResult(text:text,cookies:[verified])))})
            let failed = await SourceValidator.check(source,keyword:"验证码测试书",interaction:empty,fetch:fetch)
            try check(failed.outcome == .interaction && failed.stage == "搜索", "Empty input is unfinished human verification, not a broken site")
        }
        let missing = await SourceValidator.check(source,keyword:"验证码测试书",interaction:ReaderInteraction(present:{_,_ in},dismiss:{_ in},notify:{_ in}),fetch:fetch)
        try check(missing.outcome == .compatibility && missing.stage == "搜索", "Missing UI is a host limitation")
        let userCancelled = ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, verification: { _, done in done(.failure(ReaderInteractionError.cancelled)) })
        let userReport = await SourceValidator.check(source, keyword: "验证码测试书", interaction: userCancelled, fetch: fetch)
        try check(userReport.outcome == .interaction && userReport.stage == "搜索", "User closing the image dialog is unfinished interaction")
        var caughtFields = fields
        caughtFields["searchUrl"] = "@js:try{java.getVerificationCode('/code.png');}catch(e){}'/search';"
        let caughtSource = try SourcePack.decode(JSONSerialization.data(withJSONObject:caughtFields)).sources[0]
        let oversized = ReaderInteraction(present:{_,_ in},dismiss:{_ in},notify:{_ in},verification:{_,done in done(.success(ReaderVerificationResult(text:String(repeating:"a",count:4097),cookies:[])))})
        let caught = await SourceValidator.check(caughtSource,keyword:"验证码测试书",interaction:oversized,fetch:fetch)
        try check(caught.outcome == .compatibility && caught.stage == "搜索", "Caught verification budget cannot become a passed source")
        let opened = DispatchSemaphore(value:0)
        let pending = ReaderInteraction(present:{_,_ in},dismiss:{_ in},notify:{_ in},verification:{_,_ in opened.signal()})
        let task = Task.detached { await SourceValidator.check(source,keyword:"验证码测试书",interaction:pending,fetch:fetch) }
        let didOpen = await Task.detached { verificationOpened(opened) }.value
        try check(didOpen, "Production source opened its image input")
        task.cancel()
        let cancelled = await task.value
        try check(cancelled.outcome == .cancelled && cancelled.stage == "搜索", "Reader cancellation finishes image wait without site-invalid attribution")
        print("PASS production image empty/missing/cancelled input and preserved caught limits keep distinct failure evidence")
    }
}

private func verificationOpened(_ signal: DispatchSemaphore) -> Bool { signal.wait(timeout: .now() + 5) == .success }
