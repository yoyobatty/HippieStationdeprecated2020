#!/usr/bin/env python3
"""Pictures of a place_atoms.py plan on its map: the region before and after, and the after with the plan's pipes drawn over it in
their networks' colours and its machines numbered, with a legend. For showing a plumbing job to someone who won't open the DMM:
hidden pipes are under floors and walls in a plain render, and heat exchange pipes are thin dark lines.

  python tools/mapforge/plan_overlay.py <plan.py> [--region x1,y1,x2,y2] [--before old.dmm] [--map map.dmm] [--out name]

Coordinates are place_atoms.py's (the game's: x right, y up, z 1). The map is the one the plan was applied to (place_atoms.py
--apply, the Hippie map by default); --before is the map without it, e.g. git show HEAD:<map> > old.dmm. Without --before there's
no before picture. Besides PLACE/REPLACE/REMOVE, the plan may define:

  REGION = (x1, y1, x2, y2)                  the region, when --region isn't given
  TITLE = '...'                              the sheet's title
  LABELS = {(x, y): 'heat pump', ...}        names for its machines and canisters in the legend (else the type's last word);
                                             (x, y, 'canister') or (x, y, 'machine') tells two on one tile apart
  NETWORK_NAMES = {'cyan': 'chilled loop'}   names for its networks' colours (forge/atmos.py PIPE_COLORS keys) in the legend

How a network is coloured: the plan's pipes are joined into networks by forge/atmos.py's join rules (machines split networks,
as in the game), and each takes the colour of a coloured pipe in it (cyan, orange, supply, scrubbers...), or failing that the
colour of the network across a machine it joins (a radiator behind a valve). Heat exchange pipes take
their network's colour with a white dash down the middle. A machine is a numbered box with stubs in the colours of the networks it
joins. Replaced atoms are drawn like the rest and marked R.

Writes data/previews/mapforge/<out>_{before,after,plan,sheet}.png (out defaults to the plan's file name) and prints the paths.
"""
import argparse
import importlib.util
import os
import sys

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from forge import atmos, dmm, render  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
DEFAULT_MAP = os.path.join(ROOT, '_maps', 'map_files', 'HippieStation', 'hippiestation.dmm')
OUT_DIR = os.path.join(ROOT, 'data', 'previews', 'mapforge')
TILE = 32
SCALE = 2
KIND_COLORS = {'supply': 'supply', 'scrubbers': 'scrubbers'}
FALLBACK = '#d0d0d0'


def load_plan(path):
    spec = importlib.util.spec_from_file_location('plan', path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def color_key(a):
    """The PIPE_COLORS key of a pipe's own colour, or None (heat exchange pipes, junctions, uncoloured pipes)."""
    if '/pipe/' not in a.path:
        return None
    parts = a.path.split('/')
    for c in atmos.PIPE_COLORS:
        if c in parts:
            return c
    return KIND_COLORS.get(atmos.kind(a))


def plan_atoms(mod):
    """[(x, y, Atom, replaced)] for every atom the plan adds or swaps in."""
    out = [(x, y, dmm.Atom(p, v), False) for x, y, p, v in getattr(mod, 'PLACE', [])]
    out += [(x, y, dmm.Atom(p, v), True) for x, y, _old, p, v in getattr(mod, 'REPLACE', [])]
    return out


def networks(items, m):
    """Each plan pipe's network colour key: pipes joined to pipes (machines don't carry a network across), coloured by any
    coloured pipe among them, or by a map pipe they join at the edge of the plan."""
    pipes = [(x, y, a) for x, y, a, _r in items if '/pipe/' in a.path and atmos.mask(a)]
    at = {}
    for i, (x, y, a) in enumerate(pipes):
        at.setdefault((x, y), []).append(i)
    parent = list(range(len(pipes)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for i, (x, y, a) in enumerate(pipes):
        for d, (dx, dy) in atmos.DELTA.items():
            for j in at.get((x + dx, y + dy), []):
                if atmos.joins(a, pipes[j][2], d):
                    parent[find(i)] = find(j)
    colour = {}
    for i, (x, y, a) in enumerate(pipes):
        k = color_key(a)
        if k and find(i) not in colour:
            colour[find(i)] = k
    # a network with no coloured pipe of its own: the colour of a map pipe it joins
    for i, (x, y, a) in enumerate(pipes):
        if find(i) in colour:
            continue
        for d, (dx, dy) in atmos.DELTA.items():
            for b in atmos.atoms(m.get(x + dx, y + dy)):
                if '/pipe/' in b.path and atmos.joins(a, b, d) and color_key(b):
                    colour[find(i)] = color_key(b)
    # still none (heat exchange pipes and junctions only, past a valve): the colour of the network across a plan machine it joins,
    # so a radiator behind a valve is drawn as its loop's
    machines = [(x, y, a) for x, y, a, _r in items if '/pipe/' not in a.path and atmos.mask(a)]
    for _pass in range(2):
        for i, (x, y, a) in enumerate(pipes):
            if find(i) in colour:
                continue
            for d, (dx, dy) in atmos.DELTA.items():
                for mx, my, mach in machines:
                    if (mx, my) != (x + dx, y + dy) or not atmos.joins(a, mach, d):
                        continue
                    for d2, (ex, ey) in atmos.DELTA.items():
                        if d2 == atmos.OPP[d] or not atmos.mask(mach) & d2:
                            continue
                        for j in at.get((mx + ex, my + ey), []):
                            if atmos.joins(mach, pipes[j][2], d2) and find(j) in colour:
                                colour.setdefault(find(i), colour[find(j)])
    return {id(a): colour.get(find(i)) for i, (x, y, a) in enumerate(pipes)}


def neighbour_colour(x, y, a, d, items, net, m):
    """The colour key of whatever a machine's side d joins: a plan pipe's network, or a map pipe's own colour."""
    dx, dy = atmos.DELTA[d]
    for bx, by, b, _r in items:
        if (bx, by) == (x + dx, y + dy) and '/pipe/' in b.path and atmos.joins(a, b, d):
            return net.get(id(b))
    for b in atmos.atoms(m.get(x + dx, y + dy)):
        if '/pipe/' in b.path and atmos.joins(a, b, d):
            return color_key(b)
    return None


def hexrgb(key):
    h = atmos.PIPE_COLORS.get(key, FALLBACK) if key else FALLBACK
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def draw_plan(base, items, m, region, labels, network_names):
    x1, y1, x2, y2 = region
    img = base.resize((base.width * SCALE, base.height * SCALE), Image.NEAREST).convert('RGB')
    # dim the render so the plan stands out
    img = Image.blend(img, Image.new('RGB', img.size, (0, 0, 0)), 0.45)
    d = ImageDraw.Draw(img)
    t = TILE * SCALE
    net = networks(items, m)

    def centre(x, y, a):
        off = (atmos.layer(a) - 2) * 5 * SCALE      # the game draws layers 1 and 3 shifted (PIPING_LAYER_P_X/Y)
        return ((x - x1) * t + t // 2 + off, (y2 - y) * t + t // 2 - off)

    def edge(cx, cy, dirn):
        dx, dy = atmos.DELTA[dirn]
        return (cx + dx * t // 2, cy - dy * t // 2)

    def inside(x, y):
        return x1 <= x <= x2 and y1 <= y <= y2

    used = []
    # pipes first
    for x, y, a, replaced in items:
        if '/pipe/' not in a.path or not inside(x, y):
            continue
        key = net.get(id(a))
        rgb = hexrgb(key)
        used.append(key)
        cx, cy = centre(x, y, a)
        for dirn in (1, 2, 4, 8):
            if atmos.mask(a) & dirn:
                ex, ey = edge(cx, cy, dirn)
                d.line([(cx, cy), (ex, ey)], fill=rgb, width=7 * SCALE // 2)
                if 'heat_exchanging' in a.path and not ('/junction' in a.path and dirn != a.num('dir', 2)):
                    # dashes: heat exchange pipe
                    n = 4
                    for k in range(0, n, 2):
                        p0 = (cx + (ex - cx) * k / n, cy + (ey - cy) * k / n)
                        p1 = (cx + (ex - cx) * (k + 1) / n, cy + (ey - cy) * (k + 1) / n)
                        d.line([p0, p1], fill=(255, 255, 255), width=SCALE)
        d.ellipse([cx - 3 * SCALE, cy - 3 * SCALE, cx + 3 * SCALE, cy + 3 * SCALE], fill=rgb)
        if replaced:
            d.text((cx + 4 * SCALE, cy - 9 * SCALE), 'R', fill=(255, 255, 255))
    # then machines and canisters, numbered
    legend = []
    n = 0
    for x, y, a, replaced in items:
        if '/pipe/' in a.path or not inside(x, y):
            continue
        machine = a.path.startswith(atmos.PREFIX)
        portable = a.path.startswith('/obj/machinery/portable_atmospherics')
        if not (machine or portable):
            continue
        n += 1
        cx, cy = centre(x, y, a) if machine else ((x - x1) * t + t // 2, (y2 - y) * t + t // 2)
        if machine:
            for dirn in (1, 2, 4, 8):
                if atmos.mask(a) & dirn:
                    key = neighbour_colour(x, y, a, dirn, items, net, m)
                    used.append(key)
                    ex, ey = edge(cx, cy, dirn)
                    d.line([(cx, cy), (ex, ey)], fill=hexrgb(key), width=7 * SCALE // 2)
            r = 10 * SCALE
            d.rectangle([cx - r, cy - r, cx + r, cy + r], fill=(20, 22, 28), outline=(255, 255, 255), width=SCALE)
        else:
            r = 9 * SCALE
            cx += 6 * SCALE
            cy += 6 * SCALE
            d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(60, 20, 20), outline=(255, 210, 210), width=SCALE)
        d.text((cx - 4 * SCALE + (0 if n < 10 else -3 * SCALE), cy - 6 * SCALE), str(n), fill=(255, 255, 255))
        words = [w for w in a.path.split('/') if w and not w.startswith('layer') and w not in ('on', 'visible', 'hidden')]
        name = labels.get((x, y, 'canister' if portable else 'machine')) or labels.get((x, y)) or words[-1]
        legend.append('%d  %s  (%d,%d)%s' % (n, name, x, y, '  [replaced]' if replaced else ''))
    # the legend panel
    nets = []
    for k in used:
        if k not in nets:
            nets.append(k)
    lines = len(nets) + len(legend) + 4
    panel = Image.new('RGB', (520, max(img.height, 28 * lines + 40)), (24, 26, 32))
    pd = ImageDraw.Draw(panel)
    font = render._font(17)
    y = 16
    pd.text((16, y), 'Networks', fill=(235, 235, 240), font=render._font(20))
    y += 30
    for k in nets:
        pd.rectangle([16, y + 4, 56, y + 16], fill=hexrgb(k))
        pd.text((68, y), network_names.get(k, k or 'unjoined'), fill=(215, 220, 230), font=font)
        y += 26
    pd.line([(16, y + 6), (56, y + 6)], fill=(200, 200, 200), width=7)
    for k in range(16, 56, 10):
        pd.line([(k, y + 6), (k + 5, y + 6)], fill=(255, 255, 255), width=2)
    pd.text((68, y), 'heat exchange pipe (dashed)', fill=(215, 220, 230), font=font)
    y += 38
    pd.text((16, y), 'Machines', fill=(235, 235, 240), font=render._font(20))
    y += 30
    for line in legend:
        pd.text((16, y), line, fill=(215, 220, 230), font=font)
        y += 26
    out = Image.new('RGB', (img.width + panel.width, max(img.height, panel.height)), (24, 26, 32))
    out.paste(img, (0, 0))
    out.paste(panel, (img.width, 0))
    return out


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('plan')
    ap.add_argument('--region')
    ap.add_argument('--before')
    ap.add_argument('--map', default=DEFAULT_MAP)
    ap.add_argument('--out')
    args = ap.parse_args(argv)
    mod = load_plan(args.plan)
    region = tuple(int(v) for v in args.region.split(',')) if args.region else getattr(mod, 'REGION', None)
    if not region:
        raise SystemExit('no region: pass --region x1,y1,x2,y2 or set REGION in the plan')
    out = args.out or os.path.splitext(os.path.basename(args.plan))[0]
    os.makedirs(OUT_DIR, exist_ok=True)
    paths = {}
    if args.before:
        paths['before'] = render.render(args.before, os.path.join(OUT_DIR, out + '_before.png'), region=region, mode='mapping')
    paths['after'] = render.render(args.map, os.path.join(OUT_DIR, out + '_after.png'), region=region, mode='mapping')
    m = dmm.read(args.map)
    plan = draw_plan(Image.open(paths['after']), plan_atoms(mod), m, region, getattr(mod, 'LABELS', {}),
                     getattr(mod, 'NETWORK_NAMES', {}))
    paths['plan'] = os.path.join(OUT_DIR, out + '_plan.png')
    plan.save(paths['plan'])
    shots = [Image.open(paths[k]).resize((Image.open(paths[k]).width * SCALE, Image.open(paths[k]).height * SCALE), Image.NEAREST)
             for k in ('before', 'after') if k in paths]
    caps = [c for k, c in (('before', 'before'), ('after', 'after')) if k in paths]
    paths['sheet'] = render.sheet(shots + [plan], caps + ['the plan'], os.path.join(OUT_DIR, out + '_sheet.png'),
                                  title=getattr(mod, 'TITLE', out))
    for k, p in paths.items():
        print('%-6s %s' % (k, p))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
