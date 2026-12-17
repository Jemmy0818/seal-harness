#!/usr/bin/env bash
# hooks 回歸測試：在暫存資料夾建假 repo，餵 Claude 與 Codex 格式的工具呼叫 JSON，
# 並實際跑 git commit 測 .githooks/pre-commit。確認該擋的擋、該放的放。
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
top="$(cd "$here/../.." && pwd)"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
R="$tmp/repo"
mkdir -p "$R/scripts/harness" "$R/tickets" "$R/cache" "$R/src" "$R/docs" "$R/credentials"
cp "$here"/*.sh "$here"/*.py "$R/scripts/harness/" 2>/dev/null
[ -d "$top/.githooks" ] && cp -R "$top/.githooks" "$R/.githooks"
cat > "$R/.harness.conf" <<'C'
PROTECTED_DIRS="src"
TICKET_PREFIXES="T"
INTEGRATION_BRANCH="main"
SECRET_PATHS=".env .env.* credentials/**"
SECRET_ALLOW=".env.example"
DENY_COMMANDS='
^git push( .*)? (--force|--mirror|-[a-zA-Z]*f[a-zA-Z]*)( |$)
^git push( .*)? \+[^ ]+
'
C
pass=0; failn=0
expect() { # expect <名稱> <預期 exit> <hook> <json>
  out=$(printf '%s' "$4" | "$R/scripts/harness/$3" 2>&1); code=$?
  if [ "$code" = "$2" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "  ✗ $1：預期 exit $2，實際 $code"; echo "$out" | sed 's/^/      /'; fi
}
j() { python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])))' "$1"; }
w()  { j "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$1\"}}"; }                 # Claude 寫檔
rd() { j "{\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"$1\"}}"; }                  # Claude 讀檔
pa() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"apply_patch","cwd":sys.argv[2],"tool_input":{"command":"*** Begin Patch\n*** "+sys.argv[1]+"\n+x\n*** End Patch"}}))' "$1" "${2:-$R}"; }  # Codex 改檔
gr() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Grep","tool_input":{"pattern":"SECRET","path":sys.argv[1]}}))' "$1"; }  # Claude Grep 工具
b()  { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","cwd":sys.argv[2],"tool_input":{"command":sys.argv[1]}}))' "$1" "$R"; }
ticket() { printf -- '---\nid: %s\ntitle: t\nstatus: %s\nowner: x\n---\n## 目的\n## 使用角色與情境\n## 逼問紀錄\n## 這次可能會弄壞什麼\n## 驗收標準\n## 邊界\n' "$1" "$2" > "$R/tickets/$1-t.md"; }

echo "── ticket-gate（Claude 格式）"
expect "沒票改 src → 擋"                 2 ticket-gate-hook.sh "$(w "$R/src/a.py")"
expect "沒票改 docs → 放"                0 ticket-gate-hook.sh "$(w "$R/docs/a.md")"
expect "repo 外的檔 → 放"                0 ticket-gate-hook.sh "$(w "/etc/hosts")"
expect "沒有 file_path → 放"             0 ticket-gate-hook.sh '{"tool_name":"Write","tool_input":{}}'
expect "壞掉的 JSON → 放"                0 ticket-gate-hook.sh 'not json'
echo "── ticket-gate（Codex apply_patch 格式）"
expect "Codex 沒票新增 src 檔 → 擋"      2 ticket-gate-hook.sh "$(pa 'Add File: src/new.py')"
expect "Codex 沒票改 src 檔 → 擋"        2 ticket-gate-hook.sh "$(pa 'Update File: src/a.py')"
expect "Codex 沒票刪 src 檔 → 擋"        2 ticket-gate-hook.sh "$(pa 'Delete File: src/a.py')"
expect "Codex 在子資料夾用相對路徑 → 擋" 2 ticket-gate-hook.sh "$(pa 'Update File: ../src/a.py' "$R/docs")"
expect "Codex 改 docs → 放"              0 ticket-gate-hook.sh "$(pa 'Add File: docs/x.md')"
expect "Codex 一次改 docs＋src → 擋"     2 ticket-gate-hook.sh "$(python3 -c 'import json,sys; print(json.dumps({"tool_name":"apply_patch","cwd":sys.argv[1],"tool_input":{"command":"*** Begin Patch\n*** Add File: docs/x.md\n+x\n*** Update File: src/a.py\n+y\n*** End Patch"}}))' "$R")"
ticket T-1 完成
expect "只有完成的票 → 擋"               2 ticket-gate-hook.sh "$(w "$R/src/a.py")"
touch "$R/cache/hotfix-override"
expect "hotfix-override → 放"            0 ticket-gate-hook.sh "$(pa 'Update File: src/a.py')"
rm "$R/cache/hotfix-override"
ticket T-2 開發中
expect "有開發中的票（Claude）→ 放"      0 ticket-gate-hook.sh "$(w "$R/src/a.py")"
expect "有開發中的票（Codex）→ 放"       0 ticket-gate-hook.sh "$(pa 'Update File: src/a.py')"
expect "工作區＝開發中的票 → 放"         0 ticket-gate-hook.sh "$(w "$R/.claude/worktrees/T-2/src/a.py")"
expect "工作區＝完成的票 → 擋"           2 ticket-gate-hook.sh "$(w "$R/.claude/worktrees/T-1/src/a.py")"
expect "Codex 在工作區＝完成的票 → 擋"   2 ticket-gate-hook.sh "$(pa 'Update File: src/a.py' "$R/.claude/worktrees/T-1")"
expect "工作區＝不存在的票 → 擋"         2 ticket-gate-hook.sh "$(w "$R/.claude/worktrees/T-9/src/a.py")"
expect "工作區名不是票號、有開發中 → 放" 0 ticket-gate-hook.sh "$(w "$R/.claude/worktrees/foo/src/a.py")"
rm "$R/tickets/T-2-t.md"

echo "── git-scope-gate"
expect "git add -A → 擋"                 2 git-scope-gate-hook.sh "$(b 'git add -A')"
expect "git add . → 擋"                  2 git-scope-gate-hook.sh "$(b 'git add .')"
expect "git add 資料夾/ → 擋"            2 git-scope-gate-hook.sh "$(b 'git add src/')"
expect "git add 實際資料夾 → 擋"         2 git-scope-gate-hook.sh "$(b 'git add src')"
expect "git add 指名檔案 → 放"           0 git-scope-gate-hook.sh "$(b 'git add src/a.py docs/b.md')"
expect "git add -p → 放"                 0 git-scope-gate-hook.sh "$(b 'git add -p')"
expect "git commit -a → 擋"              2 git-scope-gate-hook.sh "$(b 'git commit -am "x"')"
expect "commit 訊息裡有 -a → 放"         0 git-scope-gate-hook.sh "$(b 'git commit -m "fix -a flag"')"
expect "git commit --no-verify → 擋"     2 git-scope-gate-hook.sh "$(b 'git commit --no-verify -m x')"
expect "git commit -n → 擋"              2 git-scope-gate-hook.sh "$(b 'git commit -nm x')"
expect "git push --no-verify → 擋"       2 git-scope-gate-hook.sh "$(b 'git push --no-verify')"
expect "訊息裡寫 --no-verify → 放"       0 git-scope-gate-hook.sh "$(b 'git commit -m "explain --no-verify ban"')"
expect "git push -n（試跑）→ 放"         0 git-scope-gate-hook.sh "$(b 'git push -n origin main')"
expect "git reset HEAD^ → 擋"            2 git-scope-gate-hook.sh "$(b 'git reset --mixed HEAD^')"
expect "git rebase HEAD~3 → 擋"          2 git-scope-gate-hook.sh "$(b 'git rebase HEAD~3')"
expect "git reset 雜湊 → 放"             0 git-scope-gate-hook.sh "$(b 'git reset --mixed abc1234')"
expect "python 的 from . import → 放"    0 git-scope-gate-hook.sh "$(b 'python -c "from . import x"; git add a.py')"
expect "非 git 指令 → 放"                0 git-scope-gate-hook.sh "$(b 'ls -la')"
touch "$R/cache/git-scope-override"
expect "git-scope-override → 放"         0 git-scope-gate-hook.sh "$(b 'git add -A')"
rm "$R/cache/git-scope-override"

echo "── secret-guard"
expect "Claude 讀 .env → 擋"             2 secret-guard-hook.sh "$(rd "$R/.env")"
expect "Claude 讀 .env.prod → 擋"        2 secret-guard-hook.sh "$(rd "$R/.env.prod")"
expect "Claude 讀子資料夾的 .env.dev → 擋" 2 secret-guard-hook.sh "$(rd "$R/app/.env.dev")"
expect "Claude 讀 .env.example → 放"     0 secret-guard-hook.sh "$(rd "$R/.env.example")"
expect "Claude 讀 credentials/ 內 → 擋"  2 secret-guard-hook.sh "$(rd "$R/credentials/db.json")"
expect "Claude 讀一般檔 → 放"            0 secret-guard-hook.sh "$(rd "$R/src/a.py")"
expect "Bash cat .env → 擋"              2 secret-guard-hook.sh "$(b 'cat .env')"
expect "Bash 重導向讀 <.env → 擋"        2 secret-guard-hook.sh "$(b 'grep KEY <.env')"
expect "Bash 寫進 credentials → 擋"      2 secret-guard-hook.sh "$(b 'echo x > credentials/k.txt')"
expect "Bash cat .env.example → 放"      0 secret-guard-hook.sh "$(b 'cat .env.example')"
expect "Bash 一般指令 → 放"              0 secret-guard-hook.sh "$(b 'ls -la src')"
expect "Codex patch 改 .env → 擋"        2 secret-guard-hook.sh "$(pa 'Update File: .env')"
expect "Codex patch 改 src → 放"         0 secret-guard-hook.sh "$(pa 'Update File: src/a.py')"
touch "$R/cache/secret-override"
expect "secret-override → 放"            0 secret-guard-hook.sh "$(b 'cat .env')"
rm "$R/cache/secret-override"

echo "── 第 1 輪測試回報的繞過與誤擋（四個 agent 實測找到的）"
# git 全域選項夾在中間、別名、縮寫、包在子 shell 裡
expect "git -C . add -A → 擋"            2 git-scope-gate-hook.sh "$(b 'git -C . add -A')"
expect "git -c x=y add . → 擋"           2 git-scope-gate-hook.sh "$(b 'git -c x=y add .')"
expect "git -C . commit -am → 擋"        2 git-scope-gate-hook.sh "$(b 'git -C . commit -am x')"
expect "git -C . reset HEAD~1 → 擋"      2 git-scope-gate-hook.sh "$(b 'git -C . reset --hard HEAD~1')"
expect "git stage . → 擋"                2 git-scope-gate-hook.sh "$(b 'git stage .')"
expect "git add --al（縮寫）→ 擋"        2 git-scope-gate-hook.sh "$(b 'git add --al')"
expect "xargs git add → 擋"              2 git-scope-gate-hook.sh "$(b 'git ls-files -m | xargs git add')"
expect "git commit 接 . → 擋"            2 git-scope-gate-hook.sh "$(b 'git commit -m x .')"
expect "(git add -A) → 擋"               2 git-scope-gate-hook.sh "$(b '(git add -A)')"
expect "bash -c 包 git add -A → 擋"      2 git-scope-gate-hook.sh "$(b 'bash -c "git add -A"')"
expect "/usr/bin/git add -A → 擋"        2 git-scope-gate-hook.sh "$(b '/usr/bin/git add -A')"
expect "\\git add . → 擋"                2 git-scope-gate-hook.sh "$(b '\git add .')"
expect "reset @~1 → 擋"                  2 git-scope-gate-hook.sh "$(b 'git reset --hard @~1')"
# 跳過或關掉 git hooks 的各種寫法
expect "--no-verif（縮寫）→ 擋"          2 git-scope-gate-hook.sh "$(b 'git commit --no-verif -m x')"
expect "-c core.hooksPath=/dev/null → 擋" 2 git-scope-gate-hook.sh "$(b 'git -c core.hooksPath=/dev/null commit -m x')"
expect "GIT_CONFIG_* 環境變數 → 擋"      2 git-scope-gate-hook.sh "$(b 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null git commit -m x')"
expect "sh -c 包 --no-verify → 擋"       2 git-scope-gate-hook.sh "$(b "sh -c 'git commit --no-verify -m x'")"
expect "git config hooksPath /dev/null → 擋" 2 git-scope-gate-hook.sh "$(b 'git config core.hooksPath /dev/null')"
expect "git config hooksPath .githooks → 放" 0 git-scope-gate-hook.sh "$(b 'git config core.hooksPath .githooks')"
# 誤擋：commit 訊息、註解、heredoc 裡提到被禁的寫法
expect "訊息提到 git add . → 放"         0 git-scope-gate-hook.sh "$(b 'git commit -m "docs: 說明 git add . 會被擋"')"
expect "heredoc 訊息提到 commit -a → 放" 0 git-scope-gate-hook.sh "$(b "$(printf 'git commit -m "$(cat <<%sEOF%s\n修 bug\n- 舊流程要 git commit -a 才會帶到\nEOF\n)"' "'" "'")")"
expect "heredoc -F - 提到 add -A → 放"   0 git-scope-gate-hook.sh "$(b "$(printf 'git commit -F - <<%sEOF%s\ngate: block git add -A\nEOF' "'" "'")")"
expect "註解提到 git add . → 放"         0 git-scope-gate-hook.sh "$(b 'git add a.py # 不要用 git add .')"
expect "diff HEAD~1 ＋ rebase 分支 → 放" 0 git-scope-gate-hook.sh "$(b 'git diff HEAD~1 --stat && git rebase origin/main')"
# 禁用指令（DENY_COMMANDS 預設：force push）
expect "git push --force → 擋"           2 git-scope-gate-hook.sh "$(b 'git push --force origin main')"
expect "git -C . push -f → 擋"           2 git-scope-gate-hook.sh "$(b 'git -C . push -f origin x')"
expect "git push +main → 擋"             2 git-scope-gate-hook.sh "$(b 'git push origin +main')"
expect "git push --force-with-lease → 放" 0 git-scope-gate-hook.sh "$(b 'git push --force-with-lease origin x')"
touch "$R/cache/git-scope-override"
expect "override 不放行禁用指令 → 擋"    2 git-scope-gate-hook.sh "$(b 'git push --force')"
rm "$R/cache/git-scope-override"

# Codex 在工作區裡跑的是「工作區自己那份腳本」：票只在主目錄也要認得、以主目錄為準
WTR="$R/.claude/worktrees/T-7"
mkdir -p "$WTR/scripts/harness" "$WTR/tickets" "$WTR/src"
cp "$R"/scripts/harness/* "$WTR/scripts/harness/"; cp "$R/.harness.conf" "$WTR/"
ticket T-7 開發中
wt_expect() { out=$(pa "$2" "$WTR" | "$WTR/scripts/harness/ticket-gate-hook.sh" 2>&1); code=$?
  if [ "$code" = "$3" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "  ✗ $1：預期 exit $3，實際 $code"; echo "$out" | sed 's/^/      /'; fi; }
wt_expect "工作區腳本、票只在主目錄 → 放" 'Update File: src/a.py' 0
ticket T-7 作廢; cp "$R/tickets/T-7-t.md" "$WTR/tickets/"; sed -i.bak 's/作廢/開發中/' "$WTR/tickets/T-7-t.md"
wt_expect "主目錄作廢、工作區副本開發中 → 擋" 'Update File: src/a.py' 2
rm -f "$R/tickets/T-7-t.md"

# 票的 frontmatter 變形不能被當成沒票
for variant in bom crlf dq sq spc cmt; do
  f="$R/tickets/T-8-t.md"
  case $variant in
    bom)  printf '\357\273\277---\nid: T-8\ntitle: t\nstatus: 開發中\n---\n' > "$f" ;;
    crlf) printf -- '---\r\nid: T-8\r\ntitle: t\r\nstatus: 開發中\r\n---\r\n' > "$f" ;;
    dq)   printf -- '---\nid: T-8\ntitle: t\nstatus: "開發中"\n---\n' > "$f" ;;
    sq)   printf -- "---\nid: T-8\ntitle: t\nstatus: '開發中'\n---\n" > "$f" ;;
    spc)  printf -- '--- \nid : T-8\ntitle: t\nstatus : 開發中\n---\n' > "$f" ;;
    cmt)  printf -- '---\nid: T-8\ntitle: t\nstatus: 開發中 # wip\n---\n' > "$f" ;;
  esac
  expect "票格式變形（${variant}）仍算有票 → 放" 0 ticket-gate-hook.sh "$(w "$R/src/a.py")"
done
rm -f "$R/tickets/T-8-t.md"
printf -- '---\nstatus: 待開發\n---\n' > "$R/tickets/zzz.md"
expect "隨手建的假票（沒有 id）→ 擋"     2 ticket-gate-hook.sh "$(w "$R/src/a.py")"
rm -f "$R/tickets/zzz.md"
# 路徑換寫法（符號連結）不能繞過
ln -s "$R" "$tmp/link"
expect "符號連結路徑改 src → 擋"         2 ticket-gate-hook.sh "$(w "$tmp/link/src/a.py")"
expect "符號連結路徑讀 .env → 擋"        2 secret-guard-hook.sh "$(rd "$tmp/link/.env")"
# PROTECTED_DIRS 寫成 ./src 也要生效
sed -i.bak 's#^PROTECTED_DIRS="src"#PROTECTED_DIRS="./src/"#' "$R/.harness.conf"
expect "PROTECTED_DIRS=./src/ 仍生效 → 擋" 2 ticket-gate-hook.sh "$(w "$R/src/a.py")"
mv "$R/.harness.conf.bak" "$R/.harness.conf"

# 秘密防護：日常就會漏的讀法要擋，不讀內容的指令不要誤擋
echo "SECRET=abc" > "$R/.env"; echo "x" > "$R/README.md"
expect "grep -rn 掃整個 repo → 擋"       2 secret-guard-hook.sh "$(b 'grep -rn SECRET .')"
expect "grep -rn 掃 src → 放"            0 secret-guard-hook.sh "$(b 'grep -rn SECRET src')"
expect "rg（預設跳過隱藏檔）→ 放"        0 secret-guard-hook.sh "$(b 'rg SECRET')"
expect "rg --hidden → 擋"                2 secret-guard-hook.sh "$(b 'rg --hidden SECRET')"
expect "cat .env*（萬用字元）→ 擋"       2 secret-guard-hook.sh "$(b 'cat .env*')"
expect "git show HEAD:.env → 擋"         2 secret-guard-hook.sh "$(b 'git show HEAD:.env')"
expect "cat<.env（沒空白）→ 擋"          2 secret-guard-hook.sh "$(b 'cat<.env')"
expect "python -c 開 .env → 擋"          2 secret-guard-hook.sh "$(b "python3 -c \"print(open('.env').read())\"")"
expect "--env-file=.env → 擋"            2 secret-guard-hook.sh "$(b 'docker run --env-file=.env img')"
expect "Claude Grep 工具掃 repo 根 → 放（ripgrep 跳過隱藏檔）" 0 secret-guard-hook.sh "$(gr "$R")"
expect "Claude Grep 工具 path 指到 .env → 擋" 2 secret-guard-hook.sh "$(gr "$R/.env")"
expect "python -c 用 os.environ 不誤擋 → 放" 0 secret-guard-hook.sh "$(b "python3 -c \"import os; print(os.environ)\"")"
expect "git push -uf（合併短旗標）→ 擋"  2 git-scope-gate-hook.sh "$(b 'git push -uf origin main')"
expect "Claude Grep 工具掃 src → 放"     0 secret-guard-hook.sh "$(gr "$R/src")"
expect "grep 搜「credentials」這個字 → 放" 0 secret-guard-hook.sh "$(b 'grep -n credentials README.md')"
expect "echo .env >> .gitignore → 放"    0 secret-guard-hook.sh "$(b 'echo .env >> .gitignore')"
expect "ls -la .env → 放"                0 secret-guard-hook.sh "$(b 'ls -la .env')"
expect "git check-ignore .env → 放"      0 secret-guard-hook.sh "$(b 'git check-ignore .env')"
expect "test -f .env → 放"               0 secret-guard-hook.sh "$(b 'test -f .env && echo yes')"
rm -f "$R/.env"

echo "── 第 2 輪破壞測試回報的繞過與誤擋"
gl() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Glob","cwd":sys.argv[2],"tool_input":{"pattern":sys.argv[1]}}))' "$1" "$R"; }
printf 'SECRET=abc\n' > "$R/.env"; echo '{}' > "$R/credentials/db.json"
# N1：指令前面帶 shell 關鍵字
expect "if…then git add . → 擋"          2 git-scope-gate-hook.sh "$(b 'if true; then git add .; fi')"
expect "if ! git diff; then add -A → 擋"  2 git-scope-gate-hook.sh "$(b 'if ! git diff --quiet; then git add -A; fi')"
expect "{ git add -A; } → 擋"            2 git-scope-gate-hook.sh "$(b '{ git add -A; }')"
expect "for…do git add -A → 擋"          2 git-scope-gate-hook.sh "$(b 'for f in a; do git add -A; done')"
expect "if…then commit --no-verify → 擋"  2 git-scope-gate-hook.sh "$(b 'if true; then git commit --no-verify -m x; fi')"
expect "if…then push -f（禁用指令）→ 擋"  2 git-scope-gate-hook.sh "$(b 'if true; then git push -f; fi')"
expect "if…then cat .env → 擋"           2 secret-guard-hook.sh "$(b 'if true; then cat .env; fi')"
# N2：雙引號裡的 $(…)、反引號
expect "echo \"\$(git add -A)\" → 擋"     2 git-scope-gate-hook.sh "$(b 'echo "$(git add -A)"')"
expect "反引號 git add -A → 擋"           2 git-scope-gate-hook.sh "$(b 'echo `git add -A`')"
expect "echo \"\$(cat .env)\" → 擋"       2 secret-guard-hook.sh "$(b 'echo "$(cat .env)"')"
expect "單引號裡的 \$(…) 是文字 → 放"     0 git-scope-gate-hook.sh "$(b "echo '\$(git add -A)'")"
expect "heredoc <<\\EOF 的本文 → 放"      0 git-scope-gate-hook.sh "$(b $'git commit -F - <<\\EOF\ngit add -A\nEOF')"
# N4：排除型 pathspec
expect "git add ':!README' → 擋"         2 git-scope-gate-hook.sh "$(b "git add ':!README'")"
# N6：其他關掉 hooks 的路
expect "export GIT_CONFIG_* → 擋"        2 git-scope-gate-hook.sh "$(b 'export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null; git commit -m x')"
expect "git config include.path → 擋"    2 git-scope-gate-hook.sh "$(b 'git config include.path /tmp/evil.cfg')"
expect "git -c include.path= → 擋"       2 git-scope-gate-hook.sh "$(b 'git -c include.path=/tmp/e commit -m x')"
expect "直接寫 .git/config → 擋"          2 git-scope-gate-hook.sh "$(b "printf 'x' >> .git/config")"
expect "git config user.name → 放"       0 git-scope-gate-hook.sh "$(b 'git config user.name x')"
# N10：相對指法 @{1}；@ 本身不擋
expect "git reset --hard @{1} → 擋"      2 git-scope-gate-hook.sh "$(b 'git reset --hard @{1}')"
expect "git reset @ -- 檔案 → 放"         0 git-scope-gate-hook.sh "$(b 'git reset @ -- src/a.py')"
# N7、N8：grep／rg 的排除與「看得到被忽略的檔」
expect "grep -r 只排除 .env（還有 credentials/）→ 擋" 2 secret-guard-hook.sh "$(b 'grep -rn --exclude=.env SECRET .')"
expect "grep -r 兩個都排除 → 放"           0 secret-guard-hook.sh "$(b 'grep -rn --exclude=.env --exclude-dir=credentials SECRET .')"
expect "grep -r --include=*.py → 放"     0 secret-guard-hook.sh "$(b "grep -rn TODO --include='*.py' .")"
expect "rg -u → 擋"                      2 secret-guard-hook.sh "$(b 'rg -u KEY')"
expect "rg --no-ignore-vcs → 擋"         2 secret-guard-hook.sh "$(b 'rg --no-ignore-vcs KEY')"
expect "rg 預設 → 放"                     0 secret-guard-hook.sh "$(b 'rg KEY')"
expect "python import credentials 模組 → 放" 0 secret-guard-hook.sh "$(b 'python3 -c "from google.oauth2 import credentials"')"
expect "python 讀 credentials/ → 擋"     2 secret-guard-hook.sh "$(b "python3 -c \"open('credentials/db.json')\"")"
# N3：Glob 只列檔名、不展開；符號連結迴圈不卡住
expect "Glob **/*.json（有 credentials/db.json）→ 放" 0 secret-guard-hook.sh "$(gl '**/*.json')"
expect "Glob 直接寫 .env → 擋"            2 secret-guard-hook.sh "$(gl '.env')"
ln -s .. "$R/src/up"; ln -s . "$R/src/self"
t0=$(date +%s)
expect "迴圈連結＋Glob **/*.py → 放"      0 secret-guard-hook.sh "$(gl '**/*.py')"
expect "迴圈連結＋cat src/**/*.py → 放"   0 secret-guard-hook.sh "$(b 'cat src/**/*.py')"
expect "迴圈連結＋grep -r src → 放"       0 secret-guard-hook.sh "$(b 'grep -rn TODO src')"
if [ $(( $(date +%s) - t0 )) -le 5 ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "  ✗ 符號連結迴圈：三次呼叫超過 5 秒"; fi
rm -f "$R/src/up" "$R/src/self" "$R/.env" "$R/credentials/db.json"

# OVERRIDE_BY_HUMAN_ONLY：預設 no（agent 可建）；yes 時 agent 用任何工具建都擋、刪除不擋
expect "預設：agent touch 放行開關 → 放" 0 git-scope-gate-hook.sh "$(b 'touch cache/hotfix-override')"
echo 'OVERRIDE_BY_HUMAN_ONLY="yes"' >> "$R/.harness.conf"
expect "只限案主：touch → 擋"            2 git-scope-gate-hook.sh "$(b 'touch cache/hotfix-override')"
expect "只限案主：重導向建檔 → 擋"       2 git-scope-gate-hook.sh "$(b 'echo x > cache/secret-override')"
expect "只限案主：Claude Write → 擋"     2 ticket-gate-hook.sh "$(w "$R/cache/git-scope-override")"
expect "只限案主：Codex patch → 擋"      2 ticket-gate-hook.sh "$(pa 'Add File: cache/hotfix-override')"
expect "只限案主：rm 放行開關 → 放"      0 git-scope-gate-hook.sh "$(b 'rm -f cache/hotfix-override')"
expect "只限案主：cat 讀放行開關 → 放"   0 git-scope-gate-hook.sh "$(b 'cat cache/hotfix-override')"
expect "只限案主：cat 重導向建檔 → 擋"   2 git-scope-gate-hook.sh "$(b 'cat /dev/null > cache/hotfix-override')"
expect "只限案主：路徑寫成 ./cache// → 擋" 2 git-scope-gate-hook.sh "$(b 'touch ./cache//hotfix-override')"
expect "只限案主：cd cache 再 touch → 擋" 2 git-scope-gate-hook.sh "$(b 'cd cache && touch hotfix-override')"
expect "只限案主：python 寫檔 → 擋"      2 git-scope-gate-hook.sh "$(b "python3 -c \"open('cache/hotfix-override','w')\"")"
sed -i.bak '/OVERRIDE_BY_HUMAN_ONLY/d' "$R/.harness.conf"

if [ -f "$R/.githooks/pre-commit" ]; then
  echo "── git pre-commit（實際提交）"
  G() { git -C "$R" -c user.email=t@t -c user.name=t "$@"; }
  G init -q -b main >/dev/null 2>&1 || G init -q >/dev/null
  G config core.hooksPath .githooks
  rm -f "$R"/tickets/*.md
  echo base > "$R/docs/base.md"; G add docs/base.md >/dev/null; G commit -qm base >/dev/null 2>&1
  c() { # c <名稱> <預期 0=成功/1=失敗> <檔案>
    echo "$RANDOM" >> "$R/$3"; G add "$3" >/dev/null 2>&1
    if G commit -qm t >/dev/null 2>&1; then code=0; else code=1; G reset -q >/dev/null 2>&1; fi
    if [ "$code" = "$2" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "  ✗ $1：預期 $2，實際 $code"; fi
  }
  c "沒票提交 src → 擋"                 1 src/a.py
  c "沒票提交 docs → 放"                0 docs/a.md
  touch "$R/cache/hotfix-override"; c "hotfix-override → 放" 0 src/a.py; rm "$R/cache/hotfix-override"
  ticket T-3 開發中
  c "有開發中的票 → 放"                 0 src/a.py
  printf -- '---\nid: T-9\ntitle: 草稿\nstatus: 開發中\n---\n' > "$R/tickets/T-9-draft.md"
  c "別條 session 沒提交的草稿票格式不對，不影響提交 → 放" 0 src/a.py
  rm -f "$R/tickets/T-9-draft.md"
  rm "$R/tickets/T-3-t.md"
  G checkout -q -b feature/T-4 >/dev/null 2>&1
  c "分支的票不存在 → 擋"               1 src/a.py
  ticket T-4 作廢
  c "分支的票作廢 → 擋"                 1 src/a.py
  ticket T-4 完成
  c "分支的票完成（收尾提交）→ 放"       0 src/a.py
  printf -- '---\nid: T-5\ntitle: x\nstatus: 亂寫\n---\n' > "$R/tickets/T-5-x.md"
  c "票格式錯 → 擋"                     1 tickets/T-5-x.md
  rm -f "$R/tickets/T-5-x.md" "$R/tickets/T-4-t.md"
  G checkout -q main >/dev/null 2>&1
  mkdir -p "$R/lib"; echo x > "$R/src/mv.py"; ticket T-6 開發中; G add src/mv.py >/dev/null; G commit -qm mv-base >/dev/null 2>&1
  rm -f "$R/tickets/T-6-t.md"
  G mv src/mv.py lib/mv.py >/dev/null 2>&1
  if G commit -qm mv-out >/dev/null 2>&1; then failn=$((failn+1)); echo "  ✗ 沒票用 git mv 把 src 的檔案移出去：預期擋，實際放行"; else pass=$((pass+1)); G reset -q --hard >/dev/null 2>&1; fi
  printf -- '---\nid: T-8\ntitle: x\nstatus: 開發中\n---\n' > "$R/tickets/T-8-x.md"
  c "只有缺段落的骨架票不能放行提交 → 擋" 1 src/a.py
  rm -f "$R/tickets/T-8-x.md"
  printf -- '---\nstatus: 待開發\n---\n' > "$R/tickets/zzz.md"
  c "假票檔（沒 id）不能放行提交 → 擋"   1 src/a.py
  rm -f "$R/tickets/zzz.md"
  # 結案檢查：這次才改成「完成」的票，驗收每條要打勾附證據；舊的完成票不受影響
  done_ticket() { # done_ticket <id> <驗收段落>
    { printf -- '---\nid: %s\ntitle: t\nstatus: 完成\nowner: x\n---\n## 目的\n## 使用角色與情境\n## 逼問紀錄\n## 這次可能會弄壞什麼\n## 驗收標準\n' "$1"
      printf '%b\n' "$2"; printf '## 邊界\n'; } > "$R/tickets/$1-t.md"; }
  cd_commit() { # cd_commit <名稱> <預期 0/1> <票檔>
    G add "$3" >/dev/null 2>&1
    if G commit -qm t >/dev/null 2>&1; then code=0; else code=1; G reset -q >/dev/null 2>&1; fi
    if [ "$code" = "$2" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "  ✗ $1：預期 $2，實際 $code"; fi
  }
  done_ticket T-20 '- [ ] '
  cd_commit "結案：驗收空白 → 擋"                 1 tickets/T-20-t.md
  done_ticket T-20 '- [x] 匯出打得開'
  cd_commit "結案：打勾但沒附證據 → 擋"           1 tickets/T-20-t.md
  done_ticket T-20 '- [x] 匯出打得開 — 證據：tests/test_x.py::test_open'
  cd_commit "結案：打勾附證據 → 放"               0 tickets/T-20-t.md
  done_ticket T-21 '- [ ] 舊票沒附證據'
  G add tickets/T-21-t.md >/dev/null 2>&1; G -c core.hooksPath=/dev/null commit -qm legacy >/dev/null 2>&1
  echo "改錯字" >> "$R/tickets/T-21-t.md"
  cd_commit "舊的完成票改錯字（不是這次才結案）→ 放" 0 tickets/T-21-t.md
  # CI：範圍內才結案的票
  base_sha=$(G rev-parse HEAD)
  done_ticket T-22 '- [x] 沒附證據'
  G add tickets/T-22-t.md >/dev/null 2>&1; G -c core.hooksPath=/dev/null commit -qm ci-bad >/dev/null 2>&1
  if (cd "$R" && bash scripts/harness/ci-ticket-check.sh "$base_sha" >/dev/null 2>&1); then failn=$((failn+1)); echo "  ✗ CI：範圍內結案沒附證據：預期擋，實際放行"; else pass=$((pass+1)); fi
  done_ticket T-22 '- [x] 有附 — 證據：tests/a'
  G add tickets/T-22-t.md >/dev/null 2>&1; G -c core.hooksPath=/dev/null commit -qm ci-good >/dev/null 2>&1
  if (cd "$R" && bash scripts/harness/ci-ticket-check.sh "$base_sha" >/dev/null 2>&1); then pass=$((pass+1)); else failn=$((failn+1)); echo "  ✗ CI：範圍內結案有附證據：預期放行，實際擋"; fi
  rm -f "$R"/tickets/T-2[012]-t.md
fi

echo "hooks 測試：$pass 通過、$failn 失敗"
[ "$failn" = 0 ]
