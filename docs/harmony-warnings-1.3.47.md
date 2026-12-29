# 鸿蒙 1.3.47 编译警告与回归记录

基线为 1.3.42 的 `f6e10ef`。当时的 Release 全量构建在 39 个文件中报告 329 条 ArkTS 警告，其中 322 条涉及异常，5 条涉及系统能力，2 条涉及 API 版本。部分接口同时触发两类检查。

## 六轮处理结果

| 阶段 | 基线警告 | 改动与验收 |
| --- | ---: | --- |
| P0 文件与摘要 | 180 | 检查短读、短写、关闭和替换失败。读取书库出错时停止写入，保存失败时回滚修订信息。恢复前归档损坏的原索引，恢复后重建备用索引。漫画配置独立校验和备份。 |
| P1 偏好与账号 | 71 | 处理同步写入异常和异步刷新失败。搜索历史清空失败时避免覆盖新搜索。番茄网页登录开关区分当前会话和持久化结果。 |
| P2 网络与资源 | 14 | 处理传输会话创建失败、无效地址、网页组件不可用和内置数据读取失败。校验后才替换本机文件，配置错误不回显账号信息。 |
| P3 提示与跳转 | 57 | 窗口关闭后提示失败不会中断原操作，路由处理同步异常和异步拒绝。 |
| P4 设备与系统兼容 | 7 | 分别检查摘要、非对称密钥和签名能力及实际接口。摘要不可用时终止计算，验签不可用或失败时拒绝更新。云端书架用焦点管理收起键盘，底栏用系统版本判断并保留旧系统布局。 |
| P5 回归 | 全部 | 1.3.47 的 Debug 和 Release 均执行 34 项构建任务，ArkTS 警告均为 0。31 项单元测试和 30 组脚本通过。 |

保留最低 API 23 和目标 API 26。未调整编译检查、签名或混淆配置。Release 的 Hvigor 日志仍有一条关于可选代码混淆的提示，单独计入构建工具提示。

## 真机验证

在 API 26 手机逐次同签名覆盖安装 1.3.43、1.3.44、1.3.45、1.3.46 和 1.3.47，每次核对包名、版本、证书和首次安装时间。前四次采用隔离测试包，最后一次使用正常 Debug 包。隔离脚本自身的 40 条警告也已处理。正常包中未检出测试入口和测试资源标记。

- 书库写入失败时保留原件。在隔离书库同时损坏主索引和备份，冷启动后验证写入已暂停，从界面选择恢复点，重启前后均为 9 本样本书、1 条笔记、1 个书签和 1 条删除记录。恢复后再次验证头像裁剪与指定临时头像清理。
- 验证 TXT、EPUB 封面及章节、漫画解压与异常压缩包拒绝、文件夹重复导入、书架切换、两种阅读器和下载中断续传。漫画进程在第 1 页后中断，重启后复用缓存并完成 3 页。
- 在本机回环 WebDAV 服务上验证单书同步、设备列表、搜索框收起与筛选、空间不足、损坏内容拒绝、取消、重试和 1 MiB 文件回读。未对真实账号或云端目录做故障注入。
- 测试内置规则、签名与被修改的目录文件、番茄公开章节、MangaDex、xkcd。Pixiv 和 Bangumi 首次超时，切换手机网络后复测成功。
- 测试结束后清理隔离目录、缓存、测试凭据和临时端口。最终安装包只核验签名、内容和覆盖安装结果，未主动启动个人书库或触发个人同步。API 23 至 25 的兼容分支保留静态回归，未在旧版真机实测。

## 本地复验

在新的构建目录中使用项目的 DevEco SDK 和本地依赖。保持签名材料在仓库之外或已忽略的目录中，运行脚本前按项目 README 配置 `TYPESCRIPT_PATH`。

```sh
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug test --no-daemon
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon
for file in scripts/test-*.cjs; do
  node --unhandled-rejections=strict "$file" || exit 1
done
```

对照两个构建日志的 `ArkTS:WARN`，并确认编译任务确实执行。故障用例见 [文件与恢复](../scripts/test-storage-failures.cjs)、[双索引恢复](../scripts/test-shelf-rescue.cjs)、[云端读写](../scripts/test-cloud-io.cjs)、[界面与偏好](../scripts/test-ui-failures.cjs) 和 [设备能力](../scripts/test-device-capabilities.cjs)。
