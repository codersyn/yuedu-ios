import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

public struct SourceCompatibilityIssue: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case configuration, unsupported, review }
    public let field: String
    public let kind: Kind
    public let detail: String
    public var id: String { field + kind.rawValue + detail }
}

/// Non-executing inspection. Absence of findings never proves runtime compatibility.
public enum SourceCompatibility {
    public static let engineRevision = "0.14.0-core-80"
    static let readingFields: [String: [String]] = [
        "ruleSearch": ["bookList", "name", "author", "bookUrl"],
        "ruleBookInfo": ["init", "name", "author", "tocUrl"],
        "ruleToc": ["chapterList", "chapterName", "chapterUrl", "nextTocUrl", "isVolume", "isVip", "isPay", "updateTime"],
        "ruleContent": ["content", "title", "nextContentUrl"]
    ]
    static let required: [String: [String]] = [
        "ruleSearch": ["bookList", "name", "bookUrl"],
        "ruleToc": ["chapterList", "chapterName"],
        "ruleContent": ["content"]
    ]
    public static func inspect(_ source: SourceRecord) -> [SourceCompatibilityIssue] {
        var issues: [SourceCompatibilityIssue] = []
        func kind(_ error: Error) -> SourceCompatibilityIssue.Kind {
            switch ReaderFailure.classify(error) {
            case .engine: return .unsupported
            case .configuration: return .configuration
            default: return .review
            }
        }
        func add(_ field: String, _ kind: SourceCompatibilityIssue.Kind, _ detail: String) {
            guard issues.count < 64 else { return }
            let issue = SourceCompatibilityIssue(field: field, kind: kind, detail: String(detail.prefix(250)))
            if !issues.contains(issue) { issues.append(issue) }
        }
        func script(_ text: String, field: String) {
            if text.contains("org.jsoup") {
                add(field, .review, "已接入 Jsoup.parse 的纯 HTML 解析与常用读取；联网、文件、构造及其他 Jsoup 接口仍需核对")
            }
            for call in ScriptCapabilities.calls(in: text) {
                if call == "java.getVerificationCode" || call == "source.getVerificationCode" {
                    add(field, .review, "图片验证码需要人工输入；必须实测后才能确认本次阅读链路")
                }
                if ["java.queryTTF", "source.queryTTF", "java.queryBase64TTF", "source.queryBase64TTF", "java.replaceFont", "source.replaceFont"].contains(call) {
                    add(field, .review, "字体需核对实际二进制和原版轮廓；公开 Map 的动态类型／顺序及 Android 全量仍在对照")
                }
                let parts = call.split(separator: ".").map(String.init)
                if ScriptCapabilities.unavailable[parts[0]]?.contains(parts[1]) == true {
                    add(field, .unsupported, "引用尚未实现的宿主 " + call + "；是否进入该分支须实测")
                } else if (parts[0] == "java" && !ScriptCapabilities.javaSupported.contains(parts[1])) ||
                    (parts[0] != "java" && ScriptCapabilities.otherSupported[parts[0]]?.contains(parts[1]) != true) {
                    add(field, .review, "宿主引用 " + call + " 未确认；静态检查不能证明兼容")
                }
                if ["java.getString", "java.getStringList", "java.startBrowserAwait", "java.base64Decode", "java.base64Encode", "java.encodeURI", "java.connect", "java.head", "java.get", "java.post", "java.ajaxAll"].contains(call) {
                    add(field, .review, call + " 的完整宿主类型、属性与行为仍须差分；名称已实现不等于全部等价")
                }
            }
            if text.contains("Packages.") || text.contains("JavaImporter") || text.contains("importClass(") || text.contains("importPackage(") {
                add(field, .review, "含 Java／Rhino 互操作；常用字符串、密码、字节类已有桥接，任意类型与完整作用域仍须实测")
            }
        }
        func ruleScripts(_ text: String, field: String, depth: Int = 0) throws {
            guard depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
            if let chain = try RulePipeline.split(text) {
                if !chain.prefix.isEmpty { try ruleScripts(chain.prefix, field: field, depth: depth + 1) }
                script(chain.code, field: field)
                try ruleScripts(chain.suffix, field: field, depth: depth + 1)
            } else if let js = try HTMLRules.script(text) { script(js.code, field: field) }
            if let template = try RuleTemplate.parse(text) {
                for case .expression(let expression) in template where !RuleTemplate.isRule(expression) { script(expression, field: field) }
            }
        }
        if let type = source.fields["bookSourceType"] as? Int, type != 0 { add("bookSourceType", .unsupported, "当前只实现文本阅读") }
        if (source.fields["searchUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            add("searchUrl", .configuration, "缺少搜索请求；发现入口不由本次检测覆盖")
        }
        for group in readingFields.keys.sorted() {
            do {
                let values = try SourceRuleFields.group(source, group)
                for key in readingFields[group]! {
                    let field = group + "." + key
                    do {
                        let text = try SourceRuleFields.string(source, group, key)
                        if text.isEmpty, required[group]?.contains(key) == true { add(field, .configuration, "缺少必要提取规则"); continue }
                        try ReaderRules.validate(key == "chapterList" || (group == "ruleSearch" && key == "bookList") ? ReaderFlow.listRule(text).rule : text)
                        try ruleScripts(text, field: field)
                    } catch { add(field, kind(error), error.localizedDescription) }
                }
                let unsupportedFields = group == "ruleContent" ? ["imageDecode", "payAction"] : []
                if group == "ruleContent", let value = values["webJs"] as? String, !value.isEmpty {
                    add("ruleContent.webJs", .review, "网页 JS 仅在请求启用 webView 时执行；实际网页与设备行为需实测")
                }
                if group == "ruleContent", let regex = values["sourceRegex"] as? String, !regex.isEmpty {
                    do { _ = try ReaderWebOptions(sourceURLRegex: regex); add("ruleContent.sourceRegex", .review, "资源捕获需要实际 WebKit 验证；Worker 等独立上下文尚不能完整观察") }
                    catch { add("ruleContent.sourceRegex", kind(error), error.localizedDescription) }
                }
                for key in unsupportedFields {
                    if let value = values[key], !(value is NSNull), (value as? String)?.isEmpty != true {
                        add(group + "." + key, .unsupported, "此阶段的宿主／属性／交互尚未实现")
                    }
                }
                if group == "ruleContent", let replacement = values["replaceRegex"] as? String, !replacement.isEmpty {
                    if let js = try? HTMLRules.script(replacement) { script(js.code, field: group + ".replaceRegex") }
                    else if (try? RuleSyntax.regexParts(replacement))?.count ?? 0 < 2 { add(group + ".replaceRegex", .unsupported, "正文替换需要 ## 或 JS 规则") }
                }
                if group == "ruleToc" {
                    for key in ["preUpdateJs", "formatJs"] {
                        if let text = values[key] as? String, !text.isEmpty { script((try? HTMLRules.script(text))?.code ?? text, field: group + "." + key) }
                    }
                }
            } catch { add(group, kind(error), error.localizedDescription) }
        }
        for field in ["header", "searchUrl", "jsLib"] {
            guard let text = source.fields[field] as? String, !text.isEmpty else { continue }
            do {
                if field == "jsLib" {
                    switch try ScriptLibrary.plan(text) {
                    case .inline(let code):
                        if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            add(field, .review, "内联库的共享状态、密封顶层和局部绑定尚未对齐原 Rhino；需原版对照，不能据此认定网站失效")
                        }
                        script(code, field: field)
                    case .resources(let resources):
                        if !resources.isEmpty { add(field, .review, "库代码需在实际 JS 执行时下载；共享密封 Rhino 作用域尚未对齐") }
                    }
                } else if field == "searchUrl" {
                    for case .script(let code) in try URLScripts.segments(text) { script(code, field: field) }
                } else if let js = try HTMLRules.script(text) { script(js.code, field: field) }
                else if field == "header" { _ = try SourceHeaders.decode(text) }
                if field == "searchUrl", let template = try RuleTemplate.parse(text) {
                    for case .expression(let expression) in template { script(expression, field: field) }
                }
                if field == "searchUrl", let range = text.range(of: #",\s*\{"#, options: .regularExpression),
                   let options = try SourceRuleJSON.decode(String(text[range.lowerBound...].dropFirst())) as? [String: Any] {
                    for key in options.keys.sorted() where ReaderRequest.originalOptions.contains(key) && !ReaderRequest.supportedOptions.contains(key) {
                        add(field + "." + key, .unsupported, "请求选项尚未实现")
                    }
                    if options["webView"] != nil { add(field + ".webView", .review, "自动网页请求需要 iOS WebView 宿主及真实网页验证；静态无问题不代表通过") }
                }
            } catch {
                if let header = error as? SourceHeaders.HeaderError, case .unsupportedProxy = header {
                    add(field + ".proxy", .unsupported, error.localizedDescription)
                } else { add(field, kind(error), error.localizedDescription) }
            }
        }
        if source.fields["loginUi"] != nil {
            do {
                for row in try SourceLoginRow.decode(source.fields["loginUi"]) {
                    if row.type == "button", let action = row.action, (try? SourceLink.resolve(action)) == nil { script(action, field: "loginUi[\(row.id)].action") }
                }
            } catch { add("loginUi", kind(error), error.localizedDescription) }
        }
        if let check = source.fields["loginCheckJs"] as? String, !check.isEmpty {
            do { script(try HTMLRules.script(check)?.code ?? check, field: "loginCheckJs") }
            catch { add("loginCheckJs", kind(error), error.localizedDescription) }
        }
        do {
            if let rate = try source.concurrentRateValue(), rate.utf8.count > 16384 {
                add("concurrentRate", .unsupported, "频率配置超过 16 KiB 执行边界")
            }
        } catch { add("concurrentRate", kind(error), error.localizedDescription) }
        if let login = source.fields["loginUrl"] as? String, !login.isEmpty,
           (try? HTMLRules.script(login)) != nil || login.hasPrefix("function ") {
            add("loginUrl", .review, "登录脚本和配置表单已接入；账号交互仍需本人验证，样本通过不代表登录完成")
        }
        return issues
    }
}

public struct SourceInspection: Sendable {
    public let key: String
    public let fingerprint: String
    public let issues: [SourceCompatibilityIssue]
    public init(_ source: SourceRecord) {
        key = SourceValidator.storageKey(source)
        fingerprint = SourceValidator.fingerprint(source)
        issues = SourceCompatibility.inspect(source)
    }
    public func isCurrent(_ report: SourceCheckReport) -> Bool {
        report.engineRevision == SourceCompatibility.engineRevision && report.sourceFingerprint == fingerprint
    }
    public static func collect(_ sources: [SourceRecord]) throws -> [String: SourceInspection] {
        var result: [String: SourceInspection] = [:]
        for source in sources {
            try Task.checkCancellation()
            result[source.sourceURL] = SourceInspection(source)
        }
        return result
    }
}
