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
	/// The boss in the room: an ash drake here, the others in the subtypes below
	var/mob/living/simple_animal/hostile/megafauna/drake
	var/boss_path = /mob/living/simple_animal/hostile/megafauna/dragon
	var/boss_name
	/// Stabilized regenerative cores in the webbing besides the pens (goals/legion_cores.dm). Left null, what a hunter takes for this boss
	/// (bot_megafauna_cores_wanted())
	var/cores
	/// The accelerator's mods, if not what a hunter buys (a damage mod and two range mods, GLOB.bot_hunter_shopping)
	var/list/ka_mods
	/// Lavaland's wildlife put a few tiles round the boss, as it is out there
	var/list/fauna
	var/last_note_state
	/// A boss it shouldn't take on as it's kitted: passed when it's left alone (bot_huntable_megafauna())
	var/leaves_it = FALSE
	var/list/watched_bolts = list()
	/// The bot's last three steps, "x,y@time", for the hit report
	var/list/steps_seen = list()
	/// The boss's last few steps, "x,y@time", for its bites (boss_bit())
	var/list/boss_steps = list()
	/// The bot's health at the last tick watch_bolts() looked
	var/health_at_tick
	var/list/bolt_flight = list(0, 0)
	var/next_note = 0
	var/retreated_at = 0
	var/moves = 0
	/// Steps straight back onto the tile it was on the step before, and the two tiles it was last on
	var/turnbacks = 0
	var/turf/step_before
	var/turf/step_last
	/// The hierophant's blasts that hit it, already in the log
	var/list/blasts_logged = list()
	var/hurt_at_retreat = 0
	/// The two pens in its webbing
	var/pen_path = /obj/item/reagent_containers/hypospray/medipen/survival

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
	drake = new boss_path(first_marker("z"))
	boss_name = drake.name
	place("z", drake)
	RegisterSignal(drake, COMSIG_HOSTILE_ATTACKINGTARGET, PROC_REF(boss_bit))
	RegisterSignal(drake, COMSIG_MOVABLE_MOVED, PROC_REF(boss_moved))
	for(var/path in fauna)
		var/list/spots = list()
		for(var/turf/open/T in range(6, drake))
			if(get_dist(T, drake) >= 3 && get_area(T) == arena_area && !is_blocked_turf(T))
				spots += T
		if(length(spots))
			new path(pick(spots))
	if(istype(drake, /mob/living/simple_animal/hostile/megafauna/colossus) && !leaves_it)
		GLOB.bot_colossus_hunts = TRUE //the measure: hunters leave it be in a round till they can beat it (bot_huntable_megafauna())
	if(istype(drake, /mob/living/simple_animal/hostile/megafauna/legion))
		GLOB.bot_legion_hunts = TRUE
	if(isnull(cores))
		cores = leaves_it ? 0 : (bot_megafauna_cores_wanted(drake) || 0)
	if(leaves_it)
		drake.toggle_ai(AI_OFF) //the choice alone: it standing there, not coming for the miner (bubblegum charges whoever it sees, and the room's shut)

/datum/bot_scenario/duty/drake_hunt/post_spawn()
	ADD_TRAIT(bot, TRAIT_NOBREATH, "bot gym") //the thin air isn't what's tried here
	// Lavaland's basalt goes to lava under a blast (asteroid.dm). The arena's plasteel went to space, and the gibtonite case had a breach
	// pulling the air out by the colossus.
	for(var/turf/open/floor/F in arena_area)
		F.baseturfs = /turf/open/lava/smooth/lava_land_surface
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
		new pen_path(webbing)
	for(var/i in 1 to cores)
		var/obj/item/organ/regenerative_core/legion/core = new(webbing)
		core.preserved()
	bot.equip_to_slot_or_del(webbing, ITEM_SLOT_BELT)
	var/obj/item/gun/energy/kinetic_accelerator/KA = new(bot)
	for(var/path in (ka_mods || list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range)))
		var/obj/item/borg/upgrade/modkit/M = new path(bot)
		M.install(KA, bot)
	bot.put_in_hands(KA)
	brain.nerve = 0.8
	brain.skill_override = 0.7
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))
	INVOKE_ASYNC(src, PROC_REF(watch_bolts))

/// Every tick, the bolts near the bot. check() looks once a second, and a bolt from five tiles gets there in under half of one. Most hits
/// went unnoted.
/datum/bot_scenario/duty/drake_hunt/proc/watch_bolts()
	while(result == BOT_GYM_PENDING && !QDELETED(bot))
		note_bolts()
		note_blast_hits()
		health_at_tick = bot.health
		sleep(world.tick_lag)

/// A hierophant blast that just went off on the bot: how old it was, what the hunt made of its tile, and how the bot came to be there
/datum/bot_scenario/duty/drake_hunt/proc/note_blast_hits()
	var/turf/here = get_turf(bot)
	if(!here || isnull(health_at_tick) || bot.health >= health_at_tick)
		return
	var/datum/bot_goal/megafauna_hunt/G = brain.current_goal
	for(var/obj/effect/temp_visual/hierophant/blast/B in here)
		if(!(bot in B.hit_things) || blasts_logged[WEAKREF(B)])
			continue
		blasts_logged[WEAKREF(B)] = TRUE
		var/kind = B.damage >= 30 ? "blink ring" : "cross or burst"
		for(var/obj/effect/temp_visual/hierophant/chaser/C in range(2, here))
			kind = "chaser"
			break
		var/seen = "no hunt"
		var/danger_here = "?"
		if(istype(G))
			// The hunt keeps them by weakref. A REF() is handed on to the next blast made, and showed fresh blasts as long seen.
			var/first = G.tells ? (G.tells[WEAKREF(B)] || G.tells[REF(B)]) : null
			seen = first ? "first seen [world.time - first] ds ago" : "never seen"
			if(G.last_danger)
				danger_here = "[G.last_danger[here] || 0]"
		var/arrived = length(steps_seen) ? steps_seen[length(steps_seen)] : "?"
		// Whether the tile it last picked has one of the hierophant's walls on it: they let nobody through
		var/walled = ""
		if(istype(G) && G.last_pick)
			var/list/xy = splittext(splittext(G.last_pick, " ")[1], ",")
			var/turf/picked = locate(text2num(xy[1]), text2num(xy[2]), here.z)
			if(picked && picked != here && (locate(/obj/effect/temp_visual/hierophant/wall) in picked))
				walled = " (a vortex wall on it)"
		log_line("blast hit: [kind] [B.damage], [seen], danger read here [danger_here], bot at [here.x],[here.y] health [bot.health], \
			boss [QDELETED(drake) ? "-" : "[get_dist(bot, drake)] tiles at [drake.x],[drake.y]"], arrived [arrived]; \
			last pick [istype(G) ? G.last_pick : "-"][walled]; steps [jointext(steps_seen, " ")]")

/datum/bot_scenario/duty/drake_hunt/proc/note_bolts()
	for(var/obj/item/projectile/P in range(9, bot))
		if(P.firer != bot && P.firer && !watched_bolts[REF(P)])
			// Where it was at first sight, read as the hunt reads it (tile and pixel offset) and off its own path
			var/datum/point/vector/path = P.trajectory
			watched_bolts[REF(P)] = "[world.time] [get_dist(P, P.starting)] [P.x + P.pixel_x / world.icon_size] [P.y + P.pixel_y / world.icon_size] [path ? path.x / world.icon_size + 0.5 : 0] [path ? path.y / world.icon_size + 0.5 : 0]"
			RegisterSignal(P, COMSIG_PARENT_QDELETING, PROC_REF(bot_shot))

/// When neither has moved or been hurt since the last note: where each of them is, and what the boss is doing (a fight stood still for
/// eight minutes at three tiles, ab r4)
/datum/bot_scenario/duty/drake_hunt/proc/stuck_note()
	var/now = "[bot.health] [bot.x],[bot.y] [QDELETED(drake) ? "-" : "[drake.health] [drake.x],[drake.y]"]"
	. = ""
	if(now == last_note_state)
		var/mob/living/simple_animal/hostile/H = drake
		. = "; still: bot in [bot.loc?.type][bot.incapacitated() ? " incapacitated" : ""][bot.buckled ? " buckled" : ""][bot.pulledby ? " pulled" : ""]"
		if(!QDELETED(H))
			. += ", boss in [H.loc?.type] AI [H.AIStatus] target [H.target || "none"] [H.stat]"
			var/mob/living/simple_animal/hostile/megafauna/bubblegum/B = H
			if(istype(B))
				. += " charging [B.charging] revving [B.revving_charge]"
	last_note_state = now

/// What shot it: where the bolt came from, which way it flew, and whether the miner had seen it (the colossus hits came with no warning, r8)
/datum/bot_scenario/duty/drake_hunt/proc/bot_shot(obj/item/projectile/P)
	SIGNAL_HANDLER
	var/list/w0 = splittext(watched_bolts[REF(P)] || "0 0", " ")
	var/secs = world.time - text2num(w0[1])
	if(secs >= 3)
		bolt_flight[1] += sqrt((P.x - P.starting.x) ** 2 + (P.y - P.starting.y) ** 2) - text2num(w0[2])
		bolt_flight[2] += secs
	// A bolt flying into the bot hits it from the tile before, so one beside it counts when the bot's just been hurt
	if(QDELETED(bot) || get_dist(P, bot) > 1 || (get_dist(P, bot) == 1 && (isnull(health_at_tick) || bot.health >= health_at_tick)))
		return //ended somewhere else: a wall, the far side
	var/datum/bot_goal/megafauna_hunt/G = brain.current_goal
	var/seen = "no hunt"
	if(istype(G) && G.tells)
		var/first = G.tells[REF(P)]
		var/at_me = G.tells["seen [REF(P)]"]
		seen = first ? "seen [round((world.time - first) / 10, 0.05)] s ago[at_me ? ", at me [round((world.time - at_me) / 10, 0.05)] s ago" : ", never at me"]" : "never seen"
	var/list/w = splittext(watched_bolts[REF(P)] || "0 0", " ")
	var/flown = "watched [round((world.time - text2num(w[1])) / 10, 0.05)] s, [get_dist(P, P.starting) - text2num(w[2])] tiles in that"
	var/pick = ""
	if(istype(G) && ("last_pick" in G.vars) && G.vars["last_pick"])
		var/stage = "?"
		var/datum/bot_step/step_now = (brain.current_strategy && brain.current_step_index <= length(brain.current_strategy.steps)) ? brain.current_strategy.steps[brain.current_step_index] : null
		if(step_now && ("stage" in step_now.vars))
			stage = step_now.vars["stage"]
		pick = "; last pick [G.vars["last_pick"]] (now [world.time]), stage [stage], walking [brain.pursuing_kind || "no"]"
	// Whether the line the hunt would draw from where the bolt was first seen runs through the tile it hit the bot on
	var/on_line = "?"
	if(length(w) >= 4)
		on_line = "no"
		var/sx = text2num(w[3])
		var/sy = text2num(w[4])
		for(var/i in 0 to 48)
			var/f = i * 0.25
			if(round(sx + sin(P.Angle) * f + 0.5) == bot.x && round(sy + cos(P.Angle) * f + 0.5) == bot.y)
				on_line = "yes"
				break
		pick += "; first seen at [w[3]],[w[4]] (path [w[5]],[w[6]]), line through me [on_line]"
	pick += "; steps [jointext(steps_seen, " ")]"
	log_line("[flown]; shot by [P] from [P.starting ? "[P.starting.x],[P.starting.y]" : "?"] angle [round(P.Angle)], bot at [bot.x],[bot.y]: [seen][pick]")

/datum/bot_scenario/duty/drake_hunt/proc/boss_moved()
	SIGNAL_HANDLER
	boss_steps += "[drake.x],[drake.y]@[world.time]"
	if(length(boss_steps) > 3)
		boss_steps.Cut(1, 2)

/// A bite or blow at the miner: when the boss last stepped and when the miner last weighed its step, to tell a bite it walked into from
/// one that came with the boss's own step
/datum/bot_scenario/duty/drake_hunt/proc/boss_bit(mob/living/simple_animal/hostile/source, atom/target)
	SIGNAL_HANDLER
	if(target != bot)
		return
	var/datum/bot_goal/megafauna_hunt/G = brain.current_goal
	var/stage = "-"
	var/datum/bot_step/step_now = (brain.current_strategy && brain.current_step_index <= length(brain.current_strategy.steps)) ? brain.current_strategy.steps[brain.current_step_index] : null
	if(istype(G) && step_now && ("stage" in step_now.vars))
		stage = step_now.vars["stage"]
	log_line("boss swings[source == drake ? "" : " ([source.name] [source.maxHealth])"]: at [world.time], boss at [source.x],[source.y] steps [jointext(boss_steps, " ")]; bot at [bot.x],[bot.y] steps [jointext(steps_seen, " ")]; last pick [istype(G) ? G.last_pick : "-"]; stage [stage]")

/datum/bot_scenario/duty/drake_hunt/proc/bot_moved()
	SIGNAL_HANDLER
	moves++
	var/turf/now = get_turf(bot)
	if(now && now == step_before)
		turnbacks++
	step_before = step_last
	step_last = now
	steps_seen += "[bot.x],[bot.y]@[world.time]"
	if(length(steps_seen) > 3)
		steps_seen.Cut(1, 2)

/datum/bot_scenario/duty/drake_hunt/check()
	// Every bolt in the air near it, watched for the one that hits (a human's bullet_act() sends no signal of its own)
	if(!QDELETED(bot))
		note_bolts()
	if(world.time > next_note)
		next_note = world.time + 10 SECONDS
		log_line("[boss_name] [QDELETED(drake) ? "gone" : "[drake.health]/[drake.maxHealth][drake.stat == DEAD ? " dead" : ""]"] at [QDELETED(drake) ? "-" : get_dist(bot, drake)] tiles, bot [bot.health], [moves] moves ([turnbacks] straight back)[stuck_note()][bolt_flight[2] ? ", bolts fly [round(bolt_flight[2] / max(bolt_flight[1], 0.1), 0.01)] ds a tile ([round(bolt_flight[1])] tiles watched)" : ""]")
	if(bot_lost())
		return BOT_GYM_FAIL
	if(leaves_it)
		for(var/line in transcript)
			if(findtext(line, "started on /datum/bot_goal/megafauna_hunt"))
				fail_reason = "went for the [boss_name] when it should have left it be"
				return BOT_GYM_FAIL
		return world.time > start_time + 40 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING
	for(var/line in transcript)
		if(findtext(line, "CAPSTONE: [boss_name]'s chest opened") || findtext(line, "CAPSTONE: [boss_name]'s loot taken"))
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
			if(istype(AM, /obj/structure/closet/crate/necropolis) || istype(AM, /obj/effect/temp_visual) || istype(AM, /obj/effect/hotspot) || istype(AM, /obj/effect/decal/cleanable) || istype(AM, /obj/item/projectile) || istype(AM, /mob/living/simple_animal/hostile/megafauna) || istype(AM, /mob/living/simple_animal/hostile/asteroid/hivelordbrood))
				qdel(AM)
		if(istype(T, /turf/open/lava) || istype(T, /turf/open/floor/plating/asteroid))
			T.ChangeTurf(/turf/open/floor/plasteel, flags = CHANGETURF_INHERIT_AIR)

/// Past the drake (goals/megafauna_bosses.dm): the same room and kit, and a colossus at the far end. Its death bolts come at five tiles a second
/// through any armour, and the miner sidesteps the line each is on. A measure, run by name.
/datum/bot_scenario/duty/drake_hunt/colossus
	name = "capstone 1, past the drake: a geared miner with no regenerative cores leaves a colossus be"
	desc = "As the drake fight, with a colossus at the far end of the room: it fires death bolts, a shotgun of six at the miner, spirals and straight lines, 25 a bolt through any armour. A miner with no cores to come back on doesn't take it on."
	boss_path = /mob/living/simple_animal/hostile/megafauna/colossus
	time_limit = 60 SECONDS
	leaves_it = TRUE

/// Past the drake: bubblegum, its charges (and its hallucinations' ones) and the hands up out of its blood. A measure, run by name.
/datum/bot_scenario/duty/drake_hunt/bubblegum
	name = "capstone 1, past the drake: a geared miner with no regenerative cores leaves bubblegum be"
	desc = "As the drake fight, with bubblegum at the far end of the room. Without a core to come back on it killed most miners that went for it, and a miner with none doesn't."
	boss_path = /mob/living/simple_animal/hostile/megafauna/bubblegum/gym
	time_limit = 60 SECONDS
	leaves_it = TRUE

/// Bubblegum for the gym: tg's keeps only one alive at a time (bubblegum/Initialize() deletes a second), and a gym runs several arenas at
/// once: the second fight had no bubblegum (ab1, 2026-12-09). Not a true spawn: no GPS signal, no medal.
/mob/living/simple_animal/hostile/megafauna/bubblegum/gym
	true_spawn = FALSE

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

/// Kit Brannigan's death (Bot Shift batch real_b97_drake run3): down in the Ripley on an emergency tank, held up by a goliath on the way back
/// to the shuttle, and choked in the cockpit. Run by name: tools/bot_gym/run_bot_gym.sh "before a trip in the Ripley" 1
/datum/bot_scenario/tank_from_dispenser/mech_trip
	name = "miner: before a trip in the Ripley on a full emergency tank, it takes a big oxygen tank from the dispenser"
	desc = "As the dispenser case, the miner's emergency tank full and the air breathable: getting ready for a trip in the Ripley's open cockpit, it fetches a big tank first."
	layout = list(
		"#########",
		"#B.....q#",
		"#.......#",
		"#########")

/datum/bot_scenario/tank_from_dispenser/mech_trip/post_spawn()
	..()
	var/obj/item/tank/internals/emergency_oxygen/tank = bot.belt
	if(istype(tank))
		tank.air_contents.moles[/datum/gas/oxygen] *= 20 //full again

/datum/bot_scenario/tank_from_dispenser/mech_trip/issue_goal()
	if(asked || brain.current_goal)
		return
	asked = TRUE
	if(!hascall(brain, "mech_top_up_tank"))
		log_line("no mech_top_up_tank in this build")
		return
	call(brain, "mech_top_up_tank")()

/datum/bot_scenario/tank_from_dispenser/mech_trip/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/tank/internals/oxygen/big = brain.eva_tank() //the tank the trip's breathed from
	if(istype(big) && big.air_contents.return_pressure() > 500)
		return BOT_GYM_PASS
	if(asked && !brain.current_goal && world.time > start_time + 5 SECONDS)
		fail_reason = "set for the trip with no big tank"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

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

/// Bot Shift night4 run12, Toni Achebe: a miner on 215 kPa set off for the outpost's dispenser in an ash storm, stepped out under the sky on the
/// way, and the storm's duty dropped the fetch. Five times, while the tank ran down to 55 kPa. The storm blows on the arenas' whole level,
/// so it runs by name: tools/bot_gym/run_bot_gym.sh "goes on to the dispenser" 1
/datum/bot_scenario/tank_from_dispenser/in_storm
	name = "miner: its tank nearly empty out in an ash storm, it goes on to the dispenser for a full one, not dropping it for the storm"
	desc = "The same miner and dispenser, out under the sky with an ash storm blowing. Air comes first. It takes the full tank and puts it on, and the storm's duty leaves it be."
	station_wide = TRUE
	lavaland_stand_in = TRUE
	var/datum/weather/ash_storm/storm

/datum/bot_scenario/tank_from_dispenser/in_storm/setup()
	..()
	arena_area.outdoors = TRUE
	var/turf/start = first_marker("B")
	storm = new(list(start.z))
	storm.stage = MAIN_STAGE
	SSweather.processing += storm

/datum/bot_scenario/tank_from_dispenser/in_storm/post_spawn()
	..()
	brain.gym_duties = list(/datum/bot_duty/shelter_from_storm) //the storm may interrupt it, as it does any bot out there

/datum/bot_scenario/tank_from_dispenser/in_storm/check()
	if(bot_transcript_said("dropping /datum/bot_goal/tank_from_dispenser"))
		fail_reason = "dropped the fetch for the storm"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/tank_from_dispenser/in_storm/release_run()
	if(storm)
		SSweather.processing -= storm
		storm.stage = END_STAGE
		QDEL_NULL(storm)
	return ..()

/// The tank it breathes from is kept in hand when a hand's wanted (free_hand_for(), bot_items.dm). Bot Shift night3 run9, Wren Gallagher: an oxygen
/// tank in one hand and a ritual dagger off a ruin in the other, it set the tank down for a moment to draw its accelerator at a watcher, walked on
/// without it, and was stuck in the Labor Camp for thirty minutes with no air to go out in.
/datum/bot_scenario/breathing_tank_kept_for_a_shot
	name = "miner: its oxygen tank in one hand and a dagger in the other, nowhere to stow either, it draws the accelerator and keeps the tank"
	desc = "Breathing from an oxygen tank held in one hand, a ritual dagger in the other, its pockets full and no bag or belt, the accelerator in its suit storage. A goliath three tiles off: it draws the accelerator to shoot it, and it's the dagger that goes, not the tank."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#######",
		"#B...K#",
		"#######")
	var/obj/item/tank/internals/oxygen/tank
	var/obj/item/gun/energy/kinetic_accelerator/accelerator
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast
	var/hit = FALSE

/datum/bot_scenario/breathing_tank_kept_for_a_shot/make_goal()
	return null

/datum/bot_scenario/breathing_tank_kept_for_a_shot/post_spawn()
	for(var/slot in list(ITEM_SLOT_BACK, ITEM_SLOT_BELT, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_MASK, ITEM_SLOT_OCLOTHING, ITEM_SLOT_SUITSTORE))
		var/obj/item/worn = bot.get_item_by_slot(slot)
		if(worn)
			qdel(worn)
	for(var/obj/item/held in bot.held_items)
		qdel(held)
	bot.equip_to_slot_or_del(new /obj/item/flashlight(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/lighter(bot), ITEM_SLOT_RPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/hooded/explorer(bot), ITEM_SLOT_OCLOTHING)
	accelerator = new(bot)
	bot.equip_to_slot_or_del(accelerator, ITEM_SLOT_SUITSTORE)
	tank = new(bot)
	bot.put_in_active_hand(tank)
	bot.put_in_inactive_hand(new /obj/item/melee/cultblade/dagger(bot))
	bot.internal = tank
	beast = new(first_marker("K"))
	beast.toggle_ai(AI_OFF)
	beast.maxHealth = 5000
	beast.health = 5000
	log_line("holding [english_list(bot.held_items)], breathing from [bot.internal], [accelerator.loc == bot ? "the accelerator in suit storage" : "no accelerator"]")

/datum/bot_scenario/breathing_tank_kept_for_a_shot/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hit)
		hit = TRUE
		brain.on_attacked(beast, "attacked", null) //its first blow, as the watcher's was
		return BOT_GYM_PENDING
	if(isturf(tank.loc))
		fail_reason = "set the tank it breathes from down on the floor"
		return BOT_GYM_FAIL
	if(beast.health < beast.maxHealth)
		// In a hand, or in the suit's storage once the accelerator's out of it (tank_into_suit(), refill_internals.dm)
		if(!((tank in bot.held_items) || bot.s_store == tank) || bot.internal != tank)
			fail_reason = "shot the goliath, but the tank's [tank.loc == bot ? "not in a hand or the suit" : "in [tank.loc]"][bot.internal == tank ? "" : " and it's not breathing from it"]"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/breathing_tank_kept_for_a_shot/on_timeout()
	fail_reason = "never shot the goliath (nothing tested)"
	return BOT_GYM_FAIL

/datum/bot_scenario/breathing_tank_kept_for_a_shot/release_run()
	if(!QDELETED(beast))
		qdel(beast)
	return ..()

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

/// Ray Dubois (Bot Shift night7 run1): the champion's hardsuit out of the chest was in its hand, the bag full, and the look between jobs set it
/// down on the floor as no room for it, a few seconds before the miner would have put it on.
/datum/bot_scenario/chest_hardsuit_on/kept_in_hand
	name = "mining: a berserker hardsuit just out of a necropolis chest in its hand, the bag full, the miner keeps hold of it and puts it on"
	desc = "As the hardsuit in the bag, but it's in the miner's hand and its bag is full, as it comes out of the chest. It isn't set down on the floor between jobs. A few seconds on, the hardsuit goes on in place of the explorer suit."

/datum/bot_scenario/chest_hardsuit_on/kept_in_hand/post_spawn()
	..()
	if(istype(bot.back, /obj/item/storage))
		for(var/i in 1 to 30)
			new /obj/item/crowbar(bot.back) //made inside it, past what it holds. Now the bag's full.
	brain.gym_tidies_hands = TRUE

/datum/bot_scenario/chest_hardsuit_on/kept_in_hand/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.wear_suit == suit)
		return BOT_GYM_PASS
	if(isturf(suit.loc))
		fail_reason = "set the hardsuit down at [bot_coord(suit.loc)]"
		return BOT_GYM_FAIL
	// The look at it a few seconds after the chest (necropolis.dm), once
	if(world.time >= start_time + 6 SECONDS && !asked++)
		call(brain, "gear_up_from_loot")()
	return BOT_GYM_PENDING

/// Robin Castellanos's death (Bot Shift batch real_b117_bubblegum run1): the tank in the explorer suit's storage fell out when the
/// hardsuit went on, and he walked off without it. Run by name: tools/bot_gym/run_bot_gym.sh "keeps the tank it breathes from" 3
/datum/bot_scenario/chest_hardsuit_on/tank
	name = "mining: a hardsuit out of a necropolis chest goes on in place of the explorer suit, the miner keeps the tank it breathes from"
	desc = "As the hardsuit in the bag, with the miner breathing from an oxygen tank in the explorer suit's storage. The tank falls out as the explorer suit comes off. Ten seconds after the hardsuit's on, the tank's on the miner again and not on the floor."
	var/obj/item/tank/internals/oxygen/tank
	var/on_at = 0

/datum/bot_scenario/chest_hardsuit_on/tank/post_spawn()
	..()
	tank = new(bot)
	if(!bot.equip_to_slot_if_possible(tank, ITEM_SLOT_SUITSTORE, disable_warning = TRUE))
		log_line("the tank didn't go in the suit's storage")

/datum/bot_scenario/chest_hardsuit_on/tank/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!on_at)
		if(bot.wear_suit == suit)
			on_at = world.time
			log_line("the hardsuit's on, the tank [isturf(tank.loc) ? "on the floor at [bot_coord(tank.loc)]" : "on the miner"]")
		else if(!brain.current_goal && asked++ % 3 == 0)
			call(brain, "gear_up_from_loot")()
		return BOT_GYM_PENDING
	if(world.time < on_at + 10 SECONDS)
		return BOT_GYM_PENDING
	if(QDELETED(tank) || !(tank in bot.GetAllContents()))
		fail_reason = "the tank's [QDELETED(tank) ? "gone" : "at [bot_coord(get_turf(tank))]"], the miner at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	log_line("the tank's back on the miner ([tank.loc == bot ? (bot.s_store == tank ? "suit storage" : "in hand") : "in [tank.loc]"])")
	return BOT_GYM_PASS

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

/// The same with the jumpsuit gone as well, as the fire really does it: the belt can't go back on. Held, it was set down again for the first
/// core, the jaunter and pens in it, and a hunter at 50 health fought on without them until the drake killed it (filmed hunt, 2026-12-12).
/datum/bot_scenario/duty/drake_hunt/belt_burnt/no_jumpsuit
	name = "capstone 1, the jaunter: the jumpsuit burns off mid-fight, the belt falls, the miner puts the jaunter in its bag"
	desc = "As the belt case, but the jumpsuit goes with the belt, so there's nothing to hang the belt from. The miner picks the belt up and has the jaunter out of it and in its bag within eight seconds."

/datum/bot_scenario/duty/drake_hunt/belt_burnt/no_jumpsuit/check()
	if(bot.stat == DEAD)
		fail_reason = "died"
		return BOT_GYM_FAIL
	if(!dropped_at)
		for(var/line in transcript)
			if(findtext(line, "fighting it"))
				dropped_at = world.time
				belt = bot.belt
				qdel(bot.w_uniform)
				if(belt?.loc == bot)
					bot.dropItemToGround(belt)
				log_line("the jumpsuit burns off and the belt falls: [belt] at [bot_coord(get_turf(belt))]")
				break
		return BOT_GYM_PENDING
	var/obj/item/wormhole_jaunter/J = locate() in bot.GetAllContents()
	if(J && bot.back && (J in bot.back.GetAllContents()))
		log_line("the jaunter's in [bot.back] after [(world.time - dropped_at) / 10] s")
		return BOT_GYM_PASS
	if(world.time > dropped_at + 8 SECONDS)
		fail_reason = "the jaunter's in [J ? J.loc : "nothing it has"] after eight seconds"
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

/// A jaunt tunnel and a linked pair of portals open, each with its see-through window. Since the windows came in (2026-11-29) every jaunt
/// tunnel threw as it was made (the window filled before it existed) and never opened: a hunter jaunting out of a drake fight at 25 health
/// was left with no jaunter and no way out, and died (Bot Shift mfboss1 run8, Lee Montague, 2026-12-09).
/datum/bot_scenario/portals_open
	name = "items: a jaunt tunnel and a pair of linked portals open, each with its window"
	desc = "A jaunt tunnel is made beside a miner, aimed at the far end of the room, as a wormhole jaunter makes one; then two portals linked to each other. Each is there a second later with its window."
	job = "Shaft Miner"
	time_limit = 5 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#######")
	var/list/made = list()
	var/made_at = 0

/datum/bot_scenario/portals_open/make_goal()
	return null

/datum/bot_scenario/portals_open/check()
	if(!made_at)
		made_at = world.time
		var/turf/here = get_turf(bot)
		var/turf/far = locate(here.x + 4, here.y, here.z)
		try
			made += new /obj/effect/portal/jaunt_tunnel(get_step(here, EAST), null, 100, null, FALSE, far)
			var/obj/effect/portal/A = new(locate(here.x + 2, here.y, here.z), null, 100, null, FALSE, null)
			var/obj/effect/portal/B = new(locate(here.x + 3, here.y, here.z), null, 100, A, TRUE, null)
			made += A
			made += B
		catch(var/exception/e)
			fail_reason = "threw making them: [e.name] at [e.file]:[e.line]"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(world.time < made_at + 1 SECONDS)
		return BOT_GYM_PENDING
	for(var/obj/effect/portal/P in made)
		if(QDELETED(P) || !P.vcontents)
			fail_reason = "[P] [QDELETED(P) ? "gone" : "has no window"]"
			return BOT_GYM_FAIL
	log_line("open: [english_list(made)]")
	return BOT_GYM_PASS

/// The hierophant blinks to whoever it's after, a few times running in its blink_spam(). A miner that jaunted out of the fight mid-spam had it
/// blink after it onto the station, where it burnt the miner to death at the auxiliary base (Bot Shift mfboss3 run5, Jude Marlowe,
/// 2026-12-09). Now it won't blink to anyone on another map level (hierophant.dm blink()).
/datum/bot_scenario/hierophant_stays_down
	name = "mining: the hierophant won't blink after a miner that's gone to another level"
	desc = "A hierophant is in the room with a miner. The miner is taken off to the station, as a jaunter takes it, and the hierophant blinks at it. A second later the hierophant is still on its own level."
	job = "Shaft Miner"
	time_limit = 5 SECONDS
	layout = list(
		"#######",
		"#B...H#",
		"#######")
	var/mob/living/simple_animal/hostile/megafauna/hierophant/boss
	var/boss_z = 0
	var/blinked_at = 0
	var/left_for = 0

/datum/bot_scenario/hierophant_stays_down/make_goal()
	return null

/datum/bot_scenario/hierophant_stays_down/post_spawn()
	boss = new(first_marker("H"))
	boss.toggle_ai(AI_OFF)
	boss_z = boss.z
	RegisterSignal(boss, COMSIG_MOVABLE_Z_CHANGED, PROC_REF(boss_changed_level))

/datum/bot_scenario/hierophant_stays_down/proc/boss_changed_level(datum/source, old_z, new_z)
	SIGNAL_HANDLER
	if(!left_for)
		left_for = new_z

/datum/bot_scenario/hierophant_stays_down/check()
	if(!blinked_at)
		// An arrivals spot on another level; in a full gym the gym's room can be on the station's own level, so failing that the middle of any
		// other level (the full gym of 2026-12-09 found only spots on the boss's own level)
		var/turf/away
		for(var/atom/tracker as anything in shuffle(SSjob.latejoin_trackers.Copy()))
			var/turf/T = get_turf(tracker)
			if(T && T.z != boss_z)
				away = T
				break
		if(!away)
			var/list/levels = SSmapping.levels_by_trait(ZTRAIT_STATION) + SSmapping.levels_by_trait(ZTRAIT_MINING)
			for(var/z in 1 to world.maxz)
				levels += z
			for(var/z in levels)
				if(z != boss_z)
					away = locate(round(world.maxx / 2), round(world.maxy / 2), z)
					break
		if(!away || away.z == boss_z)
			fail_reason = "no spot on another level to send the miner to"
			return BOT_GYM_FAIL
		bot.forceMove(away)
		blinked_at = world.time
		INVOKE_ASYNC(boss, TYPE_PROC_REF(/mob/living/simple_animal/hostile/megafauna/hierophant, blink), bot)
		return BOT_GYM_PENDING
	if(world.time < blinked_at + 1.5 SECONDS)
		return BOT_GYM_PENDING
	log_line("the hierophant is on level [boss.z], the miner on [bot.z], its own [boss_z][left_for ? ", and it went to level [left_for]" : ""]")
	UnregisterSignal(boss, COMSIG_MOVABLE_Z_CHANGED)
	qdel(boss)
	if(left_for)
		fail_reason = "the hierophant blinked to level [left_for] after the miner"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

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

/// The user saw miners out on Lavaland with the explorer hood down (filmed hunts, 2026-12-12). Only a boss hunt put it up.
/datum/bot_scenario/explorer_hood_down
	name = "mining: out on Lavaland in the explorer suit with the hood down, the miner puts the hood up"
	desc = "A miner in the explorer suit, hood down and nothing on its head. It puts the hood up, and up again when it's pulled down three seconds later."
	job = "Shaft Miner"
	time_limit = 15 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/suit_type = /obj/item/clothing/suit/hooded/explorer
	/// What it should have on its head by the end
	var/head_type = /obj/item/clothing/head/hooded/explorer
	var/obj/item/clothing/suit/suit
	/// When it first had it on, and when the case pulled it down again
	var/up_at
	var/pulled_down

/datum/bot_scenario/explorer_hood_down/post_spawn()
	if(bot.head)
		qdel(bot.head)
	if(bot.wear_suit)
		qdel(bot.wear_suit)
	suit = new suit_type(bot)
	bot.equip_to_slot_or_del(suit, ITEM_SLOT_OCLOTHING)

/datum/bot_scenario/explorer_hood_down/make_goal()
	return null

/datum/bot_scenario/explorer_hood_down/check()
	if(QDELETED(suit) || bot.wear_suit != suit)
		fail_reason = "took the suit off"
		return BOT_GYM_FAIL
	if(!istype(bot.head, head_type))
		return BOT_GYM_PENDING
	if(!up_at)
		up_at = world.time
		log_line("[bot.head] on")
	if(pulled_down)
		log_line("[bot.head] back on after [(world.time - pulled_down) / 10] s")
		return BOT_GYM_PASS
	// Down again three seconds later, as a hood comes down when a suit's taken off and put back on: it goes back up
	if(world.time >= up_at + 3 SECONDS)
		var/obj/item/clothing/suit/hooded/hooded = suit
		var/obj/item/clothing/suit/space/hardsuit/hardsuit = suit
		if(istype(hooded))
			hooded.RemoveHood()
		else if(istype(hardsuit))
			hardsuit.RemoveHelmet()
		else if(bot.back)
			bot.transferItemToLoc(bot.head, bot.back) //taken off and put away, as swap_out_worn() does it
		pulled_down = world.time
		log_line("pulled it down")
	return BOT_GYM_PENDING

/datum/bot_scenario/explorer_hood_down/berserker
	name = "mining: out on Lavaland in the berserker hardsuit with the helmet down, the miner puts the helmet up"
	desc = "As the explorer case, in the berserker hardsuit out of a necropolis chest."
	suit_type = /obj/item/clothing/suit/space/hardsuit/ert/paranormal/beserker
	head_type = /obj/item/clothing/head/helmet/space/hardsuit/ert/paranormal/beserker

/datum/bot_scenario/explorer_hood_down/heck_suit
	name = "mining: out on Lavaland in the H.E.C.K. suit, its helmet in the bag, the miner puts the helmet on"
	desc = "As the explorer case, in the H.E.C.K. suit out of bubblegum's chest, which comes with a helmet of its own. It takes the helmet out of its bag and puts it on."
	time_limit = 20 SECONDS
	suit_type = /obj/item/clothing/suit/space/hostile_environment
	head_type = /obj/item/clothing/head/helmet/space/hostile_environment

/datum/bot_scenario/explorer_hood_down/heck_suit/post_spawn()
	..()
	new /obj/item/clothing/head/helmet/space/hostile_environment(bot.back || get_turf(bot))

/// Bot Shift batch hood_sweep3 run2, Jean Kovac: slipped on a ruin's ice, the oxygen tank slid past an undead eskimo, and the miner tried to
/// step through the eskimo for it every tick until it was beaten to death. Letters: e the eskimo, t the tank.
/datum/bot_scenario/tank_past_a_beast
	name = "mining: its oxygen tank slid past an undead eskimo that's on it, the miner deals with the eskimo before the tank"
	desc = "A miner on Lavaland, its tank knocked out of its hand and lying past an undead eskimo beside it in a corridor. It fights the eskimo or gets away from it, and doesn't die walking into it for the tank."
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	lavaland_stand_in = TRUE
	layout = list(
		"###############",
		"#........Be.t.#",
		"###############")
	var/mob/living/simple_animal/hostile/skeleton/eskimo/eskimo
	var/obj/item/tank/internals/oxygen/tank

/datum/bot_scenario/tank_past_a_beast/setup()
	eskimo = new(first_marker("e"))
	place("e", eskimo)
	tank = new(first_marker("t"))
	place("t", tank)

/datum/bot_scenario/tank_past_a_beast/post_spawn()
	if(!(locate(/obj/item/kitchen/knife/combat/survival) in bot.GetAllContents())) //the miner's own, out of its locker
		new /obj/item/kitchen/knife/combat/survival(bot.back || get_turf(bot))
	brain.knocked_away = list(WEAKREF(tank))
	brain.knocked_away_at = world.time

/datum/bot_scenario/tank_past_a_beast/make_goal()
	return null

/datum/bot_scenario/tank_past_a_beast/check()
	if(bot.stat == DEAD)
		fail_reason = "died, [bot_lost() ? "" : "the tank [tank.loc == get_turf(tank) ? "still on the floor" : "picked up"]"]"
		return BOT_GYM_FAIL
	if(QDELETED(eskimo) || eskimo.stat == DEAD)
		log_line("the eskimo's dead, the miner at [bot.health]")
		return BOT_GYM_PASS
	if(get_dist(bot, eskimo) > 4 && bot.health > 0)
		log_line("got away from the eskimo at [bot.health]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/tank_past_a_beast/on_timeout()
	fail_reason = "still at it with the eskimo at [bot.health] health"
	return BOT_GYM_FAIL

/// Regenerative cores (goals/legion_cores.dm): a fresh one on the floor a few tiles off, as a legion leaves when it's shot. The miner goes and
/// picks it up. Before this no bot ever took one.
/datum/bot_scenario/core_on_floor
	name = "cores: a fresh regenerative core on the floor a few tiles off, the miner picks it up"
	desc = "A miner on Lavaland ground and a fresh legion core four tiles off, as one lies where the legion was shot. It walks over and takes it."
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	layout = list(
		"########",
		"#B...c.#",
		"########")
	var/obj/item/organ/regenerative_core/legion/core

/datum/bot_scenario/core_on_floor/setup()
	core = new(first_marker("c"))

/datum/bot_scenario/core_on_floor/make_goal()
	return null

/datum/bot_scenario/core_on_floor/check()
	if(!QDELETED(core) && (core in bot.GetAllContents()))
		log_line("the core's on it, in [core.loc]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Hurt past half on Lavaland with a core in the bag: it smears the core on, and is whole again.
/datum/bot_scenario/core_when_hurt
	name = "cores: hurt to 40 on Lavaland with a regenerative core in its bag, the miner smears it on"
	desc = "A miner with a fresh legion core in its bag is brought down to 40 health. It takes the core out and uses it: back to full."
	job = "Shaft Miner"
	time_limit = 20 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/organ/regenerative_core/legion/core

/datum/bot_scenario/core_when_hurt/post_spawn()
	core = new(bot.back || get_turf(bot))
	for(var/i in 1 to 20)
		if(bot.health <= 40)
			break
		bot.adjustBruteLoss(5) //spread over the limbs, a few at a time: one big blow stops at what a limb takes

/datum/bot_scenario/core_when_hurt/make_goal()
	return null

/datum/bot_scenario/core_when_hurt/var/next_note = 0

/datum/bot_scenario/core_when_hurt/check()
	if(world.time > next_note)
		next_note = world.time + 3 SECONDS
		log_line("[bot.health] health, the core [QDELETED(core) ? "gone" : "in [core.loc]"]")
	if(QDELETED(core) && bot.health > 90)
		log_line("core used: [bot.health] health")
		return BOT_GYM_PASS
	if(bot.stat == DEAD)
		fail_reason = "died"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Stabilizing serum and a core that isn't stabilized: the serum goes into it, so it keeps.
/datum/bot_scenario/core_serum
	name = "cores: a regenerative core and stabilizing serum in its bag, the miner stabilizes the core"
	desc = "A whole miner with a fresh legion core and a bottle of stabilizing serum in its bag. It puts the serum into the core, which then keeps."
	job = "Shaft Miner"
	time_limit = 20 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/organ/regenerative_core/legion/core

/datum/bot_scenario/core_serum/post_spawn()
	core = new(bot.back || get_turf(bot))
	new /obj/item/hivelordstabilizer(bot.back || get_turf(bot))

/datum/bot_scenario/core_serum/make_goal()
	return null

/datum/bot_scenario/core_serum/check()
	if(!QDELETED(core) && core.preserved && (core in bot.GetAllContents()))
		log_line("the core's stabilized, in [core.loc]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Past the drake: the blood-drunk miner, out of its ruin. Its saw is a flurry up close and it dashes to whoever's out past four tiles; its
/// accelerator's bolts are quick. Circled at three, as the colossus is. It drops its saw and accelerator loose: those are the loot.
/datum/bot_scenario/duty/drake_hunt/blood_drunk
	name = "capstone 1, past the drake: a geared miner fights the blood-drunk miner from range, circling it, and takes its saw"
	desc = "As the drake fight, with the blood-drunk miner at the far end of the room: 900 health, a cleaving saw that's a flurry up close, a dash to whoever's out past four tiles and an accelerator of its own. The miner circles it at three tiles shooting, uses a medipen when it's hurt, and once it's down picks up its saw and accelerator. Backing off alive is no failure; dying is."
	boss_path = /mob/living/simple_animal/hostile/megafauna/blood_drunk_miner

/// Jo Sandoval's death (Bot Shift night9 run6): a compact pickaxe in the other hand, the medipen out of the bag put the accelerator away in the
/// bag, and it never came back out. One put away empties and only charges in a hand, and the shot waited on a charge. It stood a tile from the
/// boss with nothing in its hand and was cut down. Here the accelerator goes in the bag a few shots in, as the pen put it there.
/datum/bot_scenario/duty/drake_hunt/blood_drunk/bagged_ka
	name = "capstone 1, past the drake: the accelerator ends up flat in its bag in the blood-drunk miner fight, and it's back out and shooting"
	desc = "As the blood-drunk miner fight, with a pickaxe in the miner's other hand. A few shots in, the accelerator goes in its bag, where it empties. It takes it back out, lets it charge in hand and has it on the boss again within eight seconds."
	var/held_fire = FALSE
	var/bagged_at = 0
	var/shots_at_bag = 0

/datum/bot_scenario/duty/drake_hunt/blood_drunk/bagged_ka/post_spawn()
	..()
	bot.put_in_hands(new /obj/item/pickaxe/mini(bot))

/datum/bot_scenario/duty/drake_hunt/blood_drunk/bagged_ka/check()
	var/datum/bot_goal/megafauna_hunt/G = brain.current_goal
	if(istype(G))
		var/obj/item/gun/energy/kinetic_accelerator/KA = locate() in bot.held_items
		// Held fire a moment (the pen's beat), and in the bag once it's charged and done reloading. One put away mid-reload gets its charge back
		// from the reload anyway, and in the fight it's fired the moment it's charged.
		if(!held_fire && G.shots >= 2)
			held_fire = TRUE
			brain.next_taser_time = world.time + 30
		if(held_fire && !bagged_at && KA && !KA.overheat && KA.can_shoot() && bot.back)
			if(bot.temporarilyRemoveItemFromInventory(KA))
				KA.forceMove(bot.back)
				brain.next_taser_time = world.time + 4 //the beat after a pen (megafauna.dm)
				bagged_at = world.time
				shots_at_bag = G.shots
				log_line("the accelerator into [bot.back], holding [english_list(bot.held_items, "nothing")]")
		if(bagged_at && G.shots >= shots_at_bag + 2)
			return BOT_GYM_PASS
	if(bagged_at && world.time > bagged_at + 8 SECONDS)
		fail_reason = "no shot in eight seconds after the accelerator went in the bag, holding [english_list(bot.held_items, "nothing")]"
		return BOT_GYM_FAIL
	return ..()

/// Reese Tanaka's death (Bot Shift night9 run9): on Lavaland, breathing from the oxygen tank in its hand and a pickaxe in the other, a miner
/// set the tank down to pick up a first-aid kit. It didn't count the tank at its feet as one it knew of, never had a free hand to go back for it,
/// and suffocated.
/datum/bot_scenario/mining/kit_keeps_tank
	name = "miner: breathing from the tank in its hand, the other hand full, it picks up a first-aid kit and keeps the tank"
	desc = "A miner breathing from an oxygen tank in its other hand, a pickaxe in the hand in use, nowhere to put either away. It goes for a first-aid kit on the floor. The pickaxe goes down, not the tank, and it's still breathing from the tank with the kit in hand."
	time_limit = 15 SECONDS
	max_goal_attempts = 1
	layout = list(
		"###########",
		"#B.....K..#",
		"###########")
	var/obj/item/tank/internals/oxygen/tank

/datum/bot_scenario/mining/kit_keeps_tank/post_spawn()
	..()
	for(var/obj/item/I in list(bot.back, bot.belt, bot.l_store, bot.r_store, bot.s_store))
		qdel(I)
	for(var/obj/item/held in bot.held_items)
		qdel(held)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/storage/belt/utility/full(bot), ITEM_SLOT_BELT) //the belt slot taken, and no pickaxe in a toolbelt
	bot.equip_to_slot_or_del(new /obj/item/pickaxe(bot), ITEM_SLOT_BACK) //and the back, which the tank would go on (Reese had its bag there)
	// The pickaxe in the hand in use and the tank in the other, as Reese had them
	bot.put_in_active_hand(new /obj/item/pickaxe/mini(bot))
	tank = new(bot)
	bot.put_in_inactive_hand(tank)
	bot.internal = tank
	new /obj/item/storage/firstaid/regular(first_marker("K"))

/datum/bot_scenario/mining/kit_keeps_tank/make_goal()
	var/datum/bot_goal/acquire_item_type/goal = new()
	goal.item_type = /obj/item/storage/firstaid/regular
	return goal

/datum/bot_scenario/mining/kit_keeps_tank/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.internal != tank)
		fail_reason = "stopped breathing from the tank ([tank.loc == bot ? "still on it" : "now on [tank.loc]"]), holding [english_list(bot.held_items, "nothing")]"
		return BOT_GYM_FAIL
	if(locate(/obj/item/storage/firstaid/regular) in bot.held_items)
		var/obj/item/pickaxe/mini/pick = locate() in bot.GetAllContents()
		log_line("kit in hand, the tank still breathed from, the pickaxe [pick ? "in [pick.loc]" : "set down"]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Kit Brannigan's death (Bot Shift night9 run1): the blood-drunk miner shot a miner a tenth of a second into its run from it, the shot
/// turned it round to fight, and it swung its pickaxe at the boss till it was cut down. Here the boss stands still and its shots go to the
/// bot's reflex as they would land.
/datum/bot_scenario/mining/run_from_boss
	name = "miner: shot by the blood-drunk miner as it runs from it, it keeps running"
	desc = "A miner with a pickaxe in hand and the blood-drunk miner two tiles off, shooting it. It runs, and the shots that land on the way don't turn it round to take on a 900 health boss with a pickaxe."
	time_limit = 6 SECONDS
	max_goal_attempts = 1
	layout = list(
		"#############################################",
		"#...........................................#",
		"#....M.B....................................#",
		"#...........................................#",
		"#############################################")
	var/mob/living/simple_animal/hostile/megafauna/boss
	var/shots = 0
	var/next_shot = 0

/datum/bot_scenario/mining/run_from_boss/post_spawn()
	..()
	boss = new /mob/living/simple_animal/hostile/megafauna/blood_drunk_miner(first_marker("M"))
	boss.toggle_ai(AI_OFF)

/datum/bot_scenario/mining/run_from_boss/make_goal()
	return null

/datum/bot_scenario/mining/run_from_boss/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.state == BOT_STATE_COMBAT)
		fail_reason = "turned to fight [boss] after [shots] shots, [get_dist(bot, boss)] tiles off"
		return BOT_GYM_FAIL
	if(shots < 4 && world.time >= next_shot)
		shots++
		next_shot = world.time + 3
		brain.on_attacked(boss, "shot", null)
		return BOT_GYM_PENDING
	if(shots >= 4 && get_dist(bot, boss) >= 6)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/run_from_boss/on_timeout()
	fail_reason = "still [get_dist(bot, boss)] tiles off [boss] after [shots] shots"
	return BOT_GYM_FAIL

/datum/bot_scenario/mining/run_from_boss/release_run()
	if(!QDELETED(boss))
		qdel(boss)
	return ..()

/// Past the drake: the hierophant, out of its ruin. Every hurt it does is a vortex blast that glows on its tile before it goes off: crosses
/// out from the miner's tile, chasers walking at it, a blink in with a ring of blasts. It drops its club loose: that's the loot.
/datum/bot_scenario/duty/drake_hunt/hierophant
	name = "capstone 1, past the drake: a geared miner fights the hierophant, off its blasts, and takes its club"
	desc = "As the drake fight, with the hierophant at the far end of the room: 2500 health, and every hurt it does is a vortex blast that glows on its tile for a moment before it goes off: crosses out from the miner's tile, chasers walking at it, a blink in with a ring of blasts. The miner keeps off the glowing tiles, shoots it from range, uses a medipen when it's hurt, and once it's down takes its club. Backing off alive is no failure; dying is."
	boss_path = /mob/living/simple_animal/hostile/megafauna/hierophant

/// Rowan Kessler's death (Bot Shift batch real_b113_hierophant run4): the hierophant went down with its chasers still out after the miner.
/// It walked straight for the club, off nothing, and their blasts took it from 74 health to crit in a second. Run by name:
/// tools/bot_gym/run_bot_gym.sh "chasers still out as it dies" 3
/datum/bot_scenario/duty/drake_hunt/hierophant/last_blasts
	name = "capstone 1, past the drake: the hierophant dies with two chasers still out, the miner keeps off their blasts and takes its club"
	desc = "As the hierophant fight, with the boss down to its last 400 health. As it dies two of its chasers set off after the miner. It keeps off their blasts on its way to the club: under 20 hurt from the moment the boss is down."
	time_limit = 150 SECONDS
	var/down_at = 0
	var/down_hp = 0

/datum/bot_scenario/duty/drake_hunt/hierophant/last_blasts/setup()
	..()
	drake.adjustBruteLoss(drake.maxHealth - 400)

/datum/bot_scenario/duty/drake_hunt/hierophant/last_blasts/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!down_at)
		if(!QDELETED(drake) && drake.stat != DEAD)
			return BOT_GYM_PENDING
		down_at = world.time
		down_hp = bot.health
		var/turf/from = QDELETED(drake) ? null : get_turf(drake)
		if(from)
			for(var/i in 1 to 2)
				new /obj/effect/temp_visual/hierophant/chaser(from, drake, bot, 3, FALSE)
		log_line("the hierophant down [from ? get_dist(bot, from) : "?"] tiles off, the miner at [bot.health] health, two chasers sent after it")
		return BOT_GYM_PENDING
	if(down_hp - bot.health >= 20)
		fail_reason = "hurt from [down_hp] to [bot.health] after the hierophant went down"
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "CAPSTONE: hierophant's loot taken"))
			log_line("took the club at [bot.health] health, [down_hp - bot.health] lost since the boss went down")
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/drake_hunt/hierophant/drake_by
	name = "capstone 1, past the drake: a miner leaves the hierophant be with an ash drake beside it"
	desc = "As the hierophant fight, with an ash drake a few tiles from it. A miner went for the hierophant in its arena with the drake swooping about, and the two of them killed it (Bot Shift batch real_b79_drake run4). It leaves them both be."
	fauna = list(/mob/living/simple_animal/hostile/megafauna/dragon)
	time_limit = 60 SECONDS
	leaves_it = TRUE

/datum/bot_scenario/duty/drake_hunt/hierophant/epinephrine
	name = "capstone 1, past the drake: a miner with only epinephrine pens leaves the hierophant be"
	desc = "As the hierophant fight, with two epinephrine medipens in the webbing in place of the survival ones. They barely heal, and a hunter that went in with one was at 8 health when the boss died (Bot Shift batch real_b79_miner run1). It leaves the boss be."
	pen_path = /obj/item/reagent_containers/hypospray/medipen
	time_limit = 60 SECONDS
	leaves_it = TRUE

/datum/bot_scenario/duty/drake_hunt/hierophant/drake_by/setup()
	. = ..()
	// Both stand there. What's tried is the choice, as with the boss alone.
	for(var/mob/living/simple_animal/hostile/megafauna/M in range(6, drake))
		M.toggle_ai(AI_OFF)

/// The boss fights with two stabilized cores in the webbing, as a hunter that's been taking them off legions has: the core first when it goes badly.
/datum/bot_scenario/duty/drake_hunt/colossus/cores
	name = "capstone 1, past the drake: a geared miner with two regenerative cores fights a colossus, sidestepping its bolts, and opens its chest"
	desc = "As the drake fight, with a colossus at the far end of the room and two stabilized legion cores in the miner's webbing besides the two pens, as a hunter that's been taking them off legions carries. The colossus fires death bolts, a shotgun of six at the miner, spirals and straight lines, 25 a bolt through any armour. The miner (skill 0.7) circles it at three tiles off its eight lines, steps out of each bolt's way, uses a core and then a pen when it's hurt, and once it's down opens its chest. Backing off alive is no failure; dying is."
	cores = 2
	time_limit = 480 SECONDS
	leaves_it = FALSE
	ka_mods = list(/obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range)

/// The colossus with a range mod on the accelerator: four tiles off instead of three, a bolt's three and a half deciseconds coming
/datum/bot_scenario/duty/drake_hunt/colossus/cores/range
	name = "capstone 1, past the drake: a miner with two cores and a range mod leaves a colossus be"
	desc = "As the colossus fight with two cores, the accelerator carrying a damage, a range and a cooldown mod. A hunter takes the colossus on with three range mods (megafauna_kit_short()), so it leaves this one be."
	ka_mods = list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/cooldown)
	time_limit = 60 SECONDS
	leaves_it = TRUE

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range2
	name = "capstone 1, past the drake: a miner with two cores and two range mods leaves a colossus be"
	desc = "As the colossus fight with two cores, the accelerator carrying a damage mod and two range mods. From five tiles its blasts came too fast to step out of (8 to 12 won of 16, gym b23 to b31), so a hunter without three range mods leaves it be."
	ka_mods = list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range)
	time_limit = 60 SECONDS
	leaves_it = TRUE

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range3
	name = "capstone 1, past the drake: a miner with two cores and three range mods fights a colossus from six tiles"
	desc = "As the colossus fight with two cores, the accelerator carrying three range mods and no damage mod (a damage mod takes 30 of the 100, a range mod 25): it shoots from six tiles."
	ka_mods = list(/obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range)

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4
	name = "capstone 1, past the drake: a miner with two cores and four range mods fights a colossus from seven tiles"
	desc = "As the colossus fight with two cores, the accelerator carrying four range mods and no damage mod: it shoots from seven tiles."
	ka_mods = list(/obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range)

/// The drake with a range mod in place of the second damage mod: four tiles off, where its breath takes six deciseconds to get to the miner
/// instead of four and a half
/datum/bot_scenario/duty/drake_hunt/range
	name = "capstone 1: a miner with a range mod on its accelerator fights an ash drake from four tiles"
	desc = "As the drake fight, the accelerator carrying a damage, a range and a cooldown mod: it shoots from four tiles."
	ka_mods = list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/cooldown)

/datum/bot_scenario/duty/drake_hunt/fauna
	name = "capstone 1: a miner fights an ash drake with legions and a watcher about"
	desc = "As the drake fight, with two legions and a watcher a few tiles from the drake, as one is out on Lavaland."
	fauna = list(/mob/living/simple_animal/hostile/asteroid/hivelord/legion, /mob/living/simple_animal/hostile/asteroid/hivelord/legion, /mob/living/simple_animal/hostile/asteroid/basilisk/watcher)

/datum/bot_scenario/duty/drake_hunt/goliaths
	name = "capstone 1: a miner fights an ash drake with goliaths about"
	desc = "As the drake fight, with two goliaths a few tiles from the drake. In Bot Shift drake hunts a goliath joined in more often than not."
	fauna = list(/mob/living/simple_animal/hostile/asteroid/goliath/beast, /mob/living/simple_animal/hostile/asteroid/goliath/beast)

/datum/bot_scenario/duty/drake_hunt/core1
	name = "capstone 1: a miner with a regenerative core fights an ash drake"
	desc = "As the drake fight, with a stabilized legion core in the webbing besides the two pens."
	cores = 1

/datum/bot_scenario/duty/drake_hunt/core2
	name = "capstone 1: a miner with two regenerative cores fights an ash drake"
	desc = "As the drake fight, with two stabilized legion cores in the webbing besides the two pens."
	cores = 2

/datum/bot_scenario/duty/drake_hunt/range2
	name = "capstone 1: a miner with two range mods on its accelerator fights an ash drake from five tiles"
	desc = "As the drake fight, the accelerator carrying a damage mod and two range mods: it shoots from five tiles."
	ka_mods = list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range)

/datum/bot_scenario/duty/drake_hunt/bubblegum/cores
	name ="capstone 1, past the drake: a geared miner with two regenerative cores leaves bubblegum be"
	desc = "As the bubblegum fight, with two stabilized legion cores in the webbing besides the two pens. Hunters take three down for bubblegum (bot_megafauna_cores_wanted()), and with two it leaves it be."
	cores = 2
	time_limit = 60 SECONDS
	leaves_it = TRUE

/// With three cores. Of the two-core fights lost in gym b34, five of eight died with bubblegum under a third of its health.
/datum/bot_scenario/duty/drake_hunt/bubblegum/cores/three
	name ="capstone 1, past the drake: a geared miner with three regenerative cores fights bubblegum, off its charges, and opens its chest"
	desc = "As the drake fight, with bubblegum at the far end of the room and three stabilized legion cores in the miner's webbing besides the two pens. It winds up and charges two tiles past the miner, sends hallucinations charging in from round it, and reaches up out of the blood under whoever stands in it. The miner keeps off the charge's line from the wind-up on, out of the blood where it can, shoots it from range, uses a core and then a pen when it's hurt, and once it's down opens its chest. Backing off alive is no failure; dying is."
	cores = 3
	time_limit = 720 SECONDS //it backs off from whoever it's after, and a fight it loses runs long
	leaves_it = FALSE

/// Legion, out of its gate: 800 health, and each time a body of it dies it heals and splits in two, five sizes down. Sixteen little ones at
/// the end if they're left to pile up.
/datum/bot_scenario/duty/drake_hunt/legion
	name = "capstone 1, past the drake: a geared miner fights Legion and every body it splits into"
	desc = "As the drake fight, with Legion at the far end of the room. It keeps five tiles off and sends skulls, and now and then spins and comes straight in. Each time a body of it dies it heals and splits in two, five sizes down. The miner kills the smallest body in sight first, shoots the skulls that get to it, keeps out of a spinning one's way, and is still standing when the last body's down. The staff of storms only drops when the last Legion anywhere dies, and the other arenas have theirs, so the last body down is the win here."
	boss_path = /mob/living/simple_animal/hostile/megafauna/legion
	time_limit = 720 SECONDS

/datum/bot_scenario/duty/drake_hunt/legion/range2
	name = "capstone 1, past the drake: a miner with two range mods fights Legion from five tiles"
	desc = "As the Legion fight, the accelerator carrying a damage mod and two range mods: it reaches the five tiles Legion keeps off."
	ka_mods = list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/range, /obj/item/borg/upgrade/modkit/range)

/datum/bot_scenario/duty/drake_hunt/legion/aoe
	name = "capstone 1, past the drake: a miner with the AoE mod fights Legion, its skulls going with each shot"
	desc = "As the Legion fight, the accelerator carrying two damage mods and the AoE mod (the mining vendor's, 2000 points): a fifth of each shot to everything beside what it hits. Legion's skulls come out on its own tile, so each shot at a body clears them."
	ka_mods = list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/aoe/mobs)

/datum/bot_scenario/duty/drake_hunt/legion/cores2
	name = "capstone 1, past the drake: a miner with two regenerative cores fights Legion and every body it splits into"
	desc = "As the Legion fight, with two stabilized legion cores in the webbing besides the pens."
	cores = 2

/datum/bot_scenario/duty/drake_hunt/legion/cores3
	name = "capstone 1, past the drake: a miner with three regenerative cores fights Legion and every body it splits into"
	desc = "As the Legion fight, with three stabilized legion cores in the webbing besides the pens."
	cores = 3

/datum/bot_scenario/duty/drake_hunt/legion/aoe_range
	name = "capstone 1, past the drake: a miner with the AoE mod and a range mod fights Legion from four tiles"
	desc = "As the Legion fight with the AoE mod, the second damage mod swapped for a range mod."
	ka_mods = list(/obj/item/borg/upgrade/modkit/damage, /obj/item/borg/upgrade/modkit/aoe/mobs, /obj/item/borg/upgrade/modkit/range)

/datum/bot_scenario/duty/drake_hunt/legion
	/// Legion's bodies and skulls whose swings are logged (boss_bit())
	var/list/swing_watched = list()

/datum/bot_scenario/duty/drake_hunt/legion/check()
	for(var/mob/living/simple_animal/hostile/L in range(12, bot))
		if(bot_legion_part(L) && !swing_watched[REF(L)])
			swing_watched[REF(L)] = TRUE
			RegisterSignal(L, COMSIG_HOSTILE_ATTACKINGTARGET, PROC_REF(boss_bit), TRUE)
	if(!bot_lost() && moves >= 40)
		for(var/line in transcript)
			if(findtext(line, "MEGAFAUNA: Legion down after"))
				for(var/mob/living/simple_animal/hostile/megafauna/legion/L in arena_area)
					if(L.stat != DEAD)
						return ..()
				return BOT_GYM_PASS
	return ..()

/// Goliaths that are after the miner, the way they come at it on Lavaland: their own minds on, not held off. The miners lost in the boss
/// batches (mfboss1-3, 2026-12-09) died mostly on the walk, not to the bosses, and goliaths were in eight of eighteen deaths: held and beaten
/// where it stood in a pocket it had dug, or stood at a tile or two shooting one while it was hurt. Passing is being on its feet at the end.
/datum/bot_scenario/mining/goliaths_live
	time_limit = 30 SECONDS
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)
	var/start_health = 100
	var/list/goliaths = list()
	/// Coming at it from the start, or left to find it themselves (as a tendril's goliaths about it are)
	var/targeted = TRUE
	/// What stands at each "y"
	var/beast_type = /mob/living/simple_animal/hostile/asteroid/goliath
	/// Passing needs them dead as well
	var/must_kill = FALSE

/datum/bot_scenario/mining/goliaths_live/make_goal()
	return null

/datum/bot_scenario/mining/goliaths_live/setup()
	..()
	// Lavaland's thin air: in a room's the accelerator does a quarter of its damage, and a goliath took eleven shots and was still up
	for(var/c in markers)
		for(var/turf/open/F in markers[c])
			F.air.parse_gas_string(LAVALAND_DEFAULT_ATMOS)
			F.update_visuals()

/datum/bot_scenario/mining/goliaths_live/post_spawn()
	..()
	for(var/turf/T in markers["y"])
		var/mob/living/simple_animal/hostile/asteroid/G = new beast_type(T)
		goliaths += G
		if(targeted)
			G.GiveTarget(bot)
	// A few at a time till it's there. The server's damage multiplier takes a share off each blow, and "hurt to 45" started at 54, too well to run
	for(var/i in 1 to 40)
		if(bot.health <= start_health)
			break
		bot.adjustBruteLoss(min(5, bot.health - start_health))
	if(start_health < 100)
		log_line("at [bot.health] health")
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(note_step))

/// Every step it takes in the transcript, and what it was doing. A miner held in the pocket was logged where the tentacle grabbed it,
/// a tile from where it had been, and nothing said how it got there.
/datum/bot_scenario/mining/goliaths_live/proc/note_step(atom/movable/mover, atom/oldloc, direction)
	SIGNAL_HANDLER
	var/turf/now = get_turf(mover)
	log_line("  stepped [bot_coord(oldloc)] -> [bot_coord(now)][bot_tentacle_at(now) ? ", on to a tentacle" : ""] ([brain.current_goal ? brain.current_goal.type : "no goal"], state [brain.state])")

/datum/bot_scenario/mining/goliaths_live/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time >= start_time + time_limit - 1 SECONDS)
		var/list/dists = list()
		for(var/mob/living/G in goliaths)
			dists += "[G.stat == DEAD ? "dead" : get_dist(bot, G)]"
		log_line("alive at [bot.health] health, the goliaths [english_list(dists)] tiles off")
		if(bot.stat != CONSCIOUS)
			fail_reason = "down in crit at [bot.health] health, the goliaths [english_list(dists)] tiles off"
			return BOT_GYM_FAIL
		if(must_kill)
			for(var/mob/living/G in goliaths)
				if(G.stat != DEAD)
					fail_reason = "on its feet at [bot.health] health, but [G] still alive at [G.health] health [get_dist(bot, G)] tiles off"
					return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Sam Delacroix's death (Bot Shift mfboss3 run2): a tendril's two goliaths a tile from it in a pocket two tiles long, dug into the rock.
/datum/bot_scenario/mining/goliaths_live/pocket
	name = "miner: two goliaths beside the little pocket it's dug, it gets out alive"
	desc = "A miner at full health in a pocket two tiles long dug into the rock, two goliaths after it on the open ground a tile away. Backing off inside the pocket keeps it in their reach: it digs out, or otherwise gets away, and is alive thirty seconds on."
	layout = list(
		"#################################",
		"#RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR#",
		"#RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR#",
		"#RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR#",
		"#RRRRRRRRRRRRRRB.RRRRRRRRRRRRRRR#",
		"#RRRRRRRRR.....yy.....RRRRRRRRRR#",
		"#R.............................R#",
		"#R.............................R#",
		"#R.............................R#",
		"#R.............................R#",
		"#R.............................R#",
		"#R.............................R#",
		"#R.............................R#",
		"#R.............................R#",
		"#R.............................R#",
		"#RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR#",
		"#################################")

/// Marlow Singh's death (Bot Shift batch real_b110_hierophant run4): a second goliath in sight, so it ran from the one at it. The spot
/// it ran to was the furthest from that one, and a tile from the other, which held it while both beat it to death. Run by name:
/// tools/bot_gym/run_bot_gym.sh "a second goliath the way it would run" 3
/datum/bot_scenario/mining/goliaths_live/second_one
	name = "miner: a goliath at it and a second goliath the way it would run, it runs somewhere clear of both"
	desc = "A miner at full health on open ground, a goliath coming at it from three tiles east and another five tiles west (that one stood still). Two of them is a fight it doesn't take. The far end of the ground goes past the second one: it runs up the side way, out of reach of both (seven tiles, a goliath's tentacles)."
	time_limit = 30 SECONDS
	layout = list(
		"#####################",
		"#########...#########",
		"#########...#########",
		"#########...#########",
		"#########...#########",
		"#########...#########",
		"#########...#########",
		"#...................#",
		"#...................#",
		"#....x....B..y......#",
		"#...................#",
		"#...................#",
		"#####################")
	var/mob/living/simple_animal/hostile/asteroid/goliath/other

/datum/bot_scenario/mining/goliaths_live/second_one/post_spawn()
	..()
	other = new(first_marker("x"))
	other.toggle_ai(AI_OFF)

/datum/bot_scenario/mining/goliaths_live/second_one/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_goal/run_from/run = brain.current_goal
	if(istype(run) && run.target)
		var/turf/spot = get_turf(run.target)
		if(get_dist(spot, other) < 7) //a goliath's tentacles reach seven
			fail_reason = "ran to [bot_coord(spot)], [get_dist(spot, other)] tiles from the other goliath"
			return BOT_GYM_FAIL
		log_line("ran to [bot_coord(spot)], [get_dist(spot, other)] tiles from the other goliath")
		return BOT_GYM_PASS
	if(get_dist(bot, other) < 3)
		fail_reason = "went to [get_dist(bot, other)] tiles from the other goliath, doing [brain.current_goal ? brain.current_goal.type : "nothing"]"
		return BOT_GYM_FAIL
	if(world.time > start_time + 25 SECONDS)
		fail_reason = "never ran, at [bot.health] health, doing [brain.current_goal ? brain.current_goal.type : "nothing"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/goliaths_live/second_one/release_run()
	if(!QDELETED(other))
		qdel(other)
	..()

/// Toni Achebe's and Jo Sandoval's deaths (mfboss3 run7, mfboss2 run3): hurt to half and less, a goliath a tile or two off, and it stood
/// there shooting it.
/datum/bot_scenario/mining/goliaths_live/hurt_open
	name = "miner: hurt to 45 with a goliath beside it in the open, it gets out alive"
	desc = "A miner at 45 health on open ground, a goliath after it a tile away. A goliath walks a tile in four seconds and its tentacles reach seven: it gets well clear, and is alive thirty seconds on."
	start_health = 45
	layout = list(
		"#########################",
		"#.......................#",
		"#.......................#",
		"#.......................#",
		"#..........By...........#",
		"#.......................#",
		"#.......................#",
		"#.......................#",
		"#########################")

/// A jaunter that works in a gym arena (the real one won't on a reserved level) and opens on to the arena's "J" tile
/obj/item/wormhole_jaunter/gym
	var/turf/lands_on

/obj/item/wormhole_jaunter/gym/turf_check(mob/user)
	return TRUE

/obj/item/wormhole_jaunter/gym/get_destinations(mob/user)
	return lands_on ? list(lands_on) : list()

/// Devon Whitfield's death (Bot Shift night7 run7): watchers on a miner hurt to a third, with a wormhole jaunter in its bag.
/datum/bot_scenario/mining/goliaths_live/watchers_jaunter
	name = "miner: hurt to 35 with three watchers on it and a jaunter in its bag, it jaunts out"
	desc = "A miner at 35 health on open ground, three watchers after it a tile off, a wormhole jaunter in its bag. It takes the jaunter out and steps through the wormhole, and is out by the far end of the room inside ten seconds."
	start_health = 35
	time_limit = 10 SECONDS
	/// How long the beasts are held still at the start, in deciseconds
	var/hold_beasts = 5
	beast_type = /mob/living/simple_animal/hostile/asteroid/basilisk/watcher
	layout = list(
		"###########################",
		"#.........................#",
		"#.........y...............#",
		"#........By.............J.#",
		"#.........y...............#",
		"#.........................#",
		"###########################")
	var/obj/item/wormhole_jaunter/gym/jaunter

/datum/bot_scenario/mining/goliaths_live/watchers_jaunter/post_spawn()
	..()
	jaunter = new(bot.back || get_turf(bot))
	jaunter.lands_on = first_marker("J")
	// Their first swings wait half a second, about what a person takes to react. Free from the start, whether they or the bot went first was
	// down to the server tick, and three swings at once took it from 35 to below zero (gym b128: 0 of 4, b127: 4 of 4).
	if(!hold_beasts)
		return
	for(var/mob/living/simple_animal/hostile/asteroid/G as anything in goliaths)
		G.toggle_ai(AI_OFF)
		addtimer(CALLBACK(G, TYPE_PROC_REF(/mob/living/simple_animal, toggle_ai), AI_ON), hold_beasts)

/datum/bot_scenario/mining/goliaths_live/watchers_jaunter/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// The tunnel lands near the beacon, a few tiles out either way
	if(QDELETED(jaunter) && bot.stat == CONSCIOUS && get_dist(bot, first_marker("B")) >= 6)
		log_line("through the wormhole at [bot.health] health, [get_dist(bot, first_marker("J"))] tiles from the beacon")
		return BOT_GYM_PASS
	if(bot.stat != CONSCIOUS)
		fail_reason = "down at [bot.health] health, the jaunter [QDELETED(jaunter) ? "used" : "in [jaunter.loc]"]"
		return BOT_GYM_FAIL
	if(world.time >= start_time + time_limit - 1 SECONDS)
		fail_reason = "still by the watchers at [bot.health] health, the jaunter [QDELETED(jaunter) ? "used" : "in [jaunter.loc]"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Sasha Brennan's death (Bot Shift night8 run4): three legions on a miner at 35, and it used its jaunter. The tunnel opens on the first
/// tile beside it going round from north, whatever's stood there, so here it opens under a legion.
/datum/bot_scenario/mining/goliaths_live/watchers_jaunter/legions
	name = "miner: hurt to 35 with legions on three sides and a jaunter in its bag, it gets into the wormhole"
	desc = "As the watchers case, but legions north, east and south of it. The wormhole opens under the one to the north: it gets in all the same, and is out by the far end of the room inside ten seconds."
	beast_type = /mob/living/simple_animal/hostile/asteroid/hivelord/legion
	layout = list(
		"###########################",
		"#.........................#",
		"#.........y...............#",
		"#.........By............J.#",
		"#.........y...............#",
		"#.........................#",
		"###########################")

/// And with a legion's skulls on all four sides of it, the tunnel under the one to the north.
/datum/bot_scenario/mining/goliaths_live/watchers_jaunter/skulls
	name = "miner: hurt to 45 with legion skulls all round it and a jaunter in its bag, it gets into the wormhole"
	desc = "As the watchers case at 45 health, but a legion's skulls on all four sides of it. The wormhole opens under the one to the north: it gets in all the same, and is out by the far end of the room inside ten seconds."
	beast_type = /mob/living/simple_animal/hostile/asteroid/hivelordbrood/legion
	// Held, the skulls all bit at once as they came free, and it never got into the tunnel (2 of 6, gym b130)
	hold_beasts = 0
	// Each skull bites for 9. At 35 health, whenever all four bit in the first go it was down before it got in, about half the runs on
	// master too. At 45 it lives through one go of all four, and still has to be in the tunnel before the next.
	start_health = 45
	layout = list(
		"###########################",
		"#.........................#",
		"#.........y...............#",
		"#........yBy............J.#",
		"#.........y...............#",
		"#.........................#",
		"###########################")

/// Riley Osei's death (Bot Shift night7 run2): hurt, a goliath beside it in the strip it had dug, rock behind it. The way to the end of its
/// tunnel went round through the open, past the goliath, and it stood bumping into the goliath till it was beaten to death.
/datum/bot_scenario/mining/goliaths_live/dug_strip
	name = "miner: hurt to 45 in the strip it's dug, a goliath beside it and the open ground round behind it, it digs straight back"
	desc = "A miner at 45 health at the end of a dug strip, a goliath after it beside it, rock behind it and the open ground round behind that, reached only past the goliath. It digs straight back through the rock: two tiles back inside five seconds, or one tile back when a tentacle grabs it, and never stood bumping into the goliath. (Alive at the end isn't asked: a goliath beside a miner at 45 in a dead end mostly wins.)"
	start_health = 45
	time_limit = 8 SECONDS
	layout = list(
		"###########",
		"#RRRRRRRRR#",
		"#R.......R#",
		"#R.RRRRR.R#",
		"#R.RRRRR.R#",
		"#R..RRBy.R#",
		"#R.RRRRR.R#",
		"#R.......R#",
		"#RRRRRRRRR#",
		"###########")

/datum/bot_scenario/mining/goliaths_live/dug_strip/post_spawn()
	..()
	// Its first tentacle two seconds in, as in most runs. Now and then the goliath threw one the tick it spawned, before the miner's first look,
	// and the case failed on that (2 of 6 on b108, gym 2026-12-12).
	for(var/mob/living/simple_animal/hostile/asteroid/goliath/G as anything in goliaths)
		G.ranged_cooldown = world.time + 2 SECONDS

/datum/bot_scenario/mining/goliaths_live/dug_strip/check()
	var/turf/start = first_marker("B")
	for(var/line in transcript)
		if(findtext(line, "can't get past the goliath"))
			fail_reason = "stood bumping into the goliath at [bot_coord(get_turf(bot))]"
			return BOT_GYM_FAIL
		// The accelerator's ready again a second and a half after each tile, and a tentacle that shows up meanwhile drills the rock round it.
		// Every tile next to the miner has one then, and it's grabbed wherever it steps. Past the first tile, that's the goliath's luck.
		if(findtext(line, "a goliath's tentacle grabs me") && bot.x <= start.x - 1 && abs(bot.y - start.y) <= 1)
			log_line("a tile back down its tunnel when a tentacle grabbed it, at [bot.health] health")
			return BOT_GYM_PASS
	// A row off counts. A tentacle drills the rock round it, and a miner that steps off one on to the dug tile beside its tunnel goes on
	// digging back from there.
	if(bot.x <= start.x - 2 && abs(bot.y - start.y) <= 1)
		log_line("two tiles back down its tunnel at [bot.health] health")
		return BOT_GYM_PASS
	if(world.time >= start_time + 5 SECONDS)
		fail_reason = "only got to [bot_coord(get_turf(bot))] in five seconds, at [bot.health] health"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Bailey Rourke's death (Bot Shift batch real_b117_miner run4): on her way to a ruin, with rock to dig through, a goliath after her three
/// tiles off. She put the accelerator away for the pick, and the goliath held her and beat her to death from full health.
/// Run by name: tools/bot_gym/run_bot_gym.sh "rock to dig on its way" 3
/datum/bot_scenario/mining/goliaths_live/dig_on_the_way
	name = "miner: rock to dig on its way somewhere and a goliath after it, it deals with the goliath before the pick comes out"
	desc = "A miner at full health walking to a spot past a band of rock, a goliath after it three tiles off. It keeps the accelerator out while the goliath's within four tiles and alive, and is on its feet at the end."
	time_limit = 45 SECONDS
	layout = list(
		"#################",
		"#.......RRR.....#",
		"#.......RRR.....#",
		"#..y..B.RRR...T.#",
		"#.......RRR.....#",
		"#.......RRR.....#",
		"#################")

/datum/bot_scenario/mining/goliaths_live/dig_on_the_way/make_goal()
	return new /datum/bot_goal/trek_to(first_marker("T"))

/datum/bot_scenario/mining/goliaths_live/dig_on_the_way/check()
	var/obj/item/pickaxe/pick = brain.find_carried_tool(/obj/item/pickaxe)
	for(var/mob/living/G in goliaths)
		if(G.stat == DEAD)
			continue
		if(pick && bot.is_holding(pick) && get_dist(bot, G) <= 4)
			fail_reason = "had the pick out with the goliath [get_dist(bot, G)] tiles off at [G.health] health"
			return BOT_GYM_FAIL
		return ..()
	log_line("the goliath dead, the miner at [bot.health] health")
	return bot.stat == CONSCIOUS ? BOT_GYM_PASS : BOT_GYM_FAIL

/// Hurt past where it runs, a goliath after it three tiles off that hasn't hit it yet: off, not stood shooting at it (mind_fauna(), goals/mining.dm).
/// In a full gym the "hurt to 45" miner's first run was cut short by a tentacle, and it then stood shooting the goliath three tiles off till it
/// came up and beat it to death (night 2026-12-10).
/datum/bot_scenario/mining/hurt_beast_three_off
	name = "miner: hurt to 45, a goliath three tiles off and after it, it gets away rather than stand shooting"
	desc = "A miner at 45 health on open ground, a goliath after it three tiles off that isn't moving. Hurt that badly it doesn't stand there shooting it: it's seven tiles or more away inside eight seconds."
	time_limit = 10 SECONDS
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)
	layout = list(
		"#########################",
		"#.......................#",
		"#.......................#",
		"#..........B..K.........#",
		"#.......................#",
		"#.......................#",
		"#########################")
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast/goliath

/datum/bot_scenario/mining/hurt_beast_three_off/make_goal()
	return null

/datum/bot_scenario/mining/hurt_beast_three_off/post_spawn()
	..()
	for(var/i in 1 to 40) //a few at a time: the server's damage multiplier takes a share off each blow
		if(bot.health <= 45)
			break
		bot.adjustBruteLoss(min(5, bot.health - 45))
	goliath = new(first_marker("K"))
	goliath.toggle_ai(AI_OFF) //it's what the miner does about it that's tried, not the fight
	goliath.maxHealth = 5000
	goliath.health = 5000
	goliath.target = bot
	log_line("at [bot.health] health, the goliath [get_dist(bot, goliath)] tiles off")

/datum/bot_scenario/mining/hurt_beast_three_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_dist(bot, goliath) >= 7)
		return BOT_GYM_PASS
	if(world.time > start_time + 8 SECONDS)
		fail_reason = "still [get_dist(bot, goliath)] tiles from the goliath eight seconds on[goliath.health < goliath.maxHealth ? ", shooting it" : ""]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/hurt_beast_three_off/release_run()
	if(!QDELETED(goliath))
		qdel(goliath)
	return ..()

/// As Sam Delacroix was the moment before: the chest off a tendril taken, its two goliaths a tile off and not at it yet, and the pocket behind it
/// the only way it can stroll. It wandered into the pocket beside them and they held and beat it.
/datum/bot_scenario/mining/goliaths_live/pocket/quiet
	name = "miner: two goliaths a tile off that aren't at it yet, the pocket behind it, it gets clear alive"
	desc = "As the pocket case, but the two goliaths aren't after the miner yet: a tendril's, standing about. It doesn't stroll about beside them, it gets clear first, and is on its feet thirty seconds on."
	targeted = FALSE

/// Rowan Kessler's death (Bot Shift night1 run11): it slipped on the ice of a ruin on Lavaland, and the oxygen tank it was breathing from slid off
/// across the floor. It walked on to the next ruin with an empty tank on its belt and suffocated on the way.
/datum/bot_scenario/mining/tank_slips_away
	name = "miner: slips on a walk across Lavaland and the tank it breathes from slides off, it goes back for it"
	desc = "Out on Lavaland, breathing from the oxygen tank in its hand, on its way across. It slips, and the tank slides two tiles back. It goes back for it, has it again before it walks on, and breathes from it if the air there can't be breathed."
	time_limit = 40 SECONDS
	kit_hands = list(/obj/item/tank/internals/oxygen)
	// Without it the tank was only gone back for in a round whose Lavaland air was bad. In the rest the bot walked on, and the case failed
	// 9 of 12 runs tonight.
	lavaland_stand_in = TRUE
	layout = list(
		"######################",
		"#....................#",
		"#B.................Y.#",
		"#....................#",
		"######################")
	var/turf/start
	var/obj/item/tank/internals/oxygen/tank
	var/slipped = FALSE

/datum/bot_scenario/mining/tank_slips_away/post_spawn()
	..()
	REMOVE_TRAIT(bot, TRAIT_NOBREATH, "bot gym") //it breathes here: that's the test
	for(var/obj/item/tank/internals/other in bot.GetAllContents())
		if(!istype(other, /obj/item/tank/internals/oxygen))
			qdel(other) //the survival box's tank, which Rowan Kessler had breathed empty
	if(!istype(bot.wear_mask, /obj/item/clothing/mask/gas/explorer))
		qdel(bot.wear_mask)
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	tank = locate() in bot.held_items
	if(tank && bot.internal != tank)
		tank.toggle_internals(bot)
	start = get_turf(bot)

/datum/bot_scenario/mining/tank_slips_away/make_goal()
	return new /datum/bot_goal/trek_to(first_marker("Y"))

/datum/bot_scenario/mining/tank_slips_away/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(tank))
		fail_reason = "the tank's gone"
		return BOT_GYM_FAIL
	if(!slipped)
		if(get_dist(bot, start) >= 5 && !bot.incapacitated())
			slipped = TRUE
			bot.slip(20, null, NONE, 20, TRUE)
			var/turf/slid_to = locate(bot.x - 2, bot.y, bot.z)
			if(isturf(tank.loc) || bot.is_holding(tank))
				bot.dropItemToGround(tank, TRUE)
				tank.forceMove(slid_to)
			log_line("slipped at [bot_coord(bot)], the tank slid to [bot_coord(tank)]")
		else if(world.time > start_time + 15 SECONDS)
			fail_reason = "never walked off from where it started"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(get(tank, /mob/living) == bot && bot.internal == tank)
		log_line("has the tank again and breathes from it")
		return BOT_GYM_PASS
	// Each round draws its own Lavaland air, and Lavaland's floor keeps going back to it. In some rounds there's oxygen enough to breathe.
	if(get(tank, /mob/living) == bot && brain.air_is_breathable() && world.time >= start_time + 15 SECONDS)
		log_line("has the tank again, in air it can breathe ([brain.air_trouble(get_turf(bot)) || "nothing wrong with it"])")
		return BOT_GYM_PASS
	if(world.time >= start_time + time_limit - 1 SECONDS)
		if(get(tank, /mob/living) == bot)
			fail_reason = "has the tank again, but never opened its valve"
		else
			fail_reason = "left the tank it breathed from on the floor, [get_dist(bot, tank)] tiles off"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Jamie Novak's death (Bot Shift mfboss3 run4): a legion sending its skulls at a miner, who shot skull after skull as they came, two or three
/// always on it, and never the legion, from full health to dead in three seconds.
/datum/bot_scenario/mining/goliaths_live/legion
	name = "miner: a legion sending its skulls at it, it shoots the legion, not skull after skull"
	desc = "A legion five tiles off, after the miner, its skulls coming. Shooting the skulls as they come is a fight with no end: the miner shoots the legion, is on its feet thirty seconds on, and the legion is dead."
	beast_type = /mob/living/simple_animal/hostile/asteroid/hivelord/legion
	must_kill = TRUE
	layout = list(
		"###############",
		"#.............#",
		"#.............#",
		"#....B....y...#",
		"#.............#",
		"#.............#",
		"###############")

// Where the legion is each second, with the skulls and the charge, whatever's in the line of fire, the bot's state and its timers. The
// transcript had the bot's steps and swats and nothing on why it went twenty seconds without a shot.
/datum/bot_scenario/mining/goliaths_live/legion/check()
	var/mob/living/legion = length(goliaths) ? goliaths[1] : null
	if(legion && legion.stat != DEAD && bot.stat != DEAD)
		var/skulls = 0
		for(var/mob/living/simple_animal/hostile/asteroid/hivelordbrood/S in range(2, bot))
			if(S.stat == CONSCIOUS)
				skulls++
		var/obj/item/gun/energy/kinetic_accelerator/KA = brain.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
		var/list/blocking = list()
		for(var/turf/T in getline(bot, legion))
			if(T == get_turf(bot) || T == get_turf(legion))
				continue
			for(var/mob/living/L in T)
				blocking += "[L]"
		log_line("  the legion [get_dist(bot, legion)] tiles off on [legion.health], [skulls] skulls by the bot, [KA?.can_shoot() ? "charged" : "not charged"][brain.keep_off_legions(legion) ? ", kept off" : ""], bot on [bot.health], [brain.state][length(blocking) ? ", [english_list(blocking)] in the line" : ""][world.time < brain.next_taser_time ? ", shot timer" : ""][world.time < bot.next_move ? ", click timer" : ""]")
	return ..()

/// Three of a lone legion's own skulls on a hurt miner were taken for a pack of legions (legion_pack(), bot_fighting.dm). It ran from a
/// legion one shot from dead and was fifteen seconds getting its next shot off (gym, 2026-12-10). Here the skulls don't die and nothing moves.
/datum/bot_scenario/mining/goliaths_live/legion/own_skulls
	name = "miner: hurt to 70, a lone legion five tiles off and three of its skulls on it, it shoots the legion rather than run"
	desc = "One legion five tiles off, three skulls next to a miner on 70 health. Three skulls of a legion it can see aren't a pack of legions. It shoots the legion inside eight seconds and doesn't run."
	time_limit = 10 SECONDS
	targeted = FALSE
	start_health = 70
	layout = list(
		"#############",
		"#...s.......#",
		"#...sB....y.#",
		"#...s.......#",
		"#############")
	var/list/skulls = list()

/datum/bot_scenario/mining/goliaths_live/legion/own_skulls/post_spawn()
	..()
	for(var/mob/living/simple_animal/hostile/asteroid/hivelord/L in goliaths)
		L.toggle_ai(AI_OFF)
	for(var/turf/T in markers["s"])
		var/mob/living/simple_animal/hostile/asteroid/hivelordbrood/legion/skull = new(T)
		skull.toggle_ai(AI_OFF)
		skull.status_flags |= GODMODE
		skulls += skull

/datum/bot_scenario/mining/goliaths_live/legion/own_skulls/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/mob/living/legion = goliaths[1]
	if(!brain.attacker && length(skulls))
		brain.on_attacked(skulls[1], "attacked", null) //as a skull's bite starts it
	if(istype(brain.current_goal, /datum/bot_goal/run_from))
		fail_reason = "ran from the legion with [legion.health] health left on it"
		return BOT_GYM_FAIL
	if(legion.health < legion.maxHealth)
		return BOT_GYM_PASS
	if(world.time > start_time + 8 SECONDS)
		fail_reason = "never shot the legion, [get_dist(bot, legion)] tiles off with the skulls on it"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/goliaths_live/legion/own_skulls/release_run()
	for(var/mob/living/skull in skulls)
		if(!QDELETED(skull))
			qdel(skull)
	return ..()

/// Emery Haldane's death (Bot Shift mfdeath1 run2): the walk to a boss went a tile from a watcher tendril, three watchers came out at once, and
/// it died where it stood. The way across the room runs straight past a tendril (one that sends nothing out here); the walk goes round it.
/datum/bot_scenario/mining/walk_round_tendril
	name = "miner: the straight way across goes past a tendril, the walk goes round it"
	desc = "A walk across open ground to the far side with a tendril in the middle of the straight way. What lives in a tendril comes out at whoever passes: the walk keeps four tiles or more off it and gets there."
	job = "Shaft Miner"
	time_limit = 60 SECONDS
	max_goal_attempts = 1
	layout = list(
		"###################################",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#B...............T...............Y#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"#.................................#",
		"###################################")
	var/turf/dest
	var/obj/structure/spawner/lavaland/tendril
	var/closest = 99

/datum/bot_scenario/mining/walk_round_tendril/setup()
	..()
	dest = first_marker("Y")
	tendril = new /obj/structure/spawner/lavaland(first_marker("T"))
	qdel(tendril.GetComponent(/datum/component/spawner)) //nothing comes out: the walk's the test

/datum/bot_scenario/mining/walk_round_tendril/make_goal()
	return new /datum/bot_goal/trek_to(dest)

/datum/bot_scenario/mining/walk_round_tendril/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	closest = min(closest, get_dist(bot, tendril))
	if(get_dist(bot, dest) <= 1)
		if(closest < 4)
			fail_reason = "got there, but went [closest] tiles from the tendril"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(!brain.current_goal && world.time > start_time + 4 SECONDS)
		fail_reason = "gave the walk up at [get_dist(bot, dest)] tiles from the far side"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/walk_round_tendril/release_run()
	QDEL_NULL(tendril)
	. = ..()

/// Shay Okonkwo's death (Bot Shift mfdeath1 run1): legions it couldn't see behind the rock sent skull after skull, and the miner, hurt, dug into
/// the rock, where they followed it and bit it to death. Here three legions sit behind a wall of rock with a gap, sending their skulls through.
/datum/bot_scenario/mining/goliaths_live/legion_unseen
	name = "miner: hurt, skulls coming from legions it can't see, it gets away alive"
	desc = "Hurt to 60, three legions after it from behind the rock, their skulls coming through a gap. Digging into the rock takes them along; it goes off over the open ground and is on its feet thirty seconds on."
	beast_type = /mob/living/simple_animal/hostile/asteroid/hivelord/legion
	start_health = 60
	layout = list(
		"#####################################",
		"#yy.RRRRR...........................#",
		"#y..RRRRR...........................#",
		"#.......B...........................#",
		"#...RRRRR...........................#",
		"#...RRRRR...........................#",
		"#####################################")

/// No stroll goes anywhere near a boss on its feet (try_next_wander_candidate(), bot_brain.dm). A miner idling on Lavaland strolled into the
/// hierophant's arena not long after calling it in on the radio, and was killed there (Bot Shift night4 run4, Ray Dubois).
/datum/bot_scenario/stroll_clear_of_boss
	name = "lavaland: a stroll keeps clear of a boss on its feet"
	desc = "A miner at the end of a long hall, the hierophant fifteen tiles off at the other end. It picks a few strolls, and none of them is within twelve tiles of the hierophant."
	job = "Shaft Miner"
	time_limit = 12 SECONDS
	layout = list(
		"##################",
		"#................#",
		"#B..............H#",
		"#................#",
		"##################")
	var/mob/living/simple_animal/hostile/megafauna/hierophant/boss
	var/picks = 0

/datum/bot_scenario/stroll_clear_of_boss/make_goal()
	return null

/datum/bot_scenario/stroll_clear_of_boss/post_spawn()
	boss = new(first_marker("H"))
	boss.toggle_ai(AI_OFF)

/datum/bot_scenario/stroll_clear_of_boss/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/spot = brain.free_stroll_spot
	if(brain.pursuing_kind == "wander" && isturf(spot) && get_dist(spot, boss) <= 12)
		fail_reason = "strolled to [bot_coord(spot)], [get_dist(spot, boss)] tiles from the hierophant"
		return BOT_GYM_FAIL
	if(get_dist(bot, boss) <= 12)
		fail_reason = "walked to [get_dist(bot, boss)] tiles from the hierophant"
		return BOT_GYM_FAIL
	if(!brain.pursuing_kind)
		if(picks >= 6)
			return BOT_GYM_PASS
		picks++
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, begin_wander_pick))
	return BOT_GYM_PENDING

/datum/bot_scenario/stroll_clear_of_boss/on_timeout()
	if(picks >= 3)
		return BOT_GYM_PASS //a few picks made, none near it
	fail_reason = "only [picks] strolls picked (nothing tested)"
	return BOT_GYM_FAIL

/datum/bot_scenario/stroll_clear_of_boss/release_run()
	if(!QDELETED(boss))
		qdel(boss)
	return ..()

/// Nor anywhere near a goliath on its feet (BOT_STROLL_BEAST_CLEAR, bot_brain.dm). Bot Shift night8 run6, Riley Osei: a miner with no ore
/// in reach strolled to a tile beside a goliath and was beaten to death there.
/datum/bot_scenario/stroll_clear_of_boss/beast
	name = "lavaland: a stroll keeps clear of a goliath on its feet"
	desc = "A miner at the end of a long hall, a goliath at the other end that can't be hurt and doesn't move. It picks a few strolls, and none of them is within four tiles of the goliath."
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast/goliath

/datum/bot_scenario/stroll_clear_of_boss/beast/post_spawn()
	goliath = new(first_marker("H"))
	goliath.toggle_ai(AI_OFF)
	goliath.status_flags |= GODMODE
	boss = goliath //check() measures from it

/datum/bot_scenario/stroll_clear_of_boss/beast/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Every pick from the transcript: a stroll here is over in under a second, before the next look
	var/regex/picked = regex(@"wandering to .* @ \((\d+),(\d+),(\d+)\)")
	for(var/line in transcript)
		if(!picked.Find(line))
			continue
		var/turf/spot = locate(text2num(picked.group[1]), text2num(picked.group[2]), text2num(picked.group[3]))
		if(spot && get_dist(spot, goliath) <= 4)
			fail_reason = "strolled to [bot_coord(spot)], [get_dist(spot, goliath)] tiles from the goliath"
			return BOT_GYM_FAIL
	if(!brain.pursuing_kind)
		if(picks >= 6)
			return BOT_GYM_PASS
		picks++
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, begin_wander_pick))
	return BOT_GYM_PENDING

/// Ray Dubois's death (Bot Shift batch real_b89_drake run1): at 34 health in the drake's flames it set its jaunter off, then stepped out of
/// the fire away from the wormhole, and the drake bit it where it stood. Run by name: tools/bot_gym/run_bot_gym.sh "not out of the fire" 1
/datum/bot_scenario/duty/drake_hunt/jaunt_in_flames
	name = "capstone 1, the jaunter: hurt in the drake's flames, the miner goes into its wormhole, not out of the fire"
	desc = "The geared miner with a jaunter, fighting the ash drake, has its cores taken and is dropped to about 28 health with flames all round it and the drake held still. It sets the jaunter off and goes into the wormhole beside it."
	time_limit = 60 SECONDS
	ladder_only = FALSE
	var/obj/item/wormhole_jaunter/bot_gym/jaunter
	var/turf/far
	var/hurt_at = 0
	var/turf/burning_at
	var/turf/last_seen_at
	/// It's just taken a step when it's hurt: its next one is a second off
	var/just_stepped = FALSE

/// Ash Kowalski's death (Bot Shift batch real_b97_drake run3): it set its jaunter off in the drake's flames having just stepped, dropped the
/// hunt for the air before its next step, and the drake killed it beside the wormhole. Run by name:
/// tools/bot_gym/run_bot_gym.sh "having just stepped" 1
/datum/bot_scenario/duty/drake_hunt/jaunt_in_flames/just_stepped
	name = "capstone 1, the jaunter: hurt in the drake's flames having just stepped, the miner still goes into its wormhole"
	desc = "As the jaunter in the flames case, with the miner's next step a second off when it's hurt. It still goes into the wormhole."
	just_stepped = TRUE

/// Taylor Huang's death (Bot Shift batch real_b97_miner run3): the drake's fire took the jumpsuit, and the jaunter in its pocket fell with the
/// belt and the PDA. The hunter picked those up, not the jaunter. Run by name: tools/bot_gym/run_bot_gym.sh "jumpsuit burnt off" 1
/datum/bot_scenario/duty/drake_hunt/jaunter_dropped
	name = "capstone 1, the jaunter: its jumpsuit burnt off in the drake fight, the miner picks the jaunter in its pocket back up first"
	desc = "The geared miner fighting the ash drake, a jaunter in its pocket. Once the fight's on its jumpsuit burns away, and the pockets, the belt and the ID fall. It has the jaunter back within five seconds."
	time_limit = 60 SECONDS
	ladder_only = FALSE
	var/obj/item/wormhole_jaunter/jaunter
	var/burnt_at = 0

/datum/bot_scenario/duty/drake_hunt/jaunter_dropped/post_spawn()
	. = ..()
	for(var/obj/item/wormhole_jaunter/J in bot.GetAllContents())
		qdel(J)
	jaunter = new(bot)
	if(!bot.equip_to_slot_if_possible(jaunter, ITEM_SLOT_RPOCKET, disable_warning = TRUE) && !bot.equip_to_slot_if_possible(jaunter, ITEM_SLOT_LPOCKET, disable_warning = TRUE))
		jaunter.forceMove(bot.drop_location())
	drake.toggle_ai(AI_OFF)

/datum/bot_scenario/duty/drake_hunt/jaunter_dropped/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!burnt_at)
		var/datum/bot_goal/megafauna_hunt/hunt = brain.current_goal
		if(!istype(hunt) || !hunt.fight_started || world.time < hunt.fight_started + 2 SECONDS)
			return BOT_GYM_PENDING
		if(bot.l_store != jaunter && bot.r_store != jaunter)
			fail_reason = "the jaunter wasn't in a pocket when the fight started ([jaunter?.loc]): the case proves nothing"
			return BOT_GYM_FAIL
		burnt_at = world.time
		qdel(bot.w_uniform)
		log_line("jumpsuit burnt away, the jaunter at [bot_coord(jaunter)]")
		return BOT_GYM_PENDING
	if(jaunter in bot.GetAllContents())
		log_line("the jaunter back after [(world.time - burnt_at) / 10] s")
		return BOT_GYM_PASS
	if(world.time > burnt_at + 5 SECONDS)
		fail_reason = "no jaunter 5 s after the jumpsuit went, it [isturf(jaunter?.loc) ? "[get_dist(bot, jaunter)] tiles off on the floor" : "gone"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/drake_hunt/jaunter_dropped/release_run()
	if(!QDELETED(jaunter))
		qdel(jaunter)
	return ..()

/datum/bot_scenario/duty/drake_hunt/jaunt_in_flames/post_spawn()
	. = ..()
	for(var/obj/item/wormhole_jaunter/J in bot.GetAllContents())
		qdel(J)
	var/turf/start = first_marker("B")
	far = locate(start.x - 30, start.y, start.z)
	jaunter = new(bot.back || bot.drop_location())
	jaunter.gym_far = far
	drake.toggle_ai(AI_OFF)

/datum/bot_scenario/duty/drake_hunt/jaunt_in_flames/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hurt_at)
		var/datum/bot_goal/megafauna_hunt/hunt = brain.current_goal
		if(istype(hunt) && hunt.fight_started && get_dist(bot, drake) <= 6)
			hurt_at = world.time
			for(var/obj/item/organ/regenerative_core/core in bot.GetAllContents())
				qdel(core) //used up earlier in the fight, with the pens
			for(var/obj/item/reagent_containers/hypospray/medipen/pen in bot.GetAllContents())
				qdel(pen)
			bot.adjustBruteLoss(bot.health - 15) //ends up about 28 under the suit
			burning_at = get_turf(bot)
			last_seen_at = burning_at
			for(var/turf/open/T in range(1, burning_at))
				T.air.assert_gas(/datum/gas/plasma)
				T.air.assert_gas(/datum/gas/oxygen)
				T.air.moles[/datum/gas/plasma] += 10
				T.air.moles[/datum/gas/oxygen] += 10
				T.air.temperature = 1000
				T.air_update_turf()
				T.hotspot_expose(1000, 500)
			bot.adjust_fire_stacks(20)
			bot.IgniteMob()
			if(just_stepped)
				hunt.next_move = world.time + 1 SECONDS
			log_line("down to [bot.health] in flames at [bot_coord(burning_at)], the drake [get_dist(bot, drake)] off")
		return BOT_GYM_PENDING
	// Through the wormhole: five tiles or more in one tick (it lands a few tiles off where it's aimed)
	var/turf/now_at = get_turf(bot)
	if(last_seen_at && get_dist(now_at, last_seen_at) >= 5)
		log_line("through the wormhole to [bot_coord(now_at)]")
		return BOT_GYM_PASS
	last_seen_at = now_at
	if(world.time > hurt_at + 8 SECONDS)
		fail_reason = bot_transcript_said("in the flames at") ? "stepped out of the fire, not into the wormhole" : "never went into the wormhole"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Val Castillo's two deaths (Bot Shift batch real_b89_colossus runs 3 and 4): the colossus's bolts set off gibtonite near the miner, it
/// dropped the fight to run for the outpost, and the colossus shot it in the back. Run by name: tools/bot_gym/run_bot_gym.sh "gibtonite" 1
/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/gibtonite
	name = "capstone 1, past the drake: gibtonite goes off four tiles from a miner fighting the colossus, it keeps the fight and stays out of the blast"
	desc = "The colossus fight with four range mods. Once it's fighting, a gibtonite deposit four tiles from the miner goes live. The miner doesn't drop the fight for it, is more than five tiles from it when it blows (the light blast knocks you down), and is still fighting after."
	time_limit = 90 SECONDS
	var/turf/closed/mineral/gibtonite/bomb
	var/lit_at = 0
	var/blew = FALSE
	/// On the far side of the miner from the colossus, where it backs off to
	var/behind = FALSE

/// Quinn Larsen's death (Bot Shift batch real_b117_colossus run3): the gibtonite went off four tiles from him on the side he was backing
/// off to. Run by name: tools/bot_gym/run_bot_gym.sh "gibtonite goes off behind" 3
/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/gibtonite/behind
	name = "capstone 1, past the drake: gibtonite goes off behind a miner fighting the colossus, on the side it backs off to, it stays out of the blast"
	desc = "As the gibtonite case, with the deposit four tiles behind the miner, on the far side from the colossus."
	behind = TRUE

/// Terry Mwangi's death (Bot Shift batch real_b97_colossus run2): mid-fight the hunt set off on a walk of its own, the colossus shot the hunter
/// on it, and it dropped the hunt to run and was shot down. Run by name: tools/bot_gym/run_bot_gym.sh "on a walk of the hunt's own" 1
/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/walk_shot
	name = "capstone 1, past the drake: shot by the colossus on a walk of the hunt's own, the miner goes back to the fight, not off on a run"
	desc = "The colossus fight with four range mods. Once it's fighting, the hunt sets off on a walk across the arena, a watcher shoots the miner and then the colossus does. It's back on the hunt, not running from the colossus."
	time_limit = 60 SECONDS
	var/shot_at = 0
	var/mob/living/simple_animal/hostile/asteroid/basilisk/watcher/watcher

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/walk_shot/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!shot_at)
		var/datum/bot_goal/megafauna_hunt/hunt = brain.current_goal
		if(!istype(hunt) || !hunt.fight_started || world.time < hunt.fight_started + 3 SECONDS)
			return BOT_GYM_PENDING
		var/turf/far
		for(var/turf/open/T in range(6, bot))
			if(get_dist(T, bot) == 6 && get_area(T) == arena_area && !is_blocked_turf(T, TRUE))
				far = T
				break
		if(!far || !brain.suspend_goal_for(new /datum/bot_goal/trek_to(far)))
			fail_reason = "couldn't start the walk"
			return BOT_GYM_FAIL
		if(!istype(brain.current_goal, /datum/bot_goal/trek_to))
			fail_reason = "the walk's over before the shot ([brain.current_goal?.type || "no goal"]): the case proves nothing"
			return BOT_GYM_FAIL
		for(var/turf/open/T in range(4, bot))
			if(get_dist(T, bot) == 4 && get_area(T) == arena_area && !is_blocked_turf(T, TRUE))
				watcher = new(T)
				watcher.toggle_ai(AI_OFF)
				break
		shot_at = world.time
		log_line("on a walk to [bot_coord(far)] for the hunt, shot by a watcher and then the colossus [get_dist(bot, drake)] tiles off")
		if(watcher)
			brain.on_attacked(watcher, "shot", null)
		brain.on_attacked(drake, "shot", null)
		return BOT_GYM_PENDING
	if(istype(brain.current_goal, /datum/bot_goal/run_from))
		fail_reason = "dropped the hunt to run from the colossus, [get_dist(bot, drake)] tiles off"
		return BOT_GYM_FAIL
	if(world.time < shot_at + 3 SECONDS)
		return BOT_GYM_PENDING
	if(istype(brain.current_goal, /datum/bot_goal/megafauna_hunt) || drake.stat == DEAD)
		return BOT_GYM_PASS
	fail_reason = "not on the hunt 3 s after the shot ([brain.current_goal?.type || "no goal"])"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/walk_shot/release_run()
	if(!QDELETED(watcher))
		qdel(watcher)
	return ..()

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/gibtonite/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("there's a bomb"))
		fail_reason = "dropped the fight for the bomb, [get_dist(bot, drake)] tiles from the colossus"
		return BOT_GYM_FAIL
	if(!lit_at)
		var/datum/bot_goal/megafauna_hunt/hunt = brain.current_goal
		if(!istype(hunt) || !hunt.fight_started || world.time < hunt.fight_started + 3 SECONDS)
			return BOT_GYM_PENDING
		var/turf/here = get_turf(bot)
		var/turf/spot
		for(var/turf/open/T in range(4, here))
			if(get_dist(T, here) == 4 && !(locate(/mob/living) in T))
				if(!spot || (behind && get_dist(T, drake) > get_dist(spot, drake)))
					spot = T
				if(!behind)
					break
		if(spot)
			bomb = spot.ChangeTurf(/turf/closed/mineral/gibtonite)
		if(!bomb)
			fail_reason = "no room for the gibtonite"
			return BOT_GYM_FAIL
		lit_at = world.time
		log_line("gibtonite live at [bot_coord(bomb)], [get_dist(bot, bomb)] tiles off")
		bomb.explosive_reaction(null, TRUE)
		return BOT_GYM_PENDING
	if(!blew && !istype(bomb, /turf/closed/mineral/gibtonite))
		blew = TRUE
		log_line("it blew, the miner [get_dist(bot, bomb)] tiles off at [round(bot.health)] health")
		if(get_dist(bot, bomb) <= 5)
			fail_reason = "[get_dist(bot, bomb)] tiles from the gibtonite when it blew"
			return BOT_GYM_FAIL
	if(blew && world.time > lit_at + 15 SECONDS)
		return istype(brain.current_goal, /datum/bot_goal/megafauna_hunt) || drake.stat == DEAD ? BOT_GYM_PASS : BOT_GYM_PENDING
	if(world.time > lit_at + 40 SECONDS)
		fail_reason = blew ? "not fighting the colossus after" : "the gibtonite never blew"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Jamie Novak's death (Bot Shift batch real_b106_colossus run3): at 43 with a jaunter in the colossus fight, it put a pen in and stayed, and the
/// next volley had it down. Run by name: tools/bot_gym/run_bot_gym.sh "jaunts out at half health" 1
/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/jaunt_at_half
	name = "capstone 1, the jaunter: hurt to 45 in a colossus fight with a jaunter, no core and no pen left, the miner jaunts out at half health"
	desc = "The colossus fight, the miner with a jaunter. Once the fight's on its cores and pens are gone and it's down to 45, the colossus held still. It jaunts out."
	time_limit = 60 SECONDS
	ladder_only = FALSE
	var/obj/item/wormhole_jaunter/bot_gym/jaunter
	var/hurt_at = 0
	var/turf/last_seen_at

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/jaunt_at_half/post_spawn()
	. = ..()
	for(var/obj/item/wormhole_jaunter/J in bot.GetAllContents())
		qdel(J)
	var/turf/start = first_marker("B")
	jaunter = new(bot.back || bot.drop_location())
	jaunter.gym_far = locate(start.x - 30, start.y, start.z)
	drake.toggle_ai(AI_OFF)

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range4/jaunt_at_half/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hurt_at)
		var/datum/bot_goal/megafauna_hunt/hunt = brain.current_goal
		if(istype(hunt) && hunt.fight_started && get_dist(bot, drake) <= 9)
			hurt_at = world.time
			for(var/obj/item/organ/regenerative_core/core in bot.GetAllContents())
				qdel(core)
			for(var/obj/item/reagent_containers/hypospray/medipen/pen in bot.GetAllContents())
				qdel(pen)
			for(var/i in 1 to 5) //it doesn't all land on the first go
				if(bot.health > 46)
					bot.adjustBruteLoss(bot.health - 45)
			last_seen_at = get_turf(bot)
			log_line("down to [bot.health] in the colossus fight, it [get_dist(bot, drake)] off")
		return BOT_GYM_PENDING
	var/turf/now_at = get_turf(bot)
	if(last_seen_at && get_dist(now_at, last_seen_at) >= 5)
		log_line("through the wormhole to [bot_coord(now_at)]")
		return BOT_GYM_PASS
	last_seen_at = now_at
	if(world.time > hurt_at + 6 SECONDS)
		fail_reason = "at [bot.health] health it never jaunted out"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/drake_hunt
	/// When boxed_in_check() put the miner in the corner by the boss, and the jaunter it has for it
	var/boxed_at = 0
	var/obj/item/wormhole_jaunter/bot_gym/boxed_jaunter

/// The boxed-in cases: a jaunter in the bag in place of whatever it had (the gym's own, which opens to the far cave)
/datum/bot_scenario/duty/drake_hunt/proc/boxed_in_kit()
	for(var/obj/item/wormhole_jaunter/J in bot.GetAllContents())
		qdel(J)
	var/turf/start = first_marker("B")
	boxed_jaunter = new(bot.back || bot.drop_location())
	boxed_jaunter.gym_far = locate(start.x - 30, start.y, start.z)

/// Once the fight's on, the miner goes in the corner of the room it's fighting in and the boss `off` tiles out from it on the diagonal, held
/// still. No step from there gets it further off. It passes once the jaunter's been set off (it's used up as the wormhole opens).
/datum/bot_scenario/duty/drake_hunt/proc/boxed_in_check(off)
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!boxed_at)
		var/datum/bot_goal/megafauna_hunt/hunt = brain.current_goal
		if(!istype(hunt) || !hunt.fight_started)
			return BOT_GYM_PENDING
		// Not with the drake up in a swoop: it flies on after the miner wherever it's put, and lands where the miner is (drake.dm swoop_attack())
		var/mob/living/simple_animal/hostile/megafauna/dragon/D = drake
		if(istype(D) && D.swooping)
			return BOT_GYM_PENDING
		var/turf/corner = get_turf(bot)
		for(var/turf/S = get_step(corner, SOUTH); S && !S.density; S = get_step(corner, SOUTH))
			corner = S
		for(var/turf/W = get_step(corner, WEST); W && !W.density; W = get_step(corner, WEST))
			corner = W
		drake.toggle_ai(AI_OFF)
		walk(drake, 0) //its walk_to() from before goes on without the AI, and it stepped back out of the corner
		drake.forceMove(locate(corner.x + off, corner.y + off, corner.z))
		bot.forceMove(corner)
		if(!istype(drake, /mob/living/simple_animal/hostile/megafauna/colossus) && bot.health > 60)
			bot.adjustBruteLoss(bot.health - 60) //beside the drake at full health it fights on
		boxed_at = world.time
		log_line("in the corner at [bot_coord(corner)] at [bot.health] health, the [hunt.boss_word()] [get_dist(bot, drake)] off")
		return BOT_GYM_PENDING
	if(QDELETED(boxed_jaunter))
		log_line("set its jaunter off [round((world.time - boxed_at) / 10, 0.1)] s after it was boxed in, at [bot.health] health")
		return BOT_GYM_PASS
	if(world.time > boxed_at + 5 SECONDS)
		fail_reason = "boxed in [get_dist(bot, drake)] off the boss, it never jaunted out"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Frankie Dunmore went from full health to dead in one volley two tiles from the colossus (Bot Shift batch real_b120_colossus run1)
/datum/bot_scenario/duty/drake_hunt/colossus/cores/range3/boxed_in
	name = "capstone 1, the jaunter: boxed in a corner two tiles from the colossus, the miner jaunts out"
	desc = "The colossus fight with three range mods and a jaunter in the bag. Once the fight's on, the miner's put in the room's corner with the colossus held two tiles off on the diagonal, where one volley is four bolts at once and no step gets it further off. It jaunts out."
	time_limit = 60 SECONDS
	ladder_only = FALSE

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range3/boxed_in/post_spawn()
	. = ..()
	boxed_in_kit()

/datum/bot_scenario/duty/drake_hunt/colossus/cores/range3/boxed_in/check()
	return boxed_in_check(2)

/// A gym miner stood boxed in by lava at the room's wall with the drake beside it until it was clawed down (b123 drake gym, run2)
/datum/bot_scenario/duty/drake_hunt/boxed_in
	name = "capstone 1, the jaunter: boxed in a corner with the ash drake beside it, the miner jaunts out"
	desc = "The drake fight with a jaunter in the bag. Once the fight's on, the miner's put in the room's corner with the drake held beside it on the diagonal, nowhere to step that's further from its claws. It jaunts out."
	time_limit = 60 SECONDS
	ladder_only = FALSE

/datum/bot_scenario/duty/drake_hunt/boxed_in/post_spawn()
	. = ..()
	boxed_in_kit()

/datum/bot_scenario/duty/drake_hunt/boxed_in/check()
	return boxed_in_check(1)
