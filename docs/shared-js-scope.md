# 原阅读共享脚本库作用域

固定参考为 Legado 提交 `46a70d6d3aff72df13a0310ae6184a7f0839ab4a`。原源码的 SHA-256／Git blob 和下载路径锁在 `Tests/ReaderTests/SharedScopeReference.lock.json`；参考程序只用于开发对照，不进入 iOS 运行链。

## 原执行方式

[SharedJsScope.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/model/SharedJsScope.kt) 用未归一化的 jsLib 文本的 MD5 查找最多 16 个弱引用。未命中时创建没有规则绑定的 ScriptBindings，并设置标准对象原型。内联脚本或映射中的远程脚本按声明顺序在同一个库作用域中执行，全部成功后 sealObject，再放入缓存。

[ScriptBindings.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/modules/rhino/src/main/java/com/script/ScriptBindings.kt) 本身继承 NativeObject；set 使用 Context.javaToJS。BaseSource、AnalyzeUrl、AnalyzeRule 每次执行规则都创建自己的 bindings，随后把原型指向共享库。完整引用和执行顺序见 [规则约定](source-rule-contract.md)。

实际原版对照确认：

- 库中的对象、数组、闭包内部变量和标准原型修改跨规则保留。
- sealObject 拒绝修改、增加或删除库顶层属性；浅层 Object.seal 的可写属性行为不能代替它。对象内部成员仍可修改。
- 规则的 var、绑定和普通赋值只影响当前子作用域；下次执行创建新子作用域。库函数仍从自己的词法作用域读取库变量。
- 库初始化及库函数不读取当前规则的 result、source、baseUrl。原标准 java 是 Java 包对象，不能将它误作当前规则的阅读 java 宿主。
- 子规则可以遮蔽库属性；删除子属性后重新看到库属性。普通异常不会回滚已发生的对象修改。
- 未配对 UTF-16 的状态必须保留 code unit，不能经文本 JSON 或 Swift String 修复。

## 原版检查

```bash
python3 scripts/check-shared-scope-reference.py --java-home /absolute/path/to/jdk-17 --download
```

44 个自产用例覆盖 85 次规则调用。whole ScriptBindings／buildScriptBindings 和 getRuntimeScope 方法体来自已校验原源码；getRuntimeScope 仅移除 override 并置于独立参考对象。实际 Rhino 1.8.1 使用原 ES6／解释执行／Java Map 特性；每条库和规则使用 evaluateReader。sealObject 由原 Rhino 执行，输出冻结后逐项核对，错误类型保留而不按系统语言固定提示文字。

新增 15 项实际原输出补充约束：全局 var／函数／let 是当前子绑定的属性，动态 eval 声明按执行位置绑定；保存到库对象的规则函数继续读取定义时的 result，私有闭包状态持续；普通对象／数组／包装字符串的原型身份与共享标准对象一致；库自定义 eval 和规则局部遮蔽不能被执行器绕过。原 29 项代码、规则绑定与期望逐项不改，扩展输出先由原执行器生成，再冻结并重复复核。

该参考没有运行完整 RhinoScriptEngine 的 Android 中断／WrapFactory／ClassShutter、SharedJsScope 的 LruCache／弱引用／ACache、远程下载、ART 或 iOS；不会执行真实书源和账号。当前开发参考只证明这些自产输入的绑定、原型和密封行为。

## 生产接入与验收约束

当前 ScriptRuntime 每条规则创建新 VM，并重新执行库；ScriptLibraryLoader 仅缓存下载后的代码。这与已测原版状态不同，生产共享密封作用域尚未实现，不称为已经修复。

2026-10-09 00:28 在当前生产 ScriptRuntime 上逐条执行同一 29 项夹具，精确输出有 5 项一致、24 项不同。典型差异为对象计数 `[1,1,1]` 对原 `[1,2,3]`、闭包计数 `[1,1]` 对原 `[1,2]`、库函数错误地读取当前 result／source／baseUrl，以及局部赋值改变库函数读取值。生产错误的 Swift 表示与原 Rhino 错误标签也不同，因此 24 是精确输出差异数，不能解释为 24 个已定位的网站或独立语义缺口。自产比较不请求网站，也不改冻结原输出。

接入前须固定库实例生命周期、子规则绑定、同库缓存键及淘汰方式；库代码变更必须创建新实例，初始化失败不能留下半成品。源会话与登录信息隔离、原版跨源同库共享和 WeakReference 不确定回收的差异要单独说明，不以序列化对象模拟函数与原型。

当前 Mac 的独立实际 JSC 实验确认：Object.freeze(this) 后非严格模式的全局 ++ 静默返回，而原 Rhino sealObject 抛异常；自定义 JSClass 的 setProperty 回调可以拦截这条写入。直接改变全局对象原型失败的原因与 [WebKit 已落地的不可变全局原型规则](https://bugs.webkit.org/show_bug.cgi?id=177070) 一致；将父对象连接到 JSClass 的普通原型后，子脚本能够找到库函数。普通原型可连接不等于全局声明、函数调用接收者或标准对象的 Realm 已与 Rhino 相同。

进一步的临时 JSC 实验区分了原始全局执行、虚拟属性存储、间接 eval 和全局 with 环境。间接 eval／可密封父上下文与全局 with 子上下文的组合，在首批 29 项中有 25 项精确一致，扩展的 44 项中有 36 项一致。剩余 8 项包括没有安装生产 Java 类型的 3 项、标准原型更新／身份／新增删除字段的 3 项、let 的子绑定属性及库自定义 eval 各 1 项。实验有自行定义的错误标签，尚未连接生产宿主、CPU 限制、跨规则原生预算、缓存或并发；不能计为生产 36 项通过，也不能改原输出接受这些差异。

下一阶段须先验证同一 Realm 内的普通子绑定对象，覆盖 this、可删除 var／函数声明、声明提升、动态 eval、对象／数组原型的即时修改与引用身份；跨上下文复制构造器或标准原型属性不足以保证这些行为。若需要语法分析，必须先证明标准 JSC API 和现有依赖无法表达目标，并完成新增核心依赖的版本、许可、维护及有界解析评估，不能用正则重写脚本。原生回调跨规则保留时还须检查实际对象生命周期，避免已经释放的 Swift 状态指针或过期错误接收器。

每次规则继续保留 0.5 秒 CPU 限制，原生资源限制必须覆盖跨规则保留的对象；此前库中保存的原生回调不得沿用上一条规则的错误接收器，从而使 catch 隐藏引擎失败。并发调用与递归请求须有明确隔离，不能把当前规则宿主放到库全局后长期遗留。

验收先以冻结原输出复现现有差异，再覆盖生产动态请求头、搜索／详情身份、目录和两章；另检查缓存失效、源会话隔离、初始化／普通异常恢复、原生超限与 CPU catch 分类。现代原依赖、实际 WebKit、iPhone 编译及 iOS 27 真机继续独立验收，状态以 ROADMAP.md 为准。
