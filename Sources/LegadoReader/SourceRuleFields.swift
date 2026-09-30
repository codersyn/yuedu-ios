import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

/// Legado's stage deserializers accept an object or its JSON string representation.
enum SourceRuleFields {
    static func group(_ source: SourceRecord, _ name: String) throws -> [String: Any] {
        guard let value = source.fields[name], !(value is NSNull) else { return [:] }
        if let object = value as? [String: Any] { return object }
        if let text = value as? String {
            do {
                if let object = try SourceRuleJSON.decode(text) as? [String: Any] { return object }
            } catch { throw ReaderError.rule(name, error) }
        }
        throw ReaderError.configuration(name + " 必须是对象或对象的 JSON 字符串")
    }

    static func string(_ source: SourceRecord, _ group: String, _ key: String) throws -> String {
        guard let value = try self.group(source, group)[key], !(value is NSNull) else { return "" }
        guard let text = value as? String else { throw ReaderError.configuration(group + "." + key + " 必须是字符串") }
        return text
    }
}
