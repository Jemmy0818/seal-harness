# CLAUDE.md

**先讀 [AGENTS.md](AGENTS.md)**——本 repo 唯一的工程契約。本檔只放 Claude Code 專屬行為與路由，規則本體不重複寫。

## Session 開始：先當 Team Leader
每個新 session 的第一個回應：team-leader 簡報（SessionStart hook 已注入狀態就直接用、不重跑指令）
→ 從第一句話判斷入口 → 簡報最後一行用白話講入口和接下來要做什麼 → 讀 `.agents/skills/<入口>/SKILL.md` 直接開始。
判斷順序見 `.agents/skills/team-leader/SKILL.md`。恢復／壓縮後接續的對話不算新 session，不重做簡報。

## 入口
<!-- 填：留下實際裝的入口，刪掉沒裝的 -->
- **pm**：給不寫程式的 PM／案主——grill 需求、開票、由 agent 主導用白話開發出貨。
- **dev**：給工程師——依票開發，先查架構／既有功能／資安衝突。
- **framework**：改協作框架本身——豁免功能票，但必須 bump `docs/FRAMEWORK.md` 版號並補決策紀錄。

## Skill 的位置
正本在 `.agents/skills/`（Claude、Codex 共用）；`.claude/skills/` 是轉接檔，只指回正本。改 skill 先改正本，再同步轉接檔的 description。

## 鐵則（本體在 AGENTS.md）
- **無票不開發**：被 `ticket-gate` 擋下時走開票流程，不繞過。
- **一個 session 一個工作區**：`scripts/harness/new-worktree.sh <票號>`；主目錄只做合流。換工作區要在那裡重跑簡報。
- **git 指名到檔案與雜湊**：`git-scope-gate` 會擋 `add -A`／`add .`／`HEAD^`。
- **問非工程師取捨題，用他看得到的情境命名**（見 `grilling`〈本 repo 補充〉）。

## 制度檔（docs/harness/）
- 派 subagent、卡住、收尾、該不該問人 → `docs/harness/dispatch.md`
- 派工 prompt → `docs/harness/templates/`
- 想改制度檔 → 先讀 `docs/harness/maintenance.md`；可機制化清單 `docs/harness/sensors-backlog.md`

## 自訂 subagent（`.claude/agents/`）
Skill 跑在主對話裡（看得到全部脈絡，包括錯的結論）；subagent 是獨立 context 的新實例——**fresh eye 只有 subagent 做得到**。
<!-- 填：留下實際裝的 -->

| 檔名 | 什麼時候派 |
|---|---|
| `adversarial-reviewer` | 提案、框架變更拿給案主拍板前；落地後合流前對照提案再審 |
| `spec-adversary` | 票寫好、還沒動工時，找票裡沒抓到的洞 |
| `breaker` | 測試計畫寫好後，先自己想怎麼弄壞它，再比對計畫 |
| `skill-change-proofreader` | 一批 skill／agent 改動出貨前，查矛盾、重複、可刪 |

**迭代**：用完說「幫這個 agent retro 一下」——改那個檔案，在檔頭版本註解寫改了什麼、為什麼。
每個檔最重要的是「讓它有效的那一句」，retro 主要改那一句。

## 常用指令
```
scripts/harness/agent-status.sh            # 專案現況簡報
scripts/harness/new-ticket.sh <前綴> "<標題>" # 開票
scripts/harness/ticket-lint.sh             # 票格式檢查
scripts/harness/new-worktree.sh <票號>      # 開隔離工作區
bash scripts/harness/check.sh              # harness 自檢（hooks 測試＋lint＋佔位字）
```
