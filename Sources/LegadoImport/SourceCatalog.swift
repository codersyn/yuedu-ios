import Foundation

public struct SourceCatalogEntry {
    public let name: String
    public let url: URL
}

/// Reads static AOAOSTAR-style catalog markup. This is a link extractor,
/// not a browser: scripts and pages without explicit import anchors are not run.
public enum SourceCatalog {
    public static func entries(in html: String) -> [SourceCatalogEntry] {
        entries(in: html, kind: .bookSource)
    }

    public static func entries(in html: String, kind: LegadoImportKind) -> [SourceCatalogEntry] {
        let text = html as NSString
        let range = NSRange(location: 0, length: text.length)
        let anchor = try! NSRegularExpression(
            pattern: #"<a\b[^>]*\bhref\s*=\s*(["'])(.*?)\1[^>]*>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators])
        let heading = try! NSRegularExpression(
            pattern: #"<li\b[^>]*>\s*<p\b[^>]*>(.*?)</p>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators])
        let headings = heading.matches(in: html, range: range)
        let fallbackPrefix: String
        switch kind {
        case .bookSource: fallbackPrefix = "书源"
        case .theme: fallbackPrefix = "主题"
        case .httpTTS: fallbackPrefix = "朗读引擎"
        case .readConfig: fallbackPrefix = "阅读排版"
        }
        var result: [SourceCatalogEntry] = []
        var seen = Set<URL>()
        for match in anchor.matches(in: html, range: range) {
            let href = decodeEntities(text.substring(with: match.range(at: 2)))
            guard href.lowercased().hasPrefix("legado://"),
                  let url = try? SourceLink.resolve(href, kind: kind), seen.insert(url).inserted else { continue }
            let title = headings.last { $0.range.location < match.range.location }
                .map { decodeEntities(stripTags(text.substring(with: $0.range(at: 1))))
                    .trimmingCharacters(in: .whitespacesAndNewlines) }
            result.append(SourceCatalogEntry(name: title.flatMap { $0.isEmpty ? nil : $0 }
                ?? "\(fallbackPrefix) \(result.count + 1)", url: url))
        }
        return result
    }

    private static func stripTags(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
    }

    private static func decodeEntities(_ text: String) -> String {
        let pattern = try! NSRegularExpression(pattern: #"&(#x[0-9a-fA-F]+|#[0-9]+|amp|quot|apos|lt|gt);"#)
        let original = text as NSString
        let result = NSMutableString(string: text)
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: original.length)).reversed() {
            let entity = original.substring(with: match.range(at: 1))
            let names = ["amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">"]
            let value: String?
            if entity.hasPrefix("#x") {
                value = UInt32(entity.dropFirst(2), radix: 16).flatMap(UnicodeScalar.init).map(String.init)
            } else if entity.hasPrefix("#") {
                value = UInt32(entity.dropFirst()).flatMap(UnicodeScalar.init).map(String.init)
            } else {
                value = names[entity]
            }
            if let value { result.replaceCharacters(in: match.range, with: value) }
        }
        return result as String
    }
}
