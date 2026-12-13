// Bot Gym scenarios for building mechs (goals/mech_build.dm). Layout letters: k the exosuit fabricator (it prints onto the tile
// below it), a metal (fifty sheets a stack), u glass, h the tools (wrench, screwdriver, wirecutters, a welder, cable), y the boards
// and parts (both Ripley boards, a scanning module, a capacitor, a cell).

/datum/bot_scenario/mech_ripley
	name = "robotics: builds a Ripley from scratch and fits it a drill"
	desc = "A Roboticist in a lab with an empty exosuit fabricator, three stacks of metal, one of glass, the tools, both Ripley boards and the stock parts. It feeds the fabricator, prints the chassis and the parts, puts them together and works through every step the chassis asks for until the Ripley stands up, then prints a drill and fits it."
	job = "Roboticist"
	layout = list(
		"############",
		"#B..k......#",
		"#..........#",
		"#.aaau.....#",
		"#.hhy......#",
		"############")
	time_limit = 6 MINUTES
	max_goal_attempts = 4

/datum/bot_scenario/mech_ripley/setup()
	var/obj/machinery/mecha_part_fabricator/F = new /obj/machinery/mecha_part_fabricator/steady(first_marker("k")) //one that doesn't malfunction (scenarios_robotics.dm)
	F.setDir(SOUTH)
	place("k", F)
	for(var/turf/T in markers["a"])
		place("a", new /obj/item/stack/sheet/metal(T, 50))
	for(var/turf/T in markers["u"])
		place("u", new /obj/item/stack/sheet/glass(T, 50))
	var/turf/tools = first_marker("h")
	for(var/path in list(/obj/item/wrench, /obj/item/screwdriver, /obj/item/wirecutters, /obj/item/weldingtool/largetank))
		place("h", new path(tools))
	place("h", new /obj/item/stack/cable_coil(tools, 30))
	var/turf/parts = first_marker("y")
	for(var/path in list(/obj/item/circuitboard/mecha/ripley/main, /obj/item/circuitboard/mecha/ripley/peripherals, /obj/item/stock_parts/scanning_module, /obj/item/stock_parts/capacitor, /obj/item/stock_parts/cell/high))
		place("y", new path(parts))

/datum/bot_scenario/mech_ripley/post_spawn()
	give_job_id(list(ACCESS_ROBOTICS, ACCESS_RESEARCH))

/datum/bot_scenario/mech_ripley/make_goal()
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/build_ripley"))
	if(!D)
		log_line("there's no such duty")
	else if(!D.try_start(brain))
		log_line("the duty didn't start")
	return null

/datum/bot_scenario/mech_ripley/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/mecha/working/ripley/R in arena_area)
		if(bot_mech_drill(R))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The gym's own errand for driving: to the exosuit, in, and to G in it.
/datum/bot_goal/gym_drive_mech
	lawful = TRUE
	doing = "driving the Ripley"
	var/turf/drive_to

/datum/bot_goal/gym_drive_mech/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	var/datum/bot_step/move_to/drive = new
	drive.step_target = drive_to
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/gym_climb_in(), drive)
	return list(S)

/datum/bot_step/gym_climb_in/execute(datum/bot_brain/bot)
	return bot.climb_into_mech(bot.current_goal?.target) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_scenario/mech_drive
	name = "mech: climbs into a Ripley and drives it through a door"
	desc = "A Ripley stands by the bot, and the far end is through an airlock. It climbs in and drives there, the Ripley opening the door for its ID."
	job = "Shaft Miner"
	layout = list(
		"############",
		"#B.k...D..G#",
		"############")
	time_limit = 40 SECONDS

/datum/bot_scenario/mech_drive/setup()
	place("k", new /obj/mecha/working/ripley(first_marker("k")))

/datum/bot_scenario/mech_drive/make_goal()
	var/obj/mecha/M = first_placed("k")
	if(goal_attempts > 2 || QDELETED(M))
		return null
	var/datum/bot_goal/gym_drive_mech/G = new
	G.target = M
	G.drive_to = first_marker("G")
	return G

/datum/bot_scenario/mech_drive/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/mecha/M = first_placed("k")
	if(M?.occupant == bot && get_dist(M, first_marker("G")) <= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift drill (mech-drill=1): a Ripley waiting in Robotics from the start, for the trips that use one (goals/mech_pilot.dm).
/datum/bot_shift/muster()
	. = ..()
	if(!world.params["mech-drill"])
		return
	for(var/area/science/robotics/A in world)
		for(var/turf/open/floor/T in A)
			if(T.density || (locate(/obj/machinery) in T) || (locate(/obj/structure) in T))
				continue
			var/obj/mecha/working/ripley/R = new(T)
			var/obj/item/mecha_parts/mecha_equipment/drill/D = new(T)
			D.attach(R)
			note("mech drill: a Ripley with a drill waiting at [R.x],[R.y] in [A.name]")
			return

// The mech miner (goals/mining_mech.dm), without the shuttle. Letters as for digging on foot (R rock, O iron, l lava), and Y the Ripley
// Hippie's Mining keeps: drill, clamp, ore box and scanner fitted.
/datum/bot_scenario/mining/mech
	name = "mech miner: drills the seams the Ripley's scanner shows, and the ore goes into its box"
	desc = "Three seams of iron in a bank of rock. The miner climbs into the Ripley, drives over and drills them out; the ore goes straight into the box in the hold."
	kit_hands = list()
	kit_backpack = list()
	time_limit = 90 SECONDS
	layout = list(
		"############",
		"#B.Y.......#",
		"#......RROR#",
		"#.....RROOR#",
		"#......RRRR#",
		"############")
	var/obj/mecha/working/ripley/R

/datum/bot_scenario/mining/mech/setup()
	..()
	for(var/turf/T in markers["Y"])
		R = new /obj/mecha/working/ripley/mining_roundstart(T)
		place("Y", R)

/datum/bot_scenario/mining/mech/make_goal()
	return new /datum/bot_goal/mech_mine(R)

/datum/bot_scenario/mining/mech/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/turf/T in markers["O"])
		if(bot_turf_is_ore(T))
			return BOT_GYM_PENDING
	var/ore = bot_ore_count(bot_mech_ore_box(R))
	if(!ore)
		fail_reason = "the seams are gone but the box is empty"
		return BOT_GYM_FAIL
	log_line("[ore] ore in the box")
	return BOT_GYM_PASS

/// A goliath between it and the seam: it drives off, not at it.
/datum/bot_scenario/mining/mech/goliath
	name = "mech miner: drives off from a goliath rather than fight it"
	desc = "A goliath stands by the only seam. The miner in the Ripley backs off from it instead of drilling it."
	time_limit = 60 SECONDS
	layout = list(
		"##################",
		"#B.Y.............#",
		"#................#",
		"#..........G..OR.#",
		"#.............RR.#",
		"##################")
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast

/datum/bot_scenario/mining/mech/goliath/setup()
	..()
	for(var/turf/T in markers["G"])
		beast = new(T)
		place("G", beast)

/datum/bot_scenario/mining/mech/goliath/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(beast) || beast.health < beast.maxHealth)
		fail_reason = "went at the goliath"
		return BOT_GYM_FAIL
	return brain.mech_retreats ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Back at the station: the box onto the ore machine's input (M, taking from the west), emptied, clamped back up, and the Ripley onto the
/// charger (Z, the port, facing the floor east of it).
/datum/bot_scenario/mech_unload
	name = "mech miner: sets the ore box down on the ore machine, clamps it back and parks on the charger"
	desc = "The Ripley's back with a box of iron. The miner drives it onto the redemption machine's input, sets the box down, waits for it to be emptied, takes it back with the clamp and parks on the charger."
	job = "Shaft Miner"
	time_limit = 90 SECONDS
	layout = list(
		"############",
		"#B.Y......M#",
		"#..........#",
		"#Z.........#",
		"############")
	var/obj/mecha/working/ripley/R
	var/obj/machinery/mineral/ore_redemption/machine

/datum/bot_scenario/mech_unload/setup()
	for(var/turf/T in markers["Y"])
		R = new /obj/mecha/working/ripley/mining_roundstart(T)
		place("Y", R)
		var/obj/structure/ore_box/box = bot_mech_ore_box(R)
		new /obj/item/stack/ore/iron(box, 20)
	for(var/turf/T in markers["M"])
		machine = new(T)
		machine.input_dir = WEST
		machine.output_dir = EAST
		place("M", machine)
	for(var/turf/T in markers["Z"])
		var/turf/floor = get_step(T, EAST)
		floor.ChangeTurf(/turf/open/floor/mech_bay_recharge_floor)
		var/obj/machinery/mech_bay_recharge_port/P = new(T)
		P.setDir(EAST)
		place("Z", P)

/datum/bot_scenario/mech_unload/make_goal()
	return new /datum/bot_goal/mech_unload(R)

/datum/bot_scenario/mech_unload/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/ore_box/box = bot_mech_ore_box(R)
	if(!box || bot_ore_count(box) || !bot_mech_on_charger(R) || brain.in_mech())
		var/obj/structure/ore_box/loose = locate() in get_step(machine, machine.input_dir)
		var/said = "box [box ? "in the hold" : (loose ? "on the input with [bot_ore_count(loose)] ore" : "elsewhere")], machine powered=[machine.powered()] container=[!!machine.materials?.mat_container] processing=[(machine in SSmachines.processing)] panel=[machine.panel_open]"
		if(said != last_said)
			last_said = said
			log_line(said)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/mech_unload
	var/last_said

/// Bot Shift orebox5 run6: a foot miner left its empty ore box on the input, and the Ripley pressed against it for three minutes.
/datum/bot_scenario/mech_unload/stray_box
	name = "mech miner: an empty ore box left on the ore machine's input, it lifts it off with the clamp and sets it down out of the way"
	desc = "Somebody's box is on the input. The miner lifts it into the hold, unloads its own, clamps that back and sets the other box down off the input before parking."
	var/obj/structure/ore_box/stray

/datum/bot_scenario/mech_unload/stray_box/setup()
	..()
	stray = new(get_step(machine, machine.input_dir))

/datum/bot_scenario/mech_unload/stray_box/check()
	. = ..()
	if(. != BOT_GYM_PASS)
		return
	if(stray in R.cargo)
		fail_reason = "kept the other box in the hold"
		return BOT_GYM_FAIL
	if(get_turf(stray) == get_step(machine, machine.input_dir))
		fail_reason = "the other box is on the input again"
		return BOT_GYM_FAIL

/// Bot Shift night7 run12, Devon Whitfield: no charger it could get to, and the Ripley left beside the ore machine's input.
/datum/bot_scenario/mech_unload/no_charger
	name = "mech miner: no charger to park on, it leaves the Ripley off the ore machine's input and the tiles beside it"
	desc = "As the one above with no charger. The box set down, emptied and clamped back, the Ripley's driven a few tiles off before the miner gets out."
	layout = list(
		"############",
		"#B.Y......M#",
		"#..........#",
		"#..........#",
		"############")

/datum/bot_scenario/mech_unload/no_charger/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/ore_box/box = bot_mech_ore_box(R)
	if(!box || bot_ore_count(box) || brain.in_mech() || brain.current_goal)
		return BOT_GYM_PENDING
	var/turf/input = get_step(machine, machine.input_dir)
	if(bot_gym_beside(get_turf(R), input))
		fail_reason = "left the Ripley [get_turf(R) == input ? "on" : "beside"] the ore machine's input"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night4 run12, Toni Achebe: Lavaland's wrecked Ripley ruin put one 180 tiles out in the wastes, and the pilot at the outpost set
/// off for a Ripley it had never seen, found no way there, and tried again every couple of minutes. Letters: Y a fitted Ripley, walled off.
/datum/bot_scenario/mech_unseen_ripley
	name = "mech miner: a Ripley off the station it's never seen or been in isn't the one it goes for"
	desc = "A fitted Ripley behind a wall in the far corner, off the station, that nobody's been in. The miner doesn't count it as its Ripley. Once one of the crew has been in it, it does."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"############",
		"#B......#.Y#",
		"#.......#..#",
		"############")
	var/obj/mecha/working/ripley/R

/datum/bot_scenario/mech_unseen_ripley/setup()
	R = new /obj/mecha/working/ripley/mining_roundstart(first_marker("Y"))
	place("Y", R)

/// No errand: which Ripley it counts as its own is asked directly (mining_ripley())
/datum/bot_scenario/mech_unseen_ripley/issue_goal()
	return

/datum/bot_scenario/mech_unseen_ripley/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 2 SECONDS)
		return BOT_GYM_PENDING
	if(!bot_mech_drill(R) || !bot_mech_clamp(R) || !bot_mech_ore_box(R))
		fail_reason = "SETUP: the Ripley isn't fitted"
		return BOT_GYM_FAIL
	if(R in view(world.view, bot))
		fail_reason = "SETUP: the Ripley's in sight"
		return BOT_GYM_FAIL
	if(brain.mining_ripley() == R)
		fail_reason = "counts a Ripley it's never seen as its own"
		return BOT_GYM_FAIL
	if(!("bot_crew_rode" in R.vars))
		return BOT_GYM_PENDING
	R.vars["bot_crew_rode"] = TRUE
	if(brain.mining_ripley() != R)
		fail_reason = "won't count one the crew's been in"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/mech_doorway_fidget
	name = "mech miner: idle in its Ripley parked in a doorway, it stays in the Ripley"
	desc = "An idle bot steps off a doorway it's stood in. From a Ripley parked in a closet's doorway, that step took the miner out of it into the closet, where it choked (Bot Shift orebox2 run11). The pilot stays in."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#######",
		"#B.D..#",
		"#######")
	var/obj/mecha/working/ripley/ripley
	var/fidgets = 0

/datum/bot_scenario/mech_doorway_fidget/setup()
	ripley = new /obj/mecha/working/ripley/mining_roundstart(first_marker("D"))

/datum/bot_scenario/mech_doorway_fidget/post_spawn()
	bot.forceMove(get_turf(ripley))
	ripley.moved_inside(bot)

/datum/bot_scenario/mech_doorway_fidget/make_goal()
	return null //idle_fidget() from check()

/datum/bot_scenario/mech_doorway_fidget/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.in_mech())
		fail_reason = "stepped out of the Ripley off the doorway"
		return BOT_GYM_FAIL
	if(++fidgets > 5)
		return BOT_GYM_PASS
	brain.next_fidget_time = 0
	brain.idle_fidget()
	return BOT_GYM_PENDING

/datum/bot_scenario/mech_doorway_fidget/release_run()
	if(bot && brain?.in_mech())
		ripley.go_out()
	if(!QDELETED(ripley))
		qdel(ripley)
	. = ..()

/datum/bot_scenario/mech_charger_crate
	name = "mech miner: a crate pushed onto the Ripley's charger, it lifts it off with the clamp and parks on the charger"
	desc = "The mining dock's crate sits beside the charger, and the Ripley's drive in pushed it on to it with the wall behind. The pilot pressed the pedal against it for three minutes (Bot Shift orebox2 run1). Now the clamp puts it in the hold."
	job = "Shaft Miner"
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#B.Y....#",
		"#.......#",
		"#Z......#",
		"#########")
	var/obj/mecha/working/ripley/R
	var/obj/structure/closet/crate/crate

/datum/bot_scenario/mech_charger_crate/setup()
	for(var/turf/T in markers["Y"])
		R = new /obj/mecha/working/ripley/mining_roundstart(T)
		place("Y", R)
	for(var/turf/T in markers["Z"])
		var/turf/floor = get_step(T, EAST)
		floor.ChangeTurf(/turf/open/floor/mech_bay_recharge_floor)
		var/obj/machinery/mech_bay_recharge_port/P = new(T)
		P.setDir(EAST)
		place("Z", P)
		crate = new(get_step(T, EAST))

/datum/bot_scenario/mech_charger_crate/make_goal()
	return new /datum/bot_goal/mech_to_charger(R)

/datum/bot_scenario/mech_charger_crate/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_mech_on_charger(R) || brain.in_mech())
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/mech_charger_crate/on_timeout()
	fail_reason = "the Ripley [bot_mech_on_charger(R) ? "is on the charger" : "isn't on the charger"], the crate [crate?.loc == R ? "in the hold" : "at [bot_coord(crate)]"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/mech_charger_crate/release_run()
	if(R)
		qdel(R)
	. = ..()

// Jesse Okafor's Ripley (Bot Shift batch real_b97_drake run1): the shuttle left as it was driven into the dock's airlock, the pilot climbed
// out there, and nobody got past it to the shuttle for the rest of the round. No mining shuttle in the gym, so the trip's off as soon as
// the miner's in.
/datum/bot_scenario/mech_trip_off
	name = "mech: a trip down with the Ripley that's off once it's in, in a hall a tile wide, it parks the Ripley on the charger"
	desc = "The Ripley stands in a hall a tile wide. The miner climbs in to take it down to Lavaland, and there's no shuttle. It drives it on to the charger before it climbs out, not out of it where it stands."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#B......#",
		"####Y####",
		"####.####",
		"#Z......#",
		"#########")
	var/obj/mecha/working/ripley/R
	var/turf/left_at
	var/been_in = FALSE

/datum/bot_scenario/mech_trip_off/setup()
	for(var/turf/T in markers["Y"])
		R = new /obj/mecha/working/ripley/mining_roundstart(T)
		place("Y", R)
		left_at = T
	for(var/turf/T in markers["Z"])
		var/turf/floor = get_step(T, EAST)
		floor.ChangeTurf(/turf/open/floor/mech_bay_recharge_floor)
		var/obj/machinery/mech_bay_recharge_port/P = new(T)
		P.setDir(EAST)
		place("Z", P)

/datum/bot_scenario/mech_trip_off/make_goal()
	return new /datum/bot_goal/take_mech_down(R)

/datum/bot_scenario/mech_trip_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(R.bot_crew_rode)
		been_in = TRUE //in and out in the one tick, before
	if(brain.in_mech() == R || !been_in)
		return BOT_GYM_PENDING
	if(bot_mech_on_charger(R))
		return BOT_GYM_PASS
	if(get_turf(R) == left_at && !brain.goal_chain_pending)
		fail_reason = "out of the Ripley with it still in the hall a tile wide"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mech_trip_off/on_timeout()
	fail_reason = "the Ripley at [bot_coord(R)], [brain.in_mech() ? "the miner in it" : "the miner out"][been_in ? "" : ", never got in"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/mech_trip_off/release_run()
	if(R)
		qdel(R)
	. = ..()

// Robotics repairs (goals/robot_repairs.dm). Letters: o a dented cyborg, Y a damaged Ripley.
/datum/bot_scenario/duty/robot_repair
	duty_type = /datum/bot_duty/repair_robots
	job = "Roboticist"
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/weldingtool)

/datum/bot_scenario/duty/robot_repair/borg
	name = "robotics: a roboticist welds the dents out of a cyborg"
	desc = "A cyborg standing in the lab with 60 brute. The roboticist lights its welder and goes over it until the dents are out."
	layout = list(
		"#########",
		"#B.....o#",
		"#########")
	var/mob/living/silicon/robot/borg

/datum/bot_scenario/duty/robot_repair/borg/setup()
	for(var/turf/T in markers["o"])
		borg = new(T)
		borg.adjustBruteLoss(60)
		place("o", borg)

/datum/bot_scenario/duty/robot_repair/borg/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return borg.getBruteLoss() ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/duty/robot_repair/borg/release_run()
	if(!QDELETED(borg))
		qdel(borg)
	return ..()

/datum/bot_scenario/duty/robot_repair/ripley
	name = "robotics: a roboticist welds a damaged Ripley back to full"
	desc = "A Ripley nobody's in, missing a third of its armour. The roboticist takes the welder to it until it's whole."
	layout = list(
		"#########",
		"#B....Y.#",
		"#########")
	var/obj/mecha/working/ripley/mech

/datum/bot_scenario/duty/robot_repair/ripley/setup()
	for(var/turf/T in markers["Y"])
		mech = new(T)
		mech.obj_integrity = round(mech.max_integrity * 0.6) //armour would take some of a take_damage() off
		place("Y", mech)

/datum/bot_scenario/duty/robot_repair/ripley/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return mech.obj_integrity < mech.max_integrity ? BOT_GYM_PENDING : BOT_GYM_PASS
