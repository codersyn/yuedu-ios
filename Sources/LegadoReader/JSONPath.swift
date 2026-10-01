import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

/// Bounded JSONPath parsing and evaluation. Unknown syntax throws.
enum JSONPath {
    enum Step { case key(String), keys([String]), deep(String), wildcard, index([Int]), slice(Int?, Int?), filter(JSONPathPredicate, recursive: Bool) }
    static func parse(_ input: String) throws -> [Step] {
        guard input.utf8.count <= 16384 else { throw ReaderError.unsupported("JSONPath 超过 16 KiB") }
        var path = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.lowercased().hasPrefix("@json:") { path = String(path.dropFirst(6)) }
        if !path.hasPrefix("$") {
            path = (path.hasPrefix("[") || path.hasPrefix(".") ? "$" : "$.") + path
        }
        let chars = Array(path); var i = 1; var steps: [Step] = []; var recursiveBracket = false
        while i < chars.count {
            if chars[i] == "." {
                i += 1; var deep = false
                if i < chars.count, chars[i] == "." { deep = true; i += 1 }
                if deep, i < chars.count, chars[i] == "[" { recursiveBracket = true; continue }
                let start = i
                while i < chars.count && chars[i] != "." && chars[i] != "[" { i += 1 }
                let key = String(chars[start..<i])
                guard !key.isEmpty, key == "*" || key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else {
                    throw ReaderError.unsupported("JSONPath 属性／函数")
                }
                steps.append(deep ? .deep(key) : key == "*" ? .wildcard : .key(key))
            } else if chars[i] == "[" {
                i += 1; let start = i; var quote: Character?; var escaped = false; var nesting = 1; var regex = false; var regexClass = false
                let filter = i < chars.count && chars[i] == "?"
                while i < chars.count {
                    let c = chars[i]
                    if escaped { escaped = false; i += 1; continue }
                    if c == "\\", quote != nil || regex { escaped = true; i += 1; continue }
                    if let q = quote { if c == q { quote = nil } }
                    else if regex {
                        if c == "[" { regexClass = true }
                        if c == "]" { regexClass = false }
                        if c == "/", !regexClass { regex = false }
                    }
                    else if c == "'" || c == "\"" { quote = c }
                    else if c == "/", filter { regex = true }
                    else if c == "[" { nesting += 1 }
                    else if c == "]" { nesting -= 1; if nesting == 0 { break } }
                    i += 1
                }
                guard i < chars.count, quote == nil, !regex else { throw ReaderError.unsupported("JSONPath 未闭合") }
                let token = String(chars[start..<i]).trimmingCharacters(in: .whitespaces); i += 1
                if token.hasPrefix("?("), token.hasSuffix(")") {
                    steps.append(.filter(try JSONPathPredicate(String(token.dropFirst(2).dropLast())), recursive: recursiveBracket))
                } else if recursiveBracket { throw ReaderError.unsupported("JSONPath 递归括号语法") }
                else if token == "*" { steps.append(.wildcard) }
                else if token.first == "\"" || token.first == "'" {
                    let names = try RuleSyntax.split(token, by: ",").map { part -> String in
                        guard let key = try SourceRuleJSON.decode(part.trimmingCharacters(in: .whitespaces), fragmentsAllowed: true) as? String else { throw ReaderError.unsupported("JSONPath 属性名称") }
                        return key
                    }
                    steps.append(names.count == 1 ? .key(names[0]) : .keys(names))
                } else if token.contains(":") {
                    let parts = token.components(separatedBy: ":")
                    guard parts.count == 2, parts.allSatisfy({ $0.isEmpty || Int($0) != nil }) else { throw ReaderError.unsupported("JSONPath 切片") }
                    steps.append(.slice(Int(parts[0]), Int(parts[1])))
                } else {
                    let parts = token.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    let indices = parts.compactMap(Int.init)
                    guard !indices.isEmpty, indices.count == parts.count else { throw ReaderError.unsupported("JSONPath 过滤器或索引") }
                    steps.append(.index(indices))
                }
                recursiveBracket = false
            } else { throw ReaderError.unsupported("JSONPath 语法") }
            guard steps.count <= 64 else { throw ReaderError.unsupported("JSONPath 超过 64 层") }
        }
        return steps
    }

    static func query(_ path: String, in root: Any, cache: JSONPathCache? = nil) throws -> [Any] {
        try query(steps: cache?.steps(path) ?? parse(path), in: root, originalRoot: root, budget: JSONPathBudget())
    }

    /// An existing empty array is different from a missing key or wrong response schema.
    static func selectsEmptyArray(_ path: String, in root: Any) throws -> Bool {
        let steps = try parse(path)
        let budget = JSONPathBudget()
        let values = try query(steps: steps, in: root, originalRoot: root, budget: budget)
        if !values.isEmpty, values.allSatisfy({ ($0 as? [Any])?.isEmpty == true }) { return true }
        guard let last = steps.last else { return false }
        switch last {
        case .wildcard, .index, .slice:
            let parents = try query(steps: Array(steps.dropLast()), in: root, originalRoot: root, budget: budget)
            return !parents.isEmpty && parents.allSatisfy { ($0 as? [Any])?.isEmpty == true }
        case .filter(_, let recursive):
            guard values.isEmpty else { return false }
            let parents = try query(steps: Array(steps.dropLast()), in: root, originalRoot: root, budget: budget)
            return !parents.isEmpty && parents.allSatisfy { value in
                if recursive { return (value as? [Any])?.isEmpty == true }
                return value is [Any] || value is [String: Any]
            }
        default: return false
        }
    }

    static func query(steps: [Step], in root: Any, originalRoot: Any, budget: JSONPathBudget) throws -> [Any] {
        var values: [Any] = [root]
        for (position, step) in steps.enumerated() {
            var next: [Any] = []
            for value in values {
                try budget.consume()
                switch step {
                case .key(let key): if let child = (value as? [String: Any])?[key] { try append(child, into: &next) }
                case .keys(let keys):
                    if let object = value as? [String: Any] {
                        if position == steps.count - 1 {
                            var merged: [String: Any] = [:]
                            for key in keys { if let child = object[key] { merged[key] = child } }
                            try append(merged, into: &next)
                        } else {
                            for key in keys { if let child = object[key] { try append(child, into: &next) } }
                        }
                    }
                case .wildcard:
                    if let array = value as? [Any] {
                        guard array.count <= 10000 - next.count else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
                        next += array
                    } else if let object = value as? [String: Any] {
                        guard object.count <= 10000 - next.count else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
                        next += object.keys.sorted().compactMap { object[$0] }
                    }
                case .index(let indices):
                    if let array = value as? [Any] {
                        for index in indices {
                            let resolved = index < 0 ? array.count + index : index
                            if resolved >= 0 && resolved < array.count { try append(array[resolved], into: &next) }
                        }
                    }
                case .slice(let from, let to):
                    if let array = value as? [Any] {
                        func resolve(_ index: Int) -> Int { max(0, min(array.count, index < 0 ? array.count + index : index)) }
                        let start = resolve(from ?? 0), end = resolve(to ?? array.count)
                        if start < end {
                            guard end - start <= 10000 - next.count else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
                            next += array[start..<end]
                        }
                    }
                case .deep(let key): try descend(value, key: key, depth: 0, budget: budget, into: &next)
                case .filter(let predicate, let recursive):
                    if recursive { try scan(value, predicate: predicate, root: originalRoot, depth: 0, budget: budget, into: &next) }
                    else if let array = value as? [Any] {
                        for child in array { if try predicate.matches(child, root: originalRoot, budget: budget) { try append(child, into: &next) } }
                    } else if value is [String: Any] {
                        if try predicate.matches(value, root: originalRoot, budget: budget) { try append(value, into: &next) }
                    } else { throw ReaderError.empty("JSONPath 过滤输入不是数组或对象，响应结构需确认") }
                }
                guard next.count <= 10000 else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
            }
            values = next
        }
        return values
    }
    private static func append(_ value: Any, into result: inout [Any]) throws {
        guard result.count < 10000 else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
        result.append(value)
    }
    private static func descend(_ value: Any, key: String, depth: Int, budget: JSONPathBudget, into result: inout [Any]) throws {
        try budget.consume()
        guard depth < 64, result.count <= 10000 else { throw ReaderError.unsupported("JSONPath 递归超限") }
        if let object = value as? [String: Any] {
            for name in object.keys.sorted() {
                let child = object[name]!
                if key == "*" || key == name { try append(child, into: &result) }
                try descend(child, key: key, depth: depth + 1, budget: budget, into: &result)
            }
        } else if let array = value as? [Any] {
            for child in array {
                if key == "*" { try append(child, into: &result) }
                try descend(child, key: key, depth: depth + 1, budget: budget, into: &result)
            }
        }
    }
    private static func scan(_ value: Any, predicate: JSONPathPredicate, root: Any, depth: Int,
                             budget: JSONPathBudget, into result: inout [Any]) throws {
        try budget.consume()
        guard depth < 64, result.count <= 10000 else { throw ReaderError.unsupported("JSONPath 递归过滤超限") }
        if let object = value as? [String: Any] {
            if try predicate.matches(value, root: root, budget: budget) { try append(value, into: &result) }
            for key in object.keys.sorted() { try scan(object[key]!, predicate: predicate, root: root, depth: depth + 1, budget: budget, into: &result) }
        } else if let array = value as? [Any] {
            if try predicate.matches(value, root: root, budget: budget) {
                for child in array { if try predicate.matches(child, root: root, budget: budget) { try append(child, into: &result) } }
            }
            for child in array { try scan(child, predicate: predicate, root: root, depth: depth + 1, budget: budget, into: &result) }
        }
    }
}
