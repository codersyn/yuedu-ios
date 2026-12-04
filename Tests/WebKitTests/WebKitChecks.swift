import Foundation
import AppKit
import LegadoImport
@testable import LegadoReader
import YueduCore

@MainActor
final class WebKitHarness {
    var sessions: [UUID:ReaderAutomaticBrowser] = [:]
    lazy var host = ReaderInteraction(present:{ _,done in done(.failure(ReaderInteractionError.unavailable)) },
        dismiss:{ [weak self] id in DispatchQueue.main.async { self?.sessions.removeValue(forKey:id)?.cancel() } },
        notify:{ _ in },automatic:{ [weak self] request,done in DispatchQueue.main.async {
            guard let self, request.isActive else { done(.failure(ReaderInteractionError.cancelled)); return }
            self.sessions[request.id] = ReaderAutomaticBrowser(request:request,completion:done)
        } })
    func check(_ value:Bool, _ text:String) throws { if !value { throw NSError(domain:"WebKitChecks",code:1,userInfo:[NSLocalizedDescriptionKey:text]) } }
    func run(_ address:String) async throws {
        let base = URL(string:address)!
        func capture(_ path:String, html:String?=nil, js:String="", pattern:String, timeout:Double=8) async throws -> ReaderPage {
            let host = self.host
            return try await Task.detached {
                let options = try ReaderWebOptions(javascript:js,sourceURLRegex:pattern)
                return try ScriptInteraction(host:host,base:base,timeout:timeout).webView(URLRequest(url:base.appendingPathComponent(path)),
                    html:html,options:options,storage:URLSessionConfiguration.ephemeral.httpCookieStorage)
            }.value
        }
        let script = try await capture("page",pattern:".*/asset\\.js")
        try check(script.html == address + "/asset.js" && script.url == base.appendingPathComponent("page"), "actual script resource returns URL with original response base")
        let fetch = try await capture("page",pattern:".*/fetch\\.bin")
        try check(fetch.html == address + "/fetch.bin", "actual fetch response is captured without deriving URL from markup")
        let frame = try await capture("framepage",pattern:".*/frameasset\\.js")
        try check(frame.html == address + "/frameasset.js", "resource in a child frame is captured in its own isolated world")
        let driven = try await capture("empty",js:"fetch('\(address)/webjs.bin');",pattern:".*/webjs\\.bin")
        try check(driven.html == address + "/webjs.bin", "webJs executes while waiting for a resource rather than returning its value")
        do {
            _ = try await capture("link",pattern:".*/never-requested\\.bin",timeout:1.5)
            throw NSError(domain:"WebKitChecks",code:2,userInfo:[NSLocalizedDescriptionKey:"unrequested DOM address accepted"])
        } catch let error as NSError {
            try check(error.domain == "网页资源捕获", "unrequested address stays unobserved and cause remains uncertain")
        }
        let cancelled = ScriptInteraction(host:host,base:base,timeout:8)
        let task = Task.detached {
            try cancelled.webView(URLRequest(url:base.appendingPathComponent("empty")),
                options:ReaderWebOptions(sourceURLRegex:".*/never\\.bin"),storage:URLSessionConfiguration.ephemeral.httpCookieStorage)
        }
        try await Task.sleep(nanoseconds:100_000_000)
        cancelled.cancel()
        do { _ = try await task.value; throw NSError(domain:"WebKitChecks",code:3) }
        catch ReaderInteractionError.cancelled { }
        print("PASS actual macOS WebKit script/fetch/child-frame/webJs resources, original base, unrequested-link rejection and cancellation")
    }
}

@main
struct WebKitChecks {
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do { let harness = WebKitHarness(); try await harness.run(CommandLine.arguments[1]); exit(0) }
            catch { fputs("WebKit native check failed: \(error.localizedDescription)\n",stderr); exit(1) }
        }
        NSApp.run()
    }
}
