import Foundation
import LegadoImport
@testable import LegadoReader

private final class RateRequests {
    private let lock = NSLock()
    private var active = 0
    private var peak = 0
    private var times: [TimeInterval] = []
    func begin() {
        lock.lock(); defer { lock.unlock() }
        active += 1; peak = max(peak, active); times.append(ProcessInfo.processInfo.systemUptime)
    }
    func end() { lock.lock(); active -= 1; lock.unlock() }
    var snapshot: (peak: Int, times: [TimeInterval]) {
        lock.lock(); defer { lock.unlock() }; return (peak, times)
    }
}

extension ReaderTests {
    static func sourceRates() async throws {
        let count = try SourceRateChecks.reference()
        try await SourceRateChecks.waits()
        print("PASS \(count) original Kotlin source rate actions, cancellation, full waits and bounded state")

        var fields: [String: Any] = ["bookSourceUrl": "https://rate-flow.invalid", "bookSourceName": "自产限流书源",
            "concurrentRate": "8", "searchUrl": "/search?q={{key}}",
            "ruleSearch": ["bookList": "@js:JSON.parse(java.ajax('/search-data')).books", "name": "$.name", "author": "$.author", "bookUrl": "$.url"],
            "ruleBookInfo": ["init": "<js>JSON.parse(java.ajax('/detail-data'))</js>$.book", "name": "$.name", "author": "$.author", "tocUrl": "$.toc"],
            "ruleToc": ["chapterList": "@js:JSON.parse(java.get('/toc-data',{}).body()).chapters", "chapterName": "$.name", "chapterUrl": "$.url"],
            "ruleContent": ["content": "<js>JSON.parse(java.post('/content-data',chapter.title,{}).body())</js>$.body"]]
        func source(_ fields: [String: Any]) throws -> SourceRecord {
            try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        }
        let requests = RateRequests()
        let host: (URLRequest, TimeInterval) throws -> ReaderPage = { request, _ in
            requests.begin(); defer { requests.end() }
            let value: [String: Any]
            switch request.url!.path {
            case "/search-data": value = ["books": [["name": "限流测试书", "author": "作者", "url": "/book"]]]
            case "/detail-data": value = ["book": ["name": "限流测试书", "author": "作者", "toc": "/toc"]]
            case "/toc-data": value = ["chapters": [["name": "第一章", "url": "/read/1"], ["name": "第二章", "url": "/read/2"]]]
            case "/content-data": value = ["body": String(repeating: "自产限流完整正文" + String(decoding: request.httpBody!, as: UTF8.self), count: 40)]
            default: throw ReaderError.invalidURL
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let native: BookReader.Fetch = { request in
            requests.begin(); defer { requests.end() }
            return ReaderPage(html: "{}", url: request.url!)
        }
        let record = try source(fields)
        let report = await SourceValidator.check(record, keyword: "限流测试书", expectedTitle: "限流测试书", fetch: native, hostFetch: host)
        try check(report.outcome == .samplePassed && report.observations.count == 5, "Source rate applies to native and scripted search/detail/toc/two distinct chapters: " + report.detail)
        let times = requests.snapshot.times
        try check(times.count == 10 && zip(times, times.dropFirst()).allSatisfy { pair in pair.1 - pair.0 >= 0.006 }, "Every production stage and script request shares the same source interval")
        try check(!SourceCompatibility.inspect(record).contains { $0.field == "concurrentRate" }, "Executed rate support does not retain a false unimplemented finding")

        let scalars = try JSONSerialization.jsonObject(with: Data(contentsOf: readerFixtureURL("SourceRateScalarCases.json"))) as! [[String: Any]]
        var scalarFields = fields
        scalarFields.removeValue(forKey: "concurrentRate")
        scalarFields["header"] = "@js:JSON.stringify({'X-Rate':java.base64Encode(String(source.concurrentRate))})"
        scalarFields["ruleSearch"] = ["bookList": "$.books", "name": "$.name", "bookUrl": "$.url"]
        for item in scalars {
            scalarFields["bookSourceUrl"] = "https://rate-" + (item["id"] as! String) + ".invalid"
            let prefix = String(decoding: try JSONSerialization.data(withJSONObject: scalarFields), as: UTF8.self)
            let json = String(prefix.dropLast()) + ",\"concurrentRate\":" + (item["raw"] as! String) + "}"
            let record = try SourcePack.decode(Data(json.utf8)).sources[0]
            let expected = Data((item["expected"] as? String ?? "null").utf8).base64EncodedString()
            let scalarReader = BookReader(source: record, fetch: { request in
                try check(request.value(forHTTPHeaderField: "X-Rate") == expected, "Original Gson field is visible to the real header script: " + (item["id"] as! String))
                return ReaderPage(html: #"{"books":[{"name":"参数书","url":"/book"}]}"#, url: request.url!)
            })
            let found = try await scalarReader.search("参数书")
            try check(found.count == 1 && !SourceCompatibility.inspect(record).contains { $0.field == "concurrentRate" }, "Valid original scalar is executed instead of being marked unsupported")
        }
        var scalarFlow = fields
        scalarFlow.removeValue(forKey: "concurrentRate")
        scalarFlow["bookSourceUrl"] = "https://rate-float-flow.invalid"
        scalarFlow["header"] = "@js:JSON.stringify({'X-Rate':String(source.concurrentRate)})"
        let prefix = String(decoding: try JSONSerialization.data(withJSONObject: scalarFlow), as: UTF8.self)
        let scalarSource = try SourcePack.decode(Data((String(prefix.dropLast()) + ",\"concurrentRate\":1000.0}").utf8)).sources[0]
        let started = ProcessInfo.processInfo.systemUptime
        let scalarReport = await SourceValidator.check(scalarSource, keyword: "限流测试书", expectedTitle: "限流测试书", fetch: { request in
            try check(request.value(forHTTPHeaderField: "X-Rate") == "1000.0", "Header sees original float spelling, not Foundation's integer coercion")
            return try await native(request)
        }, hostFetch: host)
        try check(scalarReport.outcome == .samplePassed && ProcessInfo.processInfo.systemUptime - started < 5,
                  "Original invalid 1000.0 interval preserves two-chapter behavior without an invented one-second delay")
        print("PASS 34 original Gson String field values through source scripts, raw spellings and two-chapter float interval behavior")

        var parallelFields = fields
        parallelFields["ruleSearch"] = ["bookList": "$.books", "name": "$.name", "bookUrl": "$.url"]
        parallelFields["concurrentRate"] = "50"; parallelFields["bookSourceUrl"] = "https://rate-parallel.invalid"
        let parallelSource = try source(parallelFields), parallel = RateRequests()
        let parallelFetch: BookReader.Fetch = { request in
            parallel.begin(); defer { parallel.end() }
            try await Task.sleep(nanoseconds: 30_000_000)
            return ReaderPage(html: #"{"books":[{"name":"限流书","url":"/book"}]}"#, url: request.url!)
        }
        let one = BookReader(source: parallelSource, fetch: parallelFetch), two = BookReader(source: parallelSource, fetch: parallelFetch)
        async let first = one.search("限流书")
        async let second = two.search("限流书")
        _ = try await (first, second)
        try check(parallel.snapshot.peak == 1 && parallel.snapshot.times[1] - parallel.snapshot.times[0] >= 0.048, "Independent readers of one source must share serial admission")
        let isolated = RateRequests()
        let isolatedFetch: BookReader.Fetch = { request in
            isolated.begin(); defer { isolated.end() }
            try await Task.sleep(nanoseconds: 50_000_000)
            return ReaderPage(html: #"{"books":[{"name":"限流书","url":"/book"}]}"#, url: request.url!)
        }
        parallelFields["bookSourceUrl"] = "https://rate-isolated-a.invalid"
        let a = BookReader(source: try source(parallelFields), fetch: isolatedFetch)
        parallelFields["bookSourceUrl"] = "https://rate-isolated-b.invalid"
        let b = BookReader(source: try source(parallelFields), fetch: isolatedFetch)
        async let aBooks = a.search("书")
        async let bBooks = b.search("书")
        _ = try await (aBooks, bBooks)
        try check(isolated.snapshot.peak == 2, "Source limits must not serialize different sources")
        print("PASS production native/script search-to-two-chapter rate limits, same-source serialization and cross-source isolation")

        parallelFields["bookSourceUrl"] = "https://rate-cancel.invalid"; parallelFields["concurrentRate"] = "2000"
        let cancellationSource = try source(parallelFields)
        let held = try await SourceRateLimiter.shared.acquire(key: cancellationSource.sourceURL, rate: "2000")!
        let cancelled = Task {
            await SourceValidator.check(cancellationSource, keyword: "书", fetch: { _ in throw NSError(domain: "cancelled waiter sent network request", code: 1) })
        }
        try await Task.sleep(nanoseconds: 10_000_000); cancelled.cancel()
        let cancelledReport = await cancelled.value
        try check(cancelledReport.outcome == .cancelled && SourceRateLimiter.shared.snapshot(key: cancellationSource.sourceURL)?.frequency == 1,
                  "Cancelled production wait is a cancellation and does not release another request")
        held.finish()
        parallelFields["bookSourceUrl"] = "https://rate-failure.invalid"; parallelFields["concurrentRate"] = "5"
        let failureSource = try source(parallelFields)
        let failed = await SourceValidator.check(failureSource, keyword: "书", fetch: { _ in throw URLError(.cannotConnectToHost) })
        try check(failed.outcome == .network && SourceRateLimiter.shared.snapshot(key: failureSource.sourceURL)?.frequency == 0, "Network failure releases its source ticket without changing the diagnosis")
        let retry = BookReader(source: failureSource, fetch: { request in
            ReaderPage(html: #"{"books":[{"name":"限流书","url":"/book"}]}"#, url: request.url!)
        })
        let retryBooks = try await retry.search("书")
        try check(retryBooks.count == 1, "Source can be retried after a failed request")
        fields["bookSourceUrl"] = "https://rate-budget.invalid"; fields["concurrentRate"] = "60000"
        let budget = await SourceValidator.check(try source(fields), keyword: "书", fetch: native, hostFetch: host)
        try check(budget.outcome == .compatibility && budget.stage == "搜索", "Rate wait budget is an engine boundary, never a dead website")

        try await Task.detached {
            let base = URL(string: "https://rate-cpu.invalid")!
            let network = ScriptNetwork(base: base, headers: [:], rateLimit: (base.absoluteString, "700")) { request, _ in ReaderPage(html: "ok", url: request.url!) }
            try check(ScriptRuntime.evaluate("java.ajax('/one')+java.ajax('/two')", network: network) as? String == "okok", "Rate waiting does not consume the JS CPU allowance")
            let bounded = ScriptNetwork(base: base, headers: [:], rateLimit: ("https://rate-caught.invalid", "60000")) { request, _ in ReaderPage(html: "ok", url: request.url!) }
            do {
                _ = try ScriptRuntime.evaluate("try{java.ajax('/one');java.ajax('/two');}catch(e){}'fallback';", network: bounded)
                throw NSError(domain: "caught rate budget was hidden", code: 1)
            } catch ReaderError.unsupported { }
            do {
                _ = try ScriptRuntime.evaluate("java.ajax('/three');while(true){}", network: network)
                throw NSError(domain: "rate wait weakened CPU termination", code: 1)
            } catch ScriptRuntime.ScriptError.executionLimit { }
        }.value
        print("PASS production rate cancellation, failure/retry release, preserved caught budgets and independent JS CPU termination")
    }
}
