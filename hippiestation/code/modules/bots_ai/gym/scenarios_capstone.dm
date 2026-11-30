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

/// Capstone 1, the megafauna step (goals/megafauna.dm): an ash drake at the far end of a long room, and a geared miner who sees it.
/datum/bot_scenario/duty/drake_hunt
	name = "capstone 1: a geared miner sees an ash drake, fights it from range dodging its fire, swoop and lava, and opens its chest"
	desc = "An ash drake in a big room with a long tunnel out of it to the west in Lavaland's thin air, and a mid-skill bold miner with a kinetic accelerator (a damage mod and a cooldown mod on), two survival medipens in its webbing and an explorer suit. It spots the drake, goes after it, keeps two or three tiles off it while it shoots, gets off fire lines, out of the swoop's circle and off lava warnings, uses a medipen when it's hurt, and once the drake is down opens its chest and takes the loot. Backing off alive when it goes badly is no failure; dying is."
	job = "Shaft Miner"
	time_limit = 480 SECONDS
	// A measure, not a test: a good fight with this kit is won about one time in three (CAPSTONE_SCOPE's bar). Run it by name, a dozen times.
	ladder_only = TRUE
	layout = list(
		"###########################################################",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"#.........................B.......z......................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################...............................#",
		"###########################################################")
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
	layout = list(
		"###########",
		"#vvvRRR...#",
		"#BvvRRR...#",
		"#vvvRRR...#",
		"###########")
	var/asked = FALSE

/datum/bot_scenario/dig_out_for_air/setup()
	for(var/turf/T in markers["R"])
		T.ChangeTurf(/turf/closed/mineral/volcanic, flags = CHANGETURF_IGNORE_AIR)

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
		"#B.....g.#",
		"##########")
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast/goliath //the kind Lavaland has: the base goliath has no hide to give
	var/asked = FALSE
	var/in_ripley = FALSE
	var/obj/mecha/working/ripley/ripley

/datum/bot_scenario/goliath_plates/setup()
	arena_area.outdoors = TRUE
	goliath = new(first_marker("g"))
	goliath.death()
	place("g", goliath)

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

/// The Ripley's diamond drill (goals/mech_upgrade.dm): researched, a Roboticist prints it and puts it on the Ripley left by the fabricator
/datum/bot_scenario/ripley_diamond_drill
	name = "robotics: the exosuit diamond drill researched, the roboticist prints one and fits it to the Ripley by the fabricator"
	desc = "An exosuit fabricator with metal and diamond beside it, the Exosuit Diamond Drill researched, and an empty Ripley with the plain drill on it. The roboticist prints the diamond drill and clicks it onto the Ripley, the drill a miner's Ripley then digs with. Nobody upgraded a Ripley before."
	job = "Roboticist"
	time_limit = 90 SECONDS
	layout = list(
		"###########",
		"#B..k.c...#",
		"#.aad.....#",
		"#......r..#",
		"#.........#",
		"###########")
	var/obj/mecha/working/ripley/ripley
	var/was_researched = FALSE

/datum/bot_scenario/ripley_diamond_drill/setup()
	var/obj/machinery/mecha_part_fabricator/F = new(first_marker("k"))
	F.setDir(SOUTH)
	place("k", F)
	for(var/turf/T in markers["a"])
		place("a", new /obj/item/stack/sheet/metal(T, 50))
	place("d", new /obj/item/stack/sheet/mineral/diamond(first_marker("d"), 10))
	place("c", new /obj/machinery/computer/rdconsole/core(first_marker("c"))) //what the fabricator syncs from
	ripley = new(first_marker("r"))
	place("r", ripley)
	var/obj/item/mecha_parts/mecha_equipment/drill/plain = new(first_marker("r"))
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
