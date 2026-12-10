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

/// Bot Shift night2 run11, Pat Holloway: a miner left on harm intent from shooting at the fauna took out the same 4no raisins four times
/// in 9 minutes. Each click hit it with them and none went down.
/datum/bot_scenario/duty/meal/from_pocket/on_harm_intent
	name = "hungry bot on harm intent puts it back to help and eats"
	desc = "Hungry, a bag of raisins in its bag, and still on harm intent from a fight. It switches back to help and eats them."
	kit_backpack = list(/obj/item/reagent_containers/food/snacks/no_raisin)

/datum/bot_scenario/duty/meal/from_pocket/on_harm_intent/post_spawn()
	..()
	bot.a_intent = INTENT_HARM

/datum/bot_scenario/duty/meal/from_pocket/on_harm_intent/check()
	if(bot_transcript_said("giving up on /datum/bot_goal/have_meal"))
		fail_reason = "gave up the meal with the raisins in hand"
		return BOT_GYM_FAIL
	return ..()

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

/// Food with liquid electricity in it (goals/eat_and_drink.dm GLOB.bot_ethereal_food): the energy bar shocks anybody but an Ethereal.
/datum/bot_scenario/duty/meal/no_energy_bar
	name = "meals: at a snack machine with energy bars and candy, a bot that isn't an Ethereal buys the candy"
	desc = "The gym's eight snacks in a row: the bot bought High-power energy bars, whose wrapper says not to eat them unless you're an Ethereal, lay shocked 8 to 16 s and once gave its next meal up. Hungry, a snack machine with only energy bars and candy left: it buys and eats the candy."
	layout = list(
		"#########",
		"#B.....N#",
		"#########")

/datum/bot_scenario/duty/meal/no_energy_bar/setup()
	..()
	for(var/obj/machinery/vending/snack/V in first_marker("N"))
		for(var/datum/data/vending_product/R in V.product_records)
			if(!ispath(R.product_path, /obj/item/reagent_containers/food/snacks/energybar) && !ispath(R.product_path, /obj/item/reagent_containers/food/snacks/candy))
				R.amount = 0

/datum/bot_scenario/duty/meal/no_energy_bar/check()
	if(bot_transcript_said("vended High-power energy bars"))
		fail_reason = "bought an energy bar"
		return BOT_GYM_FAIL
	return ..()

/// Knocked down mid-bite (goals/eat_and_drink.dm waits_out_a_fall()): the snack picked back up and the meal finished, not given up.
/datum/bot_scenario/duty/meal/shocked_mid_bite
	name = "meals: shocked as it bites, the snack dropped, a bot gets up, picks it back up and eats it"
	desc = "The gym's eight snacks in a row: an energy bar's shock knocked the bot down as it went to bite the candy, the candy fell, and the meal was given up with the candy on the floor. Peckish, candy in its bag, shocked in its first click at it: it finishes the candy without giving the meal up."
	duty_type = /datum/bot_duty/eat_when_peckish
	start_nutrition = 260
	layout = list(
		"#######",
		"#B....#",
		"#######")
	kit_backpack = list(/obj/item/reagent_containers/food/snacks/candy)
	var/shocked = FALSE
	var/obj/item/reagent_containers/food/snacks/candy/candy

/datum/bot_scenario/duty/meal/shocked_mid_bite/post_spawn()
	..()
	brain.hunger_point = 320
	candy = locate(/obj/item/reagent_containers/food/snacks/candy) in bot.GetAllContents()
	if(candy)
		RegisterSignal(candy, COMSIG_ITEM_PRE_ATTACK, PROC_REF(bite))

/// The bite itself (the candy's attack chain from use_item_on()): the shock comes as it goes in, and the bite doesn't. The click's pause
/// (mid_click_until) was watched for on a timer every tick before, and on a loaded server the timers fell behind it: in 5 of 13 full gyms
/// the bot ate the candy before the shock ever came (night 2026-12-05).
/datum/bot_scenario/duty/meal/shocked_mid_bite/proc/bite(obj/item/source, atom/target, mob/user)
	SIGNAL_HANDLER
	if(shocked || user != bot || target != bot)
		return NONE
	shocked = TRUE
	UnregisterSignal(source, COMSIG_ITEM_PRE_ATTACK)
	INVOKE_ASYNC(src, PROC_REF(shock))
	return COMPONENT_NO_ATTACK

/datum/bot_scenario/duty/meal/shocked_mid_bite/proc/shock()
	bot.electrocute_act(10, "the gym", 1)
	log_line("shocked as it bit, the candy [(candy in bot.held_items) ? "still in hand" : "dropped"]")

/datum/bot_scenario/duty/meal/shocked_mid_bite/release_run()
	if(!QDELETED(candy))
		UnregisterSignal(candy, COMSIG_ITEM_PRE_ATTACK)
	return ..()

/datum/bot_scenario/duty/meal/shocked_mid_bite/check()
	if(bot_transcript_said("giving up on /datum/bot_goal/have_meal"))
		fail_reason = "gave the meal up after the shock"
		return BOT_GYM_FAIL
	if(!shocked)
		if(brain.meals_eaten)
			fail_reason = "setup: it ate the candy before the shock came (nothing tested)"
			return BOT_GYM_FAIL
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

/// Bot Shift night20 crew 40 (Terry Mwangi, Quinn Larsen): a scientist's breath mask came off for a meal and fell, the bartender beside it
/// picked it up and put it on, and the scientist's cover_mouth_again() took it off the bartender's face (ready_in_hand() took anything in
/// reach, on somebody or not), leaving the bartender's mask slot still holding it. As the hungry bot in a gas mask with a GPS in hand and no
/// bag: the mask falls when it comes off, somebody standing beside it puts it on, and once the burger's eaten it's still on their face.
/datum/bot_scenario/duty/meal/masked/worn_by_another
	name = "blockers: a mask that fell while a bot ate, put on by somebody beside it, stays on them"
	desc = "As the hungry bot in a gas mask, a GPS in one hand and no bag, so the mask falls when it comes off for the burger. Somebody beside it picks it up and puts it on. Once the burger's eaten, the mask is still on their face: the bot doesn't take it off them to put back on."
	layout = list(
		"#########",
		"#B.....t#",
		"#.......#",
		"#########")
	var/mob/living/carbon/human/bystander
	var/obj/item/clothing/mask/mask

/datum/bot_scenario/duty/meal/masked/worn_by_another/post_spawn()
	..()
	mask = bot.wear_mask
	qdel(bot.back)
	bot.put_in_hands(new /obj/item/gps(bot))

/datum/bot_scenario/duty/meal/masked/worn_by_another/check()
	if(!bystander && !QDELETED(mask) && isturf(mask.loc))
		for(var/turf/open/T in orange(1, bot))
			if(!is_blocked_turf(T))
				bystander = stand_in(T, "Casey Bystander")
				bystander.equip_to_slot_if_possible(mask, ITEM_SLOT_MASK, FALSE, TRUE, TRUE)
				log_line("the mask fell; [bystander] beside the bot put it on: [bystander.wear_mask == mask ? "yes" : "no"]")
				break
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bystander && (QDELETED(mask) || mask.loc != bystander || bystander.wear_mask != mask))
		fail_reason = "took the mask off [bystander]'s face: it's in [QDELETED(mask) ? "nothing" : "[mask.loc]"], their mask slot holds [bystander.wear_mask || "nothing"]"
		return BOT_GYM_FAIL
	if(!brain.meals_eaten || brain.state != BOT_STATE_WANDER || brain.current_goal)
		return BOT_GYM_PENDING
	if(!bystander)
		fail_reason = "SETUP: the mask never fell, so nobody else put it on"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The bartender's side of it: its mask slot still held the mask the scientist had taken off its face, and its next meal "took it off" from
/// 60 tiles away (remote_pickup), the scientist's slot holding it after that. A hungry bot whose mask slot still holds the gas mask somebody
/// across the room has on: it eats, and the mask stays on them.
/datum/bot_scenario/duty/meal/masked/slot_held_by_another
	name = "blockers: a hungry bot whose mask slot still holds a mask somebody across the room has on leaves it on them"
	desc = "A gas mask moved from the bot's face onto somebody across the room by a path that never emptied the bot's mask slot. The bot is hungry: it eats the burger, and the mask stays on the other person, not pulled off them from across the room."
	layout = list(
		"#############",
		"#B.....t...C#",
		"#############")
	var/mob/living/carbon/human/wearer
	var/obj/item/clothing/mask/mask
	var/setup_ok = FALSE

/datum/bot_scenario/duty/meal/masked/slot_held_by_another/post_spawn()
	..()
	mask = bot.wear_mask
	wearer = stand_in(first_marker("C"), "Casey Wearer")
	wearer.equip_to_slot_if_possible(mask, ITEM_SLOT_MASK, FALSE, TRUE, TRUE) //equip_to_slot() moves it, the bot's slot never lets go
	setup_ok = bot.wear_mask == mask && wearer.wear_mask == mask && mask.loc == wearer
	log_line("setup: the bot's mask slot holds [bot.wear_mask || "nothing"], the mask is on [mask.loc]")

/datum/bot_scenario/duty/meal/masked/slot_held_by_another/check()
	if(!setup_ok)
		fail_reason = "SETUP: the mask isn't on the other person with the bot's slot still holding it"
		return BOT_GYM_FAIL
	if(QDELETED(mask) || mask.loc != wearer || wearer.wear_mask != mask)
		fail_reason = "took the mask [wearer] has on off them from [get_dist(bot, wearer)] tiles away: it's in [QDELETED(mask) ? "nothing" : "[mask.loc]"]"
		return BOT_GYM_FAIL
	return ..()
