"""A room as text, for a model (or a person) to lay it out: the room's grid with its walls, doors, windows and pieces,
and the human rooms of the same area beside it, drawn the same way. The judgment half of the generator (the user
2026-12-07: "it needs to have like LLM and agentic thinking"): the algorithm builds the shell, a model furnishes it,
gen/learn/roomapply.py puts its plan in and checks it.

    python tools/mapforge/gen/learn/roombrief.py <map.dmm> <x> <y> [--examples 4]   the room holding tile x,y

Grid: row 0 is the top (north). Each cell is two characters: '##' wall, 'GG' window, 'DD' door, '..' open floor,
'v.' / 's.' a vent / scrubber under open floor, else a two-letter key from the legend (furniture, machines). Coordinates
in the brief are the room's own: x from the west edge of the grid, y from the bottom (south), as the map's are.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import dmm  # noqa: E402
import rulecheck as RC  # noqa: E402

PIECE = ("/obj/structure", "/obj/machinery")
SKIP = ("/obj/structure/cable", "/obj/machinery/atmospherics", "/obj/machinery/door/firedoor", "/obj/machinery/light",
        "/obj/machinery/power/apc", "/obj/machinery/airalarm", "/obj/machinery/firealarm", "/obj/machinery/camera",
        "/obj/machinery/light_switch", "/obj/structure/sign", "/obj/machinery/door", "/obj/structure/window",
        "/obj/structure/grille", "/obj/structure/disposalpipe", "/obj/machinery/navbeacon", "/obj/structure/extinguisher_cabinet",
        "/obj/machinery/newscaster", "/obj/machinery/status_display", "/obj/machinery/requests_console")


# pieces a layout must keep where they are: wired to others by an id or a network (door buttons, cell timers,
# conveyors, crematorium...), and power machines (SMES, terminals); roomapply's "clear" leaves them, briefs mark them
KEEP_VARS = ("id", "id_tag", "frequency", "logic_id_tag", "tag", "network", "roundstart_template")
KEEP = ("/obj/machinery/power", "/obj/machinery/conveyor", "/obj/machinery/conveyor_switch", "/obj/machinery/mass_driver",
        "/obj/machinery/door_timer", "/obj/machinery/button", "/obj/machinery/flasher", "/obj/machinery/computer/pod",
        "/obj/machinery/gravity_generator", "/obj/machinery/teleport", "/obj/machinery/computer/teleporter",
        "/obj/machinery/gateway", "/obj/machinery/clonepod", "/obj/machinery/dna_scannernew",
        "/obj/machinery/computer/cloning", "/obj/machinery/rnd/server", "/obj/machinery/computer/rdservercontrol",
        "/obj/machinery/disposal", "/obj/structure/disposaloutlet", "/obj/machinery/holopad")


def fixed(o):
    return o.path.startswith(KEEP) or any(k in KEEP_VARS for k, _ in o.vars)


def room_at(m, x, y):
    t = m.get(x, y)
    area = t.apath
    # window tiles carry a room's area but aren't its floor (two pane tiles read as a 2-tile 'dorms' room)
    for comp in RC.pieces(m, lambda u: RC.floor(u) and u.apath == area and not RC.glass(u)):
        if (x, y) in comp:
            return area, comp
    return area, None


def pieces_on(t):
    return [o for o in t.objs if o.path.startswith(PIECE) and not o.path.startswith(SKIP)]


class Legend:
    def __init__(self):
        self.keys = {}

    def key(self, path):
        short = path.split("{")[0]
        if short not in self.keys:
            n = len(self.keys)
            self.keys[short] = chr(ord("A") + n // 26) + chr(ord("a") + n % 26)
        return self.keys[short]


def draw(m, comp, legend):
    xs = [p[0] for p in comp]
    ys = [p[1] for p in comp]
    x0, x1, y0, y1 = min(xs) - 1, max(xs) + 1, min(ys) - 1, max(ys) + 1
    rows, items = [], []
    for y in range(y1, y0 - 1, -1):
        row = []
        for x in range(x0, x1 + 1):
            t = m.get(x, y)
            if (x, y) not in comp:
                row.append("DD" if RC.door(t) else "GG" if RC.glass(t) else "##" if (t is None or not RC.floor(t))
                           else "--")
                continue
            ps = pieces_on(t)
            if ps:
                row.append(legend.key(ps[-1].path))
                for o in ps:
                    d = o.num("dir", 0)
                    items.append("%d,%d %s%s%s" % (x - x0, y - y0, o.path.split("{")[0], " dir %d" % d if d else "",
                                                   "  FIXED (stays; plan around it)" if fixed(o) else ""))
            elif any("vent_pump" in o.path for o in t.objs):
                row.append("v.")
            elif any("vent_scrubber" in o.path for o in t.objs):
                row.append("s.")
            else:
                row.append("..")
        rows.append("".join(row))
    return (x0, y0), rows, items


def brief(m, x, y, examples=4):
    area, comp = room_at(m, x, y)
    if not comp:
        return "no room at %d,%d" % (x, y)
    lg = Legend()
    (x0, y0), rows, items = draw(m, comp, lg)
    out = ["ROOM %s, %d floor tiles, grid origin (map) %d,%d" % (area, len(comp), x0, y0), ""] + rows + [""]
    out += ["pieces now:"] + ["  " + i for i in items] + [""]
    import roomdb
    same = [r for r in roomdb.rooms() if r["area"] == area and len(r["floor"]) >= 6]
    same.sort(key=lambda r: abs(len(r["floor"]) - len(comp)))
    maps = {}
    shown = set()
    for r in same:
        if len(shown) >= examples:
            break
        p = os.path.join(RC.ROOT, "_maps", "map_files", {"MetaStation.dmm": "MetaStation", "DeltaStation2.dmm": "DeltaStation",
                                                         "hippiestation.dmm": "HippieStation"}.get(r["map"], ""), r["map"])
        if not os.path.exists(p):
            continue
        hm = maps.get(p) or maps.setdefault(p, dmm.read(p))
        fx, fy = r["at"][0] + r["floor"][0][0], r["at"][1] + r["floor"][0][1]
        _, hc = room_at(hm, fx, fy)
        if not hc or (p, min(hc)) in shown:
            continue      # roomdb keeps one record per area piece and pass: the same room can come up twice
        shown.add((p, min(hc)))
        _, hrows, hitems = draw(hm, hc, lg)
        out += ["HUMAN %s on %s, %d floor tiles" % (area, r["map"], len(hc))] + hrows + ["pieces:"] + \
            ["  " + i for i in hitems] + [""]
    # every piece type the human rooms of this area hold, most used first: the three drawn examples can miss one the
    # room needs (the captain's quarters had no bed in its examples, 2026-12-07 run)
    from collections import Counter
    use = Counter()
    for r in same:
        for mo in r["motifs"]:
            for cell in mo["cells"]:
                for a in cell[2]:
                    b = a.split("{")[0]
                    if b.startswith(PIECE) and not b.startswith(SKIP):
                        use[b] += 1
    if use:
        out += ["", "OTHER TYPES the human rooms of this area use (count):"] +             ["  %s %d" % kv for kv in use.most_common(40)]
    out += ["", "LEGEND"] + ["  %s %s" % (k, p) for p, k in sorted(lg.keys.items(), key=lambda kv: kv[1])]
    return "\n".join(out)


if __name__ == "__main__":
    a = sys.argv[1:]
    ex = 4
    if "--examples" in a:
        i = a.index("--examples")
        ex = int(a[i + 1])
        a = a[:i] + a[i + 2:]
    print(brief(dmm.read(a[0]), int(a[1]), int(a[2]), ex))
