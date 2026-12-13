// Mining: a Shaft Miner kits out at the dock, takes the shuttle down to Lavaland, works outwards from the base with a
// scanner and a pick, and comes back with a full satchel for the ore redemption machine, which feeds the ore silo every
// lathe on the station draws on.
//
//  - the kit is in the miners' lockers: a pick, the automatic scanner, a kinetic accelerator. The mask and tank are in the
//    survival box the job starts with. Every bit of that is what a player takes.
//  - the shuttle: the console aboard sends it, the one at the dock calls it (computer/shuttle Topic(), "move"). It only runs
//    between the two docks here; the bridge and the aux base have consoles of their own that are nothing to do with this.
//  - the scanner (mineral_scan_pulse(), adv_mining_scanner) shows the ore a few tiles round the miner, through the rock.
//    Plain rock looks the same as rock with ore in it, so ore nobody has scanned isn't known about: a miner walks to a rock
//    face it hasn't tried, pulses the scanner there and digs out what comes up. A seam inside the rock is tunnelled to.
//  - gibtonite shows up on the scanner too, and it goes off when it's dug: left alone.
//  - ore is picked up by walking over it, with the satchel on the belt or in a pocket (bag/ore Pickup_ores()), so a dug
//    tile gets stepped on before the next one is started.
//  - the machine takes ore off the floor on its input side (ore_redemption/process()), and clicking the machine with a
//    satchel does nothing, so a miner stands there and empties the satchel at its feet (storage quick_empty()).
//
// How a miner comes to do this: the mining duty (/datum/bot_duty/mining, try_start() below) is the Shaft Miner's job, at the station and on
// Lavaland alike, and every goal of the round ends with continue_mining_round(), which asks it again a tick later. It is also the one place
// that decides which way the shuttle goes, so the two ends have to agree: whatever sends a miner home from Lavaland (head_back_reason())
// must be something the station side will not send it straight down again with (tank, health), and a trip that comes to nothing makes it
// rest up for a while (note_trip_home(), miner_resting()). The shelter_from_storm duty is Lavaland's urgent one. mind_fauna() runs from the
// brain's process() and shoots the wildlife whatever the miner is doing. The other files of the area hang off try_start(): mining_points.dm
// (voucher, points, vendor), mining_mech.dm (the Ripley), goliath_plates.dm, megafauna.dm and necropolis.dm (the bold ones).

/// Ore in the satchel at which a miner calls that a load (it holds 50, and a wall can give five at once).
#define BOT_MINER_LOAD 44
/// How long a miner stays down there before going back with whatever it has.
#define BOT_MINER_TRIP_LIMIT (15 MINUTES)
/// How far a miner goes looking for rock it hasn't tried, in steps from where it stands.
#define BOT_MINER_PROSPECT_REACH 1500
/// How far from the dock a miner will work: half a minute's warning of a storm is about this far at a run. They went on to the
/// next rock face and the next one until a storm caught them a hundred tiles from any roof.
#define BOT_MINER_RANGE 45
/// Share of its health below which a miner heads back to base.
#define BOT_MINER_HURT 0.5
/// A roof this near is run for, not sheltered from with a capsule.
#define BOT_MINER_NEAR_COVER 8
/// How far across the outpost, under its roof, somebody waiting out an ash storm walks for something (the suit storage, the Ripley).
#define BOT_STORM_INDOOR_WALK 16
/// Suffocation damage at which it does the same: something's wrong with the tank or the mask, and the base has air.
#define BOT_MINER_SHORT_OF_BREATH 20
/// How long a seam stays crossed off once a miner has found it can't be got at.
#define BOT_MINER_SEAM_REST (5 MINUTES)
/// Sheets of something in the silo that answer a request for it.
#define BOT_MINER_ENOUGH_SHEETS 30
/// Looks at a beast near the rock face that don't come to a shot before the miner goes on digging beside it.
#define BOT_MINER_BEAST_LOOKS 12
/// Sand a miner digs at one stop, when somebody is short of glass.
#define BOT_MINER_SAND_LOAD 20
/// How far the automatic scanner from the locker reads, and a manual one (the whole screen).
#define BOT_MINER_SCANNER_RANGE 4
#define BOT_MINER_MANUAL_SCANNER_RANGE 7
/// Shots at a beast with its health not moving before a miner leaves it alone, and for how long.
#define BOT_MINER_FUTILE_SHOTS 12
#define BOT_MINER_FUTILE_REST (3 MINUTES)
/// How many looks (a second apart) a miner gives itself to get up and pick its things up after a landing before the round goes on, and how
/// long a thing it dropped counts as still to be picked up.
#define BOT_MINER_GET_UP_LOOKS 12
#define BOT_MINER_GET_UP_MEMORY (30 SECONDS)
/// How long the round leaves a miner's gear alone after it found none to be had.
#define BOT_MINER_GEAR_REST (2 MINUTES)
/// How many looks (a look is two seconds at the console) a miner gives the shuttle in use at the other end before it calls it over anyway, and
/// how many it holds the shuttle for somebody on their way aboard.
#define BOT_MINER_WAIT_LOOKS_FAR 30
#define BOT_MINER_WAIT_LOOKS_BOARDING 15
/// A miner that's landed on Lavaland stays this long before it goes home for a tank that's under half but not running out. The tank is
/// seen to before it goes down (the end of the mining duty's try_start()), so this is only for a tank that lost its air on the way.
#define BOT_MINER_MIN_STAY (2 MINUTES)
/// A trip home shorter than this, for no reason a miner has up there, was no trip: the shuttle went down and came straight back. Bot Shift
/// batch bm5_ev1: 64 sends of the shuttle within 3 s of arriving, 50 z-level ping-pongs in 12 shifts, one miner changing z-level 18 times in
/// 4 minutes (run7 Val Castillo).
#define BOT_MINER_SHORT_TRIP (2 MINUTES)
/// head_back_reason()'s answer for a tank under half.
#define BOT_MINER_TANK_LOW "its tank is under half"
/// A miner's first load comes before anything bold (a ruin, a tendril): until it has handed that in at the machine, or the shift is this old
/// (ore too far or too thin to ever make a load), see miner_ore_first(). Bot Shift batches fin1205b and fin1205c: the lone Shaft Miner of every
/// shift was out exploring a ruin in its first minute (it's the first bot made, so the test run's explorer), and 7 of 12 in fin1205c were dead
/// or sent home before a single ore reached the machine: Max Adeyemi 2:51, Bailey Rourke 8:37 and 8:43 (a goliath and watchers at the
/// same ruin), Sasha Brennan 8:53, Robin Castellanos found every ruin walled off and rode home with nothing dug.
#define BOT_MINER_FIRST_LOAD_BY (25 MINUTES)
/// What it rests up at the station after a trip cut short: this, doubled for each short trip in a row, up to the longest.
#define BOT_MINER_REST_BASE (2 MINUTES)
#define BOT_MINER_REST_LONGEST (8 MINUTES)

/// Materials somebody at a lathe has said they're short of: material -> when they said so (goals/lathe_work.dm). Miners dig
/// these first when the scanner shows a choice, and nothing beyond that: ore is where it is.
GLOBAL_LIST_EMPTY(bot_wanted_minerals)
/// What ore each kind of seam gives, for telling a wanted seam when one comes up on the scanner.
GLOBAL_LIST_INIT(bot_seam_materials, list(
	/turf/closed/mineral/iron = MAT_METAL,
	/turf/closed/mineral/uranium = MAT_URANIUM,
	/turf/closed/mineral/diamond = MAT_DIAMOND,
	/turf/closed/mineral/gold = MAT_GOLD,
	/turf/closed/mineral/silver = MAT_SILVER,
	/turf/closed/mineral/titanium = MAT_TITANIUM,
	/turf/closed/mineral/plasma = MAT_PLASMA,
	/turf/closed/mineral/bananium = MAT_BANANIUM,
	/turf/closed/mineral/bscrystal = MAT_BLUESPACE,
))

/datum/bot_brain
	/// Ore it has dug this shift, for the shift report.
	var/ores_mined = 0
	/// Ore it has emptied at the redemption machine, for the shift report.
	var/ores_delivered = 0
	/// Rides down to the mine this shift (counted as the shuttle lands).
	var/ore_trips = 0
	/// When this miner stepped off the shuttle.
	var/mining_since = 0
	/// Why it's on its way up from Lavaland, in words (head_back_reason()), for note_trip_home() to judge the trip by when it lands.
	var/mining_home_reason
	/// The reason "heading back up" was last said for, so it's said once a trip home and not at every look while the miner waits for the ride
	/// (one miner wrote 256 lines of it in a shift: Bot Shift batch bm5_after_1 run7).
	var/mining_home_said
	/// Trips home in a row that were cut short (note_trip_home()), and until when it stays up after the last one.
	var/mining_short_trips = 0
	/// The last trip home was for a tank under half, and how many looks in a row it has found nothing up here to fill it with.
	var/mining_came_for_air = FALSE
	var/mining_air_unfilled = 0
	var/mining_rest_until = 0
	/// Rock faces it has already scanned from: turf -> TRUE.
	var/list/mining_scanned
	/// Seams it couldn't get to: turf -> when it's worth another look.
	var/list/mining_dead_seams
	/// The storm it last tried its capsule against.
	var/datum/weather/capsule_tried_on
	/// Until when the round leaves the miner's gear alone: nothing to be had for it just now (dress_for_lavaland on_give_up, a locker with none).
	var/mining_gear_blocked_until = 0
	/// Beasts (REF) it is shooting: list(their health at the last scratch, shots since, the shot clock at the last look) (watch_fauna_fight()), and
	/// the ones it has stopped shooting, until when.
	var/list/fauna_watch
	var/list/fauna_futile_until

/datum/bot_brain/proc/is_miner()
	return work_role() == "Shaft Miner"

/// A miner that hasn't yet handed in a load of ore: its job comes first, and ruins and tendrils wait for a first load at the machine (the
/// explore and tendril duties ask), as they would for a player who has just got their kit and the points to show for it. Lifted once the
/// first load is in, or the shift is 25 minutes old (BOT_MINER_FIRST_LOAD_BY) so that a miner that can't find ore isn't kept from the rest.
/datum/bot_brain/proc/miner_ore_first()
	if(!is_miner() || ores_delivered >= BOT_MINER_LOAD)
		return FALSE
	return world.time < SSticker.round_start_time + BOT_MINER_FIRST_LOAD_BY

/datum/bot_brain/proc/on_lavaland()
	return is_mining_level(my_z()) || gym_run?.lavaland_stand_in //from inside an exosuit its own z is 0 (goals/mech_pilot.dm), and the Ripley's pilot is out there too

/// A gym arena that's out on Lavaland as far as the bot's concerned. Arenas are built on a reserved level, not the mining one.
/datum/bot_scenario/var/lavaland_stand_in = FALSE

/datum/bot_brain/proc/ore_satchel()
	for(var/obj/item/storage/bag/ore/bag in owner)
		return bag
	return find_carried_tool(/obj/item/storage/bag/ore)

/datum/bot_brain/proc/ore_in_satchel()
	. = 0
	var/obj/item/storage/bag/ore/bag = ore_satchel()
	if(!bag)
		return
	for(var/obj/item/stack/ore/O in bag)
		. += O.amount

/datum/bot_brain/proc/satchel_full()
	return ore_in_satchel() >= BOT_MINER_LOAD

/// The first thing on the miner's list it hasn't got: all of it from the lockers at the dock, or lying about the base.
/datum/bot_brain/proc/miner_missing_gear()
	if(!find_carried_tool(/obj/item/pickaxe))
		return /obj/item/pickaxe
	if(!find_carried_tool(/obj/item/t_scanner/adv_mining_scanner) && !find_carried_tool(/obj/item/mining_scanner))
		return /obj/item/t_scanner/adv_mining_scanner
	if(!find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
		return /obj/item/gun/energy/kinetic_accelerator
	if(!find_carried_tool(/obj/item/survivalcapsule))
		return /obj/item/survivalcapsule
	return null

/// Dressed for the surface: a mask and a tank it can reach. It isn't a vacuum down there, just thin, bad air. Not a tank only held in a hand:
/// hands get emptied for the next thing, or knocked empty. A miner with nowhere on it for its tank but a hand counted itself ready, went down
/// with it, had it knocked out of the hand as the shuttle set off, and stood at the outpost with no air to work in (bugs1112a run7).
/datum/bot_brain/proc/ready_for_lavaland()
	var/obj/item/clothing/mask/mask = owner.wear_mask
	if(!istype(mask) || !(mask.clothing_flags & MASKINTERNALS))
		return FALSE
	for(var/obj/item/tank/internals/tank in owner)
		if(bot_tank_breathable(tank) && (!owner.is_holding(tank) || tank.w_class > WEIGHT_CLASS_SMALL))
			return TRUE //worn, or a big one carried with its valve open (it has nowhere else to go: goals/tank_dispenser.dm)
	return FALSE

/// How far this miner's scanner reads, or 0 without one: the best of what it's carrying. The locker's automatic one reads four
/// tiles, and the one the vendor sells for points (goals/mining_points.dm) the whole screen.
/datum/bot_brain/proc/mining_scan_range()
	if(find_carried_tool(/obj/item/mining_scanner))
		return BOT_MINER_MANUAL_SCANNER_RANGE
	. = 0
	for(var/obj/item/t_scanner/adv_mining_scanner/S in owner.GetAllContents(/obj/item/t_scanner/adv_mining_scanner))
		. = max(., S.range)

// ---------------------------------------------------------------------------------------------
// The round
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/mining
	name = "mining"
	jobs = list("Shaft Miner")
	interval_min = 20
	interval_max = 60
	storm_aware = TRUE

/datum/bot_duty/mining/next_look(datum/bot_brain/bot)
	return rand(interval_min, interval_max) //once it has started, the next thing follows straight on, slacker or not

/// The mining round, on either level, the one place that decides what a miner does next and which way the shuttle goes.
/// On Lavaland: dress, plates, the Ripley, a reason to go home (head_back_reason()), the boss, else dig. At the station: ore to deliver, the Ripley's chores,
/// points, then the gear, the tank, the rest after a short trip (miner_resting()) and the ride down. Both ends must agree on what is fit to go down
/// (tank, health): see head_back_reason().
/datum/bot_duty/mining/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(bot.on_lavaland())
		// An ash storm on, or on its way: nothing to a pilot (goals/mining_mech.dm). Out in it, the shelter duty has it. Under a roof, it
		// waits the storm out (shelter_from_storm below) and only what can be done indoors is done meanwhile: dressed, and the Ripley's
		// pilot into the Ripley.
		var/storm = !bot.in_mech() && bot_storm_over(bot.my_z())
		if(storm && bot.out_in_the_open())
			return FALSE
		// Not on its feet yet (the landing knocks down whoever isn't buckled, and what they hold goes on the floor): nothing is decided from the
		// floor. A look that fell in those seconds sent it to dress with no hands to do it with ("can't get the oxygen tank into a hand to put it
		// on"), left the gear alone for two minutes, and sent the shuttle home 17 s after it landed (the miner trips gym, one run in four).
		if(bot.still_getting_up())
			return FALSE
		// Down here with no mask on or no tank on it: on with them, out of its bag, or back up for them. Nothing out on the rock is taken on in
		// this air without them (assign_goal()), and the miner whose tank was knocked out of its hand on the shuttle asked for the next rock
		// face 63 times from the outpost, turned down every time (bugs1112a run7).
		if(!bot.ready_for_lavaland())
			if(world.time >= bot.mining_gear_blocked_until && bot.assign_goal(new /datum/bot_goal/dress_for_lavaland()))
				return TRUE
			if(storm)
				return FALSE //the ride up for them waits for the storm to pass, like the rest
			if(bot.mining_home_said != "no mask or tank")
				bot_log(bot, "heading back up: no mask or tank on me")
				bot.mining_home_said = "no mask or tank"
			bot.mining_home_reason = "no mask or tank"
			return bot.assign_goal(new /datum/bot_goal/ride_mining_shuttle("mining_home"))
		// The explorer suit out of the outpost's suit storage, as the exploring trip does it. Only that trip went for it, and two miners of
		// three dug in their jumpsuits all shift (Bot Shift batch hood_sweep2, 2026-12-12).
		if(bot.explorer_suit_on(storm)) //goals/exploring.dm
			return TRUE
		// The pilot landed in a storm with the Ripley aboard: Charlie Vasquez stood on the shuttle beside it for the whole storm, held by the
		// shelter duty (the user's round, 2026-12-02). In it, the ash is nothing (ash_storm/is_ash_immune()), and out it goes.
		if(storm)
			return bot.storm_proof_ride() && bot.mech_mining_on_lavaland()
		if(bot.try_goliath_plates()) //goals/goliath_plates.dm: a goliath it killed, its hide onto the Ripley or the suit
			return TRUE
		if(bot.mech_mining_on_lavaland()) //goals/mining_mech.dm: the mech miner, in the Ripley
			return TRUE
		// Nothing to dig or shoot with: a pick lying about the outpost, or back up to the lockers for one. A miner tagged along with a friend
		// straight off the arrivals shuttle, went out to the rock with a flashlight, and a watcher killed it (Bot Shift batch real_b79_drake
		// run2, Micah Pemberton).
		if(!bot.in_mech() && !bot.find_carried_tool(/obj/item/pickaxe) && !bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
			if(world.time >= bot.mining_gear_blocked_until)
				var/datum/bot_goal/acquire_item_type/fetch = new()
				fetch.item_type = /obj/item/pickaxe
				fetch.lawful = TRUE
				fetch.under_a_roof = TRUE
				if(bot.assign_goal(fetch))
					return TRUE
				bot.mining_gear_blocked_until = world.time + BOT_MINER_GEAR_REST
			if(bot.mining_home_said != "no pick or gun")
				bot_log(bot, "heading back up: no pick or gun on me")
				bot.mining_home_said = "no pick or gun"
			bot.mining_home_reason = "no pick or gun"
			return bot.assign_goal(new /datum/bot_goal/ride_mining_shuttle("mining_home"))
		var/why_home = bot.head_back_reason()
		if(!why_home && bot.satchel_full())
			if(bot.try_fill_ore_box()) //goals/mining_ore_box.dm
				return TRUE
			why_home = bot.head_back_reason() //no box to be had after all. Up it goes with the satchel
		if(why_home)
			// A tank that's low is filled at the outpost's canister or rack before it's a reason to go up for one
			if(why_home == BOT_MINER_TANK_LOW && (bot.swap_to_fresh_tank() || bot.try_refill_internals_round() || bot.try_tank_dispenser()))
				return TRUE
			if(bot.mining_home_said != why_home)
				bot_log(bot, "heading back up: [why_home] ([bot.mining_state_line()])")
				bot.mining_home_said = why_home
			// Far out and hurt, or nearly out of air, with a jaunter: through it, not the long walk. A hunter broke off a drake fight at 44 health
			// and set off on foot for a shuttle a hundred tiles off. Its emergency tank ran dry on the way and it choked (Bot Shift, 2026-12-12).
			var/obj/docking_port/stationary/dock = bot_mining_dock(bot.my_z())
			if(dock && get_dist(bot.owner, dock) > 50 && (bot.owner.health < bot.owner.maxHealth * BOT_MINER_HURT || bot.tank_running_out()) && bot.jaunt_out("heading back up far from the shuttle: [why_home]"))
				return TRUE
			bot.mining_home_reason = why_home
			if(bot.try_bring_ore_box_home(why_home)) //the box it's been filling goes aboard first
				return TRUE
			// No path back to the shuttle (out of the Ripley on the far side of rock, or the way shut): dug back, not stood about
			return bot.assign_goal(new /datum/bot_goal/ride_mining_shuttle("mining_home")) || bot.dig_out_for_air()
		bot.mining_home_said = null //nothing sends it up now: the next reason is a new trip home, and said
		if(bot.megafauna_hunter() && (bot.try_mining_points() || bot.megafauna_errand())) //goals/megafauna.dm: the outpost's vendor, then the GPS and the hunt
			return TRUE
		// A tendril it has seen, between loads as well: the duty's own look comes only when it's at its ease, and a miner's always at a rock
		// face. No raid started in seven Bot Shifts (ground1, route1, route2, 2026-12-09) and with none, no necropolis chest and no gear out of one.
		var/datum/bot_duty/tendril_raid/raid = bot_duty_of(/datum/bot_duty/tendril_raid)
		if(raid?.try_start(bot))
			return TRUE
		return bot.assign_goal(new /datum/bot_goal/mine_ore())
	if(!is_station_level(bot.my_z()))
		return FALSE
	if(bot.ore_in_satchel())
		return bot.assign_goal(new /datum/bot_goal/deliver_ore())
	if(bot.try_deliver_ore_box()) //goals/mining_ore_box.dm
		return TRUE
	if(bot.mech_station_chores()) //goals/mining_mech.dm: the Ripley's box to the ore machine, its charger
		return TRUE
	if(bot.try_mining_points()) //goals/mining_points.dm: the voucher, the points in the machine, the vendor
		return TRUE
	bot.ask_for_diamond_drill() //goals/mech_upgrade.dm: Science asked for the Ripley's diamond drill, once a shift
	if(bot_going_home_soon())
		return FALSE //nobody sets off for the mine with the shuttle on its way
	// Too hurt for the mine is too hurt to go back down to it: Medbay first. Lavaland sent it home for it (time_to_head_back()) and the
	// station sent it straight back down, so it rode the shuttle there and back every two seconds (31 trips for one miner at 24-35 health,
	// who suffocated aboard: audit batch bm_final3 run2; 20 to 74 instant send-backs a batch since play1114b).
	if(bot.miner_unfit_for_the_mine())
		return bot.try_seek_medbay_healing() //goals/self_heal.dm; if it won't go, it doesn't go down either
	if(world.time < bot.mining_gear_blocked_until)
		return FALSE
	var/needed = bot.miner_missing_gear()
	if(needed)
		var/datum/bot_goal/acquire_item_type/fetch = new()
		fetch.item_type = needed
		fetch.lawful = TRUE
		if(!bot.assign_goal(fetch))
			bot.mining_gear_blocked_until = world.time + BOT_MINER_GEAR_REST
			return FALSE
		return TRUE
	// Up from a trip that came to nothing: not straight back down (note_trip_home()), nor dressed for it until the rest is over. Dressed
	// first, it had the tank out of the bag into a hand, put it away between jobs (tidy_hands()), out again at the next look, 21 times in
	// two rests (Bot Shift blockers9 run11, Avery Solano, 03:47:41 and 03:48:21).
	if(bot.miner_resting())
		return FALSE
	if(!bot.ready_for_lavaland())
		// Not dressed for a ride it has just found no way to: the tank out of the bag into a hand, put away between jobs (tidy_hands()), out
		// again at the next look, 39 times in a few minutes (Bot Shift batch fin1205b run4, Reese Tanaka, new to the job and shut off from the
		// shuttle's console, "no way into where the mining shuttle console is a minute ago").
		if(bot.mining_ride_turned_down())
			return FALSE
		return bot.assign_goal(new /datum/bot_goal/dress_for_lavaland())
	if(bot.mech_take_down()) //goals/mining_mech.dm: the Ripley aboard first, while the shuttle's in
		return TRUE
	// A tank under half is filled before it goes down: head_back_reason() sends a miner home at half, and up here it went down on anything
	// over a quarter (tank_running_out()), so a tank at 40% rode the shuttle there and back every twenty seconds. The mech miner, its Ripley
	// left aboard, did it every nine seconds on a near-empty one (the filmed miner, 2026-11-30): mech_take_down() tops the tank up, but not
	// with the Ripley already aboard.
	if(!bot.tank_needs_refill())
		bot.mining_came_for_air = FALSE
		bot.mining_air_unfilled = 0
	else
		// A fuller tank in its bag or hands is put on in place of the worn one first, as anybody would (goals/refill_internals.dm)
		if(bot.swap_to_fresh_tank() || bot.mech_top_up_tank() || bot.try_refill_internals_round() || bot.try_tank_dispenser())
			bot.mining_air_unfilled = 0
			return TRUE
		if(bot.tank_running_out())
			return FALSE //nowhere to fill it just now: not down there on what's left
		// Up here for air and none to be had up here either: not straight back down on the same half tank that sent it home (it came and went
		// every two and a half minutes, the outpost no better than the station). It rests, twice as long each time round, and looks again.
		if(bot.mining_came_for_air)
			bot.mining_air_unfilled++
			bot.mining_rest_until = world.time + min(BOT_MINER_REST_BASE << (bot.mining_air_unfilled - 1), BOT_MINER_REST_LONGEST)
			bot_log(bot, "came up for air and there's none to be had up here: resting before I try again")
			return FALSE
		// Over a quarter, and nowhere up here that it can get to (the dock on Hippie Station has no canister by its own doors): down it goes,
		// and the outpost's canister is where it fills it, looked at first when Lavaland says the tank is low (try_start(), above)
		bot.no_refill_canister_until = world.time + 1 MINUTES
	return bot.assign_goal(new /datum/bot_goal/ride_mining_shuttle("mining_away"))

/// Up from a trip that came to nothing, and not due back down yet: see note_trip_home().
/datum/bot_brain/proc/miner_resting()
	return world.time < mining_rest_until

/// Whether it has found no way into where the shuttle's console is, lately: the ride down would be turned down for a minute and more
/// (assign_goal(), bot_goals.dm), the console being the one the goal would set out for (ride_mining_shuttle/resolve_target()).
/datum/bot_brain/proc/mining_ride_turned_down()
	var/atom/console = (bot_mining_shuttle_at("mining_home") || bot_aboard_mining_shuttle(owner)) ? bot_mining_shuttle_console() : bot_mining_dock_console(my_z())
	return console && no_way_in_lately(console)

/// Called as a miner lands at the station from the mine: whether the trip was one. A miner that went down and was back inside two minutes,
/// for no reason it could have had up there (it's the gear, the tank, nothing at all), has made a trip that shouldn't be repeated at once:
/// it rests up here, twice as long after each one in a row, and says so. A full satchel, the shift ending and a boss's chest are reasons, and a
/// trip for one of those is a trip however short. Hurt is not one when the trip was short: patched up at the station (self_heal) and sent
/// down again at 95%, a miner losing 80 health a ride (the whole crew was dying that shift) came straight back for another patching, fourteen
/// z-level changes in two minutes, until it died (Bot Shift batch bm5_before_1 run12, Marlow Singh, 37:42-39:55).
/datum/bot_brain/proc/note_trip_home()
	megafauna_loot_home = FALSE //home with it: only the hunt duty cleared this, up to a minute on, and it sent the miner down and straight back up in the meantime
	// The explorer's trip is over too. Only show_off_spoils() cleared its clock, with finds to show: home without any, a miner out exploring
	// landed on its next mining trip with the clock long run out (explore_time_up()), and the exploring round sent it straight back up, twice
	// in a row (Bot Shift blockers9 run11, Avery Solano: 20 s and 17 s down there).
	exploring_since = 0
	var/why = mining_home_reason
	mining_home_reason = null
	mining_home_said = null
	mining_came_for_air = (why == BOT_MINER_TANK_LOW)
	var/stayed = mining_since ? world.time - mining_since : BOT_MINER_SHORT_TRIP
	var/static/list/real_reasons = list("a full satchel", "a full ore box", "the shift is ending", "a boss's chest to show off", "been down there long enough")
	if(stayed >= BOT_MINER_SHORT_TRIP || (why in real_reasons))
		mining_short_trips = 0
		return
	mining_short_trips++
	var/rest = min(BOT_MINER_REST_BASE << (mining_short_trips - 1), BOT_MINER_REST_LONGEST)
	mining_rest_until = world.time + rest
	bot_log(src, "back up after [round(stayed / 10)] s down there ([why || "no reason noted"]): resting [round(rest / 600, 0.1)] min before going down again")
	bot_tally("short mining trips")

/// Whether the emergency shuttle is on its way or here.
/proc/bot_going_home_soon()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	return E && (E.mode == SHUTTLE_CALL || E.mode == SHUTTLE_DOCKED || E.mode == SHUTTLE_IGNITING)

/// Where it stands, for the log whenever it turns for home: health, breath, ore, the tank and how long it has been down there. The ride
/// home had no reason logged, and the ping-pong of Bot Shift batch bm5_ev1 could only be guessed at from outside.
/datum/bot_brain/proc/mining_state_line()
	var/obj/item/tank/internals/tank = eva_tank()
	return "[round(owner.health)] health, oxy [round(owner.getOxyLoss())], [ore_in_satchel()] ore, [tank ? "[round(tank.air_contents.return_pressure())] kPa in [tank]" : "no tank"], [mining_since ? round((world.time - mining_since) / 10) : 0] s down"

/datum/bot_brain/proc/time_to_head_back()
	return !!head_back_reason()

/// Why a miner on Lavaland should go home now, in words for the log, or null. Every reason here has to be one the station side (the end
/// of the mining duty's try_start()) would not send it straight down again with: they have to agree, or the shuttle goes back and forth.
/datum/bot_brain/proc/head_back_reason()
	// The gauge: back for air with enough left to get there on (goals/refill_internals.dm). Not in the first minutes: it was seen to before
	// it went down, and a tank that's under half now but not running out is no reason to turn the shuttle round at once.
	if(owner.internal && tank_needs_refill() && (tank_running_out() || !mining_since || world.time >= mining_since + BOT_MINER_MIN_STAY))
		return BOT_MINER_TANK_LOW
	if(bot_going_home_soon())
		return "the shift is ending"
	if(satchel_full() && !ore_box_for_satchel()) //else it goes in the ore box (goals/mining_ore_box.dm)
		return "a full satchel"
	if(ore_box_full())
		return "a full ore box"
	if(megafauna_loot_home) //a boss's chest, to show off (goals/megafauna.dm)
		return "a boss's chest to show off"
	if(mining_since && world.time > mining_since + BOT_MINER_TRIP_LIMIT)
		return "been down there long enough"
	if(miner_unfit_for_the_mine())
		return "hurt or short of breath"
	return null

/// Hurt past half its health, or short of breath: back up to the station from Lavaland, and not down again until it's seen to.
/datum/bot_brain/proc/miner_unfit_for_the_mine()
	return owner.health < owner.maxHealth * BOT_MINER_HURT || owner.getOxyLoss() > BOT_MINER_SHORT_OF_BREATH

/// The wildlife: a miner shoots what it can see with the accelerator it carries for that, whatever else it's doing. It doesn't wait
/// to be bitten. A goliath stood in a tunnel doesn't attack anything it isn't bored of, and three miners waited behind one for it to
/// move until their tanks ran out.
/// Out on Lavaland in the open, the head covered the way the suit it has on does it: the hood up, a hardsuit's helmet up, or the H.E.C.K.
/// suit's helmet out of the bag and on. Only the start of a boss hunt put the hood up before, and the user saw miners out there with it down
/// (filmed hunts, 2026-12-12). The H.E.C.K. helmet comes out of the chest with the suit and stayed in the bag.
/datum/bot_brain/proc/hood_up_outside()
	var/obj/item/clothing/suit/S = owner.wear_suit
	if(!S || owner.head || owner.incapacitated() || world.time < next_hood_look)
		return FALSE
	next_hood_look = world.time + 5 SECONDS
	var/area/A = get_area(owner)
	if(!A?.outdoors && !gym_run)
		return FALSE
	if(istype(S, /obj/item/clothing/suit/hooded))
		var/obj/item/clothing/suit/hooded/hooded = S
		if(hooded.suittoggled || !hooded.hoodtype)
			return FALSE
		telemetry_shortcut("toggle hood", hooded, null)
		hooded.ToggleHood()
		if(!hooded.suittoggled)
			return FALSE
		bot_log(src, "put the hood of [S] up")
		bot_tally("hoods put up")
		return TRUE
	if(istype(S, /obj/item/clothing/suit/space/hardsuit))
		var/obj/item/clothing/suit/space/hardsuit/HS = S
		if(HS.suittoggled || !HS.helmettype)
			return FALSE
		telemetry_shortcut("toggle helmet", HS, null)
		HS.ToggleHelmet()
		if(!HS.suittoggled)
			return FALSE
		bot_log(src, "put the helmet of [S] up")
		bot_tally("hoods put up")
		return TRUE
	if(istype(S, /obj/item/clothing/suit/space/hostile_environment))
		var/obj/item/clothing/head/helmet/space/hostile_environment/helmet = locate() in owner.GetAllContents()
		if(helmet && wear(helmet, ITEM_SLOT_HEAD))
			bot_log(src, "put on [helmet] to go with [S]")
			bot_tally("hoods put up")
			return TRUE
	return FALSE

/datum/bot_brain
	/// When it next looks at whether its head's covered (hood_up_outside())
	var/next_hood_look = 0

/datum/bot_brain
	/// When a beast close by last stopped the walk it was on (mind_fauna()), to go on with it after (the stall check in bot_goals.dm)
	var/fauna_stopped_walk_at = -1 MINUTES

/datum/bot_brain/proc/mind_fauna()
	if((on_lavaland() || gym_run) && !in_mech())
		// Before the rest, which can take the look: a walk out to a colossus went on to two tiles off it while the hunter put serum into a core
		if(end_hunt_trek()) //goals/megafauna.dm
			return
		if(dying_escape()) //goals/lavaland_gear.dm: the immortality talisman, when it's going badly
			return
		if(warm_up_from_frost()) //goals/lavaland_gear.dm: a watcher's freezing blast, the survival pen's leporazine
			return
		if(dodge_tentacles())
			return
		if(mind_cores()) //goals/legion_cores.dm: a core when it's hurt, serum into one, a fresh one picked up
			return
		hood_up_outside()
		note_megafauna() //goals/megafauna.dm: where a boss was seen
		if(keep_clear_of_boss()) //goals/megafauna.dm
			return
		note_tendrils() //goals/necropolis.dm: and which tendrils it has seen
		// A tentacle coming up under it is seen as it comes up (goliath_tentacle/Initialize() below), not left to this look
		watch_fauna_fight()
	if(!(is_miner() || pursuit == BOT_PURSUIT_EXPLORE) || !(on_lavaland() || gym_run) || world.time < next_taser_time || state == BOT_STATE_COMBAT || in_mech())
		return //an explorer down there shoots what comes at it as well (goals/exploring.dm)
	// Walking on with a beast a few tiles off: stopped and dealt with first (fight_fauna()), not walked up to. A miner's walk to the next rock
	// face went to two tiles from a goliath it could see, and it was held and beaten to death (fauna_after run8, Lane Sorensen).
	// Two tiles, not more: a walk that goes round one at three (bot_pathing keeps off them) is the right walk. Not on a tendril or a hunt,
	// which fight their own fights.
	// Stood about as well, not only walking: a miner that had just taken a tendril's chest stood a tile from its two goliaths, strolled into the
	// pocket beside them, and they held it and beat it to death (Bot Shift mfboss3 run2, Sam Delacroix, 2026-12-09)
	// Nor on a getaway (a run, or a tunnel dug away from it): stopped each second to turn on what's at its heels, a miner running from a
	// legion's skulls never got a step and was bitten to death where it stood (Bot Shift mfdeath1 run6, Alex Reyes). It shoots and swats
	// in passing (below).
	if(jaunt_open()) //getting into its jaunt tunnel (step_into_jaunt(), bot_fighting.dm), no shots
		return
	var/datum/bot_goal/trek_to/getaway = current_goal
	var/on_getaway = istype(current_goal, /datum/bot_goal/run_from) || (istype(getaway) && getaway.getaway)
	if(!on_getaway && !istype(current_goal, /datum/bot_goal/tendril_raid) && !istype(current_goal, /datum/bot_goal/megafauna_hunt))
		var/mob/living/simple_animal/hostile/asteroid/close = fauna_close(2)
		if(close && !pursuing_kind && !fauna_can_reach(close))
			close = null //behind a window from it, stood at its work: a look, not a fight
		if(close)
			if(state == BOT_STATE_GOAL && pursuing_kind == "goal")
				fauna_stopped_walk_at = world.time
			stop_pursuit()
			fight_fauna(close)
			return
		// Hurt past where it runs, with a beast after it anywhere in its tentacles' reach: off, not stood shooting at it from three tiles. A miner
		// at 45 whose first run a tentacle cut short stood and shot a goliath three tiles off until it came up and beat it to death (gym, 2026-12-10).
		if(owner.health <= owner.maxHealth * max(0.5, health_to_run_at()) && world.time >= next_run_for_it)
			var/mob/living/simple_animal/hostile/asteroid/after_me = beast_hunting_me(7)
			if(after_me)
				stop_pursuit()
				fight_fauna(after_me)
				return
		// Stood about with nothing to do and a beast after it out of the accelerator's reach: it steps in to shoot, or gets away from two
		// (fight_fauna()). Stepped off a tentacle to four tiles from the goliath, a miner stood there for up to fifteen seconds while the
		// tentacles kept coming (gym "a second goliath the way it would run", 2026-12-12).
		if(!current_goal)
			var/mob/living/simple_animal/hostile/asteroid/after_me = beast_hunting_me(7)
			if(after_me && fight_fauna(after_me))
				return
	// A tendril raid picks its own shots, the tendril first (goals/necropolis.dm staged_work()): this shot the goliath by it each time the
	// accelerator came ready, the tendril took three shots in thirty seconds, and the next goliath came out to the first (gym, night 2026-12-05)
	var/datum/bot_goal/tendril_raid/raid = current_goal
	if(istype(raid) && state == BOT_STATE_GOAL && raid.holds_the_fight(src))
		return
	// A boss fight the same, the beasts that join in with their turn in it (megafauna_hunt/side_target())
	var/datum/bot_goal/megafauna_hunt/hunt = current_goal
	if(istype(hunt) && state == BOT_STATE_GOAL && hunt.holds_the_fight(src))
		return
	// Digging its way off from a beast (drill_away_from()), the accelerator's charge is for the rock. Shots at the goliaths in passing took it,
	// out came the pick, each shot stopped the pick, and the goliaths it was getting away from quietly came at it (gym, 2026-12-10).
	if(istype(getaway) && getaway.getaway)
		return
	// The legion before its skulls (fauna_spawner_for(), bot_fighting.dm), and a skull a step off swatted, not shot
	if(swat_skull())
		return
	// The legion before its skulls (fauna_spawner_for(), bot_fighting.dm)
	for(var/mob/living/simple_animal/hostile/asteroid/hivelord/spawner in view(BOT_SIGHT_RANGE, owner))
		if(spawner.stat == CONSCIOUS && !fauna_futile(spawner) && try_shoot_at(spawner))
			return
	for(var/mob/living/simple_animal/hostile/asteroid/beast in view(BOT_SIGHT_RANGE, owner))
		if(beast.stat == CONSCIOUS && !fauna_futile(beast) && try_shoot_at(beast))
			return

/// A beast of Lavaland's still hunting this bot, on its feet, within its tentacles' seven tiles and taking its shots, while it has the
/// accelerator to fight it with: the fight isn't over because it hasn't landed a blow lately (handle_combat(), bot_brain.dm). Kept off between
/// shots it lands none, and a miner that let a goliath at 180 of 300 go on that walked back up to it.
/datum/bot_brain/proc/beast_still_after_me(mob/living/simple_animal/hostile/asteroid/beast)
	if(!istype(beast) || beast.stat != CONSCIOUS || beast.target != owner || get_dist(owner, beast) > 7 || fauna_futile(beast))
		return FALSE
	return !!find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)

/// Whether it has stopped shooting this beast: a dozen shots and not a scratch on it (bolts into the rock beside it, something that can't be hurt).
/datum/bot_brain/proc/fauna_futile(mob/living/simple_animal/hostile/asteroid/beast)
	return LAZYACCESS(fauna_futile_until, REF(beast)) > world.time

/// Once a second, whoever is near a beast: how many shots it has had of the accelerator since it last lost health. A miner stood at one rock
/// face and shot a goliath over a hundred times, three tiles off, for over three game minutes with its health never moving (Bot Shift batch
/// bm5_before_1 run2, Harper Nwosu: 20 pacing hits); a player who sees the bar not move stops and does something else.
/datum/bot_brain/proc/watch_fauna_fight()
	var/mob/living/simple_animal/hostile/asteroid/beast = fauna_close(5)
	if(!beast)
		return
	var/key = REF(beast)
	var/list/watch = LAZYACCESS(fauna_watch, key)
	if(!watch || beast.health < watch[1])
		LAZYSET(fauna_watch, key, list(beast.health, 0, next_taser_time))
		return
	if(next_taser_time != watch[3])
		watch[3] = next_taser_time
		watch[2]++
	if(watch[2] >= BOT_MINER_FUTILE_SHOTS)
		LAZYSET(fauna_futile_until, key, world.time + BOT_MINER_FUTILE_REST)
		LAZYREMOVE(fauna_watch, key)
		bot_log(src, "[beast] isn't taking my shots at all - leaving it be")

/// A goliath that has dug its tentacles under somebody: the tentacle shows on four tiles (the one under them and three beside it) for about
/// a second before it strikes, and what stands on one is stunned for ten seconds, hurt, and left to the goliath. Five of the miners and
/// explorers lost in the batches since 11-14 died that way, held where they stood with the goliath walking up (bm_early run1, 5, 6;
/// play1114b run1, 9). A player steps off it: onto a tile with none, the diagonal or the free side, further from the beast if there's a
/// choice. TRUE if it stepped.
/datum/bot_brain/proc/dodge_tentacles()
	if(QDELETED(owner) || owner.buckled || owner.incapacitated())
		return FALSE
	var/turf/here = get_turf(owner)
	if(!here)
		return FALSE
	var/obj/effect/temp_visual/goliath_tentacle/under = locate() in here
	if(!under || under.icon_state == "Goliath_tentacle_retract")
		return FALSE //none, or it's already let go
	var/list/scores = list() //tile -> how good a step off it is
	var/kept_in = storm_keeps_me_in()
	for(var/turf/open/T in range(1, here))
		if(T == here || is_blocked_turf(T, TRUE) || isspaceturf(T) || (locate(/obj/effect/temp_visual/goliath_tentacle) in T))
			continue
		// Only a step it can really take. Out of a pocket dug in the rock, the diagonal has rock at both corners, and a miner tried that
		// step twice and stood on the tentacle until it grabbed (gym, 2026-12-10)
		if(!step_goes(here, T))
			continue
		// The ground round a fallen tendril about to go (goals/necropolis.dm) only if there's nothing else: held ten seconds there, it goes in
		var/caving = GLOB.bot_caving_turfs[T]
		if(!caving && bot_turf_is_deadly(T))
			continue
		var/score = caving ? -100 : 0
		// Out of the shelter's door into the storm only if there's no step off it indoors. Held ten seconds is worse than a second of ash
		if(storm_shuts_out(T, kept_in))
			score -= 50
		for(var/mob/living/simple_animal/hostile/asteroid/beast in view(BOT_SIGHT_RANGE, owner))
			if(beast.stat == CONSCIOUS)
				score += get_dist(T, beast) //away from them, the nearer ones counting as much as the far
				// Not into the reach of its blows if anywhere else will do: a goliath hits for 25, and a miner stepped off a tentacle on to
				// the tile beside two of them and was beaten to death in seconds (Bot Shift mfboss3 run2, Sam Delacroix)
				if(get_dist(T, beast) <= 1)
					score -= 8
		score += bot_ways_off(T) //not into a corner, where the next set holds it
		score -= (get_dist(here, T) > 1 ? 5 : 0)
		scores[T] = score
	if(!length(scores))
		bot_log_verbose(src, "a goliath's tentacle under me at [bot_coord(here)] - nowhere to step off it")
		return FALSE
	var/atom/walking_to = pursue_target
	var/walk_kind = pursuing_kind
	stop_pursuit()
	// The best first, and the next if that step doesn't take: a hunter tried the same step off three times, it never moved, and the tentacle
	// held it for the goliath and the hierophant (Bot Shift mfboss3 run9, Rowan Kessler)
	while(length(scores))
		var/turf/best
		for(var/turf/T as anything in scores)
			if(!best || scores[T] > scores[best])
				best = T
		scores -= best
		bot_log(src, "a goliath's tentacle under me at [bot_coord(here)] - off it, to [bot_coord(best)]")
		step_on_to(best)
		if(get_turf(owner) != here)
			bot_tally("stepped off a goliath's tentacle")
			// Then on with the walk it was on. A miner running from a goliath had its run stopped by the step, and with nothing walking it the
			// run was given up. It stood and drew on the goliath and a watcher till they killed it (Bot Shift night7 run9, Ash Kowalski).
			if(walking_to && walk_kind)
				addtimer(CALLBACK(src, PROC_REF(walk_on_after_dodge), walking_to, walk_kind, current_goal), max(1, owner.movement_delay()))
			return TRUE
		bot_log(src, "  the step to [bot_coord(best)] didn't take: [best.density ? "dense" : english_list(best.contents, "nothing")] there")
	return FALSE

/datum/bot_brain/proc/walk_on_after_dodge(atom/walking_to, walk_kind, datum/bot_goal/goal)
	if(QDELETED(owner) || QDELETED(walking_to) || pursuing_kind || current_goal != goal || owner.incapacitated())
		return
	pursue(walking_to, walk_kind, force = TRUE)

/// A goliath's tentacle coming up under a bot: seen as it comes up, as a player sees it, and stepped off after a moment to react
/// (dodge_tentacles()), and looked at once more a moment later in case it stepped onto another. It grabs a second after it shows,
/// and the brain's own look came once a second, 1.05-1.1 s apart on a busy server, so a tentacle dug in just after one was found
/// holding the miner already: the gym's "a goliath digs its tentacles under it" failed 3 of 3 on one build (night 2026-12-05).
/// When it showed, for the line in a bot's log when it grabs one
/obj/effect/temp_visual/goliath_tentacle/var/dug_at = 0

/obj/effect/temp_visual/goliath_tentacle/Initialize(mapload, mob/living/new_spawner)
	. = ..()
	if(. == INITIALIZE_HINT_QDEL || GLOB.bot_reflexes_off)
		return
	dug_at = world.time
	for(var/mob/living/carbon/human/H in loc)
		if(H.bot_brain && H.stat == CONSCIOUS)
			bot_log_verbose(H.bot_brain, "a goliath's tentacle shows under me at [bot_coord(loc)]")
			var/react = rand(3, 5)
			addtimer(CALLBACK(H.bot_brain, TYPE_PROC_REF(/datum/bot_brain, dodge_tentacles)), react)
			addtimer(CALLBACK(H.bot_brain, TYPE_PROC_REF(/datum/bot_brain, dodge_tentacles)), react + 3)

/// The tentacle grabbing a bot, said in its log (the step off it is "a goliath's tentacle under me"), as trip() decides who it holds
/obj/effect/temp_visual/goliath_tentacle/trip()
	for(var/mob/living/carbon/human/H in loc)
		if(H.bot_brain && H.stat != DEAD && (QDELETED(spawner) || !spawner.faction_check_mob(H)))
			bot_log(H.bot_brain, "a goliath's tentacle grabs me at [bot_coord(loc)], [round((world.time - dug_at) / 10, 0.1)] s after it showed ([H.incapacitated() ? "down" : "up"])")
	return ..()

/// The nearest conscious beast of Lavaland's in sight within `range` tiles, or null
/datum/bot_brain/proc/fauna_close(range)
	var/mob/living/simple_animal/hostile/asteroid/best
	for(var/mob/living/simple_animal/hostile/asteroid/beast in view(range, owner))
		if(beast.stat == CONSCIOUS && !fauna_futile(beast) && (!best || get_dist(owner, beast) < get_dist(owner, best)))
			best = beast
	return best

/// Whether a beast a tile or two off can come at it: beside it with nothing between, or a step from a tile beside it it could stand on.
/datum/bot_brain/proc/fauna_can_reach(mob/living/beast)
	if(owner.Adjacent(beast))
		return TRUE
	for(var/turf/open/T in range(1, owner))
		if(T != get_turf(owner) && get_dist(T, beast) <= 1 && !is_blocked_turf(T, TRUE) && owner.Adjacent(T) && beast.Adjacent(T))
			return TRUE
	return FALSE

/// Whether a goliath's tentacle is showing on this tile and hasn't let go: it grabs whoever's on it a second after it shows.
/proc/bot_tentacle_at(turf/T)
	for(var/obj/effect/temp_visual/goliath_tentacle/tentacle in T)
		if(tentacle.icon_state != "Goliath_tentacle_retract")
			return TRUE
	return FALSE

/// How many of the eight tiles round a tile a bot could step to: open, nothing dense on it (people move off), not lava or a chasm. A goliath's
/// tentacles take a tile and three of the four beside it, so a tile with few ways off is where they hold whoever's on it: stepped into the
/// corner by a tendril out of a goliath's reach, a miner had nowhere to step off them to (gym, night 2026-12-05: 4 of 28 tendril raids).
/proc/bot_ways_off(turf/T)
	. = 0
	for(var/turf/open/next in orange(1, T))
		if(!is_blocked_turf(next, TRUE) && !bot_turf_is_deadly(next))
			.++

/// The next look of the mining duty, a tick after a goal of the round succeeds: once the miner is up on its feet with what it was holding.
/// A landing knocks down whoever isn't buckled and what they hold goes on the floor, and the next look came 16 ms after it: no tank on it, no
/// hand to put one on with ("can't get the oxygen tank into a hand to put it on"), the gear given up on, and the shuttle sent home. That was
/// 8 of the 64 quick sends of Bot Shift batch bm5_ev1 (run6 Nico Faulkner, run2 Ollie Strand, run7 Val Castillo).
/datum/bot_brain/proc/continue_mining_round(tries = 0)
	if(tries < BOT_MINER_GET_UP_LOOKS && still_getting_up())
		addtimer(CALLBACK(src, PROC_REF(continue_mining_round), tries + 1), 1 SECONDS)
		return
	var/datum/bot_duty/mining/duty = bot_duty_of(/datum/bot_duty/mining)
	continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), src))

/// Down or stunned, or something it dropped still lying where it fell, which the reflex (try_recover_knocked_item(), bot_reflexes.dm) hasn't
/// picked up yet.
/datum/bot_brain/proc/still_getting_up()
	return owner.incapacitated() || (length(knocked_away) && world.time <= knocked_away_at + BOT_MINER_GET_UP_MEMORY)

// ---------------------------------------------------------------------------------------------
// Dressing
// ---------------------------------------------------------------------------------------------

/// The mask and tank out of the survival box: the tank goes in a pocket or on the belt, where the valve can be reached.
/datum/bot_goal/dress_for_lavaland
	lawful = TRUE
	doing = "getting my mask on"

/datum/bot_goal/dress_for_lavaland
	braves_bad_air = TRUE //the outpost's EVA room, where the suit is put on, is open to the air outside

/// The target is the miner itself: nothing to walk to.
/datum/bot_goal/dress_for_lavaland/resolve_target(datum/bot_brain/bot)
	target = bot.owner

/datum/bot_goal/dress_for_lavaland/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/mining/S = new
	S.steps = list(new /datum/bot_step/dress_for_lavaland())
	return list(S)

/// No mask or tank to be had: the round leaves the gear alone for two minutes (mining_gear_blocked_until).
/datum/bot_goal/dress_for_lavaland/on_give_up(datum/bot_brain/bot)
	bot.mining_gear_blocked_until = world.time + BOT_MINER_GEAR_REST

/datum/bot_goal/dress_for_lavaland/on_success(datum/bot_brain/bot)
	bot.continue_mining_round()

/datum/bot_strategy/mining/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/datum/bot_step/dress_for_lavaland
	/// It's been for a tank on this try
	var/fetched_tank = FALSE
	/// And for a mask
	var/fetched_mask = FALSE

/// A mask to breathe through, lying about or in a locker or a vendor: what a miner with none on it or in its bag goes for (the emergency
/// closets in maintenance have them).
/datum/bot_goal/acquire_item_type/breathing_mask
	item_type = /obj/item/clothing/mask/breath
	doing = "getting a mask to breathe through"

/// Suit on if it carries one, mask on, then a tank to a place on the body (belt, pocket, suit storage), or carried in a hand valve open if it's big.
/// SUCCESS when ready_for_lavaland(), FAIL when no mask or tank can be had.
/datum/bot_step/dress_for_lavaland/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/item/clothing/suit/hooded/explorer/suit = bot.find_carried_tool(/obj/item/clothing/suit/hooded/explorer)
	if(suit && H.wear_suit != suit)
		bot.wear(suit, ITEM_SLOT_OCLOTHING) //goals/exploring.dm fetches it out of the outpost's suit storage
	var/obj/item/clothing/mask/mask = H.wear_mask
	if(!istype(mask) || !(mask.clothing_flags & MASKINTERNALS))
		var/obj/item/clothing/mask/spare
		for(var/obj/item/clothing/mask/M in H.GetAllContents())
			if(M.clothing_flags & MASKINTERNALS)
				spare = M
				break
		if(!spare)
			// None on it, in its bag or in its hands: lost on the way (the one it had taken off to eat lay where it fell, fin1205c run8), so one
			// from a closet or a rack, once a try, as it goes for a tank. It gave up on the spot before, "isn't working - leaving it alone for 5
			// minutes", then ten, and stood about the station in its jumpsuit.
			if(fetched_mask)
				bot_log(bot, "no mask on me to breathe through and none to be had")
				return GOAL_STEP_FAIL
			fetched_mask = TRUE
			var/datum/bot_goal/acquire_item_type/breathing_mask/get = new
			get.lawful = TRUE
			return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
		if(!bot.wear(spare, ITEM_SLOT_MASK))
			return GOAL_STEP_FAIL
	if(bot.ready_for_lavaland()) //a tank on it already: one in a hand doesn't count
		return GOAL_STEP_SUCCESS
	var/obj/item/tank/internals/tank
	for(var/obj/item/tank/internals/T in H.GetAllContents())
		if(bot_tank_breathable(T) && (!tank || T.air_contents.return_pressure() > tank.air_contents.return_pressure()))
			tank = T
	if(!tank)
		// None on it: knocked out of a hand when a shuttle set off and left on its floor, or never had one. Another from a rack or a locker,
		// as anybody would (the maintenance racks have emergency tanks and masks), once a try
		if(fetched_tank)
			return GOAL_STEP_FAIL
		fetched_tank = TRUE
		if(bot.try_tank_dispenser(TRUE)) //the outpost's dispenser, by the EVA room (goals/tank_dispenser.dm)
			return GOAL_STEP_PENDING
		var/datum/bot_goal/acquire_item_type/breathing_tank/get = new
		get.lawful = TRUE
		get.big_ok = bot.can_wear_big_tank()
		get.doing = "getting something to breathe from"
		return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	if(!bot.ready_in_hand(tank))
		bot_log(bot, "can't get [tank] into a hand to put it on")
		return GOAL_STEP_FAIL
	// The belt if it's free (the PDA goes in the ID slot), a pocket if not, with what's in it put in the bag: anywhere it
	// stays on the body. Just holding it doesn't count, the hands get tidied.
	for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_SUITSTORE, ITEM_SLOT_DEX_STORAGE))
		if(H.equip_to_slot_if_possible(tank, slot, FALSE, TRUE, TRUE))
			bot_log(bot, "got [tank] where I can reach the valve")
			return GOAL_STEP_SUCCESS
	// Belt and pockets full: something out of a pocket into the bag to make room, as anybody would (the survival box's medipen, a beer), never
	// the ore satchel, which only picks ore up from a pocket or the belt. With the webbing on its belt, the satchel in one pocket and a beer
	// in the other, a miner's tank was left in its hand, which counted as ready, and it went down to Lavaland like that (bugs1112a run7).
	// Into the webbing as well as the bag: a miner that had picked up a welder, a crowbar and a first-aid kit on the way to its locker had a
	// full bag, the webbing on its belt and a crowbar in a pocket, and failed here four times and never went down (bm_final run11). And with
	// nowhere at all for what's in the pocket, that goes on the floor: a tank to breathe from is worth more than a crowbar.
	if(tank.w_class <= WEIGHT_CLASS_SMALL || (tank.slot_flags & ITEM_SLOT_POCKETS))
		var/list/stowages = list(H.back, H.get_item_by_slot(ITEM_SLOT_BELT), H.get_item_by_slot(ITEM_SLOT_DEX_STORAGE))
		var/obj/item/to_leave
		var/leave_slot
		for(var/slot in list(ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
			var/obj/item/in_pocket = H.get_item_by_slot(slot)
			if(!in_pocket || istype(in_pocket, /obj/item/storage/bag/ore))
				continue
			for(var/obj/item/storage/stowage in stowages)
				if(SEND_SIGNAL(stowage, COMSIG_TRY_STORAGE_INSERT, in_pocket, H, TRUE) && H.equip_to_slot_if_possible(tank, slot, FALSE, TRUE, TRUE))
					bot_log(bot, "put [in_pocket] in my [stowage.name] and got [tank] where I can reach the valve")
					return GOAL_STEP_SUCCESS
			if(!to_leave && !bot.traitor_keeps_hold_of(in_pocket) && !bot_keeps_in_hand(in_pocket))
				to_leave = in_pocket
				leave_slot = slot
		if(to_leave && H.dropItemToGround(to_leave) && H.equip_to_slot_if_possible(tank, leave_slot, FALSE, TRUE, TRUE))
			bot_log(bot, "no room for [tank] but a pocket - left [to_leave] on the floor and got it where I can reach the valve")
			return GOAL_STEP_SUCCESS
	// A big tank and no suit storage for it: carried, valve open, the way a player does with a tank off the dispenser
	if(H.is_holding(tank) && tank.w_class > WEIGHT_CLASS_SMALL && bot.ready_in_hand(tank))
		if(H.internal != tank)
			tank.toggle_internals(H)
		bot_log(bot, "carrying [tank] in a hand, breathing from it")
		return GOAL_STEP_SUCCESS
	bot_log(bot, "nowhere on me to put [tank] where I can reach the valve")
	return GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// The shuttle
// ---------------------------------------------------------------------------------------------

/proc/bot_mining_shuttle()
	return SSshuttle.getShuttle("mining")

/// Whether the mining shuttle is sat at this dock, doors ready.
/proc/bot_mining_shuttle_at(dock_id)
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	return M && M.mode == SHUTTLE_IDLE && M.getDockedId() == dock_id

/proc/bot_aboard_mining_shuttle(atom/A)
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	return M?.shuttle_areas && M.shuttle_areas[get_area(A)]

/// Within two tiles of the mining shuttle and not aboard: what's by its door is open to space once it goes.
/proc/bot_near_mining_shuttle(turf/T)
	if(!T || bot_aboard_mining_shuttle(T))
		return FALSE
	for(var/turf/U in range(2, T))
		if(bot_aboard_mining_shuttle(U))
			return TRUE
	return FALSE

/// The console aboard the shuttle.
/proc/bot_mining_shuttle_console()
	for(var/obj/machinery/computer/shuttle/mining/C as anything in bot_instances_of(/obj/machinery/computer/shuttle/mining))
		if(!QDELETED(C) && bot_aboard_mining_shuttle(C))
			return C
	return null

/// The mining shuttle's dock on this level.
/proc/bot_mining_dock(z_level)
	for(var/obj/docking_port/stationary/S in SSshuttle.stationary)
		if(S.z == z_level && (S.id == "mining_home" || S.id == "mining_away"))
			return S
	return null

/// The console that calls the shuttle to this level's dock: the one nearest the dock itself, which is how the one in the
/// mining office gets told from the ones on the bridge and at the aux base.
/proc/bot_mining_dock_console(z_level)
	var/obj/docking_port/stationary/dock = bot_mining_dock(z_level)
	if(!dock)
		return null
	var/obj/machinery/computer/shuttle/mining/best
	var/best_dist
	for(var/obj/machinery/computer/shuttle/mining/C as anything in bot_instances_of(/obj/machinery/computer/shuttle/mining))
		if(QDELETED(C) || C.z != z_level || bot_aboard_mining_shuttle(C) || (C.stat & (BROKEN|NOPOWER)))
			continue
		var/dist = get_dist(C, dock)
		if(!best || dist < best_dist)
			best = C
			best_dist = dist
	return best

/// Gets the bot to the other end: calls the shuttle if it's away, boards it, sends it, rides it.
/datum/bot_goal/ride_mining_shuttle
	lawful = TRUE
	/// The dock it wants to end up at.
	var/destination

/datum/bot_goal/ride_mining_shuttle/New(destination)
	. = ..()
	src.destination = destination
	doing = destination == "mining_away" ? "heading down to the mine" : "heading back to the station"

/// The console to press: the one aboard when the shuttle is in at this end (or the bot is on it), else the one at this level's dock that calls it.
/datum/bot_goal/ride_mining_shuttle/resolve_target(datum/bot_brain/bot)
	// The shuttle comes and goes, and a failed search from before it docked says there's no way aboard for twenty seconds after
	// (region_floods, bot_pathing_permissive.dm): forgotten, as somebody who sees it's in does.
	bot.region_floods = null
	var/here = destination == "mining_away" ? "mining_home" : "mining_away"
	target = (bot_mining_shuttle_at(here) || bot_aboard_mining_shuttle(bot.owner)) ? bot_mining_shuttle_console() : bot_mining_dock_console(bot.my_z())

/datum/bot_goal/ride_mining_shuttle/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/mining/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/ride_mining_shuttle())
	return list(S)

/datum/bot_goal/ride_mining_shuttle/on_success(datum/bot_brain/bot)
	if(istype(bot.suspended_goal, /datum/bot_goal/travel_to))
		return //a hop of a longer trip (foundation/atlas_levels.dm): that goes on from here
	bot.continue_mining_round()

/// No way back to the shuttle by any path it knows, out on Lavaland: the long way home over the rock (dig_out_for_air(), refill_internals.dm),
/// not a wander. Miners far out exploring got "no path" home, wandered there with nothing to do, and the next ash storm or the end of the
/// tank killed them (Skyler Voss, mf2 run4: sheltered from one storm, out exploring after it, no way back, burned and suffocated in the next).
/datum/bot_goal/ride_mining_shuttle/on_give_up(datum/bot_brain/bot)
	if(destination == "mining_home" && bot.on_lavaland() && bot.out_in_the_open() && target && get_dist(bot.owner, target) > 6)
		addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, dig_out_for_air)), 1)

/// Stood at a console: sends the shuttle where it's needed, and waits for it. Aboard, that's the ride. At the dock, it's
/// the wait for the shuttle to come in, and the goal ends there, for the duty to start it again for the walk aboard.
/datum/bot_step/paced/ride_mining_shuttle
	max_clicks = 240 //a look every two seconds: eight minutes of waiting for the shuttle to come and go at most
	var/pressed = FALSE
	/// How many looks it's had at somebody right outside the doors, waiting for them to get on.
	var/held = 0
	/// How many looks it's had at the shuttle in use at the other end before calling it over.
	var/waited = 0

/datum/bot_step/paced/ride_mining_shuttle/start(datum/bot_brain/bot)
	pressed = FALSE
	held = 0
	waited = 0
	return TRUE

/// Somebody just outside the shuttle's doors, not aboard: on their way on, most likely. Nobody sends a shuttle off in their face (an
/// assistant behind two others in the dock's doorway walked on to where the floor had been).
/proc/bot_somebody_boarding(obj/machinery/computer/shuttle/mining/C)
	for(var/obj/machinery/door/airlock/A in range(7, C)) //the shuttle's own doors, near its console
		if(!bot_aboard_mining_shuttle(A))
			continue
		for(var/mob/living/carbon/human/P in orange(2, A)) //two tiles of the door: on their way in
			if(P.stat == CONSCIOUS && !P.handcuffed && !bot_aboard_mining_shuttle(P))
				return P
		// Somebody driving an exosuit aboard (goals/mech_pilot.dm) is further off and slower in the doorway: the shuttle went without one,
		// the Ripley's driver left standing where the floor had been.
		for(var/obj/mecha/M in orange(5, A)) //a Ripley is slower in the doorway: more room
			if(M.occupant && !bot_aboard_mining_shuttle(M))
				return M.occupant
	// A bot a few steps off on its way aboard. A miner sent the shuttle off as another walked up to its door from five tiles out, and that one
	// went with it in the doorway (Bot Shift batch hood_sweep5 run3, Quinn Larsen).
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		var/mob/living/carbon/human/H = B.owner
		if(QDELETED(H) || H.stat != CONSCIOUS || H.z != C.z || get_dist(H, C) > 9 || bot_aboard_mining_shuttle(H))
			continue
		var/atom/heading = B.current_goal?.target
		if((isatom(heading) && bot_aboard_mining_shuttle(heading)) || (B.pursue_target && bot_aboard_mining_shuttle(B.pursue_target)))
			return H
	return null

/// Whether the mining shuttle's engines are starting, the doors still open
/proc/bot_mining_shuttle_leaving()
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	return M?.mode == SHUTTLE_IGNITING

/// Somebody at the shuttle's end who's using it: aboard, at its doors, or a bot on its way to ride it. Nobody calls it away from under
/// them. Two miners, one at each end, called it back and forth 45 times between them, each pressing the moment it docked for the other
/// and neither ever getting aboard (round-14.43.45).
/proc/bot_mining_shuttle_in_use_there(datum/bot_brain/me)
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	if(!M)
		return FALSE
	for(var/area/A as anything in M.shuttle_areas)
		for(var/mob/living/carbon/human/H in A)
			if(H != me.owner && H.stat == CONSCIOUS)
				return TRUE
	var/obj/machinery/computer/shuttle/mining/C = bot_mining_shuttle_console()
	if(C && bot_somebody_boarding(C))
		return TRUE
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == me || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != M.z)
			continue
		if(istype(B.current_goal, /datum/bot_goal/ride_mining_shuttle))
			return TRUE
		// Driving the Ripley aboard (goals/mining_mech.dm). A miner at the station called the shuttle away as the pilot got into the Ripley to
		// drive it on, and the pilot gave up and left it in the outpost's dock hall (Bot Shift batch hood_sweep6 run1, Casey Nakamura).
		if(istype(B.current_goal, /datum/bot_goal/mech_aboard))
			return TRUE
		// On its way aboard for something, like the ore box it brought up. A miner walked back for the box as the shuttle was called away from
		// under it, opened the dock's door as it left and was blown out into space (Bot Shift batch hood_sweep3 run4, Pat Holloway).
		var/atom/goal_target = B.current_goal?.target
		if(isatom(goal_target) && bot_aboard_mining_shuttle(goal_target))
			return TRUE
	return FALSE

/// One look at the console: out of the Ripley first, a wait while somebody's using the shuttle at the other end or boarding, a word to somebody at the doors,
/// then the press (moveShuttle, what the console's own Topic does). TRUE while the shuttle is on its way or it waits, FALSE when it's here or can't go.
/datum/bot_step/paced/ride_mining_shuttle/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/ride_mining_shuttle/G = bot.current_goal
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	if(!istype(G) || !M)
		return FALSE
	var/aboard = bot_aboard_mining_shuttle(bot.owner)
	var/wanted = aboard ? G.destination : (G.destination == "mining_away" ? "mining_home" : "mining_away")
	if(bot_mining_shuttle_at(wanted))
		return FALSE //here, or it's come in for us
	wait_for = 20
	if(M.mode != SHUTTLE_IDLE)
		return TRUE //under way, or recharging: nothing to do but wait for it
	if(pressed)
		return FALSE //it was sent and it hasn't gone anywhere
	var/obj/machinery/computer/shuttle/mining/C = G.target
	// Still in the Ripley at the console: out of it first, as a player gets out to work one. From inside, Adjacent() is never true, the step
	// ended as if the shuttle were on its way, and the goal began again: a miner in the Ripley "rode" the shuttle forty times in a minute
	// without it moving (Bot Shift batch w3b, 2026-11-30)
	var/obj/mecha/mech = bot.in_mech()
	if(mech && istype(C) && !QDELETED(C) && mech.Adjacent(C))
		bot.human_pause(C)
		bot.climb_out_of_mech()
		return TRUE
	if(!istype(C) || QDELETED(C) || !bot.owner.Adjacent(C))
		return FALSE
	// Calling it over from the other end: not while somebody there is on it or getting on, for a minute at most
	if(!aboard && waited < BOT_MINER_WAIT_LOOKS_FAR && bot_mining_shuttle_in_use_there(bot))
		if(!waited)
			bot_log(bot, "the mining shuttle's in use at the other end - waiting for it")
		waited++
		return TRUE
	bot.human_pause(C)
	if(QDELETED(C) || !bot.owner.Adjacent(C) || M.mode != SHUTTLE_IDLE)
		return TRUE
	if(aboard && held < BOT_MINER_WAIT_LOOKS_BOARDING)
		var/mob/living/carbon/human/boarding = bot_somebody_boarding(C)
		if(boarding)
			if(!held)
				bot_say(bot.owner, pick("Getting on? Shuttle's leaving.", "Hop on, [boarding.first_name()], we're off.", "Coming? I'm sending it."))
			held++
			return TRUE
	bot.owner.face_atom(C)
	bot.telemetry_ui_action(C, "send shuttle to [wanted]")
	var/result = SSshuttle.moveShuttle("mining", wanted, TRUE)
	if(result)
		bot_log(bot, "the mining shuttle can't go to [wanted] (result [result])")
		return FALSE
	pressed = TRUE
	C.say("Shuttle departing. Please stand away from the doors.")
	bot_log(bot, "sent the mining shuttle to [wanted]")
	return TRUE

/// SUCCESS once the shuttle sits at the wanted dock with the bot aboard (or is at the other end, for a bot that only called it).
/// On arrival at Lavaland the trip clock starts (mining_since); on arrival home the trip is judged (note_trip_home()).
/datum/bot_step/paced/ride_mining_shuttle/finish(datum/bot_brain/bot)
	var/datum/bot_goal/ride_mining_shuttle/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	if(bot_mining_shuttle_at(G.destination) && bot_aboard_mining_shuttle(bot.owner))
		if(G.destination == "mining_away")
			bot.mining_since = world.time
			bot.mining_scanned = null
			bot.ore_trips++
		else
			bot.note_trip_home()
			bot.mining_since = 0
		bot_log(bot, "arrived at [G.destination]")
		return GOAL_STEP_SUCCESS
	return bot_mining_shuttle_at(G.destination == "mining_away" ? "mining_home" : "mining_away") ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Aboard the mining shuttle it has sent off, or that's on its way with it. Nothing takes it off the shuttle now. A miner pressed send and
/// went straight off for a fresh tank at the outpost's rack, and the shuttle went up with its Ripley and without it (Bot Shift orebox3
/// run11, Val Castillo).
/datum/bot_brain/proc/riding_sent_shuttle()
	if(!istype(current_goal, /datum/bot_goal/ride_mining_shuttle) || !bot_aboard_mining_shuttle(owner))
		return FALSE
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	if(M && M.mode != SHUTTLE_IDLE)
		return TRUE
	var/datum/bot_step/paced/ride_mining_shuttle/ride = LAZYACCESS(current_strategy?.steps, current_step_index)
	return istype(ride) && ride.pressed

// ---------------------------------------------------------------------------------------------
// Finding ore
// ---------------------------------------------------------------------------------------------

/// Whether a turf is ore worth digging: on the scanner, and not gibtonite, which is left well alone.
/proc/bot_turf_is_ore(turf/closed/mineral/M)
	return istype(M) && M.mineralType && M.mineralAmt > 0 && !istype(M, /turf/closed/mineral/gibtonite)

/// Lava sets off what's in the air around it, and whoever is stood there goes up with it. Both of the first miners to dig a
/// seam on the edge of a lava lake burned to death there, one after the other, asleep from the BZ.
/proc/bot_beside_lava(turf/T)
	for(var/turf/open/lava/L in range(2, T))
		return TRUE
	return FALSE

/// Whether a material is still wanted: somebody has asked, and the silo hasn't caught up. Having caught up clears the request.
/proc/bot_mineral_wanted(mat)
	if(!GLOB.bot_wanted_minerals[mat])
		return FALSE
	var/datum/component/material_container/stores = GLOB.ore_silo_default?.GetComponent(/datum/component/material_container)
	if(stores && stores.amount(mat) >= BOT_MINER_ENOUGH_SHEETS * MINERAL_MATERIAL_AMOUNT)
		GLOB.bot_wanted_minerals -= mat
		return FALSE
	return TRUE

/// How much a seam is worth going for: nearer is better, and what somebody's asked for is worth a walk.
/datum/bot_brain/proc/seam_score(turf/closed/mineral/M)
	. = -get_dist(owner, M)
	for(var/seam_type in GLOB.bot_seam_materials)
		if(istype(M, seam_type))
			if(bot_mineral_wanted(GLOB.bot_seam_materials[seam_type]))
				. += 6
			break

/// The ore this miner's scanner shows from where it stands, best first. Pulses the scanner, for anybody watching.
/datum/bot_brain/proc/scan_for_ore()
	. = list()
	var/range = mining_scan_range()
	if(!range)
		return
	var/turf/here = get_turf(owner)
	mineral_scan_pulse(here, range)
	var/list/scores = list()
	for(var/turf/closed/mineral/M in range(range, here))
		if(bot_turf_is_ore(M) && LAZYACCESS(mining_dead_seams, M) <= world.time && !bot_beside_lava(M))
			scores[M] = seam_score(M)
	while(length(scores))
		var/turf/best
		for(var/turf/T as anything in scores)
			if(!best || scores[T] > scores[best])
				best = T
		. += best
		scores -= best

/// Walks the ground from here, by the doors its ID opens and not on lava, and returns the nearest tile `test` (a proc on
/// the brain, given the turf) says yes to. Outdoors the ordinary route search has a whole world to open, so it pays to
/// know where it's going first.
/datum/bot_brain/proc/nearest_on_foot(test)
	var/turf/start = get_turf(owner)
	var/obj/item/card/id/id_card = owner.get_idcard(TRUE)
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/at = 1
	while(at <= length(queue) && at <= BOT_MINER_PROSPECT_REACH)
		var/turf/T = queue[at++]
		if(call(src, test)(T))
			return T
		for(var/direction in GLOB.cardinals)
			var/turf/next = get_step(T, direction)
			if(next && !seen[next] && T.bot_reachable_strict(owner, next, id_card, TRUE))
				seen[next] = TRUE
				queue += next
	return null

/// Outdoors, beside rock, and not somewhere it has scanned from.
/datum/bot_brain/proc/is_untried_rock_face(turf/T)
	var/area/A = T.loc
	if(T == get_turf(owner) || LAZYACCESS(mining_scanned, T) || !A.outdoors)
		return FALSE
	var/obj/docking_port/stationary/dock = bot_mining_dock(T.z)
	if(dock && get_dist(T, dock) > BOT_MINER_RANGE)
		return FALSE
	for(var/mob/living/boss as anything in rock_face_bosses)
		if(get_dist(T, boss) <= 12)
			return FALSE
	for(var/direction in GLOB.cardinals)
		if(ismineralturf(get_step(T, direction)))
			return !bot_beside_lava(T)
	return FALSE

/datum/bot_brain
	/// The live bosses it knows of on its level, for the one look find_rock_face() takes
	var/list/rock_face_bosses

/// The nearest rock it hasn't tried, none within 12 tiles of a boss it knows of. A miner that had seen the hierophant three tiles off went
/// back to digging five from it, and the hierophant's walls shut it in and burnt it to death (Bot Shift batch real_b97_drake run1, Emery
/// Haldane).
/datum/bot_brain/proc/find_rock_face()
	rock_face_bosses = list()
	for(var/key in megafauna_seen)
		var/mob/living/M = locate(key)
		if(istype(M) && M.stat != DEAD && M.z == owner.z)
			rock_face_bosses += M
	. = nearest_on_foot(PROC_REF(is_untried_rock_face))
	rock_face_bosses = null

/// Crosses this spot and everything the scanner read from it off the list of places worth trying.
/datum/bot_brain/proc/note_scanned_from(turf/T)
	var/range = mining_scan_range()
	for(var/turf/open/near in range(max(range - 1, 1), T))
		LAZYSET(mining_scanned, near, TRUE)

// ---------------------------------------------------------------------------------------------
// Digging
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/mine_ore
	lawful = TRUE
	doing = "digging for ore"

/// Somewhere to scan from: where it's standing, if that's beside rock it hasn't tried, or else the nearest place that is.
/datum/bot_goal/mine_ore/resolve_target(datum/bot_brain/bot)
	// Not off to the next rock face with a beast after it. A miner with a goliath at its heels set off for rock ten tiles away twice in a few
	// seconds, and gave each walk up as the goliath caught it (Bot Shift night4 run12, Toni Achebe).
	if(bot.beast_hunting_me())
		target = null
		return
	// Nor with a boss after it. A miner ran from the colossus, went back to digging twenty tiles from it, and the colossus walked over and
	// shot it dead (Bot Shift batch real_b97_hierophant run3, Ash Kowalski).
	if(bot.boss_after_me())
		target = null
		return
	target = bot.find_rock_face()

/// A beast of Lavaland on its feet within `range` that's after this bot, and not one it has given up shooting at (fauna_futile()), while it
/// has the accelerator to fight it with. With one at its heels a miner deals with it first (mind_fauna()) before walking to the next rock face.
/// Without the accelerator it isn't stood there waiting for it.
/datum/bot_brain/proc/beast_hunting_me(range = 7)
	if(!(on_lavaland() || gym_run) || !find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
		return null
	for(var/mob/living/simple_animal/hostile/asteroid/beast in range(range, owner))
		if(beast.stat == CONSCIOUS && beast.target == owner && !fauna_futile(beast))
			return beast
	return null

/datum/bot_goal/mine_ore/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/mining/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/dig_out_ore())
	return list(S)

/datum/bot_goal/mine_ore/on_success(datum/bot_brain/bot)
	bot.continue_mining_round()

/// A face it couldn't get to counts as tried, so the next find_rock_face() skips it.
/datum/bot_goal/mine_ore/on_give_up(datum/bot_brain/bot)
	if(target) //a spot it couldn't get to, as good as tried
		LAZYSET(bot.mining_scanned, get_turf(target), TRUE)

/// At a rock face with a pick in hand: a pulse of the scanner, then whatever it shows, nearest first. Down one seam, step
/// onto the ore to take it up, and on to the next. Rock in the way is dug through a tile at a time.
/datum/bot_step/paced/dig_out_ore
	max_clicks = 180
	var/list/seams
	var/turf/closed/mineral/seam
	var/sand_taken = 0
	/// Looks in a row at a beast near the rock face with no shot taken at it, and what the shot clock read at the last one.
	var/beast_looks = 0
	var/shot_mark = 0
	/// A beast it has stopped waiting on (it can't be got a shot at and isn't coming): the digging goes on beside it.
	var/datum/weakref/beast_let_be

/datum/bot_step/paced/dig_out_ore/start(datum/bot_brain/bot)
	bot.note_scanned_from(get_turf(bot.owner))
	seams = bot.scan_for_ore()
	seam = null
	if(length(seams))
		bot_log(bot, "the scanner shows [length(seams)] seam\s here")
	return TRUE

/datum/bot_step/paced/dig_out_ore/proc/next_seam()
	seam = null
	while(length(seams) && !seam)
		var/turf/closed/mineral/M = seams[1]
		seams.Cut(1, 2)
		if(bot_turf_is_ore(M))
			seam = M

/datum/bot_step/paced/dig_out_ore/proc/give_up_on_seam(datum/bot_brain/bot)
	LAZYSET(bot.mining_dead_seams, seam, world.time + BOT_MINER_SEAM_REST)
	bot_log(bot, "can't get at the seam at [bot_coord(seam)]")
	next_seam()

/// Sand for glass: the ground here gives five a tile, far quicker than any rock, so it's only dug when somebody's short of
/// glass, and only up to a share of the satchel.
/datum/bot_step/paced/dig_out_ore/proc/dig_for_sand(datum/bot_brain/bot, obj/item/pickaxe/pick)
	if(sand_taken >= BOT_MINER_SAND_LOAD || !bot_mineral_wanted(MAT_GLASS) || bot_beside_lava(get_turf(bot.owner)))
		return FALSE
	var/turf/open/floor/plating/asteroid/ground
	for(var/direction in GLOB.cardinals)
		var/turf/open/floor/plating/asteroid/near = get_step(bot.owner, direction)
		if(!istype(near) || near.dug)
			continue
		var/area/near_area = near.loc
		if(near_area.outdoors && !is_blocked_turf(near, TRUE))
			ground = near
			break
	if(!ground || !bot.use_tool_on(pick, ground))
		return FALSE
	if(ground.dug)
		sand_taken += 5
		bot.ores_mined += 5
		bot_log(bot, "dug out some sand at [bot_coord(ground)]")
		bot.bot_step_towards(ground)
	wait_for = rand(3, 6)
	return TRUE

/// One look: a reason to go home ends the step; a beast near the face is seen to first (fight_fauna()), a tentacle on the way waited out, then sand if wanted,
/// then one tile of rock or one step along the tunnel towards the seam. Square on, never on the diagonal (a tunnel has to be walkable back).
/datum/bot_step/paced/dig_out_ore/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	if(bot.time_to_head_back() || bot.satchel_full())
		bot_log_verbose(bot, "dig_out_ore: time to head back, or to the ore box")
		return FALSE
	// A goliath or a legion close by: the pick down and the beast seen to first (fight_fauna(): the accelerator, a step back while it
	// recharges). A miner kept digging with a goliath three tiles off, two shots between swings, and was held and beaten to death with the
	// seam half dug (tank_disp6 run7, Terry Mwangi; 3 of 17 fauna deaths there were at the rock face).
	var/mob/living/simple_animal/hostile/asteroid/beast = bot.fauna_close(5)
	if(beast && beast_let_be?.resolve() != beast)
		if(!bot.fight_fauna(beast))
			return FALSE
		// A beast across the glass or the lava, with no clear shot at it and no way to us: fight_fauna() says it's seen to whether or not a
		// shot was taken, and a miner stood at the rock face for four game minutes watching one (Bot Shift batch bm5_ev1 run1, Lane Sorensen,
		// 17 pacing hits). A few looks without a shot, and it goes on with the digging, as a player does with one that isn't coming.
		if(bot.next_taser_time != shot_mark)
			shot_mark = bot.next_taser_time
			beast_looks = 0
		else if(++beast_looks > BOT_MINER_BEAST_LOOKS)
			bot_log(bot, "[beast] isn't coming and I can't get a shot at it - back to the digging")
			beast_let_be = WEAKREF(beast)
		wait_for = 3
		return TRUE
	var/obj/item/pickaxe/pick = bot.find_carried_tool(/obj/item/pickaxe)
	if(!pick)
		bot_log_verbose(bot, "dig_out_ore: no pick on me")
		return FALSE
	if(dig_for_sand(bot, pick))
		return TRUE
	if(!bot_turf_is_ore(seam))
		next_seam()
		if(!seam)
			bot_log_verbose(bot, "dig_out_ore: no seams left here")
			return FALSE
	// Square on, never on the diagonal: bots route on the four sides of a tile, so a tunnel that turns a corner by a diagonal
	// step has no way back along it. Miners dug themselves into pockets like that and stood there until their tanks ran out.
	var/turf/here = get_turf(H)
	var/x_off = seam.x - here.x
	var/y_off = seam.y - here.y
	var/turf/next = get_step(here, abs(x_off) >= abs(y_off) ? (x_off > 0 ? EAST : WEST) : (y_off > 0 ? NORTH : SOUTH))
	if(!next || next == here)
		give_up_on_seam(bot)
		return TRUE
	if(ismineralturf(next))
		if(istype(next, /turf/closed/mineral/gibtonite))
			give_up_on_seam(bot)
			return TRUE
		return dig(bot, pick, next)
	if(bot_tentacle_at(next))
		wait_for = 4 //a tentacle's showing on the way: not on to it, it's held whoever stands on it (bm_final run2, run3)
		return TRUE
	if(!here.bot_reachable_strict(H, next, H.get_idcard(TRUE), TRUE) || !bot.bot_step_towards(next))
		give_up_on_seam(bot)
		return TRUE
	wait_for = rand(2, 4)
	return TRUE

/// One tile of rock, and a step onto where it was: ore lying there goes in the satchel on the way across.
/datum/bot_step/paced/dig_out_ore/proc/dig(datum/bot_brain/bot, obj/item/pickaxe/pick, turf/closed/mineral/rock)
	var/mob/living/carbon/human/H = bot.owner
	var/was_ore = bot_turf_is_ore(rock)
	var/amount = rock.mineralAmt
	if(!bot.use_tool_on(pick, rock))
		bot_log_verbose(bot, "dig_out_ore: couldn't get a swing at [rock] with [pick]")
		return FALSE
	var/turf/now = locate(rock.x, rock.y, rock.z)
	if(ismineralturf(now))
		wait_for = 5 //it wasn't having it: somebody got in the way, say
		return TRUE
	if(was_ore)
		bot.ores_mined += amount
		bot_log(bot, "dug out [amount] ore at [bot_coord(now)]")
	if(H.Adjacent(now))
		bot.bot_step_towards(now)
	wait_for = rand(3, 6)
	return TRUE

/datum/bot_step/paced/dig_out_ore/finish(datum/bot_brain/bot)
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Ash storms
// ---------------------------------------------------------------------------------------------

// A storm blows in over the surface every five to ten minutes and burns anybody out in it to death inside a minute: 4 burn
// a second, and an explorer suit with the hood up doesn't stop it on this server, whatever it did elsewhere. It's announced
// half a minute ahead (weather/telegraph()), which is as long as anybody needs to get indoors. Nobody can tell an ember fall
// from a storm until it arrives, so an ember fall sends everybody in too, and out again when they see it's harmless.

/// The ash storm on its way to, or blowing over, this level.
/proc/bot_storm_over(z_level)
	for(var/datum/weather/ash_storm/W in SSweather.processing)
		if(!(z_level in W.impacted_z_levels))
			continue
		if(W.stage == STARTUP_STAGE || (W.stage == MAIN_STAGE && !W.aesthetic))
			return W
	return null

/datum/bot_brain/proc/out_in_the_open()
	var/area/A = get_area(owner)
	return A?.outdoors

/// A stroll on Lavaland out on the open ground that takes it further from the outpost than it is, once past 15 tiles: there's nothing out
/// there but the wildlife. A miner with nothing on strolled 40 tiles out after a storm, and three legions killed it (Bot Shift batch
/// hood_sweep6 run3, Sasha Brennan).
/datum/bot_brain/proc/stroll_further_out(turf/T)
	if(!T || !on_lavaland() || is_under_cover(T))
		return FALSE
	var/obj/docking_port/stationary/dock = bot_mining_dock(T.z)
	return dock && get_dist(T, dock) > max(15, get_dist(owner, dock))

/datum/bot_brain/proc/is_under_cover(turf/T)
	var/area/A = T.loc
	return !A.outdoors

/// Under a roof that isn't the Hierophant's. Its arena has one, and a miner in a storm took shelter there and the Hierophant killed it (Bot
/// Shift night10b run4, Bailey Rourke).
/datum/bot_brain/proc/is_shelter(turf/T)
	return is_under_cover(T) && !istype(T.loc, /area/ruin/unpowered/hierophant)

/// Under a roof with an ash storm coming or blowing over this level, and nothing on it that keeps the ash off. Whatever it's getting away
/// from, it doesn't go out into that. A miner hurt by a goliath that had got into its capsule shelter ran out of the door into the storm, and
/// burned to death in a few seconds (Bot Shift night4 run9, Ash Kowalski).
/datum/bot_brain/proc/storm_keeps_me_in()
	if(out_in_the_open())
		return FALSE
	var/datum/weather/ash_storm/storm = bot_storm_over(my_z())
	return storm && !storm.is_ash_immune(owner)

/// A tile out under the sky while the storm keeps it in (storm_keeps_me_in()). `kept_in` is that answer if the caller already has it.
/datum/bot_brain/proc/storm_shuts_out(turf/T, kept_in = -1)
	if(kept_in == -1)
		kept_in = storm_keeps_me_in()
	return kept_in && T && !is_under_cover(T)

/datum/bot_duty/shelter_from_storm
	name = "sheltering from the storm"
	tier = BOT_DUTY_URGENT
	priority = 200
	interval_min = 10
	interval_max = 20
	interrupts = TRUE

/datum/bot_duty/shelter_from_storm/should_interrupt(datum/bot_brain/bot)
	if(!bot.on_lavaland() || !bot.out_in_the_open() || bot.in_mech()) //a pilot's out of it (ash_storm/is_ash_immune())
		return FALSE
	var/datum/weather/ash_storm/storm = bot_storm_over(bot.owner.z)
	if(!storm)
		return FALSE
	// Going for air isn't dropped for the storm: no air kills quicker than the ash, and the canister is under the base's roof anyway.
	// A miner with its tank at 406 kPa set off for the base's canister, dropped it for the storm the same second, and again every
	// second after, while the tank ran down to nothing (audit batch bm_final3 run8).
	// Nor a full tank from the outpost's dispenser. A miner on 215 kPa set off for it, stepped out under the sky on the way and dropped it
	// for the storm five times, while the tank ran down to 55 (Bot Shift night4 run12, Toni Achebe).
	if(istype(bot.current_goal, /datum/bot_goal/refill_internals) || istype(bot.current_goal, /datum/bot_goal/seek_air) || istype(bot.current_goal, /datum/bot_goal/tank_from_dispenser))
		return FALSE
	// The walk out to a boss isn't one. A hunter kept on out for the drake through the storm and burned to death (Bot Shift, 2026-12-12).
	if(istype(bot.current_goal, /datum/bot_goal/trek_to) && !istype(bot.suspended_goal, /datum/bot_goal/megafauna_hunt))
		return FALSE //already on the long way back to the outpost, under whose roof the storm's kept off
	// In a boss fight with the boss close: its blasts and bites kill in seconds, the ash in minutes. The hunt's own retreat takes it out;
	// dropped for the storm, a hunter popped its capsule six tiles from the hierophant and burnt to death inside, not dodging a thing
	// (Bot Shift mfboss1 run1, Jude Marlowe, 2026-12-09)
	var/datum/bot_goal/megafauna_hunt/hunt = bot.current_goal
	if(istype(hunt) && !QDELETED(hunt.boss) && hunt.boss.stat != DEAD && get_dist(bot.owner, hunt.boss) <= 12)
		return FALSE
	// Nor with the hunt given up and the boss still close: a hunter that ran from a watcher mid-fight dropped the run for the storm, found no
	// way to a roof, and strolled back for its PDA beside the hierophant (Bot Shift mfboss3 run12, Dana Petrov)
	if(bot.boss_near(bot.owner, 12))
		return FALSE
	// Nor with a beast of Lavaland close by. A miner running from a goliath that had it at 40 health dropped the run for the storm and was
	// grabbed by its tentacles where it stood (Bot Shift night2 run4, Ollie Strand).
	// One after it from further off too: a goliath's tentacles reach seven tiles. Past five, the storm took a miner off its run from one
	// every time it was hit, and the run took it back, every 0.4 s, till it died (Bot Shift batch real_b79_miner run4, Kit Brannigan).
	for(var/mob/living/simple_animal/hostile/asteroid/beast in range(9, bot.owner))
		if(beast.stat == CONSCIOUS && !istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelordbrood) && (get_dist(beast, bot.owner) <= 5 || beast.target == bot.owner))
			return FALSE
	// Still running for it when the storm hits: the capsule, if it hasn't been tried.
	// Or the jaunter, the ash falling with the roof still a long way off
	return !istype(bot.current_goal, /datum/bot_goal/shelter_from_storm) || (storm.stage == MAIN_STAGE && ((storm != bot.capsule_tried_on && bot.find_carried_tool(/obj/item/survivalcapsule)) || bot.storm_jaunt_wanted()))

/// The capsule if there's no roof near, else a walk to the nearest roof (shelter_from_storm).
/datum/bot_duty/shelter_from_storm/try_start(datum/bot_brain/bot)
	if(bot.dig_out_of_shelter())
		return TRUE
	if(!bot.on_lavaland() || !bot_storm_over(bot.owner.z) || bot.in_mech())
		return FALSE
	// The capsule takes five seconds to come down around it, and it waits for that. A miner popped one and set off the same second for a
	// roof ten tiles off, and gave that walk up a moment later (Bot Shift night4 run4, Ray Dubois).
	if(world.time < bot.capsule_popping_until)
		return TRUE
	if(bot.out_in_the_open())
		if(bot.pop_shelter())
			return TRUE
		if(bot.storm_jaunt_wanted() && bot.jaunt_out("the storm on me and no roof near"))
			return TRUE
		if(bot.assign_goal(new /datum/bot_goal/shelter_from_storm()))
			return TRUE
		bot.shelter_walk_failed_at = world.time //no roof it can get to, the same as a walk for one that found no way
		return FALSE
	bot.holding_duty = src
	return FALSE

/// The ash falling on it, the outpost a long walk off, no roof near and a jaunter in its bag: home by that. A miner with one walked for the
/// outpost sixty tiles off through the ash and burned to death on the way (Bot Shift, 2026-12-12).
/datum/bot_brain/proc/storm_jaunt_wanted()
	var/datum/weather/ash_storm/storm = bot_storm_over(owner.z)
	if(!storm || storm.is_ash_immune(owner) || !find_carried_tool(/obj/item/wormhole_jaunter))
		return FALSE
	// The outpost close by is no good with no way to it. Walled into a pocket by lava and the docking shuttle's hull, a miner gave the walk
	// up thirty times in sight of the outpost with a jaunter in its bag, and the ash burned it to death (Bot Shift batch real_b89_drake
	// run3, Charlie Vasquez). Before the ash starts falling too.
	if(world.time <= shelter_walk_failed_at + 30 SECONDS)
		return TRUE
	if(storm.stage != MAIN_STAGE)
		return FALSE
	var/obj/docking_port/stationary/dock = bot_mining_dock(owner.z)
	if(dock && get_dist(owner, dock) <= 25)
		return FALSE
	for(var/turf/T in range(8, owner))
		if(!T.density && is_shelter(T))
			return FALSE
	return TRUE

/datum/bot_brain
	/// Until when the capsule it popped is still coming down around it (pop_shelter())
	var/capsule_popping_until = 0
	/// When it last found no way under the roof it was walking for (shelter_from_storm)
	var/shelter_walk_failed_at = -1 MINUTES

/// The survival capsule from the locker, when the storm is on it and a roof is further off than it can run. It takes five seconds
/// and comes down around the bot, so it needs a clear patch of ground.
/datum/bot_brain/proc/pop_shelter()
	var/datum/weather/ash_storm/storm = bot_storm_over(owner.z)
	var/obj/docking_port/stationary/dock = bot_mining_dock(owner.z)
	// Near the dock it waits for the ash, unless it's just found no way in from there (Bot Shift batch real_b89_miner run2, Jesse Okafor)
	if(storm == capsule_tried_on || (storm?.stage != MAIN_STAGE && world.time > shelter_walk_failed_at + 30 SECONDS && (!dock || get_dist(owner, dock) <= BOT_MINER_RANGE)))
		return FALSE
	// Not with a beast close by. The shelter comes down around whatever stands on its ground, and a miner popped one three tiles from a
	// goliath and was shut in it with three of them (Bot Shift night7 run10, Morgan Vance). It tries again once they're gone.
	// As far as a beast of Lavaland sees to pick its target (aggro_vision_range, 9). Looked for six tiles out, a goliath came on after the
	// capsule was down, in at the door after the miner, and beat it to death inside (Bot Shift batch hood_sweep7 run1, Quinn Larsen).
	for(var/mob/living/simple_animal/hostile/H in view(9, owner))
		if(H.stat == CONSCIOUS && !H.faction_check_mob(owner))
			return FALSE
	// Nor with one still after it from further off. A miner running from a goliath popped it nine tiles ahead of it, the goliath came in
	// after it before the shelter was down, and beat it to death inside (Bot Shift night10b run2, Kai Lindqvist).
	for(var/mob/living/simple_animal/hostile/H in range(12, owner))
		if(H.stat == CONSCIOUS && H.target == owner)
			return FALSE
	// Not when the door is a few steps off, unless there's no way to it: the walk there just found none, or it's past where the bot knows it
	// can walk. A miner walled into a pocket of rock by the shuttle coming in to dock beside her had its hull a step away, never popped her
	// capsule, and the storm burned her to death (Bot Shift batch hood_sweep3 run1, Harper Nwosu).
	if(world.time > shelter_walk_failed_at + 30 SECONDS)
		var/list/pocket = stroll_pocket_here() //bot_brain.dm
		for(var/turf/T in range(BOT_MINER_NEAR_COVER, owner))
			var/area/A = T.loc
			if(!T.density && !A.outdoors && !(pocket && !pocket[T]) && !known_out_of_reach(T))
				return FALSE
	// The one go a storm: on rough ground it won't open, and a miner who stood there trying it again burned to death in sight of
	// the base.
	capsule_tried_on = storm
	var/obj/item/survivalcapsule/capsule = find_carried_tool(/obj/item/survivalcapsule)
	if(!capsule || capsule.used)
		return FALSE
	// Nothing loose between it and the door either. The ore box a miner had in tow came down inside the shelter with it, on the tile in
	// front of the door, and it was shut in there for the rest of the shift (Bot Shift orebox3 run11, Val Castillo). A step to one side first.
	var/turf/here = get_turf(owner)
	var/obj/in_the_way = capsule_door_line_blocked(capsule, here)
	if(in_the_way)
		var/turf/aside = capsule_spot_aside(capsule, here)
		if(aside && owner.Move(aside, get_dir(here, aside)))
			capsule_tried_on = null //it hasn't been tried yet, and it's popped from there
			bot_log(src, "a step to the side to pop [capsule] where [in_the_way] isn't in front of its door")
			return TRUE
	// Not where its door would open on rock or lava: the capsule only looks at the ground it covers, and a miner who popped one with
	// the rock against its door was shut in it, still for 5m 19s and through two more storms (Bot Shift fixes_after_1202 run9, Nico
	// Faulkner). It looks before taking it out, as somebody does.
	var/turf/way_out = capsule_way_out(capsule, get_turf(owner))
	if(way_out && !capsule_exit_clear(way_out))
		// Not popped, so not its one go: a step back from what's in front of the door and it looks again. Marked as tried here, a miner in a
		// pocket of rock had the door on the wall once and never took the capsule out again that storm (gym, 2026-12-12).
		capsule_tried_on = null
		var/turf/back = get_step(here, get_dir(way_out, here))
		if(back && !is_blocked_turf(back, TRUE) && !bot_turf_is_deadly(back) && owner.Move(back, get_dir(here, back)))
			bot_log(src, "the capsule's door would open on [way_out] here: a step back to pop it")
			return TRUE
		bot_log_verbose(src, "the capsule's door would open on [way_out] here: not popping it")
		return FALSE
	if(!ready_in_hand(capsule))
		return FALSE
	bot_log(src, "the storm's here and there's no roof near: popping [capsule]")
	stop_pursuit()
	INVOKE_ASYNC(capsule, TYPE_PROC_REF(/obj/item, attack_self), owner)
	hold_still_for(7 SECONDS)
	capsule_popping_until = world.time + 7 SECONDS
	return TRUE

/// Where a capsule's door would open if it were popped around `center` (survival_pod.dm loads it centred): the tile past its airlock.
/// The templates' outer doors, read off their maps (_maps/templates/shelter_1-3.dmm): alpha 2 south of the centre, beta 3, charlie 5.
/datum/bot_brain/proc/capsule_way_out(obj/item/survivalcapsule/capsule, turf/center)
	var/static/list/door_south = list("shelter_alpha" = 2, "shelter_beta" = 3, "shelter_charlie" = 5)
	var/south = door_south[capsule?.template_id]
	if(!south || !center)
		return null
	return locate(center.x, center.y - south - 1, center.z)

/// The first loose dense thing on the tiles between `center` and a capsule's door (the door's own tile too), if it were popped there.
/datum/bot_brain/proc/capsule_door_line_blocked(obj/item/survivalcapsule/capsule, turf/center)
	var/turf/out = capsule_way_out(capsule, center)
	if(!out)
		return null
	for(var/y in out.y + 1 to center.y - 1)
		var/turf/T = locate(center.x, y, center.z)
		for(var/obj/O in T)
			if(O.density && !O.anchored)
				return O
	return null

/// A tile beside the bot to pop a capsule from, with nothing loose on the way to its door and open ground past the door.
/datum/bot_brain/proc/capsule_spot_aside(obj/item/survivalcapsule/capsule, turf/here)
	for(var/d in GLOB.cardinals)
		var/turf/T = get_step(here, d)
		if(!T || T.density || bot_turf_is_deadly(T) || is_blocked_turf(T, TRUE))
			continue
		var/turf/out = capsule_way_out(capsule, T)
		if(out && !capsule_exit_clear(out))
			continue
		if(!capsule_door_line_blocked(capsule, T))
			return T
	return null

/// Ground somebody can step out of a shelter onto: open, not lava, not a chasm
/proc/capsule_exit_clear(turf/T)
	return isopenturf(T) && !T.density && !bot_turf_is_deadly(T) && !istype(T, /turf/open/chasm)

/// Shut in a shelter whose door opens on rock (popped where pop_shelter() couldn't look, or the ground changed), and the storm over:
/// it tunnels out with its pick or accelerator (trek_to, as dig_out_for_air() does) rather than stand in there trying walks that can't start. At most once a
/// minute. Nico Faulkner (Bot Shift fixes_after_1202 run9) stood in his for 5m 19s, every path out "no route" with the rock at the door.
/datum/bot_brain/proc/dig_out_of_shelter()
	if((!on_lavaland() && !gym_run) || !istype(get_area(owner), /area/survivalpod) || bot_storm_over(owner.z))
		return FALSE
	if(istype(current_goal, /datum/bot_goal/trek_to) || world.time < next_overland_try)
		return FALSE
	var/obj/machinery/door/airlock/survival_pod/door = locate() in range(5, owner)
	if(!door)
		return FALSE
	var/turf/way_out
	for(var/dir in GLOB.cardinals)
		var/turf/T = get_step(door, dir)
		if(T && !istype(T.loc, /area/survivalpod))
			way_out = T
			break
	if(!way_out || capsule_exit_clear(way_out))
		return FALSE //its door opens onto ground: out the usual way
	if(!find_carried_tool(/obj/item/pickaxe) && !find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
		return FALSE //nothing to break rock with
	next_overland_try = world.time + 1 MINUTES
	// Out through the door, a few tiles straight on: the walk digs toward where it's going, so one to the outpost dug at the pod's own
	// walls when the outpost lay behind it. Once out, its round takes it on from open ground.
	var/turf/past_door = get_ranged_target_turf(way_out, get_dir(door, way_out), 3)
	var/datum/bot_goal/trek_to/dig = new(past_door)
	dig.never_rests = TRUE
	if(!assign_goal(dig))
		return FALSE
	bot_log(src, "shut in the shelter with [way_out] at its door: digging out to [bot_coord(past_door)]")
	bot_tally("dug out of a shelter")
	return TRUE

/datum/bot_duty/shelter_from_storm/keep_holding(datum/bot_brain/bot)
	return bot.on_lavaland() && !bot.out_in_the_open() && bot_storm_over(bot.owner.z)

/// Waiting out the storm under a roof. Every miner and explorer who landed in the round's first storm (Lavaland's weather starts with
/// the round) stood on the shuttle's floor where it set down, for 30 s to almost two minutes, in nearly every shift of the batches
/// bm5_after_2 and bm6_after_1, and the Ripley's pilot beside its Ripley (the user's round, 2026-12-02). Anybody waiting it out gets
/// off the shuttle into the outpost, and gets on with what can be done indoors: dressed, the explorer suit on, the pilot into its
/// Ripley (the storm_aware duties' own looks, on their own beat).
/datum/bot_duty/shelter_from_storm/while_holding(datum/bot_brain/bot)
	if(bot.pursuing_kind)
		// A stroll picked in the second or two before the duty saw the storm (its looks come 1-2 s apart): not on out into it. A gym bot
		// set off for the Lavaland Wastes with the storm coming, and the hold had left it walking.
		if(bot.pursuing_kind == "wander" && !bot.is_under_cover(get_turf(bot.pursue_target)))
			bot.stop_pursuit()
		return //on its way in
	var/loud = bot.gone_loud()
	for(var/datum/bot_duty/D as anything in bot.my_duties(BOT_DUTY_WORK))
		if(!D.storm_aware || world.time < bot.duty_next_check[D] || (loud && !is_type_in_typecache(D, GLOB.bot_duties_when_loud)))
			continue
		bot.duty_next_check[D] = world.time + D.next_look(bot)
		if(D.try_start(bot))
			return
	if(bot_aboard_mining_shuttle(bot.owner) && world.time >= bot.storm_walk_in_at)
		bot.storm_walk_in_at = world.time + 20 SECONDS
		var/turf/spot = bot.storm_waiting_spot()
		if(spot)
			bot_log(bot, "waiting out the storm in the outpost, off the shuttle")
			bot.pursue(spot, "wander")
			return
	bot.idle_fidget()

/datum/bot_brain
	/// When it next looks for somewhere in the outpost to wait out a storm, off the shuttle (shelter_from_storm/while_holding())
	var/storm_walk_in_at = 0

/// A floor of the outpost to wait out a storm on, off the shuttle: under the roof, near the dock, not a doorway, a few steps from the
/// bot. One of the nearer ones at random, so two who landed together don't stand on the same tile.
/datum/bot_brain/proc/storm_waiting_spot()
	var/obj/docking_port/stationary/dock = bot_mining_dock(owner.z)
	if(!dock)
		return null
	var/list/spots = list()
	for(var/turf/open/floor/T in range(10, dock))
		if(!is_under_cover(T) || bot_aboard_mining_shuttle(T) || get_dist(T, owner) < 3 || get_dist(T, owner) > 8 || is_blocked_turf(T, TRUE) || (locate(/obj/machinery/door) in T))
			continue
		spots += T
	while(length(spots))
		var/turf/T = pick_n_take(spots)
		if(can_walk_lawfully_to(T))
			return T
	return null

/// Whether `A` is across the outpost from the bot, both under its roof: somewhere to walk to in a storm without going out in it.
/datum/bot_brain/proc/under_the_same_roof(atom/A)
	var/turf/T = get_turf(A)
	return T && T.z == owner.z && !out_in_the_open() && is_under_cover(T) && get_dist(owner, T) <= BOT_STORM_INDOOR_WALK

/datum/bot_goal/shelter_from_storm
	lawful = TRUE
	never_rests = TRUE
	braves_bad_air = TRUE
	doing = "getting out of the storm"

/// The nearest roof it can walk to, else a floor of the outpost by the dock.
/datum/bot_goal/shelter_from_storm/resolve_target(datum/bot_brain/bot)
	target = bot.nearest_on_foot(TYPE_PROC_REF(/datum/bot_brain, is_shelter))
	// The flood looks at 1,500 tiles, and with Lavaland's open caves that's a field's worth around it: a miner forty tiles from the outpost
	// found "no target" for shelter eleven times in a second and burned to death walking about (storm_after run1, Harper Nwosu). The
	// outpost, by route, as anybody out there knows where it is.
	if(!target)
		target = bot.outpost_cover()
		bot.region_floods = null //an old "no way into" there is no reason not to try for the roof (ride_mining_shuttle does the same)

/// A floor under the outpost's roof by the dock, for the walk in out of a storm when nothing nearer is
/datum/bot_brain/proc/outpost_cover()
	var/obj/docking_port/stationary/dock = bot_mining_dock(owner.z)
	if(!dock)
		return null
	var/turf/best
	for(var/turf/open/floor/T in range(10, dock))
		if(is_under_cover(T) && !is_blocked_turf(T, TRUE) && (!best || get_dist(T, owner) < get_dist(best, owner)))
			best = T
	return best

/datum/bot_goal/shelter_from_storm/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/mining/S = new
	S.steps = list(new /datum/bot_step/move_to())
	return list(S)

/// No way under a roof by the ordinary routes: the long way to the outpost over the rock (refill_internals.dm dig_out_for_air()). A miner
/// cut off from the outpost wandered "no way into where the mining shuttle console is" through the whole storm and burned (storm_after3
/// run10, Avery Solano).
/datum/bot_goal/shelter_from_storm/on_give_up(datum/bot_brain/bot)
	bot.shelter_walk_failed_at = world.time
	if(bot.on_lavaland() && bot.out_in_the_open())
		addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, dig_out_for_air)), 1)

/datum/bot_goal/shelter_from_storm/on_success(datum/bot_brain/bot)
	// The walk ends beside the tile under the roof, not on it: a miner stood one step out of the outpost's EVA door for most of a
	// minute, the walk "done" and started again every second, and the storm burned her to death there (mf1, 2026-11-29). The last step in.
	var/turf/cover = target
	if(isturf(cover) && bot.out_in_the_open() && bot.owner.Adjacent(cover))
		step_towards(bot.owner, cover)
	bot.holding_duty = bot_duty_of(/datum/bot_duty/shelter_from_storm)

// ---------------------------------------------------------------------------------------------
// Delivering
// ---------------------------------------------------------------------------------------------

/// The ore redemption machine nearest the dock that's working.
/datum/bot_brain/proc/find_orm()
	var/obj/machinery/mineral/ore_redemption/best
	var/best_dist
	for(var/obj/machinery/mineral/ore_redemption/O as anything in bot_instances_of(/obj/machinery/mineral/ore_redemption))
		if(QDELETED(O) || O.z != owner.z || (O.stat & (BROKEN|NOPOWER)) || O.panel_open)
			continue
		var/dist = get_dist(owner, O)
		if(!best || dist < best_dist)
			best = O
			best_dist = dist
	return best

/datum/bot_goal/deliver_ore
	lawful = TRUE
	doing = "dropping off ore"

/// The tile on the machine's input side: that's what it takes ore from. Aboard the shuttle a miner takes whatever way off there
/// is: on Delta something at the dock doors now and then left the everyday route closed, with the doors standing open, and a miner
/// sat aboard for the rest of the round and missed the evacuation.
/datum/bot_goal/deliver_ore/resolve_target(datum/bot_brain/bot)
	var/obj/machinery/mineral/ore_redemption/O = bot.find_orm()
	target = O && get_step(O, O.input_dir)
	lawful = !bot_aboard_mining_shuttle(bot.owner)

/datum/bot_goal/deliver_ore/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/mining/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/empty_satchel())
	return list(S)

/datum/bot_goal/deliver_ore/on_success(datum/bot_brain/bot)
	bot.continue_mining_round()

/// Satchel in hand and upended, then back in the pocket: it only picks ore up where it's worn.
/datum/bot_step/empty_satchel/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/item/storage/bag/ore/bag = bot.ore_satchel()
	if(!bag || !bot.ready_in_hand(bag))
		return GOAL_STEP_FAIL
	var/load = bot.ore_in_satchel()
	bot.human_pause(H)
	if(QDELETED(bag))
		return GOAL_STEP_FAIL
	bot.telemetry_ui_action(bag, "empty satchel")
	SEND_SIGNAL(bag, COMSIG_TRY_STORAGE_QUICK_EMPTY, get_turf(H))
	var/left = bot.ore_in_satchel()
	bot.ores_delivered += load - left
	bot_log(bot, "emptied [load - left] ore out for the machine")
	bot.pocket_ore_satchel(bag) //goals/mining_ore_box.dm
	if(load == left)
		return GOAL_STEP_FAIL
	if(load >= 10 && !bot.gym_scripted && prob(60))
		bot.say_after_typing(";[pick("Just dropped [load] ore off at the redemption machine.", "[load] ore in the machine. More on the way.", "Fresh load in the redemption machine, [load] ore.")]")
	return GOAL_STEP_SUCCESS

#undef BOT_MINER_ENOUGH_SHEETS
#undef BOT_MINER_SAND_LOAD
#undef BOT_MINER_LOAD
#undef BOT_MINER_TRIP_LIMIT
#undef BOT_MINER_PROSPECT_REACH
#undef BOT_MINER_RANGE
#undef BOT_MINER_HURT
#undef BOT_MINER_SHORT_OF_BREATH
#undef BOT_MINER_NEAR_COVER
#undef BOT_STORM_INDOOR_WALK
#undef BOT_MINER_SEAM_REST
#undef BOT_MINER_SCANNER_RANGE
#undef BOT_MINER_MANUAL_SCANNER_RANGE
#undef BOT_MINER_FUTILE_SHOTS
#undef BOT_MINER_FUTILE_REST
#undef BOT_MINER_GET_UP_LOOKS
#undef BOT_MINER_GET_UP_MEMORY
#undef BOT_MINER_GEAR_REST
#undef BOT_MINER_WAIT_LOOKS_FAR
#undef BOT_MINER_WAIT_LOOKS_BOARDING
#undef BOT_MINER_MIN_STAY
#undef BOT_MINER_SHORT_TRIP
#undef BOT_MINER_TANK_LOW
#undef BOT_MINER_REST_BASE
#undef BOT_MINER_REST_LONGEST
#undef BOT_MINER_BEAST_LOOKS
