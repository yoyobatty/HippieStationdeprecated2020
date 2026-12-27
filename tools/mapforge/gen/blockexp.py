"""Block-stage experiments: rebuild saved block plans (the <build>.layout.json a full build leaves) with changed params
or code, and print the shape numbers the block stage already settles, in seconds instead of a full build's minutes.

    python tools/mapforge/gen/blockexp.py [--dir data/mapforge/gen_night/base] [--set '{"runw": [0.45, 0.05]}']
                                          [--builds gen_hub_c80_s1 gen_hub_c40_s2 ...]

Per build: maint floor, open maint (maint floor whose whole 3x3 is maint floor, the gate's "open maint", stock max
0.146), the maint width mix (each maint tile's narrower run, w1..w5+; stock Meta/Delta/Omega/Hippie w1 0.11-0.37, w3
0.16-0.20), halls 7+ wide (share of hall floor, look max 0.195) and the hall areas that make them. The rooms and
dressing passes add the voids' rooms and little else to these (layerview --snaps timeline, 2026-12-05), so a change
that fixes them here mostly holds in the full build; confirm with a full build all the same.
"""
import argparse
import glob
import json
import os
import sys
import time
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, ".."))


def maint_shape(sm):
    mt = {p for p, g in sm.group.items() if g == "maint" and sm.cls.get(p) == "F"
          and "/solars" not in sm.area.get(p, "")}
    op = [p for p in mt if all((p[0] + dx, p[1] + dy) in mt for dx in (-1, 0, 1) for dy in (-1, 0, 1))]

    def run(p, d):
        n = 1
        for s in (1, -1):
            q = (p[0] + s * d[0], p[1] + s * d[1])
            while q in mt:
                n += 1
                q = (q[0] + s * d[0], q[1] + s * d[1])
        return n
    c = Counter(min(run(p, (1, 0)), run(p, (0, 1)), 5) for p in mt)
    n = max(1, len(mt))
    return len(mt), len(op) / float(n), [c[k] / float(n) for k in range(1, 6)]


def hall_shape(sm):
    from forge import size_budget
    w = size_budget.hall_widths(sm)
    wide = [p for p, v in w.items() if v >= 7]
    by = Counter(sm.area.get(p, "").rsplit("/", 1)[-1] for p in wide)
    return len(wide) / float(max(1, len(w))), by


def one(name, change):
    import build as B
    import gate as G
    import program as PR
    from forge import parse
    parts = name.split("_")                     # gen_hub_c80_s1
    shape, crew, seed = parts[1], int(parts[2][1:]), int(parts[3][1:])
    prog = PR.program(seed, crew, shape)
    radial, room = B.targets()
    P = G.bands()[2]
    rband = {k.split(".", 1)[1]: (v[0], v[1]) for k, v in G.bands()[0].items() if k.startswith("radial.")}
    lay = B._load_layout(name)
    if lay is None:
        return None
    params, sub, asg = lay
    params = dict(params)
    params.update(change)
    m, L = B._layout(prog, params, sub, P, radial, room, rband, force=asg)
    sm = parse.SemanticMap(m, "")
    return maint_shape(sm), hall_shape(sm), L.info.get("maint_pockets")


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default=os.path.join("data", "mapforge", "gen_night", "base"))
    ap.add_argument("--set", default="{}", help="params to override, as JSON")
    ap.add_argument("--builds", nargs="*")
    a = ap.parse_args(argv)
    os.environ["GEN_OUT"] = os.path.abspath(a.dir)
    change = json.loads(a.set)
    names = a.builds or sorted(os.path.basename(p)[:-len(".layout.json")]
                               for p in glob.glob(os.path.join(a.dir, "*.layout.json")))
    for nm in names:
        t = time.time()
        r = one(nm, change)
        if r is None:
            print("%s: no saved block plan in %s" % (nm, a.dir))
            continue
        (n, share, w), (wide, by), pk = r
        print("%-16s maint %5d open %.3f  %s  pockets %s | halls 7+ wide %.3f (%s)  %.0f s" % (
            nm.replace("gen_", ""), n, share, " ".join("w%d %.2f" % (i + 1, v) for i, v in enumerate(w)), pk, wide,
            ", ".join("%s %d" % kv for kv in by.most_common(4)), time.time() - t), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
