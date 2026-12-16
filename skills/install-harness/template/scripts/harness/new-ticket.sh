#!/usr/bin/env bash
# 開一張新票：scripts/harness/new-ticket.sh <前綴> "<標題>"
# 票號自動取該前綴的下一號；檔名 tickets/<前綴>-<號>-<標題>.md
set -euo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
[ $# -ge 2 ] || { echo "用法：$0 <前綴> \"<標題>\"（允許的前綴：${TICKET_PREFIXES:-不限}）" >&2; exit 1; }
prefix="$1"; title="$2"
if [ -n "$TICKET_PREFIXES" ]; then
  ok=""; for p in $TICKET_PREFIXES; do [ "$p" = "$prefix" ] && ok=1; done
  [ -n "$ok" ] || { echo "前綴 $prefix 不在 .harness.conf 的 TICKET_PREFIXES（${TICKET_PREFIXES}）裡" >&2; exit 1; }
fi
printf '%s-1' "$prefix" | grep -qE "$TICKET_ID_RE" || { echo "前綴只能用大寫英文與數字，且英文開頭" >&2; exit 1; }
mkdir -p "$TICKET_DIR"
max=0
for f in "$TICKET_DIR/$prefix"-*.md; do
  [ -f "$f" ] || continue
  n=$(basename "$f" | sed -E "s/^$prefix-([0-9]+).*/\1/")
  case "$n" in ''|*[!0-9]*) continue ;; esac
  [ "$((10#$n))" -gt "$max" ] && max=$((10#$n))
done
id="$prefix-$((max+1))"
safe=$(printf '%s' "$title" | tr '/ ' '--')
out="$TICKET_DIR/$id-$safe.md"
python3 - "$TICKET_DIR/_TEMPLATE.md" "$out" "$id" "$title" "$(date +%Y-%m-%d)" <<'PY'
import sys
src,out,i,t,d=sys.argv[1:]
s=open(src,encoding='utf-8').read().replace('{{ID}}',i).replace('{{TITLE}}',t).replace('{{DATE}}',d)
open(out,'w',encoding='utf-8').write(s)
PY
echo "$out"
