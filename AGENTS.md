# Yuedu iOS

## 项目定位

面向 Syn 自用的 iOS 独立阅读器（最低 iOS 16），直接在设备本地兼容并执行用户提供的 Legado 3.0 书源，不依赖服务器或 Mac 代理，不以公开上架为交付目标。

## 目录与文档

- `README.md`：功能说明、目录结构与本地/CI 构建入口。
- `ROADMAP.md`：重构状态与待真机验收项。
- `docs/reader-engine.md`：四层架构、模块职责、Legado 规则兼容范围与安全边界。
- `docs/archive/reader-engine-history.md`：历史批次演进归档记录。
- `docs/remote-build.md`：无签名 iPhone 包远程构建与签名说明。
- `App/`：原生 SwiftUI 阅读器表现层，按 `Entry/`（入口与根状态 `AppState`）、`Shared/`（阅读设置与通用组件/人工验证）与 `Features/`（`Bookshelf`、`Search`、`BookDetail`、`Reader`、`Sources`）分层。
- `Sources/LegadoImport/`：纯 Foundation 书源链接、目录、JSON 导入及本地持久化管理（合并、启停、删除、清空）。
- `Sources/LegadoReader/`：Legado 3.0 纯规则与脚本引擎，按 `Models/`、`Engine/`、`Network/`、`Rules/`、`ScriptHost/` 分域组织。
- `Sources/YueduCore/`：无 UI 依赖的应用域服务层，按 `Store/`（书架与进度存储 `BookshelfStore`、上次阅读、章节缓存 `ChapterCache`、检测记录 `SourceCheckStore`）、`Search/`（并发多源搜索 `MultiSourceSearch`）、`Caching/`（后台缓存调度 `BookCacheManager`）与 `WebKit/`（自动网页适配 `ReaderAutomaticBrowser`）组织。
- `Sources/CXPath/`：系统 `libxml2` 的有界 XPath 桥接，不加载外部资源。
- `Sources/SourceAudit/`：本地书源静态检查 CLI，不执行脚本或访问书源网站。
- `Sources/ReaderProbe/`：显式启用的真实书源命令行探测入口（`scripts/probe-source.sh`）。
- `Vendor/SwiftSoup/`：固定版本 HTML/CSS 解析库（MIT）。
- `Vendor/ChineseTransfer/`：繁简转换词典数据与许可。
- `Vendor/JSRuleParser/`：未修改的 Acorn 分发与 MIT 许可，用于列表脚本末尾 `if` 兼容。
- `Tests/`：导入、持久化、分域阅读引擎测试（`Tests/ReaderTests/{Rules,Network,Flow,ScriptHost}` + `Fixtures/`）及 WebKit 回归测试。
- `scripts/`：
  - `scripts/build-macos-modules.sh`：按真实模块依赖顺序构建 macOS 动态模块（`SwiftSoup` -> `LegadoImport` -> `LegadoReader` -> `YueduCore`）。
  - `scripts/check-import.sh`：纯 Swift 导入模块与静态审查检查。
  - `scripts/check-library.py`：书源持久化与回环 HTTP 测试。
  - `scripts/check-reader.sh`：分模块构建并运行阅读引擎、应用域与 WebKit 回归测试。
  - `scripts/check-webkit.py`：实际 macOS WKWebView 回环资源捕获检查。
  - `scripts/build-ios.sh`：按静态模块链编译无签名 iPhone 包（`build/ios/Yuedu-unsigned.ipa`）。
  - `scripts/probe-source.sh`：真实书源单源探测。
- `.github/workflows/import-checks.yml`、`codemagic.yaml`：手动触发的远程检查与无签名设备包构建。

## 工程边界

- 以正常解析原版 Legado 3.0 书源和提供流畅好用的 iOS 阅读体验为目标；优先采用 Apple 系统原生框架（Foundation / CoreFoundation / NSRegularExpression / JavaScriptCore / WebKit / libxml2），不引入不必要的跨平台 C++ 构建或与 App 运行无关的实验代码。
- 必须区分本地规则测试、iOS 构建、签名安装和真机验收，环境无法完成的检查如实保留未验证状态。
- 不内置书源聚合或书籍内容；测试样例仅使用项目自产数据，不包含用户凭据。
- 书源脚本视为不可信输入，保持 CPU 时间、内存、响应大小与网络隔离边界。
- 保留第三方依赖的原始版权与许可证。
