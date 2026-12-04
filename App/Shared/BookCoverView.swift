import SwiftUI

struct BookCoverView: View {
    let url: URL?
    let title: String
    var width: CGFloat = 56
    var height: CGFloat = 78

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        clothboundPlaceholder
                    }
                }
            } else {
                clothboundPlaceholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: AppMetrics.coverRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.coverRadius, style: .continuous)
                .stroke(Color.black.opacity(0.10), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 2)
    }

    private var clothboundPlaceholder: some View {
        let palette = AppPalette.bookclothColors
        let index = title.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) & 0x7fffffff } % palette.count
        let base = palette[index]
        return ZStack {
            LinearGradient(
                colors: [base, base.opacity(0.84)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // Book spine crease along the left edge
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color.black.opacity(0.20))
                    .frame(width: max(2, width * 0.05))
                Rectangle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 1)
                Spacer()
            }
            // Inset archival plate border
            RoundedRectangle(cornerRadius: max(2, AppMetrics.coverRadius - 2), style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 0.5)
                .padding(width >= 70 ? 6 : 4)
            Text(String(title.prefix(8)))
                .font(.system(size: max(11, min(16, width * 0.19)), weight: .semibold, design: .serif))
                .foregroundColor(.white.opacity(0.94))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.horizontal, width >= 70 ? 11 : 7)
                .lineLimit(3)
        }
    }
}
