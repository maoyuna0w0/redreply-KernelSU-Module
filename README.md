# RedReply 红色问答 · 开机自启模块 v1.3.1

把红色问答（`redlang_android_aarch64`）装成开机自启的常驻服务，附带 WebUI 控制台（启停 / 重启 / 日志 / 开机自启开关）。

支持 Magisk、KernelSU、APatch；仅 arm64 设备。

## 一、安装

1. 模块管理器 → 从本地安装 → 选择 `RedLang_Module_v1.3.1.zip`
2. 重启设备
3. 浏览器打开 `http://127.0.0.1:1207/redlang/`

安装时会检测 Python 运行时（[Py2Droid](https://github.com/Mrakorez/py2droid)），缺失时提示按 **音量上键** 在线安装（音量下键或 6 秒无操作则跳过）。

## 二、使用

| 入口 | 说明 |
|---|---|
| 模块列表 → **WebUI** | 完整控制台：状态、启动、停止、重启、开机自启、日志、Python 环境 |
| 模块列表 → **动作** | 用默认浏览器打开服务网页 |
| 终端 | `/data/adb/modules/redlang/bin/ctl.sh` |

```sh
CTL=/data/adb/modules/redlang/bin/ctl.sh
$CTL start        # 启动（并恢复开机自启）
$CTL stop         # 优雅停止
$CTL restart      # 重启
$CTL status       # 状态
$CTL logs 300     # 最近 300 行日志
$CTL clearlog     # 清空日志
$CTL enable       # 只打开开机自启
$CTL disable      # 只关闭开机自启（服务继续运行）
$CTL ensure-py    # 安装 / 更新 Python 环境
$CTL py-status    # 查看 Python 环境状态
```

模块列表里的描述会跟随状态变化，并带端口与 WebUI 入口：

```
[✅ 运行中] 红色问答 v1.3.1 · 开机自启+守护 · 127.0.0.1:1207 · WebUI 控制台
[❌ 未运行] 红色问答 v1.3.1 · 开机自启+守护 · 127.0.0.1:1207 · WebUI 控制台
```

> 该能力基于 KernelSU 的 `override.description` 配置项，Magisk 下显示 `module.prop` 里的静态简介。

### 检查更新

`module.prop` 内置 `updateJson`，管理器打开模块页时会提示新版本。发版时同步修改 `module.prop` 与 `update.json` 的 `version` / `versionCode`，并把 zip 传到对应 Release。

网络访问 GitHub 不稳时，可把 `updateJson` 换成 jsDelivr 镜像：
`https://cdn.jsdelivr.net/gh/maoyuna0w0/redreply-KernelSU-Module@main/update.json`

## 三、目录

```
/data/adb/modules/redlang/          # 模块本体（随模块更新被替换）
├── module.prop
├── customize.sh                    # 安装初始化
├── service.sh                      # 开机启动
├── action.sh                       # 动作按钮
├── uninstall.sh                    # 卸载清理
├── bin/{ctl.sh,runner.sh}
└── webroot/index.html              # WebUI

/data/adb/redlang/                  # 运行数据（持久）
├── app/redlang_android_aarch64     # 首次启动复制
├── app/plus_dir/                   # config.json / reddat.db / webui / pymain
├── logs/redlang.log                # 运行日志（>2MiB 轮转为 .1）
├── logs/boot.log
├── args                            # 可选：启动附加参数（一行）
├── enabled / autostart             # 期望运行 / 开机自启偏好
└── work/                           # 工作目录
```

## 四、说明

- **数据不会被模块更新清掉**：程序把 `plus_dir` 解到可执行文件所在目录，所以二进制放在 `/data/adb/redlang/app/`，配置与数据库都落在持久目录。
- **守护**：`runner.sh` 用 `while [ -f enabled ]` 循环，进程崩溃 3 秒后自动重拉；`stop` 先 SIGTERM，10 秒不退再 SIGKILL。
- **并发安全**：控制脚本带互斥锁和「最后一次点击生效」的意图记录，守护带双开保护，连点启停/重启只会留一份实例、且按最后一次点击生效；查状态时若发现守护被系统回收，会自动拉起（60 秒内只试一次）。
- **模块更新不断服务**：守护脚本运行时用的是 `runner.run.sh` 副本，模块更新替换 `bin/runner.sh` 不会打断正在跑的守护。
- **开机等网络**：`runner.sh` 拉起前最多等 15 秒 DNS 就绪，避免开机瞬间 pip 检查依赖失败把 python 子服务带崩。
- **端口**：取自 `plus_dir/config.json` 的 `web_host` / `web_port`，默认 `127.0.0.1:1207`。要让局域网访问，把 `web_host` 改成 `0.0.0.0` 后重启服务。
- **Python 运行时**：`ctl.sh` 与 `runner.sh` 已内置 `LD_LIBRARY_PATH` 与 `PATH`，日志里出现 `python环境已经连接！` 表示正常。
- **卸载**：停止进程并保留 `/data/adb/redlang`。要连数据一起删，把 `uninstall.sh` 里 `REMOVE_DATA=0` 改成 `1`。
- **非 arm64 设备**：二进制是 aarch64 PIE，32 位 / armv7 会 `exec format error`。

## 五、常见问题

- **提示「未检测到 ksu.exec」**：页面不是由支持 ksu API 的 WebView 打开的，用 KernelSU 管理器 / KsuWebUI / MMRL 打开模块页面。
- **状态运行中但网页打不开**：确认 `config.json` 的 `web_host` 是否为 `127.0.0.1`（仅本机可访问），再看日志尾部有无初始化失败。
- **日志里 python 相关 link 报错**：确认 `/data/adb/py2droid/usr/lib/libpython3.14.so` 存在，缺失时装 Py2Droid。
- **开机没自启**：检查 `/data/adb/redlang/autostart` 是否为 `off`，或模块是否被禁用。

## 六、Py2Droid 自动安装

`customize.sh` 会检查 `/data/adb/modules/py2droid/module.prop`、`/data/adb/modules_update/py2droid/module.prop` 与 `/data/adb/py2droid/usr/bin/python3*`；缺失时按音量键确认后，从 GitHub Releases 下载安装（回退版本 `v0.3.8`）。

安装命令按管理器分派：

```sh
KernelSU -> ksud module install <zip>
APatch    -> apd  module install <zip>
Magisk    -> magisk --install-module <zip>
```

模块本体不内置 Py2Droid，安装时实时下载。装完后建议重启一次，`env.sh` 与命令 wrapper 才会完整生效。
