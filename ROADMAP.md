# 当前进度

## 已确定的边界

- 目标是 iOS 27，iPhone 独立执行书源，自用，不需要上架。
- 用户指定兼容入口为 https://legado.aoaostar.com/ ，包含目录入口、JSON 直链和 Legado 书源导入深链。
- 用户只能使用当前 Mac；后续按本地开发、远程 macOS 编译、iPhone 独立运行准备，方案见 [远程构建](docs/remote-build.md) 。
- 优先审查现有原生实现，按书源兼容性决定复用或移植范围。
- 不依赖服务端解析，不把网页代理阅读当作独立 iOS 移植。
- 用户已明确授权：创建 `codersyn/yuedu-ios` 私有仓库、提交上传项目源码、配置手动 CI 及后续既有标准 macOS 构建；2026-10-03 明确指示不再等待云端额度核实，继续推进。不修改付费设置或公开发布。
- 用户最新要求：全部兼容完成并通过必要验收后才推送安装包。0.14.0 和后续中间包仅内部保留，不发送，不再要求刷新微信收包上下文。

## 进行中

- 2026-10-09 01:25：iPhone 工具修复 a36669a 已正常提交／推送，实际 MCP 的 [新构建](https://codemagic.io/app/6ac379190c739db2611bd261/build/6ac7c0ec546ce6236cec9af0) 确认精确 SHA、M2／native-ios-checks、SSH 未启用，仍 queued、全部步骤未开始。前轮 core-36／7812104 于 23:41 开始、23:50 结束，现代阅读／实际 WebKit 共 105 PASS、真实阅友和基础 iPhone 类型通过，但设备日志明确 ICU tools/pkgdata.cpp 的 system() 被 iOS 禁止。修复仅关闭设备命令行工具并沿用原 Mac 数据打包工具、更新 iOS 配置指纹；原源／CPU／878／35／218 不改，原配置前后及 Mac 292／154／预算通过。修复后的 iPhone 交叉编译／SwiftPM manifest／设备链接仍待本轮验收，不用前轮通过替代，不发 IPA。

- 2026-10-09 01:25：共享脚本库已扩展至 44 项／85 次原 Rhino 调用，新增声明／eval／标准原型身份及保存规则函数的寿命约束；7 个固定原源码和原 29 项输入／绑定／期望不改。生产同输入精确输出 16 项一致／28 项不同，含错误表示差异；临时 JSC 组合 36 项一致／8 项不同，只是接入研究。当前生产仍重新执行库，同 Realm 的绑定／声明、共享实例、跨规则预算、回调寿命和并发隔离待实现，不能以原版参考或临时实验代替生产验收，详见 [共享脚本库](docs/shared-js-scope.md)。

- 2026-10-09 01:25：core-37 已补内联 jsLib 的共享状态／密封顶层／局部绑定 review，样本通过和空搜索仍保留疑点，不阻止阅读或认定站点失效。当前本机完整生产 102 PASS／0 FAIL，原 0.5 秒及预算／分类不改；现代原依赖、两组 macOS 13 XPath、实际 WebKit／iPhone 和真机独立保持待验。

- 2026-10-07 22:18：字体 String／Integer 返回类型、包装 Map 读取和 toNumChapter，以及后续未配对字符输入已通过当前完整现代生产／目录／两章及 iPhone CI；公开 Map 修改／遍历、其余类方法与 Android／真机未完成，字体整体保持进行中。HTML 格式化、繁简和 URL 的已测范围继续保留各自平台缺口。

- 按 [持续兼容施工清单](docs/compatibility-work.md) 连续实施：先集中补齐目录／正文汇总、提取语法和网络宿主，再统一回归与交付。用户无需逐个内部检查点发送“继续”；未完成平台能力和真机验收不隐藏。

- 按已核验的固定历史 Legado 源码继续补齐 [规则执行约定](docs/source-rule-contract.md) 中的 JSONPath 其余语法／数值／顺序、共享密封 Rhino 库作用域、Android 登录宿主、完整 WebView 请求规则及其余宿主签名。静态检查无发现和样本通过均不代表全部规则兼容，Android 全量差分尚未完成。

- 番茄真实搜索恢复仍未完成：原源及同集合替代参数均返回 `100103/PARAM_INVALID`；0.3.2 已修复共用误报，但不能修复远端拒绝或宣称整源可读。

- 读书网《论语》探测失败：响应缺少书源指定的 `.searchlist`，未完成搜索至正文；该次观察不能证明站点永久失效。
- 候选 `CHANG-JUI-LIN/Yuedu-reader` 已完成首轮静态审查，尚未实编和确认为最终底座。固定提交、具体差异和构建方案见 [源码与书源评估](docs/source-compatibility.md) 。
- 对照 Android 行为验证运行时，继续补齐 Java 宿主 API、XPath 扩展、换源、章节内容缓存和持久变量；已测阅友链路以外的真实书源覆盖仍待扩展。

## 阻塞与待确认

- 本机没有现代 Xcode；原生回归和设备构建使用已授权的私有 macOS CI。阅读器已能运行已测流程，全部书源兼容与 iOS 27 真机验收仍未完成。
- 首次运行前用户确认账单显示 `0 min used / 2,000 min included`；首次作业约 18 秒。用户继续指示推进应用，第二次标准 runner 作业约 60 秒，已构建设备包，云端产物仅在私有仓库保留 1 天，本地副本位于 `build/ios/`；未修改付费设置。
- 当前 SwiftPM 无法加载 `PackageDescription`，XCTest 也不可用。已用 `swiftc` 直接编译导入模块和独立检查程序，未修改系统工具链。
- 真机签名与安装环境尚未确定；不擅自修改系统、证书或外部构建配置。
- 已生成无签名阅读器包，需要自签安装；模拟器交互与 iOS 27 完整真机验收未完成。最新内部构建为 [Codemagic core-34](https://codemagic.io/app/6ac379190c739db2611bd261/build/6ac6487dde4f6899ca0cdb33) 的 `Yuedu-unsigned.ipa`，未下载／发送；先前本地副本 `build/reader-0.14.0-final/Yuedu-unsigned.ipa` 仍只供内部验证。固定样本、实际 macOS WebKit 和已测阅友链路通过当前云端检查，不能代替全部兼容、签名安装和真机验收。

## 最近完成

- 2026-10-09 01:25：修正内联脚本库静态漏报，升级检测指纹使旧报告过期；新增样本身份／不同两章仍通过且保留 review、空搜索保留疑点、空库计划无告警的回归。原共享库参考追加 15 项实际输出，合计 44 项／85 次规则调用；原 29 项输入与期望逐项相同。生产共享库仍未接入。

- 2026-10-08 23:20：新增固定原共享作用域开发参考与文档：保留完整 ScriptBindings／buildScriptBindings 和原 getRuntimeScope 方法体，以真正 Rhino sealObject 对照 29 项、57 次规则调用；原输出冻结、重复复核及篡改源码拒绝通过。仅完成参考，不是生产共享库／Android 缓存／设备兼容。

- 2026-10-08 22:05：补齐原 Android MatchResult 捕获快照、usePattern 的区域／边界／重置游标及 Matcher 文本；19 项原输出保留 5 项平台差异，292 项正则／状态合计保留 46 项。根据实际 SIGSEGV 栈修正 NSArray 返回转换，原型索引 setter 的同一输入旧桥失败／新桥通过，异常／空对象检查与原 CPU 限制保留；本机动态头／身份／目录／不同两章和普通失败恢复／资源 catch 分类通过。整体云端／设备兼容仍在进行。

- 2026-10-08 20:43：补齐正则运行桥的原版状态对照与构建依赖校验：追加 12 项原 AOSP／Rhino 输出，确认 Pattern.split fastSplit 忽略编译标志、reset／region／边界与引用身份；既有 261／154 原输入与期望不改。固定 ICU 归档／源码逐字节验证、私有符号、共享缓存锁、桥源码指纹及 ICU／Android 完整许可已纳入源码，未知新增源码、修改源码和损坏归档均拒绝。运行桥整体平台验收仍在进行。

- 2026-10-07 22:18：core-34 使用系统 JSC 原始 UTF-16 缓冲区复制替代逐字 JS 循环，修复 Codemagic 原 host-budget-31／133，私有分配前限额与接口隔离、普通数组 JSON／数字键及原未配对字符保持；原 0.5 秒／输入／35 预算断言不改。本机 100 组、7 个独立宿主入口和 [私有 Codemagic](https://codemagic.io/app/6ac379190c739db2611bd261/build/6ac6487dde4f6899ca0cdb33) 的完整现代阅读／实际 WebKit／阅友／iPhone 全部通过。原完整正则／其余 Java／Android 和 iOS 27 真机未完成，无签名产物仅内部保留。

- 2026-10-07 12:21：新增可重跑的固定 Android String／Pattern／Matcher、原 JNI 与 ICU 76.1 开发参考；261 项真实 Rhino 正则输出及 38 项平台差异固定，异常类别、未配对 UTF-16、捕获／区域及原 154 项拆分保留。原 Java 仅迁移包名，native 算法不改；JDK 存储／分配与 SDK 36 元数据绑定明确，不算 iOS 接入。修正原拆分锁的两条官方源码路径，原哈希／输入／输出不变，避免旧缓存掩盖新下载 404。

- 2026-10-06 19:37：Java 类型参考检查和 35 条原预算检查增加异常用例编号，保留原执行顺序、全部输入／期望及错误断言；878 原类型／35 原预算已通过原生产运行时。不改变书源兼容或脚本限制，云端原因定位及此次全量回归失败仍保持进行中。

- 2026-10-05 21:16：阅读回归的解析库和测试程序对齐设备包的 -O，保留原 0.5 秒限制和全部原输入／断言；40 个原阶段调用保持原顺序，stdout 即时输出，失败打印阶段及原始错误后继续抛出。新增 Java／String 子阶段定位，没有修改生产算法或书源兼容范围；云端复验保持进行中。

- 2026-10-05 17:56：按原 Android fastSplit 接通单字非元字符／转义元字符、默认／正负 limit、尾空项及真实 String[] 对象；原成员／修改／null／UTF-16、共享空数组与返回 String 身份按 154 项参考固定。分配前容量、累计对象／文本／扫描限制保留，普通坏参数仍可恢复，完整 ICU 正则和反射仍报告引擎证据；请求头／书籍身份／目录／两章本机通过。

- 2026-10-05 16:51：接通 toCharArray／getChars、getBytes 四参数低八位复制、char[] 构造／valueOf／copyValueOf、旧 high-byte 构造及六种标准编码的未配对字符替换；218 项原 AOSP／Rhino 输出和全部 BMP 往返固定。普通 JS 数组临时转换不回写，坏字符集／稀疏／越界仍可恢复，数组单次／对象／累计容量及输出限制分配前保留；生产动态头／书籍身份／两章与 catch 分类通过。

- 2026-10-05 16:51：以现有 JSC SPI 超时回调记录真正 CPU 截止，库、主脚本和响应／JSON 转换不能 catch 后伪装成功；结束时清理回调，普通同名脚本错误仍为待确认且可恢复，新 VM 独立。原 0.5 秒限额未放宽，模板／频率死循环断言仅改为专用类型；生产实际正文阶段及扩大回归通过。

- 2026-10-05 08:55：补齐五种 String 空白／重复方法，81 项真实 AOSP／Rhino 输出保留 3 项桌面差异，全部 1114112 个码点按原 Character 判定为 26 个空白字符；重复分配前检查输出、累计文本／对象／工作预算。原空白／引用身份、参数异常与预算、生产动态头／书籍身份／两章及失败恢复本机通过；现代工具链／ART／设备仍未验收。

- 2026-10-05 02:52：按固定 AOSP String／ICU 76.1 原输出修正简单大小写比较，接通四／五参数区域比较及未知静态方法边界；52 项输入保留 3 项 Android／桌面差异，全部 65536 个 BMP 的 upper／lower 核对原 ICU。原数据／许可锁定，只编译必要映射；生产动态头、正文、身份两章及普通异常恢复／catch 分类本机通过，完整平台验收未完成。

- 2026-10-05 01:52：新增 56 项原 String 字符边界／UTF-16 比较及参数输出，补齐 codePointAt／Before／Count、offsetByCodePoints 和 compareTo；代理对／未配对字符、空值、负偏移、Java Object 桥重载差异和普通原异常通过原生／实际 JSC。生产表情前缀书籍地址、正文负向截取、请求头、身份两章及 catch 分类本机通过，完整平台验收仍未完成。

- 2026-10-05 01:17：固定 AOSP String.replace 原方法体参考接入真实 Rhino 重载，保留桌面输出并冻结 2 项 Android 身份差异；83 项新增 String 输入覆盖 BOM／NBSP、代理对、数值与包装 Integer、null／小数／空目标／身份和生产头／正文。已测方法在本机生产请求／两章通过，原生存储与 char doReplace 为开发 JDK 绑定，ART／完整平台与现代设备仍未验收。

- 2026-10-05 00:14：接入固定 AOSP URL 纯解析开发参考，9 个原文件校验并保留完整构造／解析，网络／文件连接禁止执行；185／38 个输入同时保留桌面与 Android 输出。已验证 Android 的 42／4 项实际差异，未将开发 JVM 的 Character／URLDecoder 绑定当作完整 Android 系统。

- 2026-10-04 16:14：0.14.0-core-24 原繁简词典、UTF-16 最长匹配、阅读保留词和 Java String 返回值通过完整生产搜索／详情／目录／两章与 catch 分类；482 项 Kotlin／22 项 Rhino、全部 62804 词典键、实际 WebKit／阅友及 iPhone 资源构建通过。错误手写书名预期已按原输出修正，产品及数据不变；其他兼容／真机未完成，IPA 未下载或发送。

- 2026-10-04 15:14：0.14.0-core-23 接通原 HTML 段落／空白、图片属性／请求选项及 Java String 返回值，77 项 Kotlin／11 项 Rhino、完整生产请求头／搜索／详情／目录／两章、catch 分类、实际 WebKit／阅友和 iPhone 构建通过。新增章节未配对字符也按原输入通过生产分类；整体兼容未完成，IPA 未下载或发送。

- 2026-10-04 10:25：0.14.0-core-22 对齐字体 Java String／Integer 返回对象、toString 身份、charAt 数值、包装 Map 键／值与数值转换，接通原章节数字转换。739 项 Java、52 项字体 Rhino、94 项 Kotlin／14 项章节 Rhino、既有字体／缩放输出及完整生产两章、实际 WebKit、阅友与 iPhone 构建通过；Map 修改／遍历、其他类／平台和真机仍未完成，IPA 未下载或发送。

- 2026-10-04 08:59：0.14.0-core-21 字体二进制查询／正文替换通过完整生产两章、原请求选项与源缓存、失败／catch 分类、实际 WebKit、已测阅友和 iPhone 构建。38 个原字体、21 项 Kotlin 替换和全部缩放文字保持一致；公开 Java 对象／Map 与 Android／真机未完成，IPA 未下载或发送。

## 最近验证

- 2026-10-09 01:25：core-37 最终源码本机 -O／WMO 编译并退出 0，102 PASS、0 FAIL，耗时 428.5 秒，包含内联库新回归和原 CPU／预算／完整身份两章。首次外层 240 秒等待到密码阅读阶段超时；逐阶段记录确认原阶段正常完成，600 秒仅为临时测试程序总等待，不改产品限额或测试断言。本机使用既有临时 Swift 5.7 依赖副本，两组 macOS 13 XPath、现代平台／实际 WebKit／设备保持待验。

- 2026-10-09 01:25：固定原 ScriptBindings／getRuntimeScope／Rhino 参考退出 0，44 项／85 次调用冻结后逐项复核，新增 15 项的输出先由原执行器产生；原 29 项代码／绑定／期望不改。原生产脚本引擎与临时 JSC 同输入比较分别为 16／44、36／44 精确一致；差异明确保留，不算生产兼容通过。MCP 只读最新构建仍为 a36669a、queued、全部步骤未开始，没有新设备日志或安装包交付。

- 2026-10-08 23:59：实际 MCP 取得 core-36 完整步骤 GET 200：105 PASS、0 FAIL，真实阅友及 iPhone 基础类型 success，设备 make 在 pkgdata.cpp:554 的 system() 不可用于 iOS 而失败，具体 compiler 日志已保存。原 ICU 交叉配置修复前 TOOLS=tools、修复后关闭该目录，双方保留 host pkgdata／icupkg；本机采用 arm64 macOS SDK 检查配置计划，不冒充 iPhone 构建。既有 Mac 校验缓存及独立生产 JSC 292／154／预算通过，运行源和原测试保持不变。

- 2026-10-08 23:20：`scripts/check-shared-scope-reference.py` 在固定开发 JDK 17／Kotlin／Rhino 下退出 0，29 项／57 次规则调用与原输出逐项相同；普通异常、子规则遮蔽、密封顶层、对象／闭包／原型持续状态及未配对字符均有固定结果。缓存源附加改动在编译前校验拒绝，恢复后的原参考再次退出 0；Python／JSON／diff 检查通过。core-36 的实际 MCP 状态仍为精确 7812104、queued、全部步骤未开始，没有新 compiler 日志。

- 2026-10-08 22:05：core-36 最终运行时代码以本机 -O／WMO 完成 102 PASS、0 FAIL，含原 292 正则／状态、快照请求头和重置后的两章正文、12 项资源／未实现边界；macOS 13 两组 XPath 与现代平台保留未验。正式原 Java／JNI／ICU／Rhino 对照通过原 261／12／154 和新 19 项；独立 JSC 正则／Java 类型通过，原型回归的旧桥退出 132／新桥退出 0。原 878／35／218、原 JSON 和原状态字节不变。构建缓存仍校验通过，失败日志保留原退出码并输出有界编译文本；当前 Mac 的 PackageDescription 仍不能加载，不据此声称 manifest 通过。

- 2026-10-08 22:05：真实 MCP 读取 69a80f9 构建页面、步骤 GET 200 完整响应及带时间状态：2026-10-08 21:34 开始、21:42 结束，现代阅读／实际 WebKit 共 105 PASS、无 FAIL，真实阅友和基础 iPhone 类型检查 success；Step 8 在 ICU 交叉构建 make 退出 2、Python 退出 1。原构建为 M2／native-ios-checks、未开 SSH，没有 IPA 产物；原日志未包含具体 compiler 错误，保持待定位，不能把阅读成功当作设备构建成功。

- 2026-10-08 20:43：core-35 当前生产代码以本机 -O／WMO 完成 102 组阅读回归、无 FAIL，含动态头／搜索详情身份／目录／不同两章、273 项原正则和原 154 项拆分、普通原异常恢复、隐藏接口及 10 项资源／缺失 API 边界；原 878／35／218 和冻结 JSON 不变。7 个受影响独立宿主入口、导入 9 项、固定原 Java／JNI／ICU／Rhino 参考与缓存 3 项拒绝检查通过。本机仍使用临时 Swift 5.7 依赖副本，两组 macOS 13 XPath、现代原依赖／实际 WebKit／iPhone／ART／真机未验收；Chrome DevTools MCP 已重连并读到精确旧构建页，本轮新云端构建尚未启动。

- 2026-10-07 22:18：真实 Chrome DevTools MCP 读取 dc75cd3 精确构建页、完整阅读／工具链／书源／iPhone 日志及带时间的只读后端状态：11 步全部 success，2026-10-07 22:03 北京时间结束、12 分 16 秒。macOS 26.5.1／Xcode 26.6／Swift 6.3.3／iPhone SDK 26.5；阅读含两组有界 XPath 共 102 组，加实际 WebKit 合计 103 PASS、无 FAIL。原 878／35／218、原生分配拒绝／隐藏宿主／正向容量上限均执行，阅友搜索 5 本／目录 779 章／两章 3299 与 2295 非空白字符且不同、身份一致，运行指纹 core-34；设备编译和非空无签名 IPA 成功。实际书源仅样本通过，全源 2595 条仍非运行验收；IPA 未下载／发送，完整正则／ART／签名安装／真机仍未验证。

- 2026-10-07 21:23：core-34 原生 JSC UTF-16 复制由当前最终源码在本机 -O／WMO 编译并退出 0，100 组生产检查通过，含原 878／35／218、全部 BMP、原容量拒绝／正向上限、原生分配前拒绝、私有接口隔离和动态头／身份两章。7 个受影响独立 JSC 宿主入口通过；JavaTypesChecks 和两份原 JSON 与 84a22ff 逐字一致。当前 Mac 仅使用临时 Swift 5.7 依赖副本，两组 macOS 13 XPath、现代原依赖／WebKit／iPhone／ART／真机仍未验证。真实 MCP 页面核对 84a22ff 云端失败仍为 host-budget-31，并确认 macOS 26.5.1／Swift 6.3.3／Xcode 26.6；不放宽 CPU 或替换断言，不发 IPA。

- 2026-10-07 19:47：真实 Chrome MCP 读取精确 e01092b 的构建页和完整步骤 GET 200 响应，明确 `FAIL JavaTypesChecks host-budget-31`，不是先前字体用例。原生产代码以 -O 在当前 Mac 的临时等价依赖副本编译、正常 Security 服务权限下退出 0，100 组通过，含原 878 类型／35 预算／218 数组、容量上限快照、JSON／枚举、全部 BMP／UTF-16／catch 分类和生产请求／身份两章。两个原 JSON 及整个 JavaTypesChecks 与 HEAD 逐字一致。当前 Mac 的两组 macOS 13 XPath、现代原依赖、实际 WebKit／iPhone／ART／真机仍未验收；私有 API 核对 main 与本地改动基线均为 5366b89，未用本机结果替代云端结论。

- 2026-10-07 18:59：只读 AppleEvents 核对当前 Chrome 精确版本，刷新 inspect 任务页后原生 AX 确认目标复选框可用；MCP list_pages 仍报缺少 DevToolsActivePort，开启请求被自动审批拒绝，未执行安全设置变更。隔离 `.tmp/codemagic-fix-20261007/worktree` 的生产 Swift 字节、878 条参考 JSON 和 35 条预算脚本顺序与 main 完全一致；原生产运行时／0.5 秒 watchdog 在正常 Security 服务权限下全部断言通过，5 类无效参数／范围拒绝和 shell 语法检查通过。当前 Mac 使用临时等价 SwiftSoup 依赖，现代云端、完整 WebKit／iPhone／ART／真机及 133 根因仍未验收；没有提交、推送、改 CI、创建 webhook 或启动新构建。

- 2026-10-07 12:21：新正式参考入口退出 0：29 个原 Java／JNI／头文件通过 SHA-256／Git blob，ICU 官方归档大小／SHA 和全部 118 MB 原文件／Unicode 数据逐一一致，15 个 AOSP 正则源文件另核对 Git blob；原方法仅包名迁移可还原，javac／JNI -Xcheck:jni 通过。261 项新正则和 154 项既有拆分的桌面／Android 输出分别全部一致，38 项差异保留；878 项既有类参考及原独立 154 项拆分通过。新 JSON／Python／唯一编号／diff 检查通过；生产没有新增依赖或兼容声明，ART／iOS／云端错误原因继续待验。

- 2026-10-07 11:44：当前私有 API 核对 Codemagic Check 112258006534／精确 e01092b，新构建于 2026-10-06 20:01 北京时间结束，阅读 133，导入／保存通过，后续步骤未执行；检查摘要不包含异常用例日志，原因保持待定位。新工具会话实际 Chrome DevTools MCP initialize 成功，list_pages 报缺少 DevToolsActivePort；官方 Chrome 插件也返回 extension unavailable，没有读取浏览器凭据、改设置或以摘要替代完整日志，恢复连接期间继续独立原正则参考。

- 2026-10-06 19:54：实际 MCP 点击原手动构建流程并读新构建 6ac4dec07394575b200b9e1a 页面／构建 GET 响应：提交为远端核对的 e01092b57e0cc7b9b6dcd3f8563113a8e05c8f32，机器 mac_mini_m2，workflow native-ios-checks，阅友原输入已填、SSH 未启用；仍 queued、startedAt=null、11 步均未开始，未修改账单／签名／CI 配置或重复触发。正常系统服务权限下原编译程序退出 0，100 组通过；原 RSA 在工具沙箱稳定报 Security -50，完全相同 API 在正常权限通过，不据环境失败修改产品。Java 类型原 878／35 输入、CPU／catch／原请求身份／两章均保持通过；现代原依赖、两组 macOS 13 XPath及实际 WebKit／iPhone／ART／真机保持未验。

- 2026-10-06 19:37：最新原生产及原测试以 -O 在当前 Mac 的临时等价依赖副本编译成功，仅原 11 处警告；本轮全量回归 35 组通过后，cryptography 抛 ScriptCryptoError.failed，退出 132，尚未定位具体调用，不能算通过。没有改原密码测试或生产实现；两组 macOS 13 XPath、现代原依赖、实际 WebKit／iPhone／ART／真机未验收。私有 API 只读确认远端 main 与当前本地均为 528c98e。

- 2026-10-06 19:27：实际 Chrome DevTools MCP 已连接既有 Chrome，并在新任务标签读取精确 528c98e 构建页面及完整阅读步骤网络响应：JavaTypesChecks 的 executionLimit 导致 133，原 XPath／密码学等前序检查通过；后续 WebKit／iPhone 未执行。相同生产运行时／原 JSC 传输的 878 类型及 35 预算输入在本机 -O 全部通过，临时逐用例 CPU 测量不能代替云端结果。移除新增异常日志包装后，JavaTypesChecks 与 HEAD 逐字一致，全部输入／顺序／断言保留；Chrome AppleEvents 固定数字表达式明确返回功能关闭错误码 12，未读取页面或凭据。

- 2026-10-06 11:02：代操作浏览器连接：Chrome AppleScript 最初确认前台任务 URL 为 chrome://inspect/ 且标题为 Inspect with Chrome Developer Tools；System Events／原生 AX 授权可用，但窗口引用报告 AXApplication，未得到可点击的页面控件。系统截图 preflight 为 0，未请求或修改该权限。初始 JavaScript AppleEvents 明确为关闭；两次临时菜单尝试均未得到页面内容，恢复流程报错，后续查询超时，菜单的 NoValue／disabled 不能证明持久设置已恢复，状态保持待确认。原生 AX 界面识别请求已返回恢复成功，Chrome Esc 恢复请求已发送但界面效果未验证；两次自动审批超时各经一次允许的重试后执行。最后实际 MCP list_pages 仍返回缺少 DevToolsActivePort；没有新页面日志、代码修复或构建验证，不据旧错误猜测失败原因。

- 2026-10-06 01:51：只读 GitHub App Check 111874410362 核对 528c98e／[最新 Codemagic 构建](https://codemagic.io/app/6ac379190c739db2611bd261/build/6ac3d2a47394575b200b581a) ：配置／导入／保存通过，阅读与 WebKit 合并步骤运行 3 分 22 秒后退出 133，后续实测／iPhone 均为 0 秒；无完整子阶段日志，未推断与首次失败为同一用例。官方 Chrome DevTools MCP 1.10.1 仅安装于项目临时目录，实际 initialize／tools/list 成功，list_pages 返回缺少 DevToolsActivePort；打开官方设置入口的 open 退出 0，但页面渲染、调试开启及 Codemagic 页面未验证，等待用户操作。未改全局配置、生产代码、资源限额或账单，未触发新构建。

- 2026-10-06 00:59：固定 Android 16 原 JNI 辅助 IcuUtilities／JniConstants／ScopedJavaUnicodeString 的 5 文件下载后校验，与已锁定的 6 个 Java／JNI／MatcherState 共 11 文件再次通过 SHA-256／Git blob。源码只在开发临时目录，尚未完成原 Java 包装／Rhino 输出或生产运行依赖接入；此前 Chrome 插件诊断未检测到官方扩展，浏览器选择失败，尚未读取 Codemagic 页面。

- 2026-10-05 21:16：当前 Mac 用临时 Swift 5.7 等价依赖副本编译最新原生产及原测试，优化构建退出 0、100 组通过；含原字体 map-7、CPU 死循环／库／返回转换／catch 分类、登录／网络／身份两章和原版对照。11 处既有警告，未新增；两组 macOS 13 有界 XPath、现代原依赖、实际 WebKit／iPhone／ART／真机仍未验收。还原诊断包装后与原测试逐字一致，40 阶段及 5 个子阶段只加日志；shell 语法／diff 通过，Vendor 和生产预算未改。
