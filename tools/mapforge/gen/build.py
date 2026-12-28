"""Build a station from a seed and a crew size (studies/full_generator_plan.md). Today: stages S0-S2, the block plan
(M1), gated with gen/gate.py's block stage. A build that fails is retried with the next sub-seed and its numbers
nudged toward the band middle (spread, spoke reach, hall width, maint runs, a department's radial place); the
first build that passes every check is kept, else the one with the fewest failures.

    python tools/mapforge/gen/build.py --crew 80 --seed 1            # data/mapforge/gen/gen_hub_c80_s1.dmm + .png
    python tools/mapforge/gen/build.py --set                         # the regression set (gen/seeds.py)
    python tools/mapforge/gen/build.py --set --sheet                 # and one contact sheet of all of them

Output: data/mapforge/gen/<name>.dmm, <name>.json (program, tries, checks), and the block picture
data/previews/mapforge/gen/<name>.png (departments coloured, walls dark, doors yellow).
"""
import argparse
import json
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import gate as G  # noqa: E402
import program as PR  # noqa: E402
import blocks as BL  # noqa: E402
import seeds as SE  # noqa: E402
from forge import dmm, parse  # noqa: E402

OUT = os.environ.get("GEN_OUT") or os.path.join(parse.ROOT, "data", "mapforge", "gen")   # GEN_OUT: a trial folder
NUDGES = 2
STALL = 30            # repair stops after this many moves without improvement
# M2's exit test: every band and pair, plus these hard checks (walk, air and power belong to M3)
M2_HARD = ("core room types", "oversized rooms", "known paths", "solid wall filler")
# stage full gates every check but these (none since gen/net.py lays power, air and disposals, 2026-11-25)
M3_PENDING = ()
# GEN_NET=0 builds the full stage without gen/net.py's engine, docks, solars and networks (the 2026-11-23 full stage)
NETWORKS = os.environ.get("GEN_NET", "1") != "0"
# the room stage: departments composed bottom-up (gen/compose.py), or GEN_ROOMS=topdown for the old packing into
# pre-made blocks (gen/rooms.py)
BOTTOM_UP = os.environ.get("GEN_ROOMS", "bottomup") != "topdown"


# the user's hand-fix rules from the rmd session (gen/tidy.py); GEN_TIDY=0 builds without them
TIDY = os.environ.get("GEN_TIDY", "1") != "0"
# GEN_LAYOUT=solver: departments placed all at once by a constraint solver (gen/solve_layout.py, needs ortools)
SOLVER = os.environ.get("GEN_LAYOUT", "") == "solver"


def _layout(*a, **k):
    if SOLVER:
        import solve_layout as SL
        k.pop("force", None)        # the solver keeps its own solution for a sub-seed
        return SL.layout(*a, **k)
    if BOTTOM_UP:
        import compose as CP
        return CP.layout(*a, **k)
    return BL.layout(*a, **k)


PIC = os.path.join(OUT, "pictures") if os.environ.get("GEN_OUT") else os.path.join(parse.ROOT, "data", "previews",
                                                                                    "mapforge", "gen")
COL = {"command": (70, 110, 200), "security": (200, 60, 60), "medical": (90, 190, 220), "science": (170, 90, 200),
       "engineering": (230, 160, 40), "atmos": (60, 200, 160), "cargo": (160, 120, 70), "service": (120, 200, 80),
       "civic": (200, 200, 120), "dorms": (220, 130, 180), "ai": (40, 160, 90), "hall": (190, 190, 195),
       "arrivals": (235, 235, 240), "escape": (235, 235, 240), "maint": (95, 85, 70)}


def targets():
    import corpus_common as CC
    da = json.load(open(os.path.join(CC.OUT, "dept_adjacency_targets.json")))
    sp = json.load(open(os.path.join(CC.OUT, "space_sizes_targets.json")))
    radial = {d: v[1] for d, v in da["radial"].items() if v[1] is not None}
    room = {k[len("room_size_"):]: v[1] for k, v in sp.items() if k.startswith("room_size_") and v[1]}
    return radial, room


# block-stage checks of what the station needs from its layout, not its shape; each counts as BLOCK_HEAVY band fails
# in the search (a layout without the cargo dock strip loses to one with it and two more shape misses)
BLOCK_HEAVY = {"cargo dock strip": 3}


def measure(m, name):
    band, rules, P, _ = G.bands()
    sm = parse.SemanticMap(m, name, 1)
    f = {}
    f.update(G.flat_skeleton(G.SK.measure(sm)))
    f.update(G.flat_shares(G.DS.measure(sm)))
    f.update(G.flat_adj(G.DA.measure(sm), P))
    mc = re.search(r"_c(\d+)_", name or "")
    if mc and "station.floor_vs_crew" not in f:      # no job start points yet at the block stage: the program's crew
        f["station.floor_vs_crew"] = G.floor_resid(len(sm.station_tiles()), int(mc.group(1)))
    checks = G.band_checks(f, "blocks")
    if BOTTOM_UP:
        import net as NT_
        fits = NT_.strip_fits(m)
        if fits is not None:
            checks.append(dict(kind="hard", name="cargo dock strip", ok=bool(fits), value=int(bool(fits)),
                               dist=0.0 if fits else BLOCK_HEAVY["cargo dock strip"] - 1.0,
                               detail="Box's supply dock strip fits on the cargo bay" if fits else
                               "no hull wall of the cargo bay takes the supply dock strip (the shuttle's 12 x 7 rect)"))
    return checks, f


def _nfail(fails):
    return sum(BLOCK_HEAVY.get(c["name"], 1) for c in fails)


def nudge(params, checks, prog=None):
    """Move the numbers that failed toward their band: one rule per check, from what each number depends on. Every
    department's quota is also scaled toward its program share (floor ratios differ by block shape)."""
    q = dict(params, radial_shift=dict(params.get("radial_shift", {})), qmul=dict(params.get("qmul", {})))
    band = G.bands()[0]
    # one outpost distance moves every radial place at once: by the mean signed miss of all departments' places
    devs = []
    for c in checks:
        if c["name"].startswith("radial.") and c["name"] != "radial.hall":
            lo, hi = band[c["name"]][0], band[c["name"]][1]
            devs.append((c["value"] - 0.5 * (lo + hi)) / max(0.05, 0.5 * (hi - lo)))
    if devs and any(not c["ok"] for c in checks if c["name"].startswith("radial.")):
        mdev = sum(devs) / len(devs)
        q["outpost"] = max(1.0, min(2.2, q["outpost"] * (1.0 + 0.2 * mdev)))
    if prog:
        for c in checks:
            if c["name"].startswith("share.") and c["value"]:
                d = c["name"][6:]
                if d in BL.RING or d in ("command", "maint"):
                    want = prog["budgets"][d] / float(prog["floor"])
                    q["qmul"][d] = max(0.5, min(2.0, q["qmul"].get(d, 1.0) * (want / c["value"]) ** 0.8))
    for c in checks:
        if not c["ok"] and c["name"] == "open maint":
            # open fields of maint: 3-wide outer runs and big junk pockets make them (2026-12-05)
            rw = list(q.get("runw", BL.DEFAULT_PARAMS["runw"]))
            rw[1] = max(0.0, rw[1] - 0.1)
            q["runw"] = tuple(rw)
            q["pockets"] = max(0.2, q.get("pockets", 0.7) * 0.8)
    for c in checks:
        if c["ok"] or c["kind"] != "band":
            continue
        k, v = c["name"], c["value"]
        lo, hi = band[k][0], band[k][1]
        high = v > hi
        if k == "skel.fill":                            # the outpost sets the box: nearer when fill runs low
            q["outpost"] = max(1.0, min(2.2, q["outpost"] * (1.05 if high else 0.95)))
        elif k == "skel.aspect":                        # the test site squares the box with this margin (compose)
            q["aspect_margin"] = min(0.09, q.get("aspect_margin", 0.01) + 0.02)
        elif k in ("skel.spoke_reach", "skel.spoke_len", "skel.spine"):
            q["depth"] = max(0.6, min(1.8, q["depth"] * (1.1 if high else 0.92)))
            if k == "skel.spoke_reach":                 # the outpost widens the radius reach is measured by
                q["outpost"] = max(1.0, min(2.2, q["outpost"] * (1.06 if high else 0.96)))
        elif k in ("share.hall", "skel.hall_share"):
            q["depth"] = max(0.6, min(1.8, q["depth"] * (1.15 if high else 0.9)))
        elif k == "share.maint":
            pass                                         # qmul["maint"] above
        elif k in ("share.arrivals", "share.escape"):
            q["lobby"] = max(0.5, min(2.0, q["lobby"] * (0.8 if high else 1.25)))
        elif k == "station.floor_vs_crew":             # every block shallower and smaller: the station's size
            q["depth"] = max(0.6, min(1.8, q["depth"] * (0.9 if high else 1.1)))
            q["qmul"] = {d_: max(0.5, min(2.0, v_ * (0.9 if high else 1.1))) for d_, v_ in q["qmul"].items()}
        elif k.startswith("space.hall_w"):
            n = int(k[len("space.hall_w"):])
            if n in (3, 4, 5):
                ws = list(q.get("spoke_ws", BL.DEFAULT_PARAMS["spoke_ws"]))
                if high and n in ws and ws.count(n) >= 1 and n != 3:
                    ws[ws.index(n)] = 3
                elif not high and n not in ws:
                    ws[ws.index(3) if 3 in ws else 0] = n
                q["spoke_ws"] = tuple(ws)
                lw = list(q.get("lw", BL.DEFAULT_PARAMS["lw"]))
                if n in (3, 4):
                    lw[n - 3] *= 0.6 if high else 1.6
                    q["lw"] = tuple(lw)
            elif n in (1, 2):
                q["tails"] = max(0.0, min(3.0, q.get("tails", 1.0) * (0.7 if high else 1.5)))
            elif n >= 6:
                q["lobby"] = max(0.5, min(1.6, q.get("lobby", 1.0) * (0.85 if high else 1.15)))
        elif k.startswith("space.maint_w"):
            n = int(k[len("space.maint_w"):])
            rw = list(q.get("runw", BL.DEFAULT_PARAMS["runw"]))
            if n in (2, 3):
                rw[n - 2] = max(0.05, min(0.8, rw[n - 2] + (-0.1 if high else 0.1)))
                q["runw"] = tuple(rw)
            elif n >= 4:
                q["pockets"] = max(0.2, min(2.0, q.get("pockets", 0.7) * (0.8 if high else 1.2)))
        elif k in ("space.pocket_med", "space.pockets_per_1k", "space.maint_pocket"):
            if k == "space.pocket_med":
                q["pockets"] = max(0.2, min(2.0, q.get("pockets", 0.7) * (1.2 if high else 0.85)))
            else:
                q["pockets"] = max(0.2, min(2.0, q.get("pockets", 0.7) * (0.8 if high else 1.25)))
        elif k.startswith("radial."):
            d = k.split(".", 1)[1]
            if d in BL.RING:
                mid = 0.5 * (lo + hi)
                q["radial_shift"][d] = q["radial_shift"].get(d, 0.0) + 0.7 * (mid - v)
            elif d in ("arrivals", "escape", "hall"):
                q["reach"] *= 0.92 if high else 1.08
    return q


def _score(checks):
    """Failures plus the total distance outside the bands (in band widths): continuous, so small steps count."""
    fails = [c for c in checks if not c["ok"]]
    return len(fails) + sum(min(3.0, c.get("dist", 0.0)) for c in fails)


def repair(best, prog, P, radial, room, rband, name, log, quiet, evals=80):
    """Local search on the best block plan (plan D7). It keeps the layout draw, makes one seeded random move at a
    time and keeps it when the score (_score) drops. Moves: swap two departments' slots; give the lobbies (and
    the AI) other spokes; scale a department's quota 0.85x / 1.15x; move the outpost 5% out or in; deeper or
    shallower spoke blocks; more or less maint."""
    import random as _r
    m, L, fails, checks, f, sub = best
    rnd = _r.Random("repair|%s" % name)
    params = dict(L.q, qmul=dict(L.q.get("qmul", {})))
    cur = (dict(L.cmap), {k: list(v) for k, v in L.smap.items()}, list(L.lob), L.ai_at)
    cur_sc = _score(checks)

    def where(asg):
        cmap, smap, lob, ai = asg
        out = {d: ("c", k) for k, d in cmap.items() if d}
        for key, ds in smap.items():
            for j, d in enumerate(ds):
                out[d] = ("s", key, j)
        return out

    def swapped(asg, a, b):
        cmap, smap, lob, ai = asg
        cmap = dict(cmap)
        smap = {k: list(v) for k, v in smap.items()}
        w = where((cmap, smap, lob, ai))
        for x, y in ((a, b), (b, a)):
            pos = w[x]
            if pos[0] == "c":
                cmap[pos[1]] = y
            else:
                smap[pos[1]][pos[2]] = y
        return (cmap, smap, list(lob), ai)
    nsp = len(L.spoke_list)
    since = 0
    for it in range(evals):
        if cur_sc == 0 or since >= STALL:
            break
        since += 1
        bad = [c["name"] for c in checks if not c["ok"]]
        q = dict(params, qmul=dict(params["qmul"]))
        asg = cur
        w = where(cur)
        spoke_depts = [d for d, pos in w.items() if pos[0] == "s"]
        corner_depts = [d for d, pos in w.items() if pos[0] == "c"]
        focus = [n.split(".", 1)[1] for n in bad if n.startswith(("radial.", "share."))]
        focus = [d for d in focus if d in w] or list(w)
        kind = rnd.choice(("swap", "swap", "qscale", "qscale", "outpost", "lob", "depth", "maint"))
        if kind == "swap":
            d = rnd.choice(focus)
            pool = corner_depts if d in corner_depts else spoke_depts
            others = [e for e in pool if e != d]
            if not others:
                continue
            asg = swapped(cur, d, rnd.choice(others))
        elif kind == "qscale":
            d = rnd.choice(focus)
            q["qmul"][d] = max(0.4, min(2.5, q["qmul"].get(d, 1.0) * rnd.choice((0.85, 0.92, 1.08, 1.15))))
        elif kind == "outpost":
            q["outpost"] = max(1.0, min(2.4, q.get("outpost", 1.3) * rnd.choice((0.95, 1.05))))
        elif kind == "lob":
            i, j = rnd.sample(range(nsp), 2)
            ai = cur[3]
            if ai in (i, j):
                ai = next((k for k in range(nsp) if k not in (i, j)), None)
            asg = (cur[0], cur[1], [i, j], ai)
        elif kind == "depth":
            q["depth"] = max(0.6, min(1.8, q.get("depth", 1.0) * rnd.choice((0.9, 1.1))))
        else:
            q["qmul"]["maint"] = max(0.5, min(2.5, q["qmul"].get("maint", 1.0) * rnd.choice((0.9, 1.1))))
        m2, L2 = _layout(prog, q, sub, P, radial, room, rband, force=asg)
        ch2, f2 = measure(m2, name)
        sc2 = _score(ch2)
        log.append(dict(sub=sub, try_="repair", fails=[c["name"] for c in ch2 if not c["ok"]], params={}))
        if sc2 < cur_sc - 1e-9:
            since = 0
            cur_sc, params, checks = sc2, q, ch2
            cur = (dict(L2.cmap), {k: list(v) for k, v in L2.smap.items()}, list(L2.lob), L2.ai_at)
            best = (m2, L2, [c for c in ch2 if not c["ok"]], ch2, f2, sub)
            if not quiet:
                print("  %s repair %d %s: score %.2f, %d fails" % (name, it, kind, sc2, len(best[2])))
    return best


def search(prog, params, tries, name, P, radial, room, rband, log, quiet):
    """S1 + S2: tries layouts (the draws change every NUDGES tries, nudged numbers between), keeps the plan with the
    fewest block-stage failures, then repairs it. Returns (best, params)."""
    if SOLVER:
        import solve_layout as SL
        n = int(os.environ.get("GEN_SOLVE_PLANS", "3"))
        return SL.search(prog, params, n, name, P, radial, room, rband, log, quiet,
                         start=sum(1 for e in log if str(e["try_"]).startswith("solver")))
    best = None
    for i in range(tries):
        sub = i // NUDGES
        if i % NUDGES == 0 and i:
            keep = ("qmul", "outpost", "depth", "sw", "lw", "tails", "pockets", "runw", "lobby", "spoke_ws")
            params = dict(BL.DEFAULT_PARAMS, **{k: params[k] for k in keep if k in params})
        m, L = _layout(prog, params, sub, P, radial, room, rband)
        checks, f = measure(m, name)
        fails = [c for c in checks if not c["ok"]]
        log.append(dict(sub=sub, try_=i, fails=[c["name"] for c in fails], params={k: v for k, v in params.items()
                                                                            if k != "radial_shift"}))
        if not quiet:
            print("  %s try %2d (layout %d): %d fails %s" % (name, i, sub, len(fails), ", ".join(
                "%s=%s" % (c["name"], G.CC.fmt(c["value"])) for c in fails[:6])))
        if best is None or _nfail(fails) < _nfail(best[2]):
            best = (m, L, fails, checks, f, sub)
        if not fails:
            break
        params = nudge(params, checks, prog)
    if best[2]:
        best = repair(best, prog, P, radial, room, rband, name, log, quiet, evals=int(os.environ.get("GEN_REPAIR", 80)))
    return best, dict(best[1].q)


ROOM_ROUNDS = int(os.environ.get("GEN_ROUNDS", "4"))


REUSE_ROUNDS = int(os.environ.get("GEN_REUSE_ROUNDS", "2"))   # room rounds when the block plan is reused (1: the
# kept plan's room stage once, a ~4-minute check of a room-stage change)
# a station without these doesn't run: a round missing one loses to any round that has it (two rounds tied on 17
# failures kept the one with no engine, 2026-11-25)
ESSENTIAL = ("engine placed", "docks", "grid reach", "atmos works", "walkable rooms", "solar arrays", "floor reached",
             "function: rooms", "function: doors", "function: big machines", "function: public rooms",
             "function: wall joins", "function: wall mounts", "function: one grid", "function: docks on the map",
             "function: work kit", "function: turret panels",
             "function: map vars", "function: emitters aimed", "function: density as coded")


def _weight(fails):
    return sum(10 if c["name"] in ESSENTIAL else 1 for c in fails)


def _fn_count(m):
    """FN_KIT3: the department checks' problems on a built round (gen/learn/fn_*.check: brig cells, toxins' burn
    chamber, the HoP's desk on the hall, ...), the same count complaints.py gives."""
    import contextlib
    import io
    n = 0
    for nm in ("fn_security_command", "fn_service", "fn_medical", "fn_science_cargo", "fn_engineering"):
        mod = __import__(nm)
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                n += len(mod.check(m))
        except Exception as e:  # a check that breaks must not cost a 15-minute build; it shows in the log
            print("  fn count: %s.check failed: %r" % (nm, e))
    return n


def _save_layout(name, params, sub, asg, salt=None):
    """The block plan a seed's search settled on (params, sub-seed, the slot assignment, the room salt), for GEN_REUSE=1
    rebuilds: a change to the room stage is then judged on the same station in minutes, not after a 20-minute search.
    Written for each new search and again at the end for the round the build kept: crew 80 n17 kept round 1, and the
    saved plan was round 3's, so a GEN_REUSE rebuild judged another station than the one booted."""
    cmap, smap, lob, ai = asg
    d = dict(params=params, sub=sub, cmap=cmap, smap={"%s|%s" % k: v for k, v in smap.items()}, lob=lob, ai=ai,
             salt=salt)
    json.dump(d, open(os.path.join(OUT, name + ".layout.json"), "w"), default=str)


def _load_layout(name):
    p = os.path.join(OUT, name + ".layout.json")
    if not os.path.exists(p):
        return None
    d = json.load(open(p))
    smap = {}
    for k, v in d["smap"].items():
        a, b = k.split("|")
        smap[(int(a), int(b))] = v
    ai = tuple(d["ai"]) if isinstance(d["ai"], list) else d["ai"]
    return d["params"], d["sub"], (d["cmap"], smap, d["lob"], ai), d.get("salt")


# medical before the alarms and networks (its cryo bay and moved morgue want their fixtures and power); the rest
# after mend, as their agents tested them on finished maps (trim took the engine vestibule's closets, doordb renamed
# the new doors); science last (the air pass put a supply vent in xenobiology's kill room)
FN_EARLY = ("fn_medical",)
FN_LATE = ("fn_security_command", "fn_service", "fn_engineering", "fn_science_cargo")


def _fn_passes(m, seed, log, names):
    """The department function passes (gen/learn/fn_<dept>.py fix(m, seed, log)); one that fails is logged with
    its traceback and the build goes on (a half-run pass leaves what it did)."""
    import importlib
    import traceback
    sys.path.insert(0, os.path.join(HERE, "learn"))
    for nm in names:
        if not os.path.exists(os.path.join(HERE, "learn", nm + ".py")):
            continue
        try:
            n = importlib.import_module(nm).fix(m, seed, log)
            log("%s: %s changes" % (nm, n))
        except Exception:                      # noqa: BLE001
            log("%s FAILED: %s" % (nm, traceback.format_exc()[-800:].replace(chr(10), " | ")))


_SNAP = {}


def _trace(m, label, log):
    """After a pass of the full stage. GEN_TRACE_DOORS=1: the dead airlocks (gen/doorfix.py), to find the pass that
    makes them. GEN_SNAP=<dir>: the map as it stands, <dir>/<build>/r<round>/<NN>_<label>.dmm, for the layer viewer's
    pass timeline (tools/mapforge/layerview.py --snaps), which shows what each pass changed and what it broke."""
    if os.environ.get("GEN_TRACE_DOORS"):
        import doorfix
        d = doorfix.dead(m)
        log.append("trace %-14s dead doors %d %s" % (label, len(d), " ".join("%d,%d" % (x, y) for x, y, _ in d[:12])))
    if _SNAP.get("dir"):
        _SNAP["n"] += 1
        os.makedirs(_SNAP["dir"], exist_ok=True)
        dmm.write(m, os.path.join(_SNAP["dir"], "%02d_%s.dmm" % (_SNAP["n"], label)))


def build(seed, crew, shape="hub", tries=24, quiet=False, stage="blocks"):
    """stage blocks: S0-S2, gated on the block checks. stage rooms: then S3 (gen/rooms.py) and the gate's band,
    pair and M2 hard checks on the furnished map; a furnished map that fails sends its numbers back (nudge) for
    another block search, up to ROOM_ROUNDS rounds, keeping the build with the fewest failures."""
    name = SE.name(shape, crew, seed)
    prog = PR.program(seed, crew, shape)
    radial, room = targets()
    P = G.bands()[2]
    rband = {k.split(".", 1)[1]: (v[0], v[1]) for k, v in G.bands()[0].items() if k.startswith("radial.")}
    params = dict(BL.DEFAULT_PARAMS)
    log = []
    t0 = time.time()
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".dmm")
    rounds = ROOM_ROUNDS if stage in ("rooms", "full") else 1
    kept = None
    kept_w = None
    best = None
    if os.environ.get("GEN_SNAP"):
        import shutil
        shutil.rmtree(os.path.join(os.environ["GEN_SNAP"], name), ignore_errors=True)   # this build's frames only
    reuse = _load_layout(name) if os.environ.get("GEN_REUSE") else None
    salt = None
    if reuse is not None:
        params, sub, asg, salt = reuse
        rounds = min(rounds, REUSE_ROUNDS)
    kept_plan = None
    for rnd in range(rounds):
        if reuse is not None and rnd == 0:
            # the block plan this seed settled on before (GEN_REUSE=1): no search, the room stage again
            m, L = _layout(prog, params, sub, P, radial, room, rband, force=asg)
            if salt is not None:
                L.info["room_salt"] = salt
            best = (m, L, [], [], 0, sub)
            block_fail = False
        elif best is None or block_fail:
            best, params = search(prog, params, tries if rnd == 0 else max(8, tries // 3), name, P, radial, room,
                                  rband, log, quiet)
            m, L, fails, checks, f, sub = best
            asg = (dict(L.cmap), {k: list(v) for k, v in L.smap.items()}, list(L.lob), L.ai_at)
            _save_layout(name, params, sub, asg)
            if BOTTOM_UP and stage in ("rooms", "full"):
                import compose as CP_
                if CP_.MAPPER_LATE:
                    # the search sized the slots with floorplan's quick plans: the kept layout again, its
                    # departments drawn by gen/learn/mapper.py (GEN_DEPTS=mapper)
                    m, L = _layout(prog, params, sub, P, radial, room, rband, force=asg)
        else:
            # the block plan passed: rebuild it as it was and furnish again with another room seed
            m, L = _layout(prog, params, sub, P, radial, room, rband, force=asg)
            L.info["room_salt"] = rnd
        plan = (params, sub, asg, L.info.get("room_salt"))     # this round's plan, saved at the end if it is kept
        rooms_log = []
        if os.environ.get("GEN_SNAP"):
            _SNAP.update(dir=os.path.join(os.environ["GEN_SNAP"], name, "r%d" % rnd), n=0)
            _trace(m, "blocks", rooms_log)
        if stage in ("rooms", "full"):
            if BOTTOM_UP:
                import compose as CP
                CP.finish(L, m, log=rooms_log.append)
            else:
                import rooms as RM
                RM.furnish(L, m, log=rooms_log.append)
            _trace(m, "rooms", rooms_log)
            if stage == "full":
                import dress as DR
                import connect as CN
                import net as NT
                if NETWORKS:
                    NT.REPORT.clear()
                    NT.engine(m, L, rooms_log.append)
                    _trace(m, "engine", rooms_log)
                    NT.outside(m, L, rooms_log.append)
                    _trace(m, "outside", rooms_log)
                    import voids as VD
                    VD.fill(m, seed, rooms_log.append)         # walled-in space made vacant rooms
                _trace(m, "voids", rooms_log)
                keep = {}
                if getattr(L, "learned_tiles", None):
                    dx, dy = L.offset[0] - L.learned_off[0], L.offset[1] - L.learned_off[1]
                    keep = {(x + dx, y + dy): m.get(x + dx, y + dy).copy() for (x, y) in L.learned_tiles
                            if m.get(x + dx, y + dy) is not None}
                DR.dress(m, rooms_log.append)
                for p_, t_ in keep.items():
                    m.set(p_[0], p_[1], t_)
                if keep:
                    rooms_log.append("learned rooms: %d floor tiles kept as furnished through the dressing passes" % len(keep))
                if NETWORKS:
                    # after the restore: a learned room's missing kit (a kitchen's microwave) was added and then
                    # thrown away with the dressing passes' changes (2026-11-25)
                    import essentials as ES
                    ES.apply(m, rooms_log.append)
                _trace(m, "dress+es", rooms_log)
                CN.connect(m, rooms_log.append)
                _trace(m, "connect", rooms_log)
                if NETWORKS:
                    import walls as WLL
                    WLL.absorb_gaps(m, rooms_log.append)       # sealed 1-wide gaps taken into the rooms beside them
                    _trace(m, "absorb_gaps", rooms_log)
                    WLL.merge_doubles(m, rooms_log.append)     # one wall where two stood (gen/walls.py)
                    _trace(m, "merge_doubles", rooms_log)
                    sys.path.insert(0, os.path.join(HERE, "learn"))
                    import audit as AU
                    AU.seat_big(m, rooms_log.append)           # the gravity generator's 3x3 first, before doors come
                    _trace(m, "seat_big", rooms_log)
                    import doorcount as DCN
                    DCN.fix(m, rooms_log.append)               # each room's door count in its type's stock range
                    _trace(m, "doorcount", rooms_log)
                if NETWORKS:
                    import walkfix as WF
                    import doorfix as DF
                    DF.fix(m, rooms_log.append)                # no airlock into a wall or a blocked front
                    _trace(m, "doorfix", rooms_log)
                    NT.REPORT["cut_off"] = WF.fix(m, rooms_log.append)
                    WF.stub_doors(m, rooms_log.append)        # no 1-wide dead end over 5 tiles (stock longest)
                    _trace(m, "walkfix", rooms_log)
                    # walls that meet only at a corner joined (medbay's wall to surgery stepped a row, f21)
                    WLL.join_corners(m, rooms_log.append)
                    _trace(m, "join_corners", rooms_log)
                    # every area that takes power has its APC before the grid is laid (crew 100 seed 7's starboard
                    # maint had lost its own by here: nine maint doors without power, 2026-11-26)
                    sys.path.insert(0, os.path.join(HERE, "learn"))
                    import settle as STL
                    STL.settle(m, rooms_log.append)            # pieces where the stock maps put them (placestudy)
                    _trace(m, "settle", rooms_log)
                    import density as DNS
                    DNS.fix(m, rooms_log.append)               # each room's free floor in its type's stock band
                    _trace(m, "density", rooms_log)
                    import airy as AIRY
                    AIRY.fix(m, rooms_log.append)              # no 1-tile squeezes where stock rooms keep walkways open
                    _trace(m, "airy", rooms_log)
                    AU.pair_up(m, rooms_log.append)            # the experimentor's console within its 3 tiles
                    import desks as DSK
                    DSK.fix(m, seed, rooms_log.append)         # counters: kitchen hatch, chemistry/R&D/cargo desks (f21: 7)
                    _trace(m, "desks", rooms_log)
                    # each department's functional patterns from the stock maps (tools/mapforge/studies/dept_specs/:
                    # cells with timers, Brig Control's desk, the serving hatch, the produce fridge, an operating room,
                    # the cryo bay, ...), before the alarms and the networks
                    _fn_passes(m, seed, rooms_log.append, FN_EARLY)
                    _trace(m, "fn_early", rooms_log)
                    if os.environ.get("FN_KIT2", "0") != "0":
                        # toxins' burn chamber (Box's block on the mixing lab's hull), before the APC sweep and the
                        # networks as its docstring asks: no build called it, and no generated station had a chamber
                        # (fncheck T1, 2026-12-06)
                        import fn_science_cargo as FSC
                        FSC.place_burn_chamber(m, rooms_log.append)
                        # Atmospherics' disposal bin before the pipes are laid (fn_engineering only counts it)
                        import fn_engineering as FEN
                        FEN.place_atmos_bin(m, rooms_log.append)
                    NT.dedupe_apcs(m, rooms_log.append)       # one an area (the security corridor had two)
                    n_apc = 0
                    for a_ in sorted({t.apath for t in m.tiles.values() if t.apath and not t.apath.startswith(
                            ("/area/space", "/area/solar", "/area/engine/supermatter", "/area/science/test_area",
                             "/area/shuttle"))}):
                        n_apc += NT.ensure_apc(m, a_, lambda s_: None)
                    rooms_log.append("apc: %d areas without one given one before the grid" % n_apc)
                    import fixtures as FXT
                    FXT.fix(m, seed, rooms_log.append)         # fire/air alarms, switches, extinguishers at stock rates
                    # (after the APCs: hung first, they took a small store's only free wall face and its door had no
                    # power, f17)
                    _trace(m, "apcs+fixtures", rooms_log)
                    NT.networks(m, rooms_log.append)
                    _trace(m, "networks", rooms_log)
                    WLL.seal_hull(m, rooms_log.append)        # no station floor left open to space
                    WLL.fill_slivers(m, rooms_log.append)     # no 1-wide pocket of space sealed between two walls
                    WLL.hull_corners(m, rooms_log.append)     # no hull corner left open (walls meeting diagonally)
                    _trace(m, "seal_hull", rooms_log)
                    DF.fix(m, rooms_log.append)                # again: the seal can wall in a door that opened on space
                    _trace(m, "doorfix2", rooms_log)
                    sys.path.insert(0, os.path.join(HERE, "learn"))
                    if os.environ.get("FN_KIT2", "0") != "0":
                        import audit as AU
                        AU.door_owner(m, rooms_log.append)     # a door between two rooms in one of them, not the hall's
                    import doordb as DD
                    DD.style(m, seed, rooms_log.append)        # learned airlock types, access and names
                    # the doors styled by now: the late passes' new ones are styled at the end (the late walk fix left
                    # a plain door with no access into the captain's office, crew 120 seed 4 n8, 2026-12-05)
                    locks0 = {k for k, t_ in m.tiles.items() if t_.has("/obj/machinery/door/airlock")}
                    DF.door_areas(m, rooms_log.append)        # no airlock in space's unpowered area
                    _trace(m, "door_style", rooms_log)
                    import audit as AU
                    lt_ = set()
                    if getattr(L, "learned_tiles", None):
                        dx_, dy_ = L.offset[0] - L.learned_off[0], L.offset[1] - L.learned_off[1]
                        lt_ = {(x + dx_, y + dy_) for (x, y) in L.learned_tiles}
                    AU.trim(m, lt_, rooms_log.append)          # no more lockers than a human map's room type has
                    _trace(m, "trim", rooms_log)
                    AU.mend(m, rooms_log.append)               # consoles off walls, machines where one can stand
                    AU.seat_big(m, rooms_log.append)           # last: the mend moved a table into the 3x3 (f17)
                    _trace(m, "mend", rooms_log)
                    # after the networks: xenobiology's kill room loses the supply vent the air pass gave it
                    _fn_passes(m, seed, rooms_log.append, FN_LATE)
                    _trace(m, "fn_late", rooms_log)
                    if os.environ.get("FN_KIT2", "0") != "0":
                        # medbay's door names once more: the door restyle after fn_medical named the cryo room's
                        # doors "Medbay Storage" again (t6 crew 80 seed 1, 3 doors, 2026-12-06)
                        import fn_medical as FMD
                        FMD.fix_names(m, FMD.Dept(m), rooms_log.append)
                    WLL.join_corners(m, rooms_log.append)      # the late passes' walls joined too
                    WLL.clear_stray_glass(m, rooms_log.append)  # panes left of wall lines that went (to space)
                    _trace(m, "join_corners2", rooms_log)
                    import tidy as TDY
                    if TIDY:
                        TDY.fire(m, rooms_log.append)          # no firelocks or fire alarms in maint (the user's rmd edits)
                    import fixtures as FXT
                    FXT.fire_alarms(m, seed, rooms_log.append)  # tg's firedoor_regions: an alarm where firedoors close
                    _trace(m, "fire_alarms", rooms_log)
                    import mounts as MNT
                    MNT.fix(m, rooms_log.append)               # APCs, alarms, lights, signs on a wall that's there
                    _trace(m, "mounts", rooms_log)
                    import doordb as DDB
                    n_ = DDB.open_jobs(m, rooms_log.append)    # the late passes' areas: each piece reached by its jobs
                    rooms_log.append("doors: %d more doors opened for a department's own jobs after the late passes" % n_)
                    _trace(m, "open_jobs", rooms_log)
                    MNT.bot_decals(m, rooms_log.append)
                    WLL.hull_corners(m, rooms_log.append)
                    # again: the passes after the first walk fix stand closets, tables and machines in door fronts and
                    # gaps (2026-12-05: 44-128 floor tiles unreached on the four night builds, surgery's 29 behind crates)
                    WF.fix(m, rooms_log.append, late=True)
                    AU.seat_big(m, rooms_log.append)           # a late pass may stand a piece on the 3x3 (f30)
                    AU.mech_links(m, rooms_log.append)        # consoles 2 tiles in line from their port (boot f3)
                    AU.recycler_first(m, rooms_log.append)    # the slime consoles' recycler loads first (boot n5)
                    AU.coldroom_door(m, rooms_log.append)     # the cold room opens into the kitchen (shift n9: 193 K)
                    AU.coldroom_air(m, rooms_log.append)      # its cold air no colder than the kitchen takes (shift n11)
                    AU.coldroom_alarm(m, rooms_log.append)    # no fire alarm by its door (crew 100 n20: 254 K)
                    AU.alarm_types(m, rooms_log.append)       # stock air alarm types for odd-air rooms (shift n11)
                    AU.space_pockets(m, rooms_log.append)     # no space shut in a room (the MiniSat storage nook, n11)
                    AU.cycle_docks(m, rooms_log.append)       # dock airlocks in cycling pairs (arrivals vented, n11)
                    AU.sign_twins(m, rooms_log.append)        # no sign beside its twin (stock: none; n14: 1-4 a map)
                    import essentials as ES_
                    ES_.apply(m, rooms_log.append, work_only=True)  # each room's work piece again (n14: no R&D server,
                    # no HoP locker after the late passes)
                    import compose as CP_
                    WLL.hollow_mass(m, rooms_log.append)       # solid wall filler made closets (n8: 22 and 17)
                    CP_.reach_doors(m, rooms_log.append, maint_only=True)   # no room maint-only unless stock's
                    # (crew 40 n7: a garden behind the janitor's closet)
                    # and any airlock still bare (no name, no access): the first styling skips a door whose sides
                    # weren't floor then (crew 100 n10: a plain airlock from the central hall into the Captain's Quarters)
                    new_ = {(k[0], k[1]) for k, t_ in m.tiles.items()
                            if t_.has("/obj/machinery/door/airlock") and (k not in locks0 or any(
                                o.path.startswith("/obj/machinery/door/airlock") and not o.vars for o in t_.objs))}
                    if new_:
                        DD.style(m, seed, rooms_log.append, only=new_)    # every late door: type, access, name
                    import landmarks as LMK
                    _, lm_lacks = LMK.place(m, crew, seed, rooms_log.append)  # job starts, AI, event spawns (the
                    NT.REPORT["landmarks"] = LMK.missing(m)                    # room copier drops them, 2026-12-05)
                    import navbeacons as NBC
                    NBC.place(m, rooms_log.append)             # MULE stops, mulebot homes, the halls' patrol loop
                    AU.door_areas(m, rooms_log.append)         # a door between one room's floor is that room's (n26:
                    # 25-27 a build in the department's area: a slime in the pen door was "loose", shift night25 c40)
                    AU.turret_panels(m, rooms_log.append)      # one turret panel per turret area (the MiniSat's stock
                    # hallway panel: a boot runtime on crew 80 and 100 since n5; the uploads had none)
                    AU.fix_foreign_vars(m, rooms_log.append)   # later tg's vars off copied rooms (boot runtimes, c120)
                    AU.unweld_aimless(m, rooms_log.append)     # welded emitters aim at the engine only (n16: a fuel tank)
                    AU.strip_density_hints(m, rooms_log.append)   # alias.py's density hints never written out (n16)
                    AU.open_pockets(m, rooms_log.append)      # an aisle shut by one machine: lifted and set down again
                    # (crew 80 seed 1 mapper t2: 8 telecomms machines behind a processor, 2026-12-06)
                    if os.environ.get("FN_KIT2", "0") != "0":
                        AU.door_owner(m, rooms_log.append)     # again for the late passes' doors
                        AU.door_pockets(m, rooms_log.append)  # no door onto a tile or two fenced off by furniture
                    WLL.door_flanks(m, rooms_log.append)      # FN_KIT3: an airlock with open floor on all four sides
                    # gets walls beside it, or goes if it parts nothing (t7 crew 80: 3 such, stock maps 0, 2026-12-06)
                    AU.show_atmos_pipes(m, rooms_log.append)  # FN_KIT3: supply and scrubbers shown in Atmospherics
                    AU.reach_pieces(m, rooms_log.append)      # pieces a hand reaches, after the late passes (n17)
                    if os.environ.get("FN_KIT2", "0") != "0":
                        # corners once more: space_pockets made a 2-tile nook floor after join_corners2 and left two
                        # walls touching only at a corner, a must fail that cost the best round (t6 crew 80 seed 1
                        # round 0, 2026-12-06)
                        WLL.join_corners(m, rooms_log.append)
                    if TIDY:
                        TDY.apply(m, rooms_log.append)         # the user's hand-fix rules (gen/tidy.py, 2026-12-07)
                    MNT.fix(m, rooms_log.append)               # wall mounts once more, an APC by its dir as the game does
                    _trace(m, "final", rooms_log)
                    fr_ = FXT.fire_regions(m)
                    NT.REPORT["fire_regions"] = (len(fr_), sum(1 for r_ in fr_ if not r_[2]))
                    au_ = AU.audit(m)
                    rooms_log.append("audit: %s" % AU.summary(au_))
                    import placestudy as PSY
                    rooms_log.append("placement: %s" % PSY.summary(PSY.check(m)))
                    L.info["function"] = AU.function_checks(au_)
            if not quiet:
                for ln in rooms_log:
                    print("  " + ln)
            dmm.write(m, path)
            parse._CACHE.pop((path, 1), None)
            checks = G.run(path, "full", quiet=True)
            if stage == "full":
                checks = [c for c in checks if c["kind"] in ("band", "pair", "hard", "ruled")
                          and c["name"] not in M3_PENDING]
                if NETWORKS:
                    import net as NT
                    checks += NT.net_checks()
                    # what the function audit says a station can't do without (gen/audit.py function_checks): a round
                    # that lost the AI core, telecomms or virology to a tighter layout passed with 4 shape fails and
                    # was kept over ones that had them (crew 100 seed 7 f11, 2026-11-26)
                    checks += L.info.get("function", [])
            else:
                checks = [c for c in checks if c["kind"] in ("band", "pair") or c["name"] in M2_HARD]
            fails = [c for c in checks if not c["ok"]]
            log.append(dict(sub=sub, try_="rooms %d" % rnd, fails=[c["name"] for c in fails], params={}))
            if not quiet:
                print("  %s rooms round %d: %d fails %s" % (name, rnd, len(fails), ", ".join(c["name"] for c in fails)))
        block_fail = any(c["name"].startswith(G.BLOCK_PREFIX) or c["kind"] == "pair" for c in fails)
        w_ = _weight(fails)
        if stage == "full" and os.environ.get("FN_KIT3", "0") != "0":
            # FN_KIT3: the department checks weigh in at a tenth of a gate fail each, so of two rounds with the same
            # gate fails the one whose rooms do their jobs is kept (t7 crew 120 kept round 0, no burn chamber in
            # toxins, over round 2, which had one but 9 gate fails to 3: this weight keeps that pick, 2026-12-06)
            nfn_ = _fn_count(m)
            w_ += 0.1 * nfn_
            if not quiet:
                print("  %s rooms round %d: %d department problems, weight %.1f" % (name, rnd, nfn_, w_))
        if kept is None or w_ < kept_w:
            kept = (m, L, fails, checks, sub, rooms_log)
            kept_w = w_
            kept_plan = plan
            if os.environ.get("GEN_SNAP"):
                os.makedirs(os.path.join(os.environ["GEN_SNAP"], name), exist_ok=True)
                with open(os.path.join(os.environ["GEN_SNAP"], name, "kept.txt"), "w") as f_:
                    f_.write("r%d\n" % rnd)
        if not fails:
            break
        params = nudge(params, checks, prog)
    _SNAP.clear()
    if kept_plan is not None:
        _save_layout(name, *kept_plan)
    m, L, fails, checks, sub, rooms_log = kept
    dmm.write(m, path)
    rep = dict(name=name, program=dict(prog, budgets={k: round(v) for k, v in prog["budgets"].items()}),
               kept_try=sub, tries=log, info=L.info, seconds=round(time.time() - t0, 1), rooms=rooms_log,
               checks=[dict(name=c["name"], ok=c["ok"], value=c["value"], detail=c["detail"]) for c in checks])
    json.dump(rep, open(os.path.join(OUT, name + ".json"), "w"), indent=1, default=str)
    pic = picture(m, L, os.path.join(PIC, name + ".png"), "%s  floor %d  %s" % (
        name, prog["floor"], "PASS" if not fails else "%d FAIL" % len(fails)))
    return dict(name=name, path=path, fails=[c["name"] for c in fails], checks=len(checks), picture=pic,
                tries=len(log), seconds=rep["seconds"])


def picture(m, L, out, title, scale=3):
    from PIL import Image, ImageDraw
    W, H = m.maxx, m.maxy
    im = Image.new("RGB", (W, H), (8, 8, 12))
    px = im.load()
    ox, oy = L.offset
    for (x, y, z), t in m.tiles.items():
        c = (x - ox, y - oy)
        o = L.own.get(c)
        tp = t.tpath
        if t.objs:
            col = (240, 210, 60)
        elif tp.startswith("/turf/closed"):
            col = (40, 40, 46) if o is None else tuple(int(v * 0.35) for v in COL.get(o, (90, 90, 90)))
        elif o is not None:
            col = COL.get(o, (120, 120, 120))
        else:
            continue
        px[x - 1, H - y] = col
    im = im.resize((W * scale, H * scale), Image.NEAREST)
    d = ImageDraw.Draw(im)
    cent = {}
    for c, o in L.own.items():
        if o in BL.AREA or o == "command":
            cent.setdefault(o, []).append(c)
    for o, cs in cent.items():
        x = sum(c[0] for c in cs) / len(cs) + ox
        y = sum(c[1] for c in cs) / len(cs) + oy
        d.text(((x - 1) * scale - 12, (H - y) * scale - 5), o[:5], fill=(255, 255, 255))
    d.rectangle((0, 0, im.width, 14), fill=(0, 0, 0))
    d.text((4, 2), title, fill=(255, 255, 255))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    im.save(out)
    return out


def sheet(pics, out):
    from PIL import Image
    ims = [Image.open(p) for p in pics]
    cols = 5
    cw = max(i.width for i in ims)
    ch = max(i.height for i in ims)
    sc = min(1.0, 600.0 / cw)
    cw, ch = int(cw * sc), int(ch * sc)
    rows = (len(ims) + cols - 1) // cols
    s = Image.new("RGB", (cols * cw, rows * ch), (0, 0, 0))
    for i, im in enumerate(ims):
        im = im.resize((int(im.width * sc), int(im.height * sc)), Image.LANCZOS)
        s.paste(im, ((i % cols) * cw, (i // cols) * ch))
    s.save(out)
    return out


def auto_jobs(most=8, keep=4):
    """Workers for a batch: the cores idle right now (Windows' CPU load over a second), keeping `keep` cores for the
    other sessions on this PC, at most `most`, at least 1."""
    import subprocess
    n = os.cpu_count() or 4
    try:
        out = subprocess.run(["powershell", "-NoProfile", "-Command",
                              "(Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average)"
                              ".Average"], capture_output=True, text=True, timeout=30).stdout.strip()
        load = float(out) / 100.0
    except Exception:            # noqa: BLE001
        load = 0.5
    idle = int(n * (1.0 - load))
    j = max(1, min(most, idle - keep))
    print("jobs: %d (%d cores, load %.0f%%)" % (j, n, 100 * load), flush=True)
    return j


def _job(args):
    """One build in a worker (a batch's workers keep their loaded maps between seeds)."""
    (shape, crew, seed), tries, quiet, stage = args
    share_wait("gen-" + SE.name(shape, crew, seed))
    r = build(seed, crew, shape, tries, quiet, stage)
    r["_job"] = (shape, crew, seed)
    print("  done %s: %s" % (r["name"], "PASS" if not r["fails"] else "%d fails" % len(r["fails"])), flush=True)
    return r


def share_wait(what):
    """Before each build of a batch: tools/gpu_share.py wait, so a Last Light timed run (which needs a quiet CPU
    and GPU) goes first; this session's batches are untimed."""
    import subprocess
    subprocess.call([sys.executable, os.path.join(parse.ROOT, "tools", "gpu_share.py"), "wait", what],
                    stdout=subprocess.DEVNULL)


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--crew", type=int, default=80)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--shape", default="hub")
    ap.add_argument("--tries", type=int, default=24)
    ap.add_argument("--set", action="store_true")
    ap.add_argument("--sheet", action="store_true")
    ap.add_argument("--quiet", action="store_true")
    ap.add_argument("--stage", default="blocks", choices=("blocks", "rooms", "full"))
    ap.add_argument("--jobs", default="1", help="builds at once (worker processes), or auto: the idle cores")
    a = ap.parse_args(argv)
    jobs = SE.regression_set() if a.set else [(a.shape, a.crew, a.seed)]
    res = []
    a.jobs = auto_jobs() if a.jobs == "auto" else int(a.jobs)
    if a.jobs > 1 and len(jobs) > 1:
        import multiprocessing as mp
        with mp.get_context("spawn").Pool(a.jobs) as pool:
            it = pool.imap_unordered(_job, [(j, a.tries, a.quiet, a.stage) for j in jobs])
            out = list(it)
        out.sort(key=lambda r: jobs.index(r["_job"]))
    else:
        out = [_job((j, a.tries, a.quiet, a.stage)) for j in jobs]
    for r in out:
        res.append(r)
        print("%s: %s (%d checks, %d tries, %.0f s)%s" % (
            r["name"], "PASS" if not r["fails"] else "FAIL", r["checks"], r["tries"], r["seconds"],
            "" if not r["fails"] else " " + ", ".join(r["fails"])), flush=True)
    n = sum(1 for r in res if not r["fails"])
    print("passed %d of %d" % (n, len(res)))
    if a.sheet:
        print("sheet", sheet([r["picture"] for r in res], os.path.join(PIC, "sheet.png")))
    return 0 if n == len(res) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
