#!/system/bin/sh
# Magisk / KernelSU 模块卡片的「执行」按钮
MODDIR=${0%/*}
CTL="$MODDIR/bin/ctl.sh"

echo "==== RedLang 状态 ===="
"$CTL" status
echo ""
echo "==== 最近 60 行日志 ===="
"$CTL" logs 60
echo ""
echo "==== 提示 ===="
echo "完整控制台: 模块 WebUI 按钮"
echo "命令: $CTL {start|stop|restart|status|logs|clearlog}"
