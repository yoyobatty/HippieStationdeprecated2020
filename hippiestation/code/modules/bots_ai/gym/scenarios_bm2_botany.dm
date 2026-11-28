// Bot gym scenarios for the bot content push 2026-11-28, area "botany" (goals/plant_breeding.dm).
//
// Everything this push adds is reached by name (call(), vars[], text2path()) so the "before" build of ab_gym.sh compiles without it and
// these fail there for the right reason ("no breeding line" and so on).
//
// Legend as in scenarios_botany.dm: H tray, K water tank, u bucket, N NutriMax, M MegaSeed Servitor, Z seed extractor, R fridge, Q DNA
// manipulator, plus t a table (the counter).

/datum/bot_scenario/botany/bm2
	time_limit = 150 SECONDS
	max_goal_attempts = 1000 //re-poll the botany round each second, like handle_wander() does in a real round
	/// Cycle length of the trays in deciseconds (a real one is 200). The machines process every two seconds, so 20 is as fast as they go.
	var/time_lapse = 20

/datum/bot_scenario/botany/bm2/setup()
	for(var/obj/machinery/hydroponics/H in placed["H"])
		H.cycledelay = time_lapse

/datum/bot_scenario/botany/bm2/post_spawn()
	..()
	brain.botany_temperament = "mad scientist"
	brain.next_botany_project_time = world.time + 2 HOURS //these are about breeding, not a project
	if("next_breeding_time" in brain.vars)
		brain.vars["next_breeding_time"] = 0

/datum/bot_scenario/botany/bm2/proc/pack(path)
	return bot.equip_to_slot_or_del(new path(bot), ITEM_SLOT_BACKPACK)

/// The brain's line (or the one it finished), or null where the code for it isn't there.
/datum/bot_scenario/botany/bm2/proc/the_line()
	RETURN_TYPE(/datum)
	if(!("botany_line" in brain.vars))
		return null
	return brain.vars["botany_line"] || brain.vars["last_botany_line"]

/// Starts a line the way the bot's own round would, but with its species, stat, trays and generations named.
/datum/bot_scenario/botany/bm2/proc/begin_line(species, stat, trays, generations)
	if(!hascall(brain, "start_breeding_line"))
		return null
	return call(brain, "start_breeding_line")(species, stat, trays, generations)

// ---------------------------------------------------------------------------------------------
// Selective breeding
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/botany/bm2/breed_line
	name = "bm2 botany: breeds wheat for potency over generations"
	desc = "Three trays of wheat on E-Z-Nutrient (every harvest mutates the seed), a plant analyzer to read each tray before it's harvested, the best tray's produce through the seed extractor and its seeds back into every tray. Two generations later the line's best potency is above where it began, and the stock it keeps is the best of what it saw."
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..H.....#",
		"#.............#",
		"#.N..Z..K..u..#",
		"###############")
	time_limit = 460 SECONDS

/datum/bot_scenario/botany/bm2/breed_line/post_spawn()
	..()
	for(var/i in 1 to 3)
		pack(/obj/item/seeds/wheat)
	pack(/obj/item/plant_analyzer)
	begin_line(/obj/item/seeds/wheat, "potency", 3, 3)

/datum/bot_scenario/botany/bm2/breed_line/botany_check()
	if(!("botany_line" in brain.vars))
		fail_reason = "no breeding line: botanists don't breed"
		return BOT_GYM_FAIL
	var/datum/L = the_line()
	if(!L)
		if(world.time > start_time + 20 SECONDS)
			fail_reason = "never started a line"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	var/gens = L.vars["generation"]
	var/best = L.vars["best_score"]
	if(gens < 2 || isnull(best))
		return BOT_GYM_PENDING
	var/list/start = L.vars["start_stats"]
	if(best <= start["potency"])
		fail_reason = "[gens] generations and the best potency is [best], where wheat starts at [start["potency"]]"
		return BOT_GYM_FAIL
	log_line("SWEEP breeding: potency [start["potency"]] -> [best] in [gens] generations")
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bm2/keeps_best
	name = "bm2 botany: keeps the best tray's seeds"
	desc = "Three ripe trays of wheat at potency 20, 60 and 35 and a line on them. It reads each with the plant analyzer, harvests, puts the potency-60 tray's wheat through the extractor, keeps only those seeds and plants them in the three trays."
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..H.....#",
		"#.............#",
		"#.N..Z..K..u..#",
		"###############")
	time_limit = 220 SECONDS
	time_lapse = 200

/datum/bot_scenario/botany/bm2/keeps_best/setup()
	..()
	var/list/potencies = list(20, 60, 35)
	var/i = 0
	for(var/obj/machinery/hydroponics/H in placed["H"])
		plant(H, /obj/item/seeds/wheat)
		H.myseed.set_potency(potencies[++i])
		H.age = 10
		H.harvest = TRUE
		H.mutmod = 0 //the ripe ones don't mutate again, but the replanted ones mustn't either: this is about which seed it keeps
		H.update_icon()

/datum/bot_scenario/botany/bm2/keeps_best/post_spawn()
	..()
	pack(/obj/item/plant_analyzer)
	pack(/obj/item/storage/bag/plants)
	var/datum/L = begin_line(/obj/item/seeds/wheat, "potency", 3, 3)
	if(L)
		L.vars["trays"] = placed["H"].Copy()
		L.vars["generation"] = 0

/datum/bot_scenario/botany/bm2/keeps_best/botany_check()
	if(!("botany_line" in brain.vars))
		fail_reason = "no breeding line: botanists don't breed"
		return BOT_GYM_FAIL
	var/datum/L = the_line()
	if(!L)
		fail_reason = "the line went away"
		return BOT_GYM_FAIL
	if(L.vars["generation"] < 1)
		return BOT_GYM_PENDING
	var/list/stock = L.vars["stock"]
	var/planted = 0
	for(var/obj/machinery/hydroponics/H in placed["H"])
		if(H.myseed)
			planted++
			if(H.myseed.potency != 60 && !H.harvest)
				fail_reason = "replanted a tray with potency [H.myseed.potency] wheat"
				return BOT_GYM_FAIL
	for(var/obj/item/seeds/S in stock)
		if(S.potency != 60)
			fail_reason = "kept a seed of potency [S.potency]"
			return BOT_GYM_FAIL
	if(planted < 3)
		return BOT_GYM_PENDING
	if(length(stock) < 1)
		fail_reason = "kept no spare seeds"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Sweeps over the game's own lists
// ---------------------------------------------------------------------------------------------

/// A sweep logs how many of the game's own things came out right, as "SWEEP <what>: tried N, right M" in the transcript and the server log.
/datum/bot_scenario/botany/bm2/sweep
	time_limit = 90 SECONDS
	var/sweep_done = FALSE

/datum/bot_scenario/botany/bm2/sweep/proc/report(what, tried, right, extra)
	var/line = "SWEEP [what]: tried [tried], right [right][extra ? " ([extra])" : ""]"
	log_line(line)
	log_world(line)

/datum/bot_scenario/botany/bm2/sweep/mutation_chains
	name = "bm2 botany sweep: every species the game can mutate has a way there"
	desc = "Reads every seed type's mutatelist and asks the botanist's planner for the cheapest way to each mutant from what the MegaSeed Servitor sells (contraband behind its panel included): the chain must start on the shelf or behind the panel, and every hop must be a real entry in a mutatelist."
	layout = list(
		"#######",
		"#B..M.#",
		"#######")

/datum/bot_scenario/botany/bm2/sweep/mutation_chains/botany_check()
	if(!hascall(brain, "mutation_sources"))
		fail_reason = "no mutation planner: the botanist knows five hand-written species"
		return BOT_GYM_FAIL
	var/list/infos = call("/proc/bot_seed_infos")()
	var/list/have = call(brain, "mutation_sources")()
	var/tried = 0
	var/right = 0
	var/longest = 0
	var/list/lost = list()
	var/list/by_hops = list()
	for(var/species in infos)
		var/datum/I = infos[species]
		if(!length(I.vars["parents"]) || !I.vars["harvestable"])
			continue
		tried++
		var/list/chain = call("/proc/bot_mutation_chain")(species, have)
		var/valid = length(chain) && !isnull(have[chain[1]]) && chain[length(chain)] == species
		for(var/i in 1 to length(chain) - 1)
			var/datum/P = infos[chain[i]]
			if(!(chain[i + 1] in P.vars["children"]))
				valid = FALSE
		if(valid)
			right++
			longest = max(longest, length(chain) - 1)
			by_hops["[length(chain) - 1]"] = (by_hops["[length(chain) - 1]"] || 0) + 1
		else
			lost += I.vars["plantname"]
	var/list/hops = list()
	for(var/h in by_hops)
		hops += "[h] hop\s: [by_hops[h]]"
	report("mutation chains", tried, right, "[english_list(hops)]; no way: [english_list(lost)]")
	if(right < tried * 0.75)
		fail_reason = "only [right] of [tried] mutant species can be reached"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bm2/sweep/species_projects
	name = "bm2 botany sweep: the botanist's first step for every mutant species"
	desc = "For each mutant species a project is started and the botanist is asked what it does first, with only a MegaSeed Servitor to go on: it should buy the chain's first species off the shelf (or hack the vendor for it if it's contraband)."
	layout = list(
		"#######",
		"#B..M.#",
		"#######")
	time_limit = 120 SECONDS

/datum/bot_scenario/botany/bm2/sweep/species_projects/botany_check()
	if(!hascall(brain, "species_recipe"))
		fail_reason = "no projects out of the mutation graph"
		return BOT_GYM_FAIL
	var/list/infos = call("/proc/bot_seed_infos")()
	var/list/have = call(brain, "mutation_sources")()
	var/tried = 0
	var/right = 0
	var/list/wrong = list()
	for(var/species in infos)
		var/datum/I = infos[species]
		if(!length(I.vars["parents"]) || !I.vars["harvestable"])
			continue
		var/list/chain = call("/proc/bot_mutation_chain")(species, have)
		if(!length(chain))
			continue
		tried++
		var/datum/botany_recipe/R = call(brain, "species_recipe")(species)
		brain.botany_project = new /datum/botany_project(R)
		var/datum/bot_goal/G = brain.botany_project_next_goal()
		var/ok = FALSE
		if(G)
			if(istype(G, /datum/bot_goal/botany_project_errand/buy_project_seeds))
				var/datum/bot_goal/botany_project_errand/buy_project_seeds/B = G
				ok = B.species == chain[1]
			else if(istype(G, /datum/bot_goal/botany_project_errand/hack_seed_vendor))
				ok = have[chain[1]] > 1
		if(ok)
			right++
		else
			wrong += "[I.vars["plantname"]] ([G ? G.type : "nothing"])"
		brain.botany_project = null
	report("first step of a mutation project", tried, right, length(wrong) ? "wrong: [english_list(wrong)]" : null)
	if(right < tried)
		fail_reason = "[tried - right] of [tried] projects started wrong: [english_list(wrong)]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
