# 原阅读共享脚本库作用域

固定参考为 Legado 提交 `46a70d6d3aff72df13a0310ae6184a7f0839ab4a`。原源码的 SHA-256／Git blob 和下载路径锁在 `Tests/ReaderTests/SharedScopeReference.lock.json`；参考程序只用于开发对照，不进入 iOS 运行链。

## 原执行方式

[SharedJsScope.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/model/SharedJsScope.kt) 用未归一化的 jsLib 文本的 MD5 查找最多 16 个弱引用。未命中时创建没有规则绑定的 ScriptBindings，并设置标准对象原型。内联脚本或映射中的远程脚本按声明顺序在同一个库作用域中执行，全部成功后 sealObject，再放入缓存。

[ScriptBindings.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/modules/rhino/src/main/java/com/script/ScriptBindings.kt) 本身继承 NativeObject；set 使用 Context.javaToJS。BaseSource、AnalyzeUrl、AnalyzeRule 每次执行规则都创建自己的 bindings，随后把原型指向共享库。完整引用和执行顺序见 [规则约定](source-rule-contract.md)。

实际原版对照确认：

- 库中的对象、数组、闭包内部变量和标准原型修改跨规则保留。
- sealObject 拒绝普通赋值修改、增加或删除库顶层属性；描述符 API 有单独的原版结果：Object.defineProperty／Reflect.defineProperty 可增加新属性；对既有 marker 使用省略 enumerable 的 `{value:2}` 时，分别抛 TypeError／返回 false；显式 enumerable:true 则可以修改。该 marker 的 writable／enumerable 为 true、configurable 为 false，Object.isSealed／isFrozen 均为 false。浅层 Object.seal 或 freeze 不能代替它。对象内部成员仍可修改。
- 规则的 var、绑定和普通赋值只影响当前子作用域；下次执行创建新子作用域。库函数仍从自己的词法作用域读取库变量。
- 库初始化及库函数不读取当前规则的 result、source、baseUrl。原标准 java 是 Java 包对象，不能将它误作当前规则的阅读 java 宿主。
- 子规则可以遮蔽库属性；删除子属性后重新看到库属性。普通异常不会回滚已发生的对象修改。
- 未配对 UTF-16 的状态必须保留 code unit，不能经文本 JSON 或 Swift String 修复。

## 原版检查

```bash
python3 scripts/check-shared-scope-reference.py --java-home /absolute/path/to/jdk-17 --download
```

116 个自产用例覆盖 173 次规则调用。whole ScriptBindings／buildScriptBindings 和 getRuntimeScope 方法体来自已校验原源码；getRuntimeScope 仅移除 override 并置于独立参考对象。实际 Rhino 1.8.1 使用原 ES6／解释执行／Java Map 特性；每条库和规则使用 evaluateReader。sealObject 由原 Rhino 执行，输出冻结后逐项核对，错误类型保留而不按系统语言固定提示文字。已核对原 ContextFactory 只覆盖 Java Map 特性，其余使用 super；独立参考使用同样配置，不将临时动态作用域选项当作原版行为。

新增 15 项实际原输出补充约束：全局 var／函数／let 是当前子绑定的属性，动态 eval 声明按执行位置绑定；保存到库对象的规则函数继续读取定义时的 result，私有闭包状态持续；普通对象／数组／包装字符串的原型身份与共享标准对象一致；库自定义 eval 和规则局部遮蔽不能被执行器绕过。原 29 项代码、规则绑定与期望逐项不改，扩展输出先由原执行器生成，再冻结并重复复核。

该参考没有运行完整 RhinoScriptEngine 的 Android 中断／WrapFactory／ClassShutter、SharedJsScope 的 LruCache／弱引用／ACache、远程下载、ART 或 iOS；不会执行真实书源和账号。当前开发参考只证明这些自产输入的绑定、原型和密封行为。

## 生产接入与验收约束

当前 ScriptRuntime 每条规则创建新 VM，并重新执行库；ScriptLibraryLoader 仅缓存下载后的代码。这与已测原版状态不同，生产共享密封作用域尚未实现，不称为已经修复。

2026-10-09 00:28 在当前生产 ScriptRuntime 上逐条执行同一 29 项夹具，精确输出有 5 项一致、24 项不同。典型差异为对象计数 `[1,1,1]` 对原 `[1,2,3]`、闭包计数 `[1,1]` 对原 `[1,2]`、库函数错误地读取当前 result／source／baseUrl，以及局部赋值改变库函数读取值。生产错误的 Swift 表示与原 Rhino 错误标签也不同，因此 24 是精确输出差异数，不能解释为 24 个已定位的网站或独立语义缺口。自产比较不请求网站，也不改冻结原输出。

接入前须固定库实例生命周期、子规则绑定、同库缓存键及淘汰方式；库代码变更必须创建新实例，初始化失败不能留下半成品。源会话与登录信息隔离、原版跨源同库共享和 WeakReference 不确定回收的差异要单独说明，不以序列化对象模拟函数与原型。

当前 Mac 的独立实际 JSC 实验确认：Object.freeze(this) 后非严格模式的全局 ++ 静默返回，而原 Rhino sealObject 抛异常；自定义 JSClass 的 setProperty 回调可以拦截这条写入。直接改变全局对象原型失败的原因与 [WebKit 已落地的不可变全局原型规则](https://bugs.webkit.org/show_bug.cgi?id=177070) 一致；将父对象连接到 JSClass 的普通原型后，子脚本能够找到库函数。普通原型可连接不等于全局声明、函数调用接收者或标准对象的 Realm 已与 Rhino 相同。

后续追加 33 项实际原输出，原 44 项代码、绑定及期望逐项不改。顶层没有 arguments；普通函数声明是不可删除的数据属性，eval 函数声明可删除；无初值 var 不遮蔽继承值。const 是只读、不可删除的子属性，普通赋值静默保留旧值，严格模式赋值抛 TypeError。动态 eval 只在实际执行原生 eval 时声明，未执行分支与自定义 eval 不产生声明。普通异常可捕获，异常前的变量和库状态不回滚；eval 生成函数保留定义时绑定。嵌套函数中的间接 eval 仍指向当前规则子作用域，不能套用 JSC 的库全局行为。

2026-10-09 的同 Realm／普通子绑定实验使用真实 JSC、密封父对象及按 AST 位置处理的声明；新箭头执行入口没有顶层 arguments，函数属性按原声明／eval 区分，解析器与书源分处两个 Realm。原 77 项中 73 项精确输出一致：嵌套间接 eval 已按实际调用接收者修正；剩余 3 项尚未安装真实 Java 标准包宿主、1 项顶层语法错误的标签不同。错误标签是实验适配，不能计入生产通过或解释为 4 个网站失败。动态 eval 的异常曾在宿主回调丢失，改为真实 JSValue 错误回传并在 JS 重新抛出后，普通 catch 与声明保留的原用例通过。未对照的词法／语法、函数源码、别名、内部 helper 可见性、资源及并发边界仍须补齐；实验的 unsupported 标记尚未形成完整拒绝机制。

原生回调强捕获上下文的临时实现，在 autoreleasepool 后有 74 个 Swift JSContext 包装对象仍存活；弱引用适配后 77 个全部释放，73 项输出保持。该检查只证明包装对象的释放，不是全部 JSC 原生堆、逃逸对象或生产缓存生命周期验收。保存的原生回调仍须使用当前规则的错误接收器和预算，不能把旧登录／网络宿主长期留在库全局。

语法分析器仅在开发实验中评估 [Acorn 8.18.0](https://github.com/acornjs/acorn/tree/d788421b242ddccb28040f1431438ee5cf474208)，MIT；固定 npm 归档 integrity 与 dist/acorn.js SHA-256 `fc3ed7b81e58464715d0291402892f22c3d86ea75302645a330390f85d8015c9`，解析文件 245232 字节。JSC 标准 API 不提供任意子对象的脚本词法绑定／AST，现有 HTML／Foundation 依赖也不提供 JS 声明分析；with 或跨 Realm 复制对象无法单独满足上述原输出。官方元数据与近期提交／10 项 issue／PR 更新已读，存在当日处理的项目及长期未关闭问题，仅说明近期维护活动，不构成安全审计。正式选择仍须验证固定语法差分、有界节点／递归／内存和打包；当前没有新增 Vendor、运行依赖或生产接入。

共享 group 的单次设置不足以累加跨 API 的 CPU：当前 Mac 分段测得第一段约 0.21 秒、第二段约 0.50 秒，合计约 0.71 秒；[WebKit Watchdog 的 enteredVM／startTimer](https://github.com/WebKit/WebKit/blob/main/Source/JavaScriptCore/runtime/Watchdog.cpp) 也显示重新进入会重启计时。独立实验用当前线程 CPU 计算剩余预算后，同 Realm 累加、catch 与先解析后三项分别约 0.503／0.501／0.501 秒并保留 expired；生产 0.5 秒参数不改。该独立实验尚未接通完整共享库、原生宿主与返回转换，不能声称生产累计预算已修复；现代系统／iPhone 仍须验证。

临时同 Realm 执行器已将剩余预算接入解析、声明、执行和保存函数的动态调用，原 77 项保持 73 项精确一致；直接、库函数、动态 eval、保存回调的无限循环及递归、超长 eval 共 6 项实验边界检查通过，超限不能 catch 后伪装成功。这 6 项是实验执行器边界，不是原 Rhino 输出；库初始化仍未纳入该临时累计预算，完整原生宿主与缓存尚未接入生产。

追加的 4 项原 Rhino 输出确认：库覆盖 Array.map、Array.push／pop、Object.keys／Array.forEach，或声明 `const __value`，不改变普通数组／对象的返回。core-37 的同输入分别误返回 `wrong`、两次误报 tooLarge 和数字 5；本轮生产修复改为私有参数及预先捕获的转换操作，原 77 项输入与期望不改。新回归覆盖元素稀疏位置、响应转换、普通 getter 错误、不可绕过的深度上限和 4 组完整两章；core-38 本机完整 -O／WMO 回归 104 PASS／0 FAIL，226.8 秒；两组 macOS 13 XPath、现代原依赖／WebKit／iPhone 仍须本轮 CI 独立验证。

每次规则继续保留 0.5 秒 CPU 限制，原生资源限制必须覆盖跨规则保留的对象；此前库中保存的原生回调不得沿用上一条规则的错误接收器，从而使 catch 隐藏引擎失败。并发调用与递归请求须有明确隔离，不能把当前规则宿主放到库全局后长期遗留。

验收先以冻结原输出复现现有差异，再覆盖生产动态请求头、搜索／详情身份、目录和两章；另检查缓存失效、源会话隔离、初始化／普通异常恢复、原生超限与 CPU catch 分类。现代原依赖、实际 WebKit、iPhone 编译及 iOS 27 真机继续独立验收，状态以 ROADMAP.md 为准。

新增 12 项描述符原输出后合计 93 项。原 Rhino [checkPropertyChangeForSlot](https://github.com/mozilla/rhino/blob/Rhino1_8_1_Release/rhino/src/main/java/org/mozilla/javascript/ScriptableObject.java) 对不可配置属性检查 enumerable 时，缺省值按 false 比较；普通对象也有该差异，不能误归因于 sealObject。显式 enumerable:true 可修改原库 marker，新增后普通赋值仍被密封拒绝。临时库初始化改为 evaluateScript，保留不可配置声明；再加入仅供实验的描述符前置判定后，同输入 89 项精确一致／4 项不同，93 个 Swift 上下文包装对象全部释放。剩余 3 项真实 Java 包与 1 项语法错误标签；该实验尚未覆盖描述符 getter 的读取顺序、defineProperties 与所有无效参数，不是完整内置方法兼容，也没有接入生产。

2026-10-10 追加 7 项真实 Rhino 语法输出后正式参考为 100 项／151 次，原 93 项逐项不改。顶层规则与库的编译错误是 EvaluatorException，动态／间接 eval 的坏语法是可捕获的 SyntaxError，未执行的 eval 不产生错误。临时执行器据此区分编译与动态执行，不将任意解析／资源失败改名为 SyntaxError；同输入 97 项精确一致，余下 3 项真实 Java 标准包尚未安装，100 个 Swift 上下文包装对象全部释放。该比例仅为自产实验对照，不代表书源比例，也不是生产共享库通过。

生产累计 CPU 检查点已用 core-38 复现：库与主脚本合计约 0.588 秒、主脚本与 JSON 转换合计约 0.577 秒仍成功。core-39 将当前线程 CPU 剩余时间用于规则 VM 的每次执行／转换入口，并在 API 返回及普通数据导出后检查；异步下载之前不计入，已开始 VM 的同步宿主 CPU 计入，休眠和人工等待不按墙钟计入。0.5 秒及原宿主资源断言不改，必要生产和平台验证结果以 ROADMAP.md 为准；临时共享库的初始化／宿主／缓存仍须单独接入。

2026-10-10 01:18 临时初始化与解析检查点：库构建帧覆盖可信解析器启动和连续库执行，主规则的根解析先检查 256 KiB 输入并纳入该规则 CPU 帧；Acorn 的原文件保持不变，仅使用子类在 startNode／startNodeAt 分配前限 16384 个节点，并包住真实 parse 方法限制 512 层。可信解析器的资源错误单独记录为引擎边界，不伪装成原 SyntaxError，动态 eval 即使 catch 也不能清除该记录。

新增的 7 项自产引擎边界与原版输出分开标识：库初始化死循环 catch、多库累计 CPU、过长库、根解析前超长输入、节点限制、解析深度及动态 eval catch 全部通过；原 100 项仍 97 项精确一致／3 项真实 Java 包差异，107 个 Swift JSContext 包装对象全部释放。库构建与规则使用独立 0.5 秒帧，这不证明生产共享库冷启动的总体剩余预算已经合并；持久原生对象／宿主错误接收器、完整 AST 语义、描述符及缓存仍未完成，也不是整个 JSC 堆的寿命证明。实验不进入应用，不将比例换算为书源通过率。

2026-10-10 20:22 追加 16 项真实原调用输出，正式入口为 116 项／173 次调用，原 100 项输入与期望不改。库覆盖 Function.bind／apply／call、Array.slice／concat，或与临时函数名称冲突时，旧实验新增 10 项差异；使用初始化前捕获的私有调用包和 JSObjectCallAsFunction，并避免已存在的标识符前缀后，临时执行器为 113 项精确一致／3 项真实 Java 包不同。书源自身调用覆盖后的方法仍保持原输出。7 项独立引擎边界通过，123 个 Swift 包装上下文释放；不证明完整原生堆、全部描述符、缓存或生产接入。

core-40 为真实密码／类型编码会话增加仅可信 Swift 可调用的规则开始入口；它只重置每规则的调用与参数字节计数，保留跨规则对象编号、消息、密钥及 32 对象容量。128 次调用、16 MiB 参数和跨重置对象上限有实际生产模块检查。当前新 VM 运行路径不使用该入口，持久宿主／共享缓存接入仍未完成；不能将接口准备认定为已支持跨规则 Java 对象。

2026-10-13 21:46 原解释器开发 C 对照的既有 116 项／173 次调用全部匹配，原 JVM／实际 C 各连续 5 次，故意错误 1／-6 无结果。初次仅 JavaImporter 缺失，修复真实 ImporterTopLevel 懒加载反射入口后通过，原输入／expected 不改。独立入口 `scripts/check-rhino-aot-shared-scope.py` 校验原源和静态可信驱动；提供 C 时要求显式摘要且不证明重建。此结果仅原 ScriptBindings／getRuntimeScope／密封的开发对照，生产仍使用当前 VM 路径；完整安全包装、缓存、预算、持久宿主和 iOS 继续独立验收。

2026-10-13 22:11 同一共享域生成代码在完整 -O2 C 中连续 5 次也与原 JVM 的 116 项／173 次相同，负例拒绝；该验证没有加入生产、缓存、完整原包装或设备，具体产物摘要与边界见 [原解释器评估](rhino-aot-evaluation.md)。
