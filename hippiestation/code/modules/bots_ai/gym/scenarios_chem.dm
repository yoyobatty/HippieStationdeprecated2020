// Bot Gym scenarios for the chem lab (goals/chem_lab.dm). The bot works real machines with real reagents: what it comes out with is what the
// game's own reactions made of it, so a recipe that doesn't work on paper fails here.

/datum/bot_scenario/chem_brew
	layout = list(
		"#########",
		"#D.H.P.C#",
		"#.......#",
		"#.B...b.#",
		"#......M#",
		"#########")
	job = "Chemist"
	time_limit = 240 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/syringe, /obj/item/reagent_containers/syringe, /obj/item/reagent_containers/syringe)
	/// The brew's label.
	var/label
	max_goal_attempts = 1

/datum/bot_scenario/chem_brew/build_tile(turf/T, char)
	switch(char)
		if("D")
			place(char, new /obj/machinery/chem_dispenser(T))
		if("H")
			place(char, new /obj/machinery/chem_heater(T))
		if("P")
			place(char, new /obj/machinery/chem/pressure(T))
		if("C")
			place(char, new /obj/machinery/chem/centrifuge(T))
		if("M")
			place(char, new /obj/machinery/chem_master(T))
		if("b")
			place(char, new /obj/item/storage/box/syringes(T))
		else
			return ..()

/datum/bot_scenario/chem_brew/post_spawn()
	..()
	brain.set_playstyle(BOT_STYLE_POWERGAMER)
	brain.job_is_chemist_for_gym = TRUE

/datum/bot_scenario/chem_brew/proc/brew()
	for(var/list/B in GLOB.bot_brews)
		if(B["label"] == label)
			return B

/datum/bot_scenario/chem_brew/make_goal()
	var/datum/bot_goal/synthesize_medicine/fixed/G = new
	G.brew = brew()
	return G

/// The goal, with its mind made up.
/datum/bot_goal/synthesize_medicine/fixed
	var/list/brew

/datum/bot_goal/synthesize_medicine/fixed/resolve_target(datum/bot_brain/bot)
	dispenser = bot.find_reachable_chem_dispenser()
	master = bot.find_reachable_chem_master()
	if(!dispenser || !master)
		return
	recipe = brew
	for_self = TRUE
	target = dispenser

/datum/bot_scenario/chem_brew/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/B = brew()
	for(var/obj/item/reagent_containers/C in bot.GetAllContents(/obj/item/reagent_containers))
		if(!(istype(C, /obj/item/reagent_containers/pill) || istype(C, /obj/item/reagent_containers/syringe)))
			continue
		var/datum/reagent/R = C.reagents.get_master_reagent()
		if(R?.type == B["reagent"])
			log_line("made [C] with [C.reagents.get_reagent_amount(R.type)]u of [R.name]")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chem_brew/tricordrazine
	name = "chem: tricordrazine"
	label = "tricordrazine"

/// Bot Shift fin1205b run7, Jean Kovac: 45u of tricordrazine made into two 20u pills, 5u left in the ChemMaster's buffer, drained before the next
/// batch as somebody's leftovers, nine times in 36 s. The batch takes the whole buffer, split evenly (produce_medicine, goals/synthesize_medicine.dm).
/datum/bot_scenario/chem_brew/tricordrazine/buffer_used_up
	name = "chem: tricordrazine pills take all that's in the ChemMaster's buffer, none left over to drain"
	desc = "A batch of tricordrazine whose amount isn't a whole number of doses: the pills split the buffer evenly, as the window's auto does, and nothing is left in the buffer."

/datum/bot_scenario/chem_brew/tricordrazine/buffer_used_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("produced")) //(the line the batch ends with)
		return BOT_GYM_PENDING
	var/obj/machinery/chem_master/master = first_placed("M")
	if(master.reagents.total_volume >= 0.5)
		fail_reason = "left [round(master.reagents.total_volume, 0.1)]u in the buffer"
		return BOT_GYM_FAIL
	return ..()

/// Somebody's beaker, full, left in the dispenser: out and set down, its own in, the batch made. It used to dispense into
/// the full one, be refused, give up, and leave its own half-made batch in the machine for the next chemist.
/datum/bot_scenario/chem_brew/left_beaker
	name = "chem: somebody's full beaker left in the dispenser, it takes it out and makes its bicaridine"
	time_limit = 90 SECONDS
	var/obj/item/reagent_containers/glass/beaker/large/left

/datum/bot_scenario/chem_brew/left_beaker/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/left_beaker/setup()
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	left = new(D)
	left.reagents.add_reagent(/datum/reagent/water, left.reagents.maximum_volume)
	D.beaker = left
	D.update_icon()

/datum/bot_scenario/chem_brew/left_beaker/check()
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	if(D && D.beaker == left && bot_transcript_said("wouldn't give me"))
		fail_reason = "dispensed into the full beaker somebody left in it"
		return BOT_GYM_FAIL
	return ..()

/// Its own leftover beaker, full, in the bag beside an empty one: the empty one goes in the dispenser for a new batch.
/datum/bot_scenario/chem_brew/own_full_beaker
	name = "chem: a full leftover beaker in its bag beside an empty one, it uses the empty one for its bicaridine"
	time_limit = 90 SECONDS

/datum/bot_scenario/chem_brew/own_full_beaker/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/own_full_beaker/post_spawn()
	..()
	var/obj/item/storage/backpack/bag = bot.back
	var/obj/item/reagent_containers/glass/beaker/large/full = new(bag)
	full.reagents.add_reagent(/datum/reagent/water, full.reagents.maximum_volume)

/datum/bot_scenario/chem_brew/own_full_beaker/check()
	if(bot_transcript_said("the beaker's full"))
		fail_reason = "loaded its full leftover beaker"
		return BOT_GYM_FAIL
	return ..()

/// No beaker anywhere, and Medbay's techfab by the dispenser: it prints one. It used to give the batch up.
/datum/bot_scenario/chem_brew/prints_beaker
	name = "chem: no empty beaker anywhere, it prints one at Medbay's techfab and makes its bicaridine"
	layout = list(
		"#########",
		"#D.H.P.C#",
		"#.......#",
		"#.B...b.#",
		"#y.....M#",
		"#########")
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/syringe)

/datum/bot_scenario/chem_brew/prints_beaker/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/prints_beaker/build_tile(turf/T, char)
	if(char == "y")
		var/obj/machinery/rnd/production/techfab/department/medical/fab = place(char, new /obj/machinery/rnd/production/techfab/department/medical/steady(T))
		fab.materials?.mat_container?.insert_amount(10000, MAT_GLASS)
		return
	return ..()

/datum/bot_scenario/chem_brew/sodiumf
	name = "chem: sodium fluoride, through the heater twice"
	label = "sodium fluoride"

/// A bottle of water in its pocket, as a chemist had who'd bought one for want of a beaker: the game files it under beakers, and
/// between machines the bottle was taken for the brew.
/datum/bot_scenario/chem_brew/sodiumf/water_bottle
	name = "chem: sodium fluoride with a bottle of water in its pocket, the brew stays in its own beaker"

/datum/bot_scenario/chem_brew/sodiumf/water_bottle/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/reagent_containers/glass/beaker/waterbottle(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/chem_brew/sodiumf/water_bottle/check()
	if(bot_transcript_said("didn't yield"))
		fail_reason = "took the bottle of water through the machines in place of its brew"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/chem_brew/aluminiumf
	name = "chem: aluminium fluorate, chilled and under pressure"
	label = "aluminium fluorate"

/datum/bot_scenario/chem_brew/chloral
	name = "chem: chloral hydrate in a syringe"
	label = "chloral hydrate"

/datum/bot_scenario/chem_brew/sleep_toxin
	name = "chem: sleep toxin in a syringe"
	label = "sleep toxin"

/datum/bot_scenario/chem_brew/cyanide
	name = "chem: cyanide in a syringe"
	label = "cyanide"

/datum/bot_scenario/chem_brew/sarin
	name = "chem: sarin, every machine in the lab"
	label = "sarin"
	time_limit = 400 SECONDS

/datum/bot_scenario/chem_brew/order
	name = "collab: Botany's mutagen, made and left on Hydroponics' counter"
	label = "unstable mutagen"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#D.....M#",
		"#.......#",
		"#.B...t.#",
		"#########")

/datum/bot_scenario/chem_brew/order/post_spawn()
	..()
	GLOB.bot_chem_orders += list(list("label" = "unstable mutagen", "area" = /area/bot_gym, "by" = "Hydroponics", "near" = get_area(bot)))

/datum/bot_scenario/chem_brew/order/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/counter = get_turf(first_placed("t"))
	var/obj/item/reagent_containers/glass/beaker/B = locate() in counter
	if(B?.reagents.get_reagent_amount(/datum/reagent/toxin/mutagen) >= 5)
		log_line("left [B] with [B.reagents.get_reagent_amount(/datum/reagent/toxin/mutagen)]u of mutagen")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chem_brew/poppies
	name = "collab: Botany's poppies through the grinder, into pills"
	label = "poppy bicaridine"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#D..G..M#",
		"#.......#",
		"#.B..p..#",
		"#########")

/datum/bot_scenario/chem_brew/poppies/build_tile(turf/T, char)
	switch(char)
		if("G")
			place(char, new /obj/machinery/reagentgrinder(T))
		if("p")
			for(var/i in 1 to 3)
				var/obj/item/seeds/poppy/seed = new
				seed.potency = 100
				var/obj/item/reagent_containers/food/snacks/grown/poppy/P = new(T, seed)
				place(char, P)
		else
			return ..()

/datum/bot_scenario/chem_brew/smoke
	name = "chem: a knockout smoke grenade, built from the parts"
	label = "knockout smoke"
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/stack/cable_coil, /obj/item/screwdriver)

/datum/bot_scenario/chem_brew/smoke/post_spawn()
	..()
	new /obj/item/grenade/chem_grenade(first_marker("."))

/datum/bot_scenario/chem_brew/smoke/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.bot_ready_grenade() ? BOT_GYM_PASS : BOT_GYM_PENDING

/obj/item/grenade/chem_grenade/bot_knockout_smoke
	stage = GRENADE_READY

/obj/item/grenade/chem_grenade/bot_knockout_smoke/Initialize()
	. = ..()
	var/obj/item/reagent_containers/glass/beaker/large/one = new(src)
	var/obj/item/reagent_containers/glass/beaker/large/two = new(src)
	one.reagents.add_reagent(/datum/reagent/toxin/chloralhydrate, 20)
	one.reagents.add_reagent(/datum/reagent/potassium, 20)
	one.reagents.add_reagent(/datum/reagent/consumable/sugar, 20)
	two.reagents.add_reagent(/datum/reagent/phosphorus, 20)
	beakers += one
	beakers += two

/datum/bot_scenario/griefed/throws_smoke
	name = "chem: knockout smoke on somebody armed, from a safe distance"
	desc = "Somebody with a fire axe across the room and a grenade in the bag. Smoke doesn't care who it's on: it's thrown from a distance, and it stops them."
	layout = list(
		"###########",
		"#B.....C..#",
		"###########")
	time_limit = 30 SECONDS
	kit_backpack = list(/obj/item/grenade/chem_grenade/bot_knockout_smoke)

/datum/bot_scenario/griefed/throws_smoke/post_spawn()
	..()
	brain.nerve = 0.9
	var/obj/item/twohanded/fireaxe/axe = griefer_holds(/obj/item/twohanded/fireaxe)
	axe.wield(griefer)

/datum/bot_scenario/griefed/throws_smoke/grief()
	brain.on_attacked(griefer, "attacked", null)

/datum/bot_scenario/griefed/throws_smoke/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return griefer?.reagents?.has_reagent(/datum/reagent/toxin/chloralhydrate) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/griefed/needles_them
	name = "chem: a knockout syringe in somebody it's fighting"
	desc = "A chemist with chloral hydrate on it, set on by somebody. It sticks them with it."
	layout = list(
		"#######",
		"#.BC..#",
		"#######")
	kit_backpack = list(/obj/item/reagent_containers/syringe/lethal/choral)

/datum/bot_scenario/griefed/needles_them/post_spawn()
	..()
	brain.nerve = 0.9

/datum/bot_scenario/griefed/needles_them/grief()
	griefer_hand(INTENT_HARM)

/datum/bot_scenario/griefed/needles_them/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return griefer?.reagents?.has_reagent(/datum/reagent/toxin/chloralhydrate) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/griefed/keeps_it_clean
	name = "chem: a lethal stays in the bag against a greytider with a toolbox"
	desc = "The bag has cyanide and chloral in it. Somebody who's only got a toolbox isn't a case for lethal force: chloral it is."
	layout = list(
		"#######",
		"#.BC..#",
		"#######")
	kit_backpack = list(/obj/item/reagent_containers/syringe/lethal/choral, /obj/item/reagent_containers/syringe/bot_cyanide)

/obj/item/reagent_containers/syringe/bot_cyanide
	list_reagents = list(/datum/reagent/toxin/cyanide = 15)

/datum/bot_scenario/griefed/keeps_it_clean/post_spawn()
	..()
	brain.nerve = 0.9
	brain.set_playstyle(BOT_STYLE_PARANOID)
	griefer_holds(/obj/item/storage/toolbox/mechanical)

/datum/bot_scenario/griefed/keeps_it_clean/grief()
	griefer_hand(INTENT_HARM)

/datum/bot_scenario/griefed/keeps_it_clean/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(griefer.reagents.has_reagent(/datum/reagent/toxin/cyanide))
		fail_reason = "cyanide, for a toolbox"
		return BOT_GYM_FAIL
	return griefer.reagents.has_reagent(/datum/reagent/toxin/chloralhydrate) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Hippie's superboom, the saboteur's way (goals/sabotage_grenades.dm): three beakers, every machine, and a pill of it at the end
/datum/bot_scenario/chem_brew/superboom
	name = "chem: superboom in three beakers, every machine in the lab, into a pill"
	time_limit = 500 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large)

/datum/bot_scenario/chem_brew/superboom
	var/made_at = 0
	var/made_logged = FALSE

/datum/bot_scenario/chem_brew/superboom/brew()
	var/finder = text2path("/proc/bot_sabotage_brew") // the fix's: a build without it has no such brew
	return finder ? call(finder)(/datum/reagent/superboom) : null

/datum/bot_scenario/chem_brew/superboom/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// How long the superboom sits in the heater once it's made. Unstabilised it can go off by itself, and two full gyms lost the bot to it there.
	var/obj/machinery/chem_heater/H = locate() in range(3, bot)
	var/obj/item/reagent_containers/B = H?.beaker
	if(B?.reagents.get_reagent_amount(/datum/reagent/superboom))
		if(!made_at)
			made_at = world.time
			log_line("superboom made in the heater at [round(B.reagents.chem_temp, 0.1)] K")
	else if(made_at && !made_logged)
		made_logged = TRUE
		log_line("superboom in the heater for [(world.time - made_at) / 10] s")
	for(var/obj/item/reagent_containers/pill/P in bot.GetAllContents(/obj/item/reagent_containers/pill))
		var/amount = P.reagents.get_reagent_amount(/datum/reagent/superboom)
		if(amount >= 8)
			log_line("made [P] with [round(amount, 0.1)]u of superboom")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The dispenser down to a few units' worth of energy (reaction_planner.dm, "A dispenser too flat for the batch"): the screen's read at the
/// machine, the batch isn't poured, the dispenser's left to charge, and it isn't walked back to and refused again two minutes later.
/datum/bot_scenario/chem_brew/flat_dispenser
	name = "chem: a dispenser nearly out of energy is left to charge, not poured from till it refuses and tried again and again"
	desc = "Medbay's dispenser with 60 charge (6 units of pouring at the stock efficiency) and a bicaridine batch to make. Shift batch bm2_after (2026-11-28): with the dispenser run down, chemists and doctors poured until it refused ('wouldn't give me sugar: it's off or broken'), gave up and came back, 41 refusals in two shifts. It reads the energy, leaves it, and doesn't try it again inside the minute."
	time_limit = 60 SECONDS

/datum/bot_scenario/chem_brew/flat_dispenser/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/flat_dispenser/setup()
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	D.cell.charge = 60

/datum/bot_scenario/chem_brew/flat_dispenser/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("wouldn't give me"))
		fail_reason = "poured at the flat dispenser till it refused, and gave the batch up"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/chem_brew/flat_dispenser/on_timeout()
	var/looks = 0
	for(var/line in transcript)
		if(findtext(line, "nearly flat"))
			looks++
	if(!looks)
		fail_reason = "never read the dispenser's energy"
		return BOT_GYM_FAIL
	if(looks > 1)
		fail_reason = "went back to the flat dispenser [looks] times inside a minute"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A chemist with its backpack full and a fridge and a ChemDrobe in the lab (synthesize_medicine.dm, "The chemistry bag"): every pill it makes
/// goes into the fridge, none left on the ChemMaster's tray.
/datum/bot_scenario/chem_brew/pills_to_fridge
	name = "chem: a chemist with a full backpack gets every pill it makes into the fridge, none left on the ChemMaster's tray"
	desc = "Batch bm2_after (2026-11-28): with the beaker in one hand and a full backpack, each pill a chemist picked up had the last set down, two of every three were left on the tray and the fridge got one. The lab has a fridge (Y) and a ChemDrobe (R) with its two chemistry bags."
	layout = list(
		"#########",
		"#D.H.P.C#",
		"#.......#",
		"#.B...bY#",
		"#R.....M#",
		"#########")
	time_limit = 150 SECONDS
	var/obj/machinery/smartfridge/chemistry/fridge

/datum/bot_scenario/chem_brew/pills_to_fridge/build_tile(turf/T, char)
	switch(char)
		if("Y")
			fridge = place(char, new /obj/machinery/smartfridge/chemistry(T))
		if("R")
			place(char, new /obj/machinery/vending/wardrobe/chem_wardrobe(T))
		else
			return ..()

/datum/bot_scenario/chem_brew/pills_to_fridge/brew()
	// Bicaridine (the first of GLOB.bot_medicine_recipes) at twice the batch, for the four pills a ChemMaster run gives
	return list("reagent" = /datum/reagent/medicine/bicaridine, "ingredients" = list(/datum/reagent/carbon = 20, /datum/reagent/oxygen = 20, /datum/reagent/consumable/sugar = 20), "form" = "pill", "label" = "bicaridine", "dose" = 15)

/datum/bot_scenario/chem_brew/pills_to_fridge/make_goal()
	var/datum/bot_goal/synthesize_medicine/fixed/G = ..()
	G.fridge = fridge
	return G

/datum/bot_scenario/chem_brew/pills_to_fridge/post_spawn()
	..()
	give_job_id(list(ACCESS_MEDICAL, ACCESS_CHEMISTRY)) //the ChemDrobe takes a card
	for(var/i in 1 to 3) //its own brute pills: what it makes is for the fridge (keeps_for_self(), goals/chem_lab.dm)
		var/obj/item/reagent_containers/pill/P = new(bot.back)
		P.name = "own pill"
		P.reagents.add_reagent(/datum/reagent/medicine/tricordrazine, 15)
	for(var/i in 1 to 21) //a mid-shift chemist's backpack: no room in it
		new /obj/item/grenade/chem_grenade(bot.back)

/datum/bot_scenario/chem_brew/pills_to_fridge/proc/made_pills(atom/where)
	. = 0
	for(var/obj/item/reagent_containers/pill/P in where)
		if(P.reagents.get_reagent_amount(/datum/reagent/medicine/bicaridine) >= 1)
			.++

/datum/bot_scenario/chem_brew/pills_to_fridge/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("synthesize_medicine/fixed succeeded"))
		return BOT_GYM_PENDING
	var/stored = made_pills(fridge)
	var/left = made_pills(arena_area) //on its floors and tables
	log_line("[stored] pills in the fridge, [left] on the floor")
	if(left)
		fail_reason = "[left] of its pills left lying about, [stored] in the fridge"
		return BOT_GYM_FAIL
	if(!stored)
		fail_reason = "nothing in the fridge"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// No chemistry bag to be had (the ChemDrobe's two gone), its backpack and pockets full: it carries what it has a hand for and leaves the rest on
/// the tray, and never sets one pill down to pick up the next (batch bm3_after: 78 such set-downs by the medics the two bags didn't go round).
/datum/bot_scenario/chem_brew/pills_to_fridge/no_bag
	name = "chem: with no chemistry bag and nowhere to put them, a chemist doesn't set one pill down to pick up the next"
	desc = "As the full-backpack scenario, with no ChemDrobe and both pockets full too. It takes what it has a free hand for to the fridge and leaves the rest on the ChemMaster's tray."
	layout = list(
		"#########",
		"#D.H.P.C#",
		"#.......#",
		"#.B...bY#",
		"#......M#",
		"#########")

/datum/bot_scenario/chem_brew/pills_to_fridge/no_bag/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)
	for(var/i in 1 to 3) //brute pills of its own as well: the one it has a hand for is the fridge's, not kept (keeps_for_self())
		var/obj/item/reagent_containers/pill/P = new(bot.back)
		P.name = "own brute pill"
		P.reagents.add_reagent(/datum/reagent/medicine/bicaridine, 15)

/datum/bot_scenario/chem_brew/pills_to_fridge/no_bag/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("pill down for a moment"))
		fail_reason = "set a pill down to pick up the next"
		return BOT_GYM_FAIL
	if(!bot_transcript_said("synthesize_medicine/fixed succeeded"))
		return BOT_GYM_PENDING
	var/stored = made_pills(fridge)
	log_line("[stored] pills in the fridge, [made_pills(arena_area)] left about")
	if(!stored)
		fail_reason = "nothing in the fridge"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The ChemMaster's pill bottle slot (chem_master.dm "create"): with a bottle loaded, the pills go into it. They went on the tray, the room in the
/// bottle worked out and nothing put in it, a /tg/ slip (fixed 2026-11-28, hippie-marked).
/datum/bot_scenario/chem_brew/pill_bottle_slot
	name = "chem master: pills made with a pill bottle loaded go into the bottle, not on the tray"
	desc = "A ChemMaster with a pill bottle in its slot and 60u of bicaridine in its buffer. The chemist beside it presses the window's button for three pills: all three are in the bottle."
	time_limit = 10 SECONDS
	var/pressed = FALSE

/datum/bot_scenario/chem_brew/pill_bottle_slot/make_goal()
	return null

/datum/bot_scenario/chem_brew/pill_bottle_slot/setup()
	var/obj/machinery/chem_master/M = first_placed("M")
	var/obj/item/storage/pill_bottle/B = new(M)
	M.bottle = B
	M.reagents.add_reagent(/datum/reagent/medicine/bicaridine, 60)

/datum/bot_scenario/chem_brew/pill_bottle_slot/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/chem_master/M = first_placed("M")
	if(!pressed)
		pressed = TRUE
		bot.forceMove(get_step(M, WEST))
		brain.press(M, "create", list("type" = "pill", "amount" = 3, "volume" = 20, "name" = "test"))
		return BOT_GYM_PENDING
	var/in_bottle = 0
	for(var/obj/item/reagent_containers/pill/P in M.bottle)
		in_bottle++
	var/on_tray = 0
	for(var/obj/item/reagent_containers/pill/P in M.drop_location())
		on_tray++
	log_line("[in_bottle] in the bottle, [on_tray] on the tray")
	if(in_bottle == 3)
		return BOT_GYM_PASS
	fail_reason = "[in_bottle] pills in the bottle, [on_tray] on the tray"
	return BOT_GYM_FAIL

/// The same flat dispenser, with a doctor about with its headset on: the chemist says so on the medical channel, and the doctor knows not to go.
/datum/bot_scenario/chem_brew/flat_dispenser/said
	name = "chem: the chemist who finds the dispenser flat says so on the medical channel, and a doctor with a headset knows to leave it"
	desc = "As the flat dispenser, with a doctor wearing a medical headset in the room. Once the chemist has read the screen, the doctor counts the dispenser as charging too, without walking over (62 batches given up at a flat dispenser in batch bm3_pairD, each medic finding out for itself)."
	var/mob/living/carbon/human/doctor

/datum/bot_scenario/chem_brew/flat_dispenser/said/post_spawn()
	..()
	doctor = second_bot(get_step(first_marker("B"), EAST), "Doc Second")
	doctor.mind.assigned_role = "Medical Doctor"
	if(!doctor.ears)
		doctor.equip_to_slot_or_del(new /obj/item/radio/headset/headset_med(doctor), ITEM_SLOT_EARS)

/datum/bot_scenario/chem_brew/flat_dispenser/said/on_timeout()
	. = ..()
	if(. != BOT_GYM_PASS)
		return
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	if(!doctor?.bot_brain || !doctor.bot_brain.dispenser_flat(D))
		fail_reason = "the doctor doesn't know the dispenser's flat"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
