// Bot Gym scenarios for the cook (goals/cook.dm). The cook is handed nothing: its own round has to
// find the ingredients, the machine and the counter.
//
// Layout letters used here: u a microwave, p a food processor, R the produce smartfridge, e an egg box,
// k a locked meat fridge, t the serving table.

/datum/bot_scenario/duty/cook
	duty_type = /datum/bot_duty/cook
	job = "Cook"
	time_limit = 120 SECONDS
	max_goal_attempts = 20
	/// What should end up on the serving table, and how many of them at least.
	var/dish_type
	var/dishes_wanted = 2
	/// What the smartfridge starts with.
	var/list/fridge_stock

/datum/bot_scenario/duty/cook/setup()
	for(var/turf/T in markers["u"])
		place("u", new /obj/machinery/microwave(T))
	for(var/turf/T in markers["p"])
		place("p", new /obj/machinery/processor(T))
	for(var/turf/T in markers["y"])
		place("y", new /obj/machinery/deepfryer(T))
	for(var/turf/T in markers["e"])
		place("e", new /obj/item/storage/fancy/egg_box(T))
	for(var/turf/T in markers["k"])
		place("k", new /obj/structure/closet/secure_closet/freezer/meat(T))
	for(var/turf/T in markers["R"])
		var/obj/machinery/smartfridge/fridge = new(T)
		for(var/path in fridge_stock)
			new path(fridge)
		fridge.update_icon()
		place("R", fridge)

/datum/bot_scenario/duty/cook/post_spawn()
	give_job_id(list(ACCESS_KITCHEN))

/datum/bot_scenario/duty/cook/proc/served()
	. = 0
	for(var/turf/T in markers["t"])
		for(var/obj/item/I in T)
			if(istype(I, dish_type))
				.++

/datum/bot_scenario/duty/cook/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return served() >= dishes_wanted ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/cook/boiled_eggs
	name = "cook boils eggs and puts them out"
	desc = "An egg box on the floor, a microwave, a serving table. The cook picks the box up, puts eggs in the microwave one at a time, starts it, waits, and sets the boiled eggs out on the table."
	layout = list(
		"###########",
		"#..u...t..#",
		"#B.e......#",
		"###########")
	dish_type = /obj/item/reagent_containers/food/snacks/boiledegg

/// Nudged a tile off the microwave as it loads it (goals/cook.dm step_back_to_machine()): a step back, and on.
/datum/bot_scenario/duty/cook/boiled_eggs/nudged
	name = "cook nudged a tile off the microwave as it puts an egg in steps back and boils the eggs"
	desc = "Bot Shift night29 crew 100, Noel Abernathy: the bartender wandering past moved the cook a tile off the microwave as it put an egg in, the egg 'wouldn't go in', boiled eggs were given up and the microwave marked off for two minutes, and the next dish stood 1m 48s waiting for it. The egg scenario, the cook moved a tile back from the microwave in a click at it: it steps back, and the eggs are boiled and put out with no dish given up."
	var/nudged = FALSE

/datum/bot_scenario/duty/cook/boiled_eggs/nudged/post_spawn()
	..()
	lie_in_wait()

/// In a click at the microwave (human_pause()) as it loads it: moved one tile off it. Looked for every tick, as a click's pause is shorter than
/// the gym's check() comes round on a busy server.
/datum/bot_scenario/duty/cook/boiled_eggs/nudged/proc/lie_in_wait()
	if(nudged || QDELETED(bot) || QDELETED(brain))
		return
	var/obj/machinery/microwave/W = locate() in first_marker("u")
	var/datum/bot_step/S = (brain.current_strategy && brain.current_step_index <= length(brain.current_strategy.steps)) ? brain.current_strategy.steps[brain.current_step_index] : null
	if(W && !W.operating && istype(S, /datum/bot_step/paced/run_kitchen_machine) && world.time < brain.mid_click_until && bot.Adjacent(W))
		for(var/turf/T in orange(1, bot))
			if(get_dist(T, W) == 2 && !T.density && !(locate(/mob/living) in T) && bot.Move(T, get_dir(bot, T)))
				nudged = TRUE
				log_line("nudged a tile off the microwave, to ([T.x], [T.y])")
				return
	addtimer(CALLBACK(src, PROC_REF(lie_in_wait)), world.tick_lag)

/datum/bot_scenario/duty/cook/boiled_eggs/nudged/check()
	if(bot_transcript_said("giving up on /datum/bot_goal/cook_dish"))
		fail_reason = "gave the eggs up after the nudge"
		return BOT_GYM_FAIL
	if(!nudged)
		if(served())
			fail_reason = "setup: eggs out before the nudge came (nothing tested)"
			return BOT_GYM_FAIL
		return bot_lost() ? BOT_GYM_FAIL : BOT_GYM_PENDING
	return ..()

/datum/bot_scenario/duty/cook/tater_tots
	name = "cook makes tater tots from the smartfridge"
	desc = "Potatoes in the produce smartfridge and a food processor. The cook takes potatoes out one press at a time, runs them through the processor and puts the tater tots out."
	layout = list(
		"###########",
		"#R.p...t..#",
		"#B........#",
		"###########")
	dish_type = /obj/item/reagent_containers/food/snacks/tatortot
	fridge_stock = list(/obj/item/reagent_containers/food/snacks/grown/potato, /obj/item/reagent_containers/food/snacks/grown/potato, /obj/item/reagent_containers/food/snacks/grown/potato)

/datum/bot_scenario/duty/cook/steak
	name = "cook gets meat from the meat fridge for steak"
	desc = "The meat is in a locked meat fridge. The cook unlocks and opens it with its ID, takes slabs to the microwave, and puts the steaks out."
	layout = list(
		"###########",
		"#k.u...t..#",
		"#B........#",
		"###########")
	dish_type = /obj/item/reagent_containers/food/snacks/meat/steak

// Layout letter y: a deep fryer.
/datum/bot_scenario/duty/cook/fried_potatoes
	name = "cook fries potatoes in the deep fryer, one at a time, and takes each out when it dings"
	desc = "Potatoes in the smartfridge and a deep fryer, which no cook went near. One potato in, a wait for the ding, out with an empty hand before it burns, the next one in, and the lot set out on the counter."
	time_limit = 300 SECONDS
	layout = list(
		"###########",
		"#R.y...t..#",
		"#B........#",
		"###########")
	dish_type = /obj/item/reagent_containers/food/snacks/deepfryholder
	fridge_stock = list(/obj/item/reagent_containers/food/snacks/grown/potato, /obj/item/reagent_containers/food/snacks/grown/potato, /obj/item/reagent_containers/food/snacks/grown/potato)

/datum/bot_scenario/duty/cook/fried_potatoes/check()
	for(var/turf/T in markers["t"])
		for(var/obj/item/reagent_containers/food/snacks/deepfryholder/fried in T)
			if(findtext(fried.name, "physical manifestation")) //what a minute in the oil comes out as (deepfryholder/fry())
				fail_reason = "left one in the oil until it was past eating"
				return BOT_GYM_FAIL
	return ..()


/// Bot Shift night2 run10, Shay Okonkwo: a cook laid its dough on the table, another cook picked it up, and the first rolled it out with its
/// rolling pin in the other cook's hands. A player can't click a thing somebody else is holding. Rolled out facing away, too: face_atom()
/// does nothing for a thing that isn't on a tile of its own.
/datum/bot_scenario/click_reach
	name = "cook: no click on dough in somebody else's hands, and a click into a box on the table turns it to the table"
	desc = "A cook with a rolling pin, a crewman beside it holding dough, and a box on the table on its other side with a dough slice in it. Its rolling pin on the held dough is no click at all. Its hand into the box turns it to face the table."
	job = "Cook"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#.H.#",
		"#.B.#",
		"#.t.#",
		"#####")
	var/mob/living/carbon/human/holder
	var/obj/item/reagent_containers/food/snacks/dough/dough
	var/obj/item/reagent_containers/food/snacks/doughslice/slice
	var/obj/item/kitchen/rollingpin/pin

/datum/bot_scenario/click_reach/make_goal()
	return null

/datum/bot_scenario/click_reach/post_spawn()
	holder = stand_in(first_marker("H"), "Hol Der")
	ADD_TRAIT(holder, TRAIT_PUSHIMMUNE, "bot_gym")
	dough = new(holder)
	holder.put_in_hands(dough)
	var/obj/item/storage/box/B = new(first_marker("t"))
	slice = new(B)
	pin = new(bot)
	bot.put_in_hands(pin)

/datum/bot_scenario/click_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 1 SECONDS)
		return BOT_GYM_PENDING
	if(brain.use_item_on(pin, dough))
		fail_reason = "used its rolling pin on the dough in [holder]'s hands"
		return BOT_GYM_FAIL
	bot.setDir(NORTH)
	brain.use_atom(slice)
	if(bot.dir != SOUTH)
		fail_reason = "reached into the box on the table facing [dir2text(bot.dir)]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
