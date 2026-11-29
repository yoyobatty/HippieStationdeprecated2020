#!/usr/bin/env python3
"""Build tgui-next in a git worktree that has no node_modules, using another checkout's installed packages, without downloading.

A worktree has no tgui-next/node_modules, and `yarn install` would download them. This borrows another checkout's (the main one, by
default) instead. It makes a shadow tgui-next/node_modules here: a junction to each package installed there, except the workspace
packages (tgui, common, tgui-dev-server, ...), which point at this worktree's own tgui-next/packages, so the build is this
worktree's source. Then it runs `yarn run build` (eslint, then webpack into packages/tgui/public/tgui.bundle.js and .css) and
takes the junctions down again, link by link, never touching what they point at. Leaving them up would let a `yarn install` here
write into the other checkout's node_modules. The lockfiles have to match; it checks.

  python tools/tgui_worktree_build.py [--from <checkout>]     (default: the main checkout, the repo's first worktree)

An unchanged tree builds a bundle byte-identical to the committed one (checked 2026-11-29), so a diff in tgui.bundle.js is your change.

WARNING: while the junctions are up (during a build, or after one that was killed before it could take them down), never run
`git worktree remove --force` on this worktree or `rm -rf` its tgui-next: both delete through junctions into the other checkout.
That wiped the main tree's tgui source on 2026-11-08. If a build was killed, take them down first: `python -c "import
tools.tgui_worktree_build as t; t.remove('tgui-next')"` from the worktree root, or delete each junction on its own. The other
way, which the project's notes prefer, is `yarn install --frozen-lockfile` in the worktree (quick from the yarn cache). Its
workspace links then point only at this worktree's own packages.
"""
import _winapi
import argparse
import os
import subprocess
import sys

WORKSPACE = ('tgui', 'common', 'tgui-designer', 'tgui-dev-server', 'tgui-bench')
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))


def main_checkout():
    out = subprocess.run(['git', 'worktree', 'list', '--porcelain'], cwd=ROOT, capture_output=True, text=True).stdout
    for line in out.splitlines():
        if line.startswith('worktree '):
            return line[len('worktree '):].strip()
    return None


def make(dst_root, src_root):
    dst = os.path.join(dst_root, 'node_modules')
    src = os.path.join(src_root, 'node_modules')
    os.makedirs(dst)
    for name in os.listdir(src):
        if name in WORKSPACE:
            target = os.path.join(dst_root, 'packages', name)
            if not os.path.isdir(target):
                continue
        else:
            target = os.path.join(src, name)
        _winapi.CreateJunction(os.path.abspath(target), os.path.join(dst, name))


def remove(dst_root):
    dst = os.path.join(dst_root, 'node_modules')
    if not os.path.isdir(dst):
        return
    for name in os.listdir(dst):
        os.rmdir(os.path.join(dst, name))  # a junction: the link goes, what it points at stays
    os.rmdir(dst)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--from', dest='source')
    a = ap.parse_args(argv)
    source = a.source or main_checkout()
    here = os.path.join(ROOT, 'tgui-next')
    there = os.path.join(source, 'tgui-next')
    if os.path.abspath(here) == os.path.abspath(there):
        raise SystemExit('this is the checkout with the packages: run tgui-next/bin/tgui-build.bat here instead')
    if not os.path.isdir(os.path.join(there, 'node_modules')):
        raise SystemExit('no node_modules in %s' % there)
    if os.path.exists(os.path.join(here, 'node_modules')):
        raise SystemExit('%s already has a node_modules: build there with yarn run build' % here)
    def lock(d):
        return open(os.path.join(d, 'yarn.lock'), 'rb').read().replace(b'\r', b'')  # line endings differ between checkouts
    if lock(here) != lock(there):
        raise SystemExit('yarn.lock differs from %s: its packages may not fit this source' % there)
    make(here, there)
    try:
        env = dict(os.environ, NODE_OPTIONS='--openssl-legacy-provider')
        r = subprocess.run('yarn run build', cwd=here, shell=True, env=env)
    finally:
        remove(here)
    return r.returncode


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
