"""Department placement by constraint solver (OR-Tools CP-SAT): a prototype beside compose.BU's slot search.

compose.BU draws a skeleton, deals the departments out to slots and slides each one along its spoke until it fits.
Nothing in that knows that the cargo bay needs a shuttle's worth of space outside it or that toxins vents to space, so
later passes had to repair it (studies/night_2026_12_06.md "Still open"). Here all of it is stated at once:

  hard   no two departments, halls, lobbies or shuttle berths overlap, and departments keep a maint gap;
         every department fronts on a spoke or on the core loop; engineering and atmos share a wall;
         a clear run of space outside the cargo bay, the mining dock and the toxins lab (PORTS), and past both lobbies
         for their shuttles; no spoke longer than SPOKE_MAX.
  soft   a small, near square station; short spokes; departments humans put together near each other
         (dept_adjacency P(adj)); each department about as far out as on the human maps; every must-have room kept.

The departments' shapes come from the same planners as before (compose.fit / compose.get, so gen/learn/mapper.py under
GEN_DEPTS=mapper): a pool of drawn plans for each department, and the solver picks one with its place.

    GEN_LAYOUT=solver python tools/mapforge/gen/build.py --crew 100 --seed 7 --stage full
    python tools/mapforge/gen/solve_layout.py 100 7 [--subs 3] [--out dir]        # block plans and pictures only

Needs ortools (python -m venv --system-site-packages data/mapforge/solver_venv; pip install ortools).
"""
import math
import os
import pickle
import random
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
for p_ in (os.path.join(HERE, ".."), os.path.join(HERE, "learn"), HERE):
    if p_ not in sys.path:
        sys.path.insert(0, p_)
import blocks as BL  # noqa: E402
import compose as CP  # noqa: E402

PAD = 30            # space round a plan tested on its own
GAP = 2             # free cells between two departments: maint (compose.BU.maint fills gaps of 1-3)
SPOKE_MAX = 68      # engineering and atmos side by side take 55 of it on crew 100
SPOKE_FAR = 48      # past this a spoke costs four times as much (skel.spoke_len's ceiling is 62 with the lobby)
WORLD = 125         # the plane is -WORLD..WORLD
TBAR = 11           # a spoke tip's cross hall reaches this far either side (blocks._tbar: arms 7 + tail 3)
SECONDS = float(os.environ.get("GEN_SOLVE_SECONDS", "40"))
WORKERS = int(os.environ.get("GEN_SOLVE_WORKERS", "4"))
ALONE = ("security", "medical", "science", "cargo", "service", "civic", "dorms")
POWER = "power"     # engineering and atmos, one block of two
# room -> (tiles of its wall that must be open to space, how far out the space stays clear)
PORTS = {"science": (("/area/science/mixing", 5, 12),)}
# cargo's two berths come from the generator's own dock passes run on the bare plan (gen/net.py)
BAY, MINING = "/area/quartermaster/storage", "/area/quartermaster/miningdock"
DOCKED = ("cargo",)
# past the spoke's tip: (half width, depth) of the lobby, then of the space its shuttle takes
LOBBY = {"arrivals": ((6, 19), (9, 10)), "escape": ((6, 19), (9, 24))}
AI_BOX = (15, 32)
R_EST = 85          # the station radius radial places are measured against, on crew 100 (8800 floor)


# ------------------------------------------------------------------------------------------------ shapes
class Shape:
    """A drawn department (compose.Comp or floorplan.Plan) with its box and the ways its hull rooms face space."""

    def __init__(self, dept, parts, short, loop=0):
        self.dept, self.parts, self.short, self.loop = dept, parts, short, loop
        # parts: [(dept, comp, u offset)]; u runs along the hall from the box's low end, v away from it
        self.w = max(off + _span(C)[1] - _span(C)[0] + 1 for _, C, off in parts)
        self.h = max(max(c[1] for c in C.cells) + 1 for _, C, _ in parts)
        self.floor = sum(len(C.floor) + len(C.corr) for _, C, _ in parts)
        self.clear = {}         # way -> the frame cells to keep maint off
        self.ports = self._docks() if dept in DOCKED else self._toxins() if dept in PORTS else [()]

    def _bare(self, other):
        """The plan alone in space as a map, its frame's (0, 0) at (PAD + 1, PAD + 1): floors, walls, doors."""
        from forge import dmm
        C = self.parts[0][1]
        x0 = _span(C)[0]
        m = dmm.Map(self.w + 2 * PAD, self.h + 2 * PAD, 1)
        at = {c: rm["area"] for rm in C.rooms for c in rm["F"]}
        for x in range(1, m.maxx + 1):
            for y in range(1, m.maxy + 1):
                c = (x - PAD - 1 + x0, y - PAD - 1)
                if c in C.cells:
                    door = c in C.doors or c in C.front
                    fl = door or c in C.floor or c in C.corr
                    t = dmm.Tile([dmm.Atom(BL.DOOR)] if door else [], dmm.Atom(BL.TURF_FLOOR if fl else BL.TURF_WALL),
                                 dmm.Atom(at.get(c, other)))
                else:
                    t = dmm.Tile([], dmm.Atom(BL.TURF_SPACE), dmm.Atom("/area/space"))
                m.set(x, y, t)
        return m

    def _toxins(self):
        """Science: a run of space where the generator's own burn chamber step puts the chamber on the bare plan. A
        plan it finds no wall on counts as a must room short."""
        import fn_science_cargo as FSC
        m = self._bare("/area/science/research")
        was = {k: t.tpath.startswith("/turf/open/space") for k, t in m.tiles.items()}
        try:
            ok = FSC.place_burn_chamber(m, lambda t: None)
        except Exception:                      # noqa: BLE001 - no site on this plan
            ok = 0
        cells = [(x - PAD - 1, y - PAD - 1) for (x, y, z), t in m.tiles.items() if t.apath == FSC.CHAMBER]
        if not ok or not cells:
            self.short += 1
            return self._ports()
        # the chamber's vent side: the way out of the box nearest to it
        xs, ys = [c[0] for c in cells], [c[1] for c in cells]
        a, b, c, d = min(xs) - 2, max(xs) + 3, max(1, min(ys) - 2), max(ys) + 3
        deep = 14
        side = min((self.h - 1 - max(ys), "back"), (min(xs), "low"), (self.w - 1 - max(xs), "high"))[1]
        way = {"back": (a, b, self.h, self.h + deep), "low": (-deep, 0, c, d), "high": (self.w, self.w + deep, c, d)}[side]
        self.chamber = True
        # maint keeps off the space between the chamber and the box's edge too
        self.clear[(way,)] = {(x, y) for x in range(min(a, way[0]), max(b, way[1])) for y in range(c, max(d, way[3]))
                              if (a <= x < b if side == "back" else c <= y < d)}
        return [(way,)]

    def _docks(self):
        """Cargo: the plan alone in space, and every berth supply_dock and head_dock find for the supply and the
        mining shuttle on it."""
        import net as NT
        m, pad = self._bare("/area/quartermaster/office"), PAD

        def local(tiles):
            return {(x - pad - 1, y - pad - 1) for x, y in tiles}

        def berths(area, dock, most):
            box = NT._tiles_of(m, area, exact=True)
            taken, out = set(), []
            while box and len(out) < most:
                new = set(taken)
                if dock(NT._Shadow(m, {}), box, new) is None or new == taken:
                    break
                out.append(local(new - taken))
                # the next one: not on this berth's middle
                xs, ys = [c[0] for c in new - taken], [c[1] for c in new - taken]
                cx, cy = (min(xs) + max(xs)) // 2, (min(ys) + max(ys)) // 2
                taken |= {(cx + i, cy + j) for i in (-1, 0, 1) for j in (-1, 0, 1)}
            return out
        bay = berths(BAY, lambda sh, box, cl: NT.supply_dock(sh, box, "a", "b", cl), 4)
        mine = berths(MINING, lambda sh, box, cl: NT.head_dock(sh, box, "mining", "a", "b", cl, ways=(False,)), 4)

        def rect(cells):
            """The berth's box outside the department's box."""
            xs, ys = [c[0] for c in cells], [c[1] for c in cells]
            r = [min(xs), max(xs) + 1, min(ys), max(ys) + 1]
            cut = [(r[1] - max(r[0], self.w), (max(r[0], self.w), r[1], r[2], r[3])),
                   (min(r[1], 0) - r[0], (r[0], min(r[1], 0), r[2], r[3])),
                   (r[3] - max(r[2], self.h), (r[0], r[1], max(r[2], self.h), r[3]))]
            return max(cut)[1] if max(cut)[0] > 0 else None
        out = []
        for b in bay:
            rb = rect(b)
            if rb is None or rb[2] < 0:     # over the hall it fronts on
                continue
            pairs = [(rb, rect(q), q) for q in mine if rect(q) and rect(q)[2] >= 0 and not _over(rb, rect(q))
                     and not b & q]
            for r1, r2, q in pairs:
                out.append((r1, r2))
                self.clear[(r1, r2)] = b | q
            if not pairs:
                out.append((rb,))
                self.clear[(rb,)] = b
        if any(len(w) == 2 for w in out):
            out = [w for w in out if len(w) == 2]
        elif out:
            self.short += 1
        return sorted(set(out))

    def _ports(self):
        """Every way to give each hull room its run of space: tuples of (u0, u1, v0, v1) outside the box."""
        _, C, off = self.parts[0]
        x0 = _span(C)[0]
        inner = C.floor | C.corr | C.doors | C.front | getattr(C, "space", set())
        ways = []
        for area, need, deep in PORTS[self.dept]:
            F = set()
            for rm in C.rooms:
                if rm["area"] == area:
                    F |= set(rm["F"])
            got = []
            for side in ("back", "low", "high"):
                lanes = []
                if side == "back":
                    for x in sorted({c[0] for c in F}):
                        top = max(c[1] for c in F if c[0] == x)
                        if not any((x, y) in inner for y in range(top + 1, self.h + 1)):
                            lanes.append(x - x0)
                else:
                    for y in sorted({c[1] for c in F}):
                        end = min(c[0] for c in F if c[1] == y) if side == "low" else max(c[0] for c in F if c[1] == y)
                        rng = range(x0 - 1, end) if side == "low" else range(end + 1, x0 + self.w + 1)
                        if not any((x, y) in inner for x in rng):
                            lanes.append(y)
                a, b = _run(lanes)
                if b - a < need:
                    continue
                got.append({"back": (a - 1, b + 1, self.h, self.h + deep), "low": (-deep, 0, a - 1, b + 1),
                            "high": (self.w, self.w + deep, a - 1, b + 1)}[side])
            ways.append(got)
        out = [()]
        for i, got in enumerate(ways):
            if not got:
                if i == 0:
                    return []           # the department's main hull room is walled in: this plan is no use
                self.short += 1
                continue
            out = [o + (g,) for o in out for g in got if not any(_over(g, q) for q in o)] or out
        return out


def _span(C):
    if not hasattr(C, "_xspan"):
        xs = [c[0] for c in C.cells]
        C._xspan = (min(xs), max(xs))
    return C._xspan


def _run(vals):
    """The longest run of consecutive integers in vals, as (first, last + 1)."""
    best, i = (0, 0), 0
    while i < len(vals):
        j = i
        while j + 1 < len(vals) and vals[j + 1] == vals[j] + 1:
            j += 1
        if vals[j] + 1 - vals[i] > best[1] - best[0]:
            best = (vals[i], vals[j] + 1)
        i = j + 1
    return best


def _over(a, b):
    return a[0] < b[1] and b[0] < a[1] and a[2] < b[3] and b[2] < a[3]


def _short(dept, C):
    return sum(1 for a in CP._anchors(dept) if not any(rm["area"] == a for rm in C.rooms))


def _draw(job):
    """One plan for the pool (runs in a worker)."""
    kind, dept, target, W, h, salt, front = job
    t0 = time.time()
    if dept == "cargo":
        # 23 of 32 human stations have the room, but a corpus of the local maps alone leaves it off the must list
        import floorplan as FP
        FP._must().add(MINING)
    if kind == "loop":
        C = CP.get(dept, target, W, salt, Dmax=h, stem=(1, front - 4), halls=(("F", 0, front - 1), "L"))
    elif dept in ("engineering", "atmos"):
        C = CP.fit(dept, target, W, h, salt, halls=("F",))
    else:
        # not fit(): it tries every depth and width for a must room, and the solver picks from the pool anyway
        C = CP.get(dept, target, W, salt, Dmax=max(18, int(1.4 * h)), halls=("F",))
    return job, C, time.time() - t0


def pool(prog, params, fronts, salt, log=print):
    """{dept: [Shape]}: plans of several proportions for each department, for the spokes and for the loop's sides."""
    q = dict(BL.DEFAULT_PARAMS, **params)
    b = prog["budgets"]
    jobs = []
    for d in ALONE + ("engineering", "atmos"):
        t = b[d] * q["qmul"].get(d, 1.0)
        foot = t / BL.FLOOR_RATIO * 1.06
        for i, asp in enumerate((0.6, 0.9, 1.35)):          # along the hall over depth
            h = max(8, min(38, int(round(math.sqrt(foot / asp)))))
            W = max(9, int(round(foot / h)))
            if d == "atmos":
                W = max(W, 22)
            if d == "engineering":
                import floorplan as FP
                W = max(W, FP.ANNEX_BLOCK_W + 1)
            for s in range(3 if d in PORTS or d in DOCKED else 1):
                jobs.append(("spoke", d, t, W, h, "%s|v%d" % (salt, s), 0))
        if d in ALONE and foot <= 1300:
            for f in fronts:
                for W in (f + 6,):
                    jobs.append(("loop", d, t, W, max(18, int(1.3 * foot / W)), "%s|loop" % salt, f))
    import multiprocessing as mp
    t0 = time.time()
    with mp.get_context("spawn").Pool(WORKERS) as pl:
        done = pl.map(_draw, jobs, chunksize=1)
    out, seen = {}, set()
    for (kind, d, t, W, h, s, f), C, _ in done:
        if C is None or not C.cells:
            continue
        key = (d, f, frozenset(C.cells))
        if key in seen:
            continue
        seen.add(key)
        out.setdefault(d, []).append((f, C, t))
    shapes = {}
    for d in ALONE:
        for f, C, t in out.get(d, ()):
            s = Shape(d, [(d, C, 0)], _short(d, C), f)
            s.miss = max(0.0, 1.0 - s.floor / float(t))
            if s.ports:
                shapes.setdefault(d, []).append(s)
    for _, E, te in out.get("engineering", ()):
        for _, A, ta in out.get("atmos", ()):
            we, wa = _span(E)[1] - _span(E)[0] + 1, _span(A)[1] - _span(A)[0] + 1
            s = Shape(POWER, [("engineering", E, 0), ("atmos", A, we)], _short("engineering", E) + _short("atmos", A))
            s.miss = max(0.0, 1.0 - s.floor / float(te + ta))
            shapes.setdefault(POWER, []).append(s)
    for d, v in shapes.items():
        # the ones that keep the most must rooms, then nearest their floor: 7 for the spokes, 7 for the loop
        v.sort(key=lambda s: (s.short, s.miss, s.w * s.h))
        shapes[d] = [s for s in v if not s.loop][:7] + [s for s in v if s.loop][:7]
    by = {}
    for j, _, sec in done:
        by[j[1]] = by.get(j[1], 0) + sec
    log("solver: drawing seconds %s" % {d: round(v) for d, v in by.items()})
    log("solver: %d plans drawn in %.0f s: %s" % (len(jobs), time.time() - t0, {
        d: "%d (%d must rooms short)" % (len(v), min(s.short for s in v)) for d, v in shapes.items()}))
    return shapes


# ------------------------------------------------------------------------------------------------ hosts
class Host:
    """A hall edge a department can front on. Along it runs coordinate a from (its axis, s0, sd); the department
    stands on the side cn of cross coordinate c0."""

    def __init__(self, name, axis, s0, sd, c0, cn, spoke=None, front=0):
        self.name, self.axis, self.s0, self.sd, self.c0, self.cn = name, axis, s0, sd, c0, cn
        self.spoke, self.front = spoke, front

    def rect(self, a, u0, u1, v0, v1):
        """(x low, width, y low, height) of the frame rectangle at along position a (an int or a solver variable)."""
        along = self.s0 + a + u0 if self.sd > 0 else self.s0 - a - u1 + 1
        cross = self.c0 + v0 if self.cn > 0 else self.c0 - v1 + 1
        return (along, u1 - u0, cross, v1 - v0) if self.axis == "x" else (cross, v1 - v0, along, u1 - u0)

    def frame(self, a, w, flip):
        at = self.s0 + self.sd * (a + (w - 1 if flip else 0))
        s = -self.sd if flip else self.sd
        if self.axis == "x":
            return CP.Frame((at, self.c0), (s, 0), (0, self.cn))
        return CP.Frame((self.c0, at), (0, s), (self.cn, 0))


def hosts(L):
    out = []
    lx0, ly0, lx1, ly1 = L.loop_box
    by = {e["side"]: e for e in L.spoke_list}
    for i, e in enumerate(L.spoke_list):
        ax = "y" if e["side"] in "NS" else "x"
        s0 = e["start"][1] if ax == "y" else e["start"][0]
        for k in (1, -1):
            out.append(Host("%s%+d" % (e["side"], k), ax, s0, sum(e["d"]), e["hi"] + 1 if k > 0 else e["lo"] - 1, k, i))
    for side in "NSEW":
        lo, hi = (lx0, lx1) if side in "NS" else (ly0, ly1)
        c0 = {"N": ly1 + 1, "S": ly0 - 1, "E": lx1 + 1, "W": lx0 - 1}[side]
        cn = 1 if side in "NE" else -1
        ax = "x" if side in "NS" else "y"
        e = by.get(side)
        ends = ((e["hi"] + 1, 1), (e["lo"] - 1, -1)) if e else ((lo, 1),)
        for s0, sd in ends:
            f = (hi - s0 if sd > 0 else s0 - lo) + 1
            if f >= 8:
                out.append(Host("loop %s%s" % (side, "+" if sd > 0 else "-"), ax, s0, sd, c0, cn, None, f))
    return out


# ------------------------------------------------------------------------------------------------ the model
def solve(L, shapes, seed, seconds=SECONDS, log=print):
    from ortools.sat.python import cp_model
    M = cp_model.CpModel()
    H = hosts(L)
    n = len(L.spoke_list)
    iv = lambda name, lo=-WORLD, hi=WORLD: M.new_int_var(lo, hi, name)          # noqa: E731
    solid = ([], [])            # everything with its real size: halls, departments, lobbies, runs of space
    apart = ([], [])            # departments with the maint gap added
    boxed = []                  # (x low, x high, y low, y high) of what counts for the station's size

    def fixed(x, w, y, h, name):
        solid[0].append(M.new_fixed_size_interval_var(x, w, name + "x"))
        solid[1].append(M.new_fixed_size_interval_var(y, h, name + "y"))

    lx0, ly0, lx1, ly1 = L.loop_box
    fixed(lx0, lx1 - lx0 + 1, ly0, ly1 - ly0 + 1, "loop")
    # spokes: their length, and what stands past their tips
    Ls = []
    roles = ["arrivals", "escape"] + (["ai"] if n > 2 else [])
    role = {r: [M.new_bool_var("%s@%d" % (r, i)) for i in range(n)] for r in roles}
    for r in roles:
        M.add_exactly_one(role[r])
    for i in range(n):
        M.add_at_most_one(role[r][i] for r in roles)
    for i, e in enumerate(L.spoke_list):
        ln = iv("L%d" % i, 14, SPOKE_MAX)
        Ls.append(ln)
        ax_y = e["side"] in "NS"
        s0 = e["start"][1] if ax_y else e["start"][0]
        sd = sum(e["d"])

        def strip(u0, u1, c0, c1, lit, name, count=True):
            """Along the spoke from u0 to u1 (solver expressions), across from c0 to c1."""
            size = iv(name + "s", 0, WORLD)
            M.add(size == u1 - u0)
            lo, hi = iv(name + "a", -2 * WORLD, 2 * WORLD), iv(name + "b", -2 * WORLD, 2 * WORLD)
            M.add(lo == (s0 + u0 if sd > 0 else s0 - u1 + 1))
            M.add(hi == lo + size)
            if lit is None:
                al = M.new_interval_var(lo, size, hi, name)
                cr = M.new_fixed_size_interval_var(c0, c1 - c0 + 1, name + "c")
            else:
                al = M.new_optional_interval_var(lo, size, hi, lit, name)
                cr = M.new_optional_fixed_size_interval_var(c0, c1 - c0 + 1, lit, name + "c")
            solid[0].append(cr if ax_y else al)
            solid[1].append(al if ax_y else cr)
            if count:
                boxed.append(((c0, c1 + 1, lo, hi) if ax_y else (lo, hi, c0, c1 + 1), lit))
        strip(0, ln - 3, e["lo"], e["hi"], None, "spoke%d" % i)
        strip(ln - 3, ln, e["lo"] - TBAR, e["hi"] + TBAR, None, "tbar%d" % i)
        for r in roles:
            if r == "ai":
                strip(ln, ln + AI_BOX[1], e["c"] - AI_BOX[0], e["c"] + AI_BOX[0], role[r][i], "ai%d" % i)
                continue
            (hw, dp), (hw2, dp2) = LOBBY[r]
            strip(ln, ln + dp, e["c"] - hw, e["c"] + hw, role[r][i], "%s%d" % (r, i))
            strip(ln + dp, ln + dp + dp2, e["c"] - hw2, e["c"] + hw2, role[r][i], "%sdock%d" % (r, i), False)
    # departments
    opts, centre, cost = {}, {}, []
    for d, shs in shapes.items():
        x, y, w, h = iv(d + "x"), iv(d + "y"), iv(d + "w", 1, WORLD), iv(d + "h", 1, WORLD)
        a = iv(d + "a", 0, SPOKE_MAX)
        x1, y1 = iv(d + "x1"), iv(d + "y1")
        solid[0].append(M.new_interval_var(x, w, x1, d + "X"))
        solid[1].append(M.new_interval_var(y, h, y1, d + "Y"))
        apart[0].append(M.new_interval_var(x, w + GAP, x1 + GAP, d + "Xg"))
        apart[1].append(M.new_interval_var(y, h + GAP, y1 + GAP, d + "Yg"))
        boxed.append(((x, x1, y, y1), None))
        np = max(len(p) for s in shs for p in s.ports)
        prt = []
        for j in range(np):
            on = M.new_bool_var("%sport%d" % (d, j))
            v = [iv("%sp%d%s" % (d, j, c)) for c in "xyuv"] + [iv("%sp%d%s" % (d, j, c), 1, WORLD) for c in "wh"]
            solid[0].append(M.new_optional_interval_var(v[0], v[4], v[2], on, "%sP%dX" % (d, j)))
            solid[1].append(M.new_optional_interval_var(v[1], v[5], v[3], on, "%sP%dY" % (d, j)))
            prt.append((on, v))
        lits = []
        for s in shs:
            for ho in H:
                if bool(s.loop) != (ho.spoke is None) or (s.loop and ho.front < s.loop):
                    continue
                for flip in ((False,) if s.loop else (False, True)):
                    for ways in s.ports:
                        b = M.new_bool_var("o")
                        lits.append(b)
                        opts[b.index] = (d, s, ho, flip, ways, a, b)
                        rx, rw, ry, rh = ho.rect(a, 0, s.w, 0, s.h)
                        M.add(x == rx).only_enforce_if(b)
                        M.add(y == ry).only_enforce_if(b)
                        M.add(w == rw).only_enforce_if(b)
                        M.add(h == rh).only_enforce_if(b)
                        if ho.spoke is None:
                            M.add(a == 0).only_enforce_if(b)
                        else:
                            M.add(a + s.w + 4 <= Ls[ho.spoke]).only_enforce_if(b)
                        for j, (on, v) in enumerate(prt):
                            if j >= len(ways):
                                M.add_implication(b, ~on)
                                continue
                            u0, u1, v0, v1 = ways[j]
                            if flip:
                                u0, u1 = s.w - u1, s.w - u0
                            px, pw, py, ph = ho.rect(a, u0, u1, v0, v1)
                            M.add_implication(b, on)
                            for var, val in ((v[0], px), (v[1], py), (v[4], pw), (v[5], ph)):
                                M.add(var == val).only_enforce_if(b)
                        cost.append(b * int(150 * s.short + 120 * s.miss))
        if not lits:
            log("solver: no place for %s" % d)
            return None
        M.add_exactly_one(lits)
        cx, cy = iv(d + "cx", -2 * WORLD, 2 * WORLD), iv(d + "cy", -2 * WORLD, 2 * WORLD)       # twice the centre
        M.add(cx == x + x1)
        M.add(cy == y + y1)
        centre[d] = (cx, cy)
    M.add_no_overlap_2d(*solid)
    M.add_no_overlap_2d(*apart)
    # the station's box
    bx0, bx1, by0, by1 = iv("bx0"), iv("bx1"), iv("by0"), iv("by1")
    for (p, q, r, s), lit in boxed:
        cs = [M.add(bx0 <= p), M.add(bx1 >= q), M.add(by0 <= r), M.add(by1 >= s)]
        if lit is not None:
            for c in cs:
                c.only_enforce_if(lit)
    W, Hh = bx1 - bx0, by1 - by0
    skew = iv("skew", 0, 2 * WORLD)
    M.add(skew >= W - Hh)
    M.add(skew >= Hh - W)
    longest = iv("longest", 0, 2 * WORLD)
    M.add(longest >= W)
    M.add(longest >= Hh)
    cost += [longest * 14, (W + Hh) * 5, skew * 3] + [ln * 3 for ln in Ls]
    for i, ln in enumerate(Ls):
        far = iv("far%d" % i, 0, SPOKE_MAX)
        M.add(far >= ln - SPOKE_FAR)
        cost.append(far * 9)

    def dist(p, q, name):
        out = 0
        for i in (0, 1):
            t = iv(name + str(i), 0, 4 * WORLD)
            M.add(t >= p[i] - q[i])
            M.add(t >= q[i] - p[i])
            out = out + t
        return out
    # neighbours: P(adj) over the human maps, over the 0.3 of an average pair
    names = list(shapes)
    member = {POWER: ("engineering", "atmos")}
    for i, p in enumerate(names):
        for q in names[i + 1:]:
            pr = max(L.P.get(BL.pkey(m, k), 0.16) for m in member.get(p, (p,)) for k in member.get(q, (q,)))
            wt = int(round((pr - 0.3) * 5))
            if wt > 0:
                cost.append(dist(centre[p], centre[q], p + q) * wt)
    # about as far out as humans put it: the band's radii times a station radius of about R_EST tiles
    for d, (cx, cy) in centre.items():
        for m in member.get(d, (d,))[:1]:
            band = L.rband.get(m)
            if not band:
                continue
            ax, ay = iv(d + "ax", 0, 4 * WORLD), iv(d + "ay", 0, 4 * WORLD)
            M.add_abs_equality(ax, cx)
            M.add_abs_equality(ay, cy)
            off = iv(d + "off", 0, 8 * WORLD)
            R = 2 * 1.2 * R_EST * math.sqrt(L.p["floor"] / 8800.0)      # centres are doubled; |x| + |y| for a radius
            M.add(off >= ax + ay - int(band[1] * R))
            M.add(off >= int(band[0] * R) - ax - ay)
            cost.append(off * 6)
    obj = sum(cost)
    M.minimize(obj)
    S = cp_model.CpSolver()
    S.parameters.max_time_in_seconds = seconds
    S.parameters.num_workers = WORKERS
    S.parameters.random_seed = seed
    t0 = time.time()
    st = S.solve(M)
    log("solver: %s in %.0f s, cost %.0f (bound %.0f), %d choices" % (
        S.status_name(st), time.time() - t0, S.objective_value if st in (2, 4) else -1, S.best_objective_bound, len(opts)))
    if st not in (cp_model.OPTIMAL, cp_model.FEASIBLE):
        return None
    sol = dict(L=[S.value(v) for v in Ls], put={}, cost=S.objective_value,
               box=(S.value(bx1) - S.value(bx0), S.value(by1) - S.value(by0)))
    for r in roles:
        sol[r] = next(i for i in range(n) if S.value(role[r][i]))
    for d, s, ho, flip, ways, a, b in opts.values():
        if S.value(b):
            av = S.value(a)
            runs = []
            for u0, u1, v0, v1 in ways:
                if flip:
                    u0, u1 = s.w - u1, s.w - u0
                runs.append(ho.rect(av, u0, u1, v0, v1))
            for u, v in s.clear.get(ways, ()):
                for du, dv in [(i, j) for i in range(-2, 3) for j in range(-2, 3)]:
                    u_ = s.w - 1 - u - du if flip else u + du
                    if v + dv > 0:
                        runs.append(ho.rect(av, u_, u_ + 1, v + dv, v + dv + 1))
            sol["put"][d] = dict(shape=s, host=ho, a=av, flip=flip, runs=runs)
    return sol


# ------------------------------------------------------------------------------------------------ the station
class Solved(CP.BU):
    """compose.BU with the departments, the spokes' lengths and what ends them set by solve()."""
    sol = None

    def place(self):
        self.placed = {k: v for k, v in self.placed.items() if k == "command"}
        self.side_halls = []
        self.keep_clear = set()
        for d, p in self.sol["put"].items():
            s, ho = p["shape"], p["host"]
            fr0 = ho.frame(p["a"], s.w, p["flip"])
            for dept, C, off in s.parts:
                sh = off - _span(C)[0]
                base = fr0((sh, 0))
                fr = CP.Frame(base, (fr0((1, 0))[0] - fr0((0, 0))[0], fr0((1, 0))[1] - fr0((0, 0))[1]),
                              (fr0((0, 1))[0] - fr0((0, 0))[0], fr0((0, 1))[1] - fr0((0, 0))[1]))
                cells = [fr(c) for c in C.cells]
                hit = [c for c in cells if c in self.own]
                if hit:
                    raise RuntimeError("solver: %s lands on %s" % (dept, {self.own[c] for c in hit}))
                self._put(dept, C, fr)
                if ho.spoke is not None:
                    self.spoke_list[ho.spoke]["depts"][ho.cn].append((dept, p["a"], p["a"] + s.w))
            for x, w, y, h in p["runs"]:
                self.keep_clear |= {(i, j) for i in range(x, x + w) for j in range(y, y + h)}
        for e, ln in zip(self.spoke_list, self.sol["L"]):
            e["L"] = ln
        self.reserved = set()

    def maint(self):
        # maint keeps off the runs of space: they are taken while it grows, and space again after
        held = [c for c in self.keep_clear if c not in self.own]
        for c in held:
            self.own[c] = "_clear"
        CP.BU.maint(self)
        for c in held:
            del self.own[c]


_SOL = {}


def layout(prog, params, sub, P, radial, room_size, rband=None, force=None, log=print):
    """A station plan by solver: (map, layout), as compose.layout. The solution of a (crew, seed, sub, params) is kept
    for the process, so build.py's later rounds furnish the same plan again."""
    L = Solved(prog, params, sub, P, radial, room_size, rband)
    L.core()
    L.spoke_plan()
    L._gaps()
    key = (prog["crew"], prog["seed"], sub, repr(sorted(params.items(), key=str)))
    if key not in _SOL:
        fronts = sorted({h.front - h.front % 5 for h in hosts(L) if h.front >= 10})
        cache = os.environ.get("GEN_SOLVE_CACHE")
        path = os.path.join(cache, "pool_c%d_s%d_%d.pkl" % (prog["crew"], prog["seed"], sub)) if cache else None
        if path and os.path.exists(path):
            shapes = pickle.load(open(path, "rb"))
        else:
            shapes = pool(prog, params, fronts, L.salt + "|sub%d" % sub, log)
            if path:
                os.makedirs(cache, exist_ok=True)
                pickle.dump(shapes, open(path, "wb"))
        _SOL[key] = solve(L, shapes, prog["seed"] * 100 + sub, log=log)
    sol = _SOL[key]
    if sol is None:
        return None, None
    L.sol = sol
    L.lob, L.ai_at = [sol["arrivals"], sol["escape"]], sol.get("ai")
    L.cmap = {c: None for c in ("NE", "NW", "SE", "SW")}
    L.smap = {(i, k): [] for i in range(len(L.spoke_list)) for k in (1, -1)}
    L.place()
    L.info["hosts"] = {d: "%s at %d" % (p["host"].name, p["a"]) for d, p in sol["put"].items()}
    L.info["corners"], L.info["spokes"] = L.cmap, L.info["hosts"]
    L.spokes()
    L.info["placed_miss"] = round(BL.placed_miss(L), 3)
    L.maint()
    m = L.paint()
    L.info["R"] = round(L.R, 1)
    L.info["missing_depts"] = [d for d in BL.RING if d not in L.placed]
    import rooms as RM
    RM.touch_doors(m, L, log=lambda s: None)
    return m, L


def search(prog, params, tries, name, P, radial, room, rband, log, quiet, start=0):
    """build.search by solver: `tries` plans, the one with the fewest block-stage failures (no nudges between them
    and no repair: the solver has weighed the moves the repair step tries one at a time)."""
    import build as B
    best = None
    for sub in range(start, start + tries):
        m, L = layout(prog, params, sub, P, radial, room, rband, log=(lambda t: None) if quiet else print)
        if m is None:
            continue
        checks, f = B.measure(m, name)
        fails = [c for c in checks if not c["ok"]]
        log.append(dict(sub=sub, try_="solver %d" % sub, fails=[c["name"] for c in fails], params={}))
        if not quiet:
            print("  %s solver plan %d: %d fails %s" % (name, sub, len(fails), ", ".join(c["name"] for c in fails)),
                  flush=True)
        if best is None or B._nfail(fails) < B._nfail(best[2]):
            best = (m, L, fails, checks, f, sub)
    if best is None:
        raise RuntimeError("solver: no plan for %s" % name)
    return best, params


def main(argv):
    import build as B
    import gate as G
    import program as PR
    crew, seed = int(argv[0]), int(argv[1])
    subs = int(argv[argv.index("--subs") + 1]) if "--subs" in argv else 1
    out = argv[argv.index("--out") + 1] if "--out" in argv else B.PIC
    prog = PR.program(seed, crew, "hub")
    radial, room = B.targets()
    P = G.bands()[2]
    rband = {k.split(".", 1)[1]: (v[0], v[1]) for k, v in G.bands()[0].items() if k.startswith("radial.")}
    for sub in range(subs):
        t0 = time.time()
        m, L = layout(prog, dict(BL.DEFAULT_PARAMS), sub, P, radial, room, rband)
        if m is None:
            continue
        checks, _ = B.measure(m, "solve")
        bad = ["%s=%s" % (c["name"], G.CC.fmt(c["value"])) for c in checks if not c["ok"]]
        pic = B.picture(m, L, os.path.join(out, "solve_c%d_s%d_%d.png" % (crew, seed, sub)),
                        "solver c%d s%d.%d  %d fails" % (crew, seed, sub, len(bad)))
        print("sub %d: %.0f s, box %s, spokes %s, %s\n  %s\n  fails %d: %s\n  missing %s -> %s" % (
            sub, time.time() - t0, L.sol["box"], L.sol["L"], {k: L.sol.get(k) for k in ("arrivals", "escape", "ai")},
            L.info["hosts"], len(bad), ", ".join(bad), L.info["missing_depts"], pic), flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
