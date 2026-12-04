import Foundation
import LegadoImport

private func require(_ value: @autoclosure () -> Bool, _ message: String) throws {
    if !value() { throw NSError(domain: "LibraryTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
private func pack(_ name: String, id: String = "one") throws -> SourcePack {
    try SourcePack.decode(JSONSerialization.data(withJSONObject: ["bookSourceUrl": id,
        "bookSourceName": name, "future": ["keep": true]]))
}

@main
struct LibraryTests {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(UUID().uuidString)
        let file = root.appendingPathComponent("sources.json")
        let library = SourceLibrary(file: file)
        try library.load()
        try library.merge(pack("first"))
        try library.merge(pack("second", id: "two"))
        try library.merge(pack("updated"))
        let restored = SourceLibrary(file: file)
        try restored.load()
        try require(restored.sources.map(\.name) == ["updated", "second"], "merge/restart")
        try require((restored.sources[0].fields["future"] as? [String: Bool])?["keep"] == true, "unknown fields")
        print("PASS persistence, updates and restart")

        let scalarFile = root.appendingPathComponent("scalar-sources.json")
        let scalars = SourceLibrary(file: scalarFile); try scalars.load()
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/Fixtures/SourceRateScalarCases.json"))) as! [[String: Any]]
        for (index, item) in fixture.enumerated() {
            let json = "{\"bookSourceUrl\":\"scalar-\(index)\",\"bookSourceName\":\"自产\",\"concurrentRate\":\(item["raw"] as! String)}"
            try scalars.merge(SourcePack.decode(Data(json.utf8)))
        }
        let scalarRestored = SourceLibrary(file: scalarFile); try scalarRestored.load()
        for (index, item) in fixture.enumerated() {
            let value = try scalarRestored.sources[index].concurrentRateValue()
            try require(value == item["expected"] as? String, "Original rate value changes after persistence: \(index)")
        }
        print("PASS original Gson rate scalar spellings survive persistence and restart")

        let before = try Data(contentsOf: file)
        do { try library.merge(SourcePack.decode(Data("[]".utf8))); fatalError("empty import accepted") }
        catch SourceLibraryError.emptyImport { }
        try require(tryData(file) == before, "empty import changed disk")
        let oversized = try pack(String(repeating: "x", count: SourcePack.maximumBytes - 100))
        // Existing second source makes the combined store exceed its total limit.
        let limitFile = root.appendingPathComponent("limit.json")
        let limitStore = SourceLibrary(file: limitFile)
        try limitStore.load()
        try limitStore.merge(pack(String(repeating: "y", count: 1024), id: "two"))
        let limitBefore = try Data(contentsOf: limitFile)
        do { try limitStore.merge(oversized); fatalError("oversized store accepted") }
        catch SourceImportError.tooLarge { }
        try require(tryData(limitFile) == limitBefore && limitStore.sources.count == 1, "failed save changed state")
        print("PASS failed imports preserve disk and memory")

        try Data("[null]".utf8).write(to: file)
        do { try restored.load(); fatalError("damaged store accepted") }
        catch SourceLibraryError.damagedStore { }
        do { try restored.merge(pack("overwrite")); fatalError("damaged store overwritten") }
        catch SourceLibraryError.damagedStore { }
        try require(tryData(file) == Data("[null]".utf8), "damaged file not preserved")
        print("PASS corrupt store blocks writes")

        let base = CommandLine.arguments[2]
        let valid = try await SourceDownload.fetch(base + "/ok")
        try require(tryPackCount(valid) == 1, "download decode")
        let redirect = try await SourceDownload.fetch(base + "/redirect")
        try require(redirect == valid, "redirect changed payload")
        for path in ["/error", "/declared-large", "/stream-large"] {
            do { _ = try await SourceDownload.fetch(base + path); fatalError("accepted \(path)") }
            catch let error as SourceDownloadError {
                guard case .status(503) = error, path == "/error" else { throw error }
            } catch SourceImportError.tooLarge {
                try require(path != "/error", "wrong failure")
            }
        }
        let retained = try await SourceDownload.page(URLRequest(url:URL(string:base + "/error")!),acceptHTTPError:true)
        try require(retained.status == 503 && !retained.data.isEmpty, "explicit response hooks retain asynchronous HTTP error body")
        print("PASS HTTP, redirects, optional HTTP error response and declared/streamed size limits")
        let singleQuoted = try SourceHeaders.decode("{'User-Agent': 'fixture agent', 'X-Fixture': '中文'}")
        try require(singleQuoted == ["User-Agent": "fixture agent", "X-Fixture": "中文"], "single-quoted static source headers")
        let escapedHeaders = try SourceHeaders.decode(#"{'X-Fixture': 'it\'s "quoted" \\ \u4e2d', "User-Agent": "fixture's agent"}"#)
        try require(escapedHeaders == ["X-Fixture": "it's \"quoted\" \\ 中", "User-Agent": "fixture's agent"], "mixed quotes and escapes")
        var quotedRequest = URLRequest(url: URL(string: base + "/headers")!)
        quotedRequest.allHTTPHeaderFields = try SourceHeaders.decode("{'X-Fixture': 'yes', 'Cookie': 'fixture=1', 'Authorization': 'Bearer fixture'}")
        let quotedPage = try await SourceDownload.page(quotedRequest)
        let quotedEcho = try JSONSerialization.jsonObject(with: quotedPage.data) as! [String: String]
        try require(quotedEcho == quotedRequest.allHTTPHeaderFields, "single-quoted headers not sent")
        let scalarRows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/SourceLibraryTests/HeaderScalarCases.json"))) as! [[String: Any]]
        let scalarProfiles = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/SourceLibraryTests/HeaderScalarReaderWrapped.json"))) as! [[String: Any]]
        try require(scalarRows.count == 4 && scalarProfiles.count == 4, "original header scalar coverage")
        for (row, profile) in zip(scalarRows, scalarProfiles) {
            let output = profile["output"] as! [String: Any]
            try require(row["id"] as? String == profile["id"] as? String && output["accepted"] as? Bool == true,
                        "original header scalar identity and acceptance")
            let expected = Dictionary(uniqueKeysWithValues: (output["pairs"] as! [[String]]).map { ($0[0], $0[1]) })
            let actual = try SourceHeaders.decode(row["text"] as! String)
            try require(actual == expected, "original header scalar String adapter mismatch")
            var scalarRequest = URLRequest(url: URL(string: base + "/headers")!)
            scalarRequest.allHTTPHeaderFields = actual
            let scalarPage = try await SourceDownload.page(scalarRequest)
            let echo = try JSONSerialization.jsonObject(with: scalarPage.data) as! [String: String]
            let expectedEcho = Dictionary(uniqueKeysWithValues: ["X-Fixture", "Cookie", "Authorization"].map { ($0, expected[$0] ?? "") })
            try require(echo == expectedEcho, "original scalar headers not sent as exact strings")
        }
        print("PASS original numeric, Boolean, nested and raw scalar headers through actual HTTP")
        for value in ["keep-alive", "close", "Keep-Alive"] {
            let connectionHeaders = try SourceHeaders.decode(["Connection":value,"X-Fixture":"connection"])
            var connectionRequest = URLRequest(url:URL(string:base + "/connection")!)
            connectionRequest.allHTTPHeaderFields = connectionHeaders
            let loaded = try await SourceDownload.page(connectionRequest)
            let echo = try JSONSerialization.jsonObject(with:loaded.data) as! [String:String]
            try require(echo["Connection"]?.lowercased() == value.lowercased() && echo["X-Fixture"] == "connection", "supported source Connection directive reaches real HTTP")
        }
        for value in ["upgrade", "keep-alive, Upgrade"] {
            do { _ = try SourceHeaders.decode(["Connection":value]); fatalError("unknown connection directive accepted") }
            catch SourceHeaders.HeaderError.unsupportedConnection { }
        }
        print("PASS source keep-alive/close through actual HTTP and explicit unknown Connection boundary")
        for invalid in ["{'X-Fixture': 'unterminated}", "{'X-Fixture': function(){return 'x'}}", "{'X-Fixture': 'x\\r\\nInjected: yes'}", #"{'X-Fixture': '\x41'}"#, String(repeating: "x", count: 65537)] {
            do { _ = try SourceHeaders.decode(invalid); fatalError("invalid static header accepted") }
            catch is SourceHeaders.HeaderError { }
        }
        print("PASS single-quoted static headers, mixed escapes and unsafe inputs")
        let headers = try SourceHeaders.decode(#"{"X-Fixture":"yes","Cookie":"fixture=1","Authorization":"Bearer fixture"}"#)
        var request = URLRequest(url: URL(string: base + "/headers")!)
        request.allHTTPHeaderFields = headers
        let echoed = try await SourceDownload.page(request)
        let direct = try JSONSerialization.jsonObject(with: echoed.data) as! [String: String]
        try require(direct == headers, "headers not sent")
        request.url = URL(string: base + "/cross-origin")!
        let redirected = try await SourceDownload.page(request)
        let stripped = try JSONSerialization.jsonObject(with: redirected.data) as! [String: String]
        try require(stripped.values.allSatisfy { $0.isEmpty }, "headers leaked across origin")
        for invalid: Any in [#"{"User-Agent":"x\r\nInjected: yes"}"#, "@js:java.get()"] {
            do { _ = try SourceHeaders.decode(invalid); fatalError("unsafe header accepted") }
            catch is SourceHeaders.HeaderError { }
        }
        print("PASS static headers, invalid input and cross-origin stripping")
        let authority = URL(string:base)!.host! + ":" + String(URL(string:base)!.port!)
        for path in ["/host-echo", "/host-same-origin", "/host-cross-origin"] {
            var hostRequest = URLRequest(url:URL(string:base + path)!)
            hostRequest.allHTTPHeaderFields = try SourceHeaders.decode(["Host":authority,"X-Fixture":"host-fixture"])
            let page = try await SourceDownload.page(hostRequest)
            let echo = try JSONSerialization.jsonObject(with:page.data) as! [String:String]
            let cross = path == "/host-cross-origin"
            try require(echo["Host"] == (cross ? "localhost:" + String(URL(string:base)!.port!) : authority), "HTTP Host follows actual request authority")
            try require(echo["X-Fixture"] == (cross ? "" : "host-fixture"), "custom Host preserves same-origin fields and strips cross-origin fields")
        }
        for legacy in ["{'Host': 'example.com'}", #"{"Host":"example.com"}"#] {
            var secure = URLComponents(string:base + "/host-echo")!; secure.scheme = "https"
            var badHost = URLRequest(url:secure.url!)
            badHost.allHTTPHeaderFields = try SourceHeaders.decode(legacy)
            do { _ = try await SourceDownload.page(badHost); fatalError("different Host sent") }
            catch SourceHeaders.HeaderError.unsupportedHost { }
            let synchronousHost = badHost
            try await Task.detached {
                do { _ = try SourceDownload.pageSynchronously(synchronousHost); fatalError("different synchronous Host sent") }
                catch SourceHeaders.HeaderError.unsupportedHost { }
            }.value
        }
        print("PASS same-authority Host through real HTTP, redirects and async/sync different-host rejection")
        for path in ["/host-echo", "/host-same-origin", "/host-cross-origin"] {
            var virtual = URLRequest(url:URL(string:base + path)!)
            virtual.allHTTPHeaderFields = try SourceHeaders.decode(["Host":"virtual.fixture.invalid","X-Fixture":"virtual-host"])
            let page = try await SourceDownload.page(virtual)
            let echo = try JSONSerialization.jsonObject(with:page.data) as! [String:String]
            let cross = path == "/host-cross-origin"
            try require(echo["Host"] == (cross ? "localhost:" + String(URL(string:base)!.port!) : "virtual.fixture.invalid"), "native HTTP virtual Host is actually sent, retained on same origin and stripped on cross origin")
            try require(echo["X-Fixture"] == (cross ? "" : "virtual-host"), "virtual Host does not weaken cross-origin field stripping")
        }
        try await Task.detached {
            var virtual = URLRequest(url:URL(string:base + "/host-echo")!)
            virtual.setValue("virtual.fixture.invalid",forHTTPHeaderField:"Host")
            let page = try SourceDownload.pageSynchronously(virtual)
            let echo = try JSONSerialization.jsonObject(with:page.data) as! [String:String]
            try require(echo["Host"] == "virtual.fixture.invalid", "synchronous native HTTP sends virtual Host to actual URL destination")
        }.value
        print("PASS native HTTP virtual Host actual transmission, same-origin preservation and cross-origin isolation")
        try await Task.detached {
            var syncRequest = URLRequest(url: URL(string: base + "/redirect")!)
            let page = try SourceDownload.pageSynchronously(syncRequest)
            try require(page.data == valid && page.status == 200 && page.url.path == "/ok", "synchronous response metadata")
            let stopped = try SourceDownload.pageSynchronously(syncRequest, acceptHTTPError: true, followRedirects: false)
            try require(stopped.status == 302 && stopped.url.path == "/redirect" && stopped.headers["location"] == "/ok", "direct host retains redirect response and location")
            syncRequest.httpMethod = "HEAD"
            let head = try SourceDownload.pageSynchronously(syncRequest, acceptHTTPError: true, followRedirects: false)
            try require(head.data.isEmpty, "HEAD response must have no body")
            syncRequest.httpMethod = "GET"
            for route in ["/ok", "/declared-large"] {
                var small = URLRequest(url: URL(string: base + route)!)
                small.timeoutInterval = 2
                do { _ = try SourceDownload.pageSynchronously(small, maximumBytes: 16); fatalError("custom response bound ignored") }
                catch SourceDownloadError.tooLarge(let limit) { try require(limit == 16, "wrong custom response bound") }
            }
            syncRequest.url = URL(string: base + "/error")!
            let failure = try SourceDownload.pageSynchronously(syncRequest, acceptHTTPError: true)
            try require(failure.status == 503 && !failure.data.isEmpty, "host response retains HTTP error status/body")
            syncRequest.url = URL(string: base + "/cross-origin")!
            syncRequest.allHTTPHeaderFields = headers
            let pageHeaders = try SourceDownload.pageSynchronously(syncRequest)
            let stripped = try JSONSerialization.jsonObject(with: pageHeaders.data) as! [String: String]
            try require(stripped.values.allSatisfy { $0.isEmpty }, "synchronous redirect leaked headers")
            syncRequest.url = URL(string: base + "/slow")!
            let started = Date()
            do { _ = try SourceDownload.pageSynchronously(syncRequest, timeout: 0.05); fatalError("synchronous timeout ignored") }
            catch let error as URLError { try require(error.code == .timedOut, "wrong timeout error") }
            try require(Date().timeIntervalSince(started) < 0.8, "synchronous deadline exceeded")
        }.value
        print("PASS synchronous host download, error responses, redirect privacy and cancellation timeout")
        let cookieJar = URLSessionConfiguration.ephemeral.httpCookieStorage!
        _ = try await SourceDownload.page(URLRequest(url: URL(string: base + "/cookie-set")!), cookieStorage: cookieJar)
        let jarResponse = try await Task.detached {
            try SourceDownload.pageSynchronously(URLRequest(url: URL(string: base + "/headers")!), cookieStorage: cookieJar)
        }.value
        let jarHeaders = try JSONSerialization.jsonObject(with: jarResponse.data) as! [String: String]
        try require(jarHeaders["Cookie"]?.contains("session=fixture") == true, "cookie not shared between async and script requests")
        let disabled = try await SourceDownload.page(URLRequest(url: URL(string: base + "/headers")!))
        let disabledHeaders = try JSONSerialization.jsonObject(with: disabled.data) as! [String: String]
        try require(disabledHeaders["Cookie"] == "", "automatic cookie disable leaked a previous session")
        var explicitCookie = URLRequest(url: URL(string: base + "/headers")!)
        explicitCookie.setValue("manual=kept", forHTTPHeaderField: "Cookie")
        let manualCookie = try await SourceDownload.page(explicitCookie)
        let manualHeaders = try JSONSerialization.jsonObject(with: manualCookie.data) as! [String: String]
        try require(manualHeaders["Cookie"] == "manual=kept", "disabled automatic cookies dropped explicitly supplied cookie header")
        let isolated = try await SourceDownload.page(URLRequest(url: URL(string: base + "/headers")!), cookieStorage: URLSessionConfiguration.ephemeral.httpCookieStorage)
        let isolatedHeaders = try JSONSerialization.jsonObject(with: isolated.data) as! [String: String]
        try require(isolatedHeaders["Cookie"] == "", "independent cookie container leaked state")
        print("PASS response cookies shared within session and isolated across containers")
    }
    static func tryData(_ file: URL) -> Data? { try? Data(contentsOf: file) }
    static func tryPackCount(_ data: Data) -> Int? { try? SourcePack.decode(data).sources.count }
}
