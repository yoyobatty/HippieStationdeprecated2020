// A weapon on the floor in a fight, or after one (crew night, 2026-12-20).
//
// A bot that knocked a gun out of somebody's hand went on punching them, with the gun lying between the two of them, until they bent down
// and had it back. It had an eye for its own things on the floor (try_recover_knocked_item(), bot_reflexes.dm) and for something to hit
// with in reach (reach_for_weapon(), bot_fighting.dm), which leaves guns out. Now:
//  - in a fight, a weapon lying loose that's better than what it has, or that they'd be better off with, is taken when it's the closer
//    of the two or they're on the floor. In its own hand it's one less in theirs.
//  - sat on somebody for Security, or an officer who's just cuffed them, picks up what's lying by them first.
// Anybody but a beginner thinks of it (BOT_LOOSE_WEAPON_SKILL). What somebody else in the room dropped and is going back for is theirs.

#define BOT_LOOSE_WEAPON_SKILL 0.35
/// How far off one it'll go for in a fight, and how far round a prisoner it looks
#define BOT_LOOSE_WEAPON_REACH 2
#define BOT_SCENE_REACH 3
/// What's worth taking only so they can't have it (bot_weapon_worth()): a gun, a baton, a knife or better
#define BOT_WORTH_KEEPING_OFF_THEM 10
/// How long an officer gives to picking things up before the walk to the Brig
#define BOT_SCENE_TIME (12 SECONDS)

/datum/bot_brain
	/// When it last went for one, so one it can't get isn't clicked at all fight long
	var/next_weapon_grab = 0
	/// Weapon (weakref) -> until when it's had its go at it. With only the last one kept, six people round a nanosuit passed the same
	/// stungun and fire extinguisher between them eighty times (Bot Shift fights_s2 run11).
	var/list/weapons_gone_for

/// What a thing's worth in a fight to whoever has it: a gun over anything, then the stun baton, then whatever hits hardest.
/proc/bot_weapon_worth(obj/item/I)
	if(!I)
		return 0
	if(istype(I, /obj/item/gun))
		var/obj/item/gun/G = I
		return G.can_shoot() || bot_gun_has_a_shot(G) ? 60 : 12
	if(istype(I, /obj/item/melee/baton))
		return 40
	return bot_weapon_force(I)

/proc/bot_worth_in_hand(mob/living/carbon/human/H)
	. = 0
	for(var/obj/item/I in H.held_items)
		. = max(., bot_weapon_worth(I))

/// Whether somebody on their feet close by dropped I and will be back for it
/datum/bot_brain/proc/somebodys_to_pick_up(obj/item/I, mob/living/except)
	var/datum/weakref/ref = WEAKREF(I)
	for(var/mob/living/carbon/human/H in view(3, I))
		if(H != owner && H != except && H.stat == CONSCIOUS && !H.handcuffed && H.bot_brain && (ref in H.bot_brain.knocked_away))
			return TRUE
	return FALSE

/// Goes for a weapon lying loose between it and foe, from handle_combat() (bot_brain.dm). TRUE if that's this look's move.
/datum/bot_brain/proc/contest_weapon(mob/living/carbon/human/foe)
	if(!istype(foe) || !skill_at_least(BOT_LOOSE_WEAPON_SKILL) || world.time < next_weapon_grab || owner.next_move > world.time || fights_barehanded())
		return FALSE
	var/mine = bot_worth_in_hand(owner)
	var/theirs = bot_worth_in_hand(foe)
	var/down = is_subdued(foe)
	var/free_hand = length(owner.get_empty_held_indexes())
	var/obj/item/best
	var/best_worth = 0
	for(var/obj/item/I in view(BOT_LOOSE_WEAPON_REACH, owner))
		if(!isturf(I.loc) || I.anchored || bot_armed_bomb(I))
			continue
		var/worth = bot_weapon_worth(I)
		if(worth < BOT_COMBAT_WEAPON_FORCE || worth <= best_worth || LAZYACCESS(weapons_gone_for, WEAKREF(I)) > world.time)
			continue
		// Better than what it has by enough to bend down for, or something they mustn't have back and a hand free to take it with. In the
		// first shifts a brawl in the kitchen had the same knife and fire extinguisher picked up nineteen times.
		if(worth < mine + 5 && !(free_hand && worth >= BOT_WORTH_KEEPING_OFF_THEM && worth > theirs))
			continue
		var/far = get_dist(owner, I)
		if(far > 1 && !down)
			var/theirs_away = get_dist(foe, I)
			// They'd have it first. The same way off for both is a race, for somebody who knows what they're doing.
			if(theirs_away < far || (theirs_away == far && !skill_at_least(BOT_SKILL_MID)))
				continue
		best = I
		best_worth = worth
	if(!best || somebodys_to_pick_up(best, foe))
		return FALSE
	LAZYSET(weapons_gone_for, WEAKREF(best), world.time + (owner.Adjacent(best) ? 1 MINUTES : 2 SECONDS))
	if(!owner.Adjacent(best))
		if(get_turf(best) == get_turf(foe) || !combat_chase(best))
			return FALSE
		bot_log(src, "going for [best] before [foe] does")
		next_weapon_grab = world.time + 2 SECONDS
		addtimer(CALLBACK(src, PROC_REF(grab_when_there), best, foe, next_weapon_grab), 2)
		return TRUE
	next_weapon_grab = world.time + 3 SECONDS
	stop_pursuit()
	bot_log(src, "grabbing [best] before [foe] does")
	INVOKE_ASYNC(src, PROC_REF(grab_loose_weapon), best)
	return TRUE

/// On its way to I: bends down for it as it gets there, not at its next look a second later
/datum/bot_brain/proc/grab_when_there(obj/item/I, mob/living/foe, until)
	if(QDELETED(I) || QDELETED(owner) || !isturf(I.loc) || owner.incapacitated() || state != BOT_STATE_COMBAT || attacker != foe)
		return
	if(owner.Adjacent(I))
		stop_pursuit()
		grab_loose_weapon(I)
	else if(world.time < until)
		addtimer(CALLBACK(src, PROC_REF(grab_when_there), I, foe, until), 2)

/datum/bot_brain/proc/grab_loose_weapon(obj/item/I)
	if(take_in_hand(I)) //goals/take_item.dm
		next_weapon_grab = world.time + 10 SECONDS //it's armed: the fight, now
		LAZYSET(weapons_gone_for, WEAKREF(I), world.time + 1 MINUTES)
		bot_tally("took a weapon off the floor mid-fight")

/// The nearest weapon or contraband lying round somebody it has hold of, or null
/datum/bot_brain/proc/weapon_left_by(mob/living/carbon/human/H)
	for(var/obj/item/I in view(BOT_SCENE_REACH, H))
		if(!isturf(I.loc) || I.anchored || bot_armed_bomb(I) || (. && get_dist(owner, I) >= get_dist(owner, .)))
			continue
		// A crowbar on a workshop floor is only a crowbar
		if(!istype(I, /obj/item/gun) && !istype(I, /obj/item/melee) && !is_type_in_typecache(I, GLOB.bot_contraband))
			continue
		if(LAZYACCESS(left_for_good, WEAKREF(I)) > world.time || somebodys_to_pick_up(I, H))
			continue
		. = I

/// An officer with somebody in cuffs: what's lying round them first, then the Brig. Goes in front of brig_prisoner's steps.
/datum/bot_step/paced/clear_the_scene
	optional = TRUE
	max_clicks = 30
	var/ends_at = 0
	var/picked_up = 0
	var/list/tried

/datum/bot_step/paced/clear_the_scene/start(datum/bot_brain/bot)
	ends_at = world.time + BOT_SCENE_TIME
	picked_up = 0
	tried = list()
	return TRUE

/datum/bot_step/paced/clear_the_scene/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/brig_prisoner/G = bot.current_goal
	var/mob/living/carbon/human/P = istype(G) && G.prisoner
	if(QDELETED(P) || world.time > ends_at || get_dist(bot.owner, P) > BOT_SCENE_REACH + 1 || (P.pulledby && P.pulledby != bot.owner))
		return FALSE
	var/obj/item/I = bot.weapon_left_by(P)
	if(!I || tried[I] >= 2)
		return FALSE
	wait_for = 4
	if(!bot.owner.Adjacent(I))
		if((bot.pursuing_kind != "follow" || bot.pursue_target != I) && !bot.pursue(I, "follow", force = TRUE))
			tried[I] = 2
		return TRUE
	bot.stop_pursuit()
	tried[I]++
	if(bot.try_pickup_target(I))
		picked_up++
		bot_log(bot, "picked up [I] from where [P] was arrested")
		bot_tally("secured a weapon after an arrest")
	return TRUE

/datum/bot_step/paced/clear_the_scene/finish(datum/bot_brain/bot)
	bot.stop_pursuit()
	if(picked_up)
		bot_say(bot.owner, pick("I'll take that.", "That's evidence now.", "You won't be needing this."))
	return GOAL_STEP_SUCCESS
