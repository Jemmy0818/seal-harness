#!/usr/bin/env bash
# PreToolUse（Claude：Edit|Write|MultiEdit|NotebookEdit；Codex：apply_patch）：無票不開發。
# 要寫入 .harness.conf 的 PROTECTED_DIRS 裡的檔案時，必須有「待開發／開發中」的票，否則擋下（exit 2）。
# Claude 與 Codex 都是 exit 2 擋下、stderr 回給 agent（Codex 0.178 實測）。
#
# 工作區：開發在 .claude/worktrees/<名稱>/ 裡做，先去掉那段路徑再判斷。
#   - 名稱是票號 → 只看那一張票。
#   - 名稱不是票號 → 退回「有任何待開發／開發中的票就放行」。
# 逃生口：案主同意後 touch cache/hotfix-override（救火用），修完刪掉並補票。
# 邊界（老實寫）：
#   ・名稱不是票號的工作區，分不出這次修改屬於哪張票。
#   ・用 Bash（sed、echo >）寫檔擋不到 → 由 .githooks/pre-commit 在提交時補擋。
set -uo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
ROOT="$HARNESS_ROOT"
[ -z "$PROTECTED_DIRS" ] && exit 0

PATHS=$(hook_target_paths)
[ -z "$PATHS" ] && exit 0               # 拿不到路徑（非檔案類工具、壞掉的 JSON）→ 放行

if [ "$OVERRIDE_BY_HUMAN_ONLY" = "yes" ] && printf '%s\n' "$PATHS" | grep -qE '/cache/[^/]*-override$'; then
  echo "⛔ [override] 本專案規定緊急放行開關只能由案主自己在終端機建立（.harness.conf 的 OVERRIDE_BY_HUMAN_ONLY=yes）。請告訴案主要建哪一個、為什麼。" >&2
  exit 2
fi

while IFS= read -r FILE_PATH; do
  [ -z "$FILE_PATH" ] && continue
  WT=""; WT_NAME=""; MAIN="$HARNESS_MAIN"
  case "$FILE_PATH" in
    */.claude/worktrees/*/*)
      # 工作區：主目錄＝.claude/worktrees 前面那段。Codex 在工作區裡跑的是工作區那份腳本，
      # HARNESS_ROOT 會是工作區，所以主目錄要從路徑算，不能用 HARNESS_ROOT。
      after="${FILE_PATH#*/.claude/worktrees/}"
      WT_NAME="${after%%/*}"
      REL="${after#*/}"
      MAIN="${FILE_PATH%%/.claude/worktrees/*}"
      WT="$MAIN/.claude/worktrees/$WT_NAME"
      ;;
    "$ROOT"/*) REL="${FILE_PATH#"$ROOT"/}" ;;
    "$HARNESS_MAIN"/*) REL="${FILE_PATH#"$HARNESS_MAIN"/}" ;;
    *) continue ;;                        # repo 外的檔案不管
  esac

  hit=$(protected_dir_of "$REL") || continue

  [ -f "$MAIN/cache/hotfix-override" ] && exit 0
  [ -n "$WT" ] && [ -f "$WT/cache/hotfix-override" ] && exit 0

  if printf '%s' "$WT_NAME" | grep -qE "$TICKET_ID_RE"; then
    if f=$(find_ticket "$WT_NAME" "$MAIN/tickets" "$WT/tickets"); then   # 主目錄那份為準
      ticket_is_open "$f" && continue
      st="$(ticket_field "$f" status)"
      echo "⛔ [ticket-gate] 工作區 $WT_NAME 對應的票狀態是「${st:-沒填}」，不是待開發／開發中，不能改 ${hit}/ 的檔案。" >&2
      echo "   要繼續：把票改成「開發中」（確定要做這張），或開一張新票。" >&2
      exit 2
    fi
    echo "⛔ [ticket-gate] 找不到工作區 $WT_NAME 對應的票（tickets/${WT_NAME}-*.md）。先開票：scripts/harness/new-ticket.sh" >&2
    exit 2
  fi

  any_open_ticket "$MAIN/tickets" ${WT:+"$WT/tickets"} && continue

  cat >&2 <<MSG
⛔ [ticket-gate] 擋下：要改 ${hit}/ 的檔案，但 tickets/ 沒有「待開發／開發中」的票。
本專案規則：產品程式碼的行為變更必須有票（見 AGENTS.md〈核心原則〉）。
要繼續：
  1. 開票：scripts/harness/new-ticket.sh <前綴> "<標題>"，把需求問清楚寫進票，狀態改成「開發中」。
  2. 救火（案主明確同意）：touch cache/hotfix-override，修完刪掉並補票。
不要改用其他方法寫檔繞過：提交時 .githooks/pre-commit 一樣會擋。
MSG
  exit 2
done <<< "$PATHS"
exit 0
