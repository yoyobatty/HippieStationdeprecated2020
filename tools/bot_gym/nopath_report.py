#!/usr/bin/env python3
"""Give-ups and route searches that found nothing, across Bot Shift batches or rounds, side by side: the numbers the blocker work
(2026-12-03) was judged by, in one pass over each round's game.log and bot trace.

  python tools/bot_gym/nopath_report.py <batch or run dir>... [--top N] [--win SECS]

Each argument is one column (a batch dir of run*/ rounds, or one round). For each it counts:
  give-ups            "giving up - can't get past X", and of them a person, a door or something else (the bot's last obstruction check
                      on X says which)
  re-give-ups         a give-up on the same bot and blocker within --win wall seconds of the last (default 2 s, about 18 s of game at 9x)
  no-path lines       "no path to X" (one per failed route search the bot logged)
  same-tile repeats   a bot's 3rd or later "no path to" the same tile within --win wall seconds: asking again what it was just told
  stroll no-paths     stroll picks (kind wander) that found no route in any pass ("couldn't reach ... no path found in any pass"), the
                      bursts of 3 or more failing in the same stroll (each pick within 1 wall second of the last), and picks made shut in
Then, per column, the bots with the most stroll no-paths (and the box their strolls set out from: a few tiles across is a bot stuck in a
pocket it doesn't know it's in, Jamie Novak in Bot Shift blockers9 run2, 238 picks between fire-shut firelocks), and what kept asking
in the same-tile repeats (pursuit kind, step, goal).

Wall times: timewarp runs shifts 6-11x, so a second of log is several of game. Needs the bot trace (bot_trace.log.zst, or the
BOT AI VERBOSE lines of older rounds) for the pursuit kinds, steps and the stroll origins.
"""
import argparse
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402

TIME = re.compile(r'^\[[\d-]+ (\d\d):(\d\d):(\d\d(?:\.\d+)?)\]')
GIVEUP = re.compile(r"BOT AI: ([^:]+): giving up - can't get past (.+)$")
DOOR = re.compile(r'BOT AI VERBOSE: ([^:]+): obstruction check: door (.+?) @ \(\d+,\d+,\d+\) is dense')
OBJ = re.compile(r'BOT AI VERBOSE: ([^:]+): obstruction check: (.+?) \((/[\w/]+)\) actually blocks')
NOPATH = re.compile(r"BOT AI: ([^:]+): no path to (.+?) @ \((\d+),(\d+),(\d+)\)")
STROLL_FAIL = re.compile(r"BOT AI: ([^:]+): couldn't reach (?!item |locker ).+? in .+?, (?:avoiding it for a while|trying another spot) \(no path found in any pass")
WANDER = re.compile(r"BOT AI: ([^:]+): wandering to .+?(, shut in here)?$")
PURSUE = re.compile(r"BOT AI VERBOSE: ([^:]+): pursue\(.+?, kind=(\w+), force=\d\) from \((\d+),(\d+),(\d+)\)")
STEP = re.compile(r"BOT AI VERBOSE: ([^:]+): run_current_step: step \d+/\d+ \(/datum/bot_step/(\S+)\)")
STRAT = re.compile(r"BOT AI: ([^:]+): trying /datum/bot_strategy/\S+ for /datum/bot_goal/(\S+)")


def secs(line):
    m = TIME.match(line)
    return int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3)) if m else None


def runs_in(path):
    """A round dir, or a batch dir holding run*/ round dirs."""
    if logread.find(path, 'game') or logread.find(path, 'trace'):
        return [path]
    out = []
    for name in sorted(os.listdir(path), key=lambda n: (len(n), n)):
        sub = os.path.join(path, name)
        if os.path.isdir(sub) and (logread.find(sub, 'game') or logread.find(sub, 'trace')):
            out.append(sub)
    return out


class Column:
    def __init__(self, path):
        self.path = path
        self.runs = 0
        self.giveups = 0
        self.kinds = collections.Counter()  # person / door / other
        self.regive = 0
        self.regive_pairs = collections.Counter()
        self.nopath = 0
        self.repeats = 0
        self.repeat_by = collections.Counter()
        self.repeat_example = {}
        self.stroll_nopath = 0
        self.stroll_shut_in = 0
        self.bursts = 0
        self.burst_picks = 0
        self.stroll_bots = collections.Counter()
        self.stroll_box = {}

    def scan(self, run, win):
        self.runs += 1
        rn = os.path.basename(os.path.normpath(run))
        last_block = {}
        last_giveup = {}
        hist = collections.defaultdict(list)
        kind = {}
        step = {}
        goal = {}
        origin = {}
        shut_in = {}
        last_fail = {}
        streak = collections.Counter()
        for line in logread.bot_lines(run):
            if 'BOT AI' not in line:
                continue
            m = PURSUE.search(line)
            if m:
                bot = m.group(1).strip()
                kind[bot] = m.group(2)
                origin[bot] = (int(m.group(3)), int(m.group(4)), int(m.group(5)))
                continue
            m = STEP.search(line)
            if m:
                step[m.group(1).strip()] = m.group(2)
                continue
            m = STRAT.search(line)
            if m:
                goal[m.group(1).strip()] = m.group(2)
                continue
            m = WANDER.search(line)
            if m:
                bot = m.group(1).strip()
                goal[bot] = '(stroll)'
                shut_in[bot] = bool(m.group(2))
                continue
            m = DOOR.search(line)
            if m:
                last_block[m.group(1).strip()] = (m.group(2), 'door')
                continue
            m = OBJ.search(line)
            if m:
                last_block[m.group(1).strip()] = (m.group(2), m.group(3))
                continue
            m = GIVEUP.search(line)
            if m:
                bot, what = m.group(1).strip(), m.group(2).strip()
                self.giveups += 1
                lb = last_block.get(bot)
                k = 'other'
                if lb and lb[0] == what:
                    k = 'person' if lb[1].startswith('/mob/living/carbon/human') else ('door' if lb[1] == 'door' else 'other')
                self.kinds[k] += 1
                t = secs(line)
                key = (bot, what)
                if key in last_giveup and t is not None and t - last_giveup[key] <= win:
                    self.regive += 1
                    self.regive_pairs[(rn,) + key] += 1
                last_giveup[key] = t
                continue
            m = NOPATH.search(line)
            if m:
                self.nopath += 1
                bot = m.group(1).strip()
                t = secs(line)
                h = hist[(bot, m.group(3), m.group(4), m.group(5))]
                h.append(t)
                while h and t - h[0] > win:
                    h.pop(0)
                if len(h) >= 3:
                    self.repeats += 1
                    kd = kind.get(bot, '?')
                    k = (kd, '-' if kd == 'wander' else step.get(bot, '?'), goal.get(bot, '?'))
                    self.repeat_by[k] += 1
                    self.repeat_example.setdefault(k, '%s %s %s' % (rn, bot, line[12:24]))
                continue
            m = STROLL_FAIL.search(line)
            if m:
                bot = m.group(1).strip()
                t = secs(line)
                self.stroll_nopath += 1
                if shut_in.get(bot):
                    self.stroll_shut_in += 1
                self.stroll_bots[(rn, bot)] += 1
                o = origin.get(bot)
                if o:
                    box = self.stroll_box.setdefault((rn, bot), [o[0], o[1], o[0], o[1]])
                    box[0], box[1] = min(box[0], o[0]), min(box[1], o[1])
                    box[2], box[3] = max(box[2], o[0]), max(box[3], o[1])
                if bot in last_fail and t - last_fail[bot] <= 1.0:
                    streak[bot] += 1
                else:
                    streak[bot] = 1
                if streak[bot] == 3:
                    self.bursts += 1
                    self.burst_picks += 3
                elif streak[bot] > 3:
                    self.burst_picks += 1
                last_fail[bot] = t


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('dirs', nargs='+')
    ap.add_argument('--top', type=int, default=8)
    ap.add_argument('--win', type=float, default=2.0, help='wall seconds for re-give-ups and same-tile repeats (default 2)')
    a = ap.parse_args()
    cols = []
    for d in a.dirs:
        c = Column(d)
        for run in runs_in(d):
            c.scan(run, a.win)
        cols.append(c)
    names = [os.path.basename(os.path.normpath(c.path)) for c in cols]
    w = max(12, max(len(n) for n in names) + 2)
    print('%-44s' % '' + ''.join('%*s' % (w, n) for n in names))
    rows = [
        ('rounds', lambda c: c.runs),
        ("give-ups \"can't get past\"", lambda c: c.giveups),
        ('  of them a person', lambda c: c.kinds['person']),
        ('  of them a door', lambda c: c.kinds['door']),
        ('  of them something else', lambda c: c.kinds['other']),
        ('same give-up again within %g s' % a.win, lambda c: c.regive),
        ('"no path to" lines', lambda c: c.nopath),
        ('same-tile no-path repeats (3rd+ in %g s)' % a.win, lambda c: c.repeats),
        ('stroll picks with no path', lambda c: c.stroll_nopath),
        ('  of them picked shut in', lambda c: c.stroll_shut_in),
        ('  bursts of 3+ in one stroll', lambda c: c.bursts),
        ('  picks in those bursts', lambda c: c.burst_picks),
    ]
    for label, f in rows:
        print('%-44s' % label + ''.join('%*d' % (w, f(c)) for c in cols))
    for c, n in zip(cols, names):
        print('\n== %s: most stroll no-paths (box the strolls set out from: x-range x y-range)' % n)
        for (rn, bot), k in c.stroll_bots.most_common(a.top):
            b = c.stroll_box.get((rn, bot))
            box = '%dx%d at (%d,%d)' % (b[2] - b[0] + 1, b[3] - b[1] + 1, b[0], b[1]) if b else '?'
            print('%6d %-6s %-22s %s' % (k, rn, bot, box))
        print('-- same-tile repeats by kind / step / goal')
        for k, m in c.repeat_by.most_common(a.top):
            print('%6d %-8s %-28s %-26s %s' % (m, k[0], k[1], k[2], c.repeat_example[k]))
        print('-- same give-up again within %g s, top pairs' % a.win)
        for k, m in c.regive_pairs.most_common(min(a.top, 5)):
            print('%6d %s' % (m, ' | '.join(k)))


if __name__ == '__main__':
    main()
