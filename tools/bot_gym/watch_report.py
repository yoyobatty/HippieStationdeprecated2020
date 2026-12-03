"""Bot Watch flags over a batch: bots who probably should have been doing something (hippiestation/code/modules/bots_ai/bot_watch.dm).

The game flags, live, a situation that calls for a bot to act while none does, once it has lasted its rule's threshold: hurt_untreated,
bad_air_no_tank, stuck_walk, idle_worker, shut_in, cuffed_left, crit_untreated, call_unanswered. Each flag is a "BOT WATCH: <rule>
start: ..." line in game.log and an "end: ... after N s" line when it clears. This pairs them up per run and adds them over the batch.

Usage: python tools/bot_gym/watch_report.py [--rule NAME] [--top N] <run or batch dir>... [--against <run or batch dir>...]
  python tools/bot_gym/watch_report.py data/logs/shift_batch/watch1
  python tools/bot_gym/watch_report.py --rule crit_untreated --top 20 data/logs/shift_batch/watch1
  python tools/bot_gym/watch_report.py data/logs/shift_batch/after --against data/logs/shift_batch/before
Output: per rule, the flags, the shifts they were in, the seconds flagged (from when each was raised: the threshold's wait isn't in it;
one still up at the end counts till the shift's last telemetry sample, marked "+") and how many were still up when the shift ended; then the longest --top (default 5) of each, with the run, the wall time (for
logread --from and death_story --at), who, where and what, and how it ended.
"""
import argparse
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402

START = re.compile(r"^\[[^ ]+ ([0-9:.]+)\] GAME: BOT WATCH: (\w+) start: (?:#(\d+) )?(.*?) at (\([0-9,]+\) \(.*?\)|nowhere) - (.*?)(?: \[t=(\d+)\])?$")
# "after N s flagged (M s in all)" since 2026-12-03 03:00; before that "after M s", counted from the first match
END = re.compile(r"^\[[^ ]+ ([0-9:.]+)\] GAME: BOT WATCH: (\w+) end: (?:#(\d+) )?(.*?) after (\d+) s(?: flagged \((\d+) s in all\))? - (.*)$")


def end_time(run):
    """The shift's last game second, from its last telemetry sample: an open flag ran till then."""
    path = logread.find(run, "telemetry")
    last = None
    if path:
        for line in logread.lines(path):
            i = line.find('"t":')
            if i >= 0:
                j = line.find(",", i)
                try:
                    last = float(line[i + 4:j if j > 0 else None].rstrip("}"))
                except ValueError:
                    pass
    return last / 10 if last else None


def runs_of(paths):
    out = []
    for p in paths:
        p = p.rstrip("/\\")
        if logread.find(p, "game"):
            out.append(p)
            continue
        for name in sorted(os.listdir(p)) if os.path.isdir(p) else []:
            sub = os.path.join(p, name)
            if os.path.isdir(sub) and logread.find(sub, "game"):
                out.append(sub)
    return out


def scan(run):
    """The run's flags: list of dicts (rule, who, where, detail, start wall time, seconds or None, how it ended)."""
    path = logread.find(run, "game")
    flags = []
    open_flags = {}
    for line in logread.lines(path):
        if "BOT WATCH:" not in line:
            continue
        m = START.match(line)
        if m:
            f = {"run": run, "wall": m.group(1), "rule": m.group(2), "who": m.group(4), "where": m.group(5), "detail": m.group(6),
                 "t": int(m.group(7)) if m.group(7) else None, "secs": None, "end": "still flagged at the end"}
            flags.append(f)
            # By its number since 2026-12-03 03:00 (two "Unknown"s at once got their ends crossed); by rule and name before that
            open_flags[m.group(3) or (m.group(2), m.group(4))] = f
            continue
        m = END.match(line)
        if m:
            f = open_flags.pop(m.group(3) or (m.group(2), m.group(4)), None)
            if f:
                f["secs"] = int(m.group(5))
                f["end"] = m.group(7)
    if open_flags:
        last = end_time(run)
        for f in open_flags.values():
            if last is not None and f["t"] is not None:
                f["secs"] = int(last - f["t"])
                f["open"] = True
    return flags


def summary(flags, nruns):
    by = collections.defaultdict(list)
    for f in flags:
        by[f["rule"]].append(f)
    rows = {}
    for rule, fs in by.items():
        rows[rule] = {"n": len(fs), "shifts": len({f["run"] for f in fs}), "secs": sum(f["secs"] or 0 for f in fs),
                      "open": sum(1 for f in fs if f.get("open") or f["secs"] is None)}
    return rows, by


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="+")
    ap.add_argument("--against", nargs="+")
    ap.add_argument("--rule")
    ap.add_argument("--top", type=int, default=5)
    args = ap.parse_args()
    runs = runs_of(args.paths)
    flags = [f for r in runs for f in scan(r) if not args.rule or f["rule"] == args.rule]
    rows, by = summary(flags, len(runs))
    base = None
    if args.against:
        bruns = runs_of(args.against)
        bflags = [f for r in bruns for f in scan(r) if not args.rule or f["rule"] == args.rule]
        base, _ = summary(bflags, len(bruns))
        print("against %d shifts: %s" % (len(bruns), ", ".join(args.against)))
    print("%d shifts, %d flags" % (len(runs), len(flags)))
    print("%-17s %6s %7s %9s %6s" % ("rule", "flags", "shifts", "secs", "open") + ("   before: flags  secs" if base is not None else ""))
    for rule in sorted(set(rows) | set(base or {}), key=lambda r: -(rows.get(r, {}).get("secs", 0))):
        r = rows.get(rule, {"n": 0, "shifts": 0, "secs": 0, "open": 0})
        line = "%-17s %6d %7d %9d %6d" % (rule, r["n"], r["shifts"], r["secs"], r["open"])
        if base is not None:
            b = base.get(rule, {"n": 0, "secs": 0})
            line += "   %13d %5d" % (b["n"], b["secs"])
        print(line)
    for rule in sorted(by, key=lambda r: -rows[r]["secs"]):
        print("\n== %s (longest %d)" % (rule, args.top))
        longest = sorted(by[rule], key=lambda f: -(f["secs"] if f["secs"] is not None else 10 ** 9))[: args.top]
        for f in longest:
            secs = ("%ds" % f["secs"] if f["secs"] is not None else "open") + ("+" if f.get("open") else "")
            print("  %6s  %s %s  %s %s - %s  [%s]" % (secs, os.path.basename(f["run"]), f["wall"], f["who"], f["where"], f["detail"], f["end"]))
            print("          python tools/bot_gym/death_story.py %s \"%s\" 20 --at %s" % (f["run"].replace("\\", "/"), f["who"], f["wall"][:8]))


if __name__ == "__main__":
    main()
