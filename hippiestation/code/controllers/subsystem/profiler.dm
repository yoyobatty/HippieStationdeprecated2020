// The profiler with AUTO_PROFILE (hippie, 2026-11-08, the user's "optimize the profiler as much as possible" and "develop our
// own profiler system that is super cheap").
//
// First choice: hippie_prof.dll (tools/hippie_prof), our own. A hook on byondcore's exec_proc keeps a shadow stack of proc ids
// and a thread of its own samples it every millisecond: +3 ns a proc call (516.1688, 117 -> 120 ns), on all round, every proc
// counted; and it keeps the last ~65 s of samples, so a freeze is put down to the proc that held the server. It knows the BYOND
// builds whose insides it has the addresses for (516.1666, 516.1688, 516.1689, 516.1694) and refuses any other.
// -params "prof-lib=<path to a .dll>" loads another build of it (one being tried out while running servers have hippie_prof.dll open).
//
// Otherwise BYOND's own, world.Profile, which adds ~255 ns to every proc call while it's on (a call 110 -> 365 ns; loops
// without calls the same), all inside byondcore. Over a round that was +20-45% on every subsystem (Bot Shifts side by side,
// 2026-11-07). It keeps adding to the same figures across stop and start, and a toggle costs under a microsecond, so it's on
// for half a second at a random point in every (50 / PROFILE_DUTY) s (10, the default): +7% instead of +28%, its profile
// within 0.17 points a proc of the full one's. PROFILE 30 S on a lag alert (mc_watchdog.dm) turns it fully on for 30 s.
// BYOND_PROFILER in config.txt uses BYOND's whatever the DLL can do.

/// The DLL: hippie_prof.dll, or the build named by -params "prof-lib=..." (as atmos-lib and lighting-lib do for theirs)
GLOBAL_VAR_INIT(hippie_prof_lib, world.params["prof-lib"] || "hippie_prof.dll")
#define HIPPIE_PROF_DLL (GLOB.hippie_prof_lib)

/// Calls one of hippie_prof.dll's procs; "error: ..." when there's no DLL
/proc/hippie_prof(proc_name, arg)
	if(world.system_type != MS_WINDOWS || !fexists(HIPPIE_PROF_DLL))
		return "error: no [HIPPIE_PROF_DLL]"
	return isnull(arg) ? call_ext(HIPPIE_PROF_DLL, proc_name)() : call_ext(HIPPIE_PROF_DLL, proc_name)("[arg]")

/// The crash black box (hippie_prof.dll's blackbox, 2026-12-02): when dd.exe crashes, or BYOND stops the world over a fault in one of
/// our DLLs (it does that quietly: dd.exe stays open and idle), data/crashes/<date>_<time>_<pid>/ gets crash.txt (what faulted, where,
/// the thread, the DM stack, the last 2 s of procs) and dd.dmp, a minidump; faults in our DLLs also get a line in
/// data/crashes/native_faults.txt. Armed while the globals are made, before anything else runs, and again by every new world.
/// What it answered: list("armed" = 1, "stack" = "on" or why not, "last" = the crash before this world nobody's been told of, "summary").
GLOBAL_LIST_INIT(hippie_blackbox, hippie_blackbox_arm())
GLOBAL_PROTECT(hippie_blackbox)

/proc/hippie_blackbox_arm()
	var/lib = world.params["prof-lib"] || "hippie_prof.dll" // not GLOB.hippie_prof_lib: it may not be made yet
	if(world.system_type != MS_WINDOWS || !fexists(lib))
		return list("armed" = 0, "stack" = "off: no [lib]")
	var/list/answer
	try
		answer = json_decode(call_ext(lib, "blackbox")("data/crashes"))
	catch(var/exception/E)
		return list("armed" = 0, "stack" = "off: [E.name]")
	return islist(answer) ? answer : list("armed" = 0, "stack" = "off: no answer")

/// How many things there are of each type, read from BYOND's own tables by hippie_prof.dll (2026-12-02; BYOND 516.1689 and 516.1694):
/// list("ms", "datum", "obj", "mob", "list", "list_elements", "image", "area", "client", "types" = list(list("/path", count, the newest one's ef), ...)),
/// the top `top` types; list("error" = ...) on another build. About 1 ms with 300,000 datums: a for(var/datum/D) loop takes seconds.
/proc/hippie_census(top = 100)
	var/list/answer = json_decode(hippie_prof("census", top))
	return islist(answer) ? answer : list("error" = "no answer")

/// What grew between two hippie_census() answers: list(list("/path", before, after), ...), the most grown first, at most `top`.
/// A type that only climbs over a shift is a leak (Bot Shift's summary has the line).
/proc/hippie_census_growth(list/before, list/after, top = 10)
	. = list()
	if(!islist(before) || !islist(after) || !islist(before["types"]) || !islist(after["types"]))
		return
	var/list/was = list()
	for(var/list/pair in before["types"])
		was[pair[1]] = pair[2]
	var/list/grown = list()
	for(var/list/pair in after["types"])
		if(pair[2] > was[pair[1]])
			grown[pair[1]] = pair[2]
	for(var/i in 1 to top)
		var/best
		var/best_growth = 0
		for(var/path in grown)
			if(grown[path] - was[path] > best_growth)
				best = path
				best_growth = grown[path] - was[path]
		if(!best)
			break
		. += list(list(best, was[best] || 0, grown[best]))
		grown -= best

/// Everything that holds `thing`, read from BYOND's own tables by hippie_prof.dll (2026-12-02; BYOND 516.1689 and 516.1694): vars of datums,
/// objs, mobs, areas and images, list elements, keys and values, globals. A list holding it is followed one step ("held_by"); a list nothing
/// holds is held by a proc's locals (a sleeping proc, the proc that made it), walk(), or BYOND itself. ~7 ms with 300,000 datums.
/// list("ms", "hits" = list(list("how" = "var", "by" = "\[0x...\]", "type", "var"), list("how" = "element", "by", "index",
/// "held_by" = list(...)), list("how" = "global", "by" = the global's name), ...)). Turfs' vars and a sleeping proc's own frame aren't read.
/proc/hippie_refs(thing)
	var/list/answer = json_decode(hippie_prof("refs", REF(thing)))
	if(!islist(answer) || !islist(answer["hits"]))
		return islist(answer) ? answer : list("error" = "no answer")
	for(var/list/hit in answer["hits"])
		hippie_refs_name_global(hit, thing)
		if(islist(hit["held_by"]))
			for(var/list/up in hit["held_by"])
				hippie_refs_name_global(up, locate(hit["by"]))
	return answer

/// A global hit comes back by its slot ("global #12"): its name is whichever global holds what was looked for
/proc/hippie_refs_name_global(list/hit, held)
	if(hit["how"] != "global" || isnull(held))
		return
	for(var/name in global.vars)
		if(global.vars[name] == held)
			hit["by"] = name
			return
	// a proc's var/static lives among the globals too, with no name in global.vars (bot_text_word_at()'s regex cache, 2026-12-02)
	hit["by"] = "a proc's static var ([hit["by"]])"

/datum/controller/subsystem/profiler
	/// "hippie" when hippie_prof.dll does the profiling, "byond" for world.Profile
	var/engine = "byond"
	/// With BYOND's: the share of the time (%) it's on (config PROFILE_DUTY)
	var/duty = 100
	/// REALTIMEOFDAY until which BYOND's stays fully on (PROFILE 30 S)
	var/full_until = 0
	/// Real time (ds) BYOND's has been on, and since the cycle started, for reading the figures
	var/on_time = 0
	var/cycle_started = 0
	var/cycle_running = FALSE
	/// Whether the cycle has BYOND's on right now
	var/cycle_on = FALSE

/datum/controller/subsystem/profiler/Initialize()
	. = ..()
	var/list/box = GLOB.hippie_blackbox
	log_world("Black box: [box["armed"] ? "armed, DM stacks [box["stack"]]; crashes go to data/crashes" : "not armed ([box["stack"]])"]")
	if(box["last"])
		var/told = "The last run ended in a crash: [box["summary"]] (see [box["last"]]/crash.txt)"
		log_world("Black box: [told]")
		log_runtime("Black box: [told]")
	if(!profiling)
		return
	if(!CONFIG_GET(flag/byond_profiler))
		var/started = hippie_prof("start")
		if(findtext(started, "ok") == 1)
			engine = "hippie"
			world.Profile(PROFILE_STOP) // BYOND's (on since world/New) is off: ours does it
			log_world("Profiler: [HIPPIE_PROF_DLL] ([started])")
			return
		log_world("Profiler: [HIPPIE_PROF_DLL] not used ([started]), BYOND's at PROFILE_DUTY instead")
	duty = CONFIG_GET(number/profile_duty)
	if(duty < 100)
		duty_cycle()

/datum/controller/subsystem/profiler/stat_entry(msg)
	if(profiling && engine == "hippie")
		msg += "hippie_prof|"
	else if(profiling && duty < 100)
		msg += "[duty]% of the time ([round(on_time / max(1, REALTIMEOFDAY - cycle_started) * 100, 0.1)]% so far)|"
	return ..(msg)

/// BYOND's: on for half a second in every (50 / duty) s of game time, at a random point in each, and fully on while full_until
/// hasn't passed. The random point matters: a window at the same point of every period lined up with subsystems that fire every
/// 1 or 2 s and counted them always or never (a 10% profile put 4 of the full one's top 10 procs in its own; Bot Shifts 2026-11-08).
/datum/controller/subsystem/profiler/proc/duty_cycle()
	set waitfor = FALSE
	if(cycle_running)
		return
	cycle_running = TRUE
	cycle_started = REALTIMEOFDAY
	cycle_on = TRUE // Initialize() left it on
	var/window = 0.5 SECONDS
	var/period_ends = 0
	var/on_from = 0
	while(profiling && duty < 100 && engine == "byond")
		if(world.time >= period_ends)
			var/period = window * 100 / max(1, duty)
			period_ends = world.time + period
			on_from = world.time + rand(0, max(0, round((period - window) / world.tick_lag))) * world.tick_lag
		var/on = REALTIMEOFDAY < full_until || (world.time >= on_from && world.time < on_from + window)
		if(on != cycle_on)
			world.Profile(on ? PROFILE_START : PROFILE_STOP)
			cycle_on = on
		var/before = REALTIMEOFDAY
		sleep(world.tick_lag)
		if(cycle_on)
			on_time += REALTIMEOFDAY - before
	if(!profiling && cycle_on)
		world.Profile(PROFILE_STOP)
	cycle_running = FALSE

/// What share of the time BYOND's figures cover, for reports (1 = all of it)
/datum/controller/subsystem/profiler/proc/sampled_share()
	if(!profiling || engine == "hippie" || duty >= 100 || REALTIMEOFDAY < full_until)
		return 1
	return on_time / max(1, REALTIMEOFDAY - cycle_started)

/// world.Profile(PROFILE_REFRESH) reads the figures, and PROFILE_REFRESH is 0, the same as PROFILE_START: every read turns the
/// profiler on. In the cycle's off part, or with hippie_prof doing the profiling, turn it straight back off. Call after any read.
/datum/controller/subsystem/profiler/proc/after_read()
	if((cycle_running && !cycle_on) || engine == "hippie")
		world.Profile(PROFILE_STOP)

/// The procs that were running in the last `ms` of real time, most first (hippie_prof only): list(name = seconds)
/datum/controller/subsystem/profiler/proc/recent(ms)
	. = list()
	if(engine != "hippie")
		return
	var/list/rows = json_decode(hippie_prof("recent", round(ms)))
	for(var/list/row in rows)
		.[row["name"]] = row["self"]

/// The five stacks the server was in most over the last `ms` of real time, the heaviest first (hippie_prof only): list(list("ms",
/// "depth", "stack" = list(bottom ... top)), ...). The top 32 frames of each; "depth" is how deep it really was.
/datum/controller/subsystem/profiler/proc/recent_stacks(ms)
	. = list()
	if(engine != "hippie")
		return
	var/list/rows = json_decode(hippie_prof("stacks", round(ms)))
	for(var/list/row in rows)
		. += list(row)

// tg's, from hippie_prof when it's doing the profiling, and with BYOND's stopped again right after the read in the cycle's off part
/datum/controller/subsystem/profiler/DumpFile()
	var/timer = TICK_USAGE_REAL
	var/current_profile_data
	if(engine == "hippie")
		current_profile_data = hippie_prof("dump")
	else
		current_profile_data = world.Profile(PROFILE_REFRESH, format = "json")
		after_read()
	fetch_cost = MC_AVERAGE(fetch_cost, TICK_DELTA_TO_MS(TICK_USAGE_REAL - timer))
	CHECK_TICK
	if(!length(current_profile_data)) //Would be nice to have explicit proc to check this
		stack_trace("Warning, profiling stopped manually before dump.")
	// Written over the old one by the log writer's thread (hippie_log_replace(), __HELPERS/log_writer.dm), not fdel() and WRITE_FILE()
	// here and now: 0.4-0.9 MB every 5 minutes, on the game's thread, was the one write left that a slow drive could still stall it on.
	timer = TICK_USAGE_REAL
	hippie_log_replace("[GLOB.log_directory]/profiler.json", current_profile_data)
	write_cost = MC_AVERAGE(write_cost, TICK_DELTA_TO_MS(TICK_USAGE_REAL - timer))

#undef HIPPIE_PROF_DLL
