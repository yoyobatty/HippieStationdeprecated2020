"""Desks and hatches: a wall tile a working room shares with what it serves becomes a counter (reinforced table,
firelock, the owner's windoor on its side, by style shutters), as the stock maps serve the crew through their walls:
the kitchen's hatch onto the bar, the chemistry desk onto Medbay, the R&D desk, Robotics, the HoP, cargo's desks,
Atmospherics, Brig Control, the checkpoints.

crew 100 seed 7 f21: 7 counters, of them 2 against a wall, 3 inside one room; the stock maps 37-45 (about 15 of them
front desks between two places). The user 2026-11-26: "check how rooms and hallways and departments fit and join
together ... so we don't get patterns like chemistry tables opening into walls/useless rooms that players can't get".

Table from station/to_dmm.py COUNTERS (measured on 38 human stations, 2026-11-18), keyed by area here.

    python tools/mapforge/gen/learn/desks.py <dmm> [out.dmm]
    from gen.learn import desks; desks.fix(m, seed, log)     # build.py: after settle/density, before fixtures and nets
"""
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import corpus as CO, dmm, function as FN  # noqa: E402

N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))
DIR_NAME = {(0, 1): "north", (0, -1): "south", (1, 0): "east", (-1, 0): "west"}
HALL = "HALL"
# (owner area, what it may face in order: HALL, an area path (that area or below it), style, chance, tiles, access,
# name). DHALL of to_dmm.py is the department's corridor area here.
COUNTERS = [
    # (dept agents 2026-11-26, studies/dept_specs/*.md: the kitchen hatch and the hydroponics desk always, also onto the
    # service corridor; chemistry 8/8, Brig Control 7/7, the HoP 7/7; R&D onto a hall 8/8; department checkpoints get
    # glass onto their lobby, not a desk: only customs serves the hall)
    ("/area/crew_quarters/kitchen", ("/area/crew_quarters/bar", "/area/crew_quarters/cafeteria", HALL,
                                     "/area/crew_quarters"), "hatch", 1.0, (2, 4), "28", "Serving Hatch"),
    ("/area/hydroponics", (HALL, "/area/crew_quarters", "/area/crew_quarters/bar"), "desk", 1.0, (1, 2), "35",
     "Hydroponics Desk"),
    ("/area/hydroponics", ("/area/crew_quarters/kitchen",), "pass", 0.4, (1, 1), "35", "Hydroponics Window"),
    ("/area/medical/chemistry", ("/area/medical/medbay/lobby", "/area/medical/medbay/central", "/area/medical/medbay",
                                 HALL), "desk", 1.0, (2, 3), "33", "Chemistry Desk"),
    ("/area/security/warden", ("/area/security/brig", "/area/security", HALL), "secure", 1.0, (1, 2), "3",
     "Brig Control Desk"),
    ("/area/crew_quarters/heads/hop", (HALL,), "hop", 1.0, (1, 1), "57", "Head of Personnel's Desk"),
    ("/area/science/lab", (HALL, "/area/science", "/area/science/research"), "desk", 0.95, (1, 2), "7",
     "Research and Development Desk"),
    ("/area/science/robotics/lab", (HALL, "/area/science", "/area/science/research"), "desk", 0.75, (1, 2), "29",
     "Robotics Desk"),
    ("/area/medical/genetics", (HALL, "/area/medical/medbay/lobby", "/area/medical/medbay"), "desk", 0.35, (1, 1), "9",
     "Genetics Desk"),
    ("/area/quartermaster/office", (HALL, "/area/quartermaster"), "desk", 0.9, (1, 2), "31", "Cargo Desk"),
    ("/area/quartermaster/sorting", (HALL, "/area/quartermaster"), "desk", 0.75, (1, 1), "50", "Mail Desk"),
    ("/area/engine/atmos", (HALL,), "desk", 0.65, (1, 1), "24", "Atmospherics Desk"),
    ("/area/security/checkpoint/customs", (HALL,), "secure", 0.8, (1, 1), "63", "Customs Desk"),
    ("/area/security/checkpoint", (HALL,), "secure", 0.5, (1, 1), "63", "Security Checkpoint"),
]
WALL = ("/turf/closed/wall",)
PREFIX_OWNERS = ()


def _floor(t):
    return t is not None and t.tpath.startswith("/turf/open") and not t.tpath.startswith("/turf/open/space") \
        and not CO.solid(t) and not t.has("/obj/machinery/door")


def _wallish(t):
    return t is None or t.tpath.startswith("/turf/closed") or CO.solid(t)


def _matches(area, want, owner):
    if want == HALL:
        return area.startswith("/area/hallway/primary") or area.startswith("/area/hallway/secondary")
    if area == owner:
        return False
    # an area path: that area, or a room below it that isn't the owner's own kind (the department corridor
    # /area/medical/medbay is matched exactly, its rooms below it by their own entries)
    return area == want


UNDER = ("/obj/structure/cable", "/obj/machinery/atmospherics/pipe", "/obj/structure/disposalpipe")
SIDE_V = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}


def _hung(m):
    """wall tile -> [(floor tile, piece)] hung on it (a mounted piece on the floor beside it facing it)."""
    out = {}
    for (x, y, z), t in m.tiles.items():
        for o in t.objs:
            if CO.mounted(o):
                v = SIDE_V.get(CO.mount_side(o))
                if v:
                    out.setdefault((x + v[0], y + v[1]), []).append(((x, y), o))
    return out


def _shift(m, w, hung, along, doors):
    """Move what hangs on wall tile w one or two tiles along its wall (same facing, same offsets), each to a floor
    tile of its own area whose wall has nothing hung on it and isn't a door. True if w is left bare."""
    moves = []
    taken = set()
    face_only = os.environ.get("FN_KIT3", "0") != "0"
    for p, o in hung.get(w, []):
        v = (w[0] - p[0], w[1] - p[1])
        ok = None
        for k in (1, -1, 2, -2):
            q = (p[0] + k * along[0], p[1] + k * along[1])
            wq = (q[0] + v[0], q[1] + v[1])
            tq, twq = m.get(*q), m.get(*wq)
            if face_only:
                # (FN_KIT3) a wall has two faces: only a mount on this face takes it (the HoP's public wall had a
                # camera on each face and a light switch, and no counter went in: fn_security_command C3, r12)
                busy = any((wq[0] - p2[0], wq[1] - p2[1]) == v for p2, o2 in hung.get(wq, ())) or (wq, v) in taken
            else:
                busy = wq in hung or wq in taken
            if tq is None or twq is None or tq.apath != m.get(*p).apath or not _floor(tq) or busy                     or not twq.tpath.startswith(WALL) or wq in doors or q in doors                     or any(CO.mounted(x) and SIDE_V.get(CO.mount_side(x)) == v for x in tq.objs):
                continue
            ok = (q, wq)
            break
        if ok is None:
            return False
        moves.append((p, o, ok[0], ok[1]))
        taken.add((ok[1], v) if face_only else ok[1])
    for p, o, q, wq in moves:
        m.get(*p).objs = [x for x in m.get(*p).objs if x is not o]
        m.get(*q).objs.append(o)
        hung.setdefault(wq, []).append((q, o))
    hung.pop(w, None)
    return True


def spots(m, owner_tiles, owner, want, hung, doors):
    """[(wall tile, step toward the owner, along)] where a counter can go between the owner and a `want` place."""
    out = []
    seen = set()
    for p in owner_tiles:
        for dx, dy in N4:
            w = (p[0] + dx, p[1] + dy)
            if w in seen:
                continue
            tw = m.get(*w)
            if tw is None or not tw.tpath.startswith(WALL) or any(not o.path.startswith(UNDER) for o in tw.objs):
                continue
            q = (w[0] + dx, w[1] + dy)
            tq = m.get(*q)
            if not _floor(tq) or not _matches(tq.apath, want, owner):
                continue
            along = (dy, dx)
            if not all(_wallish(m.get(w[0] + s * along[0], w[1] + s * along[1])) for s in (1, -1)):
                continue
            if any((w[0] + ex, w[1] + ey) in doors for ex in (-1, 0, 1) for ey in (-1, 0, 1)):
                continue
            # someone stands on each side, neither a door's front; a dense piece on either side is counted (it is
            # moved elsewhere in its room when the counter goes there: the kitchen-bar wall was lined with the
            # kitchen's fridge and tables and the bar's vending machines, f21)
            if any((r[0] + ex, r[1] + ey) in doors for r in (p, q) for ex, ey in N4):
                continue
            block = [(r, o) for r in (p, q) for o in m.get(*r).objs if FN.is_dense(o)]
            if len(block) > 2:
                continue
            seen.add(w)
            out.append((w, (-dx, -dy), along, block))
    return out


def _clear(m, block, log=None):
    """Move each (tile, piece) to a spot in its own room (gen/learn/settle._spot: against a wall, walkable, reach
    kept). Returns the moves made, or None (and nothing moved) when one has nowhere to go."""
    import placestudy as PS
    import settle as ST
    moves = []
    for p, o in block:
        if o.path.startswith(ST.FIXED):
            break
        area = m.get(*p).apath
        F = next((F_ for a_, F_ in PS.pieces_of(m) if a_ == area and p in F_), None)
        if F is None:
            break
        doors = {(q[0] + dx, q[1] + dy) for q in F for dx, dy in N4 if PS._door(m.get(q[0] + dx, q[1] + dy))}
        spot = ST._spot(m, F, doors, p, o)
        if spot is None or spot == p:
            break
        t = m.get(*p)
        carry = [o] + ([i for i in t.objs if i.path.startswith("/obj/item") and not CO.mounted(i)]
                       if o.path.startswith(("/obj/structure/table", "/obj/structure/rack")) else [])
        t.objs = [i for i in t.objs if not any(i is c for c in carry)]
        m.get(*spot).objs.extend(carry)
        moves.append((p, spot, carry))
    else:
        return moves
    for p, spot, carry in reversed(moves):
        ts = m.get(*spot)
        ts.objs = [i for i in ts.objs if not any(i is c for c in carry)]
        m.get(*p).objs.extend(carry)
    return None


def counter_objs(style, step, name, acc, r):
    inn, out = DIR_NAME[step], DIR_NAME[(-step[0], -step[1])]
    objs = [dmm.Atom("/obj/structure/table/reinforced"), dmm.Atom("/obj/machinery/door/firedoor")]
    if style == "hatch":
        objs.append(dmm.Atom("/obj/machinery/door/poddoor/shutters/preopen", [("name", '"%s"' % name)]))
    elif style == "pass":
        objs.append(dmm.Atom("/obj/machinery/door/window/%sleft" % inn, [("name", '"%s"' % name), ("req_access_txt", '"%s"' % acc)]))
        objs.append(dmm.Atom("/obj/machinery/door/window/%sleft" % out, [("name", '"Kitchen Window"'), ("req_access_txt", '"28"')]))
    elif style in ("secure", "hop"):
        objs.append(dmm.Atom("/obj/machinery/door/window/brigdoor/%sleft" % inn, [("name", '"%s"' % name), ("req_access_txt", '"%s"' % acc)]))
        # the public side's window (the HoP's reception window, Brig Control's: stock 7/7), the HoP's privacy shutters
        objs.append(dmm.Atom("/obj/machinery/door/window/%sleft" % out, [("name", '"Reception Window"')]))
        if style == "hop":
            objs.append(dmm.Atom("/obj/machinery/door/poddoor/preopen", [("name", '"privacy shutters"')]))
    else:
        objs.append(dmm.Atom("/obj/machinery/door/window/%s%s" % (inn, r.choice(("left", "right"))),
                             [("name", '"%s"' % name), ("req_access_txt", '"%s"' % acc)]))
        if r.random() < 0.5:
            objs.append(dmm.Atom("/obj/machinery/door/poddoor/shutters/preopen", [("name", '"%s shutters"' % name.lower())]))
    if style == "hatch":
        if r.random() < 0.35:
            objs.append(dmm.Atom(r.choice(("/obj/item/reagent_containers/food/condiment/saltshaker",
                                           "/obj/item/storage/fancy/donut_box"))))
    elif r.random() < 0.45:
        objs.append(dmm.Atom(r.choice(("/obj/item/folder", "/obj/item/pen", "/obj/item/paper_bin", "/obj/item/folder/white"))))
    return objs


def _rehang_forced(m, w, step, oa, force, by_area, hung, doors):
    """(FN_KIT3) a forced owner's counter tile w whose face holds one movable mount (fn_security_command._clear_face:
    an air alarm, a light switch...) with nowhere along the wall to go: the mount hangs on another free wall face of
    the room. t8 crew 120 seed 4's HoP office had one wall tile onto the public hall clear of its door, and its air
    alarm hung there, so no desk and no queue (fn_security_command C3, stock 7/7, 2026-12-06)."""
    if os.environ.get("FN_KIT3", "0") == "0" or oa not in force:
        return False
    import fn_security_command as FSC
    stand = (w[0] + step[0], w[1] + step[1])
    if any(q != stand for q, _ in hung.get(w, ())):
        return False                    # something hangs on the wall's other face too
    if not FSC._clear_face(m, stand, w, by_area[oa], avoid=doors):
        return False
    hung.clear()
    hung.update(_hung(m))
    return True


# (FN_KIT3) owners whose desk every stock map has: they may move their door to make room for it
DOOR_SHIFT = ("/area/security/warden", "/area/crew_quarters/heads/hop", "/area/medical/chemistry", "/area/science/lab")


def _shift_door(m, by_area, oa, faces, hung, doors):
    """(FN_KIT3) no wall tile between the owner and a place it faces is clear of every door: move one door between
    them one tile along its wall (same two places, its fronts cleared), and see whether a counter spot opens. t9 crew 80
    seed 1 and crew 100 seed 7: Brig Control met the security hall along a 3-tile wall with its door in the middle, so
    no desk (fn_security_command S3, stock 7/7, 2026-12-06). Returns (want, spots) with the door moved, or None and
    nothing changed."""
    F = by_area[oa]
    for want in faces:
        for d in sorted(doors):
            td = m.get(*d)
            if td is None or not td.has("/obj/machinery/door/airlock"):
                continue
            for dx, dy in N4:
                pin, pout = (d[0] - dx, d[1] - dy), (d[0] + dx, d[1] + dy)
                tin, tout = m.get(*pin), m.get(*pout)
                if pin not in F or not _floor(tout) or not _matches(tout.apath, want, oa):
                    continue
                along = (dy, dx)
                for k in (1, -1):
                    d2 = (d[0] + k * along[0], d[1] + k * along[1])
                    t2 = m.get(*d2)
                    if t2 is None or not t2.tpath.startswith(WALL) or any(not o.path.startswith(UNDER) for o in t2.objs):
                        continue
                    if not _wallish(m.get(d2[0] + k * along[0], d2[1] + k * along[1])):
                        continue
                    p2, q2 = (d2[0] - dx, d2[1] - dy), (d2[0] + dx, d2[1] + dy)
                    tp2, tq2 = m.get(*p2), m.get(*q2)
                    if p2 not in F or not _floor(tq2) or not _matches(tq2.apath, want, oa):
                        continue
                    # never two doors side by side (a hall tile both open onto is fine: t9 crew 80's Brig Control door
                    # moved beside the perma brig's)
                    if any((d2[0] + ex, d2[1] + ey) in doors for ex, ey in N4 if (d2[0] + ex, d2[1] + ey) != d):
                        continue
                    block = [(r, o) for r in (p2, q2) for o in m.get(*r).objs if FN.is_dense(o)]
                    moved = _clear(m, block) if block else []
                    if moved is None:
                        continue
                    # the tiles a poster or sign on the new door's wall may move to along it (_shift), and hung
                    near = {(r[0] + j * along[0], r[1] + j * along[1]) for r in (p2, q2) for j in range(-2, 3)}
                    snap = [(t, t.turf, t.area, list(t.objs)) for t in [td, t2] + [m.get(*r) for r in sorted(near)
                                                                                    if m.get(*r) is not None]]
                    hung0 = {w_: list(v_) for w_, v_ in hung.items()}
                    keep_d = [o for o in td.objs if o.path.startswith(UNDER)]
                    door_objs = [o for o in td.objs if not o.path.startswith(UNDER)]
                    td.turf, t2.turf = t2.turf, td.turf
                    td.area, t2.area = t2.area, td.area
                    td.objs, t2.objs = keep_d, t2.objs + door_objs
                    doors.discard(d)
                    doors.add(d2)

                    def undo(d=d, d2=d2, snap=snap, moved=moved, hung0=hung0):
                        doors.discard(d2)
                        doors.add(d)
                        for t, tu, ar, ob in snap:
                            t.turf, t.area, t.objs = tu, ar, list(ob)
                        hung.clear()
                        hung.update(hung0)
                        for p_, spot_, carry_ in reversed(moved):
                            ts_ = m.get(*spot_)
                            ts_.objs = [i for i in ts_.objs if not any(i is c for c in carry_)]
                            m.get(*p_).objs.extend(carry_)
                    # what hung on the new door's wall moves along it (onto the old door's tile, now wall, if need be)
                    sp = spots(m, F, oa, want, hung, doors) if d2 not in hung or _shift(m, d2, hung, along, doors) \
                        else []
                    if sp:
                        return want, sp, "%s door %d,%d moved to %d,%d" % (oa.split("/")[-1], d[0], d[1], d2[0], d2[1]), undo
                    undo()
    return None


def fix(m, seed=1, log=print, force=()):
    """force: owners that get a counter onto `faces` even when a desk of theirs stands elsewhere (fn_security_command
    C3: the HoP's copied desk looked onto the command corridor, not the public hall)."""
    r = random.Random("desks|%s" % seed)
    by_area = {}
    for (x, y, z), t in m.tiles.items():
        if z == 1 and _floor(t):
            by_area.setdefault(t.apath, set()).add((x, y))
    doors = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has("/obj/machinery/door")}
    if os.environ.get("FN_KIT3", "0") != "0":
        # a hall's firedoor stands open: it doesn't keep a counter off the wall beside it (t7 crew 80: the one hall
        # firedoor by R&D's south wall left R&D no desk, stock 8/8 have one, 2026-12-06)
        doors = {p for p in doors if any(o.path.startswith("/obj/machinery/door") and not o.path.startswith(
            "/obj/machinery/door/firedoor") for o in m.get(*p).objs)}
    hung = _hung(m)
    made = []
    done_owner = set()
    for owner, faces, style, chance, (n_lo, n_hi), acc, name in COUNTERS:
        # the owner's own area (the kitchen's cold room and genetics' cloning lab took desks by prefix, f21); the
        # checkpoints are a family (customs, the department ones)
        owners = [a for a in by_area if a == owner or (owner in PREFIX_OWNERS and a.startswith(owner + "/"))]
        if not owners or r.random() > chance:
            continue
        for oa in owners:
            if (oa, faces) in done_owner:
                continue
            have = any(m.get(w[0] + dx, w[1] + dy) is not None and m.get(w[0] + dx, w[1] + dy).has("/obj/structure/table")
                       and m.get(w[0] + dx, w[1] + dy).has("/obj/machinery/door/window") and m.get(w[0] + dx, w[1] + dy).apath == oa
                       for w in by_area[oa] for dx, dy in N4)
            if have and style != "hatch" and oa not in force:
                continue                # its desk is already there (a learned room's own)
            got = None
            for want in faces:
                sp = spots(m, by_area[oa], oa, want, hung, doors)
                if sp:
                    got = (want, sp)
                    break
            undo = None
            if not got and os.environ.get("FN_KIT3", "0") != "0" and oa in DOOR_SHIFT:
                got = _shift_door(m, by_area, oa, faces, hung, doors)
                if got:
                    shifted, undo = got[2], got[3]
                    got = got[:2]
            if not got:
                continue
            want, sp = got
            cx = sum(s[0][0] for s in sp) / float(len(sp))
            cy = sum(s[0][1] for s in sp) / float(len(sp))
            # the fewest pieces in the way, then the middle of the shared wall (a counter in a corner has no room)
            sp.sort(key=lambda s: (len(s[3]) + (1 if s[0] in hung else 0), abs(s[0][0] - cx) + abs(s[0][1] - cy), s[0]))
            n = r.randint(n_lo, n_hi)
            placed = []
            for w, step, along, block in sp:
                if len(placed) >= n:
                    break
                # a run, or apart: never a tile beside one of another run's ends that isn't this run's
                if placed and not any(abs(w[0] - q[0]) + abs(w[1] - q[1]) == 1 for q in placed):
                    continue
                block = [(p_, o_) for p_, o_ in block if any(o_ is x for x in m.get(*p_).objs)]
                moved = _clear(m, block) if block else []
                carried = []
                if moved is None and oa in force and block and all(
                        o_.path.startswith("/obj/structure/table") and m.get(*p_).apath == oa for p_, o_ in block):
                    # (forced) the owner's own table behind the new counter goes, its papers and stamps onto the
                    # counter: the clerk stands where it stood (the HoP's office of r12 had no other spot for it)
                    for p_, o_ in block:
                        tp_ = m.get(*p_)
                        carried += [x for x in tp_.objs if x.path.startswith("/obj/item")]
                        tp_.objs = [x for x in tp_.objs if x is not o_ and not x.path.startswith("/obj/item")]
                    moved = []
                if moved is None:
                    continue            # a piece in the way with nowhere else in its room to go
                if w in hung and not _shift(m, w, hung, along, doors) and not _rehang_forced(m, w, step, oa, force, by_area,
                                                                                    hung, doors):
                    for p_, spot_, carry_ in reversed(moved):
                        ts_ = m.get(*spot_)
                        ts_.objs = [i for i in ts_.objs if not any(i is c for c in carry_)]
                        m.get(*p_).objs.extend(carry_)
                    continue            # a light or alarm on that wall with nowhere along it to go
                inner = m.get(w[0] + step[0], w[1] + step[1])
                t = m.get(*w)
                t.turf = dmm.Atom(inner.tpath)
                t.area = dmm.Atom(oa)
                t.objs = [o for o in t.objs if o.path.startswith(UNDER)] + counter_objs(style, step, name, acc, r) + carried
                doors.add(w)
                placed.append(w)
            if undo is not None:
                if placed:
                    log("desks: %s for its desk" % shifted)
                else:
                    undo()          # no counter after all: the door goes back
            if placed:
                done_owner.add((oa, faces))
                made.append("%s->%s x%d" % (oa.split("/")[-1], want.split("/")[-1] if want != HALL else "hall", len(placed)))
    log("desks: %d counters (%s)" % (len(made), ", ".join(made)))
    return len(made)


if __name__ == "__main__":
    m = dmm.read(sys.argv[1])
    fix(m, 1)
    if len(sys.argv) > 2:
        dmm.write(m, sys.argv[2])
