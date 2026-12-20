// Projects the crew think up for themselves, and the handing over of casualties (2026-12-20): goals/walk_in_clinic.dm, goals/hallway_stall.dm, goals/carry_casualty.dm.
// Run them with tools/bot_gym/run_bot_gym.sh "project:" 3

// ---------------------------------------------------------------------------------------------
// Casualties handed over
// ---------------------------------------------------------------------------------------------

/// Jean Kovac, let go of on the wrong side of Medbay's door (batch n1214d run 9): whoever's pulled is a tile behind.
/datum/bot_scenario/duty/carry_casualty/through_the_door
	name = "project: a casualty is taken right through Medbay's door, not left outside it"
	desc = "Medbay's spot is the first tile past a door, with more floor behind it. The casualty ends up inside too, and the door's free to shut."
	layout = list(
		"################",
		"#B..C......DG..#",
		"################")

/datum/bot_scenario/duty/carry_casualty/through_the_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(casualty) || casualty.stat == DEAD)
		fail_reason = "the casualty died"
		return BOT_GYM_FAIL
	if(!bot_transcript_said("brought [casualty] out to Medbay"))
		return BOT_GYM_PENDING
	if(casualty.x < first_marker("G").x)
		fail_reason = "let go of them [first_marker("G").x - casualty.x] tiles short of Medbay"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// With a sleeper it can walk to, that's where they go.
/datum/bot_scenario/duty/carry_casualty/into_a_sleeper
	name = "project: whoever brings a casualty in puts them in a free sleeper"
	desc = "An engineer fetches somebody in crit. There's a sleeper it can walk to, so they go in it and get the epinephrine, and aren't left on the floor."
	layout = list(
		"################",
		"#B..C......G.s.#",
		"################")
	var/obj/machinery/sleeper/bed

/datum/bot_scenario/duty/carry_casualty/into_a_sleeper/build_tile(turf/T, char)
	if(char == "s")
		bed = place(char, new /obj/machinery/sleeper(T))
		return
	return ..()

/datum/bot_scenario/duty/carry_casualty/into_a_sleeper/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(casualty) || casualty.stat == DEAD)
		fail_reason = "the casualty died"
		return BOT_GYM_FAIL
	return (casualty.loc == bed && casualty.reagents.has_reagent(/datum/reagent/medicine/epinephrine)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The only one's dead: left for the doctors, as before.
/datum/bot_scenario/duty/carry_casualty/into_a_sleeper/no_power
	name = "project: a casualty isn't put in a sleeper with no power"
	desc = "The same, with the sleeper dark. The casualty's set down at Medbay's door."

/datum/bot_scenario/duty/carry_casualty/into_a_sleeper/no_power/post_spawn()
	..()
	bed.stat |= NOPOWER

/datum/bot_scenario/duty/carry_casualty/into_a_sleeper/no_power/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(casualty.loc == bed)
		fail_reason = "put them in a sleeper that doesn't work"
		return BOT_GYM_FAIL
	return (bot_transcript_said("brought [casualty] out to Medbay") && bot.pulling != casualty) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The walk-in clinic
// ---------------------------------------------------------------------------------------------
// s: Medbay's sleeper. y: the techfab. M: metal, glass and cable. C, K: people who called for a medic.

/datum/bot_scenario/duty/walk_in_clinic
	name = "project: two people hurt at the far end, and the doctor puts a sleeper up there"
	desc = "A doctor with a headset hears two people call for a medic from the far end of the hall, where there's no sleeper. It prints the board and the parts, finds metal, glass and cable, and builds one up against the wall down there."
	job = "Medical Doctor"
	time_limit = 150 SECONDS
	kit_backpack = list(/obj/item/screwdriver, /obj/item/wrench)
	layout = list(
		"##################################",
		"#s............................C..#",
		"#B.....M.........................#",
		"#................................#",
		"#y.........................K.....#",
		"##################################")
	var/obj/machinery/sleeper/medbays
	var/obj/machinery/rnd/production/techfab/department/medical/fab
	var/list/hurt = list()
	/// Metal and glass in the techfab at the start.
	var/stock = 20000

/datum/bot_scenario/duty/walk_in_clinic/setup()
	duty_type = text2path("/datum/bot_duty/walk_in_clinic") //by name: a build without the project has no such duty
	SSresearch.science_tech.add_design_by_id("sleeper")

/datum/bot_scenario/duty/walk_in_clinic/build_tile(turf/T, char)
	switch(char)
		if("s")
			medbays = place(char, new /obj/machinery/sleeper(T))
			return
		if("y")
			fab = place(char, new /obj/machinery/rnd/production/techfab/department/medical/steady(T))
			if(stock)
				fab.materials?.mat_container?.insert_amount(stock, MAT_METAL)
				fab.materials?.mat_container?.insert_amount(stock, MAT_GLASS)
			return
		if("M")
			new /obj/item/stack/sheet/metal(T, 10)
			new /obj/item/stack/sheet/glass(T, 5)
			new /obj/item/stack/cable_coil(T, 15)
			return
	return ..()

/datum/bot_scenario/duty/walk_in_clinic/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/radio/headset/headset_med(bot), ITEM_SLOT_EARS)
	for(var/char in list("C", "K"))
		for(var/turf/T in markers[char])
			var/mob/living/carbon/human/H = stand_in(T, "Hurt [char]")
			H.adjustBruteLoss(45)
			hurt += H
			call_medic(H)

/// As if they'd called for one on the radio and it got out.
/datum/bot_scenario/duty/walk_in_clinic/proc/call_medic(mob/living/carbon/human/H)
	var/datum/bot_request_kind/medical/M = locate() in GLOB.bot_request_kinds
	var/datum/bot_request/R = bot_new_request(M, H, FREQ_COMMON, H)
	call(text2path("/proc/bot_doctors_note_call"))(R)
	GLOB.bot_requests -= R

/datum/bot_scenario/duty/walk_in_clinic/proc/new_sleeper()
	for(var/obj/machinery/sleeper/S in arena_area)
		if(S != medbays)
			return S

/datum/bot_scenario/duty/walk_in_clinic/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/sleeper/S = new_sleeper()
	if(!S)
		return BOT_GYM_PENDING
	if(get_dist(S, hurt[1]) > 12)
		fail_reason = "built it [get_dist(S, hurt[1])] tiles from where they were hurt"
		return BOT_GYM_FAIL
	if(!S.is_operational() || !S.state_open)
		fail_reason = "the sleeper doesn't work"
		return BOT_GYM_FAIL
	if(brain.find_reachable_healing_machine(hurt[1]) != S)
		fail_reason = "nobody hurt there would go to it"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The do-nothing cases: passes when time's up with nothing started.
/datum/bot_scenario/duty/walk_in_clinic/nothing
	name = "project: one person hurt far off is a patient, not a reason to build"
	desc = "One call from the far end. The doctor leaves it at that."
	time_limit = 12 SECONDS
	layout = list(
		"##################################",
		"#s............................C..#",
		"#B.....M.........................#",
		"#................................#",
		"#y...............................#",
		"##################################")

/datum/bot_scenario/duty/walk_in_clinic/nothing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts || new_sleeper())
		fail_reason = "set about building one"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/walk_in_clinic/nothing/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/duty/walk_in_clinic/nothing/near_one
	name = "project: people hurt beside a working sleeper don't get another"
	desc = "Three people call for a medic a few steps from Medbay's sleeper."
	layout = list(
		"##################################",
		"#s..C............................#",
		"#B.....M.........................#",
		"#...K............................#",
		"#y...C...........................#",
		"##################################")

/datum/bot_scenario/duty/walk_in_clinic/nothing/deaf
	name = "project: a doctor with no headset never heard the calls"
	desc = "The same two calls as the first one, and the doctor has no radio. It can't know."
	layout = list(
		"##################################",
		"#s............................C..#",
		"#B.....M.........................#",
		"#................................#",
		"#y.........................K.....#",
		"##################################")

/datum/bot_scenario/duty/walk_in_clinic/nothing/deaf/call_medic(mob/living/carbon/human/H)
	qdel(bot.ears)
	..()

/// Nothing to build with: it looks, gives it up, and doesn't go on about it.
/datum/bot_scenario/duty/walk_in_clinic/no_parts
	name = "project: with an empty techfab and no metal it gives the sleeper up"
	desc = "The techfab's empty and there's no metal or glass about. It tries, stops, and doesn't start over every second."
	time_limit = 40 SECONDS
	stock = 0
	layout = list(
		"##################################",
		"#s............................C..#",
		"#B...............................#",
		"#................................#",
		"#y.........................K.....#",
		"##################################")

/datum/bot_scenario/duty/walk_in_clinic/no_parts/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts > 2)
		fail_reason = "started on it [goal_attempts] times in [time_limit / 10] seconds with nothing to build it from"
		return BOT_GYM_FAIL
	if(new_sleeper())
		fail_reason = "built a sleeper out of nothing"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/walk_in_clinic/no_parts/on_timeout()
	if(bot_transcript_said("CLINIC: stopped building"))
		return BOT_GYM_PASS
	fail_reason = goal_attempts ? "never gave it up" : "never started"
	return BOT_GYM_FAIL

/// Called away with the frame up, and a crate put on the spot it had picked before that.
/datum/bot_scenario/duty/walk_in_clinic/interrupted
	name = "project: called away from a half built sleeper, the doctor comes back and finishes it"
	desc = "A locker's dropped on the spot it chose, and it's called off the job once the frame's up. It picks another spot, and goes back to finish."
	time_limit = 200 SECONDS
	var/blocked = FALSE
	var/called_away = 0

/datum/bot_scenario/duty/walk_in_clinic/interrupted/check()
	var/datum/bot_clinic/C = brain?.clinic
	if(!blocked && C && bot.find_bot_board())
		blocked = TRUE
		new /obj/structure/closet(C.site)
		log_line("a locker's dropped on the spot")
	if(!called_away && (locate(/obj/structure/frame/machine) in arena_area))
		called_away = world.time
		brain.drop_goals("somebody's calling for a medic")
		if(C)
			C.next_try = world.time + 10 SECONDS
	. = ..()
	if(. == BOT_GYM_PASS && (!blocked || !called_away))
		fail_reason = "never interrupted"
		return BOT_GYM_FAIL

/mob/living/carbon/human/proc/find_bot_board()
	return bot_brain?.find_carried_tool(/obj/item/circuitboard/machine/sleeper)

/// Medbay's gone dark with somebody waiting for a bed: one goes up where there's power.
/datum/bot_scenario/duty/walk_in_clinic/blackout
	name = "project: Medbay's sleeper is dead and somebody needs one, so the doctor builds another"
	desc = "One patient, close by, whom the doctor had no bed for. Medbay's only sleeper has no power."
	layout = list(
		"##################################",
		"#s.......C.......................#",
		"#B.....M.........................#",
		"#................................#",
		"#y...............................#",
		"##################################")

/datum/bot_scenario/duty/walk_in_clinic/blackout/post_spawn()
	..()
	medbays.stat |= NOPOWER
	brain.trouble_notes = null
	// Out cold, so the round wants a sleeper for them and finds none (escort_to_sleeper)
	var/mob/living/carbon/human/H = hurt[1]
	H.adjustOxyLoss(90)
	H.updatehealth()
	H.update_stat()
	var/datum/bot_goal/escort_to_sleeper/G = new
	G.resolve_target(brain)
	if(G.target)
		log_line("it had a bed for them")

/// Somebody's walked off with it: the doctor finds out by going to look, and says so.
/datum/bot_scenario/duty/walk_in_clinic/stolen
	name = "project: the sleeper's been stolen when the doctor goes back to look"
	desc = "It went up and it's gone. The doctor goes over, finds bare floor, says so, and doesn't count it as standing any more."
	time_limit = 40 SECONDS

/datum/bot_scenario/duty/walk_in_clinic/stolen/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/radio/headset/headset_med(bot), ITEM_SLOT_EARS)
	var/datum/bot_clinic/C = new
	C.site = first_marker("C")
	C.builder = bot.real_name
	C.put_up(new /obj/machinery/sleeper(C.site))
	GLOB.bot_clinics += C
	brain.clinic = C
	qdel(C.bed)

/datum/bot_scenario/duty/walk_in_clinic/stolen/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("is gone"))
		return BOT_GYM_PENDING
	if(get_dist(bot, first_marker("C")) > 7)
		fail_reason = "knew it was gone from [get_dist(bot, first_marker("C"))] tiles off"
		return BOT_GYM_FAIL
	return brain.clinic ? BOT_GYM_FAIL : BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// The Assistant's stall (goals/hallway_stall.dm)
// ---------------------------------------------------------------------------------------------
// 1 to 4: things lying about that could be sold. M: metal. K: where the rack is when it's up already.

/datum/bot_scenario/duty/hallway_stall
	name = "project: an Assistant who keeps hearing people ask for things sets up a stall"
	desc = "Somebody asked the radio for a flash and somebody for a first-aid kit. The Assistant finds them lying about, makes a rack out of metal, stands it against a wall and lays them out with a couple of other things."
	job = "Assistant"
	time_limit = 120 SECONDS
	layout = list(
		"####################",
		"#1....2.......3....#",
		"#B.................#",
		"#..................#",
		"#.....M.......4....#",
		"####################")
	/// What's asked for on the radio.
	var/list/asked = list(/obj/item/assembly/flash/handheld, /obj/item/storage/firstaid)
	var/list/lying_about = list(/obj/item/assembly/flash/handheld, /obj/item/storage/firstaid/regular, /obj/item/crowbar, /obj/item/multitool)
	var/mob/living/carbon/human/asker

/datum/bot_scenario/duty/hallway_stall/setup()
	duty_type = text2path("/datum/bot_duty/hallway_stall")

/datum/bot_scenario/duty/hallway_stall/build_tile(turf/T, char)
	if(char == "M")
		new /obj/item/stack/sheet/metal(T, 5)
		return
	var/n = text2num(char)
	if(n)
		if(n <= length(lying_about))
			var/path = lying_about[n]
			new path(T)
		return
	return ..()

/datum/bot_scenario/duty/hallway_stall/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/radio/headset(bot), ITEM_SLOT_EARS)
	give_job_id()
	asker = new(null)
	for(var/path in asked)
		brain.bot_heard_asked_for(asker, path)

/datum/bot_scenario/duty/hallway_stall/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_stall/S = brain.stall
	if(!S?.open)
		return BOT_GYM_PENDING
	var/list/kinds = list()
	for(var/obj/item/I as anything in S.goods)
		if(get_turf(I) == S.site && isturf(I.loc))
			kinds += I.type
	if(length(kinds) < 2 || !S.rack)
		fail_reason = "open with [length(kinds)] things out"
		return BOT_GYM_FAIL
	if(!(/obj/item/assembly/flash/handheld in kinds))
		fail_reason = "no flash on it, and that's what people asked for ([english_list(kinds)])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/hallway_stall/nobody_asked
	name = "project: no stall when nobody's asked for anything"
	desc = "The same room and the same things lying about, and the radio's quiet."
	time_limit = 12 SECONDS
	asked = list()

/datum/bot_scenario/duty/hallway_stall/nobody_asked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts)
		fail_reason = "went into business anyway"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/hallway_stall/nobody_asked/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/duty/hallway_stall/nothing_to_sell
	name = "project: the goods are gone by the time it gets to them, so the stall's called off, once"
	desc = "Two people asked, it knows of a flash and a first-aid kit, and somebody's cleared the lot away as it sets off."
	time_limit = 40 SECONDS
	var/cleared = FALSE

/datum/bot_scenario/duty/hallway_stall/nothing_to_sell/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!cleared && brain.stall)
		cleared = TRUE
		for(var/path in lying_about)
			for(var/obj/item/I as anything in bot_instances_of(path))
				if(get_area(I) == get_area(bot) && isturf(I.loc))
					qdel(I)
	if(goal_attempts > 2)
		fail_reason = "started [goal_attempts] times in [time_limit / 10] seconds"
		return BOT_GYM_FAIL
	return brain.stall?.open ? BOT_GYM_FAIL : BOT_GYM_PENDING

/datum/bot_scenario/duty/hallway_stall/nothing_to_sell/on_timeout()
	if(bot_transcript_said("STALL: called it off"))
		return BOT_GYM_PASS
	fail_reason = "never called it off"
	return BOT_GYM_FAIL

/// Open already, with a flash and a crowbar out: what happens at the rack.
/datum/bot_scenario/duty/hallway_stall/trading
	name = "project: a bot buys from the stall with a chip off its card"
	desc = "A flash and a crowbar out on the rack, the Assistant beside it, and a colleague who wants the flash. The money ends up in the Assistant's account and the flash in the colleague's hands."
	time_limit = 40 SECONDS
	asked = list()
	lying_about = list()
	layout = list(
		"####################",
		"#......K...........#",
		"#......B.......C...#",
		"#..................#",
		"####################")
	var/datum/bot_stall/S
	var/obj/item/flash
	var/mob/living/carbon/human/customer
	var/money_before
	/// What the customer has in the bank.
	var/customer_money = 500

/datum/bot_scenario/duty/hallway_stall/trading/post_spawn()
	..()
	S = new
	S.keeper = brain
	S.site = first_marker("K")
	S.rack = new(S.site)
	flash = new /obj/item/assembly/flash/handheld(S.site)
	var/obj/item/crowbar/C = new(S.site)
	S.goods = list()
	S.goods[flash] = 40
	S.goods[C] = 15
	for(var/obj/item/I as anything in S.goods)
		GLOB.bot_stall_goods[I] = S
	S.open = TRUE
	S.open_until = world.time + 5 MINUTES
	brain.stall = S
	GLOB.bot_stalls += S
	money_before = my_money()
	customer = stand_in(first_marker("C"), "Cust Omer")
	arrive()

/datum/bot_scenario/duty/hallway_stall/trading/proc/my_money()
	var/obj/item/card/id/card = bot.get_idcard(FALSE)
	return card.registered_account.account_balance

/// The customer's a bot with a bank account, sent for the flash.
/datum/bot_scenario/duty/hallway_stall/trading/proc/arrive()
	var/obj/item/card/id/card = new(customer)
	card.registered_account = new /datum/bank_account("Cust Omer", SSjob.GetJob("Assistant"))
	card.registered_account.account_balance = customer_money
	customer.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	customer.mind_initialize()
	var/datum/bot_brain/B = new(customer)
	B.gym_run = src
	B.gym_scripted = TRUE
	B.greytider = FALSE
	B.assign_goal(new /datum/bot_goal/take_item/exact(flash))

/datum/bot_scenario/duty/hallway_stall/trading/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(S.stolen)
		fail_reason = "called it a theft"
		return BOT_GYM_FAIL
	return (S.sold == 1 && my_money() == money_before + 40 && (flash in customer.GetAllContents())) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/hallway_stall/trading/broke
	name = "project: a bot that can't afford it leaves it on the rack"
	desc = "The same, and the colleague has 5 credits."
	time_limit = 15 SECONDS
	customer_money = 5

/datum/bot_scenario/duty/hallway_stall/trading/broke/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_turf(flash) != S.site)
		fail_reason = "took it without the money"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/hallway_stall/trading/broke/on_timeout()
	if(customer.Adjacent(S.rack))
		return BOT_GYM_PASS
	fail_reason = "never got to the rack"
	return BOT_GYM_FAIL

/// A player: takes the flash, gets told the price, puts a chip on the rack.
/datum/bot_scenario/duty/hallway_stall/trading/player_pays
	name = "project: somebody takes a thing, is told the price and pays"
	desc = "A player picks the flash up and puts 40 credits down on the rack ten seconds later. It's a sale, not a theft."
	var/took_at = 0
	var/paid = FALSE

/datum/bot_scenario/duty/hallway_stall/trading/player_pays/arrive()
	customer.forceMove(get_step(first_marker("K"), EAST))

/datum/bot_scenario/duty/hallway_stall/trading/player_pays/check()
	if(!took_at && brain.current_goal)
		took_at = world.time
		customer.put_in_hands(flash)
	if(took_at && !paid && world.time > took_at + 10 SECONDS)
		paid = TRUE
		new /obj/item/holochip(S.site, 40)
	return ..()

/datum/bot_scenario/duty/hallway_stall/trading/thief
	name = "project: somebody who takes a thing and doesn't pay is a thief"
	desc = "A player picks the flash up and stands there. The Assistant asks for the money, waits, and calls it what it is."
	time_limit = 60 SECONDS
	var/took_at = 0

/datum/bot_scenario/duty/hallway_stall/trading/thief/arrive()
	customer.forceMove(get_step(first_marker("K"), EAST))

/datum/bot_scenario/duty/hallway_stall/trading/thief/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!took_at && brain.current_goal)
		took_at = world.time
		customer.put_in_hands(flash)
	if(!S.stolen)
		return BOT_GYM_PENDING
	if(world.time < took_at + 15 SECONDS)
		fail_reason = "gave them [(world.time - took_at) / 10] seconds to pay"
		return BOT_GYM_FAIL
	return (my_money() == money_before && !S.sold) ? BOT_GYM_PASS : BOT_GYM_FAIL

/datum/bot_scenario/duty/hallway_stall/trading/wrecked
	name = "project: the rack's smashed, and the Assistant picks up what's left"
	desc = "Somebody takes the rack apart under the goods. It packs up, the things go back in its bag, and the stall's off."
	time_limit = 40 SECONDS
	var/wrecked = FALSE

/datum/bot_scenario/duty/hallway_stall/trading/wrecked/arrive()
	return

/datum/bot_scenario/duty/hallway_stall/trading/wrecked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!wrecked && brain.current_goal)
		wrecked = TRUE
		S.rack.deconstruct(FALSE)
	if(!wrecked || brain.stall)
		return BOT_GYM_PENDING
	return (flash in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Somebody's emptied a crate of three hundred bars of soap and a fistful of chips on the rack. Minding it mustn't cost more for that.
/datum/bot_scenario/duty/hallway_stall/trading/buried
	name = "project: three hundred things dumped on the rack don't slow the stall down"
	desc = "300 soaps, 300 flashes and 50 chips on the one tile. The Assistant takes the money a chip at a time and a look over the rack stays cheap."
	time_limit = 60 SECONDS
	var/buried = FALSE

/datum/bot_scenario/duty/hallway_stall/trading/buried/arrive()
	return

/datum/bot_scenario/duty/hallway_stall/trading/buried/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_goal/hallway_stall/G = brain.current_goal
	if(!istype(G))
		return BOT_GYM_PENDING
	if(!buried)
		buried = TRUE
		for(var/i in 1 to 300)
			new /obj/item/soap(S.site)
			new /obj/item/assembly/flash/handheld(S.site)
			if(i <= 50)
				new /obj/item/holochip(S.site, 1)
		var/t = TICK_USAGE
		for(var/i in 1 to 20)
			locate(/obj/item/holochip) in S.site
			S.price_list()
		log_line("twenty looks: [TICK_USAGE - t]% of a tick")
		if(TICK_USAGE - t > 50)
			fail_reason = "twenty looks took [TICK_USAGE - t]% of a tick"
			return BOT_GYM_FAIL
	return S.takings >= 5 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/hallway_stall/full_bag
	name = "project: the stall goes up out of a bag that's full already"
	desc = "Its bag's crammed with junk. Room's made for what it's selling and the stall opens with the flash on it."

/datum/bot_scenario/duty/hallway_stall/full_bag/post_spawn()
	..()
	bot_gym_cram_bag(bot)

/// A backpack with no room left in it: folders, pens and the like, nothing a job wants.
/proc/bot_gym_cram_bag(mob/living/carbon/human/H)
	var/obj/item/storage/backpack/pack = H.get_item_by_slot(ITEM_SLOT_BACK)
	if(!pack)
		pack = new(H)
		H.equip_to_slot_or_del(pack, ITEM_SLOT_BACK)
	for(var/i in 1 to 21)
		var/obj/item/I = i <= 8 ? new /obj/item/folder(H.drop_location()) : new /obj/item/pen(H.drop_location())
		if(!SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, I, H, TRUE, TRUE))
			qdel(I)

/datum/bot_scenario/duty/hallway_stall/interrupted
	name = "project: called away while getting the stall together, it comes back to it"
	desc = "Dropped halfway through its fetching, the way a fight or a fire drops a job. It opens all the same."
	time_limit = 150 SECONDS
	var/dropped = FALSE

/datum/bot_scenario/duty/hallway_stall/interrupted/check()
	if(!dropped && brain.stall && length(brain.stall.goods))
		dropped = TRUE
		brain.drop_goals("the gym called it away")
		return BOT_GYM_PENDING
	return ..()

/datum/bot_scenario/duty/walk_in_clinic/full_bag
	name = "project: the sleeper goes up with the doctor's bag full already"
	desc = "The same, with a bag crammed with junk. The small parts go in the bag and the sheets in its hands, and it doesn't swap one for the other all day."

/datum/bot_scenario/duty/walk_in_clinic/full_bag/post_spawn()
	..()
	bot_gym_cram_bag(bot)

// ---------------------------------------------------------------------------------------------
// Held out: written before the last changes and run once at the end
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/walk_in_clinic/held_out
	name = "held out: round a corner, through two doors, with a techfab nearly out of metal"
	desc = "An L-shaped hall. The techfab has metal for the board and the parts and none to spare, and the sheets are in a storeroom on the other side."
	time_limit = 240 SECONDS
	stock = 5000
	layout = list(
		"##################################",
		"#s...#...........................#",
		"#B...D...........................#",
		"#y...#...................#######D#",
		"######...................#.......#",
		"#....D...................#.......#",
		"#.M..#...................#....C..#",
		"######...................#.K.....#",
		"#........................#.......#",
		"##################################")

/datum/bot_scenario/duty/hallway_stall/held_out
	name = "project: the one who asked for a multitool ends up buying it off the stall"
	desc = "A different thing's wanted, the stock's in a side room and a locker, and the one who asked is a bot with money who hears the pitch. Nobody tells it to buy."
	time_limit = 200 SECONDS
	asked = list()
	lying_about = list(/obj/item/multitool, /obj/item/flashlight, /obj/item/clothing/mask/gas)
	layout = list(
		"####################",
		"#1..#..............#",
		"#...D..........C...#",
		"#..2#..............#",
		"#####..............#",
		"#.3.D....B.........#",
		"#.M.#..............#",
		"####################")
	var/mob/living/carbon/human/wants_one

/datum/bot_scenario/duty/hallway_stall/held_out/post_spawn()
	..()
	wants_one = stand_in(first_marker("C"), "Cust Omer")
	var/obj/item/card/id/card = new(wants_one)
	card.registered_account = new /datum/bank_account("Cust Omer", SSjob.GetJob("Assistant"))
	card.registered_account.account_balance = 300
	wants_one.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	wants_one.equip_to_slot_or_del(new /obj/item/radio/headset(wants_one), ITEM_SLOT_EARS)
	wants_one.mind_initialize()
	var/datum/bot_brain/B = new(wants_one)
	B.gym_run = src
	B.gym_scripted = TRUE
	B.greytider = FALSE
	brain.bot_heard_asked_for(wants_one, /obj/item/multitool)

/datum/bot_scenario/duty/hallway_stall/held_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (locate(/obj/item/multitool) in wants_one.GetAllContents()) && brain.stall?.sold ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/hallway_stall/trading/hands_full
	name = "project: a customer with both hands full pays all the same"
	desc = "A bucket in one hand and a mop in the other. The chip gets to the Assistant, and nobody's called a thief (Bot Shift cp2 run4, Noel Abernathy)."

/datum/bot_scenario/duty/hallway_stall/trading/hands_full/arrive()
	customer.put_in_hands(new /obj/item/reagent_containers/glass/bucket(customer))
	customer.put_in_hands(new /obj/item/mop(customer))
	..()

/datum/bot_scenario/duty/carry_casualty/came_round
	name = "project: somebody who's up again by the time help gets there isn't dragged off"
	desc = "The casualty gets better while the engineer's on the way. They're left where they are (Bot Shift cp2 run3, Sam Delacroix)."
	layout = list(
		"##################################",
		"#B......................C.......G#",
		"##################################")
	var/better = FALSE

/datum/bot_scenario/duty/carry_casualty/came_round/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.pulling == casualty)
		fail_reason = "dragged them off anyway"
		return BOT_GYM_FAIL
	if(!better && brain.current_goal)
		better = TRUE
		casualty.fully_heal()
	return bot_transcript_said("is back on their feet") ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/hallway_stall/dead_rival
	name = "project: a stallholder who died doesn't stop the next one opening"
	desc = "Somebody else's stall was going up when they died. This Assistant opens its own."

/datum/bot_scenario/duty/hallway_stall/dead_rival/post_spawn()
	..()
	var/mob/living/carbon/human/rival = stand_in(get_step(bot, SOUTH), "Late Rival")
	var/datum/bot_brain/B = new(rival)
	B.gym_run = src
	B.stall = new
	B.stall.keeper = B
	B.stall.site = get_turf(rival)
	GLOB.bot_stalls += B.stall
	rival.death()

/datum/bot_scenario/duty/hallway_stall/searched
	name = "project: its stock's taken off it on the way to the stall, and it doesn't open with an empty rack"
	desc = "Once it has two things to sell they're gone from its bag, the way Security empties pockets. It gets more or it doesn't open (Bot Shift cp4 run1, Sam Delacroix)."
	time_limit = 150 SECONDS
	var/searched = FALSE
	var/turf/start_spot

/datum/bot_scenario/duty/hallway_stall/searched/post_spawn()
	..()
	start_spot = get_turf(bot)

/datum/bot_scenario/duty/hallway_stall/searched/check()
	if(!searched && brain.stall && length(brain.stall.goods) >= 2)
		searched = TRUE
		for(var/obj/item/I as anything in brain.stall.goods)
			I.forceMove(start_spot)
		brain.drop_goals("searched")
		return BOT_GYM_PENDING
	if(!searched)
		return bot_lost() ? BOT_GYM_FAIL : BOT_GYM_PENDING
	if(!brain.stall)
		return BOT_GYM_PASS //called off: it didn't see where they went
	if(!brain.stall.open)
		return BOT_GYM_PENDING
	for(var/obj/item/I as anything in brain.stall.goods)
		if(get_turf(I) != brain.stall.site)
			fail_reason = "says it's selling [I], and that isn't on the rack"
			return BOT_GYM_FAIL
	return length(brain.stall.goods) ? BOT_GYM_PASS : BOT_GYM_FAIL

/datum/bot_scenario/duty/hallway_stall/behind_glass
	name = "project: no stall gets started for things nobody can get at"
	desc = "It's heard people ask, and can see the things, but they're walled off."
	time_limit = 40 SECONDS
	layout = list(
		"####################",
		"#1....2...W...3....#",
		"#.........W........#",
		"#WWWWWWWWWWWWWWWWWW#",
		"#B....M............#",
		"####################")

/datum/bot_scenario/duty/hallway_stall/behind_glass/build_tile(turf/T, char)
	if(char == "W")
		new /obj/structure/window/reinforced/fulltile(T)
		return
	return ..()

/datum/bot_scenario/duty/hallway_stall/behind_glass/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.stall)
		fail_reason = "it started one"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/hallway_stall/behind_glass/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/duty/hallway_stall/held_out/two_after_it
	name = "held out: two people are after the one welding tool, and it goes to the one with the money"
	desc = "One of them has ten credits. The stock's round two corners, and the extinguisher's behind a window with no way in."
	lying_about = list(/obj/item/weldingtool, /obj/item/wirecutters, /obj/item/clothing/mask/gas, /obj/item/extinguisher)
	layout = list(
		"############################",
		"#1.....#.......#....W.....4#",
		"#......#...C...#....W......#",
		"#...#..D.......D....########",
		"#.M.#..#.......#..........2#",
		"######.#.......#...........#",
		"#......#...B...#####.......#",
		"#.3....#.......#..........P#",
		"############################")
	var/mob/living/carbon/human/skint

/datum/bot_scenario/duty/hallway_stall/held_out/two_after_it/post_spawn()
	..()
	brain.heard_asked_for = null
	skint = stand_in(first_marker("P"), "Skint Eastwood")
	var/obj/item/card/id/card = new(skint)
	card.registered_account = new /datum/bank_account("Skint Eastwood", SSjob.GetJob("Assistant"))
	card.registered_account.account_balance = 10
	skint.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	skint.equip_to_slot_or_del(new /obj/item/radio/headset(skint), ITEM_SLOT_EARS)
	skint.mind_initialize()
	var/datum/bot_brain/B = new(skint)
	B.gym_run = src
	B.gym_scripted = TRUE
	B.greytider = FALSE
	brain.bot_heard_asked_for(skint, /obj/item/weldingtool)
	brain.bot_heard_asked_for(wants_one, /obj/item/weldingtool)

/datum/bot_scenario/duty/hallway_stall/held_out/two_after_it/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(locate(/obj/item/weldingtool) in skint.GetAllContents())
		fail_reason = "the one with ten credits has it"
		return BOT_GYM_FAIL
	return (locate(/obj/item/weldingtool) in wants_one.GetAllContents()) && brain.stall?.takings >= 25 ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The other end of the clinic: somebody uses it without being told to.
/datum/bot_scenario/walk_in
	name = "project: hurt with no bandages, somebody goes to the sleeper the doctor put up and not after a kit further off"
	desc = "A Botanist with 40 brute and nothing on them. The sleeper's a few steps away, there's a first-aid kit at the far end."
	job = "Botanist"
	time_limit = 60 SECONDS
	layout = list(
		"##############################",
		"#B.......1..................2#",
		"#............................#",
		"##############################")
	var/datum/bot_clinic/clinic

/datum/bot_scenario/walk_in/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/radio/headset(bot), ITEM_SLOT_EARS)
	give_job_id()
	new /obj/item/storage/firstaid/regular(first_marker("2"))
	clinic = new
	clinic.site = first_marker("1")
	clinic.builder = "Doc"
	clinic.put_up(new /obj/machinery/sleeper(clinic.site))
	GLOB.bot_clinics += clinic
	bot.adjustBruteLoss(40)
	bot.updatehealth()

/datum/bot_scenario/walk_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(locate(/obj/item/storage/firstaid) in bot.GetAllContents())
		fail_reason = "went for the kit"
		return BOT_GYM_FAIL
	if(!brain.current_goal)
		brain.try_self_heal_round() //what it asks itself between jobs
	return bot.loc == clinic.bed && clinic.used ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/walk_in_clinic/full_bag/medicine
	name = "project: the sleeper goes up with the doctor's bag full of medicine"
	desc = "Nothing in the bag but first-aid kits, pill bottles and bandages. Some of it comes out for the parts (Bot Shift cp8 run3, Emery Haldane)."

/datum/bot_scenario/duty/walk_in_clinic/full_bag/medicine/post_spawn()
	..()
	var/obj/item/storage/backpack/pack = bot.get_item_by_slot(ITEM_SLOT_BACK)
	for(var/obj/item/I in pack)
		if(istype(I, /obj/item/folder) || istype(I, /obj/item/pen))
			qdel(I)
	for(var/i in 1 to 16)
		var/path = i <= 4 ? /obj/item/storage/firstaid/regular : (i <= 8 ? /obj/item/storage/pill_bottle : /obj/item/stack/medical/bruise_pack)
		var/obj/item/I = new path(bot.drop_location())
		if(!SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, I, bot, TRUE, TRUE))
			qdel(I)

// ---------------------------------------------------------------------------------------------
// A fresh clone that keeps passing out (goals/treat_patient.dm bot_only_clone_damage())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/deep_crit_to_cryo/fresh_clone
	name = "project: a clone that's passed out goes to the cryo cell, not the sleeper next to them"
	desc = "Sixty cloning damage and nothing else, with a sleeper right beside them. A sleeper has nothing for that (Bot Shift cp8 run8, Sasha Brennan)."

/datum/bot_scenario/deep_crit_to_cryo/fresh_clone/post_spawn()
	patient = stand_in(first_marker("C"), "Pat Patient")
	patient.adjustCloneLoss(60)
	patient.SetSleeping(5 MINUTES)
	patient.updatehealth()
	patient.update_stat()

// In the cell is enough. With no pipe on it here it switches itself off and never cools anybody.
/datum/bot_scenario/deep_crit_to_cryo/fresh_clone/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.loc == sleeper)
		fail_reason = "put them in the sleeper"
		return BOT_GYM_FAIL
	return patient.loc == cell ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/deep_crit_to_cryo/fresh_clone/no_cell
	name = "project: a clone that's passed out is left out of the sleeper when there's no cryo cell going"
	desc = "The same, with no cryoxadone in the cell. Nobody hauls them in and out of a sleeper that can't help."
	time_limit = 20 SECONDS

/datum/bot_scenario/deep_crit_to_cryo/fresh_clone/no_cell/setup()
	..()
	cell.beaker.reagents.clear_reagents()

/datum/bot_scenario/deep_crit_to_cryo/fresh_clone/no_cell/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.loc == sleeper || patient.loc == cell)
		fail_reason = "put them in [patient.loc]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/deep_crit_to_cryo/fresh_clone/no_cell/on_timeout()
	return BOT_GYM_PASS

/// Bot Shift cp9 run4, Wren Gallagher: sold four things, then walked off with one still on the rack.
/datum/bot_scenario/duty/hallway_stall/trading/busy
	name = "project: a stallholder with money left on the far side of the rack picks all of it up"
	desc = "Ten lots of ten credits, one after another, each on the side of the rack it can't reach from where it's standing. It fetches every one and the stall's still open."
	time_limit = 90 SECONDS
	layout = list(
		"####################",
		"#..................#",
		"#.....BK.......C...#",
		"#..................#",
		"####################")
	var/lots = 0
	var/obj/item/holochip/chip

/datum/bot_scenario/duty/hallway_stall/trading/busy/arrive()
	return

/datum/bot_scenario/duty/hallway_stall/trading/busy/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("STALL: called it off"))
		fail_reason = "walked off after [lots] lots"
		return BOT_GYM_FAIL
	if(!brain.current_goal || !QDELETED(chip))
		return BOT_GYM_PENDING
	if(lots >= 10)
		return (my_money() == money_before + 100 && S.open) ? BOT_GYM_PASS : BOT_GYM_PENDING
	for(var/turf/open/T in orange(1, S.site))
		if(get_dist(T, bot) > 1)
			lots++
			chip = new(T, 10)
			break
	return BOT_GYM_PENDING

/// Bot Shift cp10 run2, Kit Brannigan: 67 health in the sleeper, kept pressing for Anti-Toxin, and overdosed into crit.
/datum/bot_scenario/sleeper_overdose
	name = "project: poisoned and in an upgraded sleeper, it doesn't overdose itself"
	desc = "Sixty toxin damage, and a sleeper with Anti-Toxin that gives up to 40 units of a thing. Thirty's an overdose. It gets its dose and stops short of that."
	job = "Assistant"
	time_limit = 40 SECONDS
	layout = list(
		"########",
		"#B..s..#",
		"########")
	var/obj/machinery/sleeper/sleeper
	var/most = 0

/datum/bot_scenario/sleeper_overdose/setup()
	sleeper = place("s", new /obj/machinery/sleeper(first_marker("s")))
	sleeper.efficiency = 2
	sleeper.available_chems |= /datum/reagent/medicine/antitoxin
	sleeper.reset_chem_buttons()

/datum/bot_scenario/sleeper_overdose/post_spawn()
	brain.nerve = 0.5
	bot.adjustToxLoss(60)
	bot.updatehealth()

/datum/bot_scenario/sleeper_overdose/make_goal()
	return new /datum/bot_goal/seek_medbay_healing()

/datum/bot_scenario/sleeper_overdose/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	most = max(most, bot.reagents.get_reagent_amount(/datum/reagent/medicine/antitoxin))
	if(most >= 30)
		fail_reason = "had [round(most)] units in it"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/sleeper_overdose/on_timeout()
	if(most >= 10)
		return BOT_GYM_PASS
	fail_reason = "never had a dose"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/walk_in_clinic/full_bag/medicine/tools_in_hand
	name = "project: the sleeper goes up with the doctor's bag full and the tools in its hands"
	desc = "The wrench and screwdriver start in its hands. They go in the bag, and aren't left by the techfab when it picks the glass up (Bot Shift cp11 run2, Jesse Okafor)."

/datum/bot_scenario/duty/walk_in_clinic/full_bag/medicine/tools_in_hand/post_spawn()
	..()
	for(var/path in list(/obj/item/wrench, /obj/item/screwdriver))
		for(var/obj/item/I in bot.GetAllContents())
			if(istype(I, path))
				qdel(I)
		bot.put_in_hands(new path(bot.drop_location()))

/datum/bot_scenario/duty/hallway_stall/trading/straight_from_a_fight
	name = "project: a customer straight out of a fight, still on harm intent, puts the money on the rack"
	desc = "On harm intent a click on the rack with the chip hits the rack. The customer was charged and got nothing (Bot Shift cp12 run1, Rowan Kessler)."

/datum/bot_scenario/duty/hallway_stall/trading/straight_from_a_fight/arrive()
	..()
	customer.a_intent = INTENT_HARM
