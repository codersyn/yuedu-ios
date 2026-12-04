import SwiftUI
import WebKit
import LegadoImport
import LegadoReader
import YueduCore

enum ReaderManualSession: Identifiable {
    case browser(ReaderBrowserSession)
    case verification(ReaderVerificationSession)
    var id: UUID {
        switch self { case .browser(let session): return session.id; case .verification(let session): return session.id }
    }
    @MainActor func cancel() {
        switch self { case .browser(let session): session.cancel(); case .verification(let session): session.cancel() }
    }
}

@MainActor
final class ReaderBrowserController: ObservableObject {
    @Published var session: ReaderManualSession?
    @Published var notice = ""
    private var automaticSessions: [UUID: ReaderAutomaticBrowser] = [:]
    var interaction: ReaderInteraction {
        ReaderInteraction(present: { [weak self] request, completion in
            DispatchQueue.main.async {
                guard let self, request.isActive else { completion(.failure(ReaderInteractionError.cancelled)); return }
                guard self.session == nil else { completion(.failure(ReaderInteractionError.busy)); return }
                self.session = .browser(ReaderBrowserSession(request: request, completion: completion))
            }
        }, dismiss: { [weak self] id in
            DispatchQueue.main.async {
                if let automatic = self?.automaticSessions.removeValue(forKey: id) { automatic.cancel(); return }
                guard self?.session?.id == id else { return }
                self?.session?.cancel(); self?.session = nil
            }
        }, notify: { [weak self] text in
            DispatchQueue.main.async { self?.notice = text }
        }, automatic: { [weak self] request, completion in
            DispatchQueue.main.async {
                guard let self, request.isActive else { completion(.failure(ReaderInteractionError.cancelled)); return }
                guard self.session == nil, self.automaticSessions.count < 2 else { completion(.failure(ReaderInteractionError.busy)); return }
                self.automaticSessions[request.id] = ReaderAutomaticBrowser(request: request) { [weak self] result in
                    self?.automaticSessions.removeValue(forKey: request.id)
                    completion(result)
                }
            }
        }, verification: { [weak self] request, completion in
            DispatchQueue.main.async {
                guard let self, request.isActive else { completion(.failure(ReaderInteractionError.cancelled)); return }
                guard self.session == nil else { completion(.failure(ReaderInteractionError.busy)); return }
                self.session = .verification(ReaderVerificationSession(request: request, completion: completion))
            }
        })
    }

    /// Non-blocking interaction for batch source checks: runs automatic WebView challenges up to 4 concurrent sessions,
    /// but rejects interactive CAPTCHA/login prompts immediately instead of stalling the queue.
    var automaticOnlyInteraction: ReaderInteraction {
        ReaderInteraction(present: { _, completion in
            completion(.failure(ReaderInteractionError.unavailable))
        }, dismiss: { [weak self] id in
            DispatchQueue.main.async {
                self?.automaticSessions.removeValue(forKey: id)?.cancel()
            }
        }, notify: { _ in }, automatic: { [weak self] request, completion in
            DispatchQueue.main.async {
                guard let self, request.isActive else { completion(.failure(ReaderInteractionError.cancelled)); return }
                guard self.automaticSessions.count < 4 else { completion(.failure(ReaderInteractionError.busy)); return }
                self.automaticSessions[request.id] = ReaderAutomaticBrowser(request: request) { [weak self] result in
                    self?.automaticSessions.removeValue(forKey: request.id)
                    completion(result)
                }
            }
        }, verification: { _, completion in
            completion(.failure(ReaderInteractionError.unavailable))
        })
    }
}

@MainActor
final class ReaderBrowserSession: NSObject, ObservableObject, Identifiable, WKNavigationDelegate, WKUIDelegate {
    let request: ReaderBrowserRequest
    nonisolated let id: UUID
    let webView: WKWebView
    @Published var loading = true
    @Published var capturing = false
    @Published var error = ""
    @Published var host = ""
    private var status = 200
    private var finished = false
    private let completion: ReaderInteraction.Completion

    init(request: ReaderBrowserRequest, completion: @escaping ReaderInteraction.Completion) {
        self.request = request; id = request.id; self.completion = completion
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        host = request.request.url?.host ?? ""
        webView.navigationDelegate = self; webView.uiDelegate = self
        webView.customUserAgent = request.request.value(forHTTPHeaderField: "User-Agent")
        Task { [weak self] in
            guard let self else { return }
            for cookie in request.cookies {
                await withCheckedContinuation { continuation in
                    self.webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { continuation.resume() }
                }
                guard request.isActive, !finished else { return }
            }
            guard request.isActive, !finished else { return }
            var initial = request.request
            // Let WebKit use the domain/path rules in its isolated cookie store.
            initial.setValue(nil, forHTTPHeaderField: "Cookie")
            webView.load(initial)
        }
    }
    func cancel() { finish(.failure(ReaderInteractionError.cancelled)) }
    private func finish(_ result: Result<ReaderBrowserResult, Error>) {
        guard !finished else { return }
        finished = true; webView.stopLoading(); completion(result)
    }
    func confirm() {
        guard !loading, !capturing, !finished, request.isActive else { return }
        capturing = true; error = ""; webView.isUserInteractionEnabled = false
        let url = webView.url
        webView.evaluateJavaScript("(function(){var h=document.documentElement.outerHTML;if(h.length>8388608)throw new Error('page size');return h;})()") { [weak self] value, failure in
            guard let self, !finished, request.isActive else { return }
            guard failure == nil, let html = value as? String, html.utf8.count <= 8 * 1024 * 1024,
                  let url, (try? SourceLink.resolve(url.absoluteString)) != nil,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  webView.url == url, !webView.isLoading else {
                capturing = false; webView.isUserInteractionEnabled = true
                error = "无法读取当前网页，请等待加载完成后重试。"; return
            }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self, request.isActive, !finished else { return }
                finish(.success(ReaderBrowserResult(page: ReaderPage(html: html, url: url, status: status), cookies: cookies)))
            }
        }
    }
    func reload() { error = ""; webView.reload() }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true; error = ""; host = webView.url?.host ?? host
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false; host = webView.url?.host ?? host
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError failure: Error) { failed(failure) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError failure: Error) { failed(failure) }
    private func failed(_ failure: Error) {
        if (failure as? URLError)?.code == .cancelled { return }
        loading = false; error = "网页加载失败，请检查网络后重试。"
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard request.isActive, !finished, let url = navigationAction.request.url,
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              (try? SourceLink.resolve(url.absoluteString)) != nil else { decisionHandler(.cancel); return }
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
        guard navigationResponse.canShowMIMEType else { decisionHandler(.cancel); return }
        if navigationResponse.isForMainFrame { status = (navigationResponse.response as? HTTPURLResponse)?.statusCode ?? 200 }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
}

private struct VerificationWebView: UIViewRepresentable {
    let session: ReaderBrowserSession
    func makeUIView(context: Context) -> WKWebView { session.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct BrowserVerificationView: View {
    @ObservedObject var session: ReaderBrowserSession
    let notice: String
    var body: some View {
        NavigationView {
            VStack(spacing: 8) {
                Text(session.host).font(.caption).foregroundColor(.secondary)
                Text(notice.isEmpty ? "请完成网站验证或登录，再点“完成验证”。" : notice).font(.footnote).padding(.horizontal)
                if session.loading { ProgressView("网页加载中…") }
                if !session.error.isEmpty {
                    Text(session.error).font(.footnote).foregroundColor(.secondary)
                    Button("重新加载") { session.reload() }
                }
                VerificationWebView(session: session)
            }
            .navigationTitle(session.request.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { session.cancel() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(session.capturing ? "正在确认…" : "完成验证") { session.confirm() }
                        .disabled(session.loading || session.capturing || !session.error.isEmpty)
                }
            }
        }.onDisappear { session.cancel() }
    }
}
