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
    private var buffer = Data()
    private var continuation: CheckedContinuation<Data, Error>?
    private var session: URLSession?

    public static func fetch(_ input: String) async throws -> Data {
        let url = try SourceLink.resolve(input)
        let delegate = SourceDownload()
        return try await delegate.start(url)
    }

    private func start(_ url: URL) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 90
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.urlCache = nil
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            session.dataTask(with: url).resume()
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
        completionHandler(request)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
        else { finish(.success(buffer)) }
    }

    private func finish(_ result: Result<Data, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        session?.invalidateAndCancel()
        session = nil
        continuation.resume(with: result)
    }
}
