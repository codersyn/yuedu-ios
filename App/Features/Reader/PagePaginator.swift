import SwiftUI
import UIKit

struct ReaderTypographyConfig: Equatable {
    let paragraphSpacing: Double
    let letterSpacing: Double
    let paragraphIndent: String
    let textBold: Int
    let titleMode: Int
    let titleSizeOffset: Double
    let titleTopSpacing: Double
    let titleBottomSpacing: Double

    static let `default` = ReaderTypographyConfig(
        paragraphSpacing: 10,
        letterSpacing: 0.02,
        paragraphIndent: "　　",
        textBold: 0,
        titleMode: 0,
        titleSizeOffset: 4,
        titleTopSpacing: 10,
        titleBottomSpacing: 22
    )

    var uiBodyWeight: UIFont.Weight {
        switch textBold {
        case 1: return .semibold
        case 2: return .light
        default: return .regular
        }
    }

    var swiftUIBodyWeight: Font.Weight {
        switch textBold {
        case 1: return .semibold
        case 2: return .light
        default: return .regular
        }
    }
}

/// Normalises raw chapter text from book sources into clean paragraphs: unified line breaks,
/// trimmed ASCII / full-width / zero-width whitespace, no blank lines, and no duplicated chapter title.
enum ChapterTextFormatter {
    static let indent = "\u{3000}\u{3000}"
    private static let trimSet = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: "\u{3000}\u{00A0}\u{FEFF}\u{200B}\u{200C}\u{200D}"))

    static func paragraphs(body: String, title: String) -> [String] {
        let unified = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
        var result: [String] = []
        for line in unified.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: trimSet)
            if !trimmed.isEmpty { result.append(trimmed) }
        }
        if let first = result.first, !title.isEmpty, key(first) == key(title) {
            result.removeFirst()
        }
        return result
    }

    private static func key(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text.unicodeScalars.filter { !trimSet.contains($0) })
        return String(scalars).lowercased()
    }
}

/// One chapter laid out once with TextKit 1. Every page is a text container of the same layout
/// manager, and pages are drawn from that very layout, so measured and rendered lines are identical.
final class ChapterLayout {
    let storage: NSTextStorage
    let layoutManager: NSLayoutManager
    let pageSize: CGSize

    init(text: NSAttributedString, pageSize: CGSize) {
        storage = NSTextStorage(attributedString: text)
        layoutManager = NSLayoutManager()
        layoutManager.usesFontLeading = true
        storage.addLayoutManager(layoutManager)
        self.pageSize = pageSize
    }
}

struct ChapterPage: Identifiable, Equatable {
    let index: Int
    let layout: ChapterLayout
    let glyphRange: NSRange
    let charOffset: Int
    let charLength: Int
    var id: Int { index }

    static func == (lhs: ChapterPage, rhs: ChapterPage) -> Bool {
        lhs.layout === rhs.layout && lhs.index == rhs.index
            && lhs.charOffset == rhs.charOffset && lhs.charLength == rhs.charLength
    }
}

enum ChapterPaginator {
    private static let maximumPages = 5000

    static func paginate(
        title: String,
        paragraphs: [String],
        size: CGSize,
        fontSize: Double,
        lineSpacing: Double,
        textColor: UIColor,
        typography: ReaderTypographyConfig = .default
    ) -> [ChapterPage] {
        let pageSize = CGSize(width: max(120, floor(size.width)), height: max(120, floor(size.height)))
        let text = attributedText(
            title: title,
            paragraphs: paragraphs,
            fontSize: fontSize,
            lineSpacing: lineSpacing,
            textColor: textColor,
            typography: typography
        )
        let layout = ChapterLayout(text: text, pageSize: pageSize)
        let manager = layout.layoutManager
        var pages: [ChapterPage] = []
        guard text.length > 0 else { return pages }

        let totalGlyphs = manager.numberOfGlyphs
        while pages.count < maximumPages {
            let container = NSTextContainer(size: pageSize)
            container.lineFragmentPadding = 0
            container.lineBreakMode = .byWordWrapping
            manager.addTextContainer(container)
            let glyphRange = manager.glyphRange(for: container)
            guard glyphRange.length > 0 else { break }
            let charRange = manager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            let visible = (text.string as NSString).substring(with: charRange)
            if !visible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pages.isEmpty {
                pages.append(ChapterPage(index: pages.count, layout: layout, glyphRange: glyphRange,
                                         charOffset: charRange.location, charLength: charRange.length))
            }
            if NSMaxRange(glyphRange) >= totalGlyphs { break }
        }
        return pages
    }

    static func pageIndex(forCharOffset offset: Int, in pages: [ChapterPage]) -> Int {
        guard !pages.isEmpty, offset > 0 else { return 0 }
        for page in pages where offset < page.charOffset + max(1, page.charLength) {
            return page.index
        }
        return pages.count - 1
    }

    static func attributedText(
        title: String,
        paragraphs: [String],
        fontSize: Double,
        lineSpacing: Double,
        textColor: UIColor,
        typography: ReaderTypographyConfig = .default
    ) -> NSAttributedString {
        let size = CGFloat(fontSize)
        let result = NSMutableAttributedString()
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedTitle.isEmpty, typography.titleMode != 2 {
            let style = NSMutableParagraphStyle()
            style.alignment = typography.titleMode == 1 ? .center : .natural
            style.lineSpacing = size * 0.28
            style.paragraphSpacingBefore = CGFloat(max(0, typography.titleTopSpacing))
            style.paragraphSpacing = CGFloat(max(6.0, typography.titleBottomSpacing > 0 ? typography.titleBottomSpacing : Double(size * 1.1)))
            style.lineBreakStrategy = .standard
            let titlePointSize = max(size, size + CGFloat(typography.titleSizeOffset))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: titlePointSize, weight: .bold),
                .foregroundColor: textColor,
                .paragraphStyle: style
            ]
            result.append(NSAttributedString(string: trimmedTitle + (paragraphs.isEmpty ? "" : "\n"), attributes: attributes))
        }

        let body = NSMutableParagraphStyle()
        body.alignment = .justified
        body.lineSpacing = CGFloat(lineSpacing)
        body.paragraphSpacing = CGFloat(max(0, typography.paragraphSpacing))
        body.lineBreakMode = .byWordWrapping
        body.lineBreakStrategy = .standard
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: typography.uiBodyWeight),
            .foregroundColor: textColor,
            .paragraphStyle: body,
            .kern: size * CGFloat(typography.letterSpacing)
        ]
        let joined = paragraphs.map { typography.paragraphIndent + $0 }.joined(separator: "\n")
        result.append(NSAttributedString(string: joined, attributes: bodyAttributes))
        return result
    }
}

final class PageCanvasView: UIView {
    var page: ChapterPage? {
        didSet { if oldValue != page { setNeedsDisplay() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        guard let page, page.glyphRange.length > 0 else { return }
        let manager = page.layout.layoutManager
        manager.drawBackground(forGlyphRange: page.glyphRange, at: .zero)
        manager.drawGlyphs(forGlyphRange: page.glyphRange, at: .zero)
    }
}

struct PageTextView: UIViewRepresentable {
    let page: ChapterPage

    func makeUIView(context: Context) -> PageCanvasView {
        let view = PageCanvasView(frame: CGRect(origin: .zero, size: page.layout.pageSize))
        view.page = page
        return view
    }

    func updateUIView(_ uiView: PageCanvasView, context: Context) {
        uiView.page = page
    }
}
