# 原 HTML 格式化宿主

java／source.htmlFormat 按固定历史 JsExtensions 的单参数签名调用 HtmlFormatter.formatKeepImg，返回已登记 Java String；可在请求头、搜索／详情字段、目录和正文调用，支持已测 length／substring／concat 等方法。null／错误参数数量为普通可捕获参数错误；其他参数按原 Rhino 的 String 转换。

原格式化依次处理 nbsp、ensp／emsp、不可打印字符、段落标签、注释、其他非图片标签与缩进，再规范图片标签。它使用大小写敏感的标签过滤和 Java 默认 ASCII 空白／数字，不等同于 DOM 文本提取，也不解码所有 HTML 实体。原插入的全角缩进与历史大小写行为保留，不按视觉效果改写原输出。

图片匹配保留原三组分支与贪婪属性选择：src 和 data-src 的位置会影响选中的地址，无引号属性不擅自修正，图片 URL 中的请求选项保留。JsExtensions 仅传正文，不传 redirectUrl，参考执行器只提取原 NetworkUtils 的 null-base 分支；地址按原 Kotlin 空白定义 trim，保持相对地址，不追加当前页面基址。非空 base 的其他网络用途未由该参考证明。

源码固定提交为 46a70d6d3aff72df13a0310ae6184a7f0839ab4a，四个 Git blob 与 SHA-256 见 Tests/ReaderTests/HTMLFormatReference.lock.json；原 HtmlFormatter 文件完整编译，网络 null 分支与参数模式、宿主函数按原文本提取。77 项 Kotlin 和 11 项 Rhino 输出先于原生实现固定，再与实际 JSC／原生模块比较。开发参考依赖仅在 .tmp 中，不进入 iPhone。

每次输入上限 2 MiB，输出 8 MiB、合计 16384 个正则匹配、原生处理 2.5 秒；进度回调可中止原生正则回溯，不能只在匹配完成后检查时间。调用共用每 VM 512 次状态宿主预算。未配对 UTF-16 代理、未实现 Java String 方法和超限明确保留引擎证据，书源 catch 后也不能变成检测通过。普通参数错误仍允许书源按原方式恢复。

本机 77／11 项原版对照与可中止回溯、预算检查通过。私有 CI 37184575445 对 3589a74 通过完整生产请求头／搜索／详情／目录／两章、图片保留、catch 分类、实际 WebKit／阅友及 iPhone 构建；不能据此标记全部 Java／Android／真机兼容完成。

```bash
bash scripts/check-html-format-host.sh
python3 scripts/check-html-format-reference.py --java-home /absolute/path/to/jdk17
```
