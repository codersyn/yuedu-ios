import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

enum ScriptHeaders {
    // No Android AppConfig exists on iOS. This default is explicit rather than an empty UA.
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"
    static func map(source: [String: Any], bindings: [String: Any], variables: RuleVariables,
                    library: String, loader: ScriptLibraryLoader?, cookies: HTTPCookieStorage?,
                    interaction: ScriptInteraction?, login: Bool) throws -> [String: String] {
        let key = "com.codersyn.yuedu.headerDepth"
        let depth = Thread.current.threadDictionary[key] as? Int ?? 0
        guard depth < 8 else { throw ReaderError.unsupported("动态请求头递归超过 8 层") }
        Thread.current.threadDictionary[key] = depth + 1
        defer { if depth == 0 { Thread.current.threadDictionary.removeObject(forKey: key) } else { Thread.current.threadDictionary[key] = depth } }
        let value: Any?
        if let text = source["header"] as? String, let js = try HTMLRules.script(text) {
            guard js.prefix.isEmpty else { throw ReaderError.unsupported("header 混合规则") }
            value = try ScriptRuntime.evaluate(js.code, baseURL: source["bookSourceUrl"] as? String ?? "", bindings: bindings,
                library: library, libraryLoader: loader, variables: variables, cookies: cookies, interaction: interaction)
            guard value != nil else { throw ReaderError.unsupported("header JS 未返回请求头") }
        } else { value = source["header"] }
        var headers = try SourceHeaders.decode(value)
        if !headers.keys.contains(where: { $0.lowercased() == "user-agent" }) { headers["User-Agent"] = userAgent }
        if login, let text = try loginHeader(source: source, store: variables.store) {
            for (key, value) in try SourceHeaders.decode(text) {
                for existing in Array(headers.keys) where existing.lowercased() == key.lowercased() { headers.removeValue(forKey: existing) }
                headers[key] = value
            }
        }
        return headers
    }
    static func loginHeader(source: [String: Any], store: ScriptStateStore) throws -> String? {
        let id = source["bookSourceUrl"] as? String ?? ""
        return try ScriptStateStore.object(store.read(ScriptStateStore.namespace("loginHeader", id), "header")) as? String
    }
    static func call(_ method: String, payload: String, source: [String: Any], variables: RuleVariables,
                     cookies: HTTPCookieStorage?) throws -> String {
        let id = source["bookSourceUrl"] as? String ?? ""
        let namespace = ScriptStateStore.namespace("loginHeader", id)
        let output: Any
        switch method {
        case "getLoginInfo": output = try variables.store.loginInfo(id) ?? (NSNull() as Any)
        case "getLoginInfoMap":
            guard let text = try variables.store.loginInfo(id) else { return "null" }
            return try savedMap(text)
        case "putLoginInfo":
            try variables.store.putLoginInfo(id, payload); output = true
        case "removeLoginInfo": try variables.store.putLoginInfo(id, nil); output = NSNull()
        case "getLoginHeader": output = try loginHeader(source: source, store: variables.store) ?? (NSNull() as Any)
        case "getLoginHeaderMap":
            guard let text = try loginHeader(source: source, store: variables.store) else { return "null" }
            return try savedMap(text)
        case "putLoginHeader":
            guard payload.utf8.count <= 65536 else { throw ReaderError.unsupported("登录请求头超过 64 KiB") }
            let cookie: String?
            do { cookie = try SourceStringMap.value(payload, key: "Cookie") ?? SourceStringMap.value(payload, key: "cookie") }
            catch SourceStringMap.ParseError.invalid { cookie = nil }
            catch SourceStringMap.ParseError.unsupportedUTF16 { throw ReaderError.unsupported("Cookie 未配对 UTF-16 尚未兼容") }
            catch SourceStringMap.ParseError.tooLarge { throw ReaderError.unsupported("登录 Map 超过解析容量限制") }
            if let value = cookie {
                _ = try ScriptCookies.call("replace", url: id, value: value, storage: cookies)
            }
            try variables.store.write(namespace, "header", value: ScriptStateStore.value(payload))
            output = NSNull()
        case "removeLoginHeader":
            try variables.store.write(namespace, "header", value: nil)
            _ = try ScriptCookies.call("remove", url: id, value: "", storage: cookies)
            output = NSNull()
        default: throw ReaderError.unsupported("尚未实现阅读宿主 API：source." + method)
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: output, options: [.fragmentsAllowed]), as: UTF8.self)
    }

    private static func savedMap(_ text: String) throws -> String {
        do { return try SourceStringMap.pairsJSON(text) ?? "null" }
        catch SourceStringMap.ParseError.invalid { return "null" }
        catch SourceStringMap.ParseError.tooLarge { throw ReaderError.unsupported("登录 Map 超过解析容量限制") }
    }
}
