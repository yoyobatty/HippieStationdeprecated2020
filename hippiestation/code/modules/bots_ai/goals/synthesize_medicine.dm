// Medicine production: a Chemist (or a Doctor/CMO with nothing more urgent to do)
// dispenses base reagents into a beaker, lets the chemical_reaction engine auto-mix
// them into a real medicine, runs it through the ChemMaster to package it as either a
// pill (swallowed) or a patch (touch-applied), then stashes the output in a smart
// chemical fridge for other staff to grab. Every reaction below only uses base
// reagents already on the STANDARD chem dispenser's dispensable_reagents list
// (chem_dispenser.dm) - nothing here depends on upgraded parts or emag-only chemicals.
//
// The player pathway: an empty beaker (from the bag, a box on the table, the techfab, or a dirty one rinsed out at the ChemMaster), into the
// dispenser and the ingredients poured at the energy the screen shows, out again, the ChemMaster's transfer panel to the buffer and the
// create button for pills or patches, and what's made gathered in a chemistry bag and put in the smart fridge. Where a machine's in use
// the chemist waits its turn; when the dispenser is flat it goes and does something else for a while.
//
// Entry points: the goal /datum/bot_goal/synthesize_medicine, started by try_medical_round() (treat_patient.dm, for a Chemist and for a Doctor
// with nothing else on), by a crew request (reaction_planner.dm: attend() and retry_chem_request()) and by the saboteur and cure duties
// (goals/sabotage_grenades.dm, goals/sabotage_virus.dm). resolve_target() picks the batch (brew_for_*(), reaction_planner.dm and chem_lab.dm); the strategy
// is the hand-written three here (synthesize) or a brew in stages (chem_lab.dm). The give-up wait (chemistry_blocked_until) doubles with each
// batch given up and none made between; chemistry_open_to_work() says whether it's over.
//
// Files: goals/chem_lab.dm (brews in stages, the machines, grenades, needles), goals/reaction_planner.dm (the planner, the dispenser's energy,
// what Medbay's short of, requests).
GLOBAL_LIST_INIT(bot_medicine_recipes, list(
	list("reagent" = /datum/reagent/medicine/bicaridine, "ingredients" = list(/datum/reagent/carbon = 10, /datum/reagent/oxygen = 10, /datum/reagent/consumable/sugar = 10), "form" = "pill", "label" = "bicaridine"),
	list("reagent" = /datum/reagent/medicine/kelotane, "ingredients" = list(/datum/reagent/carbon = 10, /datum/reagent/silicon = 10), "form" = "pill", "label" = "kelotane"),
	list("reagent" = /datum/reagent/medicine/styptic_powder, "ingredients" = list(/datum/reagent/aluminium = 5, /datum/reagent/hydrogen = 5, /datum/reagent/oxygen = 5, /datum/reagent/toxin/acid = 5), "form" = "patch", "label" = "styptic powder"),
))

/// Pills and patches in the fridge at which Medbay has enough.
#define BOT_MEDICINE_STOCK 24
/// The wait after a batch is given up, the first time and the longest it grows to.
#define BOT_CHEM_RETRY_FIRST (2 MINUTES)
/// The share of a dispenser's energy that's kept for what's asked for and what Medbay went without: stock for the fridge isn't started below it
/// (going by what the screen showed it last), and a look at the screen older than this many minutes isn't trusted.
#define BOT_CHEM_RESERVE 0.3
#define BOT_CHEM_SCREEN_MEMORY (10 MINUTES)
#define BOT_CHEM_RETRY_LAST (10 MINUTES)
/// Dirty beakers a brew rinses out (or goes to take up to rinse) looking for a clean one, before it goes further afield.
#define BOT_BEAKER_RINSES 3
/// The most beakers it prints in one trip to the techfab.
#define BOT_BEAKER_PRINT_MAX 3
/// Times it empties somebody's leftovers out of the ChemMaster's buffer before it makes pills (the beaker takes so much at a time).
#define BOT_BUFFER_LOTS 3
/// Seconds it waits at the lathe for a print to turn up before it gives the beaker up.
#define BOT_BEAKER_PRINT_WAITS 15
/// A box of beakers this near or nearer is the one it takes, ahead of whatever single beaker is nearest.
#define BOT_BEAKER_BOX_NEAR 20
/// How far from the ChemMaster a dirty beaker lying about is still Chemistry's to rinse.
#define BOT_BEAKER_LAB_REACH 10

/// Whether this job makes medicine in its spare time: the Chemist, and the doctors with nothing else to do (try_medical_round(), treat_patient.dm).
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

/// The nearest working chemistry dispenser in Medbay (not the bar's or the mutagen one) within BOT_CHEM_REACH, and not one it or the medical channel has found flat.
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

/// The nearest ChemMaster in Medbay (not the condiment one) within BOT_CHEM_REACH.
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

/// Where to stand to reach the fridge F from the room the ChemMaster M is in, nearest M, or null if nowhere in there will do.
/// MetaStation's chemical fridge is set in the wall between Chemistry and Medbay with a table in front of it on the lab side. Walking to it
/// went to the one straight-on tile, Medbay's, out through the airlock and back every batch (Bot Shift night4). A player in the lab reaches
/// it across the corner of the table.
/proc/bot_fridge_spot(atom/F, atom/M)
	var/area/lab = get_area(M)
	var/turf/best
	for(var/turf/open/T in orange(1, F))
		if(get_area(T) != lab || is_blocked_turf(T, TRUE) || (locate(/obj/machinery/door) in T) || !T.Adjacent(F, F))
			continue
		if(!best || get_dist(M, T) < get_dist(M, best))
			best = T
	return best

/// An empty beaker it's carrying, in a hand, a pocket or the bag, or inside a box in the bag (not a drinks bottle: bot_counts_as(), bot_knowledge.dm).
/datum/bot_brain/proc/find_empty_beaker()
	for(var/obj/item/reagent_containers/glass/beaker/B in owner.GetAllContents())
		if((!B.reagents || !B.reagents.total_volume) && bot_counts_as(B.type, /obj/item/reagent_containers/glass/beaker)) //not an empty drinks bottle (bot_knowledge.dm)
			return B
	return null

/// Whether a beaker holds something somebody means to use: cryoxadone for the cryo tubes (goals/treat_patient.dm), or the cure a patient is
/// waiting for (goals/sabotage_virus.dm).
/datum/bot_brain/proc/beaker_is_kept(obj/item/reagent_containers/B)
	var/datum/reagents/R = B.reagents
	if(!R?.total_volume)
		return FALSE
	if(R.has_reagent(/datum/reagent/medicine/cryoxadone) || R.has_reagent(/datum/reagent/medicine/clonexadone) || R.has_reagent(/datum/reagent/medicine/pyroxadone))
		return TRUE
	return wanted_cure && R.has_reagent(wanted_cure)

/// Whether some other bot set this down for a moment (a hand wanted for something else, make_hand_free()): a brew of theirs part way through,
/// and not for anybody to pour away.
/datum/bot_brain/proc/beaker_set_down_by_another(obj/item/B)
	for(var/datum/bot_brain/other as anything in GLOB.bot_brains)
		if(other != src && !QDELETED(other) && (B in other.set_down_items))
			return TRUE
	return FALSE

/// A beaker with something left in it that it can rinse out for a brew: one it carries (what a batch given up leaves, a doctor's sample),
/// failing that one set down in the lab (load_beaker_into_dispenser() sets one somebody left in the machine down on the side). Not what this
/// brew has in the dispenser or on the go, one inside a grenade, or one somebody's keeping (beaker_is_kept()). By the middle of a shift
/// these were all that was left of Medbay's beakers (bm5_ev1 run12: six medics, one printed beaker, 52 batches given up).
/datum/bot_brain/proc/beaker_to_rinse(obj/machinery/chem_master/M)
	glance_at_items()
	var/datum/bot_goal/synthesize_medicine/brewing = current_goal
	var/list/in_use = list(brew_beaker_override)
	if(istype(brewing))
		in_use += brewing.loaded_beaker
		for(var/number in brewing.numbered_beakers)
			in_use += brewing.numbered_beakers[number]
	for(var/obj/item/reagent_containers/glass/beaker/B in owner.GetAllContents(/obj/item/reagent_containers/glass/beaker))
		if((B in in_use) || !B.reagents?.total_volume || istype(B.loc, /obj/item/grenade) || beaker_is_kept(B) || !bot_counts_as(B.type, /obj/item/reagent_containers/glass/beaker))
			continue
		return B
	if(!M)
		return null
	var/obj/item/reagent_containers/glass/beaker/nearest
	for(var/obj/item/reagent_containers/glass/beaker/B as anything in bot_instances_of(/obj/item/reagent_containers/glass/beaker))
		if(QDELETED(B) || !isturf(B.loc) || B.anchored || !B.reagents?.total_volume || B.z != M.z || get_dist(M, B) > BOT_BEAKER_LAB_REACH || !is_medbay_chemistry(B))
			continue
		if(beaker_is_kept(B) || !bot_counts_as(B.type, /obj/item/reagent_containers/glass/beaker) || !knows_of(B) || beaker_set_down_by_another(B))
			continue
		if(!nearest || get_dist(owner, B) < get_dist(owner, nearest))
			nearest = B
	return nearest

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
	/// The batch: a GLOB.bot_medicine_recipes entry or a brew (GLOB.bot_brews, goals/chem_lab.dm, or one the planner worked out).
	var/list/recipe
	var/obj/machinery/chem_dispenser/dispenser
	var/obj/machinery/chem_master/master
	var/atom/fridge //may stay null - see find_reachable_chem_fridge()
	/// The pills, patches or bottles it has just made and got hold of, on their way to the fridge.
	var/list/produced_items
	/// The beaker this batch put in the dispenser: anything else in there is somebody's left behind
	var/obj/item/reagent_containers/loaded_beaker
	/// Made for the bag, not the fridge (goals/chem_lab.dm).
	var/for_self = FALSE

/// Picks the batch and the machines for it: what the saboteur or the cure wants, what somebody ordered or asked for, what Medbay went without, what's short in the fridge,
/// what the chemist keeps for itself, and last one of the three hand-written medicines. A full fridge is a job done (five minutes' wait). Leaves the target null with no
/// dispenser or ChemMaster of Medbay's to be had, or while a give-up's wait is on (chemistry_open_to_work()).
/datum/bot_goal/synthesize_medicine/resolve_target(datum/bot_brain/bot)
	if(!bot.chemistry_open_to_work())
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
		bot.chemistry_blocked_until = world.time + 10 SECONDS //an order's plan still being worked out: a look again in a moment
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
	// The last of the dispenser's energy (as the screen showed it when it was last at the machine) is for orders, what a doctor went without and
	// its own kit, not more stock: bm5_ev1 had stock batches take it to nothing and then every chemist walk over to a flat dispenser, 100 times in twelve shifts
	var/reserve_only = bot.chemistry_reserve_only(D)
	if(!reserve_only)
		recipe = recipe || bot.brew_for_shortage(fridge, M)
	if(!recipe && (stock >= BOT_MEDICINE_STOCK || reserve_only))
		bot.chemistry_blocked_until = world.time + 5 MINUTES //a full fridge (BOT_MEDICINE_STOCK of them) is a job done, and so is the stock the energy allows: not another look for a while
		return
	recipe = recipe || bot.pick_medicine_recipe() //what it always made
	dispenser = D
	master = M
	target = D

/// A brew in stages (goals/chem_lab.dm), or the plain dispense, ChemMaster and fridge round.
/datum/bot_goal/synthesize_medicine/get_strategies(datum/bot_brain/bot)
	if(recipe["stages"])
		return list(new /datum/bot_strategy/brew(src, bot)) //goals/chem_lab.dm
	return list(new /datum/bot_strategy/synthesize(dispenser, master, fridge))

/// A doctor and a chemist with no beaker between them used to start on this, find there was none, and start again
/// a second later - a few hundred times a shift. And two minutes on, the same again: what stopped a batch (no beakers, a flat dispenser, a
/// machine in use) hasn't gone in two minutes, so each give-up with no batch made in between doubles the wait, up to ten minutes
/// (bm5_ev1: one chemist gave it up 14 times in 30 minutes, every two).
/datum/bot_goal/synthesize_medicine/on_give_up(datum/bot_brain/bot)
	bot.release_chem_machines() //the heater and ChemMaster it had claimed
	bot.chemistry_giveups++
	bot.chemistry_gave_up_at = world.time
	bot.chemistry_blocked_until = world.time + min(BOT_CHEM_RETRY_FIRST * (2 ** (bot.chemistry_giveups - 1)), BOT_CHEM_RETRY_LAST)
	bot.brew_beaker_override = null //goals/chem_lab.dm
	// Its beaker back out of the machine. Left in, the next chemist was handed it, half full of this batch: the dispenser
	// had no room for their recipe, they gave up too and left it there in turn (40 batches given up in a three-shift batch,
	// "wouldn't give me" carbon, oxygen, water...).
	if(loaded_beaker && !QDELETED(loaded_beaker) && dispenser && !QDELETED(dispenser) && dispenser.beaker == loaded_beaker && bot.owner.Adjacent(dispenser))
		dispenser.replace_beaker(bot.owner)
	loaded_beaker = null

/datum/bot_brain
	/// Until when it doesn't start on a batch again (a give-up, a full fridge, a plan still being worked out).
	var/chemistry_blocked_until = 0
	/// Batches given up since it last made one.
	var/chemistry_giveups = 0
	/// When it last gave one up.
	var/chemistry_gave_up_at = 0
	/// Dispenser (weakref) -> list(units of energy on its screen, the most it holds, when it looked) at its last batch there (note_if_dispenser_flat()).
	var/list/dispenser_screen_seen

/// Whether the dispenser's energy, as the screen showed it the last time this bot was at the machine, is down to the share kept for orders.
/datum/bot_brain/proc/chemistry_reserve_only(obj/machinery/chem_dispenser/D)
	var/list/seen = LAZYACCESS(dispenser_screen_seen, WEAKREF(D))
	return seen && world.time < seen[3] + BOT_CHEM_SCREEN_MEMORY && seen[1] < seen[2] * BOT_CHEM_RESERVE

/// Whether it'll start a batch now: not while a give-up's wait (or a full fridge's) is on. Somebody's asked for a medicine and a batch is wanted
/// regardless of a full fridge, and after a give-up it's tried again once the first wait is over, whatever the doubled one says: the
/// asker doesn't wait ten minutes because a beaker was missing the first time.
/datum/bot_brain/proc/chemistry_open_to_work()
	if(world.time >= chemistry_blocked_until)
		return TRUE
	return length(GLOB.bot_chem_wants) && world.time >= chemistry_gave_up_at + BOT_CHEM_RETRY_FIRST

/// A batch made resets the give-up count; an order is noted as filled, a beaker for somebody is carried over to them, and it's on to the next thing in the medical round.
/datum/bot_goal/synthesize_medicine/on_success(datum/bot_brain/bot)
	bot.release_chem_machines()
	bot.chemistry_giveups = 0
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
	/// The fridge for what it makes, if there's one it can reach.
	var/atom/fridge

/// The hand-written medicines' steps: a bag and a beaker, the dispenser, the ChemMaster, the pills or patches, and the fridge.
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
		to_fridge.step_target = bot_fridge_spot(F, M) || F
		steps += to_fridge
		steps += new /datum/bot_step/store_products(F)

/datum/bot_strategy/synthesize/is_feasible(datum/bot_brain/bot)
	return dispenser && !QDELETED(dispenser) && master && !QDELETED(master)

/// An empty beaker on it for the brew, whichever way a player gets one. In the order a chemist would: what it carries, a dirty one rinsed out
/// at the ChemMaster (a gave-up batch's and a leftover somebody set down are all that's left of Medbay's beakers by the middle of a
/// shift), a loose one or a box of them to take (Chemistry's table has two boxes of seven), then a print at the techfab, as many as
/// the brew has beaker steps left. Batch bm5_ev1 (2026-12-01): 80 batches given up for "no empty beaker" (52 in one shift: four chemists
/// making a grenade each, two beakers a time, the techfab out of glass after one print), and a chemist printing one beaker a trip to
/// the techfab, twenty tiles off, and walking back with it, six times in two minutes (Jude Marlowe, run11).
/datum/bot_step/ensure_beaker
	/// Whether it has gone for a loose beaker or a box of them (once).
	var/tried_fetch = FALSE
	/// Whether it has been to the techfab (once).
	var/tried_print = FALSE
	/// Dirty beakers it has gone to rinse (or taken up to rinse): a few, not every one in the lab.
	var/rinses = 0
	/// The lathe a beaker's being printed at, and how long it's been waited on.
	var/obj/machinery/rnd/production/printed_at
	/// Looks at the lathe for a print that hasn't turned up yet.
	var/print_waits = 0
	/// How many it printed there, and how many of those it has taken off the lathe so far.
	var/prints_wanted = 0
	/// Of those, how many it has taken off the lathe.
	var/prints_taken = 0

/// Any beaker still on the lathe from a print taken, then an empty one on it put in the bag, else rinsed, fetched or printed (fetch_one()).
/datum/bot_step/ensure_beaker/execute(datum/bot_brain/bot)
	var/taking = take_what_printed(bot)
	if(taking)
		return taking
	var/obj/item/reagent_containers/glass/beaker/have = spare_beaker(bot)
	if(have)
		// Into the bag, not left in the hand: the next thing the brew picked up (the grenade case, the cable, the box of syringes) had it set
		// down to free the hand, and it was "no empty beaker on me" back at the dispenser (bag_brew_part(), goals/chem_lab.dm).
		bot.bag_brew_part(have)
		if(!bot.on_this_step(src))
			return GOAL_STEP_PENDING //the bag took a moment, and the brew has gone since
		return GOAL_STEP_SUCCESS
	return fetch_one(bot)

/// The empty beaker this step is after, if it has one on it. (use_beaker, goals/chem_lab.dm, wants one that isn't another number's.)
/datum/bot_step/ensure_beaker/proc/spare_beaker(datum/bot_brain/bot)
	return bot.find_empty_beaker()

/// What it printed, still on the lathe with the bot stood at it: each one taken, a click apart. A step result when one's being taken,
/// null when there's none to take. Before this a print of two left the second on the lathe, a trip back for it later.
/datum/bot_step/ensure_beaker/proc/take_what_printed(datum/bot_brain/bot)
	if(QDELETED(printed_at) || prints_taken >= prints_wanted)
		return null
	for(var/obj/item/reagent_containers/glass/beaker/B in get_turf(printed_at))
		if(!B.reagents.total_volume)
			prints_taken++
			return bot.suspend_goal_for(new /datum/bot_goal/take_item/exact(B)) ? GOAL_STEP_PENDING : null
	return null

/// No empty beaker on it: rinse, fetch or print one. The step result.
/datum/bot_step/ensure_beaker/proc/fetch_one(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/brewing = bot.current_goal
	// A dirty one first, with the machine to rinse it at right here: it's seconds' work against a walk across the station.
	if(istype(brewing) && brewing.master && rinses < BOT_BEAKER_RINSES)
		var/obj/item/reagent_containers/glass/beaker/dirty = bot.beaker_to_rinse(brewing.master)
		if(dirty)
			rinses++
			var/datum/bot_goal/sub = bot.is_carried_deep(dirty) ? new /datum/bot_goal/rinse_beaker(brewing.master, dirty) : new /datum/bot_goal/take_item/exact(dirty)
			if(bot.suspend_goal_for(sub))
				bot_log(bot, "no empty beaker about - [istype(sub, /datum/bot_goal/rinse_beaker) ? "rinsing out" : "taking"] [dirty]")
				return GOAL_STEP_PENDING
	if(!tried_fetch)
		tried_fetch = TRUE
		bot.bag_brew_part(bot.brew_beaker()) //for a second beaker: the first, with the brew in it, isn't what goes down for it
		if(!bot.on_this_step(src))
			return GOAL_STEP_PENDING
		if(bot.suspend_goal_for(new /datum/bot_goal/acquire_item_type/beaker()))
			return GOAL_STEP_PENDING
	// None to be had: by the middle of a shift every beaker in Chemistry has something in it, and a chemist with none gave the batch up,
	// 33 times in twelve shifts. A player prints one: Medbay's techfab makes them, out of a little glass.
	if(!QDELETED(printed_at) && !prints_taken)
		if(++print_waits <= BOT_BEAKER_PRINT_WAITS) //it takes the lathe a moment
			addtimer(CALLBACK(src, PROC_REF(look_again), bot, bot.current_goal), 1 SECONDS)
			return GOAL_STEP_PENDING
	else if(!tried_print)
		tried_print = TRUE
		var/datum/design/D = SSresearch.techweb_design_by_id("beaker")
		var/obj/machinery/rnd/production/L = D && bot.lathe_for(D) //goals/powergame.dm
		if(L)
			// As many as the brew has beaker steps left, glass allowing: a grenade wants two, and a trip to the techfab for each was the walk
			// Chemistry -> Sleeper -> Chemistry six times in a few minutes (bm5_ev1 run11)
			var/want = clamp(beakers_still_needed(bot), 1, BOT_BEAKER_PRINT_MAX)
			var/datum/component/material_container/stores = L.materials?.mat_container
			while(want > 1 && !stores?.has_materials(D.materials, want))
				want--
			if(bot.suspend_goal_for(new /datum/bot_goal/print_design/beaker(L, D, want)))
				printed_at = L
				prints_wanted = want
				bot_log(bot, "no empty beaker about - printing [want == 1 ? "one" : "[want]"] at [L]")
				return GOAL_STEP_PENDING
	bot_log(bot, "no empty beaker reachable to synthesize medicine with")
	return GOAL_STEP_FAIL

/// How many beakers the brew in hand still has steps for, this one included: an "ensure_beaker" for each second beaker, and a
/// "use_beaker" for each of the numbered ones it hasn't got hold of yet.
/datum/bot_step/ensure_beaker/proc/beakers_still_needed(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/G = bot.current_goal
	var/list/numbers = list()
	. = 0
	for(var/i in max(bot.current_step_index, 1) to length(bot.current_strategy?.steps))
		var/datum/bot_step/other = bot.current_strategy.steps[i]
		if(istype(other, /datum/bot_step/use_beaker))
			var/datum/bot_step/use_beaker/numbered = other
			if(!numbers[numbered.number] && !LAZYACCESS(G?.numbered_beakers, numbered.number))
				numbers[numbered.number] = TRUE
				.++
		else if(istype(other, /datum/bot_step/ensure_beaker))
			.++
	return max(., 1)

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

/// Nothing chained: it's back to the brew (suspend_goal_for()).
/datum/bot_goal/print_design/beaker/on_success(datum/bot_brain/bot)
	return //back to the brew (suspend_goal_for())

/// Nothing: not the R&D bench's business.
/datum/bot_goal/print_design/beaker/on_give_up(datum/bot_brain/bot)
	return //not the R&D bench's business

/// A beaker for a brew, from wherever there's one to be had: loose and empty, or out of a box of them. Chemistry's table has two boxes of seven
/// and Medbay's storage another, and the fetch only ever looked for loose beakers and lockers: a chemist walked the station for single
/// beakers (30 tiles to Xenobiology's, Jude Marlowe bm5_ev1 run11) and printed one a trip with the boxes in the room. A player takes the box.
/datum/bot_goal/acquire_item_type/beaker
	item_type = /obj/item/reagent_containers/glass/beaker
	empty_only = TRUE
	lawful = TRUE //one of Medbay's, or one lying about - not the kitchen's or Robotics'
	doing = "getting a beaker"

/datum/bot_goal/acquire_item_type/beaker/nearest_lawful_source(datum/bot_brain/bot)
	var/atom/box = nearest_beaker_box(bot)
	if(box && get_dist(bot.owner, box) <= BOT_BEAKER_BOX_NEAR)
		return box
	return ..() || box

/// The nearest box lying about (on a table, a shelf or the floor) with an empty beaker in it that the bot knows of and can walk to.
/datum/bot_goal/acquire_item_type/beaker/proc/nearest_beaker_box(datum/bot_brain/bot)
	var/atom/best
	var/best_dist
	for(var/obj/item/reagent_containers/glass/beaker/B as anything in bot_instances_of(item_type))
		var/obj/item/storage/box = B.loc
		if(!istype(box) || QDELETED(box) || QDELETED(B) || !isturf(box.loc) || box.anchored || box.z != bot.owner.z)
			continue
		if(!will_do(B) || !bot.knows_of(B) || !can_stand_at(bot, box) || bot.on_a_shuttle_without_me(box))
			continue
		var/dist = get_dist(bot.owner, box)
		if(best && dist >= best_dist)
			continue
		if(!bot.can_walk_lawfully_to(box))
			continue
		best = box
		best_dist = dist
	return best

/// A dirty beaker down the ChemMaster's drain, the way a player clears one: in, the transfer panel's "destroy", out again.
/datum/bot_goal/rinse_beaker
	lawful = TRUE
	doing = "rinsing out a beaker"
	var/obj/item/reagent_containers/glass/beaker/dirty

/datum/bot_goal/rinse_beaker/New(obj/machinery/chem_master/M, obj/item/reagent_containers/glass/beaker/B)
	. = ..()
	target = M
	dirty = B

/datum/bot_goal/rinse_beaker/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/rinse/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/rinse_dirty_beaker())
	return list(S)

/datum/bot_strategy/rinse/is_feasible(datum/bot_brain/bot)
	var/datum/bot_goal/rinse_beaker/G = bot.current_goal
	return istype(G) && G.target && !QDELETED(G.target) && G.dirty && !QDELETED(G.dirty)

/// At the ChemMaster with the dirty beaker: in, its leftovers down the drain, out into the hand. A person's beat between the clicks.
/datum/bot_step/rinse_dirty_beaker/execute(datum/bot_brain/bot)
	var/datum/bot_goal/rinse_beaker/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	var/obj/machinery/chem_master/M = G.target
	var/obj/item/reagent_containers/glass/beaker/B = G.dirty
	if(QDELETED(M) || QDELETED(B) || !bot.is_carried_deep(B) || !bot.owner.Adjacent(M))
		return GOAL_STEP_FAIL
	if(M.beaker) //somebody's batch is in it: not theirs to pour away
		bot_log(bot, "[M] has [M.beaker] in it - not rinsing [B] there")
		return GOAL_STEP_FAIL
	bot.use_item_on(B, M)
	if(QDELETED(M) || M.beaker != B)
		bot_log(bot, "[B] wouldn't go in [M]")
		return GOAL_STEP_FAIL
	bot.human_pause(M)
	if(QDELETED(M) || M.beaker != B || !bot.owner.Adjacent(M))
		return GOAL_STEP_FAIL
	bot_log(bot, "rinsing out [B] ([round(B.reagents.total_volume)]u of [B.reagents.get_master_reagent_name()] in it)")
	bot.empty_master_beaker(M)
	bot.human_pause(M)
	if(!QDELETED(M) && M.beaker == B && bot.owner.Adjacent(M))
		bot.owner.face_atom(M)
		bot.press(M, "eject") //goals/reaction_planner.dm: replace_beaker(usr), the clean beaker into the hand
	bot_tally("beakers rinsed")
	return (!QDELETED(B) && !B.reagents.total_volume) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_step/load_beaker_into_dispenser
	var/obj/machinery/chem_dispenser/dispenser
	/// A fresh beaker, with the first one set aside (goals/chem_lab.dm).
	var/fresh = FALSE

/// The dispenser to load, and whether it wants a fresh empty beaker (a new batch) or the one with the brew in it.
/datum/bot_step/load_beaker_into_dispenser/New(obj/machinery/chem_dispenser/D, use_fresh = FALSE)
	. = ..()
	dispenser = D
	fresh = use_fresh

/// The beaker into the dispenser's slot, and the goal told which it is. Somebody else's in it is taken out and set down on the side first. Each way it can fail says so in the log.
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
	var/obj/item/reagent_containers/glass/beaker/B = fresh ? bot.find_empty_beaker() : (bot.brew_beaker() || bot.recover_brew_beaker()) //part way through a brew, it has something in it already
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
	/// What's still to be poured: reagent type -> units for a 100u beaker. Null before the first pour.
	var/list/pending
	/// One stage of a brew, for a 100u beaker, instead of the recipe's ingredients.
	var/list/stage_amounts
	/// What those amounts are multiplied by for the beaker in the machine (its size over 100).
	var/scale = 1

/// The dispenser, and (for a stage of a brew) the amounts for a 100u beaker.
/datum/bot_step/dispense_ingredients/New(obj/machinery/chem_dispenser/D, list/amounts)
	. = ..()
	dispenser = D
	stage_amounts = amounts

/// Reads the dispenser's energy first, for this stage and every pour after it (note_if_dispenser_flat(), brew_pours_after()); then the pours, one at a time.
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
		if(bot.note_if_dispenser_flat(dispenser, total + bot.brew_pours_after(src, scale))) //goals/reaction_planner.dm: the screen read before the first pour, for all of the brew's
			pending = null
			return GOAL_STEP_FAIL
	return dispense_next(bot)

/// The next ingredient out of the dispenser into its beaker, as many units as the recipe says. A refusal gives the batch up (and a flat dispenser is noted).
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

/// The window's eject button, a moment after the last pour: the beaker out of the dispenser into the hand.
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
	if(!bot.settle_at(dispenser)) //a tile off, the eject drops the beaker on the floor
		return GOAL_STEP_FAIL
	bot.owner.face_atom(dispenser)
	bot.press(dispenser, "eject") //goals/reaction_planner.dm: replace_beaker(usr)
	return GOAL_STEP_SUCCESS

/// The brew's beaker into the ChemMaster. With somebody else's batch in it (two chemists, one ChemMaster) it waits its turn, as the heater's
/// users do, and past that takes the stale beaker out and sets it down on the side. It used to count any beaker in the machine as its own,
/// make its pills out of the other's batch, "the mix didn't yield any [medicine]" (25 times in bm5_ev1) and pour away what was there.
/datum/bot_step/load_beaker_into_master
	var/obj/machinery/chem_master/master
	/// Its own beaker's in the machine (this step put it there).
	var/loaded = FALSE
	/// When it stops waiting for the beaker that's in the machine to be taken out (0 until it first finds one).
	var/waits_until = 0

/datum/bot_step/load_beaker_into_master/New(obj/machinery/chem_master/M)
	. = ..()
	master = M

/// Waits for the ChemMaster to be free, and loads the brew's beaker; the beaker it finds is only its own if this step (or the batch) put it there.
/datum/bot_step/load_beaker_into_master/execute(datum/bot_brain/bot)
	if(!master || QDELETED(master))
		return GOAL_STEP_FAIL
	var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
	if(master.beaker && (loaded || (istype(goal) && master.beaker == goal.loaded_beaker) || master.beaker == bot.brew_beaker_override))
		return GOAL_STEP_SUCCESS //its own, already in
	if(!bot.owner.Adjacent(master))
		return GOAL_STEP_FAIL
	if(master.beaker || !bot.chem_machine_free_for_me(master))
		if(!waits_until)
			waits_until = world.time + BOT_CHEM_QUEUE_WAIT
			bot_log(bot, "[master] has somebody's [master.beaker || "batch about to go in"] in it - waiting my turn")
		if(world.time < waits_until)
			addtimer(CALLBACK(src, PROC_REF(look_again), bot, bot.current_goal), 2 SECONDS)
			return GOAL_STEP_PENDING
	if(master.beaker)
		var/obj/item/reagent_containers/left = master.beaker
		master.replace_beaker(bot.owner)
		if(left.loc == bot.owner)
			bot.owner.dropItemToGround(left)
		bot_log(bot, "took [left] ([round(left.reagents?.total_volume)]u in it) somebody left in [master] out and set it down")
		if(master.beaker)
			return GOAL_STEP_FAIL
	var/obj/item/reagent_containers/glass/beaker/B = bot.brew_beaker() || bot.recover_brew_beaker()
	if(!B)
		bot_log(bot, "no beaker with the brew in it on me to put in [master]")
		return GOAL_STEP_FAIL
	bot.claim_chem_machine(master) //before the beat it takes to put it in: another chemist looking now finds it taken
	bot.use_item_on(B, master)
	loaded = master.beaker == B
	if(!loaded)
		bot.release_chem_machine(master)
	return loaded ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// The wait's over, or the machine's free: the same step again.
/datum/bot_step/load_beaker_into_master/proc/look_again(datum/bot_brain/bot, datum/bot_goal/goal)
	if(QDELETED(bot) || bot.current_goal != goal || bot.current_strategy?.steps?[bot.current_step_index] != src)
		return
	var/result = execute(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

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

/// The ChemMaster's own buttons: the medicine into the buffer, the rest of the beaker down the drain, the beaker out, then pills, patches or a bottle, and what it can carry gathered up.
/datum/bot_step/produce_medicine/execute(datum/bot_brain/bot)
	. = make_the_batch(bot)
	bot.release_chem_machine(master) //the ChemMaster's free for the next chemist

/// What else is in the buffer, back into the (emptied) beaker and down the drain, so it isn't made into the pills: the buffer is the machine's, not the
/// beaker's, and what an earlier batch left in it goes into whatever is made next. Beaker-sized lots, up to three, if it won't take it all at once.
/datum/bot_step/produce_medicine/proc/clear_leftovers(datum/bot_brain/bot, reagent_type)
	for(var/lots in 1 to BOT_BUFFER_LOTS)
		var/list/others = list()
		for(var/datum/reagent/R in master.reagents.reagent_list)
			if(R.type != reagent_type)
				others[R.type] = R.volume
		if(!others.len || QDELETED(master) || !master.beaker || !bot.settle_at(master))
			return
		if(!master.mode)
			bot.press(master, "toggleMode") //its buttons move the buffer to the beaker when it's set to transfer
		bot_log(bot, "[master]'s buffer has somebody's leftovers in it ([others.len] other reagent\s): into the beaker and down the drain")
		for(var/other in others)
			bot.press(master, "transfer", list("id" = "[other]", "amount" = others[other], "to" = "beaker"))
		bot.empty_master_beaker(master)

/// The buttons, as above.
/datum/bot_step/produce_medicine/proc/make_the_batch(datum/bot_brain/bot)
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
	if(!bot.settle_at(master))
		return GOAL_STEP_FAIL
	bot.press(master, "transfer", list("id" = "[reagent_type]", "amount" = amount, "to" = "buffer"))
	bot.empty_master_beaker(master)
	if(!hurry)
		clear_leftovers(bot, reagent_type)
		bot.human_pause(master)
	if(!bot.settle_at(master))
		return GOAL_STEP_FAIL
	bot.press(master, "eject") //hands the (now clean) beaker back for reuse

	var/form = goal.recipe["form"] == "patch" ? "patch" : (goal.recipe["form"] == "bottle" ? "bottle" : "pill")
	var/form_max = form == "patch" ? 40 : (form == "bottle" ? 30 : 50) //what one of each holds, in units (the ChemMaster's own limits: pill 50, patch 40, bottle 30)
	// What the buffer holds, counted, not what its total says. A quarter of the multi-pill batches in bm5_after_1 (167 of 413 batches) came out
	// with a last pill that had nothing in it ("transferred reagents (no reagents)" in attack.log), a batch of three with two doses in it.
	var/in_buffer = 0
	for(var/datum/reagent/in_it in master.reagents.reagent_list)
		in_buffer += in_it.volume
	if(abs(in_buffer - master.reagents.total_volume) > 0.5)
		bot_log(bot, "[master]'s buffer holds [round(in_buffer, 0.1)]u but its total says [round(master.reagents.total_volume, 0.1)]u")
		master.reagents.update_total()
	var/vol_each = min(goal.recipe["dose"] || 20, in_buffer, form_max)
	// More than five doses' worth in the buffer: bigger doses rather than leave the rest to be in the next pill (the buffer's mixed into
	// whatever's made next), as long as that's well under what overdoses
	var/datum/reagent/made = GLOB.chemical_reagents_list[reagent_type]
	var/dose_cap = (made && made.overdose_threshold) ? max(vol_each, made.overdose_threshold * 0.8) : form_max
	vol_each = max(vol_each, min(CEILING(in_buffer / 5, 1), form_max, dose_cap))
	var/produce_amount = clamp(round(in_buffer / max(vol_each, 1)), 1, 5) //the "create" button makes one to five at a go
	// The whole buffer in the batch, split evenly, as the window's "auto" does. Rounded down to whole doses, what was over stayed in the buffer and
	// went down the drain as somebody's leftovers before the next batch: 5u of every 45u of tricordrazine, nine drains in 36 s (Bot Shift fin1205b
	// run7, Jean Kovac). One pill more, and smaller, if the split would come to too much in each.
	var/dose_most = min(form_max, dose_cap)
	if(in_buffer / produce_amount > dose_most && produce_amount < 5)
		produce_amount++
	if(in_buffer / produce_amount <= dose_most)
		vol_each = in_buffer / produce_amount
	var/turf/here = master.drop_location()
	var/list/there_before = list()
	for(var/obj/item/reagent_containers/C in here)
		there_before += C
	if(!hurry)
		bot.human_pause(master)
	if(!bot.settle_at(master))
		return GOAL_STEP_FAIL //the machine won't make anything for somebody not beside it
	bot.press(master, "create", list("type" = form, "amount" = produce_amount, "volume" = vol_each, "name" = goal.recipe["label"]))
	var/list/fresh = list()
	var/empty = 0
	for(var/obj/item/reagent_containers/P in here)
		if(!(P in there_before))
			if(P.reagents && P.reagents.total_volume < 0.5) //a pill with nothing in it is no medicine: not carried to the fridge for a doctor to take
				empty++
				qdel(P)
				continue
			fresh += P
	bot_log(bot, "made [produce_amount] of [round(vol_each, 0.1)]u from [round(in_buffer, 0.1)]u in the buffer: [fresh.len] with something in them[empty ? ", [empty] empty (thrown away)" : ""]")
	// Carried onward to the fridge (store_products): only what it got hold of. Everything made was on the list, and what it couldn't carry
	// was looked for at the fridge from across the room ("isn't on me and is out of reach").
	var/list/produced = bot.gather_products(fresh)
	goal.produced_items = produced
	bot_log(bot, "produced [fresh.len]x [goal.recipe["label"]] [goal.recipe["form"]][produced.len >= fresh.len ? "" : (produced.len ? " (carried [produced.len] of them)" : " (couldn't carry any of it)")]")
	return fresh.len ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_step/store_products
	var/atom/fridge
	/// Whether the chemistry bag's been emptied into the fridge on this visit (once).
	var/emptied_bag = FALSE

/datum/bot_step/store_products/New(atom/F)
	. = ..()
	fridge = F

/// What it made into the fridge (the bag emptied into it at one click), except what it keeps for itself (keeps_for_self(), chem_lab.dm).
/datum/bot_step/store_products/execute(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
	emptied_bag = FALSE
	if(!fridge || QDELETED(fridge) || !goal.produced_items || !goal.produced_items.len)
		return GOAL_STEP_SUCCESS //nothing left to store - not a failure, the medicine still exists (on the bot or the floor)
	if(!bot.owner.Adjacent(fridge))
		return GOAL_STEP_FAIL
	return store_next(bot)

/// The next one in, a click's pause apart.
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
#undef BOT_CHEM_RETRY_FIRST
#undef BOT_CHEM_RETRY_LAST
#undef BOT_CHEM_RESERVE
#undef BOT_CHEM_SCREEN_MEMORY
#undef BOT_BEAKER_RINSES
#undef BOT_BEAKER_PRINT_MAX
#undef BOT_BUFFER_LOTS
#undef BOT_BEAKER_PRINT_WAITS
#undef BOT_BEAKER_BOX_NEAR
#undef BOT_BEAKER_LAB_REACH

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
