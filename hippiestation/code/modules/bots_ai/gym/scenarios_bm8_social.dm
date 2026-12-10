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
		"#..k..........#",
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

/// A crowbar in hand and no bag: at the console the crowbar is set down and the card comes out of the PDA a beat later, not in the same
/// instant (card_in_hand(), bot_hopping.dm: 65 instant_swaps at the ID console in a 12-shift batch, bm8a). The transfer is made.
/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/hands_full
	name = "asks: a HoP with a crowbar in hand and no bag sets it down and takes its card out a beat later, then makes the transfer"
	desc = "The HoP, its ID in its PDA, a crowbar in one hand and no bag, goes to the console with somebody's card. Making room for its own card and taking it out of the PDA are two moves, a beat apart. The card comes out as a Cook's."
	kit_hands = list(/obj/item/crowbar)
	forbidden_tells = list("tool_not_in_hand", "item_teleport", "equip_without_holding", "remote_pickup", "not_facing_target", "instant_swap")

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/hands_full/post_spawn()
	..()
	qdel(bot.back)

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/hands_full/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Done once the cards are out of the console and put away (each a move of its own after the job's set), not when the job's set
	if(transfer.done && other.assignment == "Cook" && !console.scan && !console.modify && !(other in bot.held_items) && !(own in bot.held_items))
		return BOT_GYM_PASS
	if(world.time > start_time + 35 SECONDS)
		fail_reason = "no transfer made (the card says [other.assignment])"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Bot Shift fire1207 run1, Dana Petrov (HoP), its bag full (21/21): after giving the access, it stood at the ID console with the other card in
/// hand for 17 s until the goal went quiet and was given up on, four times in the shift (2 m 57 s still at once). The transfer is made and the
/// goal ends, the card kept in hand to give back.
/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full
	name = "asks: a HoP with its bag and pockets full makes the transfer and gets on, not stood at the console till the goal goes quiet"
	desc = "The HoP, its ID in its PDA, its bag and both pockets full, takes somebody's card to the console and makes them a Cook. The other card has nowhere to go but its hand. The job's done and the cards are out of the console, and the goal ends, not given up on."
	forbidden_tells = list("instant_swap")

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/post_spawn()
	..()
	var/obj/item/storage/B = bot.back
	if(istype(B))
		for(var/i in 1 to 40)
			var/obj/item/clothing/mask/breath/M = new(bot)
			if(!SEND_SIGNAL(B, COMSIG_TRY_STORAGE_INSERT, M, bot, TRUE))
				qdel(M)
				break
	for(var/slot in list(ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
		if(!bot.get_item_by_slot(slot))
			bot.equip_to_slot_or_del(new /obj/item/flashlight(bot), slot)

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/process_transfer"))
		fail_reason = "gave up on the transfer[transfer.done ? " after making it (stood at the console)" : ""]"
		return BOT_GYM_FAIL
	if(transfer.done && other.assignment == "Cook" && !console.scan && !console.modify && bot_transcript_said("goal /datum/bot_goal/process_transfer succeeded"))
		return BOT_GYM_PASS
	if(world.time > start_time + 35 SECONDS)
		fail_reason = "no transfer made (the card says [other.assignment])"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Batch assess2: a HoP's bag full to the last space (21/21) had no room for even the other card, and it stood at the console three
/// minutes trying to put it away. The bag above still has room for a card.
/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/brim
	name = "asks: a HoP whose bag hasn't room for even a card makes the transfer and gets on, the card kept in hand to give back"
	desc = "As the one above, with the bag topped up with paper till nothing more goes in. The other card can't go in the bag, so it's kept in hand, and the goal ends in seconds."

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/brim/post_spawn()
	..()
	var/obj/item/storage/B = bot.back
	if(istype(B))
		for(var/i in 1 to 30)
			var/obj/item/paper/P = new(bot)
			if(!SEND_SIGNAL(B, COMSIG_TRY_STORAGE_INSERT, P, bot, TRUE))
				qdel(P)
				break

/// Full gym, the case above: its first brain tick came late on a busy server, its tidying up (the card into the PDA) ran halfway through
/// the transfer, and the transfer failed on the spot. Here the tidying up is due on every tick of the clicks at the console.
/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/brim/tidy_midway
	name = "asks: a HoP due to tuck its card into its PDA while at the ID console leaves it till the transfer's made"
	desc = "As the one above, with its card tidying (into the PDA, the PDA on) due on every tick while it clicks at the console. The transfer is made and the goal ends."

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/brim/tidy_midway/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(tidy_due)), 1)

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/brim/tidy_midway/proc/tidy_due()
	if(result != BOT_GYM_PENDING || QDELETED(brain))
		return
	if(brain.current_strategy && brain.current_step_index <= length(brain.current_strategy.steps) && istype(brain.current_strategy.steps[brain.current_step_index], /datum/bot_step/paced))
		brain.next_id_consolidation_check_time = 0
	addtimer(CALLBACK(src, PROC_REF(tidy_due)), 1)

/// The same with its clicks at the console cut off part way (a timer's call that finds the step's goal changed bows out, and nothing else
/// clicks): taken up again after half a minute and the transfer finished, not stood at for three minutes and given up (handle_goal()).
/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/clicks_cut
	name = "asks: a HoP whose clicks at the ID console stop part way takes them up again and finishes the transfer"
	desc = "Its clicks at the console are cut off once it's at them (the step's chain made to bow out). Within a minute it carries on, and the transfer is made and the goal ends."
	time_limit = 70 SECONDS
	var/cut_at = 0
	/// Fails if not done by this long after the start.
	var/deadline = 65 SECONDS
	/// Also leave the click as if asleep in it (in_click).
	var/leave_asleep = FALSE

/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/clicks_cut/check()
	if(!cut_at)
		var/datum/bot_strategy/S = brain.current_strategy
		var/datum/bot_step/step = (S && brain.current_step_index && brain.current_step_index <= length(S.steps)) ? S.steps[brain.current_step_index] : null
		if(istype(step, /datum/bot_step/paced/reassign_card))
			step.vars["goal_ref"] = "cut" //its next timer call bows out
			cut_at = world.time
			log_line("cut its clicks at the console")
	if(leave_asleep && cut_at && !bot_transcript_said("taking them up again"))
		var/datum/bot_strategy/S2 = brain.current_strategy
		var/datum/bot_step/held = (S2 && brain.current_step_index && brain.current_step_index <= length(S2.steps)) ? S2.steps[brain.current_step_index] : null
		if(istype(held, /datum/bot_step/paced/reassign_card) && ("in_click" in held.vars))
			held.vars["in_click"] = TRUE //as if a click slept and never came back (kept so: one in flight at the cut clears it)
	if(bot_transcript_said("giving up on /datum/bot_goal/process_transfer"))
		fail_reason = "gave up on the transfer after its clicks stopped"
		return BOT_GYM_FAIL
	if(transfer.done && other.assignment == "Cook" && !console.scan && !console.modify && bot_transcript_said("goal /datum/bot_goal/process_transfer succeeded"))
		return cut_at ? BOT_GYM_PASS : BOT_GYM_PENDING
	if(world.time > start_time + deadline)
		fail_reason = cut_at ? "stood at the console with its clicks stopped" : "never had its card in the console to cut the clicks at"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// The same with a click that never wakes (in_click left set, the chain cut): Bot Shift fc081208, five HoPs stood three minutes mid-click
/// with the cards just out of the console in their hands. Taken up again after a minute.
/datum/bot_scenario/bm8soc_hop_dropped_mid_transfer/bag_full/clicks_cut/asleep
	name = "asks: a HoP whose click at the ID console never wakes takes its clicks up again and finishes the transfer"
	desc = "Its clicks at the console are cut off once it's at them, with a click left as if asleep. Within about a minute and a half it carries on, and the transfer is made and the goal ends."
	time_limit = 100 SECONDS
	deadline = 95 SECONDS
	leave_asleep = TRUE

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
	var/own_clock = ("next_new_id_call" in brain.vars) //a call for a new ID has a clock of its own (bot_requests.dm), on a build that has it
	if(own_clock)
		brain.vars["next_new_id_call"] = 0
	brain.gym_scripted = FALSE
	var/went = brain.call_for(/datum/bot_request_kind/new_id, "HoP, I've lost my ID and I need a new one printed.")
	brain.gym_scripted = TRUE
	if(!went)
		return FALSE
	gaps += round(((own_clock ? brain.vars["next_new_id_call"] : brain.next_call_time) - world.time) / 600)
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

// ---------------------------------------------------------------------------------------------
// A call a doctor finds it has no way to (bot_requests.dm take_call(), bot_offer_request(), answer_call's on_give_up())
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run12 (MetaStation), Skyler Voss, Medical Doctor: Jamie Novak called for a medic from Secondary Starboard Maintenance
/// every five minutes. Each time the doctor took the call, found no way there inside that very step, said "Can't get in there. Somebody with
/// access, bring them to Medbay?", and then, as take_call() went on, "On my way to Secondary Starboard Maintenance for Jamie." and marked the call
/// taken, so no other doctor was ever asked. Four times in twenty minutes for one man; Remy Thackeray and Frankie Dunmore the same.
/datum/bot_scenario/chat/bm8soc_unreachable_call
	name = "call: a doctor with no way to the patient says so once, leaves the call for somebody who has, and never says it's on its way"
	desc = "A doctor in a big room, a patient shut in a closet behind a door the doctor's ID doesn't open. The patient calls for a medic: the doctor can't get there, says so, and the call isn't marked as taken by it, nor is it on its way. The patient calls again twelve seconds later: the doctor has said it can't get to them, and doesn't say it again."
	job = "Medical Doctor"
	time_limit = 50 SECONDS
	layout = list(
		"##############",
		"#B.........###",
		"#..........###",
		"#..........###",
		"#..........DC#",
		"#..........###",
		"#..........###",
		"#..........###",
		"##############")
	var/stage = 0
	var/datum/bot_request/first
	var/datum/bot_request/second
	var/gave_up_at = 0

/datum/bot_scenario/chat/bm8soc_unreachable_call/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_BRIG)
	A.req_one_access = null

/datum/bot_scenario/chat/bm8soc_unreachable_call/post_spawn()
	..()
	give_job_id(list(ACCESS_MEDICAL))

/// The patient's call for a medic, as heard_call() makes it, offered the way it offers it
/datum/bot_scenario/chat/bm8soc_unreachable_call/proc/call_for_medic()
	var/datum/bot_request_kind/medical/kind = locate() in GLOB.bot_request_kinds
	var/datum/bot_request/R = bot_new_request(kind, visitor, FREQ_MEDICAL, get_turf(visitor))
	log_line("the patient calls for a medic")
	bot_offer_request(R)
	return R

/// How many times it has said it can't get to them
/datum/bot_scenario/chat/bm8soc_unreachable_call/proc/cant_get_there_said()
	. = 0
	for(var/line in spoken())
		if(findtext(line, "get to you") || findtext(line, "get in there") || findtext(line, "No way through"))
			.++

/datum/bot_scenario/chat/bm8soc_unreachable_call/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			if(world.time > start_time + 2 SECONDS)
				first = call_for_medic()
				stage = 1
		if(1)
			if(!bot_transcript_said("giving up on /datum/bot_goal/answer_call"))
				return BOT_GYM_PENDING
			if(first.taken_by)
				fail_reason = "gave up on the call and left it marked as taken by it: nobody else will be asked"
				return BOT_GYM_FAIL
			gave_up_at = world.time
			stage = 2
		if(2)
			if(world.time < gave_up_at + 9 SECONDS) //a line takes a few seconds to type out
				return BOT_GYM_PENDING
			for(var/line in spoken())
				if(findtext(line, "On my way") || findtext(line, "heading to") || findtext(line, "Got it"))
					fail_reason = "said it was on its way to somebody it had just said it couldn't get to: [jointext(spoken(), " / ")]"
					return BOT_GYM_FAIL
			if(!cant_get_there_said())
				fail_reason = "never said it couldn't get there"
				return BOT_GYM_FAIL
			// Five minutes on, as it was at Secondary Starboard Maintenance: the two minutes it remembers there being no way into a room are up
			brain.no_way_into = null
			second = call_for_medic()
			stage = 3
			gave_up_at = world.time
		if(3)
			if(world.time < gave_up_at + 10 SECONDS)
				return BOT_GYM_PENDING
			var/gave_up = 0
			for(var/line in transcript)
				if(findtext(line, "giving up on /datum/bot_goal/answer_call"))
					gave_up++
			if(gave_up < 2)
				fail_reason = "never took the second call, so it proved nothing about saying it twice"
				return BOT_GYM_FAIL
			if(cant_get_there_said() > 1)
				fail_reason = "said it couldn't get to them a second time: [jointext(spoken(), " / ")]"
				return BOT_GYM_FAIL
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/bm8soc_unreachable_call/on_timeout()
	fail_reason = "stalled at stage [stage]"
	return BOT_GYM_FAIL

/datum/bot_scenario/chat/bm8soc_unreachable_call/release_run()
	for(var/datum/bot_request/R as anything in GLOB.bot_requests.Copy())
		if(R.caller_ref?.resolve() == visitor)
			GLOB.bot_requests -= R
	return ..()

/// The same, with a paramedic whose ID does open the door a bit further off: the doctor that can't get there leaves the call for it, and it goes.
/datum/bot_scenario/chat/bm8soc_unreachable_call/next_one
	name = "call: the nearest doctor with no way to the patient leaves the call for one that has, and that one goes"
	desc = "The doctor nearest the patient can't open the door the patient's shut in behind; a paramedic further off can. Before the fix the call was left marked as taken by the doctor that couldn't, and nobody else was asked: the patient was never reached."
	layout = list(
		"##############",
		"#p.........###",
		"#..........###",
		"#.........B###",
		"#..........DC#",
		"#..........###",
		"#..........###",
		"#..........###",
		"##############")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/paramedic

/datum/bot_scenario/chat/bm8soc_unreachable_call/next_one/post_spawn()
	..()
	paramedic = second_bot(first_marker("p"), "Pam Paramedic")
	paramedic.mind.assigned_role = "Paramedic"
	var/obj/item/card/id/card = new(paramedic)
	card.registered_name = paramedic.real_name
	card.assignment = "Paramedic"
	card.access = list(ACCESS_MEDICAL, ACCESS_BRIG)
	paramedic.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/chat/bm8soc_unreachable_call/next_one/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(stage == 0)
		if(world.time > start_time + 2 SECONDS)
			first = call_for_medic()
			stage = 1
		return BOT_GYM_PENDING
	if(QDELETED(paramedic))
		fail_reason = "the paramedic is gone"
		return BOT_GYM_FAIL
	// The paramedic next to the patient, or the door opened for it
	if(get_dist(paramedic, visitor) <= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/bm8soc_unreachable_call/next_one/on_timeout()
	fail_reason = first?.taken_by ? "the call was left marked as taken by the doctor that couldn't get there, and the paramedic who could was never asked" : "the paramedic never got to the patient"
	return BOT_GYM_FAIL

/// Bot Shift bm8a run5: a raider with no ID bolted three command doors open on its way into the Captain's Office (dropping bolts so it
/// stays open) and then counted all three as shut behind it: open, and its ID doesn't open them, so going through was following
/// somebody in. It was "shut in", hacked its way further in, into the Captain's Quarters, to get out, and strolled the office for twenty
/// minutes (Ollie Strand). Bolted open, a door can't shut: it's the way out.
/datum/bot_scenario/raider_shut_in/back_the_way_it_came/bolted_open
	name = "social: a raider counts a door it bolted open behind it as its way out, not as shut"
	desc = "Between two command airlocks its ID doesn't open, a raid just ended, set off from the hallway beyond the far one. The far one stands open, bolted. A step across the room, then it isn't shut in: no strolls round the room it's in, no breaking out, no call for somebody to open up."
	layout = list(
		"####################",
		"#..D.Bk.....Dhhhhho#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"#############hhhhhh#",
		"####################")
	time_limit = 30 SECONDS
	max_goal_attempts = 1

/datum/bot_scenario/raider_shut_in/back_the_way_it_came/bolted_open/setup()
	..()
	var/obj/machinery/door/airlock/far
	for(var/obj/machinery/door/airlock/A in placed["D"])
		if(!far || A.x > far.x)
			far = A
	far.density = FALSE
	far.set_opacity(FALSE)
	far.locked = TRUE
	far.update_icon()
	far.air_update_turf(TRUE)
	var/area/hallway/bot_gym/hall = new
	for(var/turf/T as anything in markers["h"] + markers["o"])
		var/area/old_area = T.loc
		old_area.contents -= T
		hall.contents += T
		T.change_area(old_area, hall)
	GLOB.sortedAreas |= hall //made now, not at round start: path_engine_send_hubs() looks for hallways there
	GLOB.path_engine_hubs_told_at = null //the engine hears of hallways every 5 minutes (path_engine_tell_hubs()): this one now

/datum/bot_scenario/raider_shut_in/back_the_way_it_came/bolted_open/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("k"))

/datum/bot_scenario/raider_shut_in/back_the_way_it_came/bolted_open/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("shut in here") || bot_transcript_said("shut in where it broke in"))
		fail_reason = "counted the door it bolted open as shut: shut in"
		return BOT_GYM_FAIL
	if(bot_transcript_said("called for a locked in"))
		fail_reason = "radioed for somebody to let it out"
		return BOT_GYM_FAIL
	if(world.time - start_time < 10 SECONDS)
		return BOT_GYM_PENDING
	if(brain.is_shut_in(TRUE))
		fail_reason = "shut in, the bolted door counted as shut"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
