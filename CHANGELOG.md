# 更新日志

## v1.3.0

- 新增：`module.prop` 增加 `updateJson`，管理器可直接检测并安装更新
- 新增：模块描述实时反映运行状态 —— 运行中显示 `[✅ redlang 运行中]`，停止时显示 `[❎ redlang 未运行]`（基于 KernelSU 的 `override.description` 配置项）
- 界面：开机自启改为 MIUIX 风格圆角滑块开关，状态与开关联动
- 移除：`boot-completed.sh` 自动补装。Py2Droid 安装失败后改为在 WebUI 里点「安装 Python 环境」重试

## v1.2.0

- 界面：WebUI 重写为 MIUIX 风格（浅/深色自适应、圆角卡片、胶囊标签），纯 CSS 不依赖 CDN
- 动作按钮：改为先确保服务运行，再用默认浏览器打开 `http://127.0.0.1:<port>/redlang/`
- 移除：`boot-completed.sh` 及 `py2droid_pending` 相关逻辑

## v1.1.0

- 安装时检测 Py2Droid，缺失时监听音量键（上=是，下/6 秒=否）并实时下载安装
- 安装命令按管理器分派：KernelSU `ksud module install`，APatch `apd module install`，Magisk `magisk --install-module`
- 新增 `ctl.sh ensure-py` / `py-status`，WebUI 增加 Python 环境卡片

## v1.0.2

- 数据目录 0700、日志 0600，避免配置与密钥被其他应用读取
- 「开机自启 关」不再连带停服务；`restart` 全程保留自启设置

## v1.0.1

- 修复 WebUI 卡在「读取中」：按官方 `kernelsu` 包约定，`ksu.exec` 第三个参数传回调函数名

## v1.0.0

- 首版：开机自启、守护循环、WebUI 启停与日志
