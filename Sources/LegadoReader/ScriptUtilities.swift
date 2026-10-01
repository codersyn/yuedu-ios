import Foundation
import CryptoKit
import CommonCrypto

enum ScriptUtilities {
    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
    static func unhex(_ input: String) throws -> Data {
        let chars = Array(input.filter { !$0.isWhitespace })
        guard chars.count % 2 == 0 else { throw ReaderError.unsupported("十六进制字节长度必须为偶数") }
        var data = Data(); data.reserveCapacity(chars.count / 2)
        for i in stride(from: 0, to: chars.count, by: 2) {
            guard let byte = UInt8(String(chars[i...i + 1]), radix: 16) else { throw ReaderError.unsupported("十六进制字符无效") }
            data.append(byte)
        }
        return data
    }
    static func call(_ method: String, input: String, option: String) throws -> String {
        guard input.utf8.count <= 2 * 1024 * 1024, option.utf8.count <= 1024 else { throw ReaderError.unsupported("宿主工具参数超过大小限制") }
        let value: Any
        switch method {
        case "md5Encode", "md5Encode16":
            let digest = hex(Data(Insecure.MD5.hash(data: Data(input.utf8))))
            value = method == "md5Encode16" ? String(digest.dropFirst(8).prefix(16)) : digest
        case "hexEncodeToString": value = hex(Data(input.utf8))
        case "hexDecodeToString":
            guard let text = String(data: try unhex(input), encoding: .utf8) else { throw ReaderError.encoding }
            value = text
        case "hexDecodeToByteArray": value = try unhex(input).map { Int(Int8(bitPattern: $0)) }
        case "base64DecodeToByteArray":
            guard let data = Data(base64Encoded: input.filter { !$0.isWhitespace }) else { throw ReaderError.unsupported("Base64 字符无效") }
            value = data.map { Int(Int8(bitPattern: $0)) }
        case "strToBytes":
            guard let data = input.data(using: try ReaderRequest.encoding(option.isEmpty ? "utf-8" : option)) else { throw ReaderError.encoding }
            value = data.map { Int(Int8(bitPattern: $0)) }
        case "bytesToStr":
            guard let bytes = try JSONSerialization.jsonObject(with: Data(input.utf8)) as? [Int],
                  bytes.allSatisfy({ (-128...255).contains($0) }) else { throw ReaderError.unsupported("字节数组格式或范围无效") }
            let data = Data(bytes.map { UInt8(truncatingIfNeeded: $0) })
            let encoding = try ReaderRequest.encoding(option.isEmpty ? "utf-8" : option)
            if encoding == .utf8 { value = String(decoding: data, as: UTF8.self) }
            else {
                guard let text = String(data: data, encoding: encoding) else { throw ReaderError.encoding }
                value = text
            }
        case "aesBase64Decode", "aesBase64DecodeToString":
            guard let args = try JSONSerialization.jsonObject(with: Data(option.utf8)) as? [String], args.count == 3,
                  let inputData = Data(base64Encoded: input.filter { !$0.isWhitespace }) else { throw ReaderError.unsupported("AES 参数或 Base64 无效") }
            let plain = try decryptAES(inputData, key: Data(args[0].utf8), transformation: args[1], iv: Data(args[2].utf8))
            if method == "aesBase64Decode" { value = plain.map { Int(Int8(bitPattern: $0)) } }
            else {
                guard let text = String(data: plain, encoding: .utf8) else { throw ReaderError.encoding }
                value = text
            }
        case "randomUUID": value = UUID().uuidString.lowercased()
        case "timeFormat", "timeFormatUTC":
            guard let milliseconds = Double(input), milliseconds.isFinite,
                  milliseconds >= -62135596800000, milliseconds <= 253402300799000 else { throw ReaderError.unsupported("时间戳超出可格式化范围") }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.dateFormat = "yyyy/MM/dd HH:mm"
            if method == "timeFormatUTC" {
                guard let args = try JSONSerialization.jsonObject(with: Data(option.utf8)) as? [Any], args.count == 2,
                      let format = args[0] as? String, !format.isEmpty, format.count <= 256,
                      let offset = args[1] as? Int, (-18...18).contains(offset),
                      let zone = TimeZone(secondsFromGMT: offset * 3600) else { throw ReaderError.unsupported("UTC 日期格式或时区无效") }
                formatter.dateFormat = format; formatter.timeZone = zone
            }
            value = formatter.string(from: Date(timeIntervalSince1970: milliseconds / 1000))
        default: throw ReaderError.unsupported("宿主工具 \(method)")
        }
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        guard data.count <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("宿主工具返回值超过大小限制") }
        return String(decoding: data, as: UTF8.self)
    }

    private static func decryptAES(_ data: Data, key: Data, transformation: String, iv: Data) throws -> Data {
        let normalized = transformation.uppercased()
        let parts = (normalized == "AES" || normalized.isEmpty ? "AES/ECB/PKCS5PADDING" : normalized).split(separator: "/")
        guard parts.count == 3, parts[0] == "AES", ["ECB", "CBC"].contains(String(parts[1])),
              ["PKCS5PADDING", "PKCS7PADDING", "NOPADDING"].contains(String(parts[2])),
              [16, 24, 32].contains(key.count), data.count % 16 == 0,
              parts[1] == "CBC" ? iv.count == 16 : iv.isEmpty else { throw ReaderError.unsupported("AES 模式、密钥、IV 或字节长度无效") }
        var options: CCOptions = parts[1] == "ECB" ? CCOptions(kCCOptionECBMode) : 0
        if parts[2] != "NOPADDING" { options |= CCOptions(kCCOptionPKCS7Padding) }
        let capacity = data.count + kCCBlockSizeAES128
        var output = Data(count: capacity); var count = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            key.withUnsafeBytes { keyBytes in
                iv.withUnsafeBytes { ivBytes in
                    data.withUnsafeBytes { inputBytes in
                        CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), options,
                            keyBytes.baseAddress, key.count, iv.isEmpty ? nil : ivBytes.baseAddress,
                            inputBytes.baseAddress, data.count, outputBytes.baseAddress, capacity, &count)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw ReaderError.unsupported("AES 解密失败或填充不匹配") }
        output.count = count
        return output
    }
}
