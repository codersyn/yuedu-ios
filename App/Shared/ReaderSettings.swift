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
