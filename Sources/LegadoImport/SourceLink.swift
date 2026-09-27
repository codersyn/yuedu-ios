import Foundation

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
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased() else {
            throw SourceImportError.invalidLink
        }
        if scheme == "legado" {
            guard components.host?.lowercased() == "import",
                  components.path.lowercased() == "/booksource" else {
                throw SourceImportError.unsupportedImportType
            }
            let sources = (components.queryItems ?? []).filter { $0.name == "src" }
            guard sources.count == 1, let source = sources.first?.value,
                  let nested = URLComponents(string: source) else {
                throw SourceImportError.invalidLink
            }
            return try transportURL(nested)
        }
        return try transportURL(components)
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
