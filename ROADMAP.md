# 项目进度与重构记录

## 当前架构（0.15.0）

- **纯原生轻量化构建**：已移除 27 MB 自定义交叉编译的 ICU 76.1 C++ 依赖（`Sources/CAndroidRegex`、`Vendor/ICU`、`Vendor/AndroidRegex`、`scripts/build-android-regex.py`）与 `ScriptStringNormalization`，改为直接使用系统原生能力：
  - HTTP 容错解码：`ReaderHTTPText.swift` 纯 Swift + CoreFoundation/Foundation 容错实现。
  - `java.util.regex.Pattern`/`Matcher`：`ScriptAndroidRegex.swift` 纯 Swift `NSRegularExpression`（系统 ICU）实现，保留资源与超时边界。
  - `String.prototype.normalize`：直接使用系统 JavaScriptCore 原生实现。
- **清理冗余代码**：已删除与 iOS 阅读器运行无关的 Rhino AOT 编译器实验（`Tests/RhinoAOTTests/` 及 7 个 `check-rhino-aot-*.py`）、24 个 Java/Kotlin/Android 逐字节差分脚本、12 个独立微测试脚手架、2.1 MB `Vendor/UnicodeCase/` 原始数据、21 份过期过程文档及 100+ 份参考锁/Java/Kotlin 夹具文件。
- **完整 iOS 阅读器功能（`App/` + `Sources/LegadoReader/BookshelfStore.swift`）**：
  - 书架管理与阅读进度持久化（`BookshelfView` / `BookshelfStore`）
  - 启用书源并发聚合搜索与按书名作者归组（`DiscoverSearchView` / `MultiSourceSearch`）
  - 书籍详情页（封面、简介、分类、字数、完整目录正倒序/检索、加入书架、换源）（`BookDetailView`）
  - 沉浸式阅读器（4 套主题、字号/行距/边距、繁简转换、目录弹窗、章节进度条、本地章节缓存、下一章后台预加载、阅读中换源）（`ChapterReaderView` / `ChapterCache`）
  - 书源管理（网络链接 / AOAOSTAR / `legado://` / 剪贴板粘贴 / 本地文件导入、分组筛选、单源开关、滑动删除、批量清理与书源检测）（`SourceManagerView`）

## 待真机 / Xcode 验收项

- 当前开发机仅安装了 Command Line Tools（Swift 5.7.2 / macOS 12），未安装完整 Xcode 与 iOS SDK。
- `App/` SwiftUI 视图与 `build-ios.sh` 无签名 IPA 打包需在安装 Xcode 的 macOS 环境或 Codemagic / GitHub Actions CI 中完成最终编译、签名与 iPhone 真机测试。
