// Medicine production: a Chemist (or a Doctor/CMO with nothing more urgent to do)
// dispenses base reagents into a beaker, lets the chemical_reaction engine auto-mix
// them into a real medicine, runs it through the ChemMaster to package it as either a
// pill (swallowed) or a patch (touch-applied), then stashes the output in a smart
// chemical fridge for other staff to grab. Every reaction below only uses base
// reagents already on the STANDARD chem dispenser's dispensable_reagents list
// (chem_dispenser.dm) - nothing here depends on upgraded parts or emag-only chemicals.
GLOBAL_LIST_INIT(bot_medicine_recipes, list(
	list("reagent" = /datum/reagent/medicine/bicaridine, "ingredients" = list(/datum/reagent/carbon = 10, /datum/reagent/oxygen = 10, /datum/reagent/consumable/sugar = 10), "form" = "pill", "label" = "bicaridine"),
	list("reagent" = /datum/reagent/medicine/kelotane, "ingredients" = list(/datum/reagent/carbon = 10, /datum/reagent/silicon = 10), "form" = "pill", "label" = "kelotane"),
	list("reagent" = /datum/reagent/medicine/styptic_powder, "ingredients" = list(/datum/reagent/aluminium = 5, /datum/reagent/hydrogen = 5, /datum/reagent/oxygen = 5, /datum/reagent/toxin/acid = 5), "form" = "patch", "label" = "styptic powder"),
))

/// Pills and patches in the fridge at which Medbay has enough.
#define BOT_MEDICINE_STOCK 24

/datum/bot_brain/proc/is_chem_producer_job()
	var/role = work_role()
	return role == "Medical Doctor" || role == "Chief Medical Officer" || role == "Chemist"

#define BOT_CHEM_REACH 60

/// Whether a chemistry machine is the medical staff's own: one of Medbay's (in the Bot Gym, one in the bot's arena).
/// The nearest dispenser as the crow flies is as often as not Research's, behind doors a doctor's ID doesn't open -
/// a doctor used to hack its way into the Research Division for it and get shut in the access lobby.
/datum/bot_brain/proc/is_medbay_chemistry(atom/A)
	var/area/where = get_area(A)
	return gym_run ? (where == get_area(owner)) : istype(where, /area/medical)

/datum/bot_brain/proc/find_reachable_chem_dispenser()
	var/obj/machinery/chem_dispenser/best
	var/best_dist
	for(var/obj/machinery/chem_dispenser/D as anything in bot_instances_of(/obj/machinery/chem_dispenser))
		if(istype(D, /obj/machinery/chem_dispenser/drinks) || istype(D, /obj/machinery/chem_dispenser/mutagen))
			continue //not a chemistry dispenser
		if(D.z != owner.z || !D.is_operational() || !is_medbay_chemistry(D) || dispenser_flat(D)) //goals/reaction_planner.dm: left to charge
			continue
		var/dist = get_dist(owner, D)
		if(dist > BOT_CHEM_REACH)
			continue
		if(!best || dist < best_dist)
			best = D
			best_dist = dist
	return best

/datum/bot_brain/proc/find_reachable_chem_master()
	var/obj/machinery/chem_master/best
	var/best_dist
	for(var/obj/machinery/chem_master/M as anything in bot_instances_of(/obj/machinery/chem_master))
		if(istype(M, /obj/machinery/chem_master/condimaster))
			continue
		if(M.z != owner.z || !is_medbay_chemistry(M))
			continue
		var/dist = get_dist(owner, M)
		if(dist > BOT_CHEM_REACH)
			continue
		if(!best || dist < best_dist)
			best = M
			best_dist = dist
	return best

// Optional - a fridge to stock isn't essential to the goal succeeding, see
// synthesize_medicine/get_strategies() below.
/datum/bot_brain/proc/find_reachable_chem_fridge()
	var/obj/machinery/smartfridge/chemistry/best
	var/best_dist
	for(var/obj/machinery/smartfridge/chemistry/F as anything in bot_instances_of(/obj/machinery/smartfridge/chemistry))
		if(istype(F, /obj/machinery/smartfridge/chemistry/virology))
			continue //samples, not medicine
		if(F.z != owner.z || (F.stat & (BROKEN|NOPOWER)) || !is_medbay_chemistry(F))
			continue
		var/dist = get_dist(owner, F)
		if(dist > BOT_CHEM_REACH)
			continue
		if(!best || dist < best_dist)
			best = F
			best_dist = dist
	return best

#undef BOT_CHEM_REACH

/datum/bot_brain/proc/find_empty_beaker()
	for(var/obj/item/reagent_containers/glass/beaker/B in owner.GetAllContents())
		if((!B.reagents || !B.reagents.total_volume) && bot_counts_as(B.type, /obj/item/reagent_containers/glass/beaker)) //not an empty drinks bottle (bot_knowledge.dm)
			return B
	return null

// Replicates chem_dispenser's own ui_act("dispense",...) logic (chem_dispenser.dm)
// directly against the object instead of going through Topic()/params, which needs a
// real `usr` this bot doesn't have.
/datum/bot_brain/proc/dispense_into_beaker(obj/machinery/chem_dispenser/D, reagent_type, amount)
	if(!D || QDELETED(D) || !D.beaker || !D.cell || !D.is_operational())
		return FALSE
	if(!D.dispensable_reagents.Find(reagent_type))
		return FALSE
	var/datum/reagents/R = D.beaker.reagents
	var/free = R.maximum_volume - R.total_volume
	var/actual = min(amount, (D.cell.charge * D.powerefficiency) * 10, free)
	if(actual <= 0)
		return FALSE
	if(!D.cell.use(actual / D.powerefficiency))
		return FALSE
	R.add_reagent(reagent_type, actual)
	D.work_animation()
	D.update_icon()
	return TRUE

/datum/bot_goal/synthesize_medicine
	lawful = TRUE
	/// One chemist at a dispenser at a time. A doctor and a chemist used to share one, each adding its recipe to the
	/// beaker the other had loaded, and came away with neither medicine.
	exclusive = TRUE
	var/list/recipe
	var/obj/machinery/chem_dispenser/dispenser
	var/obj/machinery/chem_master/master
	var/atom/fridge //may stay null - see find_reachable_chem_fridge()
	var/list/produced_items
	/// The beaker this batch put in the dispenser: anything else in there is somebody's left behind
	var/obj/item/reagent_containers/loaded_beaker
	/// Made for the bag, not the fridge (goals/chem_lab.dm).
	var/for_self = FALSE

/datum/bot_goal/synthesize_medicine/resolve_target(datum/bot_brain/bot)
	if(world.time < bot.chemistry_blocked_until)
		return //just tried, and it came to nothing (no beaker to be had, the machine in use): not again straight away
	var/obj/machinery/chem_dispenser/D = bot.find_reachable_chem_dispenser()
	if(!D)
		return
	var/obj/machinery/chem_master/M = bot.find_reachable_chem_master()
	if(!M)
		return
	fridge = bot.find_reachable_chem_fridge()
	recipe = bot.brew_for_sabotage() || bot.brew_for_cure() //goals/sabotage_grenades.dm, goals/sabotage_virus.dm
	for_self = !!recipe
	recipe = recipe || bot.brew_for_order() || bot.brew_for_poppies() //bot_collabs.dm
	// What somebody's asked the chemist for, and what Medbay went without lately, ahead of its own kit (goals/reaction_planner.dm)
	recipe = recipe || bot.brew_for_requests()
	if(!recipe && bot.chem_plan_waiting) //an order's plan still being worked out: that first, a look again in a moment
		bot.chemistry_blocked_until = world.time + 10 SECONDS
		return
	recipe = recipe || bot.brew_for_demand(fridge, M)
	if(!recipe)
		recipe = bot.brew_for_self() //goals/chem_lab.dm
		for_self = !!recipe
	// A full fridge is a job done. Bots used to keep mixing all shift, 90 batches of it, until the dispenser ran flat. With no fridge
	// it can get to, what's been made is left by the ChemMaster: that's the stock. It was nothing, never enough, and a doctor made
	// 37 batches of bicaridine in a row (tools/bot_gym/hollow_goals.py, 2026-11-22).
	var/stock = length(fridge?.contents)
	if(!fridge)
		for(var/obj/item/reagent_containers/pill/P in range(4, M))
			stock++
	// Whatever's short of what Medbay wants (goals/reaction_planner.dm) comes before "the fridge has enough": the want-per-medicine table says
	// what enough is, where a count of everything in it was a full fridge of bicaridine
	recipe = recipe || bot.brew_for_shortage(fridge, M)
	if(!recipe && stock >= BOT_MEDICINE_STOCK)
		bot.chemistry_blocked_until = world.time + 5 MINUTES
		return
	recipe = recipe || bot.pick_medicine_recipe() //what it always made
	dispenser = D
	master = M
	target = D

/datum/bot_goal/synthesize_medicine/get_strategies(datum/bot_brain/bot)
	if(recipe["stages"])
		return list(new /datum/bot_strategy/brew(src, bot)) //goals/chem_lab.dm
	return list(new /datum/bot_strategy/synthesize(dispenser, master, fridge))

/// A doctor and a chemist with no beaker between them used to start on this, find there was none, and start again
/// a second later - a few hundred times a shift.
/datum/bot_goal/synthesize_medicine/on_give_up(datum/bot_brain/bot)
	bot.chemistry_blocked_until = world.time + 2 MINUTES
	bot.brew_beaker_override = null //goals/chem_lab.dm
	// Its beaker back out of the machine. Left in, the next chemist was handed it, half full of this batch: the dispenser
	// had no room for their recipe, they gave up too and left it there in turn (40 batches given up in a three-shift batch,
	// "wouldn't give me" carbon, oxygen, water...).
	if(loaded_beaker && !QDELETED(loaded_beaker) && dispenser && !QDELETED(dispenser) && dispenser.beaker == loaded_beaker && bot.owner.Adjacent(dispenser))
		dispenser.replace_beaker(bot.owner)
	loaded_beaker = null

/datum/bot_brain
	var/chemistry_blocked_until = 0

/datum/bot_goal/synthesize_medicine/on_success(datum/bot_brain/bot)
	bot.brew_beaker_override = null //goals/chem_lab.dm
	if(recipe["request"])
		bot.note_request_filled(recipe["request"], recipe) //goals/reaction_planner.dm
	if(recipe["form"] == "beaker")
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, deliver_chem_order), recipe)) //bot_collabs.dm
		return
	bot.continue_medical_round()

/datum/bot_strategy/synthesize
	var/obj/machinery/chem_dispenser/dispenser
	var/obj/machinery/chem_master/master
	var/atom/fridge

/datum/bot_strategy/synthesize/New(obj/machinery/chem_dispenser/D, obj/machinery/chem_master/M, atom/F)
	. = ..()
	dispenser = D
	master = M
	fridge = F
	var/datum/bot_step/move_to/to_master = new()
	to_master.step_target = M
	steps = list(
		new /datum/bot_step/ensure_chem_bag(),
		new /datum/bot_step/ensure_beaker(),
		new /datum/bot_step/move_to(), //to dispenser (goal.target)
		// The empty one ensure_beaker made sure of: a new batch from scratch. brew_beaker() (for brews in stages) picks the
		// one with something in it, and a leftover full one went in - "the beaker's full", 45 batches given up in five shifts.
		new /datum/bot_step/load_beaker_into_dispenser(D, TRUE),
		new /datum/bot_step/dispense_ingredients(D),
		new /datum/bot_step/retrieve_beaker_from_dispenser(D),
		to_master,
		new /datum/bot_step/load_beaker_into_master(M),
		new /datum/bot_step/produce_medicine(M),
	)
	if(fridge)
		var/datum/bot_step/move_to/to_fridge = new()
		to_fridge.step_target = F
		steps += to_fridge
		steps += new /datum/bot_step/store_products(F)

/datum/bot_strategy/synthesize/is_feasible(datum/bot_brain/bot)
	return dispenser && !QDELETED(dispenser) && master && !QDELETED(master)

/datum/bot_step/ensure_beaker
	var/tried_fetch = FALSE
	var/tried_print = FALSE
	/// The lathe a beaker's being printed at, and how long it's been waited on.
	var/obj/machinery/rnd/production/printed_at
	var/print_waits = 0

/datum/bot_step/ensure_beaker/execute(datum/bot_brain/bot)
	var/obj/item/reagent_containers/glass/beaker/have = bot.find_empty_beaker()
	if(have)
		// Into the bag, not left in the hand: the next thing the brew picked up (the grenade case, the cable, the box of syringes) had it set
		// down to free the hand, and it was "no empty beaker on me" back at the dispenser (bag_brew_part(), goals/chem_lab.dm).
		bot.bag_brew_part(have)
		if(!bot.on_this_step(src))
			return GOAL_STEP_PENDING //the bag took a moment, and the brew has gone since
		return GOAL_STEP_SUCCESS
	if(!tried_fetch)
		tried_fetch = TRUE
		bot.bag_brew_part(bot.brew_beaker()) //for a second beaker: the first, with the brew in it, isn't what goes down for it
		if(!bot.on_this_step(src))
			return GOAL_STEP_PENDING
		var/datum/bot_goal/acquire_item_type/sub = new()
		sub.item_type = /obj/item/reagent_containers/glass/beaker
		sub.empty_only = TRUE
		sub.lawful = TRUE //one of Medbay's, or one lying about - not the kitchen's or Robotics'
		if(bot.suspend_goal_for(sub))
			return GOAL_STEP_PENDING
	// None to be had: by the middle of a shift every beaker in Chemistry has something in it, and a chemist with none gave the batch up,
	// 33 times in twelve shifts. A player prints one: Medbay's techfab makes them, out of a little glass.
	if(!QDELETED(printed_at))
		for(var/obj/item/reagent_containers/glass/beaker/B in get_turf(printed_at))
			if(!B.reagents.total_volume)
				printed_at = null
				return bot.suspend_goal_for(new /datum/bot_goal/take_item/exact(B)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
		if(++print_waits <= 15) //it takes the lathe a moment
			addtimer(CALLBACK(src, PROC_REF(look_again), bot, bot.current_goal), 1 SECONDS)
			return GOAL_STEP_PENDING
	else if(!tried_print)
		tried_print = TRUE
		var/datum/design/D = SSresearch.techweb_design_by_id("beaker")
		var/obj/machinery/rnd/production/L = D && bot.lathe_for(D) //goals/powergame.dm
		if(L && bot.suspend_goal_for(new /datum/bot_goal/print_design/beaker(L, D, 1)))
			printed_at = L
			bot_log(bot, "no empty beaker about - printing one at [L]")
			return GOAL_STEP_PENDING
	bot_log(bot, "no empty beaker reachable to synthesize medicine with")
	return GOAL_STEP_FAIL

/datum/bot_step/ensure_beaker/proc/look_again(datum/bot_brain/bot, datum/bot_goal/goal)
	if(QDELETED(bot) || bot.current_goal != goal || bot.current_strategy?.steps?[bot.current_step_index] != src)
		return
	var/result = execute(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

/// A beaker at a lathe, for a brew: nothing chained after it, the brew picks it up.
/datum/bot_goal/print_design/beaker
	doing = "printing a beaker"
	chain_duty = null

/datum/bot_goal/print_design/beaker/on_success(datum/bot_brain/bot)
	return //back to the brew (suspend_goal_for())

/datum/bot_goal/print_design/beaker/on_give_up(datum/bot_brain/bot)
	return //not the R&D bench's business

/datum/bot_step/load_beaker_into_dispenser
	var/obj/machinery/chem_dispenser/dispenser
	/// A fresh beaker, with the first one set aside (goals/chem_lab.dm).
	var/fresh = FALSE

/datum/bot_step/load_beaker_into_dispenser/New(obj/machinery/chem_dispenser/D, use_fresh = FALSE)
	. = ..()
	dispenser = D
	fresh = use_fresh

/datum/bot_step/load_beaker_into_dispenser/execute(datum/bot_brain/bot)
	if(!dispenser || QDELETED(dispenser))
		return GOAL_STEP_FAIL
	var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
	if(dispenser.beaker && (!istype(goal) || dispenser.beaker == goal.loaded_beaker))
		return GOAL_STEP_SUCCESS
	// Each way this goes wrong says so: 40 brews in a batch were given up here with nothing in the log to say why.
	if(!bot.owner.Adjacent(dispenser))
		bot_log(bot, "can't reach [dispenser] from here ([get_dist(bot.owner, dispenser)] tiles)")
		return GOAL_STEP_FAIL
	// Somebody else's (or an earlier try's) still in it: out, and set down on the side, as anyone at the machine would.
	if(dispenser.beaker)
		var/obj/item/reagent_containers/left = dispenser.beaker
		dispenser.replace_beaker(bot.owner)
		if(left.loc == bot.owner)
			bot.owner.dropItemToGround(left)
		bot_log(bot, "took [left] ([round(left.reagents?.total_volume)]u in it) somebody left in [dispenser] out and set it down")
		if(dispenser.beaker)
			bot_log(bot, "[dispenser.beaker] wouldn't come out of [dispenser]")
			return GOAL_STEP_FAIL
	var/obj/item/reagent_containers/glass/beaker/B = fresh ? bot.find_empty_beaker() : bot.brew_beaker() //part way through a brew, it has something in it already
	if(!B)
		bot_log(bot, "no [fresh ? "empty beaker" : "beaker with the brew in it"] on me to put in [dispenser]")
		return GOAL_STEP_FAIL
	bot.use_item_on(B, dispenser)
	if(istype(goal) && dispenser.beaker)
		goal.loaded_beaker = dispenser.beaker
	if(!dispenser.beaker)
		bot_log(bot, "[B] wouldn't go in [dispenser] (in my hands: [english_list(bot.owner.held_items, "nothing")], B in [B.loc])")
	return dispenser.beaker ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// Pace-limited the same way pickup_tool_from_target (bot_goals.dm) grabs multiple tools
// one at a time - dispensing every ingredient in a single synchronous instant reads as
// an obviously inhuman "vacuum" rather than someone actually working the machine.
/datum/bot_step/dispense_ingredients
	var/obj/machinery/chem_dispenser/dispenser
	var/list/pending
	/// One stage of a brew, for a 100u beaker, instead of the recipe's ingredients.
	var/list/stage_amounts
	var/scale = 1

/datum/bot_step/dispense_ingredients/New(obj/machinery/chem_dispenser/D, list/amounts)
	. = ..()
	dispenser = D
	stage_amounts = amounts

/datum/bot_step/dispense_ingredients/execute(datum/bot_brain/bot)
	if(!dispenser || QDELETED(dispenser) || !dispenser.beaker)
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(dispenser))
		return GOAL_STEP_FAIL
	if(!pending)
		var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
		var/list/amounts = stage_amounts || goal.recipe["ingredients"]
		pending = amounts.Copy()
		scale = stage_amounts ? dispenser.beaker.reagents.maximum_volume / 100 : 1
		var/total = 0
		for(var/reagent in pending)
			total += pending[reagent] * scale
		if(bot.note_if_dispenser_flat(dispenser, total)) //goals/reaction_planner.dm: the screen read before the first pour
			pending = null
			return GOAL_STEP_FAIL
	return dispense_next(bot)

/datum/bot_step/dispense_ingredients/proc/dispense_next(datum/bot_brain/bot)
	if(!pending || !pending.len)
		pending = null
		return GOAL_STEP_SUCCESS
	var/reagent_type = pending[1]
	var/amount = pending[reagent_type] * scale
	pending -= reagent_type
	if(!bot.dispense_into_beaker(dispenser, reagent_type, amount))
		var/why = bot_dispenser_refusal(dispenser) //goals/reaction_planner.dm
		bot_log(bot, "[dispenser] wouldn't give me [reagent_type]: [why] - leaving this batch")
		if(findtext(why, "energy"))
			bot.note_if_dispenser_flat(dispenser, max(amount, 1))
		if(dispenser.cell && dispenser.cell.charge < 100)
			bot.ask_for_poppies() //bot_collabs.dm
		pending = null
		return GOAL_STEP_FAIL
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	if(pending.len)
		addtimer(CALLBACK(src, PROC_REF(continue_dispense), bot), CLICK_CD_MELEE)
		return GOAL_STEP_PENDING
	pending = null
	return GOAL_STEP_SUCCESS

/datum/bot_step/dispense_ingredients/proc/continue_dispense(datum/bot_brain/bot)
	if(QDELETED(bot) || bot.state != BOT_STATE_GOAL || bot.current_strategy?.steps?[bot.current_step_index] != src)
		return //goal moved on while we were waiting - don't act on stale state
	var/result = dispense_next(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

/datum/bot_step/retrieve_beaker_from_dispenser
	var/obj/machinery/chem_dispenser/dispenser

/datum/bot_step/retrieve_beaker_from_dispenser/New(obj/machinery/chem_dispenser/D)
	. = ..()
	dispenser = D

/datum/bot_step/retrieve_beaker_from_dispenser/execute(datum/bot_brain/bot)
	if(!dispenser || QDELETED(dispenser))
		return GOAL_STEP_FAIL
	if(!dispenser.beaker)
		return GOAL_STEP_SUCCESS
	if(!bot.owner.Adjacent(dispenser))
		return GOAL_STEP_FAIL
	// The window's eject button, a moment after the last pour, as a player's click. It was replace_beaker() at once: the beaker back in hand in
	// the tick of the pour, and as often as not something put away for it in the same one (12 instant_swaps in a gym run of the chem suite).
	var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
	if(!istype(goal) || goal.recipe?["kind"] != "sabotage") //a saboteur's superboom goes off by itself within the minute (produce_medicine)
		bot.human_pause(dispenser)
	if(QDELETED(dispenser) || !dispenser.beaker)
		return dispenser ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(dispenser))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(dispenser)
	bot.press(dispenser, "eject") //goals/reaction_planner.dm: replace_beaker(usr)
	return GOAL_STEP_SUCCESS

/datum/bot_step/load_beaker_into_master
	var/obj/machinery/chem_master/master

/datum/bot_step/load_beaker_into_master/New(obj/machinery/chem_master/M)
	. = ..()
	master = M

/datum/bot_step/load_beaker_into_master/execute(datum/bot_brain/bot)
	if(!master || QDELETED(master))
		return GOAL_STEP_FAIL
	if(master.beaker)
		return GOAL_STEP_SUCCESS
	if(!bot.owner.Adjacent(master))
		return GOAL_STEP_FAIL
	var/obj/item/reagent_containers/glass/beaker/B = bot.brew_beaker()
	if(!B)
		return GOAL_STEP_FAIL
	bot.use_item_on(B, master)
	return master.beaker ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// Moves the synthesized reagent from the loaded beaker into the ChemMaster's buffer
// (replicating ui_act("transfer",...)'s beaker->buffer branch, chem_master.dm) and
// packages it as a pill or a patch depending on the recipe's "form" - matching how
// this codebase's own premade products split: touch-applied trauma treatments
// (styptic/silver_sulf) ship as patches, ingested ones (bicaridine/kelotane) as pills.
/datum/bot_step/produce_medicine
	var/obj/machinery/chem_master/master

/// What's left in the beaker goes down the ChemMaster's drain (the transfer panel with its mode on "destroy"), so the
/// beaker can be used again. A beaker with anything in it was as good as lost: find_empty_beaker() wouldn't take it,
/// and once Medbay's few were all dirty the bots had none ("no empty beaker", 17 times in a shift).
/datum/bot_brain/proc/empty_master_beaker(obj/machinery/chem_master/master)
	if(!master.beaker?.reagents?.total_volume)
		return
	telemetry_ui_action(master, "destroy leftovers")
	master.beaker.reagents.clear_reagents()

/datum/bot_step/produce_medicine/New(obj/machinery/chem_master/M)
	. = ..()
	master = M

/datum/bot_step/produce_medicine/execute(datum/bot_brain/bot)
	if(!master || QDELETED(master) || !master.beaker)
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(master))
		return GOAL_STEP_FAIL
	var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
	var/reagent_type = goal.recipe["reagent"]
	var/amount = master.beaker.reagents.get_reagent_amount(reagent_type)
	if(amount <= 0)
		bot_log(bot, "the mix didn't yield any [goal.recipe["label"]] - discarding and returning the beaker")
		bot.empty_master_beaker(master)
		master.replace_beaker(bot.owner)
		return GOAL_STEP_FAIL
	// The window's own buttons (chem_master ui_act(), goals/reaction_planner.dm's press()): transfer to the buffer, the beaker out, then
	// the make-a-pill/patch/bottle button with a name and a dose. A saboteur's superboom (goals/sabotage_grenades.dm) goes off by itself
	// within the minute once it's made: no stopping to think between its buttons.
	var/hurry = goal.recipe["kind"] == "sabotage"
	if(!hurry)
		bot.human_pause(master)
	bot.press(master, "transfer", list("id" = "[reagent_type]", "amount" = amount, "to" = "buffer"))
	bot.empty_master_beaker(master)
	if(!hurry)
		bot.human_pause(master)
	bot.press(master, "eject") //hands the (now clean) beaker back for reuse

	var/form = goal.recipe["form"] == "patch" ? "patch" : (goal.recipe["form"] == "bottle" ? "bottle" : "pill")
	var/form_max = form == "patch" ? 40 : (form == "bottle" ? 30 : 50)
	var/vol_each = min(goal.recipe["dose"] || 20, master.reagents.total_volume, form_max)
	// More than five doses' worth in the buffer: bigger doses rather than leave the rest to be in the next pill (the buffer's mixed into
	// whatever's made next), as long as that's well under what overdoses
	var/datum/reagent/made = GLOB.chemical_reagents_list[reagent_type]
	var/dose_cap = (made && made.overdose_threshold) ? max(vol_each, made.overdose_threshold * 0.8) : form_max
	vol_each = max(vol_each, min(CEILING(master.reagents.total_volume / 5, 1), form_max, dose_cap))
	var/produce_amount = clamp(round(master.reagents.total_volume / max(vol_each, 1)), 1, 5)
	var/turf/here = master.drop_location()
	var/list/there_before = list()
	for(var/obj/item/reagent_containers/C in here)
		there_before += C
	if(!hurry)
		bot.human_pause(master)
	bot.press(master, "create", list("type" = form, "amount" = produce_amount, "volume" = vol_each, "name" = goal.recipe["label"]))
	var/list/fresh = list()
	for(var/obj/item/reagent_containers/P in here)
		if(!(P in there_before))
			fresh += P
	// Carried onward to the fridge (store_products): only what it got hold of. Everything made was on the list, and what it couldn't carry
	// was looked for at the fridge from across the room ("isn't on me and is out of reach").
	var/list/produced = bot.gather_products(fresh)
	goal.produced_items = produced
	bot_log(bot, "produced [fresh.len]x [goal.recipe["label"]] [goal.recipe["form"]][produced.len >= fresh.len ? "" : (produced.len ? " (carried [produced.len] of them)" : " (couldn't carry any of it)")]")
	return fresh.len ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_step/store_products
	var/atom/fridge
	var/emptied_bag = FALSE

/datum/bot_step/store_products/New(atom/F)
	. = ..()
	fridge = F

/datum/bot_step/store_products/execute(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
	emptied_bag = FALSE
	if(!fridge || QDELETED(fridge) || !goal.produced_items || !goal.produced_items.len)
		return GOAL_STEP_SUCCESS //nothing left to store - not a failure, the medicine still exists (on the bot or the floor)
	if(!bot.owner.Adjacent(fridge))
		return GOAL_STEP_FAIL
	return store_next(bot)

/datum/bot_step/store_products/proc/store_next(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
	// What's in its chemistry bag goes in at one click: the bag on the fridge empties into it (smartfridge.dm attackby(), a storage bag's
	// contents, each one the fridge takes)
	var/obj/item/storage/bag/chemistry/bag
	if(!emptied_bag && istype(fridge, /obj/machinery/smartfridge))
		emptied_bag = TRUE //once a visit
		bag = bot.carried_chem_bag()
		if(bag && bot.keeps_some_of_bag(bag))
			bag = null //a thing at a time, below
	if(bag)
		var/bagged = 0
		for(var/obj/item/I in goal.produced_items)
			if(I.loc == bag)
				bagged++
		if(bagged)
			bot.use_item_on(bag, fridge)
			var/stored = 0
			for(var/obj/item/I in goal.produced_items.Copy())
				if(I.loc == fridge)
					goal.produced_items -= I
					stored++
			bot_log(bot, "emptied [bag] into [fridge]: [stored] of the [bagged] in it")
			bot.owner.changeNext_move(CLICK_CD_MELEE)
			if(goal.produced_items.len)
				addtimer(CALLBACK(src, PROC_REF(continue_store), bot), CLICK_CD_MELEE)
				return GOAL_STEP_PENDING
			return GOAL_STEP_SUCCESS
	while(goal.produced_items.len)
		var/obj/item/I = goal.produced_items[1]
		goal.produced_items.Cut(1, 2)
		if(QDELETED(I) || bot.keeps_for_self(I)) //goals/chem_lab.dm
			continue
		bot.use_item_on(I, fridge)
		bot.owner.changeNext_move(CLICK_CD_MELEE)
		if(goal.produced_items.len)
			addtimer(CALLBACK(src, PROC_REF(continue_store), bot), CLICK_CD_MELEE)
			return GOAL_STEP_PENDING
		break
	return GOAL_STEP_SUCCESS

/datum/bot_step/store_products/proc/continue_store(datum/bot_brain/bot)
	if(QDELETED(bot) || bot.state != BOT_STATE_GOAL || bot.current_strategy?.steps?[bot.current_step_index] != src)
		return
	var/result = store_next(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

#undef BOT_MEDICINE_STOCK

// ---------------------------------------------------------------------------------------------
// The chemistry bag
// ---------------------------------------------------------------------------------------------
// The ChemMaster puts its pills and patches out on its tray, three or five at a go, and a chemist with a beaker in one hand has one hand for
// them. In batch bm2_after (2026-11-28) each pill picked up had the last one set down "for a moment" to free the hand (262 times in six
// shifts, 392 before), since a chemist's backpack is full by mid-shift (beakers, a syringe gun, grenade casings, a box of syringes), and
// two pills of every three were left on the tray: the fridge got one, and at the fridge the rest were "not on me and out of reach". A
// player keeps a chemistry bag for it (the ChemDrobe has two, bags.dm): with the bag in hand a click on each pill puts it in, and the bag on
// the smart fridge empties into it. The first batch of the shift that makes any fetches one, if there's one to be had nearby.

/datum/bot_brain
	/// Whether it's looked for a chemistry bag this shift (ensure_chem_bag): once, not every batch.
	var/chem_bag_looked = FALSE

/datum/bot_brain/proc/carried_chem_bag()
	return locate(/obj/item/storage/bag/chemistry) in owner.GetAllContents()

/// Whether, with what's in the bag in the fridge, it'd be short of what it keeps on it (keeps_for_self(), goals/chem_lab.dm: as many of a
/// kind as its wishlist, the rest to the fridge). Then the bag isn't emptied whole: what goes in goes a thing at a time.
/datum/bot_brain/proc/keeps_some_of_bag(obj/item/storage/bag/chemistry/bag)
	var/list/in_bag = list()
	for(var/obj/item/reagent_containers/C in bag)
		if(wanted_cure && C.reagents?.has_reagent(wanted_cure)) //goals/sabotage_virus.dm
			return TRUE
		var/kind = bot_chem_kind_of(C)
		if(kind)
			in_bag[kind] = (in_bag[kind] || 0) + 1
	var/list/wanted = chem_wishlist()
	for(var/kind in in_bag)
		if(carried_chems(kind) - in_bag[kind] < (wanted?[kind] || 0))
			return TRUE
	return FALSE

/// A ChemDrobe near with a chemistry bag left in it, that it can walk to.
/datum/bot_brain/proc/find_chem_wardrobe()
	for(var/obj/machinery/vending/wardrobe/chem_wardrobe/V as anything in bot_instances_of(/obj/machinery/vending/wardrobe/chem_wardrobe))
		if(QDELETED(V) || V.z != owner.z || V.panel_open || (V.stat & (BROKEN|NOPOWER)) || get_dist(owner, V) > 30)
			continue
		if(!length(vendor_stock(V, list(/obj/item/storage/bag/chemistry))) || !can_walk_lawfully_to(V))
			continue
		return V
	return null

/// The pills, patches or bottles it's just made, off the ChemMaster's tray: into its chemistry bag with the bag in hand, a click each, the
/// way a player gathers them (what it keeps for itself as well: kept in the bag); with no bag, into its hands and pockets as before. What it
/// got hold of.
/datum/bot_brain/proc/gather_products(list/made)
	. = list()
	var/obj/item/storage/bag/chemistry/bag = carried_chem_bag()
	if(bag && length(made) && ready_in_hand(bag, TRUE))
		for(var/obj/item/P in made)
			if(QDELETED(P) || !isturf(P.loc) || get_dist(owner, P) > 1)
				continue
			human_pause(P)
			if(QDELETED(P) || !isturf(P.loc) || get_dist(owner, P) > 1 || !(bag in owner.held_items))
				continue
			owner.face_atom(P)
			telemetry_clicked(P)
			if(SEND_SIGNAL(bag, COMSIG_TRY_STORAGE_INSERT, P, owner))
				. += P
	// Without a bag: what there's room for, a hand, a pocket or the backpack. Once there's none it stops, rather than set the last one down
	// for the next (batch bm3_after, 2026-11-28: 78 pills set down "for a moment" by the medics the ChemDrobe's two bags didn't go round)
	var/left = 0
	for(var/obj/item/P in made)
		if((P in .) || QDELETED(P) || !isturf(P.loc))
			continue
		if(!room_to_carry(P))
			left++
			continue
		if(try_pickup_target(P))
			. += P
	for(var/obj/item/P in .)
		if(!is_carried(P)) //set down again after all
			. -= P
			left++
	if(left)
		bot_log(src, "no room on me for [left] of what I made - left on the tray")

/// Room to pick I up without setting anything down: a free hand, or with both full, one of them that'd go in a free pocket or the backpack to
/// make room (make_room_for_item(), bot_items.dm: a pocket first, then the bag, and failing both the floor).
/datum/bot_brain/proc/room_to_carry(obj/item/I)
	var/obj/item/active = owner.get_active_held_item()
	var/obj/item/inactive = owner.get_inactive_held_item()
	if(!active || !inactive)
		return TRUE
	var/obj/item/storage/pack = owner.get_item_by_slot(ITEM_SLOT_BACK)
	for(var/obj/item/held in list(inactive, active))
		if(held.w_class <= WEIGHT_CLASS_SMALL && owner.w_uniform && (!owner.l_store || !owner.r_store))
			return TRUE
		if(pack && SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_CAN_INSERT, held, owner, TRUE))
			return TRUE
	return FALSE

/// A chemistry bag, the first batch of the shift that makes pills, patches or bottles: one from the ChemDrobe if there's one near.
/datum/bot_step/ensure_chem_bag/execute(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/G = bot.current_goal
	if(!istype(G) || bot.chem_bag_looked || (G.recipe?["form"] in list("beaker", "syringe", "grenade")) || G.recipe?["kind"] == "sabotage")
		return GOAL_STEP_SUCCESS
	bot.chem_bag_looked = TRUE
	if(bot.carried_chem_bag())
		return GOAL_STEP_SUCCESS
	var/obj/machinery/vending/V = bot.find_chem_wardrobe()
	if(V && bot.suspend_goal_for(new /datum/bot_goal/get_chem_bag(V)))
		return GOAL_STEP_PENDING
	return GOAL_STEP_SUCCESS //without one, as before

/datum/bot_goal/get_chem_bag
	lawful = TRUE
	doing = "getting a chemistry bag"

/datum/bot_goal/get_chem_bag/New(obj/machinery/vending/V)
	. = ..()
	target = V

/datum/bot_goal/get_chem_bag/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/chem_bag/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/vend_products(list(/obj/item/storage/bag/chemistry)))
	return list(S)

/datum/bot_strategy/chem_bag/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)
