import Foundation

/// Source-keyed admission state matching the pinned ConcurrentRateLimiter.
/// Acquisition and release share one lock; waiting never holds it.
final class SourceRateLimiter {
    static let shared = SourceRateLimiter()
    private final class Record {
        let window: Bool
        var time: Int64
        var frequency: Int32 = 1
        init(window: Bool, time: Int64) { self.window = window; self.time = time }
    }
    final class Ticket {
        fileprivate let release: () -> Void
        private let lock = NSLock()
        private var released = false
        fileprivate init(release: @escaping () -> Void) { self.release = release }
        func finish() {
            lock.lock(); let ready = !released; released = true; lock.unlock()
            if ready { release() }
        }
        deinit { finish() }
    }
    enum Admission { case ready(Ticket?), wait(Int) }
    private let lock = NSLock()
    private var records: [String: Record] = [:]

    static func configuration(_ value: Any?) throws -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let text = value as? String { return text }
        throw ReaderError.unsupported("concurrentRate 非字符串值尚未按原导入器对照；不能据此认定书源失效")
    }

    private static func integer(_ units: ArraySlice<UInt16>) -> Int32? {
        var units = units, negative = false
        if units.first == 43 || units.first == 45 { negative = units.first == 45; units = units.dropFirst() }
        guard !units.isEmpty else { return nil }
        let limit: UInt64 = negative ? 2147483648 : 2147483647
        var result: UInt64 = 0
        for unit in units {
            guard let scalar = UnicodeScalar(unit), scalar.properties.numericType == .decimal,
                  let number = scalar.properties.numericValue, number >= 0, number <= 9 else { return nil }
            result = result * 10 + UInt64(number)
            guard result <= limit else { return nil }
        }
        return Int32(negative ? -Int64(result) : Int64(result))
    }
    func begin(key: String, rate: String?, now: Int64) throws -> Admission {
        guard let rate, !rate.isEmpty, rate != "0" else { return .ready(nil) }
        guard rate.utf8.count <= 16384 else { throw ReaderError.unsupported("concurrentRate 配置超过 16 KiB") }
        let units = Array(rate.utf16), slash = units.firstIndex(of: 47) ?? -1
        lock.lock(); defer { lock.unlock() }
        let record: Record
        if let saved = records[key] { record = saved }
        else {
            guard records.count < 4096 else { throw ReaderError.unsupported("书源频率状态超过 4096 项") }
            record = Record(window: slash > 0, time: now); records[key] = record
            return .ready(ticket(record))
        }
        var wait: Int32 = 0
        if !record.window {
            if let interval = Self.integer(units[...]) {
                if record.frequency > 0 { wait = interval }
                else {
                    let next = record.time &+ Int64(interval)
                    if now >= next { record.time = now; record.frequency = 1 }
                    else { wait = Int32(truncatingIfNeeded: next &- now) }
                }
            }
        } else if let interval = Self.integer(units[(slash + 1)...]) {
            let next = record.time &+ Int64(interval)
            if now >= next { record.time = now; record.frequency = 1 }
            else if slash >= 0, let count = Self.integer(units[..<slash]) {
                // The fixed original checks '>' before incrementing, admitting
                // count + 1 requests in a window. Preserve its actual outputs.
                if record.frequency > count { wait = Int32(truncatingIfNeeded: next &- now) }
                else { record.frequency = record.frequency &+ 1 }
            }
        }
        return wait > 0 ? .wait(Int(wait)) : .ready(ticket(record))
    }
    private func ticket(_ record: Record) -> Ticket {
        Ticket { [self, record] in
            lock.lock(); defer { lock.unlock() }
            if !record.window { record.frequency = record.frequency &- 1 }
        }
    }
    func snapshot(key: String) -> (window: Bool, time: Int64, frequency: Int32)? {
        lock.lock(); defer { lock.unlock() }
        return records[key].map { ($0.window, $0.time, $0.frequency) }
    }

    func acquire(key: String, rate: String?, maximumWait: TimeInterval = 60,
                 checkCancellation: () throws -> Void = {}) async throws -> Ticket? {
        let started = ProcessInfo.processInfo.systemUptime
        while true {
            try Task.checkCancellation(); try checkCancellation()
            switch try begin(key: key, rate: rate, now: Self.now()) {
            case .ready(let ticket):
                try Task.checkCancellation(); try checkCancellation()
                return ticket
            case .wait(let milliseconds):
                let duration = TimeInterval(milliseconds) / 1000
                try Self.checkWait(duration, remaining: maximumWait - (ProcessInfo.processInfo.systemUptime - started))
                try await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
            }
        }
    }

    func acquireBlocking(key: String, rate: String?, maximumWait: TimeInterval = 30,
                         checkCancellation: () throws -> Void = {}) throws -> Ticket? {
        let started = ProcessInfo.processInfo.systemUptime
        while true {
            try Task.checkCancellation(); try checkCancellation()
            switch try begin(key: key, rate: rate, now: Self.now()) {
            case .ready(let ticket):
                try Task.checkCancellation(); try checkCancellation()
                return ticket
            case .wait(let milliseconds):
                guard !Thread.isMainThread else { throw ReaderError.unsupported("书源频率等待不能阻塞主线程") }
                let duration = TimeInterval(milliseconds) / 1000
                try Self.checkWait(duration, remaining: maximumWait - (ProcessInfo.processInfo.systemUptime - started))
                let deadline = ProcessInfo.processInfo.systemUptime + duration
                // Check cancellation in short slices, but retry admission only
                // after the original full wait has elapsed.
                while true {
                    try Task.checkCancellation(); try checkCancellation()
                    let remaining = deadline - ProcessInfo.processInfo.systemUptime
                    if remaining <= 0 { break }
                    Thread.sleep(forTimeInterval: min(0.05, remaining))
                }
            }
        }
    }

    private static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    private static func checkWait(_ duration: TimeInterval, remaining: TimeInterval) throws {
        guard remaining.isFinite, duration <= remaining else {
            throw ReaderError.unsupported("concurrentRate 等待超过本次执行预算；不能据此认定书源网站失效")
        }
    }
}
