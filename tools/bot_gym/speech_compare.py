#!/usr/bin/env python3
"""How the bot crew's talk compares with the logged player's (PLAYER_LOG_CKEY), in the live rounds they were both in.

Usage: python tools/bot_gym/speech_compare.py [logs root, default data/logs] [--ckey yoyobatty] [--min-lines 5]

Live rounds aren't timewarped, so lines per minute are real minutes for both. For each round with at least --min-lines spoken or radio
lines from the player: the round's span (first to last log line), the player's lines said aloud and on the radio, and the bots' (every
`bot-` key) per bot-minute; then over all of them, the player's rate against the bots' median rate, the share of a speaker's lines
that are a line it said before in the round (own repeats), and the share that come in bursts (3+ in 10 s). The speech_report.py
numbers for Bot Shifts are timewarped; these are the reference they should be judged against.
"""
import collections
import glob
import html
import os
import re
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402

TIME = re.compile(r"^\[(\d{4}-\d\d-\d\d) (\d\d):(\d\d):(\d\d)")
SAY = re.compile(r"\] SAY: ([^/]+)/\(([^)]+)\) \"(.*)\"")
RADIO = re.compile(r"\] TCOMMS: ([^/\s]+)/\(([^)]+)\) \[[^\]]+\][^\"]*\"(.*?)\" \(language")


def secs(line):
    m = TIME.match(line)
    if not m:
        return None
    _, h, mi, s = m.groups()
    return int(h) * 3600 + int(mi) * 60 + int(s)


def round_stats(run, ckey):
    game = logread.find(run, "game")
    if not game:
        return None
    first = last = None
    talk = collections.defaultdict(list)  # key -> [(t, text, radio)]
    for line in logread.lines(game):
        t = secs(line)
        if t is None:
            continue
        first = t if first is None else first
        last = t
        m = SAY.search(line)
        radio = False
        if not m:
            m = RADIO.search(line)
            radio = True
        if m:
            key, _name, text = m.groups()
            talk[key].append((t, html.unescape(text).lower().strip(), radio))
    if first is None:
        return None
    radio_log = logread.find(run, "telecomms.log")
    if radio_log:
        for line in logread.lines(radio_log):
            t = secs(line)
            m = RADIO.search(line)
            if t is not None and m:
                key, _name, text = m.groups()
                talk[key].append((t, html.unescape(text).lower().strip(), True))
        for key in talk:
            talk[key].sort(key=lambda x: x[0])
    player = [v for k, v in talk.items() if k.lower() == ckey]
    return first, last, talk, (player[0] if player else [])


def repeats_and_bursts(lines):
    seen = set()
    rep = 0
    burst = 0
    times = [t for t, _, _ in lines]
    for i, (t, text, _) in enumerate(lines):
        if text in seen:
            rep += 1
        seen.add(text)
        if i >= 2 and times[i] - times[i - 2] <= 10:
            burst += 1
    return rep, burst


def main(argv):
    root = "data/logs"
    ckey = "yoyobatty"
    min_lines = 5
    args = list(argv)
    if "--ckey" in args:
        ckey = args[args.index("--ckey") + 1].lower()
    if "--min-lines" in args:
        min_lines = int(args[args.index("--min-lines") + 1])
    rest = [a for i, a in enumerate(args) if not a.startswith("--") and (i == 0 or not args[i - 1].startswith("--"))]
    if rest:
        root = rest[0]
    runs = sorted({os.path.dirname(p) for p in glob.glob(os.path.join(root, "**", "player_telemetry.jsonl*"), recursive=True)})
    p_rates, b_rates = [], []
    p_said = p_radio = p_rep = p_burst = 0
    b_said = b_radio = b_rep = b_burst = 0
    rounds = 0
    for run in runs:
        st = round_stats(run, ckey)
        if not st:
            continue
        first, last, talk, player = st
        if len(player) < min_lines:
            continue
        minutes = max(1.0, (last - first) / 60)
        rounds += 1
        p_rates.append(len(player) / minutes)
        p_said += sum(1 for _, _, r in player if not r)
        p_radio += sum(1 for _, _, r in player if r)
        r, b = repeats_and_bursts(player)
        p_rep += r
        p_burst += b
        for key, lines in talk.items():
            if not key.startswith("bot-"):
                continue
            b_rates.append(len(lines) / minutes)
            b_said += sum(1 for _, _, rr in lines if not rr)
            b_radio += sum(1 for _, _, rr in lines if rr)
            r, b = repeats_and_bursts(lines)
            b_rep += r
            b_burst += b
    if not rounds:
        print("no live rounds with %d+ lines from %s under %s" % (min_lines, ckey, root))
        return 1
    p_total = p_said + p_radio
    b_total = b_said + b_radio
    print("%d live rounds with the player talking" % rounds)
    print("lines a minute: player median %.2f (range %.2f-%.2f); bots median %.2f per bot (%d bot-rounds)" % (
        statistics.median(p_rates), min(p_rates), max(p_rates), statistics.median(b_rates) if b_rates else 0, len(b_rates)))
    print("on the radio: player %d%% of lines, bots %d%%" % (100 * p_radio // max(1, p_total), 100 * b_radio // max(1, b_total)))
    print("a line said again: player %d%% of lines, bots %d%%" % (100 * p_rep // max(1, p_total), 100 * b_rep // max(1, b_total)))
    print("in bursts (3+ lines in 10 s): player %d%%, bots %d%%" % (100 * p_burst // max(1, p_total), 100 * b_burst // max(1, b_total)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
