# Yuedu iOS

## 项目定位

面向 Syn 自用的 iOS 独立阅读器，目标设备运行 iOS 27，兼容用户提供的 Legado 3.0 书源。不依赖 Mac 或服务器执行书源，不以公开上架为交付目标。

## 目录与文档

- `README.md`：当前可使用的内容和验证入口。
- `ROADMAP.md`：实施状态、阻塞和最近验证。
- `docs/`：源码评估、兼容性结论和构建方案。
- `docs/source-rule-contract.md`：固定历史阅读源码的字段、语法、执行顺序及校验依据；实现规则前先核对该约定。
- `docs/shared-js-scope.md`：原 ScriptBindings／库原型／密封状态、缓存与生产接入边界；原版独立对照为 `scripts/check-shared-scope-reference.py`，不代替 Android 缓存服务或生产共享作用域验收。
- `docs/source-rate.md`：concurrentRate 的固定原版语义、同源共享与等待边界；独立原生检查为 `scripts/check-source-rate-host.sh`，原 Kotlin 对照为 `scripts/check-source-rate-reference.py`，参考编译器仅为开发缓存。
- `docs/verification-code.md`：图片验证码的原输入／请求语义、源会话隔离、资源和 UI 验收边界；本机入口为 `scripts/check-verification-host.sh`，文本原对照为 `scripts/check-verification-reference.py`。
- `docs/font-rules.md`：固定原字体解析、真实二进制请求、查询／替换、源缓存和公开 Map 的边界；本机解析／JSC 检查为 `scripts/check-font-host.sh`，原 Kotlin／Rhino 参考为 `scripts/check-font-reference.py`。
- `docs/chapter-number.md`：原章节数字转换、Java String 返回值及固定输出／验证入口。
- `docs/html-format.md`：原 HTML 段落／图片格式化、null-base 地址语义及有界原生正则／原版验证入口。
- `docs/chinese-conversion.md`：固定原繁简词典、阅读排除词、UTF-16 最长匹配及原版对照；`Vendor/ChineseTransfer/` 只存不可改写的原数据、许可和来源，不嵌入 Java 库。
- `docs/source-url.md`：toURL 的原字段／参数语义、Java 返回对象、已测协议／Map 和明确缺口；桌面原版、固定 AOSP 纯解析与本机入口分别为 `scripts/check-url-reference.py`、`scripts/check-url-android-reference.py` 和 `scripts/check-url-host.sh`。
- `.tmp/<task>/`：上游源码检查和临时验证产物，不作为正式运行依赖。
- `Sources/LegadoImport/`：仅依赖 Foundation 的书源链接、目录和 JSON 导入模块，可供 iOS 工程复用。
- `Sources/SourceAudit/`：本地数据检查命令，不执行书源脚本或请求书籍网站。
- `Sources/ReaderProbe/`：显式启用的真实书源阅读检查，仅输出阶段数量；入口为 `scripts/probe-source.sh`，需要先运行阅读回归准备解析库。
- `Tests/LegadoImportTests/`：导入边界和异常输入回归测试。
- `App/`：SwiftUI 入口、书源导入／阅读界面、源会话隔离的网页人工验证及设备包配置；不依赖上游应用账号服务。
- `Sources/LegadoReader/`：HTML 规则、请求及受限 JS 阅读流程；支持边界和验证约定见 `docs/reader-engine.md`。
- `Sources/CXPath/`：系统 libxml2 的有界 XPath 头文件桥与模块声明；不加载外部资源，不注册网络或文件函数。
- `Vendor/JSRuleParser/`：未修改的 Acorn 分发与 MIT 许可，只为实际 HTML 列表末尾 if 的语句结果适配提供私有语法树；不执行书源，不修改分发文件，来源见 NOTICE.md。
- `Vendor/SwiftSoup/`：固定版本 HTML/CSS 解析源码及 MIT 许可证，不直接修改；`scripts/check-reader.sh` 在现代 Swift 工具链运行离线阅读流程测试。
- `Tests/SourceLibraryTests/`：本地保存和下载失败路径；`python3 scripts/check-library.py` 使用回环 HTTP 测试服务。
- `scripts/check-signature-host.sh`：当前 Mac 可运行的独立签名桥检查，复用生产加密模块、`ReaderCharset` 字符编码及 `Tests/ReaderTests/SignatureChecks.swift`，不依赖 SwiftSoup。请求构造仍是脚手架，不代替完整 ScriptRuntime／阅读回归；输出的自产签名可由固定 JVM 参考执行器交叉验证。
- `docs/java-types.md`：JavaImporter／Packages 的明确类与重载范围、原版作用域和测试依赖；`scripts/check-java-types-host.sh` 用实际 JSC 验证生产类桥，`scripts/check-java-types-reference.py` 重跑固定 Rhino／JDK／AOSP 参考，`scripts/check-java-string-android-reference.py` 保留 AOSP String 替换的原方法与桌面差异；均不能代替完整阅读／Android／设备验收。
- `docs/rhino-aot-evaluation.md`：原 Rhino 独立编译的固定依赖、实际诊断和运行边界；实验不代替生产兼容，不以缺失接口占位换取成功。
- `Tests/RhinoAOTTests/`：原解释器开发输入与源码锁；`scripts/check-rhino-aot-locks.py` 检查锁／monitor 的原失败与真实 C／JDK，`scripts/check-rhino-aot-compiler.py` 检查协程的原越界／活跃参数，`--arrays`／`--erased-arrays` 检查数组类型，`--names` 检查真实反射依赖节点。均不属于应用源码或完整解释器验收。
- `scripts/check-rhino-aot-date-reference.py`：固定原 Rhino 的 168 组 UTC 日期和负例；可核对单独构建且摘要相同的 C 程序，但不构建该程序或替代原阅读包装／设备验收。
- `scripts/check-rhino-aot-usage.py`：开发编译器定义／用法与异常 spill 的原输出、稠密集合修补及固定 64 MiB 失败输入；不改变应用脚本的 CPU／内存预算。
- `scripts/check-rhino-aot-literals.py`：固定 C 控制字符生成的原编译失败、63488 个非 surrogate BMP code unit 与实际 Clang 回归；不代替完整解释器或设备验收。
- `scripts/check-rhino-aot-shared-scope.py`：原 ScriptBindings／getRuntimeScope 的固定 116 项／173 次调用及独立 C 对照；不构建 C，不代替原包装、缓存或生产共享域验收。
- `scripts/check-rhino-aot-cpu.py`：独立 C 的线程 CPU、catch／跨调用／等待／恢复和明确时钟失效检查；不构建 C、不提供原 JVM 对照，不改生产预算。
- `docs/string-normalization.md`：String.normalize 的原参数顺序、固定 Android Unicode 数据、UTF-16 桥及独立平台验收边界。
- `docs/generic-maps.md`：登录／请求头／表单 Map 的原类与键／方法／JSON 行为，生产接入前先复核原输出和旧测试差异。
- `scripts/check-java-access-reference.py`：使用固定原阅读 ClassShutter／WrapFactory 等完整源码复核 JDK 对象的访问与返回包装，源码锁和输入在 `Tests/ReaderTests/JavaAccessReference*`；Android／Okio 仅类名元数据，不代替完整 Android 运行或默认 JVM 参考。
- `scripts/check-string-regex-android-reference.py`：固定原 Android String／Pattern／Matcher、JNI 和 ICU 76.1 的开发对照，运行真实 Rhino 正则及原 fastSplit 输入；元数据／JDK 存储绑定和生产未接入范围见 `docs/java-types.md`，不作为 ART 或 iOS 验收。
- `docs/android-regex-runtime.md`：固定 ICU 的运行依赖评估、原始 UTF-16 桥、资源边界及分层验收计划；新增运行能力须按原输出对照。
- `Vendor/UnicodeCase/`：固定 Android ICU 的原大小写数据和许可，不改写；`scripts/generate-string-case.py` 校验生成的运行映射，`scripts/check-string-case-reference.py` 对照原比较方法与全部 BMP 映射，`scripts/check-string-space-reference.py` 对照原 String／Character 空白、repeat 及全部码点；范围及测试绑定见 `docs/java-types.md`。
- `scripts/check-regex-host.sh`：独立运行生产替换规则与共享原输出检查；`scripts/check-regex-reference.py` 用固定开发测试依赖和 JDK Pattern／Matcher 复核自产输入，不执行真实书源。
- `scripts/build-ios.sh`：使用完整 Xcode 的 iPhone SDK 编译无签名应用，交付物位于忽略的 `build/ios/`；需自签才能安装。
- `.github/workflows/import-checks.yml`：仅手动触发的原生检查与 iOS SDK 类型检查；启动前核实授权范围内的费用边界。
- `codemagic.yaml`：个人免费 macOS M2 的手动替代构建，复用既有检查及无签名设备编译；接入／授权范围见 `docs/remote-build.md`，不配置签名、付费或对外发布。
- 候选阅读器仍在审查，不得将未经评估的项目直接作为已完成实现。

## 工程边界

- 当前优先修复用户正在失败的实际书源。每批以 App 的搜索、详情／目录、连续正文及换源结果验收；只补齐这些流程实际需要的规则与宿主。原解释器／通用 Java 边界实验保留为开发参考，不继续扩展无实际书源触发的能力，不用开发对照数量替代 App 改善。
- 优先复用有明确许可证的现有 iOS 实现，保留上游版权和许可证；记录选用的精确提交。
- 兼容性以规则输入、预期输出和完整阅读流程为依据；成功导入 JSON 不等于书源可用。
- 必须区分本地规则测试、iOS 构建、签名安装和真机验收，不用其中一个代替另一个。
- 不内置书源聚合或书籍内容；样例使用项目生成的数据，不包含用户凭据。
- 书源脚本视为不可信输入，新增宿主 API 时明确网络、文件和超时边界。
- 设备签名、证书和账号配置由本地或获授权的构建环境提供，不提交真实配置。
- 用户要求全部兼容完成后才推送安装包。已知兼容缺口、必要原版对照或完整回归仍未完成时，构建产物仅供内部验证；不发送中间包，也不要求用户刷新微信收包上下文。不得以静态无发现、样本通过或设备编译通过替代完整兼容验收；完整 Java／Android 差异与真机依赖须如实保留。

## 工作流

先读本文件和 `ROADMAP.md`，涉及安装、功能和构建再读 `README.md`。实现前更新源码评估和验证计划，源码与必要测试通过后同步进度；环境无法完成的检查必须保持未验证。

验证入口：`bash scripts/check-import.sh` 直接编译纯 Swift 导入模块、检查程序和审查工具，并运行独立断言。当前 Command Line Tools 没有 XCTest，SwiftPM 也无法加载 manifest；此入口不依赖它们，不能代替 iOS 构建和真机验收。运行时数据保留原始规则字段；批量导入按 `bookSourceUrl` 去重，同包内后项覆盖前项，损坏项必须报告原始行号。
