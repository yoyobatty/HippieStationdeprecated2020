"""Rooms a walker can get into: reach measured the way a crew member (or a bot's path search) walks, past furniture and
shut firedoors, and fixed where it fails.

    from gen import walkfix
    walkfix.fix(m, log)              # after dress and connect: edits the dmm.Map in place
    walkfix.measure(m)               # {area: (reached floor, floor)} from the primary halls
    python tools/mapforge/gen/walkfix.py gen_c80_s1      # report on data/mapforge/<name>.dmm

The gate's walk checks (forge/walk.py) go by walls and doors only. On crew 80 seed 1 (2026-11-25) that passed while 40
areas were under 60% walkable (the accepted v6 build: 7): Hydroponics' door opened onto a tray and its backroom doors
carried firedoors copied shut (`density = 1`, 50 on the map), and the bridge, chapel office, EVA and the rest were sealed
the same ways. The Bot Shift's botanist found no path into the bay all shift.

Fixes, in rounds until nothing changes:
  1. every firedoor starts open (a copied `density` var is dropped), as the game spawns them;
  2. a door whose floor on either side holds something dense: the dense things move to the nearest free floor of the
     same area that isn't in front of a door (or go, if there is none);
  3. a walkable piece of floor no walk from the halls reaches: one door through a single plain wall to reached floor,
     its own area first, then its department, then a hall, then maint (connect.py's ranks).
"""
import os
import sys
from collections import defaultdict, deque

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from forge import dmm, kit, parse  # noqa: E402

N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))
FIREDOOR = "/obj/machinery/door/firedoor"
# floor no crew member is meant to walk into
SKIP_AREAS = ("/area/space", "/area/solar", "/area/science/test_area", "/area/engine/supermatter", "/area/shuttle")
LOW = 0.6           # an area under this share of its floor reached counts as cut off (measure's report)


def _door(t):
    return any(o.path.startswith("/obj/machinery/door") and not o.path.startswith(FIREDOOR) for o in t.objs)


def _shut_fire(t):
    return any(o.path.startswith(FIREDOOR) and (o.get("density") or "0").strip() not in ("0", "FALSE") for o in t.objs)


def _open_floor(t):
    return t is not None and t.tpath.startswith("/turf/open") and not t.tpath.startswith("/turf/open/space")


def _blocked(t):
    return kit.dense([o for o in t.objs if not o.path.startswith("/obj/machinery/door")])


def _glass(t):
    # a full-tile window is a wall to a walker; window spawners aren't dense themselves, so kit.dense misses them
    return any(o.path.startswith(parse.GLASS) for o in t.objs)


def walkable(t):
    if not _open_floor(t) or _shut_fire(t) or _glass(t):
        return False
    # a door is walked through, but not one standing on a table (a counter's windoor: chemistry's only way in on crew
    # 80 seed 1 was an airlock onto one)
    return not _blocked(t)


DIR = {(0, 1): 1, (0, -1): 2, (1, 0): 4, (-1, 0): 8}
OPP = {1: 2, 2: 1, 4: 8, 8: 4}
EDGE = ("/obj/structure/window", "/obj/structure/railing")


def _edge(t, d):
    """Something on tile t closes its edge toward d: a directional window or railing (a windoor is a door there)."""
    return any(o.path.startswith(EDGE) and not o.path.startswith(parse.GLASS) and o.num("dir", 2) == d for o in t.objs)


def step_ok(m, a, b):
    d = DIR[(b[0] - a[0], b[1] - a[1])]
    return walkable(m.get(*b)) and not _edge(m.get(*a), d) and not _edge(m.get(*b), OPP[d])


def _station(t):
    # not gas chambers (engine-floor subtypes) nor airless floor out past the hull (the engine's waste injector)
    return (_open_floor(t) and not t.apath.startswith(SKIP_AREAS) and not t.tpath.startswith("/turf/open/floor/engine/")
            and not t.tpath.endswith("/airless"))


def reach(m):
    """Floor walked to from the main primary halls: the walk-connected piece holding the most primary hall tiles. Every
    hall tile used to start the walk, so a piece of hall walled off from the rest counted as reached (a 2x5 starboard
    stub on crew 80 seed 1, 2026-12-05)."""
    start = [(x, y) for (x, y, z), t in m.tiles.items() if t.apath.startswith("/area/hallway/primary") and walkable(t)]
    best, best_n = set(), -1
    left = set(start)
    for s in start:
        if s not in left:
            continue
        seen = {s}
        q = deque([s])
        while q:
            p = q.popleft()
            for dx, dy in N4:
                n = (p[0] + dx, p[1] + dy)
                if n not in seen and step_ok(m, p, n):
                    seen.add(n)
                    q.append(n)
        n_hall = len(left & seen)
        left -= seen
        if n_hall > best_n:
            best, best_n = seen, n_hall
    return best


def measure(m, seen=None):
    """{area: (walkable floor reached from the primary halls, walkable floor)}."""
    seen = reach(m) if seen is None else seen
    out = {}
    for (x, y, z), t in m.tiles.items():
        if _station(t) and walkable(t):       # floor under a table or a machine is nobody's to walk on
            r, n = out.get(t.apath, (0, 0))
            out[t.apath] = (r + ((x, y) in seen), n + 1)
    return out


# reached by other ways than a walk from the halls on the stock maps too (the AI satellite: teleporter, transit tube)
NOT_WALKED = ("/area/ai_monitored/turret_protected", "/area/aisat", "/area/ai_monitored/storage/satellite")
# the stock maps' own count of cut-off areas (outside NOT_WALKED, by this module's walk): Meta 4, Box 0, Hippie 5,
# Delta 12 (abandoned rooms); the build's check allows CUT_OFF_MAX
CUT_OFF_MAX = 4

# never given a door by the walk fix: the satellite and the telecomms server room are reached by their own doors (the
# server room only through its control room: its air is 80 K and thin). A maintenance door walkfix cut from fore maint
# into the server room let that air out, the Fore Primary Hallway's fire alarm tripped at 252 K and its firelocks shut
# cargo in for the rest of the Bot Shift (crew 80 n8, n9, 2026-12-05)
SEALED = NOT_WALKED + ("/area/tcommsat",)


def cut_off(m, seen=None, low=LOW, least=6):
    """Areas of `least` floor tiles or more with under `low` of their floor reached (not NOT_WALKED)."""
    return sorted(a for a, (r, n) in measure(m, seen).items() if n >= least and r < low * n
                  and not a.startswith(NOT_WALKED))


def _group(area):
    return parse.group_of(area) if hasattr(parse, "group_of") else area.split("/")[2] if area.count("/") >= 2 else area


# tied to a network by their tile: moved, they come off it (a disposal outlet walked off its pipe end into a 1-wide
# maint corridor and sealed it, crew 40 seed 2, 2026-12-05)
TIED = ("/obj/machinery/door", "/obj/machinery/disposal", "/obj/structure/disposaloutlet", "/obj/structure/disposalpipe",
        "/obj/machinery/atmospherics", "/obj/machinery/conveyor", "/obj/machinery/mass_driver", "/obj/machinery/power",
        "/obj/structure/cable")
RING = ((0, 1), (1, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0), (-1, 1))


def _splits(m, q):
    """A dense thing on q would part the walk round it: the walkable tiles of its 8-ring fall in two or more runs that
    each touch q's sides (q is a corridor tile, or a gap)."""
    ok = [walkable(m.get(q[0] + dx, q[1] + dy)) if m.get(q[0] + dx, q[1] + dy) is not None else False for dx, dy in RING]
    if all(ok):
        return False
    start = ok.index(False)
    runs, cur = 0, False
    for i in range(1, 9):
        j = (start + i) % 8
        if ok[j]:
            if RING[j][0] == 0 or RING[j][1] == 0:
                cur = True
        else:
            runs += cur
            cur = False
    return runs >= 2


# what the late walk fix leaves where it stands besides TIED: machines (the operating table and its computer, slime
# consoles and the recycler link by where they stand, and nothing re-links after it: crew 80 seed 1's operating
# table went 2 tiles from its computer, 2026-12-05), vending machines excepted
LATE_KEEP = ("/obj/machinery", "/obj/structure/table/optable")


def _late_movable(path):
    """A machine the late run may still move: free-standing (forge/function.py MOVE_WHOLE), no partner beside it, no
    beam or port in line. Crew 40 n17: the captain's ID console stood in the one gap between the suit storage and the
    desk, and the office's back half (its display case, locker and disposal) was walked to by no one."""
    from forge import function as FN
    if path.startswith(PORTABLE):
        return True
    return path.startswith(FN.MOVE_WHOLE) and not path.startswith(FN.TIED) and \
        not any(path == pc or path.startswith(pc + "/") for pc, _ in FN.LINKS)


# canisters and portable pumps: moved like any loose thing late too, unless on a connector port (crew 40 seed 2 n20,
# round 3: a toxins canister on the front of the mixing room's door from toxins storage, "function: doors")
PORTABLE = "/obj/machinery/portable_atmospherics"
CONNECTOR = "/obj/machinery/atmospherics/components/unary/portables_connector"


def _move_dense(m, p, area, avoid, keep=()):
    """The dense things on p go to the nearest free floor of `area` not in `avoid` (door fronts) where they part no
    walk; gone if none. Pieces tied to a network (TIED) stay, and those in `keep`."""
    t = m.get(*p)
    dense = [o for o in t.objs if kit.is_dense_atom(o) and not o.path.startswith(TIED)
             and not (keep and o.path.startswith(keep) and not _late_movable(o.path))
             and not (o.path.startswith(PORTABLE) and t.has(CONNECTOR))]
    if not dense:
        return 0
    t.objs = [o for o in t.objs if o not in dense]
    best = None
    for x, y in [(p[0] + i, p[1] + j) for i in range(-8, 9) for j in range(-8, 9)]:
        u = m.get(x, y)
        if u is None or u.apath != area or (x, y) in avoid or (x, y) == p or not _open_floor(u) or _door(u) or kit.dense(u.objs) \
                or any(not o.path.startswith(("/obj/effect", "/obj/machinery/atmospherics", "/obj/structure/cable",
                                              "/obj/structure/disposalpipe", "/obj/item")) for o in u.objs) \
                or _splits(m, (x, y)):
            continue
        d = abs(x - p[0]) + abs(y - p[1])
        if best is None or d < best[0]:
            best = (d, (x, y))
    if best:
        m.get(*best[1]).objs.extend(dense)
        return len(dense)
    # with no spot, a machine the late run moved stays where it was: only what the early run cleared ever went
    back = [o for o in dense if keep and o.path.startswith(keep)]
    t.objs.extend(back)
    return len(dense) - len(back)


def _loose_portable(t):
    """Every dense thing on t is a portable pump, scrubber or canister off a connector port."""
    if t.has(CONNECTOR):
        return False
    dense = [o for o in t.objs if kit.is_dense_atom(o)]
    return bool(dense) and all(o.path.startswith(PORTABLE) for o in dense)


def _room_pieces(m, tiles):
    """{tile: piece root} and {root: size} of a room's walkable tiles, 4-connected."""
    free = {p for p in tiles if walkable(m.get(*p))}
    piece, sizes = {}, defaultdict(int)
    for p0 in sorted(free):
        if p0 in piece:
            continue
        piece[p0], st = p0, [p0]
        while st:
            a = st.pop()
            for dx, dy in N4:
                b = (a[0] + dx, a[1] + dy)
                if b in free and b not in piece:
                    piece[b] = p0
                    st.append(b)
    for r in piece.values():
        sizes[r] += 1
    return piece, sizes


def _pieces2(m, tiles):
    return sum(1 for n in _room_pieces(m, tiles)[1].values() if n >= 2)


# what a portable may stand on beside it: no other object but these, and wall mounts (an 18-tile toxins mixing room's
# free tiles were all under its APC, alarms, cabinet and posters, crew 100 n21)
UNDER = ("/obj/effect", "/obj/machinery/atmospherics/pipe", "/obj/machinery/atmospherics/components/unary/vent_pump",
         "/obj/machinery/atmospherics/components/unary/vent_scrubber", "/obj/structure/cable",
         "/obj/structure/disposalpipe", "/obj/item", "/obj/machinery/navbeacon", "/obj/structure/sign",
         "/obj/structure/extinguisher_cabinet", "/obj/structure/noticeboard")


def portable_joins(m, fronts):
    """Loose portables never cut a room in two (stock: none on MetaStation, one 2-tile nook on Hippie's janitor
    closet). Crew 100 seed 7 n20/n21: two portable pumps and a table parted toxins mixing, the half by the
    experimentation lab opened only through the RD's door, and the scientist who got in was shut in and ran no
    experiment all shift; walkfix.reach walks through every door whatever its access, so the room looked reached.
    Per room: the way between its pieces over the fewest loose portables, and those set aside in the same room where
    the room comes out in no more pieces (a nearest spot that "parts no walk" round itself still walled the room in
    again there). Returns how many moved."""
    from forge import function as FN
    by = defaultdict(list)
    for (x, y, z), t in m.tiles.items():
        if _station(t) and not t.apath.startswith(("/area/maintenance", "/area/hallway")):
            by[t.apath].append((x, y))
    moved = 0
    for area, tiles in by.items():
        if not any(_loose_portable(m.get(*p)) for p in tiles):
            continue
        skip = set()
        for _ in range(8):
            piece, sizes = _room_pieces(m, tiles)
            roots = [r for r, n in sizes.items() if n >= 2]
            if len(roots) < 2:
                break
            loose = {p for p in tiles if _loose_portable(m.get(*p))}
            src = max(roots, key=lambda r: (sizes[r], r))
            # 0-1 search from the biggest piece: a free tile costs 0, a loose portable 1, anything else is a wall
            dist, prev = {}, {}
            dq = deque()
            for p, r in piece.items():
                if r == src:
                    dist[p] = 0
                    dq.append(p)
            goal = None
            while dq:
                a = dq.popleft()
                if a in piece and piece[a] != src and sizes[piece[a]] >= 2 and piece[a] not in skip:
                    goal = a
                    break
                for dx, dy in N4:
                    b = (a[0] + dx, a[1] + dy)
                    if b not in piece and b not in loose:
                        continue
                    w = 1 if b in loose else 0
                    if b not in dist or dist[a] + w < dist[b]:
                        dist[b], prev[b] = dist[a] + w, a
                        (dq.appendleft if w == 0 else dq.append)(b)
            if goal is None or dist[goal] == 0:
                break
            path, a = [], goal
            while a in prev:
                path.append(a)
                a = prev[a]
            lifted = []
            for p in path:
                if p in loose:
                    t = m.get(*p)
                    port = [o for o in t.objs if o.path.startswith(PORTABLE)]
                    t.objs = [o for o in t.objs if o not in port]
                    lifted.append((p, port))
            target = _pieces2(m, tiles)
            placed = []
            avoid = fronts | set(path)
            for p, port in lifted:
                for _, q in sorted((abs(q[0] - p[0]) + abs(q[1] - p[1]), q) for q in tiles if q not in avoid):
                    u = m.get(*q)
                    if not walkable(u) or _door(u) or any(not o.path.startswith(UNDER + FN.WALL_MOUNTS) for o in u.objs):
                        continue
                    u.objs.extend(port)
                    if _pieces2(m, tiles) <= target:
                        placed.append((q, port))
                        break
                    u.objs = [o for o in u.objs if o not in port]
                else:
                    break
            if len(placed) < len(lifted):
                # not all of them have a spot: everything back where it was
                for q, port in placed:
                    m.get(*q).objs = [o for o in m.get(*q).objs if o not in port]
                for p, port in lifted:
                    m.get(*p).objs.extend(port)
                skip.add(piece[goal])           # that piece stays apart; the next one may still be joined
                continue
            moved += sum(len(port) for _, port in lifted)
    return moved


def fix(m, log=print, rounds=6, late=False):
    """The fixes the module docstring lists. late: after the passes that link machines by where they stand, so the
    machines stay (LATE_KEEP)."""
    keep = LATE_KEEP if late else ()
    opened = 0
    for t in m.tiles.values():
        for i, o in enumerate(t.objs):
            if o.path.startswith(FIREDOOR) and o.get("density") is not None:
                t.objs[i] = dmm.Atom(o.path, [(k, v) for k, v in o.vars if k != "density"])
                opened += 1
    moved = cut = 0
    for _ in range(rounds):
        seen = reach(m)
        before = len(seen)
        # 2. door fronts
        doors = [(x, y) for (x, y, z), t in m.tiles.items() if _door(t) and _open_floor(t)]
        fronts = {(d[0] + dx, d[1] + dy) for d in doors for dx, dy in N4}
        n_moved = 0
        for d in doors:
            for dx, dy in N4:
                a, b = (d[0] + dx, d[1] + dy), (d[0] - dx, d[1] - dy)
                ta, tb = m.get(*a), m.get(*b)
                if not (_open_floor(ta) and _open_floor(tb)):
                    continue            # the door's own axis has floor both sides; the other axis is its frame
                for p, tp in ((a, ta), (b, tb)):
                    if _blocked(tp) and not _door(tp):
                        n_moved += _move_dense(m, p, tp.apath, fronts, keep)
        seen = reach(m) if n_moved else seen
        # 2b. furniture plugs: a blocked floor tile with reached floor on one side and unreached walkable floor on
        # another (EVA on crew 80 seed 1: the tile past its door led only to suit racks)
        plugs = 0
        for (x, y, z), t in list(m.tiles.items()):
            if not _station(t) or not _blocked(t) or _door(t) or _shut_fire(t):
                continue
            nbs = [(x + dx, y + dy) for dx, dy in N4]
            if any(n in seen for n in nbs) and any(n not in seen and _station(m.get(*n)) and walkable(m.get(*n))
                                                   for n in nbs):
                plugs += _move_dense(m, (x, y), t.apath, fronts | set(nbs), keep)
                seen = reach(m)
        n_moved += plugs
        # 2c. loose portables that part a room (portable_joins)
        joined = portable_joins(m, fronts)
        if joined:
            n_moved += joined
            seen = reach(m)
        moved += n_moved
        # 3. cut off pieces: a door through one plain wall
        un = {(x, y) for (x, y, z), t in m.tiles.items() if _station(t) and walkable(t) and (x, y) not in seen}
        n_cut = 0
        done = set()
        for p0 in sorted(un):
            if p0 in done:
                continue
            comp, st = {p0}, [p0]
            while st:
                a = st.pop()
                for dx, dy in N4:
                    b = (a[0] + dx, a[1] + dy)
                    if b in un and b not in comp:
                        comp.add(b)
                        st.append(b)
            done |= comp
            if any(m.get(*c).apath.startswith(SEALED) for c in comp):
                continue
            area0 = m.get(*p0).apath
            best = None
            for p in comp:
                for dx, dy in N4:
                    w, q = (p[0] + dx, p[1] + dy), (p[0] + 2 * dx, p[1] + 2 * dy)
                    tw, tq = m.get(*w), m.get(*q)
                    if tw is None or tq is None or q not in seen or not tw.tpath.startswith("/turf/closed/wall") \
                            or tw.objs:
                        continue
                    side = [m.get(w[0] + dy, w[1] + dx), m.get(w[0] - dy, w[1] - dx)]
                    if not all(s is not None and s.tpath.startswith("/turf/closed") for s in side):
                        continue
                    g = tq.apath
                    rank = 0 if g == area0 else 1 if _group(g) == _group(area0) else 2 if g.startswith("/area/hallway") \
                        else 3 if g.startswith("/area/maintenance") else 4
                    sc = (rank + (2 if "r_wall" in tw.tpath else 0), w)
                    if best is None or sc < best[0]:
                        best = (sc, w, area0, g, (dx, dy), q)
            if best:
                _, w, a0, g = best[:4]
                maint = g.startswith("/area/maintenance") or a0.startswith("/area/maintenance")
                if g.startswith("/area/hallway") and a0.startswith("/area/hallway"):
                    # hall onto hall: the wall goes, no door, along the whole run where hall floor is on both sides
                    # (a sealed hall stub is the hall's own floor)
                    d = best[4]
                    run = [w]
                    for sgn in (1, -1):
                        k = 1
                        while True:
                            v = (w[0] + sgn * k * d[1], w[1] + sgn * k * d[0])
                            a_, b_ = m.get(v[0] - d[0], v[1] - d[1]), m.get(v[0] + d[0], v[1] + d[1])
                            tv = m.get(*v)
                            if tv is None or not tv.tpath.startswith("/turf/closed/wall") or tv.objs \
                                    or not (a_ is not None and b_ is not None and walkable(a_) and walkable(b_)
                                            and a_.apath.startswith("/area/hallway") and b_.apath.startswith("/area/hallway")):
                                break
                            run.append(v)
                            k += 1
                    for v in run:
                        m.set(v[0], v[1], dmm.Tile([], dmm.Atom(m.get(*best[5]).tpath), dmm.Atom(a0)))
                    n_cut += 1
                    seen = reach(m)
                    continue
                m.set(w[0], w[1], dmm.Tile([dmm.Atom("/obj/machinery/door/airlock/maintenance" if maint
                                                     else "/obj/machinery/door/airlock")],
                                           dmm.Atom("/turf/open/floor/plating" if maint else "/turf/open/floor/plasteel"),
                                           dmm.Atom(a0)))
                n_cut += 1
                seen = reach(m)
        cut += n_cut
        if not n_moved and not n_cut:
            break
        if len(reach(m)) <= before and not n_cut:
            break
    low = cut_off(m)
    log("walkfix: %d firedoors opened, %d dense things moved off door fronts, %d doors cut; %d areas under %d%% "
        "walkable: %s" % (opened, moved, cut, len(low), LOW * 100, ", ".join(a.replace("/area/", "") for a in low[:12])))
    return low


LOOSE = ("/obj/structure/closet", "/obj/structure/table", "/obj/structure/chair", "/obj/structure/rack",
         "/obj/structure/reagent_dispensers", "/obj/item", "/obj/structure/girder", "/obj/structure/frame")


def _plain_wall(m, w, d):
    """A wall tile a door can go through on axis d: plain wall, nothing on it, closed on both sides across d."""
    tw = m.get(*w)
    if tw is None or not tw.tpath.startswith("/turf/closed/wall") or tw.objs:
        return False
    side = [m.get(w[0] + d[1], w[1] + d[0]), m.get(w[0] - d[1], w[1] - d[0])]
    return all(s_ is not None and s_.tpath.startswith("/turf/closed") for s_ in side)


def stub_doors(m, log=print, longest=5):
    """Dead-end 1-wide maint and hall runs longer than `longest` (the stock maps' longest, forge/walk.stubs) end in
    a way on: an airlock through the plain wall ahead of or beside the tip where a hall or maint floor lies past it
    (through two walls: a floor tile and the airlock), loose furniture on that floor moved aside; else the run is
    walled back to `longest`. The n2 builds had 10-13 tile runs along a department's edge stopping one or two walls
    short of a hall (the gate's "dead ends" on 2 of 4, 2026-12-05). Before the networks (a cut run takes no pipe
    with it) and before doordb.style, which names and styles the new doors."""
    from forge import walk
    sm = parse.SemanticMap(m, "", 1)
    tips, _ = walk.stubs(sm)
    corr = {p for p, c in sm.cls.items() if c == "F" and sm.group.get(p) in ("maint", "hall")}
    walkset = {p for p, c in sm.cls.items() if c in ("F", "D")}
    opened = trimmed = 0
    for tip, ln in sorted(tips, key=lambda s_: -s_[1]):
        if ln <= longest:
            continue
        t0 = m.get(*tip)
        if t0 is None or _floor_gone(t0):
            continue
        a0 = t0.apath
        back = [d for d in N4 if (tip[0] + d[0], tip[1] + d[1]) in walkset]
        best = None
        for d in N4:
            if d in back:
                continue
            for k in (1, 2):
                ws = [(tip[0] + d[0] * i, tip[1] + d[1] * i) for i in range(1, k + 1)]
                q = (tip[0] + d[0] * (k + 1), tip[1] + d[1] * (k + 1))
                if not all(_plain_wall(m, w, d) for w in ws):
                    break
                tq = m.get(*q)
                if tq is None or not _open_floor(tq) or not _station(tq) or _door(tq)                         or not tq.apath.startswith(("/area/hallway", "/area/maintenance")):
                    continue
                move = _blocked(tq)
                if move and any(kit.is_dense_atom(o) and not o.path.startswith(LOOSE) for o in tq.objs):
                    continue
                sc = (k, int(move), 0 if tq.apath.startswith("/area/hallway") else 1,
                      sum("r_wall" in m.get(*w).tpath for w in ws), ws[0])
                if best is None or sc < best[0]:
                    best = (sc, ws, q, move)
                break
        if best:
            _, ws, q, move = best
            if move:
                _move_dense(m, q, m.get(*q).apath, {q} | set(ws))
            maint = a0.startswith("/area/maintenance") or m.get(*q).apath.startswith("/area/maintenance")
            turf = "/turf/open/floor/plating" if maint else "/turf/open/floor/plasteel"
            for w in ws[:-1]:
                m.set(w[0], w[1], dmm.Tile([], dmm.Atom(turf), dmm.Atom(a0)))
            w = ws[-1]
            m.set(w[0], w[1], dmm.Tile([dmm.Atom("/obj/machinery/door/airlock/maintenance" if maint
                                                 else "/obj/machinery/door/airlock")], dmm.Atom(turf), dmm.Atom(a0)))
            opened += 1
            continue
        # no wall to open: wall the run back from its tip to `longest` tiles
        run, prev, cur = [tip], None, tip
        while len(run) < ln:
            nx = [(cur[0] + d[0], cur[1] + d[1]) for d in N4 if (cur[0] + d[0], cur[1] + d[1]) in walkset
                  and (cur[0] + d[0], cur[1] + d[1]) != prev]
            if len(nx) != 1 or nx[0] not in corr:
                break
            prev, cur = cur, nx[0]
            run.append(cur)
        for p in run[:max(0, ln - longest)]:
            tp = m.get(*p)
            if any(o.path.startswith(("/obj/machinery", "/obj/structure")) and not o.path.startswith(LOOSE)
                   and not o.path.startswith(("/obj/machinery/light", "/obj/structure/sign")) for o in tp.objs):
                break
            m.set(p[0], p[1], dmm.Tile([], dmm.Atom("/turf/closed/wall"), dmm.Atom(a0)))
            walkset.discard(p)
            trimmed += 1
    log("stub doors: %d dead-end runs over %d tiles given an airlock at their tip, %d tiles of the rest walled back"
        % (opened, longest, trimmed))
    return opened


def _floor_gone(t):
    return not t.tpath.startswith("/turf/open")


if __name__ == "__main__":
    m_ = dmm.read(os.path.join(parse.ROOT, "data", "mapforge", sys.argv[1] + ".dmm"))
    for a, (r, n) in sorted(measure(m_).items(), key=lambda kv: kv[1][0] / float(kv[1][1])):
        if r < LOW * n and n >= 6:
            print("%.2f %s %d/%d" % (r / float(n), a, r, n))
