"""Tally Bot Gym results over one or more gym output folders (each with a results.json), for A/Bs that ran a scenario in
several batches: passes and fails per folder group, the fail reasons grouped (numbers taken out so "died at 41.2 s" and
"died at 47 s" count together), and optionally each fail sorted by when it came after a line of its transcript.

  python tools/bot_gym/gym_tally.py "data/bot_gym_tc_g23b_*" "data/bot_gym_tc_g25_*"
  python tools/bot_gym/gym_tally.py "data/bot_gym_tc_g25_*" --only "bot died" \
      --mark "TENDRIL: down after" --window 4,7.5 --label "into the collapse"

Each argument is a glob; its folders are summed as one group (one line of output per argument). --name keeps only
results whose scenario name holds that text. --only keeps only fails whose reason holds that text. --mark is a regex
looked for in the run's transcript (transcripts/*_<run>.log, lines "12.3s: ..."): a fail whose end came LO to HI
seconds after the mark's first line is counted under --label, the others under "other" ("no mark" if the line never
came). Written night 2026-12-05, for the tendril capstone's deaths into the ground caving in after the tendril fell.

--by-name lists the scenarios that failed instead of the reasons, most folders first: in how many of the group's folders
each failed, and its fails of its runs. Over a night's full gyms it shows which crowd fails keep coming back:

  python tools/bot_gym/gym_tally.py "data/bot_gym_full_g*" --by-name --top 20
"""
import argparse
import collections
import glob
import json
import os
import re
import sys


def load(folder):
    path = os.path.join(folder, "results.json")
    if not os.path.isfile(path):
        return []
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def transcript(folder, run):
    hits = glob.glob(os.path.join(folder, "transcripts", f"*_{run}.log"))
    if not hits:
        return None
    with open(hits[0], encoding="utf-8", errors="replace") as f:
        return f.read()


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("globs", nargs="+", help="gym output folders, one glob per group")
    ap.add_argument("--name", default="", help="only scenarios whose name holds this")
    ap.add_argument("--only", default="", help="only fails whose reason holds this")
    ap.add_argument("--mark", default="", help="regex of a transcript line to time fails from")
    ap.add_argument("--window", default="0,5", help="LO,HI seconds after the mark that count under --label")
    ap.add_argument("--label", default="after the mark", help="name for fails inside the window")
    ap.add_argument("--top", type=int, default=8, help="how many grouped reasons (or scenarios) to show")
    ap.add_argument("--by-name", action="store_true", help="list the scenarios that failed, by how many folders they failed in")
    a = ap.parse_args()
    lo, hi = (float(x) for x in a.window.split(","))
    mark = re.compile(r"^([0-9.]+)s: .*" + a.mark, re.M) if a.mark else None
    for g in a.globs:
        folders = sorted(d for d in glob.glob(g) if os.path.isdir(d))
        outcomes = collections.Counter()
        reasons = collections.Counter()
        marked = collections.Counter()
        name_runs = collections.Counter()
        name_fails = collections.Counter()
        name_folders = collections.defaultdict(set)
        for d in folders:
            for r in load(d):
                if a.name and a.name not in r.get("name", ""):
                    continue
                outcomes[r.get("outcome")] += 1
                name = r.get("name", "")
                name_runs[name] += 1
                if r.get("outcome") == "FAIL":
                    name_fails[name] += 1
                    name_folders[name].add(d)
                if r.get("outcome") != "FAIL":
                    continue
                reason = r.get("reason") or "no reason"
                if a.only and a.only not in reason:
                    continue
                reasons[re.sub(r"-?\d+(\.\d+)?", "N", reason)[:120]] += 1
                if mark:
                    t = transcript(d, r.get("run"))
                    m = mark.search(t) if t else None
                    if not m:
                        marked["no mark"] += 1
                    elif lo <= float(r.get("seconds", 0)) - float(m.group(1)) <= hi:
                        marked[a.label] += 1
                    else:
                        marked["other"] += 1
        runs = sum(outcomes.values())
        print(f"{g}: {len(folders)} folder(s), {runs} runs, " + ", ".join(f"{k} {v}" for k, v in sorted(outcomes.items())))
        if a.by_name:
            ranked = sorted(name_folders, key=lambda k: (-len(name_folders[k]), -name_fails[k], k))
            for name in ranked[:a.top]:
                print(f"  in {len(name_folders[name]):2d} of {len(folders)}  {name_fails[name]:3d}/{name_runs[name]:<4d} {name[:110]}")
        else:
            for reason, n in reasons.most_common(a.top):
                print(f"  {n:4d}  {reason}")
        if mark:
            print("  by the mark: " + ", ".join(f"{k} {v}" for k, v in marked.most_common()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
