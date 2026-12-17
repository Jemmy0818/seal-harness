# shellcheck shell=bash
# 共用：找 repo 根目錄、讀 .harness.conf、讀票。由其他腳本 source。
# 注意（macOS 內建 bash 3.2）：$變數 後面緊接全形字要寫成 ${變數}，check.sh 會檢查。
HARNESS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
SECRET_PATHS=""; SECRET_ALLOW=""; PROTECTED_DIRS=""; TICKET_PREFIXES=""; INTEGRATION_BRANCH="main"
CHECK_CMD=""; HEALTH_URL=""; DENY_COMMANDS=""; GIT_HOOKS_PATH=".githooks"; OVERRIDE_BY_HUMAN_ONLY="no"; CI_RUN_CHECK_CMD="no"
# shellcheck disable=SC1091
[ -f "$HARNESS_ROOT/.harness.conf" ] && . "$HARNESS_ROOT/.harness.conf"

# PROTECTED_DIRS 正規化：去掉開頭的 ./ 和結尾的 /（"./src" 寫法不會讓閘門靜默失效）
_pd=""
for _d in $PROTECTED_DIRS; do _d="${_d#./}"; _d="${_d%/}"; [ -n "$_d" ] && _pd="$_pd $_d"; done
PROTECTED_DIRS="${_pd# }"; unset _pd _d

TICKET_DIR="$HARNESS_ROOT/tickets"
TICKET_ID_RE='^[A-Z][A-Z0-9]*-[0-9]+$'

# 主目錄：在工作區（git worktree）裡時，指向主 repo；票以主目錄那份為準。
HARNESS_MAIN="$HARNESS_ROOT"
_common=$(git -C "$HARNESS_ROOT" rev-parse --git-common-dir 2>/dev/null || true)
if [ -n "$_common" ]; then
  case "$_common" in /*) ;; *) _common="$HARNESS_ROOT/$_common" ;; esac
  _m="$(cd "$(dirname "$_common")" 2>/dev/null && pwd -P)" && [ -n "$_m" ] && HARNESS_MAIN="$_m"
fi
unset _common _m

# 讀票的 frontmatter 欄位：ticket_field <檔案> <欄位>
# 容忍：BOM、CRLF、值加引號、冒號前後空白、行尾 # 註解、分隔線後多空白。
ticket_field() {
  [ -f "$1" ] || return 0
  LC_ALL=C awk -v k="$2" '
    { sub(/\r$/, "") }
    NR==1 { sub(/^\357\273\277/, "") }
    NR==1 && $0 !~ /^---[ \t]*$/ {exit}
    NR>1 && $0 ~ /^---[ \t]*$/ {exit}
    NR>1 {
      i = index($0, ":"); if (i == 0) next
      key = substr($0, 1, i-1); gsub(/^[ \t]+|[ \t]+$/, "", key)
      if (key != k) next
      v = substr($0, i+1)
      sub(/[ \t]+#.*$/, "", v); gsub(/^[ \t]+|[ \t]+$/, "", v)
      if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v = substr(v, 2, length(v)-2)
      print v; exit
    }
  ' "$1"
}

# 這個檔案算不算一張「有效的票」：id 格式對、檔名以 id 開頭（隨手建的假檔不算）
ticket_valid() {
  local f="$1" id b
  id=$(ticket_field "$f" id); b=$(basename "$f")
  printf '%s' "$id" | grep -qE "$TICKET_ID_RE" || return 1
  case "$b" in "$id"-*|"$id".md) return 0 ;; esac
  return 1
}

# 票是不是「待開發／開發中」（而且是有效的票）
ticket_is_open() {
  ticket_valid "$1" || return 1
  case "$(ticket_field "$1" status)" in 待開發|開發中) return 0 ;; esac
  return 1
}

# 依序在資料夾裡找某張票（找到就印路徑）。呼叫時把主目錄放前面，主目錄那份為準。
find_ticket() { # find_ticket <票號> <資料夾>...
  local id="$1" dir f; shift
  for dir in "$@"; do
    for f in "$dir/$id"-*.md "$dir/$id.md"; do [ -f "$f" ] && { echo "$f"; return 0; }; done
  done
  return 1
}

# 這張票是不是「這次才改成完成」：現在的狀態是完成，舊版本（<rev>:<相對路徑>）不是完成或不存在。
# 用來只對新結案的票嚴格檢查驗收證據，舊的完成票不受影響。
ticket_newly_done() { # ticket_newly_done <檔案> <相對 repo 根的路徑> <舊版本 rev>
  local f="$1" rel="$2" rev="$3" tmp old
  [ "$(ticket_field "$f" status)" = "完成" ] || return 1
  tmp=$(mktemp) || return 0
  if git show "$rev:$rel" > "$tmp" 2>/dev/null; then old=$(ticket_field "$tmp" status); else old=""; fi
  rm -f "$tmp"
  [ "$old" != "完成" ]
}

# 任何一個資料夾裡有沒有待開發／開發中的有效票
any_open_ticket() {
  local dir f
  for dir in "$@"; do
    [ -d "$dir" ] || continue
    for f in "$dir"/*.md; do
      [ -f "$f" ] || continue
      case "$(basename "$f")" in README.md|_TEMPLATE.md) continue ;; esac
      ticket_is_open "$f" && return 0
    done
  done
  return 1
}

# 這個路徑（相對 repo 根）在不在受保護資料夾裡；在的話印出是哪一個
protected_dir_of() {
  local rel="$1" d
  for d in $PROTECTED_DIRS; do case "$rel" in "$d"/*) echo "$d"; return 0 ;; esac; done
  return 1
}

# 從 hook 的 stdin JSON 取出「這次要寫的檔案」的真實絕對路徑，一行一個。
# 認得兩種格式：Claude（tool_input.file_path／notebook_path）、Codex（apply_patch 的 patch 文字，
# 路徑相對 payload 的 cwd）。一律轉成 realpath，符號連結或 /tmp 與 /private/tmp 這類寫法不會對不上。
hook_target_paths() {
  python3 -c '
import json, os, re, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
ti = d.get("tool_input") or {}
cwd = d.get("cwd") or os.getcwd()
paths = []
for k in ("file_path", "notebook_path"):
    if isinstance(ti.get(k), str) and ti[k]:
        paths.append(ti[k])
cmd = ti.get("command") if isinstance(ti.get("command"), str) else ""
if d.get("tool_name") == "apply_patch" or "*** Begin Patch" in cmd:
    for m in re.finditer(r"^[ \t]*\*\*\*[ \t]+(?:(?:Add|Update|Delete)[ \t]+File|Move[ \t]+to):[ \t]*(.+?)[ \t]*$", cmd, re.M):
        paths.append(m.group(1))
for p in paths:
    print(os.path.realpath(p if os.path.isabs(p) else os.path.join(cwd, p)))
' 2>/dev/null || true
}
