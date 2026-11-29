#!/system/bin/sh
# 模块卸载：先停进程，再按需清理数据目录
MODDIR=${0%/*}
DATA=/data/adb/redlang

if [ -x "$MODDIR/bin/ctl.sh" ]; then
  "$MODDIR/bin/ctl.sh" stop >/dev/null 2>&1
fi

# 进程清理兜底
for f in "$DATA/child.pid" "$DATA/runner.pid"; do
  [ -f "$f" ] && kill -KILL "$(cat "$f" 2>/dev/null)" 2>/dev/null
done
pkill -f redlang_android_aarch64 2>/dev/null

rm -f /data/local/tmp/redlang

# 保留用户数据（plus_dir 里有配置和数据库）；设为 1 可一并删除
REMOVE_DATA=0
[ "$REMOVE_DATA" = "1" ] && rm -rf "$DATA"

exit 0
