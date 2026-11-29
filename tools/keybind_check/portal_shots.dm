// The portals' rims with a real client: a blue and an orange portal (the wormhole projector's pair) linked across a room,
// each showing the other side, in the dark and lit, two moments apart so the rims are seen turning. Not part of the game:
// MAP=testbench HARNESS=portal_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh portal
// Pictures in data/previews/portal_*.png, log in data/keycheck.txt.

GLOBAL_VAR_INIT(keycheck_running, FALSE)

/datum/preferences/save_preferences()
	return FALSE

/datum/preferences/save_character()
	return FALSE

/mob/playsound_local(turf/turf_source, soundin, vol as num, vary, frequency, falloff, channel = 0, pressure_affected = TRUE, sound/S, datum/gas_mixture/source_env)
	return

/client/playtitlemusic(vol = 85)
	return

/world/New()
	. = ..()
	spawn(0)
		while(!SSticker.initialized)
			sleep(5)
		GLOB.master_mode = "extended"
		SSticker.start_immediately = TRUE

/proc/kc_log(text)
	text2file(text, "data/keycheck.txt")

/client/New()
	. = ..()
	if(prefs)
		prefs.toggles &= ~(SOUND_ADMINHELP | SOUND_MIDI | SOUND_AMBIENCE | SOUND_LOBBY | SOUND_INSTRUMENTS | SOUND_SHIP_AMBIENCE | SOUND_PRAYERS | SOUND_ANNOUNCEMENTS)
	if(. && !GLOB.keycheck_running)
		GLOB.keycheck_running = TRUE
		spawn(50)
			portal_shots_run(src)

/proc/portal_shot(name)
	text2file("portal_[name]", "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)

/area/bot_gym/portal_shots
	name = "Portal Shots"
	dynamic_lighting = DYNAMIC_LIGHTING_ENABLED

/// A 11 x 7 room in a block of wall, a table and a crate in it so the portals have something to show; returns its middle
/proc/portal_room(lit)
	var/datum/turf_reservation/res = SSmapping.RequestBlockReservation(31, 27)
	var/area/bot_gym/portal_shots/A = new
	var/x0 = res.bottom_left_coords[1] + 10
	var/y0 = res.bottom_left_coords[2] + 10
	var/z = res.bottom_left_coords[3]
	for(var/turf/T in block(locate(res.bottom_left_coords[1], res.bottom_left_coords[2], z), locate(res.top_right_coords[1], res.top_right_coords[2], z)))
		var/area/old_area = T.loc
		old_area.contents -= T
		A.contents += T
		T.change_area(old_area, A)
		var/inside = T.x >= x0 && T.x < x0 + 11 && T.y >= y0 && T.y < y0 + 7
		T.ChangeTurf(inside ? /turf/open/floor/wood : /turf/closed/wall)
	new /obj/structure/table(locate(x0 + 1, y0 + 4, z))
	new /obj/structure/closet/crate(locate(x0 + 9, y0 + 4, z))
	if(lit)
		for(var/lamp_x in list(x0 + 2, x0 + 8))
			var/obj/machinery/light/lamp = new(locate(lamp_x, y0 + 6, z))
			lamp.setDir(NORTH)
			lamp.update(FALSE)
	return locate(x0 + 5, y0 + 3, z)

/proc/portal_shots_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys")

	var/turf/safe = portal_room(TRUE)
	var/mob/living/carbon/human/H = new(safe)
	H.mind_initialize()
	H.equipOutfit(/datum/outfit/job/scientist)
	H.status_flags |= GODMODE
	H.ckey = C.ckey
	sleep(3 SECONDS)
	for(var/lit in list(FALSE, TRUE))
		var/turf/middle = portal_room(lit)
		C.perspective = EYE_PERSPECTIVE
		C.eye = middle
		// Something different under each, so each window clearly shows the other side
		var/turf/blue_at = locate(middle.x - 3, middle.y, middle.z)
		blue_at.ChangeTurf(/turf/open/floor/carpet)
		new /obj/item/storage/toolbox/emergency(blue_at)
		var/obj/effect/portal/blue = new(blue_at, null, 0, null, FALSE)
		var/obj/effect/portal/orange = new(locate(middle.x + 3, middle.y, middle.z), null, 0, null, FALSE)
		blue.icon_state = "portal"
		orange.icon_state = "portal1"
		blue.link_portal(orange)
		orange.link_portal(blue)
		sleep(1.5 SECONDS)
		kc_log("[lit ? "lit" : "dark"]: blue [blue.icon] [blue.icon_state] glow [length(blue.emissive_glow_shown)], orange [orange.icon] [orange.icon_state] glow [length(orange.emissive_glow_shown)]")
		portal_shot("[lit ? "lit" : "dark"]_1")
		sleep(4)
		portal_shot("[lit ? "lit" : "dark"]_2")
		qdel(blue)
		qdel(orange)
		sleep(1 SECONDS)

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
