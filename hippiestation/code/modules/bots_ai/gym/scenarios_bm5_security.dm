// Bot gym scenarios from the 2026-12-01 bot review, area "security": Security, Space Law, fighting, custody and the brig, the HoP.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.
// BEGIN block1

// ---------------------------------------------------------------------------------------------
// A prisoner doesn't report the officer who subdued them (goals/security_patrol.dm bot_call_security())
// ---------------------------------------------------------------------------------------------

/// Base for the scenarios below: a bot in (or by) a brig cell with its timer, and a second bot as the officer. No name: it isn't run itself.
/datum/bot_scenario/bm5sec
	job = "Assistant"
	layout = list(
		"#########",
		"#C..i...#",
		"####d####",
		"###B..###",
		"###..l###",
		"#########")
	time_limit = 20 SECONDS
	/// The officer, a second bot with Security's role.
	var/mob/living/carbon/human/officer
	var/obj/machinery/door_timer/timer
	var/obj/structure/closet/secure_closet/brig/locker

/// A cell as /datum/bot_scenario/brigged builds one: a windoor opening south into it, a locker inside, the timer outside.
/datum/bot_scenario/bm5sec/setup()
	var/id = "gymcell[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new /obj/machinery/door/window/brigdoor/security/cell(first_marker("d")) //opens for the Brig's access only
	door.dir = SOUTH
	door.id = id
	place("d", door)
	locker = new(first_marker("l"))
	locker.id = id
	place("l", locker)
	timer = new(first_marker("i"))
	timer.id = id
	timer.targets = list(door, locker)
	timer.stat &= ~BROKEN
	place("i", timer)

/datum/bot_scenario/bm5sec/issue_goal()
	return //the scenarios here ask what the bot does by itself

/datum/bot_scenario/bm5sec/release_run()
	// A running timer outlives the arena, and the next arena built on these turfs would read as inside a cell
	if(!QDELETED(timer) && timer.timing)
		timer.timer_end(forced = TRUE)
	GLOB.bot_brig_sentences -= timer
	GLOB.bot_brig_cell_interiors -= timer
	return ..()

/datum/bot_scenario/bm5sec/prisoner_reports
	name = "brig: a prisoner who went for the Warden and got flashed for it doesn't call the Warden in"
	desc = "bm5_ev1 run6: Corey Ishikawa, brigged in Cell 1 by the Warden, went for her as the cuffs came off and was flashed. Wanted goes off the record once the sentence starts, so he radioed Security that she'd attacked him, the HoS arrested the Warden for Assault and put her in the same cell. A prisoner serving a sentence doesn't report an officer's stun or flash."
	/// When the officer's blow lands.
	var/blow_at = 0

/datum/bot_scenario/bm5sec/prisoner_reports/post_spawn()
	officer = second_bot(first_marker("C"), "Wanda Warden")
	officer.mind.assigned_role = "Warden"
	brain.greytider = TRUE //the sort that goes at the officer rather than protesting, and so reaches the call to Security
	timer.set_timer(10 MINUTES)
	timer.timer_start()
	GLOB.bot_brig_sentences[timer] = WEAKREF(bot)
	addtimer(CALLBACK(src, PROC_REF(flash)), 2 SECONDS)

/datum/bot_scenario/bm5sec/prisoner_reports/proc/flash()
	if(result != BOT_GYM_PENDING || QDELETED(bot))
		return
	if(!(get_turf(bot) in bot_get_cell_interior(timer)))
		fail_reason = "SETUP: the prisoner isn't inside the cell"
		return
	blow_at = world.time
	// The officer was the first to lay hands on them, at the arrest: the self-defence window doesn't clear the prisoner
	GLOB.bot_recent_aggression["[REF(officer)]>[REF(bot)]"] = world.time - 5 SECONDS
	GLOB.bot_recent_aggression["[REF(bot)]>[REF(officer)]"] = world.time - 1 SECONDS
	brain.on_attacked(officer, "flashed", null)

/datum/bot_scenario/bm5sec/prisoner_reports/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(fail_reason)
		return BOT_GYM_FAIL
	if(!blow_at)
		return BOT_GYM_PENDING
	if(brain.next_assault_report_time > 0 || bot_get_wanted_entry(officer))
		fail_reason = "the prisoner reported the Warden to Security"
		return BOT_GYM_FAIL
	return world.time > blow_at + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// No strolls into an empty cell or the holding cell (bot_brain.dm is_wanderable_turf(), goals/security_patrol.dm bot_in_idle_cell())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5sec/idle_cell
	name = "brig: an officer with nothing to do doesn't pick a tile in an empty cell or the holding cell to stand in"
	desc = "bm5_ev1: Wardens and officers with no goal stood in MetaStation's holding cell (113-116,163) for 29-37 s a time in five shifts, and Hippie's empty cells for 22-24 s. With no sentence running, a cell and the holding cell are still no place to stroll to; the hall beside them is."
	job = "Security Officer"
	layout = list(
		"###############",
		"#B....i.......#",
		"####d###h######",
		"###...#...#####",
		"###..l#...#####",
		"###############")

/datum/bot_scenario/bm5sec/idle_cell/setup()
	..()
	var/obj/machinery/door/window/brigdoor/security/holding/door = new(first_marker("h"))
	door.dir = SOUTH
	door.name = "Holding Cell" //as MetaStation's is called
	place("h", door)

/datum/bot_scenario/bm5sec/idle_cell/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/inside = bot_get_cell_interior(timer)
	if(!length(inside))
		fail_reason = "SETUP: no interior found for the cell"
		return BOT_GYM_FAIL
	var/list/holding = list() //the three tiles across and two deep behind the holding door
	var/turf/hd = first_marker("h")
	for(var/dx in -1 to 1)
		for(var/dy in -2 to -1)
			holding += locate(hd.x + dx, hd.y + dy, hd.z)
	if(!length(holding))
		fail_reason = "SETUP: no tiles found in the holding cell"
		return BOT_GYM_FAIL
	for(var/turf/T as anything in inside + holding)
		if(brain.is_wanderable_turf(T))
			fail_reason = "a stroll could pick [bot_coord(T)], in [(T in inside) ? "an empty cell" : "the holding cell"]"
			return BOT_GYM_FAIL
	if(!brain.is_wanderable_turf(first_marker("B")))
		fail_reason = "SETUP: the hall isn't somewhere to stroll to either"
		return BOT_GYM_FAIL
	for(var/i in 1 to 30)
		var/turf/pick = brain.pick_local_destination()
		if(pick && ((pick in inside) || (pick in holding)))
			fail_reason = "picked [bot_coord(pick)], in a cell, to stroll to"
			return BOT_GYM_FAIL
	return world.time > start_time + 4 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The Warden's armory routine (bot_departments.dm button_for(), goals/warden_armory.dm bot_in_locked_armory())
// ---------------------------------------------------------------------------------------------

/// The room the armory shutters close off: a department of Security's, standing for the armory (bot_is_armory_area()).
/area/bot_gym/armory_stand_in
	name = "Armory (gym)"
	department = "security"
	bot_armory_stand_in = TRUE

/// Shutters that stand open, a button for them outside the room (o), another inside it (i, made first, so the old first-button rule
/// picked it) and the room's tiles (q). The Warden is in the corridor.
/datum/bot_scenario/duty/panel/armory_shutters
	name = "warden: shuts the armory's shutters from the button outside it, not shut in with the one inside"
	desc = "bm5_ev1 runs 3, 5, 7, 9, 11 (Hippie): the Warden's routine is to keep the armory shut, and it took the first button of the set, the one inside the armory: 5-6 times in the first ten minutes it shut the shutters on itself, wandered about in there and pressed it again to get out. With a button outside the room as well, it uses that and stays out."
	job = "Warden"
	layout = list(
		"###############",
		"#B...o...pqqqq#",
		"###############")
	time_limit = 40 SECONDS
	var/area/bot_gym/armory_stand_in/room

/datum/bot_scenario/duty/panel/armory_shutters/build_tile(turf/T, char)
	switch(char)
		if("p")
			door_id = "bot_gym_panel_[REF(src)]"
			var/obj/machinery/door/poddoor/shutters/preopen/D = new(T)
			D.id = door_id
			place(char, D)
		else
			return ..()

/datum/bot_scenario/duty/panel/armory_shutters/setup()
	room = new
	for(var/mark in list("p", "q"))
		for(var/turf/T as anything in markers[mark])
			var/area/old_area = T.loc
			old_area.contents -= T
			room.contents += T
			T.change_area(old_area, room)
	// The inner button first
	for(var/where in list("inner", "outer"))
		var/obj/machinery/button/door/B = new(where == "inner" ? markers["q"][2] : first_marker("o"))
		B.id = door_id
		B.name = "Armory Shutters"
		B.req_access = list()
		B.req_one_access = list()
		B.device = new /obj/item/assembly/control(B)
		var/obj/item/assembly/control/C = B.device
		C.id = door_id
		place(where, B)

/datum/bot_scenario/duty/panel/armory_shutters/post_spawn()
	arena_area.department = "security"

/datum/bot_scenario/duty/panel/armory_shutters/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/poddoor/D = first_placed("p")
	if(!D.density || D.operating)
		return BOT_GYM_PENDING
	if(get_area(bot) == room)
		fail_reason = "shut the armory's shutters standing in the armory, with the button inside"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/panel/armory_shutters/stroll
	name = "warden: no stroll into the armory while its shutters are down"
	desc = "bm5_ev1: the shutters down, an idle Warden's stroll picked a tile inside, and its way in was to press the button and open them again. With them down (and no red alert or order) the armory isn't somewhere to stroll to; with them up, or open for Security, it is."
	time_limit = 12 SECONDS
	station_wide = TRUE //the armory's open time and the alert level are the whole station's: left out of the full gym, and by name it sees the other armory scenarios' (run it alone)
	var/stage = 0

/datum/bot_scenario/duty/panel/armory_shutters/stroll/issue_goal()
	return //asked about strolls directly, not given the routine

/datum/bot_scenario/duty/panel/armory_shutters/stroll/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/poddoor/D = first_placed("p")
	var/turf/inside = markers["q"][1]
	switch(stage)
		if(0)
			if(!brain.is_wanderable_turf(inside))
				fail_reason = "SETUP: the armory isn't somewhere to stroll to with its shutters up"
				return BOT_GYM_FAIL
			INVOKE_ASYNC(D, TYPE_PROC_REF(/obj/machinery/door, close))
			stage = 1
		if(1)
			if(D.density && !D.operating)
				if(brain.is_wanderable_turf(inside))
					fail_reason = "a stroll could pick [bot_coord(inside)], in the armory with its shutters down"
					return BOT_GYM_FAIL
				for(var/i in 1 to 20)
					if(brain.pick_local_destination() in markers["q"])
						fail_reason = "picked a tile in the armory, shutters down, to stroll to"
						return BOT_GYM_FAIL
				// Open for Security (red alert or an order), for this one look only: the time is the whole station's, and nothing else
				// runs between the set and the put-back, so the scenarios beside this one (the armory's own) never see it
				var/was = GLOB.bot_armory_open_until
				GLOB.bot_armory_open_until = world.time + 1 MINUTES
				var/wanderable = brain.is_wanderable_turf(inside)
				GLOB.bot_armory_open_until = was
				if(!wanderable)
					fail_reason = "the armory's still off limits once it's been opened for Security"
					return BOT_GYM_FAIL
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A full brig: the holding cell (goals/security_patrol.dm brig_prisoner, goals/security_custody.dm find_holding_spot())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5sec/full_brig
	name = "brig: every cell taken, the prisoner waits in the holding cell and is taken to the cell when it comes free"
	desc = "bm5_ev1 run6 (MetaStation): 59 \"no free brig cell\" lines, prisoners cuffed where they were caught and officers walking up to them and giving up every minute. With the one cell taken the officer takes the prisoner to the holding cell, leaves them cuffed there and says so; once the cell's free the officer goes back for them (the loose_prisoner duty) and the sentence starts."
	job = "Security Officer"
	layout = list(
		"################",
		"#BC..i..........#",
		"####d###h#######",
		"###O..#...######",
		"###..l#...######",
		"################")
	time_limit = 120 SECONDS
	var/mob/living/carbon/human/prisoner
	var/mob/living/carbon/human/occupant
	/// 0 waiting for them to be put in the holding cell, 1 the cell freed and the officer asked to go back for them
	var/stage = 0

/datum/bot_scenario/bm5sec/full_brig/setup()
	..()
	if(!first_marker("h"))
		return //a Brig with no holding cell (no_holding_cell below)
	var/obj/machinery/door/window/brigdoor/security/holding/door = new(first_marker("h"))
	door.dir = SOUTH
	door.name = "Holding Cell" //as MetaStation's is called
	place("h", door)

/datum/bot_scenario/bm5sec/full_brig/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG, ACCESS_SEC_DOORS))
	brain.register_security()
	prisoner = stand_in(first_marker("C"), "Pat Prisoner")
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	var/datum/bot_wanted/W = new
	W.crime = "Assault"
	W.severity = BOT_CRIME_MINOR
	GLOB.bot_security_wanted[WEAKREF(prisoner)] = W
	occupant = stand_in(first_marker("O"), "Olly Occupant")
	timer.set_timer(10 MINUTES)
	timer.timer_start()
	GLOB.bot_brig_sentences[timer] = WEAKREF(occupant)

/datum/bot_scenario/bm5sec/full_brig/issue_goal()
	if(stage || brain.current_goal || QDELETED(prisoner))
		return
	var/datum/bot_goal/brig_prisoner/G = new()
	G.prisoner = prisoner
	if(brain.assign_goal(G))
		goal_attempts++

/datum/bot_scenario/bm5sec/full_brig/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!stage)
		if(!waiting_room(get_turf(prisoner)))
			return BOT_GYM_PENDING
		if(!prisoner.handcuffed || bot.pulling == prisoner)
			return BOT_GYM_PENDING
		log_line("the prisoner's in the holding cell")
		// The cell comes free: its sentence over and its occupant out, the way a release leaves it
		timer.timer_end(forced = TRUE)
		GLOB.bot_brig_sentences -= timer
		occupant.forceMove(first_marker("B"))
		stage = 1
		return BOT_GYM_PENDING
	if(brain.state == BOT_STATE_WANDER && !brain.current_goal)
		var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/loose_prisoner)
		D.try_start(brain) //a scripted bot doesn't look for its own duties
	if(timer.timing && (get_turf(prisoner) in bot_get_cell_interior(timer)))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/full_brig/on_timeout()
	fail_reason = stage ? "left in the holding cell after the cell came free" : "never put in the holding cell ([goal_attempts] goes at it)"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5sec/full_brig/release_run()
	GLOB.bot_security_wanted -= WEAKREF(prisoner)
	bot_cell_wait_end(prisoner)
	return ..()

// The one above failed in g84's full gym: leading the prisoner out, the officer stepped past them on to the door's tile as the holding cell's
// windoor shut by itself between them (two seconds after it's opened). It went back for them, bumped the door and used up its tries in
// the second the door takes to open, and gave the walk up (night 2026-12-06). Here the door's shut on them as it happens.
/datum/bot_scenario/bm5sec/full_brig/door_shut_behind
	name = "brig: the holding cell's door shuts between the officer and the prisoner it's leading out, and the officer opens it and goes on"
	desc = "As the holding cell scenario, with the holding cell's windoor shut as the officer steps out past the prisoner it's leading (it shuts by itself two seconds after it's opened): the officer turns back, opens it, takes hold of them again and goes on to the cell, not giving the walk up."
	/// Set once the door's been shut between them
	var/shut_on_them = FALSE

/datum/bot_scenario/bm5sec/full_brig/door_shut_behind/post_spawn()
	..()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(on_someone_moved))
	RegisterSignal(prisoner, COMSIG_MOVABLE_MOVED, PROC_REF(on_someone_moved))

/// The officer out past the door's edge with the prisoner it's leading still inside, the door open: shut it on them.
/datum/bot_scenario/bm5sec/full_brig/door_shut_behind/proc/on_someone_moved()
	SIGNAL_HANDLER
	if(shut_on_them || stage != 1 || QDELETED(prisoner) || bot.pulling != prisoner)
		return
	var/obj/machinery/door/window/door = locate() in first_marker("h")
	if(!door || door.density || door.operating || bot.y < door.y || prisoner.y >= door.y)
		return
	shut_on_them = TRUE
	INVOKE_ASYNC(door, TYPE_PROC_REF(/obj/machinery/door/window, close))
	log_line("the test: the holding cell's door shut between the officer ([bot.x],[bot.y]) and the prisoner ([prisoner.x],[prisoner.y])")

/datum/bot_scenario/bm5sec/full_brig/door_shut_behind/check()
	if(bot_transcript_said("the walk stops here"))
		fail_reason = "gave the walk up with the holding cell's door shut between them"
		return BOT_GYM_FAIL
	. = ..()
	if(. == BOT_GYM_PASS && !shut_on_them)
		fail_reason = "SETUP: the door was never shut between them (nothing tested)"
		return BOT_GYM_FAIL

/datum/bot_scenario/bm5sec/full_brig/door_shut_behind/release_run()
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	if(prisoner)
		UnregisterSignal(prisoner, COMSIG_MOVABLE_MOVED)
	return ..()

// ---------------------------------------------------------------------------------------------
// A walk with a prisoner that keeps failing (goals/security_custody.dm note_escort_failed(), no_way_to_prisoner())
// ---------------------------------------------------------------------------------------------

/// An officer with a cuffed prisoner to take in, asked once a second whether it will start (start_brig_escort(), what the duties and the
/// arrest do), counting the walks it starts in goal_attempts.
/datum/bot_scenario/bm5sec/escort
	job = "Security Officer"
	layout = list(
		"#########",
		"#BC..i..#",
		"####d####",
		"###...###",
		"###..l###",
		"#########")
	time_limit = 70 SECONDS
	var/mob/living/carbon/human/prisoner
	var/next_ask = 0
	/// A walk that began by putting the prisoner down (stun_first)
	var/puts_down_first = FALSE

/datum/bot_scenario/bm5sec/escort/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG, ACCESS_SEC_DOORS))
	brain.register_security()
	prisoner = stand_in(first_marker("C"), "Pat Prisoner")
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	var/datum/bot_wanted/W = new
	W.crime = "Assault"
	W.severity = BOT_CRIME_MINOR
	GLOB.bot_security_wanted[WEAKREF(prisoner)] = W

/datum/bot_scenario/bm5sec/escort/issue_goal()
	if(brain.current_goal || world.time < next_ask || QDELETED(prisoner))
		return
	next_ask = world.time + 1 SECONDS
	if(brain.start_brig_escort(prisoner))
		goal_attempts++
		log_line("a walk with [prisoner] starts (go [goal_attempts])")
		var/datum/bot_goal/G = brain.current_goal
		if(istype(G, /datum/bot_goal/brig_prisoner) && G.vars["stun_first"])
			puts_down_first = TRUE

/datum/bot_scenario/bm5sec/escort/on_timeout()
	return check_at_the_end()

/datum/bot_scenario/bm5sec/escort/proc/check_at_the_end()
	return BOT_GYM_PASS

/datum/bot_scenario/bm5sec/escort/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/escort/release_run()
	GLOB.bot_security_wanted -= WEAKREF(prisoner)
	bot_cell_wait_end(prisoner)
	return ..()

/datum/bot_scenario/bm5sec/escort/no_way
	name = "brig: a prisoner cuffed behind a door the officer's ID doesn't open isn't gone at every minute, it waits for the way to be opened"
	desc = "bm5_ev1 run11: Vic Sorrento went at a cuffed botanist in Hydroponics five times in 5.6 minutes, each go hacking at a door its ID doesn't open and giving up. It looks at the way first, and with no way through asks for the doors to be opened and waits: no walk starts."
	layout = list(
		"################",
		"#B...i.....D..C#",
		"####d###########",
		"###...##########",
		"###..l##########",
		"################")

/datum/bot_scenario/bm5sec/escort/no_way/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ARMORY)
	A.req_access_txt = "[ACCESS_ARMORY]"

/datum/bot_scenario/bm5sec/escort/no_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts)
		fail_reason = "set off for a prisoner behind a door its ID doesn't open (go [goal_attempts])"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/escort/no_way/check_at_the_end()
	if(!LAZYLEN(brain.vars["escort_failed"]))
		fail_reason = "no note of the way being shut"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/bm5sec/escort/slips
	name = "brig: a prisoner who keeps getting away from the walk is put down before the next try"
	desc = "bm5_ev1 run3: Shay Okonkwo took Ray Dubois up four times in 7.5 minutes, the prisoner pulling out of the grab each time, the same walk every 15 seconds. Each failed walk is written down and puts the next off longer (15 s, 30, 60, 2 min); once it has come to nothing twice the next starts with the baton (a prisoner who won't be led is put down first), and the fourth asks another officer. Here the prisoner can't be pulled at all."
	time_limit = 90 SECONDS //the third walk starts at 45 s (15 s, then 30, between them)
	layout = list(
		"#########",
		"#BC..i..#",
		"####d####",
		"###...###",
		"###..l###",
		"#########")

/datum/bot_scenario/bm5sec/escort/slips/post_spawn()
	..()
	prisoner.move_resist = 100000 //can_be_pulled() turns it down: the grab fails each time

/datum/bot_scenario/bm5sec/escort/slips/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(puts_down_first)
		log_line("the walk starts with the baton, after [goal_attempts - 1] that came to nothing")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/escort/slips/check_at_the_end()
	fail_reason = "[goal_attempts] walks started, and none of them began by putting the prisoner down"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A plasma drag it has already called in (apex/defenders.dm look_out_for_canister_drags())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/defence_drag/crew/seen_before
	name = "defence: a crewman who's already called in a plasma drag isn't held up by seeing the same dragger again"
	desc = "The call-in goes out once a minute between everybody. Seeing the same dragger inside that minute is nothing to do, and the look round the room (keep_an_eye_out(), bot_witness.dm: bombs, wanted people, runes, the door) goes on, where look_out_for_canister_drags() used to say it had acted every look for as long as the dragger stayed in sight, and cut the rest of the look short. The call is marked as made already; the second look must say it did nothing."
	var/looked

/datum/bot_scenario/defence_drag/crew/seen_before/post_spawn()
	..()
	GLOB.bot_canister_drag_called[REF(dragger)] = world.time + 1 MINUTES

/datum/bot_scenario/defence_drag/crew/seen_before/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Only once the dragger is somebody it'd act on: in sight, hauling the canister, a stranger to it. Otherwise "did nothing" proves nothing.
	if(world.time - start_time < 3 SECONDS || !bot_canister_dragger(dragger) || !(dragger in view(BOT_SIGHT_RANGE, brain.owner)) || brain.on_my_side(dragger))
		return BOT_GYM_PENDING
	if(isnull(looked))
		looked = brain.look_out_for_canister_drags() ? 1 : 0
	if(looked)
		fail_reason = "a dragger it had called in already still counted as something it did, and cut its look round short"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/defence_drag/crew/seen_before/release_run()
	GLOB.bot_canister_drag_called -= REF(dragger)
	return ..()

// ---------------------------------------------------------------------------------------------
// The director's clue (apex/director.dm bot_director_rough_turf())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/director_rough_turf
	name = "director: a clue to where somebody is is never the tile they stand on"
	desc = "The ruling (2026-11-12) is a spot within three tiles of the hunted and the room it's in, never the tile itself. The tile was one of 49 the throw could land on, and was taken when it did (about one clue in fifty). 600 clues round the bot on open floor: none may be its own tile."
	layout = list(
		"#########",
		"#.......#",
		"#.......#",
		"#...B...#",
		"#.......#",
		"#.......#",
		"#########")
	time_limit = 20 SECONDS
	var/done = FALSE

/datum/bot_scenario/director_rough_turf/make_goal()
	return null

/datum/bot_scenario/director_rough_turf/check()
	if(done)
		return BOT_GYM_PASS
	done = TRUE
	var/turf/at = get_turf(brain.owner)
	var/own = 0
	for(var/i in 1 to 600)
		if(call("/proc/bot_director_rough_turf")(brain.owner) == at)
			own++
	if(own)
		fail_reason = "[own] of 600 clues were the hunted's own tile"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A go at the paperwork that falls through (goals/hop_paperwork.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/hop_paperwork/falls_through
	name = "hop: a go at the paperwork that falls through (nowhere to file it) waits before the next, not the duty's half minute"
	desc = "The desk has a bin, a pen and a stamp but no filing cabinet, and its tables are taken away before the HoP starts, so the sheet can't be filed: the goal gives up. Each go takes a sheet from the bin, and the duty looks again every 30 to 60 s, so a go that fell through is put back by the same three minutes as a first one (paperwork_since). The scenario passes once the give-up has moved that time on from the moment the changes were written down."
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/hop_paperwork/falls_through/setup()
	var/list/desk = markers["t"]
	place("t", new /obj/item/paper_bin(desk[1]))
	pen = place("t", new /obj/item/pen(desk[2]))
	stamp = place("t", new /obj/item/stamp/hop(desk[3]))

/datum/bot_scenario/duty/hop_paperwork/falls_through/post_spawn()
	for(var/obj/structure/table/T in range(3, first_marker("t")))
		qdel(T)
	..()

/datum/bot_scenario/duty/hop_paperwork/falls_through/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Written down at the start; only a give-up moves it on (a full minute's slack is more than the writing takes)
	if(brain.paperwork_since - start_time >= 5 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A gun left in a recharger (goals/security_armed.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/recharge_gun/dropped
	name = "security: an officer pulled off its recharging goes back for the gun it left in the recharger"
	desc = "drop_goals() (an urgent duty, the shuttle, a radiation storm) doesn't run a goal's on_give_up, and the gun stayed in the recharger for good: the officer unarmed, the gun charging for nobody. Here the goal is dropped the moment the gun's in; the officer must have it back."
	time_limit = 60 SECONDS
	var/stage = 0

/datum/bot_scenario/duty/recharge_gun/dropped/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!gun || QDELETED(gun))
		fail_reason = "no gun"
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			if(istype(gun.loc, /obj/machinery/recharger))
				brain.drop_goals("gym: pulled off the recharger")
				stage = 1
		if(1)
			if(gun in bot.GetAllContents())
				return BOT_GYM_PASS
			var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/recharge_gun"))
			if(D && brain.state == BOT_STATE_WANDER && !brain.current_goal)
				D.try_start(brain) //a scripted bot doesn't look for its own duties
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A transcript line that carries the scenario's own name (scenarios_law.dm contraband)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/griefed/contraband/asks_for_id
	name = "law: syndicate gear in the open isn't called in, even with a bot that's asking the HoP for an ID by name"
	desc = "Every gym bot is called 'Gym <the scenario's name> #n', and a bot with no ID asks the HoP for one with its name in the line (security_custody.dm new_id_from_hop). The law scenario's name has 'called in' in it, and its check for 'called in' took that line for a call to Security: it failed the full gym on base and on the merge (the ask came at 10.7 s, the check at 12 s) and passed alone. The ask is made at the start here so it's there every time; the scenario passes when the sword is noticed and Security is not called."

/datum/bot_scenario/griefed/contraband/asks_for_id/post_spawn()
	..()
	// A Head of Personnel alive to hear the ask: call_for() says nothing with nobody to hear it, which is why it only came in the full gym
	// (another scenario's HoP was alive then) and never alone
	var/mob/living/carbon/human/hop = second_bot(get_step(first_marker("C"), WEST), "Head Hopper")
	hop.mind.assigned_role = "Head of Personnel"
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/new_id_from_hop)
	D?.try_start(brain)

/datum/bot_scenario/griefed/contraband/asks_for_id/check()
	if(!bot_transcript_said("called for a new ID") && world.time - start_time > 3 SECONDS)
		fail_reason = "SETUP: it never asked for an ID, so the name isn't in the transcript and this proves nothing"
		return BOT_GYM_FAIL
	return ..()

// ---------------------------------------------------------------------------------------------
// A security HUD behind a door it may not open (goals/security_patrol.dm acquire_item_type/sec_hud)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/secure_locker_shut/behind_a_door
	name = "lockers: an officer with no HUD leaves the pair in a room it has no access to and takes the one in its own locker"
	desc = "bm5_after_1: officers went for the HUD the Warden had taken out of its locker, behind Brig Control (the armory's access), found no way in, gave up and set off again every few seconds: 22 give-ups in 12 shifts. Here a pair lies behind a glass door the officer's ID doesn't open, nearer than a security locker with one in it. It takes the locker's, and doesn't try the door."
	layout = list(
		"###########",
		"#h.G..B.q.#",
		"###########")
	time_limit = 40 SECONDS
	var/obj/item/clothing/glasses/hud/security/sunglasses/pair

/datum/bot_scenario/secure_locker_shut/behind_a_door/build_tile(turf/T, char)
	switch(char)
		if("G")
			var/obj/machinery/door/airlock/glass/D = new(T)
			D.req_access = list(ACCESS_ARMORY)
			place(char, D)
		else
			return ..()

/datum/bot_scenario/secure_locker_shut/behind_a_door/setup()
	..()
	pair = place("h", new /obj/item/clothing/glasses/hud/security/sunglasses(first_marker("h")))

/datum/bot_scenario/secure_locker_shut/behind_a_door/check()
	if(!QDELETED(pair) && (pair in bot.GetAllContents()))
		fail_reason = "took the pair from behind the door it can't open"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/secure_locker_shut/behind_a_door/release_run()
	if(!QDELETED(pair))
		qdel(pair)
	return ..()

// ---------------------------------------------------------------------------------------------
// An ID check with nobody to check (goals/security_id_check.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/id_check_quiet
	name = "id check: an officer at its post with nobody passing doesn't stand frozen for the whole watch"
	desc = "bm5_after_1: 198 stretches of 8 s or more standing still on the id_check goal, 10,173 s in all, up to 173 s: an officer held its post for 90-180 s and never moved. With nobody to ask it now moves to another tile within two of the post every 6-12 s (not one of its last three) and turns its head every 6-12 s between. Here nobody comes, and over 36 s it must not stand still (no step and no turn) for 13 s together, must take at least two steps, and must not pace: fewer than 8 steps in any 20 s (tools/bot_gym/pacing_scan.py)."
	job = "Security Officer"
	time_limit = 45 SECONDS
	layout = list(
		"#########",
		"#.......#",
		"#...B...#",
		"#.......#",
		"#########")
	var/turf/last_at
	var/last_dir
	var/moved_at = 0
	var/steps = 0
	/// When each step was taken, for the busiest 20 s
	var/list/step_times = list()

/datum/bot_scenario/duty/id_check_quiet/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/id_check")

/datum/bot_scenario/duty/id_check_quiet/post_spawn()
	..()
	brain.register_security()
	last_at = get_turf(bot)
	last_dir = bot.dir
	moved_at = world.time

/datum/bot_scenario/duty/id_check_quiet/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/here = get_turf(bot)
	if(here != last_at)
		last_at = here
		steps++
		step_times += world.time
		moved_at = world.time
	if(bot.dir != last_dir)
		last_dir = bot.dir
		moved_at = world.time //a turn of the head is something
	if(!istype(brain.current_goal, text2path("/datum/bot_goal/id_check")))
		return BOT_GYM_PENDING //not at its post yet
	if(world.time - moved_at > 13 SECONDS) //a few seconds' standing at a post is a person's; 2-5 s turns read as a bot (the Turing judge)
		fail_reason = "stood still for [round((world.time - moved_at) / 10)] s at its post with nobody to ask"
		return BOT_GYM_FAIL
	var/in_window = 0
	for(var/t in step_times)
		if(world.time - t <= 20 SECONDS)
			in_window++
	if(in_window >= 8)
		fail_reason = "[in_window] steps in 20 s on a few tiles at its post: pacing"
		return BOT_GYM_FAIL
	if(world.time - start_time >= 36 SECONDS) //the goal holds the post for 40 s in a gym
		if(steps < 2)
			fail_reason = "only [steps] step\s in 36 s at its post"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// END block1


/// Where this scenario's prisoner is to wait for a cell: the holding cell
/datum/bot_scenario/bm5sec/full_brig/proc/waiting_room(turf/T)
	return bot_in_holding_cell(T)

/// The review's open item: Hippie Station's Brig has no holding cell, so with every cell taken a prisoner was left cuffed where they were
/// caught, and an officer walked up every minute and gave up again. A Brig with no holding cell has its processing room, behind Security's
/// own doors: the prisoner's sat down in its chair, and fetched to the cell when it comes free.
/datum/bot_scenario/bm5sec/full_brig/no_holding_cell
	name = "brig: every cell taken and no holding cell (Hippie Station), the prisoner waits in the processing room and is taken to the cell when it comes free"
	desc = "As the holding cell scenario, with no holding cell: a processing room with a chair in its place. The officer sits the prisoner down in it, cuffed, says so, and goes back for them once the cell's free."
	layout = list(
		"################",
		"#BC..i..........#",
		"####d###Q#######",
		"###O..#QQQ######",
		"###..l#QKQ######",
		"################")

/datum/bot_scenario/bm5sec/full_brig/no_holding_cell/setup()
	..()
	var/area/security/processing/room = new
	for(var/char in list("Q", "K"))
		for(var/turf/T as anything in markers[char])
			var/area/old_area = T.loc
			old_area.contents -= T
			room.contents += T
			T.change_area(old_area, room)
	for(var/turf/T in markers["K"])
		place("K", new /obj/structure/chair(T))

/datum/bot_scenario/bm5sec/full_brig/no_holding_cell/post_spawn()
	..()
	LAZYADD(brain.my_prisoners, WEAKREF(prisoner)) //it cuffed them, as the officer who brings somebody in has: it remembers them (my_prisoners_left())

/datum/bot_scenario/bm5sec/full_brig/no_holding_cell/waiting_room(turf/T)
	return istype(get_area(T), /area/security/processing)

/// Once the cell's free the officer is walked out to the hall outside, as one that left a prisoner waiting goes about its business: the Bot
/// Gym keeps a brain to its own arena's area (find_free_brig_cell()), and the processing room here is an area of its own.
/datum/bot_scenario/bm5sec/full_brig/no_holding_cell/check()
	. = ..()
	if(stage == 1 && istype(get_area(bot), /area/security/processing))
		var/turf/B = first_marker("B")
		bot.forceMove(locate(B.x + 7, B.y, B.z)) //the hall outside the room's opening: it can see them from there

/datum/bot_scenario/bm5sec/full_brig/no_holding_cell/on_timeout()
	fail_reason = stage ? "left in the processing room after the cell came free" : "never taken to the processing room to wait ([goal_attempts] goes at it)"
	return BOT_GYM_FAIL

/// Bot Shift batch storm_after_2 run7: an officer suffocating in a maintenance tunnel a fire had burned down to 19 kPa dropped its walk
/// to air for an arrest, and died where it stood (Terry Mwangi). begin_arrest() is asked once, as a sighting would ask it, while the officer
/// is making for air.
/datum/bot_scenario/bm5sec_air_before_arrest
	name = "security: making for air it can breathe, an officer doesn't drop that to arrest somebody"
	desc = "An officer on its way out of air it can't breathe, cuffs in its bag, somebody wanted for murder across the room. The arrest waits: it gets to air first."
	job = "Security Officer"
	time_limit = 10 SECONDS
	kit_backpack = list(/obj/item/restraints/handcuffs)
	layout = list(
		"#######",
		"#B...C#",
		"#######")
	var/asked = FALSE
	var/mob/living/carbon/human/suspect

/datum/bot_scenario/bm5sec_air_before_arrest/post_spawn()
	suspect = stand_in(first_marker("C"), "Wanted Suspect")
	brain.file_crime(suspect, "Murder", "Killed somebody in the bar.", BOT_CRIME_MURDER)

/datum/bot_scenario/bm5sec_air_before_arrest/make_goal()
	return null

/datum/bot_scenario/bm5sec_air_before_arrest/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(asked)
		return BOT_GYM_PENDING
	asked = TRUE
	var/datum/bot_goal/seek_air/out = new
	brain.current_goal = out
	brain.state = BOT_STATE_GOAL
	var/arresting = brain.begin_arrest(suspect)
	var/datum/bot_goal/now = brain.current_goal
	log_line("arrest started [arresting ? "yes" : "no"] ([brain.arrest_refusal_note]); goal now [now ? now.type : "nothing"]")
	if(arresting)
		brain.end_arrest("the scenario's seen it")
	brain.drop_goals("the scenario's seen what it chose")
	brain.state = BOT_STATE_WANDER
	if(arresting || now != out)
		fail_reason = "dropped getting to air for the arrest"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/bm5sec_air_before_arrest/release_run()
	qdel(suspect)
	suspect = null
	. = ..()

// ---------------------------------------------------------------------------------------------
// An officer that can't reach a suspect doesn't start the same arrest over at once (goals/security_patrol.dm on_arrest_pursuit_failed())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5sec_no_path_rest
	name = "security: an officer with no way to a suspect behind glass doesn't start the same arrest over at once"
	desc = "Bot Shift 2026-12-02 (round-03.11.32): Riley Osei found no way to Glenn Asker, wanted for trespassing behind the Cargo desk five tiles off, ended the arrest (\"no path to suspect\") and started it again the same second, every 3 s for 3m 49s, stood still in the Cargo Office. Here the suspect stands boxed in by windows, in plain sight: the officer gives up once and leaves them be."
	job = "Security Officer"
	kit_backpack = list(/obj/item/restraints/handcuffs)
	time_limit = 45 SECONDS
	layout = list(
		"###########",
		"#.........#",
		"#.B....WWW#",
		"#......WKW#",
		"#......WWW#",
		"#.........#",
		"###########")
	var/mob/living/carbon/human/suspect
	var/gave_up_at = 0

/datum/bot_scenario/bm5sec_no_path_rest/post_spawn()
	suspect = stand_in(first_marker("K"), "Wes Walledin")
	var/datum/bot_wanted/W = new
	W.severity = BOT_CRIME_MINOR
	W.crime = "Trespassing"
	W.last_seen = get_turf(suspect)
	W.last_seen_at = world.time
	GLOB.bot_security_wanted[WEAKREF(suspect)] = W
	brain.gym_scripted = FALSE //on patrol between arrests, eyes open (try_spot_wanted()), as in a round
	brain.begin_arrest(suspect)

/datum/bot_scenario/bm5sec_no_path_rest/make_goal()
	return null //the arrest is the job

/datum/bot_scenario/bm5sec_no_path_rest/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/arrests = 0
	for(var/line in transcript)
		if(findtext(line, "moving to arrest"))
			arrests++
		if(!gave_up_at && findtext(line, "no path to suspect"))
			gave_up_at = world.time
	if(arrests > 1)
		fail_reason = "started the same arrest again after finding no way to them ([arrests] times)"
		return BOT_GYM_FAIL
	return (gave_up_at && world.time > gave_up_at + 25 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/bm5sec_no_path_rest/release_run()
	GLOB.bot_security_wanted -= WEAKREF(suspect)
	qdel(suspect)
	suspect = null
	. = ..()

/// Bot Shift fixes_after_1202 run4: a traitor after Alex Reyes (Cam Oyelaran) planned its route through Xenobiology's outer door, which the
/// lab's airlock controller keeps bolted between cycles, and swiped its emag at it. The card doesn't open a bolted airlock: emag_act() leaves
/// it shut, bolted and with no power, for good. Both scientists inside were shut in for the last 26 minutes of the shift, and the traitor
/// never got in either.
/datum/bot_scenario/fixes1112/ae_duty/traitor/bm5sec_emag_not_bolted
	name = "traitor: the emag goes through a door its ID doesn't open, never one that's bolted (the card would seal it for good)"
	desc = "A hand teleporter for the stealing, two ways to it: the short one through a bolted door, the long one through a door for the Captain. It goes the long way and swipes the card there. The bolted door is left as it was."
	layout = list(
		"#######",
		"#B.D.I#",
		"#.###.#",
		"#..D..#",
		"#######")
	time_limit = 120 SECONDS
	var/obj/machinery/door/airlock/bolted
	var/obj/machinery/door/airlock/other

/datum/bot_scenario/fixes1112/ae_duty/traitor/bm5sec_emag_not_bolted/setup()
	var/turf/loot = first_marker("I")
	for(var/turf/T in markers["D"])
		var/obj/machinery/door/airlock/A = locate() in T
		if(!A)
			continue
		A.req_access = list(ACCESS_CAPTAIN)
		if(A.y == loot.y)
			bolted = A
		else
			other = A
	bolted?.bolt()
	place("I", new /obj/item/hand_tele(loot))

/datum/bot_scenario/fixes1112/ae_duty/traitor/bm5sec_emag_not_bolted/post_spawn()
	..()
	set_steal_objective(/obj/item/hand_tele)

/datum/bot_scenario/fixes1112/ae_duty/traitor/bm5sec_emag_not_bolted/check()
	if(!bolted || !other)
		fail_reason = "setup: the two doors weren't found"
		return BOT_GYM_FAIL
	if(bolted.obj_flags & EMAGGED)
		fail_reason = "swiped the card at the bolted door: it's sealed for good"
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!(locate(/obj/item/hand_tele) in bot.GetAllContents()))
		return BOT_GYM_PENDING
	log_line("got the teleporter, the bolted door left as it was[(other.obj_flags & EMAGGED) ? ", the Captain's door swiped" : ""]")
	return BOT_GYM_PASS

/// Bot Shift fixes_after_1202 run4, after the card: Xenobiology's outer door emagged (it never opens again, open() in airlock.dm), its
/// bolts up. The two scientists shut in called to be let out, and four bots came to open it 30 times, each saying "Door's open." at the
/// shut door. Nobody comes for a door nobody can open: the one shut in says on the radio that the door's dead, for Engineering.
/datum/bot_scenario/bm5sec_dead_door
	name = "shut in: behind an emagged door nobody can open, it says the door's dead, and nobody comes to \"open\" it"
	desc = "Shut in a room whose only door has been emagged (it never opens again), a colleague with the access across the room. The colleague doesn't come to open it and say it's open; the one shut in says on the radio that the door's dead."
	job = "Scientist"
	layout = list(
		"#########",
		"#B..D..C#",
		"#########")
	time_limit = 60 SECONDS
	var/obj/machinery/door/airlock/door
	var/mob/living/carbon/human/rescuer

/datum/bot_scenario/bm5sec_dead_door/setup()
	door = first_placed("D")
	door.req_access = list(ACCESS_CAPTAIN)
	door.obj_flags |= EMAGGED //as emag_act() leaves it, its bolts since lifted by the controller that cycles it, as at Xenobiology
	door.update_icon()

/datum/bot_scenario/bm5sec_dead_door/post_spawn()
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_shut_in_look = 0
	rescuer = second_bot(first_marker("C"), "Res Cuer")
	var/obj/item/card/id/C = new(rescuer)
	C.access = list(ACCESS_CAPTAIN)
	rescuer.equip_to_slot_or_del(C, ITEM_SLOT_ID)

/datum/bot_scenario/bm5sec_dead_door/make_goal()
	return null

/datum/bot_scenario/bm5sec_dead_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_brain/theirs = rescuer?.bot_brain
	if(theirs && (istype(theirs.current_goal, /datum/bot_goal/answer_call) || istype(theirs.current_goal, /datum/bot_goal/hold_door)))
		fail_reason = "the colleague came to open a door that never opens"
		return BOT_GYM_FAIL
	if(bot_transcript_said("won't open for anybody"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec_dead_door/on_timeout()
	fail_reason = "shut in a minute and never said the door's dead"
	return BOT_GYM_FAIL

/// Bot Shift fixes_after_1202b run4 (Blake Ferreira): the armory open to Security, an officer in Brig Control tried the door out (armory
/// access, which it hasn't) five times a second, half a minute at a time: clear_one_blocker() waited for "the Warden holding it" and nobody
/// was. Station-wide, for the global it sets (GLOB.bot_armory_open_until): run by name.
/datum/bot_scenario/bm5sec_armory_door_nobody_holding
	name = "security: the armory open and nobody holding its door, an officer doesn't stand trying it for good"
	desc = "The armory's open to Security, the officer behind an armory door its ID doesn't open with nobody near to hold it, going out. It tries the door a few times and gives that way up, and the next walks keep clear of it (failed_blockers), not back at it stroll after stroll."
	job = "Security Officer"
	station_wide = TRUE
	time_limit = 20 SECONDS
	layout = list(
		"#########",
		"#B..D..X#",
		"#########")
	var/was_open_until

/datum/bot_scenario/bm5sec_armory_door_nobody_holding/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ARMORY)

/datum/bot_scenario/bm5sec_armory_door_nobody_holding/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	was_open_until = GLOB.bot_armory_open_until
	GLOB.bot_armory_open_until = world.time + 5 MINUTES

/datum/bot_scenario/bm5sec_armory_door_nobody_holding/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("X"))

/datum/bot_scenario/bm5sec_armory_door_nobody_holding/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("giving up on /datum/bot_goal/walk_up_to"))
		return BOT_GYM_PENDING
	var/obj/machinery/door/airlock/A = first_placed("D")
	// Down as one that won't open, or not a way for its routes in the first place (nobody near to open it, bot_doors.dm)
	if(LAZYACCESS(brain.failed_blockers, A) <= world.time && A.CanAStarPass(bot.get_idcard(TRUE), get_dir(A, bot), bot))
		fail_reason = "gave the walk up, but the next one would go to the same door: it isn't down as one that won't open"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/bm5sec_armory_door_nobody_holding/on_timeout()
	var/tries = 0
	for(var/line in transcript)
		if(findtext(line, "obstruction check: door") && findtext(line, "is dense"))
			tries++
	fail_reason = "still at the door after [tries] tries"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5sec_armory_door_nobody_holding/release_run()
	GLOB.bot_armory_open_until = was_open_until
	. = ..()

/// Officers in for the armory's guns at red alert, through doors held open for them, shut in when they swung to: Lee Montague 82 s in the
/// Armory and Micah Pemberton 79 s in Brig Control (fixes_after_1202b run5), Noel Abernathy 151 s in Brig Control (head_37a7 run6). Every
/// stroll and errand went out at the same armory door, waited for "the Warden holding it", and the next walk did the same. Now a door
/// nobody's near to hold is given up and kept clear of, so the officer counts as shut in and asks to be let out. Station-wide, for the
/// global it sets (GLOB.bot_armory_open_until): run by name.
/datum/bot_scenario/bm5sec_shut_in_the_armory
	name = "security: an officer shut in behind the armory's door, the armory open and nobody near to hold it, asks to be let out"
	desc = "The armory's open to Security, the officer in a room behind an armory door its ID doesn't open, nobody about who could open it, nothing to do. It tries the door on its way out, gives it up, and asks over the radio to be let out: not a fresh walk at the same door every few seconds."
	job = "Security Officer"
	station_wide = TRUE
	time_limit = 90 SECONDS
	layout = list(
		"#########",
		"#B..D...#",
		"#########")
	var/was_open_until

/datum/bot_scenario/bm5sec_shut_in_the_armory/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ARMORY)

/datum/bot_scenario/bm5sec_shut_in_the_armory/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	was_open_until = GLOB.bot_armory_open_until
	GLOB.bot_armory_open_until = world.time + 5 MINUTES
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_shut_in_look = world.time + 15 SECONDS

/datum/bot_scenario/bm5sec_shut_in_the_armory/make_goal()
	return null

/datum/bot_scenario/bm5sec_shut_in_the_armory/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/airlock/A = first_placed("D")
	if(!A.density)
		return BOT_GYM_PENDING
	if(bot_transcript_said("called for a locked in"))
		var/tries = 0
		for(var/line in transcript)
			if(findtext(line, "obstruction check: door") && findtext(line, "is dense"))
				tries++
		log_line("asked to be let out, [tries] tries at the door first")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec_shut_in_the_armory/on_timeout()
	var/tries = 0
	for(var/line in transcript)
		if(findtext(line, "obstruction check: door") && findtext(line, "is dense"))
			tries++
	fail_reason = "never asked to be let out: [tries] tries at the door"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5sec_shut_in_the_armory/release_run()
	GLOB.bot_armory_open_until = was_open_until
	. = ..()

/// Bot Shift watch1-3, found by the Bot Watch (crit_untreated): prisoners down in crit kept by the Brig's front door for a doctor, and in
/// 36 of 38 "No answer from Medical". The officer asked on Medical's channel, ":m Can a doctor come?", and its headset hasn't got it: the
/// line went nowhere, and no doctor ever heard. It goes out on the common channel now (bot_channel_line(), bot_chat.dm). On the station,
/// for its telecomms (an arena's level has none, and the gym counts a call made there as heard whatever became of it): run by name.
/datum/bot_scenario/bm5sec_doctor_call_gets_out
	name = "security: an officer's call for a doctor gets out over the radio, its headset having no Medical channel"
	desc = "An officer with a Security headset, in a hallway on the station, asks for a doctor for a prisoner. The line goes out over telecomms where Medical can hear it: not on a channel the headset hasn't got, and nowhere."
	job = "Security Officer"
	station_wide = TRUE
	time_limit = 30 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/said_at = 0

/datum/bot_scenario/bm5sec_doctor_call_gets_out/post_spawn()
	if(bot.ears)
		qdel(bot.ears)
	bot.equip_to_slot_or_del(new /obj/item/radio/headset/headset_sec(bot), ITEM_SLOT_EARS)
	var/area/hall = locate(/area/hallway/primary/central) in GLOB.sortedAreas
	for(var/turf/open/T in hall)
		if(!is_blocked_turf(T, TRUE) && !bot_turf_is_deadly(T))
			bot.forceMove(T)
			break

/datum/bot_scenario/bm5sec_doctor_call_gets_out/make_goal()
	return null

/datum/bot_scenario/bm5sec_doctor_call_gets_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!istype(get_area(bot), /area/hallway/primary/central))
		fail_reason = "setup: not in the station's hallway ([get_area_name(bot, TRUE)])"
		return BOT_GYM_FAIL
	if(!said_at)
		said_at = world.time
		bot_say(bot, ":m Pat Prisoner is down in cuffs in the Courtroom, just inside the front door. Can a doctor come? I'll let you in.")
		return BOT_GYM_PENDING
	if(GLOB.bot_radio_carried[REF(bot)] >= said_at)
		log_line("the call got out over the radio")
		return BOT_GYM_PASS
	if(world.time > said_at + 8 SECONDS)
		var/obj/item/radio/R = bot.ears
		fail_reason = "the call never got out over the radio (its headset's channels: [istype(R) ? english_list(R.channels) : "no headset"])"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Bot Shift n1213d run12: Perry Nakata, wanted for murder, on 5 health with nothing in his hands, was shut in the execution room behind
/// glass. Two officers held their distance from him for 3 minutes, waiting for a shot through the glass, till the arrest ran out.
/datum/bot_scenario/bm5sec_murderer_nearly_dead
	name = "security: a murder suspect who's empty-handed and nearly dead gets walked up to and cuffed"
	desc = "An officer with cuffs and no gun, and somebody wanted for murder five tiles off, on 10 health with nothing in their hands. It goes up to them and cuffs them, without waiting at a distance for the others."
	job = "Security Officer"
	kit_backpack = list(/obj/item/restraints/handcuffs)
	time_limit = 30 SECONDS
	layout = list(
		"#########",
		"#B.....C#",
		"#########")
	var/mob/living/carbon/human/suspect

/datum/bot_scenario/bm5sec_murderer_nearly_dead/post_spawn()
	for(var/obj/item/gun/G in bot.GetAllContents())
		qdel(G)
	suspect = stand_in(first_marker("C"), "Wes Walledin")
	suspect.adjustToxLoss(90) //no limb holds more than its share of brute or burn
	log_line("suspect on [suspect.health] health")
	brain.file_crime(suspect, "Murder", "Killed somebody in the bar.", BOT_CRIME_MURDER)

/datum/bot_scenario/bm5sec_murderer_nearly_dead/make_goal()
	brain.begin_arrest(suspect)
	return null

/datum/bot_scenario/bm5sec_murderer_nearly_dead/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(suspect) || suspect.stat == DEAD)
		fail_reason = "the suspect died"
		return BOT_GYM_FAIL
	return suspect.handcuffed ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/bm5sec_murderer_nearly_dead/on_timeout()
	fail_reason = "never cuffed them: [get_dist(bot, suspect)] tiles off, [brain.state == BOT_STATE_ARREST ? "still on the arrest" : "off the arrest"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5sec_murderer_nearly_dead/release_run()
	qdel(suspect)
	suspect = null
	. = ..()
