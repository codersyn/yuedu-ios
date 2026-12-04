# Yuedu iOS

面向自用的 iOS 独立阅读器（最低 iOS 16），直接在手机本地解析和执行原版 Legado 3.0 书源，不依赖服务器代理。

## 核心功能

### 阅读器界面（`App/`）
- **书架**：展示已收藏书籍、封面、作者、当前阅读进度和来源书源，点击即可从上次进度继续阅读；支持长按查看详情/目录、左滑移出书架和清理章节缓存。
- **全源聚合搜书**：并发搜索所有已启用文字书源（按分组筛选），自动按书名与作者聚合多源候选，支持随时停止搜索。
- **书籍详情与目录**：展示封面、作者、分类、字数、简介与完整目录，支持正序/倒序切换、章节搜索、刷新目录、加入/移出书架与换源。
- **沉浸式正文阅读**：点击正文区域切换上下控制栏；内置日间 / 护眼 / 豆沙绿 / 夜间 4 套主题，字号、行距、边距与繁简转换（繁转简 / 简转繁）持久化保存；支持目录弹窗、章节进度拖动、本地章节缓存、下一章后台预加载以及阅读中即时换源。
- **书源管理**：支持网络直链 / AOAOSTAR 目录 / `legado://` 深链、剪贴板粘贴 JSON 及本地 JSON 文件导入；支持分组筛选、单独启用/禁用、滑动删除、批量清理、单源搜索、书源登录表单、网页人工验证、图片验证码及单源/批量实测。

### Legado 3.0 书源解析引擎（`Sources/LegadoImport/` + `Sources/LegadoReader/`）
- **书源导入**：支持单条、数组、`bookSources` 包装、AOAOSTAR 目录 HTML 与 `legado://import/bookSource?src=...` 深链；按 `bookSourceUrl` 去重并保留原始规则字段。
- **提取规则**：支持 Default 默认选择器、CSS (`@CSS:` / SwiftSoup)、XPath (`@xpath:` / 系统 `libxml2`)、JSONPath (`$.` / `@json:`)、正则提取与替换 (`:` / `##`)、`||` / `&&` / `%%` 组合、模板 `{{...}}`、`@put` / `@get` 持久变量与多段规则链。
- **请求与会话**：统一 GET / POST（表单与 JSON）、UTF-8 / GBK / GB18030 / Big5 / Shift-JIS / EUC-JP 容错解码、搜索分页与目录/正文多页汇总、同源 `concurrentRate` 限流、源级独立 Cookie 与登录头合并。
- **脚本与宿主**：基于系统 `JavaScriptCore`（每次独立 VM + 0.5s CPU 时间上限），提供 `java.*` / `source.*` / `book.*` / `chapter.*` / `cookie.*` / `cache.*`、摘要/HMAC/AES/DES/3DES/RSA/ECDSA、字体反爬 (`queryTTF`/`replaceFont`)、繁简转换 (`s2t`/`t2s`)、HTML 格式化、章节数字解析、`Packages`/`JavaImporter` 常用 Java 类桥（纯 Swift `NSRegularExpression` 实现 `Pattern`/`Matcher`），以及自动/人工 `WKWebView` 与图片验证码交互。

## 目录结构

```
App/
  Entry/              应用入口、Tab 容器与根状态 AppState
  Shared/             阅读设置、主题配置与人工验证宿主
  Features/           Bookshelf / Search / BookDetail / Reader (含 ViewModel 与分页) / Sources
Sources/
  LegadoImport/       纯 Foundation 书源链接、目录、JSON 解析与持久化管理
  LegadoReader/       Legado 规则引擎与脚本宿主（Models / Engine / Network / Rules / ScriptHost）
  YueduCore/          无 UI 依赖的应用域服务（Store / Search / Caching / WebKit）
  CXPath/             系统 libxml2 XPath 桥接
  SourceAudit/        本地书源静态检查 CLI
  ReaderProbe/        真实书源命令行探测工具
Vendor/
  SwiftSoup/          HTML/CSS 解析库（MIT）
  ChineseTransfer/    繁简转换词典数据
  JSRuleParser/       Acorn 语法树解析资源（MIT）
Tests/                导入、存储、分域阅读引擎回归（含 Fixtures/）与 WebKit 测试
scripts/              分模块构建、本地校验与 iOS 无签名包构建脚本
```

## 构建与测试

### 本地检查（macOS）
```bash
bash scripts/check-import.sh       # 书源导入与静态审查测试
python3 scripts/check-library.py   # 书源持久化与回环 HTTP 测试
bash scripts/check-reader.sh       # 完整阅读引擎、书架与 WebKit 回归测试（需 Swift 6 / macOS 13+）
```

### 构建无签名 iOS 包（需完整 Xcode）
```bash
bash scripts/build-ios.sh
```
输出 `build/ios/Yuedu-unsigned.ipa`（最低 iOS 16.0，纯 Swift + 系统 `libxml2`，无需交叉编译外部 ICU 库）。需自行签名后安装至 iPhone，远程 CI 构建说明见 [docs/remote-build.md](docs/remote-build.md)。
