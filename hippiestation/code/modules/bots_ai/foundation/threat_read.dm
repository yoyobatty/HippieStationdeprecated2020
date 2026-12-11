// Threat reading (the plan's foundation/threat_read.dm, M2): what a bot sees about to hurt it, and what it does about it. Every bot reads
// threats; the skill dial (skill.dm) sets how often it notices, each look at its own reaction time (human_limits.dm): a low-skill bot some
// of the time, a robust one most of the time, apex every time.
//
//  - Stood by a fuel tank in a fight with somebody holding a gun, or with the one it's fighting dragging a tank up to it: it gets away from
//    the tank. A shot into one is a blast on the tiles beside it (foundation/tactics.dm), and a bot stood there was a free kill.
//  - A plasma canister let go in the room: it gets out before the air goes (below).
//  - A gun on it and nothing to shoot back with: out of the line of fire, round a corner, and it waits for them there (below).
//
// Entry points: notices_threat() (the skill dial) with mind_the_tank(), notice_open_canister() and mind_the_gun(); run_from/gas is
//   the goal that gets it out of a gas leak.

/// Out of a fuel tank's blast: how long it takes getting away (the rest of the fight waits), and the gap between looks, on top of its reaction time
#define BOT_TANK_DODGE_TIME (2 SECONDS)
#define BOT_TANK_LOOK_GAP (2 SECONDS)
/// A tank counts as dragged up to it from this far off (tiles), and a gun-holder's tank as beside it within this
#define BOT_TANK_DRAG_DIST 4
#define BOT_TANK_BESIDE_DIST 2
/// A canister let go: how often it looks, how far off (tiles) it minds one, and how many tiles of floor it will search for a way out
#define BOT_CANISTER_LOOK_GAP (3 SECONDS)
#define BOT_CANISTER_RANGE 6
#define BOT_GAS_ESCAPE_TILES 400
/// Cover from a gun: how long it waits there, how long before it takes another wait against the same fight, how many steps it will look
/// for cover (a tile to go to), and the nearest a gunman can be before it takes cover (nearer, it rushes)
#define BOT_GUN_COVER_HOLD (15 SECONDS)
#define BOT_GUN_COVER_REST (10 SECONDS)
#define BOT_COVER_STEPS 5
#define BOT_COVER_MIN_DIST 3

/datum/bot_brain
	var/next_tank_look = 0
	/// Getting away from a tank until then: the rest of the fight waits
	var/tank_dodge_until = 0
	/// The tank dragged up to it that it got away from, and the spot it made for (mind_the_tank()): while it's still in tow, it keeps clear
	var/datum/weakref/tank_dodged
	var/turf/tank_dodge_to

/// Whether it notices this time (above): apex always, mid skill seven times in ten, the rest three in ten
/datum/bot_brain/proc/notices_threat()
	return prob(is_apex() ? 100 : (skill_at_least(BOT_SKILL_MID) ? 70 : 30))

/// Whether this person has a gun in a hand.
/proc/bot_holds_gun(mob/living/L)
	for(var/obj/item/gun/G in L?.held_items)
		return TRUE
	return FALSE

/// From handle_combat() (bot_brain.dm). TRUE while it's getting away from a tank.
/datum/bot_brain/proc/mind_the_tank(mob/living/foe)
	if(world.time < tank_dodge_until)
		return TRUE
	// Away from a tank they've still got in tow: it keeps clear of it. It went straight back at them past the tank once its two seconds were
	// up, and away again at the next look, to and fro by it (gym, night 2026-12-06).
	var/obj/structure/reagent_dispensers/fueltank/dodged = tank_dodged?.resolve()
	if(dodged && foe && foe.pulling == dodged)
		if(get_dist(owner, dodged) >= bot_tank_clear(dodged))
			if(try_tank_shot(foe)) //clear of it with a gun: the tank's the shot (foundation/tactics.dm)
				return TRUE
			if(pursuing_kind == "combat" && pursue_target != tank_dodge_to)
				stop_pursuit()
			return TRUE
		if(pursuing_kind == "combat" && pursue_target == tank_dodge_to && get_turf(owner) != tank_dodge_to)
			return TRUE //still on its way out: a slow server ran the two seconds out a tile short of the spot
		if(get_away_from_tank(dodged, foe, TRUE)) //brought nearer: away again, it's seen it
			return TRUE
	tank_dodged = null
	tank_dodge_to = null
	if(world.time < next_tank_look || !foe)
		return FALSE
	// The one it's fighting dragging a tank up to it (foundation/tactics.dm's opener, from the other side), or holding a gun with it stood by one
	var/obj/structure/reagent_dispensers/fueltank/tank = foe.pulling
	var/dragged = istype(tank) && get_dist(owner, tank) <= BOT_TANK_DRAG_DIST
	if(!dragged)
		tank = bot_holds_gun(foe) ? bot_fuel_tank_near(owner, BOT_TANK_BESIDE_DIST) : null
	if(!tank)
		return FALSE
	next_tank_look = world.time + perception_delay() + BOT_TANK_LOOK_GAP
	if(!notices_threat())
		return FALSE
	return get_away_from_tank(tank, foe, dragged)

/// Off out of a fuel tank's blast (mind_the_tank()): the rest of the fight waits. A tank dragged up to it is kept clear of after.
/datum/bot_brain/proc/get_away_from_tank(obj/structure/reagent_dispensers/fueltank/tank, mob/living/foe, dragged)
	var/turf/away = furthest_open_floor_from(tank, dragged ? bot_tank_clear(tank) : max(bot_tank_clear(tank) - 2, 4))
	if(!away)
		return FALSE
	bot_log(src, "THREAT: [dragged ? "[foe] is dragging [tank] up to me" : "stood by [tank] with [foe] holding a gun"] - getting away from it")
	bot_tally("got away from a fuel tank")
	tank_dodge_until = world.time + BOT_TANK_DODGE_TIME
	tank_dodge_to = away
	tank_dodged = dragged ? WEAKREF(tank) : null
	combat_chase(away)
	return TRUE

// ---------------------------------------------------------------------------------------------
// A plasma canister let go in the room
// ---------------------------------------------------------------------------------------------
// Somebody's opened a canister of plasma (or tritium) with nothing on its port: the room will be poison and fuel in moments. It gets out
// before the air goes, not after (the bad-air reflexes, goals/refill_internals.dm, only start once it's breathing it). Not with its own
// internals on.

/datum/bot_brain
	var/next_canister_look = 0

/// From process() (bot_brain.dm), every second or so. TRUE if it's off.
/datum/bot_brain/proc/notice_open_canister()
	if(world.time < next_canister_look || owner.internal || istype(current_goal, /datum/bot_goal/run_from))
		return FALSE
	// Not a saboteur at its own canister (goals/sabotage.dm): it opened it, and has it to light. In the full gym the two plasma sabotage
	// scenarios had their saboteurs run from what they'd just opened.
	if(istype(current_goal, /datum/bot_goal/sabotage_plasma) || istype(suspended_goal, /datum/bot_goal/sabotage_plasma))
		return FALSE
	next_canister_look = world.time + BOT_CANISTER_LOOK_GAP
	var/turf/here = get_turf(owner)
	if(!here)
		return FALSE
	for(var/obj/machinery/portable_atmospherics/canister/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister))
		if(QDELETED(C) || !C.valve_open || C.holding || C.z != here.z || get_dist(C, here) > BOT_CANISTER_RANGE || !bot_movable_volatile(C))
			continue
		if(!(C in view(BOT_SIGHT_RANGE, owner)) || !notices_threat())
			continue
		// An engineer with a mask and a tank goes and shuts it (goals/atmos_reair.dm). Everybody ran from the night9 saboteur's canister,
		// engineers too, and it stayed open all shift.
		if(shuts_canister(C))
			drop_goals("plasma pouring out of [C]")
			if(assign_goal(new /datum/bot_goal/shut_canister(C)))
				bot_log(src, "THREAT: [C] is letting plasma out into the room - mask on and shutting it")
				return TRUE
		bot_log(src, "THREAT: [C] is letting plasma out into the room - getting out before the air goes")
		bot_tally("got out of a plasma leak")
		state_before_combat = null
		drop_goals("plasma pouring out of [C]")
		return assign_goal(new /datum/bot_goal/run_from/gas(C))
	return FALSE

/// Out of the room the gas is filling: through the doors it opens, as far off as a few hundred tiles of floor go (run_from's own spots keep
/// to floor without a door, and from a canister in the middle of a room that was the far corner of the same room).
/datum/bot_goal/run_from/gas
	doing = "getting out of a gas leak"

/datum/bot_goal/run_from/gas/resolve_target(datum/bot_brain/bot)
	var/atom/foe = foe_ref?.resolve()
	target = foe ? bot.furthest_reachable_from(foe, 10) : null

/// The floor it can walk to by the doors its ID opens (bot_reachable_strict()) that's furthest from A: the first one `enough` off, or the
/// furthest there is within 400 tiles.
/datum/bot_brain/proc/furthest_reachable_from(atom/A, enough)
	var/turf/start = get_turf(owner)
	var/turf/from = get_turf(A)
	if(!start || !from)
		return null
	var/obj/item/card/id/id_card = route_card()
	var/simulated_only = !can_path_through_space()
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/at = 1
	var/turf/best
	var/best_dist = get_dist(start, from)
	while(at <= length(queue) && length(queue) < BOT_GAS_ESCAPE_TILES)
		var/turf/T = queue[at++]
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || seen[next] || !T.bot_reachable_strict(owner, next, id_card, simulated_only))
				continue
			seen[next] = TRUE
			queue += next
			var/dist = get_dist(next, from)
			if(dist > best_dist)
				best = next
				best_dist = dist
				if(dist >= enough)
					return best
	return best

// ---------------------------------------------------------------------------------------------
// A gun on it, and nothing to shoot back with
// ---------------------------------------------------------------------------------------------
// In a fight with somebody holding a gun, a few tiles off, with no gun of its own: a robust player doesn't run at them across open floor,
// it gets out of their line of fire, round the nearest corner that doesn't take it further from them, and waits there for them to come
// to it (close enough to hit) or to come out where it can rush them. A low-skill bot does what it always did: runs, or charges.
// At most fifteen seconds there; then the fight goes on as it would have.

/datum/bot_brain
	/// Where it's taken cover from a gun, and until when it holds it
	var/turf/cover_spot
	var/cover_until = 0
	var/datum/weakref/cover_from_ref

/// A tile it can walk to within a few steps that the shooter has no line to, no further from them than it is now: the nearest.
/datum/bot_brain/proc/cover_from(mob/living/shooter)
	var/turf/start = get_turf(owner)
	var/turf/them = get_turf(shooter)
	if(!start || !them)
		return null
	var/limit = get_dist(start, them)
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/list/depth = list(0)
	var/at = 1
	while(at <= length(queue))
		var/turf/T = queue[at]
		var/steps = depth[at++]
		// Blocked both ways: a line traced from the tile to them and one from them to the tile can run through different squares round a
		// corner, and a tile diagonally off a corridor's mouth read as cover while the shots kept coming down the corridor into it
		if(T != start && !bot_clear_line(T, shooter, owner) && !bot_clear_line(them, T, owner) && get_dist(T, them) <= limit)
			return T
		if(steps >= BOT_COVER_STEPS)
			continue
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || seen[next] || next.density || isspaceturf(next) || is_blocked_turf(next, TRUE) || bot_turf_is_deadly(next))
				continue
			seen[next] = TRUE
			queue += next
			depth += steps + 1
	return null

/// From handle_combat() (bot_brain.dm). TRUE while it's in cover, or getting to it.
/datum/bot_brain/proc/mind_the_gun(mob/living/foe)
	var/mob/living/held_on = cover_from_ref?.resolve()
	if(held_on == foe && world.time < cover_until && cover_spot)
		if(get_dist(owner, foe) <= 1 || !bot_holds_gun(foe))
			cover_until = 0 //they've come to it, or put the gun away: the fight's on
			return FALSE
		if(get_turf(owner) != cover_spot)
			combat_chase(cover_spot)
		else
			stop_pursuit()
			owner.face_atom(foe)
		return TRUE
	if(!skill_at_least(BOT_SKILL_MID) || !bot_holds_gun(foe) || find_usable_gun() || get_dist(owner, foe) < BOT_COVER_MIN_DIST)
		return FALSE
	if(!bot_clear_line(get_turf(owner), foe) || (cover_until && world.time < cover_until + BOT_GUN_COVER_REST))
		return FALSE //out of their line already, or it's had its wait in cover
	if(!notices_threat())
		return FALSE
	var/turf/spot = cover_from(foe)
	if(!spot)
		return FALSE
	bot_log(src, "THREAT: [foe] has a gun on me and I've nothing to shoot back with - into cover at [bot_coord(spot)]")
	bot_tally("took cover from a gun")
	cover_spot = spot
	cover_from_ref = WEAKREF(foe)
	cover_until = world.time + BOT_GUN_COVER_HOLD
	combat_chase(spot)
	return TRUE

#undef BOT_TANK_DODGE_TIME
#undef BOT_TANK_LOOK_GAP
#undef BOT_TANK_DRAG_DIST
#undef BOT_TANK_BESIDE_DIST
#undef BOT_CANISTER_LOOK_GAP
#undef BOT_CANISTER_RANGE
#undef BOT_GAS_ESCAPE_TILES
#undef BOT_GUN_COVER_HOLD
#undef BOT_GUN_COVER_REST
#undef BOT_COVER_STEPS
#undef BOT_COVER_MIN_DIST
