import Foundation
import CryptoKit
import CommonCrypto

enum ScriptDigests {
    static func call(_ method: String, text: String, options: [String]) throws -> String {
        let keyed = method.hasPrefix("HMac")
        guard options.count == (keyed ? 2 : 1) else { throw ReaderError.configuration("摘要／HMac 参数数量无效") }
        let data = Data(text.utf8)
        let algorithm = options[0].uppercased().replacingOccurrences(of: "-", with: "")
        let bytes: Data
        if keyed {
            let hash: CCHmacAlgorithm; let length: Int
            switch algorithm {
            case "HMACMD5": hash = CCHmacAlgorithm(kCCHmacAlgMD5); length = 16
            case "HMACSHA1": hash = CCHmacAlgorithm(kCCHmacAlgSHA1); length = 20
            case "HMACSHA224": hash = CCHmacAlgorithm(kCCHmacAlgSHA224); length = 28
            case "HMACSHA256": hash = CCHmacAlgorithm(kCCHmacAlgSHA256); length = 32
            case "HMACSHA384": hash = CCHmacAlgorithm(kCCHmacAlgSHA384); length = 48
            case "HMACSHA512": hash = CCHmacAlgorithm(kCCHmacAlgSHA512); length = 64
            default: throw ReaderError.unsupported("HMac 算法 " + options[0])
            }
            let key = Data(options[1].utf8)
            guard !key.isEmpty else { throw ReaderError.configuration("HMac 字符串密钥不能为空") }
            var output = Data(count: length)
            output.withUnsafeMutableBytes { destination in
                key.withUnsafeBytes { keyBytes in
                    data.withUnsafeBytes { input in
                        CCHmac(hash, keyBytes.baseAddress, key.count, input.baseAddress, data.count, destination.baseAddress)
                    }
                }
            }
            bytes = output
        } else {
            switch algorithm {
            case "MD5": bytes = Data(Insecure.MD5.hash(data: data))
            case "SHA", "SHA1": bytes = Data(Insecure.SHA1.hash(data: data))
            case "SHA224":
                var output = Data(count: 28)
                _ = output.withUnsafeMutableBytes { destination in
                    data.withUnsafeBytes { input in
                        CC_SHA224(input.baseAddress, CC_LONG(data.count), destination.bindMemory(to: UInt8.self).baseAddress)
                    }
                }
                bytes = output
            case "SHA256": bytes = Data(SHA256.hash(data: data))
            case "SHA384": bytes = Data(SHA384.hash(data: data))
            case "SHA512": bytes = Data(SHA512.hash(data: data))
            default: throw ReaderError.unsupported("摘要算法 " + options[0])
            }
        }
        return method == "digestHex" || method == "HMacHex"
            ? bytes.map { String(format: "%02x", $0) }.joined() : bytes.base64EncodedString()
    }
}
