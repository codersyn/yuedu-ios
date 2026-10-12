# 登录、请求头与表单 Map 的原行为

生产已接通本页列出的字符串 Map 语义，全部 Map／Java／Android 兼容仍未完成。只使用自产用户名与 Cookie 夹具，不读取或记录用户凭据。固定原提交为 `46a70d6d3aff72df13a0310ae6184a7f0839ab4a`；来源锁在 `Tests/ReaderTests/GenericMapReference.lock.json`，原包装和原 Kotlin String 适配器复用已有校验入口。

## 原类型与配置

BaseSource.getHeaderMap 与 SourceLoginDialog.getLoginData 都返回 HashMap<String,String>；getLoginInfoMap／getLoginHeaderMap 使用 Gson Map<String,String>，对象和键值数组解析为 LinkedTreeMap。不能把登录表单认作 LinkedHashMap，也不能把所有调用点视作普通 JS 对象。

原 GSON 注册 StringJsonDeserializer：数字保持原字面量，布尔转成字符串，null 保留，嵌套对象／数组转成紧凑 JSON 文本。默认 Gson 仅为独立差异参考，不能代替这项原配置。原 Kotlin 方法、Gson 2.13.2、Rhino 1.8.1 和 ClassShutter／WrapFactory 都实际执行并核验摘要；不向应用引入 Java、Gson 或 Kotlin。

## 已接入行为

- String 值是 Java 包装对象，保留 length()／getClass() 和已测对象身份；Java String 键等于同文 JS String 键，数字键不能读取文本键。
- 已有键优先于 get／size／getClass 等方法；同类方法稳定身份、name、零 length，并按真实接收者工作。已测继承接收者可借用，普通对象与 new 抛原 InternalError。
- delete 返回 false，不移除键；remove／clear 才修改内容。LinkedTreeMap 的 null-key 插入保留已测 JavaException 名称，完整异常对象和 cause 仍有边界。
- Map 无公共 toJSON／toStringTag 属性；JSON.stringify 通过实际 Proxy 键顺序，保留数字文本键的声明顺序。Object.prototype.toString 仅对私有登记的 Map 返回原 JavaMap 品牌，普通对象继续原行为。
- keySet／values 提供已测 Java 集合文本、size／contains／iterator 和活视图；迭代器的结构修改和耗尽保留 JavaException 名称。其余集合方法未兼容时明确报告边界。
- HashMap 接通已测字符串 hash／桶迭代；需要树桶时明确报告未实现，不用近似排序冒充完整结果。固定 AOSP HashMap、putAll 容量及跨类借用尚待进一步验收。

生产 Map 工厂与 Java 登记函数只作为可信初始化实参传递，不向书源暴露登记入口。Map 调用、总内容和键数限 65536／4 Mi UTF-16／16384，Map／集合／迭代对象合计限 4096；私有存储、数组操作及方法检查在加载库前捕获。普通原参数错误可恢复，原生超限不能通过 catch 变成成功。

## 登录 JSON 与请求

`SourceStringMap` 返回有序 JSON 键值对，按 UTF-16 区分键；保留数值拼写、单引号／未加引号、注释、分号／等号、非执行前缀、原重复键和收尾语义。原 String 适配器的嵌套 JSON 保留原 JSON 文本格式，不经 Foundation 数值转换或 Unicode 修复。输入限 64 KiB、输出限 512 KiB、深度限 512、节点限 32768。

保存登录头与 HTTP 校验分开：按原方法保存原文，损坏文本的 Map getter 返回 null；Cookie 优先读 Cookie，再读 cookie，无关未配对 UTF-16 不抹掉合法 Cookie。被选中的 Cookie 不能由 Swift 表达时明确报告兼容边界。真正请求继续验证字段名、控制字符、重复和网络库管理的字段，不把保存成功当作请求可用。

登录信息、登录头 Map 与输入框预填接入同一解析器；实际请求头接通原标量和嵌套文本转换。source.getHeaderMap 的原 nullable 值、完整大小写合并和异常回退，与真实 HTTP Provider 的解耦仍未完成。表单原键顺序、任意 Java 对象和 Android UI／真机仍有边界。

core-52 按固定 SourceLoginDialog 的实际 setText(getLoginInfoMap().get(rowUi.name)) 接通预填：一次解析后只读取 text／password 的原 UTF-16 名，复用原 String 适配和宽松语法；null／损坏保存值按原空预填，不由按钮字段或无关未配对 UTF-16 阻塞。选中且 Swift 无法表达的 UTF-16、Swift 等价但原 UTF-16 不同的输入名称明确报告兼容缺口，不合并或修复；完全相同的重复名称仍按原行为允许。请求选取限制为 16384 名／合计 262144 UTF-16，UI 自身仍最多 64 行／每名 4096 UTF-8；容量异常不能作为损坏数据静默忽略。

2026-10-13 00:17 复现旧预填对三类原支持格式的拒绝；固定 125 项原 String 适配输入／输出和全部原 Reader JSON 夹具逐字不变。实际 JSC 对照选取结果及原 UTF-16，另测选取容量、null／损坏、字段隔离、数组／嵌套／数值原文、选中字符失败和名称碰撞。完整本机 117 PASS／0 FAIL、254.99 秒、导入 9 项／0 失败；原登录后的搜索／详情／目录／不同两章通过。旧 Mac 的 XPath／品牌与新版 iPhone、实际 UI 均保留各自验收边界。

## 验证入口与边界

```sh
python3 scripts/check-generic-map-reference.py --java-home /absolute/path/to/jdk17 --download
bash scripts/check-reader.sh
```

82 项 Map 输入保留原 UTF-16 摘要及完整原输出；其中 76 项可见值／类型／错误名进入生产检查，6 项 Java 数值／Boolean 修改原输入不删、明确 UNVERIFIED。原异常 cause 保留在参考档，不表示已复刻异常对象。

125 项原配置 String Map 输入覆盖 scalar、嵌套 JSON、宽松语法、重复键失败、不同 Unicode 规范形式和未配对字符；使用实际 JSC 比较 UTF-16，另测容量、深度、节点与 Cookie 选择。旧登录脚本的错误 get 调用保持原输入并复验原 TypeError；合法方法借用另行校准，未弱化旧失败条件。生产登录、Cookie、真实请求以及详情／目录／两章都有回归。

2026-10-13 00:29 Codemagic core-51 的保存／下载检查曾在“invalid static header accepted”退出 SIGTRAP，阅读和 iPhone 步骤未运行；本机以相同旧断言复现。原因是库检查仍把 `{'X-Fixture': 1}` 归入非法输入，原 Kotlin String 适配实际产生字符串 `1`。该原输入完整保留在 `Tests/SourceLibraryTests/HeaderScalarCases.json`，新增 4 项原配置输出／UTF-16 摘要及真实回环 HTTP 传输；原 82／125 参考不改并重新执行通过。脚本、注入／危险字段、损坏保存、超限／超时、跨源头部隔离等失败断言保持；完整库检查新增正例后 10 项通过，未改变生产或 CI 设置。

完整 Map 方法／重载／描述符、Java 数值／Boolean、toString／equals／hashCode／entrySet、其他集合、跨类接收者、Android 类型与真机并未验收。进度以 ROADMAP.md 为准，不发送中间安装包。
