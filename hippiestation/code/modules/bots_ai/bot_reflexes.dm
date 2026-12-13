// Reflexes - what a bot does about somebody's hands on it, short of a blow (those go to on_attacked(), bot_brain.dm).
//
// A griefing player grabbed or shoved bots 27 times in one round and not one of them so much as struggled: an aggressive
// grab counts as incapacitated(), so process() stopped dead, and everything short of a punch was left out of what a bot
// noticed at all. Now:
//
//  - Whatever is holding it, it fights off the way a player does, with the Resist button: a grip, cuffs, legcuffs, a
//    locker somebody shoved it in. Not an officer's grip or cuffs, unless it's on the wrong side of the law.
//  - Everything else that can be done to a person with their hands - shoves, disarms, being stripped or tabled, a needle
//    from somebody who isn't a doctor - makes it angrier with whoever did it. A word first, a shove back next, and past a
//    limit that depends on its temper, a fight. The anger fades if they leave it alone.
//  - Whatever gets knocked out of its hand it picks straight back up.

/// One point of anger wears off in this long.
#define BOT_GRUDGE_FADE (40 SECONDS)
/// Anger at which a bot of middling temper shoves back, and at which it starts a fight (handling_limit()).
#define BOT_GRUDGE_SHOVE 3
#define BOT_GRUDGE_FIGHT 6
/// How long a hand on its arm is put up with before it's shaken off.
#define BOT_GRIP_PATIENCE (4 SECONDS)
/// Cuffed by an officer and then left there: how long before it sees about getting out of them.
#define BOT_CUFFED_PATIENCE (2 MINUTES)
/// How long something knocked out of its hand is worth going back for.
#define BOT_KNOCKED_ITEM_MEMORY (30 SECONDS)

/// Off with boot param bot-reflexes=off: the control runs for gym/scenarios_griefing.dm.
GLOBAL_VAR_INIT(bot_reflexes_off, world.params["bot-reflexes"] == "off")

/// What each kind of handling is worth in anger, by log_combat()'s verb. The first match counts, so the longer verb goes
/// first. Nothing here is a blow: those are bot_violent_combat_verbs (goals/security_patrol.dm). A grab goes by its grip.
GLOBAL_LIST_INIT(bot_handling_verbs, list(
	"attempted to disarm" = 1,
	"disarmed" = 2,
	"pushed over" = 3,
	"pushed" = 2,
	"shoved" = 2,
	"grabbed" = 1,
	"stripped" = 5,
	"places" = 3,
	"attempted to handcuff" = 3,
	"attempted to inject" = 3,
	"injected" = 4,
	"sprayed" = 3,
	"splashed" = 3,
	"fed" = 2,
	"shaken" = 0,
	"CPRed" = 0,
))

GLOBAL_LIST_INIT(bot_shoved_lines, list(
	"Hey, quit it!",
	"Watch it!",
	"Do you mind?",
	"Keep your hands to yourself.",
	"What's your problem?",
	"Oi!",
	"Back off, will you?",
))

GLOBAL_LIST_INIT(bot_grabbed_lines, list(
	"Get off me!",
	"Let go!",
	"Hands off!",
	"Get your hands off me!",
	"Let go of me!",
))

GLOBAL_LIST_INIT(bot_robbed_lines, list(
	"Hey, that's mine!",
	"Give that back!",
	"Thief!",
	"Stop, that's mine!",
))

GLOBAL_LIST_INIT(bot_needled_lines, list(
	"What did you just put in me?!",
	"What was that?!",
	"Get that away from me!",
	"Are you even a doctor?!",
))

GLOBAL_LIST_INIT(bot_poked_lines, list(
	"Yes?",
	"Hm?",
	"What's up?",
	"Can I help you?",
	"Hey.",
	"Need something?",
	"Hm? What's up?",
	"Yeah?",
))

GLOBAL_LIST_INIT(bot_overpoked_lines, list(
	"Stop poking me.",
	"Can I help you with something, or...?",
	"Personal space, please.",
	"Alright, that's enough.",
))

/datum/bot_brain
	/// Weakref to somebody -> how angry with them it was, last time that changed. Read through grudge_with().
	var/list/grudges
	/// Weakref to somebody -> when that was.
	var/list/grudge_times
	/// When it can next press Resist.
	var/next_struggle_time = 0
	/// When the hold it's in began.
	var/held_since = 0
	/// When the cuffs it's in went on, and whether it was an officer who put them there.
	var/cuffed_since = 0
	var/cuffed_lawfully = FALSE
	/// What was just knocked out of its hands, as weakrefs, and when.
	var/list/knocked_away
	var/knocked_away_at = 0
	/// Till when its goal's clicks wait while it goes back for the tank it breathes from (try_recover_knocked_item())
	var/taking_back_until = 0
	/// When somebody last landed a disarm on it, whatever came of it (species.dm)
	var/last_disarmed_at = 0
	/// What was in its hands the last time it could use them, as weakrefs, and whether it's been put down since.
	var/list/hands_were
	var/floored = FALSE
	/// Friendly pokes in a row, for telling somebody to stop.
	var/pokes = 0
	var/last_poked = 0

/// Whether L's job is one of Security's.
/proc/bot_is_officer(mob/living/L)
	return L?.mind?.assigned_role in GLOB.security_positions

/// Up to something right now, that the crew would stop if they saw it.
/datum/bot_brain/proc/up_to_no_good()
	if(world.time < trouble_until || gone_loud()) //goals/robust.dm
		return TRUE
	for(var/datum/bot_goal/goal in list(current_goal, suspended_goal))
		if(istype(goal, /datum/bot_goal/tide) || istype(goal, /datum/bot_goal/traitor_kill))
			return TRUE
	return FALSE

/// Takes on security rather than going quietly: a traitor, or somebody in the middle of a riot.
/datum/bot_brain/proc/resists_arrest()
	//operatives, wizards and cultists weren't here: five operatives with submachine guns stood still for Security's tasers and cuffs
	return greytider || is_changeling || op_team || bot_wizard || bot_cultist || !!owner.mind?.has_antag_datum(/datum/antagonist/traitor) || !!rev_datum()

/// Whether this bot is the kind that's only ever hands-on for a good reason: bots go at each other all shift, in a doctor's
/// or an officer's way of doing things, and it mustn't start fights over that.
/proc/bot_means_well(mob/living/L)
	var/mob/living/carbon/human/H = L
	return istype(H) && H.bot_brain && !H.bot_brain.up_to_no_good()

// ---------------------------------------------------------------------------------------------
// The Resist button
// ---------------------------------------------------------------------------------------------

/// Pressed from process(), ahead of the incapacitated() check that would otherwise leave a held bot doing nothing at all.
/datum/bot_brain/proc/mind_being_held()
	if(!owner.pulledby)
		held_since = 0
	if(!owner.handcuffed)
		cuffed_since = 0
		cuffed_lawfully = FALSE
	else if(!cuffed_since)
		cuffed_since = world.time
	if(GLOB.bot_reflexes_off || world.time < next_struggle_time)
		return FALSE
	// A wizard held or cuffed jaunts or blinks out before anything else (goals/wizard.dm): it needs no hands. n6_wizard was cuffed five
	// times and only ever struggled.
	if(bot_wizard && (owner.handcuffed || owner.pulledby) && wizard_escape(TRUE))
		next_struggle_time = world.time + 2 SECONDS
		return TRUE
	var/atom/holding = what_holds_me()
	if(!holding || !owner.can_resist())
		return FALSE
	if(istype(current_goal, /datum/bot_goal/locker_ambush) && holding == current_goal.target)
		return FALSE //in there on purpose: the clown's waiting to jump out (goals/clown_pranks.dm)
	next_struggle_time = world.time + CLICK_CD_RESIST + rand(0, 8)
	// What takes real time, a player leaves running: pressing it again would only start over.
	var/obj/item/restraints/cuffs = holding
	var/obj/structure/closet/locker = holding
	if(istype(cuffs))
		next_struggle_time = world.time + cuffs.breakouttime + 20
	else if(istype(locker) && (locker.welded || locker.locked))
		next_struggle_time = world.time + locker.breakout_time + 20
	bot_log(src, "struggling against [holding]")
	bot_tally("struggles")
	telemetry_event("struggle", list("against" = "[holding]"))
	var/obj/O = holding
	if(istype(O) && !istype(O, /obj/structure/closet) && !isitem(O))
		INVOKE_ASYNC(O, TYPE_PROC_REF(/atom, relaymove), owner, pick(GLOB.cardinals)) //a bin or a morgue tray is left the way a player leaves it: by walking
	INVOKE_ASYNC(owner, TYPE_VERB_REF(/mob/living, resist))
	return TRUE

/// The thing it would be pressing Resist against, or null.
/datum/bot_brain/proc/what_holds_me()
	var/mob/living/holder = owner.pulledby
	if(holder && unwelcome_grip(holder))
		return holder
	if(owner.legcuffed)
		return owner.legcuffed
	if(owner.handcuffed && should_slip_cuffs())
		return owner.handcuffed
	if(isobj(owner.loc) && bot_should_leave(owner.loc) && owner.loc != hiding_spot) //apex/survivors.dm: shut in on purpose
		return owner.loc
	return null

/// Whether the hand on it is one to shake off: not a friend's or a doctor's, not an officer's on somebody who's in the wrong, and past BOT_GRIP_PATIENCE (at once for an aggressive grab).
/datum/bot_brain/proc/unwelcome_grip(mob/living/holder)
	if(bot_means_well(holder))
		return FALSE
	if(bot_is_officer(holder) && !resists_arrest())
		return FALSE
	if(holder.grab_state >= GRAB_AGGRESSIVE)
		return TRUE
	if(!held_since)
		held_since = world.time
	// Being helped along when it's hurt, or just a tug on the arm. Nobody stands for it for long.
	if(owner.health < owner.maxHealth * 0.5 && (holder.mind?.assigned_role in GLOB.medical_positions))
		return FALSE
	return world.time >= held_since + BOT_GRIP_PATIENCE

/// Handcuffs. A greytider or a traitor starts on them straight away, and so does anybody put in them by somebody with no
/// right to. An ordinary crewmember waits to be taken to the brig, unless nobody comes.
/datum/bot_brain/proc/should_slip_cuffs()
	if(resists_arrest() || !cuffed_lawfully)
		return TRUE
	return world.time >= cuffed_since + BOT_CUFFED_PATIENCE && !owner.pulledby

/// Whether being inside this is something to get out of. The medical machines are where it was put to get better.
/proc/bot_should_leave(obj/O)
	return !(istype(O, /obj/machinery/sleeper) || istype(O, /obj/machinery/atmospherics/components/unary/cryo_cell) || istype(O, /obj/machinery/clonepod) \
		|| istype(O, /obj/machinery/dna_scannernew) || istype(O, /obj/mecha) || istype(O, /obj/vehicle) || istype(O, /obj/machinery/nanite_chamber))

// ---------------------------------------------------------------------------------------------
// Handling
// ---------------------------------------------------------------------------------------------

/// How much of a grudge to go from one reaction to the next: a short fuse gets there in half the anger, a long one in half as much again.
/datum/bot_brain/proc/handling_limit(points)
	return points * (1.5 - temper)

/// Grudge enough to shove over. bot_conversation.dm asks, for insults.
/datum/bot_brain/proc/shove_limit()
	return handling_limit(BOT_GRUDGE_SHOVE)

/// How angry it is with `who` now: what they've earned, less one point for each BOT_GRUDGE_FADE since.
/datum/bot_brain/proc/grudge_with(mob/living/who)
	var/datum/weakref/ref = WEAKREF(who)
	var/points = LAZYACCESS(grudges, ref)
	if(!points)
		return 0
	return max(0, points - (world.time - grudge_times[ref]) / BOT_GRUDGE_FADE)

/// Sore at them just now: they've been shoving or hitting it. A doctor doesn't go and patch them up (patient_needs_treatment()).
/datum/bot_brain/proc/sore_at(mob/living/who)
	return grudge_with(who) >= BOT_GRUDGE_SHOVE

/// Adds anger at `who` and tells bot_social.dm (grudge_felt()). Returns the new total.
/datum/bot_brain/proc/add_grudge(mob/living/who, points)
	var/now = grudge_with(who) + points
	var/datum/weakref/ref = WEAKREF(who)
	LAZYSET(grudges, ref, now)
	LAZYSET(grudge_times, ref, world.time)
	grudge_felt(who, points) //bot_social.dm: the anger fades, a bit of it stays
	return now

/// Somebody whose needle is medicine: Medical's crew, or a medical cyborg.
/proc/bot_is_medic(mob/living/user)
	if(user?.mind?.assigned_role in GLOB.medical_positions)
		return TRUE
	var/mob/living/silicon/robot/R = user
	return istype(R) && istype(R.module, /obj/item/robot_module/medical)

/// Called from log_combat() (through bot_security_witness_combat(), goals/security_patrol.dm) for anything done to a person that isn't a blow (a shove, a disarm, a grab, a needle, being stripped): finds what it was by its verb
/// (GLOB.bot_handling_verbs) and tells the target's brain (on_handled()). Runs inside the other person's click, so it never sleeps.
/proc/bot_note_handling(mob/living/user, mob/living/carbon/human/target, what_done, atom/object)
	if(!target.bot_brain || !istext(what_done))
		return
	var/lower = lowertext(what_done)
	for(var/handled_verb in GLOB.bot_handling_verbs)
		if(findtext(lower, lowertext(handled_verb)))
			target.bot_brain.on_handled(user, handled_verb, GLOB.bot_handling_verbs[handled_verb], object)
			return

/// What being handled by `user` does to it: anger by what was done, a word or a shove back a moment later (answer_handling()), a fight past the limit. Friendly touches get a hello, an officer's search a protest elsewhere, a doctor's needle none.
/datum/bot_brain/proc/on_handled(mob/living/user, handled_verb, anger, atom/object)
	if(GLOB.bot_reflexes_off || QDELETED(user) || QDELETED(owner) || owner.stat != CONSCIOUS || bot_means_well(user))
		return
	if(istype(user, /mob/living/simple_animal/bot/medbot))
		return //one hurt roboticist took a medibot's needle badly, and went for it
	if(handled_verb == "grabbed")
		if(!held_since)
			held_since = world.time
		switch(user.grab_state)
			if(GRAB_PASSIVE)
				anger = 1
			if(GRAB_AGGRESSIVE)
				anger = 3
			else //round the neck: that stopped being horseplay
				bot_record_aggression(user, owner)
				on_attacked(user, "strangled", object)
				return
	if(!anger)
		addtimer(CALLBACK(src, PROC_REF(answer_touch), WEAKREF(user), handled_verb), rand(5, 12))
		return
	if(bot_is_officer(user) && !resists_arrest())
		return //being searched, moved along or held down by security: on_attacked() has the protesting
	// A doctor's needle in somebody hurt is the doctor doing their job, whatever it looks like to the patient.
	// A medical cyborg's hypospray too: a janitor fighting a traitor took one for an attack, beat the cyborg, and was booked for it (2026-11-10).
	if((handled_verb in list("injected", "attempted to inject", "sprayed", "splashed", "fed")) && owner.health < owner.maxHealth * 0.75 && bot_is_medic(user))
		return
	add_grudge(user, anger)
	addtimer(CALLBACK(src, PROC_REF(answer_handling), WEAKREF(user), handled_verb, object), rand(3, 8))

/// Someone friendly tapped it on the shoulder, or brought it round.
/datum/bot_brain/proc/answer_touch(datum/weakref/who, handled_verb)
	var/mob/living/user = who?.resolve()
	if(!user || QDELETED(owner) || owner.stat != CONSCIOUS || state == BOT_STATE_COMBAT)
		return
	if(handled_verb == "CPRed")
		return
	pokes = world.time < last_poked + 20 SECONDS ? pokes + 1 : 1
	last_poked = world.time
	if(world.time < next_reaction_time)
		return
	next_reaction_time = world.time + 40
	owner.face_atom(user)
	if(pokes >= 4)
		add_grudge(user, 1)
		bot_say(owner, pick(GLOB.bot_overpoked_lines))
	else if(prob(30 + 50 * sociability))
		bot_say(owner, pick(GLOB.bot_poked_lines))

/// A moment later, the way it takes a person a moment: a word, a shove back, or that's enough.
/datum/bot_brain/proc/answer_handling(datum/weakref/who, handled_verb, atom/object)
	var/mob/living/user = who?.resolve()
	if(!user || QDELETED(owner) || owner.stat != CONSCIOUS)
		return
	if(state == BOT_STATE_COMBAT && attacker == user)
		last_hit_by_attacker = world.time //still at it: so's the fight
		return
	var/grudge = grudge_with(user)
	if(grudge >= handling_limit(BOT_GRUDGE_FIGHT))
		had_enough_of(user, handled_verb, object)
		return
	if(grudge >= handling_limit(BOT_GRUDGE_SHOVE) && shove_back(user))
		return
	tell_off(user, handled_verb)

/// A line at them for what they did: shoved, grabbed, robbed or needled.
/datum/bot_brain/proc/tell_off(mob/living/user, handled_verb)
	if(owner.incapacitated(ignore_grab = TRUE) || world.time < next_reaction_time)
		return
	next_reaction_time = world.time + 30
	if(!pursuing_kind)
		owner.face_atom(user)
	var/list/lines = GLOB.bot_shoved_lines
	switch(handled_verb)
		if("grabbed")
			lines = GLOB.bot_grabbed_lines
		if("stripped")
			lines = GLOB.bot_robbed_lines
		if("injected", "attempted to inject", "sprayed", "splashed", "fed")
			lines = GLOB.bot_needled_lines
	bot_say(owner, pick(lines))
	bot_log(src, "telling [user] off ([handled_verb])")
	bot_tally("told off")

/// A disarm-intent click back at them: what they did to it. FALSE if they're out of reach, or it's in no state to.
/datum/bot_brain/proc/shove_back(mob/living/user)
	if(!owner.Adjacent(user) || owner.incapacitated() || owner.next_move > world.time)
		return FALSE
	stop_pursuit_for_a_moment()
	owner.face_atom(user)
	owner.changeNext_move(CLICK_CD_MELEE)
	var/old_intent = owner.a_intent
	owner.a_intent = INTENT_DISARM
	telemetry_clicked(user)
	owner.UnarmedAttack(user, TRUE)
	owner.a_intent = old_intent
	bot_log(src, "shoving [user] back")
	bot_tally("shoves back")
	if(world.time >= next_reaction_time && prob(60))
		next_reaction_time = world.time + 30
		bot_say(owner, pick(GLOB.bot_combat_lines))
	return TRUE

/// A shove isn't worth abandoning a walk for: it's only got to be standing still to do it, and the walk picks itself up.
/datum/bot_brain/proc/stop_pursuit_for_a_moment()
	stand_still_until = max(stand_still_until, world.time + CLICK_CD_MELEE)

/// Past the limit: it's a fight now, and Security's told who started it.
/datum/bot_brain/proc/had_enough_of(mob/living/user, handled_verb, atom/object)
	bot_log(src, "had enough of [user] ([handled_verb])")
	bot_tally("lost their temper")
	bot_record_aggression(user, owner) //they started it, whatever a witness sees next
	if(is_security_job() && ishuman(user) && !bot_is_officer(user))
		file_crime(user, "Assaulting an Officer", "Wouldn't keep their hands off [owner.real_name] in [get_area_name(owner, TRUE)].", BOT_CRIME_MINOR)
	on_attacked(user, handled_verb, object)

// ---------------------------------------------------------------------------------------------
// Things knocked out of its hand
// ---------------------------------------------------------------------------------------------

/// From species/disarm(), when a disarm knocks something out of this bot's hand.
/datum/bot_brain/proc/on_knocked_from_hand(obj/item/I)
	if(GLOB.bot_reflexes_off || !I)
		return
	LAZYADD(knocked_away, WEAKREF(I))
	knocked_away_at = world.time
	// Its own card stops the walk it's on, and the walk waits till it has the card back (taking_back_air()). A miner's jumpsuit burnt off on
	// the way to a ruin and it walked on from its PDA. Shut out of the outpost, it burnt to death in the next ash storm (Bot Shift batch
	// real_b113_drake run1, Sam Delacroix).
	if(own_card_in(I))
		stop_pursuit()

/// Its own ID in I: the card, or the PDA or wallet it's in
/datum/bot_brain/proc/own_card_in(obj/item/I)
	var/obj/item/card/id/C = I?.GetID()
	return C && C.registered_name == owner.real_name

/// Which of what was knocked away to see to next: its own card first, then whatever's nearest. The list's order had it go through what
/// fell one a second, and by the time it got to the PDA the walk it was on had taken it out of reach (Sam Delacroix, above).
/datum/bot_brain/proc/first_to_take_back()
	var/best_score
	for(var/datum/weakref/ref in knocked_away)
		var/obj/item/I = ref.resolve()
		if(!I || !isturf(I.loc))
			return ref //gone, or taken by somebody: seen to straight away
		var/score = get_dist(owner, I) - (own_card_in(I) ? 10 : 0)
		if(!. || score < best_score)
			. = ref
			best_score = score

/// Knocked flat, stunned or out cold drops everything in its hands (living/update_mobility(), fall()). The brain only saw that if one of
/// its once-a-second looks fell inside the stun (process(): incapacitated() -> floored), so a stun between looks, which a busy server
/// or a short knockdown makes common, left a gun on the floor it never thought of again. Now the drop itself says so, and mind_hands()
/// goes through what was in its hands at the next look.
/mob/living/carbon/human/drop_all_held_items()
	// Or knocked off its feet: a knockdown leaves it the use of its hands, but the fall drops what's in them (carbon/fall() ->
	// turf/handle_fall(), a forced fall only, so not a rest it chose). A nanosuit's punch floored a gym bot with a stunprod in hand, and it
	// fought on with its fists, the prod at its feet: 5 of the night's 40 full gyms (night 2026-12-06).
	if(bot_brain && (!(mobility_flags & MOBILITY_USE) || !(mobility_flags & MOBILITY_STAND)))
		bot_brain.floored = TRUE
		// And what it held as it fell: mind_hands()'s list is from its last look, so a gun put in its hand since (drawn for a fight, handed
		// to it) and knocked out before the next look was never on it. On a busy server an officer's first look came after the knockdown,
		// and its gun was left where it fell: the gym's two "gun dropped" scenarios failed in 11 of 13 full gyms (night 2026-12-05).
		for(var/obj/item/I in held_items)
			var/datum/weakref/held = WEAKREF(I)
			if(held)
				LAZYOR(bot_brain.hands_were, held)
				bot_brain.note_air_dropped(I)
	return ..()

/// A slip that sends what's in its hands flying (turf/open/handle_slip()'s force_drop) drops each before the fall does
/mob/living/carbon/human/accident(obj/item/I)
	if(bot_brain && I)
		bot_brain.note_air_dropped(I)
	return ..()

/// The tank it breathes from is about to fall from its hand, out where there's nothing else to breathe: it goes on the knocked-away list now,
/// and the walk it was on stops. Up from a slip, its walk went on before the brain's next look saw the tank on the floor, and it was out of
/// sight by the look after (gym "the tank it breathes from slides off").
/datum/bot_brain/proc/note_air_dropped(obj/item/I)
	if(GLOB.bot_reflexes_off || !istype(I, /obj/item/tank/internals) || !bot_tank_breathable(I) || !(on_lavaland() || !air_is_breathable()))
		return
	var/datum/weakref/ref = WEAKREF(I)
	if(!ref)
		return
	LAZYOR(knocked_away, ref)
	knocked_away_at = world.time
	stop_pursuit()

/// A slime on its head: pulled at until it comes off, which is a click on it with an empty hand (slime attack_hand()). Left alone
/// it eats you, slowly, and you go on about your day until you fall over.
/datum/bot_brain/proc/mind_slime()
	for(var/mob/living/simple_animal/slime/S in owner.buckled_mobs)
		if(owner.next_move > world.time)
			return
		bot_log(src, "wrestling [S] off me")
		owner.changeNext_move(CLICK_CD_MELEE)
		make_hand_free()
		S.attack_hand(owner)
		return

/// Looked at once a tick for what's gone wrong with its hands: the arm that's gone, a slime on its head, a lost thing it must pick back up, a bomb set going; keeps the list of what was in its hands (hands_were) for when it's knocked flat.
/// While it has the use of its hands. Being put on the floor drops whatever's in them, and nothing says so but the state of its hands when it gets up.
/datum/bot_brain/proc/mind_hands()
	if(!owner.has_active_hand())
		use_a_working_hand() //bot_human.dm: an arm lost or hurt past use, and the other one used
	mind_slime()
	mind_fauna() //goals/mining.dm
	if(armed_bomb)
		mind_armed_bomb() //goals/toxins.dm
	if(length(GLOB.bot_ticking_bombs))
		mind_ticking_bombs() //goals/sabotage_bomb.dm
	// Every turret and exosuit is on that list as well, and most rounds nothing else: looked through natively for an assembly here, not by
	// mind_armed_drones()'s typed loop over all of them (and an incapacitated()) every second for every bot.
	if(length(GLOB.hostile_machines) && (locate(/obj/item/electronic_assembly) in GLOB.hostile_machines))
		mind_armed_drones() //goals/circuit_drones.dm
	if(floored)
		floored = FALSE
		if(!GLOB.bot_reflexes_off)
			for(var/datum/weakref/ref in hands_were) //typed: an item mid-delete has no weakref (WEAKREF() of it is null)
				var/obj/item/I = ref.resolve()
				if(I && isturf(I.loc))
					LAZYADD(knocked_away, ref)
					knocked_away_at = world.time
	hands_were = list()
	for(var/obj/item/I in owner.held_items)
		var/datum/weakref/held = WEAKREF(I)
		if(held)
			hands_were += held
	if(knocked_away && gym_scripted && state == BOT_STATE_WANDER)
		try_recover_knocked_item() //otherwise after the reflexes in process(), where walking back for it holds everything else up

/// Goes back for what was knocked out of its hand (for BOT_KNOCKED_ITEM_MEMORY): a step or three for what's worth it, takes it back if it's in reach, and holds a grudge against whoever picked it up.
/datum/bot_brain/proc/try_recover_knocked_item()
	if(!length(knocked_away) || world.time > knocked_away_at + BOT_KNOCKED_ITEM_MEMORY)
		knocked_away = null
		return FALSE
	var/datum/weakref/ref = first_to_take_back()
	if(!ref)
		knocked_away = null
		return FALSE
	var/obj/item/I = ref.resolve()
	if(!I)
		LAZYREMOVE(knocked_away, ref)
		return FALSE
	if(!isturf(I.loc) || LAZYACCESS(left_for_good, ref) > world.time) //put down on purpose and left (goals/limb_replacement.dm set_down_for_good())
		LAZYREMOVE(knocked_away, ref)
		if(isturf(I.loc))
			return FALSE
		var/mob/living/thief = bot_outermost_holder(I)
		if(isliving(thief) && thief != owner && !bot_means_well(thief))
			add_grudge(thief, 3)
			addtimer(CALLBACK(src, PROC_REF(answer_handling), WEAKREF(thief), "stripped"), rand(3, 8))
		return FALSE
	// The meal or the drink it's having, which its step picks back up itself (waits_out_a_fall(), goals/eat_and_drink.dm): left to it. Both
	// went for a candy knocked out of the hand by a shock, and this pickup put it in a pocket between the meal's draw and its bite, so the
	// bite found no candy in hand and the meal was given up with it on the bot (gym "meals: shocked as it bites...", night 2026-12-05)
	var/datum/bot_step/step_now = (current_strategy && current_step_index <= length(current_strategy.steps)) ? current_strategy.steps[current_step_index] : null
	if(step_now?.own_item() == I)
		return FALSE
	// While the click wears off it waits by what's still at its feet, and nothing else starts. A miner whose jumpsuit burnt off put
	// ointment on, and a wander was picked before the click wore off. She walked out of reach of her pick, webbing and PDA, and the
	// outpost's doors stayed shut to her in the storm (Bot Shift batch real_b109_drake run4, Avery Solano).
	if(owner.next_move > world.time)
		return isturf(I.loc) && get_dist(owner, I) <= 1 && worth_going_back_for(I) && world.time >= last_disarmed_at + 5 SECONDS && !foe_by_dropped(I)
	// The tank it breathes from, out where there's nothing else to breathe, is gone back for whatever it's doing. A miner slipped on the ice in
	// a ruin and its oxygen tank went sliding off. It walked on, and suffocated on the empty one on its belt (Bot Shift night1 run11, Rowan Kessler).
	var/lifeline = istype(I, /obj/item/tank/internals) && bot_tank_breathable(I) && (on_lavaland() || !air_is_breathable())
	if(!owner.Adjacent(I))
		// Not walked off for in the middle of a job at its machine (a paced step, or stood by the job's target), out of a fight: the step
		// failed the moment it was left, and the job was given up. A gym engineer whose jumpsuit had burnt away walked off for its fallen ID
		// 0.1 s into a print at the techfab, and the print and the APC it was for were given up (night 2026-12-06). Gone back for once the
		// step's done: it's remembered for BOT_KNOCKED_ITEM_MEMORY.
		if(!lifeline && state == BOT_STATE_GOAL && (istype(step_now, /datum/bot_step/paced) || (current_goal?.target && owner.Adjacent(current_goal.target))))
			return FALSE
		// A weapon or a tool a step or three off goes back in the hand before anything else: an officer knocked flat by a nanosuit got up,
		// went on with the arrest four tiles away, and left his energy gun on the floor where he fell. Anything less, or further, is let be.
		// Off the list if it's left there, or the next thing knocked away never gets looked at. A traitor pushed off the kit its nanosuit
		// had it drop never went back for its ID. Its backpack was ahead of the ID on the list, and a bag wasn't worth the walk (gym "pushed
		// off its kit").
		// Not past something that's after it: the fight or the run first. A miner slipped on the biodome's ice, the tank slid past an undead
		// eskimo, and it tried to step through the eskimo for it every tick until it was beaten to death (Bot Shift batch hood_sweep3 run2, Jean Kovac).
		if(foe_by_dropped(I))
			return FALSE
		var/reach = lifeline ? 6 : 3 //a slip on the ice slides it a way off
		if(get_dist(owner, I) > reach || !worth_going_back_for(I))
			LAZYREMOVE(knocked_away, ref)
			return FALSE
		if(owner.buckled || owner.pulledby || !(I in view(reach, owner)))
			return FALSE
		if(pursuing_kind != "follow" || pursue_target != I)
			// No way to it from here (across a window, behind a door it can't open): left where it fell, not tried again every second
			if(!pursue(I, "follow", force = TRUE) && !pursuing_kind)
				bot_log(src, "can't get to [I] - leaving it")
				LAZYREMOVE(knocked_away, ref)
				return FALSE
			if(lifeline)
				taking_back_until = world.time + 5 SECONDS
		return TRUE
	// While somebody keeps knocking things out of its hand, it only takes back what it could hit them with. A traitor took its spare
	// insulated gloves back off the floor 21 times in three minutes, one disarm after another (batch assess1 run9).
	if(world.time < last_disarmed_at + 5 SECONDS && !could_hit_back_with(I))
		return FALSE
	if(pursue_target == I)
		stop_pursuit()
	LAZYREMOVE(knocked_away, ref)
	bot_log(src, "picking [I] back up")
	bot_tally("picked back up")
	// The walk it was on waits till it has the tank, or its own card. It was walked off again as it bent for it, and left it (gym "the tank
	// it breathes from slides off", "jumpsuit burns off on its way somewhere").
	if(lifeline || own_card_in(I))
		taking_back_until = world.time + 3 SECONDS
		INVOKE_ASYNC(src, PROC_REF(take_back_air), I)
		return TRUE
	INVOKE_ASYNC(src, PROC_REF(take_back), I)
	return TRUE

/// Whether something that's after it stands beside it, or by what it dropped
/datum/bot_brain/proc/foe_by_dropped(obj/item/I)
	if(isliving(attacker) && attacker.stat != DEAD && world.time < last_hit_by_attacker + 10 SECONDS && (owner.Adjacent(attacker) || get_dist(attacker, I) <= 2))
		return TRUE
	for(var/mob/living/simple_animal/hostile/H in range(2, I))
		if(H.stat == CONSCIOUS && H.target == owner)
			return TRUE
	return FALSE

/// take_back() for the tank it breathes from or its own card, and the walk it was on goes on once it has it
/datum/bot_brain/proc/take_back_air(obj/item/I)
	take_back(I)
	taking_back_until = 0

/// Whether the tank it breathes from is on the floor close by, out where there's nothing else to breathe, and the reflex is going back for it
/// (try_recover_knocked_item()): its goal's clicks wait till it has it (paced next_click(), goals/tend_hydroponics.dm). Its own card at its
/// feet too, for a few seconds (on_knocked_from_hand()).
/datum/bot_brain/proc/taking_back_air()
	if(world.time < taking_back_until)
		return TRUE
	if(!length(knocked_away) || world.time > knocked_away_at + BOT_KNOCKED_ITEM_MEMORY)
		return FALSE
	for(var/datum/weakref/ref in knocked_away)
		var/obj/item/I = ref.resolve()
		if(!I || !isturf(I.loc))
			continue
		if(istype(I, /obj/item/tank/internals) && get_dist(owner, I) <= 6 && bot_tank_breathable(I) && (on_lavaland() || !air_is_breathable()))
			return TRUE
		if(world.time < knocked_away_at + 10 SECONDS && get_dist(owner, I) <= 1 && own_card_in(I))
			return TRUE
	return FALSE

/// What this step picks back up itself if a knockdown takes it out of the hand (try_recover_knocked_item() leaves it to it), or null.
/datum/bot_step/proc/own_item()
	return null

/// Worth a step or three back for, with somebody at it: a weapon, cuffs, a tool, an ID (or a PDA or wallet with one in), the RPED, its bag or
/// belt, what the job's about.
/datum/bot_brain/proc/worth_going_back_for(obj/item/I)
	if(bot_armed_bomb(I)) //bot_items.dm: a tank bomb set going is run from, not picked back up
		return FALSE
	return istype(I, /obj/item/gun) || istype(I, /obj/item/melee) || I.force >= 10 || istype(I, /obj/item/restraints) || I.GetID() || istype(I, /obj/item/storage/part_replacer) || istype(I, /obj/item/storage/backpack) || istype(I, /obj/item/storage/belt) || is_tool_or_toolbox(I) || I == current_goal?.target || (istype(I, /obj/item/tank/internals) && bot_tank_breathable(I))

/// A gun, a club, cuffs, a tool or anything that hits hard.
/datum/bot_brain/proc/could_hit_back_with(obj/item/I)
	return istype(I, /obj/item/gun) || istype(I, /obj/item/melee) || istype(I, /obj/item/restraints) || bot_weapon_force(I) >= 10 || is_tool_or_toolbox(I)

/// Picks I back up, in hand again for a fight; if it didn't go, it's remembered a little longer.
/datum/bot_brain/proc/take_back(obj/item/I)
	// In a fight it's taken straight into the hand it's wanted in. Picked up into the bag and drawn back out, it was three hand moves
	// in one instant, each time a disarmed bot took its weapon back: most of the 110 robotic swaps of bots with no goal in a 12-shift
	// batch (bm8a: a crowbar knocked away and taken back five times in a minute, run1 Jude Marlowe; an extinguisher off the floor).
	if(state == BOT_STATE_COMBAT && !istype(I, /obj/item/nuke_core/supermatter_sliver)) //the sliver dusts a bare hand (try_pickup_target())
		if(take_in_hand(I)) //goals/take_item.dm
			return
	else if(try_pickup_target(I))
		return
	// The pickup pauses like a click does, and a busy server or a wander leg can carry the bot a tile off in that time: the item was
	// struck off the list before the pause, so a missed grab meant the gun stayed on the floor for good (the "knocked flat" gym
	// scenario failed that way under load). Still on the floor close by, it goes back on the list and is tried again.
	if(!QDELETED(I) && isturf(I.loc) && owner && get_dist(owner, I) <= 3 && !(LAZYACCESS(left_for_good, WEAKREF(I)) > world.time))
		LAZYADD(knocked_away, WEAKREF(I))

#undef BOT_GRUDGE_FADE
#undef BOT_GRUDGE_SHOVE
#undef BOT_GRUDGE_FIGHT
#undef BOT_GRIP_PATIENCE
#undef BOT_CUFFED_PATIENCE
#undef BOT_KNOCKED_ITEM_MEMORY
