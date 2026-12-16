#!/usr/bin/env bash
# PreToolUse（Bash；Claude 與 Codex 的工具名都是 Bash、指令在 tool_input.command）：
#   1) git 波及範圍：擋 `git add` 整批（-A／-u／.／資料夾／萬用字元）、`git commit -a`／-n／接整批路徑、
#      reset／revert／rebase 用 HEAD^／HEAD~n／@~、--no-verify（含縮寫）、改掉或繞過 core.hooksPath。
#   2) 禁用指令：.harness.conf 的 DENY_COMMANDS（例：git push --force）。Claude 另有 permissions.deny；
#      Codex 沒有對應設定，這支是兩邊共用的那一道。
# 解析在 _command_guard.py（用 shlex 真的拆引號、heredoc、-C、bash -c、xargs）。
# 邊界（老實寫）：變數展開（git add ${f}）、別名、寫成腳本再執行看不到；git hooks 與 CI 補擋。
# 逃生口：cache/git-scope-override 只放行第 1 類；DENY_COMMANDS 沒有逃生口（請案主自己執行）。
set -uo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
DENY_COMMANDS="${DENY_COMMANDS:-}" GIT_HOOKS_PATH="${GIT_HOOKS_PATH:-.githooks}" OVERRIDE_BY_HUMAN_ONLY="${OVERRIDE_BY_HUMAN_ONLY:-no}" \
  python3 "$(dirname "$0")/_command_guard.py" "$HARNESS_ROOT"
