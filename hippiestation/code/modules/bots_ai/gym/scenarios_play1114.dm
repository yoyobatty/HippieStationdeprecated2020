// Bot Gym scenarios from the user's Captain round of 2026-11-14 (round-01.12.53): a body Security walked away from, and a lost ID nobody
// replaced.

// ---------------------------------------------------------------------------------------------
// A body found by an officer with something else on (bot_playstyles.dm see_to_body())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/body_found/officer_busy
	name = "bodies: an officer on an errand who comes across a body brings it to Medbay"
	desc = "A Security Officer walking somewhere comes across a body. A body's Security's business: it puts the errand off and drags the body to Medbay's door. The Warden found the user's Captain dead in the Brig, said so on the radio, and went back to shutting the armory shutters (round-01.12.53)."
	job = "Security Officer"
	layout = list(
		"############",
		"#B..K.....G#",
		"#M.........#",
		"############")

/datum/bot_scenario/body_found/officer_busy/make_goal()
	var/datum/bot_goal/gym_reach/G = new
	G.target = first_marker("G")
	return G

/datum/bot_scenario/body_found/officer_busy/post_spawn()
	..()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	brain.register_security()
	brain.diligence = 0 //not the conscientious sort: it's the job that makes it see to the body
	if("body_carry_bias" in brain.vars)
		brain.vars["body_carry_bias"] = 0

/datum/bot_scenario/body_found/officer_busy/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_dist(bot, body) <= 4)
		brain.look_round_the_room() //what keep_an_eye_out() does every few seconds off the gym, on an errand or not (bot_witness.dm)
	if(get_dist(body, first_marker("M")) > 1 || bot.pulling == body)
		if(get_dist(bot, first_marker("G")) <= 1 && bot.pulling != body)
			fail_reason = "walked past the body to where it was going"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/// Out on a trip to a ruin, it doesn't put the trip down for a body. Widderwise dropped its flight home from a space ruin to carry a body
/// there, found no way to, strolled out and drifted in space till its tank ran out (Bot Shift night8 run1).
/datum/bot_scenario/body_found/officer_busy/ruin_trip
	name = "bodies: an officer on its way to a ruin comes across a body, it goes on with the trip"
	desc = "As the officer on an errand who comes across a body, but the errand is a trip out to a ruin. A ruin trip is its way back too, so it doesn't drop it for the body. It goes on till the trip ends by itself."
	var/obj/effect/landmark/ruin/ruin_mark

/datum/bot_scenario/body_found/officer_busy/ruin_trip/make_goal()
	ruin_mark = new(first_marker("G"))
	return new /datum/bot_goal/explore_ruin(ruin_mark)

/datum/bot_scenario/body_found/officer_busy/ruin_trip/post_spawn()
	..()
	brain.pursuit = BOT_PURSUIT_EXPLORE //out exploring, as on shift (explore_time_up() ends the trip otherwise)

/datum/bot_scenario/body_found/officer_busy/ruin_trip/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_dist(bot, body) <= 4)
		brain.look_round_the_room()
	if(bot_transcript_said("dropping /datum/bot_goal/explore_ruin - bringing"))
		fail_reason = "put the ruin trip down for the body"
		return BOT_GYM_FAIL
	// The trip over by itself, the body seen on the way. The walk gives up in an arena now and then, which is fine here.
	if(get_dist(bot, first_marker("G")) <= 1 || bot_transcript_said("giving up on /datum/bot_goal/explore_ruin"))
		return bot_transcript_said("dead in") ? BOT_GYM_PASS : BOT_GYM_PENDING
	return BOT_GYM_PENDING

/datum/bot_scenario/body_found/officer_busy/ruin_trip/release_run()
	if(!QDELETED(ruin_mark))
		qdel(ruin_mark)
	return ..()

/// As the officer above, with the path finder as busy as in a full gym: every one of its slots held for five seconds from when the officer
/// first sees the body. In the night's tenth full gym the way to the body took two and a half seconds to work out, and the officer walked
/// on to the end of its errand meanwhile (see_to_body()). The slots are the whole server's, so it runs on its own.
/datum/bot_scenario/body_found/officer_busy/crowded
	name = "bodies: an officer on an errand comes across a body with the path finder busy, it stops for the body, not walk on past it"
	desc = "As the officer on an errand who comes across a body, but the path finder's slots are all taken for five seconds from the moment it does, as in a crowded full gym. It stops for the body there and then, and brings it to Medbay once the way's worked out."
	station_wide = TRUE //it holds every path finder slot on the server
	layout = list(
		"##############",
		"#B..K......G.#",
		"#M...........#",
		"##############",
		"#h############",
		"##############")
	/// SSpathfinder.mobs slots it holds, and till when
	var/list/held_slots
	var/hold_until = 0

/datum/bot_scenario/body_found/officer_busy/crowded/post_spawn()
	..()
	body.forceMove(first_marker("h")) //walled in out of sight till the walk has its route
	brain.bodies_seen = null
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(crowd_in))

/// On its first step: check() comes round once a second at best, and a busy server's gym let the officer reach the far end first.
/datum/bot_scenario/body_found/officer_busy/crowded/proc/crowd_in()
	SIGNAL_HANDLER
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	INVOKE_ASYNC(src, PROC_REF(hold_slots)) //getfree() can sleep

/datum/bot_scenario/body_found/officer_busy/crowded/proc/hold_slots()
	hold_until = world.time + 5 SECONDS
	held_slots = list()
	var/datum/flowcache/slots = SSpathfinder.mobs
	while(slots.run < slots.lcount)
		held_slots += slots.getfree(bot)
	body.forceMove(first_marker("K"))
	log_line("holding all [length(held_slots)] path finder slots for five seconds, the body [get_dist(bot, body)] tiles off")
	brain.look_round_the_room() //the look keep_an_eye_out() takes, now and not at check()'s next turn

/datum/bot_scenario/body_found/officer_busy/crowded/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(hold_until && world.time >= hold_until)
		let_slots_go()
	if(hold_until && get_dist(bot, body) <= 4)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, look_round_the_room)) //its search can wait out the hold, and the judging doesn't
	if(get_dist(body, first_marker("M")) > 1 || bot.pulling == body)
		if(get_dist(bot, first_marker("G")) <= 1 && bot.pulling != body)
			fail_reason = "walked past the body to where it was going"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/body_found/officer_busy/crowded/proc/let_slots_go()
	for(var/l in held_slots)
		SSpathfinder.mobs.found(l)
	held_slots = null

/datum/bot_scenario/body_found/officer_busy/crowded/release_run()
	if(bot)
		UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	let_slots_go()
	return ..()

// ---------------------------------------------------------------------------------------------
// A new ID (bot_hopping.dm consider_new_id())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/chat/hop_new_id
	name = "asks: somebody who's lost their ID asks the HoP, and gets a new card in their name and job"
	desc = "The Captain, with no ID, asks the HoP for a new one. The HoP knows the face against the manifest, takes a blank from the box of spare IDs, makes it out at the ID console in the Captain's name with the Captain's access, and brings it over. The user's Captain lost his card to a blast and asked the HoP five times; the HoP did EVA access and told him he shouldn't be in the office (round-01.12.53)."
	job = "Head of Personnel"
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#B.....I.#",
		"#..C...X.#",
		"##########")
	var/datum/data/record/manifest_entry

/datum/bot_scenario/chat/hop_new_id/setup()
	place("I", new /obj/machinery/computer/card(first_marker("I")))
	place("X", new /obj/item/storage/box/ids(first_marker("X")))

/datum/bot_scenario/chat/hop_new_id/post_spawn()
	..()
	give_job_id(list(ACCESS_CHANGE_IDS, ACCESS_HEADS, ACCESS_HOP))
	brain.gym_scripted = FALSE //its duties run, as they would at its desk
	visitor.real_name = "Hollis Lostcard"
	visitor.name = visitor.real_name
	var/obj/item/card/id/worn = visitor.get_idcard(FALSE)
	if(worn)
		qdel(worn)
	manifest_entry = new
	manifest_entry.fields["name"] = visitor.real_name
	manifest_entry.fields["rank"] = "Captain"
	GLOB.data_core.general += manifest_entry
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "HOP, I lost my ID, I need a new one. I'm the captain"), 2 SECONDS)

/datum/bot_scenario/chat/hop_new_id/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/card/id/card in range(1, visitor))
		if(card.registered_name != visitor.real_name)
			continue
		if(card.assignment != "Captain" || !(ACCESS_CAPTAIN in card.access))
			fail_reason = "made the card out as [card.assignment], [length(card.access)] accesses"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	for(var/obj/item/card/id/card in visitor.GetAllContents())
		if(card.registered_name == visitor.real_name)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/hop_new_id/on_timeout()
	fail_reason = "no card for them: [length(spoken()) ? "said [jointext(spoken(), " / ")]" : "said nothing"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/chat/hop_new_id/release_run()
	if(manifest_entry)
		GLOB.data_core.general -= manifest_entry
		manifest_entry = null
	..()
