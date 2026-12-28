// Self-preservation: ANY bot patches itself up when hurt, instead of only ever treating
// OTHERS (goals/treat_patient.dm, Doctor/CMO-only) while ignoring its own wounds - a real
// crew member reaches for a bandage on themselves the same as for anyone else. Reuses
// every generic medical proc treat_patient.dm already built (patient_needs_treatment(),
// get_medical_supplies(), pick_treatment_item(), aim_at_worst_wound(),
// restock_medical_supplies(), find_reachable_healing_machine()) with the bot's own owner
// passed in as the "patient" - none of those were ever actually restricted to Doctor/CMO,
// just called that way by try_medical_round() (job-gated) up to now. Every job runs this
// check (see handle_wander(), bot_brain.dm) - an engineer bandaging a burn from a bad
// wire is exactly as normal as a doctor doing the same.
//
// Three tiers, escalating only as far as actually needed:
// 1. self_treat - patch up with whatever's already carried (fast, no travel).
// 2. Still carrying nothing - restock_medical_supplies() grabs more from wherever's
//    NEAREST (acquire_item_type.dm picks nearest-reachable, not station-wide-random) -
//    very often the bot's own department, since that's usually where it got hurt in the
//    first place, giving "check for department healing first" for free without needing a
//    separate area-restricted search.
// 3. Nearest-supply search comes up completely empty and the bot's still hurt - head to
//    Medbay specifically and climb into a sleeper/cryo cell, the same real destination
//    escort_to_sleeper.dm (treat_patient.dm) sends an incapacitated PATIENT to, just
//    self-admitted instead of dragged in by someone else. Mirrors load_patient()'s exact
//    MouseDrop_T approach, which deliberately never closes the machine afterward - an open
//    sleeper/cryo cell doesn't container_resist on movement (relaymove()/Exited() in both
//    sleeper.dm and cryo.dm gate on `!state_open`), so the bot can walk itself back out
//    for ordinary duty the instant something else needs it, without any extra eject logic.

/// Healing medicine still in somebody's blood, working (goals/chem_lab.dm's kinds: tricordrazine, the fluorides, styptic, silver sulf...).
/proc/bot_healing_in_blood(mob/living/L)
	for(var/datum/reagent/R in L.reagents?.reagent_list)
		if(R.volume >= 1 && bot_chem_kind(R.type) == "heal")
			return TRUE
	return FALSE

/// Starts self_heal if it's hurt and nothing it took is still working: with no supplies on it, or a suit in the way, it goes to Medbay's sleeper (try_seek_medbay_healing()) instead.
/datum/bot_brain/proc/try_self_heal_round()
	if(!patient_needs_treatment(owner) || bot_healing_in_blood(owner))
		return FALSE //a pill or a patch it took is still at work: another on top does nothing more
	// Not with a beast of Lavaland at it: clear of it first. A miner with a legion's skulls on it set its accelerator down to put a patch
	// on, and was bitten to death picking the gun back up (Bot Shift mfdeath2 run1, Jude Marlowe).
	if(on_lavaland() || gym_run)
		var/mob/living/simple_animal/hostile/asteroid/beast = fauna_close(4)
		if(beast && (beast.melee_damage_upper > 0 || beast.ranged)) //a goldgrub's no danger
			return FALSE
	// In a hardsuit or a firesuit, a bandage does nothing (clothing_in_the_way(), treat_patient.dm) and there may be no
	// patch to stick on over it. The suit isn't coming off out here: medbay's sleeper works through anything.
	aim_at_worst_wound(owner)
	if(clothing_in_the_way(owner) && !pick_treatment_item(owner, TRUE))
		return nanosuit_on() ? patch_up() : try_seek_medbay_healing() //goals/robust.dm
	// Nothing on it to use, and it looked for some only a few minutes ago: straight to Medbay, not another look.
	if(world.time < no_medical_supplies_until && !pick_treatment_item(owner))
		return try_seek_medbay_healing()
	if(!pick_treatment_item(owner) && try_walk_in_sleeper()) //goals/walk_in_clinic.dm
		return TRUE
	return assign_goal(new /datum/bot_goal/self_heal())

// Same immediate-rechain idea as continue_medical_round() - finish treating one wound,
// check immediately whether more's needed (another item, a restock, or a trip to Medbay)
// instead of waiting out the normal wander pace.
/datum/bot_brain/proc/continue_self_heal_round()
	continue_goal_chain(CALLBACK(src, PROC_REF(try_self_heal_round)), TRUE)

/datum/bot_goal/self_heal/resolve_target(datum/bot_brain/bot)
	if(!bot.patient_needs_treatment(bot.owner))
		return
	target = bot.owner

/datum/bot_goal/self_heal/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/self_treat())

/datum/bot_goal/self_heal/on_success(datum/bot_brain/bot)
	bot.continue_self_heal_round()

// Only reachable once self_treat's own step has already tried restocking and come up
// empty (see that step's execute() below) - still hurt with nothing left to treat with.
// Escalate to Medbay instead of just leaving the bot to limp around injured for the rest
// of the round.
/datum/bot_goal/self_heal/on_give_up(datum/bot_brain/bot)
	if(bot.patient_needs_treatment(bot.owner))
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, try_seek_medbay_healing)))

/datum/bot_strategy/self_treat/New()
	. = ..()
	steps = list(new /datum/bot_step/self_treat())

/datum/bot_strategy/self_treat/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_brain
	/// Until when there's no point looking for bandages again: it looked, and there were none to be had.
	var/no_medical_supplies_until = 0
	/// Looks in a row that found none (self_treat). Each one waits longer for the next.
	var/no_medical_supplies_times = 0

/datum/bot_step/self_treat
	// One-shot per strategy attempt, same idea as treat_patient's own tried_restock - a
	// station with nothing left to restock from shouldn't burn a fresh suspend cycle
	// (goal_suspend_count) on every single re-check while still treating itself.
	var/tried_restock = FALSE
	/// Applications in a row that did nothing - see treat_patient's step. This one once ran for 25 minutes.
	var/useless_clicks = 0

/datum/bot_step/self_treat/execute(datum/bot_brain/bot)
	if(!bot.patient_needs_treatment(bot.owner))
		bot.no_medical_supplies_times = 0
		return GOAL_STEP_SUCCESS //nothing left to do
	bot.aim_at_worst_wound(bot.owner)
	var/obj/item/clothing/covering = bot.clothing_in_the_way(bot.owner)
	var/obj/item/I = bot.pick_treatment_item(bot.owner, !!covering)
	if(covering && !I)
		bot_log(bot, "can't bandage myself through [covering]")
		return GOAL_STEP_FAIL //on_give_up() sends it to medbay
	if(!I)
		if(!tried_restock)
			tried_restock = TRUE
			if(bot.restock_medical_supplies(bot_needs_antitox(bot.owner), bot.owner))
				bot_log(bot, "hurt and out of medical supplies - going to restock")
				return GOAL_STEP_PENDING
		// 5 minutes, then 10, then 20 while there's still none. A miner a little hurt out on Lavaland looked every 5 minutes and gave it up
		// each time, five times over (Bot Shift night2 run11, Devon Whitfield).
		var/rest = 5 MINUTES * (2 ** min(bot.no_medical_supplies_times, 2))
		bot.no_medical_supplies_times++
		bot_log(bot, "hurt and nothing reachable to restock medical supplies with - not looking again for [rest / (1 MINUTES)] minutes")
		bot.no_medical_supplies_until = world.time + rest
		return GOAL_STEP_FAIL
	var/hurt_before = bot.owner.getBruteLoss() + bot.owner.getFireLoss() + bot.owner.getToxLoss()
	var/dose_before = I.reagents?.total_volume
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	bot_log(bot, "treating myself with [I]")
	bot.help_intent_for_self() //goals/eat_and_drink.dm
	// Unlike treating ANOTHER patient (treat_patient.dm's own step, which heals
	// synchronously - stack/medical/attack()'s do_mob channel only triggers when M ==
	// user), self-application always goes through that channel (a real few-second "you
	// begin applying..." delay) - use_item_on() yields for that real time internally
	// (melee_attack_chain() -> attack() -> do_mob(), mobs.dm) before returning, same as
	// defibrillate()/paddles.attack() elsewhere in this system.
	bot.use_item_on(I, bot.owner)
	if(!bot.patient_needs_treatment(bot.owner))
		return GOAL_STEP_SUCCESS
	// A pill or a patch works as it goes, not on the spot: three in a row, no less hurt the moment after each, used to be "this isn't
	// doing anything for me" and a give-up, 87 times in three long shifts, with three patches gone each time.
	if(istype(I, /obj/item/reagent_containers))
		// Unless it never went in: the same patch still full in hand. That was a "success", nothing in the blood the moment after, and
		// another go at once: 263 in one second for one bot (tools/bot_gym/hollow_goals.py, 2026-11-22). Medbay, then.
		if(!QDELETED(I) && !isnull(dose_before) && I.reagents && I.reagents.total_volume >= dose_before && !bot_healing_in_blood(bot.owner))
			bot_log(bot, "[I] didn't go in")
			bot.no_medical_supplies_until = world.time + 2 MINUTES
			return GOAL_STEP_FAIL
		bot_log(bot, "[I]'s in - it'll work as it goes")
		return GOAL_STEP_SUCCESS
	useless_clicks = (bot.owner.getBruteLoss() + bot.owner.getFireLoss() + bot.owner.getToxLoss() < hurt_before) ? 0 : useless_clicks + 1
	if(useless_clicks >= 3)
		bot_log(bot, "this isn't doing anything for me")
		return GOAL_STEP_FAIL
	addtimer(CALLBACK(src, PROC_REF(continue_self_treat), bot), CLICK_CD_MELEE)
	return GOAL_STEP_PENDING

/// Another application after CLICK_CD_MELEE, if this step's still the one the goal is on.
/datum/bot_step/self_treat/proc/continue_self_treat(datum/bot_brain/bot)
	if(QDELETED(bot) || bot.state != BOT_STATE_GOAL || bot.current_strategy?.steps?[bot.current_step_index] != src)
		return //goal moved on (succeeded/failed/replaced) while we were waiting - don't act on stale state
	var/result = execute(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

// ============================================================
// Medbay escalation: nothing reachable to self-treat with anywhere - go get into a real
// healing machine instead of just staying hurt.
// ============================================================

/datum/bot_brain/proc/try_seek_medbay_healing()
	if(!patient_needs_treatment(owner) || bot_shuttle_boarding()) //the shuttle's got a first aid kit: Medbay's a walk away from it
		return FALSE
	maybe_call_medic() //bot_requests.dm - and sets off for Medbay regardless: whichever of them gets there first
	return assign_goal(new /datum/bot_goal/seek_medbay_healing()) || try_wait_in_medbay()

/// How hurt (health against max) somebody has to be to go and wait in Medbay with no sleeper free
#define BOT_WAIT_IN_MEDBAY_HURT 0.5
/// How long they wait there to be seen
#define BOT_MEDBAY_WAIT (2 MINUTES)
/// How long before they'd go and wait again, whether or not anybody came
#define BOT_MEDBAY_WAIT_AGAIN (6 MINUTES)
/// How long before it sets off again, having found no way there or been called away on it
#define BOT_MEDBAY_NO_WAY_AGAIN (1 MINUTES)
/// How often somebody waiting looks for a sleeper that's come free
#define BOT_MEDBAY_WAIT_LOOK (15 SECONDS)

/datum/bot_brain
	/// When it would next go and wait in Medbay to be seen (try_wait_in_medbay())
	var/next_medbay_wait = 0

/// Badly hurt, nothing to treat it with and no sleeper it can get into: to Medbay on foot, to wait where the doctors are. It went back to
/// work instead: 87 of the crew in 72 rampage shifts, 51 of them never seen to, and an engineer on 2 health filmed fetching a flash, a
/// burger and a drink until it collapsed (tools/testkit/film_action.py, 2026-12-27). A doctor knows of anybody hurt in Medbay
/// (knows_of_casualty()). The medics are there already.
/datum/bot_brain/proc/try_wait_in_medbay()
	if(world.time < next_medbay_wait || owner.health > owner.maxHealth * BOT_WAIT_IN_MEDBAY_HURT || is_medical_job() || gone_loud() || on_lavaland())
		return FALSE
	// The long rest only starts once it's there (wait_to_be_seen/hurt start()). Started on setting off, somebody called away on the way, or who
	// gave up on it, went back to work for six minutes as if they'd been (batch run_suits, 2026-12-27).
	next_medbay_wait = world.time + BOT_MEDBAY_NO_WAY_AGAIN
	var/turf/spot = medbay_drop_spot() //goals/security_medevac.dm
	if(spot && assign_goal(new /datum/bot_goal/see_a_doctor/hurt(spot)))
		return TRUE
	bot_log(src, "at [round(owner.health)] health, and [spot ? "couldn't set off to wait in Medbay at [bot_coord(spot)]" : "no way into Medbay to wait"]")
	return FALSE

/// Hurt rather than ill (goals/sabotage_virus.dm): waits to be patched up, or for a sleeper to come free.
/datum/bot_goal/see_a_doctor/hurt
	doing = "going to Medbay to get patched up"

/datum/bot_goal/see_a_doctor/hurt/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target) || !bot.patient_needs_treatment(bot.owner))
		target = null

/// Off to Medbay from a fight, the blows on the way don't turn it round to it (bot_brain.dm)
/datum/bot_goal/see_a_doctor/hurt/fights_it_itself(datum/bot_brain/bot, mob/living/user)
	return target && bot.keeps_running_from(user)

/datum/bot_goal/see_a_doctor/hurt/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/wait_to_be_seen/hurt())
	return list(S)

/// A sleeper's come free, or there's still something the doctor left: straight on to it
/datum/bot_goal/see_a_doctor/hurt/on_success(datum/bot_brain/bot)
	bot.continue_self_heal_round()

/datum/bot_step/paced/wait_to_be_seen/hurt
	max_clicks = 80
	var/next_look = 0

/datum/bot_step/paced/wait_to_be_seen/hurt/start(datum/bot_brain/bot)
	ends_at = world.time + BOT_MEDBAY_WAIT
	bot.next_medbay_wait = world.time + BOT_MEDBAY_WAIT_AGAIN
	next_look = world.time + BOT_MEDBAY_WAIT_LOOK
	if(!bot.gym_scripted)
		bot_say(bot.owner, pick("Can somebody patch me up?", "I need a doctor over here.", "Anybody in? I'm hurt pretty bad."))
	bot_log(bot, "hurt, at [round(bot.owner.health)] health: here to be seen")
	bot_tally("went to be seen, hurt")
	// Over the radio as well, whatever it called for before it got here: in 18 of 22 waits nobody came, and none of them had said a word on
	// the radio from there (batch run_engfix, 2026-12-27).
	if(!bot.is_medical_job())
		bot.next_call_time = 0
		bot.call_for(/datum/bot_request_kind/medical, pick("I'm hurt and waiting in [get_area_name(bot.owner, TRUE)], can a doctor come?", "Medic to [get_area_name(bot.owner, TRUE)], please. I'm hurt pretty bad."))
	return TRUE

/// Stands about until it's been treated, a sleeper's free, or the wait's up.
/datum/bot_step/paced/wait_to_be_seen/hurt/do_click(datum/bot_brain/bot)
	if(world.time > ends_at || !bot.patient_needs_treatment(bot.owner) || bot_healing_in_blood(bot.owner))
		return FALSE
	if(world.time >= next_look)
		next_look = world.time + BOT_MEDBAY_WAIT_LOOK
		var/atom/M = bot.find_reachable_healing_machine(bot.owner, TRUE)
		if(M && !(istype(M, /obj/machinery/sleeper) && !bot_sleeper_dose_for(M, bot.owner, outside = TRUE)))
			bot_log(bot, "[M] has come free")
			return FALSE
	bot.hold_still_for(3 SECONDS)
	bot.idle_fidget()
	wait_for = 20
	return TRUE

#undef BOT_WAIT_IN_MEDBAY_HURT
#undef BOT_MEDBAY_WAIT
#undef BOT_MEDBAY_WAIT_AGAIN
#undef BOT_MEDBAY_NO_WAY_AGAIN
#undef BOT_MEDBAY_WAIT_LOOK

/datum/bot_brain
	/// When it got out of a sleeper that had nothing more for it, and a minute. It climbed straight back in otherwise.
	var/sleeper_no_use_until = 0

/datum/bot_goal/seek_medbay_healing
	var/atom/machine_target

/datum/bot_goal/seek_medbay_healing/resolve_target(datum/bot_brain/bot)
	if(!bot.patient_needs_treatment(bot.owner))
		return
	// Already resting in one - let it keep healing there instead of hopping to another;
	// find_reachable_healing_machine() would skip this exact one anyway once its own
	// occupant var is filled (both finders check `if(S.occupant): continue`), which used
	// to send the bot straight back out looking for a SECOND empty machine instead of
	// just sitting still in the one it's already in.
	if(istype(bot.owner.loc, /obj/machinery/sleeper) || istype(bot.owner.loc, /obj/machinery/atmospherics/components/unary/cryo_cell))
		return
	var/atom/M = bot.find_reachable_healing_machine(bot.owner, TRUE)
	if(!M)
		return
	// Not a sleeper with nothing in it for what's wrong. A Head of Personnel poisoned to 15 health climbed in, got nothing (no antitoxin in a
	// stock sleeper) and lay there three minutes (Bot Shift night3 run3, Shay Okonkwo).
	if(istype(M, /obj/machinery/sleeper) && !bot_sleeper_dose_for(M, bot.owner, outside = TRUE) && (world.time < bot.sleeper_no_use_until || !bot_has_medicine_in(bot.owner)))
		return
	target = bot.owner
	machine_target = M

/// Off to a sleeper from a fight, the blows on the way don't turn it round to it (bot_brain.dm)
/datum/bot_goal/seek_medbay_healing/fights_it_itself(datum/bot_brain/bot, mob/living/user)
	return target && bot.keeps_running_from(user)

/datum/bot_goal/seek_medbay_healing/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/self_admit(machine_target))

/datum/bot_goal/seek_medbay_healing/on_success(datum/bot_brain/bot)
	// Loops back to self_heal instead of straight to try_next_wander_candidate() - once
	// actually at Medbay there's often loose supplies reachable too, and a fresh self_heal
	// check naturally does nothing at all (patient_needs_treatment() false) the instant
	// the injection's done its job, same "recheck, only act if still needed" idea used
	// throughout this system.
	bot.continue_self_heal_round()

/datum/bot_strategy/self_admit
	var/atom/machine_target

/datum/bot_strategy/self_admit/New(atom/M)
	. = ..()
	machine_target = M
	var/datum/bot_step/move_to/to_machine = new()
	to_machine.step_target = M
	steps = list(to_machine, new /datum/bot_step/load_self(M))

/datum/bot_strategy/self_admit/is_feasible(datum/bot_brain/bot)
	return machine_target && !QDELETED(machine_target)

/datum/bot_step/load_self
	var/atom/machine_target
	var/doses = 0
	/// Looks in a row with nothing to give it and no better for it
	var/idle_looks = 0
	var/last_health

/// Anything medicinal working in it now
/proc/bot_has_medicine_in(mob/living/carbon/H)
	for(var/datum/reagent/R as anything in H?.reagents?.reagent_list)
		if(istype(R, /datum/reagent/medicine))
			return TRUE
	return FALSE

/// What a sleeper's occupant wants next, from what's wrong with them: epinephrine in crit (the only thing the sleeper gives then), saline
/// when short of blood, perfluorodecalin for suffocation, then bicaridine or kelotane for the worse of brute and burn. Null if nothing it
/// can give now helps. `outside`: asked before getting in, when the sleeper can't say yet what it would let it have.
/proc/bot_sleeper_dose_for(obj/machinery/sleeper/S, mob/living/carbon/human/H, outside = FALSE)
	if(S.bot_panel_wrong && S.scrambled_chems) //goals/medical_rounds.dm bot_sleeper_inject(): its buttons don't give what they say
		return null
	var/list/wants = list()
	if(H.health <= 0)
		wants += /datum/reagent/medicine/epinephrine
	if(H.blood_volume < BLOOD_VOLUME_SAFE)
		wants += /datum/reagent/medicine/salglu_solution
	if(H.getOxyLoss() > 30)
		wants += /datum/reagent/medicine/perfluorodecalin
	if(H.getToxLoss() > 10)
		wants += /datum/reagent/medicine/antitoxin //an upgraded sleeper's
	var/brute = H.getBruteLoss()
	var/burn = H.getFireLoss()
	if(brute >= burn && brute > 10)
		wants += list(/datum/reagent/medicine/bicaridine, /datum/reagent/medicine/kelotane)
	else if(burn > 10)
		wants += list(/datum/reagent/medicine/kelotane, /datum/reagent/medicine/bicaridine)
	for(var/chem in wants)
		// An upgraded sleeper gives up to 40u and most of these poison you at 30. Kit Brannigan pressed for Anti-Toxin six times and went from 67
		// health to crit in it (Bot Shift cp10 run2).
		var/datum/reagent/R = chem
		if(initial(R.overdose_threshold) && H.reagents?.get_reagent_amount(chem) + 10 >= initial(R.overdose_threshold))
			continue
		if((chem in S.available_chems) && (outside || S.chem_allowed(chem)) && !(burn <= 10 && chem == /datum/reagent/medicine/kelotane) && !(brute <= 10 && chem == /datum/reagent/medicine/bicaridine))
			return chem
	return null

/// A dose from inside, then another look a few seconds on: done once it's well (or no better for a minute and a half), out if it's left
/// the sleeper.
/datum/bot_step/load_self/proc/treat_tick(datum/bot_brain/bot, obj/machinery/sleeper/S)
	var/mob/living/carbon/human/H = bot.owner
	var/datum/reagent/chem = bot_sleeper_dose_for(S, H)
	if(chem && bot_sleeper_inject(S, chem, H, bot)) //goals/medical_rounds.dm
		doses++
		idle_looks = 0
		bot_log(bot, "dosed myself with [initial(chem.name)] in [S] (health [round(H.health)])")
	else if(!isnull(last_health) && H.health <= last_health + 1)
		idle_looks++
	else
		idle_looks = 0
	last_health = H.health
	addtimer(CALLBACK(src, PROC_REF(treat_on), bot, bot.current_goal, S), 4 SECONDS)

/// Four seconds into the sleeper: done once it's well (80 health) or has had its doses (22), out of the step if it's left the machine, otherwise another dose.
/datum/bot_step/load_self/proc/treat_on(datum/bot_brain/bot, datum/bot_goal/goal, obj/machinery/sleeper/S)
	if(QDELETED(bot) || bot.state != BOT_STATE_GOAL || bot.current_goal != goal || bot.current_strategy?.steps?[bot.current_step_index] != src)
		return
	if(QDELETED(S) || S.occupant != bot.owner)
		bot_log(bot, "out of the sleeper (now in [bot.owner.loc], [S?.occupant ? "[S.occupant] in it" : "empty"])")
		bot.advance_goal_step(FALSE)
		return
	if(bot.owner.health >= 80 || ++doses > 22)
		bot.advance_goal_step(TRUE)
		return
	// Nothing more it can give, and no better for what's in it: out, where it lay till the three minutes were up (convalescing(), bot_goals.dm)
	if(idle_looks >= 2 && bot.owner.health > 0 && !bot.owner.incapacitated()) //in crit it's the best place for it
		bot_log(bot, "[S] has nothing for what's wrong with me - getting out")
		S.relaymove(bot.owner)
		bot.sleeper_no_use_until = world.time + 1 MINUTES
		bot.advance_goal_step(S.occupant != bot.owner)
		return
	treat_tick(bot, S)

/datum/bot_step/load_self/New(atom/M)
	. = ..()
	machine_target = M

// Mirrors load_patient() (treat_patient.dm) exactly, just with the bot dragging ITSELF
// onto the machine instead of a patient it's pulling - MouseDrop_T(over_object, user)
// doesn't require the two to differ (a conscious player can self-admit into a sleeper the
// same way), and deliberately never calls close_machine() afterward, same as
// load_patient() - see this file's header comment for why that matters.
/datum/bot_step/load_self/execute(datum/bot_brain/bot)
	if(QDELETED(machine_target))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(machine_target))
		return GOAL_STEP_FAIL
	if(istype(machine_target, /obj/machinery/sleeper))
		var/obj/machinery/sleeper/S = machine_target
		if(S.occupant)
			return (S.occupant == bot.owner) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
		S.MouseDrop_T(bot.owner, bot.owner)
		if(S.occupant != bot.owner)
			return GOAL_STEP_FAIL
		bot_log(bot, "climbed into [S] to treat myself")
		bot_clinic_used(S, bot.owner, bot) //goals/walk_in_clinic.dm
		// Dosed for what's wrong, and again while it's still hurt, as a player works the sleeper's buttons from inside. It used to be one
		// 10u shot of bicaridine or kelotane at random: an officer at 13 health with 85 brute got kelotane twice and bled out lying in the
		// Brig's sleeper (w1c batch, run 11)
		treat_tick(bot, S)
		return GOAL_STEP_PENDING
	if(istype(machine_target, /obj/machinery/atmospherics/components/unary/cryo_cell))
		var/obj/machinery/atmospherics/components/unary/cryo_cell/C = machine_target
		if(C.occupant)
			return (C.occupant == bot.owner) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
		if(!C.state_open)
			C.open_machine()
		C.MouseDrop_T(bot.owner, bot.owner)
		// cryo.dm's MouseDrop_T only takes somebody who can't stand, so a bot on its feet never got in (a clone with sixty cloning
		// damage stood beside the cell, 2026-11-10). It climbs in and pulls the lid down itself, where a player would ask a doctor.
		if(C.occupant != bot.owner && bot.owner.Adjacent(C))
			C.close_machine(bot.owner)
		if(C.occupant != bot.owner)
			return GOAL_STEP_FAIL
		bot_log(bot, "climbed into [C] to treat myself")
		C.on = TRUE
		C.update_icon()
		return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

// ============================================================
// Bad mutations. A rad storm (round-14.43.45) left the crew with Spatial Instability, Tourette's and the like, and two of them
// blinked into space and suffocated without ever doing a thing about it. Anybody who's felt "the space around you twists sickeningly"
// knows something's wrong, and the cure is mutadone: Genetics keeps a bottle of pills. It fetches one if its own doors reach them,
// and failing that goes to Medbay and asks Medical, and a doctor brings one. With Spatial Instability (a blink is 10 to 15 tiles,
// any way) it keeps away from the hull till then. The user's ruling (2026-11-14): both.
// ============================================================

/proc/bot_bad_mutations(mob/living/carbon/human/H)
	. = list()
	if(!istype(H) || !H.dna)
		return
	for(var/datum/mutation/human/M as anything in H.dna.mutations)
		if(M.quality == NEGATIVE)
			. += M

/// Whether L has mutadone working in them.
/proc/bot_mutadone_in_blood(mob/living/L)
	return L.reagents && L.reagents.get_reagent_amount(/datum/reagent/medicine/mutadone) >= 1

/// A mutadone pill on it: in a hand, a pocket, the bag, or a bottle of them in any of those.
/proc/bot_carried_mutadone(mob/living/carbon/human/H)
	for(var/obj/item/reagent_containers/pill/P in H.GetAllContents())
		if(P.reagents?.get_reagent_amount(/datum/reagent/medicine/mutadone) >= 1)
			return P
	return null

/// How much of what's within a blink of here (10 to 15 tiles) is space, 0 to 1.
/proc/bot_space_within_blink(turf/T)
	var/space = 0
	var/total = 0
	for(var/turf/S in range(13, T))
		total++
		if(isspaceturf(S))
			space++
	return total ? space / total : 0

/datum/bot_brain
	/// When it may next go looking for mutadone itself, rather than asking Medical
	var/next_mutadone_fetch = 0
	/// When it may next set off for Medbay about a mutation. Walked out of Medbay again by its next stroll and sent back by this duty (every 2-4 s
	/// while it's out), an assistant with Spatial Instability made 39 trips to the same spot in ten minutes (bm5_ev1 run5, Robin Castellanos).
	var/next_mutation_medbay_trip = 0

/// The duty's try: a pill it carries is swallowed; else it goes for the bottle it can reach (once in three minutes); else it goes to Medbay
/// (once in five) and asks over the radio, where the doctors are. TRUE if it's on to something.
/datum/bot_brain/proc/try_cure_mutation()
	if(bot_carried_mutadone(owner))
		return assign_goal(new /datum/bot_goal/take_mutadone())
	if(world.time >= next_mutadone_fetch)
		next_mutadone_fetch = world.time + 3 MINUTES
		var/datum/bot_goal/acquire_item_type/mutadone/G = new()
		if(assign_goal(G))
			bot_log(src, "a bad mutation - going for mutadone")
			bot_say(owner, pick("Ugh, something's not right with me. Mutadone.", "I feel wrong. Need mutadone.", "That storm's done something to me..."))
			return TRUE
	// None it can get to itself: Medbay, where the doctors are, and the radio
	if(!bot_in_medbay(owner) && world.time >= next_mutation_medbay_trip)
		var/turf/T = medbay_drop_spot()
		if(T && assign_goal(new /datum/bot_goal/walk_up_to(T)))
			next_mutation_medbay_trip = world.time + 5 MINUTES
			bot_log(src, "a bad mutation, and no mutadone of my own to get - off to Medbay")
			return TRUE
	var/where = get_area_name(owner, TRUE)
	return call_for(/datum/bot_request_kind/medical, pick("Anyone got mutadone? I've picked up a bad mutation, I'm in [where].", "Medical, could I get some mutadone in [where]? Something's wrong with my genes.", "Need mutadone in [where], please."), "mutadone")

/datum/bot_duty/cure_mutation
	name = "getting rid of a bad mutation"
	tier = BOT_DUTY_URGENT
	priority = 60
	interval_min = 20
	interval_max = 45

/datum/bot_duty/cure_mutation/try_start(datum/bot_brain/bot)
	if(!length(bot_bad_mutations(bot.owner)) || bot_mutadone_in_blood(bot.owner))
		return FALSE
	return bot.try_cure_mutation()

/datum/bot_goal/acquire_item_type/mutadone
	item_type = /obj/item/storage/pill_bottle/mutadone
	lawful = TRUE
	doing = "getting some mutadone"

/datum/bot_goal/acquire_item_type/mutadone/on_success(datum/bot_brain/bot)
	if(length(bot_bad_mutations(bot.owner)))
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/take_mutadone()), TRUE)

/// One pill of it, swallowed, and the bottle left where it was found for the next one.
/datum/bot_goal/take_mutadone
	doing = "taking mutadone"

/datum/bot_goal/take_mutadone/resolve_target(datum/bot_brain/bot)
	target = bot_carried_mutadone(bot.owner) ? bot.owner : null

/datum/bot_goal/take_mutadone/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/self_treat/S = new
	S.steps = list(new /datum/bot_step/feed_mutadone())
	return list(S)

/// A mutadone pill out of the bottle and into somebody: itself (target is its own owner), or a patient a doctor's stood by.
/datum/bot_step/feed_mutadone

/datum/bot_step/feed_mutadone/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/who = bot.current_goal?.target
	if(!istype(who) || !bot.owner.Adjacent(who))
		return GOAL_STEP_FAIL
	var/obj/item/reagent_containers/pill/P = bot_carried_mutadone(bot.owner)
	if(!P)
		return GOAL_STEP_FAIL
	var/obj/item/storage/pill_bottle/bottle = istype(P.loc, /obj/item/storage/pill_bottle) ? P.loc : null
	if(bottle && !SEND_SIGNAL(bottle, COMSIG_TRY_STORAGE_TAKE, P, bot.owner.drop_location()))
		return GOAL_STEP_FAIL
	if(!(P in bot.owner.held_items) && !bot.owner.put_in_hands(P))
		return GOAL_STEP_FAIL
	bot.use_item_on(P, who)
	if(!QDELETED(P) && P.loc == bot.owner)
		return GOAL_STEP_FAIL //it didn't go down
	bot_log(bot, who == bot.owner ? "took a mutadone pill" : "gave [who] a mutadone pill")
	// The bottle stays where it came from, for whoever's next: the patient's own trip picked it up, into a hand or the bag
	if(who == bot.owner && bottle && (bottle in bot.owner.GetAllContents()))
		if(bottle.loc == bot.owner) //a hand, a pocket
			bot.owner.dropItemToGround(bottle)
		else if(isitem(bottle.loc))
			SEND_SIGNAL(bottle.loc, COMSIG_TRY_STORAGE_TAKE, bottle, bot.owner.drop_location())
		bot_log(bot, "left [bottle] [isturf(bottle.loc) ? "where it was" : "in [bottle.loc]"]")
	return GOAL_STEP_SUCCESS

/// A doctor answering "anyone got mutadone?": a pill from Genetics' bottle, then to them with it.
/datum/bot_brain/proc/bring_mutadone_to(mob/living/carbon/human/P)
	if(!istype(P) || P.stat == DEAD || !length(bot_bad_mutations(P)))
		return FALSE
	if(bot_carried_mutadone(owner))
		return assign_goal(new /datum/bot_goal/give_mutadone(P))
	var/datum/bot_goal/acquire_item_type/mutadone/for_patient/G = new()
	G.patient = P
	return assign_goal(G)

/datum/bot_goal/acquire_item_type/mutadone/for_patient
	var/mob/living/carbon/human/patient

/datum/bot_goal/acquire_item_type/mutadone/for_patient/on_success(datum/bot_brain/bot)
	if(!QDELETED(patient) && patient.stat != DEAD && length(bot_bad_mutations(patient)))
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/give_mutadone(patient)), TRUE)

/datum/bot_goal/give_mutadone
	lawful = TRUE
	doing = "bringing somebody mutadone"
	var/mob/living/carbon/human/patient

/datum/bot_goal/give_mutadone/New(mob/living/carbon/human/P)
	. = ..()
	patient = P

/datum/bot_goal/give_mutadone/resolve_target(datum/bot_brain/bot)
	if(QDELETED(patient) || patient.stat == DEAD || !length(bot_bad_mutations(patient)) || bot_mutadone_in_blood(patient) || !bot_carried_mutadone(bot.owner))
		return
	target = patient

/datum/bot_goal/give_mutadone/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/self_treat/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/feed_mutadone())
	return list(S)

/// With Spatial Instability: off the hull. A blink goes 10 to 15 tiles any way at all, and from the edge of the station that's
/// as often as not out into space with no suit on. Somewhere further in, till it's cured. A suit on, it's a walk back.
/datum/bot_duty/blink_off_the_hull
	name = "keeping off the hull"
	tier = BOT_DUTY_URGENT
	priority = 70
	interval_min = 15
	interval_max = 30

/datum/bot_duty/blink_off_the_hull/try_start(datum/bot_brain/bot)
	if(!bot.owner.dna || !(locate(/datum/mutation/human/badblink) in bot.owner.dna.mutations) || bot.is_eva_ready())
		return FALSE
	var/turf/here = get_turf(bot.owner)
	if(!here || (!is_station_level(here.z) && !bot.gym_run))
		return FALSE
	var/space_here = bot_space_within_blink(here)
	if(space_here < 0.05)
		return FALSE
	var/turf/inner = bot.further_from_space(space_here)
	if(!inner)
		return FALSE
	bot_log(bot, "Spatial Instability, and [round(space_here * 100)]% of a blink from here is space - moving further in, to [bot_coord(inner)] ([round(bot_space_within_blink(inner) * 100)]% there)")
	return bot.assign_goal(new /datum/bot_goal/walk_up_to(inner))

/// Somewhere a blink's less likely to end in space than here: Medbay's lobby, or a few spots round about, the least space first.
/datum/bot_brain/proc/further_from_space(space_here)
	var/list/scores = list()
	var/turf/medbay = medbay_drop_spot()
	if(medbay)
		scores[medbay] = bot_space_within_blink(medbay)
	// Floors it can get to (the reach flood its route checks use, bot_pathing_permissive.dm), each tried in turn. Drawn from every floor within
	// 20 tiles, through the walls, the spots were mostly rooms it couldn't get into (in a full gym the arenas round about; in a round, rooms
	// its ID doesn't open), and with the best three tried it stayed by the hull or went a few tiles in: 4 of the night's 21 full gyms (night
	// 2026-12-06). A flood too big to keep (null) leaves every floor in.
	var/region = bot_flood_reachable(owner, get_turf(owner), /turf/proc/bot_reachable_strict, route_card(), !can_path_through_space())
	var/list/near = list()
	for(var/turf/open/floor/T in range(20, owner))
		if(path_region_has(region, T) != 0)
			near += T
	for(var/i in 1 to min(12, length(near)))
		var/turf/T = pick_n_take(near)
		if(istype(T.loc, /area/space) || is_blocked_turf(T, TRUE))
			continue
		scores[T] = bot_space_within_blink(T)
	while(length(scores))
		var/turf/best
		for(var/turf/T as anything in scores)
			if(!best || scores[T] < scores[best])
				best = T
		if(scores[best] > space_here - 0.05)
			return null
		scores -= best
		if(can_walk_lawfully_to(best))
			return best
	return null

/// How hurt (health against max) it has to be to break off a job to see to itself (mind_injuries())
#define BOT_HURT_BREAK_OFF 0.5

/datum/bot_brain
	/// When it next weighs breaking off what it's doing to see to its own hurts (mind_injuries())
	var/next_injury_look = 0

/// Badly hurt in the middle of a job: it breaks off and sees to itself, as anybody would before carrying on. try_self_heal_round() is
/// only asked between jobs (the wander loop, bot_brain.dm), and a bot whose jobs chain one into the next never gets there: a janitor
/// beaten to a third of its health mopped and changed lights for minutes on end (Bot Shift watch1 run4, Jude Marlowe, flagged by the Bot
/// Watch as hurt_untreated, bot_watch.dm). Not in a fight, an arrest or a getaway, not while it's seeing to somebody else or already on
/// its way to be seen to, not off on Lavaland's long walks, and a look every ten seconds. With nothing to heal with and nowhere to go,
/// back to work, and not asked again for two minutes.
/datum/bot_brain/proc/mind_injuries()
	next_injury_look = world.time + 10 SECONDS
	if(state != BOT_STATE_GOAL || !current_goal || gym_scripted || owner.stat != CONSCIOUS || owner.incapacitated() || owner.handcuffed || gone_loud())
		return FALSE
	if(owner.health > owner.maxHealth * BOT_HURT_BREAK_OFF || !patient_needs_treatment(owner) || bot_healing_in_blood(owner) || convalescing())
		return FALSE
	var/datum/bot_goal/G = current_goal
	if(bot_watch_heals_self(G) || bot_watch_treats(G) || istype(G, /datum/bot_goal/run_from) || istype(G, /datum/bot_goal/shelter_from_storm) || istype(G, /datum/bot_goal/seek_air) || istype(G, /datum/bot_goal/refill_internals) || istype(G, /datum/bot_goal/trek_to) || istype(G, /datum/bot_goal/ride_mining_shuttle) || istype(G, /datum/bot_goal/mech_errand))
		return FALSE
	// Nor a boss fight: the hunt sees to its own hurts (cores, pens, the jaunter, backing off). Two hunters hurt beside the colossus dropped
	// the fight to put a patch on, and it shot them as they turned away (Bot Shift, 2026-12-12).
	if(istype(G, /datum/bot_goal/megafauna_hunt))
		return FALSE
	// Nor with a prisoner in tow, unless it's close to dropping: an officer on 43 health let go of a traitor, took hold again and let go again
	// three times on the way to the Brig (Bot Shift fights_s2 run1, Vic Sorrento)
	if(istype(G, /datum/bot_goal/brig_prisoner) && owner.pulling == G.target && owner.health > owner.maxHealth * 0.25)
		return FALSE
	// On Lavaland with nothing on it to treat with, Medbay is the trip up, and the mining duty sends a hurt miner on it (head_back_reason(),
	// goals/mining.dm). A miner sick with a flesh-eating virus dropped the ore box it was taking up to the shuttle to see to itself, found
	// nothing to use, and died in the outpost (Bot Shift batch real_b109_colossus run1, Reese Tanaka).
	if(istype(G, /datum/bot_goal/haul_ore_box) || (on_lavaland() && !pick_treatment_item(owner)))
		return FALSE
	var/was = replacetext("[G.type]", "/datum/bot_goal/", "")
	drop_goals("hurt - seeing to it first")
	if(try_self_heal_round())
		bot_log(src, "at [round(owner.health)] health - broke off [was] to see to it")
		bot_tally("broke off a job to heal")
		return TRUE
	bot_log(src, "at [round(owner.health)] health, nothing to see to it with and nowhere to go - back to work")
	next_injury_look = world.time + 2 MINUTES
	return FALSE

#undef BOT_HURT_BREAK_OFF
