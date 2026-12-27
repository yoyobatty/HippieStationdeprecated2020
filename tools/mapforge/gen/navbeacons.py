"""Navigation beacons a station's bots need, which no pass placed: on 2026-12-05 the hub builds had two mulebots with
no home stop and nowhere to deliver, four security bots (Beepsky among them) and nothing to patrol, and the AI
satellite stamp's two patrol beacons pointed at beacons it didn't copy. Stock Hippie has 15 delivery and 14 patrol
beacons in the station plus the satellite's 9.

    python tools/mapforge/gen/navbeacons.py <map.dmm>                    # what a map has
    python tools/mapforge/gen/navbeacons.py <map.dmm> --place [--out <new.dmm>]
    from gen import navbeacons; navbeacons.place(m, log)                 # late in the build, after the last moves

What uses them (2020 tg code and the bot crew):
- a MULE goes to a delivery beacon by its location name (GLOB.deliverybeacons), unloads there and steps the crate one
  tile the way the beacon's "dir" code says, then goes home to its home_destination ("QM #1");
- the cargo bots send a crate on a MULE only when the department has a delivery beacon in it or within 10 tiles of
  its door (bot_collabs.dm delivery_beacon_for()), and carry it round by hand otherwise;
- a patrolling bot walks to the nearest patrol beacon, then to each one's next_patrol in turn (a path of at most 120
  steps between two).

Placement:
- delivery: stock maps cut a chute through the department's wall (plastic flaps, a windoor behind). Built maps get
  none of that: the beacon goes on the hall a tile or two along the wall from the department's hall door, under the
  floor, and the crate is stepped one more tile along the wall, away from the door. A MULE has a cargo technician's
  access, so it stops outside.
- home: one under each mulebot's start, named its home_destination, the crate stepped onto a free tile of the bay.
- patrol: PATROL_PER hall tiles a beacon (6 to 16), spread over the halls and chained in a loop by their angle round
  the halls' middle. A stamped patrol beacon whose next one is missing is chained to the others of its stamp.
"""
import argparse
import math
import os
import sys
from collections import deque

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
from forge import dmm, kit  # noqa: E402
from forge import function as FN  # noqa: E402

BEACON = "/obj/machinery/navbeacon"
MULE = "/mob/living/simple_animal/bot/mulebot"
N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))
DIR_OF = {(0, 1): 1, (0, -1): 2, (1, 0): 4, (-1, 0): 8}
# (location name the PDA lists, its department's areas in order): an area matches itself and its subareas
DELIVERY = [
    ("Bridge", ("bridge",), "19"),
    ("Medbay", ("medical/medbay", "medical"), "5"),
    ("Research Division", ("science/research", "science/lab", "science"), "47"),
    ("Security", ("security/main", "security/brig", "security"), "1"),
    ("Engineering", ("engine/engineering", "engine"), "10"),
    ("Atmospherics", ("engine/atmos",), "24"),
    ("Bar", ("crew_quarters/bar",), "25"),
    ("Kitchen", ("crew_quarters/kitchen",), "28"),
    ("Hydroponics", ("hydroponics",), "35"),
    ("Janitor", ("janitor",), "26"),
    ("Tool Storage", ("storage/primary",), None),
]
# the windoor's name on the stock map, where it isn't "<location> Delivery"
CHUTE_NAME = {"Medbay": "Medical Delivery", "Janitor": "Janitorial Delivery"}
DIRNAME = {1: "north", 2: "south", 4: "east", 8: "west"}
HALL = "/area/hallway"
PATROL_PER = 90
PATROL_MIN, PATROL_MAX = 6, 16
PATROL_STEPS = 110       # tg's patrol path stops at 120 steps


def _match(apath, pat):
    a = apath[len("/area/"):] if apath.startswith("/area/") else apath
    return a == pat or a.startswith(pat + "/")


def _owner(apath):
    """The delivery stop whose pattern matches the area most closely (atmos is Atmospherics', not Engineering's:
    Engineering's chute opened into atmos, 2026-12-05), or None."""
    best = None
    for name, pats, _ in DELIVERY:
        for q in pats:
            if _match(apath, q) and (best is None or len(q) > best[0]):
                best = (len(q), name)
    return best[1] if best else None


def _floor(t):
    return t is not None and t.tpath.startswith("/turf/open") and not t.tpath.startswith("/turf/open/space")


def _clear(t):
    """A floor a beacon or a dropped crate can have: nothing dense, no door, window, machine or another beacon."""
    if not _floor(t):
        return False
    if any(o.path.startswith(("/obj/machinery/door", "/obj/structure/window", "/obj/structure/grille", BEACON,
                              "/obj/effect/spawner/structure",     # windows: an effect, kit.dense misses them
                              "/obj/machinery/conveyor", "/obj/machinery/disposal", "/obj/structure/disposalpipe/trunk",
                              "/obj/machinery/holopad", "/obj/structure/closet", "/obj/structure/plasticflaps"))
           for o in t.objs):
        return False
    return not kit.dense(t.objs)


def _beside_door(m, p):
    return any(m.get(p[0] + dx, p[1] + dy) is not None and m.get(p[0] + dx, p[1] + dy).has("/obj/machinery/door")
               for dx, dy in N4)


def _atom(location, codes, d=0):
    vs = []
    if d and d != 2:
        vs.append(("dir", str(d)))
    vs += [("freq", "1400"), ("location", '"%s"' % location), ("codes_txt", '"%s"' % codes)]
    return dmm.Atom(BEACON, vs)


def beacons(m, z=1):
    """[(x, y, location, codes)] of the map's nav beacons."""
    out = []
    for (x, y, zz), t in m.tiles.items():
        if zz != z:
            continue
        for o in t.objs:
            if o.path.startswith(BEACON):
                out.append((x, y, (o.get("location") or "").strip('"'), (o.get("codes_txt") or "").strip('"')))
    return sorted(out)


def _codes(text):
    out = {}
    for part in text.split(";"):
        k, _, v = part.partition("=")
        out[k.strip()] = v.strip()
    return out


def _mule_reach(m, z=1):
    """Tiles a MULE drives to from the cargo bay: floor, nothing dense but plastic flaps, airlocks only where a cargo
    technician's access opens them (the MULE's card, mulebot.dm). A hidden beacon outside a door could stand in a
    head's office or the chapel, where no MULE gets (2026-12-05)."""
    import audit as AU
    acc = AU.job_access().get("cargo_technician", set())
    start = [(x, y) for (x, y, zz), t in m.tiles.items() if zz == z and _floor(t)
             and (t.has(MULE) or t.apath.startswith("/area/quartermaster/storage"))]
    seen, q = set(start), deque(start)
    while q:
        p = q.popleft()
        for dx, dy in N4:
            nb = (p[0] + dx, p[1] + dy)
            if nb in seen:
                continue
            t = m.get(*nb)
            if not _floor(t):
                continue
            if t.has("/obj/machinery/door/window") or t.has("/obj/effect/spawner/structure"):   # windoors, windows
                continue
            if t.has("/obj/machinery/door/airlock") and not AU._door_ok(t, acc):
                continue
            if kit.dense([o for o in t.objs if not o.path.startswith(("/obj/machinery/door/airlock",
                                                                        "/obj/structure/plasticflaps"))]):
                continue
            seen.add(nb)
            q.append(nb)
    return seen


def _delivery_spot(m, door, d, used, ok=None):
    """For a department door at `door` opening onto the hall the way (dx, dy) = d: (beacon tile, drop dir) on the
    hall along the department's wall, or None."""
    o = (door[0] + d[0], door[1] + d[1])
    perp = [(d[1], d[0]), (-d[1], -d[0])]
    for k in (1, 2):
        for pv in perp:
            b = (o[0] + pv[0] * k, o[1] + pv[1] * k)
            tb = m.get(*b)
            if b in used or not _clear(tb) or tb.apath != m.get(*o).apath or _beside_door(m, b)                     or (ok is not None and b not in ok):
                continue
            # the wall behind it: a beacon against the department, not out in the middle of a junction
            back = m.get(b[0] - d[0], b[1] - d[1])
            if back is None or not back.tpath.startswith("/turf/closed"):
                continue
            c = (b[0] + pv[0], b[1] + pv[1])
            tc = m.get(*c)
            if tc is not None and _clear(tc) and tc.apath == tb.apath and not _beside_door(m, c):
                return b, DIR_OF[pv]
            return b, 0
    return None


# rooms a delivery chute never opens into: the crate lands where staff work, not among slimes, gas, prisoners or the
# engine (Research's first chute opened into xenobiology, 2026-12-05; stock: R&D, chemistry, the security office)
NO_CHUTE = ("/area/science/xenobiology", "/area/science/mixing", "/area/science/test_area", "/area/science/server",
            "/area/science/storage", "/area/security/brig", "/area/security/prison", "/area/security/armory",
            "/area/security/execution", "/area/medical/virology", "/area/medical/morgue", "/area/engine/supermatter",
            "/area/engine/gravity_generator", "/area/ai_monitored", "/area/tcommsat", "/area/security/range",
            "/area/security/detectives_office", "/area/medical/surgery")


def _hangs(a):
    """The wall side a mount (APC, light, sign, camera) or a fixture (sink, mirror, urinal, toilet) hangs on, or None.
    mounts.side alone missed sinks: a chute cut behind one left it on no wall (2026-12-05)."""
    import mounts as MN
    s = MN.side(a)
    if s is None and FN.fixture_ways(a.path) is not None:
        s = FN.wall_side_of(a)
    return s


def _chute(m, tiles, pats, aim, used, inside_ok=None, name=None):
    """A delivery chute as the stock maps cut them: a wall tile of the department with hall or maintenance floor
    outside and the department's floor inside, all three clear. Returns (wall tile, inward (dx, dy), outside tile)
    nearest the aim, or None. The wall is one thick there (walls either side of it along the wall), and nothing hangs
    on it from either side."""
    import mounts as MN
    best = None
    for w, tw in tiles.items():
        if not tw.tpath.startswith("/turf/closed/wall") or tw.objs or w in used:
            continue
        for dx, dy in N4:
            o, i = (w[0] - dx, w[1] - dy), (w[0] + dx, w[1] + dy)
            to, ti = tiles.get(o), tiles.get(i)
            if to is None or ti is None or o in used or i in used:
                continue
            if not any(_match(ti.apath, q) for q in pats) or any(_match(to.apath, q) for q in pats):
                continue
            if ti.apath.startswith(NO_CHUTE) or (name and _owner(ti.apath) != name):
                continue
            if not (to.apath.startswith(HALL) or to.apath.startswith("/area/maintenance")):
                continue
            if not _clear(to) or not _clear(ti) or _beside_door(m, o) or _beside_door(m, i):
                continue
            if inside_ok is not None and (i not in inside_ok[0] or o not in inside_ok[1]):
                continue
            # staff take the crate from the inside tile: no chair, table or other furniture there (a security chute
            # left a waiting chair facing the windoor, 2026-12-05)
            if any(a.path.startswith(("/obj/structure", "/obj/machinery")) for a in ti.objs):
                continue
            side = [tiles.get((w[0] + dy, w[1] + dx)), tiles.get((w[0] - dy, w[1] - dx))]
            if not all(t_ is not None and t_.tpath.startswith("/turf/closed") for t_ in side):
                continue
            toward_w = {(0, 1): 1, (0, -1): 2, (1, 0): 4, (-1, 0): 8}
            if any(_hangs(a) == toward_w[(dx, dy)] for a in to.objs) or any(_hangs(a) == toward_w[(-dx, -dy)]
                                                                            for a in ti.objs):
                continue
            rank = 0 if to.apath.startswith(HALL) else 1
            far = abs(i[0] - aim[0]) + abs(i[1] - aim[1]) if aim else 0
            # the stop's first pattern first (R&D before the rest of science, the security office before the brig)
            pr = next(n_ for n_, q in enumerate(pats) if _match(ti.apath, q))
            k = (pr, far // 6, rank, far, w)
            if best is None or k < best[0]:
                best = (k, w, (dx, dy), o)
    return best[1:] if best else None


def _bfs(m, a, limit):
    """{tile: (steps, previous tile)} from a over floor not blocked by anything dense but doors (a bot opens them)."""
    got = {a: (0, None)}
    q = deque([a])
    while q:
        p = q.popleft()
        n = got[p][0]
        if n >= limit:
            continue
        for dx, dy in N4:
            nb = (p[0] + dx, p[1] + dy)
            if nb in got:
                continue
            t = m.get(*nb)
            if not _floor(t) or kit.dense([o for o in t.objs if not o.path.startswith("/obj/machinery/door")]):
                continue
            got[nb] = (n + 1, p)
            q.append(nb)
    return got


def _patrol_loop(m, hall, n):
    """n hall tiles spread over the halls, in the order a walker meets them (each next the nearest by steps not yet
    taken), a tile half way along the walk put in each link longer than PATROL_STEPS. Returns (loop, long links)."""
    hs = set(hall)
    cx = sum(p[0] for p in hall) / len(hall)
    cy = sum(p[1] for p in hall) / len(hall)
    pts = [min(hall, key=lambda p: (abs(p[0] - cx) + abs(p[1] - cy), p))]
    dmin = {p: max(abs(p[0] - pts[0][0]), abs(p[1] - pts[0][1])) for p in hall}
    while len(pts) < n:
        p = max(hall, key=lambda q: (dmin[q], q))
        pts.append(p)
        for q in hall:
            dmin[q] = min(dmin[q], max(abs(q[0] - p[0]), abs(q[1] - p[1])))
    reach = {p: _bfs(m, p, 600) for p in pts}
    order, left = [pts[0]], set(pts[1:])
    while left:
        r = reach[order[-1]]
        nxt = min(left, key=lambda q: (r[q][0] if q in r else 10 ** 6, q))
        order.append(nxt)
        left.discard(nxt)
    out, far = [], 0
    for i, a in enumerate(order):
        out.append(a)
        b = order[(i + 1) % len(order)]
        r = reach[a]
        if b not in r or r[b][0] <= PATROL_STEPS:
            far += b not in r
            continue
        # the walk back from b, and hall tiles on it every PATROL_STEPS or less
        path = [b]
        while r[path[-1]][1] is not None:
            path.append(r[path[-1]][1])
        path.reverse()
        k = 0
        while len(path) - 1 - k > PATROL_STEPS:
            at = min(len(path) - 2, k + PATROL_STEPS * 3 // 4)
            # the nearest hall tile on the path at or before that step
            stop = next((j for j in range(at, k, -1) if path[j] in hs), None)
            if stop is None:
                far += 1
                break
            out.append(path[stop])
            k = stop
    return out, far


def place(m, log=print, z=1):
    """Delivery, home and patrol beacons, as the module docstring says. Returns (delivery placed, home placed,
    patrol placed, stamped patrol beacons relinked)."""
    have = beacons(m, z)
    names = {b[2] for b in have}
    used = {(b[0], b[1]) for b in have}
    tiles = {(x, y): t for (x, y, zz), t in m.tiles.items() if zz == z}

    # delivery: a department door with the hall outside it
    got, lack = [], []
    hall_ok = None
    mule_ok = _mule_reach(m, z)
    for name, pats, access in DELIVERY:
        if name in names:
            continue
        # the door nearest the department's first requests console (the one a crate is asked for at; the map loads
        # rows from the top, so that's the highest one), else the middle of its rooms: the Research beacon by an aft
        # door left the crate 23 tiles from Science's console (Bot Shift n5, 2026-12-05)
        dept = [p for p, t in tiles.items() if any(_match(t.apath, q) for q in pats) and _floor(t)]
        cons = [p for p in dept if tiles[p].has("/obj/machinery/requests_console")]
        if cons:
            aim = max(cons, key=lambda c: (c[1], -c[0]))
        elif dept:
            aim = (sum(p[0] for p in dept) / len(dept), sum(p[1] for p in dept) / len(dept))
        else:
            aim = None
        spot = None
        # a chute through the department's wall first (the crate lands inside: the drill's Science crate sat 23
        # tiles from the console on the hall), the hall beside a door otherwise
        if access and hall_ok is None:
            # the inside tile must be walked to already, else the chute becomes the room's way in (one from maint
            # into a sealed 9-tile atmos pocket failed the gate's "ways in", 2026-12-05)
            import walkfix as WF
            hall_ok = (WF.reach(m), mule_ok)
        ch = _chute(m, tiles, pats, aim, used, hall_ok, name) if access else None
        if ch:
            w, (dx, dy), o = ch
            tin = tiles[(w[0] + dx, w[1] + dy)]
            d = DIR_OF[(dx, dy)]
            tiles[w].turf = dmm.Atom("/turf/open/floor/plasteel")
            tiles[w].area = dmm.Atom(tin.apath)
            tiles[w].objs = [dmm.Atom("/obj/effect/turf_decal/delivery"),
                             dmm.Atom("/obj/structure/plasticflaps/opaque"),
                             dmm.Atom("/obj/machinery/door/window/%sleft" % DIRNAME[d],
                                      [("name", '"%s"' % CHUTE_NAME.get(name, name + " Delivery")),
                                       ("req_access_txt", '"%s"' % access)])]
            # the beacon on the flaps tile, as stock: the MULE drives in (bots pass flaps; the windoor only shuts the
            # inner edge) and the crate stays where it stops (2020 tg's unload asks the closed crate itself whether it
            # may step off, and a dense crate never may), so a beacon outside left the crate on the hall
            tiles[w].objs.insert(0, _atom(name, "delivery;dir=%d" % d, d))
            used |= {w, o, (w[0] + dx, w[1] + dy)}
            names.add(name)
            got.append("%s %d,%d (chute)" % (name, w[0], w[1]))
            continue
        # the department's doors out (any of its areas): onto a hall first, else onto any other room that isn't the
        # department's or maintenance (a service lobby), nearest the aim; the door tile often has the hall's area
        cands = []
        for p, t in tiles.items():
            if not t.has("/obj/machinery/door/airlock"):
                continue
            for dx, dy in N4:
                inside, outside = tiles.get((p[0] - dx, p[1] - dy)), tiles.get((p[0] + dx, p[1] + dy))
                if inside is None or outside is None or not _floor(inside) or not _floor(outside):
                    continue
                if not any(_match(inside.apath, q) for q in pats) or any(_match(outside.apath, q) for q in pats)                         or _owner(inside.apath) != name:
                    continue
                # maintenance last: the janitor's closet opens only onto it (as on stock Hippie)
                rank = 0 if outside.apath.startswith(HALL) else 2 if outside.apath.startswith("/area/maintenance") else 1
                far = abs(p[0] - aim[0]) + abs(p[1] - aim[1]) if aim else 0
                cands.append((rank, far, p, (dx, dy)))
        for _, _, p, d in sorted(cands):
            spot = _delivery_spot(m, p, d, used, mule_ok)
            if spot:
                break
        # a crowded maint corridor outside the only door (the janitor's closet on crew 80 seed 1, 2026-12-05): the
        # nearest clear tile of the outside area within 3 tiles, off the doorway's line, crate left on the beacon
        for _, _, p, d in ([] if spot else sorted(cands)):
            o = (p[0] + d[0], p[1] + d[1])
            near = []
            for ax in range(-3, 4):
                for ay in range(-3, 4):
                    b = (o[0] + ax, o[1] + ay)
                    tb = m.get(*b)
                    if b in used or (ax * d[1] == 0 and ay * d[0] == 0) or not _clear(tb)                             or tb.apath != m.get(*o).apath or _beside_door(m, b) or b not in mule_ok:
                        continue
                    near.append((abs(ax) + abs(ay), b))
            if near:
                spot = (min(near)[1], 0)
                break
        # every door opens into rooms a MULE can't open (crew 100 seed 7's bridge, inside command): the hall tile a
        # MULE reaches nearest the aim
        if not spot and aim is not None:
            hall_ = [p for p in mule_ok if tiles.get(p) is not None and tiles[p].apath.startswith(HALL)
                     and p not in used and _clear(tiles[p]) and not _beside_door(m, p)]
            if hall_:
                spot = (min(hall_, key=lambda p: (abs(p[0] - aim[0]) + abs(p[1] - aim[1]), p)), 0)
        if not spot:
            lack.append(name)
            continue
        (bx, by), dd = spot
        m.get(bx, by).objs.insert(0, _atom(name, "delivery" + (";dir=%d" % dd if dd else ""), dd))
        used.add((bx, by))
        names.add(name)
        got.append("%s %d,%d" % (name, bx, by))

    # home: under each mulebot, named its home_destination
    homes = []
    for p, t in sorted(tiles.items()):
        for o in t.objs:
            if not o.path.startswith(MULE):
                continue
            home = (o.get("home_destination") or "").strip('"')
            if not home or home in names:
                continue
            dd = 0
            for dx, dy in N4:
                q = tiles.get((p[0] + dx, p[1] + dy))
                if q is not None and q.apath == t.apath and _clear(q) and not q.has(MULE):
                    dd = DIR_OF[(dx, dy)]
                    break
            t.objs.insert(0, _atom(home, "delivery" + (";dir=%d" % dd if dd else ""), dd))
            used.add(p)
            names.add(home)
            homes.append("%s %d,%d" % (home, p[0], p[1]))

    # stamped patrol beacons whose next one is missing: chained to the others of their area group
    patrol_old = [b for b in beacons(m, z) if "patrol" in _codes(b[3])]
    pnames = {b[2] for b in patrol_old}
    broken = [b for b in patrol_old if _codes(b[3]).get("next_patrol") not in pnames]
    relinked = 0
    if broken:
        groups = {}
        for b in patrol_old:
            groups.setdefault(tiles[(b[0], b[1])].apath.split("/")[2] if tiles[(b[0], b[1])].apath.count("/") > 1
                              else tiles[(b[0], b[1])].apath, []).append(b)
        for g, bs in groups.items():
            if len(bs) < 2:
                continue
            bs = sorted(bs, key=lambda b: b[2])
            for i, b in enumerate(bs):
                if b not in broken:
                    continue
                nxt = bs[(i + 1) % len(bs)][2]
                for o in tiles[(b[0], b[1])].objs:
                    if o.path.startswith(BEACON) and (o.get("location") or "").strip('"') == b[2]:
                        o.vars = [(k, v) if k != "codes_txt" else (k, '"patrol;next_patrol=%s"' % nxt) for k, v in o.vars]
                        relinked += 1

    # the halls' patrol loop
    patrol = []
    if not any(_match(tiles[(b[0], b[1])].apath, "hallway") for b in patrol_old):
        hall = sorted(p for p, t in tiles.items() if t.apath.startswith(HALL) and _clear(t) and not _beside_door(m, p)
                      and p not in used)
        n = max(PATROL_MIN, min(PATROL_MAX, len(hall) // PATROL_PER))
        if len(hall) >= n:
            pts, far = _patrol_loop(m, hall, n)
            for i, p in enumerate(pts):
                nxt = "Hall %d" % ((i + 1) % len(pts) + 1)
                m.get(*p).objs.insert(0, dmm.Atom(BEACON, [("location", '"Hall %d"' % (i + 1)),
                                                           ("codes_txt", '"patrol;next_patrol=%s"' % nxt)]))
                used.add(p)
                patrol.append(p)
        else:
            far = 0
    else:
        far = 0
    log("nav beacons: %d delivery (%s)%s, %d mulebot homes (%s), %d hall patrol stops%s, %d stamped patrol beacons "
        "relinked" % (len(got), ", ".join(got) or "none",
                      (", none for " + ", ".join(lack)) if lack else "", len(homes), ", ".join(homes) or "none",
                      len(patrol), (" (%d links with no walk between)" % far) if far else "", relinked))
    return len(got), len(homes), len(patrol), relinked


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("map")
    ap.add_argument("--place", action="store_true")
    ap.add_argument("--out")
    a = ap.parse_args()
    m = dmm.read(a.map)
    if a.place:
        place(m)
        if a.out:
            dmm.write(m, a.out)
            print("wrote", a.out)
    for b in beacons(m):
        print("%3d,%3d  %-20s %s" % b)


if __name__ == "__main__":
    main()
