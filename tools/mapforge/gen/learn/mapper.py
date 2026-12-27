"""Department plans drawn the way a mapper draws them: the department's own hall first (a lobby at the front door
where the department has one, a stem back from it, a crossbar for a big department), then the rooms packed tight
along both sides of it, each room the size and shape of a real human room of its type, turned so that room's own
door faces the hall, and furnished with that human room's furniture where it stood (gen/learn/mapper.py furnish).

The user 2026-12-06, on the 2026-12-05 maps: "doors open up to rooms with 1 tile and desks surrounding it ... massive
empty open rooms, rooms that are way too cramped and not laid out correctly and entire departments that have
awkward layouts", and after reading how the human maps are built: "rebuild it so it fixes what doesn't match".
What didn't match (gen/learn/floorplan.py, the planner before): one straight corridor with a strip of rooms on each
side, the lobby wherever its strip slot fell, rooms sized from averages, and furniture placed group by group in free
spots (gen/learn/synth.py), so it stood loose in the middle of rooms.

    from gen.learn import mapper
    P = mapper.plan("medical", target, W, Dmax, salt)      # a floorplan.Plan (the same contract), or None
    python tools/mapforge/gen/learn/mapper.py medical 560 30          # one plan as text
    python tools/mapforge/gen/learn/mapper.py --check                 # every department, 8 seeds: placed share, faults

How a plan is drawn (frame: x along the hall front, y away from it, y = 0 the front wall):
1. The room list is floorplan's program (its sizes are tuned to the gate's bands). Each room gets an exemplar: a
   human room of its type, as near a full rectangle as there is and near the program's size (roomdb).
2. The hall: a lobby room at the front door if the department has one (LOBBY), the stem (2 or 3 wide) back from
   it, and for a department whose rooms need more hall frontage than the stem's two sides, a crossbar across. A few
   hall shapes are tried; the plan that places the most rooms in the least box wins.
3. Rooms in order (the work room first, then rooms humans put on the walkway, nearest the front, then the rest):
   each is tried at every hall wall cell as its door, in each turn that puts its exemplar's own hall door on that
   wall, and goes where it shares the most wall with what is placed already and leaves no sliver. A room no hall
   spot takes may go behind a placed room humans join it to, with a door between (a back room).
4. The hall is cut back to its last door; cells no room or hall uses are left out of the department (the outline is
   what the rooms make, not a box).
5. floorplan's own last steps: pieces (cells, pens) carved, walls between every two rooms, no corner-only wall
   joins, the corridor's area, every room reached from the front.
"""
import math
import os
import random
import sys
from collections import deque

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
import roomdb  # noqa: E402
import synth  # noqa: E402
import floorplan as FP  # noqa: E402

N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))
N8 = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]
SIDE = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}
CODE = {v: k for k, v in SIDE.items()}

# the room a department's public comes in through, at its front door (human maps: Meta, Delta, Box, Hippie)
LOBBY = {"medical": "/area/medical/medbay/lobby", "cargo": "/area/quartermaster/office",
         "dorms": "/area/crew_quarters/locker"}
# the room the department works in, placed first and nearest the front after the lobby
WORK = {"medical": "/area/medical/medbay/central", "science": "/area/science/lab", "security": "/area/security/main",
        "cargo": "/area/quartermaster/storage", "service": "/area/crew_quarters/bar", "command": "/area/bridge",
        "civic": "/area/library", "dorms": "/area/crew_quarters/dorms", "engineering": "/area/engine/engineering"}
WORK_AREAS = frozenset(WORK.values())
# back rooms and the rooms humans open them off (the human maps' door pairs, gen/learn/deptdb door): a back room
# goes behind one of these when it can, else on the hall toward the back; never off a lobby
PARENT = {"/area/ai_monitored/security/armory": ("/area/security/warden",),
          "/area/security/warden": ("/area/security/main", "/area/security/brig"),
          "/area/crew_quarters/heads/hos": ("/area/security/main",),
          # (not the server room: humans' opens onto the research hall, 7 of 8; behind the lab it never did, 0 of 6
          # science plans, fn_science_cargo S7, 2026-12-06)
          "/area/science/mixing": ("/area/science/storage", "/area/science/misc_lab"),
          "/area/medical/surgery": ("/area/medical/medbay/central", "/area/medical/sleeper", "/area/medical/cryo"),
          "/area/medical/genetics/cloning": ("/area/medical/genetics", "/area/medical/medbay/central"),
          "/area/medical/sleeper": ("/area/medical/medbay/central",),
          "/area/crew_quarters/kitchen/coldroom": ("/area/crew_quarters/kitchen",),
          "/area/crew_quarters/heads/captain/private": ("/area/crew_quarters/heads/captain",),
          "/area/tcommsat/server": ("/area/tcommsat/computer",),
          "/area/engine/engine_smes": ("/area/engine/engineering",),
          "/area/quartermaster/qm": ("/area/quartermaster/storage", "/area/quartermaster/office"),
          "/area/library/lounge": ("/area/library",),
          "/area/chapel/office": ("/area/chapel/main",),
          # every human mech bay opens into robotics (8 of 8; and onto a hall, 8 of 8). Drawn beside robotics on its
          # own (a placement bonus, a plan cost) it met robotics on 1 of 6 science plans; as its back room on 6 of 6
          "/area/science/robotics/mechbay": ("/area/science/robotics/lab",)}
# not the theatre off the bar: as a back room it met the bar on 4 of 6 service plans, placed on its own 5 of 6
# (fn_service theatre_bar, 2026-12-06)
# departments whose work area is their hall on the human maps (Meta's Medbay Central is the white T-hall, the
# Research Division science's): the hall is painted that area and the program's room of it gives its floor to the
# hall's width (a plaza where the stem meets the crossbar)
HALL_AREA = {"medical": "/area/medical/medbay/central", "science": "/area/science/research"}
# rooms with cells carved off them drawn at least this big, so the room left past the cells does its job: perma's
# common room keeps its garden, vendor, arcade and shower (human 52-99 tiles; an 88-tile prison kept 44 past its six
# cells, fn_security_command S16b, 2026-12-06)
PIECE_MIN = {"/area/security/prison": 110,
             # virology's six isolation cells and its lab (human 136 tiles, 39 of them the lab; crew 80 seed 1 t2's
             # 77-tile virology kept 2 cells)
             "/area/medical/virology": 110}
if os.environ.get("FN_KIT2", "0") != "0":
    # toxins' mixing lab with room for Box's burn chamber (about 45 tiles of it, fn_science_cargo.place_burn_chamber)
    # and the lab past it: human labs are 52-129 tiles with their chamber apart; t6 crew 80 seed 1's 66-tile lab took
    # the chamber and kept no wall spot for its pump, scrubber or freezer (2026-12-06)
    PIECE_MIN["/area/science/mixing"] = 105
    # the captain's office off the bridge (stock 6 of 6, fn_security_command C2): placed on its own it met the bridge
    # on 0 of 3 builds (t6, n29)
    PARENT["/area/crew_quarters/heads/captain"] = ("/area/bridge",)
    # surgery off the walkway or the treatment room, not cryo (fn_medical surgery_path, stock 8/8: walkway, observation,
    # prep or the ward; t6 crew 100 seed 7's surgery was reached only through cryo and maint)
    PARENT["/area/medical/surgery"] = ("/area/medical/medbay/central", "/area/medical/sleeper")
    # the brig with room for 3-4 timed cells and their hall (human brigs 117-206 tiles with their cells; t6 crew 80
    # seed 1's 70-tile brig carved 2, fn_security_command S1)
    if os.environ.get("MAPPER_BRIGMIN", "110") != "0":
        PIECE_MIN["/area/security/brig"] = int(os.environ.get("MAPPER_BRIGMIN", "110"))
if os.environ.get("FN_KIT3", "0") != "0":
    # Brig Control opens onto the brig or its hall on 7 of 7 stock maps (fn_security_command S2/S3); behind the
    # officers' room (placed first, as the work room) it never did on t6, r9-r12. MAPPER_WARDEN: hall (on the department
    # hall: 24 of 24 security plans onto the hall, the armory behind it 24 of 24), brig (behind the brig only: 24 of
    # 24, armory 19 of 24), main (the old pair: 5 of 24)
    _w = os.environ.get("MAPPER_WARDEN", "hall")
    if _w == "brig":
        PARENT["/area/security/warden"] = ("/area/security/brig",)
    elif _w == "hall":
        PARENT.pop("/area/security/warden", None)
    # the morgue big enough for its 8-13 trays and a way through (stock main morgues 30-55 tiles; 4 of 24 medical
    # plans drew 16-21, t7 crew 100's 16-tile morgue held 3 trays, 2026-12-06)
    PIECE_MIN["/area/medical/morgue"] = int(os.environ.get("MAPPER_MORGUEMIN", "30"))
    # the cloning room big enough for its pod, scanner and console with room to work (stock 16-39 tiles; crew 40's
    # plans drew 12-15 on 3 of 6, fn_medical med.clone_size)
    PIECE_MIN["/area/medical/genetics/cloning"] = 16
    if os.environ.get("MAPPER_THEATRE", "bar") == "bar":
        # the theatre's stage onto the bar (fn_service theatre_bar: stock bars and theatres share a wall). Placed on
        # its own it met the bar on 5 of 35 service plans and on 1 of 3 t8 builds; as the bar's back room on 22 of 35
        # (with the work room's weight below; scratch theatre/study.py, 2026-12-06). The earlier note under PARENT
        # (5 of 6 on its own) was measured before the public rooms and early musts
        PARENT["/area/crew_quarters/theatre"] = ("/area/crew_quarters/bar",)
    if os.environ.get("MAPPER_EDUCATION", "prison") == "prison":
        # the education chamber off the perma brig (stock: Delta and Meta, its one door into the prison; fn_security_command
        # S12). Placed on its own it took the security hall: t9 crew 100 and 120's "door brig <-> education" (2026-12-06)
        PARENT["/area/security/execution/education"] = ("/area/security/prison",)
# rooms stock maps give their own door onto the public hall (fn_security_command S8 courtroom 5/6, S9 detective 6/7,
# S14 law office 6/7, C3b HoP 6/7): drawn along the department's front wall, past which the public hall runs. On the
# t6 builds they sat on Security's own corridor and opened only inside Security (2026-12-06)
PUBLIC = ()
W_PUB = float(os.environ.get("MAPPER_WPUB", "6.0"))
# FN_KIT3: a public room with no spot on the front wall takes a door through it onto the public hall (the frame's front
# faces the hall: compose's halls ("F",), or its first `front` cells for a corner department). Only two rooms fit beside
# the stem at the front, so of security's courtroom, detective and law office the law office reached the front wall on 0
# of 12 plans (2026-12-06, scratch theatre/pubstudy.py), and on t8 crew 100 and 120 it had no hall or maint wall for its
# own door (fn_security_command S14, stock 6 of 7)
FRONT_DOORS = os.environ.get("FN_KIT3", "0") != "0" and os.environ.get("MAPPER_FRONTDOOR", "1") != "0"
PUB_FIRST = os.environ.get("MAPPER_PUBFIRST", "1") != "0"   # public rooms before the work room: Security 7 -> 15 of 24, command 0 -> 7 of 8
if os.environ.get("FN_KIT2", "0") != "0":
    PUBLIC = ("/area/security/courtroom", "/area/security/detectives_office", "/area/lawoffice",
              "/area/crew_quarters/heads/hop")
# rooms whose stock doors lead out of the department (morgue: maintenance 7 of 8, the hall 6 of 8, fn_medical
# morgue_exit): drawn against the department's outer wall, where maintenance or the hall runs past. On the t6 and r10
# crew 100 seed 7 plans the morgue sat between cryo, a patient room and the medbay walkway, and its bodies left
# through medbay (2026-12-06)
OUTER = ()
W_OUTER = float(os.environ.get("MAPPER_WOUTER", "6.0"))
OUTER_LAST = os.environ.get("MAPPER_OUTERLAST", "1") != "0"   # placed after the rest: the outside is known then
if os.environ.get("FN_KIT2", "0") != "0":
    OUTER = ("/area/medical/morgue",)
FILL_MIN = 0.85      # an exemplar's floor share of its own box, for the work room drawn as that box
BAY_MIN = int(os.environ.get("MAPPER_BAY", "2"))  # a 1-deep bay of a human room this long or longer is kept in its drawn shape
GROUND = os.environ.get("MAPPER_GROUND", "1") != "0"   # paint_ground: rooms keep their human floors
BOX_FILL = 0.95      # an exemplar this full of its box is drawn as the box (a 1-tile notch in a big room); a less
                     # full one keeps its own shape: humans' rooms fill their box 0.4-0.6 of the time, the plans
                     # boxing every room past 0.85 made 0.88-1.00 (roomstats.py, 2026-12-06)
RECT_COST = float(os.environ.get("MAPPER_RECT", "12.0"))  # score added to a plain drawn rectangle against a human
                     # room's own shape at the same spot (4 let a fitting human room lose on wall shared in about
                     # half the bare rooms, whyrect; 12: bare rooms 22% -> 18% of plans' rooms, 2026-12-06)
EX_FILL = 0.55       # exemplars at least this full of their box are drawn (a thinner one is a corridor-like room)
EX_TRIES = 4         # exemplars tried per room (nearest the program's size first)
SIZE_SPREAD = float(os.environ.get("MAPPER_SPREAD", "0.6"))  # an exemplar's size within exp(+-this) of the program's
                     # size, when there is one that close (0.4 with OVER_COST 1 trimmed the medical median 28 to 27 but
                     # raised its rectangles 0.50 to 0.69, roomstats.py 4 seeds, 2026-12-06: kept 0.6)
OVER_COST = float(os.environ.get("MAPPER_OVER", "0.0"))  # extra cost per log unit an exemplar is over the program's size
SHAPES = 10          # hall shapes tried per plan
# FN_KIT3: a must-have room a packing left out is placed early in the next ones (after the public rooms and the work
# room). Crew 40 seed 2 had no morgue, xenobiology or prison in any of t7's 4 rounds: the optional rooms ranked
# before them filled the 20-22 wide frames, and the morgue (an outer room) went last of all (2026-12-06)
EARLY_MUSTS = os.environ.get("FN_KIT3", "0") != "0" and os.environ.get("MAPPER_EARLY", "1") != "0"
MIN_KEPT = os.environ.get("FN_KIT3", "0") != "0" and os.environ.get("MAPPER_MINKEPT", "1") != "0"
# FN_KIT3: rooms the department checks find on every stock map that the must list (room types on every human station
# family but one) leaves out, as must rooms in the plan search: the operating room (fn_medical med.surgery, stock 8 of
# 8; crew 40's medical plans left it out 2 of 6, and r17 crew 40 had no operating table)
EXTRA_MUST = ("/area/medical/surgery",) if EARLY_MUSTS else ()
_MUST = None


def _must():
    """floorplan's must rooms and EXTRA_MUST."""
    global _MUST
    if _MUST is None:
        _MUST = set(FP._must()) | set(EXTRA_MUST)
    return _MUST
MAX_ASPECT = 3.2     # a room's box at most this long against its depth (a long room is a corridor)
RUN_MAX = 18         # a department hall's straight stretch on the human maps runs about this long at most
W_WORK = 1.6         # score per hall step from the front door: the work room
W_FRONT = 0.8        # a walkway room (humans' front share 0.5+)
W_BACK = -0.3        # a room humans keep off the walkway (toward the back)
# the rooms most human maps have placed before the rest: the service plans left the kitchen and hydroponics out (8 of
# 8 maps have them) and placed an abandoned gambling den (1 of 8) and a marketing den (2 of 8) in the floor they needed
# (deptview service, 4 seeds, 2026-12-06)
CORE_FIRST = os.environ.get("MAPPER_CORE", "1") != "0"   # core rooms left out of plans 10 -> 4 (36 plans)
CORE_SHARE = 0.75    # a type on at least this share of the human maps (roomdb) is core
_SHARE = {}


def map_share(area):
    """The share of the human maps (roomdb) with a room of this type."""
    if not _SHARE:
        from collections import defaultdict
        maps, allm = defaultdict(set), set()
        for rec in roomdb.rooms():
            maps[rec["area"]].add(rec["map"])
            allm.add(rec["map"])
        _SHARE.update({a: len(v) / float(len(allm)) for a, v in maps.items()})
    return _SHARE.get(area, 0.0)


# ------------------------------------------------------------------------------------------------ exemplars
_EX = {}


def _box(cells):
    xs = [c[0] for c in cells]
    ys = [c[1] for c in cells]
    return min(xs), min(ys), max(xs), max(ys)


def exemplars(area, back=False):
    """The human rooms of a type a room can be drawn as: [(record, fill, w, h)], main rooms for a main room. Falls
    back to the type's parent (a /area/medical/sleeper has no rooms on some maps: /area/medical's)."""
    key = (area, back)
    if key in _EX:
        return _EX[key]
    rs = [r for r in roomdb.rooms() if r["area"] == area and r["motifs"] and r["doors"]]
    pick = [r for r in rs if r.get("main", True) != back]
    if pick:
        rs = pick
    if not rs:
        parent = area.rsplit("/", 1)[0]
        rs = [r for r in roomdb.rooms() if (r["area"] == parent or r["area"].startswith(parent + "/"))
              and r["motifs"] and r["doors"]]
    out = []
    for r in rs:
        fl = [(f[0], f[1]) for f in r["floor"]]
        x0, y0, x1, y1 = _box(fl)
        w, h = x1 - x0 + 1, y1 - y0 + 1
        if max(w, h) > MAX_ASPECT * min(w, h) or min(w, h) < 2:
            continue
        out.append((r, len(fl) / float(w * h), w, h))
    _EX[key] = out
    return out


def _rect_option(size, r, deep=None):
    """A plain rectangle of about `size` tiles as an exemplar-shaped option (no furniture of its own: synth fills
    it), its door in the middle of a long side. deep: that many tiles back from the door side, the rest along it."""
    best = None
    if deep:
        best = (0, max(deep, int(round(size / float(deep)))), deep)
    for w in range(3, 20) if best is None else ():
        h = max(3, int(round(size / float(w))))
        if max(w, h) > 2.2 * min(w, h):
            continue
        c = abs(w * h - size) + 0.5 * abs(w - h * 1.3)
        if best is None or c < best[0]:
            best = (c, w, h)
    _, w, h = best
    rec = dict(floor=[[x, y, 0] for x in range(w) for y in range(h)], doors=[[w // 2, -1, 2, "/area/hallway"]],
               area="", motifs=[], mounts=[], tiles=w * h, map="(drawn)")
    return (rec, 1.0, w, h)


def pick_exemplars(area, size, r, back=False, work=False):
    """Up to EX_TRIES exemplars for a room of `size` tiles: full rectangles near the size first (only those for the
    work room, the department's biggest: an irregular human one is a box of bare floor round its shape)."""
    ex = exemplars(area, back)
    if not ex:
        return [_rect_option(size, r)]
    good = [e for e in ex if e[1] >= EX_FILL] or ex
    if work:
        good = [e for e in ex if e[1] >= FILL_MIN]
    if work and not good:
        return [_rect_option(size, r)]

    def eff(e):
        return len(shape_of(e[0], e[1])[0])

    def cost(e):
        lr = math.log(eff(e) / float(max(4.0, size)))
        return abs(lr) + OVER_COST * max(0.0, lr) + 0.35 * r.random()
    good.sort(key=cost)
    near = [e for e in good if abs(math.log(eff(e) / float(max(4.0, size)))) <= SIZE_SPREAD]
    return (near or good)[:EX_TRIES]


def hall_doors(rec, corr_area=None):
    """The exemplar's door cells that open onto a hall or its department's walkway (its own way in), else every
    door: [(x, y, side)] in the record's coordinates, the middle of each run of door cells."""
    ds = rec["doors"]
    pick = [d for d in ds if d[3].startswith("/area/hallway") or (corr_area and d[3] == corr_area)
            or d[3].startswith(("/area/medical/medbay/central", "/area/science/research", "/area/security/brig"))]
    pick = pick or [d for d in ds if d[3] != rec["area"]] or ds
    cells = {(d[0], d[1]): d[2] for d in pick}
    out, seen = [], set()
    for c in sorted(cells):
        if c in seen:
            continue
        run, q = [], [c]
        while q:
            a = q.pop()
            if a in seen or a not in cells:
                continue
            seen.add(a)
            run.append(a)
            q.extend((a[0] + dx, a[1] + dy) for dx, dy in N4)
        run.sort()
        mid = run[len(run) // 2]
        out.append((mid[0], mid[1], cells[mid]))
    return out


def _largest_rect(cells):
    """The largest rectangle of floor inside a cell set (squarer on a tie): (x0, y0, x1, y1)."""
    x0, y0, x1, y1 = _box(cells)
    best = None
    for ya in range(y0, y1 + 1):
        for xa in range(x0, x1 + 1):
            if (xa, ya) not in cells:
                continue
            xmax = x1
            for yb in range(ya, y1 + 1):
                xb = xa
                while xb + 1 <= xmax and (xb + 1, yb) in cells:
                    xb += 1
                if (xa, yb) not in cells:
                    break
                xmax = min(xmax, xb)
                w, h = xmax - xa + 1, yb - ya + 1
                key = (w * h, -abs(w - h))
                if best is None or key > best[0]:
                    best = (key, (xa, ya, xmax, yb))
    return best[1]


def _clean_shape(fl):
    """A human room's floor as a mapper would draw it here: its largest rectangle, and any wing off it at least 2
    deep and 2 wide (an L or a T); the 1-cell doorway nooks, bumps and spurs a human room has from the walls round it
    on its own map are left out (crew 80 seed 1: a sleeper's door nook made a 1-tile passage through a double wall)."""
    fl = set(fl)
    xa, ya, xb, yb = _largest_rect(fl)
    R = {(x, y) for x in range(xa, xb + 1) for y in range(ya, yb + 1)}
    rest = fl - R
    keep = set(R)
    seen = set()
    for c in sorted(rest):
        if c in seen:
            continue
        comp, q = set(), [c]
        while q:
            a = q.pop()
            if a in seen or a not in rest:
                continue
            seen.add(a)
            comp.add(a)
            q.extend((a[0] + dx, a[1] + dy) for dx, dy in N4)
        # the wing's cells that sit in a 2x2 block of the wing
        op = set()
        for (x, y) in comp:
            for bx in (x - 1, x):
                for by in (y - 1, y):
                    blk = {(bx, by), (bx + 1, by), (bx, by + 1), (bx + 1, by + 1)}
                    if blk <= comp:
                        op |= blk
        touch = sum(1 for (x, y) in op for dx, dy in N4 if (x + dx, y + dy) in R)
        if len(op) >= 4 and touch >= 2:
            keep |= op
            continue
        # a bay: a straight 1-deep run of BAY_MIN+ cells all along the rectangle's side (a window bay, a counter
        # recess); a single nub or a spur off a door is still left out
        if BAY_MIN and len(comp) >= BAY_MIN and all(any((x + dx, y + dy) in R for dx, dy in N4) for (x, y) in comp) and                 (len({x for x, _ in comp}) == 1 or len({y for _, y in comp}) == 1):
            keep |= comp
    return keep


_SHAPES = {}


def _rkey(rec):
    """A cache key for an exemplar: a human room's own id (roomdb keeps them), a drawn rectangle's size (those are
    made afresh per call, and a freed dict's id comes back)."""
    k = rec.get("_rk")
    if k is None:
        if rec.get("map") == "(drawn)":
            fl = rec["floor"]
            k = ("drawn", max(f[0] for f in fl), max(f[1] for f in fl))
        else:
            k = id(rec)
        rec["_rk"] = k
    return k


def shape_of(rec, fill):
    """(floor cells, hall doors) of an exemplar as drawn: its box when its floor nearly fills it, else its cleaned
    shape (_clean_shape); each hall door moved in to the drawn floor's wall where a dropped nook held it."""
    key = _rkey(rec)
    if key in _SHAPES:
        return _SHAPES[key]
    fl = {(f[0], f[1]) for f in rec["floor"]}
    if fill >= BOX_FILL or rec.get("map") == "(drawn)":
        x0, y0, x1, y1 = _box(fl)
        cells = {(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)}
    else:
        cells = _clean_shape(fl)
    doors = []
    for x, y, side in hall_doors(rec):
        ix, iy = SIDE[side]
        ix, iy = -ix, -iy                       # from the door into the room
        p = (x + ix, y + iy)
        n = 0
        while p not in cells and n < 4:
            p = (p[0] + ix, p[1] + iy)
            n += 1
        if p not in cells:
            continue
        d = (p[0] - ix, p[1] - iy)
        if d in cells:
            continue
        doors.append((d[0], d[1], side))
    _SHAPES[key] = (frozenset(cells), doors)
    return _SHAPES[key]


_TURNED = {}
_TURNED_SET = {}
_ORIENT = {}


def _turned_set(rec, k):
    key = (_rkey(rec), k)
    if key not in _TURNED_SET:
        _TURNED_SET[key] = frozenset(_TURNED[key])
    return _TURNED_SET[key]


def orient(rec, fill, door, want_side):
    """The turns k (synth._xf) that put the exemplar door's room side on `want_side` (the room's side toward the
    hall): [(k, drawn floor cells turned, door turned)]."""
    okey = (_rkey(rec), door, want_side)
    got = _ORIENT.get(okey)
    if got is not None:
        return got
    out = []
    x, y, side = door
    cells, _ = shape_of(rec, fill)
    for k in range(8):
        if synth._xf_mask(k, side) != want_side:
            continue
        key = (_rkey(rec), k)
        if key not in _TURNED:
            _TURNED[key] = [synth._xf(k, c[0], c[1]) for c in cells]
        out.append((k, _TURNED[key], synth._xf(k, x, y)))
    _ORIENT[okey] = out
    return out


# ------------------------------------------------------------------------------------------------ the plan
class Grid:
    """What a plan has claimed so far: floor cells by owner (room index, or -1 for the hall), door cells, and cells a
    floor may not take (a door's two sides, so every door stands in a straight wall). near: cell -> {owner: count}
    of the floor within one cell of it, so the one-wall-line test is a lookup."""

    def __init__(self, W, D):
        self.W, self.D = W, D
        self.own = {}
        self.doors = set()
        self.block = set()
        self.near = {}

    def inside(self, c):
        return 1 <= c[0] <= self.W - 2 and 1 <= c[1] <= self.D - 1

    def free_for(self, cells, me):
        """Cells a room `me` may take as floor: inside the frame, unclaimed, never a door or a door's side, and no
        other owner's floor within one cell (one wall line between any two places, never a corner-only join)."""
        own, near, doors, block = self.own, self.near, self.doors, self.block
        w2, d1 = self.W - 2, self.D - 1
        for c in cells:
            if not (1 <= c[0] <= w2 and 1 <= c[1] <= d1) or c in own or c in doors or c in block:
                return False
            s = near.get(c)
            if s and (len(s) > 1 or me not in s):
                return False
        return True

    def take(self, cells, me):
        near = self.near
        for c in cells:
            self.own[c] = me
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    d = near.setdefault((c[0] + dx, c[1] + dy), {})
                    d[me] = d.get(me, 0) + 1

    def release(self, cells):
        near = self.near
        for c in cells:
            me = self.own.pop(c, None)
            if me is None:
                continue
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    d = near.get((c[0] + dx, c[1] + dy))
                    if d is not None and me in d:
                        d[me] -= 1
                        if d[me] <= 0:
                            del d[me]

    def door(self, w, along):
        """A door at w; its two sides along the wall line stay wall."""
        self.doors.add(w)
        for s in (1, -1):
            self.block.add((w[0] + along[0] * s, w[1] + along[1] * s))


def _room_cells(fl, off):
    """A room's cells: its exemplar's drawn floor (shape_of), turned, moved to `off`."""
    return {(x + off[0], y + off[1]) for x, y in fl}


def _hall_cells(W, D, sx, cw, y0, y1, bar=None):
    """The stem x in [sx, sx + cw), y in [y0, y1]; bar: (yb, xa, xb) a crossbar of cw rows from yb, x in [xa, xb]."""
    cells = {(x, y) for x in range(sx, sx + cw) for y in range(y0, y1 + 1)}
    if bar is not None:
        yb, xa, xb = bar
        cells |= {(x, y) for x in range(xa, xb + 1) for y in range(yb, yb + cw)}
    return {c for c in cells if 1 <= c[0] <= W - 2 and 1 <= c[1] <= D - 1}


def _dist(hall, starts):
    d = {}
    q = deque()
    for s in starts:
        if s in hall:
            d[s] = 0
            q.append(s)
    while q:
        c = q.popleft()
        for dx, dy in N4:
            n = (c[0] + dx, c[1] + dy)
            if n in hall and n not in d:
                d[n] = d[c] + 1
                q.append(n)
    return d


def _slots(G, hall, dist):
    """Door spots on the hall's walls: (distance from the front along the hall, wall cell w, u: the direction from
    the hall into the room)."""
    out = []
    for c in hall:
        for dx, dy in N4:
            w = (c[0] + dx, c[1] + dy)
            if w in hall or w in G.own or not G.inside(w) and not (0 < w[0] < G.W - 1 and 0 < w[1] < G.D):
                continue
            # the wall line runs across u; both its neighbours along it must be wall-able (not hall floor)
            side = ((w[0] + dy, w[1] + dx), (w[0] - dy, w[1] - dx))
            if any(s in hall for s in side):
                continue
            out.append((dist.get(c, 999), w, (dx, dy)))
    out.sort()
    return out


def _place(G, rooms, i, rec_opts, slots, hall, front_val, r, work=False, pub=False, outer=False):
    """Room i's best spot: each exemplar, each hall (or parent-wall) slot, each turn that puts the exemplar's door on
    that wall. Returns (score, cells, door w, u, k, rec, off) or None."""
    best = None
    for rec, fill, ew, eh in rec_opts:
        doors_ = shape_of(rec, fill)[1]
        for dist_, w, u in slots:
            want = CODE[(-u[0], -u[1])]
            fr = (w[0] + u[0], w[1] + u[1])
            if not G.free_for((fr,), i):
                continue
            for dx_, dy_, side in doors_:
                for k, fl, dturn in orient(rec, fill, (dx_, dy_, side), want):
                    # the door's own floor tile is the room's
                    if (dturn[0] + u[0], dturn[1] + u[1]) not in _turned_set(rec, k):
                        continue
                    off = (w[0] - dturn[0], w[1] - dturn[1])
                    if not G.free_for(((x + off[0], y + off[1]) for x, y in fl), i):
                        continue
                    cells = _room_cells(fl, off)
                    sc = _score(G, cells, i, dist_, front_val, hall, work)
                    if pub:
                        # its own stretch of the front wall, clear of the front doors
                        fw = sum(1 for c in cells if c[1] == 1 and (c[0], 0) not in G.doors)
                        sc -= W_PUB * min(fw, 3) / 3.0
                    if outer is not False:
                        # wall facing the department's outside (free cells joined to the frame's border, `outer`) or
                        # the front wall past the front doors: the room's way out
                        ow = 0
                        for c in cells:
                            for dx, dy in N4:
                                w = (c[0] + dx, c[1] + dy)
                                if w in cells:
                                    continue
                                if (w[1] == 0 and w not in G.doors) or (w[0] + dx, w[1] + dy) in outer:
                                    ow += 1
                        sc -= W_OUTER * min(ow, 3) / 3.0
                    sc += 0.2 * r.random() + (RECT_COST if rec.get("map") == "(drawn)" else 0.0)
                    if best is None or sc < best[0]:
                        best = (sc, cells, w, u, k, rec, off)
    return best


def _score(G, cells, me, dist_, front_val, hall, work=False):
    """Lower is better: near the front for a walkway room (far for a back one), wall shared with what is placed (a
    tight plan), and no sliver of 1-2 cells left between this room and a neighbour."""
    own = G.own
    w2, d1 = G.W - 2, G.D - 1
    shared = sliver = edge = 0
    for c in cells:
        cx, cy = c
        for dx, dy in N4:
            w = (cx + dx, cy + dy)
            if w in cells:
                continue
            b = (w[0] + dx, w[1] + dy)
            if not (1 <= w[0] <= w2 and 1 <= w[1] <= d1):
                edge += 1
            if b in own:
                shared += 1
                continue
            # a gap of one or two free cells then floor: a sliver no room can use
            if 1 <= b[0] <= w2 and 1 <= b[1] <= d1 and ((b[0] + dx, b[1] + dy) in own or
                                                        (b[0] + 2 * dx, b[1] + 2 * dy) in own):
                sliver += 1
    # the work room and the walkway rooms as near the front door as they go; rooms humans keep off the walkway
    # toward the back
    pos = dist_ * (W_WORK if work else W_FRONT if front_val >= 0.5 else W_BACK)
    return pos - 1.0 * shared + 2.5 * sliver - 0.1 * edge


def _parent_slots(G, placed, me_area):
    """Door spots on placed rooms' outer walls for a back room: the parent rooms a human map joins this type to
    (doordb), every wall cell of theirs with free cells past it."""
    out = []
    want = PARENT.get(me_area, ())
    for j, pr in placed.items():
        if pr["area"] not in want or pr.get("lobby"):
            continue
        for c in pr["F"]:
            for dx, dy in N4:
                w = (c[0] + dx, c[1] + dy)
                b = (w[0] + dx, w[1] + dy)
                if w in G.own or w in G.doors or b in G.own or not G.inside(b):
                    continue
                side = ((w[0] + dy, w[1] + dx), (w[0] - dy, w[1] - dx))
                if any(G.own.get(s) not in (None,) for s in side):
                    continue
                if any((w[0] + ex, w[1] + ey) in G.doors for ex, ey in N8):
                    continue
                out.append((50, w, (dx, dy), j))
    return out


def _front_slots(G, fhi):
    """Door spots in the front wall (y = 0) up to x = fhi, where it faces the hall: clear of the department's front
    doors and the frame's corners, the room's door tile behind still free."""
    out = []
    for x in range(2, min(G.W - 3, fhi) + 1):
        w = (x, 0)
        if w in G.doors or any((x + ex, ey) in G.doors for ex, ey in N8) or not G.free_for(((x, 1),), -2):
            continue
        out.append((0, w, (0, 1)))
    return out


def _try(dept, prog, W, D, shape, r, early=(), fhi=None):
    """One hall shape packed with the program. Returns a result dict or None. early: must-have rooms another packing
    of this shape left out, placed right after the public rooms and the work room (an outer room among them loses its
    place at the end)."""
    cw, sx, lobby_on, stem_y1, bar = shape
    G = Grid(W, D)
    M_front = _front_vals()
    rooms = []            # dicts: area, F, door, k, rec, off, back
    order = [it for it in prog if it[0] != HALL_AREA.get(dept)]
    plaza = sum(sz for a, sz in prog if a == HALL_AREA.get(dept))
    lob = LOBBY.get(dept) if lobby_on else None
    lob_item = next((it for it in order if it[0] == lob), None)
    hall = set()
    front = set()
    y_stem0 = 1
    if lob_item is not None:
        # the lobby at the front door: its exemplar's hall door on the front wall (y = 0) over the stem
        opts = pick_exemplars(lob, lob_item[1], r)
        done = None
        for rec, fill, ew, eh in opts:
            for dx_, dy_, side in shape_of(rec, fill)[1]:
                for k, fl, dturn in orient(rec, fill, (dx_, dy_, side), 2):
                    w = (sx + cw // 2, 0)
                    off = (w[0] - dturn[0], w[1] - dturn[1])
                    cells = _room_cells(fl, off)
                    if (w[0], 1) not in cells or not G.free_for(cells, 0) or max(c[1] for c in cells) > D // 2:
                        continue
                    # the stem starts behind it: the lobby's back row holds the stem's middle column
                    if (sx + cw // 2, max(c[1] for c in cells)) not in cells:
                        continue
                    done = (cells, w, k, rec, off)
                    break
                if done:
                    break
            if done:
                break
        if done is not None:
            cells, w, k, rec, off = done
            G.take(cells, 0)
            rooms.append(dict(area=lob, F=set(cells), door=w, k=k, rec=rec, off=off, back=False, lobby=True))
            front.add(w)
            G.door(w, (1, 0))
            ly1 = max(c[1] for c in cells)
            y_stem0 = ly1 + 2
            # the lobby's way into the department: a door in its back wall at the stem
            bd = (sx + cw // 2, ly1 + 1)
            G.door(bd, (1, 0))
            rooms[-1]["door2"] = bd
            order = [it for it in order if it is not lob_item]
    hall = _hall_cells(W, D, sx, cw, y_stem0, stem_y1, bar)
    # (the work area's floor, `plaza`, is the hall itself: a bulge where the stem meets the crossbar left notches
    # no room could fill, crew 80 seed 1 medical 2026-12-06)
    hall = {c for c in hall if c not in G.own}
    G.take(hall, -1)
    if not front:
        front = {(x, 0) for x in range(sx, sx + cw)}
        for f in front:
            G.doors.add(f)
    dist = _dist(hall, [c for c in hall if c[1] == y_stem0])
    # the work room first, then walkway rooms (humans' front share) nearest the front, then the rest by size
    work = WORK.get(dept)
    must_ = _must() if early else ()

    def rank(it):
        a, sz = it
        fv = M_front.get(a, 0.5)
        # with early rooms, every must room before any optional one (crew 40's law office, a public room, went before
        # the brig and prison); early rooms smallest first (its 175-tile prison went before its 110-tile brig and took
        # the room both could have had at a smaller size)
        return (OUTER_LAST and a in OUTER and a not in early, bool(early) and a not in must_,
                not (PUB_FIRST and a in PUBLIC), a != work, a not in early,
                sz if a in early else 0, CORE_FIRST and map_share(a) < CORE_SHARE, -(fv >= 0.5), -fv if fv >= 0.5 else -sz)
    order.sort(key=rank)
    # a back room after the room it opens off
    for _ in range(3):
        for i_, (a, sz) in enumerate(list(order)):
            ps_ = [j for j, (b, _) in enumerate(order) if b in PARENT.get(a, ())]
            if ps_ and min(ps_) > i_:
                order.insert(min(ps_), order.pop(i_))
    placed = {i: rm for i, rm in enumerate(rooms)}
    left = []
    pieces = FP.pieces()
    for a, sz in order:
        i = len(rooms)
        fv = M_front.get(a, 0.5)
        sz = max(sz, PIECE_MIN.get(a, 0))
        # a room with cells, pens or cabins carved off it (floorplan.carve) is drawn the program's size, as a plain
        # rectangle: its human main room alone is a fraction of it
        opts = [_rect_option(sz, r)] if a in pieces else pick_exemplars(a, sz, r, work=(a == work))
        if a in pieces and a in early:
            # a must room another packing left out: drawn smaller (never under its piece minimum), as the bigger
            # option always won on shared wall. Crew 40's security asked a 156-175 tile prison and a 110-tile brig of
            # a 328-tile department: one of them fit, or both and the warden and armory were left out. Long shallow
            # ones too, for a room beside a stem in a narrow frame (its 110-tile brig came out 12 x 9, door on the long
            # side: 9 deep where the stem left 8)
            szs = sorted({int(max(PIECE_MIN.get(a, 0), sz * f)) for f in (0.8, 0.65)}, reverse=True)
            opts = [_rect_option(s_, r) for s_ in szs] + [_rect_option(s_, r, deep=d) for s_ in szs for d in (7, 8)]
        if a not in pieces:
            opts = opts + [_rect_option(sz, r), _rect_option(sz * 0.75, r)]
            if MIN_KEPT and a in PIECE_MIN:
                # FN_KIT3: none under its minimum. Toxins' mixing lab (105, room for the 34-tile burn chamber) came out
                # 65-95 at crew 80 and 0-88 at crew 40 (the 0.75 rectangle and smaller exemplars): r17 crew 40's 71
                # tiles kept 37 past the chamber, and no freezer, tank dispenser, pump or scrubber fit (T4 T5 T7)
                opts = [o for o in opts if len(shape_of(o[0], o[1])[0]) >= 0.9 * PIECE_MIN[a]] or [_rect_option(sz, r)]
        if not opts:
            left.append((a, sz))
            continue
        slots = _slots(G, hall, dist)
        got = None
        back = False
        if a in PARENT:
            # behind a room it opens off on the human maps, when one is placed
            ps = _parent_slots(G, placed, a)
            got = _place(G, rooms, i, opts, [(0, w, u) for d, w, u, _ in ps], hall, fv, r) if ps else None
            back = got is not None
        if got is None:
            got = _place(G, rooms, i, opts, slots, hall, fv, r, work=(a == work), pub=(a in PUBLIC),
                         outer=_outside(G) if a in OUTER else False)
        if FRONT_DOORS and fhi and a in PUBLIC and not (got is not None and any(c[1] == 1 for c in got[1])):
            # no spot on the front wall beside the stem: a door through the front wall onto the hall
            fs_ = _front_slots(G, fhi)
            got2 = _place(G, rooms, i, opts, fs_, hall, fv, r, pub=True) if fs_ else None
            if got2 is not None:
                got, back = got2, False
        if got is None:
            left.append((a, sz))
            continue
        sc, cells, w, u, k, rec, off = got
        G.take(cells, i)
        G.door(w, (abs(u[1]), abs(u[0])))
        rm = dict(area=a, F=set(cells), door=w, k=k, rec=rec if rec.get("motifs") else None, off=off, back=back)
        rooms.append(rm)
        placed[i] = rm
    return dict(G=G, rooms=rooms, hall=hall, front=front, left=left, shape=shape)


_FRONT = None


def _front_vals():
    global _FRONT
    if _FRONT is None:
        import deptdb
        _FRONT = deptdb.model()["front"]
    return _FRONT


def _trim_hall(res):
    """The hall cut back to what its doors use, a whole cross-section at a time: the stem from its far end, each
    crossbar arm from its tip, while no door opens off the section being cut and the junction is not reached."""
    G, hall = res["G"], res["hall"]
    cw, sx, lob, stem_y1, bar = res["shape"]
    doors = set(G.doors)

    def touched(cells):
        return any((p[0] + dx, p[1] + dy) in doors for p in cells for dx, dy in N4)

    def cut(cells):
        for p in cells:
            hall.discard(p)
        G.release(cells)
    if bar is not None:
        yb, xa, xb = bar
        # each arm from its tip toward the stem (the columns of the crossbar's cw rows)
        for xs in (range(xa, sx), range(xb, sx + cw - 1, -1)):
            for x in xs:
                col = [(x, y) for y in range(yb, yb + cw) if (x, y) in hall]
                if not col:
                    continue
                if touched(col):
                    break
                cut(col)
        top = yb + cw - 1
    else:
        top = None
    # the stem from its far end back toward the front (past the crossbar when the crossbar's rows hold no door)
    ys = sorted({c[1] for c in hall if sx <= c[0] < sx + cw}, reverse=True)
    for y in ys:
        row = [(x, y) for x in range(sx, sx + cw) if (x, y) in hall]
        if not row:
            continue
        if bar is not None and bar[0] <= y <= top:
            # a crossbar row: only once both its arms are gone
            if any((x, y) in hall for x in range(bar[1], bar[2] + 1) if not sx <= x < sx + cw):
                break
        if touched(row):
            break
        cut(row)
    return res


WING_MIN = 3          # a wing grown off part of a room's side is at least this many cells long
GROW_CAP = 1.3        # a room grows into the gaps round it to at most this times its drawn size


_TYPE_MAX = {}


def _type_max(area):
    """The biggest stock room of the area's type (forge/room_stats, the gate's "oversized rooms" peers), or None when
    the stock maps have fewer than 3. Only with FN_KIT2: t6 crew 120 seed 4's janitor's closet grew to 25 tiles
    against the stock 24 and failed the gate's hard check (2026-12-06)."""
    if os.environ.get("FN_KIT2", "0") == "0":
        return None
    if area not in _TYPE_MAX:
        from forge import room_stats as RS
        kind = RS.type_of(area)
        sizes = [p_.stats["tiles"] for p_ in RS.peers(kind)] if kind else []
        _TYPE_MAX[area] = int(max(sizes)) if len(sizes) >= 3 else None
        if _TYPE_MAX[area] is not None and os.environ.get("FN_KIT3", "0") != "0":
            # FN_KIT3: room for its doors, whose tiles join the room after the plan (audit.door_owner): t7 crew 120's
            # janitor's closet (24 + its door) and garden (50 + its door) were each 1 over the stock max (2026-12-06)
            _TYPE_MAX[area] -= 2
    return _TYPE_MAX[area]


def _outside(G):
    """Free frame cells joined to the frame's border with no room or hall cell beside them: the department's outside
    (what _grow_edges keeps clear)."""
    W, D = G.W, G.D
    near = set()
    for c in G.own:
        for dx, dy in N8:
            near.add((c[0] + dx, c[1] + dy))
    near |= set(G.own) | G.doors | G.block
    q = deque((x, y) for x in range(W) for y in range(D + 1) if (x in (0, W - 1) or y in (0, D)) and (x, y) not in near)
    out = set(q)
    while q:
        c = q.popleft()
        for dx, dy in N4:
            n = (c[0] + dx, c[1] + dy)
            if 0 <= n[0] < W and 0 <= n[1] <= D and n not in out and n not in near:
                out.add(n)
                q.append(n)
    return out


def _grow_edges(res, cap=GROW_CAP, rounds=6):
    """Rooms pushed out a whole side at a time into the gap past that side, so a rectangle stays a rectangle: a
    side grows by one row when every cell of the row is free for the room (one wall line kept to every other place)
    and the row's far side is not the department's outside. So a double wall between two rooms, or between a room
    and the hall, closes to one, and a notch between rooms fills from the room beside it. A room grows to at most
    `cap` times its size. (Growing a cell at a time, _grow_gaps, made stair-stepped rooms in triangular gaps.)"""
    G = res["G"]
    rooms = res["rooms"]
    W, D = G.W, G.D
    size0 = {i: len(rm["F"]) for i, rm in enumerate(rooms)}
    near = set()
    for c in G.own:
        for dx, dy in N8:
            near.add((c[0] + dx, c[1] + dy))
    near |= set(G.own) | G.doors | G.block
    outside = set()
    q = deque((x, y) for x in range(W) for y in range(D + 1) if (x in (0, W - 1) or y in (0, D)) and (x, y) not in near)
    outside.update(q)
    while q:
        c = q.popleft()
        for dx, dy in N4:
            n = (c[0] + dx, c[1] + dy)
            if 0 <= n[0] < W and 0 <= n[1] <= D and n not in outside and n not in near:
                outside.add(n)
                q.append(n)
    grown = 0
    for _ in range(rounds):
        moved = False
        for i, rm in enumerate(rooms):
            for u in N4:
                F = rm["F"]
                strip = {(c[0] + u[0], c[1] + u[1]) for c in F} - F
                if not strip or len(F) + len(strip) > cap * size0[i]:
                    continue
                if len(F) + len(strip) > (_type_max(rm["area"]) or 10 ** 6):
                    continue
                if any((s[0] + u[0], s[1] + u[1]) in outside or not G.inside((s[0] + u[0], s[1] + u[1]))
                       for s in strip):
                    continue
                if not G.free_for(strip, i):
                    continue
                G.take(strip, i)
                F |= strip
                grown += len(strip)
                moved = True
        if not moved:
            break
    # then wings: part of a side grows into a gap beside the room (an L or a T, as humans' rooms fill round their
    # neighbours: 29% of the human department rooms are an L or irregular, 2026-12-06), a run of WING_MIN+ cells
    for _ in range(rounds if WING_MIN else 0):
        moved = False
        for i, rm in enumerate(rooms):
            for u in N4:
                F = rm["F"]
                room = len(F)
                if room >= cap * size0[i]:
                    break
                strip = {(c[0] + u[0], c[1] + u[1]) for c in F} - F
                ok = [s for s in strip if not ((s[0] + u[0], s[1] + u[1]) in outside or
                                               not G.inside((s[0] + u[0], s[1] + u[1]))) and G.free_for((s,), i)]
                run = _best_run(ok, u)
                if len(run) < WING_MIN or room + len(run) > cap * size0[i] or                         room + len(run) > (_type_max(rm["area"]) or 10 ** 6):
                    continue
                # a wing's end cells must not leave a 1-cell step against a free cell (no stair steps)
                G.take(run, i)
                F |= set(run)
                grown += len(run)
                moved = True
        if not moved:
            break
    res["grown"] = grown
    return res


def _best_run(cells, u):
    """The longest straight run of cells across direction u (the cells of one strip in front of a side)."""
    cells = set(cells)
    along = (abs(u[1]), abs(u[0]))
    best = []
    for c in cells:
        if (c[0] - along[0], c[1] - along[1]) in cells:
            continue
        run, q = [], c
        while q in cells:
            run.append(q)
            q = (q[0] + along[0], q[1] + along[1])
        if len(run) > len(best):
            best = run
    return best


def _holes(res):
    """Cells inside the department's outline that no place uses and no wall line needs: enclosed free cells more
    than one cell from every floor (a void a mapper would not leave)."""
    G = res["G"]
    W, D = G.W, G.D
    near = set()
    for c in G.own:
        for dx, dy in N8:
            near.add((c[0] + dx, c[1] + dy))
    near |= set(G.own) | G.doors | G.block
    outside = set()
    q = deque((x, y) for x in range(W) for y in range(D + 1) if (x in (0, W - 1) or y in (0, D)) and (x, y) not in near)
    outside.update(q)
    while q:
        c = q.popleft()
        for dx, dy in N4:
            n = (c[0] + dx, c[1] + dy)
            if 0 <= n[0] < W and 0 <= n[1] <= D and n not in outside and n not in near:
                outside.add(n)
                q.append(n)
    return {(x, y) for x in range(1, W - 1) for y in range(1, D) if (x, y) not in near and (x, y) not in outside}


def _connected(cells):
    cells = set(cells)
    if not cells:
        return True
    s = next(iter(cells))
    seen, q = {s}, [s]
    while q:
        c = q.pop()
        for dx, dy in N4:
            n = (c[0] + dx, c[1] + dy)
            if n in cells and n not in seen:
                seen.add(n)
                q.append(n)
    return len(seen) == len(cells)


def _value(res, prog):
    """A plan's cost: rooms left out (must-haves count 5), the box the floor takes against the floor, the hall's
    share of the floor off the human 0.2-0.3."""
    must = _must()
    lost = sum(5 if a in must else 1 for a, _ in res["left"])
    if os.environ.get("FN_KIT3", "0") != "0":
        # (FN_KIT3) a plan without its work room is no department: 4 more must rooms' worth. A 15-wide crew 40 service
        # frame picked a plan with every room but the bar (one must room, 50) over ones short a kitchen and a garden
        # (60) once the theatre went behind the bar (2026-12-06)
        lost += 20 * sum(1 for a, _ in res["left"] if a in WORK_AREAS)
    floor = sum(len(rm["F"]) for rm in res["rooms"]) + len(res["hall"])
    cells = {c for rm in res["rooms"] for c in rm["F"]} | res["hall"]
    if not cells:
        return 1e9
    x0, y0, x1, y1 = _box(cells)
    box = (x1 - x0 + 3) * (y1 - y0 + 3)
    hs = len(res["hall"]) / float(max(1, floor))
    w_, h_ = x1 - x0 + 1, y1 - y0 + 1
    aspect = max(w_, h_) / float(max(1, min(w_, h_)))
    run = _longest_run(res["hall"])
    return (10.0 * lost + 4.0 * box / float(max(1, floor)) + 6.0 * max(0.0, abs(hs - 0.24) - 0.06)
            + 3.0 * max(0.0, aspect - 1.6) + 0.4 * max(0, run - RUN_MAX))


def _longest_run(hall):
    """The longest straight stretch of the hall, in cells (along x or y)."""
    best = 0
    for c in hall:
        for dx, dy in ((1, 0), (0, 1)):
            if (c[0] - dx, c[1] - dy) in hall:
                continue
            n, q = 0, c
            while q in hall:
                n += 1
                q = (q[0] + dx, q[1] + dy)
            best = max(best, n)
    return best


_PLANS = {}
STATS = {"calls": 0, "hits": 0, "secs": 0.0}


def plan(dept, target, W, Dmax, salt, stem=None):
    """A department plan in a frame W wide and Dmax deep (a floorplan.Plan), or None. Cached on the frame it really
    uses: the frame is cut to about 1.35 times the side of a square of the department's floor, its width to an even
    number and its depth to a multiple of 3 (a plan that fits the smaller frame fits the asked one), so the slot
    search's many near-equal asks draw a plan once (a plan takes 0.3-1 s; floorplan's 0.02 s)."""
    import time
    t0 = time.time()
    STATS["calls"] += 1
    r = random.Random("mapper|%s|%s" % (dept, salt))
    prog = FP._program(dept, target, r)
    if not prog:
        return None
    W = max(15, int(W))
    floor_need = sum(sz for _, sz in prog)
    # a compact frame: no wider than about 1.3 times the side of a square of the department's cells
    side = math.sqrt(floor_need / 0.62)
    cap_w = max(17, int(math.ceil(1.35 * side)))
    if W < cap_w:
        W -= W % 2
    W = min(W, cap_w)
    D = max(12, int(Dmax))
    D = min(D, int(math.ceil(1.6 * side)) + 6)
    D -= D % 3
    cw = 3 if target >= 450 or dept in HALL_AREA else 2
    lo, hi = stem if stem else (1, W - cw - 1)
    lo, hi = max(1, lo), min(W - cw - 1, hi)
    if lo > hi:
        lo = hi = max(1, min(W - cw - 1, lo))
    key = (dept, round(target, 1), W, D, lo, hi, salt)
    if key in _PLANS:
        STATS["hits"] += 1
        return _PLANS[key]
    if len(_PLANS) > 2000:
        _PLANS.clear()
    # the front wall's stretch on the hall: all of it, or a corner department's first cells (compose stem=(1, front - 4)
    # with halls=(("F", 0, front - 1), "L"))
    fhi = W - 2 if stem is None else min(W - 2, stem[1] + 3)
    P = _plan(dept, prog, target, W, D, lo, hi, cw, side, "%s|%d|%d|%d|%d" % (salt, W, D, lo, hi), fhi=fhi)
    _PLANS[key] = P
    STATS["secs"] += time.time() - t0
    return P


def _plan(dept, prog, target, W, D, lo, hi, cw, side, salt, fhi=None):
    r = random.Random("mapper|%s|%s" % (dept, salt))
    must = _must()
    best = None
    early = ()
    # a batch of hall shapes; another while the best leaves a must-have room out (two more at most), under FN_KIT3
    # with those rooms placed early (the first batch is as before: plans that keep every must room don't change)
    for batch in range(3):
        best = _shapes(dept, prog, target, W, D, lo, hi, cw, side, "%s|b%d" % (salt, batch), r, best, early, fhi)
        lost = tuple(a for a, _ in best[1]["left"] if a in must)
        if not lost:
            break
        if EARLY_MUSTS:
            early = tuple(dict.fromkeys(early + lost))
    return to_plan(dept, best[1], W, D, r)


def _shapes(dept, prog, target, W, D, lo, hi, cw, side, salt, r, best, early=(), fhi=None):
    shapes = []
    # early (FN_KIT3, a batch after one that left a must room out): a frame narrower than the department's square
    # side runs its stem deeper (up to 1.5 times). Crew 40 seed 2's 20-wide science and security frames, 48-51 deep,
    # drew stems 22-29 deep with the hall a quarter of the floor, lost xenobiology and the prison, and came out under
    # their station share (0.0686 vs 0.069, 0.0654 vs 0.066)
    st = max(1.0, min(1.5, 0.9 * side / max(1.0, W - 2.0))) if early else 1.0
    for t in range(SHAPES):
        sx = max(lo, min(hi, (W - cw) // 2 + r.randint(-4, 4)))
        lob = True
        depth = int(min(D - 1, max(8, st * side * r.uniform(0.8, 1.2))))
        bar = None
        small = target < 330
        if not (small and t % 2 == 0) and depth >= 12:
            # a crossbar part way back (a T), or one arm only (an L)
            yb = int(depth * r.uniform(0.4, 0.62))
            arm = int(min(W - 2, max(8, side * r.uniform(0.45, 0.65))))
            kind = r.choice(("T", "T", "L", "R"))
            if kind == "T":
                bar = (yb, max(1, sx - arm), min(W - 2, sx + cw - 1 + arm))
            elif kind == "L":
                bar = (yb, max(1, sx - arm), sx + cw - 1)
            else:
                bar = (yb, sx, min(W - 2, sx + cw - 1 + arm))
            depth = min(depth, yb + cw + int(st * side * 0.35))
        shapes.append((cw, sx, lob, depth, bar))
    must = _must() if early else ()
    for sh in shapes:
        res = _try(dept, prog, W, D, sh, random.Random("%s|%s" % (salt, sh)), early, fhi)
        _trim_hall(res)
        _grow_edges(res)
        v = _value(res, prog) + 0.5 * len(_holes(res))
        lost = tuple(a for a, _ in res["left"] if a in must and a not in early)
        if lost:
            # the rooms placed before it took the frame: this shape again with them early (and every later shape)
            early = early + lost
            res2 = _try(dept, prog, W, D, sh, random.Random("%s|%s|early" % (salt, sh)), early, fhi)
            _trim_hall(res2)
            _grow_edges(res2)
            v2 = _value(res2, prog) + 0.5 * len(_holes(res2))
            if v2 < v:
                res, v = res2, v2
        if best is None or v < best[0]:
            best = (v, res)
    return best


def to_plan(dept, res, W, D, r):
    """The packed result as a floorplan.Plan: rooms with their exemplar placement kept for furnish()."""
    G = res["G"]
    P = FP.Plan(dept, W, D)
    P.mapper = True
    P.corr = set(res["hall"])
    P.front = set(res["front"])
    for i, rm in enumerate(res["rooms"]):
        F = set(rm["F"])
        P.floor |= F
        P.rooms.append(dict(area=rm["area"], F=F, R=set(), gen=True, id=i, door=rm["door"], back=rm["back"],
                            exact=dict(rec=rm["rec"], k=rm["k"], off=rm["off"])))
        if rm.get("lobby"):
            P.rooms[-1]["lobby"] = True
    P.doors = set(G.doors) - P.front
    P.left = list(res["left"])
    P.hub = WORK.get(dept)
    cm = _corr_model().get(dept, {})
    P.corr_turf = cm["turf"] if cm.get("share", 0) >= 0.05 else FP._dept_turf(dept, [(rm["area"], 0) for rm in P.rooms],
                                                                            _deptdb())
    # the cells the plan uses: floor, hall, doors and one ring of wall round them; the rest of the frame is not the
    # department's
    keep = P.floor | P.corr | P.doors | P.front
    ring = {(c[0] + dx, c[1] + dy) for c in keep for dx, dy in N8}
    P.cells = {c for c in keep | ring if 0 <= c[0] < W and 0 <= c[1] <= D}
    try:
        FP.carve(P, r)
        carve_corners(P, r)
        if os.environ.get("FN_KIT2", "0") != "0":
            airlock_rooms(P)
    except Exception as e:                    # noqa: BLE001 - a plan without its cells carved still stands
        P.carve_error = str(e)[:120]
    import reshape as RS
    RS.separate(P)
    P.diagonals = RS.fix_diagonals(P)
    RS.trim(P)
    FP._corridor_area(P, dept)
    if HALL_AREA.get(dept):
        P.corr_area = HALL_AREA[dept]
    FP.reach_rooms(P)
    P.finish()
    return P


_ONE = None
CORNER_MAX = 20       # a corner piece at most this many tiles (a bigger one is a room of its own)
CORNER_MAIN = 2.4     # the room keeps at least this times the piece's size
# rooms of a machine bigger than a tile or a hall of their own, and ones off the station: no corner piece
NO_CORNER = ("/area/engine/gravity_generator", "/area/engine/engineering", "/area/medical/medbay/central",
             "/area/science/research", "/area/aisat", "/area/construction/mining/aux_base")


def one_piece():
    """{room type: (share of human maps with the piece, piece size, glass share)} for the types whose human rooms
    have one small room of their own area off the main one (the bar's back room, the captain's bathroom, the chapel
    office's closet, security's locker room, the kitchen's pantry, hydroponics' storage): roomdb, maps with the type
    3+, median extra pieces 1 (two or more are FP.pieces' rows), the piece a third of the main room or less."""
    global _ONE
    if _ONE is None:
        from collections import defaultdict
        by = defaultdict(lambda: defaultdict(list))
        for rec in roomdb.rooms():
            by[rec["area"]][rec["map"]].append(rec)
        _ONE = {}
        rows = FP.pieces()
        for a, maps in by.items():
            if len(maps) < 3 or a in rows:
                continue
            extra, sizes, mains, glass, have = [], [], [], [], 0
            for rs in maps.values():
                rs = sorted(rs, key=lambda q: -q["tiles"])
                extra.append(len(rs) - 1)
                mains.append(rs[0]["tiles"])
                if len(rs) > 1 and rs[-1]["tiles"] <= CORNER_MAX:
                    have += 1
                    pc = rs[-1]
                    sizes.append(pc["tiles"])
                    ring = sum(bin(f[2]).count("1") for f in pc["floor"])
                    glass.append(len(pc["windows"]) / float(max(1, ring)))
            share = have / float(len(maps))
            if share < 0.5 or not sizes:
                continue
            sz = sorted(sizes)[len(sizes) // 2]
            main = sorted(mains)[len(mains) // 2]
            if sz * 3 <= main and a not in NO_CORNER:
                _ONE[a] = (share, sz, sorted(glass)[len(glass) // 2])
    return _ONE


def carve_corners(P, r):
    """One small piece in a back corner of each room of a one_piece() type (as often as the human maps have it): a
    rectangle of the piece's size in the corner farthest from the room's door, an L of wall round it, its door in the
    middle of its longer inner wall. The room is left an L round it, as the human rooms are."""
    table = one_piece()
    for rm in list(P.rooms):
        if rm.get("piece") or rm["area"] not in table:
            continue
        share, size, glass = table[rm["area"]]
        if r.random() > share:
            continue
        _corner(P, rm, size, glass)


# rooms entered through an airlock room of their own area just inside their door (stock virology 8/8: biosuits and a
# shower between the medbay hall and the lab; human virology rooms of 6 tiles on every map). fn_medical furnishes it.
AIRLOCK_ROOM = ("/area/medical/virology",)


def airlock_rooms(P):
    """A 3 x 2 room just inside the door of each AIRLOCK_ROOM type's main room: walls at its sides and back, its inner
    door in line with the outer one (a straight walk through, as stock's). The main room keeps the rest, in one piece
    and at least 60% of its floor. Returns how many were made (fncheck med.viro_airlock: 3 of 3 builds, 2026-12-06)."""
    made = 0
    for rm in list(P.rooms):
        if rm["area"] not in AIRLOCK_ROOM or rm.get("piece") or not rm.get("door"):
            continue
        F, d = rm["F"], rm["door"]
        ins = [(d[0] + dx, d[1] + dy) for dx, dy in N4 if (d[0] + dx, d[1] + dy) in F]
        if len(ins) != 1:
            continue
        i0 = ins[0]
        u = (i0[0] - d[0], i0[1] - d[1])
        a = (abs(u[1]), abs(u[0]))

        def at(s, k):
            return (i0[0] + s * a[0] + k * u[0], i0[1] + s * a[1] + k * u[1])
        pc = {at(s, k) for s in (-1, 0, 1) for k in (0, 1)}
        wall = {at(s, k) for s in (-2, 2) for k in (0, 1, 2)} | {at(s, 2) for s in (-1, 0, 1)}
        dr, out = at(0, 2), at(0, 3)
        others = set(P.floor) - F
        if not pc <= F or wall & (others | set(P.corr) | P.doors | P.front) or out not in F \
                or not all(w in F or w in P.cells for w in wall):
            continue
        fronts = {(q[0] + dx, q[1] + dy) for q in (P.doors | P.front) - {d} for dx, dy in N4}
        rest = F - pc - wall
        if (pc | wall) & fronts or not _connected(rest) or len(rest) < 0.6 * len(F):
            continue
        F -= pc | wall
        P.floor -= wall & P.floor
        P.doors.add(dr)
        rm["door"] = dr
        P.rooms.append(dict(area=rm["area"], F=set(pc), R=set(), gen=True, id=len(P.rooms) + 100, door=d, piece=True,
                            glass=0.0, airlock=True))
        made += 1
    return made


def _corner(P, rm, size, glass):
    F = rm["F"]
    if len(F) < CORNER_MAIN * size + 6:
        return False
    x0, y0, x1, y1 = FP._max_rect(F)
    door = rm.get("door")
    taken_fronts = {(d[0] + dx, d[1] + dy) for d in (P.doors | P.front) for dx, dy in N4}
    best = None
    for pw in range(2, 6):
        pd = int(round(size / float(pw)))
        if pd < 2 or pd > 5 or abs(pw * pd - size) > 0.35 * size:
            continue
        for cx, sx in ((x0, 1), (x1, -1)):
            for cy, sy in ((y0, 1), (y1, -1)):
                xs = range(cx, cx + sx * pw, sx)
                ys = range(cy, cy + sy * pd, sy)
                pc = {(x, y) for x in xs for y in ys}
                wx = cx + sx * pw                    # the wall column past the piece
                wy = cy + sy * pd                    # the wall row past the piece
                wall = {(wx, y) for y in ys} | {(x, wy) for x in xs} | {(wx, wy)}
                if not (pc | wall) <= F:
                    continue
                rest = F - pc - wall
                # the room round it: 3+ cells past the piece both ways, one piece of floor, no door front lost
                if abs(x1 - wx) < 3 and abs(y1 - wy) < 3 or abs(wx - (x0 if sx < 0 else x1)) < 2                         or abs(wy - (y0 if sy < 0 else y1)) < 2:
                    continue
                if (pc | wall) & taken_fronts or not _connected(rest):
                    continue
                # its door: the middle of the longer inner wall, opening onto room floor
                if pw >= pd:
                    dr = (cx + sx * (pw // 2), wy)
                    out = (dr[0], dr[1] + sy)
                else:
                    dr = (wx, cy + sy * (pd // 2))
                    out = (dr[0] + sx, dr[1])
                if out not in rest:
                    continue
                far = abs(cx - door[0]) + abs(cy - door[1]) if door else 0
                key = (-far, abs(pw * pd - size), abs(pw - pd))
                if best is None or key < best[0]:
                    best = (key, pc, wall, dr)
    if best is None:
        return False
    _, pc, wall, dr = best
    F -= pc | wall
    P.floor -= wall
    P.doors.add(dr)
    P.rooms.append(dict(area=rm["area"], F=set(pc), R=set(), gen=True, id=len(P.rooms) + 100, door=dr, piece=True,
                        glass=glass, corner=True))
    return True


_DB = None


def _deptdb():
    global _DB
    if _DB is None:
        import deptdb
        _DB = deptdb.model()
    return _DB


def _corr_model():
    return _deptdb()["corridor"]


# ------------------------------------------------------------------------------------------------ furnishing
SHIFTS = [(0, 0)] + [(dx, dy) for r_ in (1, 2) for dx in range(-r_, r_ + 1) for dy in range(-r_, r_ + 1)
                     if max(abs(dx), abs(dy)) == r_]
# human floors that are part of a place, not a room's look: airless and vacuum floors, the gas tanks' floors, rock,
# the pool, solar panels; a cell of one gets the room's main floor instead
NO_GROUND = ("airless", "vacuum", "asteroid", "/turf/open/floor/engine/n2", "/turf/open/floor/engine/o2",
             "/turf/open/floor/engine/co2", "/turf/open/floor/engine/plasma", "/turf/open/floor/engine/n2o",
             "/turf/open/floor/engine/air", "/turf/open/pool", "solarpanel", "stairs", "goonplaque")
DECAL = "/obj/effect/turf_decal"


def paint_ground(m, rec, at, floor, kt):
    """The human room's own floor on the drawn room: each human floor tile's turf and decals where `at` puts it (turned
    with kt), and the room's most common turf on drawn floor the human room didn't have. The bar came out plain
    plating where Meta's is wood and checker (2026-12-06): compose paints one model turf per area. Returns tiles."""
    from collections import Counter
    from forge import dmm
    g, gm = rec.get("ground"), rec.get("gmap")
    if not g or not gm or len(gm) != len(rec["floor"]):
        return 0
    ok = {i for i, gr in enumerate(g) if gr[0] and not any(b in gr[0] for b in NO_GROUND)}
    cnt = Counter(i for i in gm if i in ok)
    if not cnt:
        return 0
    main = [g[cnt.most_common(1)[0][0]][0]]

    def put(q, gr):
        t = m.get(*q)
        if t is None or not t.tpath.startswith("/turf/open"):
            return 0
        t.turf = dmm.Atom.parse(synth._xf_atom(kt, gr[0]))
        t.objs = [dmm.Atom.parse(synth._xf_atom(kt, a)) for a in gr[1:]] + [
            o for o in t.objs if not o.path.startswith(DECAL)]
        return 1
    done, n = set(), 0
    for (x, y, _), i in zip(rec["floor"], gm):
        q = at((x, y))
        if q in floor and q not in done:
            done.add(q)
            n += put(q, g[i] if i in ok else main)
    for q in floor - done:
        n += put(q, main)
    return n


SKIP_MOUNT = ("/obj/machinery/power/apc",)     # the build's own APC pass puts one per area on a wall (ensure_apc)
DEBUG = bool(os.environ.get("MAPPER_DEBUG"))


def _frame_turn(S):
    """The frame's turn k (synth._xf) from S's image of two unit steps, or None."""
    a0 = S((0, 0))
    for kk in range(8):
        if all((S(v)[0] - a0[0], S(v)[1] - a0[1]) == synth._xf(kk, *v) for v in ((1, 0), (0, 1))):
            return kk
    return None


def _compose_turn(ks, k):
    for kk in range(8):
        if all(synth._xf(kk, *v) == synth._xf(ks, *synth._xf(k, *v)) for v in ((1, 0), (0, 1))):
            return kk
    return None


def furnish_exact(m, rm, S, doors, budget=None, station=None):
    """The room's exemplar furniture where it stood in the human room, each piece turned with the room (k) and the
    frame (S). A group whose human walls aren't walls here (the room grew a row, a nook was cut) slides up to two
    tiles to where they are; a group that fits nowhere against its walls is left out, never left standing loose.
    Wall pieces go on a plain wall only (never a door, glass or open floor), one per wall face; the APC is the
    build's own (ensure_apc). Machines keep to the type's caps (roomdb.caps, the station's budget). Returns tiles
    written, or -1 when S's turn can't be read."""
    from forge import dmm, function as FN
    from collections import Counter
    ex = rm["exact"]
    rec, k, off = ex["rec"], ex["k"], ex["off"]
    ks = _frame_turn(S)
    if ks is None:
        return -1
    kt = _compose_turn(ks, k)

    def at(p):
        q = synth._xf(k, p[0], p[1])
        return S((q[0] + off[0], q[1] + off[1]))
    floor = {S(c) for c in rm["F"]}
    if GROUND:
        paint_ground(m, rec, at, floor, kt)
    fronts = {(d[0] + dx, d[1] + dy) for d in doors for dx, dy in N4} & floor

    def solid(p):
        t = m.get(*p)
        return p not in floor and p not in doors and t is not None and (
            t.tpath.startswith("/turf/closed") or t.has("/obj/structure/window") or t.has("/obj/structure/grille")
            or t.has("/obj/effect/spawner/structure/window"))
    kind = rm.get("furnish_as") or rm["area"]
    import roomdb as RDB
    cap = {f: v[0] for f, v in RDB.caps().get(kind, {}).items()}
    if budget is not None:
        for f, v in RDB.caps().get(kind, {}).items():
            budget.setdefault(f, v[1])
            cap[f] = min(cap[f], budget[f])
    if station is not None:
        if not station:
            station.update(RDB.station_caps())
        for f, n_ in station.items():
            cap[f] = min(cap.get(f, n_), n_)
    mach = Counter()
    dense_at = set()
    keep_free = set(fronts)
    n = 0
    for mo in sorted(rec["motifs"], key=lambda mo: -len(mo["cells"])):
        base = [(at((mo["at"][0] + c[0], mo["at"][1] + c[1])), list(c[2]), synth._xf_mask(kt, c[3]))
                for c in mo["cells"]]
        use = [at((mo["at"][0] + u[0], mo["at"][1] + u[1])) for u in mo.get("use", [])]
        # a machine past the type's cap drops alone (chemistry's one 21-cell group went for a second disposal bin)
        room = Counter(mach)
        for c in base:
            keep = []
            for a in c[1]:
                f = RDB.family(a)
                if f and f in cap and room[f] + 1 > cap[f]:
                    if DEBUG:
                        print("  exact %s: %s over its cap %s" % (kind, f, cap[f]))
                    continue
                if f:
                    room[f] += 1
                keep.append(a)
            c[1][:] = keep
        base = [c for c in base if c[1]]
        if not base:
            continue
        dense = [any(FN.is_dense(dmm.Atom.parse(a)) for a in c[1]) for c in base]
        fams = Counter(f for c in base for a in c[1] for f in [RDB.family(a)] if f)
        # a big group may leave up to a quarter of its cells out (one on this room's door front: the CMO's whole
        # office was one 16-cell group); a small one goes whole or not at all
        spare = len(base) // 4
        best = None
        for sx, sy in SHIFTS:
            cells = [((p[0] + sx, p[1] + sy), atoms, mk) for p, atoms, mk in base]
            blocked = {i for i, ((q, _, _), dn) in enumerate(zip(cells, dense))
                       if q not in floor or q in keep_free or (dn and q in dense_at)}
            if len(blocked) > spare:
                continue
            us = [(u[0] + sx, u[1] + sy) for u in use]
            if any(q in dense_at for q in us if q in floor):
                continue
            need = have = 0
            for i, ((q, _, mk), dn) in enumerate(zip(cells, dense)):
                if not dn or i in blocked:
                    continue
                for sd, (dx, dy) in SIDE.items():
                    if mk & sd:
                        need += 1
                        have += solid((q[0] + dx, q[1] + dy))
            sc = (len(blocked) + (need - have), abs(sx) + abs(sy))
            if best is None or sc < best[0]:
                best = (sc, cells, [q for q in us if q in floor], blocked, need, have)
            if need == have and not blocked:
                break
        if best is None:
            if DEBUG:
                print("  exact %s: %s no free spot (cells %s)" % (kind, [a[0][:40] for _, a, _ in base][:2],
                                                                [p for p, _, _ in base][:3]))
            continue
        _, cells, use_, blocked, need, have = best
        if need and (need - have) * 2 > need:
            if DEBUG:
                print("  exact %s: %s walls %d of %d" % (kind, [a[0][:40] for _, a, _ in base][:2], have, need))
            continue                # against too few of its walls anywhere near: loose furniture, left out
        for i, ((q, atoms, _), dn) in enumerate(zip(cells, dense)):
            if i in blocked:
                continue
            t = m.get(*q)
            if t is None:
                continue
            for a in atoms:
                t.objs.append(dmm.Atom.parse(synth._xf_atom(kt, a)))
            if dn:
                dense_at.add(q)
            n += 1
        keep_free |= set(use_)
        mach.update(Counter(f for i, c in enumerate(cells) if i not in blocked for a in c[1]
                            for f in [RDB.family(a)] if f))
    used = set()
    for x, y, side, text in rec.get("mounts", []):
        if text.startswith(synth.LINKED) or text.startswith(SKIP_MOUNT):
            continue                # its partner is on the human map only; the APC is the build's
        ns = synth._xf_mask(kt, side)
        dx, dy = SIDE[ns]
        p0 = at((x, y))
        got = None
        # the wall it was on, or the same wall a row or two out (the room grew)
        for st in range(3):
            p = (p0[0] + dx * st, p0[1] + dy * st)
            if p not in floor:
                break
            q = m.get(p[0] + dx, p[1] + dy)
            if q is not None and q.tpath.startswith("/turf/closed") and (p[0] + dx, p[1] + dy) not in floor and \
                    not any(o.path.startswith("/obj/machinery/door") for o in q.objs):
                got = p
                break
        if got is None or got in used:
            continue
        used.add(got)
        t = m.get(*got)
        if synth._lamp(text):
            t.objs.append(dmm.Atom.parse(synth._hang_lamp(text, ns)))
        else:
            t.objs.append(dmm.Atom.parse(synth._hang(text, side, ns)))
        n += 1
    # lights: the human density at least (a tube per LIGHT_TILES of floor), on wall faces apart from each other
    lamps = sum(1 for p in floor for o in m.get(*p).objs if synth._lamp(o.text()))
    want = max(1, int(round(len(floor) / float(synth.LIGHT_TILES))))
    if lamps < want:
        faces = [(p, sd) for p in sorted(floor) if p not in used for sd, (dx, dy) in SIDE.items()
                 if (p[0] + dx, p[1] + dy) not in floor and m.get(p[0] + dx, p[1] + dy) is not None
                 and m.get(p[0] + dx, p[1] + dy).tpath.startswith("/turf/closed")]
        have = [p for p in floor if any(synth._lamp(o.text()) for o in m.get(*p).objs)]
        lamp = "/obj/machinery/light" if len(floor) > 12 else "/obj/machinery/light/small"
        for _ in range(want - lamps):
            opts = [f for f in faces if f[0] not in used]
            if not opts:
                break
            f = max(opts, key=lambda f: (min([abs(f[0][0] - h[0]) + abs(f[0][1] - h[1]) for h in have] or [99]),
                                         -f[0][0], -f[0][1]))
            used.add(f[0])
            have.append(f[0])
            m.get(*f[0]).objs.append(dmm.Atom.parse(synth._hang_lamp(lamp, f[1])))
            n += 1
    if budget is not None:
        for f, v in mach.items():
            if f in budget:
                budget[f] -= v
    if station is not None:
        for f, v in mach.items():
            if f in station:
                station[f] -= v
    return n


# ------------------------------------------------------------------------------------------------ text views
def show(P):
    ids = {}
    for rm in P.rooms:
        for c in rm["F"]:
            ids[c] = chr(ord("a") + rm["id"] % 26)
    lines = []
    for y in range(P.Dmax, -1, -1):
        row = []
        for x in range(P.W):
            c = (x, y)
            if c in P.doors or c in P.front:
                row.append("D")
            elif c in P.corr:
                row.append(".")
            elif c in ids:
                row.append(ids[c])
            elif c in P.cells:
                row.append("#")
            else:
                row.append(" ")
        lines.append("".join(row).rstrip())
    while lines and not lines[0].strip():
        lines.pop(0)
    return "\n".join(lines)


def check(seeds=8):
    """Every department over a few seeds: rooms placed, rooms left, hall share, box fill."""
    for dept, target, Wd in (("medical", 620, 40), ("science", 700, 40), ("security", 640, 40), ("cargo", 420, 34),
                             ("service", 420, 30), ("command", 420, 30), ("civic", 520, 34), ("dorms", 380, 30)):
        tot = left = 0
        must_left = 0
        hs = []
        fills = []
        for s in range(seeds):
            P = plan(dept, target, Wd, 40, "chk%d" % s)
            if P is None:
                continue
            tot += len(P.rooms)
            left += len(P.left)
            must_left += sum(1 for a, _ in P.left if a in FP._must())
            fl = len(P.floor) + len(P.corr)
            hs.append(len(P.corr) / float(max(1, fl)))
            x0, y0, x1, y1 = _box(P.cells)
            fills.append(len(P.cells) / float((x1 - x0 + 1) * (y1 - y0 + 1)))
        print("%-10s rooms %3d left %2d (must %d)  hall share %.2f  box fill %.2f" % (
            dept, tot, left, must_left, sum(hs) / max(1, len(hs)), sum(fills) / max(1, len(fills))))


if __name__ == "__main__":
    if "--check" in sys.argv:
        check()
        sys.exit(0)
    dept = sys.argv[1] if len(sys.argv) > 1 else "medical"
    target = float(sys.argv[2]) if len(sys.argv) > 2 else 600
    W = int(sys.argv[3]) if len(sys.argv) > 3 else 36
    salt = sys.argv[4] if len(sys.argv) > 4 else "cli"
    P = plan(dept, target, W, 40, salt)
    print(show(P))
    for rm in P.rooms:
        ex = rm.get("exact", {}).get("rec")
        print(chr(ord("a") + rm["id"] % 26), rm["area"], len(rm["F"]), "back" if rm.get("back") else "",
              "%s %s" % (ex["map"], ex["tiles"]) if ex else "")
    print("left out:", P.left)
