"""Where the bots' robotic tells come from: each tell by the goal and step it happened in.

The telemetry counts tells (instant_swap, pickup_burst, instant_click, remote_pickup, ...) per bot and the gym prints the totals per
scenario, but not where they came from. Since 2026-11-28 bot_telemetry.dm telemetry_flag() also writes a trace line,
"tell: <flag> in <goal type> at <step type>", and this counts those.

  python tools/bot_gym/tell_sources.py                              the last gym run's transcripts (data/bot_gym/transcripts/)
  python tools/bot_gym/tell_sources.py data/bot_gym_before/transcripts   a gym A/B's before
  python tools/bot_gym/tell_sources.py data/logs/shift_batch/<name>/run1 ...   shifts (their bot_trace), several at once
     --flag instant_swap   only that tell        --top N   rows per tell (default 12)

Reads .zst traces through logread.py. Prints, for each tell, its count and the goal/step pairs it came from, most first, and for gym
transcripts the scenarios with most of it.
"""
import argparse
import collections
import glob
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

LINE = re.compile(r"tell: (\S+) in (\S+(?: goal)?) at (\S+(?: step)?)")


def short(path):
    for prefix in ("/datum/bot_goal/", "/datum/bot_step/"):
        if path.startswith(prefix):
            return path[len(prefix):]
    return path


def lines_of(target):
    """(source name, line) for each line of a transcript file, a directory of them, or a shift round directory."""
    if os.path.isfile(target):
        with open(target, encoding="utf-8", errors="replace") as f:
            for line in f:
                yield os.path.basename(target), line
        return
    import logread  # tools/bot_gym/logread.py: plain or .zst
    trace = logread.find(target, "trace")
    if trace:
        for line in logread.lines(trace):
            yield os.path.basename(target.rstrip("/\\")), line
        return
    logs = sorted(glob.glob(os.path.join(target, "*.log")))
    for path in logs:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                yield os.path.basename(path), line


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("targets", nargs="*", default=["data/bot_gym/transcripts"])
    ap.add_argument("--flag")
    ap.add_argument("--top", type=int, default=12)
    args = ap.parse_args()
    by_flag = collections.Counter()
    by_source = collections.defaultdict(collections.Counter)
    by_file = collections.defaultdict(collections.Counter)
    for target in args.targets:
        for name, line in lines_of(target):
            m = LINE.search(line)
            if not m:
                continue
            flag, goal, step = m.group(1), short(m.group(2)), short(m.group(3))
            if args.flag and flag != args.flag:
                continue
            by_flag[flag] += 1
            by_source[flag][(goal, step)] += 1
            by_file[flag][name] += 1
    if not by_flag:
        print("no tell lines (a build from before 2026-11-28 doesn't write them, and the gym's transcripts need verbose lines)")
        return 1
    for flag, n in by_flag.most_common():
        print(f"{flag}: {n}")
        for (goal, step), c in by_source[flag].most_common(args.top):
            print(f"   {c:5d}  {goal}  at  {step}")
        files = by_file[flag]
        if len(files) > 1:
            print("   most in: " + ", ".join(f"{name[:60]} {c}" for name, c in files.most_common(4)))
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
