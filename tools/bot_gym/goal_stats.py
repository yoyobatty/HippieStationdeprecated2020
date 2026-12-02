#!/usr/bin/env python3
"""How long goals take and how they end: per goal type, how many were started, the game seconds they lasted (median, 90th percentile, longest,
total) and how they ended (success, gave_up, dropped), plus the longest ones one by one.

For finding a goal that stands about (a door held for 45 seconds with nobody coming: bm5_ev1 had 167 of 366 holds at the 45-second limit), one
that mostly fails (35 of 63 limb prints gave up), or a bot doing one thing over and over (a tider arming up eleven times in a shift). The
pacing and idle scanners say a bot stood still; this says which goal it was in and whether it got anywhere.

Usage: python tools/bot_gym/goal_stats.py <run or batch dir>... [--goal REGEX] [--long SECS] [--hist] [--top N]
  --goal REGEX   only goal types matching it (the telemetry's names: "hold_door", "tide/smash", "answer_call"). Default: all.
  --long SECS    also list every goal that lasted SECS game seconds or more: run, bot, goal, wall-clock start, target, how it ended, where.
  --hist         for the first goal type matched, a histogram of its durations in 5-second steps.
  --top N        rows in the per-goal table (default 40, most started first), and in the "most often by one bot" list (default 8).

Reads each run's bot_telemetry (goal_start and goal_end events, "t" is game deciseconds, so timewarp doesn't stretch it). A goal that never
ended before the run did is left out. Telemetry written before the "b" (bot name) field was added can't be paired and is skipped.
"""
import collections
import json
import os
import re
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402


def runs_in(path):
    path = path.rstrip("/\\")
    if logread.find(path, "telemetry"):
        return [path]
    out = []
    for d in sorted(os.listdir(path)):
        p = os.path.join(path, d)
        if os.path.isdir(p) and logread.find(p, "telemetry"):
            out.append(p)
    return out


def goal_events(run, pattern):
    """Yields (bot, goal, start event, end event) for each goal that began and ended in the run."""
    starts = {}
    for line in logread.lines(logread.find(run, "telemetry")):
        if '"k":"e"' not in line:
            continue
        try:
            e = json.loads(line[line.index("{"):])
        except ValueError:
            continue
        goal = e.get("goal")
        bot = e.get("b")
        if not goal or not bot or (pattern and not pattern.search(goal)):
            continue
        if e.get("ev") == "goal_start":
            starts[(bot, goal)] = (e, line[1:24])
        elif e.get("ev") == "goal_end":
            began = starts.pop((bot, goal), None)
            if began and e.get("t") is not None and began[0].get("t") is not None:
                yield bot, goal, began, e


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return
    pattern = None
    long_secs = None
    hist = False
    top = 40
    paths = []
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--goal":
            pattern = re.compile(args[i + 1])
            i += 2
        elif a == "--long":
            long_secs = float(args[i + 1])
            i += 2
        elif a == "--top":
            top = int(args[i + 1])
            i += 2
        elif a == "--hist":
            hist = True
            i += 1
        else:
            paths.append(a)
            i += 1
    durations = collections.defaultdict(list)
    results = collections.defaultdict(collections.Counter)
    by_bot = collections.Counter()
    long_rows = []
    for path in paths:
        for run in runs_in(path):
            name = os.path.basename(run.rstrip("/\\"))
            for bot, goal, began, ended in goal_events(run, pattern):
                secs = (ended["t"] - began[0]["t"]) / 10.0
                durations[goal].append(secs)
                results[goal][ended.get("result")] += 1
                by_bot[(name, bot, goal)] += 1
                if long_secs is not None and secs >= long_secs:
                    long_rows.append((name, bot, goal, began[1], began[0].get("target"), ended.get("result"), secs, ended.get("x"), ended.get("y"), secs))
    if not durations:
        print("no goals matched")
        return
    print("%-34s %6s %8s %8s %8s %9s   %s" % ("goal", "n", "median s", "p90 s", "max s", "total s", "ended"))
    for goal in sorted(durations, key=lambda g: -len(durations[g]))[:top]:
        d = sorted(durations[goal])
        ends = ", ".join("%s %d" % (k, v) for k, v in results[goal].most_common())
        print("%-34s %6d %8.1f %8.1f %8.1f %9.0f   %s" % (goal, len(d), statistics.median(d), d[int(len(d) * 0.9)], d[-1], sum(d), ends))
    print("\nmost often by one bot in one run:")
    for (run, bot, goal), n in by_bot.most_common(min(top, 8)):
        print("  %3d x %-28s %-20s %s" % (n, goal, bot, run))
    if hist:
        goal = sorted(durations, key=lambda g: -len(durations[g]))[0]
        h = collections.Counter(int(x // 5) * 5 for x in durations[goal])
        print("\n%s, game seconds:" % goal)
        for k in sorted(h):
            print("  %4d-%-4d %d" % (k, k + 5, h[k]))
    if long_rows:
        print("\ngoals of %g s or more:" % long_secs)
        for run, bot, goal, started, target, result, secs, x, y, _ in sorted(long_rows, key=lambda r: -r[6]):
            print("  %s %-20s %-24s %s %5.0f s  target=%s  %s at (%s,%s)" % (run, bot, goal, started, secs, target, result, x, y))


if __name__ == "__main__":
    main()
