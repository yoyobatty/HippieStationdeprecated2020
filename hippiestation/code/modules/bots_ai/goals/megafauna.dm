// Capstone 1 of CAPSTONE_SCOPE_2026-11-29, the megafauna step: an ash drake killed and its chest brought home. The tendril (necropolis.dm)
// is what any bold miner takes on; the drake is the game's own "medium" boss, and the one a good miner tries first. What a player does:
//
//  - the kit first: the accelerator with a damage mod (and a cooldown mod when the points run to it) from the mining vendor, a survival
//    medipen, the explorer suit on (mining_points.dm buys and fits the mods)
//  - the drake found where it was seen: a miner who saw one (note_megafauna()) remembers where, and says so on the radio for the others
//  - the fight from just inside the accelerator's three tiles, never next to it (it bites for 40 through armour), moving all the time:
//     - its fire breath runs out along three lines at whoever it's aimed at, a tile every tenth and a half of a second: off the line
//       once the first flames show on it
//     - the swoop: up into the air, down onto the tile it's after, a red circle there a second before it lands (75 brute to all
//       round it): out of the circle, two tiles from the middle. Nothing hurts it while it's up, so no shots wasted on it
//     - lava pools: the warning glow on a tile turns it to lava a second and a bit later: off it, and not onto another
//     - under half health the fire arena: walls of fire round the target, lava coming up everywhere inside but a few safe tiles shown:
//       onto one of those
//  - the medipen when it's going badly, and away once it's worse than that: out of its sight, and the miners' own way home
//  - its chest opened where it fell and what's inside carried home (spoils, exploring.dm)
//
// Every move goes through the dodge read below a tick at a time, with a reaction time from the skill dial (a player sees the tell
// and then moves), and the steps at the bot's own walking pace.
//
// How a bot comes to do this: note_megafauna() runs from mind_fauna() (goals/mining.dm) on Lavaland and remembers where a boss was seen.
// A miner who'd go after one (megafauna_hunter()) is asked megafauna_errand() by the mining duty between its own jobs, and by the
// megafauna_hunt duty below: the GPS first, then the hunt itself (a goal with stages, one look a tick). The drake's own code calls
// bot_drake_breathes() so the hunters hear the breath (a hook in drake.dm), and the brain's damage reflex asks flee_megafauna() (bot_brain.dm)
// for a miner a boss is on with no hunt of its own. The end of the file is the Bot Shift check for bot-megafauna=1.

/// How long after a hunt (won, lost or broken off) before it goes for that one again
#define BOT_MEGAFAUNA_REST (8 MINUTES)
/// How long a sighting is worth going back for
#define BOT_MEGAFAUNA_MEMORY (20 MINUTES)
/// Out of the fight at this share of health, whatever the bot's nerve, and the medipen a bit above it
#define BOT_MEGAFAUNA_RETREAT_AT 0.35
/// Health share a miner with no jaunter and no pen left breaks off at: it has to outrun the drake, and hurt it slows
#define BOT_MEGAFAUNA_RETREAT_ON_FOOT 0.75
/// Tiles off a boss that's lost track of it: megafauna chase whatever they're after within aggro_vision_range (18), walls or no walls
#define BOT_MEGAFAUNA_CLEAR 20
/// Floor tiles a retreat looks over for the way out (megafauna_hunt/way_out())
#define BOT_MEGAFAUNA_WAY_OUT_TILES 2000
/// How many steps off the way out may be: it's picked again on arrival
#define BOT_MEGAFAUNA_WAY_OUT_STEPS 30
#define BOT_MEGAFAUNA_PEN_AT 0.55
/// The longest a fight goes on before it's given up as not going anywhere
#define BOT_MEGAFAUNA_FIGHT_LIMIT (6 MINUTES)
/// The skill a hunter needs for the colossus and bubblegum, the bosses past the drake (an apex player takes them on whatever)
#define BOT_MEGAFAUNA_HARD_SKILL 0.7
/// Walks out across Lavaland given up in a row from one spot before the bot calls for help
#define BOT_STRANDED_CALL_AFTER 3
/// How long a stranded bot waits where it is after that, between tries
#define BOT_STRANDED_WAIT (4 MINUTES)

/datum/bot_brain
	/// Megafauna (REF) -> list(turf last seen on, when)
	var/list/megafauna_seen
	/// Megafauna (REF) -> when it may be hunted again
	var/list/megafauna_rests
	/// No trip back down to any boss before this (back_down_after_megafauna()): the way down is the same for all of them. Per boss, a
	/// hunter jaunted into Xenobiology with no ID tried for the hierophant and the miner in turn, a failed trip every 90 s (mfboss2 run4)
	var/back_down_rest_until = 0
	var/next_megafauna_look = 0
	var/next_gps_look = 0
	var/gps_fetch_tried_until = 0
	/// Hunts gone on, and how they ended, for the shift check
	var/megafauna_hunts = 0
	/// A boss's chest opened: home with it (time_to_head_back(), goals/mining.dm)
	var/megafauna_loot_home = FALSE
	/// The bot-megafauna=2 test's hunter: the only kind of boss it goes after, so the test measures the one it asked for
	var/megafauna_only

GLOBAL_VAR_INIT(bot_colossus_hunts, world.params["bot-colossus"] == "1")
/// Legion the same: not hunted yet (the gym's Legion fights lost nearly every time, 2026-12-12), but for the gym and bot-legion=1
GLOBAL_VAR_INIT(bot_legion_hunts, world.params["bot-legion"] == "1")

/// The bosses it knows how to fight, and for whom: the ash drake for any hunter, the game's own "medium" boss. The colossus, bubblegum,
/// the blood-drunk miner and the hierophant ("very hard", "hard", "medium" and "hard" in their own code, each a fight of its own) only
/// for the better ones (BOT_MEGAFAUNA_HARD_SKILL) and apex players, bubblegum and the colossus only with regenerative cores in the webbing
/// to come back on (goals/legion_cores.dm): their tells are read in goals/megafauna_bosses.dm. The lesser and space drakes and bubblegum's hallucinations aren't bosses anybody hunts. `B` null: any hunter.
/proc/bot_huntable_megafauna(mob/living/M, datum/bot_brain/B)
	var/cores_wanted = bot_megafauna_cores_wanted(M)
	if(isnull(cores_wanted))
		return FALSE
	if(!B)
		return TRUE
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/dragon))
		return length(B.carried_cores()) >= cores_wanted //any hunter, with its core
	return (B.is_apex() || B.get_skill() >= BOT_MEGAFAUNA_HARD_SKILL) && length(B.carried_cores()) >= cores_wanted

/// The regenerative cores a hunter takes down for this boss, or null for one it doesn't hunt
/proc/bot_megafauna_cores_wanted(mob/living/M)
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/dragon))
		if(istype(M, /mob/living/simple_animal/hostile/megafauna/dragon/lesser) || istype(M, /mob/living/simple_animal/hostile/megafauna/dragon/space_dragon))
			return null
		return 1 //gym 2026-12-12: with one, 13 of 16 won and none died; with none, 9 won and 3 died
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/bubblegum/hallucination))
		return null
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/legion))
		return GLOB.bot_legion_hunts ? 0 : null
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/blood_drunk_miner) || istype(M, /mob/living/simple_animal/hostile/megafauna/hierophant))
		return 0
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/bubblegum))
		// Three. With one, a hunter in a round took bubblegum to 2386 of 2500 and died on the way out (Bot Shift, 2026-12-12). In the gym it
		// won 34 of 48 with two and 39 of 47 with three (b37 to b42).
		return 3
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/colossus))
		// Not yet: it killed the miner two cores or none (gym 2026-12-09: no wins in 32 fights, a third of its health at best). The fight's
		// there for the gym's measure and bot-colossus=1 (GLOB.bot_colossus_hunts), and then only the best go, stocked
		return GLOB.bot_colossus_hunts ? 2 : null
	return null

/// Whether a bot is playing this mob, where tg code asks for a client (the drake's fire arena gives a played mob its safe tiles)
/proc/bot_plays(mob/living/L)
	var/mob/living/carbon/human/H = L
	return ishuman(L) && !isnull(H.bot_brain)

/// What a goal fighting its own fight does with a blow from the thing it's fighting: FALSE hands it to the ordinary combat (on_attacked())
/datum/bot_goal/proc/fights_it_itself(datum/bot_brain/bot, mob/living/user)
	return FALSE

/// A boss on its feet within this many tiles of A, on Lavaland (or in the gym): what's near one waits till it's dead or gone.
/datum/bot_brain/proc/boss_near(atom/A, range)
	if(!on_lavaland() && !gym_run)
		return null
	for(var/mob/living/simple_animal/hostile/megafauna/M in range(range, A))
		if(M.stat != DEAD)
			return M
	return null

/// A boss on its feet within `range` tiles that's after this bot, on Lavaland (or in the gym). The colossus shoots from right across the
/// screen and walks after whoever it's after.
/datum/bot_brain/proc/boss_after_me(range = 20)
	if(!on_lavaland() && !gym_run)
		return null
	for(var/mob/living/simple_animal/hostile/megafauna/M in range(range, owner))
		if(M.stat != DEAD && M.target == owner)
			return M
	return null

/// A beast of Lavaland's on its feet within `range` tiles of A, on Lavaland (or in the gym).
/datum/bot_brain/proc/beast_near(atom/A, range)
	if(!on_lavaland() && !gym_run)
		return null
	for(var/mob/living/simple_animal/hostile/asteroid/M in range(range, A))
		if(M.stat == CONSCIOUS)
			return M
	return null

/// A look round for a boss, every few seconds on Lavaland (mind_fauna()): where it was seen is kept, and the first to see it says so.
/// A hunter with a GPS looks at its screen now and then too: the bosses show on it as signals ("Fiery Signal"), with where they are.
/datum/bot_brain/proc/note_megafauna()
	if(world.time < next_megafauna_look)
		return
	next_megafauna_look = world.time + 3 SECONDS
	if(world.time >= next_gps_look && megafauna_hunter() && find_carried_tool(/obj/item/gps))
		next_gps_look = world.time + 30 SECONDS
		var/turf/here = get_turf(owner)
		for(var/datum/component/gps/G as anything in GLOB.GPS_list)
			var/mob/living/simple_animal/hostile/megafauna/M = G.parent
			if(!istype(M) || M.stat == DEAD || !G.tracking || G.emped || M.z != here?.z || istype(M, /mob/living/simple_animal/hostile/megafauna/swarmer_swarm_beacon))
				continue
			var/key = REF(M)
			if(!LAZYACCESS(megafauna_seen, key))
				bot_log(src, "MEGAFAUNA: the GPS shows [G.gpstag] at [M.x], [M.y] ([get_dist(here, M)] tiles)")
				bot_tally("megafauna found on the GPS")
			LAZYSET(megafauna_seen, key, list(get_turf(M), world.time))
	// range() and a line to it, not view(): view() leaves out whatever stands on a dark tile, and Lavaland's dark. A gym miner never saw the
	// drake eight tiles off and stood a minute (b54, 2 of 8).
	for(var/mob/living/simple_animal/hostile/megafauna/M in range(BOT_SIGHT_RANGE + 2, owner))
		if(!bot_boss_in_sight(owner, M, BOT_SIGHT_RANGE + 2))
			continue
		if(M.stat == DEAD || istype(M, /mob/living/simple_animal/hostile/megafauna/swarmer_swarm_beacon) || istype(M, /mob/living/simple_animal/hostile/megafauna/bubblegum/hallucination))
			continue //the swarmers' beacon is a megafauna to the code, not to anybody looking at it; bubblegum's hallucinations are part of its fight
		var/key = REF(M)
		var/list/had = LAZYACCESS(megafauna_seen, key)
		LAZYSET(megafauna_seen, key, list(get_turf(M), world.time))
		if(!had)
			bot_log(src, "MEGAFAUNA: saw [M] at [bot_coord(get_turf(M))]")
			bot_tally("megafauna sighted")
			if(is_miner() && !gym_run)
				bot_say(owner, ";[M.name] out at [M.x], [M.y]. Keep clear.")
				// Heard by the other miners on the radio, who know where to look now
				for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
					if(B != src && B.owner && B.is_miner() && !LAZYACCESS(B.megafauna_seen, key))
						LAZYSET(B.megafauna_seen, key, list(get_turf(M), world.time))

/// A miner who'd go after a boss: the bold ones, who know what they're doing (mid skill and up), or who play to win.
/datum/bot_brain/proc/megafauna_hunter()
	if(!is_miner())
		return FALSE
	if(playstyle == BOT_STYLE_POWERGAMER || is_apex())
		return TRUE
	return skill_at_least(BOT_SKILL_MID) && nerve >= 0.45

/// The accelerator's mods of one kind
/proc/bot_ka_mods(obj/item/gun/energy/kinetic_accelerator/KA, path)
	. = 0
	for(var/obj/item/borg/upgrade/modkit/M in KA?.modkits)
		if(istype(M, path))
			.++

/proc/bot_pen_list(mob/living/carbon/human/H)
	var/list/out = list()
	for(var/obj/item/reagent_containers/hypospray/medipen/P in H.GetAllContents())
		out += "[P.reagents?.total_volume]u@[P.loc.name]"
	return english_list(out, "none")

/// A medipen with something in it that heals
/datum/bot_brain/proc/healing_pen(epinephrine_too = FALSE)
	// An epinephrine pen alone doesn't count. It barely heals. A hunter whose survival pen went on the cold went after the hierophant
	// with just that one, was at 8 health when the boss died and the ash storm finished it (Bot Shift batch real_b79_miner run1, Val Castillo).
	var/obj/item/reagent_containers/hypospray/medipen/epi
	for(var/obj/item/reagent_containers/hypospray/medipen/pen in owner.GetAllContents())
		if(!pen.reagents?.total_volume)
			continue
		if(pen.reagents.has_reagent(/datum/reagent/medicine/tricordrazine) || pen.reagents.has_reagent(/datum/reagent/medicine/omnizine))
			return pen
		if(epinephrine_too && !epi && pen.reagents.has_reagent(/datum/reagent/medicine/epinephrine))
			epi = pen
	return epi

/// What it's short of for a drake, or null when it has it all. That's the accelerator with a damage mod or two range mods (an apex miner
/// goes without), something to heal with, and a suit with some armour.
/datum/bot_brain/proc/megafauna_kit_short(mob/living/M)
	var/obj/item/gun/energy/kinetic_accelerator/KA = find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
	if(!KA)
		return "an accelerator"
	// The colossus from six tiles, three range mods and no damage mod: its blasts have no warning, and from five they came too fast to step
	// out of. 15 of 16 won with three, 8 to 12 with a damage mod and two (gym b23 to b32).
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/colossus) && bot_ka_mods(KA, /obj/item/borg/upgrade/modkit/range) < 3)
		return "three range mods"
	if(!bot_ka_mods(KA, /obj/item/borg/upgrade/modkit/damage) && bot_ka_mods(KA, /obj/item/borg/upgrade/modkit/range) < 2 && !is_apex())
		return "a damage mod"
	if(!healing_pen() && !length(carried_cores()))
		return "a medipen"
	if(!istype(owner.wear_suit, /obj/item/clothing/suit/hooded/explorer) && !istype(owner.wear_suit, /obj/item/clothing/suit/space/hardsuit) && !istype(owner.wear_suit, /obj/item/clothing/suit/space/hostile_environment))
		return "a suit" //an explorer suit, or better: a hardsuit out of a chest (goals/lavaland_gear.dm)
	// Air for the walk there, the fight and the walk back: a miner set off after a drake 200 tiles away on 87 kPa, turned back for air
	// and suffocated aboard the shuttle (mf3 run6)
	// Mask and tank on first. Sent down after a boss, a hunter went from the shuttle straight to the hunt with its mask still in its bag, and
	// choked on the way to the drake (Bot Shift, 2026-12-12)
	if(on_lavaland() && !ready_for_lavaland())
		return "a mask and tank on"
	var/obj/item/tank/internals/tank = eva_tank() || find_carried_tool(/obj/item/tank/internals)
	// 600, not 400: from 400 the walk there and the fight took a hunter under a quarter, and it left the hierophant for air (Bot Shift, 2026-12-12)
	// The air in it, not the gauge: 600 kPa in an emergency tank (a litre), and a big one (seventy litres) at 600 holds seventy times that
	if(on_lavaland() && (!tank || tank.air_contents.return_pressure() * tank.volume < 600))
		return "air in its tank"
	// A big tank off the outpost's rack if it's near. An emergency tank lasts about five minutes, and a hunter ran one dry walking home hurt
	// from a drake fight, jaunted at the end and choked lying stunned on the station (Bot Shift, 2026-12-12)
	if(on_lavaland() && tank.volume < 10 && find_tank_dispenser())
		return "a big tank"
	return null

/// The boss it means to go after, and where it was last seen: one it saw or heard of, alive, on this level, not rested. `any_level`: one
/// on a mining level wherever the bot is (the way back down after it, megafauna_errand()).
/datum/bot_brain/proc/megafauna_to_hunt(any_level = FALSE)
	var/list/stale
	for(var/key in megafauna_seen)
		var/list/seen = megafauna_seen[key]
		var/mob/living/M = locate(key)
		if(!istype(M) || M.stat == DEAD || world.time > seen[2] + BOT_MEGAFAUNA_MEMORY)
			LAZYADD(stale, key) //a dead one used to end the look there, and the live ones behind it waited for the next
			continue
		if(!bot_huntable_megafauna(M, src) || (any_level ? !is_mining_level(M.z) : M.z != owner.z) || LAZYACCESS(megafauna_rests, key) > world.time)
			continue
		if(gym_run && get_area(M) != get_area(owner))
			continue
		if(megafauna_only && !istype(M, megafauna_only))
			continue
		if(bot_other_megafauna_near(M, gym_run))
			continue
		. = M
		break
	if(stale)
		megafauna_seen -= stale

/// Another boss alive within 15 tiles of this one. A miner went after the hierophant in its arena with the ash drake swooping about it, and
/// the two of them killed it (Bot Shift batch real_b79_drake run4, Kit Brannigan). Nobody takes on two at once.
/proc/bot_other_megafauna_near(mob/living/M, same_area_only = FALSE, dist = 15)
	for(var/mob/living/simple_animal/hostile/megafauna/other in range(dist, M))
		if(same_area_only && get_area(other) != get_area(M))
			continue //the gym's other arenas
		if(istype(other, /mob/living/simple_animal/hostile/megafauna/legion) && istype(M, /mob/living/simple_animal/hostile/megafauna/legion))
			continue //what Legion splits into is the same fight
		if(other != M && other.stat != DEAD && !istype(other, /mob/living/simple_animal/hostile/megafauna/bubblegum/hallucination))
			return other
	return null

/datum/bot_duty/megafauna_hunt
	name = "hunting a megafauna"
	jobs = list("Shaft Miner")
	tier = BOT_DUTY_WORK
	priority = 22
	interval_min = 200
	interval_max = 600

/// The miner's own look for a boss: clears the loot flag when it's home with it, and only a miner at its ease (wandering) goes for the GPS or the hunt (megafauna_errand()).
/datum/bot_duty/megafauna_hunt/try_start(datum/bot_brain/bot)
	bot_prune_hunts()
	if(bot.megafauna_loot_home && !bot.on_lavaland() && !bot.gym_run)
		bot.megafauna_loot_home = FALSE //home with it
	if(bot.state != BOT_STATE_WANDER)
		return FALSE
	return bot.megafauna_errand()

/// What a hunter does about a boss next, on Lavaland: the GPS, or the hunt. Asked by the duty and between the miner's own jobs down there
/// (goals/mining.dm), since a miner's always at a rock face and the duty seldom gets a look in. TRUE if it's off to do one.
/datum/bot_brain/proc/megafauna_errand()
	var/datum/bot_brain/bot = src
	if(bot.megafauna_loot_home)
		return FALSE
	if(!bot.megafauna_hunter() || bot.owner.health < bot.owner.maxHealth * 0.9 || bot.has_pressing_need() || bot_going_home_soon())
		return FALSE
	if(!bot.on_lavaland() && !bot.gym_run)
		return bot.back_down_after_megafauna()
	var/mob/living/M = bot.megafauna_to_hunt()
	if(!M)
		// Nothing seen yet: a GPS off the outpost's rack, as a miner going after one takes, to find it on the screen
		if(!bot.gym_run && !bot.find_carried_tool(/obj/item/gps) && world.time >= bot.gps_fetch_tried_until && !bot.megafauna_kit_short())
			bot.gps_fetch_tried_until = world.time + 10 MINUTES
			var/obj/item/gps/best
			for(var/obj/item/gps/G in range(30, bot.owner))
				if(isturf(G.loc) && (!best || get_dist(bot.owner, G) < get_dist(bot.owner, best)))
					best = G
			if(best && bot.assign_goal(new /datum/bot_goal/take_item/exact(best)))
				bot_log(bot, "MEGAFAUNA: taking [best] to look for a drake")
				return TRUE
		return FALSE
	var/short = bot.megafauna_kit_short(M)
	if(short)
		bot_log(bot, "MEGAFAUNA: not going after [M] without [short]")
		if(short == "a big tank" && bot.try_tank_dispenser())
			return TRUE
		// Not for air: it fills up at the outpost and goes. Rested, the boss dropped off its list, and it took the GPS and went after
		// whatever was on it first (Bot Shift, 2026-12-12: sent for the drake, it fought the hierophant)
		if(short != "air in its tank" && short != "a big tank" && short != "a mask and tank on")
			LAZYSET(bot.megafauna_rests, REF(M), world.time + 3 MINUTES)
		return FALSE
	LAZYSET(bot.megafauna_rests, REF(M), world.time + BOT_MEGAFAUNA_REST)
	return bot.assign_goal(new /datum/bot_goal/megafauna_hunt(M))

/// Up on the station with a boss it knows of still alive down there (jaunted out of the fight, home to heal or restock): back down after
/// it, by the level router (travel_to, foundation/atlas_levels.dm), with its kit. Before the router a hunter that jaunted out of a drake
/// fight to the station never went back for it. TRUE if it's on its way.
/datum/bot_brain/proc/back_down_after_megafauna()
	if(world.time < back_down_rest_until)
		return FALSE
	var/mob/living/M = megafauna_to_hunt(TRUE)
	if(!M)
		return FALSE
	var/key = REF(M)
	var/list/seen = LAZYACCESS(megafauna_seen, key)
	var/turf/spot = seen && seen[1]
	if(!spot)
		return FALSE
	// Not into an ash storm. A hunter got off the shuttle into one, walked on out for the drake and burned to death halfway (Bot Shift, 2026-12-12).
	if(bot_storm_over(spot.z))
		return FALSE
	var/short = megafauna_kit_short(M)
	if(short)
		bot_log(src, "MEGAFAUNA: not going back down after [M] without [short]")
		LAZYSET(megafauna_rests, key, world.time + 3 MINUTES)
		return FALSE
	if(!level_route_to(spot))
		LAZYSET(megafauna_rests, key, world.time + 3 MINUTES)
		return FALSE
	// Not a rest on the boss itself: down there it was still resting, so the hunter took a GPS off the rack and went after the first signal
	// on it instead (Bot Shift, 2026-12-12: sent for the blood-drunk miner, it fought a drake). back_down_rest_until keeps it from asking again.
	back_down_rest_until = world.time + 3 MINUTES
	bot_log(src, "MEGAFAUNA: going back down after [M], last seen at [bot_coord(spot)]")
	bot_tally("hunters going back down for a boss")
	var/datum/bot_goal/travel_to/T = new(spot, "going back down after the [M.name]")
	T.level_only = TRUE
	return assign_goal(T)

// ---------------------------------------------------------------------------------------------
// The hunt
// ---------------------------------------------------------------------------------------------

/// A staged step with no cap on how often it runs: a fight is hundreds of looks (the goal keeps its own clock)
/datum/bot_step/staged/hunt

/datum/bot_step/staged/hunt/execute(datum/bot_brain/bot)
	if(!bot.current_goal)
		return GOAL_STEP_FAIL
	. = bot.current_goal.staged_work(bot, src)
	if(. == GOAL_STEP_FAIL)
		bot_log(bot, "MEGAFAUNA: hunt ends at the [stage] stage")

/// Whether a stop, drop and roll waits (try_put_self_out(), bot_brain.dm)
/datum/bot_goal/proc/holds_off_rolling(datum/bot_brain/bot)
	return FALSE

/datum/bot_goal/megafauna_hunt/holds_off_rolling(datum/bot_brain/bot)
	// Six seconds on the floor with the accelerator dropped, and a drake walks twelve tiles in that: never while it's about. In the suit with
	// the hood up the flames burn out by themselves in a few seconds (the stacks go down) and the heat barely gets through.
	return boss && !boss.stat && get_dist(bot.owner, boss) < 15

/// A boss after this mob and near enough to keep after it (megafauna chase their target through walls within aggro_vision_range): six
/// seconds rolling on the floor is it caught. Miners breaking off a drake fight rolled at fifteen tiles, the drake walked the fifteen in the six
/// seconds, and they were bitten where they lay (gym, 2026-12-07).
/proc/bot_hunted_by_megafauna(mob/living/L)
	// Further than it gives up at: its AI looks every couple of seconds, and a miner that rolled at 21 tiles was still its target
	for(var/mob/living/simple_animal/hostile/megafauna/M in range(BOT_MEGAFAUNA_CLEAR + 10, L))
		if(!M.stat && M.target == L)
			return TRUE
	return FALSE

/// A boss fighting close by, and no hunt of its own: out of its way before it comes through. Bubblegum went after a hunter, and its charges
/// went through two miners digging a few tiles off. Each died in one hit (Bot Shift batch real_b110_bubblegum run3, Jo Sandoval and Corey
/// Ishikawa). Only bosses it has seen (note_megafauna()), where they are now.
/datum/bot_brain/proc/keep_clear_of_boss()
	if(!length(megafauna_seen) || !is_miner() || istype(current_goal, /datum/bot_goal/megafauna_hunt) || istype(suspended_goal, /datum/bot_goal/megafauna_hunt) || istype(current_goal, /datum/bot_goal/run_from))
		return FALSE
	for(var/key in megafauna_seen)
		var/mob/living/simple_animal/hostile/megafauna/M = locate(key)
		if(!istype(M) || M.stat == DEAD || !M.target || M.z != owner.z || get_dist(owner, M) > BOT_SIGHT_RANGE + 2)
			continue
		if(!bot_boss_in_sight(owner, M, BOT_SIGHT_RANGE + 2))
			continue
		return flee_megafauna(M, "[M] fighting [get_dist(owner, M)] tiles off")
	return FALSE

/// A boss on it and no hunt of its own going: nobody stands and trades blows with a drake by accident. Away, the miners' way home.
/datum/bot_brain/proc/flee_megafauna(mob/living/user, why)
	if(!istype(user, /mob/living/simple_animal/hostile/megafauna))
		return FALSE
	if(!why)
		why = "[user] is on me"
	// Out by the jaunter if it has one. Nobody outruns the colossus's bolts on foot, and two miners with jaunters in their bags ran from it
	// over the open ground and were shot down (Bot Shift batch real_b106_hierophant run3, Max Adeyemi and Kit Brannigan).
	if(jaunt_open())
		return TRUE
	if((on_lavaland() || gym_run) && !istype(current_goal, /datum/bot_goal/megafauna_hunt) && !istype(suspended_goal, /datum/bot_goal/megafauna_hunt) && jaunt_out(why))
		return TRUE
	var/datum/bot_goal/run_from/running = current_goal
	if(istype(running) && running.foe_ref?.resolve() == user)
		return TRUE
	// Off again every time it lands one, with the shout just the once. The next shot inside twenty seconds used to start a fight, and a
	// miner a few tiles into its run turned and took its pickaxe to the blood-drunk miner (Bot Shift night9 run1, Kit Brannigan).
	var/mob/living/simple_animal/hostile/megafauna/M = user
	if(world.time >= next_run_for_it && M.target == owner)
		next_run_for_it = world.time + 20 SECONDS
		// Its own name: a miner shot by the colossus called "Drake! Drake on me!" (Bot Shift, 2026-12-12)
		var/shout = istype(user, /mob/living/simple_animal/hostile/megafauna/dragon) ? ";Drake! Drake on me!" : ";[capitalize(user.name)] on me!"
		bot_say(owner, pick(shout, "Nope!", ";Megafauna, running!"))
	return run_from(user, why)

/datum/bot_goal/megafauna_hunt
	lawful = TRUE
	braves_bad_air = TRUE //Lavaland's air: the mask is on (dress_for_lavaland)
	doing = "hunting a megafauna"
	var/mob/living/simple_animal/hostile/megafauna/boss
	var/datum/bot_brain/hunter
	var/boss_name
	var/turf/last_seen
	var/turf/fell_at
	var/obj/structure/closet/crate/necropolis/chest
	var/fight_started = 0
	var/search_until = 0
	var/retreat_until = 0
	var/cool_until = 0
	var/turf/run_to
	var/jaunt_until = 0
	var/next_signal = 0
	var/treks = 0
	var/next_move = 0
	var/next_pen = 0
	/// Danger (a weakref to the effect, or a key of taken_in_key()) -> when it was first seen: it counts once the reaction time has gone by
	var/list/tells
	/// Bombs gone live near the fight, turf to when to stop minding it (bot_note_bomb(), bot_witness.dm)
	var/list/bombs
	/// Anything else that went for the hunter mid-fight (an alien out of a hive ruin by the colossus): shot in the fight, as the wildlife is
	var/list/pests
	/// When the boss went out of sight while the fight was on (fight()); 0 while it's in view
	var/out_of_sight_since = 0
	/// The three lines of the breath it heard coming, and when it heard it
	var/list/breath_line
	var/breath_heard_at = 0
	// Tallies for the log and the shift check
	var/shots = 0
	var/hits_taken = 0
	var/dodges = 0
	var/pens = 0
	var/next_off_hand_stow = 0
	var/health_at_start = 0
	var/last_health = 0
	var/last_brute = 0
	var/next_status = 0
	var/open_tries = 0
	var/take_tries = 0
	/// Looks it has waited, down in crit with the boss dead, to come round for the chest
	var/down_waits = 0
	var/list/loot_got
	/// When fight() last had a look: the hunt picks every shot while it's at it, the wildlife's too (mind_fauna(), goals/mining.dm)
	var/fight_look_at = 0
	/// The nearest it has got to the loot it's after
	var/loot_nearest = INFINITY
	/// What was in the chest before it was opened
	var/list/chest_held
	/// What it had on its belt and ID slots at the start (weakref -> slot), to pick up if the fire takes the jumpsuit off it
	var/list/kit_worn
	/// When it next reaches for its belt on the floor (fight())
	var/next_regrab = 0
	var/boss_health_at_start = 0
	/// What the miners call it: "drake", "colossus", "bubblegum" (boss_word())
	var/boss_kind
	/// When it last fired at the boss (boss_move_score(): a stand-off is pushed into)
	var/last_shot_at = 0
	/// What it drops loose when it dies, instead of a chest (types)
	var/list/boss_loot
	/// When it went down
	var/down_at = 0
	/// What it's picked up of that (a thing set down again isn't taken twice)
	var/list/loot_taken
	/// Where it stood at the last look of the fight: the colossus is gone the moment it dies (del_on_death), and its chest is where it stood
	var/turf/boss_turf

/datum/bot_goal/megafauna_hunt/New(mob/living/simple_animal/hostile/megafauna/M)
	. = ..()
	boss = M
	boss_name = M.name
	doing = "hunting the [M.name]"
	boss_kind = bot_boss_kind(M)
	// What it drops that isn't a chest: those are the loot (goals/megafauna_bosses.dm take_loose_loot())
	for(var/path in M.loot)
		if(ispath(path, /obj/item))
			LAZYADD(boss_loot, path)
	// Legion's loot list is bones till its last body dies, and then it's the staff of storms
	if(boss_kind == "Legion")
		boss_loot = list(/obj/item/staff/storm)
	last_seen = get_turf(M)
	target = M

/// The drake, then its chest, then where it fell, then where it was last seen.
/datum/bot_goal/megafauna_hunt/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = chest || fell_at || last_seen

/datum/bot_goal/megafauna_hunt/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged/hunt())
	return list(S)

/datum/bot_brain
	/// Where the last walk out across Lavaland was given up from, how many in a row from there, and whether it called for help from there
	var/turf/stranded_at
	var/stranded_walks = 0
	var/stranded_called = FALSE

/// Out across Lavaland to somewhere, digging through the rock on the way (exploring.dm head_for_ruin), and back to what sent it
/datum/bot_goal/trek_to
	lawful = TRUE
	braves_bad_air = TRUE
	doing = "heading out across Lavaland"

/datum/bot_goal/trek_to
	/// Dug away from a beast (drill_away_from(), bot_fighting.dm): not stopped to fight what's at its heels (mind_fauna(), goals/mining.dm)
	var/getaway = FALSE
	/// Till when a getaway tunnel is kept at, whatever the fight looks like meanwhile (fight_fauna())
	var/getaway_until = 0
	/// Through the side of a pocket from this beast (break_out_from()): off over the ground from it the moment it's through
	var/datum/weakref/breaking_out_from
	/// Out of the pocket before the rock was through (head_for_ruin)
	var/got_out = FALSE
	/// The boss it's walking out to hunt shot at it (end_hunt_trek())
	var/boss_found = FALSE

/datum/bot_goal/trek_to/New(turf/T)
	. = ..()
	target = T

/// Digging away from a beast of Lavaland, its blows are what it's getting away from. The first one turned the bot round to fight it, and
/// the tunnel's steps stopped while the fight went on. Two goliaths beat a miner in its pocket for the rest of the minute with the rock
/// half dug (gym, night 2026-12-10).
/datum/bot_goal/trek_to/fights_it_itself(datum/bot_brain/bot, mob/living/user)
	// The boss it's walking out to hunt: the walk's over and the fight's on (bot_brain/end_hunt_trek())
	var/datum/bot_goal/megafauna_hunt/hunt = bot.suspended_goal
	if(istype(hunt) && user == hunt.boss)
		boss_found = TRUE
		return TRUE
	return getaway && world.time < getaway_until && istype(user, /mob/living/simple_animal/hostile/asteroid)

/// The boss in the hunter's sight: in its view, or on a clear line in the dark. Lavaland is dark, and view() leaves out anything on a dark
/// tile past what the eye makes out there. A hunter stood three tiles from the colossus it had walked out to, never saw it, and its first
/// burst was the end (Bot Shift, 2026-12-12). The bolts glow and it's the size of a room, so nobody that close misses it.
/proc/bot_boss_in_sight(mob/living/H, mob/living/boss, range)
	if(QDELETED(boss) || boss.z != H.z || get_dist(H, boss) > range)
		return FALSE
	return (boss in view(range, H)) || can_see(H, boss, range)

/// A walk out to a boss stops when the boss is in sight, or has shot at it, and the hunt takes over. The walk went on to where it had been
/// seen, and a colossus shot the hunter from the dark. The hunt never saw it, the brain ran from it, and it shot them as they ran (Bot Shift,
/// 2026-12-12: 3 of 8 colossus hunts).
/datum/bot_brain/proc/end_hunt_trek()
	var/datum/bot_goal/trek_to/trek = current_goal
	var/datum/bot_goal/megafauna_hunt/hunt = suspended_goal
	if(!istype(trek) || !istype(hunt) || QDELETED(hunt.boss) || hunt.boss.stat == DEAD)
		return FALSE
	if(!trek.boss_found && !bot_boss_in_sight(owner, hunt.boss, BOT_SIGHT_RANGE + 2))
		return FALSE
	bot_log(src, "MEGAFAUNA: [hunt.boss_name] in sight on the way out to it")
	stop_pursuit()
	goal_succeeded()
	return TRUE

/// Arrived: a miner goes back to its round (the shuttle, the canister, what it came back for).
/datum/bot_goal/trek_to/on_success(datum/bot_brain/bot)
	var/mob/living/beast = breaking_out_from?.resolve()
	if(istype(beast) && beast.stat == CONSCIOUS)
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, run_on_foot_from), beast), TRUE)
		return
	if(bot.is_miner())
		bot.continue_mining_round() //at the outpost: the shuttle, the canister, whatever it came back for

/// A walk that found no way, from the same spot three times: a person calls for help once, on the radio, with where they are, and waits there
/// before trying again (the walk is asked for once a minute). A miner a swarmer had put down in a window gave up twenty-four times in
/// thirty-four minutes, at the same tile, and said nothing to anybody (Bot Shift batch bm5_after_1 run7, Devon Whitfield, (30,21,5)).
/datum/bot_goal/trek_to/on_give_up(datum/bot_brain/bot)
	var/turf/here = get_turf(bot.owner)
	if(!here || bot.owner.stat != CONSCIOUS || !(bot.on_lavaland() || bot.gym_run))
		return
	// Within a few tiles of it counts as the same spot: between walks it paces about where it's stuck. An explorer stuck on Lavaland's east side
	// gave up fourteen times in seventeen minutes, from a different tile along the same stretch of rock each time, so it never once waited or
	// called (Bot Shift ev1204 run12, Emery Haldane, x 176).
	if(!bot.stranded_at || bot.stranded_at.z != here.z || get_dist(here, bot.stranded_at) > 10)
		bot.stranded_at = here
		bot.stranded_walks = 0
		bot.stranded_called = FALSE
	if(++bot.stranded_walks < BOT_STRANDED_CALL_AFTER)
		return
	bot.next_overland_try = world.time + BOT_STRANDED_WAIT
	if(bot.stranded_called)
		return
	bot.stranded_called = TRUE
	bot_log(bot, "stranded at [bot_coord(here)]: called for help")
	bot_tally("stranded miner called for help")
	bot_say(bot.owner, ";I'm stuck out on Lavaland at [here.x], [here.y] and I can't find a way on from here. Could somebody come and get me?")

/datum/bot_goal/trek_to/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	var/datum/bot_step/paced/head_for_ruin/walk = new
	walk.any_errand = TRUE
	// To the spot: a walk that ended "no way on" two to six tiles short counted as there (a ruin's six), so a stranded miner's call for help
	// (on_give_up()) never came, and its round went on (on_success()) from the rock face (found with the shelter dig-out, dd5b44d7)
	walk.arrive_within = 1
	// A getaway tunnel is dug all the way to its end. Stopped a tile short, it was two tiles deep, and a miner sat at the end of it in the
	// goliaths' sight while they walked up (gym, 2026-12-10).
	if(getaway)
		walk.arrive_within = 0
	S.steps = list(walk)
	return list(S)

/// The drake roars and breathes at somebody (drake.dm fire_cone()): every bot hunting it hears it, and sees which way it faces
GLOBAL_LIST_EMPTY(bot_megafauna_hunts)

/// Called by the drake's breath: every hunt within sight of it is told where the lines of flame run.
/proc/bot_drake_breathes(mob/living/simple_animal/hostile/megafauna/dragon/D, atom/at, list/lines)
	for(var/datum/bot_goal/megafauna_hunt/G as anything in GLOB.bot_megafauna_hunts.Copy())
		if(QDELETED(G.hunter) || G.hunter.current_goal != G)
			GLOB.bot_megafauna_hunts -= G
			continue
		if(G.boss == D && (at || lines) && get_dist(G.hunter.owner, D) <= BOT_SIGHT_RANGE + 2)
			G.heard_breath(at, lines)

/// Takes in the breath: the lines it will burn (three lines, forty degrees apart, or the spiral) and when it was heard.
/datum/bot_goal/megafauna_hunt/proc/heard_breath(atom/at, list/lines)
	breath_heard_at = world.time
	breath_line = list()
	if(lines) //the spiral of it, all round (mass_fire())
		breath_line = lines.Copy()
		return
	var/mob/living/simple_animal/hostile/megafauna/dragon/drake = boss
	for(var/offset in list(-40, 0, 40))
		var/list/line = drake.line_target(offset, 15, at)
		if(line)
			breath_line |= line

/datum/bot_goal/megafauna_hunt/fights_it_itself(datum/bot_brain/bot, mob/living/user)
	if(user == boss || (boss_kind == "Legion" && bot_legion_part(user)))
		hits_taken++
		return TRUE
	// What it brings with it (bubblegum's slaughterlings and hallucinations): part of this fight, shot in it (fight()), not a fight of their own.
	// Bitten by a slaughterling, a hunter dropped bubblegum for it, and the brain's flight from a boss then ran it off with the hunt gone (gym)
	if(bot_boss_minion(user))
		return TRUE
	// The wildlife round the boss too, shot as they come (mind_fauna(), goals/mining.dm). A legion bit a hunter going in on a drake, the
	// hunter turned to fight it, the drake's next bite ran it off with the hunt dropped, and it died out in the open (Bot Shift, 2026-12-12).
	if(istype(user, /mob/living/simple_animal/hostile/asteroid) && boss && !boss.stat && get_dist(bot.owner, boss) <= 15)
		return TRUE
	// Anything else but a person, in the fight itself. An alien drone out of a hive ruin hit a hunter fighting a colossus. The hunter went for
	// it with a flashlight, dropped the hunt to run from it, and its way off went past the colossus (Bot Shift, 2026-12-12).
	if(!ishuman(user) && holds_the_fight(bot))
		LAZYOR(pests, WEAKREF(user))
		return TRUE
	return FALSE

/// What to shoot before the boss. Its little ones at the bot's elbow first, one shot each: skulls from two off, as they're there in two
/// deciseconds. Then Lavaland's beasts that have come into it: a legion's skulls keep coming till the legion's down (it's two shots, and
/// it leaves a core), and a watcher's stare freezes. In the gym, with two legions and a watcher by the drake, the hunter shot the drake
/// and swatted skulls, and lost all sixteen fights (2026-12-12).
/datum/bot_goal/megafauna_hunt/proc/side_target(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	for(var/mob/living/minion in range(2, H))
		if(minion.stat || !(bot_boss_minion(minion) || istype(minion, /mob/living/simple_animal/hostile/asteroid/hivelordbrood)))
			continue
		if(istype(minion, /mob/living/simple_animal/hostile/asteroid/hivelordbrood) && H.Adjacent(minion))
			continue //swatted (fight())
		if((get_dist(H, minion) <= 1 || istype(minion, /mob/living/simple_animal/hostile/asteroid/hivelordbrood)) && bot.has_clear_shot(minion))
			return minion
	// The wildlife only with the boss off at four or more, and a goliath only at five or more: three hundred health is seven shots, and the
	// drake walked up and bit a hunter shooting one (Bot Shift, 2026-12-12). Left alone, its tentacles came up under the one safe tile in the
	// drake's ring of lava, and the drake bit the hunter while they held it (gym b31: 5 of 5 deaths with goliaths about).
	var/boss_off = boss ? get_dist(H, boss) : 0
	if(boss_off <= 3)
		return null
	var/mob/living/simple_animal/hostile/asteroid/best
	for(var/mob/living/simple_animal/hostile/asteroid/beast in view(6, H))
		if(beast.stat || istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelordbrood) || (boss_off < 5 && istype(beast, /mob/living/simple_animal/hostile/asteroid/goliath)) || bot.fauna_futile(beast))
			continue
		if(beast.target != H && !istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelord))
			continue
		if((!best || get_dist(H, beast) < get_dist(H, best)) && bot.has_clear_shot(beast))
			best = beast
	if(best)
		return best
	for(var/datum/weakref/ref as anything in pests)
		var/mob/living/pest = ref.resolve()
		if(!pest || pest.stat == DEAD || get_dist(H, pest) > 6)
			continue
		if(bot.has_clear_shot(pest))
			return pest
	return null

/// Whether fight() is picking the shots now: the wildlife's are its too.
/datum/bot_goal/megafauna_hunt/proc/holds_the_fight(datum/bot_brain/bot)
	return world.time < fight_look_at + 2 SECONDS && boss && !boss.stat

/// Off the list of hunts, and a stop to any walk or pull.
/datum/bot_goal/megafauna_hunt/on_give_up(datum/bot_brain/bot)
	GLOB.bot_megafauna_hunts -= src
	bot.stop_pursuit()
	bot.owner.stop_pulling()

/// The hunt's over: off the list of hunts that hear the drake's breath. It held the hunter, the boss and the chest for as long as it sat there, and
/// only another drake's breath cleared it (bot_drake_breathes()), so a dead drake and its chest could not be collected.
/datum/bot_goal/megafauna_hunt/on_success(datum/bot_brain/bot)
	GLOB.bot_megafauna_hunts -= src

/// Hunts that ended some other way (dropped for a fight, the hunter killed) are still on the list: off it.
/proc/bot_prune_hunts()
	for(var/datum/bot_goal/megafauna_hunt/G as anything in GLOB.bot_megafauna_hunts.Copy())
		if(QDELETED(G.hunter) || G.hunter.current_goal != G)
			GLOB.bot_megafauna_hunts -= G

/// Reaction time, a tell to a move: an ordinary player a quarter of a second or so, an apex one a tenth
/datum/bot_goal/megafauna_hunt/proc/reaction(datum/bot_brain/bot)
	return max(1, round(4 - bot.get_skill() * 3))

/// Whether a tell has been in sight long enough to have been taken in. By weakref: BYOND hands a deleted effect's REF() straight on to
/// the next one made, and a fresh blast or bolt read as long seen (gym, 2026-12-11).
/datum/bot_goal/megafauna_hunt/proc/taken_in(datum/bot_brain/bot, atom/A)
	var/key = WEAKREF(A)
	var/first = tells[key]
	if(!first)
		tells[key] = world.time
		return reaction(bot) <= 0
	return world.time - first >= reaction(bot)

/// Turf -> how much it would hurt to be on it in the next second, from what the bot can see: the swoop's red circle, a lava pool's glow,
/// a fireball's mark, the flames of a breath coming down the line it's on. Only tells already taken in.
/datum/bot_goal/megafauna_hunt/proc/read_danger(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	. = list()
	if(!tells)
		tells = list()
	var/list/still = list()
	for(var/obj/effect/E in range(5, H))
		var/hurt = 0
		var/spread = 0
		if(istype(E, /obj/effect/temp_visual/dragon_swoop/bubblegum))
			continue //where a charge ends, not where it lands: the charge's line is read with bubblegum's other tells (read_boss_tells())
		else if(istype(E, /obj/effect/temp_visual/dragon_swoop))
			hurt = 200
			spread = 1 //it lands on everything round the middle
		else if(istype(E, /obj/effect/temp_visual/lava_warning))
			hurt = 60 //and then it's lava
		else if(istype(E, /obj/effect/temp_visual/target))
			hurt = 45
		else if(istype(E, /obj/effect/hotspot))
			hurt = 90 //it sets whoever stands in it alight, and a miner alight near a drake burns for the rest of the fight
		else if(istype(E, /obj/effect/temp_visual/goliath_tentacle))
			// A goliath's that came along. A hunter walked on to one in a drake fight, was held, and the drake killed it (Bot Shift, 2026-12-12)
			hurt = 80
		else
			continue
		still[WEAKREF(E)] = TRUE
		if(!taken_in(bot, E))
			continue
		for(var/turf/T in range(spread, get_turf(E)))
			.[T] = max(.[T], hurt)
	// The breath: flames out from it towards the bot, the line the bot stands on is next. Off that line.
	// The breath, from the roar (bot_drake_breathes()): three lines out from it, at where the bot was and forty degrees either side,
	// as anybody who's fought one knows. Taken in a reaction time after the roar, and off them before the flames get there.
	if(breath_heard_at && world.time >= breath_heard_at + reaction(bot) && world.time <= breath_heard_at + 25)
		for(var/turf/T in breath_line)
			.[T] = max(.[T], 50)
	// A bomb gone live: gibtonite blows three tiles out hard and five out light. The light blast knocks you flat for seconds and you drop
	// what you're holding. A hunter four tiles off was knocked down by the colossus and shot dead lying there (Bot Shift batch
	// real_b117_colossus run3, Quinn Larsen). A tile more for the deposits next to it, which go off with it.
	for(var/turf/bomb_turf as anything in bombs)
		var/turf/closed/mineral/gibtonite/G = bomb_turf
		if(world.time > bombs[bomb_turf] || (istype(G) && G.stage != GIBTONITE_ACTIVE))
			bombs -= bomb_turf
			continue
		for(var/turf/T in range(6, bomb_turf))
			var/dist = get_dist(T, bomb_turf)
			.[T] = max(.[T], dist <= 3 ? 70 : dist <= 5 ? 60 : 25)
	// The other bosses' tells: bolts in the air, a charge's line, the hands coming up out of the blood
	read_boss_tells(bot, ., still)
	// Forget what's gone
	for(var/key in tells)
		if(!still[key])
			tells -= key

/// Where to stand next, out of the tiles round it: out of what's coming, inside the accelerator's reach but out of the bite, and
/// moving round it rather than straight at or away. `away` for a retreat: as far off as it can get.
/// The last tile best_tile() picked, its danger and score, for the gym's hit report
/datum/bot_goal/megafauna_hunt/var/last_pick
/// Every step best_tile() last weighed and its score, in the gym only (note_hurt())
/datum/bot_goal/megafauna_hunt/var/last_options
/// When it may knock on the necropolis gate again (the knock takes five seconds to open it)
/datum/bot_goal/megafauna_hunt/var/next_knock = 0
/// The tile it stood on before this one (walk_one())
/datum/bot_goal/megafauna_hunt/var/turf/came_from
/// The danger best_tile() last scored by, for walk_one()'s diagonal steps
/datum/bot_goal/megafauna_hunt/var/list/last_danger

/// The tile a diagonal step from `here` to T goes by, whichever of the two has less coming at it. Null for a straight step, or when it can go
/// by neither. Move() goes by the north or south one whenever it can, and miners side-stepping a colossus volley were hit on that tile on the
/// way, with their own tile and the one they picked both clear (all 28 hits in a colossus gym run, 2026-12-11).
/datum/bot_goal/megafauna_hunt/proc/step_by(turf/here, turf/T, list/danger)
	if(!here || !T || here.x == T.x || here.y == T.y)
		return null
	var/turf/ns = locate(here.x, T.y, here.z)
	var/turf/ew = locate(T.x, here.y, here.z)
	var/ns_ok = ns && !ns.density && !is_blocked_turf(ns, FALSE) && !bot_turf_is_deadly(ns) && !bot_vortex_walled(ns)
	var/ew_ok = ew && !ew.density && !is_blocked_turf(ew, FALSE) && !bot_turf_is_deadly(ew) && !bot_vortex_walled(ew)
	if(ns_ok && (!ew_ok || (danger[ns] || 0) <= (danger[ew] || 0)))
		return ns
	return ew_ok ? ew : null

/datum/bot_goal/megafauna_hunt/proc/best_tile(datum/bot_brain/bot, list/danger, reach, away = FALSE)
	var/mob/living/carbon/human/H = bot.owner
	var/turf/here = get_turf(H)
	var/turf/best
	var/best_score
	var/swooping = boss_aloft()
	last_danger = danger
	var/list/options = bot.gym_run ? list() : null
	// The middle of the open ground round it. A miner backing off a boss that follows it ends up at a wall, and there it's cornered: 32 of
	// the drake's 42 swings at it in the gym came by the room's walls (2026-12-12). It keeps to the open, circling the boss there.
	var/mid_x = 0
	var/mid_y = 0
	var/open_count = 0
	if(!away && !swooping)
		for(var/turf/open/N in range(6, here))
			if(!N.density && !bot_turf_is_deadly(N))
				mid_x += N.x
				mid_y += N.y
				open_count++
	if(open_count)
		mid_x /= open_count
		mid_y /= open_count
	// The swoop's red circle: out of it the shortest way, every tile of it as bad as the next, so by how far from its middle
	var/list/circles = list()
	var/list/safes = list()
	for(var/obj/effect/temp_visual/lava_safe/S in range(3, here))
		safes += get_turf(S)
	for(var/obj/effect/temp_visual/dragon_swoop/C in range(3, here))
		if(istype(C, /obj/effect/temp_visual/dragon_swoop/bubblegum))
			continue
		var/seen_at = tells[WEAKREF(C)]
		if(seen_at && world.time - seen_at >= reaction(bot))
			circles += get_turf(C)
	for(var/turf/open/T in range(1, here))
		// Not onto the boss or its skulls either: the step into one fails, and a miner that picked Legion's own tile by a wall stood there
		// bitten (gym, 2026-12-12: 11 of 32 swings at it in the fight)
		if(T != here && (is_blocked_turf(T, FALSE) || bot_turf_is_deadly(T) || isspaceturf(T) || bot_vortex_walled(T)))
			continue
		var/score = -(danger[T] || 0)
		// A diagonal step goes by one of the tiles beside it, and what's coming there counts too
		var/turf/by = step_by(here, T, danger)
		if(by)
			score -= danger[by] || 0
		else if(T.x != here.x && T.y != here.y)
			continue
		for(var/turf/middle in circles)
			score += min(get_dist(T, middle), 3) * 60
		// The fire arena's safe tiles: onto the nearest, the way there scored by how close it gets
		var/best_safe = 0
		for(var/turf/safe in safes)
			best_safe = max(best_safe, (3 - get_dist(T, safe)) * 50)
		score += best_safe
		if(boss && !boss.stat)
			var/d = get_dist(T, boss)
			if(away)
				score += d * 6
				if(d <= 1 && !swooping) //backing off with it at its elbow: anywhere but there (a corner had every step at the same distance)
					score -= 80
			else
				score += spacing_score(d, swooping) + boss_move_score(T, here, d, reach)
				// Any step that opens the gap counts for a lot when the colossus is this close. Seven hunters went down to it in the real
				// rounds, and nearly half of what they lost came one to three tiles off, where a volley is four bolts at once. The 22 that
				// lived took none at one or two tiles (boss_fight_read.py --trace over the real_b89 to real_b120 batches). Not a step into worse than
				// where it stands, though. With live gibtonite behind it, backing off the colossus walked it into the blast (gym b124).
				var/now_d = get_dist(here, boss)
				if(boss_kind == "colossus" && !spiral_on() && now_d <= colossus_too_close(reach) && (danger[T] || 0) <= (danger[here] || 0))
					score += (d - now_d) * 30
				if(d > reach && !(boss_kind == "colossus" && spiral_on()))
					score -= (d - reach) * 10
				// Six tiles off on a slant is further than the bolt flies (bot_bolt_reaches()). A hunter circled a colossus that stood still,
				// six and seven tiles off it on the diagonals, and never got a shot off in nine minutes (Bot Shift, 2026-12-12).
				else if(!swooping && !bot_bolt_reaches(T, boss, reach) && !(boss_kind == "colossus" && spiral_on()))
					score -= 20
				if(T != here && d == get_dist(here, boss))
					score += 2 //round it, not in and out
				// Not straight back to the tile it just left, with nothing coming there or here. Against the hierophant a miner stepped back
				// and forth between two tiles ten times a second, half its steps straight back (gym, 2026-12-11). Against the drake, bubblegum
				// and the colossus it was a third to a half of its steps.
				if(T == came_from && !danger[here])
					score -= 8
			// Not into a corner: room to get out of the next swoop or lava, the open tiles round it counted
			var/room = 0
			for(var/turf/open/N in range(2, T))
				if(!bot_turf_is_deadly(N) && !N.density && !bot_vortex_walled(N))
					room++
			score += room * 2
			// Room to back off into: the open tiles near it that are further from the boss. A miner backing off the drake or Legion step by
			// step ended in the room's corner with it alongside, every step from there as bad as standing, and stood there bitten till it
			// went down (gym, 2026-12-12: most of the drake and Legion deaths).
			if(!swooping)
				var/d_boss = get_dist(T, boss)
				var/way_out = 0
				for(var/turf/open/N in range(3, T))
					if(get_dist(N, boss) > d_boss && !N.density && !bot_turf_is_deadly(N) && !is_blocked_turf(N, TRUE))
						way_out++
				score += min(way_out, 12) * 3
			if(open_count)
				score -= sqrt((T.x - mid_x) ** 2 + (T.y - mid_y) ** 2) * 4
		// Never stood still in a fight: its breath goes where the bot was when it breathed, and a bot on the move is a tile off by the
		// time the flames get there. In a retreat a step still costs something, so it doesn't dither.
		if(T == here && !away)
			score -= 6
		else if(T != here && away && (!boss || get_dist(here, boss) > 2))
			score -= 3
		if(options)
			options += "[T.x - here.x],[T.y - here.y]=[score]"
		if(isnull(best_score) || score > best_score)
			best = T
			best_score = score
	if(options)
		last_options = jointext(options, " ")
	if(best)
		last_pick = "[best.x],[best.y] danger [danger[best] || 0] here [danger[here] || 0] score [best_score] bolts [bolts_up] at [world.time]"
	return best

/// Whether any tile it can step to from `here` is further from the boss, fire or no fire. Lava, chasms and walls don't count.
/datum/bot_goal/megafauna_hunt/proc/way_further_off(turf/here, list/danger)
	var/d = get_dist(here, boss)
	for(var/turf/open/T in range(1, here))
		if(T == here || get_dist(T, boss) <= d || is_blocked_turf(T, FALSE) || bot_turf_is_deadly(T) || bot_vortex_walled(T))
			continue
		if(T.x != here.x && T.y != here.y && !step_by(here, T, danger))
			continue
		return TRUE
	return FALSE

/// One step to `T` at a walk the bot can actually make
/datum/bot_goal/megafauna_hunt/proc/walk_one(datum/bot_brain/bot, turf/T)
	var/mob/living/carbon/human/H = bot.owner
	var/turf/here = get_turf(H)
	if(!T || T == here || world.time < next_move || H.incapacitated())
		return FALSE
	bot.stop_pursuit()
	var/turf/by = last_danger ? step_by(here, T, last_danger) : null
	if(by && by.x == T.x)
		// Move() only goes by the east or west tile when the other one is shut. This one goes a step at a time.
		if(H.Move(by, get_dir(here, by)) && get_turf(H) == by)
			H.Move(T, get_dir(by, T))
	else
		H.Move(T, get_dir(here, T))
	next_move = world.time + max(H.movement_delay(), 1)
	if(get_turf(H) != here)
		came_from = here
		return TRUE
	return FALSE

/// One look at a stage: start (hood up, note the kit), find (walk to where it was seen, then the GPS), fight, cool off (alight), retreat, jaunt, loot, gather.
/datum/bot_goal/megafauna_hunt/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(H.stat)
		// The boss dead and its chest still to open: a minute to come round, as a player who comes to beside it goes and opens it. The hunt
		// ended here, and a miner that came round three tiles from the drake's chest stood by it for six minutes (gym, night 2026-12-05)
		if(H.stat != DEAD && (step.stage == "loot" || step.stage == "gather") && ++down_waits <= 60)
			if(down_waits == 1)
				bot_log(bot, "MEGAFAUNA: down myself (stat [H.stat], [round(H.health)] health), [boss_name] dead: the chest when I come round")
			return step.again(bot, 1 SECONDS)
		bot_log(bot, "MEGAFAUNA: down myself (stat [H.stat], [round(H.health)] health)")
		return GOAL_STEP_FAIL
	switch(step.stage)
		if("start")
			health_at_start = H.health
			kit_worn = list()
			for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_ID, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
				var/obj/item/worn = H.get_item_by_slot(slot)
				if(worn)
					kit_worn[WEAKREF(worn)] = slot
			search_until = world.time + (bot.gym_run ? 3 MINUTES : 12 MINUTES) //it's a long walk across Lavaland
			// The explorer suit's hood up: with it down the head burns in the drake's fire, and whoever's alight burns all over
			var/obj/item/clothing/suit/hooded/suit = H.wear_suit
			if(istype(suit) && !suit.suittoggled && !H.head)
				suit.ToggleHood()
				bot_log(bot, "MEGAFAUNA: hood up")
			bot_log(bot, "MEGAFAUNA: going after [boss_name], last seen at [bot_coord(last_seen)]")
			bot.telemetry_event("megafauna", list("what" = "hunt", "boss" = boss_name))
			bot_tally("megafauna hunts")
			hunter = bot
			bot.megafauna_hunts++
			GLOB.bot_megafauna_hunts |= src
			step.stage = "find"
			return step.again(bot, 1)
		if("find")
			if(QDELETED(boss) || boss.stat == DEAD)
				// Its last shot did it: still a kill, and the loot (fight())
				if(shots)
					step.stage = "fight"
					return step.again(bot, 1)
				bot_log(bot, "MEGAFAUNA: [boss_name] is gone")
				return GOAL_STEP_FAIL
			if(bot_boss_in_sight(H, boss, BOT_SIGHT_RANGE))
				bot.stop_pursuit()
				fight_started = world.time
				boss_health_at_start = boss.health
				bot_log(bot, "MEGAFAUNA: [boss_name] in sight at [bot_coord(get_turf(boss))], [boss.health]/[boss.maxHealth]: fighting it")
				bot_say(H, pick(";Found the [boss_word()]. Going in.", "Right. Let's do this.", "There you are."))
				var/obj/item/gun/energy/kinetic_accelerator/KA = bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
				if(KA)
					bot.ready_in_hand(KA)
				step.stage = "fight" //and without it in hand, the fight's first look is for it on the floor
				return step.again(bot, 1)
			if(world.time > search_until)
				bot_log(bot, "MEGAFAUNA: no sign of [boss_name] where it was")
				LAZYREMOVE(bot.megafauna_seen, REF(boss))
				LAZYSET(bot.megafauna_rests, REF(boss), world.time + 20 MINUTES)
				return GOAL_STEP_FAIL
			// Legion's in the necropolis behind its gate till somebody knocks: up to the gate, and a knock
			var/obj/structure/necropolis_gate/legion_gate/gate = GLOB.necropolis_gate
			if(boss_kind == "Legion" && gate && !gate.open && gate.z == H.z && get_dist(H, gate) <= BOT_SIGHT_RANGE * 2)
				if(get_dist(H, gate) <= 1)
					if(!gate.changing_openness && world.time >= next_knock)
						next_knock = world.time + 10 SECONDS
						bot_log(bot, "MEGAFAUNA: knocking on [gate]")
						INVOKE_ASYNC(bot, TYPE_PROC_REF(/datum/bot_brain, use_atom_answering), gate, "Knock on the door?", "Proceed")
					return step.again(bot, 1 SECONDS)
				if(!bot.pursuing_kind && !bot.pursue(gate, "follow", force = TRUE) && ++step.tries > 20)
					bot_log(bot, "MEGAFAUNA: no way up to [gate]")
					LAZYSET(bot.megafauna_rests, REF(boss), world.time + 20 MINUTES)
					return GOAL_STEP_FAIL
				return step.again(bot, 5)
			// To where it was seen, and on to where it is when it comes into sight; with a GPS, where the signal is now
			if(world.time >= next_signal && bot.find_carried_tool(/obj/item/gps))
				next_signal = world.time + 10 SECONDS
				var/turf/now = get_turf(boss)
				if(now && get_dist(now, last_seen) > 3)
					last_seen = now
					bot.stop_pursuit()
			if(get_dist(H, last_seen) <= 1)
				return step.again(bot, 1 SECONDS) //there, looking round
			// A long way off across the rock (a GPS signal a hundred tiles away): walked and dug to, the way a miner tunnels
			if(get_dist(H, last_seen) > BOT_SIGHT_RANGE * 2 && treks >= 3)
				bot_log(bot, "MEGAFAUNA: no way across to [boss_name]")
				LAZYSET(bot.megafauna_rests, REF(boss), world.time + 20 MINUTES)
				return GOAL_STEP_FAIL
			if(get_dist(H, last_seen) > BOT_SIGHT_RANGE * 2 && ++treks <= 3)
				return bot.suspend_goal_for(new /datum/bot_goal/trek_to(last_seen)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
			if(!bot.pursuing_kind && !bot.pursue(last_seen, "follow", force = TRUE))
				// No route to the very tile (it's stood on it): a step that way, as anybody walks up on something in the open
				var/turf/toward = get_step_towards(H, last_seen)
				if(!toward || is_blocked_turf(toward, TRUE) || bot_turf_is_deadly(toward) || !walk_one(bot, toward))
					if(++step.tries > 20)
						bot_log(bot, "MEGAFAUNA: no way to where [boss_name] was")
						LAZYSET(bot.megafauna_rests, REF(boss), world.time + 20 MINUTES) //not again soon: the rock and lava between won't change
						return GOAL_STEP_FAIL
			// Close, it looks round every step: it comes into sight a step sooner
			return step.again(bot, get_dist(H, boss) <= BOT_SIGHT_RANGE * 2 ? 1 : 5)
		if("fight")
			return fight(bot, step)
		if("cool off")
			return cool_off(bot, step)
		if("retreat")
			return retreat(bot, step)
		if("jaunt")
			// Into the wormhole beside it, and home
			if(!is_mining_level(H.z) && !bot.gym_run)
				bot_log(bot, "MEGAFAUNA: jaunted out, home at [round(H.health)] health")
				return GOAL_STEP_FAIL
			var/obj/effect/portal/jaunt_tunnel/J = locate() in range(1, H)
			if(J && !H.incapacitated())
				walk_one(bot, get_turf(J))
			if(world.time > jaunt_until)
				step.stage = "fight" //it didn't open, or it closed: back to it
			return step.again(bot, 2)
		if("loot")
			return loot(bot, step)
		if("gather")
			return gather(bot, step)
	return GOAL_STEP_FAIL

/// One look of the fight: the medipen when it's going badly, out at a third of health (the jaunter if it has one), the accelerator back in hand, the dodge, then the shot when it's in reach.
/datum/bot_goal/megafauna_hunt/proc/fight(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	// Legion is down when the last of its bodies is: each one it splits into is fought in turn
	if(boss_kind == "Legion")
		if(!QDELETED(boss) && boss.stat != DEAD)
			boss_turf = get_turf(boss)
		if(retarget_legion(bot))
			boss_turf = get_turf(boss)
	if(QDELETED(boss) || boss.stat == DEAD)
		fell_at = QDELETED(boss) ? (fell_at || boss_turf || get_turf(H)) : get_turf(boss)
		down_at = world.time
		target = fell_at //bubblegum and the colossus are deleted as they die: a goal after something gone is dropped (bot_brain forget_deleted()), chest and all
		bot_log(bot, "MEGAFAUNA: [boss_name] down after [round((world.time - fight_started) / 10)] s, [shots] shots, [dodges] dodges, [pens] medipens, health [H.health]")
		bot.telemetry_event("megafauna", list("what" = "kill", "boss" = boss_name, "secs" = round((world.time - fight_started) / 10), "shots" = shots, "dodges" = dodges, "health" = H.health))
		bot_tally("megafauna killed")
		bot_say(H, pick(";[uppertext(boss_word())]'S DOWN!", ";Got the [boss_name]!", "Yes! YES!"))
		step.stage = "loot"
		return step.again(bot, 1 SECONDS)
	// Its belt on the floor at its feet (the fire took the jumpsuit it hung from): picked straight back up, the jaunter and the pens in it.
	// Left there until it wanted a pen, a hunter that had bought a jaunter backed off on foot at 20 health without it, and the drake caught
	// it (Bot Shift route1 run1, Charlie Vasquez, 2026-12-09).
	if(world.time >= next_regrab && !H.incapacitated())
		for(var/obj/item/fallen as anything in fallen_kit(H))
			next_regrab = world.time + 2 SECONDS
			if(!safe_to_stoop(bot, fallen))
				next_regrab = world.time + 5
				break
			if(bot.try_pickup_target(fallen, TRUE))
				bot_log(bot, "MEGAFAUNA: grabbed [fallen] off the floor")
				return step.again(bot, 2)
			break
	if(unload_fallen_belt(bot))
		return step.again(bot, 3)
	// A core out in the free hand once the fight starts going against it, so it goes on in the instant it's needed. Taken out at that moment,
	// the next blow landed first: bubblegum hits for 30 to 40, two in a second, and a miner at 32 health went down with one in its hand
	// (gym, 2026-12-12).
	if(H.health < H.maxHealth * min(heal_at() + 0.25, 0.9) && !H.get_inactive_held_item() && world.time >= bot.next_taser_time)
		var/obj/item/organ/regenerative_core/ready = bot.core_to_use()
		if(ready && !ready.inert && !(ready in H.held_items) && bot.ready_in_hand(ready))
			bot_log_verbose(bot, "MEGAFAUNA: [ready] out in my other hand for when it's needed")
			return step.again(bot, 2)
	// Going badly: a regenerative core first (all of it back at once, goals/legion_cores.dm), then the medipen, then out of it
	if(H.health < H.maxHealth * heal_at())
		var/core = bot.use_core(bot.core_to_use(), "the [boss_word()] fight")
		if(core == "drawn")
			return step.again(bot, 2)
		if(core)
			pens++
			bot.next_taser_time = world.time + 4
			return step.again(bot, 4)
	// The survival pen is for both: its leporazine brings the heat down (the suit keeps the flames off, not all the heat)
	if((H.health < H.maxHealth * heal_at() || (H.on_fire && H.bodytemperature > BODYTEMP_HEAT_DAMAGE_LIMIT + 40)) && world.time >= next_pen)
		var/obj/item/reagent_containers/hypospray/medipen/pen = bot.healing_pen(TRUE)
		if(!pen)
			// Its belt on the floor beside it (the fire took the jumpsuit it hung from): picked up, and the pen out of it next look. With
			// something coming down there, a moment later.
			var/stoop_later = FALSE
			for(var/obj/item/fallen as anything in fallen_kit(H))
				if(!safe_to_stoop(bot, fallen))
					stoop_later = TRUE
					continue
				if(bot.try_pickup_target(fallen, TRUE))
					bot_log(bot, "MEGAFAUNA: grabbed [fallen] off the floor")
					return step.again(bot, 2)
			if(stoop_later)
				next_pen = world.time + 5
			else
				var/list/pens = list()
				for(var/obj/item/reagent_containers/hypospray/medipen/P in H.GetAllContents())
					pens += "[P] ([P.reagents?.total_volume]u in [P.loc])"
				bot_log(bot, "MEGAFAUNA: no pen to use: [english_list(pens, "none on me")]")
				next_pen = world.time + 15 SECONDS
		else if(!bot.ready_in_hand(pen))
			bot_log(bot, "MEGAFAUNA: couldn't get [pen] out of [pen.loc]")
			next_pen = world.time + 3 SECONDS
		else
			next_pen = world.time + 15 SECONDS
			pens++
			bot_log(bot, "MEGAFAUNA: [pen] at [H.health] health, [round(H.bodytemperature)] K")
			H.face_atom(H)
			pen.melee_attack_chain(H, H)
			if(!pen.reagents?.total_volume)
				H.dropItemToGround(pen) //spent
			bot.next_taser_time = world.time + 4 //and a beat before the accelerator's back in hand
			return step.again(bot, 4)
	// Out at a third of its health, or a sixth with the drake nearly down and nothing left to heal with: a good player presses a fight it's
	// winning, and backs out of one it isn't
	var/obj/item/wormhole_jaunter/jaunter = bot.find_carried_tool(/obj/item/wormhole_jaunter)
	var/retreat_at = BOT_MEGAFAUNA_RETREAT_AT
	// A pen still working counts. Out at 64 the moment its pen went in, a miner was at 77 six seconds later and walking away (gym b23, 4 of 6
	// drake fights given up)
	var/heals = bot.healing_pen() || length(bot.carried_cores()) || H.reagents?.has_reagent(/datum/reagent/medicine/tricordrazine) || H.reagents?.has_reagent(/datum/reagent/medicine/omnizine)
	if(boss.health < boss.maxHealth * 0.25 && !heals)
		retreat_at = 0.15
	// On foot with no pen left, out while it still has the legs and the health for it: past forty hurt a body slows (a step took 0.26 s at
	// 60 health and 0.48 s near the end, against 0.1 s whole), and one bite is forty. Out at half, then at two thirds, a bite and a breath on
	// the way out were the end of it (gym, 2026-12-07).
	else if(!jaunter && !heals)
		retreat_at = BOT_MEGAFAUNA_RETREAT_ON_FOOT
	// A bite or two from down with the boss beside it and no core left (a pen heals too slowly for that): out through the jaunter at half. At
	// forty a hunter put a pen in, and the drake's next two bites killed it before the pen did anything (Bot Shift, 2026-12-12).
	if(jaunter && !length(bot.carried_cores()) && get_dist(H, boss) <= 2)
		retreat_at = max(retreat_at, 0.5)
	// The colossus at half too: a volley lands forty or more at once. A hunter put a pen in at 43, and the next volley had it down before the
	// pen did anything (Bot Shift batch real_b106_colossus run3, Jamie Novak).
	if(jaunter && !length(bot.carried_cores()) && boss_kind == "colossus")
		retreat_at = max(retreat_at, 0.5)
	// Alight and the heat through the suit, nothing to bring it down, and a roll is six seconds on the floor: out now, and the roll once clear
	// Not with a core on it (it heals burns as well), nor with the boss nearly down: 9 of 12 drake fights given up in the gym were given up
	// on this at over seventy health, one with the drake at 280 of 2500 (2026-12-12).
	// Nor straight after the survival pen, whose leporazine brings the heat down: 5 of 6 given up on b23 were given up a moment after the pen,
	// at 51 to 95 health.
	var/cooking = !jaunter && !heals && boss.health >= boss.maxHealth * 0.25 && H.on_fire && H.bodytemperature > BODYTEMP_HEAT_DAMAGE_LIMIT \
		&& H.health < H.maxHealth * 0.7 && !H.reagents?.has_reagent(/datum/reagent/medicine/leporazine)
	// A boss three shots from dead is finished, whatever it costs: walking away from it is the worse bet. A miner backed off a colossus at
	// 100 of 2500 and was shot down walking away (gym b27). Not Legion, which splits into more of itself.
	var/nearly_down = boss.health <= 150 && boss_kind != "Legion"
	// On foot there's no getting away from Legion, the colossus or bubblegum. Of 80 hunters that backed off one in the gym, 8 lived (b21 to
	// b31, Legion 0 of 44). It fights on with what it has. The drake gives up on whoever gets far enough off, and half of them lived.
	var/no_way_off = !jaunter && (boss_kind == "Legion" || boss_kind == "colossus" || boss_kind == "bubblegum")
	var/give_up = world.time > fight_started + fight_limit()
	if(!no_way_off && (H.health < H.maxHealth * retreat_at || cooking))
		give_up = TRUE
	if(!nearly_down && give_up)
		// The jaunter out, if it has one. With none, out on foot: a drake walks a tile in half a second, a miner several, and it gives up on
		// whoever gets eighteen tiles off (aggro_vision_range). Fighting on was the user's call once (2026-11-29) and lost about two fights in
		// three; breaking off was ruled in on 2026-12-07.
		if(jaunter && jaunter.turf_check(H) && world.time <= fight_started + fight_limit())
			if(jaunt_now(bot, step, jaunter))
				return step.again(bot, 2)
			// It didn't come to hand. It used to wait five seconds for a wormhole that never opened, stood beside the boss.
			bot_log(bot, "MEGAFAUNA: the jaunter didn't come to hand, out on foot")
		bot_log(bot, "MEGAFAUNA: backing off [boss_name] at [H.health] health, it at [boss.health]/[boss.maxHealth] ([shots] shots, [dodges] dodges)")
		bot.telemetry_event("megafauna", list("what" = "retreat", "boss" = boss_name, "health" = H.health, "boss_health" = boss.health))
		bot_tally("megafauna hunts broken off")
		bot_say(H, pick(";[capitalize(boss_word())]'s too much, pulling back.", "Nope. Out.", "Back off, back off!"))
		retreat_until = world.time + 40 SECONDS
		step.stage = "retreat"
		return step.again(bot, 1)
	var/obj/item/gun/energy/kinetic_accelerator/KA = bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
	if(!KA)
		// Knocked out of its hands (thrown by the landing, a roll): picked back up if it's near, as anybody would
		if(H.incapacitated())
			return step.again(bot, 5)
		var/obj/item/gun/energy/kinetic_accelerator/dropped = locate() in range(7, H) //six off, after a walk it had been pulled away on (Bot Shift mfboss1 run10)
		if(dropped && isturf(dropped.loc))
			if(H.Adjacent(dropped))
				if(bot.try_pickup_target(dropped, TRUE))
					bot_log(bot, "MEGAFAUNA: picked the accelerator back up")
				return step.again(bot, 2)
			// Over to it, still out of what's coming down
			var/list/near = read_danger(bot)
			var/turf/toward = get_step_towards(H, dropped)
			if(toward && !(near[toward] >= 25) && !is_blocked_turf(toward, TRUE) && !bot_turf_is_deadly(toward))
				walk_one(bot, toward)
			else
				walk_one(bot, best_tile(bot, near, 1))
			return step.again(bot, 1)
		bot_log(bot, "MEGAFAUNA: lost the accelerator")
		return GOAL_STEP_FAIL
	var/reach = 3 + bot_ka_mods(KA, /obj/item/borg/upgrade/modkit/range)
	boss_turf = get_turf(boss)
	fight_look_at = world.time
	// Skulls, Legion's or a legion's: a swat with the accelerator kills one, and leaves the charge for the boss. A shot at one is the boss's
	// next shot a second and a half later.
	if(world.time >= bot.next_taser_time && H.get_active_held_item() == KA && !H.incapacitated())
		for(var/mob/living/simple_animal/hostile/asteroid/hivelordbrood/skull in range(1, H))
			if(skull.stat || !H.Adjacent(skull))
				continue
			bot.next_taser_time = world.time + CLICK_CD_MELEE
			H.a_intent = INTENT_HARM
			INVOKE_ASYNC(bot, TYPE_PROC_REF(/datum/bot_brain, use_item_on), KA, skull, TRUE) //it waits a beat, as a click does
			bot_log_verbose(bot, "MEGAFAUNA: swatted [skull]")
			break
	// Its little ones and the wildlife that's joined in, before the boss (side_target())
	if(KA.can_shoot() && world.time >= bot.next_taser_time)
		var/mob/living/minion = side_target(bot)
		if(minion && H.get_active_held_item() != KA)
			bot.ready_in_hand(KA) //the shot is the next look's: the draw is an input of its own (hand_beat(), bot_human.dm)
		else if(minion)
			H.a_intent = INTENT_HARM
			H.face_atom(minion)
			H.changeNext_move(CLICK_CD_RANGE)
			bot.next_taser_time = world.time + CLICK_CD_RANGE
			bot.telemetry_clicked(minion)
			INVOKE_ASYNC(KA, TYPE_PROC_REF(/obj/item/gun, afterattack), minion, H, FALSE, null)
			bot_log_verbose(bot, "MEGAFAUNA: shot [minion] before the boss")
	var/list/danger = read_danger(bot)
	var/turf/here = get_turf(H)
	note_hurt(bot)
	// Where to be: out of what's coming first, then at range, then round it
	// Alight and the heat getting through the suit: clear of it, well clear, and the roll there (cool_off())
	if(H.on_fire && H.bodytemperature > BODYTEMP_HEAT_DAMAGE_LIMIT + 110)
		bot_log(bot, "MEGAFAUNA: alight and burning ([round(H.bodytemperature)] K): off to put it out")
		cool_until = world.time + 30 SECONDS
		step.stage = "cool off"
		return step.again(bot, 1)
	// The blood-drunk miner dashes in on whoever's past four and shoots its own accelerator from there. At three it lost no health in eight
	// fights; stood at the five two range mods reach, it was shot and cut down in ten of sixteen (gym, 2026-12-12).
	var/turf/go = best_tile(bot, danger, boss_kind == "blood-drunk miner" ? min(reach, 3) : reach)
	// Right up against the colossus or the drake with no step that gets it further off, it jaunts out while it still can. Frankie Dunmore
	// went from full health to dead in one volley two tiles from the colossus (Bot Shift batch real_b120_colossus run1), and a gym miner
	// stood boxed in by lava with the drake beside it until it was clawed down. Next to the drake it has a claw or two to spare at full health:
	// Ray Dubois jaunted out at 100 with the drake at 2050 and threw the fight away (real_b124_drake run1).
	var/boss_d = get_dist(here, boss)
	if(boss_d <= (boss_kind == "colossus" ? 2 : (boss_kind == "drake" && !boss_aloft()) ? 1 : 0) && (boss_kind == "colossus" || H.health < 85) && (!go || get_dist(go, boss) <= boss_d) && !H.incapacitated() && !way_further_off(here, danger))
		var/obj/item/wormhole_jaunter/way_out = bot.find_carried_tool(/obj/item/wormhole_jaunter)
		if(way_out && way_out.turf_check(H) && boss.health > 150) //three shots from dead it's finished off instead (nearly_down above)
			bot_log(bot, "MEGAFAUNA: boxed in [boss_d] off [boss_name] with nowhere further to go")
			if(jaunt_now(bot, step, way_out))
				return step.again(bot, 2)
	if(world.time >= next_move)
		note_orbit(here, go || here)
	if(go && go != here)
		var/was_danger = danger[here] || 0
		if(walk_one(bot, go) && was_danger >= 25)
			dodges++
			bot_tally("megafauna dodges")
			bot_log_verbose(bot, "MEGAFAUNA: dodged ([was_danger]) to [bot_coord(go)]")
	// Back in hand when it isn't, charged or not. A medipen out of the bag with a pickaxe in the other hand put the accelerator away, and one
	// put away empties and only charges in a hand (empty_if_not_held()). The shot below waited on a charge it could never get, and a miner
	// stood a tile from the blood-drunk miner with nothing in its hand while it was cut down (Bot Shift night9 run6, Jo Sandoval).
	if(H.get_active_held_item() != KA && world.time >= bot.next_taser_time && !H.incapacitated())
		if(!bot.ready_in_hand(KA))
			bot_log_verbose(bot, "MEGAFAUNA: couldn't get [KA] back in hand")
		return step.again(bot, 2)
	// The other hand kept free for a pen or a core: a pickaxe in it is what goes back in the bag, not the accelerator
	var/obj/item/off_hand = H.get_inactive_held_item()
	if(off_hand && off_hand != H.internal && !istype(off_hand, /obj/item/reagent_containers/hypospray/medipen) && !istype(off_hand, /obj/item/organ) \
		&& world.time >= next_off_hand_stow && world.time >= bot.next_taser_time)
		next_off_hand_stow = world.time + 10 SECONDS
		if(bot.stow_item(off_hand))
			bot_log_verbose(bot, "MEGAFAUNA: put [off_hand] away for a free hand")
			return step.again(bot, 2)
	// The shot: in reach, not while it's up in the air (nothing touches it then), and a clear line
	var/falls_short = shot_falls_short(H, reach) //every look, so it knows whether it's backing off
	if(!boss_aloft() && KA.can_shoot() && bot_bolt_reaches(H, boss, reach) && !falls_short && world.time >= bot.next_taser_time && bot.has_clear_shot(boss))
		if(H.get_active_held_item() != KA)
			bot.ready_in_hand(KA) //drawn now and shot a beat later, as above
			return step.again(bot, 2)
		H.a_intent = INTENT_HARM
		H.face_atom(boss)
		H.changeNext_move(CLICK_CD_RANGE)
		bot.next_taser_time = world.time + CLICK_CD_RANGE
		bot.telemetry_clicked(boss)
		INVOKE_ASYNC(KA, TYPE_PROC_REF(/obj/item/gun, afterattack), boss, H, FALSE, null)
		shots++
		last_shot_at = world.time
	// Out of sight and reach for long (it flew off, or the bot was thrown): back to finding it. Not while it's in view: the find walks
	// straight at it with no eye for what's coming, and miners that had backed off a colossus spiral walked back down its bolt lines
	// (gym, 2026-12-12: 119 of 357 hits).
	// Not straight off when it's close. A hunter that had backed off ten tiles lost the colossus behind a rock and walked back round it the
	// way it had seen it, into the colossus coming the other way, and died point blank (Bot Shift, 2026-12-12). Waiting, it comes round
	// into sight where the fight can weigh it.
	// Not one this look's shot has just killed. The blood-drunk miner's corpse is gone at once, and the hunt went to look for it and gave up
	// with the kill made (gym b49, 4 of 16).
	if(!QDELETED(boss) && boss.stat != DEAD && get_dist(H, boss) > BOT_SIGHT_RANGE + 3 && !bot_boss_in_sight(H, boss, BOT_SIGHT_RANGE + 6))
		if(!out_of_sight_since)
			out_of_sight_since = world.time
		if(get_dist(H, boss) > BOT_SIGHT_RANGE * 2 || world.time > out_of_sight_since + 8 SECONDS)
			out_of_sight_since = 0
			last_seen = get_turf(boss)
			search_until = world.time + 1 MINUTES
			step.stage = "find"
	else
		out_of_sight_since = 0
	return step.again(bot, 1)

/// Whether it has time to bend down for something on the floor. Not with the drake up in its swoop (it lands on whoever's under it), the boss
/// two tiles off or less, or anything coming down on either tile. A belt that fell when the fire burnt the jumpsuit off was picked up under
/// the swoop's landing in three of four lost drake fights (gym, 2026-12-12).
/datum/bot_goal/megafauna_hunt/proc/safe_to_stoop(datum/bot_brain/bot, atom/A)
	if(boss_aloft() || (!QDELETED(boss) && !boss.stat && get_dist(bot.owner, boss) <= 2))
		return FALSE
	var/list/danger = read_danger(bot)
	return danger[get_turf(bot.owner)] < 25 && danger[get_turf(A)] < 25

/// What hurt it, and how it stands once a second, for the log
/datum/bot_goal/megafauna_hunt/proc/note_hurt(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/turf/here = get_turf(H)
	// What hurt it, for the log: what it stood on and where the drake was
	if(last_health && H.health <= last_health - 8)
		var/list/on = list()
		for(var/obj/effect/E in here)
			on += E.name
		bot_log(bot, "MEGAFAUNA: hurt [last_health] to [H.health] (brute +[round(H.getBruteLoss() - last_brute)]) at [bot_coord(here)], [boss_word()] [get_dist(H, boss)] off[boss_aloft() ? " (up)" : ""], [H.on_fire ? "alight, " : ""]under me: [english_list(on, "nothing")][(bot.gym_run && boss) ? "; boss at [boss.x - here.x],[boss.y - here.y], last weighed [last_options]" : ""]")
	last_health = H.health
	last_brute = H.getBruteLoss()
	if(world.time >= next_status)
		next_status = world.time + (boss_kind == "colossus" ? 2 : 10) //the colossus's bolts: where it stood each step
		bot_log_verbose(bot, "MEGAFAUNA: status at [bot_coord(here)] [round(H.health)] (brute [round(H.getBruteLoss())], burn [round(H.getFireLoss())], oxy [round(H.getOxyLoss())][H.on_fire ? ", alight [H.fire_stacks]" : ""]), [boss_word()] [get_dist(H, boss)] off [boss.health][boss_aloft() ? " up" : ""], [shots] shots, temp [round(H.bodytemperature)], pens [bot_pen_list(H)], belt [H.belt ? "[H.belt] ([length(H.belt.contents)])" : "none"], hands [english_list(H.held_items, "empty")]")

/// Away from it and out of its fire while the flames on it burn out, and back to it once they're out
/datum/bot_goal/megafauna_hunt/proc/cool_off(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(boss) || boss.stat == DEAD)
		step.stage = "fight"
		return step.again(bot, 1)
	// The drake on its heels at half health, as in the fight. A hunter off to put itself out at 62 had the drake a tile behind it the whole
	// way, and one bite at 36 was the end (Bot Shift, 2026-12-12).
	var/obj/item/wormhole_jaunter/jaunter = bot.find_carried_tool(/obj/item/wormhole_jaunter)
	if(jaunter && !length(bot.carried_cores()) && get_dist(H, boss) <= 2 && H.health < H.maxHealth * 0.5 && !H.incapacitated() && jaunter.turf_check(H))
		if(jaunt_now(bot, step, jaunter))
			return step.again(bot, 2)
	if(!H.on_fire && !H.incapacitated())
		bot_log(bot, "MEGAFAUNA: put out, back at it")
		last_seen = get_turf(boss)
		search_until = world.time + 1 MINUTES
		step.stage = "find"
		return step.again(bot, 1)
	if(H.health < H.maxHealth * BOT_MEGAFAUNA_RETREAT_AT || world.time > cool_until)
		retreat_until = world.time + 40 SECONDS
		step.stage = "retreat"
		return step.again(bot, 1)
	if(H.incapacitated())
		return step.again(bot, 3) //rolling
	note_hurt(bot)
	var/list/danger = read_danger(bot)
	var/turf/here = get_turf(H)
	var/turf/go = best_tile(bot, danger, 0, away = TRUE)
	if(go && go != here)
		walk_one(bot, go)
	else if(world.time >= next_move && !bot.pursuing_kind)
		var/turf/out = bot.furthest_open_floor_from(boss, 12)
		if(out)
			bot.pursue(out, "follow", force = TRUE)
	return step.again(bot, 1)

/// The jaunter out of the fight: in hand and set off, the wormhole beside it to walk into (the jaunt stage). FALSE if it didn't come to hand.
/datum/bot_goal/megafauna_hunt/proc/jaunt_now(datum/bot_brain/bot, datum/bot_step/staged/step, obj/item/wormhole_jaunter/jaunter)
	var/mob/living/carbon/human/H = bot.owner
	bot_log(bot, "MEGAFAUNA: jaunting out at [H.health] health, it at [boss.health]/[boss.maxHealth]")
	bot.telemetry_event("megafauna", list("what" = "jaunt", "boss" = boss_name, "health" = H.health, "boss_health" = boss.health))
	if(!bot.ready_in_hand(jaunter))
		return FALSE
	bot_tally("megafauna hunts jaunted out of")
	jaunter.attack_self(H) //the wormhole opens beside it, and it walks in (try_move_adjacent())
	step.stage = "jaunt"
	jaunt_until = world.time + 5 SECONDS
	var/obj/effect/portal/jaunt_tunnel/J = locate() in range(1, H)
	if(J)
		walk_one(bot, get_turf(J))
	// The brain's own steps into it as well (step_into_jaunt(), bot_fighting.dm), whatever else drops the hunt meanwhile
	bot.jaunt_until = world.time + 3 SECONDS
	addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, step_into_jaunt)), 2)
	return TRUE

/// One look of the retreat: away a tile at a time while something's coming down or it's near, the long way off by route otherwise; ends the hunt when it's out of sight or the time is up.
/datum/bot_goal/megafauna_hunt/proc/retreat(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(boss) || boss.stat == DEAD)
		step.stage = "fight" //it died of what it had (the last bolt in the air)
		return step.again(bot, 1)
	var/far = get_dist(H, boss)
	if((far > BOT_SIGHT_RANGE + 3 && boss.target != H) || world.time > retreat_until)
		bot_log(bot, "MEGAFAUNA: away from [boss_name] at [H.health] health ([far] tiles)")
		return GOAL_STEP_FAIL //and the miners' own way home from there (miner_unfit_for_the_mine())
	note_hurt(bot)
	var/list/danger = read_danger(bot)
	var/turf/here = get_turf(H)
	// Something coming down on it: out of that first, a tile at a time
	var/threat = 0
	for(var/turf/T in range(1, here))
		threat = max(threat, danger[T] || 0)
	// Something coming down on it: a tile at a time, out from under it. Close with nothing coming, the way out by route: tile by tile a miner
	// in a corner with the drake beside it found no step that got further off, stood there, and was bitten to death (gym, 2026-12-07).
	if(threat >= 25 || (far <= 4 && !bot.pursuing_kind && !bot.furthest_open_floor_from(boss, BOT_MEGAFAUNA_CLEAR, min(far, 3))))
		var/turf/go = best_tile(bot, danger, 0, away = TRUE)
		if(go && go != here && walk_one(bot, go) && (danger[here] || 0) >= 25)
			dodges++
		return step.again(bot, 1)
	// Otherwise the long way off, by route: down a tunnel, round a corner, out of its reach
	if(!bot.pursuing_kind || !run_to || get_dist(H, run_to) <= 1)
		run_to = way_out(bot, min(far, 3))
		if(run_to)
			bot.pursue(run_to, "follow", force = TRUE)
	return step.again(bot, 2)

/// Where to run to: of the floor it can walk to without going back past the boss, the tile furthest from it. The first tile twenty off
/// (furthest_open_floor_from()) was as often the far end of the boss's own room as the tunnel out, and a miner backed into that end with
/// the drake following died there (gym, 2026-12-07). A player runs for the way out, the longest run there is.
/datum/bot_goal/megafauna_hunt/proc/way_out(datum/bot_brain/bot, keep_off)
	var/turf/start = get_turf(bot.owner)
	var/turf/from = get_turf(boss)
	if(!start || !from)
		return null
	// Steps from here, kept to what a route search takes on: the far end of a cave 58 steps off came back "no path", and the fallback was the
	// near end of the drake's room
	var/list/seen = list()
	seen[start] = 1
	var/list/queue = list(start)
	var/at = 1
	var/turf/best
	var/best_dist = get_dist(start, from)
	while(at <= length(queue) && length(queue) < BOT_MEGAFAUNA_WAY_OUT_TILES)
		var/turf/T = queue[at++]
		if(seen[T] > BOT_MEGAFAUNA_WAY_OUT_STEPS)
			continue
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || seen[next] || next.density || isspaceturf(next) || is_blocked_turf(next, TRUE) || bot_turf_is_deadly(next))
				continue
			seen[next] = seen[T] + 1
			var/dist = get_dist(next, from)
			if(dist < keep_off)
				continue //that way's by it
			queue += next
			if(dist > best_dist)
				best = next
				best_dist = dist
	return best

/// One look of the looting: the accelerator back if the roll dropped it, out of the last of the fire, the chest opened and what was in it taken (up to four things).
/datum/bot_goal/megafauna_hunt/proc/loot(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(!chest)
		for(var/obj/structure/closet/crate/necropolis/C in range(2, fell_at))
			chest = C
			break
		if(!chest)
			// What it drops loose instead of a chest (the blood-drunk miner's saw and accelerator): picked up off the floor
			if(length(boss_loot))
				return take_loose_loot(bot, step)
			bot_log(bot, "MEGAFAUNA: [boss_name]'s down and no chest to be seen")
			return GOAL_STEP_FAIL
	if(QDELETED(chest))
		return GOAL_STEP_FAIL
	if(H.incapacitated())
		return step.again(bot, 5) //rolling the flames out, now it's down
	// The accelerator first, if the roll put it on the floor (and the bot's own reflex goes after it too: one walk, not two)
	if(!bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
		var/obj/item/gun/energy/kinetic_accelerator/dropped = locate() in range(7, H)
		if(dropped && isturf(dropped.loc))
			if(H.Adjacent(dropped))
				bot.stop_pursuit()
				bot.try_pickup_target(dropped, TRUE)
				return step.again(bot, 3)
			if(++step.tries > 40)
				return GOAL_STEP_FAIL
			if(bot.pursue_target != dropped)
				bot.pursue(dropped, "follow", force = TRUE)
			return step.again(bot, 5)
	// Not while the last of its fire's still falling
	var/list/danger = read_danger(bot)
	if(danger[get_turf(H)])
		walk_one(bot, best_tile(bot, danger, 0))
		return step.again(bot, 2)
	if(!H.Adjacent(chest))
		// Walked over (walk_up_to turns back from Lavaland's air, and the mask's on for it)
		if(++step.tries > 40)
			bot_log(bot, "MEGAFAUNA: can't get to [chest]")
			return GOAL_STEP_FAIL
		if(bot.pursue_target != chest)
			bot.pursue(chest, "follow", force = TRUE)
		return step.again(bot, 5)
	bot.stop_pursuit()
	if(!chest.opened)
		chest_held = list()
		for(var/obj/item/I in chest)
			chest_held += I
		bot.use_atom(chest)
		bot.human_pause(chest)
		if(!chest.opened)
			if(++open_tries > 3)
				bot_log(bot, "MEGAFAUNA: [chest] won't open")
				return GOAL_STEP_FAIL
			return step.again(bot, 1 SECONDS)
	if(!loot_got)
		loot_got = list()
	var/list/got = loot_got
	for(var/obj/item/I in get_turf(chest))
		if(I.anchored || length(got) >= 4 || (chest_held && !(I in chest_held)))
			continue //what was in it, not the bot's own medipen lying by it
		if(bot.try_pickup_target(I, TRUE))
			bot.stow_item(I)
			got += I.name
			LAZYADD(bot.spoils, WEAKREF(I))
			I.AddComponent(/datum/component/bot_boss_loot, boss_name) //for the shift check: on the station, and whose
		else
			bot_log(bot, "MEGAFAUNA: couldn't take [I] (hands: [english_list(H.held_items, "empty")][H.incapacitated() ? ", down" : ""])")
			if(++take_tries <= 5)
				return step.again(bot, 1 SECONDS) //down rolling the flames out, or hands full for a moment: again
	bot.megafauna_loot_home = TRUE
	bot_log(bot, "CAPSTONE: [boss_name]'s chest opened: [length(got) ? english_list(got) : "nothing I could carry"]")
	bot.telemetry_event("capstone", list("what" = "megafauna chest", "boss" = boss_name, "loot" = english_list(got)))
	bot_tally("megafauna chests opened")
	bot_say(H, pick(";[capitalize(boss_word())] chest's mine. [length(got) ? "[got[1]]." : ""] Heading home.", ";Got the [boss_word()]'s loot, coming back up."))
	step.stage = "gather"
	return step.again(bot, 1 SECONDS)

/// Its belt in hand with no jumpsuit to hang it on (the fire took it): the jaunter, the pens and the cores out of it into the bag, one a look,
/// then the belt's left. Held, it went down again each time a hand was wanted for a core, the jaunter and pens with it. A hunter at 50 health
/// fought on with its jaunter on the floor until the drake killed it (filmed hunt, 2026-12-12). TRUE if it moved something.
/datum/bot_goal/megafauna_hunt/proc/unload_fallen_belt(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/item/storage/belt/belt = locate() in H.held_items
	if(!belt || H.w_uniform || H.incapacitated() || !(WEAKREF(belt) in kit_worn))
		return FALSE
	var/obj/item/storage/bag = H.back
	if(!istype(bag))
		return FALSE
	var/obj/item/wanted = locate(/obj/item/wormhole_jaunter) in belt
	if(!wanted)
		for(var/obj/item/reagent_containers/hypospray/medipen/pen in belt)
			if(pen.reagents?.total_volume)
				wanted = pen
				break
	if(!wanted)
		wanted = locate(/obj/item/organ/regenerative_core) in belt
	if(wanted && SEND_SIGNAL(bag, COMSIG_TRY_STORAGE_INSERT, wanted, H))
		bot_log(bot, "MEGAFAUNA: [wanted] out of [belt] into [bag], no jumpsuit to hang the belt on")
		return TRUE
	if(wanted)
		return FALSE //the bag's full: the belt's kept in hand
	kit_worn -= WEAKREF(belt)
	// Not just dropped. Off the knocked-away list too, or it's picked straight back up, and a hunter went from belt to floor and back
	// three times in a second beside the drake (gym b132).
	bot.set_down_for_good(belt)
	bot_log(bot, "MEGAFAUNA: left [belt], nothing in it I need")
	return TRUE

/// What it had on that's on the floor within a tile, the jaunter first. The drake's fire took a hunter's jumpsuit, and its belt, PDA, satchel
/// and jaunter fell from it. It picked up the belt and the PDA, never the jaunter in its pocket, and backed off at 20 health with nothing to
/// jaunt with (Bot Shift batch real_b97_miner run3, Taylor Huang).
/datum/bot_goal/megafauna_hunt/proc/fallen_kit(mob/living/carbon/human/H)
	. = list()
	for(var/datum/weakref/ref as anything in kit_worn)
		var/obj/item/fallen = ref.resolve()
		if(!fallen || !isturf(fallen.loc) || get_dist(H, fallen) > 1 || !worth_a_stoop(fallen))
			continue
		if(istype(fallen, /obj/item/wormhole_jaunter))
			. = list(fallen) + .
		else
			. += fallen

/// Whether something that fell off it is worth stooping for in the fight: the jaunter, or something with the jaunter, a pen or a core in it.
/// The rest waits for after (gather()). Taylor Huang stooped for a belt with none of them in it at 46 health beside the drake, and the drake
/// landed on it the next moment (Bot Shift batch real_b129_drake run2).
/datum/bot_goal/megafauna_hunt/proc/worth_a_stoop(obj/item/fallen)
	var/list/inside = fallen.GetAllContents()
	if(locate(/obj/item/wormhole_jaunter) in inside)
		return TRUE
	for(var/obj/item/reagent_containers/hypospray/medipen/pen in inside)
		if(pen.reagents?.total_volume)
			return TRUE
	for(var/obj/item/organ/regenerative_core/core in inside)
		if(!core.inert)
			return TRUE
	return FALSE

/// What fell off it in the fight, picked up before it goes: a jumpsuit burnt away takes the belt, the ID and the pockets with it
/datum/bot_goal/megafauna_hunt/proc/gather(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(H.incapacitated())
		return step.again(bot, 5)
	for(var/datum/weakref/ref as anything in kit_worn)
		var/obj/item/I = ref.resolve()
		if(!I || (I in H.GetAllContents()) || !isturf(I.loc) || get_dist(H, I) > 7)
			kit_worn -= ref
			continue
		if(!H.Adjacent(I))
			if(++step.tries > 60)
				return GOAL_STEP_SUCCESS
			if(!bot.pursuing_kind)
				bot.pursue(I, "follow", force = TRUE)
			return step.again(bot, 5)
		bot.stop_pursuit()
		if(bot.try_pickup_target(I, TRUE))
			var/slot = kit_worn[ref]
			if(!slot || !bot.wear(I, slot))
				bot.stow_item(I)
			bot_log(bot, "MEGAFAUNA: picked [I] back up")
		kit_worn -= ref
		return step.again(bot, 3)
	// Home by the jaunter with the loot, knocked about or with nothing left to heal with. Two hunters that won walked back through the
	// wildlife without one, and the legions, a goliath and a watcher killed both on the way (Bot Shift, 2026-12-12).
	// Or a long way from the shuttle. One walked 115 tiles back from a colossus at 81 health, into a goliath, a watcher and the ash drake.
	var/obj/docking_port/stationary/dock = bot_mining_dock(bot.my_z())
	var/far_out = !dock || get_dist(H, dock) > 60
	if(bot.megafauna_loot_home && bot.on_lavaland() && (H.health < H.maxHealth * 0.7 || !bot.healing_pen() || far_out))
		bot.jaunt_out("home with the [boss_name]'s loot")
	return GOAL_STEP_SUCCESS

/// On boss loot, so the shift check can see when it gets to the station (bot_shift.dm megafauna check)
/datum/component/bot_boss_loot
	var/boss_name
	var/came_home = FALSE

/// Marks a thing as a boss's loot (boss: its name), for the shift check to see it come home.
/datum/component/bot_boss_loot/Initialize(boss)
	if(!isitem(parent))
		return COMPONENT_INCOMPATIBLE
	boss_name = boss
	GLOB.bot_boss_loot += src

/datum/component/bot_boss_loot/Destroy()
	GLOB.bot_boss_loot -= src
	return ..()

GLOBAL_LIST_EMPTY(bot_boss_loot)

// ---------------------------------------------------------------------------------------------
// Fitting the accelerator's mods (bought at the vendor, mining_points.dm)
// ---------------------------------------------------------------------------------------------

/// A mod in its bag that isn't on the accelerator yet, and room on the accelerator for it
/datum/bot_brain/proc/modkit_to_fit()
	var/obj/item/gun/energy/kinetic_accelerator/KA = find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
	if(!KA)
		return null
	for(var/obj/item/borg/upgrade/modkit/M in owner.GetAllContents())
		if(M.minebot_exclusive || istype(M.loc, /obj/item/gun/energy/kinetic_accelerator))
			continue //on an accelerator already, or the minebot's
		if(KA.get_remaining_mod_capacity() >= M.cost)
			return M
	return null

/datum/bot_goal/fit_modkit
	lawful = TRUE
	doing = "fitting a mod to my accelerator"
	var/obj/item/borg/upgrade/modkit/kit

/datum/bot_goal/fit_modkit/New(obj/item/borg/upgrade/modkit/M)
	. = ..()
	kit = M
	target = M

/datum/bot_goal/fit_modkit/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// The mod onto the accelerator (the mod's install()). SUCCESS if it's on, FAIL if either is gone or it wouldn't go.
/datum/bot_goal/fit_modkit/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/item/gun/energy/kinetic_accelerator/KA = bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
	if(QDELETED(kit) || !KA || !(kit in H.GetAllContents()))
		return GOAL_STEP_FAIL
	// The accelerator in one hand and the mod clicked on it (kinetic_accelerator attackby(): the mod's install())
	if(!(KA in H.held_items) && !bot.ready_in_hand(KA, TRUE))
		return GOAL_STEP_FAIL
	if(H.get_active_held_item() == KA)
		H.swap_hand()
	if(!bot.use_item_on(kit, KA))
		return GOAL_STEP_FAIL
	if(kit.loc != KA)
		bot_log(bot, "couldn't get [kit] onto [KA]")
		return GOAL_STEP_FAIL
	bot_log(bot, "fitted [kit] to [KA]")
	bot_tally("accelerator mods fitted")
	return GOAL_STEP_SUCCESS

#undef BOT_MEGAFAUNA_REST
#undef BOT_MEGAFAUNA_MEMORY
#undef BOT_MEGAFAUNA_RETREAT_AT
#undef BOT_MEGAFAUNA_RETREAT_ON_FOOT
#undef BOT_MEGAFAUNA_CLEAR
#undef BOT_MEGAFAUNA_WAY_OUT_TILES
#undef BOT_MEGAFAUNA_WAY_OUT_STEPS
#undef BOT_STRANDED_CALL_AFTER
#undef BOT_STRANDED_WAIT

// ---------------------------------------------------------------------------------------------
// Bot Shift: bot-megafauna=1 (gym/bot_shift.dm)
// ---------------------------------------------------------------------------------------------

/// bot-megafauna=1: the miners start with a few shifts' savings on their cards (3,500 points, the kit's price: two damage mods, a medipen, a
/// jaunter), and the first of them is a bold miner who knows what it's doing, as a player who means to hunt is. The hunt itself is all theirs:
/// buying the kit, fitting it, the GPS, the walk, the fight. Judged at the end: PASS for a boss's loot on the station with its hunter alive,
/// FAIL for a hunter dead on a hunt, SKIP when nobody went.
/datum/bot_shift_check/megafauna
	name = "mining: a megafauna hunted and its chest brought home (bot-megafauna)"
	deadline = 0
	var/list/hunters = list()

/datum/bot_shift_check/megafauna/worker()
	if(!("bot-megafauna" in world.params))
		return null
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.brain && member.job == "Shaft Miner")
			return member.brain
	return null

/datum/bot_shift_check/megafauna/begin()
	var/first = TRUE
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(!member.brain || member.job != "Shaft Miner")
			continue
		var/obj/item/card/id/card = member.body?.get_idcard(FALSE)
		if(card)
			card.mining_points += 3500
		if(first)
			first = FALSE
			member.brain.skill_override = max(member.brain.get_skill(), 0.7)
			member.brain.nerve = max(member.brain.nerve, 0.6)
		shift.note("[member.name] (Shaft Miner) starts with [card?.mining_points] mining points[member.brain.megafauna_hunter() ? ", out for a boss" : ""]")
	var/list/bosses = list()
	for(var/mob/living/simple_animal/hostile/megafauna/M in GLOB.mob_living_list)
		if(is_mining_level(M.z) && M.stat != DEAD)
			bosses += "[M.name] at [M.x],[M.y]"
	shift.note("megafauna on Lavaland: [english_list(bosses, "none")]")
	if(world.params["bot-megafauna"] == "2")
		back_from_a_trip()

/// The boss bot-megafauna-boss names: drake (the default), colossus, bubblegum, miner, hierophant or legion
/datum/bot_shift_check/megafauna/proc/wanted_boss()
	switch(world.params["bot-megafauna-boss"])
		if("colossus")
			return /mob/living/simple_animal/hostile/megafauna/colossus
		if("bubblegum")
			return /mob/living/simple_animal/hostile/megafauna/bubblegum
		if("miner")
			return /mob/living/simple_animal/hostile/megafauna/blood_drunk_miner
		if("hierophant")
			return /mob/living/simple_animal/hostile/megafauna/hierophant
		if("legion")
			return /mob/living/simple_animal/hostile/megafauna/legion
	return /mob/living/simple_animal/hostile/megafauna/dragon

/// The boss for the test: one of that kind on Lavaland, or else one of the others the generator put down swapped for one where it stood.
/// Legion's always in its necropolis, behind the gate.
/datum/bot_shift_check/megafauna/proc/test_boss()
	var/path = wanted_boss()
	if(ispath(path, /mob/living/simple_animal/hostile/megafauna/colossus))
		GLOB.bot_colossus_hunts = TRUE
	if(ispath(path, /mob/living/simple_animal/hostile/megafauna/legion))
		GLOB.bot_legion_hunts = TRUE
	var/mob/living/simple_animal/hostile/megafauna/swap
	for(var/mob/living/simple_animal/hostile/megafauna/M in GLOB.mob_living_list)
		if(!is_mining_level(M.z) || M.stat == DEAD || !bot_huntable_megafauna(M))
			continue
		if(istype(M, path))
			return M
		if(!swap && !istype(M, /mob/living/simple_animal/hostile/megafauna/legion))
			swap = M
	if(!swap || ispath(path, /mob/living/simple_animal/hostile/megafauna/legion))
		return null
	var/turf/T = get_turf(swap)
	var/mob/living/simple_animal/hostile/megafauna/M = new path(T)
	shift.note("the [swap] at [T.x],[T.y] swapped for [M] for the test")
	qdel(swap)
	return M

/// bot-megafauna=2: the first hunter starts on the station as if back from a trip down, kitted out and knowing where a boss is (a GPS
/// reading from before): the level router (travel_to, foundation/atlas_levels.dm) takes it back down to it (back_down_after_megafauna()).
/// bot-megafauna-boss picks which (wanted_boss()), and the kit's what a hunter takes to that one: the cores bot_huntable_megafauna() asks for.
/datum/bot_shift_check/megafauna/proc/back_from_a_trip()
	var/mob/living/simple_animal/hostile/megafauna/drake = test_boss()
	for(var/datum/bot_shift_member/member as anything in shift.members)
		var/datum/bot_brain/B = member.brain
		var/mob/living/carbon/human/H = member.body
		if(!B || !H || member.job != "Shaft Miner" || !isturf(H.loc) || H.stat)
			continue //on foot: one in a mech is at its own trip
		if(!B.megafauna_hunter()) //the test's hunter: the first miner on foot, whoever it is
			B.skill_override = max(B.get_skill(), 0.7)
			B.nerve = max(B.nerve, 0.6)
		// Up on the station by the mining office's shuttle console, if the check found it already down (the miners go down at round start)
		if(B.on_lavaland())
			var/obj/docking_port/stationary/home = SSshuttle.getDock("mining_home")
			var/obj/machinery/computer/console = home && bot_mining_dock_console(home.z)
			var/turf/by = console && get_step(console, console.dir)
			if(!by || by.density)
				by = console && get_turf(console)
			if(by)
				B.drop_goals("taken up to the station for the test")
				H.forceMove(by)
		var/obj/item/gun/energy/kinetic_accelerator/KA = B.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
		if(!KA)
			KA = new(H.back || H.drop_location())
		// For the colossus three range mods and no damage mod (megafauna_kit_short())
		var/for_colossus = istype(drake, /mob/living/simple_animal/hostile/megafauna/colossus)
		if(for_colossus)
			for(var/obj/item/borg/upgrade/modkit/damage/mod in KA.modkits)
				mod.uninstall(KA)
				qdel(mod)
		else if(!bot_ka_mods(KA, /obj/item/borg/upgrade/modkit/damage))
			var/obj/item/borg/upgrade/modkit/damage/mod = new(H)
			mod.install(KA, H)
		for(var/i in bot_ka_mods(KA, /obj/item/borg/upgrade/modkit/range) + 1 to (for_colossus ? 3 : 2)) //what it buys (GLOB.bot_hunter_shopping)
			var/obj/item/borg/upgrade/modkit/range/reach = new(H)
			if(KA.get_remaining_mod_capacity() < reach.cost)
				qdel(reach)
				break
			reach.install(KA, H)
		if(!B.healing_pen())
			new /obj/item/reagent_containers/hypospray/medipen/survival(H.back || H.drop_location())
		if(!B.find_carried_tool(/obj/item/wormhole_jaunter)) //it buys one (GLOB.bot_hunter_shopping)
			new /obj/item/wormhole_jaunter(H.back || H.drop_location())
		// A full tank: on half a one it got down there, wouldn't go after the boss "without air in its tank" and went after the GPS's first
		// signal instead (Bot Shift, 2026-12-12)
		for(var/obj/item/tank/internals/tank in H.GetAllContents())
			if(tank.air_contents.return_pressure() < 900 && bot_tank_breathable(tank))
				tank.air_contents.assert_gas(/datum/gas/oxygen)
				tank.air_contents.moles[/datum/gas/oxygen] = (10 * ONE_ATMOSPHERE) * tank.volume / (R_IDEAL_GAS_EQUATION * T20C)
		var/cores_wanted = drake ? bot_megafauna_cores_wanted(drake) : 0
		for(var/i in length(B.carried_cores()) + 1 to cores_wanted)
			var/obj/item/organ/regenerative_core/legion/core = new(H.back || H.drop_location())
			core.preserved()
		if(!istype(H.wear_suit, /obj/item/clothing/suit/hooded/explorer))
			var/obj/item/clothing/suit/hooded/explorer/suit = new(H.drop_location())
			if(H.wear_suit)
				H.dropItemToGround(H.wear_suit)
			B.being_issued_kit = TRUE //the test's kit, not the bot dressing itself (equip_without_holding)
			H.equip_to_slot_or_del(suit, ITEM_SLOT_OCLOTHING)
			B.being_issued_kit = FALSE
		// A big tank in the suit, as it takes one off the outpost's rack before a hunt (megafauna_kit_short()). Sent down after the boss it walks
		// straight past the rack.
		if(!H.s_store)
			var/obj/item/tank/internals/oxygen/big = new(H.drop_location())
			B.being_issued_kit = TRUE
			if(!H.equip_to_slot_if_possible(big, ITEM_SLOT_SUITSTORE, FALSE, TRUE, TRUE))
				qdel(big)
			B.being_issued_kit = FALSE
		if(drake)
			LAZYSET(B.megafauna_seen, REF(drake), list(get_turf(drake), world.time))
			B.megafauna_only = drake.type
		shift.note("[member.name] starts on the station kitted out for a boss[drake ? ", knowing of [drake] at [drake.x],[drake.y]" : " (none of that kind on Lavaland)"]: [B.megafauna_kit_short(drake) || "nothing short"]")
		bot_log(B, "MEGAFAUNA: bot-megafauna=2: kitted out on the station[drake ? ", knowing of [drake] at [bot_coord(get_turf(drake))]" : ""]")
		if(drake)
			send_down(B, 0)
		return

/// The test's hunter goes by the router, not its mining round's ride (which would take it down as well): asked at its first free moment
/datum/bot_shift_check/megafauna/proc/send_down(datum/bot_brain/B, tries)
	if(QDELETED(B) || !B.owner || B.on_lavaland() || tries > 60)
		return
	if(B.state == BOT_STATE_WANDER && !B.current_goal && B.back_down_after_megafauna())
		return
	addtimer(CALLBACK(src, PROC_REF(send_down), B, tries + 1), 2 SECONDS)

/datum/bot_shift_check/megafauna/poll()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.megafauna_hunts && B.owner)
			hunters[B.owner.real_name] = B
	for(var/datum/component/bot_boss_loot/L as anything in GLOB.bot_boss_loot)
		if(L.came_home)
			continue
		var/atom/movable/holder = bot_outermost_holder(L.parent)
		var/turf/T = get_turf(L.parent)
		if(T && is_station_level(T.z) && isliving(holder))
			var/mob/living/carrier = holder
			if(carrier.stat != DEAD)
				L.came_home = TRUE
				shift.note("[name]: [L.parent] from the [L.boss_name] is on the station with [carrier.real_name]")

/datum/bot_shift_check/megafauna/proc/tally(what)
	return GLOB.bot_chaos.tallies[what] || 0

/datum/bot_shift_check/megafauna/proc/dead_hunters()
	. = list()
	for(var/name in hunters)
		var/datum/bot_brain/B = hunters[name]
		if(QDELETED(B) || !B.owner || B.owner.stat == DEAD)
			. += name

/datum/bot_shift_check/megafauna/proc/loot_home()
	. = 0
	for(var/datum/component/bot_boss_loot/L as anything in GLOB.bot_boss_loot)
		if(L.came_home && L.boss_name != "tendril") //a tendril chest's (goals/necropolis.dm) isn't a boss's
			.++

/datum/bot_shift_check/megafauna/outcome()
	if(!tally("megafauna hunts"))
		return "SKIP"
	if(length(dead_hunters()))
		return "FAIL"
	return loot_home() ? "PASS" : "SKIP"

/datum/bot_shift_check/megafauna/report()
	return "[tally("megafauna sighted")] sighted, [tally("megafauna found on the GPS")] on the GPS, [tally("accelerator mods fitted")] mods fitted, [tally("megafauna hunts")] hunts, [tally("megafauna killed")] killed, [tally("megafauna chests opened")] chests, [tally("megafauna hunts jaunted out of")] jaunted out, [tally("megafauna hunts broken off")] broken off, [loot_home()] loot home, hunters dead: [english_list(dead_hunters(), "none")]"
