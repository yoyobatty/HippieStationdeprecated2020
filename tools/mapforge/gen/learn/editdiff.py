"""What a person changed on a generated map: the feedback loop for the station generator.

The user opens a generated map in a map editor (rmd, StrongDMM, Dream Maker), fixes what looks wrong and saves. This
tool compares the edited copy with the generator's output and lists every change by room, in the words a mapper would
use: walls added or knocked out, rooms grown or shrunk, doors added, removed or moved, furniture moved, turned, added
or deleted, wall fittings re-hung, floors and decals repainted. The JSON is for the generator side (which pass made
the thing that was fixed); the text report is for reading.

    python tools/mapforge/gen/learn/editdiff.py <session folder>                 # gen.dmm vs edit.dmm in that folder
    python tools/mapforge/gen/learn/editdiff.py gen.dmm edit.dmm --out <folder>
    python tools/mapforge/gen/learn/editdiff.py <session> --room medbay          # only areas whose path has "medbay"
    python tools/mapforge/gen/learn/editdiff.py --new <built.dmm> <name>         # start a feedback session

A feedback session is a folder data/mapforge/feedback/<name>/ holding gen.dmm (the generator's map, never edited) and
edit.dmm (the copy to open in the editor). `--new` makes it. Writes report.txt and edits.json into the session folder.

Notes on the map: a paper (/obj/item/paper) the editor added with a name or info var set is read as a note from the
person who edited the map, tied to its tile and room, e.g. paper{name = "lobby too big"}.

Matching: a piece removed in one place and the same path added within MOVE_RANGE tiles (same room first, nearest
first) is a move; the same path on the same tile with another dir is a turn. Pipes, cables and disposal pipes are only
counted per room (rerouting them is a by-product of other edits, not feedback in itself). Both classic DMM and TGM
files read (forge/dmm.py), so the editor may save either format.
"""
import argparse
import json
import os
import shutil
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
from forge import dmm  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
SESSIONS = os.path.join(ROOT, "data", "mapforge", "feedback")
MOVE_RANGE = 8

NETWORK = ("/obj/machinery/atmospherics/pipe", "/obj/structure/cable", "/obj/structure/disposalpipe")
DOOR = ("/obj/machinery/door/airlock", "/obj/machinery/door/window", "/obj/machinery/door/poddoor",
        "/obj/machinery/door/firedoor", "/obj/structure/mineral_door")
WINDOW = ("/obj/effect/spawner/structure/window", "/obj/structure/window", "/obj/structure/grille")
MOUNT = ("/obj/machinery/power/apc", "/obj/machinery/airalarm", "/obj/machinery/firealarm", "/obj/machinery/light",
         "/obj/machinery/light_switch", "/obj/machinery/camera", "/obj/item/radio/intercom", "/obj/machinery/newscaster",
         "/obj/structure/extinguisher_cabinet", "/obj/structure/sign", "/obj/machinery/status_display",
         "/obj/machinery/requests_console", "/obj/machinery/button", "/obj/structure/noticeboard",
         "/obj/machinery/computer/security/telescreen", "/obj/structure/fireaxecabinet", "/obj/machinery/flasher",
         "/obj/machinery/doorButtons", "/obj/machinery/keycard_auth", "/obj/machinery/vending/wallmed",
         "/obj/machinery/defibrillator_mount", "/obj/structure/mirror", "/obj/machinery/door_timer")
DECAL = ("/obj/effect/turf_decal", "/obj/effect/decal")
MARKER = ("/obj/effect/landmark", "/obj/effect/mapping_helpers", "/obj/docking_port", "/obj/machinery/navbeacon")
# what each kind is called in the report, in report order
KINDS = ["wall", "floor", "area", "door", "window", "furniture", "mount", "item", "decal", "marker", "network", "note"]
WORDS = {"wall": "walls", "floor": "floors", "area": "room borders", "door": "doors", "window": "windows",
         "furniture": "furniture", "mount": "wall fittings", "item": "loose items", "decal": "decals",
         "marker": "markers", "network": "pipes and cables", "note": "notes"}
# vars that only say where a sprite sits or carry noise between editors; a change in these alone is not an edit
POSITION_VARS = ("pixel_x", "pixel_y", "dir")


def kind(path):
    if path.startswith(NETWORK):
        return "network"
    if path.startswith(DOOR):
        return "door"
    if path.startswith(WINDOW):
        return "window"
    if path.startswith(MOUNT):
        return "mount"
    if path.startswith(DECAL):
        return "decal"
    if path.startswith(MARKER):
        return "marker"
    if path.startswith("/obj/item/paper"):
        return "item"
    if path.startswith("/obj/item"):
        return "item"
    return "furniture"


def short(path):
    """The last two parts of a type path: /obj/structure/table/reinforced -> table/reinforced."""
    parts = path.strip("/").split("/")
    return "/".join(parts[-2:]) if len(parts) > 2 else parts[-1]


def room_name(area_path):
    return area_path.replace("/area/", "") if area_path else "(no area)"


def is_wall(tile):
    return tile is not None and tile.tpath.startswith("/turf/closed")


def ident(atom):
    """What makes two atoms 'the same piece' when matching: path plus vars other than position."""
    return (atom.path, tuple(sorted((k, v) for k, v in atom.vars if k not in POSITION_VARS)))


def dir_of(atom):
    return atom.num("dir", 2)


def note_text(atom):
    parts = [atom.get(v) for v in ("name", "info", "desc")]
    return " | ".join(p.strip('"') for p in parts if p)


def diff(gen, edit, z=1, room_filter=None):
    edits = []
    net = defaultdict(Counter)  # room -> Counter(added/removed)
    removed, added = [], []  # (x, y, atom, room) for objs, before matching
    keys = sorted(set(k for k in gen.tiles if k[2] == z) | set(k for k in edit.tiles if k[2] == z))
    for x, y, _ in keys:
        a, b = gen.get(x, y, z), edit.get(x, y, z)
        room = room_name(a.apath if a else (b.apath if b else ""))
        if room_filter and room_filter not in room and room_filter not in room_name(b.apath if b else ""):
            continue
        if a is None or b is None:
            edits.append({"kind": "area", "action": "map size", "x": x, "y": y, "room": room})
            continue
        if a.apath != b.apath:
            edits.append({"kind": "area", "action": "moved border", "x": x, "y": y, "room": room,
                          "from": room_name(a.apath), "to": room_name(b.apath)})
        if a.tpath != b.tpath:
            wa, wb = is_wall(a), is_wall(b)
            if wa and not wb:
                act, k = "knocked out", "wall"
            elif wb and not wa:
                act, k = "built", "wall"
            elif wa and wb:
                act, k = "changed", "wall"
            else:
                act, k = "repainted", "floor"
            edits.append({"kind": k, "action": act, "x": x, "y": y, "room": room,
                          "from": a.tpath, "to": b.tpath})
        ca = Counter(ident(o) for o in a.objs)
        cb = Counter(ident(o) for o in b.objs)
        if ca == cb:
            # same pieces; only dirs or pixel offsets may differ
            for oa, ob in zip(sorted(a.objs, key=lambda o: o.text()), sorted(b.objs, key=lambda o: o.text())):
                if ident(oa) == ident(ob) and oa.text() != ob.text():
                    k = kind(oa.path)
                    if k == "network":
                        continue
                    act = "turned" if dir_of(oa) != dir_of(ob) else "re-hung" if k == "mount" else "nudged"
                    edits.append({"kind": k, "action": act, "x": x, "y": y, "room": room, "path": oa.path,
                                  "from": dir_of(oa), "to": dir_of(ob)})
            continue
        gone = ca - cb
        new = cb - ca
        for o in a.objs:
            if gone[ident(o)] > 0:
                gone[ident(o)] -= 1
                removed.append((x, y, o, room))
        for o in b.objs:
            if new[ident(o)] > 0:
                new[ident(o)] -= 1
                added.append((x, y, o, room_name(b.apath)))

    # moves and turns: pair each removed piece with the nearest added piece of the same identity
    by_ident = defaultdict(list)
    for i, (x, y, o, room) in enumerate(added):
        by_ident[ident(o)].append(i)
    used = set()
    for x, y, o, room in removed:
        k = kind(o.path)
        if k == "network":
            net[room]["removed"] += 1
            continue
        best, bd = None, None
        for i in by_ident.get(ident(o), ()):
            if i in used:
                continue
            ax, ay, ao, aroom = added[i]
            d = max(abs(ax - x), abs(ay - y))
            if d > MOVE_RANGE:
                continue
            score = (0 if aroom == room else 1, d)
            if bd is None or score < bd:
                best, bd = i, score
        if best is None:
            edits.append({"kind": k, "action": "deleted", "x": x, "y": y, "room": room, "path": o.path})
            continue
        used.add(best)
        ax, ay, ao, aroom = added[best]
        if (ax, ay) == (x, y):
            act = "turned" if dir_of(o) != dir_of(ao) else ("re-hung" if k == "mount" else "nudged")
            edits.append({"kind": k, "action": act, "x": x, "y": y, "room": room, "path": o.path,
                          "from": dir_of(o), "to": dir_of(ao)})
        else:
            e = {"kind": k, "action": "moved", "x": x, "y": y, "room": room, "path": o.path,
                 "to_x": ax, "to_y": ay, "dist": max(abs(ax - x), abs(ay - y))}
            if aroom != room:
                e["to_room"] = aroom
            if dir_of(o) != dir_of(ao):
                e["turned"] = [dir_of(o), dir_of(ao)]
            edits.append(e)
    for i, (x, y, o, room) in enumerate(added):
        if i in used:
            continue
        k = kind(o.path)
        if k == "network":
            net[room]["added"] += 1
            continue
        if o.path.startswith("/obj/item/paper") and note_text(o):
            edits.append({"kind": "note", "action": "note", "x": x, "y": y, "room": room, "text": note_text(o)})
            continue
        edits.append({"kind": k, "action": "added", "x": x, "y": y, "room": room, "path": o.path})
    for room, c in net.items():
        edits.append({"kind": "network", "action": "rerouted", "room": room,
                      "added": c["added"], "removed": c["removed"]})
    return edits


def room_sizes(m, z=1):
    """floor tiles per area (walls left out)."""
    c = Counter()
    for (x, y, zz), t in m.tiles.items():
        if zz == z and not is_wall(t) and t.apath:
            c[room_name(t.apath)] += 1
    return c


def report(edits, gen, edit, z=1):
    lines = []
    total = Counter(e["kind"] for e in edits)
    lines.append("Edits: %d  (%s)" % (len(edits), ", ".join("%s %d" % (WORDS[k], total[k]) for k in KINDS if total[k])))
    notes = [e for e in edits if e["kind"] == "note"]
    if notes:
        lines.append("")
        lines.append("Notes left on the map:")
        for e in notes:
            lines.append("  %s (%d,%d): %s" % (e["room"], e["x"], e["y"], e["text"]))
    sa, sb = room_sizes(gen, z), room_sizes(edit, z)
    rooms = defaultdict(list)
    for e in edits:
        if e["kind"] != "note":
            rooms[e["room"]].append(e)
    for room in sorted(rooms, key=lambda r: -len(rooms[r])):
        es = rooms[room]
        size = ""
        if sa[room] != sb[room]:
            size = "  floor %d -> %d tiles" % (sa[room], sb[room])
        lines.append("")
        lines.append("%s: %d edits%s" % (room, len(es), size))
        for k in KINDS:
            ks = [e for e in es if e["kind"] == k]
            if not ks:
                continue
            if k in ("wall", "floor", "area", "decal"):
                acts = Counter(e["action"] for e in ks)
                extra = ""
                if k == "area":
                    to = Counter(e.get("to") for e in ks if e.get("to"))
                    extra = " (to %s)" % ", ".join("%s %d" % kv for kv in to.most_common(4))
                if k == "decal":
                    paths = Counter(short(e["path"]) for e in ks if e.get("path"))
                    extra = " (%s)" % ", ".join("%s %d" % kv for kv in paths.most_common(4))
                lines.append("  %s: %s%s" % (WORDS[k], ", ".join("%s %d" % kv for kv in acts.most_common()), extra))
                continue
            if k == "network":
                for e in ks:
                    lines.append("  pipes and cables: %d pieces added, %d removed" % (e["added"], e["removed"]))
                continue
            for e in sorted(ks, key=lambda e: (e["action"], e.get("path", ""))):
                where = "(%d,%d)" % (e["x"], e["y"])
                if e["action"] == "moved":
                    where += " -> (%d,%d) %d tiles" % (e["to_x"], e["to_y"], e["dist"])
                    if e.get("to_room"):
                        where += " into " + e["to_room"]
                    if e.get("turned"):
                        where += ", turned %d -> %d" % tuple(e["turned"])
                elif e["action"] in ("turned", "re-hung", "nudged"):
                    where += " dir %s -> %s" % (e["from"], e["to"])
                lines.append("  %s %s %s %s" % (WORDS[k], e["action"], short(e["path"]), where))
    return "\n".join(lines) + "\n"


def spots(edits, join=4, least=4):
    """Edits grouped by place: tiles within `join` tiles of each other share a spot. Spots of fewer than `least` edits
    are left out. Returns [(x0, y0, x1, y1, [edits])], biggest first."""
    pts = defaultdict(list)
    for e in edits:
        if "x" in e:
            pts[(e["x"], e["y"])].append(e)
            if "to_x" in e:
                pts[(e["to_x"], e["to_y"])]
    seen, out = set(), []
    for start in pts:
        if start in seen:
            continue
        group, todo = [], [start]
        seen.add(start)
        while todo:
            p = todo.pop()
            group.append(p)
            for q in pts:
                if q not in seen and max(abs(q[0] - p[0]), abs(q[1] - p[1])) <= join:
                    seen.add(q)
                    todo.append(q)
        es = [e for p in group for e in pts[p]]
        if len(es) < least:
            continue
        xs, ys = [p[0] for p in group], [p[1] for p in group]
        out.append((min(xs), min(ys), max(xs), max(ys), es))
    return sorted(out, key=lambda s: -len(s[4]))


def pictures(gen_path, edit_path, edits, out, pad=4, most=20):
    """gen beside edit for each spot, in the game's sprites (forge/render.py): out/NN_<room>.png."""
    from forge import render
    os.makedirs(out, exist_ok=True)
    made = []
    for i, (x0, y0, x1, y1, es) in enumerate(spots(edits)[:most], 1):
        room = Counter(e["room"] for e in es).most_common(1)[0][0]
        reg = (max(1, x0 - pad), max(1, y0 - pad), x1 + pad, y1 + pad)
        a = render.render(gen_path, os.path.join(out, "_a.png"), region=reg)
        b = render.render(edit_path, os.path.join(out, "_b.png"), region=reg)
        name = os.path.join(out, "%02d_%s.png" % (i, room.replace("/", "_")))
        render.sheet([a, b], ["generator (%d,%d)-(%d,%d)" % reg, "your edit: %d changes" % len(es)], name,
                     title="%02d %s" % (i, room))
        made.append(name)
        print("%s  %s, %d changes" % (name, room, len(es)))
    for f in ("_a.png", "_b.png"):
        if os.path.exists(os.path.join(out, f)):
            os.remove(os.path.join(out, f))
    return made


def new_session(built, name):
    folder = os.path.join(SESSIONS, name)
    if os.path.exists(folder):
        sys.exit("session %s already exists: %s" % (name, folder))
    os.makedirs(folder)
    shutil.copyfile(built, os.path.join(folder, "gen.dmm"))
    shutil.copyfile(built, os.path.join(folder, "edit.dmm"))
    with open(os.path.join(folder, "source.txt"), "w") as f:
        f.write(os.path.abspath(built) + "\n")
    print("session: %s\nopen this in the editor: %s" % (folder, os.path.join(folder, "edit.dmm")))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("paths", nargs="*", help="session folder, or gen.dmm edit.dmm")
    ap.add_argument("--new", nargs=2, metavar=("BUILT", "NAME"), help="start a session from a built map")
    ap.add_argument("--out", help="where report.txt and edits.json go (default: the session folder)")
    ap.add_argument("--room", help="only areas whose path contains this text")
    ap.add_argument("--z", type=int, default=1)
    ap.add_argument("--pictures", action="store_true",
                    help="also render each spot of edits, generator beside edit, into data/previews/mapforge/feedback/<session>/")
    args = ap.parse_args(argv)
    if args.new:
        return new_session(*args.new)
    if len(args.paths) == 1:
        folder = args.paths[0]
        if not os.path.isdir(folder):
            folder = os.path.join(SESSIONS, folder)
        gen_path, edit_path = os.path.join(folder, "gen.dmm"), os.path.join(folder, "edit.dmm")
        out = args.out or folder
    elif len(args.paths) == 2:
        gen_path, edit_path = args.paths
        out = args.out or os.path.dirname(os.path.abspath(edit_path))
    else:
        ap.error("give a session folder, or gen.dmm and edit.dmm")
    gen, edit = dmm.read(gen_path), dmm.read(edit_path)
    edits = diff(gen, edit, args.z, args.room)
    text = report(edits, gen, edit, args.z)
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "report.txt"), "w") as f:
        f.write(text)
    with open(os.path.join(out, "edits.json"), "w") as f:
        json.dump({"gen": os.path.abspath(gen_path), "edit": os.path.abspath(edit_path), "edits": edits}, f, indent=1)
    sys.stdout.write(text)
    if args.pictures:
        name = os.path.basename(os.path.normpath(out))
        pictures(gen_path, edit_path, edits, os.path.join(ROOT, "data", "previews", "mapforge", "feedback", name))


if __name__ == "__main__":
    main()
