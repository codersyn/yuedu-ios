# 仅使用当前 Mac 的构建方案

## 路线

用户已确认只有当前 macOS 12.7.6 的 Intel Mac。使用它维护源码和做本地验证，另用托管 macOS 构建机编译。编译完成的应用在 iPhone 独立运行，云端不承担书源请求或正文解析。

用户已授权新建私有仓库、提交上传源码、配置手动 CI，并授权后续兼容修复提交、推送及运行既有标准 macOS 构建。2026-10-03 用户明确指示“不用管云端额度问题，继续推进进度”，后续授权范围内的构建不再等待额度答复。配置已落地到本地 `.github/workflows/import-checks.yml`；远程执行状态以 `ROADMAP.md` 为准。

## 操作对象与范围

- 已在用户 GitHub 账号 `codersyn` 下新建 [私有仓库 yuedu-ios](https://github.com/codersyn/yuedu-ios) ，源码分支为 `main`；创建前已确认同名仓库不存在。
- 首次提交和上传仅包含本项目的 `AGENTS.md`、`README.md`、`ROADMAP.md`、`.gitignore`、`Package.swift`、`Sources/`、`Tests/`、`scripts/` 和 `docs/`。
- 不上传 `.tmp/`、上游临时副本、下载的书源、书籍、Cookie、token、Apple 账号、证书或设备配对文件。
- 工作流位于 `.github/workflows/import-checks.yml`，作为本次授权上传范围的一部分。首轮手动运行一次，验证原生导入层，不把它作为完整阅读器构建。
- 不修改现有其他仓库，不公开发布或创建 Release。停止方案时取消运行并禁用该工作流即可；删除远端仓库属于另一个操作，不自动执行。

## 首轮工作流

GitHub 当前列出 `macos-26` 为标准 ARM64 runner，其镜像文档列出 Xcode 26.6。运行时必须记录实际版本。使用该工具链验证最低 iOS 15 的导入模块，不代表已经验证 iOS 27 设备行为。

`actions/checkout` 固定到本次从 GitHub API 核对的 v4 提交。工作流不自动重跑、不使用付费 larger runner、仅上传无签名设备包到私有仓库，保留 1 天，不需要 Apple 凭据。

具体步骤以 [工作流文件](../.github/workflows/import-checks.yml) 为唯一配置来源。该工作流不使用 Apple 账号、证书或设备配对信息。

验收：云端原生 8 项检查通过，iOS SDK 类型检查退出码为 0，保存实际工具链版本和运行链接。工作流现增加下载／保存测试和无签名导入应用编译。工作流还运行静态 HTML 阅读流程测试；后续仍需完成复杂规则兼容、自签和真机验收。

## 费用和权限

GitHub 私有仓库有随计划提供的 Actions 额度，macOS 构建消耗额度，超额可能计费。15 分钟超时只是时长约束，不能保证零费用。首次运行前用户确认 `0 min used / 2,000 min included`；当前工具不能读取账单，实际扣减尚未核实。按 2026-10-03 的明确指示继续既有标准 runner 构建，不再以额度核实阻塞兼容推进；不修改付费预算或开通付费服务。

只读连接器未列出本项目，按名称查询也返回 404；这不证明同名私有仓库不存在。连接器没有显式的仓库创建和工作流触发能力。已下载官方 GitHub CLI 2.101.0 到项目临时目录，按官方发布资产 SHA-256 核对，且 `gh --version` 在当前系统成功运行。设备登录由用户在 GitHub 官方页面完成；执行时仍需核对账号和仓库是否存在，不通过修改其他项目仓库来绕过限制。

CLI 登录配置目录为 `.tmp/github-setup/auth/`，受 `.gitignore` 保护。不把登录 token 放进命令行参数、日志或仓库。此次登录选择不更改全局 Git 凭据配置；后续推送按单次命令使用凭据助手。

## Codemagic 个人免费构建

2026-10-05 用户明确选择 Codemagic，授权为现有私有仓库接入替代构建。根目录 [codemagic.yaml](../codemagic.yaml) 固定 `mac_mini_m2`、Xcode `26.6` 和单次 25 分钟上限；没有 triggering events，手动选择 `main`／`native-ios-checks`。复用现有导入、保存、完整阅读（包含真实 WebKit）、iPhone SDK 类型检查和无签名 IPA 脚本；可选 `probe_source`／`probe_keyword` 通过环境变量传入，不插入 shell 脚本文本。两个环境值加固定 `input:` 前缀，避免平台在输入留空后拒绝空环境字符串；脚本只剥离一次前缀，原书源名称为空时跳过实测。工具链日志记录精确 Git 提交，产物与分步日志只在账号内用于验证。兼容完成前不下载或推送中间 IPA。 2026-10-11 的 core-42 已通过完整阅读／WebKit、真实源抽样和 iPhone 类型检查，但设备编译阶段触发原 15 分钟上限；core-43 将该参数改为 25 分钟，继续相同手动 M2 流程。参数单位和范围按 [官方工作流配置](https://docs.codemagic.io/yaml-basic-configuration/yaml-getting-started/) 核对；回退只需恢复该参数。

官方 [个人计划](https://docs.codemagic.io/billing/pricing/) 提供每月 500 分钟 macOS M2，每月 1 日恢复；Team 不含这些免费分钟。选择个人账号，保持未启用 billing；不启用其他机器类型、付费并发、签名或发布。25 分钟仅限制一次运行时间，不能代表账号仍有免费余额。官方 [Xcode 26.6 镜像](https://docs.codemagic.io/specs-macos/xcode-26-6/) 列出 macOS 26.5.1 和 Xcode 26.6；运行时记录实际版本，构建通过也不能代替 iOS 27 真机验收。

首次接入由用户在 [Codemagic](https://codemagic.io/) 使用 GitHub 登录个人账号，按官方 [添加应用／GitHub App](https://docs.codemagic.io/getting-started/adding-apps/) 安装连接，仅选择 `codersyn/yuedu-ios`，不扩大至其他仓库。Add application 选该仓库及 iOS native／YAML，再扫描 `main` 下的配置。先运行带指定阅友样本的手动构建，记录构建 URL、提交、步骤结果和日志；没有这些证据时保持未验证。配置和本地语法检查不等于已在云端运行。

修复后从 `main` 的最新提交重新启动 `native-ios-checks`，核对工具链步骤打印的 Git SHA；重新运行旧提交不能验证新修复。阅读回归与设备包都采用 `-O`，保留同样的资源限额和原测试输入。阅读阶段的 `BEGIN`／`FAIL` 日志即时输出，Java 类型异常附参考用例或 host-budget 编号，未捕获错误仍使构建失败。可通过该精确提交的 GitHub App Checks 核对 Codemagic 构建链接及步骤结果；完整错误原因仍以阅读日志为准，未执行的 WebKit／iPhone 步骤保持未验证。

恢复方式是停止后续手动构建；需要断开时，可在 Codemagic 取消该应用的 GitHub 集成，或在 GitHub 仅撤销此应用的仓库访问。GitHub 原手动工作流保留，其他项目不受此配置影响。不在聊天中收取密码、验证码或 API token，不读取浏览器凭据；账号授权未完成时继续本地兼容开发。

## 自签安装

SideStore 官方要求包含 macOS High Sierra 或更高版本、Apple 账号、Wi-Fi 和 LocalDevVPN，当前 Mac 系统版本满足其文档中的电脑最低要求。该要求不能单独证明当前 iOS 27 设备已可安装；配对、账号、自签和应用启动都需要实测。

已询问用户是否已有可用自签工具，尚未收到具体答案。未在 `/Applications`、用户 `Applications` 和 PATH 检测到 SideStore／Sideloadly／iLoader；这不代表 iPhone 上没有配置。不会要求在聊天中提供 Apple 密码或验证码，也不会把它们上传到构建机。

应用最终需要设备架构构建、有效签名和匹配的权限配置。无签名 IPA 不能直接点击安装，模拟器包也不能当作设备包。自用路径优先保留阅读所需能力，先核清账号、iCloud、推送、应用组及扩展是否可用，再确定签名配置。

## 当前来源与验证

- [GitHub runner 列表](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
- [macOS 26 ARM64 镜像与工具链](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)
- [GitHub Actions 计费](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- [GitHub 预算设置](https://docs.github.com/en/billing/how-tos/set-up-budgets)
- [SideStore 安装条件](https://docs.sidestore.io/docs/installation/prerequisites)

2026-09-28 01:05：[首次检查](https://github.com/codersyn/yuedu-ios/actions/runs/36335558171) 已成功，验证提交 `22f2109`。实际环境为 macOS 26.6.2、Xcode 26.6、Swift 6.3.3、iOS SDK 26.5；8 项导入回归和 iPhone SDK 类型检查通过。尚未构建完整应用，没有 IPA 或 iOS 27 真机验收证据。

2026-09-28 08:42：[导入应用构建](https://github.com/codersyn/yuedu-ios/actions/runs/36363110771) 成功，提交 `cf81627`，12 组回归通过。已下载 `build/ios/Yuedu-unsigned.ipa`，确认 ARM64 iPhone 设备包、最低 iOS 16、未签名。没有安装或真机启动通过的证据。

2026-09-28 23:14：[0.2.0 构建](https://github.com/codersyn/yuedu-ios/actions/runs/36367211555) 成功，提交 `33f213c`，15 组回归通过。产物已另存 `build/reader-0.2.0/Yuedu-unsigned.ipa`，旧导入版包保留。该版本包含静态 HTML 阅读流程，仍需自签和真机验证。

2026-09-29 09:07：[0.3.0 构建](https://github.com/codersyn/yuedu-ios/actions/runs/36449089063) 成功，提交 `0042973`，22 组回归通过，设备包已另存 `build/reader-0.3.0/Yuedu-unsigned.ipa`。后续可选真实书源探测按需启用；读书网检查因响应缺少书源指定节点而失败，没有据此宣布兼容完成。仍未签名或完成真机验收。
