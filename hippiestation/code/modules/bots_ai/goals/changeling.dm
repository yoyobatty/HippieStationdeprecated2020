// Playing a changeling. The real antagonist datum, with the game's own objectives, gone about with the same buttons a player has
// (try_to_sting(), changeling_power.dm).
//
//  - It gets on with its job for a while, then goes looking for somebody on their own, with an arm blade grown at the last moment.
//  - Once they're down it takes a kill grip, which is what Absorb DNA asks for, and that's fifteen seconds of holding still: long
//    enough to get caught at it, the way it is for anybody.
//  - Beaten down itself, it goes into Reviving Stasis, plays dead, and gets back up when that's ready.
//  - Kill objectives go the same way, and steal objectives go through the traitor's goal. Those it has no way of doing yet are
//    left alone, as with traitors (goals/traitor.dm).
//
// Entry points: bot_make_changelings() or the changeling antagonist's on_gain() sets is_changeling; /datum/bot_duty/changeling asks for
// prey every 30-90 s; mind_stasis() is called from the brain's reflex loop (bot_brain.dm) when it's beaten down.

/// The earliest a changeling starts feeding, after arriving.
#define BOT_LING_SETTLE_IN (6 MINUTES)
/// Between one and the next: people notice a crew that thins out all at once.
#define BOT_LING_DIGEST (4 MINUTES)
#define BOT_LING_PARK (2 MINUTES)
/// How far it'll go after somebody.
#define BOT_LING_RANGE 60
/// How many it wants a round, objective or no objective.
#define BOT_LING_APPETITE 4

/datum/bot_brain
	/// Set when it's a changeling, so process() needn't look it up every second.
	var/is_changeling = FALSE
	/// People it's absorbed.
	var/absorbed = 0

/// Makes `count` of the crew's bots changelings, chosen at random. Returns the ones it made.
/proc/bot_make_changelings(count)
	. = list()
	var/list/candidates = list()
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.bot_brain && H.mind && H.stat != DEAD && bot_traitor_job_allowed(H.mind.assigned_role) && !length(H.mind.antag_datums))
			candidates += H
	while(length(candidates) && length(.) < count)
		var/mob/living/carbon/human/H = pick_n_take(candidates)
		H.bot_brain.become_changeling()
		. += H

/// Gives it the changeling datum, the kit that comes with it not counting as a tell.
/datum/bot_brain/proc/become_changeling()
	being_issued_kit = TRUE
	owner.mind.add_antag_datum(/datum/antagonist/changeling)
	being_issued_kit = FALSE

/// However it came about (the round type, an admin, bot_make_changelings()), a bot given the role plays it.
/datum/antagonist/changeling/on_gain()
	. = ..()
	var/mob/living/carbon/human/H = owner?.current
	if(!istype(H) || !H.bot_brain || H.bot_brain.is_changeling)
		return
	var/datum/bot_brain/B = H.bot_brain
	B.is_changeling = TRUE
	purchase_power("Arm Blade") //off the Cellular Emporium, with the points it starts with
	B.traitor_business_after = world.time + BOT_LING_SETTLE_IN + rand(0, 4 MINUTES)
	bot_log(B, "I'm a changeling: [jointext(B.objective_list(), "; ")]")

/// Its changeling datum, or null.
/datum/bot_brain/proc/ling_datum()
	return owner.mind?.has_antag_datum(/datum/antagonist/changeling) || null

/// The purchased power of that type, or null.
/datum/bot_brain/proc/ling_power(power_type)
	var/datum/antagonist/changeling/ling = ling_datum()
	return ling && (locate(power_type) in ling.purchasedpowers)

/// The button for a power. Whatever it asks for (chemicals, a grip) it checks for itself.
/datum/bot_brain/proc/ling_use(power_type, mob/living/target)
	var/datum/action/changeling/P = ling_power(power_type)
	P?.try_to_sting(owner, target)

/// Grows the blade on a free hand.
/datum/bot_brain/proc/ling_grow_blade()
	if(locate(/obj/item/melee/arm_blade) in owner.held_items)
		return
	if(owner.get_active_held_item())
		make_hand_free()
		if(owner.get_active_held_item())
			owner.swap_hand()
		if(owner.get_active_held_item())
			put_away(owner.get_active_held_item())
	ling_use(/datum/action/changeling/weapon/arm_blade)

/// The blade back in, if it's out.
/datum/bot_brain/proc/ling_retract_blade()
	var/obj/item/melee/arm_blade/blade = locate() in owner.held_items
	if(!blade)
		return
	if(owner.get_active_held_item() != blade)
		owner.swap_hand()
	ling_use(/datum/action/changeling/weapon/arm_blade)

/// Somebody to feed on, that it can walk to: the nearest few, and not Security while there's anybody else.
/datum/bot_brain/proc/find_prey()
	var/datum/antagonist/changeling/ling = ling_datum()
	if(!ling)
		return null //the datum's been taken off it (an admin's panel): no genome to feed
	var/list/options = list() //mob -> how far off
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H == owner || !H.mind || H.stat == DEAD || H.z != owner.z || H.mind.has_antag_datum(/datum/antagonist/changeling))
			continue
		var/dist = get_dist(owner, H)
		if(dist > BOT_LING_RANGE || !ling.can_absorb_dna(H, FALSE))
			continue
		options[H] = dist + ((H.mind.assigned_role in GLOB.security_positions) ? BOT_LING_RANGE : 0)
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

/// Whether it's still got a mind to feed.
/datum/bot_brain/proc/ling_still_hungry()
	return is_changeling && absorbed < BOT_LING_APPETITE

/// The hive's business, asked every 30-90 s once the settling-in's over: an absorb or kill objective, a steal goal, then feeding on anybody (up to BOT_LING_APPETITE).
/datum/bot_duty/changeling
	name = "the hive's business"
	tier = BOT_DUTY_URGENT //the work tier never comes round for anybody with a job that's never finished
	priority = 8
	interval_min = 300
	interval_max = 900

/// Every bot: a changeling made mid-round is the bot it always was (try_start() checks).
/datum/bot_duty/changeling/applies_to(datum/bot_brain/bot)
	return TRUE //a mid-round changeling's the same bot it always was: worked out in try_start()

/// The first objective not parked that has a goal, then prey. FALSE if it isn't a changeling yet.
/datum/bot_duty/changeling/try_start(datum/bot_brain/bot)
	if(!bot.is_changeling || world.time < bot.traitor_business_after)
		return FALSE
	var/datum/antagonist/changeling/ling = bot.ling_datum()
	for(var/datum/objective/O as anything in ling?.objectives)
		if(LAZYACCESS(bot.objectives_parked, O) > world.time || bot.objective_finished(O))
			continue
		var/datum/bot_goal/goal
		if(istype(O, /datum/objective/absorb) || istype(O, /datum/objective/absorb_most))
			var/mob/living/carbon/human/prey = bot.find_prey()
			if(prey)
				goal = new /datum/bot_goal/traitor_kill/ling(O, prey)
		else if(istype(O, /datum/objective/assassinate) || istype(O, /datum/objective/maroon))
			if(O.target?.current)
				goal = new /datum/bot_goal/traitor_kill/ling(O, O.target.current)
		else
			goal = bot.goal_for_objective(O)
		if(goal && bot.assign_goal(goal))
			return TRUE
	// It feeds whatever it's been told to do: an objective to extract one genome is met from the start, by its own.
	if(bot.absorbed < BOT_LING_APPETITE)
		var/mob/living/carbon/human/prey = bot.find_prey()
		if(prey)
			return bot.assign_goal(new /datum/bot_goal/traitor_kill/ling(null, prey))
	return FALSE

/// Going after prey: the blade, the blows until they're down, then the absorb.
/datum/bot_goal/traitor_kill/ling
	/// The one it's feeding on.
	var/mob/living/carbon/human/prey

/// `O`: the objective (null for plain feeding); `H`: the prey.
/datum/bot_goal/traitor_kill/ling/New(datum/objective/O, mob/living/carbon/human/H)
	. = ..(O)
	prey = H

/// The prey.
/datum/bot_goal/traitor_kill/ling/victim()
	return prey

/// Stalk, strike (until they're down, not dead), absorb.
/datum/bot_goal/traitor_kill/ling/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/traitor_kill/S = new
	S.steps = list(new /datum/bot_step/paced/stalk(), new /datum/bot_step/paced/strike/ling(), new /datum/bot_step/paced/ling_absorb())
	return list(S)

/// Parks the objective (or, with none, the whole business) BOT_LING_PARK; the blade in; lets go.
/datum/bot_goal/traitor_kill/ling/on_give_up(datum/bot_brain/bot)
	if(objective)
		LAZYSET(bot.objectives_parked, objective, world.time + BOT_LING_PARK)
	else
		bot.traitor_business_after = world.time + BOT_LING_PARK //feeding on nobody in particular: not the next look, with the same prey
	bot.ling_retract_blade()
	bot.owner.stop_pulling()

/// A BOT_LING_DIGEST wait before the next.
/datum/bot_goal/traitor_kill/ling/on_success(datum/bot_brain/bot)
	bot.traitor_business_after = world.time + BOT_LING_DIGEST + rand(0, 3 MINUTES)

/// Until they're down: it wants them in one piece.
/datum/bot_step/paced/strike/ling

/// The blade grown on a free hand.
/datum/bot_step/paced/strike/ling/start(datum/bot_brain/bot)
	bot.ling_grow_blade()
	return TRUE

/// Blows with the blade until they're down; a chase if they run. FALSE once they're down or got away.
/datum/bot_step/paced/strike/ling/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	var/mob/living/V = G?.victim()
	if(QDELETED(V) || V.stat != CONSCIOUS || !isturf(V.loc))
		return FALSE
	if(!bot.owner.Adjacent(V))
		if(get_dist(bot.owner, V) > BOT_SIGHT_RANGE)
			return FALSE //got away
		bot.combat_chase(V)
		wait_for = 5
		return TRUE
	bot.stop_pursuit()
	var/obj/item/melee/arm_blade/blade = locate() in bot.owner.held_items
	if(blade)
		bot.use_item_on(blade, V, harm = TRUE)
	else
		bot.owner.a_intent = INTENT_HARM
		bot.owner.UnarmedAttack(V, TRUE)
		bot.owner.a_intent = INTENT_HELP
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	bot.try_combat_sidestep(V)
	wait_for = CLICK_CD_MELEE
	return TRUE

/// The blade back in. SUCCESS if they're down.
/datum/bot_step/paced/strike/ling/finish(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	bot.stop_pursuit()
	bot.ling_retract_blade()
	var/mob/living/V = G?.victim()
	if(V && V.stat != CONSCIOUS)
		bot_log(bot, "[V] is down")
		return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// A pull, tightened twice to a kill grip a few seconds at a time, and then the proboscis.
/datum/bot_step/paced/ling_absorb
	max_clicks = 20
	/// Whether the absorb itself has begun.
	var/started = FALSE
	/// Times it's tightened the grab.
	var/grips = 0

/// Nothing started yet.
/datum/bot_step/paced/ling_absorb/start(datum/bot_brain/bot)
	started = FALSE
	grips = 0
	return TRUE

/// A grab tightened to a kill grip (a pause each), then Absorb DNA, and a wait through the fifteen seconds of it.
/datum/bot_step/paced/ling_absorb/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	var/mob/living/V = G?.victim()
	var/datum/antagonist/changeling/ling = bot.ling_datum()
	if(QDELETED(V) || !ling || bot.owner.stat != CONSCIOUS || !isturf(V.loc))
		return FALSE
	if(started)
		if(!ling.isabsorbing)
			return FALSE
		wait_for = 1 SECONDS
		return TRUE
	if(!bot.owner.Adjacent(V))
		if(get_dist(bot.owner, V) > BOT_SIGHT_RANGE)
			return FALSE
		bot.combat_chase(V)
		wait_for = 5
		return TRUE
	bot.stop_pursuit()
	if(bot.owner.pulling != V || bot.owner.grab_state <= GRAB_NECK)
		if(grips++ > 6)
			return FALSE
		bot.owner.a_intent = INTENT_GRAB
		INVOKE_ASYNC(V, TYPE_PROC_REF(/mob/living, grabbedby), bot.owner)
		wait_for = 35
		return TRUE
	started = TRUE
	bot_log(bot, "absorbing [V]")
	INVOKE_ASYNC(bot, TYPE_PROC_REF(/datum/bot_brain, ling_use), /datum/action/changeling/absorbDNA, V)
	wait_for = 1 SECONDS
	return TRUE

/// Intent back, let go. SUCCESS if they're a husk; counts it.
/datum/bot_step/paced/ling_absorb/finish(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	var/mob/living/V = G?.victim()
	bot.owner.a_intent = INTENT_HELP
	bot.owner.stop_pulling()
	if(V && HAS_TRAIT(V, TRAIT_HUSK))
		bot.absorbed++
		bot_tally("absorbed")
		bot_log(bot, "absorbed [V]")
		return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// Beaten into crit or killed outright, it drops into stasis, and gets up when that's ready. It costs 15 chemicals: without them
/// it's as dead as anybody until they've built up. Stasis ends when it says so, so it's a look a second.
/datum/bot_brain/proc/mind_stasis()
	var/datum/action/changeling/fakedeath/P = ling_power(/datum/action/changeling/fakedeath)
	if(!P || (owner.stat == CONSCIOUS && !HAS_TRAIT_FROM(owner, TRAIT_FAKEDEATH, "changeling")))
		return
	if(P.revive_ready)
		bot_log(src, "up again")
		bot_tally("rose from stasis")
		INVOKE_ASYNC(P, TYPE_PROC_REF(/datum/action/changeling, try_to_sting), owner)
		return
	if(!HAS_TRAIT_FROM(owner, TRAIT_FAKEDEATH, "changeling"))
		INVOKE_ASYNC(P, TYPE_PROC_REF(/datum/action/changeling, try_to_sting), owner)

#undef BOT_LING_SETTLE_IN
#undef BOT_LING_DIGEST
#undef BOT_LING_PARK
#undef BOT_LING_RANGE
#undef BOT_LING_APPETITE
