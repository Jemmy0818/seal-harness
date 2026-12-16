# secret-guard-hook.sh 的比對邏輯：stdin 是 hook JSON，印出第一個碰到的秘密路徑（相對 repo 根）與原因。
# 環境變數：ROOT、SECRET_PATHS、SECRET_ALLOW。
# Claude 的 Grep／Glob 只擋 path／glob 直接指到秘密檔的情況：它底層是 ripgrep，預設跳過隱藏檔與 .gitignore 裡的檔，
#   所以「資料夾裡有秘密檔」不擋（第 2 輪審查：擋了會讓最常用的搜尋天天被擋，卻沒有多保護到什麼）。
#   前提是秘密檔要在 .gitignore 裡——check.sh 會檢查。
# 擋得到：直接讀寫秘密檔（Read／Grep／Glob／Edit／apply_patch／cat／head／cp／重導向…）、萬用字元
#         （cat .env*）、git show <rev>:<秘密檔>、grep -r 掃到含秘密檔的資料夾、python -c／node -e 程式碼裡寫出檔名。
# Glob 工具只列檔名、不讀內容：只擋 pattern 本身就是秘密檔的情況（不展開，大 repo 與符號連結迴圈不會卡住）。
# 萬用字元只展開一層、不遞迴；grep -r 掃資料夾時，--exclude／--exclude-dir／--include 要把每個秘密檔都排除掉才放行。
# 擋不到（老實寫）：用變數或字串拼出路徑（f=.e; cat ${f}nv、open(".e"+"nv")）、寫成腳本再執行、
#         符號連結以外的間接讀取。這是提醒，不是沙箱；真正的保護是把秘密移出 repo。
import fnmatch
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from _cmdparse import parse_git, simple_commands  # noqa: E402

ROOT = os.path.realpath(os.environ["ROOT"])
PATS = os.environ.get("SECRET_PATHS", "").split()
ALLOW = os.environ.get("SECRET_ALLOW", "").split()
FOLD = sys.platform == "darwin"  # macOS 預設不分大小寫
NO_READ = {"ls", "test", "[", "stat", "touch", "mkdir", "realpath", "dirname", "basename", "which", "true"}
NO_ARGS = {"echo", "printf"}  # 參數是文字，只看重導向
SEARCH = {"grep", "egrep", "fgrep", "rg", "ag", "ack"}
INTERP = {"python", "python3", "node", "ruby", "perl", "php", "deno", "bun", "osascript"}
SKIP_DIRS = {".git", "node_modules", ".venv", "venv", "__pycache__", ".claude", "vendor", "dist", "build", ".next", "target"}


def f(s):
    return s.lower() if FOLD else s


def rel(p, cwd):
    p = os.path.realpath(p if os.path.isabs(p) else os.path.join(cwd, p))
    m = re.match(r".*/\.claude/worktrees/[^/]+/(.*)$", p)
    if m:
        return m.group(1)
    if p == ROOT or p.startswith(ROOT + "/"):
        return os.path.relpath(p, ROOT)
    return None


def secret(r):
    if r is None or r == ".":
        return False
    r2, name = f(r), f(os.path.basename(r))
    if any(fnmatch.fnmatch(r2, f(a)) or fnmatch.fnmatch(name, f(a)) for a in ALLOW):
        return False
    for pat in PATS:
        p = f(pat)
        if fnmatch.fnmatch(r2, p) or ("/" not in p and fnmatch.fnmatch(name, p)):
            return True
        if p.endswith("/**") and (r2 == p[:-3] or r2.startswith(p[:-2])):
            return True
    return False


def expand(tok, cwd):
    """含萬用字元的參數：展開後逐一檢查（cat .env* 會碰到 .env）。"""
    if any(c in tok for c in "*?["):
        base = tok if os.path.isabs(tok) else os.path.join(cwd, tok)
        return glob.glob(base) or [tok]  # 不遞迴：** 當成 *（遞迴展開在大 repo、符號連結迴圈會卡住）
    return [tok]


def dir_secrets(d, cwd):
    """資料夾底下所有秘密檔（相對 repo 根）。os.walk 不跟符號連結，不會繞圈。"""
    top = os.path.realpath(d if os.path.isabs(d) else os.path.join(cwd, d))
    out = []
    if not os.path.isdir(top):
        return out
    for dp, dns, fns in os.walk(top):
        dns[:] = [x for x in dns if x not in SKIP_DIRS]
        for fn in fns:
            r = rel(os.path.join(dp, fn), cwd)
            if secret(r):
                out.append(r)
    return out


def search_filters(name, opts):
    """grep／rg 的排除與限定條件 → (excludes, exclude_dirs, includes)，都是 glob。"""
    exc, exd, inc = [], [], []
    it = iter(range(len(opts)))
    for i in it:
        o = opts[i]
        k, _, v = o.partition("=")
        if not v and k in ("--exclude", "--exclude-dir", "--include", "-g", "--glob", "--iglob") and i + 1 < len(opts):
            v = opts[i + 1]
            next(it, None)
        elif k.startswith("-g") and len(k) > 2 and not k.startswith("--"):
            k, v = "-g", k[2:]
        if not v:
            continue
        v = v.strip("'\"")
        if k == "--exclude":
            exc.append(v)
        elif k == "--exclude-dir":
            exd.append(v)
        elif k == "--include":
            inc.append(v)
        elif k in ("-g", "--glob", "--iglob"):
            (exc if v.startswith("!") else inc).append(v.lstrip("!"))
    return exc, exd, inc


def filtered_out(r, exc, exd, inc):
    n, parts = os.path.basename(r), r.split("/")[:-1]
    if any(fnmatch.fnmatch(n, g) or fnmatch.fnmatch(r, g) for g in exc):
        return True
    if any(fnmatch.fnmatch(p, g.rstrip("/")) for p in parts for g in exd):
        return True
    if inc and not any(fnmatch.fnmatch(n, g) or fnmatch.fnmatch(r, g) for g in inc):
        return True
    return False


def check_tokens(toks, cwd):
    for t in toks:
        for piece in [t] + re.split(r"[:=]", t)[1:]:
            if not piece or piece.startswith("-") and "=" not in t:
                continue
            for e in expand(piece, cwd):
                r = rel(e, cwd)
                if secret(r):
                    return r
    return None


def check_bash(cmd, cwd):
    for env, argv, _ in simple_commands(cmd):
        if not argv:
            continue
        name = argv[0]
        redir, words, i = [], [], 1
        while i < len(argv):
            a = argv[i]
            if a in ("<", ">", ">>", "<<<", ">|", "&>", "<>") or re.fullmatch(r"[0-9]*[<>]+&?", a):
                if i + 1 < len(argv):
                    redir.append(argv[i + 1])
                i += 2
                continue
            words.append(a)
            i += 1
        r = check_tokens(redir, cwd)
        if r:
            return r
        if name in NO_READ or name in NO_ARGS:
            continue
        if name == "git":
            _, sub, args = parse_git(argv)
            words = [w for w in words if w not in (sub,)]
            if sub in ("check-ignore", "ls-files", "status", "rm", "mv"):
                continue  # 這些不會印出檔案內容
        if name in SEARCH:
            opts, pos, k = [], [], 0
            while k < len(words):
                w = words[k]
                if w.startswith("-"):
                    opts.append(w)
                    if w in ("--exclude", "--exclude-dir", "--include", "-g", "--glob", "--iglob", "-e", "-f", "-t", "-T", "--type") and k + 1 < len(words):
                        opts.append(words[k + 1])
                        k += 1
                else:
                    pos.append(w)
                k += 1
            has_pattern_opt = any(o in ("-e", "-f") or o.startswith("--regexp") or o.startswith("--file") for o in opts)
            paths = pos if has_pattern_opt else pos[1:]
            r = check_tokens(paths, cwd)
            if r:
                return r
            recursive = name in ("rg", "ag", "ack") or any(o in ("-r", "-R", "--recursive", "--dereference-recursive") or (o.startswith("-") and not o.startswith("--") and ("r" in o or "R" in o)) for o in opts)
            # rg／ag 預設跳過隱藏檔與 .gitignore 裡的檔；這些選項會讓它看得到
            sees_hidden = name not in ("rg", "ag") or any(
                o in ("--hidden", "-.", "--unrestricted", "--skip-vcs-ignores", "-U") or o.startswith("--no-ignore")
                or re.fullmatch(r"-[a-zA-Z]*u[a-zA-Z]*", o) for o in opts)
            if recursive and sees_hidden:
                exc, exd, inc = search_filters(name, opts)
                for d in (paths or ["."]):
                    left = [r for r in dir_secrets(d, cwd) if not filtered_out(r, exc, exd, inc)]
                    if left:
                        return f"{left[0]}（遞迴搜尋 {d} 會掃進這個檔；改用 rg（預設跳過隱藏檔），或用 --include 限定檔案類型）"
            continue
        if name in INTERP:
            code = " ".join(words)
            for pat in PATS:
                is_dir = pat.endswith("/**")
                lit = pat.replace("**", "").rstrip("*").rstrip("/").rstrip(".")
                tail = r"/" if is_dir else r"(?![A-Za-z0-9_])"  # credentials/** 要寫出 credentials/ 才算（from x import credentials 不算）
                if lit and len(lit) >= 3 and re.search(r"(?<![A-Za-z0-9_])" + re.escape(f(lit)) + tail, f(code)):
                    return f"{pat}（程式碼裡寫出了秘密檔的名稱）"
        r = check_tokens(words, cwd)
        if r:
            return r
    return None


def main():
    try:
        d = json.load(sys.stdin)
    except Exception:
        return
    ti = d.get("tool_input") or {}
    cwd = d.get("cwd") or os.getcwd()
    cands = [ti[k] for k in ("file_path", "notebook_path") if isinstance(ti.get(k), str)]
    tool = d.get("tool_name") or ""
    if tool in ("Grep", "Glob"):
        base = ti.get("path") if isinstance(ti.get("path"), str) else cwd
        cands.append(base)
        if tool == "Glob" and isinstance(ti.get("pattern"), str):
            r = rel(os.path.join(base, ti["pattern"]), cwd)  # 只列檔名：pattern 本身就是秘密檔才擋，不展開
            if secret(r):
                print(r)
                return
        if tool == "Grep" and isinstance(ti.get("glob"), str):
            cands.append(os.path.join(base, ti["glob"]))
    cmd = ti.get("command") if isinstance(ti.get("command"), str) else ""
    if "*** Begin Patch" in cmd:
        cands += re.findall(r"^[ \t]*\*\*\*[ \t]+(?:(?:Add|Update|Delete)[ \t]+File|Move[ \t]+to):[ \t]*(.+?)[ \t]*$", cmd, re.M)
        cmd = ""
    for c in cands:
        for e in expand(c, cwd):
            r = rel(e, cwd)
            if secret(r):
                print(r)
                return
    if cmd:
        r = check_bash(cmd, cwd)
        if r:
            print(r)


if __name__ == "__main__":
    main()
