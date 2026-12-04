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
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    private var placeholder: some View {
        let palette: [Color] = [
            Color(red: 0.24, green: 0.36, blue: 0.48),
            Color(red: 0.39, green: 0.32, blue: 0.45),
            Color(red: 0.25, green: 0.42, blue: 0.36),
            Color(red: 0.48, green: 0.33, blue: 0.26),
            Color(red: 0.32, green: 0.37, blue: 0.44)
        ]
        let hash = abs(title.hashValue)
        let color = palette[hash % palette.count]
        return ZStack {
            LinearGradient(colors: [color, color.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(title.prefix(6)))
                .font(.system(size: max(10, width * 0.2), weight: .semibold, design: .serif))
                .foregroundColor(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .padding(4)
                .lineLimit(3)
        }
    }
}
