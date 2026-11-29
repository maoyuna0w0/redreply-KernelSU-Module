#!/usr/bin/env python3
"""从 webroot/index.html 中抽出内联 <script>，供语法检查使用。"""
import re
import sys

HTML = "webroot/index.html"
with open(HTML, encoding="utf-8") as f:
    text = f.read()

m = re.search(r"<script>(.*?)</script>", text, re.S)
if not m:
    sys.exit("index.html 中找不到 <script> 块")

sys.stdout.write(m.group(1))
