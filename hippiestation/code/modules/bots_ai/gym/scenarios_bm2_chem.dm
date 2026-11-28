// Bot gym scenarios for the bot content push 2026-11-28, area "chem" (goals/reaction_planner.dm).
//
// Two kinds here: coverage counts that need no bot (the planner against the game's own reactions, a beaker and the real rules), and sweeps
// that put a Chemist or a Bartender in an arena with the real machines and make N things picked from the game's own list.

/// Real reactions in a real beaker, the stages of a plan done in order the way the machines do them: what the game makes of it.
/proc/bot_dry_run_in_beaker(obj/item/reagent_containers/glass/beaker/B, list/stages)
	var/datum/reagents/R = B.reagents
	for(var/list/stage in stages)
		switch(stage[1])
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
	var/planner = call("/proc/bot_planner_for")(sources, list("heat", "cool", "press", "spin"))
	var/list/makeable = call("/proc/bot_makeable_reagents")()
	var/medicines = 0
	var/planned = 0
	var/planned_medicines = 0
	var/right = 0
	var/right_medicines = 0
	var/list/wrong = list()
	var/list/missing = list()
	var/list/by_machine = list()
	var/obj/item/reagent_containers/glass/beaker/large/B = new(first_marker("t"))
	for(var/reagent in makeable)
		var/medicine = ispath(reagent, /datum/reagent/medicine)
		if(medicine)
			medicines++
		if(reagent in sources)
			continue //poured, not made
		var/list/brew = call(planner, "plan")(reagent, 100)
		if(!brew)
			if(medicine)
				missing += "[bot_reagent_name_of(reagent)] ([call(planner, "why_not")(reagent)])"
			continue
		planned++
		if(medicine)
			planned_medicines++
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
	log_line("beaker agrees with the plan: [right] of [planned] ([right_medicines] of the [planned_medicines] medicines)")
	var/list/machine_text = list()
	for(var/machine in by_machine)
		machine_text += "[machine] [by_machine[machine]]"
	log_line("plans using: [jointext(machine_text, ", ")]")
	log_line("medicines with no plan: [jointext(missing, ", ")]")
	log_line("plan and beaker disagree: [jointext(wrong, "; ")]")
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
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/glass/beaker/large, /obj/item/reagent_containers/syringe)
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
	planned = call(brain, "planned_brew")(reagent, form)
	log_line("planned: [planned ? "[round(planned["yield"], 0.1)]u of [planned["label"]], [length(planned["stages"])] stages, machines [english_list(planned["machines"], "none")], order [planned["order"]]" : "no plan"]")
	if(!planned)
		return ..()
	var/datum/bot_goal/synthesize_medicine/fixed/G = new
	G.brew = planned
	return G

/// Which of what the bot is carrying is a pill, a patch or a bottle with this reagent in it, and how much it's got.
/datum/bot_scenario/chem_planned/proc/made()
	for(var/obj/item/reagent_containers/C in bot.GetAllContents(/obj/item/reagent_containers))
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
