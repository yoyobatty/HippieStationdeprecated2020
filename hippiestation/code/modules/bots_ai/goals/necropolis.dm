// Capstone 1 of CAPSTONE_SCOPE_2026-11-29, the first step: a necropolis chest off a tendril. Miners left the tendrils alone (exploring.dm
// keeps everybody out of the megafauna's arenas, rightly), and a tendril is what a miner with a kinetic accelerator takes on first:
//
//  - in close (the accelerator's bolt goes three tiles), the tendril's watchers, goliaths or legions fought as they come (fight_fauna())
//  - the tendril shot till it breaks (250 integrity, a few dozen kinetic bolts): it drops a chest and starts to collapse
//  - five seconds to get the chest clear, pulled away from it, before the ground within two tiles of it goes to chasm (necropolis_tendril.dm)
//  - the chest opened and what's in it taken, and back to the base as ever
//
// Shaft miners on Lavaland, healthy, with a charged accelerator, the bolder of them (nerve), one tendril at a time.
//
// How a bot comes to do this: the tendril_raid duty (below) looks for a tendril within BOT_TENDRIL_REACH of a miner that's at its ease on
// Lavaland, and starts the goal, which runs its stages (shoot, chest, open) a look at a time. The mining duty's chain (goals/mining.dm) picks
// the miner up again once the goal ends.

/// How far from a miner a tendril is worth the walk (tiles).
#define BOT_TENDRIL_REACH 35
/// How long a miner leaves a tendril alone once it has tried it, brought down or not.
#define BOT_TENDRIL_REST (15 MINUTES)
/// The share of its health a miner needs to start on one, and the share it gives up at.
#define BOT_TENDRIL_START_HEALTH 0.85
#define BOT_TENDRIL_QUIT_HEALTH 0.6
/// The nerve it takes to go after one (a powergamer or an apex player doesn't need it).
#define BOT_TENDRIL_NERVE 0.45
/// Shots at a tendril before it's called unbreakable, and looks of walking up to it before the walk is given up.
#define BOT_TENDRIL_MAX_SHOTS 120
#define BOT_TENDRIL_MAX_WALKS 100
/// How long after the tendril breaks the ground goes (necropolis_tendril.dm).
#define BOT_TENDRIL_COLLAPSE (5 SECONDS)

/datum/bot_brain
	/// Tendril (REF) -> when this miner may try it again
	var/list/tendril_rests
	/// The tendrils it has laid eyes on (REF -> TRUE), and when it last looked for one (note_tendrils())
	var/list/tendrils_seen
	var/next_tendril_look = 0

/// Tendrils in sight are remembered, a look every few seconds (from mind_fauna(), goals/mining.dm, and when a raid is asked about). There are
/// only a handful of them on the level, and only those near enough are looked at.
/datum/bot_brain/proc/note_tendrils(force = FALSE)
	if(!force && world.time < next_tendril_look)
		return
	next_tendril_look = world.time + 3 SECONDS
	for(var/obj/structure/spawner/lavaland/T as anything in GLOB.tendrils)
		if(QDELETED(T) || T.z != owner.z || LAZYACCESS(tendrils_seen, REF(T)) || get_dist(owner, T) > BOT_SIGHT_RANGE + 2)
			continue
		if(T in view(BOT_SIGHT_RANGE + 2, owner))
			LAZYSET(tendrils_seen, REF(T), TRUE)
			bot_log(src, "TENDRIL: saw one at [bot_coord(get_turf(T))], [get_dist(owner, T)] tiles off")
			bot_tally("tendrils seen")

/// The nearest necropolis tendril within 35 tiles that this miner has seen and hasn't tried in the last 15 minutes (needs an accelerator), or
/// null. Seen: a miner doesn't know where a tendril is behind the rock. Every tendril on the level within 35 tiles was known to the duty, and
/// miners crossing Lavaland turned off for ones 16, 33 and 22 tiles away, where a sight is seven (Bot Shift batch fin1205c run3 and run5,
/// Bailey Rourke, and run12, Casey Nakamura: the last was dropped hurt, an ancient goliath still at her).
/datum/bot_brain/proc/tendril_to_raid()
	if(!find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
		return null
	note_tendrils(TRUE)
	var/obj/structure/spawner/lavaland/best
	var/best_dist
	for(var/obj/structure/spawner/lavaland/T as anything in GLOB.tendrils)
		if(QDELETED(T) || T.z != owner.z || LAZYACCESS(tendril_rests, REF(T)) > world.time || !LAZYACCESS(tendrils_seen, REF(T)))
			continue
		if(gym_run && get_area(T) != get_area(owner))
			continue
		var/dist = get_dist(owner, T)
		if(dist > BOT_TENDRIL_REACH || (best && dist >= best_dist))
			continue
		best = T
		best_dist = dist
	return best

/datum/bot_duty/tendril_raid
	name = "taking on a tendril"
	jobs = list("Shaft Miner")
	tier = BOT_DUTY_WORK
	priority = 20
	interval_min = 300
	interval_max = 900

/// A healthy, bold miner on Lavaland with nothing better to do goes after a tendril (rested for 15 minutes whether it brings it down or not).
/datum/bot_duty/tendril_raid/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || (!bot.on_lavaland() && !bot.gym_run))
		return FALSE
	if(bot.owner.health < bot.owner.maxHealth * BOT_TENDRIL_START_HEALTH || bot.has_pressing_need())
		return FALSE
	if(bot.nerve < BOT_TENDRIL_NERVE && bot.playstyle != BOT_STYLE_POWERGAMER && !bot.is_apex())
		return FALSE
	if(bot.miner_ore_first())
		return FALSE //its first load comes before a tendril (goals/mining.dm): fin1205c run3 Bailey Rourke raided one in her first minute, 0 ore dug
	// Not right after running from the beasts. A miner drilled away from a tendril's two goliaths, went straight back to raid the tendril the moment
	// it was through, ran again a second later and was held and beaten to death (Bot Shift night7 run3, Corey Ishikawa).
	if(bot.next_run_for_it && world.time < bot.next_run_for_it + 1 MINUTES)
		return FALSE
	var/obj/structure/spawner/lavaland/T = bot.tendril_to_raid()
	if(!T)
		return FALSE
	LAZYSET(bot.tendril_rests, REF(T), world.time + BOT_TENDRIL_REST)
	return bot.assign_goal(new /datum/bot_goal/tendril_raid(T))

/datum/bot_goal/tendril_raid
	lawful = TRUE
	doing = "going after a tendril"
	var/obj/structure/spawner/lavaland/tendril
	/// Whether it's said it's saving the last shot for after the beast on it
	var/saved_last_shot = FALSE
	var/turf/tendril_turf
	var/obj/structure/closet/crate/necropolis/chest
	var/shots = 0
	/// When the ground goes: BOT_TENDRIL_COLLAPSE after it broke
	var/collapse_at = 0
	/// Looks spent waiting to be up again, or for the accelerator to be back in hand
	var/downed_waits = 0

/datum/bot_goal/tendril_raid/New(obj/structure/spawner/lavaland/T)
	. = ..()
	tendril = T
	tendril_turf = get_turf(T)
	target = T

/// The tendril, then the chest it dropped, then the turf it stood on.
/datum/bot_goal/tendril_raid/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = chest || tendril_turf

/datum/bot_goal/tendril_raid/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/tendril_raid/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()

/// The raid's own fight: while the tendril stands and the miner is within the bolt's three tiles of it (mind_fauna(), goals/mining.dm, leaves
/// the shots to it). On the walk there a beast in the way is the miner's ordinary business, shot as it comes (a goliath stood in a tunnel to
/// one was walked into 530 times, gym "a goliath stood in the way to a tendril"). Not with the chest to get out: a beast's blows there are the
/// ordinary fight's, and a miner left to drag it with a goliath at it was beaten to death on the spot.
/datum/bot_goal/tendril_raid/proc/holds_the_fight(datum/bot_brain/bot)
	return !QDELETED(tendril) && get_dist(bot.owner, tendril) <= 3

/// The tendril's beasts are the raid's own while it holds the fight: their blows don't start a fight apart (handle_combat(), bot_brain.dm).
/// That fight let a goliath go once it had landed no blow for eight seconds, kept off between shots, and the raid walked the miner straight
/// back up to it for the tendril (gym, night 2026-12-05: died 8 of the scenario's last 10 runs). The raid keeps off them and picks its
/// shots (staged_work()).
/datum/bot_goal/tendril_raid/fights_it_itself(datum/bot_brain/bot, mob/living/user)
	return holds_the_fight(bot) && istype(user, /mob/living/simple_animal/hostile/asteroid) && user.stat == CONSCIOUS

/// The tile beside the chest to take hold of it from: open, nobody stood on it, no tentacle showing, the nearest, and of those the furthest
/// from a beast close by. The walk to the chest itself went through the goliath stood beside it, and the collapse came with the miner still
/// behind it.
/datum/bot_goal/tendril_raid/proc/chest_side(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/beast = bot.fauna_close(4)
	var/turf/best
	var/best_score
	for(var/turf/open/T in orange(1, get_turf(chest)))
		if(is_blocked_turf(T) || bot_turf_is_deadly(T) || bot_tentacle_at(T))
			continue
		var/score = -2 * get_dist(H, T) + (beast ? get_dist(T, beast) : 0)
		if(isnull(best_score) || score > best_score)
			best = T
			best_score = score
	return best

/// The next step with the chest in tow: further from where the tendril stood than this one, not on to the chest, nothing in the way, no
/// tentacle, not lava or a chasm, and of those the furthest from the hole and from a beast close by.
/datum/bot_goal/tendril_raid/proc/drag_step(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/beast = bot.fauna_close(3)
	var/turf/here = get_turf(H)
	var/turf/best
	var/best_score
	for(var/turf/open/T in orange(1, here))
		if(get_dist(T, tendril_turf) <= get_dist(here, tendril_turf) || T == get_turf(chest))
			continue
		if(is_blocked_turf(T) || istype(T, /turf/open/lava) || istype(T, /turf/open/chasm) || bot_tentacle_at(T))
			continue
		var/score = 2 * get_dist(T, tendril_turf) + (beast ? get_dist(T, beast) : 0)
		if(isnull(best_score) || score > best_score)
			best = T
			best_score = score
	return best

/// One step out of a beast's reach that keeps the tendril within the bolt's three tiles: to a tile beside it further from the beast than where
/// it stands, with no tentacle showing, the furthest and with the most ways off it (bot_ways_off(), goals/mining.dm). The furthest alone was
/// the room's corner by the tendril, where the goliath's tentacles left it nowhere to step off them to. TRUE if it stepped.
/datum/bot_goal/tendril_raid/proc/keep_off(datum/bot_brain/bot, mob/living/beast)
	var/mob/living/carbon/human/H = bot.owner
	if(H.incapacitated() || H.buckled)
		return FALSE
	var/turf/here = get_turf(H)
	var/turf/best
	var/best_score
	var/here_dist = get_dist(here, beast)
	for(var/turf/open/T in orange(1, here))
		if(get_dist(T, tendril) > 3 || get_dist(T, beast) <= here_dist)
			continue
		if(is_blocked_turf(T, TRUE) || bot_turf_is_deadly(T) || bot_tentacle_at(T))
			continue
		var/score = 2 * get_dist(T, beast) + bot_ways_off(T)
		if(isnull(best_score) || score > best_score)
			best = T
			best_score = score
	if(!best)
		return FALSE
	bot.stop_pursuit()
	H.Move(best, get_dir(here, best))
	if(get_turf(H) == here)
		return FALSE
	bot_log(bot, "TENDRIL: a step out of [beast]'s reach, to [bot_coord(best)]")
	return TRUE

/// One look: too hurt ends it; "start" gets within three tiles and shoots as the accelerator recharges; "chest" pulls the chest out of the two tiles that
/// collapse; "open" opens it and takes up to four things.
/datum/bot_goal/tendril_raid/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(H.health < H.maxHealth * BOT_TENDRIL_QUIT_HEALTH && !QDELETED(tendril))
		bot_log(bot, "TENDRIL: too hurt to go on, [shots] shots in")
		return GOAL_STEP_FAIL //the base: the miners' own running back (fight_fauna()) takes it from here
	switch(step.stage)
		if("start")
			if(QDELETED(tendril))
				collapse_at = world.time + BOT_TENDRIL_COLLAPSE
				step.stage = "chest"
				return step.again(bot, 1)
			// Held by a tentacle or knocked flat, the accelerator out of its hand: the raid waits for it to be up and to have picked it back up
			// (mind_hands(), bot_reflexes.dm), as a player gets up and grabs it. It ended there, the miner on the floor and the goliath on it.
			var/obj/item/gun/energy/kinetic_accelerator/KA = bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
			if(H.incapacitated() || (!KA && (locate(/obj/item/gun/energy/kinetic_accelerator) in range(1, H))))
				if(++downed_waits > 30)
					bot_log(bot, "TENDRIL: down or without the accelerator thirty looks running, [shots] shots in")
					return GOAL_STEP_FAIL
				return step.again(bot, 1 SECONDS)
			if(!KA)
				bot_log(bot, "TENDRIL: no accelerator on me or by me, [shots] shots in")
				return GOAL_STEP_FAIL
			// In the bolt's range of the tendril (holds_the_fight()), a beast within two tiles: a step out of its reach first, still in range (keep_off()). A goliath walks a
			// tile in four seconds and hits only what's next to it, so the shots still go to the tendril; the beast is fought (fight_fauna(), bot_fighting.dm)
			// only when there's nowhere to step to, in the way of the tendril or in a corner.
			// A watcher shoots from wherever it is, so stepping off one does nothing. A miner stepped between two tiles beside one for fifteen
			// seconds and never got a shot off while it froze it (gym, 2026-12-12).
			var/mob/living/simple_animal/hostile/asteroid/beast = holds_the_fight(bot) && bot.fauna_close(2)
			if(beast)
				if(istype(beast, /mob/living/simple_animal/hostile/asteroid/basilisk) || !keep_off(bot, beast))
					bot.fight_fauna(beast)
				return step.again(bot, 3)
			var/dist = get_dist(H, tendril)
			if(dist > 3)
				if(++step.actions > BOT_TENDRIL_MAX_WALKS)
					bot_log(bot, "TENDRIL: [step.actions] walks and still [dist] tiles off it")
					return GOAL_STEP_FAIL
				bot.pursue(tendril, "follow", force = TRUE)
				return step.again(bot, 1 SECONDS)
			bot.stop_pursuit()
			// The last shot waits while a beast is close. Down, the tendril takes the ground two tiles round it five seconds on, and Lane
			// Sorensen had two watchers on it in those five seconds, was knocked down at the edge and went in with the chest (Bot Shift batch
			// real_b124_bubblegum run3).
			if(tendril.obj_integrity <= 60)
				var/mob/living/simple_animal/hostile/asteroid/after_me = bot.fauna_close(5)
				if(after_me)
					if(!saved_last_shot)
						saved_last_shot = TRUE
						bot_log(bot, "TENDRIL: one shot from down, [after_me] on me first")
					bot.fight_fauna(after_me)
					return step.again(bot, 3)
			// The tendril first, as fast as the accelerator recharges: every half minute it lets out another, and a miner who turned on the
			// goliath first had the next one on it too, held by both sets of tentacles (gym, 2026-11-29: 0 of 4). Down, it lets out no more.
			if(!bot.ready_in_hand(KA))
				bot_log(bot, "TENDRIL: couldn't get the accelerator in hand, [shots] shots in")
				return GOAL_STEP_FAIL
			if(!KA.can_shoot())
				return step.again(bot, 5) //recharging
			if(!shots)
				bot_log(bot, "TENDRIL: shooting [tendril] in [get_area_name(tendril, TRUE)]")
				bot_say(H, pick(";Going for a tendril.", "Right, this one's coming down.", "Tendril. Let's have it."))
			H.a_intent = INTENT_HARM
			H.face_atom(tendril)
			H.changeNext_move(CLICK_CD_RANGE)
			INVOKE_ASYNC(KA, TYPE_PROC_REF(/obj/item/gun, afterattack), tendril, H, FALSE, null)
			shots++
			if(shots > BOT_TENDRIL_MAX_SHOTS)
				bot_log(bot, "TENDRIL: [shots] shots and it's still standing")
				return GOAL_STEP_FAIL
			return step.again(bot, 5)
		if("chest")
			// Out of the middle with the chest before the ground goes: five seconds (/obj/effect/collapse)
			if(!chest)
				for(var/obj/structure/closet/crate/necropolis/C in range(1, tendril_turf))
					chest = C
					break
				if(!chest)
					bot_log(bot, "TENDRIL: it's down, and no chest to be seen")
					return GOAL_STEP_FAIL
				bot_log(bot, "TENDRIL: down after [shots] shots: the chest out before it collapses")
			if(QDELETED(chest))
				bot_log(bot, "TENDRIL: the chest went into the chasm")
				return GOAL_STEP_FAIL
			// Nearly out of time and still within the two tiles that go: the chest let go, and clear of it
			if(collapse_at && world.time > collapse_at - 1 SECONDS && get_dist(H, tendril_turf) <= 2)
				H.stop_pulling()
				bot.stop_pursuit()
				var/turf/out = get_step_away(H, tendril_turf)
				if(out)
					step(H, get_dir(H, out))
				if(world.time > collapse_at + 1 SECONDS)
					bot_log(bot, "TENDRIL: no time to get the chest clear")
					return GOAL_STEP_FAIL
				return step.again(bot, 2)
			if(get_dist(chest, tendril_turf) >= 3)
				H.stop_pulling()
				step.stage = "open"
				return step.again(bot, 1 SECONDS)
			if(H.pulling != chest)
				if(!H.Adjacent(chest))
					var/turf/side = chest_side(bot)
					if(side)
						bot.pursue(side, "follow", force = TRUE) //not "goal": arriving at a goal's walk is the goal done
					else
						bot.pursue(chest, "follow", force = TRUE)
					return step.again(bot, 2)
				bot.stop_pursuit()
				H.start_pulling(chest)
				if(H.pulling != chest)
					bot_log(bot, "TENDRIL: couldn't take hold of the chest ([H.incapacitated() ? "down" : "up"], [H.pulling ? "pulling [H.pulling]" : "pulling nothing"])")
					return GOAL_STEP_FAIL
			// A step away from the hole, pulling, and away from a beast by it where there's the choice (drag_step())
			var/turf/away = drag_step(bot)
			if(away)
				step(H, get_dir(H, away))
			return step.again(bot, 2)
		if("open")
			if(QDELETED(chest))
				bot_log(bot, "TENDRIL: the chest's gone before it was opened")
				return GOAL_STEP_FAIL
			if(!H.Adjacent(chest))
				return step.go_to(bot, chest)
			if(!chest.opened)
				bot.use_atom(chest)
				bot.human_pause(chest)
				if(!chest.opened)
					var/list/why = list()
					if(QDELETED(chest))
						why += "gone"
					else
						if(!H.Adjacent(chest))
							why += "out of reach"
						if(!(H.mobility_flags & MOBILITY_STAND))
							why += "not on my feet"
						if(chest.welded || chest.locked)
							why += "shut fast"
						for(var/mob/living/L in get_turf(chest))
							why += "[L] on it"
					// Moved off it in the pause before the click (getting back from the ground going, a blow): another go, from beside it
					if(!QDELETED(chest) && ++step.tries <= 4)
						bot_log(bot, "TENDRIL: the chest didn't open ([length(why) ? jointext(why, ", ") : "no reason seen"]) - again")
						return step.again(bot, 3)
					bot_log(bot, "TENDRIL: the chest wouldn't open ([length(why) ? jointext(why, ", ") : "no reason seen"])")
					return GOAL_STEP_FAIL
			var/list/got = list()
			for(var/obj/item/I in get_turf(chest))
				if(I.anchored || length(got) >= 4)
					continue
				// Still pulling it, the chest was dragged a tile on as it opened and what fell out was two tiles off: a step over first
				H.stop_pulling()
				if(!H.Adjacent(I) && ++step.tries <= 6)
					// Not on to a tentacle that's showing: it had just stepped off one, and stepped back on to it for the loot
					if(!bot_tentacle_at(get_step_towards(H, I)))
						step_towards(H, I)
					return step.again(bot, 3)
				if(bot.try_pickup_target(I, TRUE))
					bot.stow_item(I)
					got += I.name
					// The finder's (goals/lavaland_gear.dm: worn, fitted or used, not handed in), and seen when it gets home
					LAZYADD(bot.spoils, WEAKREF(I))
					I.AddComponent(/datum/component/bot_boss_loot, "tendril")
			bot_log(bot, "CAPSTONE: necropolis chest off a tendril: [length(got) ? english_list(got) : "nothing I could carry"]")
			bot.telemetry_event("capstone", list("what" = "necropolis chest", "loot" = english_list(got)))
			bot_tally("necropolis chests opened")
			if(length(got))
				bot_say(H, pick(";Tendril's down. Got the chest.", ";Necropolis chest! [got[1]]."))
				addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, gear_up_from_loot)), rand(3, 6) SECONDS) //a look at it and on with it
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// The ground round a fallen tendril, from a second and a half before it goes until it has: the turf, and the collapse it goes with
/// (bot_turf_is_deadly(), bot_pathing_permissive.dm)
GLOBAL_LIST_EMPTY(bot_caving_turfs)

/// When the ground round it goes (collapse(), five seconds on)
/obj/effect/collapse/var/caves_at = 0

/// A tendril falls, and five seconds on the ground within two tiles of it goes to chasm ("Get back!"): whoever's on it falls in. Only the raid's
/// chest stage knew, so a miner fighting the tendril's goliath then (the ordinary fight, once the tendril's down) stood or kited on that ground
/// and fell: most of the tendril capstone's deaths (gym, night 2026-12-05). A bot in sight of it gets off that ground in time, whatever it's
/// doing (clear_of_collapse()), and those tiles count as deadly for the last second and a half. Not before: the chest is beside the tendril.
/obj/effect/collapse/Initialize()
	. = ..()
	caves_at = world.time + 50
	addtimer(CALLBACK(src, PROC_REF(bot_mark_caving)), 35)
	if(GLOB.bot_reflexes_off)
		return
	for(var/mob/living/carbon/human/H in range(7, src))
		if(H.bot_brain)
			for(var/delay in 10 to 48 step 3)
				addtimer(CALLBACK(H.bot_brain, TYPE_PROC_REF(/datum/bot_brain, clear_of_collapse), src), delay)

/obj/effect/collapse/proc/bot_mark_caving()
	for(var/turf/T in range(2, src))
		GLOB.bot_caving_turfs[T] = src
		station_picture_changed(T) //bare basalt is open floor in the route engine's picture until it's told

/obj/effect/collapse/Destroy()
	var/list/gone = list()
	for(var/T in GLOB.bot_caving_turfs)
		if(GLOB.bot_caving_turfs[T] == src)
			gone += T
			station_picture_changed(T)
	GLOB.bot_caving_turfs -= gone
	return ..()

/// The shortest walk off the ground that goes with a fallen tendril (within two tiles of it): the tiles to step on, in order, or null if
/// there's none. Straight steps only, round what's dense (a beast stood in the way too), tentacles and lava; at most about eighty tiles looked at.
/proc/bot_way_out_of(turf/start, obj/effect/collapse/C)
	var/list/came = list()
	came[start] = start
	var/list/queue = list(start)
	var/i = 0
	while(i < length(queue) && i < 80)
		var/turf/T = queue[++i]
		if(get_dist(T, C) > 2)
			var/list/path = list()
			while(T != start)
				path.Insert(1, T)
				T = came[T]
			return path
		for(var/direction in GLOB.cardinals)
			var/turf/open/next = get_step(T, direction)
			if(!istype(next) || came[next] || is_blocked_turf(next) || bot_tentacle_at(next))
				continue
			if(!GLOB.bot_caving_turfs[next] && bot_turf_is_deadly(next))
				continue
			came[next] = T
			queue += next
	return null

/// A look, a second after a tendril it can see falls and every 0.3 s until its ground goes: on that ground, the way off it (bot_way_out_of()),
/// and once the steps it takes leave a second to spare and no more, a step along it, the chest coming too if it's pulling it.
/datum/bot_brain/proc/clear_of_collapse(obj/effect/collapse/C)
	if(QDELETED(C) || QDELETED(owner) || !isturf(owner.loc) || owner.incapacitated() || owner.buckled)
		return
	var/turf/here = owner.loc
	if(here.z != C.z || get_dist(here, C) > 2)
		return
	var/list/path = bot_way_out_of(here, C)
	if(!length(path))
		return
	// On the raid with the chest to get out, it stays for that while the steps off leave a second to spare; anything else, off it now
	if(istype(current_goal, /datum/bot_goal/tendril_raid) && state == BOT_STATE_GOAL && C.caves_at - world.time > length(path) * 3 + 10)
		return
	var/turf/next = path[1]
	stop_pursuit()
	bot_log(src, "the ground's going where the tendril was - off it, [length(path)] step\s, to [bot_coord(next)]")
	owner.Move(next, get_dir(here, next))

#undef BOT_TENDRIL_REACH
#undef BOT_TENDRIL_REST
#undef BOT_TENDRIL_START_HEALTH
#undef BOT_TENDRIL_QUIT_HEALTH
#undef BOT_TENDRIL_NERVE
#undef BOT_TENDRIL_MAX_SHOTS
#undef BOT_TENDRIL_MAX_WALKS
#undef BOT_TENDRIL_COLLAPSE
