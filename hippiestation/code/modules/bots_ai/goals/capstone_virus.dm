// Capstone 9 of CAPSTONE_SCOPE_2026-11-29: a custom virus, a healing strain for Medbay with four symptoms the Virologist chose. The saboteur
// and the powergamer (goals/sabotage_virus.dm, goals/powergame.dm) drop plasma into one beaker and take whatever comes; this is the way
// a Virologist who knows the lab builds a strain:
//
//  1. The flu culture and the plasma out of the virus fridge, a dropper if there's one about (a drop of plasma is enough to make a virus
//     take on a new symptom, level 4 to 6: mix_virus_3; a bottle pours no less than five).
//  2. A test: a little of the flu in a beaker, a drop of plasma, and the beaker into the PanDEMIC to read what it's become. A symptom
//     that does good (GLOB.bot_good_symptoms, goals/powergame.dm) and isn't in the collection yet gets a culture bottle printed off it;
//     anything else is emptied out (the PanDEMIC's "empty and eject"). About a third of the level 4-6 symptoms are worth keeping.
//  3. Four kept: a little of each poured together in the beaker, which merges them into one virus (blood's on_merge(), Advance_Mix()),
//     its name changed on the PanDEMIC, two culture bottles printed of it.
//  4. The bottles to Medbay's fridge (or left in Virology's), and the station told what it does.
//
// The flu's cough stays on every one of them: harmless. Once a shift, for a Virologist past ten minutes in, not a saboteur.
//
// Entry point: the duty healing_strain (Virologists), which starts the goal healing_strain; its one staged step walks through the stages above.

/// Good symptoms in one strain for it to count.
#define BOT_STRAIN_GOAL 4
/// Tests before it gives the strain up for the shift.
#define BOT_STRAIN_TESTS 40
/// Pours of the kept cultures into one strain: a good symptom lost to the symptom limit is poured again (a culture bottle's 20u does three).
#define BOT_STRAIN_MIXES 3

GLOBAL_VAR_INIT(bot_strain_made, FALSE)

/datum/bot_brain
	/// Whether this Virologist has had its go at a healing strain this shift.
	var/strain_tried = FALSE

/// The good symptoms in a virus, by type.
/proc/bot_virus_good_types(datum/disease/advance/D)
	. = list()
	for(var/datum/symptom/S as anything in D?.symptoms)
		if(GLOB.bot_good_symptoms[S.type])
			. |= S.type

/datum/bot_duty/healing_strain
	name = "breeding a healing virus"
	jobs = list("Virologist")
	priority = 6
	interval_min = 600
	interval_max = 1200

/// Once a shift for a Virologist ten minutes in (not a saboteur or a traitor): breeding a healing virus, if there's a virus fridge and a free PanDEMIC.
/datum/bot_duty/healing_strain/try_start(datum/bot_brain/bot)
	if(bot.strain_tried || GLOB.bot_strain_made || bot.saboteur || bot.is_bot_traitor() || bot.state != BOT_STATE_WANDER)
		return FALSE
	if(!bot.gym_run && world.time < SSticker.round_start_time + 10 MINUTES)
		return FALSE
	var/obj/machinery/smartfridge/F = bot.virus_fridge() //goals/sabotage_virus.dm: the flu and the plasma in it
	var/obj/machinery/computer/pandemic/P = bot.nearest_pandemic()
	if(!F || !P || P.beaker)
		return FALSE
	bot.strain_tried = TRUE
	return bot.assign_goal(new /datum/bot_goal/healing_strain(F, P))

/datum/bot_goal/healing_strain
	lawful = TRUE
	doing = "working on a virus"
	holds_for_calls = TRUE
	/// The virus fridge: the flu and the plasma come from it, the strain goes to it.
	var/obj/machinery/smartfridge/fridge
	/// The PanDEMIC the cultures are read and copied on.
	var/obj/machinery/computer/pandemic/pandemic
	var/obj/item/reagent_containers/glass/beaker/test
	/// Symptom type -> its culture bottle
	var/list/kept = list()
	/// Tests done (BOT_STRAIN_TESTS at most).
	var/tests = 0
	var/datum/disease/advance/strain
	/// The last bottle of flu it had (for the log if it loses it).
	var/obj/item/reagent_containers/last_flu
	/// Trips for more plasma lying about.
	var/plasma_fetches = 0
	var/strain_name
	/// Pours of the kept cultures so far (BOT_STRAIN_MIXES at most)
	var/mixes = 0
	/// Goes for the dropper in sight (two at most)
	var/dropper_fetches = 0

/datum/bot_goal/healing_strain/New(obj/machinery/smartfridge/F, obj/machinery/computer/pandemic/P)
	. = ..()
	fridge = F
	pandemic = P
	target = F

/// One staged step that does the whole job (staged_work(), below).
/datum/bot_goal/healing_strain/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Its test beaker out of the PanDEMIC, if it's still in.
/datum/bot_goal/healing_strain/on_give_up(datum/bot_brain/bot)
	if(!QDELETED(pandemic) && pandemic.beaker == test && bot.owner.Adjacent(pandemic))
		bot.press(pandemic, "eject_beaker")

/// A bottle it's carrying with a flu culture in it that has no good symptom yet.
/datum/bot_brain/proc/strain_flu()
	for(var/obj/item/reagent_containers/glass/bottle/B in owner.GetAllContents())
		var/datum/disease/advance/D = bot_virus_in(B)
		if(D && !length(bot_virus_good_types(D)) && B.reagents.total_volume > 0)
			return B
	return null

/// A container it's carrying with plasma in it and no blood.
/datum/bot_brain/proc/strain_plasma()
	for(var/obj/item/reagent_containers/C in owner.GetAllContents(/obj/item/reagent_containers))
		if(C.reagents?.get_reagent_amount(/datum/reagent/toxin/plasma) >= 1 && !C.reagents.has_reagent(/datum/reagent/blood))
			return C
	return null

/// Picks up what the PanDEMIC put out on its tile: the beaker ejected, a culture bottle printed.
/datum/bot_goal/healing_strain/proc/take_from_pandemic(datum/bot_brain/bot, obj/item/I)
	if(QDELETED(I) || !isturf(I.loc))
		return FALSE
	// A hand for it: what's held goes in the bag (not down on the floor: the flu culture was set down that way and lost, gym 2026-11-29)
	for(var/obj/item/held in bot.owner.held_items)
		if(bot.owner.get_empty_held_indexes())
			break
		bot.put_away(held, allow_equip = FALSE)
	return bot.take_in_hand(I) && bot.is_carried(I)

/datum/bot_goal/healing_strain/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(pandemic) || (pandemic.stat & (NOPOWER|BROKEN)))
		return GOAL_STEP_FAIL
	switch(step.stage)
		if("start")
			// The makings out of the fridge (the saboteur's own step does the buttons), a beaker, a dropper if one's close
			// Back here after fetching something (a suspended goal starts its step over): the flu may be in the PanDEMIC being copied
			var/flu_in_machine = pandemic.beaker && pandemic.beaker != test && bot_virus_in(pandemic.beaker)
			if(!(bot.strain_flu() || flu_in_machine) || !bot.strain_plasma())
				if(QDELETED(fridge))
					return GOAL_STEP_FAIL
				if(!H.Adjacent(fridge))
					return step.go_to(bot, fridge)
				target = fridge
				var/datum/bot_step/take_virus_makings/T = new
				if(T.execute(bot) != GOAL_STEP_SUCCESS)
					return GOAL_STEP_FAIL
			if(QDELETED(test) || !bot.is_carried(test))
				test = bot.find_empty_beaker()
			if(!test)
				var/obj/item/reagent_containers/glass/beaker/B = bot.find_lawful_item(/obj/item/reagent_containers/glass/beaker, 15)
				if(!B || ++step.tries > 3)
					return GOAL_STEP_FAIL
				return step.fetch(bot, B)
			if(!(locate(/obj/item/reagent_containers/dropper) in H.GetAllContents()))
				var/obj/item/reagent_containers/dropper/D
				for(var/obj/item/reagent_containers/dropper/each in view(7, H)) //the lab's own, in sight: not one of the registry's types
					if(isturf(each.loc))
						D = each
						break
				// Its own count: the walk to the fridge and the beaker's fetch had used up the step's tries by here, the dropper was never
				// fetched, and every test took 5u of plasma: "out of plasma after 18 tests" in 4 of the night's 30 runs (night 2026-12-05)
				if(D && dropper_fetches < 2)
					dropper_fetches++
					return step.fetch(bot, D)
			bot_log(bot, "STRAIN: starting on a healing virus at [pandemic][(locate(/obj/item/reagent_containers/dropper) in H.GetAllContents()) ? ", a drop of plasma at a time" : ""]")
			target = pandemic
			step.tries = 0
			step.stage = "test"
			return step.again(bot, 5)
		if("test")
			step.actions = 0 //each test is a few looks: the staged step's cap is for one that's stuck
			if(length(kept) >= BOT_STRAIN_GOAL)
				step.stage = "mix"
				return step.again(bot, 5)
			if(tests >= BOT_STRAIN_TESTS)
				bot_log(bot, "STRAIN: gave up after [tests] tests, [length(kept)] good symptom\s kept")
				return length(kept) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
			if(!H.Adjacent(pandemic))
				return step.go_to(bot, pandemic)
			step.tries = 0 //there: the walks back after a fetch don't add up
			// A fresh flu culture under way: the old bottle's in the PanDEMIC
			var/obj/item/reagent_containers/in_machine = pandemic.beaker
			if(in_machine && in_machine != test && bot_virus_in(in_machine) && !length(bot_virus_good_types(bot_virus_in(in_machine))))
				return print_culture_of(bot, step, in_machine, "flu")
			var/obj/item/reagent_containers/flu = bot.strain_flu()
			var/obj/item/reagent_containers/plasma = bot.strain_plasma()
			if(!plasma)
				// More in the room (a bottle on a table, the Hippie map's ground sheets)?
				for(var/obj/item/reagent_containers/C in view(7, H))
					if(isturf(C.loc) && C.reagents?.get_reagent_amount(/datum/reagent/toxin/plasma) >= 1 && !C.reagents.has_reagent(/datum/reagent/blood) && plasma_fetches < 6)
						plasma_fetches++
						step.tries = 0
						return step.fetch(bot, C)
				bot_log(bot, "STRAIN: out of plasma after [tests] tests, [length(kept)] kept")
				if(length(kept) >= 2)
					step.stage = "mix"
					return step.again(bot, 5)
				return GOAL_STEP_FAIL
			if(flu)
				last_flu = flu
			if(!flu)
				bot_log(bot, "STRAIN: the flu was [last_flu] at [last_flu?.loc] ([last_flu?.loc?.loc]), [last_flu?.reagents?.total_volume]u, [bot_virus_symptoms(bot_virus_in(last_flu))]")
				var/list/bottles = list()
				for(var/obj/item/reagent_containers/glass/bottle/B in H.GetAllContents())
					bottles += "[B] [B.reagents.total_volume]u [bot_virus_symptoms(bot_virus_in(B))]"
				bot_log(bot, "STRAIN: no flu culture left: [english_list(bottles)]")
				return GOAL_STEP_FAIL
			if(QDELETED(test) || !bot.is_carried(test))
				bot_log(bot, "STRAIN: lost the test beaker ([test ? test.loc : "gone"])")
				return GOAL_STEP_FAIL
			// Running low on flu: a fresh culture off the PanDEMIC first
			if(flu.reagents.total_volume < 6)
				return print_culture_of(bot, step, flu, "flu")
			bot.human_pause(test)
			bot_log_verbose(bot, "STRAIN: [flu] has [flu.reagents.total_volume]u")
			flu.reagents.trans_to(test, 4, transfered_by = H)
			var/drop = (locate(/obj/item/reagent_containers/dropper) in H.GetAllContents()) ? 1 : 5 //a dropper's drop, or the least a bottle pours
			plasma.reagents.trans_to(test, drop, transfered_by = H)
			tests++
			step.stage = "read"
			return step.again(bot, 1 SECONDS)
		if("read")
			if(!pandemic.beaker)
				if(!bot.ready_in_hand(test))
					return GOAL_STEP_FAIL
				bot.use_item_on(test, pandemic) //in, and the screen shows what's in it
				if(pandemic.beaker != test)
					return GOAL_STEP_FAIL
				return step.again(bot, rand(10, 20))
			var/datum/disease/advance/D = bot_virus_in(test)
			var/list/good = bot_virus_good_types(D)
			var/new_one
			for(var/T in good)
				if(!kept[T])
					new_one = T
					break
			if(new_one)
				if(pandemic.wait)
					return step.again(bot, 1 SECONDS)
				bot.press(pandemic, "create_culture_bottle", list("index" = 1))
				var/obj/item/reagent_containers/glass/bottle/B = locate() in get_turf(pandemic)
				if(B && bot_virus_in(B) && take_from_pandemic(bot, B))
					kept[new_one] = B
					var/datum/symptom/S = new_one
					bot_log(bot, "STRAIN: test [tests] gave [initial(S.name)]: kept ([length(kept)] of [BOT_STRAIN_GOAL])")
					bot_tally("virus symptoms kept")
			else
				bot_log(bot, "STRAIN: test [tests]: [bot_virus_symptoms(D)], emptied")
			bot.press(pandemic, "empty_eject_beaker")
			if(!take_from_pandemic(bot, test))
				return GOAL_STEP_FAIL
			step.stage = "test"
			return step.again(bot, 5)
		if("mix")
			if(!H.Adjacent(pandemic))
				return step.go_to(bot, pandemic)
			if(QDELETED(test) || !bot.is_carried(test) || test.reagents.total_volume)
				return GOAL_STEP_FAIL
			bot.human_pause(test)
			for(var/T in kept)
				var/obj/item/reagent_containers/glass/bottle/B = kept[T]
				if(!QDELETED(B) && bot.is_carried(B))
					B.reagents.trans_to(test, 8, transfered_by = H)
			strain = read_mix(test)
			var/list/good = bot_virus_good_types(strain)
			bot_log(bot, "STRAIN: mixed [length(kept)] cultures: [bot_virus_symptoms(strain)] ([length(good)] good)")
			// A good one lost in the pour (over the symptom limit the game drops one at random, AddSymptom()): emptied and poured again from the
			// cultures, as a player who reads the mix does. It bottled three good in 7 of the night's 21 full gyms (night 2026-12-05).
			if(length(good) < min(BOT_STRAIN_GOAL, length(kept)) && ++mixes < BOT_STRAIN_MIXES)
				bot_log(bot, "STRAIN: the mix lost a good symptom - emptying it to pour again")
				step.stage = "remix"
				return step.again(bot, 1 SECONDS)
			if(!bot.ready_in_hand(test))
				return GOAL_STEP_FAIL
			bot.use_item_on(test, pandemic)
			if(pandemic.beaker != test)
				return GOAL_STEP_FAIL
			strain_name = pick("Medbay Mender", "Second Wind", "Good Cough", "Stitchwork")
			bot.press(pandemic, "rename_disease", list("index" = 1, "name" = strain_name)) //the archive's copy: what the bottles print with
			step.stage = "bottle"
			step.tries = 0
			return step.again(bot, 3 SECONDS)
		if("remix")
			if(!H.Adjacent(pandemic))
				return step.go_to(bot, pandemic)
			if(pandemic.beaker && pandemic.beaker != test)
				return GOAL_STEP_FAIL
			if(!pandemic.beaker)
				if(!bot.ready_in_hand(test))
					return GOAL_STEP_FAIL
				bot.use_item_on(test, pandemic)
				if(pandemic.beaker != test)
					return GOAL_STEP_FAIL
				return step.again(bot, rand(10, 20))
			bot.press(pandemic, "empty_eject_beaker")
			if(!take_from_pandemic(bot, test))
				return GOAL_STEP_FAIL
			step.stage = "mix"
			return step.again(bot, 5)
		if("bottle")
			if(pandemic.wait)
				return step.again(bot, 1 SECONDS)
			bot.press(pandemic, "create_culture_bottle", list("index" = 1))
			var/obj/item/reagent_containers/glass/bottle/B = locate() in get_turf(pandemic)
			if(B)
				take_from_pandemic(bot, B)
			if(++step.tries < 2)
				return step.again(bot, 6 SECONDS)
			bot.press(pandemic, "eject_beaker")
			take_from_pandemic(bot, test)
			var/datum/disease/advance/made = bot_virus_in(test)
			var/list/good = bot_virus_good_types(made)
			var/names = bot_virus_symptoms(made)
			if(length(good) >= BOT_STRAIN_GOAL)
				GLOB.bot_strain_made = TRUE
				bot_log(bot, "CAPSTONE: virus strain [strain_name]: [names]")
				bot.telemetry_event("capstone", list("what" = "virus strain", "symptoms" = names))
				bot_tally("healing strains made")
			bot_say(H, ";[pick("Virology has a healing virus going, [strain_name]: [names]. Culture bottles in the fridge, ask if you want it.", "Made a virus that does you good: [names]. It's in Virology's fridge.")]")
			step.stage = "store"
			return step.again(bot, 5)
		if("store")
			// The strain's bottles into the fridge, the test cultures with them
			if(QDELETED(fridge))
				return GOAL_STEP_SUCCESS
			if(!H.Adjacent(fridge))
				return step.go_to(bot, fridge)
			for(var/obj/item/reagent_containers/glass/bottle/B in H.GetAllContents())
				var/datum/disease/advance/D = bot_virus_in(B)
				if(D && length(bot_virus_good_types(D)) && bot.ready_in_hand(B))
					bot.use_item_on(B, fridge)
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// The strain in the test beaker once the cultures are poured in (a proc of its own: the gym spoils a mix through it).
/datum/bot_goal/healing_strain/proc/read_mix(obj/item/reagent_containers/C)
	return bot_virus_in(C)

/// A fresh culture of `what` printed off the PanDEMIC: the bottle in, the button, the copy and the bottle out.
/datum/bot_goal/healing_strain/proc/print_culture_of(datum/bot_brain/bot, datum/bot_step/staged/step, obj/item/reagent_containers/C, what)
	if(pandemic.beaker && pandemic.beaker != C)
		bot.press(pandemic, "eject_beaker")
	if(!pandemic.beaker)
		if(!bot.ready_in_hand(C))
			bot_log(bot, "STRAIN: couldn't get [C] in hand for a fresh culture")
			return GOAL_STEP_FAIL
		bot.use_item_on(C, pandemic)
		if(pandemic.beaker != C)
			bot_log(bot, "STRAIN: [pandemic] wouldn't take [C] ([C.loc])")
			return GOAL_STEP_FAIL
		return step.again(bot, 1 SECONDS)
	if(pandemic.wait)
		return step.again(bot, 1 SECONDS)
	bot.press(pandemic, "create_culture_bottle", list("index" = 1))
	bot.press(pandemic, "empty_eject_beaker") //the dregs out
	take_from_pandemic(bot, C)
	var/obj/item/reagent_containers/glass/bottle/fresh
	for(var/obj/item/reagent_containers/glass/bottle/B in get_turf(pandemic))
		if(B != C && bot_virus_in(B))
			fresh = B
	if(!fresh || !take_from_pandemic(bot, fresh))
		bot_log(bot, "STRAIN: no fresh [what] culture to take ([fresh || "none printed"])")
		return GOAL_STEP_FAIL
	bot_log(bot, "STRAIN: a fresh [what] culture off [pandemic]")
	return step.again(bot, 5)

#undef BOT_STRAIN_GOAL
#undef BOT_STRAIN_TESTS
#undef BOT_STRAIN_MIXES
