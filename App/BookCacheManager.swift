import Foundation
import SwiftUI

struct BookCacheProgress: Equatable {
    let bookID: String
    let title: String
    var completed: Int
    var failed: Int
    let total: Int
    let isAuto: Bool

    var summary: String {
        "缓存中 \(completed)/\(total)"
    }
}

@MainActor
final class BookCacheManager: ObservableObject {
    @Published private(set) var activeTasks: [String: BookCacheProgress] = [:]
    @Published private(set) var cacheRevision: Int = 0

    private var runningTasks: [String: Task<Void, Never>] = [:]
    private var shelfBatchTask: Task<Void, Never>?
    private var shelfBatchIsAuto = true

    func bumpRevision() {
        cacheRevision &+= 1
    }

    func isCaching(bookID: String) -> Bool {
        activeTasks[bookID] != nil
    }

    func progress(for bookID: String) -> BookCacheProgress? {
        activeTasks[bookID]
    }

    func cancel(bookID: String) {
        runningTasks[bookID]?.cancel()
        runningTasks.removeValue(forKey: bookID)
        activeTasks.removeValue(forKey: bookID)
    }

    func cancelAll() {
        shelfBatchTask?.cancel()
        shelfBatchTask = nil
        for (_, task) in runningTasks {
            task.cancel()
        }
        runningTasks.removeAll()
        activeTasks.removeAll()
    }

    func startCaching(
        bookID: String,
        title: String,
        source: SourceRecord,
        chapters: [ReaderChapter],
        startIndex: Int,
        count: Int?,
        isAuto: Bool,
        readerFactory: @escaping () -> BookReader,
        cache: ChapterCache
    ) {
        if let count, count <= 0 { return }
        let readable = chapters.filter { !$0.isVolume }
        guard !readable.isEmpty else { return }

        let safeStart = min(max(0, startIndex), readable.count - 1)
        let endIndex = count.map { min(readable.count, safeStart + $0) } ?? readable.count
        guard safeStart < endIndex else { return }

        let targetSlice = readable[safeStart..<endIndex]
        let sourceURL = source.sourceURL
        let missing = targetSlice.filter { !cache.contains(sourceURL: sourceURL, chapterID: $0.id) }
        guard !missing.isEmpty else { return }

        if isAuto, let existing = activeTasks[bookID], !existing.isAuto {
            return
        }

        runningTasks[bookID]?.cancel()
        activeTasks[bookID] = BookCacheProgress(
            bookID: bookID,
            title: title,
            completed: 0,
            failed: 0,
            total: missing.count,
            isAuto: isAuto
        )

        let task = Task(priority: .utility) { [weak self] in
            let reader = readerFactory()
            await self?.runCacheLoop(
                bookID: bookID,
                sourceURL: sourceURL,
                missing: Array(missing),
                reader: reader,
                cache: cache
            )
            await MainActor.run {
                self?.activeTasks.removeValue(forKey: bookID)
                self?.runningTasks.removeValue(forKey: bookID)
                self?.bumpRevision()
            }
        }
        runningTasks[bookID] = task
    }

    func startShelfBatch(books: [SavedBook], state: AppState, countPerBook: Int?, isAuto: Bool) {
        if let countPerBook, countPerBook <= 0 { return }
        guard !books.isEmpty else { return }
        if isAuto, shelfBatchTask != nil, !shelfBatchIsAuto {
            return
        }

        shelfBatchTask?.cancel()
        shelfBatchIsAuto = isAuto

        shelfBatchTask = Task(priority: .utility) { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.shelfBatchTask = nil
                }
            }
            guard let cache = state.chapterCacheInstance else { return }

            for saved in books {
                if Task.isCancelled { break }
                guard let source = state.source(forURL: saved.sourceURL) else { continue }
                if isAuto, let existing = self?.activeTasks[saved.id], !existing.isAuto {
                    continue
                }

                let cookies = state.cookieStorage(for: saved.sourceURL)
                var chapters = saved.toReaderChapters(cookies: cookies)
                let reader = state.reader(for: source, interaction: nil)

                if chapters.isEmpty, let readerBook = saved.toReaderBook(cookies: cookies) {
                    if let fetched = try? await reader.chapters(readerBook, refresh: false), !fetched.isEmpty {
                        chapters = fetched
                        state.updateProgress(
                            bookID: saved.id,
                            chapterIndex: saved.currentChapterIndex,
                            chapterTitle: saved.currentChapterTitle,
                            pageIndex: saved.currentPageIndex,
                            charOffset: saved.currentCharOffset,
                            chapters: fetched
                        )
                    }
                }
                if Task.isCancelled { break }

                let readable = chapters.filter { !$0.isVolume }
                guard !readable.isEmpty else { continue }

                let safeStart = min(max(0, saved.currentChapterIndex), readable.count - 1)
                let endIndex = countPerBook.map { min(readable.count, safeStart + $0) } ?? readable.count
                guard safeStart < endIndex else { continue }

                let missing = readable[safeStart..<endIndex].filter {
                    !cache.contains(sourceURL: source.sourceURL, chapterID: $0.id)
                }
                guard !missing.isEmpty else { continue }

                await MainActor.run {
                    self?.activeTasks[saved.id] = BookCacheProgress(
                        bookID: saved.id,
                        title: saved.title,
                        completed: 0,
                        failed: 0,
                        total: missing.count,
                        isAuto: isAuto
                    )
                }

                await self?.runCacheLoop(
                    bookID: saved.id,
                    sourceURL: source.sourceURL,
                    missing: Array(missing),
                    reader: reader,
                    cache: cache
                )

                await MainActor.run {
                    self?.activeTasks.removeValue(forKey: saved.id)
                    self?.bumpRevision()
                }
            }
        }
    }

    private func runCacheLoop(
        bookID: String,
        sourceURL: String,
        missing: [ReaderChapter],
        reader: BookReader,
        cache: ChapterCache
    ) async {
        let total = missing.count
        var completed = 0
        var failed = 0
        var consecutiveFailures = 0

        for chapter in missing {
            if Task.isCancelled { break }
            if cache.contains(sourceURL: sourceURL, chapterID: chapter.id) {
                completed += 1
                consecutiveFailures = 0
                activeTasks[bookID]?.completed = completed
                continue
            }

            do {
                let text = try await reader.content(chapter)
                if Task.isCancelled { break }
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    cache.write(text, sourceURL: sourceURL, chapterID: chapter.id)
                }
                completed += 1
                consecutiveFailures = 0
                activeTasks[bookID]?.completed = completed
                if total <= 20 || completed % 3 == 0 || completed == total {
                    bumpRevision()
                }
            } catch {
                if Task.isCancelled { break }
                failed += 1
                consecutiveFailures += 1
                activeTasks[bookID]?.failed = failed
                if consecutiveFailures >= 5 {
                    break
                }
            }
        }
    }
}
