# iOS 移植与书源兼容评估

## 目标与验收边界

目标设备为 iOS 27，用户自用，不上架。书源必须在 iPhone 内执行，不能依赖 Mac 或服务器解析。

用户指定入口：https://legado.aoaostar.com/ 。这是 AOAOSTAR 的集合页面，页面没有证明其为 Legado 官方维护的书源。这里将其作为用户指定的兼容样本，不以「官方书源」推断任何技术能力。

最终验收依次是：链接与文件导入、搜索、详情、目录与翻页、正文与翻页、换源后章节对齐、离线缓存、阅读进度恢复，以及 iOS 27 签名安装和真机交互。导入测试不代表后续阶段已经完成。

## 真实样本：2026-09-27

从首页下载 HTML，再下载其「全量书源」直链 https://legado.aoaostar.com/sources/b778fe6b.json 。只解析数据，未执行任何书源脚本，未批量请求书籍网站。

| 项目 | 结果 |
| --- | --- |
| 首页书源分组 | 7 |
| 全量 JSON 大小 | 20,987,130 字节 |
| 数组原始记录 | 3,907 |
| 缺少非空名称或标识的记录 | 1，原始位置 2,149，从 1 开始计数 |
| 有效记录中的重复标识 | 1,311 |
| 保留同标识最后一项后的有效书源 | 2,595 |
| 原始数据中含 JS／Java 相关标记的记录 | 1,704，静态模式匹配，非运行结果 |
| 原始类型分布 | 0：3,715；1：65；2：98；3：29 |
| JSON SHA-256 | `a50c80e81e45a6ad77f6cdb94ab420e74de29691f8924692415a3e9f0e022747` |

首页含 `legado://import/bookSource?src=…` 导入链接，也有 RSS、主题、排版和 TTS 链接。书源目录只识别 `bookSource`，不能把所有导入路径都当作书源。首页是 HTML，不是书源 JSON。

导入保留未知字段、类型和规则文本；类型 3 不会在导入阶段被误改为文字源，但对应运行时支持仍待实现和验证。去重按原始 `bookSourceUrl` 精确匹配，不擅自把该标识转换为请求 URL。

## 候选源码

首个深入检查的候选为 [CHANG-JUI-LIN/Yuedu-reader](https://github.com/CHANG-JUI-LIN/Yuedu-reader/tree/685214781926586dad112ef07ffd0befcb5dbac5) ，固定提交 `685214781926586dad112ef07ffd0befcb5dbac5`，提交时间为 2026-09-27。暂未将整个候选工程作为正式运行依赖。

Git 下载失败；官方源码归档传输两次达到时限。已从固定提交的部分归档中恢复 1,187 个文件，每个文件按 Git blob SHA-1 与 GitHub API 树逐一核对。恢复内容包括引擎、数据模型、应用入口和 Xcode 工程；没有把不完整归档当作完整检出。

- 当前源码许可证为 MPL-2.0，分别授权文件和品牌资产须按各自说明处理。[许可证说明](https://github.com/CHANG-JUI-LIN/Yuedu-reader/blob/685214781926586dad112ef07ffd0befcb5dbac5/LICENSING.md) 。
- 工程已有 JavaScriptCore、CSS、JSONPath、XPath、网络和书源流程，值得复用评估。[引擎目录](https://github.com/CHANG-JUI-LIN/Yuedu-reader/tree/685214781926586dad112ef07ffd0befcb5dbac5/Modules/Core/RuleEngine) 。
- 根 README 写 iOS 18+，实际主 target 的 `IPHONEOS_DEPLOYMENT_TARGET` 为 17.0；最终构建需求应以工程、依赖和实编结果共同确定，不能只照抄 README。
- 主工程有 9 个远程 Swift 包，还包含 Firebase、Google 登录、云同步和作者的签名标识。自用构建需要先梳理账号服务、遥测、云能力和签名依赖，不能直接沿用上游配置。[工程文件](https://github.com/CHANG-JUI-LIN/Yuedu-reader/blob/685214781926586dad112ef07ffd0befcb5dbac5/Yuedu-Reader.xcodeproj/project.pbxproj) 。

### 静态兼容缺口

按有效书源去重后扫描 `java.<API>(` 引用，并检索候选引擎全部 Swift 文件及资源 JS。下列是未检索到相应名称实现的候选缺口：

| API | 引用它的唯一有效书源数 |
| --- | --- |
| `getElement` | 23 |
| `getVerificationCode` | 6 |
| `refreshTocUrl` | 3 |
| `desEncodeToBase64String` | 3 |
| `queryTTF`、`queryBase64TTF`、`replaceFont` | 各 2 |
| `getZipStringContent`、`refreshBookUrl`、`aesEncodeToBase64String` | 各 1 |

这些数字是引用计数，不是失败率；注释、死分支或远程脚本可能影响结果。不能将多行相加作为不兼容书源总数。`aesBase64DecodeToString` 和 `createSymmetricCrypto` 在额外的 Java 互操作层有实现，已从初步缺口中移除。

下一步需要使用固定响应样本做 Android 与 iOS 引擎对照，验证参数、返回值和异常语义，不能仅补同名空函数。上游也明确披露了运行时差异：[兼容文档](https://github.com/CHANG-JUI-LIN/Yuedu-reader/blob/685214781926586dad112ef07ffd0befcb5dbac5/docs/book-source/legado-differences.zh-Hans.md) 。

## 构建与安装条件

本机为 Intel、macOS 12.7.6、Swift 5.7.2，未发现完整 Xcode；`swift test` 报 XCTest 不可用，SwiftPM 随后报缺少 `PackageDescription`。已使用 `swiftc` 直接构建原生导入模块和独立检查程序，不修改系统工具链。

Apple 当前表格列出 Xcode 27 要求 macOS 26.6 或更高版本。本机不能直接运行它。iOS 27 目标设备不代表所有实现必须使用 iOS 27 新 API，但本候选工程至少需要现代 Xcode 工具链，当前环境不能做其构建和设备调试。[Apple 工具链支持表](https://developer.apple.com/xcode/system-requirements) 。

可用路径是另一台满足要求的 Mac，或获授权的远程 macOS 构建环境。远程构建只用于产出应用，不作为阅读运行时服务器。上传仓库、创建 CI、使用签名证书等操作需要具体确定后按授权执行；当前远程检查状态见 `ROADMAP.md`。

自用也需要有效签名。Apple 的 Personal Team 可用于个人设备测试，存在 7 天有效期等限制；拥有开发者会员时可选择对应开发签名路径。尚未获得用户账号或设备信息，也未核实本设备安装方式。[Apple 开发者账号说明](https://developer.apple.com/help/account/basics/about-your-developer-account) 。

## 当前代码的实际边界

网页验证接入结论：原始起点请求实测命中 `var buid` 验证页；0.6.0 使用 Apple 的非持久网页数据容器及 Cookie 接口实现源会话隔离与人工确认，参考候选宿主的 StrResponse／取消语义，不复制其无限等待实现。依据：[WKWebsiteDataStore](https://developer.apple.com/documentation/webkit/wkwebsitedatastore)、[WebKit 导航代理](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/Cocoa/WKNavigationDelegate.h) 和 [权限代理](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/Cocoa/WKUIDelegate.h) 。引擎夹具和设备构建已通过，人工网页交互及起点真实阅读仍待真机验收。

`LegadoImport` 是原生 Swift 数据导入模块，没有第三方依赖。它解析 HTTP／HTTPS 地址、Legado 书源深链、静态书源目录和 JSON 包，保留规则字段并报告损坏项。输入字节上限为 32 MiB，可容纳本次约 20 MB 的样本。

`source-audit` 只读取本地文件，不执行脚本、不发起网络请求、不保存书籍。应用下载和持久化分别位于 `SourceDownload.swift`、`SourceLibrary.swift`，界面位于 `App/`。导入不执行脚本，阅读阶段可执行书源中的受限 JS；不加载候选完整引擎或远程 jsLib。

已实现独立导入应用，并接入 HTML、JSONPath 子集、系统 XPath 与受限 JS 的搜索、详情、目录和正文流程，范围见 `docs/reader-engine.md`。不将尚未隔离依赖的候选完整运行时搬入应用。脚本 HTTP、变量、内存 Cookie、部分加密工具及网页人工验证已接入；其余 Java 宿主 API、XPath 扩展、Android 登录界面、完整 WebView 请求规则、换源和离线缓存仍待完成。无签名包与真机状态以 `ROADMAP.md` 为准。

2026-09-27 19:10 验证：`bash scripts/check-import.sh` 编译成功，8 项回归检查通过；2 项 CLI 失败路径和 shell 语法检查通过。真实目录识别 7 组；全量数据保留的 2,595 个唯一有效书源全部通过字段语义往返一致性检查。原始格式、空白和字段顺序不作为字节级保留承诺。
