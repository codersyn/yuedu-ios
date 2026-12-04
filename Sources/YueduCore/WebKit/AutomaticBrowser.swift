import Foundation
import WebKit
import LegadoImport
import LegadoReader

@MainActor
public final class ReaderAutomaticBrowser: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private let request: ReaderBrowserRequest
    private let completion: ReaderInteraction.Completion
    private let webView: WKWebView
    private var finished = false
    private var capturing = false
    private let resourceHandler = "r" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
    private let resourceWorld = WKContentWorld.world(name: "ReaderResourceCapture")
    private var resourceCount = 0
    private var status = 200
    private var headers: [String: String] = [:]
    private var generation = 0
    private var attempts = 0
    private var sawInitialNavigation = false
    private var work: DispatchWorkItem?

    public init(request: ReaderBrowserRequest, completion: @escaping ReaderInteraction.Completion) {
        self.request = request; self.completion = completion
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 375, height: 812), configuration: configuration)
        super.init()
        if request.web?.sourceURLRegex != nil {
            do {
                configuration.userContentController.add(self, contentWorld: resourceWorld, name: resourceHandler)
                configuration.userContentController.addUserScript(WKUserScript(source: try ReaderResourceScript.source(handler: resourceHandler),
                    injectionTime: .atDocumentStart, forMainFrameOnly: false, in: resourceWorld))
            } catch { finish(.failure(error)); return }
        }
        webView.navigationDelegate = self; webView.uiDelegate = self
        webView.customUserAgent = request.request.value(forHTTPHeaderField: "User-Agent")
        Task { [weak self] in
            guard let self else { return }
            for cookie in request.cookies {
                await withCheckedContinuation { continuation in
                    self.webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { continuation.resume() }
                }
                guard self.request.isActive, !self.finished else { return }
            }
            guard self.request.isActive, !self.finished else { return }
            if let html = self.request.html { self.webView.loadHTMLString(html, baseURL: self.request.request.url) }
            else { self.webView.load(self.request.request) }
        }
    }
    public func cancel() { finish(.failure(ReaderInteractionError.cancelled)) }
    private func finish(_ result: Result<ReaderBrowserResult, Error>) {
        guard !finished else { return }
        finished = true; work?.cancel(); work = nil
        webView.stopLoading(); webView.navigationDelegate = nil; webView.uiDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: resourceHandler, contentWorld: resourceWorld)
        webView.configuration.userContentController.removeAllUserScripts()
        completion(result)
    }
    private func captured(_ text: String, url: URL) {
        guard !finished, !capturing else { return }
        guard request.isActive, text.utf8.count <= 8 * 1024 * 1024 else {
            finish(.failure(ReaderInteractionError.invalid)); return
        }
        capturing = true
        let page = request.web?.sourceURLRegex == nil ? ReaderPage(html: text, url: url, status: status, headers: headers)
            : ReaderPage(html: text, url: request.request.url!)
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self, !self.finished, self.request.isActive else { return }
            self.finish(.success(ReaderBrowserResult(page: page, cookies: cookies)))
        }
    }
    private func schedule(_ delay: TimeInterval, generation: Int) {
        work?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.finished, self.request.isActive, self.generation == generation else { return }
            self.evaluate(generation: generation)
        }
        work = item; DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
    private func evaluate(generation: Int) {
        guard let options = request.web else { finish(.failure(ReaderInteractionError.invalid)); return }
        if options.sourceURLRegex != nil && options.javascript.isEmpty { return }
        let sniffing = options.overrideURLRegex != nil || options.sourceURLRegex != nil
        let code = options.javascript.isEmpty ? "document.documentElement.outerHTML"
            : options.javascript + (sniffing ? "\n;null" : "")
        webView.evaluateJavaScript(code) { [weak self] value, error in
            guard let self, !self.finished, self.request.isActive, self.generation == generation else { return }
            if let error { self.finish(.failure(error)); return }
            if options.overrideURLRegex != nil || options.sourceURLRegex != nil { return }
            guard let value, !(value is NSNull) else {
                self.attempts += 1
                guard self.attempts <= 31 else { self.finish(.failure(ReaderInteractionError.timedOut)); return }
                self.schedule(1, generation: generation); return
            }
            do {
                let text: String
                if let string = value as? String { text = string }
                else { text = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self) }
                let url = self.webView.url.flatMap { try? SourceLink.resolve($0.absoluteString) }
                    ?? (self.request.html == nil ? nil : self.request.request.url)
                guard let url else { throw ReaderInteractionError.invalid }
                self.captured(text, url: url)
            } catch { self.finish(.failure(error)) }
        }
    }
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        generation += 1; work?.cancel(); attempts = 0
    }
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let options = request.web, !finished, request.isActive else { return }
        if options.overrideURLRegex == nil || !options.javascript.isEmpty {
            schedule(1 + Double(options.delayMilliseconds) / 1000, generation: generation)
        }
    }
    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    private func failed(_ error: Error) {
        if (error as? URLError)?.code == .cancelled { return }
        finish(.failure(error))
    }
    public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == resourceHandler, request.isActive, !finished, !capturing else { return }
        guard let value = message.body as? [String: Any] else { finish(.failure(ReaderInteractionError.invalid)); return }
        if value["unavailable"] as? Bool == true { finish(.failure(ReaderError.unsupported("此 WebKit 缺少资源时间线，不能执行资源嗅探"))); return }
        resourceCount += 1
        if value["limit"] as? Bool == true || resourceCount > 10000 {
            finish(.failure(ReaderError.unsupported("网页资源捕获超过 10000 项"))); return
        }
        guard let url = value["url"] as? String else { finish(.failure(ReaderInteractionError.invalid)); return }
        captureResource(url)
    }
    private func captureResource(_ value: String) {
        guard request.isActive, !finished, !capturing else { return }
        do { if try request.web?.matchesSource(value) == true { captured(value, url: request.request.url!) } }
        catch { finish(.failure(error)) }
    }
    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(.failure(NSError(domain: "自动网页执行", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "网页执行进程已终止，本次读取未完成"])))
    }
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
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
    public func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard request.isActive, !finished else { decisionHandler(.cancel); return }
        if let url = navigationResponse.response.url { captureResource(url.absoluteString) }
        guard navigationResponse.canShowMIMEType else { decisionHandler(.cancel); return }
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
    public func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
}
