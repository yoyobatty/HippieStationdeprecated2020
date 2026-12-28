// Playing a traitor.
//
// A round with no antagonists has nothing happening in it, and a mode only picks antagonists from players with clients,
// so without this a crew of bots never has one. bot_make_traitors() gives a few of them the real antagonist datum, with
// the game's own objectives, and they go about those the way a player does: get on with the job for a while so nobody
// looks twice, buy what's needed off the uplink hidden in the PDA, and pick a moment. What comes of it is the game's own
// too: a bot seen doing it gets reported and arrested like anybody else (goals/security_patrol.dm).
//
//  - First, an emag off the uplink, the same as most players' first buy: a door or a locker its ID doesn't open is a swipe
//    of the card, and a door done that way stays open behind it.
//  - Steal (a named item): breaks in if it has to, takes it, and keeps it in the bag, whatever has to come out to fit it.
//  - Kill (assassinate, maroon): an energy sword off the uplink, then it follows the target about until there's a moment,
//    and does it. The first try wants nobody else in sight. Every try that comes to nothing makes it less fussy, and with
//    the shuttle on its way it takes what it can get.
//  - Escape is what the crew does anyway (goals/evacuate.dm).
//
// Objectives that goal_for_objective() has no goal for are left alone, as a player leaves the hard ones (a hijack is done on the shuttle
// instead, goals/traitor_objectives.dm). Being arrested, it doesn't try to escape; a player would.
//
// How it starts: bot_make_traitors() (Bot Shifts, round types) or an admin's traitor panel gives the antagonist datum, whose on_gain() sets
// bot_traitor and picks a plan (pick_traitor_plan(), goals/robust.dm: undercover, hit list or rampage). /datum/bot_duty/traitor is then asked
// every 30-90 s (3 s once it has gone loud) and starts, in this order: the uplink, a cyborg to subvert (goals/traitor_borg.dm), an act of
// sabotage (goals/sabotage.dm), the hit list (goals/robust.dm), then each objective not parked (goal_for_objective()). What it does with a
// target it can't get at is park the objective (BOT_TRAITOR_PARK) and go on to the next. Download and hijack objectives are
// goals/traitor_objectives.dm; the nuclear disk off its carrier is steal_from_carrier() below.

/// How long something that didn't work is left before trying again.
#define BOT_TRAITOR_PARK (2 MINUTES)
/// How long it stays on somebody's heels, waiting for its moment.
#define BOT_STALK_TIME (150 SECONDS)
/// A steal objective that keeps coming to nothing (a room it can't get into, no way to the thing) is left longer each time, by this many
/// BOT_TRAITOR_PARK at most: 2, 4, 6, 8, 10 minutes. bm5_ev1 run6, Rowan Kessler: the same objective gave up eight times in eighteen minutes,
/// two minutes apart, where a player tries a couple of times and leaves it for a long while.
#define BOT_TRAITOR_PARK_STEPS 5
/// How long a steal objective is left after what it took turned out to be the wrong one of them (a tank that isn't full of plasma).
#define BOT_TRAITOR_WRONG_ITEM_PARK (5 MINUTES)
/// How long it leaves a theft it knows of none to take for
#define BOT_TRAITOR_NONE_KNOWN_PARK (30 SECONDS)
/// The most witnesses it will put up with for a try, however many tries have come to nothing (witnesses_it_can_stand()), and how many more
/// with no shuttle called: a round runs out and so does its patience.
#define BOT_TRAITOR_MAX_WITNESSES 3
#define BOT_TRAITOR_WITNESSES_NO_SHUTTLE 2
/// How often a stalker looks for its moment, and how long a wait it takes between looks.
#define BOT_STALK_LOOK_GAP 20

/datum/bot_brain
	/// Objective -> when it's worth another try.
	var/list/objectives_parked
	/// When a traitor starts on its objectives.
	var/traitor_business_after = 0
	/// Set while the game puts things on this bot, for the telemetry to leave alone.
	var/being_issued_kit = FALSE
	/// Whether it's been through the uplink yet.
	var/traitor_shopped = FALSE
	/// Steal objective -> how many tries at it in a row have come to nothing (traitor_steal on_give_up()).
	var/list/objective_fails
	/// How many times it's stood beside somebody and never got its moment.
	var/failed_goes = 0

/// Whether this job can have a traitor in it, by the mode's own rules (traitor.dm): nobody who'd be looked at closely.
/proc/bot_traitor_job_allowed(job)
	return !(job in list("Cyborg", "AI", "Security Officer", "Warden", "Detective", "Head of Security", "Captain", "Head of Personnel"))

/// Makes `count` of the crew's bots traitors, chosen at random. Returns the ones it made.
/proc/bot_make_traitors(count)
	. = list()
	var/list/candidates = list()
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.bot_brain && H.mind && H.stat != DEAD && bot_traitor_job_allowed(H.mind.assigned_role) && !length(H.mind.antag_datums))
			candidates += H
	// A test that wants traitors in particular jobs (bot-traitor-jobs=Chemist,Scientist): those first, then anybody.
	var/list/wanted_jobs = world.params["bot-traitor-jobs"] ? splittext(replacetext(world.params["bot-traitor-jobs"], "_", " "), ",") : null
	if(length(wanted_jobs))
		var/list/first = list()
		for(var/mob/living/carbon/human/H as anything in candidates)
			if(H.mind.assigned_role in wanted_jobs)
				first += H
		while(length(first) && length(.) < count)
			var/mob/living/carbon/human/H = pick_n_take(first)
			candidates -= H
			H.bot_brain.become_traitor()
			. += H
	while(length(candidates) && length(.) < count)
		var/mob/living/carbon/human/H = pick_n_take(candidates)
		H.bot_brain.become_traitor()
		. += H

/// The real antagonist datum, and what it hands out. The game puts a traitor's kit on it (a pinpointer, a folder of
/// documents), which is no more the bot's doing than its uniform: that isn't a robotic tell.
/datum/bot_brain/proc/become_traitor()
	being_issued_kit = TRUE
	. = owner.mind.add_antag_datum(/datum/antagonist/traitor)
	being_issued_kit = FALSE

/// However it came about (the round type, an admin's traitor panel, bot_make_traitors()), a bot given the role plays it.
/datum/antagonist/traitor/on_gain()
	. = ..()
	var/mob/living/carbon/human/H = owner?.current
	if(!istype(H) || !H.bot_brain || H.bot_brain.bot_traitor)
		return
	H.bot_brain.bot_traitor = TRUE
	if(!H.bot_brain.gym_run) //a Bot Gym scenario sets out what it's testing
		H.bot_brain.pick_traitor_plan() //goals/robust.dm
	bot_log(H.bot_brain, "I'm a traitor: [jointext(H.bot_brain.objective_list(), "; ")]")

/// The explanation text of each of its objectives (a traitor's, or a changeling's), for the log line it prints when it's made.
/datum/bot_brain/proc/objective_list()
	. = list()
	var/datum/antagonist/A = owner.mind?.has_antag_datum(/datum/antagonist/traitor) || ling_datum()
	for(var/datum/objective/O as anything in A?.objectives)
		. += O.explanation_text

/// Whether there's nothing left to do on an objective. The game's own check_completion() won't do for a target: it counts
/// anybody without a client as already gone, and no bot has one.
/datum/bot_brain/proc/objective_finished(datum/objective/O)
	if(istype(O, /datum/objective/assassinate) || istype(O, /datum/objective/maroon))
		var/mob/living/L = O.target?.current
		return !L || L.stat == DEAD
	return O.check_completion()

/// The goal for an objective this bot knows how to go about, or null.
/datum/bot_brain/proc/goal_for_objective(datum/objective/O)
	if(istype(O, /datum/objective/steal))
		var/datum/objective/steal/S = O
		if(!S.steal_target)
			return null
		// Taken out of something with the kit the objective came with (goals/traitor_objectives.dm), not picked up
		if(S.steal_target == /obj/item/nuke_core/supermatter_sliver)
			var/datum/bot_goal/traitor_steal/sliver/SL = new(S)
			SL.resolve_target(src)
			return SL.target ? SL : null
		if(S.steal_target == /obj/item/nuke_core)
			var/datum/bot_goal/traitor_steal/nuke_core/NC = new(S)
			NC.resolve_target(src)
			return NC.target ? NC : null
		var/datum/bot_goal/traitor_steal/loose = new(S)
		loose.resolve_target(src)
		if(!loose.target)
			var/other_way = plasma_fill_goal(S) || steal_from_carrier(S) //nothing lying about: a plasma tank to fill (goals/anomalies.dm), or somebody who has it on them
			// None it knows of: looked for again in half a minute. Gone loud it asks every three seconds, and two traitors shut in the Brig
			// looked through every such item on the station 824 times in one shift (Bot Shift night_base run7).
			if(!other_way)
				LAZYSET(objectives_parked, O, world.time + BOT_TRAITOR_NONE_KNOWN_PARK)
			return other_way
		return loose
	if(istype(O, /datum/objective/assassinate) || istype(O, /datum/objective/maroon))
		if(plays_robust())
			return null //next_victim() has them at the top of its list, goals/robust.dm
		// A Scientist or Research Director sends a drone instead (goals/circuit_drones.dm): null while that waits on something, FALSE
		// when it's not on or it's been given up, for the sword.
		var/drone = drone_goal_for_kill(O)
		if(drone || isnull(drone))
			return drone
		return O.target?.current ? new /datum/bot_goal/traitor_kill(O) : null
	if(istype(O, /datum/objective/download))
		return new /datum/bot_goal/traitor_download(O) //goals/traitor_objectives.dm
	return null

/// The traitor's duty, asked every 30-90 s (3 s once it has gone loud): shop, subvert a borg, an act of sabotage, a hit list (robust) or the objectives in turn.
/datum/bot_duty/traitor
	name = "the Syndicate's business"
	tier = BOT_DUTY_URGENT //the work tier never comes round for anybody with a job that's never finished
	priority = 8
	interval_min = 300
	interval_max = 900

/// Looks again soon once it's gone loud: a rampager has no quiet moment to wait for.
/datum/bot_duty/traitor/next_look(datum/bot_brain/bot)
	return bot.gone_loud() ? 30 : ..()

/// Undercover until traitor_business_after; then the uplink, a borg, the opening strike, sabotage or hit list (goals/robust.dm), and the objectives not parked. TRUE if it started something.
/datum/bot_duty/traitor/try_start(datum/bot_brain/bot)
	var/datum/antagonist/traitor/T = bot.owner.mind?.has_antag_datum(/datum/antagonist/traitor)
	if(!T)
		return FALSE
	if(bot.gone_loud() && !bot.plays_robust()) //goals/robust.dm: undercover until it's caught
		bot.turn_hostile()
	if(!EMERGENCY_IDLE_OR_RECALLED)
		bot.consider_going_out_swinging() //goals/robust.dm
	if(world.time < bot.traitor_business_after && EMERGENCY_IDLE_OR_RECALLED && !bot.gone_loud()) //there's no settling in with the shuttle on its way
		return FALSE
	bot.try_codewords()
	if(!bot.traitor_shopped)
		bot.traitor_shopped = TRUE
		if(bot.assign_goal(new /datum/bot_goal/traitor_shop()))
			return TRUE
		if(bot.plays_robust() && !bot.nanosuit_on())
			bot.traitor_shopped = FALSE //somebody watching and nowhere out of sight to go: the suit another time
	if(bot.try_subvert_cyborg()) //goals/traitor_borg.dm
		return TRUE
	var/strike = bot.apex_strike_turn() //apex/kill_planner.dm: an apex rampager's opening strike comes before the hunt
	if(!isnull(strike))
		return strike
	if(bot.plays_robust())
		return bot.robust_business() //goals/robust.dm
	if(bot.try_sabotage()) //goals/sabotage.dm
		return TRUE
	for(var/datum/objective/O as anything in T.objectives)
		if(LAZYACCESS(bot.objectives_parked, O) > world.time || bot.objective_finished(O))
			continue
		var/datum/bot_goal/goal = bot.goal_for_objective(O)
		if(goal && bot.assign_goal(goal))
			return TRUE
	return FALSE

// ---------------------------------------------------------------------------------------------
// The uplink
// ---------------------------------------------------------------------------------------------

/// The traitor's uplink, wherever equip_traitor() hid it.
/datum/bot_brain/proc/traitor_uplink()
	for(var/obj/item/I in owner.GetAllContents())
		var/datum/component/uplink/U = I.GetComponent(/datum/component/uplink)
		if(U)
			return U
	return null

/// Unlocks the uplink and buys the thing, a click at a time. TRUE if it's bought.
/datum/bot_brain/proc/buy_from_uplink(item_path)
	var/datum/component/uplink/U = traitor_uplink()
	if(!U)
		return FALSE
	var/obj/item/hideout = U.parent
	if(U.locked)
		telemetry_ui_action(hideout, "open uplink")
		human_pause(hideout)
		U.locked = FALSE
	for(var/category in U.uplink_items)
		for(var/item_name in U.uplink_items[category])
			var/datum/uplink_item/I = U.uplink_items[category][item_name]
			if(I.item != item_path)
				continue
			telemetry_ui_action(hideout, "buy [item_name]")
			human_pause(hideout)
			// A hand free for it first (hand_for_purchase()): what's bought with both hands full lands at its feet. Not with too few crystals
			// left for it, or something's put down for nothing.
			var/held_before = held_item_count()
			if(U.telecrystals < I.cost || I.limited_stock == 0 || !hand_for_purchase())
				U.locked = TRUE
				return FALSE
			if(held_item_count() < held_before) //a hand emptied for it is an input of its own, and the purchase is the next (hand_beat(), bot_human.dm)
				hand_beat()
			. = U.MakePurchase(owner, I)
			U.locked = TRUE
			var/obj/item/at_feet = locate(item_path) in get_turf(owner) //both hands full, and that's where it lands
			if(at_feet)
				try_pickup_target(at_feet)
			return
	U.locked = TRUE
	return FALSE

/// A word with the PDA, somewhere it won't be read over the shoulder.
/datum/bot_goal/traitor_shop
	doing = "checking my messages"

/// Where to shop: wherever it stands, or (about to change into a nanosuit with the crew watching) somewhere quiet; null and the duty looks again later.
/datum/bot_goal/traitor_shop/resolve_target(datum/bot_brain/bot)
	// Somewhere nobody's looking, for one about to change into a nanosuit. A cook bought one and put it on in the hallway outside the
	// HoP's office, stripping in front of an assistant, and Security had his name on the radio within a second.
	if(bot.plays_robust() && !bot.nanosuit_on() && bot.watched_by_anyone())
		target = bot.quiet_spot() //goals/robust.dm: or nowhere just now, and the duty looks again later
		return
	target = bot.owner

/// One step at the uplink, after a walk to the quiet spot if it's gone to one.
/datum/bot_goal/traitor_shop/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/traitor_shop/S = new
	S.steps = target == bot.owner ? list(new /datum/bot_step/traitor_shop()) : list(new /datum/bot_step/move_to(), new /datum/bot_step/traitor_shop())
	return list(S)

/// Anybody up and able to see it from where they stand, crew or silicon: what a traitor waits for an empty corridor for.
/datum/bot_brain/proc/watched_by_anyone(list/but)
	for(var/mob/living/L in view(BOT_SIGHT_RANGE, owner))
		if(L == owner || L.stat != CONSCIOUS || !(ishuman(L) || issilicon(L)) || is_blind(L) || (L in but))
			continue
		return TRUE
	return FALSE

/// Always: the PDA's in its pocket.
/datum/bot_strategy/traitor_shop/is_feasible(datum/bot_brain/bot)
	return TRUE

/// The buys, in order: a sword for a hijacker, or the nanosuit for a rampage, otherwise the emag (and a pistol for a hit list). Each goes in the bag.
/datum/bot_step/traitor_shop/execute(datum/bot_brain/bot)
	// Not for one going in a suit: the suit is every crystal it has (20), and in it fists are the better weapon (fights_barehanded()). Two
	// hijackers on a rampage bought the sword (8) first, "couldn't buy a nanosuit", and went for Security in their jumpsuits.
	if(bot.hijack_objective() && !(bot.plays_robust() && bot.wants_nanosuit()) && !bot.find_carried_tool(/obj/item/melee/transforming/energy/sword) && bot.buy_from_uplink(/obj/item/melee/transforming/energy/sword/saber))
		var/obj/item/sword = bot.find_carried_tool(/obj/item/melee/transforming/energy/sword) //a shuttle full of people to get through (goals/traitor_objectives.dm)
		bot_log(bot, "bought [sword || "nothing"] off the uplink")
		bot.stash_stolen(sword) //in the bag, whatever has to come out for it: left in the hand, it's set down the next time the hand's wanted
	if(bot.plays_robust() && bot.wants_nanosuit())
		if(!bot.nanosuit_on() && bot.watched_by_anyone())
			bot.traitor_shopped = FALSE //somebody's turned up: another spot, another go
			return GOAL_STEP_FAIL
		if(bot.buy_nanosuit()) //goals/robust.dm
			bot.put_on_nanosuit()
		return GOAL_STEP_SUCCESS
	if(!bot.find_carried_tool(/obj/item/card/emag) && bot.buy_from_uplink(/obj/item/card/emag))
		var/obj/item/card/emag/E = bot.find_carried_tool(/obj/item/card/emag)
		bot_log(bot, "bought [E || "nothing"] off the uplink")
		bot.stash_stolen(E)
	// A hit list is quiet work: a pistol for the target, no suit for the whole station to hear about
	if(bot.plays_robust() && !bot.find_carried_tool(/obj/item/gun/ballistic/automatic/pistol) && bot.buy_from_uplink(/obj/item/gun/ballistic/automatic/pistol))
		var/obj/item/gun/P = bot.find_carried_tool(/obj/item/gun/ballistic/automatic/pistol)
		bot_log(bot, "bought [P || "nothing"] off the uplink")
		bot.stash_stolen(P)
	return GOAL_STEP_SUCCESS

/datum/bot_brain
	/// Whether it's buying the suit: decided once, the first time it shops (wants_nanosuit())
	var/suit_choice

/// Only a rampage is done in a nanosuit (the user's ruling, 2026-11-10): a hit list is stealth gear. With somebody already suited it's a
/// rarer thing. All three traitors in the user's Captain round bought one, the one with a hit list too.
/datum/bot_brain/proc/wants_nanosuit()
	if(nanosuit_on() || find_carried_tool(/obj/item/storage/box/syndie_kit/nanosuit))
		return TRUE
	if(isnull(suit_choice))
		suit_choice = FALSE
		if(traitor_plan == BOT_TRAITOR_RAMPAGE)
			var/others = 0
			for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
				if(B == src || !B.bot_traitor || QDELETED(B.owner) || B.owner.stat == DEAD || (gym_run && get_area(B.owner) != get_area(owner)))
					continue
				if(B.nanosuit_on() || B.suit_choice)
					others++
			suit_choice = !others || prob(BOT_EXTRA_SUIT_CHANCE / others)
			bot_log(src, suit_choice ? "going in a nanosuit" : "[others] in a suit already: doing it without one")
	return suit_choice

// ---------------------------------------------------------------------------------------------
// Stealing
// ---------------------------------------------------------------------------------------------

/// A strategy that breaks a locked thing open and takes this item out of what falls out.
/datum/bot_strategy/brute_force/theft/New(item_type)
	. = ..()
	steps[length(steps)] = new /datum/bot_step/pickup_from_target(item_type)

/// A locked locker, and a card that scrambles the lock.
/datum/bot_strategy/emag_theft/New(item_type)
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/swipe_emag(), new /datum/bot_step/interact(), new /datum/bot_step/pickup_from_target(item_type))

/datum/bot_strategy/emag_theft/is_feasible(datum/bot_brain/bot)
	return bot.find_carried_tool(/obj/item/card/emag)

/// The card through the locker's lock: harm intent, as help intent reads it as a card the locker doesn't know. FAIL if it's still locked.
/datum/bot_step/swipe_emag/execute(datum/bot_brain/bot)
	var/obj/structure/closet/C = bot.current_goal?.target
	var/obj/item/card/emag/E = bot.find_carried_tool(/obj/item/card/emag)
	if(!E || !istype(C) || !bot.owner.Adjacent(C))
		return GOAL_STEP_FAIL
	bot.use_item_on(E, C, harm = TRUE) //on help intent a locker only reads it as a card it doesn't know
	bot.stash_stolen(E) //not left in the hand for the loot to be picked up beside, and set down the next time a hand's wanted
	return C.locked ? GOAL_STEP_FAIL : GOAL_STEP_SUCCESS

/// A display case, which takes no card. It goes off when it breaks, so it's done quickly, with the sword if there is one.
/datum/bot_strategy/smash_theft/New(item_type)
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/smash_open(), new /datum/bot_step/interact(), new /datum/bot_step/pickup_from_target(item_type))

/// Always: a fire axe or the sword breaks glass.
/datum/bot_strategy/smash_theft/is_feasible(datum/bot_brain/bot)
	return TRUE

/// The display case broken with the sword (bought if need be) or a fire axe, a blow at a time.
/datum/bot_step/paced/smash_open
	max_clicks = 30
	/// What it's breaking the case with: the sword if it has one, else a fire axe.
	var/obj/item/weapon

/// Beside the case with something to hit it with in hand. FALSE (the step fails) without.
/datum/bot_step/paced/smash_open/start(datum/bot_brain/bot)
	var/obj/structure/displaycase/case = bot.current_goal?.target
	if(!istype(case) || !bot.owner.Adjacent(case))
		return FALSE
	var/obj/item/melee/transforming/energy/sword/S = bot.find_carried_tool(/obj/item/melee/transforming/energy/sword)
	if(!S && bot.buy_from_uplink(/obj/item/melee/transforming/energy/sword/saber))
		S = bot.find_carried_tool(/obj/item/melee/transforming/energy/sword)
	if(S && bot.ready_in_hand(S))
		if(!S.active)
			bot.toggle_in_hand(S)
		weapon = S
	else
		weapon = bot.ready_fireaxe()
	return !!weapon

/// One blow at the case, a melee click apart. FALSE once it's broken or the weapon's gone from the hand.
/datum/bot_step/paced/smash_open/do_click(datum/bot_brain/bot)
	var/obj/structure/displaycase/case = bot.current_goal?.target
	if(!istype(case) || QDELETED(case) || case.broken || !bot.owner.Adjacent(case) || !(weapon in bot.owner.held_items))
		return FALSE
	bot.use_item_on(weapon, case, harm = TRUE)
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	wait_for = CLICK_CD_MELEE
	return TRUE

/// The sword off and in the bag, or the axe put away. SUCCESS if the case is broken.
/datum/bot_step/paced/smash_open/finish(datum/bot_brain/bot)
	var/obj/structure/displaycase/case = bot.current_goal?.target
	if(istype(weapon, /obj/item/melee/transforming/energy/sword))
		bot.put_sword_away(weapon)
	else
		bot.stow_or_drop(weapon)
	return istype(case) && case.broken ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Out of a filing cabinet the way anybody gets anything out of one: there's no lock on it, the drawer is a window with a "take" button
/// on each paper. "Steal any set of secret documents" was a cabinet in a locked room (bm5_ev1 run6, Rowan Kessler): the traitor went for it
/// with the closet strategy, which wants a lock to break, fetched a fire axe, gave up, and did that eight times in eighteen minutes.
/datum/bot_strategy/cabinet_theft/New(item_type)
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/take_from_cabinet(item_type))

/// Always: a filing cabinet has no lock.
/datum/bot_strategy/cabinet_theft/is_feasible(datum/bot_brain/bot)
	return TRUE

/// The thing out of a filing cabinet with the cabinet's own "take" button.
/datum/bot_step/take_from_cabinet
	var/item_type

/datum/bot_step/take_from_cabinet/New(item_type)
	. = ..()
	src.item_type = item_type

/// A hand free for it, then the cabinet's own "take" button (paperwork_tgui.dm): the thing comes out into the hand, and into the bag.
/datum/bot_step/take_from_cabinet/execute(datum/bot_brain/bot)
	var/obj/structure/filingcabinet/cabinet = bot.current_goal?.target
	if(!istype(cabinet) || QDELETED(cabinet) || !bot.owner.Adjacent(cabinet))
		return GOAL_STEP_FAIL
	var/datum/bot_goal/traitor_steal/G = bot.current_goal
	var/obj/item/wanted
	for(var/obj/item/I in cabinet)
		if(istype(I, item_type) && (!istype(G) || !G.objective?.targetinfo || G.objective.targetinfo.check_special_completion(I)))
			wanted = I
			break
	if(!wanted)
		return GOAL_STEP_FAIL //somebody had it out of there already
	bot.make_hand_free()
	if(!bot.press_button(cabinet, "take", list("ref" = REF(wanted))) || QDELETED(wanted) || bot_outermost_holder(wanted) != bot.owner)
		return GOAL_STEP_FAIL
	bot.stash_stolen(wanted)
	return GOAL_STEP_SUCCESS

/// Out of a smart fridge the way anybody gets anything out of one: there's no lock on it to break.
/datum/bot_strategy/fridge_theft/New(item_type)
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/release_from_fridge(item_type))

/// Always: a smart fridge has no lock either.
/datum/bot_strategy/fridge_theft/is_feasible(datum/bot_brain/bot)
	return TRUE

/// The thing out of a smart fridge with its "release" button.
/datum/bot_step/release_from_fridge
	var/item_type

/datum/bot_step/release_from_fridge/New(item_type)
	. = ..()
	src.item_type = item_type

/// A beat to reach for it, a hand freed (what's in the active hand goes away) and the item released into it. FAIL if the fridge hasn't it or no hand's free.
/datum/bot_step/release_from_fridge/execute(datum/bot_brain/bot)
	var/obj/machinery/smartfridge/fridge = bot.current_goal?.target
	if(!istype(fridge) || !bot.owner.Adjacent(fridge))
		return GOAL_STEP_FAIL
	bot.human_pause(fridge)
	var/obj/item/I = locate(item_type) in fridge
	if(QDELETED(fridge) || !I || !bot.owner.Adjacent(fridge))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(fridge)
	bot.telemetry_ui_action(fridge, "release [I.name]")
	if(bot.owner.get_active_held_item() && bot.owner.get_inactive_held_item())
		bot.put_away(bot.owner.get_active_held_item(), allow_equip = FALSE)
	return bot.owner.put_in_hands(I) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Whether something's on a person, in a pocket or a bag, whatever they're lying in at the time.
/proc/bot_on_somebody(atom/movable/A)
	while(A && !isturf(A))
		if(ismob(A))
			return TRUE
		A = A.loc
	return FALSE

/// What's not coming out of the bag to make room.
/datum/bot_brain/proc/keeps_in_bag(obj/item/I)
	if(istype(I, /obj/item/card/emag) || istype(I, /obj/item/melee/transforming/energy/sword) || istype(I, /obj/item/tank) || istype(I, /obj/item/storage/box/survival) || I.GetComponent(/datum/component/uplink))
		return TRUE
	// Nor what it fights with: room is made in the bag at every door it swipes now (swipe_door()), and an operative's bag is its
	// magazines and grenades.
	if(istype(I, /obj/item/gun) || istype(I, /obj/item/ammo_box) || istype(I, /obj/item/grenade))
		return TRUE
	// Nor the kit a steal objective came with. A Chief Engineer made room in its bag for an emag with the supermatter kit's box, left it on
	// the floor, and then set off for the sliver three times with nothing to take it with (Bot Shift night10b run3, Jean Kovac).
	if(bot_objective_kit(I))
		return TRUE
	var/datum/antagonist/traitor/T = owner.mind?.has_antag_datum(/datum/antagonist/traitor) || null //it's 0 for anybody else, and 0?.objectives throws
	for(var/datum/objective/steal/S in T?.objectives)
		if(S.steal_target && (istype(I, S.steal_target) || (length(I.contents) && (locate(S.steal_target) in I.GetAllContents())))) //the thing, or the box it's in (the medal's)
			return TRUE
	return FALSE

/// What a steal objective's kit holds: the plutonium core's and the supermatter sliver's (code/game/gamemodes/objective_items.dm).
GLOBAL_LIST_INIT(bot_objective_kit_tools, typecacheof(list(/obj/item/nuke_core_container, /obj/item/screwdriver/nuke, /obj/item/scalpel/supermatter, /obj/item/hemostat/supermatter)))

/// One of the tools out of a steal objective's kit, or the box with them in.
/proc/bot_objective_kit(obj/item/I)
	if(is_type_in_typecache(I, GLOB.bot_objective_kit_tools))
		return TRUE
	if(istype(I, /obj/item/storage/box/syndie_kit))
		for(var/obj/item/inside in I)
			if(is_type_in_typecache(inside, GLOB.bot_objective_kit_tools))
				return TRUE
	return FALSE

/// Its card, its sword and what it's stolen (or the box that's in): what a traitor doesn't put on the floor to free a hand.
/datum/bot_brain/proc/traitor_keeps_hold_of(obj/item/I)
	if(istype(I, /obj/item/card/emag) || istype(I, /obj/item/melee/transforming/energy/sword) || bot_objective_kit(I))
		return TRUE
	var/datum/antagonist/traitor/T = owner.mind?.has_antag_datum(/datum/antagonist/traitor) || null //it's 0 for anybody else, and 0?.objectives throws
	for(var/datum/objective/steal/S in T?.objectives)
		if(S.steal_target && (istype(I, S.steal_target) || (length(I.contents) && (locate(S.steal_target) in I.GetAllContents()))))
			return TRUE
	return FALSE

/// A hand free for what's about to come off the uplink: what's bought with both hands full lands at its feet. Its card, its sword and its
/// loot go in the bag (stash_stolen()), a gun or a weapon is put away if there's room and stays in the hand if not, and anything else is
/// put away or set down for a moment (and gone back for, go_back_for_set_down()). A cook with a boiled egg in one hand and its emag in
/// the other left an energy sword on the floor where it bought it and went for its target with its fists; another set down the medal box
/// it had just stolen to pick the sword up, and walked off without it. FALSE if there's no freeing a hand without putting its kit down.
/datum/bot_brain/proc/hand_for_purchase()
	for(var/obj/item/held in owner.held_items)
		if(hand_free_for_pickup())
			return TRUE
		if(traitor_keeps_hold_of(held))
			stash_stolen(held)
		else if(bot_keeps_in_hand(held)) //bot_items.dm: never set down to free a hand
			put_away(held)
		else if(!put_away(held, allow_equip = FALSE))
			set_down(held) //bot_items.dm
	return hand_free_for_pickup()

/// Into the bag. A bag a bot's had all shift is full of what it found on its rounds, and something stolen and left in the hand got
/// set down the first time the hand was wanted: two traitors took the blueprints and finished the round with nothing to show for it.
/datum/bot_brain/proc/stash_stolen(obj/item/I)
	if(!I || !(I in owner.held_items) || put_away(I))
		return
	// A pocket, as a player keeps a card: an explorer's back is its jetpack, and a traitor out of EVA walked about with its emag in its
	// hand for eight minutes, its bag left in EVA (round-17.21.40).
	if(stash_in_pocket(I))
		return
	var/obj/item/storage/bag = owner.get_item_by_slot(ITEM_SLOT_BACK)
	if(!istype(bag))
		stash_in_pocket(I, swap = TRUE)
		return
	// Not for what the bag won't take however much comes out of it: every bit of junk would come out on to the floor, a size at a time,
	// and it still wouldn't go in. A lit sword at a door it swipes (swipe_door()) is one, an operative's rifle another.
	var/datum/component/storage/STR = bag.GetComponent(/datum/component/storage)
	if(!STR || (I.w_class > STR.max_w_class && !is_type_in_typecache(I, STR.exception_hold)) || is_type_in_typecache(I, STR.cant_hold) || (length(STR.can_hold) && !is_type_in_typecache(I, STR.can_hold)))
		return
	for(var/size in WEIGHT_CLASS_GIGANTIC to WEIGHT_CLASS_TINY step -1)
		for(var/obj/item/junk in bag)
			if(junk.w_class != size || keeps_in_bag(junk) || !SEND_SIGNAL(bag, COMSIG_TRY_STORAGE_TAKE, junk, owner.drop_location()))
				continue
			bot_log(src, "taking [junk] out of the bag to make room for [I]")
			if(put_away(I))
				return
	stash_in_pocket(I, swap = TRUE)

/// Into a pocket: an empty one, or with `swap`, one emptied of whatever's in it that isn't kit (on to the floor, as a player turns out a
/// pocket). FALSE if it isn't small enough, or there's no jumpsuit to have pockets.
/datum/bot_brain/proc/stash_in_pocket(obj/item/I, swap = FALSE)
	if(!I || !(I in owner.held_items) || I.w_class > WEIGHT_CLASS_SMALL)
		return FALSE
	for(var/slot in list(ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
		if(!owner.get_item_by_slot(slot) && owner.equip_to_slot_if_possible(I, slot, disable_warning = TRUE))
			bot_log(src, "put [I] in a pocket")
			return TRUE
	if(!swap)
		return FALSE
	for(var/slot in list(ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
		var/obj/item/junk = owner.get_item_by_slot(slot)
		if(!junk || keeps_in_bag(junk) || traitor_keeps_hold_of(junk) || !owner.dropItemToGround(junk))
			continue
		if(owner.equip_to_slot_if_possible(I, slot, disable_warning = TRUE))
			bot_log(src, "turned [junk] out of a pocket for [I]")
			return TRUE
	return FALSE

/// Fetching a named item: wherever it lies or is kept (loose, in a locker, case, fridge, cabinet or suit storage unit, resolve_target()).
/datum/bot_goal/traitor_steal
	doing = "on an errand"
	breaks_in = TRUE
	var/datum/objective/steal/objective
	var/item_type

/datum/bot_goal/traitor_steal/New(datum/objective/steal/S)
	. = ..()
	objective = S
	item_type = S.steal_target

/// Whether the thing a steal objective sits in is something this traitor knows how to get into: the thing itself loose, or a closet, a
/// display case, a smart fridge, a suit storage unit or a filing cabinet (get_strategies()). Anything else would only get the closet
/// strategy, which swings at a lock that isn't there.
/proc/bot_steal_holder_workable(atom/movable/holder)
	return isitem(holder) || istype(holder, /obj/structure/closet) || istype(holder, /obj/structure/displaycase) || istype(holder, /obj/machinery/smartfridge) \
		|| istype(holder, /obj/machinery/suit_storage_unit) || istype(holder, /obj/structure/filingcabinet)

/// The nearest one of these on this z-level that isn't on somebody: the thing itself, or whatever it's locked up in.
/datum/bot_goal/traitor_steal/resolve_target(datum/bot_brain/bot)
	var/atom/movable/best
	var/best_dist
	for(var/obj/item/I as anything in bot_instances_of(item_type))
		var/atom/movable/holder = bot_outermost_holder(I)
		if(QDELETED(I) || bot_on_somebody(I) || !isturf(holder.loc) || holder.z != bot.owner.z || istype(holder, /obj/structure/safe)) //nobody here cracks a safe
			continue
		if(!bot_steal_holder_workable(holder))
			continue //locked up in something it has no way into (a bomb's core): a closet's strategy swung at it for minutes
		if(bot.gym_run && get_area(holder) != get_area(bot.owner))
			continue //the Bot Gym's arena next door is somebody else's
		if(!bot.knows_of(I))
			continue //where it's kept, as any traitor knows, or where it was seen since (bot_knowledge.dm)
		// What the job asks of this one, as well as what it is: a tank with 28 moles of plasma in it, not any tank (the nearest of every
		// oxygen tank on the station went into one traitor's bag, five of them in two minutes), a slime extract that's not used up, the
		// real disk, an AI in the card.
		if(objective?.targetinfo && !objective.targetinfo.check_special_completion(I))
			continue
		var/dist = get_dist(bot.owner, holder)
		if(!best || dist < best_dist)
			best = holder
			best_dist = dist
	target = best

/// By what the thing is in: loose (grab it), a closet (open it, emag it or break it), a case, a fridge, a suit unit, a filing cabinet.
/datum/bot_goal/traitor_steal/get_strategies(datum/bot_brain/bot)
	// The thing, or the box it's in (the medal's in a locked one): the box goes in the bag, and it can be got into later.
	if(isitem(target))
		return list(new /datum/bot_strategy/grab_item())
	if(istype(target, /obj/structure/closet))
		var/obj/structure/closet/C = target
		if(!C.locked || C.allowed(bot.owner))
			return list(new /datum/bot_strategy/grab_item_from_locker(item_type))
		return list(new /datum/bot_strategy/emag_theft(item_type), new /datum/bot_strategy/brute_force/theft(item_type))
	if(istype(target, /obj/structure/displaycase))
		return list(new /datum/bot_strategy/smash_theft(item_type))
	if(istype(target, /obj/machinery/smartfridge))
		return list(new /datum/bot_strategy/fridge_theft(item_type))
	if(istype(target, /obj/machinery/suit_storage_unit))
		return list(new /datum/bot_strategy/raid_ssu())
	if(istype(target, /obj/structure/filingcabinet))
		return list(new /datum/bot_strategy/cabinet_theft(item_type))
	return list(new /datum/bot_strategy/brute_force/theft(item_type))

/// In the bag. If the objective still isn't met (it took the wrong one of them), the objective is parked five minutes.
/datum/bot_goal/traitor_steal/on_success(datum/bot_brain/bot)
	bot_log(bot, "got the [objective.targetinfo?.name || item_type]")
	LAZYREMOVE(bot.objective_fails, objective)
	var/obj/item/held = isitem(target) && (target in bot.owner.held_items) ? target : null
	bot.stash_stolen(held || bot.find_carried_tool(item_type))
	// Not what the job wants after all (it looked right and wasn't): it doesn't go round fetching the next of them
	if(objective && !objective.check_completion())
		bot_log(bot, "that's no good for the job: leaving it a while")
		LAZYSET(bot.objectives_parked, objective, world.time + BOT_TRAITOR_WRONG_ITEM_PARK)

/// Parks the objective, so the next duty look goes on to another: BOT_TRAITOR_PARK, and longer for each try in a row that's come to nothing.
/datum/bot_goal/traitor_steal/on_give_up(datum/bot_brain/bot)
	var/fails = LAZYACCESS(bot.objective_fails, objective) + 1
	LAZYSET(bot.objective_fails, objective, fails)
	LAZYSET(bot.objectives_parked, objective, world.time + BOT_TRAITOR_PARK * min(fails, BOT_TRAITOR_PARK_STEPS))

// ---------------------------------------------------------------------------------------------
// What somebody's carrying
// ---------------------------------------------------------------------------------------------

// "Steal the nuclear authentication disk" with the Captain carrying it (where it's kept, as everybody on a station knows) had no goal at
// all: the steal goal above only goes for what's lying about or locked up, so a traitor with it did nothing about it for the shift. In
// the last batches it was on a dozen traitors and never once done. A player takes it off the Captain: waits for a moment, puts them down,
// and takes it off them. The same for the Chief Medical Officer's hypospray and the others that belong to a head (GLOB.bot_steal_carriers):
// once the head's picked it up it isn't where the map put it, and the traitor had nothing to go on.

/// What a traitor knows who has: the head of the job it belongs to, as anybody on a station does. Whoever else has it, or nobody, it doesn't
/// know to look for.
GLOBAL_LIST_INIT(bot_steal_carriers, list(
	/obj/item/disk/nuclear = "Captain",
	/obj/item/gun/energy/laser/captain = "Captain",
	/obj/item/clothing/accessory/medal/gold/captain = "Captain",
	/obj/item/tank/jetpack/oxygen/captain = "Captain",
	/obj/item/reagent_containers/hypospray/CMO = "Chief Medical Officer",
	/obj/item/gun/energy/e_gun/hos = "Head of Security",
	/obj/item/clothing/shoes/magboots/advance = "Chief Engineer",
))

/// A goal for a steal objective for what's on somebody, or null: the nuclear disk's with the Captain, the hypospray with the Chief Medical
/// Officer, the HoS's gun with the Head of Security (GLOB.bot_steal_carriers).
/datum/bot_brain/proc/steal_from_carrier(datum/objective/steal/S)
	var/job
	for(var/path in GLOB.bot_steal_carriers)
		if(ispath(S.steal_target, path))
			job = GLOB.bot_steal_carriers[path]
			break
	if(!job)
		return null
	for(var/obj/item/I as anything in bot_instances_of(S.steal_target))
		if(QDELETED(I) || (S.targetinfo && !S.targetinfo.check_special_completion(I)))
			continue
		var/mob/living/carbon/human/carrier = bot_outermost_holder(I)
		if(!istype(carrier) || carrier == owner || carrier.z != owner.z || carrier.mind?.assigned_role != job)
			continue
		if(gym_run && get_area(carrier) != get_area(owner))
			continue
		if(carrier.bot_brain?.op_team || bot_in_syndicate_suit(carrier))
			continue //an operative's: that's a fight for somebody else
		return new /datum/bot_goal/traitor_kill/lift(S, carrier)
	return null

/// The one who has it put down, if they're up, and the thing off them.
/datum/bot_goal/traitor_kill/lift
	doing = "looking for somebody"
	var/mob/living/carbon/human/carrier
	/// The steal objective, for what to look for on the carrier.
	var/datum/objective/steal/steal

/datum/bot_goal/traitor_kill/lift/New(datum/objective/steal/S, mob/living/carbon/human/H)
	. = ..(S)
	steal = S
	carrier = H

/datum/bot_goal/traitor_kill/lift/victim()
	return carrier

/// Dead already is fine: it's the thing on them it's after.
/datum/bot_goal/traitor_kill/lift/resolve_target(datum/bot_brain/bot)
	var/turf/there = get_turf(carrier)
	if(there && there.z == bot.owner.z)
		target = carrier

/// Dead already: walk up and lift it. Alive: arm, stalk, strike, then lift it off them.
/datum/bot_goal/traitor_kill/lift/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/traitor_kill/S = new
	if(carrier.stat == DEAD)
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/lift_item())
	else
		S.steps = list(new /datum/bot_step/traitor_arm(), new /datum/bot_step/paced/stalk(), new /datum/bot_step/paced/strike(), new /datum/bot_step/lift_item())
	return list(S)

/// Off the body, as the strip menu does it (a moment's work), and into the bag. Not a word on the radio: it's what it came for.
/datum/bot_step/lift_item/execute(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/lift/G = bot.current_goal
	var/mob/living/carbon/human/body = G?.carrier
	if(!istype(G) || QDELETED(body) || !bot.owner.Adjacent(body) || (body.stat != DEAD && !body.incapacitated()))
		return GOAL_STEP_FAIL
	var/obj/item/wanted
	var/on_them = TRUE
	for(var/obj/item/I in body.GetAllContents())
		if(istype(I, G.steal.steal_target) && (!G.steal.targetinfo || G.steal.targetinfo.check_special_completion(I)))
			wanted = I
			break
	if(!wanted) //what was in their hand fell when they did: it's on the floor round them
		on_them = FALSE
		for(var/obj/item/I in range(1, body))
			if(isturf(I.loc) && istype(I, G.steal.steal_target) && (!G.steal.targetinfo || G.steal.targetinfo.check_special_completion(I)))
				wanted = I
				break
	if(!wanted)
		return GOAL_STEP_FAIL //they haven't got it after all
	bot.human_pause(body)
	if(QDELETED(wanted) || QDELETED(body) || !bot.owner.Adjacent(body) || bot.owner.incapacitated())
		return GOAL_STEP_FAIL
	if(on_them)
		body.visible_message("<span class='warning'>[bot.owner] takes [wanted] off [body].</span>")
		if(!body.transferItemToLoc(wanted, get_turf(bot.owner)))
			wanted.forceMove(get_turf(bot.owner)) //out of a bag, which transferItemToLoc() doesn't reach
	bot.try_pickup_target(wanted)
	if(bot_outermost_holder(wanted) != bot.owner)
		return GOAL_STEP_FAIL
	bot.stash_stolen(wanted)
	bot_log(bot, "took [wanted] off [body]")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Killing
// ---------------------------------------------------------------------------------------------

/// Killing somebody an objective names (assassinate, maroon): the sword, a wait for a good moment, and the blows. The hit-list traitors' version is goals/robust.dm.
/datum/bot_goal/traitor_kill
	lawful = TRUE
	breaks_in = TRUE
	doing = "looking for somebody"
	/// The objective this kill is for (null for a changeling's feeding or a revolution's recruit).
	var/datum/objective/objective
	/// The sword it bought or carries, once the arming step has run.
	var/obj/item/melee/transforming/energy/sword/sword

/datum/bot_goal/traitor_kill/New(datum/objective/O)
	. = ..()
	objective = O

/// Who it's after: the objective's target; subtypes name their own.
/datum/bot_goal/traitor_kill/proc/victim()
	return objective?.target?.current

/// The victim, while they're alive and on this level.
/datum/bot_goal/traitor_kill/resolve_target(datum/bot_brain/bot)
	var/mob/living/V = victim()
	var/turf/there = get_turf(V)
	if(there && V.stat != DEAD && there.z == bot.owner.z)
		target = V

/datum/bot_goal/traitor_kill/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/traitor_kill/S = new
	S.steps = list(new /datum/bot_step/traitor_arm(), new /datum/bot_step/paced/stalk(), new /datum/bot_step/paced/strike())
	return list(S)

/// Parks the objective and puts the sword away: BOT_TRAITOR_PARK, and longer for each go in a row that's come to nothing, as a steal does. A
/// lawyer after an officer in Brig Control, a door it couldn't open, went for them every two minutes (fin1205b run12, Morgan Vance).
/datum/bot_goal/traitor_kill/on_give_up(datum/bot_brain/bot)
	var/fails = LAZYACCESS(bot.objective_fails, objective) + 1
	if(objective)
		LAZYSET(bot.objective_fails, objective, fails)
	LAZYSET(bot.objectives_parked, objective, world.time + BOT_TRAITOR_PARK * min(fails, BOT_TRAITOR_PARK_STEPS))
	bot.put_sword_away(sword)

/datum/bot_strategy/traitor_kill/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// Off, and back in the bag.
/datum/bot_brain/proc/put_sword_away(obj/item/melee/transforming/energy/sword/sword)
	if(QDELETED(sword) || !is_carried(sword))
		return
	if(sword.active)
		toggle_in_hand(sword)
	if(sword in owner.held_items)
		stash_stolen(sword) //off, it fits the bag: something else comes out for it, rather than the sword staying in the hand

/// A sword on it, off the uplink if it hasn't got one. A traitor with no uplink (or the crystals gone) goes without.
/datum/bot_step/traitor_arm/execute(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	G.sword = bot.find_carried_tool(/obj/item/melee/transforming/energy/sword)
	if(!G.sword && bot.buy_from_uplink(/obj/item/melee/transforming/energy/sword/saber))
		G.sword = bot.find_carried_tool(/obj/item/melee/transforming/energy/sword)
		bot_log(bot, "bought [G.sword || "nothing"] off the uplink")
	if(G.sword && (G.sword in bot.owner.held_items))
		bot.stash_stolen(G.sword) //not walked about with in the open, and not set down at the first door for want of a hand
	return GOAL_STEP_SUCCESS

/// How many people it'll do this in front of. Nobody, to start with. A round runs out, though, and so does its patience.
/datum/bot_brain/proc/witnesses_it_can_stand()
	. = min(failed_goes, BOT_TRAITOR_MAX_WITNESSES)
	if(!EMERGENCY_IDLE_OR_RECALLED)
		. += BOT_TRAITOR_WITNESSES_NO_SHUTTLE

/// Whether this is as good a moment as it's going to get: few enough watching, an officer counting double.
/datum/bot_brain/proc/good_moment_with(mob/living/V)
	var/can_stand = witnesses_it_can_stand()
	var/watching = 0
	for(var/mob/living/L in view(BOT_SIGHT_RANGE, owner))
		if(L == owner || L == V || L.stat != CONSCIOUS || !(ishuman(L) || issilicon(L)))
			continue
		watching += (L.mind?.assigned_role in GLOB.security_positions) ? 2 : 1
		if(watching > can_stand)
			return FALSE
	return TRUE

/// Follows the target about at a distance, until there's a moment.
/datum/bot_step/paced/stalk
	/// Whether it got beside them with few enough watching.
	var/moment_found = FALSE
	/// Whether it got to them, and there just wasn't one.
	var/waited = FALSE
	/// When it stops following them and gives up for now.
	var/give_up_at = 0

/datum/bot_step/paced/stalk/start(datum/bot_brain/bot)
	moment_found = FALSE
	waited = FALSE
	give_up_at = world.time + BOT_STALK_TIME
	return TRUE

/// A look every couple of seconds: beside them with few enough watching is the moment (TRUE to strike); else closer, by what it has seen of them (foundation/hunt.dm). FALSE when they're gone, shut in something, out of reach, or the time is up.
/datum/bot_step/paced/stalk/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	if(!istype(G)) //the goal was swapped for another under it (paced/continue_clicks() sees to most of those)
		return FALSE
	var/mob/living/V = G.victim()
	var/turf/there = get_turf(V)
	if(!there || V.stat == DEAD || there.z != bot.owner.z || world.time > give_up_at)
		return FALSE
	if(!isturf(V.loc)) //in a cloning pod, a sleeper, a locker: nobody can reach in there, and it needs another time
		return FALSE
	if(bot.owner.Adjacent(V) && bot.good_moment_with(V))
		moment_found = TRUE
		return FALSE
	if(bot.send_security_away(V)) //foundation/false_lead.dm
		give_up_at = max(give_up_at, world.time + 1 MINUTES)
		wait_for = 5
		return TRUE
	if(get_dist(bot.owner, V) > 1)
		// Only by what it's seen (foundation/hunt.dm): them, where they just were, or a search for them
		var/atom/go = bot.mark_whereabouts(G, V)
		if(!go)
			if(bot.search_for_mark(G, V))
				wait_for = 10
				return TRUE
			return FALSE
		// No way to them (a room this ID doesn't open): that's for another time. Waiting it out at the door is the
		// one thing certain to get noticed.
		if(bot.pursuing_kind != "follow" || bot.pursue_target != go)
			if(!bot.can_walk_lawfully_to(go))
				return FALSE
			bot.pursue(go, "follow", force = TRUE)
	else if(get_dist(bot.owner, V) <= 1)
		waited = TRUE
		bot.idle_fidget() //waiting for the room to clear
	wait_for = BOT_STALK_LOOK_GAP
	return TRUE

/// SUCCESS only if it found its moment. Having reached them and found none counts a failed go (failed_goes), so the next try is less fussy.
/datum/bot_step/paced/stalk/finish(datum/bot_brain/bot)
	bot.stop_pursuit()
	if(moment_found)
		return GOAL_STEP_SUCCESS
	if(waited)
		bot.failed_goes++
	return GOAL_STEP_FAIL

/// Until they're dead. The sword comes out and on at the last moment; failing a sword, fists.
/datum/bot_step/paced/strike
	max_clicks = 80

/// The sword drawn and lit as it closes in, at the last moment.
/datum/bot_step/paced/strike/start(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	if(!istype(G))
		return FALSE
	if(!QDELETED(G.sword) && bot.ready_in_hand(G.sword) && !G.sword.active)
		bot.toggle_in_hand(G.sword)
	return TRUE

/// A blow a melee click (sword, or fists with none), a step to the side between, and a chase after them if they run. FALSE when they're dead or gone.
/datum/bot_step/paced/strike/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	if(!istype(G))
		return FALSE
	var/mob/living/V = G.victim()
	if(QDELETED(V) || V.stat == DEAD || !isturf(V.loc))
		return FALSE
	if(!bot.owner.Adjacent(V))
		var/atom/go = bot.mark_whereabouts(G, V) //foundation/hunt.dm
		if(!go)
			if(bot.search_for_mark(G, V)) //got away: after them
				wait_for = 10
				return TRUE
			return FALSE
		return bot.chase_for_a_kill(go, src) //bot_brain.dm: a way to them, or a wait and then letting it go
	bot.stop_pursuit()
	if(!QDELETED(G.sword) && (G.sword in bot.owner.held_items))
		bot.use_item_on(G.sword, V, harm = TRUE)
	else
		bot.owner.a_intent = INTENT_HARM
		bot.owner.UnarmedAttack(V, TRUE)
		bot.owner.a_intent = INTENT_HELP
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	bot.try_combat_sidestep(V)
	wait_for = CLICK_CD_MELEE
	return TRUE

/// Sword away. SUCCESS if they're dead.
/datum/bot_step/paced/strike/finish(datum/bot_brain/bot)
	var/datum/bot_goal/traitor_kill/G = bot.current_goal
	bot.stop_pursuit()
	if(!istype(G))
		return GOAL_STEP_FAIL
	bot.put_sword_away(G.sword)
	var/mob/living/V = G.victim()
	if(V && V.stat == DEAD)
		bot_log(bot, "[V] is dead")
		return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

#undef BOT_TRAITOR_PARK
#undef BOT_STALK_TIME
#undef BOT_TRAITOR_PARK_STEPS
#undef BOT_TRAITOR_WRONG_ITEM_PARK
#undef BOT_TRAITOR_NONE_KNOWN_PARK
#undef BOT_TRAITOR_MAX_WITNESSES
#undef BOT_TRAITOR_WITNESSES_NO_SHUTTLE
#undef BOT_STALK_LOOK_GAP
