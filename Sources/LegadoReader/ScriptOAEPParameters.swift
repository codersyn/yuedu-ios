import Foundation

/// OAEP's digest, independent MGF1 digest and copied PSpecified label.
struct ScriptOAEPParameters {
    let digest: String
    let maskDigest: String
    let label: Data
    static let defaults = ScriptOAEPParameters(digest: "SHA-1", maskDigest: "SHA-1", label: Data())
    var configuration: [String: Any] {
        ["kind":"OAEP", "digest":digest, "mgf":"MGF1", "maskDigest":maskDigest, "label":ScriptCryptoSession.signed(label)]
    }
    init(digest: String, maskDigest: String, label: Data) {
        self.digest = digest; self.maskDigest = maskDigest; self.label = label
    }
    init(_ configuration: [String: Any]) throws {
        guard configuration["kind"] as? String == "OAEP", let digest = configuration["digest"] as? String,
              let mgf = configuration["mgf"] as? String, mgf.uppercased() == "MGF1",
              let maskDigest = configuration["maskDigest"] as? String, let label = configuration["label"] else { throw ScriptCryptoError.invalid }
        self.init(digest: digest, maskDigest: maskDigest, label: try ScriptCryptoSession.data(label))
        guard self.label.count <= 16384 else { throw ReaderError.unsupported("OAEP 标签超过 16 KiB") }
    }
    static let maskOID = Data([0x2a,0x86,0x48,0x86,0xf7,0x0d,1,1,8])
    static let sourceOID = Data([0x2a,0x86,0x48,0x86,0xf7,0x0d,1,1,9])
    private static let hashes: [(String, Data)] = [
        ("MD5",Data([0x2a,0x86,0x48,0x86,0xf7,0x0d,2,5])),
        ("SHA-1",Data([0x2b,0x0e,3,2,0x1a])),
        ("SHA-224",Data([0x60,0x86,0x48,1,0x65,3,4,2,4])),
        ("SHA-256",Data([0x60,0x86,0x48,1,0x65,3,4,2,1])),
        ("SHA-384",Data([0x60,0x86,0x48,1,0x65,3,4,2,2])),
        ("SHA-512",Data([0x60,0x86,0x48,1,0x65,3,4,2,3])),
        ("SHA-512/224",Data([0x60,0x86,0x48,1,0x65,3,4,2,5])),
        ("SHA-512/256",Data([0x60,0x86,0x48,1,0x65,3,4,2,6]))
    ]
    static func canonical(_ name: String) -> String? {
        let value = name.uppercased().replacingOccurrences(of:"-",with:"")
        if value == "SHA" { return "SHA-1" }
        return hashes.first { $0.0.replacingOccurrences(of:"-",with:"") == value }?.0
    }
    private static func identifier(_ name: String) throws -> Data {
        guard let name = canonical(name), let oid = hashes.first(where: { $0.0 == name })?.1 else {
            throw ReaderError.unsupported("OAEP 参数摘要 OID 尚未映射：" + name)
        }
        return ScriptKeyDER.tlv(0x30,ScriptKeyDER.tlv(6,oid) + ScriptKeyDER.tlv(5,Data()))
    }
    func encoded() throws -> Data {
        let hash = ScriptKeyDER.tlv(0xa0,try Self.identifier(digest))
        let mask = ScriptKeyDER.tlv(0xa1,ScriptKeyDER.tlv(0x30,ScriptKeyDER.tlv(6,Self.maskOID) + (try Self.identifier(maskDigest))))
        let source = ScriptKeyDER.tlv(0xa2,ScriptKeyDER.tlv(0x30,ScriptKeyDER.tlv(6,Self.sourceOID) + ScriptKeyDER.tlv(4,label)))
        let encoded = ScriptKeyDER.tlv(0x30,hash + mask + source)
        guard encoded.count <= 16384 else { throw ReaderError.unsupported("OAEP 参数编码超过 16 KiB") }
        return encoded
    }
    func hashLength() throws -> Int {
        _ = try ScriptDigests.digest(Data(), algorithm: maskDigest)
        return try ScriptDigests.digest(Data(), algorithm: digest).count
    }
    private func masked(_ input: [UInt8], seed: [UInt8]) throws -> [UInt8] {
        var output = input, cursor = 0, counter: UInt32 = 0
        while cursor < output.count {
            let count = Data([UInt8(counter >> 24), UInt8(truncatingIfNeeded: counter >> 16), UInt8(truncatingIfNeeded: counter >> 8), UInt8(truncatingIfNeeded: counter)])
            let mask = try ScriptDigests.digest(Data(seed) + count, algorithm: maskDigest)
            for byte in mask { if cursor == output.count { break }; output[cursor] ^= byte; cursor += 1 }
            counter += 1
        }
        return output
    }
    func padded(_ message: Data, size: Int) throws -> Data {
        let hash = try ScriptDigests.digest(label, algorithm: digest), length = hash.count
        guard size - 2 * length - 2 > 0, message.count <= size - 2 * length - 2 else { throw ScriptCryptoError.failed }
        let seed = Array(try ScriptSymmetricCrypto.random(length))
        let block = Array(hash) + Array(repeating: UInt8(0), count: size - message.count - 2 * length - 2) + [1] + Array(message)
        let maskedBlock = try masked(block, seed: seed)
        return Data([0] + (try masked(seed, seed: maskedBlock)) + maskedBlock)
    }
    func unpadded(_ encoded: Data) throws -> Data {
        let hash = Array(try ScriptDigests.digest(label, algorithm: digest)), length = hash.count
        let encoded = Array(encoded)
        guard encoded.count > 2 * length + 2 else { throw ScriptCryptoError.failed }
        let maskedBlock = Array(encoded.dropFirst(length + 1))
        let seed = try masked(Array(encoded[1...length]), seed: maskedBlock)
        let block = try masked(maskedBlock, seed: seed)
        var invalid = Int(encoded[0]), delimiter = 0, searching = 1
        for i in 0..<length { invalid |= Int(block[i] ^ hash[i]) }
        // Examine the full data block before reporting a padding error. A wrong
        // label/MGF/digest cannot yield a partially decoded plaintext.
        for i in length..<block.count {
            if searching == 1 && block[i] != 0 {
                invalid |= Int(block[i] ^ 1); delimiter = i; searching = 0
            }
        }
        guard invalid == 0, searching == 0 else { throw ScriptCryptoError.failed }
        return Data(block.dropFirst(delimiter + 1))
    }
    private static func algorithm(_ bytes: Data) throws -> (oid: Data, parameter: (UInt8,Data)?) {
        let outer = try ScriptKeyDER.parts(bytes)
        guard let first = outer.first, first.0 == 0x30 else { throw ScriptCryptoError.invalid }
        let values = try ScriptKeyDER.parts(first.1)
        guard (1...2).contains(values.count), values[0].0 == 6 else { throw ScriptCryptoError.invalid }
        return (values[0].1, values.count == 2 ? values[1] : nil)
    }
    private static func hashName(_ bytes: Data) throws -> String {
        let value = try algorithm(bytes)
        guard let name = hashes.first(where: { $0.1 == value.oid })?.0 else { throw ReaderError.unsupported("OAEP 参数摘要 OID 尚未映射") }
        return name
    }
    static func decode(_ data: Data) throws -> Self {
        let outer = try ScriptKeyDER.parts(data)
        guard outer.count == 1, outer[0].0 == 0x30 else { throw ScriptCryptoError.invalid }
        var digest = defaults.digest, mask = defaults.maskDigest, label = Data()
        for (tag, bytes) in try ScriptKeyDER.parts(outer[0].1) {
            switch tag {
            case 0xa0: digest = try hashName(bytes)
            case 0xa1:
                let value = try algorithm(bytes)
                guard value.oid == maskOID, let parameter = value.parameter, parameter.0 == 0x30 else { throw ScriptCryptoError.invalid }
                mask = try hashName(ScriptKeyDER.tlv(parameter.0,parameter.1))
                guard mask != "MD5" else { throw ScriptCryptoError.invalid }
            case 0xa2:
                let value = try algorithm(bytes)
                guard value.oid == sourceOID, let parameter = value.parameter, parameter.0 == 4 else { throw ScriptCryptoError.invalid }
                label = parameter.1
            default: throw ScriptCryptoError.invalid
            }
        }
        return Self(digest:digest,maskDigest:mask,label:label)
    }
}
