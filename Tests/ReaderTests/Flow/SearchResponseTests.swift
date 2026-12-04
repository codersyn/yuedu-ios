import Foundation
import SwiftSoup
import LegadoImport
@testable import LegadoReader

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

        // Same init/put and directory shape as the failing public Fanqie source.
        let flowFields: [String: Any] = ["bookSourceName":"详情响应夹具", "bookSourceUrl":base.absoluteString,
            "searchUrl":"/search?q={{key}}",
            "ruleSearch":["bookList":"$.data.ret_data.*", "name":"title@put:{book_id:book_id}",
                          "author":"author", "bookUrl":"/detail?book_id=@get:{book_id}"],
            "ruleBookInfo":["init":"$.data.book_info@put:{list:$.data.item_list}", "name":"book_name", "author":"author",
                            "tocUrl":"@js:'/directory?item_ids='+java.get('list').split('\\n').join('%2C')"],
            "ruleToc":["chapterList":"$.data", "chapterName":"$.title", "chapterUrl":"/read?item_id={$.item_id}"],
            "ruleContent":["content":"$..content"]]
        let flowSource = try SourcePack.decode(JSONSerialization.data(withJSONObject: flowFields)).sources[0]
        func flowReader(detail: String) throws -> BookReader {
            BookReader(source: flowSource, stateStore: try ScriptStateStore(fileURL: nil), fetch: { request in
                let url = request.url!
                let body: String
                switch url.path {
                case "/search": body = #"{"data":{"ret_data":[{"title":"夹具书籍","author":"夹具作者","book_id":"7"}]}}"#
                case "/detail":
                    try check(URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first?.value == "7", "search put retains book identity")
                    body = detail
                case "/directory":
                    try check(URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first?.value == "a,b", "init put retains root item list")
                    body = #"{"data":[{"title":"第一章","item_id":"a"},{"title":"第二章","item_id":"b"}]}"#
                default:
                    let id = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first?.value ?? ""
                    body = String(decoding:try JSONSerialization.data(withJSONObject:["data":["content":String(repeating:id + "夹具正文。",count:30)]]),as:UTF8.self)
                }
                return ReaderPage(html:body,url:url)
            })
        }
        let normal = try flowReader(detail: #"{"data":{"book_info":{"book_name":"夹具书籍","author":"夹具作者"},"item_list":["a","b"]}}"#)
        let books = try await normal.search("夹具")
        try check(books.count == 1, "Fanqie shape finds book")
        let details = try await normal.details(books[0])
        try check(details.name == books[0].title && details.author == books[0].author && details.chapters.count == 2, "combined JSON init and put selects matching details and catalog")
        let first = try await normal.content(details.chapters[0])
        let second = try await normal.content(details.chapters[1])
        try check(first.count >= 100 && second.count >= 100 && first != second, "JSON details flow reads two distinct chapters")
        for invalidDetail in ["", " \n\t", "<html><p>Unexpected response</p></html>"] {
            let invalid = try flowReader(detail:invalidDetail)
            do {
                _ = try await invalid.details(books[0])
                throw NSError(domain:"non-JSON detail accepted",code:1)
            } catch let error as ReaderError {
                guard case .rule("ruleBookInfo.init", let underlying) = error,
                      underlying is ReaderResponseError else { throw error }
                try check(ReaderFailure.classify(error) == .response && !error.localizedDescription.contains("暂不支持"), "empty/HTML response is not missing JSON compatibility")
            }
        }
        let html = try HTMLRules.document("<p>Unexpected response</p>",base:base)
        for rule in ["$.data", "@Json:$.data", "$[0]"] {
            do { _ = try HTMLRules.nodes(rule,in:html); throw NSError(domain:"JSON list executed as HTML",code:1) }
            catch ReaderResponseError.expectedJSON { }
            do { _ = try HTMLRules.strings(rule,in:html,context:RuleContext()); throw NSError(domain:"JSON strings executed as HTML",code:1) }
            catch ReaderResponseError.expectedJSON { }
        }
        do { _ = try HTMLRules.string("$[broken]",in:html); throw NSError(domain:"invalid JSON grammar accepted",code:1) }
        catch ReaderError.configuration { }
        print("PASS actual JSON init/put reading flow and non-JSON response classification")
    }
}
