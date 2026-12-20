// The chem lab, past pills straight off the dispenser (goals/synthesize_medicine.dm).
//
//  - Brews come in stages: dispense, heat or cool, pressurise, spin, dispense some more. Each is a walk to the machine, the beaker in,
//    the machine worked the way its panel does it, the beaker out. The heater is on every map; the pressure chamber and the centrifuge
//    (lcasschem.dm) are only on the Hippie map, and without them a chemist makes what it can.
//  - A chemist also makes things for itself, and how far that goes is the chemist: everybody keeps a couple of heals, an antag hunter
//    or a paranoid one knockouts on top, and the ones that way inclined something lethal. The most serious of them go to the trouble of
//    the nerve agent. Knockouts and lethals go into syringes, and it brings a syringe gun.
//  - What's on it gets used (try_chem_weapon()): a knockout in anybody it's fighting, a lethal only where Space Law allows lethal force
//    (bot_may_use_lethal_force(), bot_law.dm), and never on somebody it's already dosed.
//  - The paranoid and the powergamers go one further: a smoke grenade full of knockout. Smoke doesn't care who it's on, so it's kept for
//    a real fight, thrown from a distance, with nobody friendly by them (try_smoke_grenade()).

#define BOT_CHEM_HEAL "heal"
#define BOT_CHEM_KNOCKOUT "knockout"
#define BOT_CHEM_LETHAL "lethal"
#define BOT_CHEM_GRENADE "grenade"
/// An explosive grenade for a nanosuit (goals/fight_the_suit.dm)
#define BOT_CHEM_SUIT "suit"
/// The longest a machine gets to do what it's asked.
#define BOT_CHEM_MACHINE_LIMIT (2 MINUTES)
/// How far past the reading the heater is set for a stage wanted to the degree. Set one kelvin over, it crept up the last degree for a dozen
/// seconds with the superboom already made in it, and superboom left alone can go off by itself (gym, 2026-12-10).
#define BOT_CHEM_EXACT_MARGIN 3
/// Between one needle and the next.
#define BOT_NEEDLE_REST (6 SECONDS)
/// Times a bot jostled away from the machine it's working steps back up to it before it gives the batch up.
#define BOT_CHEM_STEP_BACKS 4

/// Amounts are for a 100u beaker and scale to whatever beaker there is. A stage is list("add", amounts), list("heat" or "cool", kelvin),
/// list("press", pressure), or list("spin"). `serious` is for the chemist who's really into it (pick_brew()).
GLOBAL_LIST_INIT(bot_brews, list(
	list("label" = "tricordrazine", "reagent" = /datum/reagent/medicine/tricordrazine, "kind" = BOT_CHEM_HEAL, "form" = "pill", "stages" = list(
		list("add", list(/datum/reagent/carbon = 20, /datum/reagent/oxygen = 10, /datum/reagent/consumable/sugar = 10, /datum/reagent/silicon = 20, /datum/reagent/nitrogen = 10, /datum/reagent/potassium = 10)),
	)),
	list("label" = "sodium fluoride", "reagent" = /datum/reagent/medicine/sodiumf, "kind" = BOT_CHEM_HEAL, "form" = "pill", "stages" = list(
		list("add", list(/datum/reagent/consumable/ethanol = 20, /datum/reagent/fluorine = 10)),
		list("heat", 320),
		list("add", list(/datum/reagent/sodium = 40)),
		list("heat", 470),
	)),
	list("label" = "aluminium fluorate", "reagent" = /datum/reagent/medicine/aluminiumf, "kind" = BOT_CHEM_HEAL, "form" = "pill", "stages" = list(
		list("add", list(/datum/reagent/consumable/ethanol = 20, /datum/reagent/fluorine = 10)),
		list("heat", 320),
		list("add", list(/datum/reagent/oxygen = 20, /datum/reagent/aluminium = 20)),
		list("cool", 230),
		list("press", 25),
	)),
	list("label" = "chloral hydrate", "reagent" = /datum/reagent/toxin/chloralhydrate, "kind" = BOT_CHEM_KNOCKOUT, "form" = "syringe", "stages" = list(
		list("add", list(/datum/reagent/consumable/ethanol = 20, /datum/reagent/chlorine = 60, /datum/reagent/water = 20)),
	)),
	list("label" = "sleep toxin", "reagent" = /datum/reagent/medicine/morphine, "kind" = BOT_CHEM_KNOCKOUT, "form" = "syringe", "stages" = list(
		list("add", list(/datum/reagent/carbon = 30, /datum/reagent/hydrogen = 30, /datum/reagent/consumable/ethanol = 15, /datum/reagent/oxygen = 15)),
		list("heat", 480),
	)),
	list("label" = "cyanide", "reagent" = /datum/reagent/toxin/cyanide, "kind" = BOT_CHEM_LETHAL, "form" = "syringe", "stages" = list(
		list("add", list(/datum/reagent/fuel = 10, /datum/reagent/carbon = 10, /datum/reagent/hydrogen = 40, /datum/reagent/nitrogen = 10, /datum/reagent/oxygen = 30)),
		list("heat", 380),
	)),
	list("label" = "sarin", "reagent" = /datum/reagent/toxin/sarin, "kind" = BOT_CHEM_LETHAL, "form" = "syringe", "serious" = TRUE, "stages" = list(
		list("add", list(/datum/reagent/water = 36, /datum/reagent/carbon = 18, /datum/reagent/aluminium = 1)),
		list("add", list(/datum/reagent/hydrogen = 15, /datum/reagent/carbon = 5, /datum/reagent/phosphorus = 5, /datum/reagent/oxygen = 5, /datum/reagent/fluorine = 10)),
		list("press", 26),
		list("heat", 700),
		list("cool", 430), //any hotter and the last step goes up in the chemist's face
		list("press", 95), //and the same at 100
		list("spin"),
	)),
	// For somebody who's asked (bot_collabs.dm): left in its beaker, on their counter.
	list("label" = "unstable mutagen", "reagent" = /datum/reagent/toxin/mutagen, "kind" = "order", "form" = "beaker", "stages" = list(
		list("add", list(/datum/reagent/uranium/radium = 20, /datum/reagent/phosphorus = 20, /datum/reagent/chlorine = 20)),
	)),
	// With the dispenser flat, what Botany sent over goes through the grinder. It comes out in the beaker.
	list("label" = "poppy bicaridine", "reagent" = /datum/reagent/medicine/bicaridine, "kind" = "poppy", "form" = "pill", "stages" = list(
		list("grind"),
	)),
	// Potassium and sugar in with the knockout, the phosphorus in a beaker of its own: they don't meet until the grenade goes off.
	list("label" = "knockout smoke", "reagent" = /datum/reagent/toxin/chloralhydrate, "kind" = BOT_CHEM_GRENADE, "form" = "grenade", "stages" = list(
		list("add", list(/datum/reagent/consumable/ethanol = 20, /datum/reagent/chlorine = 60, /datum/reagent/water = 20)),
		list("add", list(/datum/reagent/potassium = 20, /datum/reagent/consumable/sugar = 20)),
		list("second beaker", list(/datum/reagent/phosphorus = 20)),
	)),
	// For a nanosuit (the user's ruling, 2026-11-09: chemists make "super deadly" things against it): the saboteur's explosive, potassium
	// and water in beakers of their own (goals/sabotage_grenades.dm). Through the suit's bomb armour the heavy blast still does about 40
	// brute and 40 burn and puts it out for a couple of seconds. Gas, smoke and needles get nowhere: it's sealed and on its own air.
	list("label" = "explosive", "reagent" = /datum/reagent/potassium, "kind" = BOT_CHEM_SUIT, "form" = "grenade", "stages" = list(
		list("add", list(/datum/reagent/potassium = 100)),
		list("second beaker", list(/datum/reagent/water = 100)),
	)),
))

/// What each kind of chemist keeps on it: BOT_CHEM_* -> how many.
GLOBAL_LIST_INIT(bot_chemist_stock, list(
	BOT_STYLE_NORMAL = list(BOT_CHEM_HEAL = 2),
	BOT_STYLE_HOPPER = list(BOT_CHEM_HEAL = 2),
	BOT_STYLE_HUNTER = list(BOT_CHEM_HEAL = 3, BOT_CHEM_KNOCKOUT = 2),
	BOT_STYLE_PARANOID = list(BOT_CHEM_HEAL = 3, BOT_CHEM_KNOCKOUT = 2, BOT_CHEM_LETHAL = 1, BOT_CHEM_GRENADE = 1),
	BOT_STYLE_POWERGAMER = list(BOT_CHEM_HEAL = 4, BOT_CHEM_KNOCKOUT = 3, BOT_CHEM_LETHAL = 2, BOT_CHEM_GRENADE = 1),
	BOT_STYLE_ROBUST = list(BOT_CHEM_HEAL = 3, BOT_CHEM_KNOCKOUT = 2),
))

/datum/bot_brain
	/// When it can next use a needle on somebody.
	var/next_needle_time = 0

/// Reagent type -> BOT_CHEM_*.
/proc/bot_chem_kind(reagent_type)
	var/static/list/kinds
	if(!kinds)
		kinds = list(
			/datum/reagent/toxin/mutagen = null,
			/datum/reagent/medicine/bicaridine = BOT_CHEM_HEAL,
			/datum/reagent/medicine/kelotane = BOT_CHEM_HEAL,
			/datum/reagent/medicine/styptic_powder = BOT_CHEM_HEAL,
			/datum/reagent/medicine/silver_sulfadiazine = BOT_CHEM_HEAL,
		)
		for(var/list/brew in GLOB.bot_brews)
			if(brew["form"] != "grenade" && brew["form"] != "beaker" && brew["kind"] != "poppy") //what's in a grenade is what's in the knockout syringes
				kinds[brew["reagent"]] = brew["kind"]
	return kinds[reagent_type]

/// What a pill, a patch or a syringe is for, going by what's mostly in it.
/proc/bot_chem_kind_of(obj/item/reagent_containers/C)
	var/datum/reagent/R = C.reagents?.get_master_reagent()
	return R ? bot_chem_kind(R.type) : null

/// How many of this kind it's got on it.
/datum/bot_brain/proc/carried_chems(kind)
	. = 0
	if(kind == BOT_CHEM_GRENADE)
		return bot_ready_grenade() ? 1 : 0
	if(kind == BOT_CHEM_SUIT)
		for(var/obj/item/grenade/chem_grenade/G in owner.GetAllContents(/obj/item/grenade/chem_grenade))
			if(G.stage == GRENADE_READY && !G.active && bot_grenade_explosive(G) && !istype(G.loc, /obj/item/twohanded/spear/explosive)) //goals/sabotage_grenades.dm
				.++
		return
	for(var/obj/item/reagent_containers/C in owner.GetAllContents(/obj/item/reagent_containers))
		if((istype(C, /obj/item/reagent_containers/pill) || istype(C, /obj/item/reagent_containers/syringe)) && bot_chem_kind_of(C) == kind)
			.++

/// What this chemist means to keep on it, BOT_CHEM_* -> how many. Nothing, for anybody who isn't one. A mild one leaves the lethals alone.
/datum/bot_brain/proc/chem_wishlist()
	if(work_role() != "Chemist" && !(gym_run && job_is_chemist_for_gym))
		return null
	var/list/wanted = GLOB.bot_chemist_stock[hardened ? BOT_STYLE_PARANOID : playstyle]
	wanted = wanted.Copy()
	if(temper < 0.3)
		wanted -= BOT_CHEM_LETHAL
	// A nanosuit's been seen this shift (goals/security_tactics.dm): every chemist makes something for it, first, and the keen ones two.
	// The powergamers and the paranoid have one in the bag ahead of time anyway, just in case.
	var/keen = playstyle == BOT_STYLE_POWERGAMER || is_paranoid() || plays_robust() || playstyle == BOT_STYLE_HUNTER
	var/suit_grenades = length(GLOB.bot_suit_seen_at) ? (keen ? 2 : 1) : (playstyle == BOT_STYLE_POWERGAMER || is_paranoid() ? 1 : 0)
	if(suit_grenades && !owner.mind?.has_antag_datum(/datum/antagonist/traitor))
		var/list/first = list(BOT_CHEM_SUIT = suit_grenades)
		if(length(GLOB.bot_suit_seen_at))
			wanted = first + wanted
		else
			wanted += first
	return wanted

/datum/bot_brain
	/// Set by a Bot Gym scenario with a chemist in it that isn't called one.
	var/job_is_chemist_for_gym = FALSE

/// A machine of this type in Medbay, working.
/datum/bot_brain/proc/find_chem_machine(machine_type)
	for(var/obj/machinery/M as anything in bot_instances_of(machine_type))
		if(M.z == owner.z && !(M.stat & (NOPOWER|BROKEN)) && is_medbay_chemistry(M))
			return M
	return null

/// The Medbay machine a brew's stage needs: the heater (heat, cool), the pressure chamber, the centrifuge or the grinder. Null if there's none.
/datum/bot_brain/proc/chem_machine_for(stage)
	switch(stage)
		if("heat", "cool")
			return find_chem_machine(/obj/machinery/chem_heater)
		if("press")
			return find_chem_machine(/obj/machinery/chem/pressure)
		if("spin")
			return find_chem_machine(/obj/machinery/chem/centrifuge)
		if("grind")
			return find_chem_machine(/obj/machinery/reagentgrinder)

/// Whether every machine this brew needs is here to be had.
/datum/bot_brain/proc/can_brew(list/brew)
	if(brew["form"] == "grenade" && !grenade_case() && !find_empty_case())
		return FALSE
	for(var/list/stage in brew["stages"])
		if(stage[1] != "add" && stage[1] != "second beaker" && stage[1] != "beaker" && stage[1] != "pour" && !chem_machine_for(stage[1]))
			return FALSE
	return TRUE

/// A finished knockout smoke grenade it's carrying (not the saboteur's, not one tied to a lance).
/datum/bot_brain/proc/bot_ready_grenade()
	for(var/obj/item/grenade/chem_grenade/G in owner.GetAllContents(/obj/item/grenade/chem_grenade))
		if(G.stage == GRENADE_READY && !G.active && !bot_grenade_explosive(G) && !istype(G.loc, /obj/item/twohanded/spear/explosive)) //a saboteur's (goals/sabotage_grenades.dm) isn't for a fight, nor one tied to a lance
			return G
	return null

/// An empty grenade case on it.
/datum/bot_brain/proc/grenade_case()
	for(var/obj/item/grenade/chem_grenade/G in owner.GetAllContents(/obj/item/grenade/chem_grenade))
		if(G.stage != GRENADE_READY)
			return G
	return null

/// An empty one lying about: there's one in most chem labs. Not the janitor's cleaner grenades.
/datum/bot_brain/proc/find_empty_case()
	for(var/obj/item/grenade/chem_grenade/G as anything in bot_instances_of(/obj/item/grenade/chem_grenade))
		if(G.stage == GRENADE_EMPTY && !QDELETED(G) && isturf(G.loc) && G.z == owner.z && (gym_run ? get_area(G) == get_area(owner) : can_walk_lawfully_to(G)))
			return G
	return null

/// One brew of this kind that it's able to make, and would. The nerve agent's for somebody who's really into it.
/datum/bot_brain/proc/pick_brew(kind)
	var/list/options = list()
	for(var/list/brew in GLOB.bot_brews)
		if(brew["kind"] != kind || !can_brew(brew))
			continue
		if(brew["serious"] && playstyle != BOT_STYLE_POWERGAMER && !(is_paranoid() && competence >= 0.7))
			continue
		options += list(brew)
	return length(options) ? pick(options) : null

/// The first thing short on its own list, as a brew to make.
/datum/bot_brain/proc/brew_for_self()
	var/list/wanted = chem_wishlist()
	for(var/kind in wanted)
		if(carried_chems(kind) >= wanted[kind])
			continue
		var/list/brew = pick_brew(kind)
		if(brew)
			return brew
	return null

/// What Medbay's fridge gets next: a chemist often as not goes past the three everybody knows.
/datum/bot_brain/proc/pick_medicine_recipe()
	if(work_role() == "Chemist" && prob(50))
		var/list/brew = pick_brew(BOT_CHEM_HEAL)
		if(brew)
			return brew
	return pick(GLOB.bot_medicine_recipes)

/// Whether it hangs on to this rather than put it in the fridge.
/datum/bot_brain/proc/keeps_for_self(obj/item/reagent_containers/C)
	if(wanted_cure && C.reagents?.has_reagent(wanted_cure)) //goals/sabotage_virus.dm: for a patient
		return TRUE
	var/list/wanted = chem_wishlist()
	var/kind = bot_chem_kind_of(C)
	return kind && carried_chems(kind) <= wanted?[kind]

/// The beaker it's working with: the one this brew has had in the dispenser, then one with something in it, or failing that any it's
/// got. Anything else it was carrying with something in it could be picked up part way through: a chemist with a bottle of water in
/// its bag heated the water, added to the water, and took the water to the ChemMaster ("the mix didn't yield any", 59 times in 12
/// shifts, nearly all of them chemists who'd bought a bottle), with the brew left in the other beaker.
/datum/bot_brain/proc/brew_beaker()
	if(brew_beaker_override && !QDELETED(brew_beaker_override) && brew_beaker_override.loc && get_turf(brew_beaker_override) == get_turf(owner))
		return brew_beaker_override
	var/datum/bot_goal/synthesize_medicine/brewing = current_goal
	var/obj/item/reagent_containers/glass/beaker/own = istype(brewing) ? brewing.loaded_beaker : null
	if(istype(own) && is_carried(own) && !istype(own.loc, /obj/item/grenade)) //not one that's gone into the grenade it's putting together: the other one's next
		return own
	var/obj/item/reagent_containers/glass/beaker/spare
	for(var/obj/item/reagent_containers/glass/beaker/B in owner.GetAllContents(/obj/item/reagent_containers/glass/beaker))
		if(!bot_counts_as(B.type, /obj/item/reagent_containers/glass/beaker))
			continue //a drinks bottle (bot_knowledge.dm)
		if(B.reagents.total_volume)
			return B
		spare = spare || B
	return spare

/// The beaker this batch has been working in, if it's lying on the floor by the bot's feet (it came out of a machine when there was no hand free
/// for it, or from further off than a hand reaches): picked up again, as anybody would. Null if it isn't there to be had.
/datum/bot_brain/proc/recover_brew_beaker()
	var/datum/bot_goal/synthesize_medicine/brewing = current_goal
	if(!istype(brewing))
		return null
	var/obj/item/reagent_containers/glass/beaker/B = brew_beaker_override || brewing.loaded_beaker
	if(!istype(B) || QDELETED(B) || !isturf(B.loc) || get_dist(owner, B) > 1 || !B.reagents?.total_volume)
		return null
	bot_log(src, "[B] is on the floor: picking it back up")
	return take_in_hand(B) ? B : null

/// What doesn't come out of a chemist's bag to make room for a brew's parts: what a doctor keeps for an operation (keeps_for_surgery(),
/// goals/surgery.dm), its tools, the lab's things, and a mask to breathe through. A tool taken out onto the floor was picked straight back
/// up on its next step (grab_passing_tools(), 1,071 "grabbed in passing" in a batch), and with both hands full the next one it passed
/// pushed out whatever in its hands wasn't a tool: the beaker with the brew in it.
/datum/bot_brain/proc/keeps_for_brew(obj/item/I)
	if(keeps_for_surgery(I) || is_tool_or_toolbox(I))
		return TRUE
	if(istype(I, /obj/item/reagent_containers/glass) || istype(I, /obj/item/grenade) || istype(I, /obj/item/stack/cable_coil) || istype(I, /obj/item/gun/syringe))
		return TRUE
	return istype(I, /obj/item/storage/box/syringes) || istype(I, /obj/item/storage/pill_bottle) || istype(I, /obj/item/clothing/mask)

/// A part for a brew out of the hand and put away, as a doctor's tools are before an operation (bag_surgery_tool(), goals/surgery.dm): a
/// pocket, the bag, and with the bag full the smallest things in it that aren't for the lab come out for it, a few at most. By the middle
/// of a shift nearly every bag is full, and what was left in the hand was what got set down to pick the next part up: the beaker down for
/// the grenade case, for the cable, for the box of syringes, and "no empty beaker on me" back at the dispenser, 17 brews in a batch.
/// TRUE if it's out of the hands (or never was in them).
/datum/bot_brain/proc/bag_brew_part(obj/item/I)
	if(!I || QDELETED(I) || !(I in owner.held_items) || put_away(I, allow_equip = FALSE))
		return TRUE
	for(var/slot in list(ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
		if(!owner.get_item_by_slot(slot) && owner.equip_to_slot_if_possible(I, slot, FALSE, TRUE))
			return TRUE
	var/obj/item/storage/bag = worn_bag() //goals/clear_bag.dm
	var/datum/component/storage/room = bag?.GetComponent(/datum/component/storage)
	if(!room || I.w_class > room.max_w_class)
		return FALSE
	var/taken_out = 0
	for(var/size in WEIGHT_CLASS_TINY to WEIGHT_CLASS_NORMAL)
		for(var/obj/item/junk in bag)
			if(junk.w_class != size || keeps_for_brew(junk))
				continue
			human_pause(bag)
			if(QDELETED(I) || !(I in owner.held_items))
				return FALSE
			if(QDELETED(junk) || junk.loc != bag || !SEND_SIGNAL(bag, COMSIG_TRY_STORAGE_TAKE, junk, owner.drop_location()))
				continue
			bot_log(src, "taking [junk] out of the bag to make room for [I]")
			if(put_away(I, allow_equip = FALSE))
				return TRUE
			if(++taken_out >= 4)
				return FALSE
	return FALSE

/datum/bot_brain/proc/empty_syringe()
	for(var/obj/item/reagent_containers/syringe/S in owner.GetAllContents(/obj/item/reagent_containers/syringe))
		if(!S.reagents.total_volume)
			return S
	return null

// ---------------------------------------------------------------------------------------------
// The brew
// ---------------------------------------------------------------------------------------------

/datum/bot_strategy/brew
	var/datum/bot_goal/synthesize_medicine/goal

/// The steps of one brew, from its stages: a bag and a beaker, the parts a syringe or grenade needs, then each stage's walk and machine, and the ChemMaster and the fridge at the end for a pill.
/datum/bot_strategy/brew/New(datum/bot_goal/synthesize_medicine/G, datum/bot_brain/bot)
	. = ..()
	goal = G
	steps = list(new /datum/bot_step/ensure_chem_bag(), new /datum/bot_step/ensure_beaker()) //goals/synthesize_medicine.dm
	if(G.recipe["form"] == "syringe")
		steps += new /datum/bot_step/ensure_syringes()
	if(G.recipe["form"] == "grenade")
		steps += new /datum/bot_step/ensure_grenade_parts()
	// The first lot goes into an empty beaker (the one ensure_beaker made sure of), unless the brew picks its beakers itself
	// ("beaker" stages): brew_beaker() picks one with something in it, and a full leftover from an earlier try went in -
	// "the beaker's full", and the batch given up.
	var/fresh_first = TRUE
	for(var/list/stage in G.recipe["stages"])
		var/datum/bot_step/move_to/to_machine = new()
		// More than one beaker on the go (goals/sabotage_grenades.dm's superboom): which one's being worked, and one poured into another
		if(stage[1] == "beaker")
			fresh_first = FALSE
			steps += new /datum/bot_step/use_beaker(stage[2])
			continue
		if(stage[1] == "pour")
			steps += new /datum/bot_step/pour_beaker(stage[2], stage[3], length(stage) > 3 ? stage[4] : null)
			continue
		if(stage[1] == "add" || stage[1] == "second beaker")
			to_machine.step_target = G.dispenser
			if(stage[1] == "second beaker")
				steps += new /datum/bot_step/ensure_beaker()
			steps += to_machine
			steps += new /datum/bot_step/load_beaker_into_dispenser(G.dispenser, stage[1] == "second beaker" || fresh_first)
			fresh_first = FALSE
			if(length(stage) > 2 && stage[3] == "units")
				steps += new /datum/bot_step/paced/pour_units(G.dispenser, stage[2]) //goals/reaction_planner.dm: real units, the machine's own buttons
			else
				steps += new /datum/bot_step/dispense_ingredients(G.dispenser, stage[2])
			steps += new /datum/bot_step/retrieve_beaker_from_dispenser(G.dispenser)
			continue
		var/obj/machinery/M = bot.chem_machine_for(stage[1])
		to_machine.step_target = M
		if(stage[1] == "grind")
			steps += new /datum/bot_step/fetch_poppy()
			steps += to_machine
			steps += new /datum/bot_step/paced/grind_poppy(M)
			continue
		steps += to_machine
		var/margin //how far past the value the heater is set: "exact" is BOT_CHEM_EXACT_MARGIN, a number is that many, nothing is thirty
		if(length(stage) > 2)
			margin = (stage[3] == "exact" || stage[3] == "atleast" || isnum(stage[3])) ? stage[3] : null
		steps += new /datum/bot_step/paced/run_chem_machine(M, stage[1], length(stage) > 1 ? stage[2] : 0, margin)
	if(G.recipe["form"] == "grenade")
		steps += new /datum/bot_step/paced/assemble_grenade()
		return
	if(G.recipe["form"] == "beaker")
		return //carried straight over to whoever asked (on_success(), goals/synthesize_medicine.dm)
	var/datum/bot_step/move_to/to_master = new()
	to_master.step_target = G.master
	if(G.recipe["form"] == "syringe")
		steps += new /datum/bot_step/paced/fill_syringes()
		steps += to_master
		steps += new /datum/bot_step/load_beaker_into_master(G.master)
		steps += new /datum/bot_step/rinse_beaker(G.master)
		return
	steps += to_master
	steps += new /datum/bot_step/load_beaker_into_master(G.master)
	steps += new /datum/bot_step/produce_medicine(G.master)
	if(G.fridge && !G.for_self)
		var/datum/bot_step/move_to/to_fridge = new()
		to_fridge.step_target = bot_fridge_spot(G.fridge, G.master) || G.fridge
		steps += to_fridge
		steps += new /datum/bot_step/store_products(G.fridge)

/datum/bot_strategy/brew/is_feasible(datum/bot_brain/bot)
	return goal.dispenser && !QDELETED(goal.dispenser) && goal.master && !QDELETED(goal.master)

/// Chem machine (weakref) -> list(the chemist's brain (weakref), until when): who has put a beaker in it or is about to. A second chemist that saw the
/// heater free in the beat a first one was putting its own in (use_item_on() waits a person's beat before the click) put its beaker in on top: the
/// machine hands the first one back to whoever clicked last, and the first had no beaker left ("no beaker with the brew in it on me", the three
/// chemists of the gym's crowd scenario). A chemist holds the claim from when it sees the machine free until it's done with it.
GLOBAL_LIST_EMPTY(bot_chem_machine_claims)

/// Whether nobody else holds, or is about to hold, a beaker in this machine: a claim that's run out, or whose chemist has moved on, is nobody's.
/datum/bot_brain/proc/chem_machine_free_for_me(obj/machinery/M)
	var/list/claim = GLOB.bot_chem_machine_claims[WEAKREF(M)]
	if(!claim)
		return TRUE
	var/datum/weakref/who_ref = claim[1]
	var/datum/bot_brain/who = who_ref.resolve()
	return !who || who == src || world.time > claim[2] || QDELETED(who.owner) || who.owner.stat != CONSCIOUS || who.state != BOT_STATE_GOAL

/// Takes the machine for the time a batch can have it (BOT_CHEM_MACHINE_LIMIT, and a little over).
/datum/bot_brain/proc/claim_chem_machine(obj/machinery/M)
	GLOB.bot_chem_machine_claims[WEAKREF(M)] = list(WEAKREF(src), world.time + BOT_CHEM_MACHINE_LIMIT + 10 SECONDS)

/// Done with every machine it holds a claim on (a batch that's over, made or given up: a syringe brew never goes through produce_medicine).
/datum/bot_brain/proc/release_chem_machines()
	for(var/datum/weakref/machine_ref in GLOB.bot_chem_machine_claims.Copy())
		var/list/claim = GLOB.bot_chem_machine_claims[machine_ref]
		var/datum/weakref/who_ref = claim[1]
		if(!machine_ref.resolve() || !who_ref.resolve() || who_ref.resolve() == src)
			GLOB.bot_chem_machine_claims -= machine_ref

/// Done with the machine: the claim goes.
/datum/bot_brain/proc/release_chem_machine(obj/machinery/M)
	var/datum/weakref/machine_ref = WEAKREF(M)
	var/list/claim = GLOB.bot_chem_machine_claims[machine_ref]
	if(!claim)
		return
	var/datum/weakref/who_ref = claim[1]
	if(who_ref.resolve() == src)
		GLOB.bot_chem_machine_claims -= machine_ref

/// One machine, one job. What it says on the panel, done with the panel's own vars (ui_act(), lcasschem.dm and chem_heater.dm).
/datum/bot_step/paced/run_chem_machine
	var/obj/machinery/machine
	/// What it's asked of the machine: "heat", "cool", "press" or "spin".
	var/job
	/// The temperature (K) or pressure (kPa) it's to reach.
	var/value = 0
	/// When it gives the machine up as too slow (BOT_CHEM_MACHINE_LIMIT after its beaker went in).
	var/ends_at = 0
	/// The heater set to just what it's after, not past it: for what goes off a few degrees on (superboom at 315 K). A number is how far
	/// past (or short of) the value it's set, in kelvin: a planned recipe (goals/reaction_planner.dm) says what it can stand.
	var/exact
	/// When it stops waiting its turn at a machine somebody else has a beaker in (0 when it isn't waiting).
	var/queue_until = 0
	/// Whether its own beaker is in the machine: finish() leaves the machine alone otherwise, as what's in it is somebody else's.
	var/loaded = FALSE
	/// Times it has stepped back up to the machine after being jostled off its spot (the lab's small and its chemists many).
	var/step_backs = 0

/// The machine, the stage ("heat", "cool", "press" or "spin"), the value it's to reach, and how far past it the machine's set.
/datum/bot_step/paced/run_chem_machine/New(obj/machinery/M, stage, amount, set_exact = null)
	. = ..()
	machine = M
	job = stage
	exact = set_exact
	value = stage == "press" ? CEILING(amount, 5) : amount //the gauge goes up in fives

/datum/bot_step/paced/run_chem_machine/proc/machine_beaker()
	var/obj/machinery/chem/C = machine
	if(istype(C))
		return C.beaker
	var/obj/machinery/chem_heater/H = machine
	return H.beaker

/// The power button, pressed if the machine isn't already as it's wanted (the window's own "power" action, which flips it).
/datum/bot_step/paced/run_chem_machine/proc/switch_machine(on, datum/bot_brain/bot)
	var/obj/machinery/chem/C = machine
	var/obj/machinery/chem_heater/H = machine
	if(istype(C) ? !!C.on == !!on : !!H.on == !!on)
		return
	if(bot)
		bot.press(machine, "power") //goals/reaction_planner.dm
		return
	if(istype(C))
		C.on = on
	else
		H.on = on

/// Starts the machine: its beaker in if the machine's free, else a wait for its turn. A second chemist at the heater found it occupied and gave the
/// whole batch up, 61 batches in twelve shifts with the ingredients already poured (bm5_ev1: Toni Achebe, Ray Dubois and Dana Petrov at one heater
/// inside a minute, run3): a player waits at the machine for it.
/datum/bot_step/paced/run_chem_machine/start(datum/bot_brain/bot)
	loaded = FALSE
	queue_until = 0
	if(QDELETED(machine) || !bot.owner.Adjacent(machine) || (machine.stat & (NOPOWER|BROKEN)))
		bot_log(bot, "can't use [machine]: [QDELETED(machine) ? "it's gone" : (!bot.owner.Adjacent(machine) ? "not beside it" : "it's off or broken")]")
		return FALSE
	clear_left_beaker(bot)
	if(machine_beaker() || !bot.chem_machine_free_for_me(machine))
		queue_until = world.time + BOT_CHEM_QUEUE_WAIT
		bot_log(bot, "[machine] is in use ([machine_beaker() || "somebody's about to put a beaker in"]) - waiting my turn")
		return TRUE
	bot.claim_chem_machine(machine)
	return load_machine(bot)

/// A beaker left in the machine that nobody's working with is taken out and put down beside it, the way a player clears a machine somebody
/// walked off from. A chemist knocked off its spot gave its batch up with its beaker still in the heater, and the chemists after it each
/// waited ninety seconds for that beaker and gave their batches up too (Bot Shift orebox5 run11). Left alone: a beaker whose chemist still
/// has the machine and is by it, or one with a person stood at the machine. TRUE if it took one out.
/datum/bot_step/paced/run_chem_machine/proc/clear_left_beaker(datum/bot_brain/bot)
	var/obj/item/reagent_containers/left = machine_beaker()
	if(!left || QDELETED(machine) || !bot.owner.Adjacent(machine))
		return FALSE
	var/list/claim = GLOB.bot_chem_machine_claims[WEAKREF(machine)]
	if(claim && world.time <= claim[2])
		var/datum/weakref/who_ref = claim[1]
		var/datum/bot_brain/who = who_ref.resolve()
		if(who && who != bot && !QDELETED(who.owner) && who.owner.stat == CONSCIOUS && get_dist(who.owner, machine) <= 3)
			return FALSE
	for(var/mob/living/carbon/human/H in range(1, machine))
		if(H != bot.owner && H.stat == CONSCIOUS && !H.bot_brain)
			return FALSE
	bot.human_pause(machine)
	if(QDELETED(machine) || machine_beaker() != left || !bot.owner.Adjacent(machine))
		return FALSE
	switch_machine(FALSE, bot)
	bot.press(machine, "eject")
	if(machine_beaker() == left)
		return FALSE
	GLOB.bot_chem_machine_claims -= WEAKREF(machine) //whoever had it isn't at it
	bot_log(bot, "[left] left in [machine] with nobody at it - taking it out")
	bot_tally("chem machine cleared of a left beaker")
	if(bot.is_carried(left))
		var/obj/structure/table/T = locate() in orange(1, bot.owner)
		if(!T || !bot.use_item_on(left, T))
			bot.set_down_for_good(left)
	return TRUE

/// Its beaker into the machine and the machine on.
/datum/bot_step/paced/run_chem_machine/proc/load_machine(datum/bot_brain/bot)
	var/obj/item/reagent_containers/glass/beaker/B = bot.brew_beaker() || bot.recover_brew_beaker()
	if(!B || !bot.use_item_on(B, machine) || machine_beaker() != B)
		bot_log(bot, "couldn't put [B || "a beaker"] in [machine]")
		bot.release_chem_machine(machine)
		return FALSE
	loaded = TRUE
	bot.telemetry_ui_action(machine, "[job] [value]")
	bot.human_pause(machine)
	var/obj/machinery/chem_heater/H = machine
	if(istype(H))
		// The temperature typed into the window, then the power button: two clicks. It only ever creeps up on what it's set to.
		bot.press(H, "temperature", list("target" = value + (job == "cool" ? -1 : 1) * (isnum(exact) ? exact : (exact == "exact" ? BOT_CHEM_EXACT_MARGIN : 30))))
		bot.human_pause(machine)
	switch_machine(TRUE, bot)
	ends_at = world.time + BOT_CHEM_MACHINE_LIMIT
	return TRUE

/// One look at the machine: waiting its turn, or back up to it if it's been knocked away, or whether the beaker's got where it's going (the screen's own reading).
/datum/bot_step/paced/run_chem_machine/do_click(datum/bot_brain/bot)
	if(queue_until)
		if(QDELETED(machine) || !bot.owner.Adjacent(machine) || (machine.stat & (NOPOWER|BROKEN)))
			return FALSE
		clear_left_beaker(bot)
		if(machine_beaker() || !bot.chem_machine_free_for_me(machine))
			if(world.time > queue_until)
				bot_log(bot, "[machine] still in use - giving the batch up")
				return FALSE
			wait_for = 10 //a look every second
			return TRUE
		queue_until = 0
		bot.claim_chem_machine(machine)
		if(!load_machine(bot))
			return FALSE
		wait_for = 1
		return TRUE
	var/obj/item/reagent_containers/B = machine_beaker()
	if(!B || world.time > ends_at)
		return FALSE
	// Jostled off its spot by a colleague (the lab's small, and chemists swap places in it): the heat was called done from there at whatever
	// the beaker had got to, 445 K of 470, and the batch was "the mix didn't yield any" (bm5_ev1, run7 Blake Ferreira: its last click on the
	// heater was from two tiles off). A person steps back up to the machine, and then it's done when the screen says so.
	if(!bot.owner.Adjacent(machine))
		if(step_backs >= BOT_CHEM_STEP_BACKS || get_dist(bot.owner, machine) > 3)
			bot_log(bot, "can't get back up to [machine] - giving this stage up")
			return FALSE
		if(!(bot.pursuing_kind == "follow" && bot.pursue_target == machine && bot.current_path))
			step_backs++
			bot_log(bot, "knocked away from [machine] - stepping back up to it")
			bot.pursue(machine, "follow")
		wait_for = 5
		return TRUE
	var/datum/reagents/R = B.reagents
	switch(job)
		if("heat")
			if(R.chem_temp >= value)
				return FALSE
		if("cool")
			if(R.chem_temp <= value)
				return FALSE
		if("spin")
			var/obj/machinery/chem/centrifuge/C = machine
			if(!C.on)
				return FALSE
		if("press")
			// Watching the gauge: it climbs in fives, and comes down again if it's turned off. What the beaker takes away is
			// what the gauge said when it came out, and some of these don't forgive a reading too high.
			if(exact == "atleast") //a recipe that only needs the pressure to be that much or more (goals/reaction_planner.dm), not on the gauge's number
				if(R.chem_pressure >= value)
					return FALSE
			else
				if(R.chem_pressure == value)
					return FALSE
				if(R.chem_pressure > value)
					switch_machine(FALSE, bot)
	wait_for = 1
	return TRUE

/// The machine off and the beaker out, a beat apart. A stage that stopped short, or ran out of time, is a failure.
/datum/bot_step/paced/run_chem_machine/finish(datum/bot_brain/bot)
	if(!loaded)
		return GOAL_STEP_FAIL //never got its turn: what's in the machine is somebody else's, and not to be switched off or ejected
	if(QDELETED(machine) || !machine_beaker())
		switch_machine(FALSE)
		bot.release_chem_machine(machine)
		return GOAL_STEP_FAIL
	// The pressure gauge falls the moment it's off, and a recipe set to the degree goes off a few degrees on: those are switched off and
	// the beaker taken out in the same breath. The rest gets a person's beat before the click.
	var/in_one_breath = job == "press" || exact == "exact"
	if(!in_one_breath)
		bot.human_pause(machine)
	// Knocked off its spot in that beat: stepped back before the buttons are pressed, which the machine hands the beaker to whoever's beside it
	// and drops it on the floor for anybody who isn't (bm5_ev1 run12 Riley Osei: the eject from two tiles off, and "no beaker with the brew in it
	// on me" at the next machine, ten batches in twelve shifts)
	if(!bot.owner.Adjacent(machine) && !back_up_to_machine(bot))
		switch_machine(FALSE, bot)
		bot_log(bot, "couldn't get back up to [machine] to take the beaker out - giving this batch up")
		bot.release_chem_machine(machine)
		return GOAL_STEP_FAIL
	switch_machine(FALSE, bot)
	var/obj/item/reagent_containers/out = machine_beaker()
	var/list/parts = list()
	for(var/datum/reagent/R in out.reagents.reagent_list)
		parts += "[R.name] [round(R.volume, 0.1)]"
	bot_log_verbose(bot, "[job] [value] done: [round(out.reagents.chem_temp)] K, [out.reagents.chem_pressure] kPa: [jointext(parts, ", ")]")
	var/timed_out = world.time > ends_at
	// Called done short of what it was set to (it couldn't get back up to the machine, say): the batch can't come out right, so it isn't passed on
	var/short = (job == "heat" && out.reagents.chem_temp < value - 2) || (job == "cool" && out.reagents.chem_temp > value + 2)
	if(short && !timed_out)
		bot_log(bot, "[job] [value] stopped at [round(out.reagents.chem_temp)] K - giving this batch up")
	if(!in_one_breath)
		bot.human_pause(machine)
	if(!bot.owner.Adjacent(machine))
		back_up_to_machine(bot)
	bot.press(machine, "eject") //the window's eject button: the beaker comes out into this hand
	bot.release_chem_machine(machine)
	return (timed_out || short) ? GOAL_STEP_FAIL : GOAL_STEP_SUCCESS

/// Back up to the machine if it's been knocked off its spot: whether it's beside it now (step_back_up_to()).
/datum/bot_step/paced/run_chem_machine/proc/back_up_to_machine(datum/bot_brain/bot)
	return bot.step_back_up_to(machine)

/// Back up beside A if it's been knocked off its spot (the lab's small and its chemists swap places in it): a pursuit, waited for, three seconds
/// at most. Whether it's beside A now. A machine's button pressed from a tile off drops what it ejects on the floor and refuses the rest.
/datum/bot_brain/proc/step_back_up_to(atom/A)
	var/waited = 0
	while(!QDELETED(A) && !owner.Adjacent(A) && waited < 30 && get_dist(owner, A) <= 3)
		if(!(pursuing_kind == "follow" && pursue_target == A && current_path))
			pursue(A, "follow")
		sleep(3)
		waited += 3
	return !QDELETED(A) && owner.Adjacent(A)

/// Beside A: already, or stepped back up to it.
/datum/bot_brain/proc/settle_at(atom/A)
	return !QDELETED(A) && (owner.Adjacent(A) || step_back_up_to(A))

/// A box of syringes, if it hasn't got any empty ones.
/datum/bot_step/ensure_syringes
	var/tried_fetch = FALSE

/datum/bot_step/ensure_syringes/execute(datum/bot_brain/bot)
	var/obj/item/reagent_containers/syringe/have = bot.empty_syringe()
	if(have)
		// Into the bag, the box with it, not left in the hand: the next thing the brew picked up had it set down (bag_brew_part()).
		var/obj/item/storage/box/syringes/box = have.loc
		bot.bag_brew_part(istype(box) ? box : have)
		if(!bot.on_this_step(src))
			return GOAL_STEP_PENDING //the bag took a moment, and the brew has gone since
		return GOAL_STEP_SUCCESS
	if(!tried_fetch)
		tried_fetch = TRUE
		var/datum/bot_goal/acquire_item_type/sub = new()
		sub.item_type = /obj/item/storage/box/syringes
		sub.lawful = TRUE
		if(bot.suspend_goal_for(sub))
			return GOAL_STEP_PENDING
	bot_log(bot, "no empty syringes to be had")
	return GOAL_STEP_FAIL

/// From the beaker to as many syringes as there's stuff for, and into the bag.
/datum/bot_step/paced/fill_syringes
	max_clicks = 6
	var/filled = 0

/datum/bot_step/paced/fill_syringes/start(datum/bot_brain/bot)
	filled = 0
	return TRUE

/// One syringe filled from the beaker (a hand freed for it first), and put away again.
/datum/bot_step/paced/fill_syringes/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/G = bot.current_goal
	var/obj/item/reagent_containers/glass/beaker/B = bot.brew_beaker()
	var/reagent_type = G.recipe["reagent"]
	var/amount = B?.reagents.get_reagent_amount(reagent_type)
	if(amount < 5)
		return FALSE
	var/obj/item/reagent_containers/syringe/S = bot.empty_syringe()
	if(!S)
		return FALSE
	var/obj/item/storage/box/syringes/from = S.loc
	// A hand for the syringe that isn't the one with the beaker in it. With both full and no room in the bag, getting the syringe out
	// put the beaker down on the floor with the rest (free_hand_for()): one syringe filled, and at the ChemMaster no beaker to rinse.
	// What goes is what isn't the beaker, and the box the syringes come out of only if there's nothing else.
	if(!bot.hand_free_for_pickup())
		var/obj/item/spare
		for(var/obj/item/held in bot.owner.held_items)
			if(held != B && held != S && (!spare || spare == from))
				spare = held
		if(spare && !bot.put_away(spare, allow_equip = FALSE))
			bot.set_down(spare)
	if(!bot.ready_in_hand(S))
		return FALSE
	bot.human_pause(B)
	B.reagents.trans_id_to(S, reagent_type, min(S.volume, amount))
	S.mode = S.reagents.total_volume ? 1 : 0 //that's the plunger the right way round, the same as filling one by hand
	S.update_icon()
	filled++
	// Away again: the bag, or back in the box it came out of (in the bag, or set down beside it). Left in the hand, it and the beaker went
	// down for the next one.
	if(!bot.put_away(S))
		for(var/obj/item/storage/box/syringes/box in list(from) + bot.owner.GetAllContents(/obj/item/storage/box/syringes))
			if((bot.is_carried(box) || (isturf(box.loc) && bot.owner.Adjacent(box))) && SEND_SIGNAL(box, COMSIG_TRY_STORAGE_INSERT, S, bot.owner))
				break
	return TRUE

/datum/bot_step/paced/fill_syringes/finish(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/G = bot.current_goal
	bot_log(bot, "filled [filled] syringe\s with [G.recipe["label"]]")
	return filled ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// What's left down the ChemMaster's drain, so the beaker's fit to use again.
/datum/bot_step/rinse_beaker
	var/obj/machinery/chem_master/master

/datum/bot_step/rinse_beaker/New(obj/machinery/chem_master/M)
	. = ..()
	master = M

/// The leftovers down the ChemMaster's drain, then the beaker out, a beat between the two clicks.
/datum/bot_step/rinse_beaker/execute(datum/bot_brain/bot)
	if(QDELETED(master) || !master.beaker)
		return GOAL_STEP_SUCCESS
	// The window's buttons, a moment apart: the leftovers down the drain, then eject. Both were done in the tick the step began, the beaker
	// back in hand with something just put away for it (20 instant_swaps in a gym run of the chem suite, tools/bot_gym/tell_sources.py).
	var/datum/bot_goal/synthesize_medicine/goal = bot.current_goal
	var/hurry = istype(goal) && goal.recipe?["kind"] == "sabotage" //a superboom goes off by itself within the minute
	if(!hurry)
		bot.human_pause(master)
	if(QDELETED(master) || !master.beaker)
		return GOAL_STEP_SUCCESS
	if(!bot.owner.Adjacent(master))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(master)
	bot.empty_master_beaker(master)
	if(!hurry)
		bot.human_pause(master)
	if(QDELETED(master) || !master.beaker || !bot.owner.Adjacent(master))
		return QDELETED(master) ? GOAL_STEP_FAIL : GOAL_STEP_SUCCESS
	bot.press(master, "eject") //goals/reaction_planner.dm: replace_beaker(usr)
	return GOAL_STEP_SUCCESS

/// A case, a length of cable and a screwdriver, from wherever they can be had by the door.
/datum/bot_step/ensure_grenade_parts
	/// Whether it has gone for a case, a length of cable, a screwdriver or an electrical toolbox (each once).
	var/tried_case = FALSE
	var/tried_coil = FALSE
	var/tried_driver = FALSE
	var/tried_toolbox = FALSE

/// A case (the lab's), a length of cable and a screwdriver, each put away as it comes; an electrical toolbox has both if nothing loose is to be had.
/datum/bot_step/ensure_grenade_parts/execute(datum/bot_brain/bot)
	// Each part put away as it comes (bag_brew_part()): left in the hand, the case went down for the cable and the beaker for the case.
	for(var/obj/item/part in bot.owner.held_items)
		if(istype(part, /obj/item/grenade/chem_grenade) || istype(part, /obj/item/stack/cable_coil) || istype(part, /obj/item/screwdriver))
			bot.bag_brew_part(part)
	if(!bot.on_this_step(src))
		return GOAL_STEP_PENDING //the bag took a moment, and the brew has gone since
	if(!bot.grenade_case() && !tried_case)
		tried_case = TRUE
		var/obj/item/grenade/chem_grenade/case = bot.find_empty_case()
		if(case && bot.suspend_goal_for(new /datum/bot_goal/take_item/exact(case)))
			return GOAL_STEP_PENDING
	for(var/needed in list(/obj/item/stack/cable_coil, /obj/item/screwdriver))
		if(bot.find_carried_tool(needed))
			continue
		if(needed == /obj/item/stack/cable_coil ? tried_coil : tried_driver)
			continue
		if(needed == /obj/item/stack/cable_coil)
			tried_coil = TRUE
		else
			tried_driver = TRUE
		var/datum/bot_goal/acquire_item_type/fetch = new()
		fetch.item_type = needed
		fetch.lawful = TRUE
		fetch.lawful_tries = 16
		if(bot.suspend_goal_for(fetch))
			return GOAL_STEP_PENDING
	if(bot.grenade_case() && bot.find_carried_tool(/obj/item/stack/cable_coil) && bot.find_carried_tool(/obj/item/screwdriver))
		return GOAL_STEP_SUCCESS
	// No loose cable or screwdriver it can get at: an electrical toolbox has both. A chemist in a real shift (boom1109r) looked for the six
	// nearest of each, every one behind a door its ID doesn't open, eight times, and never made the grenade.
	if(bot.grenade_case() && !tried_toolbox)
		tried_toolbox = TRUE
		var/datum/bot_goal/acquire_item_type/kit = new()
		kit.item_type = /obj/item/storage/toolbox/electrical
		kit.lawful = TRUE
		kit.lawful_tries = 16
		if(bot.suspend_goal_for(kit))
			return GOAL_STEP_PENDING
	bot_log(bot, "can't get what it takes to make a grenade")
	return GOAL_STEP_FAIL

/// Wire the case, both beakers in, and the screwdriver to lock it. Then it's just a matter of pulling the pin.
/datum/bot_step/paced/assemble_grenade
	max_clicks = 8
	var/obj/item/grenade/chem_grenade/case

/// The case it's carrying.
/datum/bot_step/paced/assemble_grenade/start(datum/bot_brain/bot)
	case = bot.grenade_case()
	return !!case

/// One click: the cable on the case, then each beaker, then the screwdriver.
/datum/bot_step/paced/assemble_grenade/do_click(datum/bot_brain/bot)
	if(QDELETED(case) || case.stage == GRENADE_READY)
		return FALSE
	if(case.stage == GRENADE_EMPTY)
		bot.use_item_on(bot.find_carried_tool(/obj/item/stack/cable_coil), case)
		return TRUE
	var/obj/item/reagent_containers/glass/beaker/B = bot.brew_beaker()
	if(B?.reagents.total_volume && length(case.beakers) < 2)
		bot.use_item_on(B, case)
		return TRUE
	bot.use_item_on(bot.find_carried_tool(/obj/item/screwdriver), case)
	return TRUE

/// Done if the grenade's ready; it's put away.
/datum/bot_step/paced/assemble_grenade/finish(datum/bot_brain/bot)
	if(QDELETED(case) || case.stage != GRENADE_READY)
		return GOAL_STEP_FAIL
	var/explosive = bot_grenade_explosive(case)
	bot_log(bot, "made [explosive ? "an explosive" : "a knockout smoke"] grenade")
	bot_tally(explosive ? "explosive grenades made" : "smoke grenades made")
	bot.put_away(case)
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Using it
// ---------------------------------------------------------------------------------------------

/datum/bot_brain/proc/loaded_syringe(kind)
	for(var/obj/item/reagent_containers/syringe/S in owner.GetAllContents(/obj/item/reagent_containers/syringe))
		if(S.reagents.total_volume && bot_chem_kind_of(S) == kind)
			return S
	return null

/// The pin out and over they go, from where it won't reach this bot, with nobody on its own side near them.
/datum/bot_brain/proc/try_smoke_grenade(mob/living/foe)
	var/dist = get_dist(owner, foe)
	if(world.time < next_needle_time || dist < 3 || dist > 6 || !fight_is_serious(foe) || !has_clear_shot(foe, null, TRUE))
		return FALSE
	var/obj/item/grenade/chem_grenade/G = bot_ready_grenade()
	if(!G)
		return FALSE
	for(var/mob/living/carbon/human/H in view(3, foe))
		if(H != foe && H != owner && bot_means_well(H))
			return FALSE
	if(!ready_in_hand(G))
		return FALSE
	next_needle_time = world.time + BOT_NEEDLE_REST
	bot_log(src, "throwing a smoke grenade at [foe]")
	bot_tally("smoke grenades thrown")
	owner.face_atom(foe)
	G.attack_self(owner)
	owner.throw_item(foe)
	return TRUE

/// In a fight: a needle up close, the syringe gun from further off. A lethal if it's that sort of bot and Space Law says so, otherwise
/// something to put them to sleep.
/datum/bot_brain/proc/try_chem_weapon(mob/living/foe)
	if(world.time < next_needle_time || !iscarbon(foe))
		return FALSE
	var/obj/item/reagent_containers/syringe/S
	if((playstyle == BOT_STYLE_HUNTER || playstyle == BOT_STYLE_POWERGAMER || is_paranoid()) && bot_may_use_lethal_force(foe))
		S = loaded_syringe(BOT_CHEM_LETHAL)
	S = S || loaded_syringe(BOT_CHEM_KNOCKOUT)
	if(!S)
		return FALSE
	var/datum/reagent/dose = S.reagents.get_master_reagent()
	if(foe.reagents?.has_reagent(dose.type))
		return FALSE //it's working on them, or it isn't going to
	if(owner.Adjacent(foe))
		next_needle_time = world.time + BOT_NEEDLE_REST
		bot_log(src, "sticking [foe] with [dose.name]")
		bot_tally("needled")
		INVOKE_ASYNC(src, PROC_REF(use_item_on), S, foe)
		return TRUE
	var/obj/item/gun/syringe/G = find_carried_tool(/obj/item/gun/syringe)
	if(!G || !has_clear_shot(foe))
		return FALSE
	if(!length(G.syringes))
		INVOKE_ASYNC(src, PROC_REF(use_item_on), S, G)
		next_needle_time = world.time + 2 SECONDS
		return TRUE
	next_needle_time = world.time + BOT_NEEDLE_REST
	bot_log(src, "shooting [foe] with [dose.name]")
	bot_tally("needled")
	return try_shoot_at(foe)

#undef BOT_CHEM_HEAL
#undef BOT_CHEM_KNOCKOUT
#undef BOT_CHEM_LETHAL
#undef BOT_CHEM_GRENADE
#undef BOT_CHEM_SUIT
#undef BOT_CHEM_MACHINE_LIMIT
#undef BOT_CHEM_EXACT_MARGIN
#undef BOT_NEEDLE_REST
#undef BOT_CHEM_STEP_BACKS

// ---------------------------------------------------------------------------------------------
// More than one beaker on the go
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// The beaker a multi-beaker brew is working on right now (use_beaker): what brew_beaker() hands back while it's set.
	var/obj/item/reagent_containers/glass/beaker/brew_beaker_override

/datum/bot_goal/synthesize_medicine
	/// "1", "2"... -> the beaker that number is, for a brew that wants more than one
	var/list/numbered_beakers

/// Work on beaker N from here on: the one already numbered that, or an empty one it's got, or one rinsed, fetched or printed (ensure_beaker,
/// goals/synthesize_medicine.dm, does the getting).
/datum/bot_step/use_beaker
	parent_type = /datum/bot_step/ensure_beaker
	/// Which of the brew's beakers this is ("1", "2"...).
	var/number

/datum/bot_step/use_beaker/New(N)
	. = ..()
	number = "[N]"

/// Beaker N from here on: the one already numbered that, or an empty one (taken, rinsed, fetched or printed: ensure_beaker's fetch_one()).
/datum/bot_step/use_beaker/execute(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	var/obj/item/reagent_containers/glass/beaker/B = LAZYACCESS(G.numbered_beakers, number)
	if(B && !QDELETED(B) && bot.is_carried(B))
		bot.brew_beaker_override = B
		return GOAL_STEP_SUCCESS
	var/taking = take_what_printed(bot)
	if(taking)
		return taking
	B = spare_beaker(bot)
	if(B)
		LAZYSET(G.numbered_beakers, number, B)
		bot.brew_beaker_override = B
		return GOAL_STEP_SUCCESS
	var/result = fetch_one(bot)
	if(result == GOAL_STEP_FAIL)
		bot_log(bot, "no beaker [number] to be had")
	return result

/// An empty one on it that isn't another number's.
/datum/bot_step/use_beaker/spare_beaker(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/G = bot.current_goal
	var/list/taken = list()
	for(var/key in G?.numbered_beakers)
		taken += G.numbered_beakers[key]
	for(var/obj/item/reagent_containers/glass/beaker/E in bot.owner.GetAllContents(/obj/item/reagent_containers/glass/beaker))
		if(!E.reagents.total_volume && !(E in taken) && bot_counts_as(E.type, /obj/item/reagent_containers/glass/beaker))
			return E
	return null

/// One beaker into another, all of it, and the second one's worked on from there.
/datum/bot_step/pour_beaker
	var/from_number
	var/to_number
	/// How much, or all of it if nothing's said (goals/reaction_planner.dm pours a measure).
	var/units

/// Which numbered beaker is poured into which, and how much (all of it if nothing's said).
/datum/bot_step/pour_beaker/New(from_N, to_N, measure)
	. = ..()
	from_number = "[from_N]"
	to_number = "[to_N]"
	units = measure

/// One beaker poured into the other, and the second is the one worked on from there.
/datum/bot_step/pour_beaker/execute(datum/bot_brain/bot)
	var/datum/bot_goal/synthesize_medicine/G = bot.current_goal
	var/obj/item/reagent_containers/glass/beaker/from = LAZYACCESS(G?.numbered_beakers, from_number)
	var/obj/item/reagent_containers/glass/beaker/into = LAZYACCESS(G?.numbered_beakers, to_number)
	if(!from || !into || QDELETED(from) || QDELETED(into))
		return GOAL_STEP_FAIL
	bot.human_pause(into)
	bot.telemetry_ui_action(into, "pour beaker [from_number] into [to_number]")
	from.reagents.trans_to(into, units ? min(units, from.reagents.total_volume) : from.reagents.total_volume, transfered_by = bot.owner)
	bot.brew_beaker_override = into
	bot_log(bot, "poured beaker [from_number] into beaker [to_number]")
	return GOAL_STEP_SUCCESS
