#!/usr/bin/env python3
"""Put a hand-written plan of atoms on a map: places, replacements and removals, tile by tile, then a join check of the tiles touched.

For plumbing too fiddly to route by hand in a map editor (a new loop on a free piping layer, through walls, with devices in it).
The plan is a Python file with any of:

  PLACE   = [(x, y, path, {var: value}), ...]             add the atom (objects go before the turf, as in the DMM)
  REPLACE = [(x, y, old_prefix, path, {var: value}), ...] swap the first atom under old_prefix for the new one
  REMOVE  = [(x, y, prefix), ...]                         take away every atom under prefix
  TURFS   = [(x, y, turf_path, area_path), ...]           set the tile's turf, and its area unless area_path is None (a new
                                                          room out of space: floor, walls, its area)

Coordinates are the game's (x right, y up), z 1. Values are written as DM (numbers bare, strings quoted by fmt()).

  python tools/mapforge/place_atoms.py <plan.py> [map.dmm]            dry run: what would change, and the join check
  python tools/mapforge/place_atoms.py <plan.py> [map.dmm] --apply    write it (merge_write keeps every untouched tile's key)

The join check is forge/atmos.py's: two neighbouring atoms join when both point at each other on a shared layer. It lists open ends
and joins between different pipe colours in and around the touched tiles, which is where a misrouted pipe shows.
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from forge import dmm  # noqa: E402
from forge import atmos  # noqa: E402

DEFAULT_MAP = os.path.join(HERE, '..', '..', '_maps', 'map_files', 'HippieStation', 'hippiestation.dmm')


def load_plan(path):
    spec = importlib.util.spec_from_file_location('plan', path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return (getattr(mod, 'PLACE', []), getattr(mod, 'REPLACE', []), getattr(mod, 'REMOVE', []),
            getattr(mod, 'TURFS', []))


def main(argv):
    if not argv:
        print(__doc__)
        return 1
    apply = '--apply' in argv
    args = [a for a in argv if a != '--apply']
    plan = args[0]
    path = args[1] if len(args) > 1 else DEFAULT_MAP
    place, replace, remove, turfs = load_plan(plan)
    m = dmm.read(path)
    touched = set()
    for x, y, turf, area in turfs:
        t = m.get(x, y)
        old = '%s, %s' % (t.tpath.split('/')[-1], t.apath.split('/')[-1])
        t.turf = dmm.Atom(turf, {})
        if area:
            t.area = dmm.Atom(area, {})
        print('turf (%d,%d) %s -> %s, %s' % (x, y, old, turf.split('/')[-1], t.apath.split('/')[-1]))
        touched.add((x, y))
    for x, y, prefix in remove:
        t = m.get(x, y)
        before = len(t.objs)
        t.remove(prefix)
        print('remove (%d,%d) %s: %d gone' % (x, y, prefix, before - len(t.objs)))
        touched.add((x, y))
    for x, y, old, new, vars in replace:
        t = m.get(x, y)
        hit = [i for i, o in enumerate(t.objs) if o.isa(old)]
        if not hit:
            raise SystemExit('replace (%d,%d): no %s there (%s)' % (x, y, old, t.text()))
        t.objs[hit[0]] = dmm.Atom(new, vars)
        print('replace (%d,%d) %s -> %s' % (x, y, old, t.objs[hit[0]].text()))
        touched.add((x, y))
    for x, y, new, vars in place:
        t = m.get(x, y)
        a = t.add(new, vars)
        print('place (%d,%d) %s  [%s, %s]' % (x, y, a.text(), t.tpath.split('/')[-1], t.apath.split('/')[-1]))
        touched.add((x, y))
    # The join check over the touched tiles and their neighbours
    region = set()
    for x, y in touched:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                region.add((x + dx, y + dy))
    problems = atmos.check(m, sorted(region))
    print('\njoin check over %d tiles: %d problem(s)' % (len(region), len(problems)))
    for p in problems[:60]:
        print('  ', p)
    if apply:
        dmm.merge_write(m, path)
        print('\nwritten: %s' % path)
    else:
        print('\ndry run: nothing written (--apply to write)')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
