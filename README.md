# Yuedu iOS

字体 queryTTF／queryBase64TTF 和 replaceFont 已接通有界原生轮廓解析、二进制下载及源会话内缓存，详细接口和 Map 边界见 [字体规则](docs/font-rules.md) 。

java／source.toNumChapter 接通原章节数字转换，目录提取、formatJs、请求头和正文可共用；返回已登记 Java String，原首匹配、全角／中文数字和溢出行为由固定输出约束，见 [章节数字](docs/chapter-number.md) 。字体的字符串／整数返回对象和 Integer 包装键支持已测方法；Integer 的解析、进制和位运算范围见 [Java 类桥](docs/java-types.md) 。

为 iPhone 独立运行、兼容 Legado 书源而建立的自用阅读器项目。

搜索列表支持原 `-`／`+` 修饰及字段执行顺序；字段与 URL 共用原标签分段，模板展开后处理 URL 首尾空白。目录支持有界多页汇总，GET 按原请求行为忽略 body 选项；执行上限和实际书源检查见 [阅读引擎](docs/reader-engine.md) 与 [逐源记录](docs/live-source-checks.md) 。

空前置正则可从原页面元标签读取书名和作者；搜索与详情共用原书名／作者格式化，清理“作者：”等固定前缀后仍严格核对身份。

HTTP 页面按声明编码替换无法转换的字节，避免少量坏字符使整页无法读取；优先使用 HTTP 头，其次是已有 meta 识别，并按原行为移除 UTF-8 BOM。脚本、签名和请求编码继续使用各自原有规则，具体范围见 [执行约定](docs/source-rule-contract.md) 。

搜索关键词在请求实际引用时才编码，可先用书源的繁简转换表达式生成 Big5 等字符。HTML 详情 init 保留全部选中节点；JSONPath 的裸路径和前导点按原入口处理。目录下一页指向当前响应时按原规则结束，其他分页循环仍报告失败。

书源网址 `#` 后可保留作者备注等标识；整体无法用作请求基址时，使用备注前的有效地址解析相对请求。原始书源标识、脚本字段和保存状态保持不变，协议及凭据检查继续执行。

HTML 列表脚本支持起点原规则末尾无 else 的 if：条件不成立时保留前一条语句的列表结果，验证后仍返回重取的列表。规则不做永久改写；语法解析与脚本共享 CPU 限制，资源来源见 [列表规则解析资源](Vendor/JSRuleParser/NOTICE.md) 。

有效 JSON 规则收到空白或 HTML 等其他响应时，界面显示响应格式不符及原规则字段；不误报该 JSON 语法尚未兼容，也不据此认定整源失效。真正未知或非法语法仍分别报告兼容或配置问题。

字段脚本支持执行前替换 `{{$.id}}` 和 `@get:{变量}`，用于七猫等源的逐书请求签名。代码内明确创建的 JavaImporter 的 with 块直接函数声明支持保留导入作用域，正常退出时外部取得最终声明的版本；普通 with、动态导入来源、提前退出和完整 Rhino 作用域不由此扩大，具体范围见 [引擎说明](docs/reader-engine.md) 。

HTML／JSON 前置列表可作为集合传给脚本，支持无参 toArray；HTML 列表脚本也可返回 JSON 书籍记录。org.jsoup.Jsoup.parse 复用现有 HTML 解析器，提供已测 parse／select／text／attr 读取，不提供 Jsoup 网络或文件访问。Connection 请求头支持 keep-alive／close；源标识不能作为网址时，有效的静态绝对搜索入口可提供请求源站，源标识与存储键保持不变。

单书籍／目录链接的默认 HTML 规则取首个非空属性值，属性去重；普通文字提取保留多个结果，空书名节点不影响其他书籍。默认 User-Agent 沿用固定原阅读的桌面 Chrome，书源自定义请求头继续覆盖。JSONPath 支持 `$.[*]`、`$.items.[0]` 等点后括号写法；JSON 的 `||` 分支能继续有效路径，JSON 脚本切换 HTML 后可使用已有元素接口。请求体支持已知未加引号的 key／page 参数，保持字符串与数值类型，并保留原单次安全替换。

静态请求参数在严格解析失败后支持原 Gson 的裸键／字符串、注释、分号、重复键和数组空项，沿用已有解析边界，不执行代码表达式。`{webView:“true”}` 的弯引号保留为原字符串，按原选项启用自动网页。正文请求失败保留实际正文阶段及来源规则字段。

书源可声明与最终请求主机及有效端口相同的 Host，支持主机名大小写、默认端口和 IPv6。原生 HTTP 还支持 IP 地址与不同域名 Host 的虚拟主机，连接目标保持原 URL；同源跳转保留 Host，跨源跳转清除自定义头。HTTPS／网页宿主的不同虚拟主机仍为明确兼容边界；请求头注入、重复字段、Content-Length／Transfer-Encoding 仍拒绝。

正文为空时会核对网站验证页、明确的“章节内容当前不可用”错误页和接口错误；有效正文中的同名词语不据此被判成错误。完整阅读检测继续区分身份核对、两章正文、网站响应和引擎边界，规则行为依据见 [执行约定](docs/source-rule-contract.md) 。

登录检查返回的服务器响应保留 Content-Length 等响应头元数据，限 64 KiB，不将它们当作请求头发送。目录跳过无章名的提示节点，保留卷标题和真正章节；跳过前的字段错误继续报告。静态检查按完整规则链扫描脚本，已支持的 JS 后续提取／正则不误标为不支持，后续脚本中的未知宿主仍保留提示。

登录预填复用原阅读保存 Map 的字符串转换，支持数值原文、布尔和嵌套 JSON、键值数组及原宽松语法；只读取 text／password 对应字段，空值与损坏保存值显示为空。选中值无法由 Swift 正确表示或输入名称发生原 UTF-16 冲突时，会报告兼容边界；接口和验证入口见 [登录 Map](docs/generic-maps.md) 。

java／source.htmlFormat 提供原 HTML 段落、空白及图片标签格式化，返回已登记 Java String；保留图片地址与请求选项的原规则，具体语义及检查入口见 [HTML 格式化](docs/html-format.md) 。

java／source.s2t 和 t2s 使用随应用携带的原版词典、UTF-16 最长词语匹配和阅读保留词，独立在手机执行；返回已登记 Java String，详细语义及资源／检查入口见 [繁简转换](docs/chinese-conversion.md) 。

java／source.toURL 提供 HTTP／HTTPS／FTP／file／jar 的已测纯地址解析、原查询值解码和 Java String 字段，按固定 Android 行为处理路径、端口和 UTF-16 分隔符；查询 Map 提供已测字符串／null／函数值读取和修改，字符串属性与方法同名键按原规则访问；URL／Map 的 getClass 按原包装返回 null，详细接口及对象边界见 [URL 宿主](docs/source-url.md) 。

Java String 提供已测 UTF-16 查找、截取／子序列、Unicode code point 读取／计数／前后偏移、Java trim／hashCode、compareTo／compareToIgnoreCase、equalsIgnoreCase／regionMatches、strip／stripLeading／stripTrailing／isBlank／repeat 和字符／字面量序列替换；支持 toCharArray、getChars、getBytes 四参数低八位复制、char[] 构造及 valueOf／copyValueOf 字符数组重载。split 支持原 Android fastSplit 的单字非元字符／转义元字符路径及 limit，返回固定长度的 Java String[]，保留空项、成员类型、修改和共享空数组身份。大小写与空白使用固定 Android 行为，保留表情的双字符索引、Rhino 参数转换、数组快照／临时 JS 数组转换、返回 String 身份及固定 Android 差异，详细方法和原版检查入口见 [Java 类桥](docs/java-types.md) 。

当前包含 Swift 书源导入模块、原生 SwiftUI 导入与阅读界面和本地检查工具。设备包需自行签名后安装，当前验证状态见 `ROADMAP.md`。

模块支持 HTTP／HTTPS 地址解析、`legado://import/bookSource?src=…` 深链、AOAOSTAR 静态目录，以及单条／数组／`bookSources` 包装格式的 JSON。保留原始规则和未知字段，报告损坏项；同标识重复项保留最后一项。应用界面支持链接下载、目录分组、导入预览、书源保存和名称筛选。导入仅标记格式正确；列表显示域名、本次实际阅读阶段和完整检测报告。报告重启后保留，源规则或引擎修订变化后显示过期；普通阅读阶段状态只保留本次会话。点击书源可进入搜索、目录和正文。支持范围由 HTML 规则、请求参数与 JS 桥共同决定，不支持的语法会报错；字段提取支持 `{{$.book_id}}`、`{$.wapBookId}` 等模板，JSON 列表支持合并、备用与交错组合。搜索为空时会区分可识别的接口错误、网页验证、确实存在的空 JSON 列表和无法确认原因的规则未匹配。具体范围见 [引擎说明](docs/reader-engine.md)。

登录 Map 接通已测 Java String 返回值、键优先、忽略属性删除、同类方法借用和集合视图；原配置的 String JSON 适配保留数值拼写、null、嵌套文本和 UTF-16 键顺序。具体支持、容量及验证入口见 [登录与请求头 Map](docs/generic-maps.md) 。

变量支持 `java.put/get`、`@put/@get` 和 source/book/chapter 自身变量，按源、书籍、章节隔离并持久保存，null 删除不会被旧快照恢复。缓存提供字符串、数值、字节、文件字符串及内存接口和过期时间；变量与缓存只使用应用私有存储。登录脚本可保存／清除登录头及登录信息，普通请求自动合并登录头；iOS 登录信息使用私有 Keychain。具体语义、容量和原实现差异见 [脚本状态与登录宿主](docs/script-state.md)。XPath 使用系统 libxml2，支持节点、属性、文本、条件与标准函数；执行限制要求 iOS 16／macOS 13 或更新系统，拒绝加载外部资源。

`java.encodeURI` 使用 Java 表单编码和可选字符集；全局 JS URI 函数保持自身语义。Base64 支持文本字符集／数值标志重载和字节数组、URL_SAFE、填充及换行；`timeFormatUTC` 使用原工具的毫秒时区偏移。接口边界和执行限制见脚本宿主文档。

摘要／HMAC 提供原字符串签名的 `digestHex`、`digestBase64Str`、`HMacHex`、`HMacBase64`，支持 MD5、SHA1、SHA224、SHA256、SHA384、SHA512 及对应 Hmac 算法；输出为小写十六进制或无换行 Base64。对称加密对象、RSA／ECDSA 签名对象及 AES／DES／3DES 旧接口已接入系统实现；ECDSA 覆盖 P-256／P-384／P-521、五种 SHA 与 NONE 签名。密钥提供 DER／Base64 读取、算法／格式及读取快照；范围、历史参数差异及具体边界见 [加密宿主](docs/crypto-hosts.md)。

签名工厂支持 getSignature／setSignature，与 Java Signature 的分段更新、签名、验签共享实际状态；密钥快照可用于 Java 签名初始化、KeyFactory 和另一工厂。普通密码异常可由书源处理，明确宿主缺口及密码／编码调用预算不能通过 catch 或结果转换绕过。

MD5withRSA 已接入签名工厂和 Java Signature，使用 PKCS#1 DigestInfo 编码，签名字节由原版对照约束；支持现有分段／Charset／共享对象接口。明确未实现宿主和 JS 侧类型超限在库、主脚本及结果转换后保留，不能靠返回回退正文变成检测通过。

对称对象的 getCipher 返回稳定的实际 Cipher，外层加解密、setMode／update 和底层分段调用共享消息状态。setParams 与 IvParameterSpec／GCMParameterSpec 更新下一次初始化参数，getSecretKey 保留对象身份并返回编码快照。CipherMode 和六种 Charset 重载、外层 ZeroPadding／底层 NoPadding 的区别由原版对象输出约束；具体接口与检查入口见 [加密宿主](docs/crypto-hosts.md)。

init(String, SecretKey) 可以更换已支持算法和密钥，新 Cipher 与旧引用独立，参数重新配置；原有密钥快照仍可读取，传入密钥对象保持身份。null／短密钥保存后的实际调用失败保留具体原因，不复用旧密钥；原版历史状态由对象对照约束。

Cipher.getParameters 可读取 AES／DES／DESede／Blowfish IV、GCM 和 OAEP 的独立参数快照，AlgorithmParameters 支持已测 DER 编码、重建和 Cipher.init 复用。单次初始化、编码格式及参数差异由原版对照约束；详细接口见 [Java 类桥](docs/java-types.md)。

Cipher.update／doFinal 支持 byte[] 输出数组及偏移重载，返回实际写入长度；容量不足后可换数组重试，支持输入输出共用数组。输出范围、分段状态和失败重试由原版用例约束。

Cipher.wrap／unwrap 使用已支持对称密码封装真实密钥编码，解封为可传给 Cipher／Signature 的 SecretKey 或 RSA／EC 公私钥。WRAP／UNWRAP 与普通更新／终结模式分别校验，Hutool.setMode 共用同一对象；编码快照、重复操作和 GCM nonce 行为由原版输出约束。

Java Cipher 的 RSA PKCS1／NoPadding／OAEP 可使用已登记 RSA 公私钥，支持单块分段缓冲、输出数组、短容量重试及密钥封装／解封。OAEP 接通 MD5、SHA1／224／256／384／512、分别指定的 MGF1 摘要及 PSpecified 标签；空输入、补零、密文错误和超长消息状态由原 JDK 输出约束。详细范围见 [Java 类桥](docs/java-types.md)。

Charset／StandardCharsets 提供六种标准字符集及已登记别名，String 和签名对象可传入 Charset。字节编码与生产请求共用实现，ASCII 错误字节、UTF-16 BOM 和损坏代理对按固定原版输出处理；具体对象及字符集边界见 [Java 类桥](docs/java-types.md)。

编码数据损坏时保留失败阶段并显示原因待确认，避免将可能来自网站响应的数据错误直接归为书源配置错误；已确定的非法标志参数另行报告。

`Packages`／`JavaImporter` 的常用 Java 字符串、密码、密钥工厂、签名、Base64、字节数组、摘要和 Mac 类已接入有界原生桥；支持书源常见的 `with(imports)` 分段加解密与签名路径，全局 JS String 保持原样。类与重载范围、原版参考及独立检查入口见 [Java／Android 类桥](docs/java-types.md)。未知类明确报兼容边界，不能用类名存在证明完整 Java／Rhino 等价。

脚本网络提供 `java.ajax/ajaxAll/connect`、双参数 `java.get/head` 和 `java.post`；`ajaxAll` 返回响应对象数组，响应对象提供 `body()`、`code()`、`header()`、`headers()`、`url()`。get／head／post 保留重定向状态和 Location，HEAD 不返回正文；connect 接受可选 JSON 请求头字符串，有显式头时替代源默认头。单参数 `java.get` 仍读取变量，`java.put` 返回保存值。请求限 HTTP／HTTPS，并限制时长、次数和响应大小；ajax 和无显式头的 connect 仅向同源地址附加默认源请求头。原 Rhino／Jsoup 完整响应类型和同名属性重载仍有边界。

每个书源阅读会话使用独立的内存 Cookie 容器，普通下载与脚本请求共享，并随书籍进入目录和正文。`enabledCookieJar` 关闭时停止自动收发 Cookie，显式 Cookie 请求头和脚本手动读写仍保留。脚本手动设置时略过无等号／空白片段，避免登录清理留下空白时中止；整串注入与数量限制仍校验。脚本另提供日期格式化、MD5、十六进制、字节数组和 AES 的 ECB／CBC 解密工具；详细限制见引擎说明。

静态请求选项、嵌套请求头与 JSON 请求体支持单引号字符串，非法参数会标明失败阶段。`java.getElement` 返回元素集合，提供长度、索引及 text／attr 等方法；`java.setContent` 更新脚本解析内容与链接基址。

搜索、详情、目录、正文及其分页使用同一个 GET／POST 请求解析器，保留提取链接的请求选项和响应基址。支持请求级头覆盖、字符串／JSON 请求体、平衡括号的内嵌表达式、搜索页码 `<第一页,后续页>` 和选项 `js` 改写地址。同一个 POST 地址的不同书籍／章节按原链接规则区分，分页循环比较地址、方法和请求体。书籍／章节列表保存链接时不执行其中的 URL 脚本；请求失败显示具体规则字段。

URL 支持普通文本与 `<js>…</js>`／`@js:` 连续段及 `@result` 传递，之后再展开关键字和请求参数。目录汇总后统一处理 `-`／`+`、重复条目、formatJs 的共享 gInt／index，保留卷、VIP／已购标记和更新时间。卷标题不进入正文抽查；目录重试执行 preUpdateJs。单下一页递归跟随，多 URL 分页按列表汇总且不递归跟随子页面；目录与正文各最多 256 页，目录原始响应累计 64 MiB，正文合并文本含页间分隔符最多 8 MiB。正文分页遇到已知下一章停止，全文合并后执行正则或 JS 替换。页数超限与重复请求分别提示，均不返回半章；格式／更新脚本失败保留字段，不自动判成整源失效。

冒号正则列表支持连续 `&&` 匹配、捕获组和 `$1` 等后续字段取值；保持原始响应文本，不先经 HTML 重写。默认选择器方括号区间包含末端，支持正负索引、步长和排除；点后冒号仍表示多个索引。JSONPath 末端多属性选择返回合并对象，缺失属性略过、显式 null 保留；复杂 Jayway／Java 正则行为仍须分别验证。

JSONPath 支持常用过滤、嵌套路径过滤，以及固定 Jayway 的 length／size、数值聚合、concat／append、keys、first／last／index 函数。JSON 文本和多属性选择保留原提供器的键插入顺序；程序生成对象的原顺序仍有边界。字符串／列表转换保留 null、嵌套数组／对象、集合及数字文本类型。切片沿用固定版本行为，第三段数值不会作为步长执行。`java.getString(rule, Boolean)` 的第二参数控制 HTML 4 实体解码，URL 参数位于第三位；getString/getStringList 可使用显式 HTML／JSON 文本，简单对象内容按直接键访问。字符串列表保留项内换行，URL 列表去重。复杂对象宿主与其余解析器边界见引擎说明。

`jsLib` 支持内联代码及原阅读的名称到远程 HTTP／HTTPS URL 的 JSON 映射，按声明顺序执行。代码下载有大小、次数和时长限制，并在当前书源阅读会话内缓存；每次规则仍使用新的脚本 VM。内联和远程库均显示共享作用域待核对的 review，样本通过或搜索为空仍保留该提示。规则语法缓存不保存书籍响应，检测信息在后台计算，原始书源规则保留。

`@@` 使用默认选择器语法，`@CSS:` 才指定纯 CSS。已识别的 `header.proxy` 代理配置尚未实现，会报告兼容边界，不会当作普通请求头发往书籍网站。

书源页提供“网页登录／验证”入口，也可由 `java.startBrowserAwait` 打开应用内网页。完成后先同步独立 Cookie，再按原两参数默认行为重取最初请求 URL；第三参数 false 时返回当前浏览器 HTML。重取失败保留网络／响应原因，浏览器确认不等于书籍请求成功。点“取消”或返回中断等待。网页使用非持久数据容器，等待限 5 分钟和每阶段 3 次，不向其他书源同步会话。显式登录脚本由该入口执行，配置表单使用“书源登录”入口。

URL 的 `webView`／`webJs`／`webViewDelayTime` 及 `java.webView`／`webViewGetOverrideUrl` 使用后台网页宿主。GET 直接加载，POST 先提交再渲染返回 HTML；正文可使用 ruleContent.webJs 默认脚本。取消、超时和迟到回调保留失败，`java.webViewGetSource` 和正文 `sourceRegex` 可捕获实际资源 URL；未捕获时保留原因待确认。具体范围、等待边界及原 Android 行为差异见 [自动网页宿主](docs/automatic-webview.md)，真实站点及设备验收见进度文档。

书源 `concurrentRate` 接入同源共享的串行毫秒间隔与原固定窗口；搜索至正文、脚本 HTTP、自动网页 POST 和登录后重取共用状态，失败／取消释放。非字符串值按原 Gson 字符串适配器转换，保留浮点／指数／负零的原写法；保存和重新导入保持原 JSON。原计数边界、执行预算和原 Kotlin／Gson 对照入口见 [书源请求频率](docs/source-rate.md)。

## 本地验证

书源列表可进入“检测筛选结果”，单条源可进入“兼容清单／完整阅读检测”。先显示不执行脚本的静态字段／宿主检查，主动启动后顺序验证搜索、详情身份、目录和两章正文，可随时停止。留空关键词时使用 `ruleSearch.checkKeyWord`，源内也未指定则记录未检测，不发请求。普通检测先选择书名或作者与关键词相关的样本，支持空白、大小写和固定繁简转换；没有相关结果就保持待确认，不读取无关书籍。指定书名的探测仍要求精确匹配。报告记录时间、关键词、样本、阶段和数量；只有身份一致且两章正文达到 100 个非空白字符、内容不同才显示样本链路通过。缺身份规则为部分验证，网站错误、网络、人工验证、配置和兼容问题分别记录，不将一次失败认定为整源失效。报告保存在本机，规则或引擎变更后显示过期。

详情规则支持 `init` 选择节点或执行 JS 转换，带后续提取的 `<js>…</js>` 可在 HTML 与 JSON 间转换；JSON 列表可先选择节点再交给 JS。阶段规则对象也接受原始 JSON 字符串形式；第四个正则分隔段先提取第一个匹配再替换。已登记但尚未实现的宿主调用返回明确兼容边界，普通 JS 异常仍保留待确认原因。完整格式及原始源码依据见 [规则执行约定](docs/source-rule-contract.md)。

正则替换的数值／命名捕获、转义、子串重新匹配和非法模板字面回退由 104 项固定原 JDK 输出约束。当前 Mac 可运行 `bash scripts/check-regex-host.sh`，重查原输出用 `python3 scripts/check-regex-reference.py --java-home /absolute/path/to/jdk`；参考依赖沿用固定开发测试 JAR，不进入应用运行链。该检查也纳入完整阅读回归。

String matches／replaceAll／replaceFirst 和 split 使用固定 Android ICU 内核，Pattern／Matcher 已测方法保留原 UTF-16、捕获、Java 模板／返回对象和普通异常，匹配快照与更换正则按原 Android 状态执行。`bash scripts/check-string-regex-host.sh` 运行实际 JSC 的原输出及资源限制检查；首次会下载校验固定 ICU 源码到项目 `.build/android-regex/` 并本地编译，不安装全局依赖。方法／资源范围见 [Android 正则运行桥](docs/android-regex-runtime.md)。

原 Android String／Pattern／Matcher 正则开发对照使用 `python3 scripts/check-string-regex-android-reference.py --download --java-home /absolute/path/to/jdk`。入口校验固定原 Java／JNI、ICU 76.1 全部源码与 Unicode 数据，运行 261 项正则、12 项状态、19 项对象状态和 154 项拆分的真实 Rhino 输出；桌面与 Android 输出分别保存。开发绑定范围与使用要求见 [Java／Android 类桥](docs/java-types.md)。

原脚本库作用域开发对照使用 `python3 scripts/check-shared-scope-reference.py --download --java-home /absolute/path/to/jdk-17`，校验固定原 ScriptBindings／getRuntimeScope，并运行 116 个自产用例、173 次规则调用的原 Rhino 密封／原型／状态／声明／eval、语法错误和函数调用输出。参考不运行真实书源或 Android 缓存服务，说明见 [共享脚本库](docs/shared-js-scope.md)。

原解释器的独立开发检查保存于 `Tests/RhinoAOTTests/`：锁／monitor 使用 `scripts/check-rhino-aot-locks.py`，协程编译器使用 `scripts/check-rhino-aot-compiler.py`。后者需要现有 JDK 17、固定开发仓库和源码缓存，校验原失败、10 组活跃参数类型及错误拒绝；`--arrays` 检查 16 组数组元素边，`--erased-arrays` 检查 32 组恢复后的类型并复验旧 16 组，`--names` 检查反射依赖的早／晚发现与重载，不调用网络或 Maven。参数与运行边界见 [原解释器评估](docs/rhino-aot-evaluation.md)。

`scripts/check-rhino-aot-date-reference.py` 核对原 Rhino 的 168 组 UTC 日期输出和故意错误；可检查预先构建的 C 程序输出，但不承担该程序的构建。固定输入与参数见 [开发检查说明](Tests/RhinoAOTTests/README.md)。

`scripts/check-rhino-aot-usage.py` 核对编译器 32 组原定义／用法及异常 spill 输出，验证稠密集合存储修补和固定内存失败；它只影响开发检查，不改变应用预算。

原阅读的 ClassShutter／WrapFactory 开发对照使用 `python3 scripts/check-java-access-reference.py --download --java-home /absolute/path/to/jdk-17`，逐字节校验固定的六个原文件，复核 62 项真实 JDK 对象输出。生产桥对照其中 57 项已实现输入，五项包解析差异保留。`python3 scripts/check-java-types-reference.py --reader-wrapper --java-home /absolute/path/to/jdk-17` 复核 995 项类型输入的独立原包装输出；参数／签名／对称／Key／类调用／Proxy 分别追加 `--parameters-objects`／`--signature-objects`／`--symmetric-objects`／`--key-objects`／`--class-objects`／`--proxy-objects`／`--brand-objects`。品牌参考另固定 76 项原输出；生产检查按真实系统接口运行，缺少 Error.isError／Promise.isPromise 时显式报告 UNVERIFIED。Key 参考保存 208 项原输出，生产检查其中 204 项；默认 JVM 与原包装的 getter 调用差异独立保存。类调用的 210 项及 Proxy 的 118 项已测生产输出复用独立原期望；具体类转换返回原包装实例，instanceof 仅接受真实实例。已测 Java／Symbol 包装对象不能用作 Proxy target／handler，Key 转换保留代理及撤销后的原异常与零 getter 次数；内部 Java 桥使用预先捕获的构造路径。Class 参数的原异常可以由规则捕获；三个参数方法保留同类方法身份、继承接收者及赋值／删除行为，已测原生 Key 类型检查不读取用户属性或改变集合数据。Android／Okio 元数据不能代替 ART 或完整阅读宿主。说明见 [Java／Android 类桥](docs/java-types.md)。

标准 JS String.normalize 使用固定 Android ICU 76.1／Unicode 16，参数转换顺序、普通错误、不可构造和原始 UTF-16 按原阅读对照。`python3 scripts/check-string-normalization-reference.py --java-home /absolute/path/to/jdk-17 --download` 复核 76 项原包装／默认输出与源码锁；`bash scripts/check-string-normalization-host.sh` 验证官方数据及全部未列出码点，已纳入完整阅读检查。Swift／JSC 回归另核对官方 19965 行的 399300 次输出。数据只用于测试；接口及资源范围见 [规范化规则](docs/string-normalization.md)。

在 macOS、可用的 Swift 编译器和 Command Line Tools 下运行：

```bash
bash scripts/check-import.sh
python3 scripts/check-library.py
```

完整阅读回归包含自产 JSONPath 输入及固定原版解析器输出，不需要 Java。重新核对参考结果时，使用现有 JDK 17 或更新版本运行 `python3 scripts/check-jsonpath-reference.py --download --java-home /absolute/path/to/jdk`；只下载校验和固定的开发测试 JAR 到项目临时目录，不进入 iOS 应用运行链。加密参考复核使用 `python3 scripts/check-crypto-reference.py --download --java-home /absolute/path/to/jdk`；实际回环 WebKit 检查已纳入阅读回归，也可单独运行 `python3 scripts/check-webkit.py`。

脚本编译库、检查程序和审查工具，运行断言检查；产物放在 `.tmp/import-tests/direct/`。导入／保存入口不安装依赖或改动系统；包含阅读运行时的检查与设备构建还需固定 ICU 的项目内构建缓存。使用直接编译路径是为了兼容缺少 XCTest／SwiftPM 模块的当前环境。

检查本地下载的目录或书源数据：

```bash
.tmp/import-tests/direct/source-audit catalog /absolute/path/source-index.html
.tmp/import-tests/direct/source-audit pack /absolute/path/book-sources.json
```

工具只读取本地文件，书源文件上限为 32 MiB，不执行书源脚本。输出数量、损坏位置和静态 API 引用，不输出书源地址或凭据。静态结果不代表书源网站可用。

原解释器内部锁的独立开发回归使用 `scripts/check-rhino-aot-locks.py`，验证固定 JDK、实际 C、原版等待中断失败及修补后的监视器恢复。入口参数和现有工具要求见 [原解释器评估](docs/rhino-aot-evaluation.md)；自产输入与原源摘要在 `Tests/RhinoAOTTests/`，不进入应用运行链。

## 远程检查配置

[import-checks.yml](.github/workflows/import-checks.yml) 配置了手动触发的 macOS 检查，运行原生回归和 iPhone SDK 类型检查，超时为 15 分钟。同时运行回环网络与保存测试，编译无签名 IPA，私有产物保留 1 天；实际远程执行状态以 `ROADMAP.md` 为准。

[codemagic.yaml](codemagic.yaml) 提供 Codemagic 个人 macOS M2 的同等手动检查入口，固定 Xcode 26.6、25 分钟超时，支持可选书源样本；内部保存无签名 IPA 和各步骤日志。GitHub App 单仓库接入、个人免费额度和运行方式见 [远程构建](docs/remote-build.md) 。

- 项目约定：[AGENTS.md](AGENTS.md)
- 当前进度：[ROADMAP.md](ROADMAP.md)
- 样本、候选源码及构建评估：[docs/source-compatibility.md](docs/source-compatibility.md)
- 仅用当前 Mac 的远程构建方案：[docs/remote-build.md](docs/remote-build.md)

## 设备包构建

在安装完整 Xcode 的 Mac 上运行 `bash scripts/build-ios.sh`，输出为 `build/ios/Yuedu-unsigned.ipa`。此包尚未签名，不能直接安装。应用最低系统为 iOS 16，HTML/CSS 解析使用固定版本 SwiftSoup（MIT），不需要云账号或 Apple 凭据参与编译。

应用使用临时网络会话下载用户指定的链接，禁止 HTTPS 重定向降级，单次下载和本地书源文件均限制为 32 MiB。阅读请求支持静态 JSON 请求头及单引号字符串对象，跨站重定向会移除这些字段；支持 GET、表单／JSON POST 和 UTF-8、GBK、Big5 网页。为支持用户提供的 HTTP 书源链接，设备包允许 HTTP 请求；导入不执行规则脚本。外部 `legado` 深链只填入表单，由用户点击后开始下载。

在现代 Swift 6 工具链上运行 `bash scripts/check-reader.sh`，验证自产网页样本的搜索、详情、目录／正文分页及失败路径。解析库和检查程序采用设备包同样的 `-O` 优化模式，原脚本执行预算保持不变；阶段日志即时输出，未捕获错误打印失败阶段和原始原因并使检查失败。Java 类型检查还会打印异常用例编号，原预算错误预期保持不变。此测试不请求真实书籍站点，不能替代 Android 差分或真机测试。

完成阅读回归后，可显式运行真实书源检查：

```bash
bash scripts/probe-source.sh <source-pack-url> '<exact-source-name[@hostname]>' <public-domain-book-title>
bash scripts/probe-source.sh --audit /absolute/path/book-sources.json
```

该命令实际下载书源并请求书籍站点，只输出搜索、目录数量和正文字符数。手动工作流的 `probe_source` 留空时不执行此检查；填写书源完整名称及 `probe_keyword` 后启用。

真实阅读验证入口复用设备上的同一个检测器，按导入去重后的规则执行，精确匹配搜索书名，核对详情书名与已有作者，并读取连续两章。名称重复时须附 `@hostname` 明确选择，例如 `阅友小说@sma.yueyouxs.com`。正文过短或重复时失败。`--audit` 只读本地源包并输出已知静态问题统计，不执行脚本或访问站点；静态结果不是网站可用率。验证结果及使用的具体书源见 `ROADMAP.md`。

书源配置 `loginUi` 时，搜索页提供“书源登录”，支持文本／密码／按钮脚本；`loginCheckJs` 在阅读响应后执行，可重取登录后的响应。输入在应用私有登录存储中按书源隔离，完整行为见 [脚本状态与登录](docs/script-state.md)。

`java.getVerificationCode`／source 继承接口提供图片验证码输入，支持网络和 base64 图片、重新加载、原样文本返回和取消；确认后的 Cookie 只同步到当前源。文本、请求和等待行为及原版检查入口见 [图片验证码](docs/verification-code.md)。
