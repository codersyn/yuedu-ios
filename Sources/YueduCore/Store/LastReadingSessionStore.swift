import Foundation

/// Persists the currently open reading session so relaunching the app resumes the exact last page.
public final class LastReadingSessionStore {
    private let file: URL

    public init(file: URL) { self.file = file }

    public func load() -> SavedBook? {
        guard FileManager.default.fileExists(atPath: file.path),
              let data = try? Data(contentsOf: file),
              data.count <= 16 * 1024 * 1024 else { return nil }
        return try? JSONDecoder().decode(SavedBook.self, from: data)
    }

    public func save(_ book: SavedBook) {
        guard let data = try? JSONEncoder().encode(book), data.count <= 16 * 1024 * 1024 else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: file)
    }
}
