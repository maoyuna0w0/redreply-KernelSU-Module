#!/usr/bin/env bash
# 本地与 CI 共用的静态检查：shell 语法、内联 JS 语法、module.prop 字段、必需文件
set -uo pipefail
cd "$(dirname "$0")/.."

fail=0

echo "== shell 语法 (sh -n) =="
for f in $(find . -name '*.sh' -not -path './.git/*' | sort); do
  if sh -n "$f" 2>/tmp/redlang-sh-err; then
    echo "ok   $f"
  else
    echo "FAIL $f"
    cat /tmp/redlang-sh-err
    fail=1
  fi
done

echo "== 内联 JS 语法 =="
if python3 tools/extract-js.py > /tmp/redlang-ui.js; then
  if command -v node >/dev/null 2>&1; then
    if node --check /tmp/redlang-ui.js; then
      echo "ok   webroot/index.html"
    else
      echo "FAIL webroot/index.html"
      fail=1
    fi
  else
    echo "skip node 未安装"
  fi
else
  echo "FAIL 提取 JS 失败"
  fail=1
fi

echo "== module.prop 字段 =="
for k in id name version versionCode author description; do
  if grep -q "^$k=." module.prop; then
    echo "ok   $k=$(sed -n "s/^$k=//p" module.prop | head -1)"
  else
    echo "MISS $k"
    fail=1
  fi
done

echo "== 必需文件 =="
for f in module.prop customize.sh service.sh action.sh uninstall.sh \
         bin/ctl.sh bin/runner.sh webroot/index.html README.md LICENSE; do
  if [ -f "$f" ]; then echo "ok   $f"; else echo "MISS $f"; fail=1; fi
done

echo "== 敏感信息扫描 =="
if grep -rnE "AppSecret[^A-Za-z]{0,6}[\"'][0-9A-Za-z]{20,}" \
     --include='*.sh' --include='*.html' --include='*.md' --include='*.prop' . 2>/dev/null; then
  echo "FAIL 检出疑似密钥"
  fail=1
else
  echo "ok   未发现硬编码密钥"
fi

if [ "$fail" -eq 0 ]; then
  echo "全部通过"
else
  echo "存在失败项"
fi
exit "$fail"
