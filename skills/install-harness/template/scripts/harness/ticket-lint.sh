#!/usr/bin/env bash
# 檢查 tickets/ 的格式與一致性。有錯誤 exit 1；警告不影響結果。
#   錯誤：frontmatter 缺 id/title/status、status 不是四種之一、檔名開頭跟 id 不同、id 格式錯、
#         id 重複、前綴不在 TICKET_PREFIXES、缺必要段落、殘留 git 衝突標記。
#   警告：開發中但沒填 owner。
#   完成的票：〈驗收標準〉每條都要打勾、附「證據：」。加 --strict-done 時是錯誤（pre-commit／CI 對「這次才改成完成」的票用），
#   沒加時只警告（舊的完成票不會因為升級框架就整片變紅）。
# 用法：ticket-lint.sh [--strict-done] [<票檔>…]（沒給票檔＝檢查 tickets/ 全部）
set -uo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
strict_done=0
if [ "${1:-}" = "--strict-done" ]; then strict_done=1; shift; fi
# 〈驗收標準〉逐條檢查（跳過 <!-- --> 註解）。印出問題，一行一條；沒問題什麼都不印。
done_problems() {
  awk '
    /^## / { insec = ($0 ~ /^## 驗收標準/); next }
    !insec { next }
    { line = $0 }
    incom { if (line ~ /-->/) { incom = 0; sub(/.*-->/, "", line) } else next }
    { while (match(line, /<!--/)) { pre = substr(line, 1, RSTART - 1); rest = substr(line, RSTART + 4);
        if (match(rest, /-->/)) line = pre substr(rest, RSTART + 3); else { line = pre; incom = 1 } } }
    match(line, /^[ \t]*[-*] \[[ xX]\]/) {
      box = substr(line, RSTART, RLENGTH); text = substr(line, RSTART + RLENGTH); gsub(/^[ \t]+|[ \t]+$/, "", text)
      if (text == "") next
      n++
      if (box !~ /\[[xX]\]/) print "  - 第 " n " 條沒打勾：「" text "」"
      else if (text !~ /證據[：:][ \t]*[^ \t]/) print "  - 第 " n " 條缺證據：「" text "」→ 句尾加「— 證據：<測試名稱／截圖路徑／指令輸出>」"
    }
    END { if (n == 0) print "  - 驗收標準是空的：至少要有一條能打 ✅❌ 的條件" }
  ' "$1"
}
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
  if [ "$st" = "完成" ]; then
    probs=$(done_problems "$f")
    if [ -n "$probs" ] && [ "$strict_done" = 1 ]; then
      echo "[ticket-lint][error] ${b}：改成「完成」前，〈驗收標準〉每條都要打勾並附證據："
      echo "$probs"
      echo "  驗不了的條件不要刪掉或改弱：改回「開發中」，在〈開發備註〉寫明卡在哪、需要誰決定。"
      err=1
    elif [ -n "$probs" ]; then
      echo "[ticket-lint][warn] ${b}：完成但〈驗收標準〉沒有每條都打勾附證據（舊票可略；新結案的票 commit／CI 會擋）"
    fi
  fi
done
if [ "$err" = 0 ]; then echo "OK（$n 張票通過）"; else echo "FAILED"; fi
exit "$err"
