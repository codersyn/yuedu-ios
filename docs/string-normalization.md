# String.normalize 的原规则与验证

固定 [Rhino 1.8.1 NativeString](https://github.com/mozilla/rhino/blob/Rhino1_8_1_Release/rhino/src/main/java/org/mozilla/javascript/NativeString.java) 的 normalize 为零 length 方法，普通 prototype 属性可写、不可枚举、可配置。无参数或第一个参数 undefined 时，先检查接收者并转换字符串，再使用 NFC；显式格式参数则先按原 ToString 转换并验证 NFC／NFD／NFKC／NFKD，再转换接收者。非法格式保留 RangeError，不能套用当前 JSC 的接收者优先顺序。方法不可构造，无 prototype 属性，new 不得提前读取格式 getter。

固定 [AOSP android-16.0.0_r1 Normalizer](https://android.googlesource.com/platform/libcore/+/refs/tags/android-16.0.0_r1/ojluni/src/main/java/java/text/Normalizer.java) 使用 Android ICU Normalizer2；目标数据为已有固定 ICU 76.1／Unicode 16.0，不依赖本机系统 ICU 或 Foundation 版本。原脚本的参数／副作用用实际原包装核对，文本用 [Unicode 官方同版本数据](https://www.unicode.org/Public/16.0.0/ucd/NormalizationTest.txt) 核对；桌面 JDK 输出不代替 Android 新字符的数据。

实施范围为标准 JS String.prototype.normalize、私有原始 UTF-16 桥和必要 Java String 转换失败路径。接入前已复现 58 项中的 7 项 JSC 顺序／错误差异，扩大对象转换还发现 Java 字符串 toString／Symbol.toPrimitive 赋值原本应抛 InternalError。完整 Java 描述符、函数源码反射、共享域和其他标准对象仍单独验收，不能因这一方法通过而宣称整体完成。

实现沿用原 0.5 秒 CPU 边界；私有接口只接收原始 JS String 与已验证的格式编号，不读取用户属性。输入／输出通过 JSStringRef 原始 UTF-16 缓冲区传递，不经 Swift String／JSON 修复代理字符。预先捕获 slice／concat 的原 ToString 和属性定义操作，书源自己的原型修改仍按原代码执行；Java String 的已测 toString／Symbol.toPrimitive 赋值保持原 InternalError，其他属性行为不扩大。

单次输入／输出各 4194304 个 UTF-16 单元、每 VM 累计输入／输出 16777216 个、4096 次调用；ICU 原生分配使用既有私有资源边界。错误参数、空串、未配对代理字符、长度预检、输出扩展、累计容量、catch 后预算及完整两章分别检查。76 项原默认／包装与输入摘要固定；原未捕获的四项 Java 赋值探针独立保留，正式夹具在规则中捕获该错误，不删除原观察。

入口 `python3 scripts/check-string-normalization-reference.py --java-home /absolute/path/to/jdk-17 --download` 校验原源码 SHA／Git blob 及数据锁，然后复核默认／包装输出。`bash scripts/check-string-normalization-host.sh` 核对四种格式／五列的 399300 次转换、全部未列出 Unicode 码点的 4388108 次身份转换及无效指针／容量；已纳入完整阅读脚本。Swift／JSC 另批量核对全部 19965 行的 399300 次输出。官方数据原字节与许可证保留，仅用于测试，不进入 App 运行资源；原 CPU 和既有夹具不改。平台及完整流程状态见 ROADMAP.md，整体 Java／Android／iOS 验收仍未完成。
