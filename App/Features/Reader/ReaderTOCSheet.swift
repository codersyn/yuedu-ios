import SwiftUI
import LegadoReader

@MainActor
struct ReaderTOCSheet: View {
    let chapters: [ReaderChapter]
    let readableChapters: [ReaderChapter]
    let cachedIDs: Set<String>
    let currentIndex: Int
    let onSelect: (Int) -> Void
    let onRefresh: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reverse = false
    @State private var query = ""

    private var filtered: [ReaderChapter] {
        let base = reverse ? Array(chapters.reversed()) : chapters
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(filtered) { chapter in
                    if chapter.isVolume {
                        Text(chapter.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)
                    } else {
                        let readableIdx = readableChapters.firstIndex(where: { $0.id == chapter.id }) ?? 0
                        let isCurrent = readableIdx == currentIndex
                        Button {
                            onSelect(readableIdx)
                        } label: {
                            HStack {
                                Text(chapter.title)
                                    .foregroundColor(isCurrent ? .accentColor : .primary)
                                    .fontWeight(isCurrent ? .semibold : .regular)
                                Spacer()
                                if cachedIDs.contains(chapter.id) {
                                    Text("已缓存")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                if chapter.isVip {
                                    Text("VIP").font(.caption2).foregroundColor(.orange)
                                }
                                if isCurrent {
                                    Image(systemName: "bookmark.fill")
                                        .font(.caption)
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .id(chapter.id)
                    }
                }
                .listStyle(.plain)
                .searchable(text: $query, prompt: "搜索章节")
                .onAppear {
                    if readableChapters.indices.contains(currentIndex) {
                        proxy.scrollTo(readableChapters[currentIndex].id, anchor: .center)
                    }
                }
            }
            .navigationTitle("目录（\(readableChapters.count) 章）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button(reverse ? "正序" : "倒序") { reverse.toggle() }
                    Button("刷新") { onRefresh() }
                }
            }
        }
    }
}
