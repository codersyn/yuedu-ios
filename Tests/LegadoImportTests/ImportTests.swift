import Foundation
import LegadoImport

private var failures = 0

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T,
                                         file: StaticString = #filePath, line: UInt = #line) {
    if actual != expected {
        failures += 1
        print("FAIL \(file):\(line): \(actual) != \(expected)")
    }
}

private func expectError<T>(_ operation: @autoclosure () throws -> T,
                                     _ context: String = "",
                                     file: StaticString = #filePath, line: UInt = #line,
                                     check: (Error) -> Void = { _ in }) {
    do {
        _ = try operation()
        failures += 1
        print("FAIL \(file):\(line): expected error \(context)")
    } catch { check(error) }
}

private func requireValue<T>(_ value: T?) throws -> T {
    guard let value else { throw SourceImportError.invalidJSON }
    return value
}

@main
struct ImportTests {
    static func main() {
        let suite = ImportTests()
        let checks: [(String, () throws -> Void)] = [
            ("direct and deep links", suite.testDirectAndSiteDeepLinks),
            ("nested encoding", suite.testEncodedNestedURLIsDecodedExactlyOnce),
            ("invalid links", suite.testRejectsOtherImportsAndUnsafeTransport),
            ("catalog selection", suite.testCatalogSelectsOnlyBookSourcesAndDecodesHTML),
            ("partial import", suite.testMalformedEntriesDoNotDiscardValidSources),
            ("lossless duplicate handling", suite.testLastDuplicateWinsAndUnknownFieldsSurvive),
            ("JSON root formats", suite.testSupportedRootsAndEmptyArray),
            ("original rate scalars", suite.testOriginalRateScalars),
            ("size limit", suite.testRejectsOversizedPayload)
        ]
        for (name, check) in checks {
            let before = failures
            do { try check() }
            catch { failures += 1; print("FAIL \(name): \(error)") }
            if before == failures { print("PASS \(name)") }
        }
        print("\(checks.count) checks, \(failures) failures")
        if failures > 0 { exit(1) }
    }
    func testDirectAndSiteDeepLinks() throws {
        let raw = "https://legado.aoaostar.com/sources/b778fe6b.json"
        expectEqual(try SourceLink.resolve(" \(raw)\n").absoluteString, raw)
        expectEqual(try SourceLink.resolve("legado://import/bookSource?src=\(raw)").absoluteString, raw)
    }
    func testOriginalRateScalars() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/Fixtures/SourceRateScalarCases.json"))
        let cases = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        for (index, fixture) in cases.enumerated() {
            let raw = fixture["raw"] as! String
            let expected = fixture["expected"] as? String
            let key = index % 5 == 0 ? "concurrent\\u0052ate" : "concurrentRate"
            let item = "{\"future\":{\"concurrentRate\":123},\"bookSourceUrl\":\"https://scalar.invalid\",\"bookSourceName\":\"自产参数\",\"\(key)\":\(raw)}"
            let json = index % 3 == 0 ? item : index % 3 == 1 ? "[\(item)]" : "{\"bookSo\\u0075rces\":[\(item)]}"
            let record = try SourcePack.decode(Data(json.utf8)).sources[0]
            expectEqual(try record.concurrentRateValue(), expected)
            let restored = try SourcePack.decode(record.encoded()).sources[0]
            expectEqual(try restored.concurrentRateValue(), expected)
            expectEqual((restored.fields["future"] as? [String: Int])?["concurrentRate"], 123)
            if raw == "1000.0" { expectEqual(record.fields["concurrentRate"] as? Double, 1000) }
        }
        let duplicate = #"[{"bookSourceUrl":"one","bookSourceName":"first","concurrentRate":1000.0},null,{"bookSourceUrl":"one","bookSourceName":"last","concurrentRate":1e0}]"#
        let pack = try SourcePack.decode(Data(duplicate.utf8))
        expectEqual(pack.duplicateCount, 1); expectEqual(pack.rejected.map(\.position), [2])
        expectEqual(try pack.sources[0].concurrentRateValue(), "1e0")
        let text = #"{"bookSourceUrl":"encoded","bookSourceName":"编码","concurrentRate":-0.0}"#
        for encoding in [String.Encoding.utf8, .utf16, .utf16BigEndian, .utf16LittleEndian, .utf32, .utf32BigEndian, .utf32LittleEndian] {
            let source = try SourcePack.decode(text.data(using: encoding)!).sources[0]
            expectEqual(try source.concurrentRateValue(), "-0.0")
            expectEqual(try SourcePack.decode(source.encoded()).sources[0].concurrentRateValue(), "-0.0")
        }
        for invalid in ["01", "+1", ".1", "1e400junk", "[1e400,truu]", "{\"a\":1e400,\"b\":}"] {
            let json = "{\"bookSourceUrl\":\"bad\",\"bookSourceName\":\"坏参数\",\"concurrentRate\":\(invalid)}"
            expectError(try SourcePack.decode(Data(json.utf8)), "numeric view must not admit malformed JSON")
        }
        let trailing = #"{"bookSourceUrl":"bad","bookSourceName":"坏参数","concurrentRate":1e400}{}"#
        expectError(try SourcePack.decode(Data(trailing.utf8)), "numeric view must validate the complete document")
    }

    func testEncodedNestedURLIsDecodedExactlyOnce() throws {
        let input = "legado://import/bookSource?src=https%3A%2F%2Fexample.com%2Fs%3Fkey%3Da%2526b%26page%3D2"
        expectEqual(try SourceLink.resolve(input).absoluteString, "https://example.com/s?key=a%26b&page=2")
    }

    func testRejectsOtherImportsAndUnsafeTransport() {
        for input in ["legado://import/rssSource?src=https://example.com/s", "legado://import/theme?src=https://example.com/s", "file:///etc/passwd", "javascript:alert(1)", "https://", "https://user:secret@example.com/s", "legado://import/bookSource?src=file:///tmp/s", "legado://import/bookSource?src=https://example.com/a&src=https://example.com/b"] {
            expectError(try SourceLink.resolve(input), input)
        }
    }

    func testCatalogSelectsOnlyBookSourcesAndDecodesHTML() {
        let html = """
        <li><p>A &amp; B</p><a href="legado://import/bookSource?src=https%3A%2F%2Fexample.com%2Fa%3Fx%3D1%26y%3D2">Import</a></li>
        <a href='legado://import/bookSource?src=https%3A%2F%2Fexample.com%2Fa%3Fx%3D1%26y%3D2'>Duplicate</a>
        <li><p>RSS</p><a href="legado://import/rssSource?src=https://example.com/rss">RSS</a></li>
        <li><p>第二组</p><a href='legado://import/bookSource?src=https://example.com/b&#63;x=1&amp;unused=2'>Import</a></li>
        <a href="https://example.com/other.json">Not a book source declaration</a>
        """
        let entries = SourceCatalog.entries(in: html)
        expectEqual(entries.map(\.name), ["A & B", "第二组"])
        expectEqual(entries.first?.url.absoluteString, "https://example.com/a?x=1&y=2")
        expectEqual(entries.count, 2)
    }

    func testMalformedEntriesDoNotDiscardValidSources() throws {
        let input = #"[{"bookSourceUrl":"a","bookSourceName":"first"},null,{"bookSourceUrl":"b","bookSourceName":" "},{"bookSourceUrl":"c","bookSourceName":"third"}]"#
        let pack = try SourcePack.decode(Data(input.utf8))
        expectEqual(pack.inputCount, 4)
        expectEqual(pack.sources.map(\.sourceURL), ["a", "c"])
        expectEqual(pack.rejected.map(\.position), [2, 3])
    }

    func testLastDuplicateWinsAndUnknownFieldsSurvive() throws {
        let input = #"[{"bookSourceUrl":"id","bookSourceName":"old"},{"bookSourceUrl":"id","bookSourceName":"new","futureFlag":true,"bookSourceType":3,"ruleContent":{"content":"<js>java.get('x')</js>"},"futureNumber":9007199254740993}]"#
        let pack = try SourcePack.decode(Data(input.utf8))
        expectEqual(pack.duplicateCount, 1)
        expectEqual(pack.sources.count, 1)
        let record = try requireValue(pack.sources.first)
        expectEqual(record.name, "new")
        let roundTrip = try SourcePack.decode(record.encoded())
        expectEqual(roundTrip.sources[0].fields["futureFlag"] as? Bool, true)
        expectEqual(roundTrip.sources[0].fields["futureNumber"] as? Int64, 9007199254740993)
        expectEqual((roundTrip.sources[0].fields["ruleContent"] as? [String: String])?["content"], "<js>java.get('x')</js>")
    }

    func testSupportedRootsAndEmptyArray() throws {
        let single = #"{"bookSourceUrl":"a","bookSourceName":"A"}"#
        for json in [single, "[\(single)]", "{\"bookSources\":[\(single)]}"] {
            expectEqual(try SourcePack.decode(Data(json.utf8)).sources.count, 1)
        }
        expectEqual(try SourcePack.decode(Data("[]".utf8)).inputCount, 0)
        for invalid in ["{}", "123", "null", "{\"bookSources\":false}", "<html>error</html>"] {
            expectError(try SourcePack.decode(Data(invalid.utf8)))
        }
    }

    func testRejectsOversizedPayload() {
        expectError(try SourcePack.decode(Data(repeating: 32, count: SourcePack.maximumBytes + 1))) {
            expectEqual($0.localizedDescription, SourceImportError.tooLarge.localizedDescription)
        }
    }
}
