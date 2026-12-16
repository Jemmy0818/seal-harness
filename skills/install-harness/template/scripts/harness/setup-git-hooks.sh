#!/usr/bin/env bash
# 讓 git 使用 repo 裡的 .githooks/（core.hooksPath 是每個 clone 自己的設定，不會跟著 git 走）。
# 重跑沒有副作用；開場 hook 會自動跑一次，新 clone 的人不用記得。
set -euo pipefail
TOP="$(git rev-parse --show-toplevel)"
cd "$TOP"
[ -d .githooks ] || exit 0
chmod +x .githooks/* 2>/dev/null || true
cur=$(git config --get core.hooksPath || true)
want="${GIT_HOOKS_PATH:-.githooks}"
[ -f scripts/harness/_lib.sh ] && want=$(bash -c '. scripts/harness/_lib.sh; echo "$GIT_HOOKS_PATH"')
if [ "$cur" != "$want" ]; then
  # 指到 /dev/null 或不存在的資料夾＝git hooks 被關掉了，直接改回來
  if [ -n "$cur" ] && [ "$cur" != "/dev/null" ] && [ -d "$cur" ]; then
    echo "⚠️ core.hooksPath 目前是「${cur}」，不是 ${want}。可能是別的工具（例如 husky）在用，沒有自動覆蓋；請把 .githooks/ 的檢查接進去，並在 .harness.conf 設 GIT_HOOKS_PATH。" >&2
    exit 0
  fi
  git config core.hooksPath "$want"
  echo "已設定 git hooks：core.hooksPath=${want}${cur:+（原本是 ${cur}，已改回）}"
fi
