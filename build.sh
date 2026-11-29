#!/usr/bin/env bash
# 打包成可安装的 Magisk / KernelSU 模块 zip
# 用法:
#   ./build.sh                                  # 用 bin/redlang_android_aarch64
#   REDLANG_BIN=/path/to/binary ./build.sh      # 指定二进制路径
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(sed -n 's/^version=//p' module.prop | head -1)
BIN=${REDLANG_BIN:-bin/redlang_android_aarch64}
OUT="dist/RedLang_Module_${VERSION}.zip"

if [ -z "${VERSION:-}" ]; then
  echo "module.prop 里读不到 version" >&2
  exit 1
fi
if [ ! -f "$BIN" ]; then
  cat >&2 <<EOF
缺少二进制: $BIN

把 redlang_android_aarch64 放到 bin/ 目录，或者:
  REDLANG_BIN=/path/to/redlang_android_aarch64 ./build.sh
EOF
  exit 1
fi

mkdir -p dist
python3 - "$BIN" "$OUT" <<'PY'
import os, stat, sys, zipfile

bin_path, out = sys.argv[1], sys.argv[2]
files = [
    "module.prop", "customize.sh", "service.sh", "boot-completed.sh", "action.sh", "uninstall.sh",
    "README.md", "LICENSE",
    "bin/ctl.sh", "bin/runner.sh",
    "webroot/index.html",
]
exec_set = {
    "customize.sh", "service.sh", "boot-completed.sh", "action.sh", "uninstall.sh",
    "ctl.sh", "runner.sh",
}

def mode_for(path):
    name = os.path.basename(path)
    if name in exec_set:
        return 0o755
    if name == "redlang_android_aarch64":
        return 0o755
    return 0o644

with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for f in files:
        if not os.path.isfile(f):
            sys.exit("缺少文件: " + f)
        zi = zipfile.ZipInfo(f, date_time=(2020, 1, 1, 0, 0, 0))
        zi.external_attr = (stat.S_IFREG | mode_for(f)) << 16
        zi.compress_type = zipfile.ZIP_DEFLATED
        with open(f, "rb") as fh:
            z.writestr(zi, fh.read())
    zi = zipfile.ZipInfo("bin/redlang_android_aarch64", date_time=(2020, 1, 1, 0, 0, 0))
    zi.external_attr = (stat.S_IFREG | 0o755) << 16
    zi.compress_type = zipfile.ZIP_DEFLATED
    with open(bin_path, "rb") as fh:
        z.writestr(zi, fh.read())
PY

SIZE=$(wc -c < "$OUT")
SHA=$(sha256sum "$OUT" | cut -d' ' -f1)
echo "输出: $OUT"
echo "大小: $((SIZE / 1024 / 1024)) MiB"
echo "SHA256: $SHA"
