// Free time. What crew do with a quiet minute, for the bots that go in for it (bot_brain.habits,
// bot_personality.dm) - asked for only when a bot was about to stroll off somewhere anyway:
//
//  - smokers light up: a cigarette out of the pack (pack clicked on yourself), the lighter flicked
//    on and held to it, lighter off and away. No pack or lighter: the cigarette machine, once in a
//    while. Never with a mask on, and never where the air's no good.
//  - animal lovers make a fuss of whatever pet is nearby: a help-intent click or three.
//  - gamers play the arcade's Space Villain: attack, heal when it's going badly, recharge when out
//    of magic - the game's own rules (arcade.dm), a move every second or so, and they take the prize.

/datum/bot_brain
	var/next_smokes_shop_time = 0
	var/cigarettes_smoked = 0
	var/animals_petted = 0
	var/arcade_games_played = 0

// ---------------------------------------------------------------------------------------------
// A smoke
// ---------------------------------------------------------------------------------------------

/datum/bot_brain/proc/carried_cigarette_pack()
	for(var/obj/item/storage/fancy/cigarettes/P in owner.GetAllContents())
		if(locate(/obj/item/clothing/mask/cigarette) in P)
			return P
	return null

/datum/bot_duty/smoke
	name = "having a smoke"
	tier = BOT_DUTY_LEISURE
	pastime = TRUE
	interval_min = 3000
	interval_max = 6000

/datum/bot_duty/smoke/applies_to(datum/bot_brain/bot)
	return ..() && bot.has_habit(BOT_HABIT_SMOKER)

/datum/bot_duty/smoke/try_start(datum/bot_brain/bot)
	if(bot.owner.wear_mask || !bot.air_is_breathable())
		return FALSE
	if(bot.carried_cigarette_pack() && bot.find_carried_tool(/obj/item/lighter))
		return bot.assign_goal(new /datum/bot_goal/smoke())
	if(world.time < bot.next_smokes_shop_time)
		return FALSE
	bot.next_smokes_shop_time = world.time + 10 MINUTES
	return bot.assign_goal(new /datum/bot_goal/buy_smokes())

/datum/bot_goal/smoke
	doing = "having a smoke"

/datum/bot_goal/smoke/resolve_target(datum/bot_brain/bot)
	target = bot.owner

/datum/bot_goal/smoke/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/leisure/S = new
	S.steps = list(new /datum/bot_step/light_cigarette())
	return list(S)

/datum/bot_strategy/leisure/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/datum/bot_step/light_cigarette/execute(datum/bot_brain/bot)
	var/obj/item/storage/fancy/cigarettes/pack = bot.carried_cigarette_pack()
	var/obj/item/lighter/lighter = bot.find_carried_tool(/obj/item/lighter)
	if(!pack || !lighter || bot.owner.wear_mask)
		return GOAL_STEP_FAIL
	// The pack clicked on yourself puts one straight in the mouth (fancy/cigarettes/attack()).
	if(!bot.use_item_on(pack, bot.owner))
		return GOAL_STEP_FAIL
	var/obj/item/clothing/mask/cigarette/cig = bot.owner.wear_mask
	if(!istype(cig))
		return GOAL_STEP_FAIL
	bot.put_away(pack, allow_equip = FALSE)
	// The pack put away is an input, and the lighter drawn the next, a beat on (hand_beat(), bot_human.dm): 105 smokes in the 12 shifts of
	// Bot Shift fin1205b drew it in the instant the pack went (the telemetry's instant_swap)
	bot.hand_beat()
	if(QDELETED(bot.owner) || QDELETED(lighter) || QDELETED(cig) || bot.owner.wear_mask != cig)
		return GOAL_STEP_FAIL
	if(!lighter.lit)
		bot.toggle_in_hand(lighter)
	bot.use_item_on(lighter, bot.owner) //lighter/attack(): held to the cigarette
	if(!QDELETED(lighter) && lighter.lit)
		bot.toggle_in_hand(lighter)
	bot.put_away(lighter, allow_equip = FALSE)
	if(QDELETED(cig) || !cig.lit)
		return GOAL_STEP_FAIL
	bot.cigarettes_smoked++
	bot_log(bot, "lit a cigarette")
	return GOAL_STEP_SUCCESS

/datum/bot_goal/buy_smokes
	lawful = TRUE
	doing = "getting some cigarettes"

/datum/bot_goal/buy_smokes/resolve_target(datum/bot_brain/bot)
	target = bot.find_fare_vendor(list(/obj/machinery/vending/cigarette), /obj/item/storage/fancy/cigarettes, 40) //goals/eat_and_drink.dm

/datum/bot_goal/buy_smokes/get_strategies(datum/bot_brain/bot)
	var/list/wanted = list()
	if(!bot.carried_cigarette_pack())
		wanted += /obj/item/storage/fancy/cigarettes
	if(!bot.find_carried_tool(/obj/item/lighter))
		wanted += /obj/item/lighter/greyscale
	var/datum/bot_strategy/leisure/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/vend_products(wanted))
	return list(S)

/// And straight into the first one out of the pack.
/datum/bot_goal/buy_smokes/on_success(datum/bot_brain/bot)
	if(!bot.owner.wear_mask)
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/smoke()))

// ---------------------------------------------------------------------------------------------
// The station's animals
// ---------------------------------------------------------------------------------------------

/// A living, friendly animal near enough to wander over to, and one it can get to: the nearest it has a way to stand beside by its own doors.
/// Runtime behind the glass of the CMO's office, Poly in the Chief Engineer's, Ian in the HoP's and the performers' pets were set off for on
/// sight and given up at the end of the route search: 32 of the 43 times a pet was given up on in a batch.
/datum/bot_brain/proc/find_pet_to_fuss()
	var/list/near = list() //animal -> how far off
	for(var/mob/living/simple_animal/A in view(9, owner))
		if(A.stat == DEAD || !isturf(A.loc))
			continue
		if(!istype(A, /mob/living/simple_animal/pet) && !istype(A, /mob/living/simple_animal/parrot) && !istype(A, /mob/living/simple_animal/cow) && !istype(A, /mob/living/simple_animal/chicken))
			continue
		near[A] = get_dist(owner, A)
	for(var/tries in 1 to 3)
		var/mob/living/simple_animal/nearest = null
		for(var/mob/living/simple_animal/A as anything in near)
			if(!nearest || near[A] < near[nearest])
				nearest = A
		if(!nearest)
			return null
		if(can_get_beside(nearest))
			return nearest
		near -= nearest
	return null

/// Whether there's a tile beside A that this bot can walk to by its own doors and reach A from by hand: not one across a window or a
/// shut windoor (adjacent_turf_candidates() with A to reach: the same tiles the walk itself picks from, bot_movement.dm).
/datum/bot_brain/proc/can_get_beside(atom/movable/A)
	var/turf/T = get_turf(A)
	if(!T || QDELETED(owner))
		return FALSE
	if(owner.Adjacent(A))
		return TRUE
	var/obj/item/card/id/id_card = route_card()
	begin_reach_scope()
	. = FALSE
	pathing_no_tailgating = !is_shut_in()
	for(var/turf/beside in adjacent_turf_candidates(T, A))
		if(length(bot_path_to(beside, /turf/proc/Distance_cardinal, /turf/proc/bot_reachable_strict, id_card, !can_path_through_space())))
			. = TRUE
			break
	pathing_no_tailgating = FALSE
	end_reach_scope()

/datum/bot_duty/pet_animal
	name = "petting an animal"
	tier = BOT_DUTY_LEISURE
	pastime = TRUE
	interval_min = 900
	interval_max = 2400

/datum/bot_duty/pet_animal/applies_to(datum/bot_brain/bot)
	return ..() && bot.has_habit(BOT_HABIT_ANIMAL_LOVER)

/datum/bot_duty/pet_animal/try_start(datum/bot_brain/bot)
	var/mob/living/simple_animal/pet = bot.find_pet_to_fuss()
	return pet ? bot.assign_goal(new /datum/bot_goal/pet_animal(pet)) : FALSE

/datum/bot_goal/pet_animal
	lawful = TRUE

/datum/bot_goal/pet_animal/New(mob/living/simple_animal/pet)
	. = ..()
	target = pet
	doing = "saying hello to [pet]"

/datum/bot_goal/pet_animal/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/pet_animal/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/leisure/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/pet_animal())
	return list(S)

/datum/bot_step/paced/pet_animal
	var/pets = 0
	var/pets_wanted = 2

/datum/bot_step/paced/pet_animal/start(datum/bot_brain/bot)
	pets = 0
	pets_wanted = rand(2, 4)
	return TRUE

/datum/bot_step/paced/pet_animal/do_click(datum/bot_brain/bot)
	var/mob/living/simple_animal/pet = bot.current_goal?.target
	if(pets >= pets_wanted || QDELETED(pet) || pet.stat == DEAD || !bot.owner.Adjacent(pet))
		return FALSE
	bot.owner.a_intent = INTENT_HELP
	if(!bot.use_atom(pet))
		return FALSE
	pets++
	wait_for = rand(8, 20)
	return TRUE

/datum/bot_step/paced/pet_animal/finish(datum/bot_brain/bot)
	if(pets)
		bot.animals_petted++
	return pets ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// The arcade
// ---------------------------------------------------------------------------------------------

/// The nearest working, unrigged Space Villain machine it has a way to, within 25 tiles, or null.
/datum/bot_brain/proc/find_arcade_machine()
	var/list/near = list()
	for(var/obj/machinery/computer/arcade/battle/A as anything in bot_instances_of(/obj/machinery/computer/arcade/battle))
		if(QDELETED(A) || A.z != owner.z || (A.stat & (BROKEN|NOPOWER)) || (A.obj_flags & EMAGGED) || taken_by_another(A))
			continue //a rigged machine kills whoever loses on it
		var/dist = get_dist(owner, A)
		if(dist > 25 || (gym_run && get_area(A) != get_area(owner)))
			continue
		near[A] = dist
	// The nearest it has a way to: the Captain's Office has one, and a game of Orion there was set off for and given up at the end of the
	// route search 37 times in a batch, and one in a maintenance room behind a door 17 more.
	for(var/tries in 1 to 3)
		var/obj/machinery/computer/arcade/battle/best
		for(var/obj/machinery/computer/arcade/battle/A as anything in near)
			if(!best || near[A] < near[best])
				best = A
		if(!best)
			return null
		if(can_walk_lawfully_to(best))
			return best
		near -= best
	return null

/datum/bot_duty/play_arcade
	name = "playing the arcade"
	tier = BOT_DUTY_LEISURE
	pastime = TRUE
	interval_min = 3000
	interval_max = 6000

/datum/bot_duty/play_arcade/applies_to(datum/bot_brain/bot)
	return ..() && bot.has_habit(BOT_HABIT_GAMER)

/datum/bot_duty/play_arcade/try_start(datum/bot_brain/bot)
	return bot.find_arcade_machine() ? bot.assign_goal(new /datum/bot_goal/play_arcade()) : FALSE

/datum/bot_goal/play_arcade
	lawful = TRUE
	exclusive = TRUE //one player to a machine
	doing = "playing the arcade"

/datum/bot_goal/play_arcade/resolve_target(datum/bot_brain/bot)
	target = bot.find_arcade_machine()

/datum/bot_goal/play_arcade/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/leisure/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/play_arcade())
	return list(S)

/// One game of Space Villain, a move at a time, by the buttons on its screen (arcade/battle/Topic()).
/datum/bot_step/paced/play_arcade
	var/obj/machinery/computer/arcade/battle/machine
	var/moves = 0

/datum/bot_step/paced/play_arcade/start(datum/bot_brain/bot)
	machine = bot.current_goal?.target
	moves = 0
	if(!istype(machine) || !bot.owner.Adjacent(machine))
		return FALSE
	bot.owner.face_atom(machine)
	if(machine.gameover) //"New Game"
		bot.human_pause(machine)
		bot.telemetry_ui_action(machine, "new game")
		machine.temp = "New Round"
		machine.player_hp = 30
		machine.player_mp = 10
		machine.enemy_hp = 45
		machine.enemy_mp = 20
		machine.gameover = FALSE
		machine.turtle = 0
	bot_log(bot, "playing [machine]")
	return TRUE

/datum/bot_step/paced/play_arcade/do_click(datum/bot_brain/bot)
	// A game usually runs 20-40 moves, but one where both sides keep healing can go past a hundred - and a player
	// that far in sees it out.
	if(QDELETED(machine) || machine.gameover || moves >= 150 || !bot.owner.Adjacent(machine) || (machine.stat & (BROKEN|NOPOWER)))
		return FALSE
	if(machine.blocked)
		wait_for = 5
		return TRUE
	bot.human_pause(machine)
	if(QDELETED(machine) || machine.gameover || machine.blocked || !bot.owner.Adjacent(machine))
		return FALSE
	// The step's own `machine` is cleared when the game's given up (finish()), and a move sleeps a second in the middle: a game
	// given up during that second was a null read here, once in twelve shifts. The move's own hold on it sees the move out.
	var/obj/machinery/computer/arcade/battle/game = machine
	bot.owner.face_atom(game)
	game.blocked = TRUE
	if(game.player_hp <= 10 && game.player_mp >= 4)
		bot.telemetry_ui_action(game, "heal")
		var/cost = rand(1, 3)
		var/healed = rand(6, 8)
		game.temp = "You use [cost] magic to heal for [healed] damage!"
		playsound(game.loc, 'sound/arcade/heal.ogg', 50, 1, extrarange = -3, falloff = 10)
		game.turtle++
		sleep(10)
		game.player_mp -= cost
		game.player_hp += healed
	else if(game.player_mp <= 3)
		bot.telemetry_ui_action(game, "recharge")
		var/charged = rand(4, 7)
		game.temp = "You regain [charged] points"
		playsound(game.loc, 'sound/arcade/mana.ogg', 50, 1, extrarange = -3, falloff = 10)
		game.player_mp += charged
		if(game.turtle > 0)
			game.turtle--
		sleep(10)
	else
		bot.telemetry_ui_action(game, "attack")
		var/hit = rand(2, 6)
		game.temp = "You attack for [hit] damage!"
		playsound(game.loc, 'sound/arcade/hit.ogg', 50, 1, extrarange = -3, falloff = 10)
		if(game.turtle > 0)
			game.turtle--
		sleep(10)
		game.enemy_hp -= hit
	if(QDELETED(game))
		return FALSE
	game.arcade_action(bot.owner)
	if(machine != game)
		return FALSE
	moves++
	wait_for = rand(3, 10)
	return TRUE

/datum/bot_step/paced/play_arcade/finish(datum/bot_brain/bot)
	if(!moves || QDELETED(machine))
		machine = null
		return GOAL_STEP_FAIL
	bot.arcade_games_played++
	var/won = machine.gameover && (machine.enemy_hp <= 0 || machine.enemy_mp <= 0)
	if(won)
		// The prize drops out at the machine's feet.
		for(var/obj/item/prize in get_turf(machine))
			if(bot.take_in_hand(prize))
				bot.put_away(prize)
			break
		if(prob(50))
			bot.say_after_typing(pick("Yes!", "Ha, got him.", "Too easy."))
	else if(machine.gameover && prob(50))
		bot.say_after_typing(pick("Damn.", "Rigged.", "One more go and I'd have had him."))
	machine = null
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Keeping fit
// ---------------------------------------------------------------------------------------------

// The weight machines and the punching bag (mining/lavaland/ruins/gym.dm, which is where the game keeps them: the station's
// fitness room has the same ones). A click on a weight machine puts whoever clicked on it for a set, about ten seconds they
// can't move for; a click on the bag is a punch. Either leaves them feeling better for a while (the exercise mood). Nobody
// used them: somebody who keeps fit does a set or two, or a minute on the bag, when it has nothing on.

/// The nearest weight machine nobody's on, or a punching bag, that it can walk to.
/datum/bot_brain/proc/find_fitness_kit()
	var/obj/structure/best
	var/best_dist
	for(var/path in list(/obj/structure/weightmachine, /obj/structure/punching_bag))
		for(var/obj/structure/S as anything in bot_instances_of(path))
			if(QDELETED(S) || S.z != owner.z || (S.obj_flags & IN_USE) || taken_by_another(S))
				continue
			if(gym_run && get_area(S) != get_area(owner))
				continue
			var/dist = get_dist(owner, S)
			if(dist > 40 || (best && dist >= best_dist))
				continue
			if(can_walk_lawfully_to(S))
				best = S
				best_dist = dist
	return best

/datum/bot_duty/work_out
	name = "keeping fit"
	tier = BOT_DUTY_LEISURE
	pastime = TRUE
	interval_min = 3000
	interval_max = 6000

/datum/bot_duty/work_out/applies_to(datum/bot_brain/bot)
	return ..() && bot.has_habit(BOT_HABIT_FIT)

/datum/bot_duty/work_out/try_start(datum/bot_brain/bot)
	return bot.find_fitness_kit() ? bot.assign_goal(new /datum/bot_goal/work_out()) : FALSE

/datum/bot_goal/work_out
	lawful = TRUE
	exclusive = TRUE //one to a machine
	doing = "working out"

/datum/bot_goal/work_out/resolve_target(datum/bot_brain/bot)
	target = bot.find_fitness_kit()

/datum/bot_goal/work_out/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/leisure/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/work_out())
	return list(S)

/// A set or two on the machine, or a dozen or so at the bag.
/datum/bot_step/paced/work_out
	max_clicks = 30
	var/done = 0
	var/wanted = 1

/datum/bot_step/paced/work_out/start(datum/bot_brain/bot)
	var/obj/structure/kit = bot.current_goal?.target
	done = 0
	wanted = istype(kit, /obj/structure/punching_bag) ? rand(8, 16) : rand(1, 2)
	return !QDELETED(kit) && bot.owner.Adjacent(kit)

/datum/bot_step/paced/work_out/do_click(datum/bot_brain/bot)
	var/obj/structure/kit = bot.current_goal?.target
	// After a set it's stood on the machine's own tile, which is as near as it gets
	if(done >= wanted || QDELETED(kit) || (get_dist(bot.owner, kit) > 1) || bot.owner.incapacitated())
		return FALSE
	if(kit.obj_flags & IN_USE)
		wait_for = 20
		return TRUE
	bot.owner.a_intent = INTENT_HELP
	if(!done)
		bot_log(bot, "working out on [kit]")
	if(!bot.use_atom(kit)) //a weight machine's click only comes back when the set's done (weightmachine/attack_hand())
		return FALSE
	done++
	wait_for = istype(kit, /obj/structure/punching_bag) ? rand(4, 12) : rand(20, 50)
	return TRUE

/datum/bot_step/paced/work_out/finish(datum/bot_brain/bot)
	if(!done)
		return GOAL_STEP_FAIL
	bot_tally("workouts")
	if(prob(30) && !bot.gym_scripted)
		bot.say_after_typing(pick("That's better.", "Needed that.", "Right, back to it.", "Feel the burn."))
	return GOAL_STEP_SUCCESS
