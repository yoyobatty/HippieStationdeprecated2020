// Bot gym scenarios for the bot content push 2026-11-28, area "chem" (goals/reaction_planner.dm).
//
// Two kinds here: coverage counts that need no bot (the planner against the game's own reactions, a beaker and the real rules), and sweeps
// that put a Chemist or a Bartender in an arena with the real machines and make N things picked from the game's own list.

/// Real reactions in a real beaker, the stages of a plan done in order the way the machines do them: what the game makes of it.
/proc/bot_dry_run_in_beaker(obj/item/reagent_containers/glass/beaker/B, list/stages)
	var/datum/reagents/R = B.reagents
	var/list/beakers = list(B)
	for(var/list/stage in stages)
		switch(stage[1])
			if("beaker")
				var/n = stage[2]
				while(length(beakers) < n)
					beakers += new /obj/item/reagent_containers/glass/beaker/large(get_turf(B))
				var/obj/item/reagent_containers/glass/beaker/current = beakers[n]
				R = current.reagents
			if("pour")
				var/obj/item/reagent_containers/glass/beaker/from = beakers[stage[2]]
				var/obj/item/reagent_containers/glass/beaker/into = beakers[stage[3]]
				from.reagents.trans_to(into, length(stage) > 3 ? min(stage[4], from.reagents.total_volume) : from.reagents.total_volume)
			if("add")
				for(var/reagent in stage[2])
					R.add_reagent(reagent, stage[2][reagent])
			if("heat", "cool")
				var/target = stage[2] + (stage[1] == "heat" ? 1 : -1) * (length(stage) > 2 && isnum(stage[3]) ? stage[3] : 0)
				var/list/between = list()
				for(var/t in GLOB.reaction_temp_thresholds)
					if(target > R.chem_temp ? (t > R.chem_temp && t <= target) : (t < R.chem_temp && t >= target))
						between += t
				between = sortTim(between, target > R.chem_temp ? GLOBAL_PROC_REF(cmp_numeric_asc) : GLOBAL_PROC_REF(cmp_numeric_dsc))
				for(var/t in between)
					R.chem_temp = t
					R.handle_reactions()
				R.chem_temp = target
				R.handle_reactions()
			if("press")
				R.chem_pressure = stage[2]
				R.handle_reactions()
			if("spin")
				R.chem_centrifuged = TRUE
				R.handle_reactions()
	for(var/i in 2 to length(beakers))
		qdel(beakers[i])

/// The coverage count: every reaction the game has that a planner may use, planned from a stock chem dispenser, and checked in a beaker.
/datum/bot_scenario/chem_plan_coverage
	name = "chem sweep: the planner against every medicine and chemical the game's reactions make (no bot)"
	desc = "No bot. Of every reagent a usable reaction makes: how many the planner has a way to make from a stock chem dispenser, and for how many a beaker, given the plan's pours and machine stages, ends up with what the plan said it would."
	layout = list(
		"#####",
		"#B.t#",
		"#####")
	time_limit = 120 SECONDS
	var/done = FALSE

/datum/bot_scenario/chem_plan_coverage/make_goal()
	return null

/datum/bot_scenario/chem_plan_coverage/proc/dispenser_sources(dispenser_type)
	var/obj/machinery/chem_dispenser/D = new dispenser_type(first_marker("t"))
	. = D.dispensable_reagents.Copy()
	qdel(D)

/datum/bot_scenario/chem_plan_coverage/check()
	if(done)
		return BOT_GYM_PASS
	done = TRUE
	if(!text2path("/datum/bot_planner")) //a build without the planner (the fix's: reached by name so "before" compiles)
		fail_reason = "no planner in this build"
		return BOT_GYM_FAIL
	var/list/sources = dispenser_sources(/obj/machinery/chem_dispenser)
	var/datum/planner = call("/proc/bot_planner_for")(sources, list("heat", "cool", "press", "spin"))
	var/list/makeable = call("/proc/bot_makeable_reagents")()
	var/medicines = 0
	var/planned = 0
	var/planned_medicines = 0
	var/right = 0
	var/right_medicines = 0
	var/list/wrong = list()
	var/list/missing = list()
	var/list/by_machine = list()
	var/list/blockers = list()
	var/list/failed_plans = list()
	var/list/in_several_beakers = list()
	var/obj/item/reagent_containers/glass/beaker/large/B = new(first_marker("t"))
	var/worst_ms = 0
	var/worst_name
	var/total_ms = 0
	var/plans_made = 0
	var/list/given_up = list()
	for(var/reagent in makeable)
		var/medicine = ispath(reagent, /datum/reagent/medicine)
		if(medicine)
			medicines++
		if(reagent in sources)
			continue //poured, not made
		var/plan_mark = TICK_USAGE_REAL
		var/list/brew = call(planner, "plan")(reagent, 100)
		// What one call held the tick for: the build with the planner's budget gives a plan up in its first go when it's too much for one
		// tick (and finishes it in the background); "before" has no budget, and the call is the whole plan
		var/plan_ms = TICK_DELTA_TO_MS(TICK_USAGE_REAL - plan_mark)
		if(plan_ms > worst_ms)
			worst_ms = plan_ms
			worst_name = bot_reagent_name_of(reagent)
		var/list/pending = ("pending" in planner.vars) ? planner.vars["pending"] : null //(no such var before the budget)
		if(!brew && length(pending) && pending["[reagent]|100"])
			// Left for the background: made here in full to check the beaker against the plan
			var/full_mark = TICK_USAGE_REAL
			brew = call(planner, "plan")(reagent, 100, 2) //BOT_PLAN_UNLIMITED
			given_up += "[bot_reagent_name_of(reagent)] ([round(TICK_DELTA_TO_MS(TICK_USAGE_REAL - full_mark) + plan_ms)] ms in all)"
		else if(brew)
			plans_made++
			total_ms += plan_ms
		if(!brew)
			var/why = call(planner, "why_not")(reagent)
			if(medicine)
				missing += "[bot_reagent_name_of(reagent)] ([why])"
			if(findtext(why, "plan failed"))
				failed_plans += "[bot_reagent_name_of(reagent)] ([copytext(why, 1, 330)])"
			// What stops most of them: the first thing each lacks
			why = copytext(why, 1, findtext(why, ":") || 60)
			var/list/first_reason = splittext(why, " / ")
			blockers[first_reason[1]] = (blockers[first_reason[1]] || 0) + 1
			continue
		planned++
		if(medicine)
			planned_medicines++
		if(brew["split"])
			in_several_beakers += bot_reagent_name_of(reagent)
		for(var/machine in brew["machines"])
			by_machine[machine]++
		B.reagents.clear_reagents()
		B.reagents.chem_temp = 300
		B.reagents.chem_pressure = 0
		B.reagents.chem_centrifuged = FALSE
		bot_dry_run_in_beaker(B, brew["stages"])
		var/got = B.reagents.get_reagent_amount(reagent)
		if(got >= brew["yield"] - 1 && got >= 10)
			right++
			if(medicine)
				right_medicines++
		else
			wrong += "[bot_reagent_name_of(reagent)] (plan [round(brew["yield"], 0.1)]u, beaker [round(got, 0.1)]u: [json_encode(brew["stages"])])"
	qdel(B)
	var/list/shadowed = list()
	for(var/reagent in sources)
		var/datum/reagent/R = reagent
		if(GLOB.name2reagent[ckey(initial(R.name))] != reagent)
			shadowed += "[initial(R.name)] (the button finds [GLOB.name2reagent[ckey(initial(R.name))]])"
	log_line("dispenser buttons that pour something else: [length(shadowed) ? jointext(shadowed, ", ") : "none"]")
	log_line("[length(makeable)] reagents a usable reaction makes; [length(sources & makeable)] of them the dispenser pours itself")
	log_line("planned from a stock chem dispenser: [planned] ([planned_medicines] of the [medicines] medicines)")
	log_line("made in several beakers poured together: [length(in_several_beakers)] ([jointext(in_several_beakers, ", ")])")
	log_line("planning cost: [round(total_ms / max(plans_made, 1), 0.1)] ms a plan on average, the worst single tick [round(worst_ms, 1)] ms ([worst_name]); the planner's own count of its longest go: [("worst_slice_ms" in planner.vars) ? "[round(planner.vars["worst_slice_ms"], 0.1)] ms" : "none (no budget)"]")
	log_line("too costly for one tick, given up in the first go and made in the background in the game: [length(given_up)] ([jointext(given_up, ", ")])")
	log_line("beaker agrees with the plan: [right] of [planned] ([right_medicines] of the [planned_medicines] medicines)")
	var/list/machine_text = list()
	for(var/machine in by_machine)
		machine_text += "[machine] [by_machine[machine]]"
	log_line("plans using: [jointext(machine_text, ", ")]")
	log_line("medicines with no plan: [jointext(missing, ", ")]")
	sortTim(blockers, GLOBAL_PROC_REF(cmp_numeric_dsc), TRUE)
	var/list/blocker_text = list()
	for(var/why in blockers)
		blocker_text += "[why] [blockers[why]]"
		if(length(blocker_text) >= 18)
			break
	for(var/line in failed_plans)
		log_line("   no way found: [line]")
	log_line("what stops the rest, by the first thing they lack: [jointext(blocker_text, ", ")]")
	log_line("plan and beaker disagree: [jointext(wrong, "; ")]")
	if(worst_ms > 50)
		fail_reason = "[worst_name]'s plan held the tick for [round(worst_ms)] ms: no plan may take more than about 20"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS


// ---------------------------------------------------------------------------------------------
// A chemist working a recipe the planner read out of the game
// ---------------------------------------------------------------------------------------------

/// The chem lab of scenarios_chem.dm, with the goal's brew made by the planner from what that lab has: a pill (or patch) with the reagent in it.
/// "Before" has no planner, so the brew's null and nothing is made.
/datum/bot_scenario/chem_planned
	layout = list(
		"#########",
		"#D.H.P.C#",
		"#.......#",
		"#.B...b.#",
		"#......M#",
		"#########")
	job = "Chemist"
	time_limit = 400 SECONDS
	max_goal_attempts = 1
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/syringe)
	/// The reagent to make.
	var/reagent
	/// The form it comes out in, or nothing for what the planner says.
	var/form
	/// The brew the planner gave.
	var/list/planned

/datum/bot_scenario/chem_planned/build_tile(turf/T, char)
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

/datum/bot_scenario/chem_planned/post_spawn()
	..()
	brain.set_playstyle(BOT_STYLE_NORMAL)
	brain.job_is_chemist_for_gym = TRUE

/datum/bot_scenario/chem_planned/make_goal()
	if(!hascall(brain, "planned_brew")) //a build without the planner
		return ..()
	// A plan too costly for one tick is given up on in the first ask (and finished in the background); the goal here is made once, so the plan
	// is worked out in full first (a chemist in a round asks again and gets it)
	var/datum/planner = call(brain, "chem_planner")()
	if(planner && hascall(planner, "plan_in_background"))
		for(var/capacity in list(50, 100))
			call(planner, "plan")(reagent, capacity, 2) //BOT_PLAN_UNLIMITED
	planned = call(brain, "planned_brew")(reagent, form)
	log_line("planned: [planned ? "[round(planned["yield"], 0.1)]u of [planned["label"]], [length(planned["stages"])] stages, machines [english_list(planned["machines"], "none")], order [planned["order"]]" : "no plan"]")
	if(!planned)
		return ..()
	var/datum/bot_goal/synthesize_medicine/fixed/G = new
	G.brew = planned
	return G

/// Which of what the bot is carrying is a pill, a patch or a bottle with this reagent in it, and how much it's got.
/datum/bot_scenario/chem_planned/proc/made()
	var/list/where = bot.GetAllContents(/obj/item/reagent_containers)
	for(var/obj/item/reagent_containers/C in range(6, bot)) //what's left by the ChemMaster counts too: hands are two
		where |= C
	for(var/obj/item/reagent_containers/C in where)
		if(!(istype(C, /obj/item/reagent_containers/pill) || istype(C, /obj/item/reagent_containers/glass/bottle)))
			continue
		if(C.reagents.get_reagent_amount(reagent) >= 5)
			return C
	return null

/datum/bot_scenario/chem_planned/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/reagent_containers/C = made()
	if(C)
		log_line("made [C] with [round(C.reagents.get_reagent_amount(reagent), 0.1)]u of [bot_reagent_name_of(reagent)]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/proc/bot_reagent_name_of(reagent)
	var/datum/reagent/R = GLOB.chemical_reagents_list[reagent]
	return R ? R.name : "[reagent]"

/datum/bot_scenario/chem_planned/charcoal
	name = "chem planned: charcoal, from the game's recipes (oil, ash, salt, two heatings)"
	reagent = /datum/reagent/medicine/charcoal

/datum/bot_scenario/chem_planned/perfluorodecalin
	name = "chem planned: perfluorodecalin as a patch, hot, through oil"
	reagent = /datum/reagent/medicine/perfluorodecalin

/datum/bot_scenario/chem_planned/atropine
	name = "chem planned: atropine, five intermediates in an order that keeps them apart"
	reagent = /datum/reagent/medicine/atropine

/datum/bot_scenario/chem_planned/pen_acid
	name = "chem planned: pentetic acid, six ingredients and every machine it needs"
	reagent = /datum/reagent/medicine/pen_acid

/datum/bot_scenario/chem_planned/potassium_iodide
	name = "chem planned: potassium iodide, two buttons"
	reagent = /datum/reagent/medicine/potass_iodide
	time_limit = 90 SECONDS

// ---------------------------------------------------------------------------------------------
// The bar
// ---------------------------------------------------------------------------------------------

/// A plan that's too much for one tick (Krokodil's is about 300 ms) mustn't freeze the server: the first ask gives it up inside a tick's
/// worth of time, and it's finished a slice a tick in the background, so that a later ask has it. "Before" works it out in the one ask.
/datum/bot_scenario/chem_plan_coverage/background
	name = "chem sweep: a plan too costly for one tick is given up in the first go and finished in the background (no bot)"
	desc = "No bot. A fresh planner is asked for Krokodil's plan, which takes about 300 ms to work out. The ask mustn't hold the tick for more than about 20 ms, and a few ticks later the plan has to be there."
	time_limit = 20 SECONDS
	var/datum/planner
	var/reagent

/datum/bot_scenario/chem_plan_coverage/background/check()
	if(!planner)
		var/planner_type = text2path("/datum/bot_planner")
		if(!planner_type)
			fail_reason = "no planner in this build"
			return BOT_GYM_FAIL
		planner = new planner_type(dispenser_sources(/obj/machinery/chem_dispenser), list("heat", "cool", "press", "spin")) //its own: nothing planned yet
		reagent = text2path("/datum/reagent/drug/krokodil")
		var/mark = TICK_USAGE_REAL
		var/list/brew = call(planner, "plan")(reagent, 100)
		var/first_ms = TICK_DELTA_TO_MS(TICK_USAGE_REAL - mark)
		log_line("krokodil asked for the first time: [round(first_ms, 1)] ms held the tick, [brew ? "and the plan's there" : "no plan yet"]")
		if(first_ms > 50)
			fail_reason = "one ask for a plan held the tick for [round(first_ms)] ms: no plan may take more than about 20"
			return BOT_GYM_FAIL
		return brew ? BOT_GYM_PASS : BOT_GYM_PENDING
	var/list/brew = call(planner, "plan")(reagent, 100)
	if(!brew)
		return BOT_GYM_PENDING
	var/worst = ("worst_slice_ms" in planner.vars) ? planner.vars["worst_slice_ms"] : 0
	log_line("krokodil's plan was there [round((world.time - start_time) / 10, 0.1)] s later (the longest go [round(worst, 0.1)] ms): [round(brew["yield"], 0.1)]u in [brew["steps"]] steps")
	if(worst > 50)
		fail_reason = "the plan was worked out, but one go held the tick for [round(worst)] ms"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The coverage count for the bar: every drink reaction in the game (a reaction that makes something a glass of has a name), how many the
/// stock booze and soda dispensers can pour the ingredients for, and for how many a real glass, given the pours in the planned order, ends up
/// with the drink.
/datum/bot_scenario/bar_plan_coverage
	name = "bar sweep: the planner against every drink recipe the game has (no bot)"
	desc = "No bot. Of every reaction that makes a drink: how many the booze and soda dispensers can pour the makings of, and for how many a real glass, given the planned pours in order, comes out with the drink."
	layout = list(
		"#####",
		"#B.t#",
		"#####")
	time_limit = 60 SECONDS
	var/done = FALSE

/datum/bot_scenario/bar_plan_coverage/make_goal()
	return null

/datum/bot_scenario/bar_plan_coverage/check()
	if(done)
		return BOT_GYM_PASS
	done = TRUE
	if(!text2path("/datum/bot_drink/planned"))
		fail_reason = "no planner in this build"
		return BOT_GYM_FAIL
	var/mark = TICK_USAGE_REAL
	var/list/menu = call("/proc/bot_planned_drinks")(TRUE)
	log_line("planning the whole bar menu the first time: [round(TICK_DELTA_TO_MS(TICK_USAGE_REAL - mark), 1)] ms")
	var/list/drink_reactions = list()
	if(!GLOB.chemical_reactions_list)
		build_chemical_reactions_list()
	for(var/first in GLOB.chemical_reactions_list)
		for(var/datum/chemical_reaction/C as anything in GLOB.chemical_reactions_list[first])
			for(var/result in C.results)
				if(call("/proc/bot_is_drink")(result))
					drink_reactions[result] = TRUE
	var/right = 0
	var/list/wrong = list()
	var/list/mixed_with = list()
	var/obj/item/reagent_containers/food/drinks/drinkingglass/G = new(first_marker("t"))
	for(var/datum/bot_drink/D as anything in menu)
		G.reagents.clear_reagents()
		for(var/reagent in D.pours)
			G.reagents.add_reagent(reagent, D.pours[reagent])
		var/got = G.reagents.get_reagent_amount(D.vars["reagent"])
		if(length(G.reagents.reagent_list) > 1)
			var/list/held = list()
			for(var/datum/reagent/R in G.reagents.reagent_list)
				held += "[R.name] [round(R.volume, 0.1)]"
			mixed_with += "[D.name]: [jointext(held, ", ")] (poured [json_encode(D.pours)])"
		if(got >= D.vars["yield"] - 1)
			right++
		else
			wrong += "[D.name] (plan [round(D.vars["yield"], 0.1)]u, glass [round(got, 0.1)]u)"
	qdel(G)
	var/list/shadowed = list()
	for(var/reagent in GLOB.vars["bot_planned_sources"])
		var/datum/reagent/R = reagent
		if(GLOB.name2reagent[ckey(initial(R.name))] != reagent)
			shadowed += "[initial(R.name)] (the button finds [GLOB.name2reagent[ckey(initial(R.name))]])"
	log_line("bar dispenser buttons that pour something else: [length(shadowed) ? jointext(shadowed, ", ") : "none"]")
	var/straight = 0
	for(var/datum/bot_drink/D as anything in menu)
		if(D.vars["reagent"] in GLOB.vars["bot_planned_sources"])
			straight++
	log_line("[length(drink_reactions)] drinks a reaction makes; the stock bar can pour the makings of [length(menu) - straight] of them")
	log_line("[length(menu)] drinks on the bar's menu: [length(menu) - straight] mixed from a recipe, [straight] poured as the machines have them")
	log_line("a glass agrees with the plan: [right] of [length(menu)]")
	var/list/small = list()
	for(var/datum/bot_drink/D as anything in menu)
		if(D.vars["yield"] < 25)
			small += "[D.name] [round(D.vars["yield"])]u"
	log_line("drinks that come to under 25u a glass: [length(small)] ([jointext(small, ", ")])")
	log_line("plan and glass disagree: [jointext(wrong, "; ")]")
	log_line("glass holds more than the drink: [length(mixed_with)]")
	for(var/line in mixed_with)
		log_line("   [line]")
	return BOT_GYM_PASS

/// A bartender at the bar, given one drink picked from that list to mix: run number n makes the n-th of the list in a fixed scramble
/// (bar-sweep-start=N on the command line skips the first N: more than 50 runs of a scenario aren't allowed at once). Whether the glass on
/// the bar top comes out holding the drink.
/datum/bot_scenario/duty/bar/sweep
	name = "bar sweep: a drink picked from the game's own recipes, mixed at the bar"
	desc = "A Booze-O-Mat, the two dispensers and a bar top. Each run is a different drink from the game's recipe list. The bartender gets a glass, pours what it takes at each machine with the machine's buttons, and sets the drink on the bar."
	layout = list(
		"###########",
		"#O.b.s.t..#",
		"#B........#",
		"###########")
	time_limit = 150 SECONDS
	max_goal_attempts = 1
	var/datum/bot_drink/drink

/datum/bot_scenario/duty/bar/sweep/setup()
	..()
	if(!text2path("/datum/bot_drink/planned"))
		return
	var/list/menu = call("/proc/bot_planned_drinks")(TRUE)
	var/list/keyed = list()
	var/list/order = list()
	for(var/datum/bot_drink/D as anything in menu)
		var/key = md5(D.name)
		keyed[key] = D
		order += key
	sortTim(order, GLOBAL_PROC_REF(cmp_text_asc))
	if(!length(order))
		return
	var/start = text2num(world.params["bar-sweep-start"]) || 0
	drink = keyed[order[((start + run_index - 1) % length(order)) + 1]]

/datum/bot_scenario/duty/bar/sweep/issue_goal()
	if(!drink)
		log_line("no planner, no drink to make")
		return
	goal_attempts++
	log_line("mixing a [drink.name]: [json_encode(drink.pours)]")
	brain.assign_goal(new /datum/bot_goal/mix_drink(drink))

/datum/bot_scenario/duty/bar/sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!drink)
		fail_reason = "no planner in this build"
		return BOT_GYM_FAIL
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in poured())
		var/got = G.reagents.get_reagent_amount(drink.vars["reagent"])
		if(got >= max(5, drink.vars["yield"] * 0.6))
			log_line("made a [drink.name]: [round(got, 0.1)]u of it in the glass")
			return BOT_GYM_PASS
		var/list/held = list()
		for(var/datum/reagent/R in G.reagents.reagent_list)
			held += "[R.name] [round(R.volume, 0.1)]"
		fail_reason = "a glass of [english_list(held)], not a [drink.name]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// A drink only the game's recipe list has (the hand-written menu is six): asked for by name at the bar.
/datum/bot_scenario/duty/bar/order_by_name
	name = "bar: a customer asks for a margarita, which no menu of the bar's had, and gets one"
	desc = "A customer at the bar asks for a margarita. The bartender reads it off the game's drink recipes (tequila, triple sec and lime juice), pours it at the two machines with their buttons and says it's on the bar."
	layout = list(
		"###########",
		"#O.b.s.t..#",
		"#B.....C..#",
		"###########")
	time_limit = 120 SECONDS
	var/mob/living/carbon/human/customer

/datum/bot_scenario/duty/bar/order_by_name/post_spawn()
	..()
	customer = stand_in(first_marker("C"), "Casey Customer")
	if(text2path("/datum/bot_drink/planned"))
		call("/proc/bot_planned_drinks")(TRUE) //the menu's built a drink at a time between ticks: a busy server hasn't finished it by the time somebody asks
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/duty/bar/order_by_name/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(customer))
		return
	log_line("customer: \"Can I get a margarita please?\"")
	customer.say("Can I get a margarita please?")

/datum/bot_scenario/duty/bar/order_by_name/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_said_starting("Margarita for Casey"))
		return BOT_GYM_PENDING
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in poured())
		if(G.reagents.has_reagent(/datum/reagent/consumable/ethanol/margarita))
			return BOT_GYM_PASS
	fail_reason = "said the margarita was on the bar, and it isn't"
	return BOT_GYM_FAIL

/// A regular who's been served before, in view: their usual is the first thing poured, with nobody asking.
/datum/bot_scenario/duty/bar/regular
	name = "bar: a regular's in, and the bartender pours their usual without being asked"
	desc = "The bartender knows Casey by sight as somebody who has the bilk. Casey stands at the bar saying nothing. The first drink poured is a bilk, and it says the usual's on the bar."
	layout = list(
		"###########",
		"#O.b.s.t..#",
		"#B.....C..#",
		"###########")
	time_limit = 120 SECONDS
	var/mob/living/carbon/human/customer
	var/datum/bot_drink/usual
	/// post_spawn() waits for the bar's menu to be built: judging doesn't start till it's done.
	var/ready = FALSE

/datum/bot_scenario/duty/bar/regular/post_spawn()
	..()
	customer = stand_in(first_marker("C"), "Casey Customer")
	if(!("bar_regulars" in brain.vars) || !text2path("/datum/bot_drink/planned"))
		ready = TRUE
		return //a build without the fix: nobody's a regular
	var/list/menu = call("/proc/bot_planned_drinks")(TRUE)
	for(var/datum/bot_drink/D as anything in menu)
		if(D.name == "white russian")
			usual = D
	brain.vars["bar_regulars"] = list(WEAKREF(customer) = usual)
	ready = TRUE

/datum/bot_scenario/duty/bar/regular/issue_goal()
	if(ready) //not before the regular's been made one
		..()

/datum/bot_scenario/duty/bar/regular/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ready)
		return BOT_GYM_PENDING
	if(!usual)
		fail_reason = "no regulars or no white russian on this build"
		return BOT_GYM_FAIL
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in poured())
		if(G.reagents.has_reagent(/datum/reagent/consumable/ethanol/white_russian))
			return bot_said_starting("Casey, the usual") ? BOT_GYM_PASS : BOT_GYM_PENDING
		fail_reason = "the first drink out wasn't their usual"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// What a customer asks for by how it feels: no arena work, a count over a few hundred orders.
/datum/bot_scenario/bar_mood
	name = "bar: somebody who's had enough orders something soft, somebody shaken by a death orders something strong"
	desc = "No bar. A few hundred drinks asked for by the same person: drunk, they're mostly soft ones; shaken (hardened), more of them strong than when calm."
	layout = list(
		"#####",
		"#B..#",
		"#####")
	time_limit = 60 SECONDS
	var/done = FALSE

/datum/bot_scenario/bar_mood/make_goal()
	return null

/datum/bot_scenario/bar_mood/post_spawn()
	..()
	brain.set_playstyle(BOT_STYLE_NORMAL) //the playstyle rolled at spawn (paranoid counts as shaken) would move the baseline

/datum/bot_scenario/bar_mood/proc/share(strong_only)
	var/hits = 0
	var/n = 300
	for(var/i in 1 to n)
		brain.vars["favourite_drink"] = null
		var/datum/bot_drink/D = call("/proc/bot_drink_to_order")(brain)
		if(!D)
			continue
		if(strong_only ? D.vars["strength"] > 40 : D.vars["strength"] > 0)
			hits++
	return hits / n

/datum/bot_scenario/bar_mood/check()
	if(done)
		return BOT_GYM_PASS
	done = TRUE
	if(!text2path("/datum/bot_drink/planned"))
		fail_reason = "no planner in this build"
		return BOT_GYM_FAIL
	call("/proc/bot_planned_drinks")(TRUE) //the whole menu, not what's been built so far
	brain.hardened = FALSE
	brain.sociability = 0.3
	brain.temper = 0.5
	bot.drunkenness = 0
	var/calm_strong = share(TRUE)
	var/calm_booze = share(FALSE)
	bot.drunkenness = 40
	var/drunk_booze = share(FALSE)
	bot.drunkenness = 0
	brain.hardened = TRUE
	var/shaken_strong = share(TRUE)
	log_line("calm: [round(calm_booze * 100)]% alcoholic, [round(calm_strong * 100)]% strong; drunk: [round(drunk_booze * 100)]% alcoholic; shaken: [round(shaken_strong * 100)]% strong")
	if(drunk_booze > 0.3)
		fail_reason = "had enough and still orders booze [round(drunk_booze * 100)]% of the time"
		return BOT_GYM_FAIL
	if(shaken_strong < calm_strong + 0.1)
		fail_reason = "shaken it orders strong drinks [round(shaken_strong * 100)]% of the time, calm [round(calm_strong * 100)]%"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A chemist at the real machines given one reagent picked from the planner's list for a stock chem dispenser: run number n makes the n-th in
/// a fixed scramble (chem-sweep-start=N on the command line skips the first N; no more than 50 runs of a scenario at once). The pill (or
/// bottle) it ends with is judged on what's in it. Run all of them with "chem sweep: a reagent" and as many runs as the planner lists
/// (the coverage scenario says how many that is).
/datum/bot_scenario/chem_planned/sweep
	name = "chem sweep: a reagent picked from the game's own recipes, made at the dispenser"
	desc = "A chem dispenser, heater, pressure chamber, centrifuge and ChemMaster. Each run is a different reagent a reaction makes, picked from what the planner has a way to make from the dispenser. The chemist plans it, works the machines with their buttons, and ends with a pill of it."
	time_limit = 450 SECONDS //inside the gym's own ten minutes: a run that's slow is a FAIL, not left unfinished
	form = "pill" //whatever the stock table would make of it
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/syringe)

/datum/bot_scenario/chem_planned/sweep/setup()
	if(!text2path("/datum/bot_planner"))
		return
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	var/planner = call("/proc/bot_planner_for")(D.dispensable_reagents.Copy(), list("heat", "cool", "press", "spin"))
	var/list/keyed = list()
	var/list/order = list()
	var/list/makeable = call("/proc/bot_makeable_reagents")()
	for(var/target in makeable)
		if(target in D.dispensable_reagents)
			continue
		if(!call(planner, "plan")(target, 100))
			continue
		var/key = md5("[target]")
		keyed[key] = target
		order += key
	sortTim(order, GLOBAL_PROC_REF(cmp_text_asc))
	if(!length(order))
		return
	var/start = text2num(world.params["chem-sweep-start"]) || 0
	reagent = keyed[order[((start + run_index - 1) % length(order)) + 1]]

/datum/bot_scenario/chem_planned/sweep/make_goal()
	if(!reagent)
		fail_reason = "no planner in this build"
		return ..()
	log_line("making [bot_reagent_name_of(reagent)]")
	return ..()

/datum/bot_scenario/chem_planned/sweep/check()
	if(!reagent)
		fail_reason = "no planner in this build"
		return BOT_GYM_FAIL
	. = ..()
	if(. == BOT_GYM_PENDING && !planned && world.time > start_time + 10 SECONDS)
		fail_reason = "no plan for [bot_reagent_name_of(reagent)]"
		return BOT_GYM_FAIL
	if(. == BOT_GYM_FAIL && !fail_reason)
		fail_reason = "[bot_reagent_name_of(reagent)] didn't come out"

// ---------------------------------------------------------------------------------------------
// What the chemist decides to make
// ---------------------------------------------------------------------------------------------

/// A lab with Medbay's chemical fridge, stocked to what Medbay wants of each medicine but what's left out, and a chemist given the plain goal
/// (the same one a round gives it) to see what it picks.
/datum/bot_scenario/chem_planned/picks
	layout = list(
		"#########",
		"#D.H.P.C#",
		"#.......#",
		"#.B.Y.b.#",
		"#......M#",
		"#########")
	time_limit = 300 SECONDS
	/// Reagents that aren't stocked: what the chemist should make one of.
	var/list/left_out = list()
	/// Reagents any of which will do.
	var/list/wanted_any = list()
	var/obj/machinery/smartfridge/chemistry/fridge

/datum/bot_scenario/chem_planned/picks/build_tile(turf/T, char)
	if(char == "Y")
		fridge = place(char, new /obj/machinery/smartfridge/chemistry(T))
		return
	return ..()

/datum/bot_scenario/chem_planned/picks/setup()
	var/list/uses = GLOB.vars["bot_medicine_uses"]
	if(!length(uses)) //without the table: a full fridge all the same, of bicaridine
		for(var/i in 1 to 30)
			var/obj/item/reagent_containers/pill/P = new(fridge)
			P.reagents.add_reagent(/datum/reagent/medicine/bicaridine, 15)
		return
	for(var/reagent in uses)
		if(reagent in left_out)
			continue
		var/list/use = uses[reagent]
		for(var/i in 1 to use[3] + 1)
			var/obj/item/reagent_containers/pill/P = new(fridge)
			P.reagents.add_reagent(reagent, 15)
	fridge.update_icon()

/datum/bot_scenario/chem_planned/picks/post_spawn()
	..()
	// Three healing pills of its own in the bag, so what it makes for itself isn't the first thing (brew_for_self(), goals/chem_lab.dm)
	for(var/i in 1 to 3)
		var/obj/item/reagent_containers/pill/P = new(bot.back)
		P.reagents.add_reagent(/datum/reagent/medicine/tricordrazine, 15)

/datum/bot_scenario/chem_planned/picks/make_goal()
	return new /datum/bot_goal/synthesize_medicine() //its own choice of brew

/// What it made, in the fridge or on it: a pill or patch of any of what's wanted.
/datum/bot_scenario/chem_planned/picks/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/things = list()
	things += fridge.contents
	things += bot.GetAllContents(/obj/item/reagent_containers)
	for(var/obj/item/reagent_containers/C in things)
		if(!istype(C, /obj/item/reagent_containers/pill))
			continue
		for(var/reagent in wanted_any)
			if(C.reagents.get_reagent_amount(reagent) >= 5) //the scenario stocked none of these: it made it
				log_line("made [C] with [round(C.reagents.get_reagent_amount(reagent), 0.1)]u of [bot_reagent_name_of(reagent)]")
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chem_planned/picks/shortage
	name = "chem picks: the fridge is short of toxin medicine, so the chemist makes some"
	desc = "Medbay's fridge has what it wants of every medicine but charcoal and antitoxin. The chemist, given the plain goal, picks one of those and makes it, rather than the bicaridine it always made."
	left_out = list(/datum/reagent/medicine/charcoal, /datum/reagent/medicine/antitoxin)
	wanted_any = list(/datum/reagent/medicine/charcoal, /datum/reagent/medicine/antitoxin)

/datum/bot_scenario/chem_planned/picks/demand
	name = "chem picks: a doctor went without potassium iodide, so the chemist makes some though the fridge is full"
	desc = "Medbay's fridge is stocked to what it wants of everything but potassium iodide, and a doctor went looking for some a minute ago. The chemist makes it."
	left_out = list(/datum/reagent/medicine/potass_iodide)
	wanted_any = list(/datum/reagent/medicine/potass_iodide)
	time_limit = 90 SECONDS

/datum/bot_scenario/chem_planned/picks/demand/setup()
	..()
	if(text2path("/datum/bot_planner")) //the fix's: by name, so "before" compiles
		call("/proc/bot_note_chem_demand")(/datum/reagent/medicine/potass_iodide, first_marker("B"))

/// MetaStation's chemical fridge is set in the wall between Chemistry and Medbay, a table beside it on the lab side and an airlock above it.
/// The only straight-on tile to it is Medbay's, and every batch the chemist went out through the airlock to put it away and came back
/// (Bot Shift night4). Letters: Y the fridge, A the airlock, o the floor on the far side, t the table.
/datum/bot_scenario/chem_planned/picks/demand/wall_fridge
	name = "chem picks: the fridge set in the lab's wall with a table beside it, the chemist puts its pills away from inside"
	desc = "As the potassium iodide a doctor went without, with the fridge in the wall and a table in front of it. The chemist reaches it across the corner of the table, as a player does, and doesn't go out through the airlock and round to it."
	layout = list(
		"###########",
		"#ooo#D...M#",
		"#oooA.....#",
		"#oooYt..B.#",
		"#ooo#..b..#",
		"###########")
	var/went_out = FALSE

/datum/bot_scenario/chem_planned/picks/demand/wall_fridge/build_tile(turf/T, char)
	if(char == "A")
		place(char, new /obj/machinery/door/airlock(T))
		return
	return ..()

/datum/bot_scenario/chem_planned/picks/demand/wall_fridge/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/here = get_turf(bot)
	if(!went_out && ((here in markers["o"]) || (here in markers["A"])))
		went_out = TRUE
		log_line("went out through the airlock")
	for(var/obj/item/reagent_containers/C in fridge.contents)
		if(C.reagents.get_reagent_amount(/datum/reagent/medicine/potass_iodide) >= 5)
			if(went_out)
				fail_reason = "went out through the airlock and round to the fridge"
				return BOT_GYM_FAIL
			log_line("[C] in the fridge, put there from inside the lab")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Asked at the counter: "Chemist, can I get some perfluorodecalin please?"
/datum/bot_scenario/chem_planned/picks/asked
	name = "chem picks: somebody at the counter asks the chemist for perfluorodecalin, and gets it"
	desc = "Medbay's fridge is full of everything but perfluorodecalin. Somebody asks the chemist for some out loud. It says it will, makes it, and says it's in the fridge."
	left_out = list(/datum/reagent/medicine/perfluorodecalin)
	wanted_any = list(/datum/reagent/medicine/perfluorodecalin)
	time_limit = 200 SECONDS
	var/mob/living/carbon/human/customer

/datum/bot_scenario/chem_planned/picks/asked/make_goal()
	return null //it's the asking that starts it

/datum/bot_scenario/chem_planned/picks/asked/post_spawn()
	..()
	customer = stand_in(get_step(first_marker("B"), EAST), "Casey Customer")
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/chem_planned/picks/asked/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(customer))
		return
	log_line("customer: \"Chemist, can I get some perfluorodecalin please?\"")
	customer.say("Chemist, can I get some perfluorodecalin please?")

/datum/bot_scenario/chem_planned/picks/asked/check()
	. = ..()
	if(. == BOT_GYM_PASS && !bot_said_starting("Perfluorodecalin for Casey"))
		return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The doctor's side of Medbay's fridge
// ---------------------------------------------------------------------------------------------

/// A doctor with an empty bag, a hurt patient, and Medbay's chemical fridge across the room.
/datum/bot_scenario/patient/fridge
	layout = list(
		"###########",
		"#B..C....Y#",
		"###########")
	time_limit = 90 SECONDS
	var/obj/machinery/smartfridge/chemistry/fridge
	var/list/in_the_fridge = list()

/datum/bot_scenario/patient/fridge/build_tile(turf/T, char)
	if(char == "Y")
		fridge = place(char, new /obj/machinery/smartfridge/chemistry(T))
		return
	return ..()

/datum/bot_scenario/patient/fridge/setup()
	for(var/pill_type in in_the_fridge)
		for(var/i in 1 to 3)
			new pill_type(fridge)
	fridge.update_icon()

/datum/bot_scenario/patient/fridge/poisoned
	name = "doctor out of kit takes a charcoal pill out of Medbay's fridge for a poisoned patient"
	desc = "Forty toxin damage, nothing in the doctor's bag, and Medbay's chemical fridge with the chemist's charcoal in it. The doctor goes to the fridge, takes a pill with its release button, and feeds it to them."
	in_the_fridge = list(/obj/item/reagent_containers/pill/charcoal)

/datum/bot_scenario/patient/fridge/poisoned/post_spawn()
	patient = stand_in(first_marker("C"), "Pat Patient")
	patient.adjustToxLoss(40)

/datum/bot_scenario/patient/fridge/poisoned/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return patient.reagents?.has_reagent(/datum/reagent/medicine/charcoal) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// ...and with none in it, the chemist is told Medbay's gone without.
/datum/bot_scenario/patient/fridge/poisoned_none
	name = "doctor out of kit finds no charcoal in Medbay's fridge, and Medbay's gone without it"
	desc = "The same patient and the same empty bag, but the fridge has no antitoxin pill in it. The doctor goes without, and the chemist's list of what Medbay wants made has charcoal on it."
	time_limit = 30 SECONDS

/datum/bot_scenario/patient/fridge/poisoned_none/post_spawn()
	patient = stand_in(first_marker("C"), "Pat Patient")
	patient.adjustToxLoss(40)

/datum/bot_scenario/patient/fridge/poisoned_none/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/demand = GLOB.vars["bot_chem_demand"]
	return (bot_transcript_said("Medbay's gone without") && length(demand) && demand[/datum/reagent/medicine/charcoal]) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/patient/fridge/bruised
	name = "doctor out of kit takes a bicaridine pill out of Medbay's fridge for a bruised patient"
	desc = "Thirty brute damage, nothing in the doctor's bag, bicaridine in the fridge."

/datum/bot_scenario/patient/fridge/bruised/setup()
	for(var/i in 1 to 3)
		var/obj/item/reagent_containers/pill/P = new(fridge)
		P.name = "bicaridine pill"
		P.reagents.add_reagent(/datum/reagent/medicine/bicaridine, 15)
	fridge.update_icon()

/datum/bot_scenario/patient/fridge/bruised/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return patient.reagents?.has_reagent(/datum/reagent/medicine/bicaridine) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Medbay's cryo cell had nothing to put in it, so a doctor said so: the chemist makes cryoxadone and leaves the beaker on a lab table.
/datum/bot_scenario/chem_planned/picks/cryo
	name = "chem picks: the cryo tubes have no beaker, so the chemist makes cryoxadone and leaves it on a lab table"
	desc = "Medbay's fridge is full, and a doctor has gone to load the cryo cell and found no beaker of cryoxadone about. The chemist makes one, from stable plasma, acetone and unstable mutagen worked out from what the dispenser pours, and leaves it on a table in the lab."
	layout = list(
		"#########",
		"#D.H.P.C#",
		"#.......#",
		"#.B.Y.bt#",
		"#......M#",
		"#########")
	left_out = list(/datum/reagent/medicine/cryoxadone)
	wanted_any = list(/datum/reagent/medicine/cryoxadone)
	time_limit = 400 SECONDS

/datum/bot_scenario/chem_planned/picks/cryo/setup()
	..()
	if(text2path("/datum/bot_planner"))
		call("/proc/bot_note_chem_demand")(/datum/reagent/medicine/cryoxadone, first_marker("B"))

/datum/bot_scenario/chem_planned/picks/cryo/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/turf/T in markers["t"])
		for(var/obj/item/reagent_containers/glass/beaker/B in T)
			if(B.reagents.get_reagent_amount(/datum/reagent/medicine/cryoxadone) >= 20)
				log_line("left [B] with [round(B.reagents.get_reagent_amount(/datum/reagent/medicine/cryoxadone), 0.1)]u of cryoxadone on the table")
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// A doctor sent to load the cryo tubes finds no beaker of cryoxadone about: the chemist hears of it.
/datum/bot_scenario/cryo_goes_without
	name = "cryo: a doctor sent to load an empty cell finds no beaker for it, and Medbay's gone without cryoxadone"
	desc = "An empty cryo cell and no beaker of cryoxadone anywhere. The doctor looks for one, finds none, and the chemist's list of what Medbay wants made has cryoxadone on it."
	job = "Medical Doctor"
	layout = list(
		"#########",
		"#B.....Y#",
		"#########")
	time_limit = 20 SECONDS

/datum/bot_scenario/cryo_goes_without/build_tile(turf/T, char)
	if(char == "Y")
		place(char, new /obj/machinery/atmospherics/components/unary/cryo_cell(T))
		return
	return ..()

/datum/bot_scenario/cryo_goes_without/make_goal()
	return new /datum/bot_goal/load_cryo_beaker()

/datum/bot_scenario/cryo_goes_without/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/demand = GLOB.vars["bot_chem_demand"]
	return (bot_transcript_said("gone without it") && length(demand) && demand[/datum/reagent/medicine/cryoxadone]) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Botany's ask, which isn't one of the hand-written brews: ammonia for the trays, worked out from the dispenser's hydrogen and nitrogen.
/datum/bot_scenario/chem_brew/order_planned
	name = "collab: Botany asks for ammonia, which no hand-written brew makes, and it's left on Hydroponics' counter"
	desc = "The same order as the mutagen one, for a reagent the chemist has no brew for: the planner makes it from what the dispenser pours, in a beaker left on Hydroponics' counter."
	label = "ammonia"
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#D.....M#",
		"#.......#",
		"#.B...t.#",
		"#########")

/datum/bot_scenario/chem_brew/order_planned/post_spawn()
	..()
	GLOB.bot_chem_orders += list(list("label" = "ammonia", "area" = /area/bot_gym, "by" = "Hydroponics", "near" = get_area(bot)))

/datum/bot_scenario/chem_brew/order_planned/make_goal()
	return new /datum/bot_goal/synthesize_medicine() //its own choice of brew: the order first (brew_for_order())

/datum/bot_scenario/chem_brew/order_planned/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/counter = get_turf(first_placed("t"))
	var/obj/item/reagent_containers/glass/beaker/B = locate() in counter
	if(B?.reagents.get_reagent_amount(/datum/reagent/ammonia) >= 5)
		log_line("left [B] with [round(B.reagents.get_reagent_amount(/datum/reagent/ammonia), 0.1)]u of ammonia")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Stock in bottles as well as pills: epinephrine, the crit drug, comes in a bottle.
/datum/bot_scenario/chem_planned/epinephrine_bottle
	name = "chem planned: epinephrine into a bottle from the ChemMaster"
	reagent = /datum/reagent/medicine/epinephrine
	form = "bottle"
	time_limit = 200 SECONDS

/// What a one-beaker plan couldn't make: each intermediate in a beaker of its own, poured together.
/datum/bot_scenario/chem_planned/lipolicide
	name = "chem planned: lipolicide, the intermediates made in beakers of their own and poured together"
	reagent = /datum/reagent/toxin/lipolicide
	time_limit = 200 SECONDS

/// Only the plain beakers (50u) a lab hands out: the plan is the size of the beaker it'll put in the dispenser, not of the biggest one about.
/datum/bot_scenario/chem_planned/plain_beaker
	name = "chem planned: charcoal in plain 50u beakers (the plan fits the beaker it has)"
	reagent = /datum/reagent/medicine/charcoal
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker, /obj/item/reagent_containers/glass/beaker, /obj/item/reagent_containers/glass/beaker, /obj/item/reagent_containers/syringe)
	time_limit = 250 SECONDS

/// What the machines pour as it is is a drink on the list too.
/datum/bot_scenario/duty/bar/order_a_beer
	name = "bar: a customer asks for a beer, and gets a glass of beer"
	desc = "'A beer, please' used to get whatever the bartender would have mixed next. Beer is on tap at the booze dispenser: a glass of it, on the bar."
	layout = list(
		"###########",
		"#O.b.s.t..#",
		"#B.....C..#",
		"###########")
	time_limit = 90 SECONDS
	var/mob/living/carbon/human/customer

/datum/bot_scenario/duty/bar/order_a_beer/post_spawn()
	..()
	customer = stand_in(first_marker("C"), "Casey Customer")
	if(text2path("/datum/bot_drink/planned"))
		call("/proc/bot_planned_drinks")(TRUE)
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/duty/bar/order_a_beer/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(customer))
		return
	log_line("customer: \"Can I get a beer please?\"")
	customer.say("Can I get a beer please?")

/datum/bot_scenario/duty/bar/order_a_beer/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_said_starting("Beer for Casey"))
		return BOT_GYM_PENDING
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in poured())
		if(G.reagents.get_reagent_amount(/datum/reagent/consumable/ethanol/beer) >= 20)
			return BOT_GYM_PASS
	fail_reason = "said the beer was on the bar, and it isn't"
	return BOT_GYM_FAIL

/// A drink the game has but these machines can't make: it says so, rather than pour something else.
/datum/bot_scenario/duty/bar/order_unmakeable
	name = "bar: a customer asks for an eggnog, which the machines can't make, and the bartender says sorry"
	desc = "Asked for something with no way to make it from the booze and soda dispensers, the bartender says it can't, and doesn't pour something else and say it's what was asked."
	layout = list(
		"###########",
		"#O.b.s.t..#",
		"#B.....C..#",
		"###########")
	time_limit = 40 SECONDS
	var/mob/living/carbon/human/customer

/datum/bot_scenario/duty/bar/order_unmakeable/post_spawn()
	..()
	customer = stand_in(first_marker("C"), "Casey Customer")
	if(text2path("/datum/bot_drink/planned"))
		call("/proc/bot_planned_drinks")(TRUE)
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/duty/bar/order_unmakeable/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(customer))
		return
	log_line("customer: \"Can I get an eggnog please?\"")
	customer.say("Can I get an eggnog please?")

/datum/bot_scenario/duty/bar/order_unmakeable/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_said_starting("Sorry, Casey"))
		return BOT_GYM_PASS
	if(bot_said_starting("Eggnog for Casey"))
		fail_reason = "poured something and said it was an eggnog"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// What the real station's Chemistry and bar have, and what the planner makes of it. Run with MAP=hippiestation (or metastation): the
/// arenas of the other scenarios sit in reserved space with a lab and a bar built to order.
/datum/bot_scenario/real_lab_and_bar
	name = "station lab and bar: what the station's own Chemistry and bar give, and what the planner makes of them (MAP=hippiestation)"
	desc = "No bot work. On the real map: the machines in Medbay's Chemistry and the bar, the reagents they pour, and how many reagents and drinks the planner has a way to make from exactly those."
	layout = list(
		"#####",
		"#B..#",
		"#####")
	station_wide = TRUE
	time_limit = 60 SECONDS
	var/done = FALSE

/datum/bot_scenario/real_lab_and_bar/make_goal()
	return null

/datum/bot_scenario/real_lab_and_bar/check()
	if(done)
		return BOT_GYM_PASS
	done = TRUE
	if(!text2path("/datum/bot_planner"))
		fail_reason = "no planner in this build"
		return BOT_GYM_FAIL
	var/list/machines = list()
	var/list/sources = list()
	for(var/obj/machinery/chem_dispenser/D in GLOB.machines)
		if(istype(D, /obj/machinery/chem_dispenser/drinks) || istype(D, /obj/machinery/chem_dispenser/mutagen) || !istype(get_area(D), /area/medical))
			continue
		sources |= D.dispensable_reagents
		machines["chem dispenser in [get_area(D)] pours [length(D.dispensable_reagents)]"] = TRUE
	for(var/type in list(/obj/machinery/chem_heater, /obj/machinery/chem/pressure, /obj/machinery/chem/centrifuge, /obj/machinery/chem_master, /obj/machinery/smartfridge/chemistry))
		var/n = 0
		for(var/obj/machinery/M in GLOB.machines)
			if(istype(M, type) && istype(get_area(M), /area/medical))
				n++
		machines["[type]: [n]"] = TRUE
	for(var/line in machines)
		log_line("medbay: [line]")
	var/list/lab = list()
	if(locate(/obj/machinery/chem_heater) in GLOB.machines)
		lab += list("heat", "cool")
	if(locate(/obj/machinery/chem/pressure) in GLOB.machines)
		lab += "press"
	if(locate(/obj/machinery/chem/centrifuge) in GLOB.machines)
		lab += "spin"
	if(length(sources))
		var/planner = call("/proc/bot_planner_for")(sources, lab)
		var/planned = 0
		var/medicines = 0
		for(var/reagent in call("/proc/bot_makeable_reagents")())
			if(reagent in sources)
				continue
			if(call(planner, "plan")(reagent, 100))
				planned++
				if(ispath(reagent, /datum/reagent/medicine))
					medicines++
		log_line("planned from the real lab ([english_list(lab, "no machines")]): [planned] reagents, [medicines] of them medicines")
	var/list/bar_machines = list()
	var/bar_reagents = 0
	for(var/obj/machinery/chem_dispenser/drinks/D in GLOB.machines)
		if(istype(get_area(D), /area/crew_quarters/bar))
			bar_machines += "[D.name] pours [length(D.dispensable_reagents)]"
			bar_reagents += length(D.dispensable_reagents)
	log_line("the bar: [length(bar_machines) ? english_list(bar_machines) : "no dispensers"]")
	log_line("drinks on the stock menu: [length(call("/proc/bot_planned_drinks")(TRUE))]")
	return BOT_GYM_PASS

/// A chemist put in the real Chemistry, given the plain goal (MAP=hippiestation, by name only): what the arenas' lab can't say is whether the
/// planner and the buttons work on the machines the map has, at the doors and the distances it has them.
/datum/bot_scenario/real_lab_brew
	name = "station lab and bar: a chemist in the station's own Chemistry makes something with the plain goal (MAP=hippiestation)"
	desc = "No arena: the bot is moved into the real Chemistry with an ID that opens it, and is given the goal the round gives it. It plans from the real dispenser and machines and ends with a pill or a patch of something Medbay wants."
	layout = list(
		"#####",
		"#B..#",
		"#####")
	job = "Chemist"
	station_wide = TRUE
	time_limit = 300 SECONDS
	max_goal_attempts = 1
	var/area/lab

/datum/bot_scenario/real_lab_brew/post_spawn()
	..()
	brain.job_is_chemist_for_gym = TRUE
	brain.set_playstyle(BOT_STYLE_NORMAL)
	give_job_id(list(ACCESS_CHEMISTRY, ACCESS_MEDICAL))
	var/obj/machinery/chem_dispenser/D
	for(var/obj/machinery/chem_dispenser/found in GLOB.machines)
		if(!istype(found, /obj/machinery/chem_dispenser/drinks) && !istype(found, /obj/machinery/chem_dispenser/mutagen) && istype(get_area(found), /area/medical))
			D = found
			break
	if(!D)
		return
	lab = get_area(D)
	for(var/turf/open/T in lab)
		if(!T.density && !is_blocked_turf(T, TRUE) && get_dist(T, D) <= 3 && !(locate(/obj/machinery) in T))
			bot.forceMove(T)
			break
	var/obj/item/storage/backpack/bag = bot.back
	if(bag)
		for(var/i in 1 to 2)
			new /obj/item/reagent_containers/glass/beaker/large(bag)
		// Three healing pills of its own, so its own kit isn't what it makes first (brew_for_self(), goals/chem_lab.dm): what Medbay's fridge is short of is
		for(var/i in 1 to 3)
			var/obj/item/reagent_containers/pill/P = new(bag)
			P.reagents.add_reagent(/datum/reagent/medicine/tricordrazine, 15)

/datum/bot_scenario/real_lab_brew/make_goal()
	return new /datum/bot_goal/synthesize_medicine()

/datum/bot_scenario/real_lab_brew/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!lab)
		log_line("skipped: no chem dispenser in a medical area on this map (run it with MAP=hippiestation)")
		return BOT_GYM_PASS
	for(var/obj/item/reagent_containers/C in bot.GetAllContents(/obj/item/reagent_containers))
		if(!istype(C, /obj/item/reagent_containers/pill) && !istype(C, /obj/item/reagent_containers/glass/bottle))
			continue
		var/datum/reagent/R = C.reagents?.get_master_reagent()
		if(R && R.type != /datum/reagent/medicine/tricordrazine && C.reagents.total_volume >= 5 && istype(R, /datum/reagent/medicine)) //not the three it came with
			log_line("made [C] with [round(C.reagents.total_volume, 0.1)]u of [R.name]")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// A bartender put in the real bar, given a drink to mix (MAP=hippiestation, by name only): the dispensers, glasses and tables the map has.
/datum/bot_scenario/real_bar_drink
	name = "station lab and bar: a bartender in the station's own bar mixes a long island iced tea with the plain goal (MAP=hippiestation)"
	desc = "No arena: the bot is moved into the real bar with an ID that opens it, and is told to mix a long island iced tea (four spirits and a cola, across the booze and soda dispensers). The glass is on a table in the bar when it's done."
	layout = list(
		"#####",
		"#B..#",
		"#####")
	job = "Bartender"
	station_wide = TRUE
	time_limit = 200 SECONDS
	max_goal_attempts = 1
	var/area/bar
	var/datum/bot_drink/drink

/datum/bot_scenario/real_bar_drink/post_spawn()
	..()
	give_job_id(list(ACCESS_BAR, ACCESS_KITCHEN))
	var/obj/machinery/chem_dispenser/drinks/D
	for(var/obj/machinery/chem_dispenser/drinks/found in GLOB.machines)
		if(istype(get_area(found), /area/crew_quarters/bar))
			D = found
			break
	if(!D || !text2path("/datum/bot_drink/planned"))
		return
	bar = get_area(D)
	for(var/datum/bot_drink/planned_drink as anything in call("/proc/bot_planned_drinks")(TRUE))
		if(planned_drink.name == "long island iced tea")
			drink = planned_drink
	for(var/turf/open/T in bar)
		if(!T.density && !is_blocked_turf(T, TRUE) && get_dist(T, D) <= 4 && !(locate(/obj/machinery) in T) && !(locate(/obj/structure/table) in T))
			bot.forceMove(T)
			break

/datum/bot_scenario/real_bar_drink/make_goal()
	if(!drink)
		return null
	return new /datum/bot_goal/mix_drink(drink)

/datum/bot_scenario/real_bar_drink/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bar)
		log_line("skipped: no bar dispenser on this map (run it with MAP=hippiestation)")
		return BOT_GYM_PASS
	if(!drink)
		fail_reason = "no planner in this build"
		return BOT_GYM_FAIL
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G in bar)
		if(isturf(G.loc) && (locate(/obj/structure/table) in G.loc) && G.reagents.get_reagent_amount(drink.vars["reagent"]) >= 15)
			log_line("a long island iced tea on [G.loc]: [round(G.reagents.get_reagent_amount(drink.vars["reagent"]), 0.1)]u")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A doctor's read of a patient: the medicine for what they've got, not only bandages
// ---------------------------------------------------------------------------------------------

/// A doctor and a patient with something wrong that isn't a cut: what the health analyzer shows. `carried` and `stocked` are list(reagent,
/// form) of what the doctor has in its bag and what's in Medbay's chemical fridge across the room; the patient ends with the reagent in them.
/datum/bot_scenario/patient/fridge/reads
	time_limit = 90 SECONDS
	var/list/carried = list()
	var/list/stocked = list()
	/// What's wrong with them, set in condition().
	var/wanted_reagent

/// A pill or a patch of a reagent, named as the chemist's are.
/datum/bot_scenario/patient/fridge/reads/proc/make_dose(reagent, form, atom/where)
	if(form == "syringe")
		var/obj/item/reagent_containers/syringe/S = new(where)
		S.reagents.add_reagent(reagent, 15)
		S.mode = SYRINGE_INJECT
		return S
	var/obj/item/reagent_containers/pill/P = (form == "patch") ? new /obj/item/reagent_containers/pill/patch(where) : new /obj/item/reagent_containers/pill(where)
	var/datum/reagent/R = GLOB.chemical_reagents_list[reagent]
	P.name = "[lowertext(R.name)] [form]"
	P.reagents.add_reagent(reagent, 15)
	return P

/datum/bot_scenario/patient/fridge/reads/setup()
	for(var/list/dose in stocked)
		make_dose(dose[1], dose[2], fridge)
	fridge.update_icon()

/datum/bot_scenario/patient/fridge/reads/post_spawn()
	patient = stand_in(first_marker("C"), "Pat Patient")
	for(var/list/dose in carried)
		make_dose(dose[1], dose[2], bot.back)
	condition()

/datum/bot_scenario/patient/fridge/reads/proc/condition()
	return

/datum/bot_scenario/patient/fridge/reads/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return patient.reagents?.has_reagent(wanted_reagent) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/patient/fridge/reads/suffocating
	name = "doctor reads: a suffocating patient gets the perfluorodecalin patch it has in its bag"
	desc = "Forty-five oxygen damage and nothing else wrong. The doctor reads it as somebody suffocating and sticks on the perfluorodecalin patch it carries, not a bandage."
	carried = list(list(/datum/reagent/medicine/perfluorodecalin, "patch"))
	wanted_reagent = /datum/reagent/medicine/perfluorodecalin

/datum/bot_scenario/patient/fridge/reads/suffocating/condition()
	patient.setOxyLoss(45)

/datum/bot_scenario/patient/fridge/reads/suffocating_fridge
	name = "doctor reads: a suffocating patient and nothing in the bag, so a perfluorodecalin patch out of Medbay's fridge"
	desc = "The same patient, the doctor with nothing to treat them with, and the chemist's perfluorodecalin patches in Medbay's fridge."
	stocked = list(list(/datum/reagent/medicine/perfluorodecalin, "patch"))
	wanted_reagent = /datum/reagent/medicine/perfluorodecalin

/datum/bot_scenario/patient/fridge/reads/suffocating_fridge/condition()
	patient.setOxyLoss(45)

/datum/bot_scenario/patient/fridge/reads/blood
	name = "doctor reads: a patient short of blood is fed a saline-glucose pill"
	desc = "Blood down to 250 and nothing else wrong. The doctor carries a saline-glucose pill and feeds it."
	carried = list(list(/datum/reagent/medicine/salglu_solution, "pill"))
	wanted_reagent = /datum/reagent/medicine/salglu_solution

/datum/bot_scenario/patient/fridge/reads/blood/condition()
	patient.blood_volume = 250

/datum/bot_scenario/patient/fridge/reads/brain
	name = "doctor reads: a patient with brain damage and nothing else gets mannitol out of the fridge"
	desc = "Forty brain damage, nothing wrong that a bandage fixes, the doctor with an empty bag and mannitol in Medbay's fridge."
	stocked = list(list(/datum/reagent/medicine/mannitol, "pill"))
	wanted_reagent = /datum/reagent/medicine/mannitol

/datum/bot_scenario/patient/fridge/reads/brain/condition()
	patient.adjustBrainLoss(40)

/// Bot Shift n1213a run8: Jordan Blake came out of the cloning pod with a bad head and cellular damage and no cuts or burns. Blake Ferreira
/// stuck two brute patches and a burn patch on them, said nothing was helping, and went after them round the station three more times.
/datum/bot_scenario/patient/fridge/reads/brain/fresh_clone
	name = "doctor reads: a fresh clone's bad head gets mannitol, not the brute patch in the doctor's bag"
	desc = "Sixty brain damage and sixty cellular, nothing a bandage fixes. The doctor has a brute patch in its bag and mannitol's in Medbay's fridge. It fetches the mannitol and never puts the patch on."

/datum/bot_scenario/patient/fridge/reads/brain/fresh_clone/condition()
	patient.adjustBrainLoss(60)
	patient.adjustCloneLoss(60)
	new /obj/item/reagent_containers/pill/patch/styptic(bot.back)

/datum/bot_scenario/patient/fridge/reads/brain/fresh_clone/check()
	if(patient.reagents?.has_reagent(/datum/reagent/medicine/styptic_powder))
		fail_reason = "put the brute patch on them"
		return BOT_GYM_FAIL
	return ..()

/// Bot Shift n1213a run4: the Head of Security was dying of toxin with no burns at all, and Sam Delacroix stuck three burn patches on him.
/datum/bot_scenario/patient/fridge/reads/poisoned_burn_patch
	name = "doctor reads: a poisoned patient with no burns gets charcoal, not the burn patch in the doctor's bag"
	desc = "Forty toxin damage and nothing else. The doctor has a burn patch in its bag and charcoal pills are in Medbay's fridge. It fetches the charcoal and never puts the patch on."
	stocked = list(list(/datum/reagent/medicine/charcoal, "pill"))
	wanted_reagent = /datum/reagent/medicine/charcoal

/datum/bot_scenario/patient/fridge/reads/poisoned_burn_patch/condition()
	patient.adjustToxLoss(40)
	new /obj/item/reagent_containers/pill/patch/silver_sulf(bot.back)

/datum/bot_scenario/patient/fridge/reads/poisoned_burn_patch/check()
	if(patient.reagents?.has_reagent(/datum/reagent/medicine/silver_sulfadiazine))
		fail_reason = "put the burn patch on them"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/patient/fridge/reads/eyes
	name = "doctor reads: a patient with damaged eyes is given the oculine the doctor carries"
	desc = "Eye damage and nothing else wrong; an oculine pill in the doctor's bag."
	carried = list(list(/datum/reagent/medicine/oculine, "pill"))
	wanted_reagent = /datum/reagent/medicine/oculine

/datum/bot_scenario/patient/fridge/reads/eyes/condition()
	patient.adjust_eye_damage(30)

/// In crit with nowhere to take them: no pen, but the chemist's epinephrine pill.
/datum/bot_scenario/patient/fridge/reads/crit
	name = "doctor reads: somebody in crit with nowhere to take them is given the epinephrine pill the doctor has"
	desc = "Down in crit on the floor, no sleeper, no pen. The doctor feeds them the epinephrine pill in its bag."
	carried = list(list(/datum/reagent/medicine/epinephrine, "pill"))
	wanted_reagent = /datum/reagent/medicine/epinephrine

/datum/bot_scenario/patient/fridge/reads/crit/condition()
	patient.adjustBruteLoss(60)
	patient.adjustOxyLoss(60)
	patient.updatehealth()
	patient.update_stat()

/datum/bot_scenario/patient/fridge/reads/crit/make_goal()
	return new /datum/bot_goal/stabilise()

/datum/bot_scenario/patient/fridge/reads/syringe
	name = "doctor reads: a suffocating patient is injected from the filled syringe the doctor carries"
	desc = "Forty-five oxygen damage; a syringe with perfluorodecalin in it, in injecting mode, in the doctor's bag. It injects them."
	carried = list(list(/datum/reagent/medicine/perfluorodecalin, "syringe"))
	wanted_reagent = /datum/reagent/medicine/perfluorodecalin

/datum/bot_scenario/patient/fridge/reads/syringe/condition()
	patient.setOxyLoss(45)

/// The doctor has an analyzer: it looks first.
/datum/bot_scenario/patient/fridge/reads/scanned
	name = "doctor reads: with a health analyzer in its bag it scans the suffocating patient before the patch"
	desc = "Forty-five oxygen damage, a perfluorodecalin patch and a health analyzer in the bag. It holds the analyzer up to them, then treats."
	carried = list(list(/datum/reagent/medicine/perfluorodecalin, "patch"))
	wanted_reagent = /datum/reagent/medicine/perfluorodecalin

/datum/bot_scenario/patient/fridge/reads/scanned/condition()
	patient.setOxyLoss(45)
	new /obj/item/healthanalyzer(bot.back)

/datum/bot_scenario/patient/fridge/reads/scanned/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.reagents?.has_reagent(wanted_reagent))
		if(!bot_transcript_said("scanning"))
			fail_reason = "treated them without a look at the scan"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Salbutamol: sal_acid, phenol and oil each made in a beaker of their own and poured on only as much as the recipe takes (what a branch
/// made over would set off corazone with the lithium).
/datum/bot_scenario/chem_planned/salbutamol
	name = "chem planned: salbutamol, five beakers and a measure of each poured on"
	reagent = /datum/reagent/medicine/salbutamol
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/syringe)
	time_limit = 300 SECONDS

/// The same order on a busy server: the plan for it was too much for one tick and is being worked out in the background (reaction_planner.dm
/// plan()), here held "being worked out" for twenty seconds. Alone, the order scenarios passed in seconds; with other servers running they
/// timed out, the request counted as one it can't make three times over and dropped, and the lab shut for five minutes.
/datum/bot_scenario/chem_planned/picks/asked/busy
	name = "chem picks: asked for perfluorodecalin while its plan is still being worked out (a busy server), the chemist waits for it and makes it"
	desc = "As the counter order, with the planner still working out perfluorodecalin for the first twenty seconds. The chemist doesn't drop the order or go off for five minutes: it looks again, and makes it once the plan's there."
	var/list/held

/datum/bot_scenario/chem_planned/picks/asked/busy/post_spawn()
	..()
	var/datum/bot_planner/P = brain.chem_planner()
	if(!P)
		log_line("no planner for this lab")
		return
	held = list()
	for(var/capacity in list(50, 100))
		var/key = "[/datum/reagent/medicine/perfluorodecalin]|[capacity]"
		P.plans -= key
		P.pending[key] = TRUE
		held += key
	addtimer(CALLBACK(src, PROC_REF(plan_done), P), 20 SECONDS)

/datum/bot_scenario/chem_planned/picks/asked/busy/proc/plan_done(datum/bot_planner/P)
	log_line("the planner's done working it out")
	for(var/key in held)
		P.pending -= key
