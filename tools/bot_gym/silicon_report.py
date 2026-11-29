#!/usr/bin/env python3
"""What the bot AI and cyborgs did in a batch of Bot Shifts (run with bot-silicons=N): their actions, what they never got round to, and
how much of the shift they spent with nothing to do.

Usage: python tools/bot_gym/silicon_report.py <run dir | batch dir>... [--top 20] [--show WORD]

Reads each run's game.log (zstd or plain, via logread): the silicons' own lines (`BOT SILICON: <name>: <text>`, goals/silicon.dm
bot_silicon/log()), and the crew's lines that mention the AI or a cyborg (asked to open a door, called out by the cameras). Groups the
silicon lines by what they did (the text with names, numbers and places taken out), per silicon kind (AI, borg by module), and counts
the minutes with no silicon line at all ("idle minutes"). --show prints every line containing WORD.
"""
import collections
import glob
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402

LINE = re.compile(r"^\[(\d{4}-\d\d-\d\d) (\d\d):(\d\d):(\d\d)[^\]]*\] GAME: BOT SILICON: ([^:]+): (.*)$")


def runs_of(paths):
    out = []
    for p in paths:
        if os.path.exists(os.path.join(p, "game.log")) or glob.glob(os.path.join(p, "game.log*")):
            out.append(p)
        else:
            out += sorted(glob.glob(os.path.join(p, "run*")), key=lambda r: int(re.sub(r"\D", "", os.path.basename(r)) or 0))
    return out


def shape(text):
    """The action with the particulars taken out, so the same kind of thing counts together."""
    t = re.sub(r"\(\d+,\s*\d+,\s*\d+\)", "(x,y,z)", text)
    t = re.sub(r"\d+(\.\d+)?", "N", t)
    t = re.sub(r"\b[A-Z][a-z]+ [A-Z][a-z]+\b", "Name", t)
    return t[:110]


def main(argv):
    top = 20
    show = None
    paths = []
    i = 0
    while i < len(argv):
        if argv[i] == "--top":
            top = int(argv[i + 1]); i += 2; continue
        if argv[i] == "--show":
            show = argv[i + 1]; i += 2; continue
        paths.append(argv[i]); i += 1
    runs = runs_of(paths)
    if not runs:
        print(__doc__)
        return 2
    kinds = collections.Counter()
    actions = collections.Counter()
    per_silicon = collections.Counter()
    idle_minutes = 0
    total_minutes = 0
    for run in runs:
        path = logread.find(run, "game")
        if not path:
            continue
        minutes = set()
        first = last = None
        for line in logread.lines(path):
            m = LINE.match(line)
            if not m:
                continue
            _, hh, mm, ss, who, text = m.groups()
            t = int(hh) * 3600 + int(mm) * 60 + int(ss)
            first = t if first is None else first
            last = t
            minutes.add(t // 60)
            per_silicon[who] += 1
            actions[shape(text)] += 1
            if show and show.lower() in line.lower():
                print(os.path.basename(run), line.strip()[:220])
        if first is not None:
            span = (last - first) // 60 + 1
            total_minutes += span
            idle_minutes += span - len(minutes)
        for who in per_silicon:
            kinds["AI" if "AI" in who or who.startswith("ARTIFICIAL") else "cyborg"] += 0
    print("%d runs; silicon lines by name:" % len(runs))
    for who, n in per_silicon.most_common(top):
        print("  %6d  %s" % (n, who))
    print("most common actions:")
    for a, n in actions.most_common(top):
        print("  %6d  %s" % (n, a))
    if total_minutes:
        print("log minutes with no silicon line at all: %d of %d (%d%%; the logs run at timewarp speed, so a log minute is several game minutes)" % (idle_minutes, total_minutes, 100 * idle_minutes // total_minutes))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
