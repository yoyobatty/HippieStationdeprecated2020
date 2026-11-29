#!/usr/bin/env python3
"""Find a route for a new pipe on one piping layer between two tiles of a map, and write it as place_atoms.py PLACE entries.

For long plumbing runs across the station (a loop's line from its plant to the room it serves) on a layer that's free there, usually
layer 3. The cheapest path by tile cost, never through a tile that already has an atom on that layer:

  intact floor or wall   1   (a hidden pipe there is out of sight)
  plating                3   (shows; fine in maintenance, so it's allowed, just dearer)
  space                 25   (needs a lattice and shows; only when there's no other way)
  any tile in --avoid   never

  python tools/mapforge/route_pipe.py <map.dmm> x1,y1 x2,y2 [--layer 3] [--path <pipe path>] [--avoid x,y;x,y...] [--plan plan.py]

--plan also keeps clear of every tile that plan already puts something on that layer (its PLACE). Coordinates are the game's (x right,
y up), z 1. Prints the route's tiles, what it costs (hidden, plating, space), and a PLACE list. The two end tiles are included. The
end pieces point at the route's neighbours only, so connect them to the rest of the loop yourself: make the end a manifold or a bend
pointing at the next piece.
"""
import argparse
import heapq
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from forge import dmm, atmos  # noqa: E402

DEFAULT_MAP = os.path.join(HERE, '..', '..', '_maps', 'map_files', 'HippieStation', 'hippiestation.dmm')
N, S, E, W = 1, 2, 4, 8
BEND = {(N | E): 5, (S | E): 6, (N | W): 9, (S | W): 10, (N | S): N, (E | W): E}


def tile_cost(t):
    tp = t.tpath
    if 'space' in tp:
        return 25
    if 'plating' in tp or 'lattice' in tp:
        return 3
    return 1


def on_layer(t, layer):
    return any(o.path.startswith(atmos.PREFIX) and atmos.mask(o) and atmos.layer(o) == layer for o in t.objs)


def route(m, start, goal, layer=3, avoid=()):
    avoid = set(avoid)
    dist = {start: 0}
    prev = {}
    q = [(0, start)]
    while q:
        d, cur = heapq.heappop(q)
        if cur == goal:
            break
        if d > dist.get(cur, 1 << 30):
            continue
        for dx, dy in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            nxt = (cur[0] + dx, cur[1] + dy)
            t = m.get(*nxt)
            if t is None or nxt in avoid:
                continue
            if nxt != goal and on_layer(t, layer):
                continue
            nd = d + tile_cost(t)
            if nd < dist.get(nxt, 1 << 30):
                dist[nxt] = nd
                prev[nxt] = cur
                heapq.heappush(q, (nd, nxt))
    if goal not in dist:
        return None
    path = [goal]
    while path[-1] != start:
        path.append(prev[path[-1]])
    return path[::-1]


def place_entries(path, pipe):
    out = []
    for i, (x, y) in enumerate(path):
        mask = 0
        for j in (i - 1, i + 1):
            if 0 <= j < len(path):
                nx, ny = path[j]
                mask |= {(0, 1): N, (0, -1): S, (1, 0): E, (-1, 0): W}[(nx - x, ny - y)]
        if mask in (N, S):
            mask = N | S
        if mask in (E, W):
            mask = E | W
        out.append((x, y, pipe, {'dir': BEND[mask]}))
    return out


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('map', nargs='?', default=DEFAULT_MAP)
    ap.add_argument('start')
    ap.add_argument('goal')
    ap.add_argument('--layer', type=int, default=3)
    ap.add_argument('--path', default='/obj/machinery/atmospherics/pipe/simple/cyan/hidden/layer3')
    ap.add_argument('--avoid', default='')
    ap.add_argument('--plan')
    a = ap.parse_args(argv)
    m = dmm.read(a.map)
    avoid = set()
    for spec in filter(None, a.avoid.split(';')):
        x, y = spec.split(',')
        avoid.add((int(x), int(y)))
    if a.plan:
        spec = importlib.util.spec_from_file_location('plan', a.plan)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        for x, y, p, v in getattr(mod, 'PLACE', []):
            at = dmm.Atom(p, v)
            if p.startswith(atmos.PREFIX) and atmos.layer(at) == a.layer:
                avoid.add((x, y))
    s = tuple(int(v) for v in a.start.split(','))
    g = tuple(int(v) for v in a.goal.split(','))
    avoid.discard(s)
    avoid.discard(g)
    path = route(m, s, g, a.layer, avoid)
    if not path:
        print('no route')
        return 1
    kinds = {'hidden': 0, 'plating': 0, 'space': 0}
    for x, y in path:
        c = tile_cost(m.get(x, y))
        kinds['space' if c == 25 else 'plating' if c == 3 else 'hidden'] += 1
    print('%d tiles: %s' % (len(path), ', '.join('%d %s' % (v, k) for k, v in kinds.items())))
    print('areas: %s' % ', '.join(sorted({m.get(x, y).apath.split('/')[-1] for x, y in path})))
    print('PLACE += [')
    for e in place_entries(path, a.path):
        print('    (%d, %d, %r, %r),' % e)
    print(']')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
