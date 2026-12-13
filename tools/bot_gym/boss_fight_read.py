#!/usr/bin/env python3
"""How a bot moved and what hit it in a boss fight, from a run's log folder (a testkit or gym server's data/logs/... folder).

Written 2026-12-11 after the user watched a filmed hierophant fight ("the miner does a lot of rapid back and forth walking and
doesn't read the hierophant's attacks well"). It reads bot_telemetry.jsonl.zst for the bot's tiles and attack.log for the hits.

Usage: python tools/bot_gym/boss_fight_read.py <log folder> [--bot "part of the bot's name"] [--boss hierophant]
Prints, per 10 s of the fight: steps taken, turnbacks (a step straight back the way it just came), steps that undid the one before
within 0.6 s, hits taken and their damage, and the boss's attack names from the attack log.

   or: python tools/bot_gym/boss_fight_read.py --gym <gym results folder> [--match hierophant]
For the boss gym cases (scenarios_capstone.dm drake_hunt and its subtypes), one line per run from the transcripts: won or not, steps and
how many went straight back, the health it lost at each distance from the boss, the blast hits it took before it went down and what made
them, and whether it backed off. A folder is
data/bot_gym, data/bot_gym_before or a saved data/bot_gym_ab_TAG.

   or: python tools/bot_gym/boss_fight_read.py --trace <run folder> [<run folder> ...] [--match colossus]
For real rounds (Bot Shift run folders with a bot_trace.log.zst): per hunter fight, the health it lost at each distance from the boss,
from the hunt's status lines, and the totals for hunters that went down and those that lived.
"""
import argparse
import collections
import json
import os
import re
import sys


def read_zst(path):
	import zstandard
	# The testkit's log folder is the same for every run on a port, and a server stopped mid-write leaves a cut-short frame in the
	# middle of the file. Each frame is read on its own (they start with the zstd magic bytes) and a broken one is skipped.
	data = open(path, "rb").read()
	magic = bytes([0x28, 0xB5, 0x2F, 0xFD])
	starts = []
	at = data.find(magic)
	while at != -1:
		starts.append(at)
		at = data.find(magic, at + 1)
	out = []
	d = zstandard.ZstdDecompressor()
	for i, start in enumerate(starts):
		end = starts[i + 1] if i + 1 < len(starts) else len(data)
		try:
			out.append(d.decompressobj().decompress(data[start:end]))
		except zstandard.ZstdError:
			continue
	return b"".join(out).decode("utf-8", "replace").splitlines()


def secs(stamp):
	h, m, s = stamp.split(":")
	return int(h) * 3600 + int(m) * 60 + float(s)


def gym_runs(folder, match):
	"""One line per boss gym run in a gym results folder, and the totals."""
	tdir = os.path.join(folder, "transcripts")
	rows = []
	for name in sorted(os.listdir(tdir)):
		if match.lower() not in name.lower() or not name.endswith(".log"):
			continue
		lines = open(os.path.join(tdir, name), encoding="utf-8", errors="replace").read().splitlines()
		text = "\n".join(lines)
		moves = back = 0
		for line in lines:
			m = re.search(r"(\d+) moves \((\d+) straight back\)", line)
			if m:
				moves, back = int(m.group(1)), int(m.group(2))
		hits = collections.Counter()
		down_at = None
		for line in lines:
			m = re.match(r"([\d.]+)s: blast hit: (.*?) \d+, .*? health (-?[\d.]+)", line)
			if not m or down_at is not None:
				continue
			hits[m.group(2)] += 1
			if float(m.group(3)) <= 0:
				down_at = float(m.group(1))
		# Health lost and how far off the boss was, from the status lines the fight logs every fifth of a second ("status at (x,y,z) 75 (brute
		# 25, ...), colossus 3 off"). The "MEGAFAUNA: hurt" lines come at most once a second and miss most of a volley.
		near = collections.Counter()
		prev = None
		for line in lines:
			m = re.search(r"status at \(.*?\) (-?[\d.]+) \(.*?\), [a-z -]+? (\d+) off", line)
			down = re.search(r"MEGAFAUNA: down myself \(stat \d+, (-?[\d.]+) health\)", line)
			if down and prev:
				# The volley that put it down came between two status lines
				near[min(prev[1], 9)] += max(0.0, prev[0] - float(down.group(1)))
				prev = None
			if not m:
				continue
			hp, dist = float(m.group(1)), int(m.group(2))
			if prev and hp < prev[0]:
				near[min(prev[1], 9)] += prev[0] - hp
			prev = (hp, dist)
		won = "MEGAFAUNA: " in text and " down after " in text
		looted = "loot taken" in text
		backed = "MEGAFAUNA: backing off" in text or "MEGAFAUNA: jaunting out" in text
		run = re.search(r"_(\d+)\.log$", name)
		# The fight from "fighting it" to the bot's last status line with it standing: how long, the boss's damage, shots, hits in that
		start = None
		last = None
		for line in lines:
			m = re.match(r"([\d.]+)s:", line)
			if not m:
				continue
			if start is None and "fighting it" in line:
				start = float(m.group(1))
			st = re.search(r"status at \(.*?\) (-?[\d.]+) .*? off (\d+), (\d+) shots", line)
			if st and float(st.group(1)) > 0:
				last = (float(m.group(1)), int(st.group(2)), int(st.group(3)))
		fight = None
		if start is not None and last and last[0] > start:
			fight = (last[0] - start, 2500 - last[1], last[2])
		rows.append((int(run.group(1)) if run else 0, won, looted, backed, down_at, moves, back, hits, fight, near))
	print("%4s %4s %6s %6s %8s %6s %10s  %s" % ("run", "won", "looted", "backed", "down at", "steps", "back", "hurt by tiles off (9 = 9+), blast hits"))
	for run, won, looted, backed, down_at, moves, back, hits, fight, near in sorted(rows, key=lambda r: r[:2]):
		print("%4d %4s %6s %6s %8s %6d %4d (%2.0f%%)  %s %s" % (run, "yes" if won else "-", "yes" if looted else "-", "yes" if backed else "-",
			"%.0fs" % down_at if down_at is not None else "-", moves, back, 100.0 * back / max(1, moves),
			" ".join("%d:%.0f" % (d, near[d]) for d in sorted(near)) or "-", dict(hits) if hits else ""))
	n = len(rows)
	if n:
		print("%d runs: won %d, loot home %d, backed off %d, went down %d; straight back %.0f%% of steps; %.1f hits a run before going down" % (
			n, sum(r[1] for r in rows), sum(r[2] for r in rows), sum(r[3] for r in rows), sum(r[4] is not None for r in rows),
			100.0 * sum(r[6] for r in rows) / max(1, sum(r[5] for r in rows)), sum(sum(r[7].values()) for r in rows) / n))
		# Where the hurt came from: health lost at each distance from the boss, winners and losers apart
		for label, pick in (("won", True), ("lost", False)):
			total = collections.Counter()
			for r in rows:
				if r[1] == pick:
					total.update(r[9])
			if total:
				print("hurt taken in fights %s, by tiles from the boss: %s" % (label, " ".join("%d:%.0f" % (d, total[d]) for d in sorted(total))))
		# Rates over the fights (the boss's max health taken as 2500, the hierophant's), each run weighted the same
		f = [(r[8], sum(r[7].values())) for r in rows if r[8]]
		if f:
			k = len(f)
			print("fight %.0f s; boss damage %.0f a second, %.2f shots a second, %.0f a shot; %.1f hits a minute; %.0f boss damage a hit taken" % (
				sum(x[0][0] for x in f) / k, sum(x[0][1] / x[0][0] for x in f) / k, sum(x[0][2] / x[0][0] for x in f) / k,
				sum(x[0][1] for x in f) / max(1, sum(x[0][2] for x in f)), sum(60.0 * x[1] / x[0][0] for x in f) / k,
				sum(x[0][1] for x in f) / max(1, sum(x[1] for x in f))))
	return 0


def trace_runs(folders, match):
	"""Health lost by distance from the boss in real rounds, from each run's bot_trace.log.zst: one line per hunter fight, then the totals."""
	rows = []
	for folder in folders:
		path = os.path.join(folder, "bot_trace.log.zst")
		if not os.path.exists(path):
			continue
		near = collections.defaultdict(collections.Counter)
		prev = {}
		down = set()
		boss_of = {}
		last_seen = {}
		for line in read_zst(path):
			m = re.match(r"\[[^\]]* ([\d:.]+)\] ([^:]+): MEGAFAUNA: status at \(.*?\) (-?[\d.]+) \(.*?\), ([a-z -]+?) (\d+) off", line)
			if m:
				last_seen[m.group(2)] = secs(m.group(1))
				who, hp, boss, dist = m.group(2), float(m.group(3)), m.group(4), int(m.group(5))
				if match and match not in boss:
					continue
				boss_of[who] = boss
				p = prev.get(who)
				if p and hp < p[0]:
					near[who][min(p[1], 9)] += p[0] - hp
				prev[who] = (hp, dist)
				continue
			m = re.match(r"\[[^\]]*\] ([^:]+): MEGAFAUNA: down myself \(stat \d+, (-?[\d.]+) health\)", line)
			if m and m.group(1) in prev:
				p = prev.pop(m.group(1))
				near[m.group(1)][min(p[1], 9)] += max(0.0, p[0] - float(m.group(2)))
				down.add(m.group(1))
		# The trace has no line for the death itself. One in attack.log within a wall-clock second of its last status line (Bot Shift runs
		# time-warped, so that's a few game seconds) was the fight: the last volley, from its last health to nothing, at its last distance.
		attack = os.path.join(folder, "attack.log")
		if os.path.exists(attack):
			for line in open(attack, encoding="utf-8", errors="replace"):
				m = re.match(r"\[[^\]]* ([\d:.]+)\] .*?/\(([^)]+)\) has died", line)
				if m and m.group(2) in prev and m.group(2) in last_seen and 0 <= secs(m.group(1)) - last_seen[m.group(2)] <= 1.0:
					p = prev.pop(m.group(2))
					near[m.group(2)][min(p[1], 9)] += max(0.0, p[0])
					down.add(m.group(2))
		for who in near:
			rows.append((folder, who, boss_of.get(who, "?"), who in down, near[who]))
	for folder, who, boss, went_down, n in rows:
		print("%-44s %-18s %-10s %-5s %s" % (folder[-44:], who[:18], boss[:10], "DOWN" if went_down else "-",
			" ".join("%d:%.0f" % (d, n[d]) for d in sorted(n))))
	for label, pick in (("went down", True), ("lived", False)):
		total = collections.Counter()
		for r in rows:
			if r[3] == pick:
				total.update(r[4])
		if total:
			print("hurt taken by hunters that %s (%d), by tiles from the boss: %s" % (label, sum(1 for r in rows if r[3] == pick),
				" ".join("%d:%.0f" % (d, total[d]) for d in sorted(total))))


def main(argv):
	if argv and argv[0] == "--gym":
		gp = argparse.ArgumentParser()
		gp.add_argument("--gym", required=True)
		gp.add_argument("--match", default="hierophant")
		g = gp.parse_args(argv)
		return gym_runs(g.gym, g.match)
	if argv and argv[0] == "--trace":
		tp = argparse.ArgumentParser()
		tp.add_argument("--trace", nargs="+", required=True)
		tp.add_argument("--match", default="")
		t = tp.parse_args(argv)
		return trace_runs(t.trace, t.match)
	ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
	ap.add_argument("folder")
	ap.add_argument("--bot", default="")
	ap.add_argument("--boss", default="hierophant")
	ap.add_argument("--bucket", type=float, default=10.0)
	ap.add_argument("--film", help="a film_bot.py --gym folder: the bot's tiles from its log.jsonl")
	args = ap.parse_args(argv)

	# Where the bot stood: from a film's log.jsonl (film_bot.py --gym, four reads a second) if given, else the telemetry, which has
	# a gym bot's tile about once a second and misses most of a fight's steps.
	moves = []  # (t, x, y)
	if args.film:
		for line in open(os.path.join(args.film, "log.jsonl")):
			e = json.loads(line)
			at = (e.get("bot") or {}).get("at")
			if at and (not moves or (moves[-1][1], moves[-1][2]) != (at[0], at[1])):
				moves.append((e["unix_ms"] / 1000.0 % 86400, at[0], at[1]))  # the logs' clock is UTC, seconds into the day
	for line in ([] if args.film else read_zst(os.path.join(args.folder, "bot_telemetry.jsonl.zst"))):
		if "{" not in line:
			continue
		try:
			j = json.loads(line[line.index("{"):])
		except ValueError:
			continue  # the last line of a cut-short log
		if j.get("k") != "s" or args.bot.lower() not in (j.get("b") or "").lower():
			continue
		t = secs(line[12:24])
		if not moves or (moves[-1][1], moves[-1][2]) != (j["x"], j["y"]):
			moves.append((t, j["x"], j["y"]))
	if not moves:
		print("no telemetry for a bot matching %r" % args.bot)
		return 1

	# What hit it
	hits = []  # (t, damage, how)
	last_hp = None
	for line in open(os.path.join(args.folder, "attack.log"), encoding="utf-8", errors="replace"):
		# Only the boss's own blows on the bot
		by_boss = re.search(r"ATTACK: .*?/\(" + re.escape(args.boss) + r"\) has (.*?) (?:bot-|\*no key\*)", line)
		if not by_boss or "NEWHP" not in line:
			continue
		if args.bot and args.bot.lower() not in line.lower():
			continue
		m = re.search(r"\[[\d-]+ ([\d:.]+)\]", line)
		hp = re.search(r"NEWHP: (-?[\d.]+)", line)
		how = by_boss
		if not m or not hp:
			continue
		new = float(hp.group(1))
		dmg = (last_hp - new) if last_hp is not None else None
		last_hp = new
		hits.append((secs(m.group(1)), dmg, how.group(1) if how else "?"))

	t0 = moves[0][0]
	buckets = collections.OrderedDict()
	def bucket(t):
		k = int((t - t0) // args.bucket)
		return buckets.setdefault(k, {"steps": 0, "turnbacks": 0, "undone": 0, "hits": 0, "damage": 0.0})
	for i in range(1, len(moves)):
		t, x, y = moves[i]
		px, py = moves[i - 1][1], moves[i - 1][2]
		b = bucket(t)
		b["steps"] += 1
		if i >= 2:
			ppx, ppy = moves[i - 2][1], moves[i - 2][2]
			if (x, y) == (ppx, ppy):
				b["turnbacks"] += 1
				if t - moves[i - 1][0] <= 0.6:
					b["undone"] += 1
	kinds = collections.Counter()
	for t, dmg, how in hits:
		b = bucket(t)
		b["hits"] += 1
		b["damage"] += dmg or 0
		kinds[how] += 1
	print("%-8s %6s %9s %7s %5s %7s" % ("secs", "steps", "turnbacks", "undone", "hits", "damage"))
	for k, b in buckets.items():
		print("%3d-%-4d %6d %9d %7d %5d %7.0f" % (k * args.bucket, (k + 1) * args.bucket, b["steps"], b["turnbacks"], b["undone"], b["hits"], b["damage"]))
	tot = {key: sum(b[key] for b in buckets.values()) for key in ("steps", "turnbacks", "undone", "hits", "damage")}
	print("total    %6d %9d %7d %5d %7.0f   (turnbacks %.0f%% of steps)" % (tot["steps"], tot["turnbacks"], tot["undone"], tot["hits"],
		tot["damage"], 100.0 * tot["turnbacks"] / max(1, tot["steps"])))
	print("what hit it: %s" % dict(kinds))
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
