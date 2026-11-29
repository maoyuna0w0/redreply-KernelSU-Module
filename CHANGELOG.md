# 更新日志

## v1.3.2

- 开机启动前最多等 15 秒网络就绪，避免首次 pip 检查依赖时 DNS 未通导致 python 子服务崩溃重拉
- 关闭 pip 自身的版本检查联网请求，减少启动日志噪音
- 守护脚本改从 `/data/adb/redlang/runner.run.sh` 副本运行：更新模块时不再替换正在执行的文件

## v1.3.1

- 模块描述改为「简介 + 实时状态 + 端口 + WebUI 入口」，不再只有运行状态
- WebUI「开机自启」一行文字与开关垂直居中对齐
- 仓库更名为 `redreply-KernelSU-Module`，README 与更新配置同步精简

## v1.3.0

- 新增 `updateJson`，管理器可直接检测并安装更新
- 模块描述随运行状态变化（KernelSU `override.description`）
- 开机自启改为 MIUIX 圆角开关，与状态联动

## v1.2.0

- WebUI 重写为 MIUIX 风格，浅 / 深色自适应，纯 CSS 不依赖 CDN
- 动作按钮改为：确保服务运行后用浏览器打开服务网页
- 移除开机完成后的 Py2Droid 补装流程，改在 WebUI 内重试

## v1.1.0

- 安装时检测 Py2Droid，缺失可按音量上键在线安装
- 安装命令按管理器分派：KernelSU / APatch / Magisk
- 新增 `ctl.sh ensure-py`、`py-status` 与 WebUI Python 环境卡片

## v1.0.x

- 首版：开机自启、守护循环、WebUI 启停与日志
- 数据目录 0700、日志与配置文件 0600
- 关闭开机自启不再连带停止服务，`restart` 保留自启设置
