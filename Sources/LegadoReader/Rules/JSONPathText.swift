import Foundation
import CoreFoundation

/// The original key-set view is neither a JSON array nor a List.
struct JSONPathKeySet { let values: [String] }

/// AnalyzeByJSonPath converts only the outer List to lines. Its elements keep
/// the provider's JSONArray, ordered Map and scalar toString() semantics.
enum JSONPathText {
    static func strings(_ values: [Any], steps: [JSONPath.Step], order: JSONMapOrder?) throws -> [String] {
        let selected: [Any]
        if JSONPath.isDefinite(steps), let first = values.first {
            selected = (first as? [Any]) ?? [first]
        } else { selected = values }
        var writer = Writer(order: order)
        return try selected.map { try writer.description($0, depth: 0) }
    }
    static func description(_ value: Any, budget: JSONPathBudget) throws -> String {
        var writer = Writer(order: budget.order)
        return try writer.description(value, depth: 0)
    }
    private struct Writer {
        let order: JSONMapOrder?
        var nodes = 0
        var bytes = 0
        private let deadline = ProcessInfo.processInfo.systemUptime + 2
        mutating func check(_ depth: Int) throws {
            nodes += 1
            guard depth < 64, nodes <= 100_000, ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("JSON 文本转换超过结构或时间限制") }
        }
        mutating func emit(_ text: String) throws -> String {
            bytes += text.utf8.count
            guard bytes <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("JSON 文本转换超过 8 MiB") }
            return text
        }
        func keys(_ value: Any) throws -> [String] {
            try order?.keys(value) ?? (value as? [String: Any])?.keys.sorted() ?? []
        }
        mutating func description(_ value: Any, depth: Int) throws -> String {
            try check(depth)
            if value is NSNull { return try emit("null") }
            if let text = value as? String { return try emit(text) }
            if let set = value as? JSONPathKeySet { return try emit("[" + set.values.joined(separator: ", ") + "]") }
            if let number = value as? NSNumber { return try emit(Self.number(number)) }
            if let object = value as? [String: Any] {
                var fields: [String] = []
                for key in try keys(value) {
                    if let child = object[key] { fields.append(key + "=" + (try description(child, depth: depth + 1))) }
                }
                return try emit("{" + fields.joined(separator: ", ") + "}")
            }
            if value is [Any] { return try json(value, depth: depth + 1) }
            throw ReaderError.unsupported("JSON 原对象文本类型尚未实现")
        }
        mutating func json(_ value: Any, depth: Int) throws -> String {
            try check(depth)
            if value is NSNull { return try emit("null") }
            if let text = value as? String {
                return try emit(String(decoding: JSONSerialization.data(withJSONObject: text,
                    options: [.fragmentsAllowed]), as: UTF8.self))
            }
            if let number = value as? NSNumber { return try emit(Self.number(number)) }
            if let array = value as? [Any] {
                return try emit("[" + array.map { try json($0, depth: depth + 1) }.joined(separator: ",") + "]")
            }
            if let object = value as? [String: Any] {
                var fields: [String] = []
                for key in try keys(value) {
                    if let child = object[key] {
                        let name = try json(key, depth: depth + 1)
                        fields.append(name + ":" + (try json(child, depth: depth + 1)))
                    }
                }
                return try emit("{" + fields.joined(separator: ",") + "}")
            }
            throw ReaderError.unsupported("JSON 集合不能作为普通 JSON 文本序列化")
        }
        private static func number(_ value: NSNumber) -> String {
            if CFGetTypeID(value) == CFBooleanGetTypeID() { return value.boolValue ? "true" : "false" }
            let type = String(cString: value.objCType)
            guard type == "d" || type == "f" else { return value.stringValue }
            let number = value.doubleValue
            let text = legacyScientific(number) ?? String(number)
            guard number != 0, abs(number) < 0.001 || abs(number) >= 10_000_000 else { return text }
            let pieces = text.lowercased().split(separator: "e")
            let sign = text.hasPrefix("-") ? "-" : ""
            let mantissa = String(pieces[0]).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            let point = mantissa.firstIndex(of: ".") ?? mantissa.endIndex
            let pointPosition = mantissa.distance(from: mantissa.startIndex, to: point)
            let digits = mantissa.filter { $0 != "." }
            let leading = digits.prefix { $0 == "0" }.count
            var significant = String(digits.dropFirst(leading))
            while significant.count > 1, significant.last == "0" { significant.removeLast() }
            let exponent = pointPosition - leading - 1 + (pieces.count > 1 ? Int(pieces[1]) ?? 0 : 0)
            return sign + String(significant.prefix(1)) + "." + (significant.count == 1 ? "0" : String(significant.dropFirst())) + "E" + String(exponent)
        }
        private static func legacyScientific(_ value: Double) -> String? {
            // JDK 17 requires a shortest decimal strictly inside the adjacent
            // midpoints. Swift may use the endpoint (notably 1e23). Decimal can
            // compare these integer binary values exactly within 37 digits.
            guard abs(value) >= 10_000_000 else { return nil }
            func exact(_ number: Double) -> Decimal? {
                let bits = abs(number).bitPattern
                let exponent = Int((bits >> 52) & 0x7ff) - 1023 - 52
                guard exponent >= 0, exponent <= 69 else { return nil }
                var decimal = Decimal((bits & 0x000f_ffff_ffff_ffff) | 0x0010_0000_0000_0000)
                for _ in 0..<exponent { decimal *= 2 }
                return decimal
            }
            let positive = abs(value)
            guard let current = exact(positive), let lower = exact(positive.nextDown), let upper = exact(positive.nextUp) else { return nil }
            let low = lower + current, high = current + upper
            for precision in 2...17 {
                let text = String(format: "%.*e", precision - 1, positive)
                guard let candidate = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
                if candidate * 2 > low, candidate * 2 < high { return value < 0 ? "-" + text : text }
            }
            return nil
        }
    }
}
