// Bot Gym scenarios for engineering upkeep: kitting up (goals/engineer_gear.dm), fixing cables
// mice chewed through (goals/repair_cables.dm), and crew squashing mice in passing (bot_human.dm).

/datum/bot_scenario/se_insulated_gloves
	name = "engineer puts on insulated gloves"
	desc = "A station engineer without insulated gloves fetches a pair from a locker and wears them - and leaves the toolbox in there."
	layout = list(
		"#########",
		"#B...L..#",
		"#########")
	job = "Station Engineer"
	time_limit = 30 SECONDS

/datum/bot_scenario/se_insulated_gloves/setup()
	var/obj/structure/closet/C = first_placed("L")
	new /obj/item/clothing/gloves/color/yellow(C)
	new /obj/item/storage/toolbox/electrical(C)

/datum/bot_scenario/se_insulated_gloves/make_goal()
	return new /datum/bot_goal/engineer_gear()

/datum/bot_scenario/se_insulated_gloves/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	if(locate(/obj/item/storage/toolbox) in bot.GetAllContents())
		fail_reason = "took the toolbox as well"
		return BOT_GYM_FAIL
	if(istype(bot.gloves, /obj/item/clothing/gloves/color/yellow))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/ce_cloak_and_gloves
	name = "CE takes cloak + gloves from own locker"
	desc = "The Chief Engineer, wearing their black gloves, goes to their locker, puts on the cloak and insulated gloves, and bags the black gloves instead of dropping them. Takes nothing else."
	layout = list(
		"#########",
		"#B...L..#",
		"#########")
	job = "Chief Engineer"
	time_limit = 40 SECONDS

/datum/bot_scenario/ce_cloak_and_gloves/setup()
	var/obj/structure/closet/plain = first_placed("L")
	var/turf/T = get_turf(plain)
	qdel(plain)
	var/obj/structure/closet/secure_closet/engineering_chief/locker = new(T)
	locker.locked = FALSE //no ID in the gym; the lock isn't what's being tested
	locker.update_icon()
	placed["L"] = list(locker)

/datum/bot_scenario/ce_cloak_and_gloves/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/gloves/color/black/ce(bot), ITEM_SLOT_GLOVES)

/datum/bot_scenario/ce_cloak_and_gloves/make_goal()
	return new /datum/bot_goal/engineer_gear()

/datum/bot_scenario/ce_cloak_and_gloves/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	var/list/carried = bot.GetAllContents()
	for(var/extra in list(/obj/item/storage/toolbox, /obj/item/areaeditor/blueprints, /obj/item/megaphone))
		if(locate(extra) in carried)
			fail_reason = "also took [extra]"
			return BOT_GYM_FAIL
	if(istype(bot.gloves, /obj/item/clothing/gloves/chief_engineer) && istype(bot.wear_neck, /obj/item/clothing/neck/cloak/ce))
		if(!(locate(/obj/item/clothing/gloves/color/black/ce) in carried))
			fail_reason = "dropped the black gloves instead of bagging them"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/repair_chewed_cable
	name = "engineer fixes a cable a mouse chewed"
	desc = "A yellow cable run with a chewed gap and the dropped bit of cable. Pick the bit up and click the plating with it; the run must be one powernet again."
	layout = list(
		"###########",
		"#B........#",
		"#PP===x===#",
		"###########")
	job = "Station Engineer"
	var/cable_type = /obj/structure/cable
	var/gap_char = "x"
	var/run_char = "="

/datum/bot_scenario/repair_chewed_cable/setup()
	bot_record_cable_break(first_marker(gap_char), cable_type)

/datum/bot_scenario/repair_chewed_cable/make_goal()
	return new /datum/bot_goal/repair_cable(first_marker(gap_char), cable_type)

/datum/bot_scenario/repair_chewed_cable/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	var/turf/gap = first_marker(gap_char)
	if(!bot_cable_break_fixed(gap, cable_type))
		return BOT_GYM_PENDING
	var/obj/structure/cable/left = locate(cable_type) in get_step(gap, WEST)
	var/obj/structure/cable/right = locate(cable_type) in get_step(gap, EAST)
	if(!left || !right || !left.powernet || left.powernet != right.powernet)
		fail_reason = "laid a cable but the run isn't one network (wrong layer?)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/repair_chewed_cable/red_layer
	name = "engineer fixes a red-layer cable"
	desc = "Same, but the run is on the red layer and the engineer's own coil is set to yellow - it has to switch the coil's layer first."
	layout = list(
		"###########",
		"#B........#",
		"#PP~~~x~~~#",
		"###########")
	kit_backpack = list(/obj/item/stack/cable_coil)
	cable_type = /obj/structure/cable/layer1
	run_char = "~"

/datum/bot_scenario/crew_swats_mouse
	name = "crew squashes a mouse in passing"
	desc = "Walking past a mouse, the bot swats it (mice chew cables) and carries on."
	layout = list(
		"#########",
		"#B.....G#",
		"#...m...#",
		"#########")

/datum/bot_scenario/crew_swats_mouse/check()
	var/mob/living/simple_animal/mouse/M = first_placed("m")
	. = ..()
	if(. == BOT_GYM_PASS && M && !QDELETED(M) && M.stat != DEAD)
		fail_reason = "walked right past the mouse"
		return BOT_GYM_FAIL

/datum/bot_scenario/mouse_chews_engineer_notices
	name = "mouse chews a cable, engineer notices and fixes it"
	desc = "End to end: a mouse on bare plating chews through a cable (the real chew code, recorded by the break hook); the engineer's own cable round must notice it, claim it and fix it."
	layout = list(
		"###########",
		"#B........#",
		"#PP===P===#",
		"###########")
	job = "Station Engineer"
	var/turf/chew_spot
	var/mob/living/simple_animal/mouse/chewer

/datum/bot_scenario/mouse_chews_engineer_notices/setup()
	chew_spot = first_marker("P")
	for(var/turf/T in markers["P"]) //the P between the two cable runs
		if(locate(/obj/structure/cable) in get_step(T, WEST))
			chew_spot = T
	new /obj/structure/cable(chew_spot)
	chewer = new(chew_spot)
	chewer.stop_automated_movement = TRUE
	chewer.wander = FALSE
	chewer.chew_probability = 100
	// Simple mobs' AI idles with no players around, so drive its real chew routine directly.
	for(var/i in 1 to 200)
		if(!(locate(/obj/structure/cable) in chew_spot))
			break
		chewer.handle_automated_action()
	chewer.forceMove(get_step(chew_spot, NORTH)) //off the cable run, onto the walkway

/// No scripted goal: the engineer has to find the break through its own cable round.
/datum/bot_scenario/mouse_chews_engineer_notices/issue_goal()
	if(brain.try_cable_repair_round())
		goal_attempts++
		log_line("engineer's cable round picked up the break")

/datum/bot_scenario/mouse_chews_engineer_notices/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	if(!(chew_spot in GLOB.bot_cable_breaks) && !bot_cable_break_fixed(chew_spot, /obj/structure/cable) && goal_attempts == 0)
		fail_reason = "the chew was never recorded as a break"
		return BOT_GYM_FAIL
	if(!bot_cable_break_fixed(chew_spot, /obj/structure/cable))
		return BOT_GYM_PENDING
	var/obj/structure/cable/left = locate(/obj/structure/cable) in get_step(chew_spot, WEST)
	var/obj/structure/cable/right = locate(/obj/structure/cable) in get_step(chew_spot, EAST)
	if(!left || !right || left.powernet != right.powernet)
		fail_reason = "cable laid but the run isn't reconnected"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// An emitter's line of fire (bot_hazards.dm). Layout letter e: an emitter, pointed down the arena.
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/beam_on_stroll
	name = "hazards: an emitter switched on across the way stops a stroll planned before it was"
	desc = "Strolling down a corridor when an emitter comes on across it, a few tiles ahead. The route was planned before there was a beam to keep off: an engineer on Meta lit the supermatter's emitter, strolled across its line a second later and went down to four beams, every shift."
	// Room enough that it isn't shut in (bot_doors.dm is_shut_in(), sixty tiles): somebody shut in crosses a beam to get out
	layout = list(
		"####################",
		"#..............e...#",
		"#B................G#",
		"#..................#",
		"#..................#",
		"#..................#",
		"####################")
	time_limit = 12 SECONDS
	var/obj/machinery/power/emitter/emitter
	/// Since when it's been on. Its own `active` goes off again by itself: there's no wire under it here.
	var/lit = FALSE
	var/stepped_in = FALSE

/datum/bot_scenario/beam_on_stroll/setup()
	emitter = place("e", new /obj/machinery/power/emitter(first_marker("e")))
	emitter.anchored = TRUE
	emitter.state = 2 //EMITTER_WELDED
	emitter.active_power_usage = 0 //there's no wire under it here, and without one it switches itself off again
	emitter.setDir(SOUTH)

/datum/bot_scenario/beam_on_stroll/issue_goal()
	return

/datum/bot_scenario/beam_on_stroll/post_spawn()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(stepped))
	brain.pursue(first_marker("G"), "wander", force = TRUE)
	gym_on_step(1, CALLBACK(src, PROC_REF(light_it)))

/// Switched on, and on the map of places to keep out of, with the bot already on its way
/datum/bot_scenario/beam_on_stroll/proc/light_it()
	if(result != BOT_GYM_PENDING || QDELETED(emitter))
		return
	emitter.active = TRUE
	lit = TRUE
	bot_refresh_hazards()
	log_line("the emitter's on; the bot's at [bot.x - first_marker("B").x] tiles along")

/datum/bot_scenario/beam_on_stroll/proc/stepped()
	SIGNAL_HANDLER
	if(lit && bot.x == emitter.x && bot.y < emitter.y)
		stepped_in = TRUE

/datum/bot_scenario/beam_on_stroll/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(stepped_in)
		fail_reason = "walked into the emitter's line of fire"
		return BOT_GYM_FAIL
	if(!lit)
		return BOT_GYM_PENDING
	if(bot.x >= emitter.x)
		fail_reason = "was past the emitter before it came on: nothing tried"
		return BOT_GYM_FAIL
	return world.time > start_time + 6 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/beam_on_stroll/release_run()
	if(bot)
		UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	if(!QDELETED(emitter))
		emitter.active = FALSE
	bot_refresh_hazards()
	return ..()

// Layout letters: R a reflector that turns the beam north, G a tile on the turned part of it.
/datum/bot_scenario/beam_on_stroll/turned
	name = "hazards: a beam turned by a reflector is out of bounds from its first shot"
	desc = "An emitter firing east at a reflector that sends the beam north, as in Box's laser room. Only the line from the muzzle to the reflector is known when it's switched on. The rest went on the map at the next redraw, up to three seconds after the beam had been up it, and three engineers were shot there in one shift in those seconds."
	layout = list(
		"##########",
		"#........#",
		"#...G....#",
		"#........#",
		"#.e.R....#",
		"#B.......#",
		"##########")

	/// Whether the tile was out of bounds a tenth of a second after the first beam crossed it. Looked at then and not at the next
	/// check(): every arena's emitter coming on redraws the one map, and with a few of these running the old code passed by luck.
	var/on_the_map
	var/beam_crossed = FALSE

/datum/bot_scenario/beam_on_stroll/turned/setup()
	..()
	emitter.setDir(EAST)
	var/obj/structure/reflector/single/anchored/mirror = place("R", new /obj/structure/reflector/single/anchored(first_marker("R")))
	mirror.setAngle(315) //what dir = 9 gives the ones on the map
	RegisterSignal(first_marker("G"), COMSIG_ATOM_ENTERED, PROC_REF(crossed))

/datum/bot_scenario/beam_on_stroll/turned/post_spawn()
	gym_after(10, CALLBACK(src, PROC_REF(light_it)))

/datum/bot_scenario/beam_on_stroll/turned/proc/crossed(datum/source, atom/movable/AM)
	SIGNAL_HANDLER
	if(beam_crossed || !istype(AM, /obj/item/projectile/beam/emitter))
		return
	beam_crossed = TRUE
	INVOKE_ASYNC(src, PROC_REF(gym_after), 1, CALLBACK(src, PROC_REF(look_at_map)))

/datum/bot_scenario/beam_on_stroll/turned/proc/look_at_map()
	on_the_map = bot_turf_in_beam(first_marker("G"))

/datum/bot_scenario/beam_on_stroll/turned/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(isnull(on_the_map))
		return BOT_GYM_PENDING //no beam's been turned up it yet
	if(on_the_map)
		return BOT_GYM_PASS
	fail_reason = "a beam had been across the tile and it wasn't yet somewhere to keep out of"
	return BOT_GYM_FAIL

/datum/bot_scenario/beam_on_stroll/turned/release_run()
	UnregisterSignal(first_marker("G"), COMSIG_ATOM_ENTERED)
	return ..()

/datum/bot_scenario/beam_on_stroll/stood_in_it
	name = "hazards: stood where an emitter comes on, it steps out of the line of fire"
	desc = "Stood still on the tile an emitter starts firing across. Everybody an emitter killed took the first beam walking and the rest standing where it hit them."
	layout = list(
		"#######",
		"#..e..#",
		"#..B..#",
		"#.....#",
		"#######")

/datum/bot_scenario/beam_on_stroll/stood_in_it/post_spawn()
	gym_after(10, CALLBACK(src, PROC_REF(light_it)))

/datum/bot_scenario/beam_on_stroll/stood_in_it/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!lit)
		return BOT_GYM_PENDING
	if(bot.x != emitter.x)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// Layout letters: e the emitter, firing south across the corridor every two seconds; G the far end.
/datum/bot_scenario/beam_on_stroll/crossing
	name = "hazards: on its way across a running emitter's line of fire, it goes behind a shot, not into the next one"
	desc = "Back and forth along a corridor an emitter fires across every two seconds. Engineers setting the tesla up stepped on to its beams whenever their routes went across them: 131 beams taken in 60 Bot Shifts (watch1-5), two a shift. It waits at the edge for a shot to go by, and goes across behind it."
	layout = list(
		"###########",
		"#####e#####",
		"#B.......G#",
		"#.........#",
		"###########")
	time_limit = 70 SECONDS
	var/turf/going_to
	/// An errand's set off on: each one a moment after the last at random, so the walks don't keep time with the emitter's two seconds
	var/setting_off = FALSE
	var/crossings = 0
	/// Steps on to the line of fire with the next shot about to come down it, or the last one still going down it
	var/into_a_shot = 0
	var/hits = 0

/datum/bot_scenario/beam_on_stroll/crossing/setup()
	..()
	emitter.minimum_fire_delay = 20
	emitter.maximum_fire_delay = 20

/datum/bot_scenario/beam_on_stroll/crossing/post_spawn()
	brain.next_wander_time = world.time + 10 MINUTES //the errands are all it does
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(crossed))
	RegisterSignal(bot, COMSIG_ATOM_BULLET_ACT, PROC_REF(shot))
	emitter.active = TRUE
	lit = TRUE
	bot_refresh_hazards()

/datum/bot_scenario/beam_on_stroll/crossing/proc/crossed(datum/source, atom/old_loc)
	SIGNAL_HANDLER
	var/turf/was = get_turf(old_loc)
	if(!was || bot.x != emitter.x || was.x == emitter.x || bot.y >= emitter.y)
		return
	crossings++
	var/since = world.time - emitter.last_shot
	var/till = emitter.last_shot + emitter.fire_delay - world.time
	if(since < 2 || till < 3)
		into_a_shot++
		log_line("on to the line of fire [since] ds after a shot, [till] ds before the next")

/datum/bot_scenario/beam_on_stroll/crossing/proc/shot(datum/source, obj/item/projectile/P)
	SIGNAL_HANDLER
	if(istype(P, /obj/item/projectile/beam/emitter))
		hits++

/datum/bot_scenario/beam_on_stroll/crossing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(hits || into_a_shot)
		fail_reason = "[hits] beam\s taken; [into_a_shot] of [crossings] steps on to the line of fire with a shot about to come down it or just gone"
		return BOT_GYM_FAIL
	if(crossings >= 16)
		log_line("[crossings] times across, none into a shot")
		return BOT_GYM_PASS
	if(!setting_off && (!brain.pursuing_kind || get_dist(bot, going_to) <= 1))
		setting_off = TRUE
		addtimer(CALLBACK(src, PROC_REF(next_errand)), rand(1, 19))
	return BOT_GYM_PENDING

/datum/bot_scenario/beam_on_stroll/crossing/proc/next_errand()
	setting_off = FALSE
	if(result != BOT_GYM_PENDING || QDELETED(bot))
		return
	going_to = going_to == first_marker("G") ? first_marker("B") : first_marker("G")
	brain.pursue(going_to, "follow", force = TRUE)

/datum/bot_scenario/beam_on_stroll/crossing/on_timeout()
	fail_reason = "only [crossings] times across in the time"
	return BOT_GYM_FAIL

/datum/bot_scenario/beam_on_stroll/crossing/release_run()
	if(bot)
		UnregisterSignal(bot, COMSIG_ATOM_BULLET_ACT)
	return ..()

/// The way out of a tesla's reach, by itself: a corridor north out of the reach, through an emitter's line of fire on the tile before it.
/datum/bot_scenario/beam_on_stroll/out_of_zap
	name = "hazards: the way out of a tesla's reach doesn't end on an emitter's line of fire"
	desc = "Stood in a running tesla's reach, the nearest floor out of it on an emitter's line of fire. A tile a beam crosses is marked as the beam, not the ball's reach, and the way out ended there: an engineer who'd looked in on the engine walked out on to the beam in front of the tesla's south emitters and took five beams over a minute (Bot Shift watch5 run11)."
	layout = list(
		"#####",
		"#...#",
		"##.##",
		"##B##",
		"##.##",
		"##.##",
		"##.##",
		"#####")
	time_limit = 10 SECONDS

/datum/bot_scenario/beam_on_stroll/out_of_zap/setup()
	return //no emitter: the map's marked by hand, for the one look

/datum/bot_scenario/beam_on_stroll/out_of_zap/post_spawn()
	return

/// The bot's tile and the two south of it in the ball's reach, the one north on a beam: marked, looked at and put back in the one tick,
/// since every arena shares the map and its redraw would wipe them (bot_refresh_hazards()).
/datum/bot_scenario/beam_on_stroll/out_of_zap/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/here = get_turf(bot)
	var/list/marks = list()
	marks[here] = 7 //BOT_HAZARD_ZAP
	marks[get_step(here, SOUTH)] = 7
	marks[get_step(get_step(here, SOUTH), SOUTH)] = 7
	marks[get_step(here, NORTH)] = 1 //BOT_HAZARD_BEAM
	var/list/was = list()
	for(var/turf/T as anything in marks)
		was[T] = GLOB.bot_hazard_turfs[T]
		GLOB.bot_hazard_turfs[T] = marks[T]
	var/turf/out = bot_way_out_of_zap(here)
	for(var/turf/T as anything in was)
		if(was[T])
			GLOB.bot_hazard_turfs[T] = was[T]
		else
			GLOB.bot_hazard_turfs -= T
	if(!out)
		fail_reason = "no way out found"
		return BOT_GYM_FAIL
	log_line("the way out ends at [out.x - here.x], [out.y - here.y] from it")
	if(out == get_step(here, NORTH))
		fail_reason = "the way out ends on the emitter's line of fire"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// Not a bot's doing, but the Bot Gym is where there's a world to try it in. Layout letter K: the camera.
/datum/bot_scenario/camera_assembly
	name = "cameras: a bomb on a camera's tile leaves what's inside it alone, and one that loses its assembly lets go of it"
	desc = "The bomb range's camera can't be destroyed, but every bomb landed on its tile took out the assembly inside it, and the camera kept hold of the deleted assembly: a hard delete for every test."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B.K#",
		"#####")
	var/kept_whole
	var/let_go

/datum/bot_scenario/camera_assembly/issue_goal()
	return

/datum/bot_scenario/camera_assembly/post_spawn()
	var/obj/machinery/camera/C = place("K", new /obj/machinery/camera(first_marker("K")))
	kept_whole = C.prevent_content_explosion()
	qdel(C.assembly)
	let_go = isnull(C.assembly)

/datum/bot_scenario/camera_assembly/check()
	if(!kept_whole)
		fail_reason = "a bomb on its tile would blow the assembly up inside it"
		return BOT_GYM_FAIL
	if(!let_go)
		fail_reason = "kept hold of an assembly that had been deleted"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/repair_reachable_cable
	name = "engineer fixes the cable break it can get to, not the nearer one behind a locked door"
	desc = "Two chewed gaps in a yellow run. The nearer is behind a door the engineer's ID doesn't open; it goes to the other one and fixes it, without setting out for the first and giving up at the end of the route."
	layout = list(
		"###############",
		"#=x=D.B....=x=#",
		"###############")
	job = "Station Engineer"
	time_limit = 40 SECONDS

/datum/bot_scenario/repair_reachable_cable/proc/gaps()
	var/list/L = markers["x"]
	var/turf/a = L[1]
	var/turf/b = L[2]
	return a.x <= b.x ? list(a, b) : list(b, a)

/datum/bot_scenario/repair_reachable_cable/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)
	for(var/turf/T in gaps())
		bot_record_cable_break(T, /obj/structure/cable)
		var/list/info = GLOB.bot_cable_breaks[T]
		info["notice"] = 0

/datum/bot_scenario/repair_reachable_cable/post_spawn()
	give_job_id(list(ACCESS_ENGINE))

/datum/bot_scenario/repair_reachable_cable/make_goal()
	if(goal_attempts > 2)
		return null
	if(!brain.try_cable_repair_round())
		log_line("no repair started")
	return null

/datum/bot_scenario/repair_reachable_cable/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/repair_cable"))
			fail_reason = "set out for the break it couldn't get to"
			return BOT_GYM_FAIL
	var/list/G = gaps()
	return bot_cable_break_fixed(G[2], /obj/structure/cable) ? BOT_GYM_PASS : BOT_GYM_PENDING


// Layout letter Y: a crystal at power, behind a wall. Its radiation reaches two tiles, across the corridor.
/datum/bot_scenario/out_through_rads
	name = "hazards: somebody shut in by a crystal's radiation walks out through it"
	desc = "A dead end with the only way out through the radiation round a running crystal, as MetaStation's emitter room is once the crystal's at power. Nobody without a radiation suit steps into that, so there was no way to anywhere, and two engineers paced the room across the emitters' beams until they dropped."
	job = "Station Engineer"
	station_wide = TRUE //it stands in for the station's own crystal while it runs
	time_limit = 30 SECONDS
	layout = list(
		"#############",
		"#B.........s#",
		"#############",
		"######Y######",
		"#############")
	var/obj/item/screwdriver/wanted
	var/obj/machinery/power/supermatter_crystal/crystal
	var/obj/machinery/power/supermatter_crystal/stations_own

/datum/bot_scenario/out_through_rads/setup()
	wanted = new(first_marker("s"))
	crystal = place("Y", new /obj/machinery/power/supermatter_crystal/shard/hugbox(first_marker("Y")))
	crystal.anchored = TRUE
	SSair.stop_processing_machine(crystal) //it's only here for where its radiation would reach
	crystal.power = 160
	stations_own = GLOB.main_supermatter_engine
	GLOB.main_supermatter_engine = crystal
	bot_refresh_hazards()

/datum/bot_scenario/out_through_rads/make_goal()
	if(goal_attempts > 2)
		return null
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = /obj/item/screwdriver
	get.lawful = TRUE
	return get

/datum/bot_scenario/out_through_rads/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/by_the_crystal = first_marker("Y")
	var/turf/start = first_marker("B")
	if(!bot_in_crystal_rads(locate(by_the_crystal.x, start.y, start.z)))
		fail_reason = "the corridor isn't in the crystal's radiation: nothing tried"
		return BOT_GYM_FAIL
	return (wanted in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/out_through_rads/release_run()
	if(GLOB.main_supermatter_engine == crystal)
		GLOB.main_supermatter_engine = stations_own
	. = ..()
	bot_refresh_hazards()

/// Bot Shift night10b run2, Morgan Vance: a scientist shut in Engineering strolled about it, up to four tiles from the crystal at 1500 power,
/// and died of the dose.
/datum/bot_scenario/out_through_rads/shut_in_strolls
	name = "hazards: shut in a room the crystal's radiation reaches into, its strolls keep out of it"
	desc = "A scientist shut in a room with no way out, a crystal behind the wall at one end. Two strolls with the crystal cold, then it's run up and its radiation covers the last three columns. Ten more strolls, and it never steps into it."
	job = "Scientist"
	time_limit = 25 SECONDS
	layout = list(
		"###############",
		"#B..........###",
		"#...........#Y#",
		"#...........###",
		"###############")
	var/list/been = list()
	var/strolls = 0
	var/next_stroll = 0

/datum/bot_scenario/out_through_rads/shut_in_strolls/setup()
	..()
	crystal.power = 100 //cold: no radiation yet, and the tiles it can get to are measured without it
	bot_refresh_hazards()

/datum/bot_scenario/out_through_rads/shut_in_strolls/make_goal()
	return null

/datum/bot_scenario/out_through_rads/shut_in_strolls/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/here = get_turf(bot)
	if(bot_in_crystal_rads(here))
		fail_reason = "strolled into the crystal's radiation at [bot_coord(here)]"
		return BOT_GYM_FAIL
	been[here] = TRUE
	var/idle = !brain.pursue_target
	if(strolls == 2 && crystal.power < 600 && idle)
		log_line("the crystal's run up")
		crystal.power = 600 //four tiles of it
		bot_refresh_hazards()
	if(strolls >= 12 && idle)
		if(length(been) < 4)
			fail_reason = "hardly moved ([length(been)] tiles)"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	// Gym bots don't stroll on their own (as in the stroll pocket case, scenarios_blockers.dm)
	if(idle && world.time >= next_stroll)
		strolls++
		next_stroll = world.time + 1 SECONDS
		brain.wander_fail_streak = 0
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, begin_wander_pick))
	return BOT_GYM_PENDING

/datum/bot_scenario/out_through_rads/shut_in_strolls/release_run()
	been.Cut()
	return ..()

/datum/bot_scenario/griefed/thrown_forgets
	name = "items: something thrown forgets who threw it once it's landed"
	desc = "A toolbox thrown across the room. It kept its thrower for good, which is what held on to a body deleted after: a hard delete for anybody gibbed or cremated who'd thrown something that was still about."
	time_limit = 10 SECONDS
	layout = list(
		"########",
		"#B.C...#",
		"########")
	var/obj/item/storage/toolbox/mechanical/thrown

/datum/bot_scenario/griefed/thrown_forgets/grief()
	thrown = place("C", new /obj/item/storage/toolbox/mechanical(griefer.loc))
	thrown.throw_at(get_step(get_step(griefer, EAST), EAST), 3, 1, griefer)

/datum/bot_scenario/griefed/thrown_forgets/check()
	if(!thrown || thrown.throwing || world.time < start_time + 5 SECONDS)
		return BOT_GYM_PENDING
	if(thrown.thrownby)
		fail_reason = "the toolbox still has [thrown.thrownby] as its thrower, lying on the floor"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// Layout letter K: the window.
/datum/bot_scenario/plasma_window_frame
	name = "windows: a plasma window takes the same undoing as a reinforced one"
	desc = "A plasma window came loose from the floor with one turn of a screwdriver, where a reinforced one has to be unscrewed from its frame, pried out and then unscrewed from the floor."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B.K#",
		"#####")
	var/still_fastened
	var/comes_out

/datum/bot_scenario/plasma_window_frame/issue_goal()
	return

/datum/bot_scenario/plasma_window_frame/post_spawn()
	var/obj/structure/window/plasma/W = place("K", new /obj/structure/window/plasma(first_marker("K"), WEST))
	var/obj/item/screwdriver/screwdriver = place("K", new /obj/item/screwdriver(bot.loc))
	var/obj/item/crowbar/crowbar = place("K", new /obj/item/crowbar(bot.loc))
	screwdriver.toolspeed = 0
	crowbar.toolspeed = 0
	bot.forceMove(get_step(W, WEST))
	W.attackby(screwdriver, bot) //one turn
	still_fastened = W.anchored
	W.attackby(crowbar, bot) //out of the frame
	W.attackby(screwdriver, bot) //and off the floor
	comes_out = !W.anchored

/datum/bot_scenario/plasma_window_frame/check()
	if(!still_fastened)
		fail_reason = "loose from the floor after one turn of a screwdriver"
		return BOT_GYM_FAIL
	if(!comes_out)
		fail_reason = "still fastened after the screwdriver, the crowbar and the screwdriver again"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/suit_for_emitter
	name = "supermatter: for a failing crystal's emitter the far side of its radiation, a radiation suit goes on first"
	desc = "The crystal's losing integrity and its emitter is to be switched off. The emitter's a tile outside the radiation and the only way to it is through. The suit was only put on for something standing in the radiation itself, so there was no way to the emitter, and the crystal went."
	job = "Station Engineer"
	station_wide = TRUE //it stands in for the station's own crystal while it runs
	time_limit = 10 SECONDS
	layout = list(
		"###########",
		"#B.......e#",
		"###########",
		"#####Y#####",
		"###########")
	var/obj/machinery/power/supermatter_crystal/crystal
	var/obj/machinery/power/supermatter_crystal/stations_own
	var/suits_up
	var/failing

/datum/bot_scenario/suit_for_emitter/issue_goal()
	return

/datum/bot_scenario/suit_for_emitter/setup()
	crystal = place("Y", new /obj/machinery/power/supermatter_crystal/shard/hugbox(first_marker("Y")))
	crystal.anchored = TRUE
	SSair.stop_processing_machine(crystal)
	crystal.power = 160
	crystal.damage = crystal.explosion_point * 0.3
	stations_own = GLOB.main_supermatter_engine
	GLOB.main_supermatter_engine = crystal
	bot_refresh_hazards()

/datum/bot_scenario/suit_for_emitter/post_spawn()
	var/obj/machinery/power/emitter/E = place("e", new /obj/machinery/power/emitter(first_marker("e")))
	failing = brain.sm_crystal_failing() && !bot_in_crystal_rads(E)
	var/datum/bot_goal/setup_supermatter/G = new
	G.target = E
	var/list/strategies = G.get_strategies(brain)
	var/datum/bot_strategy/first = length(strategies) ? strategies[1] : null
	suits_up = first && istype(first.steps[1], /datum/bot_step/suit_up_for_rads)

/datum/bot_scenario/suit_for_emitter/check()
	if(!failing)
		fail_reason = "the crystal doesn't read as failing with its emitter outside the radiation: nothing tried"
		return BOT_GYM_FAIL
	if(!suits_up)
		fail_reason = "set off for the emitter with no radiation suit in the plan"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/suit_for_emitter/release_run()
	if(GLOB.main_supermatter_engine == crystal)
		GLOB.main_supermatter_engine = stations_own
	. = ..()
	bot_refresh_hazards()

/datum/bot_scenario/holotool_works
	name = "holotool: the colour button, the off switch, a multitool that links and a welder that's hot"
	desc = "The RD's holotool. Its two buttons were the same proc written twice, so the colour one opened the tool menu; there was no switching it off; its multitool had no buffer, so it linked nothing; and its welder was cold."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B.K#",
		"#####")
	var/list/wrong
	/// Got to the end of it: the build before this throws part way, having none of the vars
	var/tried = FALSE

/datum/bot_scenario/holotool_works/issue_goal()
	return

/datum/bot_scenario/holotool_works/post_spawn()
	wrong = list()
	var/obj/item/holotool/H = place("K", new /obj/item/holotool(bot.loc))
	bot.put_in_hands(H)
	var/list/modes = H.vars["modes"] //by name: the build before this keeps none, and stops here
	var/datum/holotool_mode/multi = locate(/datum/holotool_mode/multitool) in modes
	var/datum/holotool_mode/weld = locate(/datum/holotool_mode/welder) in modes
	H.switch_tool(bot, multi)
	var/obj/machinery/computer/telecomms/monitor/machine = place("K", new /obj/machinery/computer/telecomms/monitor(first_marker("K")))
	var/obj/item/clicked_with
	if(H.vars["buffer_tool"])
		clicked_with = H.vars["buffer_tool"]
	if(!machine.multitool_check_buffer(null, clicked_with || H, TRUE))
		wrong += "the multitool has no buffer"
	H.switch_tool(bot, weld)
	if(!H.is_hot())
		wrong += "the welder is cold"
	H.switch_tool(bot, null)
	if(H.current_tool || H.tool_behaviour)
		wrong += "it doesn't switch off"
	if(!hascall(H, "open_menu")) //one menu, off the tool button and a use in hand
		wrong += "no menu to open"
	tried = TRUE

/datum/bot_scenario/holotool_works/check()
	if(!tried)
		fail_reason = "it has no modes of its own to try, nor a multitool"
		return BOT_GYM_FAIL
	if(length(wrong))
		fail_reason = english_list(wrong)
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/any_hardsuit
	name = "eva: an atmos tech with no atmos hardsuit to be had suits up in an engineering one"
	desc = "The Atmospherics hardsuits are gone, and an engineering hardsuit lies a few steps off. It went only for its own kind, found none, and gave up suiting up."
	job = "Atmospheric Technician"
	layout = list(
		"########",
		"#B...h.#",
		"########")
	time_limit = 30 SECONDS
	max_goal_attempts = 1
	kit_backpack = list(/obj/item/clothing/mask/gas, /obj/item/tank/internals/emergency_oxygen/engi)

/datum/bot_scenario/any_hardsuit/setup()
	place("h", new /obj/item/clothing/suit/space/hardsuit/engine(first_marker("h")))

/datum/bot_scenario/any_hardsuit/make_goal()
	return new /datum/bot_goal/gear_up_for_eva()

/datum/bot_scenario/any_hardsuit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return istype(bot.wear_suit, /obj/item/clothing/suit/space/hardsuit) ? BOT_GYM_PASS : BOT_GYM_PENDING

// The Chief Engineer's fire alarm controls on the station alert console (station_alert_tgui.dm, goals/check_alert_console.dm
// settle_cold_false_alarms()). The cold room (q) is walled off, with a fire alarm in it going off on the cold.
/datum/bot_scenario/cold_room_alarm
	job = "Chief Engineer"
	time_limit = 30 SECONDS
	layout = list(
		"##########",
		"#B..A....#",
		"#........#",
		"##########",
		"#qq#######",
		"##########")
	var/area/crew_quarters/kitchen/coldroom/cold_room
	var/obj/machinery/computer/station_alert/console
	/// The room's air: cold, and thin too for a breach
	var/temperature = 240
	var/thin = FALSE

/datum/bot_scenario/cold_room_alarm/build_tile(turf/T, char)
	switch(char)
		if("q")
			if(!cold_room)
				cold_room = new
				cold_room.name = "Kitchen Cold Room [copytext(md5("[type] [run_index]"), 1, 6)]" //a console lists alarms by the place's name: one per scenario and run
			var/area/old_area = T.loc
			old_area.contents -= T
			cold_room.contents += T
			T.change_area(old_area, cold_room)
			T.ChangeTurf(/turf/open/floor/plasteel, flags = CHANGETURF_INHERIT_AIR)
		if("A")
			console = new(T)
			place(char, console)
		else
			return ..()

/datum/bot_scenario/cold_room_alarm/setup()
	for(var/turf/open/T in markers["q"])
		T.air.temperature = temperature
		if(thin)
			for(var/gas in T.air.moles)
				T.air.moles[gas] *= 0.1
		T.air_update_turf()
	var/obj/machinery/firealarm/alarm = new(first_marker("q"))
	alarm.detecting = FALSE //pulled below, not tripped by the atmos ticking on its own
	place("a", alarm)

/datum/bot_scenario/cold_room_alarm/post_spawn()
	..()
	brain.gym_scripted = FALSE
	var/obj/item/card/id/card = new(bot)
	card.access = list(ACCESS_CE, ACCESS_ENGINE)
	card.assignment = "Chief Engineer"
	card.registered_name = bot.real_name
	bot.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	var/obj/machinery/firealarm/alarm = first_placed("a")
	alarm.alarm()

/datum/bot_scenario/cold_room_alarm/make_goal()
	return new /datum/bot_goal/check_alert_console

/datum/bot_scenario/cold_room_alarm/release_run()
	if(cold_room)
		for(var/obj/machinery/firealarm/F in cold_room.firealarms)
			cold_room.firereset(F)
	return ..()

/datum/bot_scenario/cold_room_alarm/settled
	name = "fire alarms: the CE reads a cold room's alarm at the console, turns its cold trip point down and clears it"
	desc = "The Kitchen Cold Room's fire alarm is going off on the cold, as it did every shift. The Chief Engineer reads it on the station alert console, sets that room's cold trip point below how cold it is, and clears it, instead of walking there to find nothing."

/datum/bot_scenario/cold_room_alarm/settled/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!(cold_room.name in console.alarms["Fire"]) && !isnull(cold_room.fire_trip_cold) && cold_room.fire_trip_cold < temperature)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/cold_room_alarm/breach
	name = "fire alarms: a cold room that's lost its air stays alarming"
	desc = "The same cold room's alarm, but the air in it is thin as well as cold: that's a breach, not the freezer. The Chief Engineer leaves its trip point alone and the alarm on."
	thin = TRUE
	time_limit = 20 SECONDS

/datum/bot_scenario/cold_room_alarm/breach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!isnull(cold_room.fire_trip_cold) || !(cold_room.name in console.alarms["Fire"]))
		fail_reason = "treated a breach as the freezer"
		return BOT_GYM_FAIL
	return world.time > start_time + 12 SECONDS && bot_transcript_said("checked") ? BOT_GYM_PASS : BOT_GYM_PENDING

// Bot Shift night28 crew 120 (2026-12-05): a station engineer set off for the nearest alerting console, the Chief Engineer's, hacked both
// doors of the Security Post on the way and bolted them open; two engineers were later shut in there (goals/check_alert_console.dm
// find_alerted_console()). Letters: n a station alert console in a room of its own (z its floor) behind Q, an airlock for the Chief
// Engineer.
/datum/bot_scenario/cold_room_alarm/console_behind_door
	name = "fire alarms: an engineer reads the alert console it may walk to, not the nearer one behind the Chief Engineer's door"
	desc = "Two consoles show the cold room's fire alarm: one two steps off behind the Chief Engineer's door, one across the open room. A station engineer reads the one across the room; it neither hacks the door nor sets off for the nearer console."
	job = "Station Engineer"
	time_limit = 30 SECONDS
	layout = list(
		"#############",
		"#nz#........#",
		"##Q#........#",
		"#B.........A#",
		"#############",
		"#qq##########",
		"#############")
	var/area/bot_gym_locked_room/office
	var/obj/machinery/computer/station_alert/near
	var/went_near = FALSE

/datum/bot_scenario/cold_room_alarm/console_behind_door/build_tile(turf/T, char)
	switch(char)
		if("n", "z", "Q")
			if(!office)
				office = new
			var/area/old_area = T.loc
			old_area.contents -= T
			office.contents += T
			T.change_area(old_area, office)
			if(char == "n")
				near = place(char, new /obj/machinery/computer/station_alert(T))
			else if(char == "Q")
				var/obj/machinery/door/airlock/command/door = place(char, new /obj/machinery/door/airlock/command(T))
				door.req_access = list(ACCESS_CE)
		else
			return ..()

/datum/bot_scenario/cold_room_alarm/console_behind_door/post_spawn()
	..()
	var/obj/item/card/id/card = bot.wear_id
	if(istype(card))
		card.access = list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP)
		card.assignment = "Station Engineer"

/datum/bot_scenario/cold_room_alarm/console_behind_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.current_goal?.target == near || bot_transcript_said("station alert console @ ([near.x],[near.y],[near.z])"))
		went_near = TRUE
	if(went_near || bot_transcript_said("trying to hack it"))
		fail_reason = "went for the console behind the Chief Engineer's door"
		return BOT_GYM_FAIL
	return bot_transcript_said("checked the station alert console") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Charlie Vasquez (Bot Shift night7 run10): an engineer set off for an atmospheric alert console it had no way to, again and again, with
/// another in reach. Letters: n a station alert console walled in on its own.
/datum/bot_scenario/cold_room_alarm/console_walled_in
	name = "fire alarms: an alert console it found no way to is let be, and the engineer reads the other one"
	desc = "Two consoles show the cold room's fire alarm: one near but walled in, one across the open room. A station engineer may try the near one once; then it reads the one across the room."
	job = "Station Engineer"
	max_goal_attempts = 6
	layout = list(
		"#############",
		"#n#.........#",
		"###.........#",
		"#B.........A#",
		"#############",
		"#qq##########",
		"#############")
	var/obj/machinery/computer/station_alert/near

/datum/bot_scenario/cold_room_alarm/console_walled_in/build_tile(turf/T, char)
	if(char == "n")
		near = place(char, new /obj/machinery/computer/station_alert(T))
		return
	return ..()

/datum/bot_scenario/cold_room_alarm/console_walled_in/post_spawn()
	..()
	var/obj/item/card/id/card = bot.wear_id
	if(istype(card))
		card.access = list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP)
		card.assignment = "Station Engineer"

/datum/bot_scenario/cold_room_alarm/console_walled_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/tries = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/check_alert_console"))
			tries++
	if(tries > 1)
		fail_reason = "set off for the walled-in console [tries] times"
		return BOT_GYM_FAIL
	return bot_transcript_said("checked the station alert console") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The fire rule of note_no_way_in() (bot_movement.dm). With flames about, "no way there" rests only twenty seconds. Charlie Vasquez went
/// for the same console every twenty seconds for five minutes while a fire burned on. A second no-way soon after the first rests longer,
/// and a third longer again.
/datum/bot_scenario/cold_room_alarm/console_walled_in/fire
	name = "fire alarms: with a fire about, each no-way to the same console soon after the last rests longer, not twenty seconds every time"
	desc = "The walled-in console, a fire marked beside it. Its no-way noted three times running, the last rest run out each time: 20 s, then 40, then 80."
	time_limit = 5 SECONDS
	layout = list(
		"#############",
		"#n#.........#",
		"###.........#",
		"#B..........#",
		"#############",
		"#qq##########",
		"#############")

/datum/bot_scenario/cold_room_alarm/console_walled_in/fire/issue_goal()
	return

/datum/bot_scenario/cold_room_alarm/console_walled_in/fire/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/fire = get_step(near, EAST)
	var/key = brain.no_way_key(near)
	var/list/rests = list()
	for(var/i in 1 to 3)
		GLOB.bot_hazard_turfs[fire] = 3 //BOT_HAZARD_FIRE (bot_hazards.dm)
		brain.note_no_way_in(near)
		rests += round((LAZYACCESS(brain.no_way_into, key) - world.time) / 10)
		LAZYSET(brain.no_way_into, key, world.time - 1) //run out a moment ago
	GLOB.bot_hazard_turfs -= fire
	log_line("rests after each no-way: [jointext(rests, ", ")] s")
	if(rests[1] != 20)
		fail_reason = "SETUP: the first rest was [rests[1]] s, not the fire's 20"
		return BOT_GYM_FAIL
	if(rests[2] <= rests[1] || rests[3] <= rests[2])
		fail_reason = "rests of [jointext(rests, ", ")] s: no longer each time"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// Bot Shift night28 crew 120 (2026-12-05): the Kitchen Cold Room's alarm (kitchen_cold_room: severe above 0 C) read a warm tile at round
// start, and three engineers broke into the kitchen one after another to set it scrubbing, which does nothing for warm air; two were
// shut in there (goals/respond_to_contamination.dm bot_alarm_scrubbing_wont_help()). Letters: a the cold room's air alarm.
/datum/bot_scenario/alarm_only_temperature
	name = "atmos: a cold room's air alarm severe on the warmth alone isn't offered for scrubbing"
	desc = "A Kitchen Cold Room air alarm in a room of ordinary air: severe on its temperature (it wants -60 C), the gas and pressure fine. Scrubbing can't cool a room, and the engineer's look for an alarm to answer passes it by."
	job = "Atmospheric Technician"
	time_limit = 10 SECONDS
	layout = list(
		"#########",
		"#B.....a#",
		"#########")
	/// The room's air at a tenth as well: then it's offered
	var/thin = FALSE

/datum/bot_scenario/alarm_only_temperature/issue_goal()
	return

/datum/bot_scenario/alarm_only_temperature/setup()
	place("a", new /obj/machinery/airalarm/kitchen_cold_room(first_marker("a")))
	if(!thin)
		return
	for(var/turf/open/T in floors_of_arena())
		for(var/gas in T.air.moles)
			T.air.moles[gas] *= 0.1
		T.air_update_turf()

/// The arena's open floor.
/datum/bot_scenario/alarm_only_temperature/proc/floors_of_arena()
	. = list()
	for(var/char in markers)
		for(var/turf/open/T in markers[char])
			. += T

/datum/bot_scenario/alarm_only_temperature/check()
	var/obj/machinery/airalarm/AA = first_placed("a")
	if(AA.danger_level < 2)
		if(world.time > start_time + 8 SECONDS)
			fail_reason = "the alarm never read severe: nothing tried"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(brain.find_contaminated_air_alarm() == AA)
		fail_reason = thin ? "offers a room that's lost its air, for scrubbing" : "offers a cold room alarm severe on the warmth alone, for scrubbing"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/alarm_only_temperature/thin
	name = "atmos: the same cold room alarm with the room's air thin as well isn't offered for scrubbing either"
	desc = "As the one before, with the room's air at a tenth, as after a breach. Scrubbing can't put the air back, and the engineer's look for an alarm to answer passes it by."
	thin = TRUE

// Lighting breakers (goals/light_breakers.dm). Letters: a an APC on the grid, its lighting switched off.
/datum/bot_scenario/duty/light_breaker
	name = "lights out: an engineer in a room with its lighting switched off sets it back to auto at the APC and locks it again"
	desc = "Tired wiring trips a department's lighting breakers (station_looks/looks_wiring.dm); the user's ruling is that engineers put them right, as a player would. The bot stands in the dark room: ID swipe, Lighting to Auto, ID swipe. The APC ends with its lighting on auto and its panel locked."
	duty_type = null //by name in New(): a build without the duty has none
	job = "Station Engineer"
	time_limit = 40 SECONDS
	layout = list(
		"##########",
		"#B......a#",
		"##########")

/datum/bot_scenario/duty/light_breaker/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/light_breakers")

/datum/bot_scenario/duty/light_breaker/setup()
	for(var/turf/T in markers["a"])
		var/obj/machinery/power/apc/A = place("a", new /obj/machinery/power/apc/bot_gym_on_grid(T))
		A.main_status = 2
		if(!A.cell)
			A.cell = new /obj/item/stock_parts/cell/upgraded(A)
		A.locked = TRUE
		A.lighting = 0
		A.update()

/datum/bot_scenario/duty/light_breaker/post_spawn()
	..()
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP))

/datum/bot_scenario/duty/light_breaker/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/power/apc/A = first_placed("a")
	if(!A || A.lighting != 3 || !A.locked)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

// The same room with the lighting off for want of power (auto-off): nothing a click fixes, so the engineer leaves the panel alone.
/datum/bot_scenario/duty/light_breaker_no_power
	name = "lights out for want of power: an engineer leaves the APC's lighting switch alone"
	desc = "The APC's lighting is off on auto because its cell is flat, not switched off. Setting it to auto is no fix, so the bot never takes the job on. Passes after 15 seconds of that."
	duty_type = null
	job = "Station Engineer"
	time_limit = 30 SECONDS
	layout = list(
		"##########",
		"#B......a#",
		"##########")

/datum/bot_scenario/duty/light_breaker_no_power/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/light_breakers")

/datum/bot_scenario/duty/light_breaker_no_power/setup()
	for(var/turf/T in markers["a"])
		var/obj/machinery/power/apc/A = place("a", new /obj/machinery/power/apc/bot_gym_on_grid(T))
		A.main_status = 2
		if(!A.cell)
			A.cell = new /obj/item/stock_parts/cell/upgraded(A)
		A.locked = TRUE
		A.lighting = 1
		A.update()

/datum/bot_scenario/duty/light_breaker_no_power/post_spawn()
	..()
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP))

/datum/bot_scenario/duty/light_breaker_no_power/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/power/apc/A = first_placed("a")
	if(goal_attempts || A.lighting != 1 || !A.locked)
		fail_reason = "took the job on: lighting [A.lighting], locked [A.locked]"
		return BOT_GYM_FAIL
	return world.time > start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// Behind a door the engineer's ID doesn't open, an AI aboard: it asks, the AI opens up, and it goes in. Batch mule1 (2026-12-03, an AI
// aboard): the AI opened Cargo Office for engineer after engineer, each found "no path" in through the open door and gave the job up,
// 193 times in twelve shifts. Station-wide, by name alone ("lights out behind a door"): an AI answers every arena.
/datum/bot_scenario/duty/light_breaker/behind_door
	name = "lights out behind a door its ID doesn't open: the AI opens up, and the engineer goes in and sets it to auto"
	desc = "The same room behind a door that opens for Cargo, an engineer with Engineering access and an AI aboard, handed the job with the door to ask at (in a round the duty finds both: in the gym it looks only at the room the bot is in). The engineer asks the AI, the AI opens the door, and it goes in and puts the lighting back to auto, rather than find no way in through the open door and give the job up."
	station_wide = TRUE
	time_limit = 90 SECONDS
	max_goal_attempts = 1
	// Room enough outside (over BOT_SHUT_IN_TILES) that the bot isn't shut in: shut in, any open door is a way through, and the round's
	// "no path" in through the door the AI had opened never showed here
	layout = list(
		"#############",
		"#.......#####",
		"#.......#####",
		"#.......#####",
		"#.......#####",
		"#.......#####",
		"#.......#####",
		"#.......#####",
		"#.......#####",
		"#.......#####",
		"#B......Dqqa#",
		"#############")
	var/mob/living/silicon/ai/ai
	/// The dark room past the door: the door, its two tiles and the APC
	var/area/room

/datum/bot_scenario/duty/light_breaker/behind_door/setup()
	..()
	room = new /area/bot_gym_dark_room
	for(var/turf/T as anything in markers["D"] + markers["q"] + markers["a"])
		var/area/old_area = T.loc
		old_area.contents -= T
		room.contents += T
		T.change_area(old_area, room)
	var/obj/machinery/door/airlock/door = locate() in first_marker("D")
	door.req_access = list(ACCESS_CARGO)

/// The job as the duty hands it over in a round: the APC, and the floor outside the door to ask the AI at
/datum/bot_scenario/duty/light_breaker/behind_door/issue_goal()
	goal_attempts++
	var/turf/door_turf = first_marker("D")
	var/obj/machinery/door/airlock/door = locate() in door_turf
	var/datum/bot_goal/G = new /datum/bot_goal/reset_light_breaker(first_placed("a"), list(get_step(door_turf, WEST), door))
	log_line("issuing goal [G.type] (attempt [goal_attempts]/[max_goal_attempts])")
	if(!brain.assign_goal(G))
		log_line("assign_goal refused")

/datum/bot_scenario/duty/light_breaker/behind_door/post_spawn()
	..()
	ai = bot_make_silicon("AI") //goals/silicon.dm: as a round makes one, at the station's AI landmark
	if(!ai)
		return
	var/datum/bot_silicon/ai/S = new(ai)
	// An easygoing AI: a strict one (rolled at its first look) asks "What for?" at a pressed request, and the radio ask with the reason in
	// it doesn't reach it from the gym's level
	S.greeted = TRUE
	S.strictness = 0.2

/datum/bot_scenario/duty/light_breaker/behind_door/check()
	if(!ai)
		fail_reason = "no AI could be made"
		return BOT_GYM_FAIL
	if(bot_transcript_said("no path to"))
		fail_reason = "found no way in through the door the AI opened"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/duty/light_breaker/behind_door/release_run()
	if(!QDELETED(ai))
		qdel(ai)
	return ..()

/// Two doors: the department's front door (Cargo's), a bit of its hall, then the dark room's own door (the Quartermaster's Office). The
/// AI opens each in turn as it asks. Batch mule1 (2026-12-03): the AI opened Cargo Office or the Morgue for engineer after engineer, who
/// found the room's own door shut past it and gave the job up. Station-wide, by name alone ("lights out behind two doors").
/datum/bot_scenario/duty/light_breaker/behind_door/two_doors
	name = "lights out behind two doors its ID doesn't open: the AI opens each as it asks, and the engineer sets it to auto"
	desc = "Cargo's front door, a bit of hall, then the Quartermaster's Office door, neither opening for an engineer, an AI aboard. It asks at the first, goes through, asks at the second, and puts the lighting back to auto."
	layout = list(
		"###############",
		"#.......#######",
		"#.......#######",
		"#.......#######",
		"#.......#######",
		"#.......#######",
		"#.......#######",
		"#.......#######",
		"#.......#######",
		"#.......#######",
		"#B......Dppeqa#",
		"###############")
	var/area/hall

/datum/bot_scenario/duty/light_breaker/behind_door/two_doors/setup()
	..() //the front door, its two tiles and the APC in the dark room: the front door and the hall moved out to the department's hall
	hall = new /area/bot_gym_department_hall
	for(var/turf/T as anything in markers["D"] + markers["p"] + markers["e"])
		var/area/old_area = T.loc
		var/area/to_area = (T in markers["e"]) ? room : hall
		old_area.contents -= T
		to_area.contents += T
		T.change_area(old_area, to_area)
	var/obj/machinery/door/airlock/inner = new(first_marker("e"))
	inner.req_access = list(ACCESS_QM)

/// The department's hall between its front door and the dark room
/area/bot_gym_department_hall
	name = "Gym Department Hall"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/// The dark room's own area: an AI opens doors on the station, not in maintenance
/area/bot_gym_dark_room
	name = "Gym Dark Room"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

// Coordinator, 2026-11-21: audit batch bm_final3 runs 2 and 4. A saboteur switched the loop off; the crystal was whole for minutes yet, the
// emitters were to be stopped first, and with the suit only planned for a crystal losing integrity every engineer got "no path" to them.
/datum/bot_scenario/suit_for_emitter/loop_off
	name = "supermatter: its loop switched off while it's still whole, a radiation suit goes on first for the emitter the far side of its radiation"
	desc = "As the failing-crystal one, but the crystal hasn't lost any integrity yet: a saboteur has only switched its loop off, which is the first anybody knows of it."
	var/obj/machinery/atmospherics/components/binary/pump/loop

/datum/bot_scenario/suit_for_emitter/loop_off/setup()
	..()
	crystal.damage = 0
	loop = new(get_step(get_step(first_marker("e"), WEST), WEST)) //in the corridor, out of the way
	loop.name = "Gas to Chamber"
	loop.on = FALSE

/datum/bot_scenario/suit_for_emitter/loop_off/post_spawn()
	..()
	var/obj/machinery/power/emitter/E = locate() in first_marker("e")
	failing = brain.sm_crystal_in_trouble(crystal) && !brain.sm_crystal_failing() && !bot_in_crystal_rads(E)

/datum/bot_scenario/suit_for_emitter/loop_off/release_run()
	QDEL_NULL(loop)
	. = ..()

// Bot Shift night28 crew 120 (2026-12-05): with two of its three emitters on, the crystal ran whole at full power, its radiation took in
// both doors of the emitter room and the corridor to them, and the third emitter was "no path" for three engineers, 13 times.
/datum/bot_scenario/suit_for_emitter/running
	name = "supermatter: for an emitter the far side of a running crystal's radiation, whole and fed, a radiation suit goes on first"
	desc = "The crystal's whole and its loop running, and the only way to the emitter still to go on is through its radiation. The suit was planned only for a crystal in trouble, so there was no way to it."
	var/obj/machinery/atmospherics/components/binary/pump/loop

/datum/bot_scenario/suit_for_emitter/running/setup()
	..()
	crystal.damage = 0
	loop = new(get_step(get_step(first_marker("e"), WEST), WEST)) //in the corridor, out of the way
	loop.name = "Gas to Chamber"
	loop.on = TRUE

/datum/bot_scenario/suit_for_emitter/running/post_spawn()
	// An arena is a shut-in place to a bot (under BOT_SHUT_IN_TILES to walk), and the shut-in walk out through radiation
	// (bot_steps_into_hazard()): measured as not shut in, as an engineer out on the station, for the plan made below.
	brain.shut_in_result = FALSE
	brain.shut_in_checked_at = world.time
	..()
	var/obj/machinery/power/emitter/E = locate() in first_marker("e")
	failing = !brain.sm_crystal_in_trouble(crystal) && bot_crystal_rads_out() && !bot_in_crystal_rads(E)

/datum/bot_scenario/suit_for_emitter/running/check()
	if(!failing)
		fail_reason = "the crystal doesn't read as whole and running with its radiation out, the emitter outside it: nothing tried"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/suit_for_emitter/running/release_run()
	QDEL_NULL(loop)
	. = ..()

/datum/bot_scenario/suit_for_emitter/running/clear
	name = "supermatter: for an emitter of a running crystal with a way to it clear of the radiation, no radiation suit"
	desc = "As the one before, but the corridor runs a tile further from the crystal, out of its radiation: no trip for a suit."
	layout = list(
		"###########",
		"#B.......e#",
		"###########",
		"###########",
		"#####Y#####",
		"###########")

/datum/bot_scenario/suit_for_emitter/running/clear/check()
	if(!failing)
		fail_reason = "the crystal doesn't read as whole and running with its radiation out, the emitter outside it: nothing tried"
		return BOT_GYM_FAIL
	if(suits_up)
		fail_reason = "a trip for a radiation suit with a clear way to the emitter"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// The station heat pump (atmospherics/machinery/heat_pump.dm)
// ---------------------------------------------------------------------------------------------

/// Two parcels of freon at the given temperatures, for heat_pump_step().
/datum/bot_scenario/heat_pump_step/proc/freon_parcel(temperature, moles = 10)
	var/datum/gas_mixture/G = new(200)
	ASSERT_GAS(/datum/gas/freon, G)
	G.moles[/datum/gas/freon] = moles
	G.temperature = temperature
	return G

/datum/bot_scenario/heat_pump_step
	name = "atmos: the heat pump's step cools the cold side, warms the hot side by that plus the power spent, and stops at its setpoint"
	desc = "heat_pump_step() on gas it makes itself: the cold side loses heat, the hot side gains that heat and the work, the work stays within the budget, and the cold side goes no colder than its setpoint. The station heat pump moves the heat of the chilled loop (servers, waste, the engine) into the condenser loop that warms distro."
	layout = list(
		"#####",
		"#.B.#",
		"#####")
	time_limit = 10 SECONDS

/datum/bot_scenario/heat_pump_step/make_goal()
	return null

/datum/bot_scenario/heat_pump_step/check()
	// A modest budget: the step is limited by the work it may spend.
	var/datum/gas_mixture/cold = freon_parcel(300)
	var/datum/gas_mixture/hot = freon_parcel(290)
	var/before = cold.thermal_energy() + hot.thermal_energy()
	var/list/step = call("/proc/heat_pump_step")(cold, hot, 50000, 150)
	var/moved = step[1]
	var/work = step[2]
	var/after = cold.thermal_energy() + hot.thermal_energy()
	log_line("budget 50 kJ: moved [round(moved)] J for [round(work)] J of work (COP [round(step[3], 0.01)]); cold 300 -> [round(cold.temperature, 0.1)] K, hot 290 -> [round(hot.temperature, 0.1)] K")
	if(moved <= 0 || cold.temperature >= 300 || hot.temperature <= 290)
		fail_reason = "moved no heat, or moved it the wrong way"
		return BOT_GYM_FAIL
	if(work > 50000 * 1.0001)
		fail_reason = "spent [work] J of work on a 50 kJ budget"
		return BOT_GYM_FAIL
	if(abs((after - before) - work) > max(1, work * 0.001))
		fail_reason = "energy not conserved: the pair gained [round(after - before)] J for [round(work)] J of work"
		return BOT_GYM_FAIL
	// A budget to spare: the cold side stops at its setpoint.
	cold = freon_parcel(300)
	hot = freon_parcel(290)
	call("/proc/heat_pump_step")(cold, hot, 1e12, 150)
	log_line("budget to spare: cold 300 -> [round(cold.temperature, 0.1)] K, hot 290 -> [round(hot.temperature, 0.1)] K")
	if(abs(cold.temperature - 150) > 0.5)
		fail_reason = "the cold side ended at [cold.temperature] K, not its 150 K setpoint"
		return BOT_GYM_FAIL
	// Nothing to spend: nothing moves.
	cold = freon_parcel(300)
	hot = freon_parcel(290)
	call("/proc/heat_pump_step")(cold, hot, 0, 150)
	if(cold.temperature != 300 || hot.temperature != 290)
		fail_reason = "moved heat with no power"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/tesla_escape
	name = "tesla escape: idle engineer leaves zap range"
	desc = "An idle engineer five tiles from a stationary Tesla ball must walk beyond its seven-tile zap range."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	layout = list(
		"############",
		"#o....B....#",
		"############")
	var/obj/singularity/energy_ball/ball

/datum/bot_scenario/tesla_escape/setup()
	ball = new(first_marker("o"))
	STOP_PROCESSING(SSobj, ball) // Keep the source fixed and measure the escape independently of zap damage.
	bot_refresh_hazards()

/datum/bot_scenario/tesla_escape/issue_goal()
	return

/datum/bot_scenario/tesla_escape/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/distance = get_dist(ball, bot)
	if(distance <= 7)
		return BOT_GYM_PENDING
	log_line("engineer reached [distance] tiles from the ball")
	return BOT_GYM_PASS

/datum/bot_scenario/tesla_escape/release_run()
	QDEL_NULL(ball)
	return ..()

/datum/bot_scenario/tesla_escape/space
	name = "tesla escape: suited engineer crosses space to safe flooring"
	desc = "Five tiles from a Tesla ball, a suited engineer can push off the cage wall to cross three space tiles and reach safe flooring."
	layout = list(
		"############",
		"#o...BSSS..#",
		"############")

/datum/bot_scenario/tesla_escape/space/post_spawn()
	arena_area.has_gravity = FALSE
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/eva(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	var/obj/item/tank/internals/emergency_oxygen/tank = new(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_SUITSTORE)
	bot.internal = tank
	bot.forceMove(first_marker("S"))

/// Two engineers reach for one radiation suit (batch mule3 run12, 2026-12-03): the second took it out of the first one's hand, the first
/// put it on anyway, and both wore it until a blast found it deleted on one of them ("The radiation suit taking damage after deletion").
/// Somebody else who gets it first has it: the bot's reach comes too late, as a player's click would (on_another(), bot_items.dm).
/datum/bot_scenario/one_suit_two_hands
	name = "one suit, two hands: a radiation suit somebody else picks up first stays in their hand"
	desc = "An engineer reaches for a radiation suit on the floor, and the man beside it picks it up during the reach. It doesn't come out of his hand."
	job = "Station Engineer"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#Bk.#",
		"#####")
	var/mob/living/carbon/human/other
	var/obj/item/clothing/suit/radiation/suit
	var/reached_at

/datum/bot_scenario/one_suit_two_hands/make_goal()
	return null

/datum/bot_scenario/one_suit_two_hands/post_spawn()
	other = stand_in(first_marker("k"), "Perry Nakata")
	suit = new(first_marker("k"))
	reached_at = world.time
	reach()

/// The reach, and the other picking it up during its pause
/datum/bot_scenario/one_suit_two_hands/proc/reach()
	brain.next_click_time = world.time + 5 //a moment before the grab lands (human_pause())
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, try_pickup_target), suit)
	other.put_in_hands(suit)

/datum/bot_scenario/one_suit_two_hands/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(suit))
		fail_reason = "the suit's gone"
		return BOT_GYM_FAIL
	if(suit.loc == bot)
		fail_reason = "took it out of [other]'s hand ([bot.wear_suit == suit ? "wearing it" : "holding it"]; his hand still holds it: [other.is_holding(suit)])"
		return BOT_GYM_FAIL
	if(world.time < reached_at + 2 SECONDS)
		return BOT_GYM_PENDING
	if(suit.loc == other && other.is_holding(suit) && bot.wear_suit != suit)
		return BOT_GYM_PASS
	fail_reason = "the suit's in [suit.loc]"
	return BOT_GYM_FAIL

/// The other way round: it has the suit in hand and goes to put it on, and somebody takes it out of its hand meanwhile
/datum/bot_scenario/one_suit_two_hands/putting_on
	name = "one suit, two hands: a radiation suit taken out of its hand as it goes to put it on isn't put on"
	desc = "An engineer with a radiation suit in hand goes to put it on, and the man beside it takes the suit during the pause. It isn't put on from his hand."

/datum/bot_scenario/one_suit_two_hands/putting_on/reach()
	suit.forceMove(get_turf(bot))
	bot.put_in_hands(suit)
	brain.next_click_time = world.time + 5
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, wear), suit, ITEM_SLOT_OCLOTHING)
	if(bot.wear_suit == suit)
		log_line("put on with no pause: nothing to take")
		return
	bot.temporarilyRemoveItemFromInventory(suit)
	other.put_in_hands(suit)

/// A dead engineer hears no alarms (batch mule3 run12, 2026-12-03: Emery Haldane, burned to death in Engineering, was "heading over" to
/// five atmosphere alarms after). The station's alarm push goes to every engineer's brain (triggerAlarm(), respond_to_contamination.dm).
/datum/bot_scenario/dead_hears_no_alarm
	name = "a dead engineer hears no atmosphere alarm: no goal, no \"heading over\""
	desc = "An engineer dies, and an atmosphere alarm goes off on its level. Nothing's taken up and nothing's said."
	job = "Station Engineer"
	time_limit = 5 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/rang_at

/datum/bot_scenario/dead_hears_no_alarm/make_goal()
	return null

/datum/bot_scenario/dead_hears_no_alarm/post_spawn()
	bot.death()
	rang_at = world.time
	brain.triggerAlarm("Atmosphere", arena_area, null, null)

/datum/bot_scenario/dead_hears_no_alarm/check()
	if(bot_transcript_said("heading over to check it"))
		fail_reason = "heard it dead: \"heading over to check it\""
		return BOT_GYM_FAIL
	if(brain.current_goal)
		fail_reason = "took up [brain.current_goal.type] dead"
		return BOT_GYM_FAIL
	if(world.time < rang_at + 2 SECONDS)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS
