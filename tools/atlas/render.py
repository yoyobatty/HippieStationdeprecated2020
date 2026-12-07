"""Draws what the atlas (foundation/atlas.dm) makes of a level, from the dump tools/atlas/run.sh writes.

    python tools/atlas/render.py <map> [z] [--scale N] [--crop x1,y1,x2,y2]

Reads data/atlas/<map>_z<z>.txt (every level dumped if z is left out) and writes data/previews/atlas_<map>_z<z>.png:
  each space (floor you can walk round without opening a door) in a colour of its own, walls dark grey, space black,
  doors white (a door to space: red; the doors of a cycling airlock: orange; a door a cycling console works: yellow),
  windoors as a white bar on the side they shut. A tile the atlas never looked at is magenta.
"""
import colorsys
import glob
import os
import re
import sys

from PIL import Image, ImageDraw


def space_colour(n):
    if n <= 0:
        return (200, 200, 200)
    h = (n * 0.618033988749895) % 1.0
    s = 0.45 + 0.3 * ((n * 7) % 3) / 2
    v = 0.75 + 0.2 * ((n * 13) % 2)
    r, g, b = colorsys.hsv_to_rgb(h, s, v)
    return (int(r * 255), int(g * 255), int(b * 255))


def load(path):
    lines = open(path, encoding='utf-8').read().split('\n')
    maxx, maxy, z = map(int, lines[0].split())
    kinds = lines[1:1 + maxy]
    ids = [list(map(int, row.split())) for row in lines[1 + maxy:1 + 2 * maxy]]
    doors = []
    for line in lines[1 + 2 * maxy:]:
        p = line.split()
        if p and p[0] == 'door':
            doors.append(tuple(int(v) for v in p[1:]))
    return maxx, maxy, z, kinds, ids, doors


def render(path, out, scale, crop):
    maxx, maxy, z, kinds, ids, doors = load(path)
    x1, y1, x2, y2 = crop or (1, 1, maxx, maxy)
    # find the drawn part: what isn't space, plus a margin
    if not crop:
        xs, ys = [], []
        for row_i, row in enumerate(kinds):
            y = maxy - row_i
            for x, ch in enumerate(row, 1):
                if ch not in ' ?':
                    xs.append(x)
                    ys.append(y)
        if xs:
            x1, x2 = max(1, min(xs) - 3), min(maxx, max(xs) + 3)
            y1, y2 = max(1, min(ys) - 3), min(maxy, max(ys) + 3)
    w, h = (x2 - x1 + 1) * scale, (y2 - y1 + 1) * scale
    img = Image.new('RGB', (w, h), (0, 0, 0))
    px = img.load()
    for y in range(y1, y2 + 1):
        row = kinds[maxy - y]
        idrow = ids[maxy - y]
        for x in range(x1, x2 + 1):
            ch = row[x - 1]
            if ch == '#':
                c = (55, 55, 60)
            elif ch == ' ':
                c = (0, 0, 0)
            elif ch == '?':
                c = (255, 0, 255)
            elif ch == 'D':
                c = (255, 255, 255)
            elif ch == 't':
                c = (110, 95, 80)
            else:
                c = space_colour(idrow[x - 1])
            ox, oy = (x - x1) * scale, (y2 - y) * scale
            for dx in range(scale):
                for dy in range(scale):
                    px[ox + dx, oy + dy] = c
    draw = ImageDraw.Draw(img)
    for x, y, edge, outside, pair, cycled, has_b in doors:
        if not (x1 <= x <= x2 and y1 <= y <= y2):
            continue
        ox, oy = (x - x1) * scale, (y2 - y) * scale
        colour = (255, 255, 255)
        if outside:
            colour = (230, 40, 40)
        if pair:
            colour = (255, 150, 0)
        if cycled:
            colour = (255, 230, 0)
        if edge:
            t = max(1, scale // 4)
            box = {1: (ox, oy, ox + scale - 1, oy + t - 1), 2: (ox, oy + scale - t, ox + scale - 1, oy + scale - 1),
                   4: (ox + scale - t, oy, ox + scale - 1, oy + scale - 1), 8: (ox, oy, ox + t - 1, oy + scale - 1)}.get(edge)
            if box:
                draw.rectangle(box, fill=colour)
        else:
            draw.rectangle((ox, oy, ox + scale - 1, oy + scale - 1), fill=colour)
            if not has_b and not outside:
                draw.line((ox, oy, ox + scale - 1, oy + scale - 1), fill=(120, 120, 120))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out)
    print('%s: %dx%d tiles (%d,%d)-(%d,%d), %d doorways' % (out, x2 - x1 + 1, y2 - y1 + 1, x1, y1, x2, y2, len(doors)))


def main():
    args = sys.argv[1:]
    scale = 4
    crop = None
    if '--scale' in args:
        i = args.index('--scale')
        scale = int(args[i + 1])
        del args[i:i + 2]
    if '--crop' in args:
        i = args.index('--crop')
        crop = tuple(int(v) for v in args[i + 1].split(','))
        del args[i:i + 2]
    root = os.path.join(os.path.dirname(__file__), '..', '..')
    m = args[0]
    paths = sorted(glob.glob(os.path.join(root, 'data', 'atlas', '%s_z*.txt' % m)))
    if len(args) > 1:
        paths = [p for p in paths if re.search(r'_z%s\.txt$' % args[1], p)]
    for p in paths:
        z = re.search(r'_z(\d+)\.txt$', p).group(1)
        suffix = '' if not crop else '_%d_%d' % crop[:2]
        render(p, os.path.join(root, 'data', 'previews', 'atlas_%s_z%s%s.png' % (m, z, suffix)), scale, crop)


if __name__ == '__main__':
    main()
