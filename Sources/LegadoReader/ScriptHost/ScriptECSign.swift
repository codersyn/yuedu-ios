import Foundation
import CryptoKit
import Security

/// Java EC signing keys use PKCS8 / X509 envelopes; Security uses uncompressed X9.63 points.
final class ScriptECSign: ScriptAsymmetricObject {
    private enum Curve: CaseIterable {
        case p256, p384, p521
        var size: Int { self == .p256 ? 32 : self == .p384 ? 48 : 66 }
        var oid: Data {
            switch self {
            case .p256: return Data([0x2a,0x86,0x48,0xce,0x3d,0x03,0x01,0x07])
            case .p384: return Data([0x2b,0x81,0x04,0x00,0x22])
            case .p521: return Data([0x2b,0x81,0x04,0x00,0x23])
            }
        }
        func point(for scalar: Data) throws -> Data {
            guard scalar.count == size else { throw ScriptCryptoError.invalid }
            do {
                switch self {
                case .p256: return try P256.Signing.PrivateKey(rawRepresentation: scalar).publicKey.x963Representation
                case .p384: return try P384.Signing.PrivateKey(rawRepresentation: scalar).publicKey.x963Representation
                case .p521: return try P521.Signing.PrivateKey(rawRepresentation: scalar).publicKey.x963Representation
                }
            } catch { throw ScriptCryptoError.invalid }
        }
    }
    private static let ecOID = Data([0x2a,0x86,0x48,0xce,0x3d,0x02,0x01])
    let keyAlgorithm = "EC"
    private let algorithm: SecKeyAlgorithm
    private var privateKey: SecKey?
    private var publicKey: SecKey?
    private var privateDER = Data()
    private var publicDER = Data()

    init(_ name: String, generateKeys: Bool = true) throws {
        switch name.uppercased().replacingOccurrences(of: "-", with: "") {
        case "SHA1WITHECDSA": algorithm = .ecdsaSignatureMessageX962SHA1
        case "SHA224WITHECDSA": algorithm = .ecdsaSignatureMessageX962SHA224
        case "SHA256WITHECDSA": algorithm = .ecdsaSignatureMessageX962SHA256
        case "SHA384WITHECDSA": algorithm = .ecdsaSignatureMessageX962SHA384
        case "SHA512WITHECDSA": algorithm = .ecdsaSignatureMessageX962SHA512
        case "NONEWITHECDSA": algorithm = .ecdsaSignatureDigestX962
        default: throw ReaderError.unsupported("签名算法尚未实现：" + name)
        }
        // Hutool's default EC factory selects P-256. This does not create a Keychain item.
        guard generateKeys else { return }
        let generated = P256.Signing.PrivateKey()
        let scalar = generated.rawRepresentation, point = generated.publicKey.x963Representation
        privateKey = try Self.key(point + scalar, privateKey: true)
        publicKey = try Self.key(point, privateKey: false)
        privateDER = Self.wrap(scalar, curve: .p256, privateKey: true)
        publicDER = Self.wrap(point, curve: .p256, privateKey: false)
    }

    private static func key(_ bytes: Data, privateKey: Bool) throws -> SecKey {
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(bytes as CFData, [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: privateKey ? kSecAttrKeyClassPrivate : kSecAttrKeyClassPublic] as CFDictionary, &error) else {
            throw ScriptCryptoError.invalid
        }
        return key
    }

    private static func wrap(_ bytes: Data, curve: Curve, privateKey: Bool) -> Data {
        let algorithm = ScriptKeyDER.tlv(0x30, ScriptKeyDER.tlv(6, ecOID) + ScriptKeyDER.tlv(6, curve.oid))
        let payload = privateKey
            ? ScriptKeyDER.tlv(2, Data([0])) + algorithm + ScriptKeyDER.tlv(4,
                ScriptKeyDER.tlv(0x30, ScriptKeyDER.tlv(2, Data([1])) + ScriptKeyDER.tlv(4, bytes)))
            : algorithm + ScriptKeyDER.tlv(3, Data([0]) + bytes)
        return ScriptKeyDER.tlv(0x30, payload)
    }

    func setKey(_ data: Data, privateKey: Bool) throws {
        let outer = try ScriptKeyDER.parts(data)
        guard outer.count == 1, outer[0].0 == 0x30 else { throw ScriptCryptoError.invalid }
        let fields = try ScriptKeyDER.parts(outer[0].1)
        let offset = privateKey ? 1 : 0
        guard fields.count == (privateKey ? 3 : 2), fields[offset].0 == 0x30,
              !privateKey || (fields[0].0 == 2 && fields[0].1 == Data([0])) else { throw ScriptCryptoError.invalid }
        let identifier = try ScriptKeyDER.parts(fields[offset].1)
        guard identifier.count == 2, identifier[0].0 == 6, identifier[0].1 == Self.ecOID else { throw ScriptCryptoError.invalid }
        guard identifier[1].0 == 6 else { throw ReaderError.unsupported("EC 显式曲线参数尚未实现") }
        guard let curve = Curve.allCases.first(where: { $0.oid == identifier[1].1 }) else {
            throw ReaderError.unsupported("EC 签名曲线尚未实现")
        }
        let value = fields[offset + 1]
        if privateKey {
            guard value.0 == 4 else { throw ScriptCryptoError.invalid }
            let inner = try ScriptKeyDER.parts(value.1)
            guard inner.count == 1, inner[0].0 == 0x30 else { throw ScriptCryptoError.invalid }
            let secret = try ScriptKeyDER.parts(inner[0].1)
            guard secret.count >= 2, secret[0].0 == 2, secret[0].1 == Data([1]), secret[1].0 == 4 else { throw ScriptCryptoError.invalid }
            let scalar = secret[1].1, point = try curve.point(for: scalar)
            var seen = Set<UInt8>()
            for (tag, contents) in secret.dropFirst(2) {
                guard seen.insert(tag).inserted else { throw ScriptCryptoError.invalid }
                if tag == 0xa0 {
                    guard contents == ScriptKeyDER.tlv(6, curve.oid) else { throw ScriptCryptoError.invalid }
                } else if tag == 0xa1 {
                    guard contents == ScriptKeyDER.tlv(3, Data([0]) + point) else { throw ScriptCryptoError.invalid }
                } else { throw ScriptCryptoError.invalid }
            }
            let key = try Self.key(point + scalar, privateKey: true)
            self.privateKey = key; privateDER = Self.wrap(scalar, curve: curve, privateKey: true)
        } else {
            guard value.0 == 3, value.1.first == 0 else { throw ScriptCryptoError.invalid }
            let point = Data(value.1.dropFirst())
            guard point.count == 1 + 2 * curve.size, point.first == 4 else { throw ScriptCryptoError.invalid }
            let key = try Self.key(point, privateKey: false)
            publicKey = key; publicDER = Self.wrap(point, curve: curve, privateKey: false)
        }
    }

    func encoded(privateKey: Bool) throws -> Data {
        guard (privateKey ? self.privateKey : publicKey) != nil else { throw ScriptCryptoError.invalid }
        return privateKey ? privateDER : publicDER
    }
    func sign(_ data: Data) throws -> Data {
        guard let privateKey else { throw ScriptCryptoError.invalid }
        guard data.count <= 1024 * 1024 else { throw ReaderError.unsupported("签名数据超过限制") }
        if algorithm == .ecdsaSignatureDigestX962, data.count > 64 { throw ScriptCryptoError.failed }
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(privateKey, algorithm, data as CFData, &error) else { throw ScriptCryptoError.failed }
        return signature as Data
    }
    func verify(_ data: Data, signature: Data) throws -> Bool {
        guard let publicKey else { throw ScriptCryptoError.invalid }
        guard data.count <= 1024 * 1024, signature.count <= 16384 else { throw ReaderError.unsupported("签名数据超过限制") }
        if algorithm == .ecdsaSignatureDigestX962, data.count > 64 { throw ScriptCryptoError.failed }
        // Hutool propagates malformed DER as a crypto error. A valid but incorrect signature returns false.
        do {
            let outer = try ScriptKeyDER.parts(signature)
            guard outer.count == 1, outer[0].0 == 0x30 else { throw ScriptCryptoError.failed }
            let values = try ScriptKeyDER.parts(outer[0].1)
            guard values.count == 2, values.allSatisfy({ $0.0 == 2 && !$0.1.isEmpty }) else { throw ScriptCryptoError.failed }
        } catch { throw ScriptCryptoError.failed }
        var error: Unmanaged<CFError>?
        return SecKeyVerifySignature(publicKey, algorithm, data as CFData, signature as CFData, &error)
    }
}
