import Foundation
import CoreFoundation

/// Shared production text codecs, isolated from request construction for differential checks.
enum ReaderCharset {
    static func encoding(_ name: String) throws -> String.Encoding {
        switch name.lowercased().replacingOccurrences(of: "_", with: "-") {
        case "utf-8", "utf8", "uft-8", "uft8": return .utf8
        case "us-ascii", "ascii": return .ascii
        case "utf-16", "utf16": return .utf16
        case "utf-16le", "utf16le": return .utf16LittleEndian
        case "utf-16be", "utf16be": return .utf16BigEndian
        case "iso-8859-1", "iso8859-1", "latin1", "latin-1": return .isoLatin1
        case "windows-1252", "cp1252": return .windowsCP1252
        case "shift-jis", "shiftjis", "sjis": return .shiftJIS
        case "euc-jp", "eucjp": return .japaneseEUC
        case "gbk", "gb2312", "gb18030":
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        case "big5", "big-5":
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5.rawValue)))
        default: throw ReaderError.unsupported("字符编码 \(name)")
        }
    }

    static func encoded(_ text: String, charset: String) throws -> Data {
        let encoding = try encoding(charset)
        if encoding == .ascii { return Data(text.unicodeScalars.map { $0.value < 128 ? UInt8($0.value) : 63 }) }
        if encoding == .isoLatin1 { return Data(text.unicodeScalars.map { $0.value < 256 ? UInt8($0.value) : 63 }) }
        if encoding == .utf16 {
            if text.isEmpty { return Data() }
            guard let bytes = text.data(using: .utf16BigEndian) else { throw ReaderError.encoding }
            return Data([0xfe, 0xff]) + bytes
        }
        guard let bytes = text.data(using: encoding) else { throw ReaderError.encoding }
        return bytes
    }
    static func decoded(_ data: Data, charset: String) throws -> String? {
        let encoding = try encoding(charset)
        if encoding == .ascii { return String(String.UnicodeScalarView(data.map { UnicodeScalar($0 < 128 ? UInt32($0) : 0xfffd)! })) }
        if [.utf16, .utf16BigEndian, .utf16LittleEndian].contains(encoding) {
            var bytes = Array(data); var littleEndian = encoding == .utf16LittleEndian
            if encoding == .utf16 {
                if bytes.starts(with: [0xff, 0xfe]) { littleEndian = true; bytes.removeFirst(2) }
                else if bytes.starts(with: [0xfe, 0xff]) { bytes.removeFirst(2) }
            }
            var units: [UInt16] = []; units.reserveCapacity((bytes.count + 1) / 2)
            var index = 0
            while index + 1 < bytes.count {
                let first = UInt16(bytes[index]), second = UInt16(bytes[index + 1])
                units.append(littleEndian ? first | (second << 8) : (first << 8) | second)
                index += 2
            }
            if index < bytes.count { units.append(0xfffd) }
            var text = ""; var cursor = 0
            while cursor < units.count {
                let unit = UInt32(units[cursor]); cursor += 1
                let scalar: UInt32
                if (0xd800...0xdbff).contains(unit) {
                    if cursor < units.count {
                        let next = UInt32(units[cursor]); cursor += 1
                        scalar = (0xdc00...0xdfff).contains(next) ? 0x10000 + ((unit - 0xd800) << 10) + next - 0xdc00 : 0xfffd
                    } else { scalar = 0xfffd }
                } else { scalar = (0xdc00...0xdfff).contains(unit) ? 0xfffd : unit }
                text.unicodeScalars.append(UnicodeScalar(scalar)!)
            }
            return text
        }
        return String(data: data, encoding: encoding)
    }

}
