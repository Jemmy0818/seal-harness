# seal-harness

把一套 **Agent 協作框架（harness）** 裝進你的專案，讓 Claude Code、Codex 這類 coding agent 照規矩做事：先把需求問清楚、開票，再動手寫程式；不該做的事由機器擋下，而不是靠 agent 自己記得。

這套框架是從實際專案的經驗整理出來的，規則多半是 agent 真的出過事才補上的。

- [它能限制什麼](#它能限制什麼)
- [什麼時候用](#什麼時候用)
- [安裝](#安裝)
- [執行 install-harness 時會發生什麼](#執行-install-harness-時會發生什麼)
- [裝完之後：怎麼開票、怎麼開發](#裝完之後怎麼開票怎麼開發)
- [擋不到的事](#擋不到的事老實說)

---

## 它能限制什麼

下面每一條都是**機器直接擋下**：agent 一動手就被攔住，並收到一段說明「為什麼被擋、該怎麼做」。這些都不是寫在文件裡等 agent 自己遵守的規則。每條附的例子都在回歸測試裡驗證過。

### 1. 沒有票，不准改產品程式碼

你在安裝時指定哪些資料夾是「產品程式碼」（例如 `src/`、`backend/`）。這些資料夾底下的檔案，沒有一張「待開發」或「開發中」的票就不能改。

| 會被擋 | 不會被擋 |
|---|---|
| Claude 用編輯工具改 `src/app.py` | 改 `docs/`、`README.md` 這類不受保護的檔案 |
| Codex 用 apply_patch 改 `src/app.py` | 有開著的票時改 `src/` |
| 用任何方式改完後 `git commit`（git hook 擋） | 在 `feature/AMY-12` 工作區裡、照 AMY-12 這張票改 |
| 繞過本機檢查推上去（CI 擋） | |
| 隨手建一個沒有編號、缺段落的假票來放行 | |
| 用 `git mv` 把檔案從 `src/` 搬出去 | |

### 2. git 只能動「指名的東西」

同時開好幾條 session 時，同一個資料夾裡常有別人還沒提交的工作。整批提交會把它們一起掃進去，相對指法則可能退掉別人剛推的 commit。

| 會被擋 | 不會被擋 |
|---|---|
| `git add -A`、`git add .`、`git add src/`（整個資料夾）、`git add *.py` | `git add src/app.py tests/test_app.py`（指名到檔案） |
| `git add ':!README'`（「除了它以外全部」） | `git add -p`（逐段挑選） |
| `git commit -a`、`git commit .` | `git commit -m "..."`（訊息裡提到 `git add -A` 也沒關係） |
| `git reset HEAD^`、`git reset --hard HEAD~2`、`git rebase @~3`、`git reset @{1}` | `git reset <確認過的 commit 雜湊>` |
| `--no-verify`（連縮寫 `--no-verif` 也擋）、`git commit -n` | |
| 改掉 git hooks 的設定：`git config core.hooksPath /dev/null`、`git -c core.hooksPath=...`、`include.path`、用環境變數改、直接寫 `.git/config` | `git config core.hooksPath .githooks`（設回正確的值） |

藏在別的寫法裡也看得到：`if …; then git add -A; fi`、`bash -c "git add ."`、`echo "$(git add -A)"`、`git -C 別的路徑 add -A`、`xargs git add`。

### 3. 禁用指令

你在安裝時列出 agent 一律不准跑的指令，例如刪資料庫、重設環境，寫成正規表示式。預設已經擋下：

| 會被擋 | 不會被擋 |
|---|---|
| `git push --force`、`git push -f`、`git push -uf`、`git push --mirror`、`git push origin +main` | `git push`、`git push -u origin feature/AMY-12`、`git push --force-with-lease` |

就算有人建了放行開關，禁用指令也不會因此放行。真的要跑，請人自己在終端機執行。

### 4. 不准把秘密檔讀進對話

agent 讀到的內容會傳到 AI 公司的伺服器，也會留在對話紀錄裡。`.gitignore` 只能防止秘密檔被提交到 git，防不了 agent 讀取，所以需要這一層。秘密檔的位置在安裝時設定，例如 `.env`、`.env.*`、`credentials/`。

| 會被擋 | 不會被擋 |
|---|---|
| Claude 用讀檔工具讀 `.env` | `ls -la .env`、`test -f .env`（只看檔案在不在） |
| `cat .env`、`head .env.local`、`cat .e*`（萬用字元） | `git check-ignore .env` |
| `git show HEAD:.env`（從 git 歷史讀） | `rg KEY`、Claude 的搜尋工具（預設跳過 `.gitignore` 裡的檔案） |
| `grep -r KEY .`（會掃進秘密檔） | `grep -rn KEY --include='*.py' .`（只搜 .py） |
| `rg -u KEY`、`rg --hidden KEY`（讓 rg 看得到被忽略的檔案） | `.env.example`、`.env.sample`（範本檔可以讀） |
| `python3 -c "open('.env')"` | `python3 -c "import os; print(os.environ)"` |
| 寫入、複製秘密檔：`echo x > .env`、`cp .env /tmp/` | |

### 5. 緊急放行開關，可以限制成只有你能開

真的要救火時，可以在 `cache/` 建一個開關檔，暫時放行對應的檢查：`hotfix-override`（沒有票）、`git-scope-override`（git 範圍）、`secret-override`（秘密檔）。用完要刪掉。

安裝時你可以二選一：

- **agent 經你同意後可以自己建**（預設）：救火比較快。
- **只有你本人能建**：agent 用任何方式建都會被擋，包括 `touch`、`echo >`、`cat /dev/null >`、`cd cache && touch …`、`python3 -c "open(...)"`、Claude 的寫檔工具、Codex 的 apply_patch。刪除開關檔不擋。

### 6. 票的格式

票缺必要段落、狀態不是四種之一（待開發／開發中／完成／作廢）、檔名跟票號對不上、票號重複、前綴不在允許清單裡、殘留合併衝突標記，都過不了 commit 和 CI。

### 7. 沒附驗收證據，不准結案

票改成「完成」時，〈驗收標準〉每一條都要打勾，而且附一行證據（測試名稱、截圖路徑、指令輸出）。沒做到就 commit 不了，CI 也會擋。

| 會被擋 | 不會被擋 |
|---|---|
| 空白的票直接標成「完成」 | `- [x] 匯出的檔案用 Excel 打得開 — 證據：tests/test_export.py::test_open_in_excel` |
| 有一條沒打勾：`- [ ] 權限正確` | 票還在「開發中」時，驗收還沒寫完（開發中照常提交） |
| 打勾但沒寫證據：`- [x] 匯出打得開` | 升級框架前就已經是「完成」的舊票（只警告，不擋） |

被擋時，訊息會指出是哪幾條、缺什麼，並提醒：**驗不了的條件不要刪掉或改弱**，要把票改回「開發中」，寫明卡在哪、需要誰決定。

機器只檢查證據**有沒有寫**，不檢查證據**是不是真的**。結案檢查防的是「忘了驗就說做完」，防不了刻意作假；也不代表已經同意合併、推送或部署。

### 8. 其他自動檢查

- **開場簡報**：每個新 session 的第一則回應，都是專案狀況簡報，同時自動啟用 git hooks。
- **CI 跑你自己的測試**：安裝時選了的話，CI 會執行 `.harness.conf` 裡設定的檢查指令（`CHECK_CMD`），也就是你專案的 lint、型別檢查、測試。原本的 CI 已經在跑測試的話可以不開。
- **自檢 `scripts/harness/check.sh`**：176 項回歸測試、設定檔格式、hook 接到的腳本都存在、git hooks 有啟用、沒有沒填完的佔位字、秘密檔沒被 git 追蹤而且都在 `.gitignore` 裡、規則檔沒超過行數上限。push 前和 CI 都會跑。

### 誰會被哪一層擋

同一套規則分三層檢查，前面一層漏掉，後面一層還接得住：

| 規則 | Claude Code | Codex | 其他 agent（如 Cursor）／人 |
|---|---|---|---|
| 1. 沒有票不准改產品程式碼 | ✅ 動手前擋 | ✅ 動手前擋 | ✅ commit 時擋＋CI |
| 2. git 只能動指名的東西 | ✅ | ✅ | ⚠️ 只靠文字規定 |
| 3. 禁用指令 | ✅ | ✅ | ⚠️ 只靠文字規定 |
| 4. 秘密檔 | ✅ 設定檔 deny＋檢查指令 | ✅ 只檢查指令文字（Codex 讀檔全靠下指令） | ⚠️ 只靠文字規定 |
| 5. 放行開關只限本人 | ✅ | ✅ | — |
| 6. 票的格式 | ✅ commit 時擋＋CI | ✅ commit 時擋＋CI | ✅ commit 時擋＋CI |
| 7. 結案要附驗收證據 | ✅ commit 時擋＋CI | ✅ commit 時擋＋CI | ✅ commit 時擋＋CI |

### 只靠文字、機器擋不住的規則

這些也寫在框架裡，但沒有機器擋，靠 agent 照著做：

- push、合併、部署、對外發訊息之前先問人。
- 需求沒問清楚不開票。
- 寫的人不驗收自己寫的東西，要派別的 agent 審。碰到權限、金額、隱私、不可逆操作的票，更要獨立驗收。
- 問題原因不明時，先確認要改善哪個指標、量出現況，再比較做法；沒資料不虛報改善幅度。
- 修 bug 先寫一個舊版會失敗的測試，修完確認新版通過。
- 一個 session 一個工作區，主目錄只用來合流。

---

## 什麼時候用

**適合：**

- 你開始讓 agent 寫專案裡的正式程式碼，想要一套固定流程，不想每次都重新交代規則。
- 團隊裡有**不寫程式的人**（PM、案主、設計師），想讓他們用白話提需求，由 agent 問清楚、開票、做出來。
- 你**同時開好幾條 agent session**，怕它們互相蓋掉彼此還沒提交的東西。
- 你同時用 **Claude Code 和 Codex**，或團隊裡各用各的，想要同一套規則兩邊都管得到。
- 你踩過這些坑：agent 沒問清楚就動手、`git add .` 把不相干的檔案一起提交、改壞了既有功能才發現、把 `.env` 讀進對話。

**不適合：**

- 一次性的小腳本、練習專案：開票流程對它們來說太重。
- 不是 git repo 的專案：整套流程靠 git 運作（安裝時會問你要不要 `git init`）。
- 你要的是**沙箱**：這套框架擋的是 agent 正常工作時會犯的錯，擋不了刻意的破壞（見〈擋不到的事〉）。

---

## 安裝

需要：git、bash（macOS 內建的 bash 3.2 就可以）、python3（3.9 以上），以及 Claude Code 或 Codex CLI。

### Claude Code

```
/plugin marketplace add Jemmy0818/seal-harness
/plugin install seal-harness@seal-harness
```

裝好之後，到要套用的專案裡輸入 `/seal-harness:install-harness`。

### Codex（或不想用 plugin）

```bash
git clone https://github.com/Jemmy0818/seal-harness.git ~/seal-harness
mkdir -p ~/.agents/skills ~/.claude/skills
ln -s ~/seal-harness/skills/install-harness ~/.agents/skills/install-harness   # Codex
ln -s ~/seal-harness/skills/install-harness ~/.claude/skills/install-harness   # Claude Code
```

之後在專案裡跟 Codex 說「裝 harness」，或是在 Claude Code 輸入 `/install-harness`。要更新時，到 `~/seal-harness` 執行 `git pull`。

---

## 執行 install-harness 時會發生什麼

這個 skill 不會一下子把檔案全倒進你的專案。它會先問清楚，寫成提案給你看，你同意了才安裝。

| 步驟 | agent 做什麼 | 你要做什麼 |
|---|---|---|
| 0. 前置檢查 | 確認是 git repo、有沒有裝過、哪些檔案會撞到（一律合併，不覆蓋） | — |
| 1. 看環境 | 自己讀 README、目錄、套件設定、CI、分支，整理出技術棧、產品程式碼在哪、怎麼測試和部署。**秘密檔只記路徑，不打開** | — |
| 2. 逐題問你 | 一次只問一題，每題附它建議的答案，大約 20 題（見下方） | 回答，或直接採用它的建議 |
| 3. 提案＋審查 | 寫成一份提案，另外派一個**沒看過這段對話的 agent** 來挑錯，改到挑不出必改的問題為止 | **看提案、拍板**。沒拍板不安裝 |
| 4. 安裝 | 複製檔案、填入你的設定，跟你原有的 `CLAUDE.md`、`settings.json`、git hooks 合併 | — |
| 5. 自測 | 跑 `check.sh`，修到全綠 | 開一個新 session 確認三件事（見下方） |
| 6. 交付前再審 | 再派審查員對照提案，找漏做、做反、多做的地方 | — |
| 7. 回報 | 白話說明裝了什麼、每層擋什麼、哪些規則只靠文字 | 決定要不要提交。**它不會自己 commit** |

**會問你的事（摘要）：**

- 誰會用這個專案？有沒有不寫程式的人？要開哪幾個入口？
- 哪些資料夾是「產品程式碼」，改了一定要有票？
- 票號前綴怎麼取？例如每人一個代號，像 `AMY-12`，平行開票不會撞號。
- 開票前一定要問清楚哪些事？
- 整合分支是哪條？哪條分支對應哪個環境？推哪條會自動部署？
- 必跑的檢查指令是什麼（lint、型別檢查、測試）？CI 要不要也跑一次？
- 秘密檔在哪？哪些指令 agent 一律不准跑？
- 哪些動作要先問人？
- 緊急放行開關誰能建？

**自測時要你在新 session 確認的三件事**（agent hook 要新開 session 才會載入）：

1. 第一則回應是專案狀況簡報。
2. 沒有票的時候改產品程式碼，會被擋下。
3. `git add .` 會被擋下。

---

## 裝完之後：怎麼開票、怎麼開發

### 三個入口

每次開新 session，agent 會先給一份專案狀況簡報：在哪條分支、有沒有沒提交的東西、有哪些開著的票、同時有幾條 session 在跑。接著它會從你的第一句話判斷要走哪個入口：

| 入口 | 給誰 | 做什麼 |
|---|---|---|
| **pm** | 不寫程式的人 | 用白話討論需求、問清楚、開票；你要的話也由 agent 做出來，送到測試環境給你看 |
| **dev** | 工程師 | 照票開發，動工前先查跟架構、既有功能、其他票、資安有沒有衝突 |
| **framework** | 要改協作規則本身的人 | 改這套框架。不用開功能票，但每次改都要寫決策紀錄、升版號 |

### 怎麼開票

1. **先問清楚。** 你說「我想加一個匯出報表的功能」，agent 會一題一題問，而且一定會確認這五件事：
   - **誰用**：哪種使用者、在什麼情況下用
   - **目的**：要解決什麼問題，不做會怎樣
   - **驗收標準**：做完怎麼確認是對的，每條都要能打 ✅ 或 ❌
   - **邊界**：明確不做什麼
   - **誰看得到、誰能改**：全新的畫面、欄位、資料才問。權限設錯通常不會有人發現，所以一定要問
2. **對照現況。** agent 自己去看程式碼和 `docs/SPEC.md`：這功能是不是已經有一部分了？會碰到哪些既有功能？然後用白話跟你講有哪些風險。
3. **開票。** 執行 `scripts/harness/new-ticket.sh AMY "匯出報表"`，產生 `tickets/AMY-12-匯出報表.md`，號碼自動取下一號。票裡有這幾段：

   | 段落 | 寫什麼 |
   |---|---|
   | 目的 | 要解決什麼問題 |
   | 使用角色與情境 | 誰、在什麼情況下用 |
   | 逼問紀錄 | 剛才問答的題目、建議和回答。之後的人看這段，就知道「為什麼這樣決定」 |
   | 需求細節 | 功能的具體內容 |
   | 這次可能會弄壞什麼 | 一條一個編號（W1、W2…），列出會碰到的既有功能 |
   | 驗收標準 | 每條都能打 ✅ 或 ❌，驗的是使用者看得到的結果 |
   | 邊界 | 明確不做什麼 |
   | 開發備註 | 動工前的架構、衝突、資安檢查 |

   開完票會跑格式檢查，缺段落就不算開好。
4. **問你「做完要推到哪？」**：只開票、做完給你看，或是推到測試環境。你同意了，票才會改成「開發中」，開始動工。**這個同意只算這一張票、這一趟。**

票的狀態依序是：待開發 → 開發中 → 完成。改成「完成」時，每條驗收標準都要打勾附證據，否則提交不了。不做了改成「作廢」，不刪檔。如果要等另一張票先做完，寫在 `depends:` 裡。

### 開發流程

1. **每張票開一個獨立工作區**：`scripts/harness/new-worktree.sh AMY-12`。同時開好幾條 session，也不會互相蓋掉檔案。
2. 照 `AGENTS.md` 的流程實作，跑你設定的檢查指令，綠燈才算過。
3. 票有碰到權限、金額、隱私、狀態判斷、不可逆的操作，就派一個沒看過對話的 agent 來審。寫的人不驗收自己寫的東西。
4. 用使用者的角度把整條路實際走一遍，不是只看測試綠燈。
5. **合併、push、部署前先問你。** push 完會確認 CI 和部署真的成功，不是只看指令有沒有跑完。
6. 用白話回報：做了什麼、怎麼驗的、還有什麼沒做或有風險。

### 內建的審查 agent（Claude Code）

| agent | 什麼時候派 |
|---|---|
| `spec-adversary` 規格審查 | 票寫好、還沒動工時，實際打開程式碼，找票裡沒抓到的洞 |
| `breaker` 破壞測試 | 測試計畫寫好後。先不看計畫，自己列出各種弄壞它的方法，再回頭比對計畫漏了什麼 |
| `adversarial-reviewer` 對抗審查 | 提案、框架變更拿給人拍板之前，逐條試著推翻 |
| `skill-change-proofreader` 校對 | 改完 skill 或 agent 檔、出貨前，整份讀完找矛盾、重複、可以刪的 |

Codex 可以用自己的子代理功能，或另開一個 session，跑同一份 prompt。

---

## 擋不到的事（老實說）

- **結案檢查只看證據有沒有寫，不看是不是真的。** 填一個不存在的測試名稱，機器分不出來，要靠審查者判斷。
- **秘密檔防護是比對指令文字，不是沙箱。** 用變數拼出路徑（`f=.e; cat ${f}nv`）、寫成腳本再執行，都擋不到。最可靠的做法是把秘密檔移出 repo。
- **agent 改得動 harness 自己的檔案**（`.harness.conf`、`scripts/harness/`、`.githooks/`），改了就能讓檢查失效。目前只有文字規定。
- **直接推上整合分支時，CI 是推完才亮紅燈。** 要事前擋住，得在 GitHub 設分支保護，要求走 PR、檢查通過才能合併。
- **cherry-pick 不會觸發 git hook**，只能靠 CI 補擋。
- **其他 agent（例如 Cursor）只有 git hook 和 CI 這兩層。** 可以照 `.codex/hooks.json` 的寫法，接上同一批腳本。
- **hook 管不到 subagent 怎麼派工，skill 也攔不住工具呼叫。** 見上面〈只靠文字、機器擋不住的規則〉。

---

## Codex 使用者要知道的事

- 第一次在專案裡開 Codex 時，它會問要不要信任這個專案和它的 hook，**要選信任**。不信任的話，Codex 那一層不會跑，只剩 git hook 會擋。
- Codex 預設的沙箱不准寫 `.git`，所以開工作區、commit 都會失敗。兩種處理方式，擇一即可：
  - 執行時加上 `--add-dir <repo>/.git`。在工作區裡 commit 的話，還要再加 `--add-dir <repo>/.git/worktrees/<票號>`。
  - 或者在專案的 `.codex/config.toml` 寫入：

    ```toml
    [sandbox_workspace_write]
    writable_roots = ["<repo 的絕對路徑>/.git", "<repo 的絕對路徑>/.git/worktrees/<票號>"]
    ```

    這個檔案裡是絕對路徑，不要提交進 git。
- 非互動模式下，Codex 臨時申請權限一律會被拒絕，所以寫入權限要事先開好。

---

## 裝進你專案的檔案

```
AGENTS.md                  所有 agent 共用的工程契約（技術棧、目錄分層、必跑驗證、嚴禁事項）
CLAUDE.md                  Claude Code 專屬的路由與提醒
.harness.conf              這個專案的設定：受保護資料夾、票號前綴、秘密檔、禁用指令等
.agents/skills/            入口 skill 正本（team-leader、pm、dev、framework、grilling），Claude 和 Codex 共用
.claude/skills/            Claude 用的轉接檔，內容指回正本
.claude/agents/            四個審查 agent
.claude/settings.json      Claude 的 hook 接線與 deny 清單
.codex/hooks.json          Codex 的 hook 接線（接的是同一批腳本）
.githooks/                 pre-commit、pre-merge-commit、pre-push
.github/workflows/         CI（GitHub Actions；用別的 CI 的話，把兩支檢查指令接進去）
scripts/harness/           檢查腳本、開票、開工作區、自檢、回歸測試
tickets/                   票、票的範本與規則
docs/FRAMEWORK.md          框架版本與決策紀錄（每次改規則都留一列）
docs/SPEC.md               功能清單（單一事實來源）
docs/harness/              派工規則、維護規則、待機制化清單、派工範本
```

---

## 授權

MIT，見 [LICENSE](LICENSE)。

`skills/install-harness/template/.agents/skills/grilling/` 改編自 Matt Pocock 的 mattpocock-skills（grilling skill），採 MIT 授權，原授權檔在同一個資料夾裡。
