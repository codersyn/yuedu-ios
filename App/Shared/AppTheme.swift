import SwiftUI
import UIKit
import LegadoImport

extension UIColor {
    convenience init?(legadoHex: String) {
        let trimmed = legadoHex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        let hex = String(trimmed.dropFirst())
        var value: UInt64 = 0
        guard Scanner(string: hex).scanHexInt64(&value) else { return nil }
        switch hex.count {
        case 3:
            let r = CGFloat((value >> 8) & 0xF) / 15.0
            let g = CGFloat((value >> 4) & 0xF) / 15.0
            let b = CGFloat(value & 0xF) / 15.0
            self.init(red: r, green: g, blue: b, alpha: 1.0)
        case 6:
            let r = CGFloat((value >> 16) & 0xFF) / 255.0
            let g = CGFloat((value >> 8) & 0xFF) / 255.0
            let b = CGFloat(value & 0xFF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: 1.0)
        case 8:
            let a = CGFloat((value >> 24) & 0xFF) / 255.0
            let r = CGFloat((value >> 16) & 0xFF) / 255.0
            let g = CGFloat((value >> 8) & 0xFF) / 255.0
            let b = CGFloat(value & 0xFF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: a)
        default:
            return nil
        }
    }

    convenience init(legadoARGBInt: Int) {
        let bits = UInt32(bitPattern: Int32(truncatingIfNeeded: legadoARGBInt))
        let a = CGFloat((bits >> 24) & 0xFF) / 255.0
        let r = CGFloat((bits >> 16) & 0xFF) / 255.0
        let g = CGFloat((bits >> 8) & 0xFF) / 255.0
        let b = CGFloat(bits & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: a > 0 ? a : 1.0)
    }

    var relativeLuminance: CGFloat {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    func blended(with other: UIColor, fraction: CGFloat) -> UIColor {
        let f = max(0, min(1, fraction))
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 + (r2 - r1) * f,
            green: g1 + (g2 - g1) * f,
            blue: b1 + (b2 - b1) * f,
            alpha: a1 + (a2 - a1) * f
        )
    }
}

struct ResolvedLegadoColors {
    let canvas: UIColor
    let surface: UIColor
    let surfaceSubtle: UIColor
    let divider: UIColor
    let ink: UIColor
    let secondaryInk: UIColor
    let accent: UIColor
    let accentSoft: UIColor
    let barBackground: UIColor
    let isDark: Bool

    init(record: LegadoThemeRecord) {
        let bg = UIColor(legadoHex: record.backgroundColor)
            ?? (record.isNightTheme ? UIColor(red: 0.08, green: 0.09, blue: 0.10, alpha: 1) : UIColor(red: 0.96, green: 0.97, blue: 0.96, alpha: 1))
        let dark = record.isNightTheme || bg.relativeLuminance < 0.42
        let bottom = UIColor(legadoHex: record.bottomBackground) ?? bg
        let rawAccent = UIColor(legadoHex: record.accentColor)
            ?? (dark ? UIColor(red: 0.345, green: 0.722, blue: 0.612, alpha: 1) : UIColor(red: 0.114, green: 0.369, blue: 0.310, alpha: 1))

        self.isDark = dark
        self.canvas = bg
        if dark {
            let lifted = bg.blended(with: .white, fraction: 0.07)
            self.surface = bottom.relativeLuminance > bg.relativeLuminance + 0.02 ? bottom : lifted
            self.surfaceSubtle = bg.blended(with: .white, fraction: 0.11)
            self.divider = bg.blended(with: .white, fraction: 0.17)
            self.ink = UIColor(red: 0.91, green: 0.93, blue: 0.95, alpha: 1)
            self.secondaryInk = UIColor(red: 0.61, green: 0.65, blue: 0.71, alpha: 1)
            self.accent = rawAccent.relativeLuminance < 0.18 ? rawAccent.blended(with: .white, fraction: 0.45) : rawAccent
            self.barBackground = bottom
        } else {
            self.surface = bottom.relativeLuminance > bg.relativeLuminance + 0.01 ? bottom : bg.blended(with: .white, fraction: 0.62)
            self.surfaceSubtle = bg.blended(with: .black, fraction: 0.045)
            self.divider = bg.blended(with: .black, fraction: 0.10)
            self.ink = UIColor(red: 0.11, green: 0.13, blue: 0.15, alpha: 1)
            self.secondaryInk = UIColor(red: 0.36, green: 0.40, blue: 0.44, alpha: 1)
            self.accent = rawAccent.relativeLuminance > 0.78 ? rawAccent.blended(with: .black, fraction: 0.35) : rawAccent
            self.barBackground = bottom
        }
        self.accentSoft = self.accent.withAlphaComponent(dark ? 0.18 : 0.12)
    }

    init(readConfig: ReadConfigRecord, isNight: Bool) {
        let rawBG = isNight ? readConfig.bgStrNight : readConfig.bgStr
        let rawText = isNight ? readConfig.textColorNight : readConfig.textColor
        let defaultBG = isNight ? UIColor(red: 0.055, green: 0.055, blue: 0.055, alpha: 1) : UIColor(red: 0.955, green: 0.925, blue: 0.855, alpha: 1)
        let bg = UIColor(legadoHex: rawBG) ?? defaultBG
        let dark = isNight || bg.relativeLuminance < 0.42
        let text = UIColor(legadoHex: rawText) ?? (dark ? UIColor(red: 0.78, green: 0.80, blue: 0.82, alpha: 1) : UIColor(red: 0.23, green: 0.19, blue: 0.13, alpha: 1))
        let tip = readConfig.tipColor.map(UIColor.init(legadoARGBInt:))

        self.isDark = dark
        self.canvas = bg
        self.surface = dark ? bg.blended(with: .white, fraction: 0.07) : bg.blended(with: .white, fraction: 0.55)
        self.surfaceSubtle = dark ? bg.blended(with: .white, fraction: 0.11) : bg.blended(with: .black, fraction: 0.045)
        self.divider = dark ? bg.blended(with: .white, fraction: 0.17) : bg.blended(with: .black, fraction: 0.12)
        self.ink = text
        self.secondaryInk = tip ?? (dark ? UIColor(red: 0.55, green: 0.59, blue: 0.61, alpha: 1) : text.withAlphaComponent(0.62))
        self.accent = dark ? UIColor(red: 0.345, green: 0.722, blue: 0.612, alpha: 1) : UIColor(red: 0.114, green: 0.369, blue: 0.310, alpha: 1)
        self.accentSoft = self.accent.withAlphaComponent(dark ? 0.18 : 0.12)
        self.barBackground = dark ? bg.blended(with: .white, fraction: 0.05) : bg
    }
}

final class AppThemeRuntime {
    static let shared = AppThemeRuntime()
    var activeColors: ResolvedLegadoColors?

    private init() {}
}

enum AppPalette {
    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    private static let defaultCanvas = dynamic(
        light: UIColor(red: 0.965, green: 0.969, blue: 0.961, alpha: 1),
        dark: UIColor(red: 0.059, green: 0.075, blue: 0.078, alpha: 1)
    )
    private static let defaultSurface = dynamic(
        light: UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        dark: UIColor(red: 0.094, green: 0.114, blue: 0.122, alpha: 1)
    )
    private static let defaultSurfaceSubtle = dynamic(
        light: UIColor(red: 0.933, green: 0.945, blue: 0.933, alpha: 1),
        dark: UIColor(red: 0.122, green: 0.149, blue: 0.157, alpha: 1)
    )
    private static let defaultDivider = dynamic(
        light: UIColor(red: 0.886, green: 0.902, blue: 0.886, alpha: 1),
        dark: UIColor(red: 0.165, green: 0.200, blue: 0.212, alpha: 1)
    )
    private static let defaultInk = dynamic(
        light: UIColor(red: 0.078, green: 0.110, blue: 0.102, alpha: 1),
        dark: UIColor(red: 0.929, green: 0.949, blue: 0.941, alpha: 1)
    )
    private static let defaultSecondaryInk = dynamic(
        light: UIColor(red: 0.325, green: 0.376, blue: 0.361, alpha: 1),
        dark: UIColor(red: 0.580, green: 0.639, blue: 0.620, alpha: 1)
    )
    private static let defaultAccent = dynamic(
        light: UIColor(red: 0.114, green: 0.369, blue: 0.310, alpha: 1),
        dark: UIColor(red: 0.345, green: 0.722, blue: 0.612, alpha: 1)
    )
    private static let defaultAccentSoft = dynamic(
        light: UIColor(red: 0.114, green: 0.369, blue: 0.310, alpha: 0.10),
        dark: UIColor(red: 0.345, green: 0.722, blue: 0.612, alpha: 0.16)
    )

    static var canvas: Color {
        AppThemeRuntime.shared.activeColors.map { Color($0.canvas) } ?? defaultCanvas
    }

    static var surface: Color {
        AppThemeRuntime.shared.activeColors.map { Color($0.surface) } ?? defaultSurface
    }

    static var surfaceSubtle: Color {
        AppThemeRuntime.shared.activeColors.map { Color($0.surfaceSubtle) } ?? defaultSurfaceSubtle
    }

    static var divider: Color {
        AppThemeRuntime.shared.activeColors.map { Color($0.divider) } ?? defaultDivider
    }

    static var ink: Color {
        AppThemeRuntime.shared.activeColors.map { Color($0.ink) } ?? defaultInk
    }

    static var secondaryInk: Color {
        AppThemeRuntime.shared.activeColors.map { Color($0.secondaryInk) } ?? defaultSecondaryInk
    }

    static var accent: Color {
        AppThemeRuntime.shared.activeColors.map { Color($0.accent) } ?? defaultAccent
    }

    static var accentSoft: Color {
        AppThemeRuntime.shared.activeColors.map { Color($0.accentSoft) } ?? defaultAccentSoft
    }

    static let statusFast = dynamic(
        light: UIColor(red: 0.122, green: 0.478, blue: 0.298, alpha: 1),
        dark: UIColor(red: 0.302, green: 0.769, blue: 0.518, alpha: 1)
    )

    static let statusMedium = dynamic(
        light: UIColor(red: 0.722, green: 0.431, blue: 0.078, alpha: 1),
        dark: UIColor(red: 0.898, green: 0.647, blue: 0.294, alpha: 1)
    )

    static let statusSlow = dynamic(
        light: UIColor(red: 0.761, green: 0.231, blue: 0.231, alpha: 1),
        dark: UIColor(red: 0.910, green: 0.420, blue: 0.420, alpha: 1)
    )

    static let bookclothColors: [Color] = [
        Color(red: 0.15, green: 0.27, blue: 0.24),
        Color(red: 0.19, green: 0.28, blue: 0.36),
        Color(red: 0.24, green: 0.33, blue: 0.32),
        Color(red: 0.31, green: 0.23, blue: 0.27),
        Color(red: 0.33, green: 0.26, blue: 0.21),
        Color(red: 0.22, green: 0.25, blue: 0.29)
    ]

    static func latencyColor(for durationMs: Int?) -> Color {
        guard let ms = durationMs else { return statusFast }
        if ms < 1500 { return statusFast }
        if ms < 4000 { return statusMedium }
        return statusSlow
    }

    @MainActor
    static func applySystemBarsAppearance() {
        let active = AppThemeRuntime.shared.activeColors
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = active?.canvas ?? UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.059, green: 0.075, blue: 0.078, alpha: 1)
                : UIColor(red: 0.965, green: 0.969, blue: 0.961, alpha: 1)
        }
        navAppearance.shadowColor = active?.divider ?? UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.165, green: 0.200, blue: 0.212, alpha: 1)
                : UIColor(red: 0.886, green: 0.902, blue: 0.886, alpha: 1)
        }
        if let active {
            navAppearance.titleTextAttributes = [.foregroundColor: active.ink]
            navAppearance.largeTitleTextAttributes = [.foregroundColor: active.ink]
        }
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = active?.barBackground ?? navAppearance.backgroundColor
        tabAppearance.shadowColor = navAppearance.shadowColor
        UITabBar.appearance().standardAppearance = tabAppearance
        if #available(iOS 15.0, *) {
            UITabBar.appearance().scrollEdgeAppearance = tabAppearance
        }
    }
}

/// Editorial type hierarchy: exempt serif display steps + strict 3-size body scale (`title`, `body`, `meta` >= 13pt).
enum AppTypography {
    static let masthead = Font.system(size: 26, weight: .bold, design: .serif)
    static let bookDisplay = Font.system(size: 22, weight: .bold, design: .serif)
    static let emptyTitle = Font.system(size: 19, weight: .semibold, design: .serif)

    static let title = Font.system(size: 17, weight: .semibold, design: .serif)
    static let body = Font.system(size: 15, weight: .regular, design: .default)
    static let bodyMedium = Font.system(size: 15, weight: .medium, design: .default)
    static let meta = Font.system(size: 13, weight: .regular, design: .default)
    static let metaMedium = Font.system(size: 13, weight: .medium, design: .default)
}

enum AppMetrics {
    static let pagePadding: CGFloat = 18
    static let cardRadius: CGFloat = 12
    static let coverRadius: CGFloat = 6
    static let hairline: CGFloat = 0.5
}

struct EditorialUnderlineTabs: View {
    struct Item: Identifiable, Hashable {
        let title: String
        let value: String
        var id: String { value }
    }

    let items: [Item]
    @Binding var selection: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(items) { item in
                        let active = selection == item.value
                        Button {
                            if reduceMotion {
                                selection = item.value
                            } else {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    selection = item.value
                                }
                            }
                        } label: {
                            VStack(spacing: 8) {
                                Text(item.title)
                                    .font(active ? AppTypography.bodyMedium : AppTypography.body)
                                    .foregroundColor(active ? AppPalette.accent : AppPalette.secondaryInk)
                                    .lineLimit(1)
                                Rectangle()
                                    .fill(active ? AppPalette.accent : Color.clear)
                                    .frame(height: 2)
                            }
                            .padding(.top, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AppMetrics.pagePadding)
            }
            Rectangle()
                .fill(AppPalette.divider)
                .frame(height: AppMetrics.hairline)
        }
        .background(AppPalette.canvas)
    }
}

struct LatencyStatusView: View {
    let durationText: String
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
            Text(durationText)
                .font(AppTypography.metaMedium.monospacedDigit())
                .foregroundColor(tint)
        }
        .fixedSize()
    }
}
