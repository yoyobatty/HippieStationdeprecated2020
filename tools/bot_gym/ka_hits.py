"""Accelerator shots in a Bot Shift batch and how many hit, by the distance the bot logged when firing.

A shot counts as a hit when the same bot's "has shot ... with the kinetic force" attack line comes within 0.3 s of it.
usage: python tools/bot_gym/ka_hits.py data/logs/shift_batch/<batch>"""
import sys, re, glob, os, collections
from datetime import datetime

shot_re = re.compile(r'^\[(\S+ \S+)\] ADMIN: BOT AI: (.+?): firing the proto-kinetic accelerator at (.+?) \(dist (\d+)\)')
hit_re = re.compile(r'^\[(\S+ \S+)\] ATTACK: bot-\S+/\((.+?)\) has shot .* with the kinetic force')

def t(s):
    return datetime.strptime(s, '%Y-%m-%d %H:%M:%S.%f').timestamp()

shots = collections.Counter()
hits = collections.Counter()
for run in sorted(glob.glob(os.path.join(sys.argv[1], 'run*'))):
    pending = collections.defaultdict(list)  # name -> [(time, dist)]
    events = []
    for name in ('game.log', 'attack.log'):
        f = os.path.join(run, name)
        if not os.path.exists(f):
            continue
        for line in open(f, encoding='utf-8', errors='replace'):
            m = shot_re.match(line)
            if m:
                events.append((t(m.group(1)), 's', m.group(2), int(m.group(4)), m.group(3)))
                continue
            m = hit_re.match(line)
            if m:
                events.append((t(m.group(1)), 'h', m.group(2), 0, ''))
    events.sort()
    open_shots = collections.defaultdict(list)
    for when, kind, who, dist, target in events:
        if kind == 's':
            open_shots[who].append((when, dist))
            shots[dist] += 1
        else:
            q = open_shots[who]
            while q and when - q[0][0] > 0.3:
                q.pop(0)
            if q:
                hits[q.pop(0)[1]] += 1
for d in sorted(shots):
    print(f'dist {d}: {shots[d]} shots, {hits[d]} hit ({100 * hits[d] // max(1, shots[d])}%)')
