#!/usr/bin/env python3
"""How far the bots walk to each goal: the distance to its target when the goal starts, per goal type.

The Turing judge's top walking tell is move_len_mean: a bot's moves run 4.25 s on the median, the player's 2.5 s. A goal whose
targets are far off on the station is a long walk every time. This gives, for each goal type, how many were started and the
straight-line distance to the target (target_dist in the telemetry's goal_start events): median, 75th and 90th percentile,
and the share over 30 tiles. Goals with no target on the map (target_dist -1, a bot or a plan) are left out.

  python tools/bot_gym/goal_hops.py data/logs/shift_batch/<batch>              every run in the batch
  python tools/bot_gym/goal_hops.py <batch or run dir> <another>                side by side, the first's goals
     --goal REGEX   only goal types matching it      --job NAME   only bots of that job      --min N   goals started N+ times (20)
     --top N        rows (default 30, most started first)

Reads bot_telemetry.jsonl(.zst) through logread.py.
"""
import argparse
import collections
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402


def runs_of(path):
    """A run dir, or every run* dir of a batch"""
    if logread.find(path, "telemetry"):
        return [path]
    return sorted(p for p in glob.glob(os.path.join(path, "run*")) if logread.find(p, "telemetry"))


def hops(path, goal_re, job):
    """goal type -> list of target distances, over every run under `path`"""
    out = collections.defaultdict(list)
    for run in runs_of(path):
        jobs = {}
        for line in logread.lines(logread.find(run, "telemetry")):
            if '"k":"e"' not in line:
                continue
            brace = line.find("{")
            try:
                e = json.loads(line[brace:])
            except ValueError:
                continue
            if e.get("ev") == "spawn":
                jobs[e.get("b")] = e.get("job")
                continue
            if e.get("ev") != "goal_start":
                continue
            d = e.get("target_dist")
            goal = e.get("goal") or "?"
            if not isinstance(d, (int, float)) or d < 0 or (goal_re and not goal_re.search(goal)) or (job and jobs.get(e.get("b")) != job):
                continue
            out[goal].append(d)
    return out


def pct(xs, p):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(p * len(xs)))]


def row(xs):
    if not xs:
        return "%5s %4s %4s %4s %5s" % ("-", "", "", "", "")
    far = sum(1 for x in xs if x > 30) / len(xs)
    return "%5d %4d %4d %4d %4.0f%%" % (len(xs), pct(xs, 0.5), pct(xs, 0.75), pct(xs, 0.9), far * 100)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dirs", nargs="+")
    ap.add_argument("--goal")
    ap.add_argument("--job")
    ap.add_argument("--min", type=int, default=20)
    ap.add_argument("--top", type=int, default=30)
    a = ap.parse_args(argv)
    goal_re = re.compile(a.goal) if a.goal else None
    sets = [hops(d, goal_re, a.job) for d in a.dirs]
    head = "  ".join("%5s %4s %4s %4s %5s" % ("n", "med", "p75", "p90", ">30") for _ in sets)
    print("Distance to the target at goal start, tiles (straight line)")
    for i, d in enumerate(a.dirs):
        print("  #%d = %s" % (i + 1, d))
    print("%-36s %s" % ("goal", head))
    goals = sorted((g for g, xs in sets[0].items() if len(xs) >= a.min), key=lambda g: -len(sets[0][g]))
    for g in goals[:a.top]:
        print("%-36s %s" % (g[:36], "  ".join(row(s.get(g, [])) for s in sets)))


if __name__ == "__main__":
    main(sys.argv[1:])
