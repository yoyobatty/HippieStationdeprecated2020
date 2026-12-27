"""Room sizes and shapes of generated departments against the human maps' rooms of the same department, in seconds:
the fast loop for tuning gen/learn/mapper.py (or floorplan.py) without a 14-minute station build.

    python tools/mapforge/gen/learn/roomstats.py medical science --seeds 1-6          # mapper plans
    python tools/mapforge/gen/learn/roomstats.py all --seeds 1-4 --floorplan          # the older planner
    python tools/mapforge/gen/learn/roomstats.py medical --seeds 1-3 --list           # every room, biggest first
    python tools/mapforge/gen/learn/roomstats.py all --map data/mapforge/gen_mapper/t1/gen_hub_c80_s1.dmm  # a build

A room is what the gate counts (studies/space_sizes.py, forge/parse.py SemanticMap.rooms): a wall-bounded floor
region of one area of 4+ tiles. Each department is built on its own exactly as deptview.py draws it (build()),
then read by parse.SemanticMap like a station. Columns, generated (pooled over the seeds) against human (each human
map family's own value, then the median and the 10-90% spread over families; studies/corpus_common.py band):
  n     rooms per plan            q10..q90  room size quantiles in tiles
  rect  share of rooms that fill their bounding box exactly (the gate's space.rect)
  asp   median short side / long side of a room's box
  /1k   rooms per 1000 floor tiles of the department (the gate's rooms_per_1k, per department)
A '!' marks a generated value outside the human spread. The human side is cached in
data/mapforge/gen_targets/dept_room_stats.json.
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(HERE, "..", "..", "studies"))
from forge import parse  # noqa: E402
import corpus_common as CC  # noqa: E402
import deptview  # noqa: E402

COLS = ("n", "q10", "q25", "q50", "q75", "q90", "rect", "asp", "/1k")


def rooms_of(sm, group):
    """[(tiles, exact rectangle, aspect, area)] of a map's rooms of one department group."""
    out = []
    for r in sm.rooms():
        if r.group != group:
            continue
        x0, y0, x1, y1 = sm.bbox(r.tiles)
        a, b = x1 - x0 + 1, y1 - y0 + 1
        out.append((len(r.tiles), a * b == len(r.tiles), min(a, b) / float(max(a, b)), r.area))
    return out


def floor_of(sm, group):
    return sum(1 for p in sm.station_tiles() if sm.group.get(p) == group)


def summary(rooms, floor, plans=1):
    if not rooms:
        return None
    sizes = sorted(r[0] for r in rooms)
    return {"n": len(rooms) / float(plans), "q10": CC.quant(sizes, 0.1), "q25": CC.quant(sizes, 0.25),
            "q50": CC.quant(sizes, 0.5), "q75": CC.quant(sizes, 0.75), "q90": CC.quant(sizes, 0.9),
            "rect": sum(1 for r in rooms if r[1]) / float(len(rooms)), "asp": CC.median([r[2] for r in rooms]),
            "/1k": 1000.0 * len(rooms) / max(1, floor)}


def _human_one(sm):
    out = {}
    for g in deptview.SIZES:
        rs = rooms_of(sm, g)
        if rs:
            out[g] = dict(rooms=[[t, int(x), round(a, 3)] for t, x, a, _ in rs], floor=floor_of(sm, g))
    return out


def human(groups):
    """{group: {col: (lo, median, hi, families)}} over the human maps."""
    per = CC.measure_all("dept_room_stats", _human_one, version=1)
    out = {}
    for g in groups:
        sums = {}
        for n, v in per.items():
            d = v.get(g)
            if not d or len(d["rooms"]) < 3:
                continue
            sums[n] = summary([(t, bool(x), a, "") for t, x, a in d["rooms"]], d["floor"])
        out[g] = {c: CC.band(sums, lambda s, c=c: s[c] if s else None) for c in COLS}
    return out


def generated(dept, seeds, use_mapper=True):
    """(summary, rooms) of one department's plans over the seeds."""
    allr, floor = [], 0
    for s in seeds:
        m, P, S = deptview.build(dept, s, use_mapper)
        sm = parse.SemanticMap(m, "%s_s%d" % (dept, s), 1)
        rs = rooms_of(sm, dept)
        allr += [r + (s,) for r in rs]
        floor += floor_of(sm, dept)
    return summary(allr, floor, len(seeds)), allr


def _seeds(txt):
    out = []
    for part in txt.split(","):
        if "-" in part:
            a, b = part.split("-")
            out += list(range(int(a), int(b) + 1))
        else:
            out.append(int(part))
    return out


def fmt(v):
    if v is None:
        return "-"
    return "%.2f" % v if abs(v) < 2 else "%.0f" % v if abs(v) >= 100 else "%.1f" % v


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("depts", nargs="+")
    ap.add_argument("--seeds", default="1-4")
    ap.add_argument("--floorplan", action="store_true", help="plans from gen/learn/floorplan.py instead of mapper.py")
    ap.add_argument("--list", action="store_true", help="every generated room, biggest first")
    ap.add_argument("--map", help="a built station (.dmm): its departments instead of plans drawn alone")
    a = ap.parse_args(argv)
    depts = list(deptview.SIZES) if a.depts == ["all"] else a.depts
    seeds = _seeds(a.seeds)
    H = human(depts)
    sm_map = parse.SemanticMap(parse.dmm.read(a.map), os.path.basename(a.map), 1) if a.map else None
    print("%-12s %-5s " % ("dept", "") + " ".join("%7s" % c for c in COLS))
    for d in depts:
        if sm_map is not None:
            rs = [r + (0,) for r in rooms_of(sm_map, d)]
            g = summary(rs, floor_of(sm_map, d))
        else:
            g, rs = generated(d, seeds, not a.floorplan)
        hb = H.get(d, {})
        row = []
        for c in COLS:
            v = g[c] if g else None
            lo, med, hi, _ = hb.get(c, (None, None, None, 0))
            bad = v is not None and lo is not None and not lo <= v <= hi
            row.append("%6s%s" % (fmt(v), "!" if bad else " "))
        print("%-12s %-5s " % (d, "gen") + " ".join(row))
        print("%-12s %-5s " % ("", "human") + " ".join("%7s" % fmt(hb.get(c, (None, None))[1]) for c in COLS))
        print("%-12s %-5s " % ("", "range") + " ".join(
            "%7s" % ("%s-%s" % (fmt(hb[c][0]), fmt(hb[c][2])) if hb.get(c) and hb[c][0] is not None else "-")
            for c in COLS))
        if a.list:
            for t, x, asp, area, s in sorted(rs, key=lambda r: -r[0]):
                print("      s%d %4d %s %.2f %s" % (s, t, "rect" if x else "    ", asp, area))
    return 0


if __name__ == "__main__":
    sys.exit(main())
