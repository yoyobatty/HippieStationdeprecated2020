// ID checks (jobs scope wave 2 task 26). An officer between calls patrolled or stood about; nobody ever looked at an ID, so a traitor
// wearing the Captain's could walk the station. What an officer at a checkpoint does on a quiet shift: stands at the post a couple of
// minutes, and asks the people passing for ID, a look at the card against the face.
//
//  - no ID: told to get one from the HoP
//  - somebody else's: a head's card (or one with the Captain's access) is a theft and they're arrested; anybody else's is noted on their
//    record, and they're told
//  - their own: on their way
//
// Entry points: the id_check duty and goal.

/// Somebody checked is let be this long, by every officer.
#define BOT_ID_CHECK_REST (10 MINUTES)
/// At the post with nobody to ask: how long before it gives the post up (nobody's coming), how often it takes a step (off the post and
/// back, so never still for more than a few seconds), and how far from the post that step may take it (tiles). It stood still for the
/// whole 90-180 s it held the post:
/// bm5_after_1's idle_scan had 198 stretches of 8 s or more on this goal, 10,173 s of them, up to 173 s.
#define BOT_ID_CHECK_QUIET (60 SECONDS)
#define BOT_ID_FIDGET_MIN (2 SECONDS)
#define BOT_ID_FIDGET_MAX (4 SECONDS)
#define BOT_ID_PACE 2

/// person (REF) -> when they may be asked again
GLOBAL_LIST_EMPTY(bot_id_checked)

/// The jobs whose cards nobody else should be wearing.
GLOBAL_LIST_INIT(bot_head_jobs, list("Captain", "Head of Personnel", "Head of Security", "Research Director", "Chief Engineer", "Chief Medical Officer", "Quartermaster"))

/// A post to stand at: a checkpoint, the gym arena in a test.
/datum/bot_brain/proc/id_check_post()
	if(gym_run)
		return get_turf(owner)
	var/list/posts = list()
	for(var/area/security/checkpoint/A in GLOB.sortedAreas)
		if(A.z != my_z())
			continue
		for(var/turf/open/floor/T in A)
			if(!T.density && !(locate(/obj/structure/table) in T) && !(locate(/obj/machinery) in T))
				posts += T
				break
	while(length(posts))
		var/turf/T = pick_n_take(posts)
		if(get_dist(owner, T) <= 60 && can_walk_lawfully_to(T))
			return T
	return null

/// Somebody passing it might ask: close, up and about, not Security, not asked lately.
/datum/bot_brain/proc/id_check_candidate()
	for(var/mob/living/carbon/human/H in view(4, owner))
		if(H == owner || H.stat != CONSCIOUS || H.restrained() || !H.client && !H.bot_brain)
			continue
		if(GLOB.bot_id_checked[REF(H)] > world.time)
			continue
		var/datum/bot_brain/B = H.bot_brain
		if(B?.is_security_job() || B?.gone_loud())
			continue
		return H
	return null

/datum/bot_duty/id_check
	name = "checking IDs"
	jobs = list("Security Officer")
	tier = BOT_DUTY_WORK
	priority = 8
	interval_min = 3000
	interval_max = 6000

/datum/bot_duty/id_check/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.dangerous_suspect_in_sight() || bot.is_bot_traitor())
		return FALSE
	var/turf/T = bot.id_check_post()
	if(!T)
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/id_check(T))

/datum/bot_goal/id_check
	lawful = TRUE
	doing = "checking IDs"
	var/turf/post
	var/until
	var/checked = 0
	/// When it last had somebody to ask (or got to the post), and when it next shifts about
	var/last_company = 0
	var/next_fidget = 0

/datum/bot_goal/id_check/New(turf/T)
	. = ..()
	post = T
	target = T

/datum/bot_goal/id_check/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/id_check/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	switch(step.stage)
		if("start")
			if(get_dist(H, post) > 1)
				return step.go_to(bot, post)
			until = world.time + (bot.gym_run ? 40 SECONDS : rand(90, 180) SECONDS)
			last_company = world.time
			step.stage = "post"
			bot_log(bot, "IDCHECK: at my post in [get_area_name(post, TRUE)]")
			return step.again(bot, 1 SECONDS)
		if("post")
			if(world.time > until || checked >= 4)
				return GOAL_STEP_SUCCESS
			var/mob/living/carbon/human/who = bot.id_check_candidate()
			if(!who)
				step.actions = min(step.actions, 60) //standing about isn't running out of looks
				if(world.time - last_company > BOT_ID_CHECK_QUIET)
					bot_log(bot, "IDCHECK: nobody's come by in a minute - back to the rounds")
					return GOAL_STEP_SUCCESS
				fidget(bot)
				return step.again(bot, 2 SECONDS)
			last_company = world.time
			GLOB.bot_id_checked[REF(who)] = world.time + BOT_ID_CHECK_REST
			target = who
			step.tries = 0
			step.stage = "ask"
			H.face_atom(who)
			bot_say(H, pick("ID, please, [who.name].", "Hold on. Can I see your ID?", "Routine check. ID?"))
			if(who.bot_brain)
				who.bot_brain.stand_still_until = max(who.bot_brain.stand_still_until, world.time + 5 SECONDS) //stops a moment, as anybody does when Security asks
			return step.again(bot, 2 SECONDS)
		if("ask")
			var/mob/living/carbon/human/who = target
			if(QDELETED(who) || get_dist(H, who) > 4)
				step.stage = "post"
				return step.again(bot, 1 SECONDS)
			checked++
			bot.human_pause(who)
			judge_id(bot, who)
			step.stage = "post"
			return step.again(bot, 3 SECONDS)
	return GOAL_STEP_FAIL

/// Stood at the post with nobody to ask: a person shifts about, takes a step off and a step back, turns to look up and down the
/// corridor. Away from the post it steps back; at it, it steps off to a free tile within BOT_ID_PACE of it. A turn alone isn't a
/// movement to anybody watching for a freeze, so every go is a step.
/datum/bot_goal/id_check/proc/fidget(datum/bot_brain/bot)
	if(world.time < next_fidget)
		return
	next_fidget = world.time + rand(BOT_ID_FIDGET_MIN, BOT_ID_FIDGET_MAX)
	var/mob/living/carbon/human/H = bot.owner
	var/turf/here = get_turf(H)
	if(!here || H.incapacitated() || H.pulling)
		return
	if(here != post)
		step_towards(H, post)
		H.setDir(pick(GLOB.cardinals))
		return
	var/list/open = list()
	for(var/d in GLOB.cardinals)
		var/turf/T = get_step(here, d)
		if(T && !T.density && !is_blocked_turf(T, TRUE) && !bot_turf_is_deadly(T) && get_dist(T, post) <= BOT_ID_PACE)
			open += T
	if(length(open))
		step_towards(H, pick(open))

/// The card against the face.
/datum/bot_goal/id_check/proc/judge_id(datum/bot_brain/bot, mob/living/carbon/human/who)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/item/card/id/card = who.wear_id?.GetID()
	// "Unknown" for a face behind a mask or a helmet: get_face_name(null) is get_face_name() (a null argument takes the default), and it
	// made everybody masked somebody else (24 "stolen IDs" in the w1e batch, a Captain in a hardsuit wearing "Rowan Kessler's ID")
	var/face = who.get_face_name("")
	bot_tally("ID checks")
	if(!card)
		bot_say(H, pick("No ID? Get one from the HoP.", "You need an ID on you. Head of Personnel, today."))
		bot_log(bot, "IDCHECK: [who] has no ID")
		bot.telemetry_event("id_check", list("result" = "none"))
		return
	if(!face)
		bot_say(H, pick("Mask off a second? ...Fine, go on.", "Can't see your face, but alright. On your way."))
		bot_log(bot, "IDCHECK: [who] - face hidden, let by on [card.registered_name]'s ID")
		bot.telemetry_event("id_check", list("result" = "masked"))
		return
	if(card.registered_name == face)
		bot_say(H, pick("Thanks, on your way.", "All good.", "Go ahead."))
		bot_log(bot, "IDCHECK: [who] - [card.registered_name], fine")
		bot.telemetry_event("id_check", list("result" = "own"))
		return
	var/heads = (card.assignment in GLOB.bot_head_jobs) || (ACCESS_CAPTAIN in card.access)
	bot_log(bot, "IDCHECK: [face] is wearing [card.registered_name]'s ID ([card.assignment])")
	bot.telemetry_event("id_check", list("result" = heads ? "head" : "other"))
	bot_tally("stolen IDs caught")
	if(heads)
		bot.file_crime(who, "Theft", "Caught wearing [card.registered_name]'s ID ([card.assignment]) at a checkpoint.", BOT_CRIME_MAJOR)
		bot_say(H, ":s [face]'s wearing the [card.assignment]'s ID, [get_area_name(H, TRUE)]. Detaining.")
		if(!bot.begin_arrest(who))
			bot_log(bot, "IDCHECK: couldn't take [face] in: [bot.arrest_refusal_note]") //wanted on the record, for whoever can
		return
	bot.file_crime(who, "Theft", "Wearing [card.registered_name]'s ID at a checkpoint.", BOT_CRIME_MINOR)
	bot_say(H, pick("That's not your ID, [face]. Get your own from the HoP, and give that one back.", "This says [card.registered_name]. You're not [card.registered_name]. It's going on your record."))

#undef BOT_ID_CHECK_REST
#undef BOT_ID_CHECK_QUIET
#undef BOT_ID_FIDGET_MIN
#undef BOT_ID_FIDGET_MAX
#undef BOT_ID_PACE
