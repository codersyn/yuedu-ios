# 原 toURL 宿主

java／source.toURL 接入原 JsURL 的一／二参数签名，支持已测 HTTP、HTTPS、FTP 和 file 的字符串解析，不发送请求，也不读取文件。当前 URL 对象提供 host、origin、pathname、searchParams 及原 Kotlin getter；三个文本字段返回 Java String。方法名登记只代表签名接通，不能据此声称所有协议／Map／反射已兼容。

原 source 固定提交为 46a70d6d3aff72df13a0310ae6184a7f0839ab4a，JsURL 与 JsExtensions 的 Git blob／SHA-256 见 Tests/ReaderTests/URLReference.lock.json。参考执行器完整编译 JsURL，Keep 仅为元数据注解桩，toURL 两个宿主函数按原文本提取；使用固定开发 JDK 17.0.20.1+1 与 Rhino，不进入应用。JDK 输出不替代全部 Android 协议处理器验收。

URL 保留域名大小写、Unicode 域名／路径、路径编码、显式端口及原 query-only 相对路径行为；不调用 Foundation URL 规范化。origin 在原端口大于 0 时才附端口。query 不存在时 searchParams 为 null；存在时按原 split 分项，缺等号和尾部空项为普通异常，重复键保留最后一个值，只解码值而不解码键。百分号使用原整数解析和 UTF-8 坏序列分组，保留原加号与替换字符；参数键在原生层按 UTF-16 区分，不能由 Swift String 的规范等价合并。

查询 Map 支持已测 String／null 的 get、containsKey、containsValue、size、isEmpty、put、remove 和 clear；String 值保留对象身份，put 返回旧值。普通 JS 数值查询不能读取 String 键。非 String 键／值修改、Map 遍历／其他方法、对象默认序列化／反射与 mailto／jar／jrt 仍明确报引擎边界，不伪造 Java 类型或按 Swift 字典顺序返回。三项协议和两项 Map／反射原版接受的输入单独保留 gap 验证。

输入和基址各上限 64 KiB，原生截止时间 2.5 秒，相对路径清理最多 4096 步；查询 Map 每项最多 16384 条、每 VM 合计 65536 个键／65536 次方法调用与 4 Mi UTF-16 单元。创建 URL 共用 512 次状态宿主预算。明确缺口／预算被 catch 后仍为兼容证据；原地址或参数异常可捕获，未捕获保持原因待确认，不能认定网站失效。

61 个原字段输入和最初 16 个 Rhino 输出在实现前固定；后续追加 getter、真实 Map／反射缺口与 BOM 原输入，共 22 个 Rhino 输入。JSC／原生对照已通过。新增 BOM 用例稳定复现 Foundation JSON 参数桥会删除字符串开头 U+FEFF，使原本非法 URL 被接受；改为传递原始参数，原输入／输出保持不变。生产搜索至两章、catch 分类及 iPhone 构建待本轮私有 CI。

```bash
bash scripts/check-url-host.sh
python3 scripts/check-url-reference.py --java-home /absolute/path/to/jdk17
```
