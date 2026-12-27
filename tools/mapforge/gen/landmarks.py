"""The landmarks a round needs, which the room copier drops (forge/room_stamp.DROP takes every job start out of a
copied room) and no other pass put back: on 2026-12-05 the hub builds had 1 job start point (stock Hippie 106), no
AI or cyborg start, no observer start and no carp, blob or xeno spawns.

    python tools/mapforge/gen/landmarks.py <map.dmm>                 # what a map has, and what it lacks
    python tools/mapforge/gen/landmarks.py <map.dmm> --place [--crew 80 --seed 1] [--out <new.dmm>]
    from gen import landmarks; landmarks.place(m, crew, seed, log)     # late in the build, after the last moves

What the game does without them (2020 tg code): a job with no start point spawns its crew on the arrivals shuttle
(SSjob.SendToLateJoin), the AI among them; observers have no start; the nuke disk's stationloving, blob and devil pick
from GLOB.blobstart, morphs and xenos from GLOB.xeno_spawn, carp migration from GLOB.carplist, many events from
event_spawn, and an empty list is a runtime (pick() from an empty list).

Placement, from where the stock maps put them (Hippie, Meta, 2026-12-05):
- job starts: in the job's own rooms (JOBS, first area that has a free tile), 60% of stock starts sit on a chair or
  bed, so chairs and stools come first, then free floor, spread apart; counts are the old station pipeline's
  (station/to_dmm.JOBS, 80 slots) scaled to the crew, one at least.
- assistants (a quarter of the crew), the AI (and its two secondary spots), a cyborg, one department security officer
  per checkpoint, 2 secequipment, the observer start in the central hall.
- blobstart and xeno_spawn: 3 per 1000 station tiles, 60% in maintenance; event_spawn: 10 per 1000, in halls, rooms
  and maint (Hippie 2.3/2.3/6.4, Meta 4.7/5.2/17); carpspawn: 2.5 per 1000 (8 at least) on space 4-8 tiles off the
  hull, spread round it (Hippie 30, Meta 22).
"""
import argparse
import math
import os
import random
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
from forge import dmm, kit  # noqa: E402

LM = "/obj/effect/landmark/"
START = LM + "start/"
N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))
N8 = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]

# (job, areas in order of preference, slots at crew 80): area paths without /area/, an area matches itself and its
# subareas; "=" in front matches that area alone
JOBS = [
    ("captain", ("crew_quarters/heads/captain", "=bridge", "bridge"), 1),
    ("head_of_personnel", ("crew_quarters/heads/hop", "=bridge", "bridge"), 1),
    ("head_of_security", ("crew_quarters/heads/hos", "=security/main", "security"), 1),
    ("warden", ("security/warden", "security/brig", "security"), 1),
    ("detective", ("security/detectives_office", "security"), 1),
    ("security_officer", ("=security/main", "=security", "security/brig", "security/processing", "security"), 8),
    ("vice_officer", ("=security/main", "=security", "security"), 2),
    ("chief_medical_officer", ("crew_quarters/heads/cmo", "medical/medbay/central", "medical"), 1),
    ("medical_doctor", ("medical/medbay/central", "=medical/medbay", "medical/sleeper", "medical/storage", "medical"), 7),
    ("chemist", ("medical/chemistry", "medical"), 3),
    ("geneticist", ("=medical/genetics", "medical/genetics", "medical"), 3),
    ("virologist", ("medical/virology", "medical"), 2),
    ("research_director", ("crew_quarters/heads/hor", "=science/research", "science"), 1),
    ("scientist", ("=science/research", "science/lab", "science/misc_lab", "science/explab", "=science", "science"), 7),
    ("roboticist", ("science/robotics/lab", "science/robotics", "science"), 3),
    ("chief_engineer", ("crew_quarters/heads/chief", "=engine/engineering", "engine"), 1),
    ("station_engineer", ("=engine/engineering", "engine/break_room", "=engine", "engine/engine_smes", "engine"), 8),
    ("atmospheric_technician", ("engine/atmos",), 4),
    ("quartermaster", ("quartermaster/qm", "quartermaster/office", "quartermaster"), 1),
    ("cargo_technician", ("quartermaster/storage", "quartermaster/office", "=quartermaster", "quartermaster"), 5),
    ("shaft_miner", ("quartermaster/miningdock", "quartermaster/miningoffice", "quartermaster"), 5),
    ("bartender", ("crew_quarters/bar",), 1),
    ("cook", ("=crew_quarters/kitchen", "crew_quarters/kitchen", "crew_quarters/bar"), 3),
    ("botanist", ("=hydroponics", "hydroponics"), 4),
    ("janitor", ("janitor", "storage/primary", "crew_quarters/locker"), 2),
    ("librarian", ("library",), 1),
    ("chaplain", ("chapel/office", "chapel/main", "chapel"), 1),
    ("lawyer", ("lawoffice", "security/courtroom"), 2),
    ("clown", ("crew_quarters/theatre", "crew_quarters/bar"), 1),
    ("mime", ("crew_quarters/theatre", "crew_quarters/bar"), 1),
    ("discjockey", ("crew_quarters/bar", "crew_quarters/theatre"), 1),
]
OTHER = [
    ("assistant", ("crew_quarters/locker", "crew_quarters/dorms", "=crew_quarters", "crew_quarters/fitness",
                   "storage/primary", "crew_quarters/bar")),
    ("cyborg", ("science/robotics/mechbay", "science/robotics", "ai_monitored/turret_protected/aisat_interior")),
    ("depsec/supply", ("security/checkpoint/supply", "quartermaster/office")),
    ("depsec/science", ("security/checkpoint/science", "science/research")),
    ("depsec/medical", ("security/checkpoint/medical", "medical/medbay/lobby")),
    ("depsec/engineering", ("security/checkpoint/engineering", "engine/break_room")),
]
CHAIRS = ("/obj/structure/chair", "/obj/structure/bed")
SPACE_TURF = "/turf/open/space"


def _match(apath, pat):
    a = apath[len("/area/"):] if apath.startswith("/area/") else apath
    if pat.startswith("="):
        return a == pat[1:]
    return a == pat or a.startswith(pat + "/")


def _floor(t):
    tp = t.tpath
    return tp.startswith("/turf/open") and not tp.startswith(SPACE_TURF) and "lava" not in tp and "chasm" not in tp


def _free(m, p, used):
    t = m.get(p[0], p[1])
    if t is None or p in used or not _floor(t):
        return False
    objs = t.objs
    # a window spawner is an effect, so kit.dense misses it: n8 put a cargo technician's start (and blob, xeno and event spawns)
    # on window tiles, 8-13 a build (2026-12-05)
    if any(o.path.startswith(("/obj/machinery/door", "/obj/structure/window", LM, "/obj/structure/grille",
                              "/obj/effect/spawner/structure", "/mob",     # a mulebot, a pet: not a start tile
                              "/obj/machinery/conveyor", "/obj/structure/disposalpipe/trunk",
                              "/obj/machinery/atmospherics/components", "/obj/machinery/holopad",
                              "/obj/machinery/power/apc")) for o in objs):
        return False
    if kit.dense(objs):
        return False
    # not right in a doorway's mouth: a crewman standing there blocks it
    for dx, dy in N4:
        n = m.get(p[0] + dx, p[1] + dy)
        if n is not None and any(o.path.startswith("/obj/machinery/door/airlock") for o in n.objs):
            return False
    return True


def _spread(cands, n, used, r, prefer=None):
    """n tiles from cands, each the farthest (Chebyshev) from the ones taken and from used tiles near them; tiles in
    prefer go first. Taken tiles join used."""
    out = []
    pools = [[c for c in cands if prefer and c in prefer], [c for c in cands if not prefer or c not in prefer]]
    for pool in pools:
        pool = sorted(set(c for c in pool if c not in used))
        if not pool or len(out) >= n:
            continue
        r.shuffle(pool)
        x0, x1 = min(c[0] for c in pool) - 12, max(c[0] for c in pool) + 12
        y0, y1 = min(c[1] for c in pool) - 12, max(c[1] for c in pool) + 12
        near = [u for u in used if x0 <= u[0] <= x1 and y0 <= u[1] <= y1] + out
        dmin = [min([max(abs(c[0] - q[0]), abs(c[1] - q[1])) for q in near] or [99]) for c in pool]
        alive = set(range(len(pool)))
        while alive and len(out) < n:
            i = max(alive, key=lambda j: (dmin[j], -j))
            alive.discard(i)
            c = pool[i]
            out.append(c)
            used.add(c)
            for j in alive:
                d = max(abs(pool[j][0] - c[0]), abs(pool[j][1] - c[1]))
                if d < dmin[j]:
                    dmin[j] = d
    return out


def _by_area(m, z=1):
    ar = defaultdict(list)
    for (x, y, zz), t in m.tiles.items():
        if zz == z and t.apath:
            ar[t.apath].append((x, y))
    return ar


def present(m, z=1):
    """Counter of landmark kinds (start/<job> or the landmark's last segments) on the map."""
    c = Counter()
    for (x, y, zz), t in m.tiles.items():
        if zz != z:
            continue
        for o in t.objs:
            if o.path.startswith(LM):
                c[o.path[len(LM):]] += 1
    return c


def missing(m, z=1):
    """What a round needs that the map lacks: jobs with no start point, and the event lists that would be empty."""
    have = present(m, z)
    out = ["start/%s" % j for j, _, _ in JOBS if not have.get("start/%s" % j)]
    for k in ("start/ai", "start/cyborg", "start/assistant", "observer_start", "carpspawn", "blobstart", "xeno_spawn",
              "event_spawn"):
        if not have.get(k):
            out.append(k)
    return out


def place(m, crew, seed=1, log=print, z=1):
    r = random.Random("landmarks|%s|%s" % (crew, seed))
    have = present(m, z)
    ar = _by_area(m, z)
    used = {(x, y) for (x, y, zz), t in m.tiles.items() if zz == z and any(o.path.startswith(LM) for o in t.objs)}
    placed = Counter()
    lacks = []

    def put(p, path):
        m.get(p[0], p[1]).objs.append(dmm.Atom(path, []))
        placed[path[len(LM):]] += 1

    def areas_for(pats):
        for pat in pats:
            hit = sorted(a for a in ar if _match(a, pat))
            if hit:
                yield pat, hit

    def job_tiles(pats, n):
        got = []
        for pat, hit in areas_for(pats):
            cands = [p for a in hit for p in ar[a] if _free(m, p, used)]
            if not cands:
                continue
            seats = {p for p in cands if any(o.path.startswith(CHAIRS) for o in m.get(p[0], p[1]).objs)}
            got += _spread(cands, n - len(got), used, r, seats)
            if len(got) >= n:
                break
        return got

    scale = crew / 80.0
    for job, pats, base in JOBS:
        key = "start/" + job
        n = 1 if base == 1 else max(1, int(round(base * scale)))
        n -= have.get(key, 0)
        if n <= 0:
            continue
        ps = job_tiles(pats, n)
        for p in ps:
            put(p, START + job)
        if not ps and not have.get(key):
            lacks.append(job)
    for job, pats in OTHER:
        key = "start/" + job
        n = max(2, int(round(crew / 4.0))) if job == "assistant" else 1
        n -= have.get(key, 0)
        if n <= 0:
            continue
        ps = job_tiles(pats, n)
        for p in ps:
            put(p, START + job)
        if not ps and not have.get(key) and not job.startswith("depsec"):
            lacks.append(job)
    # the AI: the core room's tile farthest from its doors, its two secondary spots next farthest
    core = [p for a in ar if _match(a, "=ai_monitored/turret_protected/ai") for p in ar[a]]
    if core and not have.get("start/ai"):
        doors = [p for p in core if any(o.path.startswith("/obj/machinery/door") for o in m.get(p[0], p[1]).objs)]
        cands = [p for p in core if _free(m, p, used)]
        if cands:
            cx = sum(p[0] for p in core) / float(len(core))
            cy = sum(p[1] for p in core) / float(len(core))
            cands.sort(key=lambda p: (-min([abs(p[0] - d[0]) + abs(p[1] - d[1]) for d in doors] or [0]),
                                      abs(p[0] - cx) + abs(p[1] - cy), p))
            put(cands[0], START + "ai")
            used.add(cands[0])
            for p in _spread(cands[1:], 2, used, r):
                put(p, START + "ai/secondary")
    elif not have.get("start/ai"):
        lacks.append("ai")
    for p in job_tiles(("=security/main", "=security", "security/warden", "security"), 2 - have.get("secequipment", 0)):
        put(p, LM + "secequipment")
    if not have.get("observer_start"):
        ps = job_tiles(("hallway/primary/central", "hallway/primary", "hallway"), 1)
        for p in ps:
            put(p, LM + "observer_start")
        if not ps:
            lacks.append("observer_start")
    # event spawns
    st = [p for a, ps in ar.items() if a.startswith("/area/") and not a.startswith(("/area/space", "/area/shuttle"))
          for p in ps if _floor(m.get(p[0], p[1]))]
    nst = len(st)
    maint = [p for p in st if _match(m.get(p[0], p[1]).apath, "maintenance") and "/solars" not in m.get(p[0], p[1]).apath]
    hall = [p for p in st if _match(m.get(p[0], p[1]).apath, "hallway")]
    hot = ("/area/ai_monitored/turret_protected", "/area/engine/supermatter", "/area/ai_monitored/nuke_storage",
           "/area/science/test_area", "/area/tcommsat/server")
    mh = set(maint) | set(hall)
    rooms = [p for p in st if p not in mh and not m.get(p[0], p[1]).apath.startswith(hot)]
    plan = (("blobstart", 3.0, ((maint, 0.6), (rooms, 0.4))), ("xeno_spawn", 3.0, ((maint, 0.6), (rooms, 0.4))),
            ("event_spawn", 10.0, ((hall, 0.25), (rooms, 0.55), (maint, 0.2))))
    for kind, per_k, parts in plan:
        want = int(round(per_k * nst / 1000.0)) - have.get(kind, 0)
        for pool, share in parts:
            k = int(round(want * share))
            cands = [p for p in pool if _free(m, p, used)]
            for p in _spread(cands, k, used, r):
                put(p, LM + kind)
        if not have.get(kind) and not placed.get(kind):
            lacks.append(kind)
    # carp: space 4-8 tiles off the hull, spread round it
    want = max(8, int(round(2.5 * nst / 1000.0))) - have.get("carpspawn", 0)
    if want > 0:
        solid = {(x, y) for (x, y, zz), t in m.tiles.items() if zz == z and not t.tpath.startswith(SPACE_TURF)}
        dist = {p: 0 for p in solid}
        front = list(solid)
        for d in range(1, 9):
            nxt = []
            for p in front:
                for dx, dy in N8:
                    q = (p[0] + dx, p[1] + dy)
                    if q in dist or not (4 <= q[0] <= m.maxx - 3 and 4 <= q[1] <= m.maxy - 3):
                        continue
                    t = m.get(q[0], q[1])
                    if t is None or not t.tpath.startswith(SPACE_TURF):
                        continue
                    dist[q] = d
                    nxt.append(q)
            front = nxt
        ring = [p for p, d in dist.items() if 4 <= d <= 8 and not m.get(p[0], p[1]).objs]
        for p in _spread(ring, want, used, r):
            put(p, LM + "carpspawn")
        if not have.get("carpspawn") and not placed.get("carpspawn"):
            lacks.append("carpspawn")
    jobs_n = sum(v for k, v in placed.items() if k.startswith("start/") and k.split("/")[1] not in
                 ("assistant", "ai", "cyborg", "depsec"))
    log("landmarks: %d job start points (crew %d), %s; %s" % (
        jobs_n, crew, ", ".join("%s %d" % (k, v) for k, v in sorted(placed.items()) if not k.startswith("start/")
                                or k.split("/")[1] in ("assistant", "ai", "cyborg")),
        ("NO PLACE FOR " + ", ".join(lacks)) if lacks else "every job has a start point"))
    return placed, lacks


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("map")
    ap.add_argument("--place", action="store_true")
    ap.add_argument("--crew", type=int)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out")
    a = ap.parse_args(argv)
    m = dmm.read(a.map)
    if a.place:
        crew = a.crew
        if crew is None:
            import re
            mm = re.search(r"_c(\d+)_", os.path.basename(a.map))
            crew = int(mm.group(1)) if mm else 80
        place(m, crew, a.seed)
        if a.out:
            dmm.write(m, a.out)
    have = present(m)
    print("start points: %d (%s)" % (sum(v for k, v in have.items() if k.startswith("start/")),
                                     ", ".join("%s %d" % (k[6:], v) for k, v in sorted(have.items()) if k.startswith("start/"))))
    print("other: %s" % ", ".join("%s %d" % kv for kv in sorted(have.items()) if not kv[0].startswith("start/")))
    ms = missing(m)
    print("missing: %s" % (", ".join(ms) if ms else "nothing"))
    return 1 if ms else 0


if __name__ == "__main__":
    sys.exit(main())
