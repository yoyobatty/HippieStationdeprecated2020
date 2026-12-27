"""Does rmd (the Rapid Mapping Device map editor) load our codebase, and if not, which include breaks it.

rmd ships no command-line compiler in its release, and its load errors show only in its window (not in
%LOCALAPPDATA%/rmd/latest.log). This tool starts rmd minimised on a .dme, takes a picture of its window with devkit's
lookkit, and reads the welcome page: a red "N error(s)" line means the load failed.

    python tools/mapforge/rmd/rmd_load_check.py                       # hippiestation.dme: loads or not
    python tools/mapforge/rmd/rmd_load_check.py --bisect              # find the first include that makes it fail
    python tools/mapforge/rmd/rmd_load_check.py --without "skin.dmf"  # the dme minus include lines holding this text
    python tools/mapforge/rmd/rmd_load_check.py --map <x.dmm> --wait 60 # open a map, picture it, print the bake faults

--map is the profile check (hippiestation/code/demir_profile.dm): rmd writes each new bake fault (DM runtime with its
stack) to %LOCALAPPDATA%/rmd/latest.log once, so after the wait the [WARN]/[ERROR] lines are what the profile got
wrong. Pass a wait long enough for the whole bake (a station takes about a minute).

Bisect writes a cut copy of the dme next to the real one (zz_rmdcheck.dme, removed at the end: includes are relative
to the dme's folder), keeping the first N include lines, and halves N. A cut list can fail for its own reasons
(a later file defines what an earlier one uses), so the answer is checked by loading the dme without that one line.
Pictures go to data/mapforge/rmd/. RMD_EXE overrides where rmd is.
"""
import argparse
import os
import subprocess
import sys
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
EXE = os.environ.get("RMD_EXE", os.path.expanduser("~/tools/rmd/rmd-1.13.0-x86_64-pc-windows-msvc.exe"))
DK = os.path.expanduser("~/devkit/dk.py")
OUT = os.path.join(ROOT, "data", "mapforge", "rmd")
CUT = os.path.join(ROOT, "zz_rmdcheck.dme")


LOG = os.path.join(os.environ.get("LOCALAPPDATA", ""), "rmd", "latest.log")


def shot(dme, name, wait=8.0, dmm=None):
    """Start rmd on dme (and dmm), picture its window after `wait` s, stop it. Returns the picture's path."""
    os.makedirs(OUT, exist_ok=True)
    png = os.path.join(OUT, name + ".png")
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 7  # SW_SHOWMINNOACTIVE: never takes focus from the user
    p = subprocess.Popen([EXE, dme] + ([dmm] if dmm else []), cwd=os.path.dirname(dme), startupinfo=si,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        time.sleep(wait)
        for attempt in range(5):  # the window can still be on its way
            r = subprocess.run([sys.executable, DK, "lookkit", "capture", str(p.pid), png],
                               stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
            if r.returncode == 0:
                break
            if p.poll() is not None:
                raise RuntimeError("rmd exited (code %s) before its window could be pictured" % p.returncode)
            time.sleep(2)
        else:
            raise RuntimeError("no picture of rmd's window: " + r.stderr.strip().splitlines()[-1])
    finally:
        p.kill()
        p.wait()
    return png


def failed(png):
    """True when the welcome page shows the red error line (pixels near (361..460, 203..220) at 100% scale)."""
    from PIL import Image
    im = Image.open(png).convert("RGB")
    w, h = im.size
    red = 0
    for y in range(int(h * 0.22), int(h * 0.33)):
        for x in range(int(w * 0.25), int(w * 0.45)):
            r, g, b = im.getpixel((x, y))
            if r > 180 and g < 120 and b < 120:
                red += 1
    return red > 20


def write_cut(lines, keep):
    """The dme with only the include lines whose index is in keep (all other lines kept)."""
    out, n = [], 0
    for ln in lines:
        if ln.lstrip().startswith("#include"):
            if n in keep:
                out.append(ln)
            n += 1
        else:
            out.append(ln)
    with open(CUT, "w", newline="") as f:
        f.write("".join(out))


def check(lines, keep, name, wait=8.0):
    write_cut(lines, keep)
    png = shot(CUT, name, wait)
    bad = failed(png)
    print("  %-28s %5d includes: %s" % (name, len(keep), "FAILS" if bad else "loads"))
    return bad


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--dme", default=os.path.join(ROOT, "hippiestation.dme"))
    ap.add_argument("--bisect", action="store_true")
    ap.add_argument("--without", help="drop include lines holding this text")
    ap.add_argument("--wait", type=float, default=8.0)
    ap.add_argument("--map", help="open this map too and print the bake faults from rmd's log")
    args = ap.parse_args(argv)
    lines = open(args.dme, newline="").readlines()
    incs = [ln for ln in lines if ln.lstrip().startswith("#include")]
    try:
        if args.map:
            png = shot(args.dme, "map_" + os.path.splitext(os.path.basename(args.map))[0], args.wait,
                       os.path.abspath(args.map))
            faults = [ln.rstrip() for ln in open(LOG, encoding="utf-8", errors="replace")
                      if not ln.startswith("[INFO]")]
            print("picture: %s" % png)
            print("%d log lines of faults" % len(faults))
            print("\n".join(faults))
            return 1 if faults else 0
        if args.without:
            keep = {i for i, ln in enumerate(incs) if args.without not in ln}
            return check(lines, keep, "without", args.wait)
        if not args.bisect:
            bad = failed(shot(args.dme, "full", args.wait))
            print("%s: %s" % (args.dme, "FAILS to load" if bad else "loads"))
            return 1 if bad else 0
        lo, hi = 0, len(incs)  # first lo includes load, first hi fail
        if not check(lines, set(range(hi)), "all", args.wait):
            print("loads with every include: nothing to find")
            return 0
        while hi - lo > 1:
            mid = (lo + hi) // 2
            if check(lines, set(range(mid)), "first_%d" % mid, args.wait):
                hi = mid
            else:
                lo = mid
        culprit = incs[hi - 1].strip()
        print("first failing include: #%d %s" % (hi, culprit))
        alone = check(lines, set(range(len(incs))) - {hi - 1}, "all_but_culprit", args.wait)
        print("without it the full dme %s" % ("still FAILS (more than one cause)" if alone else "loads"))
        return 1
    finally:
        if os.path.exists(CUT):
            os.remove(CUT)


if __name__ == "__main__":
    sys.exit(main())
