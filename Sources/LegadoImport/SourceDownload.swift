import Foundation

public enum SourceDownloadError: Error, LocalizedError {
    case status(Int)
    case invalidResponse
    public var errorDescription: String? {
        switch self {
        case .status(let code): return "下载失败，服务器返回 HTTP \(code)。"
        case .invalidResponse: return "服务器没有返回有效的 HTTP 响应。"
        }
    }
}

/// Dedicated ephemeral session, bounded data, no script execution or cookie persistence.
public final class SourceDownload: NSObject, URLSessionDataDelegate {
    public struct Page {
        public let data: Data
        public let url: URL
        public let encoding: String?
    }
    private var buffer = Data()
    private var continuation: CheckedContinuation<Page, Error>?
    private var response: HTTPURLResponse?
    private var session: URLSession?
    private var initialHeaders: [String] = []

    public static func fetch(_ input: String) async throws -> Data {
        try await page(input).data
    }

    public static func page(_ input: String) async throws -> Page {
        let url = try SourceLink.resolve(input)
        return try await page(URLRequest(url: url))
    }

    public static func page(_ request: URLRequest) async throws -> Page {
        guard let url = request.url else { throw SourceImportError.invalidLink }
        _ = try SourceLink.resolve(url.absoluteString)
        _ = try SourceHeaders.decode(request.allHTTPHeaderFields ?? [:])
        let delegate = SourceDownload()
        return try await delegate.start(request)
    }

    private func start(_ request: URLRequest) async throws -> Page {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            self.initialHeaders = Array((request.allHTTPHeaderFields ?? [:]).keys)
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 90
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.urlCache = nil
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            session.dataTask(with: request).resume()
        }
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                           didReceive response: URLResponse,
                           completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel); finish(.failure(SourceDownloadError.invalidResponse)); return
        }
        guard (200..<300).contains(http.statusCode) else {
            completionHandler(.cancel); finish(.failure(SourceDownloadError.status(http.statusCode))); return
        }
        guard response.expectedContentLength <= Int64(SourcePack.maximumBytes) else {
            completionHandler(.cancel); finish(.failure(SourceImportError.tooLarge)); return
        }
        self.response = http
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard data.count <= SourcePack.maximumBytes - buffer.count else {
            finish(.failure(SourceImportError.tooLarge)); return
        }
        buffer.append(data)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask,
                           willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                           completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, (try? SourceLink.resolve(url.absoluteString)) != nil else {
            completionHandler(nil); finish(.failure(SourceImportError.invalidLink)); return
        }
        // Do not silently downgrade a secure import to plaintext.
        if response.url?.scheme == "https", url.scheme == "http" {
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
            finish(.success(Page(data: buffer, url: url, encoding: response.textEncodingName)))
        } else { finish(.failure(SourceDownloadError.invalidResponse)) }
    }

    private func finish(_ result: Result<Page, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        session?.invalidateAndCancel()
        session = nil
        continuation.resume(with: result)
    }
}
