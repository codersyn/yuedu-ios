import Foundation
import LegadoImport
@testable import LegadoReader

enum SourceRateChecks {
    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw NSError(domain: "SourceRateChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    static func reference() throws -> Int {
        let data = try Data(contentsOf: readerFixtureURL("SourceRateReferenceCases.json"))
        let cases = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        let limiter = SourceRateLimiter()
        var tickets: [String: [SourceRateLimiter.Ticket?]] = [:]
        var count = 0
        for fixture in cases {
            let id = fixture["id"] as! String
            var outputs: [String] = []
            for action in fixture["actions"] as! [[String: Any]] {
                let key = id + ":" + (action["key"] as? String ?? "default")
                if action["action"] as? String == "end" {
                    if tickets[key]?.isEmpty == false { tickets[key]!.removeFirst()?.finish() }
                    outputs.append("end:" + (limiter.snapshot(key: key).map { String($0.frequency) } ?? "none"))
                } else {
                    switch try limiter.begin(key: key, rate: action["rate"] as? String, now: Int64(action["time"] as! String)!) {
                    case .wait(let time): outputs.append("wait:\(time)")
                    case .ready(let ticket):
                        tickets[key, default: []].append(ticket)
                        if ticket == nil { outputs.append("admit:none") }
                        else {
                            let state = limiter.snapshot(key: key)!
                            outputs.append("admit:\(state.window):\(state.time):\(state.frequency)")
                        }
                    }
                }
                count += 1
            }
            try require(outputs == fixture["expected"] as! [String], "Original Kotlin rate outputs differ: " + id + " " + outputs.joined(separator: ","))
        }
        return count
    }

    static func waits() async throws {
        let limiter = SourceRateLimiter()
        let first = try await limiter.acquire(key: "serial", rate: "40")!
        let started = ProcessInfo.processInfo.systemUptime
        let waiting = Task { try await limiter.acquire(key: "serial", rate: "40", maximumWait: 0.5) }
        try await Task.sleep(nanoseconds: 10_000_000)
        first.finish(); first.finish()
        let second = try await waiting.value
        try require(ProcessInfo.processInfo.systemUptime - started >= 0.025, "Serial waiter retried before the original full interval")
        try require(limiter.snapshot(key: "serial")?.frequency == 1, "Ticket release is idempotent")
        second?.finish()

        let held = try await limiter.acquire(key: "cancel", rate: "1000")!
        let cancelled = Task { try await limiter.acquire(key: "cancel", rate: "1000") }
        try await Task.sleep(nanoseconds: 1_000_000)
        cancelled.cancel()
        do { _ = try await cancelled.value; try require(false, "Cancelled async waiter was admitted") }
        catch is CancellationError { }
        try require(limiter.snapshot(key: "cancel")?.frequency == 1, "Cancelled wait must not release another request's ticket")
        held.finish()

        try await Task.detached {
            let held = try limiter.acquireBlocking(key: "blocking", rate: "1000")!
            var checks = 0
            let started = ProcessInfo.processInfo.systemUptime
            do {
                _ = try limiter.acquireBlocking(key: "blocking", rate: "1000", checkCancellation: {
                    checks += 1; if checks == 3 { throw CancellationError() }
                })
                try require(false, "Cancelled blocking waiter was admitted")
            } catch is CancellationError { }
            try require(ProcessInfo.processInfo.systemUptime - started < 0.5, "Blocking cancellation did not interrupt the full interval")
            do {
                _ = try limiter.acquireBlocking(key: "blocking", rate: "1000", maximumWait: 0.01)
                try require(false, "Rate wait budget was ignored")
            } catch ReaderError.unsupported { }
            try require(limiter.snapshot(key: "blocking")?.frequency == 1, "Wait limits must not mutate the held request")
            held.finish()
        }.value
        do {
            _ = try limiter.begin(key: "oversize", rate: String(repeating: "0", count: 16385), now: 0)
            try require(false, "Rate configuration size budget was ignored")
        } catch ReaderError.unsupported { }
        let bounded = SourceRateLimiter()
        for index in 0..<4096 { _ = try bounded.begin(key: String(index), rate: "1/1", now: 0) }
        do { _ = try bounded.begin(key: "overflow", rate: "1", now: 0); try require(false, "Rate state capacity was ignored") }
        catch ReaderError.unsupported { }
    }
}
