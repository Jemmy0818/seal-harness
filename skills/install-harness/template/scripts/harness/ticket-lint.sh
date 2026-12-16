#!/usr/bin/env bash
# 檢查 tickets/ 的格式與一致性。有錯誤 exit 1；警告不影響結果。
#   錯誤：frontmatter 缺 id/title/status、status 不是四種之一、檔名開頭跟 id 不同、id 格式錯、
#         id 重複、前綴不在 TICKET_PREFIXES、缺必要段落、殘留 git 衝突標記。
#   警告：開發中但沒填 owner。
# 用法：ticket-lint.sh（檢查 tickets/ 全部）或 ticket-lint.sh <票檔>…（只檢查這幾張；pre-commit 用）
set -uo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
if [ "$#" -gt 0 ]; then set -- "$@"; else
  [ -d "$TICKET_DIR" ] || { echo "OK（沒有 tickets/）"; exit 0; }
  set -- "$TICKET_DIR"/*.md
fi
REQUIRED_SECTIONS="## 目的 ## 使用角色與情境 ## 逼問紀錄 ## 這次可能會弄壞什麼 ## 驗收標準 ## 邊界"
err=0; n=0; ids=""
for f in "$@"; do
  [ -f "$f" ] || continue
  b=$(basename "$f")
  case "$b" in README.md|_TEMPLATE.md) continue ;; esac
  n=$((n+1))
  id=$(ticket_field "$f" id); title=$(ticket_field "$f" title); st=$(ticket_field "$f" status)
  [ -n "$id" ] || { echo "[ticket-lint][error] ${b}：frontmatter 缺 id"; err=1; continue; }
  [ -n "$title" ] || { echo "[ticket-lint][error] ${b}：缺 title"; err=1; }
  printf '%s' "$id" | grep -qE "$TICKET_ID_RE" || { echo "[ticket-lint][error] ${b}：id「${id}」格式應為 <前綴>-<數字>"; err=1; }
  case "$b" in "$id"-*|"$id".md) ;; *) echo "[ticket-lint][error] ${b}：檔名開頭應為 $id"; err=1 ;; esac
  case "$st" in 待開發|開發中|完成|作廢) ;; *) echo "[ticket-lint][error] ${b}：status「${st}」應為 待開發／開發中／完成／作廢"; err=1 ;; esac
  if [ -n "$TICKET_PREFIXES" ]; then
    p="${id%-*}"; ok=""; for q in $TICKET_PREFIXES; do [ "$q" = "$p" ] && ok=1; done
    [ -n "$ok" ] || { echo "[ticket-lint][error] ${b}：前綴 $p 不在 TICKET_PREFIXES（${TICKET_PREFIXES}）"; err=1; }
  fi
  case " $ids " in *" $id "*) echo "[ticket-lint][error] ${b}：id $id 重複"; err=1 ;; esac
  ids="$ids $id"
  if [ "$st" != "作廢" ]; then
    for s in $REQUIRED_SECTIONS; do
      [ "$s" = "##" ] && continue
      grep -q "^## $s" "$f" || { echo "[ticket-lint][error] ${b}：缺段落「## ${s}」"; err=1; }
    done
  fi
  grep -qE '^(<<<<<<<|>>>>>>>)( |$)|^=======$' "$f" && { echo "[ticket-lint][error] ${b}：有 git 衝突標記"; err=1; }
  [ "$st" = "開發中" ] && [ -z "$(ticket_field "$f" owner)" ] && echo "[ticket-lint][warn] ${b}：開發中但沒填 owner（多 session 時請領票）"
done
if [ "$err" = 0 ]; then echo "OK（$n 張票通過）"; else echo "FAILED"; fi
exit "$err"
