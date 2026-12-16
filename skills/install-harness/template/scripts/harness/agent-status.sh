#!/usr/bin/env bash
# 專案現況簡報：框架版號、git、平行工作區、票況、票 lint、健康檢查。
# 開場 hook 會呼叫；也可以手動跑。只讀不改。
set -uo pipefail
# shellcheck source=_lib.sh
. "$(dirname "$0")/_lib.sh"
cd "$HARNESS_ROOT" || exit 0

echo "== framework =="
v=$(grep -Eo '框架版本：v[0-9]+\.[0-9]+\.[0-9]+' docs/FRAMEWORK.md 2>/dev/null | head -1)
echo "  ${v:-（docs/FRAMEWORK.md 找不到版號）}"

echo "== git =="
if git rev-parse --git-dir >/dev/null 2>&1; then
  br=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
  echo "  branch: $br"
  echo "  last:   $(git log -1 --oneline 2>/dev/null)"
  up=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)
  if [ -n "$up" ]; then
    set -- $(git rev-list --left-right --count "HEAD...$up" 2>/dev/null || echo "0 0")
    echo "  remote: 領先 $1、落後 $2（${up}）"
  else
    echo "  remote: 沒有追蹤分支"
  fi
  echo "  dirty:  $(git status --porcelain 2>/dev/null | wc -l | tr -d ' ') 個未提交檔案"

  echo "== 平行工作區 =="
  base="origin/$INTEGRATION_BRANCH"
  git rev-parse --verify -q "$base" >/dev/null || base="$INTEGRATION_BRANCH"
  n=0
  while IFS= read -r line; do
    case "$line" in worktree\ *) wt="${line#worktree }" ;; esac
    case "$line" in
      branch\ *)
        b="${line#branch refs/heads/}"
        [ "$wt" = "$HARNESS_ROOT" ] && continue
        d=$(git -C "$wt" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
        behind=$(git rev-list --count "$b..$base" 2>/dev/null || echo "?")
        echo "  $(basename "$wt")  ${b}・$d 未提交・落後 $behind"
        n=$((n+1)) ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null)
  [ "$n" = 0 ] && echo "  （沒有其他工作區）"
fi

echo "== tickets =="
if [ -d "$TICKET_DIR" ]; then
  for st in 待開發 開發中 完成 作廢; do
    c=0
    for f in "$TICKET_DIR"/*.md; do
      [ -f "$f" ] || continue
      case "$(basename "$f")" in README.md|_TEMPLATE.md) continue ;; esac
      [ "$(ticket_field "$f" status)" = "$st" ] && c=$((c+1))
    done
    echo "  $st: $c"
  done
  shown=0
  for f in "$TICKET_DIR"/*.md; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in README.md|_TEMPLATE.md) continue ;; esac
    st=$(ticket_field "$f" status)
    case "$st" in 待開發|開發中) ;; *) continue ;; esac
    [ "$shown" -ge 10 ] && { echo "  …（只列前 10 張）"; break; }
    echo "  → $(ticket_field "$f" id) [$st][$(ticket_field "$f" owner)] $(ticket_field "$f" title)"
    shown=$((shown+1))
  done
else
  echo "  （沒有 tickets/）"
fi

echo "== lint =="
if [ -x "$(dirname "$0")/ticket-lint.sh" ]; then
  "$(dirname "$0")/ticket-lint.sh" 2>&1 | tail -n 8 | sed 's/^/  /'
fi

echo "== 閘門 =="
[ -f cache/hotfix-override ] && echo "  ⚠️ cache/hotfix-override 存在：無票不開發的閘門目前是放行的，救火完要刪" || echo "  票務閘門正常"
[ -f cache/git-scope-override ] && echo "  ⚠️ cache/git-scope-override 存在：git 波及範圍閘門目前是放行的，用完要刪"
[ -f cache/secret-override ] && echo "  ⚠️ cache/secret-override 存在：秘密檔防護目前是放行的，用完要刪"
if [ -d .githooks ] && [ "$(git config --get core.hooksPath 2>/dev/null)" != ".githooks" ]; then echo "  ⚠️ git hooks 沒啟用（core.hooksPath 不是 .githooks）：跑 scripts/harness/setup-git-hooks.sh"; fi

if [ -n "$HEALTH_URL" ]; then
  echo "== health =="
  if curl -fsS -m 3 "$HEALTH_URL" >/dev/null 2>&1; then echo "  ✅ $HEALTH_URL"; else echo "  ❌ $HEALTH_URL 沒回應（環境可能沒啟動）"; fi
fi
exit 0
