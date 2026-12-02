 /**
  * StonedMC
  *
  * Designed to properly split up a given tick among subsystems
  * Note: if you read parts of this code and think "why is it doing it that way"
  * Odds are, there is a reason
  *
 **/

//This is the ABSOLUTE ONLY THING that should init globally like this
GLOBAL_REAL(Master, /datum/controller/master) = new

//THIS IS THE INIT ORDER
//Master -> SSPreInit -> GLOB -> world -> config -> SSInit -> Failsafe
//GOT IT MEMORIZED?

/datum/controller/master
	name = "Master"

	// Are we processing (higher values increase the processing delay by n ticks)
	var/processing = TRUE
	// How many times have we ran
	var/iteration = 0

	// world.time of last fire, for tracking lag outside of the mc
	var/last_run

	// List of subsystems to process().
	var/list/subsystems

	// Vars for keeping track of tick drift.
	var/init_timeofday
	var/init_time
	var/tickdrift = 0

	var/sleep_delta = 1

	///Only run ticker subsystems for the next n ticks.
	var/skip_ticks = 0 
	/// hippie -- the iteration laggy_byond_map_update_incoming() last skipped, so it can't skip two ticks running
	var/last_map_update_skip = -1

	var/make_runtime = 0

	var/initializations_finished_with_no_players_logged_in	//I wonder what this could be?

	// The type of the last subsystem to be process()'d.
	// hippie -- only while the MC is inside that subsystem's turn: cleared once its fire() hands back, so a restart blames a
	// subsystem only when the MC really stopped in it (RunQueue runtimed on it), not whichever one happened to run last.
	var/last_type_processed

	/// hippie -- held by Loop()'s stack: the Failsafe restarts the MC straight away when that stack is gone (ported from tg)
	var/datum/stack_end_detector/stack_end_detector
	/// hippie -- average share of the tick (%) already used by other procs when the MC got its turn: the lag that isn't the MC's
	var/pre_mc_usage = 0
	/// hippie -- the last fire() that held the server for over 1 s (subsystem.dm ignite()): list(name, ms, world.time) (mc_watchdog.dm)
	var/list/last_long_fire
	/// hippie -- the most ticks Loop() backs off by when other procs keep using up the tick first (tools/mc_check lifts it to compare)
	var/static/sleep_delta_max = MC_SLEEP_DELTA_MAX
	/// hippie -- how many turns in a row Loop() skips because other code used up the tick, before it runs anyway (tools/mc_check
	/// lifts it to compare)
	var/static/contention_force_after = MC_CONTENTION_SKIPS_MAX
	/// hippie -- tools/mc_check only: added to the tick usage Loop() finds at its turn, as if other code had used that much
	var/static/contention_test_usage = 0

	var/datum/controller/subsystem/queue_head //Start of queue linked list
	var/datum/controller/subsystem/queue_tail //End of queue linked list (used for appending to the list)
	var/queue_priority_count = 0 //Running total so that we don't have to loop thru the queue each run to split up the tick
	var/queue_priority_count_bg = 0 //Same, but for background subsystems
	var/map_loading = FALSE	//Are we loading in a new map?

	var/current_runlevel	//for scheduling different subsystems for different stages of the round
	var/sleep_offline_after_initializations = TRUE

	var/static/restart_clear = 0
	var/static/restart_timeout = 0
	var/static/restart_count = 0

	var/static/random_seed

	//current tick limit, assigned before running a subsystem.
	//used by CHECK_TICK as well so that the procs subsystems call can obey that SS's tick limits
	var/static/current_ticklimit = TICK_LIMIT_RUNNING

/datum/controller/master/New()
	if(!config)
		config = new
	// Highlander-style: there can only be one! Kill off the old and replace it with the new.

	if(!random_seed)
		random_seed = (TEST_RUN_PARAMETER in world.params) ? 29051994 : rand(1, 1e9)
		rand_seed(random_seed)

	var/list/_subsystems = list()
	subsystems = _subsystems
	if (Master != src)
		if (istype(Master))
			Recover()
			qdel(Master)
		else
			var/list/subsytem_types = subtypesof(/datum/controller/subsystem)
			sortTim(subsytem_types, /proc/cmp_subsystem_init)
			for(var/I in subsytem_types)
				_subsystems += new I
		Master = src

	if(!GLOB)
		new /datum/controller/global_vars

/datum/controller/master/Destroy()
	..()
	// Tell qdel() to Del() this object.
	return QDEL_HINT_HARDDEL_NOW

/datum/controller/master/Shutdown()
	processing = FALSE
	sortTim(subsystems, /proc/cmp_subsystem_init)
	reverseRange(subsystems)
	for(var/datum/controller/subsystem/ss in subsystems)
		log_world("Shutting down [ss.name] subsystem...")
		ss.Shutdown()
	log_world("Shutdown complete")

// Returns 1 if we created a new mc, 0 if we couldn't due to a recent restart,
//	-1 if we encountered a runtime trying to recreate it
/proc/Recreate_MC()
	. = -1 //so if we runtime, things know we failed
	if (world.time < Master.restart_timeout)
		return 0
	// hippie -- quiet since the last restart: forget half of them. This was <, which halved the count on quick repeats instead, so
	// an MC that kept dying was restarted every 10 s forever rather than given longer each time. Capped at 30 s between restarts.
	if (world.time >= Master.restart_clear)
		Master.restart_count *= 0.5

	var/delay = min(50 * ++Master.restart_count, 30 SECONDS)
	Master.restart_timeout = world.time + delay
	Master.restart_clear = world.time + (delay * 2)
	Master.processing = FALSE //stop ticking this one
	try
		new/datum/controller/master()
	catch
		return -1
	return 1


/datum/controller/master/Recover()
	var/msg = "## DEBUG: [time2text(world.timeofday)] MC restarted. Reports:\n"
	for (var/varname in Master.vars)
		switch (varname)
			if("name", "tag", "bestF", "type", "parent_type", "vars", "statclick") // Built-in junk.
				continue
			else
				var/varval = Master.vars[varname]
				if (istype(varval, /datum)) // Check if it has a type var.
					var/datum/D = varval
					msg += "\t [varname] = [D]([D.type])\n"
				else
					msg += "\t [varname] = [varval]\n"
	log_world(msg)

	var/datum/controller/subsystem/BadBoy = Master.last_type_processed
	var/FireHim = FALSE
	if(istype(BadBoy))
		msg = null
		LAZYINITLIST(BadBoy.failure_strikes)
		// hippie -- the third strike takes it offline for 5 minutes, then it gets one more chance; another strike after that keeps
		// it off until an admin turns it back on (the user's ruling, 2026-11-07). SS_NO_FIRE took it out of the MC's lists for the
		// rest of the round: with SSair that was no atmos until the next round. can_fire = FALSE can be undone.
		var/strikes = ++BadBoy.failure_strikes[BadBoy.type]
		switch(strikes)
			if(2)
				msg = "The [BadBoy.name] subsystem stopped the MC for 2 controller restarts. It will be recovered now and taken offline if it happens again."
				FireHim = TRUE
			if(3)
				msg = "The [BadBoy.name] subsystem keeps stopping the MC. It's offline for 5 minutes, then it gets one more chance."
				mc_watchdog_take_offline(BadBoy, MC_WATCHDOG_OFFLINE_RETRY)
		if(strikes > 3)
			msg = "The [BadBoy.name] subsystem stopped the MC again after its second chance. It stays offline until an admin turns it back on."
			mc_watchdog_take_offline(BadBoy, 0)
		if(msg)
			log_world(msg)
			mc_watchdog_alert(msg, strikes > 2 ? BadBoy.watchdog_link("enable", "TURN IT ON") : null)
	else
		log_world("MC restarted with no subsystem to blame: it stopped outside every subsystem's fire().")

	if (istype(Master.subsystems))
		if(FireHim)
			Master.subsystems += new BadBoy.type	//NEW_SS_GLOBAL will remove the old one
		subsystems = Master.subsystems
		current_runlevel = Master.current_runlevel
		StartProcessing(10)
	else
		to_chat(world, "<span class='boldannounce'>The Master Controller is having some issues, we will need to re-initialize EVERYTHING</span>")
		Initialize(20, TRUE)


// Please don't stuff random bullshit here,
// 	Make a subsystem, give it the SS_NO_FIRE flag, and do your work in it's Initialize()
/datum/controller/master/Initialize(delay, init_sss, tgs_prime)
	set waitfor = 0

	if(delay)
		sleep(delay)

	if(tgs_prime)
		world.TgsInitializationComplete()

	if(init_sss)
		init_subtypes(/datum/controller/subsystem, subsystems)

	to_chat(world, "<span class='boldannounce'>Initializing subsystems...</span>")

	// Sort subsystems by init_order, so they initialize in the correct order.
	sortTim(subsystems, /proc/cmp_subsystem_init)

	var/start_timeofday = REALTIMEOFDAY
	// Initialize subsystems.
	current_ticklimit = CONFIG_GET(number/tick_limit_mc_init)
	for (var/datum/controller/subsystem/SS in subsystems)
		if (SS.flags & SS_NO_INIT)
			continue
		SS.Initialize(REALTIMEOFDAY)
		CHECK_TICK
	current_ticklimit = TICK_LIMIT_RUNNING
	// hippie -- a runtime in a subsystem's Initialize() ends it there: it goes on firing half set up, and nobody was told
	for (var/datum/controller/subsystem/SS in subsystems)
		if (!(SS.flags & SS_NO_INIT) && !SS.initialized)
			var/failed = "[SS.name] didn't finish initializing (a runtime in its Initialize(): see runtime.log). It may misbehave this round."
			to_chat(world, "<span class='boldannounce'>[failed]</span>")
			mc_watchdog_alert(failed)
	var/time = (REALTIMEOFDAY - start_timeofday) / 10

	var/msg = "Initializations complete within [time] second[time == 1 ? "" : "s"]!"
	to_chat(world, "<span class='boldannounce'>[msg]</span>")
	log_world(msg)

	// hippie -- Lavaland and the space ruin levels are built now, while the lobby counts down (lobby_build.dm)
	SSmapping.start_lobby_build()

	//TEMP DIAGNOSTIC: see PROFILE_EXIT_PARAMETER definition; forces a clean shutdown so the
	//profiler subsystem flushes profiler.json immediately instead of waiting on its 5 minute timer
	if(PROFILE_EXIT_PARAMETER in world.params)
		log_world("[PROFILE_EXIT_PARAMETER] requested; shutting down now to flush the profiler dump.")
		Master.Shutdown()
		qdel(world)
		return

	// hippie -- Timewarp: fast-forward the headless runs below (hippiestation/code/modules/admin/timewarp.dm)
	if(TIMEWARP_PARAMETER in world.params)
		timewarp_set_speed(world.params[TIMEWARP_PARAMETER])

	// hippie -- Bot Gym: run the bot AI scenarios once the MC is up; the runner shuts the world down when done
	if(BOT_GYM_PARAMETER in world.params)
		sleep_offline_after_initializations = FALSE //no players connect to a headless run - the world must keep ticking
		INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(run_bot_gym), world.params[BOT_GYM_PARAMETER], world.params[BOT_GYM_RUNS_PARAMETER])

	// hippie -- Bot Shift: run a shift on the real station with a crew of bots, then judge it; the runner shuts the world down when done
	if(BOT_SHIFT_PARAMETER in world.params)
		sleep_offline_after_initializations = FALSE
		INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(run_bot_shift), world.params[BOT_SHIFT_PARAMETER], world.params[BOT_SHIFT_CREW_PARAMETER])

	// hippie -- a live test round (tools/bot_gym/run_live_round.sh): nobody connects to that either. RESUME_AFTER_INITIALIZATIONS
	// is read after the sleep(1) below, which never ends with sleep_offline on and no clients.
	if("bot-mode" in world.params)
		sleep_offline_after_initializations = FALSE

	// hippie -- Code sweep: one of everything, to see what breaks; shuts the world down when done
	if(CODE_SWEEP_PARAMETER in world.params)
		sleep_offline_after_initializations = FALSE
		INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(run_code_sweep), world.params[CODE_SWEEP_PARAMETER])

	// hippie -- Lighting bench: time the lighting engine and snapshot the station's lighting; shuts the world down when done
	if(LIGHTING_BENCH_PARAMETER in world.params)
		sleep_offline_after_initializations = FALSE
		INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(run_lighting_bench), world.params[LIGHTING_BENCH_PARAMETER])

	// hippie -- Atmos bench: time every stage of SSair over a few scenes; shuts the world down when done
	if(ATMOS_BENCH_PARAMETER in world.params)
		sleep_offline_after_initializations = FALSE
		INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(run_atmos_bench), world.params[ATMOS_BENCH_PARAMETER])

	// hippie -- Department gear self-test: drives the new department gear in the real engine; shuts the world down when done
	if(DEPT_GEAR_TEST_PARAMETER in world.params)
		sleep_offline_after_initializations = FALSE
		INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(run_dept_gear_test))

	if (!current_runlevel)
		SetRunLevel(1)

	// Sort subsystems by display setting for easy access.
	sortTim(subsystems, /proc/cmp_subsystem_display)
	// Set world options.
	world.fps = CONFIG_GET(number/fps)
	SStimer.reset_buckets() // hippie -- sized for the rate at PreInit: above 20 ticks, a timer set before SStimer next fires lands off the end and is lost
	var/initialized_tod = REALTIMEOFDAY

	if(sleep_offline_after_initializations)
		world.sleep_offline = TRUE
	sleep(1)

	if(sleep_offline_after_initializations && CONFIG_GET(flag/resume_after_initializations))
		world.sleep_offline = FALSE
	initializations_finished_with_no_players_logged_in = initialized_tod < REALTIMEOFDAY - 10
	// Loop.
	Master.StartProcessing(0)

/datum/controller/master/proc/SetRunLevel(new_runlevel)
	var/old_runlevel = current_runlevel
	if(isnull(old_runlevel))
		old_runlevel = "NULL"

	testing("MC: Runlevel changed from [old_runlevel] to [new_runlevel]")
	current_runlevel = log(2, new_runlevel) + 1
	if(current_runlevel < 1)
		CRASH("Attempted to set invalid runlevel: [new_runlevel]")

// Starts the mc, and sticks around to restart it if the loop ever ends.
/datum/controller/master/proc/StartProcessing(delay)
	set waitfor = 0
	if(delay)
		sleep(delay)
	testing("Master starting processing")
	var/rtn = Loop()
	if (rtn > 0 || processing < 0)
		return //this was suppose to happen.
	//loop ended, restart the mc
	log_game("MC crashed or runtimed, restarting")
	message_admins("MC crashed or runtimed, restarting")
	var/rtn2 = Recreate_MC()
	if (rtn2 <= 0)
		log_game("Failed to recreate MC (Error code: [rtn2]), it's up to the failsafe now")
		message_admins("Failed to recreate MC (Error code: [rtn2]), it's up to the failsafe now")
		Failsafe.defcon = 2

// Main loop.
/datum/controller/master/proc/Loop()
	. = -1
	//Prep the loop (most of this is because we want MC restarts to reset as much state as we can, and because
	//	local vars rock

	//all this shit is here so that flag edits can be refreshed by restarting the MC. (and for speed)
	var/list/tickersubsystems = list()
	var/list/runlevel_sorted_subsystems = list(list())	//ensure we always have at least one runlevel
	var/timer = world.time
	for (var/thing in subsystems)
		var/datum/controller/subsystem/SS = thing
		if (SS.flags & SS_NO_FIRE)
			continue
		SS.queued_time = 0
		SS.queue_next = null
		SS.queue_prev = null
		if (SS.state == SS_SLEEPING || SS.state == SS_PAUSING)
			SS.fire_generation++ // hippie -- its old fire() may still wake: it mustn't touch the state of runs after this
			SS.stale_fires++ // hippie -- and pause() checks who's asking until it has (subsystem.dm)
		SS.state = SS_IDLE
		if (SS.flags & SS_TICKER)
			tickersubsystems += SS
			timer += world.tick_lag * rand(1, 5)
			SS.next_fire = timer
			continue

		var/ss_runlevels = SS.runlevels
		var/added_to_any = FALSE
		for(var/I in 1 to GLOB.bitflags.len)
			if(ss_runlevels & GLOB.bitflags[I])
				while(runlevel_sorted_subsystems.len < I)
					runlevel_sorted_subsystems += list(list())
				runlevel_sorted_subsystems[I] += SS
				added_to_any = TRUE
		if(!added_to_any)
			WARNING("[SS.name] subsystem is not SS_NO_FIRE but also does not have any runlevels set!")

	queue_head = null
	queue_tail = null
	//these sort by lower priorities first to reduce the number of loops needed to add subsequent SS's to the queue
	//(higher subsystems will be sooner in the queue, adding them later in the loop means we don't have to loop thru them next queue add)
	sortTim(tickersubsystems, /proc/cmp_subsystem_priority)
	for(var/I in runlevel_sorted_subsystems)
		sortTim(I, /proc/cmp_subsystem_priority)
		I += tickersubsystems

	var/cached_runlevel = current_runlevel
	var/list/current_runlevel_subsystems = runlevel_sorted_subsystems[cached_runlevel]

	init_timeofday = REALTIMEOFDAY
	init_time = world.time

	iteration = 1
	var/error_level = 0
	var/sleep_delta = 1
	var/contention_skips = 0 // hippie -- turns skipped in a row because other code had used up the tick
	var/list/subsystems_to_check

	// hippie -- the stack end detector (ported from tg): this local is the canary's only reference, so it's deleted the moment this
	// proc's stack is gone, however that happened, and the Failsafe sees it at once instead of waiting out its countdown
	stack_end_detector = new()
	var/datum/stack_canary/canary = stack_end_detector.prime_canary()
	canary.use_variable()
	//the actual loop.

	while (1)
		tickdrift = max(0, MC_AVERAGE_FAST(tickdrift, (((REALTIMEOFDAY - init_timeofday) - (world.time - init_time)) / world.tick_lag)))
		var/starting_tick_usage = TICK_USAGE + contention_test_usage
		pre_mc_usage = MC_AVERAGE_FAST(pre_mc_usage, starting_tick_usage) // hippie
		if (processing <= 0)
			current_ticklimit = TICK_LIMIT_RUNNING
			if (build_ticklimit) // hippie -- the lobby build sets its own pace (lobby_build.dm)
				current_ticklimit = build_ticklimit
			sleep(10)
			continue

		//Anti-tick-contention heuristics:
		//if there are mutiple sleeping procs running before us hogging the cpu, we have to run later.
		//	(because sleeps are processed in the order received, longer sleeps are more likely to run first)
		var/forced = FALSE
		if (starting_tick_usage > TICK_LIMIT_MC) //if there isn't enough time to bother doing anything this tick, sleep a bit.
			// hippie -- but not for ever. When other code woke before the MC and used up every tick (a proc started from a
			// subsystem's turn that keeps going, a griefer's), the MC skipped every turn without going round, so the
			// Failsafe restarted it again and again and no subsystem ran at all. After 2 skips in a row it runs anyway, with
			// one tick's normal budget on top of what's been used.
			if (contention_skips < contention_force_after)
				contention_skips++
				// hippie -- capped: it doubled with every skip in a row, with no limit
				sleep_delta = min(sleep_delta * 2, sleep_delta_max)
				current_ticklimit = TICK_LIMIT_RUNNING * 0.5
				if (build_ticklimit) // hippie -- the lobby build sets its own pace (lobby_build.dm)
					current_ticklimit = build_ticklimit
				sleep(world.tick_lag * (processing * sleep_delta))
				continue
			forced = TRUE
		contention_skips = 0

		//Byond resumed us late. assume it might have to do the same next tick
		if (last_run + CEILING(world.tick_lag * (processing * sleep_delta), world.tick_lag) < world.time)
			sleep_delta += 1

		sleep_delta = MC_AVERAGE_FAST(sleep_delta, 1) //decay sleep_delta

		if (starting_tick_usage > (TICK_LIMIT_MC*0.75)) //we ran 3/4 of the way into the tick
			sleep_delta += 1

		//debug
		if (make_runtime)
			var/datum/controller/subsystem/SS
			SS.can_fire = 0

		if (!Failsafe || (Failsafe.processing_interval > 0 && (Failsafe.lasttick+(Failsafe.processing_interval*5)) < world.time))
			new/datum/controller/failsafe() // (re)Start the failsafe.

		//now do the actual stuff
		if (!skip_ticks)
			var/checking_runlevel = current_runlevel
			if(cached_runlevel != checking_runlevel)
				//resechedule subsystems
				cached_runlevel = checking_runlevel
				current_runlevel_subsystems = runlevel_sorted_subsystems[cached_runlevel]
				var/stagger = world.time
				for(var/I in current_runlevel_subsystems)
					var/datum/controller/subsystem/SS = I
					if(SS.next_fire <= world.time)
						stagger += world.tick_lag * rand(1, 5)
						SS.next_fire = stagger

			subsystems_to_check = current_runlevel_subsystems
		else
			subsystems_to_check = tickersubsystems

		if (CheckQueue(subsystems_to_check) <= 0)
			if (!SoftReset(tickersubsystems, runlevel_sorted_subsystems))
				log_world("MC: SoftReset() failed, crashing")
				return
			if (!error_level)
				iteration++
			error_level++
			current_ticklimit = TICK_LIMIT_RUNNING
			sleep(10)
			continue

		if (queue_head)
			if (RunQueue(forced) <= 0)
				if (!SoftReset(tickersubsystems, runlevel_sorted_subsystems))
					log_world("MC: SoftReset() failed, crashing")
					return
				if (!error_level)
					iteration++
				error_level++
				current_ticklimit = TICK_LIMIT_RUNNING
				sleep(10)
				continue
		error_level--
		if (!queue_head) //reset the counts if the queue is empty, in the off chance they get out of sync
			queue_priority_count = 0
			queue_priority_count_bg = 0

		iteration++
		last_run = world.time
		if (skip_ticks)
			skip_ticks--
		src.sleep_delta = MC_AVERAGE_FAST(src.sleep_delta, sleep_delta)
		current_ticklimit = TICK_LIMIT_RUNNING
		if (processing * sleep_delta <= world.tick_lag)
			current_ticklimit -= (TICK_LIMIT_RUNNING * 0.25) //reserve the tail 1/4 of the next tick for the mc if we plan on running next tick
		if (build_ticklimit) // hippie -- the lobby build sets its own pace (lobby_build.dm)
			current_ticklimit = build_ticklimit
		sleep(world.tick_lag * (processing * sleep_delta))




// This is what decides if something should run.
/datum/controller/master/proc/CheckQueue(list/subsystemstocheck)
	. = 0 //so the mc knows if we runtimed

	//we create our variables outside of the loops to save on overhead
	var/SS_flags

	var/now = world.time // hippie
	// hippie -- the loop var is typed (as anything: no type test) and the null test comes after the due test. This loop passes ~60
	// subsystems on every tick, most of them not due, and each cost a null test and a copy into SS before the one read that sends it on.
	for (var/datum/controller/subsystem/SS as anything in subsystemstocheck)
		if (SS?.next_fire > now) // hippie -- first: most aren't due, and this way that's one read, not three. A null entry reads as null, which isn't > now
			continue
		if (!SS)
			subsystemstocheck -= SS
			continue // hippie -- it went on to read .state off the null
		if (SS.state != SS_IDLE)
			continue
		if (SS.can_fire <= 0)
			continue
		SS_flags = SS.flags
		if (SS_flags & SS_NO_FIRE)
			subsystemstocheck -= SS
			continue
		if ((SS_flags & (SS_TICKER|SS_KEEP_TIMING)) == SS_KEEP_TIMING && SS.last_fire + (SS.wait * 0.75) > now)
			continue
		// hippie -- nothing to do: not queued, so no enqueue, RunQueue bookkeeping, ignite() or fire() for nothing. ~240 of the
		// ~315 fires a game second were tickers walking empty lists (subsystem_idle.dm)
		if (SS.idle_check && !SS.has_work())
			SS.next_fire = now + ((SS_flags & SS_TICKER) ? world.tick_lag * SS.wait : SS.wait)
			continue
		SS.enqueue()
	. = 1


// Run thru the queue of subsystems to run, running them while balancing out their allocated tick precentage
/datum/controller/master/proc/RunQueue(forced = FALSE)
	. = 0
	var/datum/controller/subsystem/queue_node
	var/queue_node_flags
	var/queue_node_priority
	var/queue_node_paused

	var/current_tick_budget
	var/tick_precentage
	var/tick_remaining
	var/ran = TRUE //this is right
	var/ran_non_ticker = FALSE
	var/bg_calc //have we swtiched current_tick_budget to background mode yet?
	var/tick_usage
	var/mc_limit = TICK_LIMIT_MC
	var/run_limit = TICK_LIMIT_RUNNING
	if (forced) // hippie -- other code used up the tick twice running before the MC's turn (Loop()): one tick's normal budget on top
		mc_limit += TICK_USAGE
		run_limit += TICK_USAGE

	//keep running while we have stuff to run and we haven't gone over a tick
	//	this is so subsystems paused eariler can use tick time that later subsystems never used
	while (ran && queue_head && TICK_USAGE < mc_limit)
		ran = FALSE
		bg_calc = FALSE
		current_tick_budget = queue_priority_count
		queue_node = queue_head
		while (queue_node)
			if (ran && TICK_USAGE > run_limit)
				break
			last_type_processed = queue_node // hippie -- from the start of its turn: a runtime anywhere in it is put down to it
			queue_node_flags = queue_node.flags
			queue_node_priority = queue_node.queued_priority

			if (!(queue_node_flags & SS_TICKER) && skip_ticks)
				queue_node = queue_node.queue_next
				continue
			//super special case, subsystems where we can't make them pause mid way through
			//if we can't run them this tick (without going over a tick)
			//we bump up their priority and attempt to run them next tick
			//(unless we haven't even ran anything this tick, since its unlikely they will ever be able run
			//	in those cases, so we just let them run)
			if (queue_node_flags & SS_NO_TICK_CHECK)
				if (queue_node.tick_usage > run_limit - TICK_USAGE && ran_non_ticker)
					if (!(queue_node_flags & SS_BACKGROUND))
						queue_node.queued_priority += queue_priority_count * 0.1
						queue_priority_count -= queue_node_priority
						queue_priority_count += queue_node.queued_priority
						current_tick_budget -= queue_node_priority
						queue_node = queue_node.queue_next
					continue

			if (!bg_calc && (queue_node_flags & SS_BACKGROUND))
				current_tick_budget = queue_priority_count_bg
				bg_calc = TRUE

			tick_remaining = run_limit - TICK_USAGE

			if (current_tick_budget > 0 && queue_node_priority > 0)
				tick_precentage = tick_remaining / (current_tick_budget / queue_node_priority)
			else
				tick_precentage = tick_remaining

			tick_precentage = max(tick_precentage*0.5, tick_precentage-queue_node.tick_overrun)

			current_ticklimit = round(TICK_USAGE + tick_precentage)

			// hippie start -- a subsystem with a tick_share takes no more than that much of any one tick, and waits for the next
			// tick once it has (hippiestation/code/controllers/tick_share.dm). Skipped before it counts as having run, so a pass
			// with nothing else to run ends the loop.
			if (queue_node.tick_share)
				if (queue_node.share_tick != world.time)
					queue_node.share_tick = world.time
					queue_node.share_left = queue_node.tick_share
				if (queue_node.share_left <= 0)
					queue_node = queue_node.queue_next
					continue
				current_ticklimit = min(current_ticklimit, round(TICK_USAGE + queue_node.share_left))
			// hippie end

			if (!(queue_node_flags & SS_TICKER))
				ran_non_ticker = TRUE
			ran = TRUE

			queue_node_paused = (queue_node.state == SS_PAUSED || queue_node.state == SS_PAUSING)

			queue_node.state = SS_RUNNING

			tick_usage = TICK_USAGE
			var/state = queue_node.ignite(queue_node_paused, queue_node.fire_generation) // hippie -- the run's generation, for pause() (subsystem.dm current_run())
			tick_usage = TICK_USAGE - tick_usage

			if (state == SS_RUNNING)
				state = SS_IDLE
			current_tick_budget -= queue_node_priority


			if (tick_usage < 0)
				tick_usage = 0
			if (queue_node.tick_share) // hippie -- tick_share.dm
				queue_node.share_left -= tick_usage
			queue_node.total_ms += TICK_DELTA_TO_MS(tick_usage) //hippie
			queue_node.tick_overrun = max(0, MC_AVG_FAST_UP_SLOW_DOWN(queue_node.tick_overrun, tick_usage-tick_precentage))
			queue_node.state = state
			last_type_processed = null // hippie -- its turn is over: a stall from here on isn't its doing

			if (state == SS_PAUSED)
				queue_node.paused_ticks++
				queue_node.paused_tick_usage += tick_usage
				queue_node = queue_node.queue_next
				continue

			queue_node.ticks = MC_AVERAGE(queue_node.ticks, queue_node.paused_ticks)
			tick_usage += queue_node.paused_tick_usage

			queue_node.tick_usage = MC_AVERAGE_FAST(queue_node.tick_usage, tick_usage)

			queue_node.cost = MC_AVERAGE_FAST(queue_node.cost, TICK_DELTA_TO_MS(tick_usage))
			queue_node.paused_ticks = 0
			queue_node.paused_tick_usage = 0

			if (bg_calc) //update our running total
				queue_priority_count_bg -= queue_node_priority
			else
				queue_priority_count -= queue_node_priority

			queue_node.last_fire = world.time
			queue_node.times_fired++

			if (queue_node_flags & SS_TICKER)
				queue_node.next_fire = world.time + (world.tick_lag * queue_node.wait)
			else if (queue_node_flags & SS_POST_FIRE_TIMING)
				queue_node.next_fire = world.time + queue_node.wait + (world.tick_lag * (queue_node.tick_overrun/100))
			else if (queue_node_flags & SS_KEEP_TIMING)
				queue_node.next_fire += queue_node.wait
			else
				queue_node.next_fire = queue_node.queued_time + queue_node.wait + (world.tick_lag * (queue_node.tick_overrun/100))

			queue_node.queued_time = 0

			//remove from queue
			queue_node.dequeue()

			queue_node = queue_node.queue_next

	last_type_processed = null // hippie -- nodes skipped above set it without running
	. = 1

//resets the queue, and all subsystems, while filtering out the subsystem lists
//	called if any mc's queue procs runtime or exit improperly.
/datum/controller/master/proc/SoftReset(list/ticker_SS, list/runlevel_SS)
	. = 0
	log_world("MC: SoftReset called, resetting MC queue state.")
	if (!istype(subsystems) || !istype(ticker_SS) || !istype(runlevel_SS))
		log_world("MC: SoftReset: Bad list contents: '[subsystems]' '[ticker_SS]' '[runlevel_SS]'")
		return
	var/subsystemstocheck = subsystems + ticker_SS
	for(var/I in runlevel_SS)
		subsystemstocheck |= I

	for (var/thing in subsystemstocheck)
		var/datum/controller/subsystem/SS = thing
		if (!SS || !istype(SS))
			//list(SS) is so if a list makes it in the subsystem list, we remove the list, not the contents
			subsystems -= list(SS)
			ticker_SS -= list(SS)
			for(var/I in runlevel_SS)
				I -= list(SS)
			log_world("MC: SoftReset: Found bad entry in subsystem list, '[SS]'")
			continue
		if (SS.queue_next && !istype(SS.queue_next))
			log_world("MC: SoftReset: Found bad data in subsystem queue, queue_next = '[SS.queue_next]'")
		SS.queue_next = null
		if (SS.queue_prev && !istype(SS.queue_prev))
			log_world("MC: SoftReset: Found bad data in subsystem queue, queue_prev = '[SS.queue_prev]'")
		SS.queue_prev = null
		SS.queued_priority = 0
		SS.queued_time = 0
		if (SS.state == SS_SLEEPING || SS.state == SS_PAUSING)
			SS.fire_generation++ // hippie -- see Loop()
			SS.stale_fires++
		SS.state = SS_IDLE
	if (queue_head && !istype(queue_head))
		log_world("MC: SoftReset: Found bad data in subsystem queue, queue_head = '[queue_head]'")
	queue_head = null
	if (queue_tail && !istype(queue_tail))
		log_world("MC: SoftReset: Found bad data in subsystem queue, queue_tail = '[queue_tail]'")
	queue_tail = null
	queue_priority_count = 0
	queue_priority_count_bg = 0
	log_world("MC: SoftReset: Finished.")
	. = 1

/// Warns us that the end of tick byond map_update will be laggier then normal, so that we can just skip running subsystems this tick.
/datum/controller/master/proc/laggy_byond_map_update_incoming()
	// hippie -- never two ticks in a row. Explosions call this every tick they touch turfs, so under a steady stream of them
	// (a meteor storm) every non-ticker subsystem was skipped for as long as it lasted - atmos, machines and mobs froze
	// solid for 10+ seconds at a time. Skipping every other tick still gives the map update its breathing room.
	if (!skip_ticks && last_map_update_skip != iteration - 1)
		skip_ticks = 1
		last_map_update_skip = iteration


/datum/controller/master/stat_entry()
	if(!statclick)
		statclick = new/obj/effect/statclick/debug(null, "Initializing...", src)

	stat("Byond:", "(FPS:[world.fps]) (TickCount:[world.time/world.tick_lag]) (TickDrift:[round(Master.tickdrift,1)]([round((Master.tickdrift/(world.time/world.tick_lag))*100,0.1)]%)) (Internal Tick Usage: [round(MAPTICK_LAST_INTERNAL_TICK_USAGE,0.1)]%)")
	stat("Master Controller:", statclick.update("(TickRate:[Master.processing]) (Iteration:[Master.iteration]) (TickLimit: [round(Master.current_ticklimit, 0.1)])"))


/datum/controller/master/StartLoadingMap()
	//disallow more than one map to load at once, multithreading it will just cause race conditions
	while(map_loading)
		stoplag()
	for(var/S in subsystems)
		var/datum/controller/subsystem/SS = S
		SS.StartLoadingMap()
	map_loading = TRUE

/datum/controller/master/StopLoadingMap(bounds = null)
	map_loading = FALSE
	for(var/S in subsystems)
		var/datum/controller/subsystem/SS = S
		SS.StopLoadingMap()


/datum/controller/master/proc/UpdateTickRate()
	if (!processing)
		return
	var/client_count = length(GLOB.clients)
	if (client_count < CONFIG_GET(number/mc_tick_rate/disable_high_pop_mc_mode_amount))
		processing = CONFIG_GET(number/mc_tick_rate/base_mc_tick_rate)
	else if (client_count > CONFIG_GET(number/mc_tick_rate/high_pop_mc_mode_amount))
		processing = CONFIG_GET(number/mc_tick_rate/high_pop_mc_tick_rate)
