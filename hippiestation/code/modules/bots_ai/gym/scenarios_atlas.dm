// Gym tests of the atlas (foundation/atlas.dm, bm8_runs/atlas_plan.md stage 1): each guess the atlas replaced, set up the way it guessed
// wrong.

// ---------------------------------------------------------------------------------------------
// The free cell (security_patrol.dm find_free_brig_cell(), bot_get_cell_interior())
// ---------------------------------------------------------------------------------------------

/// A deep cell with somebody at the back of it, and an empty one further off. The old guess at a cell's inside filled at most four tiles
/// from the door: somebody at the back of a deeper cell wasn't in it, and the cell read as free.
/datum/bot_scenario/bm5sec/escort/deep_cell
	name = "atlas: a cell with somebody at the back of it isn't free, the prisoner goes to the empty one"
	desc = "Two cells off the corridor: the near one six tiles deep with somebody stood at the back, the far one empty. The officer takes the prisoner to the far cell, not in with the one at the back of the near one."
	time_limit = 70 SECONDS
	layout = list(
		"#################",
		"#BC..i......j...#",
		"####d#######e####",
		"###...#####...###",
		"###..l#####..k###",
		"###...###########",
		"###...###########",
		"###...###########",
		"###.O.###########",
		"#################")
	var/mob/living/carbon/human/occupant
	var/obj/machinery/door_timer/far_timer
	var/obj/machinery/door/window/brigdoor/near_door
	var/obj/machinery/door/window/brigdoor/far_door

/datum/bot_scenario/bm5sec/escort/deep_cell/setup()
	..()
	near_door = first_placed("d")
	var/id = "gymcell[rand(1, 99999)]"
	far_door = new /obj/machinery/door/window/brigdoor/security/cell(first_marker("e"))
	far_door.dir = SOUTH
	far_door.id = id
	place("e", far_door)
	var/obj/structure/closet/secure_closet/brig/far_locker = new(first_marker("k"))
	far_locker.id = id
	place("k", far_locker)
	far_timer = new(first_marker("j"))
	far_timer.id = id
	far_timer.targets = list(far_door, far_locker)
	far_timer.stat &= ~BROKEN
	place("j", far_timer)

/datum/bot_scenario/bm5sec/escort/deep_cell/post_spawn()
	..()
	var/datum/bot_wanted/W = GLOB.bot_security_wanted[WEAKREF(prisoner)]
	W.crime = "Theft" //not in for violence either way: the near cell is taken, not shared
	occupant = stand_in(first_marker("O"), "Olly Occupant")

/datum/bot_scenario/bm5sec/escort/deep_cell/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/at = get_turf(prisoner)
	var/list/near_cell = atlas_cell_tiles(near_door)
	if(near_cell && (at in near_cell))
		fail_reason = "took the prisoner into the near cell, where somebody already was"
		return BOT_GYM_FAIL
	var/list/far_cell = atlas_cell_tiles(far_door)
	if(far_cell && (at in far_cell) && bot_transcript_said("brig_prisoner succeeded"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/escort/deep_cell/check_at_the_end()
	fail_reason = "never booked the prisoner into the empty cell ([goal_attempts] walks)"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5sec/escort/deep_cell/release_run()
	if(!QDELETED(far_timer) && far_timer.timing)
		far_timer.timer_end(forced = TRUE)
	GLOB.bot_brig_sentences -= far_timer
	GLOB.bot_brig_cell_interiors -= far_timer
	return ..()

// ---------------------------------------------------------------------------------------------
// A department's front door (bot_collabs.dm department_doorstep())
// ---------------------------------------------------------------------------------------------

/// A crate for a department whose airlock opens on to a room, not a hallway. The old guess wanted a hallway tile outside the airlock:
/// on the Hippie map Cargo's doors open on to the Cargo Office and the Delivery Office, and Medbay's main doors and the Bridge's on to
/// rooms that aren't called hallways (the atlas self-check, 2026-12-05).
/datum/bot_scenario/atlas_crate_to_lobby
	name = "atlas: a crate for a department whose door opens on to a room, not a hallway, is taken to that door"
	desc = "The crate Medical ordered, in a room with Medical's airlock in its far wall (q) and no hallway anywhere. The cargo technician takes it to the airlock and leaves it outside."
	job = "Cargo Technician"
	time_limit = 60 SECONDS
	layout = list(
		"#################",
		"#B.K.......Dqqqq#",
		"#..........#qqqq#",
		"#################")
	var/obj/structure/closet/crate/crate
	var/pack_type
	var/obj/machinery/door/airlock/door

/datum/bot_scenario/atlas_crate_to_lobby/setup()
	var/static/list/packs = list(/datum/supply_pack/materials/diamond20, /datum/supply_pack/materials/titanium20, /datum/supply_pack/materials/metal50)
	pack_type = packs[(run_index - 1) % length(packs) + 1] //runs side by side share the station's lists
	var/datum/supply_pack/P = SSshuttle.supply_packs[pack_type]
	crate = new /obj/structure/closet/crate(first_marker("K"))
	crate.name = P.crate_name
	door = first_placed("D")
	var/area/bot_gym/medbay = new
	medbay.department = "medical"
	for(var/turf/T as anything in markers["q"]) //q: m is a mouse
		var/area/old_area = T.loc
		old_area.contents -= T
		medbay.contents += T
		T.change_area(old_area, medbay)
	GLOB.bot_cargo_deliveries[pack_type] = list("medical", null)

/datum/bot_scenario/atlas_crate_to_lobby/post_spawn()
	give_job_id(list(ACCESS_CARGO, ACCESS_MAINT_TUNNELS))

/datum/bot_scenario/atlas_crate_to_lobby/make_goal()
	return new /datum/bot_goal/deliver_crate(crate)

/datum/bot_scenario/atlas_crate_to_lobby/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(crate))
		fail_reason = "the crate's gone"
		return BOT_GYM_FAIL
	if(isturf(crate.loc) && bot.pulling != crate && get_dist(crate, door) <= 4 && crate.x < door.x && bot_transcript_said("deliver_crate succeeded"))
		return BOT_GYM_PASS //left at the doorstep, a step back from the door, the crate a step behind
	return BOT_GYM_PENDING

/datum/bot_scenario/atlas_crate_to_lobby/release_run()
	GLOB.bot_cargo_deliveries -= pack_type
	return ..()

// ---------------------------------------------------------------------------------------------
// A hole in the hull, seen (foundation/atlas_seen.dm, bot_hazards.dm BOT_HAZARD_SPACED)
// ---------------------------------------------------------------------------------------------

/// The short way to where it's going is through a room with a hole in the hull, and it can see the hole through the window. It goes the long
/// way round. The route search used to know nothing of holes in the hull: a bot walked into the room, found no air, turned back and
/// went to find some, and only kept out of the room once it had (path_crosses_bad_air(), goals/refill_internals.dm).
/datum/bot_scenario/atlas_seen_hole
	name = "atlas: the short way is through a room it can see is open to space, it goes the long way round"
	desc = "An assistant, and where it's going on the far side of a room (q) with a hole in the floor (S), seen through the window in front of it, the room's door beside that. The long way round is the corridor below. It never sets foot in the room."
	job = "Assistant"
	time_limit = 60 SECONDS
	layout = list(
		"###############",
		"#..Dqqqqqqq#..#",
		"#B.WqqqSqqqD.G#",
		"#..Wqqqqqqq#..#",
		"#.###########.#",
		"#.............#",
		"###############")
	var/area/bot_gym/room
	var/went_in = FALSE

/datum/bot_scenario/atlas_seen_hole/setup()
	room = new
	for(var/turf/T as anything in markers["q"] + markers["S"])
		var/area/old_area = T.loc
		old_area.contents -= T
		room.contents += T
		T.change_area(old_area, room)
	bot_note_breach(first_marker("S"))

/datum/bot_scenario/atlas_seen_hole/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/atlas_seen_hole/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_area(bot) == room)
		fail_reason = "walked into the room with the hole in it"
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("G")) <= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/atlas_seen_hole/release_run()
	GLOB.bot_hull_breaches -= first_marker("S")
	return ..()

// ---------------------------------------------------------------------------------------------
// Found in the atlas batch: nobody knocked into the pool by a walk (pushes_into_danger(), bot_movement.dm)
// ---------------------------------------------------------------------------------------------

/// Its only way on is through somebody stood at the edge of the pool, on harm intent (a fight round them): walking into them would push
/// them into the water. It waits behind them, and goes on once they've stepped aside. Batch atl_after run3: a Captain at the poolside was
/// pushed in twice by crew fighting a traitor round it, and drowned.
/datum/bot_scenario/pool_push
	name = "pool: a walk waits behind somebody at the edge of the water, it doesn't knock them in"
	desc = "An assistant walks down a one-tile corridor that turns along the poolside. A man on harm intent stands on the corner tile with the water beyond him. It waits behind him; he steps into an alcove after 8 seconds and it goes on. He never goes in the water."
	job = "Assistant"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#B#a#####",
		"#.#.#####",
		"#M.....G#",
		"#qqqqqqq#",
		"#########")
	var/mob/living/carbon/human/stander
	var/knocked_in = FALSE
	var/stepped_aside_at

/datum/bot_scenario/pool_push/setup()
	for(var/turf/T as anything in markers["q"])
		T.ChangeTurf(/turf/open/pool)

/datum/bot_scenario/pool_push/post_spawn()
	stander = stand_in(first_marker("M"), "Sam Poolside")
	stander.a_intent = INTENT_HARM
	stepped_aside_at = world.time + 8 SECONDS
	RegisterSignal(stander, COMSIG_MOVABLE_MOVED, PROC_REF(stander_moved))

/datum/bot_scenario/pool_push/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/pool_push/proc/stander_moved(atom/movable/mover, atom/old_loc)
	SIGNAL_HANDLER
	if(istype(stander.loc, /turf/open/pool))
		knocked_in = TRUE
		log_line("Sam knocked into the water")

/datum/bot_scenario/pool_push/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(knocked_in)
		fail_reason = "walked into him and knocked him into the water"
		return BOT_GYM_FAIL
	if(stepped_aside_at && world.time >= stepped_aside_at)
		stepped_aside_at = null
		stander.forceMove(first_marker("a"))
		log_line("Sam steps aside")
	if(get_dist(bot, first_marker("G")) <= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/pool_push/release_run()
	if(stander)
		UnregisterSignal(stander, COMSIG_MOVABLE_MOVED)
	return ..()

// ---------------------------------------------------------------------------------------------
// Found in the atlas batch: a table it can't get on to, climbed at once or twice, not for ever (clear_one_blocker(), bot_items.dm)
// ---------------------------------------------------------------------------------------------

/// Its only way on is over a table with a reinforced window along its side of it (a department's delivery desk). The climb can never land:
/// it tries a few times and gives the walk up. Batch atl_after run2: a Warden put behind Robotics' delivery desk climbed at the table 76
/// times in 7 minutes.
/datum/bot_scenario/desk_windoor
	name = "blockers: a table with a window on its side is tried a few times, not climbed at for ever"
	desc = "An assistant in a pocket whose one way out is over a table with a reinforced window along its side of it. It gives the walk up after a few failed climbs."
	job = "Assistant"
	time_limit = 30 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"##t##",
		"#..G#",
		"#####")

/datum/bot_scenario/desk_windoor/setup()
	var/obj/structure/window/reinforced/W = new(first_marker("t"))
	W.setDir(NORTH) //its side of the table: the climb can't land (Meta's Robotics delivery desk has these either side of its windoor)

/datum/bot_scenario/desk_windoor/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/desk_windoor/proc/climbs()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "climbing over"))
			.++

/datum/bot_scenario/desk_windoor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/n = climbs()
	if(n > 4)
		fail_reason = "climbed at the table [n] times"
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("G")) <= 1)
		fail_reason = "got through the windoor"
		return BOT_GYM_FAIL
	if(world.time - start_time >= 25 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Found in the last atlas batch: the Head of Security tipped into the pool three times, and drowned (atl_final run5)
// ---------------------------------------------------------------------------------------------

/// Dragging a crate up a one-tile strip along the pool, with a crewman stood on it: "coming through", and he steps aside (haul_past(),
/// bot_movement.dm). The only dry tile to step to is an alcove; the rest beside him is water. Batch atl_final run5: an officer leading a
/// prisoner up the poolside stepped the Head of Security aside into the water.
/datum/bot_scenario/pool_haul_past
	name = "pool: coming through with a load, the man in the way steps aside on to dry floor, not into the water"
	desc = "An assistant drags a crate up a one-tile strip by the pool. A crewman stands on the strip with water to his east and an alcove to his north-west. He steps into the alcove, never into the water, and the assistant gets by."
	job = "Assistant"
	time_limit = 40 SECONDS
	layout = list(
		"#######",
		"##G####",
		"##.####",
		"#a.qqq#",
		"##Mqqq#",
		"##.qqq#",
		"##.qqq#",
		"##B####",
		"##k####",
		"#######")
	var/mob/living/carbon/human/stander
	var/obj/structure/closet/crate/load
	var/in_water = FALSE

/datum/bot_scenario/pool_haul_past/setup()
	for(var/turf/T as anything in markers["q"])
		T.ChangeTurf(/turf/open/pool)

/datum/bot_scenario/pool_haul_past/post_spawn()
	stander = second_bot(first_marker("M"), "Wren Poolside")
	RegisterSignal(stander, COMSIG_MOVABLE_MOVED, PROC_REF(stander_moved))
	load = new(first_marker("k"))
	bot.start_pulling(load)

/datum/bot_scenario/pool_haul_past/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/pool_haul_past/proc/stander_moved(atom/movable/mover, atom/old_loc)
	SIGNAL_HANDLER
	log_line("Wren moved to [bot_coord(get_turf(stander))]")
	if(istype(stander.loc, /turf/open/pool))
		in_water = TRUE

/datum/bot_scenario/pool_haul_past/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(in_water)
		fail_reason = "the man in the way was stepped aside into the water"
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("G")) <= 1)
		if(bot.pulling != load)
			fail_reason = "got there without the crate"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/pool_haul_past/release_run()
	if(stander)
		UnregisterSignal(stander, COMSIG_MOVABLE_MOVED)
	return ..()

/// A step past a corner of the pool, as a walk takes one: the bot on the poolside steps diagonally to the dry tile beyond the corner, then
/// drags a man along the edge behind it the same way. A diagonal move is two straight steps, the up-or-down one first (atom/movable/Move()),
/// and that one was into the water at the corner: a fall (pool_main.dm). Batch atl_final run5: the Head of Security climbed out by the
/// filter and its walk tipped it back in twice, and a medic dragging it along the edge drew it back in again.
/datum/bot_scenario/pool_corner_step
	name = "pool: a diagonal step past the corner of the pool goes round by the dry side, for the bot and for a man it drags"
	desc = "An assistant on the poolside steps diagonally past the pool's corner to dry floor, then steps down the dry strip dragging a man behind it. Neither ends up in the water."
	job = "Assistant"
	time_limit = 20 SECONDS
	layout = list(
		"#####",
		"#.B.#",
		"#.qq#",
		"#.qq#",
		"#.qq#",
		"#####")
	var/mob/living/carbon/human/dragged
	var/stage = 0
	var/turf/start

/datum/bot_scenario/pool_corner_step/setup()
	for(var/turf/T as anything in markers["q"])
		T.ChangeTurf(/turf/open/pool)

/datum/bot_scenario/pool_corner_step/make_goal()
	return null

/datum/bot_scenario/pool_corner_step/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			start = get_turf(bot)
			brain.bot_step_towards(get_step(start, SOUTHWEST))
			stage = 1
		if(1)
			if(istype(bot.loc, /turf/open/pool))
				fail_reason = "stepped past the corner into the water"
				return BOT_GYM_FAIL
			if(get_turf(bot) != get_step(start, SOUTHWEST))
				fail_reason = "the step past the corner didn't land: at [bot_coord(get_turf(bot))]"
				return BOT_GYM_FAIL
			log_line("stepped past the corner on to dry floor")
			dragged = stand_in(start, "Wren Dragged")
			bot.start_pulling(dragged)
			if(bot.pulling != dragged)
				fail_reason = "couldn't take hold of the man"
				return BOT_GYM_FAIL
			brain.bot_step_towards(get_step(bot, SOUTH))
			stage = 2
		if(2)
			if(istype(dragged.loc, /turf/open/pool))
				fail_reason = "the man it dragged went into the water at the corner"
				return BOT_GYM_FAIL
			if(istype(bot.loc, /turf/open/pool))
				fail_reason = "stepped into the water dragging him"
				return BOT_GYM_FAIL
			if(get_turf(dragged) != get_step(start, SOUTHWEST))
				fail_reason = "the man it dragged didn't follow: at [bot_coord(get_turf(dragged))]"
				return BOT_GYM_FAIL
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Found in the last atlas batch: an engineer routed through a burning Library (atl_final run6)
// ---------------------------------------------------------------------------------------------

/// A room with a fire in one corner between the bot and where it's going, and a longer way round by the hallway. The flames were all a
/// route kept off (BOT_HAZARD_FIRE, bot_hazards.dm): in batch atl_final run6 an engineer on its way to an air alarm was routed through
/// MetaStation's Library, alight behind its door, opened the door on it and burned to death in there. The floor near the flames in their
/// room is off the routes now too (BOT_HAZARD_FIRE_ROOM).
/datum/bot_scenario/fire_room_goes_round
	name = "in the flames: on its way past a room with a fire in it, it goes round by the hallway, not through the room"
	desc = "An assistant walks to the far side of a room with a plasma fire in one corner. The way through the room is shorter, the hallway round it longer. It never sets foot in the room."
	job = "Assistant"
	time_limit = 30 SECONDS
	// n: the room. h: alight. D: the room's doors.
	layout = list(
		"#################",
		"#...............#",
		"#.#############.#",
		"#.#nnnnnnnnnnn#.#",
		"#BDnnnnnnnnnnnDG#",
		"###nnnnnnnnnnn###",
		"###nnnnnnnnnnn###",
		"###hhhnnnnnnnn###",
		"#################")
	var/list/room = list()
	var/went_in = FALSE

/datum/bot_scenario/fire_room_goes_round/setup()
	for(var/turf/T as anything in markers["n"] + markers["h"])
		room[T] = TRUE

/datum/bot_scenario/fire_room_goes_round/post_spawn()
	for(var/turf/open/T in markers["h"])
		T.air.moles[/datum/gas/plasma] = 20
		T.air.moles[/datum/gas/oxygen] = 40
		T.air.temperature = 1000
		T.air_update_turf()
		T.hotspot_expose(1000, 500)
	bot_refresh_hazards() //on the map now, not up to three seconds on: the goal's route is planned next
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))

/datum/bot_scenario/fire_room_goes_round/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/fire_room_goes_round/proc/bot_moved(atom/movable/mover, atom/old_loc)
	SIGNAL_HANDLER
	if(room[get_turf(bot)] && !went_in)
		went_in = TRUE
		log_line("walked into the burning room at [bot_coord(get_turf(bot))]")

/datum/bot_scenario/fire_room_goes_round/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(went_in)
		fail_reason = "walked through the room on fire"
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("G")) <= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/fire_room_goes_round/release_run()
	if(bot)
		UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	return ..()

// ---------------------------------------------------------------------------------------------
// Found in a Bot Shift: an engineer crushed by the cargo shuttle coming in (drill_customer run2)
// ---------------------------------------------------------------------------------------------

/// A shuttle's landing ripples (code/modules/shuttle/ripple.dm) come up across a room between the bot and where it's going, with a way
/// round them at one end. The shimmer is there ten seconds before the shuttle, and whatever stands there when it lands is crushed: an
/// engineer walking through space on Hippie crossed the cargo shuttle's dock as it came in (Bot Shift drill_customer run2, Morgan Vance).
/datum/bot_scenario/shuttle_landing_goes_round
	name = "a shuttle coming in: its landing ripples come up across the way, it goes round them"
	desc = "An assistant sets off across a room; two steps on, a shuttle's ripples come up over the middle of it, all but one end. It never steps on them."
	job = "Assistant"
	time_limit = 30 SECONDS
	// k: where the shuttle lands.
	layout = list(
		"##################",
		"#................#",
		"#....kkkkkkkkkk..#",
		"#B...kkkkkkkkkk.G#",
		"#....kkkkkkkkkk..#",
		"#....kkkkkkkkkk..#",
		"##################")
	var/list/ripples = list()
	var/stepped_on = FALSE
	var/steps = 0

/datum/bot_scenario/shuttle_landing_goes_round/post_spawn()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))

/datum/bot_scenario/shuttle_landing_goes_round/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/shuttle_landing_goes_round/proc/bot_moved(atom/movable/mover, atom/old_loc)
	SIGNAL_HANDLER
	var/turf/T = get_turf(bot)
	// Two steps on its way, its route planned straight across: the ripples come up
	if(++steps == 2)
		for(var/turf/K as anything in markers["k"])
			ripples += new /obj/effect/abstract/ripple(K, SHUTTLE_RIPPLE_TIME)
		log_line("the ripples come up, the bot at [bot_coord(T)]")
	if(!stepped_on && (locate(/obj/effect/abstract/ripple) in T))
		stepped_on = TRUE
		log_line("stepped on the landing ripples at [bot_coord(T)]")

/datum/bot_scenario/shuttle_landing_goes_round/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(stepped_on)
		fail_reason = "stepped on where the shuttle's landing"
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("G")) <= 1)
		if(!length(ripples))
			fail_reason = "got there in under two steps: the ripples never came up"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/shuttle_landing_goes_round/release_run()
	if(bot)
		UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	for(var/obj/effect/abstract/ripple/R as anything in ripples)
		qdel(R)
	ripples.Cut()
	return ..()

/// The ripples come up under it, with it stood in the middle with nothing to do: it gets off them before the shuttle's due.
/datum/bot_scenario/shuttle_landing_gets_off
	name = "a shuttle coming in: its landing ripples come up under it, it gets off them"
	desc = "An assistant stands in a room with nothing to do; a shuttle's ripples come up all round it. It's off them well inside the ten seconds the shuttle takes."
	job = "Assistant"
	time_limit = 15 SECONDS
	layout = list(
		"###########",
		"#.........#",
		"#..kkkkk..#",
		"#..kkkkk..#",
		"#..kkBkk..#",
		"#..kkkkk..#",
		"#..kkkkk..#",
		"#.........#",
		"###########")
	var/list/ripples = list()
	var/came_up_at = 0

/datum/bot_scenario/shuttle_landing_gets_off/make_goal()
	return null

/datum/bot_scenario/shuttle_landing_gets_off/post_spawn()
	for(var/turf/T as anything in markers["k"] + list(first_marker("B")))
		ripples += new /obj/effect/abstract/ripple(T, SHUTTLE_RIPPLE_TIME)
	came_up_at = world.time

/datum/bot_scenario/shuttle_landing_gets_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!(locate(/obj/effect/abstract/ripple) in get_turf(bot)))
		log_line("off the ripples [DisplayTimeText(world.time - came_up_at)] after they came up")
		return BOT_GYM_PASS
	if(world.time > came_up_at + 6 SECONDS)
		fail_reason = "still on the landing ripples 6 s after they came up"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/shuttle_landing_gets_off/release_run()
	for(var/obj/effect/abstract/ripple/R as anything in ripples)
		qdel(R)
	ripples.Cut()
	return ..()
