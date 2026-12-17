---
name: grilling
description: Grill the user relentlessly about a plan, decision, or idea. Use when the user wants to stress-test their thinking, or uses any 'grill' trigger phrases.
---

<!--
Vendored（收進 repo，英文原文未改，最後一節〈本 repo 補充〉除外）自 mattpocock-skills plugin 的 skills/productivity/grilling。
授權 MIT，Copyright (c) 2026 Matt Pocock；完整授權見同目錄 ./LICENSE（MIT 要求隨附版權與授權聲明）。
收進 repo 版控的原因：pm／framework 入口引用它，讓每個 clone 都自帶，不必各機器另裝 plugin。
最後一節〈本 repo 補充〉不是原文（由 install-harness 加上），升級 vendored 版本時要保留。
-->

Interview me relentlessly about every aspect of this until we reach a shared understanding. Walk down each branch of the decision tree, resolving dependencies between decisions one-by-one. For each question, provide your recommended answer.

Ask the questions one at a time, waiting for feedback on each question before continuing. Asking multiple questions at once is bewildering.

If a *fact* can be found by exploring the environment (filesystem, tools, etc.), look it up rather than asking me. The *decisions*, though, are mine — put each one to me and wait for my answer.

Do not act on it until I confirm we have reached a shared understanding.

## 本 repo 補充（非原文）：對非工程師出取捨題、規則題

對象是不看程式的 PM 或客戶，不限特定的人。

- 題目與選項用對方看得到的情境命名：哪個畫面、哪張票、誰會收到通知、使用者會看到什麼。不用演算法或統計術語（例：離群值、中位數、快取失效）。
- 用到可能有兩種意思的詞，先講清楚指哪一種再問（例：「舊資料」是指上個月的，還是改版前的）。
- 出題前自問：「他沒看過程式，答得出這題嗎？」答不出來就改寫。
- 問題原因不明、或不同做法牽涉取捨時（例：「報表變慢了」），先問要改善的是哪個指標、現在是多少，再比較做法；
  沒資料就標成假設，不虛報改善幅度；結論可以是「維持現狀」。明確的小改動（改文案）不用走這段。
- 白話的通則在 `pm` 入口〈語言〉；本節只管出題這一步。
