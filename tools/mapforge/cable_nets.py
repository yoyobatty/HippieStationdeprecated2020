"""The power grids of a .dmm as the game links them: which SMES feed which APCs, and where a grid is cut.

    python tools/mapforge/cable_nets.py <map.dmm> [--z 1] [--show N]

The game's smart cables (code/modules/power/cable.dm connect_wire) link every cable to the cables of the same layer on
the four tiles beside it, except that the cable under an SMES never links toward that SMES's own terminal tile, nor
the terminal's cable toward its SMES: a cable run that steps from an SMES's tile onto its terminal's is cut there. A
cable bridge on a tile joins all its cables, whatever their layer. A machine joins the net of the layer-2 cable on its
tile (any layer with a bridge); an APC through the terminal it makes on its own tile; an SMES outputs to the cable on
its tile and charges from the one under its terminal (the terminal beside it whose dir points back at it).

Prints each net with its cable count, the SMES that output into it, the SMES that charge from it, its APCs by area,
and SPLIT for each SMES whose tile and terminal tile, side by side, would have joined two nets that both hold APCs. The build's own "grid reach" check counts what the cable forest reached when it was laid; this reads
the finished map, after every later pass.

studies/power_nets.py (station_v6, 2026-11) is the older study script on the same rules: a map by name under
data/mapforge, machine counts per net, no function to import and no split check.

Found the crew 120 n11 split: 35 APCs of medical, science and the dorms on a net of one SMES (50 kW for 49 kW of
load, 2026-12-05).
"""
import argparse
import os
import sys
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from forge import dmm  # noqa: E402

N4 = {1: (0, 1), 2: (0, -1), 4: (1, 0), 8: (-1, 0)}
OPP = {1: 2, 2: 1, 4: 8, 8: 4}
CABLE = "/obj/structure/cable"
BRIDGE = "/obj/structure/cable_bridge"
SMES = "/obj/machinery/power/smes"
TERM = "/obj/machinery/power/terminal"
APC = "/obj/machinery/power/apc"


def layer(o):
    """The cable layer of a cable atom (1, 2 or 3; plain cable is 2)."""
    p = o.path
    return 1 if p.startswith(CABLE + "/layer1") else 3 if p.startswith(CABLE + "/layer3") else 2


def _dir(o, default=2):
    try:
        return int(o.get("dir", default))
    except (TypeError, ValueError):
        return default


def is_cable(o):
    return o.path == CABLE or o.path.startswith(CABLE + "/")


def nets(m, z=1):
    """({net id: {"cables": [(x, y, layer)], "smes_out": [(x, y)], "smes_in": [(x, y)], "apcs": [(x, y, area)]}},
    the cut pairs ((x, y), (x2, y2), layer) the SMES rule keeps apart, {tile, layer: net id})."""
    cab = {}                                     # (x, y, layer) -> True
    tiles = {}
    for (x, y, zz), t in m.tiles.items():
        if zz != z:
            continue
        tiles[(x, y)] = t
        for o in t.objs:
            if is_cable(o):
                cab[(x, y, layer(o))] = True
    # SMES -> its terminal tile
    smes_term = {}
    for p, t in tiles.items():
        if not t.has(SMES):
            continue
        for d, (dx, dy) in N4.items():
            q = (p[0] + dx, p[1] + dy)
            tq = tiles.get(q)
            if tq is None:
                continue
            if any(o.path.startswith(TERM) and _dir(o) == OPP[d] for o in tq.objs):
                smes_term[p] = q
                break
    term_of = {q: p for p, q in smes_term.items()}
    parent = {k: k for k in cab}

    def find(k):
        while parent[k] != k:
            parent[k] = parent[parent[k]]
            k = parent[k]
        return k

    def union(a, b):
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[ra] = rb

    cut = []
    for (x, y, ly) in cab:
        for d in (1, 4):                           # each pair once
            dx, dy = N4[d]
            q = (x + dx, y + dy, ly)
            if q not in cab:
                continue
            a, b = (x, y), (x + dx, y + dy)
            if smes_term.get(a) == b or smes_term.get(b) == a:
                cut.append((a, b, ly))
                continue
            union((x, y, ly), q)
    for p, t in tiles.items():
        if t.has(BRIDGE):
            here = [k for k in cab if k[:2] == p]
            for k in here[1:]:
                union(here[0], k)

    def net_at(p, any_layer=False):
        t = tiles.get(p)
        if t is None:
            return None
        if (p[0], p[1], 2) in cab:
            return find((p[0], p[1], 2))
        if any_layer or t.has(BRIDGE):
            for ly in (1, 3):
                if (p[0], p[1], ly) in cab:
                    return find((p[0], p[1], ly))
        return None

    out = defaultdict(lambda: {"cables": [], "smes_out": [], "smes_in": [], "apcs": []})
    for k in cab:
        out[find(k)]["cables"].append(k)
    for p, t in tiles.items():
        if t.has(SMES):
            n = net_at(p)
            if n is not None:
                out[n]["smes_out"].append(p)
            q = smes_term.get(p)
            if q is not None:
                n2 = net_at(q)
                if n2 is not None:
                    out[n2]["smes_in"].append(p)
        if t.has(APC):
            n = net_at(p)
            if n is not None:
                out[n]["apcs"].append((p[0], p[1], t.apath))
    return dict(out), cut, {k: find(k) for k in cab}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dmm")
    ap.add_argument("--z", type=int, default=1)
    ap.add_argument("--show", type=int, default=12, help="nets to list (biggest first)")
    a = ap.parse_args()
    m = dmm.read(a.dmm)
    out, cut, net_of = nets(m, a.z)
    apc_total = sum(len(v["apcs"]) for v in out.values())
    print("%d nets, %d cable tiles, %d APCs on cable, %d SMES-terminal steps cut" % (
        len(out), sum(len(v["cables"]) for v in out.values()), apc_total, len(cut)))
    order = sorted(out.values(), key=lambda v: (-len(v["apcs"]), -len(v["cables"])))
    for v in order[:a.show]:
        areas = Counter(x[2].replace("/area/", "") for x in v["apcs"])
        print("net: %d cables, SMES out %s, SMES charging %s, %d APCs%s" % (
            len(v["cables"]), v["smes_out"] or "-", v["smes_in"] or "-", len(v["apcs"]),
            (": " + ", ".join(sorted(areas))[:300]) if areas else ""))
    # a cut matters when it parts two nets that both hold APCs (an SMES between its charging net and the grid is
    # the usual case: solars, the engine's input, the satellite)
    for a_, b_, ly in cut:
        na, nb_ = net_of[a_ + (ly,)], net_of[b_ + (ly,)]
        if na != nb_ and out[na]["apcs"] and out[nb_]["apcs"]:
            print("SPLIT at %d,%d | %d,%d: an SMES and its own terminal (the game never links these) part a net of %d "
                  "APCs from one of %d" % (a_ + b_ + (len(out[na]["apcs"]), len(out[nb_]["apcs"]))))


if __name__ == "__main__":
    main()
