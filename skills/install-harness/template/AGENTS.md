# AGENTS.md — 工程契約（給所有 AI Agent 與工程師）

> 本檔是 {{PROJECT_NAME}} 唯一的工程規範。CLAUDE.md 只放 Claude 專屬行為與路由，規則本體寫在這裡。
> 改本檔的規則＝改框架：走 framework 入口，bump `docs/FRAMEWORK.md` 版號並補決策紀錄。
>
> **任何 agent 開始工作前**：先跑 `scripts/harness/agent-status.sh` 看現況，再照 `.agents/skills/team-leader/SKILL.md` 判斷要用哪個入口。
> （Claude、Codex 的開場 hook 會自動做這件事；沒有開場 hook 的 agent 要自己做。）

## 技術棧（不要擅自更換）
<!-- 填：語言、框架、資料庫、部署方式（步驟 1 查到的） -->

## 目錄分層
<!-- 填：每個資料夾放什麼、不放什麼。標出哪些是 .harness.conf 的 PROTECTED_DIRS（改了要有票） -->

## Agent 環境（哪個 agent 靠什麼擋）

本專案支援 Claude Code、Codex，以及只讀得懂 AGENTS.md 的其他 agent。規則只有本檔一份；各 agent 只是接線不同。

| | Claude Code | Codex | 其他 agent／人 |
|---|---|---|---|
| 規則 | 讀本檔（CLAUDE.md 指過來） | 讀本檔 | 讀本檔 |
| Skill | `.claude/skills/`（轉接檔）→ `.agents/skills/` | `.agents/skills/` | 照本檔指示讀 `.agents/skills/` |
| Agent hook | `.claude/settings.json` | `.codex/hooks.json`（**專案與 hook 要先被信任**才會跑） | 沒有 |
| git hook | `.githooks/`（開場 hook 自動啟用） | 同左 | 跑 `scripts/harness/setup-git-hooks.sh` 啟用 |
| 審查 subagent | `.claude/agents/<名>.md` 直接派 | 讀同一份檔，frontmatter 以下的內文當 prompt，交給子代理或新 session | 同 Codex |
| 禁讀秘密 | Read／Grep：permissions.deny＋secret-guard；Bash：secret-guard（字串比對） | secret-guard（字串比對，Codex 讀檔全走 Bash） | 只有本檔〈嚴禁〉的文字 |
| 禁用指令（DENY_COMMANDS） | permissions.deny＋git-scope-gate | git-scope-gate | 只有本檔〈嚴禁〉的文字 |
| 寫 `.git`（開工作區、commit） | 可以 | **預設沙箱不准**：執行時加 `--add-dir <repo>/.git --add-dir <repo>/.git/worktrees/<票號>`（在工作區裡 commit，後者也要），或寫進 Codex 設定的 `sandbox_workspace_write.writable_roots` | 可以 |

- 兩個 agent 的 hook 接的是**同一批腳本**（`scripts/harness/`），改規則只改腳本一處。
- **git hook 是所有人共用的本機防線**；被它擋下時照訊息處理，不准 `--no-verify`（agent hook 會擋這個指令）。
  有裝 CI（`.github/workflows/harness.yml`）時，CI 會再檢查一次「改到受保護資料夾要對得到票」（PR 和直接推整合分支都跑），這是唯一擋得住 `--no-verify` 的一層。
  直接推整合分支時 CI 從 commit 訊息認票，所以 **commit 訊息要寫票號**（例：`AMY-12: 加匯出`）。
- Codex 第一次在本專案開 session 時，會詢問要不要信任專案和 hook，要選信任；沒信任的話 Codex 那一層會默默不跑，只剩 git hook。
- **秘密防護是字串比對，不是沙箱**：直接寫出秘密檔路徑、萬用字元、`git show <rev>:<檔>`、`grep -r` 掃到含秘密檔的資料夾、程式碼裡寫出檔名，擋得到；
  用變數或字串拼出路徑、寫成腳本再執行，擋不到。Claude 的 Grep 工具和 `rg` 會跳過 .gitignore 裡的檔，所以秘密檔**一定要在 .gitignore 裡**（check.sh 會檢查）。
  真正的保護是把秘密檔移出 repo 目錄。

## 核心原則
1. **無票不開發**：`.harness.conf` 的 `PROTECTED_DIRS` 裡的行為變更必須有 `tickets/` 的票（待開發／開發中）。
   三層擋：agent hook（`ticket-gate-hook.sh`，Claude 擋 Edit／Write、Codex 擋 apply_patch）→
   `.githooks/pre-commit`（提交時擋，連用 Bash 寫的檔也擋）→ CI（有裝的話）。**不准繞過。**
   救火經案主同意：`touch cache/hotfix-override`，修完刪掉並補票（`.harness.conf` 的 `OVERRIDE_BY_HUMAN_ONLY=yes` 時只有案主能建，agent 建會被擋）。
   純問答、調查、不改行為的不用票。
2. **一個 session 一個工作區**：開發在 `scripts/harness/new-worktree.sh <票號>` 開的 `.claude/worktrees/<票號>` 裡做；主目錄只做合流。
3. **git 只動指名的東西**：commit 指名到檔案；reset／revert／rebase 指名 commit 雜湊（`git-scope-gate-hook.sh` 擋）。
4. **對外動作先問**：<!-- 填：grill 第 8 題的清單，例：push、merge、部署、刪資料、動秘密、對外發訊息 -->。授權只算這一次，不延續到下一張票或下一回合。
5. **寫的人不驗收**：見 `docs/harness/dispatch.md`〈驗證不自驗〉。
6. **產品行為的單一事實來源是 `docs/SPEC.md`**：使用者可見的行為有變，同一次變更就同步。

## Ticket 工作流
- 入口：team-leader 簡報 → pm（不寫程式的人）／dev（工程師）／framework（改協作規則）。
- 開票：`scripts/harness/new-ticket.sh <前綴> "<標題>"`；格式見 `tickets/README.md`；`scripts/harness/ticket-lint.sh` 要過。
- 狀態：待開發 → 開發中 → 完成（作廢不刪檔）。開發中要填 owner。

## 分支與出貨
<!-- 填：從哪條分支開 feature/<票號>、合回哪條（INTEGRATION_BRANCH）、哪條分支＝哪個環境、push 哪條會自動部署、怎麼確認部署成功 -->

## 怎麼加一個功能
1. 確認有票，需求不清楚就 grill。
2. 開工作區，把票改成開發中。
3. 實作＋測試（測試走真正的入口，驗使用者看得到的結果，不是驗字串存在）。
4. 跑 `CHECK_CMD` 綠燈；需要的話派 fresh 驗收。
5. 同步 `docs/SPEC.md`；問過再合流、push。

## 改完一定要跑的驗證
<!-- 填：CHECK_CMD 是什麼、裡面包含哪些（lint、型別、測試、ticket-lint、scripts/harness/check.sh） -->
輸出不要接管線（`| tail` 會吞掉失敗）。

## 嚴禁
- 讀秘密檔，包括用 grep／搜尋把它掃進來（見〈Agent 環境〉：秘密防護只是字串比對）。<!-- 填：秘密檔在哪（跟 .harness.conf 的 SECRET_PATHS 一致） -->
- 跑破壞性指令（`.harness.conf` 的 `DENY_COMMANDS` 會擋列出來的那些；沒列到的也不准）。<!-- 填：grill 第 10 題的清單 -->
- 繞過 hook（被擋就走正規流程，或請案主同意用 override 檔）。
- 為了讓測試或驗收通過去改測試或驗收。
