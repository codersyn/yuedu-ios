import Foundation

/// JCA signatures begin without keys; Hutool factories keep their original defaults.
final class ScriptJavaSignature {
    let algorithm: String
    private let crypto: ScriptAsymmetricObject
    private var state = 0
    private var message = Data()
    init(_ algorithm: String) throws {
        self.algorithm = algorithm
        if algorithm.uppercased().hasSuffix("WITHECDSA") { crypto = try ScriptECSign(algorithm, generateKeys: false) }
        else { crypto = try ScriptRSA(algorithm, signature: true, generateKeys: false) }
    }
    static func key(_ data: Data, algorithm: String, privateKey: Bool) throws -> Data {
        guard data.count <= 16384 else { throw ReaderError.unsupported("Java DER 密钥超过 16 KiB") }
        let crypto: ScriptAsymmetricObject
        switch algorithm.uppercased() {
        case "EC": crypto = try ScriptECSign("SHA256withECDSA", generateKeys: false)
        case "RSA": crypto = try ScriptRSA("SHA256withRSA", signature: true, generateKeys: false)
        default: throw ReaderError.unsupported("KeyFactory 算法尚未实现：" + algorithm)
        }
        try crypto.setKey(data, privateKey: privateKey)
        return try crypto.encoded(privateKey: privateKey)
    }
    func initialize(_ data: Data, algorithm: String, signing: Bool) throws {
        guard data.count <= 16384 else { throw ReaderError.unsupported("Java DER 密钥超过 16 KiB") }
        guard algorithm.uppercased() == crypto.keyAlgorithm else { throw ScriptCryptoError.invalid }
        try crypto.setKey(data, privateKey: signing)
        state = signing ? 1 : 2; message = Data()
    }
    func update(_ data: Data) throws {
        guard state != 0 else { throw ScriptCryptoError.invalid }
        guard message.count + data.count <= 1024 * 1024 else { throw ReaderError.unsupported("Signature 累计输入超过 1 MiB") }
        message.append(data)
    }
    func sign() throws -> Data {
        guard state == 1 else { throw ScriptCryptoError.invalid }
        let result = try crypto.sign(message)
        message = Data(); return result
    }
    func verify(_ signature: Data) throws -> Bool {
        guard state == 2 else { throw ScriptCryptoError.invalid }
        if let rsa = crypto as? ScriptRSA, signature.count != (try rsa.signatureSize()) { message = Data(); throw ScriptCryptoError.failed }
        let result = try crypto.verify(message, signature: signature)
        message = Data(); return result
    }
}
