# 阅读引擎第一阶段

本轮交付目标：导入静态 HTML 书源后，选择书源搜索，进入详情和目录，打开正文。用项目自产 HTML 和书源夹具验证完整调用链、相对 URL、规则异常和分页边界，再编译设备包。

目录：`Sources/LegadoReader/` 放规则与流程；`App/ReadingViews.swift` 放阅读界面；`Tests/ReaderTests/` 放离线流程回归；`Vendor/SwiftSoup/` 保留固定上游源码、许可证和来源，禁止顺手修改供应商源码。

先支持 CSS 选择器与 `@text`、`@ownText`、`@html`、属性提取，以及简单 `class.name`、`id.name`、`tag.name` 默认规则。搜索 URL 支持 `{{key}}`、`{{page}}` 和受限 JS 表达式。详情 `tocUrl` 为空时使用详情 URL。目录分页、正文分页设循环检测和请求上限。

支持静态 JSON 请求头、GET／表单 POST 参数、UTF-8／GBK／Big5 解码，按搜索、目录、正文阶段分别校验规则。登录地址和未引用的 jsLib 元数据不再单独阻止公开搜索。跨站重定向移除自定义请求头，避免 Cookie 或 token 被转发。

补充负数／排除／多索引、多 class、children、textNodes、|| 备用、&& 合并、%% 交错，以及 ## 正则替换。正则超时和输出超限报错，不返回原文假装成功。

已接入 `@js:`／`<js>`、动态 header、URL 内表达式、静态 HTML 的 getString／getElements 桥、Base64 和内联 jsLib，并通过云端固定样本回归。未实现的宿主方法按 JS 异常报告。

执行器使用独立 JavaScriptCore VM，并通过运行时解析 WebKit 的 `JSContextGroupSetExecutionTimeLimit` 终止超时脚本。该接口属于非公开 SPI，仅用于既定自用包；接口不可用时拒绝执行，不退化为无超时线程。脚本与内联库共限 256 KiB、CPU 预算 0.5 秒、导出 JSON 限 8 MiB、嵌套解析最多 8 层。并未提供 JS 堆内存硬上限；iOS 27 的 SPI 可用性仍需真机验证。

不提供文件、进程和任意网络宿主对象；远程 jsLib、java.ajax、XPath、JSONPath 过滤器／函数、登录和 WebView 仍待接入；遇到未支持语法必须报错，不静默使用错误结果。此阶段不代表全面兼容 AOAOSTAR 书源，也没有 Android 差分验证证据。

引入 SwiftSoup 是因为系统库没有容错 HTML 和 CSS 选择器；固定版本、许可证与维护检查见 `Vendor/SwiftSoup/ORIGIN.md`。候选完整引擎仍需隔离 Java 宿主 API、网络和状态存储后再接入，不复制上游账号、分析和云服务。

JS 终止接口依据：[WebKit API 声明](https://github.com/WebKit/WebKit/blob/main/Source/JavaScriptCore/API/JSContextRefPrivate.h) 。不能用停止等待的信号量当作脚本已经终止的证明。

JSON 返回值使用独立节点类型，不伪装为 HTML。JSONPath 支持属性、带引号的键、通配符、递归属性、正负索引、索引并集和半开区间切片；过滤器、步长和函数明确报错。JSON 搜索、详情、目录、正文与 JSON POST 使用相同阅读流程，请求体按 JSON 序列化以保留中文和引号。

真实站点验证使用可选 ReaderProbe：从用户指定书源包按完整名称选择书源，搜索指定公版书名，读取匹配书目的目录和首章，仅记录结果数量及正文字符数。没有匹配书名、目录或正文时失败，不回退到其他书籍。它不替代固定样本回归，也不把站点网络失败归因于规则引擎。2026-09-29 的读书网《论语》检查已执行：收到搜索页但其中没有源规则指定的 `.searchlist` 节点，搜索结果为 0，完整流程未通过；不能把离线回归代替这一真实失败。

## 0.3.1 字段模板修复

用户截图中的番茄小说 2 搜索失败来自 `ruleSearch.bookUrl` 的 `{{$.book_id}}`，同一源的 `bookList` 使用 JSONPath `&&` 合并。已实现字段模板（JSONPath／明确前缀的规则／受限 JS）和 JSON 列表组合，不修改源数据或静默跳过异常。模板以当前节点为输入，输出为字面值，不再作为规则或脚本重复执行；检查空表达式、未闭合、引号和对象花括号、结果大小、递归及 JS 超时。使用自产两本书 JSON 验证 ID 各自绑定与完整离线阅读流程；2026-09-29 云端 24 组回归及 iPhone 构建通过。该源的 init、java.ajax 等后续能力仍未接入，不以搜索修复承诺整源可读。

## 0.3.2 搜索响应分类

已用应用的 Foundation 下载器复现番茄小说 2 的 HTTP 200／`code=100103`／`message=PARAM_INVALID`／`data=null`。去掉原源关键词后的 `$` 和同集合另一套既有参数均未恢复，暂不改写书源请求。修复搜索列表为空时的响应分类：明确业务错误、可识别的网页验证、确实存在的空 JSON 列表、无法确认原因的未匹配分别处理。不根据 HTTP 200 推断成功，不向用户显示原始响应中的凭据或 HTML，不把任意非零 code 都判为失败。正常非空结果保持原行为。已用实际错误结构及自产成功／空数组／缺字段／403／验证页样本验证，25 组云端回归和 iPhone 构建通过。未改变源请求参数，也没有恢复番茄真实搜索；不能将错误提示修复当作站点已恢复。
