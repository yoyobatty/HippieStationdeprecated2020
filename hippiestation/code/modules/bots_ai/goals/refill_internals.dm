// Internals tank refilling: a Station Engineer/Chief Engineer/Atmospheric Technician
// keeps an eye on its own internals tank and tops it back up from a nearby oxygen
// canister once it's run down - confirmed as a real gap in-game: a bot spends real time
// firefighting/EVA work breathing from a fixed-size tank and, with nothing watching its
// level, just runs it dry mid-task.
//
// "Half empty" is tracked per-tank rather than against a hardcoded pressure - different
// tank types fill to very different pressures at spawn (a standard oxygen tank populates
// to 6 atmospheres, tank_types.dm; the small "emergency oxygen" tank populates to 10
// atmospheres despite holding far fewer actual moles, since its volume is tiny) - a fixed
// threshold would either refill a standard tank way too early or an emergency tank way
// too late. Instead this remembers the highest pressure it's ever seen THIS specific tank
// at (reset the moment the tank itself changes, e.g. after a real refill or a fresh one
// equipped) and treats that as "full" for comparison.
//
// The actual refill mechanic mirrors exactly what a real player does (portable_
// atmospherics.dm/canister.dm): click the canister with the tank to insert it
// (attackby()), open its valve (ui_act() "valve" toggles valve_open, which process_atmos()
// then pumps gas through every tick while it's set), wait for the transfer, then pull the
// tank back out (replace_tank(), which also closes the valve in the same call).

/// A tank is "low" under this share of the most gas it has been seen holding (tank_needs_refill()), and a refill goes on to this share (and
/// a canister must be able to give it, with this much to spare in kPa: find_oxygen_canister()).
#define BOT_TANK_LOW 0.5
#define BOT_TANK_REFILL_TO 0.6
/// How far off a canister it knows of on a space trip can be for it to stop and refill there, not turn for home (air_on_a_trip()).
#define BOT_TRIP_CANISTER_DETOUR 25
#define BOT_CANISTER_SPARE_KPA 20
/// Oxygen in a tank's gas, as a share, from which it can be breathed (bot_tank_breathable()).
#define BOT_TANK_BREATHABLE_O2 0.15
/// Oxygen in a canister's gas, as a share, from which it's a canister of oxygen to fill a tank from (canister_holds_oxygen()).
#define BOT_CANISTER_PURE_O2 0.9
/// Plasma in a canister's or tank's gas, as a share, past which it isn't fit to breathe (canister_holds_oxygen(), bot_tank_breathable()).
/// From a tank at its usual 16 kPa, 0.2% is already over the lungs' plasma limit.
#define BOT_BREATH_PLASMA_TRACE 0.002
/// The same for N2O: at 16 kPa, 5% is past the 1 kPa that puts you under (lungs.dm, SA_para_min). An anesthetic tank is 79% (Bot Shift n1214b
/// run1, Riley Osei breathed one he'd found in a crate on a ruin and never woke up).
#define BOT_BREATH_N2O_TRACE 0.05
/// Gas colder or hotter than this hurts the lungs (lungs.dm, cold_level_1_threshold and heat_level_1_threshold).
#define BOT_BREATH_TEMP_MIN 260
#define BOT_BREATH_TEMP_MAX 360
/// A canister that failed it, or a search that found none, is let alone this long (find_oxygen_canister(), try_refill_internals_round()).
#define BOT_CANISTER_RETRY_MIN (2 MINUTES)
#define BOT_CANISTER_RETRY_MAX (3 MINUTES)
/// The longest a canister that keeps failing is left alone: each failure in a row doubles the rest, up to this
#define BOT_CANISTER_RETRY_CAP (12 MINUTES)
/// How much fuller another tank has to be than the one it's wearing before it's worth putting on in its place
#define BOT_TANK_SWAP_GAIN 100
#define BOT_NO_CANISTER_REST (1 MINUTES)

/// The jobs that watch their tank: the EVA jobs, miners, operatives, explorers, and anybody on Lavaland.
/datum/bot_brain/proc/is_tank_refill_job()
	// Anybody down on Lavaland or out to explore it minds the valve as a miner does: an explorer who wasn't one went back and forth
	// between the outpost and the wastes, "can't breathe here", mask and tank on and never opened.
	return is_eva_job() || is_miner() || op_team || pursuit == BOT_PURSUIT_EXPLORE || on_lavaland() //goals/nuke_ops.dm: suited for space from the start

// Oxygen specifically, NOT the general "air" canister (~79% N2/21% O2) - breathing is
// gated on O2 PARTIAL pressure (check_breath(), life.dm: O2_partialpressure = O2_fraction
// * breath_pressure, compared against safe_oxy_min), not total tank pressure, so a tank
// full of diluted air delivers only ~1/5th the oxygen a pure-O2 tank does at the exact
// same distribute_pressure setting. It's not unsafe by definition - cranking distribute_
// pressure up enough would compensate - but this system doesn't touch that setting at
// all, it only maxes the CANISTER's release pressure to fill fast (below). Sticking to
// pure oxygen sidesteps needing that math entirely: whatever distribute_pressure the tank
// already had (calibrated for near-100% O2 to begin with) stays correct after a refill.
/// Pure oxygen only: air would need the tank's own pressure setting reworked.
/datum/bot_brain/proc/is_oxygen_canister(obj/machinery/portable_atmospherics/canister/C)
	return istype(C, /obj/machinery/portable_atmospherics/canister/oxygen)

/// Whether what's in the canister is plain oxygen, whatever its label says. One wrenched onto a connector port shares its air with the pipes it's
/// on (datum_pipeline.dm), and the oxygen one in the Toxins Mixing Lab had been the scientists' feed for a plasma burn: an Atmospheric Technician
/// filled his emergency tank from it, put it on, and died eighteen seconds later of toxin and suffocation with the tank at 456 kPa (Bot Shift
/// fin1205b run10, Kit Brannigan). A player reads the gas off the canister before he fills a tank from one that isn't his own.
/// It can be 90% oxygen and still kill. That same port was fed plasma and then the oxygen canister went on it, and the tank filled from that
/// one choked an Atmospheric Technician in a hardsuit with toxin 37 (Bot Shift night8 run6, Pat Holloway).
/datum/bot_brain/proc/canister_holds_oxygen(obj/machinery/portable_atmospherics/canister/C)
	var/datum/gas_mixture/air = C.air_contents
	var/total = air?.total_moles()
	return total && air.moles[/datum/gas/oxygen] / total >= BOT_CANISTER_PURE_O2 && air.moles[/datum/gas/plasma] / total <= BOT_BREATH_PLASMA_TRACE && bot_breath_temp_ok(air)

/// Gas at a temperature the lungs take. The oxygen canister in the Toxins Mixing Lab sits on the scientists' freezer loop at 75 K. An engineer
/// filled his tank from it, and the frozen breath burnt his lungs till he suffocated in his hardsuit with 600 kPa left (Bot Shift n1213a
/// run4, Max Adeyemi).
/proc/bot_breath_temp_ok(datum/gas_mixture/air)
	var/temp = air?.return_temperature()
	return temp >= BOT_BREATH_TEMP_MIN && temp <= BOT_BREATH_TEMP_MAX

// "if it's a viable thing to do" - a bot has no business pulling its own tank out of
// commission (and briefly breathing nothing at all - internal gets nulled the instant
// the tank's loc leaves the mob, life.dm's get_breath_from_internal(), same gap
// equip_eva_gear's own tank-fetch step already has to work around) while standing
// somewhere that actually needs it. Reuses the exact same hazard signals needs_mag_
// pulse() (gear_up_eva.dm) already checks for a different reason - no gravity or a
// hull-breach-grade low pressure both mean "don't take your tank off right now."
/// Gravity, a floor and air above the breach line: the tank can come off here without a breath missed.
/datum/bot_brain/proc/safe_to_refill_tank()
	var/turf/T = get_turf(owner)
	if(!T)
		return FALSE
	if(!owner.has_gravity())
		return FALSE
	if(!istype(T, /turf/open))
		return FALSE
	var/turf/open/O = T
	var/datum/gas_mixture/environment = O.return_air()
	if(!environment || environment.return_pressure() < HAZARD_LOW_PRESSURE)
		return FALSE
	return TRUE

// Resets the moment the tank object itself changes (a real refill, or swapping to a
// freshly-fetched one) - the remembered "full" pressure only ever means anything for
// the CURRENT physical tank, not whatever was worn before it.
/// Its tank is under half what this tank has been seen at (by the gas in it, not its pressure). Also keeps that high-water mark.
/datum/bot_brain/proc/tank_needs_refill()
	var/obj/item/tank/internals/tank = eva_tank()
	if(!istype(tank))
		return FALSE
	if(tank != last_seen_internals_tank)
		last_seen_internals_tank = tank
		// Full is what a new one of its kind holds, as anybody reading the gauge knows. Its first reading was taken for full, and a tank
		// already down to a tenth when the bot first looked at it was never low (gym "a tank run low and no canister", in a full gym).
		internals_tank_max_pressure_seen = bot_tank_full_kpa(tank.type)
	// By how much gas is in it, at room temperature: its pressure follows its temperature, and a tank warmed by the engine then cooled
	// in space read as half empty with all its air still in it. A Chief Engineer out by the tesla set off for a canister every few
	// seconds and gave up every time, with 422 kPa in its tank (install_check3, 2026-11-30).
	var/pressure = bot_tank_room_pressure(tank)
	if(pressure > internals_tank_max_pressure_seen)
		internals_tank_max_pressure_seen = pressure
		return FALSE //just saw a new high (freshly filled, or the first read) - not low by definition
	if(!internals_tank_max_pressure_seen)
		return FALSE //nothing to compare against yet
	return pressure < (internals_tank_max_pressure_seen * BOT_TANK_LOW)

/// What a tank's gas would read at room temperature: how full it is, whatever it's been through
/proc/bot_tank_room_pressure(obj/item/tank/T)
	var/datum/gas_mixture/air = T.air_contents
	if(!air || !air.volume)
		return 0
	return air.total_moles() * R_IDEAL_GAS_EQUATION * T20C / air.volume

/// Tank type -> what a new one reads at room temperature (bot_tank_full_kpa()).
GLOBAL_LIST_EMPTY(bot_tank_full_kpa)

/// What a new tank of this type reads at room temperature. One is made the first time a type's asked about, read and thrown away.
/proc/bot_tank_full_kpa(path)
	if(!(path in GLOB.bot_tank_full_kpa))
		var/obj/item/tank/T = new path(null)
		GLOB.bot_tank_full_kpa[path] = bot_tank_room_pressure(T)
		qdel(T)
	return GLOB.bot_tank_full_kpa[path]

/// The pressure a refill stops at: back above the halfway mark that sent the bot here, with a little headroom so it
/// doesn't qualify as low again the moment it's put back on
/datum/bot_brain/proc/tank_refill_target()
	return internals_tank_max_pressure_seen * BOT_TANK_REFILL_TO

/// The nearest oxygen canister it knows of with air enough to fill its tank from, and a way to it; null if none.
/datum/bot_brain/proc/find_oxygen_canister()
	var/turf/bot_turf = get_turf(owner)
	// A canister only fills a tank up to about its own pressure (release_gas_to() needs a 10 kPa gradient), so one below
	// the target could never finish the job - the bot used to stand at it forever with its tank inside
	var/min_pressure = max(ONE_ATMOSPHERE * 2, tank_refill_target() + BOT_CANISTER_SPARE_KPA)
	var/spare_air = !!other_tank_to_breathe(eva_tank())
	var/obj/machinery/portable_atmospherics/canister/best
	var/best_dist
	for(var/obj/machinery/portable_atmospherics/canister/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister))
		if(!is_oxygen_canister(C) || !canister_holds_oxygen(C))
			continue
		if((C.stat & BROKEN) || C.holding)
			continue //already got someone/something else's tank in it
		var/turf/T = get_turf(C)
		if(!T || T.z != owner.z)
			continue
		if(gym_run && T.loc != get_area(owner))
			continue //a Bot Gym bot only uses its own arena's things
		if(C.air_contents.return_pressure() < min_pressure)
			continue //not worth the trip - it couldn't fill the tank to the target
		// Out on a level of ruins, only the ones it's seen. Nobody knows what's in a ruin they haven't been to.
		if(!gym_run && !is_station_level(T.z) && !is_mining_level(T.z) && !knows_ruin_air() && (!C.weak_reference || LAZYACCESS(ruin_air_seen, C.weak_reference) != T))
			continue
		// The nearest canister used to be picked every time, reachable or not: one bot gave up on the same one 22 times
		// running. One that just didn't work out is left alone for a while, and one standing somewhere the tank can't
		// come off (fill_tank_from_canister checks safe_to_refill_tank() on arrival) isn't worth the walk at all.
		var/retry_at = LAZYACCESS(failed_refill_canisters, C)
		if(retry_at && world.time < retry_at)
			continue
		// One in a room with no air is fine with another tank on it to breathe from while this one fills (fill_tank_from_canister).
		if(!turf_air_is_breathable(T) && !spare_air)
			continue
		// Nor one it already knows it's cut off from. Shut in by the tesla's field, a Chief Engineer went for every oxygen canister on the
		// station in turn, 23 give-ups in four minutes (Bot Shift night6 run9, Bailey Rourke).
		if(cut_off_from(T, TRUE))
			continue
		var/dist = get_dist(bot_turf, C)
		if(!best || dist < best_dist)
			best = C
			best_dist = dist
	return best

/// Starts refilling its tank, if the job carries one and it's low: a stranded tank is fetched first, and with no canister to be had it rests a while before asking again.
/datum/bot_brain/proc/try_refill_internals_round()
	if(try_retrieve_stranded_tank())
		return TRUE
	if(world.time < no_refill_canister_until)
		return FALSE // none to be had a moment ago: not every few seconds
	// Not gated on safe_to_refill_tank() here any more: that asks whether the tank can come off where the bot is
	// standing NOW, so a bot out in space never even set off for a canister - and out in space is exactly where a
	// low tank matters. The step that takes the tank off checks it at the canister, where it counts.
	if(!is_tank_refill_job() || !tank_needs_refill())
		return FALSE
	return assign_goal(new /datum/bot_goal/refill_internals())

/// A refill that got cut short after the tank went in (knocked away from the canister, a fight, somewhere turning unsafe)
/// leaves the tank sitting in it - go back for it, as a player would, rather than leave it and run around tankless
/datum/bot_brain/proc/try_retrieve_stranded_tank()
	var/datum/bot_goal/refill_internals/retrieve = make_stranded_tank_goal()
	return retrieve ? assign_goal(retrieve) : FALSE

/// A goal to go take a stranded tank back out of its canister, or null if there's none to fetch (or it isn't safe to)
/datum/bot_brain/proc/make_stranded_tank_goal()
	var/obj/item/tank/internals/tank = stranded_refill_tank?.resolve()
	var/obj/machinery/portable_atmospherics/canister/C = tank?.loc
	if(!istype(C) || C.holding != tank)
		stranded_refill_tank = null // someone else took it out, or it's gone
		return null
	if(!safe_to_refill_tank())
		return null
	var/datum/bot_goal/refill_internals/retrieve = new
	retrieve.tank = tank
	retrieve.retrieve_only = TRUE
	return retrieve

/// Pulls the tank out of the canister (closing its valve) and puts it back on. TRUE if the bot has it again - its
/// valve only gets opened if the air here calls for it (manage_internals()).
/datum/bot_brain/proc/take_back_refill_tank(obj/machinery/portable_atmospherics/canister/C, obj/item/tank/internals/tank)
	if(C.holding == tank)
		C.replace_tank(owner, TRUE) //pulls the tank back out AND closes the valve
	if(tank.loc != owner)
		owner.put_in_hands(tank)
	if(tank.loc != owner)
		return FALSE
	stranded_refill_tank = null
	hand_beat() //taken out of the canister is one input and putting it on the body is the next
	if(QDELETED(owner) || QDELETED(tank) || tank.loc != owner)
		return FALSE
	// Back on the body, where the valve's in reach, and not left in a hand: a hand is emptied for the next thing, or knocked empty when a shuttle
	// sets off, and a miner's tank lying on the floor of one was left behind (bm_early run3: the miner came home with no tank, and never
	// went down again: "dress_for_lavaland" failing every fifteen seconds for the other thirty minutes)
	if(owner.is_holding(tank))
		for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_SUITSTORE, ITEM_SLOT_DEX_STORAGE))
			if(owner.equip_to_slot_if_possible(tank, slot, FALSE, TRUE, TRUE))
				break
	// A spare it isn't breathing from, with nowhere on it to go: into the bag, not left in a hand to be set down.
	if(owner.is_holding(tank) && owner.internal != tank && tank.w_class <= WEIGHT_CLASS_SMALL)
		stow_item(tank)
	manage_internals()
	return TRUE

/// A tank to breathe from, lying about or in a rack or a locker: a full one, of oxygen or air.
/datum/bot_goal/acquire_item_type/breathing_tank
	item_type = /obj/item/tank/internals
	/// Whether a big tank will do: only with a suit whose storage takes one (can_wear_big_tank(), goals/tank_dispenser.dm), or it's carried
	var/big_ok = FALSE
	/// Only a full one: a spare for a trip out (air_for_the_trip(), goals/space_ruins.dm)
	var/full_only = FALSE
	/// Put on in place of the worn one once it has it. Not a spare.
	var/swap_on = TRUE

/datum/bot_goal/acquire_item_type/breathing_tank/will_do(obj/item/I)
	if(!..())
		return FALSE
	var/obj/item/tank/T = I
	if(T.w_class > WEIGHT_CLASS_SMALL && !big_ok)
		return FALSE //nowhere on it for that one but a hand
	if(full_only && bot_tank_room_pressure(T) < bot_tank_full_kpa(T.type) * 0.9)
		return FALSE
	return bot_tank_breathable(T) && T.air_contents.return_pressure() > 3 * ONE_ATMOSPHERE //not one that has little left in it

/datum/bot_goal/acquire_item_type/breathing_tank/on_success(datum/bot_brain/bot)
	. = ..()
	if(swap_on)
		bot.swap_to_fresh_tank()

/datum/bot_brain
	/// When it may next go for a fresh tank because there's no canister to refill at
	var/next_spare_tank_try = 0

/// Goes for a fresh tank from a rack or a locker when there's no air it can get to and its tank is under half full, or it has none. It walks
/// through the bad air on what's left. A traitor's plasma canister and the fires after it took the station's oxygen down to 9 to 15 kPa, and
/// five of the crew ran their emergency tanks dry and suffocated with the emergency closets untouched (Bot Shift orebox4 run1).
/datum/bot_brain/proc/fresh_tank_when_cut_off()
	if(gym_scripted || !air_give_ups || world.time < next_spare_tank_try || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return FALSE
	if(air_is_breathable() || !internals_mask() || istype(current_goal, /datum/bot_goal/acquire_item_type/breathing_tank))
		return FALSE
	var/obj/item/tank/internals/tank = owner.internal
	if(istype(tank) && bot_tank_room_pressure(tank) > bot_tank_full_kpa(tank.type) * 0.5)
		return FALSE
	if(telemetry_action || world.time < mid_click_until)
		return FALSE
	next_spare_tank_try = world.time + 3 MINUTES
	var/datum/bot_goal/acquire_item_type/breathing_tank/spare = new
	spare.lawful = TRUE
	spare.big_ok = can_wear_big_tank()
	spare.braves_bad_air = TRUE
	if(!suspend_goal_for(spare))
		return FALSE
	bot_log(src, istype(tank) ? "no air I can get to and [tank] down to [round(tank.air_contents.return_pressure())] kPa - going for a fresh tank" : "no air I can get to and no tank - going for one")
	return TRUE

/// How much air's in a tank: the gauge times its size
/proc/bot_tank_air(obj/item/tank/T)
	return T.air_contents.return_pressure() * T.volume

/// The fullest tank it has about it (on the body, in a hand or in its bag) on the body, and a worse one it was wearing in its bag instead: what's
/// fetched from a rack when there's no canister to refill at. The valve as the air wants it after. TRUE if it changed anything.
/datum/bot_brain/proc/swap_to_fresh_tank()
	// The most air, not the highest gauge (eva_tank()). A full emergency tank reads 1013 kPa, a full big one from the dispenser 607 and holds
	// twenty times as much: a pilot fetched one for a trip in the Ripley and kept the litre on (Kit Brannigan, mech_top_up_tank()).
	var/obj/item/tank/internals/best
	for(var/obj/item/tank/internals/T in owner.GetAllContents())
		if(bot_tank_breathable(T) && (!best || bot_tank_air(T) > bot_tank_air(best)))
			best = T
	if(!best)
		return FALSE
	// What it's wearing that isn't it, the emptiest first
	var/obj/item/tank/internals/low
	for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_SUITSTORE, ITEM_SLOT_DEX_STORAGE))
		var/obj/item/tank/internals/worn = owner.get_item_by_slot(slot)
		if(istype(worn) && worn != best && (!low || bot_tank_air(worn) < bot_tank_air(low)))
			low = worn
	if(low && bot_tank_air(low) + BOT_TANK_SWAP_GAIN * best.volume > bot_tank_air(best))
		return FALSE //not worth it: two tanks running down side by side were swapped for each other every few seconds (fin1205c run4, Wren Gallagher)
	if(!low && best.loc == owner && !owner.is_holding(best))
		return FALSE //nothing to swap for: it's wearing the fullest already
	// A big tank it's breathing from in a hand, and no suit storage that takes it: nothing to do. This said it had changed something, and a
	// roboticist shut in a hallway carried it "in place of nothing" every second for minutes (Bot Shift n1214d run6, Parker Osei).
	if(!low && owner.internal == best && owner.is_holding(best) && best.w_class > WEIGHT_CLASS_SMALL && !(owner.wear_suit && !istype(owner.s_store, /obj/item/tank) && is_type_in_list(best, owner.wear_suit.allowed)))
		return FALSE
	if(low)
		if(owner.internal == low)
			low.toggle_internals(owner)
		swap_out_worn(low, null)
	if(best.loc != owner || owner.is_holding(best) || !(best in owner.contents))
		if(!ready_in_hand(best))
			bot_log(src, "couldn't get [best] into a hand to put it on")
			return FALSE
		for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_SUITSTORE, ITEM_SLOT_DEX_STORAGE))
			if(owner.equip_to_slot_if_possible(best, slot, FALSE, TRUE, TRUE))
				break
	// A big tank only goes in a suit's storage: what's there already (the accelerator, a flashlight) into the bag to make room, as a miner does.
	// Only a suit that takes tanks. A botanist took the plant analyzer out of its apron for a tank the apron won't hold and put it straight
	// back off the floor (Bot Shift night3 run12, Perry Nakata).
	if(owner.is_holding(best) && owner.wear_suit && owner.s_store && !istype(owner.s_store, /obj/item/tank) && is_type_in_list(best, owner.wear_suit.allowed))
		var/obj/item/stored = owner.s_store
		if(owner.temporarilyRemoveItemFromInventory(stored))
			owner.put_in_hands(stored)
			stow_item(stored)
			if(!owner.equip_to_slot_if_possible(best, ITEM_SLOT_SUITSTORE, FALSE, TRUE, TRUE) && !QDELETED(stored) && !owner.s_store)
				owner.equip_to_slot_if_possible(stored, ITEM_SLOT_SUITSTORE, FALSE, TRUE, TRUE) //it wouldn't go: back as it was
	if(owner.is_holding(best)) //a big tank with no suit storage to take it: carried, valve open, which is what a player does too
		bot_log(src, "nowhere to put [best] on - carrying it in place of [low || "nothing"]")
	else
		bot_log(src, "put [best] on in place of [low || "nothing"]")
	// Breathing from the old tank, the valve goes over to the new one. A bartender in a plasma haze fetched an air tank and kept on the
	// emergency tank at 247 kPa, putting the new one in its bag and taking it out again every second or two (Bot Shift n1213a run2, Drew Halvorsen).
	if(owner.internal && owner.internal != best)
		best.toggle_internals(owner)
		if(owner.internal == best)
			internals_opened_at = world.time
			bot_log(src, "switched the valve over to [best] ([round(best.air_contents.return_pressure())] kPa)")
	manage_internals()
	return TRUE

// Same immediate-rechain idea as continue_fire_response_round() (respond_to_fire.dm) -
// re-checks are cheap and this only ever actually does anything when genuinely low.
/// After a refill: looks at once for the next one it needs, without waiting out the wander pace.
/datum/bot_brain/proc/continue_refill_internals_round()
	continue_goal_chain(CALLBACK(src, PROC_REF(try_refill_internals_round)))

/datum/bot_goal/refill_internals
	/// The tank being refilled. Kept here because owner.internal is cleared the moment it goes into the canister - the
	/// step used to re-read owner.internal on its next cycle, find nothing, give up and walk off leaving the tank inside
	var/obj/item/tank/internals/tank
	/// Just going back to take a tank out of the canister a cut-short refill left it in (try_retrieve_stranded_tank())
	var/retrieve_only = FALSE
	/// The tank's pressure when it last rose, and when - a transfer that's stopped rising has gone as far as it will
	var/last_pressure = 0
	var/last_progress_time = 0
	/// The kPa it fills to, when that isn't what its worn tank's been seen at (another tank, or a top-up before a trip)
	var/fill_to = 0

/datum/bot_goal/refill_internals/resolve_target(datum/bot_brain/bot)
	if(retrieve_only)
		target = tank?.loc
		return
	// Somewhere it can breathe, a refill can wait for a canister behind its own doors: nobody breaks into Engineering's maintenance for a
	// top-up. A Shaft Miner did, twice in one shift, hacking its way to their canister (Bot Shift, 2026-11-12). Short of air, it's anything.
	if(bot.air_is_breathable())
		lawful = TRUE
	// The low tank it set off to fill. Out of air on the walk over, it put its spare on, and the fill went for the spare in its place (gym
	// "breathes from its spare while its tank fills").
	if(!tank)
		tank = bot.eva_tank()
	target = bot.find_oxygen_canister()
	if(lawful && target && !bot.can_walk_lawfully_to(target))
		target = null
	// None to be had: a goal with no target is never started, so on_give_up() never gets to say so, and the rounds asked again every few
	// seconds, 560 times in a shift for a miner whose tank sat at 151 kPa with no canister anywhere it could get to (Bot Shift fin1205b run1,
	// Val Castillo)
	if(!target)
		bot.no_refill_canister_until = world.time + BOT_NO_CANISTER_REST

/datum/bot_goal/refill_internals/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/refill_internals())

/datum/bot_goal/refill_internals/on_success(datum/bot_brain/bot)
	bot.failed_refill_streaks = null //one worked: the ones that didn't get their short rests again
	bot.continue_refill_internals_round()

// No cooldown on giving up, same reasoning as fight_fire's goal - a canister that's genuinely out of reach just gets
// re-evaluated fresh next cycle rather than needing a dedicated blacklist. But a tank still in the canister is remembered,
// and try_refill_internals_round() sends the bot back for it before anything else.
/// A tank left in the canister is remembered to be fetched back; a canister that failed is left alone a couple of minutes; with none at all it rests the search a minute; and nearly out in bad air it makes for air.
/datum/bot_goal/refill_internals/on_give_up(datum/bot_brain/bot)
	var/obj/machinery/portable_atmospherics/canister/C = tank?.loc
	if(istype(C) && C.holding == tank)
		bot.stranded_refill_tank = WEAKREF(tank)
		bot_log(bot, "had to leave [tank] in [C] - will come back for it")
	else if(target && !retrieve_only)
		// Try a different one next - see find_oxygen_canister(). The same one failing again is left alone twice as long: a canister across a wall
		// the bot can't get through was tried every two or three minutes, on Lavaland's far side of the rock, until the tank was dry (fin1205c
		// run4, Wren Gallagher: three of six give-ups on the one canister).
		var/fails = LAZYACCESS(bot.failed_refill_streaks, target) + 1
		LAZYSET(bot.failed_refill_streaks, target, fails)
		LAZYSET(bot.failed_refill_canisters, target, world.time + min(rand(BOT_CANISTER_RETRY_MIN, BOT_CANISTER_RETRY_MAX) * (2 ** min(fails - 1, 3)), BOT_CANISTER_RETRY_CAP))
	else if(!target && !retrieve_only)
		bot.no_refill_canister_until = world.time + BOT_NO_CANISTER_REST // none it could get to: not again every few seconds
	// Nearly out, in air it can't breathe, and that canister no good: to air first, not the next canister and the next. A miner aboard the
	// mining shuttle on 55 kPa tried four canisters across the station in a second, none of them reachable, while the shuttle (its air
	// Lavaland's, let in at the outpost) took it back down; it suffocated aboard (storm_after2 run2, Casey Nakamura; 5 of 9 air deaths there)
	if(bot.tank_running_out() && !bot.air_is_breathable())
		bot.next_air_trip_time = world.time + 15 SECONDS
		addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, air_after_failed_refill)), 1)

/// No canister to be had and the air where it stands is no good: off to air (seek_air), not left breathing what it can't.
/datum/bot_brain/proc/air_after_failed_refill()
	if(QDELETED(owner) || owner.stat || air_is_breathable() || istype(current_goal, /datum/bot_goal/seek_air) || istype(current_goal, /datum/bot_goal/trek_to))
		return
	if(state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return
	bot_log(src, "no canister to be had and the air here's no good: off to air")
	if(state == BOT_STATE_GOAL)
		drop_goals("getting to air")
	if(!try_tank_dispenser() && !assign_goal(new /datum/bot_goal/seek_air()) && !dig_out_for_air())
		fly_home_for_air()

/datum/bot_strategy/refill_internals/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/fill_tank_from_canister())

/datum/bot_strategy/refill_internals/is_feasible(datum/bot_brain/bot)
	return TRUE

// One step start-to-finish (insert, open valve, wait, close valve, retrieve, re-don) -
// PENDING while the transfer is still running, same idiom the tesla engine's tool-use
// steps already use for a multi-tick real interaction rather than splitting an
// inherently continuous action across several separate step types.
/// The refill: the tank in the canister, its pressure turned up and its valve opened (a beat for each), a wait while it rises, then the tank out and back on. PENDING while it fills; a timer looks again.
/datum/bot_step/fill_tank_from_canister/execute(datum/bot_brain/bot)
	var/datum/bot_goal/refill_internals/goal = bot.current_goal
	var/obj/machinery/portable_atmospherics/canister/C = goal?.target
	if(!istype(goal) || !istype(C) || QDELETED(C))
		return GOAL_STEP_FAIL
	if(!goal.tank)
		goal.tank = bot.eva_tank()
	var/obj/item/tank/internals/tank = goal.tank
	if(!istype(tank) || QDELETED(tank))
		bot_log(bot, "no internals tank to refill anymore")
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(C))
		return GOAL_STEP_FAIL // on_give_up() remembers the tank if it's still inside

	var/safe = bot.safe_to_refill_tank()
	// Out where the tank can't come off, it breathes from another tank on it while this one fills, as a player does on a ruin with no air.
	if(!safe && !goal.retrieve_only && C.holding != tank && bot.owner.internal == tank)
		var/obj/item/tank/internals/other = bot.other_tank_to_breathe(tank)
		if(other)
			bot.human_pause(other)
			other.toggle_internals(bot.owner)
			if(bot.owner.internal == other)
				bot.internals_opened_at = world.time
				goal.fill_to = goal.fill_to || bot_tank_full_kpa(tank.type)
				bot_log(bot, "switched the valve over to [other] to fill [tank]")
	if(!safe && bot.owner.internal && bot.owner.internal != tank && bot_tank_breathable(bot.owner.internal))
		safe = TRUE
	if(goal.retrieve_only || (C.holding == tank && !safe))
		if(!bot.take_back_refill_tank(C, tank))
			bot_log(bot, "[C] wouldn't give [tank] back")
			return GOAL_STEP_FAIL
		bot_log(bot, goal.retrieve_only ? "came back for [tank] and put it back on" : "took [tank] back out of [C] - somewhere unsafe to be without it")
		return goal.retrieve_only ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
	if(!safe)
		bot_log(bot, "somewhere unsafe to swap my tank now - abandoning the refill")
		return GOAL_STEP_FAIL

	// Not already sitting in the canister from an earlier PENDING cycle - go insert it.
	if(C.holding != tank)
		if(C.holding)
			bot_log(bot, "[C] already has a tank in it - can't refill from here")
			return GOAL_STEP_FAIL
		if(!bot.canister_holds_oxygen(C)) //what it held when the walk set off isn't all it holds now: a loop's gas comes and goes
			bot_log(bot, "[C] isn't oxygen in there - not filling my tank from it")
			return GOAL_STEP_FAIL
		if(bot.owner.internal == tank)
			bot.owner.internal = null //about to leave the mob's inventory anyway (life.dm nulls this the instant it does) - clear it up front rather than let a stray life tick do it
			bot.owner.update_internals_hud_icon(0)
		if(tank.loc != bot.owner)
			if(tank in bot.owner.GetAllContents())
				bot.ready_in_hand(tank) //its spare, out of the bag
			else
				bot.try_pickup_target(tank)
		if(tank.loc != bot.owner)
			bot_log(bot, "couldn't get [tank] into my hands to refill it")
			return GOAL_STEP_FAIL
		bot.use_tool_on(tank, C) //insert it the way a player does: click the canister with the tank in hand
		if(C.holding != tank)
			bot_log(bot, "[C] wouldn't accept [tank]")
			return GOAL_STEP_FAIL
		bot_log(bot, "inserted [tank] into [C] to refill it")
		goal.last_pressure = tank.air_contents.return_pressure()
		goal.last_progress_time = world.time

	// Max release pressure, not whatever it was already set to - confirmed in-game: left
	// at the canister's default (often just above standard atmospheric), the transfer was
	// so slow it never actually finished filling anything. A real player refilling their
	// own tank cranks the canister to max first for exactly this reason.
	// Two clicks on the canister's panel (its ui_act(): "pressure" max, then "valve"), each a beat after the one before. The insert, the
	// pressure and the valve were all one instant.
	if(C.release_pressure < C.can_max_release_pressure)
		bot.hand_beat()
		if(QDELETED(C) || !bot.owner.Adjacent(C))
			return GOAL_STEP_FAIL
		bot.telemetry_ui_action(C, "pressure max")
		C.release_pressure = C.can_max_release_pressure
	if(!C.valve_open)
		bot.hand_beat()
		if(QDELETED(C) || !bot.owner.Adjacent(C))
			return GOAL_STEP_FAIL
		bot.telemetry_ui_action(C, "valve")
		C.valve_open = TRUE
		C.update_icon()
		goal.last_pressure = tank.air_contents.return_pressure() //the wait for the tank to rise starts when the gas can
		goal.last_progress_time = world.time

	// Fill it up, as a player does: until it's back to full, or the canister stops pushing any more in (it only fills to
	// about its own pressure). Waiting for a fixed target the canister couldn't reach kept the bot there forever.
	var/pressure = tank.air_contents.return_pressure()
	if(pressure < (goal.fill_to || bot.internals_tank_max_pressure_seen))
		if(pressure > goal.last_pressure + 1)
			goal.last_pressure = pressure
			goal.last_progress_time = world.time
		if(world.time < goal.last_progress_time + 5 SECONDS)
			// Nothing re-runs a PENDING step on its own - this never came back, so the bot stood there forever with its
			// tank in the canister. Check again shortly, the way self_treat and the other waiting steps do.
			addtimer(CALLBACK(src, PROC_REF(continue_fill), bot, goal, C, tank), 1 SECONDS)
			return GOAL_STEP_PENDING
		bot_log(bot, "[C] stopped filling [tank] at [round(pressure)] kPa")

	if(!bot.take_back_refill_tank(C, tank))
		bot_log(bot, "[C] wouldn't give [tank] back")
		return GOAL_STEP_FAIL
	bot_log(bot, "refilled [tank] from [C] to [round(pressure)] kPa and put it back on")
	return GOAL_STEP_SUCCESS

/// Looks again at the filling a few seconds on, and ends the step once the tank is at its target or the canister's run dry. A bot that has gone off leaves the tank noted as stranded.
/datum/bot_step/fill_tank_from_canister/proc/continue_fill(datum/bot_brain/bot, datum/bot_goal/refill_internals/goal, obj/machinery/portable_atmospherics/canister/C, obj/item/tank/internals/tank)
	if(QDELETED(bot))
		return
	if(bot.state != BOT_STATE_GOAL || bot.current_goal != goal || bot.current_strategy?.steps?[bot.current_step_index] != src)
		// The goal was dropped some other way (a fight, a patrol taking over) with the tank still filling - remember it
		if(!QDELETED(C) && C.holding == tank)
			bot.stranded_refill_tank = WEAKREF(tank)
		return
	var/result = execute(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

// ============================================================
// Minding the air supply
// ============================================================
// A bot used to open its tank's valve when it suited up and never close it again. The tank the suit
// storage units hand out is a small one - about nine and a half minutes - so every suited bot collapsed
// at around 9:40 and was dead by 15:00, indoors as readily as out: helmet on, breathing from an empty
// tank in a room full of air (Bot Shift, 2026-10-04 - every engineer and atmospheric technician, every
// 30 minute run). A player keeps the valve shut inside, opens it at the airlock, watches the gauge
// while out, and turns back for a refill while there's still enough left to get home on.

/// Below this share of what the tank has held, with nowhere to refill: stop everything and get to air.
#define BOT_TANK_RUNNING_OUT 0.25
/// Below this a tank can't give lungs the oxygen they want, however pure it is.
#define BOT_TANK_DRY 16
/// A valve that was just opened stays open at least this long, so walking along a row of windows doesn't flick it on and off.
#define BOT_INTERNALS_MIN_OPEN (5 SECONDS)
/// And it's shut once the air's been fine for this long, not on the first good breath: a plasma leak's haze comes and goes in patches.
#define BOT_INTERNALS_CLEAN_FOR (15 SECONDS)
/// A tank with more than this in it (kPa at room temperature) is air of its own to go on working in a haze on: a quarter of an emergency tank.
#define BOT_OWN_AIR_KPA 250
/// How far inside the lungs' limits air has to be for the valve to shut again, or to make for it (air_trouble()): oxygen in kPa, heat in K
#define BOT_AIR_MARGIN_O2 2
#define BOT_AIR_MARGIN_TEMP 5
/// How far to look for air when the tank is running out.
#define BOT_AIR_SEARCH_RANGE 30

/datum/bot_brain
	var/next_air_check_time = 0
	/// When it next looks for a fuller tank than the low one it's breathing from (swap_from_low_tank())
	var/next_low_tank_look = 0
	/// When the bot will next break off what it's doing over a low tank - a trip that didn't work out isn't retried at once.
	var/next_air_trip_time = 0
	var/internals_opened_at = 0
	/// Since when the air it's stood in has been fine to breathe again, with the valve open (0: it isn't). emergency_internals().
	var/internals_clean_since = 0
	/// When it last put a mask on to breathe from its tank: the valve's opened a second after (emergency_internals()).
	var/internals_mask_on_at = -1000
	/// Canister -> world.time before it's worth trying again, see find_oxygen_canister().
	var/list/failed_refill_canisters
	/// The same canisters -> how many times in a row it failed (what its rest is doubled for), until a refill works
	var/list/failed_refill_streaks
	/// world.time before a refill is looked for again, after one found no canister at all (out in space, say)
	var/no_refill_canister_until = 0
	/// In good air with the tank nearly empty: no routes across space until it's refilled. Only out where the tank
	/// is all there is does a nearly empty one still get used - the way home runs through it.
	var/low_air_stay_in = FALSE

/// The tank this bot breathes from when it has to: the one whose valve is open, or else the fullest it's
/// carrying on its body, where the valve can be reached - not one buried in a bag.
/datum/bot_brain/proc/eva_tank()
	if(istype(owner.internal, /obj/item/tank/internals) && bot_tank_breathable(owner.internal))
		return owner.internal
	var/obj/item/tank/internals/best
	// The most air, not the highest gauge: a full emergency tank reads the same as a full big one and holds a twentieth of it
	for(var/obj/item/tank/internals/tank in owner)
		if(bot_tank_breathable(tank) && (!best || tank.air_contents.total_moles() > best.air_contents.total_moles()))
			best = tank
	return best

/// Air worth breathing in it: oxygen, or air. Not the plasma tank an engineer is carrying to the collectors - two of them breathed one,
/// it being the fullest tank they had on them, and went down poisoned.
/proc/bot_tank_breathable(obj/item/tank/T)
	var/datum/gas_mixture/A = T?.air_contents
	var/total = A?.total_moles()
	return total && A.moles[/datum/gas/oxygen] / total >= BOT_TANK_BREATHABLE_O2 && A.moles[/datum/gas/plasma] / total <= BOT_BREATH_PLASMA_TRACE && A.moles[/datum/gas/nitrous_oxide] / total <= BOT_BREATH_N2O_TRACE

/// Anybody at all, where they can't breathe: the mask and the emergency tank out of the survival box, valve open while they get out, and
/// shut again once they can breathe. Only the jobs that go out into space used to: officers, an assistant and a doctor suffocated in a
/// Brig whose air had gone bad, a full tank in their bags, eight of the crew in one shift.
/datum/bot_brain/proc/emergency_internals()
	swap_from_low_tank()
	var/obj/item/tank/tank = owner.internal
	if(tank)
		// Not between the bay and a shuttle full of air it can't breathe, at work in there on its tank (kit_up_for_air(), below)
		var/working = on_internals_for_work && current_goal?.on_internals
		// Shut once the air's been good for a while. A traitor's plasma canister left a thin haze over half the station, in patches: bots
		// shut the valve on each good tile and opened it on the next, and walked their emergency tanks from 1013 kPa to 400 in three
		// minutes, then stood in the plasma with nothing left (Bot Shift watch4 run1, flagged bad_air_no_tank 37 times).
		var/clean = turf_air_is_breathable(get_turf(owner), TRUE) && !in_the_flames() && !air_under_threat()
		if(!clean)
			internals_clean_since = 0
		else if(!internals_clean_since)
			internals_clean_since = world.time
		if(!bot_tank_breathable(tank) || (clean && world.time >= internals_clean_since + BOT_INTERNALS_CLEAN_FOR && world.time >= internals_opened_at + BOT_INTERNALS_MIN_OPEN && !working))
			tank.toggle_internals(owner)
			if(!owner.internal)
				bot_log(src, "breathing the room's air again - closed the valve on [tank]")
		return
	if(air_is_breathable() || owner.incapacitated())
		return
	var/obj/item/clothing/mask/mask = owner.wear_mask
	if(!istype(mask) || !(mask.clothing_flags & MASKINTERNALS))
		for(var/obj/item/clothing/mask/M in owner.GetAllContents())
			if((M.clothing_flags & MASKINTERNALS) && M != mask)
				if(wear(M, ITEM_SLOT_MASK))
					internals_mask_on_at = world.time
					bot_log(src, "can't breathe - put on [M]")
				return //the tank next time round, a second from now
		return
	tank = eva_tank()
	if(!tank)
		// The fullest, not the first one found: a miner opened the 55 kPa tank in its bag with a 607 kPa one beside it (swap_from_low_tank())
		for(var/obj/item/tank/internals/T in owner.GetAllContents())
			if(bot_tank_breathable(T) && T.air_contents.return_pressure() > BOT_TANK_DRY && (!tank || T.air_contents.return_pressure() > tank.air_contents.return_pressure()))
				tank = T
		if(!tank || !ready_in_hand(tank))
			return
		// On the belt or in a pocket, where the valve stays in reach and the hands stay free (dress_for_lavaland(), goals/mining.dm).
		for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_SUITSTORE))
			if(owner.equip_to_slot_if_possible(tank, slot, FALSE, TRUE, TRUE))
				break
	tank.toggle_internals(owner)
	if(owner.internal == tank)
		internals_opened_at = world.time
		internals_clean_since = 0
		bot_log(src, "can't breathe ([air_trouble(get_turf(owner)) || "a breath short"]) - opened the valve on [tank] ([round(tank.air_contents.return_pressure())] kPa)")

/// Breathing from a tank with plenty in it, where the air's bad only to breathe (air_kit_for() says a mask: its pressure and heat are fine,
/// and nothing's alight): a person on their tank in a plasma leak goes on with what they're doing. Bots dropped their work to "get out",
/// found the haze all over, and turned down every job in it, "somewhere I can't breathe and I'm not suited up", with the mask on and the
/// valve open (Bot Shift watch4 run1 and run10: a traitor's plasma canister, 0.05 to 0.3 kPa over half the station).
/datum/bot_brain/proc/on_own_air_in(atom/A)
	var/obj/item/tank/tank = owner.internal
	if(!tank || !bot_tank_breathable(tank) || bot_tank_room_pressure(tank) <= BOT_OWN_AIR_KPA)
		return FALSE
	var/kit = air_kit_for(A)
	// Or air that's only cold, with itself still warm (bot_cold.dm). On the tank its lungs never feel it, and the body keeps itself warm in
	// air only this cold. In Bot Shift night5 run9 the station's air went to 258 K, two under the lungs' first cold level, and bots with
	// their valves open gave up 118 trips for air in one shift.
	return kit == "mask" || (!kit && turf_air_just_cold(get_turf(A)))

/// Another tank on it (worn or held, where the valve's in reach) with air enough to breathe from while `tank` fills: the fullest. Null if none.
/datum/bot_brain/proc/other_tank_to_breathe(obj/item/tank/internals/tank)
	var/obj/item/tank/internals/best
	for(var/obj/item/tank/internals/T in owner)
		if(T != tank && bot_tank_breathable(T) && bot_tank_room_pressure(T) > BOT_OWN_AIR_KPA && (!best || bot_tank_air(T) > bot_tank_air(best)))
			best = T
	return best

/// Out on a space trip with its tank getting low. It goes over to a spare once the spare holds more or the tank's nearly dry, and it keeps
/// going only while it still has another tank on it. Down to its last tank it turns for home, stopping only at a canister it knows of close
/// by. A player doesn't go deeper into a ruin looking for air. TRUE if that's seen to it and the refill isn't needed.
/datum/bot_brain/proc/air_on_a_trip()
	var/datum/bot_goal/explore_ruin/space/trip = current_goal
	if(!istype(trip) && !istype(current_goal, /datum/bot_goal/space_return))
		return FALSE
	var/obj/item/tank/internals/breathing = owner.internal
	var/obj/item/tank/internals/other = other_tank_to_breathe(breathing)
	var/low = !istype(breathing) || bot_tank_room_pressure(breathing) < bot_tank_full_kpa(breathing.type) * BOT_TANK_LOW
	var/dry = !istype(breathing) || bot_tank_room_pressure(breathing) < bot_tank_full_kpa(breathing.type) * BOT_TANK_RUNNING_OUT
	if(low && other && (dry || bot_tank_air(other) > bot_tank_air(breathing)))
		human_pause(other)
		other.toggle_internals(owner)
		if(owner.internal == other)
			internals_opened_at = world.time
			bot_log(src, "[breathing || "no tank"] is getting low out here - switched over to [other]")
			breathing = other
			other = other_tank_to_breathe(breathing)
			low = bot_tank_room_pressure(breathing) < bot_tank_full_kpa(breathing.type) * BOT_TANK_LOW
	if(!low && other)
		return TRUE //plenty, and a spare still on it
	var/obj/machinery/portable_atmospherics/canister/C = find_oxygen_canister()
	if(C && C.z == owner.z && get_dist(owner, C) <= BOT_TRIP_CANISTER_DETOUR)
		return FALSE //one it knows of on the way
	if(istype(trip) && !trip.turned_back)
		trip.turned_back = TRUE
		bot_log(src, "down to my last tank out here - heading home")
	return TRUE

/datum/bot_brain
	/// Oxygen canisters it has seen off the station's level, on the ruins (weakref -> the tile it saw it on). find_oxygen_canister() only
	/// counts the ones out there it knows of.
	var/list/ruin_air_seen

/// An old hand (a robust player's skill and up) knows which ruins have air in them without having to look, and keeps their airlocks shut
/// behind it (shut_door_behind(), bot_items.dm).
/datum/bot_brain/proc/knows_ruin_air()
	return skill_at_least(BOT_SKILL_MID)

/// Off the station's level, the oxygen canisters in sight are noted. Called with each glance round (glance_at_items(), bot_knowledge.dm).
/datum/bot_brain/proc/note_ruin_air(range)
	var/turf/here = get_turf(owner)
	if(!here || gym_run || is_station_level(here.z) || is_mining_level(here.z))
		return
	for(var/obj/machinery/portable_atmospherics/canister/oxygen/C in view(range, owner))
		var/datum/weakref/W = WEAKREF(C)
		var/turf/T = get_turf(C)
		if(LAZYACCESS(ruin_air_seen, W) == T)
			continue
		LAZYSET(ruin_air_seen, W, T)
		bot_log(src, "noted [C] at [bot_coord(T)] ([get_area_name(T, TRUE)]) - air out here")

/// Could this bot breathe the air on T without coming to harm? Oxygen, plasma, CO2 and temperature against
/// its own lungs' limits, the ones check_breath() (lungs.dm) goes by. `margin`: well inside them (air_trouble()).
/datum/bot_brain/proc/turf_air_is_breathable(turf/open/T, margin = FALSE)
	return !air_trouble(T, margin)

/// What's wrong with the air on T for this bot's lungs, in a word or two ("oxygen 14 kPa", "cold, 250 K"), or null if nothing is. With
/// `margin`, air near a limit counts as wrong too. The valve's shut (emergency_internals()) and the air it makes for (find_breathable_turf())
/// go by the margin, and the valve's opened at the limit itself: air hovering at a limit had bots open the valve, "find air" on the tile
/// they stood on, shut it, and open it again a few seconds on, round after round (Bot Shift watch3: 14 times a minute for one officer,
/// half a station at it in run6, its tank 917 to 789 kPa in a minute of it).
/datum/bot_brain/proc/air_trouble(turf/open/T, margin = FALSE)
	if(!istype(T))
		return "no floor"
	var/datum/gas_mixture/air = T.return_air()
	var/total = air?.total_moles()
	if(!total)
		return "no air"
	var/obj/item/organ/lungs/lungs = owner.getorganslot(ORGAN_SLOT_LUNGS)
	if(!lungs)
		return "no lungs"
	var/per_mole = air.return_pressure() / total //partial pressure of a gas = its moles times this
	var/o2 = air.moles[/datum/gas/oxygen] * per_mole
	if(o2 < lungs.safe_oxygen_min + (margin ? BOT_AIR_MARGIN_O2 : 0))
		return "oxygen [round(o2, 0.1)] kPa"
	var/plasma = air.moles[/datum/gas/plasma] * per_mole
	if(lungs.safe_toxins_max && plasma > lungs.safe_toxins_max * (margin ? 0.5 : 1))
		return "plasma [round(plasma, 0.01)] kPa"
	var/co2 = air.moles[/datum/gas/carbon_dioxide] * per_mole
	if(lungs.safe_co2_max && co2 > lungs.safe_co2_max * (margin ? 0.8 : 1))
		return "CO2 [round(co2, 0.1)] kPa"
	var/bz = air.moles[/datum/gas/bz] * per_mole
	if(bz > lungs.BZ_trip_balls_min * (margin ? 0.5 : 1)) //it puts people to sleep, and Lavaland's air can be full of it
		return "BZ [round(bz, 0.01)] kPa"
	if(air.temperature <= lungs.cold_level_1_threshold + (margin ? BOT_AIR_MARGIN_TEMP : 0))
		return "cold, [round(air.temperature)] K"
	if(air.temperature >= lungs.heat_level_1_threshold - (margin ? BOT_AIR_MARGIN_TEMP : 0))
		return "hot, [round(air.temperature)] K"

/// Whether the air on its own tile can be breathed.
/datum/bot_brain/proc/air_is_breathable()
	return turf_air_is_breathable(get_turf(owner))

/// Stood in a fire, in nothing that keeps it off.
/datum/bot_brain/proc/in_the_flames()
	var/turf/open/T = owner.loc
	return istype(T) && T.active_hotspot && !bot_is_heat_immune_to(T.return_air().temperature)

/// Opens the tank's valve where the bot can't breathe - or is a step from somewhere it can't
/// (air_under_threat(), gear_up_eva.dm: a breach, a fire, space next door) - and closes it again
/// where it can. On the tank's own switch (toggle_internals(), what the HUD button calls), so it needs a
/// mask the same as a player does. A dry tank comes off whatever's going on, if there's air to breathe instead.
/datum/bot_brain/proc/manage_internals()
	swap_from_low_tank()
	if(!is_tank_refill_job() || jaunt_open())
		return //off on a jaunt with the valve shut for the station's air (jaunt_out(), bot_fighting.dm)
	var/breathable = air_is_breathable()
	var/need_tank = !breathable || air_under_threat() || (on_lavaland() && out_in_the_open()) //nobody breathes that air on purpose
	var/obj/item/tank/tank = owner.internal
	if(tank)
		var/dry = breathable && tank.air_contents.return_pressure() < BOT_TANK_DRY
		// Shut once the air's been fine for a while, not on the first good tile (emergency_internals() does the same): along a hull
		// with space beside it, or through a breached room, it was open, shut, open again every few seconds, 13 to 53 times a shift
		// for an engineer, a miner or an atmos tech, and a quarter of the tank went on it (Bot Shift fin1205b run10).
		if(need_tank)
			internals_clean_since = 0
		else if(!internals_clean_since)
			internals_clean_since = world.time
		if(!dry && (need_tank || world.time < internals_opened_at + BOT_INTERNALS_MIN_OPEN || world.time < internals_clean_since + BOT_INTERNALS_CLEAN_FOR))
			return
		tank.toggle_internals(owner)
		if(!owner.internal)
			internals_clean_since = 0 //the next time it's open starts a count of its own
			bot_log(src, "the air's fine here - closed the valve on [tank] ([round(tank.air_contents.return_pressure())] kPa left)")
			telemetry_event("internals", list("tank" = "[tank]", "on" = FALSE, "kpa" = round(tank.air_contents.return_pressure())))
		return
	if(!need_tank)
		return
	tank = eva_tank()
	if(!tank)
		// No tank worn or in hand: the survival box in the bag, as anybody else does (emergency_internals()). Only tanks on them were
		// looked at here, so an atmos tech or engineer without a suit on suffocated with the box's tank full in their bag: 16 of the 59
		// who died with no internals running in six leak shifts (leak1111b).
		if(!breathable)
			emergency_internals()
		return
	tank.toggle_internals(owner)
	if(owner.internal == tank)
		internals_opened_at = world.time
		internals_clean_since = 0
		bot_log(src, "opened the valve on [tank] and started breathing from it ([round(tank.air_contents.return_pressure())] kPa)")
		telemetry_event("internals", list("tank" = "[tank]", "on" = TRUE, "kpa" = round(tank.air_contents.return_pressure())))

/// Breathing from a tank under a third full with a much fuller one about it (in a hand, the bag, the suit's storage): that one on instead
/// (swap_to_fresh_tank()), with a look every ten seconds. A miner knocked down by the shuttle's launch lost the 607 kPa tank it was breathing
/// from out of its hand, opened the 55 kPa one in its bag on the next breath, put the big one in its suit's storage, and went on breathing
/// from the small one till it was empty. It died of it on the shuttle home (Bot Shift night4 run5, Terry Mwangi). Called with the valve's own
/// checks (manage_internals(), emergency_internals()).
/datum/bot_brain/proc/swap_from_low_tank()
	var/obj/item/tank/internals/tank = owner.internal
	if(!istype(tank) || world.time < next_low_tank_look || owner.incapacitated() || telemetry_action || world.time < mid_click_until)
		return FALSE
	next_low_tank_look = world.time + 10 SECONDS
	if(tank.air_contents.return_pressure() >= bot_tank_full_kpa(tank.type) / 3)
		return FALSE
	return swap_to_fresh_tank()

/// Down to a quarter of what this tank has held: enough to get indoors on, not to set out with.
/datum/bot_brain/proc/tank_running_out()
	var/obj/item/tank/internals/tank = eva_tank()
	if(!tank || tank != last_seen_internals_tank || !internals_tank_max_pressure_seen)
		return FALSE
	return bot_tank_room_pressure(tank) < internals_tank_max_pressure_seen * BOT_TANK_RUNNING_OUT // how full, not how warm (tank_needs_refill())

/// Under a tenth of what its tank held full
/datum/bot_brain/proc/tank_nearly_empty()
	var/obj/item/tank/internals/tank = eva_tank()
	if(!tank || tank != last_seen_internals_tank || !internals_tank_max_pressure_seen)
		return FALSE
	return bot_tank_room_pressure(tank) < internals_tank_max_pressure_seen * 0.1

/// Once a second, whatever else the bot is doing (process(), bot_brain.dm): the valve, and the gauge.
/// Breathing from a tank that's under half gone, it breaks off for a refill - pausing the goal in hand
/// the way a fetch for a tool does, to come back to. Under a quarter with nowhere to refill, nothing
/// else matters: it drops everything and makes for the nearest air.
/// The tank it's breathing from in a hand, and a suit on now whose storage takes it: in there. A miner fetched a big tank before suiting up,
/// carried it down to Lavaland in a hand, and lost it in a fight with a goliath (Bot Shift n1214c run5, Terry Mwangi).
/datum/bot_brain/proc/tank_into_suit()
	var/obj/item/tank/internals/T = owner.internal
	if(!istype(T) || !owner.is_holding(T) || !owner.wear_suit || !is_type_in_list(T, owner.wear_suit.allowed) || owner.incapacitated())
		return FALSE
	var/obj/item/stored = owner.s_store
	if(istype(stored, /obj/item/tank))
		return FALSE
	if(stored)
		if(!owner.temporarilyRemoveItemFromInventory(stored))
			return FALSE
		owner.put_in_hands(stored)
		stow_item(stored)
		if(owner.s_store)
			return FALSE
	if(!owner.equip_to_slot_if_possible(T, ITEM_SLOT_SUITSTORE, FALSE, TRUE, TRUE))
		return FALSE
	if(owner.internal != T)
		T.toggle_internals(owner)
	bot_log(src, "put [T] in my [owner.wear_suit.name]'s storage")
	return TRUE

/datum/bot_brain/proc/mind_air_supply()
	mind_air_kit()
	tank_into_suit()
	if(!is_tank_refill_job())
		emergency_internals()
		get_out_of_bad_air()
		fresh_tank_when_cut_off()
		return
	manage_internals()
	// No valve open and nothing it can breathe: out to air, and with none to get to a fresh tank, as anybody else does. With the station's
	// air gone an atmos tech who'd lost its tank in a fight walked on through Atmospherics gasping, and the closets' tanks never came into it
	// (Bot Shift n1213e run6, Shay Okonkwo).
	if(!owner.internal && !op_team && !air_is_breathable())
		get_out_of_bad_air()
		fresh_tank_when_cut_off()
	if(op_team)
		return //goals/nuke_ops.dm: the valve, and that's all. There's nowhere for an operative to refill, and taking the tank out of the suit's storage to try turns off the suit's jetpack
	if(gym_scripted)
		return //a Bot Gym bot minds its valve, but only runs the errands its scenario gives it
	if(in_the_flames()) //a tank does nothing for that: an atmos tech worked on through a burning kitchen until it died
		get_out_of_bad_air()
		return
	var/low = tank_needs_refill() //also keeps track of what this tank holds when full
	low_air_stay_in = !owner.internal && tank_running_out()
	if(!owner.internal || !low)
		return //breathing the room's air, or plenty left
	if(world.time < next_air_trip_time || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return
	if(istype(current_goal, /datum/bot_goal/refill_internals) || istype(current_goal, /datum/bot_goal/seek_air))
		return //already on its way
	// Not off a shuttle it has just sent, even with the tank nearly gone (riding_sent_shuttle(), goals/mining.dm). The ride is short and
	// there's air at both docks.
	if(riding_sent_shuttle())
		return
	// Not off the mining shuttle or out of the Ripley for it: a miner's refills are at the outpost (goals/mining_mech.dm), and one that broke
	// off its ride down for a canister in Engineering lost the ride with it and stopped going down at all (Bot Shift, 2026-11-12)
	if(!tank_running_out() && (istype(current_goal, /datum/bot_goal/ride_mining_shuttle) || istype(current_goal, /datum/bot_goal/mech_errand) || istype(current_goal, /datum/bot_goal/take_mech_down)))
		return
	// Nor with its ore box in tow (goals/mining_ore_box.dm). A miner went for a fresh tank at the outpost's rack pulling the box, took it into
	// the EVA room after it, and the box shut it in a corner there for almost five minutes (Bot Shift orebox4 run8, Kit Brannigan).
	if(!tank_running_out() && istype(owner.pulling, /obj/structure/ore_box))
		return
	// Nor off getting away from something, in out of a storm, or digging off through the rock, for a tank that's only half gone: away first.
	// Miners a watcher had hurt broke off their run for a canister fifty tiles off with the watcher still at them, three times in Bot Shift
	// batch storm_after_1 (Corey Ishikawa and Sam Delacroix killed by it, Elliot Mbeki burned walking on into an ash storm).
	if(!tank_running_out() && (istype(current_goal, /datum/bot_goal/run_from) || istype(current_goal, /datum/bot_goal/shelter_from_storm) || istype(current_goal, /datum/bot_goal/trek_to)))
		return
	// Nor out of a boss fight with the boss close: a hunter broke off from the hierophant for a canister at 502 kPa, walked through its
	// blasts, dropped its accelerator screaming and came back to the fight with nothing to shoot (Bot Shift mfboss1 run10, Parker Osei)
	// Not at a quarter either, only nearly empty: a quarter of a tank is minutes, and a hunter that left the hierophant at 247 kPa to find
	// air walked into its vortex walls and died there (Bot Shift, 2026-12-12)
	var/datum/bot_goal/megafauna_hunt/hunt = current_goal
	if(!tank_nearly_empty() && istype(hunt) && !QDELETED(hunt.boss) && hunt.boss.stat != DEAD && get_dist(owner, hunt.boss) <= 12)
		return
	if(telemetry_action || world.time < mid_click_until)
		return //mid-click on something - a second from now will do
	next_air_trip_time = world.time + 10 SECONDS
	if(air_on_a_trip())
		return
	var/obj/item/tank/tank = owner.internal
	var/left = round(tank.air_contents.return_pressure())
	// A dispenser's full tank, a few rooms off at most, before a canister (goals/tank_dispenser.dm): a swap at the rack, not a wait at the valve
	if(try_tank_dispenser(TRUE))
		bot_log(src, "[tank] is down to [left] kPa out here - a fresh one from the dispenser")
		return
	if(world.time >= no_refill_canister_until && suspend_goal_for(new /datum/bot_goal/refill_internals()))
		bot_log(src, "[tank] is down to [left] kPa out here - going to refill it")
		return
	// No canister it can get to: a fresh tank from a rack or a locker instead (the maintenance racks on Hippie Station have emergency
	// tanks), once in three minutes, and swapped for the one that's running down (swap_to_fresh_tank())
	if(world.time >= next_spare_tank_try)
		next_spare_tank_try = world.time + 3 MINUTES
		var/datum/bot_goal/acquire_item_type/breathing_tank/spare = new
		spare.lawful = TRUE
		spare.big_ok = can_wear_big_tank()
		if(suspend_goal_for(spare))
			bot_log(src, "[tank] is down to [left] kPa and no canister to refill it at - going for a fresh tank")
			return
	if(!tank_running_out())
		return
	// Already on its way to air. A janitor flying home from a ruin had the trip dropped and started again every second until the tank
	// was empty (Bot Shift n1213c run9, Ray Dubois).
	if(istype(current_goal, /datum/bot_goal/seek_air) || istype(current_goal, /datum/bot_goal/trek_to) || (istype(current_goal, /datum/bot_goal/travel_to) && current_goal.never_rests))
		return
	bot_log(src, "[tank] is down to [left] kPa and there's nowhere to refill it - dropping everything to get to air")
	stop_pursuit()
	state_before_combat = null
	current_goal = null
	current_strategy = null
	current_step_index = 0
	suspended_goal = null
	suspended_strategy = null
	suspended_step_index = 0
	state = BOT_STATE_WANDER
	if(!assign_goal(new /datum/bot_goal/refill_internals()) && !assign_goal(new /datum/bot_goal/seek_air()) && !dig_out_for_air())
		fly_home_for_air()

/// No way to air by any path it knows, and the tank nearly gone: on Lavaland, dug back to the outpost through the rock, or to the nearest
/// air there is (goals/megafauna.dm trek_to), the way a miner tunnels home. A miner out of its Ripley six tiles from the base had "no path"
/// to it, wandered with no goal for the ten minutes its tank had left and suffocated (lavagen_new2 run1, Vic Sorrento); 9 of 14 miner
/// deaths in that batch were empty tanks.
/datum/bot_brain
	var/next_overland_try = 0

/// On Lavaland with the air gone and no way back: tunnels overland (trek_to) rather than wait to suffocate. At most once a minute.
/datum/bot_brain/proc/dig_out_for_air()
	if((!on_lavaland() && !gym_run) || istype(current_goal, /datum/bot_goal/trek_to) || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return FALSE
	if(world.time < next_overland_try)
		return FALSE //a minute between: it was asked 606 times in 12 shifts, half of them given up at once (storm_after)
	next_overland_try = world.time + 1 MINUTES
	var/obj/docking_port/stationary/dock = bot_mining_dock(owner.z)
	var/turf/to_air = dock ? bot_outpost_floor(dock) : find_breathable_turf()
	if(!to_air || get_dist(owner, to_air) <= 1)
		return FALSE
	var/datum/bot_goal/trek_to/dig = new(to_air)
	dig.never_rests = TRUE
	if(!assign_goal(dig))
		return FALSE
	bot_log(src, "no way back by any path: over the rock to [dock ? "the outpost" : "air"] at [bot_coord(to_air)]")
	bot_tally("dug home for air")
	return TRUE

/// Out on a level of space ruins with the air running out and none there: back across space to the station. An engineer's trip to a
/// ruin was dropped for a fight with a pirate, and it waited there with no goal, a jetpack on its back, until its tank was empty (Bot Shift
/// n1213b run7, Robin Castellanos). At most once a minute, like dig_out_for_air().
/datum/bot_brain/proc/fly_home_for_air()
	var/turf/here = get_turf(owner)
	if(!here || is_station_level(here.z) || on_lavaland() || istype(current_goal, /datum/bot_goal/travel_to) || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return FALSE
	if(world.time < next_overland_try || !can_path_through_space())
		return FALSE
	next_overland_try = world.time + 1 MINUTES
	var/list/station_levels = SSmapping.levels_by_trait(ZTRAIT_STATION)
	if(!length(station_levels))
		return FALSE
	var/turf/home = locate(world.maxx / 2, world.maxy / 2, station_levels[1])
	var/datum/bot_goal/travel_to/trip = new(home, "flying home for air")
	trip.level_only = TRUE
	trip.never_rests = TRUE
	if(!assign_goal(trip))
		return FALSE
	bot_log(src, "no air out here: flying home to the station")
	bot_tally("flew home for air")
	return TRUE

/// Under the outpost's roof by the dock: the console that calls the shuttle, not the dock itself. The dock's tile is the shuttle's floor while
/// it's in, and a miner on the long way home walked on to it as it left (Bot Shift batch hood_sweep5 run3, Quinn Larsen).
/proc/bot_outpost_floor(obj/docking_port/stationary/dock)
	for(var/obj/machinery/computer/shuttle/mining/C as anything in bot_instances_of(/obj/machinery/computer/shuttle/mining))
		if(!QDELETED(C) && C.z == dock.z && get_dist(C, dock) <= 15 && !bot_aboard_mining_shuttle(C))
			return get_turf(C)
	return get_turf(dock)

/// Air it set off for and found no way to -> until when it looks elsewhere (note_air_unreachable()). Keyed by the room, but the tile in
/// maintenance, in the room it stands in, and in a Bot Gym arena (one room): a room behind a window or a weld is all out of reach, one
/// tile of a long hall is not. A Security Officer in a cold, thin-aired pocket of the Experimentation Lab set off for the same floor tile
/// behind a window 88 times in 33 minutes (Bot Shift fin1205c run12, Jamie Novak), the nearest by the tape measure every time.
/datum/bot_brain
	var/list/air_unreachable
	/// The same places -> how long that rest was (the next is twice as long if it fails again soon after)
	var/list/air_unreachable_rest
	/// Trips for air that came to nothing in a row, with no air reached in between: the wait before the next one grows with them
	var/air_give_ups = 0

/datum/bot_brain/proc/air_fail_key(turf/T)
	if(gym_run || istype(T.loc, /area/maintenance) || T.loc == get_area(owner))
		return T
	return T.loc

/// The trip for air to T came to nothing (seek_air gave up): that room's let be for a minute, two if it fails again soon after, up to eight.
/datum/bot_brain/proc/note_air_unreachable(turf/T)
	if(!T)
		return
	var/list/stale = air_unreachable ? air_unreachable.Copy() : null
	for(var/old_key in stale) //the stale ones go
		if(air_unreachable[old_key] < world.time)
			LAZYREMOVE(air_unreachable, old_key)
			LAZYREMOVE(air_unreachable_rest, old_key)
	var/key = air_fail_key(T)
	var/rest = 1 MINUTES
	var/last_until = LAZYACCESS(air_unreachable, key)
	if(last_until)
		rest = min((LAZYACCESS(air_unreachable_rest, key) || 1 MINUTES) * 2, 8 MINUTES)
	LAZYSET(air_unreachable, key, world.time + rest)
	LAZYSET(air_unreachable_rest, key, rest)

/// How long to wait before another trip for air, after that many that came to nothing: twenty seconds, doubling to three minutes.
/datum/bot_brain/proc/air_retry_wait()
	return min(20 SECONDS * (2 ** clamp(air_give_ups - 1, 0, 4)), 3 MINUTES)

/// The nearest floor with air on it that the bot could stand on, that it hasn't lately found no way to (note_air_unreachable()).
/datum/bot_brain/proc/find_breathable_turf()
	var/turf/here = get_turf(owner)
	var/turf/best
	var/best_dist
	// Shut in or cut off (is_shut_in(), measure_stroll_pocket()), only the floor it can get to. The nearest air was past the cut each time,
	// tile after tile of the same hallway (Bot Shift gait1209 run1, Corey Ishikawa: 127 trips for air given up in two minutes).
	var/list/pocket
	if(shut_in_result && shut_in_region?[here])
		pocket = shut_in_region
	else if(stroll_pocket && world.time < stroll_pocket_until && stroll_pocket[here])
		pocket = stroll_pocket
	for(var/turf/open/floor/T in RANGE_TURFS(BOT_AIR_SEARCH_RANGE, here))
		var/dist = get_dist(here, T)
		if(best && dist >= best_dist)
			continue
		if(pocket && !pocket[T])
			continue
		if(air_unreachable && LAZYACCESS(air_unreachable, air_fail_key(T)) > world.time)
			continue
		if(T.active_hotspot || !turf_air_is_breathable(T, TRUE) || is_blocked_turf(T, TRUE))
			continue
		if(istype(T.loc, /area/ai_monitored/turret_protected)) //good air, and stunned on the spot for the rest of the round
			continue
		best = T
		best_dist = dist
	return best

/// Nowhere to refill and the tank nearly gone: get to air, where manage_internals() shuts the valve and
/// can_path_through_space() (gear_up_eva.dm) won't plan a way back out on what's left.
/datum/bot_goal/seek_air

/// Anybody at all: stood somewhere it can't breathe with no suit on, it drops everything and makes for air. This used to
/// be for engineers only. An assistant who strolled out onto a platform in the vacuum stopped to look through a crate
/// there, and was still looking when it died.
/datum/bot_brain/proc/get_out_of_bad_air()
	if(gym_scripted || world.time < next_air_trip_time || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return
	if(istype(current_goal, /datum/bot_goal/seek_air) || istype(current_goal, /datum/bot_goal/evacuate))
		return
	// Nor the ride out by the disposal bin (goals/disposals.dm): as often as not the way out of a room with no air. A bot shut in with the
	// air gone dropped it 1.9 s into its climb into the bin, found no way to air, and died there (3 of the night's full gyms, night 2026-12-06).
	if(istype(current_goal, /datum/bot_goal/flush_self))
		return
	// Nor the walk to a fresh tank when there's no air to get to (fresh_tank_when_cut_off()). It goes through the bad air on purpose.
	if(istype(current_goal, /datum/bot_goal/acquire_item_type/breathing_tank) && current_goal.braves_bad_air)
		return
	// A hijacker in its fire suit on its tank, in the fire it set on the shuttle (goals/hijack_plasma.dm): that's where it means to be. In
	// batch hj5 seven had the canister aboard and every one dropped the fire for "can't breathe here" as the plasma came out.
	if(hijack_kitted && bot_aboard_shuttle(owner))
		if(!owner.internal)
			internals_on_for_work() //its tank open again: the reflex above shut it while the cabin's air was still good (batch hj6)
		return
	if(!in_the_flames() && (turf_air_is_breathable(get_turf(owner)) || is_space_protected_without_boots() || working_on_internals_at(get_turf(owner)) || on_own_air_in(get_turf(owner))))
		return
	// Its wormhole's open beside it: that's the way out. A hunter in the drake's flames set its jaunter off, dropped the hunt for the air
	// a moment later, and the drake killed it beside the wormhole (Bot Shift batch real_b97_drake run3, Ash Kowalski).
	if(jaunt_open())
		return
	// The mask's just gone on, and the valve's next: not off at a run in between, in air that wants no more than the mask or is only cold.
	// In cold air the bot put its mask on and left in the same tick (full gym, night 2026-12-10).
	var/turf/here = get_turf(owner)
	var/kit_here = air_kit_for(here)
	if(world.time < internals_mask_on_at + 3 SECONDS && (kit_here == "mask" || (!kit_here && turf_air_just_cold(here))))
		return
	next_air_trip_time = world.time + 3 SECONDS //a fire spreads faster than the ten this used to wait
	bad_air_area = get_area(owner)
	LAZYSET(bad_air_areas, bad_air_area, world.time + 3 MINUTES)
	if(state == BOT_STATE_GOAL)
		drop_goals("can't breathe here")
	if(state == BOT_STATE_WANDER)
		bot_log(src, "can't breathe here ([air_trouble(get_turf(owner)) || "on fire"]) - getting out")
		stop_pursuit()
		if(!assign_goal(new /datum/bot_goal/seek_air()) && !find_breathable_turf())
			air_give_ups++
			next_air_trip_time = world.time + (in_the_flames() ? 10 SECONDS : air_retry_wait()) //nowhere to go: not a scan of the whole neighbourhood every three seconds

/datum/bot_brain
	/// The room it last couldn't breathe in.
	var/area/bad_air_area
	/// Rooms it's had to get out of for want of air -> until when it keeps out of them.
	var/list/bad_air_areas

/// Whether this route goes through a room it's had to get out of for want of air in the last few minutes. Not the one it's in (it has to
/// get out through it), not on its way to air or off the station, in a fight or an arrest, on a job that goes into bad air, or with a suit
/// on. An officer out of a breached Brig Desk was sent straight back through it by every errand and stroll it picked, 263 times in a
/// shift: getting out of a room was never the same as keeping out of it.
/datum/bot_brain/proc/path_crosses_bad_air(list/path)
	if(!length(bad_air_areas) || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST || current_goal?.braves_bad_air || (on_internals_for_work && current_goal?.on_internals) \
		|| istype(current_goal, /datum/bot_goal/seek_air) || istype(current_goal, /datum/bot_goal/evacuate) || is_eva_ready())
		return FALSE
	var/area/here = get_area(owner)
	// A cold room it got out of chilled is fine again once it's warmed up (bot_cold.dm). A cook in and out of MetaStation's cold room for
	// a recipe got cold through and got out, and for three minutes after every way into the kitchen went through it. Four dishes in a row
	// were given up (Bot Shift night4 run2, Drew Halvorsen).
	var/warm = owner.bodytemperature >= BODYTEMP_COLD_DAMAGE_LIMIT + 10
	// With a mask and a good tank on it, air that only wants the mask is fine to walk through. After a plasma fire left a thin haze round
	// the bar, an assistant with a full emergency tank found every vending machine on the station "through somewhere it couldn't breathe"
	// and gave up on lunch six times running (Bot Shift n1213a run6, Emery Haldane).
	var/own_air = has_own_air()
	for(var/turf/T as anything in path)
		if(T.loc != here && LAZYACCESS(bad_air_areas, T.loc) > world.time && !(warm && turf_air_just_cold(T)))
			if(own_air && air_kit_for(T) != "suit" && air_kit_for(T) != "fire")
				continue
			return TRUE
	return FALSE

/// A mask and a breathable tank about it with plenty left in (BOT_OWN_AIR_KPA), valve open or not
/datum/bot_brain/proc/has_own_air()
	if(!internals_mask())
		return FALSE
	for(var/obj/item/tank/internals/T in owner.GetAllContents())
		if(bot_tank_breathable(T) && bot_tank_room_pressure(T) > BOT_OWN_AIR_KPA)
			return TRUE
	return FALSE

/// No way out of the bad air at all (shut in, or an island of floor in the vacuum): a little while before it tries again, on internals
/// if it has them, while what it does when shut in (bot_requests.dm, goals/disposals.dm) gets its turn. A Head of Security shut in a
/// Chemistry with no air set off for the nearest air and gave up at the end of the route search 268 times in eighteen minutes.
/// The air it set off for is let be for a while, and it goes for the next nearest at once if there is one, where it used to wait twenty
/// seconds and pick the same floor again.
/datum/bot_goal/seek_air/on_give_up(datum/bot_brain/bot)
	bot.note_air_unreachable(get_turf(target))
	bot.air_give_ups++
	bot.measure_stroll_pocket() //shut in or cut off, the next look for air keeps to where it can get (find_breathable_turf())
	var/other_air = bot.find_breathable_turf()
	if(other_air)
		bot.next_air_trip_time = world.time + 3 SECONDS
	else
		bot.next_air_trip_time = world.time + (bot.in_the_flames() ? 10 SECONDS : bot.air_retry_wait())
		bot_log(bot, "no way to any air I know of - staying put a while")

/// Out of it: that room's off its strolls for a few minutes, and it gets its breath back before going anywhere. An officer got out
/// of a breached Brig Desk, picked somewhere to wander to on the far side of it and walked straight back in, 263 times in a shift.
/datum/bot_goal/seek_air/on_success(datum/bot_brain/bot)
	bot.air_give_ups = 0
	if(bot.bad_air_area && bot.bad_air_area != get_area(bot.owner))
		LAZYSET(bot.failed_areas, bot.bad_air_area, world.time + 3 MINUTES)
	for(var/area/A as anything in bot.bad_air_areas) //the stale ones go
		if(bot.bad_air_areas[A] < world.time)
			LAZYREMOVE(bot.bad_air_areas, A)
	bot.next_wander_time = max(bot.next_wander_time, world.time + rand(20 SECONDS, 40 SECONDS))

/datum/bot_goal/seek_air/resolve_target(datum/bot_brain/bot)
	target = bot.find_breathable_turf()

/datum/bot_goal/seek_air/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/seek_air())

/datum/bot_strategy/seek_air/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/step_into_air())

/// On to the tile with air, not beside it: a walk to a tile ends next to it, and a bot one tile short of the air "found air", stood on in
/// the bad, was told it couldn't breathe and went to find air again, 13 times in a row (tools/bot_gym/hollow_goals.py, 2026-11-22).
/datum/bot_step/step_into_air/execute(datum/bot_brain/bot)
	var/turf/T = get_turf(bot.current_goal?.target)
	var/turf/here = get_turf(bot.owner)
	if(!T || !here)
		return GOAL_STEP_FAIL
	if(here != T && get_dist(here, T) <= 1)
		bot.owner.Move(T, get_dir(here, T))
		here = get_turf(bot.owner)
	return bot.turf_air_is_breathable(here) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_strategy/seek_air/is_feasible(datum/bot_brain/bot)
	return TRUE

// ============================================================
// Work in air it can't breathe
// ============================================================
// The user's ruling (2026-11-12): Cargo goes in for a crate on internals, and in a fire suit as well if the air's hot, rather than open
// the loading doors to let the bay's air in. A mask and a tank are the breath and only that: thin air or a vacuum wants a pressure suit,
// and air hot enough to burn wants a fire suit and helmet. A goal that goes in this way has on_internals set (bot_goals.dm), and puts the
// kit on before it sets off (/datum/bot_step/kit_up_for_air, below). The kit comes off again once the bot's back in air it can breathe
// with the work in there done.

/// How long the kit stays on once the work in that air is done: the next crate is as often as not in the same air.
#define BOT_AIR_KIT_LINGER (5 SECONDS)

/datum/bot_brain
	/// Weakrefs to what kit_up_for_air() put on, to come off again after (take_off_air_kit())
	var/list/air_kit_on
	/// What it had on in the suit and head slots before it first kitted up for this work. Kept here, not on the step: the fetch for a
	/// helmet can end in a fresh kit_up_for_air step, and a helmet picked up goes straight on an empty head (stow_item()), so the fresh
	/// step saw it as worn before and it was never taken off (gym "a crate in air hot enough to burn", 3 of 3).
	var/list/air_kit_worn_before
	/// The goal that list was taken for (a weakref): a new piece of work takes it afresh
	var/datum/weakref/air_kit_worn_for
	/// Breathing from its tank for work in air it can't breathe: the valve stays open between there and the bay
	var/on_internals_for_work = FALSE
	/// When it was last at that work
	var/air_kit_used_at = 0
	/// take_off_air_kit() is at it: the pieces come off one at a time, a beat apart
	var/air_kit_coming_off = FALSE
	/// No fire suit or helmet to be had when it last looked: hot air is left alone till then (can_kit_up_for())
	var/no_fire_kit_until = 0

/// What working at A takes if its air can't be breathed: "mask" (a mask and a tank: the air's pressure and heat do a body no harm, only
/// the breath does), "fire" (those, and a fire suit and helmet: air hot enough to burn, with no flames in it) or "suit" (a space suit: too
/// thin or too thick for a body, flames, or cold). Null where it can breathe.
/datum/bot_brain/proc/air_kit_for(atom/A)
	if(!in_bad_air(A))
		return null
	var/turf/open/T = get_turf(A)
	if(!istype(T))
		return "suit" //a fitting on a wall, with no air beside it that it could breathe
	var/datum/gas_mixture/air = T.return_air()
	var/pressure = air ? air.return_pressure() : 0
	if(T.active_hotspot || pressure < WARNING_LOW_PRESSURE || pressure > WARNING_HIGH_PRESSURE || air.temperature < BODYTEMP_COLD_DAMAGE_LIMIT)
		return "suit"
	return air.temperature > BODYTEMP_HEAT_DAMAGE_LIMIT ? "fire" : "mask"

/// The temperature of the air at A
/datum/bot_brain/proc/air_temperature_at(atom/A)
	var/turf/open/T = get_turf(A)
	if(!istype(T))
		return 0
	var/datum/gas_mixture/air = T.return_air()
	return air ? air.temperature : 0

/// A mask a tank can be breathed through, worn or carried
/datum/bot_brain/proc/internals_mask()
	var/obj/item/clothing/mask/worn = owner.wear_mask
	if(istype(worn) && (worn.clothing_flags & MASKINTERNALS))
		return worn
	for(var/obj/item/clothing/mask/M in owner.GetAllContents())
		if(M != worn && (M.clothing_flags & MASKINTERNALS))
			return M
	return null

/// A tank of something worth breathing with air left in it, worn or carried: the one it's breathing from first
/datum/bot_brain/proc/internals_tank()
	var/obj/item/tank/internals/tank = eva_tank()
	if(tank && tank.air_contents.return_pressure() > BOT_TANK_DRY)
		return tank
	for(var/obj/item/tank/internals/T in owner.GetAllContents())
		if(bot_tank_breathable(T) && T.air_contents.return_pressure() > BOT_TANK_DRY)
			return T
	return null

/// Something for the head, worn or carried, that keeps off heat this hot: a firefighter's helmet
/datum/bot_brain/proc/fire_helmet_carried(temperature)
	for(var/obj/item/clothing/head/hat in owner.GetAllContents())
		if((hat.heat_protection & HEAD) && hat.max_heat_protection_temperature >= temperature)
			return hat
	return null

/// Dressed so heat this hot doesn't reach the body: a fire suit and helmet, or the like, covering it all (get_heat_protection(), life.dm).
/// Not bot_is_heat_immune_to() (goals/respond_to_fire.dm), which asks for 1: the game adds the parts' shares up in 32-bit floats, and the
/// whole body comes to 0.9999999. A cargo technician in the fire closet's suit and helmet was told they didn't keep off 800 K, and gave
/// the crate up. The 1e-7 left over is nothing to a body: life.dm warms it by (1 - protection) of the difference.
/datum/bot_brain/proc/kept_from_heat(temperature)
	return owner.get_heat_protection(temperature) >= 0.99

/// Whether it can go to work at A as it is, or with what's on it or to be fetched (kit_up_for_air()): anywhere it can breathe; on a mask and
/// a tank where they're all the air wants; for hot air with a fire suit and helmet as well, worn or to be fetched. Suited up for space,
/// anywhere, as assign_goal() has it.
/datum/bot_brain/proc/can_kit_up_for(atom/A)
	var/kit = air_kit_for(A)
	if(!kit || is_eva_ready())
		return TRUE
	if(kit == "suit" || !internals_mask() || !internals_tank())
		return FALSE
	return kit == "mask" || kept_from_heat(air_temperature_at(A)) || world.time >= no_fire_kit_until

/// At work in the air on T on its tank, dressed for that air (kit_up_for_air()): nothing it has to get out of (get_out_of_bad_air()), nor a
/// door it won't go through (/obj/machinery/door/airlock/external/CanAStarPass(), bot_doors.dm).
/datum/bot_brain/proc/working_on_internals_at(turf/T)
	if(!isopenturf(T) || !on_internals_for_work || !current_goal?.on_internals)
		return FALSE
	var/obj/item/tank/tank = owner.internal
	if(!tank || !bot_tank_breathable(tank) || tank.air_contents.return_pressure() <= BOT_TANK_DRY)
		return FALSE
	var/kit = air_kit_for(T)
	if(!kit || kit == "mask")
		return TRUE
	return kit == "fire" && kept_from_heat(air_temperature_at(T))

/// The mask on and the tank's valve open, for work in air it can't breathe: the mask out of the box and on, the tank where its valve can be
/// reached (as emergency_internals() does it). TRUE once it's breathing from the tank.
/datum/bot_brain/proc/internals_on_for_work()
	var/obj/item/clothing/mask/mask = internals_mask()
	var/obj/item/tank/internals/tank = internals_tank()
	if(!mask || !tank)
		return FALSE
	if(owner.wear_mask != mask)
		if(!wear(mask, ITEM_SLOT_MASK))
			return FALSE
		LAZYINITLIST(air_kit_on)
		air_kit_on |= WEAKREF(mask)
	if(owner.internal != tank)
		if(tank.loc != owner)
			if(!ready_in_hand(tank))
				return FALSE
			for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_SUITSTORE))
				if(owner.equip_to_slot_if_possible(tank, slot, FALSE, TRUE, TRUE))
					break
		tank.toggle_internals(owner)
		if(owner.internal != tank)
			return FALSE
		internals_opened_at = world.time
		bot_log(src, "opened the valve on [tank] to work in air I can't breathe ([round(tank.air_contents.return_pressure())] kPa)")
	on_internals_for_work = TRUE
	air_kit_used_at = world.time
	return TRUE

/// Back in air it can breathe with the work done: the valve shut, the mask back in the bag, and a fire suit and helmet off, the suit left
/// where it stands (it won't go in a bag), as a player takes them off once they're back inside. Each is an input of its own, a beat
/// (hand_beat()) after the one before: the mask, the helmet, the suit's tank and the suit used to come off in one instant. SLEEPS, so it's
/// started with INVOKE_ASYNC by mind_air_kit(); air_kit_coming_off keeps a second one from starting while it's at it.
/datum/bot_brain/proc/take_off_air_kit()
	if(air_kit_coming_off)
		return
	air_kit_coming_off = TRUE
	var/obj/item/tank/tank = owner.internal
	if(tank && on_internals_for_work)
		tank.toggle_internals(owner)
		if(!owner.internal)
			bot_log(src, "back in air I can breathe - closed the valve on [tank]")
	on_internals_for_work = FALSE
	var/list/to_take_off = air_kit_on?.Copy()
	air_kit_on = null
	air_kit_worn_before = null
	air_kit_worn_for = null
	for(var/datum/weakref/W as anything in to_take_off)
		var/obj/item/I = W.resolve()
		if(!I || I.loc != owner || (I in owner.held_items))
			continue
		hand_beat()
		if(QDELETED(owner) || QDELETED(I) || I.loc != owner || owner.incapacitated())
			break
		if(I == owner.wear_suit && owner.s_store) //the tank in its storage would go on the floor with it
			swap_out_worn(owner.s_store, null)
			hand_beat()
			if(QDELETED(owner) || QDELETED(I) || I.loc != owner)
				break
		swap_out_worn(I, null)
		bot_log(src, "took off [I]")
	air_kit_coming_off = FALSE

/// Once a second (mind_air_supply()), and whenever the cargo round looks (goals/cargo.dm): the kit off again once the work in that air is
/// done and it's in air it can breathe.
/datum/bot_brain/proc/mind_air_kit()
	if(!on_internals_for_work && !LAZYLEN(air_kit_on))
		return
	if(current_goal?.on_internals || suspended_goal?.on_internals)
		air_kit_used_at = world.time
		return
	if(world.time < air_kit_used_at + BOT_AIR_KIT_LINGER || owner.incapacitated() || !air_is_breathable() || air_kit_coming_off)
		return
	INVOKE_ASYNC(src, PROC_REF(take_off_air_kit)) //it pauses between each piece, as a person does: process() can't wait on it

/// Kitted out for the air the work is in before setting off into it (air_kit_for()), if it can't be breathed: for hot air a fire suit and a
/// helmet first, from the nearest fire closet if it has none, then the mask out of the box and on and the tank's valve open. A cargo
/// technician whose supply shuttle came in with air in it nobody could breathe opened the bay's loading doors on it, radioed Engineering,
/// and left the crate aboard to the end of the shift, an emergency tank in its bag (bugs1112b run5: Science's silver).
/datum/bot_step/kit_up_for_air
	/// Where the work is, if not the goal's target (an empty crate going back aboard: where it's to be left)
	var/atom/work_at
	/// It's been for a fire suit, and for a helmet, on this try: no second walk for what wasn't to be had
	var/fetched_suit = FALSE
	var/fetched_helmet = FALSE
	/// What it had on in the suit and head slots when this step first ran: anything else on there after was put on for the heat
	var/list/worn_before

/// Dresses for the air at the work (air_kit_for()): a space suit it has on, or a fire suit and helmet fetched for hot air, then the mask on and the tank's valve open.
/datum/bot_step/kit_up_for_air/execute(datum/bot_brain/bot)
	var/atom/A = work_at || bot.current_goal?.target
	if(!A || QDELETED(A))
		return GOAL_STEP_FAIL
	var/kit = bot.air_kit_for(A)
	if(!kit)
		return GOAL_STEP_SUCCESS
	var/mob/living/carbon/human/H = bot.owner
	if(isnull(bot.air_kit_worn_before) || bot.air_kit_worn_for?.resolve() != bot.current_goal)
		bot.air_kit_worn_before = list(H.wear_suit, H.head)
		bot.air_kit_worn_for = WEAKREF(bot.current_goal)
	worn_before = bot.air_kit_worn_before
	if(bot.is_eva_ready())
		bot.internals_on_for_work() //at the threshold, not a breath of it first
		bot_log(bot, "kitted out for the air at [A]: a space suit and internals")
		return GOAL_STEP_SUCCESS
	if(kit == "suit")
		bot_log(bot, "[A] is in air nobody goes into without a space suit")
		return GOAL_STEP_FAIL
	if(kit == "fire")
		var/temperature = bot.air_temperature_at(A)
		if(!bot.kept_from_heat(temperature))
			if(world.time < bot.no_fire_kit_until)
				return GOAL_STEP_FAIL
			if(!istype(H.wear_suit, /obj/item/clothing/suit/fire))
				var/obj/item/clothing/suit/fire/suit = locate(/obj/item/clothing/suit/fire) in H.GetAllContents()
				if(!suit)
					return fetch_fire_kit(bot, /obj/item/clothing/suit/fire, A)
				if(!bot.wear(suit, ITEM_SLOT_OCLOTHING))
					return GOAL_STEP_FAIL
			note_put_on(bot, H.wear_suit)
			var/obj/item/clothing/head/helmet = bot.fire_helmet_carried(temperature)
			if(!helmet)
				return fetch_fire_kit(bot, /obj/item/clothing/head/hardhat/red, A)
			if(H.head != helmet && !bot.wear(helmet, ITEM_SLOT_HEAD))
				return GOAL_STEP_FAIL
			note_put_on(bot, H.head)
			if(!bot.kept_from_heat(temperature))
				bot_log(bot, "[H.wear_suit] and [H.head] don't keep off the heat at [A]")
				bot.no_fire_kit_until = world.time + 5 MINUTES
				return GOAL_STEP_FAIL
		// Kept from the heat already when this runs again after the fetch: the helmet went straight on the head as it was picked up, so the
		// notes above never ran for it. Whatever's on the two slots now that wasn't before this work comes off after.
		note_put_on(bot, H.wear_suit)
		note_put_on(bot, H.head)
	if(!bot.internals_on_for_work())
		bot_log(bot, "no mask and tank to breathe from at [A]")
		return GOAL_STEP_FAIL
	bot_log(bot, "kitted out for the air at [A]: [kit == "fire" ? "fire suit, helmet and " : ""]internals")
	return GOAL_STEP_SUCCESS

/// To come off again after (take_off_air_kit()), if it wasn't on when this step first ran: put on here, or by the fetch as it was picked up
/// (stow_item() wears what goes in an empty slot)
/datum/bot_step/kit_up_for_air/proc/note_put_on(datum/bot_brain/bot, obj/item/I)
	if(I && !(I in worn_before))
		LAZYINITLIST(bot.air_kit_on)
		bot.air_kit_on |= WEAKREF(I)

/// Off to a fire closet for it, the work waiting (suspend_goal_for()): this step runs again once it's in hand
/datum/bot_step/kit_up_for_air/proc/fetch_fire_kit(datum/bot_brain/bot, item_type, atom/A)
	var/obj/item/path = item_type
	var/is_suit = ispath(item_type, /obj/item/clothing/suit)
	if(is_suit ? fetched_suit : fetched_helmet)
		bot.no_fire_kit_until = world.time + 5 MINUTES
		bot_log(bot, "no [initial(path.name)] to be had for the heat at [A] - leaving it")
		return GOAL_STEP_FAIL
	if(is_suit)
		fetched_suit = TRUE
	else
		fetched_helmet = TRUE
	bot_log(bot, "the air at [A] is hot enough to burn - going for [initial(path.name)]")
	var/datum/bot_goal/acquire_item_type/sub = new
	sub.item_type = item_type
	sub.lawful = TRUE
	if(bot.suspend_goal_for(sub))
		return GOAL_STEP_PENDING
	bot.no_fire_kit_until = world.time + 5 MINUTES
	bot_log(bot, "no [initial(path.name)] to be had for the heat at [A] - leaving it")
	return GOAL_STEP_FAIL

#undef BOT_AIR_KIT_LINGER
#undef BOT_TANK_LOW
#undef BOT_TANK_REFILL_TO
#undef BOT_TRIP_CANISTER_DETOUR
#undef BOT_CANISTER_SPARE_KPA
#undef BOT_TANK_BREATHABLE_O2
#undef BOT_CANISTER_PURE_O2
#undef BOT_BREATH_TEMP_MIN
#undef BOT_BREATH_TEMP_MAX
#undef BOT_CANISTER_RETRY_MIN
#undef BOT_CANISTER_RETRY_MAX
#undef BOT_CANISTER_RETRY_CAP
#undef BOT_TANK_SWAP_GAIN
#undef BOT_NO_CANISTER_REST
#undef BOT_TANK_RUNNING_OUT
#undef BOT_TANK_DRY
#undef BOT_INTERNALS_MIN_OPEN
#undef BOT_INTERNALS_CLEAN_FOR
#undef BOT_OWN_AIR_KPA
#undef BOT_AIR_SEARCH_RANGE
