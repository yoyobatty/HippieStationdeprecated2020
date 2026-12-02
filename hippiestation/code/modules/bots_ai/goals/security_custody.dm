// A prisoner left lying (the user's playtest, 2026-11-13). Two officers cuffed the user in crit, each said "bringing them to the brig",
// and both walked off: one had used its last pair of cuffs, and the errand to fetch more was being weighed up when the escort was, so
// the escort was turned down (assign_goal() takes one at a time) and never asked again. The user crawled off cuffed and bled out in
// maintenance.
//
// An officer remembers who it's cuffed until they're in a cell, in somebody's hands, being seen to, or let go, and goes back for one
// left lying: dropping an errand of its own for it (a drink, a fresh pair of cuffs), not anything that matters more, and for anybody
// cuffed it sees lying about that nobody's seeing to. A go at it that comes to nothing waits a minute and a half before the next, and
// after three it radios for somebody else to see to them: the first batch with this had officers dropping errands, air included, to go
// back for the same prisoner 24 times.
//
// Entry points: the loose_prisoner, take_over_prisoner and new_id_from_hop duties, and hand_over_prisoner(), bot_cell_wait_start(),
//   lets_off_for_room() and find_holding_spot() (the brig_prisoner goal's resolve_target()), and note_escort_failed() and
//   no_way_to_prisoner() (a walk with a prisoner that keeps coming to nothing: below).
//
// A full brig, in order: a free cell (or one to share); else, for a small charge that's waited long enough, a warning and the cuffs off
// (let_off); else the holding cell where the map has one (Meta's), the prisoner left cuffed there with their place in the line kept
// (waiting_in_holding()), and fetched by the loose_prisoner duty once a cell is free; else they wait where they are.

/// How many prisoners the holding cell takes before an officer goes back to waiting with its own
#define BOT_HOLDING_CAPACITY 4
/// Between goes at the same prisoner, and how many goes before it asks somebody else
#define BOT_PICKUP_REST (90 SECONDS)
#define BOT_PICKUP_TRIES 3
/// How long somebody held for something that isn't violence is kept waiting for a cell before an officer lets them off with a warning:
/// most officers (strictness runs 0.75 to 1 on Security), the strictest, and a paranoid one.
#define BOT_CELL_WAIT_LENIENT (3 MINUTES)
#define BOT_CELL_WAIT_STRICT (6 MINUTES)
#define BOT_CELL_WAIT_PARANOID (8 MINUTES)
/// A place in the line for a cell that nobody's asked about for this long is dead: whoever had them gave up
#define BOT_CELL_QUEUE_STALE (3 MINUTES)

/datum/bot_brain
	/// Who this officer's cuffed and not yet seen into a cell or to a doctor (weakrefs)
	var/list/my_prisoners
	/// REF(prisoner) -> list(when it last went back for them, how many times)
	var/list/pickup_tries

/// Somebody cuffed and on Security's books, left where they are: not in a cell, not being walked or carried off, not somebody else's job
/datum/bot_brain/proc/left_lying(mob/living/carbon/human/P)
	if(QDELETED(P) || P.stat == DEAD || !P.handcuffed || !isturf(P.loc) || P.pulledby || P.buckled)
		return FALSE
	if(is_in_active_cell(P) || brigged_by_another(P) || taken_by_another(P))
		return FALSE
	if(!bot_get_wanted_entry(P))
		return FALSE //not Security's
	if(waiting_in_holding(P))
		return FALSE //put there for a cell: nothing to go back for until there's one
	if(bot_in_medbay(P) && bot_prisoner_needs_medbay(P))
		return FALSE //with the doctors
	if(gym_run && get_area(P) != get_area(owner) && !bot_in_brig_waiting_room(get_turf(P))) //an arena's processing room is an area of its own
		return FALSE
	return TRUE

/// Whether it's due another go at them
/datum/bot_brain/proc/pickup_due(mob/living/carbon/human/P)
	var/list/tried = LAZYACCESS(pickup_tries, REF(P))
	if(tried && world.time < tried[1] + BOT_PICKUP_REST)
		return FALSE
	return world.time >= LAZYACCESS(failed_brig_targets, P)

/// Its own prisoners left lying and due a go, and the list kept to those still to see to
/datum/bot_brain/proc/my_prisoners_left()
	. = list()
	for(var/datum/weakref/W as anything in my_prisoners)
		var/mob/living/carbon/human/P = W?.resolve()
		if(QDELETED(P) || P.stat == DEAD || !P.handcuffed || is_in_active_cell(P))
			LAZYREMOVE(my_prisoners, W) //in a cell, let go, or gone
			continue
		if(P.z == owner.z && left_lying(P) && pickup_due(P))
			. += P

/// A go at them: TRUE if it's on its way. The third that comes to nothing, it asks for somebody else and lets them go from its list.
/datum/bot_brain/proc/go_back_for(mob/living/carbon/human/P)
	var/list/tried = LAZYACCESS(pickup_tries, REF(P))
	var/count = (tried ? tried[2] : 0) + 1
	LAZYSET(pickup_tries, REF(P), list(world.time, count))
	if(count > BOT_PICKUP_TRIES)
		LAZYREMOVE(my_prisoners, WEAKREF(P))
		bot_log(src, "can't get [P] in after [BOT_PICKUP_TRIES] goes - asking for somebody else")
		if(!gym_scripted)
			hand_over_prisoner(P, "three goes at it came to nothing") //below: it says so on the radio, and another officer's duty takes them
		return FALSE
	if(start_brig_escort(P)) //goals/security_patrol.dm: a cell, or Medbay if they're down
		bot_log(src, "back for [P], left in cuffs in [get_area_name(P, TRUE)]")
		bot_tally("prisoners gone back for")
		return TRUE
	return FALSE

/datum/bot_duty/loose_prisoner
	name = "going back for a prisoner left lying"
	jobs = list("Security Officer", "Warden", "Head of Security")
	tier = BOT_DUTY_URGENT
	priority = 62 //before a collapsed one in a cell (prisoner_down, 60): that one's at least somewhere
	interval_min = 20
	interval_max = 40
	interrupts = TRUE

/// Only an errand of its own: a break, or a fresh pair of cuffs (what took the officer off in the user's round). Never air, healing, a run
/// for it, a call for backup, or anybody else's prisoner or patient.
/datum/bot_duty/loose_prisoner/should_interrupt(datum/bot_brain/bot)
	if(!LAZYLEN(bot.my_prisoners) || bot.state != BOT_STATE_GOAL || !bot.current_goal || bot.current_goal.exclusive)
		return FALSE
	var/datum/bot_goal/G = bot.current_goal
	if(!G.off_duty && !istype(G, /datum/bot_goal/acquire_item_type))
		return FALSE
	return length(bot.my_prisoners_left()) > 0

/datum/bot_duty/loose_prisoner/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.owner.incapacitated() || bot.owner.handcuffed)
		return FALSE
	var/list/found = bot.my_prisoners_left()
	if(!length(found))
		for(var/mob/living/carbon/human/P in view(BOT_SIGHT_RANGE, bot.owner))
			if(P != bot.owner && P.handcuffed && bot.left_lying(P) && bot.pickup_due(P))
				found += P
	for(var/mob/living/carbon/human/P as anything in found)
		if(bot.go_back_for(P))
			return TRUE
	return FALSE

// ---------------------------------------------------------------------------------------------
// A full brig
// ---------------------------------------------------------------------------------------------
// Four cells and a crowd of vandals. In the shift batches of 2026-11-14 and 11-16 a fifth of the arrests had no cell for more than three
// minutes and the longest waited twenty, cuffed on a hallway floor, while whoever came along next took each cell as it came free.
// Anybody turned away for want of a cell is put in line: the worst charge goes in first, then whoever's waited longest. And somebody
// held for something that isn't violence who's waited a good while is let off with a warning for lack of room, as an officer with a full
// brig does it.

/// REF(prisoner) -> list(weakref, when they were first turned away, when they were last asked about)
GLOBAL_LIST_EMPTY(bot_cell_waiting)

/// Nobody's cell was free: P is in line. How long they've been waiting.
/proc/bot_cell_wait_start(mob/living/carbon/human/P)
	var/list/entry = GLOB.bot_cell_waiting[REF(P)]
	if(!entry)
		entry = list(WEAKREF(P), world.time, world.time)
		GLOB.bot_cell_waiting[REF(P)] = entry
	entry[3] = world.time
	return world.time - entry[2]

/// Takes P off the list waiting for a free cell: they've a cell, or were let off, or are gone.
/proc/bot_cell_wait_end(mob/living/carbon/human/P)
	GLOB.bot_cell_waiting -= REF(P)

// ---------------------------------------------------------------------------------------------
// A walk with a prisoner that keeps failing
// ---------------------------------------------------------------------------------------------
// bm5_ev1: Shay Okonkwo took Ray Dubois up four times in 7.5 minutes (the prisoner pulled out of the grab on the way), and Vic Sorrento
// went at a cuffed botanist in Hydroponics five times in 5.6 (its ID doesn't open Hydroponics' doors; each try hacked at the door and
// gave up). The same walk, 15 seconds on, again. A person who can't get through a door asks somebody to open it, and one whose
// prisoner keeps slipping puts them down first, and after that asks for a hand.

/datum/bot_brain
	/// REF(prisoner) -> list(walks with them that came to nothing, when the last did)
	var/list/escort_failed

/// A walk with this prisoner came to nothing: written down, and the next go put off longer each time (15 s, 30, 60, then 2 minutes).
/// How many in a row, inside the last BOT_ESCORT_MEMORY.
/datum/bot_brain/proc/note_escort_failed(mob/living/carbon/human/P)
	var/list/failed = LAZYACCESS(escort_failed, REF(P))
	var/count = (failed && world.time < failed[2] + BOT_ESCORT_MEMORY ? failed[1] : 0) + 1
	LAZYSET(escort_failed, REF(P), list(count, world.time))
	LAZYSET(failed_brig_targets, P, world.time + min(BOT_ESCORT_REST_MAX, 15 SECONDS * (2 ** (count - 1))))
	return count

/// The prisoner's cuffed where this officer's card doesn't open the way, in Hydroponics or a room locked behind them, and walking there
/// only ended in a hack at the door that failed. It asks for the doors round them to be opened up on the radio (the let_out request: whoever
/// has the access and is free comes), and waits; each go it still can't makes the wait longer, and the fourth asks another officer. Always
/// FALSE: it hasn't got them.
/datum/bot_brain/proc/no_way_to_prisoner(mob/living/carbon/human/P)
	var/count = note_escort_failed(P)
	arrest_refusal_note = "my ID doesn't open the way to them"
	bot_log(src, "no way through to [P], in [get_area_name(P, TRUE)], by doors my ID opens (go [count])")
	if(count >= BOT_ESCORT_HAND_OVER_AFTER)
		LAZYREMOVE(escort_failed, REF(P))
		return hand_over_prisoner(P, "my ID doesn't open the way to them")
	var/list/doors = list()
	for(var/obj/machinery/door/airlock/D in range(12, P))
		if(D.density)
			doors += D
	call_for(/datum/bot_request_kind/let_out, "[get_area_name(P, TRUE)], open up please: I've got [P.name] cuffed in there and my ID won't get me in.", doors)
	return FALSE

/// A step before the grab for a prisoner who has pulled free of a walk: the baton until they're down (is_subdued()), the way an officer
/// does with somebody who won't be led. Gives up after a few swings.
/datum/bot_step/paced/subdue_to_drag
	max_clicks = 6
	var/datum/bot_goal/brig_prisoner/goal

/datum/bot_step/paced/subdue_to_drag/New(datum/bot_goal/brig_prisoner/G)
	. = ..()
	goal = G

/datum/bot_step/paced/subdue_to_drag/start(datum/bot_brain/bot)
	return !QDELETED(goal.prisoner) && bot.owner.Adjacent(goal.prisoner) && !bot.is_subdued(goal.prisoner)

/datum/bot_step/paced/subdue_to_drag/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.prisoner
	if(QDELETED(P) || !bot.owner.Adjacent(P) || bot.is_subdued(P))
		return FALSE
	bot.melee_subdue(P)
	wait_for = CLICK_CD_MELEE
	return TRUE

/datum/bot_step/paced/subdue_to_drag/finish(datum/bot_brain/bot)
	return GOAL_STEP_SUCCESS //down, or never was up: the grab's next, and it's that step that fails if they can't be pulled

/// A tile in the Brig's holding cell on this level (Meta's: chairs, two flashers) to leave this prisoner on, or null: none on the map, one
/// this card doesn't open, or BOT_HOLDING_CAPACITY in it already. Not the tile just inside the door: they'd be left in the doorway.
/datum/bot_brain/proc/find_holding_spot(mob/living/prisoner)
	for(var/obj/machinery/door/window/brigdoor/door as anything in bot_instances_of(/obj/machinery/door/window/brigdoor/security/holding))
		if(QDELETED(door) || door.z != owner.z || !findtext(door.name, "holding") || (gym_run && get_area(door) != get_area(owner)) || !door.allowed(owner))
			continue
		var/list/interior = bot_holding_interior(door)
		var/held = 0
		for(var/turf/I in interior)
			for(var/mob/living/carbon/C in I)
				if(C != prisoner && C.stat != DEAD)
					held++
		if(held >= BOT_HOLDING_CAPACITY)
			continue
		var/turf/best
		var/best_dist = 0
		for(var/turf/I in interior)
			if(get_dist(I, door) < 2 || I.density || is_blocked_turf(I, TRUE) || (locate(/mob/living) in I) || bot_turf_is_deadly(I))
				continue
			if(get_dist(I, door) > best_dist)
				best = I
				best_dist = get_dist(I, door)
		if(best)
			return best
	return find_processing_spot(prisoner)

/// No holding cell in this Brig (Hippie Station): a tile of its processing room to leave the prisoner on (bot_in_brig_waiting_room()),
/// the chair's tile if it's free (somewhere to sit), else open floor not beside a door; BOT_HOLDING_CAPACITY waiting there at most, and one this card can walk to.
/datum/bot_brain/proc/find_processing_spot(mob/living/prisoner)
	var/turf/here = get_turf(owner)
	if(!here)
		return null
	var/list/room = list()
	if(gym_run) //a Bot Gym arena's room was made at runtime, so it isn't in the sorted areas get_area_turfs() reads; and only this arena's
		for(var/turf/T in range(15, here))
			if(istype(T.loc, /area/security/processing))
				room += T
	else
		room = get_area_turfs(/area/security/processing, here.z, TRUE)
	var/held = 0
	for(var/turf/T as anything in room)
		for(var/mob/living/carbon/C in T)
			if(C != prisoner && C != owner && C.stat != DEAD && C.handcuffed)
				held++
	if(held >= BOT_HOLDING_CAPACITY)
		return null
	var/turf/best
	var/best_score
	for(var/turf/T as anything in room)
		if(T.density || is_blocked_turf(T, TRUE) || (locate(/mob/living) in T) || bot_turf_is_deadly(T) || (locate(/obj/machinery/door) in range(1, T)))
			continue
		var/obj/structure/chair/C = locate() in T
		var/score = get_dist(T, here) - ((C && !C.has_buckled_mobs()) ? 20 : 0)
		if(best && score >= best_score)
			continue
		if(!can_walk_lawfully_to(T))
			continue
		best = T
		best_score = score
	return best

/// Whether P is cuffed in the holding cell for a cell and there's still none for them: no cell free (or to share), and not waited long
/// enough for a small charge to be let off (lets_off_for_room()). Asking keeps their place in the line (bot_cell_wait_start()). False
/// once there's something to do about them, which is what makes an officer go back (left_lying()).
/datum/bot_brain/proc/waiting_in_holding(mob/living/carbon/human/P)
	if(!P.handcuffed || !bot_in_brig_waiting_room(get_turf(P)))
		return FALSE
	var/waited = bot_cell_wait_start(P)
	if(find_free_brig_cell(P)) //a cell of its own, or one to share
		return FALSE
	return !lets_off_for_room(P, waited)

/// Who has first claim on a cell that's come free: the worst charge, then whoever's been waiting longest. Null if nobody's in line. A Bot
/// Gym arena's line is its own (the arenas share globals with the station and with each other).
/proc/bot_next_for_a_cell(obj/machinery/door_timer/T)
	var/mob/living/carbon/human/best
	var/best_score
	var/area/here = get_area(T)
	for(var/key in GLOB.bot_cell_waiting.Copy())
		var/list/entry = GLOB.bot_cell_waiting[key]
		var/datum/weakref/ref = entry[1]
		var/mob/living/carbon/human/P = ref.resolve()
		if(QDELETED(P) || P.stat == DEAD || !P.handcuffed || !bot_is_wanted(P) || world.time > entry[3] + BOT_CELL_QUEUE_STALE || bot_serving_sentence(P))
			GLOB.bot_cell_waiting -= key
			continue
		var/area/there = get_area(P)
		if(P.z != T.z || (istype(here, /area/bot_gym) ? there != here : istype(there, /area/bot_gym)))
			continue
		var/datum/bot_wanted/W = bot_get_wanted_entry(P)
		var/score = (W ? W.severity : BOT_CRIME_MINOR) * 100000000 - entry[2]
		if(!best || score > best_score)
			best = P
			best_score = score
	return best

/// Charges an officer with a full brig lets go with a warning: nothing violent, nothing capital, no more than ten minutes' worth.
GLOBAL_LIST_INIT(bot_let_off_for_room, list("Vandalism", "Major Vandalism", "Trespassing", "Breaking and Entering", "Trespassing in a Dangerous Area", "Breaking into a Dangerous Area", "Theft", "Vigilantism"))

/// Whether P, who's waited this long for a cell, is let off with a warning: a few minutes for most officers, longer for the strictest and a
/// paranoid one, and only for what's no danger to anybody.
/datum/bot_brain/proc/lets_off_for_room(mob/living/carbon/human/P, waited)
	var/datum/bot_wanted/W = bot_get_wanted_entry(P)
	if(!W || bot_case_of(P) || W.kill_on_sight || bot_is_fair_game(P) || !(W.crime in GLOB.bot_let_off_for_room))
		return FALSE
	if(bot_keep_cuffed(P) || bot_serving_sentence(P)) //went for an officer the last time the cuffs came off (goals/released_prisoner.dm)
		return FALSE
	return waited >= (is_paranoid() ? BOT_CELL_WAIT_PARANOID : (strictness >= 0.9 ? BOT_CELL_WAIT_STRICT : BOT_CELL_WAIT_LENIENT))

/// The goal's other way out of having no cell for somebody: walk up to them, say so, and take the cuffs off.
/datum/bot_strategy/let_off
	var/datum/bot_goal/brig_prisoner/goal

/datum/bot_strategy/let_off/New(datum/bot_goal/brig_prisoner/G)
	. = ..()
	goal = G
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/let_off(G))

/datum/bot_strategy/let_off/is_feasible(datum/bot_brain/bot)
	return !QDELETED(goal.prisoner) && goal.prisoner.handcuffed

/datum/bot_step/paced/let_off
	max_clicks = 4
	var/datum/bot_goal/brig_prisoner/goal
	var/said = FALSE
	var/freed = FALSE

/datum/bot_step/paced/let_off/New(datum/bot_goal/brig_prisoner/G)
	. = ..()
	goal = G

/datum/bot_step/paced/let_off/start(datum/bot_brain/bot)
	said = FALSE
	freed = FALSE
	return !QDELETED(goal.prisoner) && bot.owner.Adjacent(goal.prisoner)

/datum/bot_step/paced/let_off/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.prisoner
	if(QDELETED(P) || !P.handcuffed || !bot.owner.Adjacent(P))
		return FALSE
	var/datum/bot_wanted/W = bot_get_wanted_entry(P)
	if(!said)
		said = TRUE
		bot_say(bot.owner, pick("No room in the brig, [P.name], and it's only [lowertext(W?.crime || "that")]. This is your warning.", "The cells are full, [P.name]. I'm letting you off with a warning for [lowertext(W?.crime || "that")], so don't make me regret it.", "I've nowhere to put you, [P.name]. Consider that a warning, and keep out of trouble."))
		wait_for = 20
		return TRUE
	var/obj/item/restraints/handcuffs/cuffs = P.handcuffed
	P.uncuff()
	P.visible_message("<span class='notice'>[bot.owner] removes [P]'s restraints.</span>")
	if(!QDELETED(cuffs) && isturf(cuffs.loc) && !istype(cuffs, /obj/item/restraints/handcuffs/cable/zipties/used))
		bot.try_pickup_target(cuffs)
	freed = TRUE
	return FALSE

/datum/bot_step/paced/let_off/finish(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.prisoner
	if(!freed || QDELETED(P))
		return GOAL_STEP_FAIL
	bot_cell_wait_end(P)
	bot_clear_wanted(P)
	bot_set_criminal_status(P, "Discharged")
	LAZYREMOVE(bot.my_prisoners, WEAKREF(P))
	bot_log(bot, "no room for [P] and it's only [lowertext(goal.let_off_for)] - let them off with a warning")
	bot_tally("let off for lack of cells")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// An officer with no ID
// ---------------------------------------------------------------------------------------------
// The user's ruling (2026-11-12): an officer with no ID, who can't set a cell timer, hands the prisoner to another officer or the Warden
// at once, and gets a replacement ID from the HoP after. In gen1116f four officers got to the timer with the prisoner already searched and
// uncuffed in the cell, found "no access", and gave up: the prisoner was loose again, and the next officer to see them began the arrest
// over. Now the officer asks before it starts: any other officer with access takes the prisoner in, and the officer without a card asks
// the HoP for a new one (bot_hopping.dm). The same ask goes out when an officer's three goes at getting somebody in came to nothing.

/// How long an officer who has asked for somebody else to take a prisoner in leaves it before it asks again
#define BOT_HANDOVER_WAIT (3 MINUTES)

/// REF(prisoner) -> list(weakref to them, weakref to the officer who asked, when)
GLOBAL_LIST_EMPTY(bot_handovers)

/// Whether this officer's card opens the Brig's timers (Security's access) and cells (the Brig's): no card, or one without both, is no.
/datum/bot_brain/proc/has_brig_access()
	var/obj/item/card/id/card = route_card()
	if(!card)
		return FALSE
	var/list/access = card.GetAccess()
	return (ACCESS_SECURITY in access) && (ACCESS_BRIG in access)

/// Whether this officer's card works this cell's timer and its door: a cell door is the Brig's, and one shut on an officer who can't open
/// it keeps them in.
/datum/bot_brain/proc/can_work_cell(obj/machinery/door_timer/T)
	if(!T || !T.allowed(owner))
		return FALSE
	for(var/obj/machinery/door/window/W in T.targets)
		if(!W.allowed(owner))
			return FALSE
	return TRUE

/// A cell's own door, shut, that this officer can't open: it's in the cell and can't get out of it.
/datum/bot_brain/proc/locked_in_cell(obj/machinery/door_timer/T)
	for(var/obj/machinery/door/window/W in T?.targets)
		if(W.density && !W.allowed(owner))
			return TRUE
	return FALSE

/// Asks another officer to take this cuffed prisoner in, and lets go of them. Always FALSE: it hasn't got them in.
/datum/bot_brain/proc/hand_over_prisoner(mob/living/carbon/human/H, why)
	LAZYREMOVE(my_prisoners, WEAKREF(H))
	LAZYSET(failed_brig_targets, H, world.time + BOT_HANDOVER_WAIT)
	arrest_refusal_note = "[why]: asked for another officer to take them in"
	if(GLOB.bot_handovers[REF(H)])
		return FALSE
	owner.stop_pulling()
	bot_log(src, "can't take [H] in ([why]) - asked for another officer to")
	bot_tally("prisoners handed over")
	var/where = get_area_name(H, TRUE)
	var/need = has_brig_access() ? "can't get them in" : "haven't got an ID to book them with"
	var/said_at = world.time
	var/said = bot_say(owner, ":s [H.name] is in cuffs in [where] and I [need]. Somebody take them in.")
	// Only on the list if the radio carried it (bot_radio.dm). If it didn't, it's kept for the next officer it meets close by and told them
	// to their face, as a call in is. A line kept back as a repeat counts on the call that went out before it.
	var/datum/callback/register = CALLBACK(src, PROC_REF(register_handover), WEAKREF(H))
	bot_radio_then(owner, said_at - 10 SECONDS, register, said ? CALLBACK(src, PROC_REF(keep_to_tell), register, "[H.name] is in cuffs in [where] and I [need]. Take them in.", null) : null)
	return FALSE

/// The ask got out, or an officer's been told it in person: the prisoner's on the list for whoever's free to take in.
/datum/bot_brain/proc/register_handover(datum/weakref/prisoner_ref)
	var/mob/living/carbon/human/H = prisoner_ref?.resolve()
	if(QDELETED(H) || !H.handcuffed || GLOB.bot_handovers[REF(H)])
		return
	GLOB.bot_handovers[REF(H)] = list(prisoner_ref, WEAKREF(src), world.time)

/datum/bot_duty/take_over_prisoner
	name = "taking over a prisoner another officer can't take in"
	jobs = list("Security Officer", "Warden", "Head of Security")
	tier = BOT_DUTY_URGENT
	priority = 36
	interval_min = 20
	interval_max = 40

/datum/bot_duty/take_over_prisoner/try_start(datum/bot_brain/bot)
	if(!length(GLOB.bot_handovers) || bot.state != BOT_STATE_WANDER || bot.owner.incapacitated() || bot.owner.handcuffed || !bot.has_brig_access())
		return FALSE
	var/mob/living/carbon/human/best
	var/datum/bot_brain/asker
	var/best_dist
	for(var/key in GLOB.bot_handovers.Copy())
		var/list/entry = GLOB.bot_handovers[key]
		var/datum/weakref/prisoner_ref = entry[1]
		var/datum/weakref/asker_ref = entry[2]
		var/mob/living/carbon/human/H = prisoner_ref?.resolve()
		if(QDELETED(H) || H.stat == DEAD || !H.handcuffed || world.time > entry[3] + BOT_HANDOVER_WAIT || bot.is_in_active_cell(H))
			GLOB.bot_handovers -= key
			continue
		if(asker_ref?.resolve() == bot || H.z != bot.owner.z || (bot.gym_run && get_area(H) != get_area(bot.owner)))
			continue
		var/cooldown = LAZYACCESS(bot.failed_brig_targets, H)
		if(cooldown && world.time < cooldown)
			continue
		var/d = get_dist(bot.owner, H)
		if(!best || d < best_dist)
			best = H
			best_dist = d
			asker = asker_ref?.resolve()
	if(!best || bot.nearer_officer_free_for(best, best_dist))
		return FALSE
	if(!bot.start_brig_escort(best))
		LAZYSET(bot.failed_brig_targets, best, world.time + 30 SECONDS) //not asked again every few seconds
		return FALSE
	GLOB.bot_handovers -= REF(best)
	bot_log(bot, "took over [best] from [asker ? asker.owner : "an officer"]")
	bot_say(bot.owner, ":s I've got [best.name]. I'll take them in.")
	return TRUE

/// Another officer who'd take this prisoner, nearer to them than this one is: it gets first go.
/datum/bot_brain/proc/nearer_officer_free_for(mob/living/carbon/human/H, my_dist)
	for(var/datum/bot_brain/B as anything in GLOB.bot_security_brains)
		if(B == src || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != H.z || B.state != BOT_STATE_WANDER || B.owner.handcuffed)
			continue
		if(B.gym_run && get_area(B.owner) != get_area(H))
			continue
		if(get_dist(B.owner, H) < my_dist && B.has_brig_access() && world.time >= LAZYACCESS(B.failed_brig_targets, H))
			return TRUE
	return FALSE

/// Another officer, awake and free, whose card opens the Brig
/datum/bot_brain/proc/another_officer_with_access()
	for(var/datum/bot_brain/B as anything in GLOB.bot_security_brains)
		if(B == src || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.handcuffed || B.owner.z != owner.z || !B.has_brig_access())
			continue
		if(gym_run && get_area(B.owner) != get_area(owner))
			continue
		return TRUE
	return FALSE

/// Anybody with no ID of its own on it, between jobs: it asks the HoP for a new one (an officer once its prisoner has gone to somebody else).
/// It was Security's alone: in bm3_setK run2 the only cargo technician came out of the brig without its card, couldn't get into the cargo
/// bay, and gave up on the supply console every few seconds for the rest of the shift; nothing was ordered after the first minute.
/datum/bot_duty/new_id_from_hop
	name = "asking the HoP for a new ID"
	jobs = null
	tier = BOT_DUTY_URGENT
	priority = 18
	interval_min = 50
	interval_max = 100

/datum/bot_duty/new_id_from_hop/applies_to(datum/bot_brain/bot)
	return bot.work_role() != "Head of Personnel" //the one it would be asking

/datum/bot_duty/new_id_from_hop/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.owner.incapacitated() || bot.owner.handcuffed || bot.owner.bot_life_sentence || bot.is_in_active_cell(bot.owner) || bot.gone_loud())
		return FALSE
	if(bot.owner.get_idcard(TRUE) || bot.owner.get_idcard(FALSE) || bot.my_card_to_fetch()) //one on it, or its own lying where it can get it
		return FALSE
	if(bot.applying_for || world.time < bot.card_wait_until) //its card's at the HoP's desk for a job change, or somebody's bringing it back
		return FALSE
	for(var/datum/bot_transfer/T as anything in GLOB.bot_transfers)
		if(T.who == bot.owner && !T.done)
			return FALSE
	for(var/list/promise as anything in GLOB.bot_new_ids_promised)
		var/datum/weakref/who_ref = promise[1]
		if(who_ref?.resolve() == bot.owner)
			return FALSE //it's been promised one already
	for(var/key in GLOB.bot_handovers)
		var/list/entry = GLOB.bot_handovers[key]
		var/datum/weakref/asker_ref = entry[2]
		if(asker_ref?.resolve() == bot && bot.another_officer_with_access())
			return FALSE //the prisoner first, while there's somebody to take them
	var/job = bot.work_role() || "Assistant"
	bot.call_for(/datum/bot_request_kind/new_id, pick("HoP, I've lost my ID and I need a new one printed. I'm [bot.owner.real_name], [job].", "HoP, I need a new ID, mine's gone. [bot.owner.real_name], [job]."))
	return FALSE

#undef BOT_HANDOVER_WAIT
#undef BOT_HOLDING_CAPACITY

#undef BOT_PICKUP_REST
#undef BOT_PICKUP_TRIES
#undef BOT_CELL_WAIT_LENIENT
#undef BOT_CELL_WAIT_STRICT
#undef BOT_CELL_WAIT_PARANOID
#undef BOT_CELL_QUEUE_STALE
