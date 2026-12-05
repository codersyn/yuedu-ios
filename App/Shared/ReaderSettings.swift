import SwiftUI
import UIKit
import LegadoImport
import LegadoReader

enum ReadingMode: String, CaseIterable, Identifiable {
    case page, scroll
    var id: String { rawValue }
    var label: String {
        switch self {
        case .page: return "翻页"
        case .scroll: return "滚动"
        }
    }
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case day, sepia, green, night
    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "纸白"
        case .sepia: return "古宣"
        case .green: return "青瓷"
        case .night: return "墨夜"
        }
    }

    var backgroundColor: Color {
        switch self {
        case .day: return Color(red: 0.980, green: 0.984, blue: 0.980)
        case .sepia: return Color(red: 0.955, green: 0.925, blue: 0.855)
        case .green: return Color(red: 0.863, green: 0.914, blue: 0.875)
        case .night: return Color(red: 0.082, green: 0.098, blue: 0.102)
        }
    }

    var uiTextColor: UIColor {
        switch self {
        case .day: return UIColor(red: 0.102, green: 0.125, blue: 0.118, alpha: 1)
        case .sepia: return UIColor(red: 0.235, green: 0.188, blue: 0.129, alpha: 1)
        case .green: return UIColor(red: 0.102, green: 0.169, blue: 0.133, alpha: 1)
        case .night: return UIColor(red: 0.788, green: 0.816, blue: 0.824, alpha: 1)
        }
    }

    var textColor: Color { Color(uiTextColor) }

    var secondaryTextColor: Color {
        switch self {
        case .night: return Color(red: 0.545, green: 0.588, blue: 0.596)
        default: return textColor.opacity(0.62)
        }
    }

    var barColor: Color {
        switch self {
        case .night: return Color(red: 0.114, green: 0.133, blue: 0.141)
        default: return backgroundColor
        }
    }

    var colorScheme: ColorScheme? {
        self == .night ? .dark : .light
    }
}

enum ChineseConversionMode: String, CaseIterable, Identifiable {
    case none, t2s, s2t
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "原样"
        case .t2s: return "繁转简"
        case .s2t: return "简转繁"
        }
    }
}

@MainActor
final class ReaderSettings: ObservableObject {
    @Published var readingMode: ReadingMode {
        didSet { UserDefaults.standard.set(readingMode.rawValue, forKey: "reader.mode") }
    }
    @Published var theme: ReaderTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "reader.theme") }
    }
    @Published var appThemeID: String {
        didSet { UserDefaults.standard.set(appThemeID, forKey: "reader.appThemeID") }
    }
    @Published var readerLegadoThemeID: String {
        didSet { UserDefaults.standard.set(readerLegadoThemeID, forKey: "reader.legadoThemeID") }
    }
    @Published var activeReadConfigID: String {
        didSet { UserDefaults.standard.set(activeReadConfigID, forKey: "reader.activeReadConfigID") }
    }
    @Published var useReadConfigColors: Bool {
        didSet { UserDefaults.standard.set(useReadConfigColors, forKey: "reader.useReadConfigColors") }
    }

    @Published var fontSize: Double {
        didSet { UserDefaults.standard.set(fontSize, forKey: "reader.fontSize") }
    }
    @Published var lineSpacing: Double {
        didSet { UserDefaults.standard.set(lineSpacing, forKey: "reader.lineSpacing") }
    }
    @Published var paragraphSpacing: Double {
        didSet { UserDefaults.standard.set(paragraphSpacing, forKey: "reader.paragraphSpacing") }
    }
    @Published var letterSpacing: Double {
        didSet { UserDefaults.standard.set(letterSpacing, forKey: "reader.letterSpacing") }
    }
    @Published var paragraphIndent: String {
        didSet { UserDefaults.standard.set(paragraphIndent, forKey: "reader.paragraphIndent") }
    }
    @Published var textBold: Int {
        didSet { UserDefaults.standard.set(textBold, forKey: "reader.textBold") }
    }
    @Published var titleMode: Int {
        didSet { UserDefaults.standard.set(titleMode, forKey: "reader.titleMode") }
    }
    @Published var titleSizeOffset: Double {
        didSet { UserDefaults.standard.set(titleSizeOffset, forKey: "reader.titleSizeOffset") }
    }
    @Published var titleTopSpacing: Double {
        didSet { UserDefaults.standard.set(titleTopSpacing, forKey: "reader.titleTopSpacing") }
    }
    @Published var titleBottomSpacing: Double {
        didSet { UserDefaults.standard.set(titleBottomSpacing, forKey: "reader.titleBottomSpacing") }
    }
    @Published var horizontalMargin: Double {
        didSet { UserDefaults.standard.set(horizontalMargin, forKey: "reader.margin") }
    }
    @Published var paddingTop: Double {
        didSet { UserDefaults.standard.set(paddingTop, forKey: "reader.paddingTop") }
    }
    @Published var paddingBottom: Double {
        didSet { UserDefaults.standard.set(paddingBottom, forKey: "reader.paddingBottom") }
    }
    @Published var showHeaderLine: Bool {
        didSet { UserDefaults.standard.set(showHeaderLine, forKey: "reader.showHeaderLine") }
    }
    @Published var showFooterLine: Bool {
        didSet { UserDefaults.standard.set(showFooterLine, forKey: "reader.showFooterLine") }
    }

    @Published var chineseMode: ChineseConversionMode {
        didSet { UserDefaults.standard.set(chineseMode.rawValue, forKey: "reader.chineseMode") }
    }
    /// Number of chapters to pre-cache ahead while reading (0 = off, -1 = entire book).
    @Published var autoCacheCount: Int {
        didSet { UserDefaults.standard.set(autoCacheCount, forKey: "reader.autoCacheCount") }
    }
    /// Automatically pre-cache bookshelf books on add and app launch.
    @Published var autoCacheOnShelf: Bool {
        didSet { UserDefaults.standard.set(autoCacheOnShelf, forKey: "reader.autoCacheOnShelf") }
    }

    @Published private(set) var activeAppColors: ResolvedLegadoColors?
    @Published private(set) var activeReaderColors: ResolvedLegadoColors?
    @Published private(set) var activeReadConfigColors: ResolvedLegadoColors?
    @Published private(set) var activeReadConfigBgImage: UIImage?
    @Published private(set) var activeReadConfigBgAlpha: Double = 1.0

    init() {
        let defaults = UserDefaults.standard
        readingMode = ReadingMode(rawValue: defaults.string(forKey: "reader.mode") ?? "") ?? .page
        theme = ReaderTheme(rawValue: defaults.string(forKey: "reader.theme") ?? "") ?? .sepia
        appThemeID = defaults.string(forKey: "reader.appThemeID") ?? ""
        readerLegadoThemeID = defaults.string(forKey: "reader.legadoThemeID") ?? ""
        activeReadConfigID = defaults.string(forKey: "reader.activeReadConfigID") ?? ""
        useReadConfigColors = (defaults.object(forKey: "reader.useReadConfigColors") as? Bool) ?? false

        let savedFont = defaults.double(forKey: "reader.fontSize")
        fontSize = savedFont > 0 ? savedFont : 19
        let savedSpacing = defaults.double(forKey: "reader.lineSpacing")
        lineSpacing = savedSpacing > 0 ? savedSpacing : 10
        paragraphSpacing = (defaults.object(forKey: "reader.paragraphSpacing") as? Double) ?? 10
        letterSpacing = (defaults.object(forKey: "reader.letterSpacing") as? Double) ?? 0.02
        paragraphIndent = defaults.string(forKey: "reader.paragraphIndent") ?? "　　"
        textBold = (defaults.object(forKey: "reader.textBold") as? Int) ?? 0
        titleMode = (defaults.object(forKey: "reader.titleMode") as? Int) ?? 0
        titleSizeOffset = (defaults.object(forKey: "reader.titleSizeOffset") as? Double) ?? 4
        titleTopSpacing = (defaults.object(forKey: "reader.titleTopSpacing") as? Double) ?? 10
        titleBottomSpacing = (defaults.object(forKey: "reader.titleBottomSpacing") as? Double) ?? 22

        let savedMargin = defaults.double(forKey: "reader.margin")
        horizontalMargin = savedMargin > 0 ? savedMargin : 20
        paddingTop = (defaults.object(forKey: "reader.paddingTop") as? Double) ?? 8
        paddingBottom = (defaults.object(forKey: "reader.paddingBottom") as? Double) ?? 8
        showHeaderLine = (defaults.object(forKey: "reader.showHeaderLine") as? Bool) ?? false
        showFooterLine = (defaults.object(forKey: "reader.showFooterLine") as? Bool) ?? false

        chineseMode = ChineseConversionMode(rawValue: defaults.string(forKey: "reader.chineseMode") ?? "") ?? .none
        autoCacheCount = (defaults.object(forKey: "reader.autoCacheCount") as? Int) ?? 10
        autoCacheOnShelf = (defaults.object(forKey: "reader.autoCacheOnShelf") as? Bool) ?? true
    }

    func syncThemeRuntime(allThemes: [LegadoThemeRecord], allReadConfigs: [ReadConfigRecord] = []) {
        if !appThemeID.isEmpty, let matched = allThemes.first(where: { $0.id == appThemeID }) {
            let resolved = ResolvedLegadoColors(record: matched)
            activeAppColors = resolved
            AppThemeRuntime.shared.activeColors = resolved
        } else {
            if !appThemeID.isEmpty { appThemeID = "" }
            activeAppColors = nil
            AppThemeRuntime.shared.activeColors = nil
        }

        if !readerLegadoThemeID.isEmpty, let matched = allThemes.first(where: { $0.id == readerLegadoThemeID }) {
            activeReaderColors = ResolvedLegadoColors(record: matched)
        } else {
            if !readerLegadoThemeID.isEmpty { readerLegadoThemeID = "" }
            activeReaderColors = nil
        }

        if !activeReadConfigID.isEmpty, let matched = allReadConfigs.first(where: { $0.id == activeReadConfigID }) {
            let systemDark = UITraitCollection.current.userInterfaceStyle == .dark
            let isNight = activeAppColors?.isDark ?? systemDark
            activeReadConfigColors = ResolvedLegadoColors(readConfig: matched, isNight: isNight)
            if let b64 = matched.bgImageBase64, let imgData = Data(base64Encoded: b64) {
                activeReadConfigBgImage = UIImage(data: imgData)
                activeReadConfigBgAlpha = Double(matched.bgAlpha) / 100.0
            } else {
                activeReadConfigBgImage = nil
                activeReadConfigBgAlpha = 1.0
            }
        } else {
            if !activeReadConfigID.isEmpty {
                activeReadConfigID = ""
                useReadConfigColors = false
            }
            activeReadConfigColors = nil
            activeReadConfigBgImage = nil
            activeReadConfigBgAlpha = 1.0
        }

        AppPalette.applySystemBarsAppearance()
    }

    func applyReadConfig(_ config: ReadConfigRecord, applyColors: Bool = true, allThemes: [LegadoThemeRecord], allReadConfigs: [ReadConfigRecord]) {
        activeReadConfigID = config.id
        useReadConfigColors = applyColors
        fontSize = max(14, min(32, config.textSize))
        let mult = Double(max(10, config.lineSpacingExtra)) / 10.0
        lineSpacing = max(4, min(24, ((mult - 1.0) * config.textSize).rounded()))
        paragraphSpacing = Double(max(0, min(32, config.paragraphSpacing)))
        letterSpacing = max(-0.02, min(0.25, config.letterSpacing))
        paragraphIndent = config.paragraphIndent
        textBold = config.textBold
        titleMode = config.titleMode
        titleSizeOffset = Double(max(-2, min(14, config.titleSize)))
        titleTopSpacing = Double(max(0, min(40, config.titleTopSpacing)))
        titleBottomSpacing = Double(max(0, min(40, config.titleBottomSpacing)))
        horizontalMargin = Double(max(10, min(36, (config.paddingLeft + config.paddingRight) / 2)))
        paddingTop = Double(max(0, min(36, config.paddingTop)))
        paddingBottom = Double(max(0, min(36, config.paddingBottom)))
        showHeaderLine = config.showHeaderLine
        showFooterLine = config.showFooterLine
        syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
    }

    func resetTypographyDefaults(allThemes: [LegadoThemeRecord], allReadConfigs: [ReadConfigRecord]) {
        activeReadConfigID = ""
        useReadConfigColors = false
        fontSize = 19
        lineSpacing = 10
        paragraphSpacing = 10
        letterSpacing = 0.02
        paragraphIndent = "　　"
        textBold = 0
        titleMode = 0
        titleSizeOffset = 4
        titleTopSpacing = 10
        titleBottomSpacing = 22
        horizontalMargin = 20
        paddingTop = 8
        paddingBottom = 8
        showHeaderLine = false
        showFooterLine = false
        syncThemeRuntime(allThemes: allThemes, allReadConfigs: allReadConfigs)
    }

    var typographyConfig: ReaderTypographyConfig {
        ReaderTypographyConfig(
            paragraphSpacing: paragraphSpacing,
            letterSpacing: letterSpacing,
            paragraphIndent: paragraphIndent,
            textBold: textBold,
            titleMode: titleMode,
            titleSizeOffset: titleSizeOffset,
            titleTopSpacing: titleTopSpacing,
            titleBottomSpacing: titleBottomSpacing
        )
    }

    private var effectiveReadConfigColors: ResolvedLegadoColors? {
        useReadConfigColors ? activeReadConfigColors : nil
    }

    var appColorScheme: ColorScheme? {
        guard let activeAppColors else { return nil }
        return activeAppColors.isDark ? .dark : .light
    }

    var readerBackgroundColor: Color {
        if let rc = effectiveReadConfigColors { return Color(rc.canvas) }
        return activeReaderColors.map { Color($0.canvas) } ?? theme.backgroundColor
    }

    var readerUITextColor: UIColor {
        if let rc = effectiveReadConfigColors { return rc.ink }
        return activeReaderColors?.ink ?? theme.uiTextColor
    }

    var readerTextColor: Color {
        Color(readerUITextColor)
    }

    var readerSecondaryTextColor: Color {
        if let rc = effectiveReadConfigColors { return Color(rc.secondaryInk) }
        return activeReaderColors.map { Color($0.secondaryInk) } ?? theme.secondaryTextColor
    }

    var readerBarColor: Color {
        if let rc = effectiveReadConfigColors { return Color(rc.barBackground) }
        return activeReaderColors.map { Color($0.barBackground) } ?? theme.barColor
    }

    var readerAccentColor: Color {
        if let rc = effectiveReadConfigColors { return Color(rc.accent) }
        return activeReaderColors.map { Color($0.accent) } ?? AppPalette.accent
    }

    var readerColorScheme: ColorScheme? {
        if let rc = effectiveReadConfigColors {
            return rc.isDark ? .dark : .light
        }
        if let activeReaderColors {
            return activeReaderColors.isDark ? .dark : .light
        }
        return theme.colorScheme
    }

    var readerThemeFingerprint: String {
        let colorKey: String
        if useReadConfigColors && !activeReadConfigID.isEmpty {
            colorKey = "rc:\(activeReadConfigID)"
        } else if !readerLegadoThemeID.isEmpty {
            colorKey = "legado:\(readerLegadoThemeID)"
        } else {
            colorKey = theme.rawValue
        }
        return "\(colorKey)-\(paragraphSpacing)-\(letterSpacing)-\(paragraphIndent)-\(textBold)-\(titleMode)-\(titleSizeOffset)-\(titleTopSpacing)-\(titleBottomSpacing)-\(paddingTop)-\(paddingBottom)"
    }

    func transformText(_ text: String) -> String {
        switch chineseMode {
        case .none: return text
        case .t2s: return (try? ReaderChinese.convert("t2s", text)) ?? text
        case .s2t: return (try? ReaderChinese.convert("s2t", text)) ?? text
        }
    }
}
