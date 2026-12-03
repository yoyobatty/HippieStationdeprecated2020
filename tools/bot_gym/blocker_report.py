"""What bots gave up getting past ("giving up - can't get past X"), across one or more rounds or batches, and how the thing moved.

  python tools/bot_gym/blocker_report.py <run or batch dir>... [--kind REGEX] [--examples N]

For each give-up it takes the bot's last few "obstruction check: X ... actually blocks ... -> T @ (x,y,z)" lines for the same blocker (the
tile it wanted, which X stood on) and the bot's tile from the next "from (x,y,z)" line, and calls the blocker:
  still     on the same tile every time (a door, a desk, a parked cart, somebody stood there)
  away      moving the way the bot was going: it was walking behind it (a MULE driving ahead down a hall)
  coming    moving at the bot: head on
  across    moving, but neither way
Names are grouped with their numbers taken out ("the MULEbot (#1)" and "(#2)" are one row; "Cell 3" is "Cell").
Reads game.log and the bot trace through logread.bot_lines(), so it needs the trace (bot_trace.log.zst, or game.log's BOT AI VERBOSE lines in older rounds).
"""
import argparse
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402

TIME = re.compile(r'^\[[\d-]+ (\d\d):(\d\d):(\d\d(?:\.\d+)?)\]')
OBSTRUCT = re.compile(r'BOT AI VERBOSE: ([^:]+): obstruction check: (.+?) \(/[\w/]+\) actually blocks .*? @ \((\d+),(\d+),(\d+)\)')
GIVEUP = re.compile(r'BOT AI: ([^:]+): giving up - can\'t get past (.+)$')
FROM = re.compile(r'BOT AI VERBOSE: ([^:]+): pursue\(.*\) from \((\d+),(\d+),(\d+)\)')


def seconds(line):
    m = TIME.match(line)
    if not m:
        return None
    return int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))


def kind_of(name):
    name = re.sub(r'^(the|a|an) ', '', name.strip())
    name = re.sub(r'\(#\d+\)', '', name)
    name = re.sub(r'\d+', '', name)
    return re.sub(r'\s+', ' ', name).strip()


def runs_in(path):
    """A round dir, or a batch dir holding run*/ round dirs."""
    if logread.find(path, 'game') or logread.find(path, 'trace'):
        return [path]
    out = []
    for name in sorted(os.listdir(path)):
        sub = os.path.join(path, name)
        if os.path.isdir(sub) and (logread.find(sub, 'game') or logread.find(sub, 'trace')):
            out.append(sub)
    return out


def classify(tiles, bot_at):
    if len(set(tiles)) <= 1:
        return 'still'
    first, last = tiles[0], tiles[-1]
    if first[2] != last[2]:
        return 'across'
    moved = (last[0] - first[0], last[1] - first[1])
    if not bot_at or bot_at[2] != last[2]:
        return 'across'
    heading = (last[0] - bot_at[0], last[1] - bot_at[1])
    dot = moved[0] * heading[0] + moved[1] * heading[1]
    if dot > 0:
        return 'away'
    if dot < 0:
        return 'coming'
    return 'across'


def scan(run, events):
    recent = collections.defaultdict(list)  # bot -> [(secs, blocker, tile)]
    waiting = []  # give-ups waiting for the bot's tile: [bot, secs, blocker, tiles]
    for line in logread.bot_lines(run):
        line = line.rstrip('\n')
        t = seconds(line)
        if t is None:
            continue
        m = OBSTRUCT.search(line)
        if m:
            bot, blocker = m.group(1).strip(), m.group(2)
            lst = recent[bot]
            lst.append((t, blocker, (int(m.group(3)), int(m.group(4)), int(m.group(5)))))
            if len(lst) > 12:
                del lst[0]
            continue
        m = GIVEUP.search(line)
        if m:
            bot, blocker = m.group(1).strip(), m.group(2).strip()
            tiles = [tile for (when, b, tile) in recent[bot] if b == blocker and t - when <= 5]
            waiting.append([bot, t, blocker, tiles])
            continue
        m = FROM.search(line)
        if m:
            bot = m.group(1).strip()
            for w in [w for w in waiting if w[0] == bot and t - w[1] <= 2]:
                waiting.remove(w)
                events.append((run, w[1], bot, w[2], classify(w[3], (int(m.group(2)), int(m.group(3)), int(m.group(4))))))
        # a give-up with no pursuit after it within 2 s: the bot's tile isn't known
        while waiting and t - waiting[0][1] > 2:
            w = waiting.pop(0)
            events.append((run, w[1], w[0], w[2], classify(w[3], None)))
    for w in waiting:
        events.append((run, w[1], w[0], w[2], classify(w[3], None)))


def clock(secs):
    secs = int(secs)
    return '%02d:%02d:%02d' % (secs // 3600, secs // 60 % 60, secs % 60)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('dirs', nargs='+')
    ap.add_argument('--kind', help='only blockers whose name matches this regex')
    ap.add_argument('--examples', type=int, default=3, help='examples shown per row (default 3)')
    args = ap.parse_args(argv)
    events = []
    rounds = []
    for d in args.dirs:
        rounds += runs_in(d)
    for run in rounds:
        scan(run, events)
    if args.kind:
        events = [e for e in events if re.search(args.kind, e[3], re.I)]
    table = collections.defaultdict(collections.Counter)
    examples = collections.defaultdict(list)
    for run, t, bot, blocker, how in events:
        k = kind_of(blocker)
        table[k][how] += 1
        if len(examples[(k, how)]) < args.examples:
            examples[(k, how)].append('%s %s %s' % (os.path.basename(os.path.normpath(run)), clock(t), bot))
    print('%d give-ups in %d rounds' % (len(events), len(rounds)))
    print('%-40s %6s %6s %6s %6s %6s' % ('blocker', 'all', 'still', 'away', 'coming', 'across'))
    for k, c in sorted(table.items(), key=lambda kv: -sum(kv[1].values())):
        print('%-40s %6d %6d %6d %6d %6d' % (k[:40], sum(c.values()), c['still'], c['away'], c['coming'], c['across']))
    if args.examples:
        print()
        for k, c in sorted(table.items(), key=lambda kv: -sum(kv[1].values()))[:10]:
            for how in ('still', 'away', 'coming', 'across'):
                if examples[(k, how)]:
                    print('%s, %s: %s' % (k, how, '; '.join(examples[(k, how)])))


if __name__ == '__main__':
    main(sys.argv[1:])
