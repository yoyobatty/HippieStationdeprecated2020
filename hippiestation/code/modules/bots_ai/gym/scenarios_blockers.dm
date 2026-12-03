// Bot Gym: walks that ended "giving up - can't get past X", and route searches made over and over from the same tile. Batch mule3 (12 Bot
// Shifts, 2026-12-03): 1,019 give-ups, and 1,947 "no path" searches that were one bot's third or more from one tile to one place inside
// two seconds of the log's clock. One scenario for each cause found there, each failing on the code before the fix.
//
// Layout letters used here: p a portable flasher, O a windoor facing south its ID doesn't open, k the floor of a room of its own (an area),
// C the caller's tile in that room, P somebody stood in a room, K a creature stood in the way.

/datum/bot_scenario/blockers
	/// It's had its goal: issue_goal() counts the attempt before assign_goal(), whose route search can sleep past a check()
	var/had_goal = FALSE

/// The goal's been taken up and dropped, with no attempts left
/datum/bot_scenario/blockers/proc/gave_up()
	if(brain.current_goal)
		had_goal = TRUE
		return FALSE
	return had_goal && goal_attempts >= max_goal_attempts

/// A shut airlock that opens for Cargo, which gym bots never have
/datum/bot_scenario/blockers/proc/cargo_door(char = "D")
	var/obj/machinery/door/airlock/door = locate() in first_marker(char)
	door.req_access = list(ACCESS_CARGO)
	return door

/// The tiles marked `chars` made a room of their own, so it has doors into it from outside (repair_doorstep(), goals/repair_damage.dm)
/datum/bot_scenario/blockers/proc/make_room(list/chars)
	var/area/room = new /area/bot_gym_locked_room
	for(var/char in chars)
		for(var/turf/T as anything in markers[char])
			var/area/old_area = T.loc
			old_area.contents -= T
			room.contents += T
			T.change_area(old_area, room)
	return room

/area/bot_gym_locked_room
	name = "Gym Locked Room"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

// ---------------------------------------------------------------------------------------------
// The way past movable things: not again through one it has just given up on
// ---------------------------------------------------------------------------------------------

/// mule3 run2: Ray Dubois went for a crate in Brig Control past the portable flashers stored there, couldn't shift them, gave up, and went
/// again every few seconds: 48 give-ups at the flashers in one shift, 80 in the batch. The route past movable things (pass 4,
/// foundation/clear_way.dm) went through one it had just given up on.
/datum/bot_scenario/clear_way/flasher_again
	name = "blockers: gave up at two flashers it can't shift, and doesn't walk back into them on the next try"
	desc = "Two portable flashers nose to tail in a one-wide corridor, a bot at low skill (it only opens, climbs and pushes) sent past them three times over. It gives up at them once; the next two tries find no way, rather than walking back into the same flashers and giving up there each time."
	bot_skill = 0.3
	time_limit = 30 SECONDS
	layout = list(
		"##############",
		"#...######...#",
		"#B...pp......#",
		"#...######..G#",
		"##############")

/datum/bot_scenario/clear_way/flasher_again/setup()
	..()
	for(var/turf/T as anything in markers["p"])
		place("p", new /obj/machinery/flasher/portable(T))

/datum/bot_scenario/clear_way/flasher_again/proc/flasher_giveups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up - can't get past the portable flasher"))
			.++

/datum/bot_scenario/clear_way/flasher_again/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(flasher_giveups() > 1)
		fail_reason = "gave up at the flashers [flasher_giveups()] times: the next walk went back into them"
		return BOT_GYM_FAIL
	if(placed_destroyed("p"))
		fail_reason = "broke a flasher"
		return BOT_GYM_FAIL
	if(goal_attempts >= max_goal_attempts && !brain.current_goal && flasher_giveups() == 1 && bot_transcript_said("no path to"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/clear_way/flasher_again/on_timeout()
	if(flasher_giveups() <= 1)
		return BOT_GYM_PASS
	return ..()

// ---------------------------------------------------------------------------------------------
// Off the books: through a door only when it has what gets it through
// ---------------------------------------------------------------------------------------------

/// mule3: 257 of the 474 door give-ups were walks off the books planned through a door the bot had nothing to open with (no tools, no
/// weapon): it walked there, said "nothing strong enough in hand to smash" it, and gave up at the first try (door_refused_for_good()).
/datum/bot_scenario/blockers/door_no_means
	name = "blockers: off the books with nothing to force a door with, it doesn't walk to the door to give up there"
	desc = "A room behind a door that opens for Cargo, a bot with no card, no tools and nothing to swing, sent there on an errand that would force a door (not an everyday one). There's no way in that it has, so it finds no way, rather than walking up to the door and giving up there."
	max_goal_attempts = 1
	time_limit = 25 SECONDS
	layout = list(
		"###########",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#B........#",
		"#####D#####",
		"#....G....#",
		"###########")

/datum/bot_scenario/blockers/door_no_means/setup()
	cargo_door()

/datum/bot_scenario/blockers/door_no_means/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up - can't get past"))
		fail_reason = "walked to the door it had nothing to open with, and gave up there"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		fail_reason = "got in through a door it had nothing to open with"
		return BOT_GYM_FAIL
	if(bot_transcript_said("no path to") && !brain.current_goal)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The other side of it: with a screwdriver and a multitool it plans through the same door, hacks it, and goes in.
/datum/bot_scenario/blockers/door_no_means/with_tools
	name = "blockers: off the books with a screwdriver and a multitool, it hacks the door it has no card for and goes in"
	desc = "The same room behind Cargo's door, the bot carrying a screwdriver and a multitool: it plans through the door, hacks it open and walks in."
	kit_backpack = list(/obj/item/screwdriver, /obj/item/multitool, /obj/item/clothing/gloves/color/yellow)
	time_limit = 60 SECONDS

/datum/bot_scenario/blockers/door_no_means/with_tools/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	if(gave_up())
		fail_reason = "gave the errand up"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A windoor shuts one edge of its tile
// ---------------------------------------------------------------------------------------------

/// mule3 run6: Sam Delacroix strolling along MetaStation's Command Desk, a row of glass with a windoor in it facing south, came to the
/// windoor's tile from the side and turned back: "Command Desk won't open for me". 21 walks ended so in the batch. The windoor's glass is
/// on its south edge, and the walk went along it, not through it.
/datum/bot_scenario/blockers/windoor_side
	name = "blockers: a stroll along a windoor's open side walks on past it"
	desc = "A one-wide corridor with a windoor in it whose glass faces the wall, a windoor that opens for Cargo only. A stroll along the corridor goes over the windoor's tile from its open side and on, rather than reading the windoor as a shut door in its way."
	time_limit = 20 SECONDS
	layout = list(
		"###########",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#####.....#",
		"#G.O.B....#",
		"###########")
	var/set_off = FALSE

/datum/bot_scenario/blockers/windoor_side/setup()
	var/obj/machinery/door/window/W = new(first_marker("O"))
	W.setDir(SOUTH)
	W.req_access = list(ACCESS_CARGO)
	place("O", W)

/datum/bot_scenario/blockers/windoor_side/make_goal()
	return null

/datum/bot_scenario/blockers/windoor_side/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!set_off)
		set_off = TRUE
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
		return BOT_GYM_PENDING
	if(bot_transcript_said("won't open for me"))
		fail_reason = "read the windoor as a shut door in its way, from its open side"
		return BOT_GYM_FAIL
	if(placed_destroyed("O"))
		fail_reason = "broke or opened the windoor"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A one-way door: free from one side only
// ---------------------------------------------------------------------------------------------

/// mule3: "Medbay won't open for me" ended 36 walks, every one from the hall side of MetaStation's Medbay foyer doors, which open to anyone
/// from inside (unres_sides) and need Medbay's card from the hall. The door stood open when the route was planned, and an errand doesn't
/// follow somebody in, but a door with a free side was taken as free from both.
/datum/bot_scenario/blockers/one_way_in
	name = "blockers: a one-way door stood open doesn't let it in from the wrong side"
	desc = "A door free from the room's side only (unres_sides), stood open, and a bot with no card in the hall sent on a stroll into the room. The door shuts as it sets off. Its route doesn't go in through the open door (it can't get back out, and won't follow somebody in), so it finds no way, rather than walking up to the door and being refused there."
	time_limit = 20 SECONDS
	layout = list(
		"###########",
		"#....G....#",
		"#.........#",
		"#####D#####",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#....B....#",
		"###########")
	var/set_off = FALSE
	var/obj/machinery/door/airlock/door

/datum/bot_scenario/blockers/one_way_in/setup()
	door = cargo_door()
	door.unres_sides = NORTH
	INVOKE_ASYNC(door, TYPE_PROC_REF(/obj/machinery/door, open))

/datum/bot_scenario/blockers/one_way_in/make_goal()
	return null

/datum/bot_scenario/blockers/one_way_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!set_off)
		if(door.density || door.operating)
			return BOT_GYM_PENDING
		set_off = TRUE
		log_line("the door stands open: a stroll into the room, and the door shut")
		brain.pursue(first_marker("G"), "wander")
		INVOKE_ASYNC(door, TYPE_PROC_REF(/obj/machinery/door, close))
		return BOT_GYM_PENDING
	if(bot_transcript_said("won't open for me") || bot_transcript_said("giving up - can't get past"))
		fail_reason = "walked up to the one-way door from the wrong side and was refused"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		fail_reason = "got in through a door it had no card for"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/one_way_in/on_timeout()
	if(bot_transcript_said("no path to"))
		return BOT_GYM_PASS
	return ..()

/// From its free side the same door opens to anybody: a stroll from the room out through it, shut. It was "no path" from inside too.
/datum/bot_scenario/blockers/one_way_out
	name = "blockers: out through a one-way door from its free side, shut"
	desc = "The same door, shut, a bot with no card on its free side sent on a stroll out through it. It opens it (as anybody can from that side) and walks on."
	time_limit = 20 SECONDS
	layout = list(
		"###########",
		"#....B....#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#####D#####",
		"#....G....#",
		"###########")
	var/set_off = FALSE

/datum/bot_scenario/blockers/one_way_out/setup()
	var/obj/machinery/door/airlock/door = cargo_door()
	door.unres_sides = NORTH

/datum/bot_scenario/blockers/one_way_out/make_goal()
	return null

/datum/bot_scenario/blockers/one_way_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!set_off)
		set_off = TRUE
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
		return BOT_GYM_PENDING
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	if(bot_transcript_said("no path to"))
		fail_reason = "found no way out through a door free from its side"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A mech chassis goes dense where it stands
// ---------------------------------------------------------------------------------------------

/// mule3: 19 walks ended at a Ripley chassis being built in Robotics. A chassis is an item till its first part is in, then dense
/// (mecha_construction_paths.dm spawn_result()), and the route searches' picture of the station (station_picture.dm) never heard of the
/// change: it kept the tile as open floor.
/datum/bot_scenario/blockers/chassis_goes_dense
	name = "blockers: a mech chassis that went dense after the route searches last saw it, walked round"
	desc = "A Ripley chassis on the floor of the short way, the long way round free. A route search crosses the tile while the chassis is still an item, then it goes dense as a built one does, and the bot is sent on a stroll to the far end. It goes the long way round, rather than into the chassis and giving up there."
	time_limit = 20 SECONDS
	layout = list(
		"#########",
		"#B..h..G#",
		"#.#####.#",
		"#.......#",
		"#########")
	var/set_off = FALSE

/datum/bot_scenario/blockers/chassis_goes_dense/setup()
	place("h", new /obj/item/mecha_parts/chassis/ripley(first_marker("h")))

/datum/bot_scenario/blockers/chassis_goes_dense/make_goal()
	return null

/datum/bot_scenario/blockers/chassis_goes_dense/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!set_off)
		set_off = TRUE
		var/obj/item/chassis = first_placed("h")
		var/before = brain.can_walk_lawfully_to(first_marker("G")) //the searches see the tile with the chassis still an item
		chassis.density = TRUE //as its first part going in does (mecha_construction_paths.dm spawn_result())
		log_line("a search to the far end ([before ? "a way" : "no way"]), then the chassis went dense: a stroll there")
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
		return BOT_GYM_PENDING
	if(bot_transcript_said("can't get past"))
		fail_reason = "walked into the chassis and gave up there"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Errands that look again every second: not a route search each look
// ---------------------------------------------------------------------------------------------

/// mule3: a drink taken over to somebody in a room the bartender's card doesn't open was a route search every second, 90 of them before the
/// errand gave up: 713 of the repeated "no path" searches in the batch were drinks to go, 138 more deliveries.
/datum/bot_scenario/blockers/drink_no_way
	name = "blockers: a drink for somebody it can't get to is given up after a few looks, not searched for every second"
	desc = "A bot with a drink for somebody stood in a room behind Cargo's door, no card. It looks for a way to them a few times and leaves it, rather than a route search every second for a minute and a half."
	max_goal_attempts = 1
	time_limit = 30 SECONDS
	kit_hands = list(/obj/item/reagent_containers/food/drinks/drinkingglass)
	layout = list(
		"###########",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#B........#",
		"#####D#####",
		"#....P....#",
		"###########")
	var/mob/living/carbon/human/who
	var/started = FALSE

/datum/bot_scenario/blockers/drink_no_way/setup()
	cargo_door()
	who = stand_in(first_marker("P"), "Gym Thirsty")

/datum/bot_scenario/blockers/drink_no_way/make_goal()
	var/obj/item/reagent_containers/food/drinks/drinkingglass/glass = locate() in bot.held_items
	return new /datum/bot_goal/drink_to_go(glass, who)

/datum/bot_scenario/blockers/drink_no_way/proc/searches()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "no path to") && !findtext(line, "not searched again")) //the searches made, not the answers kept (do_repath())
			.++

/datum/bot_scenario/blockers/drink_no_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(searches() > 6)
		fail_reason = "[searches()] route searches to somebody there was no way to"
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/drink_to_go))
		started = TRUE
		return BOT_GYM_PENDING
	if(started && searches())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/drink_no_way/release_run()
	if(!QDELETED(who))
		qdel(who)
	return ..()

// ---------------------------------------------------------------------------------------------
// Security at the door of a room its card doesn't open
// ---------------------------------------------------------------------------------------------

/// mule3: 94 calls for Security ended at a door the officer's card didn't open, Medbay's most: the walk went off the books through it, with
/// nothing to open it with, and gave up there. An officer at the door asks to be let in, as an engineer does for a repair
/// (ask_ai_for_door, goals/repair_damage.dm).
/datum/bot_scenario/blockers/call_behind_door
	name = "blockers: a call from deep in a room its card doesn't open, the officer asks to be let in at the door"
	desc = "Somebody calls Security from the far end of a room behind a door that opens for Cargo, too far in for anywhere outside to do. No AI about. The officer goes to the door and asks to be let in, rather than walking up to it with nothing to open it with and giving up."
	job = "Security Officer"
	max_goal_attempts = 1
	time_limit = 40 SECONDS
	layout = list(
		"#############",
		"####kkCkk####",
		"####kkkkk####",
		"####kkkkk####",
		"####kkkkk####",
		"####kkkkk####",
		"####kkkkk####",
		"####kkkkk####",
		"######D######",
		"#...........#",
		"#...........#",
		"#...........#",
		"#...........#",
		"#...........#",
		"#.....B.....#",
		"#############")

/datum/bot_scenario/blockers/call_behind_door/setup()
	make_room(list("k", "C"))
	cargo_door()

/datum/bot_scenario/blockers/call_behind_door/make_goal()
	var/datum/bot_goal/respond_to_call/G = new
	G.caller_turf = first_marker("C")
	G.caller_name = "Gym Caller"
	return G

/datum/bot_scenario/blockers/call_behind_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't get past"))
		fail_reason = "walked up to the door and gave up there"
		return BOT_GYM_FAIL
	if(bot_transcript_said("let me into"))
		return BOT_GYM_PASS
	// Stood at the door asking (ask_ai_for_door): with no radio in the gym, and no AI, the ask is the door's own request and the wait
	var/datum/bot_goal/respond_to_call/G = brain.current_goal
	if(istype(G) && G.ask_door_step && get_turf(bot) == G.ask_door_step)
		log_line("at the door to ask to be let in")
		return BOT_GYM_PASS
	if(gave_up())
		fail_reason = "gave the call up without asking at the door"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The armory open to Security, and nobody by its door to open it
// ---------------------------------------------------------------------------------------------

/// blockers1: with the armory open to Security, routes went through every armory door (Brig Control, the Armory) whoever was about, and
/// officers on their way to the guns or the lockdown panel gave up at a shut one with no Warden near: 14 "can't get past Brig Control" in
/// 12 Bot Shifts. Station-wide, for the global it sets (GLOB.bot_armory_open_until): run by name.
/datum/bot_scenario/blockers/armory_nobody_near
	name = "blockers: the armory open to Security and nobody near its door to open it, an officer's errand doesn't go to the door"
	desc = "The armory's open to Security, an officer with no armory access sent to a spot behind an armory door, nobody about who could open it. It finds no way there rather than walking up to the shut door and giving up at it."
	job = "Security Officer"
	station_wide = TRUE
	max_goal_attempts = 1
	time_limit = 20 SECONDS
	layout = list(
		"##############",
		"#............#",
		"#............#",
		"#............#",
		"#............#",
		"#............#",
		"#B...........#",
		"######D#######",
		"#.....G......#",
		"##############")
	var/was_open_until

// The armory opened before the bot's about: the goal's issued while post_spawn() is still in give_job_id() (the bank account sleeps)
/datum/bot_scenario/blockers/armory_nobody_near/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ARMORY)
	was_open_until = GLOB.bot_armory_open_until
	GLOB.bot_armory_open_until = world.time + 5 MINUTES

/datum/bot_scenario/blockers/armory_nobody_near/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))

/datum/bot_scenario/blockers/armory_nobody_near/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/blockers/armory_nobody_near/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't get past"))
		fail_reason = "walked up to the armory door with nobody there to open it, and gave up at it"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		fail_reason = "got through an armory door its ID doesn't open"
		return BOT_GYM_FAIL
	if(bot_transcript_said("no path to") && !brain.current_goal) //the search ran, so the goal was taken up
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/armory_nobody_near/release_run()
	GLOB.bot_armory_open_until = was_open_until
	. = ..()

// ---------------------------------------------------------------------------------------------
// A Ripley driven for somewhere there's no way to
// ---------------------------------------------------------------------------------------------

/// blockers1 run12, Robin Castellanos: the ore unloaded, parking the Ripley on the mech bay's charger with no way there (in maintenance), the
/// unload errand asked for a route every second for half a minute of the log's clock, its park step having no limit: 91 of the batch's 189
/// repeated "no path" searches. Letters: Y the Ripley, M the ore machine, Z a charger's port (its floor east of it), walled off.
/datum/bot_scenario/blockers/mech_charger_no_way
	name = "blockers: parking the Ripley on a charger there's no way to, the errand is given up after a few looks, not searched for every second"
	desc = "A miner beside a Ripley whose ore is in, sent to park it on the charger, the only one walled off. It climbs in, finds no way, and leaves the errand after a few looks, rather than a route search every few seconds for minutes."
	job = "Shaft Miner"
	max_goal_attempts = 1
	time_limit = 60 SECONDS
	layout = list(
		"##################",
		"#B.Y......M..#Z..#",
		"#............#...#",
		"##################")
	var/obj/mecha/working/ripley/R
	var/obj/machinery/mineral/ore_redemption/machine

/datum/bot_scenario/blockers/mech_charger_no_way/setup()
	for(var/turf/T in markers["Y"])
		R = new /obj/mecha/working/ripley/mining_roundstart(T)
		place("Y", R)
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

/datum/bot_scenario/blockers/mech_charger_no_way/make_goal()
	var/datum/bot_goal/mech_unload/G = new(R)
	G.phase = "park" //the ore's in: straight to the charger
	return G

/datum/bot_scenario/blockers/mech_charger_no_way/proc/searches()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "no path to") && !findtext(line, "not searched again")) //the searches made, not the answers kept (do_repath())
			.++

/datum/bot_scenario/blockers/mech_charger_no_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(searches() > 4)
		fail_reason = "[searches()] route searches for a charger there was no way to"
		return BOT_GYM_FAIL
	if(bot_mech_on_charger(R))
		fail_reason = "got the Ripley on a charger it was walled off from"
		return BOT_GYM_FAIL
	if(brain.current_goal)
		had_goal = TRUE
		return BOT_GYM_PENDING
	if(had_goal && searches())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/mech_charger_no_way/release_run()
	if(R)
		qdel(R)
	if(machine)
		qdel(machine)
	. = ..()

// ---------------------------------------------------------------------------------------------
// Somebody there's no way to, pacing
// ---------------------------------------------------------------------------------------------

/// blockers2 run2, Cam Oyelaran: in a fight with somebody pacing a Brig cell it couldn't get into, a route search for each tile they stepped
/// to, 118 in a minute of the log's clock (do_repath() kept "no way" by the tile). Letters: k the walled-off room, P where they start.
/datum/bot_scenario/blockers/pacing_no_way
	name = "blockers: somebody there's no way to, pacing about, isn't searched for afresh at every step they take"
	desc = "Somebody pacing a room walled off from the bot, the bot told to go to them once a second as they move. It finds no way and keeps that answer for them a moment, rather than a route search for each tile they step to."
	max_goal_attempts = 0
	time_limit = 12 SECONDS
	layout = list(
		"######################",
		"#B...................#",
		"#....................#",
		"#....................#",
		"#....................#",
		"######################",
		"#Pkkkkkk.............#",
		"######################")
	var/mob/living/carbon/human/who
	var/step_at = 1

/datum/bot_scenario/blockers/pacing_no_way/setup()
	who = stand_in(first_marker("P"), "Gym Pacer")

/datum/bot_scenario/blockers/pacing_no_way/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/pacing_no_way/proc/searches()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "no path to") && !findtext(line, "not searched again")) //the searches made, not the answers kept (do_repath())
			.++

/datum/bot_scenario/blockers/pacing_no_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(searches() > 4)
		fail_reason = "[searches()] route searches for somebody there was no way to, one a step they took"
		return BOT_GYM_FAIL
	// A step along the room, and the bot told to go to them again
	var/list/room = markers["k"]
	var/turf/next = room[(step_at++ % length(room)) + 1]
	who.forceMove(next)
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), who, "follow")
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/pacing_no_way/on_timeout()
	if(searches())
		return BOT_GYM_PASS
	fail_reason = "never searched for a way to them"
	return BOT_GYM_FAIL

/datum/bot_scenario/blockers/pacing_no_way/release_run()
	if(!QDELETED(who))
		qdel(who)
	return ..()

// ---------------------------------------------------------------------------------------------
// A monster stood still in the way
// ---------------------------------------------------------------------------------------------

/// blockers2 run7, Alex Reyes: an exploring cook stood 502 seconds in the doorway of a space ruin (Kitty Den), its Cat Surgeon stood still
/// in the way, the walk home tried again and again into it. Its AI was parked (AI_Z_OFF: no player's client on that level when it looked),
/// nothing woke it when the bot crew got there, and a creature in the way was "nothing bot AI knows how to clear". Here a carp parked the
/// same way in a one-wide corridor, held where it is (a doorway with nowhere to push it), and the walk along it set off again each second.
/datum/bot_scenario/blockers/monster_in_way
	name = "blockers: a monster stood still in its way is woken, as walking up to it wakes it for a player, and it's gone for or given way to"
	desc = "A carp parked with its AI off for want of a player on the level, in a one-wide corridor, and a cook with nothing to hit it with walking along the corridor. The walk wakes it rather than pressing on it for ever."
	job = "Cook"
	time_limit = 15 SECONDS
	layout = list(
		"#########",
		"#B..K..G#",
		"#########")
	var/mob/living/simple_animal/hostile/carp/carp

/datum/bot_scenario/blockers/monster_in_way/setup()
	carp = new(first_marker("K"))
	carp.move_resist = MOVE_FORCE_OVERPOWERING //nowhere to push it, as in the ruin's doorway
	carp.toggle_ai(AI_Z_OFF) //parked: no player's client on its level

/datum/bot_scenario/blockers/monster_in_way/post_spawn()
	..()
	brain.nerve = 0.2

/datum/bot_scenario/blockers/monster_in_way/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/monster_in_way/proc/passed()
	return carp.AIStatus == AI_ON

/datum/bot_scenario/blockers/monster_in_way/check()
	if(passed())
		return BOT_GYM_PASS
	if(bot_lost())
		return BOT_GYM_FAIL
	// The walk home, set off again whenever the last one's ended (fly_home's next look)
	if(!brain.pursuing_kind && get_turf(bot) != first_marker("G"))
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/monster_in_way/on_timeout()
	fail_reason = "walked into [carp], parked, for [time_limit / 10] seconds, and it never woke"
	return BOT_GYM_FAIL

/datum/bot_scenario/blockers/monster_in_way/release_run()
	if(!QDELETED(carp))
		qdel(carp)
	return ..()

/datum/bot_scenario/blockers/monster_in_way/officer
	name = "blockers: a monster stood still in an officer's way is gone for"
	desc = "The same parked carp in the corridor, and an officer with a baton walking along it: it goes for the carp, as it does one it sees on the station."
	job = "Security Officer"
	kit_hands = list(/obj/item/melee/baton/loaded)

/datum/bot_scenario/blockers/monster_in_way/officer/post_spawn()
	..()
	brain.register_security()

/datum/bot_scenario/blockers/monster_in_way/officer/passed()
	return brain.attacker == carp

// ---------------------------------------------------------------------------------------------
// Somebody stood still in a hall
// ---------------------------------------------------------------------------------------------

/// blockers3: 650 of 918 give-ups were somebody in the way, most of them standing still. Routes don't keep off people, so a walk went
/// straight into whoever stood in a hall, asked them to move (a bot that wasn't busy stepped aside, nobody else did), and gave up after
/// three tries, however wide the hall. A three-bot brawl in run2's Central Primary Hallway gave up on each other 131 times: the one
/// fighting waited for a swap that never comes (a fighter's on harm intent, a swap is help with help).
/datum/bot_scenario/blockers/stood_in_hall
	name = "blockers: somebody stood still in a hall, in the way, is walked round"
	desc = "A hall three wide with somebody stood in the middle of it, not one of the bot crew (nobody to step aside), and the bot walking to the far end of it. It goes round them as a player does, rather than walking into them three times and giving up."
	time_limit = 15 SECONDS
	layout = list(
		"############",
		"#..........#",
		"#B....P...G#",
		"#..........#",
		"############")
	var/mob/living/carbon/human/who

/datum/bot_scenario/blockers/stood_in_hall/setup()
	who = stand_in(first_marker("P"), "Gym Stander")

/datum/bot_scenario/blockers/stood_in_hall/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/stood_in_hall/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't get past Gym Stander"))
		fail_reason = "gave up on somebody stood in a hall it could have gone round"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return get_turf(who) == first_marker("P") ? BOT_GYM_PASS : BOT_GYM_FAIL
	if(!brain.pursuing_kind)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/stood_in_hall/release_run()
	if(!QDELETED(who))
		qdel(who)
	return ..()

/// Climbed in over a crate and a table, out again over the crate. Stood on a table, every climbable thing in the way was waved through as a
/// table (one stood on a table walks on to the next: table/CanPass()), so the crate was never climbed and the bot walked into it for ever:
/// an engineer stood 8 minutes on a theatre table between a toy box and the walls (Bot Shift blockers4 run8, Micah Pemberton).
/datum/bot_scenario/blockers/table_then_crate
	name = "blockers: stood on a table, a crate the way out, it's climbed"
	desc = "The bot stands on a table in a nook, walls on three sides and a crate on the fourth with a wall behind it (no shoving it along), and walks out to the far end of the room. It climbs over the crate, as it did on the way in, rather than walking into it for ever."
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B.####",
		"##....#",
		"##...G#",
		"#######")

/datum/bot_scenario/blockers/table_then_crate/setup()
	var/list/hall = markers["."]
	place("t", new /obj/structure/table/wood(first_marker("B")))
	place("Q", new /obj/structure/closet/crate/wooden/toy(hall[1]))

/datum/bot_scenario/blockers/table_then_crate/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/table_then_crate/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	if(!brain.pursuing_kind)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
	return BOT_GYM_PENDING

/// A drone in the bag for somebody it has no way to: it was after them a search a second for the step's 150 clicks, goal after goal (71 of
/// the 128 repeated "no path" lines of 12 Bot Shifts, blockers4 run2: Quinn Larsen's victim in a Brig cell).
/datum/bot_scenario/circuit_drone/walled_in
	name = "blockers: a drone for somebody walled in, it waits in the bag"
	desc = "A traitor Scientist with a drone in its bag for its target, the target walled in where nobody can get to them. It looks for a way there, finds none, and keeps the drone for later, not after them a route search a second."
	time_limit = 20 SECONDS
	kit_backpack = list(/obj/item/screwdriver)
	layout = list(
		"##########",
		"#B.....###",
		"#......#Q#",
		"#......###",
		"##########")
	/// Seconds of check() it's spent on the release goal
	var/release_seconds = 0

/datum/bot_scenario/circuit_drone/walled_in/post_spawn()
	..()
	var/obj/item/electronic_assembly/drone/D = new(bot)
	if(!bot.equip_to_slot_if_possible(D, ITEM_SLOT_BACKPACK, disable_warning = TRUE))
		bot.put_in_hands(D)
	GLOB.bot_circuit_made[D] = plan

/datum/bot_scenario/circuit_drone/walled_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/release_drone))
		release_seconds++
		if(release_seconds > 6)
			fail_reason = "after Vic with the drone for [release_seconds] seconds, with no way to them"
			return BOT_GYM_FAIL
	if(world.time - start_time < 15 SECONDS)
		return BOT_GYM_PENDING
	if(!release_seconds && !bot_transcript_said("the drone can wait"))
		fail_reason = "never took the drone after Vic"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A MULE stood still on its way somewhere (finding its route again, or held up) in a wide hall: not parked to the route search
/// (bot_parked_mule()), so the route went through it, three tries and given up with room beside it (Bot Shift blockers4 run4, Parker Osei
/// in the Cargo Bay). Its AI is off here, so it stays stood still in the middle of its delivery.
/datum/bot_scenario/mule_traffic/stalled_wide
	name = "blockers: a MULE stood still on its way, in a wide hall, is walked round"
	desc = "A MULE in the middle of a hall three wide, on its way somewhere but stood still, and the bot walking to the far end. It goes round the MULE, rather than walking into it three times and giving up."
	time_limit = 15 SECONDS
	layout = list(
		"############",
		"#..........#",
		"#B...q....G#",
		"#..........#",
		"############")
	mule_to = "G"

/datum/bot_scenario/mule_traffic/stalled_wide/post_spawn()
	mule.mode = BOT_DELIVER
	mule.toggle_ai(AI_OFF)

/datum/bot_scenario/mule_traffic/stalled_wide/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(gave_up_on_mule())
		fail_reason = "gave up getting past the MULE ([brain.last_path_fail_reason])"
		return BOT_GYM_FAIL
	if(get_turf(mule) != first_marker("q"))
		fail_reason = "the MULE moved: the scenario's meant to keep it stood still"
		return BOT_GYM_FAIL
	if(!at_goal())
		return BOT_GYM_PENDING
	// A moment behind it, then round: the whole MULE wait (8 s) stood behind a cart in a wide hall isn't what a player does
	if(world.time - start_time > 6 SECONDS)
		fail_reason = "went round the MULE, but only after [(world.time - start_time) / 10] seconds behind it"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blockers/table_then_crate/on_timeout()
	fail_reason = "stood on the table at [bot_coord(get_turf(bot))] for [time_limit / 10] seconds, the crate in the way never climbed"
