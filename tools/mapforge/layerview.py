#!/usr/bin/env python3
"""Layer viewer: one browser page per map where the station's layers switch on and off, and, for a generator build,
a pass timeline that steps through the map as each pass of gen/build.py left it.

    python tools/mapforge/layerview.py <map.dmm>                         # layers of one map
    python tools/mapforge/layerview.py <map.dmm> --snaps <dir>           # and the pass timeline of its build
    python tools/mapforge/layerview.py <map.dmm> --no-sprites --open     # quick: no dmm-tools renders; open the page

A build writes its pass frames when GEN_SNAP is set:
    GEN_SNAP=data/mapforge/snaps python tools/mapforge/gen/build.py --crew 100 --seed 7 --stage full
    -> data/mapforge/snaps/gen_hub_c100_s7/r<round>/<NN>_<pass>.dmm and kept.txt (the round the build kept);
    --snaps takes that build folder (data/mapforge/snaps/gen_hub_c100_s7) or one round folder.

Layers:
    sprites    the game's own sprites (SpacemanDMM's dmm-tools, forge/render.py "pretty")
    pipes      atmos pipes alone (dmm-tools pass only-pipenet), cables alone (only-powernet)
    plan       walls, glass, doors, floor, furniture and machines as flat colours
    areas      one colour a department group, area edges outlined
    doors      airlocks coloured by kind (command, security, engineering ...), dead ones crossed out
    air        supply vents (blue), scrubbers (red), air alarms (cyan A)
    power      APCs (white), SMES and terminals (yellow); the cable sprites are the "cables" layer
    disposals  disposal pipes (green), bins and outlets
    fixtures   fire alarms, light switches, lights, cameras, extinguisher cabinets
    walk       walking steps from the nearest hall (blue near, red far), floor no hall reaches (magenta)
    faults     what gen/audit.py and the pattern check (gen/learn/patterns.py) find, with a clickable list
The timeline replaces the plan layer with the chosen pass's plan, marks the tiles that pass changed, and charts the
fault counts after every pass, so a fault shows at the pass that made it.

Writes data/previews/mapforge/layerview/<name>/index.html (+ PNG layers and data.js). Sprite renders are cached by
the map's hash. Coordinates in the page are the game's (x right, y up), as in the .dmm.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import webbrowser
from collections import deque

HERE = os.path.dirname(os.path.abspath(__file__))
for p_ in (HERE, os.path.join(HERE, "gen"), os.path.join(HERE, "gen", "learn")):
    if p_ not in sys.path:
        sys.path.insert(0, p_)
from forge import dmm, parse  # noqa: E402

ROOT = parse.ROOT
OUT = os.path.join(ROOT, "data", "previews", "mapforge", "layerview")
TPX = 8          # semantic layers: pixels a tile (the page scales every layer to the same size)
GROUP_COL = {"command": (70, 110, 200), "security": (200, 60, 60), "medical": (90, 190, 220),
             "science": (170, 90, 200), "engineering": (230, 160, 40), "atmos": (60, 200, 160),
             "cargo": (160, 120, 70), "service": (120, 200, 80), "civic": (200, 200, 120), "dorms": (220, 130, 180),
             "ai": (40, 160, 90), "hall": (190, 190, 195), "arrivals": (235, 235, 240), "escape": (235, 235, 240),
             "maint": (110, 95, 75), "shuttle": (150, 150, 170), "solar": (90, 90, 120)}
DOOR_COL = {"command": (70, 110, 220), "security": (220, 50, 50), "engineering": (240, 160, 30),
            "atmos": (40, 200, 170), "medical": (220, 240, 250), "virology": (120, 220, 90),
            "research": (180, 90, 220), "science": (180, 90, 220), "mining": (150, 110, 60), "maintenance": (120, 90, 60),
            "external": (250, 230, 40), "vault": (60, 60, 60), "hatch": (120, 90, 60), "freezer": (200, 230, 255),
            "centcom": (40, 140, 60), "glass": (170, 200, 210), "public": (170, 200, 210)}
HALLS = ("hall", "arrivals", "escape")


# ------------------------------------------------------------------------------------------------ sprite layers
def _prep(src_text):
    text = src_text.replace("/turf/template_noop", "/turf/open/floor/plating")
    return re.sub(r"(= ?)FALSE\b", r"\g<1>0", re.sub(r"(= ?)TRUE\b", r"\g<1>1", text))


def dmm_layer(path, out_png, enable=None, scale=0.5):
    """A dmm-tools render that keeps transparency: enable = only-pipenet / only-powernet; None = the pretty render."""
    from forge import render as R
    from PIL import Image
    if enable is None:
        return R.render(path, out_png, scale=scale)
    tmp = tempfile.mkdtemp()
    try:
        src = os.path.join(tmp, "m.dmm")
        with open(src, "w", encoding="utf-8", newline="") as f:
            f.write(_prep(open(path, encoding="utf-8", errors="replace").read()))
        from forge import atmos as AT
        m = dmm.read(src)
        AT.render_prep(m)         # the pipe stubs and layer shifts the game draws at runtime
        dmm.write(m, src)
        cmd = [R.dmm_tools(), "-e", R.DME, "minimap", "-o", tmp, "--enable", enable,
               "--disable", "icon-smoothing-2016,hide-space", src]
        r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
        produced = os.path.join(tmp, "m-1.png")
        if not os.path.exists(produced):
            raise RuntimeError("dmm-tools failed:\n" + r.stdout[-2000:] + r.stderr[-2000:])
        img = Image.open(produced).convert("RGBA")
        if scale != 1.0:
            img = img.resize((int(img.width * scale), int(img.height * scale)), Image.LANCZOS)
        img.save(out_png)
        return out_png
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


# ------------------------------------------------------------------------------------------------ semantic layers
class Canvas:
    """An RGBA picture of the map at TPX pixels a tile; tile (x, y) of the game is drawn at column x-1, row maxy-y."""

    def __init__(self, m):
        from PIL import Image, ImageDraw
        self.m = m
        self.img = Image.new("RGBA", (m.maxx * TPX, m.maxy * TPX), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)

    def box(self, x, y):
        X, Y = (x - 1) * TPX, (self.m.maxy - y) * TPX
        return X, Y, X + TPX - 1, Y + TPX - 1

    def fill(self, x, y, col, inset=0):
        X1, Y1, X2, Y2 = self.box(x, y)
        self.d.rectangle([X1 + inset, Y1 + inset, X2 - inset, Y2 - inset], fill=col)

    def dot(self, x, y, col, r=None, outline=None):
        X1, Y1, X2, Y2 = self.box(x, y)
        r = r if r is not None else TPX // 3
        cx, cy = (X1 + X2) / 2, (Y1 + Y2) / 2
        self.d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col, outline=outline)

    def line_to(self, x, y, dx, dy, col, w=2):
        X1, Y1, X2, Y2 = self.box(x, y)
        cx, cy = (X1 + X2) / 2, (Y1 + Y2) / 2
        self.d.line([cx, cy, cx + dx * TPX, cy - dy * TPX], fill=col, width=w)

    def cross(self, x, y, col, w=2):
        X1, Y1, X2, Y2 = self.box(x, y)
        self.d.line([X1, Y1, X2, Y2], fill=col, width=w)
        self.d.line([X1, Y2, X2, Y1], fill=col, width=w)

    def ring(self, x, y, col, pad=2, w=2):
        X1, Y1, X2, Y2 = self.box(x, y)
        self.d.rectangle([X1 - pad, Y1 - pad, X2 + pad, Y2 + pad], outline=col, width=w)

    def save(self, path):
        self.img.save(path)
        return path


def _is(o, *pre):
    return o.path.startswith(pre)


def plan_layer(m, sm, path):
    c = Canvas(m)
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        k = sm.cls.get((x, y))
        if k == "S":
            if t.has("/obj/structure/lattice"):
                c.fill(x, y, (40, 44, 56, 255), inset=2)
            continue
        if k == "W":
            c.fill(x, y, (110, 200, 230, 255) if (x, y) in sm.glass else
                   ((52, 56, 66, 255) if "reinforced" in t.tpath else (78, 82, 94, 255)))
        elif k == "D":
            c.fill(x, y, (245, 205, 60, 255))
        else:
            plating = "plating" in t.tpath or "catwalk" in t.tpath
            c.fill(x, y, (128, 128, 134, 255) if plating else (176, 178, 184, 255))
            if (x, y) in sm.dense:
                c.fill(x, y, (60, 90, 140, 255), inset=1)
            elif (x, y) in sm.furn:
                c.fill(x, y, (150, 110, 70, 255), inset=2)
    return c.save(path)


def areas_layer(m, sm, path):
    c = Canvas(m)
    for (x, y), k in sm.cls.items():
        if k == "S":
            continue
        g = sm.group.get((x, y)) or ""
        col = GROUP_COL.get(g.split(":")[0], (140, 140, 140))
        c.fill(x, y, col + (120,))
    for (x, y), k in sm.cls.items():
        if k not in ("F", "D"):
            continue
        a = sm.area.get((x, y))
        X1, Y1, X2, Y2 = c.box(x, y)
        for dx, dy, seg in ((1, 0, (X2, Y1, X2, Y2)), (-1, 0, (X1, Y1, X1, Y2)), (0, 1, (X1, Y1, X2, Y1)),
                            (0, -1, (X1, Y2, X2, Y2))):
            q = (x + dx, y + dy)
            if sm.cls.get(q) in ("F", "D") and sm.area.get(q) != a:
                c.d.line(seg, fill=(255, 255, 255, 220), width=1)
    return c.save(path)


def door_kind(path):
    rest = path[len("/obj/machinery/door/airlock"):].strip("/")
    first = rest.split("/")[0] if rest else "public"
    return first or "public"


def doors_layer(m, path, dead):
    c = Canvas(m)
    deadset = {(x, y) for x, y, _ in dead}
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        for o in t.objs:
            if _is(o, "/obj/machinery/door/airlock"):
                k = door_kind(o.path)
                c.fill(x, y, DOOR_COL.get(k, (200, 200, 200)) + (255,))
                if o.get("req_access_txt") or o.get("req_one_access_txt"):
                    c.dot(x, y, (20, 20, 20, 255), r=1)
            elif _is(o, "/obj/machinery/door/window"):
                c.fill(x, y, (150, 220, 255, 200), inset=2)
            elif _is(o, "/obj/machinery/door/firedoor"):
                c.ring(x, y, (255, 120, 40, 200), pad=0, w=1)
            elif _is(o, "/obj/machinery/door/poddoor"):
                c.fill(x, y, (90, 90, 90, 220), inset=1)
        if (x, y) in deadset:
            c.cross(x, y, (255, 0, 0, 255), w=3)
    return c.save(path)


def air_layer(m, path):
    c = Canvas(m)
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        for o in t.objs:
            if "vent_pump" in o.path:
                c.dot(x, y, (60, 130, 255, 255))
            elif "vent_scrubber" in o.path:
                c.dot(x, y, (240, 70, 70, 255))
            elif _is(o, "/obj/machinery/airalarm"):
                c.fill(x, y, (60, 230, 230, 230), inset=2)
            elif _is(o, "/obj/machinery/atmospherics/components/unary/portables_connector", "/obj/machinery/portable_atmospherics"):
                c.ring(x, y, (60, 230, 230, 200), pad=0, w=1)
    return c.save(path)


def power_layer(m, path):
    c = Canvas(m)
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        for o in t.objs:
            if _is(o, "/obj/machinery/power/apc"):
                c.fill(x, y, (255, 255, 255, 255), inset=1)
                c.ring(x, y, (20, 20, 20, 255), pad=-1, w=1)
            elif _is(o, "/obj/machinery/power/smes"):
                c.fill(x, y, (250, 220, 40, 255))
            elif _is(o, "/obj/machinery/power/terminal"):
                c.fill(x, y, (250, 220, 40, 180), inset=2)
            elif _is(o, "/obj/machinery/power/solar", "/obj/machinery/power/tracker"):
                c.fill(x, y, (60, 80, 200, 200), inset=1)
    return c.save(path)


def disposals_layer(m, path):
    c = Canvas(m)
    G = (60, 210, 90, 255)
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        pipe = t.has("/obj/structure/disposalpipe")
        if pipe:
            c.dot(x, y, G, r=1)
            for dx, dy in parse.DIRS:
                q = m.get(x + dx, y + dy)
                if q is not None and q.has("/obj/structure/disposalpipe"):
                    c.line_to(x, y, dx * 0.5, dy * 0.5, G, w=2)
        if t.has("/obj/machinery/disposal/bin") or t.has("/obj/machinery/disposal/deliveryChute"):
            c.fill(x, y, (40, 160, 70, 255), inset=1)
        if t.has("/obj/structure/disposaloutlet"):
            c.ring(x, y, G, pad=0)
    return c.save(path)


def fixtures_layer(m, path):
    c = Canvas(m)
    for (x, y, z), t in m.tiles.items():
        if z != 1:
            continue
        for o in t.objs:
            if _is(o, "/obj/machinery/firealarm"):
                c.fill(x, y, (255, 60, 60, 230), inset=2)
            elif _is(o, "/obj/machinery/light_switch"):
                c.fill(x, y, (255, 255, 160, 230), inset=3)
            elif _is(o, "/obj/machinery/light") and not _is(o, "/obj/machinery/light_switch"):
                c.dot(x, y, (255, 250, 210, 230), r=1)
            elif _is(o, "/obj/machinery/camera"):
                c.dot(x, y, (200, 80, 255, 255), r=2)
            elif _is(o, "/obj/structure/extinguisher_cabinet"):
                c.fill(x, y, (255, 140, 0, 220), inset=3)
    return c.save(path)


def walk_steps(sm):
    """Steps from the nearest hall tile over floor and doors, around dense pieces; None for floor no hall reaches."""
    open_ = {p for p, k in sm.cls.items() if k in ("F", "D") and p not in sm.dense}
    dist = {}
    q = deque()
    for p in open_:
        if (sm.group.get(p) or "") in HALLS:
            dist[p] = 0
            q.append(p)
    while q:
        p = q.popleft()
        for dx, dy in parse.DIRS:
            n = (p[0] + dx, p[1] + dy)
            if n in open_ and n not in dist:
                dist[n] = dist[p] + 1
                q.append(n)
    return dist, open_


def walk_layer(m, sm, path):
    c = Canvas(m)
    dist, open_ = walk_steps(sm)
    far = max(dist.values()) if dist else 1
    for p in open_:
        g = sm.group.get(p) or ""
        if g in ("shuttle", "solar") or g.startswith("other:"):
            continue
        d = dist.get(p)
        if d is None:
            c.fill(p[0], p[1], (255, 0, 255, 200))
            continue
        f = min(1.0, d / max(20.0, far * 0.6))
        c.fill(p[0], p[1], (int(40 + 215 * f), int(120 * (1 - abs(f - 0.5) * 2)), int(255 * (1 - f)), 150))
    return c.save(path)


def faults_of(m):
    """[(x, y, kind, text)]: gen/audit.py findings that name a tile, and the pattern check's when it is there."""
    out = []
    try:
        import audit as AU
        for k, rows in AU.audit(m).items():
            for r in rows:
                if isinstance(r, (tuple, list)) and len(r) >= 2 and isinstance(r[0], int) and isinstance(r[1], int):
                    out.append((r[0], r[1], k, str(r[2]) if len(r) > 2 else ""))
    except Exception as e:      # noqa: BLE001  (a map the audit can't read still gets its other layers)
        out.append((1, 1, "audit_error", repr(e)[:200]))
    out += pattern_faults(m)
    return out


def pattern_faults(m):
    try:
        import patterns as PT
    except ImportError:
        return []
    return [(x, y, "pattern", why) for x, y, why in PT.faults(m)]


def shapes_of(sm):
    """The gate's whole-map shape checks as tiles: open maint (maint floor whose whole 3x3 is maint floor,
    forge/walk.py open_maint), halls 7+ wide (forge/size_budget.py hall_widths), dead-end tips (forge/walk.py stubs,
    length >= STUB_LEN): {kind: [(x, y)]}."""
    from forge import size_budget, walk
    mt = {p for p, g in sm.group.items() if g == "maint" and sm.cls.get(p) == "F"
          and "/solars" not in sm.area.get(p, "")}
    op = [p for p in mt if all((p[0] + dx, p[1] + dy) in mt for dx in (-1, 0, 1) for dy in (-1, 0, 1))]
    wide = [p for p, v in size_budget.hall_widths(sm).items() if v >= 7]
    st, _ = walk.stubs(sm)
    return {"open_maint": op, "wide_hall": wide, "dead_end": [p for p, ln in st if ln >= walk.STUB_LEN]}


SHAPE_COL = {"open_maint": (255, 150, 0, 170), "wide_hall": (255, 230, 0, 150), "dead_end": (0, 220, 255, 255)}


def shapes_layer(m, shapes, path):
    c = Canvas(m)
    for k in ("open_maint", "wide_hall"):
        for x, y in shapes[k]:
            c.fill(x, y, SHAPE_COL[k])
    for x, y in shapes["dead_end"]:
        c.ring(x, y, SHAPE_COL["dead_end"], pad=1, w=2)
    return c.save(path)


def quick_counts(m, sm=None):
    """Fault counts cheap enough to take after every pass of a build (the timeline's chart)."""
    import doorfix as DF
    import walls as WL
    import mounts as MN
    n = {"dead_door": len(DF.dead(m)), "diagonal": len(WL.corner_joins(m)), "stray_glass": len(WL.stray_glass(m)),
         "floating_mount": len(MN.floating(m))}
    try:
        sh = shapes_of(sm or parse.SemanticMap(m, ""))
        n.update({k: len(v) for k, v in sh.items()})
    except Exception:      # noqa: BLE001  (an early frame without halls still gets its other counts)
        pass
    pf = pattern_faults(m)
    if pf or _has_patterns():
        n["pattern"] = len(pf)
    return n, pf


def _has_patterns():
    try:
        import patterns  # noqa: F401
        return True
    except ImportError:
        return False


def faults_layer(m, faults, path):
    c = Canvas(m)
    for x, y, k, _ in faults:
        c.ring(x, y, (255, 40, 40, 255) if k != "pattern" else (255, 0, 200, 255), pad=2, w=2)
    return c.save(path)


def changes_layer(prev, cur, path):
    """The tiles whose contents differ between two frames (same size only)."""
    c = Canvas(cur)
    n = 0
    if prev is None or (prev.maxx, prev.maxy) != (cur.maxx, cur.maxy):
        return c.save(path), -1
    for pos, t in cur.tiles.items():
        if pos[2] != 1:
            continue
        o = prev.tiles.get(pos)
        if o is None or o.text() != t.text():
            c.fill(pos[0], pos[1], (255, 0, 255, 110))
            c.ring(pos[0], pos[1], (255, 0, 255, 255), pad=0, w=1)
            n += 1
    return c.save(path), n


# ------------------------------------------------------------------------------------------------ hover data
def short(path):
    for pre in ("/obj/machinery/", "/obj/structure/", "/obj/effect/", "/obj/item/", "/turf/open/floor/", "/turf/open/",
                "/turf/closed/", "/area/", "/obj/"):
        if path.startswith(pre):
            return path[len(pre):]
    return path


def hover_data(m):
    """Every distinct tile body once (area, turf, objects in short form), and per row the body index of each tile."""
    bodies, index, grid = [], {}, []
    for y in range(m.maxy, 0, -1):
        row = []
        for x in range(1, m.maxx + 1):
            t = m.get(x, y)
            if t is None:
                row.append(-1)
                continue
            key = t.text()
            if key not in index:
                objs = []
                for o in t.objs:
                    s = short(o.path)
                    extra = [("%s=%s" % (v, o.get(v))) for v in ("name", "req_access_txt", "req_one_access_txt", "dir")
                             if o.get(v) is not None]
                    objs.append(s + (" {" + ", ".join(extra) + "}" if extra else ""))
                index[key] = len(bodies)
                bodies.append([short(t.apath), short(t.tpath), objs])
            row.append(index[key])
        grid.append(row)
    return bodies, grid


# ------------------------------------------------------------------------------------------------ frames
def frame_dirs(snaps):
    """The round folder to show: snaps itself if it holds frames, else kept.txt's round, else the last round."""
    if any(f.endswith(".dmm") for f in os.listdir(snaps)):
        return snaps
    kept = os.path.join(snaps, "kept.txt")
    if os.path.exists(kept):
        r = open(kept).read().strip()
        if os.path.isdir(os.path.join(snaps, r)):
            return os.path.join(snaps, r)
    rounds = sorted(d for d in os.listdir(snaps) if d.startswith("r") and os.path.isdir(os.path.join(snaps, d)))
    if not rounds:
        raise SystemExit("no frames in %s" % snaps)
    return os.path.join(snaps, rounds[-1])


def build_frames(rdir, out, log=print):
    frames = []
    prev = None
    files = sorted(f for f in os.listdir(rdir) if f.endswith(".dmm"))
    for i, f in enumerate(files):
        label = f[:-4].split("_", 1)[1] if "_" in f else f[:-4]
        m = dmm.read(os.path.join(rdir, f))
        sm = parse.SemanticMap(m, label)
        plan = plan_layer(m, sm, os.path.join(out, "frame_%02d_plan.png" % i))
        _, nchg = changes_layer(prev, m, os.path.join(out, "frame_%02d_changes.png" % i))
        counts, pf = quick_counts(m, sm)
        fl = faults_layer(m, list(pf) +
                          [(x, y, "dead_door", w) for x, y, w in __import__("doorfix").dead(m)],
                          os.path.join(out, "frame_%02d_faults.png" % i))
        frames.append(dict(i=i, label=label, w=m.maxx, h=m.maxy, changed=nchg, counts=counts,
                           plan=os.path.basename(plan), changes="frame_%02d_changes.png" % i,
                           faults=os.path.basename(fl)))
        log("frame %2d %-16s changed %5s  %s" % (i, label, nchg if nchg >= 0 else "size", counts))
        prev = m
    return frames


# ------------------------------------------------------------------------------------------------ the page
def make(path, out=None, snaps=None, sprites=True, scale=0.5, log=print):
    from PIL import Image  # noqa: F401  (fail early without Pillow)
    name = os.path.splitext(os.path.basename(path))[0]
    out = out or os.path.join(OUT, name)
    os.makedirs(out, exist_ok=True)
    t0 = time.time()
    m = dmm.read(path)
    sm = parse.SemanticMap(m, name)
    digest = hashlib.sha1(open(path, "rb").read()).hexdigest()[:16]
    layers = []

    def add(key, title, fname, on, group, pixelated=True, opacity=1.0):
        layers.append(dict(key=key, title=title, src=fname, on=on, group=group, pixelated=pixelated,
                           opacity=opacity))

    if sprites:
        for key, title, enable in (("sprites", "sprites", None), ("pipes", "atmos pipes", "only-pipenet"),
                                   ("cables", "cables", "only-powernet")):
            fname = "%s_%s_%s.png" % (key, digest, str(scale).replace(".", ""))
            if not os.path.exists(os.path.join(out, fname)):
                t = time.time()
                dmm_layer(path, os.path.join(out, fname), enable=enable, scale=scale)
                log("%s rendered in %.0f s" % (key, time.time() - t))
            add(key, title, fname, key == "sprites", "sprites", pixelated=False)
    dead = __import__("doorfix").dead(m)
    add("plan", "plan", os.path.basename(plan_layer(m, sm, os.path.join(out, "plan.png"))), not sprites, "map")
    add("areas", "areas", os.path.basename(areas_layer(m, sm, os.path.join(out, "areas.png"))), False, "map",
        opacity=0.8)
    add("doors", "doors", os.path.basename(doors_layer(m, os.path.join(out, "doors.png"), dead)), False, "map")
    add("air", "vents, scrubbers, alarms", os.path.basename(air_layer(m, os.path.join(out, "air.png"))), False,
        "networks")
    add("power", "APCs, SMES", os.path.basename(power_layer(m, os.path.join(out, "power.png"))), False, "networks")
    add("disposals", "disposals", os.path.basename(disposals_layer(m, os.path.join(out, "disposals.png"))), False,
        "networks")
    add("fixtures", "alarms, switches, lights, cameras",
        os.path.basename(fixtures_layer(m, os.path.join(out, "fixtures.png"))), False, "networks")
    add("walk", "steps from the halls", os.path.basename(walk_layer(m, sm, os.path.join(out, "walk.png"))), False,
        "checks", opacity=0.85)
    add("shapes", "open maint, 7+ wide halls, dead ends",
        os.path.basename(shapes_layer(m, shapes_of(sm), os.path.join(out, "shapes.png"))), False, "checks")
    t = time.time()
    faults = faults_of(m)
    log("faults: %d (%.0f s)" % (len(faults), time.time() - t))
    add("faults", "faults", os.path.basename(faults_layer(m, faults, os.path.join(out, "faults.png"))), True,
        "checks")
    frames = []
    if snaps:
        rdir = frame_dirs(snaps)
        frames = build_frames(rdir, out, log)
    bodies, grid = hover_data(m)
    data = dict(name=name, map=os.path.relpath(path, ROOT).replace("\\", "/"), w=m.maxx, h=m.maxy, layers=layers,
                faults=[dict(x=x, y=y, kind=k, text=s) for x, y, k, s in faults], frames=frames,
                bodies=bodies, grid=grid, made=time.strftime("%Y-%m-%d %H:%M"))
    with open(os.path.join(out, "data.js"), "w", encoding="utf-8") as f:
        f.write("window.LV = ")
        json.dump(data, f, separators=(",", ":"))
        f.write(";\n")
    shutil.copy(os.path.join(HERE, "layerview.html"), os.path.join(out, "index.html"))
    log("page: %s (%.0f s)" % (os.path.relpath(os.path.join(out, "index.html"), ROOT), time.time() - t0))
    return os.path.join(out, "index.html")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("map")
    ap.add_argument("--snaps", help="a build's GEN_SNAP folder (or one round folder) for the pass timeline")
    ap.add_argument("--out")
    ap.add_argument("--scale", type=float, default=0.5, help="sprite layers' scale (1.0 = 32 px a tile)")
    ap.add_argument("--no-sprites", action="store_true", help="skip the dmm-tools renders (seconds, not a minute)")
    ap.add_argument("--open", action="store_true")
    a = ap.parse_args(argv)
    page = make(a.map, a.out, a.snaps, not a.no_sprites, a.scale)
    if a.open:
        webbrowser.open("file:///" + page.replace("\\", "/"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
