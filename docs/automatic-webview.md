# 自动网页阅读宿主

参考固定历史提交的 BackstageWebView.kt，Git blob e8176e713dba8e3956ab6494a769bec12f632200，已核验下载内容的 SHA-1；规则入口与字段顺序沿用 source-rule-contract.md。独立实现，不把 Android 代码作为运行依赖。

## 当前实现

URL 选项 webView 启用后台 WKWebView，webJs 提供网页内 JS，webViewDelayTime 是整数毫秒。null、false、空字符串和精确字符串 false 不启用；其他值遵循固定源码的启用语义。延迟非负化，最多 30000 毫秒。GET 直接加载请求；POST 先使用同一原生请求解析器提交，再把返回 HTML 与响应 URL 作为基址交给网页，不重复提交。

搜索、详情、目录、正文与分页均使用请求计划，自动与原生请求按计划执行。正文的 ruleContent.webJs 仅在启用 webView 且 URL 未指定 webJs 时作为默认脚本，符合固定 WebBook 的传参顺序。webView 为 false 时不执行网页脚本。普通原生请求路径不依赖网页宿主。

java.webView(html,url,js) 返回自动网页脚本的字符串结果；html 非空时加载内联 HTML，否则访问 URL。java.webViewGetOverrideUrl(html,url,js,regex) 等待完整匹配的导航 URL，不把当前网页 HTML 冒充跳转结果。source 继承这些已实现 JsExtensions 方法。正则采用 ICU、有时间及大小边界，Java 正则完整差分仍待完成。仅提供 HTML 而没有 URL 时使用当前 HTTP 基址，而非原 Android 的无基址 loadData；依赖无基址行为的脚本仍须差分。

iOS 宿主不显示验证页面，使用独立非持久数据容器。现代 WebKit 的多 WKProcessPool 已无隔离效果，不以进程池实例声称进程隔离。加载前同步源会话 Cookie，完成后才合并有效 Cookie；取消、超时、进程终止及迟到回调不能当作成功。网页 JS 缺返回值时有界重试，正常空字符串仍作为原始结果交给正文校验。等待网页完成后延迟 1 秒加配置延迟，再执行 DOM 脚本。跳转模式只返回实际后续导航匹配，不匹配首次加载请求。

java.getWebViewUA 使用无网络资源的内联页面读取设备默认 navigator.userAgent，不传源自定义 User-Agent；结果仅在本次存储实例的内存中缓存。原 Android WebSettings 与实际 iOS WebKit UA 不相同，真实设备结果仍须确认。自动网页错误保留请求字段与阶段，缺宿主不能变成无字段的泛化错误。

自动请求每阶段最多 8 次、累计等待最多 60 秒，脚本 HTTP 请求同时受既有 30 秒总窗口约束。网页脚本最多 256 KiB，HTML／输出最多 8 MiB；一次控制器最多持有 2 个自动网页。界面线程不阻塞等待。返回真实 HTTP 状态，常规阅读遇到非 2xx 会保留响应错误；未照搬原自动网页伪造 200 元数据的部分行为。

## 保留边界

后台网页 JS 在 WebKit 网页环境执行，不注入 java/source 宿主。它的 CPU／堆内存由 WebKit 进程管理；原生等待超时不等于 JS 堆或 CPU 硬限制。网页渲染、延迟、跳转、Cookie 和进程回收的 iOS 27 真机行为仍需验收，注入回归与 iPhone 编译不能替代它们。

仅允许 HTTP／HTTPS 导航，拒绝文件、应用协议和媒体捕获；跨源跳转移除初始自定义敏感头。原 Android 后台网页绕过 TLS 证书错误和允许全部混合内容的行为没有照搬；相关错误保留为网络失败，不能据此称为书源网站永久失效。

java.webViewGetSource(html,url,js,sourceRegex) 和正文 ruleContent.sourceRegex 已接入实际资源 URL 捕获，后者仅在 URL 启用 webView 时执行。整串匹配沿用原 onLoadResource；正文是首个匹配资源 URL，基址是原页面地址，沿用原 StrResponse 的合成 200。观察脚本在每个 frame 的独立 WKContentWorld 于 document start 注入，读取真实 Resource Timing 记录；主／子 frame 导航响应也可匹配，不推测 DOM 地址。网页 JS 在捕获期间执行并忽略返回值，Promise 不导致“返回类型不支持”失败。取消移除消息接收器，迟到消息不能更新 Cookie。

WKNavigationDelegate 没有 Android onLoadResource 的全资源回调；Worker／Service Worker 等独立上下文、没有时间线记录的媒体与平台加载差异仍不能声称等价。资源等待超时保留“未加载或未观察，原因待确认”，不会判成网站失效。每 frame 最多 8192 个唯一资源、原生最多 10000 条消息，沿用 URL／正则和网页总等待边界。捕获真实记录也不代表覆盖所有 Android 资源。

`python3 scripts/check-webkit.py` 编译实际 App/AutomaticBrowser.swift，在自产回环网页验证 script／fetch／子 frame／webJs 请求、原始基址、普通未请求链接和取消；纳入现代阅读检查。这是 macOS WebKit 实证，不能代替 iOS 27。配置登录表单及响应检查见 script-state.md；服务器配置、代理和全套 Java／Rhino 类型另有边界。

本机语法检查、注入的成功／失败与生产检测回归、iPhone 构建、真实站点与设备验收分别记录在 ROADMAP.md。
