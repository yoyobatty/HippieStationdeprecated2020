#!/usr/bin/env python3
"""Draws and measures a Lavaland dump made by tools/lavaland_gen/run.sh (data/lavaland_gen/<tag>_s<seed>/).

    python tools/lavaland_gen/render.py data/lavaland_gen/before_s1 [more dumps...] [--out data/previews/x.png] [--sprites]

For each dump: a map picture (one pixel block per tile, colours below; fauna, tendrils, megafauna, ruins and docks marked)
and a stats block: how much of the open ground a miner reaches on foot from the mining dock, ore that's exposed to it, fauna,
tendrils, megafauna (and how far from the dock), ruins (and how far apart). With several dumps, the pictures go side by side
and the stats print as a table. --sprites also renders lavaland.dmm (DMM=1 runs) with the game's own sprites through
SpacemanDMM's dmm-tools (tools/mapviewer's cached copy), scaled down. Pillow is the only dependency.
"""
import argparse
import os
import subprocess
import sys
from collections import Counter, deque

from PIL import Image, ImageDraw

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

# grid.txt legend (lavaland_dump.dm lavaland_dump_char)
COLOURS = {
    "#": (62, 52, 50),     # rock, no ore
    ".": (128, 104, 88),   # open ground (basalt and other floor)
    ",": (150, 140, 130),  # ash ground
    "~": (230, 92, 20),    # lava
    "c": (10, 10, 14),     # chasm
    "w": (40, 90, 170),    # water
    "W": (25, 25, 30),     # indestructible / built walls
    "B": (90, 150, 200),   # the mining base and labour camp
    "R": (170, 120, 200),  # ruin footprint
    "i": (150, 150, 160), "s": (200, 200, 215), "g": (230, 190, 40), "p": (200, 60, 200), "u": (60, 200, 60),
    "t": (110, 170, 200), "d": (120, 240, 250), "b": (40, 60, 240), "n": (250, 250, 0), "x": (220, 40, 40), "o": (255, 255, 255),
}
ORE = set("isgputdbnxo")
OPEN = set(".,BR")  # walkable without digging (ruin tiles count: most ruins are open inside; walls there are minor)
SCALE = 3


def load(dump):
    rows = open(os.path.join(dump, "grid.txt")).read().split("\n")
    h = len(rows)
    grid = {}
    for r, row in enumerate(rows):
        y = h - r
        for x, ch in enumerate(row, 1):
            grid[(x, y)] = ch
    things = []
    path = os.path.join(dump, "things.txt")
    if os.path.exists(path):
        for line in open(path).read().split("\n"):
            parts = line.split(" ")
            if len(parts) == 4:
                things.append((parts[0], parts[1], int(parts[2]), int(parts[3])))
    info = open(os.path.join(dump, "info.txt")).read().split("\n") if os.path.exists(os.path.join(dump, "info.txt")) else []
    return grid, things, info, len(rows[0]), h


def stats(grid, things, w, h):
    s = {}
    dock = next(((x, y) for k, t, x, y in things if k == "D" and t == "mining_away"), None)
    reach = set()
    if dock:
        q = deque([dock])
        reach.add(dock)
        while q:
            x, y = q.popleft()
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                n = (x + dx, y + dy)
                if n not in reach and grid.get(n) in OPEN:
                    reach.add(n)
                    q.append(n)
    c = Counter(grid.values())
    s["open tiles"] = c["."] + c[","]
    s["reached on foot"] = sum(1 for t in reach if grid[t] in ".,")
    s["lava tiles"] = c["~"]
    s["ore tiles"] = sum(c[k] for k in ORE)
    exposed = 0
    exposed_near = 0
    for (x, y), ch in grid.items():
        if ch in ORE and ch != "x":
            if any((x + dx, y + dy) in reach for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                exposed += 1
                if dock and max(abs(x - dock[0]), abs(y - dock[1])) <= 45:
                    exposed_near += 1
    s["ore on a reached wall"] = exposed
    s["  of it within 45 of dock"] = exposed_near
    s["rare ore tiles (d,b,u)"] = c["d"] + c["b"] + c["u"]
    kinds = Counter(k for k, *_ in things)
    lava_mobs = [t for t in things if t[0] == "m" and "/asteroid/" in t[1]]
    s["fauna"] = len(lava_mobs)
    s["tendrils"] = kinds["T"]
    s["flora"] = kinds["f"]
    megas = [t for t in things if t[0] == "M"]
    s["megafauna"] = len(megas)
    if dock and megas:
        s["nearest megafauna to dock"] = min(max(abs(x - dock[0]), abs(y - dock[1])) for _, _, x, y in megas)
    ruins = [t for t in things if t[0] == "R"]
    s["ruins"] = len(ruins)
    if len(ruins) > 1:
        nn = []
        for a in ruins:
            nn.append(min(max(abs(a[2] - b[2]), abs(a[3] - b[3])) for b in ruins if b is not a))
        s["ruin nearest-neighbour (mean)"] = round(sum(nn) / len(nn), 1)
    for line in []:
        pass
    return s


def picture(grid, things, w, h, title):
    img = Image.new("RGB", (w * SCALE, h * SCALE + 14), (0, 0, 0))
    px = img.load()
    for (x, y), ch in grid.items():
        col = COLOURS.get(ch, (255, 0, 255))
        for i in range(SCALE):
            for j in range(SCALE):
                px[(x - 1) * SCALE + i, (h - y) * SCALE + j + 14] = col
    d = ImageDraw.Draw(img)

    def at(x, y):
        return (x - 1) * SCALE + SCALE // 2, (h - y) * SCALE + 14 + SCALE // 2

    for k, t, x, y in things:
        cx, cy = at(x, y)
        if k == "m" and "/asteroid/" in t:
            d.rectangle([cx - 2, cy - 2, cx + 2, cy + 2], fill=(255, 255, 255))
        elif k == "T":
            d.polygon([(cx, cy - 6), (cx - 5, cy + 4), (cx + 5, cy + 4)], fill=(255, 40, 40), outline=(0, 0, 0))
        elif k == "M":
            d.ellipse([cx - 7, cy - 7, cx + 7, cy + 7], fill=(255, 0, 0), outline=(255, 255, 255), width=2)
        elif k == "D" and t == "mining_away":
            d.rectangle([cx - 6, cy - 6, cx + 6, cy + 6], outline=(0, 255, 255), width=2)
        elif k == "R":
            d.text((cx - 3, cy - 5), "R", fill=(255, 255, 255))
    d.text((4, 1), title, fill=(255, 255, 255))
    return img


def sprites(dump, out_png):
    dmm = os.path.join(dump, "lavaland.dmm")
    tool = os.path.join(ROOT, "tools", "mapviewer", ".cache", "dmm-tools.exe")
    if not (os.path.exists(dmm) and os.path.exists(tool)):
        print("no lavaland.dmm (run with DMM=1) or no dmm-tools (run tools/mapviewer once)")
        return
    outdir = os.path.join(dump, "sprites")
    os.makedirs(outdir, exist_ok=True)
    subprocess.run([tool, "-e", os.path.join(ROOT, "hippiestation.dme"), "minimap", "-o", outdir,
                    "--disable", "icon-smoothing-2016,hide-space,hide-invisible,random,spawners", dmm],
                   check=False, stdout=subprocess.DEVNULL)
    pngs = [f for f in os.listdir(outdir) if f.endswith(".png")]
    if not pngs:
        print("dmm-tools made nothing")
        return
    full = Image.open(os.path.join(outdir, pngs[0]))
    full.thumbnail((2040, 2040), Image.LANCZOS)
    full.save(out_png)
    print("sprites:", out_png)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dumps", nargs="+")
    ap.add_argument("--out", default=None)
    ap.add_argument("--sprites", action="store_true")
    a = ap.parse_args()
    pics, table = [], []
    for dump in a.dumps:
        grid, things, info, w, h = load(dump)
        s = stats(grid, things, w, h)
        table.append((os.path.basename(dump.rstrip("/\\")), s))
        pics.append(picture(grid, things, w, h, os.path.basename(dump.rstrip("/\\"))))
        for line in info:
            if line.startswith("gen "):
                print(os.path.basename(dump), line)
        if a.sprites:
            sprites(dump, os.path.join(dump, "sprites.png"))
    keys = list(table[0][1].keys())
    for _, s in table[1:]:
        keys += [k for k in s if k not in keys]
    print("%-30s" % "" + "".join("%14s" % n[-14:] for n, _ in table))
    for k in keys:
        print("%-30s" % k + "".join("%14s" % s.get(k, "-") for _, s in table))
    out = a.out or os.path.join(a.dumps[0], "map.png")
    sheet = Image.new("RGB", (sum(p.width for p in pics) + 8 * (len(pics) - 1), max(p.height for p in pics)), (0, 0, 0))
    x = 0
    for p in pics:
        sheet.paste(p, (x, 0))
        x += p.width + 8
    sheet.save(out)
    print("picture:", out)


if __name__ == "__main__":
    main()
