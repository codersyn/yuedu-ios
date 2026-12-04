import Foundation
import CoreFoundation
import SwiftSoup

enum SearchResponseError: Error, LocalizedError {
    case api(code: Int?, invalidParameters: Bool)
    case challenge
    case unmatched

    var errorDescription: String? {
        switch self {
        case .api(let code, let invalidParameters):
            let reason = invalidParameters ? "书源接口拒绝了搜索参数" : "书源接口报告请求失败"
            let suffix = code.map { "（错误码 \($0)）" } ?? ""
            return "\(reason)\(suffix)。这不是没有搜索结果，请检查书源接口和请求配置。"
        case .challenge: return "网站返回了访问验证页面，尚未取得书籍数据。可打开网页登录／验证后重试。"
        case .unmatched: return "搜索规则未匹配到书籍，无法确认是否为空结果。可能是响应格式变化、访问限制或规则不兼容。"
        }
    }
}

enum SearchResponse {
    static func checkEmptyContent(_ node: RuleNode) throws {
        switch node {
        case .page(let text, let base): return try checkEmptyContent(ReaderRules.document(text, base: base))
        case .html(let root):
            if try !root.select("script[src*='/cdn-cgi/challenge-platform/'], #cf-challenge-running, #challenge-form").isEmpty() {
                throw SearchResponseError.challenge
            }
            if try root.select("title").text() == "出错了", try root.text().contains("章节内容当前不可用") {
                throw ReaderResponseError.chapterUnavailable
            }
        case .json(let value, _, _): if let error = apiFailure(value) { throw error }
        case .captures: break
        }
    }

    // Only inspect an empty extraction: book records may legitimately have code/message fields.
    static func checkEmpty(_ node: RuleNode, rule: String) throws {
        switch node {
        case .page(let text, let base): return try checkEmpty(ReaderRules.document(text, base: base), rule: rule)
        case .captures: throw SearchResponseError.unmatched
        case .json(let value, _, _):
            if let error = apiFailure(value) { throw error }
            if try hasEmptyArray(rule, value: value) { return }
        case .html(let root):
            if try !root.select("script[src*='/cdn-cgi/challenge-platform/'], #cf-challenge-running, #challenge-form").isEmpty() {
                throw SearchResponseError.challenge
            }
        }
        throw SearchResponseError.unmatched
    }

    static func apiFailure(_ value: Any) -> SearchResponseError? {
        guard let object = value as? [String: Any] else { return nil }
        // A payload with useful data must not be classified from a conventional field name alone.
        if let data = object["data"], !(data is NSNull) {
            if let array = data as? [Any] { if !array.isEmpty { return nil } }
            else if let map = data as? [String: Any] { if !map.isEmpty { return nil } }
            else { return nil }
        }
        let message = ((object["message"] ?? object["msg"]) as? String ?? "").uppercased()
        let invalid = message == "PARAM_INVALID" || message == "INVALID_PARAMS" || message == "INVALID_PARAMETER"
        let codeValue = object["code"] ?? object["status_code"] ?? object["errcode"]
        let code: Int?
        if let number = codeValue as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
           number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
           abs(number.doubleValue) <= 2147483647 { code = number.intValue }
        else if let text = codeValue as? String, text.count <= 11 { code = Int(text) }
        else { code = nil }
        let failedFlag = (object["success"] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() && !$0.boolValue } ?? false
        // Codes vary by site (e.g. 1 can mean success). Require an explicit failure signal.
        let failedMessage = invalid || ["ERROR", "FAIL", "FAILED", "FORBIDDEN", "UNAUTHORIZED", "ACCESS_DENIED"].contains(message)
        if failedFlag || (failedMessage && code != 0 && code != 200) {
            return .api(code: code, invalidParameters: invalid)
        }
        return nil
    }

    private static func hasEmptyArray(_ rule: String, value: Any) throws -> Bool {
        if RuleSyntax.firstScript(rule) != nil { return false }
        for op in ["||", "&&", "%%"] {
            let parts = RuleSyntax.split(rule, by: op)
            if parts.count > 1 {
                // Every branch must have an observed empty collection. A missing branch
                // can be a schema/rule mismatch even when another branch is empty.
                var evaluated = false
                for part in parts {
                    do {
                        if try !hasEmptyArray(part, value: value) { return false }
                        evaluated = true
                    } catch let error as ReaderError {
                        if op == "||", case .configuration = error { continue }
                        throw error
                    }
                }
                return evaluated
            }
        }
        return try JSONPath.selectsEmptyArray(rule, in: value)
    }
}
