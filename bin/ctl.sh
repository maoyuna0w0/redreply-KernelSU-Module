#!/system/bin/sh
# ============================================================
# RedLang 控制脚本
#   ctl.sh start | stop | restart | status | logs [n] | clearlog
#           | enable | disable | exec
# 数据目录可用 REDLANG_DATA 覆盖（默认 /data/adb/redlang）
# ============================================================

SELF_DIR=$(cd "${0%/*}" 2>/dev/null && pwd)
MODDIR=$(cd "$SELF_DIR/.." 2>/dev/null && pwd)
[ -d "$MODDIR/bin" ] || MODDIR=/data/adb/modules/redlang

DATA=${REDLANG_DATA:-/data/adb/redlang}
APP_DIR=$DATA/app
WORK=$DATA/work
LOGDIR=$DATA/logs
LOG=${REDLANG_LOG:-$LOGDIR/redlang.log}
RUNNER_PID=$DATA/runner.pid
CHILD_PID=$DATA/child.pid
ENABLED=$DATA/enabled
ARGS_FILE=$DATA/args
CFG=$APP_DIR/plus_dir/config.json
DESC_CACHE=$DATA/desc.state
CTL_LOCK=$DATA/.ctl.lock
CTL_INTENT=$DATA/ctl.intent

# Py2Droid（系统级 Python 3）
PY_MOD_DIR=/data/adb/modules/py2droid
PY_MOD_UPD_DIR=/data/adb/modules_update/py2droid
PY_PREFIX=/data/adb/py2droid
PY_CACHE=$DATA/cache
PY_FALLBACK_URL="https://github.com/Mrakorez/py2droid/releases/download/v0.3.8/py2droid-v0.3.8.zip"

BIN_SRC=$MODDIR/bin/redlang_android_aarch64
BIN=${REDLANG_BIN:-$APP_DIR/redlang_android_aarch64}

# 红色问答的 Python 运行时（py2droid），缺少这两个变量时 python 子服务会 link 失败
export LD_LIBRARY_PATH=/data/adb/py2droid/usr/lib:/data/adb/py2droid/usr/lib64:$LD_LIBRARY_PATH
export PATH=/data/adb/py2droid/usr/bin:$PATH
export PIP_DISABLE_PIP_VERSION_CHECK=1

ts() { date '+%Y-%m-%d %H:%M:%S'; }

logline() {
  mkdir -p "$LOGDIR" 2>/dev/null
  echo "[$(ts)] [ctl] $*" >> "$LOG"
}

# ---- 模块描述动态同步 ----
# KernelSU 支持用 override.description 覆盖 module.prop 的 description
# （见官方文档 guide/module-config.html#overriding-module-description）
update_desc() {
  local txt=$1 ks=""
  [ -x /data/adb/ksud ] && ks=/data/adb/ksud
  [ -z "$ks" ] && ks=$(command -v ksud 2>/dev/null)
  [ -n "$ks" ] || return 0
  KSU_MODULE=${KSU_MODULE:-redlang} "$ks" module config set override.description "$txt" >/dev/null 2>&1
}

# 描述文案 = 模块基本信息 + 实时状态
desc_text() {
  local ver port host h st
  ver=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1)
  [ -n "$ver" ] || ver=v1

  port=""
  [ -f "$CFG" ] && port=$(sed -n 's\/.*"web_port"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*\/\1\/p' "$CFG" 2>/dev/null | head -n 1)
  [ -n "$port" ] || port=1207

  host=127.0.0.1
  if [ -f "$CFG" ]; then
    h=$(sed -n 's\/.*"web_host"[[:space:]]*:[[:space:]]*"\([^"]*\)".*\/\1\/p' "$CFG" 2>/dev/null | head -n 1)
    [ -n "$h" ] && host=$h
  fi

  if child_alive; then st="✅ 运行中"; else st="❌ 未运行"; fi

  printf '%s' "[$st] 红色问答 $ver · 开机自启+守护 · $host:$port · WebUI 控制台"
}

desc_sync() {
  local txt last=""
  txt=$(desc_text)
  [ -n "$txt" ] || return 0
  [ -f "$DESC_CACHE" ] && last=$(cat "$DESC_CACHE" 2>/dev/null)
  [ "$txt" = "$last" ] && return 0

  update_desc "$txt"
  printf '%s' "$txt" > "$DESC_CACHE" 2>/dev/null
  chmod 0600 "$DESC_CACHE" 2>/dev/null
}

mklinks() {
  [ -e /data/local/tmp/redlang ] || ln -s "$BIN" /data/local/tmp/redlang 2>/dev/null
}

# 数据目录内是配置、数据库与含密钥的运行日志，只给 root 读
secure() {
  mkdir -p "$APP_DIR" "$WORK" "$LOGDIR" 2>/dev/null
  chmod 0700 "$DATA" "$APP_DIR" "$WORK" "$LOGDIR" 2>/dev/null
  [ -f "$LOG" ] || { : > "$LOG" 2>/dev/null; }
  chmod 0600 "$LOG" "$DATA/enabled" "$DATA/autostart" "$ARGS_FILE" 2>/dev/null
  chmod 0600 "$LOGDIR/boot.log" 2>/dev/null
  chmod 0600 "$RUNNER_PID" "$CHILD_PID" 2>/dev/null
}

ensure_bin() {
  mkdir -p "$APP_DIR" "$WORK" "$LOGDIR" 2>/dev/null
  chmod 0700 "$DATA" "$APP_DIR" "$WORK" "$LOGDIR" 2>/dev/null
  if [ ! -f "$BIN" ]; then
    cp -f "$BIN_SRC" "$BIN" 2>/dev/null
    logline "首次部署二进制 -> $BIN"
  elif [ "$BIN_SRC" -nt "$BIN" ]; then
    cp -f "$BIN_SRC" "$BIN" 2>/dev/null
    logline "模块二进制更新，已覆盖 -> $BIN"
  fi
  chmod 0755 "$BIN" 2>/dev/null
  [ -x "$BIN" ]
}

# ---- 进程识别 ----
# 用 /proc/<pid>/comm 预筛：read 是内建，1000 个进程约 60ms。
# 直接对整张表 fork tr/sed 找 cmdline，一次要几十秒。

pids_of_bin() {
  local d p c
  {
    for d in /proc/[0-9]*; do
      p=${d#/proc/}
      [ "$p" = "$$" ] && continue
      read -r c < "$d/comm" 2>/dev/null || continue
      case "$c" in redlang_android*) echo "$p" ;; esac
    done
  } 2>/dev/null
}

pids_of_runner() {
  local d p c a1
  {
    for d in /proc/[0-9]*; do
      p=${d#/proc/}
      [ "$p" = "$$" ] && continue
      read -r c < "$d/comm" 2>/dev/null || continue
      case "$c" in sh|busybox|ash|dash) : ;; *) continue ;; esac
      a1=$(tr '\0' '\n' < "$d/cmdline" 2>/dev/null | sed -n 2p)
      [ "$a1" = "$DATA/runner.run.sh" ] || [ "$a1" = "$MODDIR/bin/runner.sh" ] || continue
      echo "$p"
    done
  } 2>/dev/null
}

# 只有 argv[0] 正好是二进制本身才算我们的子进程（kill -0 会被复用的 pid 骗到）
child_alive() {
  [ -f "$CHILD_PID" ] || return 1
  local p a0
  p=$(cat "$CHILD_PID" 2>/dev/null)
  [ -n "$p" ] && [ -r "/proc/$p/cmdline" ] || return 1
  a0=$(tr '\0' '\n' < "/proc/$p/cmdline" 2>/dev/null | sed -n 1p)
  [ "$a0" = "$BIN" ]
}

# 清掉 pid 文件之外的同程序实例：并发启动留下的那份会独占
# 127.0.0.1:1207，让新实例 bind 失败，网页就打不开了
cleanup_strays() {
  local p cur
  cur=$(cat "$CHILD_PID" 2>/dev/null)
  for p in $(pids_of_bin); do
    [ "$p" = "$cur" ] && continue
    logline "清理孤儿子进程 pid=$p"
    kill -KILL "$p" 2>/dev/null
  done
  cur=$(cat "$RUNNER_PID" 2>/dev/null)
  for p in $(pids_of_runner); do
    [ "$p" = "$cur" ] && continue
    logline "清理孤儿守护 pid=$p"
    kill -KILL "$p" 2>/dev/null
  done
}

# ---------------- Py2Droid ----------------
py_installed() {
  [ -f "$PY_MOD_DIR/module.prop" ] && return 0
  [ -f "$PY_MOD_UPD_DIR/module.prop" ] && return 0
  [ -x "$PY_PREFIX/usr/bin/python3" ] && return 0
  [ -x "$PY_PREFIX/usr/bin/python3.14" ] && return 0
  return 1
}

py_version() {
  local v
  v=$(sed -n 's/^version=//p' "$PY_MOD_DIR/module.prop" 2>/dev/null | head -1)
  [ -n "$v" ] || v=$(sed -n 's/^version=//p' "$PY_MOD_UPD_DIR/module.prop" 2>/dev/null | head -1)
  echo "$v"
}

py_latest_url() {
  local u=""
  if command -v curl >/dev/null 2>&1; then
    u=$(curl -fsSL -m 20 "https://api.github.com/repos/Mrakorez/py2droid/releases/latest" 2>/dev/null \
        | grep -o 'https://[^"]*py2droid[^"]*\.zip' | head -1)
  fi
  [ -n "$u" ] || u=$PY_FALLBACK_URL
  echo "$u"
}

download_file() {
  local url=$1 out=$2
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 2 -m 600 -o "$out" "$url"
  elif command -v wget >/dev/null 2>&1; then
    wget -O "$out" "$url"
  else
    return 1
  fi
}

# 按 Root 管理器分派安装：KSU -> ksud，APatch -> apd，Magisk -> magisk
install_module_zip() {
  local z=$1 out rc k
  [ -s "$z" ] || return 1
  if [ -x /data/adb/ksud ]; then k=/data/adb/ksud
  elif command -v ksud >/dev/null 2>&1; then k=$(command -v ksud)
  elif [ -x /data/adb/ksu/bin/ksud ]; then k=/data/adb/ksu/bin/ksud
  else k=""; fi
  if [ -n "$k" ]; then
    out=$("$k" module install "$z" 2>&1); rc=$?
    logline "ksud module install rc=$rc $(echo "$out" | tail -2 | tr '\n' ' ')"
    return $rc
  fi
  if command -v apd >/dev/null 2>&1; then
    out=$(apd module install "$z" 2>&1); rc=$?
    logline "apd module install rc=$rc $(echo "$out" | tail -2 | tr '\n' ' ')"
    return $rc
  fi
  if command -v magisk >/dev/null 2>&1; then
    out=$(magisk --install-module "$z" 2>&1); rc=$?
    logline "magisk --install-module rc=$rc $(echo "$out" | tail -2 | tr '\n' ' ')"
    return $rc
  fi
  return 1
}

do_py_status() {
  if py_installed; then
    echo "py=installed"
    echo "py_version=$(py_version)"
  else
    echo "py=missing"
    echo "py_version="
  fi
}

do_ensure_py() {
  if py_installed; then
    echo "already installed $(py_version)"
    return 0
  fi

  mkdir -p "$PY_CACHE" 2>/dev/null
  chmod 0700 "$PY_CACHE" 2>/dev/null

  URL=$(py_latest_url)
  ZIP=$PY_CACHE/py2droid.zip
  logline "准备安装 Py2Droid：$URL"

  if ! download_file "$URL" "$ZIP"; then
    logline "Py2Droid 下载失败"
    echo "download failed（网络不可用，可稍后重试）"
    return 1
  fi
  logline "下载完成 $(wc -c < "$ZIP" 2>/dev/null | tr -d ' ') 字节"

  if install_module_zip "$ZIP" && py_installed; then
    logline "Py2Droid 安装成功 $(py_version)"
    echo "installed $(py_version)"
    return 0
  fi

  logline "Py2Droid 安装失败"
  echo "install failed（可在本页重试）"
  return 1
}

runner_alive() {
  [ -f "$RUNNER_PID" ] || return 1
  local p a1
  p=$(cat "$RUNNER_PID" 2>/dev/null)
  [ -n "$p" ] && [ -r "/proc/$p/cmdline" ] || return 1
  a1=$(tr '\0' '\n' < "/proc/$p/cmdline" 2>/dev/null | sed -n 2p)
  [ "$a1" = "$DATA/runner.run.sh" ] || [ "$a1" = "$MODDIR/bin/runner.sh" ]
}

# WebUI 连点或 ksu.exec 重发时，避免两个 ctl 同时改状态
take_lock() {
  local i=0
  while ! mkdir "$CTL_LOCK" 2>/dev/null; do
    i=$((i + 1))
    if [ $i -ge 50 ]; then
      rm -rf "$CTL_LOCK" 2>/dev/null
      mkdir "$CTL_LOCK" 2>/dev/null && break
    fi
    sleep 0.1 2>/dev/null || sleep 1
  done
  echo $$ > "$CTL_LOCK/pid" 2>/dev/null
  trap 'rm -rf "$CTL_LOCK" 2>/dev/null' EXIT INT TERM HUP
}

# 并发点按时，只有「最后一次请求」真正执行：
# 锁只能保证互斥，不保证顺序，stop 有可能排在 start 后面跑，
# 结果就是用户点完启动反而停着。
mark_intent() {
  echo "$1 $$" > "$CTL_INTENT" 2>/dev/null
  chmod 0600 "$CTL_INTENT" 2>/dev/null
}

intent_is_mine() {
  [ -f "$CTL_INTENT" ] || return 0
  case "$(cat "$CTL_INTENT" 2>/dev/null)" in
    *" $$") return 0 ;;
  esac
  return 1
}

# 查状态时顺手自愈：enabled 在、子进程不在，就拉起来。
# 守护被系统回收后没人重拉，用户看到的只是「打不开」，这里补上。
# 60 秒内只尝试一次，避免程序本身起不来时被页面轮询刷成连环启动。
heal_if_needed() {
  [ -f "$ENABLED" ] || return 0
  child_alive && return 0

  local now last=0
  now=$(date +%s)
  [ -f "$DATA/heal.stamp" ] && last=$(cat "$DATA/heal.stamp" 2>/dev/null)
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  [ $((now - last)) -lt 60 ] && return 0

  # 拿不到锁说明正好有 ctl 在改状态，交给它
  mkdir "$CTL_LOCK" 2>/dev/null || return 0
  trap 'rm -rf "$CTL_LOCK" 2>/dev/null' EXIT INT TERM HUP

  echo "$now" > "$DATA/heal.stamp" 2>/dev/null
  logline "状态检查发现服务未运行，自动拉起"
  do_start >/dev/null 2>&1

  rm -rf "$CTL_LOCK" 2>/dev/null
  trap - EXIT INT TERM HUP
  return 0
}

do_start() {
  mkdir -p "$APP_DIR" "$WORK" "$LOGDIR"
  cleanup_strays
  touch "$ENABLED"
  echo on > "$DATA/autostart"
  secure
  mklinks

  if ! ensure_bin; then
    logline "启动失败: 无法部署二进制 $BIN_SRC"
    echo "error: deploy binary failed: $BIN_SRC"
    return 1
  fi

  # 守护进程优先：即使子进程还活着，守护缺失也要补起来（由 runner 接管监控）
  if ! runner_alive; then
    rm -f "$RUNNER_PID"
    # 从数据目录的副本执行守护脚本：模块更新会整体替换 bin/runner.sh，
    # 正在运行的 shell 继续读被替换的文件会读到半行并报 syntax error，
    # 守护一起退出后就没人重拉子进程了。
    cp -f "$MODDIR/bin/runner.sh" "$DATA/runner.run.sh" 2>/dev/null
    chmod 0700 "$DATA/runner.run.sh" 2>/dev/null
    RUNNER_SRC=$DATA/runner.run.sh
    [ -f "$RUNNER_SRC" ] || RUNNER_SRC=$MODDIR/bin/runner.sh
    REDLANG_DATA="$DATA" REDLANG_BIN="$BIN" REDLANG_WORK="$WORK" \
    REDLANG_LOG="$LOG" nohup setsid /system/bin/sh "$RUNNER_SRC" \
      >> "$LOG" 2>&1 &
  fi

  if child_alive; then
    logline "已在运行 pid=$(cat "$CHILD_PID")，守护已就位"
    echo "already running pid=$(cat "$CHILD_PID")"
    return 0
  fi

  i=0
  while [ $i -lt 30 ]; do
    child_alive && break
    i=$((i + 1))
    sleep 0.2 2>/dev/null || sleep 1
  done

  if child_alive; then
    logline "启动成功 pid=$(cat "$CHILD_PID")"
    echo "started pid=$(cat "$CHILD_PID")"
    return 0
  fi
  # 端口被旧实例占着时新进程会立刻退出，清一次再等一轮
  logline "启动超时，清理残留实例后重试"
  cleanup_strays
  rm -f "$CHILD_PID"
  i=0
  while [ $i -lt 25 ]; do
    child_alive && break
    i=$((i + 1))
    sleep 0.2 2>/dev/null || sleep 1
  done

  if child_alive; then
    logline "重试后启动成功 pid=$(cat "$CHILD_PID")"
    echo "started pid=$(cat "$CHILD_PID")"
    return 0
  fi
  logline "启动超时，请查看日志 $LOG"
  echo "error: start timeout, see $LOG"
  return 1
}

do_stop() {
  KEEP=${1:-}
  rm -f "$ENABLED"
  if [ "$KEEP" = "keep" ]; then
    logline "重启流程：保留开机自启设置"
  else
    echo off > "$DATA/autostart"
  fi
  if child_alive; then
    CPID=$(cat "$CHILD_PID")
    logline "发送 SIGTERM 到 pid=$CPID"
    kill -TERM "$CPID" 2>/dev/null
    i=0
    while [ $i -lt 25 ] && kill -0 "$CPID" 2>/dev/null; do
      i=$((i + 1))
      sleep 0.2 2>/dev/null || sleep 1
    done
    if kill -0 "$CPID" 2>/dev/null; then
      logline "进程未退出，发送 SIGKILL pid=$CPID"
      kill -KILL "$CPID" 2>/dev/null
    fi
  fi

  if runner_alive; then
    RPID=$(cat "$RUNNER_PID")
    kill -TERM "$RPID" 2>/dev/null
    sleep 0.3 2>/dev/null || sleep 1
    kill -KILL "$RPID" 2>/dev/null
  fi

  # pid 文件之外可能还有并发启动留下的实例，一并清掉
  for p in $(pids_of_bin); do
    logline "清理残留实例 pid=$p"
    kill -TERM "$p" 2>/dev/null
  done
  sleep 0.5 2>/dev/null || sleep 1
  for p in $(pids_of_bin); do kill -KILL "$p" 2>/dev/null; done
  for p in $(pids_of_runner); do kill -KILL "$p" 2>/dev/null; done

  rm -f "$RUNNER_PID" "$CHILD_PID"
  if [ "$KEEP" = "keep" ]; then
    logline "已停止（重启流程，稍后拉起）"
    echo "stopped(keep)"
  else
    logline "已停止（开机自启已关闭）"
    echo "stopped"
  fi
  return 0
}

do_status() {
  if child_alive; then
    STATE=running
    CPID=$(cat "$CHILD_PID")
  else
    STATE=stopped
    CPID=0
  fi

  RPID=0
  runner_alive && RPID=$(cat "$RUNNER_PID")

  if [ -f "$ENABLED" ]; then BOOT=on; else BOOT=off; fi
  AUTO=on
  [ -f "$DATA/autostart" ] && AUTO=$(cat "$DATA/autostart" 2>/dev/null | tr -d ' \r\n')

  PORT=""
  [ -f "$CFG" ] && PORT=$(sed -n 's/.*"web_port"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$CFG" 2>/dev/null | head -n 1)
  [ -n "$PORT" ] || PORT=1207

  HOST=127.0.0.1
  if [ -f "$CFG" ]; then
    H=$(sed -n 's/.*"web_host"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$CFG" 2>/dev/null | head -n 1)
    [ -n "$H" ] && HOST=$H
  fi

  SIZE=0
  [ -f "$LOG" ] && SIZE=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
  [ -n "$SIZE" ] || SIZE=0

  echo "state=$STATE"
  echo "pid=$CPID"
  echo "runner=$RPID"
  echo "boot=$BOOT"
  echo "autostart=$AUTO"
  echo "host=$HOST"
  echo "port=$PORT"
  echo "bin=$BIN"
  echo "work=$APP_DIR"
  echo "log=$LOG"
  echo "log_size=$SIZE"
  echo "args=$(cat "$ARGS_FILE" 2>/dev/null | tr '\n' ' ')"
  if py_installed; then
    echo "py=installed"
    echo "py_version=$(py_version)"
  else
    echo "py=missing"
    echo "py_version="
  fi
}

do_logs() {
  N=${1:-200}
  [ -f "$LOG" ] || { echo "(日志为空)"; return 0; }
  tail -n "$N" "$LOG"
}

do_clearlog() {
  mkdir -p "$LOGDIR"
  : > "$LOG"
  echo "log cleared: $LOG"
}

case "$1" in
  start|stop|restart|enable|disable)
    mark_intent "$1"
    take_lock
    # 拿到锁时已被更新的点击覆盖，这一条就不用执行了
    intent_is_mine || exit 0
    ;;
esac

case "$1" in
  start)    do_start; desc_sync ;;
  stop)     do_stop; desc_sync ;;
  restart)  do_stop keep >/dev/null; sleep 0.5 2>/dev/null || sleep 1; do_start; desc_sync ;;
  status)   heal_if_needed; do_status; desc_sync ;;
  desc)     desc_sync; echo "desc synced" ;;
  logs)     do_logs "$2" ;;
  clearlog) do_clearlog ;;
  enable)
    # 只打开「开机自启」并确保服务在跑，不动当前停止/运行以外的东西
    mkdir -p "$DATA"
    echo on > "$DATA/autostart"
    do_start >/dev/null 2>&1
    secure
    desc_sync
    echo "boot autostart enabled"
    ;;
  disable)
    # 只关闭「开机自启」，服务继续运行；要停服务用 stop
    mkdir -p "$DATA"
    echo off > "$DATA/autostart"
    secure
    desc_sync
    echo "boot autostart disabled（服务保持运行，stop 才停）"
    ;;
  exec)     ensure_bin; shift; cd "$APP_DIR" || exit 1; exec "$BIN" "$@" ;;
  ensure-py) do_ensure_py ;;
  py-status) do_py_status ;;
  *)
    echo "用法: $0 {start|stop|restart|status|logs [n]|clearlog|enable|disable|exec|ensure-py|py-status}"
    exit 1
    ;;
esac
