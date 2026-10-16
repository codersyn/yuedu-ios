import Foundation
import CAndroidRegex
#if canImport(LegadoImport)
import LegadoImport
#endif

/// Page decoding follows the original HTTP String conversion; script codecs stay separate.
enum ReaderHTTPText {
    static func decode(_ data: Data, charset: String) throws -> String {
        _ = try ReaderCharset.encoding(charset)
        guard data.count <= SourcePack.maximumBytes else {
            throw ReaderError.unsupported("页面字符解码超过 32 MiB 输入边界")
        }
        return try charset.withCString { name in
            try data.withUnsafeBytes { bytes in
                let input = bytes.bindMemory(to: UInt8.self).baseAddress
                let preflight = yr_decode_http(name, input, Int32(data.count), nil, 0)
                guard preflight.kind == 0, preflight.value >= 0, preflight.value <= SourcePack.maximumBytes else {
                    throw ReaderError.unsupported("页面字符解码内核或输出资源边界")
                }
                var output = [UInt16](repeating: 0, count: max(1, Int(preflight.value)))
                return try output.withUnsafeMutableBufferPointer { buffer in
                    let result = yr_decode_http(name, input, Int32(data.count), buffer.baseAddress, preflight.value)
                    guard result.kind == 0, result.value == preflight.value else { throw ReaderError.encoding }
                    return String(decoding: buffer.prefix(Int(result.value)), as: UTF16.self)
                }
            }
        }
    }
}
