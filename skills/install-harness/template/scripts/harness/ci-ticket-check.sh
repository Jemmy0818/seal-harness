#!/usr/bin/env bash
# CI 用：這條分支（相對 <base>）改到 PROTECTED_DIRS 的話，必須對得到一張有效的票。
# 這是唯一擋得住「git commit --no-verify」的一層：本機的 git hook 可以被跳過，CI 跳不過
# （前提：專案有裝 CI；PR 與直接推整合分支都會跑，見 .github/workflows/harness.yml）。
# 用法：scripts/harness/ci-ticket-check.sh <base-ref>（例：origin/main）
# 票從哪裡認：分支名 feature/<票號>…，或這段範圍內 commit 訊息裡寫到的票號。
# 票要存在於 HEAD 的 tickets/，狀態是待開發／開發中；「完成」只在這段範圍裡有改到那張票時才算
# （收尾那次提交會把票改成完成；隨口提到一張舊的完成票不算）。
set -uo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
cd "$HARNESS_ROOT" || exit 1
base="${1:-origin/$INTEGRATION_BRANCH}"
git rev-parse --verify -q "$base" >/dev/null || { echo "⛔ 找不到 ${base}（CI checkout 要 fetch-depth: 0）"; exit 1; }
mb=$(git merge-base "$base" HEAD) || { echo "⛔ 算不出 $base 與 HEAD 的共同祖先"; exit 1; }

# 結案檢查：這段範圍裡才改成「完成」的票，〈驗收標準〉每條都要打勾、附證據
done_now=()
while IFS= read -r f; do
  case "$f" in tickets/README.md|tickets/_TEMPLATE.md|"") continue ;; esac
  [ -f "$f" ] && ticket_newly_done "$f" "$f" "$mb" && done_now+=("$f")
done < <(git diff --name-only --no-renames --diff-filter=AM "$mb" HEAD -- 'tickets/*.md')
if [ "${#done_now[@]}" -gt 0 ]; then
  bash "$(dirname "$0")/ticket-lint.sh" --strict-done "${done_now[@]}" || { echo "⛔ 結案檢查沒過：上面的票改成「完成」，但驗收標準沒有每條都打勾附證據。"; exit 1; }
  echo "OK（結案檢查：${#done_now[@]} 張票）"
fi
[ -z "$PROTECTED_DIRS" ] && { echo "OK（沒有設定 PROTECTED_DIRS）"; exit 0; }

hit=""
while IFS= read -r f; do
  [ -z "$f" ] && continue
  d=$(protected_dir_of "$f") && { hit="$d"; break; }
done < <(git diff --name-only --no-renames "$mb" HEAD)
[ -z "$hit" ] && { echo "OK（沒有改到受保護資料夾）"; exit 0; }

br="${GITHUB_HEAD_REF:-$(git rev-parse --abbrev-ref HEAD)}"
ids=$( { printf '%s\n' "$br" | sed -nE 's#^feature/([A-Z][A-Z0-9]*-[0-9]+).*#\1#p'
         git log --format=%B "$mb..HEAD" | grep -oE '\b[A-Z][A-Z0-9]*-[0-9]+\b'; } | sort -u)
for id in $ids; do
  if tf=$(find_ticket "$id" "$TICKET_DIR"); then
    ticket_valid "$tf" || continue
    case "$(ticket_field "$tf" status)" in
      待開發|開發中) echo "OK（${hit}/ 的改動對得到票 ${id}）"; exit 0 ;;
      完成) if git diff --name-only "$mb" HEAD -- tickets/ | grep -q "/${id}[-.]"; then echo "OK（${hit}/ 的改動對得到票 ${id}，這段範圍把它結案）"; exit 0; fi ;;
    esac
  fi
done
cat <<MSG
⛔ 這條分支改到 ${hit}/，但對不到任何有效的票。
   認票的方式：分支名 feature/<票號>…，或 commit 訊息寫上票號；票要在 tickets/ 裡、狀態是待開發／開發中（完成的票要在這段範圍裡結案才算）。
   找到的候選票號：${ids:-（無）}
MSG
exit 1
