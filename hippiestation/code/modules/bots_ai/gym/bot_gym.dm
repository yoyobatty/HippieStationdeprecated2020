// Bot Gym - headless scenario runner for the bot AI.
//
// Each /datum/bot_scenario builds a small sealed arena from an ASCII layout in reserved space
// (away from the station), spawns a scripted bot with an exact kit, gives it a goal, and judges
// the outcome. Every scenario runs at once, each in its own arena, so the whole suite takes about
// as long as the slowest scenario.
//
// Run it:   tools/bot_gym/run_bot_gym.sh [name filter] [runs per scenario]
// or boot:  DreamDaemon hippiestation.dmb -params "bot-gym=all&bot-gym-runs=1"
//           add &timewarp=0 to fast-forward it (admin/timewarp.dm) - the script does
// Results:  data/bot_gym/summary.txt, results.json, and a transcript per run in transcripts/ (bot-results=<dir>/ for another folder).
// Split:    bot-gym-shard=2/8 runs the second of eight parts of the suite, so eight servers can share it (run_bot_gym.sh JOBS=8).
//
// For bots left to work a whole shift on the real station, see bot_shift.dm.
//
// Scripted bots don't wander, chat or pick up jobs of their own (see gym_scripted in
// bot_brain.dm) - they only pursue the goal the scenario gives them, re-issued if they give up.

#define BOT_GYM_PENDING 0
#define BOT_GYM_PASS 1
#define BOT_GYM_FAIL 2
/// Empty space kept around each arena so view()- and range()-based searches can't reach into a neighbour: with
/// each arena walled, two arenas' floors are never nearer than 2 * margin + 3 tiles, and nothing a bot does looks
/// further than 7. It was 4 until three passes of every scenario stopped fitting on the one reserved map level.
#define BOT_GYM_MARGIN 3
/// "i/n": this server runs part i of n of the suite (bot_gym_shard()).
#define BOT_GYM_SHARD_PARAMETER "bot-gym-shard"
/// How long each scenario took last time, in game seconds, for sharing the suite out evenly; tools/bot_gym/merge_gym_shards.py keeps it.
#define BOT_GYM_TIMES_FILE "data/bot_gym_times.json"

GLOBAL_VAR_INIT(bot_gym_running, FALSE)

/datum/bot_brain
	/// Scenario this bot belongs to; set only for Bot Gym bots.
	var/datum/bot_scenario/gym_run
	/// Scripted bots do nothing on their own while idle - no wandering, rounds or chatter.
	var/gym_scripted = FALSE
	/// Its run has been judged and its arena frozen (bot_scenario/freeze_arena()): no thinking, no telemetry.
	var/gym_frozen = FALSE

/mob/living
	/// In a Bot Gym arena whose run has been judged: SSmobs skips its Life() (skip_unobserved_life()).
	var/bot_gym_frozen = FALSE

/area/bot_gym
	name = "Bot Gym Arena"
	icon_state = "yellow"
	requires_power = FALSE //machinery (airlocks) always powered
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/datum/outfit/bot_gym
	name = "Bot Gym"
	uniform = /obj/item/clothing/under/color/grey
	shoes = /obj/item/clothing/shoes/sneakers/black
	back = /obj/item/storage/backpack

/datum/bot_scenario
	var/name = "unnamed"
	var/desc = ""
	/// Rows top to bottom. Legend in build_tile().
	var/list/layout
	/// Item types put in the bot's hands (up to 2) and backpack.
	var/list/kit_hands
	var/list/kit_backpack
	/// Forced urgency for the whole run (-1 = the bot's real perception).
	var/urgency_override = -1
	/// Job title for the bot (mind.assigned_role) - job-specific behaviour keys off it.
	var/job
	var/time_limit = 60 SECONDS
	/// Times the goal is re-issued after the bot gives up, like a real bot trying again.
	var/max_goal_attempts = 3
	/// FALSE for scenarios describing behavior not built yet - reported as XFAIL/XPASS, not failures.
	var/expect_success = TRUE
	/// Telemetry tells (bot_telemetry.dm) that fail a run even if the goal succeeded: reaching the
	/// goal isn't enough, it has to look like a person did it.
	var/list/forbidden_tells = list("tool_not_in_hand", "item_teleport", "equip_without_holding", "remote_pickup", "not_facing_target")

	// --- runtime state ---
	var/run_index = 1
	/// Place in the whole suite's list, the same on every shard, so merged results come out in the one order.
	var/suite_index = 0
	var/datum/turf_reservation/reservation
	var/area/bot_gym/arena_area
	/// Layout character -> list of turfs with it.
	var/list/markers = list()
	/// Layout character -> list of objects placed for it.
	var/list/placed = list()
	var/mob/living/carbon/human/bot
	var/datum/bot_brain/brain
	var/goal_attempts = 0
	/// In issue_goal(), which can sleep in a route search: see issue_goal_once()
	var/issuing_goal = FALSE
	/// start() is past spawn_bot(), post_spawn() and all: the judge starts on the run then (bot_gym_judge()). It started once the brain
	/// existed, and a setup that sleeps (the Ripley's climb in, 1 s alone and 3.8 s in a full gym's crowd) had its goal asked for before
	/// it was done: the miner went on foot and its plate went on its suit (2 of the night's 14 full gyms, night 2026-12-05).
	var/spawned = FALSE
	var/result = BOT_GYM_PENDING
	var/fail_reason
	var/start_time
	var/end_time
	var/list/transcript = list()

// ---------------------------------------------------------------------------------------------
// Hooks for scenarios
// ---------------------------------------------------------------------------------------------

/// Extra setup after the arena is built and before the bot spawns (fill lockers, etc).
/datum/bot_scenario
	/// It changes something every arena shares (the station's alert level, a plan only one of runs at a time): it runs once, and only
	/// when it's asked for by name, not with the rest of the suite.
	var/station_wide = FALSE
	/// A measure rather than a test (the duel ladder, gym/scenarios_duels.dm, tools/bot_gym/apex_ladder.sh): runs only when named, as many
	/// times as asked, and its passes are a win rate, not a verdict
	var/ladder_only = FALSE
	/// Extra empty space all round the arena, for a scenario that sets off a real explosion: the arenas sit a few tiles
	/// apart, and a superboom's light blast (about 7 tiles) set off or destroyed the grenades in the arenas beside it -
	/// three or four sabotage and grenade scenarios failed together in most full runs, and passed alone.
	var/blast_margin = 0
	/// A judging tick under way: some checks sleep (bot procs with pauses), and a second tick mustn't start beside it
	var/judging = FALSE

/datum/bot_scenario/proc/setup()
	return

/// Called right after the bot spawns, before its goal (dress it, give it an ID...).
/datum/bot_scenario/proc/post_spawn()
	return

/// The goal to give the bot. Default: walk to the G marker.
/datum/bot_scenario/proc/make_goal()
	var/datum/bot_goal/gym_reach/G = new
	G.target = first_marker("G")
	return G

/// Called every second. Return BOT_GYM_PASS/FAIL (setting fail_reason) or BOT_GYM_PENDING.
/datum/bot_scenario/proc/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		var/problem = check_success_conditions()
		if(problem)
			fail_reason = problem
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Extra conditions a success must also meet ("no windows broken"). Return a reason or null.
/datum/bot_scenario/proc/check_success_conditions()
	return null

/// Called when time runs out. Some scenarios pass by NOT doing something.
/datum/bot_scenario/proc/on_timeout()
	fail_reason = "timed out after [time_limit / 10]s"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Helpers for scenarios
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/proc/first_marker(char)
	RETURN_TYPE(/turf)
	var/list/L = markers[char]
	return length(L) ? L[1] : null

/datum/bot_scenario/proc/first_placed(char)
	RETURN_TYPE(/atom)
	var/list/L = placed[char]
	return length(L) ? L[1] : null

/// True if an object placed for this layout character was destroyed or broken open.
/datum/bot_scenario/proc/placed_destroyed(char)
	for(var/obj/O in placed[char])
		if(QDELETED(O) || !O.density)
			return TRUE
	return FALSE

/datum/bot_scenario/proc/log_line(msg)
	transcript += "[(world.time - start_time) / 10]s: [msg]"

/// The air build() laid, laid again: for a setup() that puts up walls between air and no air. A full gym builds every arena before it starts
/// any (8 to 10 s), and what was to be walled off had the air by then (the dig-for-air scenario, night 2026-12-06).
/datum/bot_scenario/proc/reset_arena_air()
	for(var/char in markers)
		for(var/turf/open/floor/F in markers[char])
			F.air.parse_gas_string(char == "v" ? "TEMP=2.7" : OPENTURF_DEFAULT_ATMOS)
			F.update_visuals()
			SSair.add_to_active(F)

// ---------------------------------------------------------------------------------------------
// Arena building
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/proc/build()
	var/height = length(layout)
	var/width = 0
	for(var/row in layout)
		width = max(width, length(row))
	var/margin = BOT_GYM_MARGIN + blast_margin
	reservation = SSmapping.RequestBlockReservation(width + margin * 2, height + margin * 2)
	if(!reservation)
		fail_reason = "couldn't reserve [width]x[height] of space"
		return FALSE
	arena_area = new
	var/list/arena_turfs = list()
	var/list/floors = list()
	var/x0 = reservation.bottom_left_coords[1] + margin
	var/y0 = reservation.bottom_left_coords[2] + margin
	var/z = reservation.bottom_left_coords[3]
	// Pass 1: turfs and area. Rows are top-down, so the first row is the highest y.
	for(var/row_index in 1 to height)
		var/row = layout[row_index]
		for(var/col in 1 to length(row))
			var/char = copytext(row, col, col + 1)
			if(char == " ")
				continue //outside the arena - stays reserved space
			var/turf/T = locate(x0 + col - 1, y0 + height - row_index, z)
			var/area/old_area = T.loc
			old_area.contents -= T
			arena_area.contents += T
			T.change_area(old_area, arena_area)
			if(char == "#")
				T.ChangeTurf(/turf/closed/indestructible/riveted, flags = CHANGETURF_IGNORE_AIR)
			else if(char == "S")
				T.ChangeTurf(/turf/open/space/basic, flags = CHANGETURF_IGNORE_AIR)
			else
				var/floor_type = (char in list("=", "~", "x", "P")) ? /turf/open/floor/plating : /turf/open/floor/plasteel
				// Plating under the tiles, as on the station: the reserved space was all there was under them, and a tile prised up opened the
				// arena to space.
				T = T.ChangeTurf(floor_type, floor_type == /turf/open/floor/plating ? null : list(/turf/open/space/basic, /turf/open/floor/plating), CHANGETURF_IGNORE_AIR)
				floors += T
			arena_turfs[T] = char
			LAZYADD(markers[char], T)
	// Pass 2: air. Space changed into floor starts near-vacuum, which reads as a panic-level
	// hazard to the bot - give every floor tile normal station air now that the walls are up.
	for(var/turf/open/F in floors)
		F.air.parse_gas_string(arena_turfs[F] == "v" ? "TEMP=2.7" : OPENTURF_DEFAULT_ATMOS) //v = airless floor
		F.update_visuals()
		SSair.add_to_active(F)
	// Pass 3: objects.
	for(var/turf/T in arena_turfs)
		build_tile(T, arena_turfs[T])
	return TRUE

/// Legend:
///  # wall   . floor   v airless floor   S space   B bot start   G goal
///  W grille + window   w window   g grille   D airlock   X welded airlock
///  F closed firelock   f welded firelock   T toolbox   E extinguisher cabinet
///  L locker   V vending machine   t table   c crowbar   r wirecutters
///  P plating   = plating + cable (yellow layer)   ~ plating + cable (red layer)
///  x plating + a chewed-off bit of cable (a gap)   m a mouse that stays put
/datum/bot_scenario/proc/build_tile(turf/T, char)
	switch(char)
		if("W")
			place(char, new /obj/structure/grille(T))
			place(char, new /obj/structure/window/fulltile(T))
		if("w")
			place(char, new /obj/structure/window/fulltile(T))
		if("g")
			place(char, new /obj/structure/grille(T))
		if("D")
			place(char, new /obj/machinery/door/airlock(T))
		if("X")
			var/obj/machinery/door/airlock/A = new(T)
			A.welded = TRUE
			A.update_icon()
			place(char, A)
		if("F", "f")
			var/obj/machinery/door/firedoor/F = new(T)
			INVOKE_ASYNC(F, TYPE_PROC_REF(/obj/machinery/door, close))
			if(char == "f")
				F.welded = TRUE
			place(char, F)
		if("T")
			place(char, new /obj/item/storage/toolbox/mechanical(T))
		if("E")
			place(char, new /obj/structure/extinguisher_cabinet(T))
		if("L")
			place(char, new /obj/structure/closet(T))
		if("V")
			place(char, new /obj/machinery/vending/cola(T))
		if("t")
			place(char, new /obj/structure/table(T))
		if("c")
			place(char, new /obj/item/crowbar(T))
		if("r")
			place(char, new /obj/item/wirecutters(T))
		if("=")
			place(char, new /obj/structure/cable(T))
		if("~")
			place(char, new /obj/structure/cable/layer1(T))
		if("x")
			place(char, new /obj/item/stack/cable_coil(T, 1))
		if("m")
			var/mob/living/simple_animal/mouse/M = new(T)
			M.stop_automated_movement = TRUE
			M.wander = FALSE
			M.chew_probability = 0
			place(char, M)

/datum/bot_scenario/proc/place(char, obj/O)
	LAZYADD(placed[char], O)
	return O

// ---------------------------------------------------------------------------------------------
// Running
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/proc/spawn_bot()
	var/turf/start = first_marker("B")
	if(!start)
		fail_reason = "layout has no B (bot start)"
		return FALSE
	bot = new(start)
	bot.real_name = "Gym [name] #[run_index]"
	bot.name = bot.real_name
	bot.equipOutfit(/datum/outfit/bot_gym)
	bot.mind_initialize()
	if(job)
		bot.mind.assigned_role = job
	for(var/path in kit_hands)
		var/obj/item/held = new path(bot)
		bot.put_in_hands(held)
		// A new accelerator starts empty and takes a second and a half to charge in the hand. One a miner's been carrying in its hand is
		// charged. Empty, the miner dug out from beside a goliath a second and a half late and the tentacles had it (gym dug_strip, 2026-12-12).
		if(istype(held, /obj/item/gun/energy/kinetic_accelerator))
			var/obj/item/gun/energy/kinetic_accelerator/KA = held
			KA.reload()
	// Into the bag, or what won't fit in one (a pickaxe is bulky) on the belt or the back, or in a hand, as a miner wears its pick. The
	// bag alone deleted a pick, and every scenario that handed one out ran without it (the shelter dig-out, 2026-12-02).
	for(var/path in kit_backpack)
		var/obj/item/I = new path(bot)
		if(!bot.equip_to_slot_if_possible(I, ITEM_SLOT_BACKPACK, disable_warning = TRUE) && !bot.equip_to_slot_if_possible(I, ITEM_SLOT_BELT, disable_warning = TRUE) \
			&& !bot.equip_to_slot_if_possible(I, ITEM_SLOT_BACK, disable_warning = TRUE) && !bot.put_in_hands(I))
			log_line("kit: nowhere to carry [I]")
			qdel(I)
	brain = new(bot)
	brain.gym_run = src
	brain.gym_scripted = TRUE
	brain.urgency_override = urgency_override
	// An even temperament every run (bot_personality.dm rolls one), so runs compare - post_spawn() can set its own.
	brain.diligence = 1
	brain.sociability = 0.5
	brain.nerve = 0.5
	brain.temper = 0.5
	brain.greytider = FALSE
	// Never apex by chance: roll_skill() (foundation/skill.dm) makes a hunter, robust or paranoid bot apex now and then, and an apex bot breaks
	// out of a room calm or not (breaks_out()) and knows a killer by the bodies' records (killer_to_name()). Scenarios about anybody else failed
	// on the odd roll: in two full gyms of 2026-12-04, a calm bot broke "the only window" and a bot that never saw the killing grouped up against
	// the killer. One about an apex bot says so (skill_override).
	brain.skill = min(brain.skill, BOT_SKILL_APEX - 0.05)
	post_spawn()
	return TRUE

/// Builds the arena. The runner does these one at a time before anything starts - see run_bot_gym().
/datum/bot_scenario/proc/prepare()
	start_time = world.time
	log_line("building arena")
	if(!build())
		result = BOT_GYM_FAIL
		return
	log_line("arena built at [bot_coord(first_marker("B"))]")

/datum/bot_scenario/proc/start()
	if(result != BOT_GYM_PENDING)
		return //no arena
	start_time = world.time
	setup()
	sleep(2 SECONDS) //let doors finish closing and air settle before the clock starts
	// The atlas of the arena as set up (foundation/atlas.dm): what a crewmember would know of a room like it
	if(reservation && world.params["bot-atlas"] != "off")
		atlas_survey_block(reservation.bottom_left_coords[1], reservation.bottom_left_coords[2], reservation.top_right_coords[1], reservation.top_right_coords[2], reservation.bottom_left_coords[3])
	start_time = world.time
	if(!spawn_bot())
		result = BOT_GYM_FAIL
		return
	spawned = TRUE
	var/list/held = list()
	for(var/obj/item/I in bot.held_items)
		held += "[I]"
	log_line("bot spawned: [held.len ? english_list(held) : "nothing"] in hands, urgency [bot_urgency_name(brain.get_urgency())]")
	issue_goal_once()

/// issue_goal(), one at a time. A goal's target or a duty's try_start() can sleep in a route search, seconds on a loaded server, and tick()
/// saw the bot idle meanwhile and issued it again: a full gym's crowd had the hull duty started twice at once, both past its five-minute
/// rest before either gave up and set it, and two give-ups on one hole 0.75 s apart (night 2026-12-05). The brain's own duty loop sets a
/// duty's next look before asking it (run_duties()).
/datum/bot_scenario/proc/issue_goal_once()
	if(issuing_goal)
		return
	issuing_goal = TRUE
	issue_goal()
	issuing_goal = FALSE

/// What the brain's own look sees to before any errand, starting nothing while it lasts: down (process() returns while incapacitated()), or
/// keeping clear of a sparking machine (try_step_from_sizzle(), bot_hazards.dm, which drops the goal in hand). tick() issued the duty again
/// every second through both: a scientist rolling out a fire started on three machines in three seconds, each given up at once, and one
/// keeping clear of a sparking lathe walked back to it and away again seven times, the scenario's ten tries gone (night 2026-12-05).
/datum/bot_scenario/proc/bot_seeing_to_itself()
	var/mob/living/L = brain.owner
	return L.IsStun() || L.IsParalyzed() || L.IsUnconscious() || world.time < brain.sizzle_until

/datum/bot_scenario/proc/issue_goal()
	goal_attempts++
	var/datum/bot_goal/G = make_goal()
	if(!G)
		log_line("nothing left to issue as a goal (attempt [goal_attempts]/[max_goal_attempts])") //e.g. the stranded tank is already back on the bot
		return
	log_line("issuing goal [G.type] (attempt [goal_attempts]/[max_goal_attempts])")
	if(!brain.assign_goal(G))
		log_line("assign_goal refused")

/datum/bot_scenario/proc/judge()
	judging = TRUE
	tick()
	judging = FALSE

/// One tick of judging; also re-issues the goal if the bot gave up.
/datum/bot_scenario/proc/tick()
	if(result != BOT_GYM_PENDING)
		return
	result = check()
	if(result == BOT_GYM_PENDING && world.time > start_time + time_limit)
		result = on_timeout()
	if(result == BOT_GYM_PASS)
		var/tells = robotic_tells()
		if(tells)
			result = BOT_GYM_FAIL
			fail_reason = "succeeded but looked robotic: [tells]"
	if(result != BOT_GYM_PENDING)
		end_time = world.time
		freeze_arena()
		release_run()
		return
	// Not while a finished goal's next link is a tick away (continue_goal_chain()), as handle_wander() waits too: the duty started twice at
	// once, and the one that lost thought the round's printing was done (the keen engineer never printed the recharger's capacitor)
	if(brain && !QDELETED(brain.owner) && brain.state == BOT_STATE_WANDER && !brain.current_goal && !brain.goal_chain_pending && goal_attempts < max_goal_attempts && !issuing_goal && !bot_seeing_to_itself()) //a body that's gone (the kill and vanish modes, or a blast) is nobody to give an errand
		issue_goal_once()

/// The forbidden tells this run showed, as text, or null.
/datum/bot_scenario/proc/robotic_tells()
	if(!brain)
		return null
	var/list/found = list()
	for(var/tell in forbidden_tells)
		if(LAZYACCESS(brain.telemetry_flags, tell))
			found += "[tell] x[brain.telemetry_flags[tell]]"
	return length(found) ? jointext(found, ", ") : null

/// Whether a turf is in this run's arena, rooms of its own (areas a scenario makes in setup()) and all: get_area() == arena_area misses those.
/datum/bot_scenario/proc/in_arena(turf/T)
	var/list/low = reservation?.bottom_left_coords
	var/list/high = reservation?.top_right_coords
	return T && length(low) && length(high) && T.z == low[3] && T.x >= low[1] && T.x <= high[1] && T.y >= low[2] && T.y <= high[2]

/// A judged run's mobs stop living: they went on breathing, digesting and, with a goal still on, pathing until the server's last run was
/// over - often 200-400 game seconds after a 14 s run, and 40% of a full gym's server time (2026-11-09). Nothing about them is judged or
/// reported after this. They aren't deleted (the bot may still be in start(), and gym bots are never deleted, see release_run()).
/datum/bot_scenario/proc/freeze_arena()
	var/list/mob/living/frozen = list()
	if(bot)
		frozen += bot
	for(var/turf/T as anything in reservation?.reserved_turfs)
		for(var/atom/movable/AM as anything in T)
			if(isliving(AM))
				frozen |= AM
			else if(length(AM.contents)) //in a locker, a sleeper, a cloning pod
				frozen |= AM.GetAllContents(/mob/living)
	for(var/mob/living/L as anything in frozen)
		L.bot_gym_frozen = TRUE
		if(isanimal(L))
			var/mob/living/simple_animal/animal = L
			animal.toggle_ai(AI_OFF)
		if(ishuman(L))
			var/mob/living/carbon/human/H = L
			if(H.bot_brain)
				H.bot_brain.gym_frozen = TRUE
				STOP_PROCESSING(SSprocessing, H.bot_brain)

/// Scenario datums live until every run has finished (the report is written at the end), but a judged run
/// only needs its text and brain. Letting go of its other atoms (arena objects, a scenario's own mouse or
/// assailant) lets anything the bot destroyed be garbage collected - held here, every one was hard-deleted.
/// The bot stays: start() may still be using it, and gym bots are never deleted.
/datum/bot_scenario/proc/release_run()
	// What it listened to is let go of first: emptied below as a list holding atoms, signal_procs lost its cyborg while the cyborg
	// still listed the scenario, and the cyborg's next line ran into it ("bad index" in _SendSignal(), a janitor cyborg's "No harm done.")
	for(var/datum/target as anything in signal_procs?.Copy())
		UnregisterSignal(target, signal_procs[target])
	for(var/varname in vars)
		var/value = vars[varname]
		if(varname != "bot" && isatom(value))
			vars[varname] = null
		else if(islist(value) && varname != "vars" && varname != "markers" && varname != "placed" && varname != "signal_procs") // a scenario's own list of what it made (blobs_at_start): held, every one of them was hard-deleted (2026-11-30)
			var/list/L = value
			for(var/thing in L)
				if(isatom(thing))
					vars[varname] = list()
					break
	markers = list()
	placed = list()

/// No gravity in this arena, whatever else is on its map level: has_gravity() (areas.dm) gives an area with none the gravity of any generator
/// on the level, and in a full gym two other scenarios put one on the arenas' one level. With one on, the zero-g arena had gravity and its bot
/// walked to the goal (4 of the night's 14 full gyms, night 2026-12-05). The floors say no gravity themselves; release_run() lets them go.
/datum/bot_scenario/proc/weightless_arena()
	arena_area.has_gravity = FALSE
	for(var/turf/open/T in arena_area)
		RegisterSignal(T, COMSIG_TURF_HAS_GRAVITY, PROC_REF(no_gravity_here))

/datum/bot_scenario/proc/no_gravity_here(turf/source, atom/asker, list/gravs)
	SIGNAL_HANDLER
	gravs += 0

/// Robotic tells recorded by telemetry (bot_telemetry.dm) during the run, e.g. " [tool_not_in_hand=2]".
/datum/bot_scenario/proc/believability_text()
	if(!brain || !length(brain.telemetry_flags))
		return ""
	var/list/parts = list()
	for(var/flag in brain.telemetry_flags)
		parts += "[flag]=[brain.telemetry_flags[flag]]"
	return "   \[[jointext(parts, " ")]\]"

/datum/bot_scenario/proc/outcome_text()
	switch(result)
		if(BOT_GYM_PASS)
			return expect_success ? "PASS" : "XPASS"
		if(BOT_GYM_FAIL)
			return expect_success ? "FAIL" : "XFAIL"
	return "PENDING"

// ---------------------------------------------------------------------------------------------
// The runner
// ---------------------------------------------------------------------------------------------

/// A 1-tick timer, to see the timers are keeping time (bot_gym_wait_for_timers())
/datum/bot_gym_timer_probe
	var/fired_at = 0

/datum/bot_gym_timer_probe/proc/fire()
	fired_at = world.time

/// Waits till a timer set for the next tick fires in it. Just after the round starts, every timer set fired late together: in a
/// scenario's first 1.6 s, a door's closing, a click's wait and a route search put off a tick all waited till then (a 1-tick timer
/// set at 0 s fired at 1.625 s, one set at 1.2 s at 1.625 s too, and from 2 s on every one 0.1 s after). The old code's walk set
/// off mid-click passed its scenario so: its put-off search came after the click.
/proc/bot_gym_wait_for_timers()
	var/started = world.time
	var/deadline = world.time + 30 SECONDS
	var/on_time = 0
	while(world.time < deadline && on_time < 3)
		var/datum/bot_gym_timer_probe/probe = new
		var/set_at = world.time
		addtimer(CALLBACK(probe, TYPE_PROC_REF(/datum/bot_gym_timer_probe, fire)), 1)
		sleep(3)
		on_time = (probe.fired_at && probe.fired_at - set_at <= 2) ? on_time + 1 : 0
	log_world("BOT GYM: timers keeping time [DisplayTimeText(world.time - started, 0.1)] after the round started")

/// Runs every scenario (optionally filtered by name substring), writes results, then shuts down.
/proc/run_bot_gym(filter, runs = 1)
	GLOB.bot_gym_running = TRUE
	// Headless: nobody is connected, and with sleep_offline on the world pauses - every sleeping
	// proc (this runner, the bots, their timers) would wait forever.
	Master.sleep_offline_after_initializations = FALSE
	world.sleep_offline = FALSE
	runs = clamp(text2num("[runs]") || 1, 1, 50)
	// Bot brains (SSprocessing) and machines (SSmachines: trays, vendors) only fire once a round is
	// under way - RUNLEVELS_DEFAULT leaves out the lobby. Waiting out the lobby countdown froze
	// every bot's own ticking and every machine for the first ~110s of the run.
	GLOB.master_mode = "extended" // data/mode.txt is whatever the last real round left there, and most modes won't start with nobody playing
	SSticker.start_immediately = TRUE
	var/round_deadline = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < round_deadline)
		sleep(1 SECONDS)
	bot_gym_wait_for_timers()
	log_world("BOT GYM: round state [SSticker.current_state], starting scenarios")
	// Each server its own dice (run_bot_gym.sh gives the seed): started in the same second, the servers all had the one seed, BYOND's from the
	// clock, and a scenario repeated over two servers ran the same way on both, every roll alike (night 2026-12-05: 14 runs, 7 identical pairs)
	var/seed = text2num(world.params["bot-gym-seed"])
	if(seed)
		rand_seed(seed)
		log_world("BOT GYM: dice seeded [num2text(seed, 12)]")
	fdel(bot_gym_results_dir()) //a last run's transcripts
	if(world.params["bot-gym-boot-profile"]) //what the boot cost, proc by proc (hippie_prof.dll, on from the profiler's init)
		text2file(SSprofiler.engine == "hippie" ? hippie_prof("dump") : world.Profile(PROFILE_REFRESH, format = "json"), "[bot_gym_results_dir()]boot_profile.json")
	var/profile_scenarios = world.params["bot-gym-profile"] && SSprofiler.engine == "hippie" //what the scenarios cost: profile.json, from here to the end
	if(profile_scenarios)
		hippie_prof("dump", "clear")
	var/list/datum/bot_scenario/active = list()
	var/list/wanted = (filter && filter != "all") ? splittext(filter, "|") : null //"chat|hop" runs both
	for(var/path in subtypesof(/datum/bot_scenario))
		var/datum/bot_scenario/probe = new path
		if(!probe.layout || probe.name == "unnamed") //no name: a parent type, for its children
			continue
		var/named = !wanted
		for(var/bit in wanted)
			if(findtext(probe.name, bit))
				named = TRUE
				break
		if(!named)
			continue
		if((probe.station_wide || probe.ladder_only) && (!filter || filter == "all"))
			continue //it changes what every arena runs under (the alert level), or it's a measure, not a test (the duel ladder): named on its own, not in the suite
		for(var/i in 1 to (probe.station_wide ? 1 : runs))
			var/datum/bot_scenario/S = (i == 1) ? probe : new path
			S.run_index = i
			S.suite_index = length(active) + 1
			active += S
	if(world.params[BOT_GYM_SHARD_PARAMETER])
		active = bot_gym_shard(active, world.params[BOT_GYM_SHARD_PARAMETER])
	// What this server was given, before anything can go wrong: a server that dies or hangs leaves this, and the merge reports its runs as unfinished.
	var/list/planned = list()
	for(var/datum/bot_scenario/S in active)
		planned += list(list("name" = S.name, "run" = S.run_index, "order" = S.suite_index))
	text2file(json_encode(planned), "[bot_gym_results_dir()]planned.json")
	log_world("BOT GYM: running [length(active)] scenario run(s)")
	// Arenas are built one after another, and only then does everything start at once. Asking for all the map space
	// in the same tick had a hundred reservation searches (turf_reservation/Reserve(), a slow first-fit scan that
	// yields on a busy tick) competing: stoplag() doubles its wait each time it wakes to a busy tick, so the
	// unlucky ones backed off for minutes and whole scenarios never got an arena before the deadline - on a server
	// that was by then sitting idle. Roughly one three-pass run in six lost anything from 1 to 28 scenarios.
	var/build_started = world.time
	for(var/datum/bot_scenario/S in active)
		S.prepare()
	log_world("BOT GYM: [length(active)] arena\s built in [(world.time - build_started) / 10]s")
	// A few per tick rather than all in the same one: a hundred bots asking for their first route in the same instant
	// queue for the pathfinder's slots (get_path_to()), and the ones at the back stood for four seconds before
	// taking a step - which the human-pace scenarios rightly fail.
	// Judging starts with the first arena, not after the last one has started: the arenas that started first were
	// left unwatched for their first seconds, and ones whose check has to see something happen (a grenade before it
	// goes, a bomber alive before it goes up) found it already over and failed - three or four of them in most full
	// runs, all passing alone.
	// A station-wide run named by a filter along with others ("turrets:") ran at the same time as them. The AI it makes was aboard for the
	// no-AI turret cases, and they failed on every A/B. Those wait for the rest to finish, and then go one at a time. Each swaps in its own
	// crystal or AI for the station's, and five crystal cases started together went for each other's pumps.
	var/list/datum/bot_scenario/later = list()
	for(var/datum/bot_scenario/S in active)
		if(S.station_wide)
			later += S
	var/started = 0
	var/dispatch_started = world.time
	var/next_judge = world.time + 1 SECONDS
	for(var/datum/bot_scenario/S in active)
		if(S in later)
			continue
		INVOKE_ASYNC(S, TYPE_PROC_REF(/datum/bot_scenario, start))
		if(!(++started % 4))
			sleep(world.tick_lag)
			if(world.time >= next_judge)
				next_judge = world.time + 1 SECONDS
				bot_gym_judge(active)
	log_world("BOT GYM: [length(active)] scenario\s started in [(world.time - dispatch_started) / 10]s")
	// Past the longest time limit with room to judge it: at 10 minutes flat the Ambrosia Gaia capstone (600 s) was cut off at 597 s and
	// reported unfinished, not timed out
	var/longest = 0
	for(var/datum/bot_scenario/S as anything in active)
		longest = max(longest, S.time_limit)
	var/deadline = world.time + max(10 MINUTES, longest + 30 SECONDS)
	var/list/load = list("seconds" = 0, "sum" = 0, "peak" = 0, "over" = 0)
	while(world.time < deadline)
		sleep(1 SECONDS)
		bot_gym_sample_load(load)
		// The hazard map is redrawn by the bots' looks, which a scripted bot stood about doesn't take (bot_brain.dm process()): with only
		// scripted bots on the server a fire's marks stayed after the fire, and routes went round floor that wasn't burning. On the
		// station somebody's always about to (night 2026-12-06).
		if(world.time >= GLOB.bot_hazards_refresh_at)
			bot_refresh_hazards()
		if(length(later))
			if(bot_gym_judge(active - later))
				continue
			var/datum/bot_scenario/station_run = later[1]
			later.Cut(1, 2)
			log_world("BOT GYM: starting a station-wide run, [length(later)] more after it: [station_run.name]")
			INVOKE_ASYNC(station_run, TYPE_PROC_REF(/datum/bot_scenario, start))
			deadline = max(deadline, world.time + station_run.time_limit + 30 SECONDS)
			continue
		if(!bot_gym_judge(active))
			break
	if(profile_scenarios)
		text2file(hippie_prof("dump"), "[bot_gym_results_dir()]profile.json")
	write_bot_gym_results(active, load)
	log_world("BOT GYM: done")
	Master.Shutdown()
	qdel(world)

/// Where results go: data/bot_gym/, or the folder bot-results names (each shard has its own).
/proc/bot_gym_results_dir()
	. = world.params[BOT_SHIFT_RESULTS_PARAMETER] || "data/bot_gym/"
	if(copytext(., -1) != "/")
		. += "/"

/// The runs that part `shard` ("i/n") of the suite gets. Every shard works the same list out alike: longest first, each to the part with the
/// least so far, by how long the scenario took last time (BOT_GYM_TIMES_FILE), or its time limit if it has no time yet. A server takes as
/// long as its slowest scenario plus what all its bots cost a tick, so the long ones are spread first.
/proc/bot_gym_shard(list/datum/bot_scenario/active, shard)
	var/list/bits = splittext("[shard]", "/")
	var/index = text2num(bits[1])
	var/count = length(bits) > 1 ? text2num(bits[2]) : 0
	if(!count || !index || index < 1 || index > count)
		log_world("BOT GYM: bad shard \"[shard]\" (want i/n), running everything")
		return active
	var/list/times
	if(fexists(BOT_GYM_TIMES_FILE))
		// A broken file splits the suite evenly. Its runtime stopped every shard and the whole gym ran nothing (full gym 19).
		try
			times = json_decode(file2text(BOT_GYM_TIMES_FILE))
		catch
			log_world("BOT GYM: [BOT_GYM_TIMES_FILE] doesn't read, splitting without it")
	if(!islist(times))
		times = list()
	var/list/weights = list()
	for(var/datum/bot_scenario/S in active)
		var/seconds = times[S.name]
		weights[S] = isnum(seconds) ? max(seconds, 1) : S.time_limit / 10
	sortTim(weights, /proc/cmp_numeric_dsc, TRUE) //stable, so ties keep the suite's order on every shard
	var/list/loads = list()
	for(var/i in 1 to count)
		loads += 0
	var/list/datum/bot_scenario/mine = list()
	var/total = 0
	for(var/datum/bot_scenario/S as anything in weights)
		var/least = 1
		for(var/i in 2 to count)
			if(loads[i] < loads[least])
				least = i
		loads[least] += weights[S]
		total += weights[S]
		if(least == index)
			mine[S] = TRUE
	log_world("BOT GYM: shard [index] of [count]: [length(mine)] of [length(active)] runs, [round(loads[index])] of [round(total)] game seconds")
	// Back in the suite's order, so arenas are built and started the way an unsplit run does it.
	. = list()
	for(var/datum/bot_scenario/S in active)
		if(mine[S])
			. += S

/// One second's judging of every run whose bot exists (arena build + settle take a few seconds), each on its own:
/// half a dozen checks sleep (up to 3.4 s, the nanosuit witness one), and judged in turn they held up every run after
/// them in the list - the last arenas went unwatched for their first 8 s, and the grenade and superboom runs, whose
/// checks have to see the bomb before it goes, failed together in most full runs. Returns how many are still going.
/proc/bot_gym_judge(list/datum/bot_scenario/active)
	. = 0
	for(var/datum/bot_scenario/S in active)
		if(S.spawned && !S.judging && S.result == BOT_GYM_PENDING)
			INVOKE_ASYNC(S, TYPE_PROC_REF(/datum/bot_scenario, judge))
		if(S.result == BOT_GYM_PENDING)
			.++

/// world.cpu is the share of a tick the server needed. Over 100 it can't keep up, and everything -
/// bots included - runs slow in game time, whether the run is fast-forwarded (admin/timewarp.dm) or not.
/proc/bot_gym_sample_load(list/load)
	load["seconds"]++
	load["sum"] += world.cpu
	load["peak"] = max(load["peak"], world.cpu)
	if(world.cpu > 100)
		load["over"]++

/proc/bot_gym_load_text(list/load)
	. = "Server load averaged [round(load["sum"] / max(load["seconds"], 1))]% of a tick, peak [round(load["peak"])]%, [load["over"]] of [load["seconds"]] seconds over 100%."
	if(load["over"] > load["seconds"] * 0.1)
		. += " The server couldn't keep up, so bots ran slow in game time - timeouts and idle tells in this run may not be their doing."

/proc/write_bot_gym_results(list/datum/bot_scenario/active, list/load)
	var/dir = bot_gym_results_dir() //emptied when the run started
	var/list/json = list()
	var/list/counts = list("PASS" = 0, "FAIL" = 0, "XFAIL" = 0, "XPASS" = 0, "PENDING" = 0)
	var/list/lines = list()
	// A colon in a file name is an NTFS stream, not a file: "locker: take the gloves..." wrote its transcript into a stream of an empty file called "locker".
	var/static/regex/not_for_filenames = regex(@'[\\/:*?"<>|]', "g")
	// When the reserved map level fills up, the rest of the arenas go on another one. Each result says which it ran on,
	// so a failure can be told apart from the level it was on.
	var/list/levels = list()
	for(var/datum/bot_scenario/S in active)
		if(S.reservation)
			levels["[S.reservation.bottom_left_coords[3]]"]++
	var/main_level
	for(var/level in levels)
		if(!main_level || levels[level] > levels[main_level])
			main_level = level
	for(var/datum/bot_scenario/S in active)
		var/outcome = S.outcome_text()
		var/elsewhere = (length(levels) > 1 && S.reservation && "[S.reservation.bottom_left_coords[3]]" != main_level) ? "   \[level [S.reservation.bottom_left_coords[3]]\]" : ""
		counts[outcome]++
		var/seconds = S.end_time ? round((S.end_time - S.start_time) / 10, 0.1) : null
		var/label = "[S.name][S.run_index > 1 ? " #[S.run_index]" : ""]"
		lines += "[pad_bot_gym(outcome, 7)][pad_bot_gym(label, 54)][seconds != null ? "[seconds]s" : ""][S.fail_reason ? "   [S.fail_reason]" : ""][S.believability_text()][elsewhere]"
		json += list(list("name" = S.name, "run" = S.run_index, "outcome" = outcome, "seconds" = seconds, "reason" = S.fail_reason, "desc" = S.desc, "order" = S.suite_index))
		// run_bot_gym.sh's servers write deep in data/bot_gym_work/, where a long scenario name took the path past Windows' 260 characters
		// and the transcript was never written (41 of 395, 2026-11-09): there it's named by its place in the suite, and
		// tools/bot_gym/merge_gym_shards.py gives it its name where the results end up.
		var/file_name = world.params[BOT_SHIFT_RESULTS_PARAMETER] ? "[S.suite_index]" : "[not_for_filenames.Replace(replacetext(S.name, " ", "_"), "")]_[S.run_index]"
		text2file(jointext(S.transcript, "\n"), "[dir]transcripts/[file_name].log")
	var/header = "BOT GYM  [counts["PASS"]] passed, [counts["FAIL"]] failed, [counts["XFAIL"]] expected failures, [counts["XPASS"]] unexpected passes[counts["PENDING"] ? ", [counts["PENDING"]] unfinished" : ""]"
	if(load)
		header += "\n[bot_gym_load_text(load)]"
	if(length(levels) > 1)
		header += "\nWARNING: [length(active) - levels[main_level]] of [length(active)] arenas didn't fit on the reserved map level and were built on an extra one, where results can't be trusted. Run fewer passes at once."
	var/summary = "[header]\n\n[jointext(lines, "\n")]\nFAILED: [counts["FAIL"] + counts["PENDING"]]\n"
	text2file(summary, "[dir]summary.txt")
	text2file(json_encode(json), "[dir]results.json")
	if(load) //for adding up shards (tools/bot_gym/merge_gym_shards.py)
		text2file(json_encode(load + list("levels" = length(levels), "elsewhere" = length(levels) > 1 ? length(active) - levels[main_level] : 0)), "[dir]load.json")
	log_world(summary)

/proc/pad_bot_gym(text, width)
	. = "[text]"
	while(length(.) < width)
		. += " "

// ---------------------------------------------------------------------------------------------
// The default goal: walk to a turf
// ---------------------------------------------------------------------------------------------

/// target preset by the scenario.
/datum/bot_goal/gym_reach

/datum/bot_goal/gym_reach/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/gym_walk())

/datum/bot_strategy/gym_walk/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to())

/datum/bot_strategy/gym_walk/is_feasible(datum/bot_brain/bot)
	return TRUE
