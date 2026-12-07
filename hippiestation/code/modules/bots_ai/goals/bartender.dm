// Bartender: keeps a few mixed drinks out on the bar for whoever wants one (goals/eat_and_drink.dm
// - someone after a drink goes to the bar before a vending machine, if there's one poured).
//
// A drink is a glass from the Booze-O-Mat (or an empty one off the counter), the spirit from the booze
// dispenser and the mixer from the soda dispenser. The clicks are the player's: the glass on the
// machine puts it in (chem_dispenser/attackby()), the machine's button pours, taking the glass out
// again hands it back (replace_beaker()); the two mix in the glass; the glass on the bar counter sets
// it down.
//
// How a Bartender comes to do this: /datum/bot_duty/bartender (BOT_DUTY_WORK, run by run_duties() from handle_wander(), bot_brain.dm) picks
// what to mix: what somebody asked for first (next_bar_order(), goals/orders.dm), then a regular's usual, then whatever the bar has poured
// least (pick_drink_to_mix()), and starts a mix_drink goal; each drink chains the next (continue_bar_round()). With the counter stocked
// (BOT_BAR_COUNTER_TARGET drinks out) it goes and stands behind the bar by the machines (start_minding_bar()). Once a shift it puts the
// bar sign on (name_the_bar). The extras (empties, drinks to go, the kitchen pass, keeping order in a fight) are in bartender_extras.dm.

/// The bar is stocked enough with this many drinks out.
#define BOT_BAR_COUNTER_TARGET 4
/// How far from itself a bartender looks for a dispenser, a glass or a table.
#define BOT_BAR_REACH 30
/// A radio order from somebody further off than this (tiles) is carried over to them once it's mixed (bartender_extras.dm start_drink_to_go()).
#define BOT_DRINK_TO_GO_DIST 12

/datum/bot_drink
	var/name
	/// Reagent type -> units, in the order poured. 30u in all fills most of a glass.
	var/list/pours

/datum/bot_drink/gin_tonic
	name = "gin and tonic"
	pours = list(/datum/reagent/consumable/ethanol/gin = 20, /datum/reagent/consumable/tonic = 10)

/datum/bot_drink/rum_coke
	name = "rum and coke"
	pours = list(/datum/reagent/consumable/ethanol/rum = 20, /datum/reagent/consumable/space_cola = 10)

/datum/bot_drink/screwdriver
	name = "screwdriver"
	pours = list(/datum/reagent/consumable/ethanol/vodka = 20, /datum/reagent/consumable/orangejuice = 10)

/datum/bot_drink/whiskey_cola
	name = "whiskey cola"
	pours = list(/datum/reagent/consumable/ethanol/whiskey = 20, /datum/reagent/consumable/space_cola = 10)

/datum/bot_drink/martini
	name = "martini"
	pours = list(/datum/reagent/consumable/ethanol/gin = 20, /datum/reagent/consumable/ethanol/vermouth = 10)

/datum/bot_drink/black_russian
	name = "black russian"
	pours = list(/datum/reagent/consumable/ethanol/vodka = 18, /datum/reagent/consumable/ethanol/kahlua = 12)

GLOBAL_LIST_INIT(bot_bar_menu, init_bot_bar_menu())

/// Every hand-written drink as a datum (GLOB.bot_bar_menu); the planner's own (reaction_planner.dm) are made up from the game's
/// recipes instead.
/proc/init_bot_bar_menu()
	. = list()
	for(var/path in subtypesof(/datum/bot_drink))
		if(path == /datum/bot_drink/planned) //the planner's own (goals/reaction_planner.dm): built from the game's recipes, not written here
			continue
		. += new path

/datum/bot_brain
	/// Dispenser, glass table turf or bar sign turf -> world.time before it's worth another try: somewhere it couldn't get to or got
	/// nothing from.
	var/list/bar_blocked
	/// Drinks it has put out on the bar this shift, for the Bot Shift report.
	var/drinks_served = 0
	/// Drinks mixed because somebody asked for them (goals/orders.dm).
	var/orders_filled = 0

/// Whether this bot tends the bar: a Bartender, or one covering for one (work_role(), bot_hopping.dm).
/datum/bot_brain/proc/is_bartender_job()
	return work_role() == "Bartender"

/// Whether A is in the bar. A Bot Gym bartender's bar is its arena.
/datum/bot_brain/proc/in_bar(atom/A)
	if(!A || QDELETED(A) || A.z != owner.z)
		return FALSE
	var/area/AR = get_area(A)
	return gym_run ? (AR == get_area(owner)) : atlas_area_is(AR, "bar", /area/crew_quarters/bar, owner.z) //foundation/atlas_rooms.dm

/// The working drinks dispenser in the bar that pours reagent_type.
/datum/bot_brain/proc/find_bar_dispenser(reagent_type)
	var/obj/machinery/chem_dispenser/best
	var/best_dist
	for(var/obj/machinery/chem_dispenser/drinks/D as anything in bot_instances_of(/obj/machinery/chem_dispenser/drinks))
		if(!in_bar(D) || !D.is_operational() || !D.cell || !D.dispensable_reagents.Find(reagent_type) || LAZYACCESS(bar_blocked, D) > world.time)
			continue
		// Charge for a pour: its cell runs down after a dozen drinks and fills again slowly, and a bartender walked over, put a glass
		// in, got nothing and gave the drink up, 18 times in a batch (dispense_into_beaker(), goals/synthesize_medicine.dm).
		if(D.cell.charge * D.powerefficiency * 10 < 30)
			continue
		var/dist = get_dist(owner, D)
		if(dist > BOT_BAR_REACH || (best && dist >= best_dist))
			continue
		best = D
		best_dist = dist
	return best

/// A drinking glass it has on it with nothing in it, or null (not a shot glass).
/datum/bot_brain/proc/carried_empty_glass()
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G in owner.GetAllContents())
		if(!istype(G, /obj/item/reagent_containers/food/drinks/drinkingglass/shotglass) && !G.reagents.total_volume)
			return G
	return null

/// Where to get a glass: an empty left on a table in the bar, or the Booze-O-Mat. Only one it has a way to: the nearest was taken
/// whatever stood between, and a bartender set off for the Speakeasy's Booze-O-Mat behind a wall, or across a bar with the air
/// gone out of it, and gave up at the end of the route search (51 times in twelve shifts, and a drink given up each time). One it
/// can't get to is left a few minutes.
/datum/bot_brain/proc/find_glass_source()
	var/list/glasses = list()
	glance_at_items()
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in bot_instances_of(/obj/item/reagent_containers/food/drinks/drinkingglass))
		if(!isturf(G.loc) || !in_bar(G) || G.reagents.total_volume || istype(G, /obj/item/reagent_containers/food/drinks/drinkingglass/shotglass) || !knows_of_in_room(G)) //what it knows of, or can see round the bar (bot_knowledge.dm)
			continue
		if(LAZYACCESS(bar_blocked, G.loc) <= world.time && !goal_type_resting_on(/datum/bot_goal/fetch_glass, G))
			glasses[G] = get_dist(owner, G)
	. = nearest_reachable_bar_thing(glasses)
	if(.)
		return
	var/list/vendors = list()
	for(var/obj/machinery/vending/boozeomat/V as anything in bot_instances_of(/obj/machinery/vending/boozeomat))
		if(!in_bar(V) || V.panel_open || (V.stat & (BROKEN|NOPOWER)) || LAZYACCESS(bar_blocked, V.loc) > world.time || !length(vendor_stock(V, list(/obj/item/reagent_containers/food/drinks/drinkingglass))) || goal_type_resting_on(/datum/bot_goal/fetch_glass, V))
			continue
		vendors[V] = get_dist(owner, V)
	return nearest_reachable_bar_thing(vendors)

/// Of things and their distances, the nearest this bot has a way to; where the ones it hasn't are is left alone three minutes (bar_blocked).
/// A few route searches at most.
/datum/bot_brain/proc/nearest_reachable_bar_thing(list/things)
	for(var/tries in 1 to 3)
		var/atom/nearest
		for(var/atom/A as anything in things)
			if(!nearest || things[A] < things[nearest])
				nearest = A
		if(!nearest)
			return null
		if(can_walk_lawfully_to(nearest))
			return nearest
		things -= nearest
		LAZYSET(bar_blocked, get_turf(nearest), world.time + 3 MINUTES) //the turf: a glass is gone soon enough, and a list holding it is a hard delete
	return null

/// A drink that's been poured and left out: a filled glass on a table in the bar. `reach` is how far this bot would walk for one.
/datum/bot_brain/proc/find_served_drink(reach)
	var/obj/item/best
	var/best_dist
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in bot_instances_of(/obj/item/reagent_containers/food/drinks/drinkingglass))
		if(!isturf(G.loc) || !in_bar(G) || !G.reagents.total_volume || !(locate(/obj/structure/table) in G.loc))
			continue
		var/dist = get_dist(owner, G)
		if(dist > reach || (best && dist >= best_dist) || LAZYACCESS(bar_blocked, G.loc) > world.time)
			continue
		best = G
		best_dist = dist
	return best

/// Whether a glass of this planned drink is already out on the bar.
/datum/bot_brain/proc/drink_out_on_bar(datum/bot_drink/D)
	if(!istype(D, /datum/bot_drink/planned))
		return FALSE
	var/datum/bot_drink/planned/P = D
	var/reagent = P.reagent
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in bot_instances_of(/obj/item/reagent_containers/food/drinks/drinkingglass))
		if(isturf(G.loc) && in_bar(G) && G.reagents.get_reagent_amount(reagent) >= 5 && (locate(/obj/structure/table) in G.loc))
			return TRUE
	return FALSE

/// How many poured drinks are out on the bar's tables.
/datum/bot_brain/proc/drinks_on_bar()
	. = 0
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in bot_instances_of(/obj/item/reagent_containers/food/drinks/drinkingglass))
		if(isturf(G.loc) && in_bar(G) && G.reagents.total_volume && (locate(/obj/structure/table) in G.loc))
			.++

/// The table to put drinks on: one with a bar stool beside it, the emptiest first; failing that any bare table in the bar.
/datum/bot_brain/proc/find_bar_counter()
	var/obj/structure/table/best
	var/best_score
	for(var/obj/structure/table/T as anything in bot_instances_of(/obj/structure/table))
		if(!in_bar(T) || !table_is_bare(T)) //goals/cook.dm
			continue
		var/has_stool = !!gym_run
		for(var/turf/next_to in get_adjacent_open_turfs(T))
			if(locate(/obj/structure/chair/stool) in next_to)
				has_stool = TRUE
				break
		var/glasses = 0
		for(var/obj/item/reagent_containers/food/drinks/D in T.loc)
			glasses++
		var/score = (has_stool ? 0 : 100) + glasses * 5 + get_dist(owner, T) * 0.1
		if(!best || score < best_score)
			best = T
			best_score = score
	return best

/// What to mix when nobody's asked for anything: from every drink the game has a recipe for that this bar's dispensers can pour
/// (goals/reaction_planner.dm), the ones poured least this shift first, and the usual of whoever's come in.
/datum/bot_brain/proc/pick_drink_to_mix()
	var/list/menu = bot_planned_drinks()
	if(!length(menu))
		menu = GLOB.bot_bar_menu
	// A regular's come in: their usual, if it isn't already out on the bar for them
	var/list/usual = regulars_drinks_in_view()
	for(var/datum/bot_drink/D as anything in usual)
		if(LAZYACCESS(bar_usual_until, D.name) > world.time)
			continue //poured for them not long ago: they're not on their third
		if(can_mix(D) && !drink_out_on_bar(D))
			bar_usual_for = D
			return D
	var/list/weights = list()
	for(var/datum/bot_drink/D as anything in menu)
		if(!can_mix(D))
			continue
		weights[D] = 1 / (1 + LAZYACCESS(bar_served, D.name))
	if(!length(weights))
		for(var/datum/bot_drink/D as anything in shuffle(GLOB.bot_bar_menu))
			if(can_mix(D))
				return D
		return null
	return pickweight(weights)

/// Whether the bar's dispensers have everything a drink takes.
/datum/bot_brain/proc/can_mix(datum/bot_drink/D)
	for(var/reagent_type in D.pours)
		if(!find_bar_dispenser(reagent_type))
			return FALSE
	return TRUE

/// Whether it has a way to the dispensers the drink takes, by its own doors. One it hasn't is left alone three minutes (bar_blocked), as a
/// glass it can't get to is (nearest_reachable_bar_thing()). A bartender who'd lost its ID (a job-hopper that left the card behind) had no
/// way through the bar's doors to the dispensers, and started a drink, took a glass, walked up to the counter and gave the drink up, over
/// and over: 23 times in 16 minutes (batch bm5_ev1, run1 Ash Kowalski, "no path to the floor (Officer Beersky's)").
/datum/bot_brain/proc/can_reach_dispensers_for(datum/bot_drink/D)
	var/list/checked = list()
	for(var/reagent_type in D.pours)
		var/obj/machinery/chem_dispenser/dispenser = find_bar_dispenser(reagent_type)
		if(!dispenser)
			return FALSE
		if(dispenser in checked)
			continue
		checked += dispenser
		if(!can_walk_lawfully_to(dispenser))
			LAZYSET(bar_blocked, dispenser, world.time + 3 MINUTES)
			bot_log(src, "no way to [dispenser] by my own doors - leaving the bar's drinks for a few minutes")
			return FALSE
	return TRUE

// ---------------------------------------------------------------------------------------------
// The round
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/bartender
	name = "tending bar"
	jobs = list("Bartender")
	interval_min = 80
	interval_max = 200

/datum/bot_duty/bartender/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	// What somebody has asked for comes before stocking the bar (goals/orders.dm). Something it can't make - "a
	// beer" - gets whatever it would have mixed next.
	var/datum/bot_request/order = bot.next_bar_order()
	if(!order && bot.start_naming_bar())
		return TRUE
	if(!order && bot.drinks_on_bar() >= BOT_BAR_COUNTER_TARGET)
		return bot.start_minding_bar() //nothing to pour: behind the bar, by its machines
	var/datum/bot_drink/D = order?.detail
	bot.bar_usual_for = null
	if(!D || !bot.can_mix(D))
		D = bot.pick_drink_to_mix()
	var/obj/structure/table/counter = bot.find_bar_counter()
	// A bar it can't get to (the air gone out of it, or shut in somewhere else) is no bar to tend.
	if(!D || !counter || (!bot.carried_empty_glass() && !bot.find_glass_source()) || !bot.can_walk_lawfully_to(counter))
		return FALSE
	if(!bot.can_reach_dispensers_for(D))
		return FALSE
	var/datum/bot_goal/mix_drink/G = new(D)
	G.order = order
	G.usual = bot.bar_usual_for == D
	var/started = bot.assign_goal(G)
	if(started && G.usual)
		LAZYSET(bot.bar_usual_until, D.name, world.time + 3 MINUTES) //they're not on their third
	return started

/// Straight on to the next drink when one's served, as a bartender in the middle of a round does: a slacker (low diligence) less
/// reliably.
/datum/bot_brain/proc/continue_bar_round()
	if(prob((1 - diligence) * 40))
		return
	var/datum/bot_duty/bartender/duty = bot_duty_of(/datum/bot_duty/bartender)
	continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), src))

// ---------------------------------------------------------------------------------------------
// One drink
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/mix_drink
	lawful = TRUE
	var/datum/bot_drink/drink
	var/obj/structure/table/counter
	/// The glass it's being mixed in.
	var/obj/item/reagent_containers/food/drinks/drinkingglass/glass
	/// The order this one is for, if somebody asked for it.
	var/datum/bot_request/order
	/// Poured unasked for a regular who's come in.
	var/usual = FALSE

/datum/bot_goal/mix_drink/New(datum/bot_drink/drink)
	. = ..()
	src.drink = drink
	doing = "mixing a [drink.name]"

/datum/bot_goal/mix_drink/resolve_target(datum/bot_brain/bot)
	counter = bot.find_bar_counter()
	target = counter

/datum/bot_goal/mix_drink/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/bartender/S = new
	S.steps = list(new /datum/bot_step/get_glass())
	var/obj/machinery/chem_dispenser/last
	var/datum/bot_step/pour_at_dispenser/visit
	for(var/reagent_type in drink.pours)
		var/obj/machinery/chem_dispenser/D = bot.find_bar_dispenser(reagent_type)
		if(!D)
			return list()
		if(D == last && visit)
			visit.pour[reagent_type] = drink.pours[reagent_type] //the same machine: one visit, the buttons for each in turn
			continue
		var/datum/bot_step/move_to/to_machine = new
		to_machine.step_target = D
		S.steps += to_machine
		visit = new /datum/bot_step/pour_at_dispenser(D, reagent_type, drink.pours[reagent_type])
		S.steps += visit
		last = D
	S.steps += new /datum/bot_step/move_to() //the counter
	S.steps += new /datum/bot_step/serve_drink()
	return list(S)

/datum/bot_goal/mix_drink/on_success(datum/bot_brain/bot)
	if(order)
		LAZYREMOVE(bot.bar_orders, order)
		bot.orders_filled++
		if(order.caller_ref)
			// The next time they're in, it's "the usual": as the planner knows the drink (a hand-written one's the same drink by name), so
			// whether it's out on the bar already can be told
			var/datum/bot_drink/usual_drink = istype(drink, /datum/bot_drink/planned) ? drink : bot_planned_drink_named(drink.name)
			if(usual_drink)
				LAZYSET(bot.bar_regulars, order.caller_ref, usual_drink)
		var/mob/living/who = order.caller_ref?.resolve()
		// Somebody who radioed it in from elsewhere: carried over to them (goals/bartender_extras.dm)
		var/far = ishuman(who) && !bot.in_bar(who) && who.z == bot.owner.z && get_dist(who, bot.owner) > BOT_DRINK_TO_GO_DIST && glass && !QDELETED(glass)
		// Somewhere its ID doesn't open: on the bar, and they're told why, so they don't order again for the same trip that can't be made.
		// A bartender promised drinks into the Genetics Lab, found no way in, and was asked again: 5 deliveries given up in 11 minutes
		// (Bot Shift blockers13 run11, Skyler Voss).
		if(far && !bot.can_walk_lawfully_to(who))
			var/mob/living/carbon/human/H = who
			var/line = "[capitalize(drink.name)] for [H.first_name()], on the bar - I can't get in to [get_area_name(H, TRUE)]."
			bot_say(bot.owner, bot_radio_prefix(order.radio_freq) + line)
			bot_log(bot, "said \"[line]\"")
			H.bot_brain?.no_drinks_brought_until = world.time + 20 MINUTES
			bot.continue_bar_round()
			return
		if(far)
			var/line = "[capitalize(drink.name)] for [who.first_name()] - I'll bring it over."
			bot_say(bot.owner, bot_radio_prefix(order.radio_freq) + line)
			bot_log(bot, "said \"[line]\"")
			var/obj/item/drink_glass = glass
			bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_drink_to_go), drink_glass, who))
			return
		if(who)
			var/line = "[capitalize(drink.name)] for [who.first_name()], on the bar."
			bot_say(bot.owner, bot_radio_prefix(order.radio_freq) + line)
			bot_log(bot, "said \"[line]\"")
	else if(usual)
		for(var/mob/living/carbon/human/H in view(8, bot.owner))
			if(H != bot.owner && H.stat == CONSCIOUS && bot.bar_regulars?[WEAKREF(H)] == drink)
				var/line = "[H.first_name()], the usual's on the bar."
				bot_say(bot.owner, line)
				bot_log(bot, "said \"[line]\"")
				break
	bot.continue_bar_round()

/// An order it couldn't fill is tried again - somebody was stood at the dispenser, the glass got knocked - but
/// not over and over.
/datum/bot_goal/mix_drink/on_give_up(datum/bot_brain/bot)
	if(order && ++order.failures >= 4)
		LAZYREMOVE(bot.bar_orders, order)
		var/mob/living/who = order.caller_ref?.resolve()
		if(who && who.stat == CONSCIOUS)
			bot.say_after_typing(bot_radio_prefix(order.radio_freq) + pick("Sorry, [who.first_name()] - can't get that one made just now.", "No luck with that order, sorry."))

/datum/bot_strategy/bartender/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// An empty glass in hand: one already carried, or fetched - an empty off the counter, or a new one from the Booze-O-Mat.
/datum/bot_step/get_glass
	/// Whether it has sent for a glass already (a second go at the same errand isn't made).
	var/fetched = FALSE

/datum/bot_step/get_glass/execute(datum/bot_brain/bot)
	var/datum/bot_goal/mix_drink/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	G.glass = bot.carried_empty_glass()
	if(G.glass)
		return GOAL_STEP_SUCCESS
	if(fetched)
		return GOAL_STEP_FAIL
	fetched = TRUE
	var/atom/source = bot.find_glass_source()
	if(!source)
		return GOAL_STEP_FAIL
	if(bot.suspend_goal_for(new /datum/bot_goal/fetch_glass(source)))
		return GOAL_STEP_PENDING
	return GOAL_STEP_FAIL

/datum/bot_goal/fetch_glass
	lawful = TRUE
	doing = "getting a glass"

/datum/bot_goal/fetch_glass/New(atom/source)
	. = ..()
	target = source

/datum/bot_goal/fetch_glass/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/// Where it couldn't get one is left a few minutes, so the next look goes elsewhere. A Booze-O-Mat set into the bar's wall passed the
/// route check from where the bartender stood and then had "no path to the wall": rested after a few tries, it went on being chosen and
/// turned down, and the drink given up, 14 times in a shift.
/datum/bot_goal/fetch_glass/on_give_up(datum/bot_brain/bot)
	var/turf/T = get_turf(target)
	if(T)
		LAZYSET(bot.bar_blocked, T, world.time + 3 MINUTES)

/datum/bot_goal/fetch_glass/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/bartender/S = new
	if(istype(target, /obj/machinery/vending))
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/vend_products(list(/obj/item/reagent_containers/food/drinks/drinkingglass)))
	else
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/take_in_hand())
	return list(S)

/// At a dispenser: glass in if it isn't already, the button for the reagent, glass back out.
/datum/bot_step/pour_at_dispenser
	var/obj/machinery/chem_dispenser/dispenser
	var/reagent_type
	var/amount
	/// Everything to pour on this visit: reagent type -> units, in order.
	var/list/pour

/datum/bot_step/pour_at_dispenser/New(obj/machinery/chem_dispenser/dispenser, reagent_type, amount)
	. = ..()
	src.dispenser = dispenser
	src.reagent_type = reagent_type
	src.amount = amount
	pour = list()
	pour[reagent_type] = amount

/datum/bot_step/pour_at_dispenser/execute(datum/bot_brain/bot)
	var/datum/bot_goal/mix_drink/G = bot.current_goal
	var/obj/item/reagent_containers/glass = G?.glass
	if(!istype(G) || QDELETED(glass) || QDELETED(dispenser))
		return GOAL_STEP_FAIL
	// Each way this goes wrong says so: 41 drinks in a batch were given up here with nothing in the log to say why.
	if(!bot.owner.Adjacent(dispenser))
		bot_log(bot, "can't reach [dispenser] from here ([get_dist(bot.owner, dispenser)] tiles, [get_dist(bot.owner, dispenser) <= 1 ? "something in the way across the corner" : "not beside it"])")
		return GOAL_STEP_FAIL
	if(dispenser.beaker != glass)
		if(!bot.is_carried(glass))
			bot_log(bot, "lost hold of [glass] on the way to [dispenser] ([glass.loc])")
			return GOAL_STEP_FAIL
		if(!bot.use_tool_on(glass, dispenser) || dispenser.beaker != glass)
			bot_log(bot, "[glass] wouldn't go in [dispenser] (in my hands: [english_list(bot.owner.held_items, "nothing")], in it: [dispenser.beaker || "nothing"])")
			return GOAL_STEP_FAIL
	bot.human_pause(dispenser)
	if(QDELETED(dispenser) || dispenser.beaker != glass || !bot.owner.Adjacent(dispenser))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(dispenser)
	var/datum/reagent/poured = reagent_type
	var/ok = TRUE
	for(var/each in pour) // the amount row and the reagent's button, a click at a time (goals/reaction_planner.dm)
		if(!bot.pour_by_buttons(dispenser, each, pour[each]))
			ok = FALSE
			poured = each
			break
	// Glass back out, whether or not anything came (the machine's eject button).
	bot.human_pause(dispenser)
	if(QDELETED(dispenser) || !bot.owner.Adjacent(dispenser))
		return GOAL_STEP_FAIL //jostled away from the machine by somebody squeezing past: no pressing its buttons from over there
	bot.owner.face_atom(dispenser)
	if(bot.owner.get_active_held_item() && bot.owner.get_inactive_held_item())
		bot.put_away(bot.owner.get_active_held_item(), allow_equip = FALSE)
	bot.press(dispenser, "eject")
	if(!ok)
		LAZYSET(bot.bar_blocked, dispenser, world.time + 3 MINUTES)
		bot_log(bot, "[dispenser] wouldn't pour any [initial(poured.name)]")
		return GOAL_STEP_FAIL
	return bot.is_carried(glass) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// At the counter: the drink set down on the bar.
/datum/bot_step/serve_drink/execute(datum/bot_brain/bot)
	var/datum/bot_goal/mix_drink/G = bot.current_goal
	if(!istype(G) || QDELETED(G.glass) || QDELETED(G.counter) || !bot.is_carried(G.glass))
		return GOAL_STEP_FAIL
	if(!bot.use_tool_on(G.glass, G.counter) || bot.is_carried(G.glass))
		return GOAL_STEP_FAIL
	bot.drinks_served++
	LAZYINITLIST(bot.bar_served)
	bot.bar_served[G.drink.name] = (bot.bar_served[G.drink.name] || 0) + 1
	bot_log(bot, "put a [G.drink.name] out on the bar")
	return GOAL_STEP_SUCCESS

#undef BOT_BAR_COUNTER_TARGET
#undef BOT_BAR_REACH
#undef BOT_DRINK_TO_GO_DIST

// ---------------------------------------------------------------------------------------------
// The bar's sign
// ---------------------------------------------------------------------------------------------
// The sign over the bar comes on dark at the start of a shift (barsigns.dm: "signoff") and stays dark until somebody with bar access clicks
// it and picks a name off its list (pick_sign()). It's one of the first things a bartender does. Here it's done once a shift: the name one
// the bartender likes, picked off the sign's own list, at the sign; and a talkative one says the bar's open. A sign somebody's already
// named, or that's broken or opened up, is left as it is.

/datum/bot_brain
	/// The bar sign's been seen to this shift.
	var/bar_sign_done = FALSE
	/// The name it gives its bar, off the sign's list: picked the first time.
	var/bar_name_pick

/// A dark bar sign in this bot's bar that its ID works and it can walk up to, the nearest, or null. With none dark at all (or none it's
/// allowed to set) the sign's seen to for the shift and it stops looking.
/datum/bot_brain/proc/find_dark_bar_sign()
	var/any = FALSE
	var/list/signs = list()
	for(var/obj/structure/sign/barsign/S as anything in bot_instances_of(/obj/structure/sign/barsign))
		if(QDELETED(S) || !in_bar(S) || S.broken || S.panel_open || S.chosen_sign || !S.allowed(owner))
			continue
		any = TRUE
		if(LAZYACCESS(bar_blocked, get_turf(S)) > world.time)
			continue
		signs[S] = get_dist(owner, S)
	if(!any)
		bar_sign_done = TRUE
		return null
	return nearest_reachable_bar_thing(signs)

/// The bar sign put on, if it's still to do: TRUE if that's what it's gone to do.
/datum/bot_brain/proc/start_naming_bar()
	if(bar_sign_done)
		return FALSE
	var/obj/structure/sign/barsign/S = find_dark_bar_sign()
	if(!S)
		return FALSE
	return assign_goal(new /datum/bot_goal/name_the_bar(S))

/datum/bot_goal/name_the_bar
	lawful = TRUE
	doing = "putting the bar sign on"

/datum/bot_goal/name_the_bar/New(obj/structure/sign/barsign/S)
	. = ..()
	target = S

/datum/bot_goal/name_the_bar/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/bartender/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/name_bar_sign())
	return list(S)

/datum/bot_goal/name_the_bar/on_give_up(datum/bot_brain/bot)
	var/turf/T = get_turf(target)
	if(T)
		LAZYSET(bot.bar_blocked, T, world.time + 3 MINUTES)

/datum/bot_goal/name_the_bar/on_success(datum/bot_brain/bot)
	bot.continue_bar_round()

/// At the sign: the list read down for a few seconds (fifty-odd names), then the name clicked.
/datum/bot_step/paced/name_bar_sign
	max_clicks = 2
	var/obj/structure/sign/barsign/sign
	/// Whether it has read down the sign's list of names.
	var/read = FALSE
	/// Whether the sign took a name.
	var/named = FALSE

/datum/bot_step/paced/name_bar_sign/start(datum/bot_brain/bot)
	sign = bot.current_goal?.target
	read = FALSE
	named = FALSE
	if(!istype(sign) || QDELETED(sign) || sign.chosen_sign || !bot.owner.Adjacent(sign))
		bot_log(bot, "the bar sign's out of reach or already on ([sign ? sign.name : "gone"])")
		return FALSE
	return TRUE

/datum/bot_step/paced/name_bar_sign/do_click(datum/bot_brain/bot)
	if(QDELETED(sign) || sign.chosen_sign || !bot.owner.Adjacent(sign))
		return FALSE
	if(!read)
		read = TRUE
		bot.owner.face_atom(sign)
		wait_for = rand(25, 60) //reading down the list
		return TRUE
	if(!bot.bar_name_pick)
		bot.bar_name_pick = pick(get_bar_names())
	bot.use_atom_answering(sign, "Bar Sign", bot.bar_name_pick)
	named = !QDELETED(sign) && !!sign.chosen_sign
	return FALSE

/datum/bot_step/paced/name_bar_sign/finish(datum/bot_brain/bot)
	bot.bar_sign_done = TRUE //whether or not it took: not walked back to again and again
	if(!named)
		bot_log(bot, "the bar sign didn't take [bot.bar_name_pick || "a name"]")
		return GOAL_STEP_FAIL
	var/bar_name = sign.chosen_sign.name
	bot_log(bot, "put the bar sign on: [bar_name]")
	bot_tally("bar sign put on")
	if(prob(bot.sociability * 60))
		bot.say_after_typing(";" + bot_fresh_pick(bot, list("[bar_name] is open!", "Bar's open.", "Bar's open, come and get a drink.", "[bar_name]'s open for business.")))
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Behind the bar
// ---------------------------------------------------------------------------------------------
// With the drinks out and nobody waiting, a bartender went off round the station: between jobs 62% of a shift (batch bm3_pairB, 2026-11-28),
// and the duty walked it back each time something was wanted. A player behind a quiet bar stays there: by the machines, looking about, there
// when somebody comes in. Here it goes to stand by the bar's dispensers and stays a while (start_bar_stay(): next_wander_time, idle,
// bot_brain.dm), the drinks it serves in the middle of it aside (stay_until, end_goal()); the bar duty still takes it off to pour the moment
// there's an order or the counter's short. After every second stay it has a while off the bar: its breaks, a bite and its bag are leisure
// (run_duties(BOT_DUTY_LEISURE)), which runs only when no stay is on.

/// A spot behind the bar: a floor tile by one of the bar's drinks dispensers, nearest first, that it can get to.
/datum/bot_brain/proc/behind_bar_spot(turf/not_here)
	var/list/spots = list()
	for(var/obj/machinery/chem_dispenser/drinks/D as anything in bot_instances_of(/obj/machinery/chem_dispenser/drinks))
		if(QDELETED(D) || !in_bar(D))
			continue
		for(var/turf/open/T in get_adjacent_open_turfs(D))
			if(T != not_here && in_bar(T) && !is_blocked_turf(T, TRUE) && !(locate(/obj/structure/chair) in T))
				spots[T] = not_here ? rand(1, 10) : get_dist(owner, T) //moving along: any of them, not the nearest every time
	return nearest_reachable_bar_thing(spots)

/// Back behind the bar if it's wandered off, or a while longer there if it's there: TRUE if that's what it's gone to do.
/datum/bot_brain/proc/start_minding_bar()
	var/area/here = get_area(owner)
	if(world.time < bar_free_until)
		return FALSE //a while off the bar (below)
	if(in_bar(owner))
		for(var/obj/machinery/chem_dispenser/drinks/D in range(2, owner))
			// There: it stays a while, once. Every look used to push the stay on by another one to three minutes, so with nothing ordered a
			// bartender stood on one tile for four minutes and more (sil1, w1a: 4 of 24 shifts flagged it frozen). After the stay it moves
			// along behind the bar, as a bartender does between customers.
			if(!bar_stay_until)
				start_bar_stay()
				return FALSE
			if(world.time < bar_stay_until)
				next_wander_time = max(next_wander_time, bar_stay_until) //a drink served in the middle of it doesn't end it
				return FALSE
			bar_stay_until = 0
			stay_until = 0
			// Every second stay, a while off the bar: a break, a bite, its bag, a stroll. Stay after stay, they'd never come round.
			if(++bar_stays_running >= 2)
				bar_stays_running = 0
				bar_free_until = world.time + rand(1 MINUTES, 3 MINUTES)
				bot_log_verbose(src, "off the bar for a while")
				return FALSE
			var/turf/along = behind_bar_spot(get_turf(owner))
			if(along && along != get_turf(owner))
				return assign_goal(new /datum/bot_goal/mind_the_bar(along))
			return FALSE
	if(!prob(70))
		return FALSE
	var/turf/T = behind_bar_spot()
	if(!T)
		return FALSE
	bot_log_verbose(src, "back behind the bar from [here]")
	return assign_goal(new /datum/bot_goal/mind_the_bar(T))

/datum/bot_brain
	/// Behind the bar: until when it stays where it is (start_minding_bar())
	var/bar_stay_until = 0
	/// Stays behind the bar one after another (start_minding_bar()): every second one is followed by a while off it, till bar_free_until.
	var/bar_stays_running = 0
	var/bar_free_until = 0

/// A stay where it stands behind the bar, 40-90 s, that the drinks it serves in the middle of don't end (stay_until, end_goal(),
/// bot_goals.dm). Bot Shift night29: of 133 times a bartender got back behind the bar, 94 times it was off on a stroll before doing
/// anything else, 90 of them within about a second, and walked back again by its duty.
/datum/bot_brain/proc/start_bar_stay()
	bar_stay_until = world.time + rand(40 SECONDS, 90 SECONDS)
	stay_until = bar_stay_until
	stay_spot = get_turf(owner)
	next_wander_time = max(next_wander_time, bar_stay_until)

/datum/bot_goal/mind_the_bar
	lawful = TRUE
	doing = "minding the bar"

/datum/bot_goal/mind_the_bar/New(turf/T)
	. = ..()
	target = T

/datum/bot_goal/mind_the_bar/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/bartender/S = new
	S.steps = list(new /datum/bot_step/move_to())
	return list(S)

/datum/bot_goal/mind_the_bar/on_success(datum/bot_brain/bot)
	// The stay starts on getting there (one under way goes on: it stays a while, once)
	if(world.time < bot.bar_stay_until)
		bot.next_wander_time = max(bot.next_wander_time, bot.bar_stay_until)
	else
		bot.start_bar_stay()
	bot_log(bot, "behind the bar")
	bot_tally("bartender back behind the bar")
