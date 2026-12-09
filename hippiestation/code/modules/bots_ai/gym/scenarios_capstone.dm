// Bot Gym capstones (CAPSTONE_SCOPE_2026-11-29): the hardest things a player pulls off, one scenario each. They're long (minutes of gym
// time) and some only come right one time in a few: the bar for an apex bot is about one in three, as for a good player.

/// Capstone 8: Ambrosia Gaia off the mutation chain (vulgaris, deus, gaia), and on to breeding it for potency 100.
/datum/bot_scenario/botany/project/gaia_capstone
	name = "capstone: an apex mad scientist gets Ambrosia Gaia off the mutation chain and starts breeding it to 100 potency"
	desc = "The MegaSeed, mutation trays, Left 4 Zed and the seed extractor. The botanist works the mutation chain to Ambrosia Gaia, harvests it, and starts a breeding line for potency with 100 as the target."
	layout = list(
		"#############",
		"#B..........#",
		"#.H..H..H...#",
		"#...........#",
		"#.N..M..Z.t.#",
		"#...........#",
		"#.u.K.......#",
		"#############")
	recipe_type = /datum/botany_recipe/ambrosia_gaia
	time_limit = 600 SECONDS
	time_lapse = 10

/datum/bot_scenario/botany/project/gaia_capstone/post_spawn()
	..()
	pack(/obj/item/screwdriver)
	pack(/obj/item/multitool)

/datum/bot_scenario/botany/project/gaia_capstone/botany_check()
	var/datum/botany_line/line = brain.botany_line
	if(line && line.species == /obj/item/seeds/ambrosia/gaia && line.target_value == 100)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The Gaia coming off the tray with the plant bag full: it lands on the floor at the botanist's feet, and is picked up. The capstone's
/// botanist, its bag full of the perennial Deus, put five Gaia harvests on the floor and the project waited on (night 2026-12-05).
/datum/bot_scenario/botany/project/gaia_capstone/full_bag
	name = "capstone 8, the harvest: with the plant bag full, the Gaia that comes off the tray onto the floor is picked up for the project"
	desc = "The Gaia project's tray is ripe with Ambrosia Gaia, and the botanist's plant bag is full of Ambrosia Deus. It harvests the Gaia, which lands on the floor, picks it up, and starts the breeding line."
	time_limit = 150 SECONDS
	time_lapse = 200 //the game's own cycles: at the capstone's 1 s, weeds took the ripe tray before a slow first look got to it (a full gym's crowd)

/datum/bot_scenario/botany/project/gaia_capstone/full_bag/setup()
	..()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/ambrosia/gaia)
	H.age = 30
	H.harvest = TRUE
	H.mutmod = 0
	H.weedlevel = 0
	H.update_icon()

/datum/bot_scenario/botany/project/gaia_capstone/full_bag/post_spawn()
	..()
	brain.botany_project.lab_trays[first_placed("H")] = /obj/item/seeds/ambrosia/gaia
	var/obj/item/storage/bag/plants/bag = new(bot)
	var/n = 0
	for(var/i in 1 to 120)
		var/obj/item/reagent_containers/food/snacks/grown/ambrosia/deus/D = new(get_turf(bot))
		if(!SEND_SIGNAL(bag, COMSIG_TRY_STORAGE_INSERT, D, null, TRUE))
			qdel(D)
			break
		n++
	bot.equip_to_slot_or_del(bag, ITEM_SLOT_BACKPACK)
	log_line("the plant bag holds [n] Ambrosia Deus, and is full")

/// Capstone 1, the megafauna step (goals/megafauna.dm): an ash drake at the far end of a long room, and a geared miner who sees it.
/datum/bot_scenario/duty/drake_hunt
	name = "capstone 1: a geared miner sees an ash drake, fights it from range dodging its fire, swoop and lava, and opens its chest"
	desc = "An ash drake in a big room with a long tunnel out of it to the west, on to another cave, in Lavaland's thin air, and a mid-skill bold miner with a kinetic accelerator (a damage mod and a cooldown mod on), two survival medipens in its webbing and an explorer suit. It spots the drake, goes after it, keeps two or three tiles off it while it shoots, gets off fire lines, out of the swoop's circle and off lava warnings, uses a medipen when it's hurt, and once the drake is down opens its chest and takes the loot. Backing off alive when it goes badly is no failure; dying is."
	job = "Shaft Miner"
	time_limit = 480 SECONDS
	blast_margin = 6 //its fire rain lands anywhere within nine tiles of the miner, walls or no walls (drake.dm fire_rain()): out of the arenas beside it
	// A measure, not a test: a good fight with this kit is won about one time in three (CAPSTONE_SCOPE's bar). Run it by name, a dozen times.
	ladder_only = TRUE
	layout = list(
		"#########################################################################################",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#.......................................................B.......z......................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#....................####################################...............................#",
		"#########################################################################################")
	var/mob/living/simple_animal/hostile/megafauna/dragon/drake
	var/next_note = 0
	var/retreated_at = 0
	var/moves = 0
	var/hurt_at_retreat = 0

/datum/bot_scenario/duty/drake_hunt/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/megafauna_hunt") // by name: a build without the hunt has no such duty

/datum/bot_scenario/duty/drake_hunt/setup()
	// Lavaland's thin air: the accelerator does its full damage only under 50 kPa (lavaland_equipment_pressure_check())
	arena_area.outdoors = TRUE
	for(var/turf/open/T in arena_area)
		var/datum/gas_mixture/G = T.return_air()
		for(var/gas in G.moles)
			G.moles[gas] *= 0.3
		T.air_update_turf()
	drake = new(first_marker("z"))
	place("z", drake)

/datum/bot_scenario/duty/drake_hunt/post_spawn()
	ADD_TRAIT(bot, TRAIT_NOBREATH, "bot gym") //the thin air isn't what's tried here
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	var/obj/item/old = bot.wear_suit
	if(old)
		qdel(old)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/hooded/explorer(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen/engi(bot), ITEM_SLOT_SUITSTORE)
	..()
	// The explorer's webbing (what the voucher buys) with two survival medipens in it
	var/obj/item/belt = bot.belt
	if(belt)
		qdel(belt)
	var/obj/item/storage/belt/mining/webbing = new(bot)
	for(var/i in 1 to 2)
		new /obj/item/reagent_containers/hypospray/medipen/survival(webbing)
	bot.equip_to_slot_or_del(webbing, ITEM_SLOT_BELT)
	var/obj/item/gun/energy/kinetic_accelerator/KA = new(bot)
	for(var/path in list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/cooldown))
		var/obj/item/borg/upgrade/modkit/M = new path(bot)
		M.install(KA, bot)
	bot.put_in_hands(KA)
	brain.nerve = 0.8
	brain.skill_override = 0.7
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))

/datum/bot_scenario/duty/drake_hunt/proc/bot_moved()
	SIGNAL_HANDLER
	moves++

/datum/bot_scenario/duty/drake_hunt/check()
	if(world.time > next_note)
		next_note = world.time + 10 SECONDS
		log_line("drake [QDELETED(drake) ? "gone" : "[drake.health]/[drake.maxHealth][drake.stat == DEAD ? " dead" : ""]"] at [QDELETED(drake) ? "-" : get_dist(bot, drake)] tiles, bot [bot.health], [moves] moves")
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "CAPSTONE: ash drake's chest opened"))
			if(findtext(line, "nothing I could carry"))
				fail_reason = "chest opened, nothing taken"
				return BOT_GYM_FAIL
			if(moves < 40)
				fail_reason = "stood still for it ([moves] moves)"
				return BOT_GYM_FAIL
			return BOT_GYM_PASS
		if(findtext(line, "MEGAFAUNA: away from") && !retreated_at)
			retreated_at = world.time
	// Backed off hurt, out down the tunnel and alive twenty seconds on: the right call when it's going badly
	if(retreated_at && world.time > retreated_at + 20 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The hunter going down in crit as the drake falls, and coming round: it goes and opens the chest. One killed the drake, was in crit a second
/// after, and once it came round stood three tiles from the chest for six minutes: the hunt had ended the moment it went down (night 2026-12-05).
/datum/bot_scenario/duty/drake_hunt/out_cold
	name = "capstone 1, the loot: in crit as the ash drake dies, the miner comes round and opens its chest"
	desc = "The geared miner and an ash drake down to its last 60 health. As the drake falls the miner goes into crit (out of breath), and is brought round four seconds later. It opens the drake's chest."
	time_limit = 120 SECONDS
	ladder_only = FALSE
	var/downed_at = 0
	var/brought_round = FALSE

/datum/bot_scenario/duty/drake_hunt/out_cold/setup()
	..()
	drake.adjustBruteLoss(drake.maxHealth - 60)

/datum/bot_scenario/duty/drake_hunt/out_cold/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!downed_at && (QDELETED(drake) || drake.stat == DEAD))
		downed_at = world.time
		bot.adjustOxyLoss(bot.health + 20)
		log_line("the drake's down, and the miner with it: [bot.health] health, stat [bot.stat]")
		return BOT_GYM_PENDING
	if(downed_at && !brought_round && world.time > downed_at + 4 SECONDS)
		brought_round = TRUE
		bot.adjustOxyLoss(-bot.getOxyLoss())
		log_line("brought round: [bot.health] health, stat [bot.stat]")
	for(var/line in transcript)
		if(findtext(line, "CAPSTONE: ash drake's chest opened"))
			return BOT_GYM_PASS
		if(findtext(line, "MEGAFAUNA: hunt ends"))
			fail_reason = copytext(line, findtext(line, "MEGAFAUNA:"))
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/drake_hunt/release_run()
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	if(!QDELETED(drake))
		qdel(drake)
	for(var/turf/T in arena_area)
		for(var/atom/movable/AM in T)
			if(istype(AM, /obj/structure/closet/crate/necropolis) || istype(AM, /obj/effect/temp_visual) || istype(AM, /obj/effect/hotspot))
				qdel(AM)
		if(istype(T, /turf/open/lava) || istype(T, /turf/open/floor/plating/asteroid))
			T.ChangeTurf(/turf/open/floor/plasteel, flags = CHANGETURF_INHERIT_AIR)

/// Capstone 1, the kit (goals/mining_points.dm, goals/megafauna.dm): a miner who means to take on a drake spends on its accelerator first.
/datum/bot_scenario/mining_points/hunter_mod
	name = "capstone 1: a bold miner with 1,000 points buys the accelerator's damage mod and fits it"
	desc = "A mid-skill bold miner with its accelerator and 1,000 mining points on its card. It buys the KA Damage Increase at the vendor rather than the scanner, takes the card back, then holds the accelerator in one hand and clicks the mod onto it. Miners never bought a mod, and none would have fitted one."
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/gun/energy/kinetic_accelerator)

/datum/bot_scenario/mining_points/hunter_mod/post_spawn()
	card = give_job_id()
	card.mining_points = 1000
	brain.nerve = 0.8
	brain.skill_override = 0.7

/datum/bot_scenario/mining_points/hunter_mod/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/gun/energy/kinetic_accelerator/KA = brain.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
	if(!KA)
		fail_reason = "no accelerator on it"
		return BOT_GYM_FAIL
	if((locate(/obj/item/t_scanner/adv_mining_scanner) in bot.GetAllContents()) && !(locate(/obj/item/t_scanner/adv_mining_scanner/lesser) in bot.GetAllContents()))
		fail_reason = "bought the scanner instead"
		return BOT_GYM_FAIL
	if(!(locate(/obj/item/borg/upgrade/modkit/damage) in KA.modkits))
		return BOT_GYM_PENDING
	if(bot.get_idcard(FALSE) != card || !bot.wear_id)
		fail_reason = "it isn't wearing its card"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A miner cut off from air (goals/refill_internals.dm dig_out_for_air()): out of its Ripley on the far side of the rock with no path home,
/// it digs back rather than wander till its tank runs out.
/datum/bot_scenario/dig_out_for_air
	name = "miner: no path to air and its tank running down, it digs through the rock to it rather than wander"
	desc = "A miner in Lavaland's airless corner of the room, the only air on the far side of three tiles of rock, a pickaxe in its bag. It tunnels through to the air. Out of a Ripley six tiles from the outpost with no path, a miner wandered with no goal for the ten minutes its tank had left and suffocated (lavagen_new2 run1); 9 of 14 miner deaths in that batch were empty tanks."
	job = "Shaft Miner"
	time_limit = 60 SECONDS
	// The air side big enough to stay breathable once the tunnel lets the airless side into it: at 9 tiles it mixed down to 9 kPa of
	// oxygen, and the check saw the miner through the rock in air or not as its look fell (night 2026-12-05)
	layout = list(
		"##########################",
		"#vvvRRR..................#",
		"#BvvRRR..................#",
		"#vvvRRR..................#",
		"##########################")
	var/asked = FALSE

/datum/bot_scenario/dig_out_for_air/setup()
	for(var/turf/T in markers["R"])
		T.ChangeTurf(/turf/closed/mineral/volcanic, flags = CHANGETURF_IGNORE_AIR)
	// The rock goes up at the start, and a full gym builds every arena before it starts any: by then the air room's air had spread over the
	// rock's tiles to the airless side, the miner wasn't cut off, and no air in its own arena was good enough to make for. It made for the
	// next arena's, nine tiles off through the wall (4 of the night's last 33 full gyms, night 2026-12-06).
	reset_arena_air()

/datum/bot_scenario/dig_out_for_air/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	var/obj/item/tank/internals/emergency_oxygen/tank = new(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	tank.toggle_internals(bot)
	bot.put_in_hands(new /obj/item/pickaxe(bot)) //the bag is full in the gym outfit

/datum/bot_scenario/dig_out_for_air/make_goal()
	return null

/// The reflex's last resort, asked by name: a build without it has no such proc
/datum/bot_scenario/dig_out_for_air/issue_goal()
	if(asked || brain.current_goal)
		return
	asked = TRUE
	if(!hascall(brain, "dig_out_for_air"))
		log_line("no dig_out_for_air in this build: the bot has nothing to do but wander")
		return
	call(brain, "dig_out_for_air")()

/datum/bot_scenario/dig_out_for_air/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/T = get_turf(bot)
	if(T && T.x > first_marker("B").x + 3 && brain.turf_air_is_breathable(T))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The rock put up as late as a full gym puts it up for the first arenas it builds: the air had got through to the airless side by then.
/datum/bot_scenario/dig_out_for_air/late_rock
	name = "miner: dug in with air on the far side, the rock going up nine seconds after the arena's built, as in a full gym"
	desc = "As the one above, with the rock put up nine seconds after the arena's built, as for the first arenas a full gym builds: the airless side is airless at the start all the same, and the miner digs through to the air."

/datum/bot_scenario/dig_out_for_air/late_rock/setup()
	sleep(9 SECONDS) //what a full gym's other arenas take to build
	..()

/// A tank running down where the air's no good, and a tank dispenser in the room (goals/tank_dispenser.dm)
/datum/bot_scenario/tank_from_dispenser
	name = "miner: its tank nearly empty in air it can't breathe, it takes a full oxygen tank from the dispenser and puts it on"
	desc = "Airless room, the miner's mask on and its emergency tank at 50 kPa, an oxygen tank dispenser across the room and no canister. It walks over, presses Oxygen, puts the big tank on in place of the small one and breathes from it. Bots walked past the outpost's dispenser and suffocated on empty tanks (storm_after2: 8 of 9 air deaths on the shuttle or in the outpost)."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#Bvvvvvq#",
		"#vvvvvvv#",
		"#########")
	var/obj/structure/tank_dispenser/dispenser
	var/asked = FALSE

/datum/bot_scenario/tank_from_dispenser/setup()
	dispenser = place("q", new /obj/structure/tank_dispenser/oxygen(first_marker("q")))

/datum/bot_scenario/tank_from_dispenser/post_spawn()
	var/obj/item/old = bot.wear_suit
	if(old)
		qdel(old)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/hooded/explorer(bot), ITEM_SLOT_OCLOTHING) //a miner's: its storage takes a big tank
	bot.equip_to_slot_or_del(new /obj/item/gun/energy/kinetic_accelerator(bot), ITEM_SLOT_SUITSTORE) //and has the accelerator in it, to make room for the tank
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	var/obj/item/tank/internals/emergency_oxygen/tank = new(bot)
	tank.air_contents.moles[/datum/gas/oxygen] *= 0.05
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	tank.toggle_internals(bot)

/datum/bot_scenario/tank_from_dispenser/make_goal()
	return null

/// What the tank gauge asks it for, by name: a build without it has no such proc
/datum/bot_scenario/tank_from_dispenser/issue_goal()
	if(asked || brain.current_goal)
		return
	asked = TRUE
	if(!hascall(brain, "try_tank_dispenser"))
		log_line("no try_tank_dispenser in this build")
		return
	call(brain, "try_tank_dispenser")()

/datum/bot_scenario/tank_from_dispenser/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/tank/internals/oxygen/big = bot.internal
	if(istype(big) && !(big in bot.held_items) && big.air_contents.return_pressure() > 500) //a dispenser tank is about 600 kPa
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Goliath hide plates (goals/goliath_plates.dm): a goliath down, its hide cut off with the survival knife and strapped on
/datum/bot_scenario/goliath_plates
	name = "miner: a goliath it killed lies there, it cuts the hide off with its knife and straps it onto its explorer suit"
	desc = "A dead goliath a few tiles off, the miner in its explorer suit with a survival knife. It walks over, butchers it, picks up the hide and puts it on the suit: one of three plates. Miners left every goliath they killed lying with the hide on."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	layout = list(
		"##########",
		"#B.....k.#",
		"##########")
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast/goliath //the kind Lavaland has: the base goliath has no hide to give
	var/asked = FALSE
	var/in_ripley = FALSE
	var/obj/mecha/working/ripley/ripley

/datum/bot_scenario/goliath_plates/setup()
	arena_area.outdoors = TRUE
	goliath = new(first_marker("k"))
	goliath.death()
	place("k", goliath)

/datum/bot_scenario/goliath_plates/post_spawn()
	ADD_TRAIT(bot, TRAIT_NOBREATH, "bot gym")
	var/obj/item/old = bot.wear_suit
	if(old)
		qdel(old)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/hooded/explorer(bot), ITEM_SLOT_OCLOTHING)
	bot.put_in_hands(new /obj/item/kitchen/knife/combat/survival(bot))

/datum/bot_scenario/goliath_plates/make_goal()
	return null

/datum/bot_scenario/goliath_plates/issue_goal()
	if(asked || brain.current_goal || world.time < start_time + 2 SECONDS)
		return
	asked = TRUE
	if(!hascall(brain, "try_goliath_plates"))
		log_line("no try_goliath_plates in this build")
		return
	call(brain, "try_goliath_plates")()

/datum/bot_scenario/goliath_plates/proc/plated()
	var/atom/A = in_ripley ? ripley : bot.wear_suit
	var/datum/component/armor_plate/C = A?.GetComponent(/datum/component/armor_plate)
	return C?.amount

/datum/bot_scenario/goliath_plates/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(plated() >= 1)
		if(in_ripley && bot.loc != ripley)
			return BOT_GYM_PENDING //and back in it
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/goliath_plates/release_run()
	if(!QDELETED(goliath))
		qdel(goliath)
	if(!QDELETED(ripley))
		qdel(ripley)

/datum/bot_scenario/goliath_plates/mech
	name = "miner: in its Ripley beside a goliath it killed, it gets out, cuts the hide off, straps it onto the Ripley and gets back in"
	desc = "The miner in a Ripley, a dead goliath a few tiles off, a survival knife in its bag. Out of the mech, the hide cut off and put on the Ripley (one of three plates: melee, bullet and laser armour), and back in."
	in_ripley = TRUE

/datum/bot_scenario/goliath_plates/mech/post_spawn()
	..()
	ripley = new(get_turf(bot))
	var/obj/item/knife = locate(/obj/item/kitchen/knife/combat/survival) in bot.held_items
	if(knife)
		bot.temporarilyRemoveItemFromInventory(knife)
		bot.equip_to_slot_or_del(knife, ITEM_SLOT_BACKPACK)
	ripley.MouseDrop_T(bot, bot)

// Tonight's full gyms (night 2026-12-05): the Ripley's climb in took 3.8 s on a loaded server, and the plates were asked for 2 s in.
/datum/bot_scenario/setup_takes_a_while
	name = "gym: a scenario whose setup takes three seconds isn't given its goal before the setup's done"
	desc = "A setup that sleeps three seconds after the bot's spawned, as the Ripley's climb in did on a loaded server. The goal, a walk across the room, comes once it's done: given earlier, the bot set off with the scene half set."
	layout = list(
		"#########",
		"#B.....G#",
		"#########")
	time_limit = 20 SECONDS
	var/setup_done = FALSE
	var/early = FALSE

/datum/bot_scenario/setup_takes_a_while/post_spawn()
	..()
	sleep(3 SECONDS)
	setup_done = TRUE

/datum/bot_scenario/setup_takes_a_while/issue_goal()
	if(!setup_done)
		early = TRUE
	return ..()

/datum/bot_scenario/setup_takes_a_while/check()
	if(early)
		fail_reason = "given its goal [round((world.time - start_time) / 10, 0.1)] s in, with the setup still going"
		return BOT_GYM_FAIL
	return ..()

/// The Ripley's diamond drill (goals/mech_upgrade.dm): researched, a Roboticist prints it and puts it on the Ripley left by the fabricator
/datum/bot_scenario/ripley_diamond_drill
	name = "robotics: the exosuit diamond drill researched, the roboticist prints one and fits it to the Ripley by the fabricator"
	desc = "An exosuit fabricator with metal and diamond beside it, the Exosuit Diamond Drill researched, and an empty Ripley with the plain drill on it. The roboticist prints the diamond drill and clicks it onto the Ripley, the drill a miner's Ripley then digs with. Nobody upgraded a Ripley before."
	job = "Roboticist"
	time_limit = 90 SECONDS
	layout = list(
		"###########",
		"#B..k.o...#",
		"#.aad.....#",
		"#......p..#",
		"#.........#",
		"###########")
	var/obj/mecha/working/ripley/ripley
	var/was_researched = FALSE

/datum/bot_scenario/ripley_diamond_drill/setup()
	var/obj/machinery/mecha_part_fabricator/F = new /obj/machinery/mecha_part_fabricator/steady(first_marker("k")) //one that doesn't malfunction (scenarios_robotics.dm)
	F.setDir(SOUTH)
	place("k", F)
	for(var/turf/T in markers["a"])
		place("a", new /obj/item/stack/sheet/metal(T, 50))
	place("d", new /obj/item/stack/sheet/mineral/diamond(first_marker("d"), 10))
	place("o", new /obj/machinery/computer/rdconsole/core(first_marker("o"))) //what the fabricator syncs from
	ripley = new(first_marker("p"))
	place("p", ripley)
	var/obj/item/mecha_parts/mecha_equipment/drill/plain = new(first_marker("p"))
	plain.attach(ripley)
	was_researched = !!SSresearch.science_tech.researched_nodes["mech_diamond_drill"]
	SSresearch.science_tech.research_node_id("adv_mining", TRUE)
	SSresearch.science_tech.research_node_id("mech_diamond_drill", TRUE)

/datum/bot_scenario/ripley_diamond_drill/post_spawn()
	give_job_id(list(ACCESS_ROBOTICS, ACCESS_RESEARCH))

/datum/bot_scenario/ripley_diamond_drill/make_goal()
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/ripley_diamond_drill"))
	if(!D)
		log_line("there's no such duty")
	else if(!D.try_start(brain))
		log_line("the duty didn't start")
	return null

/datum/bot_scenario/ripley_diamond_drill/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(locate(/obj/item/mecha_parts/mecha_equipment/drill/diamonddrill) in ripley?.equipment)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/ripley_diamond_drill/release_run()
	if(!QDELETED(ripley))
		qdel(ripley)
	// Back as the station had it: the techweb is everybody's, and the science scenarios read it
	if(!was_researched)
		SSresearch.science_tech.researched_nodes -= "mech_diamond_drill"
		SSresearch.science_tech.researched_designs -= "mech_diamond_drill"

/// The ground planner (foundation/atlas_ground.dm): a trek across Lavaland with a lava river between, the only way over it far up the river.
/// Straight at it, the walk met the lava and paced along its bank: none of 11 drake hunts got to the drake (mf1-mf3, 2026-11-29). Reached by
/// name, so a build without the planner compiles.
/datum/bot_scenario/ground_plan_river
	name = "mining: a trek with a lava river in the way and the only crossing far up it walks up the bank, over and down to the spot"
	desc = "A miner off to a spot across a lava river, the one crossing at the far end of the river from it. It goes up the bank, over and back down to the spot, never onto the lava."
	job = "Shaft Miner"
	kit_backpack = list(/obj/item/pickaxe)
	time_limit = 120 SECONDS
	layout = list(
		"##################################",
		"#................................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#B............a.................Z#",
		"##################################")

/datum/bot_scenario/ground_plan_river/setup()
	for(var/turf/T in markers["a"])
		T.ChangeTurf(/turf/open/lava/smooth, flags = CHANGETURF_IGNORE_AIR)

/datum/bot_scenario/ground_plan_river/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)

/datum/bot_scenario/ground_plan_river/make_goal()
	return new /datum/bot_goal/trek_to(first_marker("Z"))

/datum/bot_scenario/ground_plan_river/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("Z")) <= 1)
		return BOT_GYM_PASS
	if(bot_transcript_said("giving up on /datum/bot_goal/trek_to"))
		fail_reason = "gave the trek up at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// The same river with the one crossing shut by rock: up the bank, the rock dug through, over and down.
/datum/bot_scenario/ground_plan_river/rock_at_the_crossing
	name = "mining: a trek with a lava river in the way, the only crossing far up it shut by rock, digs through the rock there and gets to the spot"
	desc = "As the river above, with a tile of rock in the crossing: the miner walks up the bank, digs it with its pick, crosses and walks down to the spot."
	layout = list(
		"##################################",
		"#.............R..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#.............a..................#",
		"#B............a.................Z#",
		"##################################")

/datum/bot_scenario/ground_plan_river/rock_at_the_crossing/setup()
	..()
	for(var/turf/T in markers["R"])
		T.ChangeTurf(/turf/closed/mineral/volcanic, flags = CHANGETURF_IGNORE_AIR)

/// End-game gear (goals/lavaland_gear.dm): a hardsuit out of a necropolis chest in the bag goes on. Before, it stayed in the bag, or went to EVA
/// as a find for the station. Asked by name, so a build without it compiles.
/datum/bot_scenario/chest_hardsuit_on
	name = "mining: a berserker hardsuit out of a necropolis chest in its bag, the miner takes its explorer suit off and puts the hardsuit on"
	desc = "A miner in its explorer suit with a berserker hardsuit from a tendril's chest in its bag. Between jobs it puts the hardsuit on in place of the explorer suit."
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#######")
	var/obj/item/clothing/suit/space/hardsuit/suit
	var/asked = 0

/datum/bot_scenario/chest_hardsuit_on/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/hooded/explorer(bot), ITEM_SLOT_OCLOTHING)
	suit = new /obj/item/clothing/suit/space/hardsuit/ert/paranormal/beserker(get_turf(bot))
	suit.AddComponent(/datum/component/bot_boss_loot, "tendril")
	bot.put_in_hands(suit)

/datum/bot_scenario/chest_hardsuit_on/make_goal()
	return null

/datum/bot_scenario/chest_hardsuit_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.wear_suit == suit)
		return BOT_GYM_PASS
	if(!brain.current_goal && asked++ % 3 == 0 && hascall(brain, "gear_up_from_loot"))
		call(brain, "gear_up_from_loot")()
	return BOT_GYM_PENDING

/// The immortality talisman out of a chest: hurt to a quarter with a goliath at it, the miner uses it and is out of the world for a while.
/datum/bot_scenario/chest_talisman
	name = "mining: hurt to a quarter with a goliath on it and an immortality talisman from a chest, the miner uses the talisman"
	desc = "A miner at a quarter of its health, a goliath beside it after it, the talisman in its bag. It uses the talisman and vanishes out of the goliath's reach."
	job = "Shaft Miner"
	time_limit = 20 SECONDS
	layout = list(
		"#########",
		"#B......#",
		"#########")
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast

/datum/bot_scenario/chest_talisman/post_spawn()
	var/obj/item/immortality_talisman/T = new(bot.back || get_turf(bot)) //in the bag: no slot takes it
	T.AddComponent(/datum/component/bot_boss_loot, "tendril")
	if(!bot.back)
		bot.put_in_hands(T)
	for(var/i in 1 to 30) //spread over the limbs, each with its cap: a step at a time to under a quarter
		if(bot.health <= bot.maxHealth * 0.25)
			break
		bot.adjustBruteLoss(5)
	beast = new(get_step(get_turf(bot), EAST))
	beast.target = bot
	beast.melee_damage_lower = 0
	beast.melee_damage_upper = 0

/datum/bot_scenario/chest_talisman/make_goal()
	return null

/datum/bot_scenario/chest_talisman/check()
	if(bot.stat == DEAD)
		fail_reason = "died"
		return BOT_GYM_FAIL
	if(istype(bot.loc, /obj/effect/immortality_talisman))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chest_talisman/release_run()
	QDEL_NULL(beast)
	return ..()

/// ready_in_hand() (bot_human.dm) with no hand that will take the thing: it stays in the bag. Down on the floor (rolling out flames), nothing
/// goes into a hand (no MOBILITY_PICKUP), and put_in_hands() drops what no hand takes: a drake hunter's only medipen went from its bag to the
/// floor mid-fight (Bot Shift ground1 run2, Jean Kovac).
/datum/bot_scenario/draw_with_hands_held
	name = "items: knocked down, a medipen drawn from the bag stays in the bag, not dropped on the floor"
	desc = "A miner knocked flat draws a medipen out of its bag. Down, no hand takes it, and the pen stays in the bag."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/reagent_containers/hypospray/medipen/pen
	var/drawn = FALSE

/datum/bot_scenario/draw_with_hands_held/post_spawn()
	var/obj/item/storage/backpack/bag = bot.back
	pen = new(bag || bot)
	for(var/obj/item/I in bot.held_items)
		qdel(I)
	bot.put_in_l_hand(new /obj/item/crowbar(bot))
	bot.put_in_r_hand(new /obj/item/wrench(bot))
	bot.Paralyze(10 SECONDS)

/datum/bot_scenario/draw_with_hands_held/make_goal()
	return null

/datum/bot_scenario/draw_with_hands_held/check()
	if(!drawn)
		drawn = TRUE
		log_line("pen in [pen.loc], hands [english_list(bot.held_items, "empty")]")
		var/got = brain.ready_in_hand(pen)
		log_line("ready_in_hand: [got], pen in [pen.loc], hands [english_list(bot.held_items, "empty")]")
		return BOT_GYM_PENDING
	if(isturf(pen.loc))
		fail_reason = "the pen is on the floor at [bot_coord(pen.loc)]"
		return BOT_GYM_FAIL
	if(pen in bot.GetAllContents())
		return BOT_GYM_PASS
	fail_reason = "the pen is in [pen.loc]"
	return BOT_GYM_FAIL

/// The fire takes the jumpsuit and the belt with it, mid-fight, the jaunter on the belt: picked straight back up. Left on the floor until it
/// wanted a medipen, a hunter backed off on foot at 20 health without its jaunter, and the drake caught it (Bot Shift route1 run1, Charlie
/// Vasquez). The jaunt itself can't be tried here: a jaunter doesn't work in reserved space, where the arenas are.
/datum/bot_scenario/duty/drake_hunt/belt_burnt
	name = "capstone 1, the jaunter: the belt with the jaunter falls mid-fight, the miner picks it straight back up"
	desc = "The geared miner, a jaunter on its webbing and a medipen in its bag. Once it's fighting the drake its belt falls at its feet (the jumpsuit burnt away). It has the belt back within four seconds."
	time_limit = 60 SECONDS
	ladder_only = FALSE
	var/dropped_at = 0
	var/obj/item/belt

/datum/bot_scenario/duty/drake_hunt/belt_burnt/post_spawn()
	..()
	var/obj/item/storage/belt/webbing = bot.belt
	for(var/obj/item/reagent_containers/hypospray/medipen/P in webbing)
		qdel(P)
	new /obj/item/wormhole_jaunter(webbing)
	new /obj/item/reagent_containers/hypospray/medipen/survival(bot.back || webbing) //the kit check wants one: in the bag, not on the belt

/datum/bot_scenario/duty/drake_hunt/belt_burnt/check()
	if(bot.stat == DEAD)
		fail_reason = "died"
		return BOT_GYM_FAIL
	if(!dropped_at)
		for(var/line in transcript)
			if(findtext(line, "fighting it"))
				dropped_at = world.time
				belt = bot.belt
				bot.dropItemToGround(belt)
				log_line("the belt falls at its feet: [belt] at [bot_coord(get_turf(belt))]")
				break
		return BOT_GYM_PENDING
	if(!QDELETED(belt) && (belt in bot.GetAllContents()))
		log_line("the belt's back on it after [(world.time - dropped_at) / 10] s")
		return BOT_GYM_PASS
	if(world.time > dropped_at + 4 SECONDS)
		fail_reason = "the belt's still at [QDELETED(belt) ? "nowhere" : bot_coord(get_turf(belt))] after four seconds"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// ready_in_hand() (bot_human.dm) for something inside what the other hand holds: that hand keeps hold of it. A drake hunter with its
/// accelerator in one hand and its belt (picked up off the floor) in the other set the belt down to free a hand for the jaunter in it, and
/// died by the drake (Bot Shift route4, Pat Holloway).
/datum/bot_scenario/draw_from_held_belt
	name = "items: the accelerator in one hand and a belt in the other, the jaunter on the belt comes out into a hand, the belt kept"
	desc = "A miner holds its accelerator and its webbing, a jaunter in the webbing. It takes the jaunter in hand. The webbing stays with it, not set down on the floor."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/wormhole_jaunter/jaunter
	var/obj/item/storage/belt/mining/webbing
	var/drawn = FALSE

/datum/bot_scenario/draw_from_held_belt/post_spawn()
	for(var/obj/item/I in bot.held_items)
		qdel(I)
	if(bot.back)
		qdel(bot.back) //no room in a bag for the belt (the hunter's was full): set down, if it goes anywhere
	for(var/obj/item/I in list(bot.l_store, bot.r_store, bot.belt, bot.wear_id))
		qdel(I)
	if(bot.w_uniform)
		qdel(bot.w_uniform) //burnt away, as in the fight: nothing for a belt to hang from
	webbing = new(get_turf(bot))
	jaunter = new(webbing)
	bot.put_in_l_hand(new /obj/item/gun/energy/kinetic_accelerator(bot))
	bot.put_in_r_hand(webbing)
	if(bot.get_active_held_item() != webbing)
		bot.swap_hand() //the belt in the hand it was just picked up with, as in the fight

/datum/bot_scenario/draw_from_held_belt/make_goal()
	return null

/datum/bot_scenario/draw_from_held_belt/check()
	if(!drawn)
		drawn = TRUE
		var/got = brain.ready_in_hand(jaunter)
		log_line("ready_in_hand: [got], jaunter in [jaunter.loc], webbing in [webbing.loc], hands [english_list(bot.held_items, "empty")]")
		return BOT_GYM_PENDING
	if(isturf(webbing.loc))
		fail_reason = "the webbing's on the floor"
		return BOT_GYM_FAIL
	if(bot.is_holding(jaunter))
		return BOT_GYM_PASS
	fail_reason = "the jaunter's in [jaunter.loc]"
	return BOT_GYM_FAIL

/// warm_up_from_frost() (goals/lavaland_gear.dm): frozen by a watcher's blast, a survival medipen out of the bag. A raider walked on frozen and
/// died with two in her bag (Bot Shift route4 run1, Shay Okonkwo).
/datum/bot_scenario/frozen_by_watcher
	name = "mining: frozen by a watcher's blast, the miner uses a survival medipen from its bag"
	desc = "A miner with a survival medipen in its bag is chilled to 80 K, as a watcher's freezing blast does. It injects the pen."
	job = "Shaft Miner"
	time_limit = 15 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/reagent_containers/hypospray/medipen/survival/pen

/datum/bot_scenario/frozen_by_watcher/post_spawn()
	pen = new(bot.back || get_turf(bot))
	bot.bodytemperature = 80

/datum/bot_scenario/frozen_by_watcher/make_goal()
	return null

/datum/bot_scenario/frozen_by_watcher/check()
	if(bot.reagents?.has_reagent(/datum/reagent/medicine/leporazine))
		log_line("leporazine in it at [round(bot.bodytemperature)] K")
		return BOT_GYM_PASS
	if(bot.stat == DEAD)
		fail_reason = "died"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING
