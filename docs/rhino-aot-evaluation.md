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

先为确实需要的基础库接口选取有许可的真实实现或平台绑定并对照原输入；不以无操作锁、空规范化／比较结果或放行权限占位换取编译成功。随后才验收原 ClassShutter／WrapFactory、共享作用域／缓存、宿主回调、UTF-16、CPU／内存及异常恢复。不得修改既有原参考输入／期望、生产预算或把默认 JVM 输出冒充原阅读。

运行链变更前仍需完成依赖及原输出评估，独立核对 iPhone SDK 编译／链接、iOS 27 设备和宿主 UI。当前结论是需要继续适配和验证，不是可直接移植或不可完成。
