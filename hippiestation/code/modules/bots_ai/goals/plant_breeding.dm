// Botany: breeding for potency, yield and speed, mutation chains and gene splicing for bigger, crazier plants.
// Bot content push 2026-11-28, area "botany" (branch bm2/botany). See the brief: ../bm2_brief.md
//
// Three things, all read from the game's own seeds rather than a list somebody wrote:
//
//  1. The mutation graph. Every seed type's mutatelist is an edge (hydroponics.dm mutatespecie() picks one of them at random), so how to
//     get a species is a cheapest-path question from what the MegaSeed Servitor sells (contraband behind its panel costs more) or the
//     bag already holds. The botany project (goals/botany_projects.dm) walks the chain a hop at a time: grow the parent in a lab tray on
//     Left 4 Zed with 50u of unstable mutagen (hippie's applyChemicals() makes that a sure species change), lock what comes out with
//     Robust Harvest, take its seeds, and go on to the next.
//  2. Selective breeding (/datum/botany_line). A few trays of one crop on E-Z-Nutrient (mutmod 1: every harvest the seed mutate()s, 80%,
//     or hardmutate()s, 15%), each scanned with the plant analyzer before it's harvested, the best tray's produce put through the seed
//     extractor, and its seeds go back into every tray. Generations of that raise potency, yield, production speed or endurance; the
//     last one goes in on Robust Harvest (no mutation, +30% yield) and the result is shown off. Farmers run a short line on a crop the
//     kitchen uses; mad scientists a longer one, and splice genes into what they bred.
//  3. Gene splicing. The traits and reagent genes of every seed (glow, slippery skin, bluespace, liquid contents, densified chemicals,
//     the reagent genes) are found by looking at what each species carries, and a "crazy plant" recipe is a base crop plus one to three
//     genes with the cheapest donor for each, spliced through the DNA manipulator's own pathway (botany_projects.dm).
//
// Entry points: try_botany_round() (tend_hydroponics.dm) asks try_breeding_round() when no tray is urgent and no project is on; the line's
// trays are looked after by the ordinary tray round (tray_needs(), care_for_tray()) with the line's own wants (wanted_mutmod(),
// line_boost_for(), line_scan()). hand_out_produce is a leisure duty (when the bot would stroll anyway) for what it grew that's worth giving.
//
// Chems come from the bay's own stock (the NutriMax: E-Z-Nutrient, Left 4 Zed, Robust Harvest, and diethylamine and ammonia behind its
// panel) or from Chemistry's counter on a request (GLOB.bot_chem_orders, bot_collabs.dm): unstable mutagen, saltpetre.

#define BOT_HOP_COST 2 //a mutation hop costs this much more than its chance of landing on the species wanted (one in the mutatelist's length)
#define BOT_LINE_STOCK_SPARE 2 //spare seeds kept as a line's parent stock, beyond one for each tray
#define BOT_LINE_SELECT_WAIT (45 SECONDS) //after the first tray of a generation is harvested, how long the rest get to ripen
#define BOT_LINE_LIFE (45 MINUTES) //a line that hasn't finished by now is dropped
#define BOT_LINE_COUNTER_MAX 3 //how many of the best go out on the counter

// ---------------------------------------------------------------------------------------------
// What the game's seeds are: species, their mutations, their genes
// ---------------------------------------------------------------------------------------------

/// What a seed type is and does, read off one made for the purpose.
/datum/bot_seed_info
	var/species
	/// Its name as the analyzer reads it ("Tomato Plants").
	var/plantname
	/// Species this one can mutate into (its mutatelist).
	var/list/children = list()
	/// Species that can mutate into this one.
	var/list/parents = list()
	/// Trait gene types it carries (not the plant types).
	var/list/traits = list()
	/// Reagent gene reagent type -> rate.
	var/list/reagents = list()
	/// Whether it bears something to pick up and use: a food or a log, bloom or fibre (yield not -1). Not for a plant that bears nothing a botanist can use.
	var/harvestable = TRUE
	/// Whether it bears again and again from the same tray (repeated_harvest), so it stays in the tray when it's harvested.
	var/perennial = FALSE
	/// The stats of a seed made fresh (what the vendor sells).
	var/potency
	var/yield
	/// Growth cycles between harvests (lower is faster).
	var/production
	/// How much it takes before the plant dies.
	var/endurance
	/// The seed's rarity (seeds.dm): a rarer species is a slightly likelier pick for a mutation project (pick_generated_recipe()).
	var/rarity

GLOBAL_LIST_EMPTY(bot_seed_infos)
GLOBAL_VAR_INIT(bot_seed_infos_built, FALSE)
/// Species a botanist won't breed or grow as a showpiece: they wake up, spread, or are made some other way.
GLOBAL_LIST_INIT(bot_unsafe_species, list(
	/obj/item/seeds/kudzu,
	/obj/item/seeds/tomato/killer,
	/obj/item/seeds/plump/walkingmushroom,
	/obj/item/seeds/starthistle/corpse_flower,
	/obj/item/seeds/replicapod,
	/obj/item/seeds/random,
))

/// species type -> /datum/bot_seed_info, for every seed type in the game. Made once, the first time a botanist wants to plan.
/proc/bot_seed_infos()
	if(GLOB.bot_seed_infos_built)
		return GLOB.bot_seed_infos
	GLOB.bot_seed_infos_built = TRUE
	var/list/infos = GLOB.bot_seed_infos
	for(var/path in subtypesof(/obj/item/seeds))
		if(ispath(path, /obj/item/seeds/sample) || ispath(path, /obj/item/seeds/random))
			continue
		var/obj/item/seeds/S = new path(null)
		var/datum/bot_seed_info/I = new
		I.species = path
		I.plantname = S.plantname
		I.children = S.mutatelist.Copy()
		// Food, or what is not food: a tower cap's log, a boll of cotton, a bloom (/obj/item/grown). A harvest of those is picked up off
		// the floor by hand, since the plant bag only takes the food of a tile (hydroponics.dm attackby()).
		I.harvestable = S.yield != -1 && (ispath(S.product, /obj/item/reagent_containers/food/snacks/grown) || ispath(S.product, /obj/item/grown))
		I.perennial = !!S.get_gene(/datum/plant_gene/trait/repeated_harvest)
		I.potency = S.potency
		I.yield = S.yield
		I.production = S.production
		I.endurance = S.endurance
		I.rarity = S.rarity
		// A trait some seeds only get by chance (glow-berries carry Separated Chemicals one time in ten) is not one it can count on: only
		// what two more of the same seed have as well.
		var/obj/item/seeds/second = new path(null)
		var/obj/item/seeds/third = new path(null)
		for(var/datum/plant_gene/trait/T in S.genes)
			if(!istype(T, /datum/plant_gene/trait/plant_type) && second.get_gene(T.type) && third.get_gene(T.type))
				I.traits += T.type
		qdel(second)
		qdel(third)
		for(var/datum/plant_gene/reagent/R in S.genes)
			I.reagents[R.reagent_id] = R.rate
		infos[path] = I
		qdel(S)
	for(var/path in infos)
		var/datum/bot_seed_info/I = infos[path]
		for(var/child in I.children)
			var/datum/bot_seed_info/C = infos[child]
			if(C)
				C.parents |= path
	return infos

/// What it costs to get hold of every species there is, from anything in `have` (species -> what it costs to have one), and the species
/// each is mutated from on the cheapest way: list("cost" = species -> cost, "via" = species -> its parent on that way). A hop's cost is
/// how many species its parent can mutate into (the chance of landing on this one is one in that) plus the time a grow-out takes.
/proc/bot_mutation_map(list/have)
	var/list/infos = bot_seed_infos()
	var/list/cost = list()
	var/list/via = list()
	for(var/root in have)
		if(infos[root])
			cost[root] = have[root]
	var/changed = TRUE
	var/passes = 0
	while(changed && passes++ < 14)
		changed = FALSE
		for(var/parent in cost.Copy())
			var/datum/bot_seed_info/P = infos[parent]
			if(!P || !P.harvestable || !length(P.children))
				continue
			var/hop = BOT_HOP_COST + length(P.children)
			for(var/child in P.children)
				var/datum/bot_seed_info/C = infos[child]
				if(!C || !C.harvestable || (child in GLOB.bot_unsafe_species))
					continue
				var/total = cost[parent] + hop
				if(isnull(cost[child]) || total < cost[child])
					cost[child] = total
					via[child] = parent
					changed = TRUE
	return list("cost" = cost, "via" = via)

/// The cheapest chain of mutations from anything in `have` to `target`: list(root, ..., target), or null. `map` is bot_mutation_map(have)
/// if the caller has it already, for asking about a lot of species.
/proc/bot_mutation_chain(target, list/have, list/map)
	if(!bot_seed_infos()[target])
		return null
	if(!map)
		map = bot_mutation_map(have)
	var/list/cost = map["cost"]
	var/list/via = map["via"]
	if(isnull(cost[target]))
		return null
	var/list/chain = list(target)
	var/at = target
	var/guard = 0
	while(via[at] && guard++ < 12)
		at = via[at]
		chain.Insert(1, at)
	return chain

/// What a chain costs, as bot_mutation_chain() worked it out (the sum of its hops).
/proc/bot_mutation_chain_cost(list/chain, list/have)
	if(!length(chain))
		return 1000
	var/list/infos = bot_seed_infos()
	. = have[chain[1]] || 0
	for(var/i in 1 to length(chain) - 1)
		var/datum/bot_seed_info/P = infos[chain[i]]
		. += BOT_HOP_COST + (P ? length(P.children) : 4)

// ---------------------------------------------------------------------------------------------
// Genes: which species carry which, and what's worth splicing
// ---------------------------------------------------------------------------------------------

GLOBAL_LIST_EMPTY(bot_gene_donor_index)
GLOBAL_VAR_INIT(bot_gene_donors_built, FALSE)

/// gene (a trait type or a reagent type) -> the species that carry it by default.
/proc/bot_gene_donors()
	if(GLOB.bot_gene_donors_built)
		return GLOB.bot_gene_donor_index
	GLOB.bot_gene_donors_built = TRUE
	var/list/index = GLOB.bot_gene_donor_index
	var/list/infos = bot_seed_infos()
	for(var/species in infos)
		var/datum/bot_seed_info/I = infos[species]
		if(!I.harvestable || (species in GLOB.bot_unsafe_species))
			continue
		for(var/trait in I.traits)
			LAZYINITLIST(index[trait])
			index[trait] += species
		for(var/rid in I.reagents)
			LAZYINITLIST(index[rid])
			index[rid] += species
	return index

/// The name of a gene or reagent the way it's said: "Slippery Skin", "Lube" (a plant gene's name or a reagent's).
/proc/bot_gene_name(gene)
	if(ispath(gene, /datum/plant_gene))
		var/datum/plant_gene/G = gene
		return initial(G.name)
	var/datum/reagent/R = gene
	return initial(R.name)

/// How much a botanist fancies a gene for a crazy plant, as a weight. 0 for the ones that aren't worth the splice: every plant has
/// nutriment, and the plant types aren't traits to give.
/proc/bot_gene_weight(gene)
	if(ispath(gene, /datum/plant_gene/trait/glow))
		return 3
	if(ispath(gene, /datum/plant_gene/trait/slip))
		return 4
	if(ispath(gene, /datum/plant_gene/trait/teleport))
		return 4
	if(ispath(gene, /datum/plant_gene/trait/squash))
		return 3
	if(ispath(gene, /datum/plant_gene/trait/maxchem))
		return 2
	if(ispath(gene, /datum/plant_gene/trait/cell_charge) || ispath(gene, /datum/plant_gene/trait/battery))
		return 2
	if(ispath(gene, /datum/plant_gene/trait/stinging) || ispath(gene, /datum/plant_gene/trait/smoke))
		return 2
	if(ispath(gene, /datum/plant_gene/trait/repeated_harvest) || ispath(gene, /datum/plant_gene/trait/fire_resistance))
		return 1
	if(ispath(gene, /datum/plant_gene/trait/plant_type))
		return 0
	if(ispath(gene, /datum/plant_gene/trait))
		return 1
	if(ispath(gene, /datum/reagent/consumable/nutriment) || ispath(gene, /datum/reagent/consumable/nutriment/vitamin) || ispath(gene, /datum/reagent/water))
		return 0
	return 1 //a reagent gene

/// The words a gene puts in a plant's name.
/proc/bot_gene_adjective(gene)
	if(ispath(gene, /datum/plant_gene/trait/glow/shadow))
		return "shadowy"
	if(ispath(gene, /datum/plant_gene/trait/glow))
		return "glowing"
	if(ispath(gene, /datum/plant_gene/trait/slip))
		return "slippery"
	if(ispath(gene, /datum/plant_gene/trait/teleport))
		return "bluespace"
	if(ispath(gene, /datum/plant_gene/trait/squash))
		return "squishy"
	if(ispath(gene, /datum/plant_gene/trait/maxchem))
		return "dense"
	if(ispath(gene, /datum/plant_gene/trait/cell_charge) || ispath(gene, /datum/plant_gene/trait/battery))
		return "electric"
	if(ispath(gene, /datum/plant_gene/trait/stinging))
		return "prickly"
	if(ispath(gene, /datum/plant_gene/trait/smoke))
		return "smoky"
	if(ispath(gene, /datum/plant_gene/trait/fire_resistance))
		return "fireproof"
	if(ispath(gene, /datum/plant_gene/trait/repeated_harvest))
		return "perennial"
	if(ispath(gene, /datum/plant_gene))
		return lowertext(bot_gene_name(gene))
	return "[lowertext(bot_gene_name(gene))]-laced"

/// A made-up plant gene datum for gene (a trait type, or a reagent type at the rate its donors give it).
/proc/bot_new_gene(gene, rate)
	if(ispath(gene, /datum/plant_gene))
		return new gene
	return new /datum/plant_gene/reagent(gene, rate || 0.04)

// ---------------------------------------------------------------------------------------------
// Recipes made up from the above
// ---------------------------------------------------------------------------------------------

/// A project that wasn't written down: a species out of the mutation graph, or a base crop with genes picked from the gene pool.
/datum/botany_recipe/generated

/// Made-up recipes, so a plant that comes out of one is recognised for what it is (bot_botany_recipe_of()).
GLOBAL_LIST_EMPTY(bot_botany_generated)

/// A project for growing a species by mutation: everything about it, the way there, is the graph's.
/datum/bot_brain/proc/species_recipe(species)
	var/datum/bot_seed_info/I = bot_seed_infos()[species]
	if(!I)
		return null
	for(var/datum/botany_recipe/generated/known in GLOB.bot_botany_generated)
		if(known.base == species && !length(known.genes))
			return known
	var/datum/botany_recipe/generated/R = new
	R.name = I.plantname
	R.base = species
	R.use = "show"
	R.announce = pick("Hydroponics grew [I.plantname]. Don't ask how. Some on the counter.", "New in Hydroponics: [I.plantname], bred up from the ordinary stuff. Counter.", "Mutated a batch of [I.plantname] in Hydroponics. They're on the counter if you want to see.")
	GLOB.bot_botany_generated += R
	return R

/// A crazy plant: a base crop and one to `gene_count` genes. Each gene has a donor species that carries it, the one that's cheapest to
/// get hold of. Null if there's nothing that can be done with what the bay can get.
/datum/bot_brain/proc/make_gene_recipe(base_species, gene_count = 2, forced_gene)
	var/list/infos = bot_seed_infos()
	var/list/have = mutation_sources()
	var/list/map = bot_mutation_map(have)
	var/list/costs = map["cost"]
	var/list/donors = bot_gene_donors()
	var/datum/bot_seed_info/B = infos[base_species]
	if(!B || !B.harvestable || isnull(costs[base_species]))
		return null
	var/obj/item/seeds/probe = new base_species(null)
	var/list/picked = list() //list(gene, donor)
	var/list/names = list()
	var/list/choices = list() //list(gene, donor, rate)
	var/list/weights = list()
	for(var/gene in donors)
		var/weight = bot_gene_weight(gene)
		if(!weight)
			continue
		var/best_donor
		var/best_cost = 1000
		for(var/donor in donors[gene])
			if(donor == base_species)
				continue
			var/c = costs[donor]
			if(!isnull(c) && c < best_cost)
				best_cost = c
				best_donor = donor
		if(!best_donor || best_cost > 24)
			continue
		var/datum/bot_seed_info/D = infos[best_donor]
		choices += list(list(gene, best_donor, D.reagents[gene]))
		weights += max(1, weight * (24 - best_cost) / 4)
	for(var/i in 1 to gene_count)
		if(!length(choices))
			break
		var/total = 0
		for(var/w in weights)
			total += w
		var/roll = rand() * total
		var/at = 1
		for(var/j in 1 to length(weights))
			roll -= weights[j]
			if(roll <= 0)
				at = j
				break
			at = j
		if(i == 1 && forced_gene) //a Bot Gym sweep names the gene
			var/found = FALSE
			for(var/j in 1 to length(choices))
				var/list/option = choices[j]
				if(option[1] == forced_gene)
					at = j
					found = TRUE
			if(!found)
				qdel(probe)
				return null
		var/list/choice = choices[at]
		choices.Cut(at, at + 1)
		weights.Cut(at, at + 1)
		var/datum/plant_gene/G = bot_new_gene(choice[1], choice[3])
		if(G.can_add(probe))
			probe.genes += G
			picked += list(list(choice[1], choice[2]))
			names += bot_gene_adjective(choice[1])
			for(var/k in length(choices) to 1 step -1) //another that this one rules out (two kinds of glow) leaves the choices
				var/list/other = choices[k]
				var/datum/plant_gene/O = bot_new_gene(other[1], other[3])
				if(!O.can_add(probe))
					choices.Cut(k, k + 1)
					weights.Cut(k, k + 1)
				qdel(O)
		else
			qdel(G)
	qdel(probe)
	if(!length(picked))
		return null
	var/datum/botany_recipe/generated/R = new
	R.base = base_species
	R.genes = picked
	R.name = "[jointext(names, " ")] [lowertext(B.plantname)]"
	R.use = "joke"
	for(var/list/pair in picked)
		if(ispath(pair[1], /datum/plant_gene/trait/teleport) || ispath(pair[1], /datum/plant_gene/trait/stinging))
			R.use = "throw"
		else if(ispath(pair[1], /datum/reagent/toxin) || ispath(pair[1], /datum/reagent/consumable/condensedcapsaicin))
			R.use = "throw"
	R.announce = pick("Hydroponics has [R.name] now. Some are on the counter. Look, don't eat.", "Bred [R.name] in Hydroponics. They're on the counter, for the curious.", "Behold: [R.name]. Hydroponics counter, while they last.")
	GLOB.bot_botany_generated += R
	return R

/// A project for the mad scientist: mostly the graph's species and crazy plants, with the written ones for a weapon now and then.
/datum/bot_brain/proc/pick_generated_recipe(can_splice)
	var/list/have = mutation_sources()
	var/list/map = bot_mutation_map(have)
	var/list/costs = map["cost"]
	var/roll = rand(100)
	if(roll <= 45 || !can_splice)
		var/list/infos = bot_seed_infos()
		var/list/weighted = list()
		for(var/species in infos)
			var/datum/bot_seed_info/I = infos[species]
			if(!length(I.parents) || !I.harvestable || (species in GLOB.bot_unsafe_species) || (species in have))
				continue
			var/c = costs[species]
			if(isnull(c) || c > 30)
				continue
			var/seen = 0
			for(var/datum/botany_recipe/R in GLOB.bot_botany_recipes)
				if(R.base == species)
					seen = 1 //the written recipes cover this one
			if(seen)
				continue
			weighted[species] = max(1, 32 - c) + I.rarity / 10
		if(length(weighted))
			return species_recipe(pickweight(weighted))
		if(!can_splice)
			return null
	// A crazy plant on a crop of the kind the bot has been breeding, or any common crop.
	var/list/bases = list()
	var/datum/botany_line/last = last_botany_line
	if(last && !isnull(have[last.species]))
		bases[last.species] = 4
	for(var/crop in GLOB.bot_botany_crops)
		if(!isnull(have[crop]))
			bases[crop] = 1
	if(!length(bases))
		return null
	return make_gene_recipe(pickweight(bases), pick(1, 2, 2, 3))

/// species -> what it costs to have one without mutating: 0 for plain seed in the bag, 1 for the MegaSeed's shelf, 6 for its contraband.
/datum/bot_brain/proc/mutation_sources()
	. = list()
	for(var/obj/machinery/vending/hydroseeds/V as anything in bot_instances_of(/obj/machinery/vending/hydroseeds))
		if(!botany_in_reach(V) || (V.stat & (BROKEN|NOPOWER)))
			continue
		for(var/datum/data/vending_product/shelf in V.product_records)
			if(shelf.amount > 0 && isnull(.[shelf.product_path]))
				.[shelf.product_path] = 1
		for(var/datum/data/vending_product/behind in V.hidden_records)
			if(behind.amount > 0 && isnull(.[behind.product_path]))
				.[behind.product_path] = V.extended_inventory ? 1 : 6
	// What's growing in the project's own lab trays counts too: the parent it has just planted to mutate is not in the bag any more, and
	// a plan that forgot it would drop the project the moment the seeds went in.
	if(botany_project)
		for(var/obj/machinery/hydroponics/H in botany_project.lab_trays)
			if(!QDELETED(H) && H.myseed && !H.dead && !bot_seed_is_experimental(H.myseed) && isnull(.[H.myseed.type]))
				.[H.myseed.type] = 1
	// Produce it's carrying counts too, as its seeds come back out of the extractor. A botanist harvested its last tomatoes for more seed
	// and then dropped bluespace tomatoes as out of reach with the tomatoes in its bag (gym, 2026-12-11).
	for(var/obj/item/G as anything in carried_produce())
		var/obj/item/seeds/from = G.bot_plant_seed()
		if(from && !bot_seed_is_experimental(from) && isnull(.[from.type]))
			.[from.type] = 1
	for(var/obj/item/seeds/S as anything in carried_seeds())
		if(!bot_seed_is_experimental(S))
			.[S.type] = 0

/// The species just before `species` on the cheapest way to it, or null if it can be had as it is or can't be had at all.
/datum/bot_brain/proc/mutation_parent(species)
	var/list/have = mutation_sources()
	have -= species
	var/list/chain = bot_mutation_chain(species, have)
	if(length(chain) < 2)
		return null
	return chain[length(chain) - 1]

// ---------------------------------------------------------------------------------------------
// Selective breeding: a line of one crop, generation after generation
// ---------------------------------------------------------------------------------------------

/// The seed a piece of produce came from, for anything a harvest makes: food, or what is not food (a log, a boll of cotton, a bloom).
/obj/item/proc/bot_plant_seed()
	return null

/obj/item/reagent_containers/food/snacks/grown/bot_plant_seed()
	return seed

/obj/item/grown/bot_plant_seed()
	return seed

/// Whether a /obj/item/grown thing is what its seed grows, not what is left of it (a banana peel, a stripped husk).
/obj/item/grown/proc/bot_is_harvest()
	return seed && ispath(seed.product) && istype(src, seed.product)

/// What a seed's stats are, as the plant analyzer reads them.
/proc/bot_seed_stats(obj/item/seeds/S)
	return list("potency" = S.potency, "yield" = S.yield, "production" = S.production, "endurance" = S.endurance, "lifespan" = S.lifespan)

/// What the line is after: one of the four stats or "bigger", which is all of them in a rough proportion.
/datum/botany_line
	var/species
	var/plantname
	/// The one stat it goes for: "potency", "yield", "production", "endurance" or "bigger" (all four).
	var/stat = "bigger"
	var/trays_wanted = 2
	/// The trays the line grows in.
	var/list/trays = list()
	/// Seeds of the best stock so far, kept back to plant (the seeds themselves: planting one takes it out of here).
	var/list/stock = list()
	/// The score of the best stock so far (score_of()).
	var/stock_score
	var/list/stock_stats
	/// Where the line started, and the best the stats have been.
	var/list/start_stats
	/// The best score seen in any generation.
	var/best_score
	var/list/best_stats
	var/generation = 0
	/// Generations to go on for before it counts as done (or the target stat is reached).
	var/max_generations = 3
	/// Bred until the stat is at least this (a capstone's, goals/botany_projects.dm), within max_generations. Null for a fixed run.
	var/target_value
	/// The generation that's growing now goes in on Robust Harvest and isn't selected from: it's the harvest.
	var/final = FALSE
	/// The last generation's been harvested: it's shown off, then the line ends.
	var/complete = FALSE
	/// A plant that bears again and again (repeated_harvest) stays in its tray when it's harvested: the new stock is planted by digging it out.
	var/perennial = FALSE
	/// Trays still to be dug out and planted with the stock a generation's selection chose.
	var/list/replant = list()
	/// This generation's scans and what each tray gave, by tray.
	var/list/scans = list()
	/// Tray -> the produce of this generation's trays still held back for selection (holds_produce()).
	var/list/lots = list()
	/// When the first tray of this generation was harvested: the rest get ready_to_select() time to ripen.
	var/first_lot_at = 0
	/// When the line began (world.time): a line is given up after BOT_LINE_LIFE.
	var/started
	/// Errands given up on: a line with too many is abandoned.
	var/failures = 0
	var/shown_off = FALSE
	/// Asked Chemistry for what the stat wants.
	var/asked_chems = FALSE
	/// Trays given their booster since they were planted.
	var/list/boosted = list()
	/// The tray of this generation with the best plant.
	var/obj/machinery/hydroponics/best_tray

/datum/botany_line/New(species, stat, trays_wanted, max_generations)
	. = ..()
	src.species = species
	if(stat)
		src.stat = stat
	if(trays_wanted)
		src.trays_wanted = trays_wanted
	if(max_generations)
		src.max_generations = max_generations
	var/datum/bot_seed_info/I = bot_seed_infos()[species]
	plantname = I ? I.plantname : "plants"
	if(I)
		start_stats = list("potency" = I.potency, "yield" = I.yield, "production" = I.production, "endurance" = I.endurance)
		perennial = I.perennial
	started = world.time

/// The number a set of stats scores for this line's stat: the stat itself, or all four weighted for "bigger".
/datum/botany_line/proc/score_of(list/st)
	switch(stat)
		if("potency")
			return st["potency"]
		if("yield")
			return st["yield"] * 10 + st["potency"] * 0.1
		if("production")
			return (11 - st["production"]) * 10 + st["yield"] * 0.1
		if("endurance")
			return st["endurance"] + st["lifespan"] * 0.1
	return st["potency"] + st["yield"] * 5 + (11 - st["production"]) * 2 + st["endurance"] * 0.2

/// Which of the four stats the line is on (potency for a line after overall size).
/datum/botany_line/proc/stat_key()
	return stat == "bigger" ? "potency" : stat

/// The stat as people say it.
/datum/botany_line/proc/stat_name()
	switch(stat)
		if("production")
			return "production speed"
		if("bigger")
			return "overall size"
	return stat

/// Drops trays that have been deleted from the line.
/datum/botany_line/proc/forget_lost_trays()
	for(var/obj/machinery/hydroponics/H in trays.Copy())
		if(QDELETED(H))
			trays -= H
			scans -= H
			lots -= H
	for(var/obj/machinery/hydroponics/H in scans.Copy())
		if(QDELETED(H))
			scans -= H
	for(var/obj/machinery/hydroponics/H in lots.Copy())
		if(QDELETED(H))
			lots -= H
			continue
		var/list/lot = lots[H]
		for(var/obj/item/G in lot.Copy())
			if(QDELETED(G))
				lot -= G //eaten or thrown away by somebody: not held on to

/// Trays with nothing growing in them, waiting for their seed.
/datum/botany_line/proc/empty_trays()
	. = list()
	for(var/obj/machinery/hydroponics/H as anything in trays)
		if(!QDELETED(H) && (!H.myseed || H.dead || (H in replant) || (H.myseed.type != species && !bot_seed_is_experimental(H.myseed)))) //or a weed has taken over the tray
			. += H

/// The stock seeds still where the bot can get at them.
/datum/botany_line/proc/live_stock(mob/living/carbon/human/owner)
	. = list()
	for(var/obj/item/seeds/S in stock.Copy())
		if(QDELETED(S) || !(S in owner.GetAllContents()))
			stock -= S
			continue
		. += S

/// Whether this much of a generation is in and it's time to pick from it: every tray with a plant in it has been harvested, or enough
/// time has gone by that the stragglers can be left for the next generation.
/datum/botany_line/proc/ready_to_select()
	if(!length(lots))
		return FALSE
	for(var/obj/machinery/hydroponics/H as anything in trays)
		if(!QDELETED(H) && H.myseed && !H.dead && !(H in lots) && world.time < first_lot_at + BOT_LINE_SELECT_WAIT)
			return FALSE
	return TRUE

/// The tray whose analysed stats scored best this generation, or null if none were.
/datum/botany_line/proc/best_scanned_tray()
	var/obj/machinery/hydroponics/best
	var/best_s
	for(var/obj/machinery/hydroponics/H as anything in lots)
		var/list/st = scans[H]
		if(!st || !length(lots[H]))
			continue
		var/s = score_of(st)
		if(!best || s > best_s)
			best = H
			best_s = s
	return best

/// The nearest piece of a read tray's produce left lying on the floor near the bot, or null.
/datum/botany_line/proc/loose_lot_piece(datum/bot_brain/bot)
	var/best_d
	for(var/obj/machinery/hydroponics/H as anything in lots)
		if(!scans[H])
			continue
		for(var/obj/item/G in lots[H])
			if(QDELETED(G) || !isturf(G.loc) || G.z != bot.owner.z)
				continue
			var/d = get_dist(bot.owner, G)
			if(d <= 12 && (!. || d < best_d))
				. = G
				best_d = d

/// Forgets the lots lying on the floor. The selection goes on with what the bot has on it.
/datum/botany_line/proc/forget_loose_lots()
	for(var/obj/machinery/hydroponics/H as anything in lots)
		for(var/obj/item/G in lots[H])
			if(QDELETED(G) || isturf(G.loc))
				lots[H] -= G
		if(!length(lots[H]))
			lots -= H

/// Whether G is something the line's keeping back: produce from a tray that's been harvested and not picked from yet.
/datum/botany_line/proc/holds_produce(obj/item/G)
	for(var/obj/machinery/hydroponics/H in lots)
		var/list/lot = lots[H]
		if(G in lot)
			return TRUE
	return FALSE

/// A generation has been picked from: the best tray's seeds are the stock if they beat what the stock was (or if there's nothing to
/// plant otherwise), and the line goes round again - or, if that was the last, it's done.
/datum/botany_line/proc/finish_generation(obj/machinery/hydroponics/winner, list/seeds)
	var/list/st = scans[winner]
	var/score = st ? score_of(st) : 0
	var/better = isnull(stock_score) || score > stock_score
	var/spare = length(stock)
	if(better || spare < trays_wanted)
		stock = seeds.Copy()
		stock_score = score
		stock_stats = st
	if(isnull(best_score) || score > best_score)
		best_score = score
		best_stats = st
	generation++
	scans = list()
	lots = list()
	first_lot_at = 0
	if(final)
		complete = TRUE
	else
		if(generation >= max_generations || (target_value && best_stats && best_stats[stat] >= target_value))
			final = TRUE
		if(perennial)
			replant = trays.Copy() //the plants are still in them, bearing again: out they come, and the stock goes in
	return better

/// The line's best stats in a line of words, for the log.
/datum/botany_line/proc/summary()
	var/list/now = best_stats || start_stats
	return "potency [now["potency"]], yield [now["yield"]], production [now["production"]], endurance [now["endurance"]]"

/// Trays a botanist's line or project has taken (REF(tray) -> weakref of that botanist's brain). A bay has two or three botanists and each
/// keeps its own plans: without this another's tray round harvested a line's trays unscanned and planted kitchen seeds in the ones it had
/// emptied for the new stock, and its claim for a tray dug the other's plants out.
GLOBAL_LIST_EMPTY(bot_botany_reserved)

/// Marks tray H as this botanist's own (a line or project): tended by anybody, but harvested, planted and cleared only by it.
/datum/bot_brain/proc/reserve_tray(obj/machinery/hydroponics/H)
	GLOB.bot_botany_reserved[REF(H)] = WEAKREF(src)

/// Lets go of the trays a line or project had reserved.
/datum/bot_brain/proc/release_trays(list/trays)
	for(var/obj/machinery/hydroponics/H as anything in trays)
		if(GLOB.bot_botany_reserved[REF(H)] == WEAKREF(src))
			GLOB.bot_botany_reserved -= REF(H)

/// Whether another botanist's line or project has this tray: tended (watered, fed, weeded) by anybody, but not harvested, planted or cleared.
/datum/bot_brain/proc/tray_reserved_by_other(obj/machinery/hydroponics/H)
	var/datum/weakref/ref = GLOB.bot_botany_reserved[REF(H)]
	if(!ref)
		return FALSE
	var/datum/bot_brain/B = ref.resolve()
	if(!B || QDELETED(B) || QDELETED(B.owner) || B.owner.stat == DEAD || (!B.botany_line && !B.botany_project))
		GLOB.bot_botany_reserved -= REF(H) //gone, or it has finished with the tray
		return FALSE
	return B != src

/datum/bot_brain
	var/datum/botany_line/botany_line
	/// The line that last finished, so a gene project can build on its crop.
	var/datum/botany_line/last_botany_line
	/// Not a line (a new one) before this; null until the first look (the farm is got going first).
	var/next_breeding_time

/// Whether tray H is one of the current line's.
/datum/bot_brain/proc/is_line_tray(obj/machinery/hydroponics/H)
	return botany_line && (H in botany_line.trays)

/// A line's tray whose plant is about to be dug out for the new stock: not worth harvesting again.
/datum/bot_brain/proc/line_awaits_replant(obj/machinery/hydroponics/H)
	return botany_line && (H in botany_line.replant)

/// The fertilizer setting a line's trays want: 1 (E-Z-Nutrient: the seed mutates every harvest) while selecting, 0 (Robust Harvest)
/// for the last crop.
/datum/bot_brain/proc/line_mutmod(obj/machinery/hydroponics/H)
	return botany_line?.final ? 0 : 1

/// Produce a line is holding on to for its selection: not for the fridge.
/datum/bot_brain/proc/is_line_lot(obj/item/G)
	return botany_line?.holds_produce(G)

/// The plant analyzer it has on it, or null.
/datum/bot_brain/proc/carried_analyzer()
	return carried_botany_item(/obj/item/plant_analyzer)

/// How much a seed is worth to the line, going by what it says on it (what the analyzer read off it).
/datum/bot_brain/proc/line_seed_score(obj/item/seeds/S)
	return botany_line ? botany_line.score_of(bot_seed_stats(S)) : 0

/// Which crop and which stat a botanist goes for: a farmer works on what the kitchen uses most, a mad scientist on anything.
/datum/bot_brain/proc/pick_line_species()
	var/list/have = mutation_sources()
	var/list/infos = bot_seed_infos()
	var/list/counts = botany_crop_counts()
	var/list/fridge = produce_in_fridge()
	var/list/weighted = list()
	var/mad = is_mad_scientist()
	if(poppies_wanted() && !isnull(have[/obj/item/seeds/poppy]) && have[/obj/item/seeds/poppy] <= 1 && prob(80))
		return /obj/item/seeds/poppy //Chemistry asked: that's what it grows for them, and the better the poppy the more bicaridine the grinder gets
	for(var/species in have)
		var/datum/bot_seed_info/I = infos[species]
		if(!I || !I.harvestable || (species in GLOB.bot_unsafe_species) || have[species] > 1)
			continue
		if(!mad && !(species in GLOB.bot_botany_crops) && !(species == /obj/item/seeds/poppy && poppies_wanted()))
			continue
		if(I.yield < 1)
			continue
		// What a person would pick: what Chemistry has asked for (poppies, for the grinder: a potent poppy is more bicaridine), then what the
		// kitchen's fridge is short of, then what the bay grows a lot of anyway.
		var/w = 1 + min(counts[I.plantname] || 0, 3)
		w += max(0, 5 - (fridge[I.plantname] || 0))
		if(!isnull(have[species]) && have[species] == 0)
			w += 3 //something it already has in the bag
		weighted[species] = w
	return length(weighted) ? pickweight(weighted) : null

/datum/bot_brain
	/// plantname -> how many pieces of it were in the produce fridge the last time the bot was beside it, and when that was.
	var/list/fridge_seen
	/// When it last looked into the fridge (look_at_fridge()).
	var/fridge_seen_at = 0

/// A look at the produce fridge, if the bot is close enough to see through its glass: what's in it is what it knows of it from then on.
/// Called when it's idle in the bay and when it has just stocked it.
/datum/bot_brain/proc/look_at_fridge()
	var/obj/machinery/smartfridge/F = find_produce_fridge()
	if(!F || get_dist(owner, F) > 2 || !(F in view(3, owner)))
		return FALSE
	var/list/seen = list()
	for(var/obj/item/reagent_containers/food/snacks/grown/G in F)
		if(G.seed)
			seen[G.seed.plantname] = (seen[G.seed.plantname] || 0) + 1
	fridge_seen = seen
	fridge_seen_at = world.time
	return TRUE

/// plantname -> how many pieces of it were in the produce fridge when the bot last looked (what the kitchen has to cook with, as far as it
/// knows). A fridge it has never looked at tells it nothing, so no crop is short; one it looked at long ago counts for half.
/datum/bot_brain/proc/produce_in_fridge()
	. = list()
	if(!fridge_seen)
		return
	var/stale = (world.time - fridge_seen_at) > 15 MINUTES
	for(var/plantname in fridge_seen)
		.[plantname] = stale ? round(fridge_seen[plantname] / 2) : fridge_seen[plantname]

/// A stat with room left to go up on this species: potency below 90, yield below 9, production above 2, endurance below 90.
/datum/bot_brain/proc/pick_line_stat(species)
	var/datum/bot_seed_info/I = bot_seed_infos()[species]
	var/list/options = list("bigger" = 4)
	if(I)
		if(I.potency < 85)
			options["potency"] = 3
		if(I.yield < 8)
			options["yield"] = is_mad_scientist() ? 2 : 4
		if(I.production > 3)
			options["production"] = 2
		if(I.endurance < 85)
			options["endurance"] = is_mad_scientist() ? 2 : 1
	return pickweight(options)

/// How many trays the bay has.
/datum/bot_brain/proc/total_workplace_trays()
	. = 0
	for(var/obj/machinery/hydroponics/H as anything in bot_instances_of(/obj/machinery/hydroponics))
		if(is_workplace_tray(H))
			.++

/// Starts a line. The species, stat and how many trays are the bot's own choice unless given (a Bot Gym scenario gives them).
/datum/bot_brain/proc/start_breeding_line(species, stat, trays_wanted, generations)
	if(!species)
		species = pick_line_species()
	if(!species)
		return null
	if(!stat)
		stat = pick_line_stat(species)
	if(!trays_wanted)
		trays_wanted = clamp(is_mad_scientist() ? 3 : 2, 2, max(2, total_workplace_trays() - 1))
	if(!generations)
		generations = is_mad_scientist() ? 4 : 3
	botany_line = new /datum/botany_line(species, stat, trays_wanted, generations)
	bot_log(src, "starting to breed [botany_line.plantname] for [botany_line.stat_name()] on [botany_line.trays_wanted] trays, [botany_line.max_generations] generations")
	if(!gym_scripted)
		bot_say(owner, pick("Let's see how big [lowertext(botany_line.plantname)] can get.", "Time to breed some better [lowertext(botany_line.plantname)].", "I'm going to work on the [lowertext(botany_line.plantname)] for a while."))
	return botany_line

/// Ends the line, done or given up on: the trays are let go and the next line waits a while (less long after a finished one).
/datum/bot_brain/proc/end_breeding_line(success)
	var/datum/botany_line/L = botany_line
	if(!L)
		return
	bot_log(src, "the [L.plantname] line is [success ? "done" : "abandoned"] after [L.generation] generation\s: [L.summary()]")
	if(success)
		bot_tally("plant lines bred")
	L.stock = list() //whatever seeds are left are ordinary seeds again (is_reserved_seed())
	release_trays(L.trays)
	last_botany_line = L
	botany_line = null
	next_breeding_time = world.time + (success ? rand(10 MINUTES, 18 MINUTES) : rand(4 MINUTES, 8 MINUTES))

/// The breeding round: TRUE if it found the bot something to do.
/datum/bot_brain/proc/try_breeding_round()
	if(!is_botanist_job() || botany_project)
		return FALSE
	if(!botany_line)
		if(isnull(next_breeding_time)) //get the farm going first
			next_breeding_time = world.time + rand(3 MINUTES, 6 MINUTES)
		if(world.time < next_breeding_time)
			return FALSE
		if(!start_breeding_line())
			next_breeding_time = world.time + 4 MINUTES
			return FALSE
	var/datum/bot_goal/G = breeding_next_goal()
	return G ? assign_goal(G) : FALSE

/// The next thing for the line, from what's there now: the end, the analyzer, a yield fix, chemicals, a selection, seeds, a tray to
/// plant; null while the trays grow.
/datum/bot_brain/proc/breeding_next_goal()
	var/datum/botany_line/L = botany_line
	L.forget_lost_trays()
	if(L.failures >= 8 || world.time > L.started + BOT_LINE_LIFE)
		end_breeding_line(FALSE)
		return null
	if(L.complete)
		if(!L.shown_off)
			return new /datum/bot_goal/botany_project_errand/show_off_line()
		end_breeding_line(TRUE)
		return null
	if(!carried_analyzer())
		if(is_botany_supply_blocked("analyzer"))
			end_breeding_line(FALSE) //nowhere to get one: it can't read what it's breeding
			return null
		return botany_supply_goal("analyzer")
	var/datum/bot_goal/yield_fix = waiting_on_yield_fix()
	if(yield_fix)
		return yield_fix
	var/datum/bot_goal/for_the_stat = line_chems_goal(L)
	if(for_the_stat)
		return for_the_stat
	if(L.ready_to_select())
		if(L.loose_lot_piece(src))
			return new /datum/bot_goal/botany_project_errand/gather_lot()
		return new /datum/bot_goal/botany_project_errand/breed_select()
	if(length(L.lots))
		return null //a generation is coming in: nothing's planted again until its best has been picked and the stock is settled
	var/list/stock = L.live_stock(owner)
	var/list/empty = L.empty_trays()
	if(length(empty) || length(L.trays) < L.trays_wanted)
		var/obj/item/seeds/S = best_line_seed(L, stock)
		if(!S)
			// Short of seeds at the start: more off the MegaSeed's shelf if it has them. Later on, the trays that have plants carry on and
			// the next pick makes up for it.
			if(length(L.trays) > length(empty) && (L.generation || !find_seed_vendor_for(L.species) || L.failures >= 4))
				return null
			return line_get_seeds_goal(L)
		var/obj/machinery/hydroponics/H = length(empty) ? nearest_of(empty) : claim_line_tray()
		if(!H)
			L.failures++
			return null
		return new /datum/bot_goal/botany_project_errand/plant_project_seed/line(H, S, L.species)
	return null //growing: the tray round looks after the trays

/// Fetching what its stat is helped by: what Chemistry has left on the counter, and the order to Chemistry for it, once.
/datum/bot_brain/proc/line_chems_goal(datum/botany_line/L)
	if(L.final)
		return null
	for(var/reagent in L.boosters())
		if(carried_reagent_holder(reagent, bot_booster_dose(reagent)))
			continue
		var/obj/item/reagent_containers/loose = find_loose_reagent(reagent, bot_booster_dose(reagent))
		if(loose && world.time >= next_chem_pickup)
			next_chem_pickup = world.time + 90 SECONDS //one that can't be got to isn't tried every few seconds
			return new /datum/bot_goal/botany_project_errand/botany_pickup(loose)
	if(!L.asked_chems)
		line_ask_for_chems(L)
	return null

/// The nearest of some things to it.
/datum/bot_brain/proc/nearest_of(list/things)
	var/atom/best
	var/best_dist
	for(var/atom/A as anything in things)
		var/d = get_dist(owner, A)
		if(!best || d < best_dist)
			best = A
			best_dist = d
	return best

/// The seed to plant next in a line: its stock; at the very start, the best plain seed of the species in the bag.
/datum/bot_brain/proc/best_line_seed(datum/botany_line/L, list/stock)
	if(length(stock))
		return stock[1]
	var/obj/item/seeds/best
	var/best_s = -1
	for(var/obj/item/seeds/S as anything in carried_seeds())
		if(!bot_seed_is_plain(S, L.species))
			continue
		var/s = L.score_of(bot_seed_stats(S))
		if(s > best_s)
			best = S
			best_s = s
	if(best)
		L.stock += best //the seeds it has to go on are the stock now
		for(var/obj/item/seeds/S as anything in carried_seeds())
			if(S != best && bot_seed_is_plain(S, L.species) && length(L.stock) < L.trays_wanted + BOT_LINE_STOCK_SPARE)
				L.stock += S
	return best

/// No seeds for the line: from the MegaSeed, as many as the trays and spares want.
/datum/bot_brain/proc/line_get_seeds_goal(datum/botany_line/L)
	var/obj/machinery/vending/hydroseeds/V = find_seed_vendor_for(L.species)
	if(!V)
		L.failures += 2
		return null
	if(!length(vendor_stock(V, list(L.species))))
		if(is_botany_supply_blocked("hack"))
			L.failures += 2
			return null
		return new /datum/bot_goal/botany_project_errand/hack_seed_vendor(V)
	if(!can_afford_from(V, L.species)) //bot_knowledge.dm: broke, the line waits for payday
		L.failures += 2
		return null
	return new /datum/bot_goal/botany_project_errand/buy_project_seeds(V, L.species, L.trays_wanted)

/// An empty tray, or a young ordinary crop to dig out, that isn't one of the line's already.
/datum/bot_brain/proc/claim_line_tray()
	var/obj/machinery/hydroponics/best
	var/best_score
	for(var/obj/machinery/hydroponics/H as anything in bot_instances_of(/obj/machinery/hydroponics))
		if(!is_workplace_tray(H) || is_project_tray(H) || is_line_tray(H) || tray_reserved_by_other(H))
			continue
		var/score
		if(!H.myseed || H.dead)
			score = 1
		else if(!H.harvest)
			score = 10 + H.age
		else
			continue
		score += get_dist(owner, H) / 10
		if(!best || score < best_score)
			best = H
			best_score = score
	return best

/// Called when a line's seed went into a tray.
/datum/botany_line/proc/tray_planted(obj/machinery/hydroponics/H, obj/item/seeds/S)
	trays |= H
	stock -= S
	scans -= H
	lots -= H
	boosted -= H
	replant -= H

// --- analysing and harvesting a line's tray, from the tray visit (care_for_tray, tend_hydroponics.dm) ---

/datum/bot_brain/proc/line_needs_scan(obj/machinery/hydroponics/H)
	return botany_line && (H in botany_line.trays) && !(H in botany_line.scans) && carried_analyzer()

/// One click of the plant analyzer on a ripe tray: the stats it reads are what's remembered for picking the best.
/datum/bot_brain/proc/line_scan(obj/machinery/hydroponics/H)
	var/obj/item/plant_analyzer/A = carried_analyzer()
	if(!A || !H.myseed)
		return FALSE
	bot_log(src, "analysing the [H.myseed.plantname] in [H]")
	if(!botany_use(A, H))
		return FALSE
	if(QDELETED(H) || !H.myseed)
		return TRUE
	var/list/st = bot_seed_stats(H.myseed)
	botany_line.scans[H] = st
	bot_log(src, "[H.myseed.plantname] in [H]: potency [st["potency"]], yield [st["yield"]], production [st["production"]], endurance [st["endurance"]] (score [round(botany_line.score_of(st), 0.1)])")
	return TRUE

/// The produce of the line's species the bot has on it or at its feet.
/datum/bot_brain/proc/line_produce_held()
	. = list()
	for(var/obj/item/G in owner.GetAllContents())
		var/obj/item/seeds/sd = G.bot_plant_seed()
		if(sd && sd.type == botany_line.species)
			. += G
	for(var/obj/item/G in get_turf(owner))
		var/obj/item/seeds/sd = G.bot_plant_seed()
		if(sd && sd.type == botany_line.species)
			. += G

/// What was just harvested from a tray of the line: the produce that wasn't there before.
/datum/bot_brain/proc/line_note_harvest(obj/machinery/hydroponics/H, list/before)
	var/list/lot = line_produce_held() - before
	if(!length(lot))
		return
	botany_line.lots[H] = lot
	if(!botany_line.first_lot_at)
		botany_line.first_lot_at = world.time
	bot_log(src, "[length(lot)] [botany_line.plantname] from [H] set aside")

// --- the selection: the best tray's produce through the seed extractor ---

/datum/bot_goal/botany_project_errand/breed_select

/datum/bot_goal/botany_project_errand/breed_select/resolve_target(datum/bot_brain/bot)
	target = bot.find_seed_extractor()

/datum/bot_goal/botany_project_errand/breed_select/get_strategies(datum/bot_brain/bot)
	return errand(list(new /datum/bot_step/room_for_packets(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/breed_select()))

/// The bag cleared out before the packets come, not after: with it nearly full and both hands taken, each packet the extractor put out set
/// the last one down "for a moment" to be picked up, five times for six packets, and the bag was cleared on the way out (Bot Shift
/// blockers13 run1, Reese Tanaka: 85 packet set-downs in three shifts, most of them here).
/datum/bot_step/room_for_packets
	var/asked = FALSE

/datum/bot_step/room_for_packets/execute(datum/bot_brain/bot)
	if(asked || !bot.bag_nearly_full())
		return GOAL_STEP_SUCCESS
	asked = TRUE
	var/datum/bot_goal/clear_bag/out = bot.clear_bag_goal()
	if(out && bot.suspend_goal_for(out))
		bot_log(bot, "no room on me for the seed packets - clearing out my bag first")
		return GOAL_STEP_PENDING
	return GOAL_STEP_SUCCESS

/datum/bot_goal/botany_project_errand/breed_select/on_give_up(datum/bot_brain/bot)
	if(bot.botany_line)
		bot.botany_line.failures++
	return ..()

/// A read tray's produce, left on the floor by the tray when there was no room on the bot for it, picked up before the selection. The
/// selection only puts what the bot has on it through the extractor. A botanist's harvest of tower-cap logs stayed on the floor, and the
/// selection left one tray after another out of the line for it, four give-ups in eight minutes (Bot Shift night7 run3, Jude Marlowe).
/datum/bot_goal/botany_project_errand/gather_lot

/datum/bot_goal/botany_project_errand/gather_lot/resolve_target(datum/bot_brain/bot)
	target = bot.botany_line?.loose_lot_piece(bot)

/datum/bot_goal/botany_project_errand/gather_lot/get_strategies(datum/bot_brain/bot)
	return errand(list(new /datum/bot_step/room_for_packets(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/gather_lot()))

/datum/bot_goal/botany_project_errand/gather_lot/on_give_up(datum/bot_brain/bot)
	bot.botany_line?.forget_loose_lots() //so it doesn't go back for them
	return ..()

/// A piece at a time off the floor around it.
/datum/bot_step/paced/gather_lot
	max_clicks = 20
	var/took = 0

/datum/bot_step/paced/gather_lot/start(datum/bot_brain/bot)
	took = 0
	return !!bot.botany_line

/datum/bot_step/paced/gather_lot/do_click(datum/bot_brain/bot)
	var/datum/botany_line/L = bot.botany_line
	if(!L)
		return FALSE
	for(var/obj/machinery/hydroponics/H as anything in L.lots)
		for(var/obj/item/G in L.lots[H])
			if(QDELETED(G) || !isturf(G.loc) || !bot.owner.Adjacent(G))
				continue
			if(!bot.has_room_for(G))
				bot_log(bot, "no room on me for [G]")
				return FALSE
			if(!bot.take_botany_item(G))
				return FALSE
			took++
			wait_for = rand(4, 8)
			return TRUE
	return FALSE

/datum/bot_step/paced/gather_lot/finish(datum/bot_brain/bot)
	return took ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Puts pieces of the best lot through the extractor until there are seeds enough for every tray and the spares, and takes them.
/datum/bot_step/paced/breed_select
	max_clicks = 30
	var/obj/machinery/seed_extractor/extractor
	/// The tray whose produce goes through it.
	var/obj/machinery/hydroponics/winner
	var/list/queue
	/// The packets the extractor has put out and it hasn't picked up yet.
	var/list/fresh
	/// The packets it has picked up (the line's stock now).
	var/list/got
	var/need = 0

/datum/bot_step/paced/breed_select/start(datum/bot_brain/bot)
	var/datum/botany_line/L = bot.botany_line
	extractor = bot.current_goal?.target
	if(!L || QDELETED(extractor) || !bot.owner.Adjacent(extractor))
		return FALSE
	winner = L.best_scanned_tray()
	if(!winner)
		return FALSE
	queue = list()
	fresh = list()
	got = list()
	// The best tray's produce first, then the next best's if the best was a thin harvest: a seed or two from a plant that bore one fruit
	// won't fill three trays.
	var/list/order = list()
	for(var/obj/machinery/hydroponics/H as anything in L.lots)
		if(L.scans[H])
			order += H
	var/list/held = bot.owner.GetAllContents()
	while(length(order))
		var/obj/machinery/hydroponics/top = order[1]
		for(var/obj/machinery/hydroponics/H as anything in order)
			if(L.score_of(L.scans[H]) > L.score_of(L.scans[top]))
				top = H
		order -= top
		for(var/obj/item/G in L.lots[top])
			if(!QDELETED(G) && (G in held))
				queue += G
	need = L.trays_wanted + BOT_LINE_STOCK_SPARE
	if(!length(queue))
		bot_log(bot, "none of the [L.plantname] from [winner] on me - leaving that tray out")
		L.lots -= winner
		return FALSE
	var/list/st = L.scans[winner]
	bot_log(bot, "the best [L.plantname] this round is [winner]'s: potency [st["potency"]], yield [st["yield"]], production [st["production"]], endurance [st["endurance"]] - taking seeds from it")
	return TRUE

/datum/bot_step/paced/breed_select/do_click(datum/bot_brain/bot)
	if(QDELETED(extractor) || !bot.owner.Adjacent(extractor))
		return FALSE
	while(length(fresh))
		var/obj/item/seeds/S = fresh[1]
		fresh.Cut(1, 2)
		if(QDELETED(S) || S.loc != extractor.loc)
			continue
		if(bot.take_botany_item(S))
			got += S
			wait_for = rand(4, 8) //a beat before the next pick-up: the packet and the next crop in the same breath was the gym's pickup_burst tell
		return TRUE
	if(length(got) >= need)
		return FALSE
	while(length(queue))
		var/obj/item/reagent_containers/food/snacks/grown/G = queue[1]
		queue.Cut(1, 2)
		if(QDELETED(G) || !(G in bot.owner.GetAllContents()))
			continue
		var/list/before = list()
		for(var/obj/item/seeds/S in extractor.loc)
			before += S
		bot_log(bot, "putting [G] through [extractor]")
		if(!bot.botany_use(G, extractor))
			continue
		for(var/obj/item/seeds/S in extractor.loc)
			if(!(S in before))
				fresh += S
		return TRUE
	return FALSE

/datum/bot_step/paced/breed_select/finish(datum/bot_brain/bot)
	var/datum/botany_line/L = bot.botany_line
	if(!L || !length(got))
		if(L)
			L.failures++
		return GOAL_STEP_FAIL
	var/list/old_stock = L.stock
	var/better = L.finish_generation(winner, got)
	// The first generation's seeds are the stock whatever they score, every starting packet being in a tray: "new stock" said better
	var/started_worse = L.generation == 1 && L.start_stats && L.stock_score < L.score_of(L.start_stats)
	bot_log(bot, "generation [L.generation] of the [L.plantname] line: [L.stock != old_stock ? (started_worse ? "new stock, worse than the seeds it started with (nothing else to plant)" : "new stock") : "kept the old stock"], [L.stock.len] seed\s, best so far [L.summary()]")
	bot.telemetry_event("breeding", list("species" = "[L.plantname]", "generation" = L.generation, "stat" = L.stat, "score" = L.stock_score, "better" = better))
	for(var/obj/item/held in bot.owner.held_items)
		if(bot.is_botany_tool(held))
			bot.put_away_botany(held)
	return GOAL_STEP_SUCCESS

/// A line planted: the seed goes into a tray, and the tray is the line's.
/datum/bot_goal/botany_project_errand/plant_project_seed/line/on_success(datum/bot_brain/bot)
	bot.botany_line?.tray_planted(target, seed)
	if(!QDELETED(target))
		bot.reserve_tray(target)
	return ..()

/datum/bot_goal/botany_project_errand/plant_project_seed/line/on_give_up(datum/bot_brain/bot)
	if(bot.botany_line)
		bot.botany_line.failures++
	return ..()

// ---------------------------------------------------------------------------------------------
// Showing it off
// ---------------------------------------------------------------------------------------------

/// The line's done: the best of it on the counter, and the radio told how far it's come.
/datum/bot_goal/botany_project_errand/show_off_line/resolve_target(datum/bot_brain/bot)
	target = bot.find_botany_counter() || bot.owner

/datum/bot_goal/botany_project_errand/show_off_line/get_strategies(datum/bot_brain/bot)
	if(target == bot.owner)
		return errand(list(new /datum/bot_step/paced/show_off_line()))
	return errand(list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/show_off_line()))

/datum/bot_step/paced/show_off_line
	var/announced = FALSE
	/// How many it still has to set down on the counter.
	var/left = 0

/datum/bot_step/paced/show_off_line/start(datum/bot_brain/bot)
	announced = FALSE
	left = 0
	return !!bot.botany_line

/datum/bot_step/paced/show_off_line/do_click(datum/bot_brain/bot)
	var/datum/botany_line/L = bot.botany_line
	if(!L)
		return FALSE
	if(!announced)
		announced = TRUE
		var/list/was = L.start_stats
		var/list/now = L.best_stats || L.stock_stats
		if(was && now)
			var/key = L.stat_key()
			var/what = L.stat == "bigger" ? "potency [was["potency"]] to [now["potency"]], yield [was["yield"]] to [now["yield"]]" : "[L.stat_name()] [was[key]] to [now[key]]"
			bot_say(bot.owner, ";Hydroponics has bred [L.plantname] over [L.generation] generations: [what]. Biggest ones are on the counter.")
		else
			bot_say(bot.owner, ";Hydroponics has bred some very fine [L.plantname]. Some on the counter.")
		return TRUE
	var/obj/structure/table/T = bot.current_goal?.target
	if(!istype(T) || !bot.owner.Adjacent(T) || left >= BOT_LINE_COUNTER_MAX)
		return FALSE
	var/on_counter = 0
	for(var/obj/item/G in T.loc)
		var/obj/item/seeds/sd = G.bot_plant_seed()
		if(sd && sd.type == L.species)
			on_counter++
	if(on_counter >= BOT_LINE_COUNTER_MAX)
		return FALSE
	var/obj/item/best
	var/best_s = -1
	for(var/obj/item/G in bot.line_produce_held())
		var/s = L.score_of(bot_seed_stats(G.bot_plant_seed()))
		if(s > best_s)
			best = G
			best_s = s
	if(!best)
		return FALSE
	left++
	bot_log(bot, "leaving [best] on [T] for anyone who wants one")
	return bot.use_item_on(best, T)

/datum/bot_step/paced/show_off_line/finish(datum/bot_brain/bot)
	if(bot.botany_line)
		bot.botany_line.shown_off = TRUE
	for(var/obj/item/held in bot.owner.held_items)
		if(bot.is_botany_tool(held))
			bot.put_away_botany(held)
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Handing them out
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// Not another round of handing out produce before this.
	var/next_hand_out_time = 0
	/// Weakref of somebody it has offered something to -> when.
	var/list/offered_to

/// A prize it could pass on: produce out of a project or a line (a showpiece, a gag; not what it keeps to throw at an attacker, and not a
/// line's lot waiting for its selection), or a crop bred up to a good size.
/datum/bot_brain/proc/spare_showpiece()
	for(var/obj/item/reagent_containers/food/snacks/grown/G in owner.GetAllContents())
		if(!G.seed || is_line_lot(G))
			continue
		var/datum/botany_recipe/R = bot_botany_recipe_of(G)
		if(R)
			if((R.use == "show" || R.use == "joke") && bot_recipe_is_harmless(R))
				return G
		else if(G.seed.potency >= 55 && (G.seed.type in GLOB.bot_botany_crops) && !bot_seed_is_experimental(G.seed))
			return G
	return null

/// A recipe whose reagent genes are nothing worse than food, medicine, a gag lubricant or a drink: fit to put in somebody's hands.
/proc/bot_recipe_is_harmless(datum/botany_recipe/R)
	for(var/list/pair in R.genes)
		var/gene = pair[1]
		if(ispath(gene, /datum/plant_gene))
			continue
		if(!(ispath(gene, /datum/reagent/consumable) || ispath(gene, /datum/reagent/medicine) || ispath(gene, /datum/reagent/lube)) || ispath(gene, /datum/reagent/consumable/condensedcapsaicin))
			return FALSE
	return TRUE

/// Somebody close by who'd take one: awake, nobody it has a quarrel with, and not offered something lately.
/datum/bot_brain/proc/someone_to_offer_to()
	for(var/mob/living/carbon/human/H in view(5, owner))
		if(H == owner || H.stat != CONSCIOUS || H.incapacitated() || bot_is_wanted(H) || trusts_not(H))
			continue
		var/until = LAZYACCESS(offered_to, WEAKREF(H))
		if(until && until > world.time)
			continue
		return H
	return null

/datum/bot_duty/hand_out_produce
	name = "handing out what it grew"
	jobs = list("Botanist")
	tier = BOT_DUTY_LEISURE
	pastime = TRUE
	priority = 1
	interval_min = 100
	interval_max = 300

/datum/bot_duty/hand_out_produce/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_hand_out_time)
		return FALSE
	var/obj/item/G = bot.spare_showpiece()
	if(!G)
		return FALSE
	var/mob/living/carbon/human/who = bot.someone_to_offer_to()
	if(!who)
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/offer_produce(who, G))

/// Walks up to somebody and sets one down for them, the way anything is passed over in this game (lend_tool(), bot_chatter.dm).
/datum/bot_goal/offer_produce
	var/obj/item/offered

/datum/bot_goal/offer_produce/New(mob/living/who, obj/item/I)
	. = ..()
	target = who
	offered = I

/datum/bot_goal/offer_produce/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/botany_errand/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/offer_produce())
	return list(S)

/datum/bot_goal/offer_produce/on_give_up(datum/bot_brain/bot)
	bot.next_hand_out_time = world.time + 2 MINUTES

/datum/bot_step/offer_produce/execute(datum/bot_brain/bot)
	var/datum/bot_goal/offer_produce/G = bot.current_goal
	var/mob/living/who = G?.target
	var/obj/item/I = G?.offered
	if(!istype(G) || QDELETED(who) || QDELETED(I) || who.stat != CONSCIOUS || get_dist(bot.owner, who) > 2 || !(I in bot.owner.GetAllContents()))
		return GOAL_STEP_FAIL
	if(!bot.ready_in_hand(I))
		return GOAL_STEP_FAIL
	bot.human_pause(who)
	bot_say(bot.owner, pick("Here, have one. I grew it myself.", "Try one of these, fresh from Hydroponics.", "Want one? They came out well."))
	bot.hand_beat()
	if(QDELETED(I) || !(I in bot.owner.held_items) || QDELETED(who))
		return GOAL_STEP_FAIL
	bot.owner.dropItemToGround(I)
	LAZYSET(bot.offered_to, WEAKREF(who), world.time + 10 MINUTES)
	bot.next_hand_out_time = world.time + rand(3 MINUTES, 6 MINUTES)
	bot_log(bot, "gave [who] [I]")
	bot_tally("produce handed out")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Chems for the line: what hydroponics.dm's applyChemicals() does with them
// ---------------------------------------------------------------------------------------------
//
// Saltpetre: potency +floor(units / 2), and a chance of production speed +1 (one in 100 of the dose). Diethylamine: yield +floor(units / 50)
// in ONE pour: round() with one argument rounds down in this BYOND (round(0.6) is 0), so the NutriMax's 30u bottles of it do nothing at all
// and a pour has to be 50u out of a beaker. Both stay in the seed, so the seeds that come out of the tray have them too, and the line
// carries them from one generation to the next. Both are Chemistry's to make (an order on GLOB.bot_chem_orders, bot_collabs.dm).

/// What each booster is poured at, in units.
/proc/bot_booster_dose(reagent)
	if(ispath(reagent, /datum/reagent/saltpetre))
		return 20
	return 50

/// What a line's stat is helped by.
/datum/botany_line/proc/boosters()
	switch(stat)
		if("potency", "production")
			return list(/datum/reagent/saltpetre)
		if("yield")
			return list(/datum/reagent/diethylamine)
		if("bigger")
			return list(/datum/reagent/saltpetre, /datum/reagent/diethylamine)
	return list()

/// An order to Chemistry for label, to be left on Hydroponics' counter, unless the same one is already waiting (a line that started while
/// the last one's saltpetre never came would put a second on the list).
/proc/bot_order_from_chemistry(label)
	for(var/list/order as anything in GLOB.bot_chem_orders)
		if(order["label"] == label && order["area"] == /area/hydroponics)
			return FALSE
	GLOB.bot_chem_orders += list(list("label" = label, "area" = /area/hydroponics, "by" = "Hydroponics"))
	return TRUE

/// The brews Chemistry can make to order for a line: saltpetre (potassium, nitrogen and oxygen, 1:1:3) and diethylamine (ammonia, from
/// hydrogen and nitrogen 3:1, then ethanol on it, 1:1). Added to its list the first time a line asks for one.
/proc/bot_register_botany_brews()
	var/list/brews = GLOB.vars["bot_brews"] //by name: Chemistry's list is another file's (goals/chem_lab.dm)
	if(!islist(brews))
		return
	var/have_saltpetre = FALSE
	var/have_diethylamine = FALSE
	for(var/list/brew in brews)
		if(brew["label"] == "saltpetre")
			have_saltpetre = TRUE
		if(brew["label"] == "diethylamine")
			have_diethylamine = TRUE
	if(!have_saltpetre)
		brews += list(list("label" = "saltpetre", "reagent" = /datum/reagent/saltpetre, "kind" = "order", "form" = "beaker", "stages" = list(
			list("add", list(/datum/reagent/potassium = 20, /datum/reagent/nitrogen = 20, /datum/reagent/oxygen = 60)),
		)))
	if(!have_diethylamine)
		brews += list(list("label" = "diethylamine", "reagent" = /datum/reagent/diethylamine, "kind" = "order", "form" = "beaker", "stages" = list(
			list("add", list(/datum/reagent/hydrogen = 45, /datum/reagent/nitrogen = 15)),
			list("add", list(/datum/reagent/consumable/ethanol = 45)),
		)))

/// A container the bot has with at least `min` units of reagent in it, one it can pour out of.
/datum/bot_brain/proc/carried_reagent_holder(reagent, min)
	for(var/obj/item/reagent_containers/C in owner.GetAllContents())
		if(C.is_drainable() && C.reagents?.get_reagent_amount(reagent) >= min)
			return C
	return null

/// One left lying about (a beaker Chemistry brought over) with at least `min` units of reagent in it.
/datum/bot_brain/proc/find_loose_reagent(reagent, min)
	glance_at_items()
	for(var/obj/item/reagent_containers/C as anything in bot_instances_of(/obj/item/reagent_containers/glass))
		if(isturf(C.loc) && botany_in_reach(C) && C.reagents?.get_reagent_amount(reagent) >= min && knows_of(C))
			return C
	return null

/// What to pour on a line's tray right now, as list(container, reagent), or null: its stat's booster, once a generation, while the plant is
/// young and not on its last crop.
/datum/bot_brain/proc/line_boost_for(obj/machinery/hydroponics/H)
	var/datum/botany_line/L = botany_line
	if(!L || L.final || !(H in L.trays) || !H.myseed || H.dead || H.harvest || (H in L.boosted))
		return null
	for(var/reagent in L.boosters())
		var/obj/item/reagent_containers/C = carried_reagent_holder(reagent, bot_booster_dose(reagent))
		if(C)
			return list(C, reagent)
	return null

/// Sets how much a click pours (using the container in hand cycles the amounts, as a player does) and pours it on the tray.
/datum/bot_brain/proc/pour_dose(obj/item/reagent_containers/C, obj/machinery/hydroponics/H, want)
	if(want in C.possible_transfer_amounts)
		for(var/i in 1 to length(C.possible_transfer_amounts))
			if(C.amount_per_transfer_from_this == want || !toggle_in_hand(C))
				break
	bot_log_verbose(src, "[C] set to pour [C.amount_per_transfer_from_this]u, has [C.reagents.total_volume]u")
	return botany_use(C, H)

/// One pour of a booster (chemical Chemistry made for the stat) on a line's tray: `boost` is list(container, reagent); TRUE if it
/// poured.
/datum/bot_brain/proc/line_pour_boost(list/boost, obj/machinery/hydroponics/H)
	var/obj/item/reagent_containers/C = boost[1]
	var/reagent = boost[2]
	var/datum/botany_line/L = botany_line
	var/datum/reagent/R = reagent
	bot_log(src, "pouring [bot_booster_dose(reagent)]u of [initial(R.name)] on the [H.myseed?.plantname] in [H] to push its [L.stat_name()]")
	L.boosted += H
	return pour_dose(C, H, bot_booster_dose(reagent))

/// Asks Chemistry for what the line's stat is helped by, one order each (the NutriMax has neither).
/datum/bot_brain/proc/line_ask_for_chems(datum/botany_line/L)
	L.asked_chems = TRUE
	bot_register_botany_brews()
	for(var/reagent in L.boosters())
		var/label = ispath(reagent, /datum/reagent/saltpetre) ? "saltpetre" : "diethylamine"
		if(bot_order_from_chemistry(label))
			bot_log(src, "asked Chemistry for [label] for the [L.plantname] line")
	bot_say(owner, ";Chemistry, could Hydroponics get a beaker of [L.stat == "yield" ? "diethylamine" : "saltpetre"][L.stat == "bigger" ? " and one of diethylamine" : ""]? It's for breeding the [L.plantname].")

// ---------------------------------------------------------------------------------------------
// A mutant that bears nothing
// ---------------------------------------------------------------------------------------------
//
// A mutation rolls a new species' yield by hardmutate(): wheat's four can come out zero, and a ripe plant with no yield gives "You fail
// to harvest anything useful" and is gone (update_tray()), species and all. A person with a plant analyzer sees it coming and puts
// diethylamine on it first (a whole 30u bottle: yield +1), so the harvest has something in it.

/datum/bot_brain
	/// Tray -> weakref of the plant the analyzer last read there (projects: lines keep their own scans).
	var/list/scanned_trays
	/// Trays already given their dose.
	var/list/yield_fixed
	/// A beaker of Chemistry's is gone for when it was last tried.
	var/next_chem_pickup = 0
	/// Tray -> when it stops being held for the fix.
	var/list/yield_hold_until
	/// Not another ask to Chemistry for diethylamine before this.
	var/next_yield_ask = 0

/// What the analyzer says the yield of a plant in this tray is, if it has read it: a line's scan, or a project tray's read.
/datum/bot_brain/proc/known_yield(obj/machinery/hydroponics/H)
	if(!H.myseed || H.dead)
		return null
	if(botany_line && (H in botany_line.trays))
		var/list/st = botany_line.scans[H]
		return st ? st["yield"] : null
	if(LAZYACCESS(scanned_trays, H) == WEAKREF(H.myseed))
		return H.myseed.yield
	return null

/// A project's tray that has become what the project wanted, and is ripe: read it before it's harvested.
/datum/bot_brain/proc/project_needs_scan(obj/machinery/hydroponics/H)
	if(!botany_project || is_line_tray(H) || project_tray_role(H) != "grow" || H.myseed.get_gene(/datum/plant_gene/trait/repeated_harvest))
		return FALSE
	return LAZYACCESS(scanned_trays, H) != WEAKREF(H.myseed) && carried_analyzer()

/// One click of the plant analyzer on a project's mutant tray, in case it bears nothing (yield_fix_for()).
/datum/bot_brain/proc/project_scan(obj/machinery/hydroponics/H)
	var/obj/item/plant_analyzer/A = carried_analyzer()
	if(!A || !H.myseed)
		return FALSE
	bot_log(src, "analysing the [H.myseed.plantname] in [H] before harvesting it")
	if(!botany_use(A, H))
		return FALSE
	if(!QDELETED(H) && H.myseed)
		LAZYSET(scanned_trays, H, WEAKREF(H.myseed))
		bot_log(src, "[H.myseed.plantname] in [H]: yield [H.myseed.yield]")
	return TRUE

/// A ripe plant the analyzer says bears nothing: list(container, reagent) of what fixes it, if it has any.
/datum/bot_brain/proc/yield_fix_for(obj/machinery/hydroponics/H)
	if(known_yield(H) != 0 || (H in yield_fixed) || H.myseed.get_gene(/datum/plant_gene/trait/repeated_harvest))
		return null
	var/obj/item/reagent_containers/C = carried_reagent_holder(/datum/reagent/diethylamine, bot_booster_dose(/datum/reagent/diethylamine))
	return C ? list(C, /datum/reagent/diethylamine) : null

/// Pours diethylamine on a ripe plant that would bear nothing (yield_fix_for()): `fix` is list(container, reagent).
/datum/bot_brain/proc/pour_yield_fix(list/fix, obj/machinery/hydroponics/H)
	var/reagent = fix[2]
	var/dose = bot_booster_dose(reagent)
	var/datum/reagent/R = reagent
	bot_log(src, "the [H.myseed.plantname] in [H] would bear nothing: pouring [dose]u of [initial(R.name)] on it first")
	LAZYADD(yield_fixed, H)
	return pour_dose(fix[1], H, dose)

/// A ripe plant that bears nothing, with no diethylamine in the bag yet: Chemistry has been asked, and it is not harvested for a few minutes
/// while that beaker may turn up (a harvest of nothing loses the species).
/datum/bot_brain/proc/yield_held(obj/machinery/hydroponics/H)
	if(known_yield(H) != 0 || (H in yield_fixed) || H.myseed.get_gene(/datum/plant_gene/trait/repeated_harvest) || yield_fix_for(H))
		return FALSE
	var/until = LAZYACCESS(yield_hold_until, H)
	if(!until)
		until = world.time + 3 MINUTES
		LAZYSET(yield_hold_until, H, until)
	return world.time < until

/// For the project or the line to ask before anything else: is a ripe plant waiting on a beaker of diethylamine? The order to Chemistry once
/// (six minutes apart), and the beaker picked up when it is on the counter.
/datum/bot_brain/proc/waiting_on_yield_fix()
	for(var/obj/machinery/hydroponics/H as anything in bot_instances_of(/obj/machinery/hydroponics))
		if(!is_workplace_tray(H) || !H.myseed || H.dead || !H.harvest || !is_project_tray(H) || !yield_held(H))
			continue
		var/obj/item/reagent_containers/loose = find_loose_reagent(/datum/reagent/diethylamine, bot_booster_dose(/datum/reagent/diethylamine))
		if(loose && world.time >= next_chem_pickup)
			next_chem_pickup = world.time + 90 SECONDS
			return new /datum/bot_goal/botany_project_errand/botany_pickup(loose)
		if(world.time > next_yield_ask)
			next_yield_ask = world.time + 6 MINUTES
			bot_register_botany_brews()
			bot_order_from_chemistry("diethylamine")
			bot_log(src, "asked Chemistry for diethylamine: the [H.myseed.plantname] in [H] would bear nothing")
			bot_say(owner, ";Chemistry, could Hydroponics get a beaker of diethylamine? A plant here would bear nothing.")
		return null
	return null

#undef BOT_LINE_COUNTER_MAX
#undef BOT_HOP_COST
#undef BOT_LINE_STOCK_SPARE
#undef BOT_LINE_SELECT_WAIT
#undef BOT_LINE_LIFE
