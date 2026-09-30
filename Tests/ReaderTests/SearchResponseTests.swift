import Foundation
import SwiftSoup

extension ReaderTests {
    static func searchResponses() async throws {
        let base = URL(string: "https://fixture.invalid")!
        var fields: [String: Any] = ["bookSourceName":"响应回归", "bookSourceUrl":base.absoluteString,
            "searchUrl":"/search?q={{key}}", "ruleSearch":["bookList":"$..book_data[0]&&$.data[*]", "name":"$.name", "bookUrl":"$.url"]]
        func reader(_ body: String) throws -> BookReader {
            let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
            return BookReader(source: source) { ReaderPage(html: body, url: $0.url!) }
        }
        for body in [#"{"code":100103,"message":"PARAM_INVALID","data":null}"#,
                     #"{"success":false,"message":"token=SECRET fixture"}"#,
                     #"{"code":403,"message":"FORBIDDEN","data":[]}"#] {
            do { _ = try await reader(body).search("测试"); throw NSError(domain:"API failure became empty search",code:1) }
            catch let error as SearchResponseError {
                guard case .api = error else { throw error }
                try check(!error.localizedDescription.contains("SECRET"), "response does not leak server text")
            }
        }
        do { _ = try await reader(#"{"code":0,"data":[]}"#).search("测试"); throw NSError(domain:"missing combination branch became empty results",code:1) }
        catch SearchResponseError.unmatched { }
        fields["ruleSearch"] = ["bookList":"$.data[*]", "name":"$.name", "bookUrl":"$.url"]
        let empty = try await reader(#"{"code":0,"data":[]}"#).search("测试")
        try check(empty.isEmpty, "explicit empty collection")
        for body in [#"{"code":0,"data":null}"#, #"{"code":0,"results":[]}"#, #"{"data":{}}"#] {
            do { _ = try await reader(body).search("测试"); throw NSError(domain:"missing schema became no results",code:1) }
            catch SearchResponseError.unmatched { }
        }
        let success = try await reader(#"{"code":1,"message":"SUCCESS","data":[{"name":"正常书籍","url":"/book"}]}"#).search("测试")
        try check(success.count == 1, "nonzero success code with books")
        let convention = try await reader(#"{"code":1,"message":"SUCCESS","data":[]}"#).search("测试")
        try check(convention.isEmpty, "nonzero code alone is not failure")
        try check(SearchResponse.apiFailure(["code":true,"message":"SUCCESS"]) == nil, "boolean is not a numeric error code")
        try check(try JSONPath.selectsEmptyArray("$.data.items[*]", in: ["data":["items":[]]]) , "nested empty list")
        try check(try !JSONPath.selectsEmptyArray("$.data.missing[*]", in: ["data":["items":[]]]), "missing collection differs from empty")
        fields["ruleSearch"] = ["bookList":".book", "name":"a@text", "bookUrl":"a@href"]
        do { _ = try await reader("<html><form id='challenge-form'></form></html>").search("测试"); throw NSError(domain:"challenge hidden",code:1) }
        catch SearchResponseError.challenge { }
        do { _ = try await reader("<html><p>Unknown page</p></html>").search("测试"); throw NSError(domain:"HTML mismatch hidden",code:1) }
        catch SearchResponseError.unmatched { }
        let withChallengeLink = try await reader("<form id='challenge-form'></form><div class='book'><a href='/book'>正常</a></div>").search("测试")
        try check(withChallengeLink.count == 1, "populated search takes precedence over diagnostic markers")
        let source = try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        let rejected = BookReader(source:source) { _ in throw SourceDownloadError.status(403) }
        do { _ = try await rejected.search("测试"); throw NSError(domain:"HTTP failure hidden",code:1) }
        catch SourceDownloadError.status(403) { }
        print("PASS search API failures, real empty arrays, schema mismatch, challenge and HTTP errors")
    }
}
