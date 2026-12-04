import Foundation
import CoreFoundation
import LegadoImport

/// Functions of the pinned Jayway parser. Arguments are data/paths, never executable JS.
struct JSONPathFunction {
    struct IndexError: LocalizedError {
        let errorDescription: String? = "JSONPath 序列索引超出响应数组，原因待确认"
    }
    enum Argument { case literal(Any), path([JSONPath.Step]) }
    static let names: Set<String> = ["avg", "stddev", "sum", "min", "max", "concat", "length", "size", "append", "keys", "first", "last", "index"]
    let name: String
    let arguments: [Argument]

    init(name: String, arguments text: String, depth: Int) throws {
        guard Self.names.contains(name) else { throw ReaderError.configuration("原 JSONPath 解析器没有函数：" + name) }
        self.name = name
        var arguments: [Argument] = []
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let tokens = RuleSyntax.split(text, by: ",")
            guard tokens.count <= 256 else { throw ReaderError.unsupported("JSONPath 函数参数超过 256 项") }
            for token in tokens {
                let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.hasPrefix("$") || value.hasPrefix("@") {
                    arguments.append(.path(try JSONPath.parse("$" + value.dropFirst(), depth: depth)))
                } else if value.first == "\"" || value.first == "{" || value.first == "-" || value.first?.isNumber == true {
                    arguments.append(.literal(try SourceRuleJSON.decode(value, fragmentsAllowed: true)))
                } else if value.hasPrefix("[") {
                    // This version's argument tokenizer does not recognize '[' as a JSON value start.
                    // The provider receives the remaining unquoted text, rather than a JSON array.
                    let remainder = String(value.dropFirst()).trimmingCharacters(in: .whitespaces)
                    if remainder.first?.isNumber == true || remainder.first == "-" { arguments.append(.literal(remainder)) }
                    else { throw ReaderError.unsupported("JSONPath 数组函数参数的原宽松解码行为待对照") }
                } else if ["true", "false", "null"].contains(value) || value.first == "'" {
                    // Unrecognized starts are ignored by this version's original tokenizer.
                    continue
                } else { throw ReaderError.configuration("JSONPath 函数参数不符合原解析器语法") }
            }
        }
        self.arguments = arguments
    }
    private init(name: String, arguments: [Argument]) { self.name = name; self.arguments = arguments }
    func replacingArguments(with steps: [JSONPath.Step]) throws -> JSONPathFunction {
        JSONPathFunction(name: name, arguments: [.path(steps)])
    }

    func evaluate(_ model: Any, root: Any, budget: JSONPathBudget) throws -> Any {
        try budget.consume()
        func argument(_ value: Argument) throws -> Any {
            switch value {
            case .literal(let literal): return literal
            case .path(let steps):
                let values = try JSONPath.query(steps: steps, in: root, originalRoot: root, budget: budget)
                if JSONPath.isDefinite(steps) {
                    guard let value = values.first else { throw ReaderError.empty("JSONPath 函数参数路径未匹配") }
                    return value
                }
                return values
            }
        }
        switch name {
        case "length", "size":
            if let first = arguments.first {
                guard case .path(let steps) = first else { throw ReaderError.empty("JSONPath length 参数需要路径") }
                if !steps.contains(where: { if case .function = $0 { return true }; return false }) {
                    let values = try JSONPath.query(steps: steps + [.wildcard], in: model, originalRoot: model, budget: budget,
                                                    suppressIndexedObjectLeaf: true)
                    // Its cached original definiteness survives adding the wildcard.
                    let inner: Any = JSONPath.isDefinite(steps) ? (values.first ?? NSNull()) : values
                    if let array = inner as? [Any] { return array.count }
                } else if let array = try argument(first) as? [Any] { return array.count }
            }
            return (model as? [Any])?.count ?? (model as? [String: Any])?.count as Any? ?? NSNull()
        case "keys": return model is [String: Any] ? JSONPathKeySet(values: try budget.keys(model)) : NSNull()
        case "append":
            guard var array = model as? [Any] else { return model }
            guard array.count + arguments.count <= 10000 else { throw ReaderError.unsupported("JSONPath append 超过 10000 项") }
            let additions = try arguments.map { try argument($0) }
            if let mutable = model as? NSMutableArray {
                for value in additions {
                    try Self.rejectCycle(value, target: mutable, budget: budget, depth: 0)
                }
                for value in additions { try budget.consume(); mutable.add(value) }
                return mutable
            }
            for value in additions { try budget.consume(); array.append(value) }
            return array
        case "first", "last", "index":
            guard let array = model as? [Any] else { throw ReaderError.empty("JSONPath 序列函数输入不是数组") }
            var index: Int
            if name == "first" { index = 0 }
            else if name == "last" {
                guard !array.isEmpty else { throw ReaderError.empty("JSONPath last 输入是空数组") }
                index = array.count - 1
            }
            else {
                guard let first = arguments.first else { throw IndexError() }
                guard let number = try argument(first) as? NSNumber,
                      CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
                      number.doubleValue >= Double(Int32.min), number.doubleValue <= Double(Int32.max) else {
                    throw ReaderError.empty("JSONPath index 参数缺失或不是有效整数")
                }
                index = number.intValue
                if index < 0 {
                    index += array.count
                    guard index >= 0 else { throw ReaderError.empty("JSONPath 负索引超出响应数组") }
                }
            }
            guard index >= 0 && index < array.count else { throw IndexError() }
            return array[index]
        case "concat":
            var text = ""; var bytes = 0
            func add(_ value: String) throws {
                try budget.consume()
                bytes += value.utf8.count
                guard bytes <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("JSONPath concat 超过 8 MiB") }
                text += value
            }
            for value in (model as? [Any]) ?? [] { if let string = value as? String { try add(string) } }
            for value in arguments {
                let resolved = try argument(value)
                for element in (resolved as? [Any]) ?? [resolved] where !(element is NSNull) { try add(try JSONPathText.description(element, budget: budget)) }
            }
            return text
        default:
            var numbers: [Double] = []
            func consume(_ values: [Any]) throws {
                for value in values {
                    try budget.consume()
                    if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
                        guard number.doubleValue.isFinite else { throw ReaderError.empty("JSONPath 聚合输入不是有限数字") }
                        guard numbers.count < 10000 else { throw ReaderError.unsupported("JSONPath 聚合超过 10000 项") }
                        numbers.append(number.doubleValue)
                    }
                }
            }
            try consume((model as? [Any]) ?? [])
            for value in arguments {
                let resolved = try argument(value); try consume((resolved as? [Any]) ?? [resolved])
            }
            guard !numbers.isEmpty else { throw ReaderError.empty("JSONPath 聚合没有数字，响应需确认") }
            let sum = numbers.reduce(0, +)
            let result: Double
            switch name {
            case "sum": result = sum
            case "avg": result = sum / Double(numbers.count)
            case "min": result = numbers.min()!
            case "max": result = numbers.max()!
            case "stddev": result = sqrt(numbers.reduce(0) { $0 + $1 * $1 } / Double(numbers.count) - sum * sum / Double(numbers.count) / Double(numbers.count))
            default: throw ReaderError.configuration("原 JSONPath 函数不存在")
            }
            guard result.isFinite else { throw ReaderError.unsupported("JSONPath 聚合产生非有限数值") }
            return result
        }
    }
    private static func rejectCycle(_ value: Any, target: NSMutableArray, budget: JSONPathBudget, depth: Int) throws {
        try budget.consume()
        guard depth < 64 else { throw ReaderError.unsupported("JSONPath append 结构超过 64 层") }
        if let array = value as? NSArray {
            guard array !== target else { throw ReaderError.unsupported("JSONPath append 会产生循环结构") }
            for child in array { try rejectCycle(child, target: target, budget: budget, depth: depth + 1) }
        } else if let object = value as? NSDictionary {
            for child in object.allValues { try rejectCycle(child, target: target, budget: budget, depth: depth + 1) }
        }
    }
}
