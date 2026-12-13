// Bot Gym scenarios for human-like behaviour (bot_human.dm). Each one reproduces something that
// looked robotic in a real round's telemetry. Every scenario also fails on the forbidden tells
// (tool not in hand, teleported items, ...), see /datum/bot_scenario/var/forbidden_tells.

/datum/bot_scenario/jaws_from_backpack
	name = "jaws of life drawn from the backpack"
	desc = "A locked, powered airlock and no access. The jaws of life start in the backpack and must be drawn into the hand before prying (a real round used them off the belt 28 times)."
	layout = list(
		"#########",
		"#B..D..G#",
		"#########")
	kit_backpack = list(/obj/item/crowbar/power)

/datum/bot_scenario/jaws_from_backpack/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/locker_take_only_gloves
	name = "locker: take the gloves, leave the toolbox"
	desc = "Sent for insulated gloves; the locker also holds a toolbox. A person takes what they came for (a real round's bot took the toolbox too)."
	layout = list(
		"#########",
		"#B...L..#",
		"#########")
	time_limit = 30 SECONDS

/datum/bot_scenario/locker_take_only_gloves/setup()
	var/obj/structure/closet/C = first_placed("L")
	new /obj/item/clothing/gloves/color/yellow(C)
	new /obj/item/storage/toolbox/electrical(C)

/datum/bot_scenario/locker_take_only_gloves/make_goal()
	return new /datum/bot_goal/acquire_tool(/obj/item/clothing/gloves/color/yellow)

/datum/bot_scenario/locker_take_only_gloves/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	var/obj/item/storage/toolbox/T = locate() in bot.GetAllContents()
	if(T)
		fail_reason = "took the toolbox as well"
		return BOT_GYM_FAIL
	if(locate(/obj/item/clothing/gloves/color/yellow) in bot.GetAllContents())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/three_airlocks
	name = "three airlocks in a row, human pace"
	desc = "Walk through three consecutive airlocks without stopping dead at each (a real round had 21 door stops) or freezing 3s+."
	layout = list(
		"###########",
		"#B.D.D.D.G#",
		"###########")
	time_limit = 20 SECONDS
	forbidden_tells = list("tool_not_in_hand", "item_teleport", "equip_without_holding", "remote_pickup", "not_facing_target", "idle_3s")

/datum/bot_scenario/puts_self_out
	name = "on fire: stop, drop and roll"
	desc = "A bot catches fire. It rolls on the floor until it's out, rather than walking on until it burns to death and lighting everyone it passes."
	layout = list(
		"#####",
		"#B..#",
		"#####")
	time_limit = 20 SECONDS

/datum/bot_scenario/puts_self_out/post_spawn()
	..()
	bot.adjust_fire_stacks(8)
	bot.IgniteMob()

/datum/bot_scenario/puts_self_out/issue_goal()
	return

/datum/bot_scenario/puts_self_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return bot.on_fire ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/fights_back
	time_limit = 25 SECONDS
	var/mob/living/carbon/human/assailant

/datum/bot_scenario/fights_back/issue_goal()
	return

/datum/bot_scenario/fights_back/post_spawn()
	..()
	assailant = stand_in(first_marker("C"), "Casey Assailant")
	addtimer(CALLBACK(src, PROC_REF(start_fight)), 2 SECONDS)

/datum/bot_scenario/fights_back/proc/start_fight()
	log_combat(assailant, bot, "punched")

/datum/bot_scenario/fights_back/with_a_toolbox
	name = "fight: swings what's in its hand, not its fists"
	desc = "Attacked with a toolbox in hand, the bot hits back with the toolbox."
	layout = list(
		"######",
		"#BC..#",
		"######")
	var/obj/item/storage/toolbox/mechanical/box

/datum/bot_scenario/fights_back/with_a_toolbox/post_spawn()
	..()
	box = new(bot)
	bot.put_in_hands(box)

/datum/bot_scenario/fights_back/with_a_toolbox/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "hitting [assailant] with"))
			return BOT_GYM_PASS
		if(findtext(line, "attacking [assailant]"))
			fail_reason = "punched them with a toolbox in its hand"
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/fights_back/runs_when_losing
	name = "fight: runs for it when it's losing"
	desc = "Badly hurt and attacked, the bot shouts for help and leaves the fight rather than standing and trading blows."
	layout = list(
		"######",
		"#BC..#",
		"######")

/datum/bot_scenario/fights_back/runs_when_losing/post_spawn()
	..()
	bot.adjustBruteLoss(90)

/datum/bot_scenario/fights_back/runs_when_losing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "disengaging from [assailant]: running for it"))
			return BOT_GYM_PASS
		if(findtext(line, "attacking [assailant]"))
			fail_reason = "stayed and fought at [bot.health] health"
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Plasma and oxygen on these tiles, and a light put to them.
/datum/bot_scenario/proc/start_fire(list/turf/open/tiles, plasma = 3)
	for(var/turf/open/T as anything in tiles)
		T.air.assert_gases(/datum/gas/plasma, /datum/gas/oxygen)
		T.air.moles[/datum/gas/plasma] = plasma
		T.air.moles[/datum/gas/oxygen] = 20
		T.air_update_turf()
		T.hotspot_expose(1000, 500)

/datum/bot_scenario/walks_out_of_the_flames
	name = "on fire in the flames: an engineer in its hardsuit walks out, then rolls"
	desc = "An engineer in the engineering hardsuit, which keeps out no heat, catches fire standing in a fire. It gets out of the flames and then puts itself out. One in a player's fire stood burning in the flames for fourteen seconds, went back in for an extinguisher, and died."
	layout = list(
		"##############################",
		"#............................#",
		"#.....................B......#",
		"#............................#",
		"##############################")
	job = "Station Engineer"
	time_limit = 40 SECONDS
	var/lit = FALSE

/datum/bot_scenario/walks_out_of_the_flames/issue_goal()
	return

/datum/bot_scenario/walks_out_of_the_flames/post_spawn()
	..()
	brain.gym_scripted = FALSE //a scripted bot has no reflexes
	var/obj/item/clothing/suit/space/hardsuit/engine/suit = new(bot)
	bot.equip_to_slot_or_del(suit, ITEM_SLOT_OCLOTHING)
	suit.ToggleHelmet()

/// The fire, where the bot stands, once its brain has looked: every arena of a full gym's part starts in the same second, the bot's first
/// look came 2.85 to 5.3 s after it spawned in that crowd (0.4 s alone), and it burnt into crit where it was lit (6 of the night's 14 full
/// gyms, night 2026-12-05). In a round a bot catches fire with its brain already looking once a second.
/datum/bot_scenario/walks_out_of_the_flames/proc/light_up()
	lit = TRUE
	var/turf/start = get_turf(bot)
	var/list/turf/open/fire = list()
	for(var/turf/open/T in list(start, get_step(start, EAST), get_step(start, NORTH), get_step(start, SOUTH))) //the fire's to one side, as a fire is
		fire += T
	start_fire(fire, 2)
	bot.adjust_fire_stacks(8)
	bot.IgniteMob()
	log_line("lit, [round((world.time - start_time) / 10, 0.1)] s in")

/datum/bot_scenario/walks_out_of_the_flames/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!lit)
		if(brain.first_look_at)
			light_up()
		return BOT_GYM_PENDING
	var/turf/open/T = get_turf(bot)
	return (bot.on_fire || T.active_hotspot) ? BOT_GYM_PENDING : BOT_GYM_PASS

// Tonight's full gyms (night 2026-12-05): the first look 3 to 5 s late in the crowd, and the bot burnt into crit where it was lit.
/datum/bot_scenario/walks_out_of_the_flames/late_first_look
	name = "on fire in the flames, its brain's first look 4.5 s late as in a full gym's crowd: it still walks out, then rolls"
	desc = "As the above with the bot's brain held for its first 4.5 seconds, as the crowd of a full gym held it. Catching fire is what the bot reacts to: it's lit with its brain looking."

/datum/bot_scenario/walks_out_of_the_flames/late_first_look/post_spawn()
	..()
	STOP_PROCESSING(SSprocessing, brain)
	addtimer(CALLBACK(src, PROC_REF(first_look)), 4.5 SECONDS)

/datum/bot_scenario/walks_out_of_the_flames/late_first_look/proc/first_look()
	if(brain && !QDELETED(bot))
		START_PROCESSING(SSprocessing, brain)

/// A plasma flood lit on one side, the bot caught alight at its edge (Bot Shift n1213a run5: four of the crew burnt to death in the Combo
/// Cafe, each stepping to the fire's edge, rolling there in the plasma, and caught up by it).
/datum/bot_scenario/walks_out_of_the_flames/plasma_room
	name = "on fire in a plasma flood that's alight: it gets clear of the plasma before it rolls, and lives"
	desc = "An assistant with no suit, alight, standing in a room full of plasma that's caught on one side. It gets out past the plasma, not to the next tile the fire hasn't reached yet, and lives."
	job = "Assistant"
	time_limit = 60 SECONDS
	layout = list(
		"##################################################",
		"#................................................#",
		"#.....B..........................................#",
		"#................................................#",
		"##################################################")

/datum/bot_scenario/walks_out_of_the_flames/plasma_room/post_spawn()
	brain.gym_scripted = FALSE

/datum/bot_scenario/walks_out_of_the_flames/plasma_room/light_up()
	lit = TRUE
	var/turf/start = first_marker("B") //the plasma's round where it spawned, at the closed end of the room
	bot.forceMove(start)
	for(var/turf/open/T in reservation.reserved_turfs)
		if(abs(T.x - start.x) <= 5)
			T.air.assert_gases(/datum/gas/plasma, /datum/gas/oxygen)
			T.air.moles[/datum/gas/plasma] = 1.5
			T.air.moles[/datum/gas/oxygen] = 20
			T.air_update_turf()
	for(var/turf/open/T in reservation.reserved_turfs)
		if(start.x - T.x >= 2 && start.x - T.x <= 3)
			T.hotspot_expose(1000, 500)
	bot.adjust_fire_stacks(8)
	bot.IgniteMob()
	log_line("lit, [round((world.time - start_time) / 10, 0.1)] s in")

/datum/bot_scenario/walks_out_of_the_flames/plasma_room/check()
	if(bot.stat >= UNCONSCIOUS)
		fail_reason = "went down at [round(bot.health)] health at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	. = ..()
	if(. == BOT_GYM_PASS)
		log_line("out and put out at [round(bot.health)] health, [bot_coord(get_turf(bot))]")

/datum/bot_scenario/firelock_on_a_fire
	name = "firelock shut on a fire: an engineer doesn't prise it open"
	desc = "The way to where it's going is through a shut firelock with a fire behind it. An engineer with a crowbar, and no heat protection, leaves it shut. One prised two open on its way into a burning engineering bay, and died in there."
	layout = list(
		"###########",
		"#B..F....G#",
		"###########")
	job = "Station Engineer"
	kit_hands = list(/obj/item/crowbar)
	time_limit = 15 SECONDS

/datum/bot_scenario/firelock_on_a_fire/post_spawn()
	..()
	keep_burning()

/datum/bot_scenario/firelock_on_a_fire/proc/keep_burning()
	var/turf/door = first_marker("F")
	var/list/turf/open/fire = list()
	for(var/turf/open/T in block(locate(door.x + 1, door.y, door.z), get_turf(first_marker("G"))))
		if(!T.active_hotspot)
			fire += T
	start_fire(fire, 5)

/datum/bot_scenario/firelock_on_a_fire/check()
	var/obj/machinery/door/firedoor/F = first_placed("F")
	if(QDELETED(F) || !F.density)
		fail_reason = "the firelock was opened on the fire"
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_burning()
	return world.time >= start_time + 12 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Which fires are its to put out, and how it comes to know of one (goals/respond_to_fire.dm)
// ---------------------------------------------------------------------------------------------

/// A burn chamber for the gym: the toxins one's area, needing no power.
/area/science/mixing/chamber/bot_gym
	name = "Bot Gym Burn Chamber"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/// An engineer with an extinguisher in hand going about its day, no goal given, and a fire somewhere.
/// Extra legend: K burn chamber (its area, engine floor), O the fire, A station alert console, a fire alarm (not set off by heat).
/datum/bot_scenario/fire_news
	job = "Station Engineer"
	kit_hands = list(/obj/item/extinguisher)
	time_limit = 20 SECONDS
	var/area/science/mixing/chamber/bot_gym/chamber

/datum/bot_scenario/fire_news/issue_goal()
	return

/datum/bot_scenario/fire_news/post_spawn()
	..()
	brain.gym_scripted = FALSE //a scripted bot has no fire response

/datum/bot_scenario/fire_news/build_tile(turf/T, char)
	switch(char)
		if("K")
			if(!chamber)
				chamber = new
			var/area/old_area = T.loc
			old_area.contents -= T
			chamber.contents += T
			T.change_area(old_area, chamber)
			T.ChangeTurf(/turf/open/floor/engine, flags = CHANGETURF_INHERIT_AIR)
		if("A")
			place(char, new /obj/machinery/computer/station_alert(T))
		if("a")
			var/obj/machinery/firealarm/alarm = new(T)
			alarm.detecting = FALSE //it goes off when somebody pulls it, not on its own from the fire's heat
			place(char, alarm)
		else
			return ..()

/// The burn chamber's floor, or the one tile: lit again on every tile round it each second, the fire filled the room, and with no tile
/// in it clear of flames to spray from the engineer was sent outside the arena.
/datum/bot_scenario/fire_news/proc/fire_tiles()
	var/list/chamber_floor = markers["K"]
	if(length(chamber_floor))
		return chamber_floor.Copy()
	return list(first_marker("O"))

/// A small fire burns out in seconds: lit again wherever it's gone out.
/datum/bot_scenario/fire_news/proc/keep_burning()
	var/list/turf/open/out = list()
	for(var/turf/open/T as anything in fire_tiles())
		if(!T.active_hotspot)
			out += T
	if(length(out))
		start_fire(out, 3)

/// It set off to put the fire out (the goal's own lines, which the code before this had too).
/datum/bot_scenario/fire_news/proc/went_for_it()
	if(istype(brain.current_goal, /datum/bot_goal/fight_fire))
		return TRUE
	for(var/line in transcript)
		if(findtext(line, "going to put out the fire") || (findtext(line, "/datum/bot_goal/fight_fire") && !findtext(line, "couldn't find a target")))
			return TRUE
	return FALSE

/// It put the fire out, or it's there putting it out.
/datum/bot_scenario/fire_news/proc/at_the_fire()
	if(bot_transcript_said("goal /datum/bot_goal/fight_fire succeeded"))
		return TRUE
	return istype(brain.current_goal, /datum/bot_goal/fight_fire) && get_dist(bot, first_marker("O")) <= 5

/datum/bot_scenario/fire_news/burn_chamber
	name = "fire: a burn chamber burning is left to burn"
	desc = "A toxins burn behind the chamber's window, in plain sight. The engineer leaves it be. In the user's RD round an engineer and an atmos tech hacked four doors, the last the chamber's bolted airlock, and sprayed a scientist's burn through the glass until the round ended."
	layout = list(
		"##########",
		"#KKKw....#",
		"#KKKw.B..#",
		"#KKKw....#",
		"##########")

/datum/bot_scenario/fire_news/burn_chamber/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_burning()
	if(went_for_it())
		fail_reason = "went to put out the burn chamber's fire"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/fire_news/burn_chamber/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/fire_news/unheard_of
	name = "fire: one it's not seen or heard of is left to those who have"
	desc = "A fire through a wall that nobody's radioed and no console shows. The engineer gets on with its day. Every engineer and atmos tech used to know of every fire on the station: an atmos tech having a drink 105 tiles away set off for a toxins burn 5 seconds after it was lit."
	layout = list(
		"#################",
		"#.......#.......#",
		"#...B...#...O...#",
		"#.......#.......#",
		"#################")

/datum/bot_scenario/fire_news/unheard_of/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_burning()
	if(went_for_it())
		fail_reason = "went for a fire it had no way of knowing about"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/fire_news/unheard_of/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/fire_news/radioed
	name = "fire: one radioed in is gone to"
	desc = "Somebody radios a fire in the next room, by the room's name. The engineer, who can't see it, goes to put it out."
	layout = list(
		"#################",
		"#C......#.......#",
		"#...B...D...O...#",
		"#.......#.......#",
		"#################")
	time_limit = 30 SECONDS
	var/mob/living/carbon/human/radio_caller
	var/told_at

/datum/bot_scenario/fire_news/radioed/setup()
	arena_area.name = "Boiler Room [run_index]" //a name of its own: every arena's is the same

/datum/bot_scenario/fire_news/radioed/post_spawn()
	..()
	radio_caller = stand_in(first_marker("C"), "Casey Caller")
	addtimer(CALLBACK(src, PROC_REF(call_it_in)), 1.5 SECONDS) //before it's wandered through the door and seen it

/datum/bot_scenario/fire_news/radioed/proc/call_it_in()
	if(result != BOT_GYM_PENDING || QDELETED(radio_caller))
		return
	told_at = world.time
	keep_burning() //burning as it's called in: lit again only at the check, once a second, it had gone out when a crowd's call came (night 2026-12-06)
	var/line = "Fire in [arena_area.name]!"
	log_line("caller, on the radio: \"[line]\"")
	brain.on_heard_speech(radio_caller, line, FREQ_COMMON)

/datum/bot_scenario/fire_news/radioed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_burning()
	if(!told_at && went_for_it())
		fail_reason = "went for the fire before anybody said a word about it"
		return BOT_GYM_FAIL
	return at_the_fire() ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/fire_news/on_the_console
	name = "fire: one an alert console shows is gone to, and the alarm reset after"
	desc = "The station alert console beside the engineer lights up with a fire in the next room. It reads it, goes and puts the fire out, and resets the room's fire alarm: left on, it shuts the room's firelocks every ten seconds."
	layout = list(
		"#################",
		"#..A....#a......#",
		"#...B...D...O...#",
		"#.......#.......#",
		"#################")
	time_limit = 40 SECONDS
	var/reached = FALSE

/datum/bot_scenario/fire_news/on_the_console/setup()
	arena_area.name = "Furnace Room [run_index]" //a console lists alarms by the place's name, and every arena's is the same

/datum/bot_scenario/fire_news/on_the_console/post_spawn()
	..()
	var/obj/machinery/firealarm/alarm = first_placed("a")
	alarm.alarm()

/datum/bot_scenario/fire_news/on_the_console/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!reached)
		keep_burning() //then it's left to go out
	if(went_for_it())
		var/read = FALSE
		for(var/line in transcript)
			if(findtext(line, "checked") && findtext(line, "fire"))
				read = TRUE
				break
		if(!read)
			fail_reason = "went for the fire without reading the console"
			return BOT_GYM_FAIL
	if(!reached)
		reached = at_the_fire()
		if(reached) //what's left of the fuel goes, and the fire with it: a sealed room's worth of plasma burns on through any extinguisher
			for(var/turf/open/T in arena_area)
				if(T.air?.moles[/datum/gas/plasma])
					T.air.moles[/datum/gas/plasma] = 0
					T.air_update_turf()
		return BOT_GYM_PENDING
	return arena_area.fire ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/fire_news/on_the_console/on_timeout()
	fail_reason = reached ? "put the fire out and left the alarm going" : "never got to the fire"
	return BOT_GYM_FAIL

/datum/bot_scenario/fire_news/on_the_console/release_run()
	var/obj/machinery/firealarm/alarm = first_placed("a")
	if(alarm && arena_area?.fire)
		arena_area.firereset(alarm)
	return ..()

// A fire alarm with nothing burning (goals/respond_to_fire.dm stale_fire_alarm_area())
/// Letters: A a station alert console, a the room's fire alarm (pulled at the start), nothing alight.
/datum/bot_scenario/fire_news/false_alarm
	name = "fire: an alarm the console shows with nothing burning is gone to and reset, the air at it fine"
	desc = "Bot Shift night25 crew 80: the telecomms server room's cold air reached a hall and tripped its fire alarm, the air was warm again soon after, and nobody reset it: its firelocks kept the Quartermaster, with no crowbar, in Cargo and off the shuttle. The engineer reads the alarm at the console, finds nothing burning, and resets it."
	layout = list(
		"#################",
		"#..A....#a......#",
		"#...B...D.......#",
		"#.......#.......#",
		"#################")
	time_limit = 40 SECONDS

/datum/bot_scenario/fire_news/false_alarm/setup()
	arena_area.name = "Cold Hall [run_index]" //a console lists alarms by the place's name, and every arena's is the same

/datum/bot_scenario/fire_news/false_alarm/post_spawn()
	..()
	var/obj/machinery/firealarm/alarm = first_placed("a")
	alarm.alarm()

/datum/bot_scenario/fire_news/false_alarm/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (!arena_area.fire && bot_transcript_said("reset the fire alarm")) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/fire_news/false_alarm/on_timeout()
	fail_reason = "left the alarm going with nothing burning"
	return BOT_GYM_FAIL

/datum/bot_scenario/fire_news/false_alarm/release_run()
	var/obj/machinery/firealarm/alarm = first_placed("a")
	if(alarm && arena_area?.fire)
		arena_area.firereset(alarm)
	return ..()

/// Bot Shift tip1207: a Chief Engineer whose card doesn't open the Kitchen went to reset its alarm, gave up at once on "no path", and went
/// again each time the alert console listed it (three times, 5 minutes apart; five engineers in the batch). Since night1 (2026-12-10) it looks
/// for a way first and doesn't set off at all.
/datum/bot_scenario/fire_news/false_alarm/no_way
	name = "fire: an alarm it has no way to isn't set off for, nor when it hears of it again"
	desc = "The same alarm, walled off from the engineer. It sees there's no way to it and leaves that room's alarm be for a while: told of it again at once, it still doesn't set off for it."
	layout = list( //the bot's side over 60 open tiles: a smaller arena counts it as shut in, and a shut-in bot goes for no alarm
		"#######################",
		"#..A..........#a......#",
		"#...B.........#.......#",
		"#.............#.......#",
		"#.............#.......#",
		"#.............#.......#",
		"#######################")
	time_limit = 30 SECONDS
	var/told_again_at = 0

/datum/bot_scenario/fire_news/false_alarm/no_way/setup()
	arena_area.name = "Walled Hall [run_index]" //not the other alarm tests' "Cold Hall": the console lists alarms by name, and the bot went for theirs

/datum/bot_scenario/fire_news/false_alarm/no_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/went = 0
	for(var/line in transcript)
		if(findtext(line, "off to reset it"))
			went++
	if(went)
		fail_reason = "set off for an alarm it has no way to ([went] times)"
		return BOT_GYM_FAIL
	if(!told_again_at)
		if(!bot_transcript_said("behind doors I can't open"))
			return BOT_GYM_PENDING
		told_again_at = world.time
		brain.learn_of_fire(arena_area, "gym: read it at the console again")
		brain.try_fire_response_round()
		return BOT_GYM_PENDING
	return world.time > told_again_at + 5 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/fire_news/false_alarm/no_way/on_timeout()
	fail_reason = told_again_at ? "timed out" : "never saw it had no way to the alarm"
	return BOT_GYM_FAIL

/datum/bot_scenario/fire_news/false_alarm/still_cold
	name ="fire: an alarm going with nothing burning, the air at it still cold, is left on"
	desc = "The same alarm, with the air at it still below its cold trip point: reset now, it would go off again at once. The engineer reads it at the console and leaves it."
	time_limit = 20 SECONDS

/datum/bot_scenario/fire_news/false_alarm/still_cold/post_spawn()
	..()
	keep_cold()

/// The alarm's side of the arena kept at 220 K. The alarm's own tile alone warmed up from the rest between checks on the busy full
/// gym (n26) and read warm enough to reset.
/datum/bot_scenario/fire_news/false_alarm/still_cold/proc/keep_cold()
	var/turf/alarm_turf = get_turf(first_placed("a"))
	var/list/doors = markers["D"]
	if(!alarm_turf || !length(doors))
		return
	var/turf/door = doors[1]
	for(var/turf/open/T in range(8, alarm_turf))
		if(T.x > door.x && get_area(T) == arena_area && T.air)
			T.air.temperature = 220
			T.air_update_turf()

/datum/bot_scenario/fire_news/false_alarm/still_cold/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_cold()
	if(!arena_area.fire || bot_transcript_said("reset the fire alarm"))
		fail_reason = "reset it in the cold"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/fire_news/false_alarm/still_cold/on_timeout()
	if(bot_transcript_said("checked"))
		return BOT_GYM_PASS
	fail_reason = "never read the console"
	return BOT_GYM_FAIL

/datum/bot_scenario/fire_news/no_radio
	name = "fire: seen with no radio to call it in, the room's fire alarm is pulled"
	desc = "An assistant with no headset sees a fire. It pulls the room's fire alarm, which puts it on every alert console for the engineers. Both fires in a six-shift test were seen only by crew with no headset on, and no engineer heard of either."
	job = "Assistant"
	kit_hands = null
	layout = list(
		"############",
		"#a.........#",
		"#..B....O..#",
		"#..........#",
		"############")

/datum/bot_scenario/fire_news/no_radio/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_burning()
	return (arena_area.fire && bot_transcript_said("pulled the fire alarm")) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The g91 full gym: the nearest cabinet was another arena's, with no way to it, and the fire was set off for every second (18 give-ups in 20 s).
/datum/bot_scenario/fire_news/no_cabinet_way
	name = "fire: the nearest extinguisher cabinet has no way to it, so it gives up once and doesn't set off for it every second"
	desc = "An engineer with no extinguisher sees a fire; the only cabinet is walled off. It sets off for it, finds no way, gives up, and leaves that cabinet and the fire be a while."
	kit_hands = null
	layout = list( //the bot's side over 60 open tiles: a smaller arena counts it as shut in
		"#######################",
		"#.............#E......#",
		"#...B.........#.......#",
		"#.............#.......#",
		"#.........O...#.......#",
		"#.............#.......#",
		"#######################")
	time_limit = 30 SECONDS
	var/first_give_up = 0

/datum/bot_scenario/fire_news/no_cabinet_way/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	keep_burning()
	var/gave_up = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/fight_fire"))
			gave_up++
	if(gave_up > 1)
		fail_reason = "set off for the fire again at once after giving up on it ([gave_up] times)"
		return BOT_GYM_FAIL
	if(!gave_up)
		return BOT_GYM_PENDING
	if(!first_give_up)
		first_give_up = world.time
	return world.time > first_give_up + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/fire_news/no_cabinet_way/on_timeout()
	fail_reason = first_give_up ? "timed out" : "never gave up on the fire with no way to an extinguisher"
	return BOT_GYM_FAIL

/datum/bot_scenario/fire_news/no_radio/release_run()
	var/obj/machinery/firealarm/alarm = first_placed("a")
	if(alarm && arena_area?.fire)
		arena_area.firereset(alarm)
	return ..()

/// A banana peel on the way: stepped round, when it's seen (the chance is set to a sure thing here; a shift has it missed now and then).
/datum/bot_scenario/banana_peel
	name = "footing: a banana peel in the way is stepped round, not run on to"
	desc = "Straight down a corridor three wide with a peel in the middle of the way. It goes round it. Bots ran straight on to everything slippery, the clown's peels included."
	layout = list(
		"###########",
		"#.........#",
		"#B...p...G#",
		"#.........#",
		"###########")
	time_limit = 20 SECONDS
	var/slipped = FALSE

/datum/bot_scenario/banana_peel/setup()
	for(var/turf/T in markers["p"])
		place("p", new /obj/item/grown/bananapeel(T))

/datum/bot_scenario/banana_peel/post_spawn()
	brain.footing_attention = 100

/datum/bot_scenario/banana_peel/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!(bot.mobility_flags & MOBILITY_STAND))
		fail_reason = "slipped"
		return BOT_GYM_FAIL
	return get_turf(bot) == first_marker("G") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift night2 run1, Alex Reyes: in a maintenance corridor one tile wide there's no way round a peel. An officer walking a prisoner
/// went down on the same one four times in a row and gave up taking them in.
/datum/bot_scenario/banana_peel/no_way_round
	name = "footing: a banana peel in a corridor one tile wide is picked up, not run on to"
	desc = "The same peel, in a corridor with no room to step round it. It picks the peel up and goes on."
	layout = list(
		"###########",
		"#B...p...G#",
		"###########")

/// Slipped on a peel it didn't see (bot_hazards.dm human/slip()): it knows it's there after, and steps round it on the way back.
/datum/bot_scenario/banana_peel/slipped_once
	name = "footing: down once on a peel it missed, it steps round the same peel on the way back"
	desc = "An officer walking a prisoner went down on the same banana peel four times in three seconds, the prisoner let go each time, and gave up on taking them in (Bot Shift fin1205b run4, Harper Nwosu): a look that missed the peel stood for 30 seconds, slip or no slip. Here it never sees a peel: down the corridor it goes on to it, and back the other way it goes round."
	time_limit = 40 SECONDS
	var/downs = 0
	var/was_down = FALSE
	var/turned_back = FALSE
	max_goal_attempts = 5 //the way there and the way back

/datum/bot_scenario/banana_peel/slipped_once/post_spawn()
	brain.footing_attention = 0

/// Once it's turned, the goal is the way back. In a crowd's slow ticks the walk to the end finished in the same instant the check gave it
/// the way back, the gym issued the walk to the end again, and it stood at the end till the time ran out (4 of the night's 25 full gyms,
/// night 2026-12-06).
/datum/bot_scenario/banana_peel/slipped_once/make_goal()
	if(!turned_back)
		return ..()
	var/datum/bot_goal/gym_reach/back = new
	back.target = first_marker("B")
	return back

/datum/bot_scenario/banana_peel/slipped_once/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!(bot.mobility_flags & MOBILITY_STAND))
		if(!was_down)
			downs++
			was_down = TRUE
			log_line("down on the peel ([downs])")
	else
		was_down = FALSE
	if(downs >= 2)
		fail_reason = "down on the same peel [downs] times"
		return BOT_GYM_FAIL
	var/turf/here = get_turf(bot)
	if(!turned_back)
		if(here != first_marker("G"))
			return BOT_GYM_PENDING
		if(!downs)
			fail_reason = "SETUP: didn't go down on the peel the first time, so this proves nothing"
			return BOT_GYM_FAIL
		turned_back = TRUE
		var/datum/bot_goal/gym_reach/back = new
		back.target = first_marker("B")
		brain.assign_goal(back)
		log_line("at the end of the corridor: back the way it came")
		return BOT_GYM_PENDING
	return here == first_marker("B") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A wet floor right across the way: walked over, not run.
/datum/bot_scenario/banana_peel/wet_floor
	name = "footing: a wet floor right across the way is walked over, not run across"
	desc = "The floor's been mopped from wall to wall, so there's no way round. It walks it, as walking doesn't slip you on water."
	layout = list(
		"###########",
		"#B..yyy..G#",
		"###########")

/datum/bot_scenario/banana_peel/wet_floor/setup()
	for(var/turf/open/T in markers["y"])
		T.MakeSlippery(TURF_WET_WATER, 2 MINUTES)

/// A banana peel is litter: somebody out to keep the station nice picks it up and bins it, from beside it.
/datum/bot_scenario/duty/tidies_up/peel
	name = "footing: somebody tidying up bins a banana peel, picked up from beside it, not stepped on"
	desc = "A peel on the floor in front of somebody keeping the station nice. It's litter: picked up from the next tile and put in the bin. One in a hallway was stepped round 45 times in a shift and left there."
	layout = list(
		"#########",
		"#B..j..u#",
		"#########")

/datum/bot_scenario/duty/tidies_up/peel/setup()
	litter = new /obj/item/grown/bananapeel(first_marker("j"))
	place("j", litter)
	bin = new(first_marker("u"))
	place("u", bin)

/datum/bot_scenario/duty/tidies_up/peel/post_spawn()
	..()
	brain.footing_attention = 100 //seen for certain here; a shift has it missed now and then

/datum/bot_scenario/duty/tidies_up/peel/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!(bot.mobility_flags & MOBILITY_STAND))
		fail_reason = "slipped on it"
		return BOT_GYM_FAIL
	return ..()

/// Adrift in open space with nothing in reach to push off: something thrown the other way, and back on the push.
/datum/bot_scenario/adrift
	name = "space: adrift with nothing to push off, it throws something the other way and drifts back to the floor"
	desc = "Suited and breathing, but out in the open with no jetpack, too far from anything to push off. It throws a crayon away from the floor and rides the push back. An engineer drifted thirteen minutes that way and ran out of air."
	layout = list(
		"###########",
		"#..SSSSSSS#",
		"#..SSSSSSS#",
		"#B.SSSSSSS#",
		"#..SSSSSSS#",
		"#..SSSSSSS#",
		"###########")
	time_limit = 25 SECONDS

/datum/bot_scenario/adrift/setup()
	arena_area.has_gravity = FALSE //out in space there's none: the arena's own would let it just walk off the space tiles

/datum/bot_scenario/adrift/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/eva(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)
	var/obj/item/tank/internals/emergency_oxygen/T = new(bot)
	bot.equip_to_slot_or_del(T, ITEM_SLOT_SUITSTORE)
	bot.internal = T
	new /obj/item/toy/crayon/red(bot.back)
	bot.forceMove(locate(bot.x + 6, bot.y, bot.z)) //out in the middle of it, three tiles from anything

/datum/bot_scenario/adrift/make_goal()
	return null //the reflex is what's tested

/datum/bot_scenario/adrift/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return isspaceturf(get_turf(bot)) ? BOT_GYM_PENDING : BOT_GYM_PASS

/// Adrift with nothing it would part with: it calls for help, with where it is.
/datum/bot_scenario/adrift/empty_handed
	name = "space: adrift with nothing to throw, it calls for help with where it is"
	desc = "The same open space and no jetpack, and nothing on it it can do without: its ID, its tank and its clothes. It radios for help with its position."

/datum/bot_scenario/adrift/empty_handed/post_spawn()
	..()
	for(var/obj/item/I in bot.back)
		qdel(I) //nothing to throw: the crayon and anything else in the bag

/datum/bot_scenario/adrift/empty_handed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return bot_transcript_said("calling for help") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// On a jetpack with gas in it it never calls for one: an explorer flying to a ruin, between moves at the edge of the level, radioed
/// "Anybody with a jetpack?" with one on its back, and the CE went out into space looking for it.
/datum/bot_scenario/adrift/on_a_jetpack
	name = "space: on a jetpack and nothing to throw, it doesn't call for a jetpack"
	desc = "The same open space with nothing it would throw, but a jetpack on its back, on, with its stabilizers off. It never radios for help."
	time_limit = 20 SECONDS
	var/watch_until = 0

/datum/bot_scenario/adrift/on_a_jetpack/post_spawn()
	..()
	for(var/obj/item/I in bot.back)
		qdel(I)
	qdel(bot.back)
	var/obj/item/tank/jetpack/oxygen/J = new(bot)
	bot.equip_to_slot_or_del(J, ITEM_SLOT_BACK)
	J.turn_on(bot)
	J.stabilizers = FALSE
	watch_until = world.time + 10 SECONDS

/datum/bot_scenario/adrift/on_a_jetpack/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("calling for help"))
		fail_reason = "called for a jetpack with one on its back"
		return BOT_GYM_FAIL
	return world.time >= watch_until ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Called for help, then got back in: it says so, so nobody goes out looking.
/datum/bot_scenario/adrift/empty_handed/back_in
	name = "space: called for help adrift, then back on the floor, it says it's made it back in"
	desc = "It calls for help with nothing to throw; then it's put back on the floor, and it radios that it's back and nobody need come. Sam called from space and was back in EVA a minute later without a word, while the CE searched space for him."
	var/moved_back = FALSE

/datum/bot_scenario/adrift/empty_handed/back_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!moved_back)
		if(bot_transcript_said("calling for help"))
			moved_back = TRUE
			log_line("it's put back on the floor")
			bot.forceMove(first_marker("B") || locate(bot.x - 6, bot.y, bot.z))
		return BOT_GYM_PENDING
	return bot_transcript_said("made it back in") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Set down in space two tiles off the floor with a girder at its corner, no suit: it pushes off the girder and drifts onto the floor.
/datum/bot_scenario/adrift/push_off
	name = "space: two tiles out from the floor with a girder at its corner, no suit, it pushes off and drifts onto the floor"
	desc = "No suit, on a space tile two tiles out from the floor with a girder diagonally beside it. A jaunter set a hunter down like that off the station's hull, and it stood there until the cold killed it."
	time_limit = 20 SECONDS

/datum/bot_scenario/adrift/push_off/post_spawn()
	new /obj/item/stack/medical/ointment(bot.back)
	var/turf/floor = get_turf(bot)
	var/turf/out = locate(floor.x + 3, floor.y, floor.z) //two space tiles past the last floor
	new /obj/structure/girder(locate(out.x + 1, out.y + 1, out.z))
	bot.forceMove(out)
	log_line("out at [bot_coord(out)], [get_dist(out, floor)] tiles from where it started")

/datum/bot_scenario/adrift/push_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return isspaceturf(get_turf(bot)) ? BOT_GYM_PENDING : BOT_GYM_PASS

/// Set down in space in a gap between windows, with nowhere to push off to: it breaks out toward the floor and gets onto it.
/datum/bot_scenario/adrift/pocket
	name = "space: shut in between windows out in space, it breaks the one to the floor and gets onto it"
	desc = "No suit, a compact pickaxe in the bag, on a space tile with reinforced windows on every side and the floor past one of them. A jaunter set a hunter down in a gap like that at the AI satellite, and it stood there a minute and died of the cold."
	time_limit = 40 SECONDS

/datum/bot_scenario/adrift/pocket/post_spawn()
	new /obj/item/pickaxe/mini(bot.back)
	var/turf/floor = get_turf(bot)
	var/turf/gap = locate(floor.x + 2, floor.y, floor.z) //the first space tile past the floor
	var/obj/structure/window/reinforced/W = new(gap)
	W.setDir(WEST)
	new /obj/structure/window/reinforced/fulltile(locate(gap.x, gap.y + 1, gap.z))
	new /obj/structure/window/reinforced/fulltile(locate(gap.x, gap.y - 1, gap.z))
	new /obj/structure/window/reinforced/fulltile(locate(gap.x + 1, gap.y, gap.z))
	bot.forceMove(gap)

/datum/bot_scenario/adrift/pocket/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return isspaceturf(get_turf(bot)) ? BOT_GYM_PENDING : BOT_GYM_PASS

/// The same gap, but the way to the floor is a live grille and it's badly hurt. A miner jaunted out of a fight at 11 health, landed by the
/// Gateway's grilles, swung at one and died of the shock (Bot Shift n1213b run2, Jesse Okafor).
/datum/bot_scenario/adrift/pocket/live_grille
	name = "space: shut in out in space and badly hurt, it leaves the live grille alone"
	desc = "The gap between windows again, at 45 health, with a powered grille between it and the floor. It breaks a window or calls for help, and never swings at the grille."
	time_limit = 15 SECONDS
	var/obj/structure/grille/live

/datum/bot_scenario/adrift/pocket/live_grille/post_spawn()
	new /obj/item/pickaxe/mini(bot.back)
	var/turf/floor = get_turf(bot)
	var/turf/gap = locate(floor.x + 2, floor.y, floor.z)
	var/turf/edge = locate(floor.x + 1, floor.y, floor.z)
	var/turf/gen_spot = locate(edge.x, edge.y + 1, edge.z)
	var/obj/structure/cable/C = new(edge)
	new /obj/structure/cable(gen_spot)
	propagate_network(C, new /datum/powernet())
	var/obj/machinery/power/port_gen/pacman/P = new(gen_spot)
	P.anchored = TRUE
	P.connect_to_network()
	P.sheets = 50
	P.TogglePower()
	C.powernet.avail = 50000 //the generator's own power only gets on the cable a few seconds in
	C.powernet.newavail = 50000
	live = new(edge)
	new /obj/structure/window/reinforced/fulltile(locate(gap.x, gap.y + 1, gap.z))
	new /obj/structure/window/reinforced/fulltile(locate(gap.x, gap.y - 1, gap.z))
	new /obj/structure/window/reinforced/fulltile(locate(gap.x + 1, gap.y, gap.z))
	bot.adjustBruteLoss(55)
	bot.forceMove(gap)

/datum/bot_scenario/adrift/pocket/live_grille/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/cable/under = locate() in get_turf(live)
	if(!under?.powernet || under.powernet.avail <= 0)
		fail_reason = "the grille has no power on it (the scenario's at fault)"
		return BOT_GYM_FAIL
	// A shock as it swings stops the blow, so the grille can come out of it unmarked
	if(live.obj_integrity < live.max_integrity || bot_transcript_said("breaking through the grille"))
		fail_reason = "it swung at the live grille"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/adrift/pocket/live_grille/on_timeout()
	return BOT_GYM_PASS

// Accidents (bot_witness.dm). The visitor throws a toolbox at a table (t) with the bot, or a bystander (Y), in the way.

/datum/bot_scenario/chat/accident_sorry
	name = "accident: hit by a toolbox thrown at a table and told sorry, it forgives and doesn't fight or call Security"
	desc = "A visitor throws a toolbox at the table behind the bot; it hits the bot on the way. \"Ow! Watch it!\", then the visitor says sorry and the bot forgives them: no fight, no call to Security. The user's sword, thrown at a table, hit the janitor beside it, who fought them through every sorry."
	time_limit = 20 SECONDS
	layout = list(
		"#########",
		"#C.B.t..#",
		"#########")
	var/obj/item/storage/toolbox/box
	var/say_sorry = TRUE
	var/thrown_at = 0

/datum/bot_scenario/chat/accident_sorry/post_spawn()
	..()
	box = new(visitor)
	visitor.put_in_active_hand(box)
	addtimer(CALLBACK(src, PROC_REF(throw_it)), 2 SECONDS)
	if(say_sorry)
		addtimer(CALLBACK(src, PROC_REF(visitor_says), "Sorry! That was meant for the table."), 6 SECONDS)

/datum/bot_scenario/chat/accident_sorry/proc/throw_it()
	if(QDELETED(visitor) || QDELETED(box))
		return
	log_line("visitor throws the toolbox at the table")
	thrown_at = world.time
	visitor.throw_item(first_placed("t"))

/datum/bot_scenario/chat/accident_sorry/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.attacker == visitor)
		fail_reason = "it fought the visitor"
		return BOT_GYM_FAIL
	if(bot_transcript_said("Security"))
		fail_reason = "it called Security"
		return BOT_GYM_FAIL
	if(thrown_at && world.time > thrown_at + 3 SECONDS && !bot.getBruteLoss())
		fail_reason = "the throw never hit it (the scenario's at fault)"
		return BOT_GYM_FAIL
	return bot_transcript_said("forgave") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// No sorry: in the end it's taken as the attack it looked like
/datum/bot_scenario/chat/accident_sorry/never_said
	name = "accident: hit by a toolbox thrown at a table and never told sorry, it holds off a while, then takes it as an attack"
	desc = "The same throw, and no sorry. It doesn't fight or report it straight away, but when the time to say sorry is up it does."
	time_limit = 50 SECONDS
	say_sorry = FALSE

/datum/bot_scenario/chat/accident_sorry/never_said/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(thrown_at && world.time > thrown_at + 3 SECONDS && !bot.getBruteLoss())
		fail_reason = "the throw never hit it (the scenario's at fault)"
		return BOT_GYM_FAIL
	if(brain.attacker == visitor || bot_transcript_said("Security"))
		if(world.time < thrown_at + 15 SECONDS)
			fail_reason = "it went for them straight away, with no time to say sorry"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Seen from across the room: the bystander hit, the sorry said, and nobody's called
/datum/bot_scenario/chat/accident_witnessed
	name = "accident: sees somebody hit by a toolbox thrown at a table, then sorry said, it doesn't call Security or step in"
	desc = "A doctor watches a visitor throw a toolbox at a table and hit the bystander in the way, then say sorry. It doesn't radio Security or go for the visitor. A doctor who saw the user's sword hit the janitor called Security and fought them for three minutes."
	job = "Medical Doctor"
	time_limit = 25 SECONDS
	layout = list(
		"#########",
		"#C.Y.t..#",
		"#...B...#",
		"#########")
	var/obj/item/storage/toolbox/box
	var/mob/living/carbon/human/bystander
	var/thrown_at = 0

/datum/bot_scenario/chat/accident_witnessed/post_spawn()
	..()
	bystander = stand_in(first_marker("Y"), "Bailey Bystander")
	box = new(visitor)
	visitor.put_in_active_hand(box)
	addtimer(CALLBACK(src, PROC_REF(throw_it)), 2 SECONDS)
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "Oh no, sorry! That was meant for the table."), 6 SECONDS)

/datum/bot_scenario/chat/accident_witnessed/proc/throw_it()
	if(QDELETED(visitor) || QDELETED(box))
		return
	log_line("visitor throws the toolbox at the table")
	thrown_at = world.time
	visitor.throw_item(first_placed("t"))

/datum/bot_scenario/chat/accident_witnessed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.attacker == visitor)
		fail_reason = "it went for the visitor"
		return BOT_GYM_FAIL
	if(bot_transcript_said("Security"))
		fail_reason = "it called Security"
		return BOT_GYM_FAIL
	if(thrown_at && world.time > thrown_at + 3 SECONDS && !bystander.getBruteLoss())
		fail_reason = "the throw never hit the bystander (the scenario's at fault)"
		return BOT_GYM_FAIL
	return (thrown_at && world.time > thrown_at + 18 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/accident_witnessed/release_run()
	if(bystander)
		qdel(bystander)
	return ..()

// Uncuffing Security's prisoner (bot_witness.dm)

/datum/bot_scenario/chat/uncuffing
	name = "uncuffing: a bystander objects and radios it in, and drops it at sorry and the cuffs back on"
	desc = "A visitor takes the cuffs off a prisoner Security wants. A doctor watching says that's Security's prisoner and radios it in; the visitor says sorry and puts the cuffs back on, and the doctor says never mind, and the charge comes off. The user uncuffed a traitor not knowing he was a prisoner."
	job = "Medical Doctor"
	time_limit = 45 SECONDS
	layout = list(
		"#########",
		"#C.Y..B.#",
		"#########")
	var/mob/living/carbon/human/prisoner
	var/stage = 0

/datum/bot_scenario/chat/uncuffing/post_spawn()
	..()
	prisoner = stand_in(first_marker("Y"), "Pat Prisoner")
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	var/datum/bot_wanted/W = new
	W.crime = "Theft"
	W.severity = BOT_CRIME_MINOR
	GLOB.bot_security_wanted[WEAKREF(prisoner)] = W
	visitor.forceMove(get_step(prisoner, WEST)) //within reach of the cuffs
	visitor.setDir(get_dir(visitor, prisoner))
	addtimer(CALLBACK(src, PROC_REF(take_cuffs_off)), 2 SECONDS)

/datum/bot_scenario/chat/uncuffing/proc/take_cuffs_off()
	if(QDELETED(visitor) || QDELETED(prisoner) || !prisoner.handcuffed)
		return
	log_line("visitor takes the prisoner's cuffs off")
	INVOKE_ASYNC(visitor, TYPE_PROC_REF(/mob, stripPanelUnequip), prisoner.handcuffed, prisoner, ITEM_SLOT_HANDCUFFED)

/datum/bot_scenario/chat/uncuffing/proc/put_them_back()
	var/obj/item/restraints/handcuffs/cuffs = locate() in visitor.held_items
	if(!cuffs)
		cuffs = locate() in get_turf(visitor)
		if(cuffs)
			visitor.put_in_hands(cuffs)
	if(!cuffs)
		log_line("the visitor's lost the cuffs")
		return
	visitor_says("Oh, sorry! I didn't know they were a prisoner.")
	log_line("visitor puts the cuffs back on")
	INVOKE_ASYNC(cuffs, TYPE_PROC_REF(/obj/item, attack), prisoner, visitor)

/datum/bot_scenario/chat/uncuffing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.attacker == visitor)
		fail_reason = "it went for the visitor"
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			if(prisoner.handcuffed || world.time < start_time + 4 SECONDS)
				return BOT_GYM_PENDING
			stage = 1
		if(1)
			if(bot_transcript_said("Security's prisoner") && bot_transcript_said("called in")) //the charge goes on record only with an officer about
				stage = 2
				addtimer(CALLBACK(src, PROC_REF(put_them_back)), 2 SECONDS)
			else if(world.time > start_time + 15 SECONDS)
				fail_reason = "nobody objected or reported it"
				return BOT_GYM_FAIL
		if(2)
			if(prisoner.handcuffed && !bot_get_wanted_entry(visitor) && bot_transcript_said("cuffs back on and said sorry"))
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/uncuffing/release_run()
	GLOB.bot_security_wanted -= WEAKREF(prisoner)
	GLOB.bot_security_wanted -= WEAKREF(visitor)
	if(prisoner)
		qdel(prisoner)
	return ..()

/// It's the prisoner: let out of its cuffs by somebody who isn't Security, it doesn't take it as being set on, and waits
/datum/bot_scenario/chat/uncuffed_prisoner
	name = "uncuffing: a law-abiding prisoner uncuffed by somebody who isn't Security doesn't fight them, and waits for Security"
	desc = "The bot is in cuffs and wanted. A visitor takes the cuffs off. It doesn't treat that as an attack: it says it'll wait for Security, and doesn't go for them."
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#C.B..#",
		"#######")

/datum/bot_scenario/chat/uncuffed_prisoner/post_spawn()
	..()
	bot.handcuffed = new /obj/item/restraints/handcuffs(bot)
	bot.update_handcuffed()
	var/datum/bot_wanted/W = new
	W.crime = "Theft"
	W.severity = BOT_CRIME_MINOR
	GLOB.bot_security_wanted[WEAKREF(bot)] = W
	visitor.forceMove(get_step(bot, WEST))
	addtimer(CALLBACK(src, PROC_REF(take_cuffs_off)), 2 SECONDS)

/datum/bot_scenario/chat/uncuffed_prisoner/proc/take_cuffs_off()
	if(QDELETED(visitor) || !bot.handcuffed)
		return
	log_line("visitor takes the bot's cuffs off")
	INVOKE_ASYNC(visitor, TYPE_PROC_REF(/mob, stripPanelUnequip), bot.handcuffed, bot, ITEM_SLOT_HANDCUFFED)

/datum/bot_scenario/chat/uncuffed_prisoner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.attacker == visitor)
		fail_reason = "it went for the visitor"
		return BOT_GYM_FAIL
	if(bot.handcuffed || world.time < start_time + 6 SECONDS)
		return BOT_GYM_PENDING
	return bot_transcript_said("wait") ? BOT_GYM_PASS : (world.time > start_time + 15 SECONDS ? BOT_GYM_FAIL : BOT_GYM_PENDING)

/datum/bot_scenario/chat/uncuffed_prisoner/release_run()
	GLOB.bot_security_wanted -= WEAKREF(bot)
	GLOB.bot_security_wanted -= WEAKREF(visitor)
	return ..()

// ---------------------------------------------------------------------------------------------
// Paced work (goals/tend_hydroponics.dm /datum/bot_step/paced next_click()): no clicks while it's down
// ---------------------------------------------------------------------------------------------

/// A paced step of its own that only counts its clicks, and those made while the bot was down.
/datum/bot_goal/gym_paced_count

/datum/bot_goal/gym_paced_count/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/gym_paced_count())

/datum/bot_strategy/gym_paced_count/New()
	. = ..()
	steps = list(new /datum/bot_step/paced/gym_count())

/datum/bot_strategy/gym_paced_count/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_step/paced/gym_count
	max_clicks = 400
	var/count = 0
	var/count_while_down = 0

/datum/bot_step/paced/gym_count/start(datum/bot_brain/bot)
	return TRUE

/datum/bot_step/paced/gym_count/do_click(datum/bot_brain/bot)
	count++
	if(bot.owner.incapacitated())
		count_while_down++
	return TRUE

// Bot Shift night28 crew 100 (2026-12-05): a test on the experimentor threw the scientist to -30 health, and a tenth of a second later
// the paced step's next click ejected the capacitor, from the floor, facing away.
/datum/bot_scenario/paced_while_down
	name = "paced work: no clicks while it's down, and on with it once it's up"
	desc = "A bot clicking away at paced work is knocked down for four seconds. It makes no click while it's down; once it's up the clicks go on."
	time_limit = 15 SECONDS
	layout = list(
		"#####",
		"#.B.#",
		"#####")
	var/datum/bot_step/paced/gym_count/step
	var/downed = FALSE
	var/count_at_down = 0

/datum/bot_scenario/paced_while_down/make_goal()
	var/datum/bot_goal/gym_paced_count/G = new
	G.target = bot
	return G

/datum/bot_scenario/paced_while_down/check()
	if(!step)
		var/list/steps = brain.current_strategy?.steps
		if(length(steps) && brain.current_step_index >= 1 && brain.current_step_index <= length(steps))
			step = steps[brain.current_step_index]
		if(!istype(step))
			step = null
			return BOT_GYM_PENDING
	if(step.count_while_down)
		fail_reason = "[step.count_while_down] clicks made while it was down"
		return BOT_GYM_FAIL
	if(!downed)
		if(step.count < 3)
			return BOT_GYM_PENDING
		downed = TRUE
		count_at_down = step.count
		bot.Paralyze(4 SECONDS)
		return BOT_GYM_PENDING
	if(bot.incapacitated())
		return BOT_GYM_PENDING
	return step.count > count_at_down ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/paced_while_down/on_timeout()
	if(!downed)
		fail_reason = "the paced work never got going: nothing tried"
		return BOT_GYM_FAIL
	if(step?.count_while_down)
		fail_reason = "[step.count_while_down] clicks made while it was down"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS //no clicks while down; the brain may have let the work go once it was knocked down

// Tonight's full gyms (night 2026-12-05): "science: reads a flux anomaly..." failed in the crowd in 5 of 13. The anomaly's shock had the
// scientist down as it reached for the analyser, and its three tries at it in a second each failed with no grip: the anomaly given up.
/datum/bot_scenario/pickup_while_down
	name = "pickup: knocked down as it reaches for a screwdriver, it takes it once it's up, not three grabs with no grip"
	desc = "A screwdriver beside the bot, which is sent to take it and knocked down for three seconds as it starts. It gets up and takes it."
	layout = list(
		"#####",
		"#Bs.#",
		"#####")
	time_limit = 20 SECONDS
	var/obj/item/screwdriver/driver

/datum/bot_scenario/pickup_while_down/setup()
	driver = new(first_marker("s"))

/datum/bot_scenario/pickup_while_down/post_spawn()
	bot.Paralyze(3 SECONDS)

/datum/bot_scenario/pickup_while_down/make_goal()
	return new /datum/bot_goal/take_item/exact(driver) //goals/take_item.dm take_in_hand()

/datum/bot_scenario/pickup_while_down/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.is_carried(driver) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/pickup_while_down/fetched
	name = "pickup: knocked down as it reaches for a screwdriver it was sent to find, it takes it once it's up"
	desc = "As above, sent to find a screwdriver, any one, as a tool for a job is fetched, rather than that one."

/datum/bot_scenario/pickup_while_down/fetched/make_goal()
	var/datum/bot_goal/acquire_item_type/G = new() //its pickup is try_pickup_target(), bot_items.dm
	G.item_type = /obj/item/screwdriver
	return G

/// A stop, drop and roll is six seconds down (resist_fire()), and the wait for the grip was five: a scientist set alight at a lathe didn't
/// pick up the screwdriver to shut its panel (night 2026-12-05).
/datum/bot_scenario/pickup_while_down/rolled
	name = "pickup: knocked down six seconds, as a roll is, as it reaches for a screwdriver, it takes it on the first go once it's up"
	desc = "As above, down for six seconds, as long as a stop, drop and roll keeps a player down. It takes the screwdriver without giving up on it first."

/datum/bot_scenario/pickup_while_down/rolled/post_spawn()
	bot.Paralyze(6 SECONDS)

/datum/bot_scenario/pickup_while_down/rolled/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.is_carried(driver))
		return BOT_GYM_PENDING
	if(goal_attempts > 1)
		fail_reason = "gave up on the screwdriver while down and took it on go [goal_attempts]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
