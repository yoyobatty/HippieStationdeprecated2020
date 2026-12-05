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
