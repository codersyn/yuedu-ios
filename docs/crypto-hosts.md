# 加密对象与原版对照

固定上游为 source-rule-contract.md 中的 Legado 提交。核验 Git blob：JsEncodeUtils `bdba435f7a5722c424884d06ebe3b2e7ee9cd704`、SymmetricCryptoAndroid `c98eb68d4f067edc5221c800cfb8701fd8a1f77b`、AsymmetricCrypto `2d9724f8ccdc0c480c2556fb0b7129d7cda2d5c8`、Sign `8c671d920acf1275c4a1049dd4184a7cf44748ce`；原依赖 Hutool 5.8.22。

`createSymmetricCrypto` 接受 transformation 与 UTF-8 字符串／有符号字节数组密钥、可选 IV；null 密钥产生单对象稳定的随机密钥。对象提供 encrypt／encryptHex／encryptBase64、decrypt／decryptStr、setIv、setParams、setMode、update／updateHex、getSecretKey 和实际共享状态的 getCipher。AES、DES、DESede、Blowfish 使用系统 CommonCrypto；ECB、CBC、CFB、CFB8、OFB 和 AES CTR，支持 NoPadding、PKCS5／PKCS7、ZeroPadding 和 ISO10126Padding。AES GCM 使用 CryptoKit，128 位 tag 附在密文后，IV 长度 12 至 32；Android GCM 参数及提供器行为需单独验收。

getCipher 保留对象身份，提供已登记 Java Cipher 的 init／update／doFinal／updateAAD 和读取方法。外层每次加解密或 setMode 会重新初始化这一对象，清除先前消息，结束后的状态仍能通过底层使用。setParams 接受 null、IvParameterSpec 或 GCMParameterSpec，setIv 支持已测字节／IV 对象；参数修改不改变当前 Cipher 的 IV，只影响下一次外层初始化。getSecretKey 是稳定对象，读取编码返回新数组，可用于 Java Cipher；完整 transformation 密钥名的提供器差异仍单列。六种标准 Charset 可用于文本加密和 decryptStr。ZeroPadding 在外层补零／去零，底层 transformation 为 NoPadding；直接 doFinal 不替外层补零。updateHex 对底层 null 输出保持原失败，不返回空字符串冒充成功。

CipherMode 的 encrypt／decrypt／wrap／unwrap 提供 name／ordinal／getValue、values／valueOf，共用已实现 Cipher 的对应操作。setRandom(null) 使用默认随机源，非 null SecureRandom 和流重载继续报告具体边界。52 项原 Rhino／Hutool／JDK 对照包含共享状态、参数时机、失败后初始化、四算法 ZeroPadding、六 Charset、GCM 重初始化和对象 init。GCM 使用相同 key／nonce 的重复加密初始化按实测 SunJCE 拒绝，修改 nonce 可重新使用，Android 提供器须另验。

init(String, SecretKey) 更换算法和密钥，创建新 Cipher，之前取得的 Cipher 与 Key 快照仍保持独立。返回工厂自身，getSecretKey 返回传入的同一 Key 对象；null／短密钥可先保存，实际密码初始化时失败，不能继续用旧密钥。参数随新 wrapper 清空，空算法／不匹配的 Java 参数类型在替换前失败；不支持的算法仍为引擎边界。原 Hutool 的 ZeroPadding 标志在后续普通 init 中不会清除，已按实际原输出保留。新 Cipher 计入每 VM 的 32 个对象预算，catch 不能吞掉超限。JCA 提供器选择和其他失败后 getter 行为仍须 Android 差分。

字符串密文按固定 String.isHex 检测，空串和奇数位十六进制沿用原 HexUtil 行为，其他字符串经原兼容 Base64 解码；字节数组不二次解码。DES／DESede 密钥使用首 8／24 字节及奇数奇偶校验。CBC 等模式未配置 IV 时，加密产生随机 IV，decrypt 仍需要显式参数，不偷偷使用先前 IV；getCipher().getIV() 返回实际使用的 IV。UTF-8 解密无效字节采用替换字符。

原 AES／DES／3DES 方法名均接入对象。保留固定源码中 `aesEncodeToString` 实际解密、`aesEncodeArgsBase64Str` 的 key／iv 实际用 UTF-8、3DES Args 仅解 Base64 密钥而 IV 使用 UTF-8 的历史行为，不依据注释改写签名。

`createAsymmetricCrypto` 提供 RSA PKCS1、NoPadding 和 OAEP SHA1；默认公钥方向，包括私钥加密／公钥解密。默认生成临时 1024 位密钥对以对齐 Hutool；不向钥匙串写入对象密钥。setter 输入是 PKCS8 私钥／X509 SPKI 公钥的 DER 字节；字符串按原行为使用 UTF-8，不擅自解 PEM／Base64。支持显式分块尺寸；未设置时按原 AsymmetricCrypto 整次处理。`createSign` 提供 SHA1／224／256／384／512 with RSA、NONEwithRSA 和 MD5withRSA 的 sign／signHex／verify，密钥格式同上。

ECDSA 签名接入 Security，CryptoKit 用于从私钥标量恢复公钥点；支持 P-256／P-384／P-521、SHA1／224／256／384／512 with ECDSA 和 NONEwithECDSA。默认生成 P-256 临时密钥，不写入 Keychain；私钥导入 PKCS8，公钥导入 X509 SPKI。私钥／公钥 setter 各自修改对应密钥，不自动改写另一端。导出为固定 SunEC 参考执行器的 DER 编码；密钥对象提供 getEncoded／getAlgorithm／getFormat，取得的对象保存读取时的快照，每次 getEncoded 返回新字节数组。工厂对象另提供 getPrivateKeyBase64／getPublicKeyBase64。

NONEwithECDSA 直接签原始摘要，不再次哈希；最多 64 字节，对齐已实际执行的 SunEC 提供器边界，Android 提供器仍需单独验收。畸形 DER 签名抛加密失败，合法但不匹配的签名返回 false；错误密钥、编码或密文的来源不能只凭异常确定，检测保持原因待确认。未知曲线／算法和已核实但未实现的原对象方法明确报告兼容边界。Java Cipher 的常用对称／分段／AAD、密钥工厂、Signature 与 MessageDigest／Mac 已按 [明确类桥范围](java-types.md) 接入；其余 Cipher／Signature 重载、其他参数／随机数／流对象、其余 Charset 与 encoder／decoder、ECIES／其他曲线、DSA／SM、Hutool OAEP 其余变体、SHA3／SHA512 截断摘要运算仍未完成，不提供空成功结果。

MD5withRSA 按 [RFC 8017 的 PKCS#1 v1.5 编码](https://www.rfc-editor.org/info/rfc8017/) 构造含 MD5 OID／NULL 的 DigestInfo，使用系统已有 MD5 与 RSA type-1 签名原语；不对原摘要字节直接执行 NONEwithRSA。32 项新增原 Rhino／Hutool／JDK 输出覆盖确定性字节、空／Unicode／六 Charset、分段／共享／替换、输出缓冲区、修改数据／签名及请求头；Hutool 和 Java Signature 使用同一实现。原 NONEwithRSA 空输入保护保留，Android 提供器仍须独立验收。

对称 Cipher 的 WRAP_MODE／UNWRAP_MODE 与 wrap／unwrap 封装真实 Key 编码；SECRET_KEY 重建 SecretKeySpec，PUBLIC_KEY／PRIVATE_KEY 通过已登记 RSA／EC KeyFactory 检查 DER 后重建公私钥。算法／格式／编码快照可交给既有 Cipher 或 Signature，未知密钥工厂明确报告边界。49 项新增原 JDK 输出包含七种变体、RSA／EC 公私钥、参数复用、错误模式／类型／数据和 GCM 重复 nonce；Hutool.setMode 的五项原共享对象输出与生产两章解封密钥测试一并检查。错误数据保持原因待确认，未知工厂为兼容失败；流、其余密钥工厂与 Android 提供器另行验收。

Java Cipher 的 RSA 路径复用系统 RSA，接通 PKCS1／NoPadding／OAEP SHA1 的公私钥与单块消息状态，分别校验普通和密钥封装模式。64 项原 JDK 输出及原 OAEP 密文验证分段、空输入、容量／失败重试、模式失效及 RAW 前导零；RSA 私钥封装 AES 密钥、对应公钥解封并解密两章进入生产回归。此路径不改变 Hutool 现有整次／显式多块处理；Java Cipher 的 OAEP 参数与独立 MGF 扩展见 [Java 类桥](java-types.md)，Hutool 的其余变体／随机源／流和 Android 提供器仍须继续补齐，明确报告边界。

签名工厂的 getSignature 返回稳定的 Java Signature 实例，最初未初始化；setSignature 可替换或置 null，旧实例仍保留自己的状态。Hutool sign／verify 每次用工厂当前密钥重新初始化选中实例，完成后保留其签名／验签状态；不同工厂可以共享一个实例。取得的密钥快照可传给 Java initSign／initVerify／KeyFactory 或另一工厂的 Key setter。未知参数／证书／流重载仍显式报告边界。测试在固定 Rhino／Hutool 实际执行 19 项对象互操作；参考主机仅适配固定 Kotlin 子类的 DER setter，其余状态和密码运算由原 Hutool／JDK 执行，不能称为完整 Android 对象差分。

sign／signHex 的 `(String, Charset)` 重载已接通 StandardCharsets 的 US-ASCII、ISO-8859-1、UTF-8、UTF-16、UTF-16BE、UTF-16LE。原版 37 项新增对照验证空／ASCII／中文与补充字符、六种编码及非法普通字符串参数，RSA 签名逐字节比较，ECDSA 交叉验签。ReaderCharset 与生产请求共用编码；ASCII 高位字节替换与 UTF-16 损坏代理对消耗范围沿用实测原 JDK 输出，Android 其他字符集仍单列。

单次输入最多 1 MiB，一次 JS 最多 32 个对象、128 次宿主调用、16 MiB 参数总量，DER 最多 16 KiB。密钥、密文和原文不记入公共日志；参数／密文错误保持原因待确认，不能判定书源配置错误或网站失效。未知算法和未实现方法才归为明确兼容边界。

参考执行器运行校验和固定的 Hutool JAR，180 项覆盖四种算法、五种模式、三种填充与空／块／Unicode 输入，包括 8 项非对齐失败；另有原 RSA 双向密文与 SHA256 签名，以及三种曲线、六种签名算法、空／ASCII／中文输入的 54 项 ECDSA 向量。ECDSA 签名包含随机数，只比较交叉验签，不要求重新生成逐字节相同的签名。SunJCE 拒绝 Hutool 将完整 transformation 放在 AES／Blowfish SecretKey 算法名中的行为，参考向量显式使用算法名密钥，保留这一差异。这是实际 Hutool 密码运算对照，不能称为 Android 密钥工厂或全对象差分。所有测试密钥为自产数据，不是用户凭据。

现代阅读回归运行生产 JS 对象、旧别名和两章解密。重新核对 JVM 向量使用 `python3 scripts/check-crypto-reference.py --download --java-home /absolute/path/to/jdk`；JAR 只在 `.tmp/crypto-reference/`，不进入 iOS。原生验证、生产 JS 回归、iPhone 构建与 Android／真机验收分别记录在 ROADMAP.md。

独立验证入口为 `bash scripts/check-signature-host.sh`，直接编译生产加密模块、ReaderCharset 和 JS 桥，复用完整阅读回归的 SignatureChecks／SymmetricObjectChecks／ParametersObjectChecks；请求构造仍是脚手架，不等同于完整 ScriptRuntime。检查覆盖 54 项原签名、6 项生成密钥、88 项原签名／Charset／MD5RSA、52 项 Cipher 与 99 项参数对象互操作、密钥快照和失败／预算路径。RSA 默认临时密钥检查需要本机 Security 服务，不读写用户凭据。重新核对对象参考使用 `python3 scripts/check-java-types-reference.py --java-home /absolute/path/to/jdk --signature-objects` 、`--symmetric-objects` 或 `--parameters-objects`。Cipher 测试主机沿用已有明确算法名 SecretKey 的 SunJCE 适配，不证明原 Android factory 的完整 transformation 密钥名。输出的 60 项自产签名位于 `.tmp/signature-host-checks/native-signatures.json`，原版反向验签入口为 `python3 scripts/check-crypto-reference.py --java-home /absolute/path/to/jdk --native-signatures .tmp/signature-host-checks/native-signatures.json`。实际检查、完整阅读／设备构建和 Android／真机验收分别记录，后者未运行不能冒充完成。
