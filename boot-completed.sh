#!/system/bin/sh
# ============================================================
# 开机完成后：补装安装阶段未能装上的 Py2Droid
#   安装阶段写下的 /data/adb/redlang/py2droid_pending 可能是
#   一个 zip 路径，或一个下载 URL（当时没网）
#   安装命令按管理器分派：KSU -> ksud，APatch -> apd，Magisk -> magisk
# ============================================================
MODDIR=${0%/*}
DATA=/data/adb/redlang
PENDING=$DATA/py2droid_pending
CACHE=$DATA/cache
LOG=$DATA/logs/redlang.log
PY_MOD=/data/adb/modules/py2droid
PY_MOD_UPD=/data/adb/modules_update/py2droid
PY_PREFIX=/data/adb/py2droid

[ -f "$PENDING" ] || exit 0
mkdir -p "$DATA/logs" "$CACHE" 2>/dev/null
chmod 0700 "$DATA/cache" 2>/dev/null

ts() { date '+%Y-%m-%d %H:%M:%S'; }
say() { echo "[$(ts)] [boot] $*" >> "$LOG"; }

py_ok() {
  [ -f "$PY_MOD/module.prop" ] && return 0
  [ -f "$PY_MOD_UPD/module.prop" ] && return 0
  [ -x "$PY_PREFIX/usr/bin/python3" ] && return 0
  [ -x "$PY_PREFIX/usr/bin/python3.14" ] && return 0
  return 1
}

if py_ok; then
  say "Py2Droid 已存在，清理待安装标记"
  rm -f "$PENDING"
  exit 0
fi

install_module_zip() {
  local z=$1 out rc k
  [ -s "$z" ] || return 1
  if [ -x /data/adb/ksud ]; then k=/data/adb/ksud
  elif command -v ksud >/dev/null 2>&1; then k=$(command -v ksud)
  elif [ -x /data/adb/ksu/bin/ksud ]; then k=/data/adb/ksu/bin/ksud
  else k=""; fi
  if [ -n "$k" ]; then
    out=$("$k" module install "$z" 2>&1); rc=$?
    [ -n "$out" ] && say "ksud: $(echo "$out" | tail -3 | tr '\n' ' ')"
    return $rc
  fi
  if command -v apd >/dev/null 2>&1; then
    out=$(apd module install "$z" 2>&1); rc=$?
    [ -n "$out" ] && say "apd: $(echo "$out" | tail -3 | tr '\n' ' ')"
    return $rc
  fi
  if command -v magisk >/dev/null 2>&1; then
    out=$(magisk --install-module "$z" 2>&1); rc=$?
    [ -n "$out" ] && say "magisk: $(echo "$out" | tail -3 | tr '\n' ' ')"
    return $rc
  fi
  return 1
}

# 放到后台做，别拖住 boot-completed 阶段
(
  SRC=$(head -1 "$PENDING")
  ZIP=""
  case "$SRC" in
    *.zip) ZIP=$SRC ;;
    http://*|https://*)
      if command -v curl >/dev/null 2>&1; then
        curl -fsS -m 8 -o /dev/null https://github.com >/dev/null 2>&1 || { say "网络未就绪，保留标记等下次开机"; exit 0; }
        curl -fL --retry 2 -m 600 -o "$CACHE/py2droid.zip" "$SRC" && ZIP=$CACHE/py2droid.zip
      else
        wget -q -T 8 -O /dev/null https://github.com >/dev/null 2>&1 || { say "网络未就绪，保留标记等下次开机"; exit 0; }
        wget -O "$CACHE/py2droid.zip" "$SRC" && ZIP=$CACHE/py2droid.zip
      fi
      ;;
  esac

  [ -s "$ZIP" ] || { say "Py2Droid 包不可用，保留标记"; exit 0; }

  say "开始补装 Py2Droid：$ZIP"
  if install_module_zip "$ZIP"; then
    if py_ok; then
      rm -f "$PENDING"
      say "Py2Droid 补装成功（重启后生效）"
    else
      say "补装命令成功但未发现目录，保留标记"
    fi
  else
    say "补装失败，保留标记等下次开机"
  fi
) >> "$LOG" 2>&1 &

exit 0
