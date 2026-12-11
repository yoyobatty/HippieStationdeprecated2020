"""Who died on Lavaland in Bot Shift batches, and of what: deaths by cause and by job, batches side by side.

Reads each shift's attack.log (data/logs/shift_batch/NAME/runN/attack.log): every "has died" line in a Lavaland area (the Wastes, the
mining base, the arenas and ruins), the victim's job from manifest.log, and what last hurt it ("last hurt by (goliath)"). Bosses killed
are counted from the hunters' own "MEGAFAUNA: <boss> down after" lines in game.log (a boss's death isn't in attack.log), one per boss
however many hunters saw it fall. Use it to see whether a change to the miners' fighting (bot_fighting.dm fight_fauna(), goals/mining.dm,
goals/megafauna.dm) cut their deaths: give the batch before first.

Usage:
    python tools/bot_gym/lavaland_deaths.py data/logs/shift_batch/mfboss3 data/logs/shift_batch/mfdeath1
    python tools/bot_gym/lavaland_deaths.py --each data/logs/shift_batch/mfdeath1    # every death, one line each
"""
import os
import re
import sys
from collections import Counter

LAVALAND_AREAS = re.compile(r"Lavaland|Mining Station|Mining Outpost|Hierophant|Necropolis|Ash ?[Ww]alker|Labor Camp|Lava ?[Ll]and|"
                            r"Wastes|Tendril|Ruin|Mining Base|Explorer|Survival Pod|Chasm|Arena", re.I)
DEATH = re.compile(r"\] ATTACK: (?P<key>[^/]*)/\((?P<name>[^)]*)\) \S+/\([^)]*\) has died \((?P<info>.*?)\) "
                   r"\((?P<area>[^()]*) \((?P<x>\d+), (?P<y>\d+), (?P<z>\d+)\)\)")
BOSS_DOWN = re.compile(r"^\[[^\]]* (?P<h>\d+):(?P<m>\d+):(?P<s>\d+)\.\d+\] .*MEGAFAUNA: (?P<boss>[a-z -]+?) down after \d+ s, \d+ shots")
HURT_BY = re.compile(r"last hurt by \((?P<by>[^)]*)\)")


def jobs_of(run):
    jobs = {}
    path = os.path.join(run, "manifest.log")
    if os.path.exists(path):
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = [p.strip() for p in line.split("\\")]
                if len(parts) >= 3 and parts[1]:
                    jobs[parts[1]] = parts[2]
    return jobs


def read_batch(batch):
    runs = sorted((os.path.join(batch, d) for d in os.listdir(batch) if d.startswith("run")),
                  key=lambda p: int(re.sub(r"\D", "", os.path.basename(p)) or 0))
    deaths, boss_kills, shifts = [], Counter(), 0
    for run in runs:
        log = os.path.join(run, "attack.log")
        if not os.path.exists(log):
            continue
        shifts += 1
        jobs = jobs_of(run)
        with open(log, encoding="utf-8", errors="replace") as f:
            for line in f:
                if "has died" not in line:
                    continue
                m = DEATH.search(line.rstrip())
                if not m:
                    continue
                by = HURT_BY.search(m["info"])
                if m["key"] == "*no key*":
                    continue  # a ruin's corpse, or somebody's ghosted body
                if not LAVALAND_AREAS.search(m["area"]):
                    continue
                deaths.append({"run": os.path.basename(run), "name": m["name"], "job": jobs.get(m["name"], "?"),
                               "by": by["by"] if by else "?", "area": m["area"]})
        game = os.path.join(run, "game.log")
        if os.path.exists(game):
            seen = []  # (boss, seconds): two hunters on one boss see it fall within a few seconds of each other
            with open(game, encoding="utf-8", errors="replace") as f:
                for line in f:
                    if "down after" not in line:
                        continue
                    m = BOSS_DOWN.search(line)
                    if not m:
                        continue
                    secs = int(m["h"]) * 3600 + int(m["m"]) * 60 + int(m["s"])
                    if any(b == m["boss"] and abs(t - secs) < 20 for b, t in seen):
                        continue
                    seen.append((m["boss"], secs))
                    boss_kills[m["boss"]] += 1
    return {"name": os.path.basename(batch.rstrip("/\\")), "shifts": shifts, "deaths": deaths, "boss_kills": boss_kills}


def main(argv):
    each = "--each" in argv
    if any(a in ("-h", "--help") for a in argv):
        print(__doc__)
        return 0
    batches = [read_batch(b) for b in argv if not b.startswith("-")]
    if not batches:
        print(__doc__)
        return 1
    if each:
        for b in batches:
            print(f"== {b['name']}")
            for d in b["deaths"]:
                print(f"  {d['run']:>6}  {d['name']:<22} {d['job']:<18} by {d['by']:<20} {d['area']}")
    width = max(12, *(len(b["name"]) for b in batches))
    print(f"{'':<26}" + "".join(f"{b['name']:>{width + 2}}" for b in batches))
    print(f"{'shifts':<26}" + "".join(f"{b['shifts']:>{width + 2}}" for b in batches))
    print(f"{'deaths on Lavaland':<26}" + "".join(f"{len(b['deaths']):>{width + 2}}" for b in batches))
    print(f"{'  of them miners':<26}" + "".join(f"{sum(d['job'] == 'Shaft Miner' for d in b['deaths']):>{width + 2}}" for b in batches))
    causes = Counter()
    for b in batches:
        causes.update(d["by"] for d in b["deaths"])
    for cause, _ in causes.most_common():
        print(f"{'  by ' + cause:<26}" + "".join(f"{sum(d['by'] == cause for d in b['deaths']):>{width + 2}}" for b in batches))
    print(f"{'bosses killed':<26}" + "".join(f"{sum(b['boss_kills'].values()):>{width + 2}}" for b in batches))
    for boss in sorted(set().union(*(b["boss_kills"] for b in batches))):
            print(f"{'  ' + boss:<26}" + "".join(f"{b['boss_kills'][boss]:>{width + 2}}" for b in batches))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
