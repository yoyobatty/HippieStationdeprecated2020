// The kitchen: a recipe engine that reads the game's food recipes and cooks the way a player does.
// Bot content push 2026-11-28, area "kitchen" (branch bm2/kitchen). See the brief: ../bm2_brief.md
//
// The game's own data is the cookbook, so one engine covers every dish rather than six hand-written ones:
//  - /datum/crafting_recipe/food (code/modules/food_and_drinks/recipes/tablecraft/): reqs (items and reagents), tools, result. Made through the
//    personal crafting component, the way the crafting menu's Make button does it (construct_item()): the parts laid out on a table beside the cook
//  - the microwave: food's cooked_type (microwave_act()). The food processor: /datum/food_processor_process. Slicing: a knife on food that
//    has a slice_path, on a table. Dough under a rolling pin (dough/attackby()). The few food mixtures that make an item
//    (food_mixtures.dm: dough, cake batter, cheese) by pouring their reagents into one glass
//
// A cook asked for a dish works backwards from it, a step at a time, from what's in hand and on the prep table now (engine_next_action()):
// what it hasn't got it takes out of the kitchen (loose, the cold room's closets, the produce smartfridge, the dinnerware vendor, the sink for
// water) or makes from something else (a way to make it: the microwave, the processor, a knife, the rolling pin, a pour), and when all
// of it is laid out on the prep table, Make. Because each step is worked out from what's there now, an interrupted batch picks up where it
// was, and a source that's gone is gone from the next step's reckoning.
//
// What to cook: engine_dish_goal() (further down) - the crew's orders first, then what the pantry runs to, and not what's already out.
//
// Entry points: the cook duty (goals/cook.dm) calls engine_dish_goal(); it makes a /datum/bot_goal/cook_dish/cook_recipe whose cook_drive
// step works out the next errand (engine_next_action()) and sends the cook on it as a fetch_ingredient/kitchen_task goal, one at a time,
// till the dish is made and set out. An order is called out in the kitchen or on the radio and read by /datum/bot_request_kind/food_order
// (below); a dish for Cargo's bounty (goals/job_extras.dm) is carried round to Cargo instead of set out. What the pantry lacks of a crop
// is asked of Botany over the radio (engine_ask_botany(), kitchen_wanted_seeds() in goals/tend_hydroponics.dm), and of the staples from
// Cargo (engine_restock_call()).

/// How many ways down a dish is worked out: a thing it lacks may be made of something it lacks, which may be made of something else, to this depth.
#define BOT_ENGINE_DEPTH 5
/// Errands one dish may take before the cook calls it hopeless.
#define BOT_ENGINE_MAX_ERRANDS 40
/// What the planner says of something already in hand or on the prep table: nothing to fetch or make (engine_resolve_way()).
#define BOT_ENGINE_HAVE "have"
/// Dishes a cook thinks of at a time when it's choosing what to make
#define BOT_ENGINE_THINKS_OF 70
/// After an order it couldn't fill, how long before the cook tries an order again: three goes at a dish took four seconds of wall clock and
/// the same errands to the same grinder each time (batch bm5_ev1, run8 Charlie Vasquez: "Butter Biscuit: make stick of butter", 11 give-ups).
#define BOT_ENGINE_ORDER_RETRY (60 SECONDS)

/// The ways something is made, in the order a cook would think of them.
#define BOT_WAY_MICROWAVE "microwave"
#define BOT_WAY_PROCESS "process"
#define BOT_WAY_ROLL "roll"
#define BOT_WAY_SLICE "slice"
#define BOT_WAY_MIX "mix"
#define BOT_WAY_CRAFT "craft"
#define BOT_WAY_GRIND "grind"

GLOBAL_LIST_EMPTY(bot_cookbook)
/// lowertext(name) -> dish
GLOBAL_LIST_EMPTY(bot_cookbook_names)
/// The same by the words of the name alone, as bot_dish_line_words() reads them: "pilgrim s lunch"
GLOBAL_LIST_EMPTY(bot_cookbook_words)
/// First word of a dish's name -> the names (as bot_cookbook_words has them) that start with it: a spoken line is looked up word by word,
/// not matched against every dish
GLOBAL_LIST_EMPTY(bot_dish_by_first_word)
/// Every way of making something, the ones a cook reaches for first at the front.
GLOBAL_LIST_EMPTY(bot_food_ways)
GLOBAL_VAR_INIT(bot_cookbook_ready, FALSE)

/// A dish: one of the game's food crafting recipes, as the cook reads it.
/datum/bot_dish
	var/name
	var/datum/crafting_recipe/recipe
	var/result
	/// Item type -> how many (the recipe's reqs that are things)
	var/list/items = list()
	/// Reagent type -> volume (the reqs that are liquids and powders: they come out of a container laid out with the rest)
	var/list/fluids = list()
	/// Tool behaviours or types it wants in reach (a knife, a rolling pin).
	var/list/tools = list()
	/// Reagents that must be in the mix and aren't used up
	var/list/catalysts = list()
	/// Types that don't count for a req (the recipe's own result, unless it takes one)
	var/list/blacklist = list()
	/// The crafting menu's kind of dish (CAT_PIZZA...), what an order for "a pizza" matches.
	var/subcategory
	/// The way that crafts it, with the same inputs
	var/datum/bot_way/way
	/// How many things it takes: more is more work
	var/effort = 0
	/// Whether it's food (the result has nutriment in it) and not a bowl of water called soup: only those go on the menu
	var/nourishing = FALSE

/// One way of getting a thing: what it takes, what it gives, and where the work is done.
/datum/bot_way
	/// BOT_WAY_MICROWAVE, _PROCESS, _ROLL, _SLICE, _MIX, _CRAFT or _GRIND.
	var/kind
	var/product
	/// Item type -> how many it takes.
	var/list/items = list()
	/// Reagent type -> volume it takes.
	var/list/fluids = list()
	/// Reagents that must be in the mix and aren't used up.
	var/list/catalysts = list()
	var/list/tools = list()
	/// How many it gives for one go
	var/yield = 1
	var/machine_type
	/// The dish a craft way belongs to (null for a machine's or a knife's).
	var/datum/bot_dish/dish
	/// A reaction's type (kind mix): its reagents are poured into one glass
	var/reaction_type
	/// Lower is reached for first
	var/weight = 5
	/// Types that don't count for what it takes (a recipe's own product, unless it wants one).
	var/blacklist

/// A place to get something from, in the kitchen: loose, or in a closet, or in the smartfridge, or on sale, or at the sink.
/datum/bot_cook_source
	/// Where it is: the item, closet, fridge, vendor or sink.
	var/atom/where
	/// "loose", "closet", "fridge", "vendor", "sink"
	var/kind
	/// What a vendor sells for it
	var/product
	/// What a loose item, or what in the closet or fridge, is wanted.
	var/item_type

/// A thing to do next toward a dish: fetch, vend, fill, or make.
/datum/bot_cook_action
	/// "fetch", "vend", "water" (a fill at the sink) or "make".
	var/kind
	var/datum/bot_cook_source/source
	var/datum/bot_way/way
	/// What it is in words, for the log ("get some Flour").
	var/desc
	/// What a fetch is for: the type asked for
	var/item_type
	/// What a fill is for: the reagent
	var/fluid
	var/volume = 0
	/// How many of what it makes are wanted
	var/count = 1
	/// The way it's for: the innermost one that wanted it (engine_resolve_way()), so a fetch for a mix knows the mix is made at the prep table.
	/// A "lay" carries the way whose parts go down.
	var/datum/bot_way/for_way

/datum/bot_cook_action/New(kind, desc)
	. = ..()
	src.kind = kind
	src.desc = desc

// ---------------------------------------------------------------------------------------------
// The cookbook, read out of the game's own recipes once
// ---------------------------------------------------------------------------------------------

/// What the game's reactions that turn into an item make, by reaction. A reaction's own reagents are read from it; only the item
/// that comes out of its on_reaction() is named here, since that's code and not data.
GLOBAL_LIST_INIT(bot_food_reactions, list(
	/datum/chemical_reaction/dough = /obj/item/reagent_containers/food/snacks/dough,
	/datum/chemical_reaction/cakebatter = /obj/item/reagent_containers/food/snacks/cakebatter,
	/datum/chemical_reaction/cakebatter/vegan = /obj/item/reagent_containers/food/snacks/cakebatter,
	/datum/chemical_reaction/cheesewheel = /obj/item/reagent_containers/food/snacks/store/cheesewheel,
	/datum/chemical_reaction/tofu = /obj/item/reagent_containers/food/snacks/tofu,
))

/// What a rolling pin does to food lying on a table (dough/attackby(), cakebatter/attackby()): input -> output
GLOBAL_LIST_INIT(bot_food_rolled, list(
	/obj/item/reagent_containers/food/snacks/dough = /obj/item/reagent_containers/food/snacks/flatdough,
	/obj/item/reagent_containers/food/snacks/cakebatter = /obj/item/reagent_containers/food/snacks/piedough,
))

/// Reads the game's food recipes into dishes and ways, once (GLOB.bot_cookbook and the indexes beside it).
/proc/bot_cookbook_init()
	if(GLOB.bot_cookbook_ready)
		return
	GLOB.bot_cookbook_ready = TRUE
	var/list/ways = list()
	for(var/datum/crafting_recipe/food/R in GLOB.crafting_recipes)
		if(!R.name || !R.result)
			continue
		var/datum/bot_dish/D = new
		D.name = R.name
		D.recipe = R
		D.result = R.result
		D.subcategory = R.subcategory
		D.blacklist = R.blacklist.Copy()
		for(var/req in R.reqs)
			if(ispath(req, /datum/reagent))
				D.fluids[req] = R.reqs[req]
			else
				D.items[req] = R.reqs[req]
				D.effort += R.reqs[req]
		D.tools = R.tools.Copy()
		D.catalysts = R.chem_catalysts.Copy()
		if(ispath(R.result, /obj/item/reagent_containers/food/snacks) && !ispath(R.result, /obj/item/reagent_containers/food/snacks/soup/wish))
			// One of it made in nullspace to see what it's made of (wish soup is a bowl of water that's only sometimes anything: not a dish)
			var/obj/item/reagent_containers/food/snacks/F = new R.result(null)
			// has_reagent() hands back the reagent itself: a flag, not a reference to something about to be deleted
			D.nourishing = !!(F.reagents.has_reagent(/datum/reagent/consumable/nutriment) || (length(F.bonus_reagents) && !isnull(F.bonus_reagents[/datum/reagent/consumable/nutriment])))
			qdel(F)
		var/datum/bot_way/W = new
		W.kind = BOT_WAY_CRAFT
		W.product = R.result
		W.items = D.items
		W.fluids = D.fluids
		W.tools = D.tools
		W.catalysts = D.catalysts
		W.blacklist = D.blacklist
		W.dish = D
		W.weight = 20 + D.effort
		D.way = W
		ways += W
		// Only what a person eats is on the menu (the cookbook): the rest of the recipes (a living cat-cake hybrid, a bomb) are still ways to
		// make a part
		if(ispath(R.result, /obj/item/reagent_containers/food))
			GLOB.bot_cookbook += D
			GLOB.bot_cookbook_names[lowertext(D.name)] = D
			var/dish_words = trim(bot_dish_line_words(lowertext(D.name)))
			GLOB.bot_cookbook_words[dish_words] = D
			var/first_word = copytext(dish_words, 1, findtext(dish_words, " ") || length(dish_words) + 1)
			LAZYADD(GLOB.bot_dish_by_first_word[first_word], dish_words)
	// The microwave, the slicing knife: what the food itself says
	for(var/path in typesof(/obj/item/reagent_containers/food/snacks))
		var/obj/item/reagent_containers/food/snacks/S = path
		var/cooked = initial(S.cooked_type)
		if(cooked)
			var/datum/bot_way/M = new
			M.kind = BOT_WAY_MICROWAVE
			M.product = cooked
			M.items = list()
			M.items[path] = 1
			M.machine_type = /obj/machinery/microwave
			M.weight = 3
			ways += M
		var/slice = initial(S.slice_path)
		var/slices = initial(S.slices_num)
		if(slice && slices > 0)
			var/datum/bot_way/C = new
			C.kind = BOT_WAY_SLICE
			C.product = slice
			C.items = list()
			C.items[path] = 1
			C.tools = list(/obj/item/kitchen/knife)
			C.yield = slices
			C.weight = 4
			ways += C
	for(var/path in subtypesof(/datum/food_processor_process))
		var/datum/food_processor_process/P = new path
		if(!P.input || !P.output || ispath(P.input, /mob) || P.required_machine != /obj/machinery/processor)
			continue
		var/datum/bot_way/PW = new
		PW.kind = BOT_WAY_PROCESS
		PW.product = P.output
		PW.items = list()
		PW.items[P.input] = 1
		PW.machine_type = /obj/machinery/processor
		PW.weight = 3
		ways += PW
	for(var/in_type in GLOB.bot_food_rolled)
		var/datum/bot_way/RW = new
		RW.kind = BOT_WAY_ROLL
		RW.product = GLOB.bot_food_rolled[in_type]
		RW.items = list()
		RW.items[in_type] = 1
		RW.tools = list(/obj/item/kitchen/rollingpin)
		RW.weight = 3
		ways += RW
	for(var/reaction_type in GLOB.bot_food_reactions)
		var/datum/chemical_reaction/CR = new reaction_type
		var/datum/bot_way/XW = new
		XW.kind = BOT_WAY_MIX
		XW.product = GLOB.bot_food_reactions[reaction_type]
		XW.fluids = CR.required_reagents.Copy()
		XW.catalysts = CR.required_catalysts.Copy()
		XW.reaction_type = reaction_type
		XW.tools = list(/obj/item/reagent_containers/food/drinks/drinkingglass)
		XW.weight = 6
		ways += XW
	// The All-In-One Grinder's own button, "mix" (reagentgrinder.dm mix_complete()): a butter for each 15 units of milk in its beaker
	var/datum/bot_way/BW = new
	BW.kind = BOT_WAY_GRIND
	BW.product = /obj/item/reagent_containers/food/snacks/butter
	BW.fluids = list(/datum/reagent/consumable/milk = MILK_TO_BUTTER_COEFF)
	BW.machine_type = /obj/machinery/reagentgrinder
	BW.weight = 4
	ways += BW
	sortTim(ways, GLOBAL_PROC_REF(cmp_bot_way_weight))
	GLOB.bot_food_ways = ways

/// Sort order of ways: the cook's favourites (lower weight) first.
/proc/cmp_bot_way_weight(datum/bot_way/A, datum/bot_way/B)
	return A.weight - B.weight

/// The ways of making something that counts as `path` (a product that's a kind of it), the cook's favourites first.
/// Looked up once a type (GLOB.bot_ways_by_path): the planner asks after the same few dozen types many times a plan.
GLOBAL_LIST_EMPTY(bot_ways_by_path)

/// The ways of making a product that counts as `path`, favourites first, from the index.
/proc/bot_ways_for(path, list/blacklist)
	var/list/ways = GLOB.bot_ways_by_path[path]
	if(!ways)
		ways = list()
		for(var/datum/bot_way/W as anything in GLOB.bot_food_ways)
			if(ispath(W.product, path))
				ways += W
		if(GLOB.bot_cookbook_ready) //built once (bot_cookbook_init())
			GLOB.bot_ways_by_path[path] = ways
	if(!length(blacklist))
		return ways.Copy()
	. = list()
	for(var/datum/bot_way/W as anything in ways)
		if(!(W.product in blacklist))
			. += W

/// The containers the planner pours from (what engine_stock_fluid() and engine_source_for_fluid() go through).
/proc/bot_engine_fluid_container(obj/item/I)
	return istype(I, /obj/item/reagent_containers/food/condiment) || istype(I, /obj/item/reagent_containers/food/drinks) || istype(I, /obj/item/reagent_containers/glass)

/// The dish with this (lowercase) name in the cookbook, or null.
/proc/bot_dish_named(lower_name)
	bot_cookbook_init()
	return GLOB.bot_cookbook_names[lower_name]

// ---------------------------------------------------------------------------------------------
// What it has to work with
// ---------------------------------------------------------------------------------------------

/// What's in the cook's hands, bag and pockets, and what's laid out on the prep table.
/datum/bot_brain/proc/engine_working_set(obj/structure/table/prep)
	. = list()
	for(var/obj/item/I in owner.GetAllContents())
		. += I
	if(prep)
		for(var/obj/item/I in prep.loc)
			. += I

/// How many of a kind of thing are in the working set (a stack counts for what's in it).
/proc/bot_engine_count_items(list/working, path, list/blacklist)
	. = 0
	for(var/obj/item/I as anything in working)
		if(!istype(I, path) || (I.type in blacklist))
			continue
		if(istype(I, /obj/item/stack))
			var/obj/item/stack/S = I
			. += S.get_amount()
		else
			.++

/// How much of a reagent is in open containers in the working set (what the crafting menu counts: get_surroundings()).
/proc/bot_engine_count_fluid(list/working, reagent_path)
	. = 0
	for(var/obj/item/reagent_containers/RC in working)
		if(!RC.reagents || istype(RC, /obj/item/reagent_containers/food/snacks) || !RC.is_drainable())
			continue
		for(var/datum/reagent/A in RC.reagents.reagent_list)
			if(ispath(A.type, reagent_path))
				. += A.volume

// ---------------------------------------------------------------------------------------------
// Where things are kept
// ---------------------------------------------------------------------------------------------

/// The table dishes go out on, if the cook has no better idea: a bare table inside the kitchen that the crew can't reach comes first
/// (the serving table keeps its dishes), then the serving one.
/datum/bot_brain/proc/find_prep_table()
	var/obj/structure/table/serving = find_serving_table()
	var/obj/structure/table/best
	var/best_score
	for(var/obj/structure/table/T in kitchen_census()) //goals/cook.dm
		if(QDELETED(T) || !table_is_bare(T) || LAZYACCESS(kitchen_blocked, T) > world.time)
			continue
		// Not the table the other cook has its ingredients laid out on (its crafts would take them), if there's another to be had
		var/score = get_dist(owner, T) + (T == serving ? 40 : 0) + (prep_table_in_use(T) ? 60 : 0)
		if(!best || score < best_score)
			best = T
			best_score = score
	return best || serving

/// Whether another cook is working at this table right now.
/datum/bot_brain/proc/prep_table_in_use(obj/structure/table/T)
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == src || QDELETED(B) || QDELETED(B.owner) || B.owner.stat == DEAD)
			continue
		var/datum/bot_goal/G = B.suspended_goal || B.current_goal
		var/datum/bot_goal/cook_dish/cook_recipe/dish_goal = G
		if(istype(dish_goal) && dish_goal.prep == T)
			return TRUE
	return FALSE

/// A loose thing in the kitchen that's the cook's to use: not a dish set out on the serving counter (a condiment or a knife on it is).
/datum/bot_brain/proc/engine_loose_ok(obj/item/I, obj/structure/table/serving, obj/structure/table/prep)
	if(serving && prep != serving && I.loc == serving.loc && istype(I, /obj/item/reagent_containers/food/snacks) && is_edible_now(I))
		return FALSE
	return TRUE

/// Where the cook would get one more of an item of a kind (path): the nearest of what's lying about in the kitchen, in the cold room's
/// closets, in the produce smartfridge, on sale at the dinnerware vendor. Not one of `counted`: when the plan wants one MORE of something,
/// what it already counts (engine_working_set(): carried, or on the prep table) is no source for it. It was, and with its hands full a
/// cook laid its soybeans on the prep table, still wanted a second, and fetched the nearest: the ones it had just laid. Lay, fetch, lay, ten
/// times a second, till forty errands gave "Beans" up (Bot Shift batch bm5_after_2 run5, Jo Sandoval; the cooks' 7 give-up loops there).
/// A bowl, a tool or a carton on the prep table is still a source when it's wanted in hand (the other callers pass no `counted`).
/datum/bot_brain/proc/engine_source_for_item(path, list/blacklist, obj/structure/table/prep, list/counted)
	var/datum/bot_cook_source/S
	var/obj/structure/table/serving = engine_serving_table() || find_serving_table()
	var/atom/best
	var/best_dist
	var/list/census = kitchen_census() //goals/cook.dm
	for(var/obj/item/I in census)
		if(!istype(I, path) || QDELETED(I) || !isturf(I.loc) || LAZYACCESS(kitchen_blocked, I) > world.time || (I.type in blacklist) || !engine_loose_ok(I, serving, prep) || I.anchored)
			continue
		if(counted && (I in counted))
			continue
		if(istype(I, /obj/item/reagent_containers/food/drinks/drinkingglass) && !bot_engine_glass_ok(I, engine_glass_allowed))
			continue
		var/dist = get_dist(owner, I)
		if(!best || dist < best_dist)
			best = I
			best_dist = dist
	if(best)
		S = new
		S.where = best
		S.kind = "loose"
		S.item_type = path
		return S
	// A box of eggs on a table, or any box with what's wanted in it
	for(var/obj/item/storage/fancy/box in census)
		if(QDELETED(box) || !isturf(box.loc) || LAZYACCESS(kitchen_blocked, box) > world.time || !length(box.contents) || !(locate(path) in box))
			continue
		var/dist = get_dist(owner, box)
		if(!best || dist < best_dist)
			best = box
			best_dist = dist
	if(best)
		S = new
		S.where = best
		S.kind = "loose"
		S.item_type = path
		return S
	for(var/obj/structure/closet/C as anything in engine_closets())
		if(C.opened || !kitchen_usable(C) || (C.locked && !C.allowed(owner)))
			continue
		var/holds = !!(locate(path) in C)
		if(!holds)
			for(var/obj/item/storage/box in C)
				if(locate(path) in box)
					holds = TRUE
					break
		if(!holds)
			continue
		var/dist = get_dist(owner, C)
		if(!best || dist < best_dist)
			best = C
			best_dist = dist
	if(best)
		S = new
		S.where = best
		S.kind = "closet"
		S.item_type = path
		return S
	var/obj/machinery/smartfridge/fridge = find_produce_fridge() //goals/tend_hydroponics.dm
	if(fridge && !(LAZYACCESS(kitchen_blocked, fridge) > world.time) && (locate(path) in fridge))
		S = new
		S.where = fridge
		S.kind = "fridge"
		S.item_type = path
		return S
	for(var/obj/machinery/vending/V as anything in bot_instances_of(/obj/machinery/vending/dinnerware))
		if(!kitchen_usable(V) || V.panel_open || (V.stat & (BROKEN|NOPOWER)))
			continue
		for(var/datum/data/vending_product/R in V.product_records)
			if(R.amount > 0 && ispath(R.product_path, path) && !(R.product_path in blacklist))
				S = new
				S.where = V
				S.kind = "vendor"
				S.product = R.product_path
				S.item_type = path
				return S
	return null

/// Where the cook would get a reagent from: a container of it lying in the kitchen, in a closet, on sale; or the sink, for water. Not one on
/// the prep table: the plan asks this when it wants more than it has, and what's on the prep table is counted already. With its hands full a
/// cook laid its carton of milk on the prep table for the cheese wheel, still wanted more milk, and fetched the nearest carton, the one it
/// had just laid down: 37 times in five minutes (batch assess2 run1, Nico Faulkner). The same as for soybeans (engine_source_for_item()).
/datum/bot_brain/proc/engine_source_for_fluid(reagent_path, obj/structure/table/prep)
	var/datum/bot_cook_source/S
	var/obj/structure/table/serving = engine_serving_table() || find_serving_table()
	var/atom/best
	var/best_dist
	for(var/obj/item/reagent_containers/RC in kitchen_census()) //goals/cook.dm
		if(!bot_engine_fluid_container(RC) || QDELETED(RC) || !isturf(RC.loc) || (prep && RC.loc == prep.loc) || LAZYACCESS(kitchen_blocked, RC) > world.time || !RC.reagents || !RC.is_drainable() || !engine_loose_ok(RC, serving, prep) || RC.anchored)
			continue
		if(!bot_engine_count_fluid(list(RC), reagent_path))
			continue
		var/dist = get_dist(owner, RC)
		if(!best || dist < best_dist)
			best = RC
			best_dist = dist
	if(best)
		S = new
		S.where = best
		S.kind = "loose"
		S.item_type = best.type
		return S
	for(var/obj/structure/closet/C as anything in engine_closets())
		if(C.opened || !kitchen_usable(C) || (C.locked && !C.allowed(owner)))
			continue
		for(var/obj/item/reagent_containers/RC in C)
			if(RC.is_drainable() && bot_engine_count_fluid(list(RC), reagent_path))
				S = new
				S.where = C
				S.kind = "closet"
				S.item_type = RC.type
				return S
	for(var/obj/machinery/vending/V as anything in bot_instances_of(/obj/machinery/vending/dinnerware))
		if(!kitchen_usable(V) || V.panel_open || (V.stat & (BROKEN|NOPOWER)))
			continue
		for(var/datum/data/vending_product/R in V.product_records)
			if(R.amount <= 0 || !ispath(R.product_path, /obj/item/reagent_containers/food/condiment))
				continue
			var/list/holds = bot_product_reagents(R.product_path)
			for(var/held in holds)
				if(ispath(held, reagent_path))
					S = new
					S.where = V
					S.kind = "vendor"
					S.product = R.product_path
					S.item_type = R.product_path
					return S
	return null

/// Whether a glass is fit to mix in: nothing in it, or only the water it was filled with (a glass with the dregs of last time's cake batter in it
/// isn't).
/// What's already in it for the mix being made in it (allowed) is fine too.
/proc/bot_engine_glass_ok(obj/item/reagent_containers/vessel, list/allowed)
	if(!vessel.reagents || !vessel.reagents.total_volume)
		return TRUE
	for(var/datum/reagent/A in vessel.reagents.reagent_list)
		if(ispath(A.type, /datum/reagent/water))
			continue
		var/fine = FALSE
		for(var/wanted in allowed)
			if(ispath(A.type, wanted))
				fine = TRUE
				break
		if(!fine)
			return FALSE
	return TRUE

/// What a container of a type is filled with as it comes: reagent -> volume. One is made in nullspace to find out, the first time.
GLOBAL_LIST_EMPTY(bot_product_reagents)

/// The reagents a thing starts with when it's made, by type (what a pour or a fill adds to what it makes).
/proc/bot_product_reagents(path)
	if(path in GLOB.bot_product_reagents)
		return GLOB.bot_product_reagents[path]
	var/list/holds = list()
	var/obj/item/reagent_containers/RC = new path(null)
	for(var/datum/reagent/A in RC.reagents?.reagent_list)
		holds[A.type] = A.volume
	qdel(RC)
	GLOB.bot_product_reagents[path] = holds
	return holds

/// What a cook looks in for ingredients: the cold room's freezers and fridges, and a crate of food brought in from Cargo.
/datum/bot_brain/proc/engine_closets()
	. = list()
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet/secure_closet/freezer))
		. += C
	var/obj/structure/table/prep = engine_plan_prep_table() || engine_prep_table() || find_prep_table()
	for(var/obj/structure/closet/crate/C in kitchen_census()) //goals/cook.dm
		if(!QDELETED(C) && (!prep || get_dist(C, prep) <= 6)) //one that's been brought up to the prep table, not one that's sat in the corner of the room it was left in
			. += C

/// A sink to fill a container at.
/datum/bot_brain/proc/engine_find_sink()
	var/obj/structure/sink/best
	var/best_dist
	for(var/obj/structure/sink/K as anything in bot_instances_of(/obj/structure/sink))
		if(!kitchen_usable(K) || K.dispensedreagent != /datum/reagent/water)
			continue
		var/dist = get_dist(owner, K)
		if(!best || dist < best_dist)
			best = K
			best_dist = dist
	return best

// ---------------------------------------------------------------------------------------------
// Working out the next thing to do
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// Why the last plan had nowhere to go: what it couldn't get
	var/engine_missing
	/// Everything that plan couldn't get, by type (the census reads it)
	var/list/engine_missing_all
	/// Counts the plans worked out, so a memo from one plan isn't read in the next.
	var/engine_plan_id = 0
	/// The prep table the plan in hand is for. These three tables are weak references: a table taken apart mid-shift was kept (and used, as
	/// a serving table that wasn't there) by a strong one till the cook's next dish (engine_serving_table() and the others give it back, or null).
	var/datum/weakref/engine_plan_prep_ref
	/// While a way is being planned: the reagents it pours, so a glass with some of them left in it is one to use again
	var/list/engine_glass_allowed
	/// The table this cook is serving on, for as long as it's on a dish: the one that has fewest plates changes as it works
	var/datum/weakref/engine_serving_ref
	/// And the one it's laying ingredients out on
	var/datum/weakref/engine_prep_ref

/datum/bot_brain/proc/engine_plan_prep_table()
	return engine_plan_prep_ref?.resolve()

/datum/bot_brain/proc/engine_serving_table()
	return engine_serving_ref?.resolve()

/datum/bot_brain/proc/engine_prep_table()
	return engine_prep_ref?.resolve()

/// Whether the kitchen has a machine of a kind that works: not broken, not dirty, not unplugged. One that somebody else is using this minute
/// is still one (the cook waits its turn); find_kitchen_machine() (goals/cook.dm) is the one that's free now.
/datum/bot_brain/proc/engine_machine_exists(machine_type)
	if(ispath(machine_type, /obj/machinery/reagentgrinder))
		return !!engine_find_grinder(TRUE)
	for(var/obj/machinery/M as anything in bot_instances_of(machine_type))
		if(!in_kitchen(M) || (M.stat & (BROKEN|NOPOWER)) || M.panel_open || !M.anchored)
			continue
		var/obj/machinery/microwave/W = M
		if(istype(W) && (W.broken || W.dirty >= 100))
			continue
		if(istype(M, /obj/machinery/processor/slime))
			continue
		return TRUE
	return FALSE

/// The grinder to use: any of the kitchen's, the bar's or Botany's that works and that this ID can walk to (the kitchen has none of its own on
/// most maps). A busy one counts when include_busy.
/datum/bot_brain/proc/engine_find_grinder(include_busy)
	var/obj/machinery/reagentgrinder/best
	var/best_dist
	for(var/obj/machinery/reagentgrinder/M as anything in bot_instances_of(/obj/machinery/reagentgrinder))
		if(QDELETED(M) || M.z != owner.z || (M.stat & (BROKEN|NOPOWER)) || M.panel_open || !M.anchored || !M.beaker)
			continue
		var/area/AR = get_area(M)
		if(gym_run ? AR != get_area(owner) : !(istype(AR, /area/crew_quarters/kitchen) || istype(AR, /area/crew_quarters/bar) || istype(AR, /area/hydroponics)))
			continue
		if(!include_busy && (M.operating || taken_by_another(M) || LAZYACCESS(kitchen_blocked, M) > world.time))
			continue
		var/dist = get_dist(owner, M)
		if(best && dist >= best_dist)
			continue
		if(!can_walk_lawfully_to(M))
			continue
		best = M
		best_dist = dist
	return best

/// A machine free to use now (the grinder the same way).
/datum/bot_brain/proc/engine_free_machine(machine_type)
	return ispath(machine_type, /obj/machinery/reagentgrinder) ? engine_find_grinder(FALSE) : find_kitchen_machine(machine_type)

/// What the parts of the plan being worked out have counted on so far, by kind: path -> how many (engine_resolve_item()).
/datum/bot_brain/proc/engine_plan_used(list/memo)
	var/key = "used [engine_plan_id]"
	. = memo[key]
	if(!.)
		. = list()
		memo[key] = .

/// All there is of a kind for a plan to count on: what's carried, and the kitchen's stock (engine_stock_count(): lying about, the prep table,
/// the closets, the smartfridge, the vendor).
/datum/bot_brain/proc/engine_pool_count(path, list/blacklist, list/working, list/memo)
	. = engine_stock_count(path, blacklist, memo)
	for(var/obj/item/I as anything in working)
		if(isturf(I.loc) || !istype(I, path) || (I.type in blacklist))
			continue
		if(istype(I, /obj/item/stack))
			var/obj/item/stack/S = I
			. += S.get_amount()
		else
			.++

/// How many of a kind the plan's other parts have counted on (engine_plan_used()): what was counted as that kind or a narrower one, and of
/// what was counted as a broader one, as much as the rest of that broader kind can't cover. The meatball's processor wants a slab and the
/// cutlets come by slicing the monkey's slab: the same slab, asked after as two kinds (gym, night 2026-12-06).
/datum/bot_brain/proc/engine_already_used(path, list/used, list/blacklist, list/working, list/memo)
	. = 0
	for(var/kind in used)
		if(ispath(kind, path))
			. += used[kind]
		else if(ispath(path, kind))
			. += max(0, used[kind] - (engine_pool_count(kind, null, working, memo) - engine_pool_count(path, blacklist, working, memo)))

/// The next thing to do toward having `count` of an item of a kind: BOT_ENGINE_HAVE if it's got them, an action, or null if there's no way.
/datum/bot_brain/proc/engine_resolve_item(path, count, list/blacklist, list/working, obj/structure/table/prep, depth, list/visiting, list/memo)
	// One part's ingredient isn't another's: a sausage wants a meatball and two cutlets, both from meat, and the plan counted the crate's one
	// slab of monkey meat for each, made the meatball of it, and gave the dish up for want of meat (gym, night 2026-12-06). What's carried and
	// in stock is all there is of a kind; a part that would want more than is left makes it or does without.
	var/list/used = engine_plan_used(memo)
	var/already = length(used) ? engine_already_used(path, used, blacklist, working, memo) : 0
	var/from_pool = !already || already + count <= engine_pool_count(path, blacklist, working, memo)
	var/have = from_pool ? bot_engine_count_items(working, path, blacklist) : 0
	if(have >= count)
		used[path] = (used[path] || 0) + count
		return BOT_ENGINE_HAVE
	var/short = count - have
	// Only what couldn't be had is kept: what could is worked out again, for what it counts on
	var/memo_key = "[engine_plan_id]|[path]:[short]|[already]"
	if((memo_key in memo) && isnull(memo[memo_key]))
		return null
	var/datum/bot_cook_action/found
	var/datum/bot_cook_source/S
	// Out of stock is out of stock: the meat freezer has four slabs, and a dish that wants five steaks can't be had from it
	if(from_pool && engine_stock_count(path, blacklist, memo) >= short)
		S = engine_source_for_item(path, blacklist, prep, working) //not one it already counts: see engine_source_for_item()
	if(S)
		found = new /datum/bot_cook_action(S.kind == "vendor" ? "vend" : "fetch", "[S.kind == "vendor" ? "buy" : "get"] [bot_cook_name_of(S.item_type)]")
		found.source = S
		found.item_type = S.item_type
		found.count = short
		used[path] = (used[path] || 0) + count
	else if(depth > 0)
		for(var/datum/bot_way/W as anything in bot_ways_for(path, blacklist))
			if(!(W.kind in GLOB.bot_engine_kinds) || (W.product in visiting) || LAZYACCESS(engine_ways_resting, W) > world.time)
				continue
			visiting += W.product
			var/runs = CEILING(short / W.yield, 1)
			var/list/before = used.Copy()
			var/datum/bot_cook_action/first = engine_resolve_way(W, runs, working, prep, depth - 1, visiting, memo)
			visiting -= W.product
			if(first)
				found = first == BOT_ENGINE_HAVE ? make_action_for(W, short) : first
				break
			used.Cut() //what that way counted on is free for the next
			for(var/kind in before)
				used[kind] = before[kind]
		if(found && have)
			used[path] = (used[path] || 0) + have //the made ones count their own ingredients
	if(!found)
		engine_missing = engine_missing || bot_cook_name_of(path)
		LAZYOR(engine_missing_all, path)
	memo[memo_key] = found
	return found

/// What a way is still short of for `runs` goes at it: the first thing to do for one of its inputs, an action to make it if the inputs are
/// all in hand, or null if one of them can't be had.
/datum/bot_brain/proc/engine_resolve_way(datum/bot_way/W, runs, list/working, obj/structure/table/prep, depth, list/visiting, list/memo)
	var/first
	// A machine takes what's in the cook's hands and bag, not what's laid out on the prep table across the room, and one that's dirty
	// or broken or taken isn't one to plan on
	if(W.machine_type)
		var/machine_key = "machine [W.machine_type]"
		if(!(machine_key in memo))
			memo[machine_key] = engine_machine_exists(W.machine_type)
		if(!memo[machine_key])
			engine_missing = engine_missing || bot_cook_name_of(W.machine_type)
			LAZYOR(engine_missing_all, W.machine_type)
			return null
		var/list/carried = list()
		for(var/obj/item/I as anything in working)
			if(!isturf(I.loc))
				carried += I
		working = carried
	// A way made at the prep table (a mix, a cut, a craft) works from what's laid out on it as well as what's carried, under a machine's dish
	// too: the bread's dough is mixed on the table, so the flour and the water put down there count. With only what's carried counted, a
	// cook with two hands and no bag fetched flour, water and a glass round and round (bread_no_room below cook_drive)
	else if(prep)
		var/table_key = "working with [REF(prep)]"
		if(!(table_key in memo))
			memo[table_key] = engine_working_set(prep)
		working = memo[table_key]
	for(var/input in W.items)
		var/r = engine_resolve_item(input, W.items[input] * runs, W.blacklist, working, prep, depth, visiting, memo)
		if(isnull(r))
			return null
		if(r != BOT_ENGINE_HAVE && !first)
			first = r
	for(var/fluid in W.fluids)
		var/r = engine_resolve_fluid(fluid, W.fluids[fluid] * runs, working, prep, depth, memo)
		if(isnull(r))
			return null
		if(r != BOT_ENGINE_HAVE && !first)
			first = r
	for(var/fluid in W.catalysts)
		var/r = engine_resolve_fluid(fluid, W.catalysts[fluid], working, prep, depth, memo)
		if(isnull(r))
			return null
		if(r != BOT_ENGINE_HAVE && !first)
			first = r
	var/list/poured = list()
	for(var/fluid in W.fluids)
		poured += fluid
	for(var/fluid in W.catalysts)
		poured += fluid
	var/list/before_allowed = engine_glass_allowed
	engine_glass_allowed = poured
	for(var/tool in W.tools)
		var/r = engine_resolve_tool(tool, working, prep, depth, memo)
		if(isnull(r))
			engine_glass_allowed = before_allowed
			return null
		if(r != BOT_ENGINE_HAVE && !first)
			first = r
	engine_glass_allowed = before_allowed
	var/datum/bot_cook_action/asked = first
	if(istype(asked) && !asked.for_way)
		asked.for_way = W //the innermost way to want it: one further in has already said
	return first || BOT_ENGINE_HAVE

/// How many of a kind of item the kitchen has in stock to be had: lying about it, in the closets (and the boxes in them), in the smartfridge,
/// on sale at the dinnerware vendor.
/datum/bot_brain/proc/engine_stock_count(path, list/blacklist, list/memo)
	var/key = "stock [path]"
	if(key in memo)
		return memo[key]
	. = 0
	var/list/census = kitchen_census() //goals/cook.dm
	for(var/obj/item/I in census)
		if(istype(I, path) && !QDELETED(I) && isturf(I.loc) && !(LAZYACCESS(kitchen_blocked, I) > world.time) && !(I.type in blacklist) && !I.anchored && !(istype(I, /obj/item/reagent_containers/food/drinks/drinkingglass) && !bot_engine_glass_ok(I, engine_glass_allowed)))
			if(istype(I, /obj/item/stack))
				var/obj/item/stack/S = I
				. += S.get_amount()
			else
				.++
	for(var/obj/item/storage/fancy/box in census)
		if(!QDELETED(box) && isturf(box.loc) && !(LAZYACCESS(kitchen_blocked, box) > world.time))
			for(var/obj/item/I in box)
				if(istype(I, path) && !(I.type in blacklist))
					.++
	var/closets_key = "closets"
	if(!(closets_key in memo))
		memo[closets_key] = engine_closets()
	for(var/obj/structure/closet/C as anything in memo[closets_key])
		if(C.opened || !kitchen_usable(C) || (C.locked && !C.allowed(owner)))
			continue
		for(var/obj/item/I in C)
			if(istype(I, path) && !(I.type in blacklist))
				.++
			else if(istype(I, /obj/item/storage))
				for(var/obj/item/inner in I)
					if(istype(inner, path) && !(inner.type in blacklist))
						.++
	var/obj/machinery/smartfridge/fridge = find_produce_fridge()
	if(fridge && !(LAZYACCESS(kitchen_blocked, fridge) > world.time))
		for(var/obj/item/I in fridge)
			if(istype(I, path) && !(I.type in blacklist))
				.++
	for(var/obj/machinery/vending/V as anything in bot_instances_of(/obj/machinery/vending/dinnerware))
		if(!kitchen_usable(V) || V.panel_open || (V.stat & (BROKEN|NOPOWER)))
			continue
		for(var/datum/data/vending_product/R in V.product_records)
			if(R.amount > 0 && ispath(R.product_path, path) && !(R.product_path in blacklist))
				. += R.amount
	memo[key] = .

/// How much of a reagent the kitchen has in containers to be had (the sink has no end of water).
/datum/bot_brain/proc/engine_stock_fluid(reagent_path, list/memo)
	var/key = "stock fluid [reagent_path]"
	if(key in memo)
		return memo[key]
	. = 0
	if(ispath(reagent_path, /datum/reagent/water) && engine_find_sink())
		. = 10000
	else
		for(var/obj/item/reagent_containers/RC in kitchen_census()) //goals/cook.dm
			if(bot_engine_fluid_container(RC) && !QDELETED(RC) && isturf(RC.loc) && !(LAZYACCESS(kitchen_blocked, RC) > world.time) && RC.reagents && RC.is_drainable() && !RC.anchored)
				. += bot_engine_count_fluid(list(RC), reagent_path)
		var/closets_key = "closets"
		if(!(closets_key in memo))
			memo[closets_key] = engine_closets()
		for(var/obj/structure/closet/C as anything in memo[closets_key])
			if(QDELETED(C) || C.opened || !kitchen_usable(C) || (C.locked && !C.allowed(owner))) //a locker cleared away since it was listed
				continue
			for(var/obj/item/reagent_containers/RC in C)
				if(RC.is_drainable())
					. += bot_engine_count_fluid(list(RC), reagent_path)
		for(var/obj/machinery/vending/V as anything in bot_instances_of(/obj/machinery/vending/dinnerware))
			if(!kitchen_usable(V) || V.panel_open || (V.stat & (BROKEN|NOPOWER)))
				continue
			for(var/datum/data/vending_product/R in V.product_records)
				if(R.amount <= 0 || !ispath(R.product_path, /obj/item/reagent_containers/food/condiment))
					continue
				var/list/holds = bot_product_reagents(R.product_path)
				for(var/held in holds)
					if(ispath(held, reagent_path))
						. += holds[held] * R.amount
	memo[key] = .

/// The action "make" for a way, `count` times over.
/datum/bot_brain/proc/make_action_for(datum/bot_way/W, count = 1)
	var/datum/bot_cook_action/A = new /datum/bot_cook_action("make", "make [bot_cook_name_of(W.product)]")
	A.way = W
	A.count = max(1, count)
	return A

/// The next thing to do toward `volume` of a reagent being in open containers within reach.
/datum/bot_brain/proc/engine_resolve_fluid(reagent_path, volume, list/working, obj/structure/table/prep, depth, list/memo)
	var/have = bot_engine_count_fluid(working, reagent_path)
	if(have >= volume)
		return BOT_ENGINE_HAVE
	var/memo_key = "[engine_plan_id]|fluid [reagent_path]:[volume - round(have)]"
	if(memo_key in memo)
		return memo[memo_key]
	var/datum/bot_cook_action/found
	var/source_key = "fluid source [reagent_path]"
	if(!(source_key in memo))
		memo[source_key] = engine_source_for_fluid(reagent_path, prep)
	var/datum/bot_cook_source/S = memo[source_key]
	if(S && engine_stock_fluid(reagent_path, memo) < volume - have && !ispath(reagent_path, /datum/reagent/water))
		S = null //not enough of it in the kitchen
	if(S)
		found = new /datum/bot_cook_action(S.kind == "vendor" ? "vend" : "fetch", "get some [bot_cook_reagent_name(reagent_path)]")
		found.source = S
		found.item_type = S.item_type
	else if(ispath(reagent_path, /datum/reagent/water))
		var/obj/structure/sink/K = engine_find_sink()
		if(K)
			// Something to fill first: a glass or a bowl it's carrying (kt_fill fills what's in hand, so one on the prep table is taken up
			// first, below as a loose one), or the vendor's
			var/list/carried = list()
			for(var/obj/item/I as anything in working)
				if(!isturf(I.loc))
					carried += I
			var/obj/item/reagent_containers/vessel = engine_vessel(carried)
			if(vessel)
				found = new /datum/bot_cook_action("water", "fill [vessel] at the sink")
				found.fluid = reagent_path
				found.volume = volume
				found.item_type = vessel.type
				found.source = new
				found.source.where = K
				found.source.kind = "sink"
			else
				var/datum/bot_cook_source/V = engine_source_for_item(/obj/item/reagent_containers/glass/bowl, null, prep) || engine_source_for_item(/obj/item/reagent_containers/food/drinks/drinkingglass, null, prep)
				if(V)
					found = new /datum/bot_cook_action(V.kind == "vendor" ? "vend" : "fetch", "get something to carry water in")
					found.source = V
					found.item_type = V.item_type
	if(!found)
		engine_missing = engine_missing || bot_cook_reagent_name(reagent_path)
		LAZYOR(engine_missing_all, reagent_path)
	memo[memo_key] = found
	return found

/// An open container with room in it that the cook has: a glass or a bowl, a beaker.
/datum/bot_brain/proc/engine_vessel(list/working)
	for(var/obj/item/reagent_containers/RC in working)
		if(!RC.reagents || istype(RC, /obj/item/reagent_containers/food) && !istype(RC, /obj/item/reagent_containers/food/drinks/drinkingglass))
			continue
		if(!RC.is_refillable() || RC.reagents.total_volume > 0)
			continue
		return RC
	return null

/// A tool the way wants: a type of item in the working set (or lying about the kitchen).
/datum/bot_brain/proc/engine_resolve_tool(tool, list/working, obj/structure/table/prep, depth, list/memo)
	if(!ispath(tool))
		for(var/obj/item/I as anything in working) //a behaviour: anything that does it
			if(I.tool_behaviour == tool)
				return BOT_ENGINE_HAVE
		return null
	if(ispath(tool, /obj/item/reagent_containers/food/drinks/drinkingglass))
		for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G in working)
			if(bot_engine_glass_ok(G, engine_glass_allowed))
				return BOT_ENGINE_HAVE
	else if(bot_engine_count_items(working, tool))
		return BOT_ENGINE_HAVE
	var/memo_key = "[engine_plan_id]|tool [tool] [jointext(engine_glass_allowed, ",")]"
	if(memo_key in memo)
		return memo[memo_key]
	var/datum/bot_cook_source/S = engine_source_for_item(tool, null, prep)
	var/datum/bot_cook_action/found
	if(S)
		found = new /datum/bot_cook_action(S.kind == "vendor" ? "vend" : "fetch", "get [bot_cook_name_of(S.item_type)]")
		found.source = S
		found.item_type = S.item_type
	if(!found)
		engine_missing = engine_missing || bot_cook_name_of(tool)
		LAZYOR(engine_missing_all, tool)
	memo[memo_key] = found
	return found

/// What to do next toward cooking a dish from what's in hand and on the prep table now: an action, or null when there's no way to it
/// (engine_missing says what it ran out at).
/datum/bot_brain/proc/engine_next_action(datum/bot_dish/dish, obj/structure/table/prep, list/memo = list())
	bot_cookbook_init()
	engine_missing = null
	engine_missing_all = null
	engine_plan_prep_ref = WEAKREF(prep)
	engine_plan_id++ //what's worked out for one dish (its blacklist, what's carried) isn't for the next: only what the kitchen has is shared in a memo
	var/list/working = engine_working_set(prep)
	var/datum/bot_way/W = dish.way
	var/first = engine_resolve_way(W, 1, working, prep, BOT_ENGINE_DEPTH, list(W.product), memo)
	if(isnull(first))
		return null
	if(first == BOT_ENGINE_HAVE)
		return make_action_for(W)
	return first

/// The name of a type, as it reads in the game.
/proc/bot_cook_name_of(path)
	var/atom/A = path
	return ispath(path, /atom) ? initial(A.name) : "[path]"

/// A reagent's name by type, for the log.
/proc/bot_cook_reagent_name(path)
	var/datum/reagent/R = path
	return initial(R.name)

/// The kinds of way the cook can do so far.
GLOBAL_LIST_INIT(bot_engine_kinds, list(BOT_WAY_CRAFT, BOT_WAY_MICROWAVE, BOT_WAY_PROCESS, BOT_WAY_SLICE, BOT_WAY_ROLL, BOT_WAY_MIX, BOT_WAY_GRIND))

// ---------------------------------------------------------------------------------------------
// One dish, start to finish
// ---------------------------------------------------------------------------------------------

/// What serve_dishes (goals/cook.dm) reads of a goal's recipe: a name for the log line.
/datum/bot_recipe/engine

/// Cooking a dish from the cookbook: the driver step works out the next errand from what's there, and sends the cook on it (a fetch, a
/// buy, a fill at the sink, the microwave, the prep table) until the dish is made; then it goes over to the serving counter.
/datum/bot_goal/cook_dish/cook_recipe
	exclusive = FALSE
	var/datum/bot_dish/dish
	/// The table the ingredients are laid out on
	var/obj/structure/table/prep
	/// The order this dish is for, if somebody asked for it.
	var/datum/bot_request/order
	/// It's for a Cargo bounty: taken round to Cargo's desk, not put out on the counter (bounty_wanted()).
	var/for_bounty = FALSE

/datum/bot_goal/cook_dish/cook_recipe/New(datum/bot_dish/dish)
	var/datum/bot_recipe/engine/R = new
	R.name = lowertext(dish.name)
	R.ingredient = dish.result
	..(R)
	src.dish = dish
	doing = "making [R.name]"

/datum/bot_goal/cook_dish/cook_recipe/resolve_target(datum/bot_brain/bot)
	counter = bot.find_serving_table()
	prep = bot.find_prep_table()
	bot.engine_serving_ref = WEAKREF(counter)
	bot.engine_prep_ref = WEAKREF(prep)
	target = (counter && prep) ? counter : null

/datum/bot_goal/cook_dish/cook_recipe/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/cook/S = new
	for_bounty = bounty_wanted()
	if(for_bounty) //made and kept in hand, for Cargo's desk (on_success())
		S.steps = list(new /datum/bot_step/cook_drive(), new /datum/bot_step/paced/lay_leftovers_down())
		return list(S)
	var/datum/bot_step/move_to/to_counter = new
	to_counter.step_target = bot.kitchen_side_spot(counter) || counter //the kitchen's side of the counter, not the bar's
	S.steps = list(new /datum/bot_step/cook_drive(), new /datum/bot_step/paced/lay_leftovers_down(), to_counter, new /datum/bot_step/paced/serve_dishes())
	return list(S)

/// Cargo's put this order in for a bounty (goals/job_extras.dm: "Cook, can we get some birthday cake for a Cargo bounty, please? ... Drop it by
/// the Cargo desk."): the board's bounty, asked of the Kitchen, wants this dish. It went out on the kitchen's counter, "for Ash, on the
/// counter", where the crew help themselves, and only the bounty-help duty would have carried it round, if it got there first.
/datum/bot_goal/cook_dish/cook_recipe/proc/bounty_wanted()
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	if(!order || !plan || plan.ask_label != "Kitchen" || plan.left() <= 0 || !plan.bounty?.wanted_types)
		return FALSE
	// Asked by Cargo: somebody else ordering the same dish while the bounty's up gets theirs on the counter
	var/mob/living/who = order.caller_ref?.resolve()
	if(!(who?.mind?.assigned_role in list("Cargo Technician", "Quartermaster")))
		return FALSE
	return !!plan.bounty.wanted_types[dish.result]

/datum/bot_goal/cook_dish/cook_recipe/on_success(datum/bot_brain/bot)
	if(for_bounty)
		var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
		var/obj/item/made
		for(var/obj/item/D in dishes)
			if(!QDELETED(D) && bot.is_carried(D) && plan?.bounty?.applies_to(D))
				made = D
				break
		if(made)
			bot.engine_dish_made(dish)
			LAZYREMOVE(bot.food_orders, order)
			bot.bounty_carrying = WEAKREF(made) //goals/job_extras.dm: what it's bringing round
			var/line = "[capitalize(lowertext(dish.name))] for the bounty - bringing it round to Cargo."
			bot_say(bot.owner, bot_radio_prefix(order.radio_freq) + line)
			bot_log(bot, "said \"[line]\"")
			bot_tally("bounty dishes taken to Cargo")
			bot.continue_bounty_work()
			return
	bot.engine_dish_made(dish)
	if(order)
		LAZYREMOVE(bot.food_orders, order)
		var/mob/living/who = order.caller_ref?.resolve()
		// Asked for from somewhere else: taken over to them (goals/assistant_lathe.dm deliver_item), as the bar does drinks
		var/obj/item/made_dish
		for(var/obj/item/D in (dishes || list()) + (served_out || list())) //on the counter by now, and off the first list
			if(!QDELETED(D))
				made_dish = D
				break
		if(ishuman(who) && made_dish && who.z == bot.owner.z && !bot.in_kitchen(who) && get_dist(who, bot.owner) > 12)
			var/line = "[capitalize(lowertext(dish.name))] for [who.first_name()] - I'll bring it over."
			bot_say(bot.owner, bot_radio_prefix(order.radio_freq) + line)
			bot_log(bot, "said \"[line]\"")
			bot_set_aside(made_dish, who) //bot_loans.dm: nobody else's meal on the way
			bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_deliver_item), made_dish, who))
			return ..()
		if(ishuman(who))
			var/mob/living/carbon/human/customer = who
			customer.bot_brain?.order_ready(bot.owner, made_dish) //bot_loans.dm
		if(who)
			var/line = "[capitalize(lowertext(dish.name))] for [who.first_name()], on the counter."
			bot_say(bot.owner, bot_radio_prefix(order.radio_freq) + line)
			bot_log(bot, "said \"[line]\"")
	..()

/// An order it couldn't fill is tried again, but not over and over, nor at once: something else first (engine_order_retry_at).
/datum/bot_goal/cook_dish/cook_recipe/on_give_up(datum/bot_brain/bot)
	bot.engine_dish_failed(dish)
	if(order)
		bot.engine_order_retry_at = world.time + BOT_ENGINE_ORDER_RETRY
	if(order && ++order.failures >= 3)
		LAZYREMOVE(bot.food_orders, order)
		var/mob/living/carbon/human/who = order.caller_ref?.resolve()
		if(istype(who) && who.bot_brain)
			who.bot_brain.order_off(bot.owner, "the cook couldn't make it") //bot_loans.dm: it finds something else
		if(who && who.stat == CONSCIOUS)
			bot.say_after_typing(bot_radio_prefix(order.radio_freq) + pick("Sorry, [who.first_name()] - couldn't get that made just now.", "No luck with that order, sorry."))

/// The driver: each time it's run it works out what's next from what's there and sends the cook on that errand.
/datum/bot_step/cook_drive
	/// Times it has waited for a machine somebody else is using (three seconds each).
	var/waited = 0
	/// Errands done for this dish: BOT_ENGINE_MAX_ERRANDS at most.
	var/errands = 0
	/// Times in a row the next action came out the same with nothing changed: it's not getting anywhere.
	var/same_in_a_row = 0
	/// What the last look at the next action and the state of things said (to tell that).
	var/last_sig
	/// Its bag's been cleared out for this dish already (below).
	var/cleared_bag = FALSE

/datum/bot_step/cook_drive/execute(datum/bot_brain/bot)
	var/datum/bot_goal/cook_dish/cook_recipe/G = bot.current_goal
	if(!istype(G) || !G.dish || QDELETED(G.prep))
		return GOAL_STEP_FAIL
	if(length(G.dishes))
		return GOAL_STEP_SUCCESS //made, and in hand
	if(errands >= BOT_ENGINE_MAX_ERRANDS)
		bot_log(bot, "[G.dish.name]: that's more errands than it's worth - giving it up")
		return GOAL_STEP_FAIL
	var/datum/bot_cook_action/A = bot.engine_next_action(G.dish, G.prep)
	if(!A)
		bot_log(bot, "can't see how to make [G.dish.name]: no [bot.engine_missing || "way"] to be had")
		return GOAL_STEP_FAIL
	// The machine it wants is in use by somebody else: it waits its turn, as a person does, for a minute or two
	if(A.kind == "make" && A.way.machine_type && !bot.engine_free_machine(A.way.machine_type) && !bot.unblock_own_kitchen_machine(A.way.machine_type)) //goals/cook.dm
		if(++waited > 40)
			bot_log(bot, "[G.dish.name]: the [bot_cook_name_of(A.way.machine_type)] hasn't come free - giving it up")
			return GOAL_STEP_FAIL
		if(waited == 1)
			bot_log(bot, "[G.dish.name]: waiting for the [bot_cook_name_of(A.way.machine_type)]")
		addtimer(CALLBACK(src, PROC_REF(retry), bot, G), 3 SECONDS)
		return GOAL_STEP_PENDING
	var/sig = "[A.kind]|[A.desc]|[length(bot.owner.GetAllContents())]|[length(G.prep.loc.contents)]"
	same_in_a_row = (sig == last_sig) ? same_in_a_row + 1 : 0
	last_sig = sig
	if(same_in_a_row >= 2)
		bot_log(bot, "[G.dish.name]: [A.desc] isn't getting anywhere - giving it up")
		// Nor any other dish that wants it made that way, for a while: a cook whose grinder wouldn't make butter gave up Pig in a Blanket on
		// it, went straight on to Butter Biscuit and gave that up on the same butter twice in three seconds (Bot Shift blockers13 run10,
		// Sasha Brennan; bm5_ev1 run8 Charlie Vasquez the same).
		if(A.way)
			LAZYSET(bot.engine_ways_resting, A.way, world.time + 5 MINUTES)
		return GOAL_STEP_FAIL
	// Both hands full and no room on it for the next thing: the bag's cleared of what it doesn't need first (goals/clear_bag.dm), the dish's
	// own things staying, so what's fetched next has somewhere to go. Each fetch used to set the last thing down "for a moment" by the
	// fridge, out of the dish's reach (its hands, its bag and the prep table): fetched again, the next set down for it, round and round,
	// till the dish was given up for errands (batch bm3_pairD, 2026-11-28: 33 times). Laying the dish's things on the prep table instead
	// broke the machine recipes, which count only what's carried (77ed572a, reverted). What filled a cook's bag was a toolbelt, tools, fire
	// extinguishers and drinks (batches bm3_janA/B and pairQ/R).
	if(!cleared_bag && (A.kind == "fetch" || A.kind == "vend") && !bot.room_to_carry(null))
		cleared_bag = TRUE
		var/datum/bot_goal/clear_bag/out = bot.clear_bag_goal()
		if(out)
			errands++
			bot_log(bot, "[G.dish.name]: no room on me - clearing out my bag first")
			if(bot.suspend_goal_for(out))
				return GOAL_STEP_PENDING
	// Still no hand free and no room on it, and what's in its hands is the dish's own parts (a craft's: the crafting menu uses whatever is
	// laid out on the prep table): down on the table with them, and the next trip for the rest, as a person with two hands and four
	// things to bring does. With nothing for it the plan fetched the next thing, which set one of the others down for a moment, which the
	// plan then fetched again: a bowl, a carrot and an ear of corn round and round at the shelf, forty errands to a dish, the dish given
	// up and the next one the same (batch bm5_ev1: run8 Charlie Vasquez, "Vegetable soup", the bowl 40 times in five minutes, and 27
	// times each for the soy milk, the glass, the tomato and the soybeans; run10 Kai Lindqvist, run1 Quinn Larsen and others).
	if((A.kind == "fetch" || A.kind == "vend") && G.dish.way?.kind == BOT_WAY_CRAFT && !bot.hand_free_for_pickup() && !bot.room_to_carry(null) && length(bot.held_dish_parts(G.dish)))
		errands++
		bot_log(bot, "[G.dish.name]: hands full - laying [english_list(bot.held_dish_parts(G.dish))] out on the prep table")
		var/datum/bot_goal/fetch_ingredient/kitchen_task/lay = new(new /datum/bot_cook_action("lay", "lay the parts out on the prep table"), G)
		bot.goal_suspend_count = 0
		if(bot.suspend_goal_for(lay))
			return GOAL_STEP_PENDING
	// The same for a step on the way that's made at the prep table, under a dish a machine finishes: dough for the microwave's bread is flour
	// and water poured into a glass, three containers for two hands. Each fetch set one of the others down at the shelf, the plan fetched that
	// one next, and round it went: watch3 run12 Kai Lindqvist gave up 14 dishes with dough or cake batter in them for errands in half an hour,
	// "setting the flour sack down for a moment" 103 times. What's held for the mix goes down on the table, where the mix counts it.
	var/datum/bot_way/at_table = A.for_way
	if((A.kind == "fetch" || A.kind == "vend") && at_table && !at_table.machine_type && !bot.hand_free_for_pickup() && !bot.room_to_carry(null))
		var/list/parts = bot.held_way_parts(at_table)
		if(length(parts))
			errands++
			bot_log(bot, "[G.dish.name]: hands full - laying [english_list(parts)] out on the prep table for the [bot_cook_name_of(at_table.product)]")
			var/datum/bot_cook_action/lay_parts = new("lay", "lay the parts out on the prep table")
			lay_parts.for_way = at_table
			var/datum/bot_goal/fetch_ingredient/kitchen_task/lay = new(lay_parts, G)
			bot.goal_suspend_count = 0
			if(bot.suspend_goal_for(lay))
				return GOAL_STEP_PENDING
	errands++
	bot_log(bot, "[G.dish.name]: [A.desc]")
	var/datum/bot_goal/fetch_ingredient/kitchen_task/T = new(A, G)
	bot.goal_suspend_count = 0 //a dish is a lot of errands, and each of them is progress
	if(!bot.suspend_goal_for(T))
		bot_log(bot, "[G.dish.name]: nowhere to go for '[A.desc]'")
		return GOAL_STEP_FAIL
	return GOAL_STEP_PENDING

/// The salt, the flour sack and the knife it took out for the dish go down on the prep table, where the next dish finds them, and not into the
/// bag to stay there for the shift.
/datum/bot_step/paced/lay_leftovers_down
	max_clicks = 14
	optional = TRUE
	/// The dish goal that holds the leftovers.
	var/datum/bot_goal/cook_dish/cook_recipe/G

/datum/bot_step/paced/lay_leftovers_down/start(datum/bot_brain/bot)
	G = bot.current_goal
	return istype(G) && !QDELETED(G.prep) && bot.owner.Adjacent(G.prep)

/datum/bot_step/paced/lay_leftovers_down/do_click(datum/bot_brain/bot)
	if(!istype(G) || QDELETED(G.prep) || !bot.owner.Adjacent(G.prep))
		return FALSE
	for(var/obj/item/I in bot.owner.GetAllContents())
		if(I in G.dishes)
			continue
		if(!kitchen_stuff(I) || !bot.is_carried_deep(I))
			continue
		// Not what's in a pocket (its own lunch), and what's in a box goes down with the box, not piece by piece
		if(I.loc == bot.owner && !(I in bot.owner.held_items))
			continue
		if(istype(I.loc, /obj/item/storage/fancy))
			continue
		// Out of the bag only with a hand free. With both full, taking one out set the borsch down by the prep table, and the cook got to
		// the counter with nothing to serve (Bot Shift n1213a run6, Remy Thackeray).
		if(!(I in bot.owner.held_items) && !length(bot.owner.get_empty_held_indexes()))
			continue
		return bot.use_tool_on(I, G.prep) && I.loc == G.prep.loc
	return FALSE

/// What a cook takes out for a dish: food, a condiment, a glass or a bowl, a knife or a rolling pin, a box of eggs. Not a drink it's having.
/datum/bot_step/paced/lay_leftovers_down/proc/kitchen_stuff(obj/item/I)
	if(istype(I, /obj/item/reagent_containers/food/drinks) && !istype(I, /obj/item/reagent_containers/food/drinks/drinkingglass))
		return FALSE
	return istype(I, /obj/item/reagent_containers/food) || istype(I, /obj/item/reagent_containers/glass/bowl) || istype(I, /obj/item/kitchen) || istype(I, /obj/item/storage/fancy/egg_box)

/// Looks again at what's next after a wait (a machine busy): the timer's call.
/datum/bot_step/cook_drive/proc/retry(datum/bot_brain/bot, datum/bot_goal/G)
	if(QDELETED(bot) || QDELETED(bot.owner) || bot.current_goal != G || !bot.on_this_step(src))
		return
	var/result = execute(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

// ---------------------------------------------------------------------------------------------
// The errands
// ---------------------------------------------------------------------------------------------

/// One errand toward a dish: where to go and what to do there, by what the action is.
/datum/bot_goal/fetch_ingredient/kitchen_task
	var/datum/bot_cook_action/action
	var/datum/bot_goal/cook_dish/cook_recipe/dish_goal

/datum/bot_goal/fetch_ingredient/kitchen_task/New(datum/bot_cook_action/action, datum/bot_goal/cook_dish/cook_recipe/dish_goal)
	..(action.item_type, action.source?.where)
	src.action = action
	src.dish_goal = dish_goal
	doing = "cooking: [action.desc]"

/// A machine that wouldn't take what was put in it is most likely in use by the other cook: not that one for a few seconds, and not for three minutes
/// as a failed fetch writes a fridge off.
/datum/bot_goal/fetch_ingredient/kitchen_task/on_give_up(datum/bot_brain/bot)
	if(target && istype(target, /obj/machinery))
		LAZYSET(bot.kitchen_blocked, target, world.time + 15 SECONDS)
		return
	..()

/datum/bot_goal/fetch_ingredient/kitchen_task/resolve_target(datum/bot_brain/bot)
	target = null
	switch(action.kind)
		if("fetch", "vend", "water")
			var/atom/where = action.source?.where
			if(where && !QDELETED(where))
				target = where
		if("make")
			var/datum/bot_way/W = action.way
			if(W.machine_type)
				target = bot.engine_free_machine(W.machine_type)
				exclusive = TRUE
			else
				target = QDELETED(dish_goal.prep) ? null : dish_goal.prep
		if("lay")
			target = QDELETED(dish_goal.prep) ? null : dish_goal.prep

/datum/bot_goal/fetch_ingredient/kitchen_task/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/cook/S = new
	switch(action.kind)
		if("fetch")
			S.steps = list(bot.kitchen_move_to(target), new /datum/bot_step/take_ingredient/kitchen())
		if("vend")
			S.steps = list(bot.kitchen_move_to(target), new /datum/bot_step/paced/vend_products(list(action.source.product)))
		if("water")
			S.steps = list(bot.kitchen_move_to(target), new /datum/bot_step/paced/kt_fill())
		if("lay")
			S.steps = list(bot.kitchen_move_to(target), new /datum/bot_step/paced/kt_lay())
		if("make")
			S.steps = list(bot.kitchen_move_to(target), action.way.kind == BOT_WAY_GRIND ? new /datum/bot_step/paced/kt_grinder() : (action.way.machine_type ? new /datum/bot_step/paced/kt_machine() : new /datum/bot_step/paced/kt_table()))
	return list(S)

/// At the source: the legacy step (goals/cook.dm) except at the smartfridge, where it takes what the dish wants and not just a batch of three: a
/// pizza with four mushrooms is four. The same button, pressed once per item (smartfridge/ui_act()).
/datum/bot_step/take_ingredient/kitchen/execute(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	var/obj/machinery/smartfridge/fridge = G?.target
	if(!istype(G) || !istype(fridge))
		return ..()
	if(QDELETED(fridge) || !bot.owner.Adjacent(fridge))
		return GOAL_STEP_FAIL
	var/want = clamp(G.action.count, 1, 12)
	var/taken = 0
	while(taken < want)
		var/obj/item/I = locate(G.ingredient_type) in fridge
		if(!I)
			break
		bot.human_pause(fridge)
		if(QDELETED(fridge) || QDELETED(I) || I.loc != fridge || !bot.owner.Adjacent(fridge))
			break
		if(taken && !bot.has_room_for(I)) //goals/tend_hydroponics.dm: nowhere to put another
			break
		var/held_before = bot.held_item_count()
		bot.make_hand_free()
		if(bot.held_item_count() < held_before)
			bot.hand_beat()
			if(QDELETED(fridge) || QDELETED(I) || I.loc != fridge || !bot.owner.Adjacent(fridge))
				break
		bot.owner.face_atom(fridge)
		bot.telemetry_ui_action(fridge, "release [I.name]")
		if(!bot.owner.put_in_hands(I))
			break
		fridge.update_icon()
		if(bot.beat_after_taking(I)) //bot_human.dm: in the hand a beat before it goes in the bag
			bot.put_away(I, allow_equip = FALSE)
		taken++
	if(taken)
		bot_log(bot, "took [taken] [bot_cook_name_of(G.ingredient_type)] out of [fridge]")
	return taken ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// What's laid out on the prep table.
/datum/bot_brain/proc/engine_table_items(obj/structure/table/prep)
	. = list()
	for(var/obj/item/I in prep.loc)
		. += I

/// The dish's own parts it's holding (types the dish's recipe takes), to lay out on the prep table. Not a bowl, glass or bottle: those are filled
/// at the sink or poured from (kt_fill, kt_table), and stay in hand till then.
/datum/bot_brain/proc/held_dish_parts(datum/bot_dish/dish)
	. = list()
	for(var/obj/item/I in owner.held_items)
		if(istype(I, /obj/item/reagent_containers) && !istype(I, /obj/item/reagent_containers/food/snacks))
			continue
		for(var/part_type in dish.items)
			if(istype(I, part_type))
				. += I
				break

/// What it's holding that a way made at the prep table uses: one of its items or tools, or a container with one of its fluids in it.
/datum/bot_brain/proc/held_way_parts(datum/bot_way/W)
	. = list()
	for(var/obj/item/I in owner.held_items)
		var/part = FALSE
		for(var/part_type in W.items)
			if(istype(I, part_type))
				part = TRUE
				break
		for(var/tool in W.tools)
			if(!part && ispath(tool) && istype(I, tool))
				part = TRUE
		if(!part && istype(I, /obj/item/reagent_containers) && I.reagents)
			for(var/fluid in W.fluids + W.catalysts)
				if(bot_engine_count_fluid(list(I), fluid))
					part = TRUE
					break
		if(part)
			. += I

/// Lays what it's holding of the dish's parts down on the prep table, a click each (table/attackby() sets an item down on it).
/datum/bot_step/paced/kt_lay
	max_clicks = 4
	var/obj/structure/table/table
	/// Parts laid down.
	var/laid = 0

/datum/bot_step/paced/kt_lay/start(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	table = istype(G) ? G.target : null
	laid = 0
	return istype(table) && !QDELETED(table) && bot.owner.Adjacent(table)

/datum/bot_step/paced/kt_lay/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	if(!istype(G) || QDELETED(table) || !bot.owner.Adjacent(table))
		return FALSE
	var/datum/bot_way/W = G.action?.for_way
	for(var/obj/item/I as anything in (W ? bot.held_way_parts(W) : bot.held_dish_parts(G.dish_goal.dish)))
		if(!bot.use_tool_on(I, table) || bot.is_carried(I))
			return FALSE
		laid++
		return TRUE
	return FALSE

/datum/bot_step/paced/kt_lay/finish(datum/bot_brain/bot)
	table = null
	return laid ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Fills a glass or a bowl from the sink, a scoop a click, until there's what's wanted in it.
/datum/bot_step/paced/kt_fill
	max_clicks = 24
	var/obj/item/reagent_containers/vessel
	/// What was in it at the last click, to see a click that added nothing (the tap's dry).
	var/last_volume = -1

/datum/bot_step/paced/kt_fill/start(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	if(!istype(G))
		return FALSE
	vessel = bot.engine_vessel(bot.owner.GetAllContents())
	last_volume = -1
	return vessel && !QDELETED(G.target) && bot.owner.Adjacent(G.target)

/datum/bot_step/paced/kt_fill/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	if(!istype(G) || QDELETED(vessel) || vessel.reagents.total_volume >= G.action.volume || vessel.reagents.holder_full())
		return FALSE
	if(vessel.reagents.total_volume == last_volume)
		return FALSE //the sink isn't giving any
	last_volume = vessel.reagents.total_volume
	if(clicks == 0)
		bot_log(bot, "filling [vessel] at [G.target]")
	return bot.use_tool_on(vessel, G.target)

/datum/bot_step/paced/kt_fill/finish(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	var/ok = istype(G) && !QDELETED(vessel) && vessel.reagents.total_volume >= min(G.action.volume, vessel.reagents.maximum_volume)
	vessel = null
	return ok ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// The microwave and the food processor: what's wanted in, one at a time, run, and what comes out taken. The same buttons as
/// goals/cook.dm's batches (microwave/attackby(), AltClick(); processor/attackby(), interact()), for any input a way has.
/datum/bot_step/paced/kt_machine
	max_clicks = 50
	var/obj/machinery/machine
	var/datum/bot_way/way
	var/input_type
	var/loaded = 0
	var/want = 1
	var/started = FALSE
	/// Clicks spent waiting for it to finish.
	var/waited = 0
	var/taken = 0
	/// What was lying on the machine's tile before, so only what came out of it is picked up.
	var/list/before_food

/datum/bot_step/paced/kt_machine/start(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	if(!istype(G) || !G.action?.way)
		return FALSE
	machine = G.target
	way = G.action.way
	input_type = way.items[1]
	want = clamp(G.action.count, 1, 10)
	loaded = 0
	started = FALSE
	waited = 0
	taken = 0
	before_food = list()
	if(!istype(machine) || QDELETED(machine) || !bot.owner.Adjacent(machine))
		return FALSE
	for(var/obj/item/reagent_containers/food/snacks/F in get_turf(machine))
		before_food += F
	return TRUE

/// Whether the machine's still working (the same as run_kitchen_machine's).
/datum/bot_step/paced/kt_machine/proc/still_running()
	var/obj/machinery/microwave/W = machine
	if(istype(W))
		return W.operating
	var/obj/machinery/processor/P = machine
	return istype(P) && P.processing

/datum/bot_step/paced/kt_machine/do_click(datum/bot_brain/bot)
	if(QDELETED(machine))
		return FALSE
	if(!bot.owner.Adjacent(machine))
		return bot.step_back_to_machine(src, machine) //goals/cook.dm
	if(!started)
		var/list/ingredients = bot.carried_ingredients(input_type)
		if(length(ingredients) && loaded < want)
			var/obj/item/I = ingredients[1]
			if(!loaded)
				bot_log(bot, "loading [machine] for [bot_cook_name_of(way.product)]")
			if(!bot.use_tool_on(I, machine) || bot.is_carried(I))
				return bot.step_back_to_machine(src, machine) //nudged off it in the click: back beside it; beside it, it wouldn't go in
			loaded++
			return TRUE
		if(!loaded)
			return FALSE
		started = TRUE
		bot.human_pause(machine)
		bot.owner.face_atom(machine)
		if(istype(machine, /obj/machinery/microwave))
			bot.telemetry_ui_action(machine, "start")
			machine.AltClick(bot.owner)
		else
			bot.use_atom(machine) //processor/interact(): runs it, and only returns once it's finished
		return TRUE
	if(still_running())
		waited++
		if(waited > 60)
			return FALSE
		wait_for = 10
		if(prob(30))
			bot.idle_fidget()
		return TRUE
	// Done: what's new on its tile is what came out
	for(var/obj/item/reagent_containers/food/snacks/F in get_turf(machine))
		if(F in before_food)
			continue
		if(!bot.is_edible_now(F) && !istype(F, way.product))
			continue
		if(bot.take_in_hand(F))
			before_food += F
			if(bot.beat_after_taking(F)) //bot_human.dm
				bot.put_away(F, allow_equip = FALSE)
			taken++
			return TRUE
	return FALSE

/datum/bot_step/paced/kt_machine/finish(datum/bot_brain/bot)
	machine = null
	return taken ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// The All-In-One Grinder, the way a player works it: the milk carton goes in as its beaker (the grinder's own beaker comes out into the hand),
/// the "mix" button's pressed, and when it's done the butter on the grinder's tile is taken, the carton comes out and the grinder's beaker goes back.
/datum/bot_step/paced/kt_grinder
	max_clicks = 40
	/// The grinder worked (its mix button makes butter and the like).
	var/obj/machinery/reagentgrinder/grinder
	/// The beaker it took out of the grinder to put the carton in, to put back after.
	var/obj/item/reagent_containers/old_beaker
	var/obj/item/reagent_containers/carton
	/// Where it is in the job: 0 the carton in, 1 the mix button, 2 the shaking, 3 the butter taken, 4 the carton out, 5 the grinder's beaker back.
	var/phase = 0
	/// Clicks spent waiting for it to finish.
	var/waited = 0
	var/taken = 0
	/// What was on the grinder's tile before.
	var/list/before_food

/datum/bot_step/paced/kt_grinder/start(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	grinder = G?.target
	phase = 0
	waited = 0
	taken = 0
	carton = null
	old_beaker = null
	before_food = list()
	if(!istype(grinder) || QDELETED(grinder) || !bot.owner.Adjacent(grinder))
		bot_log(bot, "butter: [istype(grinder) ? "can't reach [grinder] from here" : "no grinder"]")
		return FALSE
	for(var/obj/item/reagent_containers/food/snacks/F in get_turf(grinder))
		before_food += F
	return TRUE

/datum/bot_step/paced/kt_grinder/do_click(datum/bot_brain/bot)
	if(QDELETED(grinder) || !bot.owner.Adjacent(grinder))
		return FALSE
	switch(phase)
		if(0) //the carton with most milk in it goes in as the beaker
			if(grinder.operating)
				wait_for = 10
				return TRUE
			var/most = 0
			for(var/obj/item/reagent_containers/RC in bot.owner.GetAllContents())
				if(!RC.is_drainable() || istype(RC, /obj/item/reagent_containers/food/snacks) || !bot.is_carried_deep(RC))
					continue
				var/milk = bot_engine_count_fluid(list(RC), /datum/reagent/consumable/milk)
				if(milk >= MILK_TO_BUTTER_COEFF && milk > most)
					most = milk
					carton = RC
			if(!carton)
				var/list/seen = list()
				for(var/obj/item/reagent_containers/RC in bot.owner.GetAllContents())
					var/milk = bot_engine_count_fluid(list(RC), /datum/reagent/consumable/milk)
					if(milk)
						seen += "[RC] [milk]u[bot.is_carried_deep(RC) ? "" : " (out of reach)"][RC.is_drainable() ? "" : " (shut)"]"
				bot_log(bot, "butter: no carton with [MILK_TO_BUTTER_COEFF]u of milk on me[length(seen) ? " ([english_list(seen)])" : ""]")
				return FALSE
			old_beaker = grinder.beaker
			bot.make_hand_free()
			bot_log(bot, "putting [carton] into [grinder] for butter")
			if(!bot.use_tool_on(carton, grinder) || grinder.beaker != carton)
				bot_log(bot, "butter: [carton] didn't go into [grinder] (its beaker: [grinder.beaker || "none"])")
				return FALSE
			phase = 1
			return TRUE
		if(1) //the "mix" button
			bot.human_pause(grinder)
			bot.owner.face_atom(grinder)
			bot.telemetry_ui_action(grinder, "mix")
			grinder.mix(bot.owner)
			if(!grinder.operating)
				bot_log(bot, "butter: [grinder] didn't start mixing")
				return FALSE
			phase = 2
			return TRUE
		if(2) //it shakes for five seconds, and the butter is made as it stops
			if(grinder.operating || ++waited < 2)
				wait_for = 10
				return TRUE
			phase = 3
			return TRUE
		if(3) //what's new on its tile, taken
			for(var/obj/item/reagent_containers/food/snacks/F in get_turf(grinder))
				if(F in before_food)
					continue
				if(bot.take_in_hand(F))
					before_food += F
					if(bot.beat_after_taking(F)) //bot_human.dm
						bot.put_away(F, allow_equip = FALSE)
					taken++
					return TRUE
			phase = 4
			return TRUE
		if(4) //the carton comes out
			bot.telemetry_ui_action(grinder, "eject")
			grinder.eject(bot.owner)
			phase = 5
			return TRUE
		if(5) //and the grinder's own beaker goes back where it was
			phase = 6
			if(old_beaker && !QDELETED(old_beaker) && !grinder.beaker)
				bot.use_tool_on(old_beaker, grinder)
			return TRUE
		if(6)
			if(carton && !QDELETED(carton) && (carton in bot.owner.held_items))
				bot.put_away(carton, allow_equip = FALSE)
			return FALSE
	return FALSE

/datum/bot_step/paced/kt_grinder/finish(datum/bot_brain/bot)
	// Whatever happens it doesn't leave the carton in the grinder or its own beaker in a hand
	if(!QDELETED(grinder) && carton && !QDELETED(carton) && grinder.beaker == carton)
		grinder.eject(bot.owner)
		if(old_beaker && !QDELETED(old_beaker) && !grinder.beaker)
			bot.use_tool_on(old_beaker, grinder)
	grinder = null
	return taken ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// The prep table: the parts laid out on it, and the work done there - Make, a knife, a rolling pin, a pour.
/datum/bot_step/paced/kt_table
	max_clicks = 80
	var/datum/bot_way/way
	var/obj/structure/table/table
	/// How many of the product were about the table before, to see that the click added one.
	var/before = 0
	/// Whether the work (the Make click, a slice, a roll, a pour) has been done.
	var/done = FALSE
	/// Whether a craft came out right.
	var/made_ok = FALSE
	/// The glass a mix is made in, kept from the first pour to the last. Picked again at every click ("the first glass that's fit"), it was one
	/// glass and then the other as the pours moved them about the table: Bot Shift fin1205c run7, Elliot Mbeki's Sugar cookie, a glass of soy milk
	/// poured into a glass of flour and back 120 times (and fin1205b run 6 Jesse Okafor 81 and 44).
	var/obj/item/reagent_containers/mixer_glass
	/// How much of what the mix wants the mixer held at the last pour (each reagent counted up to what's wanted): a pour that adds nothing is
	/// pouring where it does no good, and three in a row end the try.
	var/mixed_at_last_pour = -1
	var/pours_getting_nowhere = 0

/datum/bot_step/paced/kt_table/start(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	if(!istype(G) || !G.action?.way)
		return FALSE
	way = G.action.way
	table = G.dish_goal.prep
	done = FALSE
	made_ok = FALSE
	mixer_glass = null
	mixed_at_last_pour = -1
	pours_getting_nowhere = 0
	if(QDELETED(table) || !bot.owner.Adjacent(table))
		return FALSE
	before = bot_engine_count_items(bot.engine_working_set(table), way.product)
	return TRUE

/// One of a kind of thing taken out of the bag and set down on the table, if there's one short there: the same click as a player's.
/datum/bot_step/paced/kt_table/proc/lay_out(datum/bot_brain/bot, path, count, list/blacklist)
	if(bot_engine_count_items(bot.engine_table_items(table), path, blacklist) >= count)
		return FALSE
	for(var/obj/item/I in bot.owner.GetAllContents())
		if(!istype(I, path) || (I.type in blacklist) || !bot.is_carried_deep(I))
			continue
		return bot.use_tool_on(I, table) && I.loc == table.loc
	return FALSE

/// A container of a reagent set down on the table, if there's not enough of it there already.
/datum/bot_step/paced/kt_table/proc/lay_out_fluid(datum/bot_brain/bot, reagent_path, volume)
	if(bot_engine_count_fluid(bot.engine_table_items(table), reagent_path) >= volume)
		return FALSE
	for(var/obj/item/reagent_containers/RC in bot.owner.GetAllContents())
		if(!RC.reagents || istype(RC, /obj/item/reagent_containers/food/snacks) || !RC.is_drainable() || !bot_engine_count_fluid(list(RC), reagent_path) || !bot.is_carried_deep(RC))
			continue
		return bot.use_tool_on(RC, table) && RC.loc == table.loc
	return FALSE

/// Whether an item is in the hands or the bag (or in a box in the bag), and not something worn.
/datum/bot_brain/proc/is_carried_deep(obj/item/I)
	if(I in owner.held_items)
		return TRUE
	var/atom/holder = I.loc
	while(holder && holder != owner && !isturf(holder))
		if(holder.loc == owner && !istype(holder, /obj/item/storage))
			return FALSE //inside something worn that isn't storage
		holder = holder.loc
	if(holder != owner)
		return FALSE
	return !(I in list(owner.wear_suit, owner.w_uniform, owner.head, owner.shoes, owner.gloves, owner.wear_mask, owner.glasses, owner.ears, owner.belt, owner.back, owner.wear_id))

/datum/bot_step/paced/kt_table/do_click(datum/bot_brain/bot)
	if(done || QDELETED(table) || !bot.owner.Adjacent(table))
		return FALSE
	switch(way.kind)
		if(BOT_WAY_CRAFT)
			return craft_click(bot)
		if(BOT_WAY_SLICE, BOT_WAY_ROLL)
			return cut_click(bot)
		if(BOT_WAY_MIX)
			return mix_click(bot)
	return FALSE

/// The crafting menu's Make for the way's recipe (construct_item()): the parts out of the bag, the table and its tools, laid out at
/// the cook's feet.
/datum/bot_step/paced/kt_table/proc/craft_click(datum/bot_brain/bot)
	var/datum/bot_goal/fetch_ingredient/kitchen_task/G = bot.current_goal
	var/datum/crafting_recipe/R = way.dish?.recipe
	var/datum/component/personal_crafting/menu = bot.owner.GetComponent(/datum/component/personal_crafting)
	if(!R || !menu || bot.owner.incapacitated())
		return FALSE
	for(var/path in way.items)
		if(lay_out(bot, path, way.items[path], way.blacklist))
			return TRUE
	for(var/reagent in way.fluids)
		if(lay_out_fluid(bot, reagent, way.fluids[reagent]))
			return TRUE
	for(var/reagent in way.catalysts)
		if(lay_out_fluid(bot, reagent, way.catalysts[reagent]))
			return TRUE
	bot.human_pause(table)
	bot_log(bot, "making [lowertext(R.name)]")
	var/failed = menu.construct_item(bot.owner, R) //waits out the recipe's time, as the menu does
	done = TRUE
	if(failed)
		var/list/seen = list()
		for(var/obj/item/I in menu.get_environment(bot.owner))
			seen += "[I]"
		bot_log(bot, "couldn't make [lowertext(R.name)][failed] (within reach: [jointext(seen, ", ")])")
		return FALSE
	menu.on_recipe_crafted(bot.owner, R)
	var/obj/item/made
	var/turf/floor = bot.owner.drop_location()
	for(var/obj/item/I in bot.owner.held_items + floor.contents)
		if(istype(I, R.result) && !QDELETED(I))
			made = I
			break
	if(!made)
		return FALSE
	if(!(made in bot.owner.held_items))
		bot.take_in_hand(made)
	made_ok = TRUE
	if(way == G.dish_goal.dish.way)
		LAZYADD(G.dish_goal.dishes, made) //the dish itself: carried to the counter
		bot_tally("cooked [lowertext(R.name)]")
	else
		bot.hand_beat() //it's out of the menu and into the hand: then it goes down on the table
		bot.use_tool_on(made, table) //a part for something else: left out on the table
	return TRUE

/// A knife or a rolling pin on a food lying on the table.
/datum/bot_step/paced/kt_table/proc/cut_click(datum/bot_brain/bot)
	var/path = way.items[1]
	var/obj/item/food = locate(path) in table.loc
	if(!food)
		if(lay_out(bot, path, 1, null))
			return TRUE
		return FALSE
	var/tool_type = way.tools[1]
	var/obj/item/tool = bot.find_carried_tool(tool_type) || (locate(tool_type) in table.loc)
	if(!tool)
		return FALSE
	bot_log(bot, "[way.kind == BOT_WAY_SLICE ? "slicing" : "rolling out"] [food]")
	bot.use_tool_on(tool, food)
	done = TRUE
	made_ok = TRUE
	return TRUE

/// Pours what the mix wants into one glass on the table, a click for each pour: the reaction (food_mixtures.dm) happens as the last of it goes in.
/datum/bot_step/paced/kt_table/proc/mix_click(datum/bot_brain/bot)
	// It's made as the last of it goes in, and used up what it was made of: more on the table than there was is the end of it
	if(bot_engine_count_items(bot.engine_working_set(table), way.product) > before)
		done = TRUE
		made_ok = TRUE
		return FALSE
	var/list/allowed = list()
	for(var/reagent in way.fluids)
		allowed += reagent
	for(var/reagent in way.catalysts)
		allowed += reagent
	var/list/wants = list()
	for(var/reagent in way.fluids)
		wants[reagent] = way.fluids[reagent]
	for(var/reagent in way.catalysts)
		wants[reagent] = max(wants[reagent], way.catalysts[reagent])
	// The one glass for the whole mix: the one it started in while that's still fit, else the fit glass on the table with the most of the mix in it already
	var/obj/item/reagent_containers/mixer = mixer_glass
	if(mixer && (QDELETED(mixer) || mixer.loc != table.loc || !bot_engine_glass_ok(mixer, allowed) || !mix_has_room(mixer, wants)))
		mixer = null
	if(!mixer)
		var/best_have = -1
		for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G in table.loc)
			if(!bot_engine_glass_ok(G, allowed) || !mix_has_room(G, wants))
				continue
			var/have = mixed_so_far(G, wants)
			if(have > best_have)
				mixer = G
				best_have = have
	if(!mixer)
		for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G in bot.owner.GetAllContents())
			if(bot_engine_glass_ok(G, allowed) && bot.is_carried_deep(G))
				return bot.use_tool_on(G, table) && G.loc == table.loc
		return FALSE
	mixer_glass = mixer
	if(mixer.reagents.holder_full())
		done = TRUE
		return FALSE
	for(var/reagent in wants)
		var/short = wants[reagent] - bot_engine_count_fluid(list(mixer), reagent)
		if(short <= 0)
			continue
		// A pour that added nothing to what the mix wants, three times running: it's pouring about, not mixing (a glass of everything poured
		// into a glass of everything moves a slice of the lot each way and the glass it's wanted in never has it)
		var/have = mixed_so_far(mixer, wants)
		if(mixed_at_last_pour >= 0)
			pours_getting_nowhere = have > mixed_at_last_pour ? 0 : pours_getting_nowhere + 1
			if(pours_getting_nowhere >= 3)
				bot_log(bot, "the pours aren't getting [mixer] any nearer to [way.dish?.name || "the mix"] - leaving it")
				done = TRUE
				return FALSE
		mixed_at_last_pour = have
		var/obj/item/reagent_containers/source = pour_source(bot, reagent, mixer, allowed)
		if(!source)
			bot_log(bot, "nothing to pour [bot_cook_reagent_name(reagent)] from")
			done = TRUE
			return FALSE
		bot.set_pour_amount(source, short)
		bot_log(bot, "pouring [source] into [mixer]")
		return bot.use_tool_on(source, mixer)
	done = TRUE
	made_ok = TRUE
	return TRUE

/// Whether a glass has room for the rest of the mix: what's still to go in it is no more than the space it has left. A glass left filled to
/// the brim with the rest of a dough took a drop of soy milk and was full, and the dish was given up (gym "filled to the brim").
/datum/bot_step/paced/kt_table/proc/mix_has_room(obj/item/reagent_containers/RC, list/wants)
	var/still_to_go = 0
	for(var/reagent in wants)
		still_to_go += max(0, wants[reagent] - bot_engine_count_fluid(list(RC), reagent))
	return RC.reagents.maximum_volume - RC.reagents.total_volume >= still_to_go

/// How much of what a mix wants is in a container, each reagent counted up to the amount wanted: how far on the mix is in it.
/datum/bot_step/paced/kt_table/proc/mixed_so_far(obj/item/reagent_containers/RC, list/wants)
	. = 0
	for(var/reagent in wants)
		. += min(wants[reagent], bot_engine_count_fluid(list(RC), reagent))

/// A container with some of a reagent in it, on the table or on the cook: not the glass being poured into, and nothing with anything in it
/// that the mix doesn't want (a glass of milk and soy milk poured in spoils the batter).
/datum/bot_step/paced/kt_table/proc/pour_source(datum/bot_brain/bot, reagent, obj/item/reagent_containers/mixer, list/allowed)
	for(var/obj/item/reagent_containers/RC in (table.loc.contents + bot.owner.GetAllContents()))
		if(RC == mixer || !RC.reagents || istype(RC, /obj/item/reagent_containers/food/snacks) || !RC.is_drainable() || !bot_engine_count_fluid(list(RC), reagent))
			continue
		if(!bot_engine_glass_ok(RC, allowed))
			continue
		if(!isturf(RC.loc) && !bot.is_carried_deep(RC))
			continue
		return RC
	return null

/// Turns a container's transfer amount to one that'll move what's wanted in a click or two, the way a player cycles it (attack_self()):
/// the smallest it has that's enough (else its biggest), if that's no more than three presses off.
/datum/bot_brain/proc/set_pour_amount(obj/item/reagent_containers/RC, wanted)
	var/list/amounts = RC.possible_transfer_amounts
	if(!length(amounts))
		return
	var/target_index = length(amounts)
	for(var/i in 1 to length(amounts))
		if(amounts[i] >= wanted)
			target_index = i
			break
	var/now_index = amounts.Find(RC.amount_per_transfer_from_this)
	if(!now_index || now_index == target_index)
		return
	var/presses = (target_index - now_index + length(amounts)) % length(amounts)
	if(presses > 3 || RC.amount_per_transfer_from_this >= amounts[target_index])
		return
	for(var/press in 1 to presses)
		if(!ready_in_hand(RC, TRUE))
			return
		human_pause(RC)
		RC.attack_self(owner)

/datum/bot_step/paced/kt_table/finish(datum/bot_brain/bot)
	var/ok = made_ok
	if(ok && way.kind != BOT_WAY_CRAFT)
		ok = bot_engine_count_items(bot.engine_working_set(table), way.product) > before
	way = null
	table = null
	mixer_glass = null
	return ok ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// What to cook
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// dish -> times this cook has made it this shift
	var/list/engine_made
	/// dish -> when it's worth trying again after it didn't come out
	var/list/engine_resting
	/// way -> when it's worth trying again after making something that way went nowhere (cook_drive): no dish is planned on it till then
	var/list/engine_ways_resting
	/// Until when an order isn't tried again: set when the cook gave one up (cook_recipe/on_give_up()). It makes what it would anyway meanwhile.
	var/engine_order_retry_at = 0

/// Notes a dish made, for the next pick: something it hasn't made yet is more interesting.
/datum/bot_brain/proc/engine_dish_made(datum/bot_dish/dish)
	LAZYSET(engine_made, dish, LAZYACCESS(engine_made, dish) + 1)
	engine_menu = null //worked out again for the next pick, with this one out and made: the menu kept for 25 seconds still weighed it as before, and a cook made Beans nine times running (Bot Shift ev1204 run10, Val Castillo)
	bot_log(src, "made [dish.name]")

/// Notes a dish that didn't come out: left alone ten minutes (engine_resting) for the menu.
/datum/bot_brain/proc/engine_dish_failed(datum/bot_dish/dish)
	LAZYSET(engine_resting, dish, world.time + 10 MINUTES)
	engine_menu = null //the menu kept for 25 seconds still had it: "can't see how to make Beans: no Ketchup" three times in a second (ev1204 run10)
	bot_log(src, "didn't manage [dish.name]")

/// The words people use for a kind of dish: what "a pizza" or "soup" asks for.
GLOBAL_LIST_INIT(bot_food_words, list(
	"burger" = CAT_BURGER, "pizza" = CAT_PIZZA, "soup" = CAT_SOUP, "stew" = CAT_SOUP, "cake" = CAT_CAKE, "pie" = CAT_PIE,
	"sandwich" = CAT_SANDWICH, "salad" = CAT_SALAD, "spaghetti" = CAT_SPAGHETTI, "pasta" = CAT_SPAGHETTI, "noodle" = CAT_SPAGHETTI,
	"bread" = CAT_BREAD, "toast" = CAT_BREAD, "egg" = CAT_EGG, "omelet" = CAT_EGG, "steak" = CAT_MEAT, "kebab" = CAT_MEAT,
	"cookie" = CAT_PASTRY, "donut" = CAT_PASTRY, "doughnut" = CAT_PASTRY, "pastry" = CAT_PASTRY, "muffin" = CAT_PASTRY, "pancake" = CAT_PASTRY,
	"taco" = CAT_MISCFOOD, "burrito" = CAT_MISCFOOD, "nacho" = CAT_MISCFOOD,
))

/// A line with everything that isn't a letter or a digit as one space, and a space at each end: words are found in it whole ("pie" is not in
/// "piece of paper").
/proc/bot_dish_line_words(lower_msg)
	var/static/regex/not_a_word = regex(@"[^a-z0-9]+", "g")
	return " [not_a_word.Replace(lower_msg, " ")] "

/// Whether a line has the word in it (or its plural).
/proc/bot_dish_line_has(padded_msg, word)
	return findtext(padded_msg, " [word] ") || findtext(padded_msg, " [word]s ") || findtext(padded_msg, " [word]es ")

/// A word as it may be written in a name or a list of kinds: itself, and without its plural.
/proc/bot_word_forms(word)
	. = list(word)
	if(length(word) > 3 && copytext(word, -1) == "s")
		. += copytext(word, 1, -1)
	if(length(word) > 4 && copytext(word, -2) == "es")
		. += copytext(word, 1, -2)

/// A dish named in a line (the longest name in it), or else a kind of dish ("a pizza"), or null. The line is read word by word against an index
/// built once (bot_dish_by_first_word), not matched against all the dishes: it runs for every line anybody says that has an order word in it.
/proc/bot_food_wanted(lower_msg)
	bot_cookbook_init()
	var/padded = bot_dish_line_words(lower_msg)
	var/list/spoken = splittext(trim(padded), " ")
	var/datum/bot_dish/best
	var/best_length = 0
	for(var/spoken_word in spoken)
		for(var/form in bot_word_forms(spoken_word))
			for(var/dish_words in GLOB.bot_dish_by_first_word[form])
				if(length(dish_words) > best_length && bot_dish_line_has(padded, dish_words))
					best = GLOB.bot_cookbook_words[dish_words]
					best_length = length(dish_words)
	if(best)
		return best
	for(var/spoken_word in spoken)
		for(var/form in bot_word_forms(spoken_word))
			if(form in GLOB.bot_food_words)
				return GLOB.bot_food_words[form]
	return null

/// "Can I get a burger?" said in the kitchen or to the cook: the cook says it's coming, makes that next, and says so when it's out.
/datum/bot_request_kind/food_order
	name = "food order"
	jobs = list("Cook")
	role_words = list("cook", "chef", "kitchen")
	ack_lines = list("Coming right up.", "On the counter in a minute.", "Sure thing.", "One moment.", "I'll get it started.")
	doing = "cooking an order"
	walks_there = FALSE
	needs_place = FALSE

/datum/bot_request_kind/food_order/matches(lower_msg, named, turf/near)
	if(!bot_text_has_any(lower_msg, GLOB.bot_order_words))
		return FALSE
	return !!bot_food_wanted(lower_msg) || bot_text_has_any(lower_msg, list("something to eat", "some food", "a bite", "a meal", "a snack", "hungry", "lunch", "dinner", "breakfast"))

/datum/bot_request_kind/food_order/read_details(datum/bot_request/R, lower_msg)
	R.detail = bot_food_wanted(lower_msg)

/datum/bot_request_kind/food_order/attend(datum/bot_brain/bot, datum/bot_request/R)
	LAZYADD(bot.food_orders, R)
	var/mob/living/carbon/human/who = R.caller_ref?.resolve()
	if(istype(who) && get_dist(who, bot.owner) > 12)
		who.bot_brain?.expect_order(bot.owner) //bot_loans.dm
	if(bot.state == BOT_STATE_WANDER)
		bot.continue_cook_round()

/datum/bot_brain
	/// What people have asked the cook for and not had yet, as the calls they came in (bot_request.detail is the dish, or a kind of dish).
	var/list/food_orders
	/// Which kind of dish is the special at what time (engine_special()): a different one for each cook.
	var/engine_special_offset = 0
	/// Crop -> when this cook last asked Botany for it
	var/list/engine_asked_botany
	/// When this one next asks a cook for something to eat
	var/next_food_ask = 0
	/// The menu the cook worked out, and when
	var/list/engine_menu
	/// When the menu was last worked out.
	var/engine_menu_time = -1
	/// A line about how the last menu came out, for the log.
	var/engine_menu_note

/// The next order worth cooking: asked for in the last few minutes, by somebody who's still about.
/datum/bot_brain/proc/next_food_order()
	while(length(food_orders))
		var/datum/bot_request/R = food_orders[1]
		var/mob/living/who = R.caller_ref?.resolve()
		if(world.time <= R.made + 8 MINUTES && who && who.stat != DEAD)
			return R
		food_orders -= R
	return null

/// The kind of dish this cook is on about this stretch of the shift: a different one every dozen minutes or so, and not the same for
/// every cook. The menu changes over the shift.
/datum/bot_brain/proc/engine_special()
	if(!engine_special_offset)
		engine_special_offset = rand(1, 50)
	var/static/list/kinds = list(CAT_BREAD, CAT_BURGER, CAT_CAKE, CAT_EGG, CAT_MEAT, CAT_MISCFOOD, CAT_PASTRY, CAT_PIE, CAT_PIZZA, CAT_SALAD, CAT_SANDWICH, CAT_SOUP, CAT_SPAGHETTI)
	return kinds[1 + (round(world.time / (12 MINUTES)) + engine_special_offset) % length(kinds)]

/// The dishes in the cookbook there's a way to from the kitchen's stock as it is now, with how keen the cook is on it. A cook thinks of a
/// couple of dozen dishes at a time, not all two hundred and thirty (and not so much as a tick of the server to do it in); asked for a kind
/// of dish it goes through every one of that kind.
/datum/bot_brain/proc/engine_menu_for(obj/structure/table/prep, category)
	if(!category && engine_menu && world.time < engine_menu_time + 25 SECONDS)
		return engine_menu
	bot_cookbook_init()
	var/list/menu = list()
	var/list/pool = list()
	for(var/datum/bot_dish/dish as anything in GLOB.bot_cookbook)
		if(!category || dish.subcategory == category)
			pool += dish
	if(!category)
		pool = shuffle(pool)
		if(length(pool) > BOT_ENGINE_THINKS_OF)
			pool.Cut(BOT_ENGINE_THINKS_OF + 1)
	var/list/memo = list()
	var/special = engine_special()
	var/list/on_counter = engine_dishes_out()
	var/skipped_resting = 0
	var/skipped_plain = 0
	var/skipped_no_way = 0
	for(var/datum/bot_dish/dish as anything in pool)
		if(LAZYACCESS(engine_resting, dish) > world.time)
			skipped_resting++
			continue
		if(!dish.nourishing)
			skipped_plain++
			continue
		if(!engine_next_action(dish, prep, memo))
			skipped_no_way++
			continue
		var/weight = 10
		weight /= 1 + 2 * (on_counter[dish.result] || 0) //not another when there's one out
		weight /= 1 + 0.5 * LAZYACCESS(engine_made, dish) //something it hasn't made yet is more interesting
		if(dish.subcategory == special)
			weight *= 3
		if(dish.effort <= 3)
			weight *= 1.5
		else if(dish.effort > 9)
			weight *= 0.4
		// Whole numbers: pickweight() draws rand(1, total), so a menu of one dish weighted 0.13 (out twice, made five times, a big one)
		// drew nothing and the cook started a goal for a null dish (mech_up2 run 12)
		menu[dish] = max(1, round(weight * 10))
	engine_menu_note = "[length(menu)] on the menu of [length(pool)] it thought of, [skipped_resting] resting, [skipped_plain] plain, [skipped_no_way] with no way"
	if(category)
		return menu
	// Not much it can make of what it thought of: if that's for want of the staples, Cargo's asked for a crate (once in twenty minutes)
	if(length(menu) * 4 < length(pool))
		engine_restock_call()
	engine_menu = menu
	engine_menu_time = world.time
	return engine_menu

/// Crops the kitchen has been short of for a dish somebody asked for: crop type -> when the cook last said so. Botany's trays are the
/// botanist's own to plant (goals/tend_hydroponics.dm pick_seed_to_plant() can read this).
GLOBAL_LIST_EMPTY(bot_kitchen_wants)

/// An order that can't be made for want of a crop: the cook says so to Botany over the radio, as a player would, once in ten minutes for the crop.
/datum/bot_brain/proc/engine_ask_botany(datum/bot_dish/dish, list/missing)
	for(var/path in missing)
		if(!ispath(path, /obj/item/reagent_containers/food/snacks/grown))
			continue
		var/last_asked = LAZYACCESS(engine_asked_botany, path)
		if(!isnull(last_asked) && world.time < last_asked + 10 MINUTES)
			return FALSE
		LAZYSET(engine_asked_botany, path, world.time)
		GLOB.bot_kitchen_wants[path] = world.time
		bot_log(src, "can't make [dish.name] for want of [bot_cook_name_of(path)] - asking Botany")
		say_after_typing(";Botany, is there any [lowertext(bot_cook_name_of(path))] going for the kitchen? Somebody's asked for [lowertext(dish.name)].")
		return TRUE
	return FALSE

/// When a cook last asked Cargo for a food crate, whichever cook it was: one ask does for the kitchen.
GLOBAL_VAR_INIT(bot_food_crate_asked, -1000000)

/// Out of the staples (flour, milk, eggs, meat) and nothing on the menu: a cook calls Cargo for a food crate over the radio, as a player would,
/// and Cargo's own order handling does the rest (goals/orders.dm, "cargo, can we get some food"). Once in twenty minutes for the kitchen.
/datum/bot_brain/proc/engine_restock_call()
	if(world.time < GLOB.bot_food_crate_asked + 20 MINUTES)
		return FALSE
	var/list/memo = list()
	var/short
	if(engine_stock_fluid(/datum/reagent/consumable/flour, memo) < 30)
		short = "flour"
	else if(engine_stock_fluid(/datum/reagent/consumable/milk, memo) < 50)
		short = "milk"
	else if(engine_stock_count(/obj/item/reagent_containers/food/snacks/egg, null, memo) < 3)
		short = "eggs"
	else if(engine_stock_count(/obj/item/reagent_containers/food/snacks/meat/slab, null, memo) < 2)
		short = "meat"
	if(!short)
		return FALSE
	GLOB.bot_food_crate_asked = world.time
	bot_log(src, "the kitchen's short of [short] and there's nothing to cook - asking Cargo for a food crate")
	say_after_typing(";Cargo, can we get some food please? The kitchen's out of [short].")
	return TRUE

// ---------------------------------------------------------------------------------------------
// The food crate
// ---------------------------------------------------------------------------------------------

/// A crate of food in Cargo's bay that nobody's brought in yet: the one the kitchen asked for (engine_restock_call()), or one Cargo ordered
/// on its own account (goals/cargo.dm orders a Food Crate among its staples).
/datum/bot_brain/proc/find_food_crate()
	var/obj/structure/closet/crate/best
	var/best_dist
	for(var/obj/structure/closet/crate/C as anything in bot_instances_of(/obj/structure/closet/crate))
		if(QDELETED(C) || !isturf(C.loc) || C.z != owner.z || findtext(C.name, "food crate") != 1 || taken_by_another(C) || LAZYACCESS(kitchen_blocked, C) > world.time)
			continue
		var/list/left_for_us = GLOB.bot_delivered_crates[C]
		var/at_our_door = length(left_for_us) && left_for_us[1] == "kitchen"
		if(!at_our_door && (gym_run ? get_area(C) != get_area(owner) : !istype(get_area(C), /area/quartermaster)))
			continue
		var/obj/structure/table/prep = find_prep_table()
		if(prep && get_dist(C, prep) <= 3)
			continue //it's in already
		var/dist = get_dist(owner, C)
		if(!best || dist < best_dist)
			best = C
			best_dist = dist
	return best

/// A clear tile in the kitchen beside the prep table, with no door next to it, to leave a crate on.
/datum/bot_brain/proc/kitchen_crate_spot()
	var/obj/structure/table/prep = find_prep_table()
	if(!prep)
		return null
	for(var/turf/open/T in get_adjacent_open_turfs(prep))
		if(!in_kitchen(T) || is_blocked_turf(T, TRUE))
			continue
		var/by_a_door = FALSE
		for(var/obj/machinery/door/D in range(1, T))
			by_a_door = TRUE
			break
		if(!by_a_door)
			return T
	return null

/// Cargo's crate pulled into the kitchen, to be opened there: the kitchen's own errand, as the delivery to a department's door is Cargo's
/// (bot_collabs.dm), with the same steps.
/datum/bot_goal/deliver_crate/to_kitchen
	doing = "bringing the food crate in from Cargo"

/datum/bot_goal/deliver_crate/to_kitchen/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null
		return
	doorstep = bot.kitchen_crate_spot()
	if(!doorstep || !bot.can_walk_lawfully_to(doorstep) || !bot.can_walk_lawfully_to(target))
		target = null

/datum/bot_goal/deliver_crate/to_kitchen/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/cook/S = new
	var/datum/bot_step/move_to/to_kitchen = new
	to_kitchen.step_target = doorstep
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/grab_crate(), to_kitchen, new /datum/bot_step/kitchen_crate_down())
	return list(S)

/datum/bot_goal/deliver_crate/to_kitchen/on_success(datum/bot_brain/bot)
	GLOB.bot_delivered_crates -= target //it's in: nobody's to collect it from the door
	bot_tally("food crates brought in")
	bot.continue_cook_round()

/datum/bot_goal/deliver_crate/to_kitchen/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(target)
		LAZYSET(bot.kitchen_blocked, target, world.time + 2 MINUTES)

/// Let go of it in the kitchen.
/datum/bot_step/kitchen_crate_down/execute(datum/bot_brain/bot)
	var/obj/structure/closet/crate/C = bot.current_goal?.target
	var/had_it = bot.owner.pulling == C
	bot.owner.stop_pulling()
	if(!had_it || QDELETED(C) || !bot.in_kitchen(C))
		return GOAL_STEP_FAIL
	bot_log(bot, "brought [C] into the kitchen")
	return GOAL_STEP_SUCCESS

/datum/bot_duty/cook_food_crate
	name = "bringing the food crate in"
	jobs = list("Cook")
	priority = 5
	interval_min = 300
	interval_max = 700

/datum/bot_duty/cook_food_crate/try_start(datum/bot_brain/bot)
	if((bot.state == BOT_STATE_GOAL && bot.current_goal) || bot.next_food_order())
		return FALSE
	var/obj/structure/closet/crate/C = bot.find_food_crate()
	if(!C)
		return FALSE
	// The bay's doors may not open for this ID: it doesn't set off for them. It asks Cargo, over the radio, to bring the crate up to the
	// kitchen's door (bot_collabs.dm ask_cargo_for(): a Cargo Technician takes it round, and says when it's there)
	if(!bot.can_walk_lawfully_to(C))
		// Brought up, not bought: ask_cargo_for() puts the crate on Cargo's list to order as well as down to go round, and a cargo
		// technician bought a second food crate for the one sat in the bay (Bot Shift night24b crew 80: 1000 credits, and the silver
		// Science asked for came up 41 short). The cook's own "we're out of food" order is another ask (next_food_order()).
		if(bot.ask_cargo_for(/datum/supply_pack/organic/food, "the food crate in the bay brought up", "kitchen", /obj/item/reagent_containers/food/condiment/flour))
			for(var/datum/bot_request/R as anything in GLOB.bot_cargo_requests.Copy())
				if(R.detail == /datum/supply_pack/organic/food && R.caller_ref?.resolve() == bot.owner)
					GLOB.bot_cargo_requests -= R
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/deliver_crate/to_kitchen(C))

/// Hungry, with a cook in sight and nothing out on the counter: it asks for something, the way a player at the hatch does, and the cook hears it as
/// an order (above). Whoever's hungry asks once in a couple of minutes. (goals/eat_and_drink.dm, have_meal)
/datum/bot_brain/proc/ask_the_cook()
	if(QDELETED(owner) || owner.stat != CONSCIOUS || world.time < next_food_ask)
		return FALSE
	var/mob/living/carbon/human/chef
	for(var/mob/living/carbon/human/H in view(7, owner))
		if(H != owner && H.stat == CONSCIOUS && H.mind?.assigned_role == "Cook" && H.bot_brain)
			chef = H
			break
	if(!chef)
		return FALSE
	next_food_ask = world.time + 2 MINUTES
	var/what = pick("a burger", "a pizza", "some soup", "a sandwich", "something to eat", "a bite to eat", "a slice of cake", "a pie")
	say_after_typing(pick("Can I get [what], [chef.first_name()]?", "[chef.first_name()], [what] please.", "Any chance of [what], [chef.first_name()]?"))
	var/datum/bot_request_kind/kind = locate(/datum/bot_request_kind/food_order) in GLOB.bot_request_kinds
	if(kind)
		var/datum/bot_request/R = bot_new_request(kind, owner, null, get_turf(owner))
		R.detail = bot_food_wanted(what)
		R.only_for = chef.bot_brain
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_offer_request), R), rand(10, 25))
	bot_tally("meals asked for")
	return TRUE

/// Dishes out on the kitchen's tables by what they are.
/datum/bot_brain/proc/engine_dishes_out()
	. = list()
	var/obj/structure/table/laid_out = engine_prep_table()
	if(laid_out == engine_serving_table())
		laid_out = null
	for(var/obj/item/reagent_containers/food/snacks/F in kitchen_census()) //goals/cook.dm
		if(!QDELETED(F) && isturf(F.loc) && is_edible_now(F) && (locate(/obj/structure/table) in F.loc) && !(laid_out && F.loc == laid_out.loc))
			.[F.type] = (.[F.type] || 0) + 1

/// What to cook next, as a goal: a dish somebody asked for, and failing that something the kitchen can make, chosen the way a cook does -
/// not what there's one of out already, and a bit of what it hasn't made lately. Null when there's nothing to make or nowhere to make it.
/datum/bot_brain/proc/engine_dish_goal(datum/bot_request/order)
	bot_cookbook_init()
	if(order && world.time < engine_order_retry_at)
		return null //it has only just given one up: not straight at the next, nor the same again; the order waits (it lapses after eight minutes)
	var/obj/structure/table/prep = find_prep_table()
	if(!prep || !find_serving_table())
		return null
	var/datum/bot_dish/dish
	if(order)
		var/list/memo = list()
		var/wanted = order.detail
		var/list/options = list()
		if(istype(wanted, /datum/bot_dish))
			if(engine_next_action(wanted, prep, memo))
				options[wanted] = 1
		else
			var/list/menu = engine_menu_for(prep, wanted)
			for(var/datum/bot_dish/D as anything in menu)
				options[D] = menu[D]
		if(!length(options))
			LAZYREMOVE(food_orders, order)
			var/mob/living/who = order.caller_ref?.resolve()
			if(istype(wanted, /datum/bot_dish))
				engine_next_action(wanted, prep, list()) //what's missing, for Botany
				engine_ask_botany(wanted, engine_missing_all)
			if(who && who.stat == CONSCIOUS)
				var/what = istype(wanted, /datum/bot_dish) ? lowertext("[wanted:name]") : (wanted ? "[lowertext(wanted)]" : "that") //"out of what chicken nugget takes", not "Chicken nugget" mid-sentence
				say_after_typing(bot_radio_prefix(order.radio_freq) + pick("Sorry [who.first_name()], we're out of what [what] takes.", "Can't do [what] just now, [who.first_name()] - nothing to make it with.", "No [what] today, sorry."))
			return null
		dish = pickweight(options)
	else
		var/list/menu = engine_menu_for(prep)
		if(!length(menu))
			return null
		dish = pickweight(menu)
	var/datum/bot_goal/cook_dish/cook_recipe/G = new(dish)
	G.order = order
	return G


#undef BOT_ENGINE_DEPTH
#undef BOT_ENGINE_THINKS_OF
#undef BOT_ENGINE_ORDER_RETRY
#undef BOT_ENGINE_MAX_ERRANDS
#undef BOT_ENGINE_HAVE
#undef BOT_WAY_MICROWAVE
#undef BOT_WAY_PROCESS
#undef BOT_WAY_ROLL
#undef BOT_WAY_SLICE
#undef BOT_WAY_MIX
#undef BOT_WAY_CRAFT
#undef BOT_WAY_GRIND
