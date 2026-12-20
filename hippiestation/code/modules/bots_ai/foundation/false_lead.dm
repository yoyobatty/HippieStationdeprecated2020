// Security sent to the wrong end of the station (crew night, 2026-12-20).
//
// A call for Security only ever sent officers to where the caller stood, whatever they said. "Security to Medbay, somebody's being beaten up
// in there!" from Cargo had two officers run to Cargo. Now they go to the place that's named, if one is (bot_call_points_to()), which
// is what anybody calling it in means, a player or a bot.
//
// And it can be a lie. An apex traitor with an officer stood between it and its mark walks round a corner, calls in a fight at the other
// end of the station, gives it ten seconds and goes back for a look (send_security_away()). It only gets to where it can see for itself
// whether they went. It's their own voice on the radio, though, so it's good for two goes: an officer who gets there and finds nothing
// says so, and the second time Security stops listening to that name (cried_wolf()). Players get the same treatment.

/// How many calls that came to nothing it takes, and how long Security remembers them
#define BOT_FALSE_ALARMS 2
#define BOT_FALSE_ALARM_MEMORY (15 MINUTES)
/// The least distance to the place a liar names
#define BOT_LEAD_MIN_DIST 25
/// Between one lie and the next, and after one it couldn't get away to tell
#define BOT_LEAD_REST (8 MINUTES)
#define BOT_LEAD_RETRY (90 SECONDS)

/// Place word -> turf. The Bot Gym's rooms have no names.
/datum/bot_scenario
	var/list/named_spots
/// Place words that are as often a person, or Security itself
GLOBAL_LIST_INIT(bot_places_not_pointed_at, list("security", "sec", "captain", "doctor", "hop", "detective", "janitor", "quartermaster", "tools"))
/// Voice -> list(how many calls that came to nothing, when the last was)
GLOBAL_LIST_EMPTY(bot_false_alarms)

/datum/bot_goal/respond_to_call
	/// It was sent to a place the caller named rather than to the caller, and whose voice it was
	var/named_place = FALSE
	var/caller_voice

/// The spot a call for Security points at if it names one that isn't where the caller is, or null. "Help me, I'm in Cargo" is about the caller.
/proc/bot_call_points_to(lower_line, turf/caller_turf, datum/bot_scenario/gym)
	if(bot_text_has_any(lower_line, list("me", "i'm", "im", "i am", "my", "we're", "us")))
		return null
	var/word = bot_place_pointed_at(lower_line)
	if(!word)
		return null
	if(gym)
		return LAZYACCESS(gym.named_spots, word)
	if(findtext(get_area_name(caller_turf, TRUE), GLOB.bot_place_words[word]))
		return null
	var/area/A = bot_area_named(word, caller_turf) //bot_requests.dm
	return A && bot_middle_of(A, caller_turf.z)

/// The place word a line sends people to: "security to medbay", "a fight in the bar", "he ran into cargo". The longest one, as "med" is in "medbay".
/proc/bot_place_pointed_at(lower_line)
	for(var/word in GLOB.bot_place_words - GLOB.bot_places_not_pointed_at)
		if((. && length(word) <= length(.)) || !bot_text_has_any(lower_line, list(word)))
			continue
		for(var/before in list("to", "in", "at", "into", "near", "outside", "by", "towards"))
			if(findtext(lower_line, "[before] [word]") || findtext(lower_line, "[before] the [word]"))
				. = word
				break

/// Open floor near the middle of an area, kept for the round
/proc/bot_middle_of(area/A, z)
	var/static/list/known = list()
	var/turf/kept = known["[REF(A)] [z]"]
	if(kept && !is_blocked_turf(kept, TRUE))
		return kept
	var/list/turf/floor = list()
	var/x = 0
	var/y = 0
	for(var/turf/open/T in A)
		if(T.z != z || isspaceturf(T))
			continue
		floor += T
		x += T.x
		y += T.y
	if(!length(floor))
		return null
	var/turf/middle = locate(round(x / length(floor)), round(y / length(floor)), z)
	for(var/turf/T as anything in floor)
		if((!. || get_dist(T, middle) < get_dist(., middle)) && !is_blocked_turf(T, TRUE))
			. = T
	known["[REF(A)] [z]"] = .

/// Whether Security has been had by this voice often enough lately
/proc/bot_cried_wolf(voice)
	var/list/told = GLOB.bot_false_alarms[voice]
	return told && told[1] >= BOT_FALSE_ALARMS && world.time < told[2] + BOT_FALSE_ALARM_MEMORY

/// A call from that voice, one that names a place. TRUE if it isn't worth going to. Says so once.
/datum/bot_brain/proc/wont_fall_for(voice, radio_freq)
	if(!bot_cried_wolf(voice))
		return FALSE
	var/list/told = GLOB.bot_false_alarms[voice]
	bot_log(src, "not going to [voice]'s call - the last [told[1]] came to nothing")
	if(length(told) < 3)
		told += TRUE
		bot_tally("didn't fall for another false alarm")
		say_after_typing("[bot_radio_prefix(radio_freq)][pick("Not falling for that again, [voice].", "Yeah, sure, [voice]. Like the last ones?", "[voice], stop wasting our time.")]")
	return TRUE

/// Whether there's anything here for Security: somebody hurt or down, somebody wanted, or something smashed. A smashed cigarette machine in
/// the Library went down as a false alarm, with the one who'd reported it telling the truth.
/datum/bot_brain/proc/something_wrong_here()
	for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, owner))
		if(H != owner && (H.stat != CONSCIOUS || H.health < 70 || H.handcuffed || bot_is_wanted(H)))
			return TRUE
	for(var/obj/O in view(BOT_SIGHT_RANGE, owner))
		if(istype(O, /obj/effect/decal/cleanable/blood) || istype(O, /obj/item/shard))
			return TRUE
		if((ismachinery(O) || isstructure(O)) && O.max_integrity && O.obj_integrity < O.max_integrity * 0.9)
			return TRUE
	return FALSE

/// Had a look round at a place somebody named, and nothing's going on. The first officer there counts it, and Security hears about it.
/datum/bot_brain/proc/false_alarm(voice)
	var/list/told = GLOB.bot_false_alarms[voice]
	if(!told || world.time > told[2] + BOT_FALSE_ALARM_MEMORY)
		told = GLOB.bot_false_alarms[voice] = list(0, 0)
	if(told[2] && world.time < told[2] + 30 SECONDS)
		return //the officer before it said so
	told[1]++
	told[2] = world.time
	bot_log(src, "[voice] called us to [get_area_name(owner, TRUE)] for nothing (number [told[1]])")
	bot_tally("found a call was a false alarm")
	if(told[1] >= BOT_FALSE_ALARMS)
		bot_say(owner, ":s That's [told[1]] times [voice] has sent us off for nothing. Don't bother with their calls.")
	else
		bot_say(owner, ";Nothing going on in [get_area_name(owner, TRUE)], [voice]. Where are they?")

// ---------------------------------------------------------------------------------------------
// The lie
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// 1 on its way round the corner, 2 once it's said and it's giving them time to go
	var/lead_stage = 0
	var/lead_until = 0
	var/next_false_lead = 0
	var/turf/lead_spot

/// An officer stood about by V, both of them in sight. In the first shifts two traitors called it in over an officer they'd walked past with
/// the mark fifty tiles off.
/datum/bot_brain/proc/officer_in_the_way(mob/living/V)
	var/list/seen = view(BOT_SIGHT_RANGE, owner)
	if(!(V in seen))
		return null
	for(var/mob/living/carbon/human/H in seen)
		if(H != owner && H != V && H.stat == CONSCIOUS && !H.handcuffed && bot_is_officer(H) && get_dist(H, V) <= BOT_SIGHT_RANGE)
			return H
	return null

/// From the stalk (goals/traitor.dm) and an apex killer's walk up (goals/robust.dm). TRUE while it's busy with it.
/datum/bot_brain/proc/send_security_away(mob/living/V)
	switch(lead_stage)
		if(0)
			if(!is_apex() || world.time < next_false_lead || !can_radio() || owner.mind?.miming || gone_loud() || bot_is_wanted(owner) || bot_is_officer(V) || bot_cried_wolf(owner.GetVoice()) || !officer_in_the_way(V))
				return FALSE
			next_false_lead = world.time + BOT_LEAD_RETRY
			lead_spot = round_the_corner()
			if(!lead_spot)
				return FALSE
			bot_log(src, "an officer's by [V] - out of sight to [bot_coord(lead_spot)] to call something in somewhere else")
			lead_stage = 1
			lead_until = world.time + 15 SECONDS
			pursue(lead_spot, "follow", force = TRUE)
			return TRUE
		if(1)
			if(world.time > lead_until)
				lead_stage = 0
				return FALSE
			if(get_turf(owner) != lead_spot)
				if(pursuing_kind != "follow" || pursue_target != lead_spot)
					pursue(lead_spot, "follow", force = TRUE)
				return TRUE
			// Nobody in sight of it: it's heard a step away, and an officer looking at it knows where it isn't
			for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, owner))
				if(H != owner && H.stat == CONSCIOUS && (bot_is_officer(H) || get_dist(H, owner) <= 2))
					return TRUE
			var/place = somewhere_far_off()
			if(!place)
				lead_stage = 0
				return FALSE
			lead_stage = 2
			lead_until = world.time + rand(90, 130)
			next_false_lead = world.time + BOT_LEAD_REST
			var/line = pick("Security to [place], somebody's getting beaten up in there!", "Security! There's a guy with a toolbox attacking people in [place]!", "Sec, fight in [place], somebody's down!", "Can we get security to [place]? Someone's attacking the staff.")
			say_after_typing(";[line]")
			bot_log(src, "FALSE LEAD: called Security to [place]")
			bot_tally("sent Security on a false lead")
			return TRUE
		if(2)
			if(world.time < lead_until)
				idle_fidget()
				return TRUE
			lead_stage = 0
			return FALSE
	return FALSE

/// The nearest floor close by that no officer it can see has in sight
/datum/bot_brain/proc/round_the_corner()
	var/list/watched = list()
	for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, owner))
		if(H != owner && H.stat == CONSCIOUS && bot_is_officer(H))
			watched |= view(BOT_SIGHT_RANGE, H)
	var/list/turf/spots = list()
	for(var/turf/open/T in range(9, owner))
		if(!(T in watched) && !isspaceturf(T) && !is_blocked_turf(T, TRUE))
			spots[T] = get_dist(owner, T)
	sortTim(spots, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	for(var/i in 1 to min(5, length(spots)))
		var/turf/T = spots[min(length(spots), i * i)]
		if(can_walk_lawfully_to(T))
			return T
	return null

/// The name of a place a good way off, as it'd be said over the radio
/datum/bot_brain/proc/somewhere_far_off()
	var/turf/here = get_turf(owner)
	if(gym_run)
		return length(gym_run.named_spots) ? pick(gym_run.named_spots) : null
	for(var/word in shuffle(list("medbay", "cargo", "engineering", "science", "arrivals", "the bar", "the kitchen", "hydroponics", "the library", "the chapel", "robotics", "departures")))
		var/turf/T = bot_call_points_to("security to [word]", here)
		if(T && get_dist(here, T) >= BOT_LEAD_MIN_DIST)
			return word
	return null
