// Bot Gym scenarios for Robotics (goals/robotics.dm).
//
// Layout letters used here: R an exosuit fabricator (it puts what it prints on the tile south of it), e a stack of
// metal, k an empty first-aid kit, a a health analyzer, p a proximity sensor.

/datum/bot_scenario/duty/robotics
	duty_type = /datum/bot_duty/roboticist
	job = "Roboticist"
	time_limit = 180 SECONDS

/datum/bot_scenario/duty/robotics/setup()
	for(var/turf/T in markers["R"])
		place("R", new /obj/machinery/mecha_part_fabricator(T))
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
