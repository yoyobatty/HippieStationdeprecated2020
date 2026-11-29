#!/usr/bin/env python3
"""One Turing-judge feature's mean (or the judge's humanness itself) by group (job, goal, state or name) in two sets of runs, and
each group's part in the change of the overall mean.

turing.py score --pulls says which feature moved between two batches; this says whose windows moved it. Written for the w1 batches
(2026-11-29): bots between jobs stood beside somebody twice as often after (adjacent_frac 0.068 -> 0.125), and humanness fell 0.014
with no single goal in turing.py's table to blame, as its table leaves out goals that are new in the second set.

Usage: python tools/bot_gym/feature_by_group.py MODEL FEATURE BEFORE AFTER [--by job] [--state wander] [--min 50] [--top 15]
  MODEL    a turing.py train folder
  FEATURE  a feature name, e.g. adjacent_frac, or "humanness" for the judge's P(human)
  BEFORE, AFTER  run or batch folders
  --state  only windows in this bot state (wander, goal, combat, arrest); default all
Each group's part: its share of the after windows times (its after mean - the overall before mean), less its share of the before
windows times (its before mean - the overall before mean). The parts add up to the overall change, new groups included.
"""
import argparse
import collections
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import turing  # noqa: E402


def group_means(target, win, feature, by, state, judge=None):
    sums = collections.defaultdict(lambda: [0.0, 0])
    for run in turing.runs_under(target):
        ws = [w for w in turing.load_round(run, win)['windows'] if w[0] == 0]
        probs = judge.prob(turing.matrix(ws, judge.cols)) if (judge is not None and ws) else None
        for i, w in enumerate(ws):
            meta = w[2]
            if state and meta.get('state') != state:
                continue
            v = float(probs[i]) if probs is not None else w[1].get(feature)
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
    judge = turing.Judge.load(os.path.join(args.model, 'model.json'))
    win = judge.meta['win']
    use = judge if args.feature == 'humanness' else None
    a = group_means(args.before, win, args.feature, args.by, args.state, use)
    b = group_means(args.after, win, args.feature, args.by, args.state, use)
    total_a = sum(n for _, n in a.values()) or 1
    total_b = sum(n for _, n in b.values()) or 1
    overall_a = sum(m * n for m, n in a.values()) / total_a
    overall_b = sum(m * n for m, n in b.values()) / total_b
    rows = []
    for g in set(a) | set(b):
        ma, na = a.get(g, (overall_a, 0))
        mb, nb = b.get(g, (overall_a, 0))
        if na < args.min and nb < args.min:
            continue
        part = nb / total_b * (mb - overall_a) - na / total_a * (ma - overall_a)
        rows.append((part, g, ma if na else float('nan'), na, mb if nb else float('nan'), nb))
    rows.sort(key=lambda r: r[0])
    print('%s by %s%s: overall %.4f -> %.4f (%+.4f); the groups that pulled it down most, then up' % (
        args.feature, args.by, ', state ' + args.state if args.state else '', overall_a, overall_b, overall_b - overall_a))
    for row in rows[:args.top] + [None] + rows[::-1][:5]:
        if row is None:
            print('  ...')
            continue
        part, g, ma, na, mb, nb = row
        print('  %+8.4f  %-30s %7.3f -> %7.3f   (%d -> %d windows)' % (part, g[:30], ma, mb, na, nb))


if __name__ == '__main__':
    main()
