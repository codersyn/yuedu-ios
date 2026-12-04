import Foundation
import CommonCrypto
import CryptoKit
import Security

/// Data/keys can come from a server. A crypto failure alone does not establish a bad source rule.
enum ScriptCryptoError: Error, LocalizedError {
    case invalid, failed
    var errorDescription: String? {
        switch self {
        case .invalid: return "加密参数、密钥、IV 或密文格式不匹配。"
        case .failed: return "加解密失败，密钥、密文或填充不匹配；原因待确认。"
        }
    }
}

final class ScriptSymmetricCrypto {
    let transformation: String
    let algorithm: CCAlgorithm
    let mode: CCMode
    let padding: String
    let blockSize: Int
    let key: Data
    private var iv: Data?
    private(set) var lastIV: Data?
    private let gcm: Bool

    init(_ transformation: String, key: Data?, iv: Data?) throws {
        self.transformation = transformation
        let parts = transformation.uppercased().split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 1 || parts.count == 3 else { throw ScriptCryptoError.invalid }
        let keyLengths: [Int]; let randomLength: Int
        switch parts[0] {
        case "AES": algorithm = CCAlgorithm(kCCAlgorithmAES); blockSize = 16; keyLengths = [16,24,32]; randomLength = 16
        case "DES": algorithm = CCAlgorithm(kCCAlgorithmDES); blockSize = 8; keyLengths = [8]; randomLength = 8
        case "DESEDE": algorithm = CCAlgorithm(kCCAlgorithm3DES); blockSize = 8; keyLengths = [24]; randomLength = 24
        case "BLOWFISH": algorithm = CCAlgorithm(kCCAlgorithmBlowfish); blockSize = 8; keyLengths = Array(4...56); randomLength = 16
        default: throw ReaderError.unsupported("对称加密算法尚未实现：" + parts[0])
        }
        let name = parts.count == 1 ? "ECB" : parts[1]
        gcm = name == "GCM"
        switch name {
        case "ECB": mode = CCMode(kCCModeECB)
        case "CBC": mode = CCMode(kCCModeCBC)
        case "CFB": mode = CCMode(kCCModeCFB)
        case "CFB128" where blockSize == 16: mode = CCMode(kCCModeCFB)
        case "CFB64" where blockSize == 8: mode = CCMode(kCCModeCFB)
        case "CFB8": mode = CCMode(kCCModeCFB8)
        case "OFB": mode = CCMode(kCCModeOFB)
        case "OFB128" where blockSize == 16: mode = CCMode(kCCModeOFB)
        case "OFB64" where blockSize == 8: mode = CCMode(kCCModeOFB)
        case "CTR" where blockSize == 16: mode = CCMode(kCCModeCTR)
        case "GCM" where parts[0] == "AES": mode = CCMode(kCCModeCBC)
        default: throw ReaderError.unsupported("对称加密模式尚未实现：" + name)
        }
        padding = parts.count == 1 ? "PKCS5PADDING" : parts[2]
        guard ["NOPADDING", "PKCS5PADDING", "PKCS7PADDING", "ZEROPADDING", "ISO10126PADDING"].contains(padding),
              !gcm || padding == "NOPADDING", name != "CTR" || padding == "NOPADDING" else {
            throw ReaderError.unsupported("对称加密填充尚未实现：" + padding)
        }
        var supplied = try key ?? Self.random(randomLength)
        if algorithm == CCAlgorithm(kCCAlgorithmDES) || algorithm == CCAlgorithm(kCCAlgorithm3DES) {
            guard supplied.count >= randomLength else { throw ScriptCryptoError.invalid }
            supplied = Data(supplied.prefix(randomLength).map { byte in
                let high = byte & 254
                return high | (high.nonzeroBitCount % 2 == 0 ? 1 : 0)
            })
        }
        guard keyLengths.contains(supplied.count) else { throw ScriptCryptoError.invalid }
        self.key = supplied; self.iv = iv?.isEmpty == true ? nil : iv
    }
    static func random(_ count: Int) throws -> Data {
        if count == 0 { return Data() }
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        guard status == errSecSuccess else { throw ScriptCryptoError.failed }
        return data
    }
    func setIV(_ data: Data) { iv = data }
    func crypt(_ data: Data, encrypt: Bool, authenticating aad: Data = Data()) throws -> Data {
        guard data.count <= 1024 * 1024 else { throw ReaderError.unsupported("单次加密输入超过 1 MiB") }
        let vector: Data?
        if mode == CCMode(kCCModeECB), !gcm {
            guard iv == nil else { throw ScriptCryptoError.invalid }; vector = nil
        } else if let iv {
            guard gcm ? iv.count >= 12 && iv.count <= 32 : iv.count == blockSize else { throw ScriptCryptoError.invalid }
            vector = iv
        } else {
            // JCE generates an IV for encryption; decrypt with unset params still fails.
            guard encrypt else { throw ScriptCryptoError.invalid }
            vector = try Self.random(gcm ? 12 : blockSize)
        }
        lastIV = vector
        if gcm {
            do {
                let nonce = try AES.GCM.Nonce(data: vector!)
                let secret = SymmetricKey(data: key)
                if encrypt {
                    let sealed = try AES.GCM.seal(data, using: secret, nonce: nonce, authenticating: aad)
                    return sealed.ciphertext + sealed.tag
                }
                guard data.count >= 16 else { throw ScriptCryptoError.failed }
                let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: data.dropLast(16), tag: data.suffix(16))
                return try AES.GCM.open(box, using: secret, authenticating: aad)
            } catch { throw ScriptCryptoError.failed }
        }
        var input = data
        if encrypt {
            let missing = blockSize - input.count % blockSize
            if padding == "ZEROPADDING" {
                if missing != blockSize { input.append(Data(count: missing)) }
            } else if padding != "NOPADDING" {
                if padding == "ISO10126PADDING" { input.append(try Self.random(missing - 1)); input.append(UInt8(missing)) }
                else { input.append(Data(repeating: UInt8(missing), count: missing)) }
            }
        }
        if mode == CCMode(kCCModeECB) || mode == CCMode(kCCModeCBC) {
            guard input.count % blockSize == 0 else { throw ScriptCryptoError.failed }
        }
        var cryptor: CCCryptorRef?
        let status = key.withUnsafeBytes { keyBytes in
            (vector ?? Data()).withUnsafeBytes { ivBytes in
                CCCryptorCreateWithMode(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), mode, algorithm,
                    CCPadding(ccNoPadding), ivBytes.baseAddress, keyBytes.baseAddress, key.count, nil, 0, 0,
                    mode == CCMode(kCCModeCTR) ? CCModeOptions(kCCModeOptionCTR_BE) : 0, &cryptor)
            }
        }
        guard status == kCCSuccess, let cryptor else { throw ScriptCryptoError.failed }
        defer { CCCryptorRelease(cryptor) }
        var output = Data(count: input.count + blockSize); var written = 0
        let capacity = output.count
        let update = output.withUnsafeMutableBytes { out in
            input.withUnsafeBytes { bytes in CCCryptorUpdate(cryptor, bytes.baseAddress, input.count, out.baseAddress, capacity, &written) }
        }
        guard update == kCCSuccess else { throw ScriptCryptoError.failed }
        var final = 0
        let finish = output.withUnsafeMutableBytes { bytes in
            CCCryptorFinal(cryptor, bytes.baseAddress!.advanced(by: written), capacity - written, &final)
        }
        guard finish == kCCSuccess else { throw ScriptCryptoError.failed }
        output.count = written + final
        if !encrypt {
            if padding == "ZEROPADDING", output.count % blockSize == 0 {
                while output.last == 0 { output.removeLast() }
            } else if padding != "NOPADDING" {
                guard let last = output.last, last > 0, last <= blockSize, output.count >= Int(last) else { throw ScriptCryptoError.failed }
                if padding != "ISO10126PADDING", !output.suffix(Int(last)).allSatisfy({ $0 == last }) { throw ScriptCryptoError.failed }
                output.removeLast(Int(last))
            }
        }
        return output
    }
}

/// Per-VM objects. No crypto state, keys or plaintext are written to disk or logs.
final class ScriptCryptoSession {
    private var symmetric: [Int: ScriptHutoolCipher] = [:]
    private var asymmetric: [Int: ScriptAsymmetricObject] = [:]
    private var ciphers: [Int: ScriptCipher] = [:]
    private var symmetricCipherHandles: [Int: Int] = [:]
    private var parameters: [Int: ScriptJavaParameters] = [:]
    private var nextID = 0
    private var digests: [Int: ScriptJavaDigest] = [:]
    private var javaSignatures: [Int: ScriptJavaSignature] = [:]
    private var signatureHandles: [Int: Int] = [:]
    private var calls = 0
    private var bytes = 0
    // A shared library keeps handles and messages; only trusted rule entry resets work.
    func beginEvaluation() { calls = 0; bytes = 0 }
    static func data(_ value: Any, charset: String = "utf-8", ciphertext: Bool = false) throws -> Data {
        if let text = value as? String {
            guard text.utf8.count <= 2 * 1024 * 1024 else { throw ReaderError.unsupported("加密文本超过限制") }
            if ciphertext {
                if text.allSatisfy({ $0.isHexDigit && $0.isASCII }) {
                    return try ScriptUtilities.unhex(text.count % 2 == 0 ? text : "0" + text)
                }
                return try ScriptCodecs.decode(text, flags: nil)
            }
            return try ReaderRequest.encoded(text, charset: charset)
        }
        return Data(try ScriptBytes.values(value).map { UInt8(truncatingIfNeeded: $0) })
    }
    static func signed(_ data: Data) -> [Int] { data.map { Int(Int8(bitPattern: $0)) } }
    func call(_ method: String, _ payload: String) throws -> String {
        guard payload.utf8.count <= 8 * 1024 * 1024, calls < 128, bytes + payload.utf8.count <= 16 * 1024 * 1024 else {
            throw ReaderError.unsupported("加密对象调用或数据总量超过限制")
        }
        calls += 1; bytes += payload.utf8.count
        guard let args = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [Any] else { throw ScriptCryptoError.invalid }
        let output: Any
        if method == "javaKey" {
            guard args.count == 3, let algorithm = args[0] as? String, let privateKey = args[2] as? Bool else { throw ScriptCryptoError.invalid }
            output = Self.signed(try ScriptJavaSignature.key(Self.data(args[1]), algorithm: algorithm, privateKey: privateKey))
        } else if method == "createParameters" {
            guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
            guard args.count == 1, let algorithm = args[0] as? String, algorithm.utf8.count <= 128 else { throw ScriptCryptoError.invalid }
            let value = try ScriptJavaParameters(algorithm)
            nextID += 1; parameters[nextID] = value; output = nextID
        } else if method.hasPrefix("parameters.") {
            guard let id = args.first as? Int, let value = parameters[id] else { throw ScriptCryptoError.invalid }
            switch String(method.dropFirst(11)) {
            case "init":
                guard args.count == 2, let configuration = args[1] as? [String: Any] else { throw ScriptCryptoError.invalid }
                try value.initialize(configuration)
                output = NSNull()
            case "decode":
                guard args.count == 3 else { throw ScriptCryptoError.invalid }
                try value.decode(Self.data(args[1]), format: args[2] as? String); output = NSNull()
            case "encoded":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                output = Self.signed(try value.encoded(format: args[1] as? String))
            case "spec":
                guard args.count == 2, let kind = args[1] as? String else { throw ScriptCryptoError.invalid }
                output = try value.snapshot(kind: kind)
            case "snapshot": output = try value.snapshot()
            default: throw ReaderError.unsupported("AlgorithmParameters 对象方法尚未实现")
            }
        } else if method == "createJavaSignature" {
            guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
            guard args.count == 1, let algorithm = args[0] as? String, algorithm.utf8.count <= 128 else { throw ScriptCryptoError.invalid }
            let signature = try ScriptJavaSignature(algorithm)
            nextID += 1; javaSignatures[nextID] = signature; output = nextID
        } else if method.hasPrefix("signature.") {
            guard let id = args.first as? Int, let signature = javaSignatures[id] else { throw ScriptCryptoError.invalid }
            switch String(method.dropFirst(10)) {
            case "init":
                guard args.count == 4, let algorithm = args[2] as? String, let signing = args[3] as? Bool else { throw ScriptCryptoError.invalid }
                try signature.initialize(Self.data(args[1]), algorithm: algorithm, signing: signing); output = NSNull()
            case "update", "verify":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                let data = try Self.data(args[1])
                if method == "signature.verify" { output = try signature.verify(data) }
                else { try signature.update(data); output = NSNull() }
            case "sign": output = Self.signed(try signature.sign())
            default: throw ReaderError.unsupported("Signature 对象方法尚未实现")
            }
        } else if method == "createDigest" {
            guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
            guard args.count == 2, let algorithm = args[0] as? String, algorithm.utf8.count <= 128, let keyed = args[1] as? Bool else { throw ScriptCryptoError.invalid }
            let digest = try ScriptJavaDigest(algorithm, keyed: keyed)
            nextID += 1; digests[nextID] = digest; output = nextID
        } else if method.hasPrefix("digest.") {
            guard let id = args.first as? Int, let digest = digests[id] else { throw ScriptCryptoError.invalid }
            switch String(method.dropFirst(7)) {
            case "init", "update", "doFinal":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                let data = try Self.data(args[1])
                if method == "digest.doFinal" { output = Self.signed(try digest.finish(data)) }
                else { if method == "digest.init" { try digest.initialize(data) } else { try digest.update(data) }; output = NSNull() }
            case "reset": try digest.reset(); output = NSNull()
            case "getLength": output = digest.length
            case "clone":
                guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
                nextID += 1; digests[nextID] = try digest.clone(); output = nextID
            default: throw ReaderError.unsupported("摘要／Mac 对象方法尚未实现")
            }
        } else if method == "createCipher" {
            guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
            guard args.count == 1, let algorithm = args[0] as? String, algorithm.utf8.count <= 128 else { throw ScriptCryptoError.invalid }
            let cipher: ScriptCipher = algorithm.uppercased().split(separator:"/").first == "RSA"
                ? try ScriptJavaRSACipher(algorithm) : try ScriptJavaCipher(algorithm)
            nextID += 1; ciphers[nextID] = cipher; output = nextID
        } else if method.hasPrefix("cipher.") {
            guard let id = args.first as? Int, let cipher = ciphers[id] else { throw ScriptCryptoError.invalid }
            switch String(method.dropFirst(7)) {
            case "getParameters":
                if let snapshot = try cipher.parameterSnapshot() {
                    guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
                    let value = try ScriptJavaParameters(snapshot.algorithm)
                    try value.initialize(snapshot.configuration)
                    nextID += 1; parameters[nextID] = value; output = ["id": nextID, "algorithm": snapshot.algorithm]
                } else { output = NSNull() }
            case "init":
                guard args.count == 6, let op = args[1] as? Int, let algorithm = args[3] as? String else { throw ScriptCryptoError.invalid }
                try cipher.initialize(operation: op, key: Self.data(args[2]), keyAlgorithm: algorithm,
                    configuration: args[4] as? [String: Any], privateKey: args[5] is NSNull ? nil : args[5] as? Bool)
                output = NSNull()
            case "getIV": output = cipher.iv.map(Self.signed) as Any? ?? NSNull()
            case "getBlockSize": output = cipher.blockSize
            case "getOutputSize":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                output = try cipher.outputSize(ScriptCodecs.integer(args[1], name: "Cipher 输出长度"))
            case "updateAAD":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                try cipher.updateAAD(Self.data(args[1])); output = NSNull()
            case "outputUpdate", "outputFinal":
                guard args.count == 3, let capacity = args[2] as? Int else { throw ScriptCryptoError.invalid }
                output = Self.signed(try cipher.write(Self.data(args[1]), capacity: capacity, final: method == "cipher.outputFinal"))
            case "update", "doFinal":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                if method == "cipher.update" { output = try cipher.update(Self.data(args[1])).map(Self.signed) as Any? ?? NSNull() }
                else { output = try Self.signed(cipher.finish(Self.data(args[1]), keyOperation:false)) }
            case "wrap", "unwrap":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                let data = try Self.data(args[1])
                output = Self.signed(try method == "cipher.wrap" ? cipher.wrap(data) : cipher.unwrap(data))
            default: throw ReaderError.unsupported("Cipher 对象方法尚未实现：" + method)
            }
        } else if method == "createAsymmetricCrypto" || method == "createSign" {
            guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
            guard args.count == 1, let algorithm = args[0] as? String, algorithm.utf8.count <= 128 else { throw ScriptCryptoError.invalid }
            let crypto: ScriptAsymmetricObject
            if method == "createSign" && algorithm.uppercased().hasSuffix("WITHECDSA") {
                crypto = try ScriptECSign(algorithm)
            } else { crypto = try ScriptRSA(algorithm, signature: method == "createSign") }
            let signature = method == "createSign" ? try ScriptJavaSignature(algorithm) : nil
            nextID += 1; asymmetric[nextID] = crypto
            if let signature { javaSignatures[nextID] = signature; signatureHandles[nextID] = nextID }
            output = nextID
        } else if method.hasPrefix("rsa.") {
            guard let id = args.first as? Int, let crypto = asymmetric[id] else { throw ScriptCryptoError.invalid }
            let name = String(method.dropFirst(4))
            switch name {
            case "getSignature":
                guard javaSignatures[id] != nil else { throw ScriptCryptoError.invalid }
                if let handle = signatureHandles[id], let signature = javaSignatures[handle] {
                    output = ["id": handle, "algorithm": signature.algorithm]
                } else { output = NSNull() }
            case "setSignature":
                guard javaSignatures[id] != nil, args.count == 2 else { throw ScriptCryptoError.invalid }
                if args[1] is NSNull { signatureHandles.removeValue(forKey: id) }
                else {
                    guard let handle = args[1] as? Int, javaSignatures[handle] != nil else { throw ScriptCryptoError.invalid }
                    signatureHandles[id] = handle
                }
                output = NSNull()
            case "setPrivateKey", "setPublicKey":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                try crypto.setKey(Self.data(args[1]), privateKey: name == "setPrivateKey"); output = NSNull()
            case "getPrivateKey", "getPublicKey": output = Self.signed(try crypto.encoded(privateKey: name == "getPrivateKey"))
            case "getPrivateKeyBase64", "getPublicKeyBase64": output = try crypto.encoded(privateKey: name == "getPrivateKeyBase64").base64EncodedString()
            case "getKeyAlgorithm": output = crypto.keyAlgorithm
            case "setEncryptBlockSize", "setDecryptBlockSize":
                guard let crypto = crypto as? ScriptRSA, args.count == 2, let size = args[1] as? Int, size == -1 || (1...1048576).contains(size) else { throw ScriptCryptoError.invalid }
                if name == "setEncryptBlockSize" { crypto.encryptBlockSize = size } else { crypto.decryptBlockSize = size }
                output = NSNull()
            case "getEncryptBlockSize", "getDecryptBlockSize":
                guard let crypto = crypto as? ScriptRSA else { throw ScriptCryptoError.invalid }
                output = name == "getEncryptBlockSize" ? crypto.encryptBlockSize : crypto.decryptBlockSize
            case "sign", "signHex", "verify":
                guard name == "verify" ? args.count == 3 : args.count == 2 || args.count == 3 else { throw ScriptCryptoError.invalid }
                let charset = name != "verify" && args.count == 3 ? args[2] as? String : nil
                if name != "verify", args.count == 3, charset == nil { throw ScriptCryptoError.invalid }
                let data = try Self.data(args[1], charset: charset ?? "utf-8")
                let signing = name != "verify"
                let signature: ScriptJavaSignature?
                if javaSignatures[id] != nil {
                    guard let handle = signatureHandles[id], let selected = javaSignatures[handle] else { throw ScriptCryptoError.invalid }
                    try selected.initialize(crypto.encoded(privateKey: signing), algorithm: crypto.keyAlgorithm, signing: signing)
                    try selected.update(data); signature = selected
                } else { signature = nil }
                if name == "verify" { output = try signature?.verify(Self.data(args[2])) ?? crypto.verify(data, signature: Self.data(args[2])) }
                else {
                    let signed = try signature?.sign() ?? crypto.sign(data)
                    output = name == "signHex" ? ScriptUtilities.hex(signed) as Any : Self.signed(signed) as Any
                }
            case "encrypt", "encryptHex", "encryptBase64", "decrypt", "decryptStr":
                guard let crypto = crypto as? ScriptRSA, args.count == 3, args[2] is Bool || args[2] is NSNull else { throw ScriptCryptoError.invalid }
                let result = try crypto.crypt(Self.data(args[1], ciphertext: name.hasPrefix("decrypt")),
                    encrypt: !name.hasPrefix("decrypt"), usePublicKey: args[2] as? Bool == true)
                if name == "encryptHex" { output = ScriptUtilities.hex(result) }
                else if name == "encryptBase64" { output = result.base64EncodedString() }
                else if name == "decryptStr" { output = String(decoding: result, as: UTF8.self) }
                else { output = Self.signed(result) }
            default: throw ReaderError.unsupported("非对称加密对象方法尚未实现：" + name)
            }
        } else if method == "createSymmetricCrypto" {
            guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
            guard args.count == 3, let transformation = args[0] as? String, transformation.utf8.count <= 128 else { throw ScriptCryptoError.invalid }
            let key = args[1] is NSNull ? nil : try Self.data(args[1])
            let iv = args[2] is NSNull ? nil : try Self.data(args[2])
            let crypto = try ScriptHutoolCipher(transformation, key: key, iv: iv)
            nextID += 1; symmetric[nextID] = crypto; ciphers[nextID] = crypto.cipher; symmetricCipherHandles[nextID] = nextID; output = nextID
        } else {
            guard let id = args.first as? Int, let object = symmetric[id] else { throw ScriptCryptoError.invalid }
            let crypto = object.descriptor
            switch method {
            case "init":
                guard args.count == 4, let transformation = args[1] as? String, transformation.utf8.count <= 128,
                      args[2] is NSNull || args[3] is String else { throw ScriptCryptoError.invalid }
                guard nextID < 32 else { throw ReaderError.unsupported("加密对象数量超过限制") }
                try object.reinitialize(transformation, key: args[2] is NSNull ? nil : Self.data(args[2]), algorithm: args[3] as? String)
                nextID += 1; ciphers[nextID] = object.cipher; symmetricCipherHandles[id] = nextID; output = NSNull()
            case "setIv":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                object.setParams(try Self.data(args[1]), tag: nil); output = NSNull()
            case "setParams":
                guard args.count == 3 else { throw ScriptCryptoError.invalid }
                object.setParams(args[1] is NSNull ? nil : try Self.data(args[1]), tag: args[2] is NSNull ? nil : args[2] as? Int)
                output = NSNull()
            case "setMode":
                guard args.count == 2, let mode = args[1] as? Int else { throw ScriptCryptoError.invalid }
                try object.initialize(mode); output = NSNull()
            case "update", "updateHex":
                guard args.count == 2 else { throw ScriptCryptoError.invalid }
                let data = try object.update(Self.data(args[1]))
                if method == "updateHex", data == nil { throw ScriptCryptoError.invalid }
                output = data.map { method == "updateHex" ? ScriptUtilities.hex($0) as Any : Self.signed($0) as Any } ?? NSNull()
            case "getCipher": output = ["id": symmetricCipherHandles[id]!, "algorithm": object.cipher.transformation]
            case "getSecretKey": output = object.secretKey.map(Self.signed) as Any? ?? NSNull()
            case "getIV": output = object.cipher.iv.map(Self.signed) as Any? ?? NSNull()
            case "getBlockSize": output = crypto.blockSize
            case "getAlgorithm": output = crypto.transformation
            case "getKeyAlgorithm":
                output = object.secretAlgorithm
            case "encrypt", "encryptHex", "encryptBase64", "decrypt", "decryptStr":
                guard (2...3).contains(args.count), args.count != 3 || args[2] is String else { throw ScriptCryptoError.invalid }
                let charset = args.count == 3 ? args[2] as! String : "utf-8"
                let data = try Self.data(args[1], charset: charset, ciphertext: method.hasPrefix("decrypt"))
                let result = try object.crypt(data, encrypt: !method.hasPrefix("decrypt"))
                switch method {
                case "encryptHex": output = ScriptUtilities.hex(result)
                case "encryptBase64": output = result.base64EncodedString()
                case "decryptStr":
                    if try ReaderRequest.encoding(charset) == .utf8 { output = String(decoding: result, as: UTF8.self) }
                    else { guard let text = try ReaderRequest.decoded(result, charset: charset) else { throw ReaderError.encoding }; output = text }
                default: output = Self.signed(result)
                }
            default: throw ReaderError.unsupported("对称加密对象方法尚未实现：" + method)
            }
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: output, options: [.fragmentsAllowed]), as: UTF8.self)
    }

    static let javascript = #"""
    function __cryptoCall(name,args){return JSON.parse(__crypto(name,JSON.stringify(args)));}
    ['createAsymmetricCrypto','createSign'].forEach(function(factory){
      java[factory]=function(algorithm){
        if(arguments.length!==1 || typeof algorithm!=='string')throw new Error('加密对象工厂参数签名无效');
        var id=__cryptoCall(factory,[algorithm]),obj={};
        ['setPrivateKey','setPublicKey'].forEach(function(name){obj[name]=function(value){
          var encoded=__javaKeyMaterial(value,name==='setPrivateKey');
          __cryptoCall('rsa.'+name,[id,encoded===undefined?value:encoded]);return obj;
        };});
        ['getPrivateKey','getPublicKey'].forEach(function(name){obj[name]=function(){
          var encoded=__bytes(__cryptoCall('rsa.'+name,[id])),algorithm=__cryptoCall('rsa.getKeyAlgorithm',[id]);
          return __javaKeyObject(encoded,algorithm,name==='getPrivateKey');
        };});
        ['getPrivateKeyBase64','getPublicKeyBase64'].forEach(function(name){obj[name]=function(){return __cryptoCall('rsa.'+name,[id]);};});
        // These methods exist in the pinned Hutool objects; invoking an unavailable object API
        // must expose an engine boundary instead of an undefined-method error.
        var unavailable=factory==='createSign'?['setParameter','setCertificate','init','initKeys','setKey']:['getCipher','getAlgorithmParameterSpec','setAlgorithmParameterSpec','setRandom','init','initKeys','setKey'];
        unavailable.forEach(function(name){obj[name]=function(){__cryptoCall('rsa.'+name,[id]);};});
        if(factory==='createSign'){
          obj.getSignature=function(){var value=__cryptoCall('rsa.getSignature',[id]);return value===null?null:__javaSignatureObject(value.algorithm,value.id);};
          obj.setSignature=function(value){__cryptoCall('rsa.setSignature',[id,value===null?null:__javaSignatureHandle(value)]);return obj;};
          ['sign','signHex'].forEach(function(name){obj[name]=function(data){
            var args=[id,data];
            if(arguments.length===2){var encoding=__javaCharsetName(arguments[1]);if(!encoding||!__javaIsString(data))throw new Error('签名的 String／Charset 参数类型无效');args=[id,String(data),encoding];}
            else if(arguments.length!==1)throw new Error('签名参数签名无效');
            var v=__cryptoCall('rsa.'+name,args);return name==='sign'?__bytes(v):v;
          };});
          obj.verify=function(data,signature){if(arguments.length!==2)throw new Error('verify 需要两个参数');return __cryptoCall('rsa.verify',[id,data,signature]);};
        }else{
          ['setEncryptBlockSize','setDecryptBlockSize'].forEach(function(name){obj[name]=function(value){__cryptoCall('rsa.'+name,[id,value]);};});
          ['getEncryptBlockSize','getDecryptBlockSize'].forEach(function(name){obj[name]=function(){return __cryptoCall('rsa.'+name,[id]);};});
          ['encrypt','encryptHex','encryptBase64','decrypt','decryptStr'].forEach(function(name){obj[name]=function(data,usePublicKey){
            if(arguments.length<1 || arguments.length>2 || (usePublicKey!==undefined && usePublicKey!==null && typeof usePublicKey!=='boolean'))throw new Error('非对称加密参数签名无效');
            var v=__cryptoCall('rsa.'+name,[id,data,usePublicKey===undefined?true:usePublicKey]);
            return name==='encrypt'||name==='decrypt'?__bytes(v):v;
          };});
        }
        return obj;
      };
    });
    java.createSymmetricCrypto=function(transformation,key,iv){
      if(arguments.length<2 || arguments.length>3 || typeof transformation!=='string')throw new Error('createSymmetricCrypto 参数签名无效');
      var id=__cryptoCall('createSymmetricCrypto',[transformation,key,iv===undefined?null:iv]);
      var obj={};
      ['encrypt','encryptHex','encryptBase64','decrypt','decryptStr'].forEach(function(name){
        obj[name]=function(data,charset){
          if(arguments.length<1 || arguments.length>2)throw new Error('加密对象参数签名无效');
          if(__javaIsString(data))data=String(data);
          if(charset!==undefined&&charset!==null&&typeof charset!=='string'){charset=__javaCharsetName(charset);if(!charset)throw new Error('加密对象 Charset 类型无效');}
          var value=__cryptoCall(name,charset==null?[id,data]:[id,data,charset]);
          return name==='encrypt'||name==='decrypt'?__bytes(value):value;
        };
      });
      obj.setIv=function(value){
        if(!Array.isArray(value)&&typeof value!=='string'){var p=__javaParameterSpec(value);if(!p||p.tag!==null)throw new Error('setIv 需要 IvParameterSpec');value=p.iv;}
        __cryptoCall('setIv',[id,value]);return obj;
      };
      obj.setParams=function(value){var p=__javaParameterSpec(value);__cryptoCall('setParams',[id,p?p.iv:null,p?p.tag:null]);return obj;};
      obj.setMode=function(value){__cryptoCall('setMode',[id,__javaCipherMode(value)]);return obj;};
      ['update','updateHex'].forEach(function(name){obj[name]=function(value){if(arguments.length!==1||!Array.isArray(value))throw new Error('update 需要 byte[]');var v=__cryptoCall(name,[id,value]);return v===null?null:name==='update'?__bytes(v):v;};});
      var secretKey,secretLoaded=false;
      obj.getSecretKey=function(){if(!secretLoaded){var data=__cryptoCall('getSecretKey',[id]);secretKey=data===null?null:__javaSecretKeyObject(data,__cryptoCall('getKeyAlgorithm',[id]));secretLoaded=true;}return secretKey;};
      obj.getCipher=function(){var v=__cryptoCall('getCipher',[id]);return __javaCipherObject(v.algorithm,v.id);};
      obj.setRandom=function(value){if(arguments.length!==1)throw new Error('setRandom 参数无效');if(value!==null)__unsupported('SymmetricCrypto.setRandom SecureRandom');return obj;};
      obj.init=function(transformation,key){
        if(arguments.length!==2||!__javaIsString(transformation))throw new Error('init 需要 String／SecretKey');
        var material=__javaSecretKeyMaterial(key);
        __cryptoCall('init',[id,String(transformation),material?material.data:null,material?material.algorithm:null]);
        secretKey=key;secretLoaded=true;return obj;
      };
      return obj;
    };
    ['aesDecodeToByteArray','aesDecodeToString','aesBase64DecodeToByteArray','aesBase64DecodeToString','aesEncodeToByteArray','aesEncodeToString','aesEncodeToBase64ByteArray','aesEncodeToBase64String','desDecodeToString','desBase64DecodeToString','desEncodeToString','desEncodeToBase64String','aesBase64Decode'].forEach(function(name){
      java[name]=function(data,key,transformation,iv){
        if(arguments.length!==4)throw new Error('加密别名需要四个参数');
        var crypto=java.createSymmetricCrypto(transformation,key,iv);
        if(/Decode/.test(name)||name==='aesEncodeToString')return /ByteArray$/.test(name)||name==='aesBase64Decode'?crypto.decrypt(data):crypto.decryptStr(data);
        if(/Base64/.test(name)){var s=crypto.encryptBase64(data);return /ByteArray$/.test(name)?java.strToBytes(s):s;}
        var b=crypto.encrypt(data);return /ByteArray$/.test(name)?b:java.bytesToStr(b);
      };
    });
    ['aesDecodeArgsBase64Str','aesEncodeArgsBase64Str','tripleDESDecodeStr','tripleDESDecodeArgsBase64Str','tripleDESEncodeBase64Str','tripleDESEncodeArgsBase64Str'].forEach(function(name){
      java[name]=function(data,key,mode,padding,iv){
        if(arguments.length!==5)throw new Error('加密别名需要五个参数');
        var aes=name.indexOf('aes')===0, args=name.indexOf('ArgsBase64')>=0;
        // Preserve the original asymmetric legacy parameter conversions.
        if(args && (!aes || name==='aesDecodeArgsBase64Str'))key=java.base64DecodeToByteArray(key,2);
        if(name==='aesDecodeArgsBase64Str')iv=java.base64DecodeToByteArray(iv,2);
        var crypto=java.createSymmetricCrypto((aes?'AES':'DESede')+'/'+mode+'/'+padding,key,iv);
        return /Decode/.test(name)?crypto.decryptStr(data):crypto.encryptBase64(data);
      };
    });
    """#
}
