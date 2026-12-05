// Bot gym scenarios from the 2026-12-05 bot round (bm8), area service: botany, the bar, the kitchen, the janitor, the clown and mime, job extras.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// The janitor: no mop to be had
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run5, the janitor Blake Ferreira: her mop was on the floor of a maintenance corridor she had no way to, and for forty
/// minutes every round she set off on (38 of them) ended the moment a stain came in sight, with no mop to take it up, and was followed by
/// another round. Three tiles mopped in all. A janitor with no mop on the station goes on no rounds for stains (a dead tube is another thing).
/datum/bot_scenario/janitor_no_mop
	name = "janitor: with a stain in sight and no mop on the station it doesn't go on round after round"
	desc = "A room with a stain in it and no mop, no bucket and no tap: nothing the janitor could clean it with. It doesn't set off on a round of the halls every half minute only to stop at the sight of the stain."
	job = "Janitor"
	time_limit = 150 SECONDS
	strict_mess = TRUE
	layout = list(
		"#############",
		"#B.......o..#",
		"#...........#",
		"#############")
	var/patrols = 0
	var/last_due = 0

/datum/bot_scenario/janitor_no_mop/setup()
	place("o", new /obj/effect/decal/cleanable/blood(first_marker("o")))

/datum/bot_scenario/janitor_no_mop/make_goal()
	return null

/datum/bot_scenario/janitor_no_mop/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// A round that starts puts the next one 30 seconds on; one it won't start puts it minutes on
	var/due = brain.janitor_next_patrol
	if(due != last_due)
		if(due - world.time <= 31 SECONDS)
			patrols++
		last_due = due
	if(patrols >= 3)
		fail_reason = "went on [patrols] rounds of the halls with a stain in sight and nothing to clean it with"
		return BOT_GYM_FAIL
	// The duty's own tick, which comes every few seconds on a station
	if(!(brain.state == BOT_STATE_GOAL && brain.current_goal))
		var/datum/bot_duty/janitor/duty = bot_duty_of(/datum/bot_duty/janitor)
		duty.try_start(brain)
	return world.time - start_time >= 100 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The same janitor, called to a mess over the radio or in the corridor: it doesn't say it's on its way with no mop to be had.
/datum/bot_scenario/chat/request/janitor/no_mop
	name = "call: a janitor with no mop on the station doesn't say it's coming to a mess"
	desc = "A crew member by a pool of blood asks for the janitor, and there is no mop, no bucket and no tap in the place. The janitor leaves the call to someone who can do something about it, rather than saying it's coming."
	layout = list(
		"###########",
		"#B.....Co.#",
		"###########")
	time_limit = 40 SECONDS

/datum/bot_scenario/chat/request/janitor/no_mop/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(acknowledged())
		fail_reason = "said it was on its way to a mess with no mop to clean it with"
		return BOT_GYM_FAIL
	return world.time - start_time >= 25 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING
