// Playing the revolution. Head revolutionaries are the game's own: a flash, and anybody conscious who gets flashed by one in
// the face joins, unless they're Command or have a mindshield in them. So a head revolutionary keeps its job for a while, and
// catches people on their own. Once there's enough of them, or it's been long enough, the whole lot go after the heads of staff,
// which is what the team's objectives ask for (/datum/objective/mutiny). Everybody else finds out the way anybody does.
//
// Entry points: bot_start_revolution() or a head revolutionary's on_gain() starts the clock; /datum/bot_duty/revolution is asked every
// 10-30 s: recruiting (heads only), then the uprising.

/// The earliest anybody gets flashed, after the revolution starts.
#define BOT_REV_SETTLE_IN (5 MINUTES)
#define BOT_REV_RECRUIT_GAP (2 MINUTES)
/// How many of them before it stops being a secret.
#define BOT_REV_ENOUGH 6
/// Or how long.
#define BOT_REV_UPRISING_AFTER (18 MINUTES)
#define BOT_REV_RANGE 80

/datum/bot_brain
	/// When it next thinks about the revolution.
	var/rev_next_work = 0
	/// People it's flashed over to the cause.
	var/recruited = 0

/// Makes `count` of the crew's bots head revolutionaries, chosen at random. Returns the ones it made.
/proc/bot_start_revolution(count)
	. = list()
	var/list/candidates = list()
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.bot_brain && H.mind && H.stat != DEAD && bot_traitor_job_allowed(H.mind.assigned_role) && !length(H.mind.antag_datums) && !HAS_TRAIT(H, TRAIT_MINDSHIELD))
			candidates += H
	if(!length(candidates))
		return
	var/datum/team/revolution/team = new
	team.update_objectives()
	team.update_heads()
	GLOB.bot_rev_started = world.time
	while(length(candidates) && length(.) < count)
		var/mob/living/carbon/human/H = pick_n_take(candidates)
		var/datum/antagonist/rev/head/leader = new
		leader.give_flash = TRUE
		H.bot_brain.being_issued_kit = TRUE
		H.mind.add_antag_datum(leader, team)
		H.bot_brain.being_issued_kit = FALSE
		H.bot_brain.rev_next_work = world.time + BOT_REV_SETTLE_IN + rand(0, 3 MINUTES)
		bot_log(H.bot_brain, "I'm a head revolutionary")
		. += H

GLOBAL_VAR_INIT(bot_rev_started, 0)

/// A head revolutionary from the round type (bot_round_type.dm) or an admin: it keeps its job a while first, as bot_start_revolution()'s do.
/datum/antagonist/rev/head/on_gain()
	. = ..()
	var/mob/living/carbon/human/H = owner?.current
	if(!istype(H) || !H.bot_brain || H.bot_brain.rev_next_work)
		return
	if(!GLOB.bot_rev_started)
		GLOB.bot_rev_started = world.time
	H.bot_brain.rev_next_work = world.time + BOT_REV_SETTLE_IN + rand(0, 3 MINUTES)
	bot_log(H.bot_brain, "I'm a head revolutionary")

/// Null if it isn't one: has_antag_datum() says 0, and ?. takes that for something to read.
/datum/bot_brain/proc/rev_datum()
	return owner.mind?.has_antag_datum(/datum/antagonist/rev) || null

/// The nearest head of staff still standing that it can get to.
/datum/bot_brain/proc/find_head_of_staff(datum/team/revolution/team)
	var/mob/living/carbon/human/best
	for(var/datum/objective/mutiny/O in team.objectives)
		var/mob/living/carbon/human/H = O.target?.current
		if(!istype(H) || H.stat == DEAD || H.z != owner.z || get_dist(owner, H) > BOT_REV_RANGE)
			continue
		if((!best || get_dist(owner, H) < get_dist(owner, best)) && can_walk_lawfully_to(H))
			best = H
	return best

/// Somebody on their own who could be brought round. The nearest few.
/datum/bot_brain/proc/find_recruit(datum/antagonist/rev/R)
	var/list/options = list() //mob -> how far off
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H == owner || !H.mind || H.stat != CONSCIOUS || H.z != owner.z || H.mind.has_antag_datum(/datum/antagonist/rev))
			continue
		if(get_dist(owner, H) <= BOT_REV_RANGE && R.can_be_converted(H))
			options[H] = get_dist(owner, H)
	var/tries = 0
	while(length(options) && tries++ < 4)
		var/mob/living/carbon/human/nearest
		for(var/mob/living/carbon/human/H as anything in options)
			if(!nearest || options[H] < options[nearest])
				nearest = H
		options -= nearest
		if(can_walk_lawfully_to(nearest))
			return nearest
	return null

/// The revolution, asked every 10-30 s of a revolutionary: the uprising once there are enough of them (or it's late), and for a head, recruiting.
/datum/bot_duty/revolution
	name = "the revolution"
	tier = BOT_DUTY_URGENT
	priority = 20
	interval_min = 100
	interval_max = 300

/// Uprising against the nearest head of staff it can walk to; otherwise a head revolutionary flashes the nearest recruit it can reach.
/datum/bot_duty/revolution/try_start(datum/bot_brain/bot)
	if(world.time < bot.rev_next_work)
		return FALSE
	var/datum/antagonist/rev/R = bot.rev_datum()
	if(!R?.rev_team)
		return FALSE
	var/datum/team/revolution/team = R.rev_team
	if(length(team.members) >= BOT_REV_ENOUGH || world.time > GLOB.bot_rev_started + BOT_REV_UPRISING_AFTER)
		var/mob/living/carbon/human/head = bot.find_head_of_staff(team)
		if(head && bot.assign_goal(new /datum/bot_goal/traitor_kill/uprising(head)))
			return TRUE
	if(!istype(R, /datum/antagonist/rev/head))
		return FALSE
	bot.rev_next_work = world.time + BOT_REV_RECRUIT_GAP
	var/mob/living/carbon/human/H = bot.find_recruit(R)
	return H ? bot.assign_goal(new /datum/bot_goal/traitor_kill/recruit(H)) : FALSE

/// Somebody caught on their own, and a flash in the face.
/datum/bot_goal/traitor_kill/recruit
	doing = "looking for somebody"
	/// Who it's flashing.
	var/mob/living/carbon/human/mark

/// `H`: who to flash.
/datum/bot_goal/traitor_kill/recruit/New(mob/living/carbon/human/H)
	. = ..(null)
	mark = H

/// The recruit.
/datum/bot_goal/traitor_kill/recruit/victim()
	return mark

/// Stalk until there's a moment, then flash.
/datum/bot_goal/traitor_kill/recruit/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/traitor_kill/S = new
	S.steps = list(new /datum/bot_step/paced/stalk(), new /datum/bot_step/paced/flash_recruit())
	return list(S)

/// Nothing: the next recruit is rev_next_work's.
/datum/bot_goal/traitor_kill/recruit/on_give_up(datum/bot_brain/bot)
	return

/// The flash in the face.
/datum/bot_step/paced/flash_recruit
	max_clicks = 4

/// A flash a click, up to four. FALSE once they've turned, or the flash is burnt out or they're out of reach.
/datum/bot_step/paced/flash_recruit/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	var/mob/living/carbon/human/V = G?.victim()
	var/obj/item/assembly/flash/flash = bot.find_carried_tool(/obj/item/assembly/flash)
	if(QDELETED(V) || !flash || flash.burnt_out || V.mind?.has_antag_datum(/datum/antagonist/rev) || !bot.owner.Adjacent(V))
		return FALSE
	bot.use_item_on(flash, V)
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	wait_for = CLICK_CD_MELEE
	return TRUE

/// SUCCESS if they joined (counted).
/datum/bot_step/paced/flash_recruit/finish(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	var/mob/living/carbon/human/V = G?.victim()
	if(!V?.mind?.has_antag_datum(/datum/antagonist/rev))
		return GOAL_STEP_FAIL
	bot.recruited++
	bot_tally("flashed over to the revolution")
	bot_log(bot, "brought [V] over to the revolution")
	return GOAL_STEP_SUCCESS

/// In the open, by now. Fists if that's all there is: there's a lot of them.
/datum/bot_goal/traitor_kill/uprising
	doing = "going after a head of staff"
	/// The head of staff it's after.
	var/mob/living/carbon/human/head

/// `H`: the head of staff.
/datum/bot_goal/traitor_kill/uprising/New(mob/living/carbon/human/H)
	. = ..(null)
	head = H

/// The head.
/datum/bot_goal/traitor_kill/uprising/victim()
	return head

/// Go after them, strike.
/datum/bot_goal/traitor_kill/uprising/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/traitor_kill/S = new
	S.steps = list(new /datum/bot_step/paced/go_after(), new /datum/bot_step/paced/strike())
	return list(S)

/// A minute before the next try.
/datum/bot_goal/traitor_kill/uprising/on_give_up(datum/bot_brain/bot)
	bot.rev_next_work = world.time + 1 MINUTES

/// Counted.
/datum/bot_goal/traitor_kill/uprising/on_success(datum/bot_brain/bot)
	bot_tally("heads of staff brought down")

/// Following the victim until it's beside them.
/datum/bot_step/paced/go_after
	max_clicks = 100
	/// Whether it got beside them.
	var/caught_up = FALSE

/// Not there yet.
/datum/bot_step/paced/go_after/start(datum/bot_brain/bot)
	caught_up = FALSE
	return TRUE

/// A look every two seconds; FALSE once beside them, or with no way (by doors its card opens) or they're gone.
/datum/bot_step/paced/go_after/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	var/mob/living/V = G?.victim()
	var/turf/there = get_turf(V)
	if(!there || V.stat == DEAD || there.z != bot.owner.z || !isturf(V.loc))
		return FALSE
	if(bot.owner.Adjacent(V))
		caught_up = TRUE
		return FALSE
	// Only by what it's seen (foundation/hunt.dm): the head, where they just were, or a search from their office. It followed the head about by
	// their position wherever they were, a walk straight to somebody it couldn't see.
	var/atom/go = bot.mark_whereabouts(G, V)
	if(!go)
		if(bot.search_for_mark(G, V))
			wait_for = 10
			return TRUE
		return FALSE
	if(bot.pursuing_kind != "follow" || bot.pursue_target != go)
		if(!bot.can_walk_lawfully_to(go))
			return FALSE
		bot.pursue(go, "follow", force = TRUE)
	wait_for = 20
	return TRUE

/// SUCCESS if it caught up.
/datum/bot_step/paced/go_after/finish(datum/bot_brain/bot)
	bot.stop_pursuit()
	return caught_up ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

#undef BOT_REV_SETTLE_IN
#undef BOT_REV_RECRUIT_GAP
#undef BOT_REV_ENOUGH
#undef BOT_REV_UPRISING_AFTER
#undef BOT_REV_RANGE

// A revolutionary is promoted to head revolutionary, every thirty seconds, when the leadership's thinner than it ought to be (revolution.dm
// update_heads()). It picks from the members who are up, not restrained, and have a CLIENT with the antag preference ticked. A bot has
// neither, so the revolution's leaders, once they were killed or arrested, were never replaced by one of the bot revolutionaries
// (and bots read as connected everywhere else: is_bot_crew(), bot_identity.dm). A bot has no preferences to look at: it's a
// revolutionary because the round made it one.
/datum/team/revolution/update_heads()
	if(SSticker.HasRoundStarted())
		var/list/datum/mind/head_revolutionaries = head_revolutionaries()
		var/list/datum/mind/heads = SSjob.get_all_heads()
		var/list/sec = SSjob.get_all_sec()

		if(head_revolutionaries.len < max_headrevs && head_revolutionaries.len < round(heads.len - ((8 - sec.len) / 3)))
			var/list/datum/mind/non_heads = members - head_revolutionaries
			var/list/datum/mind/promotable = list()
			var/list/datum/mind/nonhuman_promotable = list()
			for(var/datum/mind/khrushchev in non_heads)
				var/mob/living/K = khrushchev.current
				if(K && !K.incapacitated() && !K.restrained() && K.stat != DEAD && (K.client || K.is_bot_crew()))
					if(K.is_bot_crew() || (ROLE_REV in K.client.prefs.be_special))
						if(ishuman(K))
							promotable += khrushchev
						else
							nonhuman_promotable += khrushchev
			if(!promotable.len && nonhuman_promotable.len) //if only nonhuman revolutionaries remain, promote one of them to the leadership.
				promotable = nonhuman_promotable
			if(promotable.len)
				var/datum/mind/new_leader = pick(promotable)
				var/datum/antagonist/rev/rev = new_leader.has_antag_datum(/datum/antagonist/rev)
				rev.promote()

	addtimer(CALLBACK(src,PROC_REF(update_heads)),HEAD_UPDATE_PERIOD,TIMER_UNIQUE)
