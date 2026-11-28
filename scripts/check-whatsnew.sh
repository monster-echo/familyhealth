#!/usr/bin/env bash
# whatsnew/*.txt 预检：应用市场「版本更新说明」单语言上限 500 字（字符数，不是字节）。
# 打 harmony-v* tag 前跑一遍，避免 CI/AGC 侧被截断或静默丢弃。
# 用法：./scripts/check-whatsnew.sh [文件...]（默认检查 whatsnew/*.txt）
set -euo pipefail

cd "$(dirname "$0")/.."

shopt -s nullglob
if [ $# -gt 0 ]; then
  FILES=("$@")
else
  FILES=(whatsnew/*.txt)
fi

if [ ${#FILES[@]} -eq 0 ]; then
  echo "❌ 没有找到 whatsnew/*.txt（应用市场更新说明会缺失）"
  exit 1
fi

PYTHON="${PYTHON:-python3}"
command -v "$PYTHON" >/dev/null 2>&1 || {
  echo "❌ 找不到 python3，无法可靠统计中文字符数（可用 PYTHON=/path/to/python3 指定）"
  exit 1
}

fail=0
for f in "${FILES[@]}"; do
  [ -f "$f" ] || {
    echo "❌ 文件不存在：$f"
    fail=1
    continue
  }

  # 字符数用 Python 统计（避免 C locale 下 bash ${#} 按字节计数）
  read -r CHARS BYTES LINES CRLF <<<"$("$PYTHON" - "$f" <<'PY'
import sys
p = sys.argv[1]
raw = open(p, 'rb').read()
text = raw.decode('utf-8', errors='replace')
crlf = sum(1 for line in raw.split(b'\n') if line.endswith(b'\r'))
text = text.replace('\r\n', '\n').replace('\r', '\n')
print(len(text), len(raw), text.count('\n') + 1, crlf)
PY
)"

  echo "--- $f"
  echo "    字符数：$CHARS / 500（字节 ${BYTES}，行数 ${LINES}）"

  status="ok"
  if [ "$CHARS" -gt 500 ]; then
    echo "    ❌ 超过 500 字上限（$CHARS 字），AGC 侧会被截断或拒绝"
    fail=1
    status="too-long"
  fi
  if [ "$CRLF" -gt 0 ]; then
    echo "    ⚠️  含 CRLF 行尾 $CRLF 行，建议转成 LF（CI 会剥离 \\r，但 git diff 会变脏）"
  fi
  if [ ! -s "$f" ]; then
    echo "    ❌ 文件为空"
    fail=1
  fi

  # 预览：模拟 workflow 写入 AGC 的纯文本（去掉多余空行）
  echo "    预览："
  sed 's/\r$//' "$f" | sed '/^[[:space:]]*$/d' | sed 's/^/      /'

  # git 提交状态（仅在 git 仓库且非 CI 时提示；CI 用的是提交版）
  if [ -z "${CI:-}" ] && git rev-parse --git-dir >/dev/null 2>&1; then
    if ! git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
      echo "    ⚠️  未纳入 git（CI checkout 后读不到该文件）"
    elif [ -n "$(git diff HEAD -- "$f" 2>/dev/null)" ]; then
      echo "    ⚠️  有未提交修改（发布流水线用的是提交版）"
    fi
  fi

  [ "$status" = "ok" ] && echo "    ✅ 通过"
  echo ""
done

if [ "$fail" -ne 0 ]; then
  echo "❌ whatsnew 预检未通过，先修复再打 tag"
  exit 1
fi
echo "✅ whatsnew 预检通过（全部 ≤ 500 字）"
