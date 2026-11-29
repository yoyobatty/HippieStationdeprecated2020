#!/usr/bin/env python3
"""One Turing-judge feature's mean by group (job, goal, state or name) in two sets of runs, the groups that moved most first.

turing.py score --pulls says which feature moved between two batches; this says whose windows moved it. Written for the w1e batch
(2026-11-29), where bots between jobs stood beside somebody twice as often after (adjacent_frac 0.068 -> 0.125) and the question was
which job's duties did it.

Usage: python tools/bot_gym/feature_by_group.py MODEL FEATURE BEFORE AFTER [--by job] [--state wander] [--min 50] [--top 15]
  MODEL    a turing.py train folder (for the window length)
  FEATURE  a feature name, e.g. adjacent_frac
  BEFORE, AFTER  run or batch folders
  --state  only windows in this bot state (wander, goal, combat, arrest); default all
"""
import argparse
import collections
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import turing  # noqa: E402


def group_means(target, win, feature, by, state):
    sums = collections.defaultdict(lambda: [0.0, 0])
    for run in turing.runs_under(target):
        for w in turing.load_round(run, win)['windows']:
            if w[0] != 0:
                continue
            meta = w[2]
            if state and meta.get('state') != state:
                continue
            v = w[1].get(feature)
            if v is None or v != v:
                continue
            g = meta.get(by) or '-'
            sums[g][0] += v
            sums[g][1] += 1
    return {g: (s / n, n) for g, (s, n) in sums.items() if n}


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('model')
    ap.add_argument('feature')
    ap.add_argument('before')
    ap.add_argument('after')
    ap.add_argument('--by', default='job', choices=['job', 'goal', 'state', 'name'])
    ap.add_argument('--state', default='')
    ap.add_argument('--min', type=int, default=50)
    ap.add_argument('--top', type=int, default=15)
    args = ap.parse_args()
    meta = json.load(open(os.path.join(args.model, 'model.json')))
    win = meta.get('meta', meta).get('win', 30)
    a = group_means(args.before, win, args.feature, args.by, args.state)
    b = group_means(args.after, win, args.feature, args.by, args.state)
    rows = []
    for g in set(a) & set(b):
        if a[g][1] < args.min or b[g][1] < args.min:
            continue
        # weight: how much this group moves the overall mean (change times its share of the after windows)
        rows.append((b[g][0] - a[g][0], g, a[g], b[g]))
    total_b = sum(n for _, n in b.values()) or 1
    rows.sort(key=lambda r: -abs(r[0]) * r[3][1] / total_b)
    print('%s by %s%s: before -> after (windows), the groups that move the total most first' % (
        args.feature, args.by, ', state ' + args.state if args.state else ''))
    for d, g, (ma, na), (mb, nb) in rows[:args.top]:
        print('  %+7.3f  %-30s %7.3f -> %7.3f   (%d -> %d)' % (d, g[:30], ma, mb, na, nb))


if __name__ == '__main__':
    main()
