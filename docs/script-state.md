# 脚本变量、缓存与登录宿主

以 source-rule-contract.md 的固定历史提交为依据，独立实现行为；不复制 Android 实现为运行依赖。新增核对文件：BaseBook.kt（Git blob a469dcd99da68d3951a034c5715327e9f4c91900）、BookChapter.kt（558f03e84b68351fd2876b7050d981a1c6365456）、RuleDataInterface.kt（c7a58ce4020d198b9edaaf788c82aea598437421）、CacheManager.kt（a24f2bdd36deeb816b4f18b79e6c81d310895131）。下载内容均核验 Git blob SHA-1。

## 变量与对象

source.get/put 是源内键值；source.setVariable/getVariable 是另一个完整自定义字符串，null 清除。source.getTag 返回源名称，getKey 返回源地址，getSource 返回当前脚本的同一个 source 对象。book/chapter.getVariable 仅读取自身；putVariable 保存字符串，null 删除；固定 Book 和 BookChapter 覆盖方法始终返回 true。book.get/put 使用自身 custom 键。

java.put 与 @put 写当前章节、书籍或源作用域。java.get 与 @get 按章节、书籍、源顺序读取非空值；java.get 的 bookName/title 使用本次书籍／章节绑定。搜索先解析书名、作者，再解析书籍 URL；目录字段提取期间已有当前 chapter 对象。待解析项获得 URL 后绑定持久身份。状态按源、书籍和章节隔离，标识包含原请求规则；名称空间用 SHA-256 编码。持久 null 标记阻止旧快照恢复已删除值。

iOS 默认实例在应用私有 Application Support 保存一个原子 JSON 文件，权限 0600，启用首次解锁后文件保护。所有阅读器共享同一实例；宿主不接收文件路径。注入实例及 macOS 探测默认仅在内存运行，文件回归显式注入任务临时地址。损坏、未知版本、超限或写入失败明确抛错，不回退为空状态。单值最多 1 MiB、总编码最多 4 MiB、最多 4096 项；现有单变量作用域最多 256 个值。原 Android 大变量数据库机制没有照搬，Java 对象和超出这些范围的状态不能视为兼容。

## 缓存

cache 是按调用方键共享的应用缓存，保留原全局命名语义。put/get 使用字符串；getInt/getLong/getDouble/getFloat 返回数字或 null。getLong 超过 JS 精确整数范围明确拒绝。字节工具产生带非枚举类型标记的有符号数组，cache.put 将其存入字节区，getByteArray 恢复标记。putFile/getFile 使用独立字符串区，不暴露真实磁盘路径。delete 清理关联区，deleteFile 仅清理文件区。

putMemory/getFromMemory/deleteMemory 仅保留本实例可序列化数据；getMemory 是额外兼容别名。cache.put 同时保留原始 JS 数据的可序列化副本，get 仍读取持久字符串；对象引用身份、Java 对象和任意不可序列化值未实现。有效期以秒计，零为永久，非负整数，最大 Int32。读到期值返回 null；实现严格到期，未照搬 Android 字符串内存命中绕过期限的行为。缓存与变量合计受存储边界约束。

## 请求头与登录

source.getHeaderMap(false) 解析静态或动态源头；true 合并登录头，大小写不敏感覆盖且不产生重复字段。缺 User-Agent 时使用显式 iPhone Safari 默认值，不冒充 Android 的用户配置或设备实际 WebView UA。错误保留，没有照搬原 getHeaderMap 吞异常后返回默认头的行为。动态头递归最多 8 层。

putLoginHeader 保存字符串 JSON 并替换当前源 Cookie；removeLoginHeader 清除头和该源 Cookie。正常阅读请求自动合并，脚本同源 ajax／默认 connect 在请求时重新读取，立即使用刚保存的头。显式 connect/get/head/post 保持既有头部语义。登录头沿用原 CacheManager 的字符串存储方式，位于应用私有保护文件。

getLoginInfo/Map、putLoginInfo 和 removeLoginInfo 操作当前源登录字符串；iOS 默认实例使用私有 Keychain，设备解锁时可访问，不跨设备同步。测试／注入实例仅保留内存，避免触碰用户钥匙串。单源登录字符串最多 64 KiB；钥匙串错误明确返回，不冒充保存成功。没有使用 Android ID 派生 AES，也不声称支持读取 Android 的加密缓存格式。

登录输入 result、getLoginInfoMap／getLoginHeaderMap／getHeaderMap 支持常用 Map 的 get／put／remove／containsKey／containsValue／size／isEmpty／clear／putAll；缺失键的 get 返回 null，同时保留属性访问和 JSON 序列化。keySet／values 提供 contains／size／toArray／iterator；未实现全部 Java 集合类型、反射或对象身份。方法同名键仍由 get 读取，不丢失登录字段。

source.login 执行配置的 login 函数，保留函数缺失／脚本错误；纳入现有 JS CPU 和代码边界。loginUi 的 text／password／button 已接入 SwiftUI 表单。按钮执行 loginUrl 脚本加 action，result 是当前输入，不自动覆盖保存值；默认登录先保存按原名称映射的文本，再执行 source.login。最多 64 行／64 KiB，style 的 Android Flex 布局未等价移植，iOS 使用表单排版；绝对 HTTP／HTTPS 按钮地址由用户点击打开。

loginCheckJs 在搜索／详情／目录／正文及分页收到响应后执行，result 包含 StrResponse 的 body()／getBody()、url()／getUrl()、code()、headers() 等读取方法，返回对象进入解析阶段。保留 HTTP 错误正文使 401 能进入检查；检查仍返回非 2xx 时保留响应错误。java.getStrResponse(js,regex) 在该上下文重取原请求，重新合并登录头和 Cookie，保留方法／body／显式头及自动网页选项；最多 8 次。错误返回类型或脚本保留 loginCheckJs 字段及原因待确认。完整 OkHttp raw 响应／AnalyzeUrl 类型、Java 集合／流／Rhino source 对象仍有边界；真实账号、验证码和 Keychain 需真机验证。

java.bytesToStr 提供默认 UTF-8 和现有编码的解码，UTF-8 错误字节使用替换字符；其他编码无效数据明确拒绝。java.log 返回原 JS 值，仅保留最近 32 条、每条最多 2048 字符的私有内存消息，不打印到公共日志；Java logType 仍未实现。longToast 使用现有提示宿主，没有 Android 消息时长语义。

0.11.0 统一 java.get 与 @get 的 bookName/title 特殊值，并拒绝字节数组中的 Boolean／小数／超范围值；内存读回字节仍保留类型。每次脚本的变量、缓存、登录头及日志宿主共限 512 次，超限明确报告执行边界。

源／书籍／缓存的 void 方法返回 JS undefined，putVariable 返回布尔值，source.put／java.put 返回保存字符串；不将这些返回类型统一成 null。变量 API 接受合法空字符串键，规则指令仍独立校验语法。

编码增加 US-ASCII、ISO-8859-1、UTF-16／BE／LE、Windows-1252、Shift-JIS 和 EUC-JP。ASCII／Latin1 的无法表示字符按 Java 字符串编码替换为问号；UTF-16 默认编码使用大端 BOM，默认解码识别两种 BOM、无 BOM 时使用大端，显式 BE／LE 保留 BOM 字符，遵循 [Java 字符集规范](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/java/nio/charset/Charset.html)。UTF-16 解码替换无效编码单元；其余可选编码的完整映射和无效字节替换行为仍须差分，不能声称所有 Java Charset 等价。

0.11.0 进一步核对 JsExtensions 的工具签名。java.encodeURI 按 [Java URLEncoder](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/java/net/URLEncoder.html) 做表单编码，空格为加号，支持现有字符集；JS 全局 encodeURI／encodeURIComponent 保留各自语义。timeFormatUTC 的第三参数按 SimpleTimeZone 的毫秒偏移执行，不按小时；目前限 ±18 小时，并保留毫秒余数，完整 Java 日期格式语义仍需差分。

Base64 文本默认／字符集重载对照固定依赖 Hutool 5.8.22；接受两种字母表、忽略非字母表字符，null 保持 null，非法 UTF-8 用替换字符。数值 flags 和字节数组重载对照 [Android Base64](https://developer.android.com/reference/android/util/Base64)，保留 URL_SAFE、NO_PADDING、NO_WRAP、CRLF、76 列换行、可选完整填充与空值区别；flags 为 Int32，其他位按原工具忽略。不是将 Android 所有编码／加密类型移植完成。EncoderUtils.kt Git blob 为 97f4d1dca68d007bfb6c39d292447e3519380d9f，Hutool 解码及 Base64 封装分别核验 92b95cb33f66164ae944585489a519eaad009c49／def62a6e69c68ebf655ff1a0d8831d19791bace6。

0.12.1 区分已确定的非法 flags 参数与来源不确定的损坏编码数据：前者为规则配置参数错误，后者保留明确解码信息、阶段与原因待确认，不推断书源配置错误、引擎缺口或网站失效。生产检测覆盖有效响应与损坏 Base64 正文；未知算法和实际缺失接口仍为兼容边界。

JS 返回值继续先序列化为 JSON，大小限 8 MiB；改用预先捕获的 JSC JSON 函数重新解析，经 512 层／百万节点检查后转换，避免 Foundation JSON 解析器吞掉字符串开头的 U+FEFF。这一验证覆盖规则返回、对象键和嵌套数据，未以此宣称所有存储／解析器的 Unicode 行为等价。

0.12.0 提供 digestHex(data,algorithm)、digestBase64Str(data,algorithm)、HMacHex(data,algorithm,key) 和 HMacBase64(data,algorithm,key)，data／key 使用 UTF-8 字符串；六种摘要 MD5、SHA1、SHA224、SHA256、SHA384、SHA512 及对应 Hmac 算法，SHA 为 SHA1 别名。输出为小写十六进制或无换行 Base64。沿用工具输入 2 MiB／其他参数 JSON 1 KiB 限制；未知算法明确拒绝，不将 SHA3、SM3 和完整 Java SecretKey 冒充为已实现。测试向量核对 [RFC 2202](https://www.rfc-editor.org/info/rfc2202/)／[RFC 4231](https://www.rfc-editor.org/info/rfc4231/) 及 Python hashlib／hmac 独立计算，并使用生产检测器验证签名请求头在全部阅读阶段生效。

验证入口与当前结果见 ROADMAP.md；本机存储检查、完整阅读回归、iPhone 构建和设备验收分别记录。

当前对称／RSA／签名对象和旧接口的范围见 [加密宿主](crypto-hosts.md)。
