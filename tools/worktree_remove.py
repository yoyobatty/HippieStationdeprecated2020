"""Remove git worktrees safely, junctions and all.

Usage:
    python tools/worktree_remove.py                      # dry run: every worktree and what would happen to it
    python tools/worktree_remove.py PATH [PATH...]       # dry run for these worktrees only
    python tools/worktree_remove.py --merged             # dry run for every clean worktree merged into fast-atmos
    python tools/worktree_remove.py --merged --yes       # remove them
    python tools/worktree_remove.py PATH --yes           # remove this one

Options:
    --base BRANCH   the branch "merged" is measured against (default fast-atmos)
    --keep-branch   never delete the branch, even a merged one
    --yes           act; without it nothing is touched

A worktree is removed only when all of these hold:
  * git lists it as a worktree of this repo, it is not the main checkout, and it is not locked;
  * `git status --porcelain` in it is empty (ignored files are fine, untracked or modified ones are not);
  * its HEAD is on a branch (the branch stays, so no commit is lost), or a detached HEAD that is already
    in --base.

Worktrees and test roots here hold junctions into the main checkout or the BYOND folder. A recursive delete that
follows one wipes the target, so every junction and symlink inside the worktree is found first without being
followed and unlinked on its own (os.rmdir on a junction removes the link, never what it points to). Then
`git worktree remove PATH` runs, without --force, so git itself refuses anything dirty. A branch is deleted with
`git branch -d` only (git refuses one that isn't merged) and only when it is merged into --base.

The main checkout, locked worktrees and anything outside `git worktree list` are never touched. Run it from
anywhere inside the repo.
"""

import argparse
import os
import stat
import subprocess
import sys


def git(*args, cwd=None, check=True):
    r = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if check and r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {r.stderr.strip()}")
    return r


def norm(p):
    return os.path.normcase(os.path.normpath(os.path.abspath(p)))


def list_worktrees(repo):
    out = git("worktree", "list", "--porcelain", cwd=repo).stdout
    trees, cur = [], {}
    for line in out.splitlines() + [""]:
        if not line:
            if cur:
                trees.append(cur)
            cur = {}
            continue
        key, _, val = line.partition(" ")
        cur[key] = val if val else True
    for i, t in enumerate(trees):
        t["main"] = i == 0
    return trees


def is_link(entry):
    """True for a junction or symlink, without following it."""
    try:
        if entry.is_symlink():
            return True
        if hasattr(entry, "is_junction") and entry.is_junction():
            return True
        st = entry.stat(follow_symlinks=False)
        return bool(getattr(st, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT)
    except OSError:
        return False


def find_links(root):
    """Every junction or symlink under root, never descending into one."""
    links, stack = [], [root]
    while stack:
        d = stack.pop()
        try:
            with os.scandir(d) as it:
                for e in it:
                    if is_link(e):
                        links.append(e.path)
                    elif e.is_dir(follow_symlinks=False):
                        if e.name == ".git" and d == root:
                            continue
                        stack.append(e.path)
        except OSError:
            pass
    return links


def unlink_link(path):
    st = os.lstat(path)
    attrs = getattr(st, "st_file_attributes", 0)
    if stat.S_ISDIR(st.st_mode) or attrs & stat.FILE_ATTRIBUTE_DIRECTORY:
        os.rmdir(path)  # removes the junction/dir symlink itself, not its target
    else:
        os.unlink(path)


def assess(repo, t, base):
    path = t["worktree"]
    branch = t.get("branch", "")
    short = branch.replace("refs/heads/", "") if branch else ""
    head = t.get("HEAD", "")
    info = {"path": path, "branch": short, "head": head[:8], "ok": False, "why": "", "branch_merged": False}
    if t["main"]:
        info["why"] = "main checkout"
        return info
    if "locked" in t:
        info["why"] = "locked"
        return info
    if "prunable" in t or not os.path.isdir(path):
        info["why"] = "missing on disk (git worktree prune clears it)"
        return info
    st = git("status", "--porcelain", cwd=path, check=False)
    if st.returncode != 0:
        info["why"] = "git status failed: " + st.stderr.strip()[:80]
        return info
    dirty = [l for l in st.stdout.splitlines() if l.strip()]
    if dirty:
        info["why"] = f"not clean ({len(dirty)}): " + "; ".join(l[3:] for l in dirty[:4]) + (" ..." if len(dirty) > 4 else "")
        return info
    merged = git("merge-base", "--is-ancestor", head, base, cwd=repo, check=False).returncode == 0
    info["branch_merged"] = bool(short) and merged
    if not short and not merged:
        info["why"] = f"detached HEAD {head[:8]} is not in {base}"
        return info
    info["ok"] = True
    info["why"] = "clean, " + ("merged" if merged else f"branch {short} kept (not merged)")
    return info


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("paths", nargs="*")
    ap.add_argument("--merged", action="store_true", help="every clean worktree whose HEAD is in --base")
    ap.add_argument("--base", default="fast-atmos")
    ap.add_argument("--keep-branch", action="store_true")
    ap.add_argument("--yes", action="store_true")
    a = ap.parse_args()

    repo = git("rev-parse", "--show-toplevel").stdout.strip()
    common = git("rev-parse", "--git-common-dir", cwd=repo).stdout.strip()
    repo = os.path.dirname(os.path.abspath(os.path.join(repo, common))) if not os.path.isabs(common) else os.path.dirname(common)
    trees = list_worktrees(repo)
    by_path = {norm(t["worktree"]): t for t in trees}

    if a.paths:
        chosen = []
        for p in a.paths:
            t = by_path.get(norm(p))
            if not t:
                print(f"SKIP {p}: not a worktree of this repo")
                continue
            chosen.append(t)
    else:
        chosen = trees

    plan = []
    for t in chosen:
        info = assess(repo, t, a.base)
        if a.merged and not a.paths and info["ok"] and not (info["branch_merged"] or not info["branch"]):
            info["ok"], info["why"] = False, "clean, branch not merged (name it to remove the worktree)"
        plan.append(info)

    for i in plan:
        tag = "REMOVE" if i["ok"] else "keep  "
        print(f"{tag} {i['path']}  [{i['branch'] or 'detached ' + i['head']}]  {i['why']}")

    todo = [i for i in plan if i["ok"]]
    if not a.yes:
        print(f"\ndry run: {len(todo)} would be removed. Add --yes to act.")
        return 0

    failed = 0
    for i in todo:
        links = find_links(i["path"])
        for l in links:
            unlink_link(l)
        r = git("worktree", "remove", i["path"], cwd=repo, check=False)
        if r.returncode != 0:
            failed += 1
            print(f"FAILED {i['path']}: {r.stderr.strip()} (unlinked {len(links)} junctions first)")
            continue
        msg = f"removed {i['path']} ({len(links)} junctions unlinked)"
        if i["branch"] and i["branch_merged"] and not a.keep_branch:
            b = git("branch", "-d", i["branch"], cwd=repo, check=False)
            msg += f", branch {i['branch']} " + ("deleted" if b.returncode == 0 else "kept: " + b.stderr.strip()[:80])
        print(msg)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
