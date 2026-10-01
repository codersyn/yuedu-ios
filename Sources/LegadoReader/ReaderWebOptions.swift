import Foundation

public struct ReaderWebOptions {
    public let javascript: String
    public let delayMilliseconds: Int
    public let overrideURLRegex: String?
    public init(javascript: String = "", delayMilliseconds: Int = 0, overrideURLRegex: String? = nil) throws {
        guard javascript.utf8.count <= 256 * 1024, delayMilliseconds <= 30000,
              (overrideURLRegex?.utf8.count ?? 0) <= 4096 else { throw ReaderError.unsupported("自动网页脚本／延迟／跳转规则超过限制") }
        if let pattern = overrideURLRegex, !pattern.isEmpty { _ = try NSRegularExpression(pattern: pattern) }
        self.javascript = javascript; self.delayMilliseconds = max(0, delayMilliseconds)
        self.overrideURLRegex = overrideURLRegex?.isEmpty == true ? nil : overrideURLRegex
    }
    public func matchesOverride(_ text: String) throws -> Bool {
        guard let pattern = overrideURLRegex else { return false }
        guard text.utf8.count <= 65536 else { throw ReaderError.unsupported("网页跳转地址超过限制") }
        let regex = try NSRegularExpression(pattern: "\\A(?:" + pattern + ")\\z")
        let full = NSRange(text.startIndex..., in: text)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.1
        var found = false; var expired = false
        regex.enumerateMatches(in: text, options: [.reportProgress], range: full) { match, _, stop in
            if ProcessInfo.processInfo.systemUptime > deadline { expired = true; stop.pointee = true; return }
            if let match { found = match.range == full; stop.pointee = true }
        }
        guard !expired else { throw ReaderError.unsupported("网页跳转正则执行超时") }
        return found
    }
}

struct ReaderRequestPlan {
    var request: URLRequest
    let web: ReaderWebOptions?
    let field: String
}
