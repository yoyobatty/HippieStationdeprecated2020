#!/usr/bin/env python3
"""The bots' tallies (bot_tally(), bot_chaos.dm) summed over a batch of Bot Shifts, or two batches side by side.

Each shift's summary.txt has them on its "Chaos:" line ("...; 5 things smashed, 12 looted; conversations 31, patrols 23, ...").
This adds them up per batch and prints the total and the mean a shift.

Usage:
  python tools/bot_gym/tally_compare.py <batch>                      every tally, biggest first
  python tools/bot_gym/tally_compare.py <before> <after>             both side by side (a tally only one batch has shows 0 in the other)
  python tools/bot_gym/tally_compare.py <before> <after> --grep REGEX    only tallies whose name matches
  --top N  shows N rows (default 60)
A batch is a folder of runN/ folders (data/logs/shift_batch/<name>). Runs with no summary.txt are left out and counted.
"""
import argparse
import collections
import os
import re
import sys


def read_batch(path):
    """(tallies summed over the batch, shifts read, shifts with no summary)"""
    total = collections.Counter()
    read = missing = 0
    for name in sorted(os.listdir(path)):
        run = os.path.join(path, name)
        if not (name.startswith("run") and os.path.isdir(run)):
            continue
        summary = os.path.join(run, "summary.txt")
        if not os.path.isfile(summary):
            missing += 1
            continue
        read += 1
        for line in open(summary, encoding="utf-8", errors="replace"):
            if not line.startswith("Chaos: "):
                continue
            parts = line.rstrip("\n").split("; ", 2)
            if len(parts) < 3:
                break  # no tallies that shift
            for item in parts[2].split(", "):
                m = re.match(r"^(.*) (\d+)$", item.strip())
                if m:
                    total[m[1]] += int(m[2])
            break
    return total, read, missing


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("batches", nargs="+", help="one batch, or before and after")
    parser.add_argument("--grep", help="only tallies whose name matches this regex")
    parser.add_argument("--top", type=int, default=60)
    args = parser.parse_args()
    if len(args.batches) > 2:
        sys.exit("one batch, or two to compare")
    found = [read_batch(b) for b in args.batches]
    for b, (_, read, missing) in zip(args.batches, found):
        print("%s: %d shifts%s" % (b, read, ", %d with no summary" % missing if missing else ""))
    names = set()
    for total, _, _ in found:
        names |= set(total)
    if args.grep:
        names = {n for n in names if re.search(args.grep, n)}
    def size(n):
        return max(total[n] / max(1, read) for total, read, _ in found)
    rows = sorted(names, key=lambda n: -size(n))[:args.top]
    if len(found) == 1:
        total, read, _ = found[0]
        for n in rows:
            print("  %7d  %6.1f a shift  %s" % (total[n], total[n] / max(1, read), n))
        return
    (t0, r0, _), (t1, r1, _) = found
    print("  %16s %16s" % ("before (a shift)", "after (a shift)"))
    for n in rows:
        print("  %7d (%6.1f) %7d (%6.1f)  %s" % (t0[n], t0[n] / max(1, r0), t1[n], t1[n] / max(1, r1), n))


if __name__ == "__main__":
    main()
