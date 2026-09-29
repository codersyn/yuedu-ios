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
            let reader = BookReader(source: source, fetch: { request in
                let page = try await BookReader.download(request)
                let document = try SwiftSoup.parse(page.html, page.url.absoluteString)
                let title = try document.title().replacingOccurrences(of: "\n", with: " ")
                print("Response: \(page.html.utf8.count) bytes; title: \(title.prefix(120))")
                print("HTML links: \(try document.select("a").count); search containers: \(try document.select(".searchlist").count)")
                return page
            })
            let books = try await reader.search(CommandLine.arguments[3])
            print("Search results: \(books.count)")
            guard let book = books.first(where: { $0.title.contains(CommandLine.arguments[3]) }) else {
                throw ReaderError.empty("匹配书名")
            }
            let chapters = try await reader.chapters(book)
            print("Chapters: \(chapters.count)")
            guard let chapter = chapters.first else { throw ReaderError.empty("目录") }
            let content = try await reader.content(chapter)
            print("Content characters: \(content.count)")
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
