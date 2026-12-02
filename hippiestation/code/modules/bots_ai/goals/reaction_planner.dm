// Chemistry and the bar: a reaction planner that reads /datum/chemical_reaction and mixes the way a player does.
// Bot content push 2026-11-28, area "chem" (branch bm2/chem). See the brief: ../bm2_brief.md
//
// What it replaces: a hand-written list of a dozen brews (GLOB.bot_brews, goals/chem_lab.dm) and six drinks (/datum/bot_drink, goals/bartender.dm)
// out of ~460 reactions and 123 drink recipes. The game's own recipes are the data here, so one planner covers them all:
//
//  - bot_reactions_making(): every reaction that makes a reagent, read from GLOB.chemical_reactions_list (required_reagents, required_catalysts,
//    required_temp, is_cold_recipe, pressure_required, centrifuge_recipe, results). Reactions a bot shouldn't set off (explosions, foam, smoke,
//    fire, mobs, slime cores) and the ones that need a container or a core are left out.
//  - /datum/bot_planner: plans back from what a dispenser actually gives, through intermediates (ammonia, oil, phenol, bicaridine...), the way a
//    chemist works it out from a wiki page: which recipe is cheapest from what the machine pours, what each costs in heater, pressure chamber and
//    centrifuge, how many cycles fit the beaker.
//  - /datum/bot_chem_sim: the game's own handle_reactions() rules on a list of amounts and a temperature, run before anything is poured, to
//    pick an order that works (and to see a stray reaction coming). The sweep scenarios (gym/scenarios_bm2_chem.dm) say how often it agrees with
//    the real game: the machines have the last word.
//  - a plan comes out as a brew (the same list GLOB.bot_brews holds, goals/chem_lab.dm): pour, heat or cool, press, spin, and the ChemMaster at
//    the end. Pours are in real units, a multiple of the dispenser's smallest button, and made with the machine's own buttons.
//
//  - what a recipe that won't go in one beaker gets: each intermediate in a beaker of its own, poured together at the end (up to five).
//  - what each job does with it: the Chemist makes what Medbay's fridge is short of (a want-per-medicine table against what's in it), what
//    a doctor went without (bot_note_chem_demand()), what somebody asked for ("chemist, can I get some charcoal?") and any reagent a
//    department's order names (bot_collabs.dm); a doctor out of kit takes what the chemist made out of the fridge; the Bartender mixes any
//    drink on the game's list its dispensers can pour, the one poured fewest times first, a regular's usual, and what a customer asks for
//    by name; customers ask for what they feel like (bot_drink_to_order()).
//
// Used by: the Chemist's stock and orders (goals/synthesize_medicine.dm, bot_collabs.dm), doctors (goals/treat_patient.dm) and the Bartender's
// whole drinks list (goals/bartender.dm). Measured by the sweeps in gym/scenarios_bm2_chem.dm (tools/bot_gym/chem_sweep.sh).

/// The smallest button on a dispenser's amount row: every pour is a multiple of it.
#define BOT_PLAN_STEP 5
/// Cycles of its own recipe a plan tries at most.
#define BOT_PLAN_MAX_CYCLES 48
/// A plan that makes less than this isn't worth the walk.
#define BOT_PLAN_MIN_YIELD 10
/// Orders of pouring it tries for a recipe that won't go in the order it's written.
#define BOT_PLAN_VARIANTS 24
/// Sizes of a recipe it runs the rules on, the biggest that fit the beaker.
#define BOT_PLAN_SIZES 8
/// A plan order from here up is the split kind: each intermediate in a beaker of its own.
#define BOT_PLAN_SPLIT 100
/// ...and from here every intermediate in a beaker of its own.
#define BOT_PLAN_SPLIT_ALL 200
/// ...and these two, with only the measure of each branch that the recipe takes poured on, not all of it (what a branch made over is left).
#define BOT_PLAN_SPLIT_PART 300
#define BOT_PLAN_SPLIT_ALL_PART 400
/// Beakers a plan may use: what a chemist has to hand.
#define BOT_PLAN_MAX_BEAKERS 5
/// Milliseconds one go at working out a plan may run before it lets go of the tick (a server tick is 50). A caller that can't wait gives the
/// plan up for now (it's finished in the background); one that can wait goes on in the next tick.
#define BOT_PLAN_SLICE_MS 15
/// plan()'s modes: the budget with the rest done in the background (a goal, which can't wait), slices over ticks (a proc that can sleep), and no limit
#define BOT_PLAN_BUDGET 0
#define BOT_PLAN_SLICED 1
#define BOT_PLAN_UNLIMITED 2

// ---------------------------------------------------------------------------------------------
// The game's reactions, indexed by what they make
// ---------------------------------------------------------------------------------------------

/// Reactions with a side effect in the room (a blast, foam, smoke, fire, a mob, a virus, a sheet of something) that a bot doesn't set off
/// on purpose. Names, not paths, so a build that lacks one still compiles.
GLOBAL_LIST_INIT(bot_reaction_banned_names, list(
	"/datum/chemical_reaction/reagent_explosion", "/datum/chemical_reaction/over_reactible", "/datum/chemical_reaction/slime",
	"/datum/chemical_reaction/randomized", "/datum/chemical_reaction/mix_virus", "/datum/chemical_reaction/emp_pulse",
	"/datum/chemical_reaction/beesplosion", "/datum/chemical_reaction/clf3", "/datum/chemical_reaction/cryostylane",
	"/datum/chemical_reaction/cryostylane_oxygen", "/datum/chemical_reaction/flash_powder", "/datum/chemical_reaction/flash_powder_flash",
	"/datum/chemical_reaction/liquid_dark_matter", "/datum/chemical_reaction/ldm_vortex", "/datum/chemical_reaction/phlogiston",
	"/datum/chemical_reaction/pyrosium", "/datum/chemical_reaction/pyrosium_oxygen", "/datum/chemical_reaction/smoke_powder",
	"/datum/chemical_reaction/smoke_powder_smoke", "/datum/chemical_reaction/sonic_powder", "/datum/chemical_reaction/sonic_powder_deafen",
	"/datum/chemical_reaction/sorium", "/datum/chemical_reaction/sorium_vortex", "/datum/chemical_reaction/foam", "/datum/chemical_reaction/metalfoam",
	"/datum/chemical_reaction/ironfoam", "/datum/chemical_reaction/smart_foam", "/datum/chemical_reaction/life", "/datum/chemical_reaction/life_friendly",
	"/datum/chemical_reaction/corgium", "/datum/chemical_reaction/candlefication", "/datum/chemical_reaction/meatification",
	"/datum/chemical_reaction/soapification", "/datum/chemical_reaction/plasmasolidification", "/datum/chemical_reaction/goldsolidification",
	"/datum/chemical_reaction/silversolidification", "/datum/chemical_reaction/metalsolidification", "/datum/chemical_reaction/glasssolidification",
	"/datum/chemical_reaction/uraniumsolidification", "/datum/chemical_reaction/bananasolidification", "/datum/chemical_reaction/plastic_polymers",
	"/datum/chemical_reaction/arclumin", "/datum/chemical_reaction/cryogenic_fluid", "/datum/chemical_reaction/proto_fireball",
	"/datum/chemical_reaction/randonium", "/datum/chemical_reaction/lumen_arc", "/datum/chemical_reaction/vitrium_glass",
	"/datum/chemical_reaction/voltagel_discharge", "/datum/chemical_reaction/pizzaification", "/datum/chemical_reaction/tofu",
	"/datum/chemical_reaction/chocolate_bar", "/datum/chemical_reaction/chocolate_bar2", "/datum/chemical_reaction/cheesewheel",
	"/datum/chemical_reaction/synthmeat", "/datum/chemical_reaction/imitationcarpmeat", "/datum/chemical_reaction/dough",
	"/datum/chemical_reaction/cakebatter", "/datum/chemical_reaction/ricebowl", "/datum/chemical_reaction/thermite",
))

GLOBAL_LIST_EMPTY(bot_reaction_banned)
/// Reagent type -> the reactions that make it that a bot may set off, cheapest first isn't known yet: in the order the game lists them.
GLOBAL_LIST_EMPTY(bot_reactions_making)
GLOBAL_VAR_INIT(bot_reactions_indexed, FALSE)
/// Planners, by what they've been told is on tap: bot_planner_for().
GLOBAL_LIST_EMPTY(bot_planners)

/// Whether a bot may set this reaction off, and (for what it makes) rely on it.
/proc/bot_reaction_usable(datum/chemical_reaction/C)
	if(!length(C.results) || !length(C.required_reagents))
		return FALSE
	if(C.required_container || C.required_other || C.radioactivity_required || C.bluespace_recipe)
		return FALSE //needs a slime core, a special vessel, a radioactive chamber or bluespace: nothing a chemist does at a dispenser
	if(C.required_temp > 900 || (C.is_cold_recipe && C.required_temp < 20))
		return FALSE //past what the heater can set (it stops at 1000 K and the margin is some of that)
	if(is_type_in_typecache(C, GLOB.bot_reaction_banned))
		return FALSE
	return TRUE

/// Indexes the game's reactions by what they make (GLOB.bot_reactions_making), once: the ones a bot may set off (bot_reaction_usable()).
/proc/bot_index_reactions()
	if(GLOB.bot_reactions_indexed)
		return
	GLOB.bot_reactions_indexed = TRUE
	if(!GLOB.chemical_reactions_list)
		build_chemical_reactions_list()
	if(!GLOB.reaction_temp_thresholds)
		build_reactions_involving() //hippie holder.dm: the temperatures reactions go off at
	var/list/banned = list()
	for(var/name in GLOB.bot_reaction_banned_names)
		var/path = text2path(name)
		if(path)
			banned += path
	GLOB.bot_reaction_banned = typecacheof(banned)
	var/list/making = list()
	for(var/first in GLOB.chemical_reactions_list)
		for(var/datum/chemical_reaction/C as anything in GLOB.chemical_reactions_list[first])
			if(!C || !bot_reaction_usable(C))
				continue
			for(var/result in C.results)
				var/list/L = making[result]
				if(!L)
					L = list()
					making[result] = L
				L += C
	GLOB.bot_reactions_making = making

/// The reactions that make this reagent (usable ones), or null.
/proc/bot_reactions_making(reagent_type)
	bot_index_reactions()
	return GLOB.bot_reactions_making[reagent_type]

/// Every reagent a usable reaction makes: what could be asked for.
/proc/bot_makeable_reagents()
	bot_index_reactions()
	return GLOB.bot_reactions_making.Copy()

// ---------------------------------------------------------------------------------------------
// The game's reaction rules on a list of amounts
// ---------------------------------------------------------------------------------------------

/datum/bot_chem_sim
	/// Reagent type -> units, in the order they went in (the order handle_reactions() looks at them).
	var/list/amounts = list()
	/// Temperature, in kelvin.
	var/temp = 300
	/// Pressure in the chamber, in kPa.
	var/pressure = 0
	/// Whether it has been through the centrifuge.
	var/centrifuged = FALSE
	/// The beaker's size: more than that poured in is lost, and the plan with it.
	var/capacity = 50
	/// The most it has held at once.
	var/peak = 0
	/// Whether more went in than the beaker holds.
	var/overflowed = FALSE
	/// The reactions the plan means to set off: those that did and weren't are strays.
	var/list/meant
	/// Reaction -> times it went off.
	var/list/fired = list()
	/// Reaction -> times a reaction that wasn't meant went off.
	var/list/stray = list()
	/// The other beakers of a plan with more than one: "2", "3"... -> sim.
	var/list/others

/// Units in the sim's beaker.
/datum/bot_chem_sim/proc/total()
	. = 0
	for(var/type in amounts)
		. += amounts[type]

/// A pour from the dispenser (its reagents go in at room temperature), or from another beaker at its temperature.
/datum/bot_chem_sim/proc/add(reagent, units, at_temp = 300)
	var/before = total()
	if(before + units > capacity + 0.001)
		overflowed = TRUE
		units = max(capacity - before, 0)
		if(units <= 0)
			return
	temp = before ? (temp * before + at_temp * units) / (before + units) : at_temp
	amounts[reagent] = (amounts[reagent] || 0) + units
	peak = max(peak, before + units)
	react()

/// Whether reaction C goes off now: its reagents and catalysts there in the amounts it needs, at the temperature, pressure and spin it wants.
/datum/bot_chem_sim/proc/matches(datum/chemical_reaction/C)
	if(C.required_container || C.required_other || C.radioactivity_required || C.bluespace_recipe)
		return FALSE
	for(var/b in C.required_reagents)
		var/need = C.required_reagents[b]
		var/have = amounts[b]
		if(isnull(have) || (need && round(have, 0.0001) < need))
			return FALSE
	for(var/b in C.required_catalysts)
		var/need = C.required_catalysts[b]
		var/have = amounts[b]
		if(isnull(have) || (need && round(have, 0.0001) < need))
			return FALSE
	if(C.required_temp && !(C.is_cold_recipe ? temp <= C.required_temp : temp >= C.required_temp))
		return FALSE
	if(C.centrifuge_recipe && !centrifuged)
		return FALSE
	return pressure >= C.pressure_required

/// Runs reaction C as many times as the reagents allow: what it takes comes out of the amounts, what it makes goes in (what won't fit is lost), and the strays are counted.
/datum/bot_chem_sim/proc/fire(datum/chemical_reaction/C)
	var/multiplier
	for(var/b in C.required_reagents)
		var/need = C.required_reagents[b]
		if(!need)
			continue
		var/times = round(round(amounts[b], 0.0001) / need)
		multiplier = isnull(multiplier) ? times : min(multiplier, times)
	multiplier = max(multiplier, 1)
	for(var/b in C.required_reagents)
		amounts[b] -= multiplier * C.required_reagents[b]
	for(var/b in amounts.Copy())
		if(amounts[b] < 0.1)
			amounts -= b
	// What doesn't fit in the beaker is lost, as add_reagent() has it
	var/room = capacity - total()
	for(var/p in C.results)
		var/units = min(C.results[p] * multiplier, room)
		if(units <= 0)
			continue
		room -= units
		amounts[p] = (amounts[p] || 0) + units
	fired[C] = (fired[C] || 0) + 1
	if(meant && !(C in meant))
		stray[C] = (stray[C] || 0) + 1

/// Reactions until nothing more goes off, as handle_reactions() does it: each reagent in turn, the first recipe under it that matches, and round again.
/datum/bot_chem_sim/proc/react()
	var/passes = 0
	var/went_off
	do
		went_off = FALSE
		if(++passes > 60)
			break
		for(var/reagent in amounts.Copy())
			if(isnull(amounts[reagent]))
				continue
			for(var/datum/chemical_reaction/C as anything in GLOB.chemical_reactions_list[reagent])
				if(!C || !matches(C))
					continue
				fire(C)
				went_off = TRUE
				break
	while(went_off)

/// The heater taking it to a temperature: each recipe on the way that's a temperature in between goes off as it's passed.
/datum/bot_chem_sim/proc/set_temp(target)
	var/list/between = list()
	for(var/t in GLOB.reaction_temp_thresholds)
		if(target > temp ? (t > temp && t <= target) : (t < temp && t >= target))
			between += t
	between = sortTim(between, target > temp ? GLOBAL_PROC_REF(cmp_numeric_asc) : GLOBAL_PROC_REF(cmp_numeric_dsc))
	for(var/t in between)
		temp = t
		react()
	temp = target
	react()

/// The pressure chamber set to this: reactions that wait for it run.
/datum/bot_chem_sim/proc/set_pressure(value)
	pressure = value
	react()

/// A turn in the centrifuge: the reactions that need one run.
/datum/bot_chem_sim/proc/spin()
	centrifuged = TRUE
	react()

/// Beaker n of a plan that uses more than one (beaker 1 is this one).
/datum/bot_chem_sim/proc/beaker(n)
	RETURN_TYPE(/datum/bot_chem_sim)
	if(n == 1)
		return src
	if(!others)
		others = list()
	var/datum/bot_chem_sim/S = others["[n]"]
	if(!S)
		S = new
		S.capacity = capacity
		S.meant = meant
		others["[n]"] = S
	return S

/// All of what's in this beaker into another, as a person pours one into the other.
/datum/bot_chem_sim/proc/pour_into(datum/bot_chem_sim/into, units)
	var/list/was = amounts.Copy()
	var/was_temp = temp
	var/have = total()
	// Some of it: the same share of everything in it, as a beaker tipped for a measure pours
	var/share = (isnull(units) || units >= have) ? 1 : units / max(have, 0.01)
	amounts = list()
	for(var/reagent in was)
		var/going = was[reagent] * share
		if(was[reagent] - going >= 0.1)
			amounts[reagent] = was[reagent] - going
		if(going > 0)
			into.add(reagent, going, was_temp)

/// Runs a stage list (goals/chem_lab.dm's format, with pours in units).
/datum/bot_chem_sim/proc/run_stages(list/stages)
	var/datum/bot_chem_sim/cur = src
	for(var/list/stage in stages)
		switch(stage[1])
			if("beaker")
				cur = beaker(stage[2])
			if("pour")
				beaker(stage[2]).pour_into(beaker(stage[3]), length(stage) > 3 ? stage[4] : null)
			if("add")
				for(var/reagent in stage[2])
					cur.add(reagent, stage[2][reagent])
			if("heat")
				cur.set_temp(stage[2] + (length(stage) > 2 && isnum(stage[3]) ? stage[3] : 0))
			if("cool")
				cur.set_temp(stage[2] - (length(stage) > 2 && isnum(stage[3]) ? stage[3] : 0))
			if("press")
				cur.set_pressure(stage[2])
			if("spin")
				cur.spin()
	// What went wrong in the other beakers went wrong
	for(var/n in others)
		var/datum/bot_chem_sim/S = others[n]
		overflowed ||= S.overflowed
		peak = max(peak, S.peak)
		for(var/datum/chemical_reaction/C in S.stray)
			stray[C] = (stray[C] || 0) + S.stray[C]

// ---------------------------------------------------------------------------------------------
// The plan: a recipe tree from what the machines give
// ---------------------------------------------------------------------------------------------

/// One reaction in a plan, and what feeds it.
/datum/bot_plan_node
	/// The game's reaction this node runs.
	var/datum/chemical_reaction/reaction
	/// The reagent it's there to make.
	var/makes
	/// Units of `makes` one cycle gives.
	var/yield = 1
	/// Required reagent or catalyst -> the node that makes it, or FALSE for one the dispenser pours.
	var/list/kids = list()
	/// Reagent units of dispenser it takes to make one unit of `makes` (a measure for choosing between recipes).
	var/cost = 0
	/// The machines it takes ("heat", "cool", "press", "spin").
	var/list/machines = list()

/// How long one go at working out a plan has been running, so that no plan holds a tick for long.
/datum/bot_plan_clock
	/// The planner whose go it's timing.
	var/datum/bot_planner/planner
	/// How the go may run: a budget (given up, finished later in the background), in slices over ticks, or unlimited.
	var/mode = BOT_PLAN_BUDGET
	/// When the current slice began (TICK_USAGE_REAL).
	var/slice_started
	/// Whether the go was cut short for time.
	var/gave_up = FALSE

/// The planner it's timing, and how it's allowed to run (BOT_PLAN_BUDGET, BOT_PLAN_SLICED or BOT_PLAN_UNLIMITED).
/datum/bot_plan_clock/New(datum/bot_planner/planner, mode)
	src.planner = planner
	src.mode = mode
	slice_started = TICK_USAGE_REAL

/// The time this go has run since it started or last waited, in ms.
/datum/bot_plan_clock/proc/ran()
	return TICK_DELTA_TO_MS(TICK_USAGE_REAL - slice_started)

/// TRUE if the search has to stop here: its slice is used up and it can't wait. One that can wait lets the tick go and carries on in the next.
/datum/bot_plan_clock/proc/out_of_time()
	if(mode == BOT_PLAN_UNLIMITED)
		return FALSE
	var/used = ran()
	if(used < BOT_PLAN_SLICE_MS)
		return FALSE
	planner.worst_slice_ms = max(planner.worst_slice_ms, used)
	if(mode == BOT_PLAN_BUDGET)
		gave_up = TRUE
		return TRUE
	stoplag()
	slice_started = TICK_USAGE_REAL
	return FALSE

/// What's on tap and which machines there are; plans from that.
/datum/bot_planner
	/// Reagent type -> TRUE for what the dispensers pour.
	var/list/sources
	/// "heat", "cool", "press", "spin" -> TRUE for the machines the lab has.
	var/list/machines
	/// Reagent type -> which machine it comes from (the booze dispenser, the soda dispenser), for a bar: a drink's pours are put in the order
	/// that has the fewest trips between them.
	var/list/groups
	/// The drinks this planner's bar makes (bot_planned_drinks()).
	var/list/menu
	/// Reagent -> the node that makes it (or FALSE for none), so each is worked out once.
	var/list/memo = list()
	/// Reagents being worked out now, which a recipe that needs what it makes mustn't loop on.
	var/list/busy = list()
	/// Plans made so far: "type|capacity" -> brew list (or FALSE for none).
	var/list/plans = list()
	/// "type|capacity" -> TRUE for a plan that was too much for one go and is being worked out in the background.
	var/list/pending = list()
	/// The reagents whose plan was given up on in their first go (and went to the background).
	var/list/costly = list()
	/// The longest any go at a plan has run without letting go of the tick, in ms.
	var/worst_slice_ms = 0

/// The reagents the dispensers pour (type -> TRUE, or the machine they come from for a bar) and the machines the lab has.
/datum/bot_planner/New(list/source_types, list/machine_names)
	. = ..()
	sources = list()
	groups = list()
	for(var/type in source_types)
		sources[type] = TRUE
		var/group = source_types[type]
		if(!isnull(group) && group != TRUE)
			groups[type] = group
	machines = list()
	for(var/name in machine_names)
		machines[name] = TRUE
	bot_index_reactions()

/// The planner for these dispensers and machines (kept: the same lab asks again and again). `source_types` may map each to a group.
/proc/bot_planner_for(list/source_types, list/machine_names)
	var/list/sorted = list()
	for(var/type in source_types)
		var/group = source_types[type]
		sorted += (!isnull(group) && group != TRUE) ? "[type]=[group]" : "[type]"
	sortTim(sorted, GLOBAL_PROC_REF(cmp_text_asc))
	var/list/machine_sorted = list()
	for(var/name in machine_names)
		machine_sorted += "[name]"
	sortTim(machine_sorted, GLOBAL_PROC_REF(cmp_text_asc))
	var/key = "[length(sorted)]-[md5(jointext(sorted, ","))]-[jointext(machine_sorted, ",")]"
	var/datum/bot_planner/P = GLOB.bot_planners[key]
	if(!P)
		P = new(source_types, machine_names)
		GLOB.bot_planners[key] = P
	return P

/// Whether this lab's machines can do what the reaction wants.
/datum/bot_planner/proc/machines_for(datum/chemical_reaction/C)
	var/list/needs = list()
	if(C.required_temp)
		needs += C.is_cold_recipe ? "cool" : "heat"
	if(C.pressure_required)
		needs += "press"
	if(C.centrifuge_recipe)
		needs += "spin"
	for(var/need in needs)
		if(!machines[need])
			return null
	return needs

/// How a reagent is had, cheapest first: TRUE for what's poured, a node for what's made, null for neither.
/datum/bot_planner/proc/node_for(reagent)
	if(sources[reagent])
		return TRUE
	if(reagent in memo)
		return memo[reagent] || null
	if(busy[reagent])
		return null //a recipe that needs what it makes
	busy[reagent] = TRUE
	var/datum/bot_plan_node/best
	for(var/datum/chemical_reaction/C as anything in bot_reactions_making(reagent))
		var/datum/bot_plan_node/N = build_node(C, reagent)
		if(N && (!best || N.cost < best.cost))
			best = N
	busy -= reagent
	memo[reagent] = best || FALSE
	return best

/// The plan node for making `reagent` by reaction C: what each of C's reagents needs (a dispenser pour or a node of its own), the machines it takes and what it costs. Null if something it needs can't be had.
/datum/bot_planner/proc/build_node(datum/chemical_reaction/C, reagent)
	var/list/needs = machines_for(C)
	if(isnull(needs))
		return null
	var/datum/bot_plan_node/N = new
	N.reaction = C
	N.makes = reagent
	N.yield = C.results[reagent]
	N.machines = needs
	var/total = 0
	for(var/r in C.required_reagents)
		var/found = node_for(r)
		if(!found)
			return null
		var/datum/bot_plan_node/kid = found == TRUE ? null : found
		N.kids[r] = kid || FALSE
		total += C.required_reagents[r] * (kid ? kid.cost : 1)
	for(var/c in C.required_catalysts)
		var/found = node_for(c)
		if(!found)
			return null
		var/datum/bot_plan_node/kid = found == TRUE ? null : found
		N.kids[c] = kid || FALSE
		total += C.required_catalysts[c] * (kid ? kid.cost : 1) * 0.3 //not used up
	total += length(needs) * 4 //every machine is a walk and a wait
	N.cost = total / max(N.yield, 0.1)
	return N

/// A node's pours and machine stages for this many cycles of it, children first, appended to `out` as list("add", reagent, units) /
/// list("heat"/"cool", K) / list("press", P) / list("spin"). `added` holds the catalysts already in. `variant` picks the order its
/// ingredients go in: 0 as the recipe is written, the others its other orders (the order is what keeps the wrong things apart).
/datum/bot_planner/proc/emit(datum/bot_plan_node/N, cycles, list/out, list/added, variant = 0)
	var/datum/chemical_reaction/C = N.reaction
	var/list/required = C.required_reagents
	var/list/order = bot_permute(required, variant)
	for(var/c in C.required_catalysts)
		var/datum/bot_plan_node/kid = N.kids[c]
		if(kid && !added[c])
			emit(kid, max(CEILING(C.required_catalysts[c] / kid.yield, 1), 1), out, added, variant)
			added[c] = TRUE
	for(var/r in order)
		var/datum/bot_plan_node/kid = N.kids[r]
		if(kid)
			emit(kid, max(CEILING(required[r] * cycles / kid.yield, 1), 1), out, added, variant)
	for(var/c in C.required_catalysts)
		if(!N.kids[c] && !added[c])
			out += list(list("add", c, C.required_catalysts[c]))
			added[c] = TRUE
	for(var/r in order)
		if(!N.kids[r])
			out += list(list("add", r, required[r] * cycles))
	if(C.required_temp)
		out += list(list(C.is_cold_recipe ? "cool" : "heat", C.required_temp))
	if(C.pressure_required)
		out += list(list("press", C.pressure_required))
	if(C.centrifuge_recipe)
		out += list(list("spin"))

/// The plan with each intermediate made in a beaker of its own, as a chemist does when everything in one pot reacts with everything else:
/// the node's own pours in its beaker, each branch in another (each of those, with `full`, split the same way: a beaker for every
/// intermediate), poured in last, the final heating or pressure after. `state` counts the beakers; returns this node's beaker.
/datum/bot_planner/proc/emit_split(datum/bot_plan_node/N, cycles, list/out, variant = 0, full = FALSE, list/state, partial = FALSE)
	if(!state)
		state = list("beakers" = 0, "added" = list(), "partial" = partial)
	var/datum/chemical_reaction/C = N.reaction
	var/list/required = C.required_reagents
	var/list/order = bot_permute(required, variant)
	var/me = ++state["beakers"]
	var/list/kid_beakers = list()
	out += list(list("beaker", me))
	for(var/c in C.required_catalysts)
		var/datum/bot_plan_node/kid = N.kids[c]
		if(kid)
			var/beaker = split_branch(kid, max(CEILING(C.required_catalysts[c] / kid.yield, 1), 1), out, variant, full, state)
			kid_beakers["[beaker]"] = C.required_catalysts[c]
	for(var/r in order)
		var/datum/bot_plan_node/kid = N.kids[r]
		if(kid)
			var/beaker = split_branch(kid, max(CEILING(required[r] * cycles / kid.yield, 1), 1), out, variant, full, state)
			kid_beakers["[beaker]"] = required[r] * cycles
	out += list(list("beaker", me))
	for(var/c in C.required_catalysts)
		if(!N.kids[c])
			out += list(list("add", c, C.required_catalysts[c]))
	for(var/r in order)
		if(!N.kids[r])
			out += list(list("add", r, required[r] * cycles))
	for(var/n in kid_beakers)
		// Only what the recipe takes of it, to the nearest measure: the rest of a branch that made more than was wanted stays where it is
		if(state["partial"])
			out += list(list("pour", text2num(n), me, max(CEILING(kid_beakers[n], BOT_PLAN_STEP), BOT_PLAN_STEP)))
		else
			out += list(list("pour", text2num(n), me))
	if(C.required_temp)
		out += list(list(C.is_cold_recipe ? "cool" : "heat", C.required_temp))
	if(C.pressure_required)
		out += list(list("press", C.pressure_required))
	if(C.centrifuge_recipe)
		out += list(list("spin"))
	return me

/// One intermediate made in a beaker of its own, for the pour at the end: its stages go out under a new beaker number.
/datum/bot_planner/proc/split_branch(datum/bot_plan_node/kid, cycles, list/out, variant, full, list/state)
	if(full)
		return emit_split(kid, cycles, out, variant, TRUE, state)
	var/branch = ++state["beakers"]
	out += list(list("beaker", branch))
	emit(kid, cycles, out, state["added"], 0)
	return branch

/// The keys of a list in another order, the n-th of its permutations (0: as it is). Up to 4 keys are all tried, longer ones rotated and flipped.
/proc/bot_permute(list/L, variant)
	var/list/keys = list()
	for(var/k in L)
		keys += k
	var/n = length(keys)
	if(n < 2 || !variant)
		return keys
	. = list()
	if(n <= 4)
		var/fact = 1
		for(var/i in 2 to n)
			fact *= i
		var/index = variant % fact
		for(var/slots in n to 1 step -1)
			var/f = 1
			for(var/i in 2 to slots - 1)
				f *= i
			var/chosen = (slots > 1) ? (round(index / f) % slots) + 1 : 1
			index = (slots > 1) ? index % f : 0
			. += keys[chosen]
			keys.Cut(chosen, chosen + 1)
		return
	var/shift = variant % n
	for(var/i in 1 to n)
		var/at = ((i - 1 + shift) % n) + 1
		. += keys[(variant >= n) ? n + 1 - at : at]

/// Pours merged into stages, each a whole number of the dispenser's smallest buttons; heater stages with a few degrees past what the recipe needs.
/datum/bot_planner/proc/compile(list/out)
	var/list/stages = list()
	var/list/pour
	for(var/list/step in out)
		if(step[1] == "add")
			if(!pour)
				pour = list()
				stages += list(list("add", pour, "units"))
			pour[step[2]] = (pour[step[2]] || 0) + CEILING(step[3], BOT_PLAN_STEP)
			if(length(groups))
				// What comes from the same machine goes in together, the order kept within it
				var/list/by_group = list()
				for(var/reagent in pour)
					var/key = "[groups[reagent] || 0]"
					if(!by_group[key])
						by_group[key] = list()
					by_group[key][reagent] = pour[reagent]
				var/list/regrouped = list()
				for(var/key in sortTim(by_group.Copy(), GLOBAL_PROC_REF(cmp_text_asc), TRUE))
					for(var/reagent in by_group[key])
						regrouped[reagent] = by_group[key][reagent]
				pour.Cut()
				for(var/reagent in regrouped)
					pour[reagent] = regrouped[reagent]
			continue
		pour = null
		switch(step[1])
			if("beaker")
				stages += list(list("beaker", step[2]))
			if("pour")
				stages += length(step) > 3 ? list(list("pour", step[2], step[3], step[4])) : list(list("pour", step[2], step[3]))
			if("heat")
				stages += list(list("heat", step[2] + 2, 6))
			if("cool")
				stages += list(list("cool", step[2] - 2, 6))
			if("press")
				stages += list(list("press", step[2], "atleast"))
			if("spin")
				stages += list(list("spin"))
	return stages

/// The brew that makes this reagent from what's on tap, in a beaker of this size: null if there's no way, or none that comes out. The plan
/// is the cheapest recipe tree, cycled as many times as the beaker takes, in the pouring order the rules above say works.
/datum/bot_planner/proc/plan(reagent, capacity = 50, mode = BOT_PLAN_BUDGET)
	var/key = "[reagent]|[capacity]"
	if(key in plans)
		return plans[key] || null
	if(pending[key] && mode == BOT_PLAN_BUDGET)
		return null //being worked out between ticks: not ready yet
	var/list/found
	var/datum/bot_plan_clock/clock = new(src, mode)
	var/datum/bot_plan_node/root = node_for(reagent)
	if(root && root != TRUE)
		found = plan_node(root, reagent, capacity, clock)
	if(clock.gave_up)
		// Too much for one go (a freeze on a live server): left for now, and finished a slice at a time in the background. Whoever asks
		// meanwhile is told there's no plan yet, as for one that can't be made.
		if(!(reagent in costly))
			costly += reagent
			log_game("Bot chem planner: the plan for [bot_reagent_name_of(reagent)] is too costly for one tick ([round(clock.ran(), 1)] ms so far); worked out in the background")
		pending[key] = TRUE
		INVOKE_ASYNC(src, PROC_REF(plan_in_background), reagent, capacity, key)
		return null
	if(mode != BOT_PLAN_UNLIMITED)
		worst_slice_ms = max(worst_slice_ms, clock.ran())
	plans[key] = found || FALSE
	return found

/// Whether a plan for this reagent is being worked out in the background just now (any beaker size).
/datum/bot_planner/proc/working_on(reagent)
	var/prefix = "[reagent]|"
	for(var/key in pending)
		if(findtext(key, prefix) == 1)
			return TRUE
	return FALSE

/// The plan that one go couldn't do, worked out over the next ticks.
/datum/bot_planner/proc/plan_in_background(reagent, capacity, key)
	set waitfor = FALSE
	stoplag() //not in the tick that gave it up
	plan(reagent, capacity, BOT_PLAN_SLICED)
	pending -= key

/// The best plan for a reagent from this tree: which sizes (cycles) and orders of pouring come out without a stray reaction or a spill, tried against the sim
/// in turn. Null if the clock runs out first or nothing does.
/datum/bot_planner/proc/plan_node(datum/bot_plan_node/root, reagent, capacity, datum/bot_plan_clock/clock)
	var/list/best
	var/best_score = 0
	var/list/meant = list()
	collect_reactions(root, meant)
	// Which orders keep the strays out: the order it's written in nearly always does, and then no other is tried (each try is a run of the
	// rules over everything poured: a plan was 450 ms on average and 3.5 s at worst when every order was tried at every size)
	var/list/orders = list()
	if(clock.out_of_time())
		return null
	var/datum/bot_chem_sim/first = try_order(root, reagent, capacity, 1, 0, meant)
	if(first && (first.amounts[reagent] || 0) > 0)
		orders += 0
	else
		for(var/variant in 1 to BOT_PLAN_VARIANTS - 1)
			if(clock.out_of_time())
				return null
			var/datum/bot_chem_sim/S = try_order(root, reagent, capacity, 1, variant, meant)
			if(S && (S.amounts[reagent] || 0) > 0)
				orders += variant
				if(length(orders) >= 3)
					break
	if(!length(orders))
		// Nothing keeps the strays out in one beaker: the intermediates each in a beaker of their own, then poured together
		for(var/base in list(BOT_PLAN_SPLIT, BOT_PLAN_SPLIT_ALL, BOT_PLAN_SPLIT_PART, BOT_PLAN_SPLIT_ALL_PART)) //just the root's branches apart, then every intermediate in a beaker
			for(var/variant in base to base + 3)
				// A branch that makes more than the recipe takes (a measure of it is poured then) needs the bigger sizes to show
				for(var/cycles in list(1, 5, 15))
					if(clock.out_of_time())
						return null
					var/datum/bot_chem_sim/S = try_order(root, reagent, capacity, cycles, variant, meant)
					if(S && (S.amounts[reagent] || 0) > 0)
						orders += variant
						break
				if(length(orders) >= 2)
					break
			// not stopping at the first kind that works at all: it may only work at a size too small to be worth making
	if(!length(orders))
		return null
	// The sizes worth running the rules on: the biggest few that pour about what a beaker takes, by the pours alone (no run for the rest)
	var/list/tries = list()
	for(var/variant in orders)
		var/list/under = list()
		var/list/over = list()
		var/list/by_beaker = list() //for a plan with several beakers: what's poured into any one fits, though the lot is more
		var/split = variant >= BOT_PLAN_SPLIT
		for(var/cycles in 1 to BOT_PLAN_MAX_CYCLES)
			if(clock.out_of_time())
				return null
			var/poured = 0
			var/list/per_beaker = list("1" = 0)
			var/in_beaker = "1"
			for(var/list/stage in compile_for(root, cycles, variant))
				if(stage[1] == "beaker")
					in_beaker = "[stage[2]]"
					per_beaker[in_beaker] = per_beaker[in_beaker] || 0
				else if(stage[1] == "add")
					for(var/r in stage[2])
						poured += stage[2][r]
						per_beaker[in_beaker] += stage[2][r]
			if(split)
				var/biggest = 0
				for(var/n in per_beaker)
					biggest = max(biggest, per_beaker[n])
				if(biggest <= capacity)
					by_beaker += list(list(cycles, variant))
			if(poured > capacity * (split ? 6 : 1.6))
				break
			if(poured <= capacity)
				under += list(list(cycles, variant))
			else if(poured <= capacity * 1.6)
				over += list(list(cycles, variant)) //a recipe that shrinks as it goes takes more poured than the beaker holds
		for(var/i in max(length(under) - BOT_PLAN_SIZES + 1, 1) to length(under))
			tries += list(under[i])
		for(var/i in 1 to min(length(over), 3))
			tries += list(over[i])
		// Every size to a couple of dozen cycles: what over-makes shows at the sizes where the measure poured is what the next step takes,
		// not necessarily the biggest
		for(var/i in 1 to min(length(by_beaker), 24))
			if(!(by_beaker[i] in tries))
				tries += list(by_beaker[i])
	for(var/list/attempt in tries)
		if(clock.out_of_time())
			return null
		var/cycles = attempt[1]
		var/variant = attempt[2]
		var/datum/bot_chem_sim/S = try_order(root, reagent, capacity, cycles, variant, meant)
		if(!S)
			continue
		var/made = S.amounts[reagent] || 0
		// What's poured and never reacted is in the way, as bad as what's not made: a drink with a splash of something else in it
		// isn't quite the drink.
		var/raw = 0
		for(var/left in S.amounts)
			if(sources[left] && left != reagent)
				raw += S.amounts[left]
		var/score = made - raw
		if(made < BOT_PLAN_MIN_YIELD || score <= best_score)
			continue
		best_score = score
		var/list/stages = compile_for(root, cycles, variant)
		var/list/leaves = list()
		for(var/list/stage in stages)
			if(stage[1] == "add")
				for(var/r in stage[2])
					leaves[r] = (leaves[r] || 0) + stage[2][r]
		best = list("reagent" = reagent, "stages" = stages, "yield" = made, "raw_left" = raw, "peak" = S.peak, "leaves" = leaves, "capacity" = capacity,
			"machines" = machines_in(stages), "planned" = TRUE, "steps" = length(stages), "order" = variant, "split" = variant >= BOT_PLAN_SPLIT, "beakers" = beakers_in(stages))
	return best

/// The stage list for this many cycles in this order (or the split kind, an intermediate to a beaker).
/datum/bot_planner/proc/compile_for(datum/bot_plan_node/root, cycles, variant)
	var/list/out = list()
	if(variant >= BOT_PLAN_SPLIT)
		var/base = variant >= BOT_PLAN_SPLIT_ALL_PART ? BOT_PLAN_SPLIT_ALL_PART : (variant >= BOT_PLAN_SPLIT_PART ? BOT_PLAN_SPLIT_PART : (variant >= BOT_PLAN_SPLIT_ALL ? BOT_PLAN_SPLIT_ALL : BOT_PLAN_SPLIT))
		var/full = base == BOT_PLAN_SPLIT_ALL || base == BOT_PLAN_SPLIT_ALL_PART
		emit_split(root, cycles, out, variant - base, full, null, base >= BOT_PLAN_SPLIT_PART)
	else
		emit(root, cycles, out, list(), variant)
	return compile(out)

/// The sim of this many cycles in this order, if it came out with no stray reaction and nothing spilled; otherwise null.
/datum/bot_planner/proc/try_order(datum/bot_plan_node/root, reagent, capacity, cycles, variant, list/meant)
	var/datum/bot_chem_sim/S = new
	S.capacity = capacity
	S.meant = meant
	var/list/stages = compile_for(root, cycles, variant)
	var/beakers = 1
	for(var/list/stage in stages)
		if(stage[1] == "beaker")
			beakers = max(beakers, stage[2])
	if(beakers > BOT_PLAN_MAX_BEAKERS)
		return null
	S.run_stages(stages)
	if(S.overflowed || length(S.stray))
		return null
	return S

/// Every reaction in a tree, into `into`.
/datum/bot_planner/proc/collect_reactions(datum/bot_plan_node/N, list/into)
	into[N.reaction] = TRUE
	for(var/r in N.kids)
		var/datum/bot_plan_node/kid = N.kids[r]
		if(kid)
			collect_reactions(kid, into)

/// How many beakers a stage list uses.
/datum/bot_planner/proc/beakers_in(list/stages)
	. = 1
	for(var/list/stage in stages)
		if(stage[1] == "beaker")
			. = max(., stage[2])

/// The machines a stage list uses ("heat", "cool", "press", "spin").
/datum/bot_planner/proc/machines_in(list/stages)
	. = list()
	for(var/list/stage in stages)
		if(stage[1] != "add" && stage[1] != "beaker" && stage[1] != "pour")
			. |= stage[1]

// ---------------------------------------------------------------------------------------------
// What a plan makes, as the game has it
// ---------------------------------------------------------------------------------------------

/// The reagent's own name, for what gets said and written on pills.
/proc/bot_reagent_name(reagent_type)
	var/datum/reagent/R = GLOB.chemical_reagents_list[reagent_type]
	return R ? R.name : "[reagent_type]"

/// Why there's no plan for this reagent, in a few words: for the sweep's report and the chemist's log.
/datum/bot_planner/proc/why_not(reagent)
	if(sources[reagent])
		return "poured"
	var/list/making = bot_reactions_making(reagent)
	if(!length(making))
		return "no recipe a bot may use"
	var/list/reasons = list()
	for(var/datum/chemical_reaction/C as anything in making)
		var/list/needs = machines_for(C)
		if(isnull(needs))
			reasons += "needs a machine this lab hasn't"
			continue
		var/missing
		for(var/r in C.required_reagents + C.required_catalysts)
			if(!node_for(r))
				missing = bot_reagent_name(r)
				break
		reasons += missing ? "can't get [missing]" : "plan failed: [explain_failure(reagent)]"
	return jointext(reasons, " / ")

/// What goes wrong with the cheapest tree for a reagent, at a few sizes: for the sweep's report.
/datum/bot_planner/proc/explain_failure(reagent, capacity = 100)
	var/datum/bot_plan_node/root = node_for(reagent)
	if(!root || root == TRUE)
		return "no tree"
	var/list/meant = list()
	collect_reactions(root, meant)
	var/list/notes = list()
	for(var/cycles in list(1, 2, 5, 10))
		var/list/out = list()
		emit(root, cycles, out, list(), 0)
		var/list/stages = compile(out)
		var/datum/bot_chem_sim/S = new
		S.capacity = capacity
		S.meant = meant
		S.run_stages(stages)
		var/list/strays = list()
		for(var/datum/chemical_reaction/C in S.stray)
			var/list/made = list()
			for(var/r in C.results)
				made += bot_reagent_name(r)
			strays += "[length(made) ? jointext(made, "+") : "nothing"] (from [C.type])"
		notes += "x[cycles]: [S.overflowed ? "overflow, " : ""][length(strays) ? "stray [jointext(strays, ", ")], " : ""]made [round(S.amounts[reagent] || 0, 0.1)]u of [round(S.total(), 0.1)]"
	// ...and with every intermediate in a beaker of its own
	for(var/base in list(BOT_PLAN_SPLIT_PART, BOT_PLAN_SPLIT_ALL_PART))
		var/list/stages = compile_for(root, 15, base)
		var/datum/bot_chem_sim/S = new
		S.capacity = capacity
		S.meant = meant
		S.run_stages(stages)
		var/list/strays = list()
		for(var/datum/chemical_reaction/C in S.stray)
			var/list/made = list()
			for(var/r in C.results)
				made += bot_reagent_name(r)
			strays += "[length(made) ? jointext(made, "+") : "nothing"]"
		for(var/n in S.others)
			var/datum/bot_chem_sim/other = S.others[n]
			for(var/datum/chemical_reaction/C in other.stray)
				strays += "[bot_reagent_name(C.results[1])] in beaker [n]"
		notes += "x15 [base >= BOT_PLAN_SPLIT_ALL_PART ? "all split, measures" : "branches split, measures"]: [S.overflowed ? "overflow, " : ""][length(strays) ? "stray [jointext(strays, ", ")], " : ""]made [round(S.amounts[reagent] || 0, 0.1)]u"
	var/list/tried = list()
	for(var/cycles in list(1, 3, 5, 10, 15, 20))
		for(var/base in list(BOT_PLAN_SPLIT_PART, BOT_PLAN_SPLIT_ALL_PART))
			var/datum/bot_chem_sim/S = try_order(root, reagent, capacity, cycles, base, meant)
			tried += "[cycles]/[base]: [S ? "made [round(S.amounts[reagent] || 0)]u" : "no"]"
	notes += "tried [jointext(tried, " ")]"
	return jointext(notes, "; ")

// ---------------------------------------------------------------------------------------------
// Hands on the machines
// ---------------------------------------------------------------------------------------------

/// The window a bot's clicks come from: a machine's ui_act() won't run without an open tgui window that's interactive, and a bot has no client.
/datum/tgui/bot_hands/New()
	status = UI_INTERACTIVE

GLOBAL_DATUM(bot_hands_window, /datum/tgui/bot_hands)

/// One click on a machine's window, as the window sends it: the machine's own ui_act() with this bot as its user (usr is who a machine's
/// code reads: replace_beaker(usr) hands the beaker back to whoever clicked eject). Returns what ui_act() does.
/datum/bot_brain/proc/press(obj/machinery/M, action, list/params)
	if(QDELETED(M) || QDELETED(owner))
		return FALSE
	if(!GLOB.bot_hands_window)
		GLOB.bot_hands_window = new
	usr = owner
	telemetry_ui_action(M, "[action][length(params) ? " [params[params[1]]]" : ""]")
	// What a window sends is text, and the machines read it with text2num()
	var/list/sent = list()
	for(var/key in params)
		sent[key] = isnum(params[key]) ? "[params[key]]" : params[key]
	return M.ui_act(action, sent, GLOB.bot_hands_window)

/// The buttons that pour this many units: segments of list(button, presses), as few clicks as there are, a button already set counting for
/// nothing. A person pours 40 as two presses of 20, or a 30 and a 10, not eight 5s.
/proc/bot_button_presses(units, current, list/options)
	var/list/sizes = list()
	for(var/size in options)
		if(isnum(size) && size > 0 && size <= units)
			sizes += size
	if(!length(sizes))
		return list(list(max(current, 5), max(round(units / max(current, 5)), 1)))
	sortTim(sizes, GLOBAL_PROC_REF(cmp_numeric_dsc))
	var/list/best
	var/best_clicks = INFINITY
	for(var/size in sizes)
		if(units % size)
			continue
		var/clicks = units / size + (size == current ? 0 : 1)
		if(clicks < best_clicks)
			best_clicks = clicks
			best = list(list(size, units / size))
	// The largest buttons first, and what's left over with the next one down
	var/list/greedy = list()
	var/left = units
	var/greedy_clicks = 0
	var/set_to = current
	for(var/size in sizes)
		if(left < size)
			continue
		var/presses = round(left / size)
		greedy += list(list(size, presses))
		greedy_clicks += presses + (size == set_to ? 0 : 1)
		set_to = size
		left -= presses * size
		if(left <= 0)
			break
	if(left <= 0 && greedy_clicks < best_clicks)
		best = greedy
	return best || greedy

/// This many units of a reagent into the beaker in a dispenser, by its buttons: the amount row, then the reagent's, a click at a time at a
/// person's pace (a drink at the bar). FALSE if the machine won't. A reagent whose button pours something else (two reagents called
/// the same) is poured the old way.
/datum/bot_brain/proc/pour_by_buttons(obj/machinery/chem_dispenser/D, reagent, units)
	if(QDELETED(D) || !D.beaker)
		return FALSE
	var/datum/reagent/R = reagent
	var/key = ckey(initial(R.name))
	if(GLOB.name2reagent[key] != reagent)
		return dispense_into_beaker(D, reagent, units) //goals/synthesize_medicine.dm
	units = max(CEILING(units, BOT_PLAN_STEP), BOT_PLAN_STEP)
	for(var/list/segment in bot_button_presses(units, D.amount, D.beaker.possible_transfer_amounts))
		if(segment[1] != D.amount)
			human_pause(D)
			if(QDELETED(D) || !D.beaker || !owner.Adjacent(D) || !press(D, "amount", list("target" = segment[1])))
				return FALSE
		for(var/i in 1 to segment[2])
			human_pause(D)
			if(QDELETED(D) || !D.beaker || !owner.Adjacent(D) || !press(D, "dispense", list("reagent" = key)))
				return FALSE
	return TRUE

// ---------------------------------------------------------------------------------------------
// A dispenser too flat for the batch
// ---------------------------------------------------------------------------------------------
// The dispenser's pour takes units / powerefficiency from its cell (chem_dispenser.dm "dispense": cell.use(actual / powerefficiency)), and
// at the stock efficiency (0.1) that's 10 charge a unit, while the cell gets back recharge_amount (10) every fourth machine tick: about a
// unit's worth every 8 seconds. Since the reaction planner, chemists and doctors make far more, and in two of six shifts (batch bm2_after,
// 2026-11-28) Medbay's dispenser ran down: every batch after that was walked to it, refused at the first pour ("wouldn't give me sugar: it's
// off or broken", 41 refusals, 0 before the push) and given up, then tried again two minutes later, the same bot four to nine times
// (giveup_loops.py: synthesize_medicine 5 loops, 68 game minutes). A chemist reads the energy bar on the dispenser's screen before a batch
// and leaves a flat one to charge.

/// The cell charge `units` of pouring takes out of D (its own dispense code's sum).
/proc/bot_dispenser_charge_for(obj/machinery/chem_dispenser/D, units)
	return units / max(D.powerefficiency, 0.01)

/// The first wait it leaves a flat dispenser for, at least, and the longest.
#define BOT_FLAT_WAIT_FIRST (2 MINUTES)
#define BOT_FLAT_WAIT_LAST (15 MINUTES)
/// A machine tick is 2 s and the dispenser recharges on every fifth one (chem_dispenser.dm process()): this many deciseconds between its
/// recharges.
#define BOT_DISPENSER_RECHARGE_DS 100

/datum/bot_brain
	/// Chem dispensers it found too flat for a batch: weakref -> when it's worth looking at the screen again.
	var/list/dispensers_flat
	/// How many times running it has found each one flat: weakref -> count. Each find doubles the least it waits (note_if_dispenser_flat()).
	var/list/dispenser_flat_finds

/// Chem dispensers somebody's said on the medical channel are flat: weakref -> until when it should have charged (note_if_dispenser_flat()).
/// Each medic found it out for itself, at the machine: in batch bm3_pairD (2026-11-28) 62 batches were walked to a flat dispenser and given up
/// there, three medics coming back to it 11 to 17 times each.
GLOBAL_LIST_EMPTY(bot_dispensers_said_flat)

/// Whether it knows this dispenser to be too flat for a batch: it found it so itself, or it's heard it said on the medical channel.
/datum/bot_brain/proc/dispenser_flat(obj/machinery/chem_dispenser/D)
	var/datum/weakref/W = WEAKREF(D)
	if(LAZYACCESS(dispensers_flat, W) > world.time)
		return TRUE
	return GLOB.bot_dispensers_said_flat[W] > world.time && hears_medical_channel()

/// A medic with a headset on: what's said on the medical channel reaches it.
/datum/bot_brain/proc/hears_medical_channel()
	return owner.stat == CONSCIOUS && istype(owner.ears, /obj/item/radio/headset) && (work_role() in list("Chemist", "Medical Doctor", "Chief Medical Officer", "Paramedic", "Geneticist", "Virologist"))

/// At the machine, the screen read: if D hasn't the energy for `units` more, it's noted for as long as the recharge needs (2 to 15 minutes),
/// said in the log, and TRUE. Not from across the room: a player sees the energy bar with the window open.
/datum/bot_brain/proc/note_if_dispenser_flat(obj/machinery/chem_dispenser/D, units)
	if(!D || !D.cell || units <= 0)
		return FALSE
	var/needed = bot_dispenser_charge_for(D, units)
	var/datum/weakref/W = WEAKREF(D)
	if(D.cell.charge >= needed)
		LAZYREMOVE(dispenser_flat_finds, W) //a batch it can make: the next time it's flat is a first
		return FALSE
	// What the recharge takes, and no less than a first look's wait doubled for each time it's found it flat since it last made a batch. The
	// others at the machine draw it down as it fills (Devon Whitfield, bm5_ev1 run8: nine looks in twenty minutes at 81, 80, 95, 10, 16 and 42
	// units of what the batch wanted, a screen read every two minutes that was never going to be enough).
	var/per_ds = max(D.recharge_amount, 1) / BOT_DISPENSER_RECHARGE_DS
	var/finds = LAZYACCESS(dispenser_flat_finds, W) || 0
	LAZYSET(dispenser_flat_finds, W, finds + 1)
	var/wait = clamp(max((needed - D.cell.charge) / per_ds, BOT_FLAT_WAIT_FIRST * (2 ** finds)), BOT_FLAT_WAIT_FIRST, BOT_FLAT_WAIT_LAST)
	LAZYSET(dispensers_flat, W, world.time + wait)
	bot_log(src, "[D] is nearly flat ([round(D.cell.charge * D.powerefficiency)]u of energy on its screen, this batch wants [units]u) - leaving it to charge")
	bot_tally("dispenser too flat for a batch")
	// Said on the medical channel, the first to find it, so the others don't walk over to find out for themselves
	if(!(GLOB.bot_dispensers_said_flat[W] > world.time))
		GLOB.bot_dispensers_said_flat[W] = world.time + wait
		if(!gym_scripted && istype(owner.ears, /obj/item/radio/headset))
			say_after_typing(":m " + bot_fresh_pick(src, list("Chem dispenser's about flat - leaving it to charge a few minutes.", "Dispenser's out of juice, give it a few minutes.", "Heads up, the chem dispenser needs a few minutes to charge.")))
	return TRUE

/// The units the pours after `step` in the brew in hand come to, at this dispenser: a brew's stages are each a visit to the machine, and the
/// screen's read for all of them before the first pour, as a player works out what a recipe takes. Read stage by stage, a batch poured
/// the first and found the dispenser flat for the third, with the energy gone, a beaker half full and the stages in between spent.
/// `scale` is what a hand-written stage's amounts (for a 100u beaker) are multiplied by for the beaker in the machine.
/datum/bot_brain/proc/brew_pours_after(datum/bot_step/step, scale = 1)
	. = 0
	var/list/steps = current_strategy?.steps
	var/at = steps ? steps.Find(step) : 0
	if(!at)
		return
	for(var/i in at + 1 to length(steps))
		var/datum/bot_step/later = steps[i]
		if(istype(later, /datum/bot_step/paced/pour_units))
			var/datum/bot_step/paced/pour_units/pour = later
			for(var/reagent in pour.amounts)
				. += pour.amounts[reagent]
		else if(istype(later, /datum/bot_step/dispense_ingredients))
			var/datum/bot_step/dispense_ingredients/dispense = later
			var/list/amounts = dispense.stage_amounts
			if(!amounts)
				var/datum/bot_goal/synthesize_medicine/goal = current_goal
				amounts = istype(goal) ? goal.recipe["ingredients"] : null
			for(var/reagent in amounts)
				. += amounts[reagent] * (dispense.stage_amounts ? scale : 1)

/// Why D wouldn't pour, as the machine would have it: the beaker full, too little energy for the pour (its own sum, not the readout), or off.
/proc/bot_dispenser_refusal(obj/machinery/chem_dispenser/D)
	var/datum/reagents/held = D.beaker?.reagents
	if(held && held.total_volume >= held.maximum_volume)
		return "the beaker's full ([held.total_volume]/[held.maximum_volume]u)"
	var/pour = held ? min(D.amount, held.maximum_volume - held.total_volume) : D.amount
	if(D.cell && D.cell.charge < bot_dispenser_charge_for(D, pour))
		return "not enough energy for a pour ([round(D.cell.charge * D.powerefficiency)]u on its screen)"
	return "it's off or broken"

/// Pours at a dispenser with its buttons: the amount row, then the reagent, a click at a time, each at a person's pace. `amounts` is
/// reagent type -> units, each a multiple of the smallest button. The beaker's in the machine already.
/datum/bot_step/paced/pour_units
	max_clicks = 160
	/// The dispenser to pour at.
	var/obj/machinery/chem_dispenser/dispenser
	/// Reagent type -> units to pour.
	var/list/amounts
	/// The button presses still to make: list("amount", units) or list("dispense", reagent).
	var/list/queue
	/// Whether a press was refused.
	var/failed = FALSE

/// The dispenser and what to pour: reagent type -> units.
/datum/bot_step/paced/pour_units/New(obj/machinery/chem_dispenser/D, list/pour)
	. = ..()
	dispenser = D
	amounts = pour

/// Reads the screen (note_if_dispenser_flat(): for this stage and the stages after it), then works out the button presses (amount row, then reagent) the pours take.
/datum/bot_step/paced/pour_units/start(datum/bot_brain/bot)
	failed = FALSE
	if(QDELETED(dispenser) || !dispenser.beaker || !bot.owner.Adjacent(dispenser))
		bot_log(bot, "can't pour at [dispenser]: [QDELETED(dispenser) ? "it's gone" : (!dispenser.beaker ? "no beaker in it" : "not beside it")]")
		return FALSE
	var/total = 0
	for(var/reagent in amounts)
		total += amounts[reagent]
	if(bot.note_if_dispenser_flat(dispenser, total + bot.brew_pours_after(src, dispenser.beaker.reagents.maximum_volume / 100)))
		return FALSE
	queue = list()
	var/button = dispenser.amount
	for(var/reagent in amounts)
		for(var/list/segment in bot_button_presses(amounts[reagent], button, dispenser.beaker.possible_transfer_amounts))
			if(segment[1] != button)
				queue += list(list("amount", segment[1]))
				button = segment[1]
			for(var/i in 1 to segment[2])
				queue += list(list("dispense", reagent))
	return TRUE

/// The next button press, a person's pause before it. A refusal gives the batch up (a flat dispenser is noted).
/datum/bot_step/paced/pour_units/do_click(datum/bot_brain/bot)
	if(!length(queue) || failed)
		return FALSE
	var/list/click = queue[1]
	queue.Cut(1, 2)
	bot.human_pause(dispenser) //bot_human.dm: a click's worth of time, and a look at the machine first
	if(QDELETED(dispenser) || !dispenser.beaker || !bot.owner.Adjacent(dispenser))
		bot_log(bot, "jostled away from [dispenser] part way through pouring")
		failed = TRUE
		return FALSE
	var/ok
	if(click[1] == "amount")
		ok = bot.press(dispenser, "amount", list("target" = click[2]))
	else
		var/datum/reagent/R = click[2]
		ok = bot.press(dispenser, "dispense", list("reagent" = ckey(initial(R.name))))
	if(!ok)
		var/why = bot_dispenser_refusal(dispenser)
		bot_log(bot, "[dispenser] wouldn't [click[1] == "amount" ? "set to [click[2]]" : "give me [click[2]]"]: [why] - leaving this batch")
		if(findtext(why, "energy"))
			bot.note_if_dispenser_flat(dispenser, max(dispenser.amount, 1)) //and not walked back to for a while
		if(dispenser.cell && dispenser.cell.charge < 100)
			bot.ask_for_poppies() //bot_collabs.dm
		failed = TRUE
		return FALSE
	return TRUE

/// Done if every press went through.
/datum/bot_step/paced/pour_units/finish(datum/bot_brain/bot)
	return (failed || length(queue)) ? GOAL_STEP_FAIL : GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// What the chemist makes
// ---------------------------------------------------------------------------------------------

/// What Medbay keeps of a medicine: reagent -> list(what it's for, the form it's made into, how many Medbay wants in the fridge). Not a recipe
/// book: the planner reads those from the game. This is what a chemist knows about the medicines (a wiki's "uses" column), and only what's
/// worth keeping on a shelf. Anything else is made when it's asked for.
GLOBAL_LIST_INIT(bot_medicine_uses, list(
	/datum/reagent/medicine/bicaridine = list("brute", "pill", 4),
	/datum/reagent/medicine/kelotane = list("burns", "pill", 4),
	/datum/reagent/medicine/styptic_powder = list("brute", "patch", 4),
	/datum/reagent/medicine/silver_sulfadiazine = list("burns", "patch", 4),
	/datum/reagent/medicine/antitoxin = list("toxin", "pill", 3),
	/datum/reagent/medicine/charcoal = list("toxin", "pill", 4),
	/datum/reagent/medicine/pen_acid = list("radiation", "pill", 2),
	/datum/reagent/medicine/potass_iodide = list("radiation", "pill", 3),
	/datum/reagent/medicine/tricordrazine = list("everything", "pill", 2),
	/datum/reagent/medicine/salglu_solution = list("blood loss", "pill", 2),
	/datum/reagent/medicine/epinephrine = list("crit", "pill", 2),
	/datum/reagent/medicine/perfluorodecalin = list("suffocation", "patch", 3),
	/datum/reagent/medicine/mannitol = list("brain damage", "pill", 2),
	/datum/reagent/medicine/oculine = list("eyes", "pill", 1),
	/datum/reagent/medicine/inacusiate = list("ears", "pill", 1),
	/datum/reagent/medicine/mutadone = list("mutations", "pill", 1),
	/datum/reagent/medicine/antihol = list("booze", "pill", 1),
	/datum/reagent/medicine/morphine = list("pain", "pill", 1),
	/datum/reagent/medicine/cryoxadone = list("cryo", "beaker", 0), //a beaker left in the lab for the cryo tubes (find_reachable_healing_beaker()), made when one's wanted
))

/// Reagent type -> where somebody last went to look for it and found none, and when (a doctor with no antitoxin pill for a poisoned
/// patient, a cryo cell with no beaker for it): area -> time, bot_note_chem_demand(). A chemist goes by what was wanted in its own Medbay.
GLOBAL_LIST_EMPTY(bot_chem_demand)
/// Asks of the chemist that haven't been made yet: bot_request -> the area of the chemist that heard it (bot_request.detail is the reagent).
GLOBAL_LIST_EMPTY(bot_chem_wants)

/// Somebody looked for this where they are and Medbay had none.
/proc/bot_note_chem_demand(reagent_type, atom/where)
	var/list/places = GLOB.bot_chem_demand[reagent_type]
	if(!places)
		places = list()
		GLOB.bot_chem_demand[reagent_type] = places
	places[get_area(where)] = world.time

/// The machines this lab has beside the dispenser.
/datum/bot_brain/proc/chem_lab_machines()
	. = list()
	if(find_chem_machine(/obj/machinery/chem_heater))
		. += "heat"
		. += "cool"
	if(find_chem_machine(/obj/machinery/chem/pressure))
		. += "press"
	if(find_chem_machine(/obj/machinery/chem/centrifuge))
		. += "spin"

/// The planner for the dispenser this chemist works at and the machines beside it, or null with no dispenser.
/datum/bot_brain/proc/chem_planner()
	var/obj/machinery/chem_dispenser/D = find_reachable_chem_dispenser()
	if(!D)
		return null
	return bot_planner_for(D.dispensable_reagents, chem_lab_machines())

/// A brew to make this reagent, in a beaker the size of the biggest empty one it has: the planner's plan with what it's for. Null if the
/// lab can't make it.
/datum/bot_brain/proc/planned_brew(reagent_type, form)
	var/datum/bot_planner/P = chem_planner()
	if(!P)
		return null
	// The size of the beaker it'll put in the dispenser (the first empty one: find_empty_beaker()), or a plain beaker's if it has to fetch one
	var/obj/item/reagent_containers/glass/beaker/own = find_empty_beaker() //goals/synthesize_medicine.dm
	var/capacity = own ? own.reagents.maximum_volume : 50
	var/list/plan = P.plan(reagent_type, clamp(capacity, 50, 100)) //a bigger one holds the same recipe: the dispenser's cell is what runs out
	if(!plan)
		return null
	// A recipe with a beaker for each intermediate: it fetches what it hasn't from the shelves, a few at most
	var/empties = 0
	for(var/obj/item/reagent_containers/glass/beaker/B in owner.GetAllContents(/obj/item/reagent_containers/glass/beaker))
		if(!B.reagents.total_volume && bot_counts_as(B.type, /obj/item/reagent_containers/glass/beaker))
			empties++
	if(plan["beakers"] > empties + 3)
		return null
	var/list/brew = plan.Copy()
	var/list/use = GLOB.bot_medicine_uses[reagent_type]
	var/datum/reagent/R = GLOB.chemical_reagents_list[reagent_type]
	brew["label"] = lowertext(R.name)
	brew["kind"] = "stock"
	brew["form"] = form || (use ? use[2] : "pill")
	brew["use"] = use ? use[1] : null
	// One dose to a pill or patch: well under what overdoses
	var/overdose = R.overdose_threshold
	brew["dose"] = brew["form"] == "bottle" ? 30 : (overdose ? clamp(CEILING(overdose * 0.5, 5), 5, 25) : 15) //a bottle holds 30
	return brew

/// What the fridge holds of each reagent, in pills and patches.
/datum/bot_brain/proc/medbay_stock(atom/fridge, atom/near)
	. = list()
	var/list/things = list()
	if(fridge)
		things = fridge.contents
	else if(near)
		for(var/obj/item/reagent_containers/pill/P in range(4, near))
			things += P
	for(var/obj/item/reagent_containers/C in things)
		var/datum/reagent/R = C.reagents?.get_master_reagent()
		if(R)
			.[R.type] = (.[R.type] || 0) + 1

/// Whether this bot is the one who makes medicine for Medbay.
/datum/bot_brain/proc/makes_medicine_for_medbay()
	return work_role() == "Chemist" || (gym_run && job_is_chemist_for_gym)

/// The medicine somebody went without lately, if the fridge hasn't got any and it can be made.
/datum/bot_brain/proc/brew_for_demand(atom/fridge, atom/near)
	if(!makes_medicine_for_medbay())
		return null
	var/list/stock = medbay_stock(fridge, near)
	for(var/reagent in GLOB.bot_chem_demand.Copy())
		var/list/places = GLOB.bot_chem_demand[reagent]
		var/mine = FALSE
		for(var/area/where in places.Copy())
			if(world.time > places[where] + 15 MINUTES)
				places -= where
			else if(is_medbay_chemistry(where))
				mine = TRUE
		if(!length(places))
			GLOB.bot_chem_demand -= reagent
		if(!mine || stock[reagent] >= 2)
			continue
		var/list/brew = planned_brew(reagent, null)
		if(!brew)
			continue
		brew["kind"] = "demand"
		return brew
	return null

/// What the chemist's been asked for, as a brew: the requests that came in at the counter or over the radio (the chem_order kind, below).
/datum/bot_brain/proc/brew_for_requests()
	chem_plan_waiting = FALSE
	if(!makes_medicine_for_medbay())
		return null
	for(var/datum/bot_request/R as anything in GLOB.bot_chem_wants.Copy())
		var/mob/living/who = R.caller_ref?.resolve()
		if(world.time > R.made + 10 MINUTES || !who || who.stat == DEAD || QDELETED(who))
			GLOB.bot_chem_wants -= R
			continue
		if(!is_medbay_chemistry(GLOB.bot_chem_wants[R]))
			continue //heard by a chemist somewhere else
		var/list/brew = planned_brew(R.detail, null)
		if(!brew)
			// Still being worked out (too much for one tick, finished in the background: plan()): not a no. On a busy server that's most plans
			// of more than a step, and three asks of it in a row had the order dropped and something else brewed instead; the gym's order
			// scenarios passed alone in seconds and timed out with other servers running.
			var/datum/bot_planner/P = chem_planner()
			if(P?.working_on(R.detail))
				chem_plan_waiting = TRUE
				continue
			if(++R.failures >= 3)
				GLOB.bot_chem_wants -= R
			continue
		brew["kind"] = "request"
		brew["request"] = R
		return brew
	return null

/// What Medbay's fridge is shortest of, going by the table above: a medicine at random, weighted by how far under what's wanted it is.
/datum/bot_brain/proc/brew_for_shortage(atom/fridge, atom/near)
	var/list/stock = medbay_stock(fridge, near)
	var/list/short = list()
	for(var/reagent in GLOB.bot_medicine_uses)
		var/list/use = GLOB.bot_medicine_uses[reagent]
		var/lacking = use[3] - (stock[reagent] || 0)
		if(lacking > 0)
			short[reagent] = lacking
	while(length(short))
		var/reagent = pickweight(short)
		short -= reagent
		var/list/brew = planned_brew(reagent, null)
		if(brew)
			brew["kind"] = "stock"
			return brew
	return null

/// A request the chemist has seen through: a word on the channel it came over, and it's off the list.
/datum/bot_brain/proc/note_request_filled(datum/bot_request/R, list/brew)
	GLOB.bot_chem_wants -= R
	var/mob/living/who = R.caller_ref?.resolve()
	if(who && !QDELETED(who) && who.stat == CONSCIOUS)
		say_after_typing(bot_radio_prefix(R.radio_freq) + "[capitalize(brew["label"])] for [who.first_name()] - it's in the fridge.")
	bot_tally("chem requests filled")

/// "Chemist, can I get some charcoal?": an order for a medicine, said at the counter or over the radio.
/datum/bot_request_kind/chem_order
	name = "chem order"
	jobs = list("Chemist")
	role_words = list("chemist", "chemists", "chem", "chemistry", "pharmacist")
	ack_lines = list("Coming right up.", "I'll make some.", "Sure, give me a minute.", "On it.")
	doing = "making what somebody asked for"
	walks_there = FALSE
	needs_place = FALSE
	precedence = 2 //names the medicine: before "chemist, could I get some tricord?" (heal_chems, goals/powergame.dm), which any "chemist ... please" is

/// A line that asks for a medicine by name from the chemist ("chemist, can I get some charcoal?").
/datum/bot_request_kind/chem_order/matches(lower_msg, named, turf/near)
	if(!bot_text_has_any(lower_msg, GLOB.bot_order_words) || !bot_text_has_any(lower_msg, role_words + list("pills", "pill", "patch", "patches", "medicine")))
		return FALSE
	return !!bot_medicine_named(lower_msg)

/// Which medicine was asked for.
/datum/bot_request_kind/chem_order/read_details(datum/bot_request/R, lower_msg)
	R.detail = bot_medicine_named(lower_msg)

/// The chemist notes the order (GLOB.bot_chem_wants) and starts a batch if it's free, else looks again every ten seconds (retry_chem_request()).
/datum/bot_request_kind/chem_order/attend(datum/bot_brain/bot, datum/bot_request/R)
	if(!R.detail)
		return
	GLOB.bot_chem_wants[R] = get_area(bot.owner)
	bot_log(bot, "was asked for [bot_reagent_name(R.detail)]")
	if(bot.state == BOT_STATE_WANDER && !bot.current_goal)
		bot.assign_goal(new /datum/bot_goal/synthesize_medicine())
	if(!istype(bot.current_goal, /datum/bot_goal/synthesize_medicine))
		addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, retry_chem_request), R, 1), 10 SECONDS)

/// An order it couldn't start on when it was asked (its plan still being worked out, the chemist busy): looked at again every ten seconds
/// while it stands and the chemist is free, for two minutes. It was started once, when asked, and after that only when the chemist's own
/// round came back to the lab: in the gym, never.
/datum/bot_brain/proc/retry_chem_request(datum/bot_request/R, tries)
	if(QDELETED(src) || QDELETED(owner) || owner.stat != CONSCIOUS || !(R in GLOB.bot_chem_wants) || tries > 12)
		return
	if(istype(current_goal, /datum/bot_goal/synthesize_medicine) || istype(suspended_goal, /datum/bot_goal/synthesize_medicine))
		return //on it
	if(state == BOT_STATE_WANDER && !current_goal && chemistry_open_to_work())
		assign_goal(new /datum/bot_goal/synthesize_medicine())
		if(istype(current_goal, /datum/bot_goal/synthesize_medicine))
			return
	addtimer(CALLBACK(src, PROC_REF(retry_chem_request), R, tries + 1), 10 SECONDS)

/// The medicine a line names: the longest name of a reagent under /datum/reagent/medicine that some reaction makes.
/proc/bot_medicine_named(lower_msg)
	var/static/list/names
	if(!names)
		names = list()
		for(var/reagent in bot_makeable_reagents())
			if(ispath(reagent, /datum/reagent/medicine))
				var/datum/reagent/R = GLOB.chemical_reagents_list[reagent]
				if(R && length(R.name) > 3)
					names[lowertext(R.name)] = reagent
	var/found
	for(var/name in names)
		if(findtext(lower_msg, name) && (!found || length(name) > length(found)))
			found = name
	return found ? names[found] : null

// ---------------------------------------------------------------------------------------------
// The bar: every drink the game has a recipe for
// ---------------------------------------------------------------------------------------------

/// A drink the planner worked out from the game's recipes (goals/bartender.dm's /datum/bot_drink is the hand-written six).
/datum/bot_drink/planned
	/// The reagent it makes.
	var/reagent
	/// How strong it is: the boozepwr of what's in it, by volume (0 for a soft drink).
	var/strength = 0
	/// Units poured per glass, whole: what the dispensers' buttons make.
	var/total = 0
	/// What the planner says a glass comes to.
	var/yield = 0

GLOBAL_LIST_EMPTY(bot_planned_drinks)
/// What the stock bar's dispensers pour: reagent -> which machine.
GLOBAL_LIST_EMPTY(bot_planned_sources)
GLOBAL_VAR_INIT(bot_drinks_planned, FALSE)
GLOBAL_VAR_INIT(bot_drinks_built, FALSE)

/// Whether a reagent is a drink: a glass of it has a name of its own.
/proc/bot_is_drink(reagent_type)
	if(!ispath(reagent_type, /datum/reagent/consumable))
		return FALSE
	if(ispath(reagent_type, /datum/reagent/consumable/ethanol))
		return TRUE
	var/datum/reagent/R = reagent_type
	return initial(R.glass_name) != "glass of ...what?"

/// Every drink a bar of the stock dispensers (the booze dispenser and the soda dispenser) can pour, as /datum/bot_drink/planned, built the
/// first time it's asked for: the recipes are the game's (/datum/chemical_reaction), the ingredients are what those two machines give.
/// Built a drink at a time between ticks (a tenth of a second all at once is a hitch in a round): what's there so far is what's asked,
/// and the hand-written six fill in. `wait` builds the lot now (the Bot Gym).
/proc/bot_planned_drinks(wait = FALSE)
	if(!GLOB.bot_drinks_planned)
		GLOB.bot_drinks_planned = TRUE
		if(wait)
			bot_build_planned_drinks(FALSE)
		else
			INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(bot_build_planned_drinks), TRUE)
	while(wait && !GLOB.bot_drinks_built)
		sleep(1) //one already being built a drink at a time
	return GLOB.bot_planned_drinks

/// Builds the bar's drinks from the game's recipes (one at a time over ticks, or all at once for the gym).
/proc/bot_build_planned_drinks(spread_over_ticks)
	if(!GLOB.chemical_reagents_list)
		build_chemical_reagent_list()
	var/list/sources = list()
	var/group = 0
	for(var/dispenser_type in list(/obj/machinery/chem_dispenser/drinks/beer, /obj/machinery/chem_dispenser/drinks))
		group++
		var/obj/machinery/chem_dispenser/D = new dispenser_type(null) //its own list: a stock one, as the map has them
		for(var/reagent in D.dispensable_reagents)
			if(!sources[reagent])
				sources[reagent] = group
		qdel(D)
	var/datum/bot_planner/P = bot_planner_for(sources, list())
	P.menu = GLOB.bot_planned_drinks
	GLOB.bot_planned_sources = sources
	// What the machines pour as it is is a drink too: a beer, a whiskey, a cola, a glass of the one thing
	for(var/reagent in sources)
		if(!bot_is_drink(reagent))
			continue
		var/datum/reagent/R = GLOB.chemical_reagents_list[reagent]
		if(!R || length(R.name) < 3)
			continue
		var/datum/bot_drink/planned/D = new
		D.name = lowertext(R.name)
		D.reagent = reagent
		D.pours = list()
		D.pours[reagent] = 30
		D.total = 30
		D.yield = 30
		if(istype(R, /datum/reagent/consumable/ethanol))
			var/datum/reagent/consumable/ethanol/E = R
			D.strength = E.boozepwr
		P.menu += D
	for(var/reagent in bot_makeable_reagents())
		if(sources[reagent] || !bot_is_drink(reagent))
			continue
		if(spread_over_ticks)
			CHECK_TICK
		var/list/plan = P.plan(reagent, 50, spread_over_ticks ? BOT_PLAN_SLICED : BOT_PLAN_UNLIMITED) //a glass holds 50
		if(!plan || plan["split"])
			continue //(a drink is a glass: nothing to make intermediates in)
		var/datum/reagent/R = GLOB.chemical_reagents_list[reagent]
		var/datum/bot_drink/planned/D = new
		D.name = lowertext(R.name)
		D.reagent = reagent
		D.pours = list()
		var/list/pours = plan["leaves"]
		var/booze = 0
		for(var/r in pours)
			D.pours[r] = pours[r]
			D.total += pours[r]
			var/datum/reagent/ingredient = GLOB.chemical_reagents_list[r]
			if(istype(ingredient, /datum/reagent/consumable/ethanol))
				var/datum/reagent/consumable/ethanol/E = ingredient
				booze += E.boozepwr * pours[r]
		D.strength = D.total ? booze / D.total : 0
		D.yield = plan["yield"]
		P.menu += D
	GLOB.bot_drinks_built = TRUE

/// The words of a line with a space either side, punctuation gone, for finding a name as a word: "gin" isn't in "engine".
/proc/bot_padded_words(lower_msg)
	var/static/regex/punctuation = regex(@"[.,!?;:()]", "g")
	return " [punctuation.Replace(lower_msg, " ")] "

/// Whether a line has this name in it as words ("beer", "beers").
/proc/bot_has_name(padded, name)
	if(length(name) < 3)
		return FALSE
	return findtext(padded, " [name] ") || findtext(padded, " [name]s ")

/// A drink on the bar's list by name: the planned ones, the longest name a line has in it.
/proc/bot_planned_drink_named(lower_msg)
	var/datum/bot_drink/planned/found
	var/padded = bot_padded_words(lower_msg)
	for(var/datum/bot_drink/planned/D as anything in bot_planned_drinks())
		if(bot_has_name(padded, D.name) && (!found || length(D.name) > length(found.name)))
			found = D
	return found

/// The name of a drink the game has that this bar's machines can't make (milk and eggs aren't on tap), if a line asks for one: what a
/// bartender says sorry for, instead of pouring something else.
/proc/bot_unmakeable_drink_named(lower_msg)
	if(!GLOB.bot_drinks_built)
		return null
	var/static/list/names
	if(!names)
		names = list()
		var/list/made = list()
		for(var/datum/bot_drink/planned/D as anything in GLOB.bot_planned_drinks)
			made[D.reagent] = TRUE
		for(var/reagent in bot_makeable_reagents())
			if(!made[reagent] && bot_is_drink(reagent) && !(reagent in GLOB.bot_planned_sources))
				var/datum/reagent/R = GLOB.chemical_reagents_list[reagent]
				if(R && length(R.name) > 3)
					names += lowertext(R.name)
	var/padded = bot_padded_words(lower_msg)
	var/found
	for(var/name in names)
		if(bot_has_name(padded, name) && (!found || length(name) > length(found)))
			found = name
	return found

/datum/bot_brain
	/// The drink it'd have again: asked for the first time and liked (bot_drink_to_order()).
	var/datum/bot_drink/favourite_drink
	/// Bartender: drink name -> times poured this shift, so the whole list comes round and not the same six.
	var/list/bar_served
	/// Bartender: who's been served what, by weakref, for "the usual".
	var/list/bar_regulars
	/// Bartender: the usual it's just decided to pour (pick_drink_to_mix()).
	var/datum/bot_drink/bar_usual_for
	/// Bartender: drink name -> when a usual of it can next be poured unasked.
	var/list/bar_usual_until

/// What this bot asks the bartender for: its favourite more often than not, otherwise by how it feels. Somebody who's had enough goes soft;
/// somebody shaken by what they've seen goes for something strong; the rest take what takes their fancy.
/proc/bot_drink_to_order(datum/bot_brain/B)
	var/list/menu = bot_planned_drinks()
	if(!length(menu))
		return length(GLOB.bot_bar_menu) ? pick(GLOB.bot_bar_menu) : null
	if(B.favourite_drink && prob(55))
		return B.favourite_drink
	var/drunk = B.owner.drunkenness >= 25
	var/rattled = B.hardened || B.is_paranoid()
	var/list/weights = list()
	for(var/datum/bot_drink/planned/D as anything in menu)
		var/w = 1
		if(drunk)
			w = D.strength ? 0.05 : 4
		else if(rattled)
			w = D.strength > 40 ? 3 : (D.strength ? 1.5 : 0.3)
		else if(B.sociability > 0.6)
			w = (D.strength > 15 && D.strength <= 40) ? 2 : 1
		else if(B.temper < 0.3)
			w = D.strength ? 1 : 1.5 //the easygoing have whatever
		weights[D] = w
	var/datum/bot_drink/choice = pickweight(weights)
	if(choice && !B.favourite_drink && prob(40))
		B.favourite_drink = choice
	return choice

/// Drinks the people in the bar usually have, the ones the bartender knows by sight.
/datum/bot_brain/proc/regulars_drinks_in_view()
	. = list()
	if(!length(bar_regulars))
		return
	for(var/mob/living/carbon/human/H in view(8, owner))
		if(H == owner || H.stat != CONSCIOUS)
			continue
		var/drink = bar_regulars[WEAKREF(H)]
		if(drink)
			. += drink

// ---------------------------------------------------------------------------------------------
// Medbay's fridge, from the other side: a doctor out of kit takes what the chemist made
// ---------------------------------------------------------------------------------------------

/// A doctor (or anybody treating somebody) with nothing to treat with, in Medbay's reach: a pill out of the chemical fridge, the kind that
/// treats what's wrong, before a kit from a vending machine or a crate from Cargo (restock_medical_supplies(), goals/treat_patient.dm).
/// With nothing there for it, Medbay's gone without: the chemist hears of it (bot_note_chem_demand()). TRUE if it set off for one.
/datum/bot_brain/proc/try_fridge_medicine(antitox = FALSE, mob/living/carbon/human/patient)
	var/burn_first = owner.getFireLoss() > owner.getBruteLoss()
	var/list/wanted
	var/list/for_conditions = patient ? patient_condition_reagents(patient) : null //what the scan shows, ahead of the plain heals
	if(antitox)
		wanted = list(/datum/reagent/medicine/charcoal, /datum/reagent/medicine/pen_acid, /datum/reagent/medicine/potass_iodide)
	else if(burn_first)
		wanted = list(/datum/reagent/medicine/tricordrazine, /datum/reagent/medicine/kelotane, /datum/reagent/medicine/silver_sulfadiazine, /datum/reagent/medicine/bicaridine, /datum/reagent/medicine/styptic_powder)
	else
		wanted = list(/datum/reagent/medicine/tricordrazine, /datum/reagent/medicine/bicaridine, /datum/reagent/medicine/styptic_powder, /datum/reagent/medicine/kelotane, /datum/reagent/medicine/silver_sulfadiazine)
	if(length(for_conditions))
		wanted = for_conditions + wanted
	var/obj/machinery/smartfridge/F = find_reachable_chem_fridge() //goals/synthesize_medicine.dm: Medbay's, working
	// Medical staff go to Medbay's fridge from wherever; somebody else hurt in Cargo has a NanoMed nearer, and Medbay's gone without
	// nothing they'd have come for
	var/staff = (work_role() in list("Medical Doctor", "Chief Medical Officer", "Paramedic", "Chemist", "Virologist", "Geneticist")) //bracketed: "a = b in c" is "(a = b) in c" in DM, and staff was every bot
	if(F && !staff && get_dist(owner, F) > 20 && !gym_run)
		return FALSE
	if(F && can_walk_lawfully_to(F) && fridge_pill_for(F, wanted))
		var/datum/bot_goal/take_from_fridge/G = new(F, wanted)
		if(suspend_goal_for(G))
			return TRUE
	var/missed = length(for_conditions) ? wanted[1] : wanted[antitox ? 1 : 2]
	bot_note_chem_demand(missed, owner)
	bot_log(src, "nothing in the fridge for [bot_reagent_name(missed)]: Medbay's gone without it")
	return FALSE

/// The first pill or patch in the fridge of one of these, in the order asked.
/datum/bot_brain/proc/fridge_pill_for(obj/machinery/smartfridge/F, list/wanted)
	for(var/reagent in wanted)
		for(var/obj/item/reagent_containers/pill/P in F)
			if(P.reagents?.get_reagent_amount(reagent) >= 5)
				return P
	return null

/// Out of the fridge with the machine's own "release one" button.
/datum/bot_goal/take_from_fridge
	lawful = TRUE
	doing = "getting medicine out of the fridge"
	/// The reagents it's after, best first.
	var/list/wanted

/// The fridge and the reagents to take a pill of.
/datum/bot_goal/take_from_fridge/New(atom/fridge, list/wanted)
	. = ..()
	target = fridge
	src.wanted = wanted

/// The fridge, if it's still there.
/datum/bot_goal/take_from_fridge/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/// The walk to the fridge and the taking.
/datum/bot_goal/take_from_fridge/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/take_medicine())
	return list(S)

/// Nothing: it's back to treating (suspend_goal_for()).
/datum/bot_goal/take_from_fridge/on_success(datum/bot_brain/bot)
	return //back to treating (suspend_goal_for())

/// Nothing.
/datum/bot_goal/take_from_fridge/on_give_up(datum/bot_brain/bot)
	return

/// Up to two pills of the kind it's after, a click each, into the bag.
/datum/bot_step/take_medicine
	/// Pills taken so far.
	var/taken = 0

/// Up to two pills out of the fridge with its release button, a click and a beat each, into the bag.
/datum/bot_step/take_medicine/execute(datum/bot_brain/bot)
	var/datum/bot_goal/take_from_fridge/G = bot.current_goal
	var/obj/machinery/smartfridge/F = G?.target
	if(!istype(G) || !istype(F) || !bot.owner.Adjacent(F))
		return GOAL_STEP_FAIL
	for(var/n in 1 to 2)
		var/obj/item/reagent_containers/pill/P = bot.fridge_pill_for(F, G.wanted)
		if(!P)
			break
		bot.human_pause(F)
		if(QDELETED(F) || QDELETED(P) || P.loc != F || !bot.owner.Adjacent(F))
			return taken ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
		bot.make_hand_free()
		var/held_before = bot.held_item_count()
		bot.press(F, "Release", list("name" = P.name, "amount" = 1))
		if(bot.held_item_count() <= held_before)
			bot_log(bot, "no hand for the [P.name] out of [F]")
			break
		taken++
		for(var/obj/item/reagent_containers/pill/held in bot.owner.held_items)
			bot.put_away(held, allow_equip = FALSE)
		bot_log(bot, "took a [P.name] out of [F]")
	return taken ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// A beaker it made, set down on a table in the lab: where whoever's after it looks (Medbay's cryo tubes: find_reachable_healing_beaker()).
/datum/bot_brain/proc/leave_beaker_in_lab(list/brew)
	var/obj/item/reagent_containers/glass/beaker/B = brew_beaker()
	if(!B || !is_carried(B))
		return
	var/obj/structure/table/best
	var/best_dist
	for(var/obj/structure/table/T as anything in bot_instances_of(/obj/structure/table))
		if(T.z != owner.z || !is_medbay_chemistry(T) || !table_is_bare(T)) //goals/cook.dm
			continue
		var/dist = get_dist(owner, T)
		if(best && dist >= best_dist)
			continue
		best = T
		best_dist = dist
	if(best && can_walk_lawfully_to(best) && assign_goal(new /datum/bot_goal/leave_beaker(B, best)))
		bot_tally("beakers left in the lab")

/datum/bot_goal/leave_beaker
	lawful = TRUE
	doing = "leaving a beaker in the lab"
	/// The beaker to leave.
	var/obj/item/reagent_containers/glass/beaker/beaker

/// The beaker it carries and the table to leave it on.
/datum/bot_goal/leave_beaker/New(obj/item/reagent_containers/glass/beaker/B, atom/table)
	. = ..()
	beaker = B
	target = table

/// The table, if it still has the beaker.
/datum/bot_goal/leave_beaker/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target) || QDELETED(beaker) || !bot.is_carried(beaker))
		target = null

/// The walk to the table and setting the beaker down.
/datum/bot_goal/leave_beaker/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/set_beaker_down())
	return list(S)

/// The beaker set down on the table.
/datum/bot_step/set_beaker_down/execute(datum/bot_brain/bot)
	var/datum/bot_goal/leave_beaker/G = bot.current_goal
	if(!istype(G) || QDELETED(G.beaker) || QDELETED(G.target) || !bot.owner.Adjacent(G.target) || !bot.is_carried(G.beaker))
		return GOAL_STEP_FAIL
	if(!bot.use_tool_on(G.beaker, G.target) || bot.is_carried(G.beaker))
		return GOAL_STEP_FAIL
	var/datum/reagent/master = G.beaker.reagents.get_master_reagent()
	bot_log(bot, "left [G.beaker] of [master ? master.name : "nothing"] on [G.target]")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// A doctor's read of a patient, and the medicine for it
// ---------------------------------------------------------------------------------------------

/// What the health analyzer shows about a patient that a medicine is for, as list(name, reagents that do it, best first), worst first.
/// The quick killers (suffocating, short of blood) first, and with `slow` what's left to see to once those and the cuts are done (the
/// brain, the eyes). Anything they've already got 5u of in them is left out: it's working.
/datum/bot_brain/proc/patient_conditions(mob/living/carbon/human/H, slow = FALSE)
	. = list()
	if(!H.reagents)
		return
	if(!slow)
		if(H.getOxyLoss() > 30)
			. += list(list("suffocating", list(/datum/reagent/medicine/perfluorodecalin, /datum/reagent/medicine/salbutamol)))
		if(bot_needs_blood(H)) //goals/give_blood.dm: a bag or a drip is better when there is one, and that goal comes first; this is for when there isn't
			. += list(list("short of blood", list(/datum/reagent/medicine/salglu_solution)))
	else
		if(H.getBrainLoss() > 20)
			. += list(list("brain damage", list(/datum/reagent/medicine/mannitol)))
		var/obj/item/organ/eyes/eyes = H.getorganslot(ORGAN_SLOT_EYES)
		if(eyes && (eyes.eye_damage > 10 || HAS_TRAIT(H, TRAIT_BLIND) || HAS_TRAIT(H, TRAIT_NEARSIGHT)))
			. += list(list("bad eyes", list(/datum/reagent/medicine/oculine)))
	// Those with some in them aren't what's wanted
	for(var/list/condition in .)
		var/list/reagents = condition[2]
		for(var/reagent in reagents)
			if(H.reagents.get_reagent_amount(reagent) >= 5)
				. -= list(condition)
				break

/// The medicines the patient wants by that read, quick ones then slow ones, in the order to try them.
/datum/bot_brain/proc/patient_condition_reagents(mob/living/carbon/human/H)
	. = list()
	for(var/slow in list(FALSE, TRUE))
		for(var/list/condition in patient_conditions(H, slow))
			. |= condition[2]
	if(H.stat != CONSCIOUS && H.health <= H.crit_threshold && !H.reagents?.has_reagent(/datum/reagent/medicine/epinephrine))
		. = list(/datum/reagent/medicine/epinephrine) + .

/// A pill, patch or filled syringe on it with this much of one of these in it that can be given to this patient: fed to somebody whose mouth
/// isn't covered, stuck on, or injected. Null if there's none.
/datum/bot_brain/proc/dose_on_me(list/reagents, mob/living/carbon/human/H)
	for(var/reagent in reagents)
		for(var/obj/item/reagent_containers/C in owner.GetAllContents(/obj/item/reagent_containers))
			if(!C.reagents || C.reagents.get_reagent_amount(reagent) < 5)
				continue
			if(istype(C, /obj/item/reagent_containers/pill/patch))
				return C
			if(istype(C, /obj/item/reagent_containers/pill))
				if(!H.is_mouth_covered())
					return C
				continue
			if(istype(C, /obj/item/reagent_containers/syringe))
				var/obj/item/reagent_containers/syringe/S = C
				if(S.mode == SYRINGE_INJECT && H.can_inject(owner, FALSE))
					return C
	return null

/// What to give them for what they've got, from what it carries: the worst of the quick ones first, and the slow ones when `slow`.
/datum/bot_brain/proc/condition_dose(mob/living/carbon/human/H, slow = FALSE)
	for(var/list/condition in patient_conditions(H, slow))
		var/obj/item/dose = dose_on_me(condition[2], H)
		if(dose)
			return dose
	return null

/// Whether there's something to give them for what they've got, here or in Medbay's fridge (a doctor doesn't go looking for what's not
/// to be had: the old kit and bandages are what's left).
/datum/bot_brain/proc/patient_has_treatable_condition(mob/living/carbon/human/H)
	if(H.stat == DEAD)
		return FALSE
	var/list/wanted = list()
	for(var/slow in list(FALSE, TRUE))
		for(var/list/condition in patient_conditions(H, slow))
			wanted += condition[2]
	if(!length(wanted))
		return FALSE
	if(dose_on_me(wanted, H))
		return TRUE
	var/obj/machinery/smartfridge/F = find_reachable_chem_fridge()
	return !!(F && fridge_pill_for(F, wanted))

/// How badly they need seeing to, for the order of patients: what the analyzer shows beyond cuts and burns.
/datum/bot_brain/proc/condition_score(mob/living/carbon/human/H)
	. = 0
	if(H.getOxyLoss() > 30)
		. += H.getOxyLoss() * 0.5
	if(bot_needs_blood(H))
		. += 20
	if(H.getBrainLoss() > 20)
		. += H.getBrainLoss() * 0.3

/// Beside somebody who's more than cuts and burns (suffocating, short of blood, a bad head, bad eyes), a doctor with a health analyzer holds
/// it up to them first, as a player does before reaching for a medicine; once to a patient.
/datum/bot_brain/proc/scan_if_unusual(mob/living/carbon/human/patient, datum/bot_step/treat_patient/step)
	if(step.scanned)
		return
	step.scanned = TRUE
	if(!length(patient_condition_reagents(patient)))
		return
	var/obj/item/healthanalyzer/analyzer = find_carried_tool(/obj/item/healthanalyzer)
	if(!analyzer || QDELETED(patient) || !owner.Adjacent(patient))
		return
	bot_log(src, "scanning [patient] with [analyzer]")
	use_tool_on(analyzer, patient)

/datum/bot_brain
	/// What somebody asked for is being worked out by the planner (brew_for_requests()): the chemist looks again in a moment, rather than
	/// brewing something else or leaving the lab for minutes.
	var/chem_plan_waiting = FALSE

#undef BOT_FLAT_WAIT_FIRST
#undef BOT_FLAT_WAIT_LAST
#undef BOT_DISPENSER_RECHARGE_DS
