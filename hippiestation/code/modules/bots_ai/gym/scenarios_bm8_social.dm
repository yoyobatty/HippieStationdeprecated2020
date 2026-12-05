// Bot gym scenarios from the 2026-12-05 bot round (bm8), area social: talk, radio, requests, favours, chaos and greytide.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Calls to be let out, made once for a door (bot_requests.dm call_for())
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run4: five officers stood outside one cuffed cook's room, and each radioed "Kitchen, open up please: I've got Terry Mwangi
/// cuffed in there and my ID won't get me in." every two minutes: twelve calls in five minutes for one door. A person who has heard a call
/// for a door doesn't make it again.
/datum/bot_scenario/bm8soc_let_out_once
	name = "requests: three of them outside one shut door, only the first calls to have it opened; one at another door still does"
	desc = "Three bots in a room with two doors. The bot calls on the radio to have door 1 opened, a second bot at the same door a moment later (it heard the call: it holds its tongue, as the officers outside the Kitchen should have), and a third for door 2 (a different door: its own call goes out). Before the fix all three made their calls."
	job = "Security Officer"
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#..D..#",
		"#B.C.E#",
		"#..D..#",
		"#######")
	var/mob/living/carbon/human/second
	var/mob/living/carbon/human/third
	var/stage = 0
	var/list/made = list()

/datum/bot_scenario/bm8soc_let_out_once/post_spawn()
	second = second_bot(first_marker("C"), "Sec Ond")
	third = second_bot(first_marker("E"), "Thi Rd")

/datum/bot_scenario/bm8soc_let_out_once/make_goal()
	return null

/// One of them makes the call a brain makes when it can't get in: call_for() keeps a scripted bot quiet, as it does for any gym bot.
/datum/bot_scenario/bm8soc_let_out_once/proc/call_to_open(mob/living/carbon/human/who, obj/machinery/door/airlock/door)
	var/datum/bot_brain/B = who.bot_brain
	B.gym_scripted = FALSE
	var/went = B.call_for(/datum/bot_request_kind/let_out, "Open up please: I've got somebody cuffed in there and my ID won't get me in.", list(door))
	B.gym_scripted = TRUE
	made[who.real_name] = went ? 1 : 0
	log_line("[who.real_name] calls for [door.x],[door.y]: [went ? "it goes out" : "held its tongue"]")

/datum/bot_scenario/bm8soc_let_out_once/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/doors = placed["D"]
	if(length(doors) < 2)
		fail_reason = "the arena has [length(doors)] doors"
		return BOT_GYM_FAIL
	if(stage == 0 && world.time > start_time + 2 SECONDS)
		stage = 1
		call_to_open(bot, doors[1])
	else if(stage == 1 && world.time > start_time + 3 SECONDS)
		stage = 2
		call_to_open(second, doors[1])
	else if(stage == 2 && world.time > start_time + 4 SECONDS)
		stage = 3
		call_to_open(third, doors[2])
	else if(stage == 3 && world.time > start_time + 6 SECONDS)
		if(!made[bot.real_name])
			fail_reason = "the first call for the door didn't go out"
			return BOT_GYM_FAIL
		if(made[second.real_name])
			fail_reason = "the second bot called for a door that had just been called for"
			return BOT_GYM_FAIL
		if(!made[third.real_name])
			fail_reason = "the third bot's call was held back, though it was for another door"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A new ID, answered once (bot_hopping.dm, bot_requests.dm take_call())
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run1, Emery Haldane (HoP): asked for a new card or for access, it said "Let me see." (the generic acknowledgement of a
/// call) and about three seconds later "Ok give me a minute and i'll have a card for you.": two replies to one question, five times in ten minutes.
/datum/bot_scenario/chat/hop_new_id/one_answer
	name = "asks: the HoP asked for a new ID says one thing back (what it's going to do), not 'Let me see.' first"
	desc = "The same as the plain new-ID scenario, and the HoP never says one of the stock acknowledgements ('Hang on.', 'Sure, one sec.', 'Let me see.') in front of its own answer."

/datum/bot_scenario/chat/hop_new_id/one_answer/check()
	for(var/line in spoken())
		if(line in list("Hang on.", "Sure, one sec.", "Let me see."))
			fail_reason = "said \"[line]\" and then answered"
			return BOT_GYM_FAIL
	return ..()

// ---------------------------------------------------------------------------------------------
// Greytide and the departments (bot_departments.dm)
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run5: Drew Halvorsen, Micah Pemberton, Skyler Voss and Bailey Rourke "put Virology Exterior Airlock right" 40 times in the
/// shift, about 25 seconds apart, as somebody pressed the access button for it each time. Hippie's Virology console is five tiles off that door,
/// and bot_cycled_airlock() looked only four tiles round it.
/datum/bot_scenario/cycled_airlock_left_alone/far_console
	name = "doors: the door a cycling airlock's console works isn't taken for a department bolted open when the console is far off"
	desc = "The same as the plain test, with the console nine tiles from the outer door (Hippie's Virology: five). The console's two doors still aren't counted as doors to put right, and a plain door still is."
	layout = list(
		"###############",
		"#B..i.......e.#",
		"#..c..........#",
		"#.........p...#",
		"###############")

/// Bot Shift fin1205c run1, Robin Castellanos (Bartender): "gave up on tide/raid 4 times and never managed it", in 35 ms each time, at 08:46:55,
/// 08:47:41, 08:48:31 and 08:48:54 (a quarter-hour of game time between them). The raid's memory of what it found (no way to the gloves, no screwdriver
/// or multitool to be had) lasts ten game-minutes, which is 43 seconds of the batch's wall clock: it was up just as the bot came to the next one.
/// The memory is longer each time it gave up now: ten minutes, then twenty, then forty.
/datum/bot_scenario/raid/no_kit/backs_off
	name = "dept: a greytider's raid that found no way in is put off for longer the second time, when the first memory has run out"
	desc = "Gloves behind a door its ID doesn't open and nothing to open it with. It gives up and remembers it for about ten minutes. The memory is cleared (the ten minutes have gone by) and it raids again, the same way, and gives up again: this time it is put off for longer than ten. Before the fix it was ten minutes every time."
	max_goal_attempts = 1
	time_limit = 30 SECONDS
	var/stage = 0

/datum/bot_scenario/raid/no_kit/backs_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/gave_up = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/tide/raid"))
			gave_up++
	if(stage == 0)
		if(gave_up < 1)
			return BOT_GYM_PENDING
		stage = 1
		var/first = brain.raid_kit_out_of_reach_until - world.time
		log_line("the first give-up is remembered for [round(first / 600, 0.1)] minutes")
		if(first > 15 MINUTES)
			fail_reason = "the first give-up is remembered for [round(first / 600, 0.1)] minutes"
			return BOT_GYM_FAIL
		brain.raid_kit_out_of_reach_until = 0 //ten minutes gone by
		brain.raid_unreachable = null
		brain.assign_goal(new /datum/bot_goal/tide/raid(/obj/item/clothing/gloves/color/yellow))
		return BOT_GYM_PENDING
	if(gave_up < 2)
		return BOT_GYM_PENDING
	var/second = brain.raid_kit_out_of_reach_until - world.time
	log_line("the second give-up is remembered for [round(second / 600, 0.1)] minutes")
	if(second < 15 MINUTES)
		fail_reason = "the second give-up is remembered for [round(second / 600, 0.1)] minutes, no longer than the first"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// The HoP's own card (bot_hopping.dm)
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run1, Emery Haldane (HoP): working through four transfers at the ID console, its own card out of its PDA for the console,
/// a red alert ("dropping process_transfer - red alert", 08:46:45) took it off the job half way; from then on it had no ID: routes planned with
/// "id=none, access=none", no way into its own office to the console, 19 promises of a new card to others and none made, and "I can't get the
/// door open from in here" in its own office. It was the same HoP asked for a new card five and six times in a shift by the same four crew.
/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer
	name = "asks: a HoP taken off a transfer half way through has its own ID back on it, not left in the console"
	desc = "The HoP, its ID in its PDA, goes to the console with somebody's card to be given a job. Once its own card is in the console, something that can't wait takes it off the job (a red alert). A few seconds on it has its own card back on it, and the console is empty. Before the fix its card stayed where it was."
	job = "Head of Personnel"
	time_limit = 40 SECONDS
	max_goal_attempts = 1 //the drop is the end of it: whether the duty sets it going again is for the game to say
	layout = list(
		"###########",
		"#B.......I#",
		"#..X......#",
		"###########")
	var/obj/machinery/computer/card/console
	var/obj/item/card/id/own
	var/obj/item/card/id/other
	var/datum/bot_transfer/transfer
	var/dropped_at = 0

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/setup()
	console = place("I", new /obj/machinery/computer/card(first_marker("I")))

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/post_spawn()
	own = give_job_id(list(ACCESS_CHANGE_IDS, ACCESS_HEADS, ACCESS_HOP))
	// The way the batch's HoPs wear it: the ID in a PDA in the ID slot ("putting ... ID Card into PDA to save space")
	bot.temporarilyRemoveItemFromInventory(own)
	var/obj/item/pda/P = new(bot)
	P.id = own
	own.forceMove(P)
	bot.equip_to_slot_or_del(P, ITEM_SLOT_ID)
	brain.gym_scripted = FALSE
	other = new /obj/item/card/id(first_marker("X"))
	other.registered_name = "Pat Cook"
	other.assignment = "Assistant"
	other.update_label()
	transfer = new(other, "Cook", null)

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/make_goal()
	return new /datum/bot_goal/process_transfer(transfer)

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/release_run()
	qdel(transfer)
	return ..()

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!dropped_at)
		if(console.scan == own) //its own card is in the console: the red alert comes now
			dropped_at = world.time
			brain.drop_goals("red alert")
			log_line("dropped what it was doing with its own card in the console")
		else if(world.time > start_time + 25 SECONDS)
			fail_reason = "never put its card in the console, so the scenario tests nothing"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(world.time < dropped_at + 6 SECONDS)
		return BOT_GYM_PENDING
	if(bot.get_idcard(FALSE) == own || bot.get_idcard(TRUE) == own)
		return BOT_GYM_PASS
	fail_reason = "its own ID isn't on it: [own.loc ? "it's in [own.loc]" : "nowhere"][console.scan == own ? ", the console still has it as the card that logs in" : ""]"
	return BOT_GYM_FAIL

/// Bot Shift fin1205c run1: Devon Whitfield, Sasha Brennan, Kai Lindqvist and Candy each called for a new ID every five minutes for the whole
/// shift (24 calls in the run, the same two lines of words), and in run5 Elliot Mbeki, the HoP, promised five cards, made two, and said "Sorry,
/// I couldn't get a card made" to the other three, fetching the box of spares each time with nothing in it.
/datum/bot_scenario/bm8soc_new_id_asked_less_and_less
	name = "asks: somebody who keeps asking the HoP for a new ID waits longer each time, and not at all once told no"
	desc = "A bot with no ID calls for a new one and, with the time between calls let go by each time, calls twice more: the wait after the second call is longer than after the first and the third longer again (5, 10, 20 minutes). Told by the HoP that no card can be made, it doesn't call again. Before the fix it was five minutes every time."
	job = "Assistant"
	time_limit = 20 SECONDS
	layout = list(
		"#########",
		"#B.....H#",
		"#########")
	var/mob/living/carbon/human/hop
	var/stage = 0
	var/list/gaps = list()

/datum/bot_scenario/bm8soc_new_id_asked_less_and_less/post_spawn()
	hop = second_bot(first_marker("H"), "Hop Per")
	hop.mind.assigned_role = "Head of Personnel"

/datum/bot_scenario/bm8soc_new_id_asked_less_and_less/make_goal()
	return null

/// One more call, the time since the last let go by (what the clock would do in minutes) and the old call off the books.
/datum/bot_scenario/bm8soc_new_id_asked_less_and_less/proc/ask_again()
	for(var/datum/bot_request/R as anything in GLOB.bot_requests.Copy())
		if(R.caller_ref?.resolve() == bot)
			GLOB.bot_requests -= R
	brain.next_call_time = 0
	brain.gym_scripted = FALSE
	var/went = brain.call_for(/datum/bot_request_kind/new_id, "HoP, I've lost my ID and I need a new one printed.")
	brain.gym_scripted = TRUE
	if(!went)
		return FALSE
	gaps += round((brain.next_call_time - world.time) / 600)
	return TRUE

/datum/bot_scenario/bm8soc_new_id_asked_less_and_less/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 2 SECONDS)
		return BOT_GYM_PENDING
	if(stage < 3)
		if(!ask_again())
			fail_reason = "call [stage + 1] didn't go out at all"
			return BOT_GYM_FAIL
		stage++
		return BOT_GYM_PENDING
	log_line("minutes to the next call after each: [jointext(gaps, ", ")]")
	if(gaps[2] <= gaps[1] || gaps[3] <= gaps[2])
		fail_reason = "minutes to the next call after each of three: [jointext(gaps, ", ")], not longer each time"
		return BOT_GYM_FAIL
	if("no_new_id_until" in brain.vars)
		brain.vars["no_new_id_until"] = world.time + 15 MINUTES //told no
		if(ask_again())
			fail_reason = "called again after being told no card could be made"
			return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/chat/hop_new_id/box_empty
	name = "asks: a HoP out of blank cards says so to the next who asks, not that a card's coming up"
	desc = "The new-ID scenario with the box of spare IDs empty. The first to ask is promised a card and told sorry when there's none in the box; the second, forty seconds on, is told straight off that there's no card to be made, not promised one again."
	time_limit = 60 SECONDS

/datum/bot_scenario/chat/hop_new_id/box_empty/setup()
	..()
	for(var/obj/item/storage/box/ids/box in placed["X"])
		for(var/obj/item/card/id/card in box)
			qdel(card)

/datum/bot_scenario/chat/hop_new_id/box_empty/post_spawn()
	..()
	var/obj/item/card/id/worn = bot.get_idcard(FALSE)
	if(worn)
		worn.registered_name = bot.real_name //a gym ID has no name on it, and the HoP took it for a blank to make the new card out of
		worn.update_label()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "HOP, I need a new ID please, I lost mine"), 40 SECONDS)

/datum/bot_scenario/chat/hop_new_id/box_empty/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/promises = 0
	var/refused = FALSE
	for(var/line in spoken())
		if(findtext(line, "card coming up") || findtext(line, "give me a minute") || findtext(line, "print you a new one"))
			promises++
		if(findtext(line, "out of blank") || findtext(line, "No spare cards") || findtext(line, "box is empty"))
			refused = TRUE
	if(promises > 1)
		fail_reason = "promised a card a second time with nothing in the box to make it from: [jointext(spoken(), " / ")]"
		return BOT_GYM_FAIL
	if(refused)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/hop_new_id/box_empty/on_timeout()
	fail_reason = "the second to ask wasn't told there are no cards: [length(spoken()) ? "said [jointext(spoken(), " / ")]" : "said nothing"]"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A doctor called in behind Security's doors (bot_requests.dm doorstep_nearest())
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run12 (MetaStation): Skyler Voss, a doctor, answered a call to Elliot Mbeki down in cuffs inside Customs. The way to Customs'
/// own door wasn't one it could plan, so doorstep_nearest() took the next Security door it could walk to, Medbay's own checkpoint, forty tiles from
/// Customs, and it stood in Medbay Storage for 75 seconds saying "Security, I'm at your door for the prisoner. Let me in?".
/datum/bot_scenario/fixes1112/doors/bm8soc_doctor_far_door
	name = "call: a doctor who can't get to the patient's own door doesn't ask a Security door across the station to let it in"
	desc = "A patient in a small Security room whose door opens on a hallway of its own that the doctor can't get to, and a second Security door right by the doctor that leads to somewhere else in Security, twenty-odd tiles from the patient. The doctor's ID opens neither. Before the fix it went to the second door and radioed to be let in for a prisoner nobody there had; now it gives the call up (the patient is no concern of that door)."
	job = "Medical Doctor"
	time_limit = 40 SECONDS
	max_goal_attempts = 1
	layout = list(
		"########################################",
		"#B.........#############################",
		"#..........#############################",
		"#..........#sssssssssssssss#hhhhh#qqqqq#",
		"#..........asssssssssssssss#hhhhhbqqqqq#",
		"#..........#sssssssssssssss#hhhhh#qqqqq#",
		"#..........#############################",
		"#..........#############################",
		"########################################")
	var/mob/living/carbon/human/patient
	var/area/bot_gym/fixes1112_sec/sec

/datum/bot_scenario/fixes1112/doors/bm8soc_doctor_far_door/setup()
	sec = move_into(new /area/bot_gym/fixes1112_sec, list("a", "b", "s", "q"))
	airlock_on("a", list(ACCESS_BRIG), "Checkpoint Door")
	airlock_on("b", list(ACCESS_BRIG), "Customs Door")

/datum/bot_scenario/fixes1112/doors/bm8soc_doctor_far_door/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	patient = stand_in(first_marker("q"), "Pat Prisoner")
	patient.apply_damage(30, BRUTE, BODY_ZONE_CHEST)

/datum/bot_scenario/fixes1112/doors/bm8soc_doctor_far_door/make_goal()
	var/datum/bot_request_kind/medical/kind = locate() in GLOB.bot_request_kinds
	return new /datum/bot_goal/answer_call(bot_new_request(kind, patient, FREQ_MEDICAL, get_turf(patient)))

/datum/bot_scenario/fixes1112/doors/bm8soc_doctor_far_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("let me in?") || bot_transcript_said("at Security's door"))
		fail_reason = "went to a Security door [get_dist(first_placed("a"), patient)] tiles from the patient and asked to be let in there"
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/answer_call"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/fixes1112/doors/bm8soc_doctor_far_door/on_timeout()
	fail_reason = "neither asked to be let in nor gave the call up"
	return BOT_GYM_FAIL

/datum/bot_scenario/fixes1112/doors/bm8soc_doctor_far_door/release_run()
	for(var/datum/bot_request/R as anything in GLOB.bot_requests.Copy())
		if(R.caller_ref?.resolve() == patient)
			GLOB.bot_requests -= R
	return ..()
