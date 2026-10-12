# Java／Android 类桥与原版对照

书源可通过 `Packages`、`JavaImporter` 和 `with` 调用 Java 类型。这与普通 JS String／Array、`java` 阅读宿主不是同一接口。生产运行使用 JavaScriptCore、系统密码／编码模块和固定 ICU 正则内核，不嵌入 JVM，不向书源开放进程、反射或任意文件路径。

原作用域依据固定 Legado 提交 `46a70d6d3aff72df13a0310ae6184a7f0839ab4a` 的 [RhinoScriptEngine.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/modules/rhino/src/main/java/com/script/rhino/RhinoScriptEngine.kt)；核验 blob 为 `628c3e26b9bc7b9bcffa8ffceaae86680fa8ec44`。实际规则的 ScriptBindings 使用 `initStandardObjects`，全局没有 importClass／importPackage；JavaImporter 对象有这两个方法。库仍可自行定义全局函数。引擎不再添加原作用域不存在的这两个占位函数。

参考执行器固定原依赖 Rhino 1.8.1，使用现有 JDK 17 执行自产脚本，并编译固定 [Android 15 Base64.java](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-15.0.0_r1/core/java/android/util/Base64.java) 的原实现；只有两个测试注解使用本地空注解。参考源、JAR 的 SHA-256 和 Base64 Git blob 在 `Tests/ReaderTests/JavaTypesReference.lock.json`，保留下载源码的 Apache 许可证。源码／JAR 仅在 `.tmp/`，不进入应用，不执行实际下载书源中的脚本。

## 当前桥接

|类／接口|行为|
|---|---|
|JavaImporter／Packages|构造／直接调用、importPackage／importClass、已登记类和 with 查找；已测同名包导入／显式类冲突按原阅读抛 InternalError；全局 JS String 保持原样；完整 Rhino 包缓存、其余冲突及共享密封作用域仍须扩大差分|
|java.lang.String|UTF-8 默认字节构造、显式字符集／范围、旧 high-byte 字节构造、typed char[] 构造／范围和 valueOf／copyValueOf 字符数组重载、getBytes 标准编码／四参数低八位复制、getChars／toCharArray、长度、空值、比较、包含、首尾、substring／subSequence／concat、charAt 原 Java char 数值、codePointAt／Before／Count／offsetByCodePoints、UTF-16 compareTo、equalsIgnoreCase／compareToIgnoreCase／regionMatches、indexOf／lastIndexOf 字符及字符串、trim／hashCode、strip／stripLeading／stripTrailing／isBlank／repeat、字符及字面量序列 replace、Android matches／replaceAll／replaceFirst／split；不是完整 Java String 类型|
|java.lang.Integer|int／String 构造、valueOf 的小整数缓存、parseInt／decode、基本进制转换、数值读取／hash／equals／compareTo、常量和已测位运算；保持对象类型及 Integer 与普通 JS Double 的区别；反射、系统属性、无符号／CharSequence 重载仍报告边界|
|java.nio.charset.Charset／StandardCharsets|六种标准字符集常量、forName／isSupported 的已登记别名、UTF-8 默认值、名称／显示名／hash／equals／compareTo／contains；语法合法但未登记的字符集仍报告边界，不能判定 Java 不支持；aliases Set、availableCharsets Map、encoder／decoder／Locale 未实现|
|javax.crypto.Cipher|系统已有 AES／DES／DESede／Blowfish 变体和 RSA PKCS1／NoPadding／OAEP，init、update／doFinal 的 byte[] 输入范围与输出缓冲区重载、getIV／getAlgorithm／getBlockSize／getOutputSize／getParameters 与参数对象初始化；GCM 128 位 tag 和 updateAAD；wrap／unwrap、三种密钥类型常量与 SecretKey／RSA／EC 密钥重建；OAEP 六种已有摘要、独立 MGF1／标签；ByteBuffer、Provider、其余摘要与其他算法仍明确报缺口|
|java.security.AlgorithmParameters|AES／DES／DESede／Blowfish IV、GCM 和 OAEP 参数、单次 init、DER 编码／解码、getAlgorithm；getParameterSpec 的 Class／null 转换和非法参数按原阅读抛普通异常；原 JDK 编码格式及未初始化 Cipher 快照由原版输出约束；Provider、反射、toString 及其他算法仍报告边界|
|OAEPParameterSpec／MGF1ParameterSpec／PSource.PSpecified|摘要／MGF 名称、七种 SHA MGF 常量、默认对象、MGF／PSource 引用身份及标签字节快照；参数元数据和编码支持已登记 OID，Cipher 运算仍按实际摘要实现判断，不将未实现摘要冒充可用|
|cn.hutool.crypto.CipherMode|四个稳定枚举对象、name／ordinal／getValue、values／valueOf；传给 SymmetricCrypto.setMode，与底层 Cipher 共享加解密或密钥封装／解封模式|
|SecretKeySpec／IvParameterSpec／GCMParameterSpec|构造时复制字节，读取返回新数组，密钥算法／格式、IV／tag 读取；Java SecretKeySpec 的密钥长度按 Cipher 校验，不复用 Hutool 的 DES 截断行为|
|DESKeySpec／DESedeKeySpec／SecretKeyFactory|密钥范围、读取快照、奇偶校验、DES 弱密钥；DES／DESede 工厂奇偶位调整、generateSecret／translateKey；getKeySpec 的已测参数按原阅读抛普通异常|
|android.util.Base64|默认／无填充／无换行／CRLF／URL_SAFE／NO_CLOSE、字节输入／范围、decode／encode／encodeToString|
|java.util.Base64|基本／URL／MIME 编码与解码、withoutPadding；MIME 无末尾换行；基本／URL 拒绝杂字符，MIME 的双填充必须连续；自定义 MIME 换行和流包装仍未实现|
|java.util.Arrays|有界 byte[] copyOf／copyOfRange、equals、fill 和 toString；不是任意 Java 数组类型|
|java.security.MessageDigest／javax.crypto.Mac|六种 MD5／SHA 系摘要及 HMAC，二进制／单字节／范围更新、reset、digest／doFinal、输出缓冲区、长度／算法、独立 clone；Provider、ByteBuffer 等仍未实现|
|KeyFactory／PKCS8EncodedKeySpec／X509EncodedKeySpec|RSA／EC 的 DER 导入与算法／格式／字节快照、generatePrivate／generatePublic／translateKey；getKeySpec 的已测参数按原阅读抛普通异常；未知算法、其他 KeySpec／Provider 仍未实现|
|java.security.Signature|RSA／ECDSA 的五种 SHA 与 NONE，另有 MD5withRSA，未初始化错误、initSign／initVerify、单字节／范围 update、sign／verify 及输出缓冲区；参数／Provider／ByteBuffer／clone 等仍未实现|

Hutool Sign 的 getSignature／setSignature 与上述 Signature 类共用实例；Hutool 的密钥快照可直接用于 Java 签名初始化和 KeyFactory，也可传给另一工厂的 Key setter。对象共享、替换和状态依据见 [签名对象对照](crypto-hosts.md)，不是仅暴露算法名的元数据占位。

SymmetricCrypto.getCipher 也使用同一个稳定 Cipher 桥；外层 setMode／update 与底层 update／doFinal 共享真实消息，外层加解密会重新初始化，参数更新只在下一次初始化生效。getSecretKey 的稳定对象及编码快照接入现有 Key 注册，常用 SecretKey 可传给 Cipher。52 项原版对照与生产两章测试的范围和提供器差异见加密宿主文档。

AlgorithmParameters 每次读取创建独立快照，编码和 IV 返回新数组；后续 Cipher.init 不能改变旧参数。普通 IV 编码初始化仅接受缺省／ASN.1，GCM 忽略格式名称；getEncoded 的格式名按已测原版忽略。GCM DER 缺省 tag 为 96 位，输出保留显式整数；参数对象可保存原版允许的 tag，但 Cipher 尚只执行 128 位。未初始化的非 ECB Cipher.getParameters 生成新的随机参数，不改变 getIV，也不使密码对象成为可用状态；ECB 返回 null。这是固定 JDK 提供器的已测行为，Android 提供器仍须单独验收。

Java 密码与 Base64 数据异常可由规则 try/catch 处理；未捕获时仍是原因待确认，不能判定网站失效。明确宿主缺口、JS 侧类型容量与原生预算保留首个边界错误，在库、主脚本及返回值转换后检查，catch／返回 null／toJSON 捕获不能恢复成功；此修复不改变人工网页取消的既有可捕获行为。实际进入 Cipher.init 后失败会清除旧状态；JS 参数重载在进入初始化前失败沿用原版已有状态。坏密文的 doFinal 失败按已测 SunJCE 重置本条消息，保留密钥与 IV，可处理下一条消息；GCM 加密完成后禁止复用同一 key／nonce。Android 密码提供器差分仍单独验收。

Java Signature 工厂不生成默认密钥，未初始化不能 update／sign／verify；原 Hutool 工厂保留其随机默认密钥。实际参考显示，密钥算法不匹配的 initSign 失败保留之前状态；错误长度的 RSA 验签清掉消息，而畸形 ECDSA DER 验签保留消息，分别按已测行为处理。macOS 12.7.6 的 Security 对空消息 NONEwithRSA 验签会触发原生浮点异常；改用系统 RSA 公钥原语恢复并核对完整 PKCS#1 type-1 填充块，原版空／ASCII／中文向量全部保留，不绕过空消息测试。类的 typeof 为 function；完整 Java 类实例、原型／强制类型转换和作用域仍不是全部等价。

每个 VM 共享密码对象的 32 个对象／128 次调用／16 MiB 参数预算；类型编码另有 128 次／16 MiB 预算，单次字节与累计 Cipher／摘要消息／GCM AAD 各限 1 MiB。未知类在访问时明确报告具体 Packages 路径；这些约束不提供空成功结果。

Cipher 的 [byte[] 输出缓冲区重载](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/javax/crypto/Cipher.html) 支持默认／显式偏移、返回写入长度及输入输出同一数组；只改写实际输出范围。容量不足不能消耗消息，允许换数组重试。带填充的解密实际结果可能短于 getOutputSize；原生保留最多 1 MiB 解密输入，只在需要确定实际长度时预览，不推进当前 cryptor。完整读取后再提交空输入的非 GCM 解密按原 JDK 返回空数组；GCM 仍验证标签。坏范围／容量为普通参数异常，byte[] 超限和原生调用预算保留兼容边界。

RSA Cipher 按原 JCE 处理一个 RSA 块，update 只缓冲并返回空数组，getBlockSize 为 0，getOutputSize 为密钥块大小。输出容量不足先失败、不消费输入；超长消息保持失败状态直到重新 init，实际填充失败会清空消息并保留密钥。NoPadding 解密保留整块前导零，不能替书源裁剪 RAW 密钥；PKCS1 支持公钥加密／私钥解密与私钥加密／公钥解密，OAEP 只允许前者。64 项原输出与原 JDK OAEP 密文对照覆盖空输入、分段、短容量、状态和密钥封装；生产原 RSA 封装密钥解密两章。PKCS1／NoPadding 参数为 null，未初始化 OAEP 也为 null，初始化后返回真实独立参数快照。

OAEP 的参数编码／默认值按固定 JDK 源码和 [OAEPParameterSpec](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/javax/crypto/spec/OAEPParameterSpec.html) 对照，运算按 [RFC 8017](https://www.rfc-editor.org/rfc/rfc8017.html) 的 OAEP／MGF1 组合系统 RSA 原语与已有摘要。SHA1／224／256／384／512 和 MD5 可分别用于主摘要或 MGF1，标签按字节复制；transformation 的默认 MGF1 为 SHA1，显式 spec 可以覆盖主摘要和 MGF。读取后编码、重建和重 init 不丢参数；MGF 对象身份与原版保持。72 项新增原 Rhino／JDK 输出覆盖六种摘要、2048 位自产密钥、原版空／中文／最大长度密文、标签／MGF 不匹配、坏 OAEP 填充、超长必须重 init、短密钥与原默认／自定义封装密钥。六组本机生成密文还由原 JDK 反向解密。SHA3／SHA512 截断摘要运算、SecureRandom、Provider 和 Android 默认提供器仍单列，不能将 JDK 结果冒充 Android 全量验收。

## 验证入口

`Tests/ReaderTests/JavaTypesReferenceCases.json` 保存 995 项自产脚本和真实参考输出，原 884 项代码／expected／Android 差异逐项不改；后续追加 Class／参数／导入冲突、接收者／方法及基础 Key 转换输入。既有输入包括 String／UTF-16／Integer、密码／密钥／签名、Base64、Charset 和异常／身份。桌面 expected 保持原输出，已确认的 Android 差异另存 androidExpected；普通 JVM 参考不包含原阅读的 ClassShutter／WrapFactory。完整阅读回归复用独立原包装输出，另验证 Java／Charset 签名头、JavaImporter 解密两章、未知类在正文阶段的兼容失败和原生预算，不能被 JS catch 吞掉。

core-40 的 JavaImporter 直接调用使用库加载前捕获的 Reflect.construct，内部不读取书源已经覆盖的 bind／apply／call／slice／concat。六项真实 Rhino 输出保持不变，同输入修复前五项失败、修复后六项一致；六组动态头／搜索／详情身份／目录／不同两章使用真实生产运行时验证。书源自身修改后的 Reflect.construct 仍对书源可见，未回写标准原型。

### 原阅读访问与对象包装

`scripts/check-java-access-reference.py` 使用固定提交的完整 RhinoClassShutter、RhinoWrapFactory、ProtectedNativeJavaClass、ClassNameMatcher、JavaObjectWrapFactory 和 CollectionExtensions；六个文件由 JavaAccessReference.lock.json 同时校验 SHA-256／Git blob，开发缓存不进入应用。62 项 JavaAccessReferenceCases.json 输出由真正 Rhino／JDK 加原包装层生成并冻结，六项 JavaImporter 内置覆盖检查在该包装层下仍与默认参考一致。

原包装层把被禁止的 Java 返回对象变成 null：已测 String／Integer／Charset／三种数组的 getClass 与 Integer.TYPE 均返回 null。core-41 已接入这些对象以及已测密码对象／工厂／KeySpec／Pattern／Matcher 的 getClass；参数、接收者、方法身份、继承接收者和改写错误按真实输出校准。私有弱引用标记和初始化前捕获的操作不向书源开放任意对象注册；重包装 byte[] 保持身份。core-42 将同一私有包装接入 JsURL／查询 Map，原同名 Map 键优先和函数身份单独验证，详见 [URL 宿主](source-url.md)。其余域对象和完整 Java 属性／反射仍须另验。

当前固定访问参考为 62 项，原代码和输出不改；生产和独立实际 JSC 复用其中 57 项已实现输入，五项包差异保持未实现。被屏蔽的 Class／File 路径表现为 JavaPackage，构造抛可捕获 TypeError，生产尚未接通该行为。

core-43 使用 `check-java-types-reference.py --reader-wrapper`，将同一固定原包装层应用到完整类型及参数／签名／对称对象输入。JavaTypesReaderWrapped.json、ParametersReaderWrapped.json、SignatureReaderWrapped.json、SymmetricReaderWrapped.json 保存输入 UTF-16 摘要和独立原输出，分别为 929／99／88／52 项；默认 JVM expected 不改。异常输出固定 Rhino 异常类、脚本可见 name 和底层异常类型，反射消息中不可复现的 JVM 身份地址不进入期望值。原 884 项类型输入有 77 项未捕获 JavaException、两项已知导入／Integer 差异；99 项参数中有 52 项未捕获异常，签名和对称对象与原默认值相同。这些是输入数量，不能换算书源或完整兼容进度。

ProtectedNativeJavaClass.unwrap 返回类文本，实际反射调用 Class 参数失败。已测 getParameterSpec 和两个 getKeySpec 对类／null 抛可捕获 JavaException，对 undefined／普通值／错误数量抛 InternalError；同名类导入冲突也保留原 InternalError。生产使用私有登记判定已支持的类，错误不调用原生密码操作、不破坏参数快照，未捕获时为原因待确认；catch 后可以继续编码／重建参数和正文解密。Provider／未知类与原资源边界仍保持引擎分类。其余 Key 参数转换、完整借用接收者、其他 Class 方法及 ART／Android 提供器继续待验，不能用默认 JVM 成功掩盖固定阅读差异。

core-44 追加 21 项实际原接收者及方法输出，既有 929 项输入和默认／包装期望逐项不改，类型参考现为 950 项。getParameterSpec／两个 getKeySpec 只接受对应真实对象或其原型继承对象；普通／null 接收者抛可捕获 InternalError。同类方法跨实例共享，原函数 name、零 length 和 name 描述符保留；赋值抛 InternalError，删除返回 false 且方法身份不变。工厂所属类和参数登记使用私有弱引用，原型、属性定义及弱引用访问在库运行前捕获，不开放任意对象登记。这一批不代表全部 Java 属性描述符、其他方法接收者、Key 接口转换或函数反射已兼容；完整回归及平台状态见 ROADMAP.md。

core-45 再追加 45 项原输出，类型参考现为 995 项，既有 950 项输入和期望逐项不改。两个 getKeySpec 的基础 Key 参数区分 null、私有登记的实际密钥、普通 JS 对象、原生数组、其他已登记 Java 对象及原始值／函数；非法值按原 InternalError。重载数量与类型先于接收者原型检查，非法调用不会触发 Proxy 的 getPrototypeOf 回调；合法调用仍保留原回调及 Class 异常。弱引用和 Array.isArray 在库之前捕获，已创建对象的方法在内置方法改写后仍保持原结果。

core-46 的 KeyObjectCases.json／KeyReaderWrapped.json 单独保存 208 项默认／原包装输出和输入摘要；既有 995 项不改。86 项原生对象及基础参数输入由修复前 52 项一致到 80 项一致；另 122 项覆盖 29 种内置原型及普通继承对象、自定义 Symbol.toStringTag 和 Key getter，修复前 88 项一致、修复后全部一致。实际 JSC 及完整阅读复用 202 项已实现输入；六项 Error／Promise 实例与 Proxy 差异保持 productionImplemented=false，不伪造通过。

检查使用库运行前捕获的只读内置槽操作，识别已测 Date／RegExp／String／Number／Boolean／Symbol 包装值、Map／Set／WeakMap／WeakSet、ArrayBuffer／DataView／typed array。原型本身与普通继承对象有不同原输出：已测 Date／包装值／集合及 Error 原型被拒绝，Symbol／缓冲区／Promise／typed array 原型允许继续 Class 转换；Object.create 的普通对象不因原型名称被拒绝。不读取用户 toStringTag／Key getter、不消费 Promise 或迭代器。实际原包装在 Class 转换失败前不触发两个 Key getter，默认 JVM 的调用次数及异常不同，期望独立保留。完整阅读验证 getter 零调用、集合及字节不变、参数编码快照和不同两章恢复；完整 Java 类型、其他原生对象／Proxy 与 Android 平台仍须对照，不能换算书源兼容百分比。

core-47 的 ClassObjectCases.json／ClassReaderWrapped.json 独立保存 210 项原默认／包装输出和输入摘要；生产实际 JSC 复用 205 项，修复前 9 项一致、修复后全部一致，既有 995 类型／208 Key 输入和期望不改。已测无公开构造函数的九个具体／工具类为 KeyFactory、SecretKeyFactory、Cipher、Mac、AlgorithmParameters、java.util.Base64、Arrays、android.util.Base64、StandardCharsets。前五类的单个真实实例或其原型继承对象可用于类调用，返回原型链中的原包装实例；new、非法数量／类型、其他类对象及伪造 getClass／__javaClass 属性抛普通 InternalError。instanceof 仅接受直接登记的真实实例，继承对象或类本身为 false；工具类没有可接受的实例。

所属类登记、弱引用读取／写入、原型操作和属性定义保持私有并在库之前捕获；不读取用户类型 getter。已测 Proxy 原型回调在合法转换时执行一次，new 或多参数路径不执行；内置方法改写后已创建实例仍可转换。完整阅读验证原构造错误保留 uncertain／正文阶段、五类身份、参数编码快照及不同两章解密，后续原生对象容量不能被普通错误 catch 隐藏。另五项真实原 Java 对象不能用作 Proxy 目标的行为明确 productionImplemented=false；不据此声明所有 Proxy／抽象类／接口、完整类属性／原型或 Android 运行已兼容。

core-48 单独保存 ProxyObjectCases.json／ProxyReaderWrapped.json 的 120 项原默认／包装输出。118 项生产实现从修复前 66 项一致到全部一致；原已测 Java 对象不能作为 target／handler，真正 Symbol 包装对象也被拒绝，Symbol.prototype 和普通继承者允许。类型判断只用私有 Java 登记和捕获的只读 Symbol 槽，不读取用户属性或用原型名称猜测。Proxy／revocable 创建的代理只在私有弱引用中登记，Key 重载在 Array.isArray 之前识别撤销代理，保留原 InternalError 与零 get／getPrototypeOf 回调；revocable 的 name／length／描述符和别名路径按原输出。

内部字符串／整数／数组／正则／包／导入桥使用初始化前捕获的 NativeProxy，书源修改全局 Proxy 不改变这些真实 Java 方法。旧 995 类型及 Key／类调用的脚本和默认／包装输出逐项不改；只更新已实际补齐的 productionImplemented 标志。Key 生产复用从 202 项扩为 204 项，四项 Error／Promise 实例差异保持未实现；类调用的五项 Java Proxy 目标拒绝补齐，全部 210 项复用原输出。另两项原 Rhino 普通对象代理可直接调用／new 而当前 JSC 不接受的差异显式未实现；完整陷阱、原型、属性、跨 Realm、Java／Android 和平台范围仍不能据此认定完成。

core-49 对 Error／Promise 仅采用系统真实品牌判断：BrandObjectCases.json／BrandReaderWrapped.json 固定 76 项实际原默认／包装输出，覆盖实例、原型、普通继承对象、修改原型、getter 和原生异常；默认与包装的 18 项差异分别保留。原包装和本机 macOS 12 JSC 的 Error.isError／Promise.isPromise 均实测为 undefined。生产预先捕获系统实际提供的函数；64 项 Error、12 项 Promise 检查按真实接口可用性执行，缺少时显式输出 UNVERIFIED，不把这些分支算作通过。旧 995／208／210／120 项输入、期望及标志逐项不改，四项旧 Key 仍保持未验。

WebKit 官方 [Error 引入提交](https://github.com/WebKit/WebKit/commit/14d4f53e8d772aa49d29bbf4381608a86c6944d1) 与 [Promise 引入提交](https://github.com/WebKit/WebKit/commit/a3250c92026a3f8b4599037aaf1eed7babdce062) 分别提供内部类型判断；实际当前实现只检查 ErrorInstance／JSPromise，不读取脚本属性。Promise 在引入时默认 false，并保留特性开关，源码存在不代表目标系统启用。缺少接口时不以原型链、toStringTag、then、constructor 或只登记构造结果猜测，不修改系统开关或 Promise 状态；现代平台、完整阅读和 iOS 27 仍须独立验证。系统已有标准 API 暴露差异也不据此认定与 Rhino 完全一致。

该开发参考运行真实 JDK 对象；Android SDK 36／Context／Okio 仅绑定类名元数据，64 项缓存绑定只覆盖原匹配器的单线程 get／put／淘汰，不验证 AndroidX 并发。未执行完整 RhinoScriptEngine、ART、Android 密码提供器、协程中断、登录或文件宿主。它不是 Android 全量验收。

String 的已测方法按 UTF-16 code unit 执行。Java trim 只去掉不大于 U+0020 的首尾字符，不能使用 JS trim 丢掉 NBSP／BOM；hashCode 使用有符号 32 位的 31 倍累加。substring 的小数索引按 Rhino 截断，完整范围返回自身，原越界／null 转换可由规则 catch。indexOf 的普通 JS Number 选择 int code point，包装 Integer 却按已测 Rhino 重载选择 String；未配对代理字符也保留原 code unit。replace 是字面量替换，美元和反斜线不当作正则模板；空目标在每个 UTF-16 边界插入。toUpperCase／toLowerCase 的完整 Unicode／Locale、int[]／StringBuilder 构造、valueOf 其他重载、其他静态方法和反射仍须后续对照，不用 JS 正则或全字符串小写转换证明 Java 等价。

core-50 的标准 JS String.normalize 按原 NativeString 的参数顺序和固定 Android Unicode 数据处理，原始 UTF-16 不经 Swift String 修复；方法及资源边界见 [规范化约定](string-normalization.md)。已测 Java String 实例的 toString／Symbol.toPrimitive 赋值抛普通 InternalError，捕获赋值操作使库改写 Reflect.set 不改变此路径；不据此声称全部实例属性／其他方法描述符或标准函数源码反射已兼容。76 项原输入、全部官方 Unicode 输出及完整阅读恢复分别核验，原未捕获探针保留。

Android 对照入口 `scripts/check-java-string-android-reference.py` 校验固定 [AOSP String.java](https://android.googlesource.com/platform/libcore/+/refs/tags/android-16.0.0_r1/ojluni/src/main/java/java/lang/String.java)，SHA-256／Git blob 见 JavaStringAndroidReference.lock.json。开发参考保留实际 java.lang.String 构造及原 Rhino 重载转换，只将 replace 分派到原 char／CharSequence 方法体；原 String 原生存储、char doReplace 和 StringBuilder 存储绑定 JDK。已确认 2 项桌面身份差异：Android 命中的 CharSequence 替换会创建新对象，即使单字符保持原文字；char 不变仍返回原对象。该入口不是 ART、Android Unicode 或全系统运行，其他方法／空对象原生身份不能据此宣称 Android 全部通过。

String 每 VM 最多 4096 个包装对象，单个输入／输出不超过 4194304 个 UTF-16 code unit，累计包装文本 16777216 个、累计已登记查找／替换／hash／trim 扫描 67108864 个；沿用正式脚本 VM 的时间限制。字面量替换在分配结果前核对大小。超限和未知方法即使被 catch，检测仍保留引擎证据；普通非法参数／越界保持原因待确认或由原规则恢复，不判整源失效。

codePointAt／codePointBefore 合并边界内有效的 UTF-16 代理对；codePointCount 与 offsetByCodePoints 按原字符边界计数和前后移动，未配对代理字符计一个，不经 Swift Unicode 规范化。compareTo 返回第一处不同 code unit 的差或长度差，不能替换为本地化排序；Rhino 的 Object 桥重载会拒绝 Boolean、undefined、普通 JS 对象和包装 Integer，普通 JS Number 可按 String 重载转换。这 56 项原输出包括空串、半个代理对、负偏移、小数／字符串索引、null／arity／越界与请求／倒序正文脚本，扫描复用累计 String 工作预算。

equalsIgnoreCase／compareToIgnoreCase／regionMatches 使用固定 AOSP `android-16.0.0_r1`／ICU 76.1／Unicode 16 的 BMP 简单字符映射。先比较原 char，再按 upper／lower 比较，不执行多字符展开或上下文／Locale 转换；土耳其字母、Sigma、长 s、Kelvin 等按原输出。AOSP 逐 char 比较，补充平面代理对不按桌面 JDK 的 code point 折叠。regionMatches 保留四／五参数重载、Rhino 转换、负长度和空值短路，非法参数为普通异常；未知静态方法及工作超限被 catch 后仍是兼容边界。

`Tests/ReaderTests/StringCaseReferenceCases.json` 保留 52 项原输出及 3 项 Android／桌面差异。`scripts/check-string-case-reference.py` 校验原 AOSP 方法／版本／许可，使用真实 Rhino 分派及 ICU4J 76.1，逐项核对全部 65536 个 BMP 的 upper／lower，并验证生成的静态运行表。原方法的 charAt／length 存储绑定 JDK，Character 简单映射绑定同版 ICU4J，参考不等于 ART。原数据与许可存于 `Vendor/UnicodeCase/`，只编译必要映射；无 JVM、在线词典或新运行依赖。实际 JSC 和完整生产检查复用同一组输入／映射摘要，生产请求头、区域比较、正文及身份两章另外验证。

strip／stripLeading／stripTrailing／isBlank 按固定 AOSP Character.isWhitespace 执行，与 trim／JS trim 分别保留。Android 显式保留 U+180E 为空白，排除 NBSP、FIGURE SPACE、窄不换行空格、BOM 和 NEL；不得仅套用当前 Unicode 分类。repeat 保留 Rhino int 转换、负数异常、零／空串与一次重复的引用身份；分配前检查 UTF-16 输出、累计文本／对象及工作预算。返回 Java String，原参数异常可以 catch，执行超限不能被 catch 隐藏。

`StringSpaceReferenceCases.json` 冻结 81 项实际原输出与 3 项 Android／桌面差异，返回数值 code unit 以保留未配对代理字符。锁定同版 StringUTF16／Character／Character.cpp，原方法体完整保留，原生非 BMP 方法已核实调用 ICU u_isWhitespace；JDK 仅绑定 String 存储／doRepeat，ICU4J 绑定原生非 BMP 判定。全部 1114112 个码点验证为 26 个原空白字符，其余包含全部补充平面都为 false；实际 JSC 重验全部判定摘要。输入／身份／失败、全码点参考和当前平台／正式生产验收仍分开记录。

`StringArrayReferenceCases.json` 固定 218 项实际 Rhino 数组／AOSP 复制方法输出，包括全部 BMP 字符的数组往返。toCharArray 返回固定长度的 char[]，读取 char 为数值、JSON 为单字符列表，保留代理对和未配对 code unit；构造／valueOf／copyValueOf 复制数组，后续写入不改变 String。getChars／getBytes 四参数原 void 返回 undefined；旧字节复制只取每个 char 的低八位，区别于 UTF-8。普通 JS 数组转换为临时 Java 数组，不回写原 JS Array，稀疏／越界／类型异常仍可 catch。旧字节构造保留 high-byte 的低八位；一／三参数普通 JS 数组构造的不明确重载不强行选择 byte[]。显式空／坏字符集参数仍为普通异常，六种标准 Charset 别名按已有原输出归一化，不误作默认 UTF-8。

char[] 的私有存储由系统 JavaScriptCore 的 JSStringRef 原始 UTF-16 缓冲区复制到其管理的 Uint16Array，不经 Swift String 转换，也不逐字执行 JS 循环；JSStringRef 在复制完成前保留，临时数组指针只在无其他 JSC 调用的 memcpy 中使用。外部仍为原 Java 数组代理，JSON 和数字键枚举显式返回普通 JS Array。私有宿主初始化后从全局删除，原生分配前另检查单次／累计容量和对象数；无效对象不能触发隐式 toString。原 218 项输出与 35 项预算断言保持不变，另检查原生输入／分配拒绝，以及累计容量恰好达到 16777216 时的 16 个独立数组快照、末项写入和属性描述。超出容量仍须报原宿主预算错误，不能用 CPU 超时替代，也不放宽 0.5 秒 watchdog。系统 C API 和临时指针的有效期见 [WebKit 原声明](https://github.com/WebKit/WebKit/blob/main/Source/JavaScriptCore/API/JSTypedArray.h) 。

`StringSplitReferenceCases.json` 固定 154 项原 String／Pattern fastSplit／真实 Rhino String[] 输出，保留 2 项 Android／桌面身份差异。split 的确定性路径是单个非元字符且非代理 code unit，或反斜线转义 `\?*+[](){}^$.|` 中的一个元字符；其余模式使用固定 Android ICU 内核与原 Java 上层拆分语义。默认／零 limit 去除尾部空项，负 limit 保留，正 limit 限制结果数且最后项保留余串。空输入返回含空 String 的数组，仅由分隔符组成的零 limit 输入返回同一空数组；非空数组／String 成员引用身份、固定长度／数字键、可变成员、JS Array 原型方法、null 和 UTF-16 保留原输出。String[] 是 Java 对象，不是 JS Array；成员为已登记 Java String，赋值保留原 String 对象或按 Rhino 转换字符串。identity hash／地址文本使用 VM 内标识，不声称等于 ART 的随机 identityHashCode；反射／线程仍明确缺口。

入口 `scripts/check-string-split-reference.py` 校验同版原 String／Pattern 的 SHA-256 与 Git blob，提取完整 fastSplit／String.split 方法及原许可；JDK 仅绑定 String 存储／substring 和 Character.isSurrogate，不用桌面 Pattern 代替 Android ICU。输入中的未配对 code unit 通过 JSC JSON／eval 传输，对照实际 JSON 转义值，防止 Foundation 测试桥在 UTF-8 转换时先行修复字符。此对照不证明 Android ART、原生 ICU 全部正则或 Swift 对任意未配对 String 返回值的跨边界行为。数组沿用单次／累计／对象预算，分配前检查结果数，分隔扫描／序列化／赋值计入字符串预算；普通参数／成员／越界可 catch，已明确缺口和资源超限保持引擎证据。

完整正则的开发参考为 `scripts/check-string-regex-android-reference.py`，输入与原输出固定于 `StringRegexReferenceCases.json`。同一固定 Android 16 标签的 29 个 Java／JNI／辅助文件锁定 SHA-256 与 Git blob；Pattern／Matcher／MatchResult／PatternSyntaxException／ASCII 仅迁移包名，原 String 五种正则方法体及原 native 匹配／状态方法保持不变。JNI 导出由 javac 原声明生成并调用原函数；JniConstants 仅调整异常类的包名查找。ICU 76.1 官方归档的大小和 SHA-256 固定，缓存中全部 118 MB 原源码／Unicode 数据逐文件与归档比较，15 个 AOSP 正则实现文件另核对 Git blob。修改过的缓存拒绝继续，不覆盖为“通过”。

参考使用 macOS 的 clang／make 和开发 JDK 17，首次 `--download` 下载固定依赖、在 `.tmp/string-regex-reference/` 编译原 ICU 静态库及 JNI 动态库，全部原文件保留许可；该参考库不进入 iOS 运行链。JDK 绑定 String 存储／普通集合、Cleaner 分配释放及 JNI；元数据明确为 SDK／targetSdk 36，仅启用原两项 Android 14+ 兼容开关 247079863／288845345，其他开关拒绝执行。日志适配保留原 CHECK 的失败中止。CharsetICU 只作为原 JniConstants 初始化需要的类标识，不执行字符集方法。不运行书源、网站、账号、文件宿主或平台 UI。

261 项匹配／替换／拆分／捕获／区域／异常的真实 Rhino 输入保留 38 项 Android／桌面差异，包括 Unicode 数字／空白／大小写、Unicode 16 新字符、无界后行断言、原语法错误和不支持标志；异常类别也冻结。已有 154 项 fastSplit／String[] 原输入通过同一完整 JNI 参考，未改原身份／数组断言。桌面输出不作为 Android 期望。此参考仍不是 ART／整个 Android 应用／iOS 生产桥；生产桥、CPU／内存限制、阅读及设备验收的进度只见 ROADMAP.md。

六种 StandardCharsets 的 getBytes 在 JS 内按原编码规则处理 UTF-16，避免经过 Swift String 丢失未配对字符：UTF-8／ASCII／Latin1 替换坏代理字符为 `?`，UTF-16 使用 U+FFFD，UTF-16 的空串不产生 BOM。其他已有系统编码仍沿用既有原生路径，未据此宣称全部字符集等价。每 VM 字符串数组单次数量不超过 1048576、累计容量不超过 16777216、对象不超过 4096，标准字节输出分配前计数，扫描复用 String 工作预算；超限不能被 catch 隐藏。char[] 的反射／线程等待仍是明确缺口；身份文字仅表示对象身份，不提供 ART identity hash 相等保证。原 AOSP getChars／四参数 getBytes 和 bounds 方法体保留；构造、toCharArray、getCharsNoCheck 和编码的 JDK 绑定只作开发参考，不冒充 Android 运行时。

Integer 对象与文本限制为每 VM 4096 个及每次 65536 个 UTF-16 字符；小整数 valueOf 重复读取不创建新对象。超限和未实现对象方法即使被 catch 仍保留引擎证据。字体 Map 读取返回 Integer／String 对象，原 key 的 Java 类型与引用身份保留；不通过统一转 JS Number 冒充 Java 类型。

```bash
bash scripts/check-java-types-host.sh
python3 scripts/check-java-types-reference.py --download --java-home /absolute/path/to/jdk
python3 scripts/check-java-string-android-reference.py --download --java-home /absolute/path/to/jdk
python3 scripts/check-string-case-reference.py --download --java-home /absolute/path/to/jdk
python3 scripts/check-string-space-reference.py --download --java-home /absolute/path/to/jdk
python3 scripts/check-string-array-reference.py --download --java-home /absolute/path/to/jdk
python3 scripts/check-string-split-reference.py --download --java-home /absolute/path/to/jdk
python3 scripts/check-string-regex-android-reference.py --download --java-home /absolute/path/to/jdk
python3 scripts/generate-string-case.py
```

第一个入口直接编译生产类桥、密码模块、ReaderCharset 和实际 JSC，当前旧工具链可运行；字符编码使用生产实现，请求构造仍是脚手架，不代替完整 ScriptRuntime。第二个入口重跑原版输出，只下载固定开发测试依赖。完整阅读与 iPhone 编译使用现代工具链，状态见 ROADMAP.md；本机桥／JDK 参考通过不等于 Android 全应用、全部网站或 iOS 27 真机验收。

参数对象的 99 项自产输出位于 ParametersObjectCases.json，原版复验使用同一参考脚本的 `--parameters-objects`；生产及本机签名检查共享 ParametersObjectChecks。覆盖四种 IV、GCM tag／格式／默认值、OAEP 六摘要编码／独立 MGF／标签／引用身份、坏 DER、失败后重试、单次初始化、读写快照和 Cipher 互操作，另有调用／对象／16 KiB 编码与标签预算检查。完整阅读检查从 Cipher 读取、编码、重建和复用参数解密两个不同章节，并保留坏数据待确认／Provider 兼容失败的实际阶段。

`bash scripts/check-java-types-host.sh` 另输出六组原生 OAEP 密文到 `.tmp/java-types-host-checks/native-oaep-cases.json`，反向验证入口为 `python3 scripts/check-java-types-reference.py --java-home /absolute/path/to/jdk --native-oaep .tmp/java-types-host-checks/native-oaep-cases.json`；仅自产测试密钥，不进入应用数据。

固定 ICU 76.1 的私有运行桥接通 String 正则方法，以及 Pattern 编译／flags／quote／matcher／split、Matcher 匹配／区域／边界／捕获／重置／替换。261 项原输出及原 154 项拆分不变，追加 12 项真实原状态输出及 3 项平台差异，覆盖默认 fastSplit 忽略 Pattern 标志、原 flags、引用身份、边界和重置。toMatchResult 的捕获快照、usePattern 与 Matcher.toString 按追加 19 项原输出接通；合计 292 项正则／状态输出保留 46 项桌面差异。其余方法（如 MatchResult 对象身份／Stream／函数重载／StringBuilder append）仍明确报引擎边界，不宣称完整 Java 类型已实现。原始 UTF-16、固定数据／许可、原生步骤／内存／截止时间与分层验收见 [Android 正则运行桥](android-regex-runtime.md)。
