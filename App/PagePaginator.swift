import SwiftUI
import UIKit

struct ChapterPage: Identifiable, Equatable {
    let index: Int
    let attributedText: NSAttributedString
    let charOffset: Int
    let charLength: Int
    var id: Int { index }

    static func == (lhs: ChapterPage, rhs: ChapterPage) -> Bool {
        lhs.index == rhs.index && lhs.charOffset == rhs.charOffset && lhs.charLength == rhs.charLength
    }
}

enum ChapterPaginator {
    static func paginate(
        title: String,
        body: String,
        size: CGSize,
        fontSize: Double,
        lineSpacing: Double,
        textColor: UIColor
    ) -> [ChapterPage] {
        let width = max(120, floor(size.width))
        let height = max(120, floor(size.height))
        let fullText = buildAttributedText(
            title: title,
            body: body,
            fontSize: fontSize,
            lineSpacing: lineSpacing,
            textColor: textColor
        )
        guard fullText.length > 0 else {
            return [ChapterPage(index: 0, attributedText: fullText, charOffset: 0, charLength: 0)]
        }

        let storage = NSTextStorage(attributedString: fullText)
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)

        var pages: [ChapterPage] = []
        var glyphOffset = 0
        let totalGlyphs = layoutManager.numberOfGlyphs
        let maxPages = 500

        while glyphOffset < totalGlyphs && pages.count < maxPages {
            let container = NSTextContainer(size: CGSize(width: width, height: height))
            container.lineFragmentPadding = 0
            container.lineBreakMode = .byWordWrapping
            layoutManager.addTextContainer(container)

            let glyphRange = layoutManager.glyphRange(for: container)
            if glyphRange.length == 0 { break }
            let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            let pageText = fullText.attributedSubstring(from: charRange)
            pages.append(ChapterPage(
                index: pages.count,
                attributedText: pageText,
                charOffset: charRange.location,
                charLength: charRange.length
            ))
            glyphOffset = NSMaxRange(glyphRange)
        }

        if pages.isEmpty {
            pages.append(ChapterPage(index: 0, attributedText: fullText, charOffset: 0, charLength: fullText.length))
        }
        return pages
    }

    static func pageIndex(forCharOffset offset: Int, in pages: [ChapterPage]) -> Int {
        guard !pages.isEmpty else { return 0 }
        if offset <= 0 { return 0 }
        for page in pages {
            if offset < page.charOffset + max(1, page.charLength) {
                return page.index
            }
        }
        return pages.count - 1
    }

    private static func buildAttributedText(
        title: String,
        body: String,
        fontSize: Double,
        lineSpacing: Double,
        textColor: UIColor
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()

        if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let titleStyle = NSMutableParagraphStyle()
            titleStyle.lineSpacing = CGFloat(max(4, lineSpacing * 0.6))
            titleStyle.paragraphSpacing = CGFloat(max(12, fontSize * 0.8))
            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: CGFloat(fontSize + 4), weight: .semibold),
                .foregroundColor: textColor,
                .paragraphStyle: titleStyle
            ]
            result.append(NSAttributedString(string: title + "\n", attributes: titleAttr))
        }

        let bodyStyle = NSMutableParagraphStyle()
        bodyStyle.lineSpacing = CGFloat(lineSpacing)
        bodyStyle.paragraphSpacing = CGFloat(max(6, lineSpacing * 0.65))
        bodyStyle.alignment = .justified
        let bodyAttr: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: CGFloat(fontSize)),
            .foregroundColor: textColor,
            .paragraphStyle: bodyStyle
        ]
        result.append(NSAttributedString(string: body, attributes: bodyAttr))
        return result
    }
}

struct PageTextView: UIViewRepresentable {
    let attributedText: NSAttributedString

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = false
        view.isScrollEnabled = false
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.attributedText = attributedText
        return view
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        uiView.attributedText = attributedText
    }
}
