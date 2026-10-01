# 加密对象与原版对照

固定上游为 source-rule-contract.md 中的 Legado 提交。核验 Git blob：JsEncodeUtils `bdba435f7a5722c424884d06ebe3b2e7ee9cd704`、SymmetricCryptoAndroid `c98eb68d4f067edc5221c800cfb8701fd8a1f77b`、AsymmetricCrypto `2d9724f8ccdc0c480c2556fb0b7129d7cda2d5c8`、Sign `8c671d920acf1275c4a1049dd4184a7cf44748ce`；原依赖 Hutool 5.8.22。

`createSymmetricCrypto` 接受 transformation 与 UTF-8 字符串／有符号字节数组密钥、可选 IV；null 密钥产生单对象稳定的随机密钥。对象提供 encrypt／encryptHex／encryptBase64、decrypt／decryptStr、setIv、getSecretKey，以及 getCipher 的 IV／算法／块长度读取。AES、DES、DESede、Blowfish 使用系统 CommonCrypto；ECB、CBC、CFB、CFB8、OFB 和 AES CTR，支持 NoPadding、PKCS5／PKCS7、ZeroPadding 和 ISO10126Padding。AES GCM 使用 CryptoKit，128 位 tag 附在密文后，IV 长度 12 至 32；Android GCM 参数及提供器行为需单独验收。

字符串密文按固定 String.isHex 检测，空串和奇数位十六进制沿用原 HexUtil 行为，其他字符串经原兼容 Base64 解码；字节数组不二次解码。DES／DESede 密钥使用首 8／24 字节及奇数奇偶校验。CBC 等模式未配置 IV 时，加密产生随机 IV，decrypt 仍需要显式参数，不偷偷使用先前 IV；getCipher().getIV() 返回实际使用的 IV。UTF-8 解密无效字节采用替换字符。

原 AES／DES／3DES 方法名均接入对象。保留固定源码中 `aesEncodeToString` 实际解密、`aesEncodeArgsBase64Str` 的 key／iv 实际用 UTF-8、3DES Args 仅解 Base64 密钥而 IV 使用 UTF-8 的历史行为，不依据注释改写签名。

`createAsymmetricCrypto` 提供 RSA PKCS1、NoPadding 和 OAEP SHA1；默认公钥方向，包括私钥加密／公钥解密。默认生成临时 1024 位密钥对以对齐 Hutool；不向钥匙串写入对象密钥。setter 输入是 PKCS8 私钥／X509 SPKI 公钥的 DER 字节；字符串按原行为使用 UTF-8，不擅自解 PEM／Base64。支持显式分块尺寸；未设置时按原 AsymmetricCrypto 整次处理。`createSign` 提供 SHA1／224／256／384／512 with RSA、NONEwithRSA 的 sign／signHex／verify，密钥格式同上。EC、DSA、SM 系列、OAEP SHA256 的 MGF 参数及 Java Cipher／随机数／流对象仍有具体边界，未知算法明确拒绝。

单次输入最多 1 MiB，一次 JS 最多 32 个对象、128 次宿主调用、16 MiB 参数总量，DER 最多 16 KiB。密钥、密文和原文不记入公共日志；参数／密文错误保持原因待确认，不能判定书源配置错误或网站失效。未知算法和未实现方法才归为明确兼容边界。

参考执行器运行校验和固定的 Hutool JAR，180 项覆盖四种算法、五种模式、三种填充与空／块／Unicode 输入，包括 8 项非对齐失败；另有原 RSA 双向密文与 SHA256 签名。SunJCE 拒绝 Hutool 将完整 transformation 放在 AES／Blowfish SecretKey 算法名中的行为，参考向量显式使用算法名密钥，保留这一差异。这是实际 Hutool 密码运算对照，不能称为 Android 密钥工厂或全对象差分。RSA 密钥是自产测试数据，不是用户凭据。

现代阅读回归运行生产 JS 对象、旧别名和两章解密。重新核对 JVM 向量使用 `python3 scripts/check-crypto-reference.py --download --java-home /absolute/path/to/jdk`；JAR 只在 `.tmp/crypto-reference/`，不进入 iOS。原生验证、生产 JS 回归、iPhone 构建与 Android／真机验收分别记录在 ROADMAP.md。
