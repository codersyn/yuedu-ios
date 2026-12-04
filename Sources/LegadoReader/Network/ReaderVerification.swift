import Foundation
import ImageIO

public enum ReaderVerificationImage {
    case remote(URLRequest)
    case embedded(Data)

    public static let maximumBytes = 2 * 1024 * 1024
    static func dataURI(_ text: String) throws -> Data {
        guard text.hasPrefix("data:image"), let comma = text.firstIndex(of: ","),
              text[..<comma].hasSuffix(";base64") else {
            throw ReaderError.configuration("图片验证码需要 base64 图片 data URI")
        }
        var value = ""
        for byte in text[text.index(after: comma)...].utf8 {
            if [9, 10, 13, 32].contains(byte) { continue }
            guard (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || [43, 47, 61].contains(byte) else {
                throw ReaderError.configuration("图片验证码 data URI 的 Base64 无效")
            }
            value.append(Character(UnicodeScalar(byte)))
        }
        if value.count % 4 == 2 { value += "==" }
        else if value.count % 4 == 3 { value += "=" }
        guard let data = Data(base64Encoded: value), !data.isEmpty else {
            throw ReaderError.configuration("图片验证码 data URI 的 Base64 无效")
        }
        guard data.count <= maximumBytes else { throw ReaderError.unsupported("图片验证码超过 2 MiB") }
        return data
    }
    public static func decode(_ data: Data) throws -> CGImage {
        guard data.count <= maximumBytes else { throw ReaderError.unsupported("图片验证码超过 2 MiB") }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue else { throw invalidImage() }
        guard width > 0, height > 0, width <= 4096, height <= 4096, width * height <= 2 * 1024 * 1024 else {
            throw ReaderError.unsupported("图片验证码尺寸超过解码边界")
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else { throw invalidImage() }
        return image
    }
    private static func invalidImage() -> Error {
        NSError(domain: "图片验证码", code: 1, userInfo: [NSLocalizedDescriptionKey: "验证码响应无法读取为图片，原因待确认。"])
    }
}

public struct ReaderVerificationRequest: Identifiable {
    public let id: UUID
    public let image: ReaderVerificationImage
    public let cookies: [HTTPCookie]
    public let timeout: TimeInterval
    private let pending: () -> Bool
    public var isActive: Bool { pending() }
    init(image: ReaderVerificationImage, cookies: [HTTPCookie], timeout: TimeInterval,
         gate: InteractionWait<ReaderVerificationResult>) {
        id = UUID(); self.image = image; self.cookies = cookies; self.timeout = timeout
        pending = { gate.isPending }
    }
}

public struct ReaderVerificationResult {
    public let text: String
    public let cookies: [HTTPCookie]
    public init(text: String, cookies: [HTTPCookie]) { self.text = text; self.cookies = cookies }
    public static func checkedText(_ text: String) throws -> String {
        guard text.utf8.count <= 4096 else { throw ReaderError.unsupported("验证码输入超过 4 KiB") }
        // Pinned Kotlin Char.isWhitespace = Java isWhitespace || isSpaceChar.
        let blank = text.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 9...13, 28...32, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000: return true
            default: return false
            }
        }
        guard !blank else { throw ReaderInteractionError.emptyCode }
        return text
    }
}
