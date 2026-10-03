import Foundation

/// Hutool owns parameters while its exposed JCE Cipher owns the live message state.
final class ScriptHutoolCipher {
    private(set) var descriptor: ScriptSymmetricCrypto
    private(set) var cipher: ScriptJavaCipher
    private(set) var secretKey: Data?
    private(set) var secretAlgorithm: String
    private var operationAlgorithm: String
    private var vector: Data?
    private var tagBits: Int?
    private var zeroPadding: Bool

    init(_ transformation: String, key: Data?, iv: Data?) throws {
        descriptor = try ScriptSymmetricCrypto(transformation, key: key, iv: iv)
        secretKey = descriptor.key
        operationAlgorithm = String(transformation.split(separator: "/").first!)
        switch operationAlgorithm.uppercased() {
        case "DES": secretAlgorithm = "DES"
        case "DESEDE": secretAlgorithm = "DESede"
        default: secretAlgorithm = transformation
        }
        zeroPadding = descriptor.padding == "ZEROPADDING"
        let native = zeroPadding ? transformation.replacingOccurrences(of: "ZeroPadding", with: "NoPadding") : transformation
        cipher = try ScriptJavaCipher(native)
        vector = iv?.isEmpty == true ? nil : iv
        // The Android factory uses IvParameterSpec for its GCM byte-IV overload.
        // Retain that existing path with a 128-bit tag; Java parameter objects remain explicit.
        tagBits = transformation.uppercased().contains("/GCM/") && vector != nil ? 128 : nil
    }
    func reinitialize(_ transformation: String, key: Data?, algorithm: String?) throws {
        guard !transformation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ScriptCryptoError.invalid }
        let next = try ScriptSymmetricCrypto(transformation, key: nil, iv: nil)
        let native = next.padding == "ZEROPADDING" ? transformation.replacingOccurrences(of: "ZeroPadding", with: "NoPadding") : transformation
        let replacement = try ScriptJavaCipher(native)
        descriptor = next; cipher = replacement; secretKey = key
        secretAlgorithm = algorithm ?? ""; operationAlgorithm = algorithm ?? ""
        // Hutool init sets this flag when enabled but never clears it on subsequent init.
        zeroPadding = zeroPadding || next.padding == "ZEROPADDING"
        vector = nil; tagBits = nil
    }
    func setParams(_ iv: Data?, tag: Int?) { vector = iv; tagBits = tag }
    func initialize(_ operation: Int) throws {
        guard let secretKey else { cipher.invalidate(); throw ScriptCryptoError.invalid }
        try cipher.initialize(operation: operation, key: secretKey, keyAlgorithm: operationAlgorithm, iv: vector, tagBits: tagBits)
    }
    private func padded(_ data: Data) -> Data {
        guard zeroPadding, data.count % descriptor.blockSize != 0 else { return data }
        var value = data
        value.append(Data(count: descriptor.blockSize - data.count % descriptor.blockSize))
        return value
    }
    func update(_ data: Data) throws -> Data? { try cipher.update(padded(data)) }
    func crypt(_ data: Data, encrypt: Bool) throws -> Data {
        try initialize(encrypt ? 1 : 2)
        var value = try cipher.finish(encrypt ? padded(data) : data)
        if !encrypt, zeroPadding, value.count % descriptor.blockSize == 0 {
            while value.last == 0 { value.removeLast() }
        }
        return value
    }
}
