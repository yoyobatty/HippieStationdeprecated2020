#!/usr/bin/env python3
"""What bots did when the obvious way to a job failed (foundation/another_way.dm), over a Bot Shift batch or a round.

  python tools/bot_gym/another_way.py <batch or run dir>... [--list] [--last]

For each batch: how often a bot looked for another way, what it found it could do, which it went with, and how that ended:
  done          the job it was for was finished
  got it        (an item) it came back with one, whatever became of the job after
  gave up       it came to nothing. These are the wasted trips.
  cut short     something else took the bot off it, or the shift ended
and the jobs put aside, how many were gone back to and finished. --list prints every case with the run, time and name.
--last prints each case's last few lines as well. "game s" is the log's clock times the shift's speed, from summary.txt.
"""
import argparse
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402

LINE = re.compile(r'^\[[\d-]+ (\d\d):(\d\d):(\d\d(?:\.\d+)?)\].*?BOT AI: ([^:]+): (.*)$')
LOOK = re.compile(r'another way: (no way to .+?|no /obj/\S+) for (/datum/bot_goal/\S+), could (.*)$')
GO = re.compile(r'another way: going to (.+?), ([\d.]+)s after')
SPEED = re.compile(r'\(([\d.]+)x\)')


def runs_in(path):
    if logread.find(path, 'game'):
        return [path]
    subs = [os.path.join(path, n) for n in sorted(os.listdir(path), key=lambda n: (len(n), n))]
    return [s for s in subs if os.path.isdir(s) and logread.find(s, 'game')]


def speed_of(run):
    try:
        with open(os.path.join(run, 'summary.txt'), encoding='utf-8', errors='replace') as f:
            m = SPEED.search(f.read(2000))
            return float(m.group(1)) if m else 1.0
    except OSError:
        return 1.0


def read(run):
    """The run's cases: dicts of who, at, what (it lacked), goal, could, way, after, end, took."""
    cases, open_now, aside = [], {}, collections.Counter()
    back = {}
    speed = speed_of(run)
    path = logread.find(run, 'game')
    for raw in logread.lines(path) if hasattr(logread, 'lines') else open(path, encoding='utf-8', errors='replace'):
        m = LINE.match(raw.rstrip('\n'))
        if not m:
            continue
        at = int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))
        who, text = m.group(4), m.group(5)
        stamp = ':'.join(m.group(i) for i in (1, 2, 3))[:8]
        case = open_now.get(who)
        if case:
            case['lines'].append(f'{stamp} {text}')
        look = LOOK.match(text)
        if look:
            case = dict(run=os.path.basename(run), who=who, at=stamp, t=at, what=look.group(1), goal=look.group(2),
                        could=look.group(3), way=None, after=None, end=None, took=None, lines=[f'{stamp} {text}'],
                        item=look.group(1).startswith('no /obj'))
            if open_now.get(who) and not open_now[who]['end']:
                open_now[who]['end'] = 'gave up' if open_now[who]['goal'] == case['goal'] else 'cut short'
            cases.append(case)
            open_now[who] = case
            continue
        if text.startswith('another way: leaving'):
            aside['put aside'] += 1
        if text.startswith('another way: back to'):
            aside['gone back to'] += 1
            back[who] = text
        if who in back and 'succeeded (target' in text and 'acquire' not in text:
            aside['and finished'] += 1
            del back[who]
        elif who in back and 'giving up on' in text:
            del back[who]
        if not case or case['end']:
            continue
        go = GO.match(text)
        if go:
            case['way'], case['after'] = go.group(1), float(go.group(2))
            continue
        end = None
        if text.startswith(f"goal {case['goal']} succeeded"):
            end = 'done'
        elif text.startswith(f"giving up on {case['goal']} ") or text.startswith(f"dropping {case['goal']}"):
            end = 'gave up' if text.startswith('giving') else 'cut short'
            if end == 'gave up' and case.get('got'):
                end = 'got it'
        elif case['item'] and text.startswith(f"resuming {case['goal']} "):
            case['got'] = case.get('sub_ok')
        elif case['item'] and 'succeeded (target' in text:
            case['sub_ok'] = True
        elif case['item'] and text.startswith('giving up on'):
            case['sub_ok'] = False
        if end:
            case['end'] = end
            case['took'] = (at - case['t']) * speed
    for case in cases:
        if not case['end']:
            case['end'] = 'got it' if case.get('got') else 'cut short'
    return cases, aside


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('dirs', nargs='+')
    ap.add_argument('--list', action='store_true')
    ap.add_argument('--last', action='store_true')
    args = ap.parse_args()
    for d in args.dirs:
        cases, aside, runs = [], collections.Counter(), runs_in(d)
        for run in runs:
            c, a = read(run)
            cases += c
            aside += a
        went = [c for c in cases if c['way']]
        print(f"{d}: {len(runs)} rounds, looked {len(cases)} times, {len(went)} with another way to try")
        table = collections.defaultdict(collections.Counter)
        for c in went:
            table[c['way']][c['end']] += 1
        for way, ends in sorted(table.items(), key=lambda kv: -sum(kv[1].values())):
            took = sorted(c['took'] for c in went if c['way'] == way and c['end'] == 'done')
            mid = f", median {took[len(took) // 2]:.0f} game s to done" if took else ''
            print(f"  {way}: {sum(ends.values())} ({', '.join(f'{n} {e}' for e, n in ends.most_common())}){mid}")
        none = collections.Counter((c['what'] if c['item'] else 'no way there', c['goal'].split('bot_goal/')[-1])
                                   for c in cases if not c['way'])
        for (what, goal), n in none.most_common(15):
            print(f"  nothing for it: {n} {what} ({goal})")
        print('  ' + (', '.join(f'{n} {k}' for k, n in aside.items()) or 'nothing put aside'))
        if args.list:
            for c in cases:
                took = f", {c['took']:.0f} game s" if c['took'] is not None else ''
                print(f"    {c['run']} {c['at']} {c['who']}: {c['what']} for {c['goal'].split('bot_goal/')[-1]}; could {c['could']}; "
                      f"{c['way'] or '-'}: {c['end']}{took}")
                if args.last:
                    for text in c['lines'][-6:]:
                        print('        ' + text[:200])


if __name__ == '__main__':
    main()
