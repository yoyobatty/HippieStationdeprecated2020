"""Boss fight summary from Bot Gym transcripts: how each megafauna fight went, and the totals by boss.

The megafauna hunt (hippiestation/code/modules/bots_ai/goals/megafauna.dm) logs its fight as "MEGAFAUNA:" lines, and the capstone
scenarios (gym/scenarios_capstone.dm) note the boss's health every ten seconds. This reads those and prints, per fight: the boss, how it
ended (killed it, backed off alive, died), the boss's health at the end, how long it lasted, the shots fired, and the medipens and
regenerative cores used. Then per scenario: kills, deaths, backed off, and the mean share of the boss's health taken off.

Usage:
    python tools/bot_gym/boss_fights.py data/bot_gym                  # a gym's OUT folder (its transcripts/)
    python tools/bot_gym/boss_fights.py data/bot_gym_a data/bot_gym_b  # several, side by side (an A/B: before first)
    python tools/bot_gym/boss_fights.py --each data/bot_gym           # every fight, not only the totals
"""
import os
import re
import sys
from collections import defaultdict

BOSSES = ("ash drake", "colossus", "bubblegum", "blood-drunk miner", "hierophant")


def read_fight(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        text = f.read()
    if "MEGAFAUNA:" not in text:
        return None
    name = os.path.basename(path)
    boss = next((b for b in BOSSES if b.replace(" ", "_") in name or re.search(r"\b%s\b" % re.escape(b), text)), "?")
    fight = {"file": name, "boss": boss, "end": "?", "boss_hp": None, "boss_max": None, "secs": None, "shots": 0,
             "pens": text.count("MEGAFAUNA: the survival medipen") + text.count("MEGAFAUNA: the medipen"),
             "cores": text.count("CORES: smeared a core")}
    # The boss's health: the scenario's ten-second note, then the hunt's own status lines (every look's last word on it)
    for m in re.finditer(r"(\d+)/(\d+)(?: dead)? at [\d-]+ tiles, bot", text):
        fight["boss_hp"], fight["boss_max"] = int(m.group(1)), int(m.group(2))
    for m in re.finditer(r"off (\d+)(?: up)?, (\d+) shots", text):
        fight["boss_hp"] = int(m.group(1))
        fight["shots"] = int(m.group(2))
    if fight["boss_max"] is None:
        fight["boss_max"] = 2500
    killed = re.search(r"MEGAFAUNA: .* down after (\d+) s, (\d+) shots", text)
    times = [float(t) for t in re.findall(r"^([\d.]+)s:", text, re.M)]
    last = times[-1] if times else 0
    if killed:
        fight["end"] = "killed it"
        fight["boss_hp"] = 0
        fight["secs"] = int(killed.group(1))
        fight["shots"] = int(killed.group(2))
    elif re.search(r"MEGAFAUNA: down myself|bot died", text) or "giving up on /datum/bot_goal/megafauna_hunt" in text and "down myself" in text:
        fight["end"] = "died"
    elif "MEGAFAUNA: away from" in text:
        fight["end"] = "backed off"
    else:
        fight["end"] = "unfinished"
    started = re.search(r"^([\d.]+)s: MEGAFAUNA: .* in sight at", text, re.M)
    if fight["secs"] is None and started:
        fight["secs"] = int(last - float(started.group(1)))
    return fight


def scenario_of(name):
    return re.sub(r"_\d+\.log$", "", name)


def summarize(folder):
    tdir = os.path.join(folder, "transcripts")
    if not os.path.isdir(tdir):
        tdir = folder
    fights = []
    for name in sorted(os.listdir(tdir)):
        if name.endswith(".log"):
            f = read_fight(os.path.join(tdir, name))
            if f:
                fights.append(f)
    return fights


def main(argv):
    each = "--each" in argv
    folders = [a for a in argv if not a.startswith("--")]
    if not folders:
        print(__doc__)
        return 1
    for folder in folders:
        fights = summarize(folder)
        print(f"== {folder}: {len(fights)} fights")
        if each:
            for f in fights:
                hp = "-" if f["boss_hp"] is None else f"{f['boss_hp']}/{f['boss_max']}"
                print(f"  {f['boss']:<18} {f['end']:<11} boss {hp:<10} {f['secs'] or 0:>4} s  {f['shots']:>3} shots  "
                      f"{f['pens']} pens  {f['cores']} cores   {f['file'][:70]}")
        by = defaultdict(list)
        for f in fights:
            by[scenario_of(f["file"])].append(f)
        for scen, fs in by.items():
            n = len(fs)
            ends = defaultdict(int)
            for f in fs:
                ends[f["end"]] += 1
            taken = [1 - (f["boss_hp"] / f["boss_max"]) for f in fs if f["boss_hp"] is not None and f["boss_max"]]
            mean_taken = sum(taken) / len(taken) if taken else 0
            print(f"  {n:>2} fights: {ends['killed it']} killed, {ends['died']} died, {ends['backed off']} backed off, "
                  f"{ends['unfinished']} unfinished; boss health taken {mean_taken:.0%} on average   {scen[:90]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
