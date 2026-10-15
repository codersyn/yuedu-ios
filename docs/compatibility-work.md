# 原阅读兼容持续施工与验收

用户已授权持续补齐兼容、提交到现有私有仓库并运行既有标准 macOS 构建。2026-10-03 明确指示不再因云端额度等待答复，继续授权范围内的构建；不修改付费设置。按能力连续推进，局部用例通过不是任务结束；不要求用户为每个内部检查点再发送“继续”。公开发布、签名配置及用户账号操作仍按已授权边界处理。

交付条件已收紧：全部兼容完成并通过必要验收后才推送安装包。0.14.0 和后续中间包保留为内部验证产物；微信上下文刷新不再作为当前待办，不因构建成功提前交付。兼容范围中有明确未实现项或只有待确认差异时，状态保持未完成。

依据为 [固定源码及执行约定](source-rule-contract.md)；原始书源保持不变。没有实际 Android 差分、全部站点和 iOS 27 真机证据时，不声称全部兼容。任意脚本可调用平台宿主，未知动态调用与网站错误无法仅靠静态检查彻底区分。

## 执行顺序

- 当前优先级以用户最新“先修当前失败的书源”为准：先复现起点中文与番茄小说 2，逐字段对比实际请求和响应，修复阻塞搜索／目录／正文的差异，并把修复接入 App。修复后验证真实书名、连续两章、翻章及换源；需要登录、人工验证或源方密钥时明确显示，网站本次失败不冒充兼容问题或永久失效。
- 原 Rhino／通用 Java 实验仅保留为备用开发证据，当前不继续扩大无实际书源触发的类型、对象身份、特殊 UTF-16 或编译器对照。下列既有能力清单按真实阅读阻塞选取，测试数量不作为交付进度。
- [ ] 阅读汇总：目录卷／VIP／已购属性、更新前脚本、全目录排序与去重、标题格式共享计数、多链接目录／正文分页、下一章终止、正文合并后替换。
- [ ] 提取语法：正则列表及捕获组、默认选择器区间／步长／排除、JSONPath 末端属性映射及其余语法；逐项对照原语义。
- [ ] 请求／宿主：URL 脚本链、请求编码、connect/head 与响应、Cookie 开关、源／书籍／章节变量和常用工具签名。
- [ ] 脚本环境：远程库共享作用域、缓存与持久变量、Rhino／Java 类型和其余宿主清单；有明确边界与失败证据。
- [ ] 网页／登录：自动 WebView、资源拦截、浏览器重取、登录 UI／登录检查，人工操作与取消边界。
- [ ] 差分与交付：原实现输出对照、生产检测流程、多个真实网站抽查、iPhone 构建、安装包校验与已授权微信交付；签名和真机人工验收单独记录。

## 当前连续实施范围

2026-10-15 20:49：core-60 最终同产物全量 129 PASS／0 FAIL／221.67 秒，导入 9／库 12／集中回归通过，原 CPU 和阅读通过条件不变。准备按既有授权私有提交、推送和标准 Codemagic 验收；现代／iPhone 未验，不发包。

2026-10-15 20:31 后续计划：酷匠阅读的静态 Host 与实际请求站点相同，原 AnalyzeUrl 合并请求头后交给 HTTP 客户端，本项目却在解析头时一律拒绝。允许语法有效的 Host 进入源 Map，并在最终 URLRequest／网络／网页入口核对实际主机与有效端口；仅支持同一 authority，异站 Host 保留明确兼容边界，不能当成坏书源。保留 Content-Length／Transfer-Encoding 拒绝、注入／重复头检查和跨源跳转清除。先复现旧错误，验证大小写／默认端口／IPv6／脚本覆盖及实际回环传输、跨源隔离和失败路径，再检查原酷匠源及完整回归；不改原源，不降低两章标准。

2026-10-15 20:44：上述 core-60 集中回归通过，原同站 Host／默认端口／IPv6、脚本后追加、完整身份与两章、自动网页及错误分类保持；导入 9／实际回环库 12 项通过。首次新增测试因可变捕获／名称冲突编译失败，修正后集中运行又复现旧 Mac 的 URL.host 与 URLComponents.host IPv6 方括号差异；统一组件比较后原五组请求及集中回归通过，失败日志保留。最终原酷匠源为 response／搜索／网站非 JSON，未恢复阅读。原思路客用生产 App WKWebView 实际读通两章；另增 24 源和 10 条 Host 源检查见 [逐源记录](live-source-checks.md)。完整本机／现代／iPhone 继续验收，不发包。

2026-10-15 02:07：core-59 精确 b9aba8f 的 [Codemagic](https://codemagic.io/app/6ac379190c739db2611bd261/build/6acfc04b546ce6236cee992e) 全部 11 步成功；现代阅读／真实 WebKit 133 PASS／0 FAIL、库 11／iPhone 类型及设备编译通过，七猫原身份选择器 samplePassed／712 章／2522 和 1911 字不同。原 Gson 12、宽松网页参数和正文错误阶段已验。6 Map／12 Promise、晋江 CPU 与真实网站网页／全量书源、完整平台和真机仍未完成；首次旧 Mac CFNetwork 释放崩溃保留。原源不改，未发包。

2026-10-15 01:45：core-59 最终原 Gson／当前 Import 各 12、导入 9／库 11、完整生产 128 PASS／0 FAIL／207.48 秒。思路客原源已越过参数错误，100 本／身份一致／1038 章，CLI 缺自动宿主在正文停下；该站 App 网页正文仍未验。阶段夹具失败实际为两个相同 URL 被去重成一章，修为不同链接后通过，生产去重／标准未改。core-58 云端 11 步／133 项与七猫及 iPhone 通过，59 现代待复验，仍不发包。

2026-10-15 01:02 后续计划：思路客② 原 `chapterUrl` 生成 `{webView:“true”}`，固定 AnalyzeUrl 先严格 Gson、失败再宽松 Gson；原 useWebView 对除 null／空／false 外的值开启网页，弯引号保持原字符串，不改写成 ASCII 引号。复用已测试的 SourceStringMap 通用 JSON 元素解析，只补规范化入口与 SourceRuleJSON 的有界回退，JSON 导入和网站响应保持严格。验证普通／宽松参数、未知表达式不执行、大小／截断边界及实际 WebKit 全链路。检测保留请求字段但不把正文阶段的 chapterUrl 错误重新标成目录阶段。

2026-10-15 00:48：core-58 最终新增夹具通过，同组 62 源完成复验；本机完整首次在系统 CFNetwork 释放期 -11／80 PASS／152.95 秒，同产物原样复跑 128 PASS／0 FAIL／214.61 秒。不是先前 JSC 栈，不以一次复跑认定根因修好；既有 11 项回环网络正在核对，现代／实际 WebKit 与 iPhone 待复验。不放宽 CPU、不关证书、不改原源、不发包；[逐源记录](live-source-checks.md)。

2026-10-15 00:14 后续计划：晋江 `##` API 搜索实际在 HTML／JSON 混合 `||` 列表中提前抛出路径错误。固定 AnalyzeByJSonPath.getList／getString／getStringList 捕获失败后继续非空分支；本项目只允许确认的配置错误在 `||` 中继续，存在有效解析分支时继续返回其结果（含真实空列表），全部分支均未能解析时保留首个错误；执行／CPU／网络／未知能力不忽略。JSON 脚本的 `java.setContent`／Jsoup 调用复用现有 HTML 解析缓存和元素回调，资源与寿命不扩大；以 JSON 初始页→HTML 元素→JSON 书籍的实际形状验证并重跑全量。

2026-10-15 00:04：62 条未改原源的 core-56 真实批量结束，阅友完整身份与两章通过，SF《斗罗大陆之极北传说》351 章／3383 和 3974 字不同、因原详情缺字段为部分验证；30 网络、16 响应、11 待确认、2 配置和 1 CLI 人工界面边界。看书神网的配置项实际由合法 `$.[*]` 误拒绝引起，原 Jayway 新 8 项确认后正在修复；SF 另一本返回明确错误页，不判整站永久失效。下一步修复番薯两条源在 JSON 请求体中未加引号的 key／page 参数：仅把已知 key 保留为安全单次字符串替换、page 保留数值／null，保留引号内参数和未知表达式错误；对照原 AnalyzeUrl 在解析参数前替换的顺序，验证请求字节与失败边界。原书源及 CPU／网络上限不改。

2026-10-14 23:30 本轮计划：优先修复实际失败源。固定 AnalyzeRule.getString 的 isUrl／AnalyzeByJSoup.getString0 只取默认 HTML 模式首值，BookList.getSearchItem 在空书名时跳过节点，非空书名的空链接回退响应基址。SF 搜索页已只读取得 24 条有链接书籍和一个空 ul；用该形状的自产夹具验证空节点、多个链接、默认／JSON／XPath／JS 模式及两章，原始源不改。晋江先记录真实请求大小／次数与解析重复，未定位前不放宽 CPU。随后扩大真实书源批量探测，仍分别记录规则、引擎、网络、响应与人工验证，不把静态无发现认作可读。

2026-10-14 20:38：最终 core-55 的本机连续两次 126 PASS／0 FAIL及精确 bfca2bf 云端 11 步全部通过；现代阅读／实际 WebKit 131 PASS／0 FAIL、库 11 项、iPhone 类型／设备编译通过。真实七猫由同 App 检测器精确匹配《斗罗大陆》，10 本／书名作者一致／712 章／两章 2522 和 1911 字不同；现代重复声明与解密夹具通过。仅提取受控统计，未发送安装包；晋江等其他失败、12 Promise／6 Map 修改、其余平台／共享域／真机缺口保留，未宣称全部兼容。

2026-10-14 20:02：core-55 的两次同产物回归均通过导入函数／七猫解密夹具，随后分别在验证码段前后 SIGSEGV，原 82／78 PASS 与崩溃报告保留。栈位于 autorelease pool 的 JSValue／JSContext／JSVirtualMachine 释放，尚未证明具体平台根因；[WebKit 221107](https://bugs.webkit.org/show_bug.cgi?format=multiple&id=221107) 记录过相关 ObjC 包装对象与 VM 释放顺序。按该边界让每次求值的临时对象池先清理、context 保持到清理完成；仅返回已校验的 Foundation 数据，原 CPU／网络／大小预算不改。继续重编及完整重复检查，不用偶发通过掩盖可重复的崩溃。

2026-10-14 19:44：a24561a 的 Codemagic 阅读检查在原导入函数第 2 项重复声明输出失败，后续实际探测／iPhone 步骤 skipped，原失败保留。已在现代 V8 用同一 AST 适配稳定复现返回 first 而原 Rhino／旧 JSC 为 last，定位为块内函数绑定与 Annex B 外部拷贝顺序；core-55 在 with 正常退出时导出最终捕获函数，保留原六项期望及预算。新版仅修该明确差异，继续完整本机与现代回归，不把旧 Mac 通过当作现代平台通过。

2026-10-14 19:29：当前 69书吧.com 的搜索脚本原样在固定 Rhino／原 ClassShutter／WrapFactory 中也得到 EvaluatorException，与本机的正则 flag 语法错误一致；这一条已确认是当前源规则的脚本错误，不据此判断网站或全部其他规则永久失效。七猫两条原源已实际完成搜索、同书详情、712 章目录及不同两章；仅记录本次样本，未推广到全书／全源或 iPhone 验收。

2026-10-14 19:14：两条七猫实测已到 10 本搜索／目标书名与详情一致／712 章目录，正文在 with 内声明、外部调用的 decode 函数找不到 Base64。固定原包装执行同形函数得到 fixture，直接 JSC 为 ReferenceError；类本身已经存在，不是增加 Base64 名称。复用私有 AST 仅处理代码内明确创建的 JavaImporter 的 with 块直接函数声明：在声明执行位置重新绑定捕获该 with 作用域的函数，不污染全局导入，不改原源或 CPU 预算。普通 with、复杂对象／动态导入来源不扩大；原始函数与递归／重复声明、导入歧义及容量失败一起验证，随后重跑真实两章。

2026-10-14 19:02：两条真实七猫源在 ruleSearch.bookUrl 的 `params={id:{{$.id}}}` 同样触发 JS SyntaxError。固定原 AnalyzeRule 的 getString／getStringList 在执行每段脚本前调用 SourceRule.makeUpRule，且从右向左求模板；getElements 没有这一步。本批只补字段／字符串列表及其转换链的脚本模板，用原节点提取规则、当前段 result 求 JS 表达式，保留变量与递归／输出预算。URL 请求脚本与列表提取不扩大；用七猫形式的逐书 ID／签名、不同两章与错误边界验收，再重跑真实源。晋江已越过 toArray 缺口，但真实搜索仍触发原 CPU 预算，保持未恢复，不提高预算。

2026-10-14 18:43：本批笔趣阁书源的 bookSourceUrl 带作者标签，搜索却是有效绝对地址；当前在执行请求前强制把标识解析成 HTTP 基址而失败。固定原 NetworkUtils.getAbsoluteURL 会直接保留绝对地址，不应因标识不能用作基址而阻止它。只为这类静态绝对搜索入口复用已声明的 HTTP 源站，不改标识／去重／状态键，不放宽请求协议。动态／相对入口缺少可靠基址时仍报告明确边界；以不改源的完整两章、身份／存储键和非法协议检查验收。

2026-10-14 18:17：新抽查 10 条公开源后，晋江列表实测在 `result.toArray()` 失败：HTML 前置选择结果被作为普通字符串数组传入，并且 HTML 列表脚本返回 JSON 书籍对象时没有对应节点转换。按原 getElements 的逐段列表语义补齐元素集合传递、集合自身 toArray 与 HTML→JSON 列表，继续接通同一源实际调用的 org.jsoup.Jsoup.parse／select。仅复用现有 SwiftSoup 解析，不添加联网或文件版 Jsoup；用原 Rhino 包装／固定 Jsoup 1.16.2 对照基本输入，再跑身份、目录、不同两章和失败边界。书香之家被 Connection: keep-alive 一项阻塞，核对后只放行 keep-alive／close，继续拒绝 Host、长度、传输编码、注入与未知连接指令；用真实回环 HTTP 验证。新源包仍与 3907 条旧快照相同，原源不改。

2026-10-13 23:50：番茄公开替代入口取得 10 本匹配书籍，详情经正常重定向返回 HTTP 200／零字节。原 `$.data.book_info@put:{list:$.data.item_list}` 解析通过；运行时错误来自对空白 HTML 节点执行 JSON 提取，已修复其兼容缺失误报。正常搜索／身份／目录／不同两章与空白／HTML 失败通过最终生产回归，未知与非法语法保留原分类；真实替代入口重跑已改为响应格式不符。原番茄参数拒绝和起点人工验证尚未解除，未恢复实际正文；已复用用户指定的旧 DevTools MCP 连接，精确 a49ebc7 新构建排队，现代／iPhone 待验。

core-50 规范化检查点已通过本机完整验证：76 项真实原输出冻结，原方法的显式格式优先／RangeError、getter 顺序、零 length／无 prototype／不可构造与已测 Java String 赋值普通错误进入生产。固定 ICU 76.1／Unicode 16 的原始 UTF-16 桥通过全部 19965 行／399300 次实际 JSC 输出、原生四格式及全部未列出码点的 4388108 次身份转换；故意错误期望被拒绝。新增输入／扩展／调用／累计容量和普通错误后的原生边界，预算仅追加到 46 项。完整 -O／WMO 113 PASS／0 FAIL、210.9 秒，参数快照和不同两章保持；原 CPU、旧五族输入／期望／标志不改。现代／设备、共享域／函数源码反射及其余 Java／Android 仍待验，不发包。

core-49 品牌检查点只完成固定参考、条件接入与旧系统回归，现代分支仍待验：76 项原默认／固定包装输出及输入摘要分别复验，18 项默认差异保留。Error.isError／Promise.isPromise 在原包装与本机旧 JSC 均为 undefined；捕获现代系统实际提供的无副作用接口，测试分别按 64／12 项运行，缺少时显式 UNVERIFIED，不以原型、用户 getter 或 Promise.then 猜测。本机完整 -O／WMO 111 PASS／0 FAIL、190.5 秒，包括缺失能力路径的普通错误、零 getter、快照／不同两章及原生超限恢复；41 项预算仅追加一项，不改旧预算、995／208／210／120 输入／期望／标志。当前四项旧 Key 仍未验，现代 JSC／iOS 27 与其余缺口继续施工。

core-48 Proxy 检查点已通过本机完整验证：120 项原 NativeProxy 默认／包装输出冻结，118 项生产由修复前 66 项一致到全部一致；两项普通对象代理额外调用／new 差异保留未实现。真实 Java／Symbol 包装不能作为 target／handler，Symbol 原型和普通继承者允许；revocable 的 name／length／可写描述符按实际原输出。私有弱引用登记书源创建的代理，Key 重载在数组判断前识别撤销代理，保留 InternalError／零 getter；内部 String／整数／数组／正则／包／导入桥捕获原生 Proxy，不受书源改写全局影响。Key 204／208 与类调用 210／210 复用旧原输出，仅已实现标志定向更新；四项 Error／Promise 实例仍未实现。最终生产 -O／WMO 111 PASS／0 FAIL、276.2 秒，Java Proxy 错误保留正文 uncertain、撤销／全局改写后参数快照与不同两章恢复，后续原生预算不能隐藏；原 995 类型、208 Key／210 类调用代码和默认／包装输出不改。两组本机 XPath／本轮现代平台及完整 Java／Android、共享域、原型／跨 Realm 仍待验，不发包。

core-46 原生 JS Key 类型检查点已通过本机验证：208 项原默认／包装输出独立冻结，生产复用其中 202 项；122 项内置原型／继承对象及 getter 输入由 88 项一致到全部一致，扩大 Key 86 项由 52 项一致到 80 项一致。只读、预先捕获的内置槽操作不读取用户属性，不修改集合／字节、不消费 Promise；Error／Promise 实例与 Proxy 的六项差异保留未实现。最终本机生产 -O／WMO 109 PASS／0 FAIL、195.9 秒，包括 getter 零调用、参数编码快照／不同两章恢复和原 CPU／资源边界。旧 995 项输入和期望不改，现代／iPhone 本轮仍待验，继续私有提交和下一兼容检查点。

core-47 Java 类调用检查点已通过本机验证：九个既有无公开构造函数的具体／工具类，210 项原默认／包装输出冻结，生产复用 205 项，由修复前 9 项一致到全部一致。私有弱引用记录真实实例所属类，类调用沿原型返回原包装实例，instanceof 不接受普通继承者；new、非法类型／数量及伪造属性保留 InternalError。内置方法改写、Proxy 原型回调／非法零回调均按原输出。完整生产 -O／WMO 110 PASS／0 FAIL、205.1 秒，包括构造错误的正文 uncertain、五类身份、参数快照／不同两章及后续不可吞对象容量。旧 995 类型／208 Key 原输入和期望不改；五项 Java Proxy 目标拒绝、抽象类／接口、完整描述符及 Android／真机仍未完成。继续私有提交，不发包。

原解释器首轮编译实验：固定 Rhino 1.8.1／TeaVM 0.16.0／已校验临时 Maven 的同源 JVM 最小例通过，C 依赖分析退出 1；44 条诊断去重为 13 类基础库缺口，涉及 StampedLock、multiplyHigh、规范化／排序、时区／Locale 和权限。不生成成功声明、不用占位掩盖；编译器 class-file major 61 与本机 JDK 17 相符，不能归因为 Xcode 或 Java 版本。正式结论、来源和后续验收见 [原解释器编译评估](rhino-aot-evaluation.md)，生产引擎、Vendor、CI／签名不改。

core-45 Key 参数检查点：45 项基础 Key 值、真实 Java 对象／数组、Proxy 接收者的重载选择顺序及内置方法修改输入已固定并通过原默认／原包装；同一生产输入由 12 项一致到全部一致。基础类型和重载选择先于接收者检查，不读取自定义属性猜测对象类型；私有密钥和数组判定在库之前捕获。995 项默认／包装及完整本机生产 -O／WMO 已通过，108 PASS／0 FAIL、190.8 秒；非法 Key 的正文报告保留 uncertain／InternalError，捕获参数错误后编码快照／不同两章仍正确，原资源超限不能隐藏。86 项扩大 Key 原输入由 18 项一致到 52 项一致，其余 34 项原生 JS 对象转换继续施工，不作为全部 Java 或 Android 通过。现代／iPhone 本轮仍待验。

core-44 方法接收者检查点：21 项实际原接收者和方法身份／name／length／赋值／删除结果已冻结，原默认与原包装独立执行；生产修复前六项一致、修复后 21 项全部一致。以私有弱引用记录两个工厂对象所属类，参数对象复用既有私有登记；原型链接受真正继承对象，普通／空接收者按原 InternalError。三个方法复用同类稳定函数，赋值和删除保留原错误及身份；不向书源开放任意对象登记，不改其余方法。950 项默认和原包装及实际独立 JSC 已通过；最终本机生产 -O／WMO 完整退出 0，108 PASS／0 FAIL、298.2 秒；新增参数快照／不同两章和 catch 后不可吞资源边界通过。现代／实际 WebKit／iPhone 本轮仍待验。下一 Key 转换已扩大至 86 项原 Rhino 可编译输入，默认和原包装均相同，当前生产仅 18 项一致；两项原 Rhino 不支持的 class 语法另记录，不以本批完成替代完整类型兼容。

core-43 Class 参数检查点进行中：完整原 884 项 Java 类型及 99 项 AlgorithmParameters 输入已在真实原 ClassShutter／WrapFactory 下执行，原默认 JVM／Android 输出不改。原类型输入有 77 项未捕获 JavaException、两项已知导入／Integer 差异，参数输入有 52 项未捕获异常；这是输入数量，不是书源或独立缺口数量。新独立包装输出固定输入 UTF-16 摘要、成功值、异常类、脚本可见名字及底层异常类型；JVM 身份地址不作为可复现输出。当前补充 Class／null／undefined／普通对象／参数数量和同名导入冲突的原结果，随后验证生产普通错误恢复、参数状态、资源 catch 和完整两章。追加 45 项同输入原默认／包装对照，生产模块由修复前 6 项一致到修复后 45 项一致；929／99／88／52 项默认与原包装、实际独立 Java／签名入口均通过。首次完整生产在新 Class 正文断言停下，实际报告证明 outcome=uncertain／正文第 1 章正确，但 safeDetail 隐去异常名；保留原输入和断言，报告改为仅显示九种固定名称，任意消息／自定义名继续不存储，新增隐私／分类回归后重新完整编译。最终当前生产 -O／WMO 完整 108 PASS／0 FAIL、353.7 秒，普通异常显示／恢复、两章与资源边界以及异常报告不存任意消息／名称通过；私有同步、本轮现代和 iPhone 待验。下一 Key／接收者已有 36 项原输出，当前生产 12 项一致／24 项不同，继续逐项修复，不宣称全部兼容。

下一原包装检查点：在 URL 完整回归后，按原 NativeJavaPackage、ClassShutter 和 WrapFactory 校准已确定受保护的 Class／File 及包对象行为。先冻结实际 typeof／字符串／别名／子属性／构造／属性和数值索引结果，再验证 JSC 原生对象的默认转换及释放；不把未实现且原版真实存在的类伪造为包，不扩大到任意反射／文件／系统 API。Class 参数的原 JavaException 另以真实调用结果对照，不能只改错误名字。库标准包与当前规则 java 宿主分开，完整共享作用域仍按既有约束实施。

2026-10-11 13:48 下一 URL 包装范围：以已校验完整 JsURL 与原 ClassShutter／WrapFactory 先固定 getClass 的 null 返回、参数／接收者／构造／方法身份／属性赋值差异，再接入生产域对象及查询 Map。Java 对象登记函数只由 Swift 保管并作为初始化函数实参传入，不写入脚本全局，不允许任意脚本对象注册；现有 Map 容量、URL 请求／CPU 预算和其余明确缺口保留。原默认 JVM／Android expected 不改，原阅读差异独立保存；验证包括独立 JSC、普通错误恢复、动态头和身份／目录／不同两章及现代构建。

core-42 独立检查点：185 项地址与 59 项 URL 脚本通过原默认、实际原包装及独立 JSC。21 项新增输出覆盖 URL／Map getClass 和原 Map 属性／函数值；函数赋值的旧导出差异已用实际 typeof／身份／调用结果定位，重新冻结该新增输入，原 38 项输入与默认／Android 期望保留。本机完整生产 -O／WMO 已通过 108 PASS／0 FAIL、409.8 秒，普通错误恢复和 catch 后引擎边界均验证；本轮精确 cce18f0 的现代阅读／实际 WebKit 已 111 PASS／0 FAIL、阅友身份／目录／不同两章和 iPhone 类型检查通过；设备编译触发原 15 分钟总上限，未通过该版设备包验收。数值／Boolean 对象、其他 Map 类型／方法不伪装为已支持。

2026-10-10 22:17 core-41 已按原包装层补 String／Integer／Charset／数组、已测密码对象／工厂／KeySpec／Pattern／Matcher 的 getClass／Integer.TYPE；62 项原参考和其中 56 项生产输出、普通错误／继承接收者／方法身份通过，六项包及 Class 参数差异保留。默认 884 项输入／expected 不改，仅一个已校准输入增加 readerExpected；原 35 条边界输入不改，其中已支持 char[] 的 getClass 改为验证真实成功，其余资源拒绝不改。URL 原 185／38 输入与桌面／Android输出不改；实际包装的 38 项及两个 String 字段失败分类通过。最终本机 -O／WMO 完整 108 PASS／0 FAIL、237.7 秒，独立 Java／URL 检查通过；现代 core-41 的后续完整日志已核验 111 PASS／0 FAIL、阅友身份／目录／不同两章及 iPhone 编译，11 步成功；完整共享库／全部平台仍未完成，不发包。

2026-10-10 20:34 下一包装校准范围：先以固定原 ClassShutter／WrapFactory 的真实输出补 getClass 参数、方法身份、借用接收者及受保护 Integer.TYPE。实现限定已接通的真实 Java 对象，使用私有弱引用标记和初始化前捕获的调用／原型操作；合法对象只返回原版 null，错误参数、接收者、构造和方法改写保留可捕获 InternalError。未知类、资源预算、Provider 和 Class 参数差异不伪装成功。验证先比较修复前后同输入，再完整生产阅读、故障分类和现代平台；原 JVM expected 保持不变，原阅读包装输出单独保存。

2026-10-10 20:22 当前检查点：正式共享参考已扩为 116 项／173 次调用，原 100 项不改；可信函数调用临时执行器为 113 项一致／3 项真实 Java 包不同，7 项引擎边界和 123 个 Swift 包装上下文释放通过。core-40 修复真实生产 JavaImporter 受内置方法修改影响，六项默认 Rhino 与原阅读包装层输出一致，六组生产身份／目录／不同两章通过；仅可信 Swift 的规则开始入口重置原生工作计数，32 对象上限与保留消息不变。新固定原 ClassShutter／WrapFactory 参考已通过 20 项 JDK 对象输出，确认默认 JVM 与原阅读对象包装存在差异；生产 getClass／Class 参数校准、持久宿主／AST／描述符／缓存及完整 Android 仍未完成。最终本机生产 -O／WMO 完整退出 0，107 PASS／0 FAIL、186.8 秒；临时 Swift 5.7 依赖与两组 macOS 13 XPath 的平台边界保留，现代 core-40／实际 WebKit／iPhone 未验，不发包。

2026-10-10 19:02 后续共享库接入检查点：继续扩大原 Rhino 的内置方法修改与调用绑定差分，先冻结库覆盖 Function.bind／apply／call、Array.slice 及声明临时名称的真实输出，再检验同 Realm 执行器。内部调用须使用库初始化前捕获的可信操作，不能在书源覆盖方法后重新从原型读取；保留源码自身修改和原输出，不添加假 Java 对象。验证仍分别包括原输出、CPU／输入边界和逃逸回调寿命，未正式接入的实现保持实验状态。

core-39 的既有构建现已实际 GET 200 确认为 finished、精确 e28510d、M2、SSH 关闭，11 步全部 success；完整阶段日志为 108 PASS／0 FAIL，含实际 macOS WebKit，真实阅友检查及 iPhone 类型／无签名编译步骤通过。此证据不代替共享库整体、完整 Java／Android 或 iOS 27 真机验收；产物不下载／发送。

下一原生宿主检查点复用真实生产 Java／密码模块，验证库保留的 String／MessageDigest／Cipher／数组跨新规则仍是同一对象，回调只向当前规则记录普通异常或首个引擎边界，不持有首条规则的 source／book／Cookie。持续宿主需要将每次规则的 128 次调用／16 MiB 参数预算与 32 个存活密码对象的容量分别管理；仅新增可信 Swift 入口重置调用计数，不能重置对象编号、密钥或消息状态，也不向脚本开放重置。先用实际原版连续规则固定输出，再检验超限被 catch、下一规则、保留对象和包装上下文寿命；JS 字符串／数组的跨规则容量、完整包解析和缓存仍须后续验收。

2026-10-10 core-39 预算检查点已通过本机完整验证：生产旧代码的库／主脚本及主脚本／JSON 分别约 0.588／0.577 秒仍成功；修复后将当前线程 CPU 剩余时间用于每次 JSC API 入口，并在返回和导出后核对累计时间。保留 0.5 秒、原输入／878 类型／35 预算／218 数组和错误分类；同步等待网页／网络不按墙钟计入 CPU。实际 JS 与原生阶段、catch、普通错误与下一 VM 恢复、低于限额／等待成功及完整生产 105 PASS／0 FAIL、247.3 秒。新增响应检查初始走对象键访问，没有执行耗时回调，明确传文本后保留两次实际调用断言；原检查不改。现代系统／WebKit／iPhone 独立待验，共享库、完整 Java／Android 和真机仍未完成。

2026-10-10 01:18 后续独立共享库实验补初始化 CPU／连续库累加、根输入与解析 CPU，并以实际 Acorn 子类限制节点分配和 parse 调用深度；当时 7 项自产引擎边界通过，原 100 项保持 97 项精确一致／3 项真实 Java 包不同，107 个 Swift 包装上下文释放。该实验的独立库构建帧不代替生产冷启动总预算；持久原生资源、完整 AST／描述符、Java 宿主和缓存接入继续待完成。core-39 的排队后来已完成全部 11 步，完整结果见本节上方；旧 core-38 未开始即取消，不重复排队，也不发包。

2026-10-09 本轮返回转换修复：先追加原 Rhino 实际生成的 4 项返回输出，保留原 77 项；复现书源覆盖 Array／Object 方法或声明 `__value` 时的生产差异，再将内部归一化和 JSON 树遍历改为私有、预先捕获的操作。不修改书源自己的内置对象，也不改变既有大小、节点、深度和 CPU 限额。验收覆盖原输出、元素／响应转换、普通异常和超限，以及完整搜索／详情／目录／不同两章；共享库整体、现代工具链与 iPhone 继续独立验收。

共享脚本库先固定原行为再接入：已校验原 ScriptBindings、buildScriptBindings、RhinoScriptEngine 与 SharedJsScope 的 SHA-256／Git blob，100 项、151 次规则调用的实际原 Rhino 输出已冻结并通过复核。普通对象／闭包／原型状态共享、密封顶层不可改、规则局部遮蔽、库函数不读取规则绑定以及编译／动态 eval 错误分别验证；原标准 java 是包对象。参考只隔离执行作用域方法，不冒充原 Android LruCache／WeakReference／ACache 或生产接入。下一步按 [共享库接入约束](shared-js-scope.md) 设计库实例和新子作用域，先复现当前生产差异，再覆盖动态头／身份／目录／两章、初始化失败、并发隔离、跨规则原生预算和 CPU catch；不能用保留整个带登录宿主 VM 或 JSON 序列化对象代替原语义。

core-36 已补齐原 MatchResult 捕获快照、usePattern 和 Matcher.toString；19 项原版对象状态保留 5 项桌面差异，合计 292 项正则／状态。原型 setter 干扰的同一输入在旧 NSArray 返回桥失败、新 JSObjectMakeArray 桥通过；系统正则返回栈的 SIGSEGV 已按异常／空对象检查修正。本机 102 组完整动态头／身份／目录／两章及 catch 分类通过，7812104 的现代阅读和实际 WebKit 105 PASS、阅友抽样通过。完整设备日志已定位 ICU 的 pkgdata 命令行工具调用 iOS 禁止的 system()，a36669a 已关闭设备工具目录并保留原 Mac 数据打包工具和 iOS 配置指纹；修复后的 [精确构建](https://codemagic.io/app/6ac379190c739db2611bd261/build/6ac7c0ec546ce6236cec9af0) 已全部成功，11 步包括 105 组现代阅读／实际 WebKit、真实阅友、SwiftPM 新 C 模块依赖／manifest、iPhone 交叉编译及设备链接。其余 Java／Android 与 ART／真机保持未验，不发包。

core-37 已修复内联 jsLib 的静态漏报，未知共享语义继续保留 review；92132f9 的更正选择器重跑已 11 步 success，完整现代阅读／实际 WebKit 105 PASS、阅友身份一致／779 章／两章不同及 iPhone 构建通过。原 77 项的修复前生产比较为 36 项一致／41 项不同，含错误表示，不能换算网站数或独立缺口。core-38 已消除库修改数组／对象方法与 `__value` 冲突导致的返回误报，4 项原输出和 4 组完整两章、本机整体 104 PASS／0 FAIL；精确 a496ceb 的 Codemagic 构建已提交一次并保持 queued。core-39 在此基础上补累计 CPU，本机 105 PASS／0 FAIL；当前正式原输出为 100 项／151 次，临时共享作用域 97 项一致、3 项真实 Java 包差异，预算／上下文与描述符结果明确记录，未合入生产。其余平台兼容和 iOS 27 真机仍未完成，不发包。

2026-10-08 20:43 core-35 已接通 [固定 Android 正则运行桥](android-regex-runtime.md)：ICU 76.1 私有静态符号、原始 UTF-16、String 的 matches／replaceAll／replaceFirst／完整 split，以及已测 Pattern／Matcher 状态和 Java 替换模板。原 261 项及 154 项输入不改，追加 12 项真正原版状态输出，合计保留 41 项桌面差异；本机 102 组生产阅读、7 个受影响宿主入口、原参考和资源／缓存拒绝路径通过。原 0.5 秒与原预算断言保留，catch 不能隐藏 native 超限；完整许可与源码／构建指纹固定。现代 CI、实际 WebKit、iPhone 交叉编译及 ART／真机继续独立验收；MatchResult、Stream、StringBuilder append、其他 Java／Android 与全源检测仍未完成，不推送安装包。下一步先完成本批云端验收，再逐项核对原版未接入 API，不能以样本成功判断站点失效。

2026-10-07 12:21 完整原正则开发参考已运行：固定同版 29 个 Java／JNI／辅助文件及官方 ICU 76.1 归档，全部原源码／Unicode 数据与归档逐文件比较，15 个正则文件另核对 AOSP Git blob。原 Pattern／Matcher 整体方法仅迁移包名，原 String 五种方法、JNI 状态与匹配方法体不改；明确绑定 JDK String 存储／Cleaner／JNI、SDK／targetSdk 36 及两项原 Android 14+ 开关。新正式入口在实际 Rhino 中通过 261 项正则、保留 38 项桌面／Android 差异，并通过原 154 项拆分及 878 项类参考；异常类别和未配对 UTF-16 已固定。不执行网站或 Android UI，不增加 iOS 依赖，不冒充 ART 或生产接入。原拆分锁漏写 java 包目录的两条 URL 已用官方目录／鲜下载哈希证明并修正，原 SHA／blob／期望不变。下一步按这些输出接有界生产桥，完整回溯／分配／超时不能 catch 后伪装成功，必须进入动态请求头／身份／目录／两章回归；若需要运行依赖，先核对许可、维护及实际需要。

2026-10-07 22:18 core-34／dc75cd3 已完成本轮 Codemagic 133 修复验收：[精确构建](https://codemagic.io/app/6ac379190c739db2611bd261/build/6ac6487dde4f6899ca0cdb33) 11 步全部 success，完整生产 102 组及实际 macOS WebKit 合计 103 PASS，原 host-budget-31 和新原生分配／私有接口／正向容量检查保留。原始 JSStringRef UTF-16 直接复制到 JSC 管理的 Uint16Array，不经 Swift String 或逐字 JS 循环；原生分配前再次限额，初始化后删除全局私有宿主，Java Proxy／JSON／数字键／未配对字符不改。原 0.5 秒、878／35／218 输入／期望保持不变；本机 100 组及 7 个受影响独立宿主入口先已通过。阅友实测身份一致，搜索 5 本、目录 779 章、两章 3299／2295 非空白字符且不同；iPhone SDK 类型检查／无签名设备包构建通过。原批准入口 `/devtools/browser` 已连接并读到实际失败／成功日志，未改变 CI／账单或推送诊断分支／创建 webhook。完整正则／其余 Java／Android、全源与 ART／iOS 27 真机仍未验收，IPA 未下载或发送；继续本节的有界正则接入。

2026-10-06 19:16 用户允许连接后，实际 Chrome DevTools MCP 已读取精确构建 6ac3d2a47394575b200b581a／528c98e 的页面和完整阅读步骤响应：失败位于 signatures → JavaTypesChecks，原 0.5 秒 CPU 限制触发 executionLimit 后退出 133，实际 WebKit／iPhone 尚未运行。先给原 Java 类型参考及预算检查补充仅在异常时输出的用例编号，保持全部原脚本、预期、顺序及错误断言；以相同生产运行时在本机检查耗时，必要时运行已授权的标准云端构建定位具体输入，再按根因修复。不得接受超时替代宿主预算断言、放宽限制或跳过输入，也不把本机先前字体超限当作本次云端原因。未完成兼容与真机验收前仍不发送安装包。

2026-10-06 19:37 新异常定位包装移除后与原 JavaTypesChecks 逐字一致，当前 Mac 的原生产运行时通过 878 原类型和 35 原预算输入；全量编译成功，仅原 11 处 trailing closure 警告。当时完整回归在 35 组后报 cryptography／ScriptCryptoError.failed，未确定具体密码调用；随后以同一原方法的逐调用日志和系统 API 权限对照定位为工具沙箱限制，见下一条。Java 用例编号已提交至私有仓库供云端定位，生产实现、全部参考夹具和预算保持原样。

2026-10-06 19:54 原密码方法逐调用定位为固定 RSA 脚本，继续用完全相同 SecKeyCreateRandomKey／SecKeyCopyPublicKey 输入对照：工具沙箱返回 Security -50，正常权限通过；不是新的产品密码算法差异。原完整编译程序在正常系统服务权限下退出 0、100 组通过，没有改生产实现、原夹具、断言或执行限额。异常编号提交 e01092b 已正常推送并只读确认 main，真实 MCP 已提交新构建 6ac4dec07394575b200b9e1a，后端确认 main／该精确 SHA／mac_mini_m2／native-ios-checks、无 SSH；页面输入保持阅友小说@sma.yueyouxs.com／三国争锋。当时 queued、startedAt=null，后续已结束 133，最新状态见本节开头；不将排队、提交或本机通过当作现代 WebKit／iPhone 验收。

2026-10-06 00:42 继续完整 String 正则路径：先把固定 AOSP Pattern／Matcher 整体方法及原 PatternNative／MatcherNative／MatcherState 接入开发 JNI，对 UTF-16 原字符和真实 Rhino 分派冻结 matches、replaceAll／replaceFirst、一般 split、捕获和异常输出。只迁移原 Java 包名并绑定已核对的 targetSdk 36／Android 14+ 兼容开关、JDK 字符串存储及分配释放，不以桌面 Pattern 或自写替换算法生成原期望；原 native 方法体保持不变。随后才接有界生产桥，覆盖普通异常恢复、预算不能 catch、动态请求头／书籍身份／目录／两章。任何新运行依赖须先核对原实现、许可证、维护和实际需要；开发 JNI／当前 Mac 结果不冒充 ART、现代原依赖或 iPhone 验收，最新 Codemagic 构建状态独立读取。

2026-10-06 00:59 原辅助 IcuUtilities.h／cpp、JniConstants.h／cpp 与 ScopedJavaUnicodeString.h 已按固定标签目录的 Git blob 下载核对，加上原 Java／JNI／MatcherState 共 11 文件通过 SHA-256／Git blob 复验。一次源码响应被远端提前断开，仅增加最多两次完整重读，未接受截断正文或降低 TLS 校验。下一步仍是原 Java 方法、原 native 调用与实际 Rhino 的可运行开发绑定及固定输出，暂未增加应用依赖或生产方法。

下一字体范围为 queryTTF／queryBase64TTF／replaceFont：已核验固定原 QueryTTF.java blob c5b9695c7ee72a8b53f8501dd723f053f48e5cbd，其运行依赖只有 JDK 和 Keep 注解，可直接编译原解析器。先生成不含用户字体的 cmap 0／4／6、短／长 loca、简单／复合轮廓与坏数据夹具，冻结原字形字符串、正反查、空白和替换结果；保留原相对坐标、忽略格式及重复映射语义，不用系统字体渲染冒充轮廓等价。再实现有界二进制解析、真实对象查询、原样文本替换与源会话缓存；网络字体走原请求选项、Cookie、频率及已有网络预算，未知本地／文件类型仍明确分类。必须验证重复字形的原 HashMap 顺序、复合缩放浮点文字和 malformed 输入，再加入生产两章／错误／catch 回归；JDK 对照不代替 Android 或设备验收。

字体输入／原输出已先固定为 38 个自产二进制、21 个原 Kotlin replaceFont 结果及全部 65536 缩放文字摘要，源码和开发依赖逐项校验；原 HashMap 树根前移导致同形逆查实际选 256 而非后插入的 384，必须保留。原生解析先独立验证，不预先删除未实现提示；读取范围与累计轮廓／映射操作有界，坏数据保持原因待确认，超限明确为引擎边界。后续二进制下载纳入共用脚本网络预算并使用源 Cookie 和限流，不能用文本响应重编码获取字体字节。

core-21 已接通原生字体、真实二进制网络、实际 JSC 与源会话缓存；私有 CI 37165522687 对 dc57d2a 全步骤通过，含 80 组生产阅读、实际 WebKit、已测阅友两章及 iPhone 构建。原 CacheManager 已核对为 4 项 LRU，字体缓存不锁住网络／脚本构建。25 项原 Rhino 字体输出额外确认普通 JS Double 键不能读 Integer 表及数字／字符串／空数组到 int 的转换；已修正此前整数化 Map 的错误方向，未对照的修改／遍历明确为引擎缺口。既有 queryTTF('x') 输入保留，接通后按真正坏字体数据断言待确认，并保留其他未实现宿主分类；字体模块整体仍进行中，不交付中间 IPA。

下一批先固定字体宿主的原 Rhino 返回类型与 Java 包装对象调用；当前轮廓 String 和反查 Map 的 Integer 被普通 JS 值替代，序列化结果相同不足以证明对象兼容。先追加原版 typeof、方法、键和值比较、边界转换及身份输出，再复用既有 Java String 桥并补齐必要数值对象；未知反射、Map 修改／遍历须保留明确缺口。生产检查覆盖对象方法贯穿两章、被 catch 的未实现和预算，不改变原字体输入／输出。

同时接入 toNumChapter：已核验原 AppPattern／StringUtils／JsExtensions 的 Git blob；提取并执行原 Kotlin 函数，固定首个第…章匹配、前后文字丢弃、ASCII 空白／全角转换、中文单位、非法输入、Int 溢出与 Rhino 参数转换。原输出先冻结后实现原生工具；必须验证目录标题／章节格式和完整两章检测，以及超限仍为兼容证据。Android 字符数据库差异和未配对 UTF-16 不假定已完成。

core-22 已接通字体 String／Integer 返回对象、包装键和值读取及身份；新增原版 typeof／toString／charAt／valueOf 和参数输出，共 52 项字体 Rhino 与 739 项 Java 类输出（各 1 项仍明确为未实现）。原 String.toString 返回自身而非 JS 字符串、无参 valueOf 无匹配，Integer 对象 valueOf 转交真实静态重载；不暴露虚构的 JS 数值方法。包装字符集的 __charset 探测误触未知属性已稳定重现，改用已登记 Charset 的 WeakMap 查找后原用例通过。章节转换的 94 项 Kotlin／14 项 Rhino 和全部 Java char 数字表通过本机；私有 CI 37169967080 对 79f8423 全步骤通过，包含完整生产对象／目录／两章、失败分类和 iPhone，不标记全部兼容完成。

继续 htmlFormat：固定 HtmlFormatter、NetworkUtils 和 AnalyzeUrl.paramPattern 的原源码；该 JsExtensions 签名只调用无 redirectUrl 的 formatKeepImg，不扩张为浏览器渲染。先执行原格式／图片／选项和空白的自产夹具，保留大小写、原正则的首个匹配与 src／data-src 优先级；网络辅助函数只使用经核验的 null base 分支，非空分支不假定已测。实现必须有文本、输出、匹配和截止时间预算，跨阶段正文及 catch 分类与 iPhone 分别验证。繁简转换固定原 quick-transfer-core 0.2.16 及阅读排除词，不能用系统转换表或字面替换冒充原词典。 本轮 htmlFormat 已完成 77 项 Kotlin／11 项 Rhino 冻结及本机原生／实际 JSC 对照，保留原 null-base 图片地址；有界正则进度中止已验证；私有 CI 37184575445 对 3589a74 已通过完整生产两章／分类、实际 WebKit／阅友与 iPhone。

core-19 完整回归暴露人工／自动网页等待的真实竞态：只依赖 semaphore 相对超时，回调超过期限但早于工作线程恢复调度时仍可被接纳。先将等待门固定为创建时的单调绝对截止时间，在完成和 isActive 检查时核验；保留原 20 ms／80 ms 超时输入，增加同步阻塞宿主后迟到回调，验证只完成一次且不写入 Cookie。旧等待器同一输入本机失败、修复后人工／自动等待通过；私有 CI 37157505279 对 896213b 全步骤通过，继续验证码接口。

0.14.0-core-20 宿主范围为 getVerificationCode：核对固定 JsExtensions、SourceVerificationHelp、VerificationCodeActivity／Dialog 及图片下载器，接通按源隔离的图片显示、原样文本返回、刷新、取消和空白输入。使用明确的验证码请求／结果类型，与已有网页共享一次等待、取消和次数／时间预算；图片下载限制 HTTP／HTTPS 或已核验的 data URI、响应大小和解码像素，不读取任意磁盘。源请求选项和 Cookie／动态头须核对实际图片请求器再接入；跨源不转发源凭据。验收覆盖原始文本、两章阅读、取消／超时／迟到回调、坏图片／空输入及设备编译，18 项原文本及本机实际图片／隔离／等待检查通过，完整 JSC／两章和 iPhone 待私有 CI；iOS 27 人工输入单独保留未验证。

core-20 首次 CI 编译与 9 组导入／9 组保存通过，旧密码／宿主回归仍只捕获“未实现 API”，验证码接通后实际抛出缺少界面的 ReaderInteractionError.unavailable。保留原 library／直接调用输入，对该唯一已实现方法明确接受新专用类型并仍要求引擎分类；其他缺口断言不变。取消检查的同步 semaphore 等待移至非 async 帮助函数，消除本轮新增 Swift 6 警告，再完整复验。

core-20 第二次 CI 37160601697 对 c20daf3 在既有 startBrowserAwait 缺少界面的断言失败：测试同时硬编码“网页验证”，生产 unavailable 文案已统一为“人工验证”。保留原请求输入，改为明确核对 unavailable 枚举和 engine 分类，避免本地化文案代替错误语义；检查其他旧文案断言后完整复验，不将此失败计为网站不可用。

core-20 第三次 CI 37161884755 对 73584c5 的全部生产阅读（含验证码 6 组）通过，后续独立 WebKit 编译失败：手工源清单遗漏 ReaderInteraction 新依赖 ReaderVerification。补齐该实际生产文件，不伪造测试类型；其他固定编译清单已核对，现有 iPhone glob 无遗漏，完整网页和设备构建继续复验。

当前宿主分类修正：核对固定 JsEncodeUtils／JsExtensions 的实际方法名，移除 rsaEncode／rsaDecode／aesEncode／aesDecode／desEncode／desDecode 这 6 个非原接口的“已知未实现”占位。未定义调用保留待确认，书源库自行定义的同名函数正常执行；真实缺失宿主仍明确分类为兼容边界。回归覆盖静态提示、生产失败分类、同名库函数和旧报告失效，完整回归未通过前保持进行中。

当前签名批次已接入 ECDSA 三种曲线与六种算法，按原 Hutool 实际执行补上 PKCS8／X509、密钥快照／格式／Base64 读取和畸形签名的失败语义。54 项原签名本机验证与 60 项本机签名原版验证通过；生产请求签名贯穿两章阅读及失败分类已加入回归。完整阅读／设备编译仍须独立完成，引擎指纹升至 0.14.0-core-3，使旧报告过期；完整 Java Signature／Cipher、ECIES／DSA／SM 和平台提供器差异没有据此标为完成。

下一连续批次处理实际源包中的 JavaImporter／Packages 路径：先核对原 Rhino 1.8.1 的包／类导入、Java String／有符号字节与 Cipher／SecretKeySpec／IvParameterSpec，以及 Android／Java Base64。使用固定 JVM／Android 参考源码的自产成功／失败用例，再将有界系统密码模块接入该路径；未知类和文件／进程／反射仍明确拒绝，不用空返回冒充支持。类作用域不得覆盖全局 JS String，导入顺序、with 作用域、构造函数、编码、分段 Cipher 与失效初始化须分别验证。整条搜索至两章正文进入生产回归；独立 JSC 桥、本机／JVM、完整阅读、设备编译和真机分别记录。此清单不能据此勾选任意 Java／Android 已兼容。

该路径继续覆盖源包实际出现的 DES／DESede KeySpec 与密钥工厂、MessageDigest 和 Mac 的二进制／分段输入；未知算法和参数类型仍保留兼容证据。参考测试必须使用真实 Rhino 标准作用域、固定 AOSP Base64 源码与原 JDK 密码类，不运行下载书源中的不可信脚本。普通数据／密码异常可由规则 try/catch 处理，宿主缺口和资源预算不能被吞掉；初始化失败和非法密钥不得复用上一把密钥。新原始输出与生产桥输出逐项比较。

已测类桥同步后继续处理实际源包出现的 Signature／KeyFactory／PKCS8EncodedKeySpec／X509EncodedKeySpec：密钥导入需验证算法和 DER、读取快照；签名对象按 initSign／initVerify／update／sign／verify 的状态机执行，不以随机默认密钥替代未初始化错误。固定原版密钥／签名交叉验证，覆盖未初始化、错误类型／DER、分段、重复签名／验签及输出缓冲区；未知 Provider／参数／算法保留具体边界。原 Hutool 工厂仍保留既有随机生成密钥行为，Java 类工厂不能因此生成多余密钥。完整生产与设备验收仍单独记录。

2026-10-03 的完整生产回归暴露 Java 调用边界错误被 JS catch 吞掉的差异。修复范围限定为新 Java 密码／类型 RPC：普通密码／Base64 异常仍允许书源处理，明确未实现能力和调用／数据预算则保留首个原生错误，并在库、主脚本及返回值转换后核对。覆盖直接调用、catch、库捕获及 toJSON 捕获，不改变既有人工浏览器取消处理；相同生产回归与 iPhone 构建复验后才记录完成。

后续对象批次对照固定 Hutool Sign 字节码及实际执行，补齐 getSignature／setSignature 与现有 Java Signature 的互操作：读取返回稳定的同一对象，替换后旧对象保持独立，Hutool sign／verify 重新初始化被选中的签名器并共享其最终状态；Hutool 密钥快照能传给 Java initSign／initVerify／KeyFactory。验证替换算法、两个工厂共用签名器、失败后的状态、快照及对象／调用预算，不以仅返回元数据冒充完整签名器。未知参数／证书／流仍保留具体边界，生产两章动态头进入回归。

下一字符集批次先补齐 Java Charset／StandardCharsets 的六种标准字符集与 forName／isSupported／默认值／元数据，接通 String 和 Sign 的 Charset 重载。先把 ReaderRequest 的纯字符编码方法无行为变化地拆出供生产和本机检查共同调用，消除旧 UTF-8／ASCII 脚手架的覆盖限制。固定 JVM 输出覆盖别名、空输入、Unicode、BOM、范围、坏字节和非法参数；只有与原输出一致的重载才能记入当前范围，其他 Java 字符集、encoder／decoder 和流保持明确边界。生产动态头使用 Charset 签名贯穿两章，必要回归和 iPhone 编译分别验收。

后续提取批次继续核对 AnalyzeRule.replaceRegex：第四段应在完整文本找到首匹配，再对提取子串重新执行 replaceFirst；上下文 lookaround 不能沿用原文捕获直接替换。模板按 Java 的数值／命名捕获和反斜线语义执行；原模板异常或确认为 Java 无效的模式使用原字面回退，未知 Java／ICU 语法差异明确报告兼容边界，不擅自当作无效模式。原 Java Pattern／Matcher 输出先固定，覆盖非法模板、空匹配、上下文、字面回退及输出／时间限制；再接入生产两章替换和 iPhone 验证。

后续加密对象批次核对 Hutool SymmetricCrypto：getCipher 返回稳定的实际 Java Cipher，与外层每次 encrypt／decrypt 的重新初始化、setMode／update 共享消息状态；setParams／IvParameterSpec／GCMParameterSpec 只更新下一次初始化参数，不能假装改变当前 Cipher。接入 CipherMode 枚举、SecretKey 读取身份／快照与 Charset 重载，ZeroPadding 在外层处理而底层 Cipher 使用 NoPadding。先执行固定原 Rhino／Hutool／JDK 的自产状态夹具，再验证生产两章和错误／预算分类；SunJCE 对完整 transformation 密钥名的已知差异单列，init 更换算法／密钥、随机源和流重载继续单独实施，不以元数据外壳声称完成。

下一对象批次继续 init(String, SecretKey)：原调用替换 CipherWrapper、清除参数，原来保存的 Cipher 保留自己的状态；getSecretKey 返回传入的同一对象，null／短密钥允许保存但实际密码初始化会失败，不能提前假装成功或复用旧密钥。原 isZeroPadding 在后续普通 init 中不会清除，按固定字节码和实际输出保留这一历史行为。验证旧对象、新参数／密钥身份、坏类型／空算法、失效后的状态、对象预算和生产两章；未支持算法仍为明确引擎边界，不靠回退旧对象恢复成功。

继续接入 Cipher.getParameters 与 AlgorithmParameters 的 AES／DES／DESede／Blowfish／GCM：固定原 JDK 的算法名、单次初始化、IV／GCM 参数、ASN.1／RAW 编码、读取快照、非法编码／重载及 Cipher.init 互操作。getParameters 每次返回独立快照，后续 Cipher 初始化不能改写旧参数；对象与编码操作纳入原生预算。先生成原输出，再接入生产两章从实际 Cipher 读取／重用参数；Provider／反射及未测编码明确保留边界，JDK 的提供器行为不充当 Android 全量证明。

下一批接通 Cipher.update／doFinal 的 byte[] 输出缓冲区重载，按固定 JDK 实际执行约束写入长度、默认／显式偏移、输入输出同一数组、容量不足的重试与消息状态。生产两章解密使用真实目标数组，原生先检查所需容量再执行，不允许失败后偷偷消耗输入或覆盖范围外字节；数据／范围错误保持可捕获普通异常，ByteBuffer 与未支持模式保持明确边界。新增输出缓冲区纳入已有 byte[] 与累计消息预算；原期望固定后才实现。

下一签名批次接通 MD5withRSA：依据 PKCS#1 DigestInfo 编码，将系统已有 MD5 摘要和 RSA type-1 签名原语组合，不将 MD5 摘要字节直接当作 NONEwithRSA 输入。固定原 Rhino／Hutool／JDK 的确定性签名字节、空／Unicode／Charset、分段与共享对象、跨算法／坏签名及状态对照，生产两章请求头使用该真实签名并独立验签。既有 NONEwithRSA 空输入保护和 SHA／ECDSA 行为保持，错误来源与预算不能弱化为成功。

core-13 完整回归暴露 JS 侧 byte[] 限制走 __unsupported 后可被 catch 吞掉，本机桥却保留该边界，导致检查差异。修复既有明确未实现／超限宿主的首个错误保留，库、主脚本和返回值转换后都不能恢复成功；普通密码／数据异常和人工网页取消保持原可捕获行为。回归使用原失败预算用例，并追加 catch 未知 Java 类／Provider、库捕获、toJSON 捕获和完整检测正文阶段，不能通过删断言或缩小测试输入恢复通过。

进一步复用 ReaderFailure 的 engine 分类统一保留已知宿主执行边界，避免 JS 类型、变量／缓存预算与密码 RPC 采取不同处理；新增 513 次变量读取的库捕获检查。配置／数据／网络等普通错误及网页取消分类不因此改成引擎失败。

下一批继续 Cipher.WRAP_MODE／UNWRAP_MODE 与 wrap／unwrap：使用已支持对称密码封装真实 Key 编码，解封为已登记 SecretKey／RSA／EC 公私钥，而非返回普通元数据。分别验证模式限制、密钥类型／格式／编码快照、同对象重复操作、GCM nonce、非法数据／类型与参数互操作；更新 Hutool CipherMode.wrap／unwrap 共享状态，不能让 wrap 模式继续执行 update／doFinal。先固定原 JDK 输出，再接入生产正文解封密钥与两章解密；其他密钥工厂／RSA Cipher／提供器／随机源继续单独验收。

下一类密码批次接通 Java Cipher 的 RSA PKCS1／NoPadding／OAEP SHA1：复用已有系统 RSA 模块，但按 JCE 单块、update 缓冲、getBlockSize／getOutputSize、短输出不消耗状态与 doFinal 重置语义执行，不套用 Hutool 多块规则。已登记 RSA 公私钥通过同一 Key 桥传入，明确模式／参数／方向限制，wrap／unwrap 复用已测密钥重建。先固定原 Rhino／JDK 的成功、空输入、越界、分段／短容量、坏密钥与失败后重试输出，再验证原 RSA 封装 AES 密钥贯穿两章正文；OAEP 参数／MGF 扩展及提供器仍需独立对照，不能返回空参数冒充实现。

该批原版坏填充测试发现 macOS Security 的 PKCS1 私钥解密对无效输入返回替代字节而不报错；临时原生探针已核对结果与错误值，原 JDK 同输入抛 BadPadding。按原语义使用系统原始 RSA 恢复编码块，再严格检查 PKCS1 type-1／type-2 格式与最短填充；共同 RSA 模块的成功和多块输入保留，失败数据不得变成随机正文。追加确定坏编码块与失败后重试，保留原对照期望，不根据本机结果修改断言。

继续 OAEPParameterSpec／MGF1ParameterSpec／PSource.PSpecified 与 OAEP AlgorithmParameters：原参数 getter、默认对象、标签快照、ASN.1 编码／解码和 Cipher.init 互操作先固定参考。Cipher 读取返回真实参数快照，使用已支持摘要与系统原始 RSA 接通摘要／MGF1 分别指定及标签，不能将 SunJCE 的 MGF1 SHA1 默认误当作 transformation 摘要。用原 JDK 密文、原版反向解密、坏格式／标签／方向与生产两章密钥解封验证；未实现摘要／Provider／流仍保留明确边界，全部 Android 与真机结果不混用。

0.14.0-core-17 已接通参数桥与六种已有摘要的 OAEP／独立 MGF1／标签运算；72 项新增原 RSA 输出和 35 项参数输出固定后复验，本机 637 项 Java 类、99 项参数、旧 Cipher／签名对照通过，六种原生生成密文由原 JDK 反向解密。原默认／自定义 OAEP 封装密钥贯穿两章与坏标签待确认／缺失摘要兼容失败、完整生产及 iPhone 构建通过私有 37144160970；此批能力已验证，全部平台与真机仍未完成。此批没有扩大 Hutool 的非对称 transformation 或随机源／流支持范围。

0.14.0-core-18 补 concurrentRate：固定原 ConcurrentRateLimiter blob d36144e020a07c5c6fc87cda5dac9c45a58abace，单值是串行访问与毫秒间隔，次数／毫秒使用原固定窗口计数；不把候选项目的并发上限解释当作原阅读规则。原 Kotlin 实现仅替换七个时钟读取，47 组／328 个自产动作输出先固定并复验，生产原生状态与取消／预算通过本机检查。已接入全阅读阶段、脚本网络、自动 WebView 及 loginCheckJs 重取；令牌在实际响应结束后、登录脚本执行前释放，POST 网页不重复入场。共享源状态有明确容量、等待和取消边界，不吞掉执行超限或把等待判为网站失效。Kotlin 编译依赖仅用于开发参考，源码和全部制品校验通过，不进入 iOS 运行链。私有 CI 37151222600 对 00c737a 通过完整生产两章、并行同源／跨源隔离、失败后释放、取消、实际 WebKit、真实阅友及 iPhone 构建。非字符串字段继续下一检查点，不以 Foundation 转字符串冒充原输出。

0.14.0-core-19 核对非字符串频率字段：固定原 Gson 2.13.2 的 String 字段适配器，先运行 null、布尔、整数字面量、浮点／指数、负零与对象／数组的自产输入。Foundation 的 1000.0／1e3 被转成 1000 已实际复现，不能把该转换接入限流。对照确认后，仅为 concurrentRate 保留必要原始数值字面量与源宿主字符串类型，覆盖导入、去重、编码、保存／重启和静态／运行失败分类；原规则和其他字段不改写，不把保存成功当作请求完成。原字段字符串路径及 328 动作保持回归，变更进入完整阅读与设备构建。原 JSON 片段保留字段、数字和脚本文本，保存只压紧字符串外空白，不改规则；编码先规范到 UTF-8 再验证整体 JSON，修复本机 UTF-32 BOM 误判。扩展原对照含重复对象键、不同 Unicode 规范形式及 1e400／1e-400；只在整文档重新验证和数值严格匹配 JSON 文法后，为超出 Foundation 表示范围的频率数字创建原适配器字符串视图，保留原序列化内容。34 项原适配器输出及本机导入／328 动作检查已复验；私有 CI 37157505279 对 896213b 通过 69 组完整阅读、保存回读、实际脚本头／浮点两章、WebKit、真实阅友与 iPhone 构建。

当前优先级改为此前持续缺失的宿主功能，不再以“已识别缺口”代替实现：

1. 对照固定 `SymmetricCryptoAndroid`、`JsEncodeUtils` 及 Hutool 5.8.22 的对象签名和密钥／IV／填充／编码语义，接入系统加密实现与原 AES／DES／DESede 别名；密文损坏保持原因待确认，未知算法明确报告兼容边界。自产向量用原 JVM 执行器核验，测试进入实际 JS 和完整阅读链路。
2. 对照 `BackstageWebView.onLoadResource` 的整串资源 URL 匹配，实现 `webViewGetSource` 与正文 `sourceRegex`，复用独立 Cookie、取消和总预算。WebKit 没有 Android 的通用请求拦截回调，逐项验证可观察的实际网络资源；不把 DOM 上存在但未请求的地址冒充捕获结果，不隐藏不可观察的资源类型。
3. 对照 `RowUi`／`SourceLoginDialog`，接入 text／password／button 和默认登录动作；输入以原名称映射到私有登录信息，按钮脚本的 `result` 是当前表单。`loginCheckJs` 在每个正式阅读响应后执行，保留响应对象和重取操作，异常携带具体字段。验证错误输入、账号隔离、取消及完整两章检测；用户账号和 iOS 27 真机验收单列。
4. 任意 Java／Android 类型无法通过一组 JavaScriptCore 同名函数等价执行；按实际类和签名补桥接，不提供空返回的占位对象。平台差异及未验证项保持具体清单。

本轮按用户“全部兼容并明确失败原因”的授权，优先补上可运行的参考实现对照，而非继续仅按方法名或单个截图修补：

1. 固定 Jayway JSONPath 2.10.0 及依赖，用原解析器生成自产数据的成功／空值／失败结果；参考执行器仅为开发测试，不进入 iOS 运行链。核对实际语法，原解析器也不支持的输入应归为规则问题，而不是虚构 iOS 缺口。
2. 根据实际输出补齐 JSONPath 函数、递归属性／索引、过滤中的路径与函数；解析和执行递归必须共享有界预算。继续按 AnalyzeByJSonPath 的转换规则比较字符串／字符串列表，保留 null、嵌套 JSON、集合类型及交错长度，不使用 JS 返回值转换替代。新增测试直接比较参考结果，覆盖未知函数、合法空值、类型差异和嵌套／资源边界。
3. 顺序补齐已核验宿主的工具／对象／请求与登录字段，并保留具体未实现项；完成一项才移除对应兼容提示。每批必要回归、真实样本及设备构建通过后记录，不把包交付等同于全部任务完成。
4. “网站本次失败”与“书源失效”分别处理：仅靠本引擎报错、HTTP 状态或静态无发现无法排除请求构造与平台差异；未取得同规则／同输入对照证据时维持待确认。未知动态 Java／Android 调用、账号／验证码及真机依赖保持明确状态，不能伪造二元判定。

验收对象为固定版本的字段／语法／宿主清单和相同输入的实际输出。开发继续覆盖全部已知清单；Android 应用级行为、网页资源嗅探和 iOS 27 真机验证仍单独验收，不以单一 Java 解析器对照替代它们。

先处理前三项中已能从固定源码确定语义的核心阅读差异，并集中执行一次完整回归与设备构建。新增逻辑覆盖成功、合法空值、异常、取消、循环和资源上限；目录标题不当作正文抽查，VIP 标记不擅自购买或解锁内容。格式／更新脚本异常保留具体字段，不静默标成整源失效。

目录规则的 `-`／`+` 作用于全部分页汇总，去重保留原实现规定的条目；多链接分页按原顺序汇总并避免递归放大。正文分页不得进入下一章，替换作用于合并后的全文。常用可实现语法补齐后才移除静态缺口提示；未知扩展维持可观察的兼容边界。

原实现依赖 Android、Rhino、JsoupXpath、Java 加密／文件／字体宿主，不能用同名的空实现冒充。只能通过真实平台行为或差分证明的内容保持未验证；需要用户真机／账号操作时说明具体依赖，并继续其他独立工作。

实现和验证证据以 [ROADMAP.md](../ROADMAP.md) 为准；交付前检查代码与文档一致、受影响检查通过、无新增编译警告，不将中间包作为完整任务完成。

## 已验证批次与剩余工作

本轮 String 源码核对发现固定 AOSP 与 JDK 的实际差异：Android 的 CharSequence replace 使用 StringBuilder，即使相同单字符替换也不复用原对象；不能把 812 项桌面通过当作 Android 已一致。新增固定 AOSP 原文件校验与开发参考，只替换 Rhino 中实际 String 的 replace 方法分派，执行原 CharSequence 方法体，保留真实 String 构造／原 Rhino 转换／其他方法。原存储与 char 替换绑定开发 JDK，ART 原生身份继续单列；保留桌面期望并追加 Android 对照，生产按已确定 Android 输出实现。

0.9.0 完成上述核心目录／正文汇总、正则捕获、默认索引、末端属性映射、URL 连续脚本、connect/head、Cookie 开关和验证后重取。最终 45 组完整阅读、真实阅友及设备构建通过；核验包已由微信接口接受，客户端收件与真机未验证。详细证据见 ROADMAP.md，不以此勾选整个兼容任务完成。

0.10.0 已接入源／书籍／章节持久变量、分类型缓存、登录请求头与私有登录信息、显式 login 函数、字节解码和私有日志，范围与差异见 [脚本状态与登录宿主](script-state.md)。50 组完整阅读、真实阅友及 iPhone 构建通过，真机仍未验证；不交付中间包，继续独立模块。

0.11.0 接入 URL 自动网页请求与网页／跳转宿主，按 [自动网页验收范围](automatic-webview.md) 验证 GET／POST、正文默认脚本、取消、超时与 Cookie；完整资源嗅探未实现，iOS 真机网页行为仍待确认。

0.12.0 继续对照固定 JsEncodeUtils.kt（Git blob bdba435f7a5722c424884d06ebe3b2e7ee9cd704）补齐 digestHex／digestBase64Str／HMacHex／HMacBase64 的字符串签名，支持系统已有的 MD5、SHA1、SHA224、SHA256、SHA384、SHA512；未知算法是明确兼容边界，空 HMAC 密钥和签名错误不伪装成功。核对全部原加密方法名，尚未实现的对象和变体在实际调用时报告宿主缺口，未知拼写仍为待确认 JS 错误。验证标准为 RFC／独立向量、继承 source 方法、动态签名头贯穿完整阅读、失败分类及设备构建，不以接口清单充当功能实现。

0.12.0 的 57 组完整阅读、真实阅友及设备构建已通过，新设备警告消除，安装包核验完成；未发送中间包，由最终 0.12.1 包替代交付。真实站点仍只验证所列样本；Android 全量差分、自动 WebKit 真机与全部平台宿主不据此标成完成。

0.12.1 进一步修复编码数据的误归因，生产检测覆盖损坏正文、失败阶段与原因待确认，不能无证据归为规则配置或网站失效。最终 57 组完整阅读、真实阅友及设备构建通过，核验包取代此前未发送的中间包；本人发送“发包”刷新接收上下文后，微信接口已接受附件，客户端收件、签名安装与真机未验证。

0.13.0 已实际执行固定原 JVM 解析器，178 项自产输入的原值、字符串／列表转换通过本机及生产规则链对照。进一步核对 DEFAULT_ORDERED 提供器及实际字节码，保留键插入顺序、JSONArray／Map／集合／null 文本；getList 不将标量或 Map 当作列表，getObject 初始化保留整个非确定结果，交错按首个非空列表长度。原版中合法的空值与错误分开记录，未知函数不被伪装成当前引擎缺口。私有 CI 36895521893 通过 59 组完整阅读、真实阅友及设备构建；程序生成对象、完整宽松参数、Java 浮点／正则及平台宿主仍须继续差分。

连续复验已定位 UTF-16BE 的原生结果正确、纯 JS 返回丢失 BOM，本机重现 Foundation 的 JSONSerialization／JSONDecoder 连转义字符也丢失。返回值使用预先捕获的 JSC JSON 序列化／解析函数，经 8 MiB、512 层和百万节点限制后转换为普通数据；保留对象键与嵌套字符串，不能用删去字符或弱化断言规避。另集中核对 JsExtensions／EncoderUtils 的常用工具签名：encodeURI 为 URLEncoder 表单编码、timeFormatUTC 的 SimpleTimeZone 偏移是毫秒，Base64 数值标志与字符集重载不得忽略。使用自产已知向量、分段证据、无效参数和完整阅读流程验证，不用宿主名称存在充当等价证明。

其余原 source/book/chapter 类型、共享 Rhino 作用域、完整宿主类型、Worker 等资源观察、Android UI／完整响应对象和原解析器扩展仍须处理；自动 WebView、配置表单和常用响应检查已接入，具体差异见各模块文档。不能用同名空方法或静态无发现抵消缺口。全量 Android 差分、全部网站实测以及涉及用户账号／验证码的真机结果仍未取得。已授权的常规开发和检查继续适用；需要实际本人操作的检查单独说明依赖。

## 变量与缓存实施验收

先核对固定 BaseSource、BaseBook、BookChapter、RuleDataInterface、CacheManager，再实现源自定义字符串、源键值、书籍／章节键值与 null 删除。普通变量与宿主方法使用同一作用域；持久化仅在应用私有目录，测试注入任务临时文件，损坏或写入失败不得悄悄退回空状态。缓存保留字符串／数值／字节／内存和文件缓存区别，限制容量、TTL 和输出；不暴露任意磁盘路径。

验证跨阶段、跨阅读器、重启、源／书籍／章节隔离、删除返回值、合法空值、过期、数值转换、字节往返、损坏文件和写入失败。原缓存的内存过期行为、Java 对象及大值后端差异必须如实声明。调试输出保存在有界会话内，不输出脚本凭据到公共日志；log 返回原值。通过完整阅读与设备构建后才移除对应已知缺口，继续独立模块。

0.14.0 已接入系统对称／RSA／签名对象、原旧接口、资源 URL 捕获与配置登录 UI／响应检查，以及登录／请求头 Map 方法；详见 crypto-hosts.md、automatic-webview.md、script-state.md。私有 CI 36915509924 对 3b428b0 通过 63 组完整阅读、180 项 Hutool 密码向量与 RSA、178 项 JSONPath 对照、实际 macOS WebKit 回环、真实阅友及 iPhone 构建，无新增编译警告。最终 IPA 已核验。任意 Java 类型／完整对象、Worker 和账号／真机依赖保留具体边界，不能勾选全部兼容完成。

core-23 首次完整 CI 37183575465 的新增未配对章节字符参考用例暴露测试错误类型不一致：独立 JSC 桥抛 ReaderError.unsupported，完整 ScriptRuntime 抛 ScriptError.unsupported。保留原 code／expected，完整检查按生产 ReaderFailure.engine 严格核对，独立检查继续原类型；不弱化错误分类或预算。本机复验通过，HTML 全阅读及 iPhone 待复验。

下一检查点 s2t／t2s：官方原依赖 0.2.16 标签固定 8ec3ef70b10039222602e5ca6412c6cae0beb291，Maven 原 JAR／源码与该提交逐行一致，仅换行编码不同。核验 POM 声明 Apache-2.0；官方最近提交为 2026-03-03，仍有未关闭转换问题，不能改用更新表而偏离阅读。现有 Foundation／系统转换无法复现词语最长匹配、补充平面字符和阅读排除词；计划只复用两份有明确声明的原数据，生产移植有界 UTF-16 字符表／Trie，不引入 JVM 或第三方运行库。新增 Vendor/ChineseTransfer 仅存固定原词典、许可证和来源锁，禁止改写词典；资源复制进入现有本机检查和应用构建脚本，不改 CI 配置。先用原 Kotlin＋实际 JAR／Rhino 冻结词语、最长匹配、排除词和类型输出，以及全部词典键的转换摘要；原生逐项对比，再验证请求头／书名／两章及 catch 分类，资源缺失、超限、未配对字符明确为引擎边界。

core-23 复验私有 CI 37184575445 对 3589a74 全步骤通过，原 HTML 和新增章节字符输入进入完整生产两章／错误分类，实际 WebKit／阅友和 iPhone 构建通过，原数据及预算保持不变。系统 Git 连续 TLS 断连造成一次旧提交运行 37184230117，未当作修正复验；改用已安装 Git 2.54 正常推送并核对精确新提交后才认定通过。繁简原 482／22 和全部 62804 词典键输出及本机资源／JSC 通过，完整生产和设备资源打包待后续 CI。

后续 toURL 检查点：固定 JsURL.kt 和 JsExtensions 的一／二参数重载，并核对固定 JDK URL／URLDecoder 输入；先冻结域名大小写、端口／IPv6、相对路径、查询重复键、空值／无等号、UTF-8 百分号与 Rhino 属性／Map 类型。原 searchParams 只解码值，不解码键；URL 解析不是网络请求，不继承源凭据。实现前保留原异常、返回对象与未知重载边界，不用 Foundation URL 的默认编码与规范化代替原输出。JDK 参考不冒充全部 Android 协议处理器；生产阅读、catch 和 iPhone 分开验收。

core-24 首次完整 CI 37185705435 对 24a9fe4 暴露新增完整阅读夹具的手写书名预期错误：原冻结 chinese-t2s-2／82 已确认阅读排除「規則」，「龍門規則」的输出应为「龙门規則」。源响应与原规则、全部冻结输出和产品实现保留，只修正该书名预期及同一本书的检测关键词；章节／正文和缺口断言不变，继续完整设备复验。

core-24 复验私有 CI 37187095033 对 610b61a 全步骤通过，原繁简全部输出、生产保留词书名／两章及 catch 分类、实际 WebKit／阅友、iPhone 资源构建保持一致，不交付 IPA。toURL 原字段 61 项／最初 16 项 Rhino 先固定后实现，追加 getter／真实 gap／Map 空值与身份／BOM 后共 22 项；BOM 原用例实际复现 JSON 参数解析删除前缀使非法 URL 被接受，改为原始 String 参数桥，原输入不变。已测四种协议与 String Map 进入生产夹具，平台协议／完整 Map 和反射继续原边界，不据此标记整体兼容完成。

继续 URL 边界检查：先冻结固定原 JsURL／JDK 的 IPv6 字面量、IPv4 尾段、zone、无效组和 mailto／jar 地址及相对上下文，再运行现有原生实现重现差异。Darwin inet_pton 不是原 URL 处理器，原版接受而本机拒绝的输入必须修复，不能归为书源格式错误。只移植已取得输出的纯解析行为，不访问文件、邮箱、归档或网络；JDK 特有 jrt 及 Android 协议处理器继续单列。新增支持须覆盖 Java String／Map 返回、普通原异常、catch 保留、资源上限及生产两章；未执行的设备检查保持待验证。

2026-10-04 的既有私有构建 37210374519 对 98b050d 未启动任何步骤，官方注释为账号付款／支出限制，不能当作测试失败或通过。不修改账单和 CI；继续本机检查，并尝试任务临时副本仅适配 Swift 5.7 不认识的 SwiftSoup 编译声明与标准库 API 旧名称，不改 Vendor 原文件和算法。已核对 [Swift 5.9 原标准库](https://raw.githubusercontent.com/swiftlang/swift/swift-5.9-RELEASE/stdlib/public/core/UnsafePointer.swift) 的 assign(from:count:) 是 update(from:count:) 的重命名转发；本机 5.7 接口使用相同重叠拷贝 builtin。该临时运行只提供当前 Mac 的补充证据，不能代替现代工具链原文件检查、iPhone 构建和真机；遇到行为改写需求即停止这条适配路径。

新增 Android URL 参考：已下载固定 AOSP android-16.0.0_r1 的 URL、URLStreamHandler 和 IPAddressUtil 原文件，发现普通域名端口必须以 ASCII 数字开头、IPv6 使用 Character.digit、内置协议不含 mailto／jrt。先建立独立开发参考，完整保留构造／解析方法；仅移动到测试包命名空间、连接类做禁止 I/O 的绑定、元数据使用桩。分别冻结 androidExpected 与既有桌面 expected，不能覆盖原 JDK 输出或宣称运行了 Android 应用。查明内置 file／ftp／jar 处理器后再接入相同输入，生产按已确定 Android 语义修正；实际 Android Character／URLDecoder／自定义处理器仍明确记录测试绑定和未验证范围。

151 个字段／33 个 Rhino 输入的独立 AOSP 构造与解析先冻结，确认 29／2 个桌面差异；当前原生在第一项路径差异稳定失败，按 Android 对齐全部路径清理、query-only、空 authority、端口／Unicode IPv6 和嵌套 jar。HTTP／HTTPS 的固定原 OkHttp 类已核验无 parseURL 覆盖，参考绑定保留原 getDefaultPort，禁止 I/O。继续冻结分隔符后组合字符、原查询键 Unicode 规范形式及非 ASCII 协议输入；URL 是 UTF-16 语法，不能用 Swift Character 索引吞掉组合字符。参考参数比较用原 JSC 提取键值数组，避免测试本身被 Swift 字典的规范等价合并。

core-26 本机 2026-10-05 00:14 已按冻结 AOSP 输出通过 185／38 个输入，原桌面输出不变；42／4 项差异已按 Android 修正。已稳定复现并修正 Foundation 默认组合字符搜索造成的路径／& 分隔问题，UTF-16 键数组对照保留规范形式差异。当前 Mac 临时依赖副本仅适配编译声明、等价 API 旧名称与 switch 明确返回语法，生产 URL／繁简／章节／HTML 的 16 组检查及导入／保存通过，原 Vendor 文件与算法未修改。完整主入口受 macOS 13 的 XPath 执行要求限制，云端构建受账单门禁阻止；未弱化运行时限制，现代原依赖／WebKit／iPhone 继续待验证，不交付中间 IPA。

下一批 Java String：先追加实际 Rhino／JDK 的 trim、hashCode、indexOf／lastIndexOf 字符与字符串重载、substring／subSequence、literal replace 和 null／边界／身份输出，再补已确认缺失的方法及现有 int 转换差异。不用 JS 正则替代 Java Pattern，不扩展未知 locale／反射。UTF-16 索引和 Java 返回 String 保留，新的文本／输出限制被 catch 后仍应作为引擎边界；普通参数异常仍可恢复。原期望冻结后进入实际 JSC 和生产动态头／书籍身份／两章，沿用本机受限编译证据与待完成的正式设备检查分离。

core-27 本机 2026-10-05 01:17 已按桌面和固定 AOSP 的 822 项原输出通过实际 JSC／生产对象；原 Integer 包装对象查找实际选择 String，已按冻结输出修正，不再误作 int code point。19 组目标生产检查及 6 组 OAEP 反向核验通过，String 的动态头／书籍地址／目录／字面量正文、身份两章及超限／未知方法 catch 分类均已进入正式主入口。保留 2 项桌面与 Android 替换身份差异；仅原方法体参考与当前 Mac 临时等价编译副本，完整现代原依赖／WebKit／iPhone／ART／真机继续，不交付 IPA。

下一批 String 字符边界：先用原 Rhino／JDK 冻结 codePointAt／Before／Count、offsetByCodePoints 和 UTF-16 compareTo 的参数转换、代理对、未配对字符、负偏移及越界输出，再实现确认缺失的方法。基于原 UTF-16 数值规则，不套用 Swift Character／Unicode 规范等价，不提前引入正则或 Locale；方法扫描复用 String 工作预算，普通原异常与超限继续分别检测。输入先固定后进入实际 JSC 与生产动态头／书籍／两章，Android ART 和正式设备保持独立验证。

core-28 本机 2026-10-05 01:52 已按 878 项原输出通过实际 JSC 与生产对象；新增 56 项先固定后实现，表情前缀地址与负向正文截取贯穿真实请求及身份两章，普通越界／类型错误仍可恢复，字符扫描超限保持引擎证据。当前 Mac 的 19 组目标检查通过，原依赖与完整现代／设备检查继续独立待验证，未交付 IPA。

下一批 String 大小写与区域比较：现有 equalsIgnoreCase 使用 JS 全字符串小写，不能处理原 Java 的土耳其字母／末尾 Sigma 等简单字符映射，且固定 AOSP 按 char 比较补充平面，与桌面 JDK 不同。先冻结原输出并复现，再核对固定 Android ICU 的 Unicode 简单大小写数据及许可／来源；系统全字符串大小写可能展开字符且随系统版本变化，不能代替固定 Character 方法。数据若确需进入运行链，仅保留来源校验、许可和确定性必要映射，不引入 VM 或新的网络运行依赖。AOSP 原 equalsIgnoreCase／compareToIgnoreCase／regionMatches 方法体与原 Rhino 重载分别对照，普通输入失败／超限／未知静态方法进入生产两章分类；不能把 JDK／数据参考当作 ART 验收。

core-29 本机 2026-10-05 02:52 已稳定复现并修正 dotted I 比较；52 项原方法／Rhino 参数和全部 BMP upper／lower 与固定 ICU4J 一致，保留 3 项 Android／桌面差异。878 项既有类及当前 Mac 生产 21 组目标检查通过，新增方法贯穿头／正文／身份两章与失败分类。扩大签名检查时，当前沙箱阻止系统 RSA 密钥生成报 -50，上一版与单独系统调用同样失败，工具授权运行后 88／52／99 项原对象及生产均通过，不修改产品或预期。完整现代原依赖／WebKit／iPhone／ART／真机继续，未交付 IPA。

下一批 String 空白与重复：固定同一 AOSP String／StringUTF16／Character 原源码，先核验原 Character 全码点输出及非 BMP ICU 绑定，再冻结 strip／stripLeading／stripTrailing／isBlank／repeat 的 Rhino 参数、引用身份、NBSP／BOM／控制字符／代理对及普通异常。Java 空白不等于 JS trim，repeat 分配前须检查输出及累计文本／工作预算；负数／非法重载保持普通异常，超限被 catch 后保留引擎证据。原输入先失败再实现，生产动态头／正文／身份两章及现代设备分别验收；String 原生存储／doRepeat 的 JDK 测试绑定不冒充 ART。

core-30 本机 2026-10-05 08:55 已通过 81 项原 AOSP 方法／真实 Rhino 和全部 Unicode 码点，保留 U+180E／空 String 身份的 3 项桌面差异；原生 isWhitespaceImpl 的 u_isWhitespace 绑定已按固定源码核验。缺失 isBlank 在正确初始化的旧生产桥先复现，再按原输出接通五方法；输出数值 code unit 保留未配对字符。当前 Mac 生产 22 组目标检查及既有类、大小写、签名／Cipher／参数通过；新增测试头转义错误已修正，不改产品或原期望。审批服务临时额度失败未执行命令，恢复时间后重新申请并完成原回归；完整现代原依赖／WebKit／iPhone／ART／真机未完成，不发 IPA。

2026-10-05 09:08 当前 ReaderProbe 用相同本机临时等价依赖编译后，指定真实阅友样本完成 5 本搜索、书籍身份、779 章目录及 3299／2295 字符两章不同正文；生产报告实际为 samplePassed。2595 条源的其他结果仅静态分析，未访问／认证为可读。私有 CI 37249784988 对 9be30ff 未启动任何步骤，原现代依赖、实际 WebKit、iPhone／ART／真机仍待验收；不修改账单或交付中间包。

下一批 String 数组互操作：现有 getBytes 忽略额外参数，且没有 getChars／toCharArray／char[] 构造，先按固定 AOSP 方法及实际 Rhino NativeJavaArray 冻结重载、临时 JS 数组转换、写入、null、范围、UTF-16／低八位输出和引用身份。typed char[] 与 byte[] 必须分开，不把原版不明确的 JS 数组强行选成字节；普通参数异常可恢复，未知类型／接口与分配前资源预算仍保留兼容证据。新增逻辑仅限字符串和数组互操作，不开放反射／文件／进程；原输出先冻结再实现，独立 JSC、生产请求头／书籍身份／两章及 catch 分类分别验收。实际 Android／现代原依赖／设备继续单独记录。

扩大当前 Mac 回归时出现 JS execution terminated，正在使用原输入及实时检查点定位，不提高时间限额或改写夹具以求通过。另已核对 ScriptError.failed 将真实 JSC CPU 截止误归为待确认：改用现有 WebKit SPI 的超时回调记录引擎证据，执行完成时清除回调，避免根据异常文字猜测。保持 0.5 秒 CPU 限额和网络／人工等待语义；覆盖主脚本、库、返回转换、catch、普通同名错误／恢复及后续新 VM。此轮属于既有检测和执行边界修复，独立类桥通过不代替扩大生产／设备检查。

core-31 本机 2026-10-05 16:51 已按 218 项原数组／编码、全部 BMP 及既有对照通过实际 JSC，旧生产桥在 toCharArray 稳定报告缺口，getBytes 额外参数和旧复制行为已按原输出修正。字体 map-7 的约 6.3 万映射在当前 Mac 未优化构建触发 0.5 秒；按产品已有 -O 配置的 98 组扩大生产回归通过，未改字体算法或提高限额。原时间回调、ordinary 同名错误／恢复、库／返回转换和实际两章分类通过；CPU 新夹具初始响应遗漏及模板旧类型断言已修正，原生产输入不变。现代原依赖、有界 XPath 两组、实际 WebKit／iPhone／ART／真机保持独立待验收，不发 IPA。

下一批正则先核对固定 AOSP Pattern／Matcher：String.split 使用 Android fastSplit，Pattern 实际委托 ICU4C；UNICODE_CASE 被忽略，UNICODE_CHARACTER_CLASS 与 CANON_EQ 不支持，不能以桌面 Java Pattern 输出替代全部 Android 行为。固定原方法／来源及实际原生绑定后，再补 String matches／replaceAll／replaceFirst／split 和字符串数组返回类型；原普通异常、Java 替换模板、引用身份、UTF-16 和超限继续分别验证，未知模式不得静默套用 JS 正则。

2026-10-05 17:19 core-31 新编译的生产 ReaderProbe 对指定阅友样本再次完成 5 本搜索、书籍身份、779 章目录及 3299／2295 字符两章，报告 samplePassed。私有 CI 37288443714 对 f56d070 没有启动任何步骤，官方注释仍为账单／消费上限拒绝；不修改账单，现代构建继续未验证。

本轮先实施原 Android fastSplit 的确定性路径及真实 Rhino String[]：冻结单字非元字符／转义元字符、limit、空／尾空项、UTF-16、返回成员与可变数组的原输出；固定 Pattern 源码与完整 fastSplit 方法，JDK 仅绑定 String 存储／substring 和 Character.isSurrogate。范围内输入先在旧生产桥复现，再接入原生 JSC／动态头／身份两章。复杂正则暂保留明确引擎证据，不能由 JS split 猜测；返回数组分配前检查单次／累计容量、读写的字符串对象／扫描预算，普通坏参数和缺失成员仍可恢复。完整 ICU Pattern／Matcher 是后续同一任务，不将 fastSplit 当作正则整体完成。

core-32 本机 2026-10-05 17:56 已按 154 项实际原方法／Rhino 输出通过独立生产桥及 ScriptRuntime，保留共享空数组和空 String 身份的 2 项桌面差异。旧桥先稳定报 String.split 缺口；新 UTF-16 对照采用 JSC JSON／eval 传输和 JSON 转义比较，避免 Foundation 修复或拒绝原未配对 code unit，原输入输出保持不变。identity hash 本身不固定，仅核对稳定类型结构。当前 Mac 按产品 -O 的 100 组扩大原生产回归通过，含完整头／搜索／详情／目录／两章和 catch 分类；9 组导入／9 组回环保存及同一指定阅友实测通过。现代原依赖、有界 XPath 两组、WebKit／iPhone／ART／真机仍独立未验收，原 0.5 秒限制及 Vendor 未变，未发 IPA。

后续 Pattern／Matcher 已另核对固定阅读 app/build.gradle，Git blob 2540d56d3cdbe731360bd01b8cc9c2229dcace80、targetSdk 36；因此一般 split 的零宽首项采用 >28 分支，替换模板采用 Android 14+ 严格分支。继续对照固定原 Matcher 方法和真正 ICU 原生实现，不套用原阅读规则 ## 替换的非法模板字面回退来实现 String.replaceAll；matches 须验证整串回溯、替换须验证命名／数值捕获、空匹配与未参与捕获。原生 ICU／Unicode 版本与未配对字符跨边界必须单独证实；资源限制和普通语法异常分别保持分类。

2026-10-05 17:50 用户选择 Codemagic 个人免费计划作为现代构建替代。先按官方 YAML／机器说明准备根目录 codemagic.yaml，固定免费 mac_mini_m2、现有已验 Xcode 26.6、仅手动触发；复用导入／保存／完整阅读（含实际 WebKit）／可选阅友／iPhone 类型／无签名设备包检查。源码只经选定私有仓库授权给 Codemagic，不使用 Apple 签名凭据，不启用付费或发布。账号登录／GitHub App 单仓库授权由用户完成，准备和本地验证可并行；配置解析不代替实际云端验收。新平台不解除兼容完成前不发包的条件。

2026-10-05 18:34 用户已登录并选择仓库，页面实际解析暴露 PROBE_SOURCE 的默认空字符串被环境变量校验拒绝；此前本地 schema 只验证未展开表达式，不能证明平台解析通过。修复只为两个输入的环境值添加固定 input: 前缀，再由 shell 参数展开剥离，保留默认空书源跳过实测的行为；不把输入插入 shell 文本，不猜测未文档化的表达式运算符。先在原 a03b7c7 配置复现空值，再覆盖默认／显式空／正常／引号与命令文本的展开和实际脚本参数，验证后提交推送。云端运行仍须以具体 URL、提交和分步日志验收。

2026-10-05 18:49 Codemagic 空输入修复 91b2d8c 已推送并只读核对远端 main，6 组展开／脚本参数检查通过；平台刷新后的实际构建等待具体证据。兼容继续：固定 Android 16 的 6 个 ICU Java／JNI／状态源码按 Git blob／SHA 校验，原正则实现 15 文件与官方 ICU 76.1 源资产逐字节一致；原资产 27437767 字节，SHA-256 dfacb46bfe4747410472ce3e1144bf28a102feeaa4e3875bac9b4c6cf30f4f3e。仅在本任务临时目录编译原 ICU 静态库，未安装全局依赖或更改应用运行依赖。按原 JNI 的 compile＋unknown escapes／UText reset／region／matches／find 顺序完成 25 项开发绑定，实际版本 ICU 76.1／Unicode 16.0，保留整串回溯、捕获偏移、代理对／未配对字符、Unicode 16 属性、原语法错误等输入。原 Java 方法和真实 Rhino 互操作、生产接入／预算／两章、正式设备仍待下一阶段，不把开发绑定当作完整 ART 或 String 正则已实现。

2026-10-05 20:44 Codemagic 首次实际构建 6ac399437394575b200b4533／5c9ae59 已由 GitHub App Checks 确认：准备／拉取／工具链／导入／保存通过，阅读脚本在执行 reader-checks 时以 133 退出；用户日志明确是未捕获 ScriptError.executionLimit，WebKit 子检查尚未执行，末尾 XML 错误属于原失败路径输入。当前 check-reader.sh 没有产品 build-ios.sh 的 -O，此前当前 Mac 的未优化字体检查已有同类 0.5 秒失败。先在最新生产代码／原测试输入复现未优化路径并保留阶段日志，再令阅读回归采用产品优化模式，补即时 stdout／阶段定位；不放宽资源预算、不改原夹具／断言、不跳过失败检查。现代原依赖／完整 WebKit／iPhone 仍以修复后云端步骤结果独立验收。

2026-10-05 21:16 最新未优化回归在当前 Mac 62 组通过后，原字体 map-7 经字体错误上下文报告实际 ScriptError.executionLimit；这是同类本机复现，云端原日志没有阶段，不能认定同一具体用例。修复限定为解析库／检查程序加入产品已有 -O，以及即时 stdout、40 个阶段和 5 个 Java／String 子阶段日志；错误打印后仍抛出，全部调用顺序、原输入／断言、算法及 0.5 秒限额不变。还原日志包装后与原测试逐字一致，未使用会被优化移除的 Swift assert。当前 Mac 临时等价依赖副本的 100 组完整可运行原回归退出 0，包括原字体与真正 CPU 终止／catch 分类；有界 XPath 两组、现代原依赖／实际 WebKit／iPhone／ART／真机保持未验。原 11 处尾闭包警告没有新增，shell／diff 通过。现代云端结果独立核对，兼容工作不因修复此构建失败而完成，不发 IPA。

2026-10-06 01:51 用户指定 Chrome DevTools MCP。已在本任务临时目录安装官方 1.10.1，实际 MCP initialize 返回 chrome_devtools／1.10.1，tools/list 成功；连接现有 Chrome 的 list_pages 因缺少 DevToolsActivePort 失败，按官方 autoConnect 流程请求用户在 chrome://inspect/#remote-debugging 开启调试并允许连接。仅打开设置入口，未验证渲染或修改浏览器配置，未读浏览器凭据；当前浏览器没有接通，不把 GitHub 检查视为页面日志。等待期间的私有 GitHub App Check 111874410362 只读确认最新 528c98e 已构建：6ac3d2a47394575b200b581a 的导入／保存通过，阅读与 WebKit 合并步骤 3 分 22 秒后退出 133，后续实测／iPhone 未运行。失败子阶段及原始错误必须从该精确构建的即时 BEGIN／FAIL 日志核对后再修复，不据旧超限复现猜测或弱化断言／预算。

2026-10-06 11:02 用户授权代操作 Chrome 连接设置，已由原生 AppleScript 定位 inspect 任务标签。辅助功能权限可用，但窗口对象返回应用角色，未取得可点击的任务页面控件；系统截图权限未开启，未申请新录屏权限或更换浏览器。按 Chrome 官方源码临时请求原生界面识别后恢复请求返回成功，仍没有可用任务窗口。开发者菜单的临时 AppleEvents JavaScript 操作未读到页面，恢复报错；后续该菜单属性为 NoValue／disabled，AppleEvent 查询超时，不能宣称已恢复持久设置，须先核对原关闭状态。菜单 Esc 请求已发送，界面效果未验证。两次自动审批超时各只按允许流程重试一次，均随后执行，未绕过权限门禁。最后实际 MCP list_pages 仍因缺少 DevToolsActivePort 失败；没有读取 Codemagic 页面或原始阶段日志，故本轮没有据猜测修改生产代码或再次触发构建。

core-51 Map 检查点：固定原 ClassShutter／WrapFactory 的 82 项输入，以及实际原 Kotlin StringJsonDeserializer 的 125 项字段复验通过；默认 Gson 的嵌套类型差异单独保留。生产接通已测字符串 Map、私有工厂、方法所有者、键优先、忽略 delete、视图、JSON 顺序和登录 JSON；6 项 Java 数值／Boolean 修改及完整 Map／Android 保持缺口。完整生产最终回归与现代检查进度见 ROADMAP.md，不以本批代替全部兼容验收。
