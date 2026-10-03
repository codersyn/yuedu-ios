import Foundation
import Security

/// Bounded DER envelope handling. The original setters take PKCS8 / X509 bytes, not PEM or Base64 text.
enum ScriptKeyDER {
    static let rsa = Data([0x30,0x0d,0x06,0x09,0x2a,0x86,0x48,0x86,0xf7,0x0d,0x01,0x01,0x01,0x05,0x00])
    static func tlv(_ tag: UInt8, _ bytes: Data) -> Data {
        var length = bytes.count; var encoded = [UInt8]()
        repeat { encoded.insert(UInt8(length & 255), at: 0); length >>= 8 } while length > 0
        return Data([tag]) + (bytes.count < 128 ? Data([UInt8(bytes.count)]) : Data([0x80 | UInt8(encoded.count)] + encoded)) + bytes
    }
    static func parts(_ data: Data) throws -> [(UInt8, Data)] {
        let bytes = Array(data); var cursor = 0; var output: [(UInt8, Data)] = []
        guard bytes.count <= 16384 else { throw ScriptCryptoError.invalid }
        while cursor < bytes.count {
            guard cursor + 2 <= bytes.count, output.count < 16 else { throw ScriptCryptoError.invalid }
            let tag = bytes[cursor]; let first = bytes[cursor + 1]; cursor += 2
            var length = Int(first)
            if first >= 128 {
                let n = Int(first & 127)
                guard (1...3).contains(n), cursor + n <= bytes.count else { throw ScriptCryptoError.invalid }
                length = 0
                for _ in 0..<n { length = length * 256 + Int(bytes[cursor]); cursor += 1 }
            }
            guard length <= bytes.count - cursor else { throw ScriptCryptoError.invalid }
            output.append((tag, Data(bytes[cursor..<cursor + length]))); cursor += length
        }
        return output
    }
    static func unwrap(_ data: Data, privateKey: Bool) throws -> Data {
        let outer = try parts(data)
        guard outer.count == 1, outer[0].0 == 0x30 else { throw ScriptCryptoError.invalid }
        let values = try parts(outer[0].1)
        if privateKey {
            guard values.count >= 3, values[0].0 == 2, values[0].1 == Data([0]), values[1].0 == 0x30,
                  tlv(0x30, values[1].1) == rsa, values[2].0 == 4 else { throw ScriptCryptoError.invalid }
            return values[2].1
        }
        guard values.count == 2, values[0].0 == 0x30, tlv(0x30, values[0].1) == rsa,
              values[1].0 == 3, values[1].1.first == 0 else { throw ScriptCryptoError.invalid }
        return Data(values[1].1.dropFirst())
    }
    static func wrap(_ bytes: Data, privateKey: Bool) -> Data {
        tlv(0x30, privateKey ? tlv(2, Data([0])) + rsa + tlv(4, bytes) : rsa + tlv(3, Data([0]) + bytes))
    }
}

protocol ScriptAsymmetricObject: AnyObject {
    var keyAlgorithm: String { get }
    func setKey(_ data: Data, privateKey: Bool) throws
    func encoded(privateKey: Bool) throws -> Data
    func sign(_ data: Data) throws -> Data
    func verify(_ data: Data, signature: Data) throws -> Bool
}

final class ScriptRSA: ScriptAsymmetricObject {
    let keyAlgorithm = "RSA"
    private var privateKey: SecKey?
    private var publicKey: SecKey?
    let algorithm: String
    let signAlgorithm: SecKeyAlgorithm?
    private let md5Signature: Bool
    private let encryption: SecKeyAlgorithm
    private let padding: String
    var encryptBlockSize = -1
    var decryptBlockSize = -1
    init(_ algorithm: String, signature: Bool, generateKeys: Bool = true) throws {
        self.algorithm = algorithm
        md5Signature = signature && algorithm.uppercased() == "MD5WITHRSA"
        if signature {
            switch algorithm.uppercased().replacingOccurrences(of: "-", with: "") {
            case "SHA1WITHRSA": signAlgorithm = .rsaSignatureMessagePKCS1v15SHA1
            case "SHA224WITHRSA": signAlgorithm = .rsaSignatureMessagePKCS1v15SHA224
            case "SHA256WITHRSA": signAlgorithm = .rsaSignatureMessagePKCS1v15SHA256
            case "SHA384WITHRSA": signAlgorithm = .rsaSignatureMessagePKCS1v15SHA384
            case "SHA512WITHRSA": signAlgorithm = .rsaSignatureMessagePKCS1v15SHA512
            case "NONEWITHRSA": signAlgorithm = .rsaSignatureDigestPKCS1v15Raw
            case "MD5WITHRSA" where md5Signature: signAlgorithm = .rsaSignatureDigestPKCS1v15Raw
            default: throw ReaderError.unsupported("签名算法尚未实现：" + algorithm)
            }
            padding = "PKCS1PADDING"; encryption = .rsaEncryptionPKCS1
        } else {
            signAlgorithm = nil
            let parts = algorithm.uppercased().split(separator: "/").map(String.init)
            guard parts == ["RSA"] || (parts.count == 3 && parts[0] == "RSA" && ["ECB", "NONE"].contains(parts[1])) else {
                throw ReaderError.unsupported("非对称加密算法尚未实现：" + algorithm)
            }
            padding = parts.count == 1 ? "PKCS1PADDING" : parts[2]
            switch padding {
            case "PKCS1PADDING": encryption = .rsaEncryptionPKCS1
            case "NOPADDING": encryption = .rsaEncryptionRaw
            case "OAEPPADDING", "OAEPWITHSHA1ANDMGF1PADDING", "OAEPWITHSHA-1ANDMGF1PADDING": encryption = .rsaEncryptionOAEPSHA1
            default: throw ReaderError.unsupported("RSA 填充尚未实现：" + padding)
            }
        }
        guard generateKeys else { return }
        var error: Unmanaged<CFError>?
        guard let generated = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 1024] as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(generated) else { throw ScriptCryptoError.failed }
        privateKey = generated; self.publicKey = publicKey
    }
    func setKey(_ data: Data, privateKey: Bool) throws {
        let bytes = try ScriptKeyDER.unwrap(data, privateKey: privateKey)
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(bytes as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: privateKey ? kSecAttrKeyClassPrivate : kSecAttrKeyClassPublic] as CFDictionary, &error),
              (64...1024).contains(SecKeyGetBlockSize(key)) else { throw ScriptCryptoError.invalid }
        if privateKey { self.privateKey = key } else { publicKey = key }
    }
    func encoded(privateKey: Bool) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let key = privateKey ? self.privateKey : publicKey else { throw ScriptCryptoError.invalid }
        guard let data = SecKeyCopyExternalRepresentation(key, &error) else { throw ScriptCryptoError.failed }
        return ScriptKeyDER.wrap(data as Data, privateKey: privateKey)
    }
    func sign(_ data: Data) throws -> Data {
        guard let signAlgorithm, let privateKey else { throw ScriptCryptoError.invalid }
        let message = try signatureMessage(data)
        var error: Unmanaged<CFError>?
        guard let value = SecKeyCreateSignature(privateKey, signAlgorithm, message as CFData, &error) else { throw ScriptCryptoError.failed }
        return value as Data
    }
    private func signatureMessage(_ data: Data) throws -> Data {
        guard md5Signature else { return data }
        let identifier = ScriptKeyDER.tlv(6, Data([0x2a,0x86,0x48,0x86,0xf7,0x0d,2,5])) + ScriptKeyDER.tlv(5, Data())
        return ScriptKeyDER.tlv(0x30, ScriptKeyDER.tlv(0x30, identifier) + ScriptKeyDER.tlv(4, try ScriptDigests.digest(data, algorithm: "MD5")))
    }
    func verify(_ data: Data, signature: Data) throws -> Bool {
        guard let signAlgorithm, let publicKey else { throw ScriptCryptoError.invalid }
        let message = try signatureMessage(data)
        var error: Unmanaged<CFError>?
        if signAlgorithm == .rsaSignatureDigestPKCS1v15Raw {
            // macOS 12 Security faults on an empty raw-PKCS1 message. Recover the
            // public RSA representative and compare the complete type-1 block.
            let block = SecKeyGetBlockSize(publicKey)
            guard message.count <= block - 11, signature.count == block else { return false }
            let expected = Data([0, 1]) + Data(repeating: 255, count: block - message.count - 3) + Data([0]) + message
            guard let recovered = SecKeyCreateEncryptedData(publicKey, .rsaEncryptionRaw, signature as CFData, &error) else { return false }
            return recovered as Data == expected
        }
        return SecKeyVerifySignature(publicKey, signAlgorithm, message as CFData, signature as CFData, &error)
    }
    var usesOAEP: Bool { padding.contains("OAEP") }
    var usesNoPadding: Bool { padding == "NOPADDING" }
    func blockSize(usePublicKey: Bool) throws -> Int {
        guard let key = usePublicKey ? publicKey : privateKey else { throw ScriptCryptoError.invalid }
        return SecKeyGetBlockSize(key)
    }
    func inputLimit(encrypt: Bool, usePublicKey: Bool) throws -> Int {
        let size = try blockSize(usePublicKey: usePublicKey)
        return encrypt ? size - (usesOAEP ? 42 : usesNoPadding ? 0 : 11) : size
    }
    func crypt(_ data: Data, encrypt: Bool, usePublicKey: Bool, processEmpty: Bool = false) throws -> Data {
        guard signAlgorithm == nil, data.count <= 1024 * 1024 else { throw ScriptCryptoError.invalid }
        // Hutool AsymmetricCrypto leaves the block size unset unless explicitly changed.
        let configured = encrypt ? encryptBlockSize : decryptBlockSize
        let size = configured < 0 ? max(data.count, 1) : configured
        guard size > 0, size <= 1024 * 1024, data.count / size <= 4096 else { throw ScriptCryptoError.invalid }
        guard let key = usePublicKey ? publicKey : privateKey else { throw ScriptCryptoError.invalid }
        let block = SecKeyGetBlockSize(key)
        var output = Data()
        for start in stride(from: 0, to: max(data.count, processEmpty ? 1 : 0), by: size) {
            var input = Data(data[start..<min(start + size, data.count)])
            var error: Unmanaged<CFError>?
            let result: CFData?
            if encrypt && usePublicKey { result = SecKeyCreateEncryptedData(key, encryption, input as CFData, &error) }
            else if !encrypt && !usePublicKey {
                // Security's PKCS1 path can return substitute plaintext
                // for invalid padding. JCE instead reports BadPaddingException.
                result = SecKeyCreateDecryptedData(key, padding == "PKCS1PADDING" ? .rsaEncryptionRaw : encryption, input as CFData, &error)
            }
            else {
                guard padding == "PKCS1PADDING" || padding == "NOPADDING" else { throw ScriptCryptoError.invalid }
                if encrypt {
                    if padding == "PKCS1PADDING" {
                        guard input.count <= block - 11 else { throw ScriptCryptoError.failed }
                        input = Data([0, 1]) + Data(repeating: 255, count: block - input.count - 3) + Data([0]) + input
                    } else {
                        guard input.count <= block else { throw ScriptCryptoError.failed }
                        input = Data(count: block - input.count) + input
                    }
                    result = SecKeyCreateSignature(key, .rsaSignatureRaw, input as CFData, &error)
                } else { result = SecKeyCreateEncryptedData(key, .rsaEncryptionRaw, input as CFData, &error) }
            }
            guard let result else { throw ScriptCryptoError.failed }
            var plain = result as Data
            if !encrypt && padding == "PKCS1PADDING" {
                let bytes = Array(plain)
                guard bytes.count == block, bytes[0] == 0, bytes[1] == (usePublicKey ? 1 : 2),
                      let end = bytes.dropFirst(2).firstIndex(of: 0), end >= 10,
                      !usePublicKey || bytes[2..<end].allSatisfy({ $0 == 255 }) else { throw ScriptCryptoError.failed }
                plain = Data(bytes.dropFirst(end + 1))
            }
            output.append(plain)
        }
        return output
    }
    func signatureSize() throws -> Int {
        guard let publicKey else { throw ScriptCryptoError.invalid }
        return SecKeyGetBlockSize(publicKey)
    }
}
