import SwiftUI
import UIKit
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
        case .day: return "日间"
        case .sepia: return "护眼"
        case .green: return "豆沙绿"
        case .night: return "夜间"
        }
    }

    var backgroundColor: Color {
        switch self {
        case .day: return Color(red: 0.99, green: 0.99, blue: 0.99)
        case .sepia: return Color(red: 0.96, green: 0.93, blue: 0.85)
        case .green: return Color(red: 0.80, green: 0.91, blue: 0.81)
        case .night: return Color(red: 0.10, green: 0.10, blue: 0.12)
        }
    }

    var uiTextColor: UIColor {
        switch self {
        case .day: return UIColor(red: 0.13, green: 0.13, blue: 0.15, alpha: 1)
        case .sepia: return UIColor(red: 0.24, green: 0.19, blue: 0.13, alpha: 1)
        case .green: return UIColor(red: 0.15, green: 0.22, blue: 0.16, alpha: 1)
        case .night: return UIColor(red: 0.78, green: 0.80, blue: 0.83, alpha: 1)
        }
    }

    var textColor: Color { Color(uiTextColor) }

    var secondaryTextColor: Color {
        switch self {
        case .night: return Color(red: 0.55, green: 0.57, blue: 0.62)
        default: return textColor.opacity(0.6)
        }
    }

    var barColor: Color {
        switch self {
        case .night: return Color(red: 0.15, green: 0.15, blue: 0.18)
        default: return Color(UIColor.systemBackground)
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
    @Published var fontSize: Double {
        didSet { UserDefaults.standard.set(fontSize, forKey: "reader.fontSize") }
    }
    @Published var lineSpacing: Double {
        didSet { UserDefaults.standard.set(lineSpacing, forKey: "reader.lineSpacing") }
    }
    @Published var horizontalMargin: Double {
        didSet { UserDefaults.standard.set(horizontalMargin, forKey: "reader.margin") }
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

    init() {
        let defaults = UserDefaults.standard
        readingMode = ReadingMode(rawValue: defaults.string(forKey: "reader.mode") ?? "") ?? .page
        theme = ReaderTheme(rawValue: defaults.string(forKey: "reader.theme") ?? "") ?? .sepia
        let savedFont = defaults.double(forKey: "reader.fontSize")
        fontSize = savedFont > 0 ? savedFont : 19
        let savedSpacing = defaults.double(forKey: "reader.lineSpacing")
        lineSpacing = savedSpacing > 0 ? savedSpacing : 10
        let savedMargin = defaults.double(forKey: "reader.margin")
        horizontalMargin = savedMargin > 0 ? savedMargin : 20
        chineseMode = ChineseConversionMode(rawValue: defaults.string(forKey: "reader.chineseMode") ?? "") ?? .none
        autoCacheCount = (defaults.object(forKey: "reader.autoCacheCount") as? Int) ?? 10
        autoCacheOnShelf = (defaults.object(forKey: "reader.autoCacheOnShelf") as? Bool) ?? true
    }

    func transformText(_ text: String) -> String {
        switch chineseMode {
        case .none: return text
        case .t2s: return (try? ReaderChinese.convert("t2s", text)) ?? text
        case .s2t: return (try? ReaderChinese.convert("s2t", text)) ?? text
        }
    }
}
