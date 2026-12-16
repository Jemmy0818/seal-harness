#!/usr/bin/env bash
# SessionStart：注入開場規則＋專案即時狀態（stdout 會放進 agent 的 context）。
# 恢復／壓縮後的 session 不是新 session：不重做簡報、不重問入口。
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 0

# git hooks 是所有 agent 共用的防線；core.hooksPath 不會跟著 clone 走，每次開場補設（平常沒有輸出）
./scripts/harness/setup-git-hooks.sh 2>&1 || true

SOURCE=""
[ -t 0 ] || SOURCE=$(python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("source",""))
except Exception: print("")' 2>/dev/null || true)

if [ "$SOURCE" = "resume" ] || [ "$SOURCE" = "compact" ]; then
  cat <<'MSG'
=== 接續中的 session（恢復／壓縮後）===
這不是新 session：不要重做簡報、不要再判斷入口，沿用已經在用的入口與任務，直接接著做。
下方即時狀態只當「這段時間變了什麼」的參考；有別條 session 動到你正在做的東西，先講一句再繼續。
MSG
else
  cat <<'MSG'
=== Session 開場規則（強制）===
本 session 的第一個回應，不論使用者打了什麼，一律：
1. 以 team-leader 身分產出「專案現況簡報」（直接用下方即時狀態，不要重跑指令）。
2. 照 .agents/skills/team-leader/SKILL.md〈判斷入口〉從第一句話選入口，不要用問的；
   只有沒有任務（只打招呼）、或分不出要改功能還是改協作規則時才問。
3. 簡報最後一行寫「用〈入口〉入口：接下來〈白話寫要做什麼〉。不對請直接說。」
   接著讀該入口的 SKILL.md、帶著任務直接開始。
MSG
fi
echo "=== 專案即時狀態 ==="
./scripts/harness/agent-status.sh 2>&1 || true
exit 0
