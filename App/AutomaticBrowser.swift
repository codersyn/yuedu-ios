import Foundation
import WebKit

@MainActor
final class ReaderAutomaticBrowser: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let request: ReaderBrowserRequest
    private let completion: ReaderInteraction.Completion
    private let webView: WKWebView
    private var finished = false
    private var status = 200
    private var headers: [String: String] = [:]
    private var generation = 0
    private var attempts = 0
    private var sawInitialNavigation = false
    private var work: DispatchWorkItem?

    init(request: ReaderBrowserRequest, completion: @escaping ReaderInteraction.Completion) {
        self.request = request; self.completion = completion
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.processPool = WKProcessPool()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 375, height: 812), configuration: configuration)
        super.init()
        webView.navigationDelegate = self; webView.uiDelegate = self
        webView.customUserAgent = request.request.value(forHTTPHeaderField: "User-Agent")
        Task { [weak self] in
            guard let self else { return }
            for cookie in request.cookies {
                await withCheckedContinuation { continuation in
                    webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { continuation.resume() }
                }
                guard request.isActive, !finished else { return }
            }
            guard request.isActive, !finished else { return }
            if let html = request.html { webView.loadHTMLString(html, baseURL: request.request.url) }
            else { webView.load(request.request) }
        }
    }
    func cancel() { finish(.failure(ReaderInteractionError.cancelled)) }
    private func finish(_ result: Result<ReaderBrowserResult, Error>) {
        guard !finished else { return }
        finished = true; work?.cancel(); work = nil
        webView.stopLoading(); webView.navigationDelegate = nil; webView.uiDelegate = nil
        completion(result)
    }
    private func captured(_ text: String, url: URL) {
        guard !finished, request.isActive, text.utf8.count <= 8 * 1024 * 1024 else {
            finish(.failure(ReaderInteractionError.invalid)); return
        }
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self, !finished, request.isActive else { return }
            finish(.success(ReaderBrowserResult(page: ReaderPage(html: text, url: url, status: status, headers: headers), cookies: cookies)))
        }
    }
    private func schedule(_ delay: TimeInterval, generation: Int) {
        work?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !finished, request.isActive, self.generation == generation else { return }
            evaluate(generation: generation)
        }
        work = item; DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
    private func evaluate(generation: Int) {
        guard let options = request.web else { finish(.failure(ReaderInteractionError.invalid)); return }
        let code = options.javascript.isEmpty ? "document.documentElement.outerHTML" : options.javascript
        webView.evaluateJavaScript(code) { [weak self] value, error in
            guard let self, !finished, request.isActive, self.generation == generation else { return }
            if let error { finish(.failure(error)); return }
            if options.overrideURLRegex != nil { return }
            guard let value, !(value is NSNull) else {
                attempts += 1
                guard attempts <= 31 else { finish(.failure(ReaderInteractionError.timedOut)); return }
                schedule(1, generation: generation); return
            }
            do {
                let text: String
                if let string = value as? String { text = string }
                else { text = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self) }
                let url = webView.url.flatMap { try? SourceLink.resolve($0.absoluteString) }
                    ?? (request.html == nil ? nil : request.request.url)
                guard let url else { throw ReaderInteractionError.invalid }
                captured(text, url: url)
            } catch { finish(.failure(error)) }
        }
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        generation += 1; work?.cancel(); attempts = 0
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let options = request.web, !finished, request.isActive else { return }
        if options.overrideURLRegex == nil || !options.javascript.isEmpty {
            schedule(1 + Double(options.delayMilliseconds) / 1000, generation: generation)
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    private func failed(_ error: Error) {
        if (error as? URLError)?.code == .cancelled { return }
        finish(.failure(error))
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(.failure(NSError(domain: "自动网页执行", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "网页执行进程已终止，本次读取未完成"])))
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard !finished, request.isActive, let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        if request.html != nil, url.absoluteString == "about:blank" { sawInitialNavigation = true; decisionHandler(.allow); return }
        guard (try? SourceLink.resolve(url.absoluteString)) != nil else { decisionHandler(.cancel); return }
        let initial = !sawInitialNavigation; sawInitialNavigation = true
        do {
            if (!initial || url != request.request.url), try request.web?.matchesOverride(url.absoluteString) == true {
                decisionHandler(.cancel); captured(url.absoluteString, url: request.request.url!); return
            }
        } catch { decisionHandler(.cancel); finish(.failure(error)); return }
        var next = navigationAction.request
        let original = request.request.url!
        var stripped = false
        if url.scheme != original.scheme || url.host != original.host || url.port != original.port {
            for key in (request.request.allHTTPHeaderFields ?? [:]).keys where key.lowercased() != "user-agent" {
                if next.value(forHTTPHeaderField: key) != nil { next.setValue(nil, forHTTPHeaderField: key); stripped = true }
            }
        }
        if navigationAction.targetFrame == nil || (stripped && navigationAction.targetFrame?.isMainFrame == true) {
            decisionHandler(.cancel); webView.load(next); return
        }
        decisionHandler(stripped ? .cancel : .allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard navigationResponse.canShowMIMEType, request.isActive, !finished else { decisionHandler(.cancel); return }
        if navigationResponse.isForMainFrame, let response = navigationResponse.response as? HTTPURLResponse {
            status = response.statusCode
            headers = response.allHeaderFields.reduce(into: [:]) { result, item in
                if let key = item.key as? String { result[key] = String(describing: item.value) }
            }
            if headers.reduce(0, { $0 + $1.key.utf8.count + $1.value.utf8.count }) > 65536 {
                decisionHandler(.cancel); finish(.failure(ReaderInteractionError.invalid)); return
            }
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
}
