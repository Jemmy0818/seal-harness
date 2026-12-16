# 共用：把一行 shell 指令拆成「一個個簡單指令」，給 git 閘門、禁用指令、秘密防護用。
# 用 shlex 真的解析引號，不靠正規表示式猜：
#   - commit 訊息、heredoc 本文裡的字不會被當成指令（避免誤擋）
#   - `git -C x add -A`、`(git add -A)`、`bash -c "..."`、`xargs git add` 都看得到（避免繞過）
#   - `if …; then git add -A; fi`、`{ …; }`、`! …`、`"$(git add -A)"`、反引號裡的指令也看得到（第 2 輪破壞測試 N1、N2）
# 邊界（老實寫）：變數展開（$f）、別名、寫成腳本再執行，靜態解析看不到。
import os
import re
import shlex

PUNCT = set(";&|()\n")
WRAPPERS = {"time", "nohup", "command", "builtin", "exec", "nice", "sudo", "doas", "caffeinate", "stdbuf"}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "fish"}
# shell 關鍵字：出現在指令開頭時跳過，看後面真正的指令（if true; then git add -A; fi）
KEYWORDS = {"if", "then", "else", "elif", "do", "while", "until", "!", "{", "}", "fi", "done", "esac", "function", "select"}
_HEREDOC = re.compile(r"<<-?[ \t]*\\?(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1([^\n]*)\n.*?\n[ \t]*\2[ \t]*(?=\n|$)", re.S)
_ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")


def strip_heredocs(cmd):
    """heredoc 的本文是資料（commit 訊息、檔案內容），不是指令。保留 << 那一行後面的部分。"""
    prev = None
    while prev != cmd:
        prev = cmd
        cmd = _HEREDOC.sub(lambda m: m.group(3), cmd, count=1)
    return cmd


def tokenize(cmd):
    cmd = strip_heredocs(cmd.replace("\\\r\n", " ").replace("\\\n", " "))
    lx = shlex.shlex(cmd, posix=True, punctuation_chars=";&|()<>\n")
    lx.whitespace = " \t\r"
    lx.whitespace_split = True
    lx.commenters = ""
    try:
        toks = list(lx)
    except ValueError:  # 引號沒配對：退回空白切
        toks = cmd.split()
    out, skip_line = [], False
    for t in toks:
        if t == "\n":
            skip_line = False
            out.append(t)
            continue
        if skip_line:
            continue
        if t.startswith("#"):  # bash 只有「字的開頭」的 # 才是註解
            skip_line = True
            continue
        out.append(t)
    return out


def substitutions(cmd):
    """找出 $(…) 與反引號裡的指令（雙引號裡的也算：bash 會執行它們；單引號裡的不算）。"""
    out, i, n, sq = [], 0, len(cmd), False
    while i < n:
        c = cmd[i]
        if sq:
            sq = c != "'"
        elif c == "'":
            sq = True
        elif c == "\\":
            i += 1
        elif c == "`":
            j = i + 1
            while j < n and cmd[j] != "`":
                j += 2 if cmd[j] == "\\" else 1
            out.append(cmd[i + 1:j])
            i = j
        elif c == "$" and cmd[i + 1:i + 2] == "(" and cmd[i + 2:i + 3] != "(":
            depth, j = 1, i + 2
            while j < n and depth:
                depth += {"(": 1, ")": -1}.get(cmd[j], 0)
                j += 1
            out.append(cmd[i + 2:j - 1])
            i = j - 1
        i += 1
    return out


def simple_commands(cmd, depth=0):
    """回傳 [(env_assignments, argv, implicit_args)]；implicit_args=True 表示參數來自 xargs 之類、看不到。"""
    res, cur = [], []
    if depth < 3:
        for sub in substitutions(strip_heredocs(cmd)):
            res.extend(simple_commands(sub, depth + 1))
    for t in tokenize(cmd) + [";"]:
        if t and all(c in PUNCT for c in t):
            if cur:
                res.extend(_unwrap(cur, depth))
            cur = []
        else:
            cur.append(t)
    return res


def _unwrap(argv, depth):
    env, implicit = [], False
    i = 0
    while i < len(argv):
        t = argv[i]
        base = os.path.basename(t.lstrip("\\"))
        if _ASSIGN.match(t):
            env.append(t)
            i += 1
        elif t in KEYWORDS:
            i += 1
        elif base in WRAPPERS:
            i += 1
            while i < len(argv) and argv[i].startswith("-"):
                i += 1
        elif base == "env":
            i += 1
            while i < len(argv) and (argv[i].startswith("-") or _ASSIGN.match(argv[i])):
                if _ASSIGN.match(argv[i]):
                    env.append(argv[i])
                i += 1
        elif base == "timeout":
            i += 1
            while i < len(argv) and argv[i].startswith("-"):
                i += 1
            i += 1  # 秒數
        elif base == "xargs":
            implicit = True
            i += 1
            while i < len(argv) and argv[i].startswith("-"):
                if argv[i] in ("-n", "-I", "-L", "-P", "-s", "-E", "-d", "-a"):
                    i += 1
                i += 1
        else:
            break
    argv = argv[i:]
    if not argv:
        return [(env, [], implicit)] if env else []
    base = os.path.basename(argv[0].lstrip("\\"))
    if depth < 3 and base in SHELLS:
        for j, a in enumerate(argv[1:], 1):
            if a.startswith("-") and "c" in a.lstrip("-") and not a.startswith("--") and j + 1 < len(argv):
                inner = simple_commands(argv[j + 1], depth + 1)
                return [(env + e, a2, implicit or imp) for e, a2, imp in inner]
    if depth < 3 and base == "eval" and len(argv) > 1:
        inner = simple_commands(" ".join(argv[1:]), depth + 1)
        return [(env + e, a2, implicit or imp) for e, a2, imp in inner]
    argv = [os.path.basename(argv[0].lstrip("\\"))] + argv[1:] if base == "git" else argv
    return [(env, argv, implicit)]


GIT_GLOBAL_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix", "--config-env"}


def parse_git(argv):
    """argv[0]=='git'。回傳 (globals[(opt, value)], subcommand, args)。"""
    i, glob = 1, []
    while i < len(argv) and argv[i].startswith("-"):
        a = argv[i]
        if a in GIT_GLOBAL_WITH_VALUE and i + 1 < len(argv):
            glob.append((a, argv[i + 1]))
            i += 2
        else:
            if "=" in a:
                k, v = a.split("=", 1)
                glob.append((k, v))
            else:
                glob.append((a, ""))
            i += 1
    sub = argv[i] if i < len(argv) else ""
    return glob, sub, argv[i + 1:]


def is_prefix_of(arg, full, minlen):
    """git 接受長選項的唯一前綴縮寫（--no-verif＝--no-verify）。"""
    name = arg.split("=", 1)[0]
    return len(name) >= minlen and full.startswith(name)
