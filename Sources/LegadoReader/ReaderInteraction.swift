import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

public enum ReaderInteractionError: Error, LocalizedError {
    case unavailable, cancelled, timedOut, invalid, busy, emptyCode
    public var errorDescription: String? {
        switch self {
        case .unavailable: return "当前执行环境没有人工验证界面。"
        case .cancelled: return "已取消网页验证，可重新搜索后再试。"
        case .timedOut: return "网页验证等待超时，可重新搜索后再试。"
        case .invalid: return "网页验证参数或返回数据无效或超过限制。"
        case .busy: return "已有网页验证正在进行，请完成或取消后再试。"
        case .emptyCode: return "验证码输入为空，请重新输入。"
        }
    }
}

public struct ReaderBrowserRequest: Identifiable {
    public let id: UUID
    public let request: URLRequest
    public let title: String
    public let cookies: [HTTPCookie]
    public let timeout: TimeInterval
    public let web: ReaderWebOptions?
    public let html: String?
    private let pending: () -> Bool
    public var isActive: Bool { pending() }
    fileprivate init(request: URLRequest, title: String, cookies: [HTTPCookie],
                     timeout: TimeInterval, gate: InteractionWait<ReaderBrowserResult>, web: ReaderWebOptions? = nil, html: String? = nil) {
        id = UUID(); self.request = request; self.title = title; self.cookies = cookies
        self.timeout = timeout; pending = { gate.isPending }
        self.web = web; self.html = html
    }
}

public struct ReaderBrowserResult {
    public let page: ReaderPage
    public let cookies: [HTTPCookie]
    public init(page: ReaderPage, cookies: [HTTPCookie]) { self.page = page; self.cookies = cookies }
}

/// UI callbacks must return exactly once. Late callbacks cannot mutate the reader's jar.
public struct ReaderInteraction {
    public typealias Completion = (Result<ReaderBrowserResult, Error>) -> Void
    public typealias VerificationCompletion = (Result<ReaderVerificationResult, Error>) -> Void
    let present: (ReaderBrowserRequest, @escaping Completion) -> Void
    let dismiss: (UUID) -> Void
    let notify: (String) -> Void
    let automatic: ((ReaderBrowserRequest, @escaping Completion) -> Void)?
    let verification: ((ReaderVerificationRequest, @escaping VerificationCompletion) -> Void)?
    public init(present: @escaping (ReaderBrowserRequest, @escaping Completion) -> Void,
                dismiss: @escaping (UUID) -> Void, notify: @escaping (String) -> Void,
                automatic: ((ReaderBrowserRequest, @escaping Completion) -> Void)? = nil,
                verification: ((ReaderVerificationRequest, @escaping VerificationCompletion) -> Void)? = nil) {
        self.present = present; self.dismiss = dismiss; self.notify = notify
        self.automatic = automatic
        self.verification = verification
    }
}

final class InteractionWait<Value> {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private let deadline: DispatchTime
    private var result: Result<Value, Error>?
    init(timeout: TimeInterval) { deadline = .now() + timeout }
    var isPending: Bool {
        lock.lock(); defer { lock.unlock() }
        return result == nil && DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds
    }
    @discardableResult func finish(_ value: Result<Value, Error>) -> Bool {
        lock.lock()
        guard result == nil else { lock.unlock(); return false }
        result = DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds ? value : .failure(ReaderInteractionError.timedOut)
        lock.unlock(); semaphore.signal(); return true
    }
    func wait() throws -> Value {
        if semaphore.wait(timeout: deadline) == .timedOut {
            finish(.failure(ReaderInteractionError.timedOut))
        }
        lock.lock(); let value = result!; lock.unlock()
        return try value.get()
    }
}

final class ScriptInteraction {
    private let host: ReaderInteraction?
    private let lock = NSLock()
    private var active: (id: UUID, cancel: () -> Void)?
    private var cancelled = false
    private var count = 0
    private var waiting: TimeInterval = 0
    private var automaticCount = 0
    private var automaticWaiting: TimeInterval = 0
    private let timeout: TimeInterval
    private let sourceBase: URL?
    var headers: [String: String] = [:]
    init(host: ReaderInteraction?, base: URL? = nil, timeout: TimeInterval = 300) {
        self.host = host; sourceBase = base; self.timeout = timeout
    }
    func cancel() {
        lock.lock(); cancelled = true; let pending = active; lock.unlock()
        if let pending {
            pending.cancel(); host?.dismiss(pending.id)
        }
    }
    func checkCancellation() throws {
        lock.lock(); let stopped = cancelled; lock.unlock()
        if stopped { throw CancellationError() }
    }
    func toast(_ text: String) throws {
        guard text.utf8.count <= 4096 else { throw ReaderInteractionError.invalid }
        guard let host else { throw ReaderInteractionError.unavailable }
        host.notify(text)
    }
    func browse(_ text: String, title: String, base: String,
                storage: HTTPCookieStorage?) throws -> ReaderPage {
        guard !Thread.isMainThread else { throw ReaderError.unsupported("网页验证不能阻塞主线程") }
        guard let host else { throw ReaderInteractionError.unavailable }
        guard text.utf8.count <= 65536, title.utf8.count <= 4096,
              let storage, let baseURL = URL(string: base) else { throw ReaderInteractionError.invalid }
        guard !text.isEmpty, !text.contains("\n"), let address = URL(string:text, relativeTo:baseURL)?.absoluteURL,
              let url = try? SourceLink.resolve(address.absoluteString) else { throw ReaderError.invalidURL }
        var urlRequest = URLRequest(url: url)
        let origin = sourceBase ?? baseURL
        if url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port {
            for (key, value) in try SourceHeaders.decode(headers) { urlRequest.setValue(value, forHTTPHeaderField: key) }
        }
        try SourceHeaders.validateRequest(urlRequest)
        let snapshot = try Self.checkedCookies(storage.cookies ?? [])
        lock.lock()
        if cancelled { lock.unlock(); throw ReaderInteractionError.cancelled }
        if active != nil { lock.unlock(); throw ReaderInteractionError.busy }
        let remaining = timeout - waiting
        guard count < 3, remaining > 0 else { lock.unlock(); throw ReaderInteractionError.timedOut }
        let gate = InteractionWait<ReaderBrowserResult>(timeout: remaining)
        count += 1
        let request = ReaderBrowserRequest(request: urlRequest, title: title, cookies: snapshot, timeout: remaining, gate: gate)
        active = (request.id, { gate.finish(.failure(ReaderInteractionError.cancelled)) }); lock.unlock()
        let start = ProcessInfo.processInfo.systemUptime
        defer {
            lock.lock(); waiting += ProcessInfo.processInfo.systemUptime - start; active = nil; lock.unlock()
            host.dismiss(request.id)
        }
        host.present(request) { gate.finish($0) }
        let result = try gate.wait()
        guard result.page.html.utf8.count <= 8 * 1024 * 1024,
              ["http", "https"].contains(result.page.url.scheme?.lowercased() ?? ""),
              (try? SourceLink.resolve(result.page.url.absoluteString)) != nil else { throw ReaderInteractionError.invalid }
        let cookies = try Self.checkedCookies(result.cookies)
        lock.lock(); defer { lock.unlock() }
        guard !cancelled else { throw ReaderInteractionError.cancelled }
        // This browser started from a source-local snapshot, never the global jar.
        for old in snapshot where !cookies.contains(where: { Self.key($0) == Self.key(old) }) { storage.deleteCookie(old) }
        for cookie in cookies { storage.setCookie(cookie) }
        return result.page
    }
    func webView(_ request: URLRequest, html: String? = nil, options: ReaderWebOptions,
                 storage: HTTPCookieStorage?, maximumWait: TimeInterval = 60) throws -> ReaderPage {
        guard !Thread.isMainThread else { throw ReaderError.unsupported("自动网页请求不能阻塞主线程") }
        guard let host, let automatic = host.automatic else { throw ReaderInteractionError.unavailable }
        guard let storage, let url = request.url, (try? SourceLink.resolve(url.absoluteString)) != nil,
              (html?.utf8.count ?? 0) <= 8 * 1024 * 1024 else { throw ReaderInteractionError.invalid }
        try SourceHeaders.validateRequest(request)
        let snapshot = try Self.checkedCookies(storage.cookies ?? [])
        lock.lock()
        if cancelled { lock.unlock(); throw ReaderInteractionError.cancelled }
        if active != nil { lock.unlock(); throw ReaderInteractionError.busy }
        let remaining = min(60 - automaticWaiting, timeout, maximumWait)
        guard automaticCount < 8, remaining > 0 else { lock.unlock(); throw ReaderInteractionError.timedOut }
        let gate = InteractionWait<ReaderBrowserResult>(timeout: remaining)
        automaticCount += 1
        let pending = ReaderBrowserRequest(request: request, title: "自动网页读取", cookies: snapshot,
            timeout: remaining, gate: gate, web: options, html: html)
        active = (pending.id, { gate.finish(.failure(ReaderInteractionError.cancelled)) }); lock.unlock()
        let start = ProcessInfo.processInfo.systemUptime
        defer {
            lock.lock(); automaticWaiting += ProcessInfo.processInfo.systemUptime - start; active = nil; lock.unlock()
            host.dismiss(pending.id)
        }
        automatic(pending) { gate.finish($0) }
        let result: ReaderBrowserResult
        do { result = try gate.wait() }
        catch ReaderInteractionError.timedOut where options.sourceURLRegex != nil {
            throw NSError(domain: "网页资源捕获", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "未在限定时间捕获匹配资源；可能未加载资源，或资源位于 WebKit 未观察的上下文，原因待确认。"])
        }
        guard result.page.html.utf8.count <= 8 * 1024 * 1024,
              (try? SourceLink.resolve(result.page.url.absoluteString)) != nil else { throw ReaderInteractionError.invalid }
        let received = try Self.checkedCookies(result.cookies)
        lock.lock(); defer { lock.unlock() }
        guard !cancelled else { throw ReaderInteractionError.cancelled }
        for old in snapshot where !received.contains(where: { Self.key($0) == Self.key(old) }) { storage.deleteCookie(old) }
        for cookie in received { storage.setCookie(cookie) }
        return result.page
    }
    func verificationCode(_ image: ReaderVerificationImage, storage: HTTPCookieStorage?) throws -> String {
        guard !Thread.isMainThread else { throw ReaderError.unsupported("验证码输入不能阻塞主线程") }
        guard let host, let verification = host.verification else { throw ReaderInteractionError.unavailable }
        guard let storage else { throw ReaderInteractionError.invalid }
        switch image {
        case .remote(let request):
            guard let url = request.url, (try? SourceLink.resolve(url.absoluteString)) != nil else { throw ReaderError.invalidURL }
            try SourceHeaders.validateRequest(request)
        case .embedded(let data):
            guard data.count <= ReaderVerificationImage.maximumBytes else { throw ReaderError.unsupported("图片验证码超过 2 MiB") }
        }
        let snapshot = try Self.checkedCookies(storage.cookies ?? [])
        lock.lock()
        if cancelled { lock.unlock(); throw ReaderInteractionError.cancelled }
        if active != nil { lock.unlock(); throw ReaderInteractionError.busy }
        let remaining = timeout - waiting
        guard count < 3, remaining > 0 else { lock.unlock(); throw ReaderInteractionError.timedOut }
        let gate = InteractionWait<ReaderVerificationResult>(timeout: remaining)
        let request = ReaderVerificationRequest(image: image, cookies: snapshot, timeout: remaining, gate: gate)
        count += 1; active = (request.id, { gate.finish(.failure(ReaderInteractionError.cancelled)) }); lock.unlock()
        let start = ProcessInfo.processInfo.systemUptime
        defer {
            lock.lock(); waiting += ProcessInfo.processInfo.systemUptime - start; active = nil; lock.unlock()
            host.dismiss(request.id)
        }
        verification(request) { gate.finish($0) }
        let result = try gate.wait()
        let text = try ReaderVerificationResult.checkedText(result.text)
        let received = try Self.checkedCookies(result.cookies)
        lock.lock(); defer { lock.unlock() }
        guard !cancelled else { throw ReaderInteractionError.cancelled }
        for old in snapshot where !received.contains(where: { Self.key($0) == Self.key(old) }) { storage.deleteCookie(old) }
        for cookie in received { storage.setCookie(cookie) }
        return text
    }
    private static func key(_ cookie: HTTPCookie) -> String { cookie.domain + "\n" + cookie.path + "\n" + cookie.name }
    private static func checkedCookies(_ cookies: [HTTPCookie]) throws -> [HTTPCookie] {
        guard cookies.count <= 256 else { throw ReaderInteractionError.invalid }
        var bytes = 0
        for cookie in cookies {
            bytes += cookie.name.utf8.count + cookie.value.utf8.count + cookie.domain.utf8.count + cookie.path.utf8.count
            guard bytes <= 65536 else { throw ReaderInteractionError.invalid }
        }
        return cookies.filter { $0.expiresDate.map { $0 > Date() } ?? true }
    }
}
