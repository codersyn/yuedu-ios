# 阅读引擎与工程架构

## 1. 四层单向依赖架构

Yuedu iOS 采用严格的单向分层设计，由编译器通过独立的 `.swiftmodule` 强制约束依赖方向，禁止跨层穿透或逆向引用：

```
Layer 4  App              SwiftUI 阅读器界面、视图模型与页面交互
           │  imports LegadoImport, LegadoReader, YueduCore
           ▼
Layer 3  YueduCore        书架存储、章节缓存、多源搜索、后台缓存调度、自动 WKWebView 适配
           │  imports LegadoImport, LegadoReader
           ▼
Layer 2  LegadoReader     Legado 3.0 规则解析、网络请求、JavaScriptCore 脚本宿主、阅读引擎
           │  imports LegadoImport, SwiftSoup, CXPath
           ▼
Layer 1  LegadoImport     纯 Foundation 书源链接/目录/JSON 解析与源库持久化
           │  imports Foundation
           ▼
Layer 0  Vendor / CXPath  SwiftSoup (HTML/CSS)、CXPath (系统 libxml2)、ChineseTransfer、JSRuleParser (Acorn)
```

## 2. 核心模块与子域职责

### `Sources/LegadoImport/`
- 纯 Foundation 实现，不依赖 UI 或外部解析库。
- 负责 `legado://` 深链、AOAOSTAR 目录 HTML、单条/数组/`bookSources` JSON 解析、`SourcePack` 去重与 `SourceLibrary` 持久化，以及受限的 `SourceDownload` 下载器。

### `Sources/LegadoReader/`
- **`Models/`**：`ReaderError`、`ReaderFailure`、`ReaderPage`、`ReaderLink`、`ReaderBookMetadata`、`ReaderChapterNumber`、`SearchResponse`。
- **`Engine/`**：`BookReader`（搜索、详情、目录、正文与换源主入口）、`ReaderFlow`、`SourceCompatibility`（静态兼容检查）、`SourceValidation`（严格/可用性检测）、`SourceRuleFields`、`ReaderChinese`（繁简转换）。
- **`Network/`**：`ReaderRequest`（GET/POST 与多字符集容错解码）、`ReaderCharset`、`ReaderHTTPText`、`ReaderSourceURL`、`ReaderWebOptions`、`ReaderResourceScript`、`ReaderInteraction`、`ReaderVerification`、`SourceLogin`、`SourceRateLimiter`、`URLScripts`。
- **`Rules/`**：Default/CSS（SwiftSoup）/XPath（系统 `libxml2`）/JSONPath/Regex 规则引擎，支持 `||`/`&&`/`%%` 组合、`{{...}}` 模板、`@put`/`@get` 变量、多段规则链与 HTML 实体/排版格式化。
- **`ScriptHost/`**：基于系统 `JavaScriptCore` 的隔离运行时、`java.*`/`source.*`/`book.*`/`chapter.*`/`cookie.*`/`cache.*` 宿主对象、AES/DES/RSA/ECDSA/摘要/HMAC、字体反爬（`queryTTF`/`replaceFont`）以及 `NSRegularExpression` 驱动的 `java.util.regex` 桥接。

### `Sources/YueduCore/`
- 不依赖 SwiftUI 或 UIKit，可在 macOS 命令行完整运行回归。
- **`Store/`**：`BookshelfStore`（`SavedBook`、`SavedChapter`）、`LastReadingSessionStore`、`ChapterCache`、`SourceCheckStore`。
- **`Search/`**：`MultiSourceSearch`（有界并发多源聚合搜书）、`SearchCandidate`、`AggregatedBook`。
- **`Caching/`**：`BookCacheManager`（单书与书架批量后台预缓存调度，通过 `ShelfCacheContext` 注入数据源和存储，不持有 UI 状态）。
- **`WebKit/`**：`ReaderAutomaticBrowser`（基于非持久 `WKWebView` 的后台网页求值与资源 URL 嗅探）。

### `App/`
- **`Entry/`**：应用入口 `YueduApp`、`MainTabView` 与根状态协调器 `AppState`。
- **`Shared/`**：`ReaderSettings`（主题/字号/模式/繁简配置）、`BookCoverView`、`BrowserVerification`（人工网页验证）、`VerificationCodeView`（图片验证码）。
- **`Features/`**：按业务拆分 `Bookshelf/`、`Search/`、`BookDetail/`、`Reader/`（含 `ChapterReaderViewModel`、`ChapterReaderView`、`PagePaginator` 及弹窗组件）、`Sources/`（书源管理、登录与检测）。

## 3. 安全与资源边界

所有第三方书源规则与内嵌脚本均视为不可信输入，在设备本地执行严格的隔离与预算控制：
- **脚本 CPU 与内存隔离**：每次规则求值使用独立 `JavaScriptCore` VM，通过 `JSContextGroupSetExecutionTimeLimit` 强制限制累计 0.5 秒 CPU 预算；导出 JSON 限 8 MiB，嵌套解析最多 8 层，原生字节数组与字符串输出受统一上限约束。
- **网络与分页上限**：单次下载与流式响应限制体积上限；跨站 HTTP 重定向自动清除敏感请求头（`Authorization`、`Cookie` 等）；目录分页最多 256 页 / 64 MiB / 50000 项，正文分页最多 256 页 / 8 MiB，并检测地址+方法+body 死循环。
- **限流与 Cookie 隔离**：同源 `concurrentRate` 跨阅读器共享限流；每个书源使用独立的内存 Cookie 容器，默认不写入系统共享 Cookie 库。
- **WebView 隔离**：自动与人工网页均运行在 `.nonPersistent()` 数据存储中，仅允许 HTTP/HTTPS 导航，拒绝文件、相机与麦克风权限。

## 4. 构建与验证入口

```bash
# 导入与静态审查测试
bash scripts/check-import.sh

# 书源持久化与回环 HTTP 测试
python3 scripts/check-library.py

# 全量分模块编译（SwiftSoup -> LegadoImport -> LegadoReader -> YueduCore）+ 阅读引擎 + WebKit 回归
bash scripts/check-reader.sh

# 真实书源单源探测（需显式传入源列表与书名）
bash scripts/probe-source.sh <source-pack-url> <source-name> <keyword>

# 无签名 iOS 设备包编译（需完整 Xcode 与 iPhoneOS SDK）
bash scripts/build-ios.sh
```
