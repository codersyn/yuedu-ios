import Foundation

public struct ReadConfigRecord: Codable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let bgType: Int
    public let bgStr: String
    public let bgAlpha: Int
    public let bgTypeNight: Int
    public let bgStrNight: String
    public let textColor: String
    public let textColorNight: String
    public let textSize: Double
    public let textBold: Int
    public let letterSpacing: Double
    public let lineSpacingExtra: Int
    public let paragraphSpacing: Int
    public let paragraphIndent: String
    public let titleMode: Int
    public let titleSize: Int
    public let titleTopSpacing: Int
    public let titleBottomSpacing: Int
    public let paddingTop: Int
    public let paddingBottom: Int
    public let paddingLeft: Int
    public let paddingRight: Int
    public let headerMode: Int
    public let footerMode: Int
    public let showHeaderLine: Bool
    public let showFooterLine: Bool
    public let tipColor: Int?
    public let tipHeaderLeft: Int
    public let tipHeaderMiddle: Int
    public let tipHeaderRight: Int
    public let tipFooterLeft: Int
    public let tipFooterMiddle: Int
    public let tipFooterRight: Int
    public let bgImageBase64: String?
    public let isBuiltIn: Bool

    public init(
        id: String? = nil,
        name: String,
        bgType: Int = 0,
        bgStr: String = "#fff5f0e6",
        bgAlpha: Int = 100,
        bgTypeNight: Int = 0,
        bgStrNight: String = "#ff0e0e0e",
        textColor: String = "#ff3c3021",
        textColorNight: String = "#ffbfbfbf",
        textSize: Double = 18,
        textBold: Int = 0,
        letterSpacing: Double = 0.02,
        lineSpacingExtra: Int = 15,
        paragraphSpacing: Int = 10,
        paragraphIndent: String = "　　",
        titleMode: Int = 0,
        titleSize: Int = 4,
        titleTopSpacing: Int = 10,
        titleBottomSpacing: Int = 20,
        paddingTop: Int = 10,
        paddingBottom: Int = 10,
        paddingLeft: Int = 20,
        paddingRight: Int = 20,
        headerMode: Int = 0,
        footerMode: Int = 0,
        showHeaderLine: Bool = false,
        showFooterLine: Bool = false,
        tipColor: Int? = nil,
        tipHeaderLeft: Int = 0,
        tipHeaderMiddle: Int = 0,
        tipHeaderRight: Int = 0,
        tipFooterLeft: Int = 6,
        tipFooterMiddle: Int = 7,
        tipFooterRight: Int = 9,
        bgImageBase64: String? = nil,
        isBuiltIn: Bool = false
    ) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id.flatMap { $0.isEmpty ? nil : $0 } ?? "readconfig::\(trimmedName)"
        self.name = trimmedName
        self.bgType = bgType
        self.bgStr = bgStr.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bgAlpha = max(0, min(100, bgAlpha))
        self.bgTypeNight = bgTypeNight
        self.bgStrNight = bgStrNight.trimmingCharacters(in: .whitespacesAndNewlines)
        self.textColor = textColor.trimmingCharacters(in: .whitespacesAndNewlines)
        self.textColorNight = textColorNight.trimmingCharacters(in: .whitespacesAndNewlines)
        self.textSize = max(12, min(36, textSize))
        self.textBold = textBold
        self.letterSpacing = letterSpacing
        self.lineSpacingExtra = lineSpacingExtra
        self.paragraphSpacing = max(0, paragraphSpacing)
        self.paragraphIndent = paragraphIndent
        self.titleMode = titleMode
        self.titleSize = titleSize
        self.titleTopSpacing = max(0, titleTopSpacing)
        self.titleBottomSpacing = max(0, titleBottomSpacing)
        self.paddingTop = max(0, paddingTop)
        self.paddingBottom = max(0, paddingBottom)
        self.paddingLeft = max(8, paddingLeft)
        self.paddingRight = max(8, paddingRight)
        self.headerMode = headerMode
        self.footerMode = footerMode
        self.showHeaderLine = showHeaderLine
        self.showFooterLine = showFooterLine
        self.tipColor = tipColor
        self.tipHeaderLeft = tipHeaderLeft
        self.tipHeaderMiddle = tipHeaderMiddle
        self.tipHeaderRight = tipHeaderRight
        self.tipFooterLeft = tipFooterLeft
        self.tipFooterMiddle = tipFooterMiddle
        self.tipFooterRight = tipFooterRight
        self.bgImageBase64 = bgImageBase64
        self.isBuiltIn = isBuiltIn
    }

    /// Exact preset from AOAOSTAR `e99a592f.zip` ("番茄小说") + classic editorial book preset.
    public static let builtInPresets: [ReadConfigRecord] = [
        ReadConfigRecord(
            id: "builtin::fanqie",
            name: "番茄小说",
            bgType: 0,
            bgStr: "#ffded9c5",
            bgAlpha: 100,
            bgTypeNight: 0,
            bgStrNight: "#ff0e0e0e",
            textColor: "#ff5b4928",
            textColorNight: "#ffbfbfbf",
            textSize: 17,
            textBold: 0,
            letterSpacing: 0.0,
            lineSpacingExtra: 14,
            paragraphSpacing: 8,
            paragraphIndent: "　　",
            titleMode: 0,
            titleSize: 0,
            titleTopSpacing: 0,
            titleBottomSpacing: 0,
            paddingTop: 12,
            paddingBottom: 11,
            paddingLeft: 21,
            paddingRight: 20,
            headerMode: 1,
            footerMode: 0,
            showHeaderLine: false,
            showFooterLine: true,
            tipColor: -10461088,
            tipHeaderLeft: 1,
            tipHeaderMiddle: 0,
            tipHeaderRight: 0,
            tipFooterLeft: 6,
            tipFooterMiddle: 7,
            tipFooterRight: 9,
            bgImageBase64: nil,
            isBuiltIn: true
        ),
        ReadConfigRecord(
            id: "builtin::editorial-book",
            name: "精排书版",
            bgType: 0,
            bgStr: "#fff4eedc",
            bgAlpha: 100,
            bgTypeNight: 0,
            bgStrNight: "#ff15191a",
            textColor: "#ff2d2419",
            textColorNight: "#ffc9d0d2",
            textSize: 18,
            textBold: 0,
            letterSpacing: 0.03,
            lineSpacingExtra: 16,
            paragraphSpacing: 14,
            paragraphIndent: "　　",
            titleMode: 1,
            titleSize: 6,
            titleTopSpacing: 16,
            titleBottomSpacing: 26,
            paddingTop: 14,
            paddingBottom: 14,
            paddingLeft: 24,
            paddingRight: 24,
            headerMode: 0,
            footerMode: 0,
            showHeaderLine: false,
            showFooterLine: false,
            tipColor: nil,
            bgImageBase64: nil,
            isBuiltIn: true
        )
    ]

    public var summaryDescription: String {
        let lineMult = String(format: "%.1fx", Double(max(10, lineSpacingExtra)) / 10.0)
        return "\(Int(textSize))pt · \(lineMult)行距 · 段距\(paragraphSpacing) · 边距\(paddingLeft)"
    }
}

public struct ReadConfigPack {
    public static let maximumBytes = 16 * 1024 * 1024
    private static let maxEmbeddedImageBytes = 2 * 1024 * 1024

    public let inputCount: Int
    public let configs: [ReadConfigRecord]
    public let rejected: [RejectedSource]
    public let duplicateCount: Int

    public static func decode(_ data: Data) throws -> ReadConfigPack {
        guard data.count <= maximumBytes else { throw SourceImportError.tooLarge }

        let jsonData: Data
        let zipEntries: [ZipEntry]
        if ZipReader.isZip(data) {
            zipEntries = try ZipReader.extract(data)
            if let primary = zipEntries.first(where: { ($0.name as NSString).lastPathComponent.lowercased() == "readconfig.json" })
                ?? zipEntries.first(where: { $0.name.lowercased().hasSuffix(".json") }) {
                jsonData = primary.data
            } else {
                throw SourceImportError.invalidJSON
            }
        } else {
            zipEntries = []
            jsonData = data
        }

        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed])
        } catch {
            throw SourceImportError.invalidJSON
        }

        let entries: [Any]
        if let array = root as? [Any] {
            entries = array
        } else if let object = root as? [String: Any] {
            entries = [object]
        } else {
            throw SourceImportError.invalidRoot
        }

        var records: [ReadConfigRecord] = []
        var positions: [String: Int] = [:]
        var rejected: [RejectedSource] = []
        var duplicates = 0

        for (offset, entry) in entries.enumerated() {
            guard let fields = entry as? [String: Any],
                  let name = (fields["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else {
                rejected.append(RejectedSource(position: offset + 1, reason: "缺少非空排版名称 name。"))
                continue
            }

            let bgStr = (fields["bgStr"] as? String ?? "#fff5f0e6").trimmingCharacters(in: .whitespacesAndNewlines)
            let bgStrNight = (fields["bgStrNight"] as? String ?? "#ff0e0e0e").trimmingCharacters(in: .whitespacesAndNewlines)
            let textColor = (fields["textColor"] as? String ?? "#ff3c3021").trimmingCharacters(in: .whitespacesAndNewlines)
            let textColorNight = (fields["textColorNight"] as? String ?? "#ffbfbfbf").trimmingCharacters(in: .whitespacesAndNewlines)

            var bgBase64 = fields["bgImageBase64"] as? String
            if bgBase64 == nil && !zipEntries.isEmpty {
                bgBase64 = findEmbeddedImageBase64(bgStr: bgStr, in: zipEntries)
            }

            let record = ReadConfigRecord(
                id: (fields["id"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                name: name,
                bgType: parseInt(fields["bgType"]) ?? 0,
                bgStr: bgStr,
                bgAlpha: parseInt(fields["bgAlpha"]) ?? 100,
                bgTypeNight: parseInt(fields["bgTypeNight"]) ?? 0,
                bgStrNight: bgStrNight,
                textColor: textColor,
                textColorNight: textColorNight,
                textSize: parseDouble(fields["textSize"]) ?? 18,
                textBold: parseInt(fields["textBold"]) ?? 0,
                letterSpacing: parseDouble(fields["letterSpacing"]) ?? 0.0,
                lineSpacingExtra: parseInt(fields["lineSpacingExtra"]) ?? 14,
                paragraphSpacing: parseInt(fields["paragraphSpacing"]) ?? 8,
                paragraphIndent: fields["paragraphIndent"] as? String ?? "　　",
                titleMode: parseInt(fields["titleMode"]) ?? 0,
                titleSize: parseInt(fields["titleSize"]) ?? 0,
                titleTopSpacing: parseInt(fields["titleTopSpacing"]) ?? 0,
                titleBottomSpacing: parseInt(fields["titleBottomSpacing"]) ?? 0,
                paddingTop: parseInt(fields["paddingTop"]) ?? 12,
                paddingBottom: parseInt(fields["paddingBottom"]) ?? 11,
                paddingLeft: parseInt(fields["paddingLeft"]) ?? 20,
                paddingRight: parseInt(fields["paddingRight"]) ?? 20,
                headerMode: parseInt(fields["headerMode"]) ?? 0,
                footerMode: parseInt(fields["footerMode"]) ?? 0,
                showHeaderLine: parseBool(fields["showHeaderLine"]) ?? false,
                showFooterLine: parseBool(fields["showFooterLine"]) ?? false,
                tipColor: parseInt(fields["tipColor"]),
                tipHeaderLeft: parseInt(fields["tipHeaderLeft"]) ?? 0,
                tipHeaderMiddle: parseInt(fields["tipHeaderMiddle"]) ?? 0,
                tipHeaderRight: parseInt(fields["tipHeaderRight"]) ?? 0,
                tipFooterLeft: parseInt(fields["tipFooterLeft"]) ?? 6,
                tipFooterMiddle: parseInt(fields["tipFooterMiddle"]) ?? 7,
                tipFooterRight: parseInt(fields["tipFooterRight"]) ?? 9,
                bgImageBase64: bgBase64,
                isBuiltIn: false
            )

            if let existing = positions[record.id] {
                records[existing] = record
                duplicates += 1
            } else {
                positions[record.id] = records.count
                records.append(record)
            }
        }

        return ReadConfigPack(inputCount: entries.count, configs: records, rejected: rejected, duplicateCount: duplicates)
    }

    private static func findEmbeddedImageBase64(bgStr: String, in entries: [ZipEntry]) -> String? {
        let imageExts = Set(["jpg", "jpeg", "png", "webp", "bmp"])
        let bgLast = (bgStr as NSString).lastPathComponent.lowercased()
        if !bgLast.isEmpty,
           let matched = entries.first(where: { ($0.name as NSString).lastPathComponent.lowercased() == bgLast }),
           matched.data.count <= maxEmbeddedImageBytes,
           imageExts.contains((matched.name as NSString).pathExtension.lowercased()) {
            return matched.data.base64EncodedString()
        }
        if !bgStr.hasPrefix("#"),
           let anyImage = entries.first(where: { imageExts.contains(($0.name as NSString).pathExtension.lowercased()) }),
           anyImage.data.count <= maxEmbeddedImageBytes {
            return anyImage.data.base64EncodedString()
        }
        return nil
    }

    private static func parseInt(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double, d.isFinite, d >= Double(Int.min), d <= Double(Int.max) { return Int(d) }
        if let s = value as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private static func parseDouble(_ value: Any?) -> Double? {
        if let d = value as? Double, d.isFinite { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String, let d = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)), d.isFinite { return d }
        return nil
    }

    private static func parseBool(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let i = value as? Int { return i != 0 }
        if let s = value as? String {
            let low = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if low == "true" || low == "1" { return true }
            if low == "false" || low == "0" { return false }
        }
        return nil
    }
}

public final class ReadConfigLibrary {
    public private(set) var configs: [ReadConfigRecord] = []
    private let file: URL
    private var loaded = false

    public init(file: URL) { self.file = file }

    public func load() throws {
        loaded = false
        guard FileManager.default.fileExists(atPath: file.path) else {
            configs = []
            loaded = true
            return
        }
        let data = try Data(contentsOf: file)
        let decoded = try JSONDecoder().decode([ReadConfigRecord].self, from: data)
        configs = decoded.map {
            ReadConfigRecord(
                id: $0.id,
                name: $0.name,
                bgType: $0.bgType,
                bgStr: $0.bgStr,
                bgAlpha: $0.bgAlpha,
                bgTypeNight: $0.bgTypeNight,
                bgStrNight: $0.bgStrNight,
                textColor: $0.textColor,
                textColorNight: $0.textColorNight,
                textSize: $0.textSize,
                textBold: $0.textBold,
                letterSpacing: $0.letterSpacing,
                lineSpacingExtra: $0.lineSpacingExtra,
                paragraphSpacing: $0.paragraphSpacing,
                paragraphIndent: $0.paragraphIndent,
                titleMode: $0.titleMode,
                titleSize: $0.titleSize,
                titleTopSpacing: $0.titleTopSpacing,
                titleBottomSpacing: $0.titleBottomSpacing,
                paddingTop: $0.paddingTop,
                paddingBottom: $0.paddingBottom,
                paddingLeft: $0.paddingLeft,
                paddingRight: $0.paddingRight,
                headerMode: $0.headerMode,
                footerMode: $0.footerMode,
                showHeaderLine: $0.showHeaderLine,
                showFooterLine: $0.showFooterLine,
                tipColor: $0.tipColor,
                tipHeaderLeft: $0.tipHeaderLeft,
                tipHeaderMiddle: $0.tipHeaderMiddle,
                tipHeaderRight: $0.tipHeaderRight,
                tipFooterLeft: $0.tipFooterLeft,
                tipFooterMiddle: $0.tipFooterMiddle,
                tipFooterRight: $0.tipFooterRight,
                bgImageBase64: $0.bgImageBase64,
                isBuiltIn: false
            )
        }
        loaded = true
    }

    public func merge(_ pack: ReadConfigPack) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        guard !pack.configs.isEmpty else { throw SourceLibraryError.emptyImport }
        var next = configs
        var indices = Dictionary(uniqueKeysWithValues: next.enumerated().map { ($0.element.id, $0.offset) })
        for config in pack.configs {
            let custom = ReadConfigRecord(
                id: config.id,
                name: config.name,
                bgType: config.bgType,
                bgStr: config.bgStr,
                bgAlpha: config.bgAlpha,
                bgTypeNight: config.bgTypeNight,
                bgStrNight: config.bgStrNight,
                textColor: config.textColor,
                textColorNight: config.textColorNight,
                textSize: config.textSize,
                textBold: config.textBold,
                letterSpacing: config.letterSpacing,
                lineSpacingExtra: config.lineSpacingExtra,
                paragraphSpacing: config.paragraphSpacing,
                paragraphIndent: config.paragraphIndent,
                titleMode: config.titleMode,
                titleSize: config.titleSize,
                titleTopSpacing: config.titleTopSpacing,
                titleBottomSpacing: config.titleBottomSpacing,
                paddingTop: config.paddingTop,
                paddingBottom: config.paddingBottom,
                paddingLeft: config.paddingLeft,
                paddingRight: config.paddingRight,
                headerMode: config.headerMode,
                footerMode: config.footerMode,
                showHeaderLine: config.showHeaderLine,
                showFooterLine: config.showFooterLine,
                tipColor: config.tipColor,
                tipHeaderLeft: config.tipHeaderLeft,
                tipHeaderMiddle: config.tipHeaderMiddle,
                tipHeaderRight: config.tipHeaderRight,
                tipFooterLeft: config.tipFooterLeft,
                tipFooterMiddle: config.tipFooterMiddle,
                tipFooterRight: config.tipFooterRight,
                bgImageBase64: config.bgImageBase64,
                isBuiltIn: false
            )
            if let index = indices[custom.id] { next[index] = custom }
            else { indices[custom.id] = next.count; next.append(custom) }
        }
        try persist(next)
    }

    public func remove(ids: Set<String>) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        let next = configs.filter { !ids.contains($0.id) }
        try persist(next)
    }

    public func clear() throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        try persist([])
    }

    private func persist(_ next: [ReadConfigRecord]) throws {
        let data = try JSONEncoder().encode(next)
        guard data.count <= ReadConfigPack.maximumBytes else { throw SourceImportError.tooLarge }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        configs = next
    }
}
