// Bot gym scenarios from the 2026-12-01 bot review, area "social": speech, requests, asks, favours, collaboration, witnesses, chaos, greytide and pranks.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Being walked into (bot_chatter.dm walked_into_by())
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1: "Sorry.", "Oh, sorry.", "Go ahead." and "My bad." were 2,311 of the crew's 14,270 lines, and one bot said "Sorry." twelve times in
/// ten minutes. Somebody says it to the odd person who bumps them, not to every bump.
/datum/bot_scenario/chat/bump_apologies
	name = "social: walked into forty times, a bot steps aside every time and says sorry now and then, not every time"
	desc = "A crew member walks into the bot forty times in a few seconds (each a step aside for them, as living/MobBump() asks of it). It gives way every time, and says sorry at most once in the first couple of minutes, where it used to say it a quarter of the time (about ten of forty) in four stock lines."
	layout = list(
		"#############",
		"#...........#",
		"#..B..C.....#",
		"#...........#",
		"#...........#",
		"#############")
	time_limit = 12 SECONDS
	var/says = 0
	var/bumps = 0

/datum/bot_scenario/chat/bump_apologies/post_spawn()
	..()
	RegisterSignal(bot, COMSIG_MOB_SAY, PROC_REF(count_say))
	addtimer(CALLBACK(src, PROC_REF(bump_it)), 2 SECONDS)

/datum/bot_scenario/chat/bump_apologies/proc/count_say(datum/source, list/speech_args)
	SIGNAL_HANDLER
	says++

/// Walks into it from its west side, over and over (walked_into_by()'s own second between bumps is let by: it's the apology's gap that's tested).
/datum/bot_scenario/chat/bump_apologies/proc/bump_it()
	if(result != BOT_GYM_PENDING || QDELETED(bot) || QDELETED(visitor))
		return
	for(var/i in 1 to 40)
		brain.last_made_way = 0
		var/turf/beside = get_step(bot, WEST)
		if(!beside || beside.density)
			beside = get_step(bot, EAST)
		if(!beside || beside.density)
			continue
		visitor.forceMove(beside)
		brain.walked_into_by(visitor)
		bumps++

/datum/bot_scenario/chat/bump_apologies/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bumps)
		return BOT_GYM_PENDING
	if(says > 1)
		fail_reason = "said something [says] times in [bumps] bumps"
		return BOT_GYM_FAIL
	return world.time > start_time + 6 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/bump_apologies/on_timeout()
	fail_reason = bumps ? "timed out" : "never got bumped"
	return BOT_GYM_FAIL
