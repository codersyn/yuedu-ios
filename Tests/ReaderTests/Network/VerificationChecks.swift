import Foundation
import LegadoImport
@testable import LegadoReader

enum VerificationChecks {
    static func run(_ check: @escaping (Bool, String) throws -> Void) throws {
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("VerificationCodeCases.json"))) as! [[String: Any]]
        for item in cases {
            let points = item["codepoints"] as! [UInt32]
            let text = String(String.UnicodeScalarView(points.map { UnicodeScalar($0)! }))
            let expected = item["expected"] as! [String: Any]
            do {
                let value = try ReaderVerificationResult.checkedText(text)
                try check(expected["accepted"] as? Bool == true && value.unicodeScalars.map(\.value) == expected["codepoints"] as? [UInt32], "Pinned original code text: " + (item["id"] as! String))
            } catch ReaderInteractionError.emptyCode {
                try check(expected["accepted"] as? Bool == false, "Only original blank input is rejected")
            }
        }
        let images = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("VerificationImages.json"))) as! [[String: Any]]
        for (index, item) in images.enumerated() {
            let data = Data(base64Encoded: item["data"] as! String)!
            if index == 0 {
                let image = try ReaderVerificationImage.decode(data)
                try check(image.width == 2 && image.height == 1, "Actually decode a synthetic image with ImageIO")
                try check(ReaderVerificationImage.dataURI("data:image/png;base64," + data.base64EncodedString()) == data, "Embedded image retains bytes")
            } else {
                do { _ = try ReaderVerificationImage.decode(data); throw NSError(domain: "image dimensions unbounded", code: 1) }
                catch ReaderError.unsupported { }
            }
        }
        do { _ = try ReaderVerificationImage.decode(Data("<html>login</html>".utf8)); throw NSError(domain: "HTML accepted as image", code: 1) }
        catch let error as NSError { try check(error.domain == "图片验证码", "Unknown image response stays unconfirmed") }
        for input in ["data:text/plain;base64,YQ==", "data:image/png,YQ==", "data:image/png;base64,%YQ==", "data:image/png;base64,A"] {
            do { _ = try ReaderVerificationImage.dataURI(input); throw NSError(domain: "bad embedded image", code: 1) }
            catch ReaderError.configuration { }
        }
        do { _ = try ReaderVerificationImage.decode(Data(repeating: 0, count: 2 * 1024 * 1024 + 1)); throw NSError(domain: "image bytes unbounded", code: 1) }
        catch ReaderError.unsupported { }
        do { _ = try ReaderVerificationResult.checkedText(String(repeating: "a", count: 4097)); throw NSError(domain: "input bytes unbounded", code: 1) }
        catch ReaderError.unsupported { }
        print("PASS 18 original verification strings, actual ImageIO decoding and strict image/input bounds")

        let base = URL(string: "https://verification.invalid")!
        let jar = URLSessionConfiguration.ephemeral.httpCookieStorage!
        let isolated = URLSessionConfiguration.ephemeral.httpCookieStorage!
        func cookie(_ name: String) -> HTTPCookie { HTTPCookie(properties: [.name:name,.value:name,.domain:"verification.invalid",.path:"/"])! }
        jar.setCookie(cookie("old")); isolated.setCookie(cookie("other"))
        var dismissals = 0
        let host = ReaderInteraction(present: { request, done in
            done(.success(ReaderBrowserResult(page: ReaderPage(html: "browser", url: request.request.url!), cookies: jar.cookies ?? [])))
        }, dismiss: { _ in dismissals += 1 }, notify: { _ in }, verification: { request, done in
            do {
                try check(request.isActive && request.timeout > 0, "Verification request is live")
                if case .remote(let image) = request.image { try check(image.url == base, "Exact image request reaches the UI host") }
                done(.success(ReaderVerificationResult(text: " Ab 12 ", cookies: [cookie("confirmed")])))
            } catch { done(.failure(error)) }
        })
        let interaction = ScriptInteraction(host: host, base: base)
        try check(interaction.verificationCode(.remote(URLRequest(url: base)), storage: jar) == " Ab 12 ", "Code returns without trimming or coercion")
        try check(jar.cookies?.map(\.name) == ["confirmed"] && isolated.cookies?.map(\.name) == ["other"], "Only confirmed source-local cookies are synchronized")
        _ = try interaction.browse("/browser", title: "验证", base: base.absoluteString, storage: jar)
        _ = try interaction.verificationCode(.remote(URLRequest(url: base)), storage: jar)
        do { _ = try interaction.verificationCode(.remote(URLRequest(url: base)), storage: jar); throw NSError(domain: "shared interaction count ignored", code: 1) }
        catch ReaderInteractionError.timedOut { }
        try check(dismissals == 3, "Browser and image share one bounded interaction allowance")
        let missing = ScriptInteraction(host: ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }))
        do { _ = try missing.verificationCode(.remote(URLRequest(url: base)), storage: jar); throw NSError(domain: "missing UI hidden", code: 1) }
        catch ReaderInteractionError.unavailable { }
        for text in ["", " \u{00a0}"] {
            let empty = ScriptInteraction(host: ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, verification: { _, done in
                done(.success(ReaderVerificationResult(text: text, cookies: [cookie("forbidden")])))
            }))
            do { _ = try empty.verificationCode(.remote(URLRequest(url: base)), storage: jar); throw NSError(domain: "empty code hidden", code: 1) }
            catch ReaderInteractionError.emptyCode { }
            try check(jar.cookies?.map(\.name) == ["confirmed"], "Empty code cannot publish partial cookies")
        }
        print("PASS verification text/cookie/source isolation, unavailable UI, empty input and shared browser allowance")

        var late: ReaderInteraction.VerificationCompletion?
        var expired: ReaderVerificationRequest?
        let timed = ScriptInteraction(host: ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, verification: { request, done in
            expired = request; late = done
        }), timeout: 0.01)
        do { _ = try timed.verificationCode(.remote(URLRequest(url: base)), storage: jar); throw NSError(domain: "code timeout hidden", code: 1) }
        catch ReaderInteractionError.timedOut { }
        late?(.success(ReaderVerificationResult(text: "late", cookies: [cookie("forbidden")])))
        try check(expired?.isActive == false && jar.cookies?.map(\.name) == ["confirmed"], "Late code cannot publish cookies or revive its request")
        let blocked = ScriptInteraction(host: ReaderInteraction(present: { _, _ in }, dismiss: { _ in }, notify: { _ in }, verification: { _, done in
            Thread.sleep(forTimeInterval: 0.03)
            done(.success(ReaderVerificationResult(text: "late", cookies: [cookie("forbidden")])))
        }), timeout: 0.01)
        do { _ = try blocked.verificationCode(.remote(URLRequest(url: base)), storage: jar); throw NSError(domain: "blocked UI extended deadline", code: 1) }
        catch ReaderInteractionError.timedOut { }
        let cancelled = ScriptInteraction(host: host); cancelled.cancel()
        do { _ = try cancelled.verificationCode(.remote(URLRequest(url: base)), storage: jar); throw NSError(domain: "cancelled code resumed", code: 1) }
        catch ReaderInteractionError.cancelled { }
        try check(jar.cookies?.map(\.name) == ["confirmed"], "Timeout and cancellation cannot publish partial cookies")
        print("PASS verification absolute deadlines, synchronous/late completion and cancellation without cookie mutation")
    }
}
