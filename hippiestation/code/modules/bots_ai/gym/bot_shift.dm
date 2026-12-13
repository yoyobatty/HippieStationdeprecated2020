// Bot Shift - a whole shift on the real station, crewed by bots and fast-forwarded.
//
// The Bot Gym (bot_gym.dm) tests one behaviour at a time in a sealed arena. This is the other
// half: it boots the real map, starts the round, late-joins a crew of bots and leaves them to it.
// Nothing is scripted - they do whatever their jobs have them do, for a whole shift. With timewarp
// on (admin/timewarp.dm) a 30 minute shift takes a couple of minutes.
//
// At the end every bot is judged (alive, never frozen, no robotic tells), so is the work each
// department should have got done (engine running, air loop set, trays planted...), and so is
// the code (no bot AI exceptions, no runtimes in bot code).
//
// Run it:   tools/bot_gym/run_bot_shift.sh [minutes] [crew]
// or boot:  DreamDaemon hippiestation.dmb -params "bot-shift=30&timewarp=0"
//           also: bot-crew=Station Engineer*2,Botanist    bot-events=1 (leave random events on)
//                 bot-profile=1 (profile the shift; read it with tools/bot_gym/shift_profile.py)
//                 bot-round=1 (a whole round: the shift runs until the crew has called the shuttle and left, with the
//                 minutes given to bot-shift as the limit; bot-round=20 has the heads call it at 20 minutes)
// Results:  data/bot_shift/summary.txt, results.json and timeline.txt
//
// How fast a shift runs is set by how busy the server is, which is mostly the bots' pathfinding -
// the summary's load and pathfinding lines say how that went. A run where the server couldn't keep
// up says so, because bots then run slow in game time and look stuck when they aren't.
//
// To judge more of a department's work, add a /datum/bot_shift_check below.

#define BOT_SHIFT_DEFAULT_MINUTES 30
#define BOT_SHIFT_DEFAULT_CREW "Chief Engineer,Station Engineer*2,Atmospheric Technician,Botanist,Medical Doctor,Chemist,Security Officer,Assistant*2,Janitor,Cook,Bartender,Scientist,Cargo Technician,Quartermaster"
#define BOT_ROUND_DEFAULT_CREW "fill:20"
/// Late-joiners trickle in rather than all appearing on the same tick.
#define BOT_SHIFT_ARRIVAL_GAP (3 SECONDS)
/// Standing still this long with nothing going on gets a warning...
#define BOT_SHIFT_IDLE_WARN (60 SECONDS)
/// ...and this long is a bot that has frozen up.
#define BOT_SHIFT_STUCK (3 MINUTES)
/// One goal taking this long is worth a look.
#define BOT_SHIFT_SLOW_GOAL (10 MINUTES)
/// Giving up on the same kind of goal this often without ever managing it is worth a look.
#define BOT_SHIFT_FUTILE_GOAL 3

GLOBAL_DATUM(bot_shift, /datum/bot_shift)

/datum/bot_brain
	/// This bot's record in the running Bot Shift, if there is one.
	var/datum/bot_shift_member/shift_member

/datum/bot_goal
	/// world.time this goal was handed to a bot, for Bot Shift's goal timing.
	var/shift_started_at

/proc/bot_shift_clock(deciseconds)
	var/seconds = round(deciseconds / 10)
	return "[round(seconds / 60)]:[seconds % 60 < 10 ? "0" : ""][seconds % 60]"

/proc/bot_shift_duration(deciseconds)
	var/seconds = round(deciseconds / 10)
	return seconds >= 60 ? "[round(seconds / 60)]m [seconds % 60]s" : "[seconds]s"

// ---------------------------------------------------------------------------------------------
// The runner
// ---------------------------------------------------------------------------------------------

/// Starts the round, runs a bot-crewed shift of the given length, writes the results, shuts down.
/proc/run_bot_shift(minutes, crew_text)
	// Headless: nobody is connected, and with sleep_offline on the world pauses.
	Master.sleep_offline_after_initializations = FALSE
	world.sleep_offline = FALSE
	if(!(BOT_SHIFT_EVENTS_PARAMETER in world.params))
		CONFIG_SET(flag/allow_random_events, FALSE) //a meteor shower isn't the bots' doing - keep shifts comparable
	GLOB.master_mode = "extended" // data/mode.txt is whatever the last real round left there, and most modes won't start with nobody playing
	SSticker.start_immediately = TRUE
	var/round_deadline = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < round_deadline)
		sleep(1 SECONDS)
	var/datum/bot_shift/shift = new(minutes, crew_text)
	GLOB.bot_shift = shift
	shift.run_shift()
	shift.write_results()
	log_world("BOT SHIFT: done")
	Master.Shutdown()
	qdel(world)

/datum/bot_shift
	/// How long the shift runs, in game time.
	var/length
	/// Booted with bot-round: a whole round, over when the crew has left. `length` is then the limit.
	var/whole_round = FALSE
	/// The bots bot-antags made head revolutionaries: their names, to count them. Never the mobs: a list here kept a gibbed one from
	/// being garbage collected, and a hard delete is a 30-50 ms freeze (qdel.log).
	var/list/revolutionaries = list()
	/// The bots bot-antags made changelings (names, as above).
	var/list/changelings = list()
	/// The bots bot-antags made traitors: their minds, which follow them into a clone and let go of a body that's deleted
	/// (/mob/Destroy() clears mind.current), where the mob itself would be kept from being collected.
	var/list/datum/mind/traitors = list()
	/// station_power_text() every five minutes.
	var/list/power_curve = list()
	/// What's broken on the station a minute in (station_damage_text()), to set the end against.
	var/damage_start
	var/crew_text
	var/start_time
	var/real_start_ms
	var/real_end_ms
	var/list/datum/bot_shift_member/members = list()
	var/list/datum/bot_shift_check/checks = list()
	var/list/timeline = list()
	/// "file:line" -> list("count", "error", "bot_code") for every runtime during the shift.
	var/list/runtime_sites = list()
	/// Exceptions the bot AI caught itself (BOT AI EXCEPTION in runtime.log).
	var/list/bot_exceptions = list()
	var/bot_exception_count = 0
	/// Server load over the shift, see bot_gym_sample_load() (bot_gym.dm).
	var/list/load = list("seconds" = 0, "sum" = 0, "peak" = 0, "over" = 0)
	/// The BYOND profiler's figures for the shift, as JSON, when booted with bot-profile.
	var/profile
	/// GLOB.astar_tally as the shift began, then what the shift added to it.
	var/list/pathfinding
	/// Subsystem name -> ms it took over the shift, see sample_subsystems().
	var/list/subsystem_ms = list()
	/// Subsystem name -> times_fired when last sampled.
	var/list/subsystem_fired = list()
	/// Subsystem name -> how many sampled seconds it was the costliest one with the server over half a tick. What players feel as lag.
	var/list/subsystem_spikes = list()
	/// A line for every five minutes of the shift, see note_load_stretch().
	var/list/load_curve = list()
	/// Server load over the current five minutes.
	var/list/stretch_load = list("seconds" = 0, "sum" = 0, "peak" = 0, "over" = 0, "spikes" = 0)
	/// subsystem_ms as the current five minutes began.
	var/list/stretch_ms = list()
	/// hippie_census() at the 5th minute (half way through a shorter shift) and at the end, and when the first was taken
	var/list/census_start
	var/list/census_end
	var/census_start_at = 0

/datum/bot_shift/New(minutes, crew_text)
	length = clamp(text2num("[minutes]") || BOT_SHIFT_DEFAULT_MINUTES, 1, 600) MINUTES
	whole_round = (BOT_ROUND_PARAMETER in world.params)
	src.crew_text = replacetext(crew_text || (whole_round ? BOT_ROUND_DEFAULT_CREW : BOT_SHIFT_DEFAULT_CREW), "_", " ")

/// Game time since the shift began.
/datum/bot_shift/proc/elapsed()
	return world.time - start_time

/datum/bot_shift/proc/note(text)
	timeline += "[bot_shift_clock(elapsed())]  [text]"

/datum/bot_shift/proc/speed()
	var/real = (real_end_ms || timewarp_real_ms()) - real_start_ms
	return real > 0 ? round(elapsed() * 100 / real, 0.1) : 0

/datum/bot_shift/proc/run_shift()
	start_time = world.time
	real_start_ms = timewarp_real_ms()
	log_world("BOT SHIFT: [bot_shift_clock(length)] shift, crew: [crew_text]")
	pathfinding = GLOB.astar_tally.Copy()
	if(BOT_SHIFT_PROFILE_PARAMETER in world.params)
		world.Profile(PROFILE_RESTART)
	muster()
	make_antagonists()
	schedule_forced_events()
	// The crew take a minute and more to arrive (muster()), and the first in are about the station meanwhile: one killed on the way in (a
	// wizard's fireball, wizafter1112c) had its brain deleted with its body, and the supermatter check took that brain for its worker before
	// sample() had seen the death ("Cannot read null.z" in station_crystal()). One look at everybody first wraps up the dead (died()).
	for(var/datum/bot_shift_member/member as anything in members)
		member.sample()
	for(var/path in subtypesof(/datum/bot_shift_check))
		var/datum/bot_shift_check/check = new path(src)
		if(check.name && check.worker())
			checks += check
			check.begin()
	var/next_report = start_time + 1 MINUTES
	var/second = 0
	//an antagonist's win (the nuke going off, the blob taking the station) ends the round, and the reboot after it lost the results and
	//started the shift over, again and again
	while(elapsed() < length && SSticker.current_state != GAME_STATE_FINISHED && !SSticker.mode?.station_was_nuked)
		sleep(1 SECONDS)
		second++
		for(var/datum/bot_shift_member/member as anything in members)
			member.sample()
		bot_gym_sample_load(load)
		bot_gym_sample_load(stretch_load)
		if(world.cpu > 50)
			stretch_load["spikes"]++
		sample_subsystems()
		if(!(second % 5))
			for(var/datum/bot_shift_check/check as anything in checks)
				check.poll()
		if(world.time >= next_report)
			next_report += 1 MINUTES
			log_world("BOT SHIFT: [bot_shift_clock(elapsed())] of [bot_shift_clock(length)], [speed()]x")
			if(!census_start && elapsed() >= min(5 MINUTES, length / 2))
				census_start = hippie_census(100000) //profiler.dm: what's alive by type, from BYOND's own tables (~3 ms)
				census_start_at = elapsed()
			if(!damage_start)
				damage_start = station_damage_text()
			if(!(round(elapsed() / (1 MINUTES)) % 5))
				power_curve += station_power_text()
				note_load_stretch()
	real_end_ms = timewarp_real_ms()
	census_end = hippie_census(100000)
	if(SSticker.mode?.station_was_nuked)
		note("the nuke went off: the station is gone")
	else if(SSticker.current_state == GAME_STATE_FINISHED && !whole_round)
		note("the round ended[SSticker.news_report == BLOB_WIN ? ": the blob took the station" : ""]")
	for(var/count in pathfinding)
		pathfinding[count] = GLOB.astar_tally[count] - pathfinding[count]
	if(BOT_SHIFT_PROFILE_PARAMETER in world.params)
		profile = world.Profile(PROFILE_REFRESH, format = "json")
		world.Profile(PROFILE_STOP)
	for(var/datum/bot_shift_check/check as anything in checks)
		check.poll()

/// Knocks the tesla's power out on purpose, with the engine running (engine-test=<what>): does it survive what's meant to be
/// causing trouble? "cable1" cuts the cable under one emitter, the way a mouse would, "cable4" under all four, "gridcheck" is the
/// real random event, "blackout" is the admin button that empties every SMES.
/datum/bot_shift/proc/test_engine_power(what)
	switch(what)
		if("gridcheck")
			for(var/datum/round_event_control/grid_check/event in SSevents.control)
				event.runEvent()
		if("blackout")
			power_failure()
		if("cable1", "cable4")
			var/left = what == "cable1" ? 1 : 4
			for(var/obj/machinery/power/emitter/E in GLOB.machines)
				if(!left || !E.active || !E.powernet || !is_station_level(E.z))
					continue
				var/obj/structure/cable/C = locate() in get_turf(E)
				if(C)
					left--
					note("engine test: cutting the cable under the emitter at ([E.x],[E.y],[E.z])")
					C.deconstruct()
	note("engine test: [what] at [bot_shift_clock(elapsed())]")

/datum/bot_shift/proc/watch_a_bot()
	if(length(members))
		var/datum/bot_shift_member/member = pick(members)
		SSlighting.test_eyes = list(member.body)

/// Adds up what every subsystem cost, from the MC's own figures: times fired since the last sample by its average cost.
/// No profiler in the way, so these are real times and comparable between builds. Called once a second.
/datum/bot_shift/proc/sample_subsystems()
	var/top_ms = 0
	var/top_name
	for(var/datum/controller/subsystem/SS as anything in Master.subsystems)
		var/fired = SS.times_fired - subsystem_fired[SS.name]
		subsystem_fired[SS.name] = SS.times_fired
		if(fired > 0)
			var/ms = fired * SS.cost
			subsystem_ms[SS.name] += ms
			if(ms > top_ms)
				top_ms = ms
				top_name = SS.name
	if(world.cpu > 50 && top_name)
		subsystem_spikes[top_name]++

/// Closes off five minutes of the shift with what they cost and what has piled up, so a late round can be set against a young one.
/datum/bot_shift/proc/note_load_stretch()
	var/seconds = max(stretch_load["seconds"], 1)
	var/total = 0
	var/top_ms = 0
	var/top_name
	for(var/name in subsystem_ms)
		var/ms = subsystem_ms[name] - stretch_ms[name]
		total += ms
		if(ms > top_ms)
			top_ms = ms
			top_name = name
	load_curve += "[bot_shift_clock(elapsed())]  load [round(stretch_load["sum"] / seconds)]%, peak [round(stretch_load["peak"])]%, [stretch_load["spikes"]] spike seconds, [round(total / seconds, 0.1)] ms a game second, [top_name] [round(top_ms / seconds, 0.1)]; [length(world.contents)] atoms, [length(SStimer.timer_id_dict)] timers, [length(SSobj.processing)] objects processing, [length(SSair.active_turfs)] active turfs"
	stretch_load = list("seconds" = 0, "sum" = 0, "peak" = 0, "over" = 0, "spikes" = 0)
	stretch_ms = subsystem_ms.Copy()

/// What's alive from the first census to the end, and the types that grew most, one line
/datum/bot_shift/proc/census_text()
	if(!census_start || !census_end)
		return "none taken"
	if(census_end["error"] || census_start["error"])
		return "[census_end["error"] || census_start["error"]]"
	var/list/totals = list()
	for(var/kind in list("datum", "obj", "mob", "list"))
		totals += "[kind]s [census_start[kind]] -> [census_end[kind]]"
	var/list/grew = list()
	for(var/list/row in hippie_census_growth(census_start, census_end, 8))
		grew += "[row[1]] +[row[3] - row[2]] ([row[2]] -> [row[3]])"
	return "[bot_shift_clock(census_start_at)] to the end: [jointext(totals, ", ")]; grew most: [length(grew) ? jointext(grew, ", ") : "nothing"]"

/// The costliest subsystems as ms of server time per second of game time, one line.
/datum/bot_shift/proc/subsystem_text()
	var/game_seconds = max(elapsed() / (1 SECONDS), 1)
	var/total = 0
	var/list/parts = list()
	sortTim(subsystem_ms, GLOBAL_PROC_REF(cmp_numeric_dsc), associative = TRUE)
	for(var/name in subsystem_ms)
		var/rate = subsystem_ms[name] / game_seconds
		total += rate
		if(length(parts) < 14 && rate >= 0.1)
			parts += "[name] [round(rate, 0.1)]"
	var/list/spikes = list()
	var/spike_seconds = 0
	sortTim(subsystem_spikes, GLOBAL_PROC_REF(cmp_numeric_dsc), associative = TRUE)
	for(var/name in subsystem_spikes)
		spike_seconds += subsystem_spikes[name]
		spikes += "[name] [subsystem_spikes[name]]"
	return "[round(total, 0.1)] ms a game second: [jointext(parts, ", ")]\nLoad spikes: [spike_seconds] seconds over half a tick[length(spikes) ? ", costliest then: [jointext(spikes, ", ")]" : ""]"

/// A capital case on demand (bot_law.dm): somebody on the crew is put in front of an officer, wanted for murder. law-drill=permabrig or
/// law-drill=injection says how it's to come out.
/datum/bot_shift/proc/law_drill(drill)
	var/datum/bot_brain/officer
	for(var/datum/bot_brain/B as anything in GLOB.bot_security_brains)
		if(B.owner.stat == CONSCIOUS)
			officer = B
			break
	var/list/crew = list()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.owner.stat == CONSCIOUS && !B.is_security_job() && !(B.owner.mind?.assigned_role in GLOB.command_positions))
			crew += B
	if(!officer || !length(crew))
		log_game("BOT LAW: drill had nobody to run with")
		return
	var/datum/bot_brain/culprit = pick(crew)
	GLOB.bot_law_drill_verdict = drill == "injection" ? BOT_VERDICT_INJECTION : BOT_VERDICT_PERMABRIG
	culprit.owner.forceMove(get_turf(officer.owner))
	officer.file_crime(culprit.owner, "Murder", "A drill.", BOT_CRIME_MURDER)
	log_game("BOT LAW: drill, [culprit.owner.real_name] wanted for murder in front of [officer.owner.real_name]")

/// A department short of something (bot_collabs.dm): Science wants monkey cubes from Cargo, Hydroponics wants mutagen from Chemistry.
/datum/bot_shift/proc/collab_drill()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.is_science_job() && B.ask_cargo_for(/datum/supply_pack/critter/monkey, "some monkey cubes", "science", /obj/item/storage/box/monkeycubes))
			break
	GLOB.bot_chem_orders += list(list("label" = "unstable mutagen", "area" = /area/hydroponics, "by" = "Hydroponics"))
	GLOB.bot_poppies_wanted_at = world.time

/// Somebody on the crew turns into a role-hopper, a very competent one, and the lights start going out.
/datum/bot_shift/proc/hop_drill()
	GLOB.bot_power_out_drill = TRUE
	var/hoppers = 2
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(hoppers && B.owner.mind?.assigned_role == "Assistant")
			hoppers--
			B.set_playstyle(BOT_STYLE_HOPPER)
			B.competence = 1

/// A radiation storm, and a count half a minute after it hits and again at the end of it.
/// Every head of staff drops dead with the shift over, so the shuttle's somebody else's problem (goals/robust.dm).
/datum/bot_shift/proc/heads_drill()
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.stat != DEAD && (H.mind?.assigned_role in GLOB.command_positions))
			note("drill: [H.real_name] ([H.mind.assigned_role]) drops dead")
			H.death()
	GLOB.bot_shift_ends_at = world.time

/// What the user said over the radio in their round (2026-11-05), then a question the AI can answer from its cameras, then thanks:
/// a crew member asks, 20 seconds apart. The answers are the AI's SAY lines in game.log.
/datum/bot_shift/proc/ask_ai_drill(step)
	var/list/crew = list()
	for(var/mob/living/carbon/human/H in GLOB.bot_crew_members)
		if(H.stat == CONSCIOUS && is_station_level(H.z))
			crew += H
	if(length(crew) < 2)
		return
	var/mob/living/carbon/human/asker = crew[1]
	var/mob/living/carbon/human/other = crew[2]
	var/static/list/lines = list(";AI?", ";Any AIs?", ";AI, where's %?", ";AI, status report.", ";Thanks AI.")
	var/line = replacetext(lines[step + 1], "%", other.real_name)
	note("drill: [asker.real_name] says \"[line]\"")
	asker.say(line)
	if(step + 1 < length(lines))
		addtimer(CALLBACK(src, PROC_REF(ask_ai_drill), step + 1), 20 SECONDS)

/// Where a round's cyborgs start (in the AI satellite on Hippie, the user's round 2026-11-05): beside the AI core. A shift's are made
/// after the job landmarks have gone, so they turn up on the arrivals shuttle instead.
/datum/bot_shift/proc/borgs_to_core()
	var/mob/living/silicon/ai/A = locate() in GLOB.ai_list
	if(!A)
		return
	var/list/spots = list()
	for(var/turf/open/floor/F in range(4, A))
		if(get_area(F) == get_area(A) && !is_blocked_turf(F, TRUE))
			spots += F
	for(var/datum/bot_silicon/borg/B in GLOB.bot_silicons)
		if(length(spots))
			B.owner.forceMove(pick(spots))
			note("drill: [B.owner] starts by the AI core at [AREACOORD(B.owner)]")

/datum/bot_shift/proc/rad_drill()
	SSweather.run_weather(/datum/weather/rad_storm)
	addtimer(CALLBACK(src, PROC_REF(rad_count)), 70 SECONDS)
	addtimer(CALLBACK(src, PROC_REF(rad_count)), 160 SECONDS)

/datum/bot_shift/proc/rad_count()
	var/out = 0
	var/in_shelter = 0
	var/rads = 0
	var/list/caught = list()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.owner.stat == DEAD || !is_station_level(B.owner.z))
			continue
		rads += B.owner.radiation
		var/area/A = get_area(B.owner)
		if(is_type_in_list(A, list(/area/maintenance, /area/storage/emergency, /area/shuttle)))
			in_shelter++
		else
			out++
			caught += "[B.owner.real_name] in [A.name] ([B.current_goal ? B.current_goal.type : "no goal"])"
	log_game("RAD DRILL: [in_shelter] sheltered, [out] out in it, [rads] rads between them: [english_list(caught)]")

/// The gravity generator goes offline (grav-drill=1, at four minutes): the crew float. tools/bot_gym/stuck_walks.py counts the time bots spent
/// with a route and no step to it afterwards (bots_ai/bot_hazards.dm float_without_a_hold()).
/datum/bot_shift/proc/grav_drill()
	for(var/obj/machinery/gravity_generator/main/G in GLOB.machines)
		G.set_state(FALSE)
	log_game("GRAV DRILL: the gravity generator is off")

/// An assistant turns up in the Brig with no way out, the same as a prisoner let out of a cell.
/datum/bot_shift/proc/stuck_drill()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.owner.mind?.assigned_role != "Assistant")
			continue
		var/list/spots = list()
		for(var/turf/open/floor/T in get_area_turfs(/area/security/brig))
			if(!is_blocked_turf(T, TRUE) && !B.is_in_active_cell(T))
				spots += T
		if(length(spots))
			B.owner.forceMove(pick(spots))
			bot_log(B, "DRILL: shut in the Brig")
			return

/// Late-joins the crew, one at a time. An entry is a job title, optionally "*N" for several.
/datum/bot_shift/proc/muster()
	// Nobody's watching a shift, and lights nobody can see wait for somebody who can (lighting_source.dm): every shift
	// would show lighting costing next to nothing. One bot counts as a player, to measure what a real round costs.
	addtimer(CALLBACK(src, PROC_REF(watch_a_bot)), 30 SECONDS)
	if(world.params["griefer"])
		GLOB.bot_griefer = new
	if(world.params["law-drill"])
		addtimer(CALLBACK(src, PROC_REF(law_drill), world.params["law-drill"]), 4 MINUTES)
	if(world.params["collab-drill"])
		addtimer(CALLBACK(src, PROC_REF(collab_drill)), 3 MINUTES)
	if(world.params["hop-drill"])
		addtimer(CALLBACK(src, PROC_REF(hop_drill)), 2 MINUTES)
	if(world.params["stuck-drill"])
		addtimer(CALLBACK(src, PROC_REF(stuck_drill)), 3 MINUTES)
	if(world.params["rad-drill"])
		addtimer(CALLBACK(src, PROC_REF(rad_drill)), 4 MINUTES)
	if(world.params["grav-drill"])
		addtimer(CALLBACK(src, PROC_REF(grav_drill)), 4 MINUTES)
	if(world.params["boom-drill"])
		addtimer(CALLBACK(src, PROC_REF(boom_drill), world.params["boom-drill"]), 5 MINUTES - 20 SECONDS) //boom_drill.dm: it goes off at 5:00
	if(world.params["stress-bench"]) //stress_bench.dm: picks its spots now, before the crew's arrival uses any random numbers
		INVOKE_ASYNC(src, PROC_REF(stress_bench))
	if(world.params["bot-silly"])
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_silly_start), text2num(world.params["bot-silly"])), 90 SECONDS) //bot_silly.dm
	if(world.params["bot-cult"])
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_spawn_cult), text2num(world.params["bot-cult"])), 3 MINUTES) //goals/cult.dm
	if(world.params["bot-blob"])
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_spawn_blob)), 2 MINUTES) //goals/blob.dm
	if(world.params["bot-wizards"])
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_spawn_wizards), text2num(world.params["bot-wizards"])), 10 SECONDS) //goals/wizard.dm
	if(world.params["bot-nukeops"])
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_spawn_nukeops), text2num(world.params["bot-nukeops"])), 10 SECONDS) //goals/nuke_ops.dm
	if(world.params["bot-silicons"])
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_spawn_silicons), text2num(world.params["bot-silicons"])), 5 SECONDS) //goals/silicon.dm
		if(world.params["borgs-at-core"])
			addtimer(CALLBACK(src, PROC_REF(borgs_to_core)), 6 SECONDS)
	if(world.params["heads-drill"])
		addtimer(CALLBACK(src, PROC_REF(heads_drill)), 4 MINUTES)
	if(world.params["ask-ai"])
		addtimer(CALLBACK(src, PROC_REF(ask_ai_drill), 0), 3 MINUTES)
	if(world.params["ttv-bench"])
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(run_ttv_bench)), 5 SECONDS)
	if(world.params["engine-test"])
		addtimer(CALLBACK(src, PROC_REF(test_engine_power), world.params["engine-test"]), 7 MINUTES)
	if(world.params["lighting-unseen"] == "off")
		SSlighting.defer_unseen = FALSE
	for(var/entry in splittext(crew_text, ","))
		var/list/parts = splittext(entry, "*")
		var/job = trim(parts[1])
		if(!job)
			continue
		// "fill:25" is 25 arrivals in whatever jobs the population manager would give them (bot_population.dm).
		var/fill = findtext(job, "fill:") == 1 ? text2num(copytext(job, 6)) : 0
		for(var/i in 1 to clamp(fill || (length(parts) > 1 ? text2num(parts[2]) : 1), 1, fill ? 120 : 20))
			if(fill)
				job = GLOB.bot_population.pick_job() || "Assistant"
			var/mob/living/carbon/human/body = SSjob.GetJob(job) ? spawn_bot_crew_member(job) : null
			var/datum/bot_shift_member/member = new(src, job, body)
			members += member
			note(body ? "[member.label()] joined the crew" : "nobody could join as [job]")
			sleep(BOT_SHIFT_ARRIVAL_GAP)

/// The time, how many of the station's APCs are still running their equipment, and how full the SMES are.
/datum/bot_shift/proc/station_power_text()
	var/running = 0
	var/total = 0
	for(var/obj/machinery/power/apc/A as anything in GLOB.apcs_list)
		if(A.area && is_station_level(A.z))
			total++
			if(A.equipment > 1)
				running++
	var/charge = 0
	var/capacity = 0
	for(var/obj/machinery/power/smes/S in GLOB.machines)
		if(is_station_level(S.z))
			charge += S.charge
			capacity += S.capacity
	return "[bot_shift_clock(elapsed())] [running]/[total] APCs, SMES [capacity ? round(100 * charge / capacity) : 0]%, [station_air_text()], [station_crystal_text()]"

/// What's broken and not yet put back, across the station: what repairs have to keep up with.
/datum/bot_shift/proc/station_damage_text()
	var/lights = 0
	var/apcs = 0
	var/doors = 0
	var/machines = 0
	for(var/obj/machinery/M as anything in GLOB.machines)
		if(!is_station_level(M.z))
			continue
		if(istype(M, /obj/machinery/light))
			var/obj/machinery/light/L = M
			if(L.status != LIGHT_OK)
				lights++
		else if(istype(M, /obj/machinery/power/apc))
			var/obj/machinery/power/apc/A = M
			if((A.stat & BROKEN) || !A.cell)
				apcs++
		else if(istype(M, /obj/machinery/door))
			if(M.stat & BROKEN)
				doors++
		else if(M.stat & BROKEN)
			machines++
	var/cameras = 0
	for(var/obj/machinery/camera/C as anything in GLOB.cameranet.cameras)
		if(is_station_level(C.z) && !C.status)
			cameras++
	var/door_frames = 0
	for(var/obj/structure/door_assembly/D in world)
		if(is_station_level(D.z))
			door_frames++
	return "[lights] lights, [apcs] APCs, [doors] doors and [door_frames] empty door frames, [cameras] cameras, [machines] other machines, [length(GLOB.bot_wrecks)] windows out"

/// The crystal and the air around it, and how many of the emitters meant for it are firing.
/datum/bot_shift/proc/station_crystal_text()
	var/obj/machinery/power/supermatter_crystal/S = GLOB.main_supermatter_engine
	if(QDELETED(S))
		return "no crystal"
	var/datum/gas_mixture/air = S.loc.return_air()
	var/moles = air.total_moles()
	var/emitters = 0
	var/firing = 0
	var/datum/powernet/grid
	for(var/obj/machinery/power/emitter/anchored/E in GLOB.machines)
		if(E.z == S.z && get_dist(E, S) <= 22)
			emitters++
			grid = E.powernet || grid
			if(E.active && E.powered)
				firing++
	var/grid_text = grid ? " (grid [round(grid.avail / 1000)] kW, [round(grid.load / 1000)] used, [length(grid.cables)] cables)" : ""
	return "crystal [round(S.get_integrity())]% [round(S.power)] MeV [round(air.temperature)] K [round(moles)] mol [moles ? round(100 * air.moles[/datum/gas/nitrogen] / moles) : 0]% N2, [firing]/[emitters] emitters[grid_text]"

/// What the air on the station is like: a sample of its rooms, the mean pressure and how many of them nobody could breathe in.
/datum/bot_shift/proc/station_air_text()
	var/rooms = 0
	var/pressure = 0
	var/bad = 0
	var/list/bad_rooms = list()
	for(var/area/A in GLOB.sortedAreas)
		var/turf/open/floor/F = locate() in A
		if(!F || !is_station_level(F.z) || !F.air)
			continue
		rooms++
		var/kpa = F.air.return_pressure()
		pressure += kpa
		if(kpa < HAZARD_LOW_PRESSURE || !F.air.moles[/datum/gas/oxygen])
			bad++
			if(length(bad_rooms) < 8)
				bad_rooms += "[A.name] ([round(kpa)])"
	return "[rooms ? round(pressure / rooms) : 0] kPa, [bad]/[rooms] rooms bad[length(bad_rooms) ? " ([jointext(bad_rooms, ", ")])" : ""]"

/// bot-antags=traitor*2: a couple of the crew turn out to be working for somebody else.
/datum/bot_shift/proc/make_antagonists()
	var/hijack_given = FALSE
	for(var/entry in splittext("[world.params[BOT_ANTAGS_PARAMETER]]", ","))
		var/list/parts = splittext(entry, "*")
		var/count = length(parts) > 1 ? text2num(parts[2]) : 1
		if(parts[1] == "rev")
			for(var/mob/living/carbon/human/H as anything in bot_start_revolution(count))
				revolutionaries += H.real_name
				note("[H.real_name] ([H.mind.assigned_role]) is a head revolutionary")
		if(parts[1] == "changeling")
			for(var/mob/living/carbon/human/H as anything in bot_make_changelings(count))
				changelings += H.real_name
				note("[H.real_name] ([H.mind.assigned_role]) is a changeling: [jointext(H.bot_brain.objective_list(), "; ")]")
		if(parts[1] != "traitor")
			continue
		for(var/mob/living/carbon/human/H as anything in bot_make_traitors(count))
			traitors += H.mind
			if(("bot-hijack" in world.params) && !hijack_given) //bot-hijack=1: the first of them is to hijack the shuttle
				hijack_given = TRUE
				var/datum/antagonist/traitor/T = H.mind.has_antag_datum(/datum/antagonist/traitor)
				var/datum/objective/hijack/O = new
				O.owner = H.mind
				T.add_objective(O)
			note("[H.real_name] ([H.mind.assigned_role]) is a traitor: [jointext(H.bot_brain.objective_list(), "; ")]")

/// Called from world/Error() for every runtime while a shift is running. Runs inside the error
/// handler: keep it to plain list work.
/datum/bot_shift/proc/note_runtime(exception/E)
	var/site = "[E.file]:[E.line]"
	var/list/entry = runtime_sites[site]
	if(!entry)
		entry = list("count" = 0, "error" = "[E.name]", "bot_code" = !!findtext("[E.file]", "bots_ai"))
		runtime_sites[site] = entry
		if(entry["bot_code"])
			note("runtime in bot code: [E.name] at [site]")
	entry["count"]++

/// Called where the bot AI catches an exception of its own (bot_log_exception(), bot_brain/process()).
/datum/bot_shift/proc/note_bot_exception(text)
	bot_exception_count++
	if(length(bot_exceptions) < 20)
		bot_exceptions += text
	note(text)

// ---------------------------------------------------------------------------------------------
// One crew member
// ---------------------------------------------------------------------------------------------

/datum/bot_shift_member
	var/datum/bot_shift/shift
	var/job
	var/name
	var/mob/living/carbon/human/body
	var/datum/bot_brain/brain
	var/turf/last_turf
	var/tiles_walked = 0
	var/list/areas_seen = list()
	/// Last time the bot was knocked down or resting on purpose - stillness is counted from here.
	var/quiet_since = 0
	var/longest_still = 0
	var/longest_still_note
	var/still_flagged = FALSE
	var/down_seconds = 0
	var/space_seconds = 0
	/// Unconscious right now - the timeline notes each time that starts, with what the bot had to breathe.
	var/collapsed = FALSE
	var/died_at
	var/death_note
	/// Kind of goal -> list(times succeeded, times given up).
	var/list/goals = list()
	var/longest_goal = 0
	var/longest_goal_kind
	/// Telemetry tells (bot_telemetry.dm), copied when the bot dies or the shift ends.
	var/list/tells
	var/final_health

/datum/bot_shift_member/New(datum/bot_shift/shift, job, mob/living/carbon/human/body)
	src.shift = shift
	src.job = job
	src.body = body
	if(body)
		RegisterSignal(body, COMSIG_PARENT_QDELETING, PROC_REF(body_deleted))
	brain = body?.bot_brain
	name = body ? body.real_name : "(nobody)"
	if(brain)
		brain.shift_member = src
		quiet_since = world.time

/datum/bot_shift_member/proc/label()
	return "[name] ([job])"

/// The body's being deleted (gibbed, blown up, qdel()): let go of it now, not at the next once-a-second sample(), or it's still held when
/// the garbage collector looks (qdel.log's hard deletes of /mob/living/carbon/human and /datum/bot_brain on a shift with deaths).
/datum/bot_shift_member/proc/body_deleted(datum/source, force)
	SIGNAL_HANDLER
	if(brain && isnull(died_at))
		died()
	else
		wrap_up()

/datum/bot_shift_member
	/// bag_text() at wrap_up()
	var/bag_note

/// What it's carrying at the end of the shift: its hands, and what's in its bag and how full that is. Bots fill their bags over a shift
/// and then every new thing pushes another out (set_down(), bot_items.dm): this is what fills them.
/datum/bot_shift_member/proc/bag_text()
	if(QDELETED(body) || body.stat == DEAD)
		return null
	var/list/held = list()
	for(var/obj/item/I in body.held_items)
		held += "[I.name]"
	var/obj/item/storage/pack = body.get_item_by_slot(ITEM_SLOT_BACK)
	var/datum/component/storage/S = pack?.GetComponent(/datum/component/storage)
	if(!S)
		return "in hand: [length(held) ? jointext(held, ", ") : "nothing"]; no bag"
	var/list/counts = list()
	var/used = 0
	for(var/obj/item/I in pack.contents)
		counts["[I.name]"]++
		used += I.w_class
	var/list/things = list()
	for(var/name in counts)
		things += counts[name] > 1 ? "[name] x[counts[name]]" : name
	return "in hand: [length(held) ? jointext(held, ", ") : "nothing"]; bag [used]/[S.max_combined_w_class], [length(pack.contents)]/[S.max_items] things: [jointext(things, ", ")]"

/datum/bot_shift_member/proc/where()
	var/turf/T = get_turf(body) || last_turf
	return T ? "in [get_area(T)] ([T.x],[T.y],[T.z])" : "nowhere"

/// What the bot is in the middle of, for explaining why it's standing still.
/datum/bot_shift_member/proc/doing()
	if(brain.current_goal)
		. = "on [bot_telemetry_short(brain.current_goal.type)]"
		if(brain.current_strategy && brain.current_step_index && brain.current_step_index <= length(brain.current_strategy.steps))
			var/datum/bot_step/step = brain.current_strategy.steps[brain.current_step_index]
			. += ", step [bot_telemetry_short(step.type)]"
		if(brain.suspended_goal)
			. += " (a fetch for [bot_telemetry_short(brain.suspended_goal.type)])"
	else
		. = "[brain.state] with no goal"
	. += brain.pursuing_kind ? ", walking to a [brain.pursuing_kind]" : ", not walking anywhere"

/datum/bot_shift_member/proc/damage()
	return "brute [round(body.getBruteLoss())], burn [round(body.getFireLoss())], toxin [round(body.getToxLoss())], suffocation [round(body.getOxyLoss())], radiation [round(body.radiation)]"

/// What the bot has to breathe and what it's wearing, for explaining a collapse or a death.
/datum/bot_shift_member/proc/air_supply()
	var/obj/item/tank/breathing = body.internal
	. = breathing ? "breathing from [breathing] at [round(breathing.air_contents.return_pressure())] kPa" : "no internals running"
	var/list/spares = list()
	for(var/obj/item/tank/internals/spare in body.GetAllContents())
		if(spare != breathing)
			spares += "[spare] at [round(spare.air_contents.return_pressure())] kPa"
	if(length(spares))
		. += ", carrying [english_list(spares)]"
	var/list/worn = list()
	for(var/obj/item/clothing/item in list(body.wear_suit, body.head, body.wear_mask))
		worn += "[item]"
	. += length(worn) ? ", wearing [english_list(worn)]" : ", no suit, helmet or mask"
	var/turf/open/here = get_turf(body)
	if(istype(here))
		var/datum/gas_mixture/air = here.return_air()
		. += ", air here at [round(air.return_pressure())] kPa"

/// Once a second.
/datum/bot_shift_member/proc/sample()
	if(!brain) //never joined, or dead and wrapped up
		return
	if(QDELETED(body) || body.stat == DEAD)
		died()
		return
	var/turf/T = get_turf(body)
	if(T && T != last_turf)
		if(last_turf && T.z == last_turf.z)
			tiles_walked += get_dist(T, last_turf)
		last_turf = T
		areas_seen["[get_area(T)]"] = TRUE
	if(isspaceturf(T))
		space_seconds++
	if(body.stat != CONSCIOUS)
		if(!collapsed)
			collapsed = TRUE
			shift.note("[label()] collapsed [where()] - [damage()]; [air_supply()]; was [doing()]")
	else
		collapsed = FALSE
	if(body.stat != CONSCIOUS || body.incapacitated())
		down_seconds++
		quiet_since = world.time
		return
	if((body.buckled && world.time < brain.hangout_until) || brain.holding_duty)
		quiet_since = world.time //sitting down for a while is a choice, not a freeze - so is waiting for the shuttle (bot_duties.dm)
		return
	if(!body.has_gravity() && isturf(body.loc) && !body.Process_Spacemove(0))
		quiet_since = world.time //floating in a room with no gravity and nothing to push off: nothing a bot can do but say so (bot_hazards.dm float_without_a_hold())
		return
	var/still = world.time - max(brain.telemetry_last_activity, quiet_since)
	if(still >= BOT_SHIFT_IDLE_WARN && (body.bot_life_sentence || brain.is_in_active_cell(body)))
		quiet_since = world.time //doing its time: that's a choice too, if not its own
		return
	if(still > longest_still)
		longest_still = still
		longest_still_note = "[where()], [doing()]"
	if(still < BOT_SHIFT_IDLE_WARN)
		still_flagged = FALSE
	else if(!still_flagged)
		still_flagged = TRUE
		shift.note("[label()] has stood still for [bot_shift_duration(still)] [where()], [doing()]")

/datum/bot_shift_member/proc/died()
	died_at = shift.elapsed()
	if(QDELETED(body))
		death_note = "body destroyed, last seen [where()]"
	else
		death_note = "[where()] - [damage()]; [air_supply()]; was [doing()]"
	shift.note("[label()] died [death_note]")
	wrap_up()

/// Takes what the report needs and lets go of the mob, so a destroyed body isn't kept from being deleted.
/datum/bot_shift_member/proc/wrap_up()
	if(body)
		UnregisterSignal(body, COMSIG_PARENT_QDELETING)
	if(!brain)
		body = null //a crew member with no bot brain was kept all shift
		return
	tells = brain.telemetry_flags ? brain.telemetry_flags.Copy() : list()
	if(!QDELETED(body))
		final_health = round(body.health)
	bag_note = bag_text() //before the body's let go of, just below
	for(var/tally in brain.vars) // the brain's counters, for the counted checks once it's gone (a miner's ore, dead or not)
		var/value = brain.vars[tally]
		if(isnum(value) && value)
			LAZYSET(last_tallies, tally, value)
	var/datum/bot_goal/open = brain.current_goal
	if(open?.shift_started_at && isnull(died_at))
		note_goal_time(open, world.time - open.shift_started_at)
	brain.shift_member = null
	brain = null
	body = null

/datum/bot_shift_member/proc/note_goal_time(datum/bot_goal/goal, took)
	if(took > longest_goal)
		longest_goal = took
		longest_goal_kind = bot_telemetry_short(goal.type)

/datum/bot_shift_member/proc/goal_ended(datum/bot_goal/goal, success)
	if(!goal)
		return
	var/kind = bot_telemetry_short(goal.type)
	var/list/tally = goals[kind]
	if(!tally)
		goals[kind] = tally = list(0, 0)
	tally[success ? 1 : 2]++
	if(goal.shift_started_at)
		note_goal_time(goal, world.time - goal.shift_started_at)

/// What a watching player would have reported as broken.
/datum/bot_shift_member/proc/problems()
	. = list()
	if(isnull(tells))
		. += "couldn't join the round as [job]"
		return
	if(!isnull(died_at))
		. += "died at [bot_shift_clock(died_at)] [death_note]"
	if(longest_still >= BOT_SHIFT_STUCK)
		. += "froze for [bot_shift_duration(longest_still)] [longest_still_note]"
	// The same tells that fail a Bot Gym run - a list var has no initial(), so ask a scenario for them
	var/static/list/forbidden_tells
	if(!forbidden_tells)
		var/datum/bot_scenario/defaults = new
		forbidden_tells = defaults.forbidden_tells
	var/list/robotic = list()
	for(var/tell in forbidden_tells)
		if(tells[tell])
			robotic += "[tell] x[tells[tell]]"
	if(length(robotic))
		. += "looked robotic: [jointext(robotic, ", ")]"

/// Things worth a look that aren't certainly wrong.
/datum/bot_shift_member/proc/warnings()
	. = list()
	if(isnull(tells))
		return
	if(longest_still >= BOT_SHIFT_IDLE_WARN && longest_still < BOT_SHIFT_STUCK)
		. += "stood still for [bot_shift_duration(longest_still)] [longest_still_note]"
	for(var/kind in goals)
		var/list/tally = goals[kind]
		if(!tally[1] && tally[2] >= BOT_SHIFT_FUTILE_GOAL)
			. += "gave up on [kind] [tally[2]] times and never managed it"
	if(longest_goal >= BOT_SHIFT_SLOW_GOAL)
		. += "spent [bot_shift_duration(longest_goal)] on one [longest_goal_kind]"
	if(down_seconds >= 60)
		. += "was knocked out or restrained for [bot_shift_duration(down_seconds * 10)]"
	if(isnull(died_at) && tiles_walked < 20)
		. += "barely moved ([tiles_walked] tiles all shift)"

/datum/bot_shift_member/proc/goal_text()
	var/list/parts = list()
	for(var/kind in goals)
		var/list/tally = goals[kind]
		parts += "[kind] [tally[1]]/[tally[1] + tally[2]]"
	return length(parts) ? jointext(parts, ", ") : "none"

/datum/bot_shift_member/proc/goal_totals()
	. = list(0, 0)
	for(var/kind in goals)
		var/list/tally = goals[kind]
		.[1] += tally[1]
		.[2] += tally[2]

// Goal bookkeeping. A goal can succeed or be given up inside assign_goal() itself, so the start is
// stamped on the way in rather than after.
/datum/bot_brain/assign_goal(datum/bot_goal/goal)
	if(shift_member && goal)
		goal.shift_started_at = world.time
	return ..()

/datum/bot_brain/goal_succeeded()
	shift_member?.goal_ended(current_goal, TRUE)
	return ..()

/datum/bot_brain/give_up_goal()
	shift_member?.goal_ended(current_goal, FALSE)
	return ..()

// ---------------------------------------------------------------------------------------------
// Department work
// ---------------------------------------------------------------------------------------------

/// A piece of work a department should have got done by some point in the shift.
/datum/bot_shift_check
	var/name
	/// The jobs that do this work. The check only runs when the crew has one of them.
	var/list/jobs
	/// How far into the shift it should be done by.
	var/deadline = 20 MINUTES
	var/datum/bot_shift/shift
	/// Shift time it was first seen done.
	var/done_at
	/// What this work is done on, if not every map has one. MiniStation has no kitchen, for one.
	var/needs_on_map

/datum/bot_shift_check/New(datum/bot_shift/shift)
	src.shift = shift

/// The brain of a living crew member whose job this is - the finders this leans on live on the brain.
/datum/bot_shift_check/proc/worker()
	if(needs_on_map && !length(bot_instances_of(needs_on_map)))
		return null
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.brain && (member.job in jobs))
			return member.brain
	return null

/// Called once the crew has joined, to take any "before" measurements.
/datum/bot_shift_check/proc/begin()
	return

/datum/bot_shift_check/proc/done()
	return FALSE

/// Where things stand, for the report.
/datum/bot_shift_check/proc/progress()
	return ""

/datum/bot_shift_check/proc/poll()
	if(isnull(done_at) && done())
		done_at = shift.elapsed()
		shift.note("[name]: done")

/// PASS, LATE (done, but after the deadline), FAIL, or SKIP (the shift ended before the deadline).
/datum/bot_shift_check/proc/outcome()
	if(!isnull(done_at))
		return done_at <= deadline ? "PASS" : "LATE"
	return shift.length >= deadline ? "FAIL" : "SKIP"

/datum/bot_shift_check/proc/report()
	var/limit = "limit [bot_shift_clock(deadline)]"
	if(!isnull(done_at))
		return "done at [bot_shift_clock(done_at)] ([limit])"
	var/state = progress()
	if(shift.length < deadline)
		return "not done; not judged, the shift is shorter than its [bot_shift_clock(deadline)] limit[state ? " - [state]" : ""]"
	return "not done ([limit])[state ? " - [state]" : ""]"

/datum/bot_shift_check/proc/station_pa_console()
	for(var/obj/machinery/particle_accelerator/control_box/console in GLOB.machines)
		if(is_station_level(console.z))
			return console
	return null

/datum/bot_shift_check/proc/tesla_ball()
	for(var/obj/singularity/energy_ball/ball in GLOB.singularities)
		return ball
	return null

// --- Engineering ---

/datum/bot_shift_check/engineer_kit
	name = "engineering: insulated gloves on"
	jobs = list("Station Engineer", "Chief Engineer")
	deadline = 5 MINUTES

/datum/bot_shift_check/engineer_kit/proc/unkitted()
	. = list()
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(!member.brain || !(member.job in jobs))
			continue
		var/list/wanted = member.brain.engineer_gear_wanted()
		for(var/item_type in wanted)
			if(!member.brain.is_wearing(item_type, wanted[item_type]))
				var/obj/item/missing = item_type
				. += "[member.name] has no [initial(missing.name)]"

/datum/bot_shift_check/engineer_kit/done()
	return !length(unkitted())

/datum/bot_shift_check/engineer_kit/progress()
	return jointext(unkitted(), "; ")

/datum/bot_shift_check/pa_assembled
	name = "engineering: particle accelerator assembled"
	jobs = list("Station Engineer", "Chief Engineer")
	deadline = 15 MINUTES

/// Nothing to judge on a map whose engine is a supermatter.
/datum/bot_shift_check/pa_assembled/worker()
	return station_pa_console() ? ..() : null

/// list(parts assembled, parts in all), the console included.
/datum/bot_shift_check/pa_assembled/proc/tally()
	var/obj/machinery/particle_accelerator/control_box/console = station_pa_console()
	if(!console)
		return list(0, 0)
	. = list(console.construction_state >= 3, 1) //3 is PA_CONSTRUCTION_COMPLETE, #undef'd in its own file
	for(var/obj/structure/particle_accelerator/part in range(4, console))
		.[2]++
		if(part.construction_state >= 3)
			.[1]++

/datum/bot_shift_check/pa_assembled/done()
	var/list/parts = tally()
	return parts[2] && parts[1] == parts[2]

/datum/bot_shift_check/pa_assembled/progress()
	var/list/parts = tally()
	return parts[2] ? "[parts[1]] of [parts[2]] parts assembled" : "no particle accelerator on the station"

/datum/bot_shift_check/tesla_running
	name = "engineering: tesla engine running"
	jobs = list("Station Engineer", "Chief Engineer")
	deadline = 25 MINUTES

/datum/bot_shift_check/tesla_running/worker()
	return station_pa_console() ? ..() : null

/datum/bot_shift_check/tesla_running/done()
	var/obj/machinery/particle_accelerator/control_box/console = station_pa_console()
	return console?.active && tesla_ball()

/datum/bot_shift_check/tesla_running/progress()
	var/obj/machinery/particle_accelerator/control_box/console = station_pa_console()
	if(!console)
		return "no particle accelerator on the station"
	if(console.active)
		return "particle accelerator is on, no tesla ball yet"
	var/datum/bot_brain/engineer = worker()
	if(!engineer)
		return "particle accelerator is off and no engineer is left"
	var/list/waiting = list()
	if(engineer.find_incomplete_pa_target())
		waiting += "particle accelerator assembly"
	if(engineer.find_singularity_generator_to_remove())
		waiting += "the stray singularity generator"
	if(engineer.find_incomplete_tesla_emitter())
		waiting += "emitters"
	if(engineer.find_unanchored_tesla_coil())
		waiting += "tesla coils"
	if(engineer.find_unanchored_grounding_rod())
		waiting += "grounding rods"
	if(engineer.find_incomplete_field_generator())
		waiting += "field generators"
	return "particle accelerator is off; still to do: [length(waiting) ? jointext(waiting, ", ") : "only switching it on"]"

/// Not a deadline but a state the shift must end in: whatever the engineers started is still in its cage.
/datum/bot_shift_check/tesla_contained
	name = "engineering: tesla still contained"
	jobs = list("Station Engineer", "Chief Engineer")
	deadline = 0
	/// Where the tesla generator stood, which is where the ball belongs.
	var/turf/cage_centre
	var/escaped_at
	var/next_status = 0
	/// Coils and rods not wrenched down when the accelerator first came on, or null until it has.
	var/loose_at_start

/datum/bot_shift_check/tesla_contained/proc/loose_parts()
	. = 0
	for(var/obj/machinery/power/P in GLOB.machines)
		if((istype(P, /obj/machinery/power/tesla_coil) || istype(P, /obj/machinery/power/grounding_rod)) && !P.anchored && P.z == cage_centre.z && get_dist(P, cage_centre) <= 12)
			.++

/datum/bot_shift_check/tesla_contained/begin()
	for(var/obj/machinery/the_singularitygen/tesla/generator in GLOB.machines)
		if(is_station_level(generator.z))
			cage_centre = get_turf(generator)
			return

/// What the containment is running on, in one line: a field generator holds only what the emitters shoot into it,
/// and the emitters fire only while there's power on their grid - which, before the engine is running, there may not be.
/datum/bot_shift_check/tesla_contained/proc/engine_status()
	var/ring = 0
	var/online = 0
	var/generators = 0
	for(var/obj/machinery/field/generator/F in GLOB.machines)
		if(!F.anchored || F.z != cage_centre.z || get_dist(F, cage_centre) > 12)
			continue
		generators++
		ring += F.power
		if(F.active == 2) //FG_ONLINE
			online++
	var/emitters = 0
	var/firing = 0
	var/datum/powernet/grid
	for(var/obj/machinery/power/emitter/E in GLOB.machines)
		if(E.z != cage_centre.z || get_dist(E, cage_centre) > 12)
			continue
		emitters++
		if(E.active && E.powered)
			firing++
		grid = grid || E.powernet
	var/obj/machinery/particle_accelerator/control_box/console = station_pa_console()
	// The SMES units feeding that grid: how full, and what they're set to let out.
	var/units = 0
	var/stored = 0
	var/room = 0
	var/letting_out = 0
	for(var/obj/machinery/power/smes/S in grid?.nodes)
		units++
		stored += S.charge
		room += S.capacity
		if(S.output_attempt)
			letting_out += S.output_level
	return "field generators [online]/[generators] online holding [round(ring)] of [generators * 250]; emitters [firing]/[emitters] firing; [grid ? "[round(grid.avail)] W on their grid against a load of [round(grid.load)] W" : "no grid under them"]; [units] SMES [room ? round(stored * 100 / room) : 0]% full set to [round(letting_out)] W out; accelerator [console?.active ? "on" : "off"], [tesla_ball() ? "ball formed" : "no ball yet"]"

/datum/bot_shift_check/tesla_contained/poll()
	if(!cage_centre)
		return
	// Every half minute for the first ten: the run-up to the ball forming is where containment is won or lost.
	if(shift.elapsed() >= next_status && shift.elapsed() <= 10 MINUTES)
		next_status = shift.elapsed() + 30 SECONDS
		shift.note("engine: [engine_status()]")
	var/obj/machinery/particle_accelerator/control_box/accelerator = station_pa_console()
	if(isnull(loose_at_start) && accelerator?.active)
		loose_at_start = loose_parts()
		shift.note("engineering: the accelerator came on with [loose_at_start] coils and rods loose")
	if(escaped_at)
		return
	var/obj/singularity/energy_ball/ball = tesla_ball()
	if(ball && (ball.z != cage_centre.z || get_dist(ball, cage_centre) > 10))
		escaped_at = shift.elapsed()
		shift.note("[name]: the tesla ball is loose [get_area(ball)] ([ball.x],[ball.y],[ball.z])")
		shift.note("engine: [engine_status()]")

/datum/bot_shift_check/tesla_contained/outcome()
	if(escaped_at)
		return "FAIL"
	return tesla_ball() ? "PASS" : "SKIP"

/datum/bot_shift_check/tesla_contained/report()
	if(escaped_at)
		return "the tesla ball got loose at [bot_shift_clock(escaped_at)]"
	var/started = isnull(loose_at_start) ? "" : ", [loose_at_start] coils and rods loose when the accelerator came on"
	return (tesla_ball() ? "the ball stayed in its cage" : "not judged, no tesla ball was made") + started

/datum/bot_shift_check/solars_tracking
	name = "engineering: solar arrays tracking the sun"
	jobs = list("Station Engineer", "Chief Engineer")
	deadline = 20 MINUTES

/// Consoles on auto, and consoles that could be: only the ones with an array on their wiring count (on Hippie
/// Station none has - see bot_solar_console_is_wired(), goals/solars.dm).
/datum/bot_shift_check/solars_tracking/proc/tally()
	. = list(0, 0)
	for(var/obj/machinery/power/solar_control/C in GLOB.machines)
		if(!is_station_level(C.z) || !bot_solar_console_is_wired(C))
			continue
		.[2]++
		if(C.track == SOLAR_TRACK_AUTO)
			.[1]++

/datum/bot_shift_check/solars_tracking/done()
	var/list/arrays = tally()
	return arrays[1] >= min(2, arrays[2]) //nothing wired to anything: nothing to do, and that's done

/datum/bot_shift_check/solars_tracking/progress()
	var/list/arrays = tally()
	return arrays[2] ? "[arrays[1]] of [arrays[2]] wired consoles on auto" : "no console on this map has an array on its wiring"

/datum/bot_shift_check/solars_tracking/report()
	. = ..()
	var/list/arrays = tally()
	. += arrays[2] ? " - [arrays[1]] of [arrays[2]] by the end" : " - no console on this map has an array on its wiring: nothing for them to set"

// --- Atmospherics ---

/datum/bot_shift_check/air_loop
	name = "atmospherics: air loop set"
	jobs = list("Atmospheric Technician")
	deadline = 10 MINUTES

/// The pumps in the Atmospherics room that aren't how setup_atmospherics.dm wants them.
/datum/bot_shift_check/air_loop/proc/wrong_pumps()
	. = list()
	var/datum/bot_brain/tech = worker()
	if(!tech)
		return
	for(var/obj/machinery/atmospherics/components/binary/pump/pump in GLOB.machines)
		if(is_station_level(pump.z) && istype(get_area(pump), /area/engine/atmos) && tech.atmos_pump_needs_action(pump))
			. += pump.name

/datum/bot_shift_check/air_loop/done()
	return worker() && !length(wrong_pumps())

/datum/bot_shift_check/air_loop/progress()
	return worker() ? "still wrong: [english_list(wrong_pumps())]" : "no atmospheric technician is left"

// --- Botany ---

/datum/bot_shift_check/bay_planted
	needs_on_map = /obj/machinery/hydroponics
	name = "botany: hydroponics bay planted"
	jobs = list("Botanist")
	deadline = 10 MINUTES

/// list(trays with a living plant, trays in all) for the hydroponics bay.
/datum/bot_shift_check/bay_planted/proc/tally()
	. = list(0, 0)
	var/datum/bot_brain/botanist = worker()
	if(!botanist)
		return
	for(var/obj/machinery/hydroponics/tray in GLOB.machines)
		// the bay's trays wherever the botanist is: is_workplace_tray() wants the botanist's z, and the report is written with the crew
		// gone on the shuttle, so it said "0 of 0 trays" for a bay of 15 (Bot Shift night9, 2026-12-05)
		if(!is_station_level(tray.z) || !botanist.is_workplace_tray(tray, TRUE))
			continue
		.[2]++
		if(tray.myseed && !tray.dead)
			.[1]++

/datum/bot_shift_check/bay_planted/done()
	var/list/trays = tally()
	return trays[2] && trays[1] >= trays[2] * 0.8

/datum/bot_shift_check/bay_planted/progress()
	var/list/trays = tally()
	return "[trays[1]] of [trays[2]] trays growing something"

/datum/bot_shift_check/produce_stocked
	needs_on_map = /obj/machinery/hydroponics
	name = "botany: harvest stocked in the fridge"
	jobs = list("Botanist")
	deadline = 25 MINUTES
	var/stocked_at_start = 0

/datum/bot_shift_check/produce_stocked/proc/stocked()
	. = 0
	for(var/obj/machinery/smartfridge/fridge in GLOB.machines)
		if(fridge.type != /obj/machinery/smartfridge || !is_station_level(fridge.z))
			continue
		for(var/obj/item/reagent_containers/food/snacks/grown/produce in fridge)
			.++

/datum/bot_shift_check/produce_stocked/begin()
	stocked_at_start = stocked()

/datum/bot_shift_check/produce_stocked/done()
	return stocked() > stocked_at_start

/datum/bot_shift_check/produce_stocked/progress()
	return "nothing new in the produce fridges"

// --- Medical ---

/// A drill rather than something that happens by itself: with nobody hurt, medical has nothing to
/// do all shift. One crew member picks up an injury a few minutes in and has to end up patched -
/// by a doctor coming over, or by seeing to it themselves.
/datum/bot_shift_check/casualty
	name = "medical: hurt crew member patched up (drill)"
	jobs = list("Medical Doctor", "Chief Medical Officer")
	deadline = 15 MINUTES
	var/hurt_at = 5 MINUTES
	var/datum/bot_shift_member/patient
	var/patient_lost

/datum/bot_shift_check/casualty/proc/pick_patient()
	var/list/candidates = list()
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(!member.brain || member.body.stat != CONSCIOUS || (member.job in jobs))
			continue
		if(member.job == "Assistant")
			return member
		candidates += member
	return length(candidates) ? pick(candidates) : null

/datum/bot_shift_check/casualty/poll()
	if(!patient && !patient_lost && shift.elapsed() >= hurt_at)
		patient = pick_patient()
		if(!patient)
			patient_lost = "nobody was around to be the patient"
			return
		patient.body.apply_damage(30, BRUTE, BODY_ZONE_CHEST)
		patient.body.apply_damage(20, BURN, BODY_ZONE_L_ARM)
		shift.note("[name]: [patient.label()] takes 30 brute and 20 burn [patient.where()]")
	if(patient && !patient.brain && isnull(done_at) && !patient_lost)
		patient_lost = "[patient.name] died before being treated"
	..()

/datum/bot_shift_check/casualty/done()
	var/mob/living/carbon/human/body = patient?.body
	return body && body.getBruteLoss() <= 10 && body.getFireLoss() <= 10

/datum/bot_shift_check/casualty/outcome()
	if(isnull(done_at) && patient_lost)
		return patient ? "FAIL" : "SKIP"
	return ..()

/datum/bot_shift_check/casualty/progress()
	if(patient_lost)
		return patient_lost
	var/mob/living/carbon/human/body = patient?.body
	return body ? "[patient.name] still has [round(body.getBruteLoss())] brute and [round(body.getFireLoss())] burn" : "nobody has been hurt yet"

// --- Service ---

/datum/bot_shift_check/floors_mopped
	name = "janitor: floors mopped"
	jobs = list("Janitor")
	deadline = 12 MINUTES

/datum/bot_shift_check/floors_mopped/proc/tally()
	. = list(0, 0)
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			.[1] += member.tally_of("tiles_mopped")
			.[2] += member.tally_of("lights_replaced")

/datum/bot_shift_check/floors_mopped/done()
	var/list/work = tally()
	return work[1] >= 15

/datum/bot_shift_check/floors_mopped/progress()
	var/list/work = tally()
	return "[work[1]] tile\s mopped, [work[2]] light\s replaced"

/datum/bot_shift_check/floors_mopped/report()
	. = ..()
	if(!isnull(done_at))
		var/list/work = tally()
		. += " - [work[1]] tile\s mopped and [work[2]] light\s replaced by the end"

/datum/bot_shift_check/kitchen_serving
	needs_on_map = /obj/machinery/microwave
	name = "kitchen: food out on the counter"
	jobs = list("Cook")
	deadline = 12 MINUTES

/datum/bot_shift_check/kitchen_serving/proc/served()
	. = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			. += member.tally_of("dishes_served")

/datum/bot_shift_check/kitchen_serving/done()
	return served() >= 3

/datum/bot_shift_check/kitchen_serving/progress()
	return "[served()] dishes put out"

/datum/bot_shift_check/kitchen_serving/report()
	. = ..()
	if(!isnull(done_at))
		var/eaten = 0
		for(var/datum/bot_shift_member/member as anything in shift.members)
			eaten += member.tally_of("meals_eaten")
		. += " - [served()] dishes put out by the end, and the crew ate [eaten] meal\s between them"

/datum/bot_shift_check/bar_serving
	needs_on_map = /obj/machinery/chem_dispenser/drinks
	name = "bar: drinks out on the bar"
	jobs = list("Bartender")
	deadline = 12 MINUTES

/datum/bot_shift_check/bar_serving/proc/served()
	. = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			. += member.tally_of("drinks_served")

/datum/bot_shift_check/bar_serving/done()
	return served() >= 2

/datum/bot_shift_check/bar_serving/progress()
	return "[served()] drink\s poured"

/datum/bot_shift_check/bar_serving/report()
	. = ..()
	if(!isnull(done_at))
		var/drunk = 0
		for(var/datum/bot_shift_member/member as anything in shift.members)
			drunk += member.tally_of("drinks_drunk")
		. += " - [served()] poured by the end, and the crew had [drunk] drink\s between them (machines included)"

/// A drill: a customer nobody is driving turns up at the bar a few minutes in and asks for a drink by name. The
/// bartender has to mix that one and say it's ready.
/// The customer goes a little after the drink is out, or when they're tired of waiting: nobody drove it, and kept the shift
/// through it was shoved about by everybody walking past, into the bar's back door and along the one-wide way behind the bar.
/// The bartender waited on it there 30 times, 84 s in all (batch atl_final run6, MetaStation, Charlie Vasquez), and others gave
/// their walks up on it (runs 11 and 12).
/datum/bot_shift_check/drink_order
	needs_on_map = /obj/machinery/chem_dispenser/drinks
	name = "bar: a customer's order mixed (drill)"
	jobs = list("Bartender")
	deadline = 12 MINUTES
	var/asks_at = 4 MINUTES
	var/asked = FALSE
	/// Orders filled when the customer asked: theirs is one after. Any order counted, the drill was done at 2:55, 3:00 and 3:40
	/// in three shifts of atl_final, before the customer had asked.
	var/filled_before = 0
	/// The customer, weakly: one blown up and still held here was a hard delete.
	var/datum/weakref/customer_ref
	/// When the customer goes.
	var/leaves_at

/datum/bot_shift_check/drink_order/proc/served()
	. = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			. += member.tally_of("orders_filled")

/datum/bot_shift_check/drink_order/poll()
	if(!asked && shift.elapsed() >= asks_at)
		var/datum/bot_brain/barkeep = worker()
		var/obj/structure/table/counter = barkeep?.find_bar_counter()
		// Once the bartender is at the bar to hear it: nobody orders from an empty bar.
		if(counter && get_dist(barkeep.owner, counter) <= 5)
			asked = TRUE
			// Stood on the customers' side of the bar, facing it.
			var/turf/spot
			for(var/turf/open/T in orange(2, counter))
				if(!T.density && !is_blocked_turf(T, TRUE) && (barkeep.owner in view(6, T)))
					spot = T
					break
			spot = spot || get_step(counter, SOUTH)
			var/mob/living/carbon/human/customer = new(spot) // not kept: one blown up was a hard delete
			customer.real_name = "Dana Customer"
			customer.name = customer.real_name
			customer.equipOutfit(/datum/outfit/job/assistant)
			customer.face_atom(counter)
			customer.say("Bartender, can I get a martini please?")
			shift.note("[name]: Dana Customer asks for a martini at [get_area_name(spot, TRUE)]")
			filled_before = served()
			customer_ref = WEAKREF(customer)
			leaves_at = world.time + 6 MINUTES //as long as the bartender keeps an order (next_bar_order(), goals/orders.dm)
	..()
	customer_leaves()

/// Half a minute after the drink is out, or when the order's gone stale, the customer goes. A dead one stays where it lies.
/datum/bot_shift_check/drink_order/proc/customer_leaves()
	var/mob/living/carbon/human/customer = customer_ref?.resolve()
	if(!customer || QDELETED(customer))
		customer_ref = null
		return
	if(!isnull(done_at))
		leaves_at = min(leaves_at, world.time + 30 SECONDS)
	if(world.time < leaves_at)
		return
	customer_ref = null
	if(customer.stat == DEAD)
		return
	var/served = !isnull(done_at)
	customer.say(served ? "Cheers!" : "Forget it.")
	shift.note("[name]: Dana Customer [served ? "has the drink" : "gives up waiting"] and goes")
	qdel(customer)

/datum/bot_shift_check/drink_order/done()
	return asked && served() > filled_before

/datum/bot_shift_check/drink_order/progress()
	return asked ? "asked for a martini; [served()] order\s filled" : "nobody has asked yet"

// --- Supply ---

/// A drill: somebody asks cargo over the radio for a crate of glass. It has to get ordered.
/datum/bot_shift_check/supply_request
	name = "cargo: a crate somebody asked for ordered (drill)"
	jobs = list("Cargo Technician", "Quartermaster")
	deadline = 14 MINUTES
	var/asks_at = 5 MINUTES
	var/asked = FALSE

/datum/bot_shift_check/supply_request/proc/ordered()
	. = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			. += member.tally_of("requests_ordered")

/datum/bot_shift_check/supply_request/poll()
	if(!asked && shift.elapsed() >= asks_at)
		var/datum/bot_brain/clerk = worker()
		if(clerk && !QDELETED(clerk.owner))
			asked = TRUE
			// Somebody out in the hallway with a headset on: not in the Quartermaster's office or the Cargo Office, where a stand-in that can't
			// answer was warned, and sentenced for trespass 13 times in gen1116e, gen1116f and play1114b.
			// Not in a corridor one tile wide either. It never moves, and in run1 of n1213a it stood in a maintenance tunnel for the rest of
			// the shift, with an officer stuck behind it towing a prisoner.
			var/turf/spot = get_turf(clerk.owner)
			var/best = -1
			for(var/turf/open/T in orange(3, clerk.owner))
				if(T.density || is_blocked_turf(T, TRUE))
					continue
				var/open_sides = 0
				for(var/d in GLOB.cardinals)
					var/turf/N = get_step(T, d)
					if(isopenturf(N) && !is_blocked_turf(N, TRUE))
						open_sides++
				var/score = (open_sides >= 3 ? 2 : 0) + (bot_department_of(get_area(T)) ? 0 : 1)
				if(score > best)
					best = score
					spot = T
			var/mob/living/carbon/human/asker = new(spot) // not kept: one blown up was a hard delete
			asker.real_name = "Glenn Asker"
			asker.name = asker.real_name
			asker.equipOutfit(/datum/outfit/job/assistant)
			asker.say(";Cargo, can we get some glass please?")
			shift.note("[name]: Glenn Asker asks cargo for glass over the radio")
	..()

/datum/bot_shift_check/supply_request/done()
	return ordered() >= 1

/datum/bot_shift_check/supply_request/progress()
	return asked ? "asked for glass; [ordered()] request\s ordered" : "nobody has asked yet"


/datum/bot_shift_check/cargo_delivery
	name = "cargo: an order brought in and unloaded"
	jobs = list("Cargo Technician", "Quartermaster")
	deadline = 12 MINUTES

/datum/bot_shift_check/cargo_delivery/proc/tally()
	. = list(0, 0)
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			.[1] += member.tally_of("orders_placed")
			.[2] += member.tally_of("crates_unloaded")

/datum/bot_shift_check/cargo_delivery/done()
	var/list/work = tally()
	return work[2] >= 1

/datum/bot_shift_check/cargo_delivery/progress()
	var/list/work = tally()
	return "[work[1]] order\s placed, [work[2]] crate\s unloaded; the shuttle is [SSshuttle.supply?.getDockedId() || "in transit"]"

/datum/bot_shift_check/cargo_delivery/report()
	. = ..()
	if(!isnull(done_at))
		var/list/work = tally()
		. += " - [work[1]] order\s and [work[2]] crate\s by the end"

// --- Science ---

/datum/bot_shift_check/research_done
	name = "science: research unlocked"
	jobs = list("Scientist", "Research Director")
	deadline = 10 MINUTES

/datum/bot_shift_check/research_done/proc/unlocked()
	. = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			. += member.tally_of("nodes_researched")

/datum/bot_shift_check/research_done/done()
	return unlocked() >= 3

/datum/bot_shift_check/research_done/progress()
	return "[unlocked()] node\s researched"

/datum/bot_shift_check/research_done/report()
	. = ..()
	if(!isnull(done_at))
		. += " - [unlocked()] node\s by the end"

/// Work the bots keep their own count of: done once `counter`, added up over the crew doing it, reaches `needed`.
/datum/bot_shift_check/counted
	var/counter
	var/needed = 1

/// What each member's brain had counted when last read, so a member who died (the brain goes with the body) still counts
/datum/bot_shift_member/var/list/last_tallies

/// One of the brain's counters, or what it had counted when the brain went. A janitor that mopped and then died was down as
/// "0 tiles mopped" (Bot Shift night4 run1).
/datum/bot_shift_member/proc/tally_of(tally)
	return brain ? brain.vars[tally] : LAZYACCESS(last_tallies, tally)

/datum/bot_shift_check/counted/proc/count(tally = counter)
	. = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(!(member.job in jobs))
			continue
		if(member.brain)
			LAZYSET(member.last_tallies, tally, member.brain.vars[tally])
		. += LAZYACCESS(member.last_tallies, tally)

/datum/bot_shift_check/counted/done()
	return count() >= needed

/datum/bot_shift_check/counted/report()
	. = ..()
	if(!isnull(done_at))
		. += " - [progress()]"

/datum/bot_shift_check/counted/mining
	name = "mining: ore in the machine"
	jobs = list("Shaft Miner")
	counter = "ores_delivered"
	needed = 40

/datum/bot_shift_check/counted/mining/progress()
	return "[count()] ore delivered of [count("ores_mined")] dug, [count("ore_trips")] trip\s down"

/datum/bot_shift_check/counted/upgrades
	name = "science: machines upgraded"
	jobs = list("Scientist", "Research Director")
	counter = "machines_upgraded"

/datum/bot_shift_check/counted/upgrades/progress()
	return "[count()] upgrade\s, [count("designs_printed")] part\s printed"

/datum/bot_shift_check/counted/nanites
	name = "science: nanites in the crew"
	jobs = list("Scientist", "Research Director")
	counter = "nanites_injected"
	needs_on_map = /obj/machinery/nanite_chamber

/// The chamber takes two: somebody at the console, and a volunteer. One scientist on a crew is nothing to judge.
/datum/bot_shift_check/counted/nanites/outcome()
	var/scientists = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			scientists++
	return scientists < 2 ? "SKIP" : ..()

/datum/bot_shift_check/counted/nanites/progress()
	return "[count()] injected, [count("nanite_programs_uploaded")] program\s on the cloud, [round(SSresearch.science_tech.research_points[TECHWEB_POINT_TYPE_NANITES])] nanite points banked"

/datum/bot_shift_check/counted/toxins
	name = "science: a tank bomb launched"
	jobs = list("Scientist", "Research Director")
	counter = "bombs_launched"
	needs_on_map = /obj/machinery/mass_driver
	deadline = 40 MINUTES

/// Skipped where there's no burn chamber a bot can work (goals/toxins.dm find_lab())
/datum/bot_shift_check/counted/toxins/outcome()
	return (!GLOB.bot_toxins || GLOB.bot_toxins.injector) ? ..() : "SKIP"

/datum/bot_shift_check/counted/toxins/progress()
	return "[count()] launched, [SSresearch.science_tech.largest_bomb_value] points from the doppler"

/datum/bot_shift_check/counted/library
	name = "library: a book read"
	jobs = list("Curator")
	counter = "books_read"
	needs_on_map = /obj/structure/bookcase

/datum/bot_shift_check/counted/library/progress()
	return "[count()] read"

/// Nothing to judge in a library of empty shelves: the random bookcases take their books from the database (create_random_books()), and a
/// round with none stocks nothing
/datum/bot_shift_check/counted/library/outcome()
	return (count() || bot_library_has_books()) ? ..() : "SKIP"

/datum/bot_shift_check/counted/revolution
	name = "revolution: somebody flashed over"
	counter = "recruited"
	deadline = 40 MINUTES

/datum/bot_shift_check/counted/revolution/New()
	. = ..()
	jobs = get_all_jobs()

/datum/bot_shift_check/counted/revolution/outcome()
	return length(shift.revolutionaries) ? ..() : "SKIP"

/datum/bot_shift_check/counted/revolution/progress()
	var/heads = 0
	for(var/datum/mind/M as anything in SSjob.get_all_heads())
		if(M.current && M.current.stat != DEAD)
			heads++
	return "[count()] brought over, [heads] heads of staff left standing"

/datum/bot_shift_check/counted/changelings
	name = "changelings: somebody absorbed"
	counter = "absorbed"
	deadline = 45 MINUTES

/datum/bot_shift_check/counted/changelings/New()
	. = ..()
	jobs = get_all_jobs()

/datum/bot_shift_check/counted/changelings/outcome()
	return length(shift.changelings) ? ..() : "SKIP"

/datum/bot_shift_check/counted/changelings/progress()
	return "[count()] absorbed by [length(shift.changelings)]"

/datum/bot_shift_check/counted/slimes
	name = "science: slimes tended"
	jobs = list("Scientist", "Research Director")
	counter = "monkeys_fed"
	needs_on_map = /obj/machinery/computer/camera_advanced/xenobio

/datum/bot_shift_check/counted/slimes/progress()
	return "[count()] fed, [count("slimes_processed")] processed, [count("extracts_stored")] extract\s kept, [length(GLOB.bot_slime_colours)] colour\s bred"

/datum/bot_shift_check/counted/experiments
	name = "science: experiments run"
	jobs = list("Scientist", "Research Director")
	counter = "experiments_run"
	deadline = 25 MINUTES
	needs_on_map = /obj/machinery/rnd/experimentor

/datum/bot_shift_check/counted/experiments/progress()
	return "[count()] test\s, [length(GLOB.bot_experiment_findings)] reaction\s found, [count("relics_revealed")] relic\s revealed"

/datum/bot_shift_check/medibot_built
	name = "robotics: a medibot built"
	jobs = list("Roboticist")
	deadline = 14 MINUTES

/datum/bot_shift_check/medibot_built/proc/built()
	. = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.job in jobs)
			. += member.tally_of("bots_built")

/datum/bot_shift_check/medibot_built/done()
	return built() >= 1

/datum/bot_shift_check/medibot_built/progress()
	return "[built()] built"

/datum/bot_shift_check/medibot_built/report()
	. = ..()
	if(!isnull(done_at))
		. += " - [built()] by the end"

// --- Command and civilians ---

/datum/bot_shift_check/captain_duties
	name = "captain: disk secured, crew addressed"
	jobs = list("Captain")
	deadline = 10 MINUTES

/datum/bot_shift_check/captain_duties/proc/has_disk()
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.brain && (member.job in jobs) && !QDELETED(member.brain.owner) && member.brain.find_carried_tool(/obj/item/disk/nuclear))
			return TRUE
	return FALSE

/datum/bot_shift_check/captain_duties/done()
	return GLOB.bot_captain_greeted && has_disk()

/datum/bot_shift_check/captain_duties/progress()
	return "the disk is [has_disk() ? "on the captain" : "not on the captain"]; [GLOB.bot_captain_greeted ? "the crew has been addressed" : "no announcement yet"]"

// Not the Quartermaster, whose shift is the cargo round: the desk comes last, and often not at all.
/datum/bot_shift_check/desks_manned
	name = "offices: somebody at their desk"
	jobs = list("Head of Personnel", "Captain", "Warden", "Detective", "Lawyer", "Curator", "Chaplain", "Research Director", "Chief Medical Officer", "Head of Security")
	deadline = 10 MINUTES

/datum/bot_shift_check/desks_manned/proc/tally()
	. = list(0, 0)
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.brain && (member.job in jobs))
			.[2]++
			if(member.brain.desk_sittings)
				.[1]++

/datum/bot_shift_check/desks_manned/done()
	var/list/sat = tally()
	return sat[1] >= max(1, round(sat[2] / 2))

/datum/bot_shift_check/desks_manned/progress()
	var/list/sat = tally()
	return "[sat[1]] of [sat[2]] have sat down at theirs"

/datum/bot_shift_check/desks_manned/report()
	. = ..()
	if(!isnull(done_at))
		var/list/sat = tally()
		. += " - [sat[1]] of [sat[2]] by the end"

/datum/bot_shift_check/a_show
	name = "clown and mime: a show put on"
	jobs = list("Clown", "Mime")
	deadline = 14 MINUTES

/datum/bot_shift_check/a_show/proc/shows()
	. = 0
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.brain && (member.job in jobs))
			. += member.brain.shows_put_on

/// When the station went to red alert before any show had been put on (null: it didn't, or one had been). Shows are a pastime, and the crew's
/// pastimes are put off while the station's in trouble (bot_station_in_trouble(), the user's ruling of 2026-11-10); the crew never lowers
/// the alert, so a clown or mime that hadn't yet by then is silenced for the rest of the shift: fin1205c runs 6, 10 and 11, red alert at
/// about 4 minutes, no show; the other nine had theirs by 2:15 to 7:55 (three of them with a red alert after it).
/datum/bot_shift_check/a_show/var/red_alert_at

/datum/bot_shift_check/a_show/poll()
	..()
	if(isnull(done_at) && isnull(red_alert_at) && GLOB.security_level >= SEC_LEVEL_RED)
		red_alert_at = shift.elapsed()

/// SKIP, not FAIL, when the red alert came with the clown and mime still five minutes or more short of the deadline.
/datum/bot_shift_check/a_show/outcome()
	if(isnull(done_at) && !isnull(red_alert_at) && red_alert_at <= deadline - 5 MINUTES)
		return "SKIP"
	return ..()

/datum/bot_shift_check/a_show/done()
	return shows() >= 1

/datum/bot_shift_check/a_show/progress()
	return "[shows()] so far"

/datum/bot_shift_check/a_show/report()
	. = ..()
	if(!isnull(done_at))
		. += " - [shows()] by the end"
	else if(!isnull(red_alert_at))
		. += " - not judged: red alert at [bot_shift_clock(red_alert_at)], and the crew's pastimes stop for it"

// --- Everyone ---

/// A drill, on request (bot-evac=1): the emergency shuttle is called eight minutes before the end of the shift, three
/// minutes out, and everyone still alive should be on it when it leaves (goals/evacuate.dm).
/datum/bot_shift_check/evacuation
	name = "everyone: aboard the shuttle when it leaves (drill)"
	deadline = 0
	var/called_at
	var/launched_at
	var/list/left_behind = list()
	var/aboard = 0
	var/seated = 0

/datum/bot_shift_check/evacuation/worker()
	if(!shift.whole_round && (!(BOT_SHIFT_EVAC_PARAMETER in world.params) || shift.length < 10 MINUTES))
		return null
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.brain)
			return member.brain
	return null

/datum/bot_shift_check/evacuation/poll()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(!E || launched_at)
		return
	if(!called_at)
		if(shift.whole_round) //the crew's call to make (goals/call_shuttle.dm)
			if(E.mode != SHUTTLE_IDLE)
				called_at = shift.elapsed()
				shift.note("[name]: the crew has called the shuttle")
			return
		// With a hijacker aboard (bot-hijack) it's called four minutes earlier: time to dock, leave and get to CentCom inside the shift,
		// where the hijack's judged (/datum/bot_shift_check/hijack below). At eight minutes the shift ended mid-flight (batch hj1).
		if(shift.elapsed() < shift.length - ((("bot-hijack" in world.params) && shift.length >= 16 MINUTES) ? 12 MINUTES : 8 MINUTES))
			return
		called_at = shift.elapsed()
		E.request(null, set_coefficient = 1)
		E.setTimer(3 MINUTES)
		shift.note("[name]: the shuttle is called, three minutes out")
		return
	// Counted in the last seconds before it goes, while everyone aboard is still on the station's z-level to be found.
	if(E.mode != SHUTTLE_IGNITING && E.mode != SHUTTLE_ESCAPE)
		return
	launched_at = shift.elapsed()
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(!member.brain || member.body.stat == DEAD)
			continue
		if(bot_aboard_shuttle(member.body))
			aboard++
			if(member.body.buckled)
				seated++
		else
			left_behind += "[member.label()] [member.where()], [member.doing()]"
	shift.note("[name]: [aboard] aboard ([seated] sitting down), [length(left_behind)] left behind")
	for(var/who in left_behind)
		shift.note("  left behind: [who]")

/datum/bot_shift_check/evacuation/outcome()
	if(!launched_at)
		return called_at ? "FAIL" : "SKIP"
	return length(left_behind) ? "FAIL" : "PASS"

/datum/bot_shift_check/evacuation/report()
	if(!called_at)
		return "not judged, the shuttle was never called"
	if(!launched_at)
		return "called at [bot_shift_clock(called_at)] but it hadn't left by the end of the shift"
	if(length(left_behind))
		return "[aboard] aboard, [length(left_behind)] left behind: [jointext(left_behind, "; ")]"
	return "all [aboard] aboard at [bot_shift_clock(launched_at)], [seated] of them sitting down"

/// bot-hijack=1 (the first traitor is to hijack the shuttle): how it went, judged when the shuttle gets to CentCom. PASS if it was
/// hijacked (capstone 10, goals/hijack_plasma.dm), FAIL if loyal crew got there alive: both are outcomes the capstone wants to see.
/datum/bot_shift_check/hijack
	name = "traitor: the shuttle hijacked (bot-hijack)"
	deadline = 0
	var/judged = FALSE
	var/hijacked = FALSE
	var/loyal_left = 0
	var/lit = FALSE

/datum/bot_shift_check/hijack/worker()
	if(!("bot-hijack" in world.params))
		return null
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.brain)
			return member.brain
	return null

/datum/bot_shift_check/hijack/poll()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(judged || !E)
		return
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.hijack_lit)
			lit = TRUE
	if(E.mode != SHUTTLE_ENDGAME)
		return
	judged = TRUE
	hijacked = E.is_hijacked()
	loyal_left = length(bot_shuttle_loyalists())
	shift.note("[name]: [hijacked ? "HIJACKED" : "not hijacked"], [loyal_left] loyal aboard alive[lit ? ", the cabin set alight" : ""]")

/datum/bot_shift_check/hijack/outcome()
	if(!judged)
		return "SKIP"
	return hijacked ? "PASS" : "FAIL"

/datum/bot_shift_check/hijack/report()
	if(!judged)
		return "the shuttle never got to CentCom in the shift"
	return "[hijacked ? "hijacked" : "stopped"]: [loyal_left] loyal crew alive aboard at CentCom[lit ? ", the cabin set alight" : ", no fire"]"

/// On a map with a supermatter and no tesla: running, and in one piece.
/datum/bot_shift_check/supermatter
	name = "engineering: supermatter running and holding"
	jobs = list("Station Engineer", "Chief Engineer")
	deadline = 25 MINUTES

/datum/bot_shift_check/supermatter/worker()
	var/datum/bot_duty/supermatter/duty = bot_duty_of(/datum/bot_duty/supermatter)
	if(!duty?.enabled)
		return null //nobody has been asked to start it
	var/datum/bot_brain/brain = ..()
	return brain?.station_crystal() ? brain : null

/datum/bot_shift_check/supermatter/done()
	var/obj/machinery/power/supermatter_crystal/S = GLOB.main_supermatter_engine
	return !QDELETED(S) && S.has_been_powered

/datum/bot_shift_check/supermatter/outcome()
	var/obj/machinery/power/supermatter_crystal/S = GLOB.main_supermatter_engine
	if(QDELETED(S))
		return isnull(done_at) ? ..() : "FAIL" //it was lit, and it's gone
	return ..()

/datum/bot_shift_check/supermatter/report()
	var/obj/machinery/power/supermatter_crystal/S = GLOB.main_supermatter_engine
	if(QDELETED(S))
		return isnull(done_at) ? ..() : "lit at [bot_shift_clock(done_at)], then it DELAMINATED"
	return "[..()] - integrity [round(S.get_integrity())]%, power [round(S.power)]"

/// Booted with bot-antags: did the traitors get anything done? Passes on one objective met by any of them.
/datum/bot_shift_check/traitors
	name = "traitors: an objective met"
	deadline = 0

/datum/bot_shift_check/traitors/worker()
	var/mob/living/carbon/human/first = length(shift.traitors) ? bot_shift_self(shift.traitors[1]) : null
	return QDELETED(first) ? null : first.bot_brain

/datum/bot_shift_check/traitors/poll()
	return

/// The same person, in whatever body they've got now: a traitor who's been cloned is still the traitor. Their mind goes where they do, and
/// lets go of a body that's deleted, so null is one that was gibbed.
/proc/bot_shift_self(datum/mind/M)
	return M?.current

/datum/bot_shift_check/traitors/proc/met()
	. = 0
	for(var/datum/mind/traitor as anything in shift.traitors)
		var/mob/living/carbon/human/H = bot_shift_self(traitor)
		if(QDELETED(H) || !ishuman(H))
			continue //gibbed, and took its objectives with it, or a brain in a jar or a cyborg now (no bot_brain)
		var/datum/antagonist/traitor/T = H.mind?.has_antag_datum(/datum/antagonist/traitor)
		for(var/datum/objective/O as anything in T?.objectives)
			if(!istype(O, /datum/objective/escape) && !istype(O, /datum/objective/martyr) && H.bot_brain?.objective_finished(O))
				.++

/datum/bot_shift_check/traitors/outcome()
	return met() ? "PASS" : "FAIL"

/datum/bot_shift_check/traitors/report()
	var/list/lines = list()
	for(var/datum/mind/traitor as anything in shift.traitors)
		var/mob/living/carbon/human/H = bot_shift_self(traitor)
		if(QDELETED(H))
			lines += "a traitor was gibbed"
			continue
		if(!ishuman(H))
			lines += "[traitor.name] (no body now: [H])"
			continue
		var/datum/antagonist/traitor/T = H.mind?.has_antag_datum(/datum/antagonist/traitor)
		var/list/state = list()
		for(var/datum/objective/O as anything in T?.objectives)
			state += "[H.bot_brain?.objective_finished(O) ? "DONE" : "not done"]: [O.explanation_text]"
		lines += "[H.real_name] ([H.stat == DEAD ? "dead" : (H.handcuffed ? "cuffed" : "free")]) [jointext(state, "; ")]"
	return jointext(lines, " || ")

/// In a whole round (bot-round): nobody has to end it for the crew.
/datum/bot_shift_check/round_ended
	name = "everyone: the crew ended the round themselves"

/datum/bot_shift_check/round_ended/worker()
	return shift.whole_round && length(shift.members) ? shift.members[1].brain : null

/datum/bot_shift_check/round_ended/begin()
	deadline = shift.length

/datum/bot_shift_check/round_ended/done()
	return SSticker.current_state == GAME_STATE_FINISHED

/datum/bot_shift_check/round_ended/progress()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	return E ? "the shuttle's mode is [E.mode]" : "there's no emergency shuttle"

// ---------------------------------------------------------------------------------------------
// The report
// ---------------------------------------------------------------------------------------------

/datum/bot_shift/proc/write_results()
	var/dir = world.params[BOT_SHIFT_RESULTS_PARAMETER] //a batch of shifts keeps each one's results with its logs
	if(!dir)
		dir = "data/bot_shift/"
		fdel(dir)
	var/failures = 0
	var/warnings = 0
	var/list/lines = list()
	var/list/json_checks = list()
	var/list/json_crew = list()

	lines += "DEPARTMENT WORK"
	for(var/datum/bot_shift_check/check as anything in checks)
		var/outcome = check.outcome()
		if(outcome == "FAIL")
			failures++
		else if(outcome == "LATE")
			warnings++
		lines += "[pad_bot_gym(outcome, 7)][pad_bot_gym(check.name, 50)][check.report()]"
		json_checks += list(list("name" = check.name, "outcome" = outcome, "done_at" = isnull(check.done_at) ? null : check.done_at / 10, "deadline" = check.deadline / 10, "detail" = check.report()))
	if(!length(checks))
		lines += "       (nothing to judge for this crew)"

	lines += ""
	lines += "CREW"
	for(var/datum/bot_shift_member/member as anything in members)
		member.wrap_up()
		var/list/problems = member.problems()
		var/list/worries = member.warnings()
		var/outcome = length(problems) ? "FAIL" : (length(worries) ? "WARN" : "PASS")
		if(length(problems))
			failures++
		else if(length(worries))
			warnings++
		var/list/totals = member.goal_totals()
		var/stats = isnull(member.tells) ? "" : "walked [member.tiles_walked] tiles through [length(member.areas_seen)] areas; goals [totals[1]] done, [totals[2]] given up; longest pause [bot_shift_duration(member.longest_still)][member.space_seconds ? "; [bot_shift_duration(member.space_seconds * 10)] out in space" : ""]"
		lines += "[pad_bot_gym(outcome, 7)][pad_bot_gym(member.label(), 50)][stats]"
		for(var/problem in problems)
			lines += "         ! [problem]"
		for(var/worry in worries)
			lines += "         ? [worry]"
		if(!isnull(member.tells))
			lines += "         goals (done/tried): [member.goal_text()]"
		if(member.bag_note)
			lines += "         bag: [member.bag_note]"
		json_crew += list(list("name" = member.name, "job" = member.job, "outcome" = outcome, "problems" = problems, "warnings" = worries,
			"died_at" = isnull(member.died_at) ? null : member.died_at / 10, "health" = member.final_health, "tiles_walked" = member.tiles_walked,
			"areas" = length(member.areas_seen), "longest_still" = member.longest_still / 10, "longest_still_note" = member.longest_still_note,
			"down_seconds" = member.down_seconds, "space_seconds" = member.space_seconds, "goals" = member.goals, "tells" = member.tells))

	lines += ""
	lines += "ERRORS"
	var/bot_runtimes = 0
	var/other_runtimes = 0
	var/list/other_sites = list()
	var/list/json_runtimes = list()
	for(var/site in runtime_sites)
		var/list/entry = runtime_sites[site]
		json_runtimes += list(list("site" = site, "error" = entry["error"], "count" = entry["count"], "bot_code" = entry["bot_code"]))
		if(entry["bot_code"])
			bot_runtimes += entry["count"]
			failures++
			lines += "[pad_bot_gym("FAIL", 7)]runtime in bot code x[entry["count"]]: [entry["error"]] at [site]"
		else
			other_runtimes += entry["count"]
			other_sites += "[site] x[entry["count"]]"
	if(bot_exception_count)
		failures++
		lines += "[pad_bot_gym("FAIL", 7)][bot_exception_count] bot AI exception\s caught:"
		for(var/text in bot_exceptions)
			lines += "         ! [text]"
	if(!bot_runtimes && !bot_exception_count)
		lines += "[pad_bot_gym("PASS", 7)]no runtimes in bot code, no bot AI exceptions"
	if(other_runtimes)
		lines += "[pad_bot_gym("INFO", 7)][other_runtimes] runtime\s elsewhere in the game: [jointext(other_sites, ", ")]"

	var/real_seconds = (real_end_ms - real_start_ms) / 1000
	var/header = "BOT SHIFT  [bot_shift_clock(length)] shift on [SSmapping.config?.map_name], [length(members)] bots - [failures] failure\s, [warnings] warning\s\n"
	header += "Took [bot_shift_duration(real_seconds * 10)] of real time ([speed()]x). [bot_gym_load_text(load)]\n"
	// What sets the server load, and so how fast a shift can run: a search that finds nothing opens every turf it can reach.
	header += "Pathfinding: [pathfinding["searches"]] searches opened [pathfinding["turfs"]] turfs; [pathfinding["failed"]] found no route and opened [pathfinding["failed_turfs"]] of them; [pathfinding["waited"]] waited for a slot, [round(pathfinding["wait_ds"] / 10, 0.1)] s in all, the longest [round(GLOB.astar_tally["wait_ds_max"] / 10, 0.1)] s (astar_take_slot()).\n"
	header += "Subsystems: [subsystem_text()]\n"
	header += "Chaos: [GLOB.bot_chaos.report()]\n"
	header += "Playstyles: [bot_playstyle_report()]\n"
	header += "Bot memory: [bot_list_census()]\n" //bot_telemetry.dm: the longest lists, to see what grew over the shift
	header += "Census: [census_text()]\n" //what's alive by type, from the census at the 5th minute to the end: a leak only climbs
	header += "Item glance: the most in sight at once [GLOB.bot_glance_most][GLOB.bot_glance_most > BOT_GLANCE_ITEMS_MAX ? " (capped at [BOT_GLANCE_ITEMS_MAX])" : ""]\n" //bot_knowledge.dm
	if(GLOB.path_engine_on)
		header += "Path engine: [jointext(path_engine_stats_lines(), " | ")]\n" //bot_path_engine.dm: how many tiles DM was asked about, and how many the station picture answered
	if(GLOB.bot_griefer)
		header += "Griefed: [GLOB.bot_griefer.report()]\n"
	header += "Power: [jointext(power_curve, "; ")]\n"
	header += "Broken: [damage_start] a minute in; [station_damage_text()] at the end\n"
	header += "Load every five minutes, at [world.fps] ticks a second:\n  [jointext(load_curve, "\n  ")]\n"
	header += "Round logs: [GLOB.log_directory]\n"
	var/summary = "[header]\n[jointext(lines, "\n")]\nFAILED: [failures]\n"
	text2file(summary, "[dir]summary.txt")
	text2file(jointext(timeline, "\n"), "[dir]timeline.txt")
	if(profile)
		text2file(profile, "[dir]profile.json")
	text2file(json_encode(list("minutes" = length / 600, "map" = SSmapping.config?.map_name, "crew" = crew_text, "failures" = failures, "warnings" = warnings,
		"real_seconds" = real_seconds, "speed" = speed(), "load_avg" = round(load["sum"] / max(load["seconds"], 1)), "load_max" = round(load["peak"]), "overloaded_seconds" = load["over"],
		"pathfinding" = pathfinding, "log_directory" = GLOB.log_directory, "checks" = json_checks, "members" = json_crew, "runtimes" = json_runtimes,
		"bot_exceptions" = bot_exceptions, "census_grew" = hippie_census_growth(census_start, census_end, 25))), "[dir]results.json")
	if(census_start && census_end)
		text2file(json_encode(list("start_at_seconds" = census_start_at / 10, "start" = census_start, "end" = census_end)), "[dir]census.json")
	log_world(summary)

#undef BOT_SHIFT_DEFAULT_MINUTES
#undef BOT_SHIFT_DEFAULT_CREW
#undef BOT_ROUND_DEFAULT_CREW
#undef BOT_SHIFT_ARRIVAL_GAP
#undef BOT_SHIFT_IDLE_WARN
#undef BOT_SHIFT_STUCK
#undef BOT_SHIFT_SLOW_GOAL
#undef BOT_SHIFT_FUTILE_GOAL

/// Midround events on purpose (bot-force-events=spider_infestation,meteor_wave,...&bot-force-count=3): that many of the list, picked at
/// random, spread over the shift from the fourth minute. Random events alone are mostly space dust in a 40 minute shift; this is how the
/// crew's answer to a real one gets tested.
/datum/bot_shift/proc/schedule_forced_events()
	var/list_text = world.params["bot-force-events"]
	if(!list_text)
		return
	var/list/names = splittext(list_text, ",")
	var/count = text2num(world.params["bot-force-count"]) || 3
	var/list/picked = list()
	while(length(names) && length(picked) < count)
		picked += pick_n_take(names)
	var/gap = max(1 MINUTES, round((length * 0.7) / max(1, length(picked))))
	var/at = 4 MINUTES
	for(var/name in picked)
		addtimer(CALLBACK(src, PROC_REF(force_event), name), at)
		at += gap

/datum/bot_shift/proc/force_event(name)
	var/path = text2path("/datum/round_event_control/[name]")
	for(var/datum/round_event_control/E in SSevents.control)
		if(E.type == path)
			note("[bot_shift_clock(elapsed())]: forced event [E.name]")
			log_game("BOT SHIFT: forced event [E.name]")
			E.runEvent()
			return
	note("no event called [name]")

/// rogue-captain-drill=1 on a live test round (tools/bot_gym/run_live_round.sh, EXTRA_PARAMS): round-20.48.49 as a drill. Five minutes
/// in, the Captain (a bot made Captain if there's none) is wanted for murder and can't be killed, every other head drops dead, and so
/// does a third of the crew. Then every 15 seconds for ten minutes, a line for each crewman left of what the stand-in duty asks
/// (goals/robust.dm): in that round three of them were left and none of them got the shuttle called.
/proc/bot_rogue_captain_drill()
	var/mob/living/carbon/human/captain
	var/list/crew = list()
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.stat == DEAD || !H.bot_brain || !H.mind?.assigned_role || !is_station_level(H.z))
			continue
		if(H.mind.assigned_role == "Captain" && !captain)
			captain = H
		else
			crew += H
	if(!captain && length(crew))
		captain = pick_n_take(crew)
		captain.mind.assigned_role = "Captain"
	if(!captain)
		log_game("ROGUE DRILL: nobody to be the Captain")
		return
	captain.status_flags |= GODMODE
	captain.bot_brain?.shuttle_call_blocked_until = INFINITY //a rogue Captain doesn't call it: the drill is whether the rest do
	var/datum/bot_wanted/W = new
	W.crime = "Murder"
	W.severity = BOT_CRIME_MURDER
	W.time_reported = world.time
	W.kill_on_sight = TRUE
	GLOB.bot_security_wanted[WEAKREF(captain)] = W
	var/killed = 0
	for(var/mob/living/carbon/human/H as anything in crew.Copy())
		if(H.mind.assigned_role in GLOB.command_positions)
			H.death()
			crew -= H
			killed++
	shuffle_inplace(crew)
	while(length(crew) && killed * 3 < length(crew) + killed + 1)
		var/mob/living/carbon/human/H = pick_n_take(crew)
		H.death()
		killed++
	log_game("ROGUE DRILL: [captain.real_name] is the rogue Captain, [killed] dead, [length(crew)] left: [english_list(crew)]")
	for(var/i in 1 to 40)
		sleep(15 SECONDS)
		if(!SSticker.IsRoundInProgress())
			return
		var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
		log_game("ROGUE DRILL: shuttle [E ? E.mode : "none"], decimated [bot_crew_decimated()], dead [bot_dead_crew_count()]")
		var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/stand_in_for_command)
		for(var/mob/living/carbon/human/H as anything in crew)
			var/datum/bot_brain/B = H.bot_brain
			if(!B || H.stat == DEAD)
				continue
			var/standing
			for(var/mob/living/carbon/human/head in GLOB.carbon_list)
				if(head.stat != DEAD && (head.mind?.assigned_role in GLOB.command_positions) && !bot_is_fair_game(head))
					standing = "[head.real_name] ([head.mind.assigned_role] @ [AREACOORD(head)])"
					break
			var/next = D && B.duties ? B.duty_next_check[D] : null
			log_game("ROGUE DRILL: [H.real_name] ([H.mind.assigned_role]) state=[B.state] goal=[B.current_goal?.type] trouble=[B.up_to_no_good()] traitor=[!!H.mind.has_antag_datum(/datum/antagonist/traitor)] reason=[B.reason_to_call_shuttle()] head=[standing || "none"] card=[B.find_head_card()] duty_in=[isnull(next) ? "no duty list" : "[round((next - world.time) / 10)] s"] blocked=[max(0, B.shuttle_call_blocked_until - world.time)]")
