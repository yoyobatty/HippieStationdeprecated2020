#!/usr/bin/env python3
"""What bots keep in their hands when they aren't using it: between jobs (wander, no goal), by item, by the goal that took it up,
and for how long, with the player log's own hands (PLAYER_LOG_CKEY) beside it when the round has one.

A player puts a tool back on the belt or in the bag once the job's done and walks about with empty hands; turing.py found the
hands the biggest tell (2026-11-28): something in the active hand in 57% of a bot's calm samples against 22% of the player's,
screwdrivers, handcuffs, gas masks and a desk lamp carried round on wanders.

Usage: python tools/bot_gym/held_report.py [--top N] <run or batch dir>...  (two dirs: also what's held more in the second)
       python tools/bot_gym/held_report.py --swaps <run or batch dirs>...  (pooled: hand swaps and held-item changes a minute, what
       follows a swap, what's taken up and for how long, bots beside the player)
Output, per argument: the share of between-jobs time with something in a hand (active, other, either), the median and 90th
percentile of how long a thing stays held once the bot is between jobs, the items held longest in total, and the goals that
picked those up (from the pickup/draw event that put the item in hand). The player's line is all its awake samples with
help intent, since its log has no goal or state. Times are game time (samples' "t"), so timewarp doesn't stretch them.
"""
import argparse
import collections
import glob
import json
import os
import statistics

import logread


def runs_under(path):
    if logread.find(path, 'telemetry'):
        return [path]
    return sorted({os.path.dirname(p) for p in glob.glob(os.path.join(path, '**', 'bot_telemetry.jsonl*'), recursive=True)})


def run_jobs(run):
    """Name -> job, from the round's manifest.log ("[time]  \\ Name \\ Job \\ ...")."""
    jobs = {}
    path = os.path.join(run, 'manifest.log')
    if os.path.exists(path):
        for line in open(path, encoding='utf-8', errors='replace'):
            parts = [x.strip() for x in line.split('\\')]
            if len(parts) >= 3 and parts[1]:
                jobs[parts[1]] = parts[2]
    return jobs


def scan_bots(run, out):
    """Adds this run's bots to out: samples between jobs, held time by item and by taking goal, stretch lengths, and the same
    by job (out['jobs'])."""
    jobs = run_jobs(run)
    took = {}  # (bot, item name) -> goal it was taken up in
    last = {}  # bot -> (t, ah, ih, between)
    stretch = {}  # (bot, item) -> seconds held so far between jobs
    for line in logread.lines(logread.find(run, 'telemetry')):
        i = line.find('{')
        if i < 0:
            continue
        try:
            r = json.loads(line[i:])
        except ValueError:
            continue
        b = r.get('b')
        if r.get('k') == 'e':
            if r.get('ev') in ('pickup', 'draw') and r.get('item'):
                took[(b, r['item'])] = r.get('g') or r.get('step') or '(between jobs)'
            continue
        if r.get('k') != 's' or r.get('hp') is None or r['hp'] <= 0:
            continue
        t = r['t']
        prev = last.get(b)
        dt = (t - prev[0]) / 10.0 if prev and 0 < t - prev[0] <= 20 else 0
        between = r.get('st') == 'wander' and not r.get('g') and not r.get('act') and not r.get('inc')
        last[b] = (t, r.get('ah'), r.get('ih'), between)
        if not dt:
            continue
        held_now = [x for x in (r.get('ah'), r.get('ih')) if x]
        for item in list(stretch):
            if item[0] == b and (item[1] not in held_now or not between):
                out['stretches'].append(stretch.pop(item))
        if not between:
            continue
        out['time'] += dt
        j = out['jobs'].setdefault(jobs.get(b, '?'), {'time': 0.0, 'either': 0.0, 'items': collections.Counter()})
        j['time'] += dt
        if held_now:
            j['either'] += dt
        for item in held_now:
            j['items'][item] += dt
        if r.get('ah'):
            out['active'] += dt
        if r.get('ih'):
            out['other'] += dt
        if held_now:
            out['either'] += dt
        for item in held_now:
            out['items'][item] += dt
            out['by_goal'][took.get((b, item), '(held from before the log)')] += dt
            out['goal_items'][(took.get((b, item), '(held from before the log)'), item)] += dt
            stretch[(b, item)] = stretch.get((b, item), 0) + dt
    out['stretches'] += list(stretch.values())


def scan_player(run, out):
    path = logread.find(run, 'player')
    if not path:
        return
    last = None
    for line in logread.lines(path):
        i = line.find('{"k":"s"')
        if i < 0:
            continue
        try:
            r = json.loads(line[i:])
        except ValueError:
            continue
        if r.get('hp') is None or r['hp'] <= 0 or r.get('b') in (None, '?'):
            continue
        t = r['t']
        dt = (t - last) / 10.0 if last is not None and 0 < t - last <= 20 else 0
        last = t
        if not dt or r.get('int') != 'help' or r.get('inc') or r.get('stat'):
            continue
        out['time'] += dt
        out['active'] += dt if r.get('ah') else 0
        out['other'] += dt if r.get('ih') else 0
        out['either'] += dt if (r.get('ah') or r.get('ih')) else 0
        for item in (r.get('ah'), r.get('ih')):
            if item:
                out['items'][item] += dt


def scan_swaps(path, out):
    """Hand swaps and held-item changes, on a 1 s grid for player and bots alike (the player log samples every 0.5 s, bots every
    1 s: turing.py's parity rule). A swap is the two hands' things trading places between grid samples; what follows it in the
    next 6 s says why: the free hand takes something up, the swapped-in thing goes away, the hands swap back, or nothing."""
    if not path:
        return
    seq = collections.defaultdict(list)  # body -> [(t, ah, ih)]
    for line in logread.lines(path):
        i = line.find('{')
        if i < 0 or '"k":"s"' not in line:
            continue
        try:
            r = json.loads(line[i:])
        except ValueError:
            continue
        b = r.get('b')
        if not b or b == '?' or r.get('hp') is None or r['hp'] <= 0 or r.get('t') is None or r.get('inc') or r.get('stat'):
            continue
        if r.get('int') not in (None, 'help'):
            continue
        s = seq[b]
        if s and r['t'] // 10 == s[-1][0] // 10:
            continue
        s.append((r['t'], r.get('ah'), r.get('ih')))
    for b, s in seq.items():
        for k in range(1, len(s)):
            (t0, a0, i0), (t1, a1, i1) = s[k - 1], s[k]
            if t1 - t0 > 20:
                continue
            out['time'] += (t1 - t0) / 10.0
            if (a0, i0) == (a1, i1):
                continue
            if a0 == i1 and i0 == a1:
                kind = 'both full' if a0 and i0 else ('to the free hand' if a0 else 'to the full hand')
                out['swaps'][kind] += 1
                out['swap_items'][a1 or i1] += 1
                after = 'nothing within 6 s'
                for t2, a2, i2 in s[k + 1:]:
                    if t2 - t1 > 60:
                        break
                    if (a2, i2) == (a1, i1):
                        continue
                    if (a2, i2) == (i1, a1):
                        after = 'swaps back'
                    elif not a1 and a2:
                        after = 'the free hand takes something up'
                    elif a1 and a2 != a1 and i2 == i1:
                        after = 'the swapped-in thing goes or changes'
                    else:
                        after = 'other hand change'
                    break
                out['swap_after'][after] += 1
            else:
                out['changes'] += 1
                before, now = collections.Counter(x for x in (a0, i0) if x), collections.Counter(x for x in (a1, i1) if x)
                for x in now - before:
                    out['taken'][x] += 1
                for x in before - now:
                    out['gone'][x] += 1
                # How long the new thing stays in hand: a quick in-and-out (a tool used and put back) or carried on
                for x in now - before:
                    held = 0
                    for t2, a2, i2 in s[k + 1:]:
                        if x not in (a2, i2) or t2 - t1 > 1200:
                            break
                        held = (t2 - t1) / 10.0
                    out['held_for'].append(held)


def report_swaps(target, runs):
    sets = (('bots', 'telemetry'), ('player', 'player'))
    print('%s: hand swaps (help intent, awake, 1 s grid)' % target)
    for who, kind in sets:
        d = {'time': 0.0, 'changes': 0, 'swaps': collections.Counter(), 'swap_items': collections.Counter(),
             'swap_after': collections.Counter(), 'taken': collections.Counter(), 'gone': collections.Counter(), 'held_for': []}
        for run in runs:
            scan_swaps(logread.find(run, kind), d)
        if not d['time']:
            continue
        mins = d['time'] / 60.0
        n = sum(d['swaps'].values())
        print('  %-7s %8.0f min: swaps %.3f/min (%d: %s), other held-item changes %.2f/min' % (
            who, mins, n / mins, n, ', '.join('%s %d' % kv for kv in d['swaps'].most_common()), d['changes'] / mins))
        if n:
            print('          then: ' + ', '.join('%s %d%%' % (k, round(100.0 * v / n)) for k, v in d['swap_after'].most_common()))
            print('          moved: ' + ', '.join('%s %d' % kv for kv in d['swap_items'].most_common(8)))
        if d['held_for']:
            hf = sorted(d['held_for'])
            print('          taken up and held: median %.0f s, under 5 s %d%%, over 60 s %d%%' % (
                statistics.median(hf), round(100.0 * sum(1 for h in hf if h < 5) / len(hf)),
                round(100.0 * sum(1 for h in hf if h > 60) / len(hf))))
            print('          taken up: ' + ', '.join('%s %d' % kv for kv in d['taken'].most_common(14)))
    print()


def blank():
    return {'time': 0.0, 'active': 0.0, 'other': 0.0, 'either': 0.0, 'items': collections.Counter(),
            'by_goal': collections.Counter(), 'goal_items': collections.Counter(), 'stretches': [], 'jobs': {}}


def pct(a, b):
    return 100.0 * a / b if b else float('nan')


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('dirs', nargs='+')
    ap.add_argument('--top', type=int, default=15)
    ap.add_argument('--swaps', action='store_true', help='hand swaps and held-item changes per minute, bots beside the player')
    args = ap.parse_args()
    if args.swaps:
        # All the dirs pooled into one report (the judge's player rounds are many small folders): run it once per set to compare
        runs = [r for target in args.dirs for r in runs_under(target)]
        report_swaps('%d dirs' % len(args.dirs) if len(args.dirs) > 1 else args.dirs[0], runs)
        return
    sets = []
    for target in args.dirs:
        bots, player = blank(), blank()
        runs = runs_under(target)
        for run in runs:
            scan_bots(run, bots)
            scan_player(run, player)
        print('%s (%d runs)' % (target, len(runs)))
        for who, d in (('bots between jobs', bots), ('player, help intent', player)):
            if not d['time']:
                continue
            print('  %-20s %7.0f s: something in the active hand %4.1f%%, the other %4.1f%%, either %4.1f%%' % (
                who, d['time'], pct(d['active'], d['time']), pct(d['other'], d['time']), pct(d['either'], d['time'])))
        st = sorted(bots['stretches'])
        if st:
            print('  held on between jobs: median %.0f s, 90%% %.0f s, longest %.0f s (%d times)' % (
                statistics.median(st), st[int(len(st) * 0.9)], st[-1], len(st)))
        if bots['time']:
            print('  items held longest between jobs (share of between-jobs time):')
            for item, s in bots['items'].most_common(args.top):
                print('    %5.1f%%  %s' % (pct(s, bots['time']), item))
            print('  the goals that took them up:')
            for g, s in bots['by_goal'].most_common(args.top):
                top = [it for (gg, it), _ in bots['goal_items'].most_common() if gg == g][:4]
                print('    %5.1f%%  %-34s %s' % (pct(s, bots['time']), g[:34], ', '.join(top)))
        if player['time']:
            print('  player items: ' + ', '.join('%s %.1f%%' % (it, pct(s, player['time'])) for it, s in player['items'].most_common(8)))
        print()
        sets.append((target, bots))
    # Two sets (before, after): what's held more between jobs now, by the goal that took it up and the item. A drop in humanness
    # from fuller hands (pool w1c+w1d, 2026-11-29) shows here as the pairs that gained the most share.
    if len(sets) == 2 and sets[0][1]['time'] and sets[1][1]['time']:
        (na, a), (nb, b) = sets
        share = lambda d, k: pct(d['goal_items'][k], d['time'])
        keys = set(a['goal_items']) | set(b['goal_items'])
        moved = sorted(keys, key=lambda k: share(b, k) - share(a, k))
        print('What is held more between jobs in %s than in %s (share of between-jobs time, by taking goal and item):' % (nb, na))
        for k in moved[::-1][:args.top]:
            print('    %+5.2f%%  (%4.2f -> %4.2f)  %-30s %s' % (share(b, k) - share(a, k), share(a, k), share(b, k), k[0][:30], k[1]))
        print('  and less:')
        for k in moved[:5]:
            print('    %+5.2f%%  (%4.2f -> %4.2f)  %-30s %s' % (share(b, k) - share(a, k), share(a, k), share(b, k), k[0][:30], k[1]))
        # By job: whose hands got fuller, and with what
        rows = []
        for job in set(a['jobs']) & set(b['jobs']):
            ja, jb = a['jobs'][job], b['jobs'][job]
            if ja['time'] < 1000 or jb['time'] < 1000:
                continue
            gain = collections.Counter({k: pct(jb['items'][k], jb['time']) - pct(ja['items'][k], ja['time'])
                                        for k in set(ja['items']) | set(jb['items'])})
            rows.append((pct(jb['either'], jb['time']) - pct(ja['either'], ja['time']), job, pct(ja['either'], ja['time']),
                         pct(jb['either'], jb['time']), ', '.join('%s %+.1f' % kv for kv in gain.most_common(3))))
        print('By job (either hand, share of its between-jobs time; the items that gained most):')
        for row in sorted(rows, reverse=True):
            print('    %+5.1f  %-24s %5.1f -> %5.1f   %s' % row)


if __name__ == '__main__':
    main()
