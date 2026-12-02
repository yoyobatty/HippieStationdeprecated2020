#!/usr/bin/env python3
"""Do the machine skips (2026-11-30) still behave? PASS/FAIL lines, on a running testkit server (hippiestation map).

  python tools/testkit/tk.py build --checks tools/machine_cost/machine_cost.dm
  python tools/testkit/tk.py start --map hippiestation
  python tools/machine_cost/quiet_check.py
  python tools/testkit/tk.py stop

Checks:
- a carp let into the AI upload chamber is shot at, and the turrets fold down once it's gone (turret skip)
- an air alarm goes to danger when plasma is let out on its tile (air alarm skip)
- no spiral copies around the tear in reality at CentCom, which can't eat the floor it sits on (singularity_swallow.dm)
- the blackbox finds its keys (feedback_by_key) and its feedback list holds each key once
- machines_quiet is "on" and nothing was counted as missed
"""
import json
import os
import subprocess
import sys

TK = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "testkit", "tk.py")
failed = 0


def tk(*args):
	out = subprocess.run([sys.executable, TK] + list(args), capture_output=True, text=True, timeout=300).stdout
	try:
		return json.loads(out)
	except ValueError:
		return out.strip()


def get(ref, *names):
	return tk("get", "ref=" + ref, "vars=" + json.dumps(list(names))).get("vars", {})


def check(name, ok, detail=""):
	global failed
	if not ok:
		failed += 1
	print("%s  %s%s" % ("PASS" if ok else "FAIL", name, ("  (" + detail + ")") if detail else ""))


def main():
	g = get("global", "machines_quiet")
	check("machines_quiet is on", g.get("machines_quiet") == "on", str(g))

	# Turrets: a carp let into the AI upload chamber is shot at; once it's gone, the turrets that saw it fold down again
	carp = tk("spawn", "type=/mob/living/simple_animal/hostile/carp", "at=area:AI Upload Chamber")
	carp_ref = carp[0]["ref"] if isinstance(carp, list) and carp else None
	check("carp spawned in the AI upload chamber", bool(carp_ref), str(carp)[:200])
	if carp_ref:
		near = tk("find", "type=/obj/machinery/porta_turret", "near=" + carp_ref, "range=7", "limit=20").get("found", [])
		tk("wait", "seconds=6")
		fired = [t["ref"] for t in near if get(t["ref"], "last_fired").get("last_fired", 0) > 0]
		check("a turret near the carp shot at it", len(fired) > 0, "%d of %d turrets near it fired" % (len(fired), len(near)))
		tk("del", "ref=" + carp_ref) # dead or alive (a dead one is no target either); an error if it was gibbed, which is fine
		tk("wait", "seconds=8")
		up = [r for r in fired if get(r, "raised").get("raised")]
		check("those turrets folded down with nobody left", fired and not up, "%d still up" % len(up))

	# Air alarm: the bar's, plasma on its own tile
	alarm = tk("find", "type=/obj/machinery/airalarm", "area=Bar", "limit=1")["found"][0]
	ax, ay, az = alarm["at"]
	tk("wait", "seconds=4")
	calm = get(alarm["ref"], "danger_level")
	tk("call", "ref=" + json.dumps({"turf": [ax, ay, az]}), "proc=atmos_spawn_air", "args=" + json.dumps(["plasma=40;TEMP=293"]))
	tk("wait", "seconds=5")
	alerted = get(alarm["ref"], "danger_level")
	check("air alarm went to danger on plasma", calm.get("danger_level") == 0 and alerted.get("danger_level", 0) >= 1, "%s -> %s" % (calm, alerted))

	# The tear at CentCom: copies of the floor it can't eat spiralled in 25 a second before
	tears = tk("find", "type=/obj/singularity/wizard", "limit=1")["found"]
	if tears:
		spirals = tk("find", "type=/obj/effect/temp_visual/singularity_swallow", "near=" + tears[0]["ref"], "range=8", "limit=50")
		check("no spirals at the CentCom tear", spirals.get("count", 0) == 0, "%s found" % spirals.get("count"))
	else:
		print("SKIP  no tear in reality on this map")

	# Blackbox: every key once, and the index matches the list
	bb = tk("call", "ref=global", "proc=machine_cost_blackbox_check")
	check("blackbox keys indexed, each once", isinstance(bb, dict) and bb.get("duplicates") == 0 and bb.get("indexed") == bb.get("keys") and bb.get("keys", 0) > 0, str(bb))

	misses = get("global", "machines_quiet_misses")
	check("no misses counted", not misses.get("machines_quiet_misses"), str(misses))
	print("%d failed" % failed)
	return 1 if failed else 0


if __name__ == "__main__":
	sys.exit(main())
