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

/// Batch assess2 run1: Atmos Techs in sight of an alarm reading severe with no power to set scrubbing, or of a burning room, looked for an
/// alarm to answer every second they could see it, 426 times in the shift.
/datum/bot_scenario/dead_alarm_in_sight
	name = "atmos: a dead alarm reading severe in sight isn't looked into every second"
	desc = "An Atmos Tech with nothing to do and a broken air alarm stuck on severe across the room. There's nothing it can do about it: it looks a few times in twenty seconds, not twenty."
	job = "Atmospheric Technician"
	layout = list(
		"#########",
		"#B.....a#",
		"#########")
	time_limit = 30 SECONDS

/datum/bot_scenario/dead_alarm_in_sight/setup()
	for(var/turf/T in markers["a"])
		var/obj/machinery/airalarm/gym_severe/AA = new(T)
		AA.danger_level = 2
		AA.stat |= BROKEN
		place("a", AA)

/datum/bot_scenario/dead_alarm_in_sight/post_spawn()
	brain.gym_scripted = FALSE

/datum/bot_scenario/dead_alarm_in_sight/make_goal()
	return null

/datum/bot_scenario/dead_alarm_in_sight/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 20 SECONDS)
		return BOT_GYM_PENDING
	var/looks = 0
	for(var/line in transcript)
		if(findtext(line, "couldn't find a target for /datum/bot_goal/clean_contamination"))
			looks++
	if(looks > 5)
		fail_reason = "looked for an alarm to answer [looks] times in 20 s"
		return BOT_GYM_FAIL
	log_line("looked [looks] time\s")
	return BOT_GYM_PASS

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
	// Its own AI off: the mode check() sets is what's tested. The route search yields across ticks, and in a full gym's crowd the cart's own
	// go at its route (process_bot(), mulebot.dm) turned it from blocked to waiting for a route in the middle of one (the g58 full gym, night
	// 2026-12-06): the search found the tile open.
	cart.toggle_ai(AI_OFF)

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

// Tonight's g45 full gym (night 2026-12-05): a route went through the blocked MULE.
/datum/bot_scenario/blocked_mule_in_the_way/made_after_a_route
	name = "mule: a MULE made in a hall after a route was planned across it is walked round too"
	desc = "As the blocked MULE, with a route across the hall planned before the MULE is made on the spot (one built and set down, or one a scenario places): the path engine's picture has the tile as open floor, and the MULE's arrival has to reach it."

/datum/bot_scenario/blocked_mule_in_the_way/made_after_a_route/post_spawn()
	var/datum/bot_brain/B = bot.bot_brain
	log_line("route before the MULE: [length(B.try_path_to_no_climb(first_marker("G"), B.route_card()))] tiles") //the hall pictured, nothing on it
	..()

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
	var/other_sent = FALSE

/datum/bot_scenario/two_walkers_meet_in_a_corridor/post_spawn()
	start_of_other = first_marker("e")
	other = second_bot(start_of_other, "Mo Pell")
	..()

// The other sets off as this one does. Sent off at spawn, it set off 1.25 s before this one's goal came in a full gym's crowd (the g58 one,
// night 2026-12-06), and walked the corridor into this one still stood at its start.
/datum/bot_scenario/two_walkers_meet_in_a_corridor/issue_goal()
	..()
	if(!other_sent && brain.current_goal)
		other_sent = TRUE
		other.bot_brain.assign_goal(new /datum/bot_goal/walk_up_to(get_turf(bot)))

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

/// Bot Shift night10b run5, Avery Solano: an engineer hacked its way into the HoP's office for the Vault's alarm in a plasma leak.
/datum/bot_scenario/locked_alarm_right_id/behind_command_door
	name = "atmos: a severe alarm behind a door its ID doesn't open isn't broken in for"
	desc = "An Atmospheric Technician with tools, sent to a severe alarm behind the Head of Security's door. It doesn't hack, pry or smash the door, and gives the alarm up."
	layout = list(
		"###########",
		"#B...D..a.#",
		"###########")
	kit_hands = list(/obj/item/screwdriver, /obj/item/multitool)
	time_limit = 20 SECONDS
	max_goal_attempts = 1

/datum/bot_scenario/locked_alarm_right_id/behind_command_door/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_HOS)
	A.req_one_access = null

/datum/bot_scenario/locked_alarm_right_id/behind_command_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("trying to hack it") || bot_transcript_said("pry") || bot_transcript_said("smash"))
		fail_reason = "broke in for the alarm"
		return BOT_GYM_FAIL
	var/obj/machinery/door/airlock/A = first_placed("D")
	if(A.density == FALSE || A.panel_open)
		fail_reason = "got the door open"
		return BOT_GYM_FAIL
	return bot_transcript_said("giving up on /datum/bot_goal/clean_contamination") ? BOT_GYM_PASS : BOT_GYM_PENDING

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

/// A bowl taken up with no room for it went round in a hand for the rest of the shift (Bot Shift night8).
/datum/bot_scenario/bowl_left_on_the_table
	name = "hands: a bowl it has no room for goes down on the table beside it, not carried about"
	desc = "A bot with no bag and a bowl with some soup left in it in hand, between goals with a table beside it. The bowl goes on the table."
	job = "Assistant"
	layout = list(
		"###########",
		"#Bt.......#",
		"###########")
	kit_hands = list(/obj/item/reagent_containers/glass/bowl)
	time_limit = 15 SECONDS
	var/obj/item/reagent_containers/glass/bowl/bowl

/datum/bot_scenario/bowl_left_on_the_table/post_spawn()
	brain.gym_tidies_hands = TRUE
	qdel(bot.back)
	for(var/obj/item/I in list(bot.l_store, bot.r_store))
		qdel(I)
	bowl = locate() in bot.held_items
	bowl?.reagents.add_reagent(/datum/reagent/water, 5)

/datum/bot_scenario/bowl_left_on_the_table/make_goal()
	return null

/datum/bot_scenario/bowl_left_on_the_table/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Its own bowl. With the whole gym running the first bowl in the world was another arena's (full gym, 2026-12-11).
	if(!QDELETED(bowl) && isturf(bowl.loc) && (locate(/obj/structure/table) in bowl.loc))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bowl_left_on_the_table/on_timeout()
	fail_reason = (bowl in bot.held_items) ? "kept the bowl in hand with nowhere to put it" : "the bowl isn't on the table"
	return BOT_GYM_FAIL

/datum/bot_scenario/bowl_left_on_the_table/release_run()
	bowl = null
	return ..()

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
		"#BSSSS....G##",
		"#############")
	time_limit = 40 SECONDS
	var/obj/item/clothing/shoes/magboots/boots
	var/queried_pulse
	var/been_out = FALSE
	var/pulse_off_out_there = FALSE

/// Every step it takes: out on the space tiles the judge (once a second) would miss it, four tiles are a second's walk.
/datum/bot_scenario/magboots_route_query_only_looks/proc/stepped(atom/movable/mover, atom/oldloc, dir)
	SIGNAL_HANDLER
	if(isspaceturf(get_turf(bot)))
		been_out = TRUE
		if(!boots.magpulse)
			pulse_off_out_there = TRUE

/datum/bot_scenario/magboots_route_query_only_looks/post_spawn()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(stepped))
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
	if(pulse_off_out_there)
		fail_reason = "out on open space with the pulse still off"
		return BOT_GYM_FAIL
	if(get_turf(bot) == first_marker("G"))
		if(!been_out)
			fail_reason = "reached the far side without going through the space"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Tools: what's in a shut locker (bot_items.dm find_tool_goal())
// ---------------------------------------------------------------------------------------------

/// find_tool_goal() looked inside every shut locker in sight for a tool, whether the bot had ever seen it there or not: a crowbar put in a
/// locker since the map was made was "known" from across the room. What the map put there is common knowledge (bot_knowledge.dm), and what
/// was put in later isn't known to anybody who hasn't seen it go in.
/datum/bot_scenario/shut_locker_tool_unseen
	name = "tools: a crowbar put in a shut locker since the map was made isn't known to be there"
	desc = "A shut locker in view with a crowbar in it that the bot never saw go in. A look for a tool in sight doesn't point it at the locker."
	job = "Assistant"
	layout = list(
		"#########",
		"#B....L.#",
		"#########")
	time_limit = 10 SECONDS
	var/obj/structure/closet/locker

/datum/bot_scenario/shut_locker_tool_unseen/setup()
	locker = first_placed("L")

/datum/bot_scenario/shut_locker_tool_unseen/post_spawn()
	new /obj/item/crowbar(locker) //after the arena was noted as the map: nobody has seen it go in

/datum/bot_scenario/shut_locker_tool_unseen/make_goal()
	return null

/datum/bot_scenario/shut_locker_tool_unseen/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.find_tool_goal() == locker)
		fail_reason = "went for a shut locker on the strength of a tool it never saw in it"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The control: the same locker with the crowbar in it as the map had it.
/datum/bot_scenario/shut_locker_tool_unseen/mapped
	name = "tools: a crowbar in a shut locker as the map had it is known to be there, as before"
	desc = "The same shut locker, the crowbar in it from the start (common knowledge: a player knows what Tool Storage holds). A look for a tool in sight points at the locker."

/datum/bot_scenario/shut_locker_tool_unseen/mapped/setup()
	locker = first_placed("L")
	new /obj/item/crowbar(locker) //in there before the bot arrives: the arena counts it as the map's

/datum/bot_scenario/shut_locker_tool_unseen/mapped/post_spawn()
	return

/datum/bot_scenario/shut_locker_tool_unseen/mapped/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/atom/found = brain.find_tool_goal()
	if(found != locker)
		fail_reason = "the locker with the crowbar the map put in it isn't what a look for a tool finds ([found || "nothing"])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Internals: the canister's panel is clicked a beat at a time (goals/refill_internals.dm)
// ---------------------------------------------------------------------------------------------

/// An oxygen canister that notes when its tank first went in and when its valve first opened (update_icon() runs after each).
/obj/machinery/portable_atmospherics/canister/oxygen/gym_timed
	var/tank_in_at
	var/valve_open_at

/obj/machinery/portable_atmospherics/canister/oxygen/gym_timed/update_icon()
	if(holding && isnull(tank_in_at))
		tank_in_at = world.time
	if(valve_open && isnull(valve_open_at))
		valve_open_at = world.time
	return ..()

/// The tank in, the pressure turned up and the valve opened were three things in one instant. They're clicks on a panel, a beat apart.
/datum/bot_scenario/refill_internals/paced
	name = "refill_internals: the tank in, the pressure up and the valve open are clicks a beat apart"
	desc = "The ordinary refill, the canister timing its clicks. The tank goes in, and the valve is opened at least half a second after (a beat for the pressure, a beat for the valve), not in the instant it went in."

/datum/bot_scenario/refill_internals/paced/setup()
	canister = new /obj/machinery/portable_atmospherics/canister/oxygen/gym_timed(first_marker("O"))
	canister.air_contents.moles[/datum/gas/oxygen] = canister_pressure * canister.air_contents.volume / (R_IDEAL_GAS_EQUATION * canister.air_contents.temperature)
	placed["O"] = list(canister)

/datum/bot_scenario/refill_internals/paced/check()
	. = ..()
	if(. != BOT_GYM_PASS)
		return
	var/obj/machinery/portable_atmospherics/canister/oxygen/gym_timed/timed = canister
	if(isnull(timed.tank_in_at) || isnull(timed.valve_open_at))
		fail_reason = "the test isn't testing: tank in at [timed.tank_in_at], valve open at [timed.valve_open_at]"
		return BOT_GYM_FAIL
	if(timed.valve_open_at - timed.tank_in_at < 6)
		fail_reason = "opened the valve [(timed.valve_open_at - timed.tank_in_at) / 10] s after the tank went in"
		return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Fire kit: taken off a piece at a time (goals/refill_internals.dm take_off_air_kit())
// ---------------------------------------------------------------------------------------------

/// Back in air it can breathe, the fire suit, the helmet and the mask it went in wearing came off in one instant. Each is a beat after the one before.
/datum/bot_scenario/air_kit_off_a_piece_at_a_time
	name = "air kit: the fire suit, helmet and mask come off a beat apart, not all in one instant"
	desc = "A bot in a fire suit, a hardhat and a mask, back in air it can breathe with the work done. It takes them off one at a time."
	job = "Assistant"
	layout = list(
		"#######",
		"#B...##",
		"#######")
	time_limit = 20 SECONDS

/datum/bot_scenario/air_kit_off_a_piece_at_a_time/post_spawn()
	qdel(bot.head)
	qdel(bot.wear_mask)
	var/obj/item/clothing/suit/fire/suit = new(bot)
	var/obj/item/clothing/head/hardhat/red/helmet = new(bot)
	var/obj/item/clothing/mask/breath/mask = new(bot)
	bot.equip_to_slot_or_del(suit, ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(helmet, ITEM_SLOT_HEAD)
	bot.equip_to_slot_or_del(mask, ITEM_SLOT_MASK)
	brain.air_kit_on = list(WEAKREF(suit), WEAKREF(helmet), WEAKREF(mask))
	brain.on_internals_for_work = TRUE
	brain.air_kit_used_at = world.time - 1 MINUTES

/datum/bot_scenario/air_kit_off_a_piece_at_a_time/make_goal()
	return null

/datum/bot_scenario/air_kit_off_a_piece_at_a_time/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	brain.mind_air_kit() //what its own brain does once a second; a scripted gym bot between goals only minds its valve
	if(bot.wear_suit || bot.head || bot.wear_mask)
		return BOT_GYM_PENDING
	var/list/stamps = list()
	for(var/line in transcript)
		if(findtext(line, "took off"))
			stamps += text2num(copytext(line, 1, findtext(line, "s:")))
	if(length(stamps) < 3)
		fail_reason = "the test isn't testing: [length(stamps)] pieces taken off"
		return BOT_GYM_FAIL
	for(var/i in 2 to length(stamps))
		if(stamps[i] - stamps[i - 1] < 0.2)
			fail_reason = "took off two pieces in the same instant ([stamps[i - 1]] s and [stamps[i]] s)"
			return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Fire: the safety and the spray are two inputs (goals/respond_to_fire.dm spray_fire)
// ---------------------------------------------------------------------------------------------

/// An extinguisher that notes when its safety was first switched and when it first sprayed.
/obj/item/extinguisher/gym_timed
	var/safety_off_at
	var/first_spray_at

/obj/item/extinguisher/gym_timed/attack_self(mob/user)
	if(isnull(safety_off_at))
		safety_off_at = world.time
	return ..()

/obj/item/extinguisher/gym_timed/afterattack(atom/target, mob/user, flag)
	if(isnull(first_spray_at) && !safety)
		first_spray_at = world.time
	return ..()

/datum/bot_scenario/fixes1112/heat_fire/paced_spray
	name = "fire: the safety comes off and the spray comes a beat after, not in the same instant"
	desc = "An Atmospheric Technician with an extinguisher in its hand and the safety on goes to a fire. Switching the safety off and the first spray are two inputs, at least a third of a second apart."
	kit_hands = list(/obj/item/extinguisher/gym_timed)
	var/next_note = 0

/// More plasma every look than the usual few moles: the fire has to be there a second and a half after the bot reaches it, as a real fire is.
/datum/bot_scenario/fixes1112/heat_fire/paced_spray/keep_it_burning()
	var/turf/open/centre = first_marker("O")
	var/list/burning = list()
	for(var/turf/open/T in range(1, centre))
		if(!T.density)
			burning += T
	start_fire(burning, 15)

/// Once a fight is called done with nothing sprayed, what the brain has to go on, every 2 s: in the g50 full gym (night 2026-12-05) the bot
/// walked about past the fire for the 20 s left after one, with nothing in its log
/datum/bot_scenario/fixes1112/heat_fire/paced_spray/proc/note_after_the_fight()
	if(!brain || world.time < next_note || !bot_transcript_said("goal /datum/bot_goal/fight_fire succeeded"))
		return
	next_note = world.time + 2 SECONDS
	var/flames = 0
	for(var/obj/effect/hotspot/F in arena_area)
		flames++
	var/in_sight = 0
	for(var/obj/effect/hotspot/F in view(7, bot))
		in_sight++
	var/obj/effect/hotspot/H = brain.find_active_fire()
	log_line("after the fight: [flames] flames in the arena, [in_sight] in sight, [length(SSair.hotspots)] on the server, nearest it knows of [H ? bot_coord(get_turf(H)) : "none"], areas known [LAZYLEN(brain.fires_known)], on fire [bot.on_fire], health [round(bot.health)], state [brain.state], goal [brain.current_goal?.type], chain [brain.goal_chain_pending], weighing [brain.resolving_goal_until > world.time]")

/datum/bot_scenario/fixes1112/heat_fire/paced_spray/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_it_burning()
	var/obj/item/extinguisher/gym_timed/E = locate() in bot.held_items
	if(!E)
		E = locate() in bot.GetAllContents()
	if(!E)
		fail_reason = "the test isn't testing: no extinguisher on it"
		return BOT_GYM_FAIL
	if(isnull(E.first_spray_at))
		note_after_the_fight()
		return BOT_GYM_PENDING
	if(isnull(E.safety_off_at))
		fail_reason = "the test isn't testing: sprayed without switching the safety"
		return BOT_GYM_FAIL
	if(E.first_spray_at - E.safety_off_at < 3)
		fail_reason = "sprayed [(E.first_spray_at - E.safety_off_at) / 10] s after switching the safety off"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// The safety test above failed in a full gym's crowd in 10 of the night's 17 full gyms (night 2026-12-05): the flame the bot chose was gone
// when it reached its spray spot, and it took that for the fire out while the tile still burned.
/datum/bot_scenario/fixes1112/heat_fire/paced_spray/flame_remade
	name = "fire: a burning tile whose flame is made again every moment is sprayed, not taken for out"
	desc = "As the safety test, with the flame on each burning tile made again every fifth of a second while the tile burns, as a fire dying back and catching again tile by tile makes it. The flame the bot chose is gone by the time it reaches its spray spot; the tile still burns, and it sprays."
	var/remake_timer

/datum/bot_scenario/fixes1112/heat_fire/paced_spray/flame_remade/post_spawn()
	..()
	remake_timer = addtimer(CALLBACK(src, PROC_REF(remake_flames)), 2, TIMER_LOOP | TIMER_STOPPABLE)

/// Every burning tile in the arena gets a new flame: the old one deleted and the tile lit again at once, so it never stops burning.
/datum/bot_scenario/fixes1112/heat_fire/paced_spray/flame_remade/proc/remake_flames()
	if(!arena_area)
		return
	for(var/turf/open/T in arena_area)
		if(T.active_hotspot)
			qdel(T.active_hotspot)
			T.hotspot_expose(1000, 500)

/datum/bot_scenario/fixes1112/heat_fire/paced_spray/flame_remade/release_run()
	deltimer(remake_timer)
	remake_timer = null
	return ..()

// The g50 full gym (night 2026-12-05): the tile the atmos tech came to spray had gone out as it got there, and for the 20 s left it walked
// about past the fire still burning beside it.
/datum/bot_scenario/fixes1112/heat_fire/paced_spray/next_fire_on
	name = "fire: the tile it came to spray goes out as it gets there, and it goes on to the fire still burning"
	desc = "Two fires in the room. The one the bot goes for goes out as it reaches its spray spot; the other burns on. It takes the other one on and sprays it."
	layout = list(
		"################",
		"#..............#",
		"#.B.......O...P#",
		"#..............#",
		"################")
	/// The tile the goal chose, put out as the bot got two tiles off it
	var/turf/open/put_out

/datum/bot_scenario/fixes1112/heat_fire/paced_spray/next_fire_on/post_spawn()
	..()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))

/datum/bot_scenario/fixes1112/heat_fire/paced_spray/next_fire_on/keep_it_burning()
	var/turf/open/far = first_marker("P")
	start_fire(list(far), 15)
	var/turf/open/near = first_marker("O")
	if(!put_out && !near.active_hotspot)
		start_fire(list(near), 15)

/// Two tiles off the tile its goal chose, that tile and the ones round it go out for good (no plasma left), the far fire's side left be.
/datum/bot_scenario/fixes1112/heat_fire/paced_spray/next_fire_on/proc/bot_moved(atom/movable/source)
	SIGNAL_HANDLER
	if(put_out || !brain)
		return
	var/datum/bot_goal/fight_fire/G = brain.current_goal
	if(!istype(G) || !G.fire_turf || get_dist(bot, G.fire_turf) > 2)
		return
	put_out = G.fire_turf
	var/turf/far = first_marker("P")
	for(var/turf/open/T in range(1, put_out))
		if(get_dist(T, far) <= 1)
			continue
		T.air.moles[/datum/gas/plasma] = 0
		T.air_update_turf()
		if(T.active_hotspot)
			qdel(T.active_hotspot)
	log_line("put out [bot_coord(put_out)]; the fire at [bot_coord(far)] burns on")

// The g52a full gym (night 2026-12-05): the atmos tech came out of a fight alight in its atmos hardsuit, which keeps fire out, and was stood
// down from the fire for being alight.
/datum/bot_scenario/fixes1112/heat_fire/paced_spray/alight_in_the_suit
	name = "fire: alight in a suit the fire can't get through, the firefighter still takes the fire on"
	desc = "The safety test's atmos tech, set alight in its atmos hardsuit before it sees the fire. The suit keeps the fire out, so it doesn't roll; it goes on to the fire and sprays it."

/datum/bot_scenario/fixes1112/heat_fire/paced_spray/alight_in_the_suit/post_spawn()
	..()
	bot.adjust_fire_stacks(10)
	bot.IgniteMob()
	log_line("alight: [bot.on_fire], thermal protection [bot.get_thermal_protection()]")


// ---------------------------------------------------------------------------------------------
// Genetics: a monkey dragged out of the pen (bm5_ev1 run9, Emery Haldane: five give-ups at the pen in a minute)
// ---------------------------------------------------------------------------------------------

/// The station's own Genetics and its monkey pen, so it runs alone and by name on bot-map=hippiestation:
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "dragging a monkey out of the pen" 1
/datum/bot_scenario/genetics_monkey_from_the_pen
	name = "genetics: dragging a monkey out of the pen to the scanner, it doesn't lose hold of it again and again"
	desc = "The geneticist on the station's own map goes into the monkey pen for a monkey and takes it to the scanner. Other monkeys mill about it. It loses hold of the one it's dragging at most once on the way, and gives the job up at most once, not five times in a minute."
	job = "Geneticist"
	time_limit = 150 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/machinery/computer/scan_consolenew/console
	var/setup_problem
	/// A map with no Genetics (the testbench): nothing here to judge, so a filter like "drag" doesn't fail on it
	var/not_applicable

/datum/bot_scenario/genetics_monkey_from_the_pen/post_spawn()
	give_job_id(list(ACCESS_GENETICS, ACCESS_RESEARCH, ACCESS_MEDICAL, ACCESS_MAINT_TUNNELS, ACCESS_CHEMISTRY, ACCESS_MORGUE))
	for(var/obj/machinery/computer/scan_consolenew/C in world)
		if(C.z == SSmapping.station_start && C.connected)
			console = C
			break
	if(!console)
		not_applicable = TRUE
		return
	var/turf/start
	for(var/turf/open/floor/T in range(2, console))
		if(!T.density && !is_blocked_turf(T, TRUE) && (!start || get_dist(T, console) < get_dist(start, console)))
			start = T
	if(start)
		bot.forceMove(start)
	log_line("bot moved to the genetics console at [bot_coord(get_turf(console))]")

/datum/bot_scenario/genetics_monkey_from_the_pen/make_goal()
	return console ? new /datum/bot_goal/research_genes(console) : null

/// How many times the transcript has a line with `text` in it.
/datum/bot_scenario/genetics_monkey_from_the_pen/proc/transcript_count(text)
	. = 0
	for(var/line in transcript)
		if(findtext(line, text))
			.++

/datum/bot_scenario/genetics_monkey_from_the_pen/check()
	if(not_applicable)
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	var/lost = transcript_count("lost hold of")
	var/gave_up = transcript_count("giving up on /datum/bot_goal/research_genes")
	if(lost > 1 || gave_up > 1)
		fail_reason = "lost hold of what it dragged [lost] times and gave the job up [gave_up] times before it was done"
		return BOT_GYM_FAIL
	var/obj/machinery/dna_scannernew/S = console?.connected
	if(S?.occupant)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift night1 run7, Robin Castellanos: every gene left in the person in the scanner was filled in and wouldn't come on, which the
/// console's gene pick leaves alone. They still counted as somebody to work on, and the geneticist took them up and gave them up 4 times running.
/datum/bot_scenario/genetics_worked_through
	name = "genetics: somebody whose genes left are all filled in and won't come on isn't one to work on"
	desc = "A person in the scanner, every gene in them filled in with no letter hidden, none on, and no guesses at them kept. They're not who it works on. One gene with a hidden letter again, they are."
	job = "Geneticist"
	time_limit = 5 SECONDS
	layout = list(
		"#######",
		"#B..s.#",
		"#######")
	var/obj/machinery/dna_scannernew/scanner
	var/mob/living/carbon/human/person

/datum/bot_scenario/genetics_worked_through/make_goal()
	return null

/datum/bot_scenario/genetics_worked_through/post_spawn()
	scanner = new(first_marker("s"))
	person = stand_in(get_step(first_marker("s"), EAST), "Cristopher Testraub")
	person.dna.generate_dna_blocks()
	for(var/path in person.dna.mutation_index)
		person.dna.mutation_index[path] = replacetext(person.dna.mutation_index[path], "X", "A")
	scanner.open_machine()
	scanner.close_machine(person)

/datum/bot_scenario/genetics_worked_through/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(scanner.occupant != person || !length(person.dna.mutation_index))
		fail_reason = "SETUP: [person] not in the scanner, or no genes ([length(person.dna.mutation_index)])"
		return BOT_GYM_FAIL
	if(brain.genetics_subject(scanner))
		fail_reason = "counts [person] as somebody to work on, every gene filled in"
		return BOT_GYM_FAIL
	for(var/path in person.dna.mutation_index)
		if(path == RACEMUT)
			continue
		person.dna.mutation_index[path] = "X" + copytext(person.dna.mutation_index[path], 2)
		break
	if(brain.genetics_subject(scanner) != person)
		fail_reason = "SETUP: with a letter hidden again, [person] still isn't somebody to work on"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night6 run8, Morgan Vance: MetaStation's monkey pen has glass along its front and a windoor in the middle of it. The walk to a
/// monkey beside the windoor ended at the windoor's corner, and the grab tried the corner step at every click. It gave the job up four times
/// in seven minutes.
/datum/bot_scenario/genetics_monkey_by_the_windoor
	name = "genetics: a monkey beside the pen's windoor, it goes in by the windoor and takes hold of it"
	desc = "A monkey pen two tiles wide with glass along its front and a windoor in it (Q), the monkey (p) in the other tile. The geneticist goes in by the windoor and takes hold of the monkey. It doesn't stand at the windoor's corner and give the job up."
	job = "Geneticist"
	time_limit = 30 SECONDS
	layout = list(
		"########",
		"#B..sk.#",
		"#......#",
		"#......#",
		"##pQ####",
		"########")
	var/obj/machinery/computer/scan_consolenew/console
	var/mob/living/carbon/monkey/monkey

/datum/bot_scenario/genetics_monkey_by_the_windoor/post_spawn()
	give_job_id(list(ACCESS_GENETICS, ACCESS_RESEARCH, ACCESS_MEDICAL))
	new /obj/machinery/dna_scannernew(first_marker("s"))
	console = new(first_marker("k"))
	var/turf/pen = first_marker("p")
	var/obj/structure/window/reinforced/glass = new(pen)
	glass.setDir(NORTH)
	new /obj/machinery/door/window/northleft(first_marker("Q"))
	monkey = new(pen)
	monkey.notransform = TRUE //it stays on its tile. One that wandered on to the windoor's tile was taken from in front of it.

/datum/bot_scenario/genetics_monkey_by_the_windoor/make_goal()
	return new /datum/bot_goal/research_genes(console)

/datum/bot_scenario/genetics_monkey_by_the_windoor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!console.connected)
		fail_reason = "SETUP: the console isn't joined to the scanner"
		return BOT_GYM_FAIL
	if(bot.pulling == monkey || console.connected.occupant == monkey)
		return BOT_GYM_PASS
	if(bot_transcript_said("giving up on /datum/bot_goal/research_genes"))
		fail_reason = "gave the job up with [monkey] at [bot_coord(get_turf(monkey))], itself at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/genetics_monkey_by_the_windoor/release_run()
	if(!QDELETED(monkey))
		qdel(monkey)
	return ..()

// ---------------------------------------------------------------------------------------------
// A walk with something in tow that comes loose (bot_movement.dm go_back_for_load(); bm5_ev1 run9, Emery Haldane and the monkeys)
// ---------------------------------------------------------------------------------------------

/// The pull holds only while what's dragged can follow on to the tile just left, and in a crowd it can't. A geneticist taking a monkey out of
/// the pen lost hold of it five times in a minute and gave the job up each time; a player takes hold of it again and goes on.
/datum/bot_scenario/dragged_thing_comes_loose
	name = "hauling: what it drags comes loose on the way, it goes back, takes hold again and gets there with it"
	desc = "An assistant dragging a monkey along a corridor. Two steps on, the monkey is left two tiles back, as a swap of places in a crowd leaves it. The bot goes back for it, takes hold and goes on to the end with it in tow, instead of ending the walk."
	job = "Assistant"
	layout = list(
		"#################",
		"#.....qB.....G..#",
		"#################")
	time_limit = 40 SECONDS
	var/mob/living/carbon/monkey/monkey
	var/knocked_loose = FALSE

/datum/bot_scenario/dragged_thing_comes_loose/setup()
	monkey = new /mob/living/carbon/monkey(first_marker("q"))

/datum/bot_scenario/dragged_thing_comes_loose/post_spawn()
	bot.start_pulling(monkey)
	gym_on_step(3, CALLBACK(src, PROC_REF(come_loose)))

/datum/bot_scenario/dragged_thing_comes_loose/proc/come_loose()
	if(QDELETED(monkey) || QDELETED(bot))
		return
	var/turf/back = get_step(monkey, WEST)
	if(back && !back.density)
		monkey.forceMove(back) //left two tiles behind: the pull breaks at the bot's next step
		knocked_loose = TRUE

/datum/bot_scenario/dragged_thing_comes_loose/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/dragged_thing_comes_loose/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!knocked_loose)
		return BOT_GYM_PENDING
	if(get_dist(bot, first_marker("G")) <= 1)
		if(bot.pulling != monkey)
			fail_reason = "got to the end without the monkey it was dragging"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/dragged_thing_comes_loose/on_timeout()
	fail_reason = "never got to the end with the monkey: it's [bot.pulling == monkey ? "in tow" : "[get_dist(bot, monkey)] tiles off"], the bot [get_dist(bot, first_marker("G"))] tiles from the end"
	return BOT_GYM_FAIL

/// Bot Shift night4 run7, Jude Marlowe: in a pen full of monkeys another monkey stood by the one left behind. The geneticist tried the tile
/// straight back to it till its tries ran out and gave the job up, three times in five minutes.
/datum/bot_scenario/dragged_thing_comes_loose/blocked_way_back
	name = "hauling: what it drags comes loose with something on the tile straight back to it, it goes round and takes hold again"
	desc = "The same walk in a wider corridor. When the monkey comes loose a girder stands on the tile between the bot and the monkey. The bot steps round it to the monkey instead of giving the walk up."
	layout = list(
		"#################",
		"#...............#",
		"#.....qB.....G..#",
		"#...............#",
		"#################")

/datum/bot_scenario/dragged_thing_comes_loose/blocked_way_back/come_loose()
	..()
	if(!knocked_loose)
		return
	var/turf/between = get_step(monkey, EAST)
	if(between && !between.density && !(bot in between))
		new /obj/structure/girder(between)
		log_line("a girder stands between the bot and the monkey")

// ---------------------------------------------------------------------------------------------
// Its card goes back in the PDA, where doors read it (bot_human.dm card_back_in_pda(); bm5_ev1 run7, Avery Solano: id=none on 147 of 208 walks)
// ---------------------------------------------------------------------------------------------

/// The ID slot holds the PDA with the card in it. Taking the card out for a machine (card_in_hand()) and tidying it away afterwards put it in
/// the bag, where no door reads it and no route is planned by it.
/datum/bot_scenario/card_back_in_the_pda
	name = "hands: its card, taken out of the PDA and tidied away, goes back in the PDA and not into the bag"
	desc = "A bot with its PDA in the ID slot and its card in its hand between jobs. It puts the card back in the PDA, so a door still reads it (get_idcard()), rather than in the bag."
	job = "Assistant"
	layout = list(
		"#######",
		"#B....#",
		"#######")
	time_limit = 15 SECONDS
	var/obj/item/pda/pda
	var/obj/item/card/id/card

/datum/bot_scenario/card_back_in_the_pda/post_spawn()
	qdel(bot.wear_id)
	pda = new(bot)
	card = new(pda)
	card.registered_name = bot.real_name
	card.assignment = "Assistant"
	card.access = list(ACCESS_MAINT_TUNNELS)
	pda.id = card
	bot.equip_to_slot_or_del(pda, ITEM_SLOT_ID)
	pda.id = null //taken out for a machine, as card_in_hand() does it
	bot.put_in_hands(card)
	brain.gym_tidies_hands = TRUE

/datum/bot_scenario/card_back_in_the_pda/make_goal()
	return null

/datum/bot_scenario/card_back_in_the_pda/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(card in bot.held_items)
		return BOT_GYM_PENDING //not tidied away yet
	if(bot.get_idcard(FALSE) != card)
		fail_reason = "the card is in [card.loc] and no door reads it: it has [bot.get_idcard(FALSE) || "no card"] as its ID"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/card_back_in_the_pda/on_timeout()
	fail_reason = "the card is still [card in bot.held_items ? "in its hand" : "in [card.loc]"] [world.time - start_time] ds in"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Set down in a window (coordinator, after the second review batch)
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch bm5_after_1 run7, Devon Whitfield: a swarmer's teleport (find_safe_turf()) set him down in a window's tile, and the route
/// search reads a full window as shut from every side, so no route led anywhere from there: 24 give-ups in 34 minutes. The supply review
/// stepped a stranded explorer off the pane; the brain now does it for any errand (bot_brain.dm process(), step_out_of_window()).
/datum/bot_scenario/bm5_set_down_in_a_window
	name = "movement: a crewman set down in a window's tile steps off it and goes about its errand"
	desc = "In the tile of a full window with open floor beside it, and a walk to the far end of the room. Every route from a window's tile is shut, so the walk found no way on and was given up; it steps off the pane first, whatever the errand."
	job = "Assistant"
	time_limit = 30 SECONDS
	max_goal_attempts = 1
	layout = list(
		"#############",
		"#B.........G#",
		"#############")

/datum/bot_scenario/bm5_set_down_in_a_window/post_spawn()
	new /obj/structure/window/reinforced/fulltile(get_turf(bot))

/datum/bot_scenario/bm5_set_down_in_a_window/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/bm5_set_down_in_a_window/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("G")) <= 1)
		return BOT_GYM_PASS
	if(!brain.current_goal && world.time > start_time + 4 SECONDS)
		fail_reason = "gave the walk up [get_dist(bot, first_marker("G"))] tiles short, still in the window's tile: [locate(/obj/structure/window) in get_turf(bot) ? "yes" : "no"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5_set_down_in_a_window/release_run()
	for(var/obj/structure/window/W in get_turf(bot))
		qdel(W)
	. = ..()

/// A dead alarm still showing what it read before the power went (goals/respond_to_contamination.dm find_contaminated_air_alarm()).
/datum/bot_scenario/dead_alarm_passed_over
	name = "atmos: an air alarm with no power is passed over for one that works"
	desc = "Bot Shift fin1205b run5, Jean Kovac: in a fire, a Chief Engineer pried its way into the Captain's Office twice for an alarm still showing severe from before its power went, and could do nothing with it. Here a dead alarm reading severe is nearer and a live one farther: it goes to the live one and leaves the dead one be."
	job = "Atmospheric Technician"
	layout = list(
		"###########",
		"#B.d....a.#",
		"###########")
	time_limit = 20 SECONDS

/datum/bot_scenario/dead_alarm_passed_over/setup()
	for(var/turf/T in markers["a"])
		place("a", new /obj/machinery/airalarm/gym_severe(T))
	for(var/turf/T in markers["d"])
		var/obj/machinery/airalarm/gym_severe/dead = new(T)
		dead.stat |= NOPOWER
		dead.danger_level = 2
		place("d", dead)

/datum/bot_scenario/dead_alarm_passed_over/post_spawn()
	give_job_id(list(ACCESS_ATMOSPHERICS))

/datum/bot_scenario/dead_alarm_passed_over/make_goal()
	return new /datum/bot_goal/clean_contamination()

/datum/bot_scenario/dead_alarm_passed_over/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/airalarm/dead = first_placed("d")
	if(!(dead.stat & NOPOWER))
		fail_reason = "setup: the dead alarm has power"
		return BOT_GYM_FAIL
	for(var/line in transcript) //its own dead alarm only: the arenas side by side have alarms of their own
		if(findtext(line, "giving up on /datum/bot_goal/clean_contamination") && findtext(line, "@ ([dead.x],[dead.y],[dead.z])"))
			fail_reason = "went for the dead alarm and gave it up"
			return BOT_GYM_FAIL
	var/obj/machinery/airalarm/live = first_placed("a")
	return live.mode == 8 ? BOT_GYM_PASS : BOT_GYM_PENDING //AALARM_MODE_CONTAMINATED

/// Routes are planned in straight steps, and bots walked every corner square. Over a Bot Shift they took 11 diagonal steps in 131,048
/// (night7 run9), and the logged player went diagonally on 16% of its steps. Across open floor some turns are now one step over the
/// corner (corner_cut(), bot_human.dm).
/datum/bot_scenario/corner_cut
	name = "walking: back and forth across an open room, some turns are taken as one step across the corner"
	desc = "An empty room, the bot sent from one corner to the far one and back. It gets there each time, and steps diagonally at least once on the way."
	job = "Assistant"
	time_limit = 40 SECONDS
	// Each walk turns once, and a turn's cut three times in five. Three walks went all straight about one run in twelve.
	max_goal_attempts = 8
	layout = list(
		"##########",
		"#B.......#",
		"#........#",
		"#........#",
		"#........#",
		"#........#",
		"#.......G#",
		"##########")
	var/diagonals = 0
	var/straights = 0
	var/walks = 0
	var/arrivals = 0

/datum/bot_scenario/corner_cut/post_spawn()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))

/datum/bot_scenario/corner_cut/proc/bot_moved(datum/source)
	SIGNAL_HANDLER
	if(bot.moving_diagonally == FIRST_DIAG_STEP)
		diagonals++
	else if(!bot.moving_diagonally)
		straights++

/datum/bot_scenario/corner_cut/make_goal()
	walks++
	return new /datum/bot_goal/walk_up_to(first_marker(walks % 2 ? "G" : "B"))

/datum/bot_scenario/corner_cut/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/going = first_marker(walks % 2 ? "G" : "B")
	if(walks && get_dist(bot, going) <= 1 && !brain.current_goal)
		arrivals = max(arrivals, walks)
	if(arrivals >= 2 && diagonals)
		log_line("[diagonals] diagonal step\s, [straights] straight over [arrivals] walks")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/corner_cut/on_timeout()
	fail_reason = diagonals ? "only got there [arrivals] time\s" : "walked every corner square ([straights] straight steps, [arrivals] walks)"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Rooms with more than one air alarm (Bot Shift n1213a run2: Research's three alarms set five times and put back four)
// ---------------------------------------------------------------------------------------------

/// Two alarms in one room, both reading severe. Either one sets every scrubber in the room, so one switch does it.
/datum/bot_scenario/two_alarms_one_room
	name = "atmos: a room with two alarms reading severe is switched over once, not at both alarms"
	desc = "An Atmospheric Technician and two unlocked air alarms in the same room, both stuck on severe. It sets one to contaminant filtering and leaves the other: the room's scrubbers are already on it."
	job = "Atmospheric Technician"
	layout = list(
		"###########",
		"#B..a...b.#",
		"###########")
	time_limit = 15 SECONDS

/datum/bot_scenario/two_alarms_one_room/setup()
	for(var/c in list("a", "b"))
		for(var/turf/T in markers[c])
			var/obj/machinery/airalarm/gym_severe/AA = new(T)
			AA.locked = FALSE
			place(c, AA)

/datum/bot_scenario/two_alarms_one_room/make_goal()
	return new /datum/bot_goal/clean_contamination()

/datum/bot_scenario/two_alarms_one_room/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/airalarm/A = first_placed("a")
	var/obj/machinery/airalarm/B = first_placed("b")
	if(A.mode == 8 && B.mode == 8) //AALARM_MODE_CONTAMINATED
		fail_reason = "switched both alarms in the one room"
		return BOT_GYM_FAIL
	if(world.time < start_time + 12 SECONDS)
		return BOT_GYM_PENDING
	return (A.mode == 8 || B.mode == 8) ? BOT_GYM_PASS : BOT_GYM_FAIL

/// One alarm reads clear again, still on contaminant filtering, and the other in the same room still reads severe. Putting the room back
/// to normal now only has it switched over again straight after.
/datum/bot_scenario/two_alarms_one_room/half_clear
	name = "atmos: a room isn't put back to normal scrubbing while another of its alarms still reads severe"
	desc = "Two alarms in one room: one on contaminant filtering reading clear, the other on normal reading severe. The room's scrubbers are already on contaminant filtering, so the Atmos Tech leaves both alone."
	layout = list(
		"###########",
		"#B..k...b.#",
		"###########")

/datum/bot_scenario/two_alarms_one_room/half_clear/setup()
	for(var/turf/T in markers["k"])
		var/obj/machinery/airalarm/AA = new(T)
		AA.locked = FALSE
		AA.mode = 8
		place("k", AA)
	for(var/turf/T in markers["b"])
		var/obj/machinery/airalarm/gym_severe/AA = new(T)
		AA.locked = FALSE
		place("b", AA)

/datum/bot_scenario/two_alarms_one_room/half_clear/post_spawn()
	brain.gym_scripted = FALSE //its own looks for alarms to answer, for twelve seconds

/datum/bot_scenario/two_alarms_one_room/half_clear/make_goal()
	return null

/datum/bot_scenario/two_alarms_one_room/half_clear/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/airalarm/C = first_placed("k")
	var/obj/machinery/airalarm/B = first_placed("b")
	if(C.mode != 8)
		fail_reason = "put the room back to normal with its other alarm still severe"
		return BOT_GYM_FAIL
	if(B.mode == 8)
		fail_reason = "switched the second alarm over with the room already on it"
		return BOT_GYM_FAIL
	return world.time < start_time + 12 SECONDS ? BOT_GYM_PENDING : BOT_GYM_PASS
