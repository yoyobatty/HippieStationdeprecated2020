#!/usr/bin/env python3
"""What the bot crew agreed to in a round or a batch of Bot Shifts, and what came of it.

Usage: python tools/bot_gym/promise_report.py <run dir | batch dir>... [--show KIND] [--stories N]

Reads the telemetry (promise_made, promise, inquiry: bot_promises.dm, bot_accusations.dm) and the trace. Per kind (meet, favour, lent,
return, order):
  - made: promises taken on. kept: seen through. Of those, how many were interrupted on the way and gone back to.
  - called off: somebody said so, or it was dropped for a reason. fell through: couldn't be done, and they were told.
  - stood up: the other one never came, or never gave it back.
  - still open at the end, and lost: made, not open at the end of the trace and never settled. Lost should be 0.
Then the reasons, each accusation and how it ended, and the pairs with most between them (a pair with three or more promises is
usually a story worth reading). --show KIND prints every settled promise of a kind; --stories N prints the trace of the top N pairs.
"""
import collections
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread


def runs_of(path):
    subs = sorted((d for d in os.listdir(path) if d.startswith("run") and os.path.isdir(os.path.join(path, d))),
                  key=lambda d: int("".join(c for c in d if c.isdigit()) or 0))
    return [os.path.join(path, d) for d in subs] or [path]


def lines(run, name):
    try:
        yield from logread.lines(logread.find(run, name))
    except (FileNotFoundError, OSError):
        return


def main():
    args = sys.argv[1:]
    show = args[args.index("--show") + 1] if "--show" in args else None
    stories = int(args[args.index("--stories") + 1]) if "--stories" in args else 0
    paths = [a for i, a in enumerate(args) if not a.startswith("--") and (i == 0 or args[i - 1] not in ("--show", "--stories"))]
    if not paths:
        print(__doc__)
        return 2
    made, states, inter, why = collections.Counter(), collections.defaultdict(collections.Counter), collections.Counter(), collections.Counter()
    pairs, inquiries, shown, n = collections.Counter(), [], [], 0
    for path in paths:
        for run in runs_of(path):
            n += 1
            for line in lines(run, "telemetry"):
                if '"promise' not in line and '"inquiry"' not in line:
                    continue
                try:
                    e = json.loads(line[line.index('{'):])
                except ValueError:
                    continue
                ev, d, who = e.get("ev"), e, e.get("b", "?")
                tag = os.path.basename(os.path.normpath(run))
                if ev == "promise_made":
                    made[d["kind"]] += 1
                elif ev == "promise":
                    states[d["kind"]][d["state"]] += 1
                    if d.get("interrupted") and d["state"] == "kept":
                        inter[d["kind"]] += 1
                    if d.get("why"):
                        why[(d["kind"], d["state"], d["why"])] += 1
                    pairs[(run,) + tuple(sorted((who, d["with"])))] += 1
                    if show == d["kind"]:
                        shown.append(f"  {tag} {who} with {d['with']}: {d['state']} after {d.get('after')} s" + (f", {d['why']}" if d.get("why") else ""))
                elif ev == "inquiry":
                    inquiries.append(f"  {tag} {d['about']}, said by {d['by']}: {d['result']} ({d['against']} against, {d['in_favour']} for)")
    print(f"{n} run(s)")
    cols = ["kept", "called off", "fell through", "stood up"]
    print(f"{'':8}{'made':>7}" + "".join(f"{c:>14}" for c in cols) + f"{'came back to':>14}{'not settled':>13}")
    for kind in sorted(set(made) | set(states)):
        settled = sum(states[kind].values())
        print(f"{kind:8}{made[kind] or '':>7}" + "".join(f"{states[kind][c]:>14}" for c in cols) + f"{inter[kind]:>14}{(made[kind] - settled) if made[kind] else '':>13}")
    print("\nWhy")
    for (kind, state, reason), c in why.most_common(25):
        print(f"  {c:4} {kind} {state}: {reason}")
    print(f"\nAccusations looked into: {len(inquiries)}")
    print("\n".join(inquiries))
    if shown:
        print(f"\n{show}")
        print("\n".join(shown))
    print("\nMost between two people")
    top = pairs.most_common(max(8, stories))
    for (run, a, b), c in top:
        print(f"  {c:3} {os.path.basename(os.path.normpath(run))} {a} and {b}")
    for (run, a, b), c in top[:stories]:
        print(f"\n== {run}: {a} and {b}")
        for line in lines(run, "trace"):
            if ("PROMISE" in line or "said \"" in line) and a.split()[0] in line and b.split()[0] in line:
                print("  " + line.rstrip()[:220])
    return 0


if __name__ == "__main__":
    sys.exit(main())
