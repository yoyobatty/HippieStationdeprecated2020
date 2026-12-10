// Bot gym scenarios from the 2026-12-01 bot review, area "social": speech, requests, asks, favours, collaboration, witnesses, chaos, greytide and pranks.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Being walked into (bot_chatter.dm walked_into_by())
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1: "Sorry.", "Oh, sorry.", "Go ahead." and "My bad." were 2,311 of the crew's 14,270 lines, and one bot said "Sorry." twelve times in
/// ten minutes. Somebody says it to the odd person who bumps them, not to every bump.
/datum/bot_scenario/chat/bump_apologies
	name = "social: walked into forty times, a bot steps aside every time and says sorry now and then, not every time"
	desc = "A crew member walks into the bot forty times in a few seconds (each a step aside for them, as living/MobBump() asks of it). It gives way every time, and says sorry at most once in the first couple of minutes, where it used to say it a quarter of the time (about ten of forty) in four stock lines."
	layout = list(
		"#############",
		"#...........#",
		"#..B..C.....#",
		"#...........#",
		"#...........#",
		"#############")
	time_limit = 12 SECONDS
	var/says = 0
	var/bumps = 0

/datum/bot_scenario/chat/bump_apologies/post_spawn()
	..()
	RegisterSignal(bot, COMSIG_MOB_SAY, PROC_REF(count_say))
	addtimer(CALLBACK(src, PROC_REF(bump_it)), 2 SECONDS)

/datum/bot_scenario/chat/bump_apologies/proc/count_say(datum/source, list/speech_args)
	SIGNAL_HANDLER
	says++

/// Walks into it from its west side, over and over (walked_into_by()'s own second between bumps is let by: it's the apology's gap that's tested).
/datum/bot_scenario/chat/bump_apologies/proc/bump_it()
	if(result != BOT_GYM_PENDING || QDELETED(bot) || QDELETED(visitor))
		return
	for(var/i in 1 to 40)
		brain.last_made_way = 0
		var/turf/beside = get_step(bot, WEST)
		if(!beside || beside.density)
			beside = get_step(bot, EAST)
		if(!beside || beside.density)
			continue
		visitor.forceMove(beside)
		brain.walked_into_by(visitor)
		bumps++

/datum/bot_scenario/chat/bump_apologies/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bumps)
		return BOT_GYM_PENDING
	if(says > 1)
		fail_reason = "said something [says] times in [bumps] bumps"
		return BOT_GYM_FAIL
	return world.time > start_time + 6 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/bump_apologies/on_timeout()
	fail_reason = bumps ? "timed out" : "never got bumped"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A delivered crate under its MULE (bot_collabs.dm collect_delivery)
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1, runs 2 and 8: the MULE sets a crate down on its own tile and sits there a while; the crate won't open with it stood on it (closets.dm
/// can_open()). Three crew went for the glass sheets crate at Medbay's beacon four times each in ten minutes, each time "interact" failed.
/datum/bot_scenario/duty/collect_under_mule
	name = "social: a delivered crate with the MULE still stood on it is left, then unpacked once it's gone"
	desc = "Silver for Science is on the floor under the MULE that set it down. The scientist leaves it be while the MULE's there (no goal on it, nothing given up for two minutes), and opens it and takes the silver out once the MULE has driven off."
	duty_type = /datum/bot_duty/collect_delivery
	job = "Scientist"
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#B....Q..#",
		"##########")
	var/obj/structure/closet/crate/crate
	var/mob/living/simple_animal/bot/mulebot/mule
	var/leaves_at

/datum/bot_scenario/duty/collect_under_mule/setup()
	arena_area.department = "science"
	mule = new(first_marker("Q"))
	mule.auto_return = FALSE
	mule.home_destination = null
	crate = new(get_turf(mule))
	crate.name = "silver sheets crate"
	new /obj/item/stack/sheet/mineral/silver(crate, 20)
	GLOB.bot_delivered_crates[crate] = list("science", null)

/datum/bot_scenario/duty/collect_under_mule/post_spawn()
	leaves_at = world.time + 12 SECONDS

/datum/bot_scenario/duty/collect_under_mule/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_turf(mule) == get_turf(crate))
		if(istype(brain.current_goal, /datum/bot_goal/unpack_crate) || LAZYACCESS(brain.unpack_blocked, REF(crate)))
			fail_reason = "went for the crate with the MULE stood on it, and it wouldn't open"
			return BOT_GYM_FAIL
		if(world.time >= leaves_at)
			mule.forceMove(get_step(mule, EAST)) //driven off
		return BOT_GYM_PENDING
	// The silver's out of it. Crates are shut again after, and a busy gym's check could miss the moment it stood open (full gym 20).
	var/silver_in = locate(/obj/item/stack/sheet/mineral/silver) in crate
	if(!(crate in GLOB.bot_delivered_crates) && !silver_in)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/collect_under_mule/on_timeout()
	fail_reason = (locate(/obj/item/stack/sheet/mineral/silver) in crate) ? "never took the silver out once the MULE had gone" : "took the silver out but left it on the list"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/collect_under_mule/release_run()
	GLOB.bot_delivered_crates -= crate
	return ..()

// ---------------------------------------------------------------------------------------------
// Greytide: armed, then on with it (goals/greytide.dm arm_up/on_success())
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1: 98 arm-ups, 23 followed by a spree, a shove or a pickpocket within 90 seconds. The duty looks again 30-90 s on, by which time
/// the toolbox had been put away or left on a table, and the next look sent it for another one.
/datum/bot_scenario/duty/greytide/armed_then_straight_on
	name = "social: a tider that's just armed itself goes straight on to smashing, it isn't left holding a toolbox for the duty's next look"
	desc = "An assistant out for trouble with nothing on it, and a toolbox on the table. The duty is asked once, as a real one looks only every 30 to 90 seconds. It fetches the toolbox and on its own goes on to the room, where it used to stand about with the toolbox until the next look."
	layout = list(
		"############",
		"#B.T...www.#",
		"#......www.#",
		"#........V.#",
		"############")
	time_limit = 25 SECONDS
	var/duty_asked = FALSE

/// Once: the duty's next look is a minute off, not the harness's next second.
/datum/bot_scenario/duty/greytide/armed_then_straight_on/issue_goal()
	if(duty_asked)
		return
	duty_asked = TRUE
	..()

/datum/bot_scenario/duty/greytide/armed_then_straight_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.things_smashed >= 1 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/greytide/armed_then_straight_on/on_timeout()
	fail_reason = brain.mischief_weapon() ? "armed up and then stood about with it until the duty's next look" : "never got a weapon"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Holding a door for somebody who isn't coming (bot_requests.dm hold_door)
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1: 167 of 366 door holds went the whole 45 seconds. The one let out had a thief's errand of its own and wandered off.
/datum/bot_scenario/fixes1112/hold_door/not_coming
	name = "social: holds a door open for somebody shut in who doesn't come, and lets it go after a few seconds"
	desc = "The bot has opened a door and holds it from the south for somebody shut in, who stays where they are. It waits a few seconds, as anybody would, and then lets the door go. It used to stand there the whole 45 seconds."
	time_limit = 30 SECONDS

/datum/bot_scenario/fixes1112/hold_door/not_coming/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time <= start_time + 3 SECONDS)
		return BOT_GYM_PENDING
	if(!istype(brain.current_goal, /datum/bot_goal/hold_door))
		if(world.time <= start_time + 8 SECONDS)
			fail_reason = "let the door go inside eight seconds: it didn't give them a chance to come"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(world.time > start_time + 22 SECONDS)
		fail_reason = "still holding the door, 22 seconds on, with nobody coming"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A conversation whose line is kept back (bot_threads.dm say_line(), bot_chatter.dm make_small_talk())
// ---------------------------------------------------------------------------------------------

/// bot_say() keeps back a line the bot has said lately (worth_saying()), and the conversation went on regardless: "Go on." and the punchline came
/// after a setup nobody had heard, and the game log said "said" for all of it.
/datum/bot_scenario/conversation_kept_back
	name = "social: a conversation whose first line is kept back as a repeat ends there, and isn't answered"
	desc = "Two crew stand together and one starts on a joke it has told lately (every one of them is in its said-lately list). That line is kept back, so nothing was said and the other one has nothing to answer: no \"Go on.\", no punchline, and no conversation left."
	layout = list(
		"#######",
		"#B.b..#",
		"#######")
	time_limit = 14 SECONDS
	var/mob/living/carbon/human/other
	var/says = 0
	var/started = FALSE

/datum/bot_scenario/conversation_kept_back/issue_goal()
	return

/datum/bot_scenario/conversation_kept_back/post_spawn()
	other = second_bot(first_marker("b"), "Ray Listener")
	for(var/mob/living/carbon/human/H in list(bot, other))
		if("speech_rules_in_gym" in H.bot_brain.vars)
			H.bot_brain.vars["speech_rules_in_gym"] = TRUE
	brain.threads_in_gym = TRUE
	brain.thread_topic_wanted = "joke"
	// Every way it can open any of them: said a moment ago
	for(var/list/J in GLOB.bot_jokes)
		for(var/lead in list("Heard a good one. ", "Okay, okay. ", ""))
			LAZYSET(brain.said_lately, "[lead][J[1]]", world.time + 90 SECONDS)
	RegisterSignal(other, COMSIG_MOB_SAY, PROC_REF(count_say))
	addtimer(CALLBACK(src, PROC_REF(begin)), 2 SECONDS)

/datum/bot_scenario/conversation_kept_back/proc/count_say(datum/source, list/speech_args)
	SIGNAL_HANDLER
	says++

/datum/bot_scenario/conversation_kept_back/proc/begin()
	if(result != BOT_GYM_PENDING || QDELETED(bot) || QDELETED(other))
		return
	started = brain.start_thread(other)

/datum/bot_scenario/conversation_kept_back/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started)
		return BOT_GYM_PENDING
	if(says)
		fail_reason = "the other one answered a line nobody had said ([says] lines)"
		return BOT_GYM_FAIL
	if(brain.thread)
		return BOT_GYM_PENDING //still waiting to find out it's been kept back
	return world.time > start_time + 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/conversation_kept_back/on_timeout()
	fail_reason = started ? "the conversation was still going with nothing said" : "never started a conversation"
	return BOT_GYM_FAIL

/// A conversation about somebody that ends before its first line (the listener walked off) leaves the listener's view of them alone.
/// The listener used to take it on board when the conversation was planned out, before a word of it was said.
/datum/bot_scenario/conversation_opinion_unsaid
	name = "social: a word about somebody that never gets said doesn't change what the other one thinks of them"
	desc = "It can't stand somebody and starts to tell a colleague so, but the colleague walks off before the first line. Nothing was said, so the colleague thinks of them what it did before."
	layout = list(
		"################",
		"#B.b..........o#",
		"#.............s#",
		"################")
	time_limit = 12 SECONDS
	var/mob/living/carbon/human/other
	var/mob/living/carbon/human/subject
	var/before
	var/started = FALSE

/datum/bot_scenario/conversation_opinion_unsaid/issue_goal()
	return

/datum/bot_scenario/conversation_opinion_unsaid/post_spawn()
	other = second_bot(first_marker("b"), "Ray Listener")
	subject = stand_in(first_marker("s"), "Mel Meanie")
	brain.threads_in_gym = TRUE
	brain.thread_topic_wanted = "opinion"
	brain.feel(subject, -5, "took my toolbox")
	before = other.bot_brain.regard_of(subject)
	addtimer(CALLBACK(src, PROC_REF(begin)), 2 SECONDS)

/datum/bot_scenario/conversation_opinion_unsaid/proc/begin()
	if(result != BOT_GYM_PENDING || QDELETED(bot) || QDELETED(other))
		return
	started = brain.start_thread(other)
	if(started)
		log_line("the listener walks off before the first line")
		other.forceMove(first_marker("o"))

/datum/bot_scenario/conversation_opinion_unsaid/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started)
		return BOT_GYM_PENDING
	var/now = other.bot_brain.regard_of(subject)
	if(now != before)
		fail_reason = "it thinks less of them from a line nobody said ([before] to [now])"
		return BOT_GYM_FAIL
	if(brain.thread)
		return BOT_GYM_PENDING
	return world.time > start_time + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/conversation_opinion_unsaid/on_timeout()
	fail_reason = started ? "the conversation was still going with the listener gone" : "never started a conversation"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Shut in behind a blast door with its button in the room (bot_requests.dm maybe_ask_to_be_let_out())
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1 run6: the HoS shut the Bridge blast door on himself, called "Anyone near Bridge? I can't get the door open from in here" on the radio, and
/// went for the button half a second later. 473 calls for a door to be opened in twelve shifts, 14% of Common.
/datum/bot_scenario/shutter_way_out/presses_before_calling
	name = "social: shut in behind a blast door with its button in the room, it presses the button instead of calling for somebody to come"
	desc = "The shutter scenario's room, with no errand for the bot and a second door, an airlock its ID doesn't open, in its way as well (so there's a door to call about): it's shut in, and the first thing it does is press the blast door's button on the wall beside it and walk out, with no call on the radio about it."
	layout = list(
		"############",
		"#.DB.k.H...G#",
		"############")
	time_limit = 30 SECONDS

/datum/bot_scenario/shutter_way_out/presses_before_calling/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/shutter_way_out/presses_before_calling/post_spawn()
	..()
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_shut_in_look = 0

/datum/bot_scenario/shutter_way_out/presses_before_calling/make_goal()
	return null

/datum/bot_scenario/shutter_way_out/presses_before_calling/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("called for a locked in"))
		fail_reason = "called for somebody to let it out with the button in the room"
		return BOT_GYM_FAIL
	var/turf/door = first_marker("H")
	return (isturf(bot.loc) && bot.x > door.x) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Finding something in a locker (goals/clown_pranks.dm find_lawful_item())
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1 runs 10 and 11: a head sent for the medal box in the RD's locker tried to pick the locker up, and a BOT AI EXCEPTION came of it.
/datum/bot_scenario/give_medal_box_in_locker
	name = "social: a medal to give and the medal box in a locker, it takes the box out of the locker and doesn't try to pick the locker up"
	desc = "A head with a medal to give (to the crew member across the room) and no box about it; the medal box is in a closed locker. It goes to the locker and gets the box, as it would from one it was stood by. It used to take the locker for the box, and tried to pick it up."
	job = "Head of Personnel"
	layout = list(
		"#########",
		"#B..K..C#",
		"#########")
	time_limit = 25 SECONDS
	var/mob/living/carbon/human/crew
	var/obj/item/storage/lockbox/medal/box

/datum/bot_scenario/give_medal_box_in_locker/setup()
	var/obj/structure/closet/L = new(first_marker("K"))
	box = new(L)
	bot_note_mapped(box)

/datum/bot_scenario/give_medal_box_in_locker/post_spawn()
	give_job_id(list(ACCESS_CAPTAIN))
	crew = stand_in(first_marker("C"), "Pat Deserving")

/datum/bot_scenario/give_medal_box_in_locker/make_goal()
	return new /datum/bot_goal/give_medal(crew, "being a good sport")

/datum/bot_scenario/give_medal_box_in_locker/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(box))
		fail_reason = "the box is gone"
		return BOT_GYM_FAIL
	return (box in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A raider shut in where it broke in (goals/greytide.dm break_out_the_way_it_came())
// ---------------------------------------------------------------------------------------------

/// Batch bm5_ev1: 133 of the 473 calls for a door to be opened came from bots that had begun a raid in the ten minutes before (a Bartender 306 s in Port
/// Engineering; a Chemist several times). Whoever broke in breaks out, with the tools it broke in with.
/datum/bot_scenario/raider_shut_in
	name = "social: a raider shut in where it broke in hacks its way out, and doesn't radio for somebody to open up"
	desc = "A room behind an airlock its ID doesn't open, a screwdriver and a multitool in its bag, and a raid just ended. It's shut in, and the first thing it does is set off through the door the way it came (hacking it), where it used to stand there calling \"Can somebody let me out?\" on the radio."
	job = "Assistant"
	layout = list(
		"###########",
		"#B...D...G#",
		"###########")
	time_limit = 40 SECONDS
	kit_backpack = list(/obj/item/screwdriver, /obj/item/multitool)

/datum/bot_scenario/raider_shut_in/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/raider_shut_in/post_spawn()
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_shut_in_look = 0
	if("broke_in_until" in brain.vars) //a build without the fix has no such thing, and the bot calls
		brain.vars["broke_in_until"] = world.time + 10 MINUTES

/datum/bot_scenario/raider_shut_in/make_goal()
	return null

/datum/bot_scenario/raider_shut_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("called for a locked in"))
		fail_reason = "radioed for somebody to let it out of where it broke in"
		return BOT_GYM_FAIL
	var/turf/door = first_marker("D")
	return (isturf(bot.loc) && bot.x > door.x) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift ev1204 run7: a scientist that walked into the Engineering Foyer behind somebody and raided Power Storage broke out through the nearest
/// door, which went further into Engineering, and stayed shut in there with every errand in Science failing "no path" for seven minutes (Frankie
/// Dunmore). Two doors shut it in here: the near one goes further in, the far one back the way it set off from.
/datum/bot_scenario/raider_shut_in/back_the_way_it_came
	name = "social: a raider shut in where it broke in breaks out back the way it came, not through the nearest door further in"
	desc = "Shut in between two airlocks its ID doesn't open, a raid just ended, set off from beyond the far one. The near door leads only further in: it breaks out through the far one, back the way it came."
	layout = list(
		"################",
		"#..D.B......D.o#",
		"################")

/datum/bot_scenario/raider_shut_in/back_the_way_it_came/setup()
	for(var/obj/machinery/door/airlock/A in placed["D"])
		A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/raider_shut_in/back_the_way_it_came/post_spawn()
	..()
	if("broke_in_from" in brain.vars) //a build without the fix has no such thing
		brain.vars["broke_in_from"] = first_marker("o")

/datum/bot_scenario/raider_shut_in/back_the_way_it_came/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/near_x = INFINITY
	var/far_x = 0
	for(var/turf/T in markers["D"])
		near_x = min(near_x, T.x)
		far_x = max(far_x, T.x)
	if(isturf(bot.loc) && bot.x < near_x)
		fail_reason = "broke out through the near door, further in"
		return BOT_GYM_FAIL
	return (isturf(bot.loc) && bot.x > far_x) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift ev1204 run9: a chemist climbed over the Captain's desk to the suit storage behind it, and was shut in there by the desk and the
/// Captain's Quarters' shielded command airlock. It broke out four times for the Quarters, through a door it had nothing to strip, giving each
/// up at once with no path, and never thought of the desk it had come over (Dana Petrov). Here: a table one way, a shielded airlock the other.
/datum/bot_scenario/raider_shut_in/over_the_desk
	name = "social: a raider shut in behind a table it climbed over breaks out back over it, not at a shielded door it can't strip"
	desc = "Shut in between a table it climbed over and a shielded airlock its ID doesn't open, with a screwdriver and a multitool but nothing to strip the shielding. It goes back over the table, the way it came, and doesn't keep setting off for the door."
	layout = list(
		"##############",
		"#o...t.B..D..#",
		"##############")

/datum/bot_scenario/raider_shut_in/over_the_desk/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)
	A.security_level = 6 //a command airlock's (airlock_types.dm): stripped only with a welder, wirecutters and a crowbar

/datum/bot_scenario/raider_shut_in/over_the_desk/post_spawn()
	..()
	brain.broke_in_from = first_marker("o")

/datum/bot_scenario/raider_shut_in/over_the_desk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/tide/break_out"))
		fail_reason = "set off to break out and gave it up"
		return BOT_GYM_FAIL
	if(bot_transcript_said("called for a locked in"))
		fail_reason = "radioed for somebody to let it out of where it broke in"
		return BOT_GYM_FAIL
	var/turf/table = first_marker("t")
	return (isturf(bot.loc) && bot.x < table.x) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift fixes_after_1202: a stroll's room is picked from the station's (pick_poi_destination()) two times in three, wherever the bot
/// is. Of 1,566 strolls picked by bots at Lavaland, 569 were for a station room: no path every time, and that room written off for minutes
/// (failed_areas) for when the bot was back. A Bot Gym arena isn't a station level either: a bot strolling about one stays in it.
/datum/bot_scenario/bm5soc_strolls_where_it_is
	name = "strolls: off the station (Lavaland, an arena) a bot strolls where it is, not to a station room it can't walk to"
	desc = "Nothing to do, in a room that isn't on the station. Every stroll it picks is somewhere in reach on its own level: none is a station room on another level."
	job = "Assistant"
	time_limit = 25 SECONDS
	layout = list(
		"#########",
		"#B......#",
		"#.......#",
		"#.......#",
		"#########")
	var/strolls = 0

/datum/bot_scenario/bm5soc_strolls_where_it_is/post_spawn()
	brain.gym_scripted = FALSE

/datum/bot_scenario/bm5soc_strolls_where_it_is/make_goal()
	return null

/datum/bot_scenario/bm5soc_strolls_where_it_is/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	strolls = 0
	for(var/line in transcript)
		if(!findtext(line, "wandering to "))
			continue
		var/at = findtext(line, "@ (")
		var/close = at ? findtext(line, ")", at) : 0
		var/list/coords = close ? splittext(copytext(line, at + 3, close), ",") : null
		if(length(coords) != 3)
			continue
		strolls++
		if(text2num(coords[3]) != bot.z)
			fail_reason = "picked a stroll on another level: [copytext(line, findtext(line, "wandering to "))]"
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5soc_strolls_where_it_is/on_timeout()
	if(!strolls)
		fail_reason = "never went for a stroll"
		return BOT_GYM_FAIL
	log_line("[strolls] strolls, all on its own level")
	return BOT_GYM_PASS

