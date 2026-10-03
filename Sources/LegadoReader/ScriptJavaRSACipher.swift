import Foundation

/// JCE buffers one RSA block. Hutool's optional multi-block API remains separate.
final class ScriptJavaRSACipher: ScriptCipher {
    let transformation: String
    private let descriptor: ScriptRSA
    private var cipher: ScriptRSA?
    private var operation = 0
    private var usePublicKey = true
    private var encrypt = true
    private var message = Data()
    private var inputCount = 0
    private var maximum = 0
    private var size = 0
    private var overfull = false
    private var hasOAEPParameters = false

    init(_ transformation: String) throws {
        self.transformation = transformation
        descriptor = try ScriptRSA(transformation, signature: false, generateKeys: false)
    }
    var blockSize: Int { 0 }
    var iv: Data? { nil }
    func parameterSnapshot() throws -> (algorithm: String, iv: Data, tag: Int?)? {
        if hasOAEPParameters { throw ReaderError.unsupported("RSA Cipher OAEP 参数对象尚未对照") }
        return nil
    }
    private func resetMessage() { message = Data(); inputCount = 0; overfull = false }
    func initialize(operation: Int, key: Data, keyAlgorithm: String, iv: Data?, tagBits: Int?, privateKey: Bool?) throws {
        cipher = nil; self.operation = 0; resetMessage(); size = 0
        guard (1...4).contains(operation), keyAlgorithm.uppercased() == "RSA", let privateKey,
              iv == nil, tagBits == nil else { throw ScriptCryptoError.invalid }
        let candidate = try ScriptRSA(transformation, signature: false, generateKeys: false)
        try candidate.setKey(key, privateKey: privateKey)
        encrypt = operation == 1 || operation == 3; usePublicKey = !privateKey
        guard !candidate.usesOAEP || encrypt == usePublicKey else { throw ScriptCryptoError.invalid }
        size = try candidate.blockSize(usePublicKey: usePublicKey)
        maximum = try candidate.inputLimit(encrypt: encrypt, usePublicKey: usePublicKey)
        hasOAEPParameters = descriptor.usesOAEP
        cipher = candidate; self.operation = operation
    }
    func outputSize(_ length: Int) throws -> Int {
        guard cipher != nil, length >= 0 else { throw ScriptCryptoError.invalid }
        guard length <= 1024 * 1024 else { throw ReaderError.unsupported("RSA Cipher 输出估算超过 1 MiB 输入") }
        return size
    }
    func updateAAD(_ data: Data) throws { throw ScriptCryptoError.invalid }
    private func append(_ data: Data) throws {
        guard cipher != nil else { throw ScriptCryptoError.invalid }
        guard inputCount + data.count <= 1024 * 1024 else { throw ReaderError.unsupported("RSA Cipher 累计输入超过 1 MiB") }
        inputCount += data.count
        if inputCount > maximum { overfull = true }
        else if !overfull { message.append(data) }
    }
    func update(_ data: Data) throws -> Data? {
        guard operation == 1 || operation == 2 else { throw ScriptCryptoError.invalid }
        try append(data); return data.isEmpty ? nil : Data()
    }
    func finish(_ data: Data, keyOperation: Bool = false) throws -> Data {
        guard keyOperation ? operation == 3 || operation == 4 : operation == 1 || operation == 2 else { throw ScriptCryptoError.invalid }
        try append(data)
        guard !overfull, let cipher else { throw ScriptCryptoError.failed }
        // Oversized messages retain the provider's error state until init. Padding
        // failures and completed operations reset their message, retaining the key.
        defer { resetMessage() }
        var input = message
        if cipher.usesNoPadding { input = Data(count: size - input.count) + input }
        return try cipher.crypt(input, encrypt: encrypt, usePublicKey: usePublicKey, processEmpty: true)
    }
    func write(_ data: Data, capacity: Int, final: Bool) throws -> Data {
        guard operation == 1 || operation == 2, cipher != nil, capacity >= 0 else { throw ScriptCryptoError.invalid }
        if final { guard capacity >= size else { throw ScriptCryptoError.invalid }; return try finish(data) }
        return try update(data) ?? Data()
    }
    func wrap(_ data: Data) throws -> Data {
        guard operation == 3, !data.isEmpty, data.count <= maximum else { throw ScriptCryptoError.invalid }
        return try finish(data, keyOperation: true)
    }
    func unwrap(_ data: Data) throws -> Data {
        guard operation == 4, data.count <= maximum else { throw ScriptCryptoError.invalid }
        return try finish(data, keyOperation: true)
    }
}
