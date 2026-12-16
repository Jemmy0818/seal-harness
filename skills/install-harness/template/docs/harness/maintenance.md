# maintenance.md — 制度檔維護（上限 25 行）

> harness 檔屬框架層：改動豁免功能票，但改後要 bump `docs/FRAMEWORK.md` 版號＋補決策紀錄。

## 可自行改（免問使用者）
- 踩坑教訓寫進 auto-memory（type: feedback/project）：一句可重認的情境＋下次怎麼做。
- 修已失效的事實（路徑／指令改名），附驗證證據；修錯字、斷鏈。

## 須先問使用者
- 改／刪任何規則、門檻數字、模型表；改 CLAUDE.md 路由、hooks、`.harness.conf`；新增制度檔；放寬行數上限。

## 升格與到期
- 同類教訓第 2 次出現 → 提議從 memory 升成 dispatch.md 規則（先問）。
- 同一條文字規則被違反第 2 次 → 提議做成 hook／lint，寫進 sensors-backlog.md（先問）。
- `[猜]` 到期仍無案例 → 提議刪除；有案例 → 換成案例編號。

## 精簡（防膨脹）
- 任一檔超上限：先刪 `[猜]` → 再刪重複 → 仍超才問使用者放寬。`scripts/harness/check.sh` 會檢查行數。
