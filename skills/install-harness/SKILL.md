---
name: install-harness
description: 把一套 Agent 協作框架（harness）裝進目前這個專案，Claude Code 與 Codex 都適用：先 grill 專案擁有者把規則想清楚，再安裝入口 skill（team-leader/pm/dev/framework）、grilling、審查 subagent、三層防線（agent hook／git hook／CI：無票不開發、git 波及範圍、秘密檔、開場簡報）、票系統與決策紀錄，最後自測並派 fresh 審查。只在使用者明確要求「裝 harness」「套用協作框架」「install-harness」時使用。
disable-model-invocation: true
---

# install-harness：把協作框架裝進這個專案

你要替**目前這個專案**建一套有約束力的 agent 協作框架，最後交給專案擁有者（下稱「案主」）拍板。
這套框架是從實際專案的經驗整理出來的；
本 skill 帶的是**它的骨架和通用部分**，業務規則不帶。

**這份 skill 不分 agent**：Claude Code、Codex 都照同一份做。下文的「本 skill 資料夾」指這份 SKILL.md 所在的資料夾
（Claude 通常是 `~/.claude/skills/install-harness/`，Codex 通常是 `~/.agents/skills/install-harness/`）。

**開始前先讀 [reference/principles.md](reference/principles.md)**：裡面講這套框架在擋什麼、四種工具的能力邊界，
以及非帶不可的紀律。之後每個設計決定都要能說出「用哪種工具、為什麼」。

## 這個 skill 的分工：哪些直接裝、哪些要問

| 直接複製（通用、已測過） | 先 grill 再填（每個專案不同） |
|---|---|
| hooks 腳本（Claude、Codex 共用同一批）與測試、git hooks、開場簡報、票的工具 | `.harness.conf`：哪些資料夾要有票才能改、票號前綴、整合分支、檢查指令 |
| grilling skill、四支審查 subagent | `AGENTS.md`：技術棧、目錄分層、必跑驗證、嚴禁事項 |
| `docs/harness/` 派工規則與維護規則 | `.harness.conf` 的 `SECRET_PATHS`、`.claude/settings.json` 的 deny 清單 |
| 入口 skill 的骨架 | 要幾個入口（有沒有不寫程式的人 → 要不要 pm） |

## 流程（照順序，不跳步）

建一個工作資料夾 `cache/harness-install/`，所有討論和提案都放這裡。**第一件事先確認 `.gitignore` 有 `cache/`**（沒有就先加這一行），免得討論檔在安裝前被提交進去。

### 步驟 0：前置檢查

1. 確認在 git repo 的根目錄裡（`git rev-parse --show-toplevel`）。不是 → 問案主要不要 `git init`。
2. 已經有 `.harness.conf` → 這個專案裝過了。**停下**，問案主：要升級（逐檔比對、不覆蓋），還是放棄。
3. 列出已經存在、可能撞到的檔案：`CLAUDE.md`、`AGENTS.md`、`.claude/`（settings.json、skills/、agents/）、`.codex/`、
   `.agents/skills/`、`.githooks/`、`scripts/harness/`、`.github/workflows/`、`tickets/`、`docs/`，以及 `git config core.hooksPath` 目前的值。之後**一律合併、不覆蓋**。

### 步驟 1：看環境，事實自己查（不問案主）

讀 README、目錄結構、套件設定檔、CI 設定（`.github/workflows/` 等）、Makefile、git 分支與遠端、既有的 CLAUDE.md。
寫成 `cache/harness-install/現況.md`：技術棧、產品程式碼在哪幾個資料夾、怎麼跑測試／lint、怎麼部署、
有哪些環境、有沒有秘密檔（`.env*`、`credentials/`；**有沒有已經被 git 追蹤**：`git ls-files`）。**每一條寫上你怎麼查到的。**
**不要打開秘密檔看內容**，只記路徑。

### 步驟 2：Grill 案主

照 [reference/grill-questions.md](reference/grill-questions.md) 的題庫問，方式照本專案的 `grilling` skill
（[template/.agents/skills/grilling/SKILL.md](template/.agents/skills/grilling/SKILL.md)）：
**一次只問一題、每題附你建議的答案、等回覆再問下一題**；查得到的事實不問。
案主不寫程式的話，用他看得到的情境出題，不用術語。

每問完一題，把題目、你的建議、案主的回答追加到 `cache/harness-install/grill.md`。
全部問完，寫一段「雙方理解一致」的摘要請案主確認。**沒確認不進下一步。**

### 步驟 3：寫提案 → 派對抗審查 → 案主拍板

1. 寫 `cache/harness-install/提案.md`，內容：
   - `.harness.conf` 每個值要填什麼、根據 grill 哪一題
   - 要裝哪些入口、哪些 subagent；**不裝的**也要列出來和理由
   - 禁用指令（`DENY_COMMANDS`）、秘密檔（`SECRET_PATHS`）、要先問人的動作清單
   - 逐條規則標出在 **Claude、Codex、其他 agent／人** 各自靠哪一層擋（對照模板 `AGENTS.md`〈Agent 環境〉那張表），**只靠文字的標弱項**
   - 最弱的假設；考慮過但不採用的做法和理由
2. 派對抗審查：審查員這時還沒裝進專案，所以開一個**沒看過這段對話的子代理**
   （Claude：派 `general-purpose`，model 用 opus；Codex：用它的子代理功能——**這條未實測**，不確定時直接走下面的替代做法），把
   [template/.claude/agents/adversarial-reviewer.md](template/.claude/agents/adversarial-reviewer.md)
   frontmatter 以下的內文貼進 prompt，第一行寫「對抗審查 第 1 輪」和提案檔的完整路徑，
   並附 `現況.md`、`grill.md` 的路徑。
   **開不了子代理時**：不准自己審自己。把完整 prompt 寫進 `cache/harness-install/審查-prompt-第N輪.md`，
   請案主開一個新 session 貼進去跑，把結果存回同一個資料夾。
3. **你自己逐條複驗**它的發現：成立的才改，不成立的寫下理由。不准讓審查 agent 改檔。
   有【必改】就改完再審下一輪（第一行寫「第 N 輪」，附上一輪的必改和你的修正），某一輪必改是 0 才停。
4. 拿提案給案主拍板。**沒拍板不安裝。**

### 步驟 4：安裝

1. 跑安裝腳本（複製模板，已存在的檔案一律跳過並列出來）：
   ```bash
   bash <本 skill 資料夾>/install.sh "$(git rev-parse --show-toplevel)" "<專案名稱>"
   ```
2. 被跳過的檔案逐一手動合併：
   - `.claude/settings.json`、`.codex/hooks.json`：用 python 讀兩份 JSON，把 hooks 和 permissions **合併**（不要刪掉原本的設定），寫回後 `python3 -m json.tool` 驗證。
   - `.githooks/` 已有同名 hook：把兩邊的內容串成一支，原本的檢查保留。
   - 已經有自己的 `core.hooksPath`（例如用 husky）：安裝腳本不會覆蓋，要把 `.githooks/pre-commit`、`pre-push` 的內容接進他們現有的 hook。
   - `CLAUDE.md`／`AGENTS.md`：把模板內容加進原檔，原有的內容保留，重複的規則只留一處。
3. 照提案填好所有 `{{…}}` 佔位字和 `<!-- 填：… -->` 標記：
   `.harness.conf`（含 `SECRET_PATHS`、`DENY_COMMANDS`；沒有要加的禁用指令就把 `{{DENY_COMMANDS}}` 那一行刪掉）、`AGENTS.md`、`CLAUDE.md`、
   `.claude/settings.json` 的 deny、`.github/workflows/harness.yml` 的分支名、`docs/FRAMEWORK.md` 的第一列決策紀錄。
   - deny 跟 `SECRET_PATHS` 對齊時注意語法不同：`SECRET_PATHS` 的 `.env.*` 管任何資料夾；deny 要寫 `Read(**/.env.*)` 才一樣。
   - 提案說不裝的入口或 subagent：刪檔（入口要刪 `.agents/skills/<名>` **和** `.claude/skills/<名>` 兩份），然後 `grep -rn '<名>' AGENTS.md CLAUDE.md docs tickets/README.md .agents .claude`
     把每一處指到它的地方改掉（例：不裝 pm 時，`tickets/README.md`、`grilling`、`dev`、`docs/FRAMEWORK.md` 都有提到；team-leader 的 description 改了要同步轉接檔）。
   案主確定只用一種 agent，也**不要**刪另一種的接線檔（`.claude/`、`.codex/`）：檔案很小，之後換 agent 或加人不用重裝。
4. `.gitignore` 確認有 `cache/` 和 `.claude/worktrees/`（安裝腳本會補，檢查一次）。
5. `chmod +x scripts/harness/*.sh .githooks/*`，確認 `git config core.hooksPath` 是 `.githooks`（安裝腳本會設；已有別的值時不會覆蓋，見上面第 2 點）。
6. **CI**：用 GitHub Actions 的話保留 `.github/workflows/harness.yml`（跑 `check.sh`；`CI_RUN_CHECK_CMD=yes` 時跑 `CHECK_CMD`；
   PR 與直接推再跑 `ci-ticket-check.sh`：改到受保護資料夾就要對得到票、這次才結案的票驗收要附證據）；
   用別的 CI 就把這兩支指令接進去；完全沒有 CI 就刪掉這個檔，並在交付清單寫明「沒有 CI：有人用 `--no-verify` 或直接推整合分支，沒有機器擋」。
7. **Codex 使用者**：Codex 預設沙箱不准寫 `.git`，開工作區、commit 都會失敗（2026-12-16 實測）。在交付清單寫明處理方式：
   執行時加 `--add-dir <repo>/.git --add-dir <repo>/.git/worktrees/<票號>`（在工作區裡 commit，後者也要）（實測有效），或在專案的 `.codex/config.toml` 寫 `[sandbox_workspace_write] writable_roots = [這兩個絕對路徑]`（實測有效，專案要先被信任；絕對路徑不要進 git）。
   非互動模式下 Codex 臨時申請權限一律被拒，所以寫入位置要事先開好。

### 步驟 5：自測（全部要過）

```bash
bash scripts/harness/check.sh         # hooks 回歸測試＋票 lint＋佔位字掃描＋settings JSON 驗證
```
- 失敗就修，修到全綠。**不准為了過測試去改測試的預期**，除非你能說明預期本身錯在哪，並寫進回報。
- 再用一張真的票走一次：`scripts/harness/new-ticket.sh <前綴> "測試票"` → `ticket-lint` 通過 → 驗完把票刪掉。
- agent hook 要**新開 session** 才會載入，這個 session 驗不到。請案主各開一個新 session 確認三件事：
  第一則回應是簡報；沒有票時改產品程式碼會被擋；`git add .` 會被擋。寫進交付清單。
  - Claude：開 session 就會生效。
  - Codex：第一次開 session 要**信任這個專案和它的 hook**（Codex 會詢問），沒信任的話 hook 會默默不跑。
- git hook：`check.sh` 裡的 hooks 回歸測試已經在暫存 repo 裡真的提交過一輪；這裡只確認 `git config core.hooksPath` 是 `.githooks`。
  **不要在案主的 repo 裡實際提交產品檔來測**——hook 萬一沒生效，那個 commit 就真的進去了。
- `check.sh` 的「秘密檔沒有被 git 追蹤」失敗時：不要自己 `git rm`，跟案主說明風險（歷史紀錄也有、要換密碼），由案主決定。

### 步驟 6：交付前再審一次（對照提案）

兩件事同時派（開子代理的方式、開不了時的替代做法，都同步驟 3）：
1. **對抗審查（接續提案審查）**：第一行寫「第 N 輪（接續提案審查）」，附已審的提案檔路徑和
   `git status --porcelain`／`git diff` 的範圍，要它逐條對三件事：提案有但沒做的；做反了或比提案嚴或鬆的；提案沒有但多做的。
2. **校對者**：把 [template/.claude/agents/skill-change-proofreader.md](template/.claude/agents/skill-change-proofreader.md) 的內文貼進 prompt，
   一份 skill／agent 檔派一次（超過三份分批），只回答矛盾、重複、可刪。

逐條複驗後才改。改完再跑一次 `scripts/harness/check.sh`。

### 步驟 7：回報給案主

照下面五條全部做到才說「裝好了」：
1. 白話摘要：裝了哪幾層、每層擋什麼、**哪些規則只靠文字**。
2. `check.sh` 的實際輸出。
3. 兩輪審查的發現，你接受和不接受的各是哪幾條、為什麼。
4. 待案主在新 session 驗的三件事（步驟 5），以及 Codex 的 `.git` 寫入設定（步驟 4 第 7 點）。
5. 還沒做、等踩到坑再加的清單（已寫進 `docs/harness/sensors-backlog.md`）。

**不要自己 commit。** 問案主要不要提交；要的話照 git 波及範圍規則，指名到檔案。

## 紀律

- 本 skill 每個步驟都可能遇到「案主的回答跟模板預設不同」：**照案主的**，並在 `docs/FRAMEWORK.md` 第一列決策紀錄寫清楚改了哪裡。
- 不帶任何專案的業務規則。模板裡如果有看起來只適用某種專案的東西（例如 UI 閘門），沒問過就不裝。
- 做不到的事老實說：hook 擋不到 subagent 的派工、skill 攔不住工具呼叫、文字規則沒有強制力。
- 本 skill 的 frontmatter `disable-model-invocation` 只有 Claude 認得；Codex 會不會自己觸發，只靠 description 那句「只在使用者明確要求時使用」。
