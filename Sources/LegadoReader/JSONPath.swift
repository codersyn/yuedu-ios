import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

/// Bounded JSONPath parsing and evaluation. Unknown syntax throws.
enum JSONPath {
    enum Step {
        case key(String), keys([String]), deep(String), wildcard, index([Int]), slice(Int?, Int?)
        case filter(JSONPathPredicate, recursive: Bool), function(JSONPathFunction)
        indirect case scan(Step)
    }
    static func parse(_ input: String, depth: Int = 0) throws -> [Step] {
        guard depth < 32 else { throw ReaderError.unsupported("JSONPath 嵌套解析超过 32 层") }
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
                while i < chars.count && chars[i] != "." && chars[i] != "[" && chars[i] != "(" { i += 1 }
                let key = String(chars[start..<i])
                guard !key.isEmpty, !key.contains(where: { $0.isWhitespace }) else {
                    throw ReaderError.configuration("JSONPath 属性名称不合法；空格键须使用括号形式")
                }
                if i < chars.count, chars[i] == "(" {
                    let arguments = try group(chars, index: &i, open: "(", close: ")")
                    let function = Step.function(try JSONPathFunction(name: key, arguments: arguments, depth: depth + 1))
                    steps.append(deep ? .scan(function) : function)
                    // This version resumes at ')' after an empty call followed by another token.
                    // It therefore compiles that character as an intervening property.
                    if arguments.isEmpty, i < chars.count { steps.append(.key(")")) }
                } else { steps.append(deep ? .deep(key) : key == "*" ? .wildcard : .key(key)) }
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
                guard i < chars.count, quote == nil, !regex else { throw ReaderError.configuration("JSONPath 未闭合") }
                let token = String(chars[start..<i]).trimmingCharacters(in: .whitespaces); i += 1
                if token.hasPrefix("?("), token.hasSuffix(")") {
                    steps.append(.filter(try JSONPathPredicate(String(token.dropFirst(2).dropLast()), depth: depth + 1), recursive: recursiveBracket))
                } else if token == "*" { steps.append(recursiveBracket ? .scan(.wildcard) : .wildcard) }
                else if token.first == "\"" || token.first == "'" {
                    let names = try RuleSyntax.split(token, by: ",").map { part -> String in
                        guard let key = try SourceRuleJSON.decode(part.trimmingCharacters(in: .whitespaces), fragmentsAllowed: true) as? String else { throw ReaderError.unsupported("JSONPath 属性名称") }
                        return key
                    }
                    let step: Step = names.count == 1 ? .key(names[0]) : .keys(names)
                    steps.append(recursiveBracket ? .scan(step) : step)
                } else if token.contains(":") {
                    let parts = token.components(separatedBy: ":")
                    guard token.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "-" || $0 == ":") }),
                          parts.count >= 2, parts[0].isEmpty || Int32(parts[0]) != nil,
                          parts[1].isEmpty || Int32(parts[1]) != nil,
                          !parts[0].isEmpty || !parts[1].isEmpty else { throw ReaderError.configuration("JSONPath 切片不符合原解析器语法") }
                    // The pinned Jayway parser reads the first two fields; subsequent numeric fields are ignored.
                    let step: Step = .slice(Int(parts[0]), Int(parts[1]))
                    steps.append(recursiveBracket ? .scan(step) : step)
                } else {
                    let parts = token.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    let indices = parts.compactMap { Int32($0).map(Int.init) }
                    guard !indices.isEmpty, indices.count == parts.count else { throw ReaderError.configuration("JSONPath 过滤器或索引不合法") }
                    steps.append(recursiveBracket ? .scan(.index(indices)) : .index(indices))
                }
                recursiveBracket = false
            } else { throw ReaderError.configuration("JSONPath 语法不合法") }
            guard steps.count <= 64 else { throw ReaderError.unsupported("JSONPath 超过 64 层") }
        }
        return steps
    }

    static func isDefinite(_ steps: [Step]) -> Bool {
        if isRootScan(steps), let position = steps.firstIndex(where: { if case .function = $0 { return true }; return false }) {
            return isDefinite(Array(steps.dropFirst(position)))
        }
        return steps.enumerated().allSatisfy { position, step in
            switch step {
            case .key, .function: return true
            case .keys(let names): return names.count == 1 || position == steps.count - 1
            case .index(let indices): return indices.count == 1
            default: return false
            }
        }
    }
    private static func isRootScan(_ steps: [Step]) -> Bool {
        steps.first.map { step -> Bool in
            switch step { case .deep, .scan, .filter(_, true): return true; default: return false }
        } ?? false
    }

    /// Reads balanced function arguments, retaining nested paths, strings and regex character classes.
    static func group(_ chars: [Character], index: inout Int, open: Character, close: Character, regexAware: Bool = true) throws -> String {
        let start = index; var stack: [Character] = []; var quote: Character?; var escaped = false
        var regex = false, characterClass = false; var previous: Character?
        while index < chars.count {
            let c = chars[index]
            if escaped { escaped = false }
            else if c == "\\", quote != nil || regex { escaped = true }
            else if let q = quote { if c == q { quote = nil } }
            else if regex {
                if c == "[" { characterClass = true }
                else if c == "]" { characterClass = false }
                else if c == "/", !characterClass { regex = false }
            } else if c == "'" || c == "\"" { quote = c }
            else if regexAware, c == "/", previous == "~" { regex = true }
            else if c == "[" || c == "(" || c == "{" { stack.append(c) }
            else if c == "]" || c == ")" || c == "}" {
                let expected: Character = c == "]" ? "[" : c == ")" ? "(" : "{"
                guard stack.popLast() == expected else { throw ReaderError.configuration("JSONPath 参数括号不匹配") }
                if stack.isEmpty {
                    guard chars[start] == open, c == close else { throw ReaderError.configuration("JSONPath 参数不合法") }
                    index += 1; return String(chars[(start + 1)..<(index - 1)])
                }
            }
            guard stack.count <= 32 else { throw ReaderError.unsupported("JSONPath 参数嵌套超过 32 层") }
            if !c.isWhitespace { previous = c }
            index += 1
        }
        throw ReaderError.configuration("JSONPath 参数未闭合")
    }

    static func query(_ path: String, in root: Any, cache: JSONPathCache? = nil, order: JSONMapOrder? = nil) throws -> [Any] {
        try query(steps: cache?.steps(path) ?? parse(path), in: root, originalRoot: root, budget: JSONPathBudget(order: order))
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

    static func query(steps: [Step], in root: Any, originalRoot: Any, budget: JSONPathBudget, terminal: Bool = true,
                      upstreamIndex: Int? = nil, leafPrevious: Step? = nil, suppressIndexedObjectLeaf: Bool = false) throws -> [Any] {
        try budget.enter(); defer { budget.leave() }
        // Jayway rewrites a root scan followed by a function into a root function with the scan as its parameter.
        if isRootScan(steps),
           let position = steps.firstIndex(where: { if case .function = $0 { return true }; return false }),
           case .function(let function) = steps[position] {
            let rewritten = try function.replacingArguments(with: Array(steps.prefix(position)))
            return try query(steps: [.function(rewritten)] + steps.dropFirst(position + 1), in: root, originalRoot: originalRoot, budget: budget)
        }
        let definite = isDefinite(steps)
        func acceptsObjectLeaf(_ position: Int) -> Bool {
            guard terminal, position == 0, position == steps.count - 1, let index = upstreamIndex else { return true }
            guard !suppressIndexedObjectLeaf else { return false }
            let previous = leafPrevious ?? steps.dropLast().last
            if case .index(let indices) = previous { return indices == [index] }
            if case .scan(.index(let indices)) = previous { return indices == [index] }
            return false
        }
        var values: [Any] = [root]
        for (position, step) in steps.enumerated() {
            var next: [Any] = []
            let scanTarget: Step?
            switch step {
            case .deep(let key): scanTarget = key == "*" ? .wildcard : .key(key)
            case .scan(let target): scanTarget = target
            default: scanTarget = nil
            }
            if let target = scanTarget {
                let tail = Array(steps.dropFirst(position + 1))
                for value in values {
                    try scanStep(value, step: target, tail: tail, terminal: terminal, root: originalRoot,
                                 depth: 0, budget: budget, leafPrevious: leafPrevious ?? steps.dropLast().last,
                                 suppressIndexedObjectLeaf: suppressIndexedObjectLeaf, into: &next)
                }
                return next
            }
            for value in values {
                try budget.consume()
                switch step {
                case .key(let key): if acceptsObjectLeaf(position), let child = (value as? [String: Any])?[key] { try append(child, into: &next) }
                case .keys(let keys):
                    if let object = value as? [String: Any] {
                        if terminal && position == steps.count - 1 {
                            let merged = NSMutableDictionary()
                            for key in keys { if let child = object[key] { merged[key] = child } }
                            budget.order?.register(merged, keys: keys.filter { object[$0] != nil })
                            try append(merged, into: &next)
                        } else {
                            for key in keys { if let child = object[key] { try append(child, into: &next) } }
                        }
                    }
                case .wildcard:
                    if let array = value as? [Any] {
                        guard array.count <= 10000 - next.count else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
                        next += array
                    } else if acceptsObjectLeaf(position), let object = value as? [String: Any] {
                        guard object.count <= 10000 - next.count else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
                        next += try budget.keys(value).compactMap { object[$0] }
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
                        let start: Int, end: Int
                        if let from, let to {
                            start = max(-array.count, from)
                            end = min(array.count, to)
                        } else if let from {
                            start = max(0, from < 0 ? array.count + from : from); end = array.count
                        } else {
                            start = 0; end = min(array.count, (to ?? 0) < 0 ? array.count + (to ?? 0) : (to ?? 0))
                        }
                        if start < end {
                            for index in start..<end {
                                try budget.consume()
                                let resolved = index < 0 ? array.count + index : index
                                if resolved >= 0 && resolved < array.count { try append(array[resolved], into: &next) }
                            }
                        }
                    }
                case .deep, .scan: break // Evaluated with their continuation above.
                case .function(let function):
                    do {
                        let output = try function.evaluate(value, root: originalRoot, budget: budget)
                        try append(output, into: &next)
                    }
                    catch let error as JSONPathFunction.IndexError { if definite && upstreamIndex == nil { throw error } }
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

    private static func scanStep(_ value: Any, step: Step, tail: [Step], terminal: Bool, root: Any, depth: Int,
                                 budget: JSONPathBudget, leafPrevious: Step?, suppressIndexedObjectLeaf: Bool,
                                 into result: inout [Any]) throws {
        try budget.consume()
        guard depth < 64 else { throw ReaderError.unsupported("JSONPath 递归超过 64 层") }
        let matches: Bool
        switch step {
        case .key(let key): matches = (value as? [String: Any])?[key] != nil
        case .keys: matches = value is [String: Any]
        case .index, .slice: matches = value is [Any]
        case .wildcard: matches = value is [Any] || value is [String: Any]
        default: matches = false
        }
        var accepted = matches
        if case .keys(let keys) = step, let object = value as? [String: Any], terminal && tail.isEmpty {
            accepted = keys.allSatisfy { object[$0] != nil }
        }
        if accepted {
            if let array = value as? [Any], !tail.isEmpty {
                // Original scan applies the continuation to every child, carrying its real array index.
                for (index, child) in array.enumerated() {
                    for found in try query(steps: tail, in: child, originalRoot: root, budget: budget, terminal: terminal,
                                           upstreamIndex: index, leafPrevious: leafPrevious,
                                           suppressIndexedObjectLeaf: suppressIndexedObjectLeaf) { try append(found, into: &result) }
                }
            } else {
                for child in try query(steps: [step] + tail, in: value, originalRoot: root, budget: budget, terminal: terminal) {
                    try append(child, into: &result)
                }
            }
        }
        if let object = value as? [String: Any] {
            for name in try budget.keys(value) { try scanStep(object[name]!, step: step, tail: tail, terminal: terminal, root: root, depth: depth + 1, budget: budget, leafPrevious: leafPrevious, suppressIndexedObjectLeaf: suppressIndexedObjectLeaf, into: &result) }
        } else if let array = value as? [Any] {
            for child in array { try scanStep(child, step: step, tail: tail, terminal: terminal, root: root, depth: depth + 1, budget: budget, leafPrevious: leafPrevious, suppressIndexedObjectLeaf: suppressIndexedObjectLeaf, into: &result) }
        }
    }
    private static func append(_ value: Any, into result: inout [Any]) throws {
        guard result.count < 10000 else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
        result.append(value)
    }
    private static func scan(_ value: Any, predicate: JSONPathPredicate, root: Any, depth: Int,
                             budget: JSONPathBudget, into result: inout [Any]) throws {
        try budget.consume()
        guard depth < 64, result.count <= 10000 else { throw ReaderError.unsupported("JSONPath 递归过滤超限") }
        if let object = value as? [String: Any] {
            if try predicate.matches(value, root: root, budget: budget) { try append(value, into: &result) }
            for key in try budget.keys(value) { try scan(object[key]!, predicate: predicate, root: root, depth: depth + 1, budget: budget, into: &result) }
        } else if let array = value as? [Any] {
            if try predicate.matches(value, root: root, budget: budget) {
                for child in array { if try predicate.matches(child, root: root, budget: budget) { try append(child, into: &result) } }
            }
            for child in array { try scan(child, predicate: predicate, root: root, depth: depth + 1, budget: budget, into: &result) }
        }
    }
}
