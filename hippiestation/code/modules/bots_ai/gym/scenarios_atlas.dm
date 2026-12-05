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
