// What Xenobiology's extracts are for (the user's ask, 2026-11-12: "full science"; goals/xenobiology.dm is the breeding and the
// harvest). A player in the lab doesn't leave the cores in the fridge: a drop of plasma on one, or of water, sets it off
// (reagents/chemistry/recipes/slime_extracts.dm), and the useful ones get made and used.
//
//  - Plasma: a sheet of the lab's through the grinder into a beaker (reagentgrinder/grind()). Water: a beaker under the sink.
//  - A dropper of it onto the extract, set down at its feet (dropper/afterattack(): five units, and one is all a reaction wants).
//  - What comes of it, by colour:
//      metal: metal sheets (plasma), or glass (water) when somebody's short of glass   -> the protolathe, which takes sheets for the
//      dark purple: plasma sheets; adamantine: adamantine; bluespace: a bluespace crystal   ore silo every lathe draws on
//      yellow: a slime power cell   -> left on a table in Robotics, for whoever wants a cell
//      purple: steroid   -> on a baby slime from the console, for one more extract out of it
//      red: mutator   -> on a slime from the console, for more new colours from its splits: breeding on purpose
//      cerulean: enhancer   -> on another extract, for one more use of it
//    The rest stay in the fridge: orange is fire, gold makes monsters, oil goes off, green and black turn people into slimes.
//  - Potions go on the slimes through the console (its potion slot: xenobio/attackby(), then the potion on the slime where the camera
//    sees it, XenoSlimeClickAlt()), so nobody goes into a pen for it.
//
// Entry point: the "using the slime extracts" duty (Scientist, Research Director; every 30-70 s): what an earlier activation made goes
// where it's wanted (xeno_extract/deliver), a potion in the bag goes on a slime or an extract (use_potion), else an extract worth using
// is set off (activate). All three run as one staged step (/datum/bot_step/staged below), a look at a time on a timer, each look
// deciding the next stage; a give-up rests the duty three minutes.

/// Colour -> the reagent that makes something useful of it.
GLOBAL_LIST_INIT(bot_extract_reagents, list(
	/obj/item/slime_extract/metal = /datum/reagent/toxin/plasma,
	/obj/item/slime_extract/darkpurple = /datum/reagent/toxin/plasma,
	/obj/item/slime_extract/adamantine = /datum/reagent/toxin/plasma,
	/obj/item/slime_extract/bluespace = /datum/reagent/toxin/plasma,
	/obj/item/slime_extract/yellow = /datum/reagent/toxin/plasma,
	/obj/item/slime_extract/purple = /datum/reagent/toxin/plasma,
	/obj/item/slime_extract/red = /datum/reagent/toxin/plasma,
	/obj/item/slime_extract/cerulean = /datum/reagent/toxin/plasma,
))

/// Potions it keeps for the slimes, or for an extract.
GLOBAL_LIST_INIT(bot_slime_potions, list(/obj/item/slimepotion/slime/steroid, /obj/item/slimepotion/slime/mutator, /obj/item/slimepotion/enhancer))

/datum/bot_brain
	var/extracts_used = 0
	var/potions_given = 0
	var/xeno_extract_rest_until = 0

/// The reagent this extract wants, if it's a colour worth using and it has a use left.
/proc/bot_extract_reagent(obj/item/slime_extract/E)
	if(!istype(E) || E.Uses <= 0)
		return null
	. = GLOB.bot_extract_reagents[E.type]
	if(istype(E, /obj/item/slime_extract/metal) && bot_mineral_wanted(MAT_GLASS))
		return /datum/reagent/water //somebody's short of glass: water makes glass of it

/// An extract worth using: one it carries, one lying about the lab, or one in the extract fridge.
/datum/bot_brain/proc/usable_extract()
	for(var/obj/item/slime_extract/E in owner.GetAllContents(/obj/item/slime_extract))
		if(bot_extract_reagent(E))
			return E
	for(var/obj/item/slime_extract/E as anything in bot_instances_of(/obj/item/slime_extract))
		if(QDELETED(E) || !bot_extract_reagent(E) || taken_by_another(E))
			continue
		var/turf/T = get_turf(E)
		if(!T || T.z != my_z() || !in_xenobiology(E))
			continue
		if(isturf(E.loc) || istype(E.loc, /obj/machinery/smartfridge))
			return E
	return null

/// A potion it has, and what it's for: TRUE if there's something to use it on.
/datum/bot_brain/proc/carried_slime_potion()
	for(var/path in GLOB.bot_slime_potions)
		var/obj/item/slimepotion/P = locate(path) in owner.GetAllContents(path)
		if(P)
			return P
	return null

/// What came out of an extract that wants taking somewhere: sheets and crystals for the protolathe, a power cell for Robotics.
/datum/bot_brain/proc/carried_extract_produce()
	for(var/obj/item/I in owner.GetAllContents())
		if(I.bot_extract_produce)
			return I
	return null

/// Marked on what an extract made, so it's known for what it is when it's being carried about.
/obj/item/var/bot_extract_produce = FALSE

/datum/bot_duty/xeno_extracts
	name = "using the slime extracts"
	jobs = list("Scientist", "Research Director")
	priority = 3
	interval_min = 300
	interval_max = 700

/datum/bot_duty/xeno_extracts/try_start(datum/bot_brain/bot)
	if(world.time < bot.xeno_extract_rest_until)
		return FALSE
	var/obj/item/produce = bot.carried_extract_produce()
	if(produce)
		return bot.assign_goal(new /datum/bot_goal/xeno_extract/deliver(produce))
	var/obj/item/slimepotion/potion = bot.carried_slime_potion()
	if(potion)
		var/datum/bot_goal/xeno_extract/use_potion/G = new(potion)
		if(bot.assign_goal(G))
			return TRUE
	var/obj/item/slime_extract/E = bot.usable_extract()
	return E ? bot.assign_goal(new /datum/bot_goal/xeno_extract/activate(E)) : FALSE

// ---------------------------------------------------------------------------------------------
// The errands: a stage at a time, each look deciding the next
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/xeno_extract
	lawful = TRUE
	doing = "working with the slime extracts"

/datum/bot_goal/xeno_extract/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/xeno_extract/on_give_up(datum/bot_brain/bot)
	bot.xeno_extract_rest_until = world.time + 3 MINUTES

/// The errand's own look: GOAL_STEP_PENDING by way of step.again(), or SUCCESS or FAIL.
/datum/bot_goal/proc/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	return GOAL_STEP_SUCCESS

/// A step that's a run of looks, each one the goal's staged_work(), on its own timer.
/datum/bot_step/staged
	/// Which stage the errand is at: the goal's staged_work() reads and sets it.
	var/stage = "start"
	/// Looks the step has made; a hundred and twenty fail it.
	var/actions = 0
	/// Tries at the stage's walk or fetch; more than six fails the step. The goal resets it between stages.
	var/tries = 0
	/// Looks running that found no way to who it's following (follow())
	var/no_way = 0
	/// The last walk or fetch: what for (its REF), from where, and when (too_soon_again())
	var/went_for
	var/turf/went_from
	var/went_at = 0

/datum/bot_step/staged/proc/again(datum/bot_brain/bot, delay = 5)
	addtimer(CALLBACK(src, PROC_REF(carry_on), bot, bot.current_goal), delay)
	return GOAL_STEP_PENDING

/// The timer's look: runs the goal's staged_work(), and a runtime in it fails the step instead of freezing the bot.
/datum/bot_step/staged/proc/carry_on(datum/bot_brain/bot, datum/bot_goal/goal)
	if(QDELETED(bot) || bot.state != BOT_STATE_GOAL || bot.current_goal != goal || !bot.on_this_step(src))
		return
	var/result
	try
		result = execute(bot)
	catch(var/exception/e)
		bot_log_exception(bot, "[bot.current_goal?.type] staged", e)
		result = GOAL_STEP_FAIL
	// A look can sleep (a tool's use, a click's pause). If the bot's on another goal or step when it wakes, the result isn't theirs to carry,
	// the same as run_current_step() (bot_goals.dm)
	if(result == GOAL_STEP_PENDING || QDELETED(bot) || bot.current_goal != goal || !bot.on_this_step(src))
		return
	bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

/datum/bot_step/staged/execute(datum/bot_brain/bot)
	if(!bot.current_goal)
		return GOAL_STEP_FAIL
	if(++actions > 120)
		bot_log(bot, "[bot.current_goal.type]: a hundred and twenty looks at stage [stage], given up")
		return GOAL_STEP_FAIL
	return bot.current_goal.staged_work(bot, src)

/// Back at a walk or a fetch for the same thing from the tile the last one set off from, inside two seconds: that one was given up on its
/// first steps (somebody stood in a doorway, a door that didn't open). The next waits a moment, as a person waits for the way to clear.
/// Walked again at once, an officer gave up at a cuffed prisoner in a cell door eight times in a second, all six of its tries and more
/// (Bot Shift blockers4 run6, Drew Halvorsen).
/datum/bot_step/staged/proc/too_soon_again(datum/bot_brain/bot, atom/A)
	var/turf/here = get_turf(bot.owner)
	var/key = REF(A)
	if(key == went_for && here == went_from && world.time < went_at + 2 SECONDS)
		went_at = 0
		return TRUE
	went_for = key
	went_from = here
	went_at = world.time
	return FALSE

/// The last walk or fetch was for the same thing and found no way there at all: not set off on again, the errand ends. A bartender behind
/// its bar took empties back to a gambling table it had no way to, gave up the walk and set off on it again five times in a second
/// (Bot Shift ev1204 run12, Micah Pemberton, twice).
/datum/bot_step/staged/proc/no_way_again(datum/bot_brain/bot, atom/A)
	if(went_for != REF(A) || !bot.no_way_to(A))
		return FALSE
	bot_log(bot, "no way to [A] - leaving it")
	return TRUE

/// Walk to something, as part of a stage: PENDING while it's on its way.
/datum/bot_step/staged/proc/go_to(datum/bot_brain/bot, atom/A)
	if(no_way_again(bot, A))
		return GOAL_STEP_FAIL
	if(too_soon_again(bot, A))
		return again(bot, 2 SECONDS)
	if(++tries > 6)
		return GOAL_STEP_FAIL
	return bot.suspend_goal_for(new /datum/bot_goal/walk_up_to(A)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL

/// After somebody (or something) that may move, as part of a stage: PENDING, looked at again in `delay`. FAIL at the third look running
/// that found no way to them (a room its card doesn't open), as a player gives up on taking a drink to somebody behind a locked door. It
/// was a route search every second to the stage's own limit, 60 to 120 of them: 851 of the repeated "no path" searches in 12 Bot Shifts
/// (mule3) were drinks to go and deliveries.
/datum/bot_step/staged/proc/follow(datum/bot_brain/bot, atom/A, delay = 1 SECONDS)
	bot.pursue(A, "follow")
	if(!bot.no_way_to(A))
		no_way = 0
	else if(++no_way >= 3)
		bot_log(bot, "no way to [A] - leaving it")
		return GOAL_STEP_FAIL
	return again(bot, delay)

/// Fetch an item lying somewhere into its hands or bag, as part of a stage.
/datum/bot_step/staged/proc/fetch(datum/bot_brain/bot, obj/item/I)
	if(no_way_again(bot, I))
		return GOAL_STEP_FAIL
	if(too_soon_again(bot, I))
		return again(bot, 2 SECONDS)
	if(++tries > 6)
		return GOAL_STEP_FAIL
	return bot.suspend_goal_for(new /datum/bot_goal/take_item/exact(I)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Setting one off
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/xeno_extract/activate
	doing = "using a slime extract"
	var/obj/item/slime_extract/extract
	/// What goes on it: plasma, or water for a metal extract when somebody's short of glass.
	var/reagent
	/// What was on the tile before the dropper was squeezed, so what appeared is what the extract made.
	var/list/before
	/// Where it set the extract down, and what it made lands: an extract used up is deleted (slime reactions' use_slime_core())
	var/turf/drop_turf

/datum/bot_goal/xeno_extract/activate/New(obj/item/slime_extract/E)
	. = ..()
	extract = E
	target = E
	reagent = bot_extract_reagent(E)

/datum/bot_goal/xeno_extract/activate/resolve_target(datum/bot_brain/bot)
	if(QDELETED(extract) || !reagent)
		target = null

/// A beaker it's carrying with enough of the reagent in it for a dropper.
/datum/bot_brain/proc/beaker_with(reagent)
	for(var/obj/item/reagent_containers/glass/beaker/B in owner.GetAllContents(/obj/item/reagent_containers/glass/beaker))
		if(B.reagents.get_reagent_amount(reagent) >= 5)
			return B
	return null

/datum/bot_brain/proc/empty_beaker()
	for(var/obj/item/reagent_containers/glass/beaker/B in owner.GetAllContents(/obj/item/reagent_containers/glass/beaker))
		if(!B.reagents.total_volume)
			return B
	return null

/// Something in the lab nobody's carrying: a beaker, the dropper, a sheet of plasma.
/datum/bot_brain/proc/lab_item(path, empty = FALSE)
	for(var/obj/item/I as anything in bot_instances_of(path))
		if(QDELETED(I) || !isturf(I.loc) || I.z != my_z() || !in_xenobiology(I) || taken_by_another(I))
			continue
		if(empty && I.reagents?.total_volume)
			continue
		return I
	return null

/// A beaker lying in the lab that somebody (or it, a moment ago) left with enough of the reagent in it for a dropper.
/datum/bot_brain/proc/lab_beaker_with(reagent)
	for(var/obj/item/reagent_containers/glass/beaker/B as anything in bot_instances_of(/obj/item/reagent_containers/glass/beaker))
		if(QDELETED(B) || !isturf(B.loc) || B.z != my_z() || !in_xenobiology(B) || taken_by_another(B))
			continue
		if(B.reagents.get_reagent_amount(reagent) >= 5)
			return B
	return null

/// The nearest one lying on the floor on this level that nobody's after, wherever it is.
/datum/bot_brain/proc/nearest_loose_item(path)
	var/obj/item/best
	for(var/obj/item/I as anything in bot_instances_of(path))
		if(QDELETED(I) || !isturf(I.loc) || I.z != my_z() || taken_by_another(I) || known_out_of_reach(get_turf(I)))
			continue
		if(!best || get_dist(owner, I) < get_dist(owner, best))
			best = I
	return best

/datum/bot_brain/proc/lab_machine(path)
	for(var/obj/machinery/M as anything in bot_instances_of(path))
		if(!QDELETED(M) && M.z == my_z() && in_xenobiology(M) && !(M.stat & (NOPOWER|BROKEN)))
			return M
	return null

/// A sink in the lab to fill a beaker at, within 30 tiles: any of them, not only the first one in range.
/datum/bot_brain/proc/lab_sink()
	for(var/obj/structure/sink/S in range(30, owner))
		if(in_xenobiology(S))
			return S
	return null

/// The stages, in the order a player does them with two hands: the reagent first (a beaker through the grinder, no extract in the way),
/// then the dropper, drawn from the beaker, and only then the extract, set down at the bot's feet for the dropper. Taken in the order
/// extract, beaker, sheet, dropper it needed three things in two hands: the bot set one down to pick the next up and went back for it,
/// round the lab, until the staged step's tries ran out (bm5_ev1 run8, Toni Achebe: the purple extract given up four times in eleven
/// minutes, "setting the purple slime extract down for a moment" and "back for the solid plasma" each time).
/datum/bot_goal/xeno_extract/activate/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	if(QDELETED(extract) && step.stage != "collect")
		return GOAL_STEP_FAIL
	var/mob/living/carbon/human/H = bot.owner
	switch(step.stage)
		if("start")
			// Hands cleared of whatever else it was holding (a spare extract, a tool) before the work starts, into the bag or, if that's
			// full, down for a moment (set_down(): it goes back for them after): the extract and what's made for it are all it carries
			// from here. Left in them, every pickup after set down whichever thing it held last, the beaker or the plasma it was after.
			for(var/obj/item/held in H.held_items)
				if(istype(held, /obj/item/reagent_containers/glass/beaker) || istype(held, /obj/item/reagent_containers/dropper))
					continue
				bot.hand_beat()
				if(!QDELETED(held) && (held in H.held_items) && !bot.put_away(held))
					bot.set_down(held)
			step.stage = "reagent"
			step.tries = 0
			return step.again(bot, 1)
		if("reagent")
			if(bot.beaker_with(reagent))
				step.stage = "dropper"
				step.tries = 0
				return step.again(bot, 1)
			var/obj/item/reagent_containers/glass/beaker/ready = bot.lab_beaker_with(reagent)
			if(ready)
				return step.fetch(bot, ready) //one left lying about with plasma in it already (its own, put down while the hands were full, or somebody's)
			// Water (for glass) is filled at the lab's sink. With none, the extract's own reagent does instead, plasma for metal: given water
			// with a lathe short of glass, a metal extract had an empty beaker fetched for it, nowhere to fill it, and was given up (the g58
			// full gym, night 2026-12-06).
			var/obj/structure/sink/S = (reagent == /datum/reagent/water) ? bot.lab_sink() : null
			var/own_reagent = GLOB.bot_extract_reagents[extract.type]
			if(reagent == /datum/reagent/water && !S && own_reagent && own_reagent != reagent)
				reagent = own_reagent
				bot_log(bot, "XENO: no sink in the lab for water - [extract] gets [own_reagent == /datum/reagent/toxin/plasma ? "plasma" : "its own reagent"] instead")
				return step.again(bot, 1)
			if(reagent != /datum/reagent/water)
				return grind_plasma(bot, step)
			var/obj/item/reagent_containers/glass/beaker/B = bot.empty_beaker()
			if(!B)
				B = bot.lab_item(/obj/item/reagent_containers/glass/beaker, TRUE)
				return B ? step.fetch(bot, B) : GOAL_STEP_FAIL
			if(!S)
				return GOAL_STEP_FAIL
			if(!H.Adjacent(S))
				return step.go_to(bot, S)
			bot.use_tool_on(B, S) //sink/attackby(): fills it
			return step.again(bot, 5)
		if("dropper")
			// A sheet left over from the grinder goes in the bag, so a hand's free for the dropper
			for(var/obj/item/stack/sheet/leftover in H.held_items)
				bot.hand_beat()
				if(!QDELETED(leftover) && (leftover in H.held_items))
					bot.put_away(leftover)
			var/obj/item/reagent_containers/dropper/D = locate() in H.GetAllContents(/obj/item/reagent_containers/dropper)
			if(!D)
				// None in the lab: the nearest one lying anywhere. A scientist slipped on the way to the lab, its loaded dropper went flying, and the
				// extract was given up four times in ten minutes with the dropper still lying in the hallway (Bot Shift night3 run2, Noel Abernathy).
				D = bot.lab_item(/obj/item/reagent_containers/dropper) || bot.nearest_loose_item(/obj/item/reagent_containers/dropper)
				return D ? step.fetch(bot, D) : GOAL_STEP_FAIL
			if(!D.reagents.has_reagent(reagent))
				if(D.reagents.total_volume)
					D.reagents.clear_reagents() //what was in it from last time, squeezed out
				var/obj/item/reagent_containers/glass/beaker/B = bot.beaker_with(reagent)
				if(!B)
					step.stage = "reagent"
					return step.again(bot, 1)
				if(!bot.ready_in_hand(B))
					return GOAL_STEP_FAIL
				bot.use_tool_on(D, B) //an empty dropper draws (dropper/afterattack())
				return step.again(bot, 5)
			step.stage = "extract"
			step.tries = 0
			return step.again(bot, 1)
		if("extract")
			// The dropper is loaded: the beaker's done with, away or down, so a hand's free for the extract
			for(var/obj/item/reagent_containers/glass/beaker/B in H.held_items)
				bot.hand_beat()
				if(!QDELETED(B) && (B in H.held_items) && !bot.put_away(B) && H.get_inactive_held_item() && H.get_active_held_item())
					H.dropItemToGround(B) //nowhere to put it, and the hand's needed: down beside the work
			if(bot.is_carried(extract))
				bot.ready_in_hand(extract)
				step.stage = "drop"
				step.tries = 0
				return step.again(bot, 1)
			if(istype(extract.loc, /obj/machinery/smartfridge))
				// Out of the fridge (its own button: smartfridge/ui_act()), or off the floor.
				var/obj/machinery/smartfridge/F = extract.loc
				if(!H.Adjacent(F))
					return step.go_to(bot, F)
				bot.human_pause(F)
				if(QDELETED(extract) || extract.loc != F)
					return GOAL_STEP_FAIL
				bot.telemetry_ui_action(F, "release [extract.name]")
				if(!H.put_in_hands(extract))
					extract.forceMove(F.drop_location())
				return step.again(bot, 5)
			return step.fetch(bot, extract)
		if("drop")
			var/obj/item/reagent_containers/dropper/D = locate() in H.GetAllContents(/obj/item/reagent_containers/dropper)
			if(!D || !D.reagents.has_reagent(reagent))
				step.stage = "dropper" //something went wrong with it on the way: back a step
				return step.again(bot, 1)
			// The extract set down at its feet, and the dropper squeezed over it: what it makes lands there.
			if(bot.is_carried(extract))
				H.dropItemToGround(extract)
			drop_turf = get_turf(extract)
			before = list()
			for(var/obj/item/I in drop_turf)
				before += I
			bot.telemetry_ui_action(extract, "dropper on [extract]")
			bot.use_tool_on(D, extract)
			step.stage = "collect"
			return step.again(bot, 1 SECONDS)
		if("collect")
			var/turf/T = drop_turf || get_turf(H)
			var/list/made = list()
			for(var/obj/item/I in T)
				if(!(I in before) && I != extract)
					made += I
			if(!length(made))
				if(++step.tries > 3)
					bot_log(bot, "XENO: the extract did nothing with [reagent == /datum/reagent/water ? "water" : "plasma"] on it")
					return GOAL_STEP_FAIL
				return step.again(bot, 1 SECONDS)
			bot.extracts_used++
			bot_tally("slime extracts used")
			bot_log(bot, "XENO: the extract made [english_list(made)]")
			for(var/obj/item/I in made)
				I.bot_extract_produce = !istype(I, /obj/item/slimepotion) //the potions are for the slimes, the rest goes where it's wanted
				bot.take_in_hand_or_bag(I)
			// What's left of it: back in the fridge if it's got another go in it, otherwise it's nothing now
			if(!QDELETED(extract) && extract.Uses > 0)
				var/obj/machinery/smartfridge/extract/fridge = locate() in range(20, H)
				if(fridge)
					bot.take_in_hand_or_bag(extract)
					bot.store_extract(extract, fridge)
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// A beaker of plasma: a sheet of it through the lab's grinder. The grinder comes with a large beaker in it (reagentgrinder/Initialize()),
/// and a player grinds into that and takes it out when it's done, so a beaker of the bot's own is only fetched when the machine's has
/// something in it already (or none). Fetching one regardless held it in a hand for the whole job, and with the stack of sheets in the
/// other the sheet the bot split off had no hand to go in (bm5_ev1 run8, Toni Achebe).
/datum/bot_goal/xeno_extract/activate/proc/grind_plasma(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/obj/machinery/reagentgrinder/G = bot.lab_machine(/obj/machinery/reagentgrinder)
	if(!G)
		return GOAL_STEP_FAIL
	var/obj/item/stack/sheet/mineral/plasma/sheets = locate() in bot.owner.GetAllContents(/obj/item/stack/sheet/mineral/plasma)
	if(!sheets && !length(G.holdingitems))
		sheets = bot.lab_item(/obj/item/stack/sheet/mineral/plasma)
		if(!sheets)
			bot_log(bot, "XENO: no plasma in the lab for the extracts")
			return GOAL_STEP_FAIL
		return step.fetch(bot, sheets)
	if(!bot.owner.Adjacent(G))
		return step.go_to(bot, G)
	if(G.operating)
		return step.again(bot, 1 SECONDS)
	if(!G.beaker || G.beaker.reagents.total_volume)
		var/obj/item/reagent_containers/glass/beaker/B = bot.empty_beaker()
		if(!B)
			B = bot.lab_item(/obj/item/reagent_containers/glass/beaker, TRUE)
			return B ? step.fetch(bot, B) : GOAL_STEP_FAIL
		bot.use_item_on(B, G) //reagentgrinder/attackby(): into the machine, and what was in it comes out to the hand
		return step.again(bot, 3)
	if(!length(G.holdingitems))
		// One sheet of the stack: it gives twenty units, four goes of the dropper, and the rest stay sheets
		var/obj/item/stack/sheet/mineral/plasma/one = sheets.get_amount() > 1 ? sheets.change_stack(bot.owner, 1) : sheets //into a hand (stack/change_stack())
		if(!one)
			return GOAL_STEP_FAIL
		if(!bot.is_carried(one))
			return step.fetch(bot, one)
		bot.use_item_on(one, G)
		return step.again(bot, 3)
	bot.telemetry_ui_action(G, "grind")
	G.grind(bot.owner)
	addtimer(CALLBACK(G, TYPE_PROC_REF(/obj/machinery/reagentgrinder, replace_beaker), bot.owner), 6 SECONDS) //the beaker back out once it's done
	return step.again(bot, 7 SECONDS)

/// Into a free hand, or the bag.
/datum/bot_brain/proc/take_in_hand_or_bag(obj/item/I)
	if(QDELETED(I) || is_carried(I))
		return
	if(!owner.put_in_hands(I))
		stow_item(I)

// ---------------------------------------------------------------------------------------------
// The potions, on the slimes through the console
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/xeno_extract/use_potion
	doing = "giving a slime a potion"
	var/obj/item/slimepotion/potion
	var/mob/living/simple_animal/slime/slime
	var/obj/item/slime_extract/extract

/datum/bot_goal/xeno_extract/use_potion/New(obj/item/slimepotion/P)
	. = ..()
	potion = P

/// Which slime (or extract) it's for. A steroid: a baby, for one more extract out of it. A mutator: one that hasn't had three, the colour
/// with the most new colours still to come out of it first. An enhancer: an extract worth another use.
/datum/bot_goal/xeno_extract/use_potion/resolve_target(datum/bot_brain/bot)
	target = null
	if(QDELETED(potion))
		return
	if(istype(potion, /obj/item/slimepotion/enhancer))
		for(var/obj/item/slime_extract/E as anything in bot_instances_of(/obj/item/slime_extract))
			if(!QDELETED(E) && E.Uses > 0 && E.Uses < 5 && !E.recurring && GLOB.bot_extract_reagents[E.type] && E.z == bot.my_z() && bot.in_xenobiology(E))
				extract = E
				target = istype(E.loc, /obj/machinery/smartfridge) ? E.loc : E
				return
		return
	var/obj/machinery/computer/camera_advanced/xenobio/X = bot.find_xeno_console()
	if(!X)
		return
	var/best_score
	for(var/mob/living/simple_animal/slime/S as anything in bot.lab_slimes())
		if(S.stat || !bot_camera_sees(get_turf(S)))
			continue
		var/score
		if(istype(potion, /obj/item/slimepotion/slime/steroid))
			if(S.is_adult || S.cores >= 5)
				continue
			score = -S.cores
		else if(istype(potion, /obj/item/slimepotion/slime/mutator))
			if(S.mutator_amount >= 3)
				continue
			score = bot_mutator_score(S)
		else
			return
		if(isnull(best_score) || score > best_score)
			best_score = score
			slime = S
	if(slime)
		target = X

/// How much a mutator's worth on this slime: a colour nobody's bred yet this shift among its children, a point each; and one line
/// pushed all the way (capstone 7, CAPSTONE_SCOPE_2026-11-29). A slime whose splits are certain to mutate (100%) has rainbow babies (slime
/// powers.dm), and a mutator's 12% three times over doesn't get one slime there; its children carry the chance on (5 either way) and take
/// three more each. So the one already dosed, or born of one, first.
/proc/bot_mutator_score(mob/living/simple_animal/slime/S)
	. = 0
	for(var/colour in list(S.slime_mutation[1], S.slime_mutation[2], S.slime_mutation[3], S.slime_mutation[4]))
		if(!GLOB.bot_slime_colours[colour])
			.++
	. += S.mutation_chance / 20 + (S.mutator_amount ? 2 : 0)

/datum/bot_goal/xeno_extract/use_potion/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	if(QDELETED(potion))
		return GOAL_STEP_SUCCESS
	var/mob/living/carbon/human/H = bot.owner
	if(extract)
		if(QDELETED(extract))
			return GOAL_STEP_FAIL
		if(istype(extract.loc, /obj/machinery/smartfridge))
			var/obj/machinery/smartfridge/F = extract.loc
			if(!H.Adjacent(F))
				return step.go_to(bot, F)
			bot.make_hand_free()
			bot.telemetry_ui_action(F, "release [extract.name]")
			if(!H.put_in_hands(extract))
				extract.forceMove(F.drop_location())
			return step.again(bot, 5)
		if(!bot.is_carried(extract) && !H.Adjacent(extract))
			return step.fetch(bot, extract)
		var/uses = extract.Uses
		bot.use_tool_on(potion, extract) //slime_extract/attackby(): another use
		if(extract.Uses > uses)
			bot.potions_given++
			bot_log(bot, "XENO: put the enhancer on [extract]: [extract.Uses] uses now")
			var/obj/machinery/smartfridge/extract/fridge = locate() in range(20, H)
			if(fridge)
				bot.take_in_hand_or_bag(extract)
				bot.store_extract(extract, fridge)
			return GOAL_STEP_SUCCESS
		return GOAL_STEP_FAIL
	var/obj/machinery/computer/camera_advanced/xenobio/X = target
	if(QDELETED(X) || QDELETED(slime) || slime.stat)
		return GOAL_STEP_FAIL
	if(!H.Adjacent(X))
		return step.go_to(bot, X)
	if(X.current_potion != potion)
		bot.human_pause(X)
		bot.use_item_on(potion, X) //into the console's potion slot
		return step.again(bot, 3)
	bot.human_pause(X)
	if(QDELETED(slime) || QDELETED(X) || X.current_potion != potion || !bot_camera_sees(get_turf(slime)))
		return GOAL_STEP_FAIL
	bot.telemetry_ui_action(X, "potion on [slime]")
	var/name_was = "[potion]"
	X.current_potion.attack(slime, H)
	if(QDELETED(potion) || X.current_potion != potion)
		bot.potions_given++
		bot_tally("slime potions given")
		bot_log(bot, "XENO: gave [slime] the [name_was] from the console")
		if(prob(30))
			bot_say(H, pick("Fed the [slime.colour] slime a [name_was].", "That should get us something new out of the pens.", "Potion's in."))
		return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// What it made, where it's wanted
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/xeno_extract/deliver
	doing = "taking what the extracts made where it's wanted"
	/// What an extract made: sheets and crystals for the protolathe, a cell for Robotics.
	var/obj/item/produce

/datum/bot_goal/xeno_extract/deliver/New(obj/item/I)
	. = ..()
	produce = I

/datum/bot_goal/xeno_extract/deliver/resolve_target(datum/bot_brain/bot)
	target = null
	if(QDELETED(produce))
		return
	if(istype(produce, /obj/item/stack/sheet) || istype(produce, /obj/item/stack/ore/bluespace_crystal))
		target = bot.find_science_protolathe()
		return
	// A cell or anything else: a table in Robotics, for whoever wants it
	for(var/obj/structure/table/T as anything in bot_instances_of(/obj/structure/table))
		if(!QDELETED(T) && T.z == bot.my_z() && bot.in_robotics(T) && bot.can_walk_lawfully_to(T))
			target = T
			return

/// A protolathe in Science. With a design: one that will make it. Science's department lathe is keyed to Science's own designs (and the ones
/// every department shares) and turns the rest down (user_try_print_id()), so a hand-out for Medbay or Mining sent there was given up six
/// times (fin1205c run10, Marlow Singh, "the lathe wouldn't print Health Scanner HUD").
/datum/bot_brain/proc/find_science_protolathe(datum/design/D)
	for(var/obj/machinery/rnd/production/protolathe/P as anything in bot_instances_of(/obj/machinery/rnd/production/protolathe))
		if(!QDELETED(P) && P.z == my_z() && !(P.stat & (NOPOWER|BROKEN)) && (gym_run ? get_area(P) == get_area(owner) : istype(get_area(P), /area/science)))
			if(D && (!(D.build_type & P.allowed_buildtypes) || !(isnull(P.allowed_department_flags) || (D.departmental_flags & P.allowed_department_flags))))
				continue
			if(can_walk_lawfully_to(P))
				return P
	return null

/datum/bot_goal/xeno_extract/deliver/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	if(QDELETED(produce))
		return GOAL_STEP_SUCCESS
	var/mob/living/carbon/human/H = bot.owner
	if(!H.Adjacent(target))
		return step.go_to(bot, target)
	produce.bot_extract_produce = FALSE
	if(istype(target, /obj/machinery/rnd/production))
		bot.use_tool_on(produce, target) //into the ore silo by way of the lathe
		bot_log(bot, "XENO: [produce] into [target]")
	else
		if(!bot.ready_in_hand(produce))
			return GOAL_STEP_FAIL
		H.transferItemToLoc(produce, get_turf(target))
		bot_log(bot, "XENO: left [produce] on a table in Robotics")
		if(prob(50))
			bot_say(H, pick(";Slime power cell on the Robotics table if anybody wants one.", ";Left a slime cell in Robotics."))
	bot_tally("extract produce delivered")
	return GOAL_STEP_SUCCESS
