import Foundation
import Compression

public struct ZipEntry: Equatable {
    public let name: String
    public let data: Data

    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

public enum ZipError: Error, LocalizedError, Equatable {
    case invalidArchive
    case unsupportedCompression(Int)
    case unsafePath
    case corruptArchive
    case limitExceeded

    public var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "不是有效的 ZIP 压缩包。"
        case .unsupportedCompression(let method):
            return "ZIP 压缩方式不支持（method=\(method)）。"
        case .unsafePath:
            return "ZIP 包含不安全的文件路径。"
        case .corruptArchive:
            return "ZIP 压缩包内容已损坏或格式异常。"
        case .limitExceeded:
            return "ZIP 文件条目或解压大小超出安全限制。"
        }
    }
}

public enum ZipReader {
    public static func isZip(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let b0 = data[data.startIndex]
        let b1 = data[data.startIndex + 1]
        let b2 = data[data.startIndex + 2]
        let b3 = data[data.startIndex + 3]
        return (b0 == 0x50 && b1 == 0x4B && ((b2 == 0x03 && b3 == 0x04) || (b2 == 0x05 && b3 == 0x06)))
    }

    public static func extract(
        _ data: Data,
        maxEntries: Int = 64,
        maxEntryBytes: Int = 8 * 1024 * 1024,
        maxTotalBytes: Int = 16 * 1024 * 1024
    ) throws -> [ZipEntry] {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { throw ZipError.invalidArchive }

        guard let eocd = findEOCD(in: bytes) else {
            throw ZipError.invalidArchive
        }
        let totalEntries = Int(readUInt16(bytes, at: eocd + 10))
        let cdSize = Int(readUInt32(bytes, at: eocd + 12))
        let cdOffset = Int(readUInt32(bytes, at: eocd + 16))

        guard totalEntries != 0xFFFF, cdOffset != 0xFFFFFFFF else {
            throw ZipError.corruptArchive
        }
        guard totalEntries <= maxEntries else {
            throw ZipError.limitExceeded
        }
        guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= bytes.count else {
            throw ZipError.corruptArchive
        }

        var entries: [ZipEntry] = []
        var cursor = cdOffset
        var totalExtracted = 0

        for _ in 0..<totalEntries {
            guard cursor + 46 <= cdOffset + cdSize,
                  readUInt32(bytes, at: cursor) == 0x02014B50 else {
                throw ZipError.corruptArchive
            }

            let method = Int(readUInt16(bytes, at: cursor + 10))
            let compressedSize = Int(readUInt32(bytes, at: cursor + 20))
            let uncompressedSize = Int(readUInt32(bytes, at: cursor + 24))
            let nameLen = Int(readUInt16(bytes, at: cursor + 28))
            let extraLen = Int(readUInt16(bytes, at: cursor + 30))
            let commentLen = Int(readUInt16(bytes, at: cursor + 32))
            let localOffset = Int(readUInt32(bytes, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            let nextCursor = nameEnd + extraLen + commentLen
            guard nextCursor <= cdOffset + cdSize else {
                throw ZipError.corruptArchive
            }

            let rawName = String(decoding: bytes[nameStart..<nameEnd], as: UTF8.self)
            cursor = nextCursor

            try validateRelativePath(rawName)
            if rawName.hasSuffix("/") { continue }

            guard compressedSize >= 0, uncompressedSize >= 0,
                  uncompressedSize <= maxEntryBytes,
                  totalExtracted + uncompressedSize <= maxTotalBytes else {
                throw ZipError.limitExceeded
            }
            guard localOffset >= 0, localOffset + 30 <= bytes.count,
                  readUInt32(bytes, at: localOffset) == 0x04034B50 else {
                throw ZipError.corruptArchive
            }

            let localNameLen = Int(readUInt16(bytes, at: localOffset + 26))
            let localExtraLen = Int(readUInt16(bytes, at: localOffset + 28))
            let payloadStart = localOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compressedSize
            guard payloadStart >= 0, payloadEnd <= bytes.count else {
                throw ZipError.corruptArchive
            }

            let outData: Data
            switch method {
            case 0:
                guard compressedSize == uncompressedSize else {
                    throw ZipError.corruptArchive
                }
                outData = Data(bytes[payloadStart..<payloadEnd])
            case 8:
                if uncompressedSize == 0 {
                    outData = Data()
                } else {
                    let capacity = uncompressedSize + 1
                    var dst = [UInt8](repeating: 0, count: capacity)
                    let decodedCount = bytes[payloadStart..<payloadEnd].withUnsafeBufferPointer { srcPtr in
                        compression_decode_buffer(
                            &dst,
                            capacity,
                            srcPtr.baseAddress!,
                            compressedSize,
                            nil,
                            COMPRESSION_ZLIB
                        )
                    }
                    guard decodedCount == uncompressedSize else {
                        throw ZipError.corruptArchive
                    }
                    outData = Data(dst.prefix(decodedCount))
                }
            default:
                throw ZipError.unsupportedCompression(method)
            }

            totalExtracted += outData.count
            entries.append(ZipEntry(name: rawName, data: outData))
        }

        return entries
    }

    private static func findEOCD(in bytes: [UInt8]) -> Int? {
        let minOffset = max(0, bytes.count - 65557)
        var i = bytes.count - 22
        while i >= minOffset {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                let commentLen = Int(readUInt16(bytes, at: i + 20))
                if i + 22 + commentLen == bytes.count {
                    return i
                }
            }
            i -= 1
        }
        return nil
    }

    private static func validateRelativePath(_ path: String) throws {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.hasPrefix("\\"),
              !path.contains("\\"),
              !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
            throw ZipError.unsafePath
        }
        for part in path.split(separator: "/") {
            if part == ".." || part == "." {
                throw ZipError.unsafePath
            }
        }
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
