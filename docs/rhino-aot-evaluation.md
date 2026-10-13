# 原 Rhino 独立编译评估

2026-10-13 22:11 原 Rhino 实际 C 日期 168 组、固定原包装 Boolean 42 组和共享域 116 项／173 次分别与各自原 JVM 一致，各连续 5 次；共享域完整 -O2 也同样通过。实际线程 CPU 7 项和明确时钟失效各 5 次、三条负例通过，已保存开发入口；不改生产预算。原 Map 82 项静态 JVM 已匹配，C 正在编译。完整包装、Java／Android、宿主、缓存／GC、生产和 iOS 仍未验，不发包。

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

该阶段只证明已测原始数据互操作，尚未实现 java.text.Normalizer、CharSequence 任意回调、GC 压力或完整 Rhino；当时为 41 条／12 类缺失。后续检查点见下，生产运行链与云端配置保持原样。

2026-10-12 23:02 原 String-only TNormalizer 实验通过真实 C 的同组 28 输入和格式／指针拒绝，故意错误退出 -6；非 String CharSequence 与 isNormalized 明确抛 UnsupportedOperationException，不以空实现代替。真实 overlay 进入完整 Rhino 依赖分析后仍退出 1，缺失由 41／12 类变为 31／7 类：StampedLock、Collator、AllPermission、TimeZone.toZoneId、Locale.forLanguageTag、SecurityManager.getSecurityContext、AccessControlContext.checkPermission。Normalizer 的已用字段／String 路径不再缺失，但完整 Unicode corpus、GC／线程压力、任意 CharSequence 和完整解释器仍未通过。实际源／配置／overlay 摘要在 normalizer-overlay-check.json；生产与工作流未更换。

## 锁与权限下一检查点

2026-10-12 23:36 固定原 ThreadSafeSlotMapContainer 实际需要读锁、写锁、乐观读取、版本校验与锁状态。固定 TeaVM TThread／TObject 使用协作线程、事件队列和可暂停的 monitor／wait；直接阻塞 POSIX 线程可能使等待方无法交还执行权，不能据此补接口。实验先以真实 monitor／wait 和版本状态适配原 Rhino 已用方法，核验固定 JDK 的共享读、互斥写、失效 stamp、读计数溢出、错误解锁和中断恢复，再编译实际 C 并验证等待／唤醒与竞争。只允许已验的内部锁范围，不宣称完整 StampedLock API 或原生多线程安全；未支持方法保持明确缺口。

原固定 OpenJDK StampedLock 用于语义对照而非复制实现；原 GPL-2.0-with-Classpath-exception 文件只存临时目录。TeaVM／Rhino 的固定源码、许可头和 SHA-256 保留在 runtime-sources/manifest.json。权限路径另核对实际权限域，不能通过允许所有 checkPermission 或禁用原类访问限制消除诊断。真实 C 正／负路径和完整依赖重新分析通过前，不改变生产、CI 或设备交付状态。

2026-10-12 23:56 锁检查点完成独立开发回归。固定 JDK 与真实 monitor 实现的同组 564 断言通过，包括 260 读计数、跨线程共享读、独占写、失效 stamp／错误解锁、非所有者释放、读／写等待中断恢复及 7 个竞争线程的 180 次写入。初次真实 C 在等待中断后抛 IllegalMonitorStateException；独立监视器输入进一步复现原 TeaVM 的预中断不抛异常、回调不恢复线程／重入所有权。局部修补保留原 Apache-2.0 头，先重新取得原 monitor 计数和线程再递交异常并清除中断状态；没有放弃原失败断言。

正式自产输入、源码锁及固定源 patch 已保存到 `Tests/RhinoAOTTests/`。`scripts/check-rhino-aot-locks.py` 从新目录完整运行原版失败、修补后同一输入、固定 JDK、JVM 及实际 C；7 项 monitor 和 564 项锁各连续运行 5 次成功，故意错误均非零且无 PASS，72／77 条生成警告不抑制。固定源 patch 与修补后完整 SHA 都校验，Maven 只离线访问项目临时开发仓库，不读取用户 Maven settings 或安装组件；全部结果写入本次独立目录。

完整 Rhino 的重新依赖分析仍退出 1：24 条 StampedLock 缺失已消除，剩 7 条／6 类，即 Collator、TimeZone.toZoneId（两条）、Locale.forLanguageTag、AllPermission、SecurityManager.getSecurityContext、AccessControlContext.checkPermission。正式锁回归不等于完整解释器成功；未实现的 StampedLock 方法、协作线程之外的原生线程、完整 GC／资源预算、宿主包装和 iPhone 验收继续保留。最新实验摘要在 lock-monitor-check.json，未改生产或现有云端流程。

运行已核验入口时传入现有工具的绝对路径：

```bash
python3 scripts/check-rhino-aot-locks.py \
  --java-home /absolute/path/to/jdk-17 \
  --maven /absolute/path/to/apache-maven-3.9.9/bin/mvn \
  --repository /absolute/path/to/yuedu/.tmp/rhino-aot-proof/repository \
  --source-cache /absolute/path/to/yuedu/.tmp/rhino-aot-proof/toolchain/runtime-sources
```

工具和固定源码须已经准备；缺少缓存或哈希不一致会停止，不自动下载或改变系统。仓库写入范围限定为当前项目 `.tmp/`。

## 时区与权限后续核对

固定 TeaVM 0.16.0 TPermission.checkGuard 原方法体为空，SecurityManager／AccessControlContext 本身也只有空类。它们自身不能作为不可信书源的安全边界；原阅读 ClassShutter／WrapFactory、宿主 API 限制及资源隔离必须独立保留和验收。初次按普通 JDK 推断还需要补齐完整权限域，后续核对固定 Android 16 原源码后已修正：Android 原 System.getSecurityManager 恒为 null，非 null 的 setSecurityManager 抛 SecurityException；Permission／AccessControlContext 明确是旧兼容 API，不能按桌面 Java 行为作兼容期望。原版的空方法与未经对照的占位必须区分，不能仅凭类名齐全认为具备沙箱。

Android 原 AllPermission 的 name 为空、actions 为 null、equals／hashCode 继承 Object 身份，与 [JDK AllPermission](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/java/security/AllPermission.html) 的名称／动作／相等行为不同，不能直接接入默认 JDK 结果。原固定 API 的行为研究不授予书源权限；源与摘要在 android-security-sources/manifest.json，尚未替换生产。候选 TSystem 的实际源／字节码则每次 new 空管理器，这是需先纠正的明确差异；下一实验按原 Android 的 null／拒绝安装语义，并保留原宿主与包装层检查。

下一时区实验先对照固定 TimeZone.toZoneId 的 ID／SHORT_IDS、缓存、setID 失效及默认域代理，再独立编译实际 C 的明确时区输入。只添加真实解析和有界已测方法，不用固定返回 UTC 消除诊断；系统时区检测、全部时区数据库／Android 与 iPhone 行为另验。Locale 的语言标签不能只按连字符切开，Collator 不能直接按二进制字符串比较；在完整原对照前保持明确缺口。

2026-10-13 00:43 时区开发检查点的 17 个明确 ID／三个时点共 51 个偏移，JVM overlay 与固定 JDK、实际 C 输出逐字一致；23 断言覆盖缓存、setID 失效及四类非法 ID，故意错误 JVM 1／C -6，149 条生成警告保留。完整 Rhino 仍退出 1，缺失由 7 条降为 5 条：Collator、Locale.forLanguageTag、AllPermission、SecurityManager.getSecurityContext、AccessControlContext.checkPermission；没有完整 C 解释器。旧映射配置、默认时区代理、全库／历史数据、系统检测及 iPhone 尚未验，摘要在 timezone-check.json，不计生产 TimeZone 完成。

2026-10-13 07:32 原 Android System 两个方法按完整方法体／固定 SHA 提取到独立命名空间，对照 null 读取、null 安装和非 null 拒绝；JVM 原方法与实际 C 输出一致，故意错误 1／-6、48 条警告保留。替换错误的 new 空管理器后完整依赖分析仍是上述 5 条，因为分析器仍解析旧兼容 API 声明；不会把这些方法声明的修补当作获得沙箱能力。下一步先固定原 Android AllPermission 的空名／null 动作／身份相等、SM.getSecurityContext 与 ACC.checkPermission 的实际旧 API 行为，再实现已用方法；默认 JDK 的权限对象输出不作为 Android 期望，ART／原包装与所有安全边界继续独立验收。

旧权限对象实验的固定原 Android 同输入 JVM 已通过，但初次真实 C 正例退出 -6，生成代码显示 ProtectionDomain[] 的缺失类型使 null 构造参数变为 ClassCastException；失败保留，不计该组通过。完整 Rhino 依赖分析另已降到 Collator／Locale 两条，仍未链接运行。下一步先对照固定 Android ProtectionDomain 的全部公开方法与原构造语义，修正真实类型映射，再重跑同一正／负输入；未用 CodeSource／权限集合／Principal 及完整包装、ART、沙箱均保持未验。

2026-10-13 07:47 旧权限对象与 domain 的选定构造检查通过：固定 Android 五个原类仅重定位命名空间／必要 imports，原方法体保留；原 JVM、自产 JVM 与实际 C 正例逐字一致，故意错误分别退出 1／1／-6，无 PASS。补齐真实 TProtectionDomain 与构造参数映射后，原 null 构造失败路径仍保留于旧日志，51 条警告不抑制。空名／null actions／Object 身份、原 getSecurityContext／checkPermission、domain null 方法、两种全 null 构造和 domain 数组已测；非 null 的 CodeSource／权限集合／Principal、其他 ACC 构造、原包装／ART／沙箱未验。完整 Rhino 再分析仍退出 1，仅剩 Collator／Locale；摘要为 android-legacy-check.json。

下一排序实验以固定 Android java.text.Collator 的 ICU 常量映射和原 Rhino 的 IDENTICAL／CANONICAL_DECOMPOSITION 调用为依据，复用已固定的 ICU 76.1；原方法绑定 ICU4J 仅用于开发参考，实际 C 绑定相同版本 ICU，原 UTF-16／NUL／未配对字符与正负排序、无效配置、故意错误分别核验。先限定原解释器已用的比较接口，不把全部 CollationKey／规则构造、语言扩展或设备能力算完成。

2026-10-13 07:55 排序开发正例通过：固定 Android Collator／RuleBasedCollator 原方法以明确 namespace／ICU4J 绑定执行，11 个明确 locale、20 对 UTF-16 输入、5 个 strength 输入与 2 个 decomposition 输入的 2200 行输出，实际 C ICU 76.1 逐字相同；配置／空参数拒绝和反向／自比较检查通过，故意错误 JVM 1／C -6，72 条警告保留。完整 Rhino 重分析仅剩 Locale.forLanguageTag 一条，仍退出 1；不是完整 C 引擎、全部 Collator 或生产验收。

语言标签开发参考已固定 Android 16 Locale 与 11 个原解析类；SDK 新旧 ISO 代号分支明确参数化，不伪造 VMRuntime，完整原方法仅通过 namespace／元数据绑定执行，不计 ART。390 项原新／旧 profile 已通过，固定 ICU 76.1 未适配语法的字段投影有 155 项差异，主要涉及变体大小写／顺序、历史标签前缀、旧代号和日／泰兼容扩展。ICU 官方 source JAR SHA-256 与原许可已核验；临时采用完整 BCP 47 解析器并逐项适配这些实际差异，禁止仅切割连字符或直接把 ICU 原输出作为 Android 期望。下一步复核字段、扩展、原 toLanguageTag／toString 方法，再编译真实 C；全部 Locale API／排序扩展／设备未验。

2026-10-13 08:08 标准 java.util.Locale 调用的 390 项字段／扩展／toLanguageTag／toString 实际 C 与原 modern SDK 参考逐字一致，null 拒绝和故意错误 -6／无 PASS，202 条警告保留。首次 97 项差异和 ICU 基线 155 项保留；大小写／重复／顺序、长语言 extlang、whole-tag 历史映射、modern ISO 和日／泰兼容扩展已按原输入校准。ICU 私有空表使用真实不可修改 emptyMap，所有非空表仍是 TreeMap／公开 keys 不可改，不补空 SortedMap 接口；Utility.sameObjects 仅内联其原引用相等体。源 JAR／原许可／原与修改源码 SHA 记录于 locale-overlay-check.json。全部 Locale API、legacy 运行模式、内存／时间及 ART／iOS 未验。

2026-10-13 08:08 完整 Rhino 同一源码两次稳定复现 C 编译器越界；-e 堆栈指向 CoroutineTransformation.collectSplitInstructions 的 livenessAnalysis.liveOut。源码显示转换前只缓存原 N 个块，prologue 把原块 0 的指令移至新块 N，随后却用 N 查旧 liveOut 数组；日期构造第一块的异步 initClass 触发。下一修补保留真实活跃变量，把新 continuation 的查询映射回原块 0，原块 1..N-1 不变；禁止捕获越界／返回空活跃集合／禁用协作线程或原日期调用。先用同一最小 IR 重现与修补对照，再以单独开发编译器仓库重编完整引擎，原官方 JAR 不改。

2026-10-13 08:29 协程检查现已固化到 CompilerCoroutineCheck.java／Coroutine-liveness.patch／CompilerReference.lock.json，入口为 scripts/check-rhino-aot-compiler.py。新目录正式运行 10 组 int／long／float／double／Object 与一／二块输入，各检查 SSA 的初始／恢复来源、真实保存签名和状态入口，连续 5 次成功；原一／二块均越界，故意错误退出 1／无 PASS。原源码与 4 个开发 JAR、零上下文修补／修补后源码逐个 SHA 校验；故意传入修改后的源／编译器均在执行前拒绝。它不调用 Maven／网络或用户配置，也不代替真实 C／原包装／宿主／预算／iOS。

2026-10-13 08:29 独立开发编译器仓库只替换 CoroutineTransformation 的真实修补类，官方仓库与原 core JAR 保持原哈希；完整 Rhino 生成退出 0，1202 类／11052 方法、57.26 秒。随后 Clang 退出 1，136 警告与 11 错误保留：Double／Float 的 isnan／isfinite 函数地址、Integer／Long 各三种 unsigned 入口、ClassInfo.h。没有运行失败产物，不计 JVM／C 输出一致。正进一步核对反射注册是否暴露原 Java API 不存在的 TeaVM 公共内部方法，并为真实 intrinsic 方法研究可调用入口；禁止删除原允许方法、伪造头文件或用默认返回值补函数。

运行编译器独立回归：

```bash
python3 scripts/check-rhino-aot-compiler.py \
  --java-home /absolute/path/to/jdk-17 \
  --repository /absolute/path/to/yuedu/.tmp/rhino-aot-proof/repository \
  --source-cache /absolute/path/to/yuedu/.tmp/rhino-aot-proof/toolchain/runtime-sources
```

反射下一检查点：固定 Android Object 原公开构造／方法不含 TeaVM 的 getObjectClassInfo／monitor 辅助入口；临时 policy 只按原 Object 公开 API 登记，保留原数值 API，不把内部 helper 暴露为标准 Java。C 反射生成器当前直接取 intrinsic／Import 的函数地址，浮点宏及内联 unsigned 运算没有可寻址函数；临时修补为这些真实静态方法生成原 C AST 调用的 relay，返回值、参数签名和原元数据保持。不手写空头或恒定函数，不删真实原方法；尚未验证完整 C 编译、数值异常与反射调用前不算该检查点完成。

2026-10-13 09:34 数组元素边独立检查正式固化：原 TypeInferer 仅按普通后继启动传播，直接只有元素边的 16 个一／二维基本／对象数组被原实现错判；修补真实传播条件，原源 EOF／SHA 保留。--arrays 新目录的原普通／double 组失败，16 组连续 5 次通过，故意错误／改源拒绝，无输入或期望修改；原协程 10 组新目录通过。初次 difflib 因原源无终止换行生成非法末尾 hunk，已保留失败并保持原 EOF 后复验。该证明不等于完整日期已修复。

2026-10-13 09:34 临时反射 relay 使用真正 C AST 调用，引用真实全局 call-site，并分配／释放原 ShadowStack、登记引用参数；普通实例 intrinsic 的 intern 函数也有真实入口。缺失 ClassInfo.h／浮点宏／unsigned／intern 及 relay 自身位置／ShadowStack 编译错误已消除，未运行数值反射或验收零除。最新全文件 syntax-only 仍退出 1，24 日期错误／2190 警告保留。前阶段 makeTime／makeDate 的数组取值为 DOUBLE，但最终声明有指针／数值冲突；源码两阶段与 AST 身份诊断已核对，重复 VariableExpr 计数为 0，不按该猜测修补。继续追踪声明重排与类型，禁止强转／删函数／关闭线程；临时诊断不接入正式源码。

数组检查沿用同一入口，增加 --arrays，原源码缓存改为提供 TypeInferer.java 的目录；详见 Tests/RhinoAOTTests/README.md。

日期类型下一检查点：最新原 IR 已显示 Fiber.popObject 擦除数组静态类型，随后 `data ... as double`／double 取值却被 TypeInferer 推为 OBJECT_ARRAY，并被 ShadowStack 错当引用。先冻结 Object 输入／真实 popObject 方法签名、直接／unwrap 的 8 类共 32 组输入；按取值 opcode 确定原始数值类型，引用边仅保留可知的数组维度。必须保留既有 16 组输入及原失败，验证新旧修补、完整 C 编译与真实日期结果；不强转指针／关闭 GC 或协程。当前仍为进行中。

2026-10-13 12:36 32 组独立输入在原实现失败为 OBJECT_ARRAY，累积修补连续 5 次、double 4 组、旧 16 组和两种负例通过；冻结输入、修补和原源 SHA，修改原源明确拒绝。三个入口默认／--arrays／--erased-arrays 各新目录通过，旧输入不改。完整同一最小 Rhino 生成 57.447 秒通过，语法检查 0 错误／2175 警告；原日期 24 条错误保留。真实 C 正在链接，不以语法成功替代运行。

2026-10-13 12:41 链接 238.8 秒退出 0，最小实际 C 1.28 秒退出 -6；callsites.json 逐项解码确认 VMBridge 初始化路径，原 JVM 同输入仍输出 [3,2,"hello",[4,3]]。已核对实际 VMBridge 字节码、开发反射声明与生成类缺失，下一步只增加真实类保留，不替换初始化逻辑。168 组自产 UTC 日期原 JVM 输出冻结，C 尚未运行。

2026-10-13 13:03 反射传播开发修补以真正 PreciseDependencyAnalyzer／DependencyNode 运行 4 组早晚发现／短长重载及未允许类隔离，自产 native 方法仅为图声明，无运行时实现；原普通／长重载失败，修补连续 5 次、长重载 2 组、负例和改源拒绝通过。按官方 POM 冻结 20 JAR 闭包，缺失开发 ASM／extension API 的初次窄 classpath 失败保留。原 Proxy.getProxyClass 方法缺失已显现；临时 classlib 只新增真实已生成类表查询，未知组合仍失败，代理生成、构造器、ClassLoader 和原输出尚未验收，不计完整代理支持。完整依赖与 C 生成 -Xmx4g 3:03 分钟通过，-O0 33.97 秒链接成功；实际最小脚本 1.19 秒 -6，最后为原 main finally 重抛，需临时异常诊断查根因。168 日期 C 尚未运行，原输入不改。

2026-10-13 13:23 ScriptableObject 原静态初始化必须反射 getExternalArrayLength；缺元数据的原 NoSuchMethodException 经 C 原调用位置核对，补该方法而不改初始化逻辑。同时允许按名检查实际 ContextFactory；初次参数 API 名称拼错已保留并按固定 IntrospectMethod.parameters() 校准。未加原生诊断的 C 32.5 秒链接退出 0／2604 警告，最小求值与原 JVM 逐字一致且连续 5 次成功。开发编译器另以原 JAR 合并正式修补，移除 Coroutine／Decompiler／Optimizer 诊断及 policy 打印；日期原源码及期望不改，重新生成正在进行，旧成功不代替新编译器或 168 日期验收。

编译内存下一检查点：原 AstDefinitionUsageAnalysis 为每个图节点保存稠密用法 ID 的 IntHashSet，完整编译已在 2 GiB 失败。临时 BitSet 仅替换该已访问集合，保留定义传播、异常／spill 结果；32 组原输出 2048 行一致，5000 定义在 64 MiB 原 OOM／新实现通过且只有最终赋值流向 return。下一步在原 2 GiB 下完整重编日期并核对 C 结果，不改任何生产／脚本资源预算，也不以小例替代完整构建。

2026-10-13 13:37 168 UTC 日期原输入／期望正式固定；新目录日期入口校验原 JAR／输入、原 JVM 5 次／负例及两份单独 C 二进制各 5 次／负例均通过。错误二进制 SHA 和不完整参数在执行前拒绝。该入口只验证提供程序的输出，明确 rebuildVerified=false。稠密集合修补的正式新目录 32 组／2048 行原输出连续 5 次一致，原 64 MiB 大输入 OOM、新通过、故意错误及改源拒绝；初次脚本 classpath 索引错误已保留并改正，未改测试输入。完整默认 2 GiB 重建 2:32 分钟通过，C -O0 22.39 秒链接 0／2604 警告，日期两端和负例重新通过。仅开发构建内存改善，不改应用脚本预算；没有 -O2／原包装／iPhone 成功证据。

2026-10-13 13:57 原包装层下一检查点：固定 6 个原 Kotlin 文件重新编译，62 个原 JavaAccess 输出通过；旧 42 个 Boolean 脚本完整保留，以相同 ClassShutter／WrapFactory／Map feature 的可信静态入口执行原 JVM，逐项匹配既有输出。首次 C 分析缺 java.io.ObjectInputStream；采用固定 JDK 17 jmod 的完整真实 stream／接口／嵌套类字节码，不改写方法、不加空类型，62 个类及原 jmod 摘要保存。它只用于原安全类型守卫，不验收序列化／JNI，Android／Okio 仍仅元数据。临时一次诊断与原构建重叠、JAR 更新导致旧构建 ZipException，失败保留；两任务结束后恢复已核对 v12 完整缓存，正在单独重新构建，不把并行输出或诊断生成计为验收。原 NativeJavaTopPackage 懒加载／init 反射范围已核对，C 输出尚未检查；包装、生产和设备保持进行中。

2026-10-13 21:29 包装 C 检查点实际通过：固定 42 个原脚本、类型／身份／异常类别逐项与原 JVM 相同，连续 5 次；最终二进制 SHA-256 为 b5a2ba7ff2950f8d8d10c70441348fc9b1a8bd31f55a8d04ed8ad640ad5d3d3b。编译使用完整真实 JDK 守卫类字节码，不加空类；原 ClassShutter／WrapFactory 不改。实际 TClassLoader 的登记类查询、NativeJavaTopPackage／RegExpImpl 原反射入口和原四份消息资源进入临时链。序列化、动态类装载／父加载器、完整 Proxy、Android／Okio 行为、全 GC／预算仍未验；本组成功不能替代它们或应用接入。

C 控制字符生成原先把 C1 字符写成非法 universal-character-name；只对 C0／DEL／C1 使用三位 octal escape，原转义和其他 BMP 输出保留。正式 `scripts/check-rhino-aot-literals.py` 锁定原源码、修补、4 JAR 和原检查输入，原编译必须失败；修补后的 63488 个非 surrogate BMP code unit、NUL／引号／反斜杠及 256 字符分段实际 -O2 C 连续 5 次，故意错误退出 -6／无 PASS。它不测试 surrogate 的 numeric-string 路径或全引擎 -O2。

共享作用域下一检查点保持原 116 项／173 次输入和 expected 不变，将已校验的原 ScriptBindings 和 getRuntimeScope 原方法装入开发 JAR，可信静态夹具代替参考执行器的文件读取。先匹配原 JVM 再编译实际 C，不实现虚构的文件 API、不改写密封或声明结果；缓存／远程下载／完整原包装与生产宿主单独验收。

2026-10-13 21:44 CPU 边界下一检查点只用于开发：原 ContextFactory instruction observer 保留真实指令计数，以当前线程 clock_gettime 的 CPU 检查已开始的执行帧，外层每次求值前后复核且同帧不重置。原解释器 Error 在未启用 enhanced-Java-access 时不进入 JS catch；检查普通错误仍可捕获、无限循环／嵌套 catch、同步宿主工作、跨调用累计、休眠不记 CPU 及后续规则恢复。实验使用 75 ms 明确测试预算，生产 0.5 秒不改；原生时钟失败须明确拒绝，不改用墙钟或返回零。当前仅 javac 检查，实际 C／GC／内存／生产宿主与设备均未验。

2026-10-13 21:46 共享域实际 C 完成该组：初次 115／116，唯一 JavaImporter 为 undefined；固定原 ScriptRuntime 的懒加载声明与 ImporterTopLevel.init(Context,Scriptable,boolean) 已核对，临时编译保留实际类和该静态入口。原代码和 expected 不变，再生成实际 C 退出 0，-O0 链接 34.82 秒／2715 警告，116 项匹配；SHA-256 e24f5042be23119eb3a78b43ef01b2e9b214a6b9b191dda0193d273d120afffa，无运行诊断。正式 `scripts/check-rhino-aot-shared-scope.py` 在新目录重编原源、原 JVM／提供 C 各 5 次相同，负例 1／-6且无结果，错误 SHA 与缺参数拒绝；summary 明确不提供 C 重建证明。它只接受这组原绑定／密封行为，不包括原安全包装、全部懒加载内置对象、缓存／GC／宿主／设备；完整 -O2 正在实际链接。

2026-10-13 22:07 Map 下一开发检查点保持正式 GenericMap 的 82 个原脚本和 expected。以原 HashMap／LinkedHashMap 和固定 GSON LinkedTreeMap 的实际构造创建相同三个初始键及另一 Map，先与原 JVM 输出逐项核对，再编译真实 C；该数据设置不执行 GSON JSON／String adapter，也不验收全部 Map、Android 树桶或生产。反射登记实际 Map／集合类和原公开方法，新增缺失或顺序差异必须保留，不删除原用例换取通过。

2026-10-13 22:11 完整共享域 -O2 链接退出 0／472.89 秒／2715 警告；无运行诊断，实际 C SHA-256 3a12c2edd0a2e3fd1fb26fb75cc00a3874aae41992de47755872c5fd4c543e55。新正式目录原 JVM／C 各 5 次完整 116 项／173 次相同，故意错误 1／-6 无输出；原 -O0、原 115／116 失败和输入不改。该优化验证只覆盖共享域这一组，不扩展为全部原包装或设备。

CPU 的实际 C 检查已通过 7 项：死循环、普通 catch／嵌套 catch 不吞掉宿主 Error，同步 native CPU 在返回后复核，两个调用累计，休眠不按墙钟计入，普通 JS 错误可捕获且限额后同 Context 可恢复。普通／时钟故障 C 各 5 次；时钟故障返回 -1 后，由可信驱动明确捕获 CpuUnavailable，未执行脚本，不以非零退出猜测错误类型。三项负例均 -6／无输出，普通时钟不能通过故障模式、故障时钟不能成功执行脚本；正式 `scripts/check-rhino-aot-cpu.py` 保存源／原 JAR／产物摘要，错误 SHA 与同产物拒绝，summary 不提供重建或原 JVM 对照。实际正常／故障 SHA 分别 e90cf906f6a64c2d9a18c20a2a9335133fdc847f27d7ee1d85e52b482f9cee18 和 b7cd4ec73800a0e2457a4765f79800d570a31219a74973e3816ad7cf9f90c0c4；2711 警告保留。75 ms 只为开发测试，标准对象初始化在测试帧外；冷启动总预算、并发帧、任意 native 调用中断、内存／GC、完整原安全包装和生产仍未验。
