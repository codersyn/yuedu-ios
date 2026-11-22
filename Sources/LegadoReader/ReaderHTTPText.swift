import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

/// Lossy HTTP page text decoder using native Apple encodings (replaces invalid bytes with U+FFFD).
/// Script/signature codecs remain strict via ReaderCharset.
enum ReaderHTTPText {
    static func decode(_ data: Data, charset: String) throws -> String {
        let encoding = try ReaderCharset.encoding(charset)
        guard data.count <= SourcePack.maximumBytes else {
            throw ReaderError.unsupported("页面字符解码超过 32 MiB 输入边界")
        }
        if data.isEmpty { return "" }
        if encoding == .utf8 {
            return String(decoding: data, as: UTF8.self)
        }
        if encoding == .ascii {
            return String(String.UnicodeScalarView(data.map { UnicodeScalar($0 < 128 ? UInt32($0) : 0xfffd)! }))
        }
        if encoding == .utf16 || encoding == .utf16BigEndian || encoding == .utf16LittleEndian {
            return try ReaderCharset.decoded(data, charset: charset) ?? ""
        }
        if let strict = String(data: data, encoding: encoding) {
            return strict
        }
        let bytes = Array(data)
        return decodeLossy(bytes, range: 0..<bytes.count, encoding: encoding)
    }

    private static func decodeLossy(_ bytes: [UInt8], range: Range<Int>, encoding: String.Encoding) -> String {
        guard !range.isEmpty else { return "" }
        if let strict = String(bytes: bytes[range], encoding: encoding) {
            return strict
        }
        let count = range.count
        if count == 1 { return "\u{FFFD}" }

        // Split on an ASCII byte near the midpoint so valid multi-byte characters stay intact.
        if count > 32 {
            let mid = range.lowerBound + count / 2
            var split: Int?
            var offset = 0
            let limit = min(count / 2, 1024)
            while offset < limit {
                if mid + offset < range.upperBound, bytes[mid + offset] < 0x80 {
                    split = mid + offset
                    break
                }
                if offset > 0, mid - offset > range.lowerBound, bytes[mid - offset] < 0x80 {
                    split = mid - offset
                    break
                }
                offset += 1
            }
            if let split, split > range.lowerBound, split < range.upperBound {
                return decodeLossy(bytes, range: range.lowerBound..<split, encoding: encoding)
                    + decodeLossy(bytes, range: split..<range.upperBound, encoding: encoding)
            }
        }

        // Byte-stepping fallback for short malformed slices or pure high-byte runs.
        var output = ""
        output.reserveCapacity(count)
        var i = range.lowerBound
        while i < range.upperBound {
            let b = bytes[i]
            if b < 0x80 {
                output.unicodeScalars.append(UnicodeScalar(b))
                i += 1
                continue
            }
            var matched = false
            // Try 2-byte, 4-byte (GB18030), 3-byte (EUC-JP), then 1-byte (Windows-1252/Latin1/half-width katakana).
            for length in [2, 4, 3, 1] where i + length <= range.upperBound {
                if let piece = String(bytes: bytes[i..<(i + length)], encoding: encoding), !piece.isEmpty {
                    output.append(piece)
                    i += length
                    matched = true
                    break
                }
            }
            if !matched {
                output.append("\u{FFFD}")
                i += 1
            }
        }
        return output
    }
}
