#!/system/bin/sh
# ============================================================
# RedLang 模块安装脚本
#   兼容 Magisk / KernelSU（含 Next、ReSukiSU）/ APatch
#   注意：webroot 目录的权限与 SELinux 上下文由 KernelSU 自动设置，
#   这里按官方要求不主动修改该目录
# ============================================================
SKIPUNZIP=0

ui_print "- RedLang 红色问答 自启模块 v1.0.1"
ui_print "- 安装器: $MODPATH"

case "$(getprop ro.product.cpu.abi)" in
  arm64*|arm64-v8a) ui_print "- ABI 检查通过: arm64" ;;
  *) ui_print "! 当前 ABI 为 $(getprop ro.product.cpu.abi)，二进制为 aarch64" ;;
esac

setperm() {
  if command -v set_perm >/dev/null 2>&1; then
    set_perm "$1" 0 0 "$2"
  else
    chmod "$2" "$1"
  fi
}

ui_print "- 设置权限（webroot 交给管理器）"
setperm "$MODPATH/module.prop" 0644
setperm "$MODPATH/customize.sh" 0755
setperm "$MODPATH/service.sh" 0755
setperm "$MODPATH/action.sh" 0755
setperm "$MODPATH/uninstall.sh" 0755
setperm "$MODPATH/README.md" 0644
setperm "$MODPATH/bin" 0755
setperm "$MODPATH/bin/ctl.sh" 0755
setperm "$MODPATH/bin/runner.sh" 0755
setperm "$MODPATH/bin/redlang_android_aarch64" 0755

ui_print "- 初始化数据目录 /data/adb/redlang"
mkdir -p /data/adb/redlang/app /data/adb/redlang/work /data/adb/redlang/logs
chmod 0771 /data/adb/redlang /data/adb/redlang/app /data/adb/redlang/work /data/adb/redlang/logs 2>/dev/null

[ -f /data/adb/redlang/args ] || printf '' > /data/adb/redlang/args
[ -f /data/adb/redlang/autostart ] || echo on > /data/adb/redlang/autostart

ui_print "- 安装完成，重启后自动后台运行"
ui_print "- 控制台: 模块卡片 WebUI 按钮"
ui_print "- 终端: /data/adb/modules/redlang/bin/ctl.sh status"
ui_print "- 服务网页: http://127.0.0.1:1207/redlang/"
