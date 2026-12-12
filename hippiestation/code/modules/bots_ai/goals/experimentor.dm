// The E.X.P.E.R.I-MENTOR: strange objects from around the station get their purpose found out, and anything else that's going
// spare gets put through the tests to see what it does. Every item type answers to one of six tests, and nothing says which, so
// the only way to find out is to try them, one a sitting, and remember what's been tried. It lives up to its reputation: it
// burns, shocks and gasses whoever is standing by it now and then, and that's the job. Whoever is on it minds its own air and
// fire the same as anywhere else.
//
// The player's pathway (code/modules/research/experimentor.dm): pick up what's to be tested, put it in the machine (a click with the
// item), press "Scan for R&D Console" once, press a test, wait for the machine to cool, press Eject, load the next. The bot does
// the same clicks through the machine's own procs.
//
// Entry point: the "experimentor" duty (Scientists and the RD, every 40-90 s). It starts the run_experiment goal: fetch the batch,
// walk to the machine, run the sitting. One sitting at a time, with a rest after it (below).
//
// bm5 2026-12-01 (batch bm5_ev1, every run with a Scientist: Reese Tanaka run10 11:00-13:14, Remy Thackeray run2, Perry Nakata
// run4, Jean Kovac run7, Wren Gallagher run11 ...): a scientist took ONE spare part to the machine, ran three tests and was back
// at the pile for the next about every minute: seven or eight twenty-tile round trips between Research and the Experimentation
// Lab in nine minutes, the same stock parts again and again. A player takes a handful, sits down once, and goes away for a good
// while. So now a trip takes up to BOT_EXPERIMENT_BATCH different parts lying together, runs them all in one sitting, and rests
// BOT_EXPERIMENT_REST before it looks again.

/// The six tests (SCANTYPE_POKE to SCANTYPE_OBLITERATE in experimentor.dm) and "discover", which is relics only.
#define BOT_EXPERIMENT_TESTS 6
#define BOT_EXPERIMENT_DISCOVER 7
/// The experimentor's own result number for "nothing happened" (FAIL in experimentor.dm).
#define BOT_EXPERIMENT_NO_REACTION 8
/// Tests in a sitting, on each thing: the machine gets its breath back between them.
#define BOT_EXPERIMENT_SITTING 3
/// Things taken to the machine on one trip.
#define BOT_EXPERIMENT_BATCH 3
/// How far (tiles) from the first thing a second or third still counts as the same pile, picked up on the same trip.
#define BOT_EXPERIMENT_PILE 8
/// How long after a sitting the scientist leaves the machine alone: the parts have had their turn, and there's other work.
#define BOT_EXPERIMENT_REST (6 MINUTES)
/// How long after a sitting that went nowhere (couldn't fetch, couldn't load) before it tries again.
#define BOT_EXPERIMENT_GIVE_UP_REST (5 MINUTES)

/// Item type -> list of the tests already tried on it. Shared: the department keeps its notes.
GLOBAL_LIST_EMPTY(bot_experiment_notes)
/// Item type -> the test it turned out to answer to.
GLOBAL_LIST_EMPTY(bot_experiment_findings)

/datum/bot_brain
	var/experiments_run = 0
	var/relics_revealed = 0
	/// The experimentor duty leaves the machine alone until this world.time: after a sitting, or one that failed.
	var/experiment_blocked_until = 0

/// A working experimentor in Science on this level that nobody else is using.
/datum/bot_brain/proc/find_experimentor()
	for(var/obj/machinery/rnd/experimentor/E as anything in bot_instances_of(/obj/machinery/rnd/experimentor))
		if(!QDELETED(E) && E.z == owner.z && !E.panel_open && !(E.stat & (BROKEN|NOPOWER)) && in_science(E) && !taken_by_another(E))
			return E
	return null

/// Whether an item type still has tests nobody has tried on it.
/proc/bot_worth_testing(item_type)
	if(GLOB.bot_experiment_findings[item_type])
		return FALSE
	return LAZYLEN(GLOB.bot_experiment_notes[item_type]) < BOT_EXPERIMENT_TESTS

/// Everything it could put in the machine, the best first: a strange object on the bot or in the department, then a spare part from
/// the bench whose tests aren't all tried. Empty if there's nothing.
/datum/bot_brain/proc/test_subject_candidates()
	var/list/found = list()
	var/obj/item/relic/carried = find_carried_tool(/obj/item/relic)
	if(carried && !carried.revealed)
		found += carried
	for(var/obj/item/relic/R as anything in bot_instances_of(/obj/item/relic))
		if(!QDELETED(R) && !R.revealed && R != carried && isturf(R.loc) && R.z == owner.z && in_science(R))
			found += R
	for(var/part_type in list(/obj/item/stock_parts/manipulator, /obj/item/stock_parts/matter_bin, /obj/item/stock_parts/micro_laser, /obj/item/stock_parts/capacitor, /obj/item/stock_parts/scanning_module))
		for(var/obj/item/stock_parts/part as anything in bot_instances_of(part_type))
			if(!QDELETED(part) && isturf(part.loc) && part.z == owner.z && in_science(part) && bot_worth_testing(part.type))
				found += part
	return found

/// What goes to the machine on one trip: the first candidate, and up to BOT_EXPERIMENT_BATCH - 1 more lying in the same pile (within
/// BOT_EXPERIMENT_PILE tiles of it), one of each part type since a second capacitor tells nothing a first doesn't. Empty if there's
/// nothing to test.
/datum/bot_brain/proc/find_test_subjects()
	var/list/found = test_subject_candidates()
	if(!length(found))
		return found
	// The first one it can walk to by doors its own ID opens: a part lying in a room it has no way into isn't one to set off for (bm5_ev1: "no path
	// to the plating (Experimentation Lab)", "couldn't find a target for take_item/exact", and a five minute rest each time)
	var/obj/item/first
	for(var/obj/item/I as anything in found)
		if(can_walk_lawfully_to(I))
			first = I
			break
	if(!first)
		return list()
	var/turf/pile = get_turf(first)
	var/list/batch = list(first)
	var/list/kinds = list(first.type)
	for(var/obj/item/I as anything in found)
		if(length(batch) >= BOT_EXPERIMENT_BATCH)
			break
		if(I == first || (I.type in kinds) || get_dist(get_turf(I), pile) > BOT_EXPERIMENT_PILE || !can_walk_lawfully_to(I))
			continue
		batch += I
		kinds += I.type
	return batch

/datum/bot_duty/experimentor
	name = "experimentor"
	jobs = list("Scientist", "Research Director")
	interval_min = 400
	interval_max = 900

/datum/bot_duty/experimentor/try_start(datum/bot_brain/bot)
	if(world.time < bot.experiment_blocked_until)
		return FALSE
	var/obj/machinery/rnd/experimentor/machine = bot.find_experimentor()
	if(!machine || !bot.can_walk_lawfully_to(machine))
		return FALSE
	var/list/batch = bot.find_test_subjects()
	if(!length(batch))
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/run_experiment(batch[1], batch))

/// One sitting at the machine: fetch the batch, walk over, load each thing in turn and run its tests.
/datum/bot_goal/run_experiment
	lawful = TRUE
	exclusive = TRUE
	doing = "running experiments"
	/// The first thing: the goal ends if it's gone.
	var/obj/item/subject
	/// What's still to go through the machine, the subject first. Things come off it as they're loaded.
	var/list/queue

/datum/bot_goal/run_experiment/New(obj/item/I, list/batch)
	. = ..()
	subject = I
	queue = batch ? batch.Copy() : list(I)

/datum/bot_goal/run_experiment/resolve_target(datum/bot_brain/bot)
	target = !QDELETED(subject) && bot.find_experimentor()

/datum/bot_goal/run_experiment/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/robotics/S = new
	S.steps = list(new /datum/bot_step/carry_subject(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/run_experiment())
	return list(S)

/// A sitting that got somewhere: the machine is left alone for a good while.
/datum/bot_goal/run_experiment/on_success(datum/bot_brain/bot)
	bot.experiment_blocked_until = world.time + BOT_EXPERIMENT_REST

/datum/bot_goal/run_experiment/on_give_up(datum/bot_brain/bot)
	bot.experiment_blocked_until = world.time + BOT_EXPERIMENT_GIVE_UP_REST

/// The next thing to load that the bot is carrying, or null. Things that were deleted along the way are dropped from the queue.
/datum/bot_goal/run_experiment/proc/next_subject(datum/bot_brain/bot)
	for(var/obj/item/I as anything in queue)
		if(QDELETED(I))
			queue -= I
		else if(bot.is_carried(I))
			return I
	return null

/// Everything in the batch into the bag or a hand, walking over to each if it's lying about. The first thing taken goes in the bag
/// as soon as there's a second to take, the way a person fills their pockets, so the hands stay free for the next one.
/datum/bot_step/carry_subject
	/// What it has already gone for once: a thing it couldn't get is dropped from the batch (or, if it's the first, the trip is).
	var/list/asked = list()

/datum/bot_step/carry_subject/execute(datum/bot_brain/bot)
	var/datum/bot_goal/run_experiment/G = bot.current_goal
	if(!istype(G) || QDELETED(G.subject))
		return GOAL_STEP_FAIL
	if(length(G.queue) > 1)
		for(var/obj/item/held in bot.owner.held_items)
			if(held in G.queue)
				bot.hand_beat()
				if(QDELETED(held) || !(held in bot.owner.held_items))
					continue
				bot.stow_item(held)
	for(var/obj/item/I as anything in G.queue.Copy())
		if(QDELETED(I))
			G.queue -= I
			continue
		if(bot.is_carried(I))
			continue
		if(I in asked)
			if(I == G.subject)
				return GOAL_STEP_FAIL
			G.queue -= I //couldn't get that one: on with the rest
			continue
		asked += I
		return bot.suspend_goal_for(new /datum/bot_goal/take_item/exact(I)) ? GOAL_STEP_PENDING : (I == G.subject ? GOAL_STEP_FAIL : GOAL_STEP_SUCCESS)
	return GOAL_STEP_SUCCESS

/// Loads each thing in turn, runs up to BOT_EXPERIMENT_SITTING tests on it (fewer if it says what it's for), takes it out and loads
/// the next: one sitting however many it carries.
/datum/bot_step/paced/run_experiment
	max_clicks = 40
	var/tests = 0
	/// Tests in the whole sitting: none means nothing got done, and the goal fails.
	var/sat = 0
	/// What's in the machine has said what it's for, or has had every test it's getting: the next click takes it out.
	var/done_with_item = FALSE
	/// Its health when it sat down
	var/health_at_start = 0

/datum/bot_step/paced/run_experiment/start(datum/bot_brain/bot)
	tests = 0
	sat = 0
	done_with_item = FALSE
	health_at_start = bot.owner.health
	return TRUE

/datum/bot_step/paced/run_experiment/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/run_experiment/G = bot.current_goal
	var/obj/machinery/rnd/experimentor/E = G?.target
	if(!istype(G) || !istype(E) || QDELETED(E) || !bot.owner.Adjacent(E) || (E.stat & (BROKEN|NOPOWER)))
		return FALSE
	// Hurt by it, or smoke from it about: away from it, not on to the next test. A scientist had 50 brute drawn out of her twice running
	// and went down beside it (Bot Shift batch hood_sweep5 run2, Taylor Huang). Another ran two more tests in the acid smoke of a grenade it
	// had turned a capacitor into (run1, Skyler Voss).
	if(bot.owner.health < health_at_start - 10 || (locate(/obj/effect/particle_effect/smoke) in range(1, bot.owner)))
		bot_log(bot, "[E] went wrong on me - getting away from it")
		G.queue.Cut()
		return FALSE
	if(!E.loaded_item)
		// Empty: the next thing goes in, or it's over. A test can destroy what it was run on, so this is also where that's noticed.
		tests = 0
		done_with_item = FALSE
		var/obj/item/next = G.next_subject(bot)
		if(!next)
			return FALSE
		if(!E.linked_console) //its "Scan for R&D Console" link
			E.linked_console = locate(/obj/machinery/computer/rdconsole) in oview(3, E)
			if(!E.linked_console)
				return FALSE
			bot.telemetry_ui_action(E, "scan for console")
		G.queue -= next
		if(!bot.use_tool_on(next, E) || !E.loaded_item)
			return length(G.queue) > 0 //couldn't load that one: the rest still can be
		bot_log(bot, "loaded [E.loaded_item] into [E]")
		return TRUE
	if(E.recentlyExperimented)
		wait_for = 10
		return TRUE
	var/obj/item/item = E.loaded_item
	if(done_with_item || tests >= BOT_EXPERIMENT_SITTING)
		// This one's had its go: Eject, and on to the next if there is one
		bot.human_pause(E)
		if(QDELETED(E) || E.loaded_item != item || E.recentlyExperimented)
			return TRUE
		bot.owner.face_atom(E)
		bot.telemetry_ui_action(E, "eject [item]")
		E.ejectItem()
		tests = 0
		done_with_item = FALSE
		return length(G.queue) > 0
	var/test = next_test(item)
	if(!test)
		done_with_item = TRUE //every test there is has been tried on one of its kind
		return TRUE
	bot.human_pause(E)
	if(QDELETED(E) || E.loaded_item != item || E.recentlyExperimented)
		return TRUE
	bot.owner.face_atom(E)
	bot.telemetry_ui_action(E, "test [test] on [item]")
	var/item_type = item.type
	var/result = test == BOT_EXPERIMENT_DISCOVER ? test : E.matchReaction(item, test)
	LAZYADD(GLOB.bot_experiment_notes[item_type], test)
	usr = bot.owner //who gets the blame in the admin log, if it goes wrong
	E.experiment(result, item)
	E.use_power(750)
	tests++
	sat++
	bot.experiments_run++
	if(result != BOT_EXPERIMENT_NO_REACTION)
		GLOB.bot_experiment_findings[item_type] = test
		bot_log(bot, "[item] reacts to test [test]")
		if(test == BOT_EXPERIMENT_DISCOVER)
			bot.relics_revealed++
		if(!bot.gym_scripted && prob(60))
			bot.say_after_typing(":n [pick("Got a reaction out of [item].", "[capitalize(item.name)] does something, come and look.", "That's a result on [item].")]")
		done_with_item = TRUE
		return TRUE
	bot_log(bot, "no reaction from [item] on test [test]")
	wait_for = 20
	return TRUE

/// A test not yet tried on this kind of thing, picked at random. A strange object has only "discover". Null once all six are tried.
/datum/bot_step/paced/run_experiment/proc/next_test(obj/item/item)
	if(istype(item, /obj/item/relic))
		return BOT_EXPERIMENT_DISCOVER
	var/list/tried = GLOB.bot_experiment_notes[item.type]
	var/list/left = list()
	for(var/test in 1 to BOT_EXPERIMENT_TESTS)
		if(!(test in tried))
			left += test
	return length(left) ? pick(left) : null

/datum/bot_step/paced/run_experiment/finish(datum/bot_brain/bot)
	var/obj/machinery/rnd/experimentor/E = bot.current_goal?.target
	// Anything left in it comes out, unless the machine is still cooling from the last test
	if(istype(E) && !QDELETED(E) && E.loaded_item && !E.recentlyExperimented)
		E.ejectItem()
	return sat ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

#undef BOT_EXPERIMENT_TESTS
#undef BOT_EXPERIMENT_DISCOVER
#undef BOT_EXPERIMENT_NO_REACTION
#undef BOT_EXPERIMENT_SITTING
#undef BOT_EXPERIMENT_BATCH
#undef BOT_EXPERIMENT_PILE
#undef BOT_EXPERIMENT_REST
#undef BOT_EXPERIMENT_GIVE_UP_REST
