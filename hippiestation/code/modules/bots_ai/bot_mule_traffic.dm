// MULE traffic: one of the crew and a MULEbot driving its route.
//
// A MULE drives a fixed route a step at a time (mulebot.dm process_bot(): `path`, three steps a burst), never steps aside, and can't be
// pushed or swapped with. To a walk it was a wall: three bumps and the errand was given up, "can't get past the MULEbot". 170 of those in
// 24 rounds (Bot Watch batches watch5 and watch6, 2026-12-03), nearly all at a MULE on the move: MULE #1 crossed MetaStation in 18 s and
// every bot it met on the way dropped what it was doing (blocker_report.py).
//  - A MULE driving on ahead of it: walked behind till it's out of the way, as a person walks behind a cart.
//  - A MULE coming at it down the hall: a step out of its route (back to where there's room, in a one-wide hall), and on once it's gone by.
//  - In a hurry and on the wrong side of the law (a traitor, an antagonist or a powergamer chasing or running, or anybody in real danger:
//    destruction_allowed()), with something heavy to hand: the MULE in its way is smashed, as a player in a hurry does.
// A MULE that's parked or stuck is the route planner's (bot_parked_mule(): walked round) and try_clear_obstruction()'s, as before.

/// How near a MULE on the move has to be before it's minded (tiles)
#define BOT_MULE_SEE 4
/// How many tiles of a MULE's route ahead of it count as "coming at me"
#define BOT_MULE_AHEAD 4
/// Standing still: how far along a MULE's route it looks, and how near the MULE is, for "I'm in its way" (two seconds of its driving)
#define BOT_MULE_REFLEX_AHEAD 6
/// How many tiles of its route a step aside keeps clear of
#define BOT_MULE_ROUTE_CLEAR 12
/// How much of the rest of its route is looked along for "it's gone by"
#define BOT_MULE_GONE_BY 30
/// Longest it waits behind one MULE before it's a blocker like any other (try_clear_obstruction()): one held up itself isn't going anywhere
#define BOT_MULE_WAIT (8 SECONDS)
/// The same, with room beside it to go round it (a wide hall): a moment, as a player waits for a cart, then round it
#define BOT_MULE_ROUND_WAIT (2 SECONDS)
/// Longest it stands aside for one MULE
#define BOT_MULE_DODGE_TIME (20 SECONDS)
/// After a stand-aside that ran out, how long that MULE is left to the old way (round it, or given up on)
#define BOT_MULE_DODGE_REST (30 SECONDS)
/// The least a swing has to do to be worth smashing a MULE with (50 health: five swings of a toolbox)
#define BOT_MULE_SMASH_FORCE 10
/// Swings at one MULE before it's left to the old way
#define BOT_MULE_SMASH_SWINGS 10

/datum/bot_brain
	/// The MULE it's stood aside for (a weakref), and till when it stands aside
	var/datum/weakref/mule_dodging
	var/mule_dodge_until = 0
	/// A MULE whose stand-aside ran out, and till when it's left to the old way
	var/datum/weakref/mule_dodge_spent
	var/mule_dodge_spent_until = 0
	/// The MULE it's walking behind (a weakref), since when it's stood where it is (and where), and when it last waited on it
	var/datum/weakref/mule_waiting_on
	var/mule_wait_since = 0
	var/turf/mule_wait_turf
	var/mule_wait_last = 0
	/// The MULE it's smashing (a weakref), and the swings so far
	var/datum/weakref/mule_smashing
	var/mule_smash_swings = 0

/// The MULEs on the move this tick, looked up once a tick: every bot on a walk asks before each step, and a station has twenty-odd bots
/// for its handful of MULEs (batch mule2: 0.43 ms a game second going through them all on every step)
/proc/bot_driving_mules()
	var/static/list/driving = list()
	var/static/looked_at = -1
	if(looked_at != world.time)
		looked_at = world.time
		driving = list()
		for(var/mob/living/simple_animal/bot/mulebot/M in GLOB.bots_list)
			if(bot_mule_driving(M))
				driving += M
	return driving

/// A MULE on the move: on, driving to somewhere (a delivery, home, or held up a moment), with route left
/proc/bot_mule_driving(mob/living/simple_animal/bot/mulebot/M)
	if(QDELETED(M) || !M.on || !isturf(M.loc) || !length(M.path) || !M.target)
		return FALSE
	return M.mode == BOT_DELIVER || M.mode == BOT_GO_HOME || M.mode == BOT_BLOCKED

/// Where it is and the next `n` tiles of its route
/proc/bot_mule_route(mob/living/simple_animal/bot/mulebot/M, n)
	. = list(get_turf(M))
	var/list/route = M.path
	for(var/i in 1 to min(n, length(route)))
		. += route[i]

/// A MULE on the move whose next few tiles go through `T`
/proc/bot_mule_bearing_down(mob/living/simple_animal/bot/mulebot/M, turf/T)
	if(!bot_mule_driving(M))
		return FALSE
	var/list/route = M.path
	for(var/i in 1 to min(BOT_MULE_AHEAD, length(route)))
		if(route[i] == T)
			return TRUE
	return FALSE

/// Before each step of a walk (do_step_next_node(), on_stuck_timeout()): a MULE on the move ahead of it or coming at it. TRUE if this step is
/// taken up with it (a wait behind it, a step out of its way or a wait there), the next one scheduled.
/datum/bot_brain/proc/mule_traffic()
	if(!current_path || !current_path.len || in_mech())
		return FALSE
	var/turf/here = get_turf(owner)
	if(!here)
		return FALSE
	var/mob/living/simple_animal/bot/mulebot/dodging = mule_dodging?.resolve()
	if(dodging)
		if(world.time < mule_dodge_until && !mule_gone_by(dodging, here))
			if(here in bot_mule_route(dodging, BOT_MULE_ROUTE_CLEAR)) //still on its way: on out of it (back to the gap, in a one-wide hall)
				dodge_step(dodging, here)
			schedule_step(max(2, owner.movement_delay()))
			return TRUE
		mule_dodging = null
		if(world.time >= mule_dodge_until)
			bot_log(src, "[dodging] isn't going by - on my way")
			mule_dodge_spent = WEAKREF(dodging)
			mule_dodge_spent_until = world.time + BOT_MULE_DODGE_REST
		else
			bot_log(src, "[dodging] has gone by - on my way again")
		// On into the checks below: gone by, it can still be on the tile it steps back on to (batch mule1, 2026-12-03: three bots off
		// the route in a doorway walked into MULE #3 three times in 70 ms, as it drove off, and gave their walks up)
	// The tile it steps on to next: a new route starts with the tile it's on (do_step_next_node() cuts it after this). Read as [1], the
	// first step of a walk began beside a MULE looked at its own tile and walked into the MULE as before.
	var/at = current_path.Find(here)
	if(at >= current_path.len)
		return FALSE
	var/turf/next_node = current_path[at + 1]
	// The tile its step goes on to: off the route (stood aside for a MULE), the next node can be a diagonal or two tiles off
	var/turf/step_tile = get_dist(here, next_node) <= 1 ? next_node : get_step(here, get_dir(here, next_node))
	for(var/mob/living/simple_animal/bot/mulebot/M as anything in bot_driving_mules())
		if(M.z != here.z || get_dist(M, here) > BOT_MULE_SEE || !bot_mule_driving(M))
			continue
		// Coming at it, and not something it's walking away from (it's quicker than a MULE)
		if(bot_mule_bearing_down(M, here) && get_dist(next_node, M) <= get_dist(here, M))
			if(mule_dodge_spent?.resolve() == M && world.time < mule_dodge_spent_until)
				continue
			if(mule_smash_ready())
				return FALSE //on into it: try_clear_obstruction() smashes it
			if(!dodge_step(M, here) && !mule_clear_of(M, here))
				continue //nowhere out of its way: the old way (round it, or given up on)
			mule_dodging = WEAKREF(M)
			mule_dodge_until = world.time + BOT_MULE_DODGE_TIME
			bot_log(src, "stepping out of [M]'s way")
			bot_tally("stepped out of a MULE's way")
			schedule_step(max(2, owner.movement_delay()))
			return TRUE
		// On the next tile, or a corner the step cuts, driving on (ahead, or across): behind it till it's out of the way
		if(mule_in_step(M, here, step_tile) && !step_past_mule_corner(M, here, step_tile))
			if(mule_smash_ready())
				return FALSE
			if(mule_waiting_on?.resolve() != M || world.time - mule_wait_last > 3 SECONDS)
				mule_waiting_on = WEAKREF(M)
				mule_wait_since = world.time
				bot_log(src, "waiting behind [M]")
				bot_tally("waited behind a MULE")
			mule_wait_last = world.time
			// Its wait runs while the MULE stands still: one driving on slowly ahead, a door at a time, is followed to the end. Batch mule1
			// (2026-12-03): a Security Officer walked behind MULE #1 down a hall for 8 s and gave its errand up, the MULE still driving on.
			var/turf/mule_at = get_turf(M)
			if(mule_at != mule_wait_turf)
				mule_wait_turf = mule_at
				mule_wait_since = world.time
			// Room beside it (a wide hall): a moment, then round it (go_round(), bot_items.dm). It stood behind one stood still in the middle
			// of the Cargo Bay for all of the wait before (gym "a MULE stood still on its way, in a wide hall").
			var/wait = BOT_MULE_WAIT
			if(mule_at == next_node && at + 2 <= current_path.len && !owner.pulling && round_tile(here, next_node, current_path[at + 2]))
				wait = BOT_MULE_ROUND_WAIT
			if(world.time - mule_wait_since >= wait)
				return FALSE //it isn't going anywhere: a blocker like any other
			schedule_step(2)
			return TRUE
	return FALSE

/// It's gone by: none of the rest of its route (BOT_MULE_GONE_BY tiles of it) comes within a tile of the bot. Its next few tiles alone ended
/// the wait with the bot backed off five tiles in front of it, and it walked straight back at it.
/// A MULE on the tile a step from `here` goes on to, or (a diagonal step: two straight ones, atom/movable/Move()) on one of the two it cuts
/proc/mule_in_step(mob/living/simple_animal/bot/mulebot/M, turf/here, turf/step_tile)
	var/turf/at = get_turf(M)
	if(!at || !step_tile)
		return FALSE
	if(at == step_tile)
		return TRUE
	var/d = get_dir(here, step_tile)
	if(!(d & (d - 1))) //a straight step
		return FALSE
	return at == get_step(here, d & (NORTH|SOUTH)) || at == get_step(here, d & (EAST|WEST))

/// A diagonal step with the MULE on one of its corners goes by the other (atom/movable/Move() tries both), unless the MULE's next tile is in
/// the way of it and it's moving. Gone round a MULE stood still, the next step cut its corner, and the bot stood behind it for the rest of
/// the 8 s wait (gym "a MULE stood still on its way, in a wide hall").
/datum/bot_brain/proc/step_past_mule_corner(mob/living/simple_animal/bot/mulebot/M, turf/here, turf/step_tile)
	var/turf/at = get_turf(M)
	if(!at || at == step_tile || !step_goes(here, step_tile, at))
		return FALSE
	var/turf/next = length(M.path) ? M.path[1] : null
	if(!next || get_dist(next, here) > 1 || get_dist(next, step_tile) > 1)
		return TRUE
	// Going that way next, but stood still the while it was waited on (held up, or finding its route again): past it as anything stood still
	return mule_waiting_on?.resolve() == M && mule_wait_turf == at && world.time - mule_wait_since >= BOT_MULE_ROUND_WAIT

/datum/bot_brain/proc/mule_gone_by(mob/living/simple_animal/bot/mulebot/M, turf/here)
	if(!bot_mule_driving(M))
		return TRUE
	var/list/route = M.path
	for(var/i in 1 to min(BOT_MULE_GONE_BY, length(route)))
		var/turf/T = route[i]
		if(T.z == here.z && get_dist(T, here) <= 1)
			return FALSE
	return TRUE

/// Stood where the MULE's route doesn't go
/datum/bot_brain/proc/mule_clear_of(mob/living/simple_animal/bot/mulebot/M, turf/here)
	return !(here in bot_mule_route(M, BOT_MULE_ROUTE_CLEAR))

/// A step out of the MULE's route: to the side if there's room, else back the way from it (a one-wide hall: back to where there's room).
/// TRUE if it stepped.
/datum/bot_brain/proc/dodge_step(mob/living/simple_animal/bot/mulebot/M, turf/here)
	if(owner.buckled || owner.incapacitated() || !(owner.mobility_flags & MOBILITY_MOVE))
		return FALSE
	var/list/route = bot_mule_route(M, BOT_MULE_ROUTE_CLEAR)
	var/turf/side
	var/turf/back
	for(var/d in GLOB.cardinals)
		var/turf/T = get_step(here, d)
		if(!T || T.density || is_blocked_turf(T, TRUE) || bot_turf_is_deadly(T) || (locate(/mob/living) in T))
			continue
		if(!(T in route))
			side = T
			break
		if(get_dist(T, M) > get_dist(here, M) && (!back || get_dist(T, M) > get_dist(back, M)))
			back = T
	var/turf/to_tile = side || back
	if(!to_tile)
		return FALSE
	owner.set_glide_size(DELAY_TO_GLIDE_SIZE(max(1, owner.movement_delay())))
	step_to(owner, to_tile)
	return get_turf(owner) == to_tile

/// Stood in a MULE's route with no walk on (at a post, talking, at a machine): a step out of it, as a player does. A MULE shoves a person
/// along in front of it: the gym's "a bot stood in a MULE's route lets it by" was shoved three tiles down the hall on to the MULE's drop-off,
/// and held it there. process(), every two seconds: a MULE drives three tiles in that time, so the next six of its route are looked along.
/datum/bot_brain/proc/try_step_out_of_mule_route()
	if(pursuing_kind || current_path || in_mech() || owner.buckled || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return FALSE
	var/turf/here = get_turf(owner)
	if(!here)
		return FALSE
	for(var/mob/living/simple_animal/bot/mulebot/M as anything in bot_driving_mules())
		if(M.z != here.z || get_dist(M, here) > BOT_MULE_REFLEX_AHEAD || !bot_mule_driving(M))
			continue
		var/list/route = M.path
		var/in_its_way = FALSE
		for(var/i in 1 to min(BOT_MULE_REFLEX_AHEAD, length(route)))
			if(route[i] == here)
				in_its_way = TRUE
				break
		if(in_its_way && dodge_step(M, here))
			bot_log(src, "stepped out of [M]'s way")
			bot_tally("stepped out of a MULE's way")
			return TRUE
	return FALSE

/// In a hurry, on the wrong side of the law or in real danger: a MULE in the way is smashed rather than waited on (would_smash_mule()).
/datum/bot_brain/proc/would_smash_mule()
	if(destruction_allowed())
		return TRUE
	var/bad = bot_traitor || op_team || bot_wizard || length(owner.mind?.antag_datums)
	if(!bad && !is_powergamer())
		return FALSE
	if(state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return TRUE
	if(bad)
		return state == BOT_STATE_GOAL && pursuing_kind == "goal" && current_goal && !current_goal.lawful //its own business, not an everyday errand
	return get_urgency() >= BOT_URGENCY_CONCERNED

/// What it'd smash a MULE with: what's in its hand, or the heaviest thing on it, if it does enough
/datum/bot_brain/proc/mule_smasher()
	RETURN_TYPE(/obj/item)
	var/obj/item/W = owner.get_active_held_item()
	if(W && !istype(W, /obj/item/gun) && bot_weapon_force(W) >= BOT_MULE_SMASH_FORCE)
		return W
	W = heaviest_smasher() //goals/crafting.dm
	if(W && bot_weapon_force(W) >= BOT_MULE_SMASH_FORCE)
		return W
	return null

/// Would smash a MULE now, and has the means
/datum/bot_brain/proc/mule_smash_ready()
	return would_smash_mule() && mule_smasher()

/// try_clear_obstruction(): a MULE on the next tile. One swing at it if it's to be smashed. TRUE if the swing did something.
/datum/bot_brain/proc/smash_mule(mob/living/simple_animal/bot/mulebot/M)
	if(!would_smash_mule())
		return FALSE
	var/obj/item/W = mule_smasher()
	if(!W)
		return FALSE
	if(mule_smashing?.resolve() != M)
		mule_smashing = WEAKREF(M)
		mule_smash_swings = 0
		bot_log(src, "smashing [M] out of my way with [W]")
		bot_tally("smashed a MULE out of the way")
	// A swing a melee click apart, as a player's (CLICK_CD_MELEE, set by the last one: simple_animal/bot/attackby()). It swung every half
	// second, before anything on the server could look up.
	if(world.time < owner.next_move)
		return TRUE
	if(++mule_smash_swings > BOT_MULE_SMASH_SWINGS)
		return FALSE
	if(istype(W, /obj/item/twohanded/fireaxe))
		W = ready_fireaxe() || W
	if(owner.get_active_held_item() == W)
		wield_for_swing(W) //a two-hander in both hands (drawn by the first swing, wielded for the next)
	var/health_before = M.health
	use_item_on(W, M, TRUE)
	if(QDELETED(M) || M.health < health_before || M.stat == DEAD)
		stuck_repeat_count = 0
		last_stuck_turf = null
		failed_blocker_count = 0
		return TRUE
	return FALSE

#undef BOT_MULE_SEE
#undef BOT_MULE_AHEAD
#undef BOT_MULE_ROUTE_CLEAR
#undef BOT_MULE_REFLEX_AHEAD
#undef BOT_MULE_GONE_BY
#undef BOT_MULE_WAIT
#undef BOT_MULE_ROUND_WAIT
#undef BOT_MULE_DODGE_TIME
#undef BOT_MULE_DODGE_REST
#undef BOT_MULE_SMASH_FORCE
#undef BOT_MULE_SMASH_SWINGS
