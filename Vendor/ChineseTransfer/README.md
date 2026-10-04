# 固定原繁简词典

此目录只存原 quick-transfer-core 0.2.16 的 s2t／t2s 数据及许可证和来源记录，不存可执行依赖。词典来自固定提交 8ec3ef70b10039222602e5ca6412c6cae0beb291，不直接修改；更新需重新固定原阅读版本和全部输出。生产移植位于 Sources/LegadoReader/ReaderChinese.swift，阅读额外保留词由原阅读函数约束，不能写回这些文件。

官方项目的固定 POM 声明 Apache-2.0；许可证见 LICENSE，原来源、派生关系与本项目改动见 NOTICE.md。精确 Git blob／SHA-256 见原版参考锁 Tests/ReaderTests/ChineseReference.lock.json。两份数据复制到应用的 ChineseTransfer 资源子目录，在本机和云端检查中使用同样文件，缺失或校验失败须明确报引擎错误，不回退系统字典。
