// Bot gym scenarios from the 2026-12-01 bot review, area "core": the brain, goal framework, idle life and between-jobs behaviour.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Strolls: where a crewman's free time takes it (bot_brain.dm wander_area_ok())
// ---------------------------------------------------------------------------------------------
// Batch bm5_ev1: 316 of 472 "can somebody let me out" calls came from bots whose last stroll had taken them into maintenance with no
// maintenance ID, or into another department's staff-only rooms, and a bartender stood 306 s in Port Engineering, a doctor 294 s in
// Xenobiology. The picks are asked directly (pick_local_destination()), as in the cold room scenario (scenarios_fixes1112.dm).

/// Maintenance of the arena's own
/area/maintenance/bm5_core_maint
	name = "Bot Gym maintenance"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/// Engineering of the arena's own
/area/engine/bm5_core_engineering
	name = "Bot Gym engineering"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/datum/bot_scenario/bm5core

/// Moves the tiles with these layout letters into A.
/datum/bot_scenario/bm5core/proc/move_into(area/A, list/chars)
	for(var/char in chars)
		for(var/turf/T as anything in markers[char])
			var/area/old_area = T.loc
			old_area.contents -= T
			A.contents += T
			T.change_area(old_area, A)
	return A

/datum/bot_scenario/bm5core/stroll
	desc = "A room of another kind a few tiles along a one-wide hall (n), the bot's own floor on the near side. Where it would stroll to is asked 80 times (pick_local_destination()): whether any of the picks land in the room is the verdict."
	time_limit = 10 SECONDS
	layout = list(
		"############",
		"#B....nnnn.#",
		"############")
	job = "Bartender"
	/// The room the n tiles are made into, and whether the bot's ID opens it.
	var/room_type = /area/maintenance/bm5_core_maint
	var/list/id_access
	/// FALSE: no stroll may land there. TRUE: it's somewhere this bot may go, so some should.
	var/expect_picks = FALSE
	var/area/room

/datum/bot_scenario/bm5core/stroll/setup()
	room = move_into(new room_type, list("n"))

/datum/bot_scenario/bm5core/stroll/post_spawn()
	if(id_access)
		give_job_id(id_access)

/// No errand: where it would stroll to is the whole test.
/datum/bot_scenario/bm5core/stroll/issue_goal()
	return

/datum/bot_scenario/bm5core/stroll/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/in_room = 0
	for(var/i in 1 to 80)
		var/turf/T = brain.pick_local_destination()
		if(T && get_area(T) == room)
			in_room++
	if(expect_picks)
		if(!in_room)
			fail_reason = "never picked the room to stroll to in 80 tries, though it's somewhere it may go"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(in_room)
		fail_reason = "picked the room to stroll to [in_room] times in 80"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/bm5core/stroll/maintenance_without_id
	name = "stroll: a bartender with no maintenance ID doesn't stroll into maintenance"

/datum/bot_scenario/bm5core/stroll/maintenance_with_id
	name = "stroll: a bartender with a maintenance ID still can"
	id_access = list(ACCESS_MAINT_TUNNELS)
	expect_picks = TRUE

/datum/bot_scenario/bm5core/stroll/other_department
	name = "stroll: a bartender doesn't stroll into Engineering"
	room_type = /area/engine/bm5_core_engineering
	id_access = list(ACCESS_MAINT_TUNNELS, ACCESS_ENGINE)

/datum/bot_scenario/bm5core/stroll/own_department
	name = "stroll: an engineer does"
	job = "Station Engineer"
	room_type = /area/engine/bm5_core_engineering
	id_access = list(ACCESS_ENGINE)
	expect_picks = TRUE

// ---------------------------------------------------------------------------------------------
// The idle record (bot_telemetry.dm): sat for the stretch, not at the instant it ends
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/sat_stretch
	name = "idle record: a bot that sat out a stretch is on record as having sat, though it is on its feet when the stretch ends"
	desc = "Sat in a chair for the best part of a minute with nothing to do (a break, a desk), then up and away. idle_scan.py read the chair and the hangout from the moment the stretch closed, and put every desk sitting that ended in a new goal down as 'visit_department stood 273 s', 'have_drink stood 262 s' and the like (batch bm5_ev1: the longest 'freezes' of the batch were a Captain and a Cargo Technician sat at their desks). The record is read off the brain: telemetry_idle_sat and telemetry_idle_why."
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B.h..#",
		"#######")
	var/stage = 0

/datum/bot_scenario/bm5core/sat_stretch/setup()
	new /obj/structure/chair(first_marker("h"))

/datum/bot_scenario/bm5core/sat_stretch/post_spawn()
	var/obj/structure/chair/chair = locate() in first_marker("h")
	bot.forceMove(get_turf(chair))
	chair.buckle_mob(bot, TRUE)
	brain.hangout_until = world.time + 1 MINUTES

/// Nothing to do: it just sits.
/datum/bot_scenario/bm5core/sat_stretch/issue_goal()
	return

/datum/bot_scenario/bm5core/sat_stretch/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 7 SECONDS)
		return BOT_GYM_PENDING
	// Reached by name, so the build without the record compiles (a var that isn't there is a runtime to read, hence the "in")
	var/sat = ("telemetry_idle_sat" in brain.vars) ? brain.vars["telemetry_idle_sat"] : null
	var/why = ("telemetry_idle_why" in brain.vars) ? brain.vars["telemetry_idle_why"] : null
	if(!stage)
		if(!sat || why != "hangout")
			fail_reason = "sat still in a chair for seven seconds and the idle record has sat=[sat] why=[why]"
			return BOT_GYM_FAIL
		bot.buckled?.unbuckle_mob(bot, TRUE)
		step(bot, EAST)
		stage = 1
		return BOT_GYM_PENDING
	// It walked off: the stretch is written and the next one starts clean
	if(brain.telemetry_idle_since || sat)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/bm5core/sat_stretch/then_goal
	name = "idle record: a stretch sat out and ended by a new goal is on record as the sit, not as the goal that ended it"
	desc = "Sat in a chair for the best part of a minute, then a goal to walk somewhere. The idle event was written with the goal, state and pursuit the bot had when the stretch closed, so a desk sitting that ended in a round was 'job_round, follow pursuit, 256 s idle at a hangout' (batch bm5_ev1, idle_scan.py: the third lead of the review). It carries what the bot was doing through the stretch."
	layout = list(
		"###########",
		"#B.h.....G#",
		"###########")
	/// The idle record that was last written when the goal was given: the one that shows up after it is the stretch's.
	var/list/before_record

/datum/bot_scenario/bm5core/sat_stretch/then_goal/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 7 SECONDS)
		return BOT_GYM_PENDING
	if(!stage)
		before_record = ("telemetry_last_idle" in brain.vars) ? brain.vars["telemetry_last_idle"] : null
		bot.buckled?.unbuckle_mob(bot, TRUE)
		brain.assign_goal(new /datum/bot_goal/walk_up_to(first_marker("G")))
		stage = 1
		return BOT_GYM_PENDING
	var/list/record = ("telemetry_last_idle" in brain.vars) ? brain.vars["telemetry_last_idle"] : null
	if(!record || record == before_record)
		if(world.time < start_time + 17 SECONDS)
			return BOT_GYM_PENDING
		fail_reason = "no idle event written for the stretch it sat out"
		return BOT_GYM_FAIL
	if(record["dur"] < 50 || record["g"] || record["st"] != BOT_STATE_WANDER || !record["sit"])
		fail_reason = "sat for [record["dur"] / 10] s, then walked off on a goal, and the idle record says goal=[record["g"]] state=[record["st"]] pursuit=[record["pk"]] sit=[record["sit"]]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/bm5core/sat_stretch/in_goal
	name = "idle record: a bot stood still on a goal is on record as being on that goal"
	desc = "The control for the sat-out stretch: given a walk and told to stay put for eight seconds, then let go. The idle record has to name the goal, or idle_scan.py could no longer find a bot frozen in one."
	layout = list(
		"###########",
		"#B.......G#",
		"###########")

/// No chair: this one is on its feet.
/datum/bot_scenario/bm5core/sat_stretch/in_goal/setup()
	return

/datum/bot_scenario/bm5core/sat_stretch/in_goal/post_spawn()
	return

/datum/bot_scenario/bm5core/sat_stretch/in_goal/issue_goal()
	brain.gym_scripted = FALSE
	brain.stand_still_until = world.time + 8 SECONDS
	brain.assign_goal(new /datum/bot_goal/walk_up_to(first_marker("G")))

/datum/bot_scenario/bm5core/sat_stretch/in_goal/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/record = ("telemetry_last_idle" in brain.vars) ? brain.vars["telemetry_last_idle"] : null
	if(!record || record["dur"] < 50)
		if(world.time < start_time + 18 SECONDS)
			return BOT_GYM_PENDING
		fail_reason = "told to stay put for eight seconds on a walk and no idle event of that length was written"
		return BOT_GYM_FAIL
	if(record["g"] != "walk_up_to" || record["st"] != BOT_STATE_GOAL)
		fail_reason = "stood still for [record["dur"] / 10] s on a goal, and the idle record says goal=[record["g"]] state=[record["st"]] pursuit=[record["pk"]]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// The night's full gyms (night 2026-12-06): in the crowd the watch noted the bot shut in a small room 4 s into the stretch, the note counted
// as the bot doing something, and the stretch was written as 4.2 s.
/datum/bot_scenario/bm5core/sat_stretch/in_goal/watched
	name = "idle record: a bot stood still on a goal while the watch notes something about it is still on record as standing still"
	desc = "As the control above, with the watch (bot_watch.dm) raising and clearing a flag on the bot four seconds into the stretch. A watcher's note isn't the bot doing anything: the stretch runs on."
	var/noted = FALSE
	var/issued = FALSE

/// Once: given again when the walk's over, the second stand had no note in it and passed on the build before the fix as well.
/datum/bot_scenario/bm5core/sat_stretch/in_goal/watched/issue_goal()
	if(issued)
		return
	issued = TRUE
	..()

/datum/bot_scenario/bm5core/sat_stretch/in_goal/watched/check()
	if(!noted && world.time >= start_time + 4 SECONDS)
		noted = TRUE
		var/datum/bot_watch_case/C = new
		C.rule = new /datum/bot_watch_rule
		C.subject = WEAKREF(bot)
		C.brain = WEAKREF(brain)
		C.detail = "the gym's note"
		GLOB.bot_watch.raise(C)
		GLOB.bot_watch.clear(C)
		log_line("the watch raised and cleared a flag on the bot")
	return ..()

// ---------------------------------------------------------------------------------------------
// The Virologist's word with somebody ill (goals/quiet_jobs.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/sick_word
	name = "virologist: somebody ill is told so once, not again every half minute"
	desc = "Somebody with a visible flu stood in the Virologist's sight for the whole run, and the duty that looks for the sick asked a dozen times (a real one looks every 30-60 s and had no memory of whom it had told). It tells them once."
	job = "Virologist"
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B..P.#",
		"#######")
	var/mob/living/carbon/human/patient
	var/asks = 0

/datum/bot_scenario/bm5core/sick_word/post_spawn()
	patient = stand_in(first_marker("P"), "Pat Patient")
	patient.ForceContractDisease(new /datum/disease/advance/flu, FALSE, TRUE)

/// Nothing to do but look: the duty is asked by hand, once a second, as handle_wander() would ask it half a minute apart.
/datum/bot_scenario/bm5core/sick_word/issue_goal()
	return

/datum/bot_scenario/bm5core/sick_word/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_duty/duty = bot_duty_of(/datum/bot_duty/virologist)
	if(asks < 10)
		duty.try_start(brain)
		asks++
		return BOT_GYM_PENDING
	var/told = 0
	for(var/line in transcript)
		if(findtext(line, "noticed [patient.real_name] has"))
			told++
	if(told != 1)
		fail_reason = "told the patient they were ill [told] times in [asks] looks"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// The armory's shutters (bot_departments.dm panel_wanting_attention())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/panel/armory_routine
	name = "dept: the Warden shuts the armory's shutters once as routine, not again every minute and a half"
	desc = "Batch bm5_ev1: the armory's one button is inside, so every routine shut was a Warden's trip in, the shutters down behind it and a trip out by the same button, again after 90 s, for ten minutes (run3 Ollie Strand: 77 shuts and 43 opens of 'Door Shutters' across the 12 shifts). Here the shutters are shut by the Warden's routine, and put back open by hand as an officer arming up would, and not shut again for the 150 s that follow."
	job = "Warden"
	time_limit = 240 SECONDS
	var/stage = 0
	var/reopened_at = 0

/datum/bot_scenario/duty/panel/armory_routine/post_spawn()
	..()
	arena_area.department = "security"
	var/area/armory = new /area/ai_monitored/security/armory
	for(var/turf/T as anything in markers["p"])
		var/area/old_area = T.loc
		old_area.contents -= T
		armory.contents += T
		T.change_area(old_area, armory)

/datum/bot_scenario/duty/panel/armory_routine/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/poddoor/D = first_placed("p")
	if(QDELETED(D))
		fail_reason = "the shutters are gone"
		return BOT_GYM_FAIL
	if(!stage)
		// Shut, and the Warden done with it: its press step looks again after the press, and shutters opened in that look are pressed
		// again, as a player does whose press didn't take (a loaded server's full gym: opened at 3.1 s, its own one shut done at 5.8 s)
		if(D.density && !D.operating && !istype(brain.current_goal, /datum/bot_goal/work_panel))
			stage = 1
			reopened_at = world.time
			log_line("shut as routine: opened again by hand")
			INVOKE_ASYNC(D, TYPE_PROC_REF(/obj/machinery/door, open))
		return BOT_GYM_PENDING
	if(world.time < reopened_at + 3 SECONDS)
		return BOT_GYM_PENDING
	if(D.density || D.operating)
		fail_reason = "shut the armory's shutters again [round((world.time - reopened_at) / 10)] s after the first routine shut"
		return BOT_GYM_FAIL
	return world.time > reopened_at + 150 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// What's a meal (goals/eat_and_drink.dm is_edible_now())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/meal_choice
	name = "meal: nobody sets off to eat raw pastry, butter or raw bacon off the counter, and a steak and a bag of chips are food"
	desc = "Batch bm5_ev1: 18 raw pastry bases, a stick of butter, raw bacon, raw carp and spider eggs were walked over to and eaten as a bot's meal, off the kitchen's counters, where the cook leaves what it's cooking with. The judgement is asked of the brain directly."
	time_limit = 6 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/bm5core/meal_choice/issue_goal()
	return

/datum/bot_scenario/bm5core/meal_choice/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/here = get_turf(bot)
	var/list/raw = list(/obj/item/reagent_containers/food/snacks/rawpastrybase, /obj/item/reagent_containers/food/snacks/butter,
		/obj/item/reagent_containers/food/snacks/meat/rawbacon, /obj/item/reagent_containers/food/snacks/carpmeat,
		/obj/item/reagent_containers/food/snacks/spidereggs, /obj/item/reagent_containers/food/snacks/cakebatter)
	for(var/path in raw)
		var/obj/item/reagent_containers/food/snacks/F = new path(here)
		var/edible = brain.is_edible_now(F)
		qdel(F)
		if(edible)
			fail_reason = "[path] counts as a meal"
			return BOT_GYM_FAIL
	for(var/path in list(/obj/item/reagent_containers/food/snacks/meat/steak/plain, /obj/item/reagent_containers/food/snacks/chips, /obj/item/reagent_containers/food/snacks/cheesewedge))
		var/obj/item/reagent_containers/food/snacks/F = new path(here)
		var/edible = brain.is_edible_now(F)
		qdel(F)
		if(!edible)
			fail_reason = "[path] doesn't count as a meal"
			return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A bad mutation with no pill to be had (goals/self_heal.dm try_cure_mutation())
// ---------------------------------------------------------------------------------------------

/// Medbay of the arena's own
/area/medical/bm5_core_medbay
	name = "Bot Gym medbay"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/datum/bot_scenario/bm5core/mutation_trips
	name = "mutation: a bad mutation and no pill to be had, it goes to Medbay once and then asks, not back again every few seconds"
	desc = "Batch bm5_ev1 run5, Robin Castellanos (Assistant): 'a bad mutation, and no mutadone of my own to get - off to Medbay', 39 times in ten minutes. The duty looks every 2-4 s, and what took it out of Medbay again (an ordinary stroll) sent it straight back. Here the duty is asked twice, with the bot put back outside Medbay between the two: the second ask isn't another trip."
	time_limit = 10 SECONDS
	layout = list(
		"#########",
		"#B.....nn#",
		"#########")
	var/stage = 0

/datum/bot_scenario/bm5core/mutation_trips/setup()
	move_into(new /area/medical/bm5_core_medbay, list("n"))

/datum/bot_scenario/bm5core/mutation_trips/post_spawn()
	bot.dna.add_mutation(/datum/mutation/human/deaf, MUT_NORMAL)
	brain.gym_medbay_spot = first_marker("n")

/// Asked by hand in check(): nothing to set going.
/datum/bot_scenario/bm5core/mutation_trips/issue_goal()
	return

/datum/bot_scenario/bm5core/mutation_trips/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!stage)
		brain.try_cure_mutation()
		if(!istype(brain.current_goal, /datum/bot_goal/walk_up_to))
			fail_reason = "the first ask didn't send it to Medbay (goal [brain.current_goal ? brain.current_goal.type : "none"])"
			return BOT_GYM_FAIL
		stage = 1
		brain.drop_goals("walked out again")
		return BOT_GYM_PENDING
	if(world.time < start_time + 3 SECONDS)
		return BOT_GYM_PENDING
	brain.try_cure_mutation()
	if(istype(brain.current_goal, /datum/bot_goal/walk_up_to))
		fail_reason = "set off for Medbay a second time inside five minutes"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Taking something in hand that isn't an item (goals/take_item.dm take_in_hand())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/take_a_locker
	name = "take in hand: a locker as the thing to take is turned down, not thrown on put_in_hands()"
	desc = "Batch bm5_ev1 runs 4 and 8: a take_in_hand step whose target was the Research Director's locker (an obj, not an item) ran put_in_hands() on it and threw 'undefined proc or verb /obj/structure/closet/secure_closet/RD/dropped()', twice. The brain's own call is made with a locker beside it."
	time_limit = 6 SECONDS
	layout = list(
		"#####",
		"#BL.#",
		"#####")

/datum/bot_scenario/bm5core/take_a_locker/issue_goal()
	return

/datum/bot_scenario/bm5core/take_a_locker/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/closet/locker = first_placed("L")
	var/took = TRUE
	var/threw = FALSE
	try
		took = brain.take_in_hand(locker)
	catch
		threw = TRUE
	if(threw)
		fail_reason = "take_in_hand() threw on a locker"
		return BOT_GYM_FAIL
	if(took || (locker in bot.held_items))
		fail_reason = "took a locker in hand"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Doors onto space with a doorway among them (bot_departments.dm panel_opinion())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/panel/space_doorway
	name = "dept: a keen bot doesn't shut as good practice a blast door in a doorway, with space beyond it, and the button inside"
	desc = "Batch bm5_ev1: the Bridge's 'Bridge Blast Door Control' works the window shutters onto space and the shutters across the corridor ends, so it counted as 'doors onto space, kept shut as good practice' and a keen bot shut it with the Bridge's staff inside and its own button inside as well: 81 closes in 12 shifts, the first within two minutes of the start, and the main source of the batch's 473 'can somebody let me out' calls. No threat anywhere here: a department isn't shut for a doorway it has nobody to keep out of."
	time_limit = 70 SECONDS
	layout = list(
		"#########",
		"#B.....b#",
		"#.......#",
		"####p####",
		"####S####",
		"#########")

	/// An airlock under the blast door, as on the station: open floor there let the room's air out onto the space tile, and the bot,
	/// shut in with no tank, suffocated at 59 s of the 60 in 2 of the night's full gyms (night 2026-12-06)
	var/doorway_airlock = TRUE

/datum/bot_scenario/duty/panel/space_doorway/build_tile(turf/T, char)
	. = ..()
	if(char == "p" && doorway_airlock)
		place(char, new /obj/machinery/door/airlock/external(T)) //after the blast door: first_placed("p") is still that

/datum/bot_scenario/duty/panel/space_doorway/post_spawn()
	..()
	brain.strictness = 0.9

/datum/bot_scenario/duty/panel/space_doorway/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/poddoor/D = first_placed("p")
	if(D.density || D.operating)
		fail_reason = "shut a blast door standing in a doorway as good practice, with nobody to keep out"
		return BOT_GYM_FAIL
	return world.time > start_time + 60 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/panel/space_doorway/window
	name = "dept: a keen bot still shuts the shutters over a window onto space as good practice"
	desc = "The same panel with a window under the blast door instead of a doorway: nobody's shut in by it, so the old rule stands."
	time_limit = 70 SECONDS
	doorway_airlock = FALSE

/datum/bot_scenario/duty/panel/space_doorway/window/build_tile(turf/T, char)
	..()
	if(char == "p")
		place(char, new /obj/structure/window/fulltile(T))

/datum/bot_scenario/duty/panel/space_doorway/window/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/poddoor/D = first_placed("p")
	return D.density && !D.operating ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Signs of life while seated (bot_brain.dm sit_fidget())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/sat_still
	name = "seated: a bot sat out a long sit yawns, sighs or looks about now and then, not a silent minute"
	desc = "Batch bm5_ev1's longest stand-stills were bots sat at a desk (a Captain 233 s, a Cargo Technician 273 s), and a seated bot did nothing a watcher would see for all of it. It's asked what a tick of handle_wander() does while it sits, a minute's worth, and has to have made its idle emote (next_emote_time moved) at least once."
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B.h..#",
		"#######")

/datum/bot_scenario/bm5core/sat_still/setup()
	new /obj/structure/chair(first_marker("h"))

/datum/bot_scenario/bm5core/sat_still/post_spawn()
	var/obj/structure/chair/chair = locate() in first_marker("h")
	bot.forceMove(get_turf(chair))
	chair.buckle_mob(bot, TRUE)
	brain.hangout_until = world.time + 5 MINUTES
	if("gym_sits_fidget" in brain.vars) //by name: the build without it compiles
		brain.vars["gym_sits_fidget"] = TRUE
	brain.next_emote_time = 0

/datum/bot_scenario/bm5core/sat_still/issue_goal()
	return

/datum/bot_scenario/bm5core/sat_still/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot.buckled)
		fail_reason = "got up"
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS)
		return BOT_GYM_PENDING
	for(var/i in 1 to 30) //thirty of its two-second ticks
		brain.handle_wander()
	if(brain.next_emote_time <= 0)
		fail_reason = "sat through thirty ticks without a yawn, a sigh or a look"
		return BOT_GYM_FAIL
	if(!bot.buckled)
		fail_reason = "got up out of its seat"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A rest that grows (bot_goals.dm grown_rest(), note_give_up())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/growing_rest
	name = "give-ups: a goal that keeps failing is left alone for longer each time, and a success starts it over"
	desc = "The framework's rest was always five minutes (BOT_GIVE_UP_REST), and the captain's-ID retry a minute or two, however long it had been failing: acquire_captains_id was tried again all shift with the captain alive, and chemists, emitters and steal objectives each grew a rest of their own. Four failures in a row on one target put it to rest for five minutes; four more after that for ten, then twenty; a success forgets it. The brain's note_give_up() and goal_succeeded() are called directly."
	time_limit = 6 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/bm5core/growing_rest/issue_goal()
	return

/// Four failures of one goal on one target, and how long the rest that follows is, in minutes.
/datum/bot_scenario/bm5core/growing_rest/proc/rest_after_four()
	var/datum/bot_goal/walk_up_to/G = new(first_marker("B"))
	G.target = first_marker("B")
	for(var/i in 1 to 4)
		brain.note_give_up(G)
	var/key = G.give_up_key()
	var/rest = LAZYACCESS(brain.give_up_rests, key) - world.time
	brain.give_up_rests = null //served
	return round(rest / (1 MINUTES))

/datum/bot_scenario/bm5core/growing_rest/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/first = rest_after_four()
	var/second = rest_after_four()
	var/third = rest_after_four()
	if(first != 5 || second != 10 || third != 20)
		fail_reason = "the rests after the first, second and third four failures were [first], [second] and [third] minutes, not 5, 10 and 20"
		return BOT_GYM_FAIL
	// a success starts it over
	var/datum/bot_goal/walk_up_to/G = new(first_marker("B"))
	G.target = first_marker("B")
	brain.current_goal = G
	brain.state = BOT_STATE_GOAL
	brain.goal_succeeded()
	var/after_success = rest_after_four()
	if(after_success != 5)
		fail_reason = "after a success the next rest was [after_success] minutes, not 5"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/bm5core/growing_rest/captains_id
	name = "give-ups: the captain's-ID retry waits longer after each give-up"
	desc = "handle_wander() tries acquire_captains_id again when goal_giveup_time has passed, which was set a minute or two on from every give-up, all shift (batch bm5_ev1: the antags agent saw it tried again all shift with the captain alive). It's a minute or two after the first give-up, double that after the second, double again after the third."

/datum/bot_scenario/bm5core/growing_rest/captains_id/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/waits = list()
	for(var/i in 1 to 3)
		var/datum/bot_goal/acquire_captains_id/G = new
		G.target = first_marker("B")
		brain.current_goal = G
		brain.state = BOT_STATE_GOAL
		brain.give_up_goal()
		waits += brain.goal_giveup_time - world.time
	if(waits[1] < 600 || waits[1] > 1200 || waits[2] < 1200 || waits[2] > 2400 || waits[3] < 2400 || waits[3] > 4800)
		fail_reason = "the waits after three give-ups were [waits[1]], [waits[2]] and [waits[3]] ds, not 60-120 s, 2-4 min and 4-8 min"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Shoes for a body that can't wear them (goals/own_upkeep.dm can_wear_shoes())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/finds_shoes/digitigrade
	name = "barefoot: a bot whose legs take no shoes doesn't go for a pair"
	desc = "Batch bm5_ev1 run12, Nico Faulkner: 'barefoot: off to find some shoes' 31 times in a shift. Species.dm turns shoes down on digitigrade legs (and on a species that has the slot in no_equip), the pair came back in a hand unworn, tidy_hands() left it on the floor as clothing it wasn't wearing, and the duty fetched it again. A pair is on the floor here, and a bot that couldn't wear it doesn't go for it."
	time_limit = 20 SECONDS

/datum/bot_scenario/duty/finds_shoes/digitigrade/post_spawn()
	..()
	bot.dna.species.species_traits |= DIGITIGRADE

/datum/bot_scenario/duty/finds_shoes/digitigrade/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("barefoot: off to find some shoes"))
		fail_reason = "set off for a pair of shoes with legs that can't wear them"
		return BOT_GYM_FAIL
	return world.time > start_time + 12 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/finds_shoes/tidying_hands
	name = "barefoot: a bot that tidies its hands between jobs still ends up with the shoes on its feet"
	desc = "The same pair on the floor, with tidy_hands() running between jobs as it does in a round: the shoes go on, and are not carried about to be left on the floor."
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/finds_shoes/tidying_hands/post_spawn()
	..()
	brain.gym_tidies_hands = TRUE

/datum/bot_scenario/duty/finds_shoes/tidying_hands/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.shoes)
		return world.time > start_time + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// What counts as a flashlight (bot_knowledge.dm bot_counts_as())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/flashlight_kinds
	name = "stocking up: a desk lamp or a flare isn't the flashlight a bot goes for, a flashlight and a seclite are"
	desc = "Batch bm5_ev1: stocking up for a flashlight (powergamers, hunters, the paranoid) went for the nearest thing the game files under /obj/item/flashlight, a desk lamp: 159 picked up in 12 shifts and 104 'no room for the desk lamp - leaving it here' (tidy_hands() doesn't carry one), the kit still short."
	time_limit = 5 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/bm5core/flashlight_kinds/issue_goal()
	return

/datum/bot_scenario/bm5core/flashlight_kinds/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/path in list(/obj/item/flashlight/lamp, /obj/item/flashlight/lamp/green, /obj/item/flashlight/flare, /obj/item/flashlight/pen))
		if(bot_counts_as(path, /obj/item/flashlight))
			fail_reason = "[path] counts as a flashlight"
			return BOT_GYM_FAIL
	for(var/path in list(/obj/item/flashlight, /obj/item/flashlight/seclite))
		if(!bot_counts_as(path, /obj/item/flashlight))
			fail_reason = "[path] doesn't count as a flashlight"
			return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Kit for a slot that's taken (bot_playstyles.dm kit_slot_taken())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/stock_up
	name = "stocking up: a powergamer wearing a mask and a belt doesn't go for a gas mask or a toolbelt"
	desc = "Batch bm5_ev1: 'no room for the gas mask' 55 times and 'the toolbelt' 42, the kit's fetch of something that would be worn, for a slot that was taken, left on the floor by tidy_hands() and fetched again after the kit rest. The powergamer's kit is gloves, a utility belt, a crowbar, a flashlight, a gas mask, a first-aid kit and a flash: it carries everything but the belt and the mask, and wears a security belt and a breath mask. A toolbelt and a gas mask are on the floor."
	time_limit = 6 SECONDS
	layout = list(
		"#######",
		"#B.tk.#",
		"#######")
	/// The kit is put on the bot by the scenario, which is what the equip tells are about
	forbidden_tells = list()
	/// Whether the slots are taken: the control has them empty, and goes for the belt.
	var/slots_taken = TRUE

/datum/bot_scenario/bm5core/stock_up/setup()
	new /obj/item/storage/belt/utility(first_marker("t"))
	new /obj/item/clothing/mask/gas(first_marker("k"))

/datum/bot_scenario/bm5core/stock_up/post_spawn()
	brain.set_playstyle(BOT_STYLE_POWERGAMER)
	brain.being_issued_kit = TRUE //the scenario dresses it: not the bot's own equip (equip_without_holding)
	bot.equip_to_slot_or_del(new /obj/item/clothing/gloves/color/yellow, ITEM_SLOT_GLOVES)
	for(var/path in list(/obj/item/crowbar, /obj/item/flashlight, /obj/item/storage/firstaid/regular, /obj/item/assembly/flash/handheld))
		new path(bot.back)
	if(slots_taken)
		bot.equip_to_slot_or_del(new /obj/item/storage/belt/security, ITEM_SLOT_BELT)
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath, ITEM_SLOT_MASK)
	brain.being_issued_kit = FALSE

/datum/bot_scenario/bm5core/stock_up/issue_goal()
	return

/datum/bot_scenario/bm5core/stock_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_duty/duty = bot_duty_of(/datum/bot_duty/stock_up)
	var/started = duty.try_start(brain)
	if(slots_taken)
		if(started)
			fail_reason = "set off after kit for a slot that's taken ([brain.current_goal?.type])"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(!started)
		fail_reason = "stocking up didn't start with the slots free"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/bm5core/stock_up/slots_free
	name = "stocking up: the same powergamer with no belt and no mask on goes for the toolbelt"
	slots_taken = FALSE

// ---------------------------------------------------------------------------------------------
// A stroll that couldn't be got to (bot_brain.dm on_pursuit_finished())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/stroll_failed
	name = "stroll: a spot it can't get to in the room it's standing in doesn't write the room off, one in another room does"
	desc = "Batch bm5_ev1: 15,484 of 39,345 strolls couldn't be got to, and each wrote its whole area off for 3-6 minutes (failed_areas), including the room the bot was standing in when the spot was a tile behind a counter. Its stroll's end is reported to the brain, once for a spot in its own room, once for a spot in another."
	time_limit = 6 SECONDS
	layout = list(
		"#########",
		"#B...nnn#",
		"#########")

/datum/bot_scenario/bm5core/stroll_failed/setup()
	move_into(new /area/maintenance/bm5_core_maint, list("n"))

/datum/bot_scenario/bm5core/stroll_failed/issue_goal()
	return

/datum/bot_scenario/bm5core/stroll_failed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/near = get_step(get_turf(bot), EAST)
	brain.on_pursuit_finished("wander", near, FALSE)
	if(LAZYACCESS(brain.failed_areas, get_area(near)))
		fail_reason = "wrote off the room it's standing in for one spot in it it couldn't reach"
		return BOT_GYM_FAIL
	var/turf/far = first_marker("n")
	brain.stop_pursuit()
	brain.on_pursuit_finished("wander", far, FALSE)
	if(!LAZYACCESS(brain.failed_areas, get_area(far)))
		fail_reason = "didn't write off another room it couldn't get to"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Routes through doors the ID doesn't open (bot_doors.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/windoor_open
	name = "route: a windoor stood open that the bot's ID doesn't open is no way through for a lawful errand"
	desc = "The bar's counter gate is open for a few seconds each time somebody goes through it, and a route planned in one of them went through it: the walk ended at the door, shut by then, with 'won't open for me' (batch bm5_ev1: ten refusals on drinks and meals at the gate, named after the bar's sign). An airlock stood open has had that rule for a long time (pathing_no_tailgating); a windoor hadn't. The check is can_walk_lawfully_to(), which every everyday errand asks first. The big room on the bot's side keeps it from counting as shut in."
	job = "Assistant"
	time_limit = 15 SECONDS
	layout = list(
		"###############",
		"#B.........#..#",
		"#..........#..#",
		"#..........#..#",
		"#..........o.G#",
		"#..........#..#",
		"#..........#..#",
		"#..........#..#",
		"###############")
	/// Whether the windoor wants an access the bot hasn't got, and whether it's stood open or shut.
	var/needs_access = TRUE
	var/stood_open = TRUE
	/// What the check should say about a way to the far side.
	var/expect_way = FALSE
	var/obj/machinery/door/window/windoor

/datum/bot_scenario/bm5core/windoor_open/setup()
	windoor = new(first_marker("o"))
	windoor.setDir(WEST) //faces the bot: stepping on to its tile crosses the glass
	if(needs_access)
		windoor.req_access = list(ACCESS_CAPTAIN)
	place("o", windoor)

/datum/bot_scenario/bm5core/windoor_open/post_spawn()
	if(stood_open)
		INVOKE_ASYNC(windoor, TYPE_PROC_REF(/obj/machinery/door, open))

/// Nothing to do: the check asks the route question by hand.
/datum/bot_scenario/bm5core/windoor_open/issue_goal()
	return

/datum/bot_scenario/bm5core/windoor_open/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS)
		return BOT_GYM_PENDING
	if(stood_open && windoor.density)
		fail_reason = "the windoor never opened, so the scenario didn't test anything"
		return BOT_GYM_FAIL
	if(brain.is_shut_in())
		fail_reason = "the bot counts as shut in, where an open door is a way out whoever's it is"
		return BOT_GYM_FAIL
	var/way = !!brain.can_walk_lawfully_to(first_marker("G"))
	if(way != expect_way)
		fail_reason = "[stood_open ? "stood open" : "shut"], [needs_access ? "an access it hasn't got" : "no access wanted"]: a lawful way to the far side is [way ? "found" : "not found"], should be [expect_way ? "found" : "not found"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/bm5core/windoor_open/its_own_access
	name = "route: a windoor stood open that wants no access at all is a way through"
	needs_access = FALSE
	expect_way = TRUE

/datum/bot_scenario/bm5core/windoor_open/shut
	name = "route: a windoor shut that the bot's ID doesn't open is no way through"
	stood_open = FALSE

/datum/bot_scenario/bm5core/let_out
	name = "route: a bot let out of where it was shut in is no longer counted as shut in"
	desc = "A wide look at whether a bot is shut in is kept for 70 seconds, and it was kept after the bot had been let out: run12 of batch bm5_ev1, Wren Gallagher, called to be let out of Port Maintenance, was let out, set off for a snack at once, and her route went through a door the theatre staff had left open ('Theatre Stage won't open for me' at the door). The look says where it was measured; out of those tiles it says nothing."
	time_limit = 15 SECONDS
	layout = list(
		"##############",
		"#B.#.........#",
		"####.........#",
		"#............#",
		"#............#",
		"#...........G#",
		"#............#",
		"#............#",
		"##############")
	var/stage = 0

/datum/bot_scenario/bm5core/let_out/issue_goal()
	return

/datum/bot_scenario/bm5core/let_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 2 SECONDS)
		return BOT_GYM_PENDING
	if(!stage)
		if(!brain.is_shut_in(TRUE))
			fail_reason = "a bot sealed in two tiles isn't counted as shut in, so the scenario didn't test anything"
			return BOT_GYM_FAIL
		bot.forceMove(first_marker("G")) //let out
		stage = 1
		return BOT_GYM_PENDING
	if(brain.is_shut_in())
		fail_reason = "let out into a big room, and still counted as shut in"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/panel/lockdown/seen_again
	name = "dept: doors shut for a threat stay shut when it's lost to sight for two minutes and then about again"
	desc = "Batch bm5_ev1 runs 2, 6, 8, 10 and 12: the Council Chamber's blast doors were shut for a wanted person and, a hundred seconds on, opened by somebody who counted the sighting as two minutes old, then shut again by the next sighting, five seconds or a minute later, all shift (run12: shut 709.8, opened 714.9, shut 809.7, opened 964.4, shut 1143.2, opened 1255.7, shut 1260.8). Here the sighting is made two minutes old a moment after the doors go down and the threat is out of sight behind them: they stay shut for the minute and a half the doors are left alone and the half minute after, and open once it hasn't been heard of for five minutes."
	time_limit = 200 SECONDS
	var/phase = 0
	var/shut_at = 0

/datum/bot_scenario/duty/panel/lockdown/seen_again/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/poddoor/D = first_placed("p")
	var/datum/bot_wanted/W = GLOB.bot_security_wanted[WEAKREF(threat)]
	if(!W)
		fail_reason = "the threat went off the wanted list"
		return BOT_GYM_FAIL
	switch(phase)
		if(0)
			if(D.density && !D.operating)
				phase = 1
				shut_at = world.time
				threat.forceMove(get_step(first_marker("p"), SOUTH)) //out of its sight, behind the doors it has just shut
				W.last_seen_at = world.time - 2 MINUTES - 10 SECONDS //lost to sight, as far as the doors' memory goes
			return BOT_GYM_PENDING
		if(1)
			if(!D.density && !D.operating)
				fail_reason = "opened the doors [round((world.time - shut_at) / 10)] s after shutting them, for a threat last seen two minutes and ten seconds before and not heard of since"
				return BOT_GYM_FAIL
			if(world.time < shut_at + 110 SECONDS)
				return BOT_GYM_PENDING
			W.last_seen_at = world.time - 5 MINUTES //gone for good
			phase = 2
			return BOT_GYM_PENDING
	return !D.density && !D.operating ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// How far a stroll goes (bot_brain.dm pick_poi_destination())
// ---------------------------------------------------------------------------------------------

/// One of a row of rooms to stroll between
/area/bm5_core_room
	name = "Bot Gym room"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/datum/bot_scenario/bm5core/stroll_far
	name = "stroll: the rooms it picks to stroll to are the nearer ones more often, and the far ones still come up"
	desc = "The Turing judge's top walking tell is the length of a bot's walks (a bot's moves run 4.25 s on the median, the player's 2.5 s), and the area strolls were as far as the room picked at random: 49 tiles on the median once out of the room, 44% of them over 50 tiles (batch bm5_ev1, 18,672). Seven rooms in a row, the bot in the first, and pick_poi_destination() asked 600 times: the average distance of the picks against the average of the rooms (what picking a room at random gives), with the farthest room still picked now and then and the bot's own never most of the time. On the real map, from the same twelve places for four jobs (tk.py stroll_picks), the area strolls' mean went from 44.9 tiles to 38.0, the median from 43 to 35 and the share over 50 tiles from 40% to 28%."
	job = "Assistant"
	time_limit = 10 SECONDS
	layout = list(
		"#####################################",
		"#B....hhhhhpppppbbbbbiiiiijjjjjkkkkk#",
		"#####################################")
	var/list/rooms

/datum/bot_scenario/bm5core/stroll_far/setup()
	rooms = list()
	for(var/char in list("h", "p", "b", "i", "j", "k"))
		var/area/bm5_core_room/room = move_into(new /area/bm5_core_room, list(char))
		room.name = "Bot Gym room [char]"
		rooms += room

/datum/bot_scenario/bm5core/stroll_far/issue_goal()
	return

/datum/bot_scenario/bm5core/stroll_far/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/rooms_here = list(arena_area) + rooms
	var/uniform = 0
	for(var/area/room as anything in rooms_here)
		var/sum = 0
		var/tiles = 0
		for(var/turf/T in room)
			if(!brain.is_wanderable_turf(T)) //its own room has the arena's walls in it
				continue
			sum += get_dist(bot, T)
			tiles++
		uniform += sum / max(1, tiles)
	uniform /= length(rooms_here)
	var/list/picked = list()
	var/total = 0
	var/picks = 0
	// The strolls pick among these seven and no others: the testbench station's rooms, and other scenarios' (they run side by side), are in the
	// list the pick draws from. It's swapped for the picks only, which don't sleep, so nothing else sees it.
	var/list/saved_locs = GLOB.teleportlocs
	var/list/mine = list()
	for(var/area/room as anything in rooms_here)
		mine[room.name] = room
	GLOB.teleportlocs = mine
	for(var/i in 1 to 600)
		if("recent_strolls" in brain.vars)
			brain.vars["recent_strolls"] = null //each pick as if the last stroll were long ago: this one measures the distances only
		var/turf/T = brain.pick_poi_destination()
		if(!T)
			continue
		var/area/where = get_area(T)
		picked[where] = (picked[where] || 0) + 1
		total += get_dist(bot, T)
		picks++
	GLOB.teleportlocs = saved_locs
	if(picks < 500)
		fail_reason = "only [picks] of 600 picks found a turf"
		return BOT_GYM_FAIL
	var/mean = total / picks
	log_line("[picks] picks average [round(mean, 0.1)] tiles from the bot against [round(uniform, 0.1)] for rooms picked at random; farthest room [picked[rooms[length(rooms)]] || 0], own room [picked[arena_area] || 0]")
	if(mean > uniform * 0.9)
		fail_reason = "the picks average [round(mean, 0.1)] tiles from the bot against [round(uniform, 0.1)] for rooms picked at random: no lean to the nearer ones"
		return BOT_GYM_FAIL
	var/far = picked[rooms[length(rooms)]] || 0
	// It comes up about 42 times in 600 (150 runs, 22 to 57). At 4% it failed about one run in 75 on luck alone.
	if(far < picks * 0.02)
		fail_reason = "the farthest room was picked only [far] times in [picks]"
		return BOT_GYM_FAIL
	var/own = picked[arena_area] || 0
	if(own > picks * 0.5)
		fail_reason = "its own room was picked [own] times in [picks]: staying where it is"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Let out of a big room (bot_requests.dm let_out/attend())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5core/let_out_big
	name = "dept: shut in a room too big for the quick look, let out after its wide look has lapsed, it walks out through the door opened for it"
	desc = "Batch bm5_after_1: 65 of 241 walks out through a door opened to let somebody out gave up in the same moment (the helper's 'opened X to let Y out', then Y's 'giving up on walk_up_to' at the same time), and the bot stood on where it was: Skyler Voss in the armory, Jo Sandoval in the AI satellite foyer, a dozen in Engineering, Xenobiology, the Brig and Hydroponics' backroom. A bot shut in a room over 60 tiles is only known to be shut in by the wide look, which is kept 70 s; the colleague who comes later finds it asking whether the open door is a way out, which it is, and since an open door that isn't its own is only a way out for a bot that's shut in, no. Here the wide look is made, the call goes out, and the look lapses before the colleague gets to the door."
	job = "Cook"
	layout = list(
		"###############",
		"#B........#...#",
		"#.........#...#",
		"#.........#...#",
		"#.........DC..#",
		"#.........#...#",
		"#.........#...#",
		"#.........#...#",
		"###############")
	time_limit = 40 SECONDS
	var/mob/living/carbon/human/rescuer
	var/asked = FALSE

/datum/bot_scenario/bm5core/let_out_big/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)
	A.req_one_access = null

/datum/bot_scenario/bm5core/let_out_big/post_spawn()
	rescuer = second_bot(first_marker("C"), "Res Cuer")
	var/obj/item/card/id/card = new(rescuer)
	card.access = list(ACCESS_CAPTAIN)
	rescuer.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/bm5core/let_out_big/make_goal()
	return null

/datum/bot_scenario/bm5core/let_out_big/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/airlock/A = first_placed("D")
	if(isturf(bot.loc) && bot.x > A.x)
		return BOT_GYM_PASS
	if(bot_transcript_said("giving up on /datum/bot_goal/walk_up_to"))
		fail_reason = "told the door was open, it found no way through it and gave the walk up"
		return BOT_GYM_FAIL
	if(!asked && world.time > start_time + 2 SECONDS)
		asked = TRUE
		if(!brain.is_shut_in(TRUE))
			fail_reason = "the wide look doesn't find it shut in, so the scenario tests nothing"
			return BOT_GYM_FAIL
		var/list/doors = brain.doors_shutting_me_in()
		if(!length(doors))
			fail_reason = "found no door to ask at"
			return BOT_GYM_FAIL
		brain.gym_scripted = FALSE //call_for() keeps a scripted bot quiet; an arena isn't a station level, so a gym bot never asks by itself
		brain.call_for(/datum/bot_request_kind/let_out, "Can somebody let me out? Door won't open for me.", doors)
		brain.gym_scripted = TRUE
		brain.shut_in_wide_until = 0 //the seventy seconds the colleague would take
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5core/let_out_alcove
	name = "dept: asked to let somebody out, a colleague opens the room's door, not the windoor of an alcove in its wall"
	desc = "Batch bm5_after_1 run11: the HoS, shut in the Cargo Bay on an arrest, called to be let out, and the colleague who came 'opened Firefighting equipment to let Vic Sorrento out': a windoor in the room's wall with a one-tile alcove behind it, which was first in the call's list of doors. The walk out then went into the alcove. The call here lists the alcove's windoor first and the room's airlock second, and the colleague is inside the room, beside the windoor."
	job = "Cook"
	layout = list(
		"###############",
		"####a##########",
		"####o##########",
		"#B..C.....#...#",
		"#.........#...#",
		"#.........#...#",
		"#.........D...#",
		"#.........#...#",
		"#.........#...#",
		"#.........#...#",
		"###############")
	time_limit = 40 SECONDS
	var/mob/living/carbon/human/rescuer
	var/asked = FALSE

/datum/bot_scenario/bm5core/let_out_alcove/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)
	A.req_one_access = null
	var/obj/machinery/door/window/W = new(first_marker("o"))
	W.setDir(SOUTH) //faces the room
	place("o", W)

/datum/bot_scenario/bm5core/let_out_alcove/post_spawn()
	rescuer = second_bot(first_marker("C"), "Res Cuer")
	var/obj/item/card/id/card = new(rescuer)
	card.access = list(ACCESS_CAPTAIN)
	rescuer.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/bm5core/let_out_alcove/make_goal()
	return null

/datum/bot_scenario/bm5core/let_out_alcove/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/airlock/A = first_placed("D")
	var/obj/machinery/door/window/W = first_placed("o")
	if(isturf(bot.loc) && bot.x > A.x)
		return BOT_GYM_PASS
	if(!W.density)
		fail_reason = "the colleague opened the alcove's windoor to let it out"
		return BOT_GYM_FAIL
	if(!asked && world.time > start_time + 2 SECONDS)
		asked = TRUE
		brain.gym_scripted = FALSE //call_for() keeps a scripted bot quiet; an arena isn't a station level, so a gym bot never asks by itself
		brain.call_for(/datum/bot_request_kind/let_out, "Can somebody let me out? Door won't open for me.", list(W, A))
		brain.gym_scripted = TRUE
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5core/let_out_alcove/on_timeout()
	fail_reason = "never got out through the room's door"
	return BOT_GYM_FAIL

/// Bot Shift batch bm5_after_2 run7, Harper Nwosu (Bartender): bar, kitchen, bar, kitchen, seven times in seven minutes on strolls, the kitchen
/// being the nearest room (stroll_far above) and nothing to say it had just been. A room strolled to isn't strolled to again for four minutes
/// while there's another (pick_poi_destination(), recent_strolls). The same seven rooms, sixty picks a minute apart: how many land on a room
/// picked in the three minutes before.
/datum/bot_scenario/bm5core/stroll_far/not_the_same_room_again
	name = "stroll: a room it strolled to a minute ago isn't strolled to again, while there are others to go to"
	desc = "Seven rooms in a row, the bot in the first; pick_poi_destination() asked sixty times, a minute of the shift apart (the time it keeps rooms by is wound back a minute between picks). With the nearer rooms favoured, a bartender went bar, kitchen, bar, kitchen, seven times in seven minutes. Fewer than one pick in ten may land on a room it picked in the three minutes before."

/datum/bot_scenario/bm5core/stroll_far/not_the_same_room_again/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/saved_locs = GLOB.teleportlocs
	var/list/mine = list()
	for(var/area/room as anything in list(arena_area) + rooms)
		mine[room.name] = room
	GLOB.teleportlocs = mine
	var/list/history = list()
	var/repeats = 0
	var/picks = 0
	for(var/i in 1 to 60)
		var/turf/T = brain.pick_poi_destination()
		if("recent_strolls" in brain.vars) //a minute passes: the times it keeps rooms by come a minute nearer
			var/list/kept = brain.vars["recent_strolls"]
			for(var/area/A as anything in kept)
				kept[A] -= 1 MINUTES
		if(!T)
			continue
		var/area/where = get_area(T)
		var/list/last_three = history.Copy(max(1, length(history) - 2))
		if(where in last_three)
			repeats++
		history += where
		picks++
	GLOB.teleportlocs = saved_locs
	if(picks < 50)
		fail_reason = "only [picks] of 60 picks found a turf"
		return BOT_GYM_FAIL
	log_line("[repeats] of [picks] picks landed on a room picked in the three minutes before")
	if(repeats > picks / 10)
		fail_reason = "[repeats] of [picks] picks landed on a room it had picked in the three minutes before"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
