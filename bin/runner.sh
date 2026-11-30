#!/system/bin/sh
# ============================================================
# RedLang 守护进程（KernelSU / Magisk 通用）
#   enabled 存在 => 循环拉起二进制；崩溃 3 秒后重拉
#   若发现已有实例存活（例如守护被系统回收后重启），只接管监控，
#   不重复启动第二份，避免抢占 1207 端口
# ============================================================

DATA=${REDLANG_DATA:-/data/adb/redlang}
BIN=${REDLANG_BIN:-$DATA/app/redlang_android_aarch64}
WORK=${REDLANG_WORK:-$DATA/app}
LOG=${REDLANG_LOG:-$DATA/logs/redlang.log}
ENABLED=$DATA/enabled
RUNNER_PID=$DATA/runner.pid
CHILD_PID=$DATA/child.pid
ARGS_FILE=$DATA/args

# 红色问答的 Python 运行时（py2droid）；缺失时 python 子服务会 link 失败
export LD_LIBRARY_PATH=/data/adb/py2droid/usr/lib:/data/adb/py2droid/usr/lib64:$LD_LIBRARY_PATH
export PATH=/data/adb/py2droid/usr/bin:$PATH
# 程序每次启动都会 pip 检查依赖，顺带检查 pip 自身版本；关掉这条联网检查
export PIP_DISABLE_PIP_VERSION_CHECK=1

ts() { date '+%Y-%m-%d %H:%M:%S'; }
say() { echo "[$(ts)] [守护] $*" >> "$LOG"; }

# ---- 等网络/DNS 就绪 ----
# 开机瞬间 DNS 常常还没通，程序启动时 pip 检查依赖会解析失败，python 子服务直接崩溃重拉。
# 最多等 15 秒，超时也继续启动（无网环境下不至于一直卡住）。
wait_dns() {
  local i=0
  while [ $i -lt 15 ]; do
    if ping -c 1 -W 1 223.5.5.5 >/dev/null 2>&1 &&
       ping -c 1 -W 1 pypi.tuna.tsinghua.edu.cn >/dev/null 2>&1; then
      [ $i -gt 0 ] && say "网络就绪（等待 ${i}s）"
      return 0
    fi
    i=$((i + 1))
    sleep 1
  done
  say "网络未就绪（15s 超时），继续启动"
  return 1
}

mkdir -p "$WORK" "$DATA/logs" 2>/dev/null

# 双开保护：已有守护在跑就直接退出，避免两份守护各拉一个子进程抢端口
if [ -f "$RUNNER_PID" ]; then
  OLD_R=$(cat "$RUNNER_PID" 2>/dev/null)
  if [ -n "$OLD_R" ] && [ -r "/proc/$OLD_R/cmdline" ] &&
     tr -d '\0' < "/proc/$OLD_R/cmdline" 2>/dev/null | grep -qF "runner.run.sh"; then
    say "已有守护 pid=$OLD_R 在运行，本次退出"
    exit 0
  fi
fi

echo $$ > "$RUNNER_PID"
chmod 0700 "$WORK" "$DATA/logs" "$DATA" 2>/dev/null
[ -f "$LOG" ] || : > "$LOG" 2>/dev/null
chmod 0600 "$LOG" 2>/dev/null

# 降低被 LMK 回收的概率（root 域可写）
echo -1000 > /proc/self/oom_score_adj 2>/dev/null

cd "$WORK" || cd "$DATA" || exit 1
say "守护启动 pid=$$ cwd=$WORK 二进制=$BIN"

# ---- 已有实例接管：只监控，不重复启动 ----
if [ -f "$CHILD_PID" ]; then
  OLD=$(cat "$CHILD_PID" 2>/dev/null)
  if [ -n "$OLD" ] && kill -0 "$OLD" 2>/dev/null; then
    say "检测到已有实例 pid=$OLD，接管监控（不重复启动）"
    echo -1000 > "/proc/$OLD/oom_score_adj" 2>/dev/null
    while kill -0 "$OLD" 2>/dev/null; do
      [ -f "$ENABLED" ] || break
      sleep 2
    done
    say "接管结束：实例 pid=$OLD 已退出"
  fi
fi

RESTARTS=0
while [ -f "$ENABLED" ]; do
  ARGS=""
  [ -f "$ARGS_FILE" ] && ARGS=$(cat "$ARGS_FILE" 2>/dev/null)

  wait_dns
  say "启动 $BIN $ARGS"
  # shellcheck disable=SC2086
  "$BIN" $ARGS >> "$LOG" 2>&1 &
  CPID=$!
  echo "$CPID" > "$CHILD_PID"
  echo -1000 > "/proc/$CPID/oom_score_adj" 2>/dev/null
  say "已拉起 pid=$CPID"

  wait "$CPID"
  RC=$?
  RESTARTS=$((RESTARTS + 1))
  say "进程退出 code=$RC（累计启动 $RESTARTS 次）"

  if [ -f "$LOG" ]; then
    SZ=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
    case "$SZ" in ''|*[!0-9]*) SZ=0 ;; esac
    if [ "$SZ" -gt 2097152 ]; then
      mv -f "$LOG" "$LOG.1" 2>/dev/null
      say "日志超过 2MiB，已轮转为 redlang.log.1"
    fi
  fi

  [ -f "$ENABLED" ] || break
  sleep 3
done

say "守护退出（开机自启已关闭）"
rm -f "$RUNNER_PID" "$CHILD_PID"
