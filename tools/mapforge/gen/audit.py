"""Does the station work? A function audit of a built station, room by room, each finding a count to drive to 0 (or
to the stock maps' own level):

    python tools/mapforge/gen/audit.py data/mapforge/gen_learn/gen_hub_c100_s7.dmm          # the counts
    python tools/mapforge/gen/audit.py <dmm> --list                                         # every finding
    python tools/mapforge/gen/audit.py <dmm> --rooms [engine]                               # room cards
    python tools/mapforge/gen/audit.py --stock                                              # the stock maps' counts
    from gen import audit; audit.audit(m) -> {finding: [(x, y, text)]}

The user 2026-11-26: "Focus on function. The generator missed a few airlocks having no path to them, wrong airlock
colour or type. Engineering has so many SMES that don't fit a purpose. ... ask what the purpose of each room and
placement of stuff does and iterate until it functionally makes sense."

Findings:
  dead_door    an airlock into a wall, at a corner or with its front blocked (gen/doorfix.py)
  plain_door   a nameless plain airlock left in a room's wall (gen/learn/doordb.py styles them)
  odd_door     an airlock of a style the human maps never give that room toward that side (a medical door into the
               armoury); maintenance hatches between two rooms
  unreached    a room no one reaches from the halls, access or not
  closed       a room the public uses on the human maps (lobby, bar, chapel, library, dorms) that needs access
  over_room    more of a machine in one room than any human room of its type has (roomdb.caps)
  over_type    more of a machine in all the rooms of a type than the typical human map has (5 SMES by the gravity
               generator)
  no_terminal  an SMES with no terminal facing it (stores nothing)
  no_apc       a room area with no APC (no power: dead machines, no light) or with two
  no_power_door an airlock on a tile of an area with no APC: it won't open (space's area is never powered)
  dark         a room (connected piece of an area, 6+ tiles) with no light fixture
  big          a multi-tile machine (the gravity generator's 3x3) over a door, a wall or a dense thing, or cutting
               its room's doors off from each other
  missing_room a room type every human station family has (all but one): telecomms' server room, the bridge...
  job_reach    a department's room its own jobs can't reach from the halls with their access (job_types access)
  orphan       a button, door timer or airlock controller whose id no other machine carries (does nothing)
  missing_kit  a room without the machines or lockers its type has in most human rooms (gen/essentials.py)
  missing_items the same for loose items (a box of contracts, a hand labeler): flavour, not counted as broken
  use          forge/function.py: a console facing a wall, a machine nobody can stand at, a scanner without its
               console, a chair for nothing
"""
import argparse
import os
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "learn"))
sys.path.insert(0, os.path.join(HERE, ".."))
from forge import corpus as CO, dmm  # noqa: E402

N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))
OPP = {1: 2, 2: 1, 4: 8, 8: 4}
DIRV = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}
DIRS_OF = {v: k for k, v in DIRV.items()}
STOCK = ("MetaStation/MetaStation.dmm", "BoxStation/BoxStation.dmm", "Deltastation/DeltaStation2.dmm",
         "HippieStation/hippiestation.dmm")
NOT_ROOM = ("/area/space", "/area/solar", "/area/shuttle", "/area/maintenance", "/area/hallway", "/area/centcom",
            "/area/lavaland", "/area/mine", "/area/ruin", "/area/holodeck")


def rooms_of(m):
    """{area: [floor tiles]} of the station's rooms (z 1)."""
    out = defaultdict(list)
    for (x, y, z), t in m.tiles.items():
        if z == 1 and t.tpath.startswith("/turf/open") and not t.tpath.startswith("/turf/open/space") \
                and not t.apath.startswith(NOT_ROOM) and not CO.solid(t):
            out[t.apath].append((x, y))
    return out


def audit(m, generated=True):
    import doorfix as DF
    import doordb as DD
    import roomdb as RDB
    out = defaultdict(list)
    for x, y, why in DF.dead(m):
        out["dead_door"].append((x, y, "%s %s" % (why, m.get(x, y).apath)))
    size = Counter(t.apath for t in m.tiles.values() if t.tpath.startswith("/turf/open"))
    for (x, y, z), t in m.tiles.items():
        a = next((o for o in t.objs if o.path.startswith(DD.AIRLOCK)), None)
        if z != 1 or a is None:
            continue
        s = DD.sides(m, x, y)
        if s is None:
            continue
        inner, ok, oa = DD.inner_outer(s[0], s[1], own=None if generated else t.apath, size=size if generated else None)
        if ok == "space" or DD.kind(inner) != "room":
            continue
        if a.path == DD.AIRLOCK and a.get("name") is None:
            out["plain_door"].append((x, y, "%s <-> %s" % (inner, oa)))
            continue
        if a.get("name") is not None and not generated:
            pass
        c = DD.lookup(inner, ok)
        c = Counter({st: n for st, n in c.items() if not DD.owned_elsewhere(st[0], inner)}) or c
        tot = sum(c.values())
        styles = {p for (p, k, v), n in c.items() if n >= DD.RARE * tot} or {c.most_common(1)[0][0][0]}
        if ok == "room":
            styles.add(DD._room_path(inner, ok)[0])     # a room's door to a room where humans only show maint doors
        if DD.owned_elsewhere(a.path, inner):
            out["odd_door"].append((x, y, "%s belongs to %s, not %s" % (a.path.replace(DD.AIRLOCK, ""),
                                                                      DD.model()["owner"][a.path], inner)))
            continue
        hatch = "/maintenance" in a.path
        if generated and DD.odd_style(m, x, y, a, s):
            # a style no human door between these two groups has (a medical "Cloning" door between art storage and an
            # emergency closet, f20/f21)
            out["odd_door"].append((x, y, "%s between %s and %s (no human door joins %s)" % (
                a.path.replace(DD.AIRLOCK, "") or "/", inner, oa, " | ".join(DD.door_pair(s)))))
            continue
        if hatch and ok == "room":
            out["odd_door"].append((x, y, "maint hatch between rooms %s | %s" % (inner, oa)))
        elif a.path not in styles and not hatch and not a.path.startswith(DD.ODD) and a.get("name") is not None \
                and not any(a.path.split("/glass")[0] == p.split("/glass")[0] for p in styles):
            out["odd_door"].append((x, y, "%s into %s from %s (human: %s)" % (
                a.path.replace(DD.AIRLOCK, "") or "/", inner, ok,
                ", ".join(sorted(p.replace(DD.AIRLOCK, "") or "/" for p in styles)))))
    # two plain walls meeting only at a corner, floor on the other diagonal (the user 2026-11-26: "walls need to join
    # without this stupid diagonal"); glass and doors at the corner are the stock maps' kind and not counted
    def _closed(t_):
        return t_ is not None and t_.tpath.startswith("/turf/closed")

    def _flr(t_):
        return t_ is not None and t_.tpath.startswith("/turf/open") and not t_.tpath.startswith("/turf/open/space") \
            and not t_.has("/obj/effect/spawner/structure/window") and not t_.has("/obj/structure/grille") \
            and not t_.has("/obj/machinery/door")
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        sq = [t, m.get(x + 1, y), m.get(x, y - 1), m.get(x + 1, y - 1)]
        if None in sq:
            continue
        if (_closed(sq[0]) and _closed(sq[3]) and _flr(sq[1]) and _flr(sq[2])) or \
                (_closed(sq[1]) and _closed(sq[2]) and _flr(sq[0]) and _flr(sq[3])):
            out["diagonal"].append((x, y, "two walls meet only at a corner"))
    # the disposal exit throws out into space: its line past the blast door open (seal_hull walled it, f46)
    from forge import function as FN
    dv_ = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}
    for (x, y, z), t in m.tiles.items():
        for o in t.objs:
            if z == 1 and o.path.startswith("/obj/machinery/mass_driver"):
                d_ = dv_.get(o.num("dir", 2), (0, -1))
                ahead = [m.get(x + d_[0] * k, y + d_[1] * k) for k in (1, 2, 3)]
                if any(q is None or q.tpath.startswith("/turf/closed") or any(
                        FN.is_dense(a) and not a.path.startswith("/obj/machinery/door") for a in q.objs) for q in ahead):
                    out["blocked_driver"].append((x, y, "%s: its throw line is walled or blocked" % (o.get("id") or "a mass driver")))
    # wall mounts on a wall: an APC, alarm, light or sign hangs on a side of its tile that is a wall (the user
    # 2026-11-26: "floating apc")
    import mounts as MO_
    for (x, y, o, s_) in MO_.floating(m):
        out["floating_mount"].append((x, y, "%s at %d,%d hangs on no wall" % (o.path, x, y)))
    # windows nobody looks through: no floor or door round them (the user 2026-11-26: "random windows ... in space")
    import walls as WL_
    for (x, y) in WL_.stray_glass(m):
        out["stray_window"].append((x, y, "a window with no floor or door round it"))
    # reach
    halls = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.apath.startswith("/area/hallway")
             and DD._walk(t)]
    free = DD.free_reach(m, halls)
    anyway = _reach_all(m, halls)
    R = rooms_of(m)
    for area, tiles in sorted(R.items()):
        if not any(p in anyway for p in tiles):
            out["unreached"].append(tiles[0] + ("%s (%d tiles)" % (area, len(tiles)),))
        elif DD.public(area) and not any(p in free for p in tiles):
            out["closed"].append(tiles[0] + ("%s needs access" % area,))
    # machines against the human caps: per room (connected piece of the area) and per type
    caps = RDB.caps()
    for area, tiles in sorted(R.items()):
        cp = caps.get(area, {})
        if not cp:
            continue
        tot = Counter()
        for piece in _pieces(tiles):
            c = Counter()
            for p in piece:
                for o in m.get(*p).objs:
                    f = RDB.family(o.path) if not CO.mounted(o) else None
                    if f:
                        c[f] += 1
            for f, n in c.items():
                if f in cp and n > cp[f][0]:
                    out["over_room"].append(piece[0] + ("%s: %d %s (human room at most %d)" % (
                        area, n, f.rsplit("/", 1)[-1], cp[f][0]),))
            tot.update(c)
        for f, n in tot.items():
            if f in cp and n > cp[f][1]:
                out["over_type"].append(tiles[0] + ("%s: %d %s in all (typical human map %d)" % (
                    area, n, f.rsplit("/", 1)[-1], cp[f][1]),))
    # power and light: an area with no APC has no power (its machines dead, its lights out); two APCs fight; a room
    # piece of 6+ tiles with no light fixture is dark
    apcs = Counter()
    for (x, y, z), t in m.tiles.items():
        if z == 1:
            apcs[t.apath] += sum(1 for o in t.objs if o.path.startswith("/obj/machinery/power/apc"))
    for area, tiles in sorted(R.items()):
        if apcs[area] == 0 and len(tiles) >= 4:
            out["no_apc"].append(tiles[0] + ("%s (%d tiles)" % (area, len(tiles)),))
        elif apcs[area] > 1:
            out["no_apc"].append(tiles[0] + ("%s has %d APCs" % (area, apcs[area]),))
        for piece in _pieces(tiles):
            if len(piece) >= 6 and not any(DD_lamp(o) for p in piece for o in m.get(*p).objs):
                out["dark"].append(piece[0] + ("%s piece of %d tiles, no light" % (area, len(piece)),))
    # airlocks with no power: on a tile of an area with no APC (space's area is never powered)
    for (x, y, z), t in m.tiles.items():
        if z == 1 and any(o.path.startswith("/obj/machinery/door/airlock") for o in t.objs) and apcs[t.apath] == 0                 and not t.apath.startswith(("/area/shuttle", "/area/engine/supermatter")):
            out["no_power_door"].append((x, y, "airlock in %s (no APC)" % t.apath))
    # linked pieces with no partner: a button, timer or controller whose id nothing else on the map carries
    ids = defaultdict(list)
    for (x, y, z), t in m.tiles.items():
        for o in t.objs:
            for k in ("id", "id_tag", "idSelf", "idDoor"):
                v = o.get(k)
                if v is not None and o.path.startswith("/obj/machinery"):
                    ids[v].append((x, y, o.path))
    for v, users in ids.items():
        if len(users) == 1 and users[0][2].startswith(("/obj/machinery/button", "/obj/machinery/door_timer",
                                                        "/obj/machinery/embedded_controller", "/obj/machinery/doorButtons")):
            x, y, path = users[0]
            out["orphan"].append((x, y, "%s id %s: nothing else has it" % (path.replace("/obj/machinery/", ""), v)))
    # SMES that store nothing
    for (x, y, z), t in m.tiles.items():
        if z == 1 and t.has("/obj/machinery/power/smes"):
            if not any(any(o.path.startswith("/obj/machinery/power/terminal") and o.num("dir", 2) == OPP[d]
                           for o in (m.get(x + v[0], y + v[1]).objs if m.get(x + v[0], y + v[1]) else ()))
                       for d, v in DIRV.items()):
                out["no_terminal"].append((x, y, t.apath))
    # kit
    try:
        import essentials as ES
        RS = ES.RS
        E = ES.table()
        for area, tiles in sorted(R.items()):
            if area not in E:
                continue
            have = {RS._family(o.path) for p in tiles for o in m.get(*p).objs}
            miss = [k["path"] for k in E[area]["kit"] if k["family"] not in have]
            # the work's machines and lockers apart from its loose items (a lawyer's box of contracts)
            mk = [p.rsplit("/", 1)[-1] for p in miss if not p.startswith("/obj/item")]
            mi = [p.rsplit("/", 1)[-1] for p in miss if p.startswith("/obj/item")]
            if mk:
                out["missing_kit"].append(tiles[0] + ("%s: %s" % (area, ", ".join(mk[:5])),))
            if mi:
                out["missing_items"].append(tiles[0] + ("%s: %s" % (area, ", ".join(mi[:5])),))
    except Exception as e:                     # noqa: BLE001 - no kit table: skip the finding
        out["missing_kit"].append((0, 0, "kit table failed: %s" % str(e)[:80]))
    from forge import function as FN
    for rule, p, text in FN.review(m):
        out["use"].append(p + ("%s: %s" % (rule, text),))
    for x, y, path, why in big_spots(m):
        out["big"].append((x, y, "%s %s" % (path.rsplit("/", 1)[-1], why)))
    # machines that find their partner within a range (the experimentor its console, oview 3)
    for a, b, rng in RANGE_LINKS:
        As = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has(a)]
        Bs = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has(b)]
        for p in As:
            if not any(max(abs(p[0] - q[0]), abs(p[1] - q[1])) <= rng for q in Bs):
                out["big"].append(p + ("%s with no %s within %d tiles" % (a.rsplit("/", 1)[-1], b.rsplit("/", 1)[-1], rng),))
    out["job_reach"] = job_reach(m, R)
    for a in must_have():
        if a not in R:
            out["missing_room"].append((0, 0, a))
    out["open_secure"] = open_secure(m)
    out["grid_split"] = grid_split(m) if generated else []
    out["dock_off_map"] = dock_off_map(m)
    out["work_kit"] = work_kit_missing(m)
    out["turret_panels"] = turret_panels_bad(m)
    out["foreign_vars"] = foreign_vars(m)
    out["aimless_emitters"] = aimless_emitters(m)
    out["density_hints"] = density_hints(m)
    out["out_of_reach"] = out_of_reach(m)
    return out


def work_kit_missing(m):
    """[(x, y, text)]: rooms without their work's own piece (essentials.WORK_KIT: the bar's Booze-O-Mat, the lab's
    console, a head's locker, the R&D server ...), by area across the map. 16 of 53 night builds had no R&D server and
    nothing failed (crew 80 n14: 0 research nodes in the Bot Shift, 2026-12-05)."""
    import essentials as ES
    have, first = set(), {}
    for (x, y, z), t in sorted(m.tiles.items()):
        if z != 1 or (t.apath not in ES.WORK_KIT and t.apath not in ES.WORK_COUNT):
            continue
        first.setdefault(t.apath, (x, y))
        for k in ES.WORK_KIT.get(t.apath, ()):
            if ES.kit_has(k, [o.path for o in t.objs]):
                have.add((t.apath, k))
    out = [first[a] + ("%s: no %s" % (a, k.replace("/obj/", "")),) for a in sorted(first) for k in ES.WORK_KIT.get(a, ())
           if (a, k) not in have]
    # the counted pieces on the whole station (ES.WORK_COUNT: the officers' lockers)
    n = Counter(o.path for (x, y, z), t in m.tiles.items() if z == 1 for o in t.objs)
    for a, counts in sorted(ES.WORK_COUNT.items()):
        for k, want in counts.items():
            if n[k] < want:
                out.append(first.get(a, (0, 0)) + ("%s: %d of %d %s" % (a, n[k], want, k.replace("/obj/", "")),))
    return out


def door_areas(m, log=print):
    """A door whose two sides are one room takes that room's area; a door between two rooms keeps its own. The n26 builds had
    25-27 doors each in their department's own area (/area/science, /area/security, the medbay) with one room's floor on both
    sides: the xenobiology pens' windoors, the prison cells' doors, virology's and surgery's inner doors, the bridge's. A slime
    in an open pen door was "loose in Science Division" and Security went for it (Bot Shift night25 crew 40). Stock Meta,
    Delta and Hippie have none. Firelocks count as doors (a firelock's area is its fire alarm's). Never into space's area: a blast
    door between two plating tiles outside the hull (crew 80) keeps its maintenance area and its power."""
    n = Counter()
    for (x, y, z), t in m.tiles.items():
        if not t.area or not t.tpath.startswith("/turf/open") or not t.has("/obj/machinery/door"):
            continue
        for (ax, ay), (bx, by) in (((x - 1, y), (x + 1, y)), ((x, y - 1), (x, y + 1))):
            a, b = m.get(ax, ay, z), m.get(bx, by, z)
            if a and b and a.area and b.area and a.apath == b.apath != t.apath \
                    and a.tpath.startswith("/turf/open") and b.tpath.startswith("/turf/open") \
                    and not a.tpath.startswith("/turf/open/space") and not a.apath.startswith("/area/space"):
                n[a.apath.rsplit("/", 1)[-1]] += 1
                t.area = dmm.Atom(a.apath)
                break
    if n:
        log("door areas: %d doors take the room on both sides: %s" % (
            sum(n.values()), ", ".join("%s x%d" % kv for kv in n.most_common(8))))
    return sum(n.values())


def sign_twins(m, log=print):
    """The same sign twice on touching tiles (side or corner, or one tile) keeps the first: stock Meta, Delta and Hippie
    have none (24, 24 and 14 pairs within 3 tiles), the n14 builds 1-4 each (two engineering signs on one 2-tile wall
    beside a 3-door entrance, two holy signs, two vacuum signs at a dock). Direction signs and posters are left alone."""
    seen = set()
    n = 0
    for (x, y, z), t in sorted(m.tiles.items()):
        for o in list(t.objs):
            if not o.path.startswith("/obj/structure/sign") or \
                    o.path.startswith(("/obj/structure/sign/directions", "/obj/structure/sign/poster")):
                continue
            if any((x + dx, y + dy, z, o.path) in seen for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
                t.objs.remove(o)
                n += 1
                continue
            seen.add((x, y, z, o.path))
    log("signs: %d twin signs taken off (the same sign on a touching tile)" % n)
    return n


def dock_off_map(m):
    """[(x, y, id)]: stationary docking ports whose rect (where the shuttle lands, 2020 tg return_ordered_turfs) runs
    past the map's edge. The game then keys the missing turfs as one null, the shuttle's and the port's turf lists
    differ in length and the shuttle never lands (crew 80 n12's escape dock, 2026-12-05; net.crop now keeps rects)."""
    st = os.path.join(HERE, "..", "station")
    if st not in sys.path:
        sys.path.insert(0, st)
    import to_dmm as T
    bad = []
    for (x, y, z), t in m.tiles.items():
        for o in t.objs:
            if z == 1 and o.path == "/obj/docking_port/stationary" and o.get("dir"):
                xa, ya, xb, yb = T.port_rect((x, y), int(o.get("dir")), int(o.get("width") or 1),
                                             int(o.get("dwidth") or 0), int(o.get("height") or 1),
                                             int(o.get("dheight") or 0))
                if min(xa, xb) < 1 or min(ya, yb) < 1 or max(xa, xb) > m.maxx or max(ya, yb) > m.maxy:
                    bad.append((x, y, (o.get("id") or "?").strip('"')))
    return bad


TURRET = "/obj/machinery/porta_turret"
TURRET_PANEL = "/obj/machinery/turretid"
AI_AREAS = "/area/ai_monitored/turret_protected/"
# stock Hippie's panels: name and access (65, the MiniSat's)
PANEL_NAMES = {"ai": ("AI Chamber turret control", None), "ai_upload": ("AI Upload turret control", None),
               "aisat_interior": ("Antechamber Turret Control", "65"), "aisat/atmos": ("Atmospherics Turret Control", "65"),
               "aisat/service": ("Service Bay Turret Control", "65"),
               "aisat/hallway": ("Chamber Hallway Turret Control", "65")}


def _turret_panels(m):
    """({area: turret count}, [(tile, panel, the area it works)]): a panel works its control_area, or its own area."""
    turrets = Counter(t.apath for t in m.tiles.values() if t.has(TURRET))
    panels = [(p, o, (o.get("control_area") or "").strip('"') or t.apath)
              for p, t in sorted(m.tiles.items()) for o in t.objs if o.path.startswith(TURRET_PANEL)]
    return turrets, panels


def turret_panels_bad(m):
    """[(x, y, why)]: stock Hippie and Meta have one turret panel for each area with turrets, each panel's area on the
    map. A panel for an area not on the map is a boot runtime ("Bad control_area path", portable_turret.dm): the MiniSat
    rooms come from stock Hippie with their wall panels, its hallway area does not (crew 80 and 100, every build since
    n5, 2026-12-05)."""
    turrets, panels = _turret_panels(m)
    areas = {t.apath for t in m.tiles.values()}
    bad = [(p[0], p[1], "%s works %s, not on the map" % ((o.get("name") or "?").strip('"'), a.rsplit("/", 1)[-1]))
           for p, o, a in panels if a not in areas]
    have = {a for _, _, a in panels}
    bad += [(0, 0, "%d turrets in %s, no panel" % (n, a.rsplit("/", 1)[-1])) for a, n in sorted(turrets.items())
            if a not in have]
    return bad


def turret_panels(m, log=print):
    """One turret panel for each area with turrets, as on stock: panels for an area with no turrets (or not on the map)
    come off, a second panel for one area comes off (the one outside the area stays, as stock hangs the upload's and
    the antechamber's), and an area with turrets and no panel (the AI upload, every n14 build) gets one on a free wall
    face by its door, outside it if there is one."""
    import fixtures as FX
    import placestudy as PS
    from forge import kit
    turrets, panels = _turret_panels(m)
    gone, kept = 0, set()
    for p, o, a in sorted(panels, key=lambda x: (m.get(*x[0]).apath == x[2], x[0])):
        if a in turrets and a not in kept:
            kept.add(a)
            continue
        m.get(*p).objs.remove(o)
        gone += 1
    hung = []
    for a in sorted(turrets):
        if a in kept:
            continue
        inside = {p for p, t in m.tiles.items() if t.apath == a}
        # the area's doors out: a door tile on its edge (tg doors take the room's area) or just past it
        edge = lambda p: any(m.get(p[0] + dx, p[1] + dy, p[2]) is not None and (p[0] + dx, p[1] + dy, p[2]) not in inside
                             and m.get(p[0] + dx, p[1] + dy, p[2]).tpath.startswith("/turf/open/floor") for dx, dy in PS.N4)
        doors = {p for p in inside if PS._door(m.get(*p)) and edge(p)}
        doors |= {q for p in inside for q in ((p[0] + dx, p[1] + dy, p[2]) for dx, dy in PS.N4)
                  if q not in inside and PS._door(m.get(*q))}
        near = lambda q: min([abs(q[0] - d[0]) + abs(q[1] - d[1]) for d in doors] or [99])
        out = {(p[0] + dx, p[1] + dy, p[2]) for p in doors for dx in range(-3, 4) for dy in range(-3, 4)}
        out = {q for q in out if q not in inside and m.get(*q) is not None and
               m.get(*q).tpath.startswith("/turf/open/floor") and
               not m.get(*q).apath.startswith(("/area/maintenance", "/area/space")) and m.get(*q).apath not in turrets}
        faces = []
        for F in (out, {p for p in inside if m.get(*p).tpath.startswith("/turf/open/floor")}):
            if not faces:
                faces = FX._faces(m, sorted(F), {d[:2] for d in doors} | doors)
            faces = [f for f in faces if not m.get(*f[0]).has("/obj/machinery/camera")] or faces
        if not faces:
            log("turret panels: no wall face for %s's panel" % a)
            continue
        q, d = min(faces, key=lambda f: (near(f[0]), f[0]))
        dd, px, py = kit.MOUNT["button"][d]
        name, acc = PANEL_NAMES.get(a[len(AI_AREAS):], ("%s turret control" % a.rsplit("/", 1)[-1], None))
        vs = [("name", '"%s"' % name), ("control_area", '"%s"' % a)] + ([("req_access_txt", '"%s"' % acc)] if acc else [])
        vs += [(k, str(v)) for k, v in (("pixel_x", px), ("pixel_y", py)) if v is not None]
        m.get(*q).objs.append(dmm.Atom(TURRET_PANEL, vs))
        hung.append("%s at %d,%d" % (a.rsplit("/", 1)[-1], q[0], q[1]))
    log("turret panels: %d taken off (no turrets in their area, or a second panel), hung %s" % (gone, hung or "none"))
    return gone, hung

# map vars of later tg that this 2020 code doesn't define, from rooms copied off newer maps: a runtime at load each
# ("Undefined variable", crew 120's AI chamber in every build n11-n16, the only two in 300 rounds' runtime.logs)
FOREIGN_VARS = {"/obj/machinery/door/poddoor": {"id_tag": "id"}, "/obj/machinery/turretid": {"check_synth": None}}


def _access_defined():
    import re
    return {int(v) for v in re.findall(r"#define\s+ACCESS_\w+\s+(\d+)", open(os.path.join(
        CO.ROOT, "code", "__DEFINES", "access.dm"), encoding="utf-8", errors="replace").read())}


def foreign_vars(m):
    """[(x, y, what)]: vars this code doesn't define (FOREIGN_VARS), and req_access lists that name an access number
    it doesn't define (the same chamber's turret panel: list(75), so nobody could use it)."""
    acc = _access_defined()
    out = []
    for (x, y, z), t in sorted(m.tiles.items()):
        for o in t.objs:
            for pre, names in FOREIGN_VARS.items():
                if o.path.startswith(pre):
                    out += [(x, y, "%s %s" % (o.path.rsplit("/", 1)[-1], k)) for k, _ in o.vars if k in names]
            ra = o.get("req_access")
            if ra and ra.startswith("list("):
                nums = [int(n) for n in ra[5:-1].replace(" ", "").split(",") if n.isdigit()]
                if any(n not in acc for n in nums):
                    out.append((x, y, "%s req_access %s" % (o.path.rsplit("/", 1)[-1], ra)))
    return out


def fix_foreign_vars(m, log=print):
    """FOREIGN_VARS renamed (poddoor id_tag is 2020's id, so its button still finds it) or dropped, and a req_access
    list with an undefined access number dropped (the type's own access applies)."""
    acc = _access_defined()
    n = 0
    for t in m.tiles.values():
        for o in t.objs:
            names = next((v for pre, v in FOREIGN_VARS.items() if o.path.startswith(pre)), {})
            new = []
            for k, v in o.vars:
                if k in names:
                    n += 1
                    if names[k] and not any(k2 == names[k] for k2, _ in o.vars):
                        new.append((names[k], v))
                    continue
                if k == "req_access" and v.startswith("list(") and any(
                        int(x) not in acc for x in v[5:-1].replace(" ", "").split(",") if x.isdigit()):
                    n += 1
                    continue
                new.append((k, v))
            o.vars = new
    log("map vars: %d vars this code doesn't define renamed or dropped" % n)
    return n


EMITTER = "/obj/machinery/power/emitter"
BEAM_TARGETS = ("/obj/structure/reflector", "/obj/machinery/field/generator", "/obj/machinery/power/supermatter_crystal")
BEAM_PASSES = ("/obj/structure/table", "/obj/structure/rack", "/obj/structure/window", "/obj/structure/grille",
               "/obj/effect/spawner/structure/window", "/obj/machinery/door/window", "/obj/structure/railing")


def _beam_hits(m, p, d, reach=30):
    """What an emitter at p facing d hits first: a path, "wall" or None (an emitter's beam passes tables, racks, glass
    and grilles: PASSTABLE | PASSGLASS | PASSGRILLE)."""
    v = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}[d]
    x, y = p[0], p[1]
    for _ in range(reach):
        x, y = x + v[0], y + v[1]
        t = m.get(x, y)
        if t is None:
            return None
        if t.tpath.startswith("/turf/closed"):
            return "wall"
        for o in t.objs:
            if o.path.startswith(BEAM_TARGETS):
                return o.path
        dense = [o for o in t.objs if not o.path.startswith(BEAM_PASSES)]
        from forge import kit
        if kit.dense(dense):
            return next(o.path for o in dense if kit.dense([o]))
    return None


def aimless_emitters(m):
    """[(x, y, what it hits)]: welded emitters whose beam meets no reflector, field generator or crystal first. Stock
    Hippie and Meta have none (their 10 hit a reflector or a field generator); crew 120 had one in engineering storage
    aimed through a rack at a fuel tank, and an engineer firing up "the engine's" emitters (BOT_SM_REACH 22 tiles) set
    the tank off: 3 breaches, an engineer dead (Bot Shift n16, 2026-12-05)."""
    out = []
    for (x, y, z), t in sorted(m.tiles.items()):
        for o in t.objs:
            if o.path == EMITTER + "/anchored" or (o.path.startswith(EMITTER) and o.get("anchored") == "1"):
                hit = _beam_hits(m, (x, y), int(o.get("dir") or 2))
                if not (hit and hit.startswith(BEAM_TARGETS)):
                    out.append((x, y, hit or "nothing"))
    return out


def unweld_aimless(m, log=print):
    """Each aimless welded emitter becomes a loose spare (stock keeps its spares loose: Hippie 6, Meta 4)."""
    n = 0
    bad = {(x, y) for x, y, _ in aimless_emitters(m)}
    for (x, y, z), t in m.tiles.items():
        if (x, y) not in bad:
            continue
        for o in t.objs:
            if o.path.startswith(EMITTER):
                o.path = EMITTER
                o.vars = [kv for kv in o.vars if kv[0] not in ("state", "anchored")]
                n += 1
    log("emitters: %d welded emitters aimed at no reflector, field generator or crystal made loose spares" % n)
    return n

def density_hints(m):
    """[(x, y, path)]: "density = 1" on a type that starts open in the game (smoothing.txt's dense list): forge/alias.py
    adds it to rooms imported from later maps as a hint for the generator's own reasoning, and it was written out. The
    game takes it: holopads, wall telescreens and buttons that block their tile, "open" shutters that block a doorway
    (n16: 8-12 a map, among them crew 100's AI core shutters). Stock Hippie and Meta set none."""
    from forge import kit
    dense = kit.dense_types() or set()
    return [(x, y, o.path) for (x, y, z), t in sorted(m.tiles.items()) for o in t.objs
            if o.path.startswith(("/obj/machinery", "/obj/structure")) and (o.get("density") or "").strip() in ("1", "TRUE")
            and o.path not in dense]


def strip_density_hints(m, log=print):
    bad = {(x, y, p) for x, y, p in density_hints(m)}
    n = 0
    for (x, y, z), t in m.tiles.items():
        for o in t.objs:
            if (x, y, o.path) in bad:
                o.vars = [kv for kv in o.vars if kv[0] != "density"]
                n += 1
    log("density: %d density = 1 hints taken off types that start open (holopads, shutters, wall screens)" % n)
    return n

# what stops somebody with only an assistant's access walking on (besides walls and doors it can't open)
NO_WALK = ("/obj/structure/window", "/obj/effect/spawner/structure", "/obj/structure/grille", "/obj/machinery/door/poddoor",
           "/obj/structure/falsewall")


def grid_split(m):
    """APCs on a cable net of 3 or more APCs apart from the main grid (the net with the most), read as the game links
    the finished map's cables (cable_nets.py). One or two APCs on their own SMES are stock (Meta: the AI core and the
    gravity generator; ours: the satellite's rooms, a solar room). Crew 120 n11 had 39 APCs of medical, science and the
    dorms on one solar SMES, cut off where the grid ran across a maintenance SMES and its terminal (2026-12-05)."""
    import cable_nets as PN
    nets_ = sorted(PN.nets(m)[0].values(), key=lambda v: -len(v["apcs"]))
    return [(x, y, a) for v in nets_[1:] if len(v["apcs"]) >= 3 for (x, y, a) in v["apcs"]]


def open_secure(m):
    """[(x, y, text)]: rooms the stock maps always lock from the halls and maint (doordb.LOCKED: telecomms, the AI's,
    the heads' offices, the bridge, the armory...) that somebody with only an assistant's access walks into from the
    primary halls, through floor and airlocks or windoors that ask for nothing it has (maintenance's 12 counts). Crew
    80 n10's telecomms server room was open from fore maint by a no-access maintenance door, crew 120's telecomms
    control room likewise, crew 100's Captain's Quarters by a plain airlock from the central hall (2026-12-05). Stock
    Meta has none; stock Hippie its bridge meeting room's maintenance door."""
    import doordb as DD
    from collections import deque
    acc = set(job_access().get("assistant", set())) | {12}

    def walk(t):
        if t is None or not t.tpath.startswith("/turf/open") or t.apath.startswith("/area/space"):
            return False
        if any(o.path.startswith(NO_WALK) for o in t.objs):
            return False
        d = next((o for o in t.objs if o.path.startswith(("/obj/machinery/door/airlock", "/obj/machinery/door/window"))), None)
        if d is None:
            return True
        ra = (d.get("req_access_txt") or "").strip('"')
        ro = (d.get("req_one_access_txt") or "").strip('"')
        need = [int(v) for v in ra.replace(" ", "").split(";") if v.strip().isdigit() and int(v) != 0]
        one = [int(v) for v in ro.replace(" ", "").split(";") if v.strip().isdigit() and int(v) != 0]
        return all(n in acc for n in need) and (not one or any(n in acc for n in one))

    start = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.apath.startswith("/area/hallway/primary") and walk(t)]
    seen, q = set(start), deque(start)
    while q:
        p = q.popleft()
        for dx, dy in N4:
            n = (p[0] + dx, p[1] + dy)
            if n not in seen and walk(m.get(*n)):
                seen.add(n)
                q.append(n)
    found = {}
    for p in sorted(seen):
        t = m.get(*p)
        if t.apath.startswith(DD.LOCKED) and not t.has("/obj/machinery/door") and t.apath not in found:
            found[t.apath] = p
    return [(p[0], p[1], a) for a, p in sorted(found.items())]


REACH_SPARE = 2     # pieces out of reach outside maint a build may keep: stock Meta has 1 (Hydroponics' wardrobe)


def out_of_reach(m):
    """Machines and consoles no hand reaches (forge/function.py review() "hand": no tile beside it that anyone walks
    to, nor a diagonal one past a corner a hand crosses), outside maintenance: [(x, y, what)]. Stock Hippie has 5,
    all in its abandoned maint bar (/area/crew_quarters/bar/maint), and Meta 1; the generator's late reach pass
    (reach_pieces) leaves 0-1 on the n17 maps, bar what tonight's other fixes took."""
    from forge import function as FN
    v = FN.View(m)
    out = []
    for r in FN.review(m):
        if r[0] != "hand":
            continue
        a = v.area(r[1][:2])
        if "/maintenance" in a or a.endswith("/maint"):
            continue
        out.append((r[1][0], r[1][1], "%s in %s" % (r[2].split(":")[0], a.rsplit("/", 1)[-1])))
    return out


def function_checks(out):
    """The audit's findings a working station can't have, as gate checks (kind hard): must-have rooms (less the ones
    no department plan builds), dead and unpowered airlocks, multi-tile machines over doors, public rooms shut."""
    import floorplan as FP
    miss = [x[2] for x in out.get("missing_room", []) if not any(w in x[2] for w in FP.NOT_MUST)
            or x[2] in ("/area/tcommsat/server", "/area/ai_monitored/turret_protected/ai")]
    rows = [("function: rooms", miss), ("function: doors", [x[2] for x in out.get("dead_door", [])]
                                         + [x[2] for x in out.get("no_power_door", [])]),
            ("function: big machines", [x[2] for x in out.get("big", [])] + [x[2] for x in out.get("blocked_driver", [])]),
            ("function: public rooms", [x[2] for x in out.get("closed", [])]),
            ("function: wall joins", ["%d,%d" % (x[0], x[1]) for x in out.get("diagonal", [])]
                                     + ["window %d,%d" % (x[0], x[1]) for x in out.get("stray_window", [])]),
            ("function: wall mounts", [x[2] for x in out.get("floating_mount", [])]),
            ("function: secure rooms", ["%s %d,%d" % (x[2], x[0], x[1]) for x in out.get("open_secure", [])]),
            ("function: one grid", ["%s %d,%d" % (x[2], x[0], x[1]) for x in out.get("grid_split", [])]),
            ("function: docks on the map", ["%s %d,%d" % (x[2], x[0], x[1]) for x in out.get("dock_off_map", [])]),
            ("function: work kit", [x[2] for x in out.get("work_kit", [])]),
            ("function: turret panels", [x[2] for x in out.get("turret_panels", [])]),
            ("function: map vars", ["%s at %d,%d" % (x[2], x[0], x[1]) for x in out.get("foreign_vars", [])]),
            ("function: emitters aimed", ["%d,%d hits %s" % x for x in out.get("aimless_emitters", [])]),
            ("function: density as coded", ["%s at %d,%d" % (x[2].rsplit("/", 1)[-1], x[0], x[1])
                                             for x in out.get("density_hints", [])]),
            ("function: in reach", ["%s at %d,%d" % (x[2], x[0], x[1]) for x in out.get("out_of_reach", [])]
             if len(out.get("out_of_reach", [])) > REACH_SPARE else [])]
    return [dict(kind="hard", name=n, ok=not v, value=len(v), detail="; ".join(v[:6]) or "none") for n, v in rows]


_MUST = None


def must_have():
    """The room types every human station family has but one (roomdb): telecomms' server room, the bridge, the
    brig, chemistry... (crew 100 seed 7 lost its telecomms server room and no request went through, 2026-11-26)."""
    global _MUST
    if _MUST is None:
        import roomdb as RDB
        fams, allf = defaultdict(set), set()
        for r in RDB.rooms():
            fams[r["area"]].add(r["family"])
            allf.add(r["family"])
        _MUST = sorted(a for a, f in fams.items() if len(f) >= len(allf) - 1)
    return _MUST


# lockers and vendors only: dispensers are work (trimming engineering's second tank dispenser took the engine block's
# plasma one and the engineers never started the supermatter, Bot Shift f7, 2026-11-26)
TRIM = ("/obj/structure/closet", "/obj/machinery/vending")


def _vestibules(m, most=12):
    """(FN_KIT3) tiles of the small walled pieces that hold a shower: decontamination vestibules, whose bio suit closets
    trim keeps. Virology's room type has 1 virology bio closet at most on the stock maps (the lab's), and the vestibule
    is the same area: t9 crew 80 and 100 lost both vestibule closets to a third one in the lab (on a lab shower's tile,
    so the shower-first order didn't save them) and virology read as having no airlock (fn_medical viro_airlock,
    2026-12-06). Stock vestibules hold 2 suit closets 1-3 tiles from their shower."""
    out, seen = set(), set()
    for (x, y, z), t in m.tiles.items():
        if z != 1 or (x, y) in seen or not t.has("/obj/machinery/shower"):
            continue
        a = t.apath
        piece, todo = {(x, y)}, [(x, y)]
        while todo and len(piece) <= most:
            p = todo.pop()
            for dx, dy in N4:
                q = (p[0] + dx, p[1] + dy)
                tq = m.get(q[0], q[1], 1)
                if q in piece or tq is None or tq.apath != a or not tq.tpath.startswith("/turf/open") or                         tq.has("/obj/machinery/door"):
                    continue
                piece.add(q)
                todo.append(q)
        seen |= piece
        if len(piece) <= most:
            out |= piece
    return out


def trim(m, learned=(), log=print):
    """Lockers, vendors and dispensers past what a typical human map has of them in a room type (roomdb.caps), taken
    off the tiles the dressing passes furnished first (the learned rooms' own last): the engine room's walkway got
    radiation and fire closets on top of the learned engine room's (6 and 5 against 3, crew 100 seed 7, 2026-11-26).
    Disposal bins stay (their pipes are laid)."""
    import roomdb as RDB
    caps = RDB.caps()
    learned = set(learned)
    gone = Counter()
    have = defaultdict(list)
    vest = _vestibules(m) if os.environ.get("FN_KIT3", "0") != "0" else set()
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        for o in t.objs:
            if (x, y) in vest and o.path.startswith("/obj/structure/closet/l3closet"):
                continue        # a decontamination vestibule's suits
            if o.path.startswith(TRIM) and not CO.mounted(o):
                f = RDB.family(o.path)
                if f:
                    have[(t.apath, f)].append(((x, y) in learned, (x, y), o))
    # FN_KIT3: lockers beside a shower are a decontamination airlock's suits (virology's vestibule lost both of its
    # bio closets to the trim on all four crews of t7, so it no longer read as an airlock, 2026-12-06): trimmed last
    kit3 = os.environ.get("FN_KIT3", "0") != "0"

    def by_shower(p):
        if not kit3:
            return False
        a = m.get(*p).apath
        return any((q := m.get(p[0] + dx, p[1] + dy, 1)) is not None and q.apath == a and q.has("/obj/machinery/shower")
                   for dx in range(-2, 3) for dy in range(-2, 3))
    for (area, f), lst in have.items():
        cap = caps.get(area, {}).get(f)
        if not cap or len(lst) <= cap[1]:
            continue
        lst.sort(key=lambda e: (e[0], by_shower(e[1]), e[1]))          # dressing's first
        for _, p, o in lst[:len(lst) - cap[1]]:
            t = m.get(*p)
            if o in t.objs:
                t.objs.remove(o)
                gone[f.rsplit("/", 1)[-1]] += 1
    log("trim: %d lockers, vendors and dispensers past their room type's typical count taken out (%s)" % (
        sum(gone.values()), ", ".join("%s %d" % kv for kv in gone.most_common(8))))
    return sum(gone.values())


# machines bigger than their tile: the gravity generator's main part spawns its 3x3 at runtime, x-1..x+1, y..y+2
# (code/modules/power/gravitygenerator.dm setup_parts); crew 100 seed 7's stood in a 4x4 room over the storage door and
# sealed Engineering Storage (its suit storage and the plasma the supermatter needs), Bot Shift f7, 2026-11-26
LOOSE = ("/obj/structure/table", "/obj/structure/chair", "/obj/structure/closet", "/obj/structure/rack",
         "/obj/structure/reagent_dispensers", "/obj/item")     # what seat_big may take out of a big machine's way
BIG = {"/obj/machinery/gravity_generator/main": [(dx, dy) for dx in (-1, 0, 1) for dy in (0, 1, 2)]}
RANGE_LINKS = (("/obj/machinery/rnd/experimentor", "/obj/machinery/computer/rdconsole/experiment", 3),)


def _blocked(t):
    from forge import function as FN
    return t is None or not t.tpath.startswith("/turf/open") or CO.solid(t) or         any(FN.is_dense(o) for o in t.objs if not o.path.startswith("/obj/machinery/door"))


def big_spots(m):
    """[(x, y, path, why)] for multi-tile machines whose runtime footprint covers a door, a wall or a dense thing, or
    cuts the room's doors off from each other."""
    out = []
    for (x, y, z), t in m.tiles.items():
        for o in t.objs:
            fp = next((v for k, v in BIG.items() if o.path.startswith(k)), None)
            if fp is None:
                continue
            why = _footprint_bad(m, (x, y), fp, t.apath, ignore=o)
            if why:
                out.append((x, y, o.path, why))
    return out


def _footprint_bad(m, at, fp, area, ignore=None):
    from forge import function as FN
    cells = [(at[0] + dx, at[1] + dy) for dx, dy in fp]
    for c in cells:
        t = m.get(*c)
        if t is None or t.apath != area or not t.tpath.startswith("/turf/open") or CO.solid(t):
            return "outside its room at %d,%d" % c
        if t.has("/obj/machinery/door"):
            return "over the door at %d,%d" % c
        if any(FN.is_dense(o) and o is not ignore for o in t.objs):
            return "over a dense thing at %d,%d" % c
    # every door of the room still reaches the others round it
    room = _flood_area(m, at, area)
    doors = {(c[0] + dx, c[1] + dy) for c in room for dx, dy in N4
             if m.get(c[0] + dx, c[1] + dy) is not None and m.get(c[0] + dx, c[1] + dy).has("/obj/machinery/door/airlock")}
    free = {c for c in room if c not in cells and not _blocked(m.get(*c))}
    fronts = [[c for c in free if abs(c[0] - d[0]) + abs(c[1] - d[1]) == 1] for d in doors]
    if any(not f for f in fronts):
        return "a door with no free floor before it"
    if fronts:
        seen, q = {fronts[0][0]}, [fronts[0][0]]
        while q:
            c = q.pop()
            for dx, dy in N4:
                n = (c[0] + dx, c[1] + dy)
                if n in free and n not in seen:
                    seen.add(n)
                    q.append(n)
        if any(not (set(f) & seen) for f in fronts):
            return "its room's doors cut off from each other"
    return None


def _flood_area(m, at, area):
    seen, q = {at}, [at]
    while q:
        c = q.pop()
        for dx, dy in N4:
            n = (c[0] + dx, c[1] + dy)
            t = m.get(*n)
            if n not in seen and t is not None and t.apath == area and t.tpath.startswith("/turf/open")                     and not CO.solid(t) and not t.has("/obj/machinery/door"):
                seen.add(n)
                q.append(n)
    return seen


def seat_big(m, log=print):
    """Each multi-tile machine on a spot of its room where its footprint is clear floor and the room's doors still
    reach each other: moved there, or the furniture on the best spot moved off it (tables, chairs, closets go to free
    floor of the room). Returns how many were moved."""
    from forge import function as FN
    moved = 0
    for x, y, path, why in big_spots(m):
        t = m.get(x, y)
        o = next(a for a in t.objs if a.path == path)
        fp = next(v for k, v in BIG.items() if path.startswith(k))
        # its own piece first, then the area's other pieces (a gravity generator's 4x4 room can't hold its 3x3 and a
        # way past it; the area's bigger piece can)
        own = _flood_area(m, (x, y), t.apath)
        others = {(a, b) for (a, b, z), tt in m.tiles.items() if z == 1 and tt.apath == t.apath
                  and tt.tpath.startswith("/turf/open") and not CO.solid(tt) and not tt.has("/obj/machinery/door")} - own
        room = sorted(own) + sorted(others, key=lambda c: abs(c[0] - x) + abs(c[1] - y))
        t.objs.remove(o)
        spot = next((c for c in room if not _footprint_bad(m, c, fp, t.apath)), None)
        if spot is None:
            # clear the spot nearest the room's middle: what stands on the footprint goes to free floor elsewhere
            big_piece = max([own] + _pieces_of(others), key=len)
            cx = sum(c[0] for c in big_piece) / float(len(big_piece))
            cy = sum(c[1] for c in big_piece) / float(len(big_piece))
            for c in sorted(big_piece, key=lambda c: (c[0] - cx) ** 2 + (c[1] - cy) ** 2):
                cells = [(c[0] + dx, c[1] + dy) for dx, dy in fp]
                if any(m.get(*q) is None or m.get(*q).apath != t.apath or not m.get(*q).tpath.startswith("/turf/open")
                       or m.get(*q).has("/obj/machinery/door") for q in cells):
                    continue
                # not before a door: the gravity generator room's one free row was its door's front, and the table
                # and closet moved there kept the 3x3 failing (crew 100 seed 7, 2026-12-05)
                fronts_ ={q for q in big_piece if any(m.get(q[0] + dx, q[1] + dy) is not None and
                                                       m.get(q[0] + dx, q[1] + dy).has("/obj/machinery/door")
                                                       for dx, dy in N4)}
                spare = [q for q in big_piece if q not in cells and q not in fronts_ and not _blocked(m.get(*q))]
                for q in cells:
                    for a in [a for a in m.get(*q).objs if FN.is_dense(a)]:
                        if spare:
                            m.get(*q).objs.remove(a)
                            m.get(*spare.pop()).objs.append(a)
                        elif a.path.startswith(LOOSE):
                            m.get(*q).objs.remove(a)     # loose furniture with no free floor left: taken out
                            log("seat: %s at %d,%d taken out for the %s" % (a.path.rsplit("/", 1)[-1], q[0], q[1],
                                                                          path.rsplit("/", 1)[-1]))
                if _footprint_bad(m, c, fp, t.apath) and not any(m.get(*q).has("/obj/machinery/door") for q in cells):
                    # still no way round it between the doors: loose furniture of the room taken out, nearest the
                    # footprint first, until there is (a 5x5 gravity room with two doors, a SMES, a generator, two
                    # closets and two tables, crew 100 seed 7 2026-12-05); put back if that doesn't do it
                    saved_ = {q: list(m.get(*q).objs) for q in big_piece}
                    loose_ = sorted((q for q in big_piece if q not in cells and any(
                        FN.is_dense(a) and a.path.startswith(LOOSE) for a in m.get(*q).objs)),
                        key=lambda q: abs(q[0] - c[0]) + abs(q[1] - c[1]))
                    for q in loose_:
                        m.get(*q).objs = [a for a in m.get(*q).objs if not (FN.is_dense(a) and a.path.startswith(LOOSE))]
                        if not _footprint_bad(m, c, fp, t.apath):
                            break
                    if _footprint_bad(m, c, fp, t.apath):
                        for q, objs_ in saved_.items():
                            m.get(*q).objs = objs_
                    else:
                        log("seat: loose furniture taken out of %s for its %s" % (t.apath, path.rsplit("/", 1)[-1]))
                if not _footprint_bad(m, c, fp, t.apath):
                    spot = c
                    break
        if spot is None:
            t.objs.append(o)
            log("seat: no spot for %s in %s" % (path.rsplit("/", 1)[-1], t.apath))
            continue
        m.get(*spot).objs.append(o)
        moved += 1
        log("seat: %s moved %d,%d -> %d,%d (%s)" % (path.rsplit("/", 1)[-1], x, y, spot[0], spot[1], why))
    return moved


def pair_up(m, log=print):
    """A machine whose partner must be within range (RANGE_LINKS) and isn't: the partner moves to the nearest free
    floor of the machine's room within range, against a wall where it can."""
    moved = 0
    for a, b, rng in RANGE_LINKS:
        As = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has(a)]
        Bs = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has(b)]
        for p in As:
            if any(max(abs(p[0] - q[0]), abs(p[1] - q[1])) <= rng for q in Bs) or not Bs:
                continue
            q0 = min(Bs, key=lambda q: abs(q[0] - p[0]) + abs(q[1] - p[1]))
            area = m.get(*p).apath
            spots = []
            for dx in range(-rng, rng + 1):
                for dy in range(-rng, rng + 1):
                    c = (p[0] + dx, p[1] + dy)
                    t = m.get(*c)
                    if c == p or t is None or t.apath != area or not t.tpath.startswith("/turf/open") or CO.solid(t)                             or t.has("/obj/machinery/door") or any(o.path.startswith(("/obj/structure", "/obj/machinery"))
                                                                   and not CO.mounted(o) and not o.path.startswith(
                                ("/obj/structure/cable", "/obj/machinery/atmospherics", "/obj/structure/disposalpipe"))
                                                                   for o in t.objs):
                        continue
                    walls = sum(1 for ex, ey in N4 if _blocked(m.get(c[0] + ex, c[1] + ey)))
                    if walls >= 3:
                        continue
                    spots.append((-min(walls, 1), abs(dx) + abs(dy), c))
            if not spots:
                continue
            spots.sort()
            c = spots[0][2]
            tq = m.get(*q0)
            o = next(o for o in tq.objs if o.path.startswith(b))
            tq.objs.remove(o)
            m.get(*c).objs.append(o)
            moved += 1
    if moved:
        log("pair_up: %d machines moved within reach of their partners" % moved)
    return moved


MECH_PORT = "/obj/machinery/mech_bay_recharge_port"
MECH_CONSOLE = "/obj/machinery/computer/mech_bay_power_console"
SWAP = ("/obj/structure/table", "/obj/structure/chair", "/obj/structure/closet", "/obj/structure/rack",
        "/obj/structure/filingcabinet", "/obj/structure/reagent_dispensers", "/obj/item")


def mech_links(m, log=print):
    """Each mech bay console exactly two tiles in a straight line from a recharge port of its own. The 2020 code
    (code/game/mecha/mech_bay.dm reconnect) looks in range(1) of usr, null at map load, then two steps along each
    cardinal: so a console beside its port, the diagonal included, never links (both consoles on crew 80 seed 1,
    boot 2026-12-05: "port MISSING"). A console with no port to pair stays where it is."""
    ports = sorted((x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has(MECH_PORT))
    cons = sorted((x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has(MECH_CONSOLE))
    if not ports or not cons:
        return 0
    doors = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has("/obj/machinery/door")}
    fronts = {(d[0] + dx, d[1] + dy) for d in doors for dx, dy in N4}
    order = ((0, 1), (0, -1), (1, 0), (-1, 0))          # GLOB.cardinals: N, S, E, W

    def sees(c, taken):
        for dx, dy in order:
            q = (c[0] + 2 * dx, c[1] + 2 * dy)
            if q in ports and q not in taken:
                return q
        return None
    taken, moved, left = set(), 0, []
    for c in cons:
        q = sees(c, taken)
        if q:
            taken.add(q)
        else:
            left.append(c)
    for c in left:
        free_ports = [q for q in ports if q not in taken]
        if not free_ports:
            break
        area = m.get(*c).apath
        best = None
        for q in free_ports:
            tq = m.get(*q)
            pd = next((o.num("dir", 2) for o in tq.objs if o.path.startswith(MECH_PORT)), 2)
            pad = (q[0] + DIRV.get(pd, (0, -1))[0], q[1] + DIRV.get(pd, (0, -1))[1])   # the recharge floor
            for dx, dy in order:
                s = (q[0] - 2 * dx, q[1] - 2 * dy)
                t = m.get(*s)
                if t is None or s in fronts or s == pad or s in doors or _grp(t.apath) != _grp(area) \
                        or not t.tpath.startswith("/turf/open") or t.tpath.startswith("/turf/open/space"):
                    continue
                # in the way: loose furniture trades places with the console; anything else rules the tile out
                way = [o for o in t.objs if o.path.startswith(("/obj/structure", "/obj/machinery")) and not CO.mounted(o)
                       and not o.path.startswith(("/obj/structure/cable", "/obj/machinery/atmospherics",
                                                  "/obj/structure/disposalpipe"))]
                if any(not o.path.startswith(SWAP) for o in way):
                    continue
                if sees(s, taken) != q:
                    continue
                walls = sum(1 for ex, ey in N4 if _blocked(m.get(s[0] + ex, s[1] + ey)))
                sc = (len(way), -min(walls, 1), abs(s[0] - c[0]) + abs(s[1] - c[1]), s)
                if best is None or sc < best[0]:
                    best = (sc, s, q)
        if not best:
            continue
        _, s, q = best
        tc = m.get(*c)
        o = next(o for o in tc.objs if o.path.startswith(MECH_CONSOLE))
        tc.objs.remove(o)
        ts = m.get(*s)
        way = [w for w in ts.objs if w.path.startswith(SWAP) and not w.path.startswith("/obj/item")]
        ts.objs = [w for w in ts.objs if w not in way] + [o]
        tc.objs.extend(way)
        taken.add(q)
        moved += 1
    log("mech bay: %d consoles moved two tiles in line from their recharge port (%d ports, %d consoles)"
        % (moved, len(ports), len(cons)))
    return moved


RECYCLER = "/obj/machinery/monkey_recycler"
SLIME_CONSOLE = "/obj/machinery/computer/camera_advanced/xenobio"


def _loads_before(a, b):
    """The map loader makes a map's tiles row by row from the top, each row left to right, and atoms initialize in
    that order."""
    return (a[1], -a[0]) > (b[1], -b[0])


def recycler_first(m, log=print):
    """The monkey recycler of each slime console's area on a tile that loads before every console. The 2020 console
    (xenobio_camera.dm Initialize) links the recyclers already in GLOB.monkey_recyclers in its own area, and nothing
    links a recycler made after it: crew 80 seed 1's recycler stood a row under both consoles and both read
    "recycler MISSING" at boot (2026-12-05; on the night 3 build it stood above them and both linked)."""
    by_area = {}
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        if t.has(RECYCLER):
            by_area.setdefault(t.apath, ([], []))[0].append((x, y))
        if t.has(SLIME_CONSOLE):
            by_area.setdefault(t.apath, ([], []))[1].append((x, y))
    import walkfix as WF
    doors = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has("/obj/machinery/door")}
    fronts = {(d[0] + dx, d[1] + dy) for d in doors for dx, dy in N4}
    moved, stuck = 0, []
    for area, (recs, cons) in sorted(by_area.items()):
        if not recs or not cons or any(all(_loads_before(r, c) for c in cons) for r in recs):
            continue
        first = max(cons, key=lambda c: (c[1], -c[0]))
        r0 = recs[0]
        best = None
        for (x, y, z), t in m.tiles.items():
            s = (x, y)
            if z != 1 or t.apath != area or not _loads_before(s, first) or s in doors or s in fronts \
                    or not t.tpath.startswith("/turf/open") or t.tpath.startswith("/turf/open/space"):
                continue
            way = [o for o in t.objs if o.path.startswith(("/obj/structure", "/obj/machinery")) and not CO.mounted(o)
                   and not o.path.startswith(("/obj/structure/cable", "/obj/machinery/atmospherics",
                                              "/obj/structure/disposalpipe"))]
            if any(not o.path.startswith(SWAP) for o in way) or (not way and WF._splits(m, s)):
                continue
            walls = sum(1 for ex, ey in N4 if _blocked(m.get(x + ex, y + ey)))
            sc = (len(way), -min(walls, 1), abs(x - r0[0]) + abs(y - r0[1]), s)
            if best is None or sc < best[0]:
                best = (sc, s)
        if not best:
            stuck.append(area)
            continue
        s = best[1]
        tr, ts = m.get(*r0), m.get(*s)
        o = next(o for o in tr.objs if o.path.startswith(RECYCLER))
        tr.objs.remove(o)
        way = [w for w in ts.objs if w.path.startswith(SWAP) and not w.path.startswith("/obj/item")]
        ts.objs = [w for w in ts.objs if w not in way] + [o]
        tr.objs.extend(way)
        moved += 1
    log("slime consoles: %d monkey recyclers moved to load before their consoles%s"
        % (moved, ("; none could for " + ", ".join(stuck)) if stuck else ""))
    return moved


COLDROOM = "/area/crew_quarters/kitchen/coldroom"
KITCHEN = "/area/crew_quarters/kitchen"


def coldroom_door(m, log=print):
    """The kitchen cold room's door on its wall with the kitchen, as on Meta (stock Hippie has no cold room). Its air
    starts at 193 K: a door onto the service corridor let it out where the Kitchen's and Hydroponics' fire alarms read
    259 K a minute into the Bot Shift, and their firelocks shut the botanist out of the bay (crew 80 n9, 2026-12-05).
    Each cold room door that opens onto anything but the kitchen or maint moves to a plain wall tile between the cold
    room and the kitchen (a frame of wall each side, nothing hung on it, both fronts free, no door beside it), its
    type, name and access kept; its old tile becomes wall. Returns how many moved."""
    from forge import parse
    cold = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.apath.startswith(COLDROOM)}
    if not cold:
        return 0
    sm = parse.SemanticMap(m, "gen", 1)
    hungw = set()
    for (p, side), v in sm.hung.items():
        d = DIRV.get(side)
        if d:
            hungw.add((p[0] + d[0], p[1] + d[1]))
    doors = {p for p, c in sm.cls.items() if c == "D"}

    def door_atom(t):
        return next((o for o in t.objs if o.path.startswith("/obj/machinery/door/airlock")), None)

    bad = []
    for c in sorted(cold):
        for dx, dy in N4:
            w, q = (c[0] + dx, c[1] + dy), (c[0] + 2 * dx, c[1] + 2 * dy)
            tw, tq = m.get(*w), m.get(*q)
            if w in cold or tw is None or tq is None or not door_atom(tw):
                continue
            if tq.apath == KITCHEN or tq.apath.startswith("/area/maintenance") or tq.apath.startswith(COLDROOM):
                continue
            bad.append(w)
    import walkfix as WF
    # walked to without the corridor doors: crew 120 n9 reached its kitchen's boxed-in corner only through the cold room
    shut_ = {w_: m.get(*w_).turf for w_ in bad}
    for w_ in bad:
        m.get(*w_).turf = dmm.Atom("/turf/closed/wall")
    seen0 = WF.reach(m)
    if bad:
        # a kitchen door boxed in on the kitchen side (crew 120 n9: the condimaster and a table): its neighbours' dense
        # things moved off, as the walk fix clears door fronts
        fronts_ = {(d_[0] + ex, d_[1] + ey) for d_ in doors for ex, ey in N4}
        for c in sorted(cold):
            for dx, dy in N4:
                d_, q_ = (c[0] + dx, c[1] + dy), (c[0] + 2 * dx, c[1] + 2 * dy)
                td_, tq_ = m.get(*d_), m.get(*q_)
                if d_ in cold or td_ is None or tq_ is None or not door_atom(td_) or tq_.apath != KITCHEN                         or q_ in seen0 or _blocked(tq_):
                    continue
                for ex, ey in N4:
                    n_ = (q_[0] + ex, q_[1] + ey)
                    tn_ = m.get(*n_)
                    if n_ != d_ and tn_ is not None and tn_.apath == KITCHEN and _blocked(tn_):
                        WF._move_dense(m, n_, KITCHEN, fronts_ | {q_})
                        seen0 = WF.reach(m)
                        if q_ in seen0:
                            log("cold room: the kitchen door at %d,%d cleared on its kitchen side" % d_)
                            break
    for w_, t_ in shut_.items():
        m.get(*w_).turf = t_
    # a door into the kitchen counts only if its kitchen side is walked to (crew 120 n9: furniture boxed it in)
    kitchen_door = any(m.get(c[0] + dx, c[1] + dy) is not None and door_atom(m.get(c[0] + dx, c[1] + dy))
                       and (c[0] + dx, c[1] + dy) not in cold
                       and (m.get(c[0] + 2 * dx, c[1] + 2 * dy) or tw).apath == KITCHEN
                       and (c[0] + 2 * dx, c[1] + 2 * dy) in seen0
                       for c in cold for dx, dy in N4 for tw in (m.get(*c),))
    import copy
    TIED_ = ("/obj/structure/cable", "/obj/machinery/atmospherics/pipe", "/obj/structure/disposalpipe")

    def reached():
        seen = WF.reach(m)
        return sum(1 for c in cold if c in seen)

    reached0 = reached()
    moved, stuck = 0, 0
    for w in sorted(set(bad)):
        tw = m.get(*w)
        best = None
        for c in cold:
            for dx, dy in N4:
                v, u = (c[0] + dx, c[1] + dy), (c[0] + 2 * dx, c[1] + 2 * dy)
                tv, tu = m.get(*v), m.get(*u)
                if tv is None or tu is None or tu.apath != KITCHEN or tv.tpath != "/turf/closed/wall" or v in hungw                         or v in sm.glass or u not in seen0 or any(not o.path.startswith(TIED_) for o in tv.objs):
                    continue
                frame = [m.get(v[0] + dy, v[1] + dx), m.get(v[0] - dy, v[1] - dx)]
                if not all(f is not None and f.tpath.startswith("/turf/closed") for f in frame):
                    continue
                if _blocked(m.get(*c)) or _blocked(tu) or any((v[0] + ex, v[1] + ey) in doors - {w}
                                                               for ex in (-1, 0, 1) for ey in (-1, 0, 1)):
                    continue
                sc = (abs(v[0] - w[0]) + abs(v[1] - w[1]), v)
                if best is None or sc < best[0]:
                    best = (sc, v)
        # a door into the kitchen already (crew 120 n9): the corridor one just goes, if the room stays walked to
        if not best and not kitchen_door:
            stuck += 1
            continue
        v = best[1] if best else None
        undo = {p_: copy.deepcopy(m.get(*p_)) for p_ in ([w, v] if v else [w])}
        a = door_atom(tw)
        tw.objs = [o for o in tw.objs if o.path.startswith(TIED_)]
        tw.turf = dmm.Atom("/turf/closed/wall")
        if v:
            tv = m.get(*v)
            tv.objs = [dmm.Atom(a.path, list(a.vars))] + tv.objs
            tv.turf = dmm.Atom("/turf/open/floor/plasteel")
        if reached() < reached0:
            for p_, t_ in undo.items():
                m.set(p_[0], p_[1], t_)
            stuck += 1
            continue
        doors.discard(w)
        if v:
            doors.add(v)
        moved += 1
    log("cold room: %d doors onto a corridor moved to the kitchen wall or walled up%s"
        % (moved, ("; %d left (no kitchen wall, or the room would be cut off)" % stuck) if stuck else ""))
    return moved


COLD_TURF = "/turf/open/floor/plasteel/kitchen_coldroom"     # KITCHEN_COLDROOM_ATMOS: 157 mol a tile at 193 K
WARM_FREEZER = "/turf/open/floor/plasteel/freezer"            # the same freezerfloor icon, room air (104 mol at 293 K)
COLD_SHARE = 0.2     # cold tiles at most this share of the cold room's and kitchen's floor: mixed, 265 K or warmer


def coldroom_air(m, log=print):
    """Keep the cold room's cold air from tripping the kitchen's fire alarm. A cold-room tile holds 157 mol at 193 K, a
    room tile 104 mol at 293 K; with the door between them open, cold room and kitchen mix. A cold room of cold floor
    as big as its kitchen mixes to about 243 K, under the fire alarm's 260 K cold trip: the Kitchen alarm tripped 20 s
    into the crew 80 n11 Bot Shift (258.7 K) and 80 s into crew 120's (243 K), its firelocks shut, and the botanist
    was shut out of the hydroponics bay (1 of 15 trays planted). Meta's cold room is 24 cold tiles beside 54 of kitchen.
    So at most COLD_SHARE of the two rooms' floor stays cold-room floor (C <= 0.2 (S + K) gives a full mix of 265 K or
    more), kept on the tiles farthest from the cold room's doors; the rest becomes plain freezer floor, the same
    picture with room air. Returns how many tiles were warmed."""
    floor = lambda t: t is not None and t.tpath.startswith("/turf/open")   # noqa: E731
    cold = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.apath.startswith(COLDROOM) and floor(t)}
    cold_air = {p for p in cold if m.get(*p).tpath.startswith(COLD_TURF)}
    if not cold_air:
        return 0
    kitchen = sum(1 for (x, y, z), t in m.tiles.items() if z == 1 and t.apath == KITCHEN and floor(t))
    keep = max(1, int(COLD_SHARE * (len(cold) + kitchen)))
    if len(cold_air) <= keep:
        log("cold room: %d cold tiles beside %d of kitchen, kept (at most %d)" % (len(cold_air), kitchen, keep))
        return 0
    # steps from the cold room's doors, inside the room
    door = [p for p in cold if m.get(*p).has("/obj/machinery/door")]
    for c in cold:
        for dx, dy in N4:
            q = (c[0] + dx, c[1] + dy)
            t = m.get(*q)
            if q not in cold and t is not None and t.has("/obj/machinery/door/airlock"):
                door.append(c)
    dist = {p: 0 for p in door}
    todo = list(door)
    while todo:
        p = todo.pop(0)
        for dx, dy in N4:
            q = (p[0] + dx, p[1] + dy)
            if q in cold and q not in dist:
                dist[q] = dist[p] + 1
                todo.append(q)
    far = sorted(cold_air, key=lambda p: (-dist.get(p, 99), p))
    warm = far[keep:]
    for p in warm:
        t = m.get(*p)
        t.turf = dmm.Atom(WARM_FREEZER)
    log("cold room: %d of %d cold tiles warmed to plain freezer floor (kitchen %d, cold room %d: at most %d cold)"
        % (len(warm), len(cold_air), kitchen, len(cold), keep))
    return len(warm)


COLD_ALARM_GAP = 3    # stock Meta: the Kitchen's fire alarm 3 tiles (king's moves) from the cold room's door


def coldroom_alarm(m, log=print):
    """No fire alarm outside the cold room within COLD_ALARM_GAP - 1 tiles of a cold room door. A fire alarm reads the
    air of the tile it hangs over; one beside the cold room's door reads the cold-room air that spills out each time
    the door opens before it mixes with the kitchen's: crew 100 n20's Kitchen alarm, 1 tile from the door, tripped
    at 254 K at round start and its firelocks shut, though the whole mix (coldroom_air) stays above the 260 K trip.
    Stock Meta hangs it 3 tiles off; the passes that hang a room's fire alarm weigh the distance to the nearest door,
    not which door it is. It moves to the free wall face of the same firedoor region (fixtures._faces) at least
    COLD_ALARM_GAP tiles from every cold room door, nearest where it hung; with none free, to a face that holds only
    a sign (fixtures._sign_faces, as fixtures.fire_alarms does), the sign taken down. Left where it is when there is
    neither. Returns how many moved."""
    import fixtures as FXT
    cold = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.apath.startswith(COLDROOM)}
    if not cold:
        return 0
    cdoors = set()
    for c in cold:
        for q in [c] + [(c[0] + dx, c[1] + dy) for dx, dy in N4]:
            t = m.get(*q)
            if t is not None and t.has("/obj/machinery/door/airlock"):
                cdoors.add(q)
    if not cdoors:
        return 0

    def gap(p):
        return min(max(abs(p[0] - d[0]), abs(p[1] - d[1])) for d in cdoors)

    regions = None
    moved, stuck = 0, 0
    for (x, y, z), t in sorted(m.tiles.items()):
        if z != 1 or (x, y) in cold or gap((x, y)) >= COLD_ALARM_GAP:
            continue
        al = [o for o in t.objs if o.path.startswith("/obj/machinery/firealarm")]
        if not al:
            continue
        if regions is None:
            regions = FXT.fire_regions(m)
        reg = next((r_ for _, r_, _ in regions if (x, y) in r_), None)
        tiles = {q for q in (reg or ()) if m.get(*q).apath == t.apath}
        if not tiles:
            tiles = {(qx, qy) for (qx, qy, qz), tq in m.tiles.items() if qz == 1 and tq.apath == t.apath
                     and tq.tpath.startswith("/turf/open")}
        doors = {(p[0] + dx, p[1] + dy) for p in tiles for dx, dy in N4
                 if m.get(p[0] + dx, p[1] + dy) is not None and m.get(p[0] + dx, p[1] + dy).has("/obj/machinery/door")}
        faces = [f for f in FXT._faces(m, tiles, doors) if gap(f[0]) >= COLD_ALARM_GAP]
        took = None
        if not faces:
            sf = [f for f in FXT._sign_faces(m, tiles, doors) if gap(f[0]) >= COLD_ALARM_GAP]
            if sf:
                p_, d_, sign = min(sf, key=lambda f: (max(abs(f[0][0] - x), abs(f[0][1] - y)), f[0]))
                m.get(*p_).objs.remove(sign)
                faces, took = [(p_, d_)], sign.path
        if not faces:
            stuck += 1
            log("cold room: the fire alarm at %d,%d is %d tiles from a cold room door, no free wall face %d+ off"
                % (x, y, gap((x, y)), COLD_ALARM_GAP))
            continue
        p, d = min(faces, key=lambda f: (max(abs(f[0][0] - x), abs(f[0][1] - y)), f[0]))
        for o in al:
            t.objs.remove(o)
        import v6_station as V6
        V6.mount(m, p, d, "firealarm", ())
        moved += 1
        log("cold room: the fire alarm at %d,%d (%d tiles from its door) moved to %d,%d (%d tiles)%s"
            % (x, y, gap((x, y)), p[0], p[1], gap(p), (", in place of %s" % took) if took else ""))
    log("cold room: %d fire alarms moved %d+ tiles from its doors%s"
        % (moved, COLD_ALARM_GAP, ("; %d left" % stuck) if stuck else ""))
    return moved


# areas where stock maps keep space shut in by walls (Meta, Hippie: space/nearstation, the burn chamber, xenobiology's
# space pen, the singularity's containment)
POCKET_OK = ("/area/space", "/area/science/mixing", "/area/science/xenobiology", "/area/engine", "/area/science/test_area",
             "/area/solar", "/area/shuttle")


def show_atmos_pipes(m, log=print):
    """FN_KIT3: the station's supply, scrubber and general pipes on Atmospherics' open floor drawn as visible pipes
    (the same pipe, level 2 instead of under the tiles), as the stock maps run distro and waste through the room:
    stock atmos floors carry visible pipes on 56-59% of their tiles (Meta, Delta, Hippie), t7's 24-27% at the same
    room size, a big bare floor (2026-12-06). A connected line is shown only when every place it leaves the room ends
    at a wall, a door or plating: a shown line running into a pipe hidden under a floor tile seems to stop dead (the
    user 2026-11-22, the gate's "pipes stay seen"; replay r14 of t7 crew 80 had 4 such where the whole room's pipes
    were turned). Returns how many were turned."""
    if os.environ.get("FN_KIT3", "0") == "0":
        return 0
    from forge import atmos as AT

    def room(p):
        t = m.get(*p)
        return t is not None and t.apath == "/area/engine/atmos" and t.tpath.startswith("/turf/open")             and not t.tpath.startswith("/turf/open/space") and not t.has("/obj/machinery/door")

    def intact(t):
        return t is not None and t.tpath.startswith("/turf/open/floor") and not t.tpath.startswith("/turf/open/floor/plating")
    hid = {}
    for (x, y, z), t in m.tiles.items():
        if z == 1 and room((x, y)):
            for o in t.objs:
                if o.path.startswith("/obj/machinery/atmospherics/pipe/") and "/hidden" in o.path:
                    hid[(x, y, id(o))] = ((x, y), o)
    by_tile = {}
    for (x, y, _), (p, o) in hid.items():
        by_tile.setdefault(p, []).append(o)
    seen, n, kept = set(), 0, 0
    for key, (p0, o0) in hid.items():
        if key in seen:
            continue
        comp, todo, ok = [(p0, o0)], [(p0, o0)], True
        seen.add(key)
        while todo:
            p, a = todo.pop()
            for d, (dx, dy) in AT.DELTA.items():
                q = (p[0] + dx, p[1] + dy)
                tq = m.get(*q)
                for b in AT.atoms(tq) if tq else []:
                    if not AT.joins(a, b, d):
                        continue
                    kb = (q[0], q[1], id(b))
                    if kb in hid:
                        if kb not in seen:
                            seen.add(kb)
                            comp.append((q, b))
                            todo.append((q, b))
                    elif "/pipe/" in b.path and "/visible" not in b.path and b.num("level", 1) != 2 and intact(tq)                             and not tq.has("/obj/machinery/door"):
                        ok = False          # it leaves the room under a floor tile
        if not ok:
            kept += len(comp)
            continue
        for p, a in comp:
            t = m.get(*p)
            # a new atom: one the build shares between tiles must not change outside the room
            t.objs = [dmm.Atom(a.path.replace("/hidden", "/visible"), list(a.vars)) if o is a else o for o in t.objs]
            n += 1
    log("atmos pipes: %d station pipes on Atmospherics' floor shown, %d kept hidden (their line leaves under a floor "
        "tile)" % (n, kept))
    return n


def space_pockets(m, log=print):
    """Space turf shut in by walls inside a room's own area becomes that room's floor. Every n11 build had one: a
    2-tile nook of space in the AI satellite's storage behind a plain airlock (no name, no access: the copy of Meta's
    MiniSat space access hatch without its pair), and on crew 40 a bot opened it and the satellite vented, its cold
    reaching the starboard hall's fire alarm (2026-12-05). A pocket counts when none of its tiles is in a space area
    or on the map's edge; POCKET_OK areas keep theirs, as stock does. Returns how many tiles were filled."""
    sp = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.tpath.startswith("/turf/open/space")}
    if not sp:
        return 0
    xs = [k[0] for k in m.tiles]
    ys = [k[1] for k in m.tiles]
    x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
    seen, filled = set(), 0
    for p in sorted(sp):
        if p in seen:
            continue
        comp, i, outer = [p], 0, False
        seen.add(p)
        while i < len(comp):
            c = comp[i]
            i += 1
            if m.get(*c).apath.startswith(POCKET_OK) or c[0] in (x0, x1) or c[1] in (y0, y1):
                outer = True
            for dx, dy in N4:
                q = (c[0] + dx, c[1] + dy)
                if q in sp and q not in seen:
                    seen.add(q)
                    comp.append(q)
        if outer:
            continue
        for c in comp:
            t = m.get(*c)
            floors = Counter(tq.tpath for (qx, qy, qz), tq in m.tiles.items() if qz == 1 and tq.apath == t.apath
                             and tq.tpath.startswith("/turf/open/floor"))
            t.turf = dmm.Atom(floors.most_common(1)[0][0] if floors else "/turf/open/floor/plating")
            filled += 1
        log("space pockets: %d tiles of space shut in at %d,%d (%s) made floor" % (len(comp), comp[0][0], comp[0][1],
                                                                                 m.get(*comp[0]).apath))
    return filled


DOCK_DOORS = ('"Arrival Airlock"', '"Escape Airlock"', '"Mining Dock Airlock"')
CYCLE = "/obj/effect/mapping_helpers/airlock/cyclelink_helper"


def cycle_docks(m, log=print):
    """Each dock's single airlock on the hull becomes stock's cycling pair: an inner airlock two tiles in, the tile
    between them walled on both sides, cyclelink helpers pointing each door at the other (Meta's and Hippie's arrivals
    and docks, 2026-12-05). The arrivals shuttle leaves once nobody is aboard (arrivals.dm check(): Launch), so a
    lone door then opens onto space: crew 40 n11's Arrival Shuttle Hallway fell to 64 kPa and 233 K 80 s in.
    What hangs on the hull wall beside the door (fire alarm, sign, light, camera, beacon, landmark) moves one tile
    further along the same wall; loose things on the inner door's tile (a chair, a landmark) move a tile in. A door is
    left single when that can't be done, something dense is in the way, or the walls would cut off floor a walk
    reached. Returns how many pairs were made."""
    import walkfix as WF
    TIED = ("/obj/structure/cable", "/obj/machinery/atmospherics/pipe", "/obj/structure/disposalpipe",
            "/obj/effect/turf_decal", "/obj/effect/decal")
    DECAL = ("/obj/effect/turf_decal", "/obj/effect/decal")
    MOVES = ("/obj/machinery/firealarm", "/obj/machinery/airalarm", "/obj/machinery/light", "/obj/structure/sign",
             "/obj/structure/extinguisher_cabinet", "/obj/machinery/newscaster", "/obj/machinery/camera",
             "/obj/machinery/status_display", "/obj/item/radio/intercom", "/obj/machinery/button",
             "/obj/machinery/light_switch", "/obj/machinery/navbeacon", "/obj/effect/landmark",
             "/obj/structure/chair", "/obj/effect/spawner/lootdrop", "/obj/item", "/obj/structure/closet",
             "/obj/structure/rack", "/obj/structure/table")
    made, left = 0, []
    doors = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and any(
        o.path.startswith("/obj/machinery/door/airlock/external") and o.get("name") in DOCK_DOORS for o in t.objs)]

    def floor(t):
        return t is not None and t.tpath.startswith("/turf/open/floor") and not t.has("/obj/machinery/door")

    def movable(t):
        return all(o.path.startswith(TIED + MOVES) for o in t.objs)

    for d in sorted(doors):
        td = m.get(*d)
        door = next(o for o in td.objs if o.path.startswith("/obj/machinery/door/airlock/external"))
        sds = [v for v in N4 if m.get(d[0] + v[0], d[1] + v[1]) is not None
               and m.get(d[0] + v[0], d[1] + v[1]).tpath.startswith("/turf/open/space")]
        if len(sds) != 1 or td.has(CYCLE):
            continue
        sd = sds[0]
        inw, along = (-sd[0], -sd[1]), (sd[1], sd[0])
        v, i, past = [(d[0] + inw[0] * k, d[1] + inw[1] * k) for k in (1, 2, 3)]
        tv, ti, tp = m.get(*v), m.get(*i), m.get(*past)
        if ti is not None and ti.has("/obj/machinery/door/airlock"):
            continue                    # a second door two tiles in already (crew 80's mining dock: maint's)

        def hull_ok(c_):
            h_ = m.get(c_[0] + sd[0], c_[1] + sd[1])
            return h_ is not None and (h_.tpath.startswith("/turf/closed") or any(o.path.startswith((
                "/obj/effect/spawner/structure/window", "/obj/structure/window", "/obj/structure/grille")) for o in h_.objs))

        def out_for(s_):
            """the first bare floor 2-4 tiles along from the vestibule with the hull behind it"""
            for k_ in (2, 3, 4):
                c_ = (v[0] + along[0] * k_ * s_, v[1] + along[1] * k_ * s_)
                t_ = m.get(*c_)
                if not floor(t_) or not hull_ok(c_):
                    return None
                if not _blocked(t_):
                    return c_
            return None
        sides = [((v[0] + along[0] * s, v[1] + along[1] * s), out_for(s)) for s in (1, -1)]
        why = None
        if not (floor(tv) and not _blocked(tv)):
            why = "vestibule tile"
        elif not (floor(ti) and movable(ti)) or (_blocked(ti) and _blocked(tp)):
            why = "inner tile"
        elif not (floor(tp) and not _blocked(tp)):
            why = "tile past the inner door"
        ok = why is None
        for c, out_ in sides:
            t = m.get(*c)
            if t is None or t.tpath.startswith("/turf/closed"):
                continue
            if not (floor(t) and movable(t)):
                ok, why = False, why or "beside the vestibule"
            elif any(not o.path.startswith(TIED) for o in t.objs) and out_ is None:
                ok, why = False, why or "no place along the hull for what hangs beside it"
        if not ok:
            left.append((d, why))
            continue
        seen0 = WF.reach(m)
        undo = {c: m.get(*c).copy() for c in [d, i, past] + [c for c, _ in sides] + [o_ for _, o_ in sides if o_]
                if m.get(*c) is not None}
        for c, out_ in sides:
            t = m.get(*c)
            if t.tpath.startswith("/turf/closed"):
                continue
            moved = [o for o in t.objs if not o.path.startswith(TIED)]       # (pipes, cables stay under the wall)
            if moved:
                m.get(*out_).objs.extend(moved)
            t.turf = dmm.Atom("/turf/closed/wall")
            t.objs = [o for o in t.objs if o.path.startswith(TIED) and not o.path.startswith(DECAL)]
        loose = [o for o in ti.objs if not o.path.startswith(TIED)]
        tp.objs.extend(loose)
        ti.objs = [o for o in ti.objs if o.path.startswith(TIED)] + [
            dmm.Atom(door.path, list(door.vars)), dmm.Atom(CYCLE, [("dir", str(DIRS_OF[sd]))])]
        td.objs.append(dmm.Atom(CYCLE, [("dir", str(DIRS_OF[inw]))]))
        seen1 = WF.reach(m)
        if seen0 - seen1 - {c for c, _ in sides}:
            for c, t in undo.items():
                m.set(c[0], c[1], t)
            left.append((d, "the walls would cut off floor"))
            continue
        made += 1
    log("docks: %d dock airlocks made cycling pairs as on stock (inner door, walled vestibule)%s"
        % (made, ("; left single: " + ", ".join("%d,%d (%s)" % (c + (w_,)) for c, w_ in left)) if left else ""))
    return made


# the air alarm stock maps hang in a room whose air is meant to be odd (every stock map with the room, 2026-12-05)
ALARM_TYPES = (("/area/tcommsat/server", "/obj/machinery/airalarm/server"),
               ("/area/science/server", "/obj/machinery/airalarm/server"),
               ("/area/crew_quarters/kitchen/coldroom", "/obj/machinery/airalarm/kitchen_cold_room"),
               ("/area/engine/supermatter", "/obj/machinery/airalarm/engine"),
               ("/area/science/mixing/chamber", "/obj/machinery/airalarm/mixingchamber"))


def alarm_types(m, log=print):
    """A plain air alarm in the telecomms or RD server room, the kitchen cold room, the supermatter or the burn chamber
    becomes the type stock maps hang there (no checks for the servers' 80 K air, the cold room's own range, ...), vars
    kept. A plain one reads the 80 K server air as danger: crew 40 n11's bots went to "clean" the telecomms air, opened
    the MiniSat doors and its cold reached the starboard hall's fire alarm 25 s into the shift (2026-12-05). Returns
    how many changed."""
    n = 0
    for (x, y, z), t in m.tiles.items():
        want = next((ty for pre, ty in ALARM_TYPES if t.apath.startswith(pre)), None)
        if not want:
            continue
        for i, o in enumerate(t.objs):
            if o.path == "/obj/machinery/airalarm":     # (a directional one's dir is in its type: left alone)
                t.objs[i] = dmm.Atom(want, list(o.vars))
                n += 1
                log("air alarm at %d,%d (%s): %s" % (x, y, t.apath, want))
    return n


def _grp(apath):
    """The room's department, or the area itself (the console may stand in the robotics lab beside the bay: the
    link looks through walls)."""
    from forge import parse
    return parse.ST.group_of(apath) or apath


def _pieces_of(cells):
    return [set(p) for p in _pieces(cells)] if cells else []


def mend(m, log=print, rounds=2):
    """The last pass of a build: forge/function.py's fixes over every room (a console turned off a wall, a chem
    master moved where a chemist can stand at it, a chair for nothing taken away), door fronts kept clear. The
    learned rooms were mended when furnished; the passes after (dressing, kit, connect, the wall merge, walkfix)
    moved walls and added things. Returns what review() still finds."""
    from forge import function as FN
    R = rooms_of(m)
    zone = {p for ts in R.values() for p in ts}
    doors = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has("/obj/machinery/door")}
    fronts = {(d[0] + dx, d[1] + dy) for d in doors for dx, dy in N4}
    n = 0
    for _ in range(rounds):
        notes = FN.fix(m, zone, protect=fronts) or []
        n += len(notes)
        if not notes:
            break
    left = FN.review(m)
    log("mend: %d function fixes over the rooms, %d problems left (%s)" % (
        n, len(left), ", ".join("%s %d" % kv for kv in Counter(r[0] for r in left).most_common())))
    return left


def reach_pieces(m, log=print):
    """forge/function.py's reach step once more at the end of a build: a machine or console no hand reaches (only
    across a corner a dense object stops, tg's ClickCross; or no walk at all) is turned, has what stands in front
    of it moved aside, or is moved whole to a wall spot a walk reaches. mend() ran it, and the passes after (the late
    walk fix, the room's work piece again, the hollowed wall mass) stood things in front of pieces again (n17: a
    hydroponics tray boxed in on crew 120 held the botanist's whole bay). Returns what review() still finds as
    'hand'."""
    from forge import function as FN
    R = rooms_of(m)
    zone = {p for ts in R.values() for p in ts}
    doors = {(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has("/obj/machinery/door")}
    fronts = {(d[0] + dx, d[1] + dy) for d in doors for dx, dy in N4}
    notes = [n for n in (FN.fix(m, zone, protect=fronts, reach_only=True) or []) if "nothing to move" not in n]
    left = [r for r in FN.review(m) if r[0] == "hand"]
    log("reach: %d pieces turned, cleared, moved or taken out, %d still out of reach%s" % (
        len(notes), len(left), (" (%s)" % ", ".join("%s at %d,%d" % (r[2].split(":")[0], r[1][0], r[1][1])
                                                    for r in left[:6])) if left else ""))
    return left


def open_pockets(m, log=print):
    """Pieces in a pocket no walk gets into: a room's aisle shut by one machine across it (crew 80 seed 1's mapper
    build: a telecomms server room copied a size smaller than its human one, its one aisle blocked by a processor,
    eight machines behind it out of every hand's reach, and reach_pieces had nowhere to move them). The dense pieces
    of one tile between the pocket and the walked floor are lifted, and set down again on a tile of the same area
    that leaves every piece of the room reached (one at a time, the lift kept only if fewer pieces are out of reach
    after). Returns how many tiles were opened."""
    from forge import function as FN
    from collections import deque
    hand0 = [r for r in FN.review(m) if r[0] == "hand"]
    if not hand0:
        return 0
    n = 0
    for _ in range(6):
        v = FN.View(m)
        v.reached = FN.reached(m, v)
        hand = [r for r in FN.review(m) if r[0] == "hand"]
        if not hand:
            break
        done = False
        for r in hand:
            p = r[1][:2]
            area = v.area(p)
            # the pocket: walkable floor beside the piece no walk reaches, and the floor joined to it
            seeds = [(p[0] + dx, p[1] + dy) for dx, dy in N4 if v.walk((p[0] + dx, p[1] + dy))
                     and (p[0] + dx, p[1] + dy) not in v.reached]
            pocket, q = set(seeds), deque(seeds)
            while q:
                c = q.popleft()
                for dx, dy in N4:
                    w = (c[0] + dx, c[1] + dy)
                    if w not in pocket and v.walk(w) and w not in v.reached:
                        pocket.add(w)
                        q.append(w)
            blockers = set()
            for c in pocket | {p}:
                for dx, dy in N4:
                    b = (c[0] + dx, c[1] + dy)
                    t = m.get(*b)
                    if b in pocket or t is None or v.area(b) != area or v.wallish(b) or v.walk(b):
                        continue
                    if any(v.walk_to((b[0] + ex, b[1] + ey)) for ex, ey in N4):
                        blockers.add(b)
            room = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.apath == area]
            for b in sorted(blockers, key=lambda b: (sum(1 for o in m.get(*b).objs if FN.is_dense(o)), b)):
                t = m.get(*b)
                lift = [o for o in t.objs if FN.is_dense(o) or o.path.startswith(("/obj/item",))]
                t.objs = [o for o in t.objs if o not in lift]
                left = len([x for x in FN.review(m, room) if x[0] == "hand"])
                was = len([x for x in hand if x[1][:2] in set(room)])
                if left >= was:
                    t.objs.extend(lift)
                    continue
                v2 = FN.View(m)
                v2.reached = FN.reached(m, v2)
                put = None
                for c in sorted(room, key=lambda c: (abs(c[0] - b[0]) + abs(c[1] - b[1]), c)):
                    if c == b or not v2.walk_to(c) or v2.door(c) or not any(v2.wallish((c[0] + dx, c[1] + dy))
                                                                            for dx, dy in N4):
                        continue
                    if any(v2.door((c[0] + dx, c[1] + dy)) for dx, dy in N4):
                        continue
                    m.get(*c).objs.extend(lift)
                    if len([x for x in FN.review(m, room) if x[0] == "hand"]) <= left:
                        put = c
                        break
                    m.get(*c).objs = [o for o in m.get(*c).objs if o not in lift]
                if put is None:
                    t.objs.extend(lift)
                    continue
                log("pockets: %s moved from %d,%d to %d,%d, opening %d tiles of %s" % (
                    ", ".join(o.path.rsplit("/", 1)[-1] for o in lift if FN.is_dense(o)), b[0], b[1], put[0], put[1],
                    len(pocket), area.rsplit("/", 1)[-1]))
                n += 1
                done = True
                break
            if done:
                break
        if not done:
            break
    return n


POCKET_MAX = 2       # a door's front walk of this many tiles or fewer in a bigger room is a pocket
POCKET_ROOM = 6      # ... when the room has at least this many more walkable tiles
POCKET_LOOSE = ("/obj/structure/table", "/obj/structure/rack", "/obj/structure/closet", "/obj/structure/filingcabinet",
                "/obj/structure/dresser", "/obj/structure/bookcase", "/obj/item/twohanded/required/kirbyplant",
                "/obj/structure/flora", "/obj/structure/chair")
# Engineering's spare portables (field generators, emitters, shield generators, PACMANs, canisters): loose in the
# game until wrenched down, so a storage room packed with them can move one off a door's tile (t6 crew 100 seed 7:
# two Engineering storage doors opened onto one tile between field generators, emitters and a PACMAN, 2026-12-06).
# One wrenched or welded in (an anchored var, the anchored subtypes) or on a connector port stays.
POCKET_PORTABLE = ("/obj/machinery/field/generator", "/obj/machinery/power/emitter", "/obj/machinery/shieldgen",
                   "/obj/machinery/power/port_gen", "/obj/machinery/portable_atmospherics/canister")


def _pocket_loose(o, t):
    """A dense piece door_pockets may move: loose furniture, or a spare portable that isn't fixed down."""
    if os.environ.get("FN_KIT3", "0") != "0":
        # (FN_KIT3) never a piece that works with its partner beside it: "/obj/structure/table" took the operating
        # table too, and t7 crew 80 seed 1 moved it two tiles off its computer (fncheck med.surgery)
        sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "learn"))
        import settle as ST
        if o.path.startswith(ST.FIXED):
            return False
    if o.path.startswith(POCKET_LOOSE):
        return True
    if not o.path.startswith(POCKET_PORTABLE) or "anchored" in o.path or (o.get("anchored") or "0") not in ("0", "FALSE"):
        return False
    if o.get("state") not in (None, "0") or t.has("/obj/machinery/atmospherics/components/unary/portables_connector"):
        return False
    return os.environ.get("FN_KIT2", "0") != "0"


def _door_pocket(m, v, d, f, area):
    """The walkable tiles of `area` reached from f (the tile inside door d) without passing a door: a set."""
    from collections import deque
    seen, q = {f}, deque([f])
    while q:
        c = q.popleft()
        for dx, dy in N4:
            w = (c[0] + dx, c[1] + dy)
            if w in seen or w == d or v.area(w) != area or not v.walk(w) or v.door(w):
                continue
            seen.add(w)
            q.append(w)
    return seen


def _pockets(m, v, doors, skip=()):
    """[(door, front tile, area, pocket)] for the doors given: each side of the door into a room (not maint, a hall
    or space) whose walk from the door is POCKET_MAX tiles or fewer, no other door off it, the room's other walkable
    floor POCKET_ROOM or more."""
    out = []
    for d in doors:
        for dx, dy in N4:
            f = (d[0] + dx, d[1] + dy)
            area = v.area(f)
            if (d, f) in skip or not area or area.startswith((
                    "/area/maintenance", "/area/hallway", "/area/space")) or not v.walk(f) or v.door(f):
                continue
            pocket = _door_pocket(m, v, d, f, area)
            if len(pocket) > POCKET_MAX:
                continue
            # a way through to another door (an airlock room, a vestibule) is meant to be narrow
            if any(v.door((c[0] + ex, c[1] + ey)) and (c[0] + ex, c[1] + ey) != d for c in pocket for ex, ey in N4):
                continue
            out.append((d, f, area, pocket))
    return out


def door_owner(m, log=print):
    """An airlock tile painted with neither room's area (the department hall's area, left by the planner's frame on
    a door between two rooms) gets the room's area: the smaller room's when both sides are rooms, the room's when one
    side is a hall or maint. Stock Meta has 2 such doors, Delta 0; the mapper builds had ~78. bot_hopping.dm finds
    the HoP by an airlock in the HoP's area (fn_security_command C3b), and fire alarms close the door's firelock by
    its area. Returns how many were repainted."""
    size = Counter(t.apath for (x, y, z), t in m.tiles.items() if z == 1)

    def roomy(a):
        return a and not a.startswith(("/area/hallway", "/area/maintenance", "/area/space"))
    n = 0
    for (x, y, z), t in list(m.tiles.items()):
        if z != 1 or not t.has("/obj/machinery/door/airlock"):
            continue
        for dx, dy in ((1, 0), (0, 1)):
            ta, tb = m.get(x + dx, y + dy), m.get(x - dx, y - dy)
            if ta is None or tb is None or not ta.tpath.startswith("/turf/open") or not tb.tpath.startswith("/turf/open"):
                continue
            a, b = ta.apath, tb.apath
            if t.apath in (a, b) or a == b:
                break
            pick = [r for r in (a, b) if roomy(r)]
            if not pick:
                break
            to = min(pick, key=lambda r: (size[r], r))
            log("audit: door area %d,%d %s -> %s" % (x, y, t.apath, to))
            t.area = dmm.Atom(to)
            n += 1
            break
    return n


LANE_MOST = 3   # pieces door_pockets moves to cut one lane from a door's pocket to the rest of its room


def _floor_piece(m, v, f, area, d):
    """The floor of `area` joined to f past furniture but not through a wall or a door: the room the door opens into
    (one area can be several rooms: t6 crew 100 seed 7's Engineering storage and the engine room behind its wall)."""
    from collections import deque
    seen, q = {f}, deque([f])
    while q:
        c = q.popleft()
        for dx, dy in N4:
            w = (c[0] + dx, c[1] + dy)
            if w in seen or w == d or v.area(w) != area or v.wallish(w) or v.door(w):
                continue
            t = m.get(*w)
            if t is None or not t.tpath.startswith("/turf/open"):
                continue
            seen.add(w)
            q.append(w)
    return seen


def _hall_reach(m, v):
    """Floor walked to from the primary halls, through every door (access aside)."""
    from forge import function as FN
    start = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and v.walk((x, y)) and
             (t.apath or "").startswith("/area/hallway/primary")]
    seen, q = set(start), list(start)
    while q:
        p = q.pop()
        for dx, dy in N4:
            n = (p[0] + dx, p[1] + dy)
            if n not in seen and v.walk(n):
                seen.add(n)
                q.append(n)
    return seen


def _pocket_shut(m, v, d, f, area, pocket, room, near, hand0, log):
    """FN_KIT3, door_pockets when no piece moves and no lane opens: the pocket's door is walled when the room has
    another door, every tile walked to from the halls before still is (the pocket aside), and no piece loses its hand
    reach. t7 crew 100's CE office had a second door onto the engineering corridor that opened on one tile between the
    station alert console, the APC control console and a table, both consoles still in reach across the corner from the
    office (2026-12-06). True if done."""
    from forge import function as FN
    others = [q for q in near if q != d and m.get(*q).has("/obj/machinery/door/airlock")]
    if not others:
        return False
    before = _hall_reach(m, v)
    # what needs no hand: under the floor, markings, lamps, cameras, displays, vents, an SMES's terminal; items (a
    # stack of sheets on the pocket's floor, an intercom on its wall) do (t7 crew 100: the SMES room's pocket held 20
    # plasteel and 150 glass, 2026-12-06)
    skip_ = ("/obj/structure/cable", "/obj/machinery/atmospherics", "/obj/structure/disposalpipe", "/obj/effect",
             "/obj/machinery/light/", "/obj/machinery/camera", "/obj/machinery/navbeacon", "/obj/structure/lattice",
             "/obj/machinery/status_display", "/obj/machinery/power/terminal", "/obj/structure/cable_bridge",
             "/obj/structure/window", "/obj/structure/grille")

    def in_hand(vv, reach_, q):
        # a hand gets to the piece on q from a reached tile beside it, or across a corner it reaches over
        if any((q[0] + dx, q[1] + dy) in reach_ for dx, dy in N4):
            return True
        return any((q[0] + dx, q[1] + dy) in reach_ and (vv.hand_passes((q[0] + dx, q[1])) or vv.hand_passes((q[0], q[1] + dy)))
                   for dx in (-1, 1) for dy in (-1, 1))
    pieces_ = [q for q in set(room) | set(pocket) if any(not o.path.startswith(skip_) and o.path != "/obj/machinery/light"
                                                         for o in m.get(*q).objs)
               and in_hand(v, before, q)]
    # loose items on the pocket's floor (sheets, a box of lights) go to the room's nearest free reached floor first
    moved_ = []
    for c in sorted(pocket):
        tc = m.get(*c)
        items = [o for o in tc.objs if o.path.startswith("/obj/item") and not CO.mounted(o)]
        if not items:
            continue
        spot = next((q for q in sorted(set(room) - set(pocket), key=lambda q: (abs(q[0] - c[0]) + abs(q[1] - c[1]), q))
                     if q in before and v.stand(q) and not any(FN.is_dense(o) for o in m.get(*q).objs)), None)
        if spot is None:
            break
        tc.objs = [o for o in tc.objs if o not in items]
        m.get(*spot).objs.extend(items)
        moved_.append((c, spot, items))

    def unmove():
        for c, spot, items in moved_:
            m.get(*spot).objs = [o for o in m.get(*spot).objs if o not in items]
            m.get(*c).objs.extend(items)
    pieces_ = [q for q in pieces_ if any(not o.path.startswith(skip_) and o.path != "/obj/machinery/light"
                                         for o in m.get(*q).objs)]
    td = m.get(*d)
    save = (td.turf, list(td.objs))
    walls = [m.get(d[0] + dx, d[1] + dy) for dx, dy in N4]
    like = next((t.tpath for t in walls if t is not None and t.tpath.startswith("/turf/closed/wall")), "/turf/closed/wall")
    td.turf = dmm.Atom(like)
    td.objs = [o for o in td.objs if o.path.startswith(("/obj/machinery/atmospherics/pipe", "/obj/structure/cable",
                                                         "/obj/structure/disposalpipe"))]
    v2 = FN.View(m)
    after = _hall_reach(m, v2)
    lost = before - after - set(pocket) - {d}
    hand = len([r for r in FN.review(m, room) if r[0] == "hand"])
    cut_ = [q for q in pieces_ if not in_hand(v2, after, q)]
    rehung_ = []

    def unhang():
        for o, q, spot, vars_ in reversed(rehung_):
            m.get(*spot).objs = [x for x in m.get(*spot).objs if x is not o]
            o.vars = vars_
            m.get(*q).objs.append(o)
    if cut_ and not lost and hand <= hand0 and all(q in pocket for q in cut_):
        # wall pieces hung in the pocket (an air alarm, a light switch; never an APC, its wiring stays) hang on a free
        # wall of the room the halls still reach: t9 crew 80 seed 1's HoS office door opened onto one tile between its
        # desk and the ID console, and the air alarm on that tile's wall kept the door (2026-12-06)
        import mounts as MNT
        for q in cut_:
            objs = [o for o in m.get(*q).objs if not o.path.startswith(skip_) and o.path != "/obj/machinery/light"]
            if any(MNT.side(o) is None or o.path.startswith(MNT.APC) for o in objs):
                break
            for o in objs:
                spot = None
                for c in sorted((c for c in room if c in after and c not in pocket and v2.stand(c)),
                                key=lambda c: (abs(c[0] - q[0]) + abs(c[1] - q[1]), c)):
                    # a wall face no other mount hangs on (a lamp aside)
                    free = [s_ for s_ in (1, 2, 4, 8) if MNT.holds(o, m.get(c[0] + MNT.D[s_][0], c[1] + MNT.D[s_][1]))
                            and not any(x is not o and MNT.side(x) == s_ and not MNT._light(x) for x in m.get(*c).objs)]
                    if free:
                        spot = (c, free[0])
                        break
                if spot is None:
                    break
                rehung_.append((o, q, spot[0], list(o.vars)))
                m.get(*q).objs = [x for x in m.get(*q).objs if x is not o]
                MNT.rehang(o, spot[1])
                m.get(*spot[0]).objs.append(o)
        v2 = FN.View(m)
        hand = len([r for r in FN.review(m, room) if r[0] == "hand"])
        cut_ = [q for q in pieces_ if any(not o.path.startswith(skip_) and o.path != "/obj/machinery/light"
                                          for o in m.get(*q).objs) and not in_hand(v2, after, q)]
    if lost or hand > hand0 or cut_:
        unhang()
        td.turf, td.objs = save
        unmove()
        return False
    log("door pockets: the door at %d,%d onto %d tile(s) of %s walled; the room keeps its door at %s%s%s" % (
        d[0], d[1], len(pocket), area.rsplit("/", 1)[-1], ", ".join("%d,%d" % q for q in others[:2]),
        "".join("; %d items %d,%d -> %d,%d" % (len(it), c[0], c[1], sp[0], sp[1]) for c, sp, it in moved_),
        "".join("; %s %d,%d -> %d,%d" % (o.path.rsplit("/", 1)[-1], q[0], q[1], sp[0], sp[1]) for o, q, sp, _ in rehung_)))
    return True


def _pocket_lane(m, v, d, f, area, pocket, room, rest, near, before, hand0, log):
    """door_pockets when no one piece frees the pocket (a storage room packed two deep: t6 crew 100 seed 7's
    Engineering storage): the cheapest lane of movable pieces (_pocket_loose, LANE_MOST at most) from the pocket to
    the room's other floor; each piece on it goes against a wall elsewhere in the room, nearest first. Kept only when
    the room has fewer doors onto a pocket and no piece loses its reach. True if done."""
    from collections import deque
    from forge import function as FN
    cost = {c: 0 for c in pocket}
    prev = {}
    dq = deque(pocket)
    end = None
    while dq:
        c = dq.popleft()
        if c in rest:
            end = c
            break
        for dx, dy in N4:
            w = (c[0] + dx, c[1] + dy)
            if w not in room or w == d or v.door(w) or v.wallish(w):
                continue
            t = m.get(*w)
            dense = [o for o in t.objs if FN.is_dense(o)]
            if dense and not all(_pocket_loose(o, t) for o in dense):
                continue
            k = cost[c] + (1 if dense else 0)
            if k > LANE_MOST or (w in cost and cost[w] <= k):
                continue
            cost[w] = k
            prev[w] = c
            if dense:
                dq.append(w)
            else:
                dq.appendleft(w)
    if end is None:
        return False
    lane = []
    c = end
    while c in prev:
        if any(FN.is_dense(o) for o in m.get(*c).objs):
            lane.append(c)
        c = prev[c]
    if not lane:
        return False
    moved = []
    for b in lane:
        t = m.get(*b)
        lift = [o for o in t.objs if FN.is_dense(o) or (o.path.startswith("/obj/item") and not CO.mounted(o))]
        t.objs = [o for o in t.objs if o not in lift]
        moved.append((b, None, lift))
    v2 = FN.View(m)
    taken = set(lane) | set(pocket)
    own = _floor_piece(m, v2, f, area, d)
    ok = True
    for i, (b, _, lift) in enumerate(moved):
        put = None
        for c in sorted(own, key=lambda c: (abs(c[0] - b[0]) + abs(c[1] - b[1]), c)):
            if c in taken or not v2.stand(c) or not any(v2.wallish((c[0] + ex, c[1] + ey)) for ex, ey in N4):
                continue
            if any(v2.door((c[0] + ex, c[1] + ey)) for ex, ey in N4):
                continue
            put = c
            break
        if put is None:
            ok = False
            break
        m.get(*put).objs.extend(lift)
        taken.add(put)
        moved[i] = (b, put, lift)
        v2 = FN.View(m)
    if ok:
        v3 = FN.View(m)
        ok = len([x_ for x_ in _pockets(m, v3, near) if x_[2] == area]) < before and             len([r for r in FN.review(m, room) if r[0] == "hand"]) <= hand0
    if not ok:
        for b, put, lift in moved:
            if put is not None:
                m.get(*put).objs = [o for o in m.get(*put).objs if o not in lift]
            m.get(*b).objs.extend(lift)
        return False
    log("door pockets: a lane cut to the door at %d,%d (%s): %s" % (d[0], d[1], area.rsplit("/", 1)[-1], "; ".join(
        "%s %d,%d -> %d,%d" % (",".join(o.path.rsplit("/", 1)[-1] for o in lift if FN.is_dense(o)), b[0], b[1],
                               put[0], put[1]) for b, put, lift in moved)))
    return True


def door_pockets(m, log=print):
    """Doors that open onto one or two free tiles fenced off from the rest of their room by furniture (the user
    2026-12-06: "doors open up to rooms with 1 tile and desks surrounding it"; t6 crew 100 seed 7: the science
    checkpoint's south door onto one tile between three consoles and a table, the supply checkpoint's onto two). One
    piece of loose furniture between the pocket and the room's other floor is lifted and set down against a wall
    elsewhere in the room, kept only when the room then has fewer doors onto a pocket and no piece of it loses its
    reach. Returns how many doors were opened up."""
    from forge import function as FN
    n = 0
    skip = set()
    doors = sorted((x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.has("/obj/machinery/door/airlock"))
    byarea = defaultdict(set)
    for (x, y, z), t in m.tiles.items():
        if z == 1 and t.area is not None:
            byarea[t.apath].add((x, y))
    for _ in range(16):
        v = FN.View(m)
        found = None
        for d, f, area, pocket in _pockets(m, v, doors, skip):
            room = byarea[area]
            rest = {p for p in room if v.walk(p) and not v.door(p)} - pocket
            if len(rest) >= POCKET_ROOM:
                found = (d, f, area, pocket, room, rest)
                break
        if not found:
            break
        d, f, area, pocket, room, rest = found
        near = [q for q in doors if any((q[0] + ex, q[1] + ey) in room for ex, ey in N4)]
        before = len([x_ for x_ in _pockets(m, v, near) if x_[2] == area])
        blockers = []
        for c in pocket:
            for dx, dy in N4:
                b = (c[0] + dx, c[1] + dy)
                if b in pocket or b == d or v.area(b) != area or v.wallish(b) or v.walk(b) or v.door(b):
                    continue
                # past it, room floor outside the pocket
                if any((b[0] + ex, b[1] + ey) in rest for ex, ey in N4):
                    blockers.append(b)
        # loose furniture only: a machine, a morgue tray or a big machine's anchor (the gateway, a generator) moved
        # off its spot stops working (t6 crew 80 seed 1 trial, 2026-12-06)
        blockers = [b for b in blockers if all(_pocket_loose(o, m.get(*b)) for o in m.get(*b).objs
                                                if FN.is_dense(o))]
        blockers.sort(key=lambda b: (sum(1 for o in m.get(*b).objs if FN.is_dense(o)), b))
        hand0 = len([r for r in FN.review(m, room) if r[0] == "hand"])
        done = False
        for b in blockers:
            t = m.get(*b)
            lift = [o for o in t.objs if FN.is_dense(o) or o.path.startswith("/obj/item")]
            t.objs = [o for o in t.objs if o not in lift]
            v2 = FN.View(m)
            if len(_door_pocket(m, v2, d, f, area)) <= POCKET_MAX:
                t.objs.extend(lift)
                continue
            put = None
            own = _floor_piece(m, v2, f, area, d) if os.environ.get("FN_KIT2", "0") != "0" else room
            for c in sorted(own, key=lambda c: (abs(c[0] - b[0]) + abs(c[1] - b[1]), c)):
                if c == b or c in pocket or not v2.stand(c) or not any(v2.wallish((c[0] + ex, c[1] + ey))
                                                                         for ex, ey in N4):
                    continue
                if any(v2.door((c[0] + ex, c[1] + ey)) for ex, ey in N4):
                    continue
                m.get(*c).objs.extend(lift)
                v3 = FN.View(m)
                # fewer doors of the room onto a pocket (a table moved between a room's two doors shut the other
                # one: crew 120 seed 4 trial), every piece still reached
                ok_ = len([x_ for x_ in _pockets(m, v3, near) if x_[2] == area]) < before
                if ok_ and len([r for r in FN.review(m, room) if r[0] == "hand"]) <= hand0:
                    put = c
                    break
                m.get(*c).objs = [o for o in m.get(*c).objs if o not in lift]
            if put is None:
                t.objs.extend(lift)
                continue
            log("door pockets: %s moved from %d,%d to %d,%d: the door at %d,%d opens into %s" % (
                ", ".join(o.path.rsplit("/", 1)[-1] for o in lift if FN.is_dense(o)), b[0], b[1], put[0], put[1],
                d[0], d[1], area.rsplit("/", 1)[-1]))
            n += 1
            done = True
            break
        if not done and os.environ.get("FN_KIT2", "0") != "0":
            done = _pocket_lane(m, v, d, f, area, pocket, room, rest, near, before, hand0, log)
            n += done
        if not done and os.environ.get("FN_KIT3", "0") != "0":
            done = _pocket_shut(m, v, d, f, area, pocket, room, near, hand0, log)
            n += done
            if done:
                doors.remove(d)     # a wall now
        if not done:
            # no piece to move: left as it is, and not looked at again
            skip.add((d, f))
            log("door pockets: the door at %d,%d opens onto %d tiles of %s, no piece moves" % (
                d[0], d[1], len(pocket), area.rsplit("/", 1)[-1]))
    return n


def DD_lamp(o):
    return o.path.startswith("/obj/machinery/light") and not o.path.startswith("/obj/machinery/light_switch")


DEPT_JOBS = {"medical": ("medical_doctor", "chemist", "geneticist", "virologist", "chief_medical_officer"),
             "science": ("scientist", "roboticist", "research_director"),
             "security": ("security_officer", "warden", "detective", "head_of_security"),
             "engineering": ("station_engineer", "chief_engineer"), "atmos": ("atmospheric_technician", "chief_engineer"),
             "cargo": ("cargo_technician", "quartermaster", "shaft_miner"),
             "service": ("bartender", "cook", "botanist", "janitor", "clown", "mime"),
             "civic": ("chaplain", "curator", "lawyer", "assistant"), "dorms": ("assistant",),
             "command": ("head_of_personnel",)}
_JOBACC = None


def job_access():
    """{job file name: set of access numbers} from code/modules/jobs/job_types (access = list(ACCESS_...)), the
    defines from code/__DEFINES/access.dm."""
    global _JOBACC
    if _JOBACC is None:
        import re
        root = CO.ROOT
        defs = {}
        for ln in open(os.path.join(root, "code", "__DEFINES", "access.dm"), encoding="utf-8", errors="replace"):
            mm = re.match(r"\s*#define\s+(ACCESS_\w+)\s+(\d+)", ln)
            if mm:
                defs[mm.group(1)] = int(mm.group(2))
        _JOBACC = {}
        jd = os.path.join(root, "code", "modules", "jobs", "job_types")
        for f in os.listdir(jd):
            txt = open(os.path.join(jd, f), encoding="utf-8", errors="replace").read()
            mm = re.search(r"\n\s*access = list\(([^)]*)\)", txt)
            if mm:
                _JOBACC[f[:-3]] = {defs[w] for w in re.findall(r"ACCESS_\w+", mm.group(1)) if w in defs}
    return _JOBACC


def _door_ok(t, acc):
    """A door tile its holder of access set `acc` opens (no access asked, or one it has)."""
    import doordb as DD
    a = next((o for o in t.objs if o.path.startswith(DD.AIRLOCK)), None)
    if a is None:
        return True
    ra = (a.get("req_access_txt") or "").strip('"')
    ro = (a.get("req_one_access_txt") or "").strip('"')
    need = [int(v) for v in ra.replace(" ", "").split(";") if v.strip().isdigit() and int(v) != 0]
    one = [int(v) for v in ro.replace(" ", "").split(";") if v.strip().isdigit() and int(v) != 0]
    return all(n in acc for n in need) and (not one or any(n in acc for n in one))


def job_reach(m, R=None):
    """[(x, y, text)]: rooms of a department its own jobs can't reach from the halls through doors their access
    opens (an engineer shut out of Engineering Storage, a scientist out of the lab)."""
    sys.path.insert(0, os.path.join(HERE, "..", "studies"))
    import stations as ST
    import doordb as DD
    R = R or rooms_of(m)
    JA = job_access()
    halls = [(x, y) for (x, y, z), t in m.tiles.items() if z == 1 and t.apath.startswith("/area/hallway") and DD._walk(t)]
    out = []
    cache = {}
    for area, tiles in sorted(R.items()):
        g = ST.group_of(area)
        jobs = DEPT_JOBS.get(g)
        if not jobs or area.startswith(("/area/science/test_area", "/area/ai_monitored/turret_protected")):
            continue
        # the jobs meant to go in: those whose access opens the area's own learned door (research's 47: scientist,
        # roboticist, RD; the RD's office's 30: the RD alone); each piece of the area (4+ tiles) must be reached by
        # the one with the least access among them. Pooled, the department's access hid a piece of the research
        # corridor behind the RD's 30 that the scientist never got into (f50/f51: no upgrades, no experiments)
        meant = _meant_jobs(area, jobs, JA)

        def reach(acc):
            key = frozenset(acc)
            if key not in cache:
                seen, q = set(halls), list(halls)
                while q:
                    p = q.pop()
                    for dx, dy in N4:
                        n = (p[0] + dx, p[1] + dy)
                        t = m.get(*n)
                        if n in seen or not DD._walk(t) or DD._shut(t) or not _door_ok(t, acc):
                            continue
                        seen.add(n)
                        if through_ok(t):
                            q.append(n)
                cache[key] = seen
            return cache[key]
        if meant:
            j0 = min(meant, key=lambda j: (len(JA.get(j, set())), j))
            seen = reach(JA.get(j0, set()))
            pcs = _pieces(tiles)
            for pc in pcs:
                if len(pc) < 4 or any(p in seen for p in pc):
                    continue
                # a piece with no airlock of its own is shut on purpose (a gas chamber behind its windows, a slime
                # pen behind its windoor and blast door): only a piece walked into by an airlock is judged, and the
                # area's main piece always
                if pc is not max(pcs, key=len) and not any(
                        (m.get(p[0] + dx, p[1] + dy) is not None and m.get(p[0] + dx, p[1] + dy).has("/obj/machinery/door/airlock"))
                        for p in pc for dx, dy in N4):
                    continue
                out.append(pc[0] + ("%s: none of %s gets in" % (area, j0),))
            continue
        acc = set()
        for j in jobs:
            acc |= JA.get(j, set())
        if not any(p in reach(acc) for p in tiles):
            out.append(tiles[0] + ("%s: none of %s gets in" % (area, "/".join(jobs)),))
    return out


# rooms a way in may end in but never pass through: their air turns (an R&D server heats its room over a shift and
# the bots' door rules turn back from bad air; f52's research corridor piece was reached only through the server
# room and the scientist never got in), or no one walks there (the burn chamber, the crystal's)
NO_THROUGH = ("/area/science/server", "/area/tcommsat/server", "/area/science/mixing/chamber", "/area/engine/supermatter")


def through_ok(t):
    return t is None or not t.apath.startswith(NO_THROUGH)


def _meant_jobs(area, jobs, JA):
    """The department's jobs whose access opens the area's own learned door (doordb, a door into it from a room),
    or [] when the learned door wants none of theirs."""
    import doordb as DD
    try:
        (lp, lk, lv), _ = DD.lookup(area, "room").most_common(1)[0]
    except (ValueError, IndexError):
        return []
    own = {int(v) for v in lv.strip('"').replace(" ", "").split(";") if v.isdigit() and int(v)}
    if not own:
        return []
    return [j for j in jobs if JA.get(j) and (own <= JA[j] if lk == "req_access_txt" else own & JA[j])]


def _pieces(tiles):
    left, out = set(tiles), []
    while left:
        s = left.pop()
        comp, q = [s], [s]
        while q:
            p = q.pop()
            for dx, dy in N4:
                n = (p[0] + dx, p[1] + dy)
                if n in left:
                    left.discard(n)
                    comp.append(n)
                    q.append(n)
        out.append(sorted(comp))
    return out


def _reach_all(m, halls):
    import doordb as DD
    seen, q = set(halls), list(halls)
    while q:
        p = q.pop()
        for dx, dy in N4:
            n = (p[0] + dx, p[1] + dy)
            if n not in seen and DD._walk(m.get(*n)):
                seen.add(n)
                q.append(n)
    return seen


def cards(m, want=None):
    """One line a room: its area, size, doors (style, access, what's beyond) and its machines."""
    import doordb as DD
    R = rooms_of(m)
    for area, tiles in sorted(R.items()):
        if want and want not in area:
            continue
        ts = set(tiles)
        doors = []
        for p in tiles:
            for dx, dy in N4:
                q = (p[0] + dx, p[1] + dy)
                t = m.get(*q)
                a = next((o for o in t.objs if o.path.startswith(DD.AIRLOCK)), None) if t is not None else None
                if a is not None:
                    s = DD.sides(m, *q)
                    beyond = [x[0] for x in s if x[0] != area] if s else ["?"]
                    acc = (a.get("req_access_txt") or a.get("req_one_access_txt") or "").strip('"')
                    doors.append("%s%s>%s" % (a.path.replace(DD.AIRLOCK, "") or "/", "[%s]" % acc if acc else "",
                                              (beyond[0] if beyond else area).replace("/area/", "")))
        c = Counter()
        for p in tiles:
            for o in m.get(*p).objs:
                if o.path.startswith(("/obj/machinery", "/obj/structure")) and not o.path.startswith(
                        ("/obj/machinery/light", "/obj/machinery/door", "/obj/machinery/atmospherics", "/obj/structure/cable",
                         "/obj/machinery/power/apc", "/obj/machinery/airalarm", "/obj/machinery/firealarm",
                         "/obj/structure/disposalpipe", "/obj/machinery/camera", "/obj/structure/sign",
                         "/obj/machinery/light_switch", "/obj/structure/window", "/obj/structure/grille")):
                    c[o.path.replace("/obj/machinery/", "m:").replace("/obj/structure/", "s:")] += 1
        print("%-44s %4d  doors %s" % (area, len(ts), " ".join(sorted(set(doors)))))
        print("      " + ", ".join("%s%s" % (k, " x%d" % n if n > 1 else "") for k, n in c.most_common(30)))


def summary(out):
    return {k: len(out.get(k, [])) for k in ("dead_door", "plain_door", "odd_door", "unreached", "closed", "diagonal", "stray_window", "blocked_driver", "floating_mount", "over_room",
                                              "over_type", "no_terminal", "no_apc", "no_power_door", "dark", "orphan", "big", "job_reach", "missing_room", "missing_kit", "missing_items",
                                              "use")}


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("path", nargs="?")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--rooms", nargs="?", const="")
    ap.add_argument("--stock", action="store_true")
    a = ap.parse_args()
    if a.stock:
        for rel in STOCK:
            m = dmm.read(os.path.join(CO.ROOT, "_maps", "map_files", rel))
            print("%-34s %s" % (rel.split("/")[-1], summary(audit(m, generated=False))), flush=True)
    if a.path:
        m = dmm.read(a.path)
        if a.rooms is not None:
            cards(m, a.rooms or None)
        out = audit(m)
        print("%-34s %s" % (os.path.basename(a.path), summary(out)))
        if a.list:
            for k, v in out.items():
                for x, y, text in v:
                    print("  %-11s %3d,%3d  %s" % (k, x, y, text))
