#!/system/bin/sh
# ============================================================
# 模块卡片「执行」按钮：用默认浏览器打开红色问答网页
#   - 服务没在跑就先拉起来
#   - 监听地址是 0.0.0.0 时用 127.0.0.1 打开
# ============================================================
MODDIR=${0%/*}
CTL="$MODDIR/bin/ctl.sh"

"$CTL" start >/dev/null 2>&1

HOST=$("$CTL" status 2>/dev/null | sed -n 's/^host=//p' | head -1)
PORT=$("$CTL" status 2>/dev/null | sed -n 's/^port=//p' | head -1)

[ -n "$PORT" ] || PORT=1207
case "$HOST" in
  ""|0.0.0.0|::|"[::]") HOST=127.0.0.1 ;;
esac

URL="http://$HOST:$PORT/redlang/"

echo "服务地址: $URL"

if ! command -v am >/dev/null 2>&1; then
  echo "! 找不到 am 命令，请手动在浏览器打开上面的地址"
  exit 1
fi

if am start --user 0 -a android.intent.action.VIEW -d "$URL" >/dev/null 2>&1; then
  echo "已在浏览器打开"
elif am start -a android.intent.action.VIEW -d "$URL" >/dev/null 2>&1; then
  echo "已在浏览器打开"
else
  echo "! 自动打开失败，请手动在浏览器访问: $URL"
  exit 1
fi
