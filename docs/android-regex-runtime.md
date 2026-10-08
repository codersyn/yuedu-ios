# Android 正则运行桥

core-36／a36669a 已通过 [完整现代构建](https://codemagic.io/app/6ac379190c739db2611bd261/build/6ac7c0ec546ce6236cec9af0)：105 组阅读／实际 WebKit、真实阅友样本、SwiftPM manifest、iPhone 原生正则交叉构建和设备链接全部成功。此前 pkgdata.cpp 的 system() 被 iOS SDK 禁止，原因是交叉构建错误编译了设备端命令行工具；修复仅在 iOS configure 关闭 tools，由既有 macOS cross-build 的 pkgdata／icupkg 打包固定数据，并记录构建指纹。原 configure／Makefile 前后计划和 Mac 原生桥已复核，运行算法、原输入、许可和执行预算不变。内部非空无签名 IPA 未下载／发送；其余 Java／Android API、ART、签名安装和 iOS 27 真机保持未验。

## 依据与依赖决策

按 `StringRegexAndroidReference.lock.json` 固定的 Android 16 Pattern／Matcher／JNI 和 ICU 76.1 执行。原 261 项正则输出（38 项 Android 差异）及 154 项 fastSplit 不修改。匹配内核保留 Unicode 16、原 unknown-escape 标志、完整 matches、UTF-16 捕获偏移和未配对字符。上层拆分、替换模板和返回对象按原 Java 实现，不直接采用 ICU replace／split 或 JS RegExp。

现有 Foundation 正则没有可固定的系统 ICU 版本、全部 Android 标志及原异常信息，不足以完成这一范围。选用固定 ICU 76.1 原源，构建期校验官方归档，在项目构建缓存编译并静态链接；不运行 JVM、不从 `.tmp` 读取生产依赖、不在设备下载代码。完整许可随源码锁和应用保存，ICU 符号单独命名，避免与系统 ICU 混用。

Java 上层移植与 native 错误描述分别保留原 GPL-2.0-only／Classpath exception 和 Apache-2.0 的版权、完整条款及修改声明，见 `Vendor/AndroidRegex/`；不因 Swift／JS 重写而去掉原许可。后续交付提供对应源码及构建脚本，当前只做私有内部验证。

2026-10-08 00:23 只读核对 [官方发布](https://github.com/unicode-org/icu/releases/)、[安全政策](https://github.com/unicode-org/icu/security)、[原版许可](https://raw.githubusercontent.com/unicode-org/icu/release-76-1/LICENSE) 和 [正则资源说明](https://unicode-org.github.io/icu/userguide/strings/regexp.html)：项目仍在发布，最新稳定版为 78.3；固定 76.1 用于原 Android 行为。官方安全页没有公开 advisory，不等于确认 76.1 安全；升级／安全补丁须重新原版差分。只暴露内存正则与固定 Unicode 数据，其他 ICU 功能不作为书源 API。

## 实施范围与预算

私有 C 接口管理每个 JS VM 的 Pattern／Matcher。JSStringRef 原始 code unit 进入内核，C 返回数值偏移／状态，JSC 拼接文本。接口在类桥启动后从全局删除；对象通过 WeakMap 管理，不允许伪造指针、任意 native 调用或文件／线程／反射。

这一批范围为 String matches／replaceAll／replaceFirst／完整 split、Pattern 编译／匹配／quote／flags／pattern／matcher／split，以及 Matcher 匹配／组／区域／边界／重置／替换。其余 Java 方法继续明确报引擎缺口。普通原语法／参数错误可被规则恢复，资源超限须被运行时记住，不能被 catch 或返回转换隐藏。

每 VM 上限为每个编译后模式 8192 个 UTF-16 单位、输入 4194304、累计原生对象 4096、捕获组 256、调用 65536、累计输入／扫描 67108864；匹配 heap stack 1 MiB，ICU 步骤上限 100，同时设置 match／find progress 截止回调。单次原生操作截止 100 毫秒、累计原生时间 500 毫秒，另保留原 JSC 0.5 秒 CPU 限制。编译不支持中途回调，进入前保守限制括号／方括号嵌套深度 128，ICU 分配与输入缓冲分配单次 32 MiB、累计 64 MiB；编译返回后复核截止时间。setTimeLimit 的步骤不是严格墙钟毫秒，普通语法异常与资源限制分别处理。

ICU C 接口在进入原编译器前拒绝长度为零的模式，桥使用无捕获的空组表示同一匹配语义；不增加捕获，原空模式输入／输出保持不变。库符号实际后缀为 `_76__yuedu`，与系统分离；构建锁串行处理共享缓存，原源逐字节校验，当前桥按源码／工具链指纹及静态归档校验和复用。

273 项真实原输出包含不变的 261 项及追加 12 项状态，保留合计 41 项桌面差异；原 154 项 fastSplit 单独保持。追加对照发现 Pattern.split 的 fastSplit 会忽略编译标志，原 flags 不吸收内联标志；引用身份、region／reset／边界／捕获状态也分别核对。公开适配仍不是完整 Pattern／Matcher／MatchResult：Stream、函数重载、StringBuilder append 等方法明确报引擎缺口，普通异常仅提供已测元数据，不开放任意 Class 反射。

对象状态批追加 19 项真正原输出，共 292 项正则／状态并保留 46 项桌面差异；toMatchResult 保存当前捕获、UTF-16 输入和偏移，usePattern 按 Android 实际重置匹配游标而保留区域／边界，Matcher.toString 与空输入／失败重置按原输出。快照累计上限 4096，保存的文本及捕获数计入字符串工作预算，超限不能 catch。普通 MatchResult 整数参数按原 Rhino 转换，其他 Java 对象／身份／类反射继续保留缺口。

本机完整回归出现一次正则返回桥 SIGSEGV，系统崩溃栈在 NSArray 转换后的 JSObjectSetPropertyAtIndex。已改用带异常输出与空对象检查的 JSObjectMakeArray，保留原数值元数据、ASCII 描述和原始文本通路；不放宽 0.5 秒。额外固定负向检查证明旧桥受 Array.prototype 的索引 setter 干扰，新桥使用同一输入通过；这一点与崩溃栈分别记录，不把重复 0.5 秒检查未复现当作故障不存在。API 对照为 [WebKit 数组接口](https://github.com/WebKit/WebKit/blob/main/Source/JavaScriptCore/API/JSObjectRef.cpp) 与 [ObjC 转换接口](https://github.com/WebKit/WebKit/blob/main/Source/JavaScriptCore/API/JSValue.mm)，修复后本机完整复验通过，现代设备验证保持待验。

## 验证顺序

后续对象状态批先核对固定原 Matcher／MatchResult：toMatchResult 必须保存当前捕获、UTF-16 输入和偏移，后续 find／reset 不得改快照；未成功匹配时按原版抛普通异常。usePattern 按实际 Android resetForInput 的区域／边界和游标语义对照，不套用桌面实现或文档描述。Matcher.toString 核对匹配前／后／失败／重置的确切文本；null 输入／reset 的异常类别也要先冻结原输出。新夹具与现有 261／12／154 分开保存，先原 Rhino，再实际 JSC、生产动态头／两章与 catch 失败分类；快照的累计分配和输出超限沿用字符串预算，不能被脚本隐藏。

1. 校验归档／许可，核对原生编译、未知 escape、整串回溯、捕获／区域、Unicode 16、代理对及未配对字符；检查错误／取消／内存／步骤边界。
2. 实际 JSC 重跑不变的 261／154 项，含异常元数据、String／String[] 类型、身份和模板；追加普通错误后恢复、私有接口隔离、输入／对象／扫描／输出超限及 catch 保留。
3. 正式 ScriptRuntime 动态头、搜索／详情身份／目录／不同两章、失败分类，完整回归、实际 WebKit、iPhone 类型检查及设备编译。
4. 原参考、当前 Mac、现代 CI、ART 和 iOS 27 真机分别记录。全部兼容与必要真机验收前不发送安装包。

SwiftPM 的 LegadoReader 产品也须显式依赖 CAndroidRegex 系统模块，并按 macOS／iOS 分别链接相同校验构建的私有静态归档；不能只在直接 swiftc 脚本接通新模块。使用前在项目根目录运行 `python3 scripts/build-android-regex.py --target mac` 或 `--target ios`，共享归档仍来自 `.build/android-regex/`，不是临时测试目录。当前 Mac 不能加载原 PackageDescription，manifest 与该产品的现代工具链验收须独立保留；完整 Xcode 的设备构建增加 dump-package 检查，不据此宣称 SwiftPM 产品已完成编译／链接。
