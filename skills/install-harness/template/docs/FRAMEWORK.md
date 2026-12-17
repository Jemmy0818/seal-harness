# FRAMEWORK.md — Agent 協作框架（總覽＋決策紀錄）

> **框架版本：v1.0.0**（版號規則見 §2 第 6 點；此為單一事實來源，`scripts/harness/agent-status.sh` 會讀這裡）
>
> 本檔記錄**協作框架本身**：入口怎麼設計、為什麼、歷次變更。框架變更由 framework 入口討論與落地（豁免功能票），
> 每次變更**必須**同時 (1) bump 上面的版號、(2) 在 §3 補一列。產品規格看 `docs/SPEC.md`；工程規範看 `AGENTS.md`。

## 1. 總覽

```
新 session ──(SessionStart hook 注入規則＋現況)──▶ [team-leader] 簡報＋判斷入口
   ├─▶ [pm]        不寫程式的人：grill → 開票 → 用白話主導開發出貨
   ├─▶ [dev]       工程師：有票 → 衝突／資安檢查 → 工作區實作 → 檢查綠燈 → 問過再合流
   └─▶ [framework] 改框架本身 → 提案 → 對抗審查 → 拍板 → 落地 → 再審 → 版號＋決策紀錄
```

| 位置 | 進 git | 角色 |
|---|:-:|---|
| `AGENTS.md` | ✅ | 唯一工程契約 |
| `CLAUDE.md` | ✅ | Claude Code 開場行為與路由 |
| `.harness.conf` | ✅ | 專案專屬的框架設定（受保護資料夾、票號前綴、整合分支、檢查指令） |
| `.claude/settings.json` | ✅ | Claude 的 hooks＋permissions |
| `.codex/hooks.json` | ✅ | Codex 的 hooks（跟 Claude 接同一批腳本） |
| `.githooks/` | ✅ | git hooks：所有 agent 和人都會經過（`setup-git-hooks.sh` 啟用） |
| `.agents/skills/` | ✅ | 入口與工作流的正本（Claude、Codex 共用） |
| `.claude/skills/` | ✅ | Claude 轉接檔，只指回正本 |
| `.claude/agents/` | ✅ | 審查 subagent（單一來源；Codex 讀同一份當 prompt） |
| `scripts/harness/` | ✅ | hooks、簡報、票工具、自檢 |
| `tickets/` | ✅ | 功能票 |
| `docs/SPEC.md` | ✅ | 產品目前實際行為 |
| `docs/harness/` | ✅ | 派工規則、維護規則、可機制化清單、派工範本 |
| `cache/` | ❌ | 討論、提案、demo、override 檔 |

| 規則 | Claude | Codex | 所有人（git／CI） |
|---|---|---|---|
| 開場簡報＋判斷入口 | SessionStart hook 注入 | SessionStart hook 注入（專案要被信任） | AGENTS.md 文字（弱） |
| 無票不開發 | PreToolUse 擋 Edit／Write | PreToolUse 擋 apply_patch | pre-commit 擋（含用 Bash 寫的檔） |
| git 波及範圍、禁 --no-verify、禁改 hooksPath | PreToolUse(Bash) | PreToolUse(Bash) | CI 的 ci-ticket-check 補擋 --no-verify 繞過的無票改動（有裝 CI 時；PR 與直接推都跑） |
| 禁用指令（DENY_COMMANDS） | permissions.deny＋PreToolUse(Bash) | PreToolUse(Bash) | —（弱：只靠文字） |
| 秘密檔 | permissions.deny（Read／Grep）＋secret-guard | secret-guard（**字串比對，弱**） | —（弱：只靠文字） |
| 票格式 | — | — | pre-commit／pre-push／CI 跑 ticket-lint |
| 結案要附驗收證據（這次才改成完成的票） | — | — | pre-commit＋CI（ticket-lint --strict-done）；證據真假只靠審查（弱） |
| 審查的派遣時機 | **弱項：只靠流程文字** | **弱項** | — |

## 2. 規則摘要

1. **開場**：新 session 先 team-leader 簡報，入口從第一句話判斷、不問。恢復／壓縮不算新 session。
2. **無票不開發**：見 AGENTS.md 核心原則 1。
3. **開票前問五件事**：誰用、目的、驗收標準、邊界、誰看得到／誰能改（全新的東西）。
4. **兩道確認**：開票後問「做完推到哪」；合流／push／部署前問。授權單次有效。
5. **一個 session 一個工作區**；主目錄只做合流。
6. **框架版號（semver）**：MAJOR＝推翻或移除規則、入口、資料夾契約；MINOR＝新增機制或規則；PATCH＝修文字微調。一次多項取最高 bump 一次。
7. **文字規則被違反第二次 → 提議做成機器擋**；做不到的在上表標弱項。

## 3. 決策紀錄（新的在上）

| 版號 | 日期 | 改了什麼 | 為什麼 |
|---|---|---|---|
| v1.0.0 | {{DATE}} | 以 install-harness 安裝初版框架。<!-- 填：裝了哪些入口／subagent／hooks、跟模板預設不同的地方 --> | <!-- 填：grill 結論摘要；提案檔路徑 --> |
