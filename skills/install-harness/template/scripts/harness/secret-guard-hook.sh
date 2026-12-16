#!/usr/bin/env bash
# PreToolUse（Claude：Read|Edit|Write|MultiEdit|Bash；Codex：apply_patch|Bash）：秘密檔防護。
# 讀、寫、或在指令裡提到 .harness.conf 的 SECRET_PATHS 時擋下（exit 2）。
# 為什麼要有這支：Claude 的 Read／Grep 有 permissions.deny，Codex 沒有對應設定，而且 Codex 讀檔全走 Bash。
# 比對邏輯在 _secret_match.py（檔頭列了擋得到、擋不到的寫法）。
# 邊界（老實寫）：這是字串比對，不是沙箱。用變數或字串拼出路徑、寫成腳本再執行都擋不到；
#   對 Codex 來說這是唯一的一道，比 Claude 弱。真正的保護是把秘密檔移出 repo 目錄。
set -uo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
[ -z "${SECRET_PATHS:-}" ] && exit 0
[ -f "$HARNESS_ROOT/cache/secret-override" ] && exit 0

HIT=$(SECRET_PATHS="$SECRET_PATHS" SECRET_ALLOW="${SECRET_ALLOW:-}" ROOT="$HARNESS_ROOT" python3 "$(dirname "$0")/_secret_match.py" 2>/dev/null || true)

if [ -n "$HIT" ]; then
  cat >&2 <<MSG
⛔ [secret-guard] 擋下：這個動作會碰到秘密檔「${HIT}」（.harness.conf 的 SECRET_PATHS）。
秘密不能讀進對話、也不能由 agent 改。需要裡面的設定，請案主告訴你「要用的是哪個變數名稱」，程式裡用名稱讀取。
（案主明確同意、確有必要：touch cache/secret-override，用完刪掉）
MSG
  exit 2
fi
exit 0
