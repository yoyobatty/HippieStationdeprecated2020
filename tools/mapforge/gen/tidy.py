"""The user's hand-fix rules from the rmd session on t10 crew 80 (data/mapforge/feedback/f1_c80_s1, 2026-12-07), as a
pass over a built map. Each rule is counted by gen/learn/rulecheck.py, with the stock maps beside it.

    python tools/mapforge/gen/tidy.py <in.dmm> [out.dmm]
    import tidy; tidy.fire(m, log)  (before fixtures.fire_alarms)  tidy.apply(m, log)  (before the last mounts.fix)

  plating    maintenance floor is plating, never plasteel (592 tiles repainted; wood dens and engine floors stay)
  fire       no firelocks or fire alarms in maintenance (a firelock on a maint door beside a hall goes too)
  doors      a maint room keeps one door onto each place it opens on (two hatches side by side onto one corridor: the
             user deleted the second of each pair)
  alarms     one air alarm an area; a second only in a separate piece of the area of 25+ tiles (the user deleted the
             dorm bedrooms' alarms and kept the common room's)
  facing     air and fire alarms face out of the wall they hang on (copied rooms kept their source's dir after a turn)
  switches   a light switch more than 3 tiles from every door of its room moves beside the nearest door
  hang       sinks, mirrors, urinals, showers, toilets... on a wall with the stock maps' offset (the user: "the sink and
             the mirrors just float"; gen/learn/wallhang.py)

Maint vents and scrubbers are left out where the air is laid (station/v6_station.air, MAINT_AIR).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "learn"))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", "station"))
from forge import corpus as CO, dmm  # noqa: E402
import rulecheck as RC  # noqa: E402

OPP = {1: 2, 2: 1, 4: 8, 8: 4}
MAINT = "/area/maintenance"


def plating(m, log=print):
    n = 0
    for (x, y, z), t in m.tiles.items():
        if z == 1 and RC.maint(t) and RC.floor(t) and t.tpath.startswith("/turf/open/floor/plasteel"):
            t.turf = dmm.Atom("/turf/open/floor/plating/airless" if "airless" in t.tpath else "/turf/open/floor/plating")
            n += 1
    log("tidy: %d maintenance floor tiles made plating" % n)
    return n


def fire(m, log=print):
    n = 0
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        here = RC.maint(t)
        side = any(RC.maint(m.get(x + dx, y + dy)) and RC.floor(m.get(x + dx, y + dy)) for dx, dy in RC.N4)
        keep = []
        for o in t.objs:
            if (o.path.startswith("/obj/machinery/door/firedoor") and (here or side)) or \
                    (o.path.startswith("/obj/machinery/firealarm") and here):
                n += 1
                continue
            keep.append(o)
        t.objs = keep
    log("tidy: %d firelocks and fire alarms taken out of maintenance" % n)
    return n


def _wall_turf(m, p):
    """The wall a door tile becomes: the wall beside it in its own line."""
    for dx, dy in RC.N4:
        t = m.get(p[0] + dx, p[1] + dy)
        if RC.wall(t):
            return t.tpath
    return "/turf/closed/wall"


def doors(m, log=print):
    n = 0
    for comp in RC.pieces(m, lambda t: RC.floor(t) and RC.maint(t) and not RC.glass(t)):
        if not (4 <= len(comp) <= 60 and RC.wide(comp) and not RC.corridor(comp)):
            continue
        cx = sum(p[0] for p in comp) / float(len(comp))
        cy = sum(p[1] for p in comp) / float(len(comp))
        # each group keeps the door nearest the room's middle (the user moved the kept hatch to the middle of its wall)
        for g in RC.twin_groups(RC.door_groups(m, comp)):
            g.sort(key=lambda d: ((d[0] - cx) ** 2 + (d[1] - cy) ** 2, d))
            for d in g[1:]:
                t = m.get(*d)
                t.objs = [o for o in t.objs if o.path.startswith(("/obj/structure/cable", "/obj/machinery/atmospherics/pipe"))]
                t.turf = dmm.Atom(_wall_turf(m, d))
                n += 1
    log("tidy: %d second doors of maint rooms walled up (one door onto each place)" % n)
    return n


def alarms(m, log=print):
    piece_of = {}
    for comp in RC.pieces(m, lambda t: RC.floor(t) and not t.apath.startswith(("/area/space", "/area/hallway", MAINT))):
        for p in comp:
            piece_of[p] = comp
    by_area = {}
    for (x, y, z), t in m.tiles.items():
        if z == 1 and (x, y) in piece_of:
            for o in t.objs:
                if o.path.startswith("/obj/machinery/airalarm"):
                    by_area.setdefault(t.apath, []).append(((x, y), o))
    n = 0
    for area, al in by_area.items():
        if len(al) < 2:
            continue
        al.sort(key=lambda a: (-len(piece_of[a[0]]), a[0]))
        kept = [id(piece_of[al[0][0]])]
        for p, o in al[1:]:
            comp = piece_of[p]
            if len(comp) >= 25 and id(comp) not in kept:
                kept.append(id(comp))
                continue
            m.get(*p).objs.remove(o)
            n += 1
    log("tidy: %d extra air alarms taken down (one an area, another only in a separate piece of 25+ tiles)" % n)
    return n


def facing(m, log=print):
    n = 0
    for (x, y, z), t in m.tiles.items():
        for o in t.objs:
            if o.path.startswith(("/obj/machinery/airalarm", "/obj/machinery/firealarm")) and CO.mounted(o):
                want = OPP[CO.mount_side(o)]
                if (o.num("dir", 2) or 2) != want:
                    o.vars = [(k, v) for k, v in o.vars if k != "dir"]
                    if want != 2:
                        o.vars.insert(0, ("dir", str(want)))
                    n += 1
    log("tidy: %d alarms turned to face out of their wall" % n)
    return n


def switches(m, log=print):
    import fixtures as FX
    import v6_station as V6
    room_of = {}
    for comp in RC.pieces(m, lambda t: RC.floor(t) and not t.apath.startswith("/area/space")):
        for p in comp:
            room_of[p] = comp
    n = 0
    for (x, y, z), t in list(m.tiles.items()):
        for o in list(t.objs):
            if not o.path.startswith("/obj/machinery/light_switch") or (x, y) not in room_of:
                continue
            comp = room_of[(x, y)]
            ds = RC.doors_of(m, comp)
            if not ds or min(abs(x - a) + abs(y - b) for a, b in ds) <= 3:
                continue
            faces = [f for f in FX._faces(m, comp, ds) if min(abs(f[0][0] - a) + abs(f[0][1] - b) for a, b in ds) <= 2]
            if not faces:
                continue
            p, d = min(faces, key=lambda f: (min(abs(f[0][0] - a) + abs(f[0][1] - b) for a, b in ds), f))
            t.objs.remove(o)
            extra = tuple((k, v) for k, v in o.vars if k not in ("dir", "pixel_x", "pixel_y"))
            V6.mount(m, p, d, "light_switch", extra)
            n += 1
    log("tidy: %d light switches moved beside their room's door" % n)
    return n


def hang(m, log=print):
    """Wall-hung pieces (gen/learn/wallhang.py) onto a wall: on their own tile if a wall side they use is there, else
    the nearest floor tile of their area within 3 steps that has one and holds no dense piece of the same kind."""
    import wallhang as WH
    n = moved = 0
    for x, y, path in WH.floating(m):
        t = m.get(x, y)
        o = next((a for a in t.objs if a.path.split("{")[0] == path and WH.rule(a.path)), None)
        if o is None:
            continue
        if WH.place(m, (x, y), o):
            n += 1
            continue
        best = None
        for dx in range(-3, 4):
            for dy in range(-3, 4):
                q = (x + dx, y + dy)
                u = m.get(*q)
                if not RC.floor(u) or RC.door(u) or u.apath != t.apath or u.has(path):
                    continue
                probe = dmm.Atom(o.path, list(o.vars))
                if WH.place(m, q, probe):
                    d = abs(dx) + abs(dy)
                    if best is None or d < best[0]:
                        best = (d, q, probe)
        if best:
            t.objs.remove(o)
            m.get(*best[1]).objs.append(best[2])
            moved += 1
    log("tidy: %d wall-hung pieces set on their wall, %d moved to the nearest wall" % (n, moved))
    return n + moved


def apply(m, log=print):
    """Every rule, late in the build (after the doors and networks are laid)."""
    plating(m, log)
    fire(m, log)
    doors(m, log)
    alarms(m, log)
    facing(m, log)
    switches(m, log)
    hang(m, log)


if __name__ == "__main__":
    m = dmm.read(sys.argv[1])
    apply(m)
    if len(sys.argv) > 2:
        dmm.write(m, sys.argv[2])
