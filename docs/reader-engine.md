# 阅读引擎第一阶段

本轮交付目标：导入静态 HTML 书源后，选择书源搜索，进入详情和目录，打开正文。用项目自产 HTML 和书源夹具验证完整调用链、相对 URL、规则异常和分页边界，再编译设备包。

目录：`Sources/LegadoReader/` 放规则与流程；`App/ReadingViews.swift` 放阅读界面；`Tests/ReaderTests/` 放离线流程回归；`Vendor/SwiftSoup/` 保留固定上游源码、许可证和来源，禁止顺手修改供应商源码。

先支持 CSS 选择器与 `@text`、`@ownText`、`@html`、属性提取，以及简单 `class.name`、`id.name`、`tag.name` 默认规则。搜索 URL 支持 `{{key}}`、`{{page}}`，不把任意表达式当模板执行。详情 `tocUrl` 为空时使用详情 URL。目录分页、正文分页设循环检测和请求上限。

当前不执行 JavaScript、远程 jsLib、XPath、JSONPath、POST 配置、登录或 WebView；遇到未支持语法必须报错，不静默使用错误结果。此阶段不代表全面兼容 AOAOSTAR 书源，也没有 Android 差分验证证据。

引入 SwiftSoup 是因为系统库没有容错 HTML 和 CSS 选择器；固定版本、许可证与维护检查见 `Vendor/SwiftSoup/ORIGIN.md`。候选完整引擎仍需隔离 Java 宿主 API、网络和状态存储后再接入，不复制上游账号、分析和云服务。
