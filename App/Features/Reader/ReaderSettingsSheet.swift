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
                            Button {
                                settings.theme = theme
                            } label: {
                                VStack(spacing: 6) {
                                    Circle()
                                        .fill(theme.backgroundColor)
                                        .frame(width: 40, height: 40)
                                        .overlay(
                                            Circle().stroke(
                                                settings.theme == theme ? Color.accentColor : Color.secondary.opacity(0.35),
                                                lineWidth: settings.theme == theme ? 3 : 1
                                            )
                                        )
                                    Text(theme.label)
                                        .font(.caption)
                                        .foregroundColor(settings.theme == theme ? .accentColor : .primary)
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
                            Text("\(Int(settings.fontSize)) pt").foregroundColor(.secondary)
                        }
                        Slider(value: $settings.fontSize, in: 14...32, step: 1)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("行距")
                            Spacer()
                            Text("\(Int(settings.lineSpacing)) pt").foregroundColor(.secondary)
                        }
                        Slider(value: $settings.lineSpacing, in: 4...20, step: 1)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("左右边距")
                            Spacer()
                            Text("\(Int(settings.horizontalMargin)) pt").foregroundColor(.secondary)
                        }
                        Slider(value: $settings.horizontalMargin, in: 10...36, step: 2)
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
                } header: {
                    Text("离线缓存")
                } footer: {
                    Text("已缓存的章节会在本地保存，无网络时也能直接阅读。")
                }
            }
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
