# Legado 3.0 书源执行约定与校验依据

本文件先固定阅读原实现的语义，再标记本项目的实现和缺口。导入成功、`enabled: true`、旧 `respondTime`、源分组均不是本站可读的证据。

## 可追溯的参考版本

2026-09-30 检查时，[gedoor/legado](https://github.com/gedoor/legado) 仅保留公告，不能用当前主分支核对旧执行器。使用 GitHub 明确标为该仓库 fork 的 [galaxypluto/legado-book，提交 46a70d6d3aff72df13a0310ae6184a7f0839ab4a](https://github.com/galaxypluto/legado-book/tree/46a70d6d3aff72df13a0310ae6184a7f0839ab4a) 历史实现；它是参考快照，不宣称代表已移除源码之后的版本。下载文档和相关执行器时逐个核验 Git blob SHA。GPL 源码只作行为研究，不复制进应用运行代码。

固定提交下的文件入口：

- [ruleHelp.md](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/assets/web/help/md/ruleHelp.md)、[jsHelp.md](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/assets/web/help/md/jsHelp.md)：内置帮助；其链接的[规则作者教程](https://mgz0227.github.io/The-tutorial-of-Legado/Rule/source.html)作辅助说明。
- `app/src/main/java/io/legado/app/data/entities/BookSource.kt`、`BaseSource.kt`、`rule/*Rule.kt`：字段类型、默认值、阶段对象和宿主。
- `app/src/main/java/io/legado/app/model/analyzeRule/AnalyzeRule.kt`、`AnalyzeUrl.kt`、`RuleAnalyzer.kt`、`AnalyzeByJSoup.kt`、`AnalyzeByXPath.kt`、`AnalyzeByJSonPath.kt`、`AnalyzeByRegex.kt`：规则识别、执行顺序、URL 请求与语法。
- `app/src/main/java/io/legado/app/help/JsExtensions.kt`、`model/webBook/BookList.kt`、`BookInfo.kt`、`BookChapterList.kt`、`BookContent.kt`、`service/CheckSourceService.kt`：宿主签名、阅读链路及原校验过程。
- [SharedJsScope.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/model/SharedJsScope.kt)、`utils/StringExtensions.kt`、`utils/NetworkUtils.kt`：远程库映射识别、声明顺序、共享作用域及 URL 解析；[libs.versions.toml](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/gradle/libs.versions.toml) 固定 Jayway JSONPath 2.10.0、Rhino 1.8.1。
- `help/source/SourceVerificationHelp.kt`、`ui/browser/WebViewActivity.kt`、[WebViewModel.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/ui/browser/WebViewModel.kt)：验证确认后的页面来源，固定 Git blob 分别为 `80b5143`、`a271f4a`、`202707c`。两参数 startBrowserAwait 默认重取最初 URL，第三参数 false 读取浏览器 outerHTML；不能把确认浏览器当成网络重取已成功。

JSONPath 对照 [2.10.0 的 ValueNodes](https://github.com/json-path/JsonPath/blob/json-path-2.10.0/json-path/src/main/java/com/jayway/jsonpath/internal/filter/ValueNodes.java)、[EvaluatorFactory](https://github.com/json-path/JsonPath/blob/json-path-2.10.0/json-path/src/main/java/com/jayway/jsonpath/internal/filter/EvaluatorFactory.java)、[PropertyPathToken](https://github.com/json-path/JsonPath/blob/json-path-2.10.0/json-path/src/main/java/com/jayway/jsonpath/internal/path/PropertyPathToken.java)、[PathToken](https://github.com/json-path/JsonPath/blob/json-path-2.10.0/json-path/src/main/java/com/jayway/jsonpath/internal/path/PathToken.java) 和同版本测试。末端多属性选择合并成对象；默认缺失属性略过、null 保留，全部缺失也产生空对象；非末端则逐属性继续遍历。不能用其他版本 README 替代具体实现；普通相等允许方向性的数字／字符串转换，类型安全相等区分类型，存在不等于 JS 真值，正则使用全文匹配。HTML 实体采用 [W3C HTML 4 清单](https://www.w3.org/TR/html4/sgml/entities.html)，不能直接以 HTML 5 全集替代。

固定 Jayway PathCompiler 对非 `$`／`@` 开头的路径先补 `$.`，因此 `.bookList` 成为递归路径 `$..bookList`；不能按普通根属性处理。当前入口已对齐，原 186 项不改，追加 24 项裸路径／前导点／括号／@／函数与错误，共 210 项由 `scripts/check-jsonpath-reference.py` 核验。

## 书源 JSON 的字段与阶段

书源为对象；源包可含多个对象。唯一标识是 `bookSourceUrl`，并不要求它就是搜索网站首页。未知字段保留。`bookSourceType` 为 0 文本、1 音频、2 图片、3 文件，当前应用只阅读文本。`enabled` 是启用开关，`enabledExplore` 是发现开关，`weight`、`respondTime`、`lastUpdateTime` 是排序或历史数据，不能导入后转成可用标签。

|阶段／对象|原始字段|执行与作用|
|---|---|---|
|源配置|`header`、`jsLib`、`enabledCookieJar`、`concurrentRate`|请求头可为对象字符串或 JS；库可为内联 JS 或名称到远程 URL 的 JSON 映射；Cookie 与频率影响请求行为，单值串行毫秒／固定窗口及原边界见 [请求频率](source-rate.md)|
|登录|`loginUrl`、`loginUi`、`loginCheckJs`|登录 URL 也可能是函数脚本，不能一概当网址；登录 UI 是字段／按钮描述，检测 JS 可重新发起请求|
|搜索|`searchUrl`、`ruleSearch`|先执行 URL 规则和请求，解析列表，再在每个节点上提取字段|
|`ruleSearch`／`ruleExplore`|`bookList`、`name`、`author`、`bookUrl`、`intro`、`kind`、`lastChapter`、`updateTime`、`coverUrl`、`wordCount`|核心阅读用列表、身份及书籍链接；搜索另有 `checkKeyWord`，是测试词而非可用证明|
|发现|`exploreUrl`、`exploreScreen`、`ruleExplore`|发现列表、筛选及书籍提取，与搜索是不同入口|
|详情 `ruleBookInfo`|`init`、`name`、`author`、`tocUrl`、其他书籍元数据、`canReName`、`downloadUrls`|先执行 init 并更换解析内容，随后提取身份和目录 URL；下载用于文件源|
|目录 `ruleToc`|`preUpdateJs`、`chapterList`、`chapterName`、`chapterUrl`、`nextTocUrl`、`formatJs`、`isVolume`、`isVip`、`isPay`、`updateTime`|更新前脚本、列表、章节字段、分页、汇总／去重／排序、名称格式脚本；卷标题和收费章节不是普通正文|
|正文 `ruleContent`|`content`、`title`、`nextContentUrl`、`replaceRegex`、`webJs`、`sourceRegex`、`imageStyle`、`imageDecode`、`payAction`|获取／必要时 WebView 处理页面，解析正文、分页、替换；图片解密和购买是独立能力|

原实体反序列化器还接受 `ruleSearch`、`ruleBookInfo`、`ruleToc`、`ruleContent` 是序列化 JSON 对象的字符串形式。当前导入保留原形式，运行时解码，不应静默读成空对象。

固定 [NetworkUtils.getAbsoluteURL](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/utils/NetworkUtils.kt) 的 blob 为 `0be4bda13e7e00d030d444c9670235fb4c6e808e`，字符串基址先经 java.net.URL 构造，相对地址再经 URL(base, relative) 合并。网址 fragment 的中文、多个 # 或空格备注不会进入普通相对请求。core-77 仅在现有完整基址解析失败时尝试 # 前的原地址，保留路径／查询及源原始标识；不猜任意文字标识的动态源站，也不放宽协议／凭据校验。四个相同 JDK 构造输出和生产五个两章流程／四个拒绝输入通过；构造输出不作为完整 Android 或 iPhone 证明。

固定 AnalyzeRule.getElement 的默认 HTML 分支返回完整 Elements，详情 init 不能只取首节点。当前普通 HTML 多节点保留顺序和基址，汇总最多 8 MiB；原 raw 目录页不因此换成 init 片段。固定 BookChapterList.analyzeChapterList 对 nextTocUrl 先排除 redirectUrl，再按剩余数量判断单／多页，当前仅排除完整链接文本等于当前响应 URL 的自身链接；带不同 POST 选项的请求和真正的跨页循环不合并。

固定 [BookContent.analyzeContent](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/model/webBook/BookContent.kt) 的 blob 为 `6208254bf105fe561746cf44533de986288d81c9`；单链跟随至无下一页、已知下一章或已访问链接，没有 10 页截断，多链接列举不递归。1603 同一原样源的第一章实际 9 页、第二章 16 页，固定原 AnalyzeByJSoup 对 25 个捕获正文页的下一页提取均一致。core-79 将本项目正文容量设为有界 256 页，保留 8 MiB 合并文本（含分隔符）、请求去重与取消，不将容量或重复请求失败伪装成完整正文；这组原方法／响应对照不代表完整 Android、无限分页或设备验收。

固定 `AnalyzeUrl` 初始化将 `getHeaderMap` 的字段合入 `headerMap`，只把 `proxy` 作为独立传输配置移出；URL 选项头随后覆盖。普通 Host 不等于无效书源配置。core-60 支持与最终 URL 主机及有效端口一致的 Host，原源 Map 保留该字段，最末请求检查大小写／默认端口／IPv6；core-61 为原生 HTTP 明确放行不同 authority，保留 URL 连接目标和原 Host，同源跳转保持、跨源清除，异步与同步回环验证实际传输。HTTPS／网页仍保留异站 Host 边界。正文、脚本二进制／HTTP、登录重取及人工／自动网页统一按传输核对，保留现有 framing 字段、注入及跨源清除限制，不宣称完整自定义虚拟主机等价。

2026-10-15 另核对固定 [HttpHelper.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/help/http/HttpHelper.kt) 与 [SSLHelper.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/help/http/SSLHelper.kt) ，Git blob 为 `1efd9e8c511d559b90250280ce4c086a1c915030`／`e540282c7ab1aa16d3dc5323430c7c2c14aab1a4`。原默认 OkHttp builder 安装接受证书的 TrustManager 和忽略主机名的 verifier；本项目仍使用系统严格校验。因此旧源 TLS／证书失败可能涉及行为差异，不能用来断言源网站失效。是否加入默认关闭、仅用户逐源手动开启的无效证书选项正在单独确认；当前未实现、未关闭系统校验，原源 JSON 不能自行改变信任策略。

固定 `BookChapterList` 在标题／URL／更新时间／卷字段求值后，只把非空标题加入目录。长佩 API 的 type=more 是这类空提示；core-63 跳过它，仍求值现有前置字段及更新时间以保留异常，不把真实章节／卷删掉，全空目录仍不能通过。完整原章名脚本及正则的正常节点在修复前已经通过，未按错误猜测修改规则流水线。静态检查复用支持的规则链分段递归扫描，修正单脚本识别器对 JS 后续规则的误报，后段未实现宿主继续报告。

`loginCheckJs` 返回 StrResponse 的 headers 是响应元数据，不能复用请求头的 framing／代理／连接字段拒绝。core-62／63 保留字符串响应头及 64 KiB 总量边界，格式损坏或超限仍失败；未自动转发到下一次请求，也未放松请求头校验。

Cookie 原语义另核对 `CookieStore.kt`／`CookieManager.kt` 的 Git blob `63ee8a943ecd334824dabe92e4c07be90040828d`／`5d90e52d008f7b71540a402d3e6dec4d6e501dba`，分隔正则来自 AppPattern 的 `b38cc313cad6364206447097b47ee9c91f516e74`。原 setCookie 保存原始文本，replaceCookie 才按 Map 合并，cookieToMap 略过无等号项和空值。core-65 针对黑粉实际登录脚本删除 sotime=1 后留下的纯空白片段，在手动转换时按原方法略过无等号项；9 个自产片段由固定原方法核对，注入、非法名称及原大小／数量边界仍拒绝。core-64 曾过滤空值，但在现有容器中会留下旧值；同输入修前／修后复核后撤回该过滤，保留空值清除并新增断言。原 Cookie Map 对空值的处理必须与原文及会话模型一起完成，不能据本次声称已等价。当前 HTTPCookie 的原文保存、set／replace 和持久／会话缓存模型仍有差异，不宣称整套 Cookie 等价。黑粉越过解析中止后仍无搜索列表，同响应在原 Jsoup 也为零匹配，未恢复阅读。

`concurrentRate` 的 nullable String 字段使用原 GsonExtensions 的自定义 String 适配器，不能按 Foundation 数字格式化代替。已测转换、原始 JSON 保存和原 Kotlin 限流语义统一见 [请求频率约定](source-rate.md)。每条源编码保留字段顺序和数字字面量，只压紧字符串外空白；规则指纹据此保守失效，字段重排也可能要求重新检测，不将旧报告沿用到不同原始输入。

## 提取语法与顺序

1. `AnalyzeRule.splitSourceRule` 按 JS 标记分成连续执行的段；每段的输入是前段结果。`@js:` 和 `<js>…</js>` 是执行段，`result` 并不总是字符串。
2. 普通段根据标记和输入识别模式：`@@` 默认、`@CSS:` CSS、`@XPath:`／斜杠前缀 XPath、`@Json:`／`$.`／`$[` JSON；JSON 输入也可使用无 `$` 的字段路径。以 `:` 开头的列表是正则分组模式，后续 `$1`、`$2` 取捕获组，不能误当 CSS。
3. `@put:{"键":"提取规则"}` 保存提取值；`@get:{键}`、`{{表达式}}` 拼接值。双花括号中带明确规则前缀的内容按提取规则执行，其余按 JS 执行。JSON 还支持单层 `{$.字段}`。
   同段先从当前解析内容执行 put，再执行去除 put 后的提取；例如详情 init 的 `$.data.book_info@put:{list:$.data.item_list}` 必须从原根保存 item_list，随后才把详情内容切换为 book_info。字段组合本身可解析，不应将其收到非 JSON 响应时的失败登记为语法缺失。
   原 getString／getStringList 在每段执行前调用 makeUpRule，从右向左求占位符；其中提取规则读取原解析节点，JS 表达式使用当前段 result。显式脚本里的 `params={id:{{$.id}}}` 因此先生成代码再执行，不能把花括号直接交给 VM。普通字段模板的结果仍为字面值，不再次解释其中的模板；getElements 列表循环没有 makeUpRule，不能统一扩大。AnalyzeUrl 另有先运行请求脚本、后展开 URL 参数的顺序。
4. `&&` 合并，`||` 取首个非空结果，`%%` 交错列表。它们在字符串、列表及不同解析器上有各自的实现；不能在引号、括号或 JSONPath 过滤表达式内随意切割，也不能默认所有混合运算有常规 JS 优先级。
5. `##匹配##替换` 做正则替换；第四个分隔段（常写 `###`）先取第一个匹配，再在提取的子串上重新匹配并替换第一处，未匹配返回空。lookaround 的上下文可能在提取后消失，不能沿用原文捕获。原实现的模式／模板异常触发字面回退，第四段异常返回替换文本；本项目已对齐可确认为 Java 无效的结构及非法模板，无法确认的 Java／ICU 语法差异仍报兼容边界。

默认选择器可逐层 `@` 提取，包含 class／tag／id／text／children、正负索引、排除索引、区间与步长；末段可取 text／ownText／textNodes／html／all／属性。JSONPath 使用 Jayway，XPath 使用 JsoupXpath，均不能用当前子集测试声称完整等价。目录的 `-`／`+` 在目录汇总阶段处理；分页支持单下一页或多 URL，不等于通用选择器修饰。

单 URL 的 `AnalyzeRule.getString(isUrl=true)` 仅在默认 HTML 模式使用 `AnalyzeByJSoup.getString0`，从该模式字符串列表取首值后才执行正则／脚本；模板里的提取参数、JSONPath、XPath 与 JS 返回值不统一改成首项。原属性列表跳过空白并按原顺序去重，text／ownText 跳过空文本。`BookList.getSearchItem` 先提取书名，空书名跳过整条；非空书名的空书籍 URL 回退到实际响应地址。BookList 去除一次开头 `-`，再去一次 `+`；字段按原节点顺序提取、去重，最后才反转书籍。不是任意提取／执行异常都可以忽略。

固定 AppPattern.JS_PATTERN 为 `<js>([\w\W]*?)</js>|@js:([\w\W]*)`，忽略大小写，不是 JS 引号／正则词法分析器。标签内的正则引号不隐藏闭合标签，字符串内的闭合标签仍被原模式截断；未闭合标签本身不匹配脚本。28 个原分段输入与 `scripts/check-script-segments-reference.py` 保留此约定。AnalyzeRule 的 `getString`／`getStringList` 在空前置规则有替换时，不进行 Jsoup 文本提取；直接对原 content 的字符串执行替换。原响应元标签、属性排版不能先丢失；最终标量 getString 默认做 HTML4 实体解码，getStringList 不统一做该解码。

BookList 与 BookInfo 都调用固定 [BookHelp](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/help/book/BookHelp.kt#L477) 的书名／作者格式化，分别用 AppPattern 的 `\s+作\s*者.*|\s+\S+\s+著` 和 `^\s*作\s*者[:：\s]+|\s+著` 替换为空，再执行 `trim { it <= ' ' }`。搜索的 book 字段绑定使用清理后的结果；不能只在检测器里忽略前缀而改变实际书籍身份。42 项原方法、JDK 与原 AOSP Pattern／JNI 输出分别冻结于 BookMetadataReferenceCases，两个空白差异以 Android 结果进入生产测试；参考 JNI 沿用既有 JDK 存储绑定，不作 ART 或完整 Android 声明。

未自定义 User-Agent 时，固定 [AppConfig.getPrefUserAgent](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/help/config/AppConfig.kt#L551) 使用桌面 Windows／Chrome；[gradle.properties](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/gradle.properties#L45) 固定 CronetMainVersion 为 128.0.0.0。2026-10-14 已核对 Git 树及文件 blob a1334bc6596f52b09124cde3f5e2a8f0fdfc3652／7bcd62a1b6d99fb5437b267f72d1fea6f0a6dac9。本项目使用该默认值，书源／请求／登录自定义头继续按既有覆盖顺序处理；不因设备是 iPhone 自动切换手机站，安全导入的 HTTPS 降级限制不改。

## 请求规则和 JS 宿主

固定 OkHttpUtils.text 先移除 UTF-8 BOM，再优先按 HTTP 声明字符集、否则按页面内容选择字符集，使用 Java String 解码；字符转换中的坏字节会被替换。core-72 只为页面读取复用已有固定 ICU 的替换解码，HTTP 声明仍优先于 meta；原脚本／签名 ReaderCharset 的严格读取和请求编码不变，未知字符集及 32 MiB 输入、33554432 个 UTF-16 单元（64 MiB）输出边界保留。20 组输出由固定 Android 16 NativeConverter 的原替换回调与 ICU 76.1 生成，脚本为 `scripts/check-http-text-reference.py --reference-root <verified-source-directory>`，输入／源码锁为 HTTPTextReferenceCases／HTTPTextReference.lock。该独立原生对照不等于 ART 或完整 Android HTTP 运行；无声明时的原统计编码识别、其余字符集及别名差异仍未完成。

JSONPath 点后可以直接接括号，如 `$.[*]`、`$.items.[0]`、`$.['space key']`、过滤和索引并集；新增八项使用同一固定 Jayway 2.10.0 实际生成，原 178 项保持不变，输入／输出为 `Tests/ReaderTests/JSONPathDottedReferenceCases.json`。原 AnalyzeByJSonPath 的组合捕获读取错误后继续分支：本项目允许 `||` 的已知配置错误继续，存在有效解析分支（包括空列表）时返回结果；全部路径无法解析仍保留错误，执行／CPU／网络／未知能力不忽略。空响应只在适用分支均观察到空集合时作为无结果，缺失字段保持待确认。

JSON 起始脚本在 `java.setContent` 或 Jsoup.parse 后可调用既有 HTML 元素／字符串接口，HTML 与 JSON 脚本共用每次求值独立的 32 项／2 MiB 解析缓存；不共享可变响应或扩大 CPU／网络上限。未实现的原 JSON Element 对象仍明确报边界。

原 AnalyzeUrl 在解析请求参数前替换 key／page；本项目对 JSON 参数和 JSON 字符串请求体中的已知裸 `{{key}}`／`{{page}}` 适配，key 经既有单次字符串替换，page 保持数值或 null，引号内模板保持原安全替换。关键词中的引号、反斜线和嵌套模板不再次执行。未知裸表达式仍明确保留解析失败，不宣称全部动态参数语法已经等价。

`AnalyzeUrl` 顺序为 JS 段、内嵌 `{{JS}}`、`<第一页,后续页>` 页码选择、绝对 URL 与逗号后的请求对象、请求参数编码。请求对象有 `method`、`headers`、`body`、`charset`、`js`、`webView`、`webJs`、`webViewDelayTime`、`retry`、`type`、`serverID` 等。静态对象可含单引号；字符串 body 与 JSON body 的编码规则不同。搜索 JS 环境有 key/page；详情、目录、正文请求也使用这套 URL 规则，不能仅在搜索实现 POST。

Rhino 绑定 `java`、`source`、`book`、`chapter`、`cookie`、`cache`、`result`、`baseUrl`、`title`、`src`、`nextChapterUrl`。不同阶段的 java 是不同对象，可调用的方法和重载不同。`Packages`、JavaImporter 等 Java 互操作也不等于普通 JS。JavaScriptCore 能执行 JS 并不代表这些宿主已兼容。

原签名的关键差异：`java.put` 返回保存值；`getString/getStringList` 有内容与 URL 标记重载；`ajaxAll` 返回响应对象数组（不是 body 字符串数组）；`connect` 返回响应；`get/post/head` 提供网络响应；`startBrowserAwait` 有两参数及第三参数 refetch 重载。远程库共享密封作用域、缓存、文件／压缩、字体解析、加密、原生登录和 WebView 均须分别实现及验证，不能靠名称相似判定兼容。

`java.setContent` 返回解析宿主，可链式 getString；不改写已绑定的 result。`getString(rule, Boolean)` 的第二参数是 HTML 4 unescape 开关；内容重载为 `(rule, content, isUrl)`，URL 标记在第三参数。NativeObject 内容按直接键访问，与 JSON 文本的 JSONPath 分支不同；本项目支持简单字符串键／原始值和字符串列表，复杂 NativeObject 模板／返回值明确报告边界。`getStringList` 保留列表项中的换行，URL 模式去重并按原工具忽略 javascript 占位；其他非 HTTP／HTTPS 协议是当前宿主边界。原始解析内容来自 src，不是上段 result。完整 Rhino 重载选择和宿主类型仍须差分，静态引用不会被当作所有签名已认证。

## 本次实现与验收约定

静态请求对象按原 AnalyzeUrl 的严格 Gson→宽松 Gson 顺序处理。严格 JSON／原单引号转换失败后，复用 SourceStringMap 的有界通用元素解析，支持裸键／字符串、注释、分号、重复键末项和原数组空项，不执行代码表达式；书源 JSON 导入与网站响应不使用此回退。弯引号 `“true”` 是原宽松解析得到的字符串，不被改成布尔 true；固定 UrlOption.useWebView 对除 null／空字符串／false／"false" 外的值开启网页。12 项实际 Gson 2.13.2 输出在 `Tests/ReaderTests/RuleJSONReferenceCases.json`，重跑为 `scripts/check-rule-json-reference.py --java-home <existing-jdk>`；仅开发依赖，不进入应用。输入大小及原解析节点／深度限制保留。

0.9.0 集中实施目录／正文汇总、正则捕获、默认索引、末端属性映射、URL 连续脚本及 connect/head。普通目录全局去重保留末项；`-` 保留首项再整体反转，`+` 去除后继续普通顺序。formatJs 共享 gInt／index，显式刷新触发 preUpdateJs；仅支持 tocUrl 和变量更新，完整原 Book 可变对象未复刻。卷、VIP／已购和时间字段保留，卷不进入正文检测。单分页递归、多 URL 按列表合并但不跟随子分页；正文遇下一章停止，合并后替换。格式异常严格报告而不是照搬原实现的忽略行为。原 regex／Jayway／Rhino 平台差异保持边界；完整回归、设备构建和真实探测证据见 ROADMAP.md，不以语法检查认定完成。

0.8.1 已实现的请求兼容范围：复用请求解析器处理搜索、书籍详情、目录和正文链接，保留原始请求选项及提取时基址，不在显示书籍／章节时执行链接脚本。支持已有 GET／POST、单引号选项、请求头、字符串／JSON 请求体，并核对内嵌表达式、搜索页码选择和选项 js 的执行顺序。请求身份同时包含地址、方法和请求体，避免将同一 POST 端点的不同章节误去重；失败保留原始字段与类别。未知请求选项、自动 WebView、重试／服务器设置及完整 Rhino URL 脚本链仍单独报告边界。验收使用生产完整阅读检测、普通 GET 回归、分页循环、取消和非法／超限输入；仅源码检查或包构建不代表站点全部可用；40 组完整回归、真实阅友抽查及 iPhone 构建已通过，交付与真机状态见 ROADMAP.md。

0.8.0 接入常用过滤和 getString/getStringList 参数；0.13.0 使用原 Jayway JSONPath 2.10.0 及固定 Maven 依赖实际执行自产输入，补齐函数、嵌套过滤和递归括号，并核对空值、负切片、对象顺序及链式行为。原 ArraySliceOperation 只读取前两个字段并忽略后续数值，不能将第三字段当作本项目缺失的步长。输入／原输出位于 Tests/ReaderTests/JSONPathReferenceCases.json，校验锁位于 JSONPathReference.lock.json，重跑入口为 scripts/check-jsonpath-reference.py；参考 JAR 仅用于开发测试。不存在的原函数是规则配置错误，响应类型／空值和未实现类型仍分别记录；ICU 与 Java 正则、完整应用级 Android 行为不由该对照证明。

固定 [JsonSmartJsonProvider](https://github.com/json-path/JsonPath/blob/json-path-2.10.0/json-path/src/main/java/com/jayway/jsonpath/spi/json/JsonSmartJsonProvider.java) 默认使用 DEFAULT_ORDERED；已核对所运行 JAR 的字节码，JSON 文本及 createMap 保留插入顺序，不能套入 HashMap 桶顺序。AnalyzeByJSonPath.getString 仅对外层 List 连接换行；getStringList 将各项各自 toString，null 为 null，Map 是键值表示，JSONArray 是 JSON，keys 返回的 Set 是集合表示。getList 仅接受 ArrayList；getObject 保留整个结果。原组合跳过空分支，%% 的长度取首个非空列表，getList 交错时跳过 null 项。完整 Java 数值文本和任意原宿主类型另行验收。

远程 jsLib 以 SharedJsScope.kt 的 JSON 名称到 URL 映射为依据，保持声明顺序、逐库执行；单个 HTTP URL 字符串不按远程库格式改写。下载与代码缓存仅限当前书源会话，无源请求头或 Cookie，失败不退化为空库；最多 8 项、每个阅读器 8 次下载尝试、每次最多 10 秒、一次解析下载窗口 30 秒、缓存代码合计 256 KiB。默认下载器对声明和流式大小提前取消。原 ScriptBindings／密封库／子作用域的 116 项、173 次原规则输出已固定，对象／闭包、局部变量、函数调用和语法错误语义见 [共享脚本库](shared-js-scope.md)；当前每次规则仍创建 VM，生产共享作用域未接入。动态 header 可在网络宿主建立前加载库；不以下载能力冒充完整 Rhino 实现。

性能优化只缓存不可变 JSONPath 语法（每阅读器最多 128 项／256 KiB 路径文本），不缓存响应或过滤结果；检测页预计算规则指纹和静态问题，取消旧后台任务，规则变更仍使报告过期。验收检查缓存开关输出一致、变化响应不复用旧值、容量淘汰、源会话隔离及取消。实际验证与交付状态以 ROADMAP.md 为准。

当前实现矩阵（“已有”仍须按固定样本和站点分别验证，不等于所有表达式等价）：

|能力|当前实现／边界|检测处理|
|---|---|---|
|阶段对象／JSON 字符串|已有；保留导入原字段|类型不对为配置问题；解析器不能确认的文本为待确认|
|默认／CSS|已有常用选择器；`@@` 默认解析，含 [] 区间／步长／排除|区间含两端；点后冒号按多索引，复杂混合组合须差分|
|XPath|系统 XPath 1.0，受限操作；不是 JsoupXpath 的全部扩展|未知函数／执行限制为引擎边界|
|JSONPath|属性、深层／递归括号、索引／属性并集、原切片、常用／嵌套过滤及固定函数，原版实际输出对照|JSON 文本保留 DEFAULT_ORDERED 提供器插入顺序；程序生成对象顺序、宽松参数、高精度及 Java 正则仍有边界，不宣称全量等价|
|正则|替换、第四段首匹配、冒号列表连续 && 匹配与捕获组字段|复杂规则组合、Java／ICU 和类型差异仍须差分|
|JS 规则链与模板|已有常用 JS、链式转换、单双花括号、变量及 [明确 Java 类桥](java-types.md)|完整 Java／Rhino 对象、作用域、动态属性、重载仍须分别验证|
|变量|java.put/get、@put/@get 与源／书籍／章节自身变量，持久化、null 删除与分类型缓存|容量、严格 TTL、Java 对象及大值存储差异见 script-state.md；完整对象属性仍有缺口|
|HTTP|阶段及分页共用 GET／POST 选项、URL 连续脚本、AJAX/connect/get/post/head、ajaxAll 响应数组、自动网页请求计划|direct get/post/head 保留重定向；完整响应 raw／同名属性、Worker 资源、重试／服务器设置仍有缺口；自动网页见 automatic-webview.md|
|请求头与编码|静态／JS 头、单引号对象、常用中文编码|代理尚未实现，明确拒绝把 `proxy` 设置作为普通头发给网站|
|Cookie|独立源会话、手动读写和网页确认同步，enabledCookieJar 控制自动收发|关闭自动容器仍保留显式 Cookie 头与手动宿主，不写系统共享容器|
|JS 库|有界内联库和原格式远程 JSON 映射，按声明顺序逐库执行，源会话内缓存代码|下载／大小失败保留 jsLib 字段与原类别；共享密封作用域尚未对齐，静态提示待确认|
|网页交互|人工 WKWebView 确认、startBrowserAwait 默认重取及第三参数 false，自动网页／跳转／实际资源捕获、登录头、配置登录表单及 loginCheckJs|重取使用原请求和刷新后的登录头／Cookie；完整响应类型、Worker 资源、Android 完整 UI 与 iOS 27 设备行为仍待验收|
|详情／目录／正文|核心字段、全局去重／排序、formatJs、卷／VIP／已购、刷新钩子、多 URL 分页和合并后正则／JS 替换|Book 对象完整修改、标题持久化、reverseToc 设置、字体／图片／付费交互仍需补齐|
|宿主工具|部分编码／日期／摘要／HMAC、已限定范围的对称／RSA／签名对象及原旧接口；方法名核对并显式分类|具体算法和对象方法见 crypto-hosts.md；Java 标准类、压缩／文件／字体等不具备完整兼容，名称已登记不能当作实现|

未覆盖项必须能被观察到；只在分支实际调用时才把宿主缺口作为本次失败的明确证据。静态引用不会证明分支一定执行；本轮没有 Android 全量差分或所有站点全量阅读证据。

toNumChapter 的原首匹配、数字表、全角／空白及 Int 溢出行为按固定 Kotlin／Rhino 输出执行，返回 Java String 而非普通 JS 字符串；规则与验证入口见 [章节数字](chapter-number.md)。字体的 Java String／Integer 返回对象与包装键读取见 [字体规则](font-rules.md)，未测 Map 修改／遍历和类方法仍为明确边界。

String 数组互操作按固定 AOSP String 与真实 Rhino 分派：char[]／byte[] 类型和普通 JS Array 不混同，getChars／四参数 getBytes 是 void，临时 JS 数组转换不回写原数组；字符构造保留 UTF-16 快照，编码／旧低八位复制分别处理。原方法、全部 BMP／异常／资源限制的检查入口和开发 JVM 绑定边界见 [Java 类型桥](java-types.md)。

String.split 的 fastSplit 以同版原 Pattern 方法为准：单字非元字符／转义元字符、limit、尾空项与共享空 String[]，不能按 JS split 的 limit 或数组类型实现。String[] 成员返回 Java String，原身份／修改／null／数字键及异常分别对照；其余 String 正则路径接入固定 Android ICU 和原 Java 拆分／替换语义，Pattern.split 保留原 fastSplit 与 flags 的实际关系；完整 Java 类型／ART／设备仍分别验收。固定源校验、原方法提取及 154 项 Rhino 参考见 [Java 类型桥](java-types.md)。

同版 [PatternNative](https://android.googlesource.com/platform/external/icu/+/refs/tags/android-16.0.0_r1/android_icu4j/libcore_bridge/src/native/com_android_icu_util_regex_PatternNative.cpp) 的实际编译调用额外设置 UREGEX_ERROR_ON_UNKNOWN_ESCAPES；[MatcherState](https://android.googlesource.com/platform/external/icu/+/refs/tags/android-16.0.0_r1/android_icu4j/libcore_bridge/src/native/MatcherState.cpp) 持有原 UTF-16 副本，通过 UText 重置匹配器。[MatcherNative](https://android.googlesource.com/platform/external/icu/+/refs/tags/android-16.0.0_r1/android_icu4j/libcore_bridge/src/native/com_android_icu_util_regex_MatcherNative.cpp) 的 matches 是 ICU 整串匹配调用，不是 find 后比较首个匹配的长度。固定 Android 的 15 个 ICU 正则实现文件已逐字节核对 [官方 ICU 76.1 发布源](https://github.com/unicode-org/icu/releases/tag/release-76-1)；开发期库及原调用顺序的 25 项检查不能代替原 Java 包装、Rhino 分派、生产桥或 ART。保持匹配偏移为 UTF-16 code unit，后续接入不得在 Swift String 转换中修复原未配对字符。

宿主缺口清单仅登记固定原实现中存在的方法。已核验的 JsEncodeUtils、JsExtensions、AnalyzeRule、AnalyzeUrl 和 BaseSource 中不存在 rsaEncode／rsaDecode／aesEncode／aesDecode／desEncode／desDecode 这 6 个短名称；它们不是上述完整加密接口的原生别名。静态调用保持待确认，运行时未定义保持 JS 异常，书源库自行定义时正常使用，不注入“未实现”占位覆盖其特性检测。实际加密工厂的未知算法仍独立报告兼容边界。

- 对原语义明确的差异先加回归：阶段对象字符串、`###` 提取、java.put 返回值、src/title 绑定；不批量重写用户书源。
- 静态检查所有实际阅读字段，报告具体路径的缺失、类型错误、明确不支持语法与宿主引用；静态检查通过仍为“尚未实测”，动态分支和库不靠正则证明兼容。
- 实测复用生产 BookReader，记录搜索数量、选中书籍、详情身份、目录数量、连续两章字符数与不同内容。空结果、详情不一致、少于两章、短正文、重复正文、验证页及异常均不能进入样本通过状态。
- 错误分别保留兼容边界、规则配置、HTTP／API、网络、人工验证、未匹配与取消。只证明当前阶段观察，不能把 HTTP 错误、超时、某一本书失败直接标成整源失效。
- 报告只保存在本机；绑定规则指纹、引擎版本和时间，更新规则或版本后显示过期。批量检测需用户主动启动、顺序执行、可取消，不执行导入副作用。
- 以固定自产样本验证成功和失败路径；本机导入／语法检查、云端完整阅读回归及 iPhone 构建分别记录。真实站点抽查和 Android 差分、真机验收分别记录；后两者未完成不得声称所有源已兼容。

具体当前实现边界见 [reader-engine.md](reader-engine.md)，进度及验证见 [ROADMAP.md](../ROADMAP.md)。

## 加密、资源与登录补齐依据

固定 SymmetricCryptoAndroid／AsymmetricCrypto／Sign 的 SHA-1 与对象／旧接口实际行为见 [加密宿主](crypto-hosts.md)。原 BackstageWebView 的 `sourceRegex` 在 `onLoadResource` 对整串 URL 匹配，不是网页 JS 返回值；webViewGetSource 是四参数重载，正文只在 AnalyzeUrl 启用 webView 时传入该字段。原登录对照 SourceLoginDialog `5b89b7144348aabf8f8b898bcdb965c16f19b67e` 与 WebBook：输入以 RowUi.name 映射，按钮 result 为当下表单，默认动作先保存再 source.login；loginCheckJs 在每次正式响应后执行并返回 StrResponse。原生 WK 回环验证、JVM 密码运算参考、生产规则／检测及真机验收分别记录，不能互相替代。

固定 Sign.kt 的 DER 字节／字符串 setter 是应用子类新增重载，继承的 PrivateKey／PublicKey setter 仍可使用；不能只看 Hutool BaseAsymmetric 的方法清单。Hutool Sign.getSignature 返回实际成员实例，setSignature 直接替换，外层 sign／verify 每次重新初始化该实例并清除当前消息。已保存 19 项原 Rhino／Hutool／JDK 对象输出到 SignatureObjectCases.json；测试主机只适配固定子类的 DER setter，应用级 Android 差分另行记录。

原 Hutool SymmetricCrypto.getCipher 返回成员 CipherWrapper 中的同一个 Cipher；encrypt／decrypt 与 setMode 重新初始化，update 直接使用当前对象。setParams／setIv 修改 wrapper 参数，不立即初始化；ZeroPadding 切换底层为 NoPadding，外层逐次 update／encrypt 补零且 decrypt 去零。52 项自产对象输出保存到 SymmetricObjectCases.json，由固定 Rhino／Hutool／JDK 参考复核；init 更换 CipherWrapper 并清空参数，旧 Cipher 保留状态，ZeroPadding 标志保持原历史行为；原 Android 提供器、随机源和流重载仍须独立验收。

Cipher.getParameters／AlgorithmParameters 的 64 项原 JDK 对照约束 AES／DES／DESede／Blowfish／GCM：每次读取独立快照，旧参数不随 Cipher.init 改变；普通 IV 编码初始化拒绝非 ASN.1，GCM 忽略格式名称，GCM 缺省 DER tag 为 96 位。未初始化非 ECB Cipher 返回新的随机参数且 getIV 仍为 null，不能据此执行密码；ECB 参数为 null。坏编码保持普通数据异常，未知算法／Provider 与资源预算是明确兼容边界；Android 提供器及未覆盖编码仍须扩大对照。

原默认 JVM 密码输出须与固定阅读包装输出区分：ProtectedNativeJavaClass.unwrap 的类文本转换使 getParameterSpec／KeyFactory.getKeySpec／SecretKeyFactory.getKeySpec 的已测 Class 参数实际抛 JavaException；非法类型／数量和已测同名类冲突抛 InternalError。core-43 单独冻结完整类型及参数／签名／对称对象的实际原包装输出，不覆盖原默认／Android 期望。普通异常可由脚本捕获，未捕获只能保留原因待确认；编码快照与重建解密继续验证。完整输入、执行器和未验范围见 [Java 类型桥](java-types.md)。

三个 Class 参数方法的原 NativeJavaMethod 具有同类跨对象的稳定身份、零 length 及固定方法 name；赋值抛 InternalError，删除失败且身份不变。实际接收者允许对应 Java 对象的原型继承者，普通对象或 null 被拒绝；合法接收者仍执行原 Class 参数异常语义。这些原输出与默认 JVM／包装参考均独立保存，不能将合法对象的原异常归为网站失效；Key 的已测非 null 原始值／函数／数组及其他 Java 对象不能冒充密钥，数量和类型选择须先于接收者原型访问；合法密钥及普通对象仍保留原 Class 异常。已测 Date／包装值／集合／缓冲区按真实内置类型选择重载，内置原型与 Object.create 的普通继承对象须分别对照；不读用户 Symbol.toStringTag／Key getter，不改变集合或字节。原包装与默认 JVM 的 getter 效果独立保存；Error／Promise 实例、Proxy 及其余对象方法继续待验。

固定 [Rhino 1.8.1 NativeJavaClass](https://github.com/mozilla/rhino/blob/Rhino1_8_1_Release/rhino/src/main/java/org/mozilla/javascript/NativeJavaClass.java) 的类调用与 new 不同：单个脚本对象可沿原型查找对应 Java 实例并返回找到的包装对象；instanceof 只检查当前对象本身，不沿原型接受普通继承者。已测无公开构造函数的具体类／工具类新建或参数不匹配抛可捕获 InternalError，不能据 getClass／__javaClass 等可伪造属性接受对象。合法 Proxy 原型回调和 new／非法数量的零回调分别冻结；抽象类／接口及其余类适配仍保留缺口，范围见 [Java 类型桥](java-types.md)。

固定 [Rhino 1.8.1 NativeProxy](https://github.com/mozilla/rhino/blob/Rhino1_8_1_Release/rhino/src/main/java/org/mozilla/javascript/NativeProxy.java) 构造需要可接受的脚本对象 target／handler；已测 NativeJavaObject／类／数组包装及真正 Symbol 包装不接受，Symbol 原型和普通继承者分别冻结。代理及撤销代理的 Key 重载保留 InternalError，不先访问 getter 或原型；全局 Proxy 改写不应影响真实 Java String／数组／正则构造。120 项独立输出保留两项当前 JSC 与 Rhino 的普通对象代理调用／new 差异，不能将此类差异归为网站失效或所有 Proxy 已兼容。

Error／Promise 的 Key 重载需要识别真实内置类型，不能因为继承同名原型便拒绝普通对象，也不能读取 toStringTag／constructor／Key getter 或改变 Promise 状态。76 项原包装输出另存 BrandObjectCases.json／BrandReaderWrapped.json；生产只捕获系统实际提供的无副作用品牌接口。接口缺失的系统分支保持未验，现代源码含有函数不等于目标系统已启用，不能算作全部类型兼容。

标准 JS String.normalize 的显式格式参数在原 NativeString 中先于接收者转换；无参数／undefined 使用 NFC。零 length／不可构造、RangeError 和 getter 读取顺序应复用原输出，不能套用系统 JSC 的顺序。固定 AOSP Normalizer 委派到 Android ICU Normalizer2，Unicode 数据与原始 UTF-16 另对照；源码锁、官方测试及范围见 [规范化约定](string-normalization.md)。

Cipher.update／doFinal 的 byte[] 输出缓冲区范围以原 JDK 方法签名及实际 CipherCore 为依据；115 项新增输入固定写入长度、偏移、同数组复制、短缓冲区不消耗状态、分段和空输入行为。解密 getOutputSize 是上界，容量小于上界时仍按实际去填充结果判断，不直接拒绝；预览不改变当前对象。所有期望在实现前固定，Java／Android 提供器和 ByteBuffer 另行验收。

MD5withRSA 使用 PKCS#1 v1.5 DigestInfo 包含 MD5 OID／NULL 和摘要，再执行 RSA type-1 签名；不能只对原 MD5 字节执行 NONEwithRSA。新增 32 项原 Rhino／Hutool／JDK 输出约束确定性签名、空消息／六种 Charset、分段、共享／替换对象、跨算法验证和实际请求头；原版输出固定后才实现。

明确未实现或超限宿主触发后，库、主脚本和返回值转换都保留首个错误，普通数据异常及人工浏览器取消不属于该强制边界。core-13 的生产回归发现 __unsupported 经 catch 可被吞掉，修复并保留原失败输入；正文回退文字不能把兼容失败变成链路通过。

Cipher.wrap／unwrap 的模式与 Key 编码依据 [JDK 17 Cipher](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/javax/crypto/Cipher.html) 及 49 项新增原 Rhino／JDK 输出。已支持对称算法封装 SecretKey RAW 或 RSA／EC DER，解封使用真实 SecretKeySpec／KeyFactory；错误密钥类型在消费密文前失败，非法 init 模式使对象未初始化，WRAP／UNWRAP 不能继续 update／doFinal。非 GCM 重复封装重置消息；GCM 同密钥／nonce 重复加密拒绝。五项原 Hutool 输出约束 setMode 共享、外层加解密重新初始化和失败后重试；Android 提供器、其余 RSA 参数与其他密钥工厂须独立验收。

Java RSA Cipher 的 64 项原 Rhino／JDK 输出及固定 JDK RSACipher 源码约束 PKCS1／NoPadding／OAEP SHA1。单块 update 不输出，超长消息在 doFinal 前失败且不能自动清空；填充错误和成功终结才清空消息。输出数组先按密钥块大小检查，短容量不能消费输入；NoPadding 输出保留整块零。RSA Key 需有真实公私钥身份，普通 SecretKeySpec('RSA') 不能替代；OAEP 禁止私钥加密／公钥解密。既有 Hutool 多块行为不改，OAEP 扩展与 Android 提供器分别验收。

固定 JDK 17 的 OAEPParameters／OAEPParameterSpec／MGF1ParameterSpec／PSource 与 RSAPadding 进一步约束：Cipher transformation 默认 MGF1 SHA1，显式 spec 独立指定主摘要、MGF 摘要和字节标签；OAEP 参数 init 保留原名称与 MGF 引用，读取 spec 重新复制 PSource。DER 使用三个显式上下文项，默认值也编码；decode 空 SEQUENCE 恢复默认参数，格式仅接受 null／ASN.1，已知非法格式为普通异常。35 项原参数输出与后续 RSA 运算输入先固定参考后实施，包含六种已有摘要、原版密文、真实标签／MGF 失败、单块容量及编码／重建复用。参数 OID 元数据支持不等于实际摘要已实现；主／MGF 摘要缺口必须保留引擎分类，不可吞掉后通过正文检测。原生生成密文还需原 JDK 反向解密，完整阅读验收必须读取、编码、重建、解封真实密钥并读两章，不能以参数对象存在认定等价。SunJCE 与 Android 提供器差异仍待独立差分。

## 登录 Map 原约定

固定 BaseSource 的登录 Map 使用原 GSON／StringJsonDeserializer／LinkedTreeMap，头部和 SourceLoginDialog 表单使用 HashMap；实际 String 适配器及源码 SHA／Git blob、82 项 Map 与 125 项文本输入通过独立原执行器复核。数字、布尔、null、嵌套 JSON、键顺序、键覆盖方法及忽略 delete 不可按普通 JS Object 推断；类型、生产接入、HTTP 校验与剩余边界见 [Map 约定](generic-maps.md)。
