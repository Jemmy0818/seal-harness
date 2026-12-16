# seal-harness

把一套 **Agent 協作框架（harness）** 裝進你的專案。Claude Code 與 Codex 都適用。

這套框架是從實際專案的經驗整理出來的，規則多半是 agent 真的出過事才補上的。

## 裝完會得到什麼

- **先問清楚再動工**：安裝時會用 grill 的方式逐題問你，把這些事情先想好：
  - 誰會用這個專案
  - 哪些資料夾要有票才能改
  - 秘密檔放在哪裡
  - 哪些指令 agent 不准跑
- **無票不開發**：agent 要改產品程式碼，得先有一張票，寫清楚目的、驗收標準和邊界。
- **三層防線**：同一套規則擋三次，不是只寫在文件裡：
  1. **agent hook**：Claude 和 Codex 每次動手前檢查。
  2. **git hook**：commit 和 merge 時檢查，用任何工具寫的都會經過。
  3. **CI**：連 `--no-verify` 跳過本機檢查的也擋得到。
- **git 波及範圍閘門**：擋 `git add -A`、`git commit -a`、`HEAD^` 這類可能掃到別人未提交工作的指令。
- **秘密檔防護**：擋 agent 把 `.env` 這類檔案讀進對話。這是比對指令文字，不是沙箱，限制寫在文件裡。
- **入口 skill**：team-leader（開場簡報）、pm、dev、framework、grilling。
- **審查 subagent**：對抗審查、規格審查、破壞測試、skill 校對。
- **自檢**：`scripts/harness/check.sh`，其中包含 170 項 hooks 回歸測試。

## 安裝

### Claude Code

在 Claude Code 裡輸入：

```
/plugin marketplace add Jemmy0818/seal-harness
/plugin install seal-harness@seal-harness
```

接著到你要套用的專案裡輸入：

```
/seal-harness:install-harness
```

### Codex（或不想用 plugin）

```bash
git clone https://github.com/Jemmy0818/seal-harness.git ~/seal-harness
mkdir -p ~/.agents/skills ~/.claude/skills
ln -s ~/seal-harness/skills/install-harness ~/.agents/skills/install-harness   # Codex
ln -s ~/seal-harness/skills/install-harness ~/.claude/skills/install-harness   # Claude Code
```

之後在專案裡跟 agent 說「裝 harness」，或是在 Claude Code 輸入 `/install-harness`。要更新時，到 `~/seal-harness` 執行 `git pull`。

## Codex 使用者要知道的事

- 第一次在專案裡開 Codex 時，會問你要不要信任這個專案和它的 hook，**要選信任**。不信任的話，Codex 那一層不會跑，只剩 git hook 會擋。
- Codex 預設的沙箱不准寫 `.git`，開工作區或 commit 時會失敗。處理方式有兩種，擇一即可：
  - 執行時加上 `--add-dir <repo>/.git`。在工作區裡 commit 的話，還要再加 `--add-dir <repo>/.git/worktrees/<票號>`。
  - 或者在專案的 `.codex/config.toml` 寫入：

    ```toml
    [sandbox_workspace_write]
    writable_roots = ["<repo 的絕對路徑>/.git", "<repo 的絕對路徑>/.git/worktrees/<票號>"]
    ```

  這個檔案裡寫的是絕對路徑，不要提交進 git。

## 需要

- git、bash（macOS 內建的 bash 3.2 就可以）、python3（3.9 以上）
- Claude Code 或 Codex CLI

## 擋不到的事（老實說）

- **秘密檔防護是比對指令文字**。用變數拼出路徑、或寫成腳本再執行，都擋不到。最可靠的做法是把秘密檔移出 repo。
- **agent 改得動 harness 自己的檔案**，例如 `.harness.conf`、`scripts/harness/`，改了就能讓閘門失效。目前只有文字規定。
- **直接推上整合分支時，CI 是推完才亮紅燈**。要事前擋住，得在 GitHub 設分支保護。
- **其他 agent（例如 Cursor）只有 git hook 這一層。**

## 授權

MIT，見 [LICENSE](LICENSE)。

`skills/install-harness/template/.agents/skills/grilling/` 改編自 Matt Pocock 的 mattpocock-skills（grilling skill），採 MIT 授權，原授權檔在同一個資料夾裡。
