import Foundation
import CoreFoundation

enum ScriptCodecs {
    enum DecodingError: Error, LocalizedError {
        case invalidBase64(String)
        var errorDescription: String? {
            switch self {
            case .invalidBase64(let detail): return "Base64 数据无法可靠解码：" + detail + "。数据可能来自规则或网站响应，原因需确认。"
            }
        }
    }
    static func integer(_ value: Any, name: String) throws -> Int {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
              number.doubleValue >= Double(Int32.min), number.doubleValue <= Double(Int32.max) else {
            throw ReaderError.configuration(name + " 需要 32 位整数")
        }
        return number.intValue
    }

    private static func digit(_ byte: UInt8, urlSafe: Bool, both: Bool = false) -> Int? {
        switch byte {
        case 65...90: return Int(byte - 65)
        case 97...122: return Int(byte - 97) + 26
        case 48...57: return Int(byte - 48) + 52
        case 43 where !urlSafe || both, 45 where urlSafe || both: return 62
        case 47 where !urlSafe || both, 95 where urlSafe || both: return 63
        default: return nil
        }
    }

    /// The text overload uses Hutool's permissive alphabet; numeric flags use Android's decoder.
    static func decode(_ text: String, flags: Int? = nil) throws -> Data {
        var output = Data(); var bits = 0; var count = 0
        var secondPadding = false; var ended = false
        for byte in text.utf8 {
            if let digit = digit(byte, urlSafe: ((flags ?? 0) & 8) != 0, both: flags == nil) {
                guard !ended, !secondPadding else { throw DecodingError.invalidBase64("填充之后出现数据") }
                bits = (bits << 6) | digit; count += 1
                if count == 4 {
                    output.append(UInt8((bits >> 16) & 255)); output.append(UInt8((bits >> 8) & 255)); output.append(UInt8(bits & 255))
                    bits = 0; count = 0
                }
            } else if byte == 61, flags != nil {
                if secondPadding { secondPadding = false; ended = true }
                else if !ended, count == 2 {
                    output.append(UInt8((bits >> 4) & 255)); count = 0; secondPadding = true
                } else if !ended, count == 3 {
                    output.append(UInt8((bits >> 10) & 255)); output.append(UInt8((bits >> 2) & 255)); count = 0; ended = true
                } else { throw DecodingError.invalidBase64("填充位置或数量无效") }
            }
        }
        guard !secondPadding, flags == nil || count != 1 else { throw DecodingError.invalidBase64("数据或填充不完整") }
        if count == 2 { output.append(UInt8((bits >> 4) & 255)) }
        else if count == 3 { output.append(UInt8((bits >> 10) & 255)); output.append(UInt8((bits >> 2) & 255)) }
        return output
    }

    static func encode(_ data: Data, flags: Int = 2) -> String {
        var text = data.base64EncodedString()
        if flags & 8 != 0 { text = text.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_") }
        if flags & 1 != 0 { text = text.replacingOccurrences(of: "=", with: "") }
        guard flags & 2 == 0, !text.isEmpty else { return text }
        let bytes = Array(text.utf8); let separator = flags & 4 == 0 ? "\n" : "\r\n"
        return stride(from: 0, to: bytes.count, by: 76).map {
            String(decoding: bytes[$0..<min($0 + 76, bytes.count)], as: UTF8.self) + separator
        }.joined()
    }

    static func formEncode(_ text: String, charset: String) throws -> String {
        _ = try ReaderRequest.encoding(charset)
        func safe(_ scalar: UnicodeScalar) -> Bool {
            let n = scalar.value
            return (65...90).contains(n) || (97...122).contains(n) || (48...57).contains(n) || [45,46,95,42].contains(n)
        }
        var result = ""; var run = ""
        func flush() throws {
            if run.isEmpty { return }
            let data = try ReaderRequest.encoded(run, charset: charset)
            guard result.utf8.count + data.count * 3 <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("表单编码返回值超过大小限制") }
            result += data.map { String(format: "%%%02X", $0) }.joined(); run = ""
        }
        for scalar in text.unicodeScalars {
            if safe(scalar) || scalar.value == 32 {
                try flush()
                if scalar.value == 32 { result.append("+") }
                else { result.unicodeScalars.append(scalar) }
            } else { run.unicodeScalars.append(scalar) }
        }
        try flush()
        return result
    }
}
