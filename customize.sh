#!/system/bin/sh
# ============================================================
# RedReply 模块安装脚本
#   兼容 Magisk / KernelSU（含 Next、ReSukiSU）/ APatch
#   webroot 目录的权限与 SELinux 上下文由管理器自动设置，这里不修改
# ============================================================
SKIPUNZIP=0

ui_print "- RedReply 模块 v1.1.0"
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
setperm "$MODPATH/boot-completed.sh" 0755
setperm "$MODPATH/action.sh" 0755
setperm "$MODPATH/uninstall.sh" 0755
setperm "$MODPATH/README.md" 0644
setperm "$MODPATH/bin" 0755
setperm "$MODPATH/bin/ctl.sh" 0755
setperm "$MODPATH/bin/runner.sh" 0755
setperm "$MODPATH/bin/redlang_android_aarch64" 0755

ui_print "- 初始化数据目录 /data/adb/redlang"
mkdir -p /data/adb/redlang/app /data/adb/redlang/work /data/adb/redlang/logs /data/adb/redlang/cache
chmod 0700 /data/adb/redlang /data/adb/redlang/app /data/adb/redlang/work \
             /data/adb/redlang/logs /data/adb/redlang/cache 2>/dev/null

[ -f /data/adb/redlang/args ] || printf '' > /data/adb/redlang/args
[ -f /data/adb/redlang/autostart ] || echo on > /data/adb/redlang/autostart

# ============================================================
# 依赖检测：Py2Droid（系统级 Python 3）
#
# 依据 KernelSU 官方文档（guide/module.html#customization）：
#   customize.sh 内可用 ui_print / abort / set_perm / set_perm_recursive，
#   没有交互输入 API；因此音量键由 getevent 直接读 /dev/input 实现。
# 安装其它模块的命令按 Root 管理器分派（与常见模块 yj_install_module 一致）：
#   KernelSU -> ksud module install <zip>
#   APatch    -> apd  module install <zip>
#   Magisk    -> magisk --install-module <zip>
# ============================================================
PY_MOD_DIR=/data/adb/modules/py2droid
PY_MOD_UPD_DIR=/data/adb/modules_update/py2droid
PY_PREFIX=/data/adb/py2droid
PY_CACHE=/data/adb/redlang/cache
PY_PENDING=/data/adb/redlang/py2droid_pending
PY_FALLBACK_URL="https://github.com/Mrakorez/py2droid/releases/download/v0.3.8/py2droid-v0.3.8.zip"

py2droid_installed() {
  [ -f "$PY_MOD_DIR/module.prop" ] && return 0
  [ -f "$PY_MOD_UPD_DIR/module.prop" ] && return 0
  [ -x "$PY_PREFIX/usr/bin/python3" ] && return 0
  [ -x "$PY_PREFIX/usr/bin/python3.14" ] && return 0
  return 1
}

py2droid_version() {
  sed -n 's/^version=//p' "$PY_MOD_DIR/module.prop" 2>/dev/null | head -1
}

# 读音量键：输出 up / down / none（默认 6 秒无操作视为 none）
# 不用进程替换、不用管道子 shell、不 wait：任何 sh 都能跑，也不会留下孤儿进程
ask_volume_key() {
  local t=${1:-6} tmp line pid i
  if ! command -v getevent >/dev/null 2>&1; then
    echo none
    return 0
  fi
  tmp="${TMPDIR:-/data/local/tmp}/.volkey.$$"
  rm -f "$tmp" 2>/dev/null

  getevent -ql > "$tmp" 2>/dev/null &
  pid=$!

  i=0
  while [ $i -lt $t ]; do
    grep -q 'KEY_VOLUME' "$tmp" 2>/dev/null && break
    sleep 1
    i=$((i + 1))
  done

  kill "$pid" 2>/dev/null

  line=$(grep 'KEY_VOLUME' "$tmp" 2>/dev/null | head -1)
  rm -f "$tmp" 2>/dev/null

  case "$line" in
    *KEY_VOLUMEUP*)   echo up ;;
    *KEY_VOLUMEDOWN*) echo down ;;
    *)                echo none ;;
  esac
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

# 安装一个模块 zip：按 Root 管理器分派
install_module_zip() {
  local z=$1 out rc k apd
  [ -s "$z" ] || return 1

  if [ -x /data/adb/ksud ]; then k=/data/adb/ksud
  elif command -v ksud >/dev/null 2>&1; then k=$(command -v ksud)
  elif [ -x /data/adb/ksu/bin/ksud ]; then k=/data/adb/ksu/bin/ksud
  else k=""; fi

  if [ -n "$k" ]; then
    out=$("$k" module install "$z" 2>&1); rc=$?
    [ -n "$out" ] && printf '%s\n' "$out" | while IFS= read -r l; do
      [ -n "$l" ] && ui_print "    $l"
    done
    return $rc
  fi

  if command -v apd >/dev/null 2>&1; then
    out=$(apd module install "$z" 2>&1); rc=$?
    [ -n "$out" ] && printf '%s\n' "$out" | while IFS= read -r l; do ui_print "    $l"; done
    return $rc
  fi

  if command -v magisk >/dev/null 2>&1; then
    out=$(magisk --install-module "$z" 2>&1); rc=$?
    [ -n "$out" ] && printf '%s\n' "$out" | while IFS= read -r l; do
      [ -n "$l" ] && ui_print "    $l"
    done
    return $rc
  fi

  return 1
}

ui_print ""
ui_print "- 检查 Python 环境 (Py2Droid)"
if py2droid_installed; then
  ui_print "- 已检测到 Py2Droid ${PY_VERSION:-$(py2droid_version)}，跳过"
else
  ui_print "! 未检测到 Py2Droid 模块"
  ui_print "  Py2Droid 提供系统级 Python 3，缺少时红色问答的 pyserver 起不来"
  ui_print "  项目地址: https://github.com/Mrakorez/py2droid"
  ui_print "  现在从 GitHub 实时下载并安装吗？（约 18 MB，不内置在本模块里）"
  ui_print "  >> 音量上 = 是    音量下 = 否    6 秒无操作 = 否 <<"

  PY_KEY=$(ask_volume_key 6)
  case "$PY_KEY" in
    up)
      ui_print "- 收到按键：是，开始下载"
      mkdir -p "$PY_CACHE"
      chmod 0700 "$PY_CACHE" 2>/dev/null
      if download_file "$PY_FALLBACK_URL" "$PY_CACHE/py2droid.zip"; then
        ui_print "- 下载完成：$(wc -c < "$PY_CACHE/py2droid.zip" | tr -d ' ') 字节，开始安装"
        if install_module_zip "$PY_CACHE/py2droid.zip"; then
          if py2droid_installed; then
            rm -f "$PY_PENDING"
            ui_print "- Py2Droid 安装成功，重启后可用"
          else
            ui_print "! 安装命令成功但未发现 py2droid 目录"
            echo "$PY_CACHE/py2droid.zip" > "$PY_PENDING"
            ui_print "- 已记录，开机后自动重试"
          fi
        else
          echo "$PY_CACHE/py2droid.zip" > "$PY_PENDING"
          ui_print "! 安装命令失败，已记录；开机后自动重试"
        fi
      else
        echo "$PY_FALLBACK_URL" > "$PY_PENDING"
        ui_print "! 下载失败（网络不可用？），已记录；开机联网后自动补装"
      fi
      chmod 0600 "$PY_PENDING" 2>/dev/null
      ;;
    down)
      ui_print "- 收到按键：否，跳过 Py2Droid"
      ui_print "  之后可在模块 WebUI 点「安装 Python 环境」随时补装"
      ;;
    *)
      ui_print "- 未检测到按键，默认跳过"
      ui_print "  之后可在模块 WebUI 点「安装 Python 环境」随时补装"
      ;;
  esac
fi

ui_print ""
ui_print "- 安装完成，重启后自动后台运行"
ui_print "- 控制台: 模块卡片 WebUI 按钮"
ui_print "- 终端: /data/adb/modules/redlang/bin/ctl.sh status"
ui_print "- 服务网页: http://127.0.0.1:1207/redlang/"
