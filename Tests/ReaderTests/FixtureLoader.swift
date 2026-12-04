import Foundation

func readerFixturesDirectory() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures", isDirectory: true)
}

func readerFixtureURL(_ name: String) -> URL {
    readerFixturesDirectory().appendingPathComponent(name)
}
