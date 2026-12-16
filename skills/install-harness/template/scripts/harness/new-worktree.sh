#!/usr/bin/env bash
# 開隔離工作區：scripts/harness/new-worktree.sh <票號> [base]
#   → .claude/worktrees/<票號>，分支 feature/<票號>，預設從 origin/<INTEGRATION_BRANCH> 開。
#   票 depends 的票還沒合進整合分支時，從它的分支開：base=origin/feature/<那張票號>
# 一個 session 一個工作區；主目錄只做合流（merge／push／盯部署）。
set -euo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
[ $# -ge 1 ] || { echo "用法：$0 <票號> [base]" >&2; exit 1; }
id="$1"
printf '%s' "$id" | grep -qE "$TICKET_ID_RE" || { echo "票號格式應為 <前綴>-<數字>" >&2; exit 1; }
cd "$HARNESS_ROOT"
git fetch --quiet origin 2>/dev/null || echo "（fetch 失敗，用本機現有的分支）" >&2
base="${2:-origin/$INTEGRATION_BRANCH}"
git rev-parse --verify -q "$base" >/dev/null || base="$INTEGRATION_BRANCH"
dir=".claude/worktrees/$id"
[ -e "$dir" ] && { echo "已經有 $dir 了：cd 進去繼續做" >&2; exit 0; }
if git rev-parse --verify -q "refs/heads/feature/$id" >/dev/null; then
  git worktree add "$dir" "feature/$id"
else
  git worktree add -b "feature/$id" "$dir" "$base"
fi
echo "✅ 工作區：$HARNESS_ROOT/${dir}（從 $base 開）"
echo "   進去後重跑簡報：$HARNESS_ROOT/$dir/scripts/harness/agent-status.sh"
echo "   收工：git worktree remove ${dir}（確認已合流、沒有未提交的東西）"
