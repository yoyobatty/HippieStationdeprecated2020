"""Which pass made a door: the airlocks into an area in each frame of a build's pass timeline.

    GEN_REUSE=1 GEN_OUT=<dir with the build's .layout.json> GEN_SNAP=<snapdir> python tools/mapforge/gen/build.py --crew 80 --seed 1 --stage full
    MSYS_NO_PATHCONV=1 python tools/mapforge/snap_doors.py <snapdir>/gen_hub_c80_s1/r0 /area/tcommsat/server

Prints a frame whenever the set of doors into the area changes (door type, the areas on its other sides, its
access), with each door's tile in that frame's own coordinates: `net.outside` pads and crops the map, so a tile
moves between frames and following one coordinate across them misleads. Git Bash rewrites an argument that starts
with "/" into a Windows path: set MSYS_NO_PATHCONV=1 (or the area matches nothing and nothing prints).

Found the no-access maintenance door into the telecomms server room at frame 02 (compose.second_doors), 2026-12-05.
"""
import glob
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from forge import dmm  # noqa: E402

N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))


def doors_into(m, area):
    """{(door type, other sides' areas, access vars, (x, y))} for every airlock with open floor of `area` beside it."""
    out = set()
    for (x, y, z), t in m.tiles.items():
        a = next((o for o in t.objs if o.path.startswith("/obj/machinery/door/airlock")), None)
        if a is None:
            continue
        sides = [m.get(x + dx, y + dy) for dx, dy in N4]
        sides = [s for s in sides if s is not None and s.tpath.startswith("/turf/open")]
        if not any(s.apath.startswith(area) for s in sides):
            continue
        other = tuple(sorted(s.apath.replace("/area/", "") for s in sides if not s.apath.startswith(area)))
        acc = tuple("%s=%s" % (k, v) for k, v in a.vars if k.startswith("req_"))
        out.add((a.path.split("/")[-1], other, acc, (x, y)))
    return out


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    d, area = sys.argv[1], sys.argv[2]
    if not area.startswith("/area"):
        sys.exit("area %r doesn't start with /area (Git Bash path conversion? set MSYS_NO_PATHCONV=1)" % area)
    prev = None
    for f in sorted(glob.glob(os.path.join(d, "*.dmm"))):
        out = doors_into(dmm.read(f), area)
        key = {o[:3] for o in out}
        if key != prev:
            print(os.path.basename(f))
            for o in sorted(out):
                print("   ", o)
            prev = key


if __name__ == "__main__":
    main()
