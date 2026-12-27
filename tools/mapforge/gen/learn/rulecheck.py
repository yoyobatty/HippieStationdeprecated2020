"""The mapper's rules the user fixed by hand on generated maps (rmd session f1_c80_s1, 2026-12-07), counted on any map,
so each has a stock bar from MetaStation, DeltaStation and Hippie's own station before the generator is changed.

    python tools/mapforge/gen/learn/rulecheck.py                    stock maps, one row per rule
    python tools/mapforge/gen/learn/rulecheck.py <a.dmm> [b.dmm..]  these maps beside the stock rows
    python tools/mapforge/gen/learn/rulecheck.py <a.dmm> --where RULE   the tiles that count for RULE

Rules (each a count; the stock rows are the bar):
  maint_floor    maintenance floor tiles that aren't plating (the user repainted 592)
  maint_vent     air vents and scrubbers on maintenance floor
  maint_fire     fire alarms and firelocks in maintenance
  maint_room2    maint rooms (4-60 tiles, 2+ wide) with a 2nd door onto the same place as another (side-by-side hatches)
  alarm_dupe     air alarms past one in a room piece under 60 tiles
  mount_dir      air and fire alarms whose dir doesn't face out of the wall they hang on
  switch_far     light switches more than 3 tiles from every door of their room
  hang_float     wall-hung pieces (sinks, mirrors, urinals, showers, toilets... gen/learn/wallhang.py) with no wall
                 or window on the side they hang on (the user 2026-12-07: "the sink and the mirrors just float")
  double_wall    wall pairs between two floors (floor, wall, wall, floor in a line) where one wall would do
  decal_loose    floor decals with no door, dense piece or other decal beside them (the "random" ones)
"""
import os
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import corpus as CO, dmm, kit  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
STOCK = {"Meta": "_maps/map_files/MetaStation/MetaStation.dmm", "Delta": "_maps/map_files/DeltaStation/DeltaStation2.dmm",
         "Hippie": "_maps/map_files/HippieStation/hippiestation.dmm"}
N4 = ((0, 1), (0, -1), (1, 0), (-1, 0))
SIDE_V = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}
OPP = {1: 2, 2: 1, 4: 8, 8: 4}
MAINT = "/area/maintenance"
DOOR = ("/obj/machinery/door/airlock", "/obj/machinery/door/window", "/obj/machinery/door/poddoor")
RULES = ("maint_floor", "maint_vent", "maint_fire", "maint_room2", "alarm_dupe", "mount_dir", "switch_far",
         "hang_float", "double_wall", "decal_loose")


def floor(t):
    return t is not None and t.tpath.startswith("/turf/open") and not t.tpath.startswith("/turf/open/space")


def wall(t):
    return t is not None and t.tpath.startswith("/turf/closed/wall")


def door(t):
    return t is not None and any(o.path.startswith(DOOR) for o in t.objs)


def maint(t):
    return t is not None and t.apath.startswith(MAINT)


def glass(t):
    return t is not None and any(o.path.startswith(("/obj/effect/spawner/structure/window", "/obj/structure/window",
                                                    "/obj/structure/grille")) for o in t.objs)


def pieces(m, keep, z=1):
    """Connected tiles that keep(t) holds, doors apart: [(set of (x, y))]."""
    left = {(x, y) for (x, y, zz), t in m.tiles.items() if zz == z and keep(t) and not door(t)}
    out = []
    while left:
        s = left.pop()
        comp, q = {s}, [s]
        while q:
            p = q.pop()
            for dx, dy in N4:
                n = (p[0] + dx, p[1] + dy)
                if n in left:
                    left.discard(n)
                    comp.add(n)
                    q.append(n)
        out.append(comp)
    return out


def doors_of(m, comp):
    return {(p[0] + dx, p[1] + dy) for p in comp for dx, dy in N4 if door(m.get(p[0] + dx, p[1] + dy))}


def wide(comp):
    """2+ wide somewhere: a 2x2 block of it (a corridor bend has one too, so the caller also caps the size)."""
    return any((x + 1, y) in comp and (x, y + 1) in comp and (x + 1, y + 1) in comp for x, y in comp)


def corridor(comp):
    """Most of it 1 wide: a maint corridor, not a room."""
    thin = sum(1 for x, y in comp if not (((x + 1, y) in comp or (x - 1, y) in comp) and
                                          ((x, y + 1) in comp or (x, y - 1) in comp)))
    return thin > 0.6 * len(comp)


def beyond(m, comp, d):
    """The floor tile past door d away from comp (None when it opens on nothing)."""
    for dx, dy in N4:
        if (d[0] - dx, d[1] - dy) in comp:
            t = m.get(d[0] + dx, d[1] + dy)
            if floor(t) and not door(t):
                return (d[0] + dx, d[1] + dy)
    return None


def door_groups(m, comp):
    """The room's doors grouped by the place each opens onto (that place's floor joined without passing the room or
    another door, within 40 steps): [([doors], place tiles)]."""
    ds = sorted(doors_of(m, comp))
    groups = []
    for d in ds:
        b = beyond(m, comp, d)
        if b is None:
            continue
        seen, q = {b}, [b]
        while q and len(seen) < 400:
            p = q.pop()
            for dx, dy in N4:
                n = (p[0] + dx, p[1] + dy)
                if n in seen or n in comp or abs(n[0] - b[0]) + abs(n[1] - b[1]) > 40:
                    continue
                t = m.get(*n)
                if floor(t) and not door(t) and not glass(t):
                    seen.add(n)
                    q.append(n)
        for g in groups:
            if g[1] & seen:
                g[0].append(d)
                break
        else:
            groups.append(([d], seen))
    return groups


def twin_doors(m, comp):
    """[(x, y, n)]: every door but the first of each side-by-side group (twin_groups). The user 2026-12-07: maint rooms
    with two hatches side by side onto one corridor kept one."""
    groups = door_groups(m, comp)
    out = []
    for g in twin_groups(groups):
        for d in g[1:]:
            out.append((d[0], d[1], len(g)))
    return out


def twin_groups(groups, near=4):
    """Doors onto one place that stand 2-4 tiles apart on the room's edge: the side-by-side hatches. Doors next to
    each other are a double door, doors further apart a room one walks through (stock Meta has 11 such rooms onto one
    corridor loop, Hippie 1: both normal)."""
    out = []
    for g, _ in groups:
        left = sorted(g)
        while left:
            c = [left.pop(0)]
            for d in list(left):
                if any(2 <= abs(d[0] - e[0]) + abs(d[1] - e[1]) <= near for e in c) and                         not any(abs(d[0] - e[0]) + abs(d[1] - e[1]) == 1 for e in c):
                    c.append(d)
                    left.remove(d)
            if len(c) > 1:
                out.append(c)
    return out


def check(m, z=1):
    """{rule: [(x, y, what)]}"""
    hits = defaultdict(list)
    T = {(x, y): t for (x, y, zz), t in m.tiles.items() if zz == z}
    for (x, y), t in T.items():
        if floor(t) and maint(t) and not door(t):
            if not t.tpath.startswith("/turf/open/floor/plating") and not t.tpath.startswith("/turf/open/floor/engine"):
                hits["maint_floor"].append((x, y, t.tpath))
            for o in t.objs:
                if o.path.startswith(("/obj/machinery/atmospherics/components/unary/vent_pump",
                                      "/obj/machinery/atmospherics/components/unary/vent_scrubber")):
                    hits["maint_vent"].append((x, y, o.path))
        if maint(t):
            for o in t.objs:
                if o.path.startswith(("/obj/machinery/firealarm", "/obj/machinery/door/firedoor")):
                    hits["maint_fire"].append((x, y, o.path))
    # maint rooms: maint floor shut in by walls, glass and doors (the corridors are long and thin)
    for comp in pieces(m, lambda t: floor(t) and maint(t) and not glass(t)):
        if 4 <= len(comp) <= 60 and wide(comp) and not corridor(comp):
            for x, y, n in twin_doors(m, comp):
                hits["maint_room2"].append((x, y, "%d tiles, %d doors onto one place" % (len(comp), n)))
    # air alarms in small room pieces (one area's connected floor)
    for comp in pieces(m, lambda t: floor(t) and not t.apath.startswith(("/area/space", "/area/hallway", MAINT))):
        if len(comp) >= 60:
            continue
        al = [(x, y) for x, y in comp for o in T[(x, y)].objs if o.path.startswith("/obj/machinery/airalarm")]
        area = T[next(iter(comp))].apath
        # an area's alarm may hang in another piece of the same area: count by area within reach of this piece
        for x, y in al[1:]:
            hits["alarm_dupe"].append((x, y, area))
    for (x, y), t in T.items():
        for o in t.objs:
            if o.path.startswith(("/obj/machinery/airalarm", "/obj/machinery/firealarm")) and CO.mounted(o):
                s = CO.mount_side(o)
                d = o.num("dir", 2) or 2
                if d != OPP[s]:
                    hits["mount_dir"].append((x, y, "%s on side %d dir %d" % (o.path, s, d)))
                elif d == OPP[s] and "mount_dir_stock" == "":
                    pass
                hits["_mount_dirs"].append((x, y, "%d->%d" % (s, d)))
    # light switches: distance to the nearest door of their room piece
    room_of = {}
    for comp in pieces(m, lambda t: floor(t) and not t.apath.startswith("/area/space")):
        for p in comp:
            room_of[p] = comp
    dcache = {}
    for (x, y), t in T.items():
        for o in t.objs:
            if o.path.startswith("/obj/machinery/light_switch"):
                comp = room_of.get((x, y))
                if not comp:
                    continue
                k = id(comp)
                if k not in dcache:
                    dcache[k] = doors_of(m, comp)
                ds = dcache[k]
                dist = min((abs(x - a) + abs(y - b) for a, b in ds), default=99)
                hits["_switch_dist"].append((x, y, dist))
                if dist > 3:
                    hits["switch_far"].append((x, y, "%d tiles from a door" % dist))
    # double walls: floor, wall, wall, floor in a line (both walls bare)
    for (x, y), t in T.items():
        if not wall(t) or t.objs:
            continue
        for dx, dy in ((1, 0), (0, 1)):
            w2 = T.get((x + dx, y + dy))
            if wall(w2) and not w2.objs and floor(T.get((x - dx, y - dy))) and floor(T.get((x + 2 * dx, y + 2 * dy))):
                hits["double_wall"].append((x, y, "with %d,%d" % (x + dx, y + dy)))
    # decals: alone on open floor, nothing beside that explains them
    decal = {(x, y) for (x, y), t in T.items() if floor(t) and any(o.path.startswith("/obj/effect/turf_decal") and
                                                                  "/tile/" not in o.path for o in t.objs)}
    for x, y in decal:
        near = False
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                if not dx and not dy:
                    continue
                n = T.get((x + dx, y + dy))
                if (x + dx, y + dy) in decal or door(n) or (n is not None and kit.dense(
                        [o for o in n.objs if o.path.startswith(("/obj/machinery", "/obj/structure"))])):
                    near = True
        if not near and not kit.dense([o for o in T[(x, y)].objs if o.path.startswith(("/obj/machinery", "/obj/structure"))]):
            hits["decal_loose"].append((x, y, "decal"))
    import wallhang as WH
    hits["hang_float"] = WH.floating(m, z)
    hits["_floor"] = [(0, 0, sum(1 for t in T.values() if floor(t)))]
    hits["_maint_floor_all"] = [(0, 0, sum(1 for t in T.values() if floor(t) and maint(t)))]
    return hits


def row(name, h):
    fl = h["_floor"][0][2]
    cells = ["%-14s %6d" % (name, fl)]
    for r in RULES:
        cells.append("%6d" % len(h[r]))
    sw = sorted(d for _, _, d in h["_switch_dist"])
    cells.append("  sw med %s" % (sw[len(sw) // 2] if sw else "-"))
    md = Counter(d for _, _, d in h["_mount_dirs"])
    cells.append("  alarm side->dir %s" % " ".join("%s:%d" % kv for kv in md.most_common(6)))
    return " ".join(cells)


def main(argv):
    where = None
    if "--where" in argv:
        i = argv.index("--where")
        where = argv[i + 1]
        argv = argv[:i] + argv[i + 2:]
    maps = [(os.path.basename(os.path.dirname(p)) + "/" + os.path.basename(p)[:12], p) for p in argv]
    if not maps or not where:
        maps = [(k, os.path.join(ROOT, v)) for k, v in STOCK.items()] + maps
    print("%-14s %6s %s" % ("map", "floor", " ".join("%6s" % r[:6] for r in RULES)))
    print("%-14s %6s %s" % ("", "", " ".join("%6s" % r[6:12] for r in RULES)))
    for name, p in maps:
        h = check(dmm.read(p))
        print(row(name, h))
        if where:
            for x, y, what in sorted(h[where], key=lambda v: (v[1], v[0])):
                print("   %d,%d %s" % (x, y, what))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
