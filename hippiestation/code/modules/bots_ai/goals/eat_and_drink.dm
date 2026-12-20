// Eating and drinking. Bots get hungry like anyone - nutrition drains about 3 a minute, faster on the
// move - and used to do nothing about it: what they bought from vending machines stayed in their
// pockets for the rest of the shift.
//
//  - peckish, with nothing better to do: eat. Whatever's already in a pocket first, then a dish off the
//    kitchen's counter if the cook has put any out, then the nearest snack machine.
//  - properly hungry: the same, but ahead of work, and work stops chaining straight into more work
//    until it's seen to (has_pressing_need(), continue_goal_chain()).
//  - a coffee or a can from a machine now and then, drunk a gulp at a time over a minute.
//  - the wrapper goes in a bin if there's one within reach, and on the floor if there isn't.
//
// All with the player's own clicks: food in hand used on yourself is a bite (snacks/attack()), a drink
// a gulp (drinks/attack()), a can's tab pulled first (attack_self()).

/// Below this a bot stops what it's doing to eat. NUTRITION_LEVEL_HUNGRY is 250; the game's "starving" is 150.
#define BOT_NUTRITION_HUNGRY 200
/// Stops eating about here, even with food left (NUTRITION_LEVEL_WELL_FED is 450).
#define BOT_NUTRITION_ENOUGH 440
/// How far off (tiles) a dish on a counter or a snack machine is worth walking to for a meal.
#define BOT_MEAL_REACH 50
/// The same for a drink poured at the bar or a machine's can (a barfly will cross 80: resolve_target()).
#define BOT_DRINK_REACH 20

/// Food nobody eats as it comes: raw ingredients, and things that only look like food.
GLOBAL_LIST_INIT(bot_inedible_food, typecacheof(list(
	/obj/item/reagent_containers/food/snacks/grown,
	/obj/item/reagent_containers/food/snacks/meat/slab,
	/obj/item/reagent_containers/food/snacks/meat/rawcutlet,
	/obj/item/reagent_containers/food/snacks/dough,
	/obj/item/reagent_containers/food/snacks/flatdough,
	/obj/item/reagent_containers/food/snacks/doughslice,
	/obj/item/reagent_containers/food/snacks/egg,
	/obj/item/reagent_containers/food/snacks/monkeycube,
	/obj/item/reagent_containers/food/snacks/deadmouse,
	/obj/item/reagent_containers/food/snacks/badrecipe,
	// What the kitchen cooks with, left on the counter: the same batch (bm5_ev1) had bots walk over to eat 18 raw pastry bases, a stick of
	// butter, raw bacon, carp that hasn't been near a pan and spider eggs as their meal.
	/obj/item/reagent_containers/food/snacks/rawpastrybase,
	/obj/item/reagent_containers/food/snacks/pastrybase,
	/obj/item/reagent_containers/food/snacks/piedough,
	/obj/item/reagent_containers/food/snacks/cakebatter,
	/obj/item/reagent_containers/food/snacks/butter,
	/obj/item/reagent_containers/food/snacks/rawkhinkali,
	/obj/item/reagent_containers/food/snacks/meat/rawbacon,
	/obj/item/reagent_containers/food/snacks/carpmeat,
	/obj/item/reagent_containers/food/snacks/spidereggs,
)))

/// Food with liquid electricity in it, the blood of Ethereals: anybody else it shocks a quarter of the seconds it's in them, Paralyze 4 s then
/// 6 s with the hands let go (reagents/food_reagents.dm), and the energy bar's wrapper says so ("you probably shouldn't eat this if you're not
/// an Ethereal"). Not bought or eaten by anybody else (vendor_fare(), is_edible_now()): in the gym's eight snacks in a row the bot ate them,
/// lay shocked 8 to 16 s, and the snack it was about to bite fell and the meal was given up.
GLOBAL_LIST_INIT(bot_ethereal_food, typecacheof(list(
	/obj/item/reagent_containers/food/snacks/energybar,
	/obj/item/reagent_containers/food/snacks/burger/empoweredburger,
)))

/datum/bot_brain
	/// Nutrition below which this bot starts thinking about food - everyone's stomach is different.
	var/hunger_point = 0
	/// Nothing to eat was to be had: not before this again.
	var/meal_retry_time = 0
	/// Vending machine -> when to consider it again: ones it set off for and couldn't get to.
	var/list/vendor_blocked
	var/meals_eaten = 0
	var/drinks_drunk = 0
	/// "You don't feel like eating any more junk food at the moment!" (snacks/attack()): told that, it leaves junk food alone till this
	/// time, or till it would go down again (sick_of_junk()).
	var/sick_of_junk_until = 0
	/// Told by the bartender it can't get in here (goals/bartender.dm): no drink asked to be brought over before this.
	var/no_drinks_brought_until = 0

/// Junk food won't go down just now: the game refuses it to anybody whose satiety is low and isn't starving, and it has been told so
/// once. A cargo tech bought beef jerky, was refused it and tried the same jerky again every few minutes, 13.8 minutes of it (Bot Shift
/// blockers13 run1, Cam Oyelaran).
/datum/bot_brain/proc/sick_of_junk()
	if(world.time >= sick_of_junk_until)
		return FALSE
	if(owner.satiety >= -150 || owner.nutrition <= NUTRITION_LEVEL_STARVING + 50 || HAS_TRAIT(owner, TRAIT_VORACIOUS))
		sick_of_junk_until = 0 //it would go down now
		return FALSE
	return TRUE

/// Below the nutrition at which this bot starts thinking about food (its own hunger_point, 240-320).
/datum/bot_brain/proc/is_peckish()
	if(HAS_TRAIT(owner, TRAIT_NOHUNGER))
		return FALSE
	if(!hunger_point)
		hunger_point = rand(240, 320)
	return owner.nutrition < hunger_point

/datum/bot_brain/proc/is_hungry()
	return owner.nutrition < BOT_NUTRITION_HUNGRY && !HAS_TRAIT(owner, TRAIT_NOHUNGER)

/// A need of the bot's own that work shouldn't carry on over - see continue_goal_chain() (bot_brain.dm).
/datum/bot_brain/proc/has_pressing_need()
	return !gym_scripted && is_hungry() && world.time >= meal_retry_time

/// Whether this is something to eat as it comes: it has something in it, isn't a raw ingredient (GLOB.bot_inedible_food) and isn't in a box of ingredients or a bag of produce.
/datum/bot_brain/proc/is_edible_now(obj/item/reagent_containers/food/snacks/F)
	if(QDELETED(F) || !F.reagents?.total_volume || is_type_in_typecache(F, GLOB.bot_inedible_food))
		return FALSE
	if(!isethereal(owner) && is_type_in_typecache(F, GLOB.bot_ethereal_food))
		return FALSE //it shocks whoever isn't an Ethereal (GLOB.bot_ethereal_food)
	if(F.junkiness && sick_of_junk())
		return FALSE
	// Not out of a box of ingredients or a bag of produce - that's somebody's work, their own included.
	return !istype(F.loc, /obj/item/storage/box/ingredients) && !istype(F.loc, /obj/item/storage/bag)

/datum/bot_brain/proc/carried_food()
	for(var/obj/item/reagent_containers/food/snacks/F in owner.GetAllContents())
		if(is_edible_now(F) && !bot_set_aside_for_another(F, owner)) //a cook with a meal to take to somebody had it itself on the way
			return F
	return null

/// A dish somebody has put out on a table in the kitchen, the bar or the cafeteria. In the Bot Gym, on any table in the arena.
/datum/bot_brain/proc/find_served_food()
	var/obj/item/best
	var/best_dist
	for(var/obj/item/reagent_containers/food/snacks/F as anything in bot_instances_of(/obj/item/reagent_containers/food/snacks))
		if(!isturf(F.loc) || F.z != owner.z || !is_edible_now(F) || !(locate(/obj/structure/table) in F.loc) || bot_set_aside_for_another(F, owner))
			continue
		var/dist = get_dist(owner, F)
		if(dist > BOT_MEAL_REACH || (best && dist >= best_dist) || LAZYACCESS(kitchen_blocked, F.loc) > world.time)
			continue
		var/area/A = get_area(F)
		if(gym_run ? (A != get_area(owner)) : (!istype(A, /area/crew_quarters/kitchen) && !istype(A, /area/crew_quarters/bar) && !istype(A, /area/crew_quarters/cafeteria)))
			continue
		best = F
		best_dist = dist
	return best

/// What V has in stock that's a kind of base_type and that the bot can pay for, as product records. A crew member who'd spent their
/// money walked to the snack machine anyway and was turned away at it, again and again: 21 times one assistant in an hour of a low-pop
/// shift, two dozen meals given up a shift, with nothing in the log to say why (the machine's "You do not possess the funds").
/datum/bot_brain/proc/vendor_fare(obj/machinery/vending/V, base_type)
	. = list()
	var/no_junk = ispath(base_type, /obj/item/reagent_containers/food/snacks) && sick_of_junk()
	for(var/datum/data/vending_product/R in V.product_records)
		if(R.amount > 0 && ispath(R.product_path, base_type) && can_afford_from(V, R.product_path)) //bot_knowledge.dm
			if(!isethereal(owner) && is_type_in_typecache(R.product_path, GLOB.bot_ethereal_food))
				continue //the energy bar: it shocks whoever isn't an Ethereal (GLOB.bot_ethereal_food)
			if(no_junk)
				var/obj/item/reagent_containers/food/snacks/S = R.product_path
				if(initial(S.junkiness))
					continue
			. += R

/// The nearest working machine of one of vendor_types with something of base_type to sell.
/datum/bot_brain/proc/find_fare_vendor(list/vendor_types, base_type, reach)
	var/obj/machinery/vending/best
	var/best_dist
	for(var/vendor_type in vendor_types)
		for(var/obj/machinery/vending/V as anything in bot_instances_of(vendor_type))
			if(QDELETED(V) || V.z != owner.z || V.panel_open || (V.stat & (BROKEN|NOPOWER)) || LAZYACCESS(vendor_blocked, V) > world.time)
				continue
			var/dist = get_dist(owner, V)
			if(dist > reach || (best && dist >= best_dist))
				continue
			if(gym_run && get_area(V) != get_area(owner))
				continue
			if(!length(vendor_fare(V, base_type)))
				continue
			best = V
			best_dist = dist
	return best

/// Writes off a dish or a drink it can't get to, or a vending machine: not that again for a while.
/datum/bot_brain/proc/block_refreshment(atom/source)
	if(istype(source, /obj/machinery/vending))
		LAZYSET(vendor_blocked, source, world.time + 10 MINUTES)
	else if(istype(source, /obj/item/reagent_containers/food/drinks))
		LAZYSET(bar_blocked, get_turf(source), world.time + 5 MINUTES)
	else if(isturf(source?.loc))
		LAZYSET(kitchen_blocked, source.loc, world.time + 5 MINUTES)

/// What's left in the hands after a meal: into a bin if one is within reach, dropped where it stands otherwise.
/datum/bot_brain/proc/dispose_of_leftovers()
	for(var/obj/item/I in owner.held_items)
		var/empty_drink = istype(I, /obj/item/reagent_containers/food/drinks) && !I.reagents?.total_volume && !istype(I, /obj/item/reagent_containers/food/drinks/drinkingglass)
		if(!istype(I, /obj/item/trash) && !empty_drink)
			continue
		var/obj/machinery/disposal/bin/bin = locate() in range(1, owner)
		if(bin && use_item_on(I, bin))
			continue
		human_pause(owner)
		owner.dropItemToGround(I)

// ---------------------------------------------------------------------------------------------
// The duties
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/eat_when_hungry
	name = "getting something to eat"
	tier = BOT_DUTY_URGENT
	priority = 10
	interval_min = 100
	interval_max = 200

/datum/bot_duty/eat_when_hungry/try_start(datum/bot_brain/bot)
	if(!bot.is_hungry() || world.time < bot.meal_retry_time || !bot.mouth_covers())
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/have_meal())

/datum/bot_duty/eat_when_peckish
	name = "having a bite"
	tier = BOT_DUTY_LEISURE
	interval_min = 150
	interval_max = 300

/datum/bot_duty/eat_when_peckish/try_start(datum/bot_brain/bot)
	if(!bot.is_peckish() || world.time < bot.meal_retry_time || !bot.mouth_covers())
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/have_meal())

/datum/bot_duty/have_a_drink
	name = "having a drink"
	tier = BOT_DUTY_LEISURE
	interval_min = 1800
	interval_max = 4200

/datum/bot_duty/have_a_drink/try_start(datum/bot_brain/bot)
	if(!prob(40 + bot.sociability * 40) || !bot.mouth_covers())
		return FALSE
	if(bot.radio_a_drink_order())
		return FALSE //it'll be brought over (goals/bartender_extras.dm)
	return bot.assign_goal(new /datum/bot_goal/have_drink())

/// Somebody at work a long way from the kitchen, with a cook on shift: something to eat asked for over the radio, a third of the time.
/datum/bot_brain/proc/radio_a_food_order()
	if(gym_run || !prob(35) || !bot_on_duty(list("Cook"), owner) || !has_headset())
		return FALSE
	if(!is_my_department(get_area(owner)) || istype(get_area(owner), /area/crew_quarters/kitchen))
		return FALSE
	var/obj/structure/table/T = find_serving_table()
	if(!T || get_dist(owner, T) < 30)
		return FALSE
	// Security won't stop to eat with a nanosuit loose, and the plate sat there going cold
	if(is_security_job() && suit_at_large())
		return FALSE
	return call_for(/datum/bot_request_kind/food_order, pick("Kitchen, could you send something to eat over to [get_area_name(owner, TRUE)]?", "Cook, any chance of a meal brought up to [get_area_name(owner, TRUE)]? I can't get away.", "Kitchen, I'm starving in [get_area_name(owner, TRUE)]. Anything going?"))

/// Somebody at work a long way from the bar, with a bartender on shift: a drink asked for over the radio, to be brought over, a third of
/// the time. Nobody did in the w1a batch: every one of the bar's 27 orders was said at the bar.
/datum/bot_brain/proc/radio_a_drink_order()
	if(gym_run || world.time < no_drinks_brought_until || !prob(35) || owner.drunkenness >= 20 || !bot_on_duty(list("Bartender"), owner) || !has_headset())
		return FALSE
	if(!is_my_department(get_area(owner)) || istype(get_area(owner), /area/crew_quarters/bar))
		return FALSE
	var/obj/structure/table/counter = find_bar_counter()
	if(!counter || get_dist(owner, counter) < 30)
		return FALSE
	var/list/menu = bot_planned_drinks()
	var/datum/bot_drink/D = length(menu) ? pick(menu) : pick(GLOB.bot_bar_menu)
	if(!D)
		return FALSE
	return call_for(/datum/bot_request_kind/bar_order, pick("Bartender, could you send  [D.name] over to [get_area_name(owner, TRUE)]?", "Bartender, any chance of  [D.name]? I'm stuck in [get_area_name(owner, TRUE)].", "Could the bar bring me  [D.name]? [get_area_name(owner, TRUE)]."), D)

// ---------------------------------------------------------------------------------------------
// A meal
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/have_meal
	lawful = TRUE
	doing = "getting something to eat"
	/// What it's eating, once that's in hand.
	var/obj/item/reagent_containers/food/snacks/food
	/// A dish brought over to it: that one, beside it
	var/obj/item/reagent_containers/food/snacks/given
	/// What it had was junk food and wouldn't go down (sick_of_junk()): off for something proper, not a wait.
	var/junk_refused = FALSE
	/// Something over its mouth that wouldn't come off (mouth_covers()): not the machine's fault, nor the dish's - a wait, then.
	var/mouth_stays_covered = FALSE

/datum/bot_goal/have_meal/resolve_target(datum/bot_brain/bot)
	if(given && !QDELETED(given) && isturf(given.loc) && (get_dist(bot.owner, given) <= 2 || bot.can_walk_lawfully_to(given)))
		target = given //brought over to it (goals/assistant_lathe.dm deliver_item), or left for it on the counter (bot_loans.dm)
		return
	food = bot.carried_food()
	if(food)
		target = bot.owner
		return
	// The nearest one there's a way to. A plate on a table inside the kitchen, or a machine in a room this ID doesn't
	// open, used to be set out for and given up on at the door.
	for(var/tries in 1 to 4)
		target = bot.find_served_food()
		// Nothing out on the counter and the cook's right there: it asks (goals/recipe_engine.dm) rather than walking off to a machine
		if(!target && bot.ask_the_cook())
			bot.meal_retry_time = world.time + 90 SECONDS
			return
		// At work a long way from the kitchen: asked for over the radio, to be brought over (goals/recipe_engine.dm cook_recipe)
		if(!target && tries == 1 && bot.radio_a_food_order())
			bot.meal_retry_time = world.time + 4 MINUTES
			return
		target ||= bot.find_fare_vendor(list(/obj/machinery/vending/snack), /obj/item/reagent_containers/food/snacks, BOT_MEAL_REACH)
		if(!target || (bot.can_walk_lawfully_to(target) && !bot.in_bad_air(target))) //not a plate in a room with no air: it was set out for, refused, and picked again, 21 times
			break
		bot.block_refreshment(target)
		target = null
	if(!target)
		bot.meal_retry_time = world.time + 3 MINUTES

/datum/bot_goal/have_meal/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/refreshment/S = new
	if(target == bot.owner)
		S.steps = list(new /datum/bot_step/paced/eat_food())
	else if(istype(target, /obj/machinery/vending))
		var/datum/data/vending_product/pick = pick(bot.vendor_fare(target, /obj/item/reagent_containers/food/snacks))
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/vend_products(list(pick.product_path)), new /datum/bot_step/paced/eat_food())
	else
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/take_in_hand(), new /datum/bot_step/paced/eat_food())
	return list(S)

/datum/bot_goal/have_meal/on_give_up(datum/bot_brain/bot)
	if(junk_refused)
		bot.meal_retry_time = world.time + 10 SECONDS //not the machine's fault, nor that there's nothing about: something that isn't junk
		return
	if(mouth_stays_covered)
		bot.meal_retry_time = world.time + 2 MINUTES
		return
	// A dish or a machine it couldn't get to: that's left alone for a while and it tries for something else. Anything
	// else failing means there's nothing to be had just now.
	if((istype(target, /obj/item) && isturf(target.loc)) || istype(target, /obj/machinery/vending))
		bot.block_refreshment(target)
	else
		bot.meal_retry_time = world.time + 3 MINUTES

/datum/bot_strategy/refreshment/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// One bite at a time until it's gone or the bot has had enough.
/datum/bot_step/paced
	/// How many times this run has waited out a fall (waits_out_a_fall()).
	var/fall_waits = 0

/// Knocked down mid-bite or mid-gulp, what it was eating or drinking let go of (a shock: an energy bar's liquid electricity, Paralyze 4 s then
/// 6 s, and the hands let go): TRUE, with a second's wait, while it's down or the thing lies within reach out of its hands, so the next click
/// picks it back up (ready_in_hand()) and goes on, as a player does, rather than the meal given up with the snack on the floor (gym "a snack
/// from the machine...": a meal given up so in 1 of 7 runs, on every build). Thirty seconds at most.
/datum/bot_step/paced/proc/waits_out_a_fall(datum/bot_brain/bot, obj/item/I)
	if(QDELETED(I) || QDELETED(bot?.owner) || fall_waits >= 30)
		return FALSE
	if(!bot.owner.incapacitated() && ((I in bot.owner.held_items) || !isturf(I.loc) || get_dist(bot.owner, I) > 1))
		return FALSE
	fall_waits++
	if(fall_waits == 1)
		bot_log(bot, "knocked off [I] - up first, then [I] again")
	wait_for = 1 SECONDS
	return TRUE

/datum/bot_step/paced/eat_food
	max_clicks = 40
	var/obj/item/reagent_containers/food/snacks/food
	var/bites = 0

/datum/bot_step/paced/eat_food/start(datum/bot_brain/bot)
	var/datum/bot_goal/have_meal/G = bot.current_goal
	food = (istype(G) && !QDELETED(G.food)) ? G.food : null
	if(!food)
		// The dish it walked over for, if it's now in hand; otherwise whatever it has just bought.
		var/obj/item/reagent_containers/food/snacks/fetched = bot.current_goal?.target
		food = (istype(fetched) && bot.is_carried(fetched)) ? fetched : bot.carried_food()
	bites = 0
	if(food)
		bot_log(bot, "eating [food]")
	return !!food

/datum/bot_step/paced/eat_food/own_item()
	return food

/// Everything over its mouth that has to come off before anything goes down: the mask and the hat or helmet both, as is_mouth_covered()
/// counts them. An empty list if the mouth's clear; null if not all of it can come off (air it can't breathe, or one that won't), so none
/// of it's taken off for nothing. A breath mask off and a hardsuit helmet still over the mouth put nothing down, and the EVA gear-up had the
/// mask straight back on: 286 meals given up that way in one batch, a gas mask under a hat that covers the mouth 71 more (Bot Shift
/// fin1205; Jordan Blake, Skyler Voss).
/datum/bot_brain/proc/mouth_covers()
	if(!owner.is_mouth_covered())
		return list()
	if(!turf_air_is_breathable(get_turf(owner))) //goals/refill_internals.dm
		return null
	. = list()
	var/obj/item/mask = owner.wear_mask
	if(mask && (mask.flags_cover & MASKCOVERSMOUTH))
		. += mask
	var/obj/item/hat = owner.head
	if(hat && (hat.flags_cover & HEADCOVERSMOUTH))
		. += hat
	for(var/obj/item/I in .)
		if(HAS_TRAIT(I, TRAIT_NODROP))
			return null

/// Takes off one of the things over its mouth to eat or drink, as a person does, in air it can breathe: the hat or helmet first, the mask
/// under it on the next click (the eating step comes back for it). Nothing goes down through it: a miner in the mining base with the explorer
/// mask it had put on for Lavaland gave up its meal six times in eleven minutes, the cheesie honkers in hand each time (Bot Shift ev1204
/// run5, Quinn Larsen). A hardsuit's helmet goes back into the suit, as its own button does it. TRUE if that one came off.
/datum/bot_brain/proc/uncover_mouth_for(obj/item/what)
	var/list/covers = mouth_covers()
	if(!length(covers))
		return FALSE
	var/obj/item/cover = covers[length(covers)]
	bot_log(src, "taking off [cover] for [what]")
	var/obj/item/clothing/suit/space/hardsuit/suit = owner.wear_suit
	if(istype(suit) && suit.suittoggled && suit.helmet == cover)
		telemetry_shortcut("toggle helmet", suit, null)
		suit.ToggleHelmet()
	else
		swap_out_worn(cover, null)
		if(owner.head != cover && owner.wear_mask != cover && !on_another(cover)) //not one somebody else has on (swap_out_worn())
			LAZYADD(mouth_covers_off, WEAKREF(cover)) //put back on when it's done (cover_mouth_again())
	return owner.head != cover && owner.wear_mask != cover

/datum/bot_brain
	/// What it took off its face for a meal or a drink (uncover_mouth_for()), the last one off last: weakrefs, put back on when it's done.
	var/list/mouth_covers_off

/// Back on with what came off for the meal, as a person does it (the last off is the first back on). A miner's gas mask came off at the
/// vending machine in the mining base with both hands full, so it fell to the floor, was never put on again, and the miner went out on the
/// rock and home with none: dress_for_lavaland found no mask to put on, gave up four times and the miner stood about the station for 28
/// minutes with its job undone (Bot Shift batch fin1205c run8, Robin Castellanos).
/datum/bot_brain/proc/cover_mouth_again()
	var/list/was_off = mouth_covers_off
	mouth_covers_off = null
	for(var/i in length(was_off) to 1 step -1)
		var/datum/weakref/ref = was_off[i]
		var/obj/item/clothing/cover = ref?.resolve()
		if(QDELETED(cover) || QDELETED(owner) || owner.incapacitated())
			continue
		var/slot = istype(cover, /obj/item/clothing/mask) ? ITEM_SLOT_MASK : ITEM_SLOT_HEAD
		if(owner.get_item_by_slot(slot))
			continue //something else is on there now
		// paced: the meal's finish has just put the food or the cup away or down, and the mask is taken up a beat after, not in the same
		// instant: 381 of the 383 instant_swaps in have_drink and have_meal in a 12-shift batch were here (bm8a)
		wear(cover, slot, TRUE) //goals/engineer_gear.dm; out of reach (it has walked off), or on somebody else now, and it stays where it is

/// Switches to help intent before it uses something on itself, as a player presses 1. On harm intent food used on yourself hits you
/// with it (snacks/attack()), and a beaker or a bottle gets splashed over you (glass/attack()). TRUE if it had to switch.
/datum/bot_brain/proc/help_intent_for_self()
	if(owner.a_intent == INTENT_HELP)
		return FALSE
	owner.a_intent = INTENT_HELP
	return TRUE

/datum/bot_step/paced/eat_food/do_click(datum/bot_brain/bot)
	if(QDELETED(food) || !food.reagents?.total_volume || bites >= 40)
		return FALSE
	if(bot.owner.nutrition >= BOT_NUTRITION_ENOUGH)
		return FALSE
	// paced: what it bought is put in the bag by the pickup that took it off the tray, and the first bite draws it a beat later, not in the same
	// instant (20 of the 48 instant_swaps in a Bot Shift run were here and at drink_up)
	if(!bot.ready_in_hand(food, TRUE))
		return waits_out_a_fall(bot, food) //knocked down with it, or it fell: up, and it picked back up, then the bite
	if(bot.owner.is_mouth_covered())
		// The food just taken into the hand and the mask off a beat after, not in the same instant (bot_human.dm): 440 of the 12-shift batch bm8a's
		// pickups followed by something coming off in one instant were a meal or a drink and its mask
		if(!bites && !bot.beat_after_taking(food))
			return FALSE
		if(bites || !bot.uncover_mouth_for(food))
			var/datum/bot_goal/have_meal/G = bot.current_goal
			if(istype(G))
				G.mouth_stays_covered = TRUE
			return FALSE
		wait_for = 5
		return TRUE
	// A miner still on harm intent from shooting at the fauna took out the same 4no raisins four times in 9 minutes and never got a bite
	// down (Bot Shift night2 run11, Pat Holloway).
	if(bot.help_intent_for_self())
		wait_for = 2
		return TRUE
	var/before = food.reagents.total_volume
	bot.use_item_on(food, bot.owner)
	if(!QDELETED(food) && food.reagents?.total_volume >= before)
		if(waits_out_a_fall(bot, food))
			return TRUE //knocked down in the bite, the food dropped: not junk refused, nor a meal given up
		var/mob/living/carbon/me = bot.owner
		if(food.junkiness && me.satiety < -150 && me.nutrition > NUTRITION_LEVEL_STARVING + 50 && !HAS_TRAIT(me, TRAIT_VORACIOUS))
			bot.sick_of_junk_until = world.time + 10 MINUTES
			var/datum/bot_goal/have_meal/G = bot.current_goal
			if(istype(G))
				G.junk_refused = TRUE
			bot_log(bot, "don't feel like any more junk food - something proper next time")
		return FALSE //wouldn't go down (too full, sick of junk food, or something over the mouth)
	bites++
	// The last bite takes the food with it. The minute's clear-out (forget_deleted()) used to drop the meal here as "what it was after is gone",
	// eaten and never counted.
	if(QDELETED(food) && istype(bot.current_goal, /datum/bot_goal/have_meal))
		bot.current_goal.target = null
	wait_for = rand(6, 14) //chewing
	return TRUE

/datum/bot_step/paced/eat_food/finish(datum/bot_brain/bot)
	if(bites)
		bot.meals_eaten++
		var/datum/bot_goal/have_meal/meal = bot.current_goal
		if(istype(meal) && meal.given)
			bot.had_its_order() //bot_loans.dm
		// What it ate takes a few minutes to count (15 nutrition a unit, 0.4u a tick): not straight back for another.
		bot.meal_retry_time = world.time + (bot.is_hungry() ? 45 SECONDS : 2 MINUTES)
	// What's left of it goes back in a pocket for later rather than being carried about in the hand.
	if(!QDELETED(food) && (food in bot.owner.held_items))
		bot.put_away(food, allow_equip = FALSE)
	food = null
	bot.cover_mouth_again()
	bot.dispose_of_leftovers()
	return bites ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// A drink
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/have_drink
	lawful = TRUE
	doing = "getting a drink"

/datum/bot_goal/have_drink
	/// A drink brought over to it (goals/bartender_extras.dm): that one, beside it
	var/obj/item/reagent_containers/food/drinks/given

/datum/bot_goal/have_drink/resolve_target(datum/bot_brain/bot)
	if(given && !QDELETED(given) && isturf(given.loc) && get_dist(bot.owner, given) <= 2)
		target = given
		return
	// Something the bartender has poured, if the bar's near enough - a regular will cross the station for it -
	// and it hasn't had enough already. Otherwise a machine. Whichever's nearest with a way to it.
	for(var/tries in 1 to 4)
		if(bot.owner.drunkenness < 20)
			target = bot.find_served_drink(bot.has_habit(BOT_HABIT_BARFLY) ? 80 : BOT_DRINK_REACH) //goals/bartender.dm
		if(!target)
			target = bot.find_fare_vendor(list(/obj/machinery/vending/coffee, /obj/machinery/vending/cola), /obj/item/reagent_containers/food/drinks, BOT_DRINK_REACH)
		if(!target || (bot.can_walk_lawfully_to(target) && !bot.in_bad_air(target))) //not a plate in a room with no air: it was set out for, refused, and picked again, 21 times
			break
		bot.block_refreshment(target)
		target = null

/datum/bot_goal/have_drink/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/refreshment/S = new
	if(istype(target, /obj/machinery/vending))
		var/datum/data/vending_product/pick = pick(bot.vendor_fare(target, /obj/item/reagent_containers/food/drinks))
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/vend_products(list(pick.product_path)), new /datum/bot_step/paced/drink_up(pick.product_path))
	else
		doing = "having a drink at the bar"
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/take_in_hand(), new /datum/bot_step/paced/drink_up())
	return list(S)

/// A drink on the bar it couldn't get to (the wrong side of the counter): not that table again for a while.
/datum/bot_goal/have_drink/on_give_up(datum/bot_brain/bot)
	bot.block_refreshment(target)

/// A gulp, a pause, a gulp, until the cup's empty.
/datum/bot_step/paced/drink_up
	max_clicks = 30
	var/drink_type
	var/obj/item/reagent_containers/food/drinks/drink
	var/gulps = 0

/datum/bot_step/paced/drink_up/New(drink_type)
	. = ..()
	src.drink_type = drink_type

/datum/bot_step/paced/drink_up/start(datum/bot_brain/bot)
	if(drink_type)
		drink = bot.find_carried_tool(drink_type)
	else
		// The glass it walked over to the bar for.
		var/obj/item/reagent_containers/food/drinks/poured = bot.current_goal?.target
		drink = (istype(poured) && bot.is_carried(poured)) ? poured : null
	gulps = 0
	return drink && drink.reagents?.total_volume

/datum/bot_step/paced/drink_up/own_item()
	return drink

/datum/bot_step/paced/drink_up/do_click(datum/bot_brain/bot)
	if(QDELETED(drink) || !drink.reagents?.total_volume || gulps >= 20)
		return FALSE
	if(!bot.ready_in_hand(drink, TRUE)) //paced, as eat_food's
		return waits_out_a_fall(bot, drink)
	if(!drink.is_drainable())
		bot.toggle_in_hand(drink) //a can: pull the tab
		if(!drink.is_drainable())
			return FALSE
		wait_for = rand(5, 10)
		return TRUE
	if(bot.owner.is_mouth_covered())
		if(!gulps && !bot.beat_after_taking(drink)) //the cup just taken, the mask off a beat after
			return FALSE
		if(gulps || !bot.uncover_mouth_for(drink))
			return FALSE
		wait_for = 5
		return TRUE
	if(bot.help_intent_for_self())
		wait_for = 2
		return TRUE
	var/before = drink.reagents.total_volume
	bot.use_item_on(drink, bot.owner)
	if(!QDELETED(drink) && drink.reagents.total_volume >= before)
		return waits_out_a_fall(bot, drink)
	gulps++
	bot.idle_fidget() //looks about between mouthfuls rather than staring at the machine
	// A gulp every second or two, as a player clicks through a drink. It was every 3-8 s, a glass in hand for a minute or more: the Turing
	// judge's least human windows for officers, engineers and the Captain were have_drink ones, the active hand full (batch bm3_pairG)
	wait_for = rand(8, 20)
	return TRUE

/datum/bot_step/paced/drink_up/finish(datum/bot_brain/bot)
	if(gulps)
		bot.drinks_drunk++
	// A bar glass goes back on the bar, empty or not, for the bartender to deal with.
	if(istype(drink, /obj/item/reagent_containers/food/drinks/drinkingglass) && !QDELETED(drink) && (drink in bot.owner.held_items))
		var/obj/structure/table/bar_top = locate() in range(1, bot.owner)
		if(!bar_top || !bot.use_tool_on(drink, bar_top))
			bot.put_away(drink, allow_equip = FALSE)
	drink = null
	bot.cover_mouth_again()
	bot.dispose_of_leftovers()
	return gulps ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

#undef BOT_NUTRITION_HUNGRY
#undef BOT_NUTRITION_ENOUGH
#undef BOT_MEAL_REACH
#undef BOT_DRINK_REACH
