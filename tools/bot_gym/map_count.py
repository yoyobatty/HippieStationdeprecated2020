#!/usr/bin/env python3
"""How many of a kind of thing each map holds, without booting the game: which ruin or shuttle a batch's forced deletes or
deaths could have come from, or where a type is placed at all.

  python tools/bot_gym/map_count.py <text> <map.dmm or folder> [more...]
  python tools/bot_gym/map_count.py airlock/titanium _maps/RandomRuins _maps/shuttles

Counts, in each map, the objects on its tiles whose type path holds <text>, and lists the maps that have any, most first. A folder
is searched for .dmm files. Reads both map formats with tools/mapmerge2/dmm.py, as tools/bot_gym/map_tiles.py does.
(2026-12-05: the 17 titanium airlocks hard deleted in batch atl_after2 run5 matched the Free Golem Ship, 26, of the ruins loaded.)
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'mapmerge2'))
import dmm  # noqa: E402


def map_files(paths):
    for p in paths:
        if os.path.isdir(p):
            for root, _, files in os.walk(p):
                for f in sorted(files):
                    if f.endswith(".dmm"):
                        yield os.path.join(root, f)
        else:
            yield p


def count(path, text):
    m = dmm.DMM.from_file(path)
    per_key = {}
    for key, contents in m.dictionary.items():
        per_key[key] = sum(1 for thing in contents if text in thing.split("{")[0])
    return sum(per_key.get(key, 0) for key in m.grid.values())


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    text = sys.argv[1]
    found = []
    for path in map_files(sys.argv[2:]):
        try:
            n = count(path, text)
        except Exception as e:  # a map the reader can't parse is named, not fatal
            print(f"  could not read {path}: {e}")
            continue
        if n:
            found.append((n, path))
    for n, path in sorted(found, reverse=True):
        print(f"{n:6d}  {path}")
    print(f"{len(found)} maps with {text!r}")


if __name__ == "__main__":
    main()
