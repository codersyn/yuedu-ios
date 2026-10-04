# 原章节数字转换

java／source.toNumChapter 使用固定历史 AppPattern.titleNumPattern、StringUtils 和 JsExtensions 的语义，精确 Git blob 和 SHA-256 保存于 Tests/ReaderTests/ChapterNumberReference.lock.json。参考脚本只提取原函数及原中文数字表，使用固定 Kotlin／Rhino／JDK 执行自产数据；开发依赖不进入应用。

原模式为 `(第)(.+?)(章)`，只处理首个匹配；匹配成功后返回第、转换后的数字、章，丢弃原前后文字。没有匹配时原样返回，null 返回 null。Java dot 的五个换行字符保留；不能把所有空白都当作换行。原生匹配为单次扫描，不会对重复「第」做逐项重扫。

转换先把 U+3000 和全角 ASCII 改为半角，删除原 Java ASCII `\s`，再执行有符号 Int32 解析；其他空白不擅自删除。数字字符按固定 JDK 的 char 表解析，不使用 macOS／iOS 当前 Unicode 数据库；全部 65536 项输出摘要由原 JDK 固定。整数失败后按原中文数字表和计算顺序执行，保留「一千二」为 1200、非法字符为 -1、空白为 0、中文单位 Int 溢出的历史行为。

JS 只接受一个参数，null 以外按原 Rhino 的 String 参数转换；返回已登记 Java String 对象，支持已测 length／substring／concat 等方法及原类型比较。目录字段、全目录 formatJs、请求头和正文共用此宿主。参数上限为 2 MiB；调用计入已有每 VM 512 次状态宿主预算。未配对 UTF-16 代理在 JS 层保留明确引擎缺口，不能悄悄替换为 U+FFFD；超限和缺口被 catch 后仍保留失败证据。

94 个 Kotlin 用例、14 个 Rhino 用例和全部 Java char 数字摘要先固定，再由生产原生模块和实际 JSC 比较。私有 CI 37169967080 对 79f8423 通过请求头、目录提取／全目录格式、Java String 正文、身份／两章及失败分类与 iPhone 构建。另补一项原版接受但当前须明确报告引擎缺口的未配对字符读取，使用 fromCharCode 消除测试表达歧义，本机原版及 JSC 已过，新增生产输入已在私有 CI 37184575445 对 3589a74 通过。本机入口如下；JDK 对照不代替 Android 数据库和 iOS 27 真机验收。

```bash
bash scripts/check-chapter-number-host.sh
python3 scripts/check-chapter-number-reference.py --java-home /absolute/path/to/jdk17
```
