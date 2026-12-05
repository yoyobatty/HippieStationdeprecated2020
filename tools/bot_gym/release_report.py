#!/usr/bin/env python3
"""Time served: does a prisoner get out of the Brig once its sentence ends, how long it takes, and how much it flails first.

    python tools/bot_gym/release_report.py data/logs/shift_batch/<batch> [more batch or run dirs] [--window MIN]

For every "<name>'s sentence in Cell N finished" in a run's game.log (bot_law.dm, logged by the officer's brain), it reads the
prisoner's telemetry (bot_telemetry.jsonl.zst) and finds the first moment it stands outside Security: an area that isn't
/area/security/..., read off the round's map (_maps/<map>.json, the station on z 2), or another z. Counted in game seconds
(telemetry "t" is world.time in deciseconds).
Within --window game minutes (default 8) it also counts the prisoner's "no path" lines and goals given up, which is what a
prisoner shut in its cell does instead of leaving (19.8 minutes and 98 give-ups for one in batch ev1204). A prisoner
sentenced again before it got out (it went for an officer) is counted apart, as "sentenced again".

How a prisoner gets out is the map's (the user's ruling, 2026-12-04): on the Hippie map it steps onto the trapdoor that opens
at time served and rides the chute out; on MetaStation an officer opens the cell and walks it to the Security front door.
"""
import argparse
import json
import os
import re
import statistics
import sys
from datetime import datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(REPO, "tools", "mapmerge2"))
_AREAS = {}


def station_areas(map_name):
    """(x, y) -> area path on the station z, for a map named as summary.txt names it ("Hippie Station", "MetaStation")."""
    if map_name in _AREAS:
        return _AREAS[map_name]
    import dmm  # tools/mapmerge2
    grid = None
    for f in os.listdir(os.path.join(REPO, "_maps")):
        if not f.endswith(".json"):
            continue
        try:
            with open(os.path.join(REPO, "_maps", f), encoding="utf-8") as fh:
                j = json.load(fh)
        except (OSError, ValueError):
            continue
        if j.get("map_name") != map_name:
            continue
        path = os.path.join(REPO, "_maps", j["map_path"], j["map_file"] if isinstance(j["map_file"], str) else j["map_file"][0])
        m = dmm.DMM.from_file(path)
        maxy = m.size.y
        grid = {}
        for (x, y, z), key in m.grid.items():
            if z != 1:
                continue
            area = next((o for o in m.dictionary[key] if o.startswith("/area/")), "")
            grid[(x, maxy - y + 1)] = area.split("{")[0]
        break
    _AREAS[map_name] = grid
    return grid

RELEASE = re.compile(r"BOT AI: [^:]+: (.+?)'s sentence in (.+?) finished")
SENTENCED = re.compile(r"BOT AI: [^:]+: sentenced (.+?) to \d+ minutes? in ")
STAMP = re.compile(r"^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)\]")


def wall(line):
    m = STAMP.match(line)
    return datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S.%f") if m else None


def run_dirs(paths):
    for p in paths:
        if os.path.isfile(os.path.join(p, "game.log")):
            yield p
            continue
        for d in sorted(os.listdir(p), key=lambda s: (len(s), s)):
            full = os.path.join(p, d)
            if os.path.isfile(os.path.join(full, "game.log")):
                yield full


def map_of(run):
    try:
        with open(os.path.join(run, "summary.txt"), encoding="utf-8", errors="replace") as f:
            m = re.search(r"shift on (.+?), \d+ bots", f.readline())
            return m.group(1) if m else "?"
    except OSError:
        return "?"


def report(run, window, areas):
    releases, seen, sentenced = [], set(), {}
    for line in logread.lines(os.path.join(run, "game.log")):
        s = SENTENCED.search(line)
        if s:
            sentenced.setdefault(s.group(1), []).append(wall(line))
            continue
        m = RELEASE.search(line)
        if not m:
            continue
        key = (m.group(1), m.group(2))
        t = wall(line)
        if key in seen:
            continue
        seen.add(key)
        releases.append((t, m.group(1), m.group(2)))
    if not releases:
        return []
    names = {r[1] for r in releases}
    snaps = {n: [] for n in names}
    tele = logread.find(run, "telemetry")
    for line in logread.lines(tele) if tele else []:
        i = line.find("{")
        if i < 0 or '"k":"s"' not in line:
            continue
        try:
            j = json.loads(line[i:])
        except ValueError:
            continue
        if j.get("b") in snaps:
            snaps[j["b"]].append((wall(line), j.get("t", 0), j.get("x"), j.get("y"), j.get("z")))
    ai = {n: [] for n in names}
    for line in logread.bot_lines(run):
        m = re.search(r"BOT AI(?: VERBOSE)?: ([^:]+): (.*)", line)
        if m and m.group(1) in ai:
            ai[m.group(1)].append((wall(line), m.group(2)))
    out = []
    for t0, name, cell in releases:
        s = snaps.get(name) or []
        before = [x for x in s if x[0] and x[0] <= t0]
        after = [x for x in s if x[0] and x[0] > t0]
        if not before or not after:
            out.append((name, cell, None, None, 0, 0, "no telemetry"))
            continue
        _, g0, x0, y0, z0 = before[-1]
        left = None
        for _, g, x, y, z in after:
            if z != z0 or (areas and not areas.get((x, y), "/area/security").startswith("/area/security")) or (not areas and max(abs(x - x0), abs(y - y0)) > 10):
                left = (g - g0) / 10  # telemetry t is world.time, in deciseconds
                break
        last_g = after[-1][1]
        end_wall = None
        for w, g, *_ in after:
            if g - g0 > window * 600:
                break
            end_wall = w
        nopath = giveups = 0
        how = ""
        out_wall = None
        if left is not None:
            for w, g, *_ in after:
                if (g - g0) / 10 >= left:
                    out_wall = w
                    break
        # Sentenced again before it got out (went for an officer on the way out): a new stay, not one it couldn't leave
        again = next((w for w in sentenced.get(name, []) if w and w > t0 and (out_wall is None or w < out_wall)), None)
        if again:
            out_wall = again
            left = None
        for w, text in ai.get(name, []):
            if w <= t0 or (end_wall and w > end_wall) or (out_wall and w > out_wall):
                continue  # flailing counted only while it's still in Security
            if text.startswith("no path"):
                nopath += 1
            elif text.startswith("giving up on"):
                giveups += 1
            if not how and ("trapdoor" in text or "let me out" in text.lower() or "front door" in text):
                how = text[:70]
        out.append((name, cell, left, (last_g - g0) / 10, nopath, giveups, "RESENTENCED " + how if again else how))
    return out


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("dirs", nargs="+")
    ap.add_argument("--window", type=float, default=8, help="game minutes after the release to count flailing in, while still in Security")
    a = ap.parse_args(argv)
    totals = {}
    for run in run_dirs(a.dirs):
        mp = map_of(run)
        rows = report(run, a.window, station_areas(mp))
        for name, cell, left, seen_for, nopath, giveups, how in rows:
            t = totals.setdefault(mp, {"releases": 0, "out": 0, "secs": [], "nopath": 0, "giveups": 0})
            t["releases"] += 1
            t["nopath"] += nopath
            t["giveups"] += giveups
            if left is not None:
                t["out"] += 1
                t["secs"].append(left)
                state = "out after %4ds" % left
            elif seen_for is None:
                state = "no telemetry   "
                t["notel"] = t.get("notel", 0) + 1
            elif how.startswith("RESENTENCED"):
                state = "sentenced again"
                t["again"] = t.get("again", 0) + 1
                how = how[len("RESENTENCED "):]
            else:
                state = "STILL IN %4ds " % seen_for
            print("%-7s %-14s %-20s %-8s %s  no path %3d, gave up %3d  %s" % (os.path.basename(run), mp[:14], name[:20], cell[:8], state, nopath, giveups, how))
    print()
    for mp, t in totals.items():
        secs = sorted(t["secs"])
        med = round(statistics.median(secs), 1) if secs else None
        notel = t.get("notel", 0)
        again = t.get("again", 0)
        print("%s: %d releases, %d out of Security (median %s game s), %d still in, %d sentenced again before getting out, %d with no telemetry; before getting out: %d no-path lines, %d give-ups" % (
            mp, t["releases"], t["out"], med, t["releases"] - t["out"] - notel - again, again, notel, t["nopath"], t["giveups"]))


if __name__ == "__main__":
    main(sys.argv[1:])
