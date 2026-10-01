# WebKit 原生回归

本目录只验证应用实际使用的后台 WKWebView 与资源捕获。`WebKitChecks.swift` 复用 `App/AutomaticBrowser.swift` 和 Foundation 浏览器桥，不替换浏览器实现；回环测试服务由 `scripts/check-webkit.py` 管理，临时产物放在 `.tmp/webkit-tests/`。

测试只请求本机回环 HTTP 服务，不连接真实书源或登录账号。此处通过代表 macOS WebKit 证据，不能代替 iOS 27 真机网页／账号验收。
