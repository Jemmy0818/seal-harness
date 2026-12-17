# sensors-backlog.md — 可機制化的規則（上限 30 行）

> 原則：能用 hook／測試／CI 自動擋的，不留文字規則。造好一項就從「待造」移到「現役」。

## 現役
> agent hook 同一批腳本接兩邊：Claude `.claude/settings.json`、Codex `.codex/hooks.json`。
- SessionStart `session-start-hook.sh`：開場規則＋即時狀態注入；分辨恢復／壓縮；自動啟用 git hooks。
- PreToolUse `ticket-gate-hook.sh`：無票不開發（Claude Edit／Write、Codex apply_patch）；工作區名稱是票號時只看那張票。
- PreToolUse `git-scope-gate-hook.sh`：擋 `git add -A`／`.`／資料夾、`commit -a`、`HEAD^`、`--no-verify`。
- PreToolUse `secret-guard-hook.sh`：讀寫或指令提到 SECRET_PATHS 就擋（字串比對）。Claude 另有 permissions.deny。
- `.githooks/pre-commit`：提交時無票不開發（含 Bash 寫的檔、git mv 移出）＋票 lint（只看這次提交的票與放行依據的票）；`pre-merge-commit`：merge 也跑同一套；`pre-push`：跑 check.sh。
- CI `.github/workflows/harness.yml`：check.sh＋`ci-ticket-check.sh`（PR 與直接推整合分支：改到受保護資料夾要對得到票，補擋 --no-verify）。
- `ticket-lint.sh`：票格式、撞號、缺段落、衝突標記；這次才改成「完成」的票，驗收每條要打勾附證據（pre-commit＋CI）。
- `check.sh`：hooks 回歸測試、佔位字殘留、制度檔行數上限、CLAUDE.md 引用存在。

## 待造（每項：擋什麼 → 怎麼造）
1. **CI 失敗也照樣進了整合分支**：直接推時 CI 是事後才紅 → 在 git 託管平台設分支保護（要求走 PR、harness 檢查通過才能合）。
2. **Codex 沙箱寫入位置每個工作區要開一次**：`.git/worktrees/<票號>` → 研究能否一次開整個 `.git/worktrees`（未實測）。
3. **push 前落後遠端就擋**：防平行 session 互相覆蓋 → PreToolUse(Bash) 比對 `git rev-list HEAD..@{u}`。
4. **push 後驗終態**：防「push 成功≠部署成功」→ push 後自動看 CI／部署結論。
5. **其他 agent 的 hook**（Cursor 等）：目前只有 git hook 這層 → 有需要時照 `.codex/hooks.json` 的方式接同一批腳本。
6. **harness 檔誰能動**：agent 能改 `.harness.conf`／`.githooks/`／`scripts/harness/` 讓閘門失效，目前只靠文字（override 檔可設 `OVERRIDE_BY_HUMAN_ONLY=yes` 限案主）。
7. **不跑 pre-commit 的提交**：`cherry-pick` 不觸發 pre-commit（merge 已由 pre-merge-commit 補上）→ 靠 CI。
8. **改 harness 檔沒留紀錄**（便宜）：CI 檢查改到 `.harness.conf`／`.githooks/`／`scripts/harness/` 就要同時改 `docs/FRAMEWORK.md`。
9. **測試結果綁版本**：結案後又改了程式碼，舊的測試結果還算數 → CI 比對證據對應的 commit。
10. **高風險票強制獨立驗收**：碰權限／金額／隱私／不可逆的票 → 票上標風險類別＋審查紀錄；目前靠派工規則（文字）。
<!-- 填：grill 第 11 題提到、但第一版沒做的 -->
