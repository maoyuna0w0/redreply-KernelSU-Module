#!/system/bin/sh
# Magisk / KernelSU 模块卡片的「执行」按钮
MODDIR=${0%/*}
CTL="$MODDIR/bin/ctl.sh"

echo "==== RedReply 状态 ===="
"$CTL" status
echo ""
echo "==== Python 环境 (Py2Droid) ===="
"$CTL" py-status
echo ""
echo "==== 最近 40 行日志 ===="
"$CTL" logs 40
echo ""
echo "==== 提示 ===="
echo "完整控制台: 模块 WebUI 按钮"
echo "补装 Python: $CTL ensure-py"
echo "命令: $CTL {start|stop|restart|status|logs|clearlog|ensure-py|py-status}"
