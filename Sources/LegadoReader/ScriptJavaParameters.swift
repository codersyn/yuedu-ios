import Foundation

/// Known JDK IV/GCM/OAEP parameter encodings. Provider objects remain explicit gaps.
final class ScriptJavaParameters {
    let algorithm: String
    private let gcm: Bool
    private let ivLength: Int
    private var iv: Data?
    private var tagBytes: Int?
    private var oaep: ScriptOAEPParameters?
    init(_ algorithm: String) throws {
        self.algorithm = algorithm
        gcm = algorithm.uppercased() == "GCM"
        switch algorithm.uppercased() {
        case "AES": ivLength = 16
        case "DES", "DESEDE", "BLOWFISH": ivLength = 8
        case "GCM": ivLength = 0
        case "OAEP": ivLength = 0
        default: throw ReaderError.unsupported("AlgorithmParameters 算法尚未实现：" + algorithm)
        }
    }
    private func fresh() throws { guard iv == nil, oaep == nil else { throw ScriptCryptoError.invalid } }
    func initialize(_ configuration: [String: Any]) throws {
        try fresh()
        if algorithm.uppercased() == "OAEP" { oaep = try ScriptOAEPParameters(configuration); return }
        guard configuration["kind"] as? String != "OAEP", let data = configuration["iv"] else { throw ScriptCryptoError.invalid }
        try initialize(ScriptCryptoSession.data(data), tagBits: configuration["tag"] is NSNull ? nil : configuration["tag"] as? Int)
    }
    func initialize(_ data: Data, tagBits: Int?) throws {
        try fresh()
        guard algorithm.uppercased() != "OAEP" else { throw ScriptCryptoError.invalid }
        guard data.count <= 16384 else { throw ReaderError.unsupported("AlgorithmParameters IV 超过 16 KiB") }
        if gcm {
            guard let tagBits, tagBits >= 0 else { throw ScriptCryptoError.invalid }
            tagBytes = tagBits / 8
        } else {
            guard tagBits == nil, data.count == ivLength else { throw ScriptCryptoError.invalid }
        }
        iv = data
    }
    func decode(_ data: Data, format: String?) throws {
        try fresh()
        guard data.count <= 16384 else { throw ReaderError.unsupported("AlgorithmParameters 编码超过 16 KiB") }
        guard gcm || format == nil || format!.lowercased() == "asn.1" else { throw ScriptCryptoError.invalid }
        if algorithm.uppercased() == "OAEP" { oaep = try ScriptOAEPParameters.decode(data); return }
        let outer = try ScriptKeyDER.parts(data)
        guard outer.count == 1 else { throw ScriptCryptoError.invalid }
        if !gcm {
            guard outer[0].0 == 4 else { throw ScriptCryptoError.invalid }
            try initialize(outer[0].1, tagBits: nil)
        } else {
            guard outer[0].0 == 0x30 else { throw ScriptCryptoError.invalid }
            let items = try ScriptKeyDER.parts(outer[0].1)
            guard (1...2).contains(items.count), items[0].0 == 4 else { throw ScriptCryptoError.invalid }
            var tag = 12
            if items.count == 2 {
                guard items[1].0 == 2, !items[1].1.isEmpty, items[1].1.count <= 4, items[1].1.first! < 128 else { throw ScriptCryptoError.invalid }
                tag = items[1].1.reduce(0) { $0 * 256 + Int($1) }
            }
            guard (12...16).contains(tag) else { throw ScriptCryptoError.invalid }
            try initialize(items[0].1, tagBits: tag * 8)
        }
    }
    func encoded(format: String? = nil) throws -> Data {
        if algorithm.uppercased() == "OAEP" {
            guard let oaep, format == nil || format!.lowercased() == "asn.1" else { throw ScriptCryptoError.invalid }
            return try oaep.encoded()
        }
        guard let iv else { throw ScriptCryptoError.invalid }
        let nonce = ScriptKeyDER.tlv(4, iv)
        if !gcm { return nonce }
        var value = tagBytes!, bytes: [UInt8] = []
        repeat { bytes.insert(UInt8(value & 255), at: 0); value >>= 8 } while value != 0
        if bytes.first! >= 128 { bytes.insert(0, at: 0) }
        return ScriptKeyDER.tlv(0x30, nonce + ScriptKeyDER.tlv(2, Data(bytes)))
    }
    func snapshot(kind: String? = nil) throws -> [String: Any] {
        if algorithm.uppercased() == "OAEP" {
            guard let oaep, kind == nil || kind == "OAEP" else { throw ScriptCryptoError.invalid }
            return oaep.configuration
        }
        guard let iv, kind == nil || kind == (gcm ? "GCM" : "IV") else { throw ScriptCryptoError.invalid }
        return ["kind":gcm ? "GCM" : "IV", "iv": ScriptCryptoSession.signed(iv), "tag": tagBytes.map { $0 * 8 } as Any? ?? NSNull()]
    }
}
