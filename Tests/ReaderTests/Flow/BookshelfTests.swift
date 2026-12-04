import Foundation
import LegadoImport
@testable import LegadoReader
@testable import YueduCore

extension ReaderTests {
    static func bookshelfAndMetadata() async throws {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("yuedu-bookshelf-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. SourceLibrary enable/disable/remove/clear persistence
        let libFile = tempDir.appendingPathComponent("sources.json")
        let library = SourceLibrary(file: libFile)
        try library.load()
        let rawSources: [[String: Any]] = [
            [
                "bookSourceUrl": "https://src-a.invalid", "bookSourceName": "书源A",
                "bookSourceGroup": "精品", "searchUrl": "/s?q={{key}}",
                "ruleSearch": ["bookList": ".b", "name": "a@text", "bookUrl": "a@href", "author": ".au@text", "coverUrl": "img@src", "intro": ".desc@text", "kind": ".tag@text", "lastChapter": ".last@text", "wordCount": ".wc@text"],
                "ruleBookInfo": ["name": "h1@text", "author": ".au@text", "coverUrl": ".cover@src", "intro": ".full-desc@text", "kind": ".cat@text", "wordCount": ".words@text", "tocUrl": ".toc@href"],
                "ruleToc": ["chapterList": "li a", "chapterName": "text", "chapterUrl": "href"],
                "ruleContent": ["content": "#body@text"]
            ],
            [
                "bookSourceUrl": "https://src-b.invalid", "bookSourceName": "书源B",
                "bookSourceGroup": "备用", "searchUrl": "/s?q={{key}}",
                "ruleSearch": ["bookList": ".b", "name": "a@text", "bookUrl": "a@href", "author": ".au@text"],
                "ruleBookInfo": ["tocUrl": ".toc@href"],
                "ruleToc": ["chapterList": "li a", "chapterName": "text", "chapterUrl": "href"],
                "ruleContent": ["content": "#body@text"]
            ]
        ]
        let pack = try SourcePack.decode(JSONSerialization.data(withJSONObject: rawSources))
        try library.merge(pack)
        try check(library.sources.count == 2 && library.sources[0].isEnabled && library.sources[0].group == "精品", "initial source merge and properties")
        try library.setEnabledBatch(["https://src-b.invalid": false])
        let reloaded = SourceLibrary(file: libFile)
        try reloaded.load()
        try check(reloaded.sources.first { $0.sourceURL == "https://src-b.invalid" }?.isEnabled == false, "disabled flag persists across reload")
        try reloaded.remove(sourceURLs: ["https://src-b.invalid"])
        try check(reloaded.sources.count == 1 && reloaded.sources[0].sourceURL == "https://src-a.invalid", "source removal persists")

        // 2. BookReader cover/intro/kind/lastChapter/wordCount extraction
        let sourceA = reloaded.sources[0]
        let reader = BookReader(source: sourceA, fetch: { request in
            let html: String
            switch request.url!.path {
            case "/s":
                html = "<div class=b><img src='/c1.jpg'><a href='/book'>凡人修仙传</a><span class=au>忘语</span><p class=desc>搜索简介</p><span class=tag>仙侠</span><span class=last>第100章</span><span class=wc>300万字</span></div>"
            case "/book":
                html = "<h1>凡人修仙传</h1><span class=au>忘语</span><img class=cover src='/c2.jpg'><div class=full-desc>完整详情简介</div><span class=cat>玄幻仙侠</span><span class=words>320万字</span><a class=toc href='/toc'>目录</a>"
            case "/toc":
                html = "<ul><li><a href='/c/1'>第一章 七玄门</a></li><li><a href='/c/2'>第二章 墨大夫</a></li></ul>"
            default:
                html = "<div id=body>正文内容 \(request.url!.path)</div>"
            }
            return ReaderPage(html: html, url: request.url!)
        })
        let found = try await reader.search("凡人")
        try check(found.count == 1, "metadata search count")
        try check(found[0].coverURL?.absoluteString == "https://src-a.invalid/c1.jpg", "search cover URL resolved")
        try check(found[0].intro == "搜索简介" && found[0].kind == "仙侠" && found[0].lastChapter == "第100章" && found[0].wordCount == "300万字", "search optional metadata")

        let details = try await reader.details(found[0])
        try check(details.coverURL?.absoluteString == "https://src-a.invalid/c2.jpg", "detail cover overrides search cover")
        try check(details.intro == "完整详情简介" && details.kind == "玄幻仙侠" && details.wordCount == "320万字", "detail metadata overrides search metadata")
        try check(details.chapters.count == 2, "chapters extracted")

        // 3. BookshelfStore persistence, progress, chapter matching & source switch
        let shelfFile = tempDir.appendingPathComponent("bookshelf.json")
        let shelf = BookshelfStore(file: shelfFile)
        try shelf.load()
        let saved = SavedBook(book: found[0], source: sourceA, chapters: details.chapters, currentIndex: 0)
        try shelf.addOrUpdate(saved)
        try shelf.updateProgress(id: saved.id, chapterIndex: 1, chapterTitle: "第二章 墨大夫", pageIndex: 3, charOffset: 820)

        let shelf2 = BookshelfStore(file: shelfFile)
        try shelf2.load()
        try check(shelf2.books.count == 1 && shelf2.books[0].currentChapterIndex == 1 && shelf2.books[0].currentChapterTitle == "第二章 墨大夫"
                  && shelf2.books[0].currentPageIndex == 3 && shelf2.books[0].currentCharOffset == 820, "bookshelf chapter and page progress persists")
        let restoredChapters = shelf2.books[0].toReaderChapters()
        try check(restoredChapters.count == 2 && restoredChapters[0].title == "第一章 七玄门", "saved chapters restore to ReaderChapter")

        // LastReadingSessionStore save/reload/clear
        let sessionStore = LastReadingSessionStore(file: tempDir.appendingPathComponent("last-reading.json"))
        sessionStore.save(shelf2.books[0])
        let resumed = sessionStore.load()
        try check(resumed?.id == saved.id && resumed?.currentChapterIndex == 1 && resumed?.currentPageIndex == 3 && resumed?.currentCharOffset == 820, "last reading session restores exact page")
        sessionStore.clear()
        try check(sessionStore.load() == nil, "last reading session clears on explicit exit")

        let matchedIdx = BookshelfStore.matchChapterIndex(oldTitle: "第二章 墨大夫", oldIndex: 0, in: details.chapters)
        try check(matchedIdx == 1, "source-switch chapter matching by title")

        // 4. ChapterCache disk & memory read/write/remove/clear
        let cache = ChapterCache(directory: tempDir.appendingPathComponent("cache", isDirectory: true))
        cache.write("缓存的正文内容", sourceURL: sourceA.sourceURL, chapterID: details.chapters[0].id)
        try check(cache.read(sourceURL: sourceA.sourceURL, chapterID: details.chapters[0].id) == "缓存的正文内容", "chapter cache round-trip")
        try check(cache.contains(sourceURL: sourceA.sourceURL, chapterID: details.chapters[0].id), "cache contains written chapter")
        try check(!cache.contains(sourceURL: sourceA.sourceURL, chapterID: details.chapters[1].id), "cache does not contain uncached chapter")
        try check(cache.cachedCount(sourceURL: sourceA.sourceURL, chapterIDs: details.chapters.map(\.id)) == 1, "cachedCount counts only cached chapters")
        try check(cache.cachedChapterIDs(sourceURL: sourceA.sourceURL, chapterIDs: details.chapters.map(\.id)) == [details.chapters[0].id], "cachedChapterIDs returns cached subset")
        try check(cache.totalSizeBytes() > 0, "totalSizeBytes reflects cached file size")

        let cache2 = ChapterCache(directory: tempDir.appendingPathComponent("cache", isDirectory: true))
        try check(cache2.read(sourceURL: sourceA.sourceURL, chapterID: details.chapters[0].id) == "缓存的正文内容", "chapter cache survives restart")
        try check(cache2.contains(sourceURL: sourceA.sourceURL, chapterID: details.chapters[0].id), "cache2 contains survives memory reset")
        cache2.removeBook(sourceURL: sourceA.sourceURL, chapterIDs: [details.chapters[0].id])
        try check(!cache2.contains(sourceURL: sourceA.sourceURL, chapterID: details.chapters[0].id), "removeBook deletes cached chapters for one book")
        cache2.write("再次写入", sourceURL: sourceA.sourceURL, chapterID: details.chapters[1].id)
        cache2.clearAll()
        try check(cache2.read(sourceURL: sourceA.sourceURL, chapterID: details.chapters[1].id) == nil, "chapter cache cleared")
        try check(cache2.totalSizeBytes() == 0, "totalSizeBytes is 0 after clearAll")

        print("PASS SourceLibrary management, book metadata extraction, BookshelfStore persistence and ChapterCache")
    }
}
