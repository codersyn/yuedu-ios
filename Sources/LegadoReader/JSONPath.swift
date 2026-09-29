import Foundation

/// Strict JSONPath subset: child, quoted key, wildcard, recursive key,
/// index, index union and half-open slices. Unknown syntax throws.
enum JSONPath {
    enum Step { case key(String), deep(String), wildcard, index([Int]), slice(Int?, Int?) }
    static func parse(_ input: String) throws -> [Step] {
        var path = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.lowercased().hasPrefix("@json:") { path = String(path.dropFirst(6)) }
        if !path.hasPrefix("$") {
            path = (path.hasPrefix("[") || path.hasPrefix(".") ? "$" : "$.") + path
        }
        let chars = Array(path); var i = 1; var steps: [Step] = []
        while i < chars.count {
            if chars[i] == "." {
                i += 1; var deep = false
                if i < chars.count, chars[i] == "." { deep = true; i += 1 }
                let start = i
                while i < chars.count && chars[i] != "." && chars[i] != "[" { i += 1 }
                let key = String(chars[start..<i])
                guard !key.isEmpty, key == "*" || key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else {
                    throw ReaderError.unsupported("JSONPath 属性／函数")
                }
                steps.append(deep ? .deep(key) : key == "*" ? .wildcard : .key(key))
            } else if chars[i] == "[" {
                i += 1; let start = i; var quote: Character?; var escaped = false
                while i < chars.count {
                    let c = chars[i]
                    if escaped { escaped = false; i += 1; continue }
                    if c == "\\", quote != nil { escaped = true; i += 1; continue }
                    if let q = quote { if c == q { quote = nil } }
                    else if c == "'" || c == "\"" { quote = c }
                    else if c == "]" { break }
                    i += 1
                }
                guard i < chars.count, quote == nil else { throw ReaderError.unsupported("JSONPath 未闭合") }
                let token = String(chars[start..<i]).trimmingCharacters(in: .whitespaces); i += 1
                if token == "*" { steps.append(.wildcard) }
                else if token.first == "\"", token.last == "\"",
                        let key = try? JSONSerialization.jsonObject(with: Data(token.utf8), options: [.fragmentsAllowed]) as? String {
                    steps.append(.key(key))
                } else if token.first == "'", token.last == "'", token.count >= 2 {
                    let key = String(token.dropFirst().dropLast())
                    guard !key.contains("'") && !key.contains("\\") else { throw ReaderError.unsupported("JSONPath 单引号转义") }
                    steps.append(.key(key))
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
            } else { throw ReaderError.unsupported("JSONPath 语法") }
            guard steps.count <= 64 else { throw ReaderError.unsupported("JSONPath 超过 64 层") }
        }
        return steps
    }

    static func query(_ path: String, in root: Any) throws -> [Any] {
        try query(steps: parse(path), in: root)
    }

    /// An existing empty array is different from a missing key or wrong response schema.
    static func selectsEmptyArray(_ path: String, in root: Any) throws -> Bool {
        let steps = try parse(path)
        let values = try query(steps: steps, in: root)
        if !values.isEmpty, values.allSatisfy({ ($0 as? [Any])?.isEmpty == true }) { return true }
        guard let last = steps.last else { return false }
        switch last {
        case .wildcard, .index, .slice:
            let parents = try query(steps: Array(steps.dropLast()), in: root)
            return !parents.isEmpty && parents.allSatisfy { ($0 as? [Any])?.isEmpty == true }
        default: return false
        }
    }

    private static func query(steps: [Step], in root: Any) throws -> [Any] {
        var values: [Any] = [root]
        for step in steps {
            var next: [Any] = []
            for value in values {
                switch step {
                case .key(let key): if let child = (value as? [String: Any])?[key] { next.append(child) }
                case .wildcard:
                    if let array = value as? [Any] { next += array }
                    else if let object = value as? [String: Any] { next += object.keys.sorted().compactMap { object[$0] } }
                case .index(let indices):
                    if let array = value as? [Any] {
                        for index in indices {
                            let resolved = index < 0 ? array.count + index : index
                            if resolved >= 0 && resolved < array.count { next.append(array[resolved]) }
                        }
                    }
                case .slice(let from, let to):
                    if let array = value as? [Any] {
                        func resolve(_ index: Int) -> Int { max(0, min(array.count, index < 0 ? array.count + index : index)) }
                        let start = resolve(from ?? 0), end = resolve(to ?? array.count)
                        if start < end { next += array[start..<end] }
                    }
                case .deep(let key): try descend(value, key: key, depth: 0, into: &next)
                }
                guard next.count <= 10000 else { throw ReaderError.unsupported("JSONPath 结果超过 10000 项") }
            }
            values = next
        }
        return values
    }
    private static func descend(_ value: Any, key: String, depth: Int, into result: inout [Any]) throws {
        guard depth < 64, result.count <= 10000 else { throw ReaderError.unsupported("JSONPath 递归超限") }
        if let object = value as? [String: Any] {
            for name in object.keys.sorted() {
                let child = object[name]!
                if key == "*" || key == name { result.append(child) }
                try descend(child, key: key, depth: depth + 1, into: &result)
            }
        } else if let array = value as? [Any] {
            for child in array {
                if key == "*" { result.append(child) }
                try descend(child, key: key, depth: depth + 1, into: &result)
            }
        }
    }
}
