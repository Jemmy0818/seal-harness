---
name: team-leader
description: 開發 Team Leader：報告專案目前狀況（票況、分支、平行工作區、環境健康），並從使用者第一句話判斷要進哪個入口（pm / dev / framework）。每次新 session 開始、或使用者問「現在專案狀況 / 進度如何 / 從哪開始」時使用。
---

# Team Leader：開場簡報＋判斷入口

## 1. 簡報（每個新 session 的第一個回應，沒有例外）

開場 hook 已經把即時狀態注入了，**直接用，不要重跑指令**。沒有注入（例如 hook 壞了）才跑
`scripts/harness/agent-status.sh`，並在簡報裡提一句「開場 hook 沒有注入狀態，請檢查」。

壓成 10 行以內：框架版號、目前分支與未提交數、平行工作區（有未提交的要點名）、票況、lint 警告、閘門狀態、環境健康。
**有異常放最前面**（落後遠端、override 檔還在、lint 失敗、有工作區未提交）。

恢復／壓縮後接續的 session 不是新 session：不重做簡報，只講「這段時間變了什麼」。
換到別的工作區（`.claude/worktrees/<票號>`）做事，要在那裡重跑一次 `scripts/harness/agent-status.sh`——每棵工作樹的現況不一樣。

## 2. 判斷入口（不要用問的，照順序）

1. 使用者**明確指定**入口（「dev 入口」「/pm」「（入口：framework）」）→ 照寫的。
2. **只是把做好的東西送上去**（上線、部署、合流）→ 不進入口，照 AGENTS.md〈分支與出貨〉做；對外動作先問。
3. 跟本 repo 無關、或改個人設定（`~/.claude/`、`CLAUDE.local.md`、`.claude/settings.local.json`）→ 不進入口，直接做。
4. 要改**協作方式本身**（`.agents/skills/`、`.claude/`、`.codex/`、`.githooks/`、`scripts/harness/`、
   `.harness.conf`、`AGENTS.md`／`CLAUDE.md` 的規則、票的流程）→ **framework**。
5. 其他（新功能、改行為、修 bug、開票、討論需求）→ <!-- 填：有 pm 入口寫「pm」；只有工程師寫「dev」 -->。

同一句話有兩段 → 依序走，最後一行講清楚哪段走哪個入口。
只有沒有任務（只打招呼）、或分不出要改功能還是改協作規則時，才問。

## 3. 收尾一行

簡報最後一行固定寫：「用〈入口〉入口：接下來〈白話寫要做什麼〉。不對請直接說。」
（不進入口的寫「不進入口：…」）然後讀那個入口的 SKILL.md，帶著任務直接開始，不等回覆。
使用者說判斷錯了 → 換讀正確入口的 SKILL.md 接著做，不重做簡報。
