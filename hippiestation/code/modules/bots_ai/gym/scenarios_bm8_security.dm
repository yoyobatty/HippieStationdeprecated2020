// Bot gym scenarios from the 2026-12-05 bot round (bm8), area security: arrests, the brig, custody, the law, fights.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.


// ---------------------------------------------------------------------------------------------
// A prisoner led into the cell stays in it (goals/security_patrol.dm process_prisoner, fin1205c run3, Wren Gallagher)
// ---------------------------------------------------------------------------------------------

/// The escort scenarios' prisoner is a stand-in with no brain. This one is a real bot, cuffed, with the cell as Hippie Station builds it:
/// a trunk and a trapdoor on the deep tile (q), where Wren Gallagher was swapped with. Everything below is a variation of it.
/datum/bot_scenario/bm5sec/escort/bot_prisoner
	name = "brig: a bot prisoner led into the cell is in it when the officer comes to book them"
	desc = "fin1205c run3 (Hippie Station): Skyler Voss cuffed Wren Gallagher in Medbay and walked her to Cell 2, and Wren was on the door's tile outside when the officer came to book her: \"isn't inside Cell 2 - can't process them there\". Five more officers took her up in turn, 22 of those lines in the batch and 21 on her. The standing prisoner is the plain case, and passes before the fix as well."
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#CB..i..#",
		"####d####",
		"###...###",
		"###.ql###",
		"#########")
	/// What the officer and the prisoner did, tile by tile: printed when it fails
	var/list/trail = list()
	var/obj/machinery/disposal/trapdoor/trap
	var/no_swap = FALSE

/datum/bot_scenario/bm5sec/escort/bot_prisoner/setup()
	..()
	var/turf/trap_turf = first_marker("q")
	var/obj/structure/disposalpipe/trunk/under = new(trap_turf)
	under.setDir(NORTH)
	under.dpdir = NORTH
	trap = new(trap_turf)
	trap.id = timer.id
	place("q", trap)
	timer.targets += trap

/datum/bot_scenario/bm5sec/escort/bot_prisoner/post_spawn()
	..()
	var/turf/at = get_turf(prisoner)
	qdel(prisoner)
	prisoner = second_bot(at, "Wren Prisoner")
	prisoner.bot_brain.gym_scripted = FALSE
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	var/datum/bot_wanted/W = new
	W.crime = "Assault"
	W.severity = BOT_CRIME_MINOR
	GLOB.bot_security_wanted[WEAKREF(prisoner)] = W
	if(no_swap)
		ADD_TRAIT(prisoner, TRAIT_NOMOBSWAP, "gym") //the "Physically Obstructive" quirk (hippiestation/code/datums/traits/negative.dm): bots roll quirks
		// Left in their cuffs, as a dangerous one is: the officer has to get out of the cell past a prisoner it can't swap places with
		var/list/keep = GLOB.vars["bot_keep_cuffed_until"]
		keep[WEAKREF(prisoner)] = world.time + 10 MINUTES
	RegisterSignal(prisoner, COMSIG_MOVABLE_MOVED, PROC_REF(on_prisoner_moved))
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(on_officer_moved))

/datum/bot_scenario/bm5sec/escort/bot_prisoner/proc/on_prisoner_moved()
	SIGNAL_HANDLER
	trail += "[world.time]: prisoner to [prisoner.x],[prisoner.y] (officer at [bot.x],[bot.y])"

/datum/bot_scenario/bm5sec/escort/bot_prisoner/proc/on_officer_moved()
	SIGNAL_HANDLER
	trail += "[world.time]: officer to [bot.x],[bot.y] (prisoner at [prisoner.x],[prisoner.y])"
	officer_moved_hook()

/// For the variations: the officer has just moved. Called from the signal, so nothing in it may sleep.
/datum/bot_scenario/bm5sec/escort/bot_prisoner/proc/officer_moved_hook()
	return

/datum/bot_scenario/bm5sec/escort/bot_prisoner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't process them there"))
		for(var/line in trail)
			log_line(line)
		fail_reason = "the prisoner was not inside the cell when the officer came to book them (at [prisoner.x],[prisoner.y])"
		return BOT_GYM_FAIL
	if(bot_transcript_said("brig_prisoner succeeded") && (get_turf(prisoner) in bot_get_cell_interior(timer)))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/escort/bot_prisoner/check_at_the_end()
	fail_reason = "never booked the prisoner ([goal_attempts] walks)"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5sec/escort/bot_prisoner/release_run()
	UnregisterSignal(prisoner, COMSIG_MOVABLE_MOVED)
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	var/list/keep = GLOB.vars["bot_keep_cuffed_until"]
	keep -= WEAKREF(prisoner)
	return ..()

/// A prisoner living.dm MobBump() won't swap places with. The officer used to walk into them anyway: the bump shoves them a tile back
/// instead, out of the cell's door, and the officer follows into the tile they left (the live pattern: officer on the first tile in,
/// prisoner on the door's tile).
/datum/bot_scenario/bm5sec/escort/bot_prisoner/no_swap
	name = "brig: a prisoner who won't swap places is led round to the back of the cell, not shoved out of its door"
	desc = "fin1205c run3: the same Wren Gallagher, six officers, one result. A swap living.dm MobBump() turns down (the \"Physically Obstructive\" quirk, or somebody else leading the prisoner) is no swap: the bump shoves the prisoner out of the door and the officer takes their tile. The officer only swaps where a swap works, and otherwise leads them round to the back of the cell and has the way out clear. Here the prisoner is kept in their cuffs, so it has to get out past them."
	no_swap = TRUE

/// Shoved out of the door by anything at all, after the swap: the officer takes them by the arm and leads them back in.
/datum/bot_scenario/bm5sec/escort/bot_prisoner/shoved_out
	name = "brig: a prisoner found outside the cell's door is led back in before the officer books them"
	desc = "fin1205c run3: the officer found the prisoner on the door's tile and gave up on the walk, and the next officer started it all over. Found outside with the officer inside, it leads them back in (twice at most) and goes on."
	/// Set once the prisoner's been put out of the door
	var/shoved = FALSE

/datum/bot_scenario/bm5sec/escort/bot_prisoner/shoved_out/officer_moved_hook()
	// The swap's done (the officer on the first tile in, the prisoner on the deep one): a moment later the prisoner is on the door's tile
	if(!shoved && get_turf(prisoner) == first_marker("q") && get_dist(bot, first_marker("d")) == 1)
		shoved = TRUE
		addtimer(CALLBACK(src, PROC_REF(shove_out)), 2)

/datum/bot_scenario/bm5sec/escort/bot_prisoner/shoved_out/proc/shove_out()
	if(QDELETED(prisoner) || result != BOT_GYM_PENDING)
		return
	prisoner.forceMove(first_marker("d"))
	trail += "[world.time]: the prisoner is put out on the door's tile"

// The one above failed in g78's first full gym with the cell's door shut between them by the time the officer looked: the walk given up as
// "lost hold", the next one sixteen seconds on, the booking done 0.5 s late (night 2026-12-06). Here the door's shut as they're put out.
/datum/bot_scenario/bm5sec/escort/bot_prisoner/shoved_out/door_shut
	name = "brig: a prisoner put out of the cell's door and the door shut on them, the officer opens it and leads them back in"
	desc = "As the one above, with the cell's door shut between them as the prisoner's put out on its tile (it shuts by itself two seconds after it's opened, and on a busy server it had shut first): the officer, a step off, opens it, leads them back in and books them, and doesn't give the walk up."

/datum/bot_scenario/bm5sec/escort/bot_prisoner/shoved_out/door_shut/shove_out()
	..()
	var/obj/machinery/door/window/W = locate() in first_marker("d")
	if(W && !W.density)
		INVOKE_ASYNC(W, TYPE_PROC_REF(/obj/machinery/door/window, close))
		trail += "[world.time]: the cell's door shut behind them"

/datum/bot_scenario/bm5sec/escort/bot_prisoner/shoved_out/door_shut/check()
	if(bot_transcript_said("lost hold of"))
		fail_reason = "gave the walk up with the door shut between them"
		return BOT_GYM_FAIL
	return ..()

// ---------------------------------------------------------------------------------------------
// Two walks that came to nothing, whoever's: the prisoner's left a while (goals/security_custody.dm bot_escort_rest_until())
// ---------------------------------------------------------------------------------------------

/// Six officers took Wren Gallagher up one after another in half a minute, each failing once or twice: the memory of a walk that came to
/// nothing was each officer's own. Here two other officers' walks with the prisoner have just failed (the way each gives up), and this one
/// mustn't set off.
/datum/bot_scenario/bm5sec/escort/others_failed
	name = "brig: an officer leaves a prisoner alone for a while after other officers' walks with them came to nothing"
	desc = "fin1205c run3, Hippie Station, 08:47:55 to 08:48:30: Skyler Voss, Noel Abernathy, Marlow Singh, Jamie Novak, Jordan Blake and Frankie Dunmore each took Wren Gallagher up in turn, 22 walks in half a minute. Three walks that failed, whoever's, leave the prisoner a while (30 s): nobody sets off, and the next starts with the baton."
	time_limit = 20 SECONDS
	layout = list(
		"#########",
		"#BC.oi..#",
		"####d####",
		"###...###",
		"###..l###",
		"#########")

/datum/bot_scenario/bm5sec/escort/others_failed/post_spawn()
	..()
	officer = second_bot(first_marker("o"), "Olive Officer")
	officer.mind.assigned_role = "Security Officer"
	for(var/i in 1 to 3)
		var/datum/bot_goal/G = new /datum/bot_goal/brig_prisoner
		G.vars["prisoner"] = prisoner
		G.on_give_up(officer.bot_brain) //what each of the three officers' goals does as it gives up

/datum/bot_scenario/bm5sec/escort/others_failed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts)
		fail_reason = "set off with a prisoner three other walks with had just failed (go [goal_attempts])"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5sec/escort/others_failed/check_at_the_end()
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// An officer who arrested somebody and let them go isn't reported for it (goals/security_patrol.dm bot_call_security())
// ---------------------------------------------------------------------------------------------

/// The victim of an officer's arrest radios it in a second or two after the blow (the call is typed out first). A search that finds
/// nothing lets them go in that second.
/datum/bot_scenario/bm5sec/released_reports
	name = "brig: somebody the Warden cuffed and let go a moment later doesn't report the Warden for kidnapping"
	desc = "fin1205b run10 (MetaStation): Riley Osei, the Warden, stunned and cuffed Ollie Strand for a rumoured energy sword, searched him, found nothing and let him go, all within a second. His call for Security went out after that and read \"Kidnapping\" (the cuffs): Corey Ishikawa arrested the Warden and put her in Cell 2 for ten minutes, the longest stand in a cell of that batch (614 s). Off the wanted list a moment ago after an officer's blow, the call doesn't go out."
	/// When the arrest lands.
	var/blow_at = 0
	slow_reactions = TRUE //the call is typed out after the blow, as it is in a shift: that's the whole of the bug

/datum/bot_scenario/bm5sec/released_reports/post_spawn()
	officer = second_bot(first_marker("C"), "Wanda Warden")
	officer.mind.assigned_role = "Warden"
	brain.greytider = TRUE //the sort that goes at the officer rather than protesting, and so reaches the call to Security
	var/datum/bot_wanted/W = new
	W.crime = "Possession of Dangerous Equipment"
	W.severity = BOT_CRIME_MINOR
	GLOB.bot_security_wanted[WEAKREF(bot)] = W
	addtimer(CALLBACK(src, PROC_REF(arrest)), 2 SECONDS)

/datum/bot_scenario/bm5sec/released_reports/proc/arrest()
	if(result != BOT_GYM_PENDING || QDELETED(bot))
		return
	blow_at = world.time
	brain.on_attacked(officer, "handcuffed", null)
	bot_clear_wanted(bot) //searched, nothing on them: let go, and the call isn't out yet

/datum/bot_scenario/bm5sec/released_reports/release_run()
	GLOB.bot_security_wanted -= WEAKREF(bot)
	return ..()

/datum/bot_scenario/bm5sec/released_reports/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!blow_at)
		return BOT_GYM_PENDING
	if(brain.next_assault_report_time > 0 || bot_get_wanted_entry(officer))
		fail_reason = "the man the Warden had cuffed and let go reported the Warden to Security"
		return BOT_GYM_FAIL
	return world.time > blow_at + 12 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Kept for a doctor once, not again and again
// ---------------------------------------------------------------------------------------------

/// How many lines of the officer's transcript say this
/datum/bot_scenario/proc/bm8_transcript_count(text)
	. = 0
	for(var/line in transcript)
		if(findtext(line, text))
			.++

/datum/bot_scenario/fixes1112/doors/brig/nobody_comes/bleeding
	name = "brig: a bleeding prisoner nobody came for is put in a cell after the one wait, not taken back to the door again"
	desc = "fin1205c run3 (Hippie Station), 08:48:48 to 08:49:07: Jamie Novak kept the cuffed, bleeding traitor Perry Nakata by the front door for a doctor, got no answer, took them to the cell, found nothing in its hands to patch them with, and took them back to the door for another wait, five times over about six game minutes until a doctor happened by. The wait's end means into a cell: it is not asked for a second time."
	time_limit = 150 SECONDS

/datum/bot_scenario/fixes1112/doors/brig/nobody_comes/bleeding/post_spawn()
	..()
	prisoner.apply_damage(25, BRUTE, BODY_ZONE_L_LEG) //a limb with 20 brute or more bleeds (blood.dm), and the officer has nothing to patch it with

/datum/bot_scenario/fixes1112/doors/brig/nobody_comes/bleeding/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_pale()
	if(bm8_transcript_count("keeping them by the front door for Medical") >= 2)
		fail_reason = "took the prisoner back to the front door for a second wait for a doctor, after the first got no answer"
		return BOT_GYM_FAIL
	if(timer.timing)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/fixes1112/doors/brig/nobody_comes/bleeding/on_timeout()
	fail_reason = "[bm8_transcript_count("keeping them by the front door for Medical")] wait(s) for a doctor, and no sentence started at the time limit"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// The Warden's armory round with the shutters down (goals/warden_armory.dm armory_round, fin1205c)
// ---------------------------------------------------------------------------------------------

/// The armory's shutters shut (the Warden's routine keeps them so), the Warden in the corridor, a rack with a gun on it in the room behind.
/// The base type gives the shutters, a button outside (o) and one inside, and the room as the armory's stand-in; the Warden is handed the
/// armory round itself (a duty, so the round's own pick of where to go is what is judged). The hall is over 60 tiles on purpose: a bot
/// in a smaller place is "shut in" by the shutters, and one that is shut in plans a way through a shutter with its button in reach
/// (CanAStarPass(), bot_doors.dm), which a Warden at large never does: to it, shut shutters are a wall.
/datum/bot_scenario/duty/panel/armory_shutters/round
	name = "warden: an armory round with the shutters down presses the button and goes in to count, not 'no way to the floor'"
	desc = "fin1205c (Hippie Station), 15 of the Warden's 65 armory rounds in 12 shifts ended in 'no way to the floor - leaving it' (run1 Charlie Vasquez three times, run3 Noel Abernathy twice, Dana Petrov and others), the same target each time: (115,177), the armory's doorway, where the shutters and the armory's airlock stand. The round took the first tile of the armory it could get beside, and that was the doorway, so it walked to the shut shutters, found no way onto them and gave up; nothing in it ever pressed the button, though the header of warden_armory.dm says the round opens them for a reason of its own. The Warden here is outside with the shutters down: it presses the button, goes in and counts."
	time_limit = 60 SECONDS
	layout = list(
		"###########################",
		"#B.................########",
		"#..................########",
		"#................o.pqqqqqq#",
		"#..................########",
		"###########################")

/datum/bot_scenario/duty/panel/armory_shutters/round/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/armory_round")

/datum/bot_scenario/duty/panel/armory_shutters/round/setup()
	..()
	// As Hippie Station builds its armory's doorway: the shutters, a firedoor and the armory's glass airlock (access 3) on the one tile
	var/turf/doorway = first_marker("p")
	var/obj/machinery/door/airlock/security/glass/lock = place("p", new /obj/machinery/door/airlock/security/glass(doorway))
	lock.name = "Armory"
	lock.req_access = list(ACCESS_ARMORY)
	place("p", new /obj/machinery/door/firedoor(doorway))
	armory_room = room //what the round takes for the armory (my_armory()): the Warden's own area is the corridor
	var/list/inside = markers["q"]
	var/obj/structure/rack/rack = place("q", new /obj/structure/rack(inside[length(inside)]))
	new /obj/item/gun/energy/e_gun(rack.loc)

/datum/bot_scenario/duty/panel/armory_shutters/round/post_spawn()
	..()
	give_job_id(list(ACCESS_ARMORY, ACCESS_SECURITY, ACCESS_BRIG)) //a Warden's card opens the armory's airlock, not its shutters
	INVOKE_ASYNC(first_placed("p"), TYPE_PROC_REF(/obj/machinery/door, close)) //they stand open until the routine shuts them

/datum/bot_scenario/duty/panel/armory_shutters/round/issue_goal()
	var/obj/machinery/door/poddoor/D = first_placed("p")
	if(!D.density || D.operating)
		return //the round is asked for once they are down
	return ..()

/datum/bot_scenario/duty/panel/armory_shutters/round/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("ARMORY: first count"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/panel/armory_shutters/round/on_timeout()
	var/obj/machinery/door/poddoor/D = first_placed("p")
	fail_reason = "never counted the armory: the shutters were [D.density ? "still down" : "up"] at the time limit[bot_transcript_said("no way to") ? ", and the round had given up with \"no way to ...\"" : ""] ([goal_attempts] rounds started)"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/panel/armory_shutters/round/release_run()
	var/list/counts = GLOB.vars["bot_armory_counts"]
	counts -= REF(room)

/// Bot Shift night2 (Hippie Station), 16 give-ups in 12 shifts: the round's tile to count from is picked with the shutters down, when nothing in
/// there can be walked to, and it took the first tile of the armory there is. On Hippie Station that's the corner behind the portable
/// flashers. With the shutters up there was no way to it, and the Warden gave the walk up and radioed "Stuck in Armory".
/datum/bot_scenario/duty/panel/armory_shutters/round/corner
	name = "warden: an armory round that picked a corner there's no way to counts from a tile it can get to"
	desc = "As the round with the shutters down, but the tile it picked to count from is a corner of the armory it can stand beside but not get onto, as the corner behind the flashers. With the shutters up it counts from a tile it can walk to, and doesn't give the walk up or radio that it's stuck."
	layout = list(
		"###########################",
		"#B.................########",
		"#..................########",
		"#................o.pqqqqq##",
		"#########################k#",
		"###########################")

/datum/bot_scenario/duty/panel/armory_shutters/round/corner/setup()
	..()
	var/turf/T = first_marker("k")
	var/area/old_area = T.loc
	old_area.contents -= T
	room.contents += T
	T.change_area(old_area, room)

/datum/bot_scenario/duty/panel/armory_shutters/round/corner/issue_goal()
	var/obj/machinery/door/poddoor/D = first_placed("p")
	if(!D.density || D.operating || brain.current_goal)
		return
	goal_attempts++
	log_line("issuing the armory round to count from the walled-off corner")
	brain.assign_goal(new /datum/bot_goal/armory_round(room, first_marker("k")))

/datum/bot_scenario/duty/panel/armory_shutters/round/corner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/walk_up_to") || bot_transcript_said("Stuck in"))
		fail_reason = "gave up its walk to the corner"
		return BOT_GYM_FAIL
	return ..()

/// Bot Shift night2 run5, Vic Sorrento: the round's own pick of a tile to count from was the armory's first tile. On MetaStation that's boxed
/// in by the portable flashers, and the Warden gave its walk up and radioed "Stuck in Armory".
/datum/bot_scenario/duty/panel/armory_shutters/round/nearest
	name = "warden: an armory round counts from the tile nearest it, not the armory's first"
	desc = "The same armory with the shutters down, and a corner of it further off that comes first in the armory's own order. The round picks the tile nearest the Warden to count from."
	layout = list(
		"###########################",
		"#B.................########",
		"#..................########",
		"#................o.pqqqqq##",
		"#########################k#",
		"###########################")
	var/turf/picked

/datum/bot_scenario/duty/panel/armory_shutters/round/nearest/setup()
	..()
	var/turf/T = first_marker("k")
	var/area/old_area = T.loc
	old_area.contents -= T
	room.contents += T
	T.change_area(old_area, room)

/datum/bot_scenario/duty/panel/armory_shutters/round/nearest/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_goal/armory_round/G = brain.current_goal
	if(!picked && istype(G))
		picked = G.inside
		log_line("picked [COORD(picked)] to count from")
		var/turf/nearest = first_marker("q")
		if(picked != nearest)
			fail_reason = "picked [COORD(picked)], not the nearest tile [COORD(nearest)]"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift night1 run7, Dana Petrov: an officer let into Engineering, with no way back out by its own doors, took four calls in a row from
/// in there. Each one ended on "no path" at once, and it radioed "Responding to a call" after every give-up.
/datum/bot_scenario/shut_in_officer_call
	name = "security: an officer shut in where its ID doesn't open takes no call from outside, and radios nothing"
	desc = "An officer stands in a small room behind an Engineering door. Somebody outside shouts for Security: it takes no call and says nothing. With the door opened up to it, the same shout is a call it takes."
	job = "Security Officer"
	layout = list(
		"###############",
		"#B..#.........#",
		"#...D.........#",
		"#...#.........#",
		"###############")
	time_limit = 20 SECONDS
	var/mob/living/carbon/human/shouter
	var/called_at = 0
	var/opened_at = 0

/datum/bot_scenario/shut_in_officer_call/issue_goal()
	return

/datum/bot_scenario/shut_in_officer_call/post_spawn()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ENGINE)
	shouter = stand_in(locate(A.x + 7, A.y, A.z), "Shou Ter")
	ADD_TRAIT(shouter, TRAIT_PUSHIMMUNE, "bot_gym")

/datum/bot_scenario/shut_in_officer_call/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!called_at)
		if(world.time < start_time + 3 SECONDS || brain.current_goal)
			return BOT_GYM_PENDING
		called_at = world.time
		log_line("shout from outside, the door shut to it")
		brain.on_heard_security_call(shouter, "Help! Security!", FREQ_COMMON)
		return BOT_GYM_PENDING
	if(!opened_at)
		if(bot_transcript_said("trying /datum/bot_strategy/respond_to_call") || bot_transcript_said("Responding to a call"))
			fail_reason = "took a call from outside a room it can't get out of"
			return BOT_GYM_FAIL
		if(world.time < called_at + 4 SECONDS)
			return BOT_GYM_PENDING
		var/obj/machinery/door/airlock/A = first_placed("D")
		A.req_access = null
		opened_at = world.time
		brain.next_security_call_time = 0
		brain.shut_in_checked_at = -1000
		brain.shut_in_wide_until = 0
		brain.stroll_pocket = null
		brain.region_floods = null
		brain.no_path_memo = null
		log_line("door opened up to it, the same shout again")
		brain.on_heard_security_call(shouter, "Help! Security!", FREQ_COMMON)
		if(!istype(brain.current_goal, /datum/bot_goal/respond_to_call))
			fail_reason = "with the way open, it didn't take the call either: this proves nothing"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift night2 run8, Casey Nakamura: shut in Brig Control, an officer was sent to three calls for backup in a row, each from
/// somewhere it had no way to, and gave each up on "no path" at once.
/datum/bot_scenario/shut_in_officer_call/backup
	name = "security: an officer shut in where its ID doesn't open isn't sent to a call for backup outside"
	desc = "The same small room behind an Engineering door. A call for backup goes out from outside: it isn't sent. With the door opened up to it, the same call sends it."

/datum/bot_scenario/shut_in_officer_call/backup/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!called_at)
		if(world.time < start_time + 3 SECONDS || brain.current_goal)
			return BOT_GYM_PENDING
		called_at = world.time
		log_line("backup called from outside, the door shut to it")
		bot_dispatch_security_now(get_turf(shouter), shouter.name, shouter)
		return BOT_GYM_PENDING
	if(!opened_at)
		if(bot_transcript_said("trying /datum/bot_strategy/respond_to_call") || istype(brain.current_goal, /datum/bot_goal/respond_to_call))
			fail_reason = "sent to a call from outside a room it can't get out of"
			return BOT_GYM_FAIL
		if(world.time < called_at + 4 SECONDS)
			return BOT_GYM_PENDING
		var/obj/machinery/door/airlock/A = first_placed("D")
		A.req_access = null
		opened_at = world.time
		brain.next_security_call_time = 0
		brain.shut_in_checked_at = -1000
		brain.shut_in_wide_until = 0
		brain.stroll_pocket = null
		brain.region_floods = null
		brain.no_path_memo = null
		log_line("door opened up to it, the same call again")
		bot_dispatch_security_now(get_turf(shouter), shouter.name, shouter)
		if(!istype(brain.current_goal, /datum/bot_goal/respond_to_call))
			fail_reason = "with the way open, it wasn't sent either: this proves nothing"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING
