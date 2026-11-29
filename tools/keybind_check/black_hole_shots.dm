// The singularity's black hole look with a real client: stages 1, 3, 5 and 6 in a furnished room, each first in the old look
// (black_hole_look off) and then as the black hole, the world round it bending. The player watches from a safe room through
// the camera eye. Not part of the game:
// MAP=testbench HARNESS=black_hole_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh black_hole
// Pictures in data/previews/bh_*.png, log in data/keycheck.txt.

GLOBAL_VAR_INIT(keycheck_running, FALSE)

/datum/preferences/save_preferences()
	return FALSE

/datum/preferences/save_character()
	return FALSE

// Quiet: a test game makes no sound, and the round starts before the client is in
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
			bh_shots_run(src)

/proc/bh_shot(name)
	text2file("bh_[name]", "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)

/area/bot_gym/bh_shots
	name = "Black Hole Shots"
	dynamic_lighting = DYNAMIC_LIGHTING_ENABLED

/// A 27 x 21 room of floor with a grid of furniture, lit; returns its middle
/proc/bh_room()
	var/datum/turf_reservation/res = SSmapping.RequestBlockReservation(47, 41)
	var/area/bot_gym/bh_shots/A = new
	var/x0 = res.bottom_left_coords[1] + 10
	var/y0 = res.bottom_left_coords[2] + 10
	var/z = res.bottom_left_coords[3]
	for(var/turf/T in block(locate(res.bottom_left_coords[1], res.bottom_left_coords[2], z), locate(res.top_right_coords[1], res.top_right_coords[2], z)))
		var/area/old_area = T.loc
		old_area.contents -= T
		A.contents += T
		T.change_area(old_area, A)
		var/inside = T.x >= x0 && T.x < x0 + 27 && T.y >= y0 && T.y < y0 + 21
		T.ChangeTurf(inside ? /turf/open/floor/plasteel : /turf/closed/wall/r_wall)
	for(var/x in x0 + 1 to x0 + 25 step 3)
		for(var/y in y0 + 1 to y0 + 19 step 3)
			new /obj/structure/table(locate(x, y, z))
	for(var/lamp_x in x0 + 2 to x0 + 24 step 5)
		var/obj/machinery/light/lamp = new(locate(lamp_x, y0 + 20, z))
		lamp.setDir(NORTH)
		lamp.update(FALSE)
	return locate(x0 + 13, y0 + 10, z)

/proc/bh_shots_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys")

	// The player stands in a room of their own, far from any hole
	var/turf/safe = bh_room()
	var/mob/living/carbon/human/H = new(safe)
	H.mind_initialize()
	H.equipOutfit(/datum/outfit/job/assistant)
	H.status_flags |= GODMODE
	H.ckey = C.ckey
	sleep(3 SECONDS)
	var/list/stages = list(list(1, 100, FALSE), list(3, 700, FALSE), list(5, 2500, FALSE), list(6, 3500, TRUE))
	for(var/list/stage in stages)
		for(var/look in list(FALSE, TRUE))
			var/turf/middle = bh_room()
			C.perspective = EYE_PERSPECTIVE
			C.eye = middle
			var/obj/singularity/S = new(middle, stage[2])
			S.move_self = FALSE
			S.dissipate = 0
			S.consumedSupermatter = stage[3]
			S.black_hole_look = look
			S.energy = stage[2]
			S.check_energy()
			if(!look) // its own Initialize dressed it before the switch: put the stock look back
				S.icon = initial(S.icon)
				S.plane = initial(S.plane)
				S.transform = null
				S.cut_overlays()
				S.expand(S.current_size)
			sleep(3 SECONDS)
			var/datum/hud/hud = H.hud_used
			kc_log("stage [stage[1]] [look ? "black hole" : "old look"]: size [S.current_size], icon [S.icon] [S.icon_state], plane [S.plane], lens on [hud?.black_hole_lens_on]")
			bh_shot("s[stage[1]]_[look ? "after" : "before"]")
			if(look && stage[1] == 5)
				sleep(5)
				bh_shot("s5_after_b")
			qdel(S)
			sleep(1 SECONDS)

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
