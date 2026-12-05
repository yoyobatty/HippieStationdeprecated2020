// Bot Gym scenarios for eating and drinking (goals/eat_and_drink.dm). The bot starts hungry and is
// handed nothing: the duty has to find the food.
//
// Layout letters used here: N a snack machine, H a hot drinks machine, t a table (the dish is put on it).

/datum/bot_scenario/duty/meal
	duty_type = /datum/bot_duty/eat_when_hungry
	job = "Assistant"
	time_limit = 60 SECONDS
	/// Nutrition the bot starts on - under 200 is properly hungry.
	var/start_nutrition = 150

/datum/bot_scenario/duty/meal/setup()
	for(var/turf/T in markers["N"])
		place("N", new /obj/machinery/vending/snack(T))
	for(var/turf/T in markers["H"])
		place("H", new /obj/machinery/vending/coffee(T))

/datum/bot_scenario/duty/meal/post_spawn()
	give_job_id()
	bot.set_nutrition(start_nutrition)

/// Litter still in the bot's hands.
/datum/bot_scenario/duty/meal/proc/holding_rubbish()
	for(var/obj/item/I in bot.held_items)
		if(istype(I, /obj/item/trash))
			return TRUE
	return FALSE

/datum/bot_scenario/duty/meal/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.meals_eaten || brain.state != BOT_STATE_WANDER || brain.current_goal)
		return BOT_GYM_PENDING
	if(holding_rubbish())
		fail_reason = "finished eating and is still holding the wrapper"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/meal/snack_machine
	name = "hungry bot buys a snack and eats it"
	desc = "Properly hungry, with a snack machine down the corridor. It walks over, pays for something, eats it a bite at a time, and gets rid of the wrapper."
	layout = list(
		"#########",
		"#B.....N#",
		"#########")

/datum/bot_scenario/duty/meal/from_pocket
	name = "hungry bot eats what's in its pocket"
	desc = "Hungry, with a snack already in the bag and a machine further off. It eats the one it has rather than buying another."
	layout = list(
		"#########",
		"#B.....N#",
		"#########")
	kit_backpack = list(/obj/item/reagent_containers/food/snacks/candy)

/datum/bot_scenario/duty/meal/from_pocket/check()
	. = ..()
	if(. == BOT_GYM_PASS && get_dist(bot, first_marker("B")) > 1)
		fail_reason = "walked to the machine with food in its bag"
		return BOT_GYM_FAIL

/datum/bot_scenario/duty/meal/off_the_counter
	name = "hungry bot takes a dish off the counter"
	desc = "A burger left out on a table. It picks it up and eats it rather than going to a machine."
	layout = list(
		"#########",
		"#B...t.N#",
		"#########")
	var/obj/item/reagent_containers/food/snacks/dish

/datum/bot_scenario/duty/meal/off_the_counter/setup()
	..()
	dish = new /obj/item/reagent_containers/food/snacks/burger/plain(first_marker("t"))

/datum/bot_scenario/duty/meal/off_the_counter/check()
	. = ..()
	if(. == BOT_GYM_PASS && !QDELETED(dish) && isturf(dish.loc))
		fail_reason = "ate something else and left the dish on the table"
		return BOT_GYM_FAIL

/datum/bot_scenario/duty/meal/not_raw
	name = "hungry bot doesn't eat raw ingredients"
	desc = "Hungry, with nothing to hand but a raw tomato and a slab of meat. It leaves them alone."
	layout = list(
		"#######",
		"#B....#",
		"#######")
	kit_backpack = list(/obj/item/reagent_containers/food/snacks/grown/tomato, /obj/item/reagent_containers/food/snacks/meat/slab)
	time_limit = 20 SECONDS

/datum/bot_scenario/duty/meal/not_raw/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.meals_eaten || !(locate(/obj/item/reagent_containers/food/snacks/grown/tomato) in bot.GetAllContents()))
		fail_reason = "ate the raw ingredients"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/meal/not_raw/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/duty/meal/coffee
	name = "bot has a coffee from the machine"
	desc = "Free time and a hot drinks machine nearby. It buys one, drinks it a gulp at a time, and doesn't keep the empty cup."
	duty_type = /datum/bot_duty/have_a_drink
	start_nutrition = 350
	layout = list(
		"#########",
		"#B.....H#",
		"#########")
	time_limit = 120 SECONDS

/datum/bot_scenario/duty/meal/coffee/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.drinks_drunk || brain.state != BOT_STATE_WANDER || brain.current_goal)
		return BOT_GYM_PENDING
	for(var/obj/item/reagent_containers/food/drinks/D in bot.GetAllContents())
		if(!D.reagents?.total_volume)
			fail_reason = "kept the empty cup"
			return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Junk food it's sick of (goals/eat_and_drink.dm sick_of_junk()): told once it won't go down, it goes for something proper rather than
/// trying the same jerky every few minutes.
/datum/bot_scenario/duty/meal/sick_of_junk
	name = "blockers: a bot sick of junk food goes for a proper dish, not the jerky in its bag again"
	desc = "Cam Oyelaran bought beef jerky, was told it didn't feel like any more junk food, and tried the same jerky every few minutes for 13.8 minutes (Bot Shift blockers13 run1). Peckish, its satiety low from snacks, the jerky in its bag and a burger out on a table: one refusal at most, then the burger."
	duty_type = /datum/bot_duty/eat_when_peckish
	time_limit = 90 SECONDS
	start_nutrition = 260
	layout = list(
		"###########",
		"#B.......t#",
		"###########")
	kit_backpack = list(/obj/item/reagent_containers/food/snacks/sosjerky)
	var/obj/item/reagent_containers/food/snacks/dish

/datum/bot_scenario/duty/meal/sick_of_junk/setup()
	..()
	dish = new /obj/item/reagent_containers/food/snacks/burger/plain(first_marker("t"))

/datum/bot_scenario/duty/meal/sick_of_junk/post_spawn()
	..()
	bot.satiety = -200 //what a run of snack machine fare leaves
	brain.hunger_point = 320

/datum/bot_scenario/duty/meal/sick_of_junk/check()
	var/refusals = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/have_meal"))
			refusals++
	if(refusals > 1)
		fail_reason = "gave up on a meal [refusals] times: back at the junk food it won't eat"
		return BOT_GYM_FAIL
	if(!QDELETED(dish) && isturf(dish.loc))
		return bot_lost() ? BOT_GYM_FAIL : BOT_GYM_PENDING
	return ..()

/// A mask over its mouth (goals/eat_and_drink.dm uncover_mouth_for()): off first to eat, in air it can breathe.
/datum/bot_scenario/duty/meal/masked
	name = "blockers: a hungry bot in a gas mask takes it off to eat"
	desc = "A miner in the mining base with the explorer mask it had put on for Lavaland gave up its meal six times in eleven minutes, the cheesie honkers in hand each time: nothing went down through the mask (Bot Shift ev1204 run5, Quinn Larsen). Hungry, a gas mask on, a burger out on the table: the mask comes off and the burger's eaten."
	layout = list(
		"#########",
		"#B.....t#",
		"#########")
	var/obj/item/reagent_containers/food/snacks/dish

/datum/bot_scenario/duty/meal/masked/setup()
	..()
	dish = new /obj/item/reagent_containers/food/snacks/burger/plain(first_marker("t"))

/datum/bot_scenario/duty/meal/masked/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)

/datum/bot_scenario/duty/meal/masked/check()
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/have_meal"))
			fail_reason = "gave up on the meal with the mask on"
			return BOT_GYM_FAIL
	return ..()

/// A hardsuit's helmet up and a breath mask under it (goals/eat_and_drink.dm mouth_covers()): both come off to eat, not the mask alone.
/datum/bot_scenario/duty/meal/masked/hardsuit
	name = "blockers: a hungry bot in a hardsuit, helmet up and a breath mask under it, takes both off to eat"
	desc = "Only the mask came off, the helmet stayed over its mouth and nothing went down; its EVA gear-up had the mask straight back on, and 286 meals were given up that way in one batch (Bot Shift fin1205, Jordan Blake). Hungry, in an engineering hardsuit with the helmet up and a breath mask on, a burger out on the table: the helmet goes back into the suit, the mask comes off and the burger's eaten."

/datum/bot_scenario/duty/meal/masked/hardsuit/post_spawn()
	..()
	qdel(bot.wear_mask)
	qdel(bot.head)
	qdel(bot.wear_suit)
	var/obj/item/clothing/suit/space/hardsuit/engine/suit = new(bot)
	bot.equip_to_slot_or_del(suit, ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	suit.ToggleHelmet()
	if(bot.head != suit.helmet || !bot.is_mouth_covered(head_only = TRUE) || !bot.is_mouth_covered(mask_only = TRUE))
		log_line("SETUP: the helmet isn't up, or the mask isn't on")

/datum/bot_scenario/duty/meal/masked/hardsuit/check()
	var/obj/item/clothing/suit/space/hardsuit/suit = bot.wear_suit
	if(!istype(suit) || QDELETED(suit.helmet))
		fail_reason = "the hardsuit or its helmet is gone"
		return BOT_GYM_FAIL
	if(brain.meals_eaten && suit.helmet.loc != suit && suit.helmet.loc != bot)
		fail_reason = "took the hardsuit's helmet off loose ([suit.helmet.loc]), not back into the suit"
		return BOT_GYM_FAIL
	var/list/when = list()
	for(var/line in transcript)
		if(findtext(line, "taking off"))
			var/at = copytext(line, 1, findtext(line, ":"))
			if(at in when)
				fail_reason = "the helmet and the mask came off in the same instant"
				return BOT_GYM_FAIL
			when += at
	return ..()

/// A mask that won't come off (mouth_covers() is null): no meal's started that can't be eaten, nothing bought and given up on.
/datum/bot_scenario/duty/meal/masked/stuck
	name = "blockers: a hungry bot whose mask won't come off doesn't go for a meal"
	desc = "Hungry, a gas mask on that won't come off, a burger out on the table. It leaves the burger be, rather than pick it up, fail to eat it, give up and go again."
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/meal/masked/stuck/post_spawn()
	..()
	ADD_TRAIT(bot.wear_mask, TRAIT_NODROP, "bot_gym")

/datum/bot_scenario/duty/meal/masked/stuck/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/have_meal"))
		fail_reason = "went for a meal it couldn't eat and gave up on it"
		return BOT_GYM_FAIL
	if(bot_transcript_said("taking off"))
		fail_reason = "took something off with the mask stuck on"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/meal/masked/stuck/on_timeout()
	if(!bot.wear_mask || !HAS_TRAIT(bot.wear_mask, TRAIT_NODROP))
		fail_reason = "SETUP: the mask isn't on, or isn't stuck"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
