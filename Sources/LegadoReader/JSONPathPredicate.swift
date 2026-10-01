import Foundation
import CoreFoundation
#if canImport(LegadoImport)
import LegadoImport
#endif

/// No JavaScript evaluation or host access is available to filter expressions.
struct JSONPathPredicate {
    indirect enum Expression {
        case and(Expression, Expression), or(Expression, Expression), not(Expression)
        case exists(Operand), boolean(Bool), compare(Operand, String, Operand)
    }
    enum Operand {
        case path([JSONPath.Step], root: Bool), literal(Any), regex(NSRegularExpression)
    }
    let expression: Expression

    init(_ text: String, depth: Int = 0) throws {
        guard depth < 32 else { throw ReaderError.unsupported("JSONPath 嵌套过滤超过 32 层") }
        guard text.utf8.count <= 8192 else { throw ReaderError.unsupported("JSONPath 过滤表达式超过 8 KiB") }
        var parser = Parser(chars: Array(text), parseDepth: depth)
        expression = try parser.logical(or: true, depth: 0)
        parser.spaces()
        guard parser.index == parser.chars.count else { throw ReaderError.unsupported("JSONPath 过滤表达式含未支持的尾部语法") }
    }
    func matches(_ item: Any, root: Any, budget: JSONPathBudget) throws -> Bool {
        try evaluate(expression, item: item, root: root, budget: budget)
    }
    private func value(_ operand: Operand, item: Any, root: Any, budget: JSONPathBudget) throws -> Any? {
        switch operand {
        case .literal(let value): return value
        case .regex(let regex): return regex
        case .path(let steps, let fromRoot):
            let values = try JSONPath.query(steps: steps, in: fromRoot ? root : item, originalRoot: root, budget: budget)
            return JSONPath.isDefinite(steps) ? values.first : values
        }
    }
    private func evaluate(_ expression: Expression, item: Any, root: Any, budget: JSONPathBudget) throws -> Bool {
        try budget.consume()
        switch expression {
        case .boolean(let bool): return bool
        case .exists(let operand): return try value(operand, item: item, root: root, budget: budget) != nil
        case .not(let expr): return try !evaluate(expr, item: item, root: root, budget: budget)
        case .and(let left, let right):
            guard try evaluate(left, item: item, root: root, budget: budget) else { return false }
            return try evaluate(right, item: item, root: root, budget: budget)
        case .or(let left, let right):
            if try evaluate(left, item: item, root: root, budget: budget) { return true }
            return try evaluate(right, item: item, root: root, budget: budget)
        case .compare(let lhs, let op, let rhs):
            let left = try value(lhs, item: item, root: root, budget: budget)
            let right = try value(rhs, item: item, root: root, budget: budget)
            switch op {
            case "==", "===": return try Self.equal(left, right, strict: op == "===", budget: budget)
            case "!=", "!==": return try !Self.equal(left, right, strict: op == "!==", budget: budget)
            case "<", "<=", ">", ">=":
                let order: ComparisonResult
                if let a = Self.number(left), let b = Self.number(right) { order = a.compare(b) }
                else if let a = left as? String, let b = right as? String {
                    order = a == b ? .orderedSame : a.utf16.lexicographicallyPrecedes(b.utf16) ? .orderedAscending : .orderedDescending
                } else { return false }
                return op == "<" ? order == .orderedAscending : op == ">" ? order == .orderedDescending : op == "<=" ? order != .orderedDescending : order != .orderedAscending
            case "in", "nin":
                var found = false
                if let array = right as? [Any] {
                    for element in array where !found { found = try Self.equal(left, element, strict: false, budget: budget) }
                }
                return op == "in" ? found : !found
            case "subsetof", "anyof", "noneof":
                guard let a = left as? [Any], let b = right as? [Any] else { return false }
                var hits = 0
                for element in a {
                    var found = false
                    for candidate in b where !found { found = try Self.equal(element, candidate, strict: false, budget: budget) }
                    if found { hits += 1 }
                }
                return op == "subsetof" ? hits == a.count : op == "anyof" ? hits > 0 : hits == 0
            case "contains":
                if let a = left as? String, let b = right as? String { return a.contains(b) }
                if let array = left as? [Any] {
                    for element in array { if try Self.equal(right, element, strict: false, budget: budget) { return true } }
                }
                return false
            case "size":
                guard let expected = Self.number(right), abs(expected.doubleValue) <= 1_000_000 else { return false }
                let size = (left as? String)?.utf16.count ?? (left as? [Any])?.count
                return size == expected.intValue
            case "empty":
                guard let expected = right as? NSNumber, CFGetTypeID(expected) == CFBooleanGetTypeID() else { return false }
                if let text = left as? String { return text.isEmpty == expected.boolValue }
                if let array = left as? [Any] { return array.isEmpty == expected.boolValue }
                return false
            case "=~":
                guard (right is NSRegularExpression) != (left is NSRegularExpression) else { return false }
                guard let regex = (right as? NSRegularExpression) ?? (left as? NSRegularExpression) else { return false }
                let input = right is NSRegularExpression ? left : right
                for element in (input as? [Any]) ?? [input ?? NSNull()] {
                    let text: String
                    if let string = element as? String { text = string }
                    else if let number = element as? NSNumber {
                        text = CFGetTypeID(number) == CFBooleanGetTypeID() ? (number.boolValue ? "true" : "false") : number.stringValue
                    } else { text = "" }
                    let range = NSRange(text.startIndex..., in: text)
                    var fullMatch = false, expired = false
                    regex.enumerateMatches(in: text, options: [.reportProgress], range: range) { match, _, stop in
                        if !budget.available { expired = true; stop.pointee = true }
                        if let match { fullMatch = match.range == range; stop.pointee = true }
                    }
                    guard !expired else { throw ReaderError.unsupported("JSONPath 正则过滤超时") }
                    if fullMatch { return true }
                }
                return false
            default: throw ReaderError.unsupported("JSONPath 过滤运算符")
            }
        }
    }
    private static func number(_ value: Any?) -> NSDecimalNumber? {
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        return NSDecimalNumber(decimal: value.decimalValue)
    }
    private static func equal(_ lhs: Any?, _ rhs: Any?, strict: Bool, budget: JSONPathBudget) throws -> Bool {
        try budget.consume()
        guard let lhs, let rhs else { return false }
        if lhs is NSNull { return rhs is NSNull }
        if let a = number(lhs) {
            if let b = number(rhs) { return a.compare(b) == .orderedSame }
            if !strict, let text = rhs as? String, let parsed = Double(text), parsed.isFinite {
                let b = NSDecimalNumber(string: text, locale: Locale(identifier: "en_US_POSIX"))
                return b != .notANumber && a.compare(b) == .orderedSame
            }
            return false
        }
        if let a = lhs as? String {
            if let b = rhs as? String { return a == b }
            return !strict && number(rhs) != nil && a == (rhs as? NSNumber)?.stringValue
        }
        if let a = lhs as? NSNumber, let b = rhs as? NSNumber {
            return CFGetTypeID(a) == CFBooleanGetTypeID() && CFGetTypeID(b) == CFBooleanGetTypeID() && a.boolValue == b.boolValue
        }
        if let a = lhs as? [Any], let b = rhs as? [Any], a.count == b.count {
            for (x, y) in zip(a, b) { if try !equal(x, y, strict: true, budget: budget) { return false } }
            return true
        }
        if let a = lhs as? [String: Any], let b = rhs as? [String: Any], a.keys.sorted() == b.keys.sorted() {
            for key in a.keys { if try !equal(a[key], b[key], strict: true, budget: budget) { return false } }
            return true
        }
        return false
    }

    private struct Parser {
        let chars: [Character]
        let parseDepth: Int
        var index = 0
        var nodes = 0
        mutating func spaces() { while index < chars.count, chars[index].isWhitespace { index += 1 } }
        mutating func take(_ text: String, word: Bool = false) -> Bool {
            spaces(); let token = Array(text)
            guard index + token.count <= chars.count, Array(chars[index..<index + token.count]) == token else { return false }
            let end = index + token.count
            if word, end < chars.count, chars[end].isLetter || chars[end].isNumber || chars[end] == "_" { return false }
            index = end; return true
        }
        mutating func logical(or: Bool, depth: Int) throws -> Expression {
            guard depth < 32 else { throw ReaderError.unsupported("JSONPath 过滤结构超过 32 层") }
            var expr = try (or ? logical(or: false, depth: depth + 1) : unary(depth: depth + 1))
            while take(or ? "||" : "&&") {
                let right = try (or ? logical(or: false, depth: depth + 1) : unary(depth: depth + 1))
                expr = or ? .or(expr, right) : .and(expr, right)
            }
            return expr
        }
        mutating func unary(depth: Int) throws -> Expression {
            nodes += 1
            guard nodes <= 256, depth < 32 else { throw ReaderError.unsupported("JSONPath 过滤表达式超过执行结构限制") }
            if take("!") { return .not(try unary(depth: depth + 1)) }
            if take("(") {
                let value = try logical(or: true, depth: depth + 1)
                guard take(")") else { throw ReaderError.unsupported("JSONPath 过滤括号未闭合") }
                return value
            }
            let left = try operand()
            for op in ["===", "!==", "==", "!=", "<=", ">=", "=~", "<", ">", "subsetof", "anyof", "noneof", "contains", "empty", "size", "nin", "in"] {
                if take(op, word: op.first?.isLetter == true) { return .compare(left, op, try operand()) }
            }
            if case .path = left { return .exists(left) }
            if case .literal(let literal) = left, let bool = literal as? NSNumber, CFGetTypeID(bool) == CFBooleanGetTypeID() { return .boolean(bool.boolValue) }
            throw ReaderError.unsupported("JSONPath 过滤条件需要布尔表达式")
        }
        mutating func operand() throws -> Operand {
            spaces(); guard index < chars.count else { throw ReaderError.unsupported("JSONPath 过滤条件缺少值") }
            let start = index, first = chars[index]
            if first == "@" || first == "$" {
                index += 1
                while index < chars.count {
                    let c = chars[index]
                    if c == "[" || c == "(" {
                        // Original filter path operands count brackets before compiling nested paths.
                        _ = try JSONPath.group(chars, index: &index, open: c, close: c == "[" ? "]" : ")", regexAware: c != "["); continue
                    }
                    if c.isLetter || c.isNumber || ".-_*$+:".contains(c) { index += 1 }
                    else { break }
                }
                let path = "$" + String(chars[(start + 1)..<index])
                return .path(try JSONPath.parse(path, depth: parseDepth + 1), root: first == "$")
            }
            if first == "'" || first == "\"" {
                let text = try quoted()
                return .literal(try SourceRuleJSON.decode(text, maximumBytes: 8192, fragmentsAllowed: true))
            }
            if first == "[" {
                return .literal(try SourceRuleJSON.decode(enclosed(open: "[", close: "]"), maximumBytes: 8192))
            }
            if first == "/" {
                index += 1; let patternStart = index; var escaped = false; var bracket = false
                while index < chars.count {
                    let c = chars[index]
                    if escaped { escaped = false }
                    else if c == "\\" { escaped = true }
                    else if c == "[" { bracket = true }
                    else if c == "]" { bracket = false }
                    else if c == "/", !bracket { break }
                    index += 1
                }
                guard index < chars.count else { throw ReaderError.unsupported("JSONPath 正则未闭合") }
                let pattern = String(chars[patternStart..<index]); index += 1
                var options: NSRegularExpression.Options = []
                while index < chars.count, chars[index].isLetter {
                    switch chars[index] {
                    case "i": options.insert(.caseInsensitive)
                    case "m": options.insert(.anchorsMatchLines)
                    case "s": options.insert(.dotMatchesLineSeparators)
                    default: throw ReaderError.unsupported("JSONPath 正则标记尚未实现")
                    }
                    index += 1
                }
                do { return .regex(try NSRegularExpression(pattern: pattern, options: options)) }
                catch { throw ReaderError.unsupported("JSONPath 正则模式无法解析") }
            }
            for (word, value) in [("true", true as Any), ("false", false as Any), ("null", NSNull() as Any)] {
                if take(word, word: true) { return .literal(value) }
            }
            while index < chars.count, "0123456789.eE+-".contains(chars[index]) { index += 1 }
            guard index > start, let value = try? SourceRuleJSON.decode(String(chars[start..<index]), fragmentsAllowed: true),
                  let number = value as? NSNumber, number.doubleValue.isFinite else { throw ReaderError.unsupported("JSONPath 过滤值或函数尚未实现") }
            return .literal(value)
        }
        mutating func quoted() throws -> String {
            let start = index, quote = chars[index]; index += 1
            while index < chars.count {
                if chars[index] == "\\" { index += 2; continue }
                if chars[index] == quote { index += 1; return String(chars[start..<index]) }
                index += 1
            }
            throw ReaderError.unsupported("JSONPath 过滤字符串未闭合")
        }
        mutating func enclosed(open: Character, close: Character) throws -> String {
            let start = index; var depth = 0
            while index < chars.count {
                if chars[index] == "'" || chars[index] == "\"" { _ = try quoted(); continue }
                if chars[index] == open { depth += 1 }
                if chars[index] == close { depth -= 1 }
                index += 1
                guard depth <= 32 else { throw ReaderError.unsupported("JSONPath 过滤数组超过 32 层") }
                if depth == 0 { return String(chars[start..<index]) }
            }
            throw ReaderError.unsupported("JSONPath 过滤数组未闭合")
        }
    }
}

final class JSONPathBudget {
    let order: JSONMapOrder?
    private var remaining = 100_000
    private var depth = 0
    private let deadline = ProcessInfo.processInfo.systemUptime + 2
    init(order: JSONMapOrder? = nil) { self.order = order }
    func keys(_ value: Any) throws -> [String] {
        if let order { return try order.keys(value) }
        return (value as? [String: Any])?.keys.sorted() ?? []
    }
    var available: Bool { remaining > 0 && ProcessInfo.processInfo.systemUptime < deadline }
    func enter() throws {
        guard depth < 32 else { throw ReaderError.unsupported("JSONPath 嵌套执行超过 32 层") }
        depth += 1
    }
    func leave() { depth -= 1 }
    func consume() throws {
        guard available else { throw ReaderError.unsupported("JSONPath 超过操作次数或执行时间限制") }
        remaining -= 1
    }
}
