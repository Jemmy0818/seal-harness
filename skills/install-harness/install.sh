#!/usr/bin/env bash
# install-harness：把 template/ 複製進目標專案。已存在的檔案一律跳過（列出來讓 agent 手動合併）。
# 用法：bash install.sh <目標 repo 根目錄> "<專案名稱>"
# 只替換 {{PROJECT_NAME}}／{{DATE}}／{{EXPIRY}}；其餘 {{…}} 與 <!-- 填：… --> 由 agent 照提案填。
set -euo pipefail
SRC="$(cd "$(dirname "$0")/template" && pwd)"
[ $# -ge 2 ] || { echo "用法：$0 <目標 repo 根目錄> \"<專案名稱>\"" >&2; exit 1; }
DST="$(cd "$1" && pwd)"; NAME="$2"
git -C "$DST" rev-parse --show-toplevel >/dev/null 2>&1 || { echo "⛔ $DST 不是 git repo" >&2; exit 1; }
[ -f "$DST/.harness.conf" ] && { echo "⛔ $DST 已經裝過（有 .harness.conf）。要升級請逐檔比對，不要重跑本腳本。" >&2; exit 1; }

DATE="$(date +%Y-%m-%d)"
EXPIRY="$(python3 -c 'import datetime;print((datetime.date.today()+datetime.timedelta(days=90)).isoformat())')"
copied=(); skipped=()
while IFS= read -r -d '' f; do
  rel="${f#"$SRC"/}"
  out="$DST/$rel"
  if [ -e "$out" ]; then skipped+=("$rel"); continue; fi
  mkdir -p "$(dirname "$out")"
  case "$rel" in
    tickets/_TEMPLATE.md|scripts/*|.githooks/*) raw=1 ;;   # 票模板與腳本裡的 {{…}} 是給 new-ticket.sh 用的，不能在安裝時換掉
    *) raw=0 ;;
  esac
  if [ "$raw" = 1 ]; then
    cp -p "$f" "$out"
  else
    python3 - "$f" "$out" "$NAME" "$DATE" "$EXPIRY" <<'PY'
import sys, shutil
src, out, name, date, exp = sys.argv[1:]
try:
    s = open(src, encoding="utf-8").read()
except UnicodeDecodeError:
    shutil.copy2(src, out); sys.exit(0)
s = s.replace("{{PROJECT_NAME}}", name).replace("{{DATE}}", date).replace("{{EXPIRY}}", exp)
open(out, "w", encoding="utf-8").write(s)
shutil.copymode(src, out)
PY
  fi
  copied+=("$rel")
done < <(find "$SRC" -type f ! -name '.DS_Store' -print0 | sort -z)

chmod +x "$DST"/scripts/harness/*.sh "$DST"/.githooks/* 2>/dev/null || true
( cd "$DST" && bash scripts/harness/setup-git-hooks.sh ) || true
mkdir -p "$DST/cache"
for ig in cache/ .claude/worktrees/; do
  if ! grep -qxE "/?${ig%/}/?" "$DST/.gitignore" 2>/dev/null; then
    printf '\n# harness（不進 git）\n%s\n' "$ig" >> "$DST/.gitignore"
    echo "＋ .gitignore 補上 $ig"
  fi
done

echo "== 已複製 ${#copied[@]} 個檔案 =="
for r in "${copied[@]}"; do echo "  + $r"; done
if [ "${#skipped[@]}" -gt 0 ]; then
  echo "== 已存在、跳過 ${#skipped[@]} 個（要手動合併）=="
  for r in "${skipped[@]}"; do echo "  ! $r   ← 模板在 $SRC/$r"; done
fi
echo
echo "下一步：照提案填 .harness.conf 與所有 {{…}}／<!-- 填：… -->，然後跑 bash scripts/harness/check.sh"
