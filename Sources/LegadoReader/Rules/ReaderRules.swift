import Foundation
import SwiftSoup

enum RuleNode {
    case html(Element)
    case json(Any, URL, JSONMapOrder? = nil)
    case page(String, URL)
    case captures([String], URL)
}

enum ReaderRules {
    private static let cssPseudoPrefixes = [
        ":contains(", ":containsown(", ":matches(", ":matchesown(", ":has(", ":not(", ":is(", ":where(",
        ":eq(", ":lt(", ":gt(", ":first", ":last", ":nth-", ":only-", ":empty", ":root"
    ]

    static func isRegexListRule(_ rule: String) -> Bool {
        guard rule.hasPrefix(":") else { return false }
        let lower = rule.lowercased()
        return !cssPseudoPrefixes.contains { lower.hasPrefix($0) }
    }

    static func resolveRegexParts(_ parts: [String], result: Any, node: RuleNode, context: RuleContext) throws -> [String] {
        guard parts.count > 1 else { return parts }
        var resolved = parts
        for index in 1..<parts.count where parts[index].contains("{") {
            resolved[index] = try scriptCode(parts[index], result: result, node: node, context: context)
        }
        return resolved
    }

    static func applyTrailingRegex(_ text: String, regexSuffix: String, result: Any, node: RuleNode, context: RuleContext) throws -> String {
        let parts = try RuleSyntax.regexParts(regexSuffix)
        let resolved = try resolveRegexParts(parts, result: result, node: node, context: context)
        return try RuleSyntax.replace(text, parts: resolved)
    }

    static func jsonElements(_ rule: String, text: String, element: Bool, base: String, parser: ScriptParseCache, context: RuleContext) throws -> [Any]? {
        guard case .json(let value, _, let order) = try parser.node(text, element: element, base: base) else { return nil }
        let steps = try context.jsonPaths.steps(rule)
        let values = try JSONPath.query(steps: steps, in: value, originalRoot: value, budget: JSONPathBudget(order: order))
        return JSONPath.isDefinite(steps) ? (values.first.map { ($0 as? [Any]) ?? [$0] } ?? []) : values
    }

    static func scriptCode(_ code: String, result: Any, node: RuleNode, context: RuleContext) throws -> String {
        guard let parts = try RuleTemplate.parse(code) else { return code }
        let nested = try RulePipeline.nested(context)
        var values: [String] = []; var bytes = 0
        // SourceRule.makeUpRule evaluates its parameters from right to left.
        for part in parts.reversed() {
            let value: String
            switch part {
            case .literal(let text): value = text
            case .variable(let key): value = try context.variable(key)
            case .expression(let expression):
                if RuleTemplate.isRule(expression) { value = try string(expression, in: node, context: nested) }
                else {
                    let output: Any?
                    switch node {
                    case .html(let root): output = try HTMLRules.evaluate(expression, result: result, root: root, context: nested)
                    case .json(let source, let base, _): output = try evaluateJSON(expression, result: result, base: base, context: nested, source: source)
                    case .page(let text, let base): output = try evaluateText(expression, result: result, text: text, base: base, context: nested)
                    case .captures(_, let base): output = try evaluateText(expression, result: result, text: "", base: base, context: nested)
                    }
                    value = try HTMLRules.scriptString(output)
                }
            }
            bytes += value.utf8.count
            guard bytes <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("字段模板输出超过 8 MiB") }
            values.append(value)
        }
        return values.reversed().joined()
    }

    static func document(_ text: String, base: URL) throws -> RuleNode {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            let value = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .mutableContainers)
            return .json(value, base, try JSONMapOrder(text: text, value: value))
        }
        return .html(try HTMLRules.document(text, base: base))
    }
    static func validate(_ rule: String, depth: Int = 0) throws {
        guard depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
        if isRegexListRule(rule) { try RegexRules.validate(rule); return }
        let variables = try VariableRules.extract(rule)
        if variables.rule != rule {
            for (_, value) in variables.values { try validate(value, depth: depth + 1) }
            try validate(variables.rule, depth: depth + 1)
            return
        }
        if let chain = try RulePipeline.split(rule) {
            if !chain.prefix.isEmpty { try validate(chain.prefix, depth: depth + 1) }
            try validate(chain.suffix, depth: depth + 1)
            return
        }
        if let js = try HTMLRules.script(rule) {
            if !js.prefix.isEmpty { try validate(js.prefix, depth: depth + 1) }
            return
        }
        let extraction = try RuleSyntax.regexParts(rule)[0]
        if RegexRules.hasCapture(extraction) { return }
        if let template = try RuleTemplate.parse(extraction) {
            for case .expression(let expression) in template where RuleTemplate.isRule(expression) {
                try validate(expression, depth: depth + 1)
            }
            return
        }
        for op in ["||", "&&", "%%"] {
            let parts = RuleSyntax.split(extraction, by: op)
            if parts.count > 1 {
                var valid = false, firstFailure: Error?
                for part in parts {
                    do { try validate(part, depth: depth + 1); valid = true }
                    catch let error as ReaderError {
                        if op == "||", case .configuration = error { firstFailure = firstFailure ?? error }
                        else { throw error }
                    }
                }
                if !valid, let firstFailure { throw firstFailure }
                return
            }
        }
        if extraction.hasPrefix("$") || extraction.lowercased().hasPrefix("@json:") {
            for part in RuleSyntax.split(extraction, by: "||") { _ = try JSONPath.parse(part) }
        } else {
            do { try HTMLRules.validate(rule) }
            catch {
                // Unmarked rules also use JSONPath when the actual response is JSON.
                do { _ = try JSONPath.parse(extraction) }
                catch { throw error }
            }
        }
    }
    static func nodes(_ rule: String, in node: RuleNode, context: RuleContext) throws -> [RuleNode] {
        if isRegexListRule(rule) {
            let text: String, base: URL
            switch node {
            case .page(let raw, let url): text = raw; base = url
            case .html(let root): text = try root.outerHtml(); base = URL(string: root.getBaseUri())!
            case .json(let value, let url, _): text = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self); base = url
            case .captures: throw ReaderError.unsupported("捕获组列表再次作为正则列表输入")
            }
            return try RegexRules.nodes(rule, text: text, base: base, context: context)
        }
        if case .page(let text, let base) = node { return try nodes(rule, in: document(text, base: base), context: context) }
        let variables = try VariableRules.extract(rule)
        if variables.rule != rule {
            try VariableRules.apply(variables.values, in: node, context: context)
            return variables.rule.isEmpty ? [node] : try nodes(variables.rule, in: node, context: RulePipeline.nested(context))
        }
        if let chain = try RulePipeline.split(rule) {
            let nested = try RulePipeline.nested(context)
            let transformed = try RulePipeline.transformed(chain.code, prefix: chain.prefix, node: node, context: nested, listInput: true)
            return try nodes(chain.suffix, in: transformed, context: nested)
        }
        switch node {
        case .page: throw ReaderError.unsupported("未解析页面")
        case .captures: throw ReaderError.unsupported("捕获组的嵌套列表提取")
        case .html(let element):
            if let script = try HTMLRules.script(rule) { return try HTMLRules.scriptNodes(script, root: element, context: context) }
            return try HTMLRules.nodes(rule, in: element, context: context).map(RuleNode.html)
        case .json(let value, let base, let order):
            guard !rule.isEmpty else { throw ReaderError.missing("JSON 列表规则") }
            let selected: [Any]
            if let js = try HTMLRules.script(rule) {
                let raw: Any
                if js.prefix.isEmpty {
                    raw = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
                } else {
                    raw = ScriptRuleList.json(try nodes(js.prefix, in: node, context: RulePipeline.nested(context)).map { selected -> Any in
                        guard case .json(let item, _, _) = selected else { throw ReaderError.unsupported("JSON 列表前置规则返回 HTML") }
                        return item
                    })
                }
                let output = try evaluateJSON(js.code, result: raw, base: base, context: context, source: value)
                selected = output.map { $0 as? [Any] ?? [$0] } ?? []
            } else {
                for op in ["||", "&&", "%%"] {
                    let parts = RuleSyntax.split(rule, by: op)
                    if parts.count > 1 {
                        var groups: [[RuleNode]] = []; var count = 0; var firstFailure: Error?; var evaluated = false
                        for part in parts {
                            let group: [RuleNode]
                            do { group = try nodes(part, in: node, context: context) }
                            catch let error as ReaderError {
                                if op == "||", case .configuration = error { firstFailure = firstFailure ?? error; continue }
                                throw error
                            }
                            evaluated = true
                            if op == "||", !group.isEmpty { return group }
                            count += group.count
                            guard count <= 10000 else { throw ReaderError.unsupported("JSON 列表过大") }
                            if !group.isEmpty { groups.append(group) }
                        }
                        if op == "||" { if !evaluated, let firstFailure { throw firstFailure }; return [] }
                        if op == "&&" { return groups.flatMap { $0 } }
                        return (0..<(groups.first?.count ?? 0)).flatMap { i in groups.compactMap { group -> RuleNode? in
                            guard i < group.count else { return nil }
                            if case .json(let value, _, _) = group[i], value is NSNull { return nil }
                            return group[i]
                        } }
                    }
                }
                let steps = try context.jsonPaths.steps(rule)
                let values = try JSONPath.query(steps: steps, in: value, originalRoot: value, budget: JSONPathBudget(order: order))
                // getList accepts only the original outer List. Scalars, maps
                // and key-set views are not a one-element book/chapter list.
                selected = JSONPath.isDefinite(steps) ? (values.first as? [Any] ?? []) : values
            }
            guard selected.count <= 10000 else { throw ReaderError.unsupported("JSON 列表过大") }
            return selected.map { .json($0, base, order) }
        }
    }
    static func string(_ rule: String, in node: RuleNode, context: RuleContext, isURL: Bool = false) throws -> String {
        guard !rule.isEmpty else { return "" }
        let variables = try VariableRules.extract(rule)
        if variables.rule != rule {
            try VariableRules.apply(variables.values, in: node, context: context)
            return try string(variables.rule, in: node, context: RulePipeline.nested(context), isURL: isURL)
        }
        if let chain = try RulePipeline.split(rule) {
            let nested = try RulePipeline.nested(context)
            let transformed = try RulePipeline.transformed(chain.code, prefix: chain.prefix, node: node, context: nested, isURL: isURL)
            return try string(chain.suffix, in: transformed, context: nested, isURL: isURL)
        }
        switch node {
        case .page(let text, let base):
            if let value = try RuleSyntax.rawReplacement(rule, text: text) { return try HTML4Entities.unescape(value) }
            return try string(rule, in: document(text, base: base), context: context, isURL: isURL)
        case .captures(let groups, let base): return try RegexRules.string(rule, groups: groups, base: base, context: context)
        case .html(let element): return try HTMLRules.string(rule, in: element, context: context, isURL: isURL)
        case .json(let value, let base, let order):
            if let js = try HTMLRules.script(rule) {
                let input: String
                if js.prefix.isEmpty { input = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self) }
                else { input = try string(js.prefix, in: node, context: context) }
                let split = RuleSyntax.splitTrailingRegex(js.code)
                let baseOutput: String
                if split.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    baseOutput = input
                } else {
                    let code = try scriptCode(split.code, result: input, node: node, context: context)
                    baseOutput = try HTMLRules.scriptString(evaluateJSON(code, result: input, base: base, context: context, source: value))
                }
                if let suffix = split.regexSuffix {
                    return try applyTrailingRegex(baseOutput, regexSuffix: suffix, result: input, node: node, context: context)
                }
                return baseOutput
            }
            let regex = try RuleSyntax.regexParts(rule)
            if regex.count > 1 {
                let raw = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
                let resolved = try resolveRegexParts(regex, result: raw, node: node, context: context)
                return try RuleSyntax.replace(string(resolved[0], in: node, context: context), parts: resolved)
            }
            for op in ["||", "&&"] {
                let parts = RuleSyntax.split(rule, by: op)
                if parts.count > 1 {
                    var values: [String] = []; var firstFailure: Error?; var evaluated = false
                    for part in parts {
                        let result: String
                        do { result = try string(part, in: node, context: context) }
                        catch let error as ReaderError {
                            if op == "||", case .configuration = error { firstFailure = firstFailure ?? error; continue }
                            throw error
                        }
                        evaluated = true
                        if op == "||", !result.isEmpty { return result }
                        if !result.isEmpty { values.append(result) }
                    }
                    if op == "||", !evaluated, let firstFailure { throw firstFailure }
                    return op == "||" ? "" : values.joined(separator: "\n")
                }
            }
            if let template = try RuleTemplate.parse(rule) {
                guard context.depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
                var nested = context; nested.depth += 1
                let raw = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
                return try RuleTemplate.render(template, variable: context.variable) { expression in
                    if RuleTemplate.isRule(expression) { return try string(expression, in: node, context: nested) }
                    return try HTMLRules.scriptString(evaluateJSON(expression, result: raw, base: base, context: nested))
                }
            }
            let steps = try context.jsonPaths.steps(rule)
            let selected = try JSONPath.query(steps: steps, in: value, originalRoot: value, budget: JSONPathBudget(order: order))
            return try JSONPathText.strings(selected, steps: steps, order: order).joined(separator: "\n")
        }
    }
    static func evaluateJSON(_ code: String, result: Any, base: URL, context: RuleContext, source: Any? = nil) throws -> Any? {
        guard context.depth < 8 else { throw ReaderError.unsupported("规则递归超过 8 层") }
        var nested = context; nested.depth += 1
        var bindings = context.bindings
        let parser = ScriptParseCache()
        if let source { bindings["src"] = String(decoding: try JSONSerialization.data(withJSONObject: source, options: [.fragmentsAllowed]), as: UTF8.self) }
        return try ScriptRuntime.evaluate(code, result: result, baseURL: base.absoluteString,
            bindings: bindings, library: context.library, libraryLoader: context.libraryLoader, variables: context.variables, network: context.network, cookies: context.cookies, interaction: context.interaction,
            extract: { rule, text, element, currentBase in
                return try string(rule, in: parser.node(text, element: element, base: currentBase), context: nested)
            }, extractURL: { rule, text, element, currentBase in
                return try string(rule, in: parser.node(text, element: element, base: currentBase), context: nested, isURL: true)
            }, strings: { rule, text, element, currentBase in
                return try strings(rule, in: parser.node(text, element: element, base: currentBase), context: nested)
            }, elements: { rule, text, element, currentBase in
                guard case .html(let root) = try parser.node(text, element: element, base: currentBase) else {
                    throw ScriptRuntime.ScriptError.unsupported("JSON Element 宿主尚未实现")
                }
                return try HTMLRules.nodes(rule, in: root, context: nested).map { try $0.outerHtml() }
            }, jsonElements: { rule, text, element, currentBase in
                try jsonElements(rule, text: text, element: element, base: currentBase, parser: parser, context: nested)
            })
    }

    static func evaluateText(_ code: String, result: Any, text: String, base: URL, context: RuleContext) throws -> Any? {
        var context = context; context.bindings["src"] = text
        return try evaluateJSON(code, result: result, base: base, context: context)
    }

    static func strings(_ rule: String, in node: RuleNode, context: RuleContext) throws -> [String] {
        guard !rule.isEmpty else { return [] }
        if case .page(let text, let base) = node {
            if let value = try RuleSyntax.rawReplacement(rule, text: text) { return value.components(separatedBy: "\n") }
            return try strings(rule, in: document(text, base: base), context: context)
        }
        if case .captures = node { return try string(rule, in: node, context: context).components(separatedBy: "\n") }
        let variables = try VariableRules.extract(rule)
        if variables.rule != rule {
            try VariableRules.apply(variables.values, in: node, context: context)
            return try strings(variables.rule, in: node, context: RulePipeline.nested(context))
        }
        if let chain = try RulePipeline.split(rule) {
            let nested = try RulePipeline.nested(context)
            return try strings(chain.suffix, in: RulePipeline.transformed(chain.code, prefix: chain.prefix, node: node, context: nested), context: nested)
        }
        if case .html(let root) = node { return try HTMLRules.strings(rule, in: root, context: context) }
        guard case .json(let value, let base, let order) = node else { return [] }
        if let js = try HTMLRules.script(rule) {
            let input = js.prefix.isEmpty ? String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self) : try string(js.prefix, in: node, context: context)
            let split = RuleSyntax.splitTrailingRegex(js.code)
            let baseValues: [String]
            if split.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                baseValues = [input]
            } else {
                let code = try scriptCode(split.code, result: input, node: node, context: context)
                guard let output = try evaluateJSON(code, result: input, base: base, context: context, source: value) else { return [] }
                if let array = output as? [Any] { baseValues = try array.map(HTMLRules.scriptString) }
                else { baseValues = try HTMLRules.scriptString(output).components(separatedBy: "\n") }
            }
            guard let suffix = split.regexSuffix else { return baseValues }
            return try baseValues.map { try applyTrailingRegex($0, regexSuffix: suffix, result: input, node: node, context: context) }
        }
        let regex = try RuleSyntax.regexParts(rule)
        if regex.count > 1 {
            let raw = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
            let resolved = try resolveRegexParts(regex, result: raw, node: node, context: context)
            return try strings(resolved[0], in: node, context: context).map { try RuleSyntax.replace($0, parts: resolved) }
        }
        for op in ["||", "&&", "%%"] {
            let parts = RuleSyntax.split(rule, by: op)
            if parts.count > 1 {
                var groups: [[String]] = []; var count = 0; var firstFailure: Error?; var evaluated = false
                for part in parts {
                    let values: [String]
                    do { values = try strings(part, in: node, context: context) }
                    catch let error as ReaderError {
                        if op == "||", case .configuration = error { firstFailure = firstFailure ?? error; continue }
                        throw error
                    }
                    evaluated = true
                    if op == "||", !values.isEmpty { return values }
                    count += values.count
                    guard count <= 10000 else { throw ReaderError.unsupported("字符串列表超过 10000 项") }
                    if !values.isEmpty { groups.append(values) }
                }
                if op == "||" { if !evaluated, let firstFailure { throw firstFailure }; return [] }
                if op == "&&" { return groups.flatMap { $0 } }
                return (0..<(groups.first?.count ?? 0)).flatMap { i in groups.compactMap { i < $0.count ? $0[i] : nil } }
            }
        }
        if try RuleTemplate.parse(rule) != nil { return [try string(rule, in: node, context: context)] }
        let steps = try context.jsonPaths.steps(rule)
        let selected = try JSONPath.query(steps: steps, in: value, originalRoot: value, budget: JSONPathBudget(order: order))
        return try JSONPathText.strings(selected, steps: steps, order: order)
    }

    static func content(_ rule: String, in node: RuleNode, context: RuleContext) throws -> String {
        if case .page(let text, let base) = node { return try content(rule, in: document(text, base: base), context: context) }
        if let chain = try RulePipeline.split(rule) {
            let nested = try RulePipeline.nested(context)
            let transformed = try RulePipeline.transformed(chain.code, prefix: chain.prefix, node: node, context: nested)
            return try content(chain.suffix, in: transformed, context: nested)
        }
        if case .html(let element) = node { return try HTMLRules.content(rule, in: element, context: context) }
        let value = try string(rule, in: node, context: context)
        if value.contains("<p") || value.contains("<br") || value.contains("<div") {
            return try HTMLRules.content("body@text", in: SwiftSoup.parse(value), context: context)
        }
        return value
    }

    static func initialized(_ rule: String, in node: RuleNode, context: RuleContext) throws -> RuleNode {
        guard !rule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return node }
        if case .page(let text, let base) = node { return try initialized(rule, in: document(text, base: base), context: context) }
        let variables = try VariableRules.extract(rule)
        if variables.rule != rule {
            try VariableRules.apply(variables.values, in: node, context: context)
            return try initialized(variables.rule, in: node, context: RulePipeline.nested(context))
        }
        if let chain = try RulePipeline.split(rule) {
            let nested = try RulePipeline.nested(context)
            let transformed = try RulePipeline.transformed(chain.code, prefix: chain.prefix, node: node, context: nested)
            return try initialized(chain.suffix, in: transformed, context: nested)
        }
        if let js = try HTMLRules.script(rule) {
            return try RulePipeline.transformed(js.code, prefix: js.prefix, node: node, context: context)
        }
        if case .json(let value, let base, let order) = node {
            let steps = try context.jsonPaths.steps(rule)
            let values = try JSONPath.query(steps: steps, in: value, originalRoot: value, budget: JSONPathBudget(order: order))
            let selected = JSONPath.isDefinite(steps) ? values.first : (values.isEmpty ? nil : values as Any)
            guard let selected, !(selected is NSNull) else {
                throw ReaderError.empty("详情初始化")
            }
            if let text = selected as? String {
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ReaderError.empty("详情初始化") }
                return try document(text, base: base)
            }
            return .json(selected, base, order)
        }
        let selected = try nodes(rule, in: node, context: context)
        guard let first = selected.first else { throw ReaderError.empty("详情初始化") }
        guard selected.count > 1, case .html(let root) = node, XPathRules.expression(rule) == nil else { return first }
        var html = "", bytes = 0
        for item in selected {
            guard case .html(let element) = item else { return first }
            let part = try element.outerHtml()
            let addition = part.utf8.count + (html.isEmpty ? 0 : 1)
            guard addition <= 8 * 1024 * 1024 - bytes else { throw ReaderError.unsupported("详情初始化 HTML 汇总超过 8 MiB") }
            if !html.isEmpty { html += "\n" }
            html += part; bytes += addition
        }
        guard let base = URL(string: root.getBaseUri()) else { throw ReaderError.invalidURL }
        return .page(html, base)
    }
}
