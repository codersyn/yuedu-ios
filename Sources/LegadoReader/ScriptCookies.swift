import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

enum ScriptCookies {
    static func call(_ method: String, url text: String, value: String, storage: HTTPCookieStorage?) throws -> String {
        guard let storage else { throw ReaderError.unsupported("当前阶段没有 Cookie 会话") }
        guard text.utf8.count <= 65536, value.utf8.count <= 65536 else { throw ReaderError.unsupported("Cookie 参数超过大小限制") }
        let url = try SourceLink.resolve(text)
        let cookies = (storage.cookies(for: url) ?? []).filter { $0.expiresDate.map { $0 > Date() } ?? true }
        switch method {
        case "get": return HTTPCookie.requestHeaderFields(with: cookies)["Cookie"] ?? ""
        case "getKey": return cookies.first { $0.name == value }?.value ?? ""
        case "remove":
            let host = url.host?.lowercased() ?? ""
            for cookie in storage.cookies ?? [] {
                let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if host == domain || host.hasSuffix("." + domain) { storage.deleteCookie(cookie) }
            }
            return ""
        case "set", "replace":
            _ = try SourceHeaders.decode(["Cookie": value])
            var updates: [HTTPCookie] = []
            for pair in value.split(separator: ";") {
                let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                // Original CookieStore.cookieToMap ignores bare fragments, including
                // the space left when a login check removes a trailing cookie.
                guard parts.count == 2 else { continue }
                guard let host = url.host else { throw ReaderError.invalidURL }
                let name = parts[0].trimmingCharacters(in: .whitespaces)
                let content = parts[1].trimmingCharacters(in: .whitespaces)
                guard !content.isEmpty else { continue }
                var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: content, .domain: host, .path: "/"]
                if url.scheme == "https" { properties[.secure] = "TRUE" }
                guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "!#$%&'*+-.^_`|~".contains($0)) }),
                      let cookie = HTTPCookie(properties: properties) else {
                    throw ReaderError.unsupported("Cookie 名称或内容无效")
                }
                updates.append(cookie)
            }
            guard updates.count <= 128 else { throw ReaderError.unsupported("Cookie 数量超过限制") }
            if method == "replace" { _ = try call("remove", url: text, value: "", storage: storage) }
            for cookie in updates { storage.setCookie(cookie) }
            return ""
        default: throw ReaderError.unsupported("Cookie 操作")
        }
    }
}
