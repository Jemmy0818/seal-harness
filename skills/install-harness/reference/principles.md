# 原則：這套 harness 在擋什麼、怎麼擋

## 1. 四類錯，四層擋

| Agent 會出的錯 | 用哪一層擋 |
|---|---|
| 沒想清楚就動手（需求有洞、邊界沒講） | **Grill＋票**：沒問完不開票、沒票不寫產品程式碼 |
| 知道規則但忘了照做 | **Hook／permissions.deny**：機器直接擋 |
| 自己寫的自己驗，看不出錯 | **Subagent 審查**：新開一個沒看過對話的實例來挑錯 |
| 規則越寫越多、互相打架、沒人知道為什麼 | **決策紀錄＋版號＋來歷標記＋行數上限** |

**最重要的一條**：
> 只寫成文字的規則，遲早會被忘記。**同一條規則被違反第二次，就改成機器擋**（hook／lint／CI）。
> 做不到的，老實標成「弱項：只靠文字」，不要假裝它有強制力。

## 2. 四種工具的能力邊界

| 工具 | 能做 | 不能做 | 適合放 |
|---|---|---|---|
| CLAUDE.md | 每個 session 自動讀進來 | 沒有強制力；context 長了會被稀釋 | 路由、高頻提醒。保持短 |
| Skill | 在主對話裡跑、能跟人來回討論 | 攔不住工具呼叫；看得到主對話全部脈絡（包括錯的結論） | 角色入口、工作流程 |
| Subagent | 獨立 context 的新實例；可限定工具和模型；可並行 | 不能中途問人；只回傳摘要 | 審查（fresh eye）、大範圍搜尋、隔離 worktree 裡照票實作 |
| Hook | 工具呼叫前後跑腳本；PreToolUse `exit 2` 會擋下、stderr 回給 agent；SessionStart 的 stdout 會放進 context | 叫不起 subagent；只看得到工具輸入 | 「忘一次就出事」的規則 |
| permissions.deny | 直接禁止讀某些檔、跑某些指令 | 只比對字串樣式 | 秘密檔、破壞性指令 |

一句話：**要討論 → skill；要沒偏見 → subagent；要強制 → hook／deny；要每次提醒 → CLAUDE.md。**

## 2b. 跨 agent：同一份規則，三層防線

規則只寫一份（AGENTS.md＋`scripts/harness/` 的腳本），各 agent 只差在「接線」：

| 層 | 誰會經過 | 擋得住什麼 | 擋不住什麼 |
|---|---|---|---|
| **agent hook**（Claude `.claude/settings.json`、Codex `.codex/hooks.json`） | 該 agent | 動手的當下就擋（最早） | 沒接線的 agent；Codex 沒信任專案時 |
| **git hook**（`.githooks/`，`core.hooksPath`） | 所有 agent 和人 | 提交時擋，不管檔案是怎麼改的 | `--no-verify`（agent hook 會擋這個指令，人擋不住） |
| **CI**（有裝的話） | 所有推上去、走 PR 的東西 | `ci-ticket-check.sh`：改到受保護資料夾要對得到票，跳過 git hook 也逃不掉 | 沒推上去之前；直接推整合分支（不走 PR） |

Codex 0.178 實測（2026-12-16）：
- `.codex/hooks.json` 的格式和事件名稱跟 Claude 一樣；SessionStart 的 stdout 會放進 context；PreToolUse `exit 2` 會擋下、stderr 回給模型。
- 跑指令的工具叫 `Bash`、內容在 `tool_input.command`（跟 Claude 相同）。
- 改檔的工具叫 `apply_patch`，路徑寫在 patch 文字裡（`*** Add File: src/x.py`，相對於 payload 的 `cwd`），**不是** `file_path`。
- 專案要被信任，`.codex/` 才會被讀；hook 也要被信任才會跑。
- 預設沙箱（workspace-write）**不准寫 `.git`**：開工作區、commit 會失敗；`--add-dir <repo>/.git` 實測有效；在工作區裡 commit 還要加 `--add-dir <repo>/.git/worktrees/<票號>`（工作區的 git 資料放這裡）。專案層 `.codex/config.toml` 的 `writable_roots` 也實測有效。
- 在工作區裡，Codex 用 `git rev-parse --show-toplevel` 找到的是工作區自己那份腳本，所以閘門要自己算出主目錄、以主目錄的票為準。
- Codex 沒有 Read 工具，讀檔、搜尋全走 Bash；秘密防護對 Codex 只剩字串比對，比 Claude 弱。
- Codex 會讀 `.agents/skills/`（repo 內）和 `~/.agents/skills/`；Claude 讀 `.claude/skills/`，所以正本放 `.agents/skills/`、Claude 放轉接檔。

## 3. 一定要帶的紀律（每條都是實戰中出過事才定的）

1. **規則要有來歷。** dispatch.md 每條標案例編號（檔尾寫是哪次出事）；沒有案例的標 `[猜]` 加到期日，到期沒案例就提議刪掉。新專案剛開始，大多數規則會是 `[猜]`，這是正常的。
2. **制度檔設行數上限**（dispatch ≤60、maintenance ≤25、sensors-backlog ≤30）。超過時先刪 `[猜]`，再刪重複，還超才問案主。
3. **教訓的升級路徑**：第一次 → memory；同類第二次 → 提議升成 dispatch.md 規則；被違反第二次 → 提議做成 hook。
4. **改框架一定留痕**：bump 版號（推翻規則＝MAJOR、加機制＝MINOR、修文字＝PATCH）＋決策紀錄一列「版號／日期／改了什麼／為什麼」。框架變更不用開功能票，但不能不留痕。
5. **一個 session 一個 worktree**：兩條 session 在同一棵工作樹 checkout／commit，會互相蓋掉沒提交的東西。主目錄只做合流。換到別的 worktree 要在那裡重跑簡報。
6. **git 只動指名的東西**：commit 指名到檔案；reset／revert／rebase 指名 commit 雜湊。
7. **寫的人不驗收**：驗收派 fresh context。對外動作驗最終狀態（push 完看 CI、部署完打健康檢查），不是看指令有沒有成功。
8. **換路，不要重試**：修 A 壞 B、同一段第三個特例、修好的錯又出現、為了過驗收去改驗收 → 停，寫一行「原路線為什麼不通」再換。
9. **派 subagent 三件套**：目標與動機／可打 ✅❌ 的驗收條件／回報格式。prompt 自己就讀得懂，不寫「如前所述」。背景同時 ≤3 個。
10. **先查證再斷言**：「沒看到」≠「不存在」，下結論前用第二種方法交叉查。
11. **一次收到多條指令**：每條只驗自己那條，全部做完再整體回歸一次。
12. **檢查指令輸出不接管線**（`| tail`），失敗會被吞掉。
13. **授權只算一次**：push／merge／部署的同意，不延續到下一張票或下一回合。
14. **恢復／壓縮後的 session 不是新 session**：不重做簡報、不重問入口。

## 4. Subagent 的關鍵：讓它有效的那一句

每個審查 subagent 都有一句「它存在的理由」，寫在檔頭註解裡，retro 時主要改的就是那一句：
- 對抗審查：「第 1 輪先看方向，再逐條推翻；每個結論指到檔案:行號」
- 規格審查：「實地打開程式碼驗證票的每一句自述」
- 破壞測試：「第一階段**不准看**測試計畫，先自己列至少 40 種弄壞它的方法」
- 校對者：「整份讀完，不准只看這次改的那幾行」
