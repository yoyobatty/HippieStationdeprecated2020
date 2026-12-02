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

// ---------------------------------------------------------------------------------------------
// Air alarms it can't get to (bm5_ev1 run3, Ash Kowalski: 18 give-ups on two alarms)
// ---------------------------------------------------------------------------------------------

/// An air alarm that always reads severe, whatever the room's air is (the real one works its level out from the room's gas every tick).
/obj/machinery/airalarm/gym_severe

/obj/machinery/airalarm/gym_severe/process()
	danger_level = 2

/datum/bot_scenario/alarm_out_of_reach
	name = "atmos: an air alarm it can't walk to is left alone for a while, not gone for again"
	desc = "A room's alarm reads severe but sits behind a window with no way in. The engineer gives that goal up once; the next look for an alarm to answer doesn't offer the same one again."
	job = "Atmospheric Technician"
	layout = list(
		"###########",
		"#B..w.a...#",
		"###########")
	time_limit = 25 SECONDS
	var/gave_up_at = 0

/datum/bot_scenario/alarm_out_of_reach/setup()
	for(var/turf/T in markers["a"])
		place("a", new /obj/machinery/airalarm/gym_severe(T))

/datum/bot_scenario/alarm_out_of_reach/make_goal()
	return new /datum/bot_goal/clean_contamination()

/datum/bot_scenario/alarm_out_of_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("giving up on /datum/bot_goal/clean_contamination"))
		return BOT_GYM_PENDING
	if(!gave_up_at)
		gave_up_at = world.time
	if(world.time < gave_up_at + 1 SECONDS) //the give-up is logged a moment before it's put by
		return BOT_GYM_PENDING
	// Other arenas' alarms are on the same level and read severe too: it's this one that mustn't be offered again
	if(bot.bot_brain.find_contaminated_air_alarm() == first_placed("a"))
		fail_reason = "the next look for an alarm to answer offers the one it couldn't get to"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The same for what was knocked out of its hand (try_recover_knocked_item(), bot_reflexes.dm): it walked for it again at every look for 30 s.
/datum/bot_scenario/knocked_item_out_of_reach
	name = "reflexes: what was knocked out of its hand and landed where it can't walk is left, not tried for every second"
	desc = "A gun lands across a window, in view, with no way to it. The first try finds no path and the bot lets it lie."
	job = "Assistant"
	layout = list(
		"#########",
		"#B.wi...#",
		"#########")
	time_limit = 20 SECONDS
	var/looks = 0
	var/walks_started = 0

/datum/bot_scenario/knocked_item_out_of_reach/post_spawn()
	var/obj/item/gun/energy/laser/gun = new(first_marker("i"))
	LAZYADD(bot.bot_brain.knocked_away, WEAKREF(gun))
	bot.bot_brain.knocked_away_at = world.time

/datum/bot_scenario/knocked_item_out_of_reach/make_goal()
	return null

/datum/bot_scenario/knocked_item_out_of_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.bot_brain.try_recover_knocked_item())
		walks_started++
	if(++looks < 5)
		return BOT_GYM_PENDING
	if(walks_started > 1)
		fail_reason = "went for what it couldn't reach [walks_started] times in [looks] looks"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Breaking out: a weapon it can see and can't get to (bm5_ev1 run8, Riley Osei, 73 tries in 130 s)
// ---------------------------------------------------------------------------------------------

/// Shut in with a window between it and a fire axe it can see. Setting off for the axe is setting off through the window, which wants the axe.
/datum/bot_scenario/breach_weapon_beyond_the_window
	name = "breach: a weapon lying beyond the only window isn't fetched, the way to it is the window"
	desc = "In an emergency with nothing to break the window with, and an axe in view on the far side of it. It doesn't set off for the axe."
	job = "Assistant"
	layout = list(
		"###########",
		"#B..w.i..G#",
		"###########")
	time_limit = 8 SECONDS
	urgency_override = BOT_URGENCY_EMERGENCY

/datum/bot_scenario/breach_weapon_beyond_the_window/post_spawn()
	new /obj/item/twohanded/fireaxe(first_marker("i"))

/datum/bot_scenario/breach_weapon_beyond_the_window/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("tiles away to break through") || bot_transcript_said("fetching the fire axe"))
		fail_reason = "set off for a weapon on the far side of the window"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/breach_weapon_beyond_the_window/on_timeout()
	return BOT_GYM_PASS //nothing fetched in the whole time: check() would have failed it

// ---------------------------------------------------------------------------------------------
// A stuck MULE in the way (bm5_ev1 run12: three bots stood 70-150 s at one)
// ---------------------------------------------------------------------------------------------

/// A MULE that's blocked or has no route isn't going to move: the way to the goal goes round it, as a person walks round a stuck cart.
/datum/bot_scenario/blocked_mule_in_the_way
	name = "mule: a blocked MULEbot in a hall is walked round, not walked into"
	desc = "A MULE stopped in the line between the bot and its goal, in the state of one that can't get on (blocked), with room to go round. The route doesn't go through it."
	job = "Assistant"
	layout = list(
		"###########",
		"#B...m...G#",
		"#.........#",
		"###########")
	time_limit = 8 SECONDS
	var/mob/living/simple_animal/bot/mulebot/cart

/datum/bot_scenario/blocked_mule_in_the_way/post_spawn()
	cart = new(first_marker("m"))

/datum/bot_scenario/blocked_mule_in_the_way/make_goal()
	return null

/datum/bot_scenario/blocked_mule_in_the_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Its own mode is kept as a stuck one's each time it's looked at: a MULE with nowhere to go works its own mode out as it likes
	cart.on = TRUE
	cart.mode = BOT_BLOCKED
	var/datum/bot_brain/brain = bot.bot_brain
	var/list/route = brain.try_path_to_no_climb(first_marker("G"), brain.route_card())
	if(!length(route))
		fail_reason = "no route at all, with room to go round"
		return BOT_GYM_FAIL
	if(get_turf(cart) in route)
		fail_reason = "the route goes through the blocked MULE"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blocked_mule_in_the_way/release_run()
	qdel(cart)

// ---------------------------------------------------------------------------------------------
// Two people walking towards each other in a hall (bm5_ev1 run8: 1,600 bumps a shift, a sorry for a quarter of them)
// ---------------------------------------------------------------------------------------------

/// Walking into somebody who's walking on themselves swaps places on help intent, as it does for people. The one walked into was being asked
/// to step aside instead (walked_into_by(), bot_chatter.dm), which stops it and has it say sorry.
/datum/bot_scenario/two_walkers_meet_in_a_corridor
	name = "corridor: two bots walking towards each other pass without either being asked to step aside"
	desc = "A one-wide corridor, one bot walking east and one west. They meet in the middle and swap places; neither is asked to make way."
	job = "Assistant"
	layout = list(
		"###########",
		"#B.......e#",
		"###########")
	time_limit = 20 SECONDS
	var/mob/living/carbon/human/other
	var/turf/start_of_other

/datum/bot_scenario/two_walkers_meet_in_a_corridor/post_spawn()
	start_of_other = first_marker("e")
	other = second_bot(start_of_other, "Mo Pell")
	other.bot_brain.assign_goal(new /datum/bot_goal/walk_up_to(get_turf(bot)))
	..()

/datum/bot_scenario/two_walkers_meet_in_a_corridor/make_goal()
	return new /datum/bot_goal/walk_up_to(start_of_other)

/datum/bot_scenario/two_walkers_meet_in_a_corridor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.bot_brain.last_made_way || other.bot_brain.last_made_way)
		fail_reason = "one of them was asked to step aside for the other"
		return BOT_GYM_FAIL
	// Past each other: the bot's the far side of where the other was
	return bot.x > other.x ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/two_walkers_meet_in_a_corridor/release_run()
	qdel(other)

// ---------------------------------------------------------------------------------------------
// A locked air alarm (the alarm's panel is locked until an ID it's set for unlocks it)
// ---------------------------------------------------------------------------------------------

/// A locked alarm and an ID that isn't its own: a player can't touch the panel. The bot said nothing and set the mode through the lock.
/datum/bot_scenario/locked_alarm_wrong_id
	name = "atmos: a locked air alarm its ID doesn't open is left alone, and Engineering is told once"
	desc = "A Station Engineer, whose card isn't Atmospherics', sent to a severe alarm that's locked. It can't unlock it, so it doesn't change the mode; it radios Engineering that the alarm is locked."
	job = "Station Engineer"
	layout = list(
		"###########",
		"#B..a.....#",
		"#.......e.#",
		"###########")
	time_limit = 15 SECONDS
	var/mob/living/carbon/human/colleague

/datum/bot_scenario/locked_alarm_wrong_id/setup()
	for(var/turf/T in markers["a"])
		place("a", new /obj/machinery/airalarm/gym_severe(T))

/datum/bot_scenario/locked_alarm_wrong_id/post_spawn()
	give_job_id(list(ACCESS_ENGINE))
	brain.gym_scripted = FALSE //it speaks on the radio, as bots in the other asking scenarios do
	colleague = second_bot(first_marker("e"), "Pat Engineer")
	colleague.mind.assigned_role = "Station Engineer"

/datum/bot_scenario/locked_alarm_wrong_id/make_goal()
	return new /datum/bot_goal/clean_contamination()

/datum/bot_scenario/locked_alarm_wrong_id/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/airalarm/AA = first_placed("a")
	if(AA.mode == 8) //AALARM_MODE_CONTAMINATED
		fail_reason = "set the mode on a locked alarm its ID doesn't open"
		return BOT_GYM_FAIL
	if(bot_transcript_said("is locked and my ID doesn't open it"))
		return bot_transcript_said("called for a engineer") ? BOT_GYM_PASS : BOT_GYM_PENDING
	return BOT_GYM_PENDING

/datum/bot_scenario/locked_alarm_wrong_id/release_run()
	qdel(colleague)

/// The right ID: it unlocks the panel, sets the mode, and locks it again as it found it.
/datum/bot_scenario/locked_alarm_right_id
	name = "atmos: a locked air alarm its ID opens is unlocked, set, and locked again"
	desc = "An Atmospheric Technician sent to a severe alarm that's locked. Its card opens it: the mode is changed and the panel locked behind it."
	job = "Atmospheric Technician"
	layout = list(
		"###########",
		"#B..a.....#",
		"###########")
	time_limit = 15 SECONDS

/datum/bot_scenario/locked_alarm_right_id/setup()
	for(var/turf/T in markers["a"])
		place("a", new /obj/machinery/airalarm/gym_severe(T))

/datum/bot_scenario/locked_alarm_right_id/post_spawn()
	give_job_id(list(ACCESS_ATMOSPHERICS))

/datum/bot_scenario/locked_alarm_right_id/make_goal()
	return new /datum/bot_goal/clean_contamination()

/datum/bot_scenario/locked_alarm_right_id/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/airalarm/AA = first_placed("a")
	if(AA.mode != 8) //AALARM_MODE_CONTAMINATED
		return BOT_GYM_PENDING
	if(!bot_transcript_said("unlocked"))
		fail_reason = "set the mode without unlocking the panel with its ID"
		return BOT_GYM_FAIL
	return AA.locked ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Between jobs: what a tider took up for its spree, and what it says about what it's after (social agent's leads, 2026-12-01)
// ---------------------------------------------------------------------------------------------

/// A tider took up a toolbox for its spree, and tidy_hands() left it on a table before the spree's goal was assigned.
/datum/bot_scenario/tider_keeps_the_toolbox_it_armed_with
	name = "hands: a tider whose spree is due keeps the toolbox it took up, and doesn't leave it on a table"
	desc = "A greytider with a toolbox in hand, no job for it (a non-engineer) and its next spree due, between goals with a table beside it. It doesn't set it down."
	job = "Assistant"
	layout = list(
		"###########",
		"#Bt.......#",
		"###########")
	kit_hands = list(/obj/item/storage/toolbox/mechanical)
	time_limit = 12 SECONDS

/datum/bot_scenario/tider_keeps_the_toolbox_it_armed_with/post_spawn()
	brain.greytider = TRUE
	brain.next_mischief_time = world.time
	brain.gym_tidies_hands = TRUE

/datum/bot_scenario/tider_keeps_the_toolbox_it_armed_with/make_goal()
	return null

/datum/bot_scenario/tider_keeps_the_toolbox_it_armed_with/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!(locate(/obj/item/storage/toolbox) in bot.held_items))
		fail_reason = "the toolbox was put away or set down before the spree"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/tider_keeps_the_toolbox_it_armed_with/on_timeout()
	return BOT_GYM_PASS

/// A change of what it's after cleared the cooldown on speaking about it, so each change had its line: and in a bad shift everybody said the
/// same careful line over and over. Once for each pursuit, and the cooldown stands.
/datum/bot_scenario/pursuit_line_once_per_cooldown
	name = "chat: it says what it's after once, and a change of pursuit inside the cooldown is a quiet one"
	desc = "A very sociable bot changes pursuit twice in a few seconds. It speaks for the first, which starts the cooldown; the second doesn't clear it."
	job = "Assistant"
	layout = list(
		"#######",
		"#B...G#",
		"#######")
	time_limit = 8 SECONDS
	var/said_at

/datum/bot_scenario/pursuit_line_once_per_cooldown/post_spawn()
	brain.sociability = 2 //certain to speak at a change
	brain.next_pursuit_mention = 0

/datum/bot_scenario/pursuit_line_once_per_cooldown/make_goal()
	return null

/datum/bot_scenario/pursuit_line_once_per_cooldown/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(isnull(said_at))
		brain.set_pursuit(BOT_PURSUIT_UPKEEP, 15 MINUTES, "a gym test")
		said_at = brain.next_pursuit_mention
		if(said_at <= world.time)
			fail_reason = "didn't speak at the first change at all"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	brain.set_pursuit(BOT_PURSUIT_SOCIAL, 15 MINUTES, "a gym test, again")
	if(brain.next_pursuit_mention != said_at)
		fail_reason = "spoke again at the next change of pursuit, inside the cooldown"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Magboots: a route query only looks (goals/gear_up_eva.dm can_path_through_space())
// ---------------------------------------------------------------------------------------------

/// can_path_through_space() flipped the pulse of the magboots on its feet whenever they didn't match the surroundings: an instant click from
/// inside a route search, asked by a dozen callers a tick. Now it only looks, and the walk flips them a beat before the step off the floor.
/datum/bot_scenario/magboots_route_query_only_looks
	name = "eva: a route query leaves its magboots alone; the walk switches them on before it steps out into space"
	desc = "A Chief Engineer, suited, with a jetpack on and magboots with the pulse off, stood next to open space, with the way on across it. Asking where it can route doesn't switch its boots on (that was a click inside the query); it walks, switches them on a beat before the first step out, and gets across."
	job = "Chief Engineer"
	layout = list(
		"#############",
		"#Bxxxx....G##",
		"#############")
	time_limit = 40 SECONDS
	var/obj/item/clothing/shoes/magboots/boots
	var/queried_pulse
	var/been_out = FALSE

/datum/bot_scenario/magboots_route_query_only_looks/setup()
	for(var/turf/T in markers["x"])
		T.ChangeTurf(/turf/open/space/basic)

/datum/bot_scenario/magboots_route_query_only_looks/post_spawn()
	qdel(bot.back)
	qdel(bot.head)
	qdel(bot.shoes)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space(bot), ITEM_SLOT_HEAD)
	qdel(bot.wear_mask)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/oxygen(bot), ITEM_SLOT_SUITSTORE)
	boots = new(bot)
	bot.equip_to_slot_or_del(boots, ITEM_SLOT_FEET)
	var/obj/item/tank/jetpack/J = new /obj/item/tank/jetpack/carbondioxide(bot)
	bot.equip_to_slot_or_del(J, ITEM_SLOT_BACK)
	J.turn_on(bot)
	boots.magpulse = FALSE
	// The query the walk's route search makes, asked once by hand: with the boots dressed on and mismatched, that's the moment the old one clicked them
	var/can_cross = brain.can_path_through_space()
	queried_pulse = boots.magpulse
	if(!can_cross)
		fail_reason = "the test isn't testing: not fit to cross space as dressed"

/datum/bot_scenario/magboots_route_query_only_looks/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/magboots_route_query_only_looks/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(fail_reason)
		return BOT_GYM_FAIL
	if(queried_pulse)
		fail_reason = "a route query switched its magboots on"
		return BOT_GYM_FAIL
	if(isspaceturf(get_turf(bot)))
		been_out = TRUE
		if(!boots.magpulse)
			fail_reason = "out on open space with the pulse still off"
			return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		if(!been_out)
			fail_reason = "reached the far side without going through the space"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING
