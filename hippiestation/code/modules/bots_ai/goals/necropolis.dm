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
	var/obj/structure/spawner/lavaland/T = bot.tendril_to_raid()
	if(!T)
		return FALSE
	LAZYSET(bot.tendril_rests, REF(T), world.time + BOT_TENDRIL_REST)
	return bot.assign_goal(new /datum/bot_goal/tendril_raid(T))

/datum/bot_goal/tendril_raid
	lawful = TRUE
	doing = "going after a tendril"
	var/obj/structure/spawner/lavaland/tendril
	var/turf/tendril_turf
	var/obj/structure/closet/crate/necropolis/chest
	var/shots = 0
	/// When the ground goes: BOT_TENDRIL_COLLAPSE after it broke
	var/collapse_at = 0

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
			var/obj/item/gun/energy/kinetic_accelerator/KA = bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
			if(!KA)
				return GOAL_STEP_FAIL
			var/dist = get_dist(H, tendril)
			if(dist > 3)
				if(++step.actions > BOT_TENDRIL_MAX_WALKS)
					return GOAL_STEP_FAIL
				bot.pursue(tendril, "follow", force = TRUE)
				return step.again(bot, 1 SECONDS)
			bot.stop_pursuit()
			// The tendril first, as fast as the accelerator recharges: every half minute it lets out another, and a miner who turned on the
			// goliath first had the next one on it too, held by both sets of tentacles (gym, 2026-11-29: 0 of 4). Down, it lets out no more.
			if(!bot.ready_in_hand(KA))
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
					bot.pursue(chest, "follow", force = TRUE)
					return step.again(bot, 2)
				bot.stop_pursuit()
				H.start_pulling(chest)
				if(H.pulling != chest)
					return GOAL_STEP_FAIL
			// A step away from the hole, pulling
			var/turf/away = get_step_away(H, tendril_turf)
			if(away && !away.density && !istype(away, /turf/open/lava) && !istype(away, /turf/open/chasm))
				step(H, get_dir(H, away))
			return step.again(bot, 2)
		if("open")
			if(QDELETED(chest))
				return GOAL_STEP_FAIL
			if(!H.Adjacent(chest))
				return step.go_to(bot, chest)
			if(!chest.opened)
				bot.use_atom(chest)
				bot.human_pause(chest)
				if(!chest.opened)
					return GOAL_STEP_FAIL
			var/list/got = list()
			for(var/obj/item/I in get_turf(chest))
				if(I.anchored || length(got) >= 4)
					continue
				// Still pulling it, the chest was dragged a tile on as it opened and what fell out was two tiles off: a step over first
				H.stop_pulling()
				if(!H.Adjacent(I) && ++step.tries <= 6)
					step_towards(H, I)
					return step.again(bot, 3)
				if(bot.try_pickup_target(I, TRUE))
					bot.stow_item(I)
					got += I.name
			bot_log(bot, "CAPSTONE: necropolis chest off a tendril: [length(got) ? english_list(got) : "nothing I could carry"]")
			bot.telemetry_event("capstone", list("what" = "necropolis chest", "loot" = english_list(got)))
			bot_tally("necropolis chests opened")
			if(length(got))
				bot_say(H, pick(";Tendril's down. Got the chest.", ";Necropolis chest! [got[1]]."))
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

#undef BOT_TENDRIL_REACH
#undef BOT_TENDRIL_REST
#undef BOT_TENDRIL_START_HEALTH
#undef BOT_TENDRIL_QUIT_HEALTH
#undef BOT_TENDRIL_NERVE
#undef BOT_TENDRIL_MAX_SHOTS
#undef BOT_TENDRIL_MAX_WALKS
#undef BOT_TENDRIL_COLLAPSE
