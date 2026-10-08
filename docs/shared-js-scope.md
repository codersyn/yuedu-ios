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

29 个自产用例覆盖 57 次规则调用。whole ScriptBindings／buildScriptBindings 和 getRuntimeScope 方法体来自已校验原源码；getRuntimeScope 仅移除 override 并置于独立参考对象。实际 Rhino 1.8.1 使用原 ES6／解释执行／Java Map 特性；每条库和规则使用 evaluateReader。sealObject 由原 Rhino 执行，输出冻结后逐项核对，错误类型保留而不按系统语言固定提示文字。

该参考没有运行完整 RhinoScriptEngine 的 Android 中断／WrapFactory／ClassShutter、SharedJsScope 的 LruCache／弱引用／ACache、远程下载、ART 或 iOS；不会执行真实书源和账号。当前开发参考只证明这些自产输入的绑定、原型和密封行为。

## 生产接入与验收约束

当前 ScriptRuntime 每条规则创建新 VM，并重新执行库；ScriptLibraryLoader 仅缓存下载后的代码。这与已测原版状态不同，生产共享密封作用域尚未实现，不称为已经修复。

接入前须固定库实例生命周期、子规则绑定、同库缓存键及淘汰方式；库代码变更必须创建新实例，初始化失败不能留下半成品。源会话与登录信息隔离、原版跨源同库共享和 WeakReference 不确定回收的差异要单独说明，不以序列化对象模拟函数与原型。

当前 Mac 的独立实际 JSC 实验还确认两处接入约束：Object.freeze(this) 后非严格模式的全局 ++ 静默返回，而原 Rhino sealObject 抛异常；自定义 JSClass 的 setProperty 回调可以拦截这条写入。直接对 JSGlobalContext 的全局对象调用 JSObjectSetPrototype 未保留父对象，子脚本也未找到库函数，不能按普通 JS 对象原型直接接入。实验仅检查原型／写入这几条路径，不证明完整子作用域、跨上下文原生回调、现代 JSC 或 iOS 行为。

每次规则继续保留 0.5 秒 CPU 限制，原生资源限制必须覆盖跨规则保留的对象；此前库中保存的原生回调不得沿用上一条规则的错误接收器，从而使 catch 隐藏引擎失败。并发调用与递归请求须有明确隔离，不能把当前规则宿主放到库全局后长期遗留。

验收先以冻结原输出复现现有差异，再覆盖生产动态请求头、搜索／详情身份、目录和两章；另检查缓存失效、源会话隔离、初始化／普通异常恢复、原生超限与 CPU catch 分类。现代原依赖、实际 WebKit、iPhone 编译及 iOS 27 真机继续独立验收，状态以 ROADMAP.md 为准。
