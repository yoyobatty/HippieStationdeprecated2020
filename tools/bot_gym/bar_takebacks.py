"""Drinks and food served out on the bar and then taken off it again on somebody's stroll, from a Bot Shift run's bot trace.

The bartender puts a drink out on the bar ("put a classic martini out on the bar"); a stroll that walks past picks up anything lying about
that it counts as useful ("going for Classic Martini @ (93,74,2) (The Shaken)", find_item_goal() in bot_items.dm). Night 2026-12-05 found
bartenders taking back their own cocktails a second after serving them, and a cook carrying the bar's drinks to the kitchen.

Usage: python tools/bot_gym/bar_takebacks.py <run dir> [run dir...]
  python tools/bot_gym/bar_takebacks.py data/logs/2026/12/05/round-23.21.52
Output per run: drinks served, stroll pick-ups of a served drink by name (who, and how many were the server's own), then the totals.
A pick-up is matched by name to a drink served earlier in the run and not yet matched (the served drinks are named by what's in them,
"classic martini", so a can or a bottle from a machine doesn't match). Both lines are in game.log ("BOT AI: <name>: ...").
"""
import collections
import re
import sys

import logread

SERVED = re.compile(r"BOT AI: (?P<who>[^:]+): put an? (?P<what>.+?) out on the bar")
GOING = re.compile(r"BOT AI: (?P<who>[^:]+): going for (?P<what>.+?) @ \((?P<x>\d+),(?P<y>\d+),(?P<z>\d+)\)")


def scan(run):
    path = logread.find(run, "game")
    if not path:
        print(f"{run}: no game.log")
        return None
    served = 0
    on_bar = collections.defaultdict(list)  # drink name lowercased -> who served each one not yet taken
    takes = collections.Counter()
    own = collections.Counter()
    for line in logread.lines(path):
        m = SERVED.search(line)
        if m:
            served += 1
            on_bar[m["what"].lower()].append(m["who"])
            continue
        m = GOING.search(line)
        if m and on_bar.get(m["what"].lower()):
            server = on_bar[m["what"].lower()].pop(0)
            takes[m["who"]] += 1
            if server == m["who"]:
                own[m["who"]] += 1
    return served, takes, own


def main(argv):
    if not argv:
        print(__doc__)
        return 2
    total_served = total_taken = total_own = 0
    for run in argv:
        r = scan(run)
        if not r:
            continue
        served, takes, own = r
        n = sum(takes.values())
        total_served += served
        total_taken += n
        total_own += sum(own.values())
        print(f"{run}: {served} served, {n} taken off the bar on a stroll")
        for who, k in takes.most_common():
            print(f"    {who}: {k}" + (f" ({own[who]} its own)" if own[who] else ""))
    print(f"total: {total_served} served, {total_taken} taken back off the bar, {total_own} by whoever served them")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
