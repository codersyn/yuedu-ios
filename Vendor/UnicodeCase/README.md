# 固定 Android Unicode 简单大小写数据

此目录保存 AOSP `android-16.0.0_r1`／ICU 76.1 的原 `UnicodeData.txt` 和原 Unicode License V3，不改写它们。只用于生成已验证的 BMP 简单大小写映射；原完整数据不复制进应用资源，应用编译必要的静态映射，无在线数据或 Java 运行库依赖。

来源和 SHA-256 由 `Tests/ReaderTests/StringCaseReference.lock.json` 固定。原 ICU4J 76.1 开发参考检查全部 65536 个 BMP 单元的 upper／lower 值；固定 AOSP 的 String 比较原方法、Rhino 及存储绑定范围见 `docs/java-types.md`。生成的运行代码位于 `Sources/LegadoReader/ScriptStringCase.swift`，不得手改数值表，应通过原数据及参考核验后再生成。

系统全字符串大小写可能展开字符、使用上下文规则或随 OS 版本改变，不能代替原 Character 的简单映射。此数据不证明完整 Locale／Unicode 字符属性／ART 或 Android 全应用兼容。
