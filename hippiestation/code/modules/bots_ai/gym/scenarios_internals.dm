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
