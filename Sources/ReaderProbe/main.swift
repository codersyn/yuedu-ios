import Foundation
import SwiftSoup

/// Explicit opt-in live check; outputs only stage counts, never book text or headers.
@main
struct ReaderProbe {
    static func main() async {
        do {
            guard CommandLine.arguments.count == 4 else {
                print("Usage: reader-probe <source-pack-url> <exact-source-name> <search-keyword>")
                exit(2)
            }
            let data = try await SourceDownload.fetch(CommandLine.arguments[1])
            let sources = try SourcePack.decode(data).sources
            guard let source = sources.first(where: { $0.name == CommandLine.arguments[2] }) else {
                throw ReaderError.missing("指定书源名称")
            }
            var identityURL: URL?
            var identityPage: ReaderPage?
            let cookies = URLSessionConfiguration.ephemeral.httpCookieStorage
            let reader = BookReader(source: source, cookieStorage: cookies, fetch: { request in
                let page = try await BookReader.download(request, cookieStorage: cookies)
                if request.url == identityURL { identityPage = page }
                let document = try SwiftSoup.parse(page.html, page.url.absoluteString)
                let title = try document.title().replacingOccurrences(of: "\n", with: " ")
                print("Response: \(page.html.utf8.count) bytes; title: \(title.prefix(120))")
                print("HTML links: \(try document.select("a").count); search containers: \(try document.select(".searchlist").count)")
                return page
            })
            let books = try await reader.search(CommandLine.arguments[3])
            print("Search results: \(books.count)")
            func normalized(_ text: String) -> String { text.filter { !$0.isWhitespace } }
            guard let book = books.first(where: { normalized($0.title) == normalized(CommandLine.arguments[3]) }) else {
                throw ReaderError.empty("匹配书名")
            }
            identityURL = book.url
            let chapters = try await reader.chapters(book)
            guard let detail = identityPage else { throw ReaderError.empty("详情响应核对") }
            let info = source.fields["ruleBookInfo"] as? [String: Any] ?? [:]
            var context = RuleContext()
            context.cookies = cookies
            context.bindings["source"] = source.fields
            context.bindings["book"] = ["name": book.title, "author": book.author, "bookUrl": book.url.absoluteString]
            context.library = source.fields["jsLib"] as? String ?? ""
            let detailNode = try ReaderRules.initialized(info["init"] as? String ?? "",
                in: ReaderRules.document(detail.html, base: detail.url), context: context)
            guard let nameRule = info["name"] as? String, !nameRule.isEmpty else { throw ReaderError.missing("用于核对详情书名的规则") }
            let name = try ReaderRules.string(nameRule, in: detailNode, context: context)
            guard normalized(name) == normalized(book.title) else { throw ReaderError.empty("详情书名核对") }
            if let authorRule = info["author"] as? String, !authorRule.isEmpty, !book.author.isEmpty {
                let author = try ReaderRules.string(authorRule, in: detailNode, context: context)
                guard normalized(author) == normalized(book.author) else { throw ReaderError.empty("详情作者核对") }
            }
            print("PASS search and detail identity match")
            print("Chapters: \(chapters.count)")
            guard chapters.count >= 2 else { throw ReaderError.empty("连续两章验证") }
            var previous = ""
            for (index, chapter) in chapters.prefix(2).enumerated() {
                let content = try await reader.content(chapter)
                guard content.count >= 100, content != previous else { throw ReaderError.empty("正文过短或不同章节重复") }
                print("Chapter \(index + 1) content characters: \(content.count)")
                previous = content
            }
            print("PASS live search-to-content probe")
        } catch {
            // Deliberately omit network errors' embedded request URLs and credentials.
            if let error = error as? ReaderError { print(error.localizedDescription) }
            else if let error = error as? SourceDownloadError { print(error.localizedDescription) }
            else { print("Live probe failed (\(type(of: error)))") }
            exit(1)
        }
    }
}
