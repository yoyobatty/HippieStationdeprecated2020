"""One department of a built station beside the same department on human maps, in the game's sprites, on one sheet:
the picture for "does this medbay look like a mapper drew it".

    python tools/mapforge/gen/learn/deptcompare.py data/mapforge/gen_mapper/t2/gen_hub_c80_s1.dmm medical
    python tools/mapforge/gen/learn/deptcompare.py <built.dmm> security --vs MetaStation,DeltaStation --out x.png
    python tools/mapforge/gen/learn/deptcompare.py <built.dmm> medical --before <older built.dmm>

The department is its group's floor (studies/stations.py GROUPS, the same groups the gate and roomstats.py count);
the crop is the box round its largest connected part plus a margin of `--pad` tiles, so a stray checkpoint across
the station doesn't blow the box up. Writes data/previews/mapforge/compare/<dmm name>_<dept>.png unless --out.
"""
import argparse
import os
import sys
from collections import deque

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import corpus as CO, dmm, parse, render  # noqa: E402

OUT = os.path.join(CO.ROOT, "data", "previews", "mapforge", "compare")
N8 = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]


def dept_box(sm, group, pad=3, gap=2):
    """(x0, y0, x1, y1) round the department's biggest cluster of floor (tiles within `gap` of each other join)."""
    tiles = {p for p, g in sm.group.items() if g == group and sm.cls.get(p) == "F"}
    if not tiles:
        return None
    best, seen = set(), set()
    for s in tiles:
        if s in seen:
            continue
        comp, q = set(), deque([s])
        seen.add(s)
        while q:
            c = q.popleft()
            comp.add(c)
            for dx in range(-gap, gap + 1):
                for dy in range(-gap, gap + 1):
                    n = (c[0] + dx, c[1] + dy)
                    if n in tiles and n not in seen:
                        seen.add(n)
                        q.append(n)
        if len(comp) > len(best):
            best = comp
    xs = [p[0] for p in best]
    ys = [p[1] for p in best]
    W, H = sm.m.maxx, sm.m.maxy
    return max(1, min(xs) - pad), max(1, min(ys) - pad), min(W, max(xs) + pad), min(H, max(ys) + pad)


def crop(path_or_name, group, out_png, pad=3, scale=1.0):
    """Render the department's box of one map; returns (png, box) or (None, None)."""
    if os.path.exists(path_or_name):
        sm = parse.SemanticMap(dmm.read(path_or_name), os.path.basename(path_or_name), 1)
        src = path_or_name
    else:
        sm = parse.load(path_or_name)
        cm = parse.corpus_maps().get(path_or_name)
        src = cm["path"] if cm else parse.map_path(path_or_name)
    box = dept_box(sm, group, pad)
    if box is None:
        return None, None
    return render.render(src, out_png, region=box, scale=scale), box


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("dmm")
    ap.add_argument("dept")
    ap.add_argument("--vs", default="MetaStation", help="human maps, comma separated (parse.MAPS names)")
    ap.add_argument("--before", help="an older build to show first")
    ap.add_argument("--pad", type=int, default=3)
    ap.add_argument("--scale", type=float, default=1.0)
    ap.add_argument("--out")
    a = ap.parse_args(argv)
    os.makedirs(OUT, exist_ok=True)
    base = os.path.splitext(os.path.basename(a.dmm))[0]
    tag = os.path.basename(os.path.dirname(os.path.abspath(a.dmm)))
    pics, caps = [], []
    if a.before:
        btag = os.path.basename(os.path.dirname(os.path.abspath(a.before)))
        p, box = crop(a.before, a.dept, os.path.join(OUT, "_%s_%s_before.png" % (btag, a.dept)), a.pad, a.scale)
        if p:
            pics.append(p)
            caps.append("before (%s) %s" % (btag, a.dept))
    p, box = crop(a.dmm, a.dept, os.path.join(OUT, "_%s_%s_%s.png" % (tag, base, a.dept)), a.pad, a.scale)
    if p is None:
        print("no %s floor in %s" % (a.dept, a.dmm))
        return 1
    pics.append(p)
    caps.append("generated (%s) %s, tiles %d,%d to %d,%d" % (tag, a.dept, box[0], box[1], box[2], box[3]))
    for name in [v for v in a.vs.split(",") if v]:
        q, _ = crop(name, a.dept, os.path.join(OUT, "_%s_%s.png" % (name, a.dept)), a.pad, a.scale)
        if q:
            pics.append(q)
            caps.append("%s %s (human)" % (name, a.dept))
    out = a.out or os.path.join(OUT, "%s_%s_%s.png" % (tag, base, a.dept))
    print(render.sheet(pics, caps, out, title="%s: generated beside human" % a.dept))
    return 0


if __name__ == "__main__":
    sys.exit(main())
