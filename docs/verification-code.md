# 图片验证码宿主

`java.getVerificationCode(imageUrl)` 和 source 继承接口显示图片，等待人工输入，将原样文本交回规则。输入不做 trim、数字转换或验证码识别。原依据为固定历史 [JsExtensions.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/help/JsExtensions.kt) 和 [SourceVerificationHelp.kt](https://github.com/galaxypluto/legado-book/blob/46a70d6d3aff72df13a0310ae6184a7f0839ab4a/app/src/main/java/io/legado/app/help/source/SourceVerificationHelp.kt)；原帮助 Git blob 为 `80b514365a117211a1a6ce75407dc5495b40d910`。

另核对原 VerificationCodeActivity `a70a5f8ae7337bbccaddcb508ecbab2246bcc8ee`、Dialog `c9c901f272bb53629043f32337b641d42b8fb5eb`、ViewModel `3bb29170d088f84a33cebbd63ed7e99e977252fb` 与 OkHttpStreamFetcher `dc50fe4c368fd1f948cfb656172ca8f75cfbfd80`。原 Dialog 使用 Glide 下载图片，将输入文本交给结果缓存；取消时产生空结果，原帮助拒绝空白。图片请求器使用 AnalyzeUrl.getGlideUrl 后始终 GET，不执行 POST body 或自动网页渲染。

## 当前行为与边界

- 验证码使用独立请求／文本结果类型，与网页共享同一阶段最多 3 次、合计 5 分钟的人工等待。等待门核对固定单调截止时间；取消及时结束规则等待，迟到结果不同步 Cookie。
- 网络图片使用公共请求规则解析器，保留地址脚本、参数和显式头；按原图片请求器使用 GET。同源附加当前源请求头，跨源不转发源凭据；重定向沿用下载器的跨源头隔离和 HTTPS 降级限制。
- 支持 base64 图片 data URI。每张图最多 2 MiB，最长边 4096 像素，最多 2097152 像素；图片地址小于 65536 个 UTF-16 单元，输入最多 4 KiB。图片由系统 ImageIO 实际解码，不把 HTML 登录响应显示为验证码。
- 界面可重新加载图片，最多 8 次，每次 HTTP 下载最多 15 秒，无磁盘缓存。每次刷新使用独立 Cookie 快照，只有当前刷新结果能替换会话快照；确认后才同步到阅读 Cookie 容器。取消后的底层下载可能持续到本次 15 秒期限，只能更新已隔离的临时容器，不能更新阅读器或新图片的状态。
- 原始非空白文本保持 Unicode 码点、空格、前导零及换行。空白规则按固定 Kotlin 原表达式对照；空输入、主动关闭与等待超时属于人工验证未完成，缺少界面和资源超限属于引擎边界，无法解析图片的响应原因待确认。
- Android 的 content／file URI、任意私有文件、删除／停用源菜单及原图片查看器没有复制。图片方向元数据、全部系统图片格式与真实站点仍须设备验证，不将本模块视为 Android UI 或所有源已等价。

## 对照与验证

```bash
bash scripts/check-verification-host.sh
python3 scripts/check-verification-reference.py --java-home /absolute/path/to/jdk
```

参考执行器提取原帮助返回文本的 `let`／`ifBlank` 表达式，仅替换结果读取为自产字符串；保留原拒绝空白异常。固定 Kotlin 2.3.0／Gson 2.13.2 与参考锁复用限流对照依赖，源及制品先校验 SHA，全部仅为开发测试。18 项原结果先生成、固定，再供本机和实际 JSC 检查；它只验证输入文本语义，不代表 Android 界面或调度已运行。

共享原生检查实际解码自产 PNG，覆盖尺寸／响应限制、坏 data URI、文本／Cookie 隔离、空输入、缺少界面、共享次数、超时／迟到和取消。完整生产回归还验证 source／java 调用、图片 GET／显式头、确认 Cookie 后搜索、身份和两章、嵌入／跨源图片、Unicode 原样返回、人工等待不消耗 JS CPU，以及失败／catch 保留。iPhone 编译、iOS 27 人工输入和真实账号验收状态分别记在 ROADMAP.md，完成之前不声称已全部兼容。
