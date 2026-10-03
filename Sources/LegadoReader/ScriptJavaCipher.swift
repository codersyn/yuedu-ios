import Foundation
import CommonCrypto

protocol ScriptCipher: AnyObject {
    var transformation: String { get }
    var blockSize: Int { get }
    var iv: Data? { get }
    func parameterSnapshot() throws -> (algorithm: String, configuration: [String: Any])?
    func initialize(operation: Int, key: Data, keyAlgorithm: String, configuration: [String: Any]?, privateKey: Bool?) throws
    func outputSize(_ length: Int) throws -> Int
    func updateAAD(_ data: Data) throws
    func update(_ data: Data) throws -> Data?
    func finish(_ data: Data, keyOperation: Bool) throws -> Data
    func write(_ data: Data, capacity: Int, final: Bool) throws -> Data
    func wrap(_ data: Data) throws -> Data
    func unwrap(_ data: Data) throws -> Data
}

/// Bounded JCE-style cipher state. A failed init cannot keep using a previous key.
final class ScriptJavaCipher: ScriptCipher {
    let transformation: String
    private let descriptor: ScriptSymmetricCrypto
    private var cipher: ScriptSymmetricCrypto?
    private var cryptor: CCCryptorRef?
    private var pending = Data()
    private var decryptInput = Data()
    private var authenticated = Data()
    private var inputCount = 0
    private var encrypt = true
    private var operation = 0
    private var vector: Data?
    private var produced = 0
    private let gcm: Bool
    private var lastEncryption: (key: Data, iv: Data)?
    init(_ transformation: String) throws {
        self.transformation = transformation
        descriptor = try ScriptSymmetricCrypto(transformation, key: nil, iv: nil)
        gcm = transformation.uppercased().contains("/GCM/")
    }
    deinit { release() }
    private func release() { if let cryptor { CCCryptorRelease(cryptor) }; cryptor = nil }
    var blockSize: Int { descriptor.blockSize }
    var iv: Data? { vector }
    func parameterSnapshot() throws -> (algorithm: String, configuration: [String: Any])? {
        guard gcm || descriptor.mode != CCMode(kCCModeECB) else { return nil }
        // The provider creates a fresh parameter snapshot before init without changing getIV.
        let nonce = try vector ?? ScriptSymmetricCrypto.random(gcm ? 12 : blockSize)
        let family = transformation.split(separator: "/").first!.uppercased()
        let algorithm = gcm ? "GCM" : family == "DESEDE" ? "DESede" : family == "BLOWFISH" ? "Blowfish" : family
        return (algorithm, ["kind":gcm ? "GCM" : "IV", "iv":ScriptCryptoSession.signed(nonce), "tag":gcm ? 128 : NSNull()])
    }
    func invalidate() { release(); cipher = nil; pending = Data(); decryptInput = Data(); authenticated = Data(); inputCount = 0; produced = 0; vector = nil; operation = 0 }
    func updateAAD(_ data: Data) throws {
        guard operation == 1 || operation == 2, cipher != nil, gcm, inputCount == 0 else { throw ScriptCryptoError.invalid }
        guard authenticated.count + data.count <= 1024 * 1024 else { throw ReaderError.unsupported("GCM AAD 累计超过 1 MiB") }
        authenticated.append(data)
    }
    func outputSize(_ length: Int) throws -> Int {
        guard let cipher, length >= 0 else { throw ScriptCryptoError.invalid }
        guard inputCount + length <= 1024 * 1024 else { throw ReaderError.unsupported("Cipher 输出估算超过 1 MiB 输入") }
        let total = inputCount + length
        if gcm { return encrypt ? total - produced + 16 : max(0, total - 16) }
        let remaining = total - produced
        if encrypt && cipher.padding != "NOPADDING" {
            let extra = blockSize - total % blockSize
            return remaining + (cipher.padding == "ZEROPADDING" && extra == blockSize ? 0 : extra)
        }
        return remaining
    }
    func initialize(operation: Int, key: Data, keyAlgorithm: String, configuration: [String: Any]?, privateKey: Bool?) throws {
        invalidate()
        guard configuration?["kind"] as? String != "OAEP" else { throw ScriptCryptoError.invalid }
        try initialize(operation: operation, key: key, keyAlgorithm: keyAlgorithm,
            iv: try configuration.map { try ScriptCryptoSession.data($0["iv"] as Any) },
            tagBits: configuration?["tag"] as? Int, privateKey: privateKey)
    }
    func initialize(operation: Int, key: Data, keyAlgorithm: String, iv: Data?, tagBits: Int?, privateKey: Bool? = nil) throws {
        invalidate()
        guard (1...4).contains(operation), privateKey == nil else { throw ScriptCryptoError.invalid }
        let family = transformation.split(separator: "/").first!.uppercased()
        guard family == keyAlgorithm.uppercased() else { throw ScriptCryptoError.invalid }
        let lengths: [Int]
        switch family {
        case "AES": lengths = [16,24,32]
        case "DES": lengths = [8]
        case "DESEDE": lengths = [24]
        case "BLOWFISH": lengths = Array(4...56)
        default: throw ReaderError.unsupported("Cipher 密钥算法尚未实现：" + family)
        }
        guard lengths.contains(key.count) else { throw ScriptCryptoError.invalid }
        let candidate = try ScriptSymmetricCrypto(transformation, key: key, iv: iv)
        encrypt = operation == 1 || operation == 3
        if gcm {
            guard tagBits == nil || tagBits == 128 else { throw ReaderError.unsupported("GCM Cipher 的非 128 位 tag 尚未实现") }
            guard iv == nil || tagBits != nil else { throw ReaderError.unsupported("GCM IvParameterSpec 提供器行为尚未对照") }
            if let iv { vector = iv }
            else { guard encrypt else { throw ScriptCryptoError.invalid }; vector = try ScriptSymmetricCrypto.random(12) }
            guard !vector!.isEmpty else { throw ScriptCryptoError.invalid }
            guard (12...32).contains(vector!.count) else { throw ReaderError.unsupported("GCM Cipher 的此 IV 长度尚未对照") }
            if encrypt, let previous = lastEncryption, previous.key == key, previous.iv == vector {
                throw ScriptCryptoError.invalid
            }
        } else if candidate.mode == CCMode(kCCModeECB) {
            guard iv == nil else { throw ScriptCryptoError.invalid }
        } else {
            if let iv { vector = iv }
            else { guard encrypt else { throw ScriptCryptoError.invalid }; vector = try ScriptSymmetricCrypto.random(blockSize) }
            guard vector!.count == blockSize else { throw ScriptCryptoError.invalid }
        }
        if let vector { candidate.setIV(vector) }
        try start(candidate); cipher = candidate; self.operation = operation
        if gcm, encrypt, let vector { lastEncryption = (key, vector) }
    }
    private func start(_ cipher: ScriptSymmetricCrypto) throws {
        if gcm { return }
        let status = cipher.key.withUnsafeBytes { key in
            (vector ?? Data()).withUnsafeBytes { iv in
                CCCryptorCreateWithMode(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), cipher.mode, cipher.algorithm,
                    CCPadding(ccNoPadding), iv.baseAddress, key.baseAddress, cipher.key.count, nil, 0, 0,
                    cipher.mode == CCMode(kCCModeCTR) ? CCModeOptions(kCCModeOptionCTR_BE) : 0, &cryptor)
            }
        }
        guard status == kCCSuccess, cryptor != nil else { release(); throw ScriptCryptoError.failed }
    }
    private func append(_ data: Data) throws {
        guard cipher != nil else { throw ScriptCryptoError.invalid }
        guard inputCount + data.count <= 1024 * 1024 else { throw ReaderError.unsupported("Cipher 累计输入超过 1 MiB") }
        inputCount += data.count; pending.append(data)
        if !encrypt && !gcm { decryptInput.append(data) }
    }
    func write(_ data: Data, capacity: Int, final: Bool) throws -> Data {
        guard operation == 1 || operation == 2, let cipher, capacity >= 0 else { throw ScriptCryptoError.invalid }
        let estimate = try outputSize(data.count)
        if !final {
            let required: Int
            if data.isEmpty || gcm && !encrypt { required = 0 }
            else if gcm { required = (pending.count + data.count) / blockSize * blockSize - produced }
            else {
                let unit = [CCMode(kCCModeCFB8), CCMode(kCCModeCTR)].contains(cipher.mode) ? 1 : blockSize
                let held = !encrypt && cipher.padding != "NOPADDING" ? blockSize : 0
                required = max(0, pending.count + data.count - held) / unit * unit
            }
            guard capacity >= required else { throw ScriptCryptoError.invalid }
            return try update(data) ?? Data()
        }
        if capacity < estimate {
            guard !encrypt, !gcm, capacity >= estimate - blockSize else { throw ScriptCryptoError.invalid }
            // Preview using the same bounded message without advancing the live cryptor.
            // Padded decryption may fit even when getOutputSize gives a larger upper bound.
            let plaintext: Data
            do { plaintext = try cipher.crypt(decryptInput + data, encrypt: false) }
            catch { _ = try finish(data); throw error }
            guard capacity >= plaintext.count - produced else { throw ScriptCryptoError.invalid }
        }
        return try finish(data)
    }
    private func process(_ data: Data) throws -> Data {
        guard let cryptor else { throw ScriptCryptoError.invalid }
        var output = Data(count: data.count + blockSize), written = 0
        let capacity = output.count
        let status = output.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input in CCCryptorUpdate(cryptor, input.baseAddress, data.count, out.baseAddress, capacity, &written) }
        }
        guard status == kCCSuccess else { throw ScriptCryptoError.failed }
        output.count = written; return output
    }
    func update(_ data: Data) throws -> Data? {
        guard operation == 1 || operation == 2 else { throw ScriptCryptoError.invalid }
        try append(data)
        if data.isEmpty { return nil }
        guard let cipher else { throw ScriptCryptoError.invalid }
        if gcm {
            if !encrypt { return Data() }
            let count = pending.count / blockSize * blockSize
            let sealed = try cipher.crypt(pending, encrypt: true, authenticating: authenticated)
            let output = Data(sealed.dropFirst(produced).prefix(count - produced)); produced = count; return output
        }
        let unit = [CCMode(kCCModeCFB8), CCMode(kCCModeCTR)].contains(cipher.mode) ? 1 : blockSize
        let held = !encrypt && cipher.padding != "NOPADDING" ? blockSize : 0
        let count = max(0, pending.count - held) / unit * unit
        let output = try process(Data(pending.prefix(count)))
        pending.removeFirst(count); produced += output.count; return output
    }
    func wrap(_ data: Data) throws -> Data {
        guard operation == 3 else { throw ScriptCryptoError.invalid }
        return try finish(data, keyOperation: true)
    }
    func unwrap(_ data: Data) throws -> Data {
        guard operation == 4 else { throw ScriptCryptoError.invalid }
        return try finish(data, keyOperation: true)
    }
    func finish(_ data: Data, keyOperation: Bool = false) throws -> Data {
        guard keyOperation ? operation == 3 || operation == 4 : operation == 1 || operation == 2 else { throw ScriptCryptoError.invalid }
        try append(data)
        guard let cipher else { throw ScriptCryptoError.invalid }
        do {
            if gcm {
                let result = try cipher.crypt(pending, encrypt: encrypt, authenticating: authenticated)
                let output = Data(result.dropFirst(produced))
                pending = Data(); decryptInput = Data(); authenticated = Data(); inputCount = 0; produced = 0
                if encrypt { self.cipher = nil }
                return output
            }
            var tail = pending
            if encrypt && cipher.padding != "NOPADDING" {
                let missing = blockSize - inputCount % blockSize
                if cipher.padding == "ZEROPADDING" { if missing != blockSize { tail.append(Data(count: missing)) } }
                else if cipher.padding == "ISO10126PADDING" { tail.append(try ScriptSymmetricCrypto.random(missing - 1)); tail.append(UInt8(missing)) }
                else { tail.append(Data(repeating: UInt8(missing), count: missing)) }
            }
            var output = try process(tail), end = Data(count: blockSize), written = 0
            let status = end.withUnsafeMutableBytes { CCCryptorFinal(cryptor!, $0.baseAddress, blockSize, &written) }
            guard status == kCCSuccess else { throw ScriptCryptoError.failed }
            output.append(end.prefix(written))
            if !encrypt && cipher.padding != "NOPADDING" {
                if cipher.padding == "ZEROPADDING" { while output.last == 0 { output.removeLast() } }
                else if !output.isEmpty || inputCount != 0 {
                    guard let last = output.last, last > 0, last <= blockSize, output.count >= Int(last),
                          cipher.padding == "ISO10126PADDING" || output.suffix(Int(last)).allSatisfy({ $0 == last }) else { throw ScriptCryptoError.failed }
                    output.removeLast(Int(last))
                }
            }
            release(); pending = Data(); decryptInput = Data(); inputCount = 0; produced = 0; try start(cipher)
            return output
        } catch {
            // SunJCE resets the initialized cipher after a failed doFinal, too.
            // Preserve its key/IV while discarding the failed message and AAD.
            release(); pending = Data(); decryptInput = Data(); authenticated = Data(); inputCount = 0; produced = 0
            do { try start(cipher) } catch { self.cipher = nil }
            throw error
        }
    }
}
