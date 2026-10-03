# 书源请求频率

语义参考固定历史 [ConcurrentRateLimiter.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/help/ConcurrentRateLimiter.kt) ，Git blob 为 `d36144e020a07c5c6fc87cda5dac9c45a58abace`。同时核对同提交的 `AnalyzeUrl.kt` 与 `JsExtensions.kt`；实际源码与开发依赖先核对 SHA，再执行对照，不引用候选项目的另一种限流解释。

|配置|固定原实现的行为|
|---|---|
|缺省、null、空串、`"0"`|不参与限流，不创建记录|
|单个整数字符串|同源串行；数字为毫秒间隔。已有请求未结束时每次等待完整间隔，结束后按上一入场时间判断剩余等待|
|`"N/M"`|以 M 毫秒为固定窗口，记录同源累计次数；结束不扣减窗口次数|
|窗口计数边界|原版判断已有次数 `> N` 后才阻止下一次，因此窗口实际允许 N + 1 次；保留实际原输出|
|畸形数字／配置变更|原版首次非空配置先创建记录；随后解析异常允许入场，记录模式由首次配置固定。负数、溢出、符号和 BMP 十进制字符按原动作输出对照|

生产模块 `SourceRateLimiter` 按完整 `bookSourceUrl` 共享记录；独立阅读器对象和脚本请求不绕过同源限制，不同源各自计数。锁只保护状态，不在等待或请求期间持有。搜索、详情、目录和正文的主请求、脚本 ajax／connect／get／head／post 与请求选项的自动 WebView 使用同一状态。原直接 WebView 宿主不通过 AnalyzeUrl 的限流器，本批不擅自改变该路径。

一次网页 POST 的原生提交与随后的网页渲染持有同一令牌；实际响应完成后、`loginCheckJs` 执行前释放。登录脚本中的网络及 `getStrResponse` 重取重新入场。异常和取消由同一释放路径处理，重复释放不改变状态。

为不可信规则保留有界运行：配置最多 16 KiB、共享源记录最多 4096 项、普通阅读的单次入场等待最多 60 秒，脚本和同步重取最多 30 秒；脚本网络已有的总 8 次／30 秒限制不扩大。阻塞等待每 50 毫秒检查取消，但只在原完整等待结束后重新入场。超限归为引擎执行边界，不能据此判定网站失效。JavaScriptCore 的 0.5 秒 CPU 终止限制保持独立。

原字段声明为 nullable String。本批只执行字符串和 null；非字符串基本值的 Gson 强制转换与原始数字字面量仍待独立对照，明确报告兼容边界，不把 Foundation 数字转字符串当作原输出。

## 原版与原生验证

`SourceRateReferenceCases.json` 为自产的 47 组／328 个动作，覆盖缺省、串行、窗口、首次非法配置、符号、溢出、Unicode 数字、配置变更、跨源及 Long 边界。期望先运行固定原 Kotlin 得出，再供生产模块比较；不是从 Swift 实现反推期望。

参考执行器只替换原源码的七个时钟读取，提供最小 BaseSource／ConcurrentRecord／异常类型以隔离 Android 环境，通过反射调用原入场和结束方法。它验证同步状态转换，不代替原协程调度或整台 Android。固定 Kotlin 2.3.0、coroutines 1.10.2、编译器运行依赖和 Rhino 的 SHA256 见 `SourceRateReference.lock.json`；全部仅为开发测试，不进入 App、不全局安装。

```bash
bash scripts/check-source-rate-host.sh
python3 scripts/check-source-rate-reference.py --java-home /absolute/path/to/jdk
```

缺少参考缓存时可加 `--download`；只下载已固定的开发依赖到项目 `.tmp/source-rate-reference/`，校验失败不执行。完整阅读回归还验证同源并行／跨源隔离、脚本和原生混合的身份及两章、自动 POST 的单令牌、登录后重取、失败释放、取消、catch 保留与 CPU 终止。完整构建及真机验证状态统一记在 `ROADMAP.md`，样本通过不等于所有源或全部平台兼容。
