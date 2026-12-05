import Foundation

public enum LegadoImportKind: String, Codable, Hashable {
    case bookSource
    case theme
    case httpTTS
    case readConfig

    public var deepLinkPath: String {
        switch self {
        case .bookSource: return "/booksource"
        case .theme: return "/theme"
        case .httpTTS: return "/httptts"
        case .readConfig: return "/readconfig"
        }
    }
}

public enum SourceImportError: Error, LocalizedError {
    case invalidLink
    case unsupportedImportType
    case invalidJSON
    case invalidRoot
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .invalidLink: return "链接无效，请使用 HTTP、HTTPS 或阅读的书源导入链接。"
        case .unsupportedImportType: return "这个链接不是书源，不能作为书源导入。"
        case .invalidJSON: return "内容不是有效的 JSON 书源数据。"
        case .invalidRoot: return "书源数据需要是单个书源、书源数组或 bookSources 对象。"
        case .tooLarge: return "书源数据超过 32 MiB，请分组导入。"
        }
    }
}

public enum SourceLink {
    /// Resolves the transport URL only. It does not fetch data or run source code.
    public static func resolve(_ input: String) throws -> URL {
        try resolve(input, kind: .bookSource)
    }

    public static func resolve(_ input: String, kind: LegadoImportKind) throws -> URL {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              !value.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) else {
            throw SourceImportError.invalidLink
        }
        guard let components = parseComponents(value) else {
            throw SourceImportError.invalidLink
        }
        guard let scheme = components.scheme?.lowercased() else {
            throw SourceImportError.invalidLink
        }
        if scheme == "legado" {
            guard components.host?.lowercased() == "import",
                  components.path.lowercased() == kind.deepLinkPath else {
                throw SourceImportError.unsupportedImportType
            }
            let sources = (components.queryItems ?? []).filter { $0.name == "src" }
            guard sources.count == 1, let source = sources.first?.value,
                  let nested = parseComponents(source) else {
                throw SourceImportError.invalidLink
            }
            return try transportURL(nested)
        }
        return try transportURL(components)
    }

    public static func detectDeepLink(_ input: String) -> (kind: LegadoImportKind, url: URL)? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = parseComponents(value),
              components.scheme?.lowercased() == "legado",
              components.host?.lowercased() == "import" else {
            return nil
        }
        for kind in [LegadoImportKind.bookSource, .theme, .httpTTS, .readConfig] {
            if components.path.lowercased() == kind.deepLinkPath,
               let url = try? resolve(value, kind: kind) {
                return (kind, url)
            }
        }
        return nil
    }

    private static func parseComponents(_ value: String) -> URLComponents? {
        #if compiler(>=5.9)
        if #available(macOS 14.0, iOS 17.0, *) {
            if let strict = URLComponents(string: value, encodingInvalidCharacters: false) {
                return strict
            }
            return sanitizeURLString(value).flatMap { URLComponents(string: $0, encodingInvalidCharacters: false) }
        }
        #endif
        if let direct = URLComponents(string: value) {
            return direct
        }
        return sanitizeURLString(value).flatMap(URLComponents.init(string:))
    }

    /// Percent-encodes unescaped spaces, non-ASCII, and unsafe URL characters while keeping valid %XX escapes intact.
    public static func sanitizeURLString(_ raw: String) -> String? {
        guard !raw.isEmpty,
              !raw.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f || $0 == "<" || $0 == ">" }) else {
            return nil
        }
        let head: String
        let tail: String
        if let schemeEnd = raw.range(of: "://") {
            let afterScheme = raw[schemeEnd.upperBound...]
            let authorityEnd = afterScheme.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? raw.endIndex
            let authority = afterScheme[..<authorityEnd]
            guard !authority.isEmpty, !authority.contains(where: { $0.isWhitespace }) else { return nil }
            head = String(raw[..<authorityEnd])
            tail = String(raw[authorityEnd...])
        } else {
            head = ""
            tail = raw
        }
        let allowedASCII: Set<UInt8> = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~:/?#[]@!$&'()*+,;=".utf8)
        let hex: Set<UInt8> = Set("0123456789abcdefABCDEF".utf8)
        let bytes = Array(tail.utf8)
        var out = head
        out.reserveCapacity(head.utf8.count + bytes.count)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x25, i + 2 < bytes.count, hex.contains(bytes[i + 1]), hex.contains(bytes[i + 2]) {
                out.append("%")
                out.append(Character(UnicodeScalar(bytes[i + 1])))
                out.append(Character(UnicodeScalar(bytes[i + 2])))
                i += 3
            } else if allowedASCII.contains(b) {
                out.append(Character(UnicodeScalar(b)))
                i += 1
            } else {
                out.append(String(format: "%%%02X", b))
                i += 1
            }
        }
        return out
    }

    private static func transportURL(_ components: URLComponents) throws -> URL {
        guard ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else {
            throw SourceImportError.invalidLink
        }
        return url
    }
}
