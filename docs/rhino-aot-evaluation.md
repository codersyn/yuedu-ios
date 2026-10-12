# 原 Rhino 独立编译评估

2026-10-12 首轮实验没有生成可运行的 C 产物。生产仍使用现有 JSC／原生类桥；本评估不代表原解释器、完整 Java／Android 或 iOS 已接入，也不改变兼容完成前不发包的条件。

## 固定范围

- 既有固定 Rhino 1.8.1，SHA-256 `98a06d42bdd69da15bf9c2a7812b4cfe648ca9e64fe8baaeb502a32b0ed2c8ac`。
- TeaVM 0.16.0；官方 [发布记录](https://github.com/konsoletyper/teavm/releases/tag/0.16.0) 描述 C 后端反射及 macOS 支持，[C 后端说明](https://www.teavm.org/docs/c-backend/getting-started.html) 明确运行时仍需逐平台适配，不据此推断 iOS 已受支持。
- 官方 [反射策略](https://www.teavm.org/docs/runtime/compiler-extensions.html) 需要明确允许成员、按名称查找的类及 Proxy 接口；没有任意类动态载入的默认保证。编译器类库是自身 Java 类库实现，不能视为完整 JDK／AOSP。
- 实验在 `.tmp/rhino-aot-proof/`；临时 Maven 3.9.9 归档经官方 SHA-512 校验，Maven 仓库限制在该目录。没有全局安装、生产依赖、Vendor、CI 或签名变更。
- `teavm-maven-plugin-0.16.0.jar`／`teavm-classlib-0.16.0.jar` 的本次 SHA-256 分别为 `1a030e4436124d184ec3aaeff49672c0a3213bd1d46b371cf2c16e5b6e72c5e0`／`329fd2a9cfb3afb453070cb97c12adb5c0ee7b0d943b357188d7dbf9c6bf3dd5`；编译插件 class-file major 为 61，可由本机固定 JDK 17 执行。

## 实际结果

最小自产入口只创建 ES6／解释执行 Context，初始化标准对象，求值数值、中文长度、函数 name 和密封父对象继承。相同编译后的 Java 主类在固定 JVM 的输出为 `[3,2,"hello",[4,3]]`。没有加载真实书源、账号、文件宿主或完整原阅读包装层，不作为包装语义验收。

TeaVM 的 `targetType=C` 在依赖分析阶段退出 1，共 44 条缺失 API 诊断，去重为 13 类：

|缺失类／成员|诊断条数|
|---|---:|
|java.util.concurrent.locks.StampedLock|24|
|Math.multiplyHigh(long,long)|3|
|Normalizer.Form 的 NFC／NFD／NFKC／NFKD|3／2／2／2|
|TimeZone.toZoneId()|2|
|Collator／Normalizer／AllPermission|各 1|
|Locale.forLanguageTag(String)|1|
|SecurityManager.getSecurityContext()|1|
|AccessControlContext.checkPermission(Permission)|1|

保留 `compile.log`、相同源码 JVM 输出和临时源码／配置。没有继续编译或运行未通过依赖分析的 C 产物，诊断也不代表所有源码缺口；修复这 13 类不证明后续反射、库、原包装和设备运行都能通过。

## 后续验收边界

multiplyHigh 独立检查点已完成：固定 [TeaVM 0.16.0 TMath](https://github.com/konsoletyper/teavm/blob/0.16.0/classlib/src/main/java/org/teavm/classlib/java/lang/TMath.java) ，原文件 SHA-256 为 `ea4e4b02fdb9f73888b04b2bc7f12a0ab2c84a7efcacd69866335456b0dd7f8d`，保留原 Apache-2.0 头；临时 overlay 只增加真实 signed multiplyHigh。1121 组边界／随机输入的独立大整数期望、JDK Math／自产实现和实际 C 输出一致，校验值 `1879183874587761811`。故意错误结果在 JVM 退出 1、C 退出 -6，原输入不改；C 使用 -O2／-fwrapv／-fno-strict-aliasing 维持 Java 溢出语义，生成器的 49 条警告保留。

初次 overlay 未生效的实际 classpath 显示原类库优先，调整仅实验加载顺序后最小算术程序真实编译成功（128 类／1364 方法）。完整 Rhino 的相同入口再分析仍退出 1，缺失诊断从 44／13 类降到 41／12 类，三条 multiplyHigh 缺失消除，尚无可运行 Rhino C 产物。临时配置、原 source／overlay／输入哈希及成功／失败日志保留；诊断减少不代表解释器或 Java／Android 接通，生产依赖和 CI 配置未因此变更。

官方 [OpenJDK Mobile iOS Zero 说明](https://github.com/openjdk/mobile#build-static-image-for-ios) 另行只读评估，固定提交 `c1ed06aaef34c8dccf71e236d1ffa20918a77cfb`。README 的 JDK 24 指引与实际 [version-numbers.conf](https://github.com/openjdk/mobile/blob/c1ed06aaef34c8dccf71e236d1ffa20918a77cfb/make/conf/version-numbers.conf) 不一致：源码为 JDK 28／class-file 72，可接受 boot 26／27／28；不可按旧说明执行。官方路线需要 iPhone SDK、libffi／cups 等独立构建，源码有路线不等于本项目已成功编译、链接或 iOS 27 验收。未安装全局依赖、下载 support 二进制、替换生产引擎或改现有工作流；JDK 与 Android 标准库差异仍必须独立对照。

先为确实需要的基础库接口选取有许可的真实实现或平台绑定并对照原输入；不以无操作锁、空规范化／比较结果或放行权限占位换取编译成功。随后才验收原 ClassShutter／WrapFactory、共享作用域／缓存、宿主回调、UTF-16、CPU／内存及异常恢复。不得修改既有原参考输入／期望、生产预算或把默认 JVM 输出冒充原阅读。

运行链变更前仍需完成依赖及原输出评估，独立核对 iPhone SDK 编译／链接、iOS 27 设备和宿主 UI。当前结论是需要继续适配和验证，不是可直接移植或不可完成。

## Java 对象相等与 UTF-16 互操作检查点

2026-10-12 固定原包装的 42 项 Boolean 输入重跑输出逐项相同。两个分别 new 的 Boolean(true) 原结果 a===b 为 false、a==b 为 true；固定 [ScriptRuntime.eq](https://github.com/mozilla/rhino/blob/Rhino1_8_1_Release/rhino/src/main/java/org/mozilla/javascript/ScriptRuntime.java#L3961) 对两 Wrapper 解包后比较原值，是 LiveConnect 的实际扩展。现代 [ECMAScript 同类型相等](https://tc39.es/ecma262/multipage/abstract-operations.html#sec-islooselyequal) 则先走严格相等；实际 JSC 独立对象／Symbol.toPrimitive 探针同样证实不同对象的 ==／=== 都为 false，Number 转换才调用钩子。不能用缓存同一对象破坏 new／===，或仅添加 booleanValue 就声称完整类型兼容；原解释器或完整运算语义仍是必要检查点。

原源文件 SHA-256：NativeJavaObject.java 为 30390507acb74e6c1cd56c3345763dfdf87e9a55ff926a2779578fe6cdcbccbb，ScriptRuntime.java 为 c1b73cf6c5aa988e80eec8e65d90de34dee01a6e2b44028d0c60e60716a716f3。原数据与 JSC 结果保留于 `.tmp/java-equality-52/`，不计生产 Boolean 已实现。

真实 Java／C 规范化互操作已独立运行 28 组 String 输入和非法格式／指针；空字符、未配对代理字符及补充字符不修复或丢失，故意错误退出 -6，不能输出 PASS。实际生成代码表明 TeaVM char[] 每项 32 位，不能直接当 ICU UTF-16 指针；修正为真正 16 位 short[]，并依据生产 YRResult.kind／value 提取结果。初次布局／返回签名的链接失败日志保留，49／50 条生成警告不抑制。源、C 桥和配置摘要在 `.tmp/rhino-aot-proof/toolchain/normalizer-interop-check.json`。

这只证明已测原始数据互操作，并未实现 java.text.Normalizer、CharSequence 任意回调、GC 压力或完整 Rhino。全引擎仍是 41 条／12 类缺失，没有新的完整 C 或 iOS 成功声明，生产运行链与云端配置保持原样。

2026-10-12 23:02 原 String-only TNormalizer 实验通过真实 C 的同组 28 输入和格式／指针拒绝，故意错误退出 -6；非 String CharSequence 与 isNormalized 明确抛 UnsupportedOperationException，不以空实现代替。真实 overlay 进入完整 Rhino 依赖分析后仍退出 1，缺失由 41／12 类变为 31／7 类：StampedLock、Collator、AllPermission、TimeZone.toZoneId、Locale.forLanguageTag、SecurityManager.getSecurityContext、AccessControlContext.checkPermission。Normalizer 的已用字段／String 路径不再缺失，但完整 Unicode corpus、GC／线程压力、任意 CharSequence 和完整解释器仍未通过。实际源／配置／overlay 摘要在 normalizer-overlay-check.json；生产与工作流未更换。
