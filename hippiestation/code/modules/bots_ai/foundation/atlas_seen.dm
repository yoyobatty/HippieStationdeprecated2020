// The atlas, stage 2 (bm8_runs/atlas_plan.md): danger signs a bot has seen, or been told of, kept room by room with a time. Strolls keep out
// of those rooms, and so do everyday routes for the ones that can kill (a hole in the hull), until it fades. A bot keeps out of what it
// could have seen or been told: a hole three rooms off that nobody's called in isn't one it knows of (the 2026-11-09 world model).
//
// What else changes in a round (a wall gone, a door welded, a machine smashed) the route search already sees for itself on every search,
// so a copy of it here would change nothing a bot does: a hole in the hull is the one change a route search can walk a bot straight into.

/// How long a room stays out of bounds after the last sight (or word) of what was wrong with it.
#define ATLAS_DANGER_FADE (3 MINUTES)
/// A fight moves on: a stroll keeps out of the room for a minute.
#define ATLAS_FIGHT_FADE (1 MINUTES)
/// How far it looks for a hole in the hull.
#define ATLAS_DANGER_SIGHT 7

#define ATLAS_DANGER_SPACED "open to space"
#define ATLAS_DANGER_FIGHT "a fight"

/// What the crew says about a hole in the hull (bot_say_about_breach() in bot_talk_more.dm, and players).
GLOBAL_LIST_INIT(atlas_breach_words, list("hole in the hull", "open to space", "breach", "spaced", "blown a hole", "venting"))

/datum/bot_brain
	/// Room -> list(until, why, turf, keeps routes out): rooms this bot has seen, or been told on the radio, are dangerous to walk into.
	var/list/dangers_known

/// It now knows A is dangerous: why, and for how long from now. Seen again, the time starts over. `routes`: every everyday route keeps
/// out too, not only strolls. Learnt with a walk already under way through it, that walk turns round.
/datum/bot_brain/proc/learn_of_danger(area/A, why, turf/where, fade = ATLAS_DANGER_FADE, routes = FALSE, how = "saw it")
	if(!A || istype(A, /area/space))
		return
	var/list/had = LAZYACCESS(dangers_known, A)
	var/fresh = !had || had[1] < world.time
	LAZYSET(dangers_known, A, list(world.time + fade, why, where || (had && had[3]), routes || (had && had[4] && !fresh)))
	if(!fresh)
		return
	bot_log(src, "keeps out of [A.name] ([why], [how])")
	if(!routes)
		return
	// The route search keeps out of it through the hazard map (bot_hazards.dm, BOT_HAZARD_SPACED), redrawn every 3 seconds: a hole too
	// new to be on it yet is put on it now, or the way round planned below would still go through it.
	var/turf/spot = where && bot_hull_standing_spot(where)
	if(spot && !GLOB.bot_hazard_turfs[spot])
		bot_refresh_hazards()
	if(!length(current_path) || repathing || get_area(owner) == A || !keeps_off_spaced())
		return
	for(var/turf/T as anything in current_path)
		if(T.loc == A)
			bot_log(src, "the way I was going is through [A.name] - another way")
			current_path = null
			cancel_step()
			addtimer(CALLBACK(src, PROC_REF(repath)), 1) //as the off-the-way turn in step_next_node() does: not a search inside the look round
			return

/// A fight seen in A: a stroll keeps out of it for a minute.
/datum/bot_brain/proc/learn_of_fight(area/A)
	learn_of_danger(A, ATLAS_DANGER_FIGHT, null, ATLAS_FIGHT_FADE)

/// Why it keeps out of A, or null: a danger it knows of there that hasn't faded, or a fire it knows of (goals/respond_to_fire.dm).
/datum/bot_brain/proc/danger_known_in(area/A)
	var/list/had = LAZYACCESS(dangers_known, A)
	if(had)
		if(had[1] >= world.time)
			return had[2]
		LAZYREMOVE(dangers_known, A)
	if(knows_of_fire_in(A))
		return "on fire"
	return null

/// Whether its routes keep out of A: a room it knows is open to space (bot_steps_into_hazard(), bot_hazards.dm).
/datum/bot_brain/proc/route_danger_in(area/A)
	var/list/had = LAZYACCESS(dangers_known, A)
	return had && had[4] && had[1] >= world.time

/// Whether what it's doing keeps it out of a room open to space: the same as for a room it's had to get out of for want of air
/// (path_crosses_bad_air(), goals/refill_internals.dm). Not in a fight or an arrest, on a job that goes into bad air, on its way to air or off
/// the station, patching the hole, or with a suit on.
/datum/bot_brain/proc/keeps_off_spaced()
	if(state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST || current_goal?.braves_bad_air || (on_internals_for_work && current_goal?.on_internals))
		return FALSE
	if(istype(current_goal, /datum/bot_goal/seek_air) || istype(current_goal, /datum/bot_goal/evacuate) || istype(current_goal, /datum/bot_goal/patch_hull))
		return FALSE
	return !is_eva_ready()

/// What it can see from where it stands. A hole in the hull (space where the station had floor or wall: GLOB.bot_hull_breaches, from
/// ChangeTurf) puts its room out of bounds; the hole it saw, seen patched, lets the room back in. From keep_an_eye_out() (bot_witness.dm)
/// every few seconds, in a gym run too: it's what the bot sees, not what it does about it. Nothing near: no look round.
/datum/bot_brain/proc/look_for_danger_signs()
	var/turf/here = get_turf(owner)
	if(!here || !isturf(owner.loc))
		return
	var/list/holes
	for(var/turf/T as anything in GLOB.bot_hull_breaches)
		if(T.z == here.z && get_dist(T, here) <= ATLAS_DANGER_SIGHT && isspaceturf(T))
			LAZYADD(holes, T)
	var/list/mended
	for(var/area/A as anything in dangers_known)
		var/list/had = dangers_known[A]
		var/turf/where = had[3]
		if(had[2] == ATLAS_DANGER_SPACED && where && !isspaceturf(where) && where.z == here.z && get_dist(where, here) <= ATLAS_DANGER_SIGHT)
			LAZYSET(mended, where, A)
	if(!holes && !mended)
		return
	var/list/seen = list()
	for(var/turf/T in view(ATLAS_DANGER_SIGHT, owner))
		seen[T] = TRUE
	for(var/turf/T as anything in holes)
		if(seen[T])
			learn_of_danger(get_area(T), ATLAS_DANGER_SPACED, T, routes = TRUE)
	for(var/turf/T as anything in mended)
		var/area/A = mended[T]
		if(!seen[T])
			continue
		var/still_open = FALSE
		for(var/turf/H as anything in holes)
			if(get_area(H) == A)
				still_open = TRUE
				break
		if(!still_open)
			LAZYREMOVE(dangers_known, A)
			bot_log(src, "the hole in [A.name] is patched")

/// The room somebody means in a line about a hole in the hull: a room with a hole in it named in full (the bots call them in by the room's
/// name), else a place word (bot_area_named(), bot_requests.dm).
/proc/atlas_breach_place_named(lower_msg, turf/near)
	var/area/best
	var/best_len = 0
	var/list/checked = list()
	for(var/turf/T as anything in GLOB.bot_hull_breaches)
		var/area/A = get_area(T)
		if(!A || checked[A])
			continue
		checked[A] = TRUE
		var/name = lowertext(format_text(A.name))
		if(length(name) > best_len && findtext(lower_msg, name))
			best = A
			best_len = length(name)
	return best || bot_area_named(lower_msg, near)

/// A hole in the hull called in, to its face or on the radio: that room's out of bounds for it as well. Only while there is one somewhere
/// (as heard_of_fire() only listens while something's burning): a line about a breach is otherwise idle talk, and not worth the look.
/datum/bot_brain/proc/heard_of_danger(mob/living/talker, lower_msg, radio_freq)
	if(talker == owner || !length(GLOB.bot_hull_breaches) || !bot_text_has_any(lower_msg, GLOB.atlas_breach_words))
		return
	var/area/where = atlas_breach_place_named(lower_msg, get_turf(radio_freq ? owner : talker))
	if(!where && !radio_freq)
		where = get_area(talker)
	if(where && where != get_area(owner))
		learn_of_danger(where, ATLAS_DANGER_SPACED, null, routes = TRUE, how = radio_freq ? "heard it on the radio from [talker]" : "told by [talker]")
