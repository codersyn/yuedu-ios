import Foundation

/// Hutool owns parameters while its exposed JCE Cipher owns the live message state.
final class ScriptHutoolCipher {
    let descriptor: ScriptSymmetricCrypto
    let cipher: ScriptJavaCipher
    private var vector: Data?
    private var tagBits: Int?
    private let zeroPadding: Bool

    init(_ transformation: String, key: Data?, iv: Data?) throws {
        descriptor = try ScriptSymmetricCrypto(transformation, key: key, iv: iv)
        zeroPadding = descriptor.padding == "ZEROPADDING"
        let native = zeroPadding ? transformation.replacingOccurrences(of: "ZeroPadding", with: "NoPadding") : transformation
        cipher = try ScriptJavaCipher(native)
        vector = iv?.isEmpty == true ? nil : iv
        // The Android factory uses IvParameterSpec for its GCM byte-IV overload.
        // Retain that existing path with a 128-bit tag; Java parameter objects remain explicit.
        tagBits = transformation.uppercased().contains("/GCM/") && vector != nil ? 128 : nil
    }
    func setParams(_ iv: Data?, tag: Int?) { vector = iv; tagBits = tag }
    func initialize(_ operation: Int) throws {
        let family = descriptor.transformation.split(separator: "/").first!
        try cipher.initialize(operation: operation, key: descriptor.key, keyAlgorithm: String(family), iv: vector, tagBits: tagBits)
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
