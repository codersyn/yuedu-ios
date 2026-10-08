# Android 正则移植来源

`Sources/LegadoReader/ScriptAndroidRegex.swift` 的拆分、替换模板与匹配状态按固定 Android 16 Pattern／Matcher 实现移植，保留原版权：

Copyright (C) 2014 The Android Open Source Project
Copyright (c) 1999, 2021, Oracle and/or its affiliates. All rights reserved.
Copyright (c) 1999, 2020, Oracle and/or its affiliates. All rights reserved.

原文件明确适用 GPL version 2 only 和 Classpath exception；移植文件保留这一许可和例外。修改日期为 2026-10-08，变化为受限 JSC 对象、私有原生句柄、原始 UTF-16 接口及资源预算；不运行 Java／JNI。完整许可保存为 `GPL-2.0-Classpath.txt`，逐字复制自固定开发 JDK 的 `legal/java.base/LICENSE`；标准条款及例外与 [OpenJDK 原许可](https://github.com/openjdk/jdk17u/blob/master/LICENSE) 对照。

`Sources/CAndroidRegex/AndroidRegex.cpp` 的错误描述沿用固定 AOSP `com_android_icu_util_regex_PatternNative.cpp`，原版权为 Copyright (C) 2010 The Android Open Source Project，Apache License 2.0。C ABI、对象管理、预算和 ICU C 调用为本项目修改；完整原许可保存为 `Apache-2.0.txt`，来源为 https://www.apache.org/licenses/LICENSE-2.0.txt 。

ICU 源码及数据适用其自身完整许可，保存在 `Vendor/ICU/LICENSE`。上述来源的具体固定版本以参考锁和 `Vendor/ICU/source.lock.json` 为准，不将开发 JDK 作为设备依赖。
