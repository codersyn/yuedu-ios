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

人工／自动网页的等待门使用创建时的单调绝对截止时间；回调和活动状态均核对该期限。宿主同步阻塞或线程迟恢复不能延长期限，迟到结果不更新 Cookie。此等待修正不扩大脚本或限流预算。

原字段声明为 nullable String，实际使用固定 GsonExtensions.kt 的 StringJsonDeserializer，Git blob 为 `1b8e3cf3c9920fc2352bd70ab256728f74323aea`。字符串保持原值，null 保持 null，数字／布尔使用原始字面量，对象／数组使用 Gson 紧凑 JSON。`1000.0` 和 `1e3` 不能通过 Foundation 变成 `1000`，否则会凭空启用一秒间隔。源宿主暴露该适配后的字符串或 null，其他原始字段不改写。

导入保留每条源的原 JSON 片段，保存仅去掉字符串外空白，重启和重新编码不改变数字写法或未知字段。输入编码先转成 UTF-8 再验证整份文档。频率字段中的合法超大数字超出 Foundation 表示范围时，只为解析创建字符串视图：逐个证明数字严格匹配 JSON 文法，再重新验证整份 JSON，原保存内容保持不变。转换保持 16 KiB 和 512 层上限，不能把畸形数字或无效文档变成有效书源。

## 原版与原生验证

`SourceRateReferenceCases.json` 为自产的 47 组／328 个动作，覆盖缺省、串行、窗口、首次非法配置、符号、溢出、Unicode 数字、配置变更、跨源及 Long 边界。期望先运行固定原 Kotlin 得出，再供生产模块比较；不是从 Swift 实现反推期望。

参考执行器只替换原源码的七个时钟读取，提供最小 BaseSource／ConcurrentRecord／异常类型以隔离 Android 环境，通过反射调用原入场和结束方法。它验证同步状态转换，不代替原协程调度或整台 Android。固定 Kotlin 2.3.0、coroutines 1.10.2、编译器运行依赖和 Rhino 的 SHA256 见 `SourceRateReference.lock.json`；全部仅为开发测试，不进入 App、不全局安装。

```bash
bash scripts/check-source-rate-host.sh
python3 scripts/check-source-rate-reference.py --java-home /absolute/path/to/jdk
python3 scripts/check-source-rate-reference.py --java-home /absolute/path/to/jdk --string-fields
```

缺少参考缓存时可加 `--download`；只下载已固定的开发依赖到项目 `.tmp/source-rate-reference/`，校验失败不执行。完整阅读回归还验证同源并行／跨源隔离、脚本和原生混合的身份及两章、自动 POST 的单令牌、登录后重取、失败释放、取消、catch 保留与 CPU 终止。完整构建及真机验证状态统一记在 `ROADMAP.md`，样本通过不等于所有源或全部平台兼容。

`--string-fields` 额外运行校验后的原 Kotlin 适配器和 Gson 2.13.2。34 个自产字段覆盖指数／浮点／负零、布尔、对象／数组、重复键、不同 Unicode 规范形式及超大／超小数字；原输出先固定，再用于导入、保存回读及生产脚本请求头比较。生产回归另以 `1000.0` 贯穿原生／脚本混合两章，防止只在导入层保留写法而请求仍错误限流。该参考仅用于开发，不向 App 引入 Gson 或 Kotlin。
