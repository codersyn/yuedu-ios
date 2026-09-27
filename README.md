# Yuedu iOS

为 iPhone 独立运行、兼容 Legado 书源而建立的自用阅读器项目。

当前提供可编译的 Swift 书源导入模块和本地检查工具，尚无可安装的 iOS 应用。

模块支持 HTTP／HTTPS 地址解析、`legado://import/bookSource?src=…` 深链、AOAOSTAR 静态目录，以及单条／数组／`bookSources` 包装格式的 JSON。保留原始规则和未知字段，报告损坏项；同标识重复项保留最后一项。应用内网络下载和阅读引擎尚未接入，具体状态见进度文档。

## 本地验证

在 macOS、可用的 Swift 编译器和 Command Line Tools 下运行：

```bash
bash scripts/check-import.sh
```

脚本编译库、检查程序和审查工具，运行断言检查；产物放在 `.tmp/import-tests/direct/`。不安装依赖或改动系统。使用直接编译路径是为了兼容缺少 XCTest／SwiftPM 模块的当前环境。

检查本地下载的目录或书源数据：

```bash
.tmp/import-tests/direct/source-audit catalog /absolute/path/source-index.html
.tmp/import-tests/direct/source-audit pack /absolute/path/book-sources.json
```

工具只读取本地文件，书源文件上限为 32 MiB，不执行书源脚本。输出数量、损坏位置和静态 API 引用，不输出书源地址或凭据。静态结果不代表书源网站可用。

## 远程检查配置

[import-checks.yml](.github/workflows/import-checks.yml) 配置了手动触发的 macOS 检查，运行原生回归和 iPhone SDK 类型检查，超时为 15 分钟。它不生成 IPA；实际远程执行状态以 `ROADMAP.md` 为准。

- 项目约定：[AGENTS.md](AGENTS.md)
- 当前进度：[ROADMAP.md](ROADMAP.md)
- 样本、候选源码及构建评估：[docs/source-compatibility.md](docs/source-compatibility.md)
- 仅用当前 Mac 的远程构建方案：[docs/remote-build.md](docs/remote-build.md)
