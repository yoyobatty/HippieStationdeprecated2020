#!/usr/bin/env python3
"""How each job's bots spend a shift: work, leisure, between jobs (wandering with no goal), fighting or arresting, and the goals the work
time goes on. For deciding which jobs need more to do: a job whose bots spend most of the shift between jobs or on breaks has run out
of work the code gives it, whatever the gym says.

Usage: python tools/bot_gym/job_time.py [--top 6] [--min 600] <run or batch dir>...
  python tools/bot_gym/job_time.py data/logs/shift_batch/walk1128_after data/logs/shift_batch/hands1128_after
Output: one line per job (most time between jobs first; jobs with less than --min awake bot-seconds left out): bots, awake bot-minutes,
the share at work, on leisure, between jobs, fighting or arresting, the number of different work goals, and the --top work goals by time.

Leisure goals are the ones with off_duty = TRUE in hippiestation/code/modules/bots_ai (read from the source, so a new one counts), plus
the everyday breaks listed in LEISURE below. Times are game time from the twice-a-second samples (their "t"), so timewarp doesn't stretch
them; samples at hp <= 0 are left out. The job is the one the bot spawned with (bot_telemetry's spawn event).
"""
import argparse
import collections
import glob
import json
import os
import re

import logread

HERE = os.path.dirname(os.path.abspath(__file__))
BOTS_AI = os.path.join(HERE, '..', '..', 'hippiestation', 'code', 'modules', 'bots_ai')
LEISURE = {'have_drink', 'have_meal', 'take_a_break', 'smoke', 'buy_smokes', 'play_arcade', 'pet_animal', 'work_out', 'sit_down',
           'hang_out', 'chat', 'read_book', 'perform'}


def off_duty_goals():
    """Short goal names (as telemetry writes them) of every goal type the source marks off_duty = TRUE."""
    found = set()
    for path in glob.glob(os.path.join(BOTS_AI, '**', '*.dm'), recursive=True):
        current = None
        with open(path, encoding='utf-8', errors='replace') as f:
            for line in f:
                m = re.match(r'^/datum/bot_goal/([A-Za-z0-9_/]+)\s*$', line)
                if m:
                    current = m.group(1)
                    continue
                if line and not line[0].isspace():
                    current = None
                if current and re.match(r'^\s+off_duty\s*=\s*TRUE', line):
                    found.add(current)
    return found


def runs_under(path):
    if logread.find(path, 'telemetry'):
        return [path]
    return sorted({os.path.dirname(p) for p in glob.glob(os.path.join(path, '**', 'bot_telemetry.jsonl*'), recursive=True)})


def scan(run, leisure, jobs):
    job_of = {}
    last_t = {}
    for line in logread.lines(logread.find(run, 'telemetry')):
        i = line.find('{')
        if i < 0:
            continue
        if '"ev":"spawn"' in line:
            try:
                r = json.loads(line[i:])
            except ValueError:
                continue
            if r.get('b') and r.get('job'):
                job_of.setdefault(r['b'], r['job'])
            continue
        if '"k":"s"' not in line:
            continue
        try:
            r = json.loads(line[i:])
        except ValueError:
            continue
        b, t = r.get('b'), r.get('t')
        if b is None or t is None or r.get('hp') is None or r['hp'] <= 0:
            continue
        dt = (t - last_t[b]) / 10.0 if b in last_t and 0 < t - last_t[b] <= 20 else 0
        last_t[b] = t
        if not dt:
            continue
        j = jobs[job_of.get(b, '(no job)')]
        j['bots'].add((run, b))
        j['time'] += dt
        st, g = r.get('st') or '', r.get('g') or ''
        if st in ('combat', 'arrest'):
            j['fight'] += dt
        elif not g:
            j['between'] += dt
        elif g.split('/')[0] in leisure or g in leisure:
            j['leisure'] += dt
        else:
            j['work'] += dt
            j['goals'][g.split('/')[0]] += dt


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('dirs', nargs='+')
    ap.add_argument('--top', type=int, default=6)
    ap.add_argument('--min', type=float, default=600, help='awake bot-seconds a job needs to be listed')
    args = ap.parse_args()
    leisure = LEISURE | {g.split('/')[0] for g in off_duty_goals()} | off_duty_goals()
    jobs = collections.defaultdict(lambda: {'bots': set(), 'time': 0.0, 'work': 0.0, 'leisure': 0.0, 'between': 0.0, 'fight': 0.0,
                                            'goals': collections.Counter()})
    runs = [r for d in args.dirs for r in runs_under(d)]
    for run in runs:
        scan(run, leisure, jobs)
    print('%d runs. Leisure goals: %s' % (len(runs), ', '.join(sorted(leisure))))
    print('%-26s %4s %7s  %5s %5s %5s %5s  %5s  %s' % ('job', 'bots', 'b-min', 'work', 'leis', 'betw', 'fight', 'goals', 'work goals by time'))
    for job, j in sorted(jobs.items(), key=lambda kv: -kv[1]['between'] / max(kv[1]['time'], 1)):
        if j['time'] < args.min:
            continue
        T = j['time']
        top = ', '.join('%s %.0f%%' % (g, 100 * s / T) for g, s in j['goals'].most_common(args.top))
        print('%-26s %4d %7.0f  %4.0f%% %4.0f%% %4.0f%% %4.0f%%  %5d  %s' % (
            job[:26], len(j['bots']), T / 60, 100 * j['work'] / T, 100 * j['leisure'] / T, 100 * j['between'] / T, 100 * j['fight'] / T,
            len(j['goals']), top))


if __name__ == '__main__':
    main()
