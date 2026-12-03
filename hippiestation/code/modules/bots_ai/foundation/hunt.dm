// Hunting (the plan's foundation/hunt.dm, M3): looking for somebody it's lost. Lose sight of a suspect and an officer used to say so on the
// radio and give up. A player looks: where they were last seen, the rooms they'd have gone on to, the lockers and crates they could be in.
//
// The search (search_for): a belief over the rooms round where they were last seen (the tactical map's rooms, foundation/tactical_map.dm),
// spreading out to the rooms next door as time goes on, more the way they were heading, and dropping for a room once it's been searched.
// In each room it opens the lockers, crates and body bags, nearest the likeliest spot first; seeing them ends it (the arrest, or whatever
// it was, takes over again). How long it keeps at it, and how many places it opens, goes by skill (skill.dm). An apex hunter is also
// steered by the director (apex/director.dm): now and then a clue of roughly where they are, never the tile.
// In the gym (one room, no tactical map) it's the hiding spots round the last sighting, or round the clue.
//
// Entry points: start_search() (a suspect or mark lost), the search_for goal, mark_whereabouts() and search_for_mark() (a killer's
//   chase: close_in, goals/robust.dm), and cut_off_point() (arrests and chases).

#define BOT_SEARCH_RANGE 8

/datum/bot_brain
	/// When it last saw somebody it's searching for close to: the director eases off after a close call
	var/search_close_call_at = 0

/// Starts a search for Q, last seen at `last_seen` at `seen_at`. `why`: "arrest" (a major crime), "arrest_minor", "hunt" or "kill".
/datum/bot_brain/proc/start_search(mob/living/Q, turf/last_seen, seen_at, why)
	if(!Q || !last_seen || QDELETED(owner) || owner.stat != CONSCIOUS)
		return FALSE
	var/mob/living/carbon/C = Q
	if(Q.stat != CONSCIOUS || (istype(C) && C.handcuffed))
		return FALSE //caught or down already: nobody to search for (somebody else's arrest, often)
	var/datum/bot_goal/search_for/S = new(Q, last_seen, seen_at, why)
	S.heading_away = get_dir(owner, last_seen)
	if(!assign_goal(S))
		return FALSE
	bot_log(src, "HUNT: lost [Q] - searching from [get_area_name(last_seen, TRUE)] ([why])")
	bot_tally("searches")
	return TRUE

/datum/bot_goal/search_for
	exclusive = TRUE
	never_rests = TRUE
	doing = "searching for somebody"
	var/datum/weakref/quarry_ref
	var/turf/last_seen
	var/seen_at = 0
	var/why
	/// Which way they went: from the hunter to where they were last seen
	var/heading_away = 0
	var/ends_at = 0
	var/spots_left = 0
	/// Hiding spot -> TRUE, opened (or no getting to it)
	var/list/checked = list()
	/// Area -> how likely they're in it
	var/list/belief = list()
	/// Area -> TRUE, been and looked
	var/list/visited = list()
	var/next_spread = 0
	/// Where the director last said they were, roughly (apex/director.dm)
	var/turf/clue
	var/next_clue = 0
	/// The place it's walking to, to look round it
	var/turf/heading_for
	var/obj/spot_going_to
	var/spot_tries = 0
	/// Nowhere left to look, waiting on a clue (apex)
	var/listening = FALSE
	/// Been to where they were last seen (or the latest clue) and looked round it
	var/looked_at_centre = FALSE

/datum/bot_goal/search_for/New(mob/living/Q, turf/T, at, reason)
	. = ..()
	quarry_ref = WEAKREF(Q)
	last_seen = T
	seen_at = at
	why = reason
	lawful = (reason == "arrest_minor" || reason == "hunt" || reason == "kill_quiet")
	target = T

/datum/bot_goal/search_for/resolve_target(datum/bot_brain/bot)
	target = last_seen

/datum/bot_goal/search_for/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/search_for/on_success(datum/bot_brain/bot)
	var/mob/living/carbon/human/Q = quarry_ref?.resolve()
	if(!istype(Q) || Q.stat == DEAD)
		return
	if(why == "arrest" || why == "arrest_minor")
		addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, begin_arrest), Q), 1)

/// Its skill's patience (skill.dm): how long, and how many places it opens. Apex: two and a half minutes and 30 places (a minute and 6
/// for a minor charge); mid skill: a minute and a half and 12 (40 s and 4); anybody else 40 s and 3 (20 s and 1). Also sets the belief
/// going: the room it was last seen in is certain, and the rooms of where somebody running would go start a little likelier.
/datum/bot_goal/search_for/proc/start_looking(datum/bot_brain/bot)
	var/minor = why == "arrest_minor"
	if(bot.is_apex())
		ends_at = world.time + (minor ? 60 SECONDS : 150 SECONDS)
		spots_left = minor ? 6 : 30
	else if(bot.skill_at_least(BOT_SKILL_MID))
		ends_at = world.time + (minor ? 40 SECONDS : 90 SECONDS)
		spots_left = minor ? 4 : 12
	else
		ends_at = world.time + (minor ? 20 SECONDS : 40 SECONDS)
		spots_left = minor ? 1 : 3
	var/area/A = get_area(last_seen)
	belief[A] = 1
	next_spread = world.time + 5 SECONDS
	add_destination_priors(bot)

/datum/bot_goal/search_for/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/Q = quarry_ref?.resolve()
	var/mob/living/carbon/C = Q
	if(!Q || Q.stat == DEAD || (istype(C) && C.handcuffed))
		return GOAL_STEP_FAIL
	if(!ends_at)
		start_looking(bot)
	var/turf/their_turf = get_turf(Q)
	if(isturf(Q.loc) && (Q in view(BOT_SIGHT_RANGE, bot.owner)))
		bot.stop_pursuit()
		bot_log(bot, "HUNT: found [Q] in [get_area_name(Q, TRUE)]")
		bot_tally("found somebody being searched for")
		bot.search_close_call_at = world.time
		return GOAL_STEP_SUCCESS
	if(their_turf && their_turf.z == bot.owner.z && get_dist(their_turf, bot.owner) <= 3)
		bot.search_close_call_at = world.time //right by them and didn't know it
	if(world.time > ends_at)
		bot_log(bot, "HUNT: gave up looking for [Q]")
		return GOAL_STEP_FAIL
	if(++step.actions > 115)
		step.actions = 0 //the staged step's own count: a search goes on as long as its patience
	bot.director_clue(src, Q) //apex/director.dm
	if(world.time >= next_spread)
		next_spread = world.time + 5 SECONDS
		spread_belief(bot)
	var/mob/living/carbon/human/H = bot.owner
	// First to where they were last seen, or the latest clue, and a look round from there
	if(!looked_at_centre)
		var/turf/centre = search_centre()
		if(centre && centre.z == H.z && get_dist(H, centre) > 2 && ++spot_tries <= 20)
			if(bot.pursue_target != centre)
				bot.pursue(centre, "follow", force = TRUE)
			if(bot.pursue_target == centre) //no way there: a look round from here (below), not another try every half second
				return step.again(bot, 5)
		looked_at_centre = TRUE
		spot_tries = 0
		bot.stop_pursuit()
		return step.again(bot, 3)
	// The next place they could be in, near where they most likely are
	if(spots_left > 0)
		var/obj/spot = spot_going_to
		if(!spot || QDELETED(spot) || checked[spot])
			spot = next_spot(bot)
			spot_going_to = spot
			spot_tries = 0
		if(spot)
			if(!H.Adjacent(spot))
				if(++spot_tries > 12)
					checked[spot] = TRUE //no getting to it
					return step.again(bot, 2)
				if(bot.pursue_target != spot)
					bot.pursue(spot, "follow", force = TRUE)
				// No way to it: on to the next. It asked for a way to it again every half second, twelve times, before it let it go: a
				// traitor after somebody stood outside the Brig re-planning a walk to each cell's locker, a second and a half of the
				// shift apiece, twenty-five plans in one second of the server's time (Bot Shift watch5 run9, Wren Gallagher).
				if(bot.pursue_target != spot)
					checked[spot] = TRUE
					return step.again(bot, 2)
				return step.again(bot, 5)
			bot.stop_pursuit()
			checked[spot] = TRUE
			spots_left--
			bot_log(bot, "HUNT: checking [spot] for [Q]")
			open_spot(bot, spot)
			return step.again(bot, 5)
	// Nothing left to open round here: on to the likeliest room it hasn't been to
	var/turf/here = get_turf(H)
	if(heading_for && get_dist(here, heading_for) > 1 && !visited[get_area(heading_for)])
		if(bot.pursue_target != heading_for)
			bot.pursue(heading_for, "follow", force = TRUE)
		if(bot.pursue_target == heading_for)
			return step.again(bot, 5)
		// No way there: counted as looked at, on to the next likeliest (below)
	if(heading_for)
		visited[get_area(heading_for)] = TRUE
		belief[get_area(heading_for)] *= 0.1
	heading_for = next_place(bot)
	if(!heading_for)
		// An apex hunter listens out for them (apex/director.dm) for as long as its patience lasts; anybody else has run out of ideas
		if(bot.is_apex())
			if(!listening)
				listening = TRUE
				bot_log(bot, "HUNT: nowhere left to look for [Q] - listening out for them")
			bot.stop_pursuit()
			return step.again(bot, 10)
		bot_log(bot, "HUNT: nowhere left to look for [Q]")
		return GOAL_STEP_FAIL
	listening = FALSE
	bot.pursue(heading_for, "follow", force = TRUE)
	return step.again(bot, 5)

/// Where somebody running would be going (mid skill and up): hurt, to Medbay; wanted, into maintenance to lie low; with the shuttle in,
/// to Departures. The rooms of that kind near the last sighting start a little likely.
/datum/bot_goal/search_for/proc/add_destination_priors(datum/bot_brain/bot)
	var/mob/living/Q = quarry_ref?.resolve()
	var/datum/tactical_map/M = tactical_map(bot.owner.z)
	if(!Q || !M || !bot.skill_at_least(BOT_SKILL_MID))
		return
	var/list/kinds = list()
	if(Q.health < Q.maxHealth * 0.6)
		kinds += /area/medical
	if(why == "arrest" || why == "arrest_minor" || why == "hunt")
		kinds += /area/maintenance
	if(SSshuttle.emergency?.mode == SHUTTLE_DOCKED)
		kinds += /area/hallway/secondary/exit
	if(!length(kinds))
		return
	for(var/area/A as anything in M.links)
		if(!is_type_in_list(A, kinds))
			continue
		var/turf/centre = M.centre_of(A)
		if(centre && get_dist(centre, last_seen) <= 40)
			belief[A] += 0.3

/// Where a search spreads out from: the clue it has, or else where they were last seen.
/datum/bot_goal/search_for/proc/search_centre()
	return clue || last_seen

/// The nearest unopened hiding spot round the likeliest spot: lockers, crates, body bags, morgue trays
/datum/bot_goal/search_for/proc/next_spot(datum/bot_brain/bot)
	var/turf/centre = search_centre()
	var/obj/best
	var/best_dist
	for(var/obj/O in range(BOT_SEARCH_RANGE, centre))
		if(checked[O] || !bot_hiding_spot(O))
			continue
		var/dist = get_dist(O, centre)
		if(!best || dist < best_dist)
			best = O
			best_dist = dist
	return best

/// Whether this is a place somebody could be hiding that hasn't been looked in yet: a shut locker, crate or body container.
/proc/bot_hiding_spot(obj/O)
	var/obj/structure/closet/C = O
	if(istype(C))
		return !C.opened && !C.wall_mounted
	var/obj/structure/bodycontainer/B = O
	return istype(B) && B.connected && B.connected.loc == B //a morgue tray that's in

/// Opens a hiding spot to look in it; a locker that's locked or welded shut is logged and given up on.
/datum/bot_goal/search_for/proc/open_spot(datum/bot_brain/bot, obj/spot)
	var/obj/structure/closet/C = spot
	if(istype(C))
		if(!bot.open_closet(C) && (C.locked || C.welded))
			bot_log(bot, "HUNT: [C] won't open")
		return
	bot.use_atom(spot) //a morgue tray rolls out

/// The rooms round where they were last seen get likelier as time goes on, more the way they were heading
/datum/bot_goal/search_for/proc/spread_belief(datum/bot_brain/bot)
	var/datum/tactical_map/M = tactical_map(bot.owner.z)
	if(!M)
		return
	var/list/next = list()
	for(var/area/A as anything in belief)
		var/w = belief[A]
		next[A] += w * 0.75
		for(var/area/N as anything in M.neighbours(A))
			var/turf/centre = M.centre_of(N)
			var/bias = 1
			if(heading_away && centre && last_seen)
				var/d = get_dir(last_seen, centre)
				bias = (d & heading_away) ? 1.5 : 0.7
			next[N] += w * 0.25 * bias * (visited[N] ? 0.1 : 1)
	belief = next

/// The likeliest room it hasn't looked round yet: a floor tile at its middle
/datum/bot_goal/search_for/proc/next_place(datum/bot_brain/bot)
	var/datum/tactical_map/M = tactical_map(bot.owner.z)
	if(!M)
		return null
	if(clue && !visited[get_area(clue)])
		return clue
	var/area/best
	for(var/area/A as anything in belief)
		if(visited[A] || !belief[A])
			continue
		if(!best || belief[A] > belief[best])
			best = A
	return best ? M.centre_of(best) : null

/datum/bot_goal/hunt/on_success(datum/bot_brain/bot)
	. = ..()
	var/mob/living/mark = mark_ref?.resolve()
	if(mark && mark.stat != DEAD && !(mark in view(BOT_SIGHT_RANGE, bot.owner)))
		addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_search), mark, last_seen, seen_at, "hunt"), 2)

// ---------------------------------------------------------------------------------------------
// Killers who don't know where their mark is
// ---------------------------------------------------------------------------------------------
// A traitor's kill (goals/traitor.dm, goals/robust.dm) used to walk straight to its mark wherever on the station they were, through walls
// as far as knowing went. Now it goes by what it's seen: in sight, at them; seen in the last ten seconds, to where they were; otherwise it
// searches (above), an apex killer with the director's clues (apex/director.dm), from where it last saw them, or from their post (their
// job's start point) if it never has. Operatives after the disk have a pinpointer, and go straight there.

/// A sighting of the mark this recent is still where it heads; an apex killer's director clue to where they are comes this often, this often
/// for a minute after a close call (the same rhythm as the director's own for a search, apex/director.dm), and it searches for a lost mark
/// this many times before it's given up
#define BOT_MARK_SEEN_FOR (10 SECONDS)
#define BOT_MARK_CLUE_EVERY (15 SECONDS)
#define BOT_MARK_CLUE_EASED (40 SECONDS)
#define BOT_MARK_CLUE_EASE_FOR (60 SECONDS)
#define BOT_MARK_SEARCHES 3

/datum/bot_goal/traitor_kill
	/// Where this killer last saw its mark, and when
	var/turf/mark_seen_at
	var/mark_seen_time = 0
	var/mark_searches = 0
	/// An apex killer's rough spot from the director, and when it gets a new one
	var/turf/director_spot
	var/director_next = 0

/// Where to head for the mark: the mark, the spot it was just seen at, or null if it's lost (search_for_mark()).
/datum/bot_brain/proc/mark_whereabouts(datum/bot_goal/traitor_kill/G, mob/living/V)
	if(!G || !V)
		return null
	if(istype(G, /datum/bot_goal/traitor_kill/robust/op_disk))
		return V //the pinpointer
	if(isturf(V.loc) && V.z == owner.z && (V in view(BOT_SIGHT_RANGE, owner)))
		G.mark_seen_at = get_turf(V)
		G.mark_seen_time = world.time
		return V
	if(G.mark_seen_at && world.time - G.mark_seen_time < BOT_MARK_SEEN_FOR && get_turf(owner) != G.mark_seen_at)
		return G.mark_seen_at
	// An apex killer has the director (apex/director.dm): roughly where they are, a spot within three tiles of them, new every fifteen
	// seconds (forty for a minute after a close call), and it heads there. At the spot and still nobody in sight, it searches.
	if(is_apex())
		if(!G.director_spot || world.time >= G.director_next)
			var/eased = search_close_call_at && world.time - search_close_call_at < BOT_MARK_CLUE_EASE_FOR
			G.director_spot = bot_director_rough_turf(V)
			G.director_next = world.time + (eased ? BOT_MARK_CLUE_EASED : BOT_MARK_CLUE_EVERY)
			if(G.director_spot)
				bot_log(src, "DIRECTOR: [V] is somewhere round [get_area_name(G.director_spot, TRUE)][eased ? " (eased off)" : ""]")
				bot_tally("director clues")
		if(G.director_spot && G.director_spot.z == owner.z && get_dist(owner, G.director_spot) > 1)
			return G.director_spot
	return null

/// Lost the mark: a search from where it last saw them, or their post. TRUE if it's off searching (the kill picks up after it).
/datum/bot_brain/proc/search_for_mark(datum/bot_goal/traitor_kill/G, mob/living/V)
	if(!G || !V || ++G.mark_searches > BOT_MARK_SEARCHES)
		return FALSE
	var/turf/from = G.mark_seen_at || bot_job_post(V)
	// Never seen them and nowhere to start: an apex killer has the director's word on roughly where they are (apex/director.dm)
	if(!from && is_apex())
		from = bot_director_rough_turf(V)
	if(!from || from.z != owner.z)
		return FALSE
	var/datum/bot_goal/search_for/S = new(V, from, G.mark_seen_time || world.time, G.lawful ? "kill_quiet" : "kill")
	S.breaks_in = G.breaks_in //the doors the kill would swipe its way through, the search does too
	if(!suspend_goal_for(S))
		return FALSE
	bot_log(src, "HUNT: lost [V] - searching for them from [get_area_name(from, TRUE)]")
	bot_tally("searches for a mark")
	return TRUE

/// Where somebody works: their job's start point
/proc/bot_job_post(mob/living/V)
	var/rank = V?.mind?.assigned_role
	if(!rank)
		return null
	for(var/obj/effect/landmark/start/post in GLOB.start_landmarks_list)
		if(post.name == rank)
			return get_turf(post)
	return null

// ---------------------------------------------------------------------------------------------
// Cutting a runner off
// ---------------------------------------------------------------------------------------------
// Somebody running across in front of it: a robust player doesn't run at where they are and end up behind them, it runs at where they'll
// be. From the last two tiles it saw them on, the way they're going; along it, as far as the floor goes (up to six tiles), where they'll
// be; and if it's nearer that spot than they are, it heads there instead. Mid skill and up. A runner going straight away from it is just
// followed.

/// How far ahead along their way it looks (tiles of floor), and how long it keeps the spot it chose while they haven't moved
#define BOT_CUT_AHEAD_TILES 6
#define BOT_CUT_HOLD (1.5 SECONDS)

/datum/bot_brain
	var/datum/weakref/cut_watching
	var/turf/cut_prev_turf
	var/next_cut_note = 0
	/// The spot it's cutting them off at, kept between their steps (it looks more often than they move)
	var/turf/cut_ahead
	var/cut_ahead_until = 0

/// Where to run to get ahead of V, or null to follow them as before.
/datum/bot_brain/proc/cut_off_point(mob/living/V)
	if(!V || !skill_at_least(BOT_SKILL_MID))
		return null
	var/turf/now = get_turf(V)
	var/turf/me = get_turf(owner)
	if(cut_watching?.resolve() != V)
		cut_watching = WEAKREF(V)
		cut_prev_turf = now
		return null
	var/turf/before = cut_prev_turf
	cut_prev_turf = now
	if(before == now && cut_ahead && world.time < cut_ahead_until && get_dist(me, now) >= 3)
		return cut_ahead //no step since the last look: the same spot
	if(!now || !me || !before || before == now || now.z != me.z || get_dist(before, now) > 2 || get_dist(me, now) < 3)
		cut_ahead = null
		return null
	var/dx = SIGN(now.x - before.x)
	var/dy = SIGN(now.y - before.y)
	var/turf/ahead = now
	for(var/i in 1 to BOT_CUT_AHEAD_TILES)
		var/turf/next = locate(ahead.x + dx, ahead.y + dy, ahead.z)
		if(!next || next.density || is_blocked_turf(next, TRUE))
			break
		ahead = next
	if(get_dist(now, ahead) < 2 || get_dist(me, ahead) >= get_dist(now, ahead))
		cut_ahead = null
		return null //it wouldn't get there first
	cut_ahead = ahead
	cut_ahead_until = world.time + BOT_CUT_HOLD
	if(world.time >= next_cut_note)
		next_cut_note = world.time + 10 SECONDS
		bot_log(src, "HUNT: cutting [V] off at [bot_coord(ahead)]")
		bot_tally("cut somebody off")
	return ahead

#undef BOT_SEARCH_RANGE
#undef BOT_MARK_SEEN_FOR
#undef BOT_MARK_CLUE_EVERY
#undef BOT_MARK_CLUE_EASED
#undef BOT_MARK_CLUE_EASE_FOR
#undef BOT_MARK_SEARCHES
#undef BOT_CUT_AHEAD_TILES
#undef BOT_CUT_HOLD
