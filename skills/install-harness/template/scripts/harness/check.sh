#!/usr/bin/env bash
# harness 自檢：hooks 回歸測試＋票 lint＋佔位字掃描＋settings JSON。全部通過 exit 0。
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=_lib.sh
. "$here/_lib.sh"
cd "$HARNESS_ROOT" || exit 1
fail=0
step() { printf '\n── %s\n' "$1"; }

step "hooks 回歸測試"
bash "$here/hooks-test.sh" || fail=1

step "票 lint"
bash "$here/ticket-lint.sh" || fail=1

step "settings.json 是合法 JSON"
if python3 -m json.tool .claude/settings.json >/dev/null; then echo "OK"; else echo "FAILED"; fail=1; fi

step "Codex 的 .codex/hooks.json 是合法 JSON"
if [ ! -f .codex/hooks.json ]; then echo "（沒有 .codex/hooks.json，略過）"
elif python3 -m json.tool .codex/hooks.json >/dev/null; then echo "OK"; else echo "FAILED"; fail=1; fi

step "兩邊 hook 接到的腳本都存在、可執行"
bad=$(python3 - <<'PY'
import json, os, re
for f in (".claude/settings.json", ".codex/hooks.json"):
    if not os.path.exists(f):
        continue
    d = json.load(open(f, encoding="utf-8"))
    for ev in (d.get("hooks") or {}).values():
        for grp in ev:
            for h in grp.get("hooks", []):
                for s in re.findall(r"scripts/harness/[A-Za-z0-9_.-]+\.sh", h.get("command", "")):
                    if not os.access(s, os.X_OK):
                        print(f"{f} 接到 {s}，但檔案不存在或不能執行")
PY
)
if [ -n "$bad" ]; then echo "$bad"; echo "FAILED"; fail=1; else echo "OK"; fi

step "Claude 轉接檔都指到存在的正本，name／description 一致"
miss=0
for a in .claude/skills/*/SKILL.md; do
  [ -f "$a" ] || continue
  n=$(basename "$(dirname "$a")"); c=".agents/skills/$n/SKILL.md"
  if [ ! -f "$c" ]; then echo "FAILED：$a 沒有對應的正本 $c"; miss=1; continue; fi
  for k in name description; do
    [ "$(ticket_field "$a" "$k")" = "$(ticket_field "$c" "$k")" ] || { echo "FAILED：$a 的 $k 跟正本不一致"; miss=1; }
  done
done
for c in .agents/skills/*/SKILL.md; do
  [ -f "$c" ] || continue
  n=$(basename "$(dirname "$c")")
  [ -f ".claude/skills/$n/SKILL.md" ] || { echo "FAILED：正本 $c 沒有 Claude 轉接檔"; miss=1; }
done
[ "$miss" = 0 ] && echo "OK" || fail=1

step "git hooks 已啟用（core.hooksPath=${GIT_HOOKS_PATH}）"
hp=$(git config --get core.hooksPath 2>/dev/null || true)
if [ ! -d "$GIT_HOOKS_PATH" ]; then echo "（沒有 ${GIT_HOOKS_PATH}/，略過）"
elif [ -n "${CI:-}" ]; then echo "（CI 環境不檢查）"
elif [ "$hp" = "$GIT_HOOKS_PATH" ]; then echo "OK"
elif [ -z "$hp" ]; then echo "⚠️ 還沒啟用：跑 scripts/harness/setup-git-hooks.sh（開場 hook 也會自動做）"
else echo "FAILED：core.hooksPath 被改成「${hp}」，git hooks 不會跑。跑 scripts/harness/setup-git-hooks.sh 改回來"; fail=1; fi

step "佔位字沒有殘留（只掃 harness 自己的檔案與每張票）"
NAMES='PROJECT_NAME|DATE|EXPIRY|PROTECTED_DIRS|TICKET_PREFIXES|INTEGRATION_BRANCH|CHECK_CMD|CI_RUN_CHECK_CMD|HEALTH_URL|SECRET_PATHS|DENY_COMMANDS|OVERRIDE_BY_HUMAN_ONLY|ID|TITLE'
files=".harness.conf AGENTS.md CLAUDE.md docs/FRAMEWORK.md docs/SPEC.md docs/harness .agents/skills .claude/skills .claude/agents tickets/README.md .github/workflows/harness.yml"
for t in tickets/*.md; do case "$t" in */_TEMPLATE.md|*/README.md) ;; *) [ -f "$t" ] && files="$files $t" ;; esac; done
# shellcheck disable=SC2086
left=$(grep -rnE "\{\{(${NAMES})\}\}|<!-- 填：" $files 2>/dev/null || true)
if [ -n "$left" ]; then echo "$left"; echo "FAILED：上面這些還沒填"; fail=1; else echo "OK"; fi

step "PROTECTED_DIRS 每個資料夾都存在"
miss=0
for d in $PROTECTED_DIRS; do [ -d "$d" ] || { echo "FAILED：.harness.conf 的 PROTECTED_DIRS 有「${d}」，但這個資料夾不存在（閘門會形同虛設）"; miss=1; }; done
[ -z "$PROTECTED_DIRS" ] && echo "⚠️ PROTECTED_DIRS 是空的：無票不開發的閘門不會擋任何東西"
[ "$miss" = 0 ] && echo "OK" || fail=1

step "秘密檔沒有被 git 追蹤"
tracked=$(SECRET_PATHS="$SECRET_PATHS" SECRET_ALLOW="${SECRET_ALLOW:-}" python3 - <<'PY'
import fnmatch, os, subprocess
pats = os.environ["SECRET_PATHS"].split(); allow = os.environ["SECRET_ALLOW"].split()
files = subprocess.run(["git", "ls-files"], capture_output=True, text=True).stdout.splitlines()
for f in files:
    n = os.path.basename(f)
    if any(fnmatch.fnmatch(f, a) or fnmatch.fnmatch(n, a) for a in allow):
        continue
    for p in pats:
        if fnmatch.fnmatch(f, p) or ("/" not in p and fnmatch.fnmatch(n, p)) or (p.endswith("/**") and f.startswith(p[:-2])):
            print(f); break
PY
)
if [ -n "$tracked" ]; then echo "$tracked"; echo "FAILED：上面的秘密檔已經在 git 裡（歷史紀錄也有）。請案主決定：git rm --cached、加進 .gitignore、並更換裡面的密碼／金鑰"; fail=1; else echo "OK"; fi

step "秘密檔都在 .gitignore 裡（Claude 的 Grep 工具和 rg 靠這個跳過它）"
unignored=$(SECRET_PATHS="$SECRET_PATHS" SECRET_ALLOW="${SECRET_ALLOW:-}" python3 - <<'PY'
import fnmatch, os, subprocess
pats = os.environ["SECRET_PATHS"].split(); allow = os.environ["SECRET_ALLOW"].split()
skip = {".git", "node_modules", ".venv", "venv", "__pycache__", "worktrees"}
for dp, dns, fns in os.walk("."):
    dns[:] = [d for d in dns if d not in skip]
    for n in fns + dns:
        f = os.path.relpath(os.path.join(dp, n), ".")
        if any(fnmatch.fnmatch(f, a) or fnmatch.fnmatch(n, a) for a in allow):
            continue
        if any(fnmatch.fnmatch(f, p) or ("/" not in p and fnmatch.fnmatch(n, p)) or (p.endswith("/**") and f == p[:-3]) for p in pats):
            if subprocess.run(["git", "check-ignore", "-q", f]).returncode != 0:
                print(f)
PY
)
if [ -n "$unignored" ]; then echo "$unignored"; echo "FAILED：上面的秘密檔沒有在 .gitignore 裡：可能被誤提交，Claude 的 Grep 工具和 rg 也會掃進去。請加進 .gitignore"; fail=1; else echo "OK"; fi

step ".harness.conf 讀得進來（例：DENY_COMMANDS 裡有單引號會整份讀不進來）"
if [ ! -f .harness.conf ]; then echo "⚠️ 沒有 .harness.conf，全部用預設值"
elif bash -n .harness.conf 2>&1 && ( . ./.harness.conf ) >/dev/null 2>&1; then echo "OK"
else echo "FAILED：.harness.conf 有語法錯誤，閘門會用預設值（可能整個失效）"; fail=1; fi

step "制度檔行數上限"
lim() { [ -f "$1" ] || return 0; l=$(wc -l < "$1" | tr -d ' '); if [ "$l" -gt "$2" ]; then echo "FAILED：$1 $l 行，上限 $2"; fail=1; else echo "OK：$1 $l/$2"; fi; }
lim docs/harness/dispatch.md 60
lim docs/harness/maintenance.md 25
lim docs/harness/sensors-backlog.md 30

step "bash 3.2 相容：\$變數 後面不能緊接全形字（要寫成 \${變數}）"
bad=$(grep -nE '\$[A-Za-z_][A-Za-z0-9_]*[^ -~[:space:]]' scripts/harness/*.sh .githooks/* 2>/dev/null | grep -v '^\s*#' || true)
if [ -n "$bad" ]; then echo "$bad"; echo "FAILED"; fail=1; else echo "OK"; fi

step "CLAUDE.md 引用的檔案都存在"
miss=0
for p in $(grep -oE '(\.claude|docs|scripts|tickets)/[A-Za-z0-9_./-]+' CLAUDE.md 2>/dev/null | sed 's/[.,)]*$//' | sort -u); do
  case "$p" in *'<'*|*'*'*) continue ;; esac
  [ -e "$p" ] || { echo "FAILED：CLAUDE.md 提到 ${p}，但檔案不存在"; miss=1; }
done
[ "$miss" = 0 ] && echo "OK" || fail=1

echo
if [ "$fail" = 0 ]; then echo "✅ harness 自檢全部通過"; else echo "❌ harness 自檢有失敗項目"; fi
exit "$fail"
