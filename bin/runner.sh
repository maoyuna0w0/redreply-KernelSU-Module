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

ts() { date '+%Y-%m-%d %H:%M:%S'; }
say() { echo "[$(ts)] [守护] $*" >> "$LOG"; }

mkdir -p "$WORK" "$DATA/logs" 2>/dev/null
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
