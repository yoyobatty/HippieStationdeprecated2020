// Bot Gym scenarios for Science (goals/science.dm).
//
// Layout letters used here: C an R&D console.

/datum/bot_scenario/duty/science
	duty_type = /datum/bot_duty/research
	job = "Scientist"
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/science/setup()
	// The station's servers have barely started: enough in the bank for the first node or two. A web of the console's own: two runs
	// sharing the station's spent each other's points.
	for(var/turf/T in markers["C"])
		place("C", private_rd_console(T, 8000))

/datum/bot_scenario/duty/science/research
	name = "scientist unlocks research at the console"
	desc = "Points in the bank and an R&D console down the corridor. The scientist walks over and unlocks what the department can afford, one node per click - not from across the room."
	layout = list(
		"#########",
		"#B.....C#",
		"#########")

/datum/bot_scenario/duty/science/research/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (brain.nodes_researched && brain.state == BOT_STATE_WANDER) ? BOT_GYM_PASS : BOT_GYM_PENDING

// The bench (goals/rnd_bench.dm). Letters: C an R&D console, h a protolathe, e a stack of metal, z a stack of glass.
/datum/bot_scenario/duty/bench
	duty_type = /datum/bot_duty/rnd_bench
	job = "Scientist"
	time_limit = 240 SECONDS //long enough for the lathe to catch fire and the bot to start again
	kit_backpack = list(/obj/item/screwdriver)

/datum/bot_scenario/duty/bench/setup()
	for(var/turf/T in markers["h"])
		place("h", new /obj/machinery/rnd/production/protolathe(T))
	for(var/turf/T in markers["C"])
		var/obj/machinery/computer/rdconsole/core/C = place("C", new /obj/machinery/computer/rdconsole/core(T))
		C.SyncRDevices()
	for(var/turf/T in markers["e"])
		place("e", new /obj/item/stack/sheet/metal/fifty(T))
	for(var/turf/T in markers["z"])
		place("z", new /obj/item/stack/sheet/glass/fifty(T))
	SSresearch.science_tech.research_node_id("engineering", TRUE, FALSE)

/datum/bot_scenario/duty/bench/upgrade
	name = "scientist stocks the lathe, prints parts and upgrades it"
	desc = "A protolathe with an R&D console, the silo as it stands, and sheets on the floor. The scientist prints an RPED and better parts, carries them to the machine and fits them with the panel open, then syncs the console again: opening a lathe unlinks it."
	layout = list(
		"##########",
		"#B.h.C...#",
		"#........#",
		"#e.z.....#",
		"##########")

/datum/bot_scenario/duty/bench/upgrade/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/rnd/production/protolathe/L = first_placed("h")
	var/obj/machinery/computer/rdconsole/C = first_placed("C")
	if(!brain.machines_upgraded || L.panel_open)
		return BOT_GYM_PENDING
	var/rating = 0
	for(var/obj/item/stock_parts/manipulator/M in L.component_parts)
		rating = max(rating, M.rating)
	if(rating < 2)
		fail_reason = "it says it upgraded the lathe, and the lathe's manipulators are still tier [rating]"
		return BOT_GYM_FAIL
	return C.linked_lathe == L ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/bench/upgrade/no_silver
	name = "upgrades: with the bluespace RPED researched and no silver for it, the lab prints a plain one"
	desc = "No RPED in the lab, the bluespace one researched, and metal and glass but no silver. It asked Mining for silver all shift and upgraded nothing, with a plain RPED there to be printed."

/datum/bot_scenario/duty/bench/upgrade/no_silver/setup()
	..()
	SSresearch.science_tech.research_node_id("bluespace_basic", TRUE, FALSE)
	SSresearch.science_tech.research_node_id("practical_bluespace", TRUE, FALSE)

// Tonight's upgrade scenarios (night 2026-12-05): the lathe sparked, and the gym gave the scientist its duty again every second while it
// kept clear, seven walks back to the lathe and away in seven seconds.
/datum/bot_scenario/duty/bench/round/sparked
	name = "upgrades: the lathe sparks after the first print, the scientist keeps clear till it's over, not back at it every second"
	desc = "As the upgrade round, with the lathe's malfunction warning (the sizzle and sparks) just after its first print, and no fire after it. The scientist steps out of its sight for the few seconds a fire would burn, then goes back to work."
	var/sparked_at = 0
	var/starts_at_spark = 0

/datum/bot_scenario/duty/bench/round/sparked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/rnd/production/protolathe/L = first_placed("h")
	if(!sparked_at && brain.designs_printed >= 1)
		sparked_at = world.time
		starts_at_spark = goal_attempts
		bot_notice_sizzle(L)
		log_line("the lathe sparks, [get_dist(bot, L)] tiles from the scientist")
	if(sparked_at && world.time < sparked_at + 6 SECONDS && goal_attempts - starts_at_spark >= 3)
		fail_reason = "went back to work at the sparking lathe [goal_attempts - starts_at_spark] times while keeping clear of it"
		return BOT_GYM_FAIL
	return ..()

// Upgrade rounds (2026-11-08). More letters: u a recharger, j a cell charger, A a destructive analyzer. An RPED waits on the lathe.
/datum/bot_scenario/duty/bench/round
	name = "upgrades: a scientist prints a whole round's parts, then fits the machines one after another"
	desc = "The user's ruling: upgrade rounds. A lathe, two rechargers and a cell charger in the lab, an empty RPED on the lathe. Everything they need is printed first, then fitted machine after machine: no going back to the lathe between them."
	layout = list(
		"##############",
		"#B.h.C.......#",
		"#............#",
		"#e.z.........#",
		"#..........u.#",
		"#.u........j.#",
		"##############")
	var/rped_type = /obj/item/storage/part_replacer
	/// Prints by the time the first machine was fitted.
	var/printed_at_first_fit

/datum/bot_scenario/duty/bench/round/setup()
	..()
	for(var/turf/T in markers["u"])
		place("u", new /obj/machinery/recharger(T))
	for(var/turf/T in markers["j"])
		place("j", new /obj/machinery/cell_charger(T))
	new rped_type(get_turf(first_placed("h")))

/// Whether every machine of this letter has its capacitors (or manipulators, for the lathe) past tier 1, panel shut.
/datum/bot_scenario/duty/bench/proc/all_upgraded(mark, part_type)
	for(var/obj/machinery/M in placed[mark])
		if(M.panel_open)
			return FALSE
		for(var/obj/item/stock_parts/P in M.component_parts)
			if(istype(P, part_type) && P.rating < 2)
				return FALSE
	return TRUE

/datum/bot_scenario/duty/bench/round/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.machines_upgraded && isnull(printed_at_first_fit))
		printed_at_first_fit = brain.designs_printed
	if(!isnull(printed_at_first_fit) && brain.designs_printed > printed_at_first_fit)
		fail_reason = "went back to print after fitting the first machine ([printed_at_first_fit] printed by then, [brain.designs_printed] now)"
		return BOT_GYM_FAIL
	var/obj/machinery/computer/rdconsole/C = first_placed("C")
	if(all_upgraded("u", /obj/item/stock_parts/capacitor) && all_upgraded("j", /obj/item/stock_parts/capacitor) && all_upgraded("h", /obj/item/stock_parts/manipulator) && C.linked_lathe == first_placed("h"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Super capacitors researched (adv_power) and only the metal and glass off the floor in the lathe. Science's round planned super capacitors,
/// the lathe couldn't pay for them, nothing was printed and the bench rested three minutes at a time (full gym, 2026-12-10).
/datum/bot_scenario/duty/bench/round/no_gold
	name = "upgrades alone: super capacitors researched and no gold in the lathe, the round fits advanced ones rather than none"
	station_wide = TRUE // Every other arena in the round would see the super capacitors researched. Run it by name, on its own.
	desc = "As a whole round's parts and then the machines, with super capacitors researched and no gold to print them with. It prints advanced capacitors, a tier down, and fits them."

/datum/bot_scenario/duty/bench/round/no_gold/setup()
	..()
	SSresearch.science_tech.research_node_id("adv_power", TRUE, FALSE)

// Tonight's full gyms (night 2026-12-05): 13 of the 14 upgrade scenario fails had the lathe malfunction, and the scientist caught fire at the
// machine it was fitting, dropped and rolled, and left the machine out of its rounds for half an hour.
/datum/bot_scenario/duty/bench/round/caught_fire
	name = "upgrades: set alight as it starts to fit a machine, the scientist puts itself out and fits the round after"
	desc = "As a whole round's parts and then the machines, with the scientist set alight as it starts on the first machine, as a lathe's malfunction does. It drops and rolls, and once it's out goes back to fitting."
	var/lit = FALSE

/datum/bot_scenario/duty/bench/round/caught_fire/check()
	if(!lit && istype(brain.current_goal, /datum/bot_goal/fit_upgrades))
		lit = TRUE
		bot.adjust_fire_stacks(4)
		bot.IgniteMob()
		log_line("set alight starting to fit [brain.current_goal.target]")
	return ..()

// Tonight's caught-fire scenario (night 2026-12-05): the lathe's panel left off, closing it given up, and Sync pressed every second after.
/datum/bot_scenario/duty/bench/panel_off_sync
	name = "upgrades: the only lathe's panel off and its closing resting, the scientist doesn't press Sync over and over"
	desc = "A lathe and an R&D console, the lathe's panel off and unlinked, and its closing given up for now, as after a fire. Sync doesn't link a lathe with its panel off: the scientist leaves the console be."
	layout = list(
		"##########",
		"#B.h.C...#",
		"#........#",
		"#e.z.....#",
		"##########")
	time_limit = 40 SECONDS

/datum/bot_scenario/duty/bench/panel_off_sync/post_spawn()
	..()
	var/obj/machinery/rnd/production/protolathe/L = first_placed("h")
	var/obj/machinery/computer/rdconsole/C = first_placed("C")
	L.panel_open = TRUE
	L.update_icon()
	C.linked_lathe = null
	L.linked_console = null
	LAZYSET(brain.upgrade_blocked, L, world.time + 10 MINUTES)

/// The bench's every start here is a Sync: there's nothing else it can do in this room with the lathe's panel off.
/datum/bot_scenario/duty/bench/panel_off_sync/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts >= 2)
		fail_reason = "went to press Sync [goal_attempts] times, with the only lathe's panel off and Sync unable to link it"
		return BOT_GYM_FAIL
	return world.time >= start_time + 25 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// Tonight's caught-fire scenario (night 2026-12-05): closing the lathe's panel given up while it rolled, and the lathe left for ten minutes.
// Letters: s where a screwdriver turns up.
/datum/bot_scenario/duty/bench/panel_fire
	name = "upgrades: closing a lathe's panel given up while alight, the scientist comes back to it once it's out"
	desc = "The lathe's panel off, as a fire mid-fit leaves it, the scientist alight and no screwdriver to hand, so closing it is given up. A screwdriver turns up on the floor a few seconds on, and the scientist comes back and shuts the panel."
	layout = list(
		"##########",
		"#B.h.C...#",
		"#......s.#",
		"#e.z.....#",
		"##########")
	time_limit = 70 SECONDS
	kit_backpack = list()
	var/driver_dropped = FALSE

/datum/bot_scenario/duty/bench/panel_fire/post_spawn()
	..()
	var/obj/machinery/rnd/production/protolathe/L = first_placed("h")
	var/obj/machinery/computer/rdconsole/C = first_placed("C")
	L.panel_open = TRUE
	L.update_icon()
	C.linked_lathe = null
	L.linked_console = null
	bot.adjust_fire_stacks(4)
	bot.IgniteMob()

/datum/bot_scenario/duty/bench/panel_fire/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/rnd/production/protolathe/L = first_placed("h")
	if(!driver_dropped && world.time >= start_time + 8 SECONDS)
		driver_dropped = TRUE
		new /obj/item/screwdriver(first_marker("s"))
		log_line("a screwdriver turns up, closing the panel [LAZYACCESS(brain.upgrade_blocked, L) > world.time ? "resting [DisplayTimeText(LAZYACCESS(brain.upgrade_blocked, L) - world.time)]" : "not resting"]")
	return L.panel_open ? BOT_GYM_PENDING : BOT_GYM_PASS

// Tonight's upgrade scenarios in a crowd (night 2026-12-05): a round wanted a phasic scanning module (silver), and nothing after it was printed.
// Letters: A a destructive analyzer.
/datum/bot_scenario/duty/bench/round/no_silver
	name = "upgrades: a round with a part the lab has no silver for prints the rest, and fits what it can"
	desc = "As an upgrade round, with a destructive analyzer in it and the phasic scanning module researched, which takes silver the lathe hasn't got. The scientist prints the rest of the round and fits it; the recharger gets its capacitor."
	layout = list(
		"##############",
		"#B.h.C.A.....#",
		"#............#",
		"#e.z.........#",
		"#..........u.#",
		"##############")

/datum/bot_scenario/duty/bench/round/no_silver/setup()
	for(var/turf/T in markers["A"])
		place("A", new /obj/machinery/rnd/destructive_analyzer(T))
	..() // the console after the analyzer, so its Sync finds it
	SSresearch.science_tech.research_node_id("bluespace_basic", TRUE, FALSE)
	SSresearch.science_tech.research_node_id("practical_bluespace", TRUE, FALSE)

// Tonight's caught-fire scenario (night 2026-12-05): the lathe resting, junk in the RPED and no analyzer, and the RPED put back every second.
/datum/bot_scenario/duty/bench/junk_no_analyzer
	name = "upgrades: old parts in the RPED and no analyzer to put them through, the scientist doesn't keep putting the RPED back"
	desc = "An RPED of old parts on the lathe, nothing to upgrade for now (the lathe resting) and no destructive analyzer in the lab. Putting the RPED back does nothing for the old parts: the scientist leaves it be."
	layout = list(
		"##########",
		"#B.h.C...#",
		"##########")
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/bench/junk_no_analyzer/setup()
	..()
	var/obj/item/storage/part_replacer/R = new(get_turf(first_placed("h")))
	for(var/path in list(/obj/item/stock_parts/capacitor, /obj/item/stock_parts/manipulator, /obj/item/stock_parts/matter_bin))
		new path(R)

/datum/bot_scenario/duty/bench/junk_no_analyzer/post_spawn()
	..()
	LAZYSET(brain.upgrade_blocked, first_placed("h"), world.time + 10 MINUTES)

/// The bench's every start here is the RPED put back: there's nothing else it can do in this room.
/datum/bot_scenario/duty/bench/junk_no_analyzer/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts >= 3)
		fail_reason = "put the RPED back [goal_attempts] times, with old parts in it and no analyzer to put them through"
		return BOT_GYM_FAIL
	return world.time >= start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/bench/full_rped
	name = "upgrades: an RPED full of old parts goes past the analyzer before more is printed into it"
	desc = "The user saw printed parts left on the lathe. The lab's RPED is full: fifty tier 1 parts. The scientist puts the old ones through the destructive analyzer until there's room, prints, picks every print up and fits the recharger. Nothing is left on the lathe."
	layout = list(
		"############",
		"#B.h.C.A...#",
		"#..........#",
		"#e.z.....u.#",
		"############")
	time_limit = 300 SECONDS // sixteen parts through the analyzer at a few seconds each, and the lathe can catch fire

/datum/bot_scenario/duty/bench/full_rped/setup()
	for(var/turf/T in markers["A"])
		place("A", new /obj/machinery/rnd/destructive_analyzer(T))
	..() // the console after the analyzer, so its Sync finds it
	for(var/turf/T in markers["u"])
		place("u", new /obj/machinery/recharger(T))
	var/obj/item/storage/part_replacer/R = new(get_turf(first_placed("h")))
	for(var/i in 1 to 10)
		for(var/path in list(/obj/item/stock_parts/capacitor, /obj/item/stock_parts/scanning_module, /obj/item/stock_parts/manipulator, /obj/item/stock_parts/micro_laser, /obj/item/stock_parts/matter_bin))
			new path(R)

/datum/bot_scenario/duty/bench/full_rped/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!all_upgraded("u", /obj/item/stock_parts/capacitor) || !all_upgraded("h", /obj/item/stock_parts/manipulator))
		return BOT_GYM_PENDING
	if(bot_parts_to_collect(first_placed("h")))
		return BOT_GYM_PENDING
	if(!brain.items_analyzed)
		fail_reason = "fitted with the RPED full and nothing through the analyzer"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/bench/brped_range
	name = "upgrades: a scientist with the bluespace RPED upgrades a machine from across the room, panel shut"
	desc = "The user's ruling: the bluespace RPED from range. It's on the lathe, the recharger six tiles off in plain sight. The parts go in from a distance: no screwdriver, no panel, the scientist never stands beside it."
	layout = list(
		"############",
		"#B.h.C.....#",
		"#..........#",
		"#e.z.......#",
		"#..........#",
		"#.........u#",
		"############")
	var/closest = 99
	var/panel_opened = FALSE

/datum/bot_scenario/duty/bench/brped_range/setup()
	..()
	for(var/turf/T in markers["u"])
		place("u", new /obj/machinery/recharger(T))
	new /obj/item/storage/part_replacer/bluespace(get_turf(first_placed("h")))

/datum/bot_scenario/duty/bench/brped_range/post_spawn()
	..()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(stepped))

/datum/bot_scenario/duty/bench/brped_range/proc/stepped(atom/movable/mover)
	SIGNAL_HANDLER
	var/obj/machinery/recharger/R = first_placed("u")
	if(R)
		closest = min(closest, get_dist(mover, R))

/datum/bot_scenario/duty/bench/brped_range/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/recharger/R = first_placed("u")
	if(R.panel_open)
		panel_opened = TRUE
	if(!all_upgraded("u", /obj/item/stock_parts/capacitor))
		return BOT_GYM_PENDING
	if(panel_opened || closest < 2)
		fail_reason = "upgraded the recharger [panel_opened ? "with its panel open" : "standing beside it"] (closest [closest] tiles)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/bench/brped_range/release_run()
	if(bot)
		UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	return ..()

// Slimes (goals/xenobiology.dm). Letters: X a slime console, y a slime behind glass, k a box of monkey cubes, a camera at n.
/datum/bot_scenario/duty/slimes
	duty_type = /datum/bot_duty/xenobiology
	job = "Scientist"
	time_limit = 90 SECONDS

/datum/bot_scenario/duty/slimes/setup()
	for(var/turf/T in markers["X"])
		place("X", new /obj/machinery/computer/camera_advanced/xenobio(T))
	for(var/turf/T in markers["k"])
		place("k", new /obj/item/storage/box/monkeycubes(T))
	for(var/turf/T in markers["y"])
		var/mob/living/simple_animal/slime/S = new(T)
		S.set_nutrition(S.get_hunger_nutrition() + 10)
		place("y", S)
	for(var/turf/T in markers["n"])
		var/obj/machinery/camera/cam = new(T)
		cam.network = list("ss13")
		cam.c_tag = "Bot Gym [REF(src)]"
		place("n", cam)

/datum/bot_scenario/duty/slimes/feed
	name = "scientist stocks the slime console and feeds the pen"
	desc = "A slime behind glass, a box of cubes on the floor, a console. The box goes to the console, a cube at a time, and a monkey comes down beside the slime without anybody going near it."
	layout = list(
		"#########",
		"#B.k....#",
		"#....X..#",
		"#wwwwwww#",
		"#y.....n#",
		"#########")

/datum/bot_scenario/duty/slimes/feed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.monkeys_fed ? BOT_GYM_PASS : BOT_GYM_PENDING

// The E.X.P.E.R.I-MENTOR (goals/experimentor.dm). Letters: M the machine, C an R&D console, q a spare part.
/datum/bot_scenario/duty/experimentor
	duty_type = /datum/bot_duty/experimentor
	job = "Scientist"
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/experimentor/setup()
	for(var/turf/T in markers["M"])
		place("M", new /obj/machinery/rnd/experimentor(T))
	for(var/turf/T in markers["C"])
		place("C", new /obj/machinery/computer/rdconsole/core(T))
	for(var/turf/T in markers["q"])
		place("q", new /obj/item/stock_parts/capacitor(T))
	GLOB.bot_experiment_notes -= /obj/item/stock_parts/capacitor
	GLOB.bot_experiment_findings -= /obj/item/stock_parts/capacitor

/datum/bot_scenario/duty/experimentor/test
	name = "scientist puts a spare part through the experimentor"
	desc = "A loose capacitor and the machine, unlinked. The scientist carries the part over, links the machine to the console, loads it and runs tests on it, keeping notes on what's been tried."
	layout = list(
		"#########",
		"#B.q.M.C#",
		"#.......#",
		"#########")

/datum/bot_scenario/duty/experimentor/test/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.experiments_run ? BOT_GYM_PASS : BOT_GYM_PENDING

// Digging (goals/mining.dm), without the shuttle. Letters: R plain rock, O a seam of iron, l lava.
/datum/bot_scenario/mining
	job = "Shaft Miner"
	time_limit = 60 SECONDS
	kit_hands = list(/obj/item/pickaxe)
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser)

/datum/bot_scenario/mining/setup()
	arena_area.outdoors = TRUE
	for(var/turf/T in markers["R"])
		T.ChangeTurf(/turf/closed/mineral/volcanic, /turf/open/floor/plating/asteroid/basalt) //the base under it, or digging it leaves the reserved level's space
	for(var/turf/T in markers["O"])
		T.ChangeTurf(/turf/closed/mineral/iron/volcanic, /turf/open/floor/plating/asteroid/basalt)
	for(var/turf/T in markers["l"])
		T.ChangeTurf(/turf/open/lava/smooth)

/datum/bot_scenario/mining/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/storage/bag/ore(bot), ITEM_SLOT_RPOCKET)
	ADD_TRAIT(bot, TRAIT_NOBREATH, "bot gym") //a tunnel dug in the arena has no air in it, and that's not what's being tried here

/datum/bot_scenario/mining/make_goal()
	return new /datum/bot_goal/mine_ore()

/datum/bot_scenario/mining/tunnel
	name = "miner tunnels to a seam the scanner shows, and takes the ore"
	desc = "Walks to the rock face, pulses the scanner, digs through plain rock to the seam behind it and steps on the ore: it goes in the satchel worn in a pocket."
	layout = list(
		"###########",
		"#B.....RRR#",
		"#......ROR#",
		"#......RRR#",
		"###########")

/datum/bot_scenario/mining/tunnel/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.ore_in_satchel() ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Not off to the next rock face with a beast after it (mine_ore/resolve_target(), goals/mining.dm). A miner with a goliath at its heels set
/// off for rock ten tiles away twice in a few seconds, and gave each walk up as the goliath caught it (Bot Shift night4 run12, Toni Achebe).
/datum/bot_scenario/mining/beast_at_heels
	name = "miner: a goliath after it, it doesn't walk off to the rock face till the goliath's gone"
	desc = "A miner with its accelerator, a seam behind rock, and a goliath four tiles off that's after it. For six seconds it doesn't set off for the rock. With the goliath gone it digs out the ore."
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/gun/energy/kinetic_accelerator)
	layout = list(
		"###########",
		"#B.....RRR#",
		"#......ROR#",
		"#....K.RRR#",
		"###########")
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast/goliath
	var/gone_at = 0

/datum/bot_scenario/mining/beast_at_heels/post_spawn()
	..()
	goliath = new(first_marker("K"))
	goliath.toggle_ai(AI_OFF)
	goliath.maxHealth = 5000
	goliath.health = 5000
	goliath.target = bot
	gone_at = world.time + 6 SECONDS

/datum/bot_scenario/mining/beast_at_heels/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!QDELETED(goliath))
		if(istype(brain.current_goal, /datum/bot_goal/mine_ore) && brain.current_goal.target)
			fail_reason = "set off for the rock at [bot_coord(get_turf(brain.current_goal.target))] with the goliath after it"
			return BOT_GYM_FAIL
		if(world.time < gone_at)
			return BOT_GYM_PENDING
		log_line("didn't go for the rock with the goliath after it; the goliath goes")
		QDEL_NULL(goliath)
		return BOT_GYM_PENDING
	if(!brain.current_goal)
		brain.assign_goal(new /datum/bot_goal/mine_ore())
	return brain.ore_in_satchel() ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/mining/beast_at_heels/release_run()
	if(!QDELETED(goliath))
		qdel(goliath)
	return ..()

/// Ash Kowalski's death (Bot Shift batch real_b97_hierophant run3): she ran ten tiles from the colossus, went back to digging twenty tiles
/// from it, and it walked over and shot her dead. Run by name: tools/bot_gym/run_bot_gym.sh "a colossus after it" 1
/datum/bot_scenario/mining/boss_at_heels
	name = "miner: a colossus after it fourteen tiles off, it doesn't walk off to the rock face"
	desc = "A miner with its accelerator, a seam behind rock, and a colossus fourteen tiles off that's after it. For six seconds it doesn't set off for the rock. With the colossus gone it digs out the ore."
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/gun/energy/kinetic_accelerator)
	layout = list(
		"#########################",
		"#C.............B.....RRR#",
		"#....................ROR#",
		"#....................RRR#",
		"#########################")
	var/mob/living/simple_animal/hostile/megafauna/colossus/boss
	var/gone_at = 0

/datum/bot_scenario/mining/boss_at_heels/post_spawn()
	..()
	boss = new(first_marker("C"))
	boss.toggle_ai(AI_OFF)
	boss.target = bot
	gone_at = world.time + 6 SECONDS

/datum/bot_scenario/mining/boss_at_heels/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!QDELETED(boss))
		if(istype(brain.current_goal, /datum/bot_goal/mine_ore) && brain.current_goal.target)
			fail_reason = "set off for the rock at [bot_coord(get_turf(brain.current_goal.target))] with the colossus after it, [get_dist(bot, boss)] tiles off"
			return BOT_GYM_FAIL
		if(world.time < gone_at)
			return BOT_GYM_PENDING
		log_line("didn't go for the rock with the colossus after it; the colossus goes")
		QDEL_NULL(boss)
		return BOT_GYM_PENDING
	if(!brain.current_goal)
		brain.assign_goal(new /datum/bot_goal/mine_ore())
	return brain.ore_in_satchel() ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/mining/boss_at_heels/release_run()
	if(!QDELETED(boss))
		qdel(boss)
	return ..()

/// The same death: run from the colossus, the run ended out of its reach and that was it. Run by name:
/// tools/bot_gym/run_bot_gym.sh "keeps running from a colossus" 1
/datum/bot_scenario/mining/boss_run_on
	name = "miner: keeps running from a colossus that's still after it once the first run's done"
	desc = "A colossus five tiles off is after the miner, which runs from it. With the run over and the colossus still after it, it runs again."
	time_limit = 30 SECONDS
	layout = list(
		"#########################################",
		"#.......................................#",
		"#...C....B..............................#",
		"#.......................................#",
		"#########################################")
	var/mob/living/simple_animal/hostile/megafauna/colossus/boss
	var/datum/bot_goal/run_from/first_run
	var/started = FALSE

/datum/bot_scenario/mining/boss_run_on/make_goal()
	return null

/datum/bot_scenario/mining/boss_run_on/post_spawn()
	..()
	boss = new(first_marker("C"))
	boss.toggle_ai(AI_OFF)
	boss.target = bot

/datum/bot_scenario/mining/boss_run_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started)
		started = TRUE
		brain.run_from(boss, "the colossus is on me")
		first_run = brain.current_goal
		if(!istype(first_run))
			fail_reason = "didn't run from the colossus at all"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	var/datum/bot_goal/run_from/now = brain.current_goal
	if(istype(now) && now != first_run)
		log_line("ran again, [get_dist(bot, boss)] tiles from the colossus")
		return BOT_GYM_PASS
	if(brain.current_goal != first_run && !brain.goal_chain_pending && world.time > start_time + 3 SECONDS)
		fail_reason = "the run over [get_dist(bot, boss)] tiles from the colossus, still after it, and it stopped there"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Max Adeyemi's and Kit Brannigan's deaths (Bot Shift batch real_b106_hierophant run3): each had a jaunter in the bag, ran from the colossus
/// on foot and was shot down. Run by name: tools/bot_gym/run_bot_gym.sh "jaunter in its bag, it jaunts" 1
/datum/bot_scenario/mining/boss_run_on/jaunter
	name = "miner: shot by a colossus with a jaunter in its bag, it jaunts away from it"
	desc = "As the run case, a wormhole jaunter in the miner's bag. Shot by the colossus, it uses the jaunter and doesn't run."
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/wormhole_jaunter/bot_gym)

/datum/bot_scenario/mining/boss_run_on/jaunter/post_spawn()
	..()
	// The wormhole opens on the arena's far end, not nowhere
	for(var/obj/item/wormhole_jaunter/bot_gym/J in bot.GetAllContents())
		J.gym_far = locate(boss.x + 30, boss.y, boss.z)

/datum/bot_scenario/mining/boss_run_on/jaunter/release_run()
	for(var/obj/effect/portal/jaunt_tunnel/T in range(3, bot))
		qdel(T)
	return ..()

/datum/bot_scenario/mining/boss_run_on/jaunter/check()
	if(bot_transcript_said("jaunting out:"))
		return BOT_GYM_PASS
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started)
		started = TRUE
		brain.on_attacked(boss, "shot", null)
		return BOT_GYM_PENDING
	if(istype(brain.current_goal, /datum/bot_goal/run_from))
		fail_reason = "ran from the colossus on foot with a jaunter in its bag"
		return BOT_GYM_FAIL
	if(world.time > start_time + 5 SECONDS)
		fail_reason = "never used the jaunter"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Ollie Strand's death (Bot Shift batch real_b106_miner run4): a goliath knocked his pick and accelerator out of his hands, and he walked off
/// to the outpost for another pick with his own at his feet. Run by name: tools/bot_gym/run_bot_gym.sh "its own pick at its feet" 1
/datum/bot_scenario/mining/pick_at_feet
	name = "miner: after a pick out on the rock with its own pick at its feet, it takes that one"
	desc = "A miner with no pick out in the open, a compact pickaxe on its tile, sent for a pick the way a miner on Lavaland is (one under a roof). It picks up the one at its feet."
	kit_hands = list()
	time_limit = 10 SECONDS
	layout = list(
		"###########",
		"#....B....#",
		"###########")

/datum/bot_scenario/mining/pick_at_feet/setup()
	..()
	new /obj/item/pickaxe/mini(first_marker("B"))

/datum/bot_scenario/mining/pick_at_feet/make_goal()
	var/datum/bot_goal/acquire_item_type/fetch = new()
	fetch.item_type = /obj/item/pickaxe
	fetch.lawful = TRUE
	fetch.under_a_roof = TRUE
	return fetch

/datum/bot_scenario/mining/pick_at_feet/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.find_carried_tool(/obj/item/pickaxe))
		return BOT_GYM_PASS
	if(world.time > start_time + 2 SECONDS && !istype(brain.current_goal, /datum/bot_goal/acquire_item_type))
		fail_reason = "didn't take the pick at its feet"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Avery Solano's death (Bot Shift batch real_b109_drake run4): she caught fire digging, and the roll and the burnt jumpsuit left her pick, her
/// tank, her webbing and her PDA with her ID in it on the floor. She took the tank back and walked off, and with no ID the outpost's doors
/// wouldn't open to her in the ash storm. Run by name: tools/bot_gym/run_bot_gym.sh "jumpsuit burns off as it digs" 3
/datum/bot_scenario/mining/burnt_off
	name = "miner: its jumpsuit burns off as it digs, it picks its PDA back up before it goes on"
	desc = "A miner digging at a seam, pick in one hand and its tank in the other, its PDA with its ID in it and a webbing on. It catches fire, rolls, and the jumpsuit burns away: everything falls. It picks up the PDA before it leaves the spot."
	kit_hands = list(/obj/item/pickaxe, /obj/item/tank/internals/oxygen)
	time_limit = 30 SECONDS
	layout = list(
		"###############",
		"#.B.RRR.......#",
		"#...ROR.......#",
		"#...RRR.......#",
		"###############")
	var/obj/item/pda/pda
	var/obj/item/storage/belt/webbing
	var/obj/item/pickaxe/pick
	var/turf/fell_at
	var/lit = FALSE
	/// Once it has the PDA, a few seconds more for the rest before it's judged
	var/pda_at = 0

/datum/bot_scenario/mining/burnt_off/post_spawn()
	..()
	var/obj/item/card/id/C = new(bot)
	C.registered_name = bot.real_name
	C.access = list(ACCESS_MINING)
	pda = new /obj/item/pda/shaftminer(bot)
	C.forceMove(pda)
	pda.id = C
	qdel(bot.wear_id)
	bot.equip_to_slot_or_del(pda, ITEM_SLOT_ID)
	qdel(bot.belt)
	webbing = new /obj/item/storage/belt/mining(bot)
	bot.equip_to_slot_or_del(webbing, ITEM_SLOT_BELT)
	pick = locate() in bot.held_items

/datum/bot_scenario/mining/burnt_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!fell_at)
		if(world.time < start_time + 3 SECONDS)
			return BOT_GYM_PENDING
		if(!bot.on_fire && !lit)
			lit = TRUE
			bot.adjust_fire_stacks(2)
			bot.IgniteMob()
			log_line("on fire at [bot_coord(get_turf(bot))]")
		// The roll drops what's in its hands, and then the jumpsuit burns away (in that order in Avery's log)
		if(length(bot.get_empty_held_indexes()) < 2)
			if(world.time > start_time + 15 SECONDS)
				fail_reason = "SETUP: its hands never emptied in the roll"
				return BOT_GYM_FAIL
			return BOT_GYM_PENDING
		fell_at = get_turf(bot)
		qdel(bot.w_uniform)
		log_line("rolled and the jumpsuit burnt away at [bot_coord(fell_at)]: PDA [bot_coord(get_turf(pda))], webbing [bot_coord(get_turf(webbing))], pick [bot_coord(get_turf(pick))]")
		return BOT_GYM_PENDING
	// The PDA, with the ID the outpost's doors read. With no jumpsuit the card's kept in hand (keeps_card_in_hand()), and the tank it
	// breathes from takes the other: the pick and the webbing don't always fit. A miner with no pick heads back up for one.
	var/list/contents = bot.GetAllContents()
	if(pda in contents)
		if(!pda_at)
			pda_at = world.time + 5 SECONDS
		if(world.time < pda_at)
			return BOT_GYM_PENDING
		log_line("has its PDA again, [get_dist(bot, fell_at)] tiles from where it fell; pick [(pick in contents) ? "too" : "left"], webbing [(webbing in contents) ? "too" : "left"]")
		return BOT_GYM_PASS
	if(get_dist(bot, fell_at) > 4 || world.time > start_time + 25 SECONDS)
		fail_reason = "left its PDA at [bot_coord(fell_at)], now at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Sam Delacroix's death (Bot Shift batch real_b113_drake run1): his jumpsuit burnt off on the way to a ruin and his PDA, webbing and GPS
/// fell where he rolled. The walk went on, and the PDA's turn on the pick-up list came after he was out of reach of it. With no ID the
/// outpost stayed shut to him and the next ash storm killed him. Run by name: tools/bot_gym/run_bot_gym.sh "burns off on its way" 3
/datum/bot_scenario/mining/burnt_off/on_the_way
	name = "miner: its jumpsuit burns off on its way somewhere, it picks its PDA back up before it walks on"
	desc = "As the digging case, with the miner walking across the open ground to a spot forty tiles off. It catches fire on the way, rolls, and the jumpsuit burns away. It takes the PDA back before it walks on."
	layout = list(
		"############################################",
		"#..........................................#",
		"#B........................................T#",
		"#..........................................#",
		"############################################")

/datum/bot_scenario/mining/burnt_off/on_the_way/make_goal()
	return new /datum/bot_goal/trek_to(first_marker("T"))

/// Reese Tanaka's death (Bot Shift batch real_b109_colossus run1): sick with a flesh-eating virus, he was taking his ore box up to the
/// shuttle when mind_injuries() (goals/self_heal.dm) dropped it for him to see to himself. He had nothing to use, and died in the outpost.
/// Run by name: tools/bot_gym/run_bot_gym.sh "nothing to treat with, it keeps on taking" 3
/datum/bot_scenario/mining/hurt_trip_up
	name = "miner: badly hurt on Lavaland with nothing to treat with, it keeps on taking its ore box up"
	desc = "A miner at 40 health on Lavaland with nothing on it to treat itself with, partway through hauling its ore box up to the shuttle. The trip up is how it gets to Medbay, and it keeps on with it."
	lavaland_stand_in = TRUE
	time_limit = 10 SECONDS
	layout = list(
		"#########",
		"#B.o...z#",
		"#########")
	var/datum/bot_goal/haul_ore_box/haul

/datum/bot_scenario/mining/hurt_trip_up/make_goal()
	return null

/datum/bot_scenario/mining/hurt_trip_up/post_spawn()
	..()
	brain.gym_scripted = FALSE
	bot.adjustBruteLoss(60)

/datum/bot_scenario/mining/hurt_trip_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!haul)
		haul = new(new /obj/structure/ore_box(first_marker("o")), first_marker("z"))
		brain.current_goal = haul
		brain.state = BOT_STATE_GOAL
		log_line("hauling its ore box up at [round(bot.health)] health")
	if(brain.current_goal != haul)
		fail_reason = "dropped the trip up for [brain.current_goal ? brain.current_goal.type : "nothing"] at [round(bot.health)] health"
		return BOT_GYM_FAIL
	if(world.time > start_time + 3 SECONDS)
		return BOT_GYM_PASS
	brain.next_injury_look = 0
	brain.mind_injuries()
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/hurt_trip_up/release_run()
	if(brain?.current_goal == haul)
		brain.current_goal = null
		brain.state = BOT_STATE_WANDER
	..()

/// Jo Sandoval's and Corey Ishikawa's deaths (Bot Shift batch real_b110_bubblegum run3): bubblegum went after a hunter a few tiles from
/// where they were digging, and its charges went through them. Each died in one hit, Corey with a jaunter in his bag. Run by name:
/// tools/bot_gym/run_bot_gym.sh "a boss fighting somebody else close by" 3
/datum/bot_scenario/mining/boss_fighting_by
	name = "miner: a boss fighting somebody else close by, it jaunts out of its way"
	desc = "A miner digging, a jaunter in its bag, and bubblegum six tiles off after a hunter on its far side (its AI off, so the fight stays put). It isn't after the miner, but its charges go through whoever's in the way. The miner jaunts out."
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/wormhole_jaunter/bot_gym)
	time_limit = 15 SECONDS
	layout = list(
		"########################################",
		"#.....................RRR.B.....b...H..#",
		"#.....................ROR..............#",
		"#.....................RRR..............#",
		"#......................................#",
		"########################################")
	var/mob/living/simple_animal/hostile/megafauna/boss

/datum/bot_scenario/mining/boss_fighting_by/post_spawn()
	..()
	boss = new /mob/living/simple_animal/hostile/megafauna/bubblegum/gym(first_marker("b"))
	boss.toggle_ai(AI_OFF)
	boss.target = stand_in(first_marker("H"), "Hunter Stand-in")
	var/obj/item/wormhole_jaunter/bot_gym/J = locate() in bot.GetAllContents()
	if(J)
		J.gym_far = locate(bot.x - 30, bot.y, bot.z)

/datum/bot_scenario/mining/boss_fighting_by/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "jaunting out:"))
			return BOT_GYM_PASS
	if(world.time > start_time + 8 SECONDS)
		fail_reason = "still [get_dist(bot, boss)] tiles from the fight at [bot_coord(get_turf(bot))], doing [brain.current_goal ? brain.current_goal.type : "nothing"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/boss_fighting_by/release_run()
	if(!QDELETED(boss))
		qdel(boss)
	for(var/obj/effect/portal/jaunt_tunnel/T in range(3, first_marker("B")))
		qdel(T)
	..()

/// With no jaunter: it runs.
/datum/bot_scenario/mining/boss_fighting_by/on_foot
	name = "miner: a boss fighting somebody else close by, no jaunter, it runs out of its way"
	desc = "As the jaunter case, with no jaunter. It runs."
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser)

/datum/bot_scenario/mining/boss_fighting_by/on_foot/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/run_from))
		log_line("running from [boss] at [get_dist(bot, boss)] tiles")
		return BOT_GYM_PASS
	if(world.time > start_time + 8 SECONDS)
		fail_reason = "still [get_dist(bot, boss)] tiles from the fight at [bot_coord(get_turf(bot))], doing [brain.current_goal ? brain.current_goal.type : "nothing"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Jean Kovac's death (Bot Shift batch real_b110_colossus run3): wandering through the golem ship, she stood in its airlock, stepped out of
/// the doorway the way a bot does when it's stood still (idle_fidget(), bot_human.dm), and the step was on to the lava. Run by name:
/// tools/bot_gym/run_bot_gym.sh "stood in a doorway with lava on one side" 3
/datum/bot_scenario/mining/doorway_lava
	name = "miner: stood in a doorway with lava on one side, it steps out on the floor side"
	desc = "A miner stood still in an open airlock, lava on one side of it and floor on the other. Getting out of the doorway, it steps on to the floor."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#.Bl#",
		"#####")

/datum/bot_scenario/mining/doorway_lava/make_goal()
	return null

/datum/bot_scenario/mining/doorway_lava/setup()
	..()
	var/obj/machinery/door/airlock/external/A = new(first_marker("B"))
	A.open()

/datum/bot_scenario/mining/doorway_lava/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/here = get_turf(bot)
	if(istype(here, /turf/open/lava))
		fail_reason = "stepped out of the doorway on to the lava"
		return BOT_GYM_FAIL
	if(here != first_marker("B"))
		log_line("stepped out of the doorway to [bot_coord(here)]")
		return BOT_GYM_PASS
	if(world.time > start_time + 1 SECONDS)
		brain.idle_fidget()
	return BOT_GYM_PENDING

/// Emery Haldane's death (Bot Shift batch real_b97_drake run1): she'd seen the hierophant three tiles off, went back to digging five tiles
/// from it, and its walls shut her in and burnt her to death. Run by name: tools/bot_gym/run_bot_gym.sh "rock near a boss" 1
/datum/bot_scenario/mining/rock_near_boss
	name = "miner: rock near a boss it knows of isn't where it goes digging, it goes to the rock further off"
	desc = "Rock either side of the miner: the nearer lot seven tiles from a colossus it has seen (its AI off), the other well clear of it. It sets off for the far rock."
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/gun/energy/kinetic_accelerator)
	time_limit = 20 SECONDS
	layout = list(
		"#####################################",
		"#RRR....C.......B...............RRR#",
		"#ROR............................ROR#",
		"#RRR............................RRR#",
		"#####################################")
	var/mob/living/simple_animal/hostile/megafauna/colossus/boss

/datum/bot_scenario/mining/rock_near_boss/post_spawn()
	..()
	boss = new(first_marker("C"))
	boss.toggle_ai(AI_OFF)
	LAZYSET(brain.megafauna_seen, REF(boss), list(get_turf(boss), world.time))

/datum/bot_scenario/mining/rock_near_boss/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_goal/mine_ore/dig = brain.current_goal
	if(!istype(dig) || !dig.target)
		if(!brain.current_goal)
			brain.assign_goal(new /datum/bot_goal/mine_ore())
		return BOT_GYM_PENDING
	var/turf/face = get_turf(dig.target)
	if(get_dist(face, boss) <= 12)
		fail_reason = "set off for the rock at [bot_coord(face)], [get_dist(face, boss)] tiles from the colossus"
		return BOT_GYM_FAIL
	log_line("set off for the rock at [bot_coord(face)], [get_dist(face, boss)] tiles from the colossus")
	return BOT_GYM_PASS

/datum/bot_scenario/mining/rock_near_boss/release_run()
	if(!QDELETED(boss))
		qdel(boss)
	return ..()

/datum/bot_scenario/mining/boss_run_on/release_run()
	if(!QDELETED(boss))
		qdel(boss)
	return ..()

/datum/bot_scenario/mining/corner
	name = "miner's tunnel to a seam off to one side can be walked back out of"
	time_limit = 90 SECONDS
	max_goal_attempts = 1
	desc = "A seam up and across from the rock face. The tunnel goes square on, so there's a route back along it: it used to cut the corner, and bots don't route on the diagonal."
	layout = list(
		"###########",
		"#.....RRRO#",
		"#.....RRRR#",
		"#B....RRRR#",
		"###########")

/datum/bot_scenario/mining/corner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.ore_in_satchel())
		return BOT_GYM_PENDING
	var/turf/start = first_marker("B")
	if(get_turf(bot) == start)
		return BOT_GYM_PASS
	if(brain.state == BOT_STATE_WANDER && !istype(brain.current_goal, /datum/bot_goal/gym_reach))
		var/datum/bot_goal/gym_reach/back = new
		back.target = start
		brain.assign_goal(back)
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/goliath
	name = "miner shoots a goliath that's in the way, without being attacked"
	desc = "A goliath standing in the only way through, doing nothing. The miner gets the accelerator out and shoots it."
	time_limit = 30 SECONDS
	kit_hands = list(/obj/item/pickaxe)
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/gun/energy/kinetic_accelerator)
	layout = list(
		"#########",
		"#B....y.#",
		"#########")

/datum/bot_scenario/mining/goliath/setup()
	..()
	for(var/turf/T in markers["y"])
		var/mob/living/simple_animal/hostile/asteroid/goliath/G = new(T)
		G.toggle_ai(AI_OFF)
		place("y", G)

/datum/bot_scenario/mining/goliath/make_goal()
	var/datum/bot_goal/gym_reach/G = new
	G.target = first_marker("y")
	return G

/datum/bot_scenario/mining/goliath/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/mob/living/simple_animal/hostile/asteroid/goliath/G = first_placed("y")
	return (QDELETED(G) || G.health < G.maxHealth) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/mining/lava
	name = "miner won't dig a seam on the edge of a lava lake"
	desc = "The only rock in reach is beside lava, where the air catches. The miner leaves it alone, and doesn't step in the lava either."
	time_limit = 20 SECONDS
	layout = list(
		"###########",
		"#B.....llR#",
		"#......lOR#",
		"#......llR#",
		"###########")

/datum/bot_scenario/mining/lava/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.ores_mined)
		fail_reason = "it dug a seam beside lava"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/lava/on_timeout()
	return BOT_GYM_PASS

// Ore boxes (goals/mining_ore_box.dm). Letters: o an ore box, d where the box is to go, R the ore redemption machine, its input the tile
// north of it.
/datum/bot_scenario/ore_box
	job = "Shaft Miner"
	time_limit = 60 SECONDS
	max_goal_attempts = 2
	var/obj/structure/ore_box/box
	var/obj/machinery/mineral/ore_redemption/machine
	/// Ore put in the satchel before the run
	var/satchel_ore = 0
	var/turf/start

/datum/bot_scenario/ore_box/build_tile(turf/T, char)
	switch(char)
		if("o")
			box = place(char, new /obj/structure/ore_box(T))
		if("R")
			machine = place(char, new /obj/machinery/mineral/ore_redemption(T))
		else
			return ..()

/datum/bot_scenario/ore_box/post_spawn()
	var/obj/item/storage/bag/ore/bag = new(bot)
	bot.equip_to_slot_or_del(bag, ITEM_SLOT_RPOCKET)
	if(satchel_ore)
		new /obj/item/stack/ore/iron(bag, satchel_ore)
	ADD_TRAIT(bot, TRAIT_NOBREATH, "bot gym")
	start = get_turf(bot)

/datum/bot_scenario/ore_box/release_run()
	brain?.let_go_of_ore_box()
	return ..()

/datum/bot_scenario/ore_box/fill
	satchel_ore = 44

/// Bot Shift night7 run12, Devon Whitfield: the box pulled off the ore machine's input onto one of its two open sides. P a photocopier, as
/// beside MetaStation's machine.
/datum/bot_scenario/ore_box/delivered_aside
	name = "miner: its ore box emptied at the ore machine, it pulls it off somewhere that isn't beside the input"
	desc = "The ore machine with a photocopier on one side of its input. The miner takes its box of ore over, waits while it's emptied and pulls it a few tiles off, keeping the input's open sides clear."
	layout = list(
		"#########",
		"#B......#",
		"#.....o.#",
		"#.......#",
		"#.P.....#",
		"###R#####",
		"#########")

/// On T or the next tile over, not counting diagonals (as bot_box_beside(), which the before side of an A/B hasn't got).
/proc/bot_gym_beside(turf/A, turf/T)
	return A == T || (get_dist(A, T) == 1 && (get_dir(A, T) in GLOB.cardinals))

/datum/bot_scenario/ore_box/delivered_aside/build_tile(turf/T, char)
	if(char == "P")
		place(char, new /obj/machinery/photocopier(T))
		return
	return ..()

/datum/bot_scenario/ore_box/delivered_aside/post_spawn()
	..()
	new /obj/item/stack/ore/iron(box, 40)
	brain.mining_ore_box = WEAKREF(box)
	GLOB.bot_ore_box_users[REF(box)] = WEAKREF(brain)

/datum/bot_scenario/ore_box/delivered_aside/issue_goal()
	goal_attempts++
	if(!brain.try_deliver_ore_box())
		log_line("not taking the box over (attempt [goal_attempts]/[max_goal_attempts])")

/datum/bot_scenario/ore_box/delivered_aside/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/input = get_step(machine, machine.input_dir)
	if(bot_ore_count(box) || box.loc == input || bot.pulling == box || brain.current_goal)
		return BOT_GYM_PENDING
	if(bot_gym_beside(get_turf(box), input))
		fail_reason = "left the box beside the input, at [bot_coord(get_turf(box))]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/ore_box/delivered_aside/on_timeout()
	fail_reason = "[bot_ore_count(box)] ore in the box, the box at [bot_coord(get_turf(box))], the input at [bot_coord(get_step(machine, machine.input_dir))]"
	return BOT_GYM_FAIL

/// What the mining duty does on Lavaland with a full satchel (the gym's level isn't Lavaland)
/datum/bot_scenario/ore_box/fill/issue_goal()
	goal_attempts++
	if(!brain.try_fill_ore_box())
		log_line("no ore box to fill (attempt [goal_attempts]/[max_goal_attempts])")

/datum/bot_scenario/ore_box/fill/far
	name = "miner: its satchel full and the only ore box 15 tiles off, it empties the satchel into it and pulls the box over to where it's digging"
	desc = "Miners rode the shuttle up with every full satchel, a trip about every three minutes. Now the satchel goes in an ore box, and a box far from the digging is pulled over and left within ten tiles of it."
	layout = list(
		"###################",
		"#o...............B#",
		"#.................#",
		"#.................#",
		"###################")

/datum/bot_scenario/ore_box/fill/far/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_ore_count(box) < satchel_ore || brain.ore_in_satchel() || bot.pulling == box || brain.current_goal)
		return BOT_GYM_PENDING
	if(get_dist(box, start) > 10)
		fail_reason = "it left the box [get_dist(box, start)] tiles from where it was digging"
		return BOT_GYM_FAIL
	if(!brain.find_carried_tool(/obj/item/storage/bag/ore) || !(brain.ore_satchel() in list(bot.r_store, bot.l_store, bot.belt)))
		fail_reason = "the satchel isn't back where it's worn"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/ore_box/fill/far/on_timeout()
	fail_reason = "[bot_ore_count(box)] ore in the box, [brain.ore_in_satchel()] in the satchel, the box [get_dist(box, start)] tiles from the digging"
	return BOT_GYM_FAIL

/// The same on a tank half gone, in Lavaland's air. A miner went for a fresh tank at the outpost's rack with the box in tow, took it into the
/// EVA room after it, and the box shut it in a corner there for almost five minutes (Bot Shift orebox4 run8, Kit Brannigan).
/datum/bot_scenario/ore_box/fill/far/tank_half
	name = "miner: pulling its ore box over on a tank half gone, it doesn't take the box along for a fresh tank"
	desc = "As the one above, in Lavaland's air, its tank down to two fifths and a tank dispenser beside the way. It gets the box over to its digging before it goes for a tank."
	layout = list(
		"###################",
		"#o...............B#",
		"#........T........#",
		"#.................#",
		"###################")
	var/obj/item/tank/internals/emergency_oxygen/engi/tank

/datum/bot_scenario/ore_box/fill/far/tank_half/build_tile(turf/T, char)
	if(char == "T")
		place(char, new /obj/structure/tank_dispenser/oxygen(T))
		return
	return ..()

/datum/bot_scenario/ore_box/fill/far/tank_half/setup()
	for(var/c in markers)
		for(var/turf/open/F in markers[c])
			F.air.parse_gas_string(LAVALAND_DEFAULT_ATMOS)
			F.update_visuals()

/datum/bot_scenario/ore_box/fill/far/tank_half/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	tank = new(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	// the gauge read full when it was handed out (tank_needs_refill()), and it's down to about 400 kPa now
	brain.last_seen_internals_tank = tank
	brain.internals_tank_max_pressure_seen = max(tank.air_contents.return_pressure(), 1000)
	tank.air_contents.parse_gas_string("o2=[round(0.164 * tank.volume, 0.01)];TEMP=293.15")
	bot.internal = tank
	log_line("the tank at [round(tank.air_contents.return_pressure())] kPa: low [brain.tank_needs_refill()], running out [brain.tank_running_out()]")

/datum/bot_scenario/ore_box/fill/far/tank_half/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.pulling == box)
		// The gauge's look, as off the Bot Gym (a gym bot only runs its scenario's errands)
		brain.gym_scripted = FALSE
		brain.next_air_trip_time = 0
		brain.mind_air_supply()
		brain.gym_scripted = TRUE
		if(bot.pulling == box && !istype(brain.current_goal, /datum/bot_goal/fill_ore_box))
			fail_reason = "went off for [brain.current_goal ? brain.current_goal.type : "nothing"] with the box in tow"
			return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/ore_box/fill/near
	name = "miner: its satchel full and an ore box five tiles off, it empties the satchel into it and leaves the box where it is"
	desc = "A box already near the digging stays put."
	time_limit = 30 SECONDS
	layout = list(
		"############",
		"#B....o....#",
		"#..........#",
		"############")
	var/turf/box_was

/datum/bot_scenario/ore_box/fill/near/post_spawn()
	..()
	box_was = get_turf(box)

/datum/bot_scenario/ore_box/fill/near/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_ore_count(box) < satchel_ore || brain.ore_in_satchel() || brain.current_goal)
		return BOT_GYM_PENDING
	if(get_turf(box) != box_was || bot.pulling == box)
		fail_reason = "it moved a box that was near enough already"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/ore_box/fill/near/on_timeout()
	fail_reason = "[bot_ore_count(box)] ore in the box, [brain.ore_in_satchel()] in the satchel"
	return BOT_GYM_FAIL

/datum/bot_scenario/ore_box/haul
	name = "miner: it pulls its ore box through an airlock and leaves it on the spot it was taking it to"
	desc = "As it takes the box aboard the mining shuttle. The box ends up on the spot itself, not a tile short of it, and the miner lets go."
	time_limit = 40 SECONDS
	layout = list(
		"############",
		"#B.o....D.d#",
		"#.......#..#",
		"############")

/datum/bot_scenario/ore_box/haul/make_goal()
	return new /datum/bot_goal/haul_ore_box(box, first_marker("d"))

/datum/bot_scenario/ore_box/haul/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_turf(box) != first_marker("d") || bot.pulling == box)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/ore_box/haul/on_timeout()
	fail_reason = "the box is at [bot_coord(box)], [get_dist(box, first_marker("d"))] tiles from the spot[bot.pulling == box ? ", still pulled" : ""]"
	return BOT_GYM_FAIL

/// A miner pulling its ore box north let go of it for an ash storm and popped its shelter capsule on the spot. The box came down inside the
/// shelter on the tile in front of its door, and the miner was shut in for the rest of the shift (Bot Shift orebox3 run11, Val Castillo).
/// The storm blows on the arenas' whole level, so it runs by name: tools/bot_gym/run_bot_gym.sh "isn't in front of the shelter's door" 1
/datum/bot_scenario/ore_box/storm_pod
	name = "miner: an ash storm with its ore box in tow, it pops the capsule where the box isn't in front of the shelter's door"
	desc = "A miner pulling its ore box north lets go of it for an ash storm and pops its shelter capsule. It pops it from a tile where the box won't be between it and the shelter's door."
	station_wide = TRUE
	time_limit = 20 SECONDS
	blast_margin = 3 //pop_shelter() looks 8 tiles round for a roof, and a step aside took that past the arena's reserved space
	layout = list(
		"###########",
		"#.........#",
		"#.........#",
		"#.........#",
		"#....B....#",
		"#....o....#",
		"#.........#",
		"#.........#",
		"#.........#",
		"###########")
	var/datum/weather/ash_storm/storm
	var/obj/item/survivalcapsule/capsule
	var/next_try = 0

/datum/bot_scenario/ore_box/storm_pod/setup()
	arena_area.outdoors = TRUE
	var/turf/start = first_marker("B")
	storm = new(list(start.z))
	storm.stage = MAIN_STAGE //never telegraphed, so it has no areas to blow on (can_weather_act())
	SSweather.processing += storm

/datum/bot_scenario/ore_box/storm_pod/post_spawn()
	..()
	capsule = new(bot)
	bot.equip_to_slot_or_del(capsule, ITEM_SLOT_LPOCKET) //the box let go of for the storm (drop_goals()), where it was in tow behind it

/datum/bot_scenario/ore_box/storm_pod/make_goal()
	return null

/datum/bot_scenario/ore_box/storm_pod/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(capsule) || !capsule.used)
		if(world.time >= next_try)
			next_try = world.time + 1 SECONDS
			INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pop_shelter)) //what the storm duty does out in the open
		return BOT_GYM_PENDING
	// The shelter comes down round the tile it's popped on, its door two tiles south (capsule_way_out())
	var/turf/center = get_turf(bot)
	log_line("popped at [bot_coord(center)], the box at [bot_coord(box)]")
	if(box.x == center.x && box.y < center.y && box.y >= center.y - 2)
		fail_reason = "popped it with the ore box between it and the shelter's door"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/ore_box/storm_pod/on_timeout()
	fail_reason = "never popped the capsule"
	return BOT_GYM_FAIL

/datum/bot_scenario/ore_box/storm_pod/release_run()
	if(storm)
		SSweather.processing -= storm
		storm.stage = END_STAGE
		QDEL_NULL(storm)
	if(!QDELETED(capsule))
		qdel(capsule)
	return ..()

/// The storm's duty looks again a second or two after it pops the capsule, before the shelter has come down. It used to set off for a roof
/// then, and gave the walk up a moment later (Bot Shift night4 run4, Ray Dubois). Now it waits for the capsule. Run by name:
/// tools/bot_gym/run_bot_gym.sh "waits for the shelter to come down" 1
/datum/bot_scenario/storm_capsule_waits
	name = "miner: an ash storm and no roof near, it pops the capsule and waits for the shelter to come down"
	desc = "A miner out in the open as an ash storm blows, with no roof anywhere near. The storm's duty pops its capsule, and its next looks leave it waiting while the shelter comes down around it. No walk to a roof is started."
	job = "Shaft Miner"
	station_wide = TRUE
	lavaland_stand_in = TRUE
	time_limit = 20 SECONDS
	blast_margin = 3
	layout = list(
		"###########",
		"#.........#",
		"#.........#",
		"#.........#",
		"#....B....#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"###########")
	var/datum/weather/ash_storm/storm
	var/obj/item/survivalcapsule/capsule
	var/next_look = 0

/datum/bot_scenario/storm_capsule_waits/setup()
	arena_area.outdoors = TRUE
	var/turf/start = first_marker("B")
	storm = new(list(start.z))
	storm.stage = MAIN_STAGE
	SSweather.processing += storm

/datum/bot_scenario/storm_capsule_waits/post_spawn()
	capsule = new(bot)
	capsule.can_use_on_station = TRUE //the arenas aren't on the mining level, and off it a capsule only opens emagged
	bot.equip_to_slot_or_del(capsule, ITEM_SLOT_LPOCKET)

/datum/bot_scenario/storm_capsule_waits/make_goal()
	return null

/datum/bot_scenario/storm_capsule_waits/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "/datum/bot_goal/shelter_from_storm"))
			fail_reason = "set off for a roof while the shelter came down"
			return BOT_GYM_FAIL
	if(QDELETED(capsule) && !brain.out_in_the_open())
		return BOT_GYM_PASS //it's deleted once the shelter's down
	if(world.time >= next_look)
		next_look = world.time + 5 //the duty's own looks are 1 to 2 seconds apart
		var/datum/bot_duty/shelter_from_storm/duty = bot_duty_of(/datum/bot_duty/shelter_from_storm)
		INVOKE_ASYNC(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), brain)
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_capsule_waits/on_timeout()
	fail_reason = QDELETED(capsule) ? "the shelter came down and it's still out in the open" : (capsule.used ? "the shelter never came down around it" : "never popped the capsule")
	return BOT_GYM_FAIL

/datum/bot_scenario/storm_capsule_waits/release_run()
	if(storm)
		SSweather.processing -= storm
		storm.stage = END_STAGE
		QDEL_NULL(storm)
	if(!QDELETED(capsule))
		qdel(capsule)
	return ..()

/// Morgan Vance's death (Bot Shift night7 run10): a storm on it in a fight with a goliath, it popped the capsule three tiles from the goliath.
/// The shelter came down round the goliaths too, and it was shut in with them. Run by name:
/// tools/bot_gym/run_bot_gym.sh "not with a goliath three tiles off" 1
/datum/bot_scenario/storm_capsule_waits/goliath_near
	name = "miner: an ash storm and no roof near, it pops the capsule, but not with a goliath three tiles off"
	desc = "As the storm with no roof near, a goliath three tiles off that can't be hurt and doesn't move. The capsule stays in its pocket for the first five seconds. Then the goliath's gone, and it pops the capsule."
	var/mob/living/simple_animal/hostile/asteroid/goliath/goliath
	var/gone_at = 0

/datum/bot_scenario/storm_capsule_waits/goliath_near/post_spawn()
	..()
	var/turf/start = first_marker("B")
	goliath = new(locate(start.x + 3, start.y, start.z))
	goliath.toggle_ai(AI_OFF)
	goliath.status_flags |= GODMODE
	gone_at = world.time + 5 SECONDS

/datum/bot_scenario/storm_capsule_waits/goliath_near/check()
	if(!QDELETED(goliath))
		if(capsule.used || QDELETED(capsule))
			fail_reason = "popped the capsule with the goliath [get_dist(bot, goliath)] tiles off"
			return BOT_GYM_FAIL
		if(world.time >= gone_at)
			log_line("the goliath's gone")
			QDEL_NULL(goliath)
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(capsule) && !brain.out_in_the_open())
		return BOT_GYM_PASS
	// The storm's duty looks, as in the case above. A walk for a roof is fine here, with the capsule kept back.
	if(world.time >= next_look)
		next_look = world.time + 5
		var/datum/bot_duty/shelter_from_storm/duty = bot_duty_of(/datum/bot_duty/shelter_from_storm)
		INVOKE_ASYNC(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), brain)
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_capsule_waits/goliath_near/release_run()
	if(!QDELETED(goliath))
		qdel(goliath)
	return ..()

/// Kai Lindqvist's death (Bot Shift night10b run2): running from a goliath as the storm came, it popped the capsule nine tiles ahead of it.
/// The goliath came in after it before the shelter was down.
/datum/bot_scenario/storm_capsule_waits/goliath_near/after_it
	name = "miner: an ash storm and no roof near, it doesn't pop the capsule with a goliath after it nine tiles back"
	desc = "As the storm with no roof near, a goliath nine tiles off and after it, out of the six it looks round. The capsule stays in its pocket for the first five seconds. Then the goliath's gone, and it pops the capsule."
	layout = list(
		"#####################",
		"#...................#",
		"#...................#",
		"#...................#",
		"#....B..............#",
		"#...................#",
		"#...................#",
		"#...................#",
		"#...................#",
		"#####################")

/datum/bot_scenario/storm_capsule_waits/goliath_near/after_it/post_spawn()
	..()
	var/turf/start = first_marker("B")
	goliath.forceMove(locate(start.x + 9, start.y, start.z))
	goliath.GiveTarget(bot)

/// Below middling skill a bot only pushes things out of its way. Its own ore box in front of a shut door, it pulls that aside too.
/datum/bot_scenario/ore_box/own_box_pull
	name = "miner: its own ore box in front of a shut door, a miner of little skill pulls it aside to get out"
	desc = "A miner of little skill in a small room, its own ore box in the one-tile way out between two walls, in front of the door. Pushing it only pushes it into the door. It pulls the box back into the room and walks out."
	time_limit = 30 SECONDS
	layout = list(
		"#######",
		"#..G..#",
		"###D###",
		"###o###",
		"#..B..#",
		"#.....#",
		"#######")

/datum/bot_scenario/ore_box/own_box_pull/post_spawn()
	..()
	brain.skill_override = 0.3
	brain.mining_ore_box = WEAKREF(box)

/datum/bot_scenario/ore_box/own_box_pull/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/datum/bot_scenario/ore_box/own_box_pull/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/door = first_marker("D")
	return bot.y >= door.y ? BOT_GYM_PASS : BOT_GYM_PENDING //through the doorway, past the box

/datum/bot_scenario/ore_box/own_box_pull/on_timeout()
	fail_reason = "still shut in behind its ore box"
	return BOT_GYM_FAIL

/datum/bot_scenario/ore_box/haul/pocket
	name = "miner: leaving its ore box on a spot with a dead end dug off it, it steps off the other way, not into the dead end behind the box"
	desc = "A miner stepped off the spot into the one-tile pocket it had just dug, pulled the box on to the spot and was shut in for four minutes (Bot Shift orebox2 run8). p is the pocket."
	layout = list(
		"###############",
		"#o.B....d.....#",
		"########p#....#",
		"###############")

/datum/bot_scenario/ore_box/haul/pocket/check()
	. = ..()
	if(. == BOT_GYM_PASS && get_turf(bot) == first_marker("p"))
		fail_reason = "it shut itself in the pocket behind the box"
		return BOT_GYM_FAIL

/datum/bot_scenario/ore_box/haul/dropped
	name = "miner: pulling its ore box when something comes up that can't wait, it lets go of the box"
	desc = "A miner pulling its box was sent to shelter from a storm, then went on mining with the box still in tow, and the box behind it shut it in its own tunnel (Bot Shift orebox2 run3)."
	time_limit = 20 SECONDS

/datum/bot_scenario/ore_box/haul/dropped/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.pulling != box)
		return BOT_GYM_PENDING
	brain.drop_goals("the gym's storm can't wait")
	if(bot.pulling == box)
		fail_reason = "still pulling the box with the job dropped"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/ore_box/haul/dropped/on_timeout()
	fail_reason = "it never had the box in tow"
	return BOT_GYM_FAIL

/datum/bot_scenario/ore_box/deliver
	name = "miner: up at the station with 120 ore in its ore box, it puts the box on the redemption machine's input and pulls it off once it's empty"
	desc = "The machine empties a box on its input, and ignores ore on the floor under one, so an empty box left there spoils the next satchel."
	time_limit = 60 SECONDS
	layout = list(
		"############",
		"#B..o......#",
		"#..........#",
		"#..........#",
		"#.......R..#",
		"############")
	var/delivered_before = 0

/datum/bot_scenario/ore_box/deliver/post_spawn()
	..()
	new /obj/item/stack/ore/iron(box, 50)
	new /obj/item/stack/ore/iron(box, 50)
	new /obj/item/stack/ore/glass(box, 20)
	brain.mining_ore_box = WEAKREF(box)
	GLOB.bot_ore_box_users[REF(box)] = WEAKREF(brain)
	delivered_before = brain.ores_delivered

/// What the mining duty does at the station (the gym's level isn't the station's)
/datum/bot_scenario/ore_box/deliver/issue_goal()
	goal_attempts++
	if(!brain.try_deliver_ore_box())
		log_line("no ore box to deliver (attempt [goal_attempts]/[max_goal_attempts])")

/datum/bot_scenario/ore_box/deliver/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/input = get_step(machine, machine.input_dir)
	if(bot_ore_count(box) || brain.current_goal || bot.pulling == box)
		return BOT_GYM_PENDING
	if(get_turf(box) == input)
		return BOT_GYM_PENDING
	if(brain.ores_delivered - delivered_before < 120)
		fail_reason = "[brain.ores_delivered - delivered_before] ore counted as delivered"
		return BOT_GYM_FAIL
	if(brain.my_ore_box())
		fail_reason = "it still thinks the empty box is its own"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/ore_box/deliver/on_timeout()
	var/turf/input = get_step(machine, machine.input_dir)
	fail_reason = "[bot_ore_count(box)] ore left in the box, [get_turf(box) == input ? "still on the input" : "[get_dist(box, input)] tiles from the input"]"
	return BOT_GYM_FAIL

/// Bot Shift orebox5 run6: every tile by the ore machine in MetaStation's Cargo Office has a vent or a holopad on it. None of them counted as
/// somewhere to leave a box, and a miner left its empty box on the input. The Ripley pressed against it for three minutes after.
/datum/bot_scenario/ore_box/deliver/holopads
	name = "miner: by an ore machine with a holopad on every tile, it still pulls its empty box off the input"
	desc = "A holopad or a vent under a tile doesn't stop a box being left on it. The miner pulls its emptied box off the input onto one."
	layout = list(
		"#########",
		"#.......#",
		"#.B.....#",
		"#..o....#",
		"####R####",
		"#########")

/datum/bot_scenario/ore_box/deliver/holopads/build_tile(turf/T, char)
	if(char != "#" && char != "R")
		new /obj/machinery/holopad(T)
	return ..()

/// Somebody's empty box left on the input. The miner pulls it off before it takes its own up.
/datum/bot_scenario/ore_box/deliver/stray
	name = "miner: an empty ore box somebody left on the redemption machine's input, it pulls that off before taking its own up"
	desc = "Nobody's using the box on the input and nobody's coming for it. The miner pulls it out of the way, then puts its own box through."
	max_goal_attempts = 3
	var/obj/structure/ore_box/stray

/datum/bot_scenario/ore_box/deliver/stray/post_spawn()
	..()
	stray = new(get_step(machine, machine.input_dir))

/datum/bot_scenario/ore_box/deliver/stray/check()
	. = ..()
	if(. == BOT_GYM_PASS && get_turf(stray) == get_step(machine, machine.input_dir))
		fail_reason = "the other box is still on the input"
		return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Asked for research, the parts first, and the departments' own upgrades
// ---------------------------------------------------------------------------------------------

/// A console with a techweb of its own, so a run's research doesn't move every other arena's.
/datum/bot_scenario/proc/private_rd_console(turf/T, points)
	var/obj/machinery/computer/rdconsole/core/console = new(T)
	console.stored_research.consoles_accessing -= console
	console.stored_research = new /datum/techweb
	console.stored_research.consoles_accessing[console] = TRUE
	if(points)
		console.stored_research.add_point_list(list(TECHWEB_POINT_TYPE_GENERIC = points))
	return console

/// Nothing asked for from before this run. By name, so ab_gym.sh's build from before the asking was written still compiles.
/proc/gym_clear_research_wanted()
	if("bot_research_wanted" in GLOB.vars)
		var/list/wanted = GLOB.vars["bot_research_wanted"]
		wanted.Cut()

/// Mining asked for a material (goals/mining_requests.dm)
/datum/bot_scenario/chat/mining_request
	name = "mining: asked for silver, the miner says it'll dig some and puts silver first"
	desc = "Somebody tells a shaft miner Science needs silver. It says it'll get some, and silver goes to the top of what the miners dig. The user asked Mining for materials and for silver over the radio in a played round, and nobody answered: there was no call for the miners."
	job = "Shaft Miner"
	layout = list(
		"#########",
		"#B.C....#",
		"#########")
	time_limit = 15 SECONDS

/datum/bot_scenario/chat/mining_request/post_spawn()
	..()
	if("bot_wanted_minerals" in GLOB.vars)
		var/list/wanted = GLOB.vars["bot_wanted_minerals"]
		wanted.Cut()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "Mining, science needs silver"), 2 SECONDS)

/datum/bot_scenario/chat/mining_request/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/wanted = GLOB.vars["bot_wanted_minerals"]
	var/list/lines = spoken()
	if(!length(lines) || !wanted?[MAT_SILVER])
		return BOT_GYM_PENDING
	if(findtext(lowertext(lines[1]), "where"))
		fail_reason = "asked where: \"[lines[1]]\""
		return BOT_GYM_FAIL
	log_line("said \"[lines[1]]\"")
	return BOT_GYM_PASS

/datum/bot_scenario/chat/research_request
	name = "science: asked to research stock parts, it says it's on it and researches the next of them"
	desc = "Somebody asks Science to its face to research stock parts. The scientist says it'll do it and researches the next node on the way to better parts. The user asked Science that on the radio in a played round and got \"where?\", and then nothing."
	job = "Scientist"
	layout = list(
		"#########",
		"#B.C...R#",
		"#########")
	time_limit = 40 SECONDS
	var/obj/machinery/computer/rdconsole/console

/datum/bot_scenario/chat/research_request/setup()
	for(var/turf/T in markers["R"])
		console = private_rd_console(T, 30000)
		place("R", console)

/datum/bot_scenario/chat/research_request/post_spawn()
	..()
	give_job_id(list(ACCESS_RESEARCH, ACCESS_TOX))
	gym_clear_research_wanted()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "Hey science, can you research stock parts?"), 2 SECONDS)

/datum/bot_scenario/chat/research_request/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(length(lines) && findtext(lowertext(lines[1]), "where"))
		fail_reason = "asked where: \"[lines[1]]\""
		return BOT_GYM_FAIL
	return console.stored_research.researched_nodes["engineering"] ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/research_request/self_serve
	name = "science: asked for research, a less keen scientist says come and do it yourself, and lets them into R&D"
	desc = "The same request to a scientist who'd sooner not (the user's ruling: by personality, some say they'll let you in to research it yourself). It says so, and when the asker is outside R&D's door it opens it for them."
	layout = list(
		"###########",
		"#B.C....D.#",
		"#R......#.#",
		"###########")
	var/obj/machinery/door/airlock/door

/datum/bot_scenario/chat/research_request/self_serve/setup()
	..()
	door = first_placed("D")
	door.req_access = list(ACCESS_RESEARCH)
	door.req_access_txt = "[ACCESS_RESEARCH]"

/datum/bot_scenario/chat/research_request/self_serve/post_spawn()
	..()
	brain.diligence = 0.3
	brain.gym_scripted = FALSE //letting them in is a duty of its own
	addtimer(CALLBACK(src, PROC_REF(walk_round)), 6 SECONDS)

/// Off round to R&D's door, the far side of it.
/datum/bot_scenario/chat/research_request/self_serve/proc/walk_round()
	if(!QDELETED(visitor))
		visitor.forceMove(get_step(door, EAST))
		log_line("visitor at the door, outside")

/datum/bot_scenario/chat/research_request/self_serve/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(!length(lines))
		return BOT_GYM_PENDING
	if(!findtext(lowertext(lines[1]), "yourself") && !findtext(lowertext(lines[1]), "let you in"))
		fail_reason = "said \"[lines[1]]\""
		return BOT_GYM_FAIL
	return door.density ? BOT_GYM_PENDING : BOT_GYM_PASS

// The one above failed in 3 of the night's 40 full gyms with small talk to the asker while its answer was being typed (night 2026-12-06)
/datum/bot_scenario/chat/research_request/self_serve/chatty
	name = "science: a talkative scientist asked for research answers before it makes small talk"
	desc = "As the one above, the scientist a talkative one, ready to chat the moment it's taken the call: the answer comes first, then any small talk."
	var/opened = FALSE

/datum/bot_scenario/chat/research_request/self_serve/chatty/check()
	if(!opened && brain.research_visitor)
		opened = TRUE
		brain.sociability = 1
		brain.next_chat_time = 0
		log_line("ready to chat as it takes the call")
	return ..()

/datum/bot_scenario/research_saves_for_parts
	name = "science: research goes the way of better parts and the bluespace RPED, and saves up for them"
	desc = "Industrial Engineering in, 2,600 points in the bank and cheaper nodes to be had: the next node is Basic Bluespace Theory, on the way to the bluespace RPED (the user's ruling). Short of the points for the next step, it waits for them rather than spending them on something else."
	job = "Scientist"
	layout = list(
		"#####",
		"#B.R#",
		"#####")
	time_limit = 5 SECONDS
	var/obj/machinery/computer/rdconsole/console

/datum/bot_scenario/research_saves_for_parts/setup()
	for(var/turf/T in markers["R"])
		console = private_rd_console(T, 2600)
		place("R", console)
	console.stored_research.research_node_id("engineering", TRUE, FALSE)

/datum/bot_scenario/research_saves_for_parts/make_goal()
	return null

/datum/bot_scenario/research_saves_for_parts/check()
	gym_clear_research_wanted()
	var/first = brain.next_research_node(console)
	if(first != "bluespace_basic")
		fail_reason = "went for [first || "nothing"] with 2,600 points, not Basic Bluespace Theory on the way to the bluespace RPED"
		return BOT_GYM_FAIL
	console.stored_research.research_points[TECHWEB_POINT_TYPE_GENERIC] = 1500
	var/second = brain.next_research_node(console)
	if(second)
		fail_reason = "spent 1,500 points on [second] instead of saving for the next of the parts"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// Letters: y the Engineering techfab, u a recharger.
/datum/bot_scenario/duty/department_upgrades
	name = "upgrades: a keen engineer prints an RPED and parts at the Engineering techfab and fits the department's recharger"
	desc = "The user's ruling: department staff can upgrade too, by personality. A diligent engineer with the department's techfab prints an RPED and a better capacitor, and fits it to a recharger, the panel open and shut again."
	duty_type = null //set in New(), by name: see gym_clear_research_wanted()
	job = "Station Engineer"
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/screwdriver)
	layout = list(
		"#########",
		"#B..y..u#",
		"#.......#",
		"#########")
	var/obj/machinery/recharger/recharger

/datum/bot_scenario/duty/department_upgrades/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/department_upgrades")

/datum/bot_scenario/duty/department_upgrades/setup()
	for(var/turf/T in markers["y"])
		var/obj/machinery/rnd/production/techfab/department/engineering/fab = place("y", new /obj/machinery/rnd/production/techfab/department/engineering(T))
		var/datum/component/material_container/mats = fab.materials?.mat_container
		mats?.insert_amount(40000, MAT_METAL)
		mats?.insert_amount(30000, MAT_GLASS)
	for(var/turf/T in markers["u"])
		recharger = place("u", new /obj/machinery/recharger(T))
	SSresearch.science_tech.research_node_id("engineering", TRUE, FALSE)

/datum/bot_scenario/duty/department_upgrades/post_spawn()
	..()
	brain.competence = 1

/datum/bot_scenario/duty/department_upgrades/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/stock_parts/capacitor/C in recharger.component_parts)
		if(C.rating >= 2 && !recharger.panel_open)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Sam Delacroix (Bot Shift night7 run4): the department's nearest fabricator was a circuit imprinter, and a Roboticist went to it for a matter
/// bin four times running, refused each time. Letters: z a circuit imprinter, nearer than the techfab.
/datum/bot_scenario/duty/department_upgrades/imprinter_nearer
	name = "upgrades: a circuit imprinter nearer than the techfab, the engineer prints its parts at the techfab, not the imprinter"
	desc = "As the engineer fitting the recharger, with a circuit imprinter (which prints no parts or RPED) next to it. The techfab's the one used."
	layout = list(
		"#########",
		"#Bz.y..u#",
		"#.......#",
		"#########")

/datum/bot_scenario/duty/department_upgrades/imprinter_nearer/setup()
	..()
	for(var/turf/T in markers["z"])
		var/obj/machinery/rnd/production/circuit_imprinter/department/science/imp = place("z", new /obj/machinery/rnd/production/circuit_imprinter/department/science(T))
		imp.materials?.mat_container?.insert_amount(20000, MAT_GLASS)

/// The same with super capacitors researched and no gold in the techfab. It couldn't pay for them, printed nothing, and left the bench alone
/// for five minutes (full gym, 2026-12-10).
/datum/bot_scenario/duty/department_upgrades/no_gold
	name = "upgrades alone: a keen engineer with super capacitors researched and no gold in the techfab fits an advanced one rather than none"
	station_wide = TRUE // Every other arena in the round would see the super capacitors researched. Run it by name, on its own.
	desc = "As the engineer fitting the recharger, with super capacitors researched and no gold to print them with. It prints an advanced capacitor, a tier down, and fits it."

/datum/bot_scenario/duty/department_upgrades/no_gold/setup()
	..()
	SSresearch.science_tech.research_node_id("adv_power", TRUE, FALSE)

/// The same, with a table by the techfab: once the recharger's done, the RPED goes on it rather than round with the engineer for the rest of the
/// shift (return_department_rped(), goals/rnd_bench.dm).
/datum/bot_scenario/duty/department_upgrades/rped_left
	name = "upgrades: the engineer's upgrade round done, it leaves the RPED on the table by the techfab, not in its hand"
	desc = "As the engineer fitting the recharger, with a table by the techfab. With nothing left to fit, the RPED goes on the table for next time. Too big for any bag, it went round in the engineer's hand for the rest of the shift and was set down for everything else it picked up (batch bm3_openB, 2026-11-28: 103 times, 79 of them by engineers)."
	layout = list(
		"#########",
		"#B..y..u#",
		"#...t...#",
		"#########")
	time_limit = 150 SECONDS

/datum/bot_scenario/duty/department_upgrades/rped_left/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/upgraded = FALSE
	for(var/obj/item/stock_parts/capacitor/C in recharger.component_parts)
		if(C.rating >= 2 && !recharger.panel_open)
			upgraded = TRUE
	if(!upgraded)
		return BOT_GYM_PENDING
	return (locate(/obj/item/storage/part_replacer) in first_marker("t")) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/department_upgrades/rped_left/on_timeout()
	var/obj/item/storage/part_replacer/R = locate() in bot.held_items
	fail_reason = R ? "still holding the RPED" : "the RPED isn't on the table"
	return BOT_GYM_FAIL

/// The department's RPED full, and a print on the techfab it won't take (goals/rnd_bench.dm bot_print_rped_takes()): it isn't gone to collect.
/datum/bot_scenario/duty/department_upgrades/rped_full
	name = "upgrades: an engineer whose RPED is full doesn't go to collect a print it won't take"
	desc = "Bot Shift fin1205b run11: Engineering's round went to put a pico-manipulator off the techfab into an RPED that was full, was refused, gave the round up, and two minutes later printed another and did the same, for eleven minutes (Harper Nwosu). Only Science's bench asked the RPED first. The RPED on the techfab holds fifty parts, a nano-manipulator waits beside it: it's left there."
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/department_upgrades/rped_full/setup()
	..()
	var/turf/T = first_marker("y")
	var/obj/item/storage/part_replacer/R = new(T)
	for(var/i in 1 to 49)
		new /obj/item/stock_parts/matter_bin(R)
	new /obj/item/stock_parts/capacitor/adv(R)
	new /obj/item/stock_parts/manipulator/nano(T)

/datum/bot_scenario/duty/department_upgrades/rped_full/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/collect_prints") || bot_transcript_said("wouldn't take"))
		fail_reason = "went to put a print into the full RPED"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/department_upgrades/rped_full/on_timeout()
	var/obj/item/storage/part_replacer/R = locate() in first_marker("y")
	if(!R)
		R = locate() in bot.held_items
	if(!R || length(R.contents) < 50)
		fail_reason = "SETUP: the RPED isn't full ([R ? length(R.contents) : "none"])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// An APC that's on the grid as far as anyone can tell: an arena has no grid to power it.
/obj/machinery/power/apc/bot_gym_on_grid

/obj/machinery/power/apc/bot_gym_on_grid/process()
	main_status = 2 // APC_HAS_POWER

// Letters: y the Engineering techfab, a an APC.
/datum/bot_scenario/duty/apc_cells
	name = "upgrades: an engineer prints a better cell and swaps it into the APC, cover unlocked, opened, shut and locked again"
	desc = "The user's ruling: engineers put better cells in the APCs, only while the grid powers them (cells print empty). ID swipe, the cover lock off, crowbar, RPED, crowbar, ID swipe: the APC ends with the high-capacity cell, shut and locked."
	duty_type = null //by name in New(): a build without the duty has none
	job = "Station Engineer"
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/crowbar, /obj/item/screwdriver)
	layout = list(
		"##########",
		"#B..y...a#",
		"#........#",
		"##########")

/datum/bot_scenario/duty/apc_cells/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/apc_cells")

/datum/bot_scenario/duty/apc_cells/setup()
	for(var/turf/T in markers["y"])
		var/obj/machinery/rnd/production/techfab/department/engineering/fab = place("y", new /obj/machinery/rnd/production/techfab/department/engineering(T))
		var/datum/component/material_container/mats = fab.materials?.mat_container
		mats?.insert_amount(40000, MAT_METAL)
		mats?.insert_amount(30000, MAT_GLASS)
	for(var/turf/T in markers["a"])
		var/obj/machinery/power/apc/A = place("a", new /obj/machinery/power/apc/bot_gym_on_grid(T))
		A.main_status = 2
		if(!A.cell) // a mapped APC gets its cell at map load
			A.cell = new /obj/item/stock_parts/cell/upgraded(A)
	SSresearch.science_tech.research_node_id("engineering", TRUE, FALSE)

/datum/bot_scenario/duty/apc_cells/post_spawn()
	..()
	brain.diligence = 1
	var/obj/item/card/id/C = new(bot)
	C.registered_name = bot.real_name
	C.assignment = "Station Engineer"
	C.access = list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP)
	bot.equip_to_slot_or_del(C, ITEM_SLOT_ID)

/datum/bot_scenario/duty/apc_cells/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/power/apc/A = first_placed("a")
	// A high-capacity cell or better. Research from another arena can make super cells the best the techfab prints.
	if(!A?.cell || A.cell.maxcharge < 10000)
		return BOT_GYM_PENDING
	if(A.opened || !A.locked || !A.coverlocked)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/// The same with hyper cells researched and no gold or silver in the techfab. It planned hyper cells, printed none, and planned them again
/// every second for the whole case (gym, 2026-12-10).
/datum/bot_scenario/duty/apc_cells/no_gold
	name = "upgrades alone: hyper cells researched and no gold in the techfab, the engineer fits a super cell rather than none"
	desc = "As the engineer swapping the APC's cell, with hyper cells researched and no gold or silver to print them with. It prints a super cell, a tier down, and fits it."
	station_wide = TRUE // Every other arena in the round would see the hyper cells researched. Run it by name, on its own.

/datum/bot_scenario/duty/apc_cells/no_gold/setup()
	..()
	SSresearch.science_tech.research_node_id("adv_power", TRUE, FALSE)

/datum/bot_scenario/duty/apc_cells/no_gold/check()
	. = ..()
	var/obj/machinery/power/apc/A = first_placed("a")
	if(. == BOT_GYM_PASS && !istype(A?.cell, /obj/item/stock_parts/cell/super))
		return BOT_GYM_PENDING

/// Dana Petrov (Bot Shift night7 run2): the RPED was somewhere it couldn't get to, and it set off for each of six APCs in turn, giving each
/// up at the RPED, for twelve minutes. Letters: q the RPED, full of high-capacity cells, behind windows.
/datum/bot_scenario/duty/apc_cells/rped_out_of_reach
	name = "upgrades: the RPED behind windows out of reach, the engineer gives the APC round up after the first APC, not one APC at a time"
	desc = "As the APC round, with three APCs and the department's RPED (full of high-capacity cells) in sight behind windows where nobody can get at it. The first APC is given up at the RPED; then the round waits, rather than the next APC and the next."
	time_limit = 40 SECONDS
	layout = list(
		"###########",
		"#B..y...a.#",
		"#.......a.#",
		"#....www.a#",
		"#....wqw..#",
		"#....www..#",
		"###########")
	var/tries = 0
	var/next_try = 0

/datum/bot_scenario/duty/apc_cells/rped_out_of_reach/setup(skip_rped = FALSE)
	..()
	if(skip_rped)
		return
	var/obj/item/storage/part_replacer/R = new(first_marker("q"))
	for(var/i in 1 to 3)
		new /obj/item/stock_parts/cell/high(R)
	place("q", R)

/datum/bot_scenario/duty/apc_cells/rped_out_of_reach/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/apc_cell"))
			.++

/datum/bot_scenario/duty/apc_cells/rped_out_of_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(give_ups() > 1)
		fail_reason = "gave up [give_ups()] APCs one after another"
		return BOT_GYM_FAIL
	// The duty's looks, closer together than its own minutes apart
	if(!brain.current_goal && !brain.goal_chain_pending && world.time >= next_try && tries < 4)
		next_try = world.time + 3 SECONDS
		tries++
		brain.apc_blocked_until = give_ups() ? brain.apc_blocked_until : 0
		var/datum/bot_duty/D = bot_duty_of(duty_type)
		log_line("the APC round's look [tries]: [D.try_start(brain) ? "started [brain.current_goal?.type]" : "nothing"]")
	if(tries >= 4 && !brain.current_goal)
		if(!give_ups())
			fail_reason = "SETUP: never gave an APC up"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Micah Pemberton (Bot Shift night9 run3): a round of Research's APCs, and no access to Research. It found no way to the first one, then set
/// off for the next and the next. Letters: D an airlock its ID doesn't open, the three APCs behind it.
/datum/bot_scenario/duty/apc_cells/rped_out_of_reach/behind_door
	name = "upgrades: a round of APCs behind a door its ID doesn't open, the engineer drops the rest after the first, not one APC at a time"
	desc = "As the APC round, with three APCs in a room behind an airlock that needs Research access. The first APC is given up with no way there. The other two get checked again and dropped, rather than walked to one after another."
	layout = list(
		"###########",
		"#B..y.....#",
		"#.........#",
		"######D####",
		"#a...a...a#",
		"###########")

/datum/bot_scenario/duty/apc_cells/rped_out_of_reach/behind_door/setup()
	..(skip_rped = TRUE)
	for(var/obj/machinery/door/airlock/A in placed["D"])
		A.req_access = list(ACCESS_RESEARCH)

// The night's full gyms (night 2026-12-06): the techfab malfunctioned as it printed the cell and set the floor round it alight, the engineer
// gave the APC up getting out of the flames, and five minutes' rest for the APC and ten for the duty ran the clock out.
/datum/bot_scenario/duty/apc_cells/lathe_fire
	name = "upgrades: an engineer whose techfab sets the floor alight as the APC round starts puts the cell in once the fire's out"
	desc = "As the round above, with the floor round the bot set alight as it starts on the APC, the way a malfunctioning techfab lights the tiles round it. It gets out and puts itself out, and is back at the APC once the fire's out and down, as it is at a lathe or a cyborg."
	time_limit = 150 SECONDS
	var/lit = FALSE
	var/gave_up = FALSE

/datum/bot_scenario/duty/apc_cells/lathe_fire/check()
	var/obj/machinery/power/apc/A = first_placed("a")
	if(!lit && A && istype(brain.current_goal, /datum/bot_goal/apc_cell) && get_dist(bot, A) <= 1)
		lit = TRUE
		for(var/turf/open/T in range(1, bot))
			new /obj/effect/hotspot(T)
		log_line("the floor round the bot caught fire")
	if(A && LAZYACCESS(brain.upgrade_blocked, A))
		gave_up = TRUE
	. = ..()
	if(. == BOT_GYM_PASS && !gave_up)
		fail_reason = "SETUP: the fire didn't make it give the APC up"
		return BOT_GYM_FAIL

// The night's full gyms (night 2026-12-06): the techfab caught fire with the RPED lying by it, the engineer found no way back to it
// through the flames, and the tile was let be two minutes (note_no_way_in(), bot_movement.dm), to the end of the run.
/datum/bot_scenario/duty/apc_cells/fire_at_lathe
	name = "upgrades: flames round the techfab as the engineer sets off for it, it goes once they're out"
	desc = "As the round above, with the floor round the techfab alight for its first four seconds, the bot two tiles off and out of them. No way through flames is no way for a few seconds, not for minutes."
	time_limit = 100 SECONDS
	var/no_way = FALSE

/datum/bot_scenario/duty/apc_cells/fire_at_lathe/post_spawn()
	..()
	light_up()
	bot_refresh_hazards() //on the map before its first route: the redraw is every three seconds

/datum/bot_scenario/duty/apc_cells/fire_at_lathe/proc/light_up()
	var/obj/machinery/rnd/production/fab = first_placed("y")
	for(var/turf/open/T in range(1, fab))
		if(!T.active_hotspot)
			new /obj/effect/hotspot(T)

/datum/bot_scenario/duty/apc_cells/fire_at_lathe/check()
	if(world.time < start_time + 4 SECONDS)
		light_up()
	if(LAZYLEN(brain.no_way_into))
		no_way = TRUE
	. = ..()
	if(. == BOT_GYM_PASS && !no_way)
		fail_reason = "SETUP: the flames never stood in its way"
		return BOT_GYM_FAIL

// The night's lathe-fire APC tests (night 2026-12-06): the engineer's jumpsuit burnt away in the round, its ID fell with it, and it went on
// without: no APC ("allowed 0") and no door.
/datum/bot_scenario/duty/apc_cells/lost_id
	name = "upgrades: the engineer's jumpsuit burns off at the APC, it picks up the ID that fell with it and finishes the APC"
	desc = "As the round above, with the bot's jumpsuit gone as it gets to the APC, the way a lathe fire burns one off: the ID, which hangs off the jumpsuit, falls at its feet. It picks it back up, as it does anything knocked out of its hand, and the APC ends shut and locked."
	time_limit = 120 SECONDS
	var/burnt = FALSE

/datum/bot_scenario/duty/apc_cells/lost_id/check()
	var/obj/machinery/power/apc/A = first_placed("a")
	if(!burnt && A && burn_now(A))
		burnt = TRUE
		var/obj/item/card/id/card = bot.wear_id
		if(!bot.w_uniform || !istype(card))
			fail_reason = "SETUP: no jumpsuit and ID on it"
			return BOT_GYM_FAIL
		qdel(bot.w_uniform)
		log_line("the jumpsuit burnt away at the APC, the ID [isturf(card.loc) ? "on the floor" : "somewhere else"]")
	. = ..()
	if(. == BOT_GYM_PASS && !burnt)
		fail_reason = "SETUP: the jumpsuit never burnt"
		return BOT_GYM_FAIL

/// When the jumpsuit goes: as the engineer gets to the APC on its round.
/datum/bot_scenario/duty/apc_cells/lost_id/proc/burn_now(obj/machinery/power/apc/A)
	return istype(brain.current_goal, /datum/bot_goal/apc_cell) && get_dist(bot, A) <= 1

// The same set on g73 (night 2026-12-06): the jumpsuit went with the APC open, the reflex went for the ID and set the RPED down for it,
// and the swap failed.
/datum/bot_scenario/duty/apc_cells/lost_id/mid_swap
	name = "upgrades: the engineer's jumpsuit burns off with the APC open, it finishes the swap and takes the ID up for the lock"
	desc = "As the one above, with the jumpsuit gone once the APC's open: the ID isn't wanted till the swipe that locks it again, and the RPED stays in hand for the swap."

/datum/bot_scenario/duty/apc_cells/lost_id/mid_swap/burn_now(obj/machinery/power/apc/A)
	return A.opened && get_dist(bot, A) <= 1

// The flames-round-the-techfab test in g74's second full gym (night 2026-12-06): set alight again at the techfab, the jumpsuit burnt away,
// and the duty looked for an APC with the ID on the floor: none would take a swipe as things stood, and it left them for ten minutes.
/datum/bot_scenario/duty/apc_cells/lost_id/before_round
	name = "upgrades: the engineer's jumpsuit burns off as it's about to look for an APC, its ID on the floor, and it does the APC all the same"
	desc = "As the one above, with the jumpsuit gone the moment before the duty first looks: the ID's at its feet, not where the APC reads it. The APC is planned all the same, the ID picked back up, and the APC ends shut and locked."

/datum/bot_scenario/duty/apc_cells/lost_id/before_round/burn_now(obj/machinery/power/apc/A)
	return FALSE //issue_goal(), the moment before the duty looks

/datum/bot_scenario/duty/apc_cells/lost_id/before_round/issue_goal()
	if(!burnt && bot.w_uniform && istype(bot.wear_id, /obj/item/card/id))
		burnt = TRUE
		var/obj/item/card/id/card = bot.wear_id
		qdel(bot.w_uniform)
		log_line("the jumpsuit burnt away as the duty looks, the ID [isturf(card.loc) ? "on the floor" : "somewhere else"]")
	return ..()

// Roboticists (goals/rped_rounds.dm). Letters: F the exosuit fabricator, C an R&D console (the fabricator syncs from one in sight), k a cell charger, R an RPED, o a cyborg, q an exosuit.
/datum/bot_scenario/duty/robotics_cells
	name = "upgrades: a roboticist prints a better cell, charges it, and swaps it into the cyborg stood in Robotics"
	desc = "The user's rulings: roboticists swap cyborg cells, and charge the new one first (lathes print them empty). The fabricator prints it, the charger fills it, the cyborg's cover is unlocked, opened, the RPED swaps the cell, and the cover is shut and locked again. The cyborg never gets a flat cell."
	duty_type = null
	job = "Roboticist"
	time_limit = 240 SECONDS // the charger fills a super cell in a minute or so
	kit_backpack = list(/obj/item/crowbar, /obj/item/screwdriver)
	layout = list(
		"###########",
		"#B..F..k..#",
		"#R..C.....#",
		"#.......o.#",
		"###########")

/datum/bot_scenario/duty/robotics_cells/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/robotics_cells")

/datum/bot_scenario/duty/robotics_cells/setup()
	for(var/turf/T in markers["F"])
		var/obj/machinery/mecha_part_fabricator/F = place("F", new /obj/machinery/mecha_part_fabricator/steady(T)) //one that doesn't malfunction (scenarios_robotics.dm)
		var/datum/component/material_container/mats = F.rmat?.mat_container
		mats?.insert_amount(40000, MAT_METAL)
		mats?.insert_amount(30000, MAT_GLASS)
		mats?.insert_amount(10000, MAT_GOLD)
		mats?.insert_amount(10000, MAT_SILVER)
	for(var/turf/T in markers["k"])
		place("k", new /obj/machinery/cell_charger(T))
	for(var/turf/T in markers["C"])
		place("C", new /obj/machinery/computer/rdconsole/core(T))
	for(var/turf/T in markers["R"])
		place("R", new /obj/item/storage/part_replacer(T))
	// A basic cell each, so the high-capacity one Industrial Engineering gives is better: research is the station's, shared by every
	// arena, and a node researched here changed what every other scenario's bots print
	for(var/turf/T in markers["o"])
		var/mob/living/silicon/robot/R = place("o", new /mob/living/silicon/robot(T))
		QDEL_NULL(R.cell)
		R.cell = new /obj/item/stock_parts/cell(R)
	for(var/turf/T in markers["q"])
		var/obj/mecha/M = place("q", new /obj/mecha/working/ripley(T))
		QDEL_NULL(M.cell)
		M.cell = new /obj/item/stock_parts/cell(M)
	SSresearch.science_tech.research_node_id("engineering", TRUE, FALSE)

/datum/bot_scenario/duty/robotics_cells/post_spawn()
	..()
	brain.diligence = 1
	var/obj/item/card/id/C = new(bot)
	C.registered_name = bot.real_name
	C.assignment = "Roboticist"
	C.access = list(ACCESS_ROBOTICS, ACCESS_RESEARCH, ACCESS_MECH_SCIENCE)
	bot.equip_to_slot_or_del(C, ITEM_SLOT_ID)

/datum/bot_scenario/duty/robotics_cells/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/mob/living/silicon/robot/R = first_placed("o")
	if(R.cell && R.cell.charge < R.cell.maxcharge * 0.1)
		fail_reason = "the cyborg was given a flat cell ([R.cell.charge]/[R.cell.maxcharge])"
		return BOT_GYM_FAIL
	if(!R.cell || R.cell.maxcharge <= 1000 || R.opened || !R.locked) // it starts with a basic one
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/duty/robotics_cells/mech
	name = "upgrades: a roboticist sits in the parked Ripley to permit maintenance, and swaps a charged better cell into it"
	desc = "The user's ruling: a pilot has to permit maintenance protocols from the seat, so the roboticist climbs in to do it, climbs out, starts the protocols with its ID, swaps the cell with the RPED, ends the protocols, and takes the permission back."
	layout = list(
		"###########",
		"#B..F..k..#",
		"#R..C.....#",
		"#.......q.#",
		"###########")

/datum/bot_scenario/duty/robotics_cells/mech
	var/start_charge_max = 0

/datum/bot_scenario/duty/robotics_cells/mech/post_spawn()
	..()
	var/obj/mecha/M = first_placed("q")
	start_charge_max = M.cell?.maxcharge

/datum/bot_scenario/duty/robotics_cells/mech/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/mecha/M = first_placed("q")
	if(M.cell && M.cell.charge < M.cell.maxcharge * 0.1)
		fail_reason = "the exosuit was given a flat cell"
		return BOT_GYM_FAIL
	if(!M.cell || M.cell.maxcharge <= start_charge_max || M.occupant || M.state || M.maint_access)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

// Vending machines (goals/rped_rounds.dm). Letters: V a cola machine, K a crate with its refill canister in.
/// Down to a tenth of its stock.
/proc/bot_gym_empty_vendor(obj/machinery/vending/V)
	for(var/datum/data/vending_product/R in V.product_records)
		R.amount = round(R.max_amount * 0.1)

/datum/bot_scenario/duty/restock_vendor
	name = "cargo: a cargo tech opens the refill crate and restocks the nearly empty cola machine, service panel shut again"
	desc = "The user's ruling: Cargo restocks vending machines that run low. The cola machine is down to a tenth, reported, and its refill crate is in the bay. The crate is opened, the canister carried over, the service panel opened, the canister clicked in, and the panel screwed shut."
	duty_type = null
	job = "Cargo Technician"
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/screwdriver)
	layout = list(
		"##########",
		"#B.K...V.#",
		"#........#",
		"##########")

/datum/bot_scenario/duty/restock_vendor/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/restock_vendors")

/datum/bot_scenario/duty/restock_vendor/setup()
	var/obj/machinery/vending/V = first_placed("V")
	bot_gym_empty_vendor(V)
	var/list/low = GLOB.vars["bot_vendors_low"]
	low?[V] = world.time
	for(var/turf/T in markers["K"])
		var/obj/structure/closet/crate/C = place("K", new /obj/structure/closet/crate(T))
		new /obj/item/vending_refill/cola(C)

/datum/bot_scenario/duty/restock_vendor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/vending/V = first_placed("V")
	var/have = 0
	var/full = 0
	for(var/datum/data/vending_product/R in V.product_records)
		have += R.amount
		full += R.max_amount
	return (have >= full * 0.9 && !V.panel_open) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/restock_vendor/release_run()
	var/list/low = GLOB.vars["bot_vendors_low"]
	low?.Remove(first_placed("V"))
	return ..()

/datum/bot_scenario/vendor_report
	name = "cargo: buying from a nearly empty cola machine, a bot tells Cargo on the radio and the refill crate is asked for"
	desc = "The user's ruling: Cargo restocks vendors that run low. Nobody knows a vendor's stock without looking: whoever buys the last few cans says so, and Cargo has the cola refill crate to order."
	job = "Assistant"
	time_limit = 20 SECONDS
	layout = list(
		"######",
		"#BV..#",
		"######")

/datum/bot_scenario/vendor_report
	station_wide = TRUE // Cargo's ask cooldown and the request list are the station's: a second run alongside saw the first one's ask

/datum/bot_scenario/vendor_report/setup()
	bot_gym_empty_vendor(first_placed("V"))

/datum/bot_scenario/vendor_report/post_spawn()
	..()
	give_job_id()
	var/obj/machinery/vending/V = first_placed("V")
	var/datum/data/vending_product/R = locate() in V.product_records
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, vend_from), V, R.product_path)

/datum/bot_scenario/vendor_report/make_goal()
	return null

/datum/bot_scenario/vendor_report/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/datum/bot_request/BR as anything in GLOB.bot_cargo_requests)
		if(BR.detail == /datum/supply_pack/service/vending/cola && BR.caller_ref?.resolve() == bot)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/vendor_report/release_run()
	for(var/datum/bot_request/BR as anything in GLOB.bot_cargo_requests.Copy())
		if(BR.caller_ref?.resolve() == bot)
			GLOB.bot_cargo_requests -= BR
	GLOB.bot_cargo_asked -= /datum/supply_pack/service/vending/cola
	var/list/low = GLOB.vars["bot_vendors_low"]
	low?.Remove(first_placed("V"))
	return ..()

/// The research experiments (goals/experiment_rounds.dm): a scientist with the experiment scanner finds ore lying about and scans it
/datum/bot_scenario/duty/experiment_ores
	name = "science: a scientist takes its experiment scanner to the ore lying about and finishes the Geological Survey"
	desc = "Five kinds of ore on the floor of the room, and a scientist with the experiment scanner every scientist starts with. It goes to each and scans it; five kinds finishes the Geological Survey, 7,500 points. Nobody used the experiments."
	job = "Scientist"
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/experi_scanner)
	layout = list(
		"###########",
		"#B..1.2.3.#",
		"#....4.5..#",
		"###########")
	var/datum/science_experiment/geology/survey

/datum/bot_scenario/duty/experiment_ores/setup()
	duty_type = text2path("/datum/bot_duty/experiment_rounds") // by name: a build without the fix has no such duty
	var/list/ores = list("1" = /obj/item/stack/ore/iron, "2" = /obj/item/stack/ore/silver, "3" = /obj/item/stack/ore/gold, "4" = /obj/item/stack/ore/uranium, "5" = /obj/item/stack/ore/plasma)
	for(var/mark in ores)
		var/path = ores[mark]
		place(mark, new path(first_marker(mark)))
	for(var/datum/science_experiment/geology/G in science_experiments())
		survey = G
		survey.done = list()
		survey.completed = FALSE

/datum/bot_scenario/duty/experiment_ores/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!survey)
		fail_reason = "no Geological Survey"
		return BOT_GYM_FAIL
	return survey.completed ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/experiment_ores/on_timeout()
	fail_reason = "scanned [length(survey?.done)] of 5"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Mining points (goals/mining_points.dm). Layout letter R: the ore redemption machine. M: the equipment vendor.
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/mining_points
	name = "miner cashes its voucher, claims the points in the machine and spends them at the vendor"
	desc = "A miner back from a trip with its voucher still in its bag and 1,500 points waiting in the redemption machine. The voucher goes to the vendor for the capsule and webbing, the card into the machine for the points, then into the vendor for the scanner that reads the whole screen and a first-aid kit, and back on its chest each time. Miners never went near either screen."
	job = "Shaft Miner"
	time_limit = 90 SECONDS
	max_goal_attempts = 8
	kit_backpack = list(/obj/item/mining_voucher)
	layout = list(
		"###########",
		"#B...M...R#",
		"#.........#",
		"###########")
	var/obj/item/card/id/card
	var/obj/machinery/mineral/ore_redemption/machine

/datum/bot_scenario/mining_points/build_tile(turf/T, char)
	switch(char)
		if("R")
			machine = place(char, new /obj/machinery/mineral/ore_redemption(T))
		if("M")
			place(char, new /obj/machinery/mineral/equipment_vendor(T))
		else
			return ..()

/datum/bot_scenario/mining_points/post_spawn()
	card = give_job_id()
	machine.points = 1500
	brain.skill_override = 0.3 //an ordinary miner: one out for a drake shops for that first (goals/megafauna.dm megafauna_hunter())
	brain.playstyle = BOT_STYLE_NORMAL

/// The round a miner does between trips, as the mining duty asks it on the station (the gym's level isn't one)
/datum/bot_scenario/mining_points/issue_goal()
	goal_attempts++
	if(!brain.try_mining_points())
		log_line("nothing to do about points (attempt [goal_attempts]/[max_goal_attempts])")

/datum/bot_scenario/mining_points/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(card))
		fail_reason = "its card's gone"
		return BOT_GYM_FAIL
	if(card.mining_points != 100 || machine.points) //1,500 less the scanner (800) and the kit (600)
		return BOT_GYM_PENDING
	if(bot.get_idcard(FALSE) != card || !bot.wear_id)
		fail_reason = "it isn't wearing its card"
		return BOT_GYM_FAIL
	if(brain.find_carried_tool(/obj/item/mining_voucher))
		fail_reason = "the voucher's still in its bag"
		return BOT_GYM_FAIL
	if(!brain.find_carried_tool(/obj/item/storage/belt/mining/vendor) || !brain.find_carried_tool(/obj/item/storage/firstaid/brute))
		fail_reason = "it left what it got at the vendor"
		return BOT_GYM_FAIL
	if(brain.mining_scan_range() < 7)
		fail_reason = "its scanner still reads [brain.mining_scan_range()] tiles"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift orebox2 run1: a miner shut in the mining dock was buying a scanner when its look for a way out came round. The look shoved
/// a crate aside and took the miner a tile off with it, the card came back out of the vendor from two tiles away, and the scanner it had
/// paid 800 points for was left on the floor.
/datum/bot_scenario/vendor_shut_in
	name = "miner: buying at the vendor in a room it can't get out of, its look for a way out waits till it has what it bought"
	desc = "A miner at the equipment vendor with 1,000 points, in a room whose door it has no access to, and a crate beside it with room to shove it along. The look for a way out comes due while it's at the vendor's screen. It buys the scanner and picks it up before it does anything about the crate."
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	layout = list(
		"#######",
		"#MBc..#",
		"###X###",
		"#.....#",
		"#######")
	var/obj/item/card/id/card
	var/obj/machinery/mineral/equipment_vendor/vendor

/datum/bot_scenario/vendor_shut_in/build_tile(turf/T, char)
	switch(char)
		if("M")
			vendor = place(char, new /obj/machinery/mineral/equipment_vendor(T))
		if("c")
			place(char, new /obj/structure/closet/crate(T))
		if("X")
			var/obj/machinery/door/airlock/A = place(char, new /obj/machinery/door/airlock(T))
			A.req_access = list(ACCESS_CAPTAIN)
		else
			return ..()

/datum/bot_scenario/vendor_shut_in/post_spawn()
	card = give_job_id()
	card.mining_points = 1000
	brain.skill_override = 0.3
	brain.playstyle = BOT_STYLE_NORMAL
	brain.gym_asks_out = TRUE
	brain.next_shut_in_look = world.time + 10 MINUTES //not till it's at the screen (check())

/datum/bot_scenario/vendor_shut_in/make_goal()
	return new /datum/bot_goal/buy_mining_gear(vendor)

/datum/bot_scenario/vendor_shut_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.mining_scan_range() >= 7)
		return BOT_GYM_PASS
	var/obj/item/t_scanner/adv_mining_scanner/left = locate() in get_turf(vendor)
	if(left && !istype(brain.current_goal, /datum/bot_goal/buy_mining_gear))
		fail_reason = "left the scanner it bought on the floor, [get_dist(bot, vendor)] tiles from the vendor"
		return BOT_GYM_FAIL
	if(bot.Adjacent(vendor) && istype(brain.current_goal, /datum/bot_goal/buy_mining_gear))
		brain.next_shut_in_look = 0
	return BOT_GYM_PENDING

/// Alex Reyes's death (Bot Shift batch real_b89_hierophant run2): its card came out of the PDA it wore for the vendor, the PDA took it straight
/// back between the clicks, the buy failed and it went down to Lavaland with no jaunter. Run by name: tools/bot_gym/run_bot_gym.sh "card stays out" 1
/datum/bot_scenario/vendor_shut_in/pda
	name = "miner: buying at the vendor with its card in the PDA it wears, the card stays out till it's bought"
	desc = "A miner at the equipment vendor with 3,000 points, its card in the PDA on its ID slot, and the look that tucks a card into a PDA due every moment. It takes the card out, buys the scanner and the first-aid kit, and its card goes back after."
	layout = list(
		"#######",
		"#MB...#",
		"#.....#",
		"#######")
	var/bought_scanner = FALSE

/datum/bot_scenario/vendor_shut_in/pda/post_spawn()
	. = ..()
	card.mining_points = 3000
	bot.temporarilyRemoveItemFromInventory(card)
	var/obj/item/pda/P = new(bot)
	card.forceMove(P)
	P.id = card
	bot.equip_to_slot_or_del(P, ITEM_SLOT_ID)

/datum/bot_scenario/vendor_shut_in/pda/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	brain.next_id_consolidation_check_time = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/buy_mining_gear"))
			fail_reason = "the buy failed: [card.loc == bot ? "card on it" : "card in [card.loc]"]"
			return BOT_GYM_FAIL
	if(!bought_scanner && brain.mining_scan_range() >= 7)
		bought_scanner = TRUE
		brain.assign_goal(new /datum/bot_goal/buy_mining_gear(vendor))
	if(bought_scanner && locate(/obj/item/storage/firstaid/brute) in bot.GetAllContents())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Skyler Voss's death (Bot Shift batch real_b120_colossus run2): at the vendor with the jaunter it had just bought in one hand and its
/// accelerator in the other, it set the accelerator down to get its card out, went out to dig without it and was beaten to death by a goliath.
/datum/bot_scenario/vendor_shut_in/jaunter
	name = "miner: buying at the vendor with its jaunter and its accelerator in its hands, it keeps hold of the accelerator"
	desc = "A miner at the equipment vendor with 1,000 points, a jaunter in the hand it's using and its accelerator in the other. The jaunter goes in the bag to free a hand for the card. The accelerator never goes on the floor."
	layout = list(
		"#######",
		"#MB...#",
		"#.....#",
		"#######")
	var/obj/item/gun/energy/kinetic_accelerator/gun

/datum/bot_scenario/vendor_shut_in/jaunter/post_spawn()
	. = ..()
	gun = new(get_turf(bot))
	bot.put_in_hands(gun)
	var/obj/item/wormhole_jaunter/J = new(get_turf(bot))
	bot.put_in_hands(J)
	if(bot.get_active_held_item() != J)
		bot.swap_hand()

/datum/bot_scenario/vendor_shut_in/jaunter/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("setting the proto-kinetic accelerator down"))
		fail_reason = "set its accelerator down at the vendor"
		return BOT_GYM_FAIL
	if(brain.mining_scan_range() < 7)
		return BOT_GYM_PENDING
	if(!(gun in bot.GetAllContents()) || !(locate(/obj/item/wormhole_jaunter) in bot.GetAllContents()))
		fail_reason = "bought the scanner, but the [(gun in bot.GetAllContents()) ? "jaunter" : "accelerator"]'s not on it"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The same with its bag full, as Skyler's was: nowhere for either hand's load, so the card would cost the accelerator. It leaves the vendor
/// be. Run by name: tools/bot_gym/run_bot_gym.sh "its bag full and its jaunter" 3
/datum/bot_scenario/vendor_shut_in/jaunter/full_bag
	name = "miner: its bag full and its jaunter and accelerator in its hands, it doesn't set the accelerator down to buy at the vendor"
	desc = "As the jaunter case with its bag stuffed with fire extinguishers. Getting the card out would put the accelerator on the floor, and what it bought would take that hand. It keeps both and buys nothing."
	time_limit = 15 SECONDS

/datum/bot_scenario/vendor_shut_in/jaunter/full_bag/post_spawn()
	. = ..()
	var/obj/item/storage/pack = bot.back
	for(var/i in 1 to 40)
		var/obj/item/I = i <= 20 ? new /obj/item/extinguisher(get_turf(bot)) : new /obj/item/coin/iron(get_turf(bot))
		if(!pack || !SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, I, null, TRUE, TRUE))
			qdel(I)
	if(istype(bot.belt, /obj/item/storage))
		qdel(bot.belt)

/// Asked the way the mining duty asks it between trips (try_mining_points())
/datum/bot_scenario/vendor_shut_in/jaunter/full_bag/issue_goal()
	goal_attempts++
	if(!brain.try_mining_points())
		log_line("nothing to do about points (attempt [goal_attempts]/[max_goal_attempts])")

/datum/bot_scenario/vendor_shut_in/jaunter/full_bag/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("setting the proto-kinetic accelerator down"))
		fail_reason = "set its accelerator down at the vendor"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/vendor_shut_in/jaunter/full_bag/on_timeout()
	if(!(gun in bot.held_items))
		fail_reason = "its accelerator's [gun.loc == bot ? "on it" : "at [bot_coord(get_turf(gun))]"], not in its hand"
		return BOT_GYM_FAIL
	log_line("kept its accelerator in hand, [card.mining_points] points unspent")
	return BOT_GYM_PASS

// The first nanites (goals/nanites.dm /datum/bot_duty/nanites/first). Letters: N a nanite chamber, K its console, C a Research Director.
// The duty is named by text: the build before it has no such type. Run these by name: whether anybody has nanites is station-wide.
/datum/bot_scenario/duty/first_nanites
	job = "Scientist"
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#B...NK..#",
		"#......C.#",
		"##########")
	var/obj/machinery/nanite_chamber/chamber

/datum/bot_scenario/duty/first_nanites/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/nanites/first")

/datum/bot_scenario/duty/first_nanites/setup()
	chamber = place("N", new /obj/machinery/nanite_chamber(first_marker("N")))
	var/obj/machinery/computer/nanite_chamber_control/K = place("K", new /obj/machinery/computer/nanite_chamber_control(first_marker("K")))
	K.find_chamber()
	SSresearch.science_tech.research_node_id("nanite_base", TRUE)

/datum/bot_scenario/duty/first_nanites/rd
	name = "science: nobody has nanites yet, so the scientist puts them in the Research Director first thing"
	desc = "Basic Nanite Programming researched, nobody with nanites, and the RD about. The scientist asks the RD into the chamber and works the console: nanite points only come from hosts, and the nanite nodes past the first cost them."
	var/mob/living/carbon/human/rd

/datum/bot_scenario/duty/first_nanites/rd/post_spawn()
	..()
	rd = second_bot(first_marker("C"), "Rhoda Director")
	rd.mind.assigned_role = "Research Director"
	GLOB.bot_crew_members |= rd //a round's bots are on the crew list, and that's where volunteers are looked for; second_bot()'s aren't
	if("first_nanites_next" in brain.vars) //by name: the build before it has no such var
		brain.vars["first_nanites_next"] = world.time + 3 SECONDS //the RD up and about before it's looked for

/datum/bot_scenario/duty/first_nanites/rd/release_run()
	GLOB.bot_crew_members -= rd
	return ..()

/datum/bot_scenario/duty/first_nanites/rd/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/mob/living/carbon/human/H in arena_area)
		if(bot_has_nanites(H))
			log_line("[H] has nanites")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/first_nanites/alone
	name = "science: nobody free to step in, the scientist gets in the chamber itself and asks, once"
	desc = "Basic Nanite Programming researched, nobody with nanites, and nobody free to step in: the one other scientist is busy. The scientist gets in the chamber and asks Science on the radio; nobody comes, so it lets itself out, and it doesn't climb straight back in."
	var/times_in = 0
	var/was_in = FALSE

/// A colleague in Science to hear the call (goals/nanites.dm nanite_call_possible()), not on the crew list volunteers are found on.
/// A Bot Gym call goes nowhere all the same.
/datum/bot_scenario/duty/first_nanites/alone/post_spawn()
	..()
	var/mob/living/carbon/human/H = second_bot(first_marker("C"), "Sam Science")
	H.mind.assigned_role = "Scientist"

/datum/bot_scenario/duty/first_nanites/alone/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/in_now = bot.loc == chamber
	if(in_now && !was_in)
		times_in++
		log_line("in the chamber ([times_in])")
	was_in = in_now
	if(times_in > 1)
		fail_reason = "back in the chamber [times_in] times"
		return BOT_GYM_FAIL
	if(times_in == 1 && isturf(bot.loc) && world.time - start_time > 40 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// Using the extracts (goals/xeno_extracts.dm). Letters: Q the extract fridge with a metal extract in it, G a grinder, h a sheet of plasma,
// b an empty beaker, d a dropper, N a protolathe.
/datum/bot_scenario/duty/xeno_extract_metal
	name = "xenobiology: a metal extract and a drop of plasma make metal sheets, and they go into the protolathe"
	desc = "A metal extract in the fridge, plasma sheets, the grinder, a beaker and a dropper. Plasma ground into the beaker, a dropper of it on the extract, and the metal it makes into the protolathe."
	duty_type = /datum/bot_duty/xeno_extracts
	job = "Scientist"
	time_limit = 120 SECONDS
	layout = list(
		"###########",
		"#B..Q..G..#",
		"#..h.b.d..#",
		"#........N#",
		"###########")
	var/obj/machinery/rnd/production/protolathe/lathe

/datum/bot_scenario/duty/xeno_extract_metal/setup()
	for(var/turf/T in markers["Q"])
		var/obj/machinery/smartfridge/extract/F = new(T)
		new /obj/item/slime_extract/metal(F)
		place("Q", F)
	for(var/turf/T in markers["G"])
		place("G", new /obj/machinery/reagentgrinder(T))
	for(var/turf/T in markers["h"])
		place("h", new /obj/item/stack/sheet/mineral/plasma(T, 3))
	for(var/turf/T in markers["b"])
		place("b", new /obj/item/reagent_containers/glass/beaker(T))
	for(var/turf/T in markers["d"])
		place("d", new /obj/item/reagent_containers/dropper(T))
	for(var/turf/T in markers["N"])
		lathe = new(T)
		place("N", lathe)

/datum/bot_scenario/duty/xeno_extract_metal/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/component/material_container/stores = lathe?.materials?.mat_container
	return stores?.amount(MAT_METAL) ? BOT_GYM_PASS : BOT_GYM_PENDING

// The g58 full gym (night 2026-12-06): a scientist in another arena had put glass on the wanted list, a metal extract here was given water
// for it, and with no sink in the arena the bot fetched an empty beaker, had nowhere to fill it, and gave the extract up.
/datum/bot_scenario/duty/xeno_extract_metal/short_of_glass
	name = "xenobiology: somebody short of glass and no sink in the lab, the metal extract gets its plasma, not given up"
	desc = "As the metal extract, with glass on the wanted list: a metal extract makes glass with water. There's no sink in the lab to fill a beaker at, so it uses plasma, as it would with nobody asking, and makes its metal."
	var/glass_was_wanted
	/// Glass is wanted until the extract's goal has picked its reagent (bot_extract_reagent()): miners go by the list too
	var/glass_cleared = FALSE

/datum/bot_scenario/duty/xeno_extract_metal/short_of_glass/setup()
	..()
	glass_was_wanted = GLOB.bot_wanted_minerals[MAT_GLASS]
	GLOB.bot_wanted_minerals[MAT_GLASS] = world.time

/datum/bot_scenario/duty/xeno_extract_metal/short_of_glass/check()
	if(!glass_cleared && (istype(brain.current_goal, /datum/bot_goal/xeno_extract/activate) || istype(brain.suspended_goal, /datum/bot_goal/xeno_extract/activate)))
		glass_cleared = TRUE
		if(!glass_was_wanted)
			GLOB.bot_wanted_minerals -= MAT_GLASS
	if(brain.xeno_extract_rest_until) //set only when an errand with the extracts is given up
		fail_reason = "gave up on the extract"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/duty/xeno_extract_metal/short_of_glass/release_run()
	if(!glass_cleared && !glass_was_wanted)
		GLOB.bot_wanted_minerals -= MAT_GLASS
	..()

/// No dropper in the lab, the only one out in the hall (nearest_loose_item(), goals/xeno_extracts.dm). Bot Shift night3 run2, Noel Abernathy: its
/// loaded dropper went flying when it slipped in a hallway, and the extract was given up four times in ten minutes.
/datum/bot_scenario/duty/xeno_extract_metal/dropper_outside
	name = "xenobiology: no dropper in the lab, it fetches the one lying in the hall and makes its metal, not given up"
	desc = "As the metal extract, but the only dropper is out in the hall through the gap in the wall, not in the lab. It fetches that one and makes its metal."
	layout = list(
		"###############",
		"#B..Q..G..#uuu#",
		"#..h.b.......d#",
		"#........N#uuu#",
		"###############")

/datum/bot_scenario/duty/xeno_extract_metal/dropper_outside/setup()
	..()
	var/area/bot_gym/hall = new
	for(var/turf/T as anything in markers["u"] + markers["d"])
		var/area/old_area = T.loc
		old_area.contents -= T
		hall.contents += T
		T.change_area(old_area, hall)

/datum/bot_scenario/duty/xeno_extract_metal/dropper_outside/check()
	if(brain.xeno_extract_rest_until) //set only when an errand with the extracts is given up
		fail_reason = "gave up on the extract"
		return BOT_GYM_FAIL
	return ..()

/// The steroid off a purple extract, on the baby slime in the pen, from the console: one more extract out of it.
/datum/bot_scenario/duty/slimes/steroid
	name = "xenobiology: a steroid goes on a baby slime through the console"
	desc = "A baby slime behind glass and a steroid in hand. Into the console's potion slot, and onto the slime where the camera sees it."
	duty_type = /datum/bot_duty/xeno_extracts
	kit_hands = list(/obj/item/slimepotion/slime/steroid)
	layout = list(
		"#########",
		"#B......#",
		"#....X..#",
		"#wwwwwww#",
		"#y.....n#",
		"#########")

/datum/bot_scenario/duty/slimes/steroid/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/mob/living/simple_animal/slime/S = first_placed("y")
	return S?.cores > 1 ? BOT_GYM_PASS : BOT_GYM_PENDING

// Analysis (goals/rnd_analysis.dm). Letters: A a destructive analyzer, C an R&D console on a tree of its own (the station's isn't touched),
// q something that shows a hidden node when it's analysed.
/datum/bot_scenario/duty/rnd_analysis_hidden
	name = "research: something of a hidden node's goes through the analyzer, and the node shows on the tree"
	desc = "An item one of the hidden nodes (Syndicate or alien) lists, left in the lab. The scientist puts it through the destructive analyzer, and the node is on the tree."
	duty_type = /datum/bot_duty/rnd_analysis
	job = "Scientist"
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#B..q...#",
		"#...A.C.#",
		"#########")
	var/obj/machinery/computer/rdconsole/console
	var/hidden_id

/datum/bot_scenario/duty/rnd_analysis_hidden/setup()
	for(var/turf/T in markers["A"])
		place("A", new /obj/machinery/rnd/destructive_analyzer(T))
	for(var/turf/T in markers["C"])
		console = new /obj/machinery/computer/rdconsole/core(T)
		console.stored_research = new /datum/techweb
		console.SyncRDevices()
		place("C", console)
	for(var/turf/T in markers["q"])
		for(var/id in SSresearch.techweb_nodes_hidden)
			var/datum/techweb_node/N = SSresearch.techweb_node_by_id(id)
			for(var/path in N?.boost_item_paths)
				if(!ispath(path, /obj/item) || ispath(path, /obj/item/stack) || is_type_in_typecache(path, GLOB.bot_analysis_keep))
					continue
				var/obj/item/I = new path(T)
				if(QDELETED(I) || I.tool_behaviour)
					qdel(I)
					continue
				hidden_id = id
				place("q", I)
				log_line("[I] ([path]) for [N.display_name]")
				return

/datum/bot_scenario/duty/rnd_analysis_hidden/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hidden_id)
		fail_reason = "no item for a hidden node"
		return BOT_GYM_FAIL
	if(!console.stored_research.hidden_nodes[hidden_id])
		return BOT_GYM_PASS
	if(!logged_once)
		logged_once = TRUE
		var/obj/machinery/rnd/destructive_analyzer/D = first_placed("A")
		var/obj/item/I = first_placed("q")
		log_line("analyzer linked=[!!D?.linked_console] found=[brain.find_research_analyzer()] worth=[bot_research_worth(I, console.stored_research)] picked=[brain.thing_to_analyse(console.stored_research)]")
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/rnd_analysis_hidden
	var/logged_once = FALSE

// Anomalies (goals/anomalies.dm). Letters: a an analyser, s a signaller, Z a flux anomaly.
/datum/bot_scenario/duty/anomaly_flux
	name = "science: reads a flux anomaly with an analyser, signals it down and takes the core"
	desc = "A flux anomaly in the room, an analyser and a signaller in the bag. The scientist reads the anomaly's frequency and code, sends them, and picks up the core it leaves."
	duty_type = /datum/bot_duty/anomaly_response
	job = "Scientist"
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/analyzer, /obj/item/assembly/signaler) //a full gym's other arenas have their own lying about
	layout = list(
		"#########",
		"#B......#",
		"#.......#",
		"#....Z..#",
		"#########")
	var/obj/effect/anomaly/anomaly

/datum/bot_scenario/duty/anomaly_flux/setup()
	for(var/turf/T in markers["Z"])
		anomaly = new /obj/effect/anomaly/flux(T, 2 MINUTES)
		place("Z", anomaly)

/datum/bot_scenario/duty/anomaly_flux/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!QDELETED(anomaly))
		return BOT_GYM_PENDING
	return (locate(/obj/item/assembly/signaler/anomaly) in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

// The anomaly scenario on the grip-wait build (night 2026-12-05): the anomaly drifted off after it was read and was signalled down three
// tiles from the bot, which looked for the core within two and called the job done. Letters: z where the anomaly goes once it's read.
/datum/bot_scenario/duty/anomaly_flux/drifted
	name = "science: a flux anomaly that drifts off once it's read is signalled down, and the core is fetched from where it fell"
	desc = "As the flux anomaly, carried seven tiles off as the scientist reads it, as one drifts. The signal brings it down over there, and the scientist goes and picks up the core."
	layout = list(
		"#############",
		"#B..........#",
		"#...........#",
		"#..Z......z.#",
		"#############")
	var/drifted = FALSE
	var/obj/item/analyzer/analyser

/datum/bot_scenario/duty/anomaly_flux/drifted/setup()
	..()
	anomaly.movechance = 0

/// The analyser's click on the anomaly: the anomaly's attackby() sends no signal, its own does.
/datum/bot_scenario/duty/anomaly_flux/drifted/post_spawn()
	..()
	analyser = locate(/obj/item/analyzer) in bot.GetAllContents()
	if(analyser)
		RegisterSignal(analyser, COMSIG_ITEM_PRE_ATTACK, PROC_REF(read_it))

/datum/bot_scenario/duty/anomaly_flux/drifted/proc/read_it(obj/item/source, atom/target, mob/user)
	SIGNAL_HANDLER
	if(drifted || user != bot || target != anomaly)
		return NONE
	drifted = TRUE
	UnregisterSignal(source, COMSIG_ITEM_PRE_ATTACK)
	addtimer(CALLBACK(src, PROC_REF(drift)), 1) //once the reading's through
	return NONE

/datum/bot_scenario/duty/anomaly_flux/drifted/proc/drift()
	if(QDELETED(anomaly))
		return
	anomaly.forceMove(first_marker("z"))
	log_line("the anomaly drifted off to [get_dist(bot, anomaly)] tiles from the bot as it was read")

// The night's full gyms (night 2026-12-06): the brain's sweep of deleted things came in the second between the signal and the step's next
// look, ended the goal after the gone anomaly, and the core was left on the floor.
/datum/bot_scenario/duty/anomaly_flux/swept
	name = "science: a flux anomaly signalled down still has its core taken when the brain's sweep of deleted things comes first"
	desc = "As the flux anomaly, with the bot's sweep of deleted things (once a minute) in the moment after the anomaly goes. The job's the core now, where the anomaly was: it isn't over."

/datum/bot_scenario/duty/anomaly_flux/swept/setup()
	..()
	if(anomaly)
		RegisterSignal(anomaly, COMSIG_PARENT_QDELETING, PROC_REF(sweep_soon))

/datum/bot_scenario/duty/anomaly_flux/swept/proc/sweep_soon()
	SIGNAL_HANDLER
	addtimer(CALLBACK(src, PROC_REF(sweep)), 1)

/datum/bot_scenario/duty/anomaly_flux/swept/proc/sweep()
	if(result != BOT_GYM_PENDING || !brain)
		return
	log_line("the brain's sweep of deleted things (forget_deleted()) with the anomaly gone")
	brain.forget_deleted()

/datum/bot_scenario/duty/anomaly_flux/drifted/release_run()
	if(!QDELETED(analyser))
		UnregisterSignal(analyser, COMSIG_ITEM_PRE_ATTACK)
	return ..()

// An open sleeper upgraded (goals/rnd_bench.dm fit_upgrades). Letters: Y a sleeper.
/datum/bot_scenario/sleeper_upgrade
	name = "upgrades: an open sleeper is shut to get its hatch off, fitted, and stood open again"
	desc = "Bot Shift night24b crew 120: a scientist's upgrade round gave up on Medbay's three sleepers one after another, twelve seconds apart. Sleepers start the shift open, and a screwdriver won't take the hatch off an open one. With an RPED of better parts, the scientist shuts the sleeper, takes the hatch off, fits the parts, puts the hatch back and opens the sleeper again."
	job = "Scientist"
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/screwdriver)
	layout = list(
		"#######",
		"#B..Y.#",
		"#######")
	var/obj/machinery/sleeper/sleeper

/datum/bot_scenario/sleeper_upgrade/setup()
	sleeper = place("Y", new /obj/machinery/sleeper(first_marker("Y")))

/datum/bot_scenario/sleeper_upgrade/post_spawn()
	var/obj/item/storage/part_replacer/R = new(bot)
	new /obj/item/stock_parts/matter_bin/adv(R)
	new /obj/item/stock_parts/manipulator/nano(R)
	bot.put_in_hands(R)

/datum/bot_scenario/sleeper_upgrade/make_goal()
	return new /datum/bot_goal/fit_upgrades(sleeper)

/datum/bot_scenario/sleeper_upgrade/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(sleeper.panel_open || !sleeper.state_open)
		return BOT_GYM_PENDING
	for(var/obj/item/stock_parts/matter_bin/M in sleeper.component_parts)
		if(M.rating >= 2)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/sleeper_upgrade/on_timeout()
	fail_reason = sleeper.panel_open ? "left the hatch off" : (!sleeper.state_open ? "left the sleeper shut" : "no better parts in it")
	return BOT_GYM_FAIL

/// Nobody else in Science to hear a call (goals/nanites.dm nanite_call_possible()): the chamber's left alone.
/datum/bot_scenario/duty/first_nanites/no_science
	name = "science: the only one in Science, the scientist doesn't climb into the nanite chamber to call to nobody"
	desc = "Bot Shift night24b crews 80 and 120, one scientist each: it walked to the nanite chamber, climbed in and called Science every four minutes with nobody else in Science to hear it, 7 trips, every one \"nobody to put nanites in me\". Nobody with nanites, nobody to step in and nobody else in Science: it leaves the chamber alone."
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/first_nanites/no_science/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.loc == chamber || istype(brain.current_goal, /datum/bot_goal/get_nanites))
		fail_reason = "went to get in the chamber with nobody in Science to call"
		return BOT_GYM_FAIL
	if(bot_transcript_said("nobody in Science to call for it"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING
