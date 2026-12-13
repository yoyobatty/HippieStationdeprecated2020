// Fire response: an Atmospheric Technician/Station Engineer/Chief Engineer puts out an
// active fire (SSair.hotspots, LINDA_fire.dm) with a fire extinguisher - the real
// mechanic behind a player spraying one (extinguisher.dm's afterattack(), a RANGED spray
// that lands water/firefighting foam on a target turf from up to `power` tiles away, not
// a melee-range interaction).
//
// Own safety comes first, and it is NOT the same guarantee for every hardsuit - confirmed
// via source read (hardsuit.dm): the Atmospherics hardsuit AND the Chief Engineer's
// "elite" hardsuit both set heat_protection + max_heat_protection_temperature =
// FIRE_IMMUNITY_MAX_TEMP_PROTECT (full heat immunity, get_heat_protection(), human/
// life.dm) on both their suit and helmet pieces - but the PLAIN Station Engineer hardsuit
// sets NEITHER var at all. resistance_flags = FIRE_PROOF (every one of these suits has
// it) only protects the SUIT ITSELF from being destroyed - it says nothing about the
// WEARER taking heat damage, a completely separate mechanic. An Atmos Tech or CE can walk
// right up to a fire; a Station Engineer bot in the exact same "fireproof"-sounding
// hardsuit would take real burn damage doing that.
//
// bot_is_heat_immune_to() (below) queries the bot's ACTUAL worn gear at runtime
// (get_heat_protection(), not a per-job assumption) - so this is correct automatically
// regardless of which specific hardsuit a bot ends up wearing, without needing to special-
// case any particular job here. Since the extinguisher is ranged regardless, there's no
// reason an unprotected bot should ever stand next to the fire at all - spray from a safe
// distance and let the water travel in.

#define FIRE_IMMUNE_SPRAY_RANGE 1 //full heat immunity - close enough to be efficient
/// How far it sees a fire on a look round (view()), in tiles; with fewer hotspots than FIRE_MANY_HOTSPOTS on the station a cheap check that none
/// is near comes first (can_see_active_fire()).
#define FIRE_SIGHT_RANGE 7
#define FIRE_MANY_HOTSPOTS 60
/// A radio call about a fire: this bot says no more for BOT_FIRE_SAY_REST, and nobody calls the same room again for BOT_FIRE_ROOM_REST.
#define BOT_FIRE_SAY_REST (30 SECONDS)
#define BOT_FIRE_ROOM_REST (2 MINUTES)
/// Below this share of its health a firefighter leaves the fire to others.
#define BOT_FIRE_MIN_HEALTH 0.5
#define FIRE_UNPROTECTED_SPRAY_RANGE 4 //no heat protection at all - stay outside the flame, near the edge of the extinguisher's own reach (power=5, extinguisher.dm) instead of standing in it

/// Engineers and atmos techs, whose job a fire is.
/datum/bot_brain/proc/is_fire_response_job()
	var/role = work_role()
	return role == "Station Engineer" || role == "Chief Engineer" || role == "Atmospheric Technician"

/// Safe in flames this hot: not set alight by them (heat_proof(): an atmos or CE hardsuit, a nanosuit) and the air's heat kept off
/// (kept_from_heat()). Asked by the flame checks: how close to spray a fire from, in_the_flames(), a fire beside it (bot_breach.dm).
/// It asked get_heat_protection() >= 1, and never was: the game adds the body parts' shares up in 32-bit floats and full cover comes to
/// 0.9999999, so a firefighter in an atmos hardsuit sprayed from four tiles off every fire and counted every fire near it as a danger.
/// Heat protection alone isn't enough near flames: the engineering hardsuit keeps 1500 K air off but not a fire on its wearer.
/datum/bot_brain/proc/bot_is_heat_immune_to(temperature)
	return heat_proof() && kept_from_heat(temperature)

/datum/bot_brain
	/// heat_proof(), as of heat_proof_at: route planning asks it once for every burning tile it looks at
	var/heat_proof_cached = FALSE
	var/heat_proof_at = -1
	/// Before it says anything about a fire again
	var/next_fire_report_time = 0

/// Area -> world.time somebody last radioed a fire there, so a corridor full of crew watching one burn isn't a radio full of them.
GLOBAL_LIST_EMPTY(bot_fire_reports)

/// Not a firefighter's fire: radioed in, once a place, and kept clear of (the flames are a hazard on its routes, bot_hazards.dm). The
/// place is the fire's, not where the bot's stood looking at it: that's what the engineers hearing it go to (heard_of_fire()).
/datum/bot_brain/proc/report_fire(area/A)
	next_fire_report_time = world.time + BOT_FIRE_SAY_REST
	if(!A || world.time < GLOB.bot_fire_reports[A])
		return
	if(!can_radio())
		if(try_fire_alarm(A, TRUE))
			GLOB.bot_fire_reports[A] = world.time + BOT_FIRE_ROOM_REST
		return
	GLOB.bot_fire_reports[A] = world.time + BOT_FIRE_ROOM_REST
	var/where = get_area_name(A, TRUE)
	bot_say(owner, ";[pick("Fire in [where]!", "There's a fire in [where], engineering!", "Fire! [where]!", "We've got a fire in [where].")]")
	bot_tally("reported a fire")

/// Whether a line with ";" goes anywhere: a headset on, and switched on.
/datum/bot_brain/proc/can_radio()
	var/obj/item/radio/R = owner.ears
	return istype(R) && R.on

/// A working fire alarm in that room it can stand at without standing in flames, the nearest.
/datum/bot_brain/proc/room_fire_alarm(area/A)
	var/turf/here = get_turf(owner)
	var/obj/machinery/firealarm/best
	var/best_dist
	for(var/obj/machinery/firealarm/F as anything in bot_instances_of(/obj/machinery/firealarm))
		if(QDELETED(F) || get_area(F) != A || F.buildstage != 2 || !F.is_operational())
			continue
		if(!heat_proof() && bot_tile_burns(get_turf(F)))
			continue
		var/dist = get_dist(here, F)
		if(!best || dist < best_dist)
			best = F
			best_dist = dist
	return best

/// Off to the room's fire alarm: to pull it (a fire seen with no radio to call it in) or reset it (the fire it put out).
/datum/bot_brain/proc/try_fire_alarm(area/A, pulling)
	if(!A || A.fire == pulling) //going already, or reset already
		return FALSE
	var/datum/bot_goal/fire_alarm/G = new
	G.room = A
	G.pulling = pulling
	if(!pulling)
		G.doing = "resetting the fire alarm"
	return assign_goal(G)

/// Flames in that room that are somebody's to put out.
/proc/bot_area_burning(area/A)
	for(var/obj/effect/hotspot/H as anything in SSair.hotspots)
		if(!QDELETED(H) && H.loc?.loc == A && !bot_fire_meant_to_burn(H.loc))
			return TRUE
	return FALSE

/// A fire put out: the next it knows of, else the room's fire alarm reset now that it's out. Left on, it shuts the room's firelocks
/// every ten seconds and stays on every alert console.
/datum/bot_brain/proc/after_fire_round(area/fought)
	if(try_fire_response_round())
		return TRUE
	if(fought && fought.fire && !bot_area_burning(fought))
		return try_fire_alarm(fought, FALSE)
	return FALSE

/// Somebody who sees a fire and has no radio to call it in pulls the room's fire alarm, as a person does: it goes up on every station
/// alert console, which is where the engineers read it (goals/check_alert_console.dm). Both fires in a six-shift test were seen only by
/// crew with no headset on, and no engineer heard of either. The engineer who puts a fire out resets it.
/datum/bot_goal/fire_alarm
	lawful = TRUE
	doing = "pulling the fire alarm"
	var/area/room
	var/pulling = TRUE

/datum/bot_goal/fire_alarm/resolve_target(datum/bot_brain/bot)
	if(room && room.fire != pulling)
		target = bot.room_fire_alarm(room)

/datum/bot_goal/fire_alarm/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/fire_alarm())

/datum/bot_goal/fire_alarm/on_give_up(datum/bot_brain/bot)
	. = ..()
	if(!pulling && room)
		bot.rest_stale_alarm(room)

/datum/bot_brain
	/// Area -> world.time: a fire alarm reset it gave up on (no way to it) isn't gone for again before then
	var/list/stale_alarm_rest_until
	/// Area -> how many times it gave up on resetting that room's alarm
	var/list/stale_alarm_give_ups

/// A reset given up on rests that room's alarm 10 minutes, then 20, then 40. The alert console lists the alarm again on every read: Bot Shift
/// tip1207, a Chief Engineer whose card doesn't open the Kitchen walked off to reset its alarm and gave up at once on "no path", three times
/// 5 minutes apart, and five engineers in the batch did the same (fire_alarm 0/5 in each shift's goals).
/datum/bot_brain/proc/rest_stale_alarm(area/A)
	LAZYINITLIST(stale_alarm_give_ups)
	LAZYINITLIST(stale_alarm_rest_until)
	var/tries = ++stale_alarm_give_ups[A]
	stale_alarm_rest_until[A] = world.time + min(10 MINUTES * (2 ** (tries - 1)), 40 MINUTES)
	bot_log(src, "leaving the fire alarm in [A.name] for [round((stale_alarm_rest_until[A] - world.time) / 600)] minutes")

/datum/bot_strategy/fire_alarm/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/work_fire_alarm())

/datum/bot_strategy/fire_alarm/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_step/work_fire_alarm/execute(datum/bot_brain/bot)
	var/datum/bot_goal/fire_alarm/G = bot.current_goal
	var/obj/machinery/firealarm/F = G?.target
	if(!istype(G) || !istype(F) || QDELETED(F) || !bot.owner.Adjacent(F))
		return GOAL_STEP_FAIL
	if(G.room.fire != G.pulling) //nobody's beaten it to it: a hand on it pulls it, or resets it when it's going
		// Come to reset it and the room's alight (again, or still: a fire comes and goes tile by tile): the alarm stays, the fire first
		if(!G.pulling && bot_area_burning(G.room))
			bot.learn_of_fire(G.room, "saw it at the fire alarm")
			bot_log(bot, "left the fire alarm in [G.room.name] going: there's a fire in there yet")
			return GOAL_STEP_SUCCESS
		bot.use_atom(F)
		bot_log(bot, "[G.pulling ? "pulled" : "reset"] the fire alarm in [G.room.name]")
	return GOAL_STEP_SUCCESS

#define FIRE_KNOWN_FOR (5 MINUTES)

/datum/bot_brain
	/// Area -> world.time it's forgotten: where this bot knows there's a fire, from seeing it, an alert console or what it heard.
	/// Nothing else sends it to one. Every engineer and atmos tech used to know of every fire on the station: an atmos tech
	/// having a drink 105 tiles away set off for a scientist's toxins burn 5 seconds after it was lit.
	var/list/fires_known
	/// Area -> world.time it last saw flames there itself (stale_fire_alarm_area() leaves that room's alarm be a while after).
	var/list/fire_seen_at

/// It now knows there's a fire in A (seen, heard on the radio, an alarm): the fire response goal only goes for fires it knows of, not for every hotspot on the station.
/datum/bot_brain/proc/learn_of_fire(area/A, how)
	if(!A)
		return
	if(!knows_of_fire_in(A))
		bot_log(src, "knows of a fire in [A.name]: [how]")
	LAZYINITLIST(fires_known)
	fires_known[A] = world.time + FIRE_KNOWN_FOR

/// Whether it knows of a fire in A that's still worth going to (learn_of_fire(), a few minutes).
/datum/bot_brain/proc/knows_of_fire_in(area/A)
	var/until = LAZYACCESS(fires_known, A)
	return until && world.time < until

/// A fire that's meant to be there: in a burn chamber (toxins, the incinerator, the supermatter's), on its engine floor. The rooms
/// round them are the same areas, and a fire on their floor is somebody's to put out. Two engineers hacked four doors, the last the
/// toxins chamber's bolted airlock, to spray a scientist's burn through the glass until the round ended.
/proc/bot_fire_meant_to_burn(turf/T)
	return istype(T, /turf/open/floor/engine) && bot_air_meant_to_be_bad(T)

/// Words that put a fire somewhere: "Fire in the Bar!", "the bar's on fire", "Medbay is burning".
GLOBAL_LIST_INIT(bot_fire_words, list("fire", "fires", "burning", "ablaze", "flames"))

/// A burning place a line names, or null: an area on fire whose own name is in it ("Fire in Aft Primary Hallway!", what bots radio),
/// the longest such, else a place word ("fire in the bar"), the nearest place by that name to `near`.
/proc/bot_fire_place_named(lower_msg, turf/near)
	var/area/best
	var/best_len = 0
	var/list/checked = list()
	for(var/obj/effect/hotspot/H as anything in SSair.hotspots)
		var/area/A = get_area(H)
		if(!A || checked[A])
			continue
		checked[A] = TRUE
		var/name = lowertext(format_text(A.name))
		if(length(name) > best_len && findtext(lower_msg, name))
			best = A
			best_len = length(name)
	return best || bot_area_named(lower_msg, near)

/// A fire called in, by anybody (bots too), to its face or over the radio: where it is, now known. "Fire!" said beside it with no
/// place is where whoever said it is standing.
/datum/bot_brain/proc/heard_of_fire(mob/living/talker, lower_msg, radio_freq)
	if(!is_fire_responder() || !length(SSair.hotspots) || !bot_text_has_any(lower_msg, GLOB.bot_fire_words))
		return
	var/area/where = bot_fire_place_named(lower_msg, get_turf(radio_freq ? owner : talker))
	if(!where && !radio_freq)
		where = get_area(talker)
	if(where)
		learn_of_fire(where, radio_freq ? "heard it on the radio from [talker]" : "told by [talker]")
		next_fire_check_time = min(next_fire_check_time, world.time + rand(10, 30)) //a moment to take it in, not the 5-15 s look round

/// Dressed for fire: an atmos or CE hardsuit, a firesuit and helmet, a nanosuit. The engineering hardsuit isn't, and an engineer in
/// one burnt to death in a player's fire.
/datum/bot_brain/proc/heat_proof()
	if(heat_proof_at != world.time)
		heat_proof_at = world.time
		heat_proof_cached = owner.get_thermal_protection() >= FIRE_IMMUNITY_MAX_TEMP_PROTECT
	return heat_proof_cached

/// Whether its routes keep off the floor near the flames in a room on fire (BOT_HAZARD_FIRE_ROOM, bot_hazards.dm). The flames alone were
/// all a route kept off, and the tiles beside them catch as it gets there: an engineer on its way to an air alarm was routed through
/// MetaStation's Library, alight behind its glass door, and opened the door on it; short of breath in the plasma that came out, its way to
/// air broke the Library's window to get through, and it burned to death in there (batch atl_final run6). Whoever's already in there walks
/// out through it (bot_steps_into_hazard()). Not when it's getting out of the flames, fighting them, raising the alarm, in a fight or an
/// arrest, evacuating, or dressed for fire.
/datum/bot_brain/proc/keeps_out_of_fire_rooms()
	if(pursuing_kind == "flames" || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return FALSE
	if(istype(current_goal, /datum/bot_goal/fight_fire) || istype(current_goal, /datum/bot_goal/fire_alarm) || istype(current_goal, /datum/bot_goal/evacuate))
		return FALSE
	return !heat_proof()

/// Whether a tile would burn somebody with no heat protection: flames on it, or air hot enough to hurt.
/proc/bot_tile_burns(turf/open/T)
	if(!istype(T))
		return FALSE
	if(T.active_hotspot)
		return TRUE
	var/datum/gas_mixture/air = T.air
	return air && air.temperature > BODYTEMP_HEAT_DAMAGE_LIMIT

/// Flames or burning air on either side of a shut firelock. It's shut because of them, and prising it open lets the fire through to
/// whoever did it: an engineer went through two that way to fetch an extinguisher from inside the fire.
/proc/bot_fire_behind(obj/machinery/door/firedoor/F)
	if(bot_tile_burns(get_turf(F)))
		return TRUE
	for(var/direction in GLOB.cardinals)
		if(bot_tile_burns(get_step(F, direction)))
			return TRUE
	return FALSE

/// Whether a shut firelock is shut on more than it can go through: flames on either side (unless nothing burns it), or air too hot for it
/// as it's dressed. Hot air with no flames in it is only a wall to somebody it would burn: on its tank in a fire suit and helmet, or a
/// space suit, it's walked through (kept_from_heat(), goals/refill_internals.dm), as the escape from it is (try_escape_flames() below).
/// A traitor shut in EVA came back from space suited, and stayed shut in for eight minutes behind firelocks with hot air outside
/// (round-17.21.40).
/datum/bot_brain/proc/firelock_too_hot(obj/machinery/door/firedoor/F)
	if(heat_proof())
		return FALSE
	for(var/turf/open/T in list(get_turf(F), get_step(F, NORTH), get_step(F, SOUTH), get_step(F, EAST), get_step(F, WEST)))
		if(T.active_hotspot)
			return TRUE
		var/datum/gas_mixture/air = T.air
		// On its tank, or with a mask and a tank to go on it with before it opens the door (clear_one_blocker(), bot_items.dm): the air check
		// shuts the valve in air it can breathe, and a suited bot planning its way out came up with no route through the firelock at all.
		if(air && air.temperature > BODYTEMP_HEAT_DAMAGE_LIMIT && !((owner.internal || could_go_on_tank()) && kept_from_heat(air.temperature)))
			return TRUE
	return FALSE

/// Hot air (flames or not) at a shut firelock: what it'd breathe the moment it opened it.
/datum/bot_brain/proc/firelock_hot_air(obj/machinery/door/firedoor/F)
	for(var/turf/open/T in list(get_turf(F), get_step(F, NORTH), get_step(F, SOUTH), get_step(F, EAST), get_step(F, WEST)))
		if(T.air && T.air.temperature > BODYTEMP_HEAT_DAMAGE_LIMIT)
			return TRUE
	return FALSE

/// A mask and a tank with air in it about it, to go on its tank with (internals_on_for_work(), goals/refill_internals.dm).
/datum/bot_brain/proc/could_go_on_tank()
	return internals_mask() && internals_tank()

/// Standing in flames or air that burns: out of it first, whatever it was doing. Rolling on the floor in them is how it ends (that's
/// try_put_self_out()), and an engineer that had caught light stood in a burning corridor for fourteen seconds before going back into
/// the fire for an extinguisher, and died there.
/datum/bot_brain/proc/try_escape_flames()
	var/turf/open/here = owner.loc
	if(!istype(here) || owner.buckled || heat_proof())
		return FALSE
	// Alight in plasma that isn't burning yet, or a tile from the flames, it's in them a moment later: it gets clear of those too.
	if(!bot_tile_burns(here) && !(owner.on_fire && bot_too_near_fire(here)))
		return FALSE
	// Air that's hot with no flames in it, on its tank and dressed for that heat (a fire suit and helmet, goals/refill_internals.dm
	// kit_up_for_air()): nothing burns. bot_tile_burns() counts hot air as well as flames, and heat_proof() asks for the immunity to
	// flames that a fire suit and helmet don't give.
	if(!here.active_hotspot && owner.internal && kept_from_heat(here.return_air().temperature))
		return FALSE
	if(pursuing_kind == "flames" && pursue_target && !bot_tile_burns(get_turf(pursue_target)))
		return TRUE //on its way out
	// Its wormhole open beside it is the way out. A hunter at 34 health that had just set its jaunter off stepped out of the drake's flames
	// instead, and the drake bit it where it stood (Bot Shift batch real_b89_drake run1, Ray Dubois).
	var/datum/bot_goal/megafauna_hunt/hunt = current_goal
	if(istype(hunt) && world.time < hunt.jaunt_until && (locate(/obj/effect/portal/jaunt_tunnel) in range(1, owner)))
		return FALSE
	var/turf/open/out = bot_way_out_of_fire(here)
	if(!out)
		return FALSE
	bot_log(src, "in the flames at [bot_coord(here)], getting out to [bot_coord(out)]")
	bot_tally("got out of a fire")
	fled_flames_at = world.time
	if(get_dist(here, out) <= 1)
		owner.Move(out, get_dir(here, out))
	else
		pursue(out, "flames", force = TRUE)
	return TRUE

/// Too near a fire to stop, drop and roll: flames close by, or air that would burn round it with flames not far off. Plasma that's spread
/// through a room with no flame anywhere near isn't a danger yet: a bot that ran the length of a room from a plasma fire found the gas
/// there before it and walked back (gym, plasma fire).
/proc/bot_too_near_fire(turf/T)
	if(bot_flames_within(T, BOT_ROLL_CLEAR_OF_FLAMES))
		return TRUE
	return bot_fuel_within(T, BOT_ROLL_CLEAR_OF_FUEL) && bot_flames_within(T, BOT_FUEL_NEAR_FLAMES)

/// Air that a flame would set alight within `range` of T (bot_flame_would_catch()). A plasma cloud goes up all at once when it catches.
/proc/bot_fuel_within(turf/T, range)
	for(var/turf/open/N in RANGE_TURFS(range, T))
		if(bot_flame_would_catch(N))
			return TRUE
	return FALSE

/// A burning tile within `range` of T.
/proc/bot_flames_within(turf/T, range)
	for(var/turf/open/N in RANGE_TURFS(range, T))
		if(N.active_hotspot)
			return TRUE
	return FALSE

/// The nearest floor that doesn't burn, the way the air goes: a fire's air reaches wherever a person can walk, near enough. Past the plasma
/// where it can: the first unburnt tile of a plasma fire is the next one it takes. A traitor lit the Combo Cafe's plasma and four of the crew
/// stepped from one edge tile to the next till the fire caught them up (Bot Shift n1213a run5).
/proc/bot_way_out_of_fire(turf/open/from)
	var/list/seen = list()
	seen[from] = TRUE
	var/list/frontier = list(from)
	var/turf/open/unburnt
	// With nowhere clear of the plasma, the floor with none on it furthest from the flames: the nearest such had it stepping back and
	// forth between two tiles at the cloud's edge while it burnt (gym, plasma fire).
	var/turf/open/no_fuel
	var/no_fuel_gap = -1
	var/list/flames = list()
	for(var/turf/open/F in RANGE_TURFS(BOT_FUEL_NEAR_FLAMES, from))
		if(F.active_hotspot)
			flames += F
	for(var/depth in 1 to 20)
		var/list/next = list()
		for(var/turf/open/T as anything in frontier)
			for(var/turf/open/N as anything in T.atmos_adjacent_turfs)
				if(seen[N])
					continue
				seen[N] = TRUE
				if(isspaceturf(N) || is_blocked_turf(N, TRUE))
					continue
				if(!bot_tile_burns(N))
					if(!bot_too_near_fire(N))
						return N
					if(!bot_flame_would_catch(N))
						var/gap = 99
						for(var/turf/F as anything in flames)
							gap = min(gap, get_dist(N, F))
						if(gap > no_fuel_gap)
							no_fuel = N
							no_fuel_gap = gap
					if(!unburnt && depth <= 8)
						unburnt = N
				next += N
		frontier = next
	return no_fuel || unburnt

// True the instant a fire is actually in front of the bot, not just "on the station
// somewhere" - view() is BYOND's line-of-sight-aware range check (unlike range()/
// orange(), it respects walls/opacity the way a real player's vision does), so this
// only fires for a fire the bot could genuinely see right now. Checked every tick in
// handle_wander() (bot_brain.dm), ahead of and independent from the timer-gated
// try_fire_response_round() below - a bot standing right next to a fire that just
// started has no business waiting out next_fire_check_time's normal 5-15s pace before
// reacting, the same way a real person notices flames in front of them immediately.
/// A fire in sight that's somebody's to put out (not a burn chamber's), or null. Where each one it sees is, it now knows.
/datum/bot_brain/proc/can_see_active_fire()
	// No fire anywhere near: no look round for one. A view() a tick for every bot came to 112 us a call, 4 seconds a shift.
	var/list/fires = SSair.hotspots
	if(!length(fires))
		return null
	var/turf/here = get_turf(owner)
	if(!here)
		return null
	if(length(fires) < FIRE_MANY_HOTSPOTS)
		var/near = FALSE
		for(var/obj/effect/hotspot/F as anything in fires)
			if(F.z == here.z && get_dist(F, here) <= FIRE_SIGHT_RANGE && !bot_fire_meant_to_burn(F.loc))
				near = TRUE
				break
		if(!near)
			return null
	var/obj/effect/hotspot/seen
	for(var/obj/effect/hotspot/H in view(FIRE_SIGHT_RANGE, owner))
		if(QDELETED(H) || bot_fire_meant_to_burn(H.loc))
			continue
		learn_of_fire(get_area(H), "saw it")
		LAZYSET(fire_seen_at, get_area(H), world.time)
		if(!seen)
			seen = H
	return seen

/// The nearest fire it knows of (seen, read off an alert console or heard of), or null.
/datum/bot_brain/proc/find_active_fire()
	if(!LAZYLEN(fires_known))
		return null
	for(var/area/A as anything in fires_known.Copy())
		if(fires_known[A] < world.time)
			fires_known -= A
	if(!length(fires_known))
		fires_known = null
		return null
	var/turf/bot_turf = get_turf(owner)
	var/obj/effect/hotspot/best
	var/best_dist
	for(var/obj/effect/hotspot/H in SSair.hotspots)
		if(QDELETED(H))
			continue
		var/turf/T = get_turf(H)
		if(!T || T.z != owner.z || !knows_of_fire_in(T.loc) || bot_fire_meant_to_burn(T))
			continue
		var/dist = get_dist(bot_turf, T)
		if(!best || dist < best_dist)
			best = H
			best_dist = dist
	return best

/// The nearest extinguisher cabinet with one in it that it can walk to.
/datum/bot_brain/proc/find_extinguisher_cabinet()
	var/turf/bot_turf = get_turf(owner)
	var/obj/structure/extinguisher_cabinet/best
	var/best_dist
	for(var/obj/structure/extinguisher_cabinet/C as anything in bot_instances_of(/obj/structure/extinguisher_cabinet))
		if(!C.stored_extinguisher || world.time < LAZYACCESS(cabinet_no_way_until, WEAKREF(C)))
			continue
		var/turf/T = get_turf(C)
		if(!T || T.z != owner.z)
			continue
		if(!heat_proof() && (bot_tile_burns(T) || bot_tile_burns(get_step(T, C.dir)))) //where you'd stand to open it
			continue
		var/dist = get_dist(bot_turf, T)
		if(!best || dist < best_dist)
			best = C
			best_dist = dist
	return best

// A turf `range` tiles out from the fire, in whatever direction the bot's currently
// approaching from - not full pathfinding-aware, but pursue() (bot_movement.dm) already
// routes to the nearest REACHABLE point near any target it can't stand exactly on, so an
// unreachable exact tile here still resolves to somewhere safely nearby in practice.
/// A floor tile in view of the fire and out of the flames to spray it from, `range` tiles back, on its own side; falls back to a tile straight back along the way it came.
/datum/bot_brain/proc/find_safe_spray_turf(turf/fire_turf, range)
	var/turf/bot_turf = get_turf(owner)
	if(!fire_turf || !bot_turf)
		return null
	// Floor it can stand on that sees the fire, out of the flames, as far back as the extinguisher reaches, on its own side. Straight
	// back along the way it came was often a wall or the middle of the fire: in a plasma flood in Hippie's Bar the engineers gave up on
	// every fire they tried, and four of the crew burned.
	var/turf/best
	var/best_score
	for(var/turf/open/T in view(range, fire_turf))
		if(T == fire_turf || isspaceturf(T) || T.active_hotspot || is_blocked_turf(T, TRUE))
			continue
		var/score = get_dist(T, bot_turf) + (range - get_dist(T, fire_turf)) * 2
		if(!best || score < best_score)
			best = T
			best_score = score
	return best || get_ranged_target_turf(fire_turf, get_dir(fire_turf, bot_turf) || SOUTH, range)

/// Starts fighting a fire it knows of, if it's a responder in good enough shape (not burning itself, over half health).
/datum/bot_brain/proc/try_fire_response_round()
	if(!is_fire_responder()) //goals/team_repairs.dm: helpers too
		return FALSE
	// Alight, or already burnt half to death: somebody else's fire to fight. An engineer at half health and still burning went back
	// for an extinguisher, then to fix the cable in the same fire.
	// Alight in gear fire can't get through (an atmos hardsuit), it doesn't roll (try_put_self_out(), bot_brain.dm) and is no worse off for it:
	// stood down for it, an atmos tech walked through the flames it came to fight for 20 s, fighting none (the g52a full gym, night 2026-12-05).
	if((owner.on_fire && owner.get_thermal_protection() < FIRE_IMMUNITY_MAX_TEMP_PROTECT) || owner.health < owner.maxHealth * BOT_FIRE_MIN_HEALTH)
		return FALSE
	if(!LAZYLEN(fires_known)) //none it knows of: no goal to find that out
		return FALSE
	if(length(SSair.hotspots) && world.time >= next_fire_fight && find_active_fire())
		return assign_goal(new /datum/bot_goal/fight_fire())
	var/area/stale = stale_fire_alarm_area()
	if(!stale)
		return FALSE
	LAZYREMOVE(fires_known, stale) //one trip to it: no way to the alarm isn't tried again every few seconds
	// Not through a door its card doesn't open. Engineers set off for the Kitchen's alarm and gave up at once on "no path", 62 of the 99
	// fire alarm give-ups in Bot Shift batch night1. Whoever works there resets it.
	var/obj/machinery/firealarm/F = room_fire_alarm(stale)
	if(F && !can_walk_lawfully_to(F))
		bot_log(src, "nothing burning in [stale.name], but its fire alarm's behind doors I can't open")
		rest_stale_alarm(stale)
		return FALSE
	bot_log(src, "nothing burning in [stale.name], and its fire alarm going: off to reset it")
	return try_fire_alarm(stale, FALSE)

/// The nearest room it knows of with its fire alarm going, nothing burning in it, and air at the alarm that wouldn't set it off again, or null:
/// the alarm went off on air that has since passed. Bot Shift night25 crew 80: the telecomms server room's 80 K air reached a dead
/// end of the Fore Primary Hallway, its alarm tripped at 256.9 K, and the Chief Engineer read it at the console and found no fire to
/// put out. Nobody reset it, and its firelocks kept the Quartermaster, who has no crowbar, in Cargo for the last ten minutes of the
/// shift and off the shuttle. Gone to and reset, as a player who finds no fire does. Not a room kept cold on purpose: the CE settles
/// those at the console (goals/check_alert_console.dm).
/datum/bot_brain/proc/stale_fire_alarm_area()
	var/area/best
	var/best_dist
	for(var/area/A as anything in fires_known)
		if(fires_known[A] < world.time || !A.fire || is_type_in_typecache(A, GLOB.bot_cold_by_design_areas) || bot_area_burning(A))
			continue
		// Flames seen there with its own eyes in the last half minute: one out for a moment isn't the fire gone. A bot pulled the alarm on
		// flames it saw and reset it 0.7 s later, the fire still burning (the g91 full gym, 2026-12-06). Read on a console or heard of, it goes.
		if(world.time < LAZYACCESS(fire_seen_at, A) + 30 SECONDS && LAZYACCESS(fire_seen_at, A))
			continue
		if(world.time < LAZYACCESS(stale_alarm_rest_until, A)) //gave up on its reset a while ago (rest_stale_alarm())
			continue
		var/obj/machinery/firealarm/F = room_fire_alarm(A)
		if(!F || F.z != owner.z || (gym_run && get_area(F) != get_area(owner))) //a Bot Gym run's own arena: its console lists them all
			continue
		// and air at it a body can stand: in a burning room's heat and smoke the flames can be gone for a moment (a fire goes out
		// and catches again tile by tile), and that room isn't done with
		var/turf/T = get_turf(F)
		var/datum/gas_mixture/air = T.return_air()
		if(!air || A.fire_trips_at(air.return_temperature()) || !turf_air_is_breathable(T))
			continue
		var/dist = get_dist(owner, F)
		if(!best || dist < best_dist)
			best = A
			best_dist = dist
	return best

// Same immediate-rechain idea as continue_contamination_round() (respond_to_
// contamination.dm) - finish one fire, go straight to the next instead of waiting out
// the normal wander pace.
/// After a fire is put out: looks at once for the next one, then the room's alarm to reset.
/datum/bot_brain/proc/continue_fire_response_round(area/fought)
	continue_goal_chain(CALLBACK(src, PROC_REF(after_fire_round), fought))

/datum/bot_goal/fight_fire
	var/turf/spray_from
	/// The room the fire's in, for its alarm once it's out
	var/area/fire_area
	/// The burning tile: the fight is with it. Its flame (target) is made again every few ticks while it burns, and a flame gone is no fire out.
	var/turf/fire_turf
	/// WEAKREF of the extinguisher cabinet it set off for (ensure_extinguisher), if any
	var/datum/weakref/cabinet

/datum/bot_goal/fight_fire/resolve_target(datum/bot_brain/bot)
	var/obj/effect/hotspot/H = bot.find_active_fire()
	if(!H)
		return
	fire_turf = get_turf(H)
	if(!fire_turf)
		return
	var/immune = bot.bot_is_heat_immune_to(H.temperature)
	spray_from = bot.find_safe_spray_turf(fire_turf, immune ? FIRE_IMMUNE_SPRAY_RANGE : FIRE_UNPROTECTED_SPRAY_RANGE)
	if(!spray_from)
		return
	target = H
	src.fire_turf = fire_turf
	fire_area = get_area(fire_turf)
	bot_log(bot, "going to put out the fire in [get_area_name(fire_turf)] at [bot_coord(fire_turf)], from [bot_coord(spray_from)]")

/datum/bot_goal/fight_fire/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/fight_fire(spray_from))

/datum/bot_goal/fight_fire/on_success(datum/bot_brain/bot)
	bot.continue_fire_response_round(fire_area)

/// Given up with no extinguisher in hand: the cabinet it went for is let be a while, and the fire a little. With no way to the nearest
/// cabinet (another room behind a door, in the gym another arena) it set off for the same one every second, 18 give-ups in 20 s (g91).
/datum/bot_goal/fight_fire/on_give_up(datum/bot_brain/bot)
	. = ..()
	if(bot.find_carried_tool(/obj/item/extinguisher))
		return
	if(cabinet)
		LAZYINITLIST(bot.cabinet_no_way_until)
		bot.cabinet_no_way_until[cabinet] = world.time + 5 MINUTES
	bot.next_fire_fight = world.time + 20 SECONDS
	bot_log(bot, "no extinguisher got for the fire: leaving it 20 s[cabinet ? ", and that cabinet 5 minutes" : ""]")

/datum/bot_brain
	/// WEAKREF(extinguisher cabinet) -> world.time it's gone for again: given up on with no extinguisher got (fight_fire/on_give_up()).
	var/list/cabinet_no_way_until
	/// No fire fought before this: the last one was given up on with no extinguisher in hand.
	var/next_fire_fight = 0

/datum/bot_strategy/fight_fire/New(turf/spray_from)
	. = ..()
	var/datum/bot_step/move_to/to_spray_spot = new()
	to_spray_spot.step_target = spray_from
	steps = list(new /datum/bot_step/ensure_extinguisher(), to_spray_spot, new /datum/bot_step/spray_fire())

/datum/bot_strategy/fight_fire/is_feasible(datum/bot_brain/bot)
	return TRUE

// Covers both real-world sources at once - "often found in fire fighting closets or
// extinguisher cabinets": a fast path for the wall-mounted /obj/structure/
// extinguisher_cabinet case (a single attack_hand() click dispenses its stored one
// directly, extinguisher.dm - it's NOT a closet subtype, so acquire_item_type's own
// closet-search tier below would never find one sitting in one), and a fallback through
// the same generic item-fetch machinery every other tool acquisition in this system
// already uses (acquire_item_type.dm) for everything else - loose extinguishers, AND any
// /obj/structure/closet's contents, firefighting closets (utility_closets.dm's
// /obj/structure/closet/firecloset, stocked with a fire suit + mask + tank +
// extinguisher) included, since that search isn't restricted to any specific closet
// subtype. Suspended as a sub-goal rather than searched inline here, same as
// gear_up_eva.dm's own tank-fetch - the outer goal (this fire) resumes automatically
// once it's satisfied.
/// An extinguisher in hand to start with: from a wall cabinet by a click, else any it can fetch (acquire_item_type: loose, or from a fire closet).
/datum/bot_step/ensure_extinguisher/execute(datum/bot_brain/bot)
	if(bot.find_carried_tool(/obj/item/extinguisher))
		return GOAL_STEP_SUCCESS
	var/obj/structure/extinguisher_cabinet/C = bot.find_extinguisher_cabinet()
	if(C)
		var/datum/bot_goal/fight_fire/G = bot.current_goal
		if(istype(G))
			G.cabinet = WEAKREF(C)
		if(!bot.owner.Adjacent(C))
			bot.pursue(C, "goal", force = TRUE)
			return GOAL_STEP_PENDING
		bot.use_atom(C)
		if(bot.find_carried_tool(/obj/item/extinguisher))
			return GOAL_STEP_SUCCESS
	var/datum/bot_goal/acquire_item_type/sub = new()
	sub.item_type = /obj/item/extinguisher
	if(bot.suspend_goal_for(sub))
		return GOAL_STEP_PENDING
	bot_log(bot, "no fire extinguisher reachable to fight this fire with")
	return GOAL_STEP_FAIL

/// At the spray spot: draws the extinguisher, takes its safety off and sprays the tile, each a beat after the one before. SUCCESS once the tile has stopped burning (looked at after the beats, since the flame it chose is remade every few ticks). PENDING after a spray.
/datum/bot_step/spray_fire/execute(datum/bot_brain/bot)
	// Out is no flames on the tile it came for. It went by the flame it chose, and a tile's flame is made again every few ticks while it burns:
	// one gone as it reached its spray spot was taken for the fire out, and it walked off a burning tile without a spray (the safety test in
	// a full gym's crowd, 10 of 17 full gyms, night 2026-12-05).
	var/datum/bot_goal/fight_fire/G = bot.current_goal
	var/turf/open/fire_turf = istype(G) ? G.fire_turf : null
	if(!istype(fire_turf) || !fire_turf.active_hotspot)
		return GOAL_STEP_SUCCESS //already out - someone/something else got it, or it burned itself out
	G.target = fire_turf.active_hotspot //the flame there now: what the goal is after stays something that's there (forget_deleted() ends a goal after a deleted one)
	var/obj/item/extinguisher/E = bot.find_carried_tool(/obj/item/extinguisher)
	if(!E)
		bot_log(bot, "lost my extinguisher mid-fight somehow")
		return GOAL_STEP_FAIL
	if(E.reagents.total_volume < 1)
		bot_log(bot, "[E] is empty - can't keep fighting this fire")
		return GOAL_STEP_FAIL
	// The draw, the safety and the spray are three inputs, each a beat after the one before (they were one instant: the extinguisher out of
	// the bag, its safety off and sprayed in the same tick).
	var/drawn = bot.owner.get_active_held_item() != E
	if(drawn && !bot.ready_in_hand(E, TRUE)) //put_in_hands() on one in a pocket left it in the pocket too: a hard delete
		bot_log(bot, "couldn't get [E] into my hand")
		return GOAL_STEP_FAIL
	if(drawn)
		bot.hand_beat()
	if(E.safety && !QDELETED(E) && bot.owner.get_active_held_item() == E)
		bot.toggle_in_hand(E)
		bot.hand_beat()
	// Those slept: the fire may be out by now, or the extinguisher gone from the hand. Out is no flames on the tile: the hotspot object it
	// chose is made again every few ticks while the tile burns, and is no more "the fire" than the one that took its place.
	var/turf/open/burning = fire_turf
	if(QDELETED(bot.owner) || !istype(burning) || !burning.active_hotspot)
		return GOAL_STEP_SUCCESS
	if(QDELETED(E) || bot.owner.get_active_held_item() != E || E.safety)
		bot_log(bot, "lost my extinguisher mid-fight somehow")
		return GOAL_STEP_FAIL
	bot.owner.face_atom(fire_turf)
	bot.telemetry_shortcut("afterattack", E, fire_turf) //telemetry
	E.afterattack(fire_turf, bot.owner, 0) //internally cooldown-gated (last_use, extinguisher.dm) - harmless to call again before it's ready
	return GOAL_STEP_PENDING

#undef FIRE_IMMUNE_SPRAY_RANGE
#undef FIRE_SIGHT_RANGE
#undef FIRE_MANY_HOTSPOTS
#undef BOT_FIRE_SAY_REST
#undef BOT_FIRE_ROOM_REST
#undef BOT_FIRE_MIN_HEALTH
#undef FIRE_UNPROTECTED_SPRAY_RANGE
#undef FIRE_KNOWN_FOR
