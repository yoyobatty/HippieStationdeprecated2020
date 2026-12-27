"""Put every room plan of an agent furnishing run into one map: the last step of the judgment half of the generator
(roombrief.py writes the briefs, a model writes plan_*.json beside each, roomapply.py checks one).

    python tools/mapforge/gen/learn/furnish_all.py <run folder> <base.dmm> <out.dmm>

The run folder holds one sub-folder per department with brief_*.txt and plan_*.json. Each plan is checked against the
map as it stands after the plans before it (rooms don't overlap, so order doesn't matter); a plan that fails is left
out and its room keeps the generator's furnishing. Prints per department: briefs, plans held, refused, skipped,
missing; writes <run folder>/applied.txt with each refused plan's problems.
"""
import glob
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import dmm  # noqa: E402
import roomapply as RA  # noqa: E402


def copy_map(m):
    c = dmm.Map(m.maxx, m.maxy, m.maxz)
    c.tiles = {k: t.copy() for k, t in m.tiles.items()}
    return c


def main(run, base, out):
    m = dmm.read(base)
    lines = []
    total = [0, 0, 0, 0, 0]
    for d in sorted(glob.glob(os.path.join(run, "*", ""))):
        briefs = sorted(glob.glob(os.path.join(d, "brief_*.txt")))
        held = refused = skipped = missing = 0
        for b in briefs:
            p = b.replace("brief_", "plan_").replace(".txt", ".json")
            if not os.path.exists(p):
                missing += 1
                continue
            try:
                plan = json.load(open(p))
            except ValueError as e:
                refused += 1
                lines.append("%s: unreadable (%s)" % (p, e))
                continue
            if plan.get("skip") or (not plan.get("place") and not plan.get("clear")):   # clear + nothing: an emptied room (slime pens)
                skipped += 1
                continue
            ok, probs = RA.apply(copy_map(m), plan)     # checked on a copy: a refused plan leaves no trace
            if ok:
                RA.apply(m, plan)
                held += 1
            else:
                refused += 1
                lines.append("%s: %s" % (os.path.basename(p), "; ".join(probs[:4])))
        print("%-10s briefs %3d  held %3d  refused %2d  skipped %2d  missing %3d" % (
            os.path.basename(os.path.dirname(d)), len(briefs), held, refused, skipped, missing))
        for i, v in enumerate((len(briefs), held, refused, skipped, missing)):
            total[i] += v
    print("%-10s briefs %3d  held %3d  refused %2d  skipped %2d  missing %3d" % tuple(["all"] + total))
    dmm.write(m, out)
    open(os.path.join(run, "applied.txt"), "w").write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:4]))
