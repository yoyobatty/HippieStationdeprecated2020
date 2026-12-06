// More for the bartender (jobs scope 2026-11-29, wave 1 tasks 14, 16 and 18). Before this a bartender spent 67% of a shift between jobs
// (job_time.py, bm3_setK/L): mixing 14%, glasses 4%. Each is what a player behind the bar does between orders:
//
//  - Empties. Glasses drunk dry and left on the bar's tables or floor are gathered up, a couple at a time, and set back on the counter
//    the bartender takes its glasses from (fetch_glass reads an empty off the counter before the Booze-O-Mat).
//  - Drinks to go. An order radioed in by somebody who isn't in the bar is carried over to them once it's mixed, set down beside them.
//  - The kitchen pass. Dishes the cook's put out on the kitchen's counters are carried through to the bar's tables when the bar's
//    short of something to eat.
//  - Keeping order. A fight in the bar gets a warning, and then the bar's shotgun.
//
// Entry points: the duties bar_empties and kitchen_pass (BOT_DUTY_WORK, Bartender only); drink_to_go is started by mix_drink's
// on_success() (bartender.dm) for an order radioed in from elsewhere; bar_keep_order() is called from on_saw_violence() (bot_witness.dm).

/// Between one look round for empties or dishes and the next.
#define BOT_BAR_EXTRAS_GAP (3 MINUTES)
/// The bar's well enough fed with this many dishes on its tables.
#define BOT_BAR_DISHES 2

/datum/bot_brain
	/// Not another look round the bar for empty glasses before this.
	var/next_bar_empties = 0
	/// Not another look at the kitchen's counter for dishes to carry through before this.
	var/next_kitchen_pass = 0

/// Raw stuff a cook works with, not a dish anybody would eat off the counter.
GLOBAL_LIST_INIT(bot_not_a_dish, typecacheof(list(/obj/item/reagent_containers/food/snacks/grown, /obj/item/reagent_containers/food/snacks/meat, /obj/item/reagent_containers/food/snacks/dough, /obj/item/reagent_containers/food/snacks/flatdough, /obj/item/reagent_containers/food/snacks/egg, /obj/item/reagent_containers/food/snacks/monkeycube, /obj/item/reagent_containers/food/snacks/doughslice, /obj/item/reagent_containers/food/snacks/pie/cream)))

/// Empty glasses lying about the bar, away from the counter the bartender pours at: on the floor, or on any table but that one.
/datum/bot_brain/proc/bar_empties(obj/structure/table/counter)
	. = list()
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in bot_instances_of(/obj/item/reagent_containers/food/drinks/drinkingglass))
		if(QDELETED(G) || !isturf(G.loc) || G.reagents.total_volume || !in_bar(G))
			continue
		if(counter && G.loc == counter.loc)
			continue
		. += G

/datum/bot_duty/bar_empties
	name = "collecting empty glasses"
	jobs = list("Bartender")
	interval_min = 400
	interval_max = 900

/datum/bot_duty/bar_empties/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_bar_empties || (bot.state == BOT_STATE_GOAL && bot.current_goal))
		return FALSE
	bot.next_bar_empties = world.time + BOT_BAR_EXTRAS_GAP
	var/obj/structure/table/counter = bot.find_bar_counter()
	if(!counter)
		return FALSE
	var/list/empties = bot.bar_empties(counter)
	if(length(empties) < 2) //one glass can wait for the next look
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/collect_empties(counter))

/datum/bot_goal/collect_empties
	lawful = TRUE
	doing = "collecting the empties"
	/// Empty glasses it has set back on the counter so far.
	var/carried = 0

/datum/bot_goal/collect_empties/New(obj/structure/table/counter)
	. = ..()
	target = counter

/datum/bot_goal/collect_empties/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/collect_empties/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/structure/table/counter = target
	if(QDELETED(counter))
		return GOAL_STEP_FAIL
	var/list/in_hand = list()
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G in H.held_items)
		if(!G.reagents.total_volume)
			in_hand += G
	// Two hands' worth, then back to the counter
	if(length(in_hand) < 2 && step.stage != "back")
		var/list/empties = bot.bar_empties(counter)
		var/obj/item/nearest
		for(var/obj/item/G as anything in empties)
			if(!nearest || get_dist(H, G) < get_dist(H, nearest))
				nearest = G
		if(nearest && step.actions < 40 && length(H.get_empty_held_indexes()))
			return step.fetch(bot, nearest) //into a hand: two glasses are carried in the hands, as a player does
		else
			step.stage = "back"
	if(!length(in_hand))
		return carried ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
	step.stage = "back"
	if(!H.Adjacent(counter))
		return step.go_to(bot, counter)
	var/obj/item/G = in_hand[1]
	if(!bot.use_tool_on(G, counter) || bot.is_carried(G))
		return GOAL_STEP_FAIL
	carried++
	if(length(in_hand) > 1)
		return step.again(bot, 5)
	bot_log(bot, "BAR: [carried] empt[carried == 1 ? "y" : "ies"] back on the counter")
	bot.telemetry_event("bar_empties", list("glasses" = carried))
	bot_tally("empty glasses collected", carried)
	if(length(bot.bar_empties(counter)) >= 1 && step.actions < 40)
		step.stage = "start" //another round of the tables
		// Its walks and fetches counted afresh: a round is three (two glasses and back), and the step fails at its seventh, so a third
		// round's first fetch gave the errand up with four glasses set back and more about (the G15 bar scenarios, every run)
		step.tries = 0
		return step.again(bot, 5)
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Drinks to go
// ---------------------------------------------------------------------------------------------

/// Starts carrying a drink just mixed for somebody who asked for it from elsewhere. TRUE if it set off.
/datum/bot_brain/proc/start_drink_to_go(obj/item/reagent_containers/food/drinks/drinkingglass/glass, mob/living/carbon/human/who)
	if(QDELETED(glass) || QDELETED(who) || who.stat == DEAD || who.z != owner.z)
		return FALSE
	return assign_goal(new /datum/bot_goal/drink_to_go(glass, who))

/datum/bot_goal/drink_to_go
	lawful = TRUE
	doing = "taking a drink over to somebody"
	var/obj/item/reagent_containers/food/drinks/drinkingglass/glass
	var/datum/weakref/who_ref

/datum/bot_goal/drink_to_go/New(obj/item/reagent_containers/food/drinks/drinkingglass/G, mob/living/carbon/human/who)
	. = ..()
	glass = G
	who_ref = WEAKREF(who)
	target = who

/datum/bot_goal/drink_to_go/resolve_target(datum/bot_brain/bot)
	var/mob/living/carbon/human/who = who_ref?.resolve()
	target = (QDELETED(glass) || QDELETED(who) || who.stat == DEAD) ? null : who

/// No way to them after all (a door shut since, or they moved somewhere it can't go): they're told it's on the bar, and don't ask for
/// another to be brought for a while.
/datum/bot_goal/drink_to_go/on_give_up(datum/bot_brain/bot)
	var/mob/living/carbon/human/who = who_ref?.resolve()
	if(QDELETED(who) || who.stat != CONSCIOUS)
		return
	who.bot_brain?.no_drinks_brought_until = world.time + 20 MINUTES
	if(bot.has_headset())
		bot.say_after_typing(bot_radio_prefix(FREQ_COMMON) + "Sorry, [who.first_name()] - can't get through to you. Your drink's at the bar.")

/datum/bot_goal/drink_to_go/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/drink_to_go/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/carbon/human/who = who_ref?.resolve()
	if(QDELETED(glass) || QDELETED(who) || who.stat == DEAD)
		return GOAL_STEP_FAIL
	if(!bot.is_carried(glass))
		if(!isturf(glass.loc) || ++step.tries > 3)
			return GOAL_STEP_FAIL
		return step.fetch(bot, glass)
	if(!H.Adjacent(who))
		if(++step.actions > 90)
			return GOAL_STEP_FAIL
		return step.follow(bot, who) //gives up after three looks with no way to them
	bot.stop_pursuit()
	if(!bot.ready_in_hand(glass))
		return GOAL_STEP_FAIL
	// Hands are the only way this game passes something over: set down by them, on a table beside them if there is one
	var/obj/structure/table/T
	for(var/turf/next in get_adjacent_open_turfs(who))
		T = locate() in next
		if(T && H.Adjacent(T))
			break
		T = null
	if(T)
		bot.use_tool_on(glass, T)
	else
		H.dropItemToGround(glass)
	H.face_atom(who)
	bot_say(H, pick("Here's your [glass.name], [who.first_name()].", "Drink for [who.first_name()]. Enjoy.", "One [glass.name], as ordered."))
	bot_log(bot, "BAR: took [glass] over to [who] in [get_area_name(who, TRUE)]")
	bot.telemetry_event("drink_to_go", list("drink" = "[glass]", "area" = get_area_name(who, TRUE)))
	bot_tally("drinks taken to go")
	// A bot that asked for it drinks it, there and then
	if(who.bot_brain && who.bot_brain.state == BOT_STATE_WANDER && !who.bot_brain.current_goal)
		var/datum/bot_goal/have_drink/D = new
		D.given = glass
		who.bot_brain.assign_goal(D)
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// The kitchen pass
// ---------------------------------------------------------------------------------------------

/// Whether a thing's a dish (not an ingredient) set out on a table.
/proc/bot_is_dish_out(obj/item/reagent_containers/food/snacks/F)
	return istype(F) && isturf(F.loc) && !is_type_in_typecache(F, GLOB.bot_not_a_dish) && (locate(/obj/structure/table) in F.loc)

/datum/bot_duty/kitchen_pass
	name = "carrying dishes through from the kitchen"
	jobs = list("Bartender")
	interval_min = 600
	interval_max = 1200

/datum/bot_duty/kitchen_pass/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_kitchen_pass || (bot.state == BOT_STATE_GOAL && bot.current_goal))
		return FALSE
	bot.next_kitchen_pass = world.time + BOT_BAR_EXTRAS_GAP
	var/on_bar = 0
	var/list/waiting = list()
	for(var/obj/item/reagent_containers/food/snacks/F as anything in bot_instances_of(/obj/item/reagent_containers/food/snacks))
		if(QDELETED(F) || !bot_is_dish_out(F) || F.z != bot.owner.z)
			continue
		if(bot.dish_on_kitchen_pass(F))
			waiting += F
		else if(bot.in_bar(F))
			on_bar++
	if(on_bar >= BOT_BAR_DISHES || length(waiting) < 2)
		bot_log_verbose(bot, "kitchen pass: [on_bar] dish(es) at the bar, [length(waiting)] on the kitchen's counter - nothing to carry")
		return FALSE //the bar's fed, or the kitchen hasn't enough out to spare
	// The nearest: a pick of them all, in the Bot Gym, was as often another arena's kitchen as its own, no way to it, and the next look a
	// minute or two off (gym "dishes the cook's put out", 2 of 4, 2026-12-05)
	var/obj/item/dish
	for(var/obj/item/F as anything in waiting)
		if(!dish || get_dist(bot.owner, F) < get_dist(bot.owner, dish))
			dish = F
	if(!bot.can_walk_lawfully_to(dish))
		bot_log_verbose(bot, "kitchen pass: no lawful way to [dish]")
		return FALSE
	var/obj/structure/table/T = bot.find_bar_dish_table()
	if(!T)
		bot_log_verbose(bot, "kitchen pass: no free table in the bar for [dish]")
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/kitchen_pass(dish, T))

/// Turfs a Bot Gym scenario counts as its kitchen (gym/scenarios_wave1.dm): the arena's one area is both bar and kitchen.
GLOBAL_LIST_EMPTY(bot_gym_kitchen_turfs)

/// A dish on the kitchen's counter.
/datum/bot_brain/proc/dish_on_kitchen_pass(obj/item/F)
	if(gym_run)
		return get_turf(F) in GLOB.bot_gym_kitchen_turfs
	return istype(get_area(F), /area/crew_quarters/kitchen)

/// A table in the bar for a dish: not the counter the drinks go on, the emptiest of food first.
/datum/bot_brain/proc/find_bar_dish_table()
	var/obj/structure/table/counter = find_bar_counter()
	var/obj/structure/table/best
	var/best_score
	for(var/obj/structure/table/T as anything in bot_instances_of(/obj/structure/table))
		if(!in_bar(T) || T == counter || !table_is_bare(T))
			continue
		if(gym_run && (T.loc in GLOB.bot_gym_kitchen_turfs))
			continue //the gym's kitchen
		var/plates = 0
		for(var/obj/item/reagent_containers/food/snacks/F in T.loc)
			plates++
		var/score = plates * 5 + get_dist(owner, T) * 0.1
		if(!best || score < best_score)
			best = T
			best_score = score
	return best

/datum/bot_goal/kitchen_pass
	lawful = TRUE
	doing = "bringing a dish through from the kitchen"
	var/obj/item/dish
	var/obj/structure/table/table

/datum/bot_goal/kitchen_pass/New(obj/item/D, obj/structure/table/T)
	. = ..()
	dish = D
	table = T
	target = D

/datum/bot_goal/kitchen_pass/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/kitchen_pass/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(dish) || QDELETED(table))
		return GOAL_STEP_FAIL
	if(!bot.is_carried(dish))
		if(!isturf(dish.loc) || ++step.tries > 3)
			return GOAL_STEP_FAIL
		return step.fetch(bot, dish)
	if(!H.Adjacent(table))
		return step.go_to(bot, table)
	if(!bot.use_tool_on(dish, table) || bot.is_carried(dish))
		return GOAL_STEP_FAIL
	bot_log(bot, "BAR: brought [dish] through from the kitchen")
	bot.telemetry_event("kitchen_pass", list("dish" = "[dish]"))
	bot_tally("dishes brought to the bar")
	return GOAL_STEP_SUCCESS

#undef BOT_BAR_EXTRAS_GAP
#undef BOT_BAR_DISHES

// ---------------------------------------------------------------------------------------------
// Keeping order (wave 1 task 15; the user's ruling: the full list)
// ---------------------------------------------------------------------------------------------
// A fight in the bar: the bartender tells them to take it outside, once. If the same somebody's still at it within two minutes, the
// bartender takes up the bar's shotgun (two beanbag rounds as it comes, ammo_box/magazine/internal/shot) and steps in.

/// How long a warning holds: the same somebody at it again inside this gets the shotgun.
#define BOT_BAR_WARNING_HOLDS (2 MINUTES)
/// How far off the bar's shotgun can be for the bartender to go for it in the middle of a fight.
#define BOT_BAR_SHOTGUN_REACH 6

/datum/bot_brain
	/// weakref -> when it was told to take it outside
	var/list/bar_warned

/// Called from on_saw_violence() (bot_witness.dm). TRUE if the bartender's dealt with it, warning or shotgun.
/datum/bot_brain/proc/bar_keep_order(mob/living/carbon/human/assailant, mob/living/carbon/human/victim)
	if(work_role() != "Bartender" || !in_bar(victim) || !in_bar(owner) || bot_is_wanted(victim))
		return FALSE
	var/datum/weakref/ref = WEAKREF(assailant)
	var/warned_at = LAZYACCESS(bar_warned, ref)
	if(!warned_at || world.time > warned_at + BOT_BAR_WARNING_HOLDS)
		LAZYSET(bar_warned, ref, world.time)
		owner.face_atom(assailant)
		bot_say(owner, pick("Hey! [assailant.first_name()], take it outside!", "Not in my bar, [assailant.first_name()]. Knock it off.", "That's enough! Last warning, [assailant.first_name()].", "Oi! No fighting in here."))
		bot_log(src, "BAR: warned [assailant] off fighting in the bar")
		telemetry_event("bar_order", list("step" = "warning", "who" = "[assailant]"))
		bot_tally("bar warnings")
		return TRUE
	// Still at it: the shotgun
	var/obj/item/gun/ballistic/shotgun/doublebarrel/gun = locate() in owner.GetAllContents()
	if(!gun)
		for(var/obj/item/gun/ballistic/shotgun/doublebarrel/G as anything in bot_instances_of(/obj/item/gun/ballistic/shotgun/doublebarrel))
			if(isturf(G.loc) && in_bar(G) && get_dist(owner, G) <= BOT_BAR_SHOTGUN_REACH)
				gun = G
				break
		if(gun && !owner.Adjacent(gun))
			LAZYREMOVE(bar_warned, ref)
			if(state == BOT_STATE_GOAL)
				drop_goals("a fight in the bar")
			if(assign_goal(new /datum/bot_goal/bar_shotgun(gun, assailant)))
				bot_log(src, "BAR: [assailant] kept at it - going for the shotgun")
				return TRUE
			gun = null
		if(gun && !try_pickup_target(gun, TRUE))
			gun = null
	if(gun)
		ready_in_hand(gun)
		bot_log(src, "BAR: [assailant] kept at it - taking the shotgun to them")
		telemetry_event("bar_order", list("step" = "shotgun", "who" = "[assailant]"))
		bot_tally("bar shotgun drawn")
		bot_say(owner, pick("I warned you!", "Right, that's it.", "Out. Now."))
	LAZYREMOVE(bar_warned, ref)
	step_in_against(assailant) //bot_witness.dm
	return TRUE

/// Over to the bar's shotgun, picked up, and on to whoever's fighting.
/datum/bot_goal/bar_shotgun
	doing = "getting the shotgun"
	var/obj/item/gun/ballistic/shotgun/doublebarrel/gun
	var/datum/weakref/brawler_ref

/datum/bot_goal/bar_shotgun/New(obj/item/gun/G, mob/living/carbon/human/brawler)
	. = ..()
	gun = G
	target = G
	brawler_ref = WEAKREF(brawler)

/datum/bot_goal/bar_shotgun/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/bar_shotgun/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/brawler = brawler_ref?.resolve()
	if(QDELETED(gun) || QDELETED(brawler) || brawler.stat == DEAD)
		return GOAL_STEP_FAIL
	if(!bot.is_carried(gun))
		if(!isturf(gun.loc) || ++step.tries > 2)
			return GOAL_STEP_FAIL
		return step.fetch(bot, gun)
	bot.ready_in_hand(gun)
	bot_log(bot, "BAR: [brawler] kept at it - taking the shotgun to them")
	bot.telemetry_event("bar_order", list("step" = "shotgun", "who" = "[brawler]"))
	bot_tally("bar shotgun drawn")
	bot_say(bot.owner, pick("I warned you!", "Right, that's it.", "Out. Now."))
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, step_in_against), brawler), TRUE)
	return GOAL_STEP_SUCCESS

#undef BOT_BAR_WARNING_HOLDS
#undef BOT_BAR_SHOTGUN_REACH
