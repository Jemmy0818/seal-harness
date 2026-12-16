# git 波及範圍閘門＋禁用指令。stdin 是 hook JSON；有違規就把訊息印到 stderr 並 exit 2。
# 用法：python3 _command_guard.py <repo 根目錄>
# 為什麼：平行多 session 時，`git add <資料夾>` 會把別人還不想提交的檔案掃進 commit；
# `git reset HEAD^` 會退掉別條 session 剛推的 commit。共同點：對目錄現況的認知是舊的，卻下了波及範圍不明的指令。
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from _cmdparse import is_prefix_of, parse_git, simple_commands  # noqa: E402

ROOT = sys.argv[1] if len(sys.argv) > 1 else os.getcwd()
OVERRIDE = "cache/git-scope-override"
HOOKS_PATH = os.environ.get("GIT_HOOKS_PATH") or ".githooks"


def block(title, body):
    sys.stderr.write(f"[git-scope-gate] 擋下：{title}\n\n{body}\n（案主明確同意、確有必要：touch {OVERRIDE} 放行，用完刪掉）\n")
    sys.exit(2)


def deny_block(cmd, pat):
    sys.stderr.write(
        f"[deny-commands] 擋下：「{cmd}」符合 .harness.conf 的 DENY_COMMANDS（{pat}）。\n"
        "這類指令不可逆或會影響別人，本專案規定 agent 不執行。需要的話，請案主自己在終端機執行。\n"
    )
    sys.exit(2)


REL_HEAD = re.compile(r"^(head|@)([~^]|@\{)|^@\{|^orig_head", re.I)
MSG_OPTS = {"-m", "-F", "-C", "-c", "-t", "--message", "--file", "--reuse-message", "--reedit-message",
            "--template", "--author", "--date", "--fixup", "--squash", "--trailer", "--cleanup", "--pathspec-from-file"}


def is_dir(path, cwd):
    p = path if os.path.isabs(path) else os.path.join(cwd, path)
    return os.path.isdir(p)


def broad_path(a, cwd):
    """這個 pathspec 是不是「一整批」。"""
    if a in (".", "..", ":/", ":", "*") or a.endswith("/") or any(c in a for c in "*?[") or a.startswith((":(", ":!", ":^")):
        return True
    if a.startswith("$") or "`" in a:  # 變數、子指令：看不到實際是什麼
        return True
    return is_dir(a, cwd)


def check_git(env, argv, implicit, cwd):
    glob, sub, args = parse_git(argv)
    for k, v in glob:
        if k == "-C":
            cwd = v if os.path.isabs(v) else os.path.join(cwd, v)
    # ── 0) 關掉 git hooks（不管用哪種寫法）
    texts = [v for _, v in glob] + env + ([" ".join(args)] if sub == "config" else [])
    if any(re.search(r"hookspath|include\.path|includeif", t, re.I) for t in texts):
        if not (sub == "config" and args[-1:] == [HOOKS_PATH] and not any(k == "-c" for k, _ in glob)):
            block("指令會改掉或繞過 core.hooksPath。",
                  f"git hooks（{HOOKS_PATH}/）是所有 agent 共用的本機防線（無票不開發、票格式），不能關掉或改指到別處。")
    if any(e.split("=", 1)[0].startswith("GIT_CONFIG") for e in env):
        block("用 GIT_CONFIG_* 環境變數改 git 設定。", "這可以悄悄關掉 git hooks，不允許。")
    if sub == "stage":
        sub = "add"
    # ── 1) 跳過 hooks（--no-verify 與它的縮寫；commit 的 -n）
    if sub in ("commit", "push", "merge", "rebase", "am", "cherry-pick", "revert", "pull"):
        if any(is_prefix_of(a, "--no-verify", 6) for a in args):
            block(f"`git {sub} --no-verify`（或它的縮寫）會跳過 git hooks 的檢查。",
                  "被 git hook 擋下時，照它的訊息處理（開票、修票格式），不要跳過。")
    # ── 2) git add 的範圍
    if sub == "add":
        if implicit:
            block("`xargs git add` 這類寫法看不到會加進哪些檔案。", "請指名到檔案：git add path/to/file1 path/to/file2")
        shorts, longs, paths, patch, after_dd = set(), [], [], False, False
        it = iter(args)
        for a in it:
            if after_dd or not a.startswith("-") or a == "-":
                paths.append(a)
            elif a == "--":
                after_dd = True
            elif a.startswith("--"):
                longs.append(a)
                if a.split("=")[0] == "--pathspec-from-file":
                    paths.append("$")
            else:
                shorts.update(a[1:])
        patch = "p" in shorts or "i" in shorts or any(is_prefix_of(a, "--patch", 4) or is_prefix_of(a, "--interactive", 4) for a in longs)
        bad = []
        if "A" in shorts or "u" in shorts or any(
            is_prefix_of(a, "--all", 3) or is_prefix_of(a, "--update", 3) or is_prefix_of(a, "--no-ignore-removal", 6) for a in longs):
            bad.append("範圍旗標（-A／-u／--all／--update）")
        if not patch and any(broad_path(p, cwd) for p in paths):
            bad.append("一整批的路徑（. ／資料夾／萬用字元／變數）")
        if bad:
            block(f"`git add` 用了{'、'.join(bad)}。",
                  "平行多 session 時，同一個目錄隨時可能有別人沒提交的工作；整批加會把不是你改的東西一起提交。\n"
                  "請指名到檔案：git add path/to/file1 path/to/file2（要挑局部：git add -p）")
    # ── 3) git commit -a／帶整批 pathspec／-n
    if sub == "commit":
        shorts, paths, after_dd = set(), [], False
        i = 0
        while i < len(args):
            a = args[i]
            if after_dd or (not a.startswith("-")) or a == "-":
                paths.append(a)
            elif a == "--":
                after_dd = True
            elif a.startswith("--"):
                if a.split("=")[0] in MSG_OPTS and "=" not in a:
                    i += 1
                if is_prefix_of(a, "--all", 4):
                    shorts.add("a")
            else:
                for j, c in enumerate(a[1:]):
                    if c in "mFCct":  # 後面接的是訊息或檔名
                        if j == len(a) - 2:
                            i += 1
                        break
                    shorts.add(c)
            i += 1
        if "a" in shorts:
            block("`git commit -a` 會把所有已追蹤檔案的修改一起提交，包括別條 session 改到一半的。",
                  "請先指名檔案 `git add path/to/file`，再 `git commit`（不加 -a）。")
        if "n" in shorts:
            block("`git commit -n` 等於 --no-verify，會跳過 git hooks。", "被 git hook 擋下時照訊息處理，不要跳過。")
        if any(broad_path(p, cwd) for p in paths):
            block("`git commit` 後面接了一整批的路徑（. ／資料夾），會把範圍內所有已追蹤的修改一起提交。",
                  "請先 `git add` 指名檔案，再 `git commit`（後面不接路徑）。")
    # ── 4) 相對 commit 指法
    if sub in ("reset", "revert", "rebase"):
        if any(REL_HEAD.search(a) or "HEAD~" in a or "HEAD^" in a for a in args):
            block(f"`git {sub}` 用了 HEAD^／HEAD~n／@~ 這類相對指法。",
                  "平行多 session 下，HEAD 可能在你上次看之後就前進了，相對指法等於盲射。\n"
                  "請先看清楚再指名 commit 雜湊：git log --oneline -5 → git " + sub + " <你確認過的雜湊>")
    return sub, args


OVERRIDE_RE = re.compile(r"(hotfix|git-scope|secret)-override")
REDIR = re.compile(r"[0-9]*(>>?|>\||&>>?|<>)&?")


def redirect_targets(argv):
    return [argv[i + 1] for i, a in enumerate(argv[:-1]) if REDIR.fullmatch(a)]


def main():
    try:
        d = json.load(sys.stdin)
    except Exception:
        return
    ti = d.get("tool_input") or {}
    cmd = ti.get("command")
    if not isinstance(cmd, str) or not cmd.strip() or "*** Begin Patch" in cmd:
        return
    cwd = d.get("cwd") or os.getcwd()
    deny = [p.strip() for p in (os.environ.get("DENY_COMMANDS") or "").splitlines() if p.strip() and not p.strip().startswith("#")]
    scope_off = os.path.exists(os.path.join(ROOT, OVERRIDE))
    human_only = os.environ.get("OVERRIDE_BY_HUMAN_ONLY") == "yes"
    for env, argv, implicit in simple_commands(cmd):
        targets = redirect_targets(argv)
        if human_only and argv:
            # 讀、刪不擋；其他指令只要哪個字提到放行開關就擋（cd cache && touch hotfix-override、python 寫檔都算）；
            # 重導向的目標不管前面是什麼指令都看（cat /dev/null > cache/hotfix-override）
            words = targets if argv[0] in ("rm", "ls", "test", "[", "cat", "stat") else argv
            if any(OVERRIDE_RE.search(os.path.normpath(a)) for a in words):
                sys.stderr.write("[override] 擋下：本專案規定緊急放行開關只能由案主自己在終端機建立"
                                 "（.harness.conf 的 OVERRIDE_BY_HUMAN_ONLY=yes）。請告訴案主要建哪一個、為什麼。\n")
                sys.exit(2)
        if not scope_off:
            if any(re.search(r"(^|/)\.git/(config|hooks)", os.path.normpath(t)) for t in targets) or (
                    argv and os.path.basename(argv[0]) in ("tee", "cp", "mv", "ln", "sed")
                    and any(re.search(r"(^|/)\.git/(config|hooks)", os.path.normpath(a)) for a in argv[1:])):
                block("直接寫 .git/config 或 .git/hooks。", "這可以悄悄關掉 git hooks，不允許。改 git 設定請用 git config，並保持 core.hooksPath 不變。")
            if argv and argv[0] in ("export", "declare", "typeset", "setenv"):
                env = env + [a for a in argv[1:] if "=" in a or a.startswith("GIT_CONFIG")]
                argv = []
        if not argv:
            if not scope_off and any("hookspath" in e.lower() or e.startswith("GIT_CONFIG") for e in env):
                block("用環境變數改 git 設定。", "這可以悄悄關掉 git hooks，不允許。")
            continue
        norm = argv
        if argv[0] == "git":
            if not scope_off:
                check_git(env, argv, implicit, cwd)
            glob, sub, args = parse_git(argv)
            norm = ["git", sub] + args
        line = " ".join(norm)
        for pat in deny:
            try:
                if re.search(pat, line):
                    deny_block(line, pat)
            except re.error:
                sys.stderr.write(f"[deny-commands] .harness.conf 的 DENY_COMMANDS 有一條寫錯，略過：{pat}\n")


if __name__ == "__main__":
    main()
