// Bot Gym scenarios for the crew against a blob (goals/blob.dm).
//
// Layout letters used here: e a spare emitter, standing loose as it does in Secure Storage; p a P.A.C.M.A.N. running on the cable,
// for power; n a P.A.C.M.A.N. standing loose with no fuel in it; Q a crate with 30 sheets of plasma in it, as in engineering; k a blob
// core (an overmind nobody drives, so it only grows round its core); b a plain bit of blob belonging to it.

/datum/bot_scenario/blob_emitter
	job = "Station Engineer"
	time_limit = 240 SECONDS
	max_goal_attempts = 30 //a second apart: the generator's power is on the cable a few seconds in
	var/obj/structure/blob/core/core

/datum/bot_scenario/blob_emitter/setup()
	for(var/turf/T in markers["p"])
		var/obj/structure/cable/C = new(T)
		propagate_network(C, new /datum/powernet()) //cable laid at runtime is on no circuit until something makes it one
		var/obj/machinery/power/port_gen/pacman/P = new(T)
		P.anchored = TRUE
		P.connect_to_network()
		P.sheets = 50
		P.TogglePower()
		place("p", P)
	for(var/turf/T in markers["e"])
		place("e", new /obj/machinery/power/emitter(T))
	for(var/turf/T in markers["n"])
		place("n", new /obj/machinery/power/port_gen/pacman(T))
	for(var/turf/T in markers["Q"])
		var/obj/structure/closet/crate/C = new(T)
		new /obj/item/stack/sheet/mineral/plasma(C, 30)
		place("Q", C)
	var/turf/core_at = first_marker("k")
	if(!core_at)
		return
	// The core made here by hand, and kept here: an overmind started anywhere off the station takes itself there, and a core is
	// station-loving like the nuke disk, back to the station the moment it's off it. The first tries at this put a blob on the station
	// for every run.
	var/mob/camera/blob/overmind = new(core_at, 0)
	overmind.hud_used = new overmind.hud_type(overmind) //the core writes its health on it every pulse: a player's comes with their client
	core = new(core_at, overmind, 1)
	overmind.blob_core = core //it can pulse before the rest of this is done
	qdel(core.GetComponent(/datum/component/stationloving))
	core.forceMove(core_at)
	core.overmind = overmind
	overmind.placed = TRUE
	overmind.blobs_legit |= core
	core.update_icon()
	for(var/turf/T in markers["b"])
		new /obj/structure/blob/normal(T, overmind)

/datum/bot_scenario/blob_emitter/post_spawn()
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP, ACCESS_MAINT_TUNNELS))

/datum/bot_scenario/blob_emitter/make_goal()
	if(goal_attempts % 5 == 1) //what the engineer has to go on, while it waits
		var/obj/machinery/power/port_gen/pacman/P = first_placed("p")
		log_line("generator [P?.active ? "running" : "off"], [P?.powernet ? "[P.powernet.avail] W on its cable" : "no cable"]; blob [length(core?.overmind?.blobs_legit)] tiles, core at [bot_coord(get_turf(core))]")
	return new /datum/bot_goal/blob_emitter()

/// The blob gone with the run: its overmind keeps the shuttle from being called for as long as it's about.
/datum/bot_scenario/blob_emitter/release_run()
	var/mob/camera/blob/overmind = core?.overmind
	if(overmind)
		for(var/obj/structure/blob/B as anything in overmind.blobs_legit.Copy())
			if(istype(B))
				qdel(B)
		qdel(overmind)
	if(!QDELETED(core))
		qdel(core)
	return ..()

/// An emitter that's on and welded down, facing the blob along a clear line.
/datum/bot_scenario/blob_emitter/proc/emitter_on_the_blob()
	for(var/obj/machinery/power/emitter/E in placed["e"])
		if(!QDELETED(E) && E.active && E.state == 2 && bot_emitter_line_worth(get_turf(E), E.dir))
			return E
	return null

/datum/bot_scenario/blob_emitter/sets_one_up
	name = "engineer sets an emitter up on the blob"
	desc = "A spare emitter, a toolbox, a cable run powered by a P.A.C.M.A.N. and a blob down the far end. The engineer drags the emitter well back from the blob onto the cable, turns it to face the blob, wrenches it down, welds it and switches it on, then stands by it out of its line."
	layout = list(
		"##############################",
		"#B.T.e.......................#",
		"#p=================......bbk.#",
		"#............................#",
		"##############################")

/datum/bot_scenario/blob_emitter/sets_one_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/power/emitter/E = emitter_on_the_blob()
	if(!E)
		return BOT_GYM_PENDING
	if(bot_in_emitter_fire(get_turf(bot)))
		fail_reason = "it stood in front of its own emitter"
		return BOT_GYM_FAIL
	var/obj/structure/blob/near = locate() in orange(2, get_turf(E)) //where the engineer would be dragging it back again
	if(near)
		fail_reason = "the emitter is set down [get_dist(E, near)] tiles from the blob"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blob_emitter/round_the_corner
	name = "engineer hauls an emitter round a corner to the blob"
	desc = "The same, with the emitter in a side room off the corridor, the way Secure Storage is. The engineer pulls it out through the door and along to the cable, turning in the corridor without the emitter it's pulling getting in its way."
	layout = list(
		"##############################",
		"#....e#......................#",
		"#.T...D......................#",
		"#######p=================.bbk#",
		"#B...........................#",
		"##############################")

/datum/bot_scenario/blob_emitter/waits_in_the_doorway
	name = "engineer hauling an emitter waits for somebody stood in the doorway"
	desc = "The emitter is in a side room off a corridor one tile wide. Once the engineer has hold of it, somebody comes and stands just outside the door, the way a player stops there to talk. Walking into them swaps places and leaves the emitter behind, as nothing dragged can come on to a tile with somebody on it. The engineer says it's coming through and waits; fifteen seconds on they step out of the way, and the emitter goes on to the blob."
	layout = list(
		"##############################",
		"#B...e####...................#",
		"#.T...Dh.....................#",
		"#######p=================.bbk#",
		"#............................#",
		"##############################")
	var/mob/living/carbon/human/in_the_way
	/// when the engineer first had hold of the emitter
	var/hauling_at
	var/swapped = 0

/datum/bot_scenario/blob_emitter/waits_in_the_doorway/setup()
	. = ..()
	in_the_way = stand_in(first_marker("h"), "Glenn Asker")
	RegisterSignal(in_the_way, COMSIG_MOVABLE_MOVED, PROC_REF(moved_while_waiting))

/// Moved by the engineer: swapped places with it. Not on the way over to the emitter, empty-handed: only with it in tow.
/datum/bot_scenario/blob_emitter/waits_in_the_doorway/proc/moved_while_waiting()
	SIGNAL_HANDLER
	if(bot?.pulling)
		swapped++

/datum/bot_scenario/blob_emitter/waits_in_the_doorway/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(swapped)
		fail_reason = "walked into Glenn Asker outside the door and swapped places with him"
		return BOT_GYM_FAIL
	var/obj/machinery/power/emitter/E = first_placed("e")
	if(!hauling_at && E && bot.pulling == E)
		hauling_at = world.time
	else if(hauling_at && world.time - hauling_at > 15 SECONDS && !QDELETED(in_the_way) && get_turf(in_the_way) == first_marker("h"))
		UnregisterSignal(in_the_way, COMSIG_MOVABLE_MOVED)
		var/turf/h = first_marker("h")
		in_the_way.forceMove(locate(h.x + 3, h.y, h.z))
		log_line("Glenn Asker steps out of the way")
	if(!emitter_on_the_blob())
		return BOT_GYM_PENDING
	if(!bot_transcript_said("waiting for them to move"))
		fail_reason = "the emitter got there, but it never waited on Glenn Asker"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blob_emitter/waits_in_the_doorway/release_run()
	if(!QDELETED(in_the_way))
		UnregisterSignal(in_the_way, COMSIG_MOVABLE_MOVED)
		qdel(in_the_way)
	return ..()

/datum/bot_scenario/blob_emitter/turns_it_to_face
	name = "engineer turns an emitter to face the blob"
	desc = "The cable runs along under the blob, so the emitter is dragged along it and comes to the spot facing the way it was dragged, side on to the blob. The engineer alt-clicks it round a quarter at a time until it faces the blob, then wrenches, welds and switches it on."
	layout = list(
		"#####################",
		"#.........bbk.......#",
		"#...................#",
		"#...................#",
		"#...................#",
		"#...................#",
		"#...................#",
		"#...................#",
		"#p==================#",
		"#B.T.e..............#",
		"#####################")

/datum/bot_scenario/blob_emitter/turns_it_to_face/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/power/emitter/E = emitter_on_the_blob()
	if(!E)
		return BOT_GYM_PENDING
	if(E.dir != NORTH)
		fail_reason = "switched on facing [dir2text(E.dir)]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/blob_emitter/round_the_corner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return emitter_on_the_blob() ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/blob_emitter/brings_a_generator
	name = "engineer powers an emitter with a generator"
	desc = "No live cable in reach of the blob: the station's cable along the bottom is dead, the way it is once the blob has had the SMES. The engineer drags the emitter to a spot well back from the blob anyway, takes the floor tiles up there and on the tile beside it and lays cable on both, sets the emitter up, then takes ten sheets of plasma out of the crate, putting the rest back, and brings the P.A.C.M.A.N. over on to the other tile, wrenched down, fuelled and started."
	time_limit = 400 SECONDS
	layout = list(
		"##############################",
		"#B..e.....................bbk#",
		"#n...........................#",
		"#Q...........................#",
		"#=========================bb.#",
		"##############################")

/datum/bot_scenario/blob_emitter/brings_a_generator/setup()
	. = ..()
	var/obj/structure/cable/C = first_placed("=")
	if(C && !C.powernet)
		propagate_network(C, new /datum/powernet()) //the station's cable, dead

/datum/bot_scenario/blob_emitter/brings_a_generator/post_spawn()
	. = ..()
	bot.equip_to_slot_or_del(new /obj/item/storage/belt/utility/full/engi(bot), ITEM_SLOT_BELT) //an engineer's own: the crowbar and the cable are on it

/datum/bot_scenario/blob_emitter/brings_a_generator/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/power/emitter/E = first_placed("e")
	var/obj/machinery/power/port_gen/pacman/P = first_placed("n")
	if(QDELETED(E) || QDELETED(P) || E.state != 2 || !E.active || !E.powered || !P.active)
		return BOT_GYM_PENDING
	if(P.powernet != E.powernet || length(E.powernet.cables) > 2)
		fail_reason = "the emitter's running off [length(E.powernet.cables)] cables, not its own two with the generator"
		return BOT_GYM_FAIL
	var/obj/structure/closet/crate/C = first_placed("Q")
	var/turf/at = get_turf(C)
	var/left = 0
	for(var/obj/item/stack/sheet/mineral/plasma/S in C.contents + at.contents)
		left += S.amount
	if(left < 20)
		fail_reason = "[left] sheets of plasma left at the crate"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
