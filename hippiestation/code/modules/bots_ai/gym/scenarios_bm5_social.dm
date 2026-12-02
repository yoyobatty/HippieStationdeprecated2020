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

// ---------------------------------------------------------------------------------------------
// A delivered crate under its MULE (bot_collabs.dm collect_delivery)
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1, runs 2 and 8: the MULE sets a crate down on its own tile and sits there a while; the crate won't open with it stood on it (closets.dm
/// can_open()). Three crew went for the glass sheets crate at Medbay's beacon four times each in ten minutes, each time "interact" failed.
/datum/bot_scenario/duty/collect_under_mule
	name = "social: a delivered crate with the MULE still stood on it is left, then unpacked once it's gone"
	desc = "Silver for Science is on the floor under the MULE that set it down. The scientist leaves it be while the MULE's there (no goal on it, nothing given up for two minutes), and opens it and takes the silver out once the MULE has driven off."
	duty_type = /datum/bot_duty/collect_delivery
	job = "Scientist"
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#B....Q..#",
		"##########")
	var/obj/structure/closet/crate/crate
	var/mob/living/simple_animal/bot/mulebot/mule
	var/leaves_at

/datum/bot_scenario/duty/collect_under_mule/setup()
	arena_area.department = "science"
	mule = new(first_marker("Q"))
	mule.auto_return = FALSE
	mule.home_destination = null
	crate = new(get_turf(mule))
	crate.name = "silver sheets crate"
	new /obj/item/stack/sheet/mineral/silver(crate, 20)
	GLOB.bot_delivered_crates[crate] = list("science", null)

/datum/bot_scenario/duty/collect_under_mule/post_spawn()
	leaves_at = world.time + 12 SECONDS

/datum/bot_scenario/duty/collect_under_mule/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_turf(mule) == get_turf(crate))
		if(istype(brain.current_goal, /datum/bot_goal/unpack_crate) || LAZYACCESS(brain.unpack_blocked, REF(crate)))
			fail_reason = "went for the crate with the MULE stood on it, and it wouldn't open"
			return BOT_GYM_FAIL
		if(world.time >= leaves_at)
			mule.forceMove(get_step(mule, EAST)) //driven off
		return BOT_GYM_PENDING
	if(!(crate in GLOB.bot_delivered_crates) && crate.opened)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/collect_under_mule/on_timeout()
	fail_reason = crate.opened ? "opened it but left it on the list" : "never opened the crate once the MULE had gone"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/collect_under_mule/release_run()
	GLOB.bot_delivered_crates -= crate
	return ..()
