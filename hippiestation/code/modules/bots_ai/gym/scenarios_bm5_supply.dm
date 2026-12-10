// Bot gym scenarios from the 2026-12-01 bot review, area "supply": mining, the mining shuttle, Lavaland, megafauna, Cargo and exploring.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// The mining shuttle: a miner rides it down once, works, and comes back for a reason
// ---------------------------------------------------------------------------------------------

/// Shortest stays the check allows before it calls a turn-round a loop: a miner that lands and is back in the air before it could have
/// done anything is the ping-pong of Bot Shift batch bm5_ev1 (64 sends of the shuttle within 3 s of arriving, 50 z-level ping-pongs, one
/// miner 18 z-level changes in 4 minutes: run7 Val Castillo).
#define BM5_MINER_STAY_DOWN (90 SECONDS)
#define BM5_MINER_STAY_UP (60 SECONDS)

/// Each leg of the ride is one landing, and the check judges the gaps between them. The station's mining dock and Lavaland, so by name,
/// on bot-map=hippiestation: MAP=hippiestation tools/bot_gym/run_bot_gym.sh "supply: miner trips" 1
/// Subtypes set the miner up the way the loops found it (what's in its hands, how full its tank is).
/datum/bot_scenario/miner_trips
	name = "supply: miner trips: ordinary kit"
	desc = "A Shaft Miner with its kit at the mining dock, the mining round looked at every few seconds like the duty does. It rides down and stays to work: it isn't back in the air within a minute and a half of landing, and it isn't sent down again within a minute of coming up."
	job = "Shaft Miner"
	time_limit = 6 MINUTES
	station_wide = TRUE
	layout = list(
		"#####",
		"#B..#",
		"#####")
	/// The tank on its belt: 1 is full, 0.4 well down, as tank_running_out()/tank_needs_refill() read it.
	var/tank_fill = 1
	/// Each landing: list(place, time)
	var/list/landings = list()
	var/place_of_last = "station"
	var/next_look = 0
	var/last_started
	var/not_applicable
	var/setup_problem
	/// Where the weather was allowed to fall, put back when the run ends: an ash storm in the middle of it sends the miner indoors for as long
	/// as it lasts, and a shelter is not a turn-round.
	var/list/saved_weather_levels
	/// It has to have gone down at least once by the end (a miner that stays up for ever turns round no shuttle).
	var/must_go_down = FALSE
	/// A ride that hurts: on each landing at Lavaland it takes three quarters of its health off the miner, and at the station it's patched up again.
	var/hurt_by_the_ride = FALSE

/datum/bot_scenario/miner_trips/post_spawn()
	saved_weather_levels = SSweather.eligible_zlevels
	SSweather.eligible_zlevels = list()
	for(var/datum/weather/W in SSweather.processing.Copy())
		W.end()
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_CARGO, ACCESS_MAILSORTING))
	var/area/dock_area = GLOB.areas_by_type[/area/quartermaster/miningdock]
	if(!dock_area || !SSshuttle.getDock("mining_home") || !bot_mining_shuttle())
		not_applicable = TRUE
		return
	var/turf/open/start
	for(var/turf/open/floor/T in dock_area)
		if(!is_blocked_turf(T, TRUE) && !(locate(/obj/docking_port) in T))
			start = T
			break
	if(!start)
		setup_problem = "setup: no floor in the mining dock"
		return
	bot.forceMove(start)
	brain.bot_traitor = TRUE //only so that it isn't taken for the mech miner (is_mech_miner()): this is the miner on foot
	// Everything for the trip down (miner_missing_gear()), the mask on and the tank on the belt, as a miner leaves the lockers
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/storage/backpack/explorer(bot), ITEM_SLOT_BACK)
	bot.put_in_hands(new /obj/item/pickaxe(bot))
	bot.put_in_hands(new /obj/item/gun/energy/kinetic_accelerator(bot))
	bot.equip_to_slot_or_del(new /obj/item/t_scanner/adv_mining_scanner(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/survivalcapsule(bot), ITEM_SLOT_RPOCKET)
	give_tank()
	log_line("at [bot_coord(bot)], ready [brain.ready_for_lavaland()], missing [brain.miner_missing_gear()]")

/// The tank, on the belt, as full as tank_fill says.
/datum/bot_scenario/miner_trips/proc/give_tank()
	var/obj/item/tank/internals/tank = new /obj/item/tank/internals/emergency_oxygen/engi(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	if(tank_fill < 1)
		// the gauge read full when it was handed out (tank_needs_refill()), and it's down to tank_fill of that now
		brain.last_seen_internals_tank = tank
		brain.internals_tank_max_pressure_seen = tank.air_contents.return_pressure()
		tank.air_contents.parse_gas_string("o2=[round(tank_fill * brain.internals_tank_max_pressure_seen * tank.volume / (R_IDEAL_GAS_EQUATION * T20C), 0.01)];TEMP=293.15")
	log_line("tank [tank] at [round(tank.air_contents.return_pressure())] kPa")

/datum/bot_scenario/miner_trips/make_goal()
	return null

/// Whether there's no air to be had anywhere (no canister, no dispenser): kept so every second, as the brain's own backoffs run out.
/datum/bot_scenario/miner_trips
	var/no_air_anywhere = FALSE

/datum/bot_scenario/miner_trips/release_run()
	if(!isnull(saved_weather_levels))
		SSweather.eligible_zlevels = saved_weather_levels
		saved_weather_levels = null
	. = ..()

/// Where a thing is, for the landings: the station, Lavaland, or between.
/datum/bot_scenario/miner_trips/proc/place_of(atom/A)
	if(is_station_level(A.z))
		return "station"
	if(is_mining_level(A.z))
		return "lavaland"
	return "between"

/datum/bot_scenario/miner_trips/check()
	if(not_applicable)
		log_line("not applicable: this map has no mining dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	// The mining duty's look, as it comes round for a miner with nothing on (goals/mining.dm)
	if(no_air_anywhere)
		brain.no_refill_canister_until = world.time + 5 MINUTES
		brain.next_dispenser_try = world.time + 5 MINUTES
	if(world.time >= next_look && brain.state != BOT_STATE_GOAL && !brain.current_goal && !brain.goal_chain_pending)
		next_look = world.time + 3 SECONDS
		var/datum/bot_duty/mining/duty = bot_duty_of(/datum/bot_duty/mining)
		var/started = duty.try_start(brain)
		if(started != last_started)
			last_started = started
			log_line("the mining round's look: [started ? "started [brain.current_goal?.type]" : "nothing"] (storm [bot_storm_over(bot.z) ? "yes" : "no"], paralysed [bot.incapacitated() ? "yes" : "no"])")
	var/here = place_of(bot)
	if(here != "between" && here != place_of_last)
		landings += list(list(here, world.time))
		var/was = place_of_last
		place_of_last = here
		log_line("landed at the [here]")
		var/n = length(landings)
		if(n >= 2)
			var/list/before = landings[n - 1]
			var/stayed = world.time - before[2]
			var/limit = here == "station" ? BM5_MINER_STAY_DOWN : BM5_MINER_STAY_UP
			if(stayed < limit && bot.health > bot.maxHealth * 0.5)
				fail_reason = "turned round after [stayed / 10]s at the [was] (landed at the [here] again)"
				return BOT_GYM_FAIL
		if(hurt_by_the_ride)
			if(here == "lavaland")
				bot.adjustBruteLoss(bot.maxHealth * 0.75)
			else
				bot.adjustBruteLoss(-bot.maxHealth)
				bot.adjustOxyLoss(-bot.maxHealth)
			log_line("ride damage: health now [bot.health] of [bot.maxHealth]")
	if(world.time > start_time + time_limit - 5 SECONDS)
		if(must_go_down && !length(landings))
			fail_reason = "never set off"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/miner_trips/low_tank
	name = "supply: miner trips: a tank at 40%"
	desc = "As the ordinary kit, but the tank's down to 40%: between the station's 'running out' (a quarter) and Lavaland's 'time to go back' (half). It fills the tank, or stays up; it doesn't ride down and straight back."
	tank_fill = 0.4

/datum/bot_scenario/miner_trips/big_tank
	name = "supply: miner trips: a big tank carried in a hand"
	desc = "The dispenser's full-size oxygen tank, which no pocket or belt takes, carried in a hand with the valve shut, the pickaxe and the accelerator in the bag: the way the miners of Bot Shift batch bm5_ev1 went down (runs 6 and 7). It breathes from it down there and stays to work."
	var/obj/item/tank/internals/oxygen/big

/datum/bot_scenario/miner_trips/big_tank/give_tank()
	big = new(bot)
	var/obj/item/storage/backpack/pack = bot.back
	for(var/obj/item/I in bot.held_items)
		SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, I, bot, TRUE)
	bot.put_in_hands(big)
	log_line("carrying [big] at [round(big.air_contents.return_pressure())] kPa, hands: [english_list(bot.held_items, "empty")]")

/// A miner just up from a trip that came to nothing (down twenty seconds, home for a tank that was under half) rests up before it goes
/// down again: whatever sent it home hasn't been seen to, and the same shuttle ride would end the same way. By name, so that the build
/// from before the fix, which has no rest, runs it too and sets off at once.
/datum/bot_scenario/miner_trips/rests_after_a_short_trip
	name = "supply: miner trips: up from a trip of twenty seconds, it rests"
	desc = "A Shaft Miner with all its kit at the mining dock that has just come up from twenty seconds on Lavaland for its tank. The mining round's looks over the next minute and a half don't send it down again."
	time_limit = 100 SECONDS
	var/set_down = FALSE

/datum/bot_scenario/miner_trips/rests_after_a_short_trip/post_spawn()
	. = ..()
	if(not_applicable || setup_problem)
		return
	brain.mining_since = world.time - 20 SECONDS
	if("mining_home_reason" in brain.vars)
		brain.vars["mining_home_reason"] = "its tank is under half"
	if(hascall(brain, "note_trip_home"))
		call(brain, "note_trip_home")()
	brain.mining_since = 0
	log_line("rest until [("mining_rest_until" in brain.vars) ? brain.vars["mining_rest_until"] : "(no such thing)"]")

/datum/bot_scenario/miner_trips/rests_after_a_short_trip/check()
	if(not_applicable)
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time >= next_look && brain.state != BOT_STATE_GOAL && !brain.current_goal && !brain.goal_chain_pending)
		next_look = world.time + 3 SECONDS
		var/datum/bot_duty/mining/duty = bot_duty_of(/datum/bot_duty/mining)
		duty.try_start(brain)
	var/datum/bot_goal/ride_mining_shuttle/ride = brain.current_goal
	if(istype(ride) && ride.destination == "mining_away")
		fail_reason = "set off for the mine again [(world.time - start_time) / 10] s after a trip of twenty seconds"
		return BOT_GYM_FAIL
	return world.time > start_time + time_limit - 5 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Digging with a goliath looking on
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch bm5_ev1 run1: Lane Sorensen stood at a rock face for four game minutes with the step "gone quiet": a beast within five
/// tiles that fight_fauna() counted as seen to without a shot taken or a step made (a window or lava between them), and dig_out_ore asked
/// again every third of a second. The goliath here is behind glass with its brain off: no shot gets through the window, and it isn't coming.
/datum/bot_scenario/mining/goliath_behind_glass
	name = "supply: a miner digs a seam with a goliath looking on from behind a window"
	desc = "Two seams to dig beside a window, and a goliath on the other side of it with its brain off. The accelerator can't get a shot through the glass: the miner goes on digging all the same, and has the ore in its satchel."
	time_limit = 90 SECONDS
	max_goal_attempts = 1
	kit_hands = list(/obj/item/pickaxe)
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/gun/energy/kinetic_accelerator)
	layout = list(
		"#############",
		"#B..RRROwy..#",
		"#...RRRRw...#",
		"#...RRROw...#",
		"#############")

/datum/bot_scenario/mining/goliath_behind_glass/setup()
	..()
	for(var/turf/T in markers["y"])
		var/mob/living/simple_animal/hostile/asteroid/goliath/G = new(T)
		G.toggle_ai(AI_OFF)
		place("y", G)

/datum/bot_scenario/mining/goliath_behind_glass/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.ore_in_satchel() ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/mining/goliath_behind_glass/release_run()
	var/mob/living/simple_animal/hostile/asteroid/goliath/G = first_placed("y")
	if(G)
		qdel(G)
	. = ..()

/// Bot Shift batch bm5_before_1 run12, Marlow Singh: something took about two health a second off him wherever he was (the last minutes of a
/// shift in which the crew was dying), the station patched him up to 95% and sent him down again, and the mine sent him home hurt: fourteen
/// z-level changes in two minutes. The ride here costs three quarters of its health each time and the station mends it at once; the first trip
/// home is for being hurt, and the second ride down isn't straight after it.
/datum/bot_scenario/miner_trips/hurt_by_the_ride
	name = "supply: miner trips: a ride that hurts, mended at the station"
	desc = "Each landing on Lavaland takes three quarters of the miner's health, and it is patched up on landing at the station. It goes home for being hurt, and doesn't set off down again within a minute: a ride that hurts it every time is not one to repeat at once."
	hurt_by_the_ride = TRUE

/// A nearly empty emergency tank on the belt and a full one in the bag: eva_tank() only looks at what's on the body, so the gauge read the belt
/// tank (15%) and the miner stayed up for the shift with a full tank in its bag. A player swaps them.
/datum/bot_scenario/miner_trips/full_tank_in_the_bag
	name = "supply: miner trips: a nearly empty tank on the belt and a full one in the bag"
	desc = "The tank on its belt is at 15%, and there's a full one in its bag. It puts the full one on and rides down, instead of staying up for want of air it is carrying."
	tank_fill = 0.15
	must_go_down = TRUE

/datum/bot_scenario/miner_trips/full_tank_in_the_bag/give_tank()
	..()
	var/obj/item/storage/backpack/pack = bot.back
	var/obj/item/tank/internals/emergency_oxygen/engi/spare = new(bot)
	if(!SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, spare, bot, TRUE))
		setup_problem = "setup: no room in the bag for the spare tank"
	log_line("spare [spare] at [round(spare.air_contents.return_pressure())] kPa in the bag")

// ---------------------------------------------------------------------------------------------
// A Ripley it can't get to
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch bm5_before_1 run4, Kit Brannigan: the Ripley stood a hundred tiles out on Lavaland with no way to it, and the mining round
/// sent the miner for it again and again ("no path to the volcanic floor") for 19 minutes, with no mining done. The Ripley here is behind a
/// wall; the errand for it gives up, and the next look for a Ripley doesn't find that one.
/datum/bot_scenario/mech_out_of_reach
	name = "supply: mech miner: a Ripley it can't walk to is passed over after it gives up"
	desc = "A Ripley behind a wall and an errand to put it on charge. The miner can't get to it and gives the errand up; the mining round's next look for a Ripley doesn't find that one."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	max_goal_attempts = 1
	layout = list(
		"#############",
		"#B...#..Y...#",
		"#############")
	var/obj/mecha/working/ripley/R

/datum/bot_scenario/mech_out_of_reach/setup()
	for(var/turf/T in markers["Y"])
		R = new /obj/mecha/working/ripley/mining_roundstart(T)
		place("Y", R)

/datum/bot_scenario/mech_out_of_reach/make_goal()
	return new /datum/bot_goal/mech_to_charger(R)

/datum/bot_scenario/mech_out_of_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.current_goal || world.time < start_time + 4 SECONDS)
		return BOT_GYM_PENDING
	if(brain.mining_ripley())
		fail_reason = "the next look for a Ripley found the one it couldn't get to"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/mech_out_of_reach/release_run()
	if(R)
		qdel(R)
	. = ..()

// ---------------------------------------------------------------------------------------------
// Out to a space ruin
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch bm5_before_1 run5, Morgan Vance: the suit-up was dropped for an alarm right after the jetpack went on the back, and the next
/// look took a suit, a tank and a jetpack for "ready" and sent it out across space with the jetpack off: "not fit to go out: can't cross space as
/// I am", nine ruins in a row, each crossed off as been through, and "Going out on an EVA" said each time. The station's EVA, so by name, on
/// bot-map=hippiestation: MAP=hippiestation tools/bot_gym/run_bot_gym.sh "jetpack on its back" 1
/datum/bot_scenario/explorer_jetpack_off
	name = "supply: an explorer suited with the jetpack on its back switched off turns it on before it sets out"
	desc = "In an EVA suit with its tank, a jetpack on its back that isn't running, and the access: the explorer's next look at a ruin switches the jetpack on first. It doesn't set out across space with it off and cross ruins off for it."
	job = "Assistant"
	time_limit = 40 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/setup_problem
	var/asked = FALSE
	var/started_goal

/datum/bot_scenario/explorer_jetpack_off/post_spawn()
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_EVA))
	var/area/eva = GLOB.areas_by_type[/area/ai_monitored/storage/eva]
	if(!eva)
		not_applicable = TRUE
		return
	var/turf/start
	for(var/turf/open/floor/T in eva)
		if(!is_blocked_turf(T, TRUE))
			start = T
			break
	if(!start)
		setup_problem = "setup: no floor in EVA"
		return
	bot.forceMove(start)
	qdel(bot.wear_mask)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	qdel(bot.back)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/eva(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_SUITSTORE)
	bot.equip_to_slot_or_del(new /obj/item/tank/jetpack/carbondioxide(bot), ITEM_SLOT_BACK)
	var/obj/item/tank/jetpack/J = brain.worn_jetpack()
	if(!brain.in_plain_space_suit() || !J || J.on || !brain.eva_tank())
		setup_problem = "setup: suited [brain.in_plain_space_suit()], jetpack [J ? (J.on ? "on" : "off") : "none"], tank [brain.eva_tank() ? "yes" : "no"]"

/datum/bot_scenario/explorer_jetpack_off/make_goal()
	return null

/datum/bot_scenario/explorer_jetpack_off/check()
	if(not_applicable)
		log_line("not applicable: this map has no EVA")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!asked)
		asked = TRUE
		brain.try_space_ruin()
		started_goal = brain.current_goal ? "[brain.current_goal.type]" : "none"
		log_line("the explorer's look started: [started_goal]")
		for(var/line in transcript) //the goal can start and give up within the look
			if(findtext(line, "not fit to go out") || findtext(line, "for /datum/bot_goal/explore_ruin"))
				fail_reason = "set out across space with its jetpack off: [line]"
				return BOT_GYM_FAIL
	var/obj/item/tank/jetpack/J = brain.worn_jetpack()
	if(J?.on)
		return BOT_GYM_PASS
	if(started_goal == "none" && world.time > start_time + 5 SECONDS)
		return BOT_GYM_PASS //no ruin to go to on this map: nothing to say about the jetpack
	return BOT_GYM_PENDING

/// Bot Shift batch bm5_before_1 run2, Harper Nwosu: over a hundred accelerator bolts at a goliath three tiles off, its health never moving, for
/// three game minutes, the miner kiting back and forth at its rock face and the seam never dug. The goliath here can't be hurt (and its brain is
/// off): the miner stops shooting after a dozen bolts and digs.
/datum/bot_scenario/mining/goliath_unhurt
	name = "supply: a miner whose shots don't scratch a goliath stops shooting it and digs"
	desc = "A seam to dig, and a goliath three tiles off that takes no damage from the accelerator. After a dozen bolts with its health not moving the miner leaves it be and gets the ore."
	time_limit = 120 SECONDS
	max_goal_attempts = 40 //the mining round gives the goal again and again, as the duty does
	kit_hands = list(/obj/item/pickaxe)
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/gun/energy/kinetic_accelerator)
	layout = list(
		"##############",
		"#B....RRROR..#",
		"#.....RRRRR..#",
		"#..y.........#",
		"##############")

/datum/bot_scenario/mining/goliath_unhurt/setup()
	..()
	for(var/turf/T in markers["y"])
		var/mob/living/simple_animal/hostile/asteroid/goliath/G = new(T)
		G.toggle_ai(AI_OFF)
		G.status_flags |= GODMODE
		place("y", G)

/datum/bot_scenario/mining/goliath_unhurt/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.ore_in_satchel() ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/mining/goliath_unhurt/release_run()
	var/mob/living/simple_animal/hostile/asteroid/goliath/G = first_placed("y")
	if(G)
		qdel(G)
	. = ..()

/// A tank under half that sent a miner home, and no canister or dispenser up here or at the outpost: it came and went every two and a half
/// minutes, down on the half tank that had sent it home. Now it rests up here and tries to fill it again.
/datum/bot_scenario/miner_trips/no_air_anywhere
	name = "supply: miner trips: a tank that runs down below half down there and no air to be had anywhere"
	desc = "A tank at 70% that is under half by the time it has been down a while, with every canister and dispenser out of reach. It goes down once, comes home when the half tank calls for it, and doesn't set off down on the same tank again."
	tank_fill = 0.7
	no_air_anywhere = TRUE

// ---------------------------------------------------------------------------------------------
// Set down in a window
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch bm5_after_1 run7, Devon Whitfield: a swarmer teleported him onto the tile of a window in the Mining Station's Port Wing
/// (30,21,5), and the route search read the pane as shut from both sides, so no route led from where he stood: the walk back to the outpost
/// gave up twenty-four times in thirty-four minutes. A person steps off it. The miner here stands in a window with open floor beside it, and a
/// walk across Lavaland to the far end of the room to start from.
/datum/bot_scenario/mining/stranded_in_a_window
	name = "supply: a miner set down in a window steps out of it and walks on"
	desc = "In the tile of a full window with open floor on one side, and a walk out to the far end of the room. Every route from a window's tile is shut, so the walk found no way on and gave up; it steps off the pane first."
	job = "Shaft Miner"
	time_limit = 60 SECONDS
	max_goal_attempts = 1
	layout = list(
		"###############",
		"#B.......Y....#",
		"###############")
	var/turf/dest

/datum/bot_scenario/mining/stranded_in_a_window/setup()
	..()
	for(var/turf/T in markers["Y"])
		dest = T

/datum/bot_scenario/mining/stranded_in_a_window/post_spawn()
	new /obj/structure/window/reinforced/fulltile(get_turf(bot))

/datum/bot_scenario/mining/stranded_in_a_window/make_goal()
	return new /datum/bot_goal/trek_to(dest)

/datum/bot_scenario/mining/stranded_in_a_window/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_dist(bot, dest) <= 2)
		return BOT_GYM_PASS
	if(!brain.current_goal && world.time > start_time + 4 SECONDS)
		fail_reason = "gave the walk up at [get_dist(bot, dest)] tiles from the far end, in the window's tile"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/stranded_in_a_window/release_run()
	for(var/obj/structure/window/W in get_turf(bot))
		qdel(W)
	. = ..()

/// The same bot shut in for good, with no window to step off: a walk out that finds no way on, again and again from the one spot. It calls for help
/// once, on the third walk it gave up, and not at every one after.
/datum/bot_scenario/mining/stranded_calls_for_help_once
	name = "supply: a miner with no way out of a room calls for help once"
	desc = "A room with a wall across it and an errand to the far side, handed to it five times over. Each walk gives up with no way on; from the third it has called for help on the radio, once, with where it is."
	job = "Shaft Miner"
	time_limit = 120 SECONDS
	max_goal_attempts = 5
	layout = list(
		"#####################",
		"#B..#.........Y....#",
		"#####################")
	var/turf/dest

/datum/bot_scenario/mining/stranded_calls_for_help_once/setup()
	..()
	for(var/turf/T in markers["Y"])
		dest = T

/datum/bot_scenario/mining/stranded_calls_for_help_once/make_goal()
	return new /datum/bot_goal/trek_to(dest)

/datum/bot_scenario/mining/stranded_calls_for_help_once/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts < max_goal_attempts || brain.current_goal)
		return BOT_GYM_PENDING
	var/calls = 0
	var/gave_up = 0
	for(var/line in transcript)
		if(findtext(line, "called for help"))
			calls++
		if(findtext(line, "no way on to the ruin"))
			gave_up++
	if(calls != 1)
		fail_reason = "called for help [calls] times in [gave_up] walks given up"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift batch bm5_after_1 run7, Devon Whitfield: "heading back up: ..." was written at every look of the mining round for the one trip home
/// he couldn't make, 256 lines. A miner shut in on Lavaland with a full satchel (a wall round it, no way to the shuttle and none out through
/// the rock) says it once.
/datum/bot_scenario/miner_trips/walled_in_with_a_full_satchel
	name = "supply: miner trips: a full satchel and no way to the shuttle says it is heading up once"
	desc = "A miner on Lavaland with 45 ore in its satchel, walled in on all sides. The mining round sends it home for the satchel at every look, and every look finds no way to the shuttle: the line about it is in the log once, not at each look."
	time_limit = 90 SECONDS
	/// What the walls round it were, put back at the end
	var/list/walled = list()

/datum/bot_scenario/miner_trips/walled_in_with_a_full_satchel/post_spawn()
	..()
	if(not_applicable || setup_problem)
		return
	var/lava_z = SSmapping.levels_by_trait(ZTRAIT_MINING)?[1]
	var/obj/docking_port/stationary/dock = lava_z ? bot_mining_dock(lava_z) : null
	if(!dock)
		not_applicable = TRUE
		return
	var/turf/spot = get_turf(dock)
	for(var/turf/T in orange(1, spot))
		walled[T] = T.type
		T.ChangeTurf(/turf/closed/indestructible/riveted)
	bot.forceMove(spot)
	var/obj/item/storage/bag/ore/bag = new(bot)
	if(!SEND_SIGNAL(bot.back, COMSIG_TRY_STORAGE_INSERT, bag, bot, TRUE))
		setup_problem = "setup: no room in the bag for the satchel"
		return
	new /obj/item/stack/ore/iron(bag, 45)
	log_line("walled in at [bot_coord(bot)], [brain.ore_in_satchel()] ore in the satchel, ready [brain.ready_for_lavaland()]")

/datum/bot_scenario/miner_trips/walled_in_with_a_full_satchel/check()
	. = ..()
	if(. == BOT_GYM_FAIL || not_applicable || setup_problem)
		return
	var/said = 0
	for(var/line in transcript)
		if(findtext(line, "heading back up: a full satchel"))
			said++
	if(said > 1)
		fail_reason = "said it was heading back up for the full satchel [said] times"
		return BOT_GYM_FAIL
	if(. == BOT_GYM_PASS && !said)
		fail_reason = "never sent itself home for the full satchel: nothing here to judge"
		return BOT_GYM_FAIL

/datum/bot_scenario/miner_trips/walled_in_with_a_full_satchel/release_run()
	for(var/turf/T as anything in walled)
		T.ChangeTurf(walled[T])
	walled.Cut()
	. = ..()

/// The user's round, 2026-12-02: the mech miner landed on Lavaland in the round's first ash storm (Lavaland's weather starts with the round,
/// and the first miners get down in the middle of it) and stood on the shuttle beside its Ripley for the whole storm, held where it set down
/// by the shelter duty. Nearly every miner and explorer who landed in it did the same, for 30 s to almost two minutes, in the batches
/// bm5_after_2 and bm6_after_1. The station's own Lavaland and mining shuttle, so by name, on bot-map=hippiestation:
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "landed in an ash storm" 1
/// The shuttle's docked at Lavaland for it, and sent home again after. The bot runs its own round (not scripted): the hold is handle_wander()'s.
/datum/bot_scenario/storm_landing
	name = "lavaland: landed in an ash storm on foot, a miner gets off the shuttle and waits it out in the outpost"
	desc = "The mining shuttle in at Lavaland, a miner aboard beside the console with its mask and tank on, an ash storm on its way. It doesn't stand on the shuttle where it set down: it walks into the outpost and waits there, under the roof."
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/setup_problem
	var/moved_shuttle = FALSE
	var/datum/weather/ash_storm/storm
	/// Free floors aboard by the console, the nearest first
	var/list/aboard

/datum/bot_scenario/storm_landing/post_spawn()
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_CARGO, ACCESS_MAILSORTING))
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_BELT)
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	var/obj/docking_port/stationary/away = SSshuttle.getDock("mining_away")
	var/obj/machinery/computer/shuttle/mining/C = bot_mining_shuttle_console()
	if(!M || !away || !C)
		not_applicable = TRUE
		return
	if(!bot_mining_shuttle_at("mining_away"))
		if(M.mode != SHUTTLE_IDLE || M.initiate_docking(away) != DOCKING_SUCCESS)
			setup_problem = "setup: couldn't dock the mining shuttle at Lavaland"
			return
		moved_shuttle = TRUE
	aboard = list()
	for(var/turf/open/floor/T in range(3, C))
		if(M.shuttle_areas[T.loc] && !is_blocked_turf(T, TRUE))
			aboard += T
	if(length(aboard) < 2)
		setup_problem = "setup: no free floor aboard by the console"
		return
	bot.forceMove(aboard[1])
	storm = new(list(bot.z))
	storm.telegraph() //thirty seconds before the ash, and it counts as the storm (bot_storm_over())
	brain.gym_scripted = FALSE
	setup_landing()
	// On shift a while, as anybody stepping off the shuttle is: its duties due a look now. A bot just spawned has them up to a few seconds
	// off (my_duties()), and its first tick set off on a stroll before the shelter duty had had a look.
	for(var/tier in list(BOT_DUTY_URGENT, BOT_DUTY_WORK, BOT_DUTY_LEISURE))
		for(var/datum/bot_duty/D as anything in brain.my_duties(tier))
			brain.duty_next_check[D] = world.time

/// What else the landing has aboard (the Ripley, a pursuit)
/datum/bot_scenario/storm_landing/proc/setup_landing()
	return

/datum/bot_scenario/storm_landing/make_goal()
	return null

/datum/bot_scenario/storm_landing/check()
	if(not_applicable)
		log_line("not applicable: this map has no mining shuttle or Lavaland dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.out_in_the_open())
		fail_reason = "went out in the storm at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	return waited_well()

/// PASS once it's done what this landing is about, the storm still on
/datum/bot_scenario/storm_landing/proc/waited_well()
	if(!bot_aboard_mining_shuttle(bot) && is_mining_level(bot.z))
		log_line("waiting out the storm at [bot_coord(get_turf(bot))] ([get_area_name(bot)])")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_landing/on_timeout()
	fail_reason = "still on the shuttle where it landed, at [bot_coord(get_turf(bot))]"
	return BOT_GYM_FAIL

/datum/bot_scenario/storm_landing/release_run()
	if(storm)
		storm.end()
		storm = null
	if(moved_shuttle)
		var/obj/docking_port/mobile/M = bot_mining_shuttle()
		M?.initiate_docking(SSshuttle.getDock("mining_home"))
	. = ..()

/// The round the user watched: the Ripley's pilot gets in the Ripley it brought down, and the storm is nothing to it in there.
/datum/bot_scenario/storm_landing/pilot
	name = "lavaland: landed in an ash storm with the Ripley aboard, the mech miner gets in it rather than stand beside it"
	desc = "As the miner landing in a storm, with the Ripley it drove aboard at the station parked beside it: drill, clamp, ore box. Inside a Ripley the ash is nothing, so it climbs in and gets on with the trip."
	var/obj/mecha/working/ripley/ripley

/datum/bot_scenario/storm_landing/pilot/setup_landing()
	for(var/turf/T as anything in aboard)
		if(T != get_turf(bot) && get_dist(T, bot) == 1)
			ripley = new /obj/mecha/working/ripley/mining_roundstart(T)
			break
	if(!ripley)
		setup_problem = "setup: no floor aboard beside the miner for the Ripley"

/datum/bot_scenario/storm_landing/pilot/waited_well()
	if(ripley && brain.in_mech() == ripley)
		log_line("in [ripley] at [bot_coord(get_turf(ripley))]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_landing/pilot/on_timeout()
	fail_reason = "never got in the Ripley: at [bot_coord(get_turf(bot))], [bot_aboard_mining_shuttle(bot) ? "aboard" : "off the shuttle"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/storm_landing/pilot/release_run()
	if(ripley)
		if(ripley.occupant)
			ripley.go_out()
		qdel(ripley)
		ripley = null
	. = ..()

/// An explorer who lands in it gets its explorer suit on from the outpost's suit storage while it waits, as a player does.
/datum/bot_scenario/storm_landing/explorer
	name = "lavaland: landed in an ash storm to explore, it puts the explorer suit on in the outpost while it waits"
	desc = "As the miner landing in a storm, out exploring. The outpost's suit storage is under the same roof: it goes for the explorer suit while the storm's on, not after."
	var/went_for_suit = FALSE

/datum/bot_scenario/storm_landing/explorer/setup_landing()
	brain.pursuit = BOT_PURSUIT_EXPLORE
	brain.duties = null //worked out again, with the exploring duty

/datum/bot_scenario/storm_landing/explorer/waited_well()
	if(istype(brain.current_goal, /datum/bot_goal/explorer_suit_up) || istype(bot.wear_suit, /obj/item/clothing/suit/hooded/explorer))
		log_line("went for the explorer suit with the storm on, from [bot_coord(get_turf(bot))]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_landing/explorer/on_timeout()
	fail_reason = "didn't go for the explorer suit while the storm was on: at [bot_coord(get_turf(bot))]"
	return BOT_GYM_FAIL

/// Bot Shift batch storm_after_1 run1 (Elliot Mbeki, the Ripley's pilot out exploring): up from Lavaland on 183 kPa, the exploring round sent
/// it straight back down on that, and it suffocated aboard the shuttle there. The mining round fills a tank under half first, and so does
/// exploring now. MAP=hippiestation tools/bot_gym/run_bot_gym.sh "explorer whose tank is running out" 1
/datum/bot_scenario/miner_low_tank_stays_up/explorer
	name = "exploring: an explorer whose tank is running out isn't sent down to Lavaland on it, it fills it first"
	desc = "As the miner in the mining dock with its tank down to a fifth, out exploring: the exploring round doesn't send it down on that either."

/datum/bot_scenario/miner_low_tank_stays_up/explorer/post_spawn()
	..()
	brain.pursuit = BOT_PURSUIT_EXPLORE
	brain.ores_delivered = 50 //its first load is in (miner_ore_first(), goals/mining.dm), or the exploring round has nothing to say about the tank
	brain.duties = null //worked out again, with the exploring duty

/datum/bot_scenario/miner_low_tank_stays_up/explorer/check()
	if(not_applicable || setup_problem || checked)
		return ..()
	checked = TRUE
	var/datum/bot_duty/explore/D = new
	D.try_start(brain)
	var/datum/bot_goal/G = brain.current_goal
	log_line("the exploring round's next goal: [G ? G.type : "none"]")
	var/datum/bot_goal/ride_mining_shuttle/ride = G
	var/down = istype(ride) && ride.destination == "mining_away"
	brain.stop_pursuit()
	brain.drop_goals("the scenario's seen what it chose")
	if(down)
		fail_reason = "sent down to Lavaland on a tank that's running out"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift batch storm_after_1: miners a watcher had hurt broke off running from it for a canister fifty tiles off, their tanks only half
/// gone, with the watcher still at them, three times (Corey Ishikawa and Sam Delacroix killed by it, Elliot Mbeki burned walking on into an
/// ash storm). The air check (mind_air_supply(), refill_internals.dm) is asked once, as process() asks it every second, while it's getting away.
/datum/bot_scenario/bm5sup_flee_before_refill
	name = "lavaland: getting away from a beast on a tank half gone, the air check doesn't break off the run for a refill"
	desc = "A miner breathing from a tank down to under half (not yet running out), an oxygen canister across the room, getting away from something. The once-a-second air check leaves the run alone: the refill waits until it's away."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#######",
		"#B...k#",
		"#.....#",
		"#######")
	var/asked = FALSE
	var/obj/item/tank/internals/emergency_oxygen/tank

/datum/bot_scenario/bm5sup_flee_before_refill/setup()
	for(var/turf/T in markers["k"])
		place("k", new /obj/machinery/portable_atmospherics/canister/oxygen(T))

/datum/bot_scenario/bm5sup_flee_before_refill/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	tank = new(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	bot.internal = tank
	// the gauge read full when it was handed out (tank_needs_refill()), and it's down to two fifths now
	brain.last_seen_internals_tank = tank
	brain.internals_tank_max_pressure_seen = bot_tank_room_pressure(tank)
	tank.air_contents.remove_ratio(0.6)

/datum/bot_scenario/bm5sup_flee_before_refill/make_goal()
	return null

/datum/bot_scenario/bm5sup_flee_before_refill/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(asked)
		return BOT_GYM_PENDING
	asked = TRUE
	var/low = brain.tank_needs_refill()
	var/out = brain.tank_running_out()
	if(!low || out)
		fail_reason = "setup: the tank should be under half and not running out ([round(bot_tank_room_pressure(tank))] kPa: under half [low], running out [out])"
		return BOT_GYM_FAIL
	var/datum/bot_goal/run_from/away = new(null)
	brain.current_goal = away
	brain.state = BOT_STATE_GOAL
	brain.gym_scripted = FALSE //a scripted bot skips the air check's errands
	brain.mind_air_supply()
	brain.gym_scripted = TRUE
	var/datum/bot_goal/now = brain.current_goal
	log_line("[round(bot_tank_room_pressure(tank))] kPa; after the air check: [now ? now.type : "nothing"]")
	brain.drop_goals("the scenario's seen what it chose")
	brain.suspended_goal = null
	brain.state = BOT_STATE_WANDER
	if(now != away)
		fail_reason = "broke off getting away for [now ? now.type : "nothing"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A miner shut in its shelter with rock at the door digs out (goals/mining.dm dig_out_of_shelter())
// ---------------------------------------------------------------------------------------------

/// Bot Shift fixes_after_1202 run9: Nico Faulkner popped his capsule with the rock against its door, and stood in it for 5m 19s and
/// through two more storms, every walk out "no route". Here the storm is over and the shelter's door opens on rock: the miner digs
/// through it with its pick and out. The proc is reached by name (hascall), so the build from before it compiles.
/datum/bot_scenario/bm5_shelter_dig_out
	name = "mining: a miner shut in its shelter with rock at the door digs its way out"
	desc = "A shelter capsule's room, deployed with two tiles of rock right outside its door, the miner inside with a pick and no storm on. It digs through the rock and out, instead of standing in there trying walks that can't start."
	job = "Shaft Miner"
	kit_backpack = list(/obj/item/pickaxe)
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#.......#",
		"#.......#",
		"#.......#",
		"#...B...#",
		"#.......#",
		"#.......#",
		"#.......#",
		"#.......#",
		"#.......#",
		"#.......#",
		"#########")
	var/turf/center

/datum/bot_scenario/bm5_shelter_dig_out/setup()
	center = first_marker("B")
	var/datum/map_template/shelter/alpha = SSmapping.shelter_templates["shelter_alpha"]
	alpha.load(center, centered = TRUE)
	// the door is two south of the centre (capsule_way_out()): rock on the two tiles past it, and either side of them
	for(var/dx in -1 to 1)
		for(var/dy in 3 to 4)
			var/turf/T = locate(center.x + dx, center.y - dy, center.z)
			T?.ChangeTurf(/turf/closed/mineral)

/datum/bot_scenario/bm5_shelter_dig_out/make_goal()
	return null //it's in there with nothing to do but get out

/datum/bot_scenario/bm5_shelter_dig_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(hascall(brain, "dig_out_of_shelter"))
		call(brain, "dig_out_of_shelter")() //the storm duty's look (shelter_from_storm/try_start()), once a second here
	if(bot.y <= center.y - 4)
		return BOT_GYM_PASS //through the rock
	return BOT_GYM_PENDING

/// The same with no pick: the accelerator's bolts break the rock, as a miner tunnels with it (head_for_ruin's fallback)
/datum/bot_scenario/bm5_shelter_dig_out/accelerator
	name = "mining: a miner shut in its shelter with only its accelerator shoots its way out"
	desc = "The shelter with rock at its door, the miner with a kinetic accelerator in its bag and no pick. It breaks the rock with the accelerator's bolts and walks out."
	kit_backpack = list(/obj/item/gun/energy/kinetic_accelerator)

/// Bot Shift fixes_after_1202 run3 (Remy Thackeray): the mech miner drove the Ripley aboard at Lavaland for home, and the goal called it
/// done the moment the Ripley was on the shuttle, on the tile just inside its only door. Out of it there, the pilot walked off (a meal, a
/// doctor) and couldn't get back past it to the console: twelve minutes of "no path to the shuttle floor", the shuttle stuck at Lavaland.
/datum/bot_scenario/bm5_ripley_parked_clear
	name = "mining: the Ripley driven aboard at Lavaland is parked where it doesn't shut the shuttle's door"
	desc = "The shuttle in at Lavaland, the mech miner beside its Ripley in the outpost by the shuttle's door, told to drive it aboard for home. It's parked out of the way: from outside the door, the console can still be walked to."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/setup_problem
	var/moved_shuttle = FALSE
	var/obj/mecha/working/ripley/ripley
	var/datum/bot_goal/aboard
	/// The outpost's floor outside the shuttle's door
	var/turf/outside

/datum/bot_scenario/bm5_ripley_parked_clear/post_spawn()
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_CARGO, ACCESS_MAILSORTING))
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	var/obj/docking_port/stationary/away = SSshuttle.getDock("mining_away")
	if(!M || !away || !bot_mining_shuttle_console())
		not_applicable = TRUE
		return
	if(!bot_mining_shuttle_at("mining_away"))
		if(M.mode != SHUTTLE_IDLE || M.initiate_docking(away) != DOCKING_SUCCESS)
			setup_problem = "setup: couldn't dock the mining shuttle at Lavaland"
			return
		moved_shuttle = TRUE
	// Out of a door of the shuttle's along the outpost's floor, past the outpost's own airlock if it has one there (between the two doors
	// nothing can walk up to it): the Ripley on the first clear floor, the miner on the next.
	var/turf/park
	var/turf/stand
	for(var/area/A as anything in M.shuttle_areas)
		for(var/obj/machinery/door/airlock/D in A)
			for(var/dir in GLOB.cardinals)
				var/turf/T = get_step(D, dir)
				if(!T || M.shuttle_areas[T.loc] || T.density)
					continue
				var/list/clear = list()
				for(var/n in 1 to 6)
					if(!T || T.density)
						break
					if(locate(/obj/machinery/door) in T)
						clear.Cut()
					else if(!isfloorturf(T) || is_blocked_turf(T, TRUE))
						break
					else
						clear += T
					T = get_step(T, dir)
				park = length(clear) >= 2 ? clear[1] : null
				stand = park ? clear[2] : null
				if(park && stand)
					outside = get_step(D, dir)
					break
			if(outside)
				break
		if(outside)
			break
	if(!outside)
		setup_problem = "setup: no outpost floor outside the shuttle's door for the Ripley"
		return
	ripley = new /obj/mecha/working/ripley/mining_roundstart(park)
	bot.forceMove(stand)
	aboard = new /datum/bot_goal/mech_aboard(ripley, "mining_away")
	brain.assign_goal(aboard)

/datum/bot_scenario/bm5_ripley_parked_clear/make_goal()
	return null

/datum/bot_scenario/bm5_ripley_parked_clear/check()
	if(not_applicable)
		log_line("not applicable: this map has no mining shuttle or Lavaland dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.current_goal == aboard || brain.in_mech() || !bot_aboard_mining_shuttle(ripley))
		return BOT_GYM_PENDING
	var/turf/spot = get_turf(ripley)
	if(!console_reachable_from(outside))
		fail_reason = "the Ripley parked at [bot_coord(spot)] shuts the way from the door to the console"
		return BOT_GYM_FAIL
	log_line("the Ripley's parked at [bot_coord(spot)], the console still in reach from the door")
	return BOT_GYM_PASS

/// Whether a body could walk from start, through the shuttle's door, to beside its console: past people and doors, round anything dense.
/// The scenario's own walk, so it says the same on the old code.
/datum/bot_scenario/bm5_ripley_parked_clear/proc/console_reachable_from(turf/start)
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	var/obj/machinery/computer/shuttle/mining/console = bot_mining_shuttle_console()
	if(!M || !console || !start)
		return FALSE
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/i = 1
	while(i <= length(queue))
		var/turf/here = queue[i++]
		if(get_dist(here, console) <= 1 && here != get_turf(console))
			return TRUE
		for(var/dir in GLOB.cardinals)
			var/turf/next = get_step(here, dir)
			if(!next || seen[next] || next.density || !M.shuttle_areas[next.loc])
				continue
			seen[next] = TRUE
			var/clear = TRUE
			for(var/atom/movable/AM in next)
				if(AM.density && !ismob(AM) && !istype(AM, /obj/machinery/door))
					clear = FALSE
					break
			if(clear)
				queue += next
	return FALSE

/datum/bot_scenario/bm5_ripley_parked_clear/on_timeout()
	fail_reason = "the Ripley never got parked aboard: at [bot_coord(get_turf(ripley))], the miner [brain.in_mech() ? "still in it" : "out"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5_ripley_parked_clear/release_run()
	if(ripley)
		if(ripley.occupant)
			ripley.go_out()
		qdel(ripley)
		ripley = null
	if(moved_shuttle)
		var/obj/docking_port/mobile/M = bot_mining_shuttle()
		M?.initiate_docking(SSshuttle.getDock("mining_home"))
	. = ..()

/// Bot Shift fixes_after_1202b run5 (Val Castillo): a Ripley held up by something on the next tile gave mech_mine up (the Ripley rested for
/// 2, 4, then 8 minutes, mech_errand/on_give_up()), and the mining duty's next look took it straight up again: mech_mining_on_lavaland() takes
/// the Ripley it's sat in first, and only mining_ripley() minded the rest. Seven minutes of that.
/datum/bot_scenario/bm5_mech_given_up_on_foot
	name = "mech miner: a Ripley it gave up on a moment ago isn't taken straight up again from the seat"
	desc = "The miner sat in its Ripley, having just given an errand in it up. The mining duty's look doesn't send it out in the Ripley again: it climbs out and goes on foot for a while."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#######",
		"#B.Y..#",
		"#######")
	var/obj/mecha/working/ripley/ripley
	var/looked = FALSE

/datum/bot_scenario/bm5_mech_given_up_on_foot/setup()
	ripley = new /obj/mecha/working/ripley/mining_roundstart(first_marker("Y"))
	place("Y", ripley)

/datum/bot_scenario/bm5_mech_given_up_on_foot/post_spawn()
	bot.forceMove(get_turf(ripley))
	ripley.moved_inside(bot)
	LAZYSET(brain.mech_given_up_until, REF(ripley), world.time + 2 MINUTES)

/datum/bot_scenario/bm5_mech_given_up_on_foot/make_goal()
	return null

/datum/bot_scenario/bm5_mech_given_up_on_foot/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(looked)
		return BOT_GYM_PENDING
	looked = TRUE
	if(brain.in_mech() != ripley)
		fail_reason = "setup: the miner isn't in the Ripley"
		return BOT_GYM_FAIL
	var/started = brain.mech_mining_on_lavaland()
	var/datum/bot_goal/G = brain.current_goal
	log_line("the mining duty's look: [started ? "started [G?.type]" : "nothing"], [brain.in_mech() ? "still in the Ripley" : "out of it"]")
	if(started)
		fail_reason = "took the Ripley straight out again: [G?.type]"
		return BOT_GYM_FAIL
	return brain.in_mech() ? BOT_GYM_FAIL : BOT_GYM_PASS

/datum/bot_scenario/bm5_mech_given_up_on_foot/release_run()
	if(ripley)
		if(ripley.occupant)
			ripley.go_out()
		qdel(ripley)
		ripley = null
	. = ..()

/// Bot Shift fixes_after_1202 run2 (Jamie Novak): on the way to a tendril a goliath stood in the miner's path, still (no player about, so its
/// AI is off), and the miner walked into it 530 times over 86 seconds and never shot it. Both hands were full, its compact pickaxe in one and
/// space cash from a ruin in the other, and the accelerator in its bag, flat: one put away empties (empty_if_not_held()) and charges only
/// in the hand, and the shot at an animal (try_shoot_at(), goals/anomalies.dm) passed a flat gun over. Reproduced in head_37a7 run2 (Avery
/// Solano, 88 s): the kit's accelerator here is emptied as one put away after a fight is, with no reload under way to fill it again.
/datum/bot_scenario/bm5_goliath_in_the_way_hands_full
	name = "mining: a goliath stood in the way, both hands full and the accelerator in the bag, the miner frees a hand and shoots"
	desc = "A tunnel with a goliath standing still in it between the miner and where it's going; a pick in one hand, cash in the other, the accelerator in the bag. Something goes away, the accelerator comes out, and the goliath is shot."
	job = "Shaft Miner"
	kit_hands = list(/obj/item/pickaxe/mini, /obj/item/stack/spacecash/c100)
	kit_backpack = list(/obj/item/gun/energy/kinetic_accelerator)
	time_limit = 20 SECONDS
	layout = list(
		"##########",
		"#B..y...X#",
		"##########")
	var/mob/living/simple_animal/hostile/asteroid/goliath/goliath

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/setup()
	goliath = new(first_marker("y"))
	goliath.toggle_ai(AI_OFF)
	place("y", goliath)

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/post_spawn()
	var/obj/item/gun/energy/kinetic_accelerator/KA = brain.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
	if(KA)
		deltimer(KA.recharge_timerid) //the kit's own reload, under way since it was made, would fill it again in the bag
		KA.overheat = FALSE
		KA.empty() //flat in the bag, as one is after it's put away

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("X"))

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(goliath) || goliath.stat == DEAD || goliath.health < goliath.maxHealth || bot_transcript_said("at the goliath"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/on_timeout()
	fail_reason = "never shot the goliath in its way"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/release_run()
	if(goliath)
		qdel(goliath)
		goliath = null
	. = ..()

/// Bot Shift night4 run10, Harper Nwosu: a cursed Russian revolver off a ruin in its hand, and it pulled the trigger at a watcher a hundred
/// times in nine seconds. The revolver won't fire at anyone but whoever holds it.
/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/russian_revolver
	name = "mining: a goliath in the way and a cursed Russian revolver in its hand, the miner shoots it with the accelerator instead"
	desc = "As the goliath in the tunnel with both hands full, a cursed Russian revolver in one of them. That won't fire at the goliath: the accelerator comes out and the goliath is shot."
	kit_hands = list(/obj/item/gun/ballistic/revolver/russian/soul, /obj/item/stack/spacecash/c100)

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/russian_revolver/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("firing the cursed Russian revolver"))
		fail_reason = "pulled the cursed Russian revolver's trigger at the goliath"
		return BOT_GYM_FAIL
	if(QDELETED(goliath) || goliath.stat == DEAD || goliath.health < goliath.maxHealth)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The same on the way to a tendril (the goal Jamie Novak was on): the tendril at the tunnel's far end, the goliath stood in between.
/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/tendril
	name = "mining: a goliath stood in the way to a tendril, both hands full, the miner shoots it rather than walk into it"
	desc = "As the goliath in the tunnel with both hands full, the miner on its way to a necropolis tendril past it."
	layout = list(
		"#############",
		"#B..y......X#",
		"#############")
	var/obj/structure/spawner/lavaland/tendril

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/tendril/setup()
	..()
	tendril = new(first_marker("X"))
	place("X", tendril)

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/tendril/make_goal()
	return new /datum/bot_goal/tendril_raid(tendril)

/datum/bot_scenario/bm5_goliath_in_the_way_hands_full/tendril/release_run()
	if(tendril)
		qdel(tendril)
		tendril = null
	. = ..()

/// head_for_ruin/finish() counted a walk within six tiles of its target as there: right for a ruin, looked over from that far, wrong for a
/// trek (trek_to), which is to the spot. One that ended "no way on" two to six tiles short reported success, so its call for help when
/// stranded (trek_to/on_give_up()) never came and the miner's round went on from the rock face (found with the shelter dig-out, dd5b44d7).
/datum/bot_scenario/bm5_trek_short_is_not_there
	name = "mining: a trek across the rock that ends short of where it was going, behind a wall it can't dig, isn't counted as there"
	desc = "Off over the rock to a spot four tiles on, with a wall in the way that no pick goes through. It gets as close as it can and gives the trek up: not two tiles short and calling it arrived."
	job = "Shaft Miner"
	kit_backpack = list(/obj/item/pickaxe)
	time_limit = 60 SECONDS
	layout = list(
		"#######",
		"#B..#X#",
		"#######")

/datum/bot_scenario/bm5_trek_short_is_not_there/make_goal()
	return new /datum/bot_goal/trek_to(first_marker("X"))

/datum/bot_scenario/bm5_trek_short_is_not_there/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("goal /datum/bot_goal/trek_to succeeded"))
		fail_reason = "counted as there at [bot_coord(get_turf(bot))], [get_dist(bot, first_marker("X"))] tiles short, behind the wall"
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/trek_to"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift fixes_after_1202b run7 and run11 (Reese Tanaka, Max Adeyemi): back aboard from a space trip, the jetpack on, the backpack left
/// where it was swapped for it. take_back_bag() started the walk to it afresh at every look (pursue(), five times a second), each before the
/// last one's first step, and the engineers stood 83 s and 67 s on one tile. Asked as often here. It passes on the old code too (a walk in
/// the gym steps at once; one in a shift stops a moment first, and the next look started it again), so it stands guard on the walk and the
/// bag going back on.
/datum/bot_scenario/bm5_back_for_the_bag
	name = "space: back aboard with the jetpack on, it walks over to the backpack it left and puts it back on"
	desc = "Back from a trip out, a jetpack on its back and its backpack left on the floor down the room. Asked about the bag five times a second, as the exploring duty asks: it walks over, takes the jetpack off and wears the backpack again."
	job = "Station Engineer"
	time_limit = 30 SECONDS
	layout = list(
		"############",
		"#B........K#",
		"############")
	var/obj/item/storage/backpack/bag
	var/asking = TRUE

/datum/bot_scenario/bm5_back_for_the_bag/post_spawn()
	var/obj/item/old = bot.back
	if(old)
		bot.dropItemToGround(old)
		qdel(old)
	bag = new /obj/item/storage/backpack/industrial(first_marker("K"))
	bot.equip_to_slot_or_del(new /obj/item/tank/jetpack/oxygen(bot), ITEM_SLOT_BACK)
	brain.stashed_bag = WEAKREF(bag)
	brain.back_from_space = TRUE
	ask_again()

/// The duty's look, five times a second
/datum/bot_scenario/bm5_back_for_the_bag/proc/ask_again()
	if(!asking || QDELETED(brain) || !brain.stashed_bag)
		return
	brain.take_back_bag()
	addtimer(CALLBACK(src, PROC_REF(ask_again)), 2)

/datum/bot_scenario/bm5_back_for_the_bag/make_goal()
	return null

/datum/bot_scenario/bm5_back_for_the_bag/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.back == bag)
		asking = FALSE
		log_line("the backpack's back on, [get_dist(bot, first_marker("K"))] tiles from where it lay")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5_back_for_the_bag/on_timeout()
	asking = FALSE
	fail_reason = "never got the backpack back on: at [bot_coord(get_turf(bot))], back [bot.back], [get_dist(bot, first_marker("K"))] tiles from it"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5_back_for_the_bag/release_run()
	asking = FALSE
	. = ..()

/// Bot Shift fixes_after_1202 run1 (Toni Achebe): the Ripley's pilot out on Lavaland breathed the air through the open cockpit, its mask on
/// and its tank in a pocket: the pilot's air check (mind_air_supply(), goals/mech_pilot.dm) opened the valve only in air that can't be
/// breathed, and Lavaland's could, miasma and all. A flesh-eating virus inside a minute, 229 brute, dead in the outpost. Station-wide (it
/// needs Lavaland): run by name with MAP=hippiestation.
/datum/bot_scenario/bm5_open_cockpit_on_its_tank
	name = "mining: the Ripley's pilot out on Lavaland breathes from its tank, not the air through the open cockpit"
	desc = "In the Ripley on Lavaland's open ground, mask on and a tank in its pocket, the air out there breathable but carrying miasma. The valve's opened: nobody breathes Lavaland's air on purpose."
	job = "Shaft Miner"
	station_wide = TRUE
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/obj/mecha/working/ripley/ripley
	/// Looks it's had in the cockpit with no tank on
	var/breathing_outside = 0

/datum/bot_scenario/bm5_open_cockpit_on_its_tank/post_spawn()
	var/obj/docking_port/stationary/away = SSshuttle.getDock("mining_away")
	var/turf/out
	if(away)
		for(var/turf/open/T in range(12, get_turf(away)))
			var/area/A = T.loc
			if(A.outdoors && !is_blocked_turf(T, TRUE) && !bot_turf_is_deadly(T))
				out = T
				break
	if(!out)
		not_applicable = TRUE
		return
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_LPOCKET)
	ripley = new /obj/mecha/working/ripley/mining_roundstart(out)
	bot.forceMove(out)
	ripley.moved_inside(bot)
	// Its brain's own air check, as on a shift: a scripted gym bot's goes straight to manage_internals(), past the pilot's override
	brain.gym_scripted = FALSE
	brain.next_air_check_time = INFINITY

/datum/bot_scenario/bm5_open_cockpit_on_its_tank/make_goal()
	return null

/datum/bot_scenario/bm5_open_cockpit_on_its_tank/check()
	if(not_applicable)
		log_line("not applicable: no Lavaland ground by the mining dock on this map")
		return BOT_GYM_PASS
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.in_mech() != ripley)
		fail_reason = breathing_outside ? "breathed the air through the open cockpit [breathing_outside] s, then climbed out" : "setup: not in the Ripley"
		return BOT_GYM_FAIL
	// Breathable by the check, and the miasma it doesn't weigh: set in the same tick as the check, since Lavaland's planetary turfs are
	// filled back with Lavaland's own air (which is often not breathable, and then the old code opened the valve too)
	var/turf/here = get_turf(ripley)
	var/datum/gas_mixture/air = here.return_air()
	air.parse_gas_string("o2=22;n2=82;miasma=4;TEMP=293.15")
	if(!brain.air_is_breathable())
		fail_reason = "setup: the air set isn't breathable by the check"
		return BOT_GYM_FAIL
	brain.mind_air_supply() //the pilot's air check, once a second as the brain makes it
	if(bot.internal)
		log_line("on [bot.internal], the air out there [brain.air_is_breathable() ? "breathable by the check" : "not breathable"]")
		return BOT_GYM_PASS
	if(++breathing_outside >= 3)
		fail_reason = "breathed the air through the open cockpit [breathing_outside] s, miasma and all"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bm5_open_cockpit_on_its_tank/on_timeout()
	fail_reason = "breathing Lavaland's air through the open cockpit: [brain.air_is_breathable() ? "breathable by the check, miasma and all" : "not breathable"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm5_open_cockpit_on_its_tank/release_run()
	if(ripley)
		if(ripley.occupant)
			ripley.go_out()
		qdel(ripley)
		ripley = null
	. = ..()

