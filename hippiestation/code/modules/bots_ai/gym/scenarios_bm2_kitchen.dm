// Bot gym scenarios for the bot content push 2026-11-28, area "kitchen" (goals/recipe_engine.dm).
//
// Everything of the engine is reached by name here (text2path(), call(), `:`), so the "before" build of ab_gym.sh compiles with the
// engine file as it is in HEAD: without the engine these scenarios have nothing to issue, and fail.
//
// Layout letters (a real kitchen's furniture): u microwave, p food processor, R the produce smartfridge, H the refrigerator (milk, soy
// milk, eggs), K the kitchen cabinet (flour, rice, sugar), M the meat freezer, N the dinnerware vendor, s a sink, q a table with the
// condiments on it (salt, pepper, enzyme, a rolling pin, a knife), b the prep table, t the serving table, y a deep fryer.

/datum/bot_scenario/kitchen
	job = "Cook"
	time_limit = 300 SECONDS
	max_goal_attempts = 3
	layout = list(
		"###############",
		"#R.p.u.t..b..Y#",
		"#..........q..#",
		"#H.K.M.N.s.B..#",
		"###############")
	/// The dish to cook, by its name in the crafting menu
	var/dish_name
	var/dishes_wanted = 1
	/// What the produce smartfridge starts with
	var/list/fridge_stock
	/// Left out of the kitchen
	var/list/leave_out
	/// What the condiment table has on it
	var/list/condiments = list(/obj/item/reagent_containers/food/condiment/saltshaker, /obj/item/reagent_containers/food/condiment/peppermill,
		/obj/item/reagent_containers/food/condiment/enzyme, /obj/item/kitchen/rollingpin, /obj/item/kitchen/knife)
	var/dish_result
	/// Whether the condiment spot has a table at it
	var/stock_table = TRUE

/datum/bot_scenario/kitchen/setup()
	build_pantry()

/// The kitchen's furniture and stock, as at the start of a shift. Called again to put it all back for the next dish of a sweep.
/datum/bot_scenario/kitchen/proc/build_pantry()
	for(var/char in placed)
		for(var/atom/A as anything in placed[char])
			if(!QDELETED(A))
				qdel(A)
	placed = list()
	for(var/turf/T in markers["u"])
		place("u", new /obj/machinery/microwave(T))
	for(var/turf/T in markers["p"])
		place("p", new /obj/machinery/processor(T))
	for(var/turf/T in markers["y"])
		place("y", new /obj/machinery/deepfryer(T))
	for(var/turf/T in markers["H"])
		place("H", new /obj/structure/closet/secure_closet/freezer/fridge(T))
	for(var/turf/T in markers["K"])
		place("K", new /obj/structure/closet/secure_closet/freezer/kitchen(T))
	for(var/turf/T in markers["M"])
		place("M", new /obj/structure/closet/secure_closet/freezer/meat(T))
	for(var/turf/T in markers["N"])
		place("N", new /obj/machinery/vending/dinnerware(T))
	for(var/turf/T in markers["Y"])
		place("Y", new /obj/machinery/reagentgrinder(T))
	for(var/turf/T in markers["s"])
		place("s", new /obj/structure/sink/kitchen(T))
	for(var/turf/T in markers["b"])
		place("b", new /obj/structure/table(T))
	for(var/turf/T in markers["q"])
		if(stock_table)
			place("q", new /obj/structure/table(T))
		for(var/path in condiments)
			new path(T)
	for(var/turf/T in markers["R"])
		var/obj/machinery/smartfridge/fridge = new(T)
		for(var/path in fridge_stock)
			new path(fridge)
		fridge.update_icon()
		place("R", fridge)

/datum/bot_scenario/kitchen/post_spawn()
	give_job_id(list(ACCESS_KITCHEN))

/// The dish in the cookbook, if the engine's in the build.
/datum/bot_scenario/kitchen/proc/the_dish(name)
	if(!text2path("/datum/bot_goal/cook_dish/cook_recipe"))
		return null
	return call("/proc/bot_dish_named")(lowertext(name))

/datum/bot_scenario/kitchen/make_goal()
	var/path = text2path("/datum/bot_goal/cook_dish/cook_recipe")
	var/datum/dish = the_dish(dish_name)
	if(!path || !dish)
		log_line("no recipe engine (or no dish called '[dish_name]') in this build")
		return null
	dish_result = dish.vars["result"]
	return new path(dish)

/// How many of the dish are out on the serving table.
/datum/bot_scenario/kitchen/proc/served()
	. = 0
	if(!dish_result)
		return
	for(var/char in list("t", "b", "q"))
		for(var/turf/T in markers[char])
			for(var/obj/item/I in T)
				if(istype(I, dish_result))
					.++

/datum/bot_scenario/kitchen/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return served() >= dishes_wanted ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// One craft: the parts out of the kitchen, laid out on the prep table, Make
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/kitchen/fried_egg
	name = "kitchen engine: a fried egg from the pantry (salt, pepper, an egg out of the fridge)"
	desc = "The crafting menu's Fried egg wants salt, pepper and an egg. The shakers are on the condiment table, the eggs in a locked fridge. The cook takes them to the prep table, lays them out, makes it, and puts it on the counter."
	dish_name = "Fried egg"

// ---------------------------------------------------------------------------------------------
// The census: what a real kitchen's pantry runs to
// ---------------------------------------------------------------------------------------------

/// What Botany delivers to the smartfridge, a spread of the crops that go in dishes (three of each).
GLOBAL_LIST_INIT(bot_kitchen_produce, list(
	/obj/item/reagent_containers/food/snacks/grown/potato, /obj/item/reagent_containers/food/snacks/grown/carrot, /obj/item/reagent_containers/food/snacks/grown/tomato,
	/obj/item/reagent_containers/food/snacks/grown/cabbage, /obj/item/reagent_containers/food/snacks/grown/corn, /obj/item/reagent_containers/food/snacks/grown/eggplant,
	/obj/item/reagent_containers/food/snacks/grown/apple, /obj/item/reagent_containers/food/snacks/grown/banana, /obj/item/reagent_containers/food/snacks/grown/citrus/orange,
	/obj/item/reagent_containers/food/snacks/grown/citrus/lemon, /obj/item/reagent_containers/food/snacks/grown/citrus/lime, /obj/item/reagent_containers/food/snacks/grown/chili,
	/obj/item/reagent_containers/food/snacks/grown/soybeans, /obj/item/reagent_containers/food/snacks/grown/berries, /obj/item/reagent_containers/food/snacks/grown/grapes,
	/obj/item/reagent_containers/food/snacks/grown/cherries, /obj/item/reagent_containers/food/snacks/grown/pumpkin, /obj/item/reagent_containers/food/snacks/grown/oat,
	/obj/item/reagent_containers/food/snacks/grown/mushroom/plumphelmet, /obj/item/reagent_containers/food/snacks/grown/mushroom/chanterelle, /obj/item/reagent_containers/food/snacks/grown/garlic,
	/obj/item/reagent_containers/food/snacks/grown/watermelon, /obj/item/reagent_containers/food/snacks/grown/parsnip, /obj/item/reagent_containers/food/snacks/grown/onion,
))

/datum/bot_scenario/kitchen/census
	name = "kitchen engine: how many dishes of the game's cookbook a real kitchen's pantry runs to"
	desc = "Not a test of the cook but a measure of the pantry: for each food crafting recipe, whether the engine can see a way to the dish from the kitchen's own stock (the fridge, the cabinet, the meat freezer, the dinnerware vendor, the sink, the condiment table, the smartfridge's produce). Logs the numbers and what's most often missing."
	time_limit = 60 SECONDS

/datum/bot_scenario/kitchen/census/setup()
	fridge_stock = list()
	for(var/path in GLOB.bot_kitchen_produce)
		for(var/i in 1 to 3)
			fridge_stock += path
	..()

/datum/bot_scenario/kitchen/census/make_goal()
	return null

/datum/bot_scenario/kitchen/census/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hascall(brain, "engine_next_action"))
		fail_reason = "no recipe engine in this build"
		return BOT_GYM_FAIL
	call("/proc/bot_cookbook_init")()
	var/list/book = GLOB.vars["bot_cookbook"]
	var/prep = first_placed("b")
	var/ok = 0
	var/list/missing_counts = list()
	var/list/doable = list()
	var/list/blocked_by = list()
	for(var/datum/dish in book)
		var/action = call(brain, "engine_next_action")(dish, prep, list())
		if(action)
			ok++
			doable += dish.vars["name"]
		else
			var/why = brain.vars["engine_missing"] || "?"
			missing_counts[why] = (missing_counts[why] || 0) + 1
			var/list/all_missing = brain.vars["engine_missing_all"]
			if(length(all_missing) == 1)
				var/atom/A = all_missing[1]
				var/name = ispath(A, /atom) ? initial(A.name) : "[A]"
				blocked_by[name] = (blocked_by[name] || 0) + 1
	// What working out the whole menu costs, in the time of the server's tick (a tick is world.tick_lag deciseconds), with one memo for the lot
	// as the cook's menu does it: it must come out with the same dishes as working each out alone
	var/started = world.tick_usage
	var/list/shared = list()
	var/shared_ok = 0
	for(var/datum/dish in book)
		if(call(brain, "engine_next_action")(dish, prep, shared))
			shared_ok++
	var/used = world.tick_usage - started
	if(shared_ok != ok)
		fail_reason = "the menu worked out in one go has [shared_ok] dishes and worked out one by one [ok]"
		return BOT_GYM_FAIL
	log_line("CENSUS: planning all [length(book)] dishes takes about [used < 0 ? "more than a tick" : "[round(used * world.tick_lag * 10 / 100)] ms"]")
	// What a line asks the cook for is read by whole words: a pie in a piece of paper, or an egg in a steward, is not an order
	for(var/line in list("can i get a piece of paper please", "i need a steward", "can we get some help with the spies", "please clean up the experiment"))
		if(call("/proc/bot_food_wanted")(line))
			fail_reason = "'[line]' was read as an order for food"
			return BOT_GYM_FAIL
	for(var/line in list("can i get a pizza please", "i'll have the pilgrim's lunch", "could i get some eggs", "give me a burger"))
		if(!call("/proc/bot_food_wanted")(line))
			fail_reason = "'[line]' was not read as an order for food"
			return BOT_GYM_FAIL
	// What reading a spoken line for an order costs (it's done for every line with an order word in it): a hundred of them, in the server's tick
	var/read_started = world.tick_usage
	for(var/i in 1 to 100)
		call("/proc/bot_food_wanted")("can i get something for the crew please, the stew and a pie, or a pizza or two")
	var/read_used = world.tick_usage - read_started
	log_line("CENSUS: reading a hundred spoken lines for an order takes about [read_used < 0 ? "more than a tick" : "[round(read_used * world.tick_lag * 10 / 100, 0.1)] ms"]")
	log_line("CENSUS: [ok] of [length(book)] dishes can be planned from the kitchen's own stock")
	log_line("CENSUS doable: [english_list(doable)]")
	var/list/singles = list()
	for(var/name in blocked_by)
		singles += "[name] x[blocked_by[name]]"
	log_line("CENSUS dishes held up by this one thing only: [english_list(singles)]")
	var/list/lines = list()
	for(var/why in missing_counts)
		lines += "[why] x[missing_counts[why]]"
	log_line("CENSUS first thing missing, by dish: [english_list(lines)]")
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Longer chains out of the same pantry
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/kitchen/stocked
	time_limit = 480 SECONDS

/datum/bot_scenario/kitchen/stocked/setup()
	fridge_stock = list()
	for(var/path in GLOB.bot_kitchen_produce)
		for(var/i in 1 to 3)
			fridge_stock += path
	..()

/datum/bot_scenario/kitchen/stocked/burger
	name = "kitchen engine: a burger from raw stock (flour and water to dough, rolled, sliced, baked to a bun; monkey meat to a steak)"
	desc = "No bun and no steak in the kitchen. Dough is made by pouring flour and water into a glass (from the sink), rolled flat with the rolling pin, cut with the knife, the slices put in the microwave for buns, a slab of monkey meat from the freezer microwaved to a steak, and the burger made at the prep table."
	dish_name = "Burger"

/// The microwave it gave a dish up at a moment ago (kitchen_blocked, cook_dish/on_give_up()): not busy, so not waited for (goals/cook.dm
/// unblock_own_kitchen_machine()).
/datum/bot_scenario/kitchen/stocked/burger/marked_microwave
	name = "kitchen engine: the microwave it gave a dish up at a moment ago isn't busy, and the burger's buns go in it, not waited for"
	desc = "Bot Shift night29 crew 100, Noel Abernathy: boiled eggs given up at the microwave marked it off for two minutes, and the next dish stood 1m 48s 'waiting for the microwave oven', idle beside it. The burger from raw stock, the microwave marked so from the start: the buns or the steak go in it without a wait."
	time_limit = 150 SECONDS

/datum/bot_scenario/kitchen/stocked/burger/marked_microwave/post_spawn()
	..()
	for(var/obj/machinery/microwave/W in first_marker("u"))
		LAZYSET(brain.kitchen_blocked, W, world.time + 2 MINUTES)

/datum/bot_scenario/kitchen/stocked/burger/marked_microwave/check()
	if(bot_transcript_said("waiting for the microwave oven"))
		fail_reason = "stood waiting for the idle microwave it had marked"
		return BOT_GYM_FAIL
	if(bot_transcript_said("loading the microwave oven"))
		return BOT_GYM_PASS
	return bot_lost() ? BOT_GYM_FAIL : BOT_GYM_PENDING

// g88's full gym: the cook made the steak for a meat pie, picked it up out of the microwave, fetched the pepper and the salt, and at the
// table the steak was nowhere, with nothing logged (night 2026-12-06). This one logs where each steak is whenever that changes.
/datum/bot_scenario/kitchen/stocked/meat_pie
	name = "kitchen engine: a meat pie from raw stock (batter rolled to pie dough and baked to a plain pie, monkey meat to a steak, salt and pepper)"
	desc = "No pie and no steak in the kitchen: cake batter mixed in a glass, rolled to pie dough, baked to a plain pie; a slab of monkey meat cooked to a steak; both on the prep table with salt and pepper, and Make. The steak it cooked is the one that goes in."
	dish_name = "Meat pie"

/datum/bot_scenario/kitchen/stocked/meat_pie/check()
	watch_steaks()
	return ..()

/datum/bot_scenario/kitchen
	/// Where each steak in the arena was at the last look (watch_steaks())
	var/list/steak_at = list()

/// Logs where each steak in the arena is whenever that changes: on the floor, in a machine, in the bot's hand or bag, gone.
/datum/bot_scenario/kitchen/proc/watch_steaks()
	var/list/now = list()
	for(var/turf/T in arena_area)
		for(var/obj/item/reagent_containers/food/snacks/meat/steak/S in T.GetAllContents())
			now["[REF(S)]"] = "[S] [S.loc == T ? "on the floor" : "in [S.loc]"] at ([T.x],[T.y])"
	for(var/obj/item/reagent_containers/food/snacks/meat/steak/S in bot.GetAllContents())
		now["[REF(S)]"] = "[S] [(S in bot.held_items) ? "in hand" : "in [S.loc]"] on the bot"
	for(var/key in now)
		if(steak_at[key] != now[key])
			log_line("STEAK: [now[key]]")
	for(var/key in steak_at)
		if(!(key in now))
			log_line("STEAK: [steak_at[key]] - gone")
	steak_at = now

/datum/bot_scenario/kitchen/stocked/vegetable_soup
	name = "kitchen engine: vegetable soup (a bowl from the vendor, water from the sink, four vegetables from the smartfridge)"
	desc = "A bowl bought from the dinnerware vendor, filled at the sink, and four crops out of the smartfridge, laid out on the prep table."
	dish_name = "Vegetable soup"

/datum/bot_scenario/kitchen/stocked/margherita
	name = "kitchen engine: a margherita pizza (dough rolled and baked to pizza bread, cheese from milk and enzyme, tomatoes)"
	desc = "Pizza bread from rolled dough, a wheel of cheese made from milk and enzyme in a glass and cut into wedges, and tomatoes."
	dish_name = "Margherita pizza"

// ---------------------------------------------------------------------------------------------
// The sweep: recipes picked from the game's own list, each tried with its ingredients to hand
// ---------------------------------------------------------------------------------------------

/// How many recipes the sweep tries in all, picked at even steps down the game's list of food crafting recipes, and how many of them
/// each sweep scenario takes (the 10 minutes a gym server runs for).
#define BOT_SWEEP_TOTAL 120
#define BOT_SWEEP_EACH 12

/datum/bot_scenario/kitchen/sweep
	time_limit = 590 SECONDS
	max_goal_attempts = 99999
	// The stock table across the room from the prep table, so everything's a fetch
	layout = list(
		"###############",
		"#u..t.....b...#",
		"#.............#",
		"#q..p..B...s..#",
		"###############")
	var/served_before = 0
	var/choosing = FALSE
	stock_table = FALSE
	condiments = list()
	/// Whether each dish is made from the pantry (the fridge, the cabinet, the vendor, the sink), rather than from its own ingredients laid out
	var/from_pantry = FALSE
	var/dish_time = 90 SECONDS
	/// From the pantry: this part takes every `parts`th of the dishes there's a way to, `per_part` of them
	var/parts = 4
	var/per_part = 5
	/// Which twelve of the hundred and twenty
	var/part = 0
	var/list/dishes
	var/dish_index = 0
	var/dish_started = 0
	var/tried = 0
	var/right = 0
	var/list/outcomes
	var/list/start_items
	var/datum/active_dish
	var/log_mark = 1

/datum/bot_scenario/kitchen/sweep/post_spawn()
	..()
	brain.diligence = -9 //no going on to the next dish by itself (continue_cook_round()): the sweep hands them out
	start_items = bot.GetAllContents()
	if(!text2path("/datum/bot_goal/cook_dish/cook_recipe"))
		return
	call("/proc/bot_cookbook_init")()
	var/list/book = GLOB.vars["bot_cookbook"]
	dishes = list()
	if(!from_pantry)
		for(var/i in 1 to BOT_SWEEP_EACH)
			var/sample = part * BOT_SWEEP_EACH + i - 1
			var/index = 1 + round(sample * length(book) / BOT_SWEEP_TOTAL)
			if(index <= length(book))
				dishes += book[index]
	outcomes = list()

/// Spawns what a dish takes on the stock table: its items, a beaker for each reagent, its tools.
/datum/bot_scenario/kitchen/sweep/proc/stock_up(datum/dish)
	var/turf/T = first_marker("q")
	for(var/path in dish.vars["items"])
		var/n = dish.vars["items"][path]
		if(ispath(path, /obj/item/stack))
			new path(T, n)
			continue
		for(var/i in 1 to n)
			new path(T)
	var/list/fluids = list()
	for(var/reagent in dish.vars["fluids"])
		fluids[reagent] = dish.vars["fluids"][reagent]
	for(var/reagent in dish.vars["catalysts"])
		fluids[reagent] = max(fluids[reagent], dish.vars["catalysts"][reagent])
	for(var/reagent in fluids)
		var/obj/item/reagent_containers/glass/beaker/large/B = new(T)
		B.reagents.add_reagent(reagent, fluids[reagent] + 5)
	for(var/tool in dish.vars["tools"])
		if(ispath(tool))
			new tool(T)

/// What's lying about the arena that the dish left, and what the cook is still carrying of it.
/datum/bot_scenario/kitchen/sweep/proc/clear_up()
	for(var/obj/item/I in bot.GetAllContents())
		if(!(I in start_items))
			qdel(I)
	for(var/obj/item/I in arena_area)
		if(isturf(I.loc) && !(I in start_items))
			qdel(I)

/datum/bot_scenario/kitchen/sweep/proc/why_not()
	for(var/i in length(transcript) to log_mark step -1)
		var/line = transcript[i]
		for(var/clue in list("can't see how", "isn't getting anywhere", "couldn't make", "nowhere to go", "that's more errands", "didn't manage"))
			if(findtext(line, clue))
				var/at = findtext(line, ": ")
				return copytext(line, at ? at + 2 : 1)
	return "ran out of time"

/// What the pantry runs to, every `parts`th dish of it from this part's. Worked out once the arena's up and running, not as the bot spawns.
/datum/bot_scenario/kitchen/sweep/proc/choose_pantry_dishes()
	choosing = TRUE //working out whether a path's walkable yields: the next tick's make_goal() mustn't choose again
	var/list/book = GLOB.vars["bot_cookbook"]
	var/list/doable = list()
	var/list/memo = list()
	for(var/datum/dish in book)
		if(call(brain, "engine_next_action")(dish, first_placed("b"), memo))
			doable += dish
	for(var/i in 0 to (per_part - 1))
		var/index = 1 + part + parts * i
		if(index <= length(doable))
			dishes += doable[index]
	choosing = FALSE

/datum/bot_scenario/kitchen/sweep/make_goal()
	if(choosing)
		return null
	if(from_pantry && !length(dishes) && !dish_index && text2path("/datum/bot_goal/cook_dish/cook_recipe"))
		choose_pantry_dishes()
	if(!length(dishes) || dish_index >= length(dishes))
		return null
	active_dish = dishes[++dish_index]
	clear_up()
	if(from_pantry)
		build_pantry()
	else
		stock_up(active_dish)
	dish_result = active_dish.vars["result"]
	served_before = served()
	dish_started = world.time
	log_mark = length(transcript)
	tried++
	log_line("SWEEP [part * BOT_SWEEP_EACH + dish_index]: [active_dish.vars["name"]]")
	var/path = text2path("/datum/bot_goal/cook_dish/cook_recipe")
	return new path(active_dish)

/datum/bot_scenario/kitchen/sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!length(dishes))
		if(choosing)
			return BOT_GYM_PENDING
		if(!from_pantry || !text2path("/datum/bot_goal/cook_dish/cook_recipe") || dish_index)
			fail_reason = "no recipe engine in this build"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING //the dishes are chosen as the first goal's issued
	if(active_dish)
		var/verdict
		if(served() > served_before)
			verdict = "OK ([round((world.time - dish_started) / 10)] s)"
			right++
		else if(brain.state != BOT_STATE_GOAL && !brain.current_goal && world.time > dish_started + 3 SECONDS)
			verdict = "FAILED: [why_not()]"
		else if(world.time > dish_started + dish_time)
			verdict = "FAILED: [why_not()] (took over [dish_time / 10] s)"
			brain.drop_goals("the sweep moves on")
		if(verdict)
			log_line("SWEEP [part * BOT_SWEEP_EACH + dish_index] [active_dish.vars["name"]]: [verdict]")
			outcomes += "[active_dish.vars["name"]] [verdict]"
			active_dish = null
			if(dish_index >= length(dishes))
				log_line("SWEEP RESULT part [part + 1]: tried [tried], came out right [right]")
				// every one but a few: a measure that fails when the engine breaks, not when one odd recipe does
				if(right * 10 < tried * 5)
					fail_reason = "only [right] of [tried] came out right"
					return BOT_GYM_FAIL
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/kitchen/sweep/on_timeout()
	log_line("SWEEP RESULT part [part + 1] (out of time): tried [tried], came out right [right]")
	fail_reason = "out of time with [right] of [tried] right"
	return BOT_GYM_FAIL

/datum/bot_scenario/kitchen/sweep/p01
	name = "kitchen sweep 01: recipes 1-12 of 120 with their ingredients to hand"
	part = 0

/datum/bot_scenario/kitchen/sweep/p02
	name = "kitchen sweep 02: recipes 13-24 of 120 with their ingredients to hand"
	part = 1

/datum/bot_scenario/kitchen/sweep/p03
	name = "kitchen sweep 03: recipes 25-36 of 120 with their ingredients to hand"
	part = 2

/datum/bot_scenario/kitchen/sweep/p04
	name = "kitchen sweep 04: recipes 37-48 of 120 with their ingredients to hand"
	part = 3

/datum/bot_scenario/kitchen/sweep/p05
	name = "kitchen sweep 05: recipes 49-60 of 120 with their ingredients to hand"
	part = 4

/datum/bot_scenario/kitchen/sweep/p06
	name = "kitchen sweep 06: recipes 61-72 of 120 with their ingredients to hand"
	part = 5

/datum/bot_scenario/kitchen/sweep/p07
	name = "kitchen sweep 07: recipes 73-84 of 120 with their ingredients to hand"
	part = 6

/datum/bot_scenario/kitchen/sweep/p08
	name = "kitchen sweep 08: recipes 85-96 of 120 with their ingredients to hand"
	part = 7

/datum/bot_scenario/kitchen/sweep/p09
	name = "kitchen sweep 09: recipes 97-108 of 120 with their ingredients to hand"
	part = 8

/datum/bot_scenario/kitchen/sweep/p10
	name = "kitchen sweep 10: recipes 109-120 of 120 with their ingredients to hand"
	part = 9

#undef BOT_SWEEP_TOTAL
#undef BOT_SWEEP_EACH

/// The same, but from raw stock: only what the kitchen's pantry has (the fridge, the cabinet, the meat freezer, the dinnerware vendor, the
/// sink, the smartfridge's produce), the dishes it can see a way to, every fourth of them, the pantry put back between each.
/datum/bot_scenario/kitchen/sweep/pantry
	from_pantry = TRUE
	dish_time = 150 SECONDS
	time_limit = 590 SECONDS
	layout = list(
		"###############",
		"#R.p.u.t..b..Y#",
		"#..........q..#",
		"#H.K.M.N.s.B..#",
		"###############")
	stock_table = TRUE
	condiments = list(/obj/item/reagent_containers/food/condiment/saltshaker, /obj/item/reagent_containers/food/condiment/peppermill,
		/obj/item/reagent_containers/food/condiment/enzyme, /obj/item/kitchen/rollingpin, /obj/item/kitchen/knife)

/datum/bot_scenario/kitchen/sweep/pantry/setup()
	fridge_stock = list()
	for(var/path in GLOB.bot_kitchen_produce)
		for(var/i in 1 to 3)
			fridge_stock += path
	..()

/datum/bot_scenario/kitchen/sweep/pantry/p1
	name = "kitchen sweep from the pantry 1: dishes from raw stock, every fourth from the first"
	part = 0

/datum/bot_scenario/kitchen/sweep/pantry/p2
	name = "kitchen sweep from the pantry 2: dishes from raw stock, every fourth from the second"
	part = 1

/datum/bot_scenario/kitchen/sweep/pantry/p3
	name = "kitchen sweep from the pantry 3: dishes from raw stock, every fourth from the third"
	part = 2

/datum/bot_scenario/kitchen/sweep/pantry/p4
	name = "kitchen sweep from the pantry 4: dishes from raw stock, every fourth from the fourth"
	part = 3

// ---------------------------------------------------------------------------------------------
// The cook's own round: orders, and what it puts on the menu
// ---------------------------------------------------------------------------------------------

/// A cook on its own round, as /datum/bot_scenario/duty/cook (scenarios_cook.dm): the duty's asked once a second while the bot's idle.
/datum/bot_scenario/kitchen/duty
	time_limit = 480 SECONDS
	max_goal_attempts = 40
	layout = list(
		"###############",
		"#R.p.u.t..b...#",
		"#..........q..#",
		"#H.K.M.N.s.B.C#",
		"###############")
	var/mob/living/carbon/human/customer
	var/next_note = 0

/datum/bot_scenario/kitchen/duty/setup()
	fridge_stock = list()
	for(var/path in GLOB.bot_kitchen_produce)
		for(var/i in 1 to 3)
			fridge_stock += path
	..()

/datum/bot_scenario/kitchen/duty/make_goal()
	return null

/datum/bot_scenario/kitchen/duty/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/cook)
	if(D && D.try_start(brain))
		goal_attempts++
		log_line("cooking: started on [brain.current_goal ? brain.current_goal.type : "it"] (attempt [goal_attempts]/[max_goal_attempts])")

/// What's out on the tables by what it is, for the dishes that are in the game's cookbook (none, in a build with no engine).
/datum/bot_scenario/kitchen/duty/proc/dishes_out()
	. = list()
	var/list/book = GLOB.vars["bot_cookbook"]
	if(!length(book))
		return
	for(var/char in list("t", "q", "b"))
		for(var/turf/T in markers[char])
			for(var/obj/item/I in T)
				for(var/datum/dish in book)
					if(istype(I, dish.vars["result"]))
						.[I.type] = (.[I.type] || 0) + 1
						break

/datum/bot_scenario/kitchen/duty/order
	name = "kitchen engine: the cook is asked for a burger and makes it, and says whose it is"
	desc = "A customer at the counter asks for a burger. The cook says it's coming, starts on that rather than whatever it would have cooked, and when the burger is on the counter says it's the customer's."
	time_limit = 240 SECONDS

/datum/bot_scenario/kitchen/duty/order/post_spawn()
	..()
	customer = stand_in(first_marker("C"), "Casey Customer")
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/kitchen/duty/order/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(customer))
		return
	log_line("customer: \"Can I get a burger please?\"")
	customer.say("Can I get a burger please?")

/datum/bot_scenario/kitchen/duty/order/issue_goal()
	// Nothing of its own until it's been asked: the order is the first thing it cooks
	if(world.time < start_time + 3 SECONDS)
		return
	..()

/datum/bot_scenario/kitchen/duty/order/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_said_starting("Burger for Casey"))
		return BOT_GYM_PENDING
	for(var/type in dishes_out())
		if(ispath(type, /obj/item/reagent_containers/food/snacks/burger))
			return BOT_GYM_PASS
	fail_reason = "said the burger was on the counter, and it isn't"
	return BOT_GYM_FAIL

/datum/bot_scenario/kitchen/duty/menu
	name = "kitchen engine: left to itself the cook puts a mix of dishes out, not the same one over and over"
	desc = "A kitchen with its pantry and the produce a botanist delivers, and nobody asking for anything. The cook's own round has to put three different dishes from the game's menu out on the counter, and not a third of any one of them."
	time_limit = 540 SECONDS

/datum/bot_scenario/kitchen/duty/menu
	/// Every kind of dish seen out on the counter so far
	var/list/seen = list()
	var/next_eaten = 0

/datum/bot_scenario/kitchen/duty/menu/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/out = dishes_out()
	if(world.time >= next_note)
		next_note = world.time + 30 SECONDS
		var/list/menu = brain.vars["engine_menu"]
		log_line("menu: [length(menu)] dishes it could make, [length(seen)] kinds seen out so far, missing '[brain.vars["engine_missing"]]', [brain.vars["engine_menu_note"]]")
	for(var/type in out)
		seen[type] = TRUE
		if(out[type] > 2)
			fail_reason = "a third [type] on the counter"
			return BOT_GYM_FAIL
	// The crew eats: a dish off the counter every quarter of a minute, so the cook has something to cook for
	if(world.time >= next_eaten)
		next_eaten = world.time + 15 SECONDS
		for(var/char in list("t", "q", "b"))
			for(var/turf/T in markers[char])
				for(var/obj/item/reagent_containers/food/snacks/F in T)
					if(is_type_in_list(F, list(/obj/item/reagent_containers/food/snacks/boiledegg, /obj/item/reagent_containers/food/snacks/meat/steak, /obj/item/reagent_containers/food/snacks/popcorn, /obj/item/reagent_containers/food/snacks/tatortot, /obj/item/reagent_containers/food/snacks/carrotfries, /obj/item/reagent_containers/food/snacks/deepfryholder)) || out[F.type])
						qdel(F)
						return BOT_GYM_PENDING
	return length(seen) >= 3 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/kitchen/duty/restock
	name = "kitchen engine: out of flour, milk, eggs and meat with nothing on the menu, the cook calls Cargo for a food crate"
	desc = "A kitchen with its furniture and none of the stock. There's nothing the cook can make, so it asks Cargo for food over the radio, the way a player in its place would; Cargo's own order handling does the rest."
	time_limit = 90 SECONDS
	layout = list(
		"###############",
		"#..p.u.t..b...#",
		"#.............#",
		"#.....N.s.B...#",
		"###############")

/datum/bot_scenario/kitchen/duty/restock/post_spawn()
	..()
	GLOB.vars["bot_food_crate_asked"] = -1000000 //one ask does for the whole station, and the arenas on a server share it

/datum/bot_scenario/kitchen/duty/restock/issue_goal()
	GLOB.vars["bot_food_crate_asked"] = -1000000 //another arena's cook on this server may have asked a moment ago
	..()

/datum/bot_scenario/kitchen/duty/restock/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "can we get some food"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/kitchen/duty/order_botany
	name = "kitchen engine: asked for a dish it needs a crop for that the smartfridge hasn't got, the cook says so and asks Botany"
	desc = "A customer asks for tomato soup. There are no tomatoes in the smartfridge. The cook tells the customer it can't, and asks Botany for tomatoes over the radio, and notes the crop in the kitchen's wants."
	time_limit = 90 SECONDS

/datum/bot_scenario/kitchen/duty/order_botany/setup()
	..()
	for(var/obj/machinery/smartfridge/F in placed["R"])
		for(var/obj/item/reagent_containers/food/snacks/grown/tomato/T in F)
			qdel(T)

/datum/bot_scenario/kitchen/duty/order_botany/post_spawn()
	..()
	customer = stand_in(first_marker("C"), "Casey Customer")
	var/list/wants = GLOB.vars["bot_kitchen_wants"]
	wants?.Cut()
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/kitchen/duty/order_botany/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(customer))
		return
	log_line("customer: \"Can I get some tomato soup please?\"")
	customer.say("Can I get some tomato soup please?")

/datum/bot_scenario/kitchen/duty/order_botany/issue_goal()
	return //nothing of its own

/datum/bot_scenario/kitchen/duty/order_botany/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "Botany, is there any tomato going"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The station's own kitchen
// ---------------------------------------------------------------------------------------------

/// A cook put down in the map's real kitchen at the start of a round, with what the round put there: the locked fridge and freezer, the
/// cabinet, the vendor, the sink, the tables, the produce smartfridge (empty). MAP=hippiestation (or metastation) tools/bot_gym/run_bot_gym.sh
/// "the station's own kitchen" 1
/datum/bot_scenario/kitchen/duty/station
	name = "kitchen engine: in the station's own kitchen a cook left to itself makes the game's dishes from what the map stocked"
	desc = "The real kitchen of the map, as the round starts it (MAP=hippiestation or metastation): its closets, cabinet, vendor, sink, tables and machines. The cook has to find a way to three different dishes of the game's menu from the staples and put them out on a table in the kitchen."
	station_wide = TRUE
	time_limit = 420 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/area/kitchen
	var/turf/start_turf
	var/pantry_noted = FALSE
	var/list/seen = list()
	var/next_eaten = 0

/datum/bot_scenario/kitchen/duty/station/setup()
	kitchen = locate(/area/crew_quarters/kitchen)
	if(!kitchen)
		log_line("this map has no kitchen")
		return
	// What the map left out on the tables is cleared away: the counter would count as stocked, and the cook has to be the one to put dishes out
	for(var/obj/item/reagent_containers/food/snacks/F in kitchen)
		if(isturf(F.loc) && (locate(/obj/structure/table) in F.loc))
			qdel(F)
	var/floors = 0
	var/tables = 0
	for(var/turf/open/T in kitchen)
		floors++
	for(var/obj/structure/table/T in kitchen)
		tables++
	log_line("the map's kitchen has [floors] open tiles and [tables] tables")
	var/list/furniture = list()
	for(var/obj/O in kitchen)
		if(O.density && !istype(O, /obj/structure/closet) && !istype(O, /obj/structure/window) && !istype(O, /obj/structure/grille))
			furniture["[initial(O.name)]"] = (furniture["[initial(O.name)]"] || 0) + 1
	var/list/names = list()
	for(var/name in furniture)
		names += "[name] x[furniture[name]]"
	log_line("in it: [english_list(names)]")
	// A floor tile in the kitchen with a table next to it and nothing on it
	for(var/turf/open/floor/T in kitchen)
		if(!T.density && !is_blocked_turf(T) && locate(/obj/structure/table) in range(1, T))
			start_turf = T
			break

/datum/bot_scenario/kitchen/duty/station/post_spawn()
	give_job_id(list(ACCESS_KITCHEN))
	if(start_turf)
		bot.forceMove(start_turf)
		log_line("the cook starts in [kitchen] at [bot_coord(start_turf)]")
		// On the real map the kitchen is the kitchen's area wherever the cook stands, not the arena it was made in (a cook in a doorway
		// is in the hall's area, and a gym cook takes that for its kitchen)
		brain.gym_run = null

/datum/bot_scenario/kitchen/duty/station/dishes_out()
	. = list()
	var/list/book = GLOB.vars["bot_cookbook"]
	if(!kitchen || !length(book))
		return
	for(var/obj/item/reagent_containers/food/snacks/F in kitchen)
		if(!isturf(F.loc) || !(locate(/obj/structure/table) in F.loc))
			continue
		for(var/datum/dish in book)
			if(istype(F, dish.vars["result"]))
				.[F.type] = (.[F.type] || 0) + 1
				break

/datum/bot_scenario/kitchen/duty/station/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!start_turf)
		log_line("not applicable: this map has no kitchen to cook in (MAP=hippiestation, metastation or boxstation)")
		return BOT_GYM_PASS
	if(world.time >= next_note)
		next_note = world.time + 30 SECONDS
		log_line("out on the tables: [english_list(dishes_out())]; [brain.vars["engine_menu_note"]]; the cook counts [call(brain, "dishes_on_counter")()] on its counter")
		var/list/machines = list()
		for(var/obj/machinery/microwave/W in kitchen)
			machines += "[W] (dirty [W.dirty], broken [W.broken], stat [W.stat], operating [W.operating], parts [length(W.component_parts)], efficiency [W.efficiency])"
		log_line("microwaves: [english_list(machines)]")
		if(!pantry_noted)
			pantry_noted = TRUE
			for(var/obj/structure/closet/C in kitchen)
				log_line("closet: [C] ([C.type]) at [bot_coord(get_turf(C))], usable [call(brain, "kitchen_usable")(C) ? "yes" : "no"], locked [C.locked], holds [length(C.contents)]")
			for(var/obj/structure/sink/K in kitchen)
				log_line("sink: [K], usable [call(brain, "kitchen_usable")(K) ? "yes" : "no"]")
			for(var/obj/machinery/vending/dinnerware/V in kitchen)
				log_line("vendor: [V], usable [call(brain, "kitchen_usable")(V) ? "yes" : "no"]")
			var/list/memo = list()
			log_line("flour in stock: [call(brain, "engine_stock_fluid")(/datum/reagent/consumable/flour, memo)], milk: [call(brain, "engine_stock_fluid")(/datum/reagent/consumable/milk, memo)], eggs: [call(brain, "engine_stock_count")(/obj/item/reagent_containers/food/snacks/egg, null, memo)], meat: [call(brain, "engine_stock_count")(/obj/item/reagent_containers/food/snacks/meat/slab, null, memo)]")
	var/list/out = dishes_out()
	for(var/type in out)
		seen[type] = TRUE
	// The crew eats: a plate off the kitchen's tables every quarter of a minute
	if(world.time >= next_eaten)
		next_eaten = world.time + 15 SECONDS
		for(var/obj/item/reagent_containers/food/snacks/F in kitchen)
			if(isturf(F.loc) && (locate(/obj/structure/table) in F.loc) && !is_type_in_list(F, list(/obj/item/reagent_containers/food/snacks/dough, /obj/item/reagent_containers/food/snacks/flatdough, /obj/item/reagent_containers/food/snacks/doughslice)))
				qdel(F)
				break
	return length(seen) >= 3 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/kitchen/duty/order_kind
	name = "kitchen engine: asked for a kind of dish (a pizza), the cook makes one it can and says whose it is"
	desc = "A customer asks for 'a pizza' without naming one. The cook picks a pizza from the ones it can make from the pantry, makes it, and says it's the customer's."
	time_limit = 360 SECONDS

/datum/bot_scenario/kitchen/duty/order_kind/post_spawn()
	..()
	customer = stand_in(first_marker("C"), "Casey Customer")
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/kitchen/duty/order_kind/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(customer))
		return
	log_line("customer: \"Can I get a pizza please?\"")
	customer.say("Can I get a pizza please?")

/datum/bot_scenario/kitchen/duty/order_kind/issue_goal()
	if(world.time < start_time + 3 SECONDS)
		return
	..()

/datum/bot_scenario/kitchen/duty/order_kind/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/said_so = FALSE
	for(var/line in transcript)
		if(findtext(line, "said \"") && findtext(line, " for Casey, on the counter"))
			said_so = TRUE
	if(!said_so)
		return BOT_GYM_PENDING
	for(var/type in dishes_out())
		if(ispath(type, /obj/item/reagent_containers/food/snacks/pizza))
			return BOT_GYM_PASS
	fail_reason = "said it was on the counter, and no pizza is"
	return BOT_GYM_FAIL

/datum/bot_scenario/kitchen/leftover_in_bag
	name = "kitchen engine: what an earlier dish left in its bag goes down on the prep table with this dish's"
	desc = "A sack of flour and a knife in the cook's bag from a dish that was dropped half way, and a fried egg to make. When the egg's on the counter the cook's bag is clear of kitchen stock, and it's all out on the prep table where the next dish will find it."
	dish_name = "Fried egg"
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/food/condiment/flour, /obj/item/kitchen/knife)

/datum/bot_scenario/kitchen/leftover_in_bag/post_spawn()
	..()
	brain.diligence = -9 //one dish, not the round

/datum/bot_scenario/kitchen/leftover_in_bag/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(served() < 1)
		return BOT_GYM_PENDING
	if(!brain.current_goal)
		for(var/obj/item/I in bot.GetAllContents())
			if(istype(I, /obj/item/reagent_containers/food/condiment) || istype(I, /obj/item/kitchen))
				fail_reason = "still carrying [I]"
				return BOT_GYM_FAIL
		var/obj/structure/table/prep = first_placed("b")
		if(!(locate(/obj/item/reagent_containers/food/condiment/flour) in prep.loc))
			fail_reason = "the flour isn't on the prep table"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Every dish the pantry runs to, not a sample: twelve parts of every twelfth. A measure, not a test: only when it's named (kitchen sweep of
/// the whole pantry), and it takes a few minutes of a server for each part.
/datum/bot_scenario/kitchen/sweep/pantry/whole
	ladder_only = TRUE
	parts = 12
	per_part = 9

/datum/bot_scenario/kitchen/sweep/pantry/whole/w01
	name = "kitchen sweep of the whole pantry 01: every twelfth dish it can make from raw stock"
	part = 0

/datum/bot_scenario/kitchen/sweep/pantry/whole/w02
	name = "kitchen sweep of the whole pantry 02: every twelfth dish it can make from raw stock"
	part = 1

/datum/bot_scenario/kitchen/sweep/pantry/whole/w03
	name = "kitchen sweep of the whole pantry 03: every twelfth dish it can make from raw stock"
	part = 2

/datum/bot_scenario/kitchen/sweep/pantry/whole/w04
	name = "kitchen sweep of the whole pantry 04: every twelfth dish it can make from raw stock"
	part = 3

/datum/bot_scenario/kitchen/sweep/pantry/whole/w05
	name = "kitchen sweep of the whole pantry 05: every twelfth dish it can make from raw stock"
	part = 4

/datum/bot_scenario/kitchen/sweep/pantry/whole/w06
	name = "kitchen sweep of the whole pantry 06: every twelfth dish it can make from raw stock"
	part = 5

/datum/bot_scenario/kitchen/sweep/pantry/whole/w07
	name = "kitchen sweep of the whole pantry 07: every twelfth dish it can make from raw stock"
	part = 6

/datum/bot_scenario/kitchen/sweep/pantry/whole/w08
	name = "kitchen sweep of the whole pantry 08: every twelfth dish it can make from raw stock"
	part = 7

/datum/bot_scenario/kitchen/sweep/pantry/whole/w09
	name = "kitchen sweep of the whole pantry 09: every twelfth dish it can make from raw stock"
	part = 8

/datum/bot_scenario/kitchen/sweep/pantry/whole/w10
	name = "kitchen sweep of the whole pantry 10: every twelfth dish it can make from raw stock"
	part = 9

/datum/bot_scenario/kitchen/sweep/pantry/whole/w11
	name = "kitchen sweep of the whole pantry 11: every twelfth dish it can make from raw stock"
	part = 10

/datum/bot_scenario/kitchen/sweep/pantry/whole/w12
	name = "kitchen sweep of the whole pantry 12: every twelfth dish it can make from raw stock"
	part = 11

/datum/bot_scenario/kitchen/duty/hungry_crew
	name = "kitchen engine: a hungry crewman at the counter with nothing out asks the cook, who makes it and says whose it is"
	desc = "Nothing on the counter and the cook in sight. The hungry one asks for something to eat out loud, rather than walking off to a snack machine, and the cook's order handling does the rest: it makes a dish from the menu and says it's for the one who asked."
	time_limit = 360 SECONDS
	var/mob/living/carbon/human/hungry

/datum/bot_scenario/kitchen/duty/hungry_crew/post_spawn()
	..()
	hungry = second_bot(first_marker("C"), "Pat Hungry")
	hungry.nutrition = 120
	addtimer(CALLBACK(src, PROC_REF(get_hungry)), 3 SECONDS)

/datum/bot_scenario/kitchen/duty/hungry_crew/proc/get_hungry()
	if(result != BOT_GYM_PENDING || QDELETED(hungry))
		return
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/eat_when_hungry)
	log_line("Pat Hungry goes to get something to eat ([D && D.try_start(hungry.bot_brain) ? "off to the vending machine" : "asks the cook instead"])")

/datum/bot_scenario/kitchen/duty/hungry_crew/issue_goal()
	if(world.time < start_time + 4 SECONDS)
		return
	..()

/datum/bot_scenario/kitchen/duty/hungry_crew/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "said \"") && findtext(line, " for Pat, on the counter"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/kitchen/duty/two_cooks
	name = "kitchen engine: two cooks in the one kitchen both make dishes and neither is left standing"
	desc = "Two cooks on their own rounds with the one pantry, one prep table (or two), one microwave and the one fridge. Each of them makes at least one dish, three different dishes come out, and no dish is given up because the other cook has the machine."
	time_limit = 360 SECONDS
	var/mob/living/carbon/human/second
	var/next_second = 0
	var/list/seen = list()
	var/next_eaten = 0

/datum/bot_scenario/kitchen/duty/two_cooks/post_spawn()
	..()
	second = second_bot(first_marker("C"), "Sam Second")
	second.mind.assigned_role = "Cook"
	var/obj/item/card/id/C = new(second)
	C.registered_name = second.real_name
	C.assignment = "Cook"
	C.access = list(ACCESS_KITCHEN)
	C.registered_account = new /datum/bank_account(second.real_name, SSjob.GetJob("Cook"))
	second.equip_to_slot_or_del(C, ITEM_SLOT_ID)
	second.bot_brain.diligence = 1


/// How many dishes of the game's menu a cook has made, or 0 in a build with no engine.
/datum/bot_scenario/kitchen/duty/two_cooks/proc/made_by(datum/bot_brain/B)
	var/list/made = B.vars["engine_made"]
	. = 0
	for(var/dish in made)
		. += made[dish]

/datum/bot_scenario/kitchen/duty/two_cooks/check()
	if(bot_lost() || QDELETED(second))
		return BOT_GYM_FAIL
	if(world.time >= next_second)
		next_second = world.time + 30 SECONDS
		var/datum/bot_brain/other = second.bot_brain
		log_line("second cook: [other.current_goal ? "on [other.current_goal.doing]" : "idle"], made [made_by(other)], holds [english_list(second.get_contents())], missing '[other.vars["engine_missing"]]'")
	// A dish given up because the other cook had the microwave is the fault this is for: it waits its turn
	for(var/line in transcript)
		if(findtext(line, "no microwave oven to be had") || findtext(line, "no food processor to be had"))
			fail_reason = "gave a dish up because the other cook had the machine"
			return BOT_GYM_FAIL
	// The second cook's own round, asked once a second while it's idle, as the first's is (issue_goal())
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/cook)
	if(D && second.bot_brain.state == BOT_STATE_WANDER && !second.bot_brain.current_goal)
		D.try_start(second.bot_brain)
	var/list/out = dishes_out()
	for(var/type in out)
		seen[type] = TRUE
	if(world.time >= next_eaten)
		next_eaten = world.time + 12 SECONDS
		for(var/char in list("t", "q", "b"))
			for(var/turf/T in markers[char])
				for(var/obj/item/reagent_containers/food/snacks/F in T)
					if(is_type_in_list(F, list(/obj/item/reagent_containers/food/snacks/boiledegg, /obj/item/reagent_containers/food/snacks/meat/steak, /obj/item/reagent_containers/food/snacks/popcorn, /obj/item/reagent_containers/food/snacks/tatortot, /obj/item/reagent_containers/food/snacks/carrotfries, /obj/item/reagent_containers/food/snacks/deepfryholder)) || out[F.type])
						qdel(F)
						return BOT_GYM_PENDING
	if(length(seen) >= 3 && made_by(brain) >= 1 && made_by(second.bot_brain) >= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/kitchen/stocked/glass_again
	name = "kitchen engine: out of clean glasses at the vendor, it mixes the next dough in the glass it used for the last"
	desc = "The dinnerware vendor has no glasses left, and the one on the prep table has the dregs of the last dough in it (a little flour and water). A glass with only what the next mix wants in it is as good as a clean one: the burger's dough is mixed in it."
	dish_name = "Burger"
	time_limit = 240 SECONDS

/datum/bot_scenario/kitchen/stocked/glass_again/setup()
	..()
	for(var/obj/machinery/vending/V in placed["N"])
		for(var/datum/data/vending_product/R in V.product_records)
			if(ispath(R.product_path, /obj/item/reagent_containers/food/drinks/drinkingglass))
				R.amount = 0
	var/obj/item/reagent_containers/food/drinks/drinkingglass/G = new(first_marker("b"))
	G.reagents.add_reagent(/datum/reagent/consumable/flour, 5)

/datum/bot_scenario/kitchen/duty/food_crate
	name = "kitchen engine: a food crate in Cargo's bay is brought into the kitchen and what's in it gets cooked with"
	desc = "The kitchen has no flour, no milk, no eggs and no meat, and a crate of food from Cargo is sat at the far end. The cook goes for the crate, pulls it into the kitchen beside the prep table, and then makes something from what's in it."
	time_limit = 240 SECONDS
	layout = list(
		"#####################",
		"#Z...........p.u.t.b#",
		"#...................#",
		"#............N.s.B..#",
		"#####################")
	var/obj/structure/closet/crate/crate
	var/next_eaten = 0

/datum/bot_scenario/kitchen/duty/food_crate/setup()
	..()
	var/turf/far = first_marker("Z")
	crate = new /obj/structure/closet/crate(far)
	crate.name = "food crate"
	var/datum/supply_pack/pack = text2path("/datum/supply_pack/organic/food")
	if(pack)
		pack = new pack
		for(var/path in pack.contains)
			new path(crate)

/datum/bot_scenario/kitchen/duty/food_crate/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/cook_food_crate"))
	if(D && D.try_start(brain))
		goal_attempts++
		return
	..() //once the crate's in, the cook's own round

/datum/bot_scenario/kitchen/duty/food_crate/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/table/prep = first_placed("b")
	if(QDELETED(crate) || !prep)
		return BOT_GYM_FAIL
	var/in_the_kitchen = get_dist(crate, prep) <= 3 && !bot.pulling
	if(!in_the_kitchen)
		return BOT_GYM_PENDING
	var/list/out = dishes_out()
	if(length(out) >= 1)
		return BOT_GYM_PASS
	// The crew eats the plain dishes put out (a boiled egg, a steak), one every twelve seconds, as in the two-cooks test: nobody eats in the
	// arena, and six boiled eggs on the counter (BOT_COOK_COUNTER_TARGET) stopped the cook for the rest of the test before it had made
	// anything from the game's cookbook (2 of the night's full gyms, night 2026-12-06)
	if(world.time >= next_eaten)
		next_eaten = world.time + 12 SECONDS
		for(var/char in list("t", "q", "b"))
			for(var/turf/T in markers[char])
				for(var/obj/item/reagent_containers/food/snacks/F in T)
					if(is_type_in_list(F, list(/obj/item/reagent_containers/food/snacks/boiledegg, /obj/item/reagent_containers/food/snacks/meat/steak, /obj/item/reagent_containers/food/snacks/popcorn, /obj/item/reagent_containers/food/snacks/tatortot, /obj/item/reagent_containers/food/snacks/carrotfries, /obj/item/reagent_containers/food/snacks/deepfryholder)))
						qdel(F)
						return BOT_GYM_PENDING
	return BOT_GYM_PENDING

// The one above failed in 2 of the night's full gyms, and in 4 of its 6 latest runs the first dish planned from the crate was given up the
// moment the crate was opened ("can't see how to make Meat donut: no meat to be had"): the kitchen's look was from before (night 2026-12-06)
/datum/bot_scenario/kitchen/duty/food_crate/first_dish
	name = "kitchen engine: the first dish planned from a food crate isn't given up the moment the crate's opened"
	desc = "As the one above: the cook plans a dish from what's in the crate, opens it, and makes a dish, rather than finding what it's after not there the moment the crate's open and giving the dish up."

/datum/bot_scenario/kitchen/duty/food_crate/first_dish/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	watch_steaks() //a meat pie's steak went missing between the microwave and the table, once in g88's full gym, nothing logged
	if(LAZYLEN(brain.engine_made))
		return BOT_GYM_PASS
	if(LAZYLEN(brain.engine_resting))
		var/list/names = list()
		for(var/datum/bot_dish/dish as anything in brain.engine_resting)
			names += dish.name
		fail_reason = "gave up [english_list(names)] before it had made a dish"
		return BOT_GYM_FAIL
	return ..()

// The first-dish test (above) failed 1 of 6 on Sausage with the crate fix in: one slab of meat counted for the meatball and the cutlets
// both (night 2026-12-06). The planner asked straight out, with nothing cooked.
/datum/bot_scenario/kitchen/plan_one_slab
	name = "kitchen engine: one slab of meat isn't planned as both a sausage's meatball and its cutlets"
	desc = "A kitchen with a food processor, a knife and one slab of meat on the prep table, and nothing in the freezers. A sausage wants a meatball and two cutlets, a slab for each: asked, the planner has no way to one. With a second slab put down, it has."
	time_limit = 10 SECONDS
	layout = list(
		"###########",
		"#p.u.t.b..#",
		"#.........#",
		"#....N.s.B#",
		"###########")
	var/stage = 0

/datum/bot_scenario/kitchen/plan_one_slab/setup()
	..()
	var/turf/T = first_marker("b")
	new /obj/item/reagent_containers/food/snacks/meat/slab/monkey(T)
	new /obj/item/kitchen/knife(T)

/datum/bot_scenario/kitchen/plan_one_slab/make_goal()
	return null

/datum/bot_scenario/kitchen/plan_one_slab/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/sausage = the_dish("Sausage")
	var/obj/structure/table/prep = first_placed("b")
	if(!sausage || !prep)
		fail_reason = "SETUP: no Sausage in the cookbook, or no prep table"
		return BOT_GYM_FAIL
	brain.kitchen_census_time = -1
	var/datum/action = call(brain, "engine_next_action")(sausage, prep)
	if(stage == 0)
		if(action)
			fail_reason = "planned a sausage from one slab of meat: [action.vars["desc"]]"
			return BOT_GYM_FAIL
		log_line("one slab: no way to a sausage (no [brain.vars["engine_missing"]])")
		new /obj/item/reagent_containers/food/snacks/meat/slab/monkey(get_turf(prep))
		stage = 1
		return BOT_GYM_PENDING
	if(!action)
		fail_reason = "two slabs of meat, and still no way to a sausage (no [brain.vars["engine_missing"]])"
		return BOT_GYM_FAIL
	log_line("two slabs: [action.vars["desc"]]")
	return BOT_GYM_PASS

/datum/bot_scenario/kitchen/duty/food_crate_locked
	name = "kitchen engine: the food crate is behind a door its ID doesn't open, so the cook asks Cargo to bring it up and doesn't walk there"
	desc = "A food crate in a bay whose door wants Cargo access. The cook doesn't set off for it and walk up to the door: it asks Cargo for the crate to be brought to the kitchen, which Cargo's own deliveries (bot_collabs.dm) do."
	time_limit = 60 SECONDS
	layout = list(
		"###################",
		"#Z..#.p.u.t.b.....#",
		"#...D.............#",
		"#...#N.s.B........#",
		"###################")
	var/obj/structure/closet/crate/crate

/datum/bot_scenario/kitchen/duty/food_crate_locked/setup()
	..()
	// Its own pack's ten-minute ask gap only. The arenas on a server share Cargo's lists, and emptying them in setup wiped the orders other
	// arenas had just set up (the MULE test's crate for Science: "couldn't find a target", 9 of 17 full gyms, night 2026-12-05).
	var/list/asked = GLOB.vars["bot_cargo_asked"]
	if(asked)
		asked -= /datum/supply_pack/organic/food
	var/obj/machinery/door/airlock/A = new(first_marker("D")) //the pantry's build wiped the one the arena made
	A.req_access = list(ACCESS_CARGO)
	crate = new /obj/structure/closet/crate(first_marker("Z"))
	crate.name = "food crate"

/datum/bot_scenario/kitchen/duty/food_crate_locked/issue_goal()
	if(!bot_transcript_said("asked Cargo for the food crate")) //another arena's cook may have asked since: one ask does for the whole server for ten minutes
		var/list/asked = GLOB.vars["bot_cargo_asked"]
		if(asked)
			asked -= /datum/supply_pack/organic/food
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/cook_food_crate"))
	if(D)
		D.try_start(brain)

/datum/bot_scenario/kitchen/duty/food_crate_locked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/airlock/A = locate(/obj/machinery/door/airlock) in first_marker("D")
	if(A && get_dist(bot, A) <= 1)
		fail_reason = "walked up to the bay's door for it"
		return BOT_GYM_FAIL
	// Its own cook's ask (ask_cargo_for() puts the crate down to go to the kitchen as it says so). Any kitchen order on the server's list
	// passed it, another arena's too: 0.2 s in, before its cook had done a thing (g47 full gym, night 2026-12-05).
	if(bot_transcript_said("asked Cargo for the food crate"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/kitchen/stocked/butter
	name = "kitchen engine: buttered toast, with the butter made in the grinder (the milk carton in as its beaker, the mix button, the butter off its tile)"
	desc = "No butter in the kitchen, and an All-In-One Grinder at the end of the counter. The cook bakes bread, takes milk out of the fridge, puts the carton into the grinder, presses mix, takes the butter and makes buttered toast."
	dish_name = "Buttered Toast"
	time_limit = 300 SECONDS

/// Cargo's asked the Cook for a dish for a bounty (goals/job_extras.dm bounty_work, "... for a Cargo bounty ... Drop it by the Cargo desk"): the cook
/// makes it and takes it round to Cargo's desk (here the Y tile), and doesn't put it out on the counter for the crew.
/datum/bot_scenario/kitchen/duty/order/bounty
	name = "kitchen engine: Cargo asks the cook for a burger for a bounty, and the cook takes it round to Cargo's desk, not out on the counter"
	desc = "A bounty for a burger on the board, asked of the Kitchen. A Cargo technician at the counter asks for one for the bounty. The cook makes it and carries it to Cargo's desk. Before 2026-11-28 it went out on the kitchen counter ('Burger for Casey, on the counter.'), where the crew help themselves."
	layout = list(
		"###############",
		"#R.p.u.t..b...#",
		"#..........q.Y#",
		"#H.K.M.N.s.B.C#",
		"###############")
	var/list/old_bounties

/// The board and the plan are the station's: the bounty scenarios (gym/scenarios_bm2_jobs.dm) take turns with them, and this takes its turn too.
/datum/bot_scenario/kitchen/duty/order/bounty/setup()
	while(GLOB.bm2_jobs_board_busy)
		sleep(1 SECONDS)
	GLOB.bm2_jobs_board_busy = TRUE
	return ..()

/datum/bot_scenario/kitchen/duty/order/bounty/post_spawn()
	..()
	customer.mind_initialize()
	customer.mind.assigned_role = "Cargo Technician" //it's Cargo asking
	var/datum/bounty/item/B = new
	B.name = "Burger"
	B.wanted_types = typecacheof(list(/obj/item/reagent_containers/food/snacks/burger))
	B.required_count = 1
	B.reward = 4000
	old_bounties = GLOB.bounties_list
	GLOB.bounties_list = list(B)
	var/datum/bot_bounty_plan/plan = new(B, list(/obj/item/reagent_containers/food/snacks/burger))
	plan.ask_jobs = list("Cook")
	plan.ask_label = "Kitchen"
	plan.asked_at = world.time
	GLOB.bot_bounty_plan = plan

/datum/bot_scenario/kitchen/duty/order/bounty/ask()
	if(result != BOT_GYM_PENDING || QDELETED(customer))
		return
	var/line = "Cook, can we get some burger for a Cargo bounty, please? It pays 4000 credits. Drop it by the Cargo desk."
	log_line("customer: \"[line]\"")
	customer.say(line)

/datum/bot_scenario/kitchen/duty/order/bounty/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_said_starting("Burger for Casey"))
		fail_reason = "put the bounty's burger out on the counter"
		return BOT_GYM_FAIL
	var/turf/desk = first_marker("Y")
	for(var/obj/item/reagent_containers/food/snacks/burger/F in range(1, desk))
		if(isturf(F.loc))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/kitchen/duty/order/bounty/release_run()
	if(old_bounties)
		GLOB.bounties_list = old_bounties
	GLOB.bot_bounty_plan = null
	GLOB.bm2_jobs_board_busy = FALSE
	return ..()

/// The fried egg with the cook's backpack full (a mid-shift cook's): two hands for salt, pepper and the egg box, and no room on it for a third.
/// Each fetch set the last thing down "for a moment" by the fridge, out of the dish's reach, and fetched it again, till the dish was given up
/// for errands ("that's more errands than it's worth", batch bm3_pairD: 33 times). The bag's cleared out first now (cook_drive, clear_bag_goal()).
/datum/bot_scenario/kitchen/fried_egg/full_bag
	name = "kitchen engine: a fried egg with its backpack full of junk - the bag's cleared out on a table first, and the egg's made"
	desc = "As the fried egg, with the cook's backpack full of empty grenade casings and its pockets taken. With no room on it for a third thing, it clears its bag out onto a table (two casings stay), then fetches the rest and makes the egg."

/datum/bot_scenario/kitchen/fried_egg/full_bag/post_spawn()
	..()
	for(var/i in 1 to 21) //no room in it
		new /obj/item/grenade/chem_grenade(bot.back)
	if(bot.l_store == null)
		bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	if(bot.r_store == null)
		bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)

/// Bot Shift watch3 run12, a give-up loop: a cook with no room on it for a third thing made nothing with dough or cake batter in it for half an
/// hour. Flour and water (or soy milk, flour and sugar) are mixed in a glass: three containers, two hands. Each fetch set one of the others
/// down "for a moment" at the shelf, the plan fetched that one next, and round it went, 14 dishes given up for errands ("setting the flour
/// sack down for a moment" 103 times). A mix is made at the prep table, so what's in the cook's hands for it goes down there first.
/datum/bot_scenario/kitchen/stocked/burger_no_room
	name = "kitchen engine: a burger with no bag and full pockets - the flour and the water go down on the prep table, and the bun's dough is mixed"
	desc = "As the burger from raw stock, with no backpack and the cook's pockets full, so it can carry two things. The bun is a slice of rolled dough baked in the microwave, and the dough is flour and water poured into a glass: it lays what it has for the mix on the prep table before fetching the third, and the burger's made."
	dish_name = "Burger"
	time_limit = 300 SECONDS

/datum/bot_scenario/kitchen/stocked/burger_no_room/post_spawn()
	..()
	if(bot.back)
		qdel(bot.back)
	if(bot.l_store == null)
		bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	if(bot.r_store == null)
		bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)

/datum/bot_scenario/kitchen/stocked/burger_no_room/check()
	var/set_down = 0
	for(var/line in transcript)
		if(findtext(line, "more errands than it's worth"))
			fail_reason = "gave the burger up for errands"
			return BOT_GYM_FAIL
		if(findtext(line, "down for a moment"))
			set_down++
	if(set_down > 12)
		fail_reason = "set things down for a moment [set_down] times"
		return BOT_GYM_FAIL
	return ..()

/// The ask to bring the crate up isn't an order for another (goals/recipe_engine.dm cook_food_crate)
/datum/bot_scenario/kitchen/duty/food_crate_locked/not_bought
	name = "kitchen engine: the cook's ask to bring up the food crate in the bay isn't an order for another one"
	desc = "Bot Shift night24b crew 80: the cook asked Cargo to bring up the food crate in the bay, the ask went on Cargo's list to order as well, and a technician bought a second food crate for 1000 credits; the silver Science asked for came up 41 credits short. The ask is for the crate to go round: Cargo's list to order from has nothing on it from the cook."
	time_limit = 30 SECONDS

/// One at a time, each with the gap cleared: one ask for a pack does for the whole station for ten minutes, and the arenas on a server share it.
/datum/bot_scenario/kitchen/duty/food_crate_locked/not_bought/issue_goal()
	if(world.time < start_time + (run_index - 1) * 2 SECONDS)
		return
	if(!bot_transcript_said("asked Cargo for the food crate"))
		var/list/asked = GLOB.vars["bot_cargo_asked"]
		if(asked)
			asked -= /datum/supply_pack/organic/food
	..()

/datum/bot_scenario/kitchen/duty/food_crate_locked/not_bought/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/datum/bot_request/R as anything in GLOB.bot_cargo_requests)
		if(R.detail == /datum/supply_pack/organic/food && R.caller_ref?.resolve() == bot)
			fail_reason = "the ask to bring the crate up went on Cargo's list to order another"
			return BOT_GYM_FAIL
	return bot_transcript_said("asked Cargo for the food crate") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift n1213a run6, Remy Thackeray: the cook laid out what was left at the prep table after making borsch. It took a thing out of its bag
/// with both hands full, set the borsch down by the table to free a hand, and got to the counter with nothing to serve. Six give-ups in 12 minutes.
/datum/bot_scenario/kitchen/leftovers_keep_the_dish
	name = "kitchen engine: laying out leftovers at the prep table doesn't set the dish down for a hand"
	desc = "The cook's made a fried egg and stands at the prep table with the egg in one hand and a toolbox in the other, its bag and pockets full and a knife in the bag. Laying out what's left, it keeps the egg in hand."
	time_limit = 15 SECONDS
	kit_hands = list(/obj/item/reagent_containers/food/snacks/friedegg, /obj/item/storage/toolbox/mechanical)
	var/obj/item/dish
	var/obj/item/kitchen/knife/knife
	var/datum/bot_goal/cook_dish/cook_recipe/goal
	var/datum/bot_step/paced/lay_leftovers_down/laying
	var/clicks = 0

/datum/bot_scenario/kitchen/leftovers_keep_the_dish/post_spawn()
	..()
	var/obj/structure/table/prep = first_placed("b")
	bot.forceMove(get_step(prep, SOUTH))
	dish = locate(/obj/item/reagent_containers/food/snacks/friedegg) in bot.held_items
	var/obj/item/storage/backpack/pack = bot.back
	knife = new(bot)
	if(!istype(pack) || !SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, knife, bot, TRUE))
		log_line("the knife wouldn't go in the bag")
	for(var/i in 1 to 30)
		var/obj/item/stack/cable_coil/filler = new(bot)
		if(!SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, filler, bot, TRUE))
			qdel(filler)
			break
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)
	goal = new(the_dish("Fried egg"))
	goal.prep = prep
	goal.dishes = list(dish)
	laying = new

/datum/bot_scenario/kitchen/leftovers_keep_the_dish/make_goal()
	return null

/datum/bot_scenario/kitchen/leftovers_keep_the_dish/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!dish || !goal)
		fail_reason = "no fried egg or no dish goal"
		return BOT_GYM_FAIL
	if(clicks < 4)
		clicks++
		brain.current_goal = goal
		if(laying.start(brain))
			laying.do_click(brain)
		brain.current_goal = null
	if(!(dish in bot.held_items))
		fail_reason = "set the fried egg down ([bot_item_where(bot, dish)]) laying out [knife ? bot_item_where(bot, knife) : "the knife"]"
		return BOT_GYM_FAIL
	return clicks >= 4 ? BOT_GYM_PASS : BOT_GYM_PENDING
