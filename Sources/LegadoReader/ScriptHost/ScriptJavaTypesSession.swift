import Foundation

/// Per-VM codec budget for explicit Java/Android classes, without a Java VM.
final class ScriptJavaTypesSession {
    private var calls = 0
    private var bytes = 0
    // Codec work belongs to the current rule, independently of a retained library.
    func beginEvaluation() { calls = 0; bytes = 0 }
    func call(_ method: String, _ payload: String) throws -> String {
        guard payload.utf8.count <= 8 * 1024 * 1024, calls < 128,
              bytes + payload.utf8.count <= 16 * 1024 * 1024 else {
            throw ReaderError.unsupported("Java 类型调用次数或累计参数超过限制")
        }
        calls += 1; bytes += payload.utf8.count
        guard let args = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [Any],
              let first = args.first else { throw ScriptCryptoError.invalid }
        let input = try ScriptCryptoSession.data(first)
        guard input.count <= 1024 * 1024 else { throw ReaderError.unsupported("Java 类型输入超过 1 MiB") }
        let output: Data
        switch method {
        case "secretKey":
            guard args.count == 2, let algorithm = args[1] as? String else { throw ScriptCryptoError.invalid }
            let length: Int
            switch algorithm.uppercased() {
            case "DES": length = 8
            case "DESEDE": length = 24
            default: throw ReaderError.unsupported("SecretKeyFactory 算法尚未实现：" + algorithm)
            }
            guard input.count >= length else { throw ScriptCryptoError.invalid }
            output = Data(input.prefix(length).map { b in
                let high = b & 254
                return high | (high.nonzeroBitCount % 2 == 0 ? 1 : 0)
            })
        case "base64.encode", "base64.decode":
            guard args.count == 2 else { throw ScriptCryptoError.invalid }
            let flags = try ScriptCodecs.integer(args[1], name: "Base64 flags")
            if method == "base64.encode" { output = Data(ScriptCodecs.encode(input, flags: flags).utf8) }
            else { output = try ScriptCodecs.decode(String(decoding: input, as: UTF8.self), flags: flags) }
        case "java64.encode":
            guard args.count == 4, let url = args[1] as? Bool, let mime = args[2] as? Bool,
                  let unpadded = args[3] as? Bool else { throw ScriptCryptoError.invalid }
            var text = ScriptCodecs.encode(input, flags: 2 | (url ? 8 : 0) | (unpadded ? 1 : 0))
            if mime {
                let raw = Array(text.utf8)
                text = stride(from: 0, to: raw.count, by: 76).map {
                    String(decoding: raw[$0..<min($0 + 76, raw.count)], as: UTF8.self)
                }.joined(separator: "\r\n")
            }
            output = Data(text.utf8)
        case "java64.decode":
            guard args.count == 3, let url = args[1] as? Bool, let mime = args[2] as? Bool else { throw ScriptCryptoError.invalid }
            output = try Self.decodeJava(input, url: url, mime: mime)
        default: throw ReaderError.unsupported("Java 类型接口尚未实现：" + method)
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: ScriptCryptoSession.signed(output)), as: UTF8.self)
    }

    private static func decodeJava(_ data: Data, url: Bool, mime: Bool) throws -> Data {
        func digit(_ b: UInt8) -> Int? {
            switch b {
            case 65...90: return Int(b - 65)
            case 97...122: return Int(b - 97) + 26
            case 48...57: return Int(b - 48) + 52
            case 43 where !url, 45 where url: return 62
            case 47 where !url, 95 where url: return 63
            default: return nil
            }
        }
        var output = Data(), group = 0, count = 0, padding = 0, required = 0
        for b in data {
            guard padding != 1 || required != 2 || b == 61 else { throw ScriptCodecs.DecodingError.invalidBase64("双填充不连续") }
            if let n = digit(b) {
                guard padding == 0 else { throw ScriptCodecs.DecodingError.invalidBase64("填充之后出现数据") }
                group = group << 6 | n; count += 1
                if count == 4 {
                    output.append(UInt8(group >> 16 & 255)); output.append(UInt8(group >> 8 & 255)); output.append(UInt8(group & 255))
                    group = 0; count = 0
                }
            } else if b == 61 {
                if padding == 0 {
                    guard count == 2 || count == 3 else { throw ScriptCodecs.DecodingError.invalidBase64("填充位置无效") }
                    required = count == 2 ? 2 : 1
                    if count == 2 { output.append(UInt8(group >> 4 & 255)) }
                    else { output.append(UInt8(group >> 10 & 255)); output.append(UInt8(group >> 2 & 255)) }
                    count = 0
                } else if padding >= required && !mime { throw ScriptCodecs.DecodingError.invalidBase64("填充数量无效") }
                padding += 1
            } else if !mime { throw ScriptCodecs.DecodingError.invalidBase64("字符不属于所选 Base64 字母表") }
        }
        guard padding == 0 ? count != 1 : padding >= required else { throw ScriptCodecs.DecodingError.invalidBase64("数据或填充不完整") }
        if count == 2 { output.append(UInt8(group >> 4 & 255)) }
        else if count == 3 { output.append(UInt8(group >> 10 & 255)); output.append(UInt8(group >> 2 & 255)) }
        return output
    }
}
