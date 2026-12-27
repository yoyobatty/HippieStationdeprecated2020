"""The rooms' wall fixtures at the stock maps' coverage: an air alarm in every room, a fire alarm, a light switch and an
extinguisher cabinet in as many rooms as the stock maps have them, hung on a free wall face of the room at the stock
distance from its door (median 2-3 tiles), never two pieces on one wall face.

    python tools/mapforge/gen/learn/fixtures.py <dmm> [out.dmm]
    from gen.learn import fixtures; fixtures.fix(m, seed, log)    # build.py: before the networks (alarms want power)

crew 100 seed 7 f14, rooms of 15+ tiles with one: fire alarm 49% (stock 58-86%), light switch 52% (70-86%), extinguisher
22% (30-66%), air alarm 90% (96-100%); f22 camera 6% (stock 88-96%).
"""
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(HERE, "..", "..", "station"))
from forge import corpus as CO, dmm, kit  # noqa: E402
import placestudy as PS  # noqa: E402

N4 = PS.N4
SIDE = {(0, 1): 1, (0, -1): 2, (1, 0): 4, (-1, 0): 8}
# (kind for kit.MOUNT, path prefix to look for, share of rooms of 15+ tiles that have one: the stock maps' median,
# the door distance it hangs at)
WANT = (("airalarm", "/obj/machinery/airalarm", 1.0, 3), ("firealarm", "/obj/machinery/firealarm", 0.75, 3),
        ("light_switch", "/obj/machinery/light_switch", 0.75, 2), ("extinguisher", "/obj/structure/extinguisher_cabinet", 0.45, 3),
        # stock rooms of 15+ tiles with a camera: 88-96% (Hippie, Meta, Box, Delta); f22 6%: the AI saw nothing, and
        # the slime console acts only where a camera sees (bots_ai bot_camera_sees: slimes 0 fed every Bot Shift)
        ("camera", "/obj/machinery/camera", 0.92, 4))
MIN_TILES = 15


def _faces(m, F, doors):
    """(tile, side) wall faces of the room with nothing hung on that tile and nothing hung on the wall from behind."""
    out = []
    hung_walls = set()
    for (x, y, z), t in m.tiles.items():
        for o in t.objs:
            if CO.mounted(o):
                d = CO.mount_side(o)
                v = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}.get(d)
                if v:
                    hung_walls.add((x + v[0], y + v[1]))
    for p in F:
        t = m.get(*p)
        if any(CO.mounted(o) or o.path.startswith(("/obj/machinery/light", "/obj/machinery/power/apc")) for o in t.objs):
            continue
        if PS._door(t):
            continue
        for v, d in SIDE.items():
            w = (p[0] + v[0], p[1] + v[1])
            tw = m.get(*w)
            if tw is None or not tw.tpath.startswith("/turf/closed/wall") or tw.objs or w in hung_walls or w in doors:
                continue
            out.append((p, d))
    return out


def fix(m, seed=1, log=print):
    import v6_station as V6
    r = random.Random("fixtures|%s" % seed)
    by_area = {}
    for area, F in PS.pieces_of(m):
        if area in PS.CORRIDOR_AREAS:
            continue
        by_area.setdefault(area, []).append(F)
    added = {}
    cams = {}
    for area, pieces in sorted(by_area.items()):
        F = max(pieces, key=len)
        if sum(len(p) for p in pieces) < MIN_TILES:
            continue
        all_tiles = set().union(*pieces)
        doors = {(p[0] + dx, p[1] + dy) for p in F for dx, dy in N4 if PS._door(m.get(p[0] + dx, p[1] + dy))}
        if not doors:
            continue
        for kind, path, share, dist in WANT:
            if any(o.path.startswith(path) for p in all_tiles for o in m.get(*p).objs):
                continue
            if r.random() > share:
                continue
            faces = _faces(m, F, doors)
            if not faces:
                continue
            p, d = min(faces, key=lambda f: (abs(min(abs(f[0][0] - q[0]) + abs(f[0][1] - q[1]) for q in doors) - dist),
                                             r.random()))
            extra = ()
            if kind == "camera":
                import doordb as DD
                n_ = cams.get(area, 0) + 1
                cams[area] = n_
                extra = (("c_tag", '"%s%s"' % (DD.name_for(area), " %d" % n_ if n_ > 1 else "")),)
            V6.mount(m, p, d, kind, extra)
            added[kind] = added.get(kind, 0) + 1
    log("fixtures: %s hung where rooms lacked them (stock coverage)" % (
        ", ".join("%s %d" % kv for kv in sorted(added.items())) or "none"))
    return sum(added.values())


FIREDOOR = "/obj/machinery/door/firedoor"
FIREALARM = "/obj/machinery/firealarm"


def _air_open(t):
    """A tile air crosses: floor with no airlock, windoor or full window on it (closed doors and windows hold air, as
    CANATMOSPASS does in the engine)."""
    if t is None or not t.tpath or t.tpath.startswith(("/turf/closed", "/turf/open/space")):
        return False
    return not any(o.path.startswith(("/obj/machinery/door/airlock", "/obj/machinery/door/window",
                                      "/obj/structure/window/fulltile", "/obj/effect/spawner/structure/window",
                                      "/obj/structure/window/reinforced/fulltile", "/obj/structure/window/plasma/fulltile",
                                      "/obj/structure/window/shuttle")) or
                   (o.path.startswith("/obj/machinery/door/poddoor") and "preopen" not in o.path) for o in t.objs)


def _station(apath):
    from forge import parse
    g = parse.ST.group_of(apath or "")
    return g is not None and g not in ("shuttle", "solar") and not g.startswith("other:")         and not (apath or "").startswith("/area/space")


def fire_regions(m, z=1):
    """tg's firedoor_regions unit test (tg master b40eae95, code/modules/unit_tests/firedoor_regions.dm) on the map
    file: each region that air joins, closed in by firedoors, shut doors and walls, beside a firedoor, in a station
    area. [(start tile, tiles, has a fire alarm)]. The boot check (zone_check.dm mf_tg_checks) counts the same: stock
    Hippie 146 regions, 52 without an alarm; f53 50 and 38."""
    fd = {(x, y) for (x, y, zz), t in m.tiles.items() if zz == z and any(o.path.startswith(FIREDOOR) for o in t.objs)}
    seen = set()
    out = []
    for f in sorted(fd):
        for dx, dy in N4:
            s0 = (f[0] + dx, f[1] + dy)
            t0 = m.get(s0[0], s0[1], z)
            if s0 in seen or s0 in fd or not _air_open(t0) or not _station(t0.apath):
                continue
            if any(o.path.startswith(("/obj/machinery", "/obj/structure")) and kit.dense([o]) for o in t0.objs):
                continue
            reg, q = {s0}, [s0]
            while q and len(reg) < 6000:
                p = q.pop()
                for ex, ey in N4:
                    n = (p[0] + ex, p[1] + ey)
                    if n in reg or n in fd:
                        continue
                    if _air_open(m.get(n[0], n[1], z)):
                        reg.add(n)
                        q.append(n)
            seen |= reg
            alarm = any(o.path.startswith(FIREALARM) for p in reg for o in m.get(p[0], p[1], z).objs)
            out.append((s0, reg, alarm))
    return out


def _sign_faces(m, F, doors):
    """(tile, side, sign) for room tiles whose only wall piece is a sign, on a bare wall: the face a fire alarm may
    take when _faces finds none free."""
    out = []
    for p in F:
        t = m.get(*p)
        if PS._door(t):
            continue
        hung = [o for o in t.objs if CO.mounted(o) or o.path.startswith(("/obj/machinery/light",
                                                                           "/obj/machinery/power/apc"))]
        if len(hung) != 1 or not hung[0].path.startswith("/obj/structure/sign") or \
                hung[0].path.startswith("/obj/structure/sign/directions"):
            continue
        d = CO.mount_side(hung[0])
        v = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}[d]
        w = (p[0] + v[0], p[1] + v[1])
        tw = m.get(*w)
        if tw is None or not tw.tpath.startswith("/turf/closed/wall") or tw.objs or w in doors:
            continue
        out.append((p, d, hung[0]))
    return out


def fire_alarms(m, seed=1, log=print, min_tiles=6):
    """A fire alarm in each firedoor region of min_tiles or more that has none (tg's map test; stock Hippie leaves 36%
    of its regions without, the generator left 76%, f53 2026-12-05), hung on a free wall face of the region, nearest
    its middle."""
    import v6_station as V6
    r = random.Random("firealarms|%s" % seed)
    n = 0
    for s0, reg, alarm in fire_regions(m):
        if alarm or len(reg) < min_tiles:
            continue
        doors = {(p[0] + dx, p[1] + dy) for p in reg for dx, dy in N4 if PS._door(m.get(p[0] + dx, p[1] + dy))}
        faces = _faces(m, reg, doors)
        took = None
        if not faces:
            # no free face: one that holds a sign and nothing else gives it up, the alarm being the function (crew 80
            # n13: a hall stretch between two firelock lines, glass and doors down both sides, its three wall faces
            # two engineering signs and a light)
            sf = _sign_faces(m, reg, doors)
            if not sf:
                continue
            cx_ = sum(p[0] for p in reg) / float(len(reg))
            cy_ = sum(p[1] for p in reg) / float(len(reg))
            p, d, sign = min(sf, key=lambda f: ((f[0][0] - cx_) ** 2 + (f[0][1] - cy_) ** 2, r.random()))
            m.get(*p).objs.remove(sign)
            faces, took = [(p, d)], sign.path
        if took:
            log("fire alarms: took %s's face at %d,%d (no free wall face in the region)" % (took, faces[0][0][0],
                                                                                          faces[0][0][1]))
        cx = sum(p[0] for p in reg) / float(len(reg))
        cy = sum(p[1] for p in reg) / float(len(reg))
        p, d = min(faces, key=lambda f: ((f[0][0] - cx) ** 2 + (f[0][1] - cy) ** 2, r.random()))
        V6.mount(m, p, d, "firealarm", ())
        n += 1
    log("fire alarms: %d hung in firedoor regions that had none (tg firedoor_regions)" % n)
    return n


if __name__ == "__main__":
    m = dmm.read(sys.argv[1])
    if "--regions" in sys.argv:
        rs = fire_regions(m)
        print("%d firedoor regions, %d without a fire alarm" % (len(rs), sum(1 for r_ in rs if not r_[2])))
        sys.exit(0)
    fix(m)
    if len(sys.argv) > 2:
        dmm.write(m, sys.argv[2])
