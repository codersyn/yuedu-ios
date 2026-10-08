# 固定 ICU 构建来源

此目录仅保存不可改写的上游完整许可和归档锁，不存本机二进制。
`scripts/build-android-regex.py` 按锁校验官方 ICU 76.1 源归档，缓存及编译产物位于忽略的 `.build/android-regex/`，设备静态链接原始库和 Unicode 16 数据。
修改版本须同步原 Android 差分、预算检查和设备验收，不能用系统 ICU 或最新版本静默替代。
依赖评估和验证边界见 `docs/android-regex-runtime.md`。
