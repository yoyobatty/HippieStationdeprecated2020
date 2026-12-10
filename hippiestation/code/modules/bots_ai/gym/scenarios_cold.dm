// Bot Gym scenarios for cold air (bot_cold.dm).

/datum/bot_scenario/cold_room_trip
	name = "cold room: fetches the meat from the kitchen's cold room"
	desc = "Past the door the air is the kitchen cold room's, -80 C and otherwise fine, and there's a slab of meat at the far end. A cook goes in for it, the way a cook does."
	job = "Cook"
	layout = list(
		"##########",
		"#B...D..G#",
		"##########")
	time_limit = 30 SECONDS

/datum/bot_scenario/cold_room_trip/setup()
	var/turf/door = first_marker("D")
	for(var/turf/open/floor/F in range(10, door))
		if(F.x > door.x && F.y == door.y && get_area(F) == arena_area)
			F.air.parse_gas_string(KITCHEN_COLDROOM_ATMOS)
			F.update_visuals()
			SSair.add_to_active(F)
	place("m", new /obj/item/reagent_containers/food/snacks/meat/slab(first_marker("G")))

/datum/bot_scenario/cold_room_trip/make_goal()
	var/obj/item/meat = first_placed("m")
	return (QDELETED(meat) || !isturf(meat.loc)) ? null : new /datum/bot_goal/take_item/exact(meat)

/datum/bot_scenario/cold_room_trip/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/meat = first_placed("m")
	return (!QDELETED(meat) && (meat in bot.GetAllContents())) ? BOT_GYM_PASS : BOT_GYM_PENDING

/area/bot_gym/cold_room
	name = "Bot Gym Cold Room"

/// Bot Shift night4 run2, Drew Halvorsen: a cook in and out of the cold room for a recipe got cold through and got out, and the room was
/// barred to it for three minutes, as a room with no air is. Every dish after wanted something from in there and was given up. Letters:
/// k cold room floor, G the meat.
/datum/bot_scenario/cold_room_trip/warmed_up
	name = "cold room: a cook that got out chilled goes back in for the meat once it's warm"
	desc = "The cold room is a room of its own here. The cook starts outside it chilled through, with the room barred to it as getting out of it leaves it (get_out_of_bad_air()). Once it's warm again it's sent for the meat at the far end, and it goes back in for it."
	layout = list(
		"############",
		"#B....DkkkG#",
		"############")
	time_limit = 90 SECONDS
	var/area/bot_gym/cold_room/room
	var/sent = FALSE

/datum/bot_scenario/cold_room_trip/warmed_up/setup()
	..()
	room = new
	for(var/turf/T as anything in markers["k"] + markers["G"])
		var/area/old_area = T.loc
		old_area.contents -= T
		room.contents += T
		T.change_area(old_area, room)

/// A Bot Gym bot between errands doesn't see to its own air (bot_brain.dm), so the getting out is set up as it leaves things
/datum/bot_scenario/cold_room_trip/warmed_up/post_spawn()
	bot.bodytemperature = 250
	brain.bad_air_area = room
	LAZYSET(brain.bad_air_areas, room, world.time + 3 MINUTES)

/// Sent for the meat once it's out and warm again
/datum/bot_scenario/cold_room_trip/warmed_up/issue_goal()
	if(!sent && bot.bodytemperature < 285)
		return
	if(!sent)
		sent = TRUE
		log_line("warm again ([round(bot.bodytemperature)] K), sent for the meat")
	..()

/datum/bot_scenario/cold_room_trip/warmed_up/on_timeout()
	fail_reason = sent ? "never got the meat" : "never warmed up"
	return BOT_GYM_FAIL

/// Bot Shift night5 run9: the station's air went to 258 K, two under the lungs' first cold level and otherwise fine. Bots put their masks on
/// and opened their tanks, then dropped their work to find air anyway, and gave up 118 trips for it in one shift.
/datum/bot_scenario/cold_station
	name = "cold room: air a little too cold all over, it gets on with its work on its tank"
	desc = "The whole arena's air is 258 K and otherwise fine. The bot has a breath mask and an emergency tank, and walks up and down the corridor for 50 seconds. It puts the mask on and opens the tank, and never drops the walk to go and find air."
	job = "Assistant"
	layout = list(
		"######################",
		"#B..................G#",
		"######################")
	kit_backpack = list(/obj/item/clothing/mask/breath, /obj/item/tank/internals/emergency_oxygen)
	time_limit = 50 SECONDS
	max_goal_attempts = 30
	var/turf/start
	var/to_far_end = FALSE
	var/list/chilled = list()

/datum/bot_scenario/cold_station/setup()
	for(var/turf/open/floor/F in range(22, first_marker("G")))
		if(get_area(F) == arena_area)
			F.air.temperature = 258
			F.update_visuals()
			chilled += F

/// Off the script, so it sees to its own air as it would on the station
/datum/bot_scenario/cold_station/post_spawn()
	start = get_turf(bot)
	brain.gym_scripted = FALSE

/datum/bot_scenario/cold_station/make_goal()
	to_far_end = !to_far_end
	return new /datum/bot_goal/walk_up_to(to_far_end ? first_marker("G") : start)

/datum/bot_scenario/cold_station/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't breathe here"))
		fail_reason = "dropped its work to get out of the cold"
		return BOT_GYM_FAIL
	// Kept at 258 K. In one copy of a dozen the corridor crept up past 260 K, the lungs' cold level, and the bot shut its valve as it should.
	for(var/turf/open/floor/F as anything in chilled)
		if(F.air.temperature > 258)
			F.air.temperature = 258
	return BOT_GYM_PENDING

/datum/bot_scenario/cold_station/on_timeout()
	var/turf/open/here = get_turf(bot)
	log_line("[bot.internal ? "on its tank" : "not on its tank"], [round(bot.bodytemperature)] K, the air [round(here.air.temperature, 0.1)] K")
	if(bot.internal && bot.bodytemperature >= BODYTEMP_COLD_DAMAGE_LIMIT)
		return BOT_GYM_PASS
	fail_reason = bot.internal ? "got cold through" : "never opened its tank"
	return BOT_GYM_FAIL
