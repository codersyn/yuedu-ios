import Foundation

/// Preserve request options without executing scripts while listing books or chapters.
struct ReaderLink {
    let value: String
    let base: URL
    let url: URL
    var id: String { value }

    init(_ text: String, base: URL) throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 1024 * 1024 else { throw ReaderError.unsupported("链接请求规则超过 1 MiB") }
        guard !text.isEmpty else { throw ReaderError.invalidURL }
        self.base = base
        if text.hasPrefix("@js:") || text.hasPrefix("<js>") {
            // The eventual address is unknown until request time; identity retains the rule.
            url = base
            value = base.absoluteString + "\n" + text
            template = text
        } else {
            let parts = ReaderRequest.optionParts(text)
            url = try BookReader.resolve(parts.address.trimmingCharacters(in: .whitespacesAndNewlines), base: base)
            value = url.absoluteString + parts.suffix
            template = value
        }
    }

    let template: String
}

/// POST pages can share an address; headers do not make a pagination loop new content.
struct ReaderRequestIdentity: Hashable {
    let url: URL
    let method: String
    let body: Data?
    init(_ request: URLRequest) {
        url = request.url!
        method = request.httpMethod ?? "GET"
        body = request.httpBody
    }
}
