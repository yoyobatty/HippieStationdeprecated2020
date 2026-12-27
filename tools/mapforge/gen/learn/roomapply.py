"""Put a room layout from a model (or a person) into a map, after checking it: the other half of roombrief.py.

    python tools/mapforge/gen/learn/roomapply.py <map.dmm> <plan.json> [out.dmm]   check, and write out.dmm if it holds

plan.json, in the brief's room coordinates (x from the grid's west edge, y from its south edge, origin as the brief
gives it):
  {"origin": [139, 129], "at": [145, 133],          a tile of the room (map coordinates) and the brief's grid origin
   "clear": true,                                   take the room's furniture out first (else only add)
   "place": [{"x": 3, "y": 4, "path": "/obj/structure/bed", "dir": 4,
              "with": ["/obj/item/bedsheet"]}, ...]}   with: loose items on the same tile
Wall-hung types (gen/learn/wallhang.py: sinks, mirrors, urinals, showers, toilets, buttons, screens, cabinets...) get
the stock dir and pixel offset for a wall or window beside them; "wall": 1/2/4/8 picks the side, else the stock's most
used side that has one. No such wall: refused.

"clear" keeps the pieces the brief marks FIXED (roombrief.fixed: id-linked buttons, timers, conveyors, power...).
The room's loose items (tools, sheets, papers) are set down again after the layout: on their own tile, else the
nearest table, else the nearest open floor. Sinks, toilets, showers never on a power cable tile. The command line also
runs the generator's audit (gen/audit.py) before and after and refuses findings new in this room (a console with no
seat in front, a chair for nothing, a room missing its kit, a type over the human maps' count for the area...).
Checks (a plan that fails any is refused, nothing written): every piece on the room's own open floor, one dense piece
a tile, no dense piece on a door's inside tile, every open floor tile still joined to a door, every dense piece with
a free floor tile beside it that a door reaches, every path a type the game has.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import dmm, kit  # noqa: E402
import rulecheck as RC  # noqa: E402
import roombrief as RB  # noqa: E402
import wallhang as WH  # noqa: E402


def _known(path):
    from forge import typeindex as TI
    return TI.known(path.split("{")[0])


WET = ("/obj/structure/sink", "/obj/structure/toilet", "/obj/machinery/shower", "/obj/structure/urinal")


def copy_map(m):
    c = dmm.Map(m.maxx, m.maxy, m.maxz)
    c.tiles = {k: t.copy() for k, t in m.tiles.items()}
    return c


def audit_new(before, after, area, comp):
    """The generator's own audit (gen/audit.py) on the map before and after a plan: its findings that are new and in
    this room (by tile, or by the area named in the finding). An agent's layout must not add to them."""
    sys.path.insert(0, os.path.join(HERE, ".."))
    sys.path.insert(0, os.path.join(HERE, "..", "..", "station"))
    import audit as AU
    a0, a1 = AU.audit(before), AU.audit(after)
    f0 = {c["detail"] for c in AU.function_checks(a0) if not c["ok"]}
    out = []
    near = {(x + dx, y + dy) for x, y in comp for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
    for k, v in a1.items():
        if not isinstance(v, list):
            continue
        old = {repr(e) for e in a0.get(k, [])}
        for e in v:
            if repr(e) in old or not isinstance(e, tuple) or len(e) < 3:
                continue
            txt = str(e[2])
            if (e[0], e[1]) in near or txt.startswith(area + ":"):
                out.append("audit %s at map %d,%d: %s" % (k, e[0], e[1], txt))
    for c in AU.function_checks(a1):
        if not c["ok"] and c["detail"] not in f0:
            for part in c["detail"].split("; "):
                out.append("audit %s: %s" % (c["name"], part))
    return out


def apply(m, plan, audit=False):
    """Returns (ok, [problems]). audit: also refuse what gen/audit.py finds new in the room (slower, ~2 s)."""
    if plan.get("skip"):
        return True, []      # {"skip": "why"}: the room keeps the generator's furnishing
    before = copy_map(m) if audit else None
    ax, ay = plan["at"]
    area, comp = RB.room_at(m, ax, ay)
    if not comp:
        return False, ["no room at %d,%d" % (ax, ay)]
    ox, oy = plan["origin"]
    probs = []
    doors = RC.doors_of(m, comp)
    inside = {(d[0] + dx, d[1] + dy) for d in doors for dx, dy in RC.N4 if (d[0] + dx, d[1] + dy) in comp}
    loose = []
    if plan.get("clear"):
        for p in comp:
            t = m.get(*p)
            keep = []
            for o in t.objs:
                if RB.fixed(o) or not (o.path.startswith(RB.PIECE) and not o.path.startswith(RB.SKIP)) and not (
                        o.path.startswith("/obj/item") and not o.path.startswith("/obj/item/radio/intercom")):
                    keep.append(o)
                elif o.path.startswith("/obj/item") and not o.path.startswith("/obj/item/twohanded/required/kirbyplants"):
                    loose.append((p, o))      # (a potted plant is the layout's to place: put back it stood mid-floor)      # the room's kit (tools, sheets, papers): set down again after the layout
            t.objs = keep
    dense_at = {p for p in comp if kit.dense([o for o in m.get(*p).objs if o.path.startswith(RB.PIECE)])}
    for i, it in enumerate(plan.get("place", [])):
        p = (ox + it["x"], oy + it["y"])
        path = it["path"]
        if p not in comp:
            probs.append("#%d %s at %d,%d: not the room's floor" % (i, path, it["x"], it["y"]))
            continue
        if not _known(path):
            probs.append("#%d %s: no such type" % (i, path))
            continue
        vs = [("dir", str(it["dir"]))] if it.get("dir") else []   # dir 2 written too: a morgue tray's default is east
        a = dmm.Atom(path, vs)
        if kit.dense([a]):
            if p in dense_at:
                probs.append("#%d %s at %d,%d: a dense piece is there already" % (i, path, it["x"], it["y"]))
                continue
            if p in inside:
                probs.append("#%d %s at %d,%d: blocks a door" % (i, path, it["x"], it["y"]))
                continue
            dense_at.add(p)
        t = m.get(*p)
        if WH.rule(path):
            # wall-hung and wall-backed pieces take the stock dir and pixel offset of the wall they use (the user
            # 2026-12-07: sinks and mirrors floated); "wall": 1/2/4/8 picks one, else the stock's most used
            side = WH.place(m, p, a, it.get("wall"))
            if not side:
                probs.append("#%d %s at %d,%d: no wall or window beside it on a side it hangs on (%s)" % (
                    i, path, it["x"], it["y"], "/".join(sorted(WH.rule(path)["sides"]))))
                continue
        if path.startswith(WET) and t.has("/obj/structure/cable"):
            probs.append("#%d %s at %d,%d: water on a power cable tile" % (i, path, it["x"], it["y"]))
            continue
        t.objs.append(a)
        for w in it.get("with", []):
            t.objs.append(dmm.Atom(w))
    # the cleared loose items back: where they lay if that tile is still open or a table, else the nearest table, else
    # the nearest open floor (the first full run lost the R&D lab's metal and glass and every office's papers)
    tables = [p for p in comp if m.get(*p).has("/obj/structure/table")]
    openf = [p for p in comp if p not in dense_at and p not in inside]
    for p, o in loose:
        if p not in dense_at or p in tables:
            q = p
        else:
            pool = tables or openf
            if not pool:
                continue
            q = min(pool, key=lambda r: (abs(r[0] - p[0]) + abs(r[1] - p[1]), r))
        m.get(*q).objs.append(o)
    # reach: open floor from the doors' inside tiles
    free = comp - dense_at
    seen = {p for p in inside if p in free}
    q = list(seen)
    while q:
        p = q.pop()
        for dx, dy in RC.N4:
            n = (p[0] + dx, p[1] + dy)
            if n in free and n not in seen:
                seen.add(n)
                q.append(n)
    shut = free - seen
    if shut:
        probs.append("open floor no door reaches: %s" % ", ".join("%d,%d" % (p[0] - ox, p[1] - oy) for p in sorted(shut)))
    for p in sorted(dense_at):
        if not any((p[0] + dx, p[1] + dy) in seen for dx, dy in RC.N4):
            probs.append("piece at %d,%d: no free floor beside it" % (p[0] - ox, p[1] - oy))
    if audit:
        probs += audit_new(before, m, area, comp)
    return not probs, probs


if __name__ == "__main__":
    m = dmm.read(sys.argv[1])
    plan = json.load(open(sys.argv[2]))
    ok, probs = apply(m, plan, audit=True)
    for p in probs:
        print("  " + p)
    print("plan %s" % ("holds" if ok else "REFUSED (%d problems)" % len(probs)))
    if ok and len(sys.argv) > 3:
        dmm.write(m, sys.argv[3])
    sys.exit(0 if ok else 1)
