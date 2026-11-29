#!/system/bin/sh
# ============================================================
# 开机自启入口
#   Magisk：late_start service 阶段异步执行
#   KernelSU：boot_completed 后由 ksud 执行（同步等待，脚本要尽快返回）
# ============================================================

MODDIR=${0%/*}
DATA=/data/adb/redlang
AUTOSTART=$DATA/autostart

# 探测式等待 /data 可写（最多 8 秒），避免拖慢 KSU 的启动流程
mkdir -p "$DATA/work" "$DATA/logs" 2>/dev/null
i=0
while [ ! -d "$DATA/work" ] && [ $i -lt 8 ]; do
  i=$((i + 1))
  sleep 1
  mkdir -p "$DATA/work" "$DATA/logs" 2>/dev/null
done

[ -d "$DATA/work" ] || exit 0
chmod 0700 "$DATA" "$DATA/work" "$DATA/logs" 2>/dev/null
chmod 0600 "$DATA/autostart" "$DATA/args" 2>/dev/null

[ -x "$MODDIR/bin/ctl.sh" ] || exit 0

# autostart: on（默认）/ off（用户在控制台点过停止）
PREF=on
[ -f "$AUTOSTART" ] && PREF=$(cat "$AUTOSTART" 2>/dev/null | tr -d ' \r\n')
if [ "$PREF" = "off" ]; then
  echo "[$(date '+%F %T')] [service] autostart=off，跳过开机启动" >> "$DATA/logs/redlang.log"
  # 同步模块描述为「未运行」
  "$MODDIR/bin/ctl.sh" desc >/dev/null 2>&1
  exit 0
fi

"$MODDIR/bin/ctl.sh" start >> "$DATA/logs/boot.log" 2>&1
