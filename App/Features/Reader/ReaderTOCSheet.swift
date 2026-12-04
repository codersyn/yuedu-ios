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
                            .font(AppTypography.title)
                            .foregroundColor(AppPalette.secondaryInk)
                            .listRowInsets(EdgeInsets(top: 12, leading: AppMetrics.pagePadding, bottom: 8, trailing: AppMetrics.pagePadding))
                            .listRowBackground(AppPalette.surfaceSubtle)
                            .listRowSeparatorTint(AppPalette.divider)
                    } else {
                        let readableIdx = readableChapters.firstIndex(where: { $0.id == chapter.id }) ?? 0
                        let isCurrent = readableIdx == currentIndex
                        Button {
                            onSelect(readableIdx)
                        } label: {
                            HStack(spacing: 10) {
                                Text(chapter.title)
                                    .font(isCurrent ? AppTypography.bodyMedium : AppTypography.body)
                                    .foregroundColor(isCurrent ? AppPalette.accent : AppPalette.ink)
                                Spacer()
                                if cachedIDs.contains(chapter.id) {
                                    Text("已缓存")
                                        .font(AppTypography.meta)
                                        .foregroundColor(AppPalette.secondaryInk)
                                }
                                if chapter.isVip {
                                    Text("VIP")
                                        .font(AppTypography.meta)
                                        .foregroundColor(AppPalette.statusMedium)
                                }
                                if isCurrent {
                                    Image(systemName: "bookmark.fill")
                                        .font(.system(size: 12))
                                        .foregroundColor(AppPalette.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 11, leading: AppMetrics.pagePadding, bottom: 11, trailing: AppMetrics.pagePadding))
                        .listRowBackground(AppPalette.canvas)
                        .listRowSeparatorTint(AppPalette.divider)
                        .id(chapter.id)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(AppPalette.canvas)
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
