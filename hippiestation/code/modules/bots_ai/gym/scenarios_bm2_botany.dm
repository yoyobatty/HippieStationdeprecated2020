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
	B.reagents.add_reagent(/datum/reagent/toxin/mutagen, 150)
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
