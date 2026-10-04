# 字体解析与原版对照

字体宿主依据固定历史 [QueryTTF.java](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/model/analyzeRule/QueryTTF.java) 、JsExtensions 的 queryTTF／replaceFont 和 StringExtensions 的 toStringArray。三个源的完整 Git blob／SHA-256 固定在 Tests/ReaderTests/FontReference.lock.json；参考源码和固定 Kotlin／Rhino／Gson 只在开发缓存编译，不进入应用运行链。

38 个自产 TTF 二进制和 21 项替换输出先由原解析器、原 Kotlin 函数生成；全部 65536 个缩放值的原 Java Float.toString 文字以摘要固定。额外 52 项实际 Rhino 字体调用固定公开 Map 的键类型、int 参数转换、Java 返回对象／身份、toString／charAt 方法、文本和 Boolean 重载；1 项动态修改仍须明确报引擎边界。检查入口：

```bash
bash scripts/check-font-host.sh
python3 scripts/check-font-reference.py --java-home /absolute/path/to/jdk17
```

原生模块读取 name／head／cmap／loca／maxp／glyf，按原版 cmap 0／4／6、短／长 loca、简单相对坐标和复合分量文字建立查询表；其他 cmap 格式按原版忽略。格式 4 的 glyphIdArray 加 delta、格式 6 保留零索引、重复 cmap、轮廓跳过条件和同形反查顺序均保留原输出。原版复合缩放读成无符号值且未设置的缩放为 0.0，本实现保持该历史语义。

java／source 的 queryTTF 接受字符串或已有 byte[]；空／非字体输入按原类型返回 null 或数据错误。绝对 HTTP／HTTPS 字符串保留原请求选项，二进制下载共用源头、Cookie、concurrentRate、8 次／30 秒／8 MiB 脚本网络预算。不会先解码成文本再获取字体字节；二进制 WebView 未接通时明确报引擎边界。queryBase64TTF 复用原 queryTTF 默认缓存语义。

每个源阅读会话有内存字体缓存，按原 SHA-256 输入键和最多 4 项访问顺序复用；useCache=false 返回独立新对象。缓存另外限制 32 MiB，单次脚本对象限制 64 个／64 MiB，不写磁盘。原 Android 缓存为应用共享，当前隔离缓存不据此声称跨来源对象身份完全等价。

字体对象的 getGlyfById／getGlyfIdByUnicode／getGlyfByUnicode／getUnicodeByGlyf／isBlankUnicode 接通真实字形与映射。replaceFont 使用原代码点遍历、零索引、原空白表和 filter 语义，保持 BOM、结合字符和补充平面；未配对 UTF-16 的完整往返仍为平台边界。

公开字体 Map 接通已对照的 get／containsKey／containsValue／size／isEmpty 读取，包括 Integer／String 包装键和值。原 Rhino 普通 JS 数字是 Double，不能读取 Integer 键；不能把 .get(65) 当成 getGlyfIdByUnicode(65)。字形和 replaceFont 返回 Java String，Map 数值返回 Integer；重复读取保持原对象身份，getGlyfById 每次返回新字符串。Map 修改／遍历、完整类方法及反射仍有明确缺口，不以排序字典或强制整数转换冒充原 HashMap；模块整体保持进行中。

字体字节上限为 8 MiB；解析上限为 4194304 次映射／轮廓操作和 8 MiB 轮廓文字。现有 byte[] 的 1 MiB 预算保持。replaceFont 文本与宿主输出限制为 8 MiB；超限为引擎边界，缺少表／索引／轮廓字节及非字体网站响应保留原因待确认，不能证明网站永久失效。

本机通过原生解析、原 Kotlin／Rhino 对照和实际 JSC 字体桥；私有 CI 37169967080 对 79f8423 通过完整生产两章、网络选项／缓存／失败分类、包装 String 输入／byte[]／返回对象方法与 catch、实际 WebKit、已测阅友及 iPhone 构建，仅既有 11 处测试警告。公开对象／Map 仍有缺口；Android 平台、全部字体文件、账号及 iOS 27 真机验收单独保留未验证。只用自产数据，不包含用户字体或书籍内容。
