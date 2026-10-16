import Foundation
import CoreFoundation

extension ReaderTests {
    static func jsonPathReference() throws {
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Tests/ReaderTests")
        let rows = try ["JSONPathReferenceCases.json", "JSONPathDottedReferenceCases.json", "JSONPathRelativeReferenceCases.json"].flatMap { name in
            try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent(name))) as! [[String: Any]]
        }
        for row in rows {
            let text = row["documentJSON"] as! String, path = row["path"] as! String
            let value = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .mutableContainers)
            let order = try JSONMapOrder(text: text, value: value)
            switch Result(catching: { try JSONPath.query(path, in: value, order: order) }) {
            case .success(let actual):
                if let expected = row["values"] {
                    try check(jsonReferenceEqual(actual, expected), "original JSONPath output: " + path)
                    let strings = try JSONPathText.strings(actual, steps: JSONPath.parse(path), order: order)
                    try check(strings == row["strings"] as? [String], "original JSONPath string list: " + path)
                    try check(strings.joined(separator: "\n") == row["string"] as? String, "original JSONPath string: " + path)
                    // Each original operation reads a fresh document; append must
                    // not mutate input for the following independent assertion.
                    let base = URL(string: "https://fixture.invalid/")!
                    try check(ReaderRules.string(path, in: ReaderRules.document(text, base: base), context: RuleContext()) == row["string"] as? String,
                              "original text through production extraction: " + path)
                    try check(ReaderRules.strings(path, in: ReaderRules.document(text, base: base), context: RuleContext()) == row["strings"] as? [String],
                              "original string list through production extraction: " + path)
                    let elements = try ReaderRules.nodes(path, in: ReaderRules.document(text, base: base), context: RuleContext()).map { node -> Any in
                        guard case .json(let value, _, _) = node else { throw NSError(domain: "original JSON node became HTML", code: 1) }
                        return value
                    }
                    try check(jsonReferenceEqual(elements, row["elements"]!), "original getList through production extraction: " + path)
                } else {
                    try check(row["error"] as? String == "PathNotFoundException" && actual.isEmpty,
                              "original JSONPath failure became a value: " + path)
                }
            case .failure(let error):
                try check(row["error"] != nil, "valid original JSONPath failed: " + path + " " + error.localizedDescription)
                if row["error"] as? String == "InvalidPathException" {
                    try check(ReaderFailure.classify(error) == .configuration, "invalid original path is a source rule error: " + path)
                }
            }
        }
        let array = NSMutableArray(array: [1, 2])
        let root = NSMutableDictionary(dictionary: ["values": array])
        do { _ = try JSONPath.query("$.values.append($.values)", in: root); throw NSError(domain: "cyclic append accepted", code: 1) }
        catch ReaderError.unsupported { try check(array.count == 2, "cyclic append fails before mutation") }
        do { _ = try JSONPath.parse(String(repeating: "$.length(", count: 40) + "$" + String(repeating: ")", count: 40)); throw NSError(domain: "unbounded function parsing", code: 1) }
        catch ReaderError.unsupported { }
        let absent = try ReaderRules.document(#"{"items":[]}"#, base: URL(string: "https://fixture.invalid/")!)
        try check(ReaderRules.string("$.items.length()", in: absent, context: RuleContext()) == "0", "empty array length enters real rule extraction")
        let lists = try ReaderRules.document(#"{"empty":[],"first":["甲"],"second":["乙","丙"],"groups":[{"value":[1]},{"value":[2]}]}"#,
                                             base: URL(string: "https://fixture.invalid/")!)
        try check(ReaderRules.string("$.empty&&$.first", in: lists, context: RuleContext()) == "甲", "original string combination skips empty branches")
        try check(ReaderRules.strings("$.empty%%$.first%%$.second", in: lists, context: RuleContext()) == ["甲", "乙"],
                  "original interleave stops at first nonempty list length")
        let interleaved = try ReaderRules.nodes("$.first%%$.second", in: lists, context: RuleContext())
        try check(interleaved.count == 2, "getList interleave uses original first list length")
        let initialized = try ReaderRules.initialized("$..value", in: lists, context: RuleContext())
        try check(ReaderRules.string("$[1][0]", in: initialized, context: RuleContext()) == "2", "getObject initialization retains entire indefinite result")
        print("PASS \(rows.count) original JSONPath oracle cases, ordered/colliding maps, functions, nested filters and bounded mutation")
    }
    private static func jsonReferenceEqual(_ lhs: Any, _ rhs: Any) -> Bool {
        if let set = lhs as? JSONPathKeySet { return jsonReferenceEqual(set.values, rhs) }
        if lhs is NSNull || rhs is NSNull { return lhs is NSNull && rhs is NSNull }
        if let left = lhs as? NSNumber, let right = rhs as? NSNumber {
            let a = CFGetTypeID(left) == CFBooleanGetTypeID(), b = CFGetTypeID(right) == CFBooleanGetTypeID()
            if a || b { return a && b && left.boolValue == right.boolValue }
            return left.decimalValue == right.decimalValue
        }
        if let left = lhs as? String, let right = rhs as? String { return left == right }
        if let left = lhs as? [Any], let right = rhs as? [Any] {
            return left.count == right.count && zip(left, right).allSatisfy { jsonReferenceEqual($0, $1) }
        }
        if let left = lhs as? [String: Any], let right = rhs as? [String: Any] {
            return left.keys.sorted() == right.keys.sorted() && left.allSatisfy { key, value in
                right[key].map { jsonReferenceEqual(value, $0) } ?? false
            }
        }
        return false
    }
    static func jsonPathFlow() async throws {
        let base = URL(string: "https://fixture.invalid/")!
        let fields: [String: Any] = [
            "bookSourceUrl": base.absoluteString, "bookSourceName": "函数原语义完整阅读",
            "searchUrl": "/search", "ruleSearch": ["bookList": "$.items[?(@.tags.length() > 0)]",
                "name": "$.names.concat()", "author": "$.authors.first()", "bookUrl": "$.urls.index(0)"],
            "ruleBookInfo": ["name": "$.names.concat()", "author": "$.authors.first()", "tocUrl": "$.urls.last()"],
            "ruleToc": ["chapterList": "$.chapters.append()", "chapterName": "$.names.concat()", "chapterUrl": "$.url"],
            "ruleContent": ["content": "$.parts.concat()"]
        ]
        func record(_ fields: [String: Any]) throws -> SourceRecord {
            try SourcePack.decode(JSONSerialization.data(withJSONObject: fields)).sources[0]
        }
        func page(_ request: URLRequest) throws -> ReaderPage {
            let value: [String: Any]
            switch request.url!.path {
            case "/search": value = ["items": [
                ["tags": [], "names": ["错误"], "urls": ["/wrong"]],
                ["tags": ["可读"], "names": ["目标", "书"], "authors": ["作者"], "urls": ["/detail"]]]]
            case "/detail": value = ["names": ["目标", "书"], "authors": ["作者"], "urls": ["/toc"]]
            case "/toc": value = ["chapters": [
                ["names": ["第一", "章"], "url": "/one"], ["names": ["第二", "章"], "url": "/two"]]]
            default: value = ["parts": [String(repeating: request.url!.path == "/one" ? "甲正文" : "乙正文", count: 50)]]
            }
            return ReaderPage(html: String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self), url: request.url!)
        }
        let source = try record(fields)
        let report = await SourceValidator.check(source, keyword: "目标书", fetch: { try page($0) })
        try check(report.outcome == .samplePassed && report.bookName == "目标书", "original function-backed production identity and two chapters")
        try check(!report.issues.contains { $0.kind == .unsupported }, "implemented function rules no longer report false compatibility gaps")
        var invalid = fields; invalid["ruleContent"] = ["content": "$.parts.notAnOriginalFunction()"]
        let badRule = await SourceValidator.check(try record(invalid), keyword: "目标书", fetch: { try page($0) })
        try check(badRule.outcome == .configuration && badRule.stage == "正文第 1 章", "nonexistent original function is a rule error at the actual stage")
        let wrongResponse = await SourceValidator.check(source, keyword: "目标书", fetch: { request in
            if request.url!.path == "/one" { return ReaderPage(html: #"{"parts":null}"#, url: request.url!) }
            return try page(request)
        })
        try check(wrongResponse.outcome == .uncertain && wrongResponse.stage == "正文第 1 章", "unexpected response does not falsely prove invalid rules or a dead source")
        print("PASS original function-backed production reading and separate rule/response failure attribution")
    }
}
