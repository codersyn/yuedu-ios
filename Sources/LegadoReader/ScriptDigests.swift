import Foundation
import CryptoKit
import CommonCrypto

enum ScriptDigests {
    static func digest(_ data: Data, algorithm: String) throws -> Data {
        let normalized = algorithm.uppercased().replacingOccurrences(of: "-", with: "")
        if normalized == "MD5" { return Data(Insecure.MD5.hash(data: data)) }
        let size: Int
        switch normalized {
        case "SHA", "SHA1": size = 20
        case "SHA224": size = 28
        case "SHA256": size = 32
        case "SHA384": size = 48
        case "SHA512": size = 64
        default: throw ReaderError.unsupported("摘要算法 " + algorithm)
        }
        var result = Data(count: size)
        result.withUnsafeMutableBytes { output in
            data.withUnsafeBytes { input in
                let out = output.bindMemory(to: UInt8.self).baseAddress
                switch normalized {
                case "SHA", "SHA1": _ = CC_SHA1(input.baseAddress, CC_LONG(data.count), out)
                case "SHA224": _ = CC_SHA224(input.baseAddress, CC_LONG(data.count), out)
                case "SHA256": _ = CC_SHA256(input.baseAddress, CC_LONG(data.count), out)
                case "SHA384": _ = CC_SHA384(input.baseAddress, CC_LONG(data.count), out)
                default: _ = CC_SHA512(input.baseAddress, CC_LONG(data.count), out)
                }
            }
        }
        return result
    }
    static func hmac(_ data: Data, key: Data, algorithm: String) throws -> Data {
        let hash: CCHmacAlgorithm; let length: Int
        switch algorithm.uppercased().replacingOccurrences(of: "-", with: "") {
        case "HMACMD5": hash = CCHmacAlgorithm(kCCHmacAlgMD5); length = 16
        case "HMACSHA1": hash = CCHmacAlgorithm(kCCHmacAlgSHA1); length = 20
        case "HMACSHA224": hash = CCHmacAlgorithm(kCCHmacAlgSHA224); length = 28
        case "HMACSHA256": hash = CCHmacAlgorithm(kCCHmacAlgSHA256); length = 32
        case "HMACSHA384": hash = CCHmacAlgorithm(kCCHmacAlgSHA384); length = 48
        case "HMACSHA512": hash = CCHmacAlgorithm(kCCHmacAlgSHA512); length = 64
        default: throw ReaderError.unsupported("HMac 算法 " + algorithm)
        }
        guard !key.isEmpty else { throw ScriptCryptoError.invalid }
        var output = Data(count: length)
        output.withUnsafeMutableBytes { destination in
            key.withUnsafeBytes { keyBytes in
                data.withUnsafeBytes { input in CCHmac(hash, keyBytes.baseAddress, key.count, input.baseAddress, data.count, destination.baseAddress) }
            }
        }
        return output
    }
    static func call(_ method: String, text: String, options: [String]) throws -> String {
        let keyed = method.hasPrefix("HMac")
        guard options.count == (keyed ? 2 : 1) else { throw ReaderError.configuration("摘要／HMac 参数数量无效") }
        let data = Data(text.utf8)
        let bytes: Data
        if keyed {
            let key = Data(options[1].utf8)
            do { bytes = try hmac(data, key: key, algorithm: options[0]) }
            catch ScriptCryptoError.invalid { throw ReaderError.configuration("HMac 字符串密钥不能为空") }
        } else {
            bytes = try digest(data, algorithm: options[0])
        }
        return method == "digestHex" || method == "HMacHex"
            ? bytes.map { String(format: "%02x", $0) }.joined() : bytes.base64EncodedString()
    }
}
