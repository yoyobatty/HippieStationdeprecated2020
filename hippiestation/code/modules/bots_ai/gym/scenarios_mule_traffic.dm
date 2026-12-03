// MULE traffic (bot_mule_traffic.dm): a MULE on the move is walked behind or stepped aside for, and smashed by somebody in a hurry on the
// wrong side of the law. Bot Watch batches watch5 and watch6 (2026-12-03): 170 "giving up - can't get past the MULEbot" in 24 rounds,
// nearly all at a MULE driving by.

/// An errand that isn't an everyday one: a traitor's own business (would_smash_mule())
/datum/bot_goal/walk_up_to/hurried
	lawful = FALSE
	doing = "in a hurry"

/datum/bot_scenario/mule_traffic
	job = "Assistant"
	time_limit = 25 SECONDS
	var/mob/living/simple_animal/bot/mulebot/mule
	/// The markers: where the MULE starts and drives to, and where the bot's going
	var/mule_at = "q"
	var/mule_to = "h"
	var/goal_at = "G"

/// The MULE and its route before the settle: the route search can sleep, and the gym issued the bot's goal in it with the MULE still parked
/datum/bot_scenario/mule_traffic/setup()
	mule = new(first_marker(mule_at))
	mule.auto_return = FALSE
	mule.home_destination = null
	mule.AIStatus = AI_ON
	mule.on = TRUE
	mule.mode = BOT_IDLE
	mule.target = first_marker(mule_to)
	mule.destination = "the far end"
	mule.calc_path()
	log_line("MULE route: [length(mule.path)] tiles")

/// Off it goes as the bot gets its errand
/datum/bot_scenario/mule_traffic/post_spawn()
	mule.mode = BOT_DELIVER

/datum/bot_scenario/mule_traffic/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker(goal_at))

/// It gave the walk up at the MULE ("giving up - can't get past the MULEbot")
/datum/bot_scenario/mule_traffic/proc/gave_up_on_mule()
	return LAZYACCESS(brain.failed_blockers, mule) || findtext(brain.last_path_fail_reason, "MULE")

/datum/bot_scenario/mule_traffic/proc/mule_smashed()
	return QDELETED(mule) || mule.stat == DEAD

/datum/bot_scenario/mule_traffic/proc/at_goal()
	return get_dist(bot, first_marker(goal_at)) <= 1

/datum/bot_scenario/mule_traffic/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(mule_smashed())
		fail_reason = "smashed the MULE on an everyday errand"
		return BOT_GYM_FAIL
	if(gave_up_on_mule())
		fail_reason = "gave up getting past the MULE ([brain.last_path_fail_reason])"
		return BOT_GYM_FAIL
	if(at_goal() && mule.x < bot.x)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/mule_traffic/on_timeout()
	fail_reason = at_goal() ? "got there, but the MULE never got past it" : "never got there ([brain.last_path_fail_reason || "no give-up"])"
	return BOT_GYM_FAIL

/datum/bot_scenario/mule_traffic/release_run()
	if(!QDELETED(mule))
		qdel(mule)

/// Walked behind it: a MULE driving on ahead the same way, turning off into a bay at the end
/datum/bot_scenario/mule_traffic/behind
	name = "mule: a MULE driving on ahead down a one-wide hall is walked behind, not given up on"
	desc = "A one-wide hall, a MULE one tile ahead of the bot driving the same way and turning off into a bay at the end. The bot walks behind it and on past the bay; it doesn't bump it three times and give the walk up."
	layout = list(
		"##########",
		"#####h####",
		"#Bq.....G#",
		"##########")

/datum/bot_scenario/mule_traffic/behind/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(mule_smashed())
		fail_reason = "smashed the MULE on an everyday errand"
		return BOT_GYM_FAIL
	if(gave_up_on_mule())
		fail_reason = "gave up getting past the MULE ([brain.last_path_fail_reason])"
		return BOT_GYM_FAIL
	return at_goal() ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Followed to the end: the same down a hall long enough that the MULE is driving on ahead of it for well over the wait's 8 s. Batch mule1
/// (2026-12-03): bots walking behind a MULE gave their errands up 8 s after they started following it, the MULE still driving on.
/datum/bot_scenario/mule_traffic/behind/long_hall
	name = "mule: a MULE driving on ahead down a long one-wide hall is followed to the end, not given up on after 8 s"
	desc = "A one-wide hall of 25 tiles, a MULE one tile ahead of the bot driving the same way into a bay near the far end. The bot walks behind it all the way (well over 8 s) and on past the bay."
	time_limit = 40 SECONDS
	layout = list(
		"##############################",
		"##########################h###",
		"#Bq.........................G#",
		"##############################")

/// Stepped aside: a MULE coming at it down a hall with doorways off it
/datum/bot_scenario/mule_traffic/head_on
	name = "mule: a MULE coming at it down a hall is stepped aside for, then on"
	desc = "A one-wide hall with a doorway every other tile, the MULE driving at the bot from the far end. The bot steps into a doorway, lets it by and goes on to the far end."
	// The MULE parks in the dead end past the bot, and the bot starts under a doorway: with the MULE driving to the bot's own tile in the
	// dead end, a bot that stood a moment before its first step (a person's pause) had nowhere to go, and the full gym failed it once in a
	// few hundred runs (2026-12-03).
	layout = list(
		"############",
		"##.#.#.#.###",
		"#hB......qG#",
		"############")

/// Backed off to a gap: the same in a one-wide hall with one gap behind it, a toolbox in hand (crew don't smash a MULE on an errand)
/datum/bot_scenario/mule_traffic/back_to_the_gap
	name = "mule: a MULE coming at it down a one-wide hall: back to the gap, let it by, on (a toolbox in hand isn't used on it)"
	desc = "A one-wide hall with one gap three tiles behind the bot, the MULE driving at it from the far end. An assistant with a toolbox on an everyday errand backs to the gap, steps in, lets the MULE by and goes on. It doesn't smash it."
	kit_hands = list(/obj/item/storage/toolbox/mechanical)
	layout = list(
		"#############",
		"###n#########",
		"#h....B...qG#",
		"#############")

/// Smashed: a traitor in a hurry with a toolbox, the MULE coming at it in a one-wide hall
/datum/bot_scenario/mule_traffic/traitor_smashes
	name = "mule: a traitor in a hurry smashes a MULE coming at it in a one-wide hall"
	desc = "A one-wide hall with nowhere to step aside, the MULE driving at the bot. A traitor on its own business with a toolbox in hand smashes the MULE and goes on, rather than giving the walk up."
	kit_hands = list(/obj/item/storage/toolbox/mechanical)
	layout = list(
		"###########",
		"#hB.....qG#",
		"###########")

/datum/bot_scenario/mule_traffic/traitor_smashes/post_spawn()
	..()
	brain.set_playstyle(BOT_STYLE_NORMAL)
	brain.become_traitor()

/datum/bot_scenario/mule_traffic/traitor_smashes/make_goal()
	return new /datum/bot_goal/walk_up_to/hurried(first_marker(goal_at))

/datum/bot_scenario/mule_traffic/traitor_smashes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(gave_up_on_mule())
		fail_reason = "gave up getting past the MULE ([brain.last_path_fail_reason])"
		return BOT_GYM_FAIL
	return mule_smashed() && at_goal() ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/mule_traffic/traitor_smashes/on_timeout()
	fail_reason = mule_smashed() ? "smashed it, but never got there" : "never smashed the MULE ([brain.last_path_fail_reason || "no give-up"])"
	return BOT_GYM_FAIL

/// Stood in its route with nothing to do: the MULE gets by
/datum/bot_scenario/mule_traffic/idle_in_route
	name = "mule: a bot stood in a MULE's route lets it by"
	desc = "A two-wide hall, the bot stood idle on the MULE's line. The MULE reaches the far end within 15 seconds: it isn't held up by somebody stood there."
	time_limit = 15 SECONDS
	layout = list(
		"##########",
		"#q...B..h#",
		"#........#",
		"##########")

/datum/bot_scenario/mule_traffic/idle_in_route/make_goal()
	return null

/datum/bot_scenario/mule_traffic/idle_in_route/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return get_turf(mule) == first_marker(mule_to) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/mule_traffic/idle_in_route/on_timeout()
	fail_reason = "the MULE was held up: [get_dist(mule, first_marker(mule_to))] tiles short, blocked [mule.blockcount] times (bot at [bot_coord(get_turf(bot))])"
	return BOT_GYM_FAIL
