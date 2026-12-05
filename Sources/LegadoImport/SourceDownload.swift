import Foundation

public enum SourceDownloadError: Error, LocalizedError {
    case status(Int)
    case invalidResponse
    case tooLarge(Int)
    public var errorDescription: String? {
        switch self {
        case .status(let code): return "下载失败，服务器返回 HTTP \(code)。"
        case .invalidResponse: return "服务器没有返回有效的 HTTP 响应。"
        case .tooLarge(let limit): return "下载响应超过本次请求的 \(limit) 字节上限。"
        }
    }
}

/// Dedicated ephemeral session, bounded data; shared cookie storage is opt-in.
public final class SourceDownload: NSObject, URLSessionDataDelegate {
    public struct Page {
        public let data: Data
        public let url: URL
        public let encoding: String?
        public let status: Int
        public let headers: [String: String]
    }
    private var buffer = Data()
    private var completion: ((Result<Page, Error>) -> Void)?
    private var response: HTTPURLResponse?
    private var session: URLSession?
    private var initialHeaders: [String] = []
    private var acceptHTTPError = false
    private var followRedirects = true
    private var allowHTTPSDowngrade = false
    private var cookieStorage: HTTPCookieStorage?
    private var maximumBytes = SourcePack.maximumBytes
    private var sizeError: Error {
        maximumBytes == SourcePack.maximumBytes ? SourceImportError.tooLarge : SourceDownloadError.tooLarge(maximumBytes)
    }

    public static func fetch(_ input: String) async throws -> Data {
        try await page(input).data
    }

    public static func page(_ input: String) async throws -> Page {
        let url = try SourceLink.resolve(input)
        return try await page(URLRequest(url: url))
    }

    public static func page(_ input: String, kind: LegadoImportKind) async throws -> Page {
        let url = try SourceLink.resolve(input, kind: kind)
        return try await page(URLRequest(url: url))
    }

    public static func page(_ request: URLRequest, cookieStorage: HTTPCookieStorage? = nil, acceptHTTPError: Bool = false,
                            allowHTTPSDowngrade: Bool = false, timeout: TimeInterval? = nil,
                            maximumBytes: Int = SourcePack.maximumBytes) async throws -> Page {
        guard let url = request.url else { throw SourceImportError.invalidLink }
        _ = try SourceLink.resolve(url.absoluteString)
        try SourceHeaders.validateRequest(request, allowHTTPVirtualHost: true)
        guard maximumBytes > 0, maximumBytes <= SourcePack.maximumBytes else { throw SourceImportError.tooLarge }
        let delegate = SourceDownload()
        delegate.maximumBytes = maximumBytes
        delegate.cookieStorage = cookieStorage
        delegate.acceptHTTPError = acceptHTTPError
        delegate.allowHTTPSDowngrade = allowHTTPSDowngrade
        return try await delegate.start(request, timeout: timeout)
    }

    private func start(_ request: URLRequest, timeout: TimeInterval? = nil) async throws -> Page {
        try await withCheckedThrowingContinuation { continuation in
            self.completion = { continuation.resume(with: $0) }
            _ = startSession(request, timeout: timeout)
        }
    }

    /// For a synchronous JS host on a worker thread. Timeout cancels the session.
    public static func pageSynchronously(_ request: URLRequest, timeout: TimeInterval = 15, acceptHTTPError: Bool = false,
                                        cookieStorage: HTTPCookieStorage? = nil, maximumBytes: Int = SourcePack.maximumBytes,
                                        followRedirects: Bool = true, allowHTTPSDowngrade: Bool = false) throws -> Page {
        guard !Thread.isMainThread, timeout > 0, timeout <= 15, let url = request.url else { throw URLError(.cannotLoadFromNetwork) }
        _ = try SourceLink.resolve(url.absoluteString)
        try SourceHeaders.validateRequest(request, allowHTTPVirtualHost: true)
        let delegate = SourceDownload()
        guard maximumBytes > 0, maximumBytes <= SourcePack.maximumBytes else { throw SourceImportError.tooLarge }
        delegate.maximumBytes = maximumBytes
        delegate.acceptHTTPError = acceptHTTPError
        delegate.followRedirects = followRedirects
        delegate.allowHTTPSDowngrade = allowHTTPSDowngrade
        delegate.cookieStorage = cookieStorage
        let result = SynchronousResult()
        delegate.completion = { result.complete($0) }
        let session = delegate.startSession(request, timeout: timeout)
        guard result.ready.wait(timeout: .now() + timeout) == .success else {
            session.invalidateAndCancel()
            throw URLError(.timedOut)
        }
        return try result.value().get()
    }

    private final class SynchronousResult {
        let ready = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var result: Result<Page, Error>?
        func complete(_ result: Result<Page, Error>) {
            lock.lock(); self.result = result; lock.unlock(); ready.signal()
        }
        func value() -> Result<Page, Error> {
            lock.lock(); defer { lock.unlock() }
            return result ?? .failure(SourceDownloadError.invalidResponse)
        }
    }

    private func startSession(_ request: URLRequest, timeout: TimeInterval? = nil) -> URLSession {
        self.initialHeaders = Array((request.allHTTPHeaderFields ?? [:]).keys)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout ?? 30
        config.timeoutIntervalForResource = timeout ?? 90
        config.httpCookieStorage = cookieStorage
        config.httpShouldSetCookies = cookieStorage != nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        session.dataTask(with: request).resume()
        return session
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                           didReceive response: URLResponse,
                           completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel); finish(.failure(SourceDownloadError.invalidResponse)); return
        }
        guard acceptHTTPError || (200..<300).contains(http.statusCode) else {
            completionHandler(.cancel); finish(.failure(SourceDownloadError.status(http.statusCode))); return
        }
        guard response.expectedContentLength <= Int64(maximumBytes) else {
            completionHandler(.cancel); finish(.failure(sizeError)); return
        }
        self.response = http
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard data.count <= maximumBytes - buffer.count else {
            finish(.failure(sizeError)); return
        }
        buffer.append(data)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask,
                           willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                           completionHandler: @escaping (URLRequest?) -> Void) {
        guard followRedirects else { completionHandler(nil); return }
        guard let url = request.url, (try? SourceLink.resolve(url.absoluteString)) != nil else {
            completionHandler(nil); finish(.failure(SourceImportError.invalidLink)); return
        }
        // Do not silently downgrade a secure import to plaintext unless caller opts in for book reading flows.
        if !allowHTTPSDowngrade, response.url?.scheme == "https", url.scheme == "http" {
            completionHandler(nil); finish(.failure(SourceImportError.invalidLink)); return
        }
        var redirected = request
        if let previous = response.url,
           previous.host != url.host || previous.scheme != url.scheme || previous.port != url.port {
            for name in initialHeaders + ["Cookie", "Authorization", "Proxy-Authorization"] {
                redirected.setValue(nil, forHTTPHeaderField: name)
            }
        }
        completionHandler(redirected)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
        else if let response, let url = response.url {
            var headers: [String: String] = [:]
            for (key, value) in response.allHeaderFields { headers[String(describing: key).lowercased()] = String(describing: value) }
            finish(.success(Page(data: buffer, url: url, encoding: response.textEncodingName, status: response.statusCode, headers: headers)))
        } else { finish(.failure(SourceDownloadError.invalidResponse)) }
    }

    private func finish(_ result: Result<Page, Error>) {
        guard let completion else { return }
        self.completion = nil
        session?.invalidateAndCancel()
        session = nil
        completion(result)
    }
}
