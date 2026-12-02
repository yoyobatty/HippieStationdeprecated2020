// What the processing lists hold, for finding where SSmachines and the SSprocessing family spend their time. Not part of the
// game: build it into the testkit (python tools/testkit/tk.py build --checks tools/machine_cost/machine_cost.dm) and call
// it on a running server:
//
//   python tools/testkit/tk.py call ref=global proc=machine_cost_counts
//   python tools/testkit/tk.py call ref=global proc=machine_cost_counts args='[40]'     (top 40 types per list)
//
// Pair it with the profiler's ms per second for each proc (tk.py perf_mark, then perf_compare) to get a cost per instance:
// a type's process() ms per second, times the list's wait in seconds, over its count here.

/// Top n entries of a type -> count list, biggest first, as "type" = count
/proc/machine_cost_top(list/counts, n)
	var/list/order = list()
	for(var/key in counts)
		order += key
	// insertion by count: these lists are a few hundred types at most
	for(var/i in 2 to length(order))
		var/key = order[i]
		var/j = i - 1
		while(j >= 1 && counts[order[j]] < counts[key])
			order[j + 1] = order[j]
			j--
		order[j + 1] = key
	. = list()
	for(var/i in 1 to min(n, length(order)))
		.[order[i]] = counts[order[i]]

/// For each processing list (SSmachines, then every /datum/controller/subsystem/processing): its length, its wait, the top
/// types in it, and for machines how many use idle or active power (the ones auto_use_power() charges every fire).
/proc/machine_cost_counts(top = 25)
	. = list()
	var/list/types = list()
	var/idle = 0
	var/active = 0
	var/unpowered_area = 0
	for(var/obj/machinery/M as anything in SSmachines.processing)
		types["[M.type]"]++
		if(M.use_power == IDLE_POWER_USE)
			idle++
		else if(M.use_power == ACTIVE_POWER_USE)
			active++
		var/area/A = get_area(M)
		if(A && !A.requires_power)
			unpowered_area++
	.["Machines"] = list("count" = length(SSmachines.processing), "wait" = SSmachines.wait, "idle power" = idle,
		"active power" = active, "in areas needing no power" = unpowered_area, "powernets" = length(SSmachines.powernets),
		"types" = machine_cost_top(types, top))
	for(var/datum/controller/subsystem/processing/S in Master.subsystems)
		if(!length(S.processing))
			continue
		types = list()
		for(var/datum/D as anything in S.processing)
			types["[D.type]"]++
		.[S.name] = list("count" = length(S.processing), "wait" = S.wait, "types" = machine_cost_top(types, top))

/// For quiet_check.py: the blackbox's feedback keys, how many are indexed (feedback_by_key) and how many are there twice
/proc/machine_cost_blackbox_check()
	var/list/seen = list()
	var/duplicates = 0
	for(var/datum/feedback_variable/FV as anything in SSblackbox.feedback)
		if(seen[FV.key])
			duplicates++
		seen[FV.key] = TRUE
	var/indexed = 0
	for(var/key in seen)
		if(SSblackbox.feedback_by_key[key])
			indexed++
	return list("keys" = length(seen), "indexed" = indexed, "duplicates" = duplicates)

/// Turrets that would still scan this machine tick (mob_in_reach()), each with the mobs that keep it scanning
/proc/machine_cost_turret_reach()
	. = list()
	for(var/obj/machinery/porta_turret/T in SSmachines.processing)
		if(!T.on || (T.stat & (NOPOWER|BROKEN)) || !T.mob_in_reach())
			continue
		var/atom/eye = T.base || T
		var/list/who = list()
		for(var/mob/M in SSspatial_grid.orthogonal_range_search(eye, SPATIAL_GRID_CONTENTS_TYPE_HEARING, T.scan_range))
			if(!isturf(M.loc) || (M.invisibility <= SEE_INVISIBLE_LIVING && get_dist(M, eye) <= T.scan_range && !(issilicon(M) && (ispAI(M) || M.stat || T.in_faction(M))) && !(isanimal(M) && (!T.check_anomalies || M.stat || T.in_faction(M)))))
				who += "[M] ([M.type]) [isturf(M.loc) ? "[get_dist(M, eye)] tiles" : "inside [M.loc]"]"
		.["[T] [T.type] at [AREACOORD(T)]"] = who

// Per-tick trace (2026-11-30): how much of each tick each subsystem used, to see whether some ticks are lumps (the machines
// all firing on one tick every 2 s, say). machine_cost_tick_trace(seconds) starts it; machine_cost_tick_report() reads it.

/// "world.time" = list(subsystem name = % of a tick it used that tick)
GLOBAL_LIST_EMPTY(mc_tick_trace)
GLOBAL_VAR_INIT(mc_tick_trace_until, 0)

/datum/controller/subsystem/ignite(resumed = FALSE, generation = fire_generation)
	if(world.time > GLOB.mc_tick_trace_until)
		return ..()
	var/started = TICK_USAGE
	. = ..()
	var/key = "[world.time]"
	var/list/tick = GLOB.mc_tick_trace[key]
	if(!tick)
		tick = list()
		GLOB.mc_tick_trace[key] = tick
	tick[name] += max(0, TICK_USAGE - started)

/proc/machine_cost_tick_trace(seconds = 60)
	GLOB.mc_tick_trace = list()
	GLOB.mc_tick_trace_until = world.time + seconds * 10
	return "tracing until world.time [GLOB.mc_tick_trace_until] (now [world.time], tick_lag [world.tick_lag])"

/proc/machine_cost_percentile(list/sorted, p)
	if(!length(sorted))
		return 0
	return sorted[clamp(round(length(sorted) * p) + 1, 1, length(sorted))]

/// Ticks of the trace: the MC's share of each (all subsystems), split by whether Machines ran in it, and the heaviest ticks
/proc/machine_cost_tick_report(heaviest = 8)
	var/list/all = list()
	var/list/with_machines = list()
	var/list/without = list()
	var/list/heavy = list()
	for(var/key in GLOB.mc_tick_trace)
		var/list/tick = GLOB.mc_tick_trace[key]
		var/total = 0
		for(var/ss in tick)
			total += tick[ss]
		all += total
		if(tick["Machines"])
			with_machines += total
		else
			without += total
		heavy[key] = total
	sortTim(all, /proc/cmp_numeric_asc)
	sortTim(with_machines, /proc/cmp_numeric_asc)
	sortTim(without, /proc/cmp_numeric_asc)
	. = list()
	for(var/label in list("all ticks", "ticks Machines ran in", "ticks it didn't"))
		var/list/L = label == "all ticks" ? all : (label == "ticks Machines ran in" ? with_machines : without)
		.[label] = list("ticks" = length(L), "median %" = machine_cost_percentile(L, 0.5), "90th %" = machine_cost_percentile(L, 0.9),
			"99th %" = machine_cost_percentile(L, 0.99), "max %" = length(L) ? L[length(L)] : 0)
	var/list/order = list()
	for(var/key in heavy)
		order += key
	// heaviest first (a few thousand ticks: a plain sort by value)
	for(var/i in 2 to length(order))
		var/key = order[i]
		var/j = i - 1
		while(j >= 1 && heavy[order[j]] < heavy[key])
			order[j + 1] = order[j]
			j--
		order[j + 1] = key
	var/list/top = list()
	for(var/i in 1 to min(heaviest, length(order)))
		var/list/tick = GLOB.mc_tick_trace[order[i]]
		var/list/parts = list()
		for(var/ss in tick)
			if(tick[ss] >= 1)
				parts += "[ss] [round(tick[ss], 0.1)]"
		top["t=[order[i]]: [round(heavy[order[i]], 0.1)]%"] = jointext(parts, ", ")
	.["heaviest ticks"] = top

// Idle audit (2026-11-30): which machines' process() does anything. machine_cost_idle_audit() runs process() once more on every
// machine in SSmachines (an extra run on a test server: harmless there), each between two snapshots of its plain vars (numbers,
// text, paths; not lists or datums) and of the charge of any cell it holds, and times it. A run that changes none of those is
// "idle". Things it changes elsewhere (a powernet's avail, an area's usage, a turf's air) aren't seen, so the changed-var names
// are kept per type to judge by: a type that only ever changes a clock var is idle in all but name.
GLOBAL_LIST_EMPTY(machine_cost_audit)
GLOBAL_VAR_INIT(machine_cost_audit_done, FALSE)

/proc/machine_cost_snapshot(datum/D)
	var/list/snap = list()
	for(var/V in D.vars)
		if(V == "vars" || V == "contents" || V == "overlays" || V == "underlays" || V == "vis_contents" || V == "vis_locs" || V == "locs" || V == "verbs" || V == "appearance" || V == "transform" || V == "filters" || V == "type" || V == "parent_type")
			continue
		var/value = D.vars[V]
		if(isnum(value) || istext(value) || ispath(value) || isnull(value))
			snap[V] = value
	if("cell" in D.vars)
		var/obj/item/stock_parts/cell/C = D.vars["cell"]
		if(istype(C))
			snap["cell.charge"] = C.charge
	return snap

/proc/machine_cost_idle_audit()
	set waitfor = FALSE
	GLOB.machine_cost_audit = list()
	GLOB.machine_cost_audit_done = FALSE
	var/list/machines = SSmachines.processing.Copy()
	var/seconds = SSmachines.wait * 0.1
	for(var/obj/machinery/M as anything in machines)
		if(QDELETED(M))
			continue
		var/list/before = machine_cost_snapshot(M)
		var/started = TICK_USAGE_REAL
		M.process(seconds)
		var/us = TICK_DELTA_TO_MS(TICK_USAGE_REAL - started) * 1000
		var/list/row = GLOB.machine_cost_audit["[M.type]"]
		if(!row)
			row = list("count" = 0, "idle" = 0, "us" = 0, "idle us" = 0, "changed" = list())
			GLOB.machine_cost_audit["[M.type]"] = row
		row["count"]++
		row["us"] += us
		if(QDELETED(M))
			continue
		var/list/after = machine_cost_snapshot(M)
		var/list/changed = row["changed"]
		var/any = FALSE
		for(var/V in after)
			if(after[V] != before[V])
				any = TRUE
				changed[V]++
		if(!any)
			row["idle"]++
			row["idle us"] += us
		CHECK_TICK
	GLOB.machine_cost_audit_done = TRUE

/// The audit by type, most count first: count, idle runs, us a run, and the vars that changed (how many runs)
/proc/machine_cost_idle_report(top = 40)
	if(!GLOB.machine_cost_audit_done)
		return "not done"
	var/list/order = list()
	for(var/key in GLOB.machine_cost_audit)
		order += key
	for(var/i in 2 to length(order))
		var/key = order[i]
		var/j = i - 1
		while(j >= 1 && GLOB.machine_cost_audit[order[j]]["count"] < GLOB.machine_cost_audit[key]["count"])
			order[j + 1] = order[j]
			j--
		order[j + 1] = key
	. = list()
	for(var/i in 1 to min(top, length(order)))
		var/list/row = GLOB.machine_cost_audit[order[i]]
		var/list/changed = row["changed"]
		var/list/names = list()
		for(var/V in changed)
			names += "[V] [changed[V]]"
		.[order[i]] = "[row["count"]] run, [row["idle"]] idle, [round(row["us"] / max(1, row["count"]), 0.1)] us a run[length(names) ? "; changed: [jointext(names, ", ")]" : ""]"

/// Sleeping machines (machine_sleep.dm): how many, by type, and whether the areas' standing power adds up. "stale" counts sleepers
/// whose power, channel or area has changed since they went to sleep without waking them (the backstop fixes those in 30 s).
/proc/machine_cost_sleep_report(top = 25)
	var/list/types = list()
	var/list/sums = list()
	var/stale = 0
	var/list/stale_types = list()
	var/asleep = 0
	for(var/obj/machinery/M in GLOB.machines)
		if(!M.asleep)
			continue
		asleep++
		types["[M.type]"]++
		if(M.standing_area)
			var/list/S = sums[M.standing_area]
			if(!S)
				S = list(0, 0, 0)
				sums[M.standing_area] = S
			S[M.standing_chan] += M.standing_draw
		var/watts = M.standing_watts()
		var/chan_ok = M.power_channel >= AREA_USAGE_DYNAMIC_START && M.power_channel <= AREA_USAGE_DYNAMIC_END
		if((M.standing_draw != (chan_ok ? watts : 0)) || (M.standing_area && (M.standing_area != get_area(M) || M.standing_chan != M.power_channel)))
			stale++
			stale_types["[M.type]"]++
	var/mismatched = 0
	for(var/area/A in SSmachines.standing | sums)
		var/list/have = SSmachines.standing[A] || list(0, 0, 0)
		var/list/want = sums[A] || list(0, 0, 0)
		for(var/i in 1 to 3)
			if(abs(have[i] - want[i]) > 0.01)
				mismatched++
	return list("asleep" = asleep, "SSmachines count" = SSmachines.sleeping_count, "processing" = length(SSmachines.processing),
		"stale" = stale, "stale types" = stale_types, "areas whose standing power doesn't add up" = mismatched, "types" = machine_cost_top(types, top))

// For sleep_check.py: things the testkit can't do with its own commands
/proc/machine_cost_test_holocall(obj/machinery/holopad/calling_pad, obj/machinery/holopad/dialled, mob/living/caller)
	new /datum/holocall(caller, calling_pad, list(dialled))
	return list("dialled asleep" = dialled.asleep, "dialled calls" = LAZYLEN(dialled.holo_calls))

/proc/machine_cost_test_shuttle_timer(deciseconds)
	SSshuttle.emergency.setTimer(deciseconds)
	return SSshuttle.emergency.timer

/proc/machine_cost_test_shuttle_timer_stop()
	SSshuttle.emergency.timer = 0
	return TRUE

/// For sleep_check.py: the equipment power of the area `thing` is in, off (0) or on (1), as an APC's update() sets it
/proc/machine_cost_test_area_power(atom/thing, on)
	var/area/A = get_area(thing)
	A.power_equip = on
	A.power_change()
	return A.power_equip
