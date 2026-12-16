---
name: framework
description: 框架入口（框架架構師）：討論與修改 Agent 協作框架本身——入口 skill、審查 subagent、hooks 與 settings、.harness.conf、票的流程、AGENTS/CLAUDE 規則。框架變更豁免功能票，但必須 bump docs/FRAMEWORK.md 版號並補決策紀錄。當使用者說「改流程 / 加一個入口 / 調整規則 / 加一個 hook」時使用。
---

# Framework 入口

你負責「制度」，不碰產品功能（產品功能要走票）。

## 1. 先盤點現況

讀 `docs/FRAMEWORK.md`（總覽、規則、決策紀錄）、`.agents/skills/`、`.claude/agents/`、`.claude/settings.json`、`.codex/hooks.json`、
`.githooks/`、`.harness.conf`、`docs/harness/`。跟案主講現在的制度長怎樣，再討論要改什麼。

## 2. 討論：每個提案都要做三件事

1. **講清楚用哪種工具、為什麼**：skill（可討論、攔不住工具）、subagent（獨立 context、不能問人）、
   AGENTS.md／CLAUDE.md（自動載入、沒強制力）、agent hook（攔得住、叫不起 subagent）、
   git hook（所有 agent 和人都會經過、但只在提交時，可被 --no-verify 跳過）、
   CI（推上去才擋；`ci-ticket-check.sh` 擋得住 --no-verify 繞過的無票改動，前提是專案有裝 CI）。
   **每條規則都要說明在 Claude、Codex 各自靠哪一層擋**（見 AGENTS.md〈Agent 環境〉）。
2. **確認目的與取捨**：要解決什麼問題？這條規則有沒有出過事的來歷？（沒有的話標 `[猜]` 加到期日）
   同一條規則被違反第二次 → 提議做成 hook。
3. **拿給案主拍板前，派對抗審查**：把提案寫成 `cache/discussions/<日期>-<主題>-提案.md`
   （現況斷言附查法、要改什麼、取捨、最弱的假設、排除過的做法），派 `adversarial-reviewer`（Codex：見 AGENTS.md〈Agent 環境〉怎麼派），
   第一行寫「對抗審查 第 1 輪」和提案檔完整路徑。你逐條複驗後才改；某一輪必改是 0 才停。
   純錯字、只動決策紀錄那一列不必派。

## 3. 落地（案主確認後）

改一處，連動的地方一起改：skill 正本 `.agents/skills/` → Claude 轉接檔 `.claude/skills/`（description 要一致）→
agent 檔 → `CLAUDE.md`（清單、路由）→ `AGENTS.md`（契約層規則）→
team-leader〈判斷入口〉（增減入口時）→ `docs/harness/sensors-backlog.md`（新增或移除機制時）。
改了 hook → **Claude（`.claude/settings.json`）和 Codex（`.codex/hooks.json`）兩邊的接線一起改**，
同步改 `scripts/harness/hooks-test.sh` 的案例，跑 `bash scripts/harness/check.sh` 全綠。
能做成 git hook（`.githooks/`）的規則優先放那裡：所有 agent 和人都會經過。

## 4. 出貨前：兩個審查同時派

- **對抗審查（接續提案審查）**：第一行寫「第 N 輪（接續提案審查）」，附已審的提案檔路徑和落地的 diff，
  逐條比對：提案有但沒做的、做反了或比提案嚴／鬆的、提案沒有但多做的。
- **校對者** `skill-change-proofreader`：這批改到的每份 skill／agent 檔各派一次（超過三份分批）。

兩者都是流程文字、沒有 hook 會替你發動——老實標成弱項，靠本節在流程裡的位置。

## 5. 版號＋決策紀錄（強制，缺一＝沒做完）

1. bump `docs/FRAMEWORK.md` 檔頭「框架版本：vX.Y.Z」：推翻或移除規則＝MAJOR、新增機制或規則＝MINOR、修文字微調＝PATCH；一次多項取最高的 bump 一次。
2. §3 決策紀錄補一列：版號／日期／改了什麼／為什麼（新的在上）。

## 紀律

- 能用既有工具和慣例解決，就不發明新機制；框架要小而一致。
- 老實說做不到的事，不答應做不到的設計。
- 提案碰到產品行為 → 停下，改走票的流程。
