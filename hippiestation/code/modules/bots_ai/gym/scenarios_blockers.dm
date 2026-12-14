// Bot Gym: walks that ended "giving up - can't get past X", and route searches made over and over from the same tile. Batch mule3 (12 Bot
// Shifts, 2026-12-03): 1,019 give-ups, and 1,947 "no path" searches that were one bot's third or more from one tile to one place inside
// two seconds of the log's clock. One scenario for each cause found there, each failing on the code before the fix.
//
// Layout letters used here: p a portable flasher, O a windoor facing south its ID doesn't open, k the floor of a room of its own (an area),
// C the caller's tile in that room, P somebody stood in a room, K a creature stood in the way.
// e an airlock its ID doesn't open, stood open (helper_shut_in_too).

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
	// At the door with no AI and no call it can make (no radio in the gym), the ask ends at once (the approved ruling of 2026-12-05,
	// goals/repair_damage.dm ask_ai_for_door): it got as far as asking, which is what this is about, and check() can miss the instant it stood there
	if(bot_transcript_said("asked to be let in at"))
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

/// The Warden a few tiles from an armory door, not holding it (its time at the door up, or on other business): the door was taken as held
/// for anybody with armory access near it, and an officer waited at it, shut, for 83 s (Bot Shift blockers9 run2, Lee Montague in Brig
/// Control, Parker Osei the Warden). Station-wide, for the global it sets (GLOB.bot_armory_open_until): run by name.
/datum/bot_scenario/blockers/armory_nobody_near/warden_not_holding
	name = "blockers: the armory open to Security, the Warden near its door but not holding it, an officer's errand doesn't wait at the door"
	desc = "As with nobody near the armory door, but the Warden (one of the bot crew, its ID opens the door) stands a few tiles off on the far side, not at the door. It isn't holding it, so the officer finds no way there rather than walking up to the shut door and waiting on it."
	layout = list(
		"##############",
		"#............#",
		"#............#",
		"#............#",
		"#............#",
		"#............#",
		"#B...........#",
		"######D#######",
		"#.....G...K..#",
		"##############")
	var/mob/living/carbon/human/keeper

/datum/bot_scenario/blockers/armory_nobody_near/warden_not_holding/setup()
	. = ..()
	keeper = second_bot(first_marker("K"), "Wren Keeper")
	keeper.mind.assigned_role = "Warden"
	var/obj/item/card/id/card = new(keeper)
	card.access = list(ACCESS_ARMORY, ACCESS_SECURITY, ACCESS_BRIG)
	keeper.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/blockers/armory_nobody_near/warden_not_holding/check()
	if(bot_transcript_said("stuck heading to"))
		fail_reason = "waited at the shut armory door on a Warden who wasn't holding it"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/blockers/armory_nobody_near/warden_not_holding/release_run()
	if(!QDELETED(keeper))
		qdel(keeper)
	return ..()

// ---------------------------------------------------------------------------------------------
// A Ripley driven for somewhere there's no way to
// ---------------------------------------------------------------------------------------------

/// blockers1 run12, Robin Castellanos: the ore unloaded, parking the Ripley on the mech bay's charger with no way there (in maintenance), the
/// unload errand asked for a route every second for half a minute of the log's clock, its park step having no limit: 91 of the batch's 189
/// repeated "no path" searches. Then, with a limit, the errand was given up instead, the Ripley left where it stood with its pilot in it, and
/// the charge errand after it sent for the same charger (blockers6 run12, Cam Oyelaran, Robotics' mech bay). A charger it can't get to isn't
/// one: it parks without, and climbs out. Letters: Y the Ripley, M the ore machine, Z a charger's port (its floor east of it), walled off.
/datum/bot_scenario/blockers/mech_charger_no_way
	name = "blockers: parking the Ripley with the only charger walled off, it parks without one and climbs out, not searched for every second"
	desc = "A miner beside a Ripley whose ore is in, sent to park it on the charger, the only one walled off. It climbs in, sees there's no way to the charger, parks where it is and climbs out, rather than a route search every few seconds for minutes or the errand given up with it sat in the Ripley."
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
	if(had_goal)
		if(brain.in_mech())
			fail_reason = "the errand's over with it still sat in the Ripley"
			return BOT_GYM_FAIL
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

/// The same carp, parked before the bot got to its level, and the bot getting there (onTransitZ(), as off a shuttle; a gym bot never
/// changes level, so it's called as the shuttle calls it). Before, only a player's client arriving woke it, and Lavaland's fauna stood
/// like statues for the miners all shift.
/datum/bot_scenario/blockers/parked_wakes_on_arrival
	name = "blockers: a creature parked for want of a player on its level wakes when the bot crew gets there"
	desc = "A carp parked with its AI off, down a corridor from where the bot gets to the level. It comes for the bot, as it does a player getting off the shuttle."
	job = "Cook"
	time_limit = 10 SECONDS
	layout = list(
		"#########",
		"#B.....K#",
		"#########")
	var/mob/living/simple_animal/hostile/carp/carp

/datum/bot_scenario/blockers/parked_wakes_on_arrival/setup()
	carp = new(first_marker("K"))
	carp.toggle_ai(AI_Z_OFF) //parked: no player's client on its level

/datum/bot_scenario/blockers/parked_wakes_on_arrival/post_spawn()
	..()
	bot.onTransitZ(null, bot.z) //got to the level

/datum/bot_scenario/blockers/parked_wakes_on_arrival/make_goal()
	return null

/datum/bot_scenario/blockers/parked_wakes_on_arrival/check()
	if(carp.target == bot)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/parked_wakes_on_arrival/on_timeout()
	fail_reason = "[carp] stayed parked ([carp.AIStatus]) with the bot on its level"
	return BOT_GYM_FAIL

/datum/bot_scenario/blockers/parked_wakes_on_arrival/release_run()
	if(!QDELETED(carp))
		qdel(carp)
	return ..()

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

/// blockers7 run1, Sage Whitlock: a janitor on its rounds gave up on Ray Dubois, stood still in a doorway, and the next walk to the same
/// stop went straight back into him (routes don't see people): five give-ups in about four seconds. Sent the same way every second
/// here, it gives up once, then doesn't walk into him again while the few seconds a person gets (BOT_PERSON_BLOCK_REST) last.
/datum/bot_scenario/blockers/stood_in_gap
	name = "blockers: given up on somebody stood in a one-wide gap, the next walks don't go back into them for a few seconds"
	desc = "Somebody (not one of the bot crew) stands still in the only gap in a wall, and the bot is sent to the far side every second it isn't walking. It walks into them, gives up, and then sets off no walk through them again for the few seconds a person gets to move."
	time_limit = 15 SECONDS
	layout = list(
		"###########",
		"#....#....#",
		"#B...P...G#",
		"#....#....#",
		"###########")
	var/mob/living/carbon/human/who

/datum/bot_scenario/blockers/stood_in_gap/setup()
	who = stand_in(first_marker("P"), "Gap Stander")
	who.a_intent = INTENT_HARM //on help, walking into them swaps places (living/MobBump()), as with anybody else not minding
	ADD_TRAIT(who, TRAIT_PUSHIMMUNE, "bot_gym") //and Hippie lets a walk push anybody along: Ray Dubois was a cuffed prisoner being led, who can't be

/datum/bot_scenario/blockers/stood_in_gap/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/stood_in_gap/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up - can't get past Gap Stander"))
			.++

/datum/bot_scenario/blockers/stood_in_gap/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(who) || get_turf(who) != first_marker("P"))
		fail_reason = "the stander was moved or deleted"
		return BOT_GYM_FAIL
	if(give_ups() > 1)
		fail_reason = "gave up on the stander [give_ups()] times in [DisplayTimeText(world.time - start_time)]"
		return BOT_GYM_FAIL
	if(world.time - start_time > 8 SECONDS)
		if(give_ups() == 1)
			return BOT_GYM_PASS
		fail_reason = "never walked into the stander and gave up (nothing tested)"
		return BOT_GYM_FAIL
	if(!brain.pursuing_kind)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/stood_in_gap/release_run()
	if(!QDELETED(who))
		qdel(who)
	return ..()

/// A stroll refused for somebody stood on the way went through every pick there was in the one instant, each a route search, and wrote
/// each pick's room off for minutes: stood beside it in a hall, every way went through them, eight picks in 20 ms and the Theatre and the
/// Service Hallway among the rooms avoided (Bot Shift blockers9 run2, Grabby, in the crowd at a plasma fire).
/datum/bot_scenario/blockers/stroll_person_beside_it
	name = "blockers: somebody stood beside it in a dead-end hall, its stroll tries a few spots and waits, not every spot at once"
	desc = "The bot at the dead end of a one-wide hall, somebody who won't move stood on the next tile, given up on a moment ago. It sets off on a stroll, and every spot is past them. It tries three at most and waits a moment for them to move, rather than trying all twelve in the one instant and then taking the long break it takes when there's nowhere at all to go."
	time_limit = 10 SECONDS
	layout = list(
		"###########",
		"#BP.......#",
		"###########")
	var/mob/living/carbon/human/who
	var/started = FALSE

/datum/bot_scenario/blockers/stroll_person_beside_it/setup()
	who = stand_in(first_marker("P"), "Hall Stander")
	who.a_intent = INTENT_HARM //no swap
	ADD_TRAIT(who, TRAIT_PUSHIMMUNE, "bot_gym") //no push

/datum/bot_scenario/blockers/stroll_person_beside_it/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/stroll_person_beside_it/proc/refusals()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "Hall Stander still in the way to")) //the route refused, not the lines that quote it
			.++

/datum/bot_scenario/blockers/stroll_person_beside_it/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started)
		started = TRUE
		LAZYSET(brain.failed_blockers, who, world.time + 10 SECONDS) //given up on a moment ago
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, begin_wander_pick))
		return BOT_GYM_PENDING
	if(refusals() > 3)
		fail_reason = "[refusals()] spots tried through Hall Stander at once"
		return BOT_GYM_FAIL
	if(brain.wander_fail_streak)
		fail_reason = "taken as nowhere to go at all (the long wait before the next stroll)"
		return BOT_GYM_FAIL
	if(world.time - start_time >= 3 SECONDS)
		if(refusals())
			return BOT_GYM_PASS
		fail_reason = "no stroll went their way (nothing tested)"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/stroll_person_beside_it/release_run()
	if(!QDELETED(who))
		qdel(who)
	return ..()

/// In a fight, somebody who won't move on the one tile between it and the one it's after: bumped, given up on, and set off into again at
/// once, eleven times a second (Bot Shift blockers9 run6, Lee Montague in a maintenance brawl). It waits short of them now (person_hold()).
/datum/bot_scenario/blockers/fight_past_crowd
	name = "blockers: in a fight, somebody stood in the one-wide way to the foe, it gives up on them once and waits, not every moment"
	desc = "The bot punched by somebody stood at the end of a one-wide hall, a third person who won't move stood between them. It goes for them, walks into the one in the way and gives up on getting past, then waits short of them, rather than walking into them and giving up again several times a second."
	job = "Assistant"
	time_limit = 15 SECONDS
	layout = list(
		"#########",
		"#B..P..F#",
		"#########")
	var/mob/living/carbon/human/who
	var/mob/living/carbon/human/foe
	/// When it first went for the foe (the five seconds are from then)
	var/went_at = 0

/datum/bot_scenario/blockers/fight_past_crowd/setup()
	who = stand_in(first_marker("P"), "Crowd Stander")
	who.a_intent = INTENT_HARM //no swap
	ADD_TRAIT(who, TRAIT_PUSHIMMUNE, "bot_gym") //no push

/datum/bot_scenario/blockers/fight_past_crowd/post_spawn()
	foe = second_bot(first_marker("F"), "Brawl Foe") //one of the bot crew, held still: a plain stand-in was taken as down at once
	foe.a_intent = INTENT_HARM
	foe.bot_brain.stand_still_until = world.time + time_limit
	ADD_TRAIT(foe, TRAIT_PUSHIMMUNE, "bot_gym")
	brain.nerve = 1 //it fights, not runs
	brain.on_attacked(foe, "punched", null)

/datum/bot_scenario/blockers/fight_past_crowd/make_goal()
	return null //the fight is the job

/datum/bot_scenario/blockers/fight_past_crowd/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "can't get past Crowd Stander"))
			.++

/datum/bot_scenario/blockers/fight_past_crowd/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(give_ups() > 1)
		fail_reason = "gave up on the one in the way [give_ups()] times in [DisplayTimeText(world.time - start_time)]"
		return BOT_GYM_FAIL
	if(!went_at && brain.pursue_target == foe)
		went_at = world.time
	// Five seconds from its first move on them, not from the start: in a full gym's crowd a brain's first look can come 4.5 s late, and in
	// 2 of the night's full gyms the five seconds were over before it had moved (night 2026-12-06). Never moving at all is the time limit.
	if(went_at && world.time - went_at >= 5 SECONDS)
		if(give_ups() == 1)
			return BOT_GYM_PASS
		fail_reason = "went for the foe and never got as far as the one in the way (nothing tested)"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/fight_past_crowd/release_run()
	for(var/mob/living/carbon/human/H in list(who, foe))
		if(!QDELETED(H))
			qdel(H)
	return ..()

/// Getting away from somebody, with a person it gave up on a moment ago stood in the one way out: it doesn't stand and wait for them, as an
/// errand does (person_hold()), but goes into them, for a swap, a shove or a way round.
/datum/bot_scenario/blockers/run_from_past_person
	name = "blockers: running from somebody, a person just given up on in the way out isn't waited for"
	desc = "The bot running from somebody at the closed end of a one-wide hall, a person who won't move in the way out, given up on a moment ago. It doesn't stand short of them waiting for them to move, as it would on an errand."
	job = "Assistant"
	time_limit = 10 SECONDS
	layout = list(
		"############",
		"#F.B.P.....#",
		"############")
	var/mob/living/carbon/human/who
	var/mob/living/carbon/human/foe

/datum/bot_scenario/blockers/run_from_past_person/setup()
	who = stand_in(first_marker("P"), "Way-out Stander")
	who.a_intent = INTENT_HARM
	ADD_TRAIT(who, TRAIT_PUSHIMMUNE, "bot_gym")
	foe = stand_in(first_marker("F"), "Hall Menace")

/datum/bot_scenario/blockers/run_from_past_person/post_spawn()
	LAZYSET(brain.failed_blockers, who, world.time + 10 SECONDS) //given up on a moment ago
	brain.run_from(foe, "gym: getting away")

/datum/bot_scenario/blockers/run_from_past_person/make_goal()
	return null //driven from post_spawn()

/datum/bot_scenario/blockers/run_from_past_person/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "waiting for Way-out Stander to move"))
			fail_reason = "stood waiting for the one in the way out while getting away"
			return BOT_GYM_FAIL
	if(world.time - start_time >= 4 SECONDS)
		if(bot_transcript_said("getting away from Hall Menace"))
			return BOT_GYM_PASS
		fail_reason = "never set off to get away (nothing tested)"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/run_from_past_person/release_run()
	for(var/mob/living/carbon/human/H in list(who, foe))
		if(!QDELETED(H))
			qdel(H)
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

// ---------------------------------------------------------------------------------------------
// A pet in a pen's doorway
// ---------------------------------------------------------------------------------------------

/// blockers5 run1: Jo Sandoval, gone into Hydroponics' cow pen for air, gave up 24 times in ten minutes of the shift with a cow stood on the
/// pen's windoor tile: "can't get past the cow". The pen's corner tile has glass on its south and east sides, so the way out from it is a
/// diagonal on to the windoor's tile, and a diagonal step into a creature never swaps with it (living/MobBump(): no swap mid-diagonal).
/// Straight into it, as a player walks, it swaps.
/datum/bot_scenario/blockers/cow_in_pen_door
	name = "blockers: out of a pen past a cow stood on its windoor tile, from the corner whose way out is a diagonal"
	desc = "Hydroponics' cow pen: two rows of floor, glass along the south and between the pen's corner and the floor outside, a windoor facing south at the east end, and a cow stood on the windoor's tile. The bot in the pen's corner strolls out: to the tile beside the cow, and straight on into it, which swaps them, rather than walking into it on the diagonal three times and giving up."
	time_limit = 15 SECONDS
	layout = list(
		"#########",
		"#...K####",
		"#nnB.####",
		"#.......#",
		"#......G#",
		"#########")
	/// The pen's corner tile: glass on its south and east sides
	var/corner_char = "B"
	var/mob/living/simple_animal/cow/cow

/datum/bot_scenario/blockers/cow_in_pen_door/setup()
	var/turf/pen_door = first_marker("K")
	var/obj/machinery/door/window/W = new(pen_door)
	W.setDir(SOUTH)
	W.name = "Animal pen"
	place("K", W)
	for(var/turf/T as anything in markers["n"] + markers[corner_char])
		new /obj/structure/window/reinforced(T) //facing south, as the pen's are
	var/obj/structure/window/reinforced/east = new(first_marker(corner_char))
	east.setDir(EAST)
	cow = new(pen_door)
	cow.toggle_ai(AI_OFF) //stood still in the doorway, as it was when the walks out came to it

/datum/bot_scenario/blockers/cow_in_pen_door/make_goal()
	return null //a stroll out, set off from check()

/datum/bot_scenario/blockers/cow_in_pen_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.last_path_fail_reason && findtext(brain.last_path_fail_reason, "the cow"))
		fail_reason = "gave up getting out of the pen ([brain.last_path_fail_reason])"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	if(!brain.pursuing_kind)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/cow_in_pen_door/on_timeout()
	fail_reason = "still in the pen at [bot_coord(get_turf(bot))] after [time_limit / 10] seconds, the cow in its doorway"
	return BOT_GYM_FAIL

/datum/bot_scenario/blockers/cow_in_pen_door/release_run()
	if(!QDELETED(cow))
		qdel(cow)
	return ..()

/datum/bot_scenario/blockers/cow_in_pen_door/beside
	name = "blockers: out of a pen past a cow stood on its windoor tile, from the tile beside it"
	desc = "The same pen and cow, the bot on the tile beside the windoor's: straight on into the cow swaps them, and it walks out."
	layout = list(
		"#########",
		"#..BK####",
		"#nnq.####",
		"#.......#",
		"#......G#",
		"#########")
	corner_char = "q"

// ---------------------------------------------------------------------------------------------
// A foe behind glass
// ---------------------------------------------------------------------------------------------

/// blockers5 run2: Redshirt McBeat, a clown, stood at the Brig's glass going for an operative in a Syndicate suit inside, with no way in: a
/// route search twice a second (the moment's answer kept in between), 400 asks in a minute. A nanosuit is fought until it's cuffed or dead
/// (handle_combat()), so the fight never ended, and the next look round sent it straight back at the pane.
/datum/bot_scenario/blockers/suit_behind_glass
	name = "blockers: a nanosuit behind glass it has no way past is let go after a while, not searched for a way to twice a second"
	desc = "A room shut off from the hall by a wall of glass, no door, a man in a nanosuit in it, and the bot in the hall with a toolbox. It goes for the suit, finds no way in, looks again every few seconds, and after a while lets it be, without going straight back for it."
	time_limit = 40 SECONDS
	kit_hands = list(/obj/item/storage/toolbox/mechanical)
	layout = list(
		"###########",
		"#.........#",
		"#..B......#",
		"#.........#",
		"#WWWWWWWWW#",
		"#....C....#",
		"###########")
	var/mob/living/carbon/human/suit
	var/went_for = FALSE

/datum/bot_scenario/blockers/suit_behind_glass/issue_goal()
	return

/datum/bot_scenario/blockers/suit_behind_glass/post_spawn()
	..()
	suit = stand_in(first_marker("C"), "Nate Nanosuit")
	var/obj/item/clothing/suit/space/hardsuit/nano/N = new(suit.loc)
	suit.equip_to_slot_if_possible(N, ITEM_SLOT_OCLOTHING, FALSE, TRUE, TRUE)

/// Route searches that found no way: the moment's kept answer ("as a moment ago") isn't one
/datum/bot_scenario/blockers/suit_behind_glass/proc/searches()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "no path to") && !findtext(line, "as a moment ago"))
			.++

/datum/bot_scenario/blockers/suit_behind_glass/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.state == BOT_STATE_COMBAT && brain.attacker == suit)
		went_for = TRUE
	// The look round that spots it, once a second (look_out_for_trouble(), bot_witness.dm), which a gym bot between goals doesn't take
	if(!QDELETED(suit) && world.time - start_time >= 1 SECONDS)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, take_on_the_suit), suit)
	if(searches() > 20)
		fail_reason = "searched for a way to the suit [searches()] times in [(world.time - start_time) / 10] seconds"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/suit_behind_glass/on_timeout()
	if(!went_for)
		fail_reason = "never went for the suit: the scenario's meant to start a fight it can't get to"
		return BOT_GYM_FAIL
	if(brain.state == BOT_STATE_COMBAT && brain.attacker == suit)
		fail_reason = "still at the glass going for the suit after [time_limit / 10] seconds ([searches()] route searches)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blockers/suit_behind_glass/release_run()
	if(!QDELETED(suit))
		qdel(suit)
	return ..()

/// A prisoner in cuffs left stood in the way, nobody leading them. Walked into, a player swaps places with them (living.dm MobBump()): the
/// walk took them for somebody who wouldn't move and gave up three tries later. An officer that had lost hold of a cuffed rioter in a cell
/// door gave up on its way out past him eight times in a second (Bot Shift blockers4 run6, Drew Halvorsen).
/datum/bot_scenario/blockers/prisoner_in_hall
	name = "blockers: a prisoner in cuffs it arrested, stood at a turn of a one-wide hall, is moved past"
	desc = "A hall one tile wide that turns a corner, a man in handcuffs stood in the corner, nobody leading him, and the bot that arrested him (harm intent still on) walking on round the corner. It swaps places with him, as a player does, rather than walking into him three times and giving up."
	time_limit = 15 SECONDS
	layout = list(
		"#######",
		"#####G#",
		"#####.#",
		"#B...P#",
		"#######")
	var/mob/living/carbon/human/who

/datum/bot_scenario/blockers/prisoner_in_hall/issue_goal()
	return

/datum/bot_scenario/blockers/prisoner_in_hall/post_spawn()
	..()
	who = second_bot(first_marker("P"), "Gym Prisoner")
	who.handcuffed = new /obj/item/restraints/handcuffs(who)
	who.update_handcuffed()
	who.bot_brain.attacker = bot //the officer that took him in: the swap was left off for "the one it's fighting" (make_way_through())
	bot.a_intent = INTENT_HARM

/datum/bot_scenario/blockers/prisoner_in_hall/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't get past Gym Prisoner"))
		fail_reason = "gave up on a prisoner in cuffs it could have swapped places with"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	if(!brain.pursuing_kind)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/prisoner_in_hall/release_run()
	if(!QDELETED(who))
		qdel(who)
	return ..()

/// An errand of stages whose only stage is a walk to `target` (staged go_to()), for the gym
/datum/bot_goal/gym_staged_walk
	lawful = TRUE
	doing = "on a gym errand"

/datum/bot_goal/gym_staged_walk/New(turf/T)
	. = ..()
	target = T

/datum/bot_goal/gym_staged_walk/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/gym_staged_walk/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	if(get_dist(bot.owner, target) <= 1)
		return GOAL_STEP_SUCCESS
	return step.go_to(bot, target)

/// An errand's walk (a stage's go_to()) given up at somebody stood in the way was walked again the same instant, and given up again, all six
/// of its tries inside a second: the same officer in the cell door (blockers4 run6, Drew Halvorsen). A person waits a moment for the way to
/// clear before trying again.
/datum/bot_scenario/blockers/errand_waits_on_doorman
	name = "blockers: an errand's walk stopped by somebody in a one-wide hall waits for them, not six tries in a second"
	desc = "A hall one tile wide with somebody stood in it who isn't one of the bot crew (nobody to step aside), and the bot on an errand of stages to the far end. They walk off after six seconds. It waits between tries and gets there, rather than using up every try in the first second and dropping the errand."
	time_limit = 25 SECONDS
	max_goal_attempts = 1
	layout = list(
		"###########",
		"#B...P...G#",
		"###########")
	var/mob/living/carbon/human/who

/datum/bot_scenario/blockers/errand_waits_on_doorman/setup()
	who = stand_in(first_marker("P"), "Gym Doorman")
	who.a_intent = INTENT_HARM //not letting anybody by: no swap (living.dm MobBump())
	who.status_flags &= ~CANPUSH //and stood firm: not shoved along the hall ahead of it

/datum/bot_scenario/blockers/errand_waits_on_doorman/make_goal()
	return new /datum/bot_goal/gym_staged_walk(first_marker("G"))

/datum/bot_scenario/blockers/errand_waits_on_doorman/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!QDELETED(who) && world.time - start_time >= 6 SECONDS)
		log_line("the doorman walks off")
		qdel(who)
	if(get_dist(bot, first_marker("G")) <= 1)
		return BOT_GYM_PASS
	if(gave_up())
		fail_reason = "dropped the errand while the doorman was still stood in the hall"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/errand_waits_on_doorman/release_run()
	if(!QDELETED(who))
		qdel(who)
	return ..()

/// A helper shut in itself took a call to let somebody out, by way of a door somebody had left open that its ID doesn't open, and gave it
/// up at that door, shut by then: "I've got Rowan's door" and "can't get past Construction Area Maintenance" 0.7 s apart (Bot Shift
/// blockers5 run3, Uncool Ulrich, shut in Port Engineering).
/datum/bot_scenario/blockers/helper_shut_in_too
	name = "blockers: asked to let somebody out, a helper with no way there by its own doors doesn't take the call"
	desc = "The bot shut in a room, the one who could open its door in a closet off the hall outside, the closet's door stood open but not one the helper's ID opens. The bot calls to be let out. The helper has no way to the door by doors of its own, and doesn't say it's coming: it used to, set off by the open door, and give up at it when it had swung to."
	job = "Cook"
	layout = list(
		"###############",
		"#B........#...#",
		"#.........#...#",
		"#.........#...#",
		"#.........D...#",
		"#.........#...#",
		"#.........#...#",
		"#.........##e##",
		"#.........#.C.#",
		"###############")
	time_limit = 20 SECONDS
	var/mob/living/carbon/human/helper
	var/asked_at = 0

/datum/bot_scenario/blockers/helper_shut_in_too/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)
	A.req_one_access = null
	for(var/turf/T in markers["e"])
		var/obj/machinery/door/airlock/E = new /obj/machinery/door/airlock(T)
		E.req_access = list(ACCESS_CARGO)
		place("e", E)
		INVOKE_ASYNC(E, TYPE_PROC_REF(/obj/machinery/door, open))

/datum/bot_scenario/blockers/helper_shut_in_too/post_spawn()
	helper = second_bot(first_marker("C"), "Hel Per")
	var/obj/item/card/id/card = new(helper)
	card.access = list(ACCESS_CAPTAIN)
	helper.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/blockers/helper_shut_in_too/issue_goal()
	return

/datum/bot_scenario/blockers/helper_shut_in_too/check()
	if(bot_lost() || QDELETED(helper))
		return BOT_GYM_FAIL
	if(istype(helper.bot_brain.current_goal, /datum/bot_goal/answer_call))
		fail_reason = "took the call with no way to the door by doors its own ID opens"
		return BOT_GYM_FAIL
	if(!asked_at && world.time > start_time + 2 SECONDS)
		asked_at = world.time
		if(!brain.is_shut_in(TRUE))
			fail_reason = "SETUP: the bot isn't shut in"
			return BOT_GYM_FAIL
		var/obj/machinery/door/airlock/E = first_placed("e")
		if(E.density)
			fail_reason = "SETUP: the closet's door isn't stood open"
			return BOT_GYM_FAIL
		var/list/doors = brain.doors_shutting_me_in()
		if(!length(doors))
			fail_reason = "SETUP: found no door to ask at"
			return BOT_GYM_FAIL
		brain.gym_scripted = FALSE //call_for() keeps a scripted bot quiet
		brain.call_for(/datum/bot_request_kind/let_out, "Can somebody let me out? Door won't open for me.", doors)
		brain.gym_scripted = TRUE
	if(asked_at && world.time > asked_at + 6 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/helper_shut_in_too/release_run()
	if(!QDELETED(helper))
		qdel(helper)
	return ..()

// ---------------------------------------------------------------------------------------------
// A brick through a cracked window
// ---------------------------------------------------------------------------------------------

/// Bot Shift blockers4 run6: "The reinforced window taking damage after deletion". A thrown brick's hit (obj/hitby()) broke a cracked
/// window, then the brick's own throw_impact() hit the same window again for ten times its throwforce. Here a brick is thrown through a
/// window one hit from breaking: the window breaks, and the brick doesn't wear for a second hit on nothing.
/datum/bot_scenario/blockers/brick_through_window
	name = "blockers: a brick thrown through a cracked window breaks it once"
	desc = "A reinforced window one hit from breaking and a brick thrown at it. The window breaks, and the brick doesn't hit it again after."
	time_limit = 5 SECONDS
	layout = list(
		"#######",
		"#B..K.#",
		"#######")
	var/obj/structure/window/reinforced/fulltile/pane
	var/obj/item/brick/brick
	var/thrown_at = 0

/datum/bot_scenario/blockers/brick_through_window/setup()
	pane = new(first_marker("K"))
	pane.obj_integrity = 1

/datum/bot_scenario/blockers/brick_through_window/make_goal()
	return null

/datum/bot_scenario/blockers/brick_through_window/post_spawn()
	..()
	brick = new(get_step(bot, EAST))
	brick.durability = 5
	thrown_at = world.time
	brick.throw_at(get_step(first_marker("K"), EAST), 4, 2, bot)

/datum/bot_scenario/blockers/brick_through_window/check()
	if(QDELETED(brick))
		return BOT_GYM_PENDING
	if(brick.durability < 5)
		fail_reason = "the brick hit the window again after its throw broke it (durability [brick.durability])"
		return BOT_GYM_FAIL
	if(QDELETED(pane) && !brick.throwing && world.time > thrown_at + 1 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/brick_through_window/on_timeout()
	fail_reason = QDELETED(pane) ? "brick still flying" : "the window never broke"
	return BOT_GYM_FAIL

/datum/bot_scenario/blockers/brick_through_window/release_run()
	if(!QDELETED(brick))
		qdel(brick)
	if(!QDELETED(pane))
		qdel(pane)
	return ..()

// ---------------------------------------------------------------------------------------------
// An ore box a long drive away
// ---------------------------------------------------------------------------------------------

/// Bot Shift blockers6 run12, Cam Oyelaran: a new Ripley sent for an ore box across the station counted each half-second look of the drive
/// against the fetch's forty, gave up twenty seconds under way, and set off again, twice, driven to and fro through the halls while walkers
/// gave up on getting past it. Here the box is a slow drive away: the Ripley at a step every two seconds, twelve tiles. Letters: Y the
/// Ripley (its own box taken out), q the ore box.
/datum/bot_scenario/blockers/mech_box_far
	name = "blockers: a Ripley sent for an ore box a long drive away gets there, not given up on under way"
	desc = "A miner beside a slow Ripley with no ore box in its hold, and one twelve tiles off. The drive takes longer than the fetch's forty looks; it isn't given up on for that, and the box is clamped into the hold."
	job = "Shaft Miner"
	max_goal_attempts = 1
	time_limit = 60 SECONDS
	layout = list(
		"##################",
		"#BY............q.#",
		"#................#",
		"##################")
	var/obj/mecha/working/ripley/R
	var/obj/structure/ore_box/box

/datum/bot_scenario/blockers/mech_box_far/setup()
	R = new /obj/mecha/working/ripley/mining_roundstart(first_marker("Y"))
	var/obj/structure/ore_box/own = bot_mech_ore_box(R)
	R.cargo -= own
	qdel(own)
	R.step_in = 20
	R.fast_pressure_step_in = 20
	R.slow_pressure_step_in = 20
	box = new(first_marker("q"))

/datum/bot_scenario/blockers/mech_box_far/make_goal()
	return new /datum/bot_goal/mech_get_box(R, box)

/datum/bot_scenario/blockers/mech_box_far/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(box in R.cargo)
		return BOT_GYM_PASS
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/mech_get_box"))
			fail_reason = "gave up on the box with the Ripley [get_dist(R, box)] tiles from it"
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/mech_box_far/release_run()
	if(R)
		qdel(R)
	if(!QDELETED(box))
		qdel(box)
	. = ..()

// ---------------------------------------------------------------------------------------------
// Out of a room with no air, with the toolbox across it
// ---------------------------------------------------------------------------------------------

/// Bot Shift blockers6 run12, Parker Osei: a doctor shut in the Gateway's room with no air in it went for the emergency toolbox four tiles
/// off to break out, and the fetch was turned down as "somewhere I can't breathe", the room it was stood in: getting to air given up every
/// two seconds. Here a room with no air and no door, the toolbox at its far end, and a window and grille onto a room with air.
/datum/bot_scenario/blockers/breach_from_airless
	name = "blockers: shut in with no air and a toolbox across the room, it fetches the toolbox through the bad air and breaks out"
	desc = "No air in the room and no door, a window and grille onto a room with air, and the emergency toolbox at the room's far end. It fetches the toolbox through the bad air it's already in, and breaks out to air."
	time_limit = 40 SECONDS
	layout = list(
		"##########",
		"#Bvvv#...#",
		"#vvvvW...#",
		"#vvvv#...#",
		"##########")
	var/obj/item/storage/toolbox/emergency/box

/datum/bot_scenario/blockers/breach_from_airless/setup()
	var/turf/start = first_marker("B")
	var/turf/far
	for(var/turf/T in markers["v"])
		if(!far || get_dist(T, start) > get_dist(far, start) || (get_dist(T, start) == get_dist(far, start) && T.x < far.x))
			far = T
	box = new(far)

/datum/bot_scenario/blockers/breach_from_airless/make_goal()
	return new /datum/bot_goal/seek_air

/datum/bot_scenario/blockers/breach_from_airless/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "not suited up - not doing /datum/bot_goal/fetch_breach_weapon"))
			fail_reason = "turned the toolbox down for the bad air it was stood in already"
			return BOT_GYM_FAIL
	var/turf/open/here = get_turf(bot)
	if(istype(here) && here.x > first_marker("W").x && brain.turf_air_is_breathable(here))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/breach_from_airless/release_run()
	if(!QDELETED(box))
		qdel(box)
	. = ..()

/// Bot Shift gait1209 run1, Corey Ishikawa: cut off in a hallway with a trace of plasma in it, a doctor went for the nearest air every time,
/// past the cut, and gave up 127 trips in two minutes. Here a room with plasma in the air, good air through a window close by, and more
/// at the end of its own pocket through an airlock. Letters: p plasma in the air, k good air it can get to, q good air past the window.
/datum/bot_scenario/blockers/air_it_can_get_to
	name = "blockers: plasma in the air, the nearest air past a window, it goes for the air it can get to"
	desc = "Plasma in the room's air, good air through a window a step away and more through an airlock at the far end. It gives up on the window's side once at most and walks through the airlock to the air."
	time_limit = 45 SECONDS
	layout = list(
		"#######################",
		"#kkkkkkkkk#ppppppp#qqq#",
		"#kkkkkkkkkDppppppBWqqq#",
		"#kkkkkkkkk#ppppppp#qqq#",
		"#######################")

/datum/bot_scenario/blockers/air_it_can_get_to/setup()
	for(var/turf/open/T as anything in markers["p"] + markers["B"])
		T.air.assert_gas(/datum/gas/plasma)
		T.air.moles[/datum/gas/plasma] = 0.08 //0.08 kPa, over the 0.05 lungs take, and under it once the airlock lets it into the room beyond
		T.air_update_turf()

/datum/bot_scenario/blockers/air_it_can_get_to/make_goal()
	return new /datum/bot_goal/seek_air

/datum/bot_scenario/blockers/air_it_can_get_to/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/give_ups = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/seek_air"))
			give_ups++
	if(give_ups > 1)
		fail_reason = "gave up on air [give_ups] times"
		return BOT_GYM_FAIL
	var/turf/open/here = get_turf(bot)
	if(istype(here) && here.x < first_marker("D").x && brain.turf_air_is_breathable(here))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// An injector for somebody there's no way to
// ---------------------------------------------------------------------------------------------

/// Bot Shift blockers6 run12, Remy Thackeray: a Geneticist taking a Glowy injector to the HoP, in his office where its card doesn't go,
/// asked for the way to him every second of the shift's clock, sixteen in a row, until he came out. Here the one it's for is behind a
/// window with no door. Letters: j the injector, R who it's for.
/datum/bot_scenario/blockers/injector_no_way
	name = "blockers: an injector for somebody there's no way to just now is waited on, not a route asked for every second"
	desc = "A Geneticist with an injector for somebody behind a window, in a room with no door. It looks for a way every few seconds while it waits for them, not every second."
	job = "Geneticist"
	max_goal_attempts = 1
	time_limit = 20 SECONDS
	layout = list(
		"##########",
		"#B.j..#..#",
		"#.....w.R#",
		"#.....#..#",
		"##########")
	var/mob/living/carbon/human/recipient
	var/obj/item/dnainjector/activator/injector
	var/first_ask = 0

/datum/bot_scenario/blockers/injector_no_way/setup()
	injector = new(first_marker("j"))

/datum/bot_scenario/blockers/injector_no_way/post_spawn()
	recipient = stand_in(first_marker("R"), "Gym Recipient")
	..()

/datum/bot_scenario/blockers/injector_no_way/make_goal()
	return new /datum/bot_goal/power_injector(recipient, injector)

/datum/bot_scenario/blockers/injector_no_way/proc/asks()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "pursue(Gym Recipient"))
			.++

/datum/bot_scenario/blockers/injector_no_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!first_ask)
		if(asks())
			first_ask = world.time
		return BOT_GYM_PENDING
	if(asks() > 6)
		fail_reason = "asked for the way to them [asks()] times in [round((world.time - first_ask) / 10)] seconds"
		return BOT_GYM_FAIL
	if(world.time > first_ask + 12 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/injector_no_way/release_run()
	if(!QDELETED(recipient))
		qdel(recipient)
	if(!QDELETED(injector))
		qdel(injector)
	. = ..()

// ---------------------------------------------------------------------------------------------
// A fetch with no way to the nearest one (goals/acquire_item_type.dm on_give_up())
// ---------------------------------------------------------------------------------------------

/// z a pair of zipties walled in two steps off, f a pair across the room. Not an everyday errand (lawful), so the room's "no way in" memory
/// doesn't skip the walled pair; Harper Nwosu's emergency firesuits were in maintenance, which that memory leaves out.
/datum/bot_scenario/blockers/fetch_walled_nearest
	name = "blockers: fetching, with no way to the nearest one, it goes for the next instead of trying the walled one again"
	desc = "Harper Nwosu went for one emergency firesuit in maintenance, found no way there, and picked the same one again on the next try, four times, then the next one four times and the one after three (blockers6 run11): only the fourth failure in a row let one be."
	time_limit = 30 SECONDS
	max_goal_attempts = 7
	layout = list(
		"###########",
		"#..#z#....#",
		"#B.###...f#",
		"#.........#",
		"###########")
	var/obj/item/restraints/handcuffs/cable/zipties/walled
	var/obj/item/restraints/handcuffs/cable/zipties/far

/datum/bot_scenario/blockers/fetch_walled_nearest/setup()
	walled = place("z", new /obj/item/restraints/handcuffs/cable/zipties(first_marker("z")))
	far = place("f", new /obj/item/restraints/handcuffs/cable/zipties(first_marker("f")))

/datum/bot_scenario/blockers/fetch_walled_nearest/make_goal()
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = /obj/item/restraints/handcuffs/cable/zipties
	return get

/datum/bot_scenario/blockers/fetch_walled_nearest/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/at = bot_coord(first_marker("z"))
	var/tries = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/acquire_item_type") && findtext(line, at))
			tries++
	if(tries >= 2)
		fail_reason = "gave the walled-in pair up [tries] times"
		return BOT_GYM_FAIL
	return (far in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// MetaStation's first-aid case in Medbay Storage (case_windoor_between(), bot_movement.dm)
// ---------------------------------------------------------------------------------------------

/// q, Q, u: the case, three glass tables from the top. Windows round the outside, a windoor for Medbay on the middle one's open side,
/// brute kits on the bottom one and burn kits on the middle one, as on the map. y: a brute kit lying across the room.
/// Bot Shift night3: 119 walks for these kits over the six MetaStation shifts, every one "no path".
/datum/bot_scenario/blockers/first_aid_case
	name = "blockers: a doctor after a brute kit in MetaStation's first-aid case opens its windoor, takes one and shuts it"
	desc = "The kits on the bottom table are only reached across its corner from in front of the windoor, with the windoor open. The reach check counted the floor beside the case, the walk found nowhere to stand, and doctors set off for them every few minutes all shift."
	job = "Medical Doctor"
	time_limit = 40 SECONDS
	layout = list(
		"#######",
		"#q....#",
		"#Q..B.#",
		"#u....#",
		"##....#",
		"#######")
	var/obj/item/storage/firstaid/brute/kit
	var/obj/machinery/door/window/case_door

/datum/bot_scenario/blockers/first_aid_case/setup()
	var/turf/top = first_marker("q")
	var/turf/middle = first_marker("Q")
	var/turf/bottom = first_marker("u")
	for(var/turf/T in list(top, middle, bottom))
		place("q", new /obj/structure/table/glass(T))
	for(var/d in list(NORTH, EAST, WEST))
		place("q", new /obj/structure/window/reinforced(top, d))
	for(var/d in list(SOUTH, EAST))
		place("q", new /obj/structure/window/reinforced(bottom, d))
	case_door = place("Q", new /obj/machinery/door/window/eastleft(middle, EAST))
	case_door.req_access = list(ACCESS_MEDICAL)
	kit = place("u", new /obj/item/storage/firstaid/brute(bottom))
	place("Q", new /obj/item/storage/firstaid/fire(middle))

/datum/bot_scenario/blockers/first_aid_case/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))

/datum/bot_scenario/blockers/first_aid_case/make_goal()
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = /obj/item/storage/firstaid/brute
	get.lawful = TRUE
	return get

/datum/bot_scenario/blockers/first_aid_case/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("no path to"))
		fail_reason = "found no way to the case"
		return BOT_GYM_FAIL
	if(!(kit in bot.GetAllContents()))
		return BOT_GYM_PENDING
	if(!case_door.density)
		return BOT_GYM_PENDING //shut again after
	return BOT_GYM_PASS

/datum/bot_scenario/blockers/first_aid_case/no_access
	name = "blockers: a bot whose ID doesn't open MetaStation's first-aid case goes for the kit across the room, not the one in the case"
	desc = "No Medbay access: the kits in the case are none of its business. It used to set off for them, find no way, and only then try the next."
	job = "Assistant"
	layout = list(
		"############",
		"#q.........#",
		"#Q.B.......#",
		"#u........y#",
		"##.........#",
		"############")
	var/obj/item/storage/firstaid/brute/far

/datum/bot_scenario/blockers/first_aid_case/no_access/setup()
	..()
	far = place("y", new /obj/item/storage/firstaid/brute(first_marker("y")))

/datum/bot_scenario/blockers/first_aid_case/no_access/post_spawn()
	give_job_id(list())

/datum/bot_scenario/blockers/first_aid_case/no_access/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("no path to"))
		fail_reason = "set off for the kit in the case"
		return BOT_GYM_FAIL
	if(kit in bot.GetAllContents())
		fail_reason = "took the kit out of the case without the access"
		return BOT_GYM_FAIL
	return (far in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// An everyday fetch's nearest sources out of its way (goals/acquire_item_type.dm nearest_lawful_source())
// ---------------------------------------------------------------------------------------------

/// z six full stacks of metal on one walled-in tile two steps off; Y a stack across the room. An everyday errand (lawful): six tries.
/datum/bot_scenario/blockers/fetch_lawful_one_tile
	name = "blockers: an errand's six nearest stacks all on one walled-in tile, it searches that tile once and goes for the next"
	desc = "Bot Shift night28 crew 80: the Quartermaster's sheet fetch for Cargo's autolathe tried its 16 nearest stacks of metal; six lay on Robotics' one table and three on one tile of the SMES room, the same search each time, and the Auxiliary Tool Storage's stack, 17th, was never tried."
	time_limit = 30 SECONDS
	layout = list(
		"###########",
		"#..#z#....#",
		"#B.###...Y#",
		"#.........#",
		"###########")
	var/obj/item/stack/sheet/metal/far

/datum/bot_scenario/blockers/fetch_lawful_one_tile/setup()
	for(var/i in 1 to 6)
		place("z", new /obj/item/stack/sheet/metal/fifty(first_marker("z")))
	far = place("Y", new /obj/item/stack/sheet/metal(first_marker("Y"), 5))

/datum/bot_scenario/blockers/fetch_lawful_one_tile/make_goal()
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = /obj/item/stack/sheet/metal
	get.lawful = TRUE
	return get

/datum/bot_scenario/blockers/fetch_lawful_one_tile/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("knows of no /obj/item/stack/sheet/metal to get, lawfully"))
		fail_reason = "gave the fetch up with a stack across the room"
		return BOT_GYM_FAIL
	return (far in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// z a stack of metal in a closet of a room, seven of them, each behind Q, an airlock for Cargo (gym bots never have it), all the
/// closets one room (an area); Y a stack on the open floor, further off than all seven.
/datum/bot_scenario/blockers/fetch_lawful_foreign_rooms
	name = "blockers: an errand's seven nearest stacks in a room whose doors it can't open, it goes for the one on the open floor"
	desc = "Bot Shift night28 crew 80: the nearest stacks of metal to Cargo's autolathe lay in the AI satellite, Engineering, the bar and Xenobiology, behind doors the Quartermaster has no access to, and its tries ran out on them before the Auxiliary Tool Storage's. Seven stacks behind Cargo's doors, nearer than the one it may walk to."
	time_limit = 30 SECONDS
	layout = list(
		"#################",
		"#z#z#z#z#z#z#z###",
		"#Q#Q#Q#Q#Q#Q#Q###",
		"#B..............#",
		"#..............Y#",
		"#################")
	var/obj/item/stack/sheet/metal/far

/datum/bot_scenario/blockers/fetch_lawful_foreign_rooms/setup()
	make_room(list("z", "Q"))
	for(var/turf/T as anything in markers["Q"])
		var/obj/machinery/door/airlock/door = place("Q", new /obj/machinery/door/airlock(T))
		door.req_access = list(ACCESS_CARGO)
	for(var/turf/T as anything in markers["z"])
		place("z", new /obj/item/stack/sheet/metal(T, 5))
	far = place("Y", new /obj/item/stack/sheet/metal(first_marker("Y"), 5))

/datum/bot_scenario/blockers/fetch_lawful_foreign_rooms/post_spawn()
	..()
	for(var/obj/item/stack/sheet/metal/M in placed["z"])
		brain.note_seen(M) //known of, out of sight behind those doors, as the Quartermaster knew of its 18

/datum/bot_scenario/blockers/fetch_lawful_foreign_rooms/make_goal()
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = /obj/item/stack/sheet/metal
	get.lawful = TRUE
	return get

/datum/bot_scenario/blockers/fetch_lawful_foreign_rooms/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("knows of no /obj/item/stack/sheet/metal to get, lawfully"))
		fail_reason = "gave the fetch up with a stack on the open floor"
		return BOT_GYM_FAIL
	return (far in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Shut in a cell, a mark outside (bot_pathing_permissive.dm bot_can_break_through())
// ---------------------------------------------------------------------------------------------

/// O a Brig cell door facing east, its ID can't open it; V the mark outside. A seclite in hand: the route search counts it as a way to
/// break the door, the door itself wants a stronger weapon.
/datum/bot_scenario/blockers/cell_door_given_up
	name = "blockers: a killer shut in a cell with a seclite gives the cell door up once, not again and again"
	desc = "Vic Sorrento, a traitor shut in Brig Cell 2 with a seclite, went for an officer outside: the route search planned through the cell door (a seclite breaks it, by its reckoning), the door wanted a stronger weapon, and it gave up at the door 74 times in a minute (blockers7 run3). The door given up on is kept clear of by the search after, as an airlock is."
	time_limit = 30 SECONDS
	kit_hands = list(/obj/item/flashlight/seclite)
	layout = list(
		"################",
		"#....#.........#",
		"#B...O....V....#",
		"#....#.........#",
		"################")
	var/mob/living/carbon/human/mark

/datum/bot_scenario/blockers/cell_door_given_up/setup()
	place("O", new /obj/machinery/door/window/brigdoor/security/cell/eastleft(first_marker("O")))

/datum/bot_scenario/blockers/cell_door_given_up/post_spawn()
	brain.skill = 1
	mark = stand_in(first_marker("V"), "Mark Target")
	..()

/datum/bot_scenario/blockers/cell_door_given_up/make_goal()
	return new /datum/bot_goal/traitor_kill/robust/strike_only(null, mark)

/datum/bot_scenario/blockers/cell_door_given_up/proc/door_give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up - can't get past"))
			.++

/datum/bot_scenario/blockers/cell_door_given_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(door_give_ups() > 2)
		fail_reason = "gave up at the cell door [door_give_ups()] times"
		return BOT_GYM_FAIL
	if(placed_destroyed("O"))
		fail_reason = "broke the cell door down"
		return BOT_GYM_FAIL
	if(world.time - start_time > 15 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/cell_door_given_up/release_run()
	if(!QDELETED(mark))
		qdel(mark)
	return ..()

// ---------------------------------------------------------------------------------------------
// Back from space for the backpack (goals/space_ruins.dm take_back_bag(), bot_brain.dm)
// ---------------------------------------------------------------------------------------------

/// blockers7 run11, Rowan Kessler: back aboard with the jetpack on, sent walking to the backpack left in EVA by the exploring duty's look,
/// which came round now and then. The walk ended at the bag with nothing done there, and a stroll or an errand took it off again: back
/// and forth for four minutes. Here it's asked once.
/datum/bot_scenario/blockers/bag_asked_once
	name = "blockers: back aboard and sent once for the backpack it left, it gets there and puts it back on"
	desc = "Back from a trip out, a jetpack on its back and its backpack down the room. The exploring duty's look sends it over once. It walks over, takes the jetpack off and puts the backpack on, without being asked again."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	layout = list(
		"############",
		"#B........K#",
		"############")
	var/obj/item/storage/backpack/bag

/datum/bot_scenario/blockers/bag_asked_once/post_spawn()
	var/obj/item/old = bot.back
	if(old)
		bot.dropItemToGround(old)
		qdel(old)
	bag = new /obj/item/storage/backpack/industrial(first_marker("K"))
	bot.equip_to_slot_or_del(new /obj/item/tank/jetpack/oxygen(bot), ITEM_SLOT_BACK)
	brain.stashed_bag = WEAKREF(bag)
	brain.back_from_space = TRUE
	brain.take_back_bag()

/datum/bot_scenario/blockers/bag_asked_once/make_goal()
	return null

/datum/bot_scenario/blockers/bag_asked_once/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return bot.back == bag ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/blockers/bag_asked_once/on_timeout()
	fail_reason = "the backpack's still where it was left ([get_dist(bot, bag)] tiles off), [bot.back ? bot.back : "nothing"] on its back"
	return BOT_GYM_FAIL

/// The same, sat at a desk when the look comes round: no walk from the chair, and the bag's gone for once it's up.
/datum/bot_scenario/blockers/bag_asked_once/sat_down
	name = "blockers: sat at a desk when sent for the backpack it left, it starts no walk from the chair and goes once it's up"
	desc = "As above, sat in a chair when asked. A walk set from the chair goes nowhere, and Rowan Kessler sat at the Delivery Office desk with one set for 156 s of the shift. It's gone for once it stands up."
	var/obj/structure/chair/seat
	var/walked_sat = FALSE

/datum/bot_scenario/blockers/bag_asked_once/sat_down/post_spawn()
	seat = new(get_turf(bot))
	seat.buckle_mob(bot, check_loc = FALSE)
	..()
	addtimer(CALLBACK(seat, TYPE_PROC_REF(/atom/movable, unbuckle_mob), bot), 3 SECONDS)

/datum/bot_scenario/blockers/bag_asked_once/sat_down/check()
	if(bot.buckled && brain.pursuing_kind)
		walked_sat = TRUE
	if(walked_sat)
		fail_reason = "set a [brain.pursuing_kind] walk sat in the chair"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/blockers/bag_asked_once/sat_down/release_run()
	if(!QDELETED(seat))
		qdel(seat)
	return ..()

// ---------------------------------------------------------------------------------------------
// What a stroll picks up (bot_items.dm is_useful_item(), stroll_pickup())
// ---------------------------------------------------------------------------------------------

/// blockers7 run3, Morgan Vance: an assistant with a crowbar and the toolbelt it had just broken into Engineering for came across a squashed
/// mouse (a "food" item named "mouse"), set the toolbelt down to take it, went back for the belt, set the mouse down for it, and round again
/// eleven times in a minute. A stroll leaves rubbish where it is, and never sets down what it carries for what it comes across.
/datum/bot_scenario/blockers/stroll_keeps_load
	name = "blockers: hands full and nowhere to put either, a stroll's pick-up leaves the wrench and keeps the toolbelt"
	desc = "An extinguisher in one hand, a toolbelt in the other, no bag and its belt slot taken. Off on a stroll to a wrench it saw: it leaves the wrench there and keeps both, rather than set the belt down for it."
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B...K#",
		"#######")
	var/obj/item/storage/belt/utility/toolbelt
	var/obj/item/extinguisher/ext
	var/obj/item/wrench/wrench
	var/set_down_seen = FALSE

/datum/bot_scenario/blockers/stroll_keeps_load/post_spawn()
	var/obj/item/old = bot.back
	if(old)
		bot.dropItemToGround(old)
		qdel(old)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_BELT)
	ext = new(get_turf(bot))
	toolbelt = new(get_turf(bot))
	bot.put_in_active_hand(ext)
	bot.put_in_inactive_hand(toolbelt)
	wrench = new(first_marker("K"))
	brain.pursue(wrench, "item")

/datum/bot_scenario/blockers/stroll_keeps_load/make_goal()
	return null

/datum/bot_scenario/blockers/stroll_keeps_load/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(toolbelt) || QDELETED(ext))
		fail_reason = "the toolbelt or the extinguisher was deleted"
		return BOT_GYM_FAIL
	if(isturf(toolbelt.loc) || isturf(ext.loc))
		set_down_seen = TRUE
	if(set_down_seen)
		fail_reason = "set [isturf(toolbelt.loc) ? toolbelt : ext] down for the wrench"
		return BOT_GYM_FAIL
	if(world.time - start_time < 8 SECONDS)
		return BOT_GYM_PENDING
	if(brain.find_item_goal() == wrench)
		fail_reason = "would go for the wrench again on its next stroll"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blockers/stroll_keeps_load/release_run()
	for(var/obj/item/I in list(toolbelt, ext, wrench))
		if(!QDELETED(I))
			qdel(I)
	return ..()

/// A squashed mouse two tiles off, its hands empty: not something a stroll goes for.
/datum/bot_scenario/blockers/stroll_skips_rubbish
	name = "blockers: a squashed mouse on the floor is not something a stroll picks up"
	desc = "A splatted mouse leaves a food item named \"mouse\" behind. An assistant with empty hands looks round for something worth picking up: not that."
	time_limit = 10 SECONDS
	layout = list(
		"#######",
		"#B..K.#",
		"#######")
	var/obj/item/reagent_containers/food/snacks/deadmouse/mouse

/datum/bot_scenario/blockers/stroll_skips_rubbish/post_spawn()
	mouse = new(first_marker("K"))
	mouse.name = "mouse"

/datum/bot_scenario/blockers/stroll_skips_rubbish/make_goal()
	return null

/datum/bot_scenario/blockers/stroll_skips_rubbish/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.find_item_goal() == mouse)
		fail_reason = "a stroll would go for the squashed mouse"
		return BOT_GYM_FAIL
	return world.time - start_time > 3 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/blockers/stroll_skips_rubbish/release_run()
	if(!QDELETED(mouse))
		qdel(mouse)
	return ..()

// ---------------------------------------------------------------------------------------------
// A MULE deleted between its steps (mob/living/simple_animal/bot/mulebot.dm process_bot())
// ---------------------------------------------------------------------------------------------

/// Twice a full gym, as arenas were cleared: handle_automated_action() spawns a MULE's next steps two ticks apart, and one deleted in
/// between went on in process_bot() with its wires gone ("Cannot execute null.is cut()" in update_icon()). Deleted here right after
/// its first step, with the rest still to come. Counts every runtime on the server: run it on its own filter.
/datum/bot_scenario/blockers/mule_deleted_mid_steps
	name = "blockers: a MULE deleted between its steps raises no runtime"
	desc = "A MULE on its way down the room takes its first step of the tick and is deleted before the next two. Nothing runs on the deleted MULE."
	time_limit = 8 SECONDS
	layout = list(
		"##########",
		"#B.M....G#",
		"##########")
	var/mob/living/simple_animal/bot/mulebot/mule
	var/runtimes_before = 0
	var/deleted = FALSE

/datum/bot_scenario/blockers/mule_deleted_mid_steps/setup()
	mule = new(first_marker("M"))
	mule.auto_return = FALSE
	mule.home_destination = null
	mule.on = TRUE
	mule.mode = BOT_IDLE
	mule.target = first_marker("G")
	mule.destination = "the far end"
	mule.calc_path()

/datum/bot_scenario/blockers/mule_deleted_mid_steps/make_goal()
	return null

/datum/bot_scenario/blockers/mule_deleted_mid_steps/check()
	if(!deleted)
		deleted = TRUE
		runtimes_before = GLOB.total_runtimes
		mule.mode = BOT_DELIVER
		INVOKE_ASYNC(mule, TYPE_PROC_REF(/mob/living/simple_animal, handle_automated_action))
		qdel(mule)
		return BOT_GYM_PENDING
	if(world.time - start_time < 4 SECONDS)
		return BOT_GYM_PENDING
	if(GLOB.total_runtimes > runtimes_before)
		fail_reason = "[GLOB.total_runtimes - runtimes_before] runtime(s) on the server after the MULE was deleted"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blockers/mule_deleted_mid_steps/release_run()
	if(!QDELETED(mule))
		qdel(mule)
	mule = null
	return ..()

// ---------------------------------------------------------------------------------------------
// No way to the bay (goals/tend_hydroponics.dm tend_tray on_give_up())
// ---------------------------------------------------------------------------------------------

/// blockers8 run4, Terry Mwangi: shut in Science's security post after fetching a screwdriver from it, a botanist went for one tray after
/// another, each given up with no way there and rested on its own: 43 give-ups in eight minutes. Three others did the same with no ID or
/// just out of the Brig (41, 23, 12). Walled off from four thirsty trays here, it gives up once and leaves the round be.
/datum/bot_scenario/botany/no_way_to_bay
	name = "blockers: a botanist with no way to the trays gives up once and leaves the round, not one tray after another"
	desc = "A botanist walled into a corner of the bay with a bucket of water, four thirsty trays out of its reach. It finds no way to the first and leaves the trays be for a while, rather than going for each of the others in turn."
	time_limit = 25 SECONDS
	max_goal_attempts = 6
	layout = list(
		"##########",
		"#B#.H.H..#",
		"#.#.H.H..#",
		"##########")

/datum/bot_scenario/botany/no_way_to_bay/post_spawn()
	..()
	for(var/obj/machinery/hydroponics/H in placed["H"])
		plant(H, /obj/item/seeds/wheat, water = 5)
	var/obj/item/reagent_containers/glass/bucket/B = new(get_turf(bot))
	B.reagents.add_reagent(/datum/reagent/water, 70)
	bot.put_in_hands(B)

/datum/bot_scenario/botany/no_way_to_bay/proc/tray_give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/tend_tray"))
			.++

/datum/bot_scenario/botany/no_way_to_bay/botany_check()
	if(tray_give_ups() > 1)
		fail_reason = "gave up on [tray_give_ups()] trays it had no way to, one after another"
		return BOT_GYM_FAIL
	if(world.time - start_time < 15 SECONDS)
		return BOT_GYM_PENDING
	// None at all is better still: shut in (its corner is a few tiles), the round looks for a way first and leaves the trays be
	// (goals/tend_hydroponics.dm try_botany_round(), fin1205b run2).
	if(!tray_give_ups() && !brain.is_shut_in())
		fail_reason = "never went for a tray, and not shut in (nothing tested)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A generated station's bay (the map generator's crew 120 n17 build, 2026-12-05) had one tray boxed in by the others, nowhere beside it to
/// stand. Its botanist found no way to it and left the whole bay for two minutes, every time it came up. Here a thirsty tray boxed in by
/// eight others is nearest, and another thirsty one stands open across the room: the boxed one is given up, and the open one is watered.
/datum/bot_scenario/botany/boxed_tray
	name = "blockers: a botanist gives up on a tray boxed in by others and waters the next one, not leaving the whole bay"
	desc = "Two thirsty wheat trays: the nearer one boxed in by eight empty trays, the other open. With a bucket of water in hand, the botanist finds no way to the boxed one, rests it, and goes on to water the open one."
	time_limit = 40 SECONDS
	max_goal_attempts = 6
	// (a room of a hundred open tiles: under 60 the botanist counts as shut in, and a shut-in round leaves trays it can't walk to alone)
	layout = list(
		"####################",
		"#B.................#",
		"#..HHH.............#",
		"#..HXH.......O.....#",
		"#..HHH.............#",
		"#..................#",
		"#..................#",
		"####################")

/datum/bot_scenario/botany/boxed_tray/build_tile(turf/T, char)
	if(char == "X" || char == "O")
		place(char, new /obj/machinery/hydroponics(T))
		return
	return ..()

/datum/bot_scenario/botany/boxed_tray/post_spawn()
	..()
	plant(first_placed("X"), /obj/item/seeds/wheat, water = 3)
	plant(first_placed("O"), /obj/item/seeds/wheat, water = 5)
	var/obj/item/reagent_containers/glass/bucket/B = new(get_turf(bot))
	B.reagents.add_reagent(/datum/reagent/water, 70)
	bot.put_in_hands(B)

/datum/bot_scenario/botany/boxed_tray/botany_check()
	var/gave_up = FALSE
	for(var/line in transcript)
		if(findtext(line, "no way to the bay"))
			fail_reason = "left the whole bay for a tray boxed in by others"
			return BOT_GYM_FAIL
		if(findtext(line, "giving up on /datum/bot_goal/tend_tray"))
			gave_up = TRUE
	var/obj/machinery/hydroponics/O = first_placed("O")
	if(O.waterlevel >= 20)
		if(!gave_up)
			fail_reason = "watered the open tray without going for the boxed one first (nothing tested)"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift night2 (MetaStation): the box of beakers in Medbay Storage stands on a table with windows on three sides and another table on the
/// fourth. No way to it, and chemists set off for it every couple of minutes, 30 times in five shifts.
/datum/bot_scenario/item_behind_glass
	name = "fetch: a thing it found no way to is left longer each time it's tried again"
	desc = "A beaker it can see behind glass, with no way to it. The fetch gives up and leaves it 2 minutes. Tried again straight after, it gives up again and leaves it longer."
	job = "Assistant"
	time_limit = 15 SECONDS
	// More than 60 tiles to walk about. In a smaller room it's shut in (is_shut_in(), bot_doors.dm) and knows there's no way to the beaker
	// without setting off.
	layout = list(
		"################",
		"#B.............#",
		"#..............#",
		"#..www.........#",
		"#..wbw.........#",
		"#..www.........#",
		"#..............#",
		"################")
	var/obj/item/reagent_containers/glass/beaker/beaker
	var/first_rest = 0

/datum/bot_scenario/item_behind_glass/setup()
	beaker = new(first_marker("b"))

/datum/bot_scenario/item_behind_glass/make_goal()
	var/datum/bot_goal/acquire_item_type/G = new
	G.item_type = /obj/item/reagent_containers/glass/beaker
	return G

/datum/bot_scenario/item_behind_glass/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/key = "[/datum/bot_goal/acquire_item_type] [REF(beaker)]"
	var/rest = LAZYACCESS(brain.give_up_rests, key) - world.time
	if(rest <= 0)
		return BOT_GYM_PENDING
	if(!first_rest)
		first_rest = rest
		LAZYSET(brain.give_up_rests, key, 0)
		brain.region_floods = null //the search that found no way is as old as the rest, which is up
		log_line("left [round(rest / 10)] s; the beaker looked for again straight away")
		var/datum/bot_goal/acquire_item_type/G = new
		G.item_type = /obj/item/reagent_containers/glass/beaker
		brain.assign_goal(G)
		return BOT_GYM_PENDING
	if(rest <= first_rest)
		fail_reason = "left it [round(rest / 10)] s the second time, no longer than the first ([round(first_rest / 10)] s)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/item_behind_glass/on_timeout()
	fail_reason = first_rest ? "never gave it up a second time" : "never gave it up"
	return BOT_GYM_FAIL

/// Bot Shift night1 run12, Toni Achebe: a botanist without its ID set off for the seed extractor in Hydroponics and gave it up at the door,
/// 4 times in 3 minutes.
/datum/bot_scenario/seed_extractor_behind_door
	name = "botany: a seed extractor behind a door its ID doesn't open isn't one it sets off for"
	desc = "A seed extractor behind a Hydroponics door and a botanist with no ID. There's no seed extractor to go to. With its ID back, there is."
	job = "Botanist"
	time_limit = 5 SECONDS
	layout = list(
		"#########",
		"#B..a.z.#",
		"#########")

/datum/bot_scenario/seed_extractor_behind_door/setup()
	var/obj/machinery/door/airlock/A = place("a", new /obj/machinery/door/airlock(first_marker("a")))
	A.req_access = list(ACCESS_HYDROPONICS)
	place("z", new /obj/machinery/seed_extractor(first_marker("z")))

/datum/bot_scenario/seed_extractor_behind_door/make_goal()
	return null

/datum/bot_scenario/seed_extractor_behind_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 1 SECONDS)
		return BOT_GYM_PENDING
	if(brain.find_seed_extractor())
		fail_reason = "picked the seed extractor behind the door, with no ID"
		return BOT_GYM_FAIL
	give_job_id(list(ACCESS_HYDROPONICS))
	brain.region_floods = null
	brain.no_path_memo = null
	if(brain.find_seed_extractor() != first_placed("z"))
		fail_reason = "SETUP: with its ID, still no seed extractor"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night1 run4, Jordan Blake: a flash and a bat in its hands and nowhere to put either, a Head of Personnel went for the same can of
/// Space Cola 5 times in 3 minutes and gave it up at the pick-up each time.
/datum/bot_scenario/litter_hands_full
	name = "tidying: with both hands full and nowhere to put either, it leaves the litter be a while"
	desc = "A toolbox in each hand, an empty can by a bin. The pick-up fails, and the tidying doesn't start again on the next look."
	job = "Assistant"
	time_limit = 15 SECONDS
	kit_hands = list(/obj/item/storage/toolbox/mechanical, /obj/item/storage/toolbox/electrical)
	layout = list(
		"#######",
		"#B.o.k#",
		"#######")

/datum/bot_scenario/litter_hands_full/setup()
	place("o", new /obj/item/reagent_containers/food/drinks/soda_cans/cola(first_marker("o")))
	place("k", new /obj/machinery/disposal/bin(first_marker("k")))

/datum/bot_scenario/litter_hands_full/post_spawn()
	var/obj/item/reagent_containers/food/drinks/soda_cans/cola/can = first_placed("o")
	can.reagents.clear_reagents()
	brain.pursuit = BOT_PURSUIT_UPKEEP

/datum/bot_scenario/litter_hands_full/make_goal()
	return null

/datum/bot_scenario/litter_hands_full/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/tidy_up)
	if(!bot_transcript_said("giving up on /datum/bot_goal/tidy_litter"))
		if(!brain.current_goal && !D.try_start(brain))
			fail_reason = "SETUP: the tidying never started"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(brain.current_goal)
		return BOT_GYM_PENDING
	if(D.try_start(brain))
		fail_reason = "went for the litter again with both hands still full"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night2 run11, Devon Whitfield: a miner a little hurt out on Lavaland, with no bandages anywhere it could get to, looked every 5
/// minutes and gave it up each time, five times over.
/datum/bot_scenario/self_heal_none
	name = "self-heal: hurt with nothing anywhere to treat itself with, the next look waits longer"
	desc = "Hurt, and no bandages to be had. The look gives up and rests 5 minutes. Looked at again, with still none, the rest is 10 minutes."
	job = "Assistant"
	time_limit = 15 SECONDS
	layout = list(
		"#####",
		"#.B.#",
		"#####")
	var/looked_again = FALSE

/datum/bot_scenario/self_heal_none/post_spawn()
	bot.adjustBruteLoss(30)

/datum/bot_scenario/self_heal_none/make_goal()
	return new /datum/bot_goal/self_heal()

/datum/bot_scenario/self_heal_none/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/looks = list()
	for(var/line in transcript)
		if(findtext(line, "nothing reachable to restock"))
			looks += line
	if(length(looks) == 1 && !looked_again)
		looked_again = TRUE
		brain.no_medical_supplies_until = 0
		log_line("the bandages looked for again straight away")
		brain.assign_goal(new /datum/bot_goal/self_heal())
		return BOT_GYM_PENDING
	if(length(looks) < 2)
		return BOT_GYM_PENDING
	if(!findtext(looks[2], "for 10 minutes"))
		fail_reason = "the second look waited no longer than the first"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/self_heal_none/on_timeout()
	fail_reason = "never gave up on finding bandages twice"
	return BOT_GYM_FAIL

/// Bot Shift night4 run1: an assistant at 27 health fetched a bruise pack it had nothing to put on, and gave itself up for five minutes.
/// Letters: k a bruise pack, o ointment.
/datum/bot_scenario/self_heal_burns
	name = "self-heal: burnt with no cuts, a bruise pack nearer and ointment further off, it fetches the ointment and treats its burns"
	desc = "Burnt and not cut, with a bruise pack two tiles off and ointment six. The bruise pack does nothing for burns: it goes past it for the ointment and puts that on."
	job = "Assistant"
	time_limit = 40 SECONDS
	layout = list(
		"##########",
		"#B.k....o#",
		"##########")

/datum/bot_scenario/self_heal_burns/setup()
	for(var/turf/T as anything in markers["k"])
		place("k", new /obj/item/stack/medical/bruise_pack(T))
	for(var/turf/T as anything in markers["o"])
		place("o", new /obj/item/stack/medical/ointment(T))

/datum/bot_scenario/self_heal_burns/post_spawn()
	bot.adjustFireLoss(40)

/datum/bot_scenario/self_heal_burns/make_goal()
	return new /datum/bot_goal/self_heal()

/datum/bot_scenario/self_heal_burns/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.getFireLoss() <= 35)
		log_line("burns down to [round(bot.getFireLoss())]")
		return BOT_GYM_PASS
	if(bot_transcript_said("nothing reachable to restock"))
		fail_reason = "gave up on itself with the ointment lying there"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/self_heal_burns/on_timeout()
	fail_reason = "never treated its burns"
	return BOT_GYM_FAIL

/// Bot Shift batch hood_sweep2 run1, Skyler Voss: a miner at 23 health went into a ruin on Lavaland for a bruise pack and an undead eskimo
/// killed her. Letters: k a bruise pack in a ruin's room, j another out in the open.
/datum/bot_scenario/self_heal_not_in_ruin
	name = "self-heal: hurt past half on Lavaland, a bruise pack in a ruin nearer and another in the open further off, it takes the one in the open"
	desc = "A miner at 40 health, a bruise pack two tiles off inside a ruin and another six off out in the open. It leaves the ruin's alone and treats itself with the other."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	lavaland_stand_in = TRUE
	layout = list(
		"##########",
		"#B.k....j#",
		"##########")
	var/obj/item/stack/medical/bruise_pack/in_ruin
	var/area/ruin/unpowered/ruin

/datum/bot_scenario/self_heal_not_in_ruin/setup()
	ruin = new
	for(var/turf/T as anything in markers["k"])
		var/area/old_area = T.loc
		old_area.contents -= T
		ruin.contents += T
		T.change_area(old_area, ruin)
		in_ruin = new(T)
		place("k", in_ruin)
	for(var/turf/T as anything in markers["j"])
		place("j", new /obj/item/stack/medical/bruise_pack(T))

/datum/bot_scenario/self_heal_not_in_ruin/post_spawn()
	for(var/obj/item/I in bot.GetAllContents())
		if(istype(I, /obj/item/storage/firstaid) || istype(I, /obj/item/stack/medical) || istype(I, /obj/item/reagent_containers/hypospray/medipen) || istype(I, /obj/item/organ/regenerative_core))
			qdel(I)
	bot.adjustBruteLoss(60)

/datum/bot_scenario/self_heal_not_in_ruin/make_goal()
	return new /datum/bot_goal/self_heal()

/datum/bot_scenario/self_heal_not_in_ruin/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(in_ruin) || !isturf(in_ruin.loc))
		fail_reason = "took the bruise pack out of the ruin"
		return BOT_GYM_FAIL
	if(bot.getBruteLoss() < 55)
		log_line("brute down to [round(bot.getBruteLoss())], the ruin's bruise pack left where it was")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/self_heal_not_in_ruin/on_timeout()
	fail_reason = "never treated itself"
	return BOT_GYM_FAIL

/// Bot Shift night4 run1: two bots went for the one bruise pack in the Pool. The one that didn't get it counted it as picked up, had nothing
/// to put on and gave itself up for five minutes. Letters: k the bruise pack it goes for, h somebody standing by it, j another bruise pack.
/datum/bot_scenario/self_heal_taken
	name = "self-heal: somebody else picks up the bruise pack it's going for, it goes for the next one"
	desc = "Cut, with a bruise pack eight tiles off and somebody standing by it, and another further on. The bystander picks the near one up as the bot sets off for it. It goes on to the other one and puts that on."
	job = "Assistant"
	time_limit = 40 SECONDS
	layout = list(
		"################",
		"#B.......k....j#",
		"#........h.....#",
		"################")
	var/mob/living/carbon/human/taker
	var/taken = FALSE

/datum/bot_scenario/self_heal_taken/setup()
	for(var/char in list("k", "j"))
		for(var/turf/T as anything in markers[char])
			place(char, new /obj/item/stack/medical/bruise_pack(T))

/datum/bot_scenario/self_heal_taken/post_spawn()
	bot.adjustBruteLoss(40)
	taker = stand_in(first_marker("h"), "Jean Bystander")
	ADD_TRAIT(taker, TRAIT_PUSHIMMUNE, "gym")

/datum/bot_scenario/self_heal_taken/make_goal()
	return new /datum/bot_goal/self_heal()

/datum/bot_scenario/self_heal_taken/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/stack/medical/bruise_pack/near = first_placed("k")
	if(!taken && !QDELETED(near) && isturf(near.loc) && brain.pursue_target == near && !QDELETED(taker))
		taken = TRUE
		taker.put_in_hands(near)
		log_line("the bystander picked up the near bruise pack as the bot set off for it")
	if(bot.getBruteLoss() <= 35)
		log_line("cuts down to [round(bot.getBruteLoss())]")
		return BOT_GYM_PASS
	if(bot_transcript_said("nothing reachable to restock"))
		fail_reason = "gave up on itself with the other bruise pack lying there"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/self_heal_taken/on_timeout()
	fail_reason = "never treated its cuts"
	return BOT_GYM_FAIL

/datum/bot_scenario/self_heal_taken/Destroy()
	QDEL_NULL(taker)
	return ..()

/// Bot Shift night1 run1, Frankie Dunmore: cut off from Hydroponics by a hallway open to space, the botanist set off for its trays and gave
/// up every two minutes, 12 times in 25 minutes. The wait now grows each time there's still no way to the bay (leave_bay_for_now()).
/datum/bot_scenario/botany/bay_cut_off
	name = "blockers: a botanist with no way to the bay leaves the trays longer the second time"
	desc = "The thirsty tray is behind an Engineering door. The botanist sets off, finds no way, and leaves the trays 2 minutes. Looked at again straight away, it still finds no way and leaves them 4 minutes."
	time_limit = 40 SECONDS
	max_goal_attempts = 6
	layout = list(
		"####################",
		"#B.................#",
		"#..................#",
		"#..................#",
		"#..................#",
		"#..............#D###",
		"#..............#.O.#",
		"####################")
	var/asked_again = FALSE

/datum/bot_scenario/botany/bay_cut_off/build_tile(turf/T, char)
	if(char == "O")
		place(char, new /obj/machinery/hydroponics(T))
		return
	return ..()

/datum/bot_scenario/botany/bay_cut_off/post_spawn()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ENGINE)
	plant(first_placed("O"), /obj/item/seeds/wheat, water = 3)
	var/obj/item/reagent_containers/glass/bucket/B = new(get_turf(bot))
	B.reagents.add_reagent(/datum/reagent/water, 70)
	bot.put_in_hands(B)

/datum/bot_scenario/botany/bay_cut_off/botany_check()
	var/list/waits = list()
	for(var/line in transcript)
		var/at = findtext(line, "no way to the bay")
		if(at)
			waits += copytext(line, at)
	if(!length(waits))
		return BOT_GYM_PENDING
	if(!asked_again)
		asked_again = TRUE
		log_line("the trays looked at again straight away")
		brain.next_botany_check_time = 0
		brain.botany_rest_until = 0
		brain.resting_trays = null
		brain.no_path_memo = null
		return BOT_GYM_PENDING
	if(length(waits) < 2)
		return BOT_GYM_PENDING
	if(!findtext(waits[2], "for 4 minutes"))
		fail_reason = "the second time it waited as long as the first ([waits[2]])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Cut off in a pocket too big to count as shut in (is_shut_in()'s few dozen tiles): the firelocks a traitor's plasma fire brought down round
/// a stretch of maintenance, a storeroom and some hallway. Its strolls were picked across the station and beside it through the walls, 238
/// route searches for "no path" in four minutes of the log's clock (Bot Shift blockers9 run2, Jamie Novak). The first pick that finds no way
/// now measures the tiles it can get to, and the next ones are among them (measure_stroll_pocket(), bot_brain.dm).
/datum/bot_scenario/blockers/stroll_cut_off_pocket
	name = "blockers: cut off in a pocket too big to be shut in, its strolls keep to the pocket"
	desc = "The bot in a two-wide room of 64 tiles, a sealed room through the wall on each side, where most of its nearby picks land. Five strolls: after the first pick that finds no way it picks among the tiles it can get to, not through the wall again and again."
	time_limit = 60 SECONDS
	layout = list(
		"##################",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#.B#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"##################")
	var/strolls = 0
	var/next_stroll = 0

/datum/bot_scenario/blockers/stroll_cut_off_pocket/make_goal()
	return null //driven from check()

/// Stroll picks that found no way there
/datum/bot_scenario/blockers/stroll_cut_off_pocket/proc/no_ways()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "couldn't reach") && findtext(line, "no path found"))
			.++

/datum/bot_scenario/blockers/stroll_cut_off_pocket/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(no_ways() > 4)
		fail_reason = "[no_ways()] stroll picks through the wall in [strolls] strolls"
		return BOT_GYM_FAIL
	var/idle = !brain.pursue_target
	if((strolls >= 5 && idle) || world.time - start_time >= 50 SECONDS)
		if(!no_ways())
			fail_reason = "no pick went through the wall (nothing tested)"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(idle && world.time >= next_stroll)
		strolls++
		next_stroll = world.time + 2 SECONDS
		brain.wander_fail_streak = 0 //a full stroll of twelve picks each time, as after one that got somewhere
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, begin_wander_pick))
	return BOT_GYM_PENDING

/// A fetch from inside such a pocket: the nearest crowbar is through the wall, in the sealed room beside it, and the other is at the far end
/// of the pocket. A chemist cut off in part of Medbay went for a first-aid kit, a crowbar, a crate and a syringe gun beyond the firelocks one
/// after another, each a search for "no path" (Bot Shift night3 run4, Sam Delacroix). What's outside the pocket is passed over now
/// (can_stand_at(), goals/acquire_item_type.dm).
/datum/bot_scenario/blockers/stroll_cut_off_pocket/fetch
	name = "blockers: cut off in a pocket, a fetch goes for the crowbar in the pocket, not the nearer one through the wall"
	desc = "The bot in the same 64-tile pocket, which it has measured, a crowbar three tiles off in the sealed room beside it and another fifteen tiles up the pocket. It goes for the one up the pocket without a search for the other."
	job = "Assistant"
	time_limit = 40 SECONDS
	layout = list(
		"##################",
		"#......#..#......#",
		"#......#.y#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#.....n#.B#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"#......#..#......#",
		"##################")
	var/obj/item/crowbar/near
	var/obj/item/crowbar/far

/datum/bot_scenario/blockers/stroll_cut_off_pocket/fetch/setup()
	near = place("n", new /obj/item/crowbar(first_marker("n")))
	far = place("y", new /obj/item/crowbar(first_marker("y")))
	bot_note_mapped(near) //laid out for the scenario: common knowledge, as what the map puts down
	bot_note_mapped(far)

/datum/bot_scenario/blockers/stroll_cut_off_pocket/fetch/make_goal()
	brain.measure_stroll_pocket() //as after a stroll that found no way
	if(!brain.stroll_pocket_here())
		fail_reason = "the pocket wasn't measured"
		return null
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = /obj/item/crowbar
	return get

/datum/bot_scenario/blockers/stroll_cut_off_pocket/fetch/check()
	if(fail_reason)
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("no path to"))
		fail_reason = "went for the crowbar through the wall"
		return BOT_GYM_FAIL
	if(near in bot.GetAllContents())
		fail_reason = "took the crowbar through the wall"
		return BOT_GYM_FAIL
	return (far in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A walk to a ruin whose look finds no way to the ground it can see, though there is one: a search from inside the mining shuttle, its door
/// shut then, was still remembered (region_floods, bot_pathing_permissive.dm) once the door had opened, and the miner looked again after
/// each step it took by hand, a search for "no path" at each of its first 20 steps (Bot Shift blockers9 run11, Avery Solano). A failed look
/// is now followed by a few steps before the next (head_for_ruin, goals/exploring.dm).
/datum/bot_scenario/blockers/ruin_walk_stale_no_way
	name = "blockers: off to a ruin with a no-way remembered from before a door opened, it walks a few steps before looking again"
	desc = "An explorer in a room whose one door is welded shut: its search for a way out finds none, and that's remembered. The door is opened and it sets off for a ruin down the hall beyond (too big to count as a sealed pocket). Its first look finds no way (the remembered search); it walks on by hand a few steps before the next look, not searching again at every step till it's out of the room."
	job = "Assistant"
	time_limit = 60 SECONDS
	layout = list(
		"##################################################",
		"#.........#....................p.................#",
		"#.........#......................................#",
		"#.........#......................................#",
		"#.........#......................................#",
		"#...B.....X...................................R..#",
		"#.........#......................................#",
		"#.........#......................................#",
		"#.........#......................................#",
		"#.........#......................................#",
		"##################################################")
	var/obj/effect/landmark/ruin/ruin
	var/obj/machinery/door/airlock/door
	var/phase = 0
	var/phase_at = 0

/datum/bot_scenario/blockers/ruin_walk_stale_no_way/setup()
	ruin = new(first_marker("R"), null)
	place("R", ruin)
	door = locate(/obj/machinery/door/airlock) in first_marker("X")

/datum/bot_scenario/blockers/ruin_walk_stale_no_way/make_goal()
	return null //driven from check()

/// Searches that found no way, all told
/datum/bot_scenario/blockers/ruin_walk_stale_no_way/proc/no_paths()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "no path to"))
			.++

/datum/bot_scenario/blockers/ruin_walk_stale_no_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(phase)
		if(0) //a search out of the room while the door's welded: no way, remembered
			if(!door)
				fail_reason = "no door built"
				return BOT_GYM_FAIL
			phase = 1
			phase_at = world.time
			INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("p"), "follow", TRUE)
			return BOT_GYM_PENDING
		if(1) //then the door's opened
			if(world.time < phase_at + 1 SECONDS)
				return BOT_GYM_PENDING
			if(!no_paths())
				if(world.time < phase_at + 20 SECONDS && get_turf(bot) == first_marker("B"))
					return BOT_GYM_PENDING //a full gym's load: the search may take a while to come back
				fail_reason = "the search with the door welded found no \"no path\" (nothing tested)"
				return BOT_GYM_FAIL
			phase = 2
			phase_at = world.time
			door.welded = FALSE
			door.update_icon()
			INVOKE_ASYNC(door, TYPE_PROC_REF(/obj/machinery/door, open))
			return BOT_GYM_PENDING
		if(2) //and it sets off for the ruin
			if(world.time < phase_at + 1 SECONDS)
				return BOT_GYM_PENDING
			phase = 3
			brain.set_pursuit(BOT_PURSUIT_EXPLORE, 10 MINUTES, "the gym")
			INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/explore_ruin(ruin))
			return BOT_GYM_PENDING
	var/searches = no_paths() - 1 //not the one with the door welded
	if(searches > 3)
		fail_reason = "[searches] searches that found no way on its walk out of the room"
		return BOT_GYM_FAIL
	if(get_dist(bot, ruin) <= 6)
		if(!searches)
			fail_reason = "its look found the way at once (nothing tested)"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/ruin_walk_stale_no_way/Destroy()
	QDEL_NULL(ruin)
	return ..()

/// An injector for somebody in a room it has no way into: a look every four seconds, for minutes, 15 route searches a minute for a way
/// into the HoP's office (Bot Shift blockers9 run12, Pat Holloway). Told once on the radio now, and a look every 15 seconds
/// (hand_over_injector, goals/powergame.dm).
/datum/bot_scenario/blockers/injector_no_way_to_them
	name = "blockers: an injector for somebody behind a door it can't get through, it looks for a way now and then, not every few seconds"
	desc = "A geneticist picks up an injector for somebody stood in a room behind a welded airlock. There's no way to them: it says so and looks again every so often, not a route search every few seconds for as long as it waits."
	job = "Geneticist"
	time_limit = 50 SECONDS
	layout = list(
		"#############",
		"#.......#...#",
		"#.BI....X.P.#",
		"#.......#...#",
		"#############")
	var/mob/living/carbon/human/who
	var/obj/item/dnainjector/activator/injector

/datum/bot_scenario/blockers/injector_no_way_to_them/setup()
	who = stand_in(first_marker("P"), "Office Head")
	injector = new(first_marker("I"))

/datum/bot_scenario/blockers/injector_no_way_to_them/make_goal()
	return new /datum/bot_goal/power_injector(who, injector)

/// Route searches that found no way, and when the first was
/datum/bot_scenario/blockers/injector_no_way_to_them/proc/no_paths()
	. = list(0, null)
	for(var/line in transcript)
		if(findtext(line, "no path to"))
			.[1]++
			if(isnull(.[2]))
				.[2] = text2num(copytext(line, 1, findtext(line, "s:")))
	return .

/datum/bot_scenario/blockers/injector_no_way_to_them/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/found = no_paths()
	if(found[1] > 4)
		fail_reason = "[found[1]] route searches for a way to them in [round((world.time - start_time) / 10 - found[2])] s"
		return BOT_GYM_FAIL
	if(!isnull(found[2]) && (world.time - start_time) / 10 >= found[2] + 30)
		return BOT_GYM_PASS
	if(world.time - start_time >= 40 SECONDS && isnull(found[2]))
		fail_reason = "never looked for a way to them (nothing tested)"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/injector_no_way_to_them/release_run()
	if(!QDELETED(who))
		qdel(who)
	return ..()

/// MetaStation's Medbay delivery tile (85,111): plastic flaps and a windoor on it, the MULE sets crates down there. Every shift on
/// MetaStation the crate of glass sheets it brought stayed shut, Medbay's staff going for it and giving it up again: 14 give-ups in each of
/// run4 and run12 of Bot Shift blockers9, 27 in blockers7, five bots four times each.
/datum/bot_scenario/duty/crate_on_flaps_tile
	name = "blockers: a crate set down on a delivery tile with plastic flaps and a windoor on it is unpacked, not given up on"
	desc = "Medbay's delivery tile as on MetaStation: plastic flaps and a windoor facing maintenance (Cargo's access) on the tile the MULE set the crate on, a windoor beside it into the storeroom, an airlock below. The doctor starts in maintenance. It doesn't reach across the shut windoor from the maintenance side: it stands in the airlock's doorway, opens the crate and takes the glass out, as a player does."
	duty_type = /datum/bot_duty/collect_delivery
	job = "Medical Doctor"
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#########",
		"#...Cn..#",
		"#.B.D...#",
		"#########")
	var/obj/structure/closet/crate/crate

/datum/bot_scenario/duty/crate_on_flaps_tile/setup()
	arena_area.department = "medical"
	var/turf/T = first_marker("C")
	new /obj/structure/plasticflaps/opaque(T)
	var/obj/machinery/door/window/mule_side = new /obj/machinery/door/window/northleft(T)
	mule_side.setDir(WEST) //as mapped: facing maintenance, Cargo's access
	set_access(mule_side, "50")
	var/turf/beside = first_marker("n")
	set_access(new /obj/machinery/door/window/westleft(beside), "5")
	new /obj/structure/window/reinforced(beside)
	set_access(locate(/obj/machinery/door/airlock) in first_marker("D"), "5")
	crate = new(T)
	crate.name = "glass sheets crate"
	new /obj/item/stack/sheet/glass(crate, 20)
	GLOB.bot_delivered_crates[crate] = list("medical", null)

/datum/bot_scenario/duty/crate_on_flaps_tile/post_spawn()
	var/obj/item/card/id/C = new(bot) //a doctor's: Medbay's doors (5), not the MULE slot's (50)
	C.access = list(ACCESS_MEDICAL)
	C.registered_name = bot.real_name
	bot.equip_to_slot_or_del(C, ITEM_SLOT_ID)

/datum/bot_scenario/duty/crate_on_flaps_tile/proc/set_access(obj/O, access_text)
	O.req_access_txt = access_text
	O.req_access = null //made again from the text when next asked (gen_access())

/datum/bot_scenario/duty/crate_on_flaps_tile/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(LAZYACCESS(brain.unpack_blocked, REF(crate)))
		fail_reason = "gave the crate up"
		return BOT_GYM_FAIL
	// The glass out counts as well as the lid up. The doctor shuts the crate after, and a full gym's check came round once it was shut again.
	if(!(crate in GLOB.bot_delivered_crates) && (crate.opened || !(locate(/obj/item/stack/sheet/glass) in crate)))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/crate_on_flaps_tile/on_timeout()
	fail_reason = (crate.opened || !(locate(/obj/item/stack/sheet/glass) in crate)) ? "opened it but left it on the list" : "never opened the crate"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/crate_on_flaps_tile/release_run()
	GLOB.bot_delivered_crates -= crate
	return ..()

/// Batch assess1 run5: a miner jaunted out of a drake fight with its jumpsuit burnt away put its PDA in the bag with its ID in it, and sat
/// shut in a maintenance pocket for minutes.
/datum/bot_scenario/duty/no_jumpsuit_card_in_bag
	name = "blockers: no jumpsuit and its PDA in the bag, it takes the PDA out and gets through its own door"
	desc = "Its jumpsuit's gone, so there's no ID slot, and its PDA with its ID in is in the bag. The door to the goal takes maintenance access, which its ID has. It takes the PDA out and holds it, and then the door opens to it."
	duty_type = /datum/bot_duty/get_my_card_back
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#B..D..G#",
		"#########")
	var/obj/item/pda/pda

/datum/bot_scenario/duty/no_jumpsuit_card_in_bag/setup()
	var/obj/machinery/door/airlock/A = locate() in first_marker("D")
	A.req_access_txt = "12"
	A.req_access = null

/datum/bot_scenario/duty/no_jumpsuit_card_in_bag/post_spawn()
	qdel(bot.w_uniform)
	var/obj/item/card/id/C = new(bot)
	C.access = list(ACCESS_MAINT_TUNNELS)
	C.registered_name = bot.real_name
	pda = new /obj/item/pda/shaftminer(bot)
	C.forceMove(pda)
	pda.id = C
	if(!bot.equip_to_slot_if_possible(pda, ITEM_SLOT_BACKPACK, disable_warning = TRUE))
		log_line("SETUP: no bag for the PDA")

/// The duty while the PDA's in the bag, and once it's in hand, the walk through the door.
/datum/bot_scenario/duty/no_jumpsuit_card_in_bag/issue_goal()
	if(!(pda in bot.held_items))
		return ..()
	goal_attempts++
	var/datum/bot_goal/gym_reach/G = new
	G.target = first_marker("G")
	log_line("issuing goal [G.type] (attempt [goal_attempts]/[max_goal_attempts])")
	if(!brain.assign_goal(G))
		log_line("assign_goal refused")

/datum/bot_scenario/duty/no_jumpsuit_card_in_bag/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/airlock/A = locate() in first_marker("D")
	if(!A || A.obj_integrity < A.max_integrity || A.obj_flags & EMAGGED || A.wires.is_cut(WIRE_POWER1))
		fail_reason = "broke or hacked its own door"
		return BOT_GYM_FAIL
	return get_turf(bot) == first_marker("G") ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/no_jumpsuit_card_in_bag/on_timeout()
	fail_reason = (pda in bot.held_items) ? "held the PDA but never got through" : "left the PDA in the bag"
	return BOT_GYM_FAIL

/// Batch assess2 run9: an officer searching for somebody opened the morgue drawers either side of the aisle it stood in. The trays came out
/// north and south of it, and it stood there with no way anywhere for nine minutes.
/datum/bot_scenario/blockers/morgue_trays_round_it
	name = "blockers: morgue trays rolled out either side of it in the aisle, it rolls one back in and goes"
	desc = "The bot stands in a one-tile morgue aisle with a drawer's tray out in front of it and another behind. Sent up the aisle, it rolls the tray in front back into its drawer and walks on."
	time_limit = 20 SECONDS
	layout = list(
		"#####",
		"##G##",
		"##.##",
		"#M.##",
		"##B##",
		"#N.##",
		"#####")
	var/obj/structure/bodycontainer/morgue/ahead
	var/obj/structure/bodycontainer/morgue/behind

/datum/bot_scenario/blockers/morgue_trays_round_it/setup()
	ahead = new(first_marker("M"))
	ahead.setDir(EAST)
	behind = new(first_marker("N"))
	behind.setDir(EAST)

/datum/bot_scenario/blockers/morgue_trays_round_it/post_spawn()
	ahead.open()
	behind.open()

/datum/bot_scenario/blockers/morgue_trays_round_it/on_timeout()
	fail_reason = "still boxed in, [get_dist(bot, first_marker("G"))] tiles from the goal"
	return BOT_GYM_FAIL

/// A cook cut off from the kitchen by a breach went back to cooking as each two-minute rest of "no way in there" ran out, gave up again at
/// once, and again: seven times in 18 minutes (Bot Shift blockers9 run6, Bailey Rourke; run2, Corey Ishikawa, shut in by a fire). The same
/// room again soon after its rest ran out is let be twice as long, to eight minutes (note_no_way_in(), bot_movement.dm).
/datum/bot_scenario/blockers/no_way_in_again_rests_longer
	name = "blockers: no way into the same place again just after its rest ran out, it's let be longer the second time"
	desc = "A cook sent for a rolling pin behind a door its ID doesn't open: no way, and the place is let be for two minutes. The two minutes run out and it's sent for the next pin there: no way again, and this time the place is let be for longer, not another two minutes."
	job = "Cook"
	time_limit = 30 SECONDS
	layout = list(
		"#########",
		"#B..D..i#",
		"#########")
	var/list/pins = list()
	var/phase = 0

/datum/bot_scenario/blockers/no_way_in_again_rests_longer/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)
	for(var/i in 1 to 2)
		pins += place("i", new /obj/item/kitchen/rollingpin(first_marker("i")))

/datum/bot_scenario/blockers/no_way_in_again_rests_longer/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/no_way_in_again_rests_longer/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/take_item"))
			.++

/datum/bot_scenario/blockers/no_way_in_again_rests_longer/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(phase)
		if(0)
			phase = 1
			INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/take_item/exact(pins[1]))
			return BOT_GYM_PENDING
		if(1)
			if(!give_ups())
				return BOT_GYM_PENDING
			if(!length(brain.no_way_into))
				fail_reason = "no place let be after the first no-way (nothing tested)"
				return BOT_GYM_FAIL
			for(var/key in brain.no_way_into) //its two minutes run out
				brain.no_way_into[key] = world.time
			phase = 2
			INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/take_item/exact(pins[2]))
			return BOT_GYM_PENDING
	if(give_ups() < 2)
		return BOT_GYM_PENDING
	var/longest = 0
	for(var/key in brain.no_way_into)
		longest = max(longest, brain.no_way_into[key] - world.time)
	if(longest <= 2 MINUTES)
		fail_reason = "let be for [round(longest / 10)] s again, as the first time"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A raider arrested in the middle of smashing a grille in the port hallway was carried into the Brig, still counted as having broken in
/// where it was (broke_in_lately(), goals/greytide.dm), and set off "the way it came" from there four times, with no way out, each given up
/// at once (Bot Shift blockers9 run6, Ash Kowalski; four bots in the batch). It breaks out only of the room its raid was for.
/datum/bot_scenario/blockers/raider_shut_in_elsewhere
	name = "blockers: a raider shut in a room it didn't break into doesn't set off to break out the way it came"
	desc = "Its raid was on the far side of the station a moment ago, and it's shut in a room whose door its ID doesn't open, taken there since. It didn't break in here: no setting off to break out the way it came. It asks to be let out, as anybody shut in does."
	job = "Assistant"
	time_limit = 15 SECONDS
	layout = list(
		"###########",
		"#B..#....R#",
		"#...D.....#",
		"#...#.....#",
		"###########")

/datum/bot_scenario/blockers/raider_shut_in_elsewhere/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ARMORY)

/datum/bot_scenario/blockers/raider_shut_in_elsewhere/post_spawn()
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_let_out_call = 0
	brain.broke_in_until = world.time + 10 MINUTES //its raid
	brain.greytider = TRUE
	if("broke_in_spot" in brain.vars) //what the raid was for: over there (a build without the fix doesn't know where)
		brain.vars["broke_in_spot"] = first_marker("R")

/datum/bot_scenario/blockers/raider_shut_in_elsewhere/make_goal()
	return null

/datum/bot_scenario/blockers/raider_shut_in_elsewhere/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/tide/break_out) || bot_transcript_said("breaking out to"))
		fail_reason = "set off to break out of a room it didn't break into"
		return BOT_GYM_FAIL
	brain.shut_in_checked_at = -1000
	brain.maybe_ask_to_be_let_out()
	for(var/datum/bot_request/R as anything in GLOB.bot_requests)
		if(!QDELETED(R) && R.caller_ref?.resolve() == bot && istype(R.kind, /datum/bot_request_kind/let_out))
			log_line("asked to be let out")
			GLOB.bot_requests -= R //off the list, not deleted on it (as bot_watch/found/released_asks_out)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/raider_shut_in_elsewhere/on_timeout()
	fail_reason = "never asked to be let out"
	return BOT_GYM_FAIL

/// A doctor with both hands full and nowhere to put either went for four paper cups of a pile on one tile in turn, each "no hand free -
/// leaving it" (Bot Shift blockers9 run2, Jamie Novak): what it left was let be one thing at a time. With its hands still full it looks for
/// nothing more to pick up a while (hands_full_until, bot_items.dm).
/datum/bot_scenario/blockers/hands_full_leaves_the_pile
	name = "blockers: hands full with nowhere to put either, it doesn't go for one thing of a pile after another"
	desc = "Both hands full, no bag, no belt, and a pile of screwdrivers beside it. It goes for one, has no hand for it, and leaves the pile be: not the next one, and the next."
	job = "Assistant"
	time_limit = 10 SECONDS
	layout = list(
		"######",
		"#B.i.#",
		"######")
	var/tries = 0

/datum/bot_scenario/blockers/hands_full_leaves_the_pile/setup()
	for(var/i in 1 to 4)
		place("i", new /obj/item/screwdriver(first_marker("i")))

/datum/bot_scenario/blockers/hands_full_leaves_the_pile/post_spawn()
	for(var/slot in list(ITEM_SLOT_BACK, ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
		var/obj/item/worn = bot.get_item_by_slot(slot)
		if(worn)
			qdel(worn)
	for(var/i in 1 to 2)
		bot.put_in_hands(new /obj/item/extinguisher(bot))

/datum/bot_scenario/blockers/hands_full_leaves_the_pile/make_goal()
	return null

/datum/bot_scenario/blockers/hands_full_leaves_the_pile/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(tries < 4)
		tries++
		var/atom/goal = brain.find_item_goal()
		if(!istype(goal, /obj/item/screwdriver))
			if(tries == 1)
				fail_reason = "nothing in the pile to go for at the start (nothing tested): [goal || "nothing"]"
				return BOT_GYM_FAIL
			return BOT_GYM_PENDING
		log_line("going for [goal]")
		brain.stroll_pickup(goal)
		return BOT_GYM_PENDING
	var/left = 0
	for(var/line in transcript)
		if(findtext(line, "no hand free for"))
			left++
	if(!left)
		fail_reason = "never had no hand free (nothing tested)"
		return BOT_GYM_FAIL
	if(left > 1)
		fail_reason = "went for [left] of the pile in turn, each left"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A cargo tech took five empty paper cups off a pile on one tile in two seconds, and four bots three or more each (Bot Shift blockers9
/// run2, Robin Castellanos). An empty one is nothing to take on a stroll; a full one still is (is_useful_item(), bot_items.dm).
/datum/bot_scenario/blockers/empty_paper_cups_left
	name = "blockers: a stroll doesn't pick up empty paper cups"
	desc = "A pile of empty paper cups beside it and its hands free: nothing there worth taking. A cup with water in it still is."
	job = "Cargo Technician"
	time_limit = 5 SECONDS
	layout = list(
		"#######",
		"#B.q.k#",
		"#######")

/datum/bot_scenario/blockers/empty_paper_cups_left/setup()
	for(var/i in 1 to 3)
		place("q", new /obj/item/reagent_containers/food/drinks/sillycup(first_marker("q")))
	var/obj/item/reagent_containers/food/drinks/sillycup/full = new(first_marker("k"))
	full.reagents.add_reagent(/datum/reagent/water, 10)
	place("k", full)

/datum/bot_scenario/blockers/empty_paper_cups_left/make_goal()
	return null

/datum/bot_scenario/blockers/empty_paper_cups_left/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.is_useful_item(first_placed("k")))
		fail_reason = "a cup with water in it not worth taking either (nothing tested)"
		return BOT_GYM_FAIL
	for(var/obj/item/cup as anything in placed["q"])
		if(brain.is_useful_item(cup))
			fail_reason = "an empty paper cup counted worth taking on a stroll"
			return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A Head of Personnel handed a scientist's card back at the window and took it up again on its next stroll a moment later, with the
/// scientist stood there; the Warden took it off the HoP, and the scientist went the rest of the shift with no ID (Bot Shift fin1205c run1,
/// Devon Whitfield). Somebody else's card is no find while they're in sight or it's left out for the HoP (bot_card_spoken_for(), bot_items.dm).
/datum/bot_scenario/blockers/card_owner_in_sight
	name = "blockers: a stroll leaves somebody's ID alone with them in sight, or left out for the HoP"
	desc = "Three ID cards on the floor by it: one its owner is stood beside, one left out for the HoP to change, and one nobody's about for. Only the last is worth picking up."
	job = "Head of Personnel"
	time_limit = 5 SECONDS
	layout = list(
		"###########",
		"#B.k.p.n.a#",
		"###########")

/datum/bot_scenario/blockers/card_owner_in_sight/setup()
	var/obj/item/card/id/C = new(first_marker("k"))
	C.registered_name = "Devon Ownerby"
	place("k", C)
	var/obj/item/card/id/lost = new(first_marker("n"))
	lost.registered_name = "Lee Nowhere"
	place("n", lost)
	var/obj/item/card/id/left = new(first_marker("a"))
	left.registered_name = "Sam Waiting"
	place("a", left)

/datum/bot_scenario/blockers/card_owner_in_sight/post_spawn()
	stand_in(first_marker("p"), "Devon Ownerby")

/datum/bot_scenario/blockers/card_owner_in_sight/make_goal()
	return null

/datum/bot_scenario/blockers/card_owner_in_sight/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.is_useful_item(first_placed("n")))
		fail_reason = "a lost ID with nobody about not worth picking up either (nothing tested)"
		return BOT_GYM_FAIL
	if(brain.is_useful_item(first_placed("k")))
		fail_reason = "picked up Devon Ownerby's ID with Devon stood beside it"
		return BOT_GYM_FAIL
	// Made and gone in this one check: a transfer left in the list would send other arenas' HoPs after it
	var/datum/bot_transfer/T = new(first_placed("a"), "Cook", null)
	var/taken = brain.is_useful_item(first_placed("a"))
	T.done = TRUE
	GLOB.bot_transfers -= T
	if(taken)
		fail_reason = "picked up a card left out for the HoP"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A miner up from a trip that came to nothing rests a while before going down again (note_trip_home(), goals/mining.dm), and was dressed
/// for the trip at every look meanwhile: the tank out of the bag into a hand, put away between jobs, out again, 21 times in two rests (Bot
/// Shift blockers9 run11, Avery Solano). Resting, it isn't dressed for the mine; once the rest is over, it is.
/datum/bot_scenario/blockers/resting_miner_not_dressed
	name = "blockers: a miner resting up from a short trip isn't dressed for the mine until the rest is over"
	desc = "A Shaft Miner at the station with everything for the trip but its tank on, in the rest after a trip that came to nothing. The mining round's look leaves it be; with the rest over, the next look dresses it."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/phase = 0

/datum/bot_scenario/blockers/resting_miner_not_dressed/make_goal()
	return null

/datum/bot_scenario/blockers/resting_miner_not_dressed/post_spawn()
	var/turf/station_floor
	var/list/station_zs = SSmapping.levels_by_trait(ZTRAIT_STATION)
	if(length(station_zs))
		for(var/turf/open/floor/T in block(locate(1, 1, station_zs[1]), locate(world.maxx, world.maxy, station_zs[1])))
			if(!is_blocked_turf(T, TRUE) && T.air && T.air.return_pressure() > 90)
				station_floor = T
				break
	if(station_floor)
		bot.forceMove(station_floor)
	brain.bot_traitor = TRUE //only so that it isn't taken for the mech miner (is_mech_miner()), as hurt_miner_stays_up
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	var/obj/item/storage/backpack/explorer/pack = new(bot)
	bot.equip_to_slot_or_del(pack, ITEM_SLOT_BACK)
	if(bot.back)
		new /obj/item/tank/internals/emergency_oxygen(bot.back) //in the bag: not on it
	bot.put_in_hands(new /obj/item/pickaxe(bot))
	bot.put_in_hands(new /obj/item/gun/energy/kinetic_accelerator(bot))
	bot.equip_to_slot_or_del(new /obj/item/t_scanner/adv_mining_scanner(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/survivalcapsule(bot), ITEM_SLOT_RPOCKET)
	brain.mining_rest_until = world.time + 2 MINUTES

/datum/bot_scenario/blockers/resting_miner_not_dressed/proc/dressed_lines()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "for /datum/bot_goal/dress_for_lavaland"))
			.++

/datum/bot_scenario/blockers/resting_miner_not_dressed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_duty/mining/duty = bot_duty_of(/datum/bot_duty/mining)
	switch(phase)
		if(0)
			if(!is_station_level(bot.z))
				fail_reason = "setup: no station floor to stand it on"
				return BOT_GYM_FAIL
			if(brain.ready_for_lavaland())
				fail_reason = "setup: dressed for the mine already (nothing tested)"
				return BOT_GYM_FAIL
			phase = 1
			log_line("resting: the mining round's look returned [duty.try_start(brain)]")
			return BOT_GYM_PENDING
		if(1)
			if(dressed_lines() || istype(brain.current_goal, /datum/bot_goal/dress_for_lavaland))
				fail_reason = "dressed for the mine while resting up from a short trip"
				return BOT_GYM_FAIL
			if(brain.current_goal)
				return BOT_GYM_PENDING
			phase = 2
			brain.mining_rest_until = 0
			log_line("rested: the mining round's look returned [duty.try_start(brain)]")
			return BOT_GYM_PENDING
	if(dressed_lines() || istype(brain.current_goal, /datum/bot_goal/dress_for_lavaland))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/resting_miner_not_dressed/on_timeout()
	fail_reason = phase < 2 ? "never got past the rest" : "not dressed for the mine once the rest was over (nothing tested)"
	return BOT_GYM_FAIL

/// Home from Lavaland without finds, a miner out exploring kept its explorer's trip clock (only show_off_spoils() cleared it), landed on
/// its next mining trip with the clock long run out, and the exploring round sent it straight back up, twice (Bot Shift blockers9 run11,
/// Avery Solano: 20 s and 17 s down there). Home, the clock is cleared (note_trip_home(), goals/mining.dm).
/datum/bot_scenario/blockers/explorer_clock_cleared_home
	name = "blockers: a miner out exploring, home without finds, starts its next trip with a fresh explorer's clock"
	desc = "A Shaft Miner out exploring lands at the station with nothing found, its explorer's trip begun long ago. Home, that trip is over: the next one down starts its own clock."
	job = "Shaft Miner"
	time_limit = 5 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/blockers/explorer_clock_cleared_home/make_goal()
	return null

/datum/bot_scenario/blockers/explorer_clock_cleared_home/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	brain.exploring_since = 1 //its last explorer's trip began at the start of the round
	brain.spoils = null
	brain.note_trip_home()
	if(brain.exploring_since)
		fail_reason = "home without finds, its explorer's clock still running from [brain.exploring_since]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A pocket measured bigger than the route search will go (measure_stroll_pocket()'s flood knows nothing of the fire it walks past): a
/// medic burnt in Port Maintenance had a pocket of 1,123 tiles past a firelock with fire beyond it, and five picks in it with no path in a
/// row (Bot Shift blockers10 run12, Jo Sandoval). The search that found none keeps its region, and the next picks leave out what it showed
/// out of reach (known_out_of_reach(), bot_brain.dm); a second miss and the pocket is let go.
/datum/bot_scenario/blockers/stroll_pocket_overcounted
	name = "blockers: a stroll pocket counted past where the route search goes, a pick there that finds no way isn't followed by more"
	desc = "The bot in a two-wide room of 64 tiles with a sealed room of 320 through the wall on each side, its pocket counted as the whole arena. Three strolls: a pick in a sealed room finds no way, and the picks after it keep to where it can walk."
	time_limit = 40 SECONDS
	layout = list(
		"##########################",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#.B#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"#..........#..#..........#",
		"##########################")
	var/strolls = 0
	var/next_stroll = 0

/datum/bot_scenario/blockers/stroll_pocket_overcounted/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/stroll_pocket_overcounted/post_spawn()
	if(!("stroll_pocket" in brain.vars)) //a build without pockets: its picks are about the arena anyway
		return
	var/list/everywhere = list()
	for(var/turf/open/floor/T in arena_area)
		everywhere[T] = TRUE
	brain.vars["stroll_pocket"] = everywhere
	brain.vars["stroll_pocket_until"] = world.time + 1 MINUTES
	brain.vars["stroll_pocket_checked_at"] = world.time + 1 MINUTES //no measuring over it

/// Stroll picks that found no way there
/datum/bot_scenario/blockers/stroll_pocket_overcounted/proc/no_ways()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "couldn't reach") && findtext(line, "no path found"))
			.++

/datum/bot_scenario/blockers/stroll_pocket_overcounted/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(no_ways() > 2)
		fail_reason = "[no_ways()] stroll picks with no way there in [strolls] strolls"
		return BOT_GYM_FAIL
	var/idle = !brain.pursue_target
	if((strolls >= 3 && idle) || world.time - start_time >= 30 SECONDS)
		if(!no_ways())
			fail_reason = "no pick went into a sealed room (nothing tested)"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(idle && world.time >= next_stroll)
		strolls++
		next_stroll = world.time + 2 SECONDS
		brain.wander_fail_streak = 0
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, begin_wander_pick))
	return BOT_GYM_PENDING

/// Two engineers went back for the same dead camera in the AI Satellite four and six times, each walk given up at the Antechamber's door
/// with its turrets on and no AI to turn them off (Bot Shift blockers10 run2 Sasha Brennan, run10 Skyler Voss; blockers9 the same): the
/// camera was let be three minutes. Behind turrets with no AI it's let be twenty (fix_camera/on_give_up(), goals/engineering_projects.dm).
/datum/bot_scenario/ai_turrets/camera_behind_turrets
	name = "turrets: a dead camera behind AI turrets with no AI aboard, given up on, is let be a long while, not three minutes"
	desc = "The satellite room with its AI turret on and no AI aboard, a dead camera inside it, the engineer sent to mend it with its tools in hand. It gives the walk up short of the door, and the camera is let be for a long while: nothing about the turrets changes in three minutes."
	time_limit = 30 SECONDS
	kit_hands = list(/obj/item/screwdriver, /obj/item/wirecutters)
	var/obj/machinery/camera/cam

/datum/bot_scenario/ai_turrets/camera_behind_turrets/setup()
	..()
	cam = new(first_marker("G"))
	cam.status = FALSE

/datum/bot_scenario/ai_turrets/camera_behind_turrets/make_goal()
	return new /datum/bot_goal/fix_camera(cam)

/datum/bot_scenario/ai_turrets/camera_behind_turrets/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(shot())
		fail_reason = "the turrets shot it (at [bot_coord(get_turf(bot))])"
		return BOT_GYM_FAIL
	var/gave_up = FALSE
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/fix_camera"))
			gave_up = TRUE
			break
	if(!gave_up)
		return BOT_GYM_PENDING
	var/until = LAZYACCESS(brain.machine_blocked, REF(cam))
	if(!until)
		fail_reason = "the camera not let be at all"
		return BOT_GYM_FAIL
	if(until - world.time <= 5 MINUTES)
		fail_reason = "the camera let be [round((until - world.time) / 600, 0.1)] min, turrets on and no AI"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/ai_turrets/camera_behind_turrets/release_run()
	if(!QDELETED(cam))
		qdel(cam)
	..()

/// Bot Shift blockers11 run3: Terry Mwangi, stood on the pool's jump board in Fitness, gave up "can't get past JumpBoard" 48 times in four
/// seconds. Nobody walks off the board's end (/obj/structure/pool/Rboard/CheckExit(), pool_main.dm), but the board isn't dense, so every route
/// planned from it went that way. The route rules know the board now (bot_board_blocks_exit(), bot_pathing_permissive.dm, and the native
/// engine's pass in bot_path_engine.dm).
/datum/bot_scenario/blockers/jump_board_end
	name = "blockers: a bot on the pool's jump board steps off its side, not its end"
	desc = "A room with a jump board facing east, the bot stood on it and sent to a spot east of it. Nobody walks off the board's end, so it steps off the board's side and goes round, rather than walking into the end and giving up."
	time_limit = 20 SECONDS
	layout = list(
		"#########",
		"#.......#",
		"#.B..G..#",
		"#.......#",
		"#########")
	var/set_off = FALSE

/datum/bot_scenario/blockers/jump_board_end/setup()
	place("J", new /obj/structure/pool/Rboard(first_marker("B")))

/datum/bot_scenario/blockers/jump_board_end/make_goal()
	return null

/datum/bot_scenario/blockers/jump_board_end/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!set_off)
		set_off = TRUE
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
		return BOT_GYM_PENDING
	if(bot_transcript_said("can't get past JumpBoard"))
		fail_reason = "walked into the board's end and gave up"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Cut off from more of the station than a pocket holds (measure_stroll_pocket() counts up to 1,500 tiles), its strolls were picked anywhere as
/// usual: behind a plasma fire's firelocks a bot picked 375 spots it had no path to, each one of its twelve picks (Bot Shift blockers11 run2,
/// Corey Ishikawa). A pick a search from where it stands has just shown out of reach isn't taken (known_out_of_reach(), bot_brain.dm).
/datum/bot_scenario/blockers/stroll_pocket_overcounted/no_pocket
	name = "blockers: a stroll with no pocket measured doesn't pick where a search from here just found no way"
	desc = "The same strip between two sealed rooms, no pocket measured, as for a bot cut off from more than a pocket holds. Three strolls: a pick in a sealed room finds no way, and the picks after it keep to where it can walk."

/datum/bot_scenario/blockers/stroll_pocket_overcounted/no_pocket/post_spawn()
	if("stroll_pocket_checked_at" in brain.vars)
		brain.vars["stroll_pocket_checked_at"] = world.time + 1 MINUTES //no pocket measured over it

/// Bot Shift blockers13 run5, Ash Kowalski: a Ripley driving home on Lavaland pressed on a legion stood in its way for three minutes, giving up
/// and walking into it again every half second. Lavaland's fauna aren't monsters to the crew on foot (bot_is_monster()), so it was neither
/// gone for nor got past, and from inside an exosuit nothing in the way was looked at. A mech gives it the drill, as one cornered by the
/// wildlife does (try_clear_obstruction(), bot_items.dm).
/datum/bot_scenario/blockers/mech_fauna_in_way
	name = "blockers: a Ripley with a legion stood in its way gives it the drill and drives on"
	desc = "A miner in a Ripley in a one-wide corridor, a legion stood still in it, the way on past it. The legion gets the drill and the Ripley drives on, rather than pressing on it and giving up again and again."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	layout = list(
		"###########",
		"#BY..K...G#",
		"###########")
	var/obj/mecha/working/ripley/ripley
	var/mob/living/simple_animal/hostile/asteroid/hivelord/legion/legion

/datum/bot_scenario/blockers/mech_fauna_in_way/setup()
	ripley = new /obj/mecha/working/ripley/mining_roundstart(first_marker("Y"))
	legion = new(first_marker("K"))
	legion.move_resist = MOVE_FORCE_OVERPOWERING //nowhere to push it, as on the rock path
	legion.toggle_ai(AI_OFF) //stood still

/datum/bot_scenario/blockers/mech_fauna_in_way/post_spawn()
	bot.forceMove(get_turf(ripley))
	ripley.moved_inside(bot)

/datum/bot_scenario/blockers/mech_fauna_in_way/make_goal()
	return null //driven from check()

/datum/bot_scenario/blockers/mech_fauna_in_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.in_mech())
		fail_reason = "out of the Ripley"
		return BOT_GYM_FAIL
	if(get_turf(ripley) == first_marker("G"))
		return BOT_GYM_PASS
	if(!brain.pursuing_kind)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "goal", TRUE)
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/mech_fauna_in_way/on_timeout()
	fail_reason = "the Ripley at [bot_coord(get_turf(ripley))], [QDELETED(legion) || legion.stat == DEAD ? "the legion dead" : "the legion still stood in its way"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/blockers/mech_fauna_in_way/release_run()
	if(bot && brain?.in_mech())
		ripley.go_out()
	if(!QDELETED(ripley))
		qdel(ripley)
	if(!QDELETED(legion))
		qdel(legion)
	return ..()

// ---------------------------------------------------------------------------------------------
// Walled in beside the tesla, the tank run dry
// ---------------------------------------------------------------------------------------------

/// Bot Shift blockers13 run11, Pat Holloway: a Chief Engineer walled in on a tile in the tesla's reach (a radiation collector set down
/// beside it, a field generator on the other side, space on the other two) with its tank run dry. Every way to air crossed a tile of
/// space, no route would cross space on an empty tank (may_cross_space(), goals/gear_up_eva.dm), and it suffocated there.
/datum/bot_scenario/blockers/space_hop_empty_tank
	name = "blockers: suited with its tank empty, a tile of space from the door to air, it crosses and gets to air"
	desc = "In a space suit and helmet with its breath mask, the tank empty, on a floor open to space (B), a tile of space (S) between it and the airlock (D) to a room with air. It pushes off across the space, opens the door and goes through to the air. No route would cross space on an empty tank, and it stood there."
	time_limit = 30 SECONDS
	layout = list(
		"##########",
		"#.....####",
		"#.....####",
		"#G....DSB#",
		"#.....####",
		"#.....####",
		"##########")

/datum/bot_scenario/blockers/space_hop_empty_tank/setup()
	var/turf/open/start = first_marker("B")
	start.air.parse_gas_string("TEMP=2.7")
	SSair.add_to_active(start)

/datum/bot_scenario/blockers/space_hop_empty_tank/post_spawn()
	qdel(bot.head)
	qdel(bot.wear_suit)
	qdel(bot.wear_mask)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space(bot), ITEM_SLOT_HEAD)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/oxygen/empty(bot), ITEM_SLOT_SUITSTORE)
	if(brain.eva_tank())
		fail_reason = "the test isn't testing: there's air in its tank"

/datum/bot_scenario/blockers/space_hop_empty_tank/make_goal()
	return new /datum/bot_goal/seek_air

/datum/bot_scenario/blockers/space_hop_empty_tank/check()
	if(fail_reason || bot_lost())
		return BOT_GYM_FAIL
	// Through the door is the test: the room's air goes out to space while the door stands open, a little or a lot as the air sim has it
	var/turf/open/here = get_turf(bot)
	if(istype(here) && here.x < first_marker("D").x)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The same Chief Engineer was sent for the floor out of the tesla's reach every tenth of a second, a route search each time, with no
/// route there (try_escape_zap(), bot_hazards.dm). Here it stands in the ball's ring, marked by hand a moment at a time, and the floors
/// out of it are past a tile of space it has no suit for. Each is tried once, then left for a while (no_way_out_to()).
/datum/bot_scenario/blockers/zap_no_way_out
	name = "blockers: in the tesla's reach with no way out it can walk, it isn't sent for the same floor every moment"
	desc = "Stood in a tesla ball's ring (its tile and the one east of it, marked by hand), the floors out of it past a tile of space (S) it has no suit for. Each floor out is tried once, not asked for again at every look: at most two tries in eight looks."
	time_limit = 15 SECONDS
	layout = list(
		"#######",
		"#G.SB.#",
		"#######")
	var/looks = 0

/datum/bot_scenario/blockers/zap_no_way_out/make_goal()
	return null

/// Its tile and the one east of it marked as the ball's ring (2, BOT_HAZARD_BALL), looked at once, and put back in the same tick: every
/// arena shares the map, whose redraw would wipe them (bot_refresh_hazards()), and the bot's own looks shouldn't see them.
/datum/bot_scenario/blockers/zap_no_way_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/here = get_turf(bot)
	var/list/marks = list()
	marks[here] = 2
	marks[get_step(here, EAST)] = 2
	var/list/was = list()
	for(var/turf/T as anything in marks)
		was[T] = GLOB.bot_hazard_turfs[T]
		GLOB.bot_hazard_turfs[T] = marks[T]
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, try_escape_zap))
	for(var/turf/T as anything in was)
		if(was[T])
			GLOB.bot_hazard_turfs[T] = was[T]
		else
			GLOB.bot_hazard_turfs -= T
	if(++looks < 8)
		return BOT_GYM_PENDING
	var/tries = 0
	for(var/line in transcript)
		if(findtext(line, "getting out to"))
			tries++
	if(!tries)
		fail_reason = "never sent for a floor out (the test isn't testing)"
		return BOT_GYM_FAIL
	if(tries > 2)
		fail_reason = "sent for a floor out it has no way to [tries] times in eight looks"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Brig, round 4 (Bot Shift blockers13 run8, Jean Kovac: 5 of the batch's 6 brig_prisoner loops)
// ---------------------------------------------------------------------------------------------

/// Cuffed mid-stroll and taken by the arm: the stroll ends there (do_step_next_node(), bot_movement.dm). It walked on, out of the hold.
/datum/bot_scenario/blockers/cuffed_led
	name = "blockers: cuffed and held by an officer mid-stroll, it doesn't walk on"
	desc = "Jean Kovac, cuffed in Engineering, walked on with the stroll it had been on (process() stops for cuffs, the step timer didn't), out of the officer's grip, and later sat down on a chair in the Brig hall where six officers in turn took it by the arm and let go. Two steps into a stroll it's cuffed and an officer takes hold of it: it must still be held, on the same tile, five seconds later."
	job = "Assistant"
	time_limit = 20 SECONDS
	layout = list(
		"######################",
		"#....................#",
		"#.B................G.#",
		"#....................#",
		"######################")
	var/mob/living/carbon/human/holder
	var/turf/cuffed_at
	var/held_since
	var/steps = 0

/datum/bot_scenario/blockers/cuffed_led/make_goal()
	return null

/datum/bot_scenario/blockers/cuffed_led/post_spawn()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(on_bot_moved))
	brain.pursue(first_marker("G"), "wander")

/datum/bot_scenario/blockers/cuffed_led/proc/on_bot_moved()
	SIGNAL_HANDLER
	if(++steps == 2)
		INVOKE_ASYNC(src, PROC_REF(take_hold))

/datum/bot_scenario/blockers/cuffed_led/proc/take_hold()
	if(QDELETED(bot) || holder)
		return
	cuffed_at = get_turf(bot)
	bot.handcuffed = new /obj/item/restraints/handcuffs(bot)
	bot.update_handcuffed()
	brain.next_struggle_time = world.time + 1 MINUTES //the Resist button is its own test: here only the walk
	holder = stand_in(get_step(cuffed_at, WEST), "Officer Holt")
	holder.start_pulling(bot)
	held_since = world.time
	log_line("cuffed and taken by the arm at [cuffed_at.x],[cuffed_at.y]")

/datum/bot_scenario/blockers/cuffed_led/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!holder)
		return BOT_GYM_PENDING
	if(bot.pulledby != holder)
		fail_reason = "got out of the officer's hold, at [bot.x],[bot.y]"
		return BOT_GYM_FAIL
	if(get_turf(bot) != cuffed_at)
		fail_reason = "walked on in the officer's hold"
		return BOT_GYM_FAIL
	if(world.time - held_since >= 5 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/cuffed_led/release_run()
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	return ..()

/// In with another prisoner: the officer takes the new one past the tile just inside the door (bot_free_cell_turf(), security_patrol.dm).
/datum/bot_scenario/bm5sec/escort/shared_cell
	name = "brig: in with another prisoner, the new one is taken in past the tile inside the door"
	desc = "Every officer that took Jean Kovac to a cell somebody was already in walked to the free tile beside the locker, which was the one just inside the door: the prisoner a step behind was on the door's own tile, outside the cell, and booking them failed \"isn't inside Cell 2\". A cell with one prisoner at the back and the locker in the corner: the new prisoner must be booked inside."
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#BC..i..#",
		"####d####",
		"###...###",
		"###O.l###",
		"#########")
	var/mob/living/carbon/human/occupant

/datum/bot_scenario/bm5sec/escort/shared_cell/post_spawn()
	..()
	var/datum/bot_wanted/W = GLOB.bot_security_wanted[WEAKREF(prisoner)]
	W.crime = "Theft" //not in for violence: shared cells are for those (find_cell_to_share())
	occupant = stand_in(first_marker("O"), "Olly Occupant")
	timer.set_timer(10 MINUTES)
	timer.timer_start()
	GLOB.bot_brig_sentences[timer] = WEAKREF(occupant)

/datum/bot_scenario/bm5sec/escort/shared_cell/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't process them there"))
		fail_reason = "the prisoner was left on the door's tile, outside the cell"
		return BOT_GYM_FAIL
	if(bot_transcript_said("brig_prisoner succeeded") && (get_turf(prisoner) in bot_get_cell_interior(timer)))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/escort/shared_cell/check_at_the_end()
	fail_reason = "never booked the prisoner ([goal_attempts] walks)"
	return BOT_GYM_FAIL

/// Sat on a chair in its cuffs: the officer gets it up before taking it by the arm (grab_patient, goals/treat_patient.dm).
/datum/bot_scenario/bm5sec/escort/on_a_chair
	name = "brig: a cuffed prisoner sat on a chair is got up before being led off"
	desc = "Jean Kovac sat down on a chair in the Brig hall in its cuffs, and six officers in turn took it by the arm and walked off, the chair fixed down and it in it: \"let go of Jean Kovac: buckled to the chair\". The prisoner is sat on a chair outside an empty cell: the officer must get them up and into the cell."
	time_limit = 40 SECONDS

/datum/bot_scenario/bm5sec/escort/on_a_chair/post_spawn()
	..()
	var/obj/structure/chair/C = new(get_turf(prisoner))
	C.buckle_mob(prisoner, TRUE)

/datum/bot_scenario/bm5sec/escort/on_a_chair/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("brig_prisoner succeeded") && (get_turf(prisoner) in bot_get_cell_interior(timer)))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/escort/on_a_chair/check_at_the_end()
	fail_reason = "never got the prisoner off the chair and into the cell ([goal_attempts] walks)"
	return BOT_GYM_FAIL

/// A way of making something that went nowhere isn't planned on for the next dish (engine_ways_resting, goals/recipe_engine.dm cook_drive).
/datum/bot_scenario/kitchen/stocked/butter/way_rests
	name = "blockers: a cook whose butter went nowhere doesn't plan the next dish on the same butter"
	desc = "Sasha Brennan's grinder wouldn't make butter: Pig in a Blanket was given up on it, and Butter Biscuit was planned on the same grinder butter at once and given up twice in three seconds (Bot Shift blockers13 run10). In the butter kitchen the cook plans Buttered Toast; with the grinder's butter just given up, there must be no way to it."
	time_limit = 20 SECONDS

/datum/bot_scenario/kitchen/stocked/butter/way_rests/make_goal()
	return null

/datum/bot_scenario/kitchen/stocked/butter/way_rests/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_dish/dish = the_dish(dish_name)
	var/obj/structure/table/prep = brain.find_prep_table()
	if(!dish || !prep)
		fail_reason = "no dish or no prep table"
		return BOT_GYM_FAIL
	if(!brain.engine_next_action(dish, prep))
		fail_reason = "no way to Buttered Toast at all (the test isn't testing)"
		return BOT_GYM_FAIL
	if(!("engine_ways_resting" in brain.vars))
		fail_reason = "a way that went nowhere isn't remembered (engine_ways_resting)"
		return BOT_GYM_FAIL
	var/list/resting = list()
	for(var/datum/bot_way/W as anything in bot_ways_for(/obj/item/reagent_containers/food/snacks/butter))
		resting[W] = world.time + 5 MINUTES
	if(!length(resting))
		fail_reason = "no way to make butter known"
		return BOT_GYM_FAIL
	brain.vars["engine_ways_resting"] = resting
	var/datum/bot_cook_action/A = brain.engine_next_action(dish, prep)
	brain.vars["engine_ways_resting"] = null
	if(A)
		fail_reason = "planned Buttered Toast again with its butter given up: [A.desc]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A nearly full bag is cleared before the extractor puts the packets out (room_for_packets, goals/plant_breeding.dm).
/datum/bot_scenario/botany/bm2/keeps_best/full_bag
	name = "blockers: a botanist with a full bag clears it before taking seeds, not juggling the packets"
	desc = "Reese Tanaka's bag was full and both hands taken: each packet the extractor put out set the last one down for a moment (85 packet set-downs in three shifts of blockers13), and the bag was cleared on the way out. The same three trays with the bag and both pockets full of salt shakers, a table to clear them onto and a can in hand: no packet set down, and the best tray's seeds kept."
	layout = list(
		"###############",
		"#B...........t#",
		"#.H..H..H.....#",
		"#.............#",
		"#.N..Z..K..u..#",
		"###############")

/datum/bot_scenario/botany/bm2/keeps_best/full_bag/post_spawn()
	..()
	// Full to the last slot, so a packet won't go in it: a nearly full bag still took the packets, and the test passed without the fix.
	var/obj/item/storage/backpack = bot.get_item_by_slot(ITEM_SLOT_BACK)
	for(var/n in 1 to 40)
		var/obj/item/salt = new /obj/item/reagent_containers/food/condiment/saltshaker(bot)
		if(!SEND_SIGNAL(backpack, COMSIG_TRY_STORAGE_INSERT, salt, null, TRUE))
			qdel(salt)
			break
	bot.equip_to_slot_or_del(new /obj/item/reagent_containers/food/condiment/saltshaker(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/reagent_containers/food/condiment/saltshaker(bot), ITEM_SLOT_RPOCKET)
	bot.put_in_hands(new /obj/item/reagent_containers/food/drinks/soda_cans/cola(get_turf(bot)))

/datum/bot_scenario/botany/bm2/keeps_best/full_bag/botany_check()
	for(var/line in transcript)
		if(findtext(line, "seeds down for a moment"))
			fail_reason = "set a seed packet down to take the next: [line]"
			return BOT_GYM_FAIL
	return ..()

/// Time served on the Hippie map: out by the cell's trapdoor and its chute (goals/security_custody.dm leave_by_trapdoor), the user's
/// ruling of 2026-12-04, "Trapdoor, else escort".
/datum/bot_scenario/duty/trapdoor_release
	name = "brig: at time served a prisoner steps onto the cell's open trapdoor and rides the chute out"
	desc = "Every Hippie cell has a trapdoor on its timer, opening with the door when the sentence ends; its chute comes out in the hallway outside Security. A released traitor walked back into its cell, was shut in and tried for every firesuit on the station from in there, 98 times in 19.8 minutes (ev1204 run3, Alexis Byrne). A prisoner in a cell whose timer runs out, door and trapdoor opening together: it goes down the trapdoor and comes out of the chute."
	job = "Assistant"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#i...o..#",
		"###d#####",
		"###.Bq###",
		"###..l###",
		"#########")
	var/obj/machinery/door_timer/timer
	var/obj/machinery/disposal/trapdoor/trap
	var/obj/structure/disposaloutlet/outlet

/datum/bot_scenario/duty/trapdoor_release/setup()
	duty_type = text2path("/datum/bot_duty/leave_by_trapdoor") //by name: a build without the fix has no such duty
	var/id = "gymtrap[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new(first_marker("d"))
	door.dir = SOUTH
	door.id = id
	place("d", door)
	var/obj/structure/closet/secure_closet/brig/locker = new(first_marker("l"))
	locker.id = id
	place("l", locker)
	// The chute: a trunk under the trapdoor, a pipe up through the wall, and a trunk and outlet in the hall, as hippiestation.dmm has it
	var/turf/trap_turf = first_marker("q")
	var/obj/structure/disposalpipe/trunk/under = new(trap_turf)
	under.setDir(NORTH)
	under.dpdir = NORTH //worked out from dir at init, and init's dir was the default
	var/obj/structure/disposalpipe/segment/through = new(get_step(trap_turf, NORTH))
	through.setDir(NORTH)
	through.dpdir = NORTH | SOUTH
	var/turf/out_turf = first_marker("o")
	var/obj/structure/disposalpipe/trunk/out_trunk = new(out_turf)
	out_trunk.setDir(SOUTH)
	out_trunk.dpdir = SOUTH
	outlet = new(out_turf)
	outlet.setDir(EAST)
	outlet.target = get_ranged_target_turf(outlet, EAST, 10)
	place("o", outlet)
	trap = new(trap_turf)
	trap.id = id
	place("q", trap)
	timer = new(first_marker("i"))
	timer.id = id
	timer.targets = list(door, locker, trap)
	timer.stat &= ~BROKEN
	place("i", timer)

/datum/bot_scenario/duty/trapdoor_release/post_spawn()
	..()
	give_job_id()
	bot.equip_to_slot_or_del(new /obj/item/clothing/under/rank/prisoner(bot), ITEM_SLOT_ICLOTHING)
	timer.set_timer(3 SECONDS)
	timer.timer_start() //served the rest already: three seconds left

/datum/bot_scenario/duty/trapdoor_release/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(timer.timing)
		return BOT_GYM_PENDING
	var/turf/here = get_turf(bot)
	if(!isturf(bot.loc) || (here in bot_get_cell_interior(timer)))
		return BOT_GYM_PENDING
	if(!bot_transcript_said("out by the trapdoor"))
		fail_reason = "left the cell by its door, not the trapdoor, at [here.x],[here.y]"
		return BOT_GYM_FAIL
	if(get_dist(here, outlet) > 6)
		fail_reason = "down the trapdoor but not out of the chute: at [here.x],[here.y]"
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/duty/trapdoor_release/release_run()
	if(trap)
		GLOB.bot_open_trapdoors -= get_turf(trap)
	return ..()

/datum/bot_scenario/duty/trapdoor_release/things_back
	name = "brig: a prisoner doesn't wait out its time on the cell's trapdoor, and has its things back before it goes down it"
	desc = "An assistant stood on Cell 1's trapdoor as her time ran out, went down the chute the moment it opened with the locker just open, and was counted as having her things back: the PDA with her ID in it lay on the cell floor for the rest of the shift, and Hydroponics' doors stayed shut to her (Bot Shift ev1204 run1, Sasha Brennan). Put in the cell on the trapdoor, its ID in the cell locker, left to itself: off the trapdoor while it serves, its ID back out of the locker at time served, then down the chute."
	time_limit = 60 SECONDS
	var/obj/item/card/id/card

/datum/bot_scenario/duty/trapdoor_release/things_back/post_spawn()
	..()
	timer.set_timer(20 SECONDS)
	var/obj/structure/closet/secure_closet/brig/locker = first_placed("l")
	card = bot.wear_id
	if(card && locker)
		bot.temporarilyRemoveItemFromInventory(card, TRUE)
		card.forceMove(locker)
		bot_note_confiscated(bot, card, ITEM_SLOT_ID, locker)
	bot.forceMove(get_turf(trap)) //where the officer left it
	brain.gym_scripted = FALSE //its own duties: off the trapdoor, its things back at time served, then down it

/datum/bot_scenario/duty/trapdoor_release/things_back/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(timer.timing || !isturf(bot.loc))
		return BOT_GYM_PENDING
	var/turf/here = get_turf(bot)
	if(here in bot_get_cell_interior(timer))
		return BOT_GYM_PENDING
	if(QDELETED(card) || !(card in bot.GetAllContents()))
		fail_reason = "out of the cell at [here.x],[here.y] without its ID (left in [card?.loc])"
		return BOT_GYM_FAIL
	if(!bot_transcript_said("out by the trapdoor"))
		fail_reason = "left the cell by its door, not the trapdoor, at [here.x],[here.y]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift fin1205b run10, Corey Ishikawa: on his way into the Brig for his own prisoner, an officer walked into a colleague's prisoner,
/// cuffed and being led through the Holding Cell's doorway, three times in a twentieth of a second, and gave the walk up. Nobody pushes
/// past a prisoner being led (living.dm MobBump()), and they're on their way: the walk waits on them (escort_waits_on(), bot_movement.dm).
/datum/bot_scenario/blockers/escort_in_doorway
	name = "blockers: a prisoner being led through a doorway is waited on, not given up on"
	desc = "A one-wide doorway with a man in cuffs stood in it, held by somebody just past it. The bot walks to the far side through the doorway. After five seconds the two walk on out of the way. The bot waits on them in the doorway, and gets there without giving the walk up."
	max_goal_attempts = 1
	time_limit = 25 SECONDS
	layout = list(
		"###########",
		"#B........#",
		"#.........#",
		"#####p#####",
		"#....k....#",
		"#.........#",
		"#....G....#",
		"###########")
	var/mob/living/carbon/human/leader
	var/mob/living/carbon/human/prisoner
	var/steps_left = 3

/datum/bot_scenario/blockers/escort_in_doorway/post_spawn()
	prisoner = stand_in(first_marker("p"), "Pat Cuffed")
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	leader = stand_in(first_marker("k"), "Lee Escort")
	leader.start_pulling(prisoner)
	gym_after(5 SECONDS, CALLBACK(src, PROC_REF(walk_on)))

/// The two walk on east, out of the way, a step at a time
/datum/bot_scenario/blockers/escort_in_doorway/proc/walk_on()
	if(result != BOT_GYM_PENDING || QDELETED(leader) || steps_left-- <= 0)
		return
	log_line("the escort walks on")
	step(leader, EAST)
	gym_after(5, CALLBACK(src, PROC_REF(walk_on)))

/datum/bot_scenario/blockers/escort_in_doorway/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(prisoner.pulledby != leader && steps_left > 0)
		fail_reason = "setup: the prisoner isn't held"
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/gym_reach"))
		fail_reason = "gave the walk up at the prisoner in the doorway"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		if(!bot_transcript_said("waiting for them to pass"))
			fail_reason = "got there without meeting them in the doorway: the test's timing is off"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift night4 run2, Noel Abernathy: on its way to a call, a scientist met an officer leading a prisoner the other way in a one-wide
/// maintenance corridor. The officer waited for it to move ("Excuse me, coming through"), it waited for them to pass, and after ten seconds
/// it gave the call up. About 50 walks went that way in four batches. It backs down the corridor to the side passage now, and lets them by
/// (escort_traffic(), bot_movement.dm).
/datum/bot_scenario/blockers/escort_head_on
	name = "blockers: an officer leading a prisoner the other way down a one-wide corridor is let by, not given up on"
	desc = "A one-wide corridor with a side passage two tiles behind the bot. An officer leading a man in cuffs comes the other way, going on past the side passage. The bot backs to the side passage, steps in, lets them by, and goes on."
	max_goal_attempts = 1
	time_limit = 40 SECONDS
	layout = list(
		"#####################",
		"##############.######",
		"##############.######",
		"#G..po......B......K#",
		"#####################")
	var/mob/living/carbon/human/leader
	var/mob/living/carbon/human/prisoner
	var/bot_got_there = FALSE

/datum/bot_scenario/blockers/escort_head_on/post_spawn()
	prisoner = stand_in(first_marker("p"), "Pat Cuffed")
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	leader = second_bot(first_marker("o"), "Officer Oduya")
	leader.start_pulling(prisoner)
	var/datum/bot_goal/gym_reach/G = new
	G.target = first_marker("K")
	leader.bot_brain.assign_goal(G)

/datum/bot_scenario/blockers/escort_head_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(prisoner.pulledby != leader && get_turf(leader) != first_marker("K"))
		fail_reason = "the officer lost hold of the prisoner"
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/gym_reach"))
		fail_reason = "gave the walk up at the escort"
		return BOT_GYM_FAIL
	if(!bot_got_there)
		if(get_turf(bot) != first_marker("G"))
			return BOT_GYM_PENDING
		bot_got_there = TRUE
		if(!bot_transcript_said("stepping out of the way of"))
			fail_reason = "got there without meeting them: the test's timing is off"
			return BOT_GYM_FAIL
	// Past it, the officer stops in the corridor to give a prisoner in crit CPR, and gets to the far end after the bot's at its own (full gym, 2026-12-10)
	if(get_turf(leader) != first_marker("K"))
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/blockers/escort_head_on/on_timeout()
	fail_reason = bot_got_there ? "the officer didn't get past" : "never got where it was going"
	return BOT_GYM_FAIL

/// Bot Shift night4 run1, Robin Castellanos: an officer taking a dying prisoner to Medbay met another officer and his prisoner in a
/// maintenance corridor, and the two waited on each other till the one going to Medbay gave up. The prisoner died where they were left.
/// The one whose prisoner is down goes first (escort_gives_way(), bot_movement.dm).
/datum/bot_scenario/blockers/escort_head_on/both_leading
	name = "blockers: two officers leading prisoners meet in a one-wide corridor, and the one whose prisoner is down goes first"
	desc = "The bot leads a man in cuffs on his feet; the officer coming the other way drags one in cuffs who's down in crit. The bot gives way: it backs into the side passage, its prisoner with it, and goes on once they're past."
	layout = list(
		"#####################",
		"##############.######",
		"##############.######",
		"#G..po......Bq.....K#",
		"#####################")
	var/mob/living/carbon/human/mine

/datum/bot_scenario/blockers/escort_head_on/both_leading/post_spawn()
	..()
	prisoner.adjustBruteLoss(110) //down in crit, dragged (as brigged/crit_escort)
	prisoner.adjustOxyLoss(30)
	prisoner.updatehealth()
	mine = stand_in(first_marker("q"), "Quinn Cuffed")
	mine.handcuffed = new /obj/item/restraints/handcuffs(mine)
	mine.update_handcuffed()
	bot.start_pulling(mine)

/datum/bot_scenario/blockers/escort_head_on/both_leading/check()
	if(prisoner.stat == DEAD)
		fail_reason = "the prisoner in crit died on the way"
		return BOT_GYM_FAIL
	if(prisoner.stat == CONSCIOUS)
		fail_reason = "setup: the prisoner isn't down"
		return BOT_GYM_FAIL
	. = ..()
	if(. == BOT_GYM_PASS && bot.pulling != mine)
		fail_reason = "let go of its own prisoner"
		return BOT_GYM_FAIL

/// Bot Shift fin1205b run6, Parker Osei: shut in Hydroponics by a fire's firelocks, a roboticist took the firelock in the kitchen's counter
/// (a reinforced table between two windoors) for the way out. Nowhere beside it to stand and pry it from, the walk there was given up four
/// times running. A firelock counts only if it can be reached by hand from in here (firelock_shutting_me_in(), goals/acquire_tool.dm). A
/// direct check, with a plain firelock in a doorway for the other half (firelock_shut_in/plain).
/datum/bot_scenario/blockers/firelock_shut_in
	name = "blockers: shut in, a firelock in a counter between two windoors isn't taken for the way out"
	desc = "A room whose only way out is a counter: a reinforced table, a shut windoor on each side, a firelock down. Shut in, the bot doesn't take that firelock for one it could pry its way out through."
	time_limit = 10 SECONDS
	layout = list(
		"#######",
		"#.....#",
		"#..B..#",
		"#.....#",
		"###k###",
		"#.....#",
		"#######")
	/// The counter's windoors, or a plain doorway's firelock alone
	var/counter = TRUE

/datum/bot_scenario/blockers/firelock_shut_in/setup()
	var/turf/T = first_marker("k")
	if(counter)
		new /obj/structure/table/reinforced(T)
		for(var/side in list(NORTH, SOUTH))
			var/obj/machinery/door/window/W = new /obj/machinery/door/window/eastleft(T)
			W.setDir(side)
			W.req_access = list(ACCESS_CAPTAIN)
	var/obj/machinery/door/firedoor/F = place("k", new /obj/machinery/door/firedoor(T))
	F.close()

/datum/bot_scenario/blockers/firelock_shut_in/make_goal()
	return null

/datum/bot_scenario/blockers/firelock_shut_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/firedoor/F = first_placed("k")
	if(world.time < start_time + 2 SECONDS || F.operating)
		return BOT_GYM_PENDING //the firelock coming down
	if(!F.density)
		fail_reason = "setup: the firelock isn't down"
		return BOT_GYM_FAIL
	if(!brain.is_shut_in())
		fail_reason = "setup: not shut in"
		return BOT_GYM_FAIL
	var/obj/machinery/door/firedoor/found = brain.firelock_shutting_me_in()
	if(counter && found)
		fail_reason = "took the counter's firelock for the way out"
		return BOT_GYM_FAIL
	if(!counter && found != F)
		fail_reason = "didn't take the doorway's firelock for the way out"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blockers/firelock_shut_in/plain
	name = "blockers: shut in, a firelock down in a plain doorway is taken for the way out"
	desc = "As the counter, but the doorway holds only the firelock: that one is a way out to pry."
	counter = FALSE

/// Beepsky (tg's secbot) after somebody an officer has cuffed already lets them be. Its hunt stunned whoever it caught up with and never looked
/// at the cuffs, and while the officer led them off it stunned the prisoner 21 times in under a minute (Bot Shift night4 run1).
/datum/bot_scenario/blockers/beepsky_cuffed_target
	name = "blockers: Beepsky after somebody an officer has cuffed already, it lets them be"
	desc = "Beepsky is hunting somebody stood beside it who's in cuffs already. It goes back to its patrol without stunning them."
	time_limit = 8 SECONDS
	layout = list(
		"######",
		"#B.pk#",
		"######")
	var/mob/living/carbon/human/prisoner
	var/mob/living/simple_animal/bot/secbot/beepsky

/datum/bot_scenario/blockers/beepsky_cuffed_target/make_goal()
	return null

/datum/bot_scenario/blockers/beepsky_cuffed_target/post_spawn()
	prisoner = stand_in(first_marker("p"), "Cuffed Carl")
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	beepsky = new(first_marker("k"))
	beepsky.target = prisoner
	beepsky.mode = BOT_HUNT

/datum/bot_scenario/blockers/beepsky_cuffed_target/check()
	if(prisoner.IsParalyzed())
		fail_reason = "Beepsky stunned [prisoner] in cuffs"
		return BOT_GYM_FAIL
	if(world.time - start_time >= 5 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/beepsky_cuffed_target/release_run()
	if(!QDELETED(beepsky))
		qdel(beepsky)
	if(!QDELETED(prisoner))
		qdel(prisoner)
	return ..()

// ---------------------------------------------------------------------------------------------
// Inside a ring of field generators as they're switched on
// ---------------------------------------------------------------------------------------------

/// Bot Shift night6 run9, Bailey Rourke: a Chief Engineer switched on the last field generator of the tesla's ring, strolled to it and stopped
/// beside it on its line. The field came up round it there, it had no way anywhere, and it suffocated when its tank ran out 14 minutes later.
/datum/bot_scenario/blockers/field_ring_switched_on
	name = "blockers: inside a ring of field generators just switched on, it gets out and doesn't stop in the ring"
	desc = "Four field generators (Q) round the bot, all just switched on, the fields 15 seconds off. Nothing to do. It walks out of the ring before the fields come up, and never stands still on a generator's line or inside the ring."
	job = "Assistant"
	time_limit = 30 SECONDS
	layout = list(
		"###########",
		"#.........#",
		"#.Q.....Q.#",
		"#.........#",
		"#....B....#",
		"#.........#",
		"#.Q.....Q.#",
		"#.........#",
		"###########")
	var/list/gens = list()
	var/turf/last_spot
	var/still_for = 0
	/// When the fields are up and it has to be out of the ring
	var/fields_at = 20 SECONDS

/datum/bot_scenario/blockers/field_ring_switched_on/make_goal()
	return null

/datum/bot_scenario/blockers/field_ring_switched_on/post_spawn()
	brain.gym_scripted = FALSE
	for(var/turf/T as anything in markers["Q"])
		var/obj/machinery/field/generator/G = new(T)
		G.anchored = TRUE
		G.state = 2 //welded down
		G.power = 500 //enough to hold the fields up past the end of the test
		G.turn_on()
		gens += G

/// Whether T is on the ring of generators or inside it: between their rows and their columns, the edges counted.
/datum/bot_scenario/blockers/field_ring_switched_on/proc/in_ring(turf/T)
	var/low_x = INFINITY
	var/high_x = -INFINITY
	var/low_y = INFINITY
	var/high_y = -INFINITY
	for(var/turf/Q as anything in markers["Q"])
		low_x = min(low_x, Q.x)
		high_x = max(high_x, Q.x)
		low_y = min(low_y, Q.y)
		high_y = max(high_y, Q.y)
	return T && T.x >= low_x && T.x <= high_x && T.y >= low_y && T.y <= high_y

/datum/bot_scenario/blockers/field_ring_switched_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.first_look_at)
		return BOT_GYM_PENDING
	var/turf/here = get_turf(bot)
	if(in_ring(here))
		still_for = (here == last_spot) ? still_for + 1 : 0
		if(still_for >= 2)
			fail_reason = "stood still in the ring at [bot_coord(here)] for 2 s"
			return BOT_GYM_FAIL
	else
		still_for = 0
	last_spot = here
	// The fields come up 15 s after the generators are switched on
	if(world.time - start_time >= fields_at)
		if(in_ring(here))
			fail_reason = "shut in the ring when the fields came up, at [bot_coord(here)]"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift night10b run1, Jude Marlowe: an engineer switched on one side of the singularity's ring and strolled to the line between two
/// generators on the other side that were still off. Another engineer switched those on and the field came up on it.
/datum/bot_scenario/blockers/field_ring_switched_on/half_on
	name = "blockers: inside a ring of field generators with one side on, it gets out before the other side comes on"
	desc = "The same ring, only the west two generators on. Six seconds in the east two are switched on as well. It never stands still inside the ring or on a line, the off ones' too, and it's out when the fields come up."
	time_limit = 35 SECONDS
	fields_at = 26 SECONDS
	var/switched = FALSE

/datum/bot_scenario/blockers/field_ring_switched_on/half_on/post_spawn()
	..()
	var/low_x = INFINITY
	for(var/obj/machinery/field/generator/G as anything in gens)
		low_x = min(low_x, G.x)
	for(var/obj/machinery/field/generator/G as anything in gens)
		if(G.x != low_x)
			G.turn_off()

/datum/bot_scenario/blockers/field_ring_switched_on/half_on/check()
	if(!switched && world.time - start_time >= 6 SECONDS)
		switched = TRUE
		for(var/obj/machinery/field/generator/G as anything in gens)
			if(!G.active)
				G.turn_on()
	return ..()

/datum/bot_scenario/blockers/field_ring_switched_on/release_run()
	for(var/obj/machinery/field/generator/G as anything in gens)
		if(!QDELETED(G))
			qdel(G)
	gens.Cut()
	return ..()

/// Bot Shift n1213e run6, Vic Sorrento: shut in Art Supply Storage by an easel with something behind it, it shoved the easel 30 times in
/// 3 minutes and it never moved.
/datum/bot_scenario/blockers/easel_wont_budge
	name = "blockers: an easel that won't move with a closet behind it isn't shoved at over and over"
	desc = "Shut in a two-tile pocket by an easel, a closet right behind it. It may try a shove, sees it won't go, and leaves it for a while: no more than two shoves in 20 seconds."
	job = "Assistant"
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B.EC.#",
		"#######")

/datum/bot_scenario/blockers/easel_wont_budge/setup()
	new /obj/structure/easel(first_marker("E"))
	new /obj/structure/closet(first_marker("C"))

/datum/bot_scenario/blockers/easel_wont_budge/post_spawn()
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE

/datum/bot_scenario/blockers/easel_wont_budge/make_goal()
	return null

/datum/bot_scenario/blockers/easel_wont_budge/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	brain.next_shut_in_look = 0 //Vic looked every few seconds, not once a minute
	brain.next_let_out_call = 0
	var/shoves = 0
	for(var/line in transcript)
		if(findtext("[line]", "shoving the easel"))
			shoves++
	if(shoves > 2)
		fail_reason = "shoved the easel [shoves] times"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/easel_wont_budge/on_timeout()
	return BOT_GYM_PASS

/// 2026-12-14 ruling: an old hand keeps a ruin's airlocks shut so the air in there doesn't get out, prying a dead one open and pulling it
/// shut again behind it with the crowbar.
/datum/bot_scenario/blockers/ruin_airlock_shut_behind
	name = "ruins: an old hand pries a dead airlock open and pulls it shut again behind it"
	desc = "A robust-skill bot with a crowbar in its pocket, off the station, a dead airlock between it and where it's going. It pries the airlock, goes through, and shuts it again behind it."
	job = "Station Engineer"
	time_limit = 30 SECONDS
	layout = list(
		"#########",
		"#B..D..T#",
		"#########")
	var/skill = 0.7
	var/obj/machinery/door/airlock/door
	var/through = FALSE

/datum/bot_scenario/blockers/ruin_airlock_shut_behind/setup()
	door = first_placed("D")
	door.secondsMainPowerLost = 9999
	door.secondsBackupPowerLost = 9999
	door.safety_mode = FALSE

/datum/bot_scenario/blockers/ruin_airlock_shut_behind/post_spawn()
	brain.skill = skill
	qdel(bot.r_store)
	bot.equip_to_slot_or_del(new /obj/item/crowbar(bot), ITEM_SLOT_RPOCKET)
	if(door.hasPower() || !istype(bot.r_store, /obj/item/crowbar))
		fail_reason = "the test isn't testing: the door has power or no crowbar"

/datum/bot_scenario/blockers/ruin_airlock_shut_behind/make_goal()
	return new /datum/bot_goal/travel_to(first_marker("T"), "going over there")

/datum/bot_scenario/blockers/ruin_airlock_shut_behind/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(bot.x > door.x)
		through = TRUE
	if(through && door.density && bot.x > door.x + 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/ruin_airlock_shut_behind/on_timeout()
	fail_reason = through ? "got through and left [door] [door.density ? "shut" : "open"]" : "never got through [door]"
	return BOT_GYM_FAIL

/datum/bot_scenario/blockers/ruin_airlock_shut_behind/novice
	name = "ruins: a new hand pries a dead airlock open and goes through, and doesn't think to shut it"
	desc = "As before with an ordinary player's skill. It gets through the same way, and leaves the airlock open behind it."
	skill = 0.3

/datum/bot_scenario/blockers/ruin_airlock_shut_behind/novice/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("T")) <= 1)
		if(door.density)
			fail_reason = "shut [door] behind it"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING
