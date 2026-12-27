"""How the stock maps hang pieces on walls, learned per type: for each path that stands beside a wall with a pixel
offset toward it (sinks, mirrors, urinals, shower heads, wall closets...), the wall sides it hangs on and the dir and
pixel offset it takes on each. The user 2026-12-07: the agent's bathroom "regressed because mirrors are meant to be on
walls, the sink and the mirrors just float", "objects like that need rules and I'd check patterns similarly".

    python tools/mapforge/gen/learn/wallhang.py            build data/mapforge/learn/wallhang.json, print the table
    import wallhang; wallhang.table() -> {path: {"sides": {side: [dir, px, py, n]}, "hung": share, "n": count}}
    wallhang.place(m, p, atom) -> the side it took, or None (sets dir and pixel offset; None when no wall it can use)
    wallhang.floating(m) -> [(x, y, path)]   hung pieces whose wall side has no wall or window

A type counts as wall-hung when 70%+ of its stock copies have a pixel offset of 6+ toward a wall or window; showers and
toilets (BACKED) when 70%+ have a wall or window behind them, dir facing away from it.
"""
import json
import os
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import dmm  # noqa: E402
import rulecheck as RC  # noqa: E402

OUT = os.path.join(RC.ROOT, "data", "mapforge", "learn", "wallhang.json")
V = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}
OPP = {1: 2, 2: 1, 4: 8, 8: 4}
# placed by the generator's own passes with their own rules (gen/mounts.py, fixtures.py): not the furnisher's business
SKIP = ("/obj/machinery/power/apc", "/obj/machinery/airalarm", "/obj/machinery/firealarm", "/obj/machinery/light",
        "/obj/machinery/camera", "/obj/machinery/light_switch", "/obj/structure/sign", "/obj/machinery/status_display",
        "/obj/machinery/door", "/obj/structure/window", "/obj/structure/grille", "/obj/effect", "/obj/machinery/atmospherics",
        "/obj/structure/cable", "/obj/structure/disposalpipe", "/obj/machinery/navbeacon", "/obj/item/radio/intercom",
        "/obj/machinery/newscaster", "/obj/structure/extinguisher_cabinet", "/obj/machinery/requests_console")
# stand on the floor with their back to a wall, facing out (dir), some with a small offset toward it: stock Meta,
# Delta, Hippie showers 59 of 69 and toilets 28 of 28 backed by a wall or window
BACKED = ("/obj/machinery/shower", "/obj/structure/toilet")
_TABLE = None


def holds(t):
    return t is not None and (RC.wall(t) or RC.glass(t))


def offset_side(o):
    px, py = o.num("pixel_x"), o.num("pixel_y")
    if max(abs(px), abs(py)) < 6:
        return None
    if abs(px) >= abs(py):
        return 4 if px > 0 else 8
    return 1 if py > 0 else 2


def base(path):
    return path.split("{")[0]


def build():
    seen = defaultdict(lambda: {"n": 0, "hung": 0, "backed": 0, "sides": defaultdict(Counter)})
    for k, rel in RC.STOCK.items():
        m = dmm.read(os.path.join(RC.ROOT, rel))
        for (x, y, z), t in m.tiles.items():
            if z != 1 or not RC.floor(t):
                continue
            for o in t.objs:
                if not o.path.startswith(("/obj/structure", "/obj/machinery")) or o.path.startswith(SKIP):
                    continue
                p = base(o.path)
                s = seen[p]
                s["n"] += 1
                d = o.num("dir", 2) or 2
                side = OPP.get(d) if p.startswith(BACKED) else offset_side(o)
                if side and holds(m.get(x + V[side][0], y + V[side][1])):
                    s["hung"] += 1
                    s["sides"][side][(d, o.num("pixel_x"), o.num("pixel_y"))] += 1
                elif side is None and d in OPP and holds(m.get(x + V[OPP[d]][0], y + V[OPP[d]][1])):
                    s["backed"] += 1
                    s["sides"][-OPP[d]][(d, 0, 0)] += 1
    table = {}
    for p, s in seen.items():
        if s["n"] < 3:
            continue
        if s["hung"] >= 0.7 * s["n"]:
            sides = {sd: list(c.most_common(1)[0][0]) + [sum(c.values())] for sd, c in s["sides"].items() if sd > 0}
        else:
            continue
        table[p] = {"sides": {str(k): v for k, v in sides.items()}, "hung": round((s["hung"] + s["backed"]) / s["n"], 2),
                    "n": s["n"]}
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    json.dump(table, open(OUT, "w"), indent=1, sort_keys=True)
    return table


def table():
    global _TABLE
    if _TABLE is None:
        _TABLE = json.load(open(OUT)) if os.path.exists(OUT) else build()
    return _TABLE


# a subtype not in the table takes its parent's rule only in these families (a portable flasher is no wall flasher)
FAMILY = ("/obj/structure/sink", "/obj/structure/mirror", "/obj/structure/urinal", "/obj/machinery/shower",
          "/obj/structure/toilet", "/obj/machinery/button/door", "/obj/structure/noticeboard")


def rule(path):
    """The learned entry for path, or for its parent in FAMILY."""
    T = table()
    p = base(path)
    if p in T:
        return T[p]
    for f in FAMILY:
        if p.startswith(f + "/") and f in T:
            return T[f]
    return None


def place(m, p, o, want=None):
    """Hang atom o (already on tile p, or about to be) on a wall side of p the stock maps use for its type: want first
    if given and allowed, else the side most stock copies take. Sets dir and pixel offset. The side, or None."""
    r = rule(o.path)
    if not r:
        return 0
    opts = sorted(((int(k), v) for k, v in r["sides"].items()), key=lambda kv: -kv[1][3])
    if want:
        opts.sort(key=lambda kv: kv[0] != want)
    for side, (d, px, py, _) in opts:
        w = m.get(p[0] + V[side][0], p[1] + V[side][1])
        if holds(w):
            o.vars = [(k, v) for k, v in o.vars if k not in ("dir", "pixel_x", "pixel_y")]
            if d != 2:
                o.vars.append(("dir", str(d)))
            if px:
                o.vars.append(("pixel_x", str(px)))
            if py:
                o.vars.append(("pixel_y", str(py)))
            return side
    return None


def hang_side(o):
    """The wall side a placed piece hangs on: its offset's, or (shower) behind its dir."""
    if o.path.startswith(BACKED):
        return OPP.get(o.num("dir", 2) or 2)
    return offset_side(o)


def floating(m, z=1):
    out = []
    for (x, y, zz), t in m.tiles.items():
        if zz != z or not RC.floor(t):
            continue
        for o in t.objs:
            if not o.path.startswith(("/obj/structure", "/obj/machinery")) or not rule(o.path):
                continue
            if o.path.startswith(("/obj/machinery/button", "/obj/machinery/keycard_auth", "/obj/machinery/flasher"))                     and t.has("/obj/structure/table"):
                continue    # a button on a desk (stock Meta 22 door buttons)
            s = hang_side(o)
            if s is None or not holds(m.get(x + V[s][0], y + V[s][1])):
                out.append((x, y, base(o.path)))
    return out


if __name__ == "__main__":
    T = build()
    for p, r in sorted(T.items()):
        print("%-52s n %4d hung %.2f  %s" % (p, r["n"], r["hung"], " ".join("%s:%s" % (k, v[:3]) for k, v in sorted(r["sides"].items()))))
    print("%d wall-hung types -> %s" % (len(T), OUT))
