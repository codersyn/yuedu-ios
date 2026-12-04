import Foundation

final class ScriptJavaDigest {
    let algorithm: String
    let keyed: Bool
    let length: Int
    private var key: Data?
    private var input = Data()
    init(_ algorithm: String, keyed: Bool) throws {
        self.algorithm = algorithm; self.keyed = keyed
        length = try keyed ? ScriptDigests.hmac(Data(), key: Data([0]), algorithm: algorithm).count : ScriptDigests.digest(Data(), algorithm: algorithm).count
    }
    func initialize(_ key: Data) throws {
        self.key = nil; input = Data()
        guard keyed, !key.isEmpty else { throw ScriptCryptoError.invalid }
        self.key = key
    }
    func reset() throws {
        guard !keyed || key != nil else { throw ScriptCryptoError.invalid }
        input = Data()
    }
    func update(_ data: Data) throws {
        guard !keyed || key != nil else { throw ScriptCryptoError.invalid }
        guard input.count + data.count <= 1024 * 1024 else { throw ReaderError.unsupported("摘要／Mac 累计输入超过 1 MiB") }
        input.append(data)
    }
    func finish(_ data: Data) throws -> Data {
        try update(data)
        let result = try keyed ? ScriptDigests.hmac(input, key: key!, algorithm: algorithm) : ScriptDigests.digest(input, algorithm: algorithm)
        input = Data(); return result
    }
    func clone() throws -> ScriptJavaDigest {
        let result = try ScriptJavaDigest(algorithm, keyed: keyed)
        result.key = key; result.input = input; return result
    }
}
