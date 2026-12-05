import Foundation

public struct LegadoThemeRecord: Codable, Equatable, Identifiable {
    public let id: String
    public let themeName: String
    public let isNightTheme: Bool
    public let primaryColor: String
    public let accentColor: String
    public let backgroundColor: String
    public let bottomBackground: String
    public let isBuiltIn: Bool

    public init(
        id: String? = nil,
        themeName: String,
        isNightTheme: Bool,
        primaryColor: String,
        accentColor: String,
        backgroundColor: String,
        bottomBackground: String,
        isBuiltIn: Bool = false
    ) {
        let trimmedName = themeName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.themeName = trimmedName
        self.isNightTheme = isNightTheme
        self.primaryColor = primaryColor.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accentColor = accentColor.trimmingCharacters(in: .whitespacesAndNewlines)
        self.backgroundColor = backgroundColor.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bottomBackground = bottomBackground.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isBuiltIn = isBuiltIn
        self.id = id ?? Self.makeID(themeName: trimmedName, isNightTheme: isNightTheme)
    }

    public static func makeID(themeName: String, isNightTheme: Bool) -> String {
        let trimmed = themeName.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(trimmed)::\(isNightTheme ? "night" : "day")"
    }

    public static func isValidColorHex(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("#") else { return false }
        let hex = s.dropFirst()
        guard hex.count == 3 || hex.count == 6 || hex.count == 8 else { return false }
        return hex.allSatisfy(\.isHexDigit)
    }

    /// 4 curated Legado themes from AOAOSTAR (WeChat Read & MoInk Day/Night).
    public static let builtInPresets: [LegadoThemeRecord] = [
        LegadoThemeRecord(
            id: "builtin::wechat-day",
            themeName: "微信阅读 - 日间",
            isNightTheme: false,
            primaryColor: "#fff4f5f7",
            accentColor: "#ff3897f1",
            backgroundColor: "#fff4f5f7",
            bottomBackground: "#ffffffff",
            isBuiltIn: true
        ),
        LegadoThemeRecord(
            id: "builtin::wechat-night",
            themeName: "微信阅读 - 夜间",
            isNightTheme: true,
            primaryColor: "#ff000000",
            accentColor: "#ff3897f1",
            backgroundColor: "#ff000000",
            bottomBackground: "#ff1a1a1a",
            isBuiltIn: true
        ),
        LegadoThemeRecord(
            id: "builtin::moink-day",
            themeName: "厚墨 - 日间",
            isNightTheme: false,
            primaryColor: "#fff9f2e8",
            accentColor: "#ff404048",
            backgroundColor: "#fff9f2e8",
            bottomBackground: "#fff9f2e8",
            isBuiltIn: true
        ),
        LegadoThemeRecord(
            id: "builtin::moink-night",
            themeName: "厚墨 - 夜间",
            isNightTheme: true,
            primaryColor: "#ff333949",
            accentColor: "#ff00bbca",
            backgroundColor: "#ff333949",
            bottomBackground: "#ff333949",
            isBuiltIn: true
        )
    ]
}

public struct ThemePack {
    public static let maximumBytes = 2 * 1024 * 1024
    public let inputCount: Int
    public let themes: [LegadoThemeRecord]
    public let rejected: [RejectedSource]
    public let duplicateCount: Int

    public static func decode(_ data: Data) throws -> ThemePack {
        guard data.count <= maximumBytes else { throw SourceImportError.tooLarge }
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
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

        var records: [LegadoThemeRecord] = []
        var positions: [String: Int] = [:]
        var rejected: [RejectedSource] = []
        var duplicates = 0

        for (offset, entry) in entries.enumerated() {
            guard let fields = entry as? [String: Any],
                  let name = (fields["themeName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else {
                rejected.append(RejectedSource(position: offset + 1, reason: "缺少非空 themeName。"))
                continue
            }
            let bg = (fields["backgroundColor"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let accent = (fields["accentColor"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let primary = (fields["primaryColor"] as? String ?? bg).trimmingCharacters(in: .whitespacesAndNewlines)
            let bottom = (fields["bottomBackground"] as? String ?? bg).trimmingCharacters(in: .whitespacesAndNewlines)

            guard LegadoThemeRecord.isValidColorHex(bg),
                  LegadoThemeRecord.isValidColorHex(accent),
                  LegadoThemeRecord.isValidColorHex(primary),
                  LegadoThemeRecord.isValidColorHex(bottom) else {
                rejected.append(RejectedSource(position: offset + 1, reason: "主题「\(name)」包含无效颜色十六进制值。"))
                continue
            }

            let isNight: Bool
            if let flag = fields["isNightTheme"] as? Bool {
                isNight = flag
            } else if let num = fields["isNightTheme"] as? Int {
                isNight = num != 0
            } else {
                isNight = false
            }

            let record = LegadoThemeRecord(
                id: (fields["id"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                themeName: name,
                isNightTheme: isNight,
                primaryColor: primary,
                accentColor: accent,
                backgroundColor: bg,
                bottomBackground: bottom,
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

        return ThemePack(inputCount: entries.count, themes: records, rejected: rejected, duplicateCount: duplicates)
    }
}

public final class ThemeLibrary {
    public private(set) var themes: [LegadoThemeRecord] = []
    private let file: URL
    private var loaded = false

    public init(file: URL) { self.file = file }

    public func load() throws {
        loaded = false
        guard FileManager.default.fileExists(atPath: file.path) else {
            themes = []
            loaded = true
            return
        }
        let data = try Data(contentsOf: file)
        let decoded = try JSONDecoder().decode([LegadoThemeRecord].self, from: data)
        themes = decoded.map {
            LegadoThemeRecord(
                id: $0.id,
                themeName: $0.themeName,
                isNightTheme: $0.isNightTheme,
                primaryColor: $0.primaryColor,
                accentColor: $0.accentColor,
                backgroundColor: $0.backgroundColor,
                bottomBackground: $0.bottomBackground,
                isBuiltIn: false
            )
        }
        loaded = true
    }

    public func merge(_ pack: ThemePack) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        guard !pack.themes.isEmpty else { throw SourceLibraryError.emptyImport }
        var next = themes
        var indices = Dictionary(uniqueKeysWithValues: next.enumerated().map { ($0.element.id, $0.offset) })
        for theme in pack.themes {
            let custom = LegadoThemeRecord(
                id: theme.id,
                themeName: theme.themeName,
                isNightTheme: theme.isNightTheme,
                primaryColor: theme.primaryColor,
                accentColor: theme.accentColor,
                backgroundColor: theme.backgroundColor,
                bottomBackground: theme.bottomBackground,
                isBuiltIn: false
            )
            if let index = indices[custom.id] { next[index] = custom }
            else { indices[custom.id] = next.count; next.append(custom) }
        }
        try persist(next)
    }

    public func remove(ids: Set<String>) throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        let next = themes.filter { !ids.contains($0.id) }
        try persist(next)
    }

    public func clear() throws {
        guard loaded else { throw SourceLibraryError.damagedStore }
        try persist([])
    }

    private func persist(_ next: [LegadoThemeRecord]) throws {
        let data = try JSONEncoder().encode(next)
        guard data.count <= ThemePack.maximumBytes else { throw SourceImportError.tooLarge }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        themes = next
    }
}
