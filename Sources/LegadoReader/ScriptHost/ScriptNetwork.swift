import Foundation
import LegadoImport

final class ScriptNetwork {
    typealias Fetch = (URLRequest, TimeInterval) throws -> ReaderPage
    private let fetch: Fetch
    private let directFetch: Fetch
    typealias BytesFetch = (URLRequest, TimeInterval) throws -> Data
    private let bytesFetch: BytesFetch?
    private let base: URL
    private let headers: [String: String]
    private let headersProvider: (() throws -> [String: String])?
    private let rateLimit: (key: String, value: String?)?
    private let clock: () -> TimeInterval
    final class StageBudget {
        var count = 0
        let limit: Int
        init(limit: Int) { self.limit = limit }
    }
    private let stageBudget: StageBudget?
    private var started: TimeInterval?
    private var count = 0
    private var bytes = 0
    init(base: URL, headers: [String: String], clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         rateLimit: (key: String, value: String?)? = nil,
         headersProvider: (() throws -> [String: String])? = nil,
         directFetch: Fetch? = nil, bytesFetch: BytesFetch? = nil,
         stageBudget: StageBudget? = nil, started: TimeInterval? = nil,
         fetch: @escaping Fetch) {
        self.base = base; self.headers = headers; self.clock = clock; self.fetch = fetch
        self.headersProvider = headersProvider
        self.rateLimit = rateLimit
        self.directFetch = directFetch ?? fetch
        self.bytesFetch = bytesFetch
        self.stageBudget = stageBudget
        self.started = started
    }
    func childForListItem(stageLimit: Int = 40) -> ScriptNetwork {
        let budget = stageBudget ?? StageBudget(limit: stageLimit)
        return ScriptNetwork(base: base, headers: headers, clock: clock, rateLimit: rateLimit,
            headersProvider: headersProvider, directFetch: directFetch, bytesFetch: bytesFetch,
            stageBudget: budget, started: started, fetch: fetch)
    }
    func excludeBrowserWait(_ duration: TimeInterval) { if let started { self.started = started + duration } }
    func binary(_ url: String, context: RuleContext) throws -> Data {
        guard !Thread.isMainThread else { throw ReaderError.unsupported("脚本二进制请求不能阻塞主线程") }
        guard let bytesFetch else { throw ReaderError.unsupported("当前阶段没有二进制下载上下文") }
        guard url.utf8.count <= 65536 else { throw ReaderError.unsupported("脚本二进制地址超过 64 KiB") }
        try context.interaction?.checkCancellation()
        if started == nil { started = clock() }
        var remaining = 30 - (clock() - started!)
        guard count < 8, remaining > 0 else { throw ReaderError.unsupported("脚本网络请求超过 8 次或 30 秒") }
        count += 1
        let plan = try ReaderRequest.plan(template: url, base: base, headers: [:], context: context, field: "字体下载")
        guard plan.web == nil else { throw ReaderError.unsupported("二进制 WebView 响应尚未兼容") }
        var request = plan.request
        if let target = request.url, target.scheme == base.scheme, target.host == base.host, target.port == base.port {
            for (key, value) in try headersProvider?() ?? headers where !plan.headerOverrides.contains(key.lowercased()) { request.setValue(value, forHTTPHeaderField: key) }
        }
        let ticket: SourceRateLimiter.Ticket?
        if let rateLimit {
            ticket = try SourceRateLimiter.shared.acquireBlocking(key: rateLimit.key, rate: rateLimit.value,
                maximumWait: remaining, checkCancellation: { try context.interaction?.checkCancellation() })
        } else { ticket = nil }
        defer { ticket?.finish() }
        remaining = 30 - (clock() - started!)
        guard remaining > 0 else { throw ReaderError.unsupported("脚本网络请求超过 8 次或 30 秒") }
        request.timeoutInterval = min(15, remaining)
        try SourceHeaders.validateRequest(request, allowHTTPVirtualHost: true)
        let data: Data
        do { data = try bytesFetch(request, request.timeoutInterval) }
        catch SourceDownloadError.tooLarge { throw ReaderError.unsupported("脚本二进制响应超过 8 MiB") }
        try context.interaction?.checkCancellation()
        guard data.count <= 8 * 1024 * 1024 - bytes else { throw ReaderError.unsupported("脚本网络响应总量超过 8 MiB") }
        bytes += data.count; return data
    }
    func request(_ url: String, method: String, body: String, headersJSON: String,
                 baseURL: String? = nil, context: RuleContext = RuleContext()) throws -> String {
        guard !Thread.isMainThread else { throw ReaderError.unsupported("脚本网络请求不能阻塞主线程") }
        guard ["AUTO", "CONNECT", "GET", "POST", "HEAD"].contains(method) else { throw ReaderError.unsupported("脚本 HTTP 方法") }
        guard url.utf8.count <= 65536, body.utf8.count <= 1024 * 1024, headersJSON.utf8.count <= 65536 else {
            throw ReaderError.unsupported("脚本网络请求参数超过大小限制")
        }
        let now = clock()
        if started == nil { started = now }
        var remaining = 30 - (now - started!)
        guard count < 8, (stageBudget.map { $0.count < $0.limit } ?? true), remaining > 0 else {
            throw ReaderError.unsupported("脚本网络请求超过 8 次或 30 秒")
        }
        count += 1
        stageBudget?.count += 1
        let requestBase = try baseURL.map(SourceLink.resolve) ?? base
        let explicit = try SourceHeaders.decode(JSONSerialization.jsonObject(with: Data(headersJSON.utf8)))
        let plan = try ReaderRequest.plan(template: url, keyword: context.bindings["key"] as? String,
            page: context.bindings["page"] as? Int, base: requestBase,
            headers: method == "CONNECT" ? explicit : [:], context: context, field: "脚本请求")
        var request = plan.request
        if method != "AUTO" && method != "CONNECT" { request.httpMethod = method }
        if method == "GET" || method == "HEAD" { request.httpBody = nil }
        if method == "POST" {
            request.httpBody = Data(body.utf8)
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            }
        }
        if method == "AUTO", let url = request.url, url.scheme == base.scheme, url.host == base.host, url.port == base.port {
            for (key, value) in try headersProvider?() ?? headers where request.value(forHTTPHeaderField: key) == nil { request.setValue(value, forHTTPHeaderField: key) }
        }
        if method != "CONNECT" { for (key, value) in explicit { request.setValue(value, forHTTPHeaderField: key) } }
        let ticket: SourceRateLimiter.Ticket?
        if let rateLimit {
            remaining = 30 - (clock() - started!)
            ticket = try SourceRateLimiter.shared.acquireBlocking(key: rateLimit.key, rate: rateLimit.value,
                maximumWait: remaining, checkCancellation: { try context.interaction?.checkCancellation() })
        } else { ticket = nil }
        defer { ticket?.finish() }
        remaining = 30 - (clock() - started!)
        guard remaining > 0 else { throw ReaderError.unsupported("脚本网络请求超过 8 次或 30 秒") }
        request.timeoutInterval = min(15, remaining)
        try SourceHeaders.validateRequest(request, allowHTTPVirtualHost: plan.web == nil)
        let response: ReaderPage
        if let web = plan.web {
            guard method == "AUTO" || method == "CONNECT" else { throw ReaderError.unsupported("直连 HTTP 宿主不支持 webView 选项") }
            guard let interaction = context.interaction else { throw ReaderInteractionError.unavailable }
            var html: String?
            if request.httpMethod == "POST" {
                let page = try fetch(request, request.timeoutInterval); html = page.html
                guard page.html.utf8.count <= 8 * 1024 * 1024 - bytes else { throw ReaderError.unsupported("脚本网络响应总量超过 8 MiB") }
                bytes += page.html.utf8.count
                if let original = request.url, original.scheme != page.url.scheme || original.host != page.url.host || original.port != page.url.port {
                    for key in (request.allHTTPHeaderFields ?? [:]).keys where key.lowercased() != "user-agent" { request.setValue(nil, forHTTPHeaderField: key) }
                }
                request.url = page.url; request.httpMethod = "GET"; request.httpBody = nil
            }
            response = try interaction.webView(request, html: html, options: web, storage: context.cookies, maximumWait: remaining)
        } else { response = try (method == "AUTO" || method == "CONNECT" ? fetch : directFetch)(request, request.timeoutInterval) }
        let size = response.html.utf8.count
        guard size <= 8 * 1024 * 1024 - bytes else { throw ReaderError.unsupported("脚本网络响应总量超过 8 MiB") }
        bytes += size
        let value: [String: Any] = ["body": method == "HEAD" ? "" : response.html, "code": response.status,
            "headers": response.headers, "url": response.url.absoluteString]
        return String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
    }
}
