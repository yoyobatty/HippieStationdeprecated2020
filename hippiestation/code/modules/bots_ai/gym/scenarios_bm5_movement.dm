// Bot gym scenarios from the 2026-12-01 bot review, area "movement": movement, pathing, doors, items in hand, hazards, air and self-care.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Doors: the key in the other hand (bm5_ev1 run9, Wren Gallagher, 912 s on one tile)
// ---------------------------------------------------------------------------------------------

/// A door asks the active hand and the worn ID, and route_card() plans by either hand. A traitor with a gun in its active hand and the
/// Captain's PDA in the other planned through the Head of Security's door by the PDA, clicked the door, and gave goal after goal up at it.
/datum/bot_scenario/card_in_the_other_hand
	name = "doors: the card that opens it is in the other hand, so it swaps hands"
	desc = "A door that wants Head of Security access, an ID with it in the bot's inactive hand and a toolbox in the active one. A person swaps hands and walks through; the bot used to click the door with the box and give up."
	job = "Assistant"
	layout = list(
		"###########",
		"#B...D...G#",
		"###########")
	time_limit = 30 SECONDS

/datum/bot_scenario/card_in_the_other_hand/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_HOS)
	A.req_one_access = null

/datum/bot_scenario/card_in_the_other_hand/post_spawn()
	var/obj/item/card/id/key = new(bot)
	key.access = list(ACCESS_HOS)
	key.registered_name = "Cap Tain"
	bot.put_in_hand(key, bot.get_inactive_hand_index())
	bot.put_in_active_hand(new /obj/item/storage/toolbox/mechanical(bot))

/datum/bot_scenario/card_in_the_other_hand/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// handle_blocker_failure() puts a door it gave up on in failed_blockers for a few minutes, and only the break-in search went by it: the
/// ordinary route search planned the next goal's walk through the same door, so a bot shut in behind one failed a goal every tenth of a second.
/datum/bot_scenario/door_it_gave_up_on
	name = "doors: a door it has just given up on isn't planned through"
	desc = "The bot's ID opens the door, but it has put the door by (failed_blockers) after failing at it. Its next route search finds no way through it, rather than sending it back to the same door."
	job = "Assistant"
	layout = list(
		"###########",
		"#B...D...G#",
		"###########")
	time_limit = 10 SECONDS

/datum/bot_scenario/door_it_gave_up_on/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_HOS)
	A.req_one_access = null

/datum/bot_scenario/door_it_gave_up_on/post_spawn()
	give_job_id(list(ACCESS_HOS))
	LAZYSET(bot.bot_brain.failed_blockers, first_placed("D"), world.time + 5 MINUTES)

/datum/bot_scenario/door_it_gave_up_on/make_goal()
	return null

/datum/bot_scenario/door_it_gave_up_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_brain/brain = bot.bot_brain
	var/list/route = brain.try_path_to_no_climb(first_marker("G"), brain.route_card())
	if(length(route))
		fail_reason = "planned a route of [length(route)] tiles through the door it had given up on"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Items: what it set down and can't get back to (bm5_ev1 run8, Jean Kovac)
// ---------------------------------------------------------------------------------------------

/// A bot with no ID, shut in a storage room, set a hard cider down on the far side of the door and then tried to go back for it 354 times in
/// 30 s of wall time: go_back_for_set_down() started the walk again at every look, and each walk ended at once with "no path".
/datum/bot_scenario/set_down_out_of_reach
	name = "items: what it set down and can't walk back to is left, not tried for every second"
	desc = "Something set down for a moment on the other side of a window, in view and no way to it. The first try finds no path; a person doesn't keep trying, and the bot stops going back for it."
	job = "Assistant"
	layout = list(
		"#########",
		"#B..w.i.#",
		"#########")
	time_limit = 20 SECONDS
	var/looks = 0
	var/walks_started = 0

/datum/bot_scenario/set_down_out_of_reach/post_spawn()
	var/obj/item/reagent_containers/food/drinks/bottle/cider = new(first_marker("i"))
	cider.name = "hard cider"
	LAZYADD(bot.bot_brain.set_down_items, cider)

/datum/bot_scenario/set_down_out_of_reach/make_goal()
	return null

/datum/bot_scenario/set_down_out_of_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Five looks, as process() makes them between jobs, each asking whether there's something to go back for
	if(bot.bot_brain.go_back_for_set_down())
		walks_started++
	if(++looks < 5)
		return BOT_GYM_PENDING
	if(walks_started > 1)
		fail_reason = "went after what it couldn't reach [walks_started] times in [looks] looks"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
