// Security-role behavior: a bot doing the Security Officer (or Warden/HoS) job patrols,
// notices crime happening in front of it, and runs the standard arrest procedure from
// the tgstation Guide to Security - rather than only ever fist-fighting whoever
// personally attacks it, the way every other job's bot does (handle_combat(),
// bot_brain.dm).
//
// The procedure, as the guide lays it out and as this file follows it:
//  - Low-threat criminals (petty/non-violent): get their attention, tell them they're
//    under arrest and state their crimes, cuff them - and only stun them if they turn
//    non-compliant (run, or break away mid-cuff).
//  - High-threat criminals (violent): stun first, cuff, THEN state their crimes.
//  - Bring them to the brig: confiscate anything they could use to break out into the
//    cell locker, uncuff them ("leaving them to buckle cuffed is considered poor form"),
//    and set a timer that fits the crime (a minute or two for something minor).
//  - Keep weapons holstered when not actively using them ("Don't run around with your
//    disabler or baton out!").
//  - Call it in on the security channel; request backup; a murder gets flagged for the
//    Warden/HoS, since only they can authorize a permanent sentence.
//
// Where crime comes from:
//  - Witnessed violence - every punch/hit/shot in the game already funnels through
//    log_combat() (atoms.dm), which calls bot_security_witness_combat() below. A bot
//    only reacts to what's inside its own view(), same as a real officer standing there.
//  - The security records themselves - anyone set to *Arrest* (by a human officer's
//    HUD, a records console, or another bot) gets picked up on sight, the same check
//    Beepsky's assess_threat() (human.dm) uses.
//  - Calls for help - hearing "help"/"security" in person or over the radio sends the
//    bot to go look (see on_heard_security_call()).
//
// Crimes a bot witnesses are written into the real security records (status *Arrest*
// plus a minor/major crime entry), so they show on every sec HUD exactly as if a player
// officer had filed them - and a wanted entry is also kept in GLOB.bot_security_wanted
// for people with no record at all (no manifest entry, face hidden and no ID, ...).
//
// The file in order, and what starts each part:
//  - Records: the wanted list and the security records (file_crime(), bot_is_wanted(), bot_is_fair_game()).
//  - Witnessing: bot_security_witness_combat(), called from every log_combat() in the game (atoms.dm), judges the blow a tick later
//    (bot_security_judge_combat()): lawful force, self-defence and fair game aren't crimes, the rest is charged (bot_classify_crime()).
//  - Arrest: begin_arrest() (from the witness hook, a call, a spotted wanted person or the HUD) puts the bot in BOT_STATE_ARREST,
//    which process() (bot_brain.dm) runs as handle_arrest() each tick: close in, hail, stun if they run, cuff (attempt_cuff()).
//  - Rounds: try_security_round() is the patrol's look for somebody to arrest or something to restock (cuffs, a HUD).
//  - Calls: on_heard_security_call() (Hear()) sends the nearest few officers to a cry for help (the respond_to_call goal).
//  - Brig: start_brig_escort() on a cuffed prisoner starts the brig_prisoner goal: walk them to a free cell, search and strip them into
//    the cell's locker, dress them in orange, uncuff them, go out and start the timer (door_timer's own ui_act()). Sentences come from
//    bot_law.dm; a full brig, no ID, a prisoner who needs a doctor and the Prison Wing are goals/security_custody.dm,
//    security_medevac.dm and bot_law.dm. What the prisoner does after is goals/prisoner.dm, and the order kept in the cells
//    goals/brig_order.dm.
//  - Victims calling it in: bot_call_security(), from on_attacked() (bot_brain.dm).
// Where bots may and may not stand about in the brig (the strolls, bot_security_no_stroll()) is decided here too.

// Sentences go by Space Law (bot_law.dm), fed straight into door_timer/set_timer(), and
// brigdoors.dm caps those at 15 minutes. A capital charge is held for that long while
// whoever's in charge decides what's to be done.

#define BOT_SEC_VIEW_RANGE 7
/// How many officers answer a call for help, and one that says somebody's attacking, shooting or killing
#define BOT_CALL_RESPONDERS 2
#define BOT_CALL_RESPONDERS_DANGER 3
// How long a suspect can stay out of sight before the chase is called off.
#define BOT_ARREST_LOST_TIMEOUT 300
// Hard cap on one arrest attempt, however it's going.
#define BOT_ARREST_MAX_DURATION 3000
// After giving one up for taking too long, before it starts on the same suspect again (unless they come at it).
#define BOT_ARREST_RETRY_REST (3 MINUTES)
/// How long an officer that found no way to a suspect leaves them be before trying again: they may come out from behind the counter
/// or the windoor by then. Without it the officer started the same arrest every 3 s, stood still for 3m 49s in the Cargo Office with
/// the suspect five tiles away behind the desk (Bot Shift 2026-12-02 round-03.11.32, Riley Osei).
#define BOT_ARREST_NO_PATH_REST (1 MINUTES)
// Retaliating against someone who hit you within this window is self-defense, not a crime.
#define BOT_SELF_DEFENSE_WINDOW 300

GLOBAL_LIST_EMPTY(bot_security_brains) //every living security-job bot_brain, see is_security_job()
GLOBAL_LIST_EMPTY(bot_security_wanted) //weakref(mob) -> /datum/bot_wanted
GLOBAL_LIST_EMPTY(bot_recent_aggression) //"[REF(attacker)]>[REF(victim)]" -> world.time
GLOBAL_LIST_EMPTY(bot_brig_sentences) //door_timer -> weakref(prisoner), see check_finished_sentences()
GLOBAL_LIST_EMPTY(bot_brig_cellmates) //door_timer -> weakref(the second prisoner put in with the first when the brig was full, find_cell_to_share())

/// Both brig lists here are keyed by the cell's timer: one blown up stayed in them, a hard delete (3-4 a disaster round)
/obj/machinery/door_timer/Destroy()
	GLOB.bot_brig_cell_interiors -= src
	GLOB.bot_brig_sentences -= src
	GLOB.bot_brig_cellmates -= src
	return ..()
GLOBAL_LIST_EMPTY(bot_brig_cell_interiors) //door_timer -> list of turfs inside that cell

// Substrings of log_combat()'s what_done that count as violence. Deliberately excludes
// grabs, shoves and disarms (horseplay as often as not), injections (doctors), and
// "fired at" (logged at the moment of firing, before anything's actually been hit).
GLOBAL_LIST_INIT(bot_violent_combat_verbs, list(
	"attacked", "punched", "kick", "shot", "threw and hit", "tackled", "smothered",
	"strangled", "stunned", "stung", "flashed", "handcuffed", "slashed", "stabbed",
	"bit", "chop", "elbow", "knee", "sweep", "gibbed", "attempted to punch", "attempted to neck grab", "attempted to strangle",
	"tabled", "pinned", "thrown",
))

/datum/bot_wanted
	var/crime
	var/severity = BOT_CRIME_MINOR
	var/time_reported = 0
	/// Where they were last reported, and when: what a hunter goes on (bot_playstyles.dm).
	var/turf/last_seen
	var/last_seen_at = 0
	/// What they did, as it went on the record, and who to: what an officer tells them, and weighs what they say against (bot_asks.dm).
	var/details
	var/datum/weakref/victim
	/// Everybody they're on the record for hurting (weakrefs): one of them dying of it later is murder (bot_victim_died())
	var/list/victims
	/// Called out on the radio as one to kill on sight (bot_law.dm bot_call_kill_on_sight()), and how senior whoever last said
	/// otherwise, or said it again, was (bot_authority_rank()): 0 is Security's own call.
	var/kill_on_sight = FALSE
	var/kos_rank = 0

/datum/bot_brain
	/// When it'll next say on the radio that the cells are full
	var/next_cells_full_shout = 0
	/// Who it's arresting (BOT_STATE_ARREST), what for and how serious it is: how it goes about it (stun first or hail first) depends on
	/// the severity
	var/mob/living/carbon/human/arrest_suspect
	var/arrest_crime
	var/arrest_severity = BOT_CRIME_MINOR
	/// Told them they're under arrest yet, and they've run since (the guide's "non-compliant", which is when a stun is called for)
	var/arrest_hailed = FALSE
	var/arrest_resisted = FALSE
	/// When this arrest began, for BOT_ARREST_MAX_DURATION
	var/arrest_started = 0
	/// weakref(suspect) -> when it'll start on them again, after an arrest given up for taking too long
	var/list/arrest_rests
	/// When and where the suspect was last in sight (BOT_ARREST_LOST_TIMEOUT ends the chase), and how far off they were last look: a gap
	/// that grows after a hail is somebody walking away
	var/arrest_last_seen = 0
	var/turf/arrest_last_seen_turf
	var/arrest_last_dist = 0
	var/turf/arrest_path_turf //where the current arrest pursuit was pathed to - repath only once the suspect has actually moved off it
	var/arrest_busy = FALSE //an INVOKE_ASYNC'd cuffing attempt (do_mob(), 3s) is in flight
	/// Why the last begin_arrest()/start_brig_escort() turned somebody down, for whoever wants to say (bot_law.dm take_lifer_on())
	var/arrest_refusal_note
	var/arrest_path_failures = 0 //see on_arrest_pursuit_failed()
	/// The next time it may fire a stun or gun shot (a player's pace, foundation/gunfight.dm shot_interval())
	var/next_taser_time = 0
	/// When try_security_round() next looks about for somebody wanted, when it may next answer a call for help
	/// (on_heard_security_call(), a minute apart), and when it next goes for cuffs and a HUD
	var/next_security_check_time = 0
	var/next_security_call_time = 0
	var/next_security_restock_time = 0
	var/next_sec_hud_check_time = 0
	// Suspects this bot recently failed to brig (they broke free, no cell was free, ...)
	// mapped to a cooldown - same LAZYSET/world.time pattern as failed_areas.
	var/list/failed_brig_targets

/// Whether this bot's work role (not its spawn job: a role-hopper working Security counts) is Officer, Warden or Head of
/// Security. The Detective isn't: its work is goals/detective.dm.
/datum/bot_brain/proc/is_security_job()
	var/role = work_role()
	return role == "Security Officer" || role == "Warden" || role == "Head of Security"

// Registered from bot_brain/New() - a bot's job never changes after spawn.
/datum/bot_brain/proc/register_security()
	if(is_security_job())
		GLOB.bot_security_brains |= src

// ============================================================
// Records
// ============================================================

// Same identity lookup assess_threat() (human.dm) and the sec HUD use: the name on
// the face if it's visible, otherwise the name on the ID.
/proc/bot_find_security_record(mob/living/carbon/human/H)
	if(!istype(H) || !GLOB.data_core)
		return null
	var/perpname = H.get_face_name(H.get_id_name())
	if(!perpname || perpname == "Unknown")
		return null
	return find_record("name", perpname, GLOB.data_core.security)

/// The /datum/bot_wanted Security has on this person (what they're wanted for and how badly), or null. Keyed by weakref, so it
/// never holds a mob.
/proc/bot_get_wanted_entry(mob/living/carbon/human/H)
	return GLOB.bot_security_wanted[WEAKREF(H)]

/// How long after coming off the list somebody still counts as having just been in Security's hands
#define BOT_JUST_RELEASED (30 SECONDS)

/// Takes this person off Security's wanted list: sentenced, let go, or dead. Their security record is a separate thing
/// (bot_set_criminal_status()).
/proc/bot_clear_wanted(mob/living/carbon/human/H)
	var/datum/weakref/ref = WEAKREF(H)
	if(GLOB.bot_security_wanted[ref])
		for(var/old in GLOB.bot_wanted_cleared) //what's long forgotten
			if(world.time > GLOB.bot_wanted_cleared[old] + BOT_JUST_RELEASED)
				GLOB.bot_wanted_cleared -= old
		GLOB.bot_wanted_cleared[ref] = world.time
	GLOB.bot_security_wanted -= ref

/// weakref -> when somebody who was wanted came off the list (sentenced, let go): see bot_just_released().
GLOBAL_LIST_EMPTY(bot_wanted_cleared)

/// Taken off the wanted list a moment ago, by an officer who'd just had them cuffed and stunned. A victim's call to Security is typed out a
/// second or two after the blow, and by then a search that found nothing had let them go: fin1205b run10, Ollie Strand was stunned and
/// cuffed by the Warden for a rumoured energy sword, searched and let go, and radioed in the Warden for "Kidnapping"; the HoS booked Riley
/// Osei, who had done her job, into Cell 2 for ten minutes (the longest stand in a cell of the batch, 614 s).
/proc/bot_just_released(mob/living/carbon/human/H)
	var/when = GLOB.bot_wanted_cleared[WEAKREF(H)]
	return when && world.time < when + BOT_JUST_RELEASED

/// Wanted either way a player's Security would see it: an entry here, or "*Arrest*" on their security record (set by a human
/// officer, a records console or another bot).
/proc/bot_is_wanted(mob/living/carbon/human/H)
	if(bot_get_wanted_entry(H))
		return TRUE
	var/datum/data/record/R = bot_find_security_record(H)
	return R && R.fields["criminal"] == "*Arrest*"

/// When any officer may next say the cells are full
GLOBAL_VAR_INIT(bot_cells_full_shouted, 0)

/// What makes somebody a confirmed antagonist on the record: killing, wrecking the station, owning up to the Syndicate.
GLOBAL_LIST_INIT(bot_antag_crimes, list("Murder", "Attempted Murder", "Sabotage", "Subversion of the Chain of Command"))

/// A confirmed antagonist: in a nanosuit, or wanted for one of bot_antag_crimes. Fighting them is no crime, and killing them isn't either.
/// The user's ruling (2026-11-10): "Known valids and antags killers are always innocent". In their round an officer cuffed a nanosuit,
/// searched it, found "nothing on them" (the suit's worn, not carried) and let it go, and the next officer along booked the cook and the
/// atmos tech who were fighting it for Assault with a Deadly Weapon. One was hunted as a criminal for the rest of the round.
/proc/bot_is_fair_game(mob/living/carbon/human/H)
	if(bot_in_nanosuit(H) || bot_in_syndicate_suit(H)) //goals/security_tactics.dm
		return TRUE
	var/datum/bot_wanted/W = bot_get_wanted_entry(H)
	return W && (W.severity >= BOT_CRIME_MURDER || (W.crime in GLOB.bot_antag_crimes))

// Mirrors what the sec HUD's "status" and "add_crime" hrefs (human.dm Topic()) do.
/datum/bot_brain/proc/file_crime(mob/living/carbon/human/H, crime, details, severity, mob/living/victim)
	if(severity < BOT_CRIME_MAJOR && bot_is_the_captain(H)) //bot_law.dm
		bot_log(src, "not putting the Captain on record for [lowertext(crime)]")
		return
	var/datum/bot_wanted/W = bot_get_wanted_entry(H)
	if(!W)
		W = new
		W.time_reported = world.time
		GLOB.bot_security_wanted[WEAKREF(H)] = W
	// A confirmed antagonist's charge isn't written over by a lesser one of the same weight. In the user's Captain round (round-20.37.50)
	// Wren called the Captain kill on sight for Attempted Murder, the HoS saw him shoot her a minute later and filed Assaulting an Officer
	// over it, and from then on he wasn't fair game (bot_is_fair_game()) and every officer cuffed him "for assaulting an officer".
	var/keeps_charge = W.crime && severity == W.severity && (W.crime in GLOB.bot_antag_crimes) && !(crime in GLOB.bot_antag_crimes)
	if(victim)
		LAZYOR(W.victims, WEAKREF(victim))
	if((severity >= W.severity || !W.crime) && !keeps_charge)
		W.crime = crime
		W.severity = severity
		W.details = details
		W.victim = victim ? WEAKREF(victim) : null
	W.last_seen = get_turf(H)
	W.last_seen_at = world.time
	bot_news("Security's after [H.real_name] for [lowertext(crime)]", H)
	for(var/datum/bot_brain/officer as anything in GLOB.bot_security_brains) //bot_memory.dm: it's on the records
		officer.learn_fact(BOT_FACT_WANTED, H, null, null, crime, 1, "the records")
	// A confirmed antagonist: to be killed on sight, and the radio told so, unless somebody senior has already said otherwise (bot_law.dm)
	if(!W.kill_on_sight && !W.kos_rank && (W.crime in GLOB.bot_antag_crimes))
		W.kill_on_sight = TRUE
		bot_call_kill_on_sight(H, W, src)

	var/datum/data/record/R = bot_find_security_record(H)
	if(!R)
		return
	var/author = "[owner.real_name] ([work_role()])"
	var/datum/data/crime/C = GLOB.data_core.createCrimeEntry(crime, details, author, station_time_timestamp())
	if(severity >= BOT_CRIME_MAJOR)
		GLOB.data_core.addMajorCrime(R.fields["id"], C)
	else
		GLOB.data_core.addMinorCrime(R.fields["id"], C)
	if(R.fields["criminal"] != "*Arrest*")
		H.investigate_log("[key_name(H)] has been set from [R.fields["criminal"]] to *Arrest* by [key_name(owner)] (bot AI).", INVESTIGATE_RECORDS)
		R.fields["criminal"] = "*Arrest*"
	H.sec_hud_set_security_status()

/// A murder on the records (the severity defines stop at the end of this file).
/datum/bot_brain/proc/file_murder(mob/living/carbon/human/H, details)
	file_crime(H, "Murder", details, BOT_CRIME_MURDER)

/// How long after the last blow a death is still put down to it
#define BOT_DIED_OF_IT_WINDOW (3 MINUTES)

GLOBAL_DATUM(bot_death_listener, /datum/bot_death_listener)

/// Every human death in the round, from the first bot on. The reactions are deferred a tick (a signal handler mustn't sleep, and
/// the killer's blow has to land first): a death by what was done to somebody already wanted becomes murder, the crew who saw it
/// remember, the ghosts notice.
/datum/bot_death_listener/proc/on_death(datum/source, mob/living/M, gibbed)
	SIGNAL_HANDLER
	if(ishuman(M))
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_victim_died), M), 1)
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_crew_saw_death), M), 1) //bot_memory.dm: who saw it
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_ghosts_saw_death), M), 1) //bot_comings.dm: the ghosts notice

/// Listens for deaths, from the first bot on (SSdcs isn't up when globals are made)
/datum/bot_brain/New()
	. = ..()
	if(!GLOB.bot_death_listener)
		GLOB.bot_death_listener = new
		GLOB.bot_death_listener.RegisterSignal(SSdcs, COMSIG_GLOB_MOB_DEATH, TYPE_PROC_REF(/datum/bot_death_listener, on_death))

/// Somebody who died of what was done to them after the fact, bleeding out or choking in crit, while whoever did it is already wanted:
/// that's murder now. In the user's Captain round (round-20.37.50) the Warden bled out two minutes after the Captain shotgunned him,
/// the crew monitor read it out on the radio, and the Captain stayed wanted for Assaulting an Officer. A death in front of an officer
/// is called at the time (bot_classify_crime()).
/proc/bot_victim_died(mob/living/carbon/human/victim)
	if(QDELETED(victim) || victim.stat != DEAD || !victim.mind?.assigned_role || !victim.last_assailant || victim.last_assailant == victim.real_name)
		return
	if(world.time - victim.last_assailant_at > BOT_DIED_OF_IT_WINDOW || bot_is_fair_game(victim))
		return
	// Whoever's on the record for hurting this one, and was the last to: Security knows who did it, not just that somebody died. A bartender
	// wanted for a punch at somebody else, who killed the Captain where nobody saw, was booked for it all the same (shift batch capt2_1110).
	var/mob/living/carbon/human/killer
	var/datum/bot_wanted/W
	var/datum/weakref/victim_ref = WEAKREF(victim)
	for(var/datum/weakref/ref as anything in GLOB.bot_security_wanted)
		var/mob/living/carbon/human/H = ref.resolve()
		var/datum/bot_wanted/entry = GLOB.bot_security_wanted[ref]
		if(H && H != victim && H.real_name == victim.last_assailant && (victim_ref in entry.victims))
			killer = H
			W = entry
			break
	if(!killer)
		return
	// Security's own force, as when it's seen (bot_security_judge_combat())
	if(bot_is_officer(killer) && (killer.bot_brain || bot_is_wanted(victim)))
		return
	// They went for the killer first: that's self-defense, however it ended (bot_security_judge_combat())
	var/their_first = GLOB.bot_recent_aggression["[REF(victim)]>[REF(killer)]"]
	var/our_first = GLOB.bot_recent_aggression["[REF(killer)]>[REF(victim)]"]
	if(their_first && (!our_first || their_first < our_first))
		return
	var/list/verdict = bot_classify_crime(killer, victim, "killed", null)
	if(W.crime == verdict[1])
		return
	// Whoever keeps the records: the nearest officer who's up, else the nearest of anybody (Bot Gym: the one in that arena)
	var/datum/bot_brain/clerk
	var/clerk_dist
	var/turf/where = get_turf(victim)
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner == killer)
			continue
		var/dist = (B.owner.z == where?.z ? get_dist(B.owner, where) : 500) + (B.is_security_job() ? 0 : 1000)
		if(!clerk || dist < clerk_dist)
			clerk = B
			clerk_dist = dist
	if(!clerk)
		return
	var/old_crime = W.crime
	clerk.file_crime(killer, verdict[1], "[victim.real_name] died of it. [verdict[3]]", verdict[2], victim)
	if(W.crime == old_crime)
		return
	bot_log(clerk, "[victim] died of what [killer] did to them: [lowertext(old_crime)] is [lowertext(W.crime)] now")
	for(var/datum/bot_brain/B as anything in GLOB.bot_security_brains)
		if(B.arrest_suspect == killer && W.severity >= B.arrest_severity)
			B.arrest_crime = W.crime
			B.arrest_severity = W.severity
	if(clerk.is_security_job())
		bot_say(clerk.owner, ":s [victim.real_name] didn't make it. [killer.real_name]'s wanted for [lowertext(W.crime)] now.")

#undef BOT_DIED_OF_IT_WINDOW

/// A line added to the notes of somebody's security record, as an officer types one into the records console after an arrest (wave 2 of
/// the jobs scope: "it sets criminal status and writes notes after an arrest").
/proc/bot_note_on_record(mob/living/carbon/human/H, line)
	var/datum/data/record/R = bot_find_security_record(H)
	if(!R)
		return
	var/notes = R.fields["notes"]
	R.fields["notes"] = (!notes || notes == "No notes.") ? line : "[notes]<br>[line]"

/// Sets somebody's status on their security record ("*Arrest*", "Incarcerated", "Discharged") and refreshes the sec HUD icon, as
/// the records console does. Nothing if they've no record.
/proc/bot_set_criminal_status(mob/living/carbon/human/H, status)
	var/datum/data/record/R = bot_find_security_record(H)
	if(!R || R.fields["criminal"] == status)
		return
	H.investigate_log("[key_name(H)] has been set from [R.fields["criminal"]] to [status] by the bot AI.", INVESTIGATE_RECORDS)
	R.fields["criminal"] = status
	H.sec_hud_set_security_status()

// Picks the crime to read out for someone who's wanted only via the records (set by a
// human officer, say) - the most recent major crime, else the most recent minor one.
/proc/bot_describe_record_crimes(mob/living/carbon/human/H)
	var/datum/data/record/R = bot_find_security_record(H)
	if(!R)
		return list("an outstanding warrant", BOT_CRIME_MINOR)
	var/list/majors = R.fields["ma_crim"]
	if(length(majors))
		var/datum/data/crime/C = majors[majors.len]
		return list(C.crimeName, BOT_CRIME_MAJOR)
	var/list/minors = R.fields["mi_crim"]
	if(length(minors))
		var/datum/data/crime/C = minors[minors.len]
		return list(C.crimeName, BOT_CRIME_MINOR)
	return list("an outstanding warrant", BOT_CRIME_MINOR)

// ============================================================
// Witnessing
// ============================================================

// Called at the end of every log_combat() (atoms.dm). Must stay cheap and must never
// sleep - log_combat() runs inside every attack path in the game. Anything more than
// bookkeeping is deferred a tick, which also lets the hit's damage land first so the
// victim's stat reads post-hit (critted/killed) rather than pre-hit.
/proc/bot_security_witness_combat(atom/user, atom/target, what_done, atom/object)
	bot_note_rowdy(user, target, what_done) //goals/brig_order.dm: somebody serving time going for the cell or a cellmate
	if(isobj(target))
		if(what_done == "attacked")
			bot_note_vandalism(user, target) //bot_witness.dm
		return
	if(issilicon(target))
		var/mob/living/silicon/S = target
		if(S.bot_silicon && isliving(user) && bot_is_violent_verb(what_done))
			addtimer(CALLBACK(S.bot_silicon, TYPE_PROC_REF(/datum/bot_silicon, hit_by), user), 1) //goals/silicon.dm
		return
	if(!isliving(user) || !ishuman(target) || user == target)
		return
	// Security's prisoner's cuffs off them, and back on again (bot_witness.dm)
	if(ishuman(user) && findtext(what_done, "stripped") && bot_restraints_named(what_done))
		bot_note_uncuffed(user, target)
		return
	if(ishuman(user) && findtext(what_done, "handcuffed") && bot_note_recuffed(user, target))
		return
	if(ishuman(user) && findtext(what_done, "handcuffed"))
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_crew_saw_cuffing), user, target), 1) //bot_memory.dm
	if(!bot_is_violent_verb(what_done))
		bot_note_kindness(user, target, what_done) //bot_social.dm: patched up, brought round
		bot_note_handling(user, target, what_done, object) //bot_reflexes.dm: a shove, a grab, a needle
		return
	// Something light that came flying isn't violence: a bruise pack out of the hand of somebody who slipped, a
	// thrown paper cup. Not a crime and not a fight - a doctor it happened to once kicked its own patient into a coma.
	var/obj/item/thrown = object
	if(istype(thrown) && thrown.throwforce < 5 && findtext(what_done, "threw"))
		var/mob/living/carbon/human/struck = target
		struck.bot_brain?.mind_thrown_junk()
		return
	// Thrown at something else and it hit them on the way: an accident, held back while there's time to say sorry (bot_witness.dm)
	if(findtext(what_done, "threw") && ishuman(user) && bot_hold_accident(user, target, what_done, object))
		return
	// Records when each attacker FIRST started on each victim (within the window), not
	// the latest hit - so a fight's instigator stays the instigator even after the
	// other side starts hitting back. See bot_security_judge_combat()'s self-defense check.
	if(ishuman(user))
		bot_record_aggression(user, target)
		var/mob/living/carbon/human/assailant = user
		var/mob/living/carbon/human/marked = target
		marked.last_assailant = assailant.real_name //what a forensic scan can turn up (goals/detective.dm)
		if(bot_is_fair_game(marked))
			assailant.bot_fought_valid_at = world.time //bot_witness.dm: what they break getting at one isn't vandalism
		marked.last_assailant_gloved = !!assailant.gloves
		marked.last_assailant_at = world.time
	// A bot notices being hurt however it happened - fists, feet, teeth, bullets, thrown junk - not just item hits
	// (this used to hang off attacked_by(), which only item attacks reach).
	var/mob/living/carbon/human/victim = target
	victim.bot_brain?.on_attacked(user, what_done, object)
	if(!ishuman(user))
		return
	addtimer(CALLBACK(GLOBAL_PROC, /proc/bot_crew_witness_combat, user, target, what_done, object), 1) //bot_witness.dm
	bot_note_backup(user, target) //bot_social.dm: a hand in somebody's fight
	if(GLOB.bot_security_brains.len)
		addtimer(CALLBACK(GLOBAL_PROC, /proc/bot_security_judge_combat, user, target, what_done, object), 1)

/// Hit by something harmless that somebody threw or dropped: a word about it, now and then.
/datum/bot_brain/proc/mind_thrown_junk()
	if(QDELETED(owner) || owner.stat != CONSCIOUS || world.time < next_reaction_time || !prob(60))
		return
	next_reaction_time = world.time + 10 SECONDS
	bot_say(owner, pick("Hey, watch it!", "Careful!", "Mind where that's going!", "Ow. Really?"))

/// Notes the first time attacker went for target inside the self-defence window (BOT_SELF_DEFENSE_WINDOW), so a fight's
/// instigator stays the instigator once the other side hits back. Old entries are swept when the list gets long.
/proc/bot_record_aggression(mob/living/carbon/human/user, mob/living/carbon/human/target)
	var/key = "[REF(user)]>[REF(target)]"
	var/first_hit = GLOB.bot_recent_aggression[key]
	if(!first_hit || world.time - first_hit > BOT_SELF_DEFENSE_WINDOW)
		GLOB.bot_recent_aggression[key] = world.time
	if(GLOB.bot_recent_aggression.len > 300)
		for(var/old_key in GLOB.bot_recent_aggression)
			if(world.time - GLOB.bot_recent_aggression[old_key] > BOT_SELF_DEFENSE_WINDOW)
				GLOB.bot_recent_aggression -= old_key

/// Whether log_combat()'s what_done counts as violence (bot_violent_combat_verbs): grabs, shoves, disarms and injections don't.
/proc/bot_is_violent_verb(what_done)
	if(!istext(what_done))
		return FALSE
	var/lower = lowertext(what_done)
	for(var/v in GLOB.bot_violent_combat_verbs)
		if(findtext(lower, v))
			return TRUE
	return FALSE

/// What Security makes of one blow, a tick after it's seen: whether it's a crime at all (an officer's force, self-defence, a
/// confirmed antagonist, a wanted man and a corpse aren't), which crime and how bad (bot_classify_crime()), and then every
/// officer who saw it responds while one of them files it.
/proc/bot_security_judge_combat(mob/living/carbon/human/attacker, mob/living/carbon/human/victim, what_done, atom/object)
	if(QDELETED(attacker) || QDELETED(victim))
		return
	// Security using force is assumed lawful, unless it's a player who's just killed somebody nobody wanted arrested.
	if(bot_is_officer(attacker) && (attacker.bot_brain || victim.stat != DEAD || bot_is_wanted(victim)))
		return
	// Hitting back at someone who started it is self-defense.
	var/their_first = GLOB.bot_recent_aggression["[REF(victim)]>[REF(attacker)]"]
	var/our_first = GLOB.bot_recent_aggression["[REF(attacker)]>[REF(victim)]"]
	if(their_first && world.time - their_first <= BOT_SELF_DEFENSE_WINDOW && their_first < our_first)
		return
	// A confirmed antagonist is fair game, killing them included (bot_is_fair_game()).
	if(bot_is_fair_game(victim))
		return
	// The Captain executing somebody wanted, or a blow to a body already dead (bot_law.dm)
	if(bot_lawful_execution(attacker, victim) || bot_hit_a_corpse(victim))
		return
	// Somebody Security's already after for less is fair game too: hitting them is no crime, down or cuffed or not. Killing them still is.
	if(bot_is_wanted(victim) && victim.stat != DEAD)
		return

	var/list/verdict = bot_classify_crime(attacker, victim, what_done, object)
	var/crime = verdict[1]
	var/severity = verdict[2]
	var/details = verdict[3]

	// Everyone who saw it responds (the guide's "call backup" / buddy system), but only
	// one of them - the victim itself if it's a security bot, else whoever's first -
	// files the paperwork and calls it in, so the radio isn't spammed once per officer.
	var/list/datum/bot_brain/witnesses = list()
	for(var/datum/bot_brain/B in GLOB.bot_security_brains)
		if(B.can_witness(attacker, victim))
			witnesses += B
	if(!witnesses.len)
		return
	var/datum/bot_brain/reporter = witnesses[1]
	if(victim.bot_brain && (victim.bot_brain in witnesses))
		reporter = victim.bot_brain
	reporter.on_witnessed_crime(attacker, victim, crime, severity, details)
	for(var/datum/bot_brain/B in witnesses)
		if(B != reporter)
			B.begin_arrest(attacker)

/// The charge for a blow: list(crime, severity, details). Murder if the victim died, kidnapping for cuffs, then by what was done
/// and to whom (an officer, a weapon of force 10+, somebody left down), and plain Assault otherwise. A hunter-style bot's is
/// Vigilantism.
/proc/bot_classify_crime(mob/living/carbon/human/attacker, mob/living/carbon/human/victim, what_done, atom/object)
	var/lower = lowertext(what_done)
	var/weapon_force = 0
	// tg's item attacks log the weapon by name (item_attack.dm: log_combat(user, M, "attacked", src.name)), so a toolbox to the head read
	// as a bare-handed "Assault", a minor charge, for every player: it's the thing in their hands of that name
	if(istext(object))
		for(var/obj/item/held in attacker.held_items)
			if(held.name == object)
				object = held
				break
	if(isitem(object))
		var/obj/item/I = object
		weapon_force = I.force
	if(istype(object, /obj/item/projectile))
		var/obj/item/projectile/P = object
		if(!P.nodamage && P.damage_type != STAMINA)
			weapon_force = max(weapon_force, P.damage)
	var/where = get_area_name(victim, TRUE)
	if(victim.stat == DEAD)
		if(bot_is_wanted(victim)) //somebody Security was after: still murder, but no capital case over it
			return list("Murder", BOT_CRIME_MAJOR, "Killed [victim.real_name], who Security was after, in [where].")
		if(victim.mind?.assigned_role in GLOB.command_positions)
			return list("Subversion of the Chain of Command", BOT_CRIME_MURDER, "Killed [victim.real_name] in [where].")
		return list("Murder", BOT_CRIME_MURDER, "Killed [victim.real_name] in [where].")
	if(findtext(lower, "handcuffed"))
		return list("Kidnapping", BOT_CRIME_MAJOR, "Restrained [victim.real_name] without authority in [where].")
	// Beaten into crit, somebody who wasn't fair game: that's a confirmed antagonist as the user has it (2026-11-10)
	if(victim.health <= victim.crit_threshold)
		return list("Attempted Murder", BOT_CRIME_MAJOR, "Left [victim.real_name] dying in [where].")
	if(victim.mind?.assigned_role in GLOB.security_positions)
		return list("Assaulting an Officer", BOT_CRIME_MAJOR, "Attacked [victim.real_name] ([what_done]) in [where].")
	if(weapon_force >= 10)
		return list("Assault with a Deadly Weapon", BOT_CRIME_MAJOR, "[capitalize(what_done)] [victim.real_name] with [object] in [where].")
	if(victim.stat != CONSCIOUS)
		return list("Aggravated Assault", BOT_CRIME_MAJOR, "Left [victim.real_name] incapacitated in [where].")
	if(attacker.bot_brain?.playstyle == BOT_STYLE_HUNTER)
		return list("Vigilantism", BOT_CRIME_MINOR, "[capitalize(what_done)] [victim.real_name] in [where], with nobody having asked them to.")
	return list("Assault", BOT_CRIME_MINOR, "[capitalize(what_done)] [victim.real_name] in [where].")

/// Whether this bot saw it: on the same level, awake and sighted, and one of the two within its view. Always when it's one of
/// them.
/datum/bot_brain/proc/can_witness(mob/living/carbon/human/attacker, mob/living/carbon/human/victim)
	if(QDELETED(owner) || owner.stat != CONSCIOUS || is_blind(owner))
		return FALSE
	if(owner.z != attacker.z)
		return FALSE
	if(victim == owner || attacker == owner)
		return TRUE
	if(get_dist(owner, attacker) > BOT_SEC_VIEW_RANGE && get_dist(owner, victim) > BOT_SEC_VIEW_RANGE)
		return FALSE
	var/list/seen = view(BOT_SEC_VIEW_RANGE, owner)
	return (attacker in seen) || (victim in seen)

/// The one officer who files a crime it saw: onto the records, the radio ("... in progress"), and the arrest. The others who saw
/// it just begin_arrest() (bot_security_judge_combat()).
/datum/bot_brain/proc/on_witnessed_crime(mob/living/carbon/human/attacker, mob/living/carbon/human/victim, crime, severity, details)
	var/datum/bot_wanted/existing = bot_get_wanted_entry(attacker)
	var/new_report = !existing || existing.severity < severity
	file_crime(attacker, crime, details, severity, victim)
	if(new_report)
		bot_log(src, "witnessed [attacker] commit [crime] against [victim] @ [bot_coord(get_turf(victim))]")
		bot_say(owner, ":s [crime] in progress, [get_area_name(attacker, TRUE)] - suspect [attacker.name]. Responding.")
	begin_arrest(attacker)

// ============================================================
// Arrest (BOT_STATE_ARREST - see process(), bot_brain.dm)
// ============================================================

// Returns TRUE if the bot is now (or already was) arresting H.
/// Another officer's prisoner already: on the way to a cell with them (their escort claims the prisoner), or in a running cell. Two
/// officers after one prisoner went wrong: one came into the cell the other had just put him in, tasered and cuffed him and started
/// dragging him out, the first took that for a jailbreak and shot, and four officers fought it out at the labor shuttle dock.
/datum/bot_brain/proc/brigged_by_another(mob/living/carbon/human/H)
	if(taken_by_another(H))
		var/datum/bot_brain/other = GLOB.bot_work_claims[REF(H)]
		if(other?.is_security_job() && istype(other.current_goal, /datum/bot_goal/brig_prisoner))
			return TRUE
	return bot_serving_sentence(H)

/// Serving a sentence: the prisoner of a running cell (GLOB.bot_brig_sentences), inside it. Not just anybody standing in a cell
/// with a timer going: a Bot Gym arena built where a running cell had been read as one, and nobody there was ever arrested.
/proc/bot_serving_sentence(mob/living/carbon/human/H)
	for(var/obj/machinery/door_timer/T as anything in GLOB.bot_brig_sentences)
		var/datum/weakref/ref = GLOB.bot_brig_sentences[T]
		var/datum/weakref/mate = GLOB.bot_brig_cellmates[T]
		if(!QDELETED(T) && T.timing && (ref?.resolve() == H || mate?.resolve() == H) && (get_turf(H) in bot_get_cell_interior(T)))
			return TRUE
	return FALSE

/// Starts arresting H, or says why not in arrest_refusal_note: another officer's prisoner, the Captain on a minor charge, a
/// nanosuit loose and this can wait, busy with something worse or something that can't be left, given up on lately, no cuffs.
/// Somebody already cuffed goes straight to start_brig_escort(). TRUE if it's now arresting or escorting them.
/datum/bot_brain/proc/begin_arrest(mob/living/carbon/human/H)
	arrest_refusal_note = null
	if(!istype(H) || QDELETED(H) || H == owner || H.stat == DEAD)
		arrest_refusal_note = "nobody there to arrest"
		return FALSE
	if(brigged_by_another(H))
		arrest_refusal_note = "another officer has them, or they're serving a sentence"
		return FALSE
	var/datum/bot_wanted/W = bot_get_wanted_entry(H)
	var/crime
	var/severity
	if(W)
		crime = W.crime
		severity = W.severity
	else
		var/list/rec = bot_describe_record_crimes(H)
		crime = rec[1]
		severity = rec[2]
	if(severity < BOT_CRIME_MAJOR && bot_is_the_captain(H)) // even on the records (a player officer's): bot_law.dm
		arrest_refusal_note = "the Captain, and it's a minor charge"
		return FALSE
	// A nanosuit loose: that's Security's business till it's dealt with, not a broken window. Two officers came for the user lying in crit
	// for Vandalism, a nanosuit in the room (the user's playtest, 2026-11-13).
	if(severity < BOT_CRIME_MAJOR && !bot_is_fair_game(H) && suit_at_large()) //goals/security_tactics.dm
		if(world.time >= next_keep_clear_note)
			next_keep_clear_note = world.time + 1 MINUTES
			bot_log(src, "a nanosuit's loose - [lowertext(crime)] by [H] can wait")
		arrest_refusal_note = "a nanosuit's loose and this can wait"
		return FALSE

	if(state == BOT_STATE_ARREST)
		if(arrest_suspect == H)
			if(severity > arrest_severity)
				arrest_severity = severity
				arrest_crime = crime
			return TRUE
		// Somebody worse in sight: they come first, and whoever it was after stays wanted for later. An officer used to carry on after
		// a player for a scuffle with a traitor in a nanosuit stood beside them.
		var/mob/living/carbon/human/current = arrest_suspect
		if(QDELETED(current) || current.handcuffed || arrest_busy || (world.time < fallen_back_until && bot_too_dangerous(H)) || !(severity > arrest_severity || (bot_too_dangerous(H) && !bot_too_dangerous(current))) || !(H in view(7, owner)))
			return FALSE //already busy with someone else - they stay wanted, picked up later
		bot_log(src, "leaving [current] ([arrest_crime]) for [H] ([crime])")
		end_arrest("somebody worse turned up")

	// Never drop a prisoner mid-escort to go chase someone new.
	if(state == BOT_STATE_GOAL && istype(current_goal, /datum/bot_goal/brig_prisoner))
		arrest_refusal_note = "already taking somebody to a cell"
		return FALSE
	// Nor the way out to air it can breathe, or a refill with the tank running out: an officer suffocating in a maintenance tunnel a fire
	// had burned down to 19 kPa dropped its walk to air for an arrest, and died where it stood (Bot Shift batch storm_after_2 run7, Terry
	// Mwangi).
	if(state == BOT_STATE_GOAL && (istype(current_goal, /datum/bot_goal/seek_air) || (istype(current_goal, /datum/bot_goal/refill_internals) && tank_running_out())))
		arrest_refusal_note = "getting to air first"
		return FALSE
	// Nor red alert, the armory or arming up, for somebody walking past: the Warden off for the ion rifle took a cuffed prisoner to the
	// brig instead, and never went back for it.
	if(state == BOT_STATE_GOAL && current_goal?.holds_for_calls)
		arrest_refusal_note = "[current_goal.type] can't be left"
		return FALSE
	if(world.time < fallen_back_until && bot_too_dangerous(H)) //goals/security_tactics.dm
		arrest_refusal_note = "fell back from them a moment ago"
		return FALSE
	// Given up on for taking too long: not straight back on to them. An officer waiting on two more for a traitor in a nanosuit
	// started the same arrest over the moment it timed out, seven times running (27 minutes in the Brig, "Couldn't bring in" on
	// the radio every time, 79 pacing flags, shift batch ask1 run8). Somebody coming at it is a fight, not this.
	if(LAZYACCESS(arrest_rests, WEAKREF(H)) > world.time)
		arrest_refusal_note = "gave up on them a short while ago"
		return FALSE
	// Nothing to arrest them with. An officer who'd used up its cuffs started and ended the same arrest thousands of times,
	// stood next to the suspect for five minutes. It can fight (on_attacked()) or go and get some (try_security_round()).
	if(!H.handcuffed && !find_restraints())
		arrest_refusal_note = "no handcuffs on me"
		return FALSE

	abandon_goals_for_arrest()
	if(H.handcuffed)
		return start_brig_escort(H)

	arrest_suspect = H
	arrest_crime = crime
	arrest_severity = severity
	arrest_hailed = FALSE
	arrest_resisted = FALSE
	arrest_started = world.time
	arrest_last_seen = world.time
	arrest_last_seen_turf = get_turf(H)
	arrest_last_dist = get_dist(owner, H)
	arrest_path_turf = null
	arrest_path_failures = 0
	attacker = null
	state = BOT_STATE_ARREST
	if(owner.buckled)
		owner.buckled.unbuckle_mob(owner, force = TRUE)
	hangout_until = 0
	bot_log(src, "moving to arrest [H] for [crime] ([severity >= BOT_CRIME_MAJOR ? "high" : "low"] threat)")
	return TRUE

// An arrest takes over from whatever the bot was doing - personal errands, restocking,
// patrolling. Unlike combat's state_before_combat (which resumes a paused goal), there's
// nothing a security bot does that's worth coming back to half-done over an arrest.
/datum/bot_brain/proc/abandon_goals_for_arrest()
	stop_pursuit()
	state_before_combat = null
	if(state == BOT_STATE_COMBAT)
		state = BOT_STATE_WANDER
	if(state != BOT_STATE_GOAL && !current_goal && !suspended_goal)
		return
	if(current_goal)
		bot_log(src, "dropping [current_goal.type] to make an arrest")
	current_goal = null
	current_strategy = null
	current_step_index = 0
	suspended_goal = null
	suspended_strategy = null
	suspended_step_index = 0
	state = BOT_STATE_WANDER

/// Stops the arrest (state back to wander) with the weapons put away and hands on help intent. The reason goes in the log.
/datum/bot_brain/proc/end_arrest(reason)
	bot_log(src, "ending arrest of [arrest_suspect]: [reason]")
	stop_pursuit()
	stop_covering() //foundation/lanes.dm
	holster_weapons()
	owner.a_intent = INTENT_HELP
	arrest_suspect = null
	arrest_path_turf = null
	arrest_busy = FALSE
	state = BOT_STATE_WANDER
	next_wander_time = world.time

// Called from on_pursuit_finished() (bot_brain.dm). handle_arrest() re-pursues every
// tick the bot isn't already moving, so a suspect behind a door the bot can't get
// through would otherwise mean a fresh (yielding) pathfind every single second until
// the lost-sight timeout - give up after a handful of consecutive failures instead.
/datum/bot_brain/proc/on_arrest_pursuit_failed()
	if(state != BOT_STATE_ARREST)
		return
	arrest_path_failures++
	arrest_path_turf = null
	if(arrest_path_failures >= 5)
		bot_say(owner, ":s Can't reach [arrest_suspect?.name], they're in [get_area_name(arrest_suspect, TRUE)]. Need someone with access there.")
		if(arrest_suspect)
			LAZYSET(arrest_rests, WEAKREF(arrest_suspect), world.time + BOT_ARREST_NO_PATH_REST)
		end_arrest("no path to suspect")

// Paralyzed/knocked down/stamcritted/unconscious - anything that means cuffs can go on
// without them just walking off mid-cuff. Hippie's electrode/disabler are stamina
// weapons (projectile/energy.dm), so a taser hit alone isn't enough - this reads the
// resulting state instead of trusting any one weapon's effect.
/datum/bot_brain/proc/is_subdued(mob/living/carbon/C)
	if(C.stat != CONSCIOUS)
		return TRUE
	if(C.IsParalyzed() || C.IsStun() || C.IsKnockdown() || C.IsUnconscious())
		return TRUE
	return !(C.mobility_flags & MOBILITY_STAND)

/// BOT_STATE_ARREST's one tick, from process() (bot_brain.dm): is the suspect still worth chasing (dead, cuffed, gone, out of
/// sight too long, taking too long), what to do about a dangerous one (hold off, fire from range, wait for the others), and then
/// close, hail, stun if they run or it's serious, and cuff (attempt_cuff()).
/datum/bot_brain/proc/handle_arrest()
	var/mob/living/carbon/human/S = arrest_suspect
	if(QDELETED(S))
		end_arrest("suspect is gone")
		return
	if(arrest_busy)
		return
	if(brigged_by_another(S))
		end_arrest("another officer has them, or they're in a cell")
		return
	if(S.stat == DEAD)
		bot_say(owner, ":s Suspect [S.name] is down, deceased, in [get_area_name(S, TRUE)].")
		bot_clear_wanted(S)
		end_arrest("suspect died")
		return
	if(S.handcuffed)
		var/mob/living/carbon/human/cuffed = S
		end_arrest("suspect restrained")
		start_brig_escort(cuffed)
		return
	if(world.time - arrest_started > BOT_ARREST_MAX_DURATION)
		bot_say(owner, ":s Couldn't bring in [S.name], they're still at large. Last seen in [get_area_name(arrest_last_seen_turf, TRUE)].")
		LAZYSET(arrest_rests, WEAKREF(S), world.time + BOT_ARREST_RETRY_REST)
		end_arrest("took too long")
		return
	var/turf/suspect_turf = get_turf(S) // S.z is 0 while they're hiding in a locker - that used to end the arrest on the spot
	if(!suspect_turf || suspect_turf.z != owner.z)
		end_arrest("suspect left the z-level")
		return

	// A suspect hiding in a locker/crate: go to the container and open it.
	var/atom/chase = bot_outermost_holder(S)
	// By sight (can_see_target(), bot_brain.dm): a locker in view only counts if they were seen getting into it.
	var/visible = can_see_target(S, arrest_last_seen_turf, arrest_last_seen)
	// Shot by them from out of sight: where it came from is where they are, and it fires back into it (foundation/gunfight.dm)
	var/turf/shot_spot = visible ? null : unseen_shot_from(S)
	if(shot_spot)
		arrest_last_seen = world.time
		arrest_last_seen_turf = shot_spot
		if(answer_unseen_fire(S, shot_spot))
			return
	if(visible)
		arrest_last_seen = world.time
		arrest_last_seen_turf = get_turf(S)
	else if(world.time - arrest_last_seen > BOT_ARREST_LOST_TIMEOUT)
		bot_say(owner, ":s Lost sight of [S.name]. Last seen in [get_area_name(arrest_last_seen_turf, TRUE)].")
		// It looks for them, where they'd have gone and what they could be hiding in (foundation/hunt.dm), rather than going back to its
		// rounds: a player does
		var/turf/lost_at = arrest_last_seen_turf
		var/lost_since = arrest_last_seen
		var/minor = arrest_severity < BOT_CRIME_MAJOR
		end_arrest("lost sight of suspect")
		start_search(S, lost_at, lost_since, minor ? "arrest_minor" : "arrest")
		return

	var/dist = get_dist(owner, S)
	var/subdued = is_subdued(S)
	// Somebody you don't walk up to (a nanosuit, a gun, blood on them) is only down when they're down: out, out of breath for good, or
	// held for longer than it takes to get the cuffs on. A Warden walked in on a baton's moment of stun on a traitor in a nanosuit, who
	// was up before the cuffs were, and five officers died one after another in the Brig the same way.
	if(subdued && S.stat == CONSCIOUS && bot_too_dangerous(S) && S.AmountParalyzed() < 4 SECONDS && S.AmountUnconscious() <= 0 && S.getStaminaLoss() < 100)
		subdued = FALSE

	// Badly hurt on somebody dangerous: it falls back, seen or not. It used to only notice in sight of them, and one waiting just out
	// of sight stayed put however hurt it was.
	if(!subdued && bot_too_dangerous(S) && too_hurt_to_stay()) //goals/security_tactics.dm
		fall_back_from(S)
		return
	// Somebody it may shoot to kill stood beside a fuel tank: the tank (foundation/tactics.dm)
	if(visible && !subdued && bot_may_use_lethal_force(S) && try_tank_shot(S))
		arrest_last_dist = dist
		return
	// Out of the light to fire on them from where they can't see it (foundation/gunfight.dm)
	if(visible && !subdued && bot_too_dangerous(S) && dist >= 2 && fight_from_the_dark(S))
		shoot_at_range(S) //goals/security_tactics.dm
		arrest_last_dist = dist
		return
	if(visible && !subdued && bot_too_dangerous(S) && keep_it_at_range(S, dist)) //goals/security_tactics.dm
		arrest_last_dist = dist
		return

	if(chase != S && owner.Adjacent(chase))
		stop_pursuit()
		if(istype(chase, /obj/structure/closet))
			var/obj/structure/closet/C = chase
			// The baton out first, and on them as the door opens (foundation/makeshift_cell.dm). A second later, at its next look, they were
			// out of the room.
			if(!C.opened && baton_ready() && world.time >= waiting_on_locker)
				bot_log(src, "opening [C] to get at [S]")
				use_atom(C)
				if(C.opened)
					locker_opened_on(S)
		return

	if(owner.Adjacent(S) && isturf(S.loc))
		stop_pursuit()
		arrest_path_failures = 0
		owner.face_atom(S)
		var/stun_first = !subdued && (arrest_severity >= BOT_CRIME_MAJOR || arrest_resisted)
		if(stun_first)
			if(!arrest_hailed && arrest_severity < BOT_CRIME_MAJOR)
				hail_suspect(S)
			melee_subdue(S)
		else if(colleague_cuffing(S)) //foundation/lanes.dm
			cover_colleague_on(S)
		else
			if(!arrest_hailed)
				hail_suspect(S)
			arrest_busy = TRUE
			INVOKE_ASYNC(src, PROC_REF(attempt_cuff), S, subdued)
		arrest_last_dist = dist
		return

	// A colleague's beside them already, making the same arrest: stand by a few tiles off rather than walk into them. Two officers
	// after one man who stood still for it took turns swapping each other off the one tile beside him, and every pair of cuffs that
	// went on was cut short and counted as him resisting. Not while he's fighting, or has the colleague beaten - but flashed or
	// stunned on the floor he isn't fighting, whatever his intent: two officers swapped places over a swordsman the flash had put
	// down, and the cuffs never got on.
	if(visible && dist <= 3 && (S.a_intent != INTENT_HARM || S.incapacitated()) && bot_colleague_arresting(S))
		if(!cover_colleague_on(S)) //foundation/lanes.dm
			stop_pursuit()
		arrest_last_dist = dist
		return

	// Not in reach yet.
	if(visible && !subdued)
		if(!arrest_hailed && arrest_severity < BOT_CRIME_MAJOR && dist <= 5)
			hail_suspect(S)
		else if(arrest_hailed && !arrest_resisted && arrest_severity < BOT_CRIME_MAJOR && dist > arrest_last_dist && dist > 2)
			// Told they were under arrest and walked off anyway - the guide's
			// "non-compliant", which is where stunning them becomes appropriate.
			arrest_resisted = TRUE
			bot_say(owner, pick("Stop resisting!", "Halt! Don't make this harder than it has to be!", "[S.name], stop right there!"))
			bot_log(src, "[S] is fleeing - escalating")
		if((arrest_severity >= BOT_CRIME_MAJOR || arrest_resisted) && dist >= 2 && dist <= 6 && world.time >= next_taser_time)
			try_taser(S)
	arrest_last_dist = dist

	// Out of sight, head for where they were last seen rather than wherever they
	// actually are now - a real officer doesn't get a live feed of the suspect's position.
	var/atom/pursuit_goal = visible ? chase : arrest_last_seen_turf
	// Running across in front of it: to where they'll be, not where they are (foundation/hunt.dm)
	if(visible && !subdued && chase == S && !bot_too_dangerous(S))
		var/turf/cut = cut_off_point(S)
		if(cut)
			pursuit_goal = cut
	var/turf/goal_turf = get_turf(pursuit_goal)
	if(!goal_turf)
		return
	// Reached the last sighting and they're not here: keep looking around until the lost-sight timeout. Beside it is as good, with
	// somebody already stood on it: two officers after the same man took turns walking on to the spot and swapping the other off it,
	// for the half minute it took them to give him up.
	if(!visible && (get_turf(owner) == goal_turf || (get_dist(owner, goal_turf) <= 1 && (locate(/mob/living) in goal_turf))))
		stop_pursuit()
		return
	if(!subdued && bot_too_dangerous(S)) //goals/security_tactics.dm
		var/hold = hold_off_distance(S)
		// Waiting on the others out of sight, it stays put a couple of tiles past the hold distance too: the spot short of the last
		// sighting moves with every step it takes, and with people about it was never free (security_tactics.dm wait_for_the_others())
		var/slack = (!visible && short_of_the_others(S)) ? 2 : 0
		if(get_dist(owner, goal_turf) > hold + slack)
			var/turf/short = spot_short_of(goal_turf, hold)
			// Waiting on the others, a spot a step off isn't worth the step: the same officer shuffled between two Brig tiles
			// for half an hour of waiting (ask1 run8)
			if(slack && short && get_dist(owner, short) <= 1)
				stop_pursuit()
				return
			if(short)
				pursuit_goal = short
				goal_turf = short
		else if(!visible && short_of_the_others(S))
			stop_pursuit()
			return //no nearer where a suit was last seen, without the others
	// In the pool, or somewhere in it it was walking to, with this bot on the side (poolside_instead(), bot_items.dm): round to the side
	// nearest them, and a wait there for the breath to go in after them. Not a walk that fails: five of those in a row gave the arrest up
	// as "can't reach", and anybody in the pool used to be out of Security's reach (the user, 2026-11-04).
	var/turf/side = poolside_instead(pursuit_goal)
	if(side == get_turf(owner))
		stop_pursuit()
		return
	if(side)
		pursuit_goal = side
		goal_turf = side
	if(!pursuing_kind || pursue_target != pursuit_goal || !arrest_path_turf || get_dist(arrest_path_turf, goal_turf) > 1)
		arrest_path_turf = goal_turf
		pursue(pursuit_goal, "arrest", force = TRUE)

/// Why begin_arrest() last said no, for a log line
/datum/bot_brain/proc/arrest_refusal(mob/living/carbon/human/H)
	return arrest_refusal_note || "no reason given (pressing need or busy)"

/// Another officer stood beside `S`, on its feet and not badly hurt, arresting them too.
/datum/bot_brain/proc/bot_colleague_arresting(mob/living/carbon/human/S)
	for(var/mob/living/carbon/human/H in range(1, S))
		if(H == owner || H == S || H.stat != CONSCIOUS || H.health < H.maxHealth * 0.5)
			continue
		var/datum/bot_brain/other = H.bot_brain
		if(other && other.state == BOT_STATE_ARREST && other.arrest_suspect == S)
			return TRUE
	return FALSE

/// A door in the way of an arrest for something minor, that won't open for this officer: not worth hacking or breaking into a
/// department for. It asks over the radio (the AI opens doors for whoever asks with a reason, goals/silicon.dm), and otherwise
/// waits for them to come out, until the lost-sight timeout gives them up. An officer after somebody for a scuffle once hacked the
/// Kitchen's door and bolted it open. Major crimes and murder still get through whatever's in the way.
/datum/bot_brain/proc/minor_arrest_at_door(obj/machinery/door/D)
	if(state != BOT_STATE_ARREST || arrest_severity >= BOT_CRIME_MAJOR)
		return FALSE
	if(world.time >= next_minor_door_ask)
		next_minor_door_ask = world.time + 20 SECONDS
		bot_log(src, "[D] won't open for me, and [lowertext(arrest_crime)] isn't worth breaking in for - asking the AI")
		bot_say(owner, ";AI, open [D.name] for Security, please. I'm after [arrest_suspect?.name] for [lowertext(arrest_crime)].")
	// Waits at the door a few seconds before trying it again (the walk's next step, bot_movement.dm), not walking into it four times a
	// second: each bump flashed the airlock's deny light, and the stuck walk re-planned the same route through it twice a second. Two
	// officers did that for 74 s and 89 s at Bar Maintenance's door (Bot Shift fixes_after_1202 run12).
	minor_door_wait_until = world.time + 3 SECONDS
	return TRUE

/datum/bot_brain
	var/next_minor_door_ask = 0
	/// Until when an officer stands at a door it won't break in by for a minor arrest (minor_arrest_at_door()), its walk waiting
	var/minor_door_wait_until = 0

/// Tells them they're under arrest and why, once per arrest (arrest_hailed).
/datum/bot_brain/proc/hail_suspect(mob/living/carbon/human/S)
	arrest_hailed = TRUE
	if(arrest_severity >= BOT_CRIME_MAJOR)
		bot_say(owner, "[S.name], you're under arrest for [lowertext(arrest_crime)].")
	else
		// Not "stop right there!" again: begin_arrest()'s shout, a few seconds ago, already said it (a near copy of it came a second later, 14 times a shift)
		bot_say(owner, pick("[S.name], you're under arrest for [lowertext(arrest_crime)].", "Security! [S.name], you're under arrest for [lowertext(arrest_crime)]. Hands where I can see them."))
	bot_log(src, "told [S] they're under arrest for [arrest_crime]")

// ------------------------------------------------------------
// Weapons
// ------------------------------------------------------------

/datum/bot_brain/proc/find_usable_baton()
	for(var/obj/item/melee/baton/B in owner.GetAllContents())
		if(B.cell && B.cell.charge >= B.hitcost)
			return B
	return null

/// Whether this energy gun mode is a stun (electrode or disabler), the only kind an arrest fires.
/datum/bot_brain/proc/is_nonlethal_shot(obj/item/ammo_casing/energy/shot)
	return istype(shot, /obj/item/ammo_casing/energy/electrode) || istype(shot, /obj/item/ammo_casing/energy/disabler)

// Any carried energy gun with a stun/disable mode that currently has the charge for it -
// the hybrid taser officers spawn with, a warden's/HoS's energy gun on its disable
// setting, a disabler. Switches the gun to that mode (select_fire(), energy.dm, same as
// a player clicking it in hand) - electrode preferred, it's the harder-hitting of the two.
/datum/bot_brain/proc/ready_nonlethal_gun()
	for(var/obj/item/gun/energy/G in owner.GetAllContents())
		if(!G.ammo_type || !G.ammo_type.len)
			continue
		var/list/order = list()
		for(var/i in 1 to G.ammo_type.len)
			if(istype(G.ammo_type[i], /obj/item/ammo_casing/energy/electrode))
				if(world.time >= tank_shy_until) //a fuel tank by whoever it's shooting at (tank_in_the_line(), tactics.dm)
					order.Insert(1, i)
			else if(is_nonlethal_shot(G.ammo_type[i]))
				order += i
		for(var/idx in order)
			var/obj/item/ammo_casing/energy/shot = G.ammo_type[idx]
			if(G.cell.charge < shot.e_cost)
				continue
			var/guard = G.ammo_type.len
			while(G.select != idx && guard-- > 0)
				G.select_fire(owner)
			if(G.select == idx)
				return G
	return null

// Nothing but walls, windows and bystanders are checked - the projectile itself handles
// everything else. Bystanders matter most: an officer tasering into a crowd hits
// whoever's in front, and the guide is emphatic about friendly fire.
/// Whether a shot at target from where it stands (or from `from`) gets there and hits nobody else. `thrown` for something thrown: that goes
/// tile by tile along getline(), a bolt goes straight through the corners (bot_bolt_tiles(), foundation/lanes.dm).
/datum/bot_brain/proc/has_clear_shot(mob/living/target, turf/from, thrown = FALSE)
	if(!from)
		from = get_turf(owner)
	var/turf/them = get_turf(target)
	if(!from || !them)
		return FALSE
	for(var/turf/T as anything in (thrown ? getline(from, them) : bot_bolt_tiles(from, them)))
		if(T == from || T == them)
			continue
		if(T.density)
			return FALSE
		for(var/atom/movable/AM in T)
			if(AM == owner)
				continue
			if(isliving(AM))
				if(thrown || bot_bolt_hits(AM))
					return FALSE
				continue
			// Tables let shots over them (PASSTABLE); anything else dense - windows,
			// machines, closed doors - is treated as blocking.
			if(AM.density && !istype(AM, /obj/structure/table))
				return FALSE
	return !crew_in_the_way(target, getline(from, them), from, thrown)

/// Somebody innocent right beside the line of fire, or next to the target: a shot that goes a little wide, or a target that steps
/// aside, hits them instead. Officers shot a cargo tech beating on a nanosuit, twice with a disabler and twice with a laser, from
/// across the room: the line itself was clear. Not somebody wanted or fighting this bot, not somebody flat out on the floor (a bolt goes
/// over them), and not somebody stood still beside the shooter itself (a shot goes away from there, unless it clips their
/// tile, which has_clear_shot() has looked at).
/datum/bot_brain/proc/crew_in_the_way(mob/living/target, list/line, turf/mine, thrown = FALSE)
	if(!mine)
		mine = get_turf(owner)
	for(var/turf/T in line)
		if(T == mine)
			continue
		for(var/mob/living/carbon/human/H in range(1, T))
			if(H == owner || H == target || H == attacker || H.stat == DEAD || (get_dist(H, mine) <= 1 && !bot_on_the_move(H) && !bot_scuffling_with(H, target)) || (!thrown && !bot_bolt_hits(H)) || behind_who_i_cover(H, target, mine))
				continue
			var/datum/bot_wanted/W = bot_get_wanted_entry(H)
			if(W && W.severity >= BOT_CRIME_MAJOR)
				continue //on the other side of this
			return TRUE
	// A colleague closing in on them, a step or two off: the next second they're beside them or in front of the muzzle. Officers shot each
	// other on stun, and now and then on laser, one or two a shift (tools/bot_gym/stray_fire.py: 24 and 14 strays in 421 and 366 hits in two
	// batches, half of them on a colleague), each one at a man somebody else was already going in on. Not at somebody dangerous (a suit, an
	// operative, a gun), who is shot at with the whole team round them.
	if(!bot_too_dangerous(target))
		for(var/mob/living/carbon/human/H in range(2, target))
			if(H != owner && H != target && H.stat != DEAD && get_dist(H, mine) > 1 && bot_is_officer(H) && !behind_who_i_cover(H, target, mine))
				return TRUE
	return FALSE

/// A stun shot at S if there's a clear line and a gun with a stun mode and the charge for it: into a free hand, switched to the
/// electrode if it has one. TRUE if it fired.
/datum/bot_brain/proc/try_taser(mob/living/carbon/human/S)
	if(!has_clear_shot(S))
		return FALSE
	var/obj/item/gun/energy/G = ready_nonlethal_gun()
	if(!G)
		return FALSE
	// Into a free hand if there is one (ready_in_hand(), bot_human.dm): emptying both hands for it put a confiscated energy sword in the
	// other hand on the floor, 25 to 49 times a batch, for anybody to pick up
	if(!ready_in_hand(G) || tank_in_the_line(G, S))
		return FALSE
	owner.a_intent = INTENT_HELP
	owner.face_atom(S)
	owner.changeNext_move(CLICK_CD_RANGE)
	next_taser_time = world.time + shot_interval(G) //foundation/gunfight.dm: at a player's pace, not once a decision
	bot_log(src, "firing [G] at [S] (dist [get_dist(owner, S)])")
	INVOKE_ASYNC(G, TYPE_PROC_REF(/obj/item/gun, afterattack), S, owner, FALSE, null)
	keep_firing_on(S, "taser")
	return TRUE

// Baton on help intent stuns without doing brute damage (baton/attack(), stunbaton.dm) -
// exactly the "use your stun weapons, minimal force" the guide asks for. Falls back to a
// disarm shove with bare hands if there's no charged baton.
/datum/bot_brain/proc/melee_subdue(mob/living/carbon/human/S)
	// Somebody dangerous on their feet: the flash first, which an energy sword doesn't block and puts them down for long enough to cuff
	if(bot_too_dangerous(S) && !is_subdued(S) && S.get_eye_protection() <= 0 && try_flash(S)) //bot_playstyles.dm
		return
	// A wall flasher whose button's in reach, with them in its range: it takes the fight out of anybody without eye protection
	if(!is_subdued(S) && S.get_eye_protection() <= 0 && try_wall_flasher(S)) //goals/brig_order.dm
		return
	var/obj/item/melee/baton/B = find_usable_baton()
	owner.changeNext_move(CLICK_CD_MELEE)
	if(B)
		if(!B.status)
			toggle_in_hand(B)
		owner.a_intent = INTENT_HELP
		bot_log(src, "stunning [S] with [B]")
		use_item_on(B, S)
		return
	free_hand_for(null)
	owner.a_intent = INTENT_DISARM
	bot_log(src, "no charged baton - shoving [S]")
	owner.UnarmedAttack(S, TRUE)
	owner.a_intent = INTENT_HELP

/// A pair of handcuffs it's carrying that haven't been used up (a used zipties are no good), or null.
/datum/bot_brain/proc/find_restraints()
	for(var/obj/item/restraints/handcuffs/H in owner.GetAllContents())
		if(istype(H, /obj/item/restraints/handcuffs/cable/zipties/used))
			continue
		return H
	return null

// Runs async (INVOKE_ASYNC from handle_arrest()) - handcuffs/attack() (handcuffs.dm)
// blocks for a 3 second do_mob() channel, which process() mustn't sleep through.
/datum/bot_brain/proc/attempt_cuff(mob/living/carbon/human/S, was_subdued)
	var/obj/item/restraints/handcuffs/cuffs = find_restraints()
	if(!cuffs)
		bot_log(src, "no restraints left to cuff [S] with")
		bot_say(owner, ":s I'm out of cuffs, need backup at [get_area_name(owner, TRUE)]!")
		arrest_busy = FALSE
		next_security_restock_time = 0
		end_arrest("no restraints")
		return
	owner.a_intent = INTENT_HELP
	bot_log(src, "cuffing [S]")
	use_item_on(cuffs, S) //yields ~3s
	arrest_busy = FALSE
	if(QDELETED(S) || state != BOT_STATE_ARREST || arrest_suspect != S)
		return
	if(S.handcuffed)
		if(arrest_severity >= BOT_CRIME_MAJOR && !arrest_resisted)
			// High-threat order: stun, cuff, THEN state the crime.
			hail_suspect(S)
		bot_say(owner, ":s [S.name] is in custody for [lowertext(arrest_crime)]. Bringing them to the brig.")
		LAZYOR(my_prisoners, WEAKREF(S)) //goals/security_custody.dm: its to see to, whatever comes up next
		return
	if(!was_subdued && !arrest_resisted)
		arrest_resisted = TRUE
		bot_say(owner, pick("Don't resist!", "Hold still!", "Stop resisting!"))
		bot_log(src, "[S] pulled away from the cuffs - escalating")

// "Don't run around with your disabler or baton out!" - batons go back into the bag
// switched off, guns back onto the suit storage slot they spawn on.
/datum/bot_brain/proc/holster_weapons()
	for(var/obj/item/I in owner.held_items)
		if(istype(I, /obj/item/melee/baton))
			var/obj/item/melee/baton/B = I
			if(B.status)
				toggle_in_hand(B)
			stow_item(B)
		else if(istype(I, /obj/item/gun))
			if(!owner.equip_to_slot_if_possible(I, ITEM_SLOT_SUITSTORE, disable_warning = TRUE))
				stow_item(I)

// ============================================================
// Patrol loop - called from handle_wander() (bot_brain.dm)
// ============================================================

/datum/bot_brain/proc/try_security_round()
	if(!is_security_job())
		return FALSE
	check_finished_sentences()

	// Anyone wanted and in plain sight comes first.
	if(try_spot_wanted())
		return TRUE

	// Start-of-shift gear-up, per the guide: "Go to the Security Office and open a
	// security locker. Get HUD glasses and put them on."
	if(try_gear_up_sec_hud())
		return TRUE

	// Out of cuffs (left them on someone, or never had any) - get another pair before
	// there's a suspect in front of us and nothing to restrain them with.
	if(!find_restraints() && world.time >= next_security_restock_time)
		next_security_restock_time = world.time + 2 MINUTES
		var/datum/bot_goal/acquire_item_type/sub = new()
		sub.item_type = /obj/item/restraints/handcuffs
		// A pair it can walk to by its own doors: the SecTech, a locker, one lying about in the Brig. The nearest as the crow flies was as
		// often the pair on the Bridge's desk, the zipties in the Head of Personnel's office or the pair walled up with a skeleton in
		// maintenance: officers set off for those 127 times in twelve shifts and gave up at the end of the route search, every two
		// minutes, and now and then started on the Captain's Quarters door with a screwdriver to get at them.
		sub.lawful = TRUE
		sub.lawful_tries = 16 //MetaStation has seven pairs behind somebody else's door, and the SecTech can be the furthest of the lot
		if(assign_goal(sub))
			bot_log(src, "out of handcuffs - going to find a pair")
			return TRUE
	return FALSE

/// Anyone this officer knows is wanted, in plain sight: go get them. Also run mid-errand (process(), bot_brain.dm).
/datum/bot_brain/proc/try_spot_wanted()
	var/mob/living/carbon/human/best
	var/best_dist
	for(var/mob/living/carbon/human/H in view(BOT_SEC_VIEW_RANGE, owner))
		if(H == owner || H.stat == DEAD)
			continue
		if(!can_tell_wanted(H))
			continue
		if(is_in_active_cell(H))
			continue
		var/cooldown = LAZYACCESS(failed_brig_targets, H)
		if(cooldown && world.time < cooldown)
			continue
		if(LAZYACCESS(arrest_rests, WEAKREF(H)) > world.time) //given up on for taking too long (begin_arrest())
			continue
		var/d = get_dist(owner, H)
		if(!best || d < best_dist)
			best = H
			best_dist = d
	if(best && begin_arrest(best))
		if(state == BOT_STATE_ARREST)
			bot_say(owner, pick("Freeze, [best.name]!", "[best.name]! Security, don't move!", "Hey! [best.name], stop right there!"))
		return TRUE
	return FALSE

// Whether this bot can tell, on sight, that H is wanted. Crimes it witnessed itself (or
// that another officer called in - GLOB.bot_security_wanted stands in for the radio)
// need no equipment, but reading someone's *Arrest* status off the records at a glance
// is exactly what the sec HUD is for - the same TRAIT_SECURITY_HUD gate examine.dm and
// the HUD's own record hrefs (human.dm) use for players.
/datum/bot_brain/proc/can_tell_wanted(mob/living/carbon/human/H)
	if(bot_get_wanted_entry(H))
		return TRUE
	if(!HAS_TRAIT(owner, TRAIT_SECURITY_HUD))
		return FALSE
	var/datum/data/record/R = bot_find_security_record(H)
	return R && R.fields["criminal"] == "*Arrest*"

/// Whether it has a security HUD on its eyes.
/datum/bot_brain/proc/is_wearing_sec_hud()
	return istype(owner.glasses, /obj/item/clothing/glasses/hud/security)

// Puts on a sec HUD the bot is already carrying (just picked one up, or grabbed one in
// passing), stowing whatever was on its face first rather than dropping it on the floor.
/datum/bot_brain/proc/wear_sec_hud()
	if(is_wearing_sec_hud())
		return TRUE
	var/obj/item/clothing/glasses/hud/security/hud = locate() in owner.GetAllContents()
	if(!hud)
		return FALSE
	var/obj/item/old = owner.glasses
	if(old)
		owner.dropItemToGround(old)
		stow_item(old)
	// equip_to_slot_if_possible() won't pull an item out of a backpack itself -
	// put_in_hands() will (same trick use_item_on() relies on for stowed tools).
	if(!(hud in owner.held_items))
		free_hand_for(hud)
		owner.put_in_hands(hud)
	if(!equip_displacing(hud, ITEM_SLOT_EYES))
		return FALSE
	bot_log(src, "put on [hud]")
	return TRUE

/// Fetches and puts on a security HUD if it hasn't one, at most once every two minutes. TRUE if it's off to get one.
/datum/bot_brain/proc/try_gear_up_sec_hud()
	if(is_wearing_sec_hud() || world.time < next_sec_hud_check_time)
		return FALSE
	next_sec_hud_check_time = world.time + 2 MINUTES //one try every 2 minutes if the fetch fails
	if(wear_sec_hud())
		return FALSE //already had one on us - worn now, nothing to go fetch
	var/datum/bot_goal/acquire_item_type/sec_hud/G = new()
	if(assign_goal(G))
		bot_log(src, "no sec HUD - going to get one from a security locker")
		return TRUE
	return FALSE

// The generic item fetch (goals/acquire_item_type.dm) - nearest loose pair, else the
// nearest locker this bot can actually open that has one (security lockers do, see
// secure_closet/security/PopulateContents()) - plus putting them on once in hand.
/datum/bot_goal/acquire_item_type/sec_hud
	item_type = /obj/item/clothing/glasses/hud/security/sunglasses
	/// A pair it can walk to by its own doors: a locker it may open, or one lying about where it may go. Not the nearest as the crow flies,
	/// which was as often the pair the Warden had taken out of its locker in the Warden's office (Brig Control wants the armory's
	/// access) or one in the Head of Security's: officers set off for those, found no way, gave up, and went again every few seconds
	/// (bm5_after_1: 22 give-ups, 48 game minutes). Sixteen of the nearest are checked, as for handcuffs (try_security_round()).
	lawful = TRUE
	lawful_tries = 16

/// Puts the fetched HUD on and says so.
/datum/bot_goal/acquire_item_type/sec_hud/on_success(datum/bot_brain/bot)
	if(bot.wear_sec_hud())
		bot_say(bot.owner, pick("Much better.", "HUD's on.", "Right, let's see who's been naughty."))

// Sentences started by a bot that have since run out: the timer's already opened the
// door and unlocked the locker itself (door_timer/timer_end(), brigdoors.dm) - all that's
// left is the paperwork, same as a real officer marking the record once someone's served.
/datum/bot_brain/proc/check_finished_sentences()
	for(var/obj/machinery/door_timer/T in GLOB.bot_brig_sentences)
		if(QDELETED(T))
			GLOB.bot_brig_sentences -= T
			continue
		if(T.timing)
			continue
		var/datum/weakref/ref = GLOB.bot_brig_sentences[T]
		GLOB.bot_brig_sentences -= T
		var/datum/weakref/mate_ref = GLOB.bot_brig_cellmates[T]
		GLOB.bot_brig_cellmates -= T
		var/mob/living/carbon/human/mate = mate_ref?.resolve()
		if(mate)
			bot_set_criminal_status(mate, "Discharged")
			bot_note_released(mate, T) //goals/security_custody.dm: walked out, where there's no trapdoor
			bot_log(src, "[mate]'s sentence in [T] finished with their cellmate's - record set to Discharged")
		var/mob/living/carbon/human/P = ref?.resolve()
		if(!P)
			continue
		bot_set_criminal_status(P, "Discharged")
		bot_note_released(P, T)
		bot_say(owner, ":s [P.name][mate ? " and [mate.name]" : ""]'s sentence in [T.name] is up, released.")
		bot_log(src, "[P]'s sentence in [T] finished - record set to Discharged")
	// A cellmate whose first prisoner was taken out early (to Medbay, a trial): released on the timer like anybody
	for(var/obj/machinery/door_timer/T in GLOB.bot_brig_cellmates)
		if(QDELETED(T) || (!T.timing && !GLOB.bot_brig_sentences[T]))
			var/datum/weakref/mate_ref = GLOB.bot_brig_cellmates[T]
			GLOB.bot_brig_cellmates -= T
			var/mob/living/carbon/human/mate = mate_ref?.resolve()
			if(mate && !QDELETED(T))
				bot_set_criminal_status(mate, "Discharged")
				bot_note_released(mate, T)
				bot_log(src, "[mate]'s sentence in [T] finished - record set to Discharged")

/// `gone` is being taken out of cell T before its time (to the Prison Wing): if the other prisoner booked into T is still in there, the cell is
/// theirs now, on GLOB.bot_brig_sentences as its prisoner and the timer put to their own sentence's end, as a Warden resets the timer for
/// whoever's left. Returns them, or null with nobody else serving in there. Taken out first, Marlow Singh's 15 minutes ran on for Ollie
/// Strand's five, and the officer stopped the timer with Ollie inside (Bot Shift ev1204 run6).
/proc/bot_brig_hand_cell_on(obj/machinery/door_timer/T, mob/living/carbon/human/gone)
	if(QDELETED(T))
		return null
	var/datum/weakref/main_ref = GLOB.bot_brig_sentences[T]
	var/datum/weakref/mate_ref = GLOB.bot_brig_cellmates[T]
	var/mob/living/carbon/human/main = main_ref?.resolve()
	var/mob/living/carbon/human/mate = mate_ref?.resolve()
	var/list/inside = bot_get_cell_interior(T)
	var/mob/living/carbon/human/staying
	for(var/mob/living/carbon/human/H in list(main, mate))
		if(H != gone && H.stat != DEAD && (get_turf(H) in inside))
			staying = H
			break
	if(!staying)
		return null
	GLOB.bot_brig_sentences[T] = WEAKREF(staying)
	GLOB.bot_brig_cellmates -= T
	if(T.timing && staying.bot_serving_until)
		if(staying.bot_serving_until > world.time)
			T.set_timer(staying.bot_serving_until - T.activation_time)
		else
			T.set_timer(world.time - T.activation_time) //served already: the timer ends at its next tick, and opens the door
	return staying

// ============================================================
// Calls for help
// ============================================================

/// Whether a security bot would drop what it's doing to answer a call or grab someone wanted: yes for idling and
/// errands (fetching a HUD, restocking cuffs), no mid-fight, mid-arrest, or with a prisoner on the way to the brig.
/datum/bot_brain/proc/can_drop_for_call()
	if(state == BOT_STATE_WANDER)
		return TRUE
	if(state != BOT_STATE_GOAL)
		return FALSE
	return !current_goal?.holds_for_calls && !istype(current_goal, /datum/bot_goal/brig_prisoner) && !istype(current_goal, /datum/bot_goal/respond_to_call)

/// A line heard in person or on the radio (Hear(), bot_brain.dm): if it's somebody other than Security or the AI calling Security
/// or crying for help (bot_line_calls_security()), and fewer than BOT_CALL_RESPONDERS officers are already on their way
/// (bot_responders_to()), this officer drops what it can (can_drop_for_call()) and goes to look (respond_to_call), saying so once
/// on the channel it came over.
/datum/bot_brain/proc/on_heard_security_call(atom/movable/speaker, raw_message, radio_freq)
	// (Used to need the bot idle, so an officer off fetching a sec HUD ignored someone screaming for help.)
	if(!is_security_job() || goal_chain_pending || !can_drop_for_call())
		return
	if(world.time < next_security_call_time)
		return
	var/atom/movable/real_speaker = speaker
	if(istype(speaker, /atom/movable/virtualspeaker))
		var/atom/movable/virtualspeaker/V = speaker
		real_speaker = V.source
	if(istype(real_speaker, /obj/item/electronic_assembly))
		on_heard_circuit_alarm(real_speaker, raw_message, radio_freq) //goals/circuits.dm: a motion alarm calling it in
		return
	if(!isliving(real_speaker) || real_speaker == owner)
		return
	var/mob/living/L = real_speaker
	if(!ishuman(L) && !issilicon(L) && !L.client)
		return //a parrot that's picked up "security!" (Poly) isn't calling anyone
	var/officer_calling = (L.mind?.assigned_role in GLOB.security_positions)
	if(officer_calling && !bot_officer_wants_help(lowertext(raw_message), L)) //foundation/officer_down.dm
		return //another officer's radio chatter isn't a call for help
	// Nor the AI's: it's in its core, and its "Security has been informed" sent the officers there (round-01.12.53). What it reports
	// it sends them to itself (bot_dispatch_security()).
	if(isAI(L))
		return
	var/turf/T = get_turf(L)
	if(!T || T.z != owner.z)
		return
	var/lower_line = lowertext(raw_message)
	if(!officer_calling && !bot_line_calls_security(lower_line, T))
		return
	if(bot_is_tip_off(lower_line)) //"Max, Security's coming for you" (bot_accusations.dm)
		return
	// "Security to Medbay!": there, not to whoever said it (foundation/false_lead.dm)
	var/turf/pointed_at = bot_call_points_to(lower_line, T, gym_run)
	if(pointed_at)
		if(wont_fall_for(L.GetVoice(), radio_freq))
			return
		T = pointed_at
	// Not a call it already knows it has no way to. An officer let into Engineering with no way back out took four calls in a row from in
	// there, gave each up on "no path" and radioed "Responding to a call" after every give-up (Bot Shift night1 run7, Dana Petrov).
	if(cut_off_from(T))
		return
	// Somebody's already going: a couple of officers answer a cry for help, three one that says there's trouble, and the rest carry on with
	// what they're at. In the shift batches play1114b and gen1116f two calls in three took four or more officers off their posts at once,
	// all five or six of them on a third of them.
	if(bot_responders_to(L, src, !!radio_freq, T) >= ((officer_calling || bot_text_has_any(lower_line, GLOB.bot_danger_words)) ? BOT_CALL_RESPONDERS_DANGER : BOT_CALL_RESPONDERS))
		return
	next_security_call_time = world.time + 1 MINUTES
	if(state == BOT_STATE_GOAL)
		abandon_goals_for_arrest()
	var/datum/bot_goal/respond_to_call/G = new()
	G.caller_turf = T
	G.caller_name = L.name
	G.named_place = !!pointed_at
	G.caller_voice = L.GetVoice()
	if(assign_goal(G) && current_goal == G)
		// On the channel it came over, a beat after hearing it, and said once by whoever's first (worth_saying()). It was always ":s", Security's own channel,
		// which the caller couldn't hear unless they were an officer: "security help" on Common got four identical answers nobody but Security could read.
		say_after_typing(radio_freq ? "[bot_radio_prefix(radio_freq)][pointed_at ? "On my way to [get_area_name(T, TRUE)], [L.name]." : "Responding to a call from [L.name] in [get_area_name(T, TRUE)]."]" : "On my way.")

/// Officers other than `me` who are on their way to this person's call just now. With nearer_too (a call on the radio, which every officer
/// hears at once), those nearer to them who are free and would go as well: the nearest couple answer, not whoever's first on the list.
/proc/bot_responders_to(mob/living/caller_mob, datum/bot_brain/me, nearer_too = FALSE, atom/trouble_at)
	. = 0
	if(!trouble_at)
		trouble_at = caller_mob
	var/my_dist = get_dist(me.owner, trouble_at)
	for(var/datum/bot_brain/B as anything in GLOB.bot_security_brains)
		if(B == me || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != caller_mob.z)
			continue
		if(B.gym_run && get_area(B.owner) != get_area(caller_mob)) //Bot Gym: the arena's own
			continue
		var/datum/bot_goal/respond_to_call/G = B.current_goal
		if(istype(G) && G.caller_name == caller_mob.name)
			.++
		else if(nearer_too && !B.goal_chain_pending && world.time >= B.next_security_call_time && get_dist(B.owner, trouble_at) < my_dist && B.can_drop_for_call())
			.++

/// "help" as a cry, wherever it is in the line (a line opening with "help" is one too: "Help! Security!", "help maint").
GLOBAL_LIST_INIT(bot_help_cries, list("help me", "help us", "need help", "needs help", "someone help", "somebody help", "anyone help", "anybody help", "send help", "get help"))
/// "help" as an everyday word: "better parts would help", "help yourselves", "I'll come help", "can I help you?".
GLOBAL_LIST_INIT(bot_help_not_cries, list("would help", "will help", "should help", "might help", "can help", "could help", "help yourself", "help yourselves",
	"help you", "help out", "help with", "to help", "i'll help", "ill help", "come help"))
/// Trouble in a call for help that's Security's whoever it was put to ("medic, someone's attacking me").
GLOBAL_LIST_INIT(bot_danger_words, list("attack", "attacked", "attacking", "kill", "killing", "murder", "murderer", "after me", "stabbed", "stabbing",
	"shot", "shooting", "beating", "traitor", "changeling", "griefer", "greytide"))

/// Whether a line said near an officer, or on its radio, is somebody calling Security. Security named is always a call ("sec to
/// medbay": bot_typing.dm types it so too). Otherwise it's a cry for help, and not one put to another trade: round-10.32.13, a doctor
/// radioed "Science, could you upgrade the machines in Medbay Treatment Center? Better parts would help." and all five officers
/// answered it, on the word "help".
/proc/bot_line_calls_security(lower, turf/near)
	// "One sec" and "hang on a sec" are a second, not Security: the HoP's "Sure, one sec." answering a request for an ID sent an officer to it
	lower = bot_without_a_second(lower)
	// Put to the AI or a cyborg, or about bolts, with nobody in danger and no "help" in it: "AI unbolt all security" is the Brig's
	// doors, not a call. Three officers said they were responding to the Captain asking the AI for them (round-20.48.49).
	if(!bot_text_has_any(lower, list("help")) && !bot_text_has_any(lower, GLOB.bot_danger_words) && (bot_silicon_addressed(lower, list("ai", "ais", "borg", "borgs", "cyborg")) || bot_text_has_any(lower, list("unbolt", "unbolted", "bolt", "bolted", "bolts"))))
		return FALSE
	// A question about Security ("security, is the brig empty?", "sec, any updates?", "anyone in security?") is asking, not calling: "Responding to a call from Casey" to it.
	if(findtext(lower, "?") && !bot_text_has_any(lower, list("help")) && !bot_text_has_any(lower, GLOB.bot_danger_words) && bot_text_has_any(lower, list("is the", "are the", "what's", "whats", "who's", "whos", "how's", "hows", "any updates", "any news", "status", "anyone in", "anybody in", "anyone on", "are you there", "you there", "hello")))
		return FALSE
	if(bot_names_security_called(lower))
		return TRUE
	if(!bot_text_has_any(lower, list("help")))
		return FALSE
	if(bot_text_has_any(lower, GLOB.bot_danger_words))
		return TRUE
	var/cry = bot_text_word_at(lower, "help") == 1 || bot_text_has_any(lower, GLOB.bot_help_cries)
	if(!cry && bot_text_has_any(lower, GLOB.bot_help_not_cries))
		return FALSE
	// Put to another trade ("doctor, I need help"): theirs to answer (bot_requests.dm)
	var/datum/bot_request_kind/K = bot_request_kind_of(lower, FALSE, near)
	if(K && length(K.jobs) && !length(K.jobs & GLOB.security_positions))
		return FALSE
	return TRUE

/// Whether a line names Security as who's being called, and not as a place: "on my way to sec office with the mop", "he's in security", "meet at the sec
/// post" ("sec" in about 10 of 1262 calls answered in the shift batches were such lines).
/proc/bot_names_security_called(lower)
	var/static/alnum = "abcdefghijklmnopqrstuvwxyz0123456789"
	// By findtext(), not a regex: a regex Find() loop kept its place between calls with the g flag and never moved on without it (a server hung on it).
	for(var/word in list("security", "shitcurity", "sec"))
		var/at = findtext(lower, word)
		while(at)
			var/end = at + length(word)
			var/before_ch = at > 1 ? copytext(lower, at - 1, at) : ""
			var/after_ch = copytext(lower, end, end + 1)
			at = findtext(lower, word, end)
			if((before_ch && findtext(alnum, before_ch)) || (after_ch && findtext(alnum, after_ch)))
				continue //inside a word: "second", "secure"
			var/before = " [copytext(lower, 1, end - length(word))]"
			var/after = copytext(lower, end, end + 14)
			var/is_place = FALSE
			for(var/lead in list(" to ", " in ", " at ", " from ", " into ", " inside ", " near ", " outside ", " of ", " with "))
				if(copytext(before, -length(lead)) == lead)
					is_place = TRUE
					break
			if(!is_place)
				for(var/noun in list(" office", " post", " checkpoint", " wing", " desk", " lobby", " department", " dept", " hq", " brig", " station", " area", " front", " window"))
					if(copytext(after, 1, length(noun) + 1) == noun)
						is_place = TRUE
						break
			if(!is_place)
				return TRUE
	return FALSE

/// A line with "one sec", "a sec" and "half a sec" taken out of it
/proc/bot_without_a_second(lower)
	var/static/regex/a_second = regex(@"\b(one|a|half a)\s+sec\b", "g")
	return a_second.Replace(lower, "")

/datum/bot_goal/respond_to_call
	var/turf/caller_turf
	var/caller_name

/// The spot to go to: the caller's, but from outside a cell with a sentence running, and the nearest place it may reach when the
/// caller's behind a door its ID doesn't open.
/datum/bot_goal/respond_to_call/resolve_target(datum/bot_brain/bot)
	target = caller_turf
	// A call from inside a cell with time running: answered at its door, from outside. The HoS and an officer who walked in to answer
	// one stood in Cell 1 with the prisoner from then on (the filmed miner's round, 2026-11-30)
	var/obj/machinery/door_timer/cell = bot.active_cell_of(caller_turf)
	if(cell)
		var/list/inside = bot_get_cell_interior(cell)
		var/turf/best
		for(var/turf/open/T in range(4, caller_turf))
			if((T in inside) || is_blocked_turf(T, TRUE) || bot.active_cell_of(T))
				continue
			if(!best || get_dist(T, caller_turf) < get_dist(best, caller_turf))
				best = T
		if(best)
			target = best
	// Nor anywhere it has no business: a call from behind a door it may not open is answered at the nearest spot it may reach
	if(target && !bot.can_walk_lawfully_to(target))
		var/turf/near
		for(var/turf/open/T in range(5, target))
			if(is_blocked_turf(T, TRUE) || bot.active_cell_of(T) || (near && get_dist(T, target) >= get_dist(near, target)))
				continue
			if(bot.can_walk_lawfully_to(T))
				near = T
		if(near)
			target = near

/// A plain walk there; first, for a call from behind a door its card doesn't open with nowhere near the caller it may reach
/// (resolve_target()), to the door to ask to be let in, as an officer does: the AI, then whoever's card opens it (ask_ai_for_door,
/// goals/repair_damage.dm). It was the walk alone, through a door it had nothing to open with (could_force_door(), bot_items.dm), and
/// the walk ended at that door: 94 calls in 12 Bot Shifts (mule3), Medbay's doors the most.
/datum/bot_goal/respond_to_call/get_strategies(datum/bot_brain/bot)
	. = list()
	if(target && !ask_door_step && !bot.can_walk_lawfully_to(target))
		set_door_plan(bot.repair_doorstep(get_turf(target)))
	if(ask_door_step)
		var/datum/bot_strategy/respond_to_call/S = new
		S.steps = steps_in() + S.steps
		. += S
	. += new /datum/bot_strategy/respond_to_call()

/datum/bot_goal/respond_to_call/door_reason()
	return "answer [caller_name]'s call"

/datum/bot_goal/respond_to_call/door_asker()
	return "Security"

/datum/bot_strategy/respond_to_call/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to())

/// Always: there's a walk to try.
/datum/bot_strategy/respond_to_call/is_feasible(datum/bot_brain/bot)
	return TRUE

// Nothing more to do on arrival - once there, try_security_round()/the witness hook
// pick up anyone wanted or anything still going on, same as any other patrol stop.
/datum/bot_goal/respond_to_call/on_success(datum/bot_brain/bot)
	bot_log(bot, "arrived at [caller_name]'s call - looking around")
	bot.next_wander_time = world.time + 100 //linger a bit instead of immediately wandering off
	addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, report_on_call), named_place && caller_voice), 8 SECONDS)

/// A look round, and word to whoever called: they'd want to know.
/datum/bot_brain/proc/report_on_call(named_by)
	if(QDELETED(owner) || owner.stat != CONSCIOUS || state != BOT_STATE_WANDER)
		return
	if(named_by && !something_wrong_here()) //foundation/false_lead.dm
		false_alarm(named_by)
		return
	bot_tally("checked in on a department")
	bot_say(owner, pick(":s Nothing here now, [get_area_name(owner, TRUE)]'s clear.", ";[get_area_name(owner, TRUE)] looks clear from here. Call again if they come back."))

// ============================================================
// Brig
// ============================================================

// The cell behind a brig door: a flood fill from the tile on the door's far side (a cell
// windoor blocks its own dir edge, so its own tile is OUTSIDE the cell - confirmed
// against the Box brig on hippiestation.dmm, where the doors face south into 3x3 cells),
// stopping at walls, windows, grilles and other doors. Cached per timer.
/proc/bot_get_cell_interior(obj/machinery/door_timer/T)
	if(GLOB.bot_brig_cell_interiors[T])
		return GLOB.bot_brig_cell_interiors[T]
	var/obj/machinery/door/window/brigdoor/door = locate() in T.targets
	if(!door)
		return null
	// The atlas's cell (foundation/atlas.dm): the whole space behind the door. Not kept until the atlas is up: the flood below is a guess (30 tiles
	// at most, 4 from the door) a cell bigger than that would be cut short by.
	var/list/interior = atlas_cell_tiles(door)
	var/settled = interior || atlas_doorway_of(door) //the atlas has looked at this door; where it says it's no cell, the guess stands
	if(!interior)
		interior = bot_floor_behind_brigdoor(door)
	if(settled)
		GLOB.bot_brig_cell_interiors[T] = interior
	return interior

/// The floor behind a brig windoor (the flood fill above): a cell's inside for its timer, or a cell with no timer, like Meta's
/// holding cell (bot_in_holding_cell()).
/proc/bot_floor_behind_brigdoor(obj/machinery/door/window/brigdoor/door)
	var/turf/door_turf = get_turf(door)
	var/turf/seed = get_step(door_turf, door.dir)
	var/list/interior = list()
	var/list/queue = list(seed)
	while(queue.len && interior.len < 30)
		var/turf/cur = queue[1]
		queue.Cut(1, 2)
		if(!cur || (cur in interior) || cur == door_turf || cur.density || isspaceturf(cur))
			continue
		if(get_dist(cur, seed) > 4)
			continue
		if(locate(/obj/machinery/door) in cur)
			continue
		if(locate(/obj/structure/window) in cur)
			continue
		if(locate(/obj/structure/grille) in cur)
			continue
		interior += cur
		for(var/d in GLOB.cardinals)
			queue += get_step(cur, d)
	return interior

/// REF(door) -> list of turfs inside, for the doors of cells with no timer (bot_in_holding_cell())
GLOBAL_LIST_EMPTY(bot_holding_cell_interiors)

/// Whether T is inside the brig's holding cell (Meta's: chairs, two flashers, a rack, a brigdoor of the holding type named "Holding
/// Cell" and no timer). The same door type fronts the Armory's racks and Hippie's prisoner chute: only a door with "holding" in its
/// name counts.
/// Nobody strolls into it (is_wanderable_turf()): three Wardens and four officers stood about in it for 29-37 s with no goal on
/// MetaStation (bm5_ev1 runs 2, 4, 6, 10, 12, at (113-116,163)).
/proc/bot_in_holding_cell(turf/T)
	return bot_holding_cell_of(T) ? TRUE : FALSE

/// The holding cell's door if T is inside it, else null (bot_in_holding_cell()).
/proc/bot_holding_cell_of(turf/T)
	for(var/obj/machinery/door/window/brigdoor/door as anything in bot_instances_of(/obj/machinery/door/window/brigdoor/security/holding))
		if(QDELETED(door) || door.z != T.z || !findtext(door.name, "holding"))
			continue
		if(T in bot_holding_interior(door))
			return door
	return null

/// The tiles inside a holding cell's door, worked out once.
/proc/bot_holding_interior(obj/machinery/door/window/brigdoor/door)
	var/list/interior = GLOB.bot_holding_cell_interiors[REF(door)]
	if(!interior)
		interior = atlas_cell_tiles(door) //the atlas's; the guess below is kept only once the atlas has looked at the door
		var/settled = interior || atlas_doorway_of(door)
		if(!interior)
			interior = bot_floor_behind_brigdoor(door)
		if(settled)
			GLOB.bot_holding_cell_interiors[REF(door)] = interior
	return interior

/// Where somebody with no cell to go to waits, cuffed, for one to come free (find_holding_spot(), waiting_in_holding(), park_in_holding):
/// the holding cell, or in a Brig with none (Hippie Station) its processing room, behind Security's own doors. With nowhere at all, a
/// prisoner was left cuffed where they were caught, and an officer walked up every minute and gave up again (the review's open item).
/proc/bot_in_brig_waiting_room(turf/T)
	if(!T)
		return FALSE
	if(bot_in_holding_cell(T))
		return TRUE
	return istype(get_area(T), /area/security/processing)

/// Whether T is inside a brig cell with no sentence running in it, or the holding cell: somewhere nobody strolls into with no
/// reason (is_wanderable_turf()). Cells with a sentence running are active_cell_of()'s. Jordan Blake and Toni Achebe, officers with
/// no goal, stood 22-24 s in empty cells on the Hippie brig (bm5_ev1 runs 1 and 9).
/proc/bot_in_idle_cell(turf/T)
	for(var/obj/machinery/door_timer/D as anything in bot_instances_of(/obj/machinery/door_timer))
		if(D.timing || D.z != T.z)
			continue
		if(T in bot_get_cell_interior(D))
			return TRUE
	return bot_in_holding_cell(T)

/// Security's own places that nobody strolls into with nothing to do (is_wanderable_turf()): an empty cell, the holding cell, and
/// the armory while its shutters are down (bot_in_locked_armory(), goals/warden_armory.dm).
/proc/bot_security_no_stroll(turf/T)
	return bot_in_idle_cell(T) || bot_in_locked_armory(T)

/// The brig locker that goes with this cell's timer (confiscated things go in it, and the timer unlocks it at the end).
/proc/bot_find_cell_locker(obj/machinery/door_timer/T)
	return locate(/obj/structure/closet/secure_closet/brig) in T.targets

/// Whether M is in a cell with a sentence running: a prisoner, or anybody else in there.
/datum/bot_brain/proc/is_in_active_cell(atom/M) // a prisoner, or anything else sitting in the cell
	return active_cell_of(M) ? TRUE : FALSE

/// The timer of the cell M is in, if a sentence is running in it; null otherwise.
/datum/bot_brain/proc/active_cell_of(atom/M)
	var/turf/here = get_turf(M)
	if(!here)
		return null
	for(var/obj/machinery/door_timer/T as anything in bot_instances_of(/obj/machinery/door_timer))
		if(!T.timing || T.z != here.z)
			continue
		var/list/interior = bot_get_cell_interior(T)
		if(interior && (here in interior))
			return T
	return null

/// prisoner: who it's for, who doesn't count as somebody already in there (stood in their own cell after a fight in it, they're
/// arrested again and the cell they're in is the one to use: it used to read as taken).
/datum/bot_brain/proc/find_free_brig_cell(mob/living/prisoner)
	var/obj/machinery/door_timer/best
	var/best_dist
	for(var/obj/machinery/door_timer/T as anything in bot_instances_of(/obj/machinery/door_timer))
		if(T.z != owner.z || T.timing || (T.stat & (NOPOWER|BROKEN)))
			continue
		if(gym_run && get_area(T) != get_area(owner)) //Bot Gym: the arena's own cells, not the one next door
			continue
		var/list/interior = bot_get_cell_interior(T)
		if(!length(interior))
			continue
		var/occupied = FALSE
		for(var/turf/I in interior)
			// The trapdoor's still open from the last release (two minutes on the Hippie map): nobody can stand on it to swap a prisoner
			// to the back. The Warden picked Cell 4 a second after its last prisoner went down it and failed eleven times.
			if(GLOB.bot_open_trapdoors[I])
				occupied = TRUE
				break
			for(var/mob/living/carbon/C in I)
				if(C.stat != DEAD && C != prisoner && C != owner)
					occupied = TRUE
					break
			if(occupied)
				break
		if(occupied)
			continue
		var/d = get_dist(owner, T) // nearest cell, however far - an 80-tile cap here left anyone arrested on the far side of the station cuffed on the floor
		if(!best || d < best_dist)
			best = T
			best_dist = d
	return best || find_cell_to_share(prisoner)

/// No empty cell: one with a single prisoner in it, serving long enough, that a second can go in with, as officers double up when the
/// brig's full. Bot Shifts bm3_setK/L: 224 times an officer with a prisoner found no free cell, 16 waited cuffed over 3 game minutes, up
/// to 10.8, most of them in for Major Vandalism. Nobody in for violence on either side (bot_crime_is_violent()), and not a cell with no
/// room for two.
/proc/bot_in_for_violence(mob/living/carbon/human/H)
	var/datum/bot_wanted/W = bot_get_wanted_entry(H)
	if(W)
		return bot_crime_is_violent(W.crime)
	var/list/rec = bot_describe_record_crimes(H)
	return rec && bot_crime_is_violent(rec[1])

/// No empty cell: one with a single prisoner in it, serving long enough, to put a second in with. Null if the prisoner's in for
/// violence, or nothing fits. See bot_in_for_violence().
/datum/bot_brain/proc/find_cell_to_share(mob/living/prisoner)
	if(bot_in_for_violence(prisoner))
		bot_log_verbose(src, "sharing a cell: [prisoner] is in for violence")
		return null
	var/obj/machinery/door_timer/best
	var/best_left
	for(var/obj/machinery/door_timer/T as anything in bot_instances_of(/obj/machinery/door_timer))
		if(T.z != owner.z || !T.timing || (T.stat & (NOPOWER|BROKEN)) || GLOB.bot_brig_cellmates[T])
			continue
		if(gym_run && get_area(T) != get_area(owner))
			continue
		var/datum/weakref/ref = GLOB.bot_brig_sentences[T]
		var/mob/living/carbon/human/first = ref?.resolve()
		if(!first || first == prisoner || bot_in_for_violence(first) || T.time_left() < 1 MINUTES)
			bot_log_verbose(src, "sharing [T.name]: [first ? (bot_in_for_violence(first) ? "[first] is in for violence" : "[T.time_left() / 10] s left") : "no prisoner of its own on record"]")
			continue
		var/list/interior = bot_get_cell_interior(T)
		var/free_tiles = 0
		var/others = 0
		for(var/turf/I in interior)
			if(GLOB.bot_open_trapdoors[I])
				continue
			var/someone = FALSE
			for(var/mob/living/carbon/C in I)
				if(C.stat != DEAD && C != owner && C != prisoner)
					someone = TRUE
					others++
			if(!someone)
				free_tiles++
		if(others != 1 || !free_tiles)
			bot_log_verbose(src, "sharing [T.name]: [others] in it, [free_tiles] free tile(s)")
			continue
		if(!best || T.time_left() > best_left)
			best = T
			best_left = T.time_left()
	if(best)
		bot_log(src, "no empty cell for [prisoner] - in with the prisoner in [best.name] ([DisplayTimeText(best_left)] left)")
	return best

/// A tile of a cell with nobody on it (but the one being brought in), for a second prisoner (find_cell_to_share()): beside the locker if
/// one of those is free, the cell's processing is done at the locker.
/// Not the tile just inside the door when there's another: the officer stops there with the prisoner a step behind it, on the door's own
/// tile, which is outside the cell (bot_get_cell_interior()), and it can't book them there. Six officers in turn failed "isn't inside
/// Cell 2" with one prisoner (Bot Shift blockers13 run8, Jean Kovac): the locker-side tile they all picked was the one inside the door.
/proc/bot_free_cell_turf(obj/machinery/door_timer/T, mob/living/prisoner)
	var/obj/structure/closet/locker = bot_find_cell_locker(T)
	var/obj/machinery/door/window/brigdoor/door = locate() in T.targets
	var/turf/door_turf = get_turf(door)
	var/turf/fallback
	var/turf/by_the_door
	for(var/turf/I in bot_get_cell_interior(T))
		if(GLOB.bot_open_trapdoors[I] || is_blocked_turf(I, TRUE))
			continue
		var/someone = FALSE
		for(var/mob/living/carbon/C in I)
			if(C.stat != DEAD && C != prisoner)
				someone = TRUE
				break
		if(someone)
			continue
		// Straight in from the door only, not the tiles beside it: those were skipped too, and in a small cell where all of the locker's
		// side is along the door the officer booked the second prisoner from the far corner, nowhere near the locker for their things
		// and the orange (gym "the only cell has a prisoner in it", 2026-12-05).
		if(door_turf && get_dist(I, door_turf) == 1 && (I.x == door_turf.x || I.y == door_turf.y))
			by_the_door = by_the_door || I
			continue
		if(locker && get_dist(I, locker) <= 1)
			return I
		fallback = fallback || I
	return fallback || by_the_door

// The interior tile deepest from the door (preferring one next to the cell locker, where
// confiscated items go) - the bot drags the prisoner there, then swaps places with them
// so the prisoner ends up at the back of the cell and the bot between them and the door.
/proc/bot_pick_deep_cell_turf(obj/machinery/door_timer/T)
	var/list/interior = bot_get_cell_interior(T)
	var/obj/machinery/door/window/brigdoor/door = locate() in T.targets
	var/obj/structure/closet/locker = bot_find_cell_locker(T)
	if(!length(interior) || !door)
		return null
	var/turf/best
	var/best_score
	for(var/turf/I in interior)
		if(bot_turf_is_deadly(I)) //an open trapdoor: the route there never gets planned (bot_pathing_permissive.dm)
			continue
		var/blocked = FALSE
		for(var/atom/movable/AM in I)
			if(AM.density && !ismob(AM))
				blocked = TRUE
				break
		if(blocked)
			continue
		var/score = get_dist(I, door) * 10
		if(locker && get_dist(I, locker) <= 1)
			score += 5
		if(!best || score > best_score)
			best = I
			best_score = score
	return best

/// A cuffed prisoner and an officer to take them in: refuses (see arrest_refusal_note) for one already tried a moment ago, in
/// somebody's hands, in air it can't go into, or with no ID (hand_over_prisoner()); lets them go with the evacuation shuttle
/// called; takes somebody who needs a doctor to Medbay or the Brig's care first (security_medevac.dm); otherwise starts the
/// brig_prisoner goal. TRUE if it's on its way with them.
/datum/bot_brain/proc/start_brig_escort(mob/living/carbon/human/H)
	forget_gone_prisoners()
	var/cooldown = LAZYACCESS(failed_brig_targets, H)
	if(cooldown && world.time < cooldown)
		arrest_refusal_note = "tried to take them in a moment ago and it didn't work"
		return FALSE
	if(world.time < bot_escort_rest_until(H)) //goals/security_custody.dm: other officers' walks with them failed too
		arrest_refusal_note = "[bot_escort_failures_with(H)] walks with them have failed in a row, so they're left a while"
		return FALSE
	if(prisoner_in_lawful_hands(H)) //the Captain, a head or another officer walking them off (bot_law.dm)
		bot_log(src, "leaving [H] to [H.pulledby], who has them")
		LAZYSET(failed_brig_targets, H, world.time + 30 SECONDS)
		arrest_refusal_note = "[H.pulledby] has them"
		return FALSE
	if(waiting_in_holding(H)) //left in the holding cell till a cell's free (goals/security_custody.dm)
		arrest_refusal_note = "they're in the holding cell until there's a cell for them"
		return FALSE
	if(get_dist(owner, H) > 1 && !can_walk_lawfully_to(H)) //cuffed behind a door this card doesn't open (goals/security_custody.dm)
		return no_way_to_prisoner(H)
	// With the shuttle on its way there's no sentence left to serve. Locking somebody up now only leaves them behind: an officer brigged a
	// man as another stopped that cell's timer, the door was caught half shut, and he was still in there when the shuttle left.
	var/datum/bot_wanted/W = bot_get_wanted_entry(H)
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(E && (E.mode == SHUTTLE_CALL || E.mode == SHUTTLE_DOCKED) && (!W || W.severity < BOT_CRIME_MURDER))
		H.uncuff()
		bot_clear_wanted(H)
		bot_set_criminal_status(H, "Discharged")
		bot_say(owner, "[H.name], get to the shuttle. You can explain yourself at CentCom.")
		bot_log(src, "let [H] go for the evacuation")
		return FALSE
	// Wanted only for something they were seen carrying, and searched with nothing on them: let go. The user was arrested for an
	// energy sword they'd got rid of three minutes before, which the HoP was carrying by then. Never somebody in a nanosuit: it's worn, so
	// the search turns up nothing, and an officer let one go that way (2026-11-10).
	if(W?.crime == "Possession of Dangerous Equipment" && H.handcuffed && owner.Adjacent(H) && !bot_carrying_contraband(H) && !bot_in_nanosuit(H))
		human_pause(H)
		if(!QDELETED(H) && owner.Adjacent(H) && !bot_carrying_contraband(H))
			H.uncuff()
			bot_clear_wanted(H)
			bot_set_criminal_status(H, "Discharged")
			bot_say(owner, pick("Alright, you're clean. Next time you find something like that, hand it in to Security.", "Nothing on you. You're free to go - bring anything like that straight to Security next time."))
			bot_log(src, "searched [H], wanted for carrying contraband: nothing on them, let go")
			bot_tally("searched and let go")
			return FALSE
	// Where they lie, the air was too bad to go in for them a moment ago (assign_goal()): left for now, whichever way they'd have been taken.
	// Three officers asked again every time they looked for a cuffed traitor lying in crit in Atmospherics as its air went, 117 times between
	// them, each time first finding nowhere in Security to keep him for a doctor (bugs1112b run3).
	if(refused_for_air(H) && !is_eva_ready())
		arrest_refusal_note = "the air where they are is bad"
		return FALSE
	// Nobody's locked up dying. A cook cuffed at -4 health was dragged to a cell and left: he died there 3 minutes later. Down or pale
	// from losing blood, they're taken to Medbay instead (security_medevac.dm), or failing a way there, Medical is called to them.
	// Not when it's just brought them back from Medbay with nobody coming for them (guard_in_medbay). They're celled and patched up there.
	if(bot_prisoner_needs_medbay(H) && !(LAZYACCESS(medevac_nobody_came, H) > world.time))
		// Somebody dangerous doesn't leave Security: kept in the Brig, and Medical's called there (security_medevac.dm). With no doctor
		// after a while, into the cell regardless, patched up there.
		if(bot_prisoner_dangerous(H))
			var/tried = LAZYACCESS(brig_care_tried, H)
			if((!tried || world.time > tried + 5 MINUTES) && start_brig_care(H))
				return TRUE
			if(!has_brig_access()) //goals/security_custody.dm: no ID, no cell and no timer
				return hand_over_prisoner(H, "no ID")
			var/datum/bot_goal/brig_prisoner/cell_anyway = new()
			cell_anyway.prisoner = H
			return assign_goal(cell_anyway)
		// On their feet: processed in the cell first, into orange and patched, then to Medbay in cuffs (security_medevac.dm). The user's
		// ruling (2026-11-05): "ensure they are always wearing prison outfits, never their regular clothes".
		if(H.stat == CONSCIOUS && H.health > 0 && !istype(H.w_uniform, /obj/item/clothing/under/rank/prisoner))
			if(!has_brig_access())
				return hand_over_prisoner(H, "no ID")
			var/datum/bot_goal/brig_prisoner/first = new()
			first.prisoner = H
			first.then_medbay = TRUE
			if(assign_goal(first))
				return TRUE
		if(start_medevac(H))
			return TRUE
		if(!bot_in_medbay(H))
			bot_say(owner, ";Medical, [H.name] is in cuffs and needs a doctor, [get_area_name(H, TRUE)].")
			LAZYSET(failed_brig_targets, H, world.time + 1 MINUTES)
		arrest_refusal_note = "they need a doctor and there's no way to Medbay"
		return FALSE
	if(!has_brig_access())
		return hand_over_prisoner(H, "no ID")
	var/datum/bot_goal/brig_prisoner/G = new()
	G.prisoner = H
	if(assign_goal(G))
		return TRUE
	arrest_refusal_note = "no way to start taking them in (goal refused: [G.target ? "target [G.target]" : "no target found"])"
	return FALSE

/datum/bot_goal/brig_prisoner
	exclusive = TRUE //two officers once took the same prisoner to two different cells
	var/mob/living/carbon/human/prisoner
	var/obj/machinery/door_timer/cell_timer
	var/turf/deep_turf
	/// On their way to the Prison Wing rather than a cell (bot_law.dm), and the locker for what they own.
	var/for_life = FALSE
	var/obj/structure/closet/secure_closet/brig/prison_locker
	/// Processed into orange in the cell, then on to Medbay in their cuffs rather than left there (security_medevac.dm)
	var/then_medbay = FALSE
	/// No cell and none to be had for them: let off with a warning instead, for this (goals/security_custody.dm)
	var/let_off_for
	/// Lost its card on the way in: the prisoner's left cuffed in the cell, and once it's out of it somebody with a card is asked to take over
	var/handing_over = FALSE
	/// Every cell's taken: the prisoner's left in their cuffs in the holding cell (deep_turf is the tile) until one comes free
	/// (goals/security_custody.dm waiting_in_holding())
	var/holding_cell = FALSE
	/// A walk with them that has come to nothing twice already: they're put down with the baton before the next try, as a person does with
	/// somebody who keeps pulling free (goals/security_custody.dm note_escort_failed())
	var/stun_first = FALSE

/// Picks where they go: the Prison Wing for a permabrig ruling, otherwise a free cell (or one to share) and the tile in it to
/// take them to. No cell and the charge small enough: a warning and the cuffs off (let_off). No target set means the goal can't
/// start.
/datum/bot_goal/brig_prisoner/resolve_target(datum/bot_brain/bot)
	if(QDELETED(prisoner) || prisoner.stat == DEAD || !prisoner.handcuffed)
		return
	if(bot.prisoner_in_lawful_hands(prisoner)) //taken over by the Captain, a head or another officer: theirs now (bot_law.dm)
		return
	var/list/failed = LAZYACCESS(bot.escort_failed, REF(prisoner))
	stun_first = (failed && failed[1] >= BOT_ESCORT_STUN_AFTER && world.time < failed[2] + BOT_ESCORT_MEMORY) || bot_escort_failures_with(prisoner) >= BOT_ESCORT_STUN_AFTER
	var/datum/bot_case/case = bot_case_of(prisoner)
	if(case?.verdict == BOT_VERDICT_PERMABRIG)
		deep_turf = bot_prison_spot()
		if(deep_turf)
			for_life = TRUE
			prison_locker = bot_prison_locker(deep_turf)
			target = prisoner
			return
	var/obj/machinery/door_timer/T = bot.find_free_brig_cell(prisoner)
	// A cell that's come free is for whoever's first in line, if somebody's still being seen to for it (goals/security_custody.dm)
	var/mob/living/carbon/human/ahead = T ? bot_next_for_a_cell(T) : null
	if(ahead && ahead != prisoner)
		bot_log(bot, "[T.name] is free, but [ahead] has been waiting for one longer, or is held for worse, than [prisoner]")
		T = null
	if(!T)
		var/waited = bot_cell_wait_start(prisoner)
		var/datum/bot_wanted/W = bot_get_wanted_entry(prisoner)
		// Nowhere to put somebody who's no danger to anybody, and they've waited: a warning and the cuffs off
		if(!ahead && W && bot.lets_off_for_room(prisoner, waited))
			let_off_for = W.crime
			target = prisoner
			return
		// The Brig has a holding cell (Meta's): somebody with nowhere to go waits in it, cuffed, rather than on a hallway floor with an officer
		// walking up to them every minute and giving up again (bm5_ev1 run6: 59 "no free brig cell" lines). Fetched when a cell comes free.
		var/turf/spot = bot_in_brig_waiting_room(get_turf(prisoner)) ? null : bot.find_holding_spot(prisoner)
		if(spot)
			bot_log(bot, "no free brig cell for [prisoner] - to the holding cell till there is one")
			holding_cell = TRUE
			deep_turf = spot
			target = prisoner
			return
		bot_log(bot, "no free brig cell for [prisoner]")
		// it tries again every minute: the channel had this 37 times in three shifts. Once for all of Security: three officers said it
		// in the same second (2026-11-10).
		if(!ahead && world.time >= bot.next_cells_full_shout && world.time >= GLOB.bot_cells_full_shouted)
			bot.next_cells_full_shout = world.time + 5 MINUTES
			GLOB.bot_cells_full_shouted = world.time + 1 MINUTES
			bot_say(bot.owner, ":s All the cells are full, I need somewhere to put [prisoner.name]!")
		LAZYSET(bot.failed_brig_targets, prisoner, world.time + 1 MINUTES)
		return
	if(!bot.can_work_cell(T)) //its card doesn't open that cell's door or timer (goals/security_custody.dm): not into a cell it can't get out of
		bot.hand_over_prisoner(prisoner, "can't work [T.name]'s door")
		return
	bot_cell_wait_end(prisoner)
	var/turf/D = T.timing ? bot_free_cell_turf(T, prisoner) : bot_pick_deep_cell_turf(T) //in with somebody: a tile of the cell nobody's on
	if(!D)
		return
	cell_timer = T
	deep_turf = D
	target = prisoner

/// The warning for a let-off, the Prison Wing for life, or a cell.
/datum/bot_goal/brig_prisoner/get_strategies(datum/bot_brain/bot)
	if(let_off_for)
		return list(new /datum/bot_strategy/let_off(src))
	var/datum/bot_strategy/S = for_life ? new /datum/bot_strategy/take_to_prison(src) : new /datum/bot_strategy/brig_prisoner(src)
	if(bot.skill_at_least(0.35) && get_dist(bot.owner, prisoner) <= 2 && bot.weapon_left_by(prisoner)) //foundation/loose_weapons.dm
		S.steps.Insert(1, new /datum/bot_step/paced/clear_the_scene())
	return list(S)

/// Lets go of the prisoner and writes the failure down: the next try is put off longer each time (note_escort_failed()), and a fourth
/// failure asks another officer to take them in.
/datum/bot_goal/brig_prisoner/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(!QDELETED(prisoner))
		bot_note_escort_gave_up(prisoner) //for the whole of Security: start_brig_escort()
		if(bot.note_escort_failed(prisoner) >= BOT_ESCORT_HAND_OVER_AFTER)
			bot.hand_over_prisoner(prisoner, "keeps getting away from me")

/// Lets go of the prisoner; a prisoner who still needs a doctor goes on to Medbay or the Brig's care in their cuffs
/// (then_medbay).
/datum/bot_goal/brig_prisoner/on_success(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(!QDELETED(prisoner))
		LAZYREMOVE(bot.escort_failed, REF(prisoner))
		bot_escort_failures_clear(prisoner)
	if(then_medbay && !QDELETED(prisoner) && prisoner.stat != DEAD)
		if((bot_prisoner_needs_medbay(prisoner) || bot_bleeding_out(prisoner)) && bot_prisoner_dangerous(prisoner))
			bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_brig_care), prisoner, cell_timer))
		else if(bot_prisoner_needs_medbay(prisoner) || bot_bleeding_out(prisoner))
			bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_medevac), prisoner, cell_timer))
		else
			bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_brig_escort), prisoner))

/datum/bot_strategy/brig_prisoner
	var/datum/bot_goal/brig_prisoner/goal

/datum/bot_strategy/brig_prisoner/New(datum/bot_goal/brig_prisoner/G)
	. = ..()
	goal = G
	var/datum/bot_step/move_to/to_cell = new()
	to_cell.step_target = G.deep_turf
	// Somebody who has pulled free before is put down before they're taken anywhere: the baton, and then the grab
	var/list/to_prisoner = G.stun_first ? list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/subdue_to_drag(G)) : list(new /datum/bot_step/move_to())
	if(G.holding_cell) //no cell: to the holding cell and left there
		steps = to_prisoner + list(new /datum/bot_step/grab_patient(), to_cell, new /datum/bot_step/park_in_holding(G))
		return
	var/datum/bot_step/move_to/to_timer = new()
	to_timer.step_target = G.cell_timer
	steps = to_prisoner + list(
		new /datum/bot_step/grab_patient(), //shared with escort_to_sleeper (treat_patient.dm) - it's just "pull the goal's target"
		new /datum/bot_step/move_to/brig_first_aid(G), //security_brig_first_aid.dm: the Brig's kit, for somebody bleeding
		new /datum/bot_step/take_brig_first_aid(G),
		to_cell,
		new /datum/bot_step/process_prisoner(G),
		to_timer,
		new /datum/bot_step/start_sentence(G),
	)
	if(G.then_medbay) //no sentence yet: Medbay next, in their cuffs
		steps -= list(to_timer, steps[length(steps)])

/// Needs a cell (or the holding cell's tile) and a prisoner still about.
/datum/bot_strategy/brig_prisoner/is_feasible(datum/bot_brain/bot)
	return (goal.holding_cell ? goal.deep_turf : (goal.cell_timer && !QDELETED(goal.cell_timer))) && !QDELETED(goal.prisoner)

/// In the holding cell with the prisoner: lets go of them there, in their cuffs, and tells them why.
/datum/bot_step/park_in_holding
	var/datum/bot_goal/brig_prisoner/goal

/datum/bot_step/park_in_holding/New(datum/bot_goal/brig_prisoner/G)
	. = ..()
	goal = G

/datum/bot_step/park_in_holding/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.prisoner
	if(QDELETED(P) || P.stat == DEAD || !bot.owner.Adjacent(P) || !bot_in_brig_waiting_room(get_turf(P)))
		return GOAL_STEP_FAIL //lost them on the way, or they're still in the doorway
	bot.owner.stop_pulling()
	if(bot_in_holding_cell(get_turf(P)))
		bot_say(bot.owner, pick("In here, [P.name]. Sit tight until there's a cell.", "Cells are full, [P.name]. You wait in here.", "Holding cell for now, [P.name]. Somebody'll be back for you."))
	else
		bot_say(bot.owner, pick("Sit there, [P.name]. Cells are full.", "You wait here, [P.name], till there's a cell.", "Cells are full, [P.name]. Somebody'll be back for you."))
	bot_log(bot, "left [P] in [get_area(P)] to wait: no free cell")
	bot_tally("prisoners held for a cell")
	return GOAL_STEP_SUCCESS

// Inside the cell: swap to the back, confiscate, uncuff. Paced one action per timer
// tick (like pickup_tool_from_target's grab_next()) rather than all in one instant.
/datum/bot_step/process_prisoner
	var/datum/bot_goal/brig_prisoner/goal
	var/phase = 0
	/// Times it led the prisoner back through the door after finding them outside (phase 1)
	var/pulled_in = 0
	/// Times it opened the cell's door, shut between it and the prisoner a step off (execute())
	var/opened_between = 0
	/// The tiles it still has to walk to get round a prisoner it can't swap places with (phase 0)
	var/list/walk_round
	var/list/obj/item/to_confiscate

/datum/bot_step/process_prisoner/New(datum/bot_goal/brig_prisoner/G)
	. = ..()
	goal = G

/// The work in the cell, one action a second (schedule()): phase 0 swap places so they're at the back, 1 search them, 2
/// everything but their clothes into the locker and the orange on, 3 patch them up and take the cuffs off (or leave them on for a
/// dangerous one). SUCCESS when the officer can go out to the timer.
/datum/bot_step/process_prisoner/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.prisoner
	if(QDELETED(P) || P.stat == DEAD)
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(P))
		// A step off with the cell's door shut between them: opened (twice at most), and the work goes on, phase 1 leading them back in if
		// they're outside it. Put out on the door's tile, a prisoner had the windoor shut on its own between them (open_and_close()), and the
		// officer gave the walk up as "lost hold", the next walk sixteen seconds on (gym, night 2026-12-06).
		var/obj/machinery/door/window/cell_door = locate() in get_turf(P)
		if(!cell_door)
			cell_door = locate() in get_turf(bot.owner)
		if(cell_door?.density && get_dist(bot.owner, P) == 1 && P.handcuffed && opened_between < 2 && bot.owner.Adjacent(cell_door))
			opened_between++
			bot_log(bot, "[cell_door] has shut between me and [P] - opening it")
			INVOKE_ASYNC(bot, TYPE_PROC_REF(/datum/bot_brain, use_atom), cell_door) //a click, with its pause
			return schedule(bot)
		bot_log(bot, "lost hold of [P] on the way to the cell")
		return GOAL_STEP_FAIL
	var/list/interior = bot_get_cell_interior(goal.cell_timer)
	// Lost its card on the way in (goals/security_custody.dm), or in here with the work started: nothing to book them with. The prisoner
	// stays cuffed where they are, the officer goes out of the cell to the timer, and asks for another officer there: standing in the cell
	// it's the one that counts as occupying it, and a colleague can find no free cell to take the prisoner to. Looked at before the first
	// action only, a card gone after it left the officer at the cell's locked locker, trying it every second for good.
	if(!bot.can_work_cell(goal.cell_timer) && !goal.then_medbay)
		// The cell's door's shut behind it and isn't one it can open: nowhere to go out to. It asks for somebody to take the prisoner
		// over at once, and, shut in, for the door to be opened (the shut-in path, bot_requests.dm: other officers answer it).
		if(bot.locked_in_cell(goal.cell_timer))
			bot_log(bot, "no ID, and [goal.cell_timer.name]'s door is shut on me - asking to be let out")
			bot.hand_over_prisoner(P, "no ID")
			bot.next_shut_in_look = 0
			bot.next_let_out_call = 0
			bot.shut_in_checked_at = -1000
			return GOAL_STEP_FAIL
		goal.handing_over = TRUE
		bot_log(bot, "no ID to book [P] with - out of the cell first, then asking for another officer")
		return GOAL_STEP_SUCCESS
	switch(phase)
		if(0)
			// A walk round the prisoner, begun below: the next tile of it.
			if(LAZYLEN(walk_round))
				var/turf/next = walk_round[1]
				walk_round.Cut(1, 2)
				if(!is_blocked_turf(next, TRUE))
					bot.owner.Move(next, get_dir(bot.owner, next))
				if(!length(walk_round))
					phase = 1
				return schedule(bot)
			// Swap so the prisoner is deepest in the cell. Restrained mobs swap
			// with a help-intent mob (living/MobBump()) - the same thing that
			// happens when a player walks into someone they're escorting.
			bot.owner.a_intent = INTENT_HELP
			var/turf/theirs = get_turf(P)
			if(P.handcuffed && (theirs in interior) && get_turf(bot.owner) == goal.deep_turf)
				// Only a step that really swaps (swaps_past_prisoner(), bot_items.dm). One living.dm MobBump() turns down - somebody with the
				// "Physically Obstructive" quirk, or a prisoner somebody else has hold of - isn't walked into: the bump shoves them back one
				// tile instead, out of the cell's door, and the officer follows into the tile it left. fin1205c run3, Hippie Station: Wren
				// Gallagher stood on the door's tile outside when the officer came to book her, "isn't inside Cell 2 - can't process them
				// there", and six officers took her up in turn with the same result, 22 of those lines in the batch.
				if(bot.swaps_past_prisoner(P, theirs))
					bot.owner.stop_pulling()
					bot.owner.Move(theirs, get_dir(bot.owner, theirs))
				else
					// Led round them instead, as a person does: a step aside along the back wall with the prisoner still in hand, so they
					// follow into the deep tile, then round to where the swap would have left the officer, by the door and the locker. The
					// prisoner stays on the deep tile, and the officer's way out past them is clear. Booked where they stand if the cell
					// has no room for it.
					var/turf/aside
					for(var/direction in GLOB.cardinals)
						var/turf/candidate = get_step(bot.owner, direction)
						if(candidate != theirs && (candidate in interior) && !candidate.density && !is_blocked_turf(candidate, TRUE))
							aside = candidate
							break
					var/turf/back = aside ? get_step(aside, get_dir(goal.deep_turf, theirs)) : null
					if(aside && back && (back in interior) && !back.density && !is_blocked_turf(back, TRUE) && bot.owner.pulling == P)
						bot_log(bot, "can't swap places with [P] - leading them round to the back of the cell")
						bot.owner.Move(aside, get_dir(bot.owner, aside))
						bot.owner.stop_pulling()
						walk_round = list(back, theirs)
						return schedule(bot)
					bot_log(bot, "can't swap places with [P] - booking them where they stand")
			bot.owner.stop_pulling()
			phase = 1
			return schedule(bot)
		if(1)
			if(!(get_turf(P) in interior))
				// Out of the door's tile somehow (shoved, or a swap that went wrong): taken by the arm and led back in, a step. Twice at most.
				var/turf/inward = get_step(bot.owner, get_dir(P, bot.owner)) //the tile past the officer, away from them
				if(pulled_in < 2 && P.handcuffed && (get_turf(bot.owner) in interior) && (inward in interior) && !inward.density && !is_blocked_turf(inward, TRUE))
					pulled_in++
					bot_log(bot, "[P] is outside [goal.cell_timer.name]'s door - leading them back in")
					bot.owner.a_intent = INTENT_GRAB
					bot.owner.start_pulling(P)
					bot.owner.Move(inward, get_dir(bot.owner, inward))
					return schedule(bot)
				bot_log(bot, "[P] isn't inside [goal.cell_timer.name] - can't process them there")
				return GOAL_STEP_FAIL
			bot.owner.stop_pulling() //led back in, above: let go before the search, or the walk out to the timer takes them along
			bot.owner.a_intent = INTENT_HELP
			// All of it but their clothes goes in the cell's locker, and comes back when the timer opens it (the user's ruling): what's
			// in their hands, the bag, the belt, the pockets, the ID, the headset, gloves, mask, glasses, hat and suit, and what a search
			// turns up hidden on them. Weapons only, it used to be: a prisoner kept their tools, their radio and whatever was in their bag.
			to_confiscate = bot.everything_but_clothes(P) //bot_law.dm
			bot.search_prisoner(P, src) //bot_law.dm
			phase = 2
			return schedule(bot)
		if(2)
			var/obj/structure/closet/locker = bot_find_cell_locker(goal.cell_timer)
			if(to_confiscate.len)
				var/obj/item/I = to_confiscate[1]
				to_confiscate.Cut(1, 2)
				if(!QDELETED(I) && (I in P.GetAllContents()))
					var/turf/drop = (locker && bot.owner.Adjacent(locker)) ? get_turf(locker) : get_turf(bot.owner)
					if(bot_take_from_hiding(P, I, drop)) //bot_law.dm: out of the butt, and the like
						P.visible_message("<span class='warning'>[bot.owner] pulls [I] out of [P]'s hiding place.</span>")
						bot_log(bot, "found [I] hidden on [P]")
						bot_tally("hidden things found")
					else if(istype(I, /obj/item/disk/nuclear) && P.transferItemToLoc(I, get_turf(bot.owner)))
						bot.owner.put_in_hands(I)
						bot.put_away(I)
						bot_log(bot, "took [I] off [P]")
					else
						var/slot = bot_slot_holding(P, I) //goals/released_prisoner.dm: theirs to take back when they're let out
						if(P.transferItemToLoc(I, drop))
							P.visible_message("<span class='warning'>[bot.owner] confiscates [I] from [P].</span>")
							bot_log(bot, "confiscated [I] from [P]")
							bot_note_confiscated(P, I, slot, locker)
				return schedule(bot)
			// Into orange, out of the locker: the brig lockers keep a prisoner's jumpsuit and shoes. Brig lockers start the round
			// locked (secure closets), hence the unlock.
			if(locker && !locker.opened && bot.owner.Adjacent(locker))
				if(locker.locked)
					locker.togglelock(bot.owner, TRUE)
				locker.open(bot.owner)
				if(locker.opened)
					return schedule(bot)
				// Locked to its card, or stuck: their things stay on the floor by it, and they stay in their own clothes. It was tried again
				// every second for good.
				bot_log(bot, "can't open [locker] - [P]'s things stay on the floor")
				phase = 3
				return schedule(bot)
			if(locker?.opened && bot.owner.Adjacent(locker) && bot.dress_in_orange(P, get_turf(locker))) //bot_law.dm, a piece a go
				return schedule(bot)
			// Close the locker over whatever got dropped on its tile - door_timer's timer_start() locks it (brigdoors.dm) until the
			// sentence is up.
			if(locker && locker.opened && bot.owner.Adjacent(locker))
				locker.close(bot.owner)
			phase = 3
			return schedule(bot)
		if(3)
			// Bleeding: patched up before they're left (security_brig_first_aid.dm)
			if(bot.patch_up_prisoner(P, src))
				return schedule(bot)
			var/obj/item/restraints/handcuffs/cuffs = P.handcuffed
			// Still bleeding with nothing to patch them with: not left in a cell no doctor's ID opens. Off to a doctor in their cuffs
			// instead, or kept by Security's front door for one if they're dangerous (brig_prisoner on_success(), security_medevac.dm).
			// Not again for one who's been kept there for a doctor already and none came (brig_care_wait): fin1205c run3, 08:48:48 to
			// 08:49:07, Jamie Novak took the bleeding traitor Perry Nakata to the front door, waited, took them to the cell, found it had nothing
			// to patch them with, and took them back to the door, five times over about six game minutes, until a doctor happened by.
			var/care_tried = LAZYACCESS(bot.brig_care_tried, P)
			var/waited_for_doctor = care_tried && world.time < care_tried + 5 MINUTES && bot_prisoner_dangerous(P)
			if(cuffs && told_medical && !goal.then_medbay && !waited_for_doctor && bot_bleeding_out(P))
				bot_log(bot, "[P] is still bleeding and I've nothing to patch them with - to a doctor in the cuffs, no sentence yet")
				goal.then_medbay = TRUE
			if(cuffs && goal.then_medbay)
				phase = 0
				return GOAL_STEP_SUCCESS //to Medbay in them
			// Went for the officer the last time the cuffs came off: they stay on (goals/released_prisoner.dm)
			// A confirmed antagonist stays cuffed too: a wizard cuffed for attempted murder was uncuffed in its cell two seconds later
			// (live round n0_wizard, 2026-11-10). Capital prisoners are held for the Captain's word (bot_law.dm).
			if(cuffs && (bot_keep_cuffed(P) || bot_is_fair_game(P)))
				if(bot_keep_cuffed(P))
					bot_log(bot, "leaving [P] cuffed - they went for the officer the last time they were uncuffed")
					bot_say(bot.owner, pick("You're keeping those on.", "Cuffs stay on. You had your chance.", "Not after last time. They stay on."))
				else
					var/datum/bot_wanted/W = bot_get_wanted_entry(P)
					bot_log(bot, "leaving [P] cuffed - wanted for [W ? W.crime : "something serious"]")
					bot_say(bot.owner, pick("Those stay on.", "You're not going anywhere.", "Cuffs stay on."))
				phase = 0
				return GOAL_STEP_SUCCESS
			// "Uncuff the prisoner, leaving them to buckle cuffed is considered poor
			// form" - and the bot needs its cuffs back for the next arrest anyway.
			if(cuffs)
				bot_note_uncuffed_in_cell(P)
				P.uncuff()
				P.visible_message("<span class='notice'>[bot.owner] removes [P]'s restraints.</span>")
				if(!QDELETED(cuffs) && isturf(cuffs.loc) && !istype(cuffs, /obj/item/restraints/handcuffs/cable/zipties/used))
					bot.try_pickup_target(cuffs)
				bot_log(bot, "uncuffed [P]")
			phase = 0
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// Waits a second, then carries on (continue_processing()): the work in the cell is a person's pace, not one instant. PENDING for
/// the goal.
/datum/bot_step/process_prisoner/proc/schedule(datum/bot_brain/bot)
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	addtimer(CALLBACK(src, PROC_REF(continue_processing), bot), 10)
	return GOAL_STEP_PENDING

/// The timer's callback: carries on only if this step's still the one the goal is on.
/datum/bot_step/process_prisoner/proc/continue_processing(datum/bot_brain/bot)
	if(QDELETED(bot) || bot.state != BOT_STATE_GOAL || bot.current_strategy?.steps?[bot.current_step_index] != src)
		return //goal moved on while we were waiting - don't act on stale state
	var/result = execute(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

// At the timer outside the cell. Mirrors door_timer/ui_act()'s "preset"+"start" actions
// (brigdoors.dm), including its allowed() access check.
/datum/bot_step/start_sentence
	var/datum/bot_goal/brig_prisoner/goal

/datum/bot_step/start_sentence/New(datum/bot_goal/brig_prisoner/G)
	. = ..()
	goal = G

/// At the timer outside the cell: sets the time and starts it the way door_timer's ui_act() does (a longer one if there's
/// somebody in with them already), puts "Incarcerated" on their record and off the wanted list, and says so on the radio. FAIL if
/// the prisoner got out behind it or the officer has no access to the timer.
/datum/bot_step/start_sentence/execute(datum/bot_brain/bot)
	var/obj/machinery/door_timer/T = goal.cell_timer
	var/mob/living/carbon/human/P = goal.prisoner
	if(goal.then_medbay)
		return GOAL_STEP_SUCCESS //decided in the cell: a doctor first, the sentence after
	if(goal.handing_over)
		if(!QDELETED(P))
			bot.hand_over_prisoner(P, "no ID") //out of the cell now: it's the prisoner's alone
		return GOAL_STEP_SUCCESS
	if(QDELETED(T) || QDELETED(P))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(T))
		return GOAL_STEP_FAIL
	if(!T.allowed(bot.owner))
		bot_log(bot, "no access to [T]")
		return GOAL_STEP_FAIL
	if(!(get_turf(P) in bot_get_cell_interior(T)))
		// Walked out behind us before the door shut - still wanted, so the next
		// try_security_round() goes straight back after them.
		bot_log(bot, "[P] slipped out of [T.name] before the door closed")
		bot_say(bot.owner, "Get back in the cell, [P.name]!")
		return GOAL_STEP_FAIL
	var/datum/bot_wanted/W = bot_get_wanted_entry(P)
	var/crime
	var/severity
	if(W)
		crime = W.crime
		severity = W.severity
	else
		var/list/rec = bot_describe_record_crimes(P)
		crime = rec[1]
		severity = rec[2]
	var/sentence = bot_sentence_for(crime, severity)
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	// Booked again out of another cell (went for an officer in it): that one's not theirs any more, and it's handed on to whoever's still in
	// it. Left on the books, its timer ran out while they served in the new one, and set their record to Discharged (Bot Shift ev1204 run3,
	// Alexis Byrne, Cell 2 then Cell 1).
	for(var/obj/machinery/door_timer/other in GLOB.bot_brig_sentences)
		var/datum/weakref/was = GLOB.bot_brig_sentences[other]
		if(other != T && was?.resolve() == P && !bot_brig_hand_cell_on(other, P))
			GLOB.bot_brig_sentences -= other
	for(var/obj/machinery/door_timer/other in GLOB.bot_brig_cellmates)
		var/datum/weakref/was = GLOB.bot_brig_cellmates[other]
		if(other != T && was?.resolve() == P)
			GLOB.bot_brig_cellmates -= other
	if(T.timing && GLOB.bot_brig_sentences[T])
		// In with somebody already serving (find_cell_to_share()): the timer's put up to the longer of the two, never down
		if(sentence > T.time_left())
			T.set_timer(world.time - T.activation_time + sentence)
		for(var/obj/structure/closet/secure_closet/brig/C in T.targets)
			if(!C.opened && !C.broken)
				C.locked = TRUE //unlocked for the orange (process_prisoner), locked again as timer_start() would have
				C.update_icon()
		T.update_icon()
		GLOB.bot_brig_cellmates[T] = WEAKREF(P)
	else
		T.set_timer(sentence)
		T.timer_start()
		T.update_icon()
		GLOB.bot_brig_sentences[T] = WEAKREF(P)
	P.bot_serving_until = world.time + sentence //their own time, if the cell's handed on to them (bot_brig_hand_cell_on())
	bot_set_criminal_status(P, "Incarcerated")
	bot_note_on_record(P, "[station_time_timestamp()]: brigged in [T.name] for [sentence / (1 MINUTES)] min, [crime], by [bot.owner.real_name].")
	bot_clear_wanted(P)
	if(P.bot_brain)
		P.bot_brain.last_charge = crime //what it says it's in for (bot_asks.dm)
	bot_log(bot, "sentenced [P] to [sentence / (1 MINUTES)] minute\s in [T.name] for [crime]")
	bot_say(bot.owner, ":s [P.name] brigged in [T.name] for [sentence / (1 MINUTES)] minute\s, charge: [bot_charge_line(crime)].")
	if(severity >= BOT_CRIME_MURDER)
		bot_open_case(P, crime, T, bot) //bot_law.dm
	return GOAL_STEP_SUCCESS



// ============================================================
// Victims calling it in
// ============================================================

/// Attacked by H: radio it in, the way a crewmember being beaten yells for security. Names them if their face can
/// be seen (so the officers who hear it know who to grab on sight - GLOB.bot_security_wanted), otherwise just
/// where. Nothing if this bot started the fight. Officers respond through on_heard_security_call() - no radio,
/// no response.
/datum/bot_brain/proc/bot_call_security(mob/living/carbon/human/H, what_done, atom/object)
	if(is_security_job() || world.time < next_assault_report_time || QDELETED(H))
		return
	// Somebody Security's after has nothing to report: whoever's hitting them is doing Security's job. A traitor in a nanosuit
	// reported a player for assault this way, the crime went on the player's record though the traitor's radio call came out
	// as a threat, and every officer who saw the player went for them while the traitor stood beside them.
	if(gone_loud() || bot_is_wanted(owner))
		return
	// In Security's hands, an officer's stun or flash is the arrest, not an assault: wanted goes off the record once the sentence
	// starts, so a prisoner who went for the Warden as the cuffs came off, got flashed, and then called the Warden in for it had the HoS
	// arrest her and put her in the same cell (bm5_ev1 run6, Corey Ishikawa and Sasha Brennan).
	if(bot_is_officer(H) && !officer_out_of_line(H, what_done) && (owner.handcuffed || bot_serving_sentence(owner) || bot_just_released(owner)))
		return
	var/we_started = GLOB.bot_recent_aggression["[REF(owner)]>[REF(H)]"]
	var/they_started = GLOB.bot_recent_aggression["[REF(H)]>[REF(owner)]"]
	if(we_started && world.time - we_started <= BOT_SELF_DEFENSE_WINDOW && (!they_started || we_started < they_started))
		return
	next_assault_report_time = world.time + 1 MINUTES
	var/where = get_area_name(owner, TRUE)
	var/who = H.name // their visible name - "Unknown" behind a mask with no ID showing
	var/identified = who && who != "Unknown"
	var/said_at = world.time
	bot_say(owner, identified ? ";Security! [who] is attacking me in [where]!" : ";Help! Someone's attacking me in [where]!")
	if(!identified || !GLOB.bot_security_brains.len)
		return
	// Whoever's on duty takes the report down - a named assault goes on the record like any other, once the call's got out (bot_radio.dm).
	var/list/verdict = bot_classify_crime(H, owner, what_done || "attacked", object)
	var/datum/bot_wanted/existing = bot_get_wanted_entry(H)
	if(!existing || existing.severity < verdict[2])
		var/datum/callback/report = CALLBACK(src, PROC_REF(report_to_security), WEAKREF(H), verdict[1], "[verdict[3]] (reported by the victim)", verdict[2], WEAKREF(owner))
		bot_radio_then(owner, said_at - 10 SECONDS, report, CALLBACK(src, PROC_REF(keep_to_tell), report, "[who] attacked me in [where].", WEAKREF(H)))
		bot_log(src, "reported [verdict[1]] by [H] to security")

#undef BOT_CALL_RESPONDERS
#undef BOT_CALL_RESPONDERS_DANGER
#undef BOT_SEC_VIEW_RANGE
#undef BOT_ARREST_LOST_TIMEOUT
#undef BOT_ARREST_MAX_DURATION
#undef BOT_ARREST_RETRY_REST
#undef BOT_ARREST_NO_PATH_REST
#undef BOT_SELF_DEFENSE_WINDOW
#undef BOT_JUST_RELEASED
