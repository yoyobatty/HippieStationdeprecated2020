#!/usr/bin/env python3
"""What's on each tile of a map region, as a grid and a legend: for working out why a bot can't get somewhere (a window desk, a
windoor, a door it hasn't the access for) without booting the game.

  python tools/bot_gym/map_tiles.py <map.dmm> x1 y1 x2 y2 [z]
  python tools/bot_gym/map_tiles.py _maps/map_files/HippieStation/hippiestation.dmm 110 92 126 104

Coordinates are the game's (x right, y up, as bot_coord() and the bot logs print them). Each tile gets one letter for the thing that
matters most to a walker on it (wall, window, door, windoor, table, chair, machine...), and the legend lists every tile with its turf,
area and objects. Reads the map with tools/mapmerge2/dmm.py.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'mapmerge2'))
import dmm  # noqa: E402

# What a tile is drawn as, the first that matches (most blocking first)
MARKS = [
    ('/turf/closed', '#'), ('/obj/machinery/door/window', 'w'), ('/obj/machinery/door/airlock', 'D'),
    ('/obj/machinery/door/firedoor', 'f'), ('/obj/structure/window', 'W'), ('/obj/structure/grille', 'g'),
    ('/obj/structure/table', 't'), ('/obj/structure/chair/stool', 's'), ('/obj/structure/chair', 'c'),
    ('/obj/machinery/atmospherics/components', 'a'), ('/obj/machinery/computer', 'C'), ('/obj/machinery/portable_atmospherics', 'p'),
    ('/obj/machinery', 'M'), ('/obj/structure', 'o'), ('/turf/open/space', ' '), ('/turf/open', '.'),
]
SKIP = ('/obj/machinery/atmospherics/pipe', '/obj/structure/cable', '/obj/effect', '/obj/machinery/light', '/obj/item',
        '/obj/structure/disposalpipe', '/obj/machinery/camera', '/obj/machinery/power/apc', '/obj/machinery/firealarm',
        '/obj/machinery/airalarm', '/obj/machinery/status_display', '/obj/machinery/newscaster', '/obj/structure/sign',
        '/obj/machinery/light_switch', '/obj/machinery/button', '/obj/machinery/requests_console', '/obj/machinery/navbeacon')


def main(argv):
    if len(argv) < 5:
        print(__doc__)
        return 1
    path = argv[0]
    x1, y1, x2, y2 = (int(v) for v in argv[1:5])
    z = int(argv[5]) if len(argv) > 5 else 1
    m = dmm.DMM.from_file(path)
    maxy = m.size[1]
    print('%s, %dx%d; x %d-%d, y %d-%d (y up)' % (path, m.size[0], maxy, x1, x2, y1, y2))
    legend = []
    print('     ' + ''.join(str(x % 10) for x in range(x1, x2 + 1)))
    for y in range(y2, y1 - 1, -1):
        row = ''
        for x in range(x1, x2 + 1):
            key = m.grid.get((x, maxy - y + 1, z))
            atoms = [a.split('{')[0] for a in m.dictionary[key]] if key is not None else []
            mark = '?'
            for prefix, letter in MARKS:
                if any(a.startswith(prefix) for a in atoms):
                    mark = letter
                    break
            row += mark
            shown = [a for a in atoms if not a.startswith(SKIP)]
            legend.append('(%d,%d) %s' % (x, y, ' '.join(shown)))
        print('%4d %s' % (y, row))
    print()
    print('\n'.join(legend))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
