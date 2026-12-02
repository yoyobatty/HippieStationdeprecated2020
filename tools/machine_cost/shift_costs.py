#!/usr/bin/env python3
"""Subsystem and proc costs of a batch of Bot Shifts, one row per shift, for A/B with devkit's abkit.

Reads data/logs/shift_batch/<batch>/run*/summary.txt (the "Subsystems: N ms a game second: Machines 11, ..." line) and the
run's profiler.json (our profiler's self/total seconds per proc over the run, game length from the summary's first line).

Usage:
  python tools/machine_cost/shift_costs.py BATCH [BATCH ...]            a table: mean of each column per batch
  python tools/machine_cost/shift_costs.py BATCH --jsonl > b.jsonl      one row per shift (abkit compare a.jsonl b.jsonl)
  python tools/machine_cost/shift_costs.py BATCH --procs "airalarm/process,porta_turret/process"   extra proc columns
BATCH is a batch name under data/logs/shift_batch/ or a path. Proc columns are ms a game second of the proc's total
(itself and what it calls), summed over every proc whose name ends with or contains the text.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_PROCS = [
	"/obj/machinery/porta_turret/process",
	"/obj/machinery/airalarm/process",
	"/obj/machinery/power/apc/process",
	"/obj/machinery/proc/auto_use_power",
	"/datum/controller/subsystem/blackbox/proc/record_feedback",
	"/obj/singularity/consume",
	"/datum/controller/subsystem/air/proc/tile_engine_own_sync",
]


def batch_dir(name):
	if os.path.isdir(name):
		return name
	return os.path.join(ROOT, "data", "logs", "shift_batch", name)


def game_seconds(summary):
	m = re.search(r"BOT SHIFT\s+(\d+):(\d+) shift", summary)
	return int(m.group(1)) * 60 + int(m.group(2)) if m else None


def run_row(run, procs):
	summary_path = os.path.join(run, "summary.txt")
	if not os.path.exists(summary_path):
		return None
	summary = open(summary_path, encoding="utf-8", errors="replace").read()
	row = {"run": os.path.basename(run)}
	m = re.search(r"Subsystems: ([\d.]+) ms a game second: (.*)", summary)
	if m:
		row["all subsystems"] = float(m.group(1))
		for part in m.group(2).split(", "):
			name, _, value = part.rpartition(" ")
			try:
				row[name] = float(value)
			except ValueError:
				pass
	seconds = game_seconds(summary)
	prof_path = os.path.join(run, "profiler.json")
	if seconds and procs and os.path.exists(prof_path):
		prof = json.load(open(prof_path))
		for want in procs:
			total = sum(p["total"] for p in prof if p["name"] == want or (not want.startswith("/") and want in p["name"]))
			row[want.split("/")[-2] + "/" + want.split("/")[-1] if want.startswith("/") else want] = round(total / seconds * 1000, 3)
	return row


def main(argv):
	jsonl = "--jsonl" in argv
	procs = list(DEFAULT_PROCS)
	args = [a for a in argv if a != "--jsonl"]
	if "--procs" in args:
		i = args.index("--procs")
		procs += [p for p in args[i + 1].split(",") if p]
		del args[i:i + 2]
	if not args:
		print(__doc__)
		return 2
	tables = []
	for name in args:
		rows = [r for r in (run_row(run, procs) for run in sorted(glob.glob(os.path.join(batch_dir(name), "run*")))) if r]
		if jsonl:
			for r in rows:
				print(json.dumps(r))
			continue
		tables.append((name, rows))
	if jsonl:
		return 0
	columns = []
	for _, rows in tables:
		for r in rows:
			for k in r:
				if k != "run" and k not in columns:
					columns.append(k)
	print("%-34s" % "ms a game second (mean of runs)" + "".join("%14s" % n[:13] for n, _ in tables))
	print("%-34s" % "runs" + "".join("%14d" % len(rows) for _, rows in tables))
	for c in columns:
		cells = []
		for _, rows in tables:
			values = [r[c] for r in rows if c in r]
			cells.append("%14.2f" % (sum(values) / len(values)) if values else "%14s" % "-")
		print("%-34s" % c[:34] + "".join(cells))
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
