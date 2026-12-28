// The bot brain: one /datum/bot_brain for every crew member bot, ticked every two seconds by SSprocessing (process()).
//
// What a bot is doing is one of four states: BOT_STATE_WANDER (between jobs), BOT_STATE_GOAL (an errand, bot_goals.dm), BOT_STATE_COMBAT
// (a fight, handle_combat() below) and BOT_STATE_ARREST (an officer making an arrest, goals/security_patrol.dm).
//
//  - process(): the reflexes that run whatever the state is (put itself out, step out of a beam or a blob's reach, mind its air, get
//    up), then the state's own handler. A thrown exception is caught and logged per bot (bot_log_exception()): one bot's bad tick
//    doesn't stop the others being ticked.
//  - handle_wander(): the ladder a bot with nothing on climbs, most pressing first. What can't wait (BOT_DUTY_URGENT duties, bot_duties.dm);
//    the department's rounds (medical, engineering, atmospherics, botany... each on its own clock, BOT_ROUND_LOOK_GAP); the day job
//    (BOT_DUTY_WORK); putting what's in its hands away (tidy_hands(), bot_human.dm); a seat it's sat in (hangout_until); a stroll
//    already under way (pursuing_kind); then free time (BOT_DUTY_LEISURE: a smoke, the arcade, a bite, a break, goals/leisure.dm), a
//    snack from a machine, a lootable locker or item in view (find_item_goal(), bot_items.dm), and last of all a stroll.
//  - A stroll is a pursuit of kind "wander" (bot_pursuits.dm): begin_wander_pick() -> try_next_wander_candidate() -> pursue() and
//    on_pursuit_finished() when it ends. Where it goes: pick_poi_destination() (BOT_STROLL_POI_PERCENT of them: an area the job's
//    keywords name, else anywhere; the nearest of three areas most of the time, BOT_STROLL_NEAR_PERCENT) or pick_local_destination() (the
//    rest: within six tiles), both through wander_area_ok() (no
//    maintenance without a maintenance ID, no other department's staff-only rooms) and is_wanderable_turf() (no cell, no shuttle,
//    nowhere dangerous). How long it stops there is wander_dwell_time() (bot_human.dm).
//  - Combat is by sight: handle_combat() chases, fights and runs by the numbers in bot_fighting.dm; on_attacked() starts it.
//  - Memory: forget_deleted() keeps the long-lived lists from holding what's been deleted (a hard delete otherwise).
// Entry points from outside: START_PROCESSING in New() (a /datum/bot_brain is made by spawn_bot_crew_member(), bot_lifecycle.dm), and
// assign_goal() (bot_goals.dm) for everything that hands the brain an errand.

#define BOT_STATE_WANDER "wander"
#define BOT_STATE_COMBAT "combat"
#define BOT_STATE_GOAL "goal"
#define BOT_STATE_ARREST "arrest" //Hippie. Security bots only - see handle_arrest() (goals/security_patrol.dm).
/// How long a bot keeps looking for someone it's fighting after losing sight of them
#define BOT_COMBAT_LOST_TIMEOUT 150
/// Force an item in hand needs before it's swung instead of a fist.
#define BOT_COMBAT_WEAPON_FORCE 8
/// Share of its health below which a bot stops fighting and runs.
#define BOT_COMBAT_RUN_AT 0.35
/// How long without being hit before a bot decides the fight's over
#define BOT_COMBAT_CALM_DOWN 80
/// How far a bot sees (the default client view radius) - see can_see_target()
#define BOT_SIGHT_RANGE 7
/// After no way to where it's chasing, how long till combat_chase() looks for one there again
#define BOT_CHASE_LOOK_GAP (3 SECONDS)
/// How long a fight goes on with its foe in sight and no way to them before it's let go (handle_combat())
#define BOT_COMBAT_NO_WAY_PATIENCE (20 SECONDS)
/// And how long after that they aren't gone for again on sight (no_way_foe)
#define BOT_NO_WAY_FOE_REST (1 MINUTES)

// Idle ladder timings, in deciseconds, kept here so the numbers can be read and tuned in one place (handle_wander()).
/// How soon a department round (medical, atmospherics, botany...) is looked at again: 5-15 s, each on its own clock so two don't land together.
#define BOT_ROUND_LOOK_GAP rand(50, 150)
/// Between a stroll being picked and the next pick: spacing only, while it's still walking there. The stop at the end is wander_dwell_time().
#define BOT_STROLL_SPACING rand(10, 30)
/// How long a stroll's area is written off for after the bot couldn't get to it (failed_areas): 3-6 minutes.
#define BOT_STROLL_AREA_AVOID rand(1800, 3600)
/// How long it stays sat on a chair a stroll ended on (try_sit_down()): 15-45 s.
#define BOT_STROLL_SIT_TIME rand(150, 450)
/// Out of a hundred: a stroll goes to a place picked by the job's keywords (pick_poi_destination()), not to somewhere within six tiles.
#define BOT_STROLL_POI_PERCENT 65
#define BOT_STROLL_CANDIDATES 3
#define BOT_STROLL_NEAR_PERCENT 50
/// A room it strolled to isn't strolled to again for this long while there are others to go to (pick_poi_destination(), recent_strolls).
#define BOT_STROLL_AGAIN (4 MINUTES)
/// Out of a hundred: with nothing else to do, it goes for an item or a locker it can see (find_item_goal()) before strolling.
#define BOT_STROLL_ITEM_PERCENT 25
/// Out of a hundred: with a vending machine a couple of steps off, it goes and buys something before strolling (try_vend_snack()).
#define BOT_STROLL_SNACK_PERCENT 30
/// Between one trip to a vending machine and the next, whether or not it sold anything: 1-3 minutes.
#define BOT_SNACK_GAP rand(600, 1800)
/// Out of a hundred, each tick (2 s) once its gap is up: a seated bot yawns, sighs or looks about (sit_fidget()). With the gap, one every 25-70 s.
#define BOT_SIT_EMOTE_PERCENT 30
/// The least between two of them: 20-60 s.
#define BOT_SIT_EMOTE_GAP rand(200, 600)

/mob/living/carbon/human
	var/datum/bot_brain/bot_brain

/datum/bot_brain
	/// The body it drives.
	var/mob/living/carbon/human/owner
	/// What it's doing: one of the BOT_STATE_* above.
	var/state = BOT_STATE_WANDER
	/// Whoever it's fighting, in BOT_STATE_COMBAT.
	var/mob/living/attacker
	/// Not before this does a bot between jobs start another stroll (it idles, idle_fidget(), till then).
	var/next_wander_time = 0
	/// When it next says something unprompted (handle_idle_chat(), bot_chatter.dm).
	var/next_chat_time = 0
	/// When it next answers somebody doing it harm or noise at it, so one scuffle isn't answered with a shout a tick.
	var/next_reaction_time = 0
	/// When it next does an idle emote (yawn, sigh...).
	var/next_emote_time = 0
	/// While it's seated (a desk, a break, a service, a stroll that ended on a chair) it stays till this, unless work comes up.
	var/hangout_until = 0
	/// A Bot Gym scenario about sit_fidget() sets this: a gym bot sat in a chair is otherwise quiet.
	var/gym_sits_fidget = FALSE
	/// When the bot will next think about buying something from a vending machine it's standing near.
	var/next_snack_time = 0
	/// The machine a stroll in progress is heading for, see try_vend_snack().
	var/datum/weakref/snack_vendor
	/// Stroll destinations still to try this time round (begin_wander_pick()).
	var/wander_retry_count = 0
	/// Times running that no stroll anywhere has worked out.
	var/wander_fail_streak = 0
	/// A stroll's picks were cut short for somebody stood in the way: when they run out, a moment's wait, not the long one (try_next_wander_candidate())
	var/stroll_waits_on_person = FALSE
	/// The spot the last stroll couldn't get to: not the next pick in a room it's shut in (try_next_wander_candidate())
	var/turf/failed_wander_spot
	/// Area -> world.time it's worth trying as a stroll's destination again: where it couldn't get to, BOT_STROLL_AREA_AVOID ago.
	var/list/area/failed_areas
	/// When it next thinks of one of its own objectives (try_personal_objective(), bot_playstyles.dm).
	var/next_personal_objective_time = 0
	var/next_medical_check_time = 0 //Hippie. Paces try_medical_round() (goals/treat_patient.dm) the same way personal objectives are paced below.
	var/next_engineering_check_time = 0 //Hippie. Paces try_engineering_round() (goals/setup_tesla_engine.dm).
	var/next_atmos_check_time = 0 //Hippie. Paces try_atmos_round() (goals/setup_atmospherics.dm).
	var/next_contamination_check_time = 0 //Hippie. Paces try_contamination_round() (goals/respond_to_contamination.dm).
	var/next_seen_hazard_try = 0 //Hippie. When a hazard it can see, with nothing it could do about it a moment ago, is looked at again.
	var/next_fire_check_time = 0 //Hippie. Paces try_fire_response_round() (goals/respond_to_fire.dm).
	var/next_refill_check_time = 0 //Hippie. Paces try_refill_internals_round() (goals/refill_internals.dm).
	var/next_self_heal_check_time = 0 //Hippie. Paces try_self_heal_round() (goals/self_heal.dm).
	var/next_eva_check_time = 0 //Hippie. Paces try_eva_gearing_round() (goals/gear_up_eva.dm).
	// See tank_needs_refill() (goals/refill_internals.dm) - the highest pressure seen on
	// the CURRENT internals tank (last_seen_internals_tank), reset whenever the tank
	// itself changes.
	var/obj/item/tank/internals/last_seen_internals_tank
	var/internals_tank_max_pressure_seen = 0
	/// Weakref to an internals tank a cut-short refill left in a canister; try_retrieve_stranded_tank() goes back for it
	var/datum/weakref/stranded_refill_tank
	// See continue_goal_chain()/run_goal_chain_link() below - TRUE for the brief window
	// between a chained goal ending (goal_succeeded(), bot_goals.dm - which resets state
	// to BOT_STATE_WANDER synchronously) and its scheduled continuation actually running
	// one tick later. handle_wander() bows out entirely while this is set, so none of
	// its OWN checks (a fire it can see, a contamination alarm, EVA re-gearing, its own
	// tank running low, ...) can win the race and steal the goal slot the continuation
	// was about to claim.
	var/goal_chain_pending = FALSE
	// Paces consolidate_id_into_pda() (bot_items.dm) - now run for every bot regardless
	// of state/goal, not just as one step inside acquire_captains_id's ensure_tools.
	// Every crew-member bot that happens to be carrying both its own ID and its own PDA
	// (the common case - most jobs spawn with both) should tuck the card away the same
	// way, not just the one specific bot mid-hack on the captain's office.
	var/next_id_consolidation_check_time = 0
	// Combat by sight - see handle_combat()/can_see_target()
	var/combat_last_seen = 0
	var/turf/combat_last_seen_turf
	var/turf/combat_path_turf
	/// When combat_chase() began finding no way to where it was going (0: it has one), and when it last looked
	var/chase_no_route_since = 0
	var/chase_no_route_last = 0
	/// Where combat_chase() last found no way to, and when it looks for one there again (BOT_CHASE_LOOK_GAP)
	var/turf/chase_no_route_turf
	var/chase_next_look = 0
	/// Somebody it gave up a fight with for want of a way to them (handle_combat()), and till when it doesn't go for them again on sight
	var/datum/weakref/no_way_foe
	var/turf/no_way_foe_turf
	var/no_way_foe_until = 0
	var/last_hit_by_attacker = 0
	// When this bot last radioed security about being attacked (see bot_call_security(), goals/security_patrol.dm)
	var/next_assault_report_time = 0

/datum/bot_brain/New(mob/living/carbon/human/new_owner)
	. = ..()
	bot_index_objs() //bot_registry.dm - the one world scan, as the first bot wakes up instead of in the middle of its thinking
	owner = new_owner
	owner.bot_brain = src
	next_chat_time = world.time + rand(50, 150)
	next_personal_objective_time = world.time + rand(600, 1800)
	START_PROCESSING(SSprocessing, src)
	if(owner.buckled)
		owner.buckled.unbuckle_mob(owner, force = TRUE)

	// See triggerAlarm()/cancelAlarm() (goals/respond_to_contamination.dm) - registers
	// unconditionally rather than only for atmos-response jobs, since a bot's assigned
	// role can't change after spawn anyway and the handler itself already checks
	// is_atmos_response_job() before doing anything - simpler to just always be in the
	// list than to track add/remove around a value that never changes.
	GLOB.atmos_alert_bots += src
	register_security()

	// create_mob_hud() (code/_onclick/hud/hud.dm) is only ever called from Login() and
	// refuses to run without a client ("if(!client || hud_used) return") - since a bot
	// never logs in, hud_used stays permanently null, which silently breaks anyone
	// trying to Observe it: observer.dm's observe() gates the whole HUD-display branch
	// on `mob_eye.hud_used` being set, so admins/ghosts could see a bot's camera view
	// move but never its inventory/HUD overlay. Build the HUD directly, bypassing the
	// client check, since a bot absolutely can be the target of a real client's view.
	if(!owner.hud_used)
		owner.hud_used = new owner.hud_type(owner)
		owner.update_sight()
		SEND_SIGNAL(owner, COMSIG_MOB_HUD_CREATED)

/datum/bot_brain
	/// When forget_deleted() next runs
	var/next_forget_time = 0

/// What a bot remembers about things, mostly cooldowns on them, lasts as long as the bot does, dead or alive, and anything
/// deleted while it's on one of these lists can't be garbage collected. An explosion in a busy room left a dozen hard
/// deletes, at 15-50 ms a time, each of them the server standing still.
/datum/bot_brain/proc/forget_deleted()
	next_forget_time = world.time + 1 MINUTES
	GLOB.bot_toxins?.forget_deleted()
	bot_forget_deleted_globals()
	for(var/list/memory in list(failed_blockers, failed_tool_targets, known_tool_sources, failed_engine_parts, failed_atmos_parts, set_down_items, door_button_presses, door_buttons_out_of_reach, busy_doors, breach_kit_cache, vendor_blocked, vacuum_doors, clear_way_failed, failed_refill_canisters, failed_refill_streaks, morgue_blocked, unweld_rested, science_blocked))
		for(var/datum/thing in memory.Copy())
			if(QDELETED(thing))
				memory -= thing
	// What it's in the middle of, after a blast: an air alarm it was going to clean, the dispenser it was pouring at. A goal after
	// something that's gone is over; a step that's done with something that's gone lets go of it.
	if(pursue_target && QDELETED(pursue_target))
		stop_pursuit()
	if(current_goal?.target && QDELETED(current_goal.target))
		drop_goals("what it was after is gone")
	if(suspended_goal?.target && QDELETED(suspended_goal.target))
		release_claim(suspended_goal)
		suspended_goal = null
		suspended_strategy = null
		suspended_step_index = 0
	for(var/datum/bot_strategy/strategy in list(current_strategy, suspended_strategy) + current_goal?.strategies + suspended_goal?.strategies) // the ones not tried yet too
		for(var/datum/bot_step/step as anything in strategy.steps)
			bot_forget_deleted_in(step)
	bot_forget_deleted_in(src) // last_failed_blocker, upgrade_blocked and the rest of what it notes about things

/// Takes what's been deleted out of a datum's vars and its lists, one level down.
/proc/bot_forget_deleted_in(datum/D)
	for(var/name in D.vars)
		if(name == "vars")
			continue
		var/value = D.vars[name]
		if(islist(value))
			var/list/L = value
			for(var/datum/thing in L.Copy())
				if(QDELETED(thing))
					L -= thing
		else if(istype(value, /datum))
			var/datum/thing = value
			if(QDELETED(thing))
				D.vars[name] = null

/datum/bot_brain
	/// Mobs it set itself as the LAssailant of (the monkeys fed to slimes, goals/xenobiology.dm), as weakrefs: LAssailant is a plain
	/// reference, and a body gibbed while a monkey it fed was still about was a hard delete (a gib hunt, tools/gc_hunt/bot_gib_hunt.dm)
	var/list/assailant_marks

/// Notes that `M` has this bot's body in its LAssailant, so Destroy() takes it back out.
/datum/bot_brain/proc/mark_as_assailant(mob/M)
	if(LAZYLEN(assailant_marks) > 20) //the ones that are gone
		for(var/datum/weakref/old as anything in assailant_marks.Copy())
			if(!old.resolve())
				assailant_marks -= old
	LAZYADD(assailant_marks, WEAKREF(M))

/datum/bot_brain/Destroy()
	STOP_PROCESSING(SSprocessing, src)
	stop_pursuit()
	for(var/datum/weakref/mark as anything in assailant_marks)
		var/mob/marked = mark.resolve()
		if(marked && owner && marked.LAssailant == owner)
			marked.LAssailant = null
	assailant_marks = null
	GLOB.atmos_alert_bots -= src
	GLOB.bot_security_brains -= src
	for(var/key in GLOB.bot_work_claims.Copy()) // a bot gibbed with a job in hand stayed the one doing it, and was a hard delete (bot_goals.dm)
		if(GLOB.bot_work_claims[key] == src)
			GLOB.bot_work_claims -= key
	arrest_suspect = null
	if(owner && owner.bot_brain == src)
		owner.bot_brain = null
	owner = null
	attacker = null
	return ..()

/// Whether an admin is told of a caught exception: once in 30 seconds for each file and line. One that goes on (every few seconds in one
/// bot's tick: "$metal".amount, 173 times in four shifts) was a red line in admin chat each time; runtime.log has every one.
/proc/bot_exception_worth_telling(exception/e)
	var/static/list/told_at = list()
	var/key = "[e.file]:[e.line]"
	if(told_at[key] && world.time < told_at[key] + 30 SECONDS)
		return FALSE
	told_at[key] = world.time
	return TRUE

/// Where a caught exception came from, for the line that logs it: the procs on the call stack that e.desc carries ("proc name:", "source
/// file:", "call stack:" and a line a proc), innermost first, as " <- a <- b <- c". A caught runtime used to log only its message and
/// the line it hit: "Cannot read "$metal".amount at material_container.dm:326" 173 times in four shifts, and no way to say which of the
/// bots' calls it was. Empty when the exception has no text to read it from.
/proc/bot_exception_stack(exception/e)
	if(!istext(e?.desc))
		return ""
	var/list/stack = list()
	var/in_stack = FALSE
	for(var/line in splittext(e.desc, "\n"))
		line = trim(line)
		if(findtext(line, "call stack:"))
			in_stack = TRUE
			continue
		if(!in_stack || !length(line))
			continue
		if(copytext(line, 1, 3) == "- ")
			line = copytext(line, 3)
		stack += copytext(line, 1, 100)
		if(length(stack) >= 6)
			break
	return length(stack) ? " <- [jointext(stack, " <- ")]" : ""

/// When the brain first looked (process()), as a world.time; 0 before. A gym scenario that hurts the bot from its start waits for it: every
/// arena of a full gym's part starts in the same second, and in that crowd the first look came 3 to 5 s after the bot spawned (night 2026-12-05).
/datum/bot_brain/var/first_look_at = 0
/// When the state handler of the tick still going started (process()), 0 when none is; the state it started in; and the last one logged
/datum/bot_brain/var/handler_since = 0
/datum/bot_brain/var/handler_state
/datum/bot_brain/var/handler_skip_noted = 0
/// world param bot-tick-guard=off: ticks run their handlers over a sleeping one's again, for A/B
GLOBAL_VAR_INIT(bot_tick_guard_off, world.params["bot-tick-guard"] == "off")

/datum/bot_brain/process(delta_time)
	if(QDELETED(owner))
		return PROCESS_KILL
	if(!first_look_at)
		first_look_at = world.time || 1
	mind_ghosting() //bot_comings.dm: dead a few seconds, it ghosts; brought back, the ghost's gone
	if(world.time >= next_forget_time)
		forget_deleted()
	if(is_changeling)
		mind_stasis() //goals/changeling.dm - before anything that gives up on a body that's stopped moving
	if(gym_scripted && state == BOT_STATE_WANDER)
		// Bot Gym bot between goals - it only does what its scenario asks (gym/bot_gym.dm). It still sees to its
		// own tank's valve, the way it still breathes, and puts itself out: those aren't errands (goals/refill_internals.dm).
		mind_being_held() //bot_reflexes.dm
		if(owner.incapacitated())
			floored = TRUE
		else if(owner.stat != DEAD)
			mind_hands()
			if(gym_tidies_hands)
				tidy_hands() //bot_human.dm
			if(!try_escape_flames())
				try_put_self_out()
			try_drift_back() //bot_hazards.dm: like putting itself out, not an errand
			try_get_back_from_breach() //bot_hazards.dm: as drifting back
			try_step_out_of_beam() //bot_hazards.dm
			try_escape_zap() //bot_hazards.dm
			try_step_off_field_line() //bot_hazards.dm
			try_escape_landing() //bot_hazards.dm
			try_step_out_of_mule_route() //bot_mule_traffic.dm
			notice_open_canister() //foundation/threat_read.dm: getting out of a plasma leak, not an errand either
			if(world.time >= next_air_check_time)
				next_air_check_time = world.time + 10
				manage_internals()
			if(opened_lockers)
				shut_my_lockers() //bot_items.dm: like tidying its hands, part of finishing a job, not an errand
			if(stashed_bag && back_from_space)
				take_back_bag() //goals/space_ruins.dm: the end of a trip out, as above
		return
	if(owner.stat == DEAD)
		// Not PROCESS_KILL: a bot brought back with the defibrillator (goals/treat_patient.dm) has to pick up where it
		// left off, and nothing would ever start its brain again - it stood where it was revived for the rest of the
		// shift. Dead, this costs a comparison a second. What it was in the middle of dies with it.
		if(state != BOT_STATE_WANDER || current_goal || pursuing_kind)
			if(state == BOT_STATE_ARREST)
				end_arrest("died")
			drop_goals("died")
			attacker = null
			state_before_combat = null
			state = BOT_STATE_WANDER
		return
	mind_being_held() //bot_reflexes.dm - the Resist button is the one thing that works when nothing else does
	if(owner.incapacitated())
		floored = TRUE
		return
	mind_hands()
	mind_nanosuit() //goals/robust.dm
	stay_armed()
	if(world.time >= next_watch_time)
		keep_an_eye_out() //bot_witness.dm
	else if(LAZYLEN(untold) && state != BOT_STATE_COMBAT && state != BOT_STATE_ARREST && !gym_scripted && !GLOB.bot_reflexes_off)
		// News for Security that the radio didn't carry (bot_radio.dm): an officer who comes by is told, not only one still there at the next
		// look round (5 to 7 s). In a full gym's crowd the officer came and went between two looks (night 2026-12-05).
		tell_officer_in_person()
	if(try_escape_pool())
		return
	// Set down inside a window's tile with nothing to do (a swarmer's teleport uses find_safe_turf()): off the pane, as a person would.
	// pursue() (bot_movement.dm) does the same before any errand's first route (goals/exploring.dm step_out_of_window()).
	if(step_out_of_window(null))
		return
	if(try_drift_back()) //bot_hazards.dm
		return
	if(try_get_back_from_breach()) //bot_hazards.dm
		return
	if(try_escape_flames()) //goals/respond_to_fire.dm
		return
	if(sizzle_until && try_step_from_sizzle()) //bot_hazards.dm: a machine's malfunction warning
		return
	if(!rads_noted && owner.radiation > RAD_MOB_SAFE)
		note_radiation() //bot_hazards.dm
	if(try_escape_landing()) //bot_hazards.dm: a shuttle about to land on it
		return
	if(try_escape_radiation()) //bot_hazards.dm
		return
	if(try_step_out_of_beam()) //bot_hazards.dm
		return
	if(try_escape_zap()) //bot_hazards.dm
		return
	if(try_step_off_field_line()) //bot_hazards.dm
		return
	if(try_step_out_of_mule_route()) //bot_mule_traffic.dm: stood in a MULE's way
		return
	if(notice_open_canister()) //foundation/threat_read.dm
		return
	if(try_put_self_out())
		return
	if(owner.pulling && try_breathe_for_the_dragged()) //goals/security_medevac.dm: somebody in crit it's pulling, short of breath
		return
	if(knocked_away && try_recover_knocked_item()) //bot_reflexes.dm: back for what was knocked out of its hands
		return
	if(set_down_items && state == BOT_STATE_WANDER && go_back_for_set_down()) //bot_items.dm
		return
	// Back aboard, the backpack left for the jetpack is gone for first, and swapped back on as it gets there (goals/space_ruins.dm). Only
	// the exploring duty's look did it, now and then: the walk over was left at the bag, and a stroll or an errand took it off again before
	// the next look, back and forth for four minutes of a shift (Bot Shift blockers7 run11, Rowan Kessler).
	if(stashed_bag && back_from_space && state == BOT_STATE_WANDER && take_back_bag())
		return
	if(length(GLOB.blob_cores) && dodge_blob()) //goals/blob.dm: off its edge, whatever else is going on
		return
	if(notice_monsters()) //goals/monster_response.dm: a spider, a carp, a xenomorph in sight
		return
	if(opened_lockers)
		shut_my_lockers() //bot_items.dm: secure lockers it opened, shut and locked once it's done at them
	if(world.time >= GLOB.bot_hazards_refresh_at) //bot_hazards.dm
		bot_refresh_hazards()
	if(talk_pause_until && hold_still_for_talk()) //bot_asks.dm: somebody said "wait"
		return
	if(card_wait_until > world.time && wait_for_my_card()) //bot_hopping.dm: somebody's bringing its ID
		return
	watch_for_freeze() //bot_movement.dm

	// Its own air before anything else, whatever state it's in (goals/refill_internals.dm): the tank's valve
	// open only where the air isn't breathable, and back inside for a refill before it runs out.
	if(world.time >= next_air_check_time)
		next_air_check_time = world.time + 10
		try
			mind_air_supply()
		catch(var/exception/air_error)
			bot_log_exception(src, "mind_air_supply", air_error)
	// Badly hurt mid-job: broken off to see to itself (goals/self_heal.dm). The wander loop's own look never comes for a bot whose jobs
	// chain one into the next.
	if(world.time >= next_injury_look)
		try
			mind_injuries()
		catch(var/exception/injury_error)
			bot_log_exception(src, "mind_injuries", injury_error)

	// TEMPORARY diagnostic wrap: an unexplained "Cannot execute 1.Copy()" (and an
	// intermittent "Cannot execute null.incapacitated()") has shown up in server logs
	// with no stack trace and no site in this module that visibly matches. Catching
	// here narrows it down decisively - if it's coming from bot code, this will name
	// exactly which proc and bot; if it keeps happening with this catch never firing,
	// it's proven to be unrelated to bot_brain entirely. Remove once resolved.
	// An officer on an errand still has eyes: someone wanted walking past gets picked up (goals/security_patrol.dm).
	if(state == BOT_STATE_GOAL && world.time >= next_security_check_time && is_security_job() && !istype(current_goal, /datum/bot_goal/brig_prisoner))
		next_security_check_time = world.time + rand(10, 20)
		try_spot_wanted()

	// A ruin's dead airlock it pried open, pulled shut behind it (shut_door_behind(), bot_items.dm).
	if(door_to_shut && !owner.incapacitated())
		try
			shut_door_behind()
		catch(var/exception/door_error)
			bot_log_exception(src, "shut_door_behind", door_error)

	// Shut in somewhere its ID doesn't open (bot_requests.dm): a look every minute or so, and a call for somebody
	// to come and get the door.
	// Not while its last tick is still asleep in a step. A miner buying a scanner at the vendor was shoved a tile off by this look between
	// its clicks, took its card back out of the vendor from two tiles away and left the scanner on the floor (Bot Shift orebox2 run1).
	if(world.time >= next_shut_in_look && !(handler_since && world.time < handler_since + 30 SECONDS))
		next_shut_in_look = world.time + rand(400, 700)
		try
			maybe_ask_to_be_let_out()
		catch(var/exception/shut_in_error)
			bot_log_exception(src, "maybe_ask_to_be_let_out", shut_in_error)

	// A light in the dark (goals/solars.dm): every few seconds, whatever else is going on.
	if(world.time >= next_light_check)
		try
			mind_the_dark()
		catch(var/exception/light_error)
			bot_log_exception(src, "mind_the_dark", light_error)

	// Some duties don't wait for the errand in hand to finish (bot_duties.dm).
	if(state == BOT_STATE_GOAL && world.time >= next_duty_interrupt_time)
		next_duty_interrupt_time = world.time + 20
		try
			check_duty_interrupts()
		catch(var/exception/duty_error)
			bot_log_exception(src, "check_duty_interrupts", duty_error)

	// This proc doesn't wait for what it calls (process() has waitfor 0), so a handler that sleeps (a route search, a click's pause) was
	// still going when the next second's tick ran a second one beside it, on the same goals. The reflexes above still run every tick.
	if(handler_since && world.time < handler_since + 30 SECONDS && !GLOB.bot_tick_guard_off)
		if(handler_skip_noted != handler_since)
			handler_skip_noted = handler_since
			bot_log(src, "TICK: the [handler_state] tick from [round((world.time - handler_since) / 10, 0.1)] s ago is still going, not starting another")
		bot_tally("brain ticks that waited for the last one")
	else
		if(handler_since)
			bot_log(src, "TICK: the [handler_state] tick from [round((world.time - handler_since) / 10)] s ago never came back - going on without it")
			bot_tally("brain ticks that never came back")
		handler_since = world.time || 1
		handler_state = state
		try
			switch(state)
				if(BOT_STATE_COMBAT)
					handle_combat()
				if(BOT_STATE_GOAL)
					handle_goal()
				if(BOT_STATE_ARREST)
					handle_arrest()
				else
					handle_wander()
		catch(var/exception/e)
			if(QDELETED(src) || QDELETED(owner)) //see below: the body went while this tick slept, and what was left of it read a null owner
				log_runtime("BOT AI: a tick outlived its body (state=[state]): [e] at [e.file]:[e.line]")
				return
			if(bot_exception_worth_telling(e))
				message_admins("<span class='danger'>BOT AI EXCEPTION</span> [ADMIN_FLW(owner)] [owner] in [state]: [e]")
			log_runtime("BOT AI EXCEPTION ([owner], state=[state]): [e] at [e.file]:[e.line][bot_exception_stack(e)]")
			GLOB.bot_shift?.note_bot_exception("BOT AI EXCEPTION ([owner], state=[state]): [e] at [e.file]:[e.line]") //gym/bot_shift.dm
		handler_since = 0

	// A click can sleep (human_pause(), a do_after(), a rune's chant) and the body be gibbed before it wakes: the human's Destroy() deletes
	// this brain, which stops processing and lets go of its owner. Nothing keeps ticking; this is the one tick unwinding, with nobody to drive.
	if(QDELETED(src))
		return
	handle_idle_chat()

	// Independent of state (wander/goal/combat) and never suspends anything - unlike
	// the goal-driven checks in handle_wander() (medical/EVA/engineering rounds), this
	// is a one-shot piece of housekeeping a real crewmember does once early on and
	// otherwise ignores, not something worth interrupting a goal for. consolidate_id_
	// into_pda() itself already no-ops instantly (a single locate() check) whenever
	// there's nothing to do, so calling it broadly here is cheap.
	if(world.time >= next_id_consolidation_check_time)
		next_id_consolidation_check_time = world.time + rand(150, 400)
		// Not halfway through a run of clicks. A HoP's own card went into its PDA in the middle of a transfer at the ID console, and the
		// transfer failed on the spot (full gym, the HoP whose bag hasn't room for a card).
		var/datum/bot_step/doing = (current_strategy && current_step_index <= length(current_strategy.steps)) ? current_strategy.steps[current_step_index] : null
		if(!istype(doing, /datum/bot_step/paced))
			consolidate_id_into_pda()

/datum/bot_brain
	/// Ran from a fight: not again before this.
	var/next_run_for_it = 0

/// Ends a fight: no attacker, no pursuit, back to the state it was in before (and its goal resumed). `reason` is for the log.
/datum/bot_brain/proc/disengage_combat(reason)
	bot_log(src, "disengaging from [attacker]: [reason]")
	attacker = null
	combat_last_seen_turf = null
	stop_pursuit()
	state = state_before_combat || BOT_STATE_WANDER
	state_before_combat = null
	owner.a_intent = INTENT_HELP
	if(state == BOT_STATE_GOAL)
		resume_goal()

/// What something is inside of, all the way out to whatever's actually sitting on a turf (a locker, a crate, a mech...)
/proc/bot_outermost_holder(atom/movable/A)
	while(A?.loc && !isturf(A.loc))
		A = A.loc
	return A

/// Whether this bot can see T right now, the way a person would: T is in view, or T is inside something in view that
/// the bot watched them get into a moment ago (last_seen_turf/last_seen_time are from its last sighting of them).
/// Never "sees" someone through a locker door it didn't see them climb behind.
/datum/bot_brain/proc/can_see_target(mob/living/T, turf/last_seen_turf, last_seen_time)
	var/turf/their_turf = get_turf(T) // not T.z - anything inside a locker has no coordinates of its own
	if(QDELETED(T) || !their_turf || their_turf.z != owner.z || is_blind(owner))
		return FALSE
	var/atom/movable/outer = bot_outermost_holder(T)
	var/list/seen = view(BOT_SIGHT_RANGE, owner)
	if(outer == T)
		return (T in seen)
	if(!(outer in seen))
		return FALSE
	return last_seen_turf && world.time - last_seen_time <= 30 && get_dist(get_turf(outer), last_seen_turf) <= 1

/// One tick of a fight (BOT_STATE_COMBAT), by sight. Ends it when they're down, cuffed, beaten, out of sight for BOT_COMBAT_LOST_TIMEOUT or
/// the bot is hurt enough to run; otherwise picks the move, from the specialist ones (bombs, guns, cover, flashes, kits: the procs it
/// calls, bot_fighting.dm and foundation/) down to a punch or a swing in reach and a chase out of it.
/datum/bot_brain/proc/handle_combat()
	if(QDELETED(attacker) || attacker.stat == DEAD)
		disengage_combat("they're down")
		return
	// Getting into its jaunt tunnel (step_into_jaunt(), bot_fighting.dm). It got the accelerator back out to shoot a skull instead.
	if(jaunt_open())
		return
	// The death trap set (goals/sabotage_deathtrap.dm): somebody it's put down goes in a bin alive, not finished on the floor
	if(deathtrap_ready && ishuman(attacker) && try_deathtrap_on(attacker))
		return
	// Crew fight to stop an attack, not to finish someone: once they're on the floor, cuffed or out cold, it's over. Two hunters
	// kicked a greytider to death on a hallway floor, with a doctor one of them. Only somebody out for trouble puts the boot in.
	var/mob/living/carbon/restrained = attacker
	// A nanosuit is the exception: it's up again in seconds and kills six more, so it's kept at until it's cuffed or dead (goals/fight_the_suit.dm)
	var/finishing_suit = bot_in_nanosuit(attacker) && !restrained.handcuffed && takes_on_suits(attacker)
	if(!finishing_suit && (attacker.stat != CONSCIOUS || (istype(restrained) && restrained.handcuffed) || (ishuman(attacker) && !up_to_no_good() && is_subdued(attacker))))
		var/mob/living/foe = attacker
		disengage_combat(attacker.stat != CONSCIOUS || !restrained.handcuffed ? "they're down" : "they're restrained")
		after_the_fight(foe) //bot_playstyles.dm
		return
	if(!finishing_suit && fight_is_won(attacker)) //bot_fighting.dm
		disengage_combat("they've had enough")
		return
	// Self-defense ends when the threat does: they've stopped hitting us, so we stop too. Not a beast of Lavaland's still after it, kept off between
	// shots (goals/mining.dm beast_still_after_me()).
	if(!finishing_suit && world.time - last_hit_by_attacker > BOT_COMBAT_CALM_DOWN && !beast_still_after_me(attacker))
		disengage_combat("they've stopped fighting")
		return
	// Fights are fought by sight, not by knowing where everyone is: lose them and it's off to where they were last
	// seen, then give up. (This used to chase anyone within 12 tiles through walls, and punch them through locker doors.)
	var/visible = can_see_target(attacker, combat_last_seen_turf, combat_last_seen)
	// Shot by them from out of sight: back at the spot it came from, or out of its line (foundation/gunfight.dm)
	var/turf/shot_spot = visible ? null : unseen_shot_from(attacker)
	if(shot_spot)
		combat_last_seen = world.time
		combat_last_seen_turf = shot_spot
		if(answer_unseen_fire(attacker, shot_spot))
			return
	if(visible)
		combat_last_seen = world.time
		combat_last_seen_turf = get_turf(attacker)
	else if(world.time - combat_last_seen > BOT_COMBAT_LOST_TIMEOUT)
		disengage_combat("lost sight of them")
		return
	if(visible && get_dist(owner, attacker) > 12)
		disengage_combat("they got away")
		return

	if(!visible)
		// A beast of Lavaland's in sight range in the dark, seen or felt a moment ago, is fought the miners' way all the same (fight_fauna()),
		// the accelerator fired where it is. Out there an unlit tile two off is out of sight. A miner walked to where it last saw a watcher,
		// into its claws, and stepped back while it recharged, and fired once in fifteen seconds before it went down (Bot Shift night5 run12).
		if(istype(attacker, /mob/living/simple_animal/hostile/asteroid) && get_dist(owner, attacker) <= BOT_SIGHT_RANGE && world.time - max(combat_last_seen, last_hit_by_attacker) <= 5 SECONDS && fight_fauna(attacker))
			return
		// Getting away from a fuel tank they're dragging, or keeping clear of it, and out of sight of them behind it (foundation/threat_read.dm):
		// not back to where they were. Its back to them on its way out, it turned a second into it to go back past the tank (gym, night
		// 2026-12-06).
		if((world.time < tank_dodge_until || tank_dodged) && mind_the_tank(attacker))
			return
		// In cover from somebody shooting from out of sight, and with nothing to shoot back with not walking up to them after (foundation/gunfight.dm)
		if(hold_cover_from(attacker))
			return
		if(keeps_out_of_unseen_fire(attacker))
			disengage_combat("keeping out of the way of somebody shooting from where I can't see")
			return
		var/turf/last_turf = combat_last_seen_turf
		if(last_turf && get_turf(owner) != last_turf)
			combat_chase(last_turf)
		return

	// Watched them climb into a locker or crate: get it open (or bash it, locked or welded), don't punch through the door.
	if(!isturf(attacker.loc))
		var/atom/movable/hideout = bot_outermost_holder(attacker)
		if(!owner.Adjacent(hideout))
			combat_chase(hideout)
			return
		stop_pursuit()
		owner.changeNext_move(CLICK_CD_MELEE)
		var/obj/structure/closet/C = hideout
		if(istype(C) && !C.opened && C.can_open(owner))
			bot_log(src, "opening [C] to get at [attacker]")
			use_atom(C)
			return
		var/obj/item/weapon = owner.get_active_held_item()
		if(weapon && weapon.force > 0)
			use_item_on(weapon, hideout, harm = TRUE)
		else
			owner.a_intent = INTENT_HARM
			owner.UnarmedAttack(hideout, TRUE)
		bot_log(src, "bashing [hideout] - [attacker] is hiding in it")
		return

	// A tank bomb in their hands: from range or not at all (bot_fighting.dm)
	if(bot_held_bomb(attacker) && stand_off_bomber(attacker))
		return
	// A fuel tank: off one it's stood by when they've a gun (foundation/threat_read.dm), and one beside them, shot (foundation/tactics.dm)
	if(mind_the_tank(attacker) || try_tank_shot(attacker))
		return
	// A gun on it and nothing to shoot back with: into cover (foundation/threat_read.dm)
	if(mind_the_gun(attacker))
		return
	// Out of the light to fire from where they can't see it (foundation/gunfight.dm)
	if(fight_from_the_dark(attacker))
		try_attack_from_range(attacker)
		return
	// A botanist reaches for what it grew first - a death nettle up close, an acid melon or a
	// primed combustible lemon from range (goals/botany_projects.dm).
	if(try_botany_weapon(attacker))
		if(owner.Adjacent(attacker))
			try_combat_sidestep(attacker)
		return
	if(istype(attacker, /mob/living/simple_animal/hostile/asteroid) && fight_fauna(attacker)) //bot_fighting.dm
		return
	// Coming at it from a few tiles off: a peel or a bar of soap down in front of them (foundation/slips.dm)
	if(!owner.Adjacent(attacker) && try_slip_throw(attacker))
		return
	if(try_run_for_it())
		return
	if(try_smoke_grenade(attacker) || try_chem_weapon(attacker)) //goals/chem_lab.dm
		return
	if(try_flash(attacker) || try_suit_kit(attacker)) //bot_playstyles.dm, goals/fight_the_suit.dm
		return
	// A gun and them only a melee weapon: out of their reach, and the gun (apex/combat.dm)
	if(try_kite(attacker))
		return
	if(contest_weapon(attacker)) //foundation/loose_weapons.dm
		return
	reach_for_weapon() //bot_fighting.dm
	if(owner.Adjacent(attacker))
		stop_pursuit()
		fight_in_reach(attacker)
		try_combat_sidestep(attacker)
	else if(!try_suit_jump(attacker) && !try_attack_from_range(attacker))
		// apex/combat.dm: the gun recharging, across their line rather than at them. Or it's between shots (foundation/gunfight.dm fires
		// them between decisions): it holds where it is with the gun on them, not walks up to them because this one look came mid-shot.
		if(find_a_lane(attacker, "combat")) //foundation/lanes.dm: somebody in the way of the shot
			return
		if(!(find_usable_gun() && has_clear_shot(attacker) && (try_strafe(attacker) || world.time < next_taser_time)))
			owner.a_intent = INTENT_HARM
			// In sight and no way to them (behind glass, in a room its card doesn't open): a while of trying, then it lets them be and
			// goes about its business, called in as they were, rather than stood at the glass for good. A suit isn't gone for again on
			// sight for a minute (look_out_for_trouble(), bot_witness.dm), which sent it straight back to the same pane.
			if(!combat_chase(attacker) && chase_blocked_for() >= BOT_COMBAT_NO_WAY_PATIENCE)
				no_way_foe = WEAKREF(attacker)
				no_way_foe_turf = get_turf(attacker)
				no_way_foe_until = world.time + BOT_NO_WAY_FOE_REST
				disengage_combat("no way to get at them")
	else
		try_strafe(attacker) //apex/combat.dm: across their line of fire after a shot

/// What to hit somebody with: whatever's the heaviest thing in its hands, if that beats a fist. Nobody in a fight puts
/// down a fire extinguisher to punch.
/datum/bot_brain/proc/weapon_to_hand()
	var/obj/item/best
	for(var/obj/item/I in owner.held_items)
		if(istype(I, /obj/item/twohanded/spear/explosive))
			continue //for a nanosuit only (try_suit_kit(), goals/fight_the_suit.dm): it goes off on whatever it hits
		if(I.force >= BOT_COMBAT_WEAPON_FORCE && (!best || I.force > best.force))
			best = I
	if(best && owner.get_active_held_item() != best)
		owner.swap_hand()
	return owner.get_active_held_item() == best ? best : null

/// Alight: stop, drop and roll, by the Resist button a player would be pressing, which also deals with whatever's holding
/// the bot in place first. Not in the flames themselves, where lying on the floor is how it ends, and not in gear fire can't
/// get through. Bots used to burn to death on their feet, lighting everybody they brushed past: eight of a crew in one round.
/datum/bot_brain/proc/try_put_self_out()
	if(!owner.on_fire || owner.get_thermal_protection() >= FIRE_IMMUNITY_MAX_TEMP_PROTECT)
		return FALSE
	var/turf/open/T = owner.loc
	if(istype(T) && T.active_hotspot)
		return FALSE
	// Nor in plasma or near the flames. The roll's six seconds on the floor and the fire spreads to it meanwhile (Bot Shift n1213a run5,
	// Jordan Blake rolled at the edge of a plasma fire and died there).
	if(istype(T) && bot_too_near_fire(T))
		return FALSE
	// Six seconds on the floor, the gun dropped, with a drake about, is how a hunt ends: not while one is (goals/megafauna.dm holds_off_rolling())
	if(current_goal?.holds_off_rolling(src) || bot_hunted_by_megafauna(owner))
		return FALSE
	// Nor with a beast after it, or one of Lavaland's close by. A miner set alight by a watcher rolled two tiles from a goliath, and the
	// goliath held it down with its tentacles and beat it to death on the floor (Bot Shift batch real_b89_drake run1, Jude Marlowe). Two more
	// the same way in that rerun (real_b89_colossus run2, real_b89_bubblegum run2).
	for(var/mob/living/simple_animal/hostile/H in view(7, owner))
		if(H.stat != CONSCIOUS || H.faction_check_mob(owner) || istype(H, /mob/living/simple_animal/hostile/asteroid/hivelordbrood))
			continue
		if(H.target == owner || istype(H, /mob/living/simple_animal/hostile/asteroid))
			return FALSE
	bot_log(src, "on fire - stop, drop and roll")
	rolled_at = world.time
	INVOKE_ASYNC(owner, TYPE_VERB_REF(/mob/living, resist))
	return TRUE

/// When it last stopped, dropped and rolled (try_put_self_out()).
/datum/bot_brain/var/rolled_at = 0

/// Whether a goal given up just now went to a fire on the bot itself, not to anything about what it was working on: alight, or rolled in
/// the last 20 s (the roll puts down what it held, the RPED with it). A lathe that malfunctions sets the floor within four tiles alight.
/// Stepping out of flames counts (goals/respond_to_fire.dm try_escape_flames()): a gym engineer gave an APC up as it stepped out of a lathe
/// fire, before it was seen alight (night 2026-12-06).
/datum/bot_brain/proc/gave_up_to_fire()
	return owner.on_fire || (rolled_at && world.time < rolled_at + 20 SECONDS) || (fled_flames_at && world.time < fled_flames_at + 5 SECONDS)

/// When it last got out of flames it stood in (try_escape_flames(), goals/respond_to_fire.dm).
/datum/bot_brain/var/fled_flames_at = 0

/// Badly hurt and still being hit, anybody but security makes for Medbay, shouting. Standing and trading blows to the
/// death is what a script does: a doctor set on by a traitor stayed and punched it until it was dead. Returns TRUE if it ran (the fight
/// is over for it and the goal it was on is dropped), FALSE if it stays.
/datum/bot_brain/proc/try_run_for_it()
	if((is_security_job() && !bot_too_dangerous(attacker)) || world.time < next_run_for_it) //goals/security_tactics.dm
		return FALSE
	// An apex bot goes by the numbers (apex/combat.dm): winning, it stays in hurt or not; losing badly, it gets out, brave or not
	var/estimate = fight_estimate(attacker)
	if(estimate == "press")
		return FALSE
	var/hurt = owner.health <= owner.maxHealth * health_to_run_at()
	// Against a nanosuit the crew stands and fights until they're hurt, whatever the odds (goals/fight_the_suit.dm)
	var/stands_against_suit = bot_suit_to_fight(attacker) && takes_on_suits(attacker)
	if(estimate != "withdraw" && !hurt && (stands_against_suit || !(nerve < 0.7 && outmatched_by(attacker)))) //bot_fighting.dm
		return FALSE
	next_run_for_it = world.time + 30 SECONDS
	var/mob/living/from = attacker
	ran_from = WEAKREF(from)
	ran_tile = get_turf(owner)
	ran_tile_at = world.time
	state_before_combat = null //whatever it was doing can wait, and mustn't take the goal slot back from this
	drop_goals("running for it")
	disengage_combat("running for it")
	bot_say(owner, pick(";Help! [from] is trying to kill me!", ";Somebody help me, I'm being attacked!", ";I need help, [from] is after me!"))
	// Hurt, a sleeper it can walk into. Medbay's doors keep most of the crew out, and 60 of 116 runs in a 12-shift batch found none: it was
	// left stood beside whoever it had just run from, and the next look sent it back at them (bugs1112base). With none it gets away from
	// them all the same, if nothing's had it in the meantime (the search for a sleeper can take a moment).
	if(!(hurt && !bot_shuttle_boarding() && assign_goal(new /datum/bot_goal/seek_medbay_healing())) && state == BOT_STATE_WANDER)
		assign_goal(new /datum/bot_goal/run_from(from))
	return TRUE //either way the fight's over: handle_combat() has no attacker to go on with

/// A run from a fight is given up as cornered when it's been hit and hasn't left its tile for this long.
#define BOT_CORNERED_AFTER (2 SECONDS)

/// Whether a blow from `user` leaves this bot running: they're who it ran from (try_run_for_it()), and it's still covering ground. The first
/// blow on the way used to turn it round to fight, with another 30 seconds before it could run again: 37% of 1370 runs in 72 rampage shifts
/// were back in the fight within half a second, and a doctor on 2 health swung empty-handed at a traitor until it was dead (filmed
/// 2026-12-27). Cornered, it's a fight after all.
/datum/bot_brain/proc/keeps_running_from(mob/living/user)
	if(!ran_from || ran_from.resolve() != user || world.time >= next_run_for_it)
		return FALSE
	var/turf/here = get_turf(owner)
	// On the floor isn't cornered: half of those taken for it had been kicked or shoved down, and got up swinging (batch run_after, 2026-12-27)
	if(here != ran_tile || owner.incapacitated() || !(owner.mobility_flags & MOBILITY_STAND))
		ran_tile = here
		ran_tile_at = world.time
		return TRUE
	if(world.time < ran_tile_at + BOT_CORNERED_AFTER)
		return TRUE
	bot_log(src, "nowhere to run from [user]")
	ran_from = null
	return FALSE

#undef BOT_CORNERED_AFTER

/datum/bot_brain
	/// Who it last ran from a fight with, the tile it was on at their last blow, and since when (keeps_running_from()).
	var/datum/weakref/ran_from
	var/turf/ran_tile
	var/ran_tile_at = 0

/// Chase something, re-pathing only once it's moved off where the current path leads (same as arrests,
/// goals/security_patrol.dm) - this used to run a fresh pathfind every second of every fight.
/// TRUE if it's on its way, FALSE if there's no way to where it's headed (chase_blocked_for() says for how long).
/datum/bot_brain/proc/combat_chase(atom/target)
	var/turf/target_turf = get_turf(target)
	if(!target_turf)
		return FALSE
	// In the pool with this bot on the side short of breath, or a spot in the water it was headed for: round to the side, and a wait there
	// (poolside_instead(), bot_items.dm)
	var/turf/side = poolside_instead(target)
	if(side == get_turf(owner))
		stop_pursuit()
		return TRUE
	if(side)
		target = side
		target_turf = side
	if(pursuing_kind == "combat" && pursue_target == target && combat_path_turf && get_dist(combat_path_turf, target_turf) <= 1)
		return TRUE
	// No way to where they were a moment ago: another look in a few seconds, as a player tries the doors again, not a route search every
	// look. A clown stood at the Brig's glass with an operative in a Syndicate suit behind it asked for a way in 400 times a minute (Bot
	// Shift blockers5 run2, Redshirt McBeat).
	if(world.time < chase_next_look && chase_no_route_turf && get_dist(chase_no_route_turf, target_turf) <= 1)
		chase_no_route_last = world.time
		return FALSE
	combat_path_turf = target_turf
	. = pursue(target, "combat", force = TRUE)
	if(.)
		chase_no_route_since = 0
		chase_no_route_turf = null
		return TRUE
	chase_no_route_turf = target_turf
	chase_next_look = world.time + BOT_CHASE_LOOK_GAP
	// No way there at all: shut in a cell or a room with no door. A hunt kept asking for a route to where its mark was, twice a second,
	// until the goal's watchdog let go three minutes on; the steps now see how long it's been (chase_blocked_for()). A run of tries more
	// than ten seconds apart starts the count again.
	if(!chase_no_route_since || world.time > chase_no_route_last + 10 SECONDS)
		chase_no_route_since = world.time
	chase_no_route_last = world.time
	return FALSE

/// Let go of a fight for want of a way to them (handle_combat()), and they're still about where there was none: not gone for again on sight
/// for a while. Out of there, or come at it, they are (on_attacked() doesn't ask).
/datum/bot_brain/proc/no_way_to_foe(mob/living/who)
	return world.time < no_way_foe_until && no_way_foe?.resolve() == who && get_dist(who, no_way_foe_turf) <= 2

/// How long combat_chase() has been finding no way to where it's going, in a run of tries.
/datum/bot_brain/proc/chase_blocked_for()
	if(!chase_no_route_since || world.time > chase_no_route_last + 10 SECONDS)
		return 0
	return world.time - chase_no_route_since

/// The strike steps' chase (goals/robust.dm, goals/traitor.dm) after a mark that isn't in reach: the way to them, or when there's none (shut
/// in) a wait of a few seconds and another look, as a player does; after this long of finding none the kill is let go (FALSE ends the step).
#define BOT_CHASE_NO_ROUTE_PATIENCE (25 SECONDS)
/datum/bot_brain/proc/chase_for_a_kill(atom/go, datum/bot_step/paced/step)
	if(combat_chase(go))
		step.wait_for = 5
		return TRUE
	step.wait_for = rand(25, 40)
	return chase_blocked_for() < BOT_CHASE_NO_ROUTE_PATIENCE
#undef BOT_CHASE_NO_ROUTE_PATIENCE

/// Steps to a different tile still adjacent to the target after attacking, instead of standing still and trading blows on the same
/// tile: a harder target to line up, as a player circle-strafing in melee is. 45% of the time it's asked.
/datum/bot_brain/proc/try_combat_sidestep(mob/living/target)
	if(!prob(45))
		return
	var/turf/owner_turf = get_turf(owner)
	var/turf/target_turf = get_turf(target)
	if(!owner_turf || !target_turf)
		return
	var/list/candidates = list()
	for(var/d in GLOB.alldirs)
		var/turf/candidate = get_step(target_turf, d)
		if(!candidate || candidate == owner_turf || candidate == target_turf)
			continue
		if(candidate.density || isspaceturf(candidate) || !istype(candidate, /turf/open))
			continue
		if(bot_steps_into_pool(owner_turf, candidate)) //not off the side into the water mid-fight: a fall, and six seconds on its back in it
			continue
		if(get_dist(owner_turf, candidate) > 1) //must be reachable in a single step from here
			continue
		var/blocked = FALSE
		for(var/atom/movable/AM in candidate)
			if(AM.density)
				blocked = TRUE
				break
		if(blocked)
			continue
		candidates += candidate
	if(!candidates.len)
		return
	step_towards(owner, pick(candidates))

// Shared by every "goal succeeded, immediately move on to the next one" chain
// (continue_engineering_round() and friends, one per goal-file) - see goal_chain_
// pending's declaration above for why this needs to exist at all. end_goal() (bot_
// goals.dm) resets state to BOT_STATE_WANDER synchronously the instant a goal ends, but
// assign_goal() refuses to start a NEW one until state genuinely reads WANDER (it won't
// accept a call made from inside the still-finishing old goal) - so every one of these
// chains has always needed a 1-tick-deferred addtimer to let that reset land first.
// Confirmed in-game as a real, visible bug: an engineer bot that had just lit the first
// tesla emitter got pulled away mid-checklist (wandered off, then came back and
// finished the rest) by something else grabbing that exact gap before its own
// continuation ever got to run - and along the way, one emitter ended up skipped
// entirely for a while. Setting this flag right before scheduling the continuation, and
// having handle_wander() bow out entirely while it's set, gives the scheduled
// continuation first claim on the very next tick instead of racing it.
/// Runs `cb` one tick from now: what a goal that's done hands the brain to carry on to the next one in its chain (an engineer's checklist,
/// a botanist's next tray). It doesn't chain when the bot's properly hungry (has_pressing_need()) or has gone loud (a traitor), unless
/// `loud_too`. handle_wander() does nothing while goal_chain_pending is set, so nothing else takes the goal slot in the tick between.
/datum/bot_brain/proc/continue_goal_chain(datum/callback/cb, loud_too = FALSE)
	// Something of its own has become pressing - it's properly hungry (goals/eat_and_drink.dm). The work doesn't
	// chain straight on into more work: handle_wander() gets a look in, and comes back to the job after.
	if(has_pressing_need() && !loud_too)
		return
	if(!loud_too && gone_loud()) //goals/robust.dm: a tray of plants chains into the next for ever, and a traitor had got to 177
		return
	goal_chain_pending = TRUE
	addtimer(CALLBACK(src, PROC_REF(run_goal_chain_link), cb), 1)

/datum/bot_brain/proc/run_goal_chain_link(datum/callback/cb)
	goal_chain_pending = FALSE
	cb.Invoke()

/// One tick of BOT_STATE_WANDER, the bot with nothing on. Climbs the ladder in the header comment, and the first rung that takes the bot on
/// something returns; falling off the bottom starts a stroll. A rung that assigns a goal unbuckles the bot from a chair first.
/datum/bot_brain
	/// Inside something (a pod, a sleeper, a locker) at its last look: the look after it's out goes to what can't wait first (handle_wander())
	var/was_inside = FALSE

/datum/bot_brain/proc/handle_wander()
	if(goal_chain_pending)
		return
	// Mid-reach for something (human_pause(), bot_human.dm): finish that before strolling off. The pause
	// sleeps while this keeps ticking, and a bot that started its next wander leg in the middle of one
	// picked the item up from wherever it had walked to.
	if(world.time < mid_click_until)
		return

	// Sentenced for good (bot_law.dm): it isn't going to work today.
	if(owner.bot_life_sentence)
		serve_time()
		return
	// In a cell for a while: doing its time, or trying the window (goals/prisoner.dm).
	if(do_time())
		return
	// In one with no sentence running, and nobody coming back to it (goals/prisoner.dm)
	if(leave_idle_cell())
		return

	// Just out of a cloning pod, a sleeper, a locker: what can't wait is looked at now. Its looks while inside were all turned down
	// (assign_goal(), bot_goals.dm: not getting up for it) and put the next off a few seconds, and the first thing a Chief Engineer did on
	// stepping out of the pod was set off across the station for gloves, its own on its old body two tiles away; without its ID it never
	// got back into Genetics for them (Bot Shift ev1204 run3, Kit Brannigan).
	if(!isturf(owner.loc))
		was_inside = TRUE
	else if(was_inside)
		was_inside = FALSE
		for(var/datum/bot_duty/D as anything in my_duties(BOT_DUTY_URGENT))
			duty_next_check[D] = world.time

	// In a sleeper or cryo cell and not fit to get up yet (convalescing(), bot_goals.dm): nothing but what can't wait, and no strolls. A
	// clone that had climbed into cryo walked back out on its next wander and in again, every half second (Bot Shift capt1110).
	if(convalescing())
		run_duties(BOT_DUTY_URGENT)
		return

	// Whatever can't wait for anything below - the shuttle is leaving, the room is on fire (bot_duties.dm).
	if(run_duties(BOT_DUTY_URGENT))
		if(owner.buckled && state == BOT_STATE_GOAL) //up and off - unless the duty is to stay sat (aboard the shuttle)
			owner.buckled.unbuckle_mob(owner, force = TRUE)
		return

	// An operative has nothing to do but the operation (goals/nuke_ops.dm), nor a wizard but trouble: no errands, no strolls, no snacks.
	if(op_team || bot_wizard)
		idle_fidget()
		return

	// What it's after this part of the shift (bot_pursuits.dm): bored of it yet
	if(!gone_loud() && !gym_run)
		mind_pursuit()

	// A blob in sight, for anybody armed (goals/blob.dm).
	if(world.time >= next_blob_check)
		next_blob_check = world.time + 3 SECONDS
		if(fight_the_blob())
			return

	// Waiting somewhere on purpose - at departures for the shuttle, say (bot_duties.dm). Nothing below gets a look in
	// until whatever it's waiting for says the wait is over.
	if(holding_duty)
		if(holding_duty.keep_holding(src))
			holding_duty.while_holding(src)
			return
		holding_duty = null

	// Security: spotting someone wanted in plain sight is checked first and on a short
	// cadence (1-2s, not the 5-15s of the rounds below) - a suspect walking past is gone
	// by the time a slower poll comes around. Witnessed crimes don't wait for this at
	// all; they interrupt immediately via bot_security_witness_combat()
	// (goals/security_patrol.dm). No-ops instantly for every non-security job.
	if(world.time >= next_security_check_time)
		next_security_check_time = world.time + rand(10, 20)
		if(try_security_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Urgent patient care pre-empts everything else opportunistic - hanging out in a
	// chair, or mid-walk to an ordinary wander destination. This used to sit BELOW the
	// buckled/pursuing_kind gates below, which meant a doctor sitting down to "hang out"
	// (try_sit_down(), can buckle for up to 45s) or already mid-stroll to its next
	// wander spot would never even check on a crit patient until that unrelated
	// business finished - a real doctor doesn't finish their coffee break while someone
	// dies on the floor. assign_goal() (called via try_medical_round()) already cancels
	// any in-progress ordinary wander pursuit on its own.
	// Engineers kit up with insulated gloves (and the CE's cloak) as a priority - goals/engineer_gear.dm
	if(world.time >= next_engineer_gear_check_time)
		next_engineer_gear_check_time = world.time + rand(300, 600) //retry every 30-60s if it couldn't finish
		if(try_engineer_gear_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	if(world.time >= next_cable_check_time)
		next_cable_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_cable_repair_round()) //goals/repair_cables.dm
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	if(world.time >= next_medical_check_time)
		next_medical_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_medical_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Out for a social, the bar comes before work now and then. It used to come before the blob, the wait for the shuttle or out of an
	// ash storm, and a patient in crit too.
	if(pursuit == BOT_PURSUIT_SOCIAL && !gone_loud() && !gym_run && prob(40) && run_duties(BOT_DUTY_LEISURE))
		return

	// Engineers/Atmos Techs get dressed for space BEFORE any of the tesla-engine work
	// below - checked first so gearing up always wins over resuming the tesla checklist.
	if(world.time >= next_eva_check_time)
		next_eva_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_eva_gearing_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Own air supply next - checked ahead of fire/contamination response for the same
	// "insure their own safety first" reasoning the fire-fighting priority order already
	// follows (respond_to_fire.dm's header comment): no point sending a bot into another
	// firefight on a tank that's about to run dry. safe_to_refill_tank()/tank_needs_
	// refill() (goals/refill_internals.dm) both gate this so it only actually fires when
	// genuinely low AND somewhere safe to swap tanks.
	if(world.time >= next_refill_check_time)
		next_refill_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_refill_internals_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Own injuries next, same "own well-being first" tier as EVA gearing/internals just
	// above - every job checks this, not just medical (goals/self_heal.dm), since a hurt
	// engineer bandaging itself is exactly as normal as a hurt doctor doing the same.
	// Below EVA gearing/air supply (a punctured suit matters more than a scrape) but above
	// reacting to hazards - a bot that's already hurt stabilizes itself before rushing
	// into another fire.
	if(world.time >= next_self_heal_check_time)
		next_self_heal_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_self_heal_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Immediate, untimed reaction to whatever the bot can actually SEE right now -
	// can_see_active_fire()/can_see_atmos_hazard() (goals/respond_to_fire.dm/goals/
	// respond_to_contamination.dm) check the bot's current view() every single tick,
	// with no next_*_check_time pacing at all, so a bot standing right next to a fire
	// or a visible plasma cloud reacts the same tick it notices - not on the normal
	// 5-15s poll cadence below, the same way a real crew member doesn't wait out a
	// schedule before reacting to flames in front of them. The timed/radio-pushed
	// checks further down stay as-is for hazards the bot ISN'T currently looking at.
	if(is_fire_responder()) //goals/team_repairs.dm: helpers too
		// A helper calls it in first, as anybody not in Engineering does (on the radio, or the room's alarm with no headset), then goes for it.
		if(!is_fire_response_job() && world.time >= next_fire_report_time)
			var/obj/effect/hotspot/fire_called = can_see_active_fire()
			if(fire_called)
				report_fire(get_area(fire_called))
				if(current_goal) //off to pull the alarm
					return
		if(can_see_active_fire() && try_fire_response_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return
	else if(world.time >= next_fire_report_time)
		var/obj/effect/hotspot/fire_seen = can_see_active_fire()
		if(fire_seen)
			report_fire(get_area(fire_seen)) //goals/respond_to_fire.dm
	if(is_atmos_response_job() && world.time >= next_seen_hazard_try && can_see_atmos_hazard())
		if(try_contamination_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return
		// No alarm it could set scrubbing, so not every second while the hazard's in sight. Atmos Techs by a dead alarm or a burning
		// room looked 426 times in one shift, nearly all within three seconds of the last (batch assess2 run1).
		next_seen_hazard_try = world.time + 10 SECONDS

	// Lower priority than seeing the actual hazard directly (above) - a console just
	// points the bot toward something it can't necessarily see yet (goals/check_alert_
	// console.dm). Still untimed/checked every tick, same "reacts to what's observable
	// right now" reasoning.
	if(world.time >= next_console_read_time && is_fire_response_job() && can_see_alerted_console())
		if(try_check_alert_console_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Active fire response (goals/respond_to_fire.dm) - checked ahead of the contamination
	// response right below it: a live fire is the more immediate danger of the two (risk
	// of spreading/breaching the hull) and gets first look each cycle. Still behind EVA
	// gearing, same reasoning as the contamination check. This is the timed/poll-based
	// fallback for hazards the bot can't currently see (a radio push was missed, or
	// something's happening elsewhere on the station) - see the untimed check just above.
	if(world.time >= next_fire_check_time)
		next_fire_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_fire_response_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Active hazard response (goals/respond_to_contamination.dm) - checked ahead of both
	// the tesla engine and the atmos pump room, same "don't finish routine chores before
	// dealing with a live emergency" reasoning as the medical check above. Still behind
	// EVA gearing (a bot without its hardsuit/mask on has no business walking toward a
	// plasma-contaminated room to begin with).
	if(world.time >= next_contamination_check_time)
		next_contamination_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_contamination_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Same idea for engineers and the Tesla engine setup (goals/setup_tesla_engine.dm) -
	// no reason to wait out a chair-sitting or an unrelated wander stroll before getting
	// back to assembling the particle accelerator.
	if(world.time >= next_engineering_check_time)
		next_engineering_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_engineering_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Same idea again for Atmospheric Technicians and the pump room (goals/
	// setup_atmospherics.dm).
	if(world.time >= next_atmos_check_time)
		next_atmos_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_atmos_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Botanists keep the hydroponics bay going (goals/tend_hydroponics.dm).
	if(world.time >= next_botany_check_time)
		next_botany_check_time = world.time + BOT_ROUND_LOOK_GAP
		if(try_botany_round())
			if(owner.buckled)
				owner.buckled.unbuckle_mob(owner, force = TRUE)
			return

	// Somebody's expecting it: a meeting, a favour it put off, something to give back (bot_promises.dm)
	if(mind_promises())
		if(owner.buckled && state == BOT_STATE_GOAL)
			owner.buckled.unbuckle_mob(owner, force = TRUE)
		return

	// The day job of everyone whose work isn't one of the rounds above (bot_duties.dm). Not on a break (bot_hangouts.dm): the rounds above
	// still get it up for what can't wait.
	if(!on_break() && run_duties(BOT_DUTY_WORK))
		if(owner.buckled && state == BOT_STATE_GOAL)
			owner.buckled.unbuckle_mob(owner, force = TRUE)
		return

	// The job's done: what's in its hands goes back on the belt or in the bag (bot_human.dm), sat down or on its way somewhere
	if(tidy_hands())
		return

	if(owner.buckled)
		if(world.time < hangout_until)
			sit_fidget()
			return
		owner.buckled.unbuckle_mob(owner, force = TRUE)

	if(pursuing_kind)
		return
	if(world.time < next_wander_time)
		idle_fidget() //bot_human.dm - look around / get out of doorways instead of standing frozen
		return

	// Auto-retry the captain's-ID goal once its give-up cooldown has passed, instead of
	// requiring an admin to manually re-click the debug verb every single time. Reverting
	// pick_reachable()'s "walk up to a locked door anyway" last-resort fallback
	// (goals/acquire_tool.dm) means this goal now gives up more readily when nothing is
	// currently reachable - this is the other half of that trade-off: ordinary wandering
	// below (find_item_goal()) opportunistically gathers tools crossed along the way in
	// the meantime, same as a real person just keeping an eye out, and then the goal gets
	// another shot once some time has passed instead of the bot just sitting idle
	// forever. goal_giveup_time itself was already being set on every give-up
	// (give_up_goal(), bot_goals.dm) but nothing ever read it before this. The cooldown doubles each time it fails again (grown_rest()): the
	// captain was alive all shift in most of the batch bm5_ev1's rounds and it was tried again every minute or two, all shift.
	if(goal_giveup_time && world.time >= goal_giveup_time)
		goal_giveup_time = 0
		if(assign_goal(new /datum/bot_goal/acquire_captains_id()))
			return

	// Friends and the people it can't stand (bot_social.dm): off with a friend who's going somewhere, or away from somebody.
	if(mind_the_company())
		return
	// Its player's shift ends early (bot_comings.dm)
	if(mind_leaving())
		return

	// Free time: something to do instead of another stroll (bot_duties.dm).
	if(run_duties(BOT_DUTY_LEISURE))
		return

	if(prob(BOT_STROLL_SNACK_PERCENT) && try_vend_snack())
		return
	if(world.time >= next_emote_time && prob(20))
		next_emote_time = world.time + rand(150, 400)
		owner.emote(pick(GLOB.bot_idle_emotes))

	if(world.time >= next_personal_objective_time)
		next_personal_objective_time = world.time + rand(3000, 6000) //5-10min real-time between attempts, success or not
		if(prob(15) && try_personal_objective())
			return

	if(prob(BOT_STROLL_ITEM_PERCENT))
		var/atom/goal = find_item_goal()
		// Nor anything lying by a boss on its feet: a hunter that had run went back for its PDA beside the hierophant (mfboss3 run12, Dana Petrov)
		if(goal && isturf(goal.loc) && boss_near(goal, 9))
			goal = null
		if(goal && goal != stashed_in?.resolve() && !kept_out_of(goal)) //what it's hidden (bot_accusations.dm), or a locker in the room it was just let out of: shut in again for a rummage
			next_wander_time = world.time + BOT_STROLL_SPACING
			bot_log(src, "going for [goal] @ [bot_coord(get_turf(goal))] ([get_area_name(goal)])")
			pursue(goal, istype(goal, /obj/structure/closet) ? "locker" : "item")
			return

	begin_wander_pick()

/// A yawn, a sigh or a look round every half minute or so while sat out a seat's time (hangout_until): the seated stand-stills were the longest
/// in the batch (a Captain 233 s at its desk, a Cargo Technician 273 s), and a seated bot didn't turn, move or make a sound for all of it. The
/// same emotes, and the same next_emote_time, as the strolls' in handle_wander().
/datum/bot_brain/proc/sit_fidget()
	if(world.time < next_emote_time || !prob(BOT_SIT_EMOTE_PERCENT) || owner.incapacitated() || (gym_run && !gym_sits_fidget))
		return
	next_emote_time = world.time + BOT_SIT_EMOTE_GAP
	owner.emote(pick(GLOB.bot_idle_emotes))

/// A pursuit (bot_pursuits.dm) ended: what each kind does next. A stroll that got there stops a while (wander_dwell_time()) and maybe
/// sits; one that couldn't has its area written off for a bit (failed_areas) and the next candidate tried. An item or a locker is taken
/// or opened. A goal's walk goes to advance_goal_step(); an arrest's failing to handle_arrest().
/datum/bot_brain/proc/on_pursuit_finished(kind, atom/target, success)
	switch(kind)
		if("wander")
			// A stroll over to a vending machine (try_vend_snack()): buy on arrival; if the way was barred, never mind.
			var/obj/machinery/vending/vendor = snack_vendor?.resolve()
			snack_vendor = null
			if(vendor)
				if(success)
					buy_snack(vendor)
				next_wander_time = world.time + wander_dwell_time()
			else if(success)
				wander_fail_streak = 0
				stroll_waits_on_person = FALSE
				failed_wander_spot = null
				if(!try_sit_down())
					next_wander_time = world.time + wander_dwell_time()
			else if(person_in_the_way_at == world.time)
				// Somebody stood on the way there (walked into and given up on, or still_in_the_way(), bot_movement.dm), not the spot or its
				// room: no room written off. Two more picks, as they may stand in only one way out, then a moment's wait for them to move
				// (try_next_wander_candidate()). Stood beside it in a hall, every pick went through them, all twelve in the one instant,
				// each a route search and each room written off for minutes: the Theatre, the Service Hallway and six more in 20 ms (Bot
				// Shift blockers9 run2, Grabby).
				person_in_the_way_at = 0 //read: a later pick that finds no way is that pick's own trouble
				stroll_waits_on_person = TRUE
				wander_retry_count = min(wander_retry_count, 2)
				try_next_wander_candidate()
			else
				var/area/AR = get_area(target)
				// Not the room it's standing in: a spot it can't get to there (behind a counter, in a pocket of furniture) is that spot's trouble, and
				// the whole room was written off for 3-6 minutes for it: 15,484 strolls failed in the 12 shifts of bm5_ev1 (39% of them), a doctor's
				// own Medbay Central among them, and a bot off to the next room had nowhere to pick but within six tiles of where it stood.
				var/room_it_is_in = AR && AR == get_area(owner)
				if(AR && !room_it_is_in)
					LAZYSET(failed_areas, AR, world.time + BOT_STROLL_AREA_AVOID)
				failed_wander_spot = get_turf(target)
				bot_log(src, "couldn't reach [target] @ [bot_coord(get_turf(target))] in [AR], [room_it_is_in ? "trying another spot" : "avoiding it for a while"][last_path_fail_reason ? " ([last_path_fail_reason])" : ""]")
				if(findtext(last_path_fail_reason, "no path found"))
					if(stroll_pocket && world.time < stroll_pocket_until && stroll_pocket[get_turf(target)])
						// The route search knows what the measure doesn't: a medic burnt in Port Maintenance had a pocket of 1,123 tiles
						// past a firelock with fire beyond it, and five picks in it with no path in a row (Bot Shift blockers10 run12, Jo
						// Sandoval). The search that found none keeps its region (known_out_of_reach() leaves out the rest); a second miss
						// all the same and it's the station again, with no measuring for a minute.
						if(++stroll_pocket_misses >= 2)
							stroll_pocket = null
							stroll_pocket_checked_at = world.time + 50 SECONDS
					else
						measure_stroll_pocket() //cut off somewhere too big to be shut in: the next picks are in here
				try_next_wander_candidate()
		if("item")
			if(success)
				stroll_pickup(target) //bot_items.dm: nothing it carries set down for it
			else
				bot_log(src, "couldn't reach item [target] @ [bot_coord(get_turf(target))][last_path_fail_reason ? " ([last_path_fail_reason])" : ""]")
				note_stroll_pick_failed(target) //bot_items.dm
				try_next_wander_candidate()
		if("locker")
			if(success)
				try_open_locker(target)
			else
				bot_log(src, "couldn't reach locker [target] @ [bot_coord(get_turf(target))][last_path_fail_reason ? " ([last_path_fail_reason])" : ""]")
				note_stroll_pick_failed(target) //bot_items.dm
				try_next_wander_candidate()
		if("goal")
			on_goal_pursuit_finished(target, success)
		if("arrest")
			if(!success)
				on_arrest_pursuit_failed() //goals/security_patrol.dm - success needs nothing, handle_arrest() takes it from there next tick

/// A stroll has ended on a chair (40% of the time): sits in it for BOT_STROLL_SIT_TIME. TRUE if it did.
/datum/bot_brain/proc/try_sit_down()
	if(!prob(40) || owner.handcuffed) //cuffed it isn't out for a stroll, and sat on a chair the officer coming for it can't lead it off
		return FALSE
	var/obj/structure/chair/C = locate(/obj/structure/chair) in get_turf(owner)
	if(!C || C.has_buckled_mobs())
		return FALSE
	if(!C.buckle_mob(owner))
		return FALSE
	hangout_until = world.time + BOT_STROLL_SIT_TIME
	bot_log(src, "sitting down in [get_area_name(owner)]")
	return TRUE

/// Starts a stroll: up to 12 candidate destinations are tried in turn (3 when the last stroll found no way anywhere).
/datum/bot_brain/proc/begin_wander_pick()
	snack_vendor = null
	next_wander_time = world.time + BOT_STROLL_SPACING //spacing only - how long to linger is decided on arrival (wander_dwell_time())
	wander_retry_count = wander_fail_streak ? 3 : 12
	stroll_waits_on_person = FALSE
	try_next_wander_candidate()

/datum/bot_brain
	/// The room it was last let out of (let_out/attend(), bot_requests.dm) or pried its way out of (/datum/bot_goal/pry_out,
	/// goals/acquire_tool.dm), and until when its strolls keep out of it (kept_out_of())
	var/list/let_out_of
	var/let_out_of_until = 0
	var/let_out_at = 0

/// Whether `A` is in the room it was let out of a moment ago, or at its edge (a locker against its wall): not somewhere to stroll or rummage
/// for three minutes. Back in while the door stood open, it was shut in again (try_next_wander_candidate()).
/datum/bot_brain/proc/kept_out_of(atom/A)
	var/turf/T = get_turf(A)
	if(!T || world.time >= let_out_of_until || !let_out_of)
		return FALSE
	// Still in there half a minute after it was let out, or back in, every stroll would be kept out of the room it's in. An assistant let
	// out of Engineering by the supermatter's door got too close to the crystal, came back in away from its radiation and stood still for
	// three minutes (assess2 run10, Jo Sandoval). Inside it for the first moments is only the walk out.
	if(world.time > let_out_at + 30 SECONDS && let_out_of[get_turf(owner)])
		let_out_of = null
		return FALSE
	if(let_out_of[T])
		return TRUE
	for(var/d in GLOB.cardinals)
		if(let_out_of[get_step(T, d)])
			return TRUE
	return FALSE

/// How far a stroll on Lavaland keeps from a beast on its feet. A miner with no ore in reach strolled to a tile beside a goliath, shot it once,
/// strolled off and back to two tiles from it, and it beat the miner to death (Bot Shift night8 run6, Riley Osei).
#define BOT_STROLL_BEAST_CLEAR 5

/// Picks the next stroll destination and sets off, or when the candidates have run out waits a while before the next try, longer the
/// more times running that has happened (a prisoner in a cell with no way out was 1,073 route searches in one shift).
/datum/bot_brain/proc/try_next_wander_candidate()
	if(owner.handcuffed) //a stroll that ended in cuffs picks no next one (do_step_next_node())
		return
	if(wander_retry_count <= 0)
		// The picks ran out on somebody stood in the way (on_pursuit_finished()): a moment's wait for them to move, not the long one
		if(stroll_waits_on_person)
			stroll_waits_on_person = FALSE
			next_wander_time = world.time + rand(2 SECONDS, 4 SECONDS)
			bot_log(src, "somebody's in the way - waiting a moment")
			return
		// Every candidate failed - try again shortly rather than freezing, and less and less often if it goes on: somewhere
		// with no way out, like a brig cell, a prisoner went through 1,073 route searches in one shift, a tenth of the crew's.
		wander_fail_streak++
		next_wander_time = world.time + min(rand(20, 40) * wander_fail_streak, 1 MINUTES)
		return
	wander_retry_count--
	// Shut in (is_shut_in(), bot_doors.dm): about the tiles it can get to, as somebody waiting on a door does. Picked anywhere, nearly every
	// candidate was out of reach: twelve failed routes a go, a traitor shut in six tiles of Engineering by the firelocks its own plasma
	// fire brought down was at it for half an hour (Bot Shift watch3 run12, Frankie Dunmore; the Bot Watch's shut_in).
	// Let out of one room into another it's shut in too (a storeroom off MetaStation's Brig Control, a lobby): not back into the first
	// while the door it came out of stands open. A prisoner let out of Secure Gear Storage into Brig Control strolled straight back in,
	// the door shut behind it, and it asked again: twelve doors opened for it in 24 minutes and it never left (Bot Shift watch6 run12,
	// Sam Delacroix; the Bot Watch's shut_in).
	// A pick it can't use (its own tile, a vending machine's, the room it was let out of) is another pick in here, not a stroll to anywhere
	// on the station: that was out of reach, a route search for "no path" every time, 1,014 of them after 3,317 strolls in the room
	// (Bot Shift watch6, twelve shifts).
	if(is_shut_in() && LAZYACCESS(shut_in_region, get_turf(owner)) && length(shut_in_region) > 1)
		var/turf/inside = pick(shut_in_region)
		if(inside == get_turf(owner) || inside == failed_wander_spot || !is_wanderable_turf(inside, TRUE) || kept_out_of(inside) || boss_near(inside, 12) || beast_near(inside, BOT_STROLL_BEAST_CLEAR) || storm_shuts_out(inside))
			try_next_wander_candidate()
			return
		bot_log(src, "wandering to [inside] @ [bot_coord(inside)] ([get_area_name(inside)]), shut in here")
		free_stroll_spot = inside //a stroll for its own sake: it may turn back on it (bot_human.dm)
		pursue(inside, "wander")
		return
	// Cut off somewhere too big to count as shut in (is_shut_in()'s few dozen tiles): a pick that found no way there measured the tiles it
	// can get to (measure_stroll_pocket()), and while it's in them its picks are among them. Between the firelocks a traitor's plasma fire
	// brought down, a bot in a pocket of maintenance, a storeroom and a stretch of hallway picked across the station 238 times in four
	// minutes of the log's clock, every pick a route search for "no path", and paced the three tiles its nearby picks reached (Bot Shift
	// blockers9 run2, Jamie Novak).
	var/list/pocket = stroll_pocket_here()
	var/kept_in = storm_keeps_me_in() //goals/mining.dm
	if(pocket)
		var/turf/spot
		for(var/i in 1 to 8) //no route searched for these: a few looks at once, not a pick of the twelve each
			var/turf/T = pick(pocket)
			if(T != get_turf(owner) && T != failed_wander_spot && is_wanderable_turf(T, TRUE) && !kept_out_of(T) && wander_area_ok(get_area(T)) && !known_out_of_reach(T) && !boss_near(T, 12) && !beast_near(T, BOT_STROLL_BEAST_CLEAR) && !storm_shuts_out(T, kept_in))
				spot = T
				break
		if(!spot)
			try_next_wander_candidate()
			return
		bot_log(src, "wandering to [spot] @ [bot_coord(spot)] ([get_area_name(spot)]), cut off here")
		free_stroll_spot = spot
		pursue(spot, "wander")
		return
	// Nor somewhere a search from here that found no way went everywhere it could without reaching (known_out_of_reach()): cut off from
	// more of the station than a pocket holds, a bot behind a plasma fire's firelocks picked across the station 375 times, each a pick of
	// the twelve spent on "no path" (Bot Shift blockers11 run2, Corey Ishikawa). A few looks for one, not a pick each.
	var/turf/T
	for(var/look in 1 to 4)
		T = prob(BOT_STROLL_POI_PERCENT) ? pick_poi_destination() : pick_local_destination()
		if(!T)
			T = pick_local_destination()
		// Nor anywhere near a boss on its feet. A miner idling on Lavaland strolled into the hierophant's arena not long after calling it in
		// on the radio ("Keep clear."), and the hierophant killed it there (Bot Shift night4 run4, Ray Dubois).
		// Nor out under the sky in an ash storm from under a roof. A miner waiting one out in the outpost strolled out of the dock door and
		// was walled into the rock by the shuttle docking behind her, and the storm burned her to death (Bot Shift batch hood_sweep3 run1,
		// Harper Nwosu).
		if(kept_out_of(T) || (T && (known_out_of_reach(T) || boss_near(T, 12) || beast_near(T, BOT_STROLL_BEAST_CLEAR) || storm_shuts_out(T, kept_in) || stroll_further_out(T))))
			T = null
		if(T)
			break
	if(!T)
		try_next_wander_candidate()
		return
	bot_log(src, "wandering to [T] @ [bot_coord(T)] ([get_area_name(T)])")
	free_stroll_spot = T
	pursue(T, "wander")

/// More tiles than this to get to is the station, or enough of it to stroll about as usual (measure_stroll_pocket()).
#define BOT_STROLL_POCKET_TILES 1500
/// How long a measured pocket keeps the strolls in it before the station is tried again.
#define BOT_STROLL_POCKET_KEEP (1 MINUTES)

/datum/bot_brain
	/// The tiles it can get to (turf -> TRUE) when they're too many to be shut in among and too few to be the station: cut off by
	/// firelocks, a breach, doors its ID doesn't open (measure_stroll_pocket()). Its strolls keep to them till stroll_pocket_until.
	var/list/stroll_pocket
	var/stroll_pocket_until = 0
	/// When the pocket was last measured: once in a while, however many picks fail.
	var/stroll_pocket_checked_at = -1000
	/// Picks in the pocket that found no path all the same (on_pursuit_finished()): two and it's let go.
	var/stroll_pocket_misses = 0

/// The pocket its strolls keep to: while it's in it and the look stands, else null.
/datum/bot_brain/proc/stroll_pocket_here()
	if(!stroll_pocket || world.time >= stroll_pocket_until)
		return null
	if(!stroll_pocket[get_turf(owner)])
		stroll_pocket = null //out of it: the station again
		return null
	return stroll_pocket

/// Whether what it knows says there's no way from here to `T`: the tiles it's shut in among (is_shut_in(), a flood of a few dozen tiles at
/// most), its stroll pocket, or a search a few seconds ago that found no way. Searches for no route. `beside`: a tile next to `T` will do,
/// for something picked up or used from beside it.
/datum/bot_brain/proc/cut_off_from(turf/T, beside = FALSE)
	var/turf/here = get_turf(owner)
	if(!T || !here)
		return FALSE
	// A vending machine, a locker or a table is reached from beside it, and no flood of the floor takes its tile in. The tiles round it count
	// for it. Without them every fetch in a gym arena (a room shut in) from a vending machine or a locker was turned down (full gym, 2026-12-10).
	// A locker opened since the flood was taken isn't dense any more, and its tile still isn't in it.
	var/list/spots = list(T)
	if(beside || T.density || is_blocked_turf(T, TRUE))
		for(var/turf/near in orange(1, T))
			spots += near
	var/list/pocket = stroll_pocket_here()
	if(pocket && !bot_tiles_take_in(pocket, spots))
		return TRUE
	if(is_shut_in() && LAZYACCESS(shut_in_region, here) && !bot_tiles_take_in(shut_in_region, spots))
		return TRUE
	for(var/turf/spot as anything in spots)
		if(!known_out_of_reach(spot))
			return FALSE
	return TRUE

/// Whether any of `spots` is one of `tiles` (a list keyed by turf)
/proc/bot_tiles_take_in(list/tiles, list/spots)
	for(var/turf/spot as anything in spots)
		if(tiles[spot])
			return TRUE
	return FALSE

/// Whether a search from where it stands that found no way, a few seconds ago, already went everywhere it could and never reached `T`
/// (region_floods, bot_pathing_permissive.dm): a pocket pick there would be another search for "no path".
/datum/bot_brain/proc/known_out_of_reach(turf/T)
	var/turf/here = get_turf(owner)
	for(var/rules in region_floods)
		var/list/known = region_floods[rules]
		if(world.time <= known[2] && path_region_has(known[1], here) == 1 && path_region_has(known[1], T) == 0)
			return TRUE
	return FALSE

/// A stroll found no way to where it picked: the tiles it can walk to by doors its own ID opens, is_shut_in()'s flood (bot_doors.dm) out to
/// BOT_STROLL_POCKET_TILES and on through hallways. Fewer than that is a pocket cut off from the rest of the station, and the strolls keep
/// to it for BOT_STROLL_POCKET_KEEP (try_next_wander_candidate()). Measured at most every ten seconds.
/datum/bot_brain/proc/measure_stroll_pocket()
	if(world.time < stroll_pocket_checked_at + 10 SECONDS)
		return
	stroll_pocket_checked_at = world.time
	var/turf/start = get_turf(owner)
	if(!start || is_shut_in()) //shut in: its picks are among shut_in_region already
		return
	var/obj/item/card/id/id_card = route_card()
	var/simulated_only = !can_path_through_space()
	var/was = pathing_no_tailgating
	pathing_no_tailgating = TRUE
	measuring_shut_in = TRUE
	var/region = PATH_ENGINE_FALLBACK
	if(path_engine_takes_flood(/turf/proc/bot_reachable_strict))
		region = path_engine_shut_in(owner, start, id_card, simulated_only, BOT_STROLL_POCKET_TILES, FALSE)
	if(region == PATH_ENGINE_FALLBACK)
		region = is_shut_in_dm(start, id_card, simulated_only, FALSE, BOT_STROLL_POCKET_TILES)
	pathing_no_tailgating = was
	measuring_shut_in = FALSE
	var/list/tiles = region
	if(!islist(tiles) || length(tiles) < 2)
		stroll_pocket = null
		return
	stroll_pocket = tiles
	stroll_pocket_until = world.time + BOT_STROLL_POCKET_KEEP
	stroll_pocket_misses = 0
	bot_log(src, "cut off: [length(tiles)] tiles I can get to from here - strolling about them for now")

#undef BOT_STROLL_POCKET_TILES
#undef BOT_STROLL_POCKET_KEEP

/// The timer of the cell this turf is inside, running or not (bot_get_cell_interior(), goals/security_patrol.dm); null if it's in none.
/datum/bot_brain/proc/cell_timer_at(turf/T)
	for(var/obj/machinery/door_timer/D as anything in bot_instances_of(/obj/machinery/door_timer))
		if(D.z != T.z)
			continue
		var/list/interior = bot_get_cell_interior(D)
		if(interior && (T in interior))
			return D
	return null

/// Whether a stroll may end on this turf: open floor with nothing dense on it (T.density is the TURF's own, FALSE under a table or a
/// rack, so a stroll was sent to climb onto one; the exception is a bot already on a table, for whom the next table tile is an ordinary
/// step, bot_items.dm clear_one_blocker()), not on a shuttle, under the AI's turrets, in space, in a beam or a tesla's reach, in a cell
/// (cell_timer_at()), behind plastic flaps or in the kitchen's cold room. The reasons are with each check. `shut_in_here`: a stroll among the
/// tiles it's shut in or cut off among, where the room it stands in is no danger to keep out of.
/datum/bot_brain/proc/is_wanderable_turf(turf/T, shut_in_here = FALSE)
	if(!T || T.density || isspaceturf(T) || !istype(T, /turf/open) || istype(T, /turf/open/pool) || bot_turf_is_deadly(T)) //nobody strolls into the pool (bot_steps_into_pool())
		return FALSE
	// Shuttles (the arrivals shuttle especially, but any of them - cargo, mining, escape,
	// custom, ...) dock and undock on their own schedule, independent of anything a bot
	// is doing. Confirmed as a real, dangerous bug in-game: an idly wandering bot ended
	// up on the arrivals shuttle, opened what looked like an ordinary airlock in its
	// path, and got exposed to space through it - a shuttle's own hull doors aren't
	// necessarily safe to open the instant it's docked (alignment, transit timing, ...)
	// the way a normal station airlock is, and nothing about ordinary wandering has any
	// business being on a shuttle at all in the first place. Goal-driven pursuits
	// (move_to) aren't affected by this - no current goal ever targets anything aboard a
	// shuttle, so this only needed to stop undirected wandering from picking one.
	var/area/A = get_area(T)
	if(istype(A, /area/shuttle))
		return FALSE
	// Nor into a room it's seen open to space, on fire or with a fight in it, or been told is, a while since (foundation/atlas_seen.dm).
	// The room it's shut in is where it is anyway. A clown shut behind the firelocks in a corner of Medbay with a hole in the far end stood
	// still for 20 minutes, every tile it could get to in a room it kept out of (Bot Shift night2 run1, Jazzle).
	if((LAZYLEN(dangers_known) || LAZYLEN(fires_known)) && !(shut_in_here && A == get_area(owner)))
		if(danger_known_in(A))
			return FALSE
	// The AI's turrets stun whoever walks in, then keep them stunned: a captain with the access to stroll into the
	// upload lay there being shot for the rest of the round, 165 times.
	if(istype(A, /area/ai_monitored/turret_protected))
		return FALSE
	// Bare plating out in the open, like the floor round the tesla: nobody takes a stroll in a vacuum.
	if(istype(A, /area/space))
		return FALSE
	// Nor out on to a solar array or any other airless floor, suit or no suit. An engineer in a hardsuit strolled out through the solar
	// airlock, drifted off into space and died out there (Bot Shift n1213a run4, Max Adeyemi). The room it's already in is where it is anyway.
	if(A != get_area(owner))
		var/datum/gas_mixture/stroll_air = T.return_air()
		if(!stroll_air || stroll_air.return_pressure() < HAZARD_LOW_PRESSURE)
			return FALSE
	// Nor on to air it can't breathe, without its own on. Cut off in a hallway with a trace of plasma in it, a bot strolled on to the plasma
	// and went off for air again, 127 times in two minutes (Bot Shift gait1209 run1, Corey Ishikawa).
	if(!owner.internal && !is_mining_level(T.z) && !turf_air_is_breathable(T) && !is_space_protected_without_boots())
		return FALSE
	// Or to a spot an emitter's firing across, or a running tesla could zap (bot_hazards.dm)
	if(bot_turf_in_beam(T) || bot_turf_in_zap(T))
		return FALSE
	// Or into the crystal's radiation without a radiation suit on. A scientist shut in Engineering strolled about it, up to four tiles from
	// the crystal at 1500 power, and died of the dose (Bot Shift night10b run2, Morgan Vance).
	if(bot_in_crystal_rads(T) && !bot_rad_suited(owner))
		return FALSE
	// Nor where a field generator that's on will shut it in. A Chief Engineer strolled to the generator it had just switched on, stopped beside
	// it on its line, and the field came up round it there (Bot Shift night6 run9, Bailey Rourke).
	if(bot_turf_in_field_ring(T))
		return FALSE
	// Nor, on Lavaland, beside a beast on its feet: a stroll into the pocket by a tendril's two goliaths was the end of a miner (Bot Shift
	// mfboss3 run2, Sam Delacroix). Two tiles, as a walk keeps off one (mind_fauna(), goals/mining.dm).
	if(gym_run || is_mining_level(T.z))
		for(var/mob/living/simple_animal/hostile/beast in range(2, T))
			if(beast.stat == CONSCIOUS && (istype(beast, /mob/living/simple_animal/hostile/asteroid) || ismegafauna(beast)))
				return FALSE
	// Or into a cell (goals/security_patrol.dm), unless it's the cell it's in itself, so a prisoner still paces its own. An officer's ID
	// opens the cell door with the timer running: one strolled into Cell 3 for a look round partway through a ten-minute sentence,
	// swapped places with the janitor in there, and the janitor walked off without its things. And not into an empty one either: a
	// Warden sat down in the Holding Cell for 37 s, a stroll's whole stop (batch bm5_ev1 run12, "cell" in oddities.py), and nobody
	// strolls into a cell with nobody in it to look at.
	// Shut in one with no sentence running, its own is the only floor it has: every tile was turned down, and a prisoner whose officer had
	// been killed stood on one for eight minutes (Bot Shift night_base run7, Reese Tanaka; run5, Quinn Larsen, nearly five).
	var/turf/standing_on = get_turf(owner)
	var/obj/machinery/door_timer/cell = cell_timer_at(T)
	var/own_cell = shut_in_here && standing_on && (cell ? cell == cell_timer_at(standing_on) : (bot_in_holding_cell(T) && bot_in_holding_cell(standing_on)))
	if(cell && !own_cell && cell != my_cell_timer()) //goals/prisoner.dm: the cell it's serving in, not one it walked into for work
		return FALSE
	// Nor into an empty cell, the holding cell, or the armory behind its shutters (goals/security_patrol.dm bot_security_no_stroll())
	if(!own_cell && bot_security_no_stroll(T))
		return FALSE
	for(var/obj/structure/S in T)
		// Nor behind plastic flaps: not dense, but nobody gets through them standing up (plasticflaps CanPass()). The kitchen cold room's
		// one tile of warm air is the delivery chute behind its flaps, so with the freezer floor off the list below, every stroll picked in
		// that room went there instead: a walk through the freezer to the maintenance plating outside, the way a bartender walked in,
		// couldn't breathe and kept out of the cold room for three minutes.
		if(istype(S, /obj/structure/plasticflaps))
			return FALSE
		if(!S.density)
			continue
		if(istype(S, /obj/structure/table) && (locate(/obj/structure/table) in get_turf(owner)))
			continue
		return FALSE
	// Or into the freezer. The kitchen's cold room is somewhere to go for the meat and come straight out of (bot_cold.dm), and only on
	// an errand: a cook who strolled in couldn't breathe, got out, and kept out of the room for three minutes after (bad_air_areas),
	// so the next fetch for meat found no way to the cold room floor. 36 strolls in six MetaStation shifts ended that way.
	if(turf_air_just_cold(T))
		return FALSE
	return TRUE

/// Area-name keywords per job, matched against GLOB.teleportlocs' keys (the real area names) rather than tagging every /area subtype. A
/// crewman spends most of its time near its own workplace, not with equal odds of ending up anywhere: pick_department_biased_area() uses
/// this to keep strolls on home turf most of the time and leave room to wander off now and then, as a person on a break does.
GLOBAL_LIST_INIT(bot_department_keywords, list(
	"Chief Engineer" = list("Engineering", "Atmospherics", "Solar", "Supermatter", "Gravity Generator"),
	"Station Engineer" = list("Engineering", "Atmospherics", "Solar", "Supermatter", "Gravity Generator"),
	"Atmospheric Technician" = list("Atmospherics", "Engineering", "Solar"),
	"Chief Medical Officer" = list("Medbay", "Medical", "Surgery", "Virology", "Chemistry", "Morgue", "Genetics", "Cloning", "Cryogenics"),
	"Medical Doctor" = list("Medbay", "Medical", "Surgery", "Virology", "Chemistry", "Morgue", "Genetics", "Cloning", "Cryogenics"),
	"Chemist" = list("Chemistry", "Apothecary"), //not "Medbay" - too broad a substring, matched unrelated areas like "Security Post - Medbay" instead of the actual lab
	"Geneticist" = list("Genetics", "Cloning", "Medbay"),
	"Virologist" = list("Virology", "Medbay"),
	"Research Director" = list("Science", "Research", "Robotics", "Toxins", "Xenobiology"),
	"Scientist" = list("Science", "Research", "Toxins", "Xenobiology"),
	"Roboticist" = list("Robotics", "Mech Bay", "Science"),
	"Head of Security" = list("Security", "Brig", "Detective", "Armory", "Courtroom", "Warden"),
	"Warden" = list("Security", "Brig", "Armory"),
	"Detective" = list("Detective", "Security", "Brig"),
	"Security Officer" = list("Security", "Brig", "Hallway"), //"Hallway" = patrolling the public halls, where most crime actually gets witnessed
	"Quartermaster" = list("Cargo", "Quartermaster", "Warehouse", "Mining"),
	"Cargo Technician" = list("Cargo", "Quartermaster", "Warehouse"),
	"Shaft Miner" = list("Mining"),
	"Bartender" = list("Bar", "Kitchen", "Cafeteria"),
	"Cook" = list("Kitchen", "Cafeteria"),
	"Botanist" = list("Hydroponics", "Garden"),
	"Head of Personnel" = list("Head of Personnel", "Bridge", "Dormitories"),
	"Captain" = list("Bridge", "Captain"),
	"Clown" = list("Clown", "Theatre", "Hallway", "Bar"),
	"Mime" = list("Mime", "Theatre", "Hallway", "Bar"),
	"Chaplain" = list("Chapel"),
	"Curator" = list("Library"),
	"Lawyer" = list("Law Office", "Courtroom", "Brig"),
	"Janitor" = list("Custodial", "Hallway"),
))

/// Public hallway/common-area keywords: where a job in bot_maintenance_averse_jobs may wander once it steps outside its own department.
GLOBAL_LIST_INIT(bot_common_area_keywords, list(
	"Hallway", "Dormitories", "Cafeteria", "Lounge", "Atrium", "Locker Room",
))

/// Jobs that have no business in maintenance tunnels: a doctor wandering off from Medbay ends up in the cafeteria or a public hallway.
/// Every maintenance area's name contains "Maintenance" (Space_Station_13_areas.dm), so excluding that substring is enough. (wander_area_ok()
/// is the general rule for the ID's access; this is the list of whom it's also kept to common areas.)
GLOBAL_LIST_INIT(bot_maintenance_averse_jobs, list("Medical Doctor", "Chief Medical Officer"))

/// An area for a stroll: one of the job's own (GLOB.bot_department_keywords) 75% of the time. The rest of the time, or for a job with no
/// keywords (Assistant, Clown), maintenance-averse jobs get a public hallway or common area, and everyone else any area at all.
/// wander_area_ok() is asked of this by pick_poi_destination().
/datum/bot_brain/proc/pick_department_biased_area()
	var/role = work_role()
	var/list/keywords = GLOB.bot_department_keywords[role]
	if(keywords && length(keywords) && prob(75))
		var/list/matches = bot_areas_matching(keywords)
		if(matches.len)
			return pick(matches)

	if(role in GLOB.bot_maintenance_averse_jobs)
		var/list/common = bot_areas_matching(GLOB.bot_common_area_keywords, "Maintenance")
		if(common.len)
			return pick(common)

	return GLOB.teleportlocs[pick(GLOB.teleportlocs)]

/// keyword list -> list(unwanted word, size of teleportlocs, matching areas)
GLOBAL_LIST_EMPTY(bot_keyword_areas)

/// The teleportlocs areas whose names hold one of the keywords and not the unwanted word. Worked out once for each list,
/// since teleportlocs is built at boot; matching every name on every wander cost about 0.3 ms.
/proc/bot_areas_matching(list/keywords, unwanted)
	var/list/entry = GLOB.bot_keyword_areas[keywords]
	if(entry && entry[1] == unwanted && entry[2] == length(GLOB.teleportlocs))
		return entry[3]
	var/list/matches = list()
	for(var/area_name in GLOB.teleportlocs)
		if(unwanted && findtext(area_name, unwanted))
			continue
		for(var/keyword in keywords)
			if(findtext(area_name, keyword))
				matches += GLOB.teleportlocs[area_name]
				break
	GLOB.bot_keyword_areas[keywords] = list(unwanted, length(GLOB.teleportlocs), matches)
	return matches

/// How many times a stroll's area is picked again when the one that came up isn't somewhere it has any business (wander_area_ok()).
#define BOT_WANDER_AREA_TRIES 4

/// Whether a stroll may be set for somewhere in this area, going by who the room belongs to rather than whether the doors would open for
/// it (they usually do: the route search is only asked once the spot is picked). Not maintenance without a maintenance ID, and not the
/// staff-only rooms of a department it doesn't work in (bot_staff_of(), bot_witness.dm): a stroll through Engineering by a bartender
/// was a trespass call, and the batch bm5_ev1 had 316 of its 472 "can somebody let me out" calls (bot_requests.dm) from bots whose last
/// stroll had taken them somewhere they couldn't get back out of (a bartender 306 s in Port Engineering, a doctor 294 s in
/// Xenobiology). Where it is already always passes: somebody who has strayed can walk about, and gets out the same way. A department
/// standing open is somewhere the crew look round for their own reasons, the visit_open_department duty (bot_departments.dm).
/datum/bot_brain/proc/wander_area_ok(area/A)
	if(!A || A == get_area(owner))
		return TRUE
	if(istype(A, /area/maintenance))
		var/obj/item/card/id/card = route_card()
		if(!(ACCESS_MAINT_TUNNELS in card?.access))
			return FALSE
	var/list/staff = bot_staff_of(A)
	return !staff || (work_role() in staff)

/// How far off an area is, for a stroll to choose between it and others: tiles to the nearest of its first, middle and last turf (an area is
/// a list of turfs read once, bot_area_turfs()). 1000 for one with none, or on another level.
/datum/bot_brain/proc/area_hop(area/A)
	var/list/turfs = bot_area_turfs(A)
	if(!length(turfs))
		return 1000
	var/turf/here = get_turf(owner)
	var/turf/first = turfs[1]
	if(!here || first.z != here.z)
		return 1000
	return min(get_dist(here, first), get_dist(here, turfs[round((length(turfs) + 1) / 2)]), get_dist(here, turfs[length(turfs)]))

/// A turf for a stroll in an area the job goes to (pick_department_biased_area(), wander_area_ok()): half the time a seat, if the area has a
/// free one, otherwise any wanderable turf. Null when the area is on its written-off list (failed_areas) or has nothing to walk to.
/// Three areas come up, and BOT_STROLL_NEAR_PERCENT of the time it's the nearest of them that's gone to, otherwise the first: the strolls
/// were 49 tiles on the median once they were out of the room (bm5_ev1, 18,672 of them: 44% over 50 tiles), the longest unbroken walks the Turing
/// judge finds in a bot against a player. Rooms across the station are still gone to, less often.
/datum/bot_brain/proc/pick_poi_destination()
	if(!length(GLOB.teleportlocs))
		return null
	var/list/options = list()
	var/list/been_lately = list()
	var/turf/here = get_turf(owner) //its level in a locker or a seat too
	for(var/tries in 1 to BOT_WANDER_AREA_TRIES + BOT_STROLL_CANDIDATES) // a stroll somewhere it has no business is put back for another pick, not turned into a short one
		var/area/candidate = pick_department_biased_area()
		// A room on its own level (an area's z is its first turf's): the rooms are the station's, and off it (Lavaland, a ruin, an arena) each
		// pick was a route search that failed and wrote that room off for minutes (failed_areas) for when it was back. Of 1,566 strolls
		// picked at Lavaland in Bot Shift fixes_after_1202, 569 were for a station room. With none, it strolls where it is (pick_local_destination()).
		if(candidate && candidate.z != here?.z)
			continue
		if(candidate && wander_area_ok(candidate) && !(candidate in options) && !(candidate in been_lately))
			// Not the room it strolled to a minute or two ago while there's another: with the nearer rooms favoured, a bartender went bar,
			// kitchen, bar, kitchen, seven times in seven minutes (Bot Shift batch bm5_after_2 run7, Harper Nwosu; "placeloop" in oddities.py)
			if(LAZYACCESS(recent_strolls, candidate) > world.time)
				been_lately += candidate
				continue
			options += candidate
			if(length(options) >= BOT_STROLL_CANDIDATES)
				break
	if(!length(options))
		options = been_lately //nowhere else it may go: the same room again, then
	if(!length(options))
		return null
	var/area/AR = options[1]
	if(length(options) > 1 && prob(BOT_STROLL_NEAR_PERCENT))
		var/nearest = area_hop(AR)
		for(var/area/other as anything in options)
			var/hop = area_hop(other)
			if(hop < nearest)
				nearest = hop
				AR = other
	var/cooldown = LAZYACCESS(failed_areas, AR)
	if(cooldown && world.time < cooldown)
		return null //recently unreachable - pick_local_destination() covers this wander cycle instead
	// Half the time a seat, if one is fine to wander to; otherwise any turf that is. Trying turfs in random order until one
	// passes picks from the same turfs with the same odds as checking them all first, which cost 0.5 ms a pick on top of the
	// area scan (666 picks in 15 minutes of 20 bots).
	var/list/turfs = bot_area_turfs(AR)
	if(prob(50))
		var/list/chair_turfs = list()
		for(var/turf/T as anything in turfs)
			if(locate(/obj/structure/chair) in T)
				chair_turfs += T
		. = random_wanderable_turf(chair_turfs, AR)
	if(!.)
		. = random_wanderable_turf(turfs.Copy(), AR)
	if(.)
		note_stroll_to(AR)

/// The rooms strolled to lately -> until when a stroll passes them over (pick_poi_destination()). A handful at most: old ones are dropped.
/datum/bot_brain/var/list/recent_strolls

/// Remembers a room a stroll set off for, and forgets the ones it's free to go back to.
/datum/bot_brain/proc/note_stroll_to(area/AR)
	for(var/area/old as anything in recent_strolls)
		if(recent_strolls[old] <= world.time)
			recent_strolls -= old
	LAZYSET(recent_strolls, AR, world.time + BOT_STROLL_AGAIN)

/// A random turf from the list that's in the area and fine to wander to, or null if none is. Takes apart the list it's given.
/datum/bot_brain/proc/random_wanderable_turf(list/turfs, area/inside)
	var/left = length(turfs)
	while(left)
		var/i = rand(1, left)
		var/turf/T = turfs[i]
		if(T.loc != inside)
			inside.bot_turfs = null //given to another area since its turfs were read: read them again next time
		else if(is_wanderable_turf(T))
			return T
		turfs[i] = turfs[left]
		left--
	return null

/area/var/tmp/list/bot_turfs
/area/var/tmp/bot_turfs_until = 0

/// Every turf in an area, read again every 30 minutes, or sooner if random_wanderable_turf() finds one gone. Reading an area's
/// contents scans every turf in the world, 0.34 ms for a station room against 0.01 for a list of its turfs, and a room is
/// picked to wander to about twice in 5 minutes. A room made bigger with blueprints gets its new floor in wander picks when
/// the list is next read. Shuttle areas are read every time, as their turfs move.
/proc/bot_area_turfs(area/A)
	if(istype(A, /area/shuttle))
		. = list()
		for(var/turf/T in A)
			. += T
		return
	if(!A.bot_turfs || world.time > A.bot_turfs_until)
		A.bot_turfs = list()
		for(var/turf/T in A)
			A.bot_turfs += T
		A.bot_turfs_until = world.time + 30 MINUTES
	return A.bot_turfs

/// A turf for a short stroll: within six tiles, wanderable and in somewhere it has business (wander_area_ok()), at random. Null if none.
/datum/bot_brain/proc/pick_local_destination()
	// Only the turfs are shuffled: it was everything within six tiles, a thousand-odd things a swap at a time, for the 168 turfs among them.
	// The same turfs, in an order as random as before.
	var/list/turfs = list()
	for(var/turf/T in orange(6, get_turf(owner)))
		turfs += T
	for(var/turf/candidate as anything in shuffle(turfs))
		if(!is_wanderable_turf(candidate) || !wander_area_ok(get_area(candidate)))
			continue
		return candidate
	return null

/// Between strolls, with a vending machine a couple of steps away: go and buy something from it. This
/// used to make the product appear on the machine's tile and take it from wherever the bot stood, for
/// free - telemetry recorded every one as an item picked up from two tiles away. Returns TRUE if the
/// bot is now on its way to (or at) the machine.
/datum/bot_brain/proc/try_vend_snack()
	if(world.time < next_snack_time)
		return FALSE
	// A snack or a drink: what people buy on a stroll. It was any machine at all, a random thing off it: a wardrobe's duffel bag or
	// satchel the bot couldn't wear (it had a bag on), a YouTool's wrench, a multitool off the Engi-Vend, carried in a hand till the
	// next job wanted it (a late-joining officer bought a duffel bag off the SecDrobe and held it, pool w1c+w1d run 11; things picked up
	// between jobs and held then, held_report.py: wrench 0.5% -> 1.3% of the time, security duffel bag 0.1% -> 0.7%). Full hands are
	// the Turing judge's strongest tell.
	var/obj/machinery/vending/V
	for(var/obj/machinery/vending/each in oview(2, owner))
		if(is_type_in_typecache(each, GLOB.bot_snack_vendors))
			V = each
			break
	if(!V || V.panel_open || (V.stat & (BROKEN|NOPOWER)))
		return FALSE
	next_snack_time = world.time + BOT_SNACK_GAP //one trip to the machine every so often, whether or not it sells anything
	if(owner.Adjacent(V))
		INVOKE_ASYNC(src, PROC_REF(buy_snack), V) //it pauses like a person does; handle_wander() can't wait on it
		return TRUE
	var/turf/open/spot
	for(var/turf/open/T in get_adjacent_open_turfs(V))
		if(!is_blocked_turf(T, TRUE) && (!spot || get_dist(owner, T) < get_dist(owner, spot)))
			spot = T
	if(!spot)
		return FALSE
	// Walked as a stroll, so the same rules apply as to any other: nothing gets hacked or broken to reach a snack
	snack_vendor = WEAKREF(V)
	next_wander_time = world.time + BOT_STROLL_SPACING
	pursue(spot, "wander")
	return TRUE

/// At the machine: press the vend button and pay like anyone else (vend_from(), goals/tend_hydroponics.dm),
/// then take the thing out of the tray.
/datum/bot_brain/proc/buy_snack(obj/machinery/vending/V)
	if(QDELETED(V) || !owner.Adjacent(V))
		return FALSE
	var/list/available = list()
	for(var/datum/data/vending_product/R in V.product_records)
		if(R.amount > 0 && R.product_path)
			available += R
	if(!length(available))
		return FALSE
	var/datum/data/vending_product/chosen = pick(available)
	var/obj/item/bought = vend_from(V, chosen.product_path)
	if(!bought || !try_pickup_target(bought))
		return FALSE
	bot_log(src, "bought [bought] from [V]")
	return TRUE

/// A shot that was for something else: a miner's accelerator at a watcher with this bot beside it, or crew shooting at whoever they're
/// fighting. Two miners on Lavaland fought it out to the death over one of those, the watcher looking on.
/datum/bot_brain/proc/stray_shot_from(mob/living/user, what_done, atom/object)
	if(!findtext(what_done, "shot") || !ishuman(user))
		return FALSE
	var/mob/living/carbon/human/H = user
	var/mob/living/aim = H.bot_brain?.attacker
	// An officer making an arrest aims at whoever it's arresting, which isn't its attacker: officers hit by a colleague's taser shot
	// at the suspect between them took it as an attack and fought each other with batons in the middle of the Brig (5 to 14 times in
	// every batch of six shifts).
	if(H.bot_brain?.state == BOT_STATE_ARREST && H.bot_brain.arrest_suspect)
		aim = H.bot_brain.arrest_suspect
	if(aim && aim != owner)
		return TRUE
	if(istype(object, /obj/item/projectile/kinetic) || istype(object, /obj/item/gun/energy/kinetic_accelerator))
		for(var/mob/living/simple_animal/hostile/asteroid/beast in view(7, owner))
			if(beast.stat == CONSCIOUS)
				return TRUE
	return FALSE

/// Someone hurt this bot. what_done is log_combat()'s verb ("punched", "attacked", "shot"...), fed from
/// bot_notice_combat() (goals/security_patrol.dm) - every kind of attack, fists and bites and bullets included.
/datum/bot_brain/proc/on_attacked(mob/living/user, what_done, atom/object)
	if(!user || user == owner || QDELETED(owner) || owner.stat == DEAD)
		return
	if(on_my_side(user) || stray_shot_from(user, what_done, object))
		if(world.time >= next_reaction_time)
			next_reaction_time = world.time + 100
			bot_say(owner, pick("Watch it!", "Careful!", "Watch where you're swinging that!", "Hey, I'm on your side!"), TRUE)
		return //a stray blow in a scrum: nobody turns on their own over that
	note_shot(user, object) //foundation/gunfight.dm: a shot shows where it came from
	// Hands off whoever it was dragging along: a fight isn't fought with a body in tow, and the line of fire runs through it. A prisoner
	// in cuffs stays held. An officer pulling the Head of Security's body out of the Brig was shot down by disablers mid-drag, the body
	// between it and the shooter (round-17.21.40).
	var/mob/living/carbon/towed = owner.pulling
	if(istype(towed) && !towed.handcuffed && bot_is_violent_verb(what_done))
		owner.stop_pulling()
	break_pact_with(user) //goals/robust.dm
	if(findtext(what_done, "handcuffed"))
		cuffed_lawfully = bot_is_officer(user)
		// Cuffed in the middle of a smash or a raid, the trouble's over. The spree's next try found the toolbox gone and counted as given up,
		// windows broken or not (Bot Shift night4: 34 of 60 smash give-ups had smashed something first).
		if(istype(current_goal, /datum/bot_goal/tide))
			drop_goals("caught at it")
	// A law-abiding crewmember doesn't fight the officer arresting them - they protest. A traitor or a rioter isn't one,
	// and somebody in a security uniform beating it half to death isn't arresting anybody.
	if(!is_security_job() && bot_is_officer(user) && !resists_arrest() && !officer_out_of_line(user, what_done))
		if(world.time >= next_reaction_time)
			next_reaction_time = world.time + 100
			bot_say(owner, pick("What did I do?!", "Hey, I didn't do anything!", "Okay, okay! I'm not resisting!", "This is a mistake!"))
		return
	// Security bots arrest their attacker (stun + cuff + brig) rather than trading
	// punches - the witness hook files the actual "Assaulting an Officer" charge a tick
	// later and begin_arrest() upgrades to it. Animals, and other security (not a crime
	// this module judges), still get ordinary combat below.
	if(is_security_job())
		shout_for_colleagues(user, what_done) //foundation/officer_down.dm
	if(is_security_job() && ishuman(user) && !(user.mind?.assigned_role in GLOB.security_positions))
		if(bot_note_fought_uncuffing(user)) //goals/released_prisoner.dm: the cuffs stay on next time
			bot_log(src, "[user] went for me the moment the cuffs came off")
		if(begin_arrest(user))
			return
	// A fight the goal is fighting itself, reading the thing's moves (goals/megafauna.dm): the blow is part of it, not a new fight
	if(state == BOT_STATE_GOAL && current_goal?.fights_it_itself(src, user))
		return
	// Turned on a beast mid-hunt: the boss's blows are still the hunt's, back to it once the beast's dealt with, not a run that drops the hunt
	if(state == BOT_STATE_COMBAT && istype(current_goal, /datum/bot_goal/megafauna_hunt) && current_goal.fights_it_itself(src, user))
		return
	// The hunt waiting on a walk of its own, out to where the boss was last seen: the fight's come to it, back to the hunt. A hunter on such a
	// walk mid-fight was frozen by a watcher and shot by the colossus, dropped the hunt to run, and was shot down running (Bot Shift batch
	// real_b97_colossus run2, Terry Mwangi).
	if(istype(suspended_goal, /datum/bot_goal/megafauna_hunt) && suspended_goal.fights_it_itself(src, user))
		end_goal()
		return
	if(flee_megafauna(user))
		return
	combat_last_seen = world.time
	combat_last_seen_turf = get_turf(user)
	last_hit_by_attacker = world.time
	if(state == BOT_STATE_COMBAT && attacker == user)
		return // already fighting them - every further hit used to re-shout and restart the chase
	bot_log(src, "attacked by [user] ([what_done || "hit"]), engaging")
	if(ishuman(user))
		harden("attacked by [user]") //bot_personality.dm
	if(state != BOT_STATE_COMBAT)
		state_before_combat = state
	attacker = user
	combat_path_turf = null
	state = BOT_STATE_COMBAT
	stop_pursuit()
	if(owner.buckled)
		owner.buckled.unbuckle_mob(owner, force = TRUE)
	hangout_until = 0
	// A moment to take the blow in, and the call typed out: it was on the radio, and shouting, the tick the blow landed (bot_witness.dm react_to_sight())
	if(ishuman(user))
		react_to_sight(CALLBACK(src, TYPE_PROC_REF(/datum/bot_brain, bot_call_security), user, what_done, object), round(bot_typing_time(";Security! [user.name] is attacking me in [get_area_name(owner, TRUE)]!") * 0.6)) //goals/security_patrol.dm - a victim radios it in, it doesn't just fight back
	// "I'll call security!" and "What's your problem?!" are for people: a miner said both to a goliath. A beast gets a yelp now and then.
	if(ishuman(user) || user.mind)
		if(prob(60))
			react_to_sight(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_say), owner, pick(GLOB.bot_combat_lines)))
	else if(prob(30))
		react_to_sight(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_say), owner, pick("Ow!", "Agh!", "Shit!", "Get off!", "Damn it!")))

/// Whether they're on its side, by the sides the game keeps: a team of antagonists (the operatives, the cult, the revolution, blood
/// brothers). Five operatives were killing each other: one saw another sword a crewman and stepped in for the crewman, the way the
/// crew do (bot_witness.dm), and the rest joined in.
/datum/bot_brain/proc/on_my_side(mob/living/other)
	if(!ishuman(other) || !owner.mind || !other.mind)
		return FALSE
	for(var/datum/antagonist/A as anything in owner.mind.antag_datums)
		var/datum/team/T = A.get_team()
		if(T && (other.mind in T.members))
			return TRUE
	return FALSE

/// Whether the officer hitting this bot has stopped being an officer about it. Bot officers only ever stun, and stun gear is an
/// arrest whatever else is going on: this is for a player in a uniform with a weapon, once it's gone past a scuffle.
/datum/bot_brain/proc/officer_out_of_line(mob/living/officer, what_done)
	if(bot_means_well(officer) || GLOB.bot_reflexes_off)
		return FALSE
	if(findtext(what_done, "stunned") || findtext(what_done, "flashed") || findtext(what_done, "handcuffed"))
		return FALSE
	return owner.getBruteLoss() + owner.getFireLoss() >= 30

/mob/living/carbon/human/Hear(message, atom/movable/speaker, message_language, raw_message, radio_freq, list/spans, message_mode)
	. = ..()
	if(bot_brain && speaker && bot_brain.takes_in_line()) //bot_chatter.dm: a few lines a second, as a person in a flood of chatter
		raw_message = html_decode(raw_message) //it comes encoded: "where's" arrives as "where&#39;s", and nothing with an apostrophe in it ever matched
		bot_brain.on_heard_security_call(speaker, raw_message, radio_freq) //goals/security_patrol.dm
		bot_brain.on_heard_ruling(speaker, raw_message) //bot_law.dm
		bot_brain.on_heard_speech(speaker, raw_message, radio_freq) //bot_chatter.dm

/mob/living/carbon/human/Destroy()
	if(bot_brain)
		GLOB.bot_crew_members -= src
		QDEL_NULL(bot_brain)
	return ..()

/// What a bot buys from on a stroll (try_vend_snack()): food, drink, a smoke.
GLOBAL_LIST_INIT(bot_snack_vendors, typecacheof(list(
	/obj/machinery/vending/snack,
	/obj/machinery/vending/cola,
	/obj/machinery/vending/coffee,
	/obj/machinery/vending/cigarette,
	/obj/machinery/vending/sovietsoda,
	/obj/machinery/vending/sustenance,
)))

#undef BOT_WANDER_AREA_TRIES
#undef BOT_CHASE_LOOK_GAP
#undef BOT_COMBAT_NO_WAY_PATIENCE
#undef BOT_NO_WAY_FOE_REST
#undef BOT_ROUND_LOOK_GAP
#undef BOT_STROLL_SPACING
#undef BOT_STROLL_AREA_AVOID
#undef BOT_STROLL_SIT_TIME
#undef BOT_STROLL_POI_PERCENT
#undef BOT_STROLL_CANDIDATES
#undef BOT_STROLL_AGAIN
#undef BOT_STROLL_NEAR_PERCENT
#undef BOT_STROLL_ITEM_PERCENT
#undef BOT_STROLL_SNACK_PERCENT
#undef BOT_SNACK_GAP
#undef BOT_SIT_EMOTE_PERCENT
#undef BOT_SIT_EMOTE_GAP
