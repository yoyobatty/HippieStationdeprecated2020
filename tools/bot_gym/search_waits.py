"""How long Bot Gym route searches took to come back, from the scenario transcripts.

Each "repath:" line starts a route search and the next "pass N (...)" line is its first answer; the gap between them is the time
the search waited for a slot (astar_take_slot(), code/__HELPERS/AStar.dm) plus the search itself. Under a full gym's load a 7-tile
route once took 127 s to come back (2026-12-04), and the scenario timed out on it.

    python tools/bot_gym/search_waits.py [transcripts dir ...]     (default data/bot_gym/transcripts)

Prints, for each directory: searches seen, the median, 90th, 99th percentile and longest gap in seconds, how many took over 5 s
and over 20 s, and the five slowest with their scenario.
"""
import glob
import os
import re
import sys

STAMP = re.compile(r'^([\d.]+)s: (.*)')


def gaps(path):
    """(gap seconds, scenario file) for every search in one transcript"""
    out = []
    started = None
    for line in open(path, encoding='utf-8', errors='replace'):
        m = STAMP.match(line)
        if not m:
            continue
        t, msg = float(m.group(1)), m.group(2).strip()
        if msg.startswith('repath:'):
            started = t
        elif started is not None and re.match(r'pass \d+ \(', msg):
            out.append((t - started, os.path.basename(path)))
            started = None
    return out


def pct(values, p):
    if not values:
        return 0.0
    return values[min(len(values) - 1, int(len(values) * p))]


def main():
    dirs = sys.argv[1:] or ['data/bot_gym/transcripts']
    for d in dirs:
        found = []
        for f in glob.glob(os.path.join(d, '*.log')):
            found += gaps(f)
        values = sorted(g for g, _ in found)
        print(d)
        print('  searches %d, median %.2f s, p90 %.2f s, p99 %.2f s, longest %.1f s; over 5 s %d, over 20 s %d' % (
            len(values), pct(values, 0.5), pct(values, 0.9), pct(values, 0.99), values[-1] if values else 0,
            sum(1 for v in values if v > 5), sum(1 for v in values if v > 20)))
        for g, name in sorted(found, reverse=True)[:5]:
            print('  %7.1f s  %s' % (g, name[:110]))


if __name__ == '__main__':
    main()
