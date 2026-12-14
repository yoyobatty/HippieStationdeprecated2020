// Internals refills (goals/refill_internals.dm). O marks where the oxygen canister goes.

/datum/bot_scenario/refill_internals
	name = "refill_internals"
	desc = "A Station Engineer's emergency tank is down to 30%. There's a full oxygen canister nearby: fill the tank back up, take it out and put it back on."
	layout = list(
		"#######",
		"#B...O#",
		"#######")
	job = "Station Engineer"
	time_limit = 60 SECONDS
	/// kPa the canister starts at; the full one is far above what the tank holds
	var/canister_pressure = 4000
	/// kPa the tank has to be back up to
	var/fill_target = 950
	var/obj/item/tank/internals/tank
	var/obj/machinery/portable_atmospherics/canister/oxygen/canister
	/// Set once the tank's been seen in the canister, so the starting state (tank on, canister idle) doesn't count as done
	var/was_in_canister = FALSE
	/// kPa the tank starts the scenario at
	var/start_pressure = 0

/datum/bot_scenario/refill_internals/setup()
	canister = new(first_marker("O"))
	canister.air_contents.moles[/datum/gas/oxygen] = canister_pressure * canister.air_contents.volume / (R_IDEAL_GAS_EQUATION * canister.air_contents.temperature)
	placed["O"] = list(canister)

/datum/bot_scenario/refill_internals/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	tank = new /obj/item/tank/internals/emergency_oxygen(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	var/full = tank.air_contents.return_pressure()
	brain.internals_tank_max_pressure_seen = full // it's seen this tank full before
	brain.last_seen_internals_tank = tank
	tank.air_contents.moles[/datum/gas/oxygen] *= 0.3
	start_pressure = tank.air_contents.return_pressure()
	bot.internal = tank
	log_line("tank at [round(tank.air_contents.return_pressure())] of [round(full)] kPa")

/datum/bot_scenario/refill_internals/make_goal()
	return new /datum/bot_goal/refill_internals()

/datum/bot_scenario/refill_internals/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	// Seen in the canister, or fuller than it started: this only looks once a second, and a quick refill can be in
	// and out between two looks
	if(tank.loc == canister || tank.air_contents.return_pressure() > start_pressure + 50)
		was_in_canister = TRUE
	// Back on the bot, and not back in use: the arena has air in it, so the valve the bot started with open has to be
	// shut (manage_internals(), goals/refill_internals.dm). Suited bots used to open it when they geared up and leave
	// it open - the tank ran dry in under ten minutes and they suffocated indoors. The air is looked at once a second,
	// so an open valve here just waits for the next look rather than failing at once.
	if(was_in_canister && tank.loc == bot && !canister.holding && !canister.valve_open)
		var/pressure = tank.air_contents.return_pressure()
		if(pressure < fill_target)
			fail_reason = "put the tank back on at only [round(pressure)] kPa"
			return BOT_GYM_FAIL
		return bot.internal ? BOT_GYM_PENDING : BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/refill_internals/on_timeout()
	if(was_in_canister && tank.loc == bot && bot.internal)
		fail_reason = "timed out: tank refilled and back on, but still breathing from it in a room full of air"
	else
		fail_reason = "timed out: tank [tank.loc == canister ? "still in the canister" : "at [tank.loc]"], valve [canister.valve_open ? "open" : "shut"], [round(tank.air_contents.return_pressure())] kPa"
	return BOT_GYM_FAIL

// The canister can get the tank past the halfway mark but not back to full: the bot used to wait at it forever for a
// pressure it could never reach, tank inside, valve open
/datum/bot_scenario/refill_internals/weak_canister
	name = "refill_internals_weak_canister"
	desc = "Same, but the only canister is at 900 kPa - under the tank's full 1013. Fill it as far as the canister goes, then take it back."
	canister_pressure = 900
	fill_target = 700

/// Bot Shift n1213a run4, Max Adeyemi: the oxygen canister in the Toxins Mixing Lab was on the scientists' freezer loop at 75 K. An engineer
/// filled his tank from it, and the frozen breath burnt his lungs till he suffocated with 600 kPa left in the tank.
/datum/bot_scenario/refill_internals/frozen_canister
	name = "survival: it doesn't fill its tank from an oxygen canister frozen to 75 K"
	desc = "The only oxygen canister is full but its gas is at 75 K, off a freezer loop. The engineer's tank is at 30%. It leaves the canister alone: its tank never goes in, and never holds gas colder than the lungs take."
	time_limit = 20 SECONDS

/datum/bot_scenario/refill_internals/frozen_canister/setup()
	. = ..()
	canister.air_contents.temperature = 75
	canister.air_contents.moles[/datum/gas/oxygen] = canister_pressure * canister.air_contents.volume / (R_IDEAL_GAS_EQUATION * 75)

/datum/bot_scenario/refill_internals/frozen_canister/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	if(tank.loc == canister || tank.air_contents.return_temperature() < 260)
		fail_reason = "filled its tank from the frozen canister ([round(tank.air_contents.return_temperature())] K in the tank)"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/refill_internals/frozen_canister/on_timeout()
	return BOT_GYM_PASS

/area/bot_gym/airless_pad
	name = "Bot Gym Airless Pad"

/// Bot Shift n1213a run4, Max Adeyemi: an engineer in a hardsuit strolled out on to a solar array, drifted off into space and died out there.
/// Letters: v the airless pad, a room of its own.
/datum/bot_scenario/no_stroll_on_airless_floor
	name = "stroll: a suited engineer doesn't pick an airless floor to stroll to"
	desc = "An engineer in a full hardsuit with its tank on stands beside a pad of airless floor, a room of its own. None of the pad is somewhere it would stroll to; the room it's in still is."
	job = "Station Engineer"
	layout = list(
		"########",
		"#B..#vv#",
		"########")
	time_limit = 5 SECONDS
	var/area/bot_gym/airless_pad/pad

/datum/bot_scenario/no_stroll_on_airless_floor/setup()
	pad = new
	for(var/turf/T as anything in markers["v"])
		var/area/old_area = T.loc
		old_area.contents -= T
		pad.contents += T
		T.change_area(old_area, pad)
		var/turf/open/F = T
		if(istype(F))
			F.air.parse_gas_string("TEMP=2.7")
			F.update_visuals()

/datum/bot_scenario/no_stroll_on_airless_floor/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/hardsuit/engine(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	var/obj/item/tank/internals/oxygen/O = new(bot)
	bot.equip_to_slot_or_del(O, ITEM_SLOT_SUITSTORE)
	bot.internal = O

/datum/bot_scenario/no_stroll_on_airless_floor/make_goal()
	return null

/datum/bot_scenario/no_stroll_on_airless_floor/check()
	for(var/turf/T as anything in markers["v"])
		if(brain.is_wanderable_turf(T))
			fail_reason = "the airless floor at [bot_coord(T)] is somewhere it would stroll to"
			return BOT_GYM_FAIL
	var/turf/near = locate(bot.x + 1, bot.y, bot.z)
	if(!brain.is_wanderable_turf(near))
		fail_reason = "its own room's floor isn't somewhere it would stroll to either"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift n1213a run6, Noel Abernathy: a botanist in a plasma haze had its tank in hand and the valve shut in a clean patch, set the tank
/// down to free a hand for a plant bag, and was out of air in the next room. The hand is freed the way a wanted pick-up does it.
/datum/bot_scenario/held_tank_stays
	name = "survival: freeing a hand, a bot in a mask keeps the tank it holds even with the valve shut"
	desc = "A botanist with a breath mask on holds its emergency tank, valve shut, and a bucket, its bag and pockets full. Its belt's taken too. It frees a hand for a pick-up. The tank stays in hand."
	job = "Botanist"
	layout = list(
		"#####",
		"#B..#",
		"#####")
	kit_hands = list(/obj/item/tank/internals/emergency_oxygen, /obj/item/reagent_containers/glass/bucket)
	time_limit = 5 SECONDS
	var/obj/item/tank/internals/emergency_oxygen/tank
	var/freed = FALSE

/datum/bot_scenario/held_tank_stays/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/storage/belt/utility/full(bot), ITEM_SLOT_BELT)
	tank = locate() in bot.held_items
	bot.internal = null
	if(bot.get_active_held_item() == tank)
		bot.swap_hand() //the bucket in the active hand
	var/obj/item/storage/backpack/pack = bot.back
	if(istype(pack))
		for(var/i in 1 to 30)
			var/obj/item/stack/cable_coil/filler = new(bot)
			if(!SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, filler, bot, TRUE))
				qdel(filler)
				break
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)

/datum/bot_scenario/held_tank_stays/make_goal()
	return null

/datum/bot_scenario/held_tank_stays/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!tank)
		fail_reason = "no tank in hand to start with"
		return BOT_GYM_FAIL
	if(!freed)
		freed = TRUE
		brain.make_room_for_item(TRUE)
	if(isturf(tank.loc))
		fail_reason = "set its tank down on the floor"
		return BOT_GYM_FAIL
	return length(bot.get_empty_held_indexes()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/held_tank_stays/on_timeout()
	fail_reason = "no hand freed, holding [english_list(bot.held_items)]"
	return BOT_GYM_FAIL

/// Bot Shift n1213b run7, Robin Castellanos: an engineer's trip to a space ruin was dropped for a fight, and it waited out there with no goal,
/// a jetpack on its back, until its tank was empty. Off the station's level with nowhere to get air, it flies home.
/datum/bot_scenario/fly_home_for_air
	name = "survival: suited with a jetpack, off the station's level and no air to be had, it sets off home across space"
	desc = "Suited, a jetpack running, in a sealed room that isn't on the station's level. Asked what it does with the air running out and none here, it starts a trip back to the station."
	job = "Station Engineer"
	layout = list(
		"#####",
		"#B..#",
		"#####")
	time_limit = 8 SECONDS
	var/asked = FALSE

/datum/bot_scenario/fly_home_for_air/post_spawn()
	qdel(bot.back)
	qdel(bot.head)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space(bot), ITEM_SLOT_HEAD)
	qdel(bot.wear_mask)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/oxygen(bot), ITEM_SLOT_SUITSTORE)
	var/obj/item/tank/jetpack/J = new /obj/item/tank/jetpack/carbondioxide(bot)
	bot.equip_to_slot_or_del(J, ITEM_SLOT_BACK)
	J.turn_on(bot)
	if(!brain.can_path_through_space())
		fail_reason = "the test isn't testing: not fit to cross space as dressed"

/datum/bot_scenario/fly_home_for_air/make_goal()
	return null

/datum/bot_scenario/fly_home_for_air/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(!asked)
		asked = TRUE
		if(!hascall(brain, "fly_home_for_air"))
			fail_reason = "no way home for air on this build"
			return BOT_GYM_FAIL
		// The arena's level has no way across space to the station's, so the trip itself ends at once ("no way from level"). What's
		// tested is that it sets off.
		if(call(brain, "fly_home_for_air")())
			return BOT_GYM_PASS
		fail_reason = "never set off home"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/fly_home_for_air/on_timeout()
	fail_reason = "never set off home, on [brain.current_goal || "nothing"]"
	return BOT_GYM_FAIL

/// Bot Shift n1213b run3, Lee Montague: a miner on Lavaland held its webbing in one hand and the oxygen tank it breathed from in the other,
/// set the tank down to draw the pickaxe out of the webbing, and ran out of air on its emergency tank.
/datum/bot_scenario/tank_kept_drawing_from_webbing
	name = "survival: drawing a pickaxe out of the webbing it holds, a miner keeps the tank it's breathing from"
	desc = "A miner holds its webbing, a pickaxe inside, and the oxygen tank it's breathing from, its bag, pockets and belt full. It takes the pickaxe out. The tank stays in hand and on."
	job = "Shaft Miner"
	layout = list(
		"#####",
		"#B..#",
		"#####")
	kit_hands = list(/obj/item/tank/internals/oxygen, /obj/item/storage/belt/mining)
	time_limit = 5 SECONDS
	var/obj/item/tank/internals/oxygen/tank
	var/obj/item/pickaxe/pick
	var/drew = FALSE

/datum/bot_scenario/tank_kept_drawing_from_webbing/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/storage/belt/utility/full(bot), ITEM_SLOT_BELT)
	tank = locate() in bot.held_items
	bot.internal = tank
	var/obj/item/storage/belt/mining/webbing = locate() in bot.held_items
	pick = new /obj/item/pickaxe/mini(bot)
	SEND_SIGNAL(webbing, COMSIG_TRY_STORAGE_INSERT, pick, bot, TRUE)
	if(bot.get_active_held_item() == webbing)
		bot.swap_hand() //the tank in the active hand, as Lee had it
	var/obj/item/storage/backpack/pack = bot.back
	if(istype(pack))
		for(var/i in 1 to 30)
			var/obj/item/stack/cable_coil/filler = new(bot)
			if(!SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, filler, bot, TRUE))
				qdel(filler)
				break
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)

/datum/bot_scenario/tank_kept_drawing_from_webbing/make_goal()
	return null

/datum/bot_scenario/tank_kept_drawing_from_webbing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!tank || !pick)
		fail_reason = "no tank or pickaxe to start with"
		return BOT_GYM_FAIL
	if(!drew)
		drew = TRUE
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, ready_in_hand), pick)
		return BOT_GYM_PENDING
	if(isturf(tank.loc) || bot.internal != tank)
		fail_reason = "the tank went to [bot_item_where(bot, tank)], breathing from [bot.internal || "nothing"]"
		return BOT_GYM_FAIL
	return (pick in bot.held_items) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/tank_kept_drawing_from_webbing/on_timeout()
	fail_reason = "never drew the pickaxe, holding [english_list(bot.held_items)]"
	return BOT_GYM_FAIL

// A refill that got cut short left the tank in the canister: go back for it
/datum/bot_scenario/refill_internals/stranded
	name = "retrieve_stranded_tank"
	desc = "A refill was cut short and the engineer's tank is still in the canister. Walk back, take it out and put it back on."
	fill_target = 0

/datum/bot_scenario/refill_internals/stranded/post_spawn()
	. = ..()
	bot.internal = null
	bot.temporarilyRemoveItemFromInventory(tank, TRUE)
	tank.forceMove(canister)
	canister.holding = tank
	canister.valve_open = TRUE
	was_in_canister = TRUE //it starts there
	brain.stranded_refill_tank = WEAKREF(tank)

/datum/bot_scenario/refill_internals/stranded/make_goal()
	return brain.make_stranded_tank_goal()

/datum/bot_scenario/dry_tank_comes_off
	name = "dry tank comes off in breathable air"
	desc = "An engineer's tank has run dry with its valve open, and there's space the other side of the wall, which is usually a reason to keep a tank on. The room's air is fine, so the valve gets shut. Left open, the bot suffocates in good air."
	layout = list(
		"#####",
		"##B.#",
		"#S###",
		"#####")
	job = "Station Engineer"
	time_limit = 10 SECONDS
	var/obj/item/tank/internals/tank

/datum/bot_scenario/dry_tank_comes_off/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	tank = new /obj/item/tank/internals/emergency_oxygen(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	tank.air_contents.moles[/datum/gas/oxygen] = 0
	bot.internal = tank

/datum/bot_scenario/dry_tank_comes_off/issue_goal()
	return

/datum/bot_scenario/dry_tank_comes_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return bot.internal ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/cold_tank
	name = "cold tank: only gas loss triggers a refill"
	desc = "The same tank cools below half its starting pressure, then loses three quarters of its oxygen."
	job = "Station Engineer"
	layout = list("#####", "#B..#", "#####")

/datum/bot_scenario/cold_tank/issue_goal()
	return

/datum/bot_scenario/cold_tank/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/tank/internals/tank = new /obj/item/tank/internals/emergency_oxygen(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	if(brain.eva_tank() != tank)
		fail_reason = "engineer did not equip the test tank"
		return BOT_GYM_FAIL
	brain.tank_needs_refill() // Remember this tank full.
	tank.air_contents.temperature *= 0.4
	if(brain.tank_needs_refill())
		fail_reason = "cooling alone triggered a refill"
		return BOT_GYM_FAIL
	tank.air_contents.moles[/datum/gas/oxygen] *= 0.25
	if(!brain.tank_needs_refill())
		fail_reason = "losing three quarters of the oxygen did not trigger a refill"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Breathing from a tank that's nearly empty in air it can't breathe, a full one in the suit's storage: that one goes on (swap_from_low_tank(),
/// goals/refill_internals.dm). A miner opened the 55 kPa emergency tank in its bag, put its 607 kPa tank in the suit's storage, and breathed
/// from the small one till it ran out on the shuttle home (Bot Shift night4 run5, Terry Mwangi).
/datum/bot_scenario/low_tank_full_one_worn
	name = "internals: breathing from a nearly empty tank with a full one in its suit storage, it changes over"
	desc = "A miner in air with no oxygen in it is breathing from a 55 kPa emergency tank. A full oxygen tank sits in its suit's storage. It puts the full one on and breathes from that."
	layout = list(
		"#####",
		"#B..#",
		"#####")
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	var/obj/item/tank/internals/low
	var/obj/item/tank/internals/full

/datum/bot_scenario/low_tank_full_one_worn/post_spawn()
	for(var/obj/item/tank/internals/T in bot.GetAllContents())
		qdel(T)
	for(var/obj/item/old in list(bot.wear_suit, bot.wear_mask))
		qdel(old)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/hooded/explorer(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	low = new /obj/item/tank/internals/emergency_oxygen(bot)
	low.air_contents.moles[/datum/gas/oxygen] *= 0.055
	full = new /obj/item/tank/internals/oxygen(bot)
	place_tanks()
	for(var/turf/open/T in arena_area)
		T.air.moles[/datum/gas/nitrogen] += T.air.moles[/datum/gas/oxygen]
		T.air.moles[/datum/gas/oxygen] = 0
		T.air_update_turf()
	log_line("breathing from [low] at [round(low.air_contents.return_pressure())] kPa, [full] at [round(full.air_contents.return_pressure())] kPa")

/datum/bot_scenario/low_tank_full_one_worn/proc/place_tanks()
	bot.equip_to_slot_or_del(low, ITEM_SLOT_BELT)
	bot.equip_to_slot_or_del(full, ITEM_SLOT_SUITSTORE)
	low.toggle_internals(bot)

/datum/bot_scenario/low_tank_full_one_worn/make_goal()
	return null

/datum/bot_scenario/low_tank_full_one_worn/issue_goal()
	return

/datum/bot_scenario/low_tank_full_one_worn/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.internal == full)
		return BOT_GYM_PASS
	if(bot.getOxyLoss() > 40)
		fail_reason = "suffocating on [bot.internal || "no tank"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// The same two tanks both in the bag and no valve open yet: the fuller one is the one opened. It took the first it found.
/datum/bot_scenario/low_tank_full_one_worn/both_in_bag
	name = "internals: no valve open and two tanks in the bag, it opens the fuller one"
	desc = "The same miner with both tanks in its backpack, the nearly empty one put in first, and nothing open. It gets the full one out and breathes from that."

/datum/bot_scenario/low_tank_full_one_worn/both_in_bag/place_tanks()
	var/obj/item/storage/bag = bot.back
	low.forceMove(bag)
	full.forceMove(bag)

/datum/bot_scenario/low_tank_full_one_worn/both_in_bag/check()
	if(bot.internal && bot.internal == low)
		fail_reason = "opened [low] at [round(low.air_contents.return_pressure())] kPa with [full] in the bag"
		return BOT_GYM_FAIL
	return ..()

/// Bot Shift n1213b run7, Robin Castellanos: an engineer went out to a ruin on one emergency tank and ran it dry out there.
/datum/bot_scenario/trip_air
	name = "space trip: before going out it tops up its tank and gets a full spare"
	desc = "An engineer with one emergency tank at 40% and no other. An oxygen canister and a full emergency tank on the floor. Before a trip out it fills its tank back up and takes the spare: two full tanks on it."
	job = "Station Engineer"
	layout = list(
		"########",
		"#B..Q.O#",
		"########")
	time_limit = 60 SECONDS
	var/obj/machinery/portable_atmospherics/canister/oxygen/canister

/datum/bot_scenario/trip_air/setup()
	canister = new(first_marker("O"))
	canister.air_contents.moles[/datum/gas/oxygen] = 4000 * canister.air_contents.volume / (R_IDEAL_GAS_EQUATION * canister.air_contents.temperature)
	placed["O"] = list(canister)
	place("Q", new /obj/item/tank/internals/emergency_oxygen(first_marker("Q")))

/datum/bot_scenario/trip_air/post_spawn()
	for(var/obj/item/tank/internals/T in bot.GetAllContents())
		qdel(T)
	qdel(bot.l_store)
	var/obj/item/tank/internals/emergency_oxygen/tank = new(bot)
	tank.air_contents.moles[/datum/gas/oxygen] *= 0.4
	if(!bot.equip_to_slot_if_possible(tank, ITEM_SLOT_LPOCKET, FALSE, TRUE, TRUE))
		fail_reason = "the test isn't testing: the tank wouldn't go in a pocket"

/datum/bot_scenario/trip_air/make_goal()
	return null

/datum/bot_scenario/trip_air/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(!hascall(brain, "air_for_the_trip"))
		fail_reason = "nothing sees to the air before a trip on this build"
		return BOT_GYM_FAIL
	var/full = 0
	for(var/obj/item/tank/internals/T in bot.GetAllContents())
		if(bot_tank_breathable(T) && bot_tank_room_pressure(T) >= bot_tank_full_kpa(T.type) * 0.9)
			full++
	if(full >= 2)
		return BOT_GYM_PASS
	if(!brain.current_goal)
		call(brain, "air_for_the_trip")()
	return BOT_GYM_PENDING

/datum/bot_scenario/trip_air/on_timeout()
	var/list/tanks = list()
	for(var/obj/item/tank/internals/T in bot.GetAllContents())
		tanks += "[T] [round(bot_tank_room_pressure(T))] kPa in [T.loc]"
	fail_reason = "timed out with [english_list(tanks, "no tanks")]"
	return BOT_GYM_FAIL

/// The backpack's left in EVA for the jetpack (jetpack_on, goals/space_ruins.dm), and a spare in it went with it.
/datum/bot_scenario/trip_spare_out_of_bag
	name = "space trip: taking the jetpack, the spare tank comes out of the bag onto it"
	desc = "Suited, a tank in the suit's storage, a full emergency tank in its backpack and its belt and pockets empty. Before the bag comes off, the spare goes on its belt or in a pocket."
	job = "Station Engineer"
	layout = list(
		"#####",
		"#B..#",
		"#####")
	time_limit = 5 SECONDS
	var/obj/item/tank/internals/emergency_oxygen/spare
	var/asked = FALSE

/datum/bot_scenario/trip_spare_out_of_bag/post_spawn()
	for(var/obj/item/tank/internals/T in bot.GetAllContents())
		qdel(T)
	qdel(bot.belt)
	qdel(bot.l_store)
	qdel(bot.r_store)
	qdel(bot.head)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space(bot), ITEM_SLOT_HEAD)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_SUITSTORE)
	spare = new(bot)
	if(!bot.back || !SEND_SIGNAL(bot.back, COMSIG_TRY_STORAGE_INSERT, spare, bot, TRUE))
		fail_reason = "the test isn't testing: no spare in the bag"

/datum/bot_scenario/trip_spare_out_of_bag/make_goal()
	return null

/datum/bot_scenario/trip_spare_out_of_bag/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(asked)
		return BOT_GYM_PENDING
	asked = TRUE
	if(!hascall(brain, "spare_out_of_bag"))
		fail_reason = "the spare stays in the bag on this build"
		return BOT_GYM_FAIL
	call(brain, "spare_out_of_bag")()
	if(spare.loc == bot && !bot.is_holding(spare))
		return BOT_GYM_PASS
	fail_reason = "the spare's in [spare.loc]"
	return BOT_GYM_FAIL

/// Out on a ruin with no air, a player fills one tank at the canister while breathing from the other.
/datum/bot_scenario/refill_internals/airless_spare
	name = "survival: at a canister in a room with no air, it breathes from its spare while its tank fills"
	desc = "Suited in a room with no air. Its tank's at 30% and a spare at 60% is in its pocket, and there's an oxygen canister. It switches over to the spare, fills the first tank at the canister and keeps it, never a breath short."
	layout = list(
		"#######",
		"#vBvvO#",
		"#######")
	var/obj/item/tank/internals/emergency_oxygen/spare

/datum/bot_scenario/refill_internals/airless_spare/setup()
	. = ..()
	for(var/turf/open/F in arena_area)
		F.air.parse_gas_string("TEMP=2.7")
		F.update_visuals()

/datum/bot_scenario/refill_internals/airless_spare/post_spawn()
	. = ..()
	qdel(bot.head)
	qdel(bot.l_store)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space(bot), ITEM_SLOT_HEAD)
	spare = new(bot)
	spare.air_contents.moles[/datum/gas/oxygen] *= 0.6
	if(!bot.equip_to_slot_if_possible(spare, ITEM_SLOT_LPOCKET, FALSE, TRUE, TRUE))
		fail_reason = "the test isn't testing: the spare wouldn't go in a pocket"
	if(tank.loc != bot)
		fail_reason = "the test isn't testing: no tank on its belt"

/datum/bot_scenario/refill_internals/airless_spare/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(bot.getOxyLoss() > 20)
		fail_reason = "went short of breath (oxy [round(bot.getOxyLoss())]), breathing from [bot.internal || "nothing"]"
		return BOT_GYM_FAIL
	if(tank.loc == bot && !canister.holding && tank.air_contents.return_pressure() >= fill_target)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift n1213e: every bot that got a spare for its trip had its pockets full and left the spare in the bag in EVA (Terry Mwangi run1,
/// Ray Dubois and Nico Faulkner run5).
/datum/bot_scenario/trip_spare_out_of_bag/full_pockets
	name = "space trip: with its pockets full, something from a pocket goes in the bag to make room for the spare"
	desc = "As before, but a flashlight and a pen fill its pockets and a toolbelt is on its belt. A pocket's emptied into the bag and the spare goes in it."
	var/obj/item/flashlight/light

/datum/bot_scenario/trip_spare_out_of_bag/full_pockets/post_spawn()
	. = ..()
	bot.equip_to_slot_or_del(new /obj/item/storage/belt/utility/full(bot), ITEM_SLOT_BELT)
	light = new(bot)
	bot.equip_to_slot_or_del(light, ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)
	if(!bot.l_store || !bot.r_store || !bot.belt)
		fail_reason = "the test isn't testing: pockets and belt not full"

/datum/bot_scenario/trip_spare_out_of_bag/full_pockets/check()
	. = ..()
	if(. == BOT_GYM_PASS && !(light in bot.back?.GetAllContents()) && !(bot.r_store != spare && bot.l_store != spare))
		log_line("the flashlight's in [light.loc]")

/// 2026-12-14 ruling: low on air out on a ruin, a bot goes over to its spare, and with none it heads home. It doesn't go deeper into the ruin
/// for air, only to a canister it knows of close by.
/datum/bot_scenario/trip_low_air
	name = "space trip: tank low out on a ruin with a spare in its pocket, it switches over to the spare and heads home on it"
	desc = "Suited, breathing from a tank at 20%, a full emergency tank in its pocket, out on a space trip. The big tank is nearly dry: it switches the valve over to the full one, and on its last tank it turns for home."
	job = "Station Engineer"
	layout = list(
		"##########",
		"#B.......#",
		"##########")
	time_limit = 5 SECONDS
	var/obj/item/tank/internals/oxygen/low
	var/obj/item/tank/internals/emergency_oxygen/spare
	var/with_spare = TRUE
	var/datum/bot_goal/explore_ruin/space/trip
	var/answer

/datum/bot_scenario/trip_low_air/post_spawn()
	for(var/obj/item/tank/internals/T in bot.GetAllContents())
		qdel(T)
	qdel(bot.l_store)
	qdel(bot.head)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space(bot), ITEM_SLOT_HEAD)
	if(!bot.wear_mask)
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	low = new(bot)
	low.air_contents.moles[/datum/gas/oxygen] *= 0.2
	bot.equip_to_slot_or_del(low, ITEM_SLOT_SUITSTORE)
	bot.internal = low
	if(with_spare)
		spare = new(bot)
		bot.equip_to_slot_or_del(spare, ITEM_SLOT_LPOCKET)
	if(bot.s_store != low || (with_spare && bot.l_store != spare))
		fail_reason = "the test isn't testing: tanks not on it"

/datum/bot_scenario/trip_low_air/make_goal()
	return null

/// The trip set as its goal for the one call, as it is out there.
/datum/bot_scenario/trip_low_air/proc/ask()
	if(!hascall(brain, "air_on_a_trip"))
		return null
	trip = new
	var/datum/bot_goal/was = brain.current_goal
	brain.current_goal = trip
	. = call(brain, "air_on_a_trip")()
	brain.current_goal = was
	log_line("air_on_a_trip gave [.], valve on [bot.internal], turned back [trip.turned_back]")

/datum/bot_scenario/trip_low_air/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(isnull(answer))
		answer = ask()
	if(isnull(answer))
		fail_reason = "nothing minds the air on a trip on this build"
		return BOT_GYM_FAIL
	if(bot.internal == spare && answer && trip.turned_back)
		return BOT_GYM_PASS
	fail_reason = "valve on [bot.internal], turned back [trip.turned_back]"
	return BOT_GYM_FAIL

/datum/bot_scenario/trip_low_air/no_spare
	name = "space trip: tank low out on a ruin and no spare, it turns for home"
	desc = "As before with no spare and no canister it knows of. It turns the trip round for home and doesn't set off for air."
	with_spare = FALSE

/// With two spares it has one left after the switch, and the trip goes on.
/datum/bot_scenario/trip_low_air/two_spares
	name = "space trip: tank low out on a ruin with two spares, it switches to one and keeps going"
	desc = "As the first, with a second full emergency tank on its belt. After the switch it still has a spare, so the trip isn't turned round."

/datum/bot_scenario/trip_low_air/two_spares/post_spawn()
	. = ..()
	qdel(bot.belt)
	var/obj/item/tank/internals/emergency_oxygen/second = new(bot)
	if(!bot.equip_to_slot_if_possible(second, ITEM_SLOT_BELT, FALSE, TRUE, TRUE))
		fail_reason = "the test isn't testing: no second spare on the belt"

/datum/bot_scenario/trip_low_air/two_spares/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(isnull(answer))
		answer = ask()
	if(isnull(answer))
		fail_reason = "nothing minds the air on a trip on this build"
		return BOT_GYM_FAIL
	if(bot.internal != low && answer && !trip.turned_back)
		return BOT_GYM_PASS
	fail_reason = "valve on [bot.internal], turned back [trip.turned_back]"
	return BOT_GYM_FAIL

/datum/bot_scenario/trip_low_air/no_spare/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(isnull(answer))
		answer = ask()
	if(isnull(answer))
		fail_reason = "nothing minds the air on a trip on this build"
		return BOT_GYM_FAIL
	if(answer && trip.turned_back)
		return BOT_GYM_PASS
	fail_reason = "turned back [trip.turned_back], gave [answer]"
	return BOT_GYM_FAIL

/datum/bot_scenario/trip_low_air/known_canister
	name = "space trip: tank low out on a ruin and no spare, a canister it knows of close by is where it refills"
	desc = "As before with an oxygen canister a few tiles off. It's close enough to refill at, so the trip isn't turned round for it."
	with_spare = FALSE
	layout = list(
		"##########",
		"#B.....O.#",
		"##########")

/datum/bot_scenario/trip_low_air/known_canister/setup()
	var/obj/machinery/portable_atmospherics/canister/oxygen/C = new(first_marker("O"))
	placed["O"] = list(C)

/datum/bot_scenario/trip_low_air/known_canister/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(isnull(answer))
		answer = ask()
	if(isnull(answer))
		fail_reason = "nothing minds the air on a trip on this build"
		return BOT_GYM_FAIL
	if(!answer && !trip.turned_back)
		return BOT_GYM_PASS
	fail_reason = "turned back [trip.turned_back], gave [answer]"
	return BOT_GYM_FAIL

/// 2026-12-14 ruling: any tank will do for the spare, but it always tries for a small one too, so a knock-down out there that loses the big
/// one isn't the end of it.
/datum/bot_scenario/trip_air/small_spare
	name = "space trip: with two big tanks and no small one, it gets a small spare for its pocket before going out"
	desc = "Suited, a full oxygen tank in the suit's storage and another in its bag, no small tank on it. A full emergency tank on the floor: it takes that before the trip."

/datum/bot_scenario/trip_air/small_spare/setup()
	place("Q", new /obj/item/tank/internals/emergency_oxygen(first_marker("Q")))

/datum/bot_scenario/trip_air/small_spare/post_spawn()
	for(var/obj/item/tank/internals/T in bot.GetAllContents())
		qdel(T)
	qdel(bot.head)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space(bot), ITEM_SLOT_HEAD)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/oxygen(bot), ITEM_SLOT_SUITSTORE)
	var/obj/item/tank/internals/oxygen/second = new(bot)
	if(!bot.back || !SEND_SIGNAL(bot.back, COMSIG_TRY_STORAGE_INSERT, second, bot, TRUE) || !istype(bot.s_store, /obj/item/tank/internals/oxygen))
		fail_reason = "the test isn't testing: two big tanks not on it"

/datum/bot_scenario/trip_air/small_spare/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	if(!hascall(brain, "air_for_the_trip"))
		fail_reason = "nothing sees to the air before a trip on this build"
		return BOT_GYM_FAIL
	for(var/obj/item/tank/internals/emergency_oxygen/T in bot.GetAllContents())
		return BOT_GYM_PASS
	if(!brain.current_goal)
		call(brain, "air_for_the_trip")()
	return BOT_GYM_PENDING

/// Bot Shift n1214c run5, Terry Mwangi: he fetched a big tank before suiting up, carried it down to Lavaland in a hand and lost it in a
/// fight with a goliath. The explorer suit takes a tank.
/datum/bot_scenario/tank_into_suit
	name = "internals: breathing from a big tank in a hand, in a suit that takes one, it goes in the suit's storage"
	desc = "A shaft miner in an explorer suit with the accelerator in its storage, breathing from an oxygen tank held in a hand. The accelerator goes in the bag and the tank in the suit, valve still open."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#######")
	var/obj/item/tank/internals/oxygen/tank

/datum/bot_scenario/tank_into_suit/post_spawn()
	if(bot.wear_suit)
		qdel(bot.wear_suit)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/hooded/explorer(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/gun/energy/kinetic_accelerator(bot), ITEM_SLOT_SUITSTORE)
	if(!bot.wear_mask)
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	tank = new(bot.loc)
	bot.put_in_hands(tank)
	tank.toggle_internals(bot)

/datum/bot_scenario/tank_into_suit/make_goal()
	return null

/datum/bot_scenario/tank_into_suit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.s_store == tank && bot.internal == tank)
		return BOT_GYM_PASS
	brain.gym_scripted = FALSE
	brain.mind_air_supply()
	brain.gym_scripted = TRUE
	return BOT_GYM_PENDING

/datum/bot_scenario/tank_into_suit/on_timeout()
	fail_reason = "tank [bot.is_holding(tank) ? "still in a hand" : "in [tank.loc]"], suit storage [bot.s_store || "empty"], breathing from [bot.internal || "nothing"]"
	return BOT_GYM_FAIL

/// Bot Shift n1214d run6, Parker Osei: shut in a hallway, breathing from a big tank in a hand with no suit to put it in, the swap said it had
/// done something every second and the explore check took that as handled, for minutes.
/datum/bot_scenario/tank_in_hand_no_swap
	name = "internals: breathing from a big tank in a hand, no suit storage, the swap has nothing to do"
	desc = "A roboticist in a labcoat breathing from an air tank held in a hand, nothing else on it. swap_to_fresh_tank() says it changed nothing."
	job = "Roboticist"
	time_limit = 5 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/tank/internals/air/tank

/datum/bot_scenario/tank_in_hand_no_swap/post_spawn()
	for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_SUITSTORE, ITEM_SLOT_BACK))
		var/obj/item/worn = bot.get_item_by_slot(slot)
		if(worn)
			qdel(worn)
	if(!bot.wear_mask)
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	tank = new(bot.loc)
	bot.put_in_hands(tank)
	tank.toggle_internals(bot)

/datum/bot_scenario/tank_in_hand_no_swap/make_goal()
	return null

/datum/bot_scenario/tank_in_hand_no_swap/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.internal != tank)
		fail_reason = "not breathing from the tank in its hand to begin with"
		return BOT_GYM_FAIL
	if(brain.swap_to_fresh_tank())
		fail_reason = "the swap said it changed something, the tank [bot.is_holding(tank) ? "still in a hand" : "in [tank.loc]"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
