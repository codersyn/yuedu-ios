import SwiftUI
import LegadoImport

@MainActor
struct ReaderSettingsSheet: View {
    @ObservedObject var state: AppState
    @ObservedObject private var settings: ReaderSettings
    var onOpenThemes: (() -> Void)?
    var onOpenTTS: (() -> Void)?
    var onOpenReadConfigs: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    init(
        state: AppState,
        onOpenThemes: (() -> Void)? = nil,
        onOpenTTS: (() -> Void)? = nil,
        onOpenReadConfigs: (() -> Void)? = nil
    ) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
        self.onOpenThemes = onOpenThemes
        self.onOpenTTS = onOpenTTS
        self.onOpenReadConfigs = onOpenReadConfigs
    }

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
                            .font(AppTypography.meta)
                            .foregroundColor(AppPalette.secondaryInk)
                    }
                }

                Section("阅读主题") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(ReaderTheme.allCases) { theme in
                                let selected = !settings.useReadConfigColors && settings.readerLegadoThemeID.isEmpty && settings.theme == theme
                                Button {
                                    state.applyReaderPaperTheme(theme)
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
                                    .frame(width: 62)
                                }
                                .buttonStyle(.plain)
                            }

                            ForEach(state.allThemes) { preset in
                                let selected = !settings.useReadConfigColors && settings.readerLegadoThemeID == preset.id
                                let bg = UIColor(legadoHex: preset.backgroundColor).map(Color.init(uiColor:)) ?? AppPalette.surfaceSubtle
                                Button {
                                    state.applyReaderLegadoTheme(preset.id)
                                } label: {
                                    VStack(spacing: 6) {
                                        Circle()
                                            .fill(bg)
                                            .frame(width: 42, height: 42)
                                            .overlay(
                                                Circle().stroke(
                                                    selected ? AppPalette.accent : AppPalette.divider,
                                                    lineWidth: selected ? 2.5 : 1
                                                )
                                            )
                                        Text(preset.themeName)
                                            .font(selected ? AppTypography.metaMedium : AppTypography.meta)
                                            .foregroundColor(selected ? AppPalette.accent : AppPalette.ink)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 72)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }

                    if let onOpenThemes {
                        Button {
                            onOpenThemes()
                        } label: {
                            HStack {
                                Label("管理与导入 Legado 主题", systemImage: "paintpalette")
                                    .foregroundColor(AppPalette.accent)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(AppTypography.meta)
                                    .foregroundColor(AppPalette.secondaryInk)
                            }
                        }
                    }
                }

                Section("朗读") {
                    Button {
                        onOpenTTS?()
                    } label: {
                        HStack {
                            Label("朗读引擎设置", systemImage: "headphones")
                                .foregroundColor(AppPalette.ink)
                            Spacer()
                            Text(state.readAloud.currentEngineName(using: state.httpTTSEngines))
                                .font(AppTypography.meta)
                                .foregroundColor(AppPalette.secondaryInk)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(AppTypography.meta)
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                    }
                }

                Section("排版预设（ReadConfig）") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            let isDefault = settings.activeReadConfigID.isEmpty
                            Button {
                                state.resetReadConfigDefaults()
                            } label: {
                                Text("默认")
                                    .font(isDefault ? AppTypography.metaMedium : AppTypography.meta)
                                    .foregroundColor(isDefault ? .white : AppPalette.ink)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(isDefault ? AppPalette.accent : AppPalette.surfaceSubtle)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)

                            ForEach(state.allReadConfigs) { config in
                                let selected = settings.activeReadConfigID == config.id
                                Button {
                                    state.applyReadConfig(config.id, applyColors: true)
                                } label: {
                                    Text(config.name)
                                        .font(selected ? AppTypography.metaMedium : AppTypography.meta)
                                        .foregroundColor(selected ? .white : AppPalette.ink)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(selected ? AppPalette.accent : AppPalette.surfaceSubtle)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if let onOpenReadConfigs {
                        Button {
                            onOpenReadConfigs()
                        } label: {
                            HStack {
                                Label("管理与导入阅读排版（.zip / .json）", systemImage: "textformat")
                                    .foregroundColor(AppPalette.accent)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(AppTypography.meta)
                                    .foregroundColor(AppPalette.secondaryInk)
                            }
                        }
                    }
                }

                Section("精细排版") {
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
                        Slider(value: $settings.lineSpacing, in: 4...24, step: 1)
                            .tint(AppPalette.accent)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("段距")
                            Spacer()
                            Text("\(Int(settings.paragraphSpacing)) pt")
                                .font(AppTypography.meta.monospacedDigit())
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                        Slider(value: $settings.paragraphSpacing, in: 0...28, step: 2)
                            .tint(AppPalette.accent)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("字距")
                            Spacer()
                            Text(String(format: "%.2f em", settings.letterSpacing))
                                .font(AppTypography.meta.monospacedDigit())
                                .foregroundColor(AppPalette.secondaryInk)
                        }
                        Slider(value: $settings.letterSpacing, in: 0...0.15, step: 0.01)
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
                    Picker("首行缩进", selection: $settings.paragraphIndent) {
                        Text("空两格").tag("　　")
                        Text("空一格").tag("　")
                        Text("无缩进").tag("")
                    }
                    .pickerStyle(.segmented)
                    Picker("正文字重", selection: $settings.textBold) {
                        Text("常规").tag(0)
                        Text("粗体").tag(1)
                        Text("细体").tag(2)
                    }
                    .pickerStyle(.segmented)
                    Picker("标题对齐", selection: $settings.titleMode) {
                        Text("左对齐").tag(0)
                        Text("居中").tag(1)
                        Text("隐藏").tag(2)
                    }
                    .pickerStyle(.segmented)
                    Toggle("页眉分隔线", isOn: $settings.showHeaderLine)
                        .tint(AppPalette.accent)
                    Toggle("页脚分隔线", isOn: $settings.showFooterLine)
                        .tint(AppPalette.accent)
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
