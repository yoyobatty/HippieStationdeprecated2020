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

/// A copy of the arena's trays.
/datum/bot_scenario/botany/bm2/proc/tray_list()
	. = list()
	for(var/obj/machinery/hydroponics/H in placed["H"])
		. += H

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
	desc = "Three trays of wheat on E-Z-Nutrient (every harvest mutates the seed), a plant analyzer to read each tray before it's harvested, the best tray's produce through the seed extractor and its seeds back into every tray. Three generations later the line's best potency is above where it began, and the stock it keeps is the best of what it saw."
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
	begin_line(/obj/item/seeds/wheat, "potency", 3, 4)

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
	if(gens < 3 || isnull(best))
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
		L.vars["trays"] = tray_list()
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

/datum/bot_scenario/botany/bm2/sweep/post_spawn()
	..()
	if("next_breeding_time" in brain.vars)
		brain.vars["next_breeding_time"] = world.time + 2 HOURS

/datum/bot_scenario/botany/bm2/sweep/issue_goal()
	return //a sweep drives the botanist itself, from botany_check()

/// What a sweep over genes works with: every gene of one kind that the game's seeds carry, "trait" or "reagent".
/datum/bot_scenario/botany/bm2/sweep/proc/gene_list(kind, sample)
	var/list/donors = call("/proc/bot_gene_donors")()
	var/list/genes = list()
	for(var/gene in donors)
		var/weight = call("/proc/bot_gene_weight")(gene)
		if(!weight)
			continue
		if(kind == "trait" ? ispath(gene, /datum/plant_gene) : !ispath(gene, /datum/plant_gene))
			genes += gene
	if(sample && length(genes) > sample)
		genes = shuffle(genes)
		genes.Cut(sample + 1)
	return genes

/datum/bot_scenario/botany/bm2/sweep/crazy_recipes
	name = "bm2 botany sweep: a crazy plant recipe for every gene the game has"
	desc = "For every trait gene and a sample of reagent genes, the botanist is made to build a crazy-plant recipe around it, then asked what it would do first: it has to be a recipe with that gene, a donor that carries it, and a first step (buy or hack the donor chain's first species) that matches the cheapest way to the donor."
	layout = list(
		"#######",
		"#B..MQ#",
		"#######")
	time_limit = 150 SECONDS

/datum/bot_scenario/botany/bm2/sweep/crazy_recipes/post_spawn()
	..()
	pack(/obj/item/disk/plantgene)
	pack(/obj/item/disk/plantgene)

/datum/bot_scenario/botany/bm2/sweep/crazy_recipes/botany_check()
	if(!hascall(brain, "make_gene_recipe"))
		fail_reason = "no crazy plants: the botanist knows six hand-written recipes"
		return BOT_GYM_FAIL
	var/list/genes = gene_list("trait") + gene_list("reagent", 30)
	var/list/have = call(brain, "mutation_sources")()
	var/list/donors = call("/proc/bot_gene_donors")()
	var/tried = 0
	var/right = 0
	var/list/wrong = list()
	var/list/out_of_reach = list()
	for(var/gene in genes)
		var/name = call("/proc/bot_gene_name")(gene)
		var/reachable = FALSE
		for(var/donor_species in donors[gene])
			var/list/way = call("/proc/bot_mutation_chain")(donor_species, have)
			if(length(way) && call("/proc/bot_mutation_chain_cost")(way, have) <= 24)
				reachable = TRUE
		if(!reachable)
			out_of_reach += name //only lavaland and the like carry it: nobody can plan a way to it
			continue
		tried++
		var/datum/botany_recipe/R
		for(var/base in list(/obj/item/seeds/wheat, /obj/item/seeds/watermelon, /obj/item/seeds/potato, /obj/item/seeds/tomato)) //a base that takes it
			R = call(brain, "make_gene_recipe")(base, 1, gene)
			if(R)
				break
		if(!R || length(R.genes) != 1 || R.genes[1][1] != gene)
			wrong += "[name] (no recipe)"
			continue
		var/donor = R.genes[1][2]
		var/list/chain = call("/proc/bot_mutation_chain")(donor, have)
		brain.botany_project = new /datum/botany_project(R)
		var/datum/bot_goal/G = brain.botany_project_next_goal()
		var/ok = FALSE
		if(G && istype(G, /datum/bot_goal/botany_project_errand/buy_project_seeds))
			var/datum/bot_goal/botany_project_errand/buy_project_seeds/B = G
			ok = length(chain) && B.species == chain[1]
		else if(G && istype(G, /datum/bot_goal/botany_project_errand/hack_seed_vendor))
			ok = length(chain) && have[chain[1]] > 1
		if(ok)
			right++
		else
			wrong += "[name] ([G ? G.type : "nothing"])"
		brain.botany_project = null
	report("crazy plant recipes", tried, right, "[length(wrong) ? "wrong: [english_list(wrong)]; " : ""]no donor in reach for [english_list(out_of_reach)]")
	if(right < tried)
		fail_reason = "[tried - right] of [tried] genes didn't get a recipe: [english_list(wrong)]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Splices each gene of a list into a seed with the DNA manipulator, the way a project does: extract it from a donor onto a disk, put the
/// disk's gene into a base seed.
/datum/bot_scenario/botany/bm2/sweep/splice
	layout = list(
		"#########",
		"#B..Q...#",
		"#########")
	time_limit = 540 SECONDS
	var/gene_kind = "trait"
	var/sample = 0
	var/list/genes
	var/at = 0
	var/stage = "start"
	var/stage_since = 0
	var/tried = 0
	var/right = 0
	var/list/wrong = list()
	var/gene
	var/donor_species
	var/datum/botany_recipe/recipe

/datum/bot_scenario/botany/bm2/sweep/splice/proc/clean_up()
	var/obj/machinery/plantgenes/M = first_placed("Q")
	if(M)
		if(M.seed)
			qdel(M.seed)
			M.seed = null
		if(M.disk)
			qdel(M.disk)
			M.disk = null
		M.update_genes()
		M.update_icon()
	for(var/obj/item/I in bot.GetAllContents())
		if(istype(I, /obj/item/seeds) || istype(I, /obj/item/disk/plantgene))
			qdel(I)
	for(var/obj/item/I in range(1, bot))
		if(istype(I, /obj/item/seeds) || istype(I, /obj/item/disk/plantgene))
			qdel(I)

/datum/bot_scenario/botany/bm2/sweep/splice/botany_check()
	if(!hascall(brain, "mutation_sources"))
		fail_reason = "no gene pool: the botanist knows what six recipes say"
		return BOT_GYM_FAIL
	if(!genes)
		genes = gene_list(gene_kind, sample)
		log_line("sweeping [length(genes)] [gene_kind] genes")
	var/obj/machinery/plantgenes/M = first_placed("Q")
	switch(stage)
		if("start")
			if(at >= length(genes))
				report("splicing [gene_kind] genes", tried, right, length(wrong) ? "wrong: [english_list(wrong)]" : null)
				if(right < tried * 0.9)
					fail_reason = "[tried - right] of [tried] genes didn't splice: [english_list(wrong)]"
					return BOT_GYM_FAIL
				return BOT_GYM_PASS
			clean_up()
			gene = genes[++at]
			var/list/donors = call("/proc/bot_gene_donors")()
			donor_species = pick(donors[gene])
			var/obj/item/seeds/base = new /obj/item/seeds/wheat
			var/obj/item/seeds/donor = new donor_species
			var/datum/plant_gene/probe = call("/proc/bot_new_gene")(gene, 0.1)
			if(!probe.can_add(base))
				qdel(probe)
				qdel(base)
				qdel(donor)
				return BOT_GYM_PENDING //wheat cannot take it: not tried
			qdel(probe)
			donor.forceMove(bot.back) //into the pack, the way what it was handed would be: not a worn item the scenario put on it mid-run
			base.forceMove(bot.back)
			var/obj/item/disk/plantgene/blank = new
			blank.forceMove(bot.back)
			recipe = new /datum/botany_recipe
			recipe.name = "[call("/proc/bot_gene_name")(gene)] wheat"
			recipe.base = /obj/item/seeds/wheat
			recipe.genes = list(list(gene, donor_species))
			tried++
			brain.assign_goal(new /datum/bot_goal/botany_project_errand/extract_gene(M, donor, gene))
			stage = "extract"
			stage_since = world.time
		if("extract")
			if(brain.current_goal && world.time < stage_since + 40 SECONDS)
				return BOT_GYM_PENDING
			if(brain.current_goal)
				brain.give_up_goal()
			var/has_disk = FALSE
			for(var/obj/item/disk/plantgene/D in bot.GetAllContents())
				if(bot_disk_holds(D, gene))
					has_disk = TRUE
			if(!has_disk)
				wrong += "[call("/proc/bot_gene_name")(gene)] (extract)"
				stage = "start"
				return BOT_GYM_PENDING
			var/obj/item/seeds/base
			for(var/obj/item/seeds/S in bot.GetAllContents())
				if(S.type == /obj/item/seeds/wheat)
					base = S
			if(!base)
				wrong += "[call("/proc/bot_gene_name")(gene)] (no base)"
				stage = "start"
				return BOT_GYM_PENDING
			brain.assign_goal(new /datum/bot_goal/botany_project_errand/splice_seed(M, base, recipe))
			stage = "splice"
			stage_since = world.time
		if("splice")
			if(brain.current_goal && world.time < stage_since + 40 SECONDS)
				return BOT_GYM_PENDING
			if(brain.current_goal)
				brain.give_up_goal()
			var/ok = FALSE
			for(var/obj/item/seeds/S in bot.GetAllContents())
				if(S.type == /obj/item/seeds/wheat && bot_seed_has_gene(S, gene))
					ok = TRUE
			if(ok)
				right++
			else
				wrong += "[call("/proc/bot_gene_name")(gene)] (splice)"
			stage = "start"
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/bm2/sweep/splice/traits
	name = "bm2 botany sweep: splicing every trait gene the game has"
	desc = "Each trait gene (glow, slippery skin, bluespace, liquid contents, densified chemicals, and the rest) taken out of a donor seed that carries it onto a disk and spliced into a wheat seed with the DNA manipulator, one after another."
	gene_kind = "trait"

/datum/bot_scenario/botany/bm2/sweep/splice/reagents
	name = "bm2 botany sweep: splicing a sample of reagent genes"
	desc = "The same for thirty of the reagent genes the game's seeds carry, picked at random."
	gene_kind = "reagent"
	sample = 30
	time_limit = 560 SECONDS

// ---------------------------------------------------------------------------------------------
// Projects out of the game's own lists, run for real
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/botany/bm2/project
	time_limit = 240 SECONDS
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..H.....#",
		"#.............#",
		"#.M..Z..K.t.u.#",
		"#.N..Q........#",
		"###############")
	/// What the project is made of: set in post_spawn(), which asks the botanist for it by name.
	var/datum/botany_recipe/recipe

/datum/bot_scenario/botany/bm2/project/setup()
	..()
	for(var/obj/machinery/vending/V in placed["M"]) //a shelf with a few more than three packets of each: a mutation that comes up with no yield costs a second try
		for(var/datum/data/vending_product/R in V.product_records + V.hidden_records)
			R.amount = 9

/datum/bot_scenario/botany/bm2/project/post_spawn()
	..()
	brain.next_botany_project_time = 0
	recipe = make_recipe()
	if(!recipe)
		return
	brain.botany_project = new /datum/botany_project(recipe)
	brain.next_botany_check_time = world.time

/datum/bot_scenario/botany/bm2/project/proc/make_recipe()
	return null

/// The produce of the project's species the bot has, or has left on the counter, whose seed has what it should.
/datum/bot_scenario/botany/bm2/project/proc/made_items(species)
	. = list()
	for(var/obj/item/reagent_containers/food/snacks/grown/G in bot.GetAllContents())
		if(G.seed && G.seed.type == species)
			. += G
	var/obj/structure/table/T = first_placed("t")
	if(T)
		for(var/obj/item/reagent_containers/food/snacks/grown/G in T.loc)
			if(G.seed && G.seed.type == species)
				. += G

/datum/bot_scenario/botany/bm2/project/mutate_oats
	name = "bm2 botany: mutates oats, a species the hand-written list did not have"
	desc = "A project made from the game's mutation graph: oats come from wheat (its mutatelist), wheat is on the MegaSeed's shelf. Buy wheat, plant two mutation trays, feed Left 4 Zed, pour 50u of unstable mutagen, dig out whatever it turned into by mistake (meat wheat), lock the oats with Robust Harvest, harvest them and leave some on the counter."
	time_limit = 400 SECONDS

/datum/bot_scenario/botany/bm2/project/mutate_oats/make_recipe()
	if(!hascall(brain, "species_recipe"))
		return null
	return call(brain, "species_recipe")(/obj/item/seeds/wheat/oat)

/datum/bot_scenario/botany/bm2/project/mutate_oats/post_spawn()
	..()
	pack(/obj/item/shovel/spade)
	var/obj/item/reagent_containers/glass/beaker/bluespace/B = new(bot)
	B.reagents.add_reagent(/datum/reagent/toxin/mutagen, 300) //wheat goes to oats or meat wheat, one time in two: six tries is a long way past bad luck
	bot.equip_to_slot_or_del(B, ITEM_SLOT_BACKPACK)

/datum/bot_scenario/botany/bm2/project/mutate_oats/botany_check()
	if(!recipe)
		fail_reason = "no projects out of the mutation graph: the botanist knows five hand-written species"
		return BOT_GYM_FAIL
	if(length(made_items(/obj/item/seeds/wheat/oat) - list()))
		var/obj/structure/table/T = first_placed("t")
		for(var/obj/item/reagent_containers/food/snacks/grown/G in T.loc)
			if(G.seed && G.seed.type == /obj/item/seeds/wheat/oat)
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/bm2/project/crazy_melons
	name = "bm2 botany: grows a slippery watermelon out of the gene pool"
	desc = "A project made from the game's gene pool: the botanist builds a recipe for watermelons with the slippery skin gene (the donor is whatever species carries it, bananas here), buys both off the MegaSeed, takes the gene out of the bananas onto a disk with the DNA manipulator, splices it into the watermelon, plants it, harvests, and leaves some on the counter."
	time_limit = 420 SECONDS

/datum/bot_scenario/botany/bm2/project/crazy_melons/make_recipe()
	if(!hascall(brain, "make_gene_recipe"))
		return null
	return call(brain, "make_gene_recipe")(/obj/item/seeds/watermelon, 1, /datum/plant_gene/trait/slip)

/datum/bot_scenario/botany/bm2/project/crazy_melons/post_spawn()
	..()
	pack(/obj/item/disk/plantgene)
	pack(/obj/item/disk/plantgene)

/datum/bot_scenario/botany/bm2/project/crazy_melons/botany_check()
	if(!recipe)
		fail_reason = "no crazy plants out of the gene pool"
		return BOT_GYM_FAIL
	var/obj/structure/table/T = first_placed("t")
	for(var/obj/item/reagent_containers/food/snacks/grown/G in T.loc)
		if(G.seed && G.seed.type == /obj/item/seeds/watermelon && bot_seed_has_gene(G.seed, /datum/plant_gene/trait/slip))
			log_line("SWEEP crazy plant: [recipe.name] grown and on the counter")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/bm2/sweep/planner_cost
	name = "bm2 botany sweep: what the planner costs"
	desc = "A measure, not a test: how long the planner takes for one chain, for picking a project, for a crazy plant recipe, and what a project's seed reservation costs per call (the tray round asks for it for every seed it looks at). It passes if none is dear enough to hitch a server tick."
	layout = list(
		"#######",
		"#B..M.#",
		"#######")

/datum/bot_scenario/botany/bm2/sweep/planner_cost/botany_check()
	if(!hascall(brain, "mutation_sources"))
		fail_reason = "no planner"
		return BOT_GYM_FAIL
	var/started = world.tick_usage
	var/list/infos = call("/proc/bot_seed_infos")() //the first call builds it
	var/build = ms_since(started)
	call("/proc/bot_gene_donors")()
	var/list/have = call(brain, "mutation_sources")()
	var/n = 0
	started = world.tick_usage
	for(var/i in 1 to 40)
		for(var/species in infos)
			var/datum/I = infos[species]
			if(length(I.vars["parents"]))
				call("/proc/bot_mutation_chain")(species, have)
				n++
				break
	var/chain_ms = ms_since(started) / max(n, 1)
	started = world.tick_usage
	var/picks = 12
	for(var/i in 1 to picks)
		call(brain, "pick_generated_recipe")(TRUE)
	var/pick_ms = ms_since(started) / picks
	var/recipe_ms = 0
	if(hascall(brain, "make_gene_recipe"))
		started = world.tick_usage
		for(var/i in 1 to picks)
			call(brain, "make_gene_recipe")(/obj/item/seeds/watermelon, 2)
		recipe_ms = ms_since(started) / picks
	// What the tray round pays: a project's reserved species, asked for once per seed looked at.
	var/datum/botany_recipe/R = call(brain, "species_recipe")(/obj/item/seeds/wheat/oat)
	started = world.tick_usage
	for(var/i in 1 to 50)
		R.species_needed()
	var/needed_ms = ms_since(started) / 50
	report("planner cost", 4, 4, "first build of the seed list [round(build, 1)] ms, one chain [round(chain_ms, 0.1)] ms, picking a project [round(pick_ms, 0.1)] ms, a crazy recipe [round(recipe_ms, 0.1)] ms, a reserved-species check [round(needed_ms, 0.1)] ms")
	if(pick_ms > 40 || recipe_ms > 40 || needed_ms > 5)
		fail_reason = "too dear: picking a project [round(pick_ms, 0.1)] ms, a crazy recipe [round(recipe_ms, 0.1)] ms, a reserved-species check [round(needed_ms, 0.1)] ms"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Milliseconds of server time since `then` (a world.tick_usage reading in this same tick): a proc doesn't yield, so the reading can run past 100.
/datum/bot_scenario/botany/bm2/sweep/planner_cost/proc/ms_since(then)
	return (world.tick_usage - then) / 100 * world.tick_lag * 100

// ---------------------------------------------------------------------------------------------
// Botanists who are not mad scientists
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/botany/bm2/farmer_line
	name = "bm2 botany: a farmer breeds a kitchen crop on its own"
	desc = "An ordinary botanist, no project, four trays and a MegaSeed Servitor. Once the bay is going it picks a kitchen crop and starts a line on a couple of trays (nobody told it to), runs a generation with the plant analyzer, and the other trays keep growing ordinary crops for the kitchen."
	layout = list(
		"################",
		"#B.............#",
		"#.H..H..H..H...#",
		"#..............#",
		"#.M..Z..K.t.u..#",
		"#.N..R.........#",
		"################")
	time_limit = 420 SECONDS
	var/had_ordinary = FALSE

/datum/bot_scenario/botany/bm2/farmer_line/post_spawn()
	..()
	brain.botany_temperament = "farmer"
	brain.next_botany_project_time = world.time + 2 HOURS

/datum/bot_scenario/botany/bm2/farmer_line/botany_check()
	if(!("botany_line" in brain.vars))
		fail_reason = "no breeding: a botanist plants, waters and harvests, and that is all"
		return BOT_GYM_FAIL
	var/datum/L = the_line()
	if(!L)
		return BOT_GYM_PENDING
	for(var/obj/machinery/hydroponics/H in placed["H"])
		if(H.myseed && !(H in L.vars["trays"]))
			had_ordinary = TRUE //a tray for the kitchen has been planted at some point
	if(L.vars["generation"] < 1)
		return BOT_GYM_PENDING
	if(!had_ordinary)
		if(L.vars["generation"] >= 2)
			fail_reason = "all the trays went to the line: nothing for the kitchen"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	log_line("SWEEP farmer line: [L.vars["plantname"]] for [L.vars["stat"]] on [length(L.vars["trays"])] of [length(placed["H"])] trays, generation [L.vars["generation"]], the rest ordinary crops")
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bm2/hand_out
	name = "bm2 botany: hands a prize crop to somebody close by"
	desc = "A botanist with a potato bred up to potency 70 in its bag and a crewman five tiles away who has done nothing to it. It walks over, says something, and sets one down for them."
	layout = list(
		"#############",
		"#B....y.....#",
		"#############")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/crew

/datum/bot_scenario/botany/bm2/hand_out/post_spawn()
	..()
	var/obj/item/seeds/potato/S = new
	S.set_potency(70)
	var/obj/item/reagent_containers/food/snacks/grown/potato/G = new(bot, S)
	bot.equip_to_slot_or_del(G, ITEM_SLOT_BACKPACK)
	crew = stand_in(first_marker("y"), "Pat Crew") //close enough to see, and it has to walk to them

/datum/bot_scenario/botany/bm2/hand_out/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/hand_out_produce"))
	if(!D)
		return //no such duty: botanists don't hand anything out
	if(D.try_start(brain))
		goal_attempts++
		log_line("[D.name]: started")

/datum/bot_scenario/botany/bm2/hand_out/botany_check()
	if(!bot_duty_of(text2path("/datum/bot_duty/hand_out_produce")))
		fail_reason = "no handing out: a botanist's prize crops stay in its bag"
		return BOT_GYM_FAIL
	for(var/obj/item/reagent_containers/food/snacks/grown/potato/G in range(1, crew))
		if(!(G in bot.GetAllContents()))
			log_line("SWEEP handing out: [G] set down by [crew]")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Chems for the line
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/botany/bm2/line_chems
	desc = ""
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..t.....#",
		"#.............#",
		"#.N..Z..K..u..#",
		"###############")
	time_limit = 200 SECONDS
	time_lapse = 100000 //frozen: nothing grows or mutates while this is measured, only the pour can change a stat
	var/stat = "potency"

/datum/bot_scenario/botany/bm2/line_chems/setup()
	..()
	for(var/obj/machinery/hydroponics/H in placed["H"])
		plant(H, /obj/item/seeds/wheat)
		H.myseed.set_potency(10)
		H.myseed.set_yield(4)
		H.age = 1

/datum/bot_scenario/botany/bm2/line_chems/post_spawn()
	..()
	pack(/obj/item/plant_analyzer)
	pack(/obj/item/storage/bag/plants)
	var/datum/L = begin_line(/obj/item/seeds/wheat, stat, 2, 3)
	if(L)
		L.vars["trays"] = tray_list()
		L.vars["generation"] = 0

/datum/bot_scenario/botany/bm2/line_chems/saltpetre
	name = "bm2 botany: pours Chemistry's saltpetre on a potency line"
	desc = "Two young wheat trays in a potency line at potency 10, and a beaker of 60u saltpetre that Chemistry left on the Hydroponics counter. It picks the beaker up and pours 20u on each tray: saltpetre adds one potency for every two units, so the seeds in both are at 20."

/datum/bot_scenario/botany/bm2/line_chems/saltpetre/setup()
	..()
	var/obj/structure/table/T = first_placed("t")
	var/obj/item/reagent_containers/glass/beaker/B = new(T.loc)
	B.reagents.add_reagent(/datum/reagent/saltpetre, 60)

/datum/bot_scenario/botany/bm2/line_chems/saltpetre/botany_check()
	if(!("botany_line" in brain.vars))
		fail_reason = "no breeding line: botanists don't breed"
		return BOT_GYM_FAIL
	var/boosted = 0
	for(var/obj/machinery/hydroponics/H in placed["H"])
		if(H.myseed && H.myseed.potency >= 20)
			boosted++
	if(boosted < 2)
		return BOT_GYM_PENDING
	log_line("SWEEP chems: saltpetre took both trays' potency from 10 to 20")
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bm2/line_chems/diethylamine
	name = "bm2 botany: pours Chemistry's diethylamine on a yield line"
	desc = "Two young wheat trays in a yield line at yield 4 (frozen, so only the pour can change them), and a beaker of 100u diethylamine that Chemistry left on the Hydroponics counter. It picks it up and pours 50u on each tray: diethylamine adds one yield for every 50u in one pour (the NutriMax's 30u bottles round down to nothing), so both seeds are at 5."
	stat = "yield"

/datum/bot_scenario/botany/bm2/line_chems/diethylamine/setup()
	..()
	var/obj/structure/table/T = first_placed("t")
	var/obj/item/reagent_containers/glass/beaker/large/B = new(T.loc)
	B.reagents.add_reagent(/datum/reagent/diethylamine, 100)

/datum/bot_scenario/botany/bm2/line_chems/diethylamine/botany_check()
	if(!("botany_line" in brain.vars))
		fail_reason = "no breeding line: botanists don't breed"
		return BOT_GYM_FAIL
	var/boosted = 0
	for(var/obj/machinery/hydroponics/H in placed["H"])
		if(H.myseed && H.myseed.yield >= 5)
			boosted++
	if(boosted < 2)
		return BOT_GYM_PENDING
	log_line("SWEEP chems: diethylamine took both trays' yield from 4 to 5")
	return BOT_GYM_PASS

/// The brew a line asks Chemistry for, mixed the way the chemist would put it in a beaker, in a beaker: it has to come out as saltpetre
/// (the game's own reaction decides). Whether the chemist then makes and delivers it is Chemistry's order mechanism (bot_collabs.dm), run by
/// the "collab: Botany's mutagen" scenarios for any label on its brew list.
/datum/bot_scenario/botany/bm2/sweep/saltpetre_brew
	name = "bm2 botany sweep: the saltpetre brew a line orders comes out as saltpetre"
	desc = "The brew a line adds to the chemist's list is put in a 100u beaker as written, and the game's reactions decide what comes out: at least 50u of saltpetre."
	layout = list(
		"#####",
		"#B..#",
		"#####")
	time_limit = 20 SECONDS

/datum/bot_scenario/botany/bm2/sweep/saltpetre_brew/botany_check()
	if(!ispath(text2path("/datum/botany_line")))
		fail_reason = "no saltpetre brew: lines don't ask Chemistry for anything"
		return BOT_GYM_FAIL
	call("/proc/bot_register_botany_brews")()
	var/list/brews = GLOB.vars["bot_brews"]
	var/list/brew
	for(var/list/B in brews)
		if(B["label"] == "saltpetre")
			brew = B
	if(!brew)
		fail_reason = "the brew is not on the chemist's list"
		return BOT_GYM_FAIL
	var/obj/item/reagent_containers/glass/beaker/large/B = new
	for(var/list/stage in brew["stages"])
		if(stage[1] == "add")
			var/list/amounts = stage[2]
			for(var/reagent in amounts)
				B.reagents.add_reagent(reagent, amounts[reagent])
	B.reagents.handle_reactions()
	var/made = B.reagents.get_reagent_amount(/datum/reagent/saltpetre)
	qdel(B)
	report("saltpetre brew", 1, made >= 50 ? 1 : 0, "[made]u of saltpetre from 100u of potassium, nitrogen and oxygen")
	if(made < 50)
		fail_reason = "only [made]u of saltpetre"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bm2/project/two_hops
	name = "bm2 botany: mutates bluespace tomatoes, two hops from the shelf"
	desc = "Tomatoes mutate into blue tomatoes (one in three, with blood and killer tomatoes the dead ends) and blue tomatoes into bluespace ones: no hand-written list knew the second hop. Buy tomatoes, get blue ones, lock them, take their seeds, mutate those, lock the bluespace ones, harvest, leave some on the counter."
	time_limit = 580 SECONDS

/datum/bot_scenario/botany/bm2/project/two_hops/make_recipe()
	if(!hascall(brain, "species_recipe"))
		return null
	return call(brain, "species_recipe")(/obj/item/seeds/tomato/blue/bluespace)

/datum/bot_scenario/botany/bm2/project/two_hops/post_spawn()
	..()
	pack(/obj/item/shovel/spade)
	for(var/i in 1 to 2) //a tomato mutates into a blue one one time in three, and every miss costs 50u: 600u is a few hops' worth of bad luck
		var/obj/item/reagent_containers/glass/beaker/bluespace/B = new(bot)
		B.reagents.add_reagent(/datum/reagent/toxin/mutagen, 300)
		bot.equip_to_slot_or_del(B, ITEM_SLOT_BACKPACK)

/datum/bot_scenario/botany/bm2/project/two_hops/botany_check()
	if(!recipe)
		fail_reason = "no projects out of the mutation graph: the botanist knows five hand-written species"
		return BOT_GYM_FAIL
	var/obj/structure/table/T = first_placed("t")
	for(var/obj/item/reagent_containers/food/snacks/grown/G in T.loc)
		if(G.seed && G.seed.type == /obj/item/seeds/tomato/blue/bluespace)
			log_line("SWEEP chain: bluespace tomatoes on the counter")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The station's MegaSeed has three packs of tomatoes; this one has one. The last pack is grown for its seed before any of it is mutated
/// (obtain_species_goal(), goals/botany_projects.dm). Mutated straight off it goes the wrong way two times in three, and the project was
/// dropped with nothing left to try again with (the night's eleventh full gym, 2026-12-10, with nine packs gone).
/datum/bot_scenario/botany/bm2/project/two_hops/one_pack
	name = "bm2 botany: bluespace tomatoes with one pack of tomatoes on the shelf, it grows that pack for seed first"
	desc = "As the bluespace tomatoes, with a single pack of tomato seeds on the MegaSeed. A tomato turns blue one time in three, and mutated straight off two times in three there's nothing left to try again with. It grows the pack out, takes the seeds off its tomatoes, and mutates those."

/datum/bot_scenario/botany/bm2/project/two_hops/one_pack/setup()
	..()
	for(var/obj/machinery/vending/V in placed["M"])
		for(var/datum/data/vending_product/R in V.product_records)
			if(R.product_path == /obj/item/seeds/tomato)
				R.amount = 1

/datum/bot_scenario/botany/bm2/project/two_hops/one_pack/botany_check()
	if(bot_transcript_said("Bluespace Tomato Plants abandoned"))
		fail_reason = "dropped the project with no tomatoes left to mutate"
		return BOT_GYM_FAIL
	return ..()

/// The bluespace tomatoes made, two in its hands, a third at its feet, and no room in its bag or pockets. To take the third it sets one down,
/// and that one was the next to be picked up: 73 swaps till the gym case ran out (full gym, 2026-12-10).
/datum/bot_scenario/botany/bm2/project/two_hops/hands_full
	name = "bm2 botany: bluespace tomatoes in both hands, another at its feet and no room in the bag, it doesn't swap them back and forth"
	desc = "As the bluespace tomatoes, with three made: two in its hands, one at its feet, the bag and pockets full. It may swap one for the one on the floor once, then gets on with showing them off, not setting one down and picking it up again."
	time_limit = 30 SECONDS
	kit_hands = list(/obj/item/reagent_containers/food/snacks/grown/tomato/blue/bluespace, /obj/item/reagent_containers/food/snacks/grown/tomato/blue/bluespace)
	kit_backpack = list(/obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/pen)

/datum/bot_scenario/botany/bm2/project/two_hops/hands_full/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)
	new /obj/item/reagent_containers/food/snacks/grown/tomato/blue/bluespace(get_turf(bot))

/datum/bot_scenario/botany/bm2/project/two_hops/hands_full/botany_check()
	if(!recipe)
		fail_reason = "no projects out of the mutation graph"
		return BOT_GYM_FAIL
	var/swaps = 0
	for(var/line in transcript)
		if(findtext(line, "setting the bluespace tomato down"))
			swaps++
	if(swaps >= 3)
		fail_reason = "set a bluespace tomato down [swaps] times to pick another up"
		return BOT_GYM_FAIL
	if(world.time >= start_time + 25 SECONDS)
		log_line("set a bluespace tomato down [swaps] times")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/bm2/sweep/picks_what_is_wanted
	name = "bm2 botany sweep: which crop a line goes for when Chemistry wants poppies or the fridge is short"
	desc = "A farmer picks a crop for a line again and again: with Chemistry asking for poppies it picks poppies most of the time. With the fridge stuffed with wheat it picks wheat less often, but only once it has looked at the fridge: from across the room, never having been beside it, it knows nothing of what is in it; and after it has walked away and the wheat has been taken out it still goes by what it last saw."
	layout = list(
		"#########",
		"#B..M.R.#",
		"#########")
	time_limit = 60 SECONDS

/datum/bot_scenario/botany/bm2/sweep/picks_what_is_wanted/proc/wheats(draws)
	. = 0
	for(var/i in 1 to draws)
		if(call(brain, "pick_line_species")() == /obj/item/seeds/wheat)
			.++

/datum/bot_scenario/botany/bm2/sweep/picks_what_is_wanted/botany_check()
	if(!hascall(brain, "pick_line_species"))
		fail_reason = "no choice of crop"
		return BOT_GYM_FAIL
	brain.botany_temperament = "farmer"
	var/poppies = 0
	var/trials = 60
	var/more = 1000 //a species is one in twenty, so the comparisons take more draws than the poppies do
	var/wheat_plain = wheats(more)
	GLOB.bot_poppies_wanted_at = world.time
	for(var/i in 1 to trials)
		if(call(brain, "pick_line_species")() == /obj/item/seeds/poppy)
			poppies++
	GLOB.bot_poppies_wanted_at = 0
	var/obj/machinery/smartfridge/F = first_placed("R")
	var/list/stuffing = list()
	for(var/i in 1 to 20)
		stuffing += new /obj/item/reagent_containers/food/snacks/grown/wheat(F)
	var/wheat_unseen = wheats(more) //across the room, never looked: it can't know
	var/can_look = hascall(brain, "look_at_fridge")
	var/wheat_seen = more
	var/wheat_remembered = more
	if(can_look)
		bot.forceMove(get_step(F, WEST)) //beside it
		call(brain, "look_at_fridge")()
		wheat_seen = wheats(more)
		bot.forceMove(first_marker("B")) //away again, and somebody has taken the wheat out
		for(var/obj/item/I in stuffing)
			qdel(I)
		wheat_remembered = wheats(more)
	report("choice of crop", 3, (poppies >= trials * 0.5) + (wheat_unseen >= wheat_plain * 0.6) + (wheat_seen < wheat_plain * 0.5 && wheat_remembered < wheat_plain * 0.5), "poppies picked [poppies] of [trials] when asked for; wheat [wheat_plain] of [more] with an empty fridge, [wheat_unseen] with twenty in a fridge it has not looked at, [wheat_seen] after a look, [wheat_remembered] once it was away and the wheat gone")
	if(poppies < trials * 0.5)
		fail_reason = "picked poppies [poppies] times of [trials] with Chemistry asking"
		return BOT_GYM_FAIL
	if(wheat_unseen < wheat_plain * 0.6)
		fail_reason = "picked wheat [wheat_unseen] times of [more] against [wheat_plain] when the fridge across the room had twenty in it: it read the fridge without being beside it"
		return BOT_GYM_FAIL
	if(wheat_seen >= wheat_plain * 0.5)
		fail_reason = "picked wheat [wheat_seen] times of [more] against [wheat_plain] after a look at a fridge stuffed with it"
		return BOT_GYM_FAIL
	if(wheat_remembered >= wheat_plain * 0.5)
		fail_reason = "forgot what it saw: wheat [wheat_remembered] of [more] against [wheat_plain] with the fridge out of sight"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bm2/breed_perennial
	name = "bm2 botany: breeds watermelons, which stay in the tray when harvested"
	desc = "A perennial crop: a harvest doesn't empty the tray, so after each pick of the best the stock is planted by digging the old vines out with a spade. Three generations later the line's overall score is above where watermelons start."
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..t.....#",
		"#.............#",
		"#.N..Z..K..u..#",
		"###############")
	time_limit = 520 SECONDS

/datum/bot_scenario/botany/bm2/breed_perennial/post_spawn()
	..()
	for(var/i in 1 to 3)
		pack(/obj/item/seeds/watermelon)
	pack(/obj/item/plant_analyzer)
	pack(/obj/item/shovel/spade)
	begin_line(/obj/item/seeds/watermelon, "bigger", 2, 3)

/datum/bot_scenario/botany/bm2/breed_perennial/botany_check()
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
	if(gens < 3 || isnull(best)) //what a generation's seeds are is a dice roll (E-Z-Nutrient mutates them): two generations failed some runs by chance
		return BOT_GYM_PENDING
	var/start = call(L, "score_of")(L.vars["start_stats"])
	if(best <= start)
		fail_reason = "[gens] generations and the best score is [best], where watermelons start at [start]"
		return BOT_GYM_FAIL
	log_line("SWEEP breeding a perennial: watermelons scored [start] -> [best] in [gens] generations")
	return BOT_GYM_PASS

/// Jude Marlowe (Bot Shift night7 run3): a harvest of tower-cap logs stayed on the floor by the trays with no room on the botanist for it, and
/// the selection left one tray after another out of the line, four give-ups in eight minutes.
/datum/bot_scenario/botany/bm2/lot_on_the_floor
	name = "bm2 botany: a line's harvest left on the floor by the trays is picked up and put through the extractor, not left out"
	desc = "A tower cap line with two trays read and harvested, their logs on the floor beside them and none on the botanist. It picks them up and makes its selection at the seed extractor."
	layout = list(
		"###########",
		"#B........#",
		"#.H...H...#",
		"#.........#",
		"#....Z....#",
		"###########")
	time_limit = 60 SECONDS
	var/datum/botany_line/line

/datum/bot_scenario/botany/bm2/lot_on_the_floor/post_spawn()
	..()
	pack(/obj/item/plant_analyzer)
	begin_line(/obj/item/seeds/tower, "potency", 2, 2)
	line = brain.botany_line
	if(!line)
		return
	line.trays = tray_list()
	var/potency = 30
	for(var/obj/machinery/hydroponics/H in line.trays)
		H.myseed = null
		var/list/lot = list()
		for(var/i in 1 to 4)
			lot += new /obj/item/grown/log(get_step(H, SOUTH))
		line.lots[H] = lot
		line.scans[H] = list("potency" = potency, "yield" = 4, "production" = 1, "endurance" = 50, "lifespan" = 25)
		potency += 10
	line.first_lot_at = world.time

/datum/bot_scenario/botany/bm2/lot_on_the_floor/botany_check()
	if(!line)
		fail_reason = "SETUP: no line"
		return BOT_GYM_FAIL
	for(var/l in transcript)
		if(findtext(l, "giving up on /datum/bot_goal/botany_project_errand/breed_select") || findtext(l, "leaving that tray out"))
			fail_reason = "left the harvest on the floor out of the selection"
			return BOT_GYM_FAIL
	if(line.generation >= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/bm2/show_off_line
	name = "bm2 botany: a finished line is put on the counter and announced"
	desc = "A one-generation line on wheat: the generation is picked from, the last crop goes in on Robust Harvest, is harvested and picked from, and the best of it is left on the Hydroponics counter with the radio told how far it came."
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..t.....#",
		"#.............#",
		"#.N..Z..K..u..#",
		"###############")
	time_limit = 400 SECONDS

/datum/bot_scenario/botany/bm2/show_off_line/post_spawn()
	..()
	for(var/i in 1 to 3)
		pack(/obj/item/seeds/wheat)
	pack(/obj/item/plant_analyzer)
	begin_line(/obj/item/seeds/wheat, "potency", 2, 1)

/datum/bot_scenario/botany/bm2/show_off_line/botany_check()
	if(!("botany_line" in brain.vars))
		fail_reason = "no breeding line: botanists don't breed"
		return BOT_GYM_FAIL
	var/datum/L = the_line()
	if(!L)
		if(world.time > start_time + 20 SECONDS)
			fail_reason = "never started a line"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	var/obj/structure/table/T = first_placed("t")
	var/on_counter = 0
	for(var/obj/item/reagent_containers/food/snacks/grown/wheat/G in T.loc)
		on_counter++
	if(!L.vars["shown_off"] || !on_counter)
		return BOT_GYM_PENDING
	log_line("SWEEP show-off: [on_counter] wheat on the counter after [L.vars["generation"]] generations")
	return BOT_GYM_PASS

/// The real thing, hop by hop: a sample of the game's own mutatelist entries, each tried on a tray the way the project does it (the botanist
/// pours 50u of unstable mutagen: hippie's applyChemicals() makes that a species change, and mutatespecie() picks one of the parent's mutatelist
/// at random), up to four tries each. A parent with n children comes out right about 1 - (1 - 1/n)^4 of the time, so what's measured is
/// whether the hop works at all, not luck.
/datum/bot_scenario/botany/bm2/sweep/mutation_hops
	name = "bm2 botany sweep: mutation hops, tried for real"
	desc = "Twenty of the game's mutatelist entries picked at random: the parent planted in a tray, 50u of unstable mutagen poured by the botanist, and the tray looked at; up to four tries each."
	layout = list(
		"#########",
		"#BH.....#",
		"#########")
	time_limit = 480 SECONDS
	time_lapse = 200
	var/list/pairs
	var/at = 0
	var/attempt = 0
	var/stage = "idle"
	var/stage_since = 0
	var/before = 0
	var/tried = 0
	var/right = 0
	var/list/wrong = list()
	var/obj/item/reagent_containers/glass/beaker/bluespace/vial

/datum/bot_scenario/botany/bm2/sweep/mutation_hops/post_spawn()
	..()
	vial = new(bot)
	vial.reagents.add_reagent(/datum/reagent/toxin/mutagen, 300)
	bot.equip_to_slot_or_del(vial, ITEM_SLOT_BACKPACK)

/datum/bot_scenario/botany/bm2/sweep/mutation_hops/proc/try_hop()
	var/obj/machinery/hydroponics/H = first_placed("H")
	var/list/pair = pairs[at]
	if(H.myseed)
		qdel(H.myseed)
		H.myseed = null
	plant(H, pair[1])
	H.dead = FALSE
	if(vial.reagents.get_reagent_amount(/datum/reagent/toxin/mutagen) < 60)
		vial.reagents.add_reagent(/datum/reagent/toxin/mutagen, 300)
	before = vial.reagents.get_reagent_amount(/datum/reagent/toxin/mutagen)
	attempt++
	stage = "pouring"
	stage_since = world.time
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pour_mutagen), vial, H)

/datum/bot_scenario/botany/bm2/sweep/mutation_hops/botany_check()
	if(!hascall(brain, "mutation_sources"))
		fail_reason = "no mutation graph to sample"
		return BOT_GYM_FAIL
	if(!pairs)
		pairs = list()
		var/list/infos = call("/proc/bot_seed_infos")()
		var/list/all = list()
		for(var/species in infos)
			var/datum/I = infos[species]
			if(!I.vars["harvestable"] || (species in GLOB.vars["bot_unsafe_species"]))
				continue
			for(var/child in I.vars["children"])
				if(infos[child] && !(child in GLOB.vars["bot_unsafe_species"]))
					all += list(list(species, child, length(I.vars["children"])))
		all = shuffle(all)
		for(var/i in 1 to min(20, length(all)))
			pairs += list(all[i])
		log_line("sampling [length(pairs)] of [length(all)] mutatelist entries")
	if(stage == "idle")
		if(at >= length(pairs))
			var/list/missed = list()
			for(var/m in wrong)
				missed += m
			report("mutation hops for real", tried, right, length(missed) ? "no luck in four tries: [english_list(missed)]" : null)
			if(right < tried * 0.7)
				fail_reason = "only [right] of [tried] hops came out"
				return BOT_GYM_FAIL
			return BOT_GYM_PASS
		at++
		attempt = 0
		tried++
		try_hop()
		return BOT_GYM_PENDING
	var/obj/machinery/hydroponics/H = first_placed("H")
	var/list/pair = pairs[at]
	var/poured = vial.reagents.get_reagent_amount(/datum/reagent/toxin/mutagen) < before
	if(poured && world.time >= brain.mid_click_until && H.myseed)
		if(H.myseed.type == pair[2])
			right++
			stage = "idle"
		else if(attempt >= 4)
			var/species_a = pair[1]
			var/species_b = pair[2]
			var/datum/seeds_a = new species_a
			var/datum/seeds_b = new species_b
			wrong += "[seeds_a.vars["plantname"]] to [seeds_b.vars["plantname"]] (one in [pair[3]])"
			qdel(seeds_a)
			qdel(seeds_b)
			stage = "idle"
		else
			try_hop()
	else if(world.time > stage_since + 25 SECONDS)
		wrong += "[pair[1]] (the pour never happened)"
		stage = "idle"
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A mutant that bears nothing
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/botany/bm2/zero_yield_line
	name = "bm2 botany: a ripe line plant that bears nothing gets diethylamine first"
	desc = "Two ripe wheat trays in a line: one at yield 4 and potency 15, one at potency 60 and yield 0, which would give 'You fail to harvest anything useful' and be gone. It reads the tray, puts 50u of diethylamine on it from the beaker it has, and the best seed it keeps is the potency-60 plant's."
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..K..u..#",
		"#.............#",
		"#.N..Z........#",
		"###############")
	time_limit = 200 SECONDS
	time_lapse = 200

/datum/bot_scenario/botany/bm2/zero_yield_line/setup()
	..()
	var/i = 0
	for(var/obj/machinery/hydroponics/H in placed["H"])
		plant(H, /obj/item/seeds/wheat)
		H.age = 10
		H.harvest = TRUE
		H.mutmod = 0
		if(++i == 1)
			H.myseed.set_potency(60)
			H.myseed.set_yield(0)
		H.update_icon()

/datum/bot_scenario/botany/bm2/zero_yield_line/post_spawn()
	..()
	pack(/obj/item/plant_analyzer)
	pack(/obj/item/storage/bag/plants)
	var/obj/item/reagent_containers/glass/beaker/large/B = new(bot)
	B.reagents.add_reagent(/datum/reagent/diethylamine, 60)
	bot.equip_to_slot_or_del(B, ITEM_SLOT_BACKPACK)
	var/datum/L = begin_line(/obj/item/seeds/wheat, "potency", 2, 3)
	if(L)
		L.vars["trays"] = tray_list()

/datum/bot_scenario/botany/bm2/zero_yield_line/botany_check()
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
	if(!length(stock))
		fail_reason = "no seeds kept: the potency-60 plant bore nothing"
		return BOT_GYM_FAIL
	//the one piece it bore gives a few seeds and the rest are made up from the next best: the best come first
	//planting takes a seed out of the stock, and under load the check can come after the potency-60 one is in a tray: look there too
	var/best = 0
	for(var/obj/item/seeds/S in stock)
		best = max(best, S.potency)
	for(var/obj/machinery/hydroponics/H in L.vars["trays"])
		if(H.myseed)
			best = max(best, H.myseed.potency)
	if(best != 60)
		fail_reason = "its best seed is potency [best]: the plant that bore nothing was left out"
		return BOT_GYM_FAIL
	log_line("SWEEP no-yield mutant: diethylamine, then a harvest, and its seeds are the stock")
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bm2/project/zero_yield_mutant
	name = "bm2 botany: a project's ripe mutant that bears nothing gets diethylamine first"
	desc = "The oat project's tray has turned into oats and is ripe, with a yield of 0: harvesting would give nothing and lose the species. The botanist reads it with the plant analyzer, pours diethylamine on it, and harvests oats."
	time_limit = 150 SECONDS
	time_lapse = 200

/datum/bot_scenario/botany/bm2/project/zero_yield_mutant/make_recipe()
	if(!hascall(brain, "species_recipe"))
		return null
	return call(brain, "species_recipe")(/obj/item/seeds/wheat/oat)

/datum/bot_scenario/botany/bm2/project/zero_yield_mutant/setup()
	..()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/wheat/oat)
	H.myseed.set_yield(0)
	H.age = 10
	H.harvest = TRUE
	H.mutmod = 0
	H.update_icon()

/datum/bot_scenario/botany/bm2/project/zero_yield_mutant/post_spawn()
	..()
	if(!recipe)
		return
	var/obj/machinery/hydroponics/H = first_placed("H")
	brain.botany_project.lab_trays[H] = /obj/item/seeds/wheat/oat
	pack(/obj/item/plant_analyzer)
	pack(/obj/item/storage/bag/plants)
	var/obj/item/reagent_containers/glass/beaker/large/B = new(bot)
	B.reagents.add_reagent(/datum/reagent/diethylamine, 60)
	bot.equip_to_slot_or_del(B, ITEM_SLOT_BACKPACK)

/datum/bot_scenario/botany/bm2/project/zero_yield_mutant/botany_check()
	if(!recipe)
		fail_reason = "no projects out of the mutation graph"
		return BOT_GYM_FAIL
	var/obj/machinery/hydroponics/H = first_placed("H")
	if(H.myseed)
		return BOT_GYM_PENDING
	for(var/obj/item/reagent_containers/food/snacks/grown/G in bot.GetAllContents() + range(2, bot))
		if(G.seed && G.seed.type == /obj/item/seeds/wheat/oat)
			log_line("SWEEP no-yield mutant: oats harvested after the diethylamine")
			return BOT_GYM_PASS
	fail_reason = "harvested the mutant and got nothing: the species is gone"
	return BOT_GYM_FAIL

/// Whatever project the botanist picks for itself out of the game's lists, run to the end: mad scientists pick one at random (70% a mutant
/// species or a crazy plant, 30% a written recipe), so each run is a different one. The bay has everything a real one has: the MegaSeed
/// (contraband behind its panel), the NutriMax, a DNA manipulator and disks, an extractor, a counter, a screwdriver and a multitool, and
/// 600u of mutagen (what Chemistry would have sent).
/datum/bot_scenario/botany/bm2/project/random_project
	name = "bm2 botany: a project the botanist picks for itself out of the game's lists, to the counter"
	desc = "The mad scientist picks its own project (a mutant species, a crazy plant or a written recipe) and carries it through: buys, hacks, mutates, extracts and splices what it needs, grows it, and leaves some on the counter."
	time_limit = 570 SECONDS
	var/logged_recipe = FALSE
	time_lapse = 40 //4 s a cycle, half the speed of the other scenarios: plants don't die of waiting while the bot is off hacking and splicing
	layout = list(
		"################",
		"#B.............#",
		"#.H..H..H..H...#",
		"#..............#",
		"#.M..Z..K.t.u..#",
		"#.N..Q..R......#",
		"################")

/datum/bot_scenario/botany/bm2/project/random_project/make_recipe()
	var/dice = rand(1, 1e7) //the server's own dice, put back after the pick: left at the fixed seed, every roll after it on the server was the same on every gym
	rand_seed(run_index * 7919) //a different project for each run number, the same one when it is run again, and chosen in this tick, before another scenario's rolls can change it
	. = brain.pick_botany_recipe()
	rand_seed(dice)

/datum/bot_scenario/botany/bm2/project/random_project/post_spawn()
	..()
	brain.next_botany_project_time = 0
	brain.next_botany_check_time = world.time
	pack(/obj/item/shovel/spade)
	pack(/obj/item/screwdriver)
	pack(/obj/item/multitool)
	for(var/i in 1 to 3)
		pack(/obj/item/disk/plantgene)
	for(var/i in 1 to 2)
		var/obj/item/reagent_containers/glass/beaker/bluespace/B = new(bot)
		B.reagents.add_reagent(/datum/reagent/toxin/mutagen, 300)
		bot.equip_to_slot_or_del(B, ITEM_SLOT_BACKPACK)

/datum/bot_scenario/botany/bm2/project/random_project/botany_check()
	var/datum/botany_project/P = brain.botany_project
	if(!recipe)
		fail_reason = "never started a project"
		return BOT_GYM_FAIL
	if(!logged_recipe)
		logged_recipe = TRUE
		log_line("SWEEP random project: [recipe.name] (base [recipe.base], [length(recipe.genes)] genes)")
	var/obj/structure/table/T = first_placed("t")
	for(var/obj/item/G in T.loc)
		if(!("seed" in G.vars)) //food, or a log or a bloom: both have the seed they grew from
			continue
		var/obj/item/seeds/sd = G.vars["seed"]
		if(sd && recipe.is_result(sd))
			log_line("SWEEP random project: [recipe.name] on the counter")
			return BOT_GYM_PASS
	if(!P && recipe)
		fail_reason = "gave up on [recipe.name]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/bm2/two_botanists
	name = "bm2 botany: a second botanist leaves a line's trays alone"
	desc = "Two ripe wheat trays that belong to the first botanist's line. A second botanist in the same bay is asked what the trays need and what it would claim for a lab tray of its own: it would not harvest, plant or clear them, nor claim one. (Before this, its round harvested a line's trays unscanned and planted kitchen seeds in the ones it had emptied.) The first still runs its generation."
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..K..u..#",
		"#.............#",
		"#.N..Z........#",
		"###############")
	time_limit = 150 SECONDS
	time_lapse = 200
	var/mob/living/carbon/human/other

/datum/bot_scenario/botany/bm2/two_botanists/setup()
	..()
	for(var/obj/machinery/hydroponics/H in placed["H"])
		plant(H, /obj/item/seeds/wheat)
		H.age = 10
		H.harvest = TRUE
		H.mutmod = 0
		H.update_icon()

/datum/bot_scenario/botany/bm2/two_botanists/post_spawn()
	..()
	pack(/obj/item/plant_analyzer)
	pack(/obj/item/storage/bag/plants)
	var/datum/L = begin_line(/obj/item/seeds/wheat, "potency", 2, 3)
	if(L)
		L.vars["trays"] = tray_list()
		for(var/obj/machinery/hydroponics/H in placed["H"])
			call(brain, "reserve_tray")(H)
	other = second_bot(get_step(first_marker("B"), SOUTH), "Other Botanist")
	other.mind.assigned_role = "Botanist"

/datum/bot_scenario/botany/bm2/two_botanists/botany_check()
	if(!hascall(brain, "reserve_tray"))
		fail_reason = "botanists share the bay's trays without a thought: one's tray round harvests another's line"
		return BOT_GYM_FAIL
	var/datum/bot_brain/theirs = other.bot_brain
	for(var/obj/machinery/hydroponics/H in placed["H"])
		var/list/needs = theirs.tray_needs(H)
		if(("harvest" in needs) || ("plant" in needs) || ("clear" in needs))
			fail_reason = "the second botanist would [english_list(needs)] the first one's line tray"
			return BOT_GYM_FAIL
	if(theirs.claim_lab_tray())
		fail_reason = "the second botanist would claim one of the first one's line trays for a project of its own"
		return BOT_GYM_FAIL
	var/datum/L = the_line()
	if(L && L.vars["generation"] >= 1)
		log_line("SWEEP two botanists: the line went through its generation, the other botanist's round left its trays alone")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Crops that are not food: logs, cotton, blooms (/obj/item/grown)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/botany/bm2/harvest_logs
	name = "bm2 botany: harvests steel caps, which come out as logs on the floor, into the bag"
	desc = "A ripe tray of steel caps and a plant bag. The bag's harvest takes the food on the tile and leaves the logs on the floor; the botanist picks each log up and puts it away, and none are left at its feet."
	layout = list(
		"###########",
		"#B..H.....#",
		"###########")
	time_limit = 60 SECONDS
	time_lapse = 200

/datum/bot_scenario/botany/bm2/harvest_logs/setup()
	..()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/tower/steel)
	H.age = 30
	H.harvest = TRUE
	H.myseed.set_yield(4)
	H.update_icon()

/datum/bot_scenario/botany/bm2/harvest_logs/post_spawn()
	..()
	pack(/obj/item/storage/bag/plants)

/datum/bot_scenario/botany/bm2/harvest_logs/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	if(H.myseed)
		return BOT_GYM_PENDING
	var/carried = 0
	for(var/obj/item/grown/log/steel/L in bot.GetAllContents())
		carried++
	var/loose = 0
	for(var/obj/item/grown/log/steel/L in range(2, bot))
		if(isturf(L.loc))
			loose++
	if(loose || carried < 4)
		if(world.time > start_time + 40 SECONDS)
			fail_reason = "[carried] steel logs on it and [loose] left on the floor"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	log_line("SWEEP logs: all [carried] steel logs picked up off the floor")
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bm2/project/steel_caps
	name = "bm2 botany: mutates steel caps, a species whose crop is a log"
	desc = "Tower caps are on the MegaSeed's shelf and mutate into steel caps. Buy them, mutate them, lock the steel caps, harvest the logs off the floor, put one through the seed extractor to have the species, and leave logs on the counter."
	time_limit = 400 SECONDS

/datum/bot_scenario/botany/bm2/project/steel_caps/make_recipe()
	if(!hascall(brain, "species_recipe"))
		return null
	return call(brain, "species_recipe")(/obj/item/seeds/tower/steel)

/datum/bot_scenario/botany/bm2/project/steel_caps/post_spawn()
	..()
	pack(/obj/item/shovel/spade)
	pack(/obj/item/storage/bag/plants)
	var/obj/item/reagent_containers/glass/beaker/bluespace/B = new(bot)
	B.reagents.add_reagent(/datum/reagent/toxin/mutagen, 300)
	bot.equip_to_slot_or_del(B, ITEM_SLOT_BACKPACK)

/datum/bot_scenario/botany/bm2/project/steel_caps/botany_check()
	if(!recipe)
		fail_reason = "no way to steel caps: the botanist leaves logs and blooms alone"
		return BOT_GYM_FAIL
	var/obj/structure/table/T = first_placed("t")
	for(var/obj/item/grown/log/steel/L in T.loc)
		log_line("SWEEP logs: steel logs on the counter")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/bm2/breed_sunflowers
	name = "bm2 botany: breeds sunflowers, whose crop is a bloom, not food"
	desc = "A potency line on sunflowers: the blooms are picked up off the floor, read, the best one's seeds taken out through the extractor, and three generations later the line's potency is above where it started."
	layout = list(
		"###############",
		"#B............#",
		"#.H..H..H.....#",
		"#.............#",
		"#.N..Z..K..u..#",
		"###############")
	time_limit = 400 SECONDS

/datum/bot_scenario/botany/bm2/breed_sunflowers/post_spawn()
	..()
	for(var/i in 1 to 3)
		pack(/obj/item/seeds/sunflower)
	pack(/obj/item/plant_analyzer)
	pack(/obj/item/storage/bag/plants)
	// Chemistry's beaker, as a station's chemist brings it: a generation that mutated to bear nothing (all three trays, in 2 of ~60 full
	// gyms) otherwise waits on an order nobody fills, the plants die of age and the line is lost with no seeds left (no seed vendor here).
	var/obj/item/reagent_containers/glass/beaker/bluespace/D = new(bot)
	D.reagents.add_reagent(/datum/reagent/diethylamine, 300)
	bot.equip_to_slot_or_del(D, ITEM_SLOT_BACKPACK)
	begin_line(/obj/item/seeds/sunflower, "potency", 3, 3)

/datum/bot_scenario/botany/bm2/breed_sunflowers/botany_check()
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
	if(gens < 3 || isnull(best))
		return BOT_GYM_PENDING
	// The test is the breeding. Whether a plant beats the start is the dice: a tray mutates its plant as it grows (potency up to 25 either
	// way, 50 one time in six, stopping at 0: hydroponics.dm nutrimentMutation()), and in 2 of the night's 37 full gyms none of the nine
	// plants of three generations beat the starting 10, the botanist doing each step right (night 2026-12-06).
	var/list/start = L.vars["start_stats"]
	log_line("SWEEP breeding blooms: potency [start["potency"]] -> [best] in [gens] generations[best <= start["potency"] ? " (no plant beat the start: the dice)" : ""]")
	return BOT_GYM_PASS

/// Each of the mutant species whose crop is not food, by run number: durathread, snap corn, moonflowers, novaflowers, bamboo, steel caps.
/datum/bot_scenario/botany/bm2/project/nonfood_species
	name = "bm2 botany: a species whose crop is a log, a bloom or cotton, from the shelf to the counter (run number picks it)"
	desc = "Durathread, snap corn, moonflowers, novaflowers, bamboo and steel caps, one per run number: the parent bought off the shelf, mutated with 50u of mutagen, the result locked and harvested (the crop picked up off the floor by hand), and one left on the counter."
	time_limit = 500 SECONDS
	var/species

/datum/bot_scenario/botany/bm2/project/nonfood_species/make_recipe()
	if(!hascall(brain, "species_recipe"))
		return null
	var/list/all = list(/obj/item/seeds/cotton/durathread, /obj/item/seeds/corn/snapcorn, /obj/item/seeds/sunflower/moonflower, /obj/item/seeds/sunflower/novaflower, /obj/item/seeds/bamboo, /obj/item/seeds/tower/steel)
	species = all[((run_index - 1) % length(all)) + 1]
	return call(brain, "species_recipe")(species)

/datum/bot_scenario/botany/bm2/project/nonfood_species/post_spawn()
	..()
	pack(/obj/item/shovel/spade)
	pack(/obj/item/storage/bag/plants)
	for(var/i in 1 to 2)
		var/obj/item/reagent_containers/glass/beaker/bluespace/B = new(bot)
		B.reagents.add_reagent(/datum/reagent/toxin/mutagen, 300)
		bot.equip_to_slot_or_del(B, ITEM_SLOT_BACKPACK)

/datum/bot_scenario/botany/bm2/project/nonfood_species/botany_check()
	if(!recipe)
		fail_reason = "no way to it: the botanist leaves logs, cotton and blooms alone"
		return BOT_GYM_FAIL
	var/obj/structure/table/T = first_placed("t")
	for(var/obj/item/I in T.loc)
		if(!("seed" in I.vars))
			continue
		var/obj/item/seeds/sd = I.vars["seed"]
		if(sd && sd.type == species)
			log_line("SWEEP non-food species: [recipe.name] on the counter")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING
