// Clearing out a full bag. At the end of a shift 134 of 143 bots' bags were full (bot_shift.dm's "bag:" line, 2026-11-09), and with a
// full bag every new thing a bot picks up pushes another out of its hands onto the floor (set_down(), bot_items.dm): about sixteen
// thousand set-downs in twelve shifts. What filled them, past the survival box, the tools and the first-aid kit, was what a player
// clears out of theirs now and then: drinks bought and never drunk, cigarette butts, dead mice, the salt and pepper off a table,
// spare shoes, a second and third of the same tool.
//
// So now and then, with its bag nearly full and nothing much on, a bot takes the rubbish to the nearest bin and leaves the rest on the
// nearest table: the salt and pepper, a spare pair of shoes, an empty glass, a drink past the second, a second of a tool it has one
// of already. What it would miss stays: its ID and PDA, insulated gloves, one of each tool, a first-aid kit, a mask, its weapons.

/// Not again within this long of the last time it cleared its bag out.
#define BOT_BAG_CLEAR_REST (10 MINUTES)

/// What it does with something in its bag, if it's clearing it out: put it in the bin, or leave it on a table. Null keeps it.
#define BOT_BAG_BIN "bin"
#define BOT_BAG_TABLE "table"

/// Rubbish, whoever's bag it's in.
GLOBAL_LIST_INIT(bot_bag_rubbish, typecacheof(list(/obj/item/trash, /obj/item/cigbutt, /obj/item/paper/crumpled, /obj/item/grown/bananapeel,
	/obj/item/reagent_containers/food/snacks/deadmouse, /obj/item/reagent_containers/food/drinks/soda_cans)))

/// The bag it's wearing, if it's got one with storage.
/datum/bot_brain/proc/worn_bag()
	RETURN_TYPE(/obj/item/storage)
	var/obj/item/storage/pack = owner.get_item_by_slot(ITEM_SLOT_BACK)
	return istype(pack) && pack.GetComponent(/datum/component/storage) ? pack : null

/// Nearly full: no room left for something the size of a toolbox's worth of bits, or the last slot or two taken.
/datum/bot_brain/proc/bag_nearly_full()
	var/obj/item/storage/pack = worn_bag()
	if(!pack)
		return FALSE
	var/datum/component/storage/S = pack.GetComponent(/datum/component/storage)
	var/used = 0
	for(var/obj/item/I in pack.contents)
		used += I.w_class
	return used >= S.max_combined_w_class - WEIGHT_CLASS_NORMAL || length(pack.contents) >= S.max_items - 1

/// What's to come out of its bag: item -> BOT_BAG_BIN or BOT_BAG_TABLE.
/datum/bot_brain/proc/bag_clear_out()
	. = list()
	var/obj/item/storage/pack = worn_bag()
	if(!pack)
		return
	var/list/tools_seen = list()
	var/drinks = 0
	var/kits = 0
	var/botanist = work_role() == "Botanist"
	var/keeps_a_slip = uses_slips() //foundation/slips.dm: its peel is kept, not binned
	// What filled bags by the middle of a shift in batch bm3_pairD (2026-11-28), past what's above: empty beakers fetched brew after brew, grenade
	// casings, a second stack of the same cable, a bucket it went to Botany for, a botanist's third and fourth bottle of nutrient. With the bag
	// full, every pick-up set something down "for a moment": 3346 times in six shifts.
	var/medic = (work_role() in list("Chemist", "Medical Doctor", "Chief Medical Officer", "Paramedic", "Geneticist", "Virologist"))
	var/bucket_job = botanist || work_role() == "Janitor"
	var/empty_beakers = 0
	var/cases = 0
	var/buckets = 0
	var/nutrients = 0
	var/list/stacks_seen = list()
	// What else filled them by the end of a shift in batches bm3_janA/B (2026-11-28), most bags 21/21: a spare jumpsuit, labcoat or apron
	// it isn't wearing, a second fire extinguisher, toys and flowers picked up somewhere, the kitchen's flour and milk, a third and fourth
	// snack, and a medic's beakers with a drop left in them, five or seven at a time.
	var/cook = work_role() == "Cook"
	var/keeps_toys = (work_role() in list("Clown", "Mime"))
	var/extinguishers = 0
	var/snacks = 0
	for(var/obj/item/I in pack.contents)
		if(keeps_a_slip && istype(I, /obj/item/grown/bananapeel))
			keeps_a_slip = FALSE
			continue
		if(is_type_in_typecache(I, GLOB.bot_bag_rubbish))
			if(!istype(I, /obj/item/reagent_containers/food/drinks/soda_cans) || !I.reagents?.total_volume)
				.[I] = BOT_BAG_BIN
				continue
		if(istype(I, /obj/item/reagent_containers/food/condiment/saltshaker) || istype(I, /obj/item/reagent_containers/food/condiment/peppermill))
			.[I] = BOT_BAG_TABLE //they belong on a table
			continue
		if(!cook && work_role() != "Bartender" && istype(I, /obj/item/reagent_containers/food/condiment))
			.[I] = BOT_BAG_TABLE //flour, milk, enzyme: the kitchen's
			continue
		if(istype(I, /obj/item/clothing/under) || istype(I, /obj/item/clothing/suit/toggle/labcoat) || istype(I, /obj/item/clothing/suit/apron))
			.[I] = BOT_BAG_TABLE //spare clothes it isn't wearing; a suit worth having for an emergency (fire, space, radiation) stays
			continue
		if(istype(I, /obj/item/extinguisher))
			if(++extinguishers > 1)
				.[I] = BOT_BAG_TABLE
			continue
		if(!keeps_toys && istype(I, /obj/item/toy))
			.[I] = BOT_BAG_TABLE
			continue
		if(!botanist && istype(I, /obj/item/grown))
			.[I] = BOT_BAG_TABLE //a flower or a log, Botany's
			continue
		if(!cook && !botanist && istype(I, /obj/item/reagent_containers/food/snacks))
			if(++snacks > 2) //one for later and one for after: the rest it was never going to eat
				.[I] = BOT_BAG_TABLE
			continue
		if(istype(I, /obj/item/clothing/shoes))
			.[I] = BOT_BAG_TABLE //it's wearing a pair
			continue
		var/obj/item/clothing/gloves/G = I
		if(istype(G) && G.siemens_coefficient >= 1)
			.[I] = BOT_BAG_TABLE //insulated ones are worth keeping
			continue
		var/obj/item/reagent_containers/food/drinks/D = I
		if(istype(D))
			if(!D.reagents?.total_volume)
				.[I] = BOT_BAG_TABLE //an empty glass or cup: the bar's
			else if(++drinks > 2)
				.[I] = BOT_BAG_TABLE
			continue
		if(istype(I, /obj/item/storage/firstaid))
			if(++kits > 1)
				.[I] = BOT_BAG_TABLE
			continue
		// Beakers with something in them stay: a brew, or somebody's order
		if(istype(I, /obj/item/reagent_containers/glass/beaker))
			// A drop left in it is as good as empty: no brew or order is a few units, and a medic fetched a clean one every time (find_empty_beaker())
			if(I.reagents?.total_volume < 5 && ++empty_beakers > (medic ? 3 : 1))
				.[I] = BOT_BAG_TABLE
			continue
		var/obj/item/grenade/chem_grenade/case = I
		if(istype(case) && case.stage == GRENADE_EMPTY && !length(case.beakers))
			if(++cases > 2)
				.[I] = BOT_BAG_TABLE
			continue
		if(istype(I, /obj/item/reagent_containers/glass/bucket))
			if(++buckets > (bucket_job ? 1 : 0))
				.[I] = BOT_BAG_TABLE
			continue
		var/obj/item/stack/stack = I
		if(istype(stack))
			var/kind = stack.merge_type || stack.type //cable of any colour is cable
			if(kind in stacks_seen)
				.[I] = BOT_BAG_TABLE //a second of the same: one's enough to be going on with
			else
				stacks_seen += kind
			continue
		if(istype(I, /obj/item/reagent_containers/glass/bottle/nutrient) && !I.reagents?.total_volume)
			.[I] = BOT_BAG_BIN //an empty one: a botanist with seven of them in its bag fetched a new one each time the last ran dry
			continue
		if(botanist && istype(I, /obj/item/reagent_containers/glass/bottle/nutrient))
			if(++nutrients > 2)
				.[I] = BOT_BAG_TABLE //on Hydroponics' table, for the next tray
			continue
		if(I.tool_behaviour)
			if(I.tool_behaviour in tools_seen)
				.[I] = BOT_BAG_TABLE //a second of the same
			else
				tools_seen += I.tool_behaviour
			continue
		if(!botanist && istype(I, /obj/item/reagent_containers/glass/bottle/nutrient))
			.[I] = BOT_BAG_TABLE //Botany's, picked up somewhere

/// The nearest table it can walk to, near `near`.
/datum/bot_brain/proc/nearest_table(atom/near)
	var/list/by_dist = list()
	if(QDELETED(owner))
		return null //its body's gone
	for(var/obj/structure/table/T as anything in bot_instances_of(/obj/structure/table))
		if(QDELETED(T) || T.z != owner.z || (gym_run && get_area(T) != get_area(owner)))
			continue
		var/dist = get_dist(near, T)
		if(dist <= 10)
			by_dist[T] = dist
	sortTim(by_dist, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/obj/structure/table/T as anything in by_dist)
		if(gym_run || can_walk_lawfully_to(T))
			return T
		if(++tries >= 3)
			break
	return null

/datum/bot_brain
	/// When it last cleared out its bag: not more than every so often.
	var/bag_cleared_at = 0

/// Now and then, with its bag nearly full, it's cleared out.
/datum/bot_duty/clear_bag
	name = "clearing out a full bag"
	tier = BOT_DUTY_LEISURE
	priority = 3
	interval_min = 2 MINUTES
	interval_max = 4 MINUTES

/// Not within ten minutes of the last time, and only with the bag nearly full; starts the goal if there's anything it would let go.
/datum/bot_duty/clear_bag/try_start(datum/bot_brain/bot)
	if((bot.bag_cleared_at && world.time < bot.bag_cleared_at + BOT_BAG_CLEAR_REST) || !bot.bag_nearly_full())
		return FALSE
	var/datum/bot_goal/clear_bag/G = bot.clear_bag_goal()
	return G && bot.assign_goal(G)

/// A goal to clear out its bag of what bag_clear_out() says can go, or null if nothing can. A cook in the middle of a dish asks for one too
/// (cook_drive, goals/recipe_engine.dm).
/datum/bot_brain/proc/clear_bag_goal()
	var/list/out = bag_clear_out()
	if(!length(out))
		return null
	bag_cleared_at = world.time
	var/datum/bot_goal/clear_bag/G = new
	for(var/obj/item/I as anything in out)
		if(out[I] == BOT_BAG_BIN)
			LAZYADD(G.to_bin, I)
		else
			LAZYADD(G.to_table, I)
	return G

/datum/bot_goal/clear_bag
	lawful = TRUE
	doing = "clearing out my bag"
	var/list/to_bin
	var/list/to_table
	var/obj/machinery/disposal/bin/bin
	var/obj/structure/table/table

/datum/bot_goal/clear_bag/resolve_target(datum/bot_brain/bot)
	bin = length(to_bin) ? bot.nearest_bin(bot.owner) : null //bot_pursuits.dm
	table = length(to_table) ? bot.nearest_table(bot.owner) : null
	target = bin || table

/datum/bot_goal/clear_bag/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/clear_bag/S = new
	S.steps = list()
	if(bin)
		var/datum/bot_step/move_to/walk = new
		walk.step_target = bin
		S.steps += walk
		S.steps += new /datum/bot_step/paced/empty_into(bin, to_bin)
	if(table)
		var/datum/bot_step/move_to/walk = new
		walk.step_target = table
		S.steps += walk
		S.steps += new /datum/bot_step/paced/empty_into(table, to_table)
	return list(S)

/datum/bot_strategy/clear_bag/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_goal/clear_bag/on_success(datum/bot_brain/bot)
	bot_tally("cleared out a bag")

/// Each thing out of the bag and into the bin, or onto the table, one click at a time.
/datum/bot_step/paced/empty_into
	max_clicks = 21
	var/atom/into
	var/list/things
	var/done = 0

/datum/bot_step/paced/empty_into/New(atom/A, list/L)
	. = ..()
	into = A
	things = L ? L.Copy() : list()

/datum/bot_step/paced/empty_into/start(datum/bot_brain/bot)
	return !QDELETED(into) && bot.owner.Adjacent(into)

/// One thing out of the bag and on to the table or into the bin per click, a beat after the last; FALSE once the list is done.
/datum/bot_step/paced/empty_into/do_click(datum/bot_brain/bot)
	while(length(things))
		var/obj/item/I = things[1]
		things.Cut(1, 2)
		if(QDELETED(I) || !bot.is_carried(I))
			continue
		var/drawn = bot.owner.get_active_held_item() != I
		if(!bot.ready_in_hand(I, TRUE))
			bot_log_verbose(bot, "couldn't get [I] out of the bag")
			continue
		// Drawn out of the bag is an input, and what it does with it next is another (hand_beat(), bot_human.dm)
		if(drawn)
			bot.hand_beat()
			if(QDELETED(I) || QDELETED(into) || !bot.owner.Adjacent(into) || bot.owner.get_active_held_item() != I)
				continue
		bot.owner.a_intent = INTENT_HELP
		if(istype(into, /obj/structure/table))
			// Set on it. Not clicked on it: a screwdriver on a table starts taking it apart, and a box does its own thing.
			bot.human_pause(into)
			bot.owner.face_atom(into)
			bot.owner.transferItemToLoc(I, get_turf(into))
		else
			bot.use_item_on(I, into) //a bin takes it in
		if(I.loc != bot.owner)
			done++
		else
			bot_log_verbose(bot, "[I] didn't go into [into]")
		wait_for = bot.hand_beat_length() //let go of: the next thing out of the bag is another input, a beat on (bot_human.dm)
		return TRUE
	return FALSE

/datum/bot_step/paced/empty_into/finish(datum/bot_brain/bot)
	if(done)
		bot_log(bot, "cleared [done] thing\s out of my bag into [into]")
	return GOAL_STEP_SUCCESS

#undef BOT_BAG_CLEAR_REST
#undef BOT_BAG_BIN
#undef BOT_BAG_TABLE
