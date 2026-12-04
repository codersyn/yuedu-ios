import SwiftUI

@MainActor
struct ReaderSettingsSheet: View {
    @ObservedObject var settings: ReaderSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("阅读方式") {
                    Picker("翻页模式", selection: $settings.readingMode) {
                        ForEach(ReadingMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    if settings.readingMode == .page {
                        Text("点击屏幕左侧上一页、右侧下一页、中间呼出菜单，也支持左右滑动翻页。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("阅读主题") {
                    HStack(spacing: 16) {
                        ForEach(ReaderTheme.allCases) { theme in
                            let selected = settings.theme == theme
                            Button {
                                settings.theme = theme
                            } label: {
                                VStack(spacing: 6) {
                                    Circle()
                                        .fill(theme.backgroundColor)
                                        .frame(width: 42, height: 42)
                                        .overlay(
                                            Circle().stroke(
                                                selected ? AppPalette.accent : AppPalette.divider,
                                                lineWidth: selected ? 2.5 : 1
                                            )
                                        )
                                    Text(theme.label)
                                        .font(selected ? AppTypography.metaMedium : AppTypography.meta)
                                        .foregroundColor(selected ? AppPalette.accent : AppPalette.ink)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section("排版") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("字号")
                            Spacer()
                            Text("\(Int(settings.fontSize)) pt")
                                .font(AppTypography.meta.monospacedDigit())
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                        Slider(value: $settings.fontSize, in: 14...32, step: 1)
                            .tint(AppPalette.accent)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("行距")
                            Spacer()
                            Text("\(Int(settings.lineSpacing)) pt")
                                .font(AppTypography.meta.monospacedDigit())
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                        Slider(value: $settings.lineSpacing, in: 4...20, step: 1)
                            .tint(AppPalette.accent)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("左右边距")
                            Spacer()
                            Text("\(Int(settings.horizontalMargin)) pt")
                                .font(AppTypography.meta.monospacedDigit())
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                        Slider(value: $settings.horizontalMargin, in: 10...36, step: 2)
                            .tint(AppPalette.accent)
                    }
                }

                Section("繁简转换") {
                    Picker("显示文字", selection: $settings.chineseMode) {
                        ForEach(ChineseConversionMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Picker("阅读时自动缓存", selection: $settings.autoCacheCount) {
                        Text("关闭").tag(0)
                        Text("后 5 章").tag(5)
                        Text("后 10 章").tag(10)
                        Text("后 20 章").tag(20)
                        Text("后 50 章").tag(50)
                        Text("全本").tag(-1)
                    }
                    Toggle("加入书架与启动时自动缓存", isOn: $settings.autoCacheOnShelf)
                        .tint(AppPalette.accent)
                } header: {
                    Text("离线缓存")
                } footer: {
                    Text("已缓存的章节会在本地保存，无网络时也能直接阅读。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppPalette.canvas)
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .foregroundColor(AppPalette.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
