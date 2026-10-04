# 原繁简转换

java／source.s2t 和 t2s 使用原阅读固定 quick-transfer-core 0.2.16 的两份词典与 UTF-16 最长词语匹配；t2s 同时保留阅读 ChineseUtils.fixT2sDict 的排除词。字符串返回已登记 Java String，可用于请求头、书名、目录和正文及已测对象方法；一个非 null 参数按原 Rhino String 转换，null／参数数量错误可由书源处理。

原官方固定提交为 8ec3ef70b10039222602e5ca6412c6cae0beb291；Maven 原 JAR／源码和提交的算法／词典逐行一致，只有换行编码不同。原阅读 ChineseUtils／JsExtensions、上游算法、POM、词典与测试 JAR 的 Git blob／SHA-256 保存于 Tests/ReaderTests/ChineseReference.lock.json。原阅读 wrapper 完整编译，宿主函数按原文本提取；参考依赖仅用于开发，不进入手机。

现有 Foundation／系统转换不能固定原词条版本、最长匹配、扩展汉字和排除词，因此只复用两份原数据，生产算法为 Swift，不嵌入 Java 库。官方固定 POM 声明 Apache-2.0，Vendor/ChineseTransfer 保留词典、许可证和原来源；数据不改写。审查时官方未归档，最近提交为 2026-03-03，最新标签为 0.2.17，仍有未关闭的词语转换反馈；本项目为对齐阅读保留 0.2.16，不按最新词条改变原输出。原项目来源与维护记录见 [官方项目](https://github.com/liuyueyi/quick-chinese-transfer) 。

两份词典在构建时复制到应用 ChineseTransfer 资源目录，生产运行核对 SHA-256 并只加载一次。缺失／损坏资源明确报引擎边界，不调用系统词典回退。单字符映射与多字符 Trie 分开，Trie 长度／匹配按 UTF-16 单元执行，不按 Swift Character 合并；原排除单字从字符表移除，排除词加入原样输出节点，不擅自修改原 maximumLength。

每次输入 2 MiB、输出 8 MiB、处理截止时间 2.5 秒；调用共用每 VM 512 次状态预算。未配对 UTF-16 代理、未实现 Java 对象方法与资源／执行超限保留兼容证据，不能被 catch 或返回正文隐藏。普通参数错误可以恢复。

482 项原 Kotlin、22 项 Rhino 与全部 62804 个原词典键的转换摘要在原生实现前固定，本机生产模块／实际 JSC 全部保持一致；缺失资源、输入和时间预算检查通过。私有 CI 37187095033 对 610b61a 通过完整生产请求头／书名／详情／目录／两章、catch 分类、实际 WebKit／阅友及 iPhone 资源打包；不能替代 Android 运行时和 iOS 27 真机验收。

```bash
bash scripts/check-chinese-host.sh
python3 scripts/check-chinese-reference.py --java-home /absolute/path/to/jdk17
```
