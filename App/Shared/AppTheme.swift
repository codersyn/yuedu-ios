import SwiftUI
import UIKit

enum AppPalette {
    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    /// Crisp architectural gallery stone canvas (no warm-beige reflex).
    static let canvas = dynamic(
        light: UIColor(red: 0.965, green: 0.969, blue: 0.961, alpha: 1),
        dark: UIColor(red: 0.059, green: 0.075, blue: 0.078, alpha: 1)
    )

    static let surface = dynamic(
        light: UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        dark: UIColor(red: 0.094, green: 0.114, blue: 0.122, alpha: 1)
    )

    static let surfaceSubtle = dynamic(
        light: UIColor(red: 0.933, green: 0.945, blue: 0.933, alpha: 1),
        dark: UIColor(red: 0.122, green: 0.149, blue: 0.157, alpha: 1)
    )

    static let divider = dynamic(
        light: UIColor(red: 0.886, green: 0.902, blue: 0.886, alpha: 1),
        dark: UIColor(red: 0.165, green: 0.200, blue: 0.212, alpha: 1)
    )

    static let ink = dynamic(
        light: UIColor(red: 0.078, green: 0.110, blue: 0.102, alpha: 1),
        dark: UIColor(red: 0.929, green: 0.949, blue: 0.941, alpha: 1)
    )

    /// Meets WCAG AA >= 4.5:1 against both `canvas` and `surface`.
    static let secondaryInk = dynamic(
        light: UIColor(red: 0.325, green: 0.376, blue: 0.361, alpha: 1),
        dark: UIColor(red: 0.580, green: 0.639, blue: 0.620, alpha: 1)
    )

    /// Deep celadon jade accent.
    static let accent = dynamic(
        light: UIColor(red: 0.114, green: 0.369, blue: 0.310, alpha: 1),
        dark: UIColor(red: 0.345, green: 0.722, blue: 0.612, alpha: 1)
    )

    static let accentSoft = dynamic(
        light: UIColor(red: 0.114, green: 0.369, blue: 0.310, alpha: 0.10),
        dark: UIColor(red: 0.345, green: 0.722, blue: 0.612, alpha: 0.16)
    )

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
        Color(red: 0.15, green: 0.27, blue: 0.24), // Deep Pine
        Color(red: 0.19, green: 0.28, blue: 0.36), // Indigo Ink
        Color(red: 0.24, green: 0.33, blue: 0.32), // Celadon Slate
        Color(red: 0.31, green: 0.23, blue: 0.27), // Plum Ash
        Color(red: 0.33, green: 0.26, blue: 0.21), // Dark Walnut
        Color(red: 0.22, green: 0.25, blue: 0.29)  // Iron Slate
    ]

    static func latencyColor(for durationMs: Int?) -> Color {
        guard let ms = durationMs else { return statusFast }
        if ms < 1500 { return statusFast }
        if ms < 4000 { return statusMedium }
        return statusSlow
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
