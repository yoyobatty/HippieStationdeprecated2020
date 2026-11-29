#!/usr/bin/env python3
"""How long holes in the hull stayed open in a batch of Bot Shifts: opened, shut, the time each took, and what was never shut.

Usage: python tools/bot_gym/repair_report.py <run dir | batch dir>... [--list]

Reads each run's game.log (zstd or plain, via logread) for the lines goals/repair_hull.dm writes since 2026-11-29:
  BREACH: opened at <area> (x,y,z)
  BREACH: shut after <N> s at <area> (x,y,z) (<what it became>)
Times are game seconds (world.time). A hole that opens again counts again. --list prints every hole with its area and time.
Reports holes opened, shut, the median and worst time to shut, how many were still open when the shift ended, and the areas that
had the most.
"""
import collections
import glob
import os
import re
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402

OPENED = re.compile(r"GAME: BREACH: opened at (.+?) \((\d+), ?(\d+), ?(\d+)\)")
SHUT = re.compile(r"GAME: BREACH: shut after (\d+) s at (.+?) \((\d+), ?(\d+), ?(\d+)\)")


def runs_of(paths):
    out = []
    for p in paths:
        if glob.glob(os.path.join(p, "game.log*")):
            out.append(p)
        else:
            out += sorted(glob.glob(os.path.join(p, "run*")), key=lambda r: int(re.sub(r"\D", "", os.path.basename(r)) or 0))
    return out


def main(argv):
    show = "--list" in argv
    paths = [a for a in argv if not a.startswith("--")]
    runs = runs_of(paths)
    if not runs:
        print(__doc__)
        return 2
    opened = shut = still_open = 0
    times = []
    areas = collections.Counter()
    open_areas = collections.Counter()
    for run in runs:
        path = logread.find(run, "game")
        if not path:
            continue
        open_now = {}
        for line in logread.lines(path):
            m = OPENED.search(line)
            if m:
                area, x, y, z = m.groups()
                open_now[(x, y, z)] = area
                opened += 1
                areas[area] += 1
                continue
            m = SHUT.search(line)
            if m:
                secs, area, x, y, z = m.groups()
                open_now.pop((x, y, z), None)
                shut += 1
                times.append(int(secs))
                if show:
                    print("%s %s shut after %s s" % (os.path.basename(run), area, secs))
        still_open += len(open_now)
        for area in open_now.values():
            open_areas[area] += 1
            if show:
                print("%s %s never shut" % (os.path.basename(run), area))
    print("%d runs: %d holes opened, %d shut, %d still open at the end" % (len(runs), opened, shut, still_open))
    if times:
        print("time to shut (game s): median %d, worst %d, under 2 min %d of %d" % (statistics.median(times), max(times), sum(1 for t in times if t < 120), len(times)))
    if areas:
        print("most holes: " + ", ".join("%s %d" % kv for kv in areas.most_common(8)))
    if open_areas:
        print("never shut: " + ", ".join("%s %d" % kv for kv in open_areas.most_common(8)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
