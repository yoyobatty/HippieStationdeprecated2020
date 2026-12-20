// Getting a clear shot, and what an officer does when there isn't one to be had (crew night, 2026-12-20).
//
// Bot Shift n1214d run5: Skyler tasered Jordan in the back in the Captain's Office and Jordan tasered Skyler in the hallway four minutes
// later. Nobody had stepped across either time. The colleague stood right beside the shooter, on a tile the bolt clipped the corner of and
// getline() leaves out, and somebody beside the shooter didn't count as in the way. The other thing in those fights was an officer with
// somebody in front of it: it stood there with the gun out until they moved.
//
//  - bot_bolt_tiles() is the way a bolt really goes, corners and all (projectile/pixel_move()).
//  - find_a_lane(): a step or three to one side, to the nearest tile with a clear shot that isn't in a colleague's.
//  - cover_colleague_on(): one officer cuffs, the other gets round the far side of them or by the door, gun out.
//
// From mid skill up (foundation/skill.dm). Below that they stand there and wait for the shot, as new players do.
//
// Entry points: has_clear_shot() (goals/security_patrol.dm), keep_it_at_range() (goals/security_tactics.dm), handle_arrest() and
//   handle_combat() (bot_brain.dm).

/// About how far a bolt gets in one move, in pixels
#define BOT_BOLT_STEP 5
/// How many steps off it looks for a clear shot, and the top-skill bots
#define BOT_LANE_STEPS 3
#define BOT_LANE_STEPS_APEX 4
/// This many goes at it without getting one, inside this long, and there's none to be had
#define BOT_LANE_TRIES 3
#define BOT_LANE_MEMORY (10 SECONDS)
/// No nearer somebody dangerous than this for a shot (goals/security_tactics.dm steps back from them there)
#define BOT_LANE_KEEP_AWAY 3
/// How far it walks to cover a colleague who's cuffing somebody
#define BOT_COVER_WALK 7

/datum/bot_brain
	/// The tile it's going to for a clear shot, at whom, and until when it's worth getting there
	var/turf/lane_spot
	var/datum/weakref/lane_foe
	var/lane_until = 0
	/// Goes at finding one on this foe that came to nothing, and when the last was
	var/lane_misses = 0
	var/lane_missed_at = 0
	/// Where it's covering a colleague's arrest from, and whose arrest
	var/turf/cover_post
	var/datum/weakref/cover_post_for
	/// They've just bolted, and it's about to do something about it
	var/covered_ran = FALSE

/// The tiles a bolt from the middle of one tile to the middle of another goes through, both ends included. Exactly across a corner it can go
/// by the tile on either side of it (measured, gym crew_fight_path), and both are in the list.
/proc/bot_bolt_tiles(turf/from, turf/target)
	. = list(from)
	var/wide = abs(target.x - from.x)
	var/high = abs(target.y - from.y)
	var/step_x = SIGN(target.x - from.x)
	var/step_y = SIGN(target.y - from.y)
	// A bolt moves a few pixels at a time, so this near a corner it can jump it
	var/slack = wide && high ? BOT_BOLT_STEP * wide * high / (world.icon_size / 2 * sqrt(wide * wide + high * high)) : 0
	var/x = 0
	var/y = 0
	while(x < wide || y < high)
		// Which edge of the tile it gets to first, the side or the top
		var/side = (2 * x + 1) * high
		var/top = (2 * y + 1) * wide
		if(x < wide && y < high && abs(side - top) <= slack)
			. += locate(from.x + (x + 1) * step_x, from.y + y * step_y, from.z)
			. += locate(from.x + x * step_x, from.y + (y + 1) * step_y, from.z)
			x++
			y++
		else if(side < top)
			x++
		else
			y++
		. += locate(from.x + x * step_x, from.y + y * step_y, from.z)

/// Whether a bolt going over L's tile at somebody else hits L (projectile/can_hit_target()): not somebody out cold or stunned on the floor
/proc/bot_bolt_hits(mob/living/L)
	return L.density || (L.stat == CONSCIOUS && (L.mobility_flags & (MOBILITY_USE | MOBILITY_STAND | MOBILITY_MOVE)))

/// Trading blows with `target` in arm's reach: no telling which side of them H is on by the time a shot gets there
/proc/bot_scuffling_with(mob/living/carbon/human/H, mob/living/target)
	return H.bot_brain?.state == BOT_STATE_COMBAT && get_dist(H, target) <= 1

/// Running somewhere, as far as anybody watching can tell: about to be on the next tile over
/proc/bot_on_the_move(mob/living/carbon/human/H)
	if(H.client)
		return world.time <= H.client.move_delay + 2
	return !!H.bot_brain?.pursuing_kind

/// With a gun, in sight of `foe`, and something in the way of the shot: off to the nearest tile with a clear one. TRUE while it's on its
/// way there. `kind` is the pursuit it goes by ("arrest" or "combat").
/datum/bot_brain/proc/find_a_lane(mob/living/foe, kind)
	if(!skill_at_least(BOT_SKILL_MID) || !isturf(owner.loc) || owner.incapacitated())
		return FALSE
	if(lane_foe?.resolve() != foe)
		lane_foe = WEAKREF(foe)
		lane_spot = null
		lane_misses = 0
	if(world.time - lane_missed_at > BOT_LANE_MEMORY)
		lane_misses = 0
	var/dist = get_dist(owner, foe)
	if(dist < 2 || dist > BOT_SIGHT_RANGE || !find_usable_gun() || has_clear_shot(foe))
		lane_spot = null
		return FALSE
	if(lane_spot)
		if(get_turf(owner) == lane_spot || world.time > lane_until || !has_clear_shot(foe, lane_spot))
			lane_spot = null
			lane_misses++ //they've moved, or somebody's got in the way there too
			lane_missed_at = world.time
		else
			walk_to_lane(kind)
			return TRUE
	if(lane_misses >= BOT_LANE_TRIES)
		return FALSE
	lane_spot = lane_to(foe)
	if(!lane_spot)
		lane_misses = BOT_LANE_TRIES
		lane_missed_at = world.time
		return FALSE
	lane_until = world.time + 3 SECONDS
	bot_log(src, "no clear shot at [foe] from [bot_coord(get_turf(owner))] - round to [bot_coord(lane_spot)]")
	bot_tally("moved for a clear shot")
	walk_to_lane(kind)
	return TRUE

/datum/bot_brain/proc/walk_to_lane(kind)
	if(pursuing_kind != kind || pursue_target != lane_spot)
		pursue(lane_spot, kind, force = TRUE)

/// It's looked for a clear shot at them and there's none near
/datum/bot_brain/proc/lane_hopeless(mob/living/foe)
	return lane_foe?.resolve() == foe && lane_misses >= BOT_LANE_TRIES && world.time - lane_missed_at <= BOT_LANE_MEMORY

/// The best tile within a few steps for a shot at foe, or null: near, at about the distance it likes, and out of a colleague's line.
/datum/bot_brain/proc/lane_to(mob/living/foe)
	var/turf/start = get_turf(owner)
	var/turf/them = get_turf(foe)
	var/most_steps = is_apex() ? BOT_LANE_STEPS_APEX : BOT_LANE_STEPS
	var/nearest = bot_too_dangerous(foe) ? BOT_LANE_KEEP_AWAY : 2
	var/list/taken = colleagues_lines(foe)
	var/best_cost = INFINITY
	var/list/reach = tiles_within_steps(start, most_steps, foe)
	for(var/turf/T as anything in reach)
		var/dist = get_dist(T, them)
		if(T == start || dist < nearest || dist > BOT_SIGHT_RANGE - 1)
			continue
		var/cost = reach[T] + abs(dist - 4) * 0.5 + (taken[T] ? 4 : 0)
		if(cost >= best_cost || !has_clear_shot(foe, T))
			continue
		best_cost = cost
		. = T

/// The tiles between foe and everybody else with a gun who's after them: not somewhere to step into
/datum/bot_brain/proc/colleagues_lines(mob/living/foe)
	. = list()
	for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, foe))
		if(H == owner || H == foe || H.stat != CONSCIOUS || !bot_holds_gun(H) || !(bot_is_officer(H) || H.bot_brain?.attacker == foe))
			continue
		for(var/turf/T as anything in bot_bolt_tiles(get_turf(H), get_turf(foe)))
			.[T] = TRUE

/// Tile -> how many steps it is from start, for the open floor within `most` steps. `around` (a mob) counts as in the way.
/datum/bot_brain/proc/tiles_within_steps(turf/start, most, atom/around)
	. = list()
	.[start] = 0
	var/turf/keep_off = get_turf(around)
	var/list/queue = list(start)
	var/at = 1
	while(at <= length(queue))
		var/turf/T = queue[at++]
		var/steps = .[T]
		if(steps >= most)
			continue
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || !isnull(.[next]) || next == keep_off || next.density || isspaceturf(next) || is_blocked_turf(next, TRUE) || bot_turf_is_deadly(next))
				continue
			if(locate(/mob/living) in next)
				continue
			.[next] = steps + 1
			queue += next

// ---------------------------------------------------------------------------------------------
// One cuffs, the other covers
// ---------------------------------------------------------------------------------------------

/// A colleague's got hold of S (bot_colleague_arresting()): to the far side of them, or between them and the way out, with the gun out
/// and nobody in front of it. If they bolt, they run into it. TRUE while it's walking there.
/datum/bot_brain/proc/cover_colleague_on(mob/living/carbon/human/S)
	if(!skill_at_least(BOT_SKILL_MID) || !isturf(owner.loc) || is_subdued(S))
		return FALSE
	if(cover_post_for?.resolve() != S)
		stop_covering()
		cover_post_for = WEAKREF(S)
		cover_post = cover_post_on(S)
		RegisterSignal(S, COMSIG_MOVABLE_MOVED, PROC_REF(on_covered_moved))
		if(cover_post && cover_post != get_turf(owner))
			bot_log(src, "covering [S] from [bot_coord(cover_post)] while they're cuffed")
			bot_tally("covered an arrest")
	if(cover_post && get_turf(owner) != cover_post && get_dist(cover_post, S) <= 4)
		if(pursuing_kind != "arrest" || pursue_target != cover_post)
			pursue(cover_post, "arrest", force = TRUE)
		return TRUE
	stop_pursuit()
	owner.face_atom(S)
	var/obj/item/gun/G = ready_nonlethal_gun()
	if(G && !owner.is_holding(G))
		ready_in_hand(G)
	return TRUE

/datum/bot_brain
	/// Who it last went in on with no shot to be had (keep_it_at_range(), goals/security_tactics.dm), so it's said once
	var/datum/weakref/went_in_on

/// Another officer's got the cuffs half on S already. One pair does it: in twelve shifts 24 chases ended with two to four officers all
/// cuffing the same person.
/datum/bot_brain/proc/colleague_cuffing(mob/living/carbon/human/S)
	for(var/datum/bot_brain/B as anything in GLOB.bot_security_brains)
		if(B != src && B.arrest_busy && B.arrest_suspect == S && !QDELETED(B.owner) && !B.owner.incapacitated() && B.owner.Adjacent(S))
			return TRUE
	return FALSE

/// The one it has covered took a step. Off from whoever's cuffing them, that's a runner, and it's what it was stood there for.
/datum/bot_brain/proc/on_covered_moved(mob/living/carbon/human/S)
	SIGNAL_HANDLER
	if(state != BOT_STATE_ARREST || arrest_suspect != S)
		stop_covering()
		return
	if(covered_ran || S.pulledby || bot_colleague_arresting(S))
		return
	covered_ran = TRUE
	addtimer(CALLBACK(src, PROC_REF(covered_broke_away), S), reaction_delay())

/datum/bot_brain/proc/covered_broke_away(mob/living/carbon/human/S)
	covered_ran = FALSE
	if(QDELETED(S) || QDELETED(owner) || owner.incapacitated() || state != BOT_STATE_ARREST || arrest_suspect != S || arrest_busy || S.handcuffed || is_subdued(S) || !can_see_target(S, null, 0))
		return
	if(!arrest_resisted)
		arrest_hailed = TRUE
		arrest_resisted = TRUE
		bot_say(owner, pick("Stop right there!", "Oh no you don't!", "Where do you think you're going?"))
		bot_log(src, "[S] broke away from the cuffs - they're mine")
	if(owner.Adjacent(S))
		stop_pursuit()
		melee_subdue(S)
	else if(get_dist(owner, S) <= 6 && world.time >= next_taser_time)
		if(try_taser(S))
			bot_tally("stopped a runner it had covered")

/datum/bot_brain/proc/stop_covering()
	var/mob/living/carbon/human/S = cover_post_for?.resolve()
	if(S)
		UnregisterSignal(S, COMSIG_MOVABLE_MOVED)
	cover_post = null
	cover_post_for = null
	covered_ran = FALSE

/// Covering `target` from across, a colleague on the far side of them isn't in the way, unless they're straight behind: a shot that misses
/// goes on.
/datum/bot_brain/proc/behind_who_i_cover(mob/living/H, mob/living/target, turf/mine)
	if(!cover_post_for || cover_post_for.resolve() != target || !bot_is_officer(H))
		return FALSE
	var/turf/them = get_turf(target)
	if(get_dist(H, mine) <= get_dist(them, mine))
		return FALSE
	var/turf/beyond = locate(clamp(them.x * 2 - mine.x, 1, world.maxx), clamp(them.y * 2 - mine.y, 1, world.maxy), them.z)
	return !(get_turf(H) in bot_bolt_tiles(them, beyond))

/// Where to cover a colleague's arrest of S from: two or three tiles off, across from the colleague, by a door if there's one that side.
/datum/bot_brain/proc/cover_post_on(mob/living/carbon/human/S)
	var/mob/living/carbon/human/mate
	for(var/mob/living/carbon/human/H in range(1, S))
		if(H != owner && H != S && H.bot_brain?.state == BOT_STATE_ARREST && H.bot_brain.arrest_suspect == S)
			mate = H
			break
	if(!mate)
		return null
	var/list/ways_out = list()
	for(var/obj/machinery/door/airlock/D in view(5, S))
		ways_out += D
	var/turf/here = get_turf(owner)
	var/list/reach = tiles_within_steps(here, BOT_COVER_WALK, S)
	var/best = -INFINITY
	for(var/turf/T as anything in reach)
		var/dist = get_dist(T, S)
		if(dist < 2 || dist > 3 || (mate.loc in bot_bolt_tiles(T, get_turf(S))) || !bot_clear_line(T, S, owner))
			continue
		// 1 straight across from the colleague, -1 right behind them
		var/across = -((T.x - S.x) * (mate.x - S.x) + (T.y - S.y) * (mate.y - S.y)) / max(1, sqrt(((T.x - S.x) ** 2 + (T.y - S.y) ** 2) * ((mate.x - S.x) ** 2 + (mate.y - S.y) ** 2)))
		var/score = across * 2 - reach[T] * 0.25
		for(var/obj/machinery/door/airlock/D as anything in ways_out)
			if(get_dist(D, T) <= 1 && get_dist(D, mate) > 1)
				score += 1
				break
		if(score > best)
			best = score
			. = T
