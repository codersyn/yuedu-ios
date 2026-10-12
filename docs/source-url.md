# 原 toURL 宿主

java／source.toURL 接入原 JsURL 的一／二参数签名，支持已测 HTTP、HTTPS、FTP、file 和 jar 的字符串解析，不发送请求，也不读取文件或归档。URL 对象提供 host、origin、pathname、searchParams 及原 Kotlin getter；三个文本字段返回 Java String。方法名登记只代表签名接通，不能据此声称所有协议／Map／反射已兼容。

原 source 固定提交为 46a70d6d3aff72df13a0310ae6184a7f0839ab4a，JsURL 与 JsExtensions 的 Git blob／SHA-256 见 Tests/ReaderTests/URLReference.lock.json。桌面参考完整编译 JsURL，Keep 仅为元数据注解桩，toURL 两个宿主函数按原文本提取；使用固定开发 JDK 17.0.20.1+1 与 Rhino，不进入应用。

Android 解析参考固定 [AOSP android-16.0.0_r1 的 URL](https://android.googlesource.com/platform/libcore/+/refs/tags/android-16.0.0_r1/ojluni/src/main/java/java/net/URL.java) 、URLStreamHandler、IPAddressUtil、ParseUtil 及 file／ftp／jar 原处理器，9 个原文件的 blob／摘要均记录在同一锁文件。构造及解析完整保留，只移动测试命名空间；连接方法禁止 I/O。固定原 OkHttp HTTP／HTTPS 类无 parseURL 覆盖，绑定继承原 URLStreamHandler 并提取原默认端口方法。该参考仍使用 JDK Character／URLDecoder 及标准库，不是完整 Android 运行时、实际网络或所有自定义协议处理器验收。

URL 保留域名大小写、Unicode 域名／路径、路径编码和显式端口；按 Android 清理绝对／相对路径，query-only 保留基址文件路径，空 authority 不沿用旧目录，反斜线可结束域名。不调用 Foundation URL 规范化。普通域名端口首字符必须为 ASCII 数字，IPv6 方括号后的端口按原整数解析；origin 在端口大于 0 时才附端口。IPv6 保留原拼写，支持已测 Unicode 数字／十六进制、前导零 IPv4 尾段和 zone；不依赖系统 inet_pton 的不同校验规则。jar 允许已测嵌套地址，校验内部地址，相对入口按原 ParseUtil 顺序清理；仅解析，不打开归档。原 Android 默认内置协议没有 mailto／jrt，这些输入为普通未知协议异常。

query 不存在时 searchParams 为 null；存在时按原 split 分项，缺等号和尾部空项为普通异常，重复键保留最后一个值，只解码值而不解码键。百分号使用原整数解析和 UTF-8 坏序列分组，保留原加号与替换字符。分隔符、片段、路径、前缀及参数按 UTF-16 字面边界处理，保留后续组合字符；不用 Swift Character 切分或 Foundation 默认的组合字符搜索。参数键按 UTF-16 区分，不能由 Swift String 的规范等价合并；回归也从原 JSC 提取键值数组后比较 UTF-16 字节，避免测试字典自己合并。

查询 Map 支持已测 String／null／JS 函数值的 get、containsKey、containsValue、size、isEmpty、put、remove 和 clear；String 值及函数保留对象身份，put 返回旧值。原阅读启用 Java Map 属性访问，已测字符串属性赋值进入同一 Map，已有键优先于方法，所以 getClass／size 等同名键可遮蔽方法。普通 JS 数值查询不能读取 String 键。非 String 键或数值／Boolean／其他对象值的修改、Map 遍历／其他方法及对象默认序列化仍明确报引擎边界，不伪造 Java 类型或按 Swift 字典顺序返回；原版接受的对应输入保留 gap 验证。

输入和基址各上限 64 KiB，原生截止时间 2.5 秒，路径清理最多 4096 步、内部 jar 嵌套最多 32 层；查询 Map 每项最多 16384 条、每 VM 合计 65536 个键／65536 次方法调用与 4 Mi UTF-16 单元。创建 URL 共用 512 次状态宿主预算。明确缺口／预算被 catch 后仍为兼容证据；原地址或参数异常可捕获，未捕获保持原因待确认，不能认定网站失效。

61 个原字段输入和最初 16 个 Rhino 输出在实现前固定；原 185 个字段／38 个 Rhino 输入同时保留桌面 expected 与独立 Android androidExpected，确认 42／4 个桌面差异。原生／实际 JSC 已按这些 Android 输出通过。core-42 新增 21 项实际 JDK 原包装输入，Rhino 合计 59 项；这不是新增 ART 验收。BOM 原失败曾稳定复现 JSON 参数桥删除前缀，改为原始参数后同输入通过；组合字符分隔和路径清理也实际重现并修复。完整生产和设备的当前验证状态见 ROADMAP.md，不用桌面参考代替设备验收。

core-41 另用真正原 ClassShutter／WrapFactory 执行相同 38 项 JDK URL 输入。三个 getClass().getName() 输入在原阅读包装下失败，原 JVM／Android 纯解析 expected 不改，另存 readerExpected；两个 String 返回字段的实际失败现在必须是普通异常，不能误报缺少反射。core-42 已将私有 Java 对象登记函数作为可信初始化实参传给 URL 模块，不写入脚本全局。JsURL／查询 Map 的 getClass 按原包装返回 null；原参数、借用接收者、方法身份、继承接收者、构造和 URL 方法改写错误按新增 21 项原输出校准。数值 Map 修改仍保持缺口。可复验 `python3 scripts/check-url-reference.py --reader-wrapper --java-home /absolute/path/to/jdk17`；六个包装文件由 Java 访问参考逐字节校验，仍不是 ART 或全部 Android 解析差分。

2026-10-12 下一 Map 检查点已只读执行 30 项真实原包装与 42 项 Boolean 参考：普通数字／Boolean 值返回 JavaObject，类型、身份和数值键不能用 JS 原始值或统一字符串替代；数字 -0／+0 是不同键，Boolean 包装与同值原始布尔键相同，String 键仍独立。原 Double 文本包括 1.0、-0.0、9.999999999999999E22；两个不同 Boolean 对象可宽松相等但不严格相等。结果与元数据保留在本任务临时参考中，未接入生产或扩大支持范围；需要完整包装／运算语义对照，不以同名空对象处理。

```bash
bash scripts/check-url-host.sh
python3 scripts/check-url-reference.py --java-home /absolute/path/to/jdk17
python3 scripts/check-url-android-reference.py --java-home /absolute/path/to/jdk17
```

本轮查询 Map 函数赋值曾因对照程序的导出步骤产生假差异：Rhino 实际返回 Function，JSON.stringify 返回 undefined，而 Gson 宽松读取裸 undefined 后导出为字符串。新增夹具改为在规则内比较实际 typeof、函数身份与调用结果，默认 JVM 和原包装均重新执行后冻结；没有将字符串 undefined 作为生产规则返回值，也没有改写原 38 项输入／默认／Android 期望。独立原生和原参考已通过，完整生产和现代平台状态继续以 ROADMAP.md 为准。
