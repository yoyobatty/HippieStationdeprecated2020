"""How furnished each room of a built station is against the same room type on the human maps: the check for "massive
empty open rooms" and bare rectangles the planner drew where no human room fitted.

    python tools/mapforge/gen/learn/furnstats.py data/mapforge/gen_mapper/t5/gen_hub_c80_s1.dmm
    python tools/mapforge/gen/learn/furnstats.py <built.dmm> --all          # every room, not only the sparse ones
    python tools/mapforge/gen/learn/furnstats.py <built.dmm> --under 0.6    # sparse: below this share of the human median

A room's furnishing is the share of its floor tiles holding furniture (forge/corpus.furniture anchors: tables,
machines, lockers, beds, racks...), the same thing gen/learn/roomdb.py keeps as motif cells. The human side is each
room type's records in roomdb (main rooms of 6+ tiles), median and 10-90% spread. A generated room is sparse when it is
below `--under` times the human median of its type (types with 3+ human rooms only). Halls, maint and space are left out,
and so are the cells carved off a room (floorplan.pieces(): slime pens, isolation cells, brig cells), which the type's
main rooms don't stand for.
"""
import argparse
import os
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import corpus as CO, dmm, parse  # noqa: E402
import roomdb  # noqa: E402

SKIP = ("/area/maintenance", "/area/hallway", "/area/space", "/area/shuttle", "/area/solar")


def human():
    """{area: sorted furnished shares} over roomdb's main records."""
    out = defaultdict(list)
    for r in roomdb.rooms():
        if not r.get("main") or r["tiles"] < 6:
            continue
        cells = sum(len(mo["cells"]) for mo in r["motifs"])
        out[r["area"]].append(min(1.0, cells / float(r["tiles"])))
    return {a: sorted(v) for a, v in out.items()}


def share(m, tiles):
    return sum(1 for p in tiles if m.get(*p) is not None and CO.furniture(m.get(*p))[0]) / float(max(1, len(tiles)))


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("dmm")
    ap.add_argument("--under", type=float, default=0.5)
    ap.add_argument("--all", action="store_true")
    a = ap.parse_args(argv)
    m = dmm.read(a.dmm)
    sm = parse.SemanticMap(m, os.path.basename(a.dmm), 1)
    H = human()
    import floorplan as FP
    cells = {a: pt[1] + 3 for a, pt in FP.pieces().items()}
    rows, sparse, judged = [], 0, 0
    for r in sm.rooms():
        if r.area.startswith(SKIP) or len(r.tiles) < 6:
            continue
        if len(r.tiles) <= cells.get(r.area, 0):
            continue            # a cell carved off the room (a slime pen, an isolation cell), not the room
        hv = H.get(r.area, [])
        s = share(m, r.tiles)
        med = hv[len(hv) // 2] if len(hv) >= 3 else None
        bad = med is not None and s < a.under * med
        judged += med is not None
        sparse += bad
        if bad or a.all:
            x0, y0, x1, y1 = sm.bbox(r.tiles)
            rows.append((bad, r.area, len(r.tiles), s, med, hv, (x0, y0)))
    for bad, area, n, s, med, hv, at in sorted(rows, key=lambda t: (not t[0], t[1])):
        spread = "%.2f-%.2f" % (hv[len(hv) // 10], hv[(len(hv) * 9) // 10]) if len(hv) >= 3 else "-"
        print("%s %-55s %4d tiles  furnished %.2f  human %s (%s, %d rooms)  at %d,%d" % (
            "!" if bad else " ", area, n, s, "%.2f" % med if med is not None else "-", spread, len(hv), at[0], at[1]))
    print("%d of %d judged rooms sparse (under %.0f%% of their type's human median)" % (sparse, judged, 100 * a.under))
    return 0


if __name__ == "__main__":
    sys.exit(main())
