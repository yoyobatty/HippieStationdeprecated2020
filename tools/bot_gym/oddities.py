"""Odd bot behaviour a watching player would point at, found in Bot Shift telemetry: the kinds the other scanners miss.

The user's examples (2026-12-01): Security officers who brig a prisoner and then stand in the cell with them, and Shaft Miners who
ride the mining shuttle Lavaland-station-Lavaland over and over. Neither is a give-up loop (giveup_loops.py), a hollow success
(hollow_goals.py), pacing on two tiles (pacing_scan.py) or a freeze (idle_scan.py, stuck_walks.py): the bot is busy and moving,
just doing something no person would. This looks at where bots are and what they repeat, over whole batches:

  cell       Security staff standing in a brig cell or the holding cell (prisoners serve uncuffed, so only staff count): cells are found by
             flood-filling from each cell door (/obj/machinery/door/window/brigdoor) into the small room behind it.
  zloop      A bot changing z-level four or more times inside five game minutes (shuttle and Lavaland back-and-forth).
  placeloop  A bot going between the same two rooms (areas) three or more times round inside ten game minutes, with no more than
             two minutes in either; hallways, maintenance and short pass-throughs don't count as rooms.
  repeat     The same bot starting the same goal on the same target five or more times inside ten game minutes, with at least one of
             them not a success (a loop that sometimes succeeds and sometimes gives up shows in neither of the other loop scanners).
             Every one a success is work (a janitor at its sink, a miner on "the volcanic floor"): 637 of 969 finds in gait1209 were.
  churn      The same bot picking up the same item again after setting it down on the floor, three or more times inside five game
             minutes (pick up, put down, again). Picking up ten tomatoes from a harvest isn't: it counted every pickup of a kind
             before, and normal jobs were 938 finds in gait1209.
  dept       A bot with no goal standing about (wander state) for a minute or more in another department's rooms: an engineer idling
             in Medbay, a cook in the Armory.

Usage:
  python tools/bot_gym/oddities.py <batch or run dir> [more dirs...]        everything, the worst first
  python tools/bot_gym/oddities.py --only cell,zloop data/logs/shift_batch/<batch>
  python tools/bot_gym/oddities.py --top 15 --compare <before batch> <after batch>   counts side by side, then the after's list

Times are game time (mm:ss into the round; world.time in the telemetry), so timewarp doesn't stretch them. Each finding gives the run,
the bot and its job, when, where (x,y,z and the area) and what it was doing (state, goal, step), so death_story.py can take it from
there: python tools/bot_gym/death_story.py <run dir> "<Name>" --at <wall time>.
"""
import collections
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, 'tools', 'mapmerge2'))
import logread  # noqa: E402

KINDS = ['cell', 'zloop', 'placeloop', 'repeat', 'churn', 'dept']

SECURITY_JOBS = {'Security Officer', 'Warden', 'Head of Security', 'Detective'}
# Department of a job (for "dept"): jobs not listed (Captain, Head of Personnel, Assistant, silicons) go anywhere they like.
JOB_DEPTS = {
    'Security Officer': {'security'}, 'Warden': {'security'}, 'Head of Security': {'security', 'command'}, 'Detective': {'security'},
    'Medical Doctor': {'medical'}, 'Chemist': {'medical'}, 'Geneticist': {'medical', 'science'}, 'Virologist': {'medical'},
    'Chief Medical Officer': {'medical', 'command'}, 'Paramedic': {'medical'},
    'Scientist': {'science'}, 'Roboticist': {'science'}, 'Research Director': {'science', 'command'},
    'Station Engineer': {'engineering'}, 'Atmospheric Technician': {'engineering'}, 'Chief Engineer': {'engineering', 'command'},
    'Cargo Technician': {'cargo'}, 'Shaft Miner': {'cargo'}, 'Quartermaster': {'cargo', 'command'},
    'Cook': {'service'}, 'Bartender': {'service'}, 'Botanist': {'service'}, 'Janitor': {'service'}, 'Clown': {'service'},
    'Mime': {'service'}, 'Chaplain': {'service'}, 'Curator': {'service'}, 'Lawyer': {'service'},
}
# Area path prefix -> department, longest prefix first. Public rooms (hallways, bar, library, dorms) aren't listed.
AREA_DEPTS = [
    ('/area/ai_monitored/security', 'security'), ('/area/security/checkpoint', None), ('/area/security/courtroom', None),
    ('/area/security', 'security'), ('/area/medical', 'medical'), ('/area/science', 'science'), ('/area/toxins', 'science'),
    ('/area/engine', 'engineering'), ('/area/engineering', 'engineering'), ('/area/tcommsat', 'engineering'),
    ('/area/storage/tech', 'engineering'), ('/area/quartermaster', 'cargo'), ('/area/cargo', 'cargo'),
    ('/area/bridge', 'command'), ('/area/crew_quarters/heads', 'command'), ('/area/crew_quarters/captain', 'command'),
    ('/area/teleporter', 'command'), ('/area/ai_monitored/turret_protected', 'command'),
    ('/area/crew_quarters/kitchen', 'service'), ('/area/hydroponics', 'service'), ('/area/janitor', 'service'),
]
# Rooms that are only ways through: a bot crossing them isn't "going to" them.
TRANSIT_PREFIXES = ('/area/hallway', '/area/maintenance', '/area/space', '/area/solar', '/area/shuttle/transit')

MAP_FILES = {}
_map_cache = {}
# Map name -> the part of its brig cells that is the holding cell (Meta's: chairs and flashers, a brigdoor named "Holding Cell", no
# timer): staff wander there for 30 s in wander state, which isn't the same thing as standing in a cell with a prisoner
HOLDING_TILES = {}


def fmt_t(t):
    s = int(t / 10)
    return '%d:%02d' % (s // 60, s % 60)


def map_file_for(map_name):
    """The .dmm of a station map by its map_name (results.json "map"), from _maps/*.json."""
    if not MAP_FILES:
        maps_dir = os.path.join(ROOT, '_maps')
        for f in os.listdir(maps_dir):
            if not f.endswith('.json'):
                continue
            try:
                with open(os.path.join(maps_dir, f), encoding='utf-8') as fh:
                    j = json.load(fh)
                MAP_FILES[j['map_name']] = os.path.join(maps_dir, j['map_path'], j['map_file'])
            except (OSError, ValueError, KeyError):
                pass
    return MAP_FILES.get(map_name)


def load_map(map_name):
    """(area of each (x, y) in game coordinates, set of brig cell tiles) for a station map, cached."""
    if map_name in _map_cache:
        return _map_cache[map_name]
    path = map_file_for(map_name)
    if not path or not os.path.exists(path):
        _map_cache[map_name] = ({}, set())
        return _map_cache[map_name]
    import dmm
    m = dmm.DMM.from_file(path)
    maxy = m.size[1]
    areas, blocked, brigdoors, holding_doors = {}, set(), [], set()
    for (x, y, z), key in m.grid.items():
        atoms = [a.split('{')[0] for a in m.dictionary[key]]
        gy = maxy - y + 1
        area = next((a for a in atoms if a.startswith('/area')), '?')
        areas[(x, gy)] = area
        if any(a.startswith('/turf/closed') for a in atoms) or any(a.startswith(('/obj/structure/window', '/obj/structure/grille',
                '/obj/machinery/door', '/obj/effect/spawner/structure/window')) for a in atoms):
            blocked.add((x, gy))
        # Cell doors only: brig windoors also front the Warden's, the HoP's and the Security desks.
        if any(a.startswith('/obj/machinery/door/window/brigdoor/security/cell') or (a.startswith('/obj/machinery/door/window/brigdoor')
                and 'Cell' in a) for a in m.dictionary[key]):
            brigdoors.append((x, gy))
            if any('brigdoor/security/holding' in a and 'holding' in a.lower().split('brigdoor/security/holding', 1)[1] for a in m.dictionary[key]):
                holding_doors.add((x, gy))
    cells, holding = set(), set()
    for (bx, by) in brigdoors:
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            start = (bx + dx, by + dy)
            if start in blocked or start not in areas:
                continue
            seen, todo = {start}, [start]
            while todo and len(seen) <= 30:
                cx, cy = todo.pop()
                for ex, ey in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    n = (cx + ex, cy + ey)
                    if n in seen or n in blocked or n not in areas:
                        continue
                    seen.add(n)
                    todo.append(n)
            if len(seen) <= 30:  # the small side of the door is the cell; the brig hall behind it is bigger
                cells |= seen
                if (bx, by) in holding_doors:
                    holding |= seen
    HOLDING_TILES[map_name] = holding
    _map_cache[map_name] = (areas, cells)
    return _map_cache[map_name]


def area_dept(area):
    for prefix, dept in AREA_DEPTS:
        if area.startswith(prefix):
            return dept
    return None


def short_area(area):
    return area.replace('/area/', '') if area else '?'


def run_dirs(paths):
    out = []
    for p in paths:
        if os.path.exists(os.path.join(p, 'results.json')) or logread.find(p, 'telemetry'):
            out.append(p)
            continue
        for d in sorted(os.listdir(p)):
            full = os.path.join(p, d)
            if os.path.isdir(full) and (os.path.exists(os.path.join(full, 'results.json')) or logread.find(full, 'telemetry')):
                out.append(full)
    return out


def read_run(run):
    """Samples and events per bot, the job of each bot, the station map name and the station z."""
    map_name = None
    try:
        with open(os.path.join(run, 'results.json'), encoding='utf-8') as fh:
            map_name = json.load(fh).get('map')
    except (OSError, ValueError):
        pass
    samples = collections.defaultdict(list)
    events = collections.defaultdict(list)
    jobs = {}
    zcount = collections.Counter()
    path = logread.find(run, 'telemetry')
    if not path:
        return map_name, None, samples, events, jobs
    for line in logread.lines(path):
        i = line.find('{')
        if i < 0:
            continue
        try:
            d = json.loads(line[i:])
        except ValueError:
            continue
        b = d.get('b')
        if not b:
            continue
        if d.get('k') == 's':
            samples[b].append(d)
            zcount[d.get('z')] += 1
        elif d.get('k') == 'e':
            events[b].append(d)
            if d.get('ev') == 'spawn':
                jobs[b] = d.get('job')
    station_z = zcount.most_common(1)[0][0] if zcount else None
    return map_name, station_z, samples, events, jobs


def place_of(s, areas, station_z):
    if s.get('z') != station_z:
        return 'z%s' % s.get('z')
    return areas.get((s.get('x'), s.get('y')), '?')


def find_cell(run, bot, job, ss, cells, station_z, areas, holding=()):
    out = []
    start = None
    last = None
    for s in ss + [None]:
        inside = (s is not None and s.get('z') == station_z and (s.get('x'), s.get('y')) in cells and not s.get('inc')
                  and not s.get('cuf') and (s.get('hp') or 0) > 0)
        if inside and start is None:
            start = s
        if not inside and start is not None:
            dur = last['t'] - start['t']
            # Only Security staff count: everybody else in a cell is a prisoner, and prisoners serve their time uncuffed, so neither
            # the "cuf" field nor a goal tells them from a visitor (batch bm5_before_1: 84 finds, all prisoners but the staff).
            if job in SECURITY_JOBS and dur >= 200:
                out.append((dur, 'cell', '%s %s (%s) %s in %s %ds at (%s,%s): st=%s g=%s step=%s' % (
                    os.path.basename(run), bot, job, fmt_t(start['t']),
                    'the holding cell' if (start['x'], start['y']) in holding else 'a brig cell', dur / 10, start['x'], start['y'], start.get('st'),
                    start.get('g') or '-', start.get('step') or '-')))
            start = None
        last = s
    return out


def find_zloop(run, bot, job, ss):
    out = []
    changes = []
    prev = None
    for s in ss:
        if prev is not None and s.get('z') != prev.get('z'):
            changes.append((s['t'], prev.get('z'), s.get('z'), s.get('g') or '-'))
        prev = s
    i = 0
    while i < len(changes):
        j = i
        while j + 1 < len(changes) and changes[j + 1][0] - changes[i][0] <= 3000:
            j += 1
        n = j - i + 1
        if n >= 4:
            goals = collections.Counter(c[3] for c in changes[i:j + 1]).most_common(3)
            out.append((n * 100, 'zloop', '%s %s (%s) %s-%s changed z-level %d times (%s): goals %s' % (
                os.path.basename(run), bot, job, fmt_t(changes[i][0]), fmt_t(changes[j][0]), n,
                ' '.join('%s>%s' % (c[1], c[2]) for c in changes[i:j + 1][:8]), ', '.join('%s x%d' % g for g in goals))))
            i = j + 1
        else:
            i += 1
    return out


def find_placeloop(run, bot, job, ss, areas, station_z):
    # Collapse samples into stays (place, start, end, goals), drop short stays and transit rooms.
    stays = []
    for s in ss:
        p = place_of(s, areas, station_z)
        if stays and stays[-1][0] == p:
            stays[-1][2] = s['t']
            stays[-1][3][s.get('g') or '-'] += 1
        else:
            stays.append([p, s['t'], s['t'], collections.Counter({s.get('g') or '-': 1})])
    rooms = [st for st in stays if not st[0].startswith(TRANSIT_PREFIXES) and st[2] - st[1] >= 50]
    merged = []
    for st in rooms:
        if merged and merged[-1][0] == st[0]:
            merged[-1][2] = st[2]
            merged[-1][3].update(st[3])
        else:
            merged.append([st[0], st[1], st[2], collections.Counter(st[3])])
    out = []
    i = 0
    while i + 4 < len(merged):
        a, b = merged[i][0], merged[i + 1][0]
        j = i + 1
        while j + 1 < len(merged) and merged[j + 1][0] == (a if (j + 1 - i) % 2 == 0 else b):
            j += 1
        legs = j - i + 1
        span = merged[j][2] - merged[i][1]
        longest = max(m[2] - m[1] for m in merged[i:j + 1])
        if legs >= 6 and span <= 6000 and longest <= 1200:
            goals = collections.Counter()
            for m in merged[i:j + 1]:
                goals.update(m[3])
            out.append((legs * 100, 'placeloop', '%s %s (%s) %s-%s went %s <-> %s %d times: goals %s' % (
                os.path.basename(run), bot, job, fmt_t(merged[i][1]), fmt_t(merged[j][2]), short_area(a), short_area(b), legs // 2,
                ', '.join('%s x%d' % g for g in goals.most_common(3)))))
            i = j
        else:
            i += 1
    return out


def find_repeat(run, bot, job, evs):
    starts = collections.defaultdict(list)
    ends = collections.defaultdict(list)
    for e in evs:
        if e.get('ev') == 'goal_start':
            starts[(e.get('goal'), e.get('target'))].append(e)
        elif e.get('ev') == 'goal_end':
            ends[e.get('goal', '').split('/')[0]].append(e)
    out = []
    for (goal, target), lst in starts.items():
        i = 0
        while i < len(lst):
            j = i
            while j + 1 < len(lst) and lst[j + 1]['t'] - lst[i]['t'] <= 6000:
                j += 1
            n = j - i + 1
            if n >= 5:
                t0, t1 = lst[i]['t'], lst[j]['t']
                res = collections.Counter(e.get('result') for e in ends.get((goal or '').split('/')[0], []) if t0 <= e['t'] <= t1 + 600)
                if res and set(res) <= {'success', 'dropped'} and res['success']:
                    i = j + 1
                    continue
                out.append((n * 60, 'repeat', '%s %s (%s) %s-%s started %s on %s %d times (%s)%s' % (
                    os.path.basename(run), bot, job, fmt_t(t0), fmt_t(t1), goal, target or '-', n,
                    ', '.join('%s %d' % r for r in res.most_common()) or 'no ends',
                    ' nested in ' + lst[i]['nested'] if lst[i].get('nested') else '')))
                i = j + 1
            else:
                i += 1
    return out


def find_churn(run, bot, job, evs):
    # Pickups and floor drops by item name (a drop event has no type). A pickup counts when the last thing that happened to an item of
    # that name was this bot setting it down on the floor.
    seq = collections.defaultdict(list)
    for e in evs:
        if e.get('ev') == 'pickup':
            seq[e.get('item')].append(('pick', e))
        elif e.get('ev') == 'drop' and e.get('to') == 'floor':
            seq[e.get('item')].append(('drop', e))
    picks = {}
    for item, lst in seq.items():
        again = []
        put_down = False
        for what, e in lst:
            if what == 'pick':
                if put_down:
                    again.append(e)
                put_down = False
            else:
                put_down = True
        if again:
            picks[item] = again
    out = []
    for kind, lst in picks.items():
        i = 0
        while i < len(lst):
            j = i
            while j + 1 < len(lst) and lst[j + 1]['t'] - lst[i]['t'] <= 3000:
                j += 1
            n = j - i + 1
            if n >= 3:
                goals = collections.Counter(e.get('g') or '-' for e in lst[i:j + 1]).most_common(3)
                out.append((n * 50, 'churn', '%s %s (%s) %s-%s picked %s up again %d times: goals %s' % (
                    os.path.basename(run), bot, job, fmt_t(lst[i]['t']), fmt_t(lst[j]['t']), kind, n,
                    ', '.join('%s x%d' % g for g in goals))))
                i = j + 1
            else:
                i += 1
    return out


def find_dept(run, bot, job, ss, areas, station_z):
    mine = JOB_DEPTS.get(job)
    if not mine:
        return []
    out = []
    start = None
    last = None
    for s in ss + [None]:
        dept = None
        if (s is not None and s.get('z') == station_z and s.get('st') == 'wander' and not s.get('g') and not s.get('cuf')
                and not s.get('inc') and (s.get('hp') or 0) > 0):
            area = areas.get((s.get('x'), s.get('y')), '')
            # A bot standing about in the Brig or the permabrig with no goal is serving a sentence (uncuffed once it's in), so
            # those rooms don't count; staff loitering in cells is the "cell" finder's.
            if not area.startswith(('/area/security/brig', '/area/security/prison')):
                dept = area_dept(area)
        off = dept is not None and dept not in mine
        if off and start is not None and area_dept(areas.get((start['x'], start['y']), '')) != dept:
            off = False  # moved on to a different department: close this stretch first
        if off and start is None:
            start = s
        if not off and start is not None:
            dur = last['t'] - start['t']
            if dur >= 600:
                out.append((dur, 'dept', '%s %s (%s) %s idle %ds in %s at (%s,%s)' % (
                    os.path.basename(run), bot, job, fmt_t(start['t']), dur / 10, short_area(areas.get((start['x'], start['y']))),
                    start['x'], start['y'])))
            start = s if off else None
        last = s
    return out


def scan(paths, only):
    found = []
    runs = run_dirs(paths)
    for run in runs:
        map_name, station_z, samples, events, jobs = read_run(run)
        areas, cells = load_map(map_name) if map_name else ({}, set())
        for bot, ss in samples.items():
            ss.sort(key=lambda s: s['t'])
            job = jobs.get(bot, '?')
            evs = sorted(events.get(bot, []), key=lambda e: e['t'])
            if 'cell' in only and cells:
                found += find_cell(run, bot, job, ss, cells, station_z, areas, HOLDING_TILES.get(map_name, ()))
            if 'zloop' in only:
                found += find_zloop(run, bot, job, ss)
            if 'placeloop' in only and areas:
                found += find_placeloop(run, bot, job, ss, areas, station_z)
            if 'repeat' in only:
                found += find_repeat(run, bot, job, evs)
            if 'churn' in only:
                found += find_churn(run, bot, job, evs)
            if 'dept' in only and areas:
                found += find_dept(run, bot, job, ss, areas, station_z)
    return runs, found


def summary(runs, found):
    c = collections.Counter(k for _, k, _ in found)
    return '%d runs: ' % len(runs) + ', '.join('%s %d' % (k, c.get(k, 0)) for k in KINDS)


def main(argv):
    only = set(KINDS)
    top = 25
    compare = False
    paths = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--only':
            only = set(argv[i + 1].split(','))
            i += 2
            continue
        if a == '--top':
            top = int(argv[i + 1])
            i += 2
            continue
        if a == '--compare':
            compare = True
            i += 1
            continue
        if a in ('-h', '--help'):
            print(__doc__)
            return 0
        paths.append(a)
        i += 1
    if not paths:
        print(__doc__)
        return 1
    if compare and len(paths) >= 2:
        runs_a, found_a = scan([paths[0]], only)
        runs_b, found_b = scan([paths[1]], only)
        print('before  ' + summary(runs_a, found_a))
        print('after   ' + summary(runs_b, found_b))
        found = found_b
    else:
        runs, found = scan(paths, only)
        print(summary(runs, found))
    for kind in KINDS:
        lst = sorted((f for f in found if f[1] == kind), key=lambda f: -f[0])
        if not lst:
            continue
        print('\n== %s (%d)' % (kind, len(lst)))
        for _, _, text in lst[:top]:
            print('  ' + text)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
