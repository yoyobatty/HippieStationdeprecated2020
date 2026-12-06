// Bot Gym scenarios for Robotics (goals/robotics.dm).
//
// Layout letters used here: R an exosuit fabricator (it puts what it prints on the tile south of it), e a stack of
// metal, k an empty first-aid kit, a a health analyzer, p a proximity sensor.

/// An exosuit fabricator that doesn't malfunction. Hippie's does about one print in 33 (mech_fabricator.dm, "scientist cremation": it sizzles and
/// sets the room alight a moment later), and a scenario that prints a robot arm and fails on the fire is testing the dice: the medibot one did in
/// 4 of a night's 59 full gyms, the cleanbot one in 3 (night 2026-12-06). The fire itself: duty/robotics/medibot/sizzles.
/obj/machinery/mecha_part_fabricator/steady

/obj/machinery/mecha_part_fabricator/steady/malfunction_act()
	return

/// One that malfunctions at its first print, and says when.
/obj/machinery/mecha_part_fabricator/sizzles
	var/sizzled_at = 0

/obj/machinery/mecha_part_fabricator/sizzles/process_malfunction(amount, malfunction_chance)
	return ..(amount, sizzled_at ? 0 : 100)

/obj/machinery/mecha_part_fabricator/sizzles/malfunction_act()
	if(!sizzled_at)
		sizzled_at = world.time
	return ..()

/datum/bot_scenario/duty/robotics
	duty_type = /datum/bot_duty/roboticist
	job = "Roboticist"
	time_limit = 180 SECONDS
	var/fab_type = /obj/machinery/mecha_part_fabricator/steady

/datum/bot_scenario/duty/robotics/setup()
	for(var/turf/T in markers["R"])
		place("R", new fab_type(T))
	for(var/turf/T in markers["e"])
		place("e", new /obj/item/stack/sheet/metal/fifty(T))
	for(var/turf/T in markers["k"])
		var/obj/item/storage/firstaid/regular/kit = new(T)
		for(var/obj/item/I in kit)
			qdel(I)
		place("k", kit)
	for(var/turf/T in markers["a"])
		place("a", new /obj/item/healthanalyzer(T))
	for(var/turf/T in markers["p"])
		place("p", new /obj/item/assembly/prox_sensor(T))

/datum/bot_scenario/duty/robotics/medibot
	name = "roboticist builds a medibot"
	desc = "A fabricator with nothing in its stores, and on the floor a stack of metal, an empty first-aid kit, a health analyzer and a proximity sensor. The roboticist feeds the machine, prints a robot arm and waits for it, then puts the medibot together a part at a time - each part in hand when it's used."
	layout = list(
		"##########",
		"#B.R.....#",
		"#........#",
		"#e.k.a.p.#",
		"##########")

/datum/bot_scenario/duty/robotics/medibot/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/mob/living/simple_animal/bot/medbot/made = locate() in arena_area
	if(!made || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	if(world.time - start_time < 20 SECONDS)
		fail_reason = "a medibot in [(world.time - start_time) / 10]s - the arm alone takes 20 to print"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The fabricator sizzles as the arm's printed, in the medibot room: nowhere in it is out of the machine's sight, and the bot looked for
/// such a floor, found none, and stood at its work till it caught light (four of a night's full gyms, night 2026-12-06).
/datum/bot_scenario/duty/robotics/medibot/sizzles
	name = "robotics: the fabricator sizzles as the arm's printed, in a room with nowhere out of its sight, so the roboticist gets past the fire's reach"
	desc = "The medibot room, its exosuit fabricator malfunctioning at its first print (about one print in 33 in the game): a warning, and a second and a half later the tiles within four alight. Nowhere in the room is out of the machine's sight; the far end is five tiles off, and that's where it goes."
	fab_type = /obj/machinery/mecha_part_fabricator/sizzles
	time_limit = 40 SECONDS

/datum/bot_scenario/duty/robotics/medibot/sizzles/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/mecha_part_fabricator/sizzles/fab = first_placed("R")
	if(!fab?.sizzled_at || world.time < fab.sizzled_at + 15)
		return BOT_GYM_PENDING
	var/dist = get_dist(bot, fab)
	if(dist <= 4 || bot.on_fire)
		fail_reason = "[dist] tiles from the fabricator[bot.on_fire ? ", on fire," : ""] when it went up"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A cleanbot (goals/robotics.dm build_cleanbot): no first-aid kit or analyzer for a medibot, a bucket and a sensor on the floor.
/datum/bot_scenario/duty/robotics/cleanbot
	name = "roboticist builds a cleanbot: the sensor on a bucket, then a robot arm it prints"
	desc = "A fabricator with nothing in its stores, a stack of metal, a bucket and a proximity sensor, and nothing for a medibot. The roboticist prints a robot arm, puts the sensor on the bucket and the arm on that, a part at a time, each in hand when it's used."
	layout = list(
		"##########",
		"#B.R.....#",
		"#........#",
		"#e..u..p.#",
		"##########")

/datum/bot_scenario/duty/robotics/cleanbot/setup()
	..()
	for(var/turf/T in markers["u"])
		place("u", new /obj/item/reagent_containers/glass/bucket(T))

/datum/bot_scenario/duty/robotics/cleanbot/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/mob/living/simple_animal/bot/cleanbot/made = locate() in arena_area
	if(!made || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	if(world.time - start_time < 20 SECONDS)
		fail_reason = "a cleanbot in [(world.time - start_time) / 10]s - the arm alone takes 20 to print"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
