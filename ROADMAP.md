# 项目进度与重构记录

## 当前架构（0.16.0 四层模块化）

- **真实模块编译边界**：构建与测试脚本（`scripts/build-macos-modules.sh`、`scripts/build-ios.sh`、`scripts/check-reader.sh`）按 `SwiftSoup` -> `LegadoImport` -> `LegadoReader` -> `YueduCore` -> `App` / 测试 顺序依次编译独立 `.swiftmodule` 与库文件；移除全部 18 处 `#if canImport(LegadoImport)` 条件编译并收口 `ReaderBook`/`ReaderChapter`/`ReaderChinese`/`SourceValidator` 公开 API。
- **领域拆分与目录结构化**：
  - `Sources/LegadoReader/` 按 `Models/`、`Engine/`、`Network/`、`Rules/`、`ScriptHost/` 分域整理，剥离所有应用级持久化代码。
  - 新增无 UI 依赖的 `Sources/YueduCore/`（`Store/`、`Search/`、`Caching/`、`WebKit/`），通过 `ShelfCacheContext` 彻底解除 `BookCacheManager` 与 `AppState` 的双向耦合。
  - `Tests/ReaderTests/` 按 `Rules/`、`Network/`、`Flow/`、`ScriptHost/` 与 `Fixtures/` 归类，统一通过 `FixtureLoader` 读取测试夹具。
- **UI 瘦身与文档治理**：
  - `App/` 重组为 `Entry/`、`Shared/` 与 `Features/`，从 1205 行 `ChapterReaderView.swift` 拆出 `ChapterReaderViewModel` 与独立弹窗视图（`ReaderTOCSheet`、`ReaderSettingsSheet`、`SwitchSourceSheet`）。
  - 对齐 CI（Codemagic / GitHub Actions）的 `arm64-apple-ios16.0` 目标，旧版变更流水账归档至 `docs/archive/reader-engine-history.md`，`docs/reader-engine.md` 重写为现行架构手册。
- **纯原生轻量化构建（0.15.0 保留）**：使用 Foundation / CoreFoundation / NSRegularExpression / JavaScriptCore / WebKit / libxml2 原生能力，不依赖服务器代理或交叉编译 ICU。

## 待真机 / Swift 6 / Xcode 验收项

- 当前开发机为 macOS 12.7.6 + Command Line Tools（Swift 5.7.2），未安装 Swift 6 工具链、完整 Xcode 与 iOS SDK；`Vendor/SwiftSoup` 使用 Swift 6 语法（`nonisolated(unsafe)`、`#if hasAttribute(retroactive)`），本机仅完成 `LegadoImport` 编译运行与全库 `swiftc -parse` 及静态边界检查。
- `scripts/check-reader.sh`（含 `LegadoReader` / `YueduCore` / `ReaderTests` / `WebKitChecks`）、`scripts/build-ios.sh` 无签名 IPA 打包与 iPhone 真机核心阅读链路需在安装 Swift 6 / Xcode 的 macOS 环境或 Codemagic / GitHub Actions CI 中完成最终编译、签名与实机测试。
