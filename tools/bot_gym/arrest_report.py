#!/usr/bin/env python3
"""How Security's arrests go in a batch of Bot Shifts: how many end with the cuffs on, how long they take, and how many officers pile in.

Reads game.log's "ADMIN: BOT AI: Name: line". One chase is every officer's "moving to arrest X" until the first "suspect restrained" for X,
or until nobody has been after them for a minute of round time.
A pile-up is a chase where two officers clicked the cuffs on the same person within 3 seconds of each other.

  python tools/bot_gym/arrest_report.py <batch> [<batch> ...]     a batch is a folder of runN/ folders; several are printed side by side
  python tools/bot_gym/arrest_report.py <batch> -v                and every chase, with its run and the wall clock it started at

Shifts run faster than real time, so seconds are the log's wall clock times the speed in summary.txt ("(6.6x)").
"""
import argparse
import glob
import os
import re
import statistics
import sys

LINE = re.compile(r"^\[\d{4}-\d\d-\d\d (\d\d):(\d\d):(\d\d\.\d+)\] ADMIN: BOT AI: ([^:]+): (.*)")
MOVING = re.compile(r"moving to arrest (.+?) for (.+?) \((high|low) threat\)")
CUFFING = re.compile(r"^cuffing (.+?)(?: for Security)?$")
ENDING = re.compile(r"ending arrest of (.+?): (.*)")
FIRING = re.compile(r"firing the .+ at (.+?) \(dist")


def speed_of(run):
    try:
        with open(os.path.join(run, "summary.txt"), encoding="utf-8", errors="replace") as f:
            m = re.search(r"real time \(([\d.]+)x\)", f.read())
            return float(m[1]) if m else 1.0
    except OSError:
        return 1.0


def chases(run):
    """Every chase in a run, as dicts"""
    speed = speed_of(run)
    live, done = {}, []
    with open(os.path.join(run, "game.log"), encoding="utf-8", errors="replace") as f:
        for line in f:
            m = LINE.match(line)
            if not m:
                continue
            at = (int(m[1]) * 3600 + int(m[2]) * 60 + float(m[3])) * speed
            who, text = m[4], m[5].strip()
            hit = MOVING.search(text)
            if hit:
                c = live.get(hit[1])
                if c and at - c["last"] > 60:
                    done.append(live.pop(hit[1]))
                    c = None
                if not c:
                    c = live[hit[1]] = dict(run=os.path.basename(run), clock=f"{m[1]}:{m[2]}:{m[3][:2]}", suspect=hit[1], crime=hit[2], start=at, last=at,
                                            officers=set(), cuffs=[], shots=0, end=None, how=None)
                c["officers"].add(who)
                c["last"] = at
                continue
            for pattern, key in ((CUFFING, "cuffs"), (FIRING, "shots")):
                hit = pattern.search(text)
                if hit and hit[1] in live:
                    c = live[hit[1]]
                    c["last"] = at
                    if key == "cuffs":
                        c["cuffs"].append((at, who))
                    else:
                        c["shots"] += 1
            hit = ENDING.search(text)
            if hit and hit[1] in live:
                c = live[hit[1]]
                c["how"] = hit[2]
                c["last"] = at
                if "restrained" in hit[2]:
                    c["end"] = at
                    done.append(live.pop(hit[1]))
    return done + list(live.values())


def piled_up(c):
    cuffs = c["cuffs"]
    return any(a[1] != b[1] and abs(a[0] - b[0]) <= 3 for i, a in enumerate(cuffs) for b in cuffs[i + 1:])


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("batches", nargs="+")
    p.add_argument("-v", action="store_true", help="every chase")
    args = p.parse_args()
    for batch in args.batches:
        runs = sorted(d for d in glob.glob(os.path.join(batch, "run*")) if os.path.exists(os.path.join(d, "summary.txt")))
        found = [c for r in runs for c in chases(r)]
        cuffed = [c for c in found if c["end"]]
        took = [c["end"] - c["start"] for c in cuffed]
        several = [c for c in found if len(c["officers"]) > 1]
        print(f"{batch}: {len(runs)} shifts")
        print(f"  chases {len(found)} ({len(found) / max(1, len(runs)):.1f} a shift), cuffed {len(cuffed)} ({100 * len(cuffed) / max(1, len(found)):.0f}%)")
        if took:
            print(f"  seconds to the cuffs: median {statistics.median(took):.0f}, nine in ten under {sorted(took)[int(len(took) * 0.9)]:.0f}")
        print(f"  more than one officer {len(several)}, two or more cuffing at once {sum(map(piled_up, found))}")
        print(f"  shots a chase {sum(c['shots'] for c in found) / max(1, len(found)):.1f}")
        if args.v:
            for c in found:
                print(f"    {c['run']:6} {c['clock']} {c['suspect']} for {c['crime']}: {len(c['officers'])} officers, {c['shots']} shots, "
                      f"{'cuffed in %.0f s' % (c['end'] - c['start']) if c['end'] else c['how'] or 'went quiet'}{', PILE-UP' if piled_up(c) else ''}")


if __name__ == "__main__":
    main()
