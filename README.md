# RedReply 红色问答 · 开机自启模块 v1.3.0

把 `redlang_android_aarch64` 装成开机自启的后台服务，附带 WebUI 控制台（启停/重启、实时日志）。

## 一、安装

1. Magisk / KernelSU / APatch 管理器 → 模块 → 从本地安装 → 选择 `RedLang_Module_v1.3.0.zip`
2. 重启设备（模块的 `service.sh` 在开机 late_start 阶段拉起服务）
3. 重启后本机访问 `http://127.0.0.1:1207/redlang/` 应能看到红色问答页面

### 检查更新

`module.prop` 内置 `updateJson`，管理器打开模块页时会读取并提示新版本：

- `update.json` 放在仓库根目录，字段为 `version` / `versionCode` / `zipUrl` / `changelog`
- 发版时把 `version` 与 `versionCode` 同步改到 `module.prop` 与 `update.json`，并把 zip 传到对应 Release
- 网络不稳定时可以把 `updateJson` 换成 jsDelivr 镜像：
  `https://cdn.jsdelivr.net/gh/maoyuna0w0/redreply-KernelSu-Module@main/update.json`

## 二、控制台

> 模块列表里的描述会实时反映运行状态：运行中显示 `[✅ redlang 运行中]`，停止时显示 `[❎ redlang 未运行]`。
> 该能力基于 KernelSU 的 `override.description` 配置项，Magisk 无此机制。

| 入口 | 说明 |
|---|---|
| 模块列表 → **WebUI / 打开** | 完整控制台：状态、启动、停止、重启、日志、开机自启开关 |
| 模块列表 → **执行 / 动作** | 用默认浏览器打开服务网页（`action.sh`） |
| 终端 | `/data/adb/modules/redlang/bin/ctl.sh` |

> WebUI 依赖 `ksu.exec` 接口：KernelSU / KsuWebUI / MMRL / APatch 自带 WebView 可直接使用；Magisk 官方管理器请用 KsuWebUI、MMRL 等 WebUI 宿主打开本模块页面。

### WebUI 接口约定

KernelSU 官方 `kernelsu` 包的 `exec` 不是「传回调函数」，而是：

```js
window[cbName] = (errno, stdout, stderr) => { ... };   // 回调挂在 window
ksu.exec(command, JSON.stringify(options), cbName);     // 第三个参数是「回调名字符串」
```

旧页面传函数对象，Java 侧拿不到可调用的全局名，回调永不触发，界面就卡在「读取中…」。v1.0.1 改为：

- 优先使用官方回调名约定；首次调用前用 `echo rl_probe` 探测，宿主若接受函数对象则自动切到 func 模式
- 同时兼容「同步返回 JSON 字符串」与「返回 Promise」的分支
- 接口可能晚于页面脚本注入：页面加载后最多重试 10 次（每 400ms），掉到就立即刷新
- 任何失败都会把 errno/stderr 写到状态卡与日志区，并提供「运行自检」按钮摊开原始回包


终端命令：

```sh
CTL=/data/adb/modules/redlang/bin/ctl.sh
$CTL start      # 启动（并恢复开机自启）
$CTL stop       # 优雅停止（同时关闭开机自启）
$CTL restart    # 重启
$CTL status     # 状态
$CTL logs 300   # 最近 300 行日志
$CTL clearlog   # 清空日志
$CTL enable     # 只打开开机自启
$CTL disable    # 只关闭开机自启
$CTL exec       # 前台直接运行二进制（调试用）
```

## 三、目录结构

```
/data/adb/modules/redlang/
├── module.prop
├── customize.sh          # 安装时初始化
├── service.sh            # 开机自启入口
├── action.sh             # 动作按钮
├── uninstall.sh          # 卸载清理
├── bin/
│   ├── redlang_android_aarch64
│   ├── ctl.sh            # 控制脚本
│   └── runner.sh         # 守护循环（异常退出 3 秒后重拉）
└── webroot/
    └── index.html        # WebUI 控制台
```

运行时数据（持久，不随模块更新丢失）：

```
/data/adb/redlang/
├── app/
│   ├── redlang_android_aarch64   # 首次启动时从模块复制
│   └── plus_dir/                 # 程序自己的 config.json / reddat.db / webui / pymain
├── logs/redlang.log              # 运行日志（>2MiB 轮转为 .1）
├── logs/boot.log                 # 开机启动记录
├── args                          # 可选：启动附加参数（一行）
├── enabled                       # 存在 = 期望运行
├── autostart                     # on/off 开机自启偏好
├── runner.pid / child.pid
└── work/                         # 预留工作目录
```

## 四、关键实现说明

1. **数据目录跟随二进制**：程序会把 `plus_dir` 解到「可执行文件所在目录」，所以二进制被放到 `/data/adb/redlang/app/`，`plus_dir` 才会落在持久目录里，不会被模块更新清掉。
2. **守护循环**：`runner.sh` 用 `while [ -f enabled ]` 循环，进程崩溃后 3 秒自动重拉；`stop` 删除 `enabled` 并先 SIGTERM 优雅退出（程序支持优雅退出），10 秒不退才 SIGKILL，无残留进程。
3. **Python 运行时**：程序会调用 `python3` 起 pyserver，需要
   `LD_LIBRARY_PATH=/data/adb/py2droid/usr/lib` 才能加载 `libpython3.14.so`。
   `ctl.sh` 与 `runner.sh` 已内置该环境变量与 `PATH`，日志里应出现 `python环境已经连接！`。
4. **端口/监听**：取自 `plus_dir/config.json` 的 `web_port` / `web_host`（默认 `127.0.0.1:1207`），WebUI 状态卡会显示实际值。要对外网访问，把 config 里 `web_host` 改成 `0.0.0.0` 并重启服务。
5. **卸载**：停止进程并保留 `/data/adb/redlang`（配置和数据库）。想连数据一起删，把 `uninstall.sh` 里 `REMOVE_DATA=0` 改成 `1`。

## 五、KernelSU 说明（实测环境 u:r:ksu:s0）


- **执行时机**：KernelSU 的 `service.sh` 在 `sys.boot_completed` 之后由 `ksud` 拉起，所以是"开机完成即自启"，不是内核初始化瞬间。`service.sh` 已做探测式等待（最多 8 秒），不会拖慢启动流程。
- **SELinux**：`/data/adb` 下二进制的 label 是 `u:object_r:adb_data_file:s0`，`u:r:ksu:s0` 域直接执行通过，实测无需 `chcon`。
- **进程存活**：`runner.sh` 由 `nohup setsid` 启动，`PPID` 变为 1（被 init 收养），`service.sh` 退出后仍在运行；日志中可看到"守护启动 pid=…"。
- **WebUI**：KernelSU 官方管理器检测到 `webroot/index.html` 会显示 WebUI 按钮，页面通过 `ksu.exec` 调用 `ctl.sh`。`ksu` 对象不存在时页面会明确提示，此时用 `action.sh` 或终端控制。
- **守护自愈**：守护进程被回收而子进程仍存活时，点一次「启动」会补起守护并**接管监控**（不重复启动第二份，避免抢占 1207 端口）。
- **umount 策略**：模块的 `bin/`、`webroot/` 不参与 system 挂载，KernelSU 的卸载模块隐藏策略不影响本模块运行。
- **非 arm64 设备**：二进制为 aarch64 PIE，32 位或 armv7 设备启动会 `exec format error`，日志可直接看到。


## 六、常见问题

- **控制台显示"未检测到 ksu.exec"**：当前页面不是由支持 ksu API 的 WebView 打开的，用 KernelSU 管理器 / KsuWebUI / MMRL 打开模块页面。
- **状态运行中但网页打不开**：确认 `config.json` 的 `web_host` 是否为 `127.0.0.1`（只能本机访问），并查看日志尾部是否有初始化失败。
- **日志里 python 相关 link 报错**：确认 `/data/adb/py2droid/usr/lib/libpython3.14.so` 存在；不存在时安装作者提供的 py2droid 运行时。
- **开机没自启**：检查 `/data/adb/redlang/autostart` 是否为 `off`，或管理器里模块是否被禁用。

## 七、Py2Droid（Python 3 环境）自动安装

红色问答的 pyserver 依赖系统级 Python 3，本项目用 [Py2Droid](https://github.com/Mrakorez/py2droid) 提供。

### 安装阶段

`customize.sh` 会依次检查：

- `/data/adb/modules/py2droid/module.prop`
- `/data/adb/modules_update/py2droid/module.prop`
- `/data/adb/py2droid/usr/bin/python3`（或 `python3.14`）

缺失时打印提示，并**监听音量键**：

| 操作 | 结果 |
|---|---|
| 音量 **上** | 立即从 GitHub Releases 下载约 18 MB 的 py2droid 并安装 |
| 音量 **下** | 跳过 |
| 6 秒无操作 | 跳过（默认否） |

模块本体**不内置** Py2Droid，安装时实时下载，版本取 GitHub Releases 最新；网络异常时回退到固定版本 `v0.3.8`。

### 安装命令按管理器分派

```sh
KernelSU -> ksud module install <zip>
APatch    -> apd  module install <zip>
Magisk    -> magisk --install-module <zip>
```

顺序与常见模块的 `yj_install_module()` 一致：先找 `/data/adb/ksud`，再 `command -v ksud`，然后 `apd`，最后 `magisk`。

### 音量键实现

KernelSU 官方文档 `guide/module.html#customization` 明确：`customize.sh` 内只有 `ui_print`、`abort`、`set_perm`、`set_perm_recursive`，**没有交互输入 API**。所以这里直接调用 `/system/bin/getevent` 读 `/dev/input`：

```sh
getevent -ql > "$tmp" 2>/dev/null &
pid=$!
i=0
while [ $i -lt 6 ]; do
  grep -q 'KEY_VOLUME' "$tmp" 2>/dev/null && break
  sleep 1
  i=$((i + 1))
done
kill "$pid" 2>/dev/null
line=$(grep 'KEY_VOLUME' "$tmp" | head -1)
```

刻意避开三种写法：不用 `< <(...)` 进程替换（部分 `sh` 不支持）、不用管道子 shell（`kill` 只杀子 shell 会留下孤儿 `getevent`）、不用 `wait`（在部分 shell 上等整条作业会卡死）。实测 6.35 秒准时返回、无残留进程。

### 运行时补装

- WebUI：状态卡下方「Python 环境」卡片，按钮「安装 Python 环境 / 重装更新」
- 模块卡片「执行」：`action.sh` 打印 `py-status`
- 终端：

```sh
CTL=/data/adb/modules/redlang/bin/ctl.sh
$CTL py-status      # py=installed / py_version=v0.3.8
$CTL ensure-py      # 缺失则下载并安装；已装直接返回
```

> 装完 Py2Droid 后建议重启一次，`/data/adb/py2droid/env.sh` 与命令 wrapper 才会完整生效。
