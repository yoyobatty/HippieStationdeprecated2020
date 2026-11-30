#!/usr/bin/env python3
"""Do sleeping machines (hippiestation/code/game/machinery/machine_sleep.dm) wake when they should? PASS/FAIL lines, on a
running testkit server on the hippiestation map, built with the machine_cost check:

  python tools/testkit/tk.py build --checks tools/machine_cost/machine_cost.dm
  python tools/testkit/tk.py start --map hippiestation
  python tools/machine_cost/sleep_check.py
  python tools/testkit/tk.py stop

Each case finds a sleeping machine, does what a player would (or what the game would: a holocall, the shuttle timer), and checks
it woke and did its job. Then the bookkeeping: standing power adds up, nothing stale, no runtimes.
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
	got = tk("get", "ref=" + ref, "vars=" + json.dumps(list(names)))
	return got.get("vars", {}) if isinstance(got, dict) else {}


def check(name, ok, detail=""):
	global failed
	if not ok:
		failed += 1
	print("%s  %s%s" % ("PASS" if ok else "FAIL", name, ("  (" + detail + ")") if detail else ""))


def sleeper_of(path, area=None):
	"""A sleeping machine of this type (an area name narrows it)"""
	args = ["find", "type=" + path, "limit=40"]
	if area:
		args.append("area=" + area)
	for found in tk(*args).get("found", []):
		if get(found["ref"], "asleep").get("asleep"):
			return found
	return None


def person_at(at):
	spawned = tk("spawn", "type=/mob/living/carbon/human", "at=" + json.dumps(at))
	return spawned[0]["ref"] if isinstance(spawned, list) and spawned else None


def main():
	start = tk("mark", "name=sleep_check")
	report = tk("call", "ref=global", "proc=machine_cost_sleep_report", "depth=2")
	check("machines asleep after start", isinstance(report, dict) and report.get("asleep", 0) > 300, str(report)[:200])

	# Cell charger: a flat cell put in wakes it and it charges
	charger = sleeper_of("/obj/machinery/cell_charger")
	check("a cell charger asleep", bool(charger))
	if charger:
		who = person_at(charger["at"])
		tk("give", "mob=" + who, "type=/obj/item/stock_parts/cell/high/empty")
		held = get(who, "held_items").get("held_items") or []
		cell = next((h["ref"] for h in held if isinstance(h, dict)), None)
		tk("use", "user=" + who, "item=" + cell, "target=" + charger["ref"])
		awake = get(charger["ref"], "asleep", "charging")
		tk("wait", "seconds=5")
		charge = get(cell, "charge").get("charge", 0)
		check("cell charger woke on a cell and charged it", not awake.get("asleep") and awake.get("charging") and charge > 0, "%s, charge %s" % (awake, charge))
		tk("del", "ref=" + who)

	# Rad collector: a plasma tank loaded wakes it
	collector = sleeper_of("/obj/machinery/power/rad_collector")
	check("a rad collector asleep", bool(collector))
	if collector:
		who = person_at(collector["at"])
		tk("give", "mob=" + who, "type=/obj/item/tank/internals/plasma")
		held = get(who, "held_items").get("held_items") or []
		tank = next((h["ref"] for h in held if isinstance(h, dict)), None)
		tk("set", "ref=" + collector["ref"], "var=locked", "value=0")
		tk("use", "user=" + who, "item=" + tank, "target=" + collector["ref"])
		state = get(collector["ref"], "asleep", "loaded_tank")
		check("rad collector woke on a tank", not state.get("asleep") and state.get("loaded_tank"), str(state)[:160])
		tk("del", "ref=" + who)

	# Sleeper: someone shut in wakes it
	bed = sleeper_of("/obj/machinery/sleeper")
	check("a sleeper asleep", bool(bed))
	if bed:
		who = person_at(bed["at"])
		tk("call", "ref=" + bed["ref"], "proc=close_machine", "args=" + json.dumps([{"ref": who}]))
		state = get(bed["ref"], "asleep", "occupant")
		check("sleeper woke with someone in it", not state.get("asleep") and state.get("occupant"), str(state)[:160])
		tk("call", "ref=" + bed["ref"], "proc=open_machine")
		tk("del", "ref=" + who)

	# Holopads: a call wakes the pad dialled, and it rings
	pads = [p for p in tk("find", "type=/obj/machinery/holopad", "limit=40").get("found", []) if p["type"] == "/obj/machinery/holopad"]
	asleep_pads = [p for p in pads if get(p["ref"], "asleep").get("asleep")]
	check("two holopads asleep", len(asleep_pads) >= 2, "%d of %d" % (len(asleep_pads), len(pads)))
	if len(asleep_pads) >= 2:
		caller_pad, callee = asleep_pads[0], asleep_pads[1]
		who = person_at(caller_pad["at"])
		result = tk("call", "ref=global", "proc=machine_cost_test_holocall", "args=" + json.dumps([{"ref": caller_pad["ref"]}, {"ref": callee["ref"]}, {"ref": who}]))
		tk("wait", "seconds=5")
		state = get(callee["ref"], "asleep", "ringing")
		check("holopad dialled woke and rings", isinstance(result, dict) and not state.get("asleep") and state.get("ringing"), "%s, %s" % (result, state))
		tk("del", "ref=" + who)

	# Evac displays: the shuttle timer starting wakes them and they show it
	display = sleeper_of("/obj/machinery/status_display/evac")
	check("an evac display asleep", bool(display))
	if display:
		tk("call", "ref=global", "proc=machine_cost_test_shuttle_timer", "args=[6000]")
		tk("wait", "seconds=4")
		state = get(display["ref"], "asleep", "display_blank", "maptext")
		check("evac display woke and shows the timer", not state.get("asleep") and not state.get("display_blank"), str(state)[:200])
		tk("call", "ref=global", "proc=machine_cost_test_shuttle_timer_stop")
		tk("wait", "seconds=6")
		state = get(display["ref"], "asleep", "display_blank")
		check("evac display blank and asleep again with no timer", state.get("asleep") and state.get("display_blank"), str(state))

	# Scrubbers: an air alarm switched to siphon wakes its room's scrubbers, and they go back to sleep drawing siphon power
	alarm = tk("find", "type=/obj/machinery/airalarm", "area=Bar", "limit=1")["found"][0]
	scrubbers = tk("find", "type=/obj/machinery/atmospherics/components/unary/vent_scrubber", "area=Bar", "limit=10").get("found", [])
	before = [get(s["ref"], "asleep", "standing_draw") for s in scrubbers]
	check("bar scrubbers asleep", scrubbers and all(b.get("asleep") for b in before), str(before)[:200])
	tk("set", "ref=" + alarm["ref"], "var=locked", "value=0") # an alarm's window is locked until an ID is swiped
	tk("ui_act", "src=" + alarm["ref"], "action=mode", "params=" + json.dumps({"mode": 7}))
	tk("wait", "seconds=5")
	after = [get(s["ref"], "scrubbing", "asleep", "standing_draw", "active_power_usage") for s in scrubbers]
	ok = after and all(a.get("scrubbing") == 0 for a in after) and all(not a.get("asleep") or a.get("standing_draw") == a.get("active_power_usage") for a in after)
	check("scrubbers took siphon mode; asleep ones draw siphon power", ok, str(after)[:240])
	tk("ui_act", "src=" + alarm["ref"], "action=mode", "params=" + json.dumps({"mode": 1}))

	# Air alarm: asleep on its tile; plasma there wakes it and it goes to danger
	alarm_s = sleeper_of("/obj/machinery/airalarm", "Bar")
	check("the bar's air alarm asleep", bool(alarm_s))
	if alarm_s:
		tk("call", "ref=" + json.dumps({"turf": alarm_s["at"]}), "proc=atmos_spawn_air", "args=" + json.dumps(["plasma=40;TEMP=293"]))
		tk("wait", "seconds=5")
		state = get(alarm_s["ref"], "danger_level", "asleep")
		check("air alarm woke on plasma and went to danger", state.get("danger_level", 0) >= 1, str(state))

	# Conveyors: off belts are out of Fast Processing; a switch worked sets them going and they carry things
	switch = tk("find", "type=/obj/machinery/conveyor_switch", "limit=1").get("found", [])
	if switch:
		sw = switch[0]
		sw_id = get(sw["ref"], "id").get("id")
		belts = tk("find", "type=/obj/machinery/conveyor", "near=" + sw["ref"], "range=10", "limit=30").get("found", [])
		belt = next((b for b in belts if get(b["ref"], "id").get("id") == sw_id), None)
		flags = get(belt["ref"], "datum_flags", "operating", "id") if belt else {}
		check("an off belt isn't processing", belt and flags.get("operating") == 0 and not (flags.get("datum_flags", 0) & 4), str(flags))
		box = tk("spawn", "type=/obj/structure/closet/crate", "at=" + json.dumps(belt["at"]))
		box_ref = box[0]["ref"] if isinstance(box, list) and box else None
		who = person_at(sw["at"])
		tk("use", "user=" + who, "target=" + sw["ref"])
		tk("wait", "seconds=3")
		moved = tk("look", "at=" + json.dumps(belt["at"]))
		on = get(belt["ref"], "operating", "datum_flags")
		still_there = box_ref and box_ref in json.dumps(moved)
		check("switched on, the belt runs and carries a crate off", on.get("operating") != 0 and (on.get("datum_flags", 0) & 4) and not still_there, "%s, crate still there: %s" % (on, still_there))
		tk("use", "user=" + who, "target=" + sw["ref"])
		tk("del", "ref=" + who)
	else:
		print("SKIP  no conveyor switch on this map")

	# Intercoms: out of SSobj; the room's power going off turns them off, coming back turns them on
	ic = tk("find", "type=/obj/item/radio/intercom", "area=Bar", "limit=1").get("found", [])
	if ic:
		ref = ic[0]["ref"]
		state = get(ref, "on", "datum_flags", "icon_state")
		check("an intercom is on and not processing", state.get("on") and not (state.get("datum_flags", 0) & 4), str(state))
		area = {"ref": ref}
		tk("call", "ref=global", "proc=machine_cost_test_area_power", "args=" + json.dumps([area, 0]))
		off = get(ref, "on", "icon_state")
		tk("call", "ref=global", "proc=machine_cost_test_area_power", "args=" + json.dumps([area, 1]))
		back = get(ref, "on", "icon_state")
		check("intercom goes off with the room's power and back on", not off.get("on") and off.get("icon_state") == "intercom-p" and back.get("on") and back.get("icon_state") == "intercom", "%s -> %s" % (off, back))

	# The backstop: everything has run at least once in 30 s, and the books still balance
	tk("wait", "seconds=32")
	report = tk("call", "ref=global", "proc=machine_cost_sleep_report", "depth=2")
	ok = isinstance(report, dict) and report.get("stale") == 0 and report.get("areas whose standing power doesn't add up") == 0 and report.get("asleep") == report.get("SSmachines count")
	check("standing power adds up, nothing stale, counts agree", ok, json.dumps({k: report.get(k) for k in ("asleep", "SSmachines count", "processing", "stale", "stale types", "areas whose standing power doesn't add up")}) if isinstance(report, dict) else str(report))
	inv = tk("invariants", "mark=sleep_check")
	runtimes = inv.get("runtimes", []) if isinstance(inv, dict) else []
	check("no runtimes", not runtimes, json.dumps(runtimes)[:400])
	print("%d failed" % failed)
	return 1 if failed else 0


if __name__ == "__main__":
	sys.exit(main())
