// The detective: goes to wherever somebody has died, runs the forensic scanner over the body, and calls it in.
//
// This is what makes a quiet murder risky. Security only reacts to what it sees (goals/security_patrol.dm), so a traitor
// who waits for an empty room (goals/traitor.dm) would otherwise get away with it every time. A scan turns up prints and
// blood often enough to name somebody, less often when they wore gloves, and a name goes in the records for an officer
// to pick up, the same as a witnessed crime.
//
// Entry points: the detective duty (find_uninvestigated_body()).

#define BOT_DETECTIVE_REACH 90
/// Chance a scan names who did it, gloves or no gloves.
#define BOT_SCAN_NAMES_BARE_HANDS 70
#define BOT_SCAN_NAMES_GLOVED 30

/mob/living/carbon/human
	/// Real name of the last person to hurt this one, and whether they wore gloves. Set by bot_security_witness_combat().
	var/last_assailant
	var/last_assailant_gloved = FALSE
	/// When they last did it (world.time): somebody who dies of it later is that person's murder (bot_victim_died(), goals/security_patrol.dm)
	var/last_assailant_at = 0

/// Bodies a detective has been over, by REF: a case stays closed however long the body lies there.
GLOBAL_LIST_EMPTY(bot_closed_cases)

/// The nearest body on the station nobody has scanned yet (GLOB.bot_closed_cases), for the Detective.
/datum/bot_brain/proc/find_uninvestigated_body()
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.stat != DEAD || H == owner || !H.mind?.assigned_role || !isturf(H.loc) || H.z != owner.z || GLOB.bot_closed_cases[REF(H)])
			continue
		if(get_dist(owner, H) > BOT_DETECTIVE_REACH || (gym_run && get_area(H) != get_area(owner)) || !knows_of_casualty(H)) //bot_knowledge.dm: it's come across the body, or been told
			continue
		if(can_walk_lawfully_to(H))
			return H
	return null

/datum/bot_duty/detective
	name = "detective work"
	jobs = list("Detective")
	interval_min = 200
	interval_max = 600

/// The duty "detective work" (bot_duties.dm): asked while the bot is idle, every 20 s to 60 s. Starts the goal when there is
/// something to do and returns TRUE if it did.
/datum/bot_duty/detective/try_start(datum/bot_brain/bot)
	var/mob/living/carbon/human/body = bot.find_uninvestigated_body()
	if(body && bot.assign_goal(new /datum/bot_goal/investigate_body(body)))
		return TRUE
	// No body: a fight on the records with somebody hurt in it (goals/job_extras.dm)
	var/list/assault = bot.find_unworked_assault()
	return assault ? bot.assign_goal(new /datum/bot_goal/work_assault(assault[1], assault[2])) : FALSE

/datum/bot_goal/investigate_body
	lawful = TRUE
	exclusive = TRUE
	doing = "working a case"

/datum/bot_goal/investigate_body/New(mob/living/carbon/human/body)
	. = ..()
	target = body

/// Works out what "working a case" is going to, each time it starts or is tried again; a goal left with no target is refused.
/datum/bot_goal/investigate_body/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/// The ways of going about "working a case", tried in order (bot_goals.dm); built from: move_to, paced/photograph_scene, paced/scan_body,
/// paced/question_witnesses.
/datum/bot_goal/investigate_body/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/investigate_body/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/photograph_scene(), new /datum/bot_step/paced/scan_body(), new /datum/bot_step/paced/question_witnesses()) //the photo: goals/hop_extras.dm. The questions and the call in: goals/job_extras.dm
	return list(S)

/// What it scanned is written up and left in Security (goals/job_extras.dm)
/datum/bot_goal/investigate_body/on_success(datum/bot_brain/bot)
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, file_forensic_report)))

/// Runs when "working a case" is given up on, to clean up after it.
/datum/bot_goal/investigate_body/on_give_up(datum/bot_brain/bot)
	if(target)
		GLOB.bot_closed_cases[REF(target)] = TRUE //somewhere it can't get to, as it turns out

/// Whether this strategy can be tried at all just now; if not, the goal moves to its next one or gives up.
/datum/bot_strategy/investigate_body/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// A look over the body with the scanner, a moment's thought, and a call on the radio.
/datum/bot_step/paced/scan_body
	max_clicks = 3
	var/scanned = FALSE

/// Once, as the step begins; FALSE skips the step (it can't be done from here).
/datum/bot_step/paced/scan_body/start(datum/bot_brain/bot)
	scanned = FALSE
	return bot.owner.Adjacent(bot.current_goal?.target)

/// The step's action, repeated every wait_for ticks until it returns FALSE.
/datum/bot_step/paced/scan_body/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/body = bot.current_goal?.target
	if(scanned || QDELETED(body) || !bot.owner.Adjacent(body))
		return FALSE
	var/obj/item/detective_scanner/scanner = bot.find_carried_tool(/obj/item/detective_scanner)
	if(scanner)
		bot.use_tool_on(scanner, body)
	else
		bot.human_pause(body) //no scanner: a look with the naked eye still counts for something
	scanned = TRUE
	wait_for = rand(20, 40)
	return TRUE

/// Once, when the clicks are over: GOAL_STEP_SUCCESS if the step's work is done, GOAL_STEP_FAIL if not.
/datum/bot_step/paced/scan_body/finish(datum/bot_brain/bot)
	var/mob/living/carbon/human/body = bot.current_goal?.target
	if(QDELETED(body) || !scanned)
		return GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS //the case is closed, and called in, after the questions (question_witnesses, goals/job_extras.dm)

/// Calls in what the scan found, and names somebody if it named anybody.
/datum/bot_brain/proc/report_case(mob/living/carbon/human/body)
	var/where = get_area_name(body, TRUE)
	var/mob/living/carbon/human/suspect
	if(body.last_assailant && prob(body.last_assailant_gloved ? BOT_SCAN_NAMES_GLOVED : BOT_SCAN_NAMES_BARE_HANDS))
		for(var/mob/living/carbon/human/H in GLOB.carbon_list)
			if(H.real_name == body.last_assailant && H != body && H != owner)
				suspect = H
				break
	if(!suspect)
		bot_say(owner, ";[body.real_name] is dead in [where]. Nothing to go on yet.")
		return
	bot_log(src, "the scan on [body] points at [suspect]")
	file_murder(suspect, "Forensics put them on the body of [body.real_name] in [where].")
	bot_say(owner, ";Security, [body.real_name] was killed in [where]. Forensics say it was [suspect.real_name]. Pick them up.")

#undef BOT_DETECTIVE_REACH
#undef BOT_SCAN_NAMES_BARE_HANDS
#undef BOT_SCAN_NAMES_GLOVED
