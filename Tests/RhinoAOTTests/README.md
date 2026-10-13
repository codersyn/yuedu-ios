# 原解释器开发检查

本目录保存独立编译评估的自产锁实现、原 JDK 与实际 C 共用输入，以及固定 TeaVM monitor 中断修补。它们只用于开发对照，不属于 iOS 应用源码或生产依赖。

- `TStampedLock.java`：Rhino 内部已用的锁方法；真实 monitor／wait、版本及读计数，不提供完整 StampedLock API。
- `ProofStampedLockMain.java`：共享读、独占写、溢出、错误 stamp、跨线程释放、读／写等待中断和竞争输入。
- `ProofMonitorMain.java`：单独复现等待中断后的监视器所有权、重入计数和标志恢复。
- `TObject-wait.patch`：固定 TeaVM 0.16.0 原 Apache-2.0 源码的局部修补，原文件及修补后摘要由 `Reference.lock.json` 固定；不修改其他方法或许可证头。
- `Reference.lock.json`：原源码、开发编译库、自产输入和修补的摘要；失败输入不得为通过测试而修改。
- `CompilerCoroutineCheck.java`／`Coroutine-liveness.patch`：固定编译器的入口代码块重编号越界与真实活跃参数检查；10 组覆盖 int／long／float／double／Object 及一／二个原代码块，不提供运行时占位。
- `CompilerReference.lock.json`：原协程源码、4 个开发 JAR、修补后源码和自产输入摘要；与锁检查独立。
- `CompilerArrayTypeCheck.java`／`Array-element-types.patch`／`CompilerArrayReference.lock.json`：16 组一／二维基本类型与对象数组，仅有元素边的原类型传播失败与真实修补；原输入、原源和修改后摘要独立冻结。
- `CompilerErasedArrayTypeCheck.java`／`Erased-array-types.patch`／`CompilerErasedArrayReference.lock.json`：32 组 Object 输入／Fiber.popObject 恢复、直接／unwrap 后的基本类型及引用取值，按真实 opcode 恢复类型，未知引用维度不变成负数；累积修补必须同时通过旧 16 组。
- `CompilerNamePropagationCheck.java`／`Named-class-propagation.patch`／`CompilerNamedClassReference.lock.json`：真实编译器依赖节点的早／晚发现与两种 forName 重载；只用自产方法声明隔离图传播，原类名元数据／结果丢失和错误 Boolean 重载必须失败，未允许类不能进入结果。
- `ProofDateMain.java`／`RhinoDate.expected.json`／`RhinoDateReference.lock.json`：原 Rhino 的 168 组 UTC 日期修改、字段与错误输入；原始输入／期望固定，不使用原阅读包装或 Android 宿主。
- `CompilerUsageSetCheck.java`／`Dense-usage-set.patch`／`CompilerUsageReference.lock.json`：32 组真实 AST 定义／用法与嵌套异常 spill 原输出，另有 64 MiB 下的 5000 定义稠密输入；只改变开发编译器的已访问集合存储，不改变图语义或应用预算。
- `CompilerLiteralCheck.java`／`C-control-literals.patch`／`CompilerLiteralReference.lock.json`：C 字符串控制字符的原编译失败与局部修补；全部 63488 个非 surrogate BMP code unit、NUL 和 256 字符分段使用实际 C 检查，不代替 surrogate 的 numeric-string 路径。
- `RhinoSharedScopeReference.lock.json`：固定既有 116 项／173 次共享域参考、原源／依赖锁及可信静态输入执行器的摘要；原包装、Android 缓存与宿主不在该输入范围。
- `ProofCpuBudgetMain.java`／`cpu-interop.h`／`RhinoCpuReference.lock.json`：实际线程 CPU 的 7 个开发边界和原生时钟故障注入；75 ms 仅为实验预算，生产预算不改，不验证完整原宿主或内存上限。

检查入口为 `scripts/check-rhino-aot-locks.py`；需要现有 JDK 17、Maven 3.9.9 和固定 TeaVM 0.16.0 开发仓库。所有生成文件和日志写入独立项目临时目录，不安装全局组件。原版两条中断路径必须失败、修补后的同一输入必须通过，故意错误必须非零且不输出 PASS。

`scripts/check-rhino-aot-compiler.py` 只需现有 JDK 17、原 TeaVM 开发仓库和源码缓存；每次使用新的项目临时目录，不调用 Maven、网络或用户配置。它保留原一／二块越界，验证修补后暂停参数的真实 SSA 来源、保存类型和恢复状态，连续运行 5 次并拒绝故意错误。缺少缓存、源码不一致或错误的开发编译器 JAR 会停止。

同一入口的 `--arrays` 检查原 TypeInferer 的数组元素边，源码缓存须提供对应原文件。原全部／double 输入必须失败，修补后的 16 组连续 5 次通过，故意错误非零且无 PASS。它不代替完整日期、GC、反射、实际 C 解释器或设备验收。

`--erased-arrays` 使用同一个原 TypeInferer 源码缓存，原普通／double 输入必须失败；32 组连续 5 次、double 4 组及原 16 组通过，两个故意错误均非零且无 PASS。它保留此前输入及期望，不能用独立 IR 类型检查代替实际解释器和内存管理验收。

`--names` 的原源码缓存须提供 ReflectionDependencyListener.java，依赖按原官方 POM 的开发闭包锁定 20 个 JAR。4 组真实节点检查连续 5 次、长重载 2 组通过，原两条失败与负例保留；自产 native 方法声明不提供运行时实现，不代替 Proxy、真实类装载或 C／iOS 验收。

`scripts/check-rhino-aot-date-reference.py --java-home /absolute/path/to/jdk --rhino /absolute/path/to/rhino-1.8.1.jar` 校验固定原 JAR、输入／期望并运行 5 次原 JVM 与负例。可另传 `--c-binary /absolute/project/.tmp/path --c-sha256 <actual-digest>` 核对已单独构建的 C 输出与负例；该选项不构建或证明重建来源，摘要中的 rebuildVerified 始终为 false。日志和产物只写本项目独立临时目录。

`scripts/check-rhino-aot-usage.py` 使用与编译器入口相同的三个路径参数；源码缓存提供原 AstDefinitionUsageAnalysis.java。32 组／2048 行先由原实现匹配固定摘要，修补后连续 5 次相同；64 MiB 大输入必须原 OOM／修补通过，故意错误及改源拒绝。完整 C 生成、运行和设备仍需独立验收。

`scripts/check-rhino-aot-literals.py` 同样接收 `--java-home`、`--repository` 和 `--source-cache`，源码缓存提供原 StringPoolGenerator.java；使用系统 Clang，或显式 `--clang`。原生成 C 必须因控制字符 universal-character-name 失败，修补后生成摘要固定，实际 `-O2` C 连续运行 5 次且全部 code unit 相同，故意错误非零且无 PASS。每次日志与产物位于独立 `.tmp/rhino-aot-literals/`，不调用网络或 Maven，不验证完整引擎的 `-O2`。

`scripts/check-rhino-aot-shared-scope.py --java-home /absolute/path/to/jdk-17` 先调用既有原参考，核对并重编原 ScriptBindings／getRuntimeScope，再从冻结夹具生成可信静态输入执行器，原 JVM 连续 5 次输出匹配，故意错误非零且无结果。可另传 `--c-binary /absolute/project/.tmp/path --c-sha256 <actual-digest>`，核对单独构建的实际 C 同输入／负例；该入口不构建 C，summary 的 rebuildVerified 为 false。它不代替完整原包装、缓存、宿主预算或生产共享域接入。

`scripts/check-rhino-aot-cpu.py` 接收 `--c-binary`／`--c-sha256` 和 `--clock-failure-binary`／`--clock-failure-sha256`；两端必须是项目 `.tmp/` 中不同的独立构建产物，原 Rhino 缓存和源输入摘要必须相同。普通 C 的死循环／catch／同步宿主 CPU／多次调用／休眠／恢复，与 `PROOF_CPU_FAULT` 时钟失效后的明确异常类型检查各连续 5 次；三条负例不得有输出。它不构建 C，不提供原 JVM 语义对照；冷启动、完整原生调用中断、内存／GC、生产和设备仍需验证。

源码与范围见 `docs/rhino-aot-evaluation.md`。开发 C 成功不能替代完整 Rhino、原阅读包装、原生线程、资源预算、iPhone SDK 或 iOS 27 设备验收。
