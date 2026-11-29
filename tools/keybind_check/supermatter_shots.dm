// The supermatter's looks with a real client: at rest, running, hot, damaged and delaminating, each first with the old look
// (its effect parts taken off) and then with them, in a dark room and lit. Its processing is stopped so the shot shows the state
// set. Not part of the game:
// MAP=testbench HARNESS=supermatter_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh supermatter
// Pictures in data/previews/sm_*.png, log in data/keycheck.txt.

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
			sm_shots_run(src)

/proc/sm_shot(name)
	text2file("sm_[name]", "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)

/area/bot_gym/sm_shots
	name = "Supermatter Shots"
	dynamic_lighting = DYNAMIC_LIGHTING_ENABLED

/proc/sm_room(lit)
	var/datum/turf_reservation/res = SSmapping.RequestBlockReservation(35, 31)
	var/area/bot_gym/sm_shots/A = new
	var/x0 = res.bottom_left_coords[1] + 10
	var/y0 = res.bottom_left_coords[2] + 10
	var/z = res.bottom_left_coords[3]
	for(var/turf/T in block(locate(res.bottom_left_coords[1], res.bottom_left_coords[2], z), locate(res.top_right_coords[1], res.top_right_coords[2], z)))
		var/area/old_area = T.loc
		old_area.contents -= T
		A.contents += T
		T.change_area(old_area, A)
		var/inside = T.x >= x0 && T.x < x0 + 15 && T.y >= y0 && T.y < y0 + 11
		T.ChangeTurf(inside ? /turf/open/floor/engine : /turf/closed/wall/r_wall)
	if(lit)
		for(var/lamp_x in list(x0 + 2, x0 + 7, x0 + 12))
			var/obj/machinery/light/lamp = new(locate(lamp_x, y0 + 10, z))
			lamp.setDir(NORTH)
			lamp.update(FALSE)
	return locate(x0 + 7, y0 + 5, z)

/proc/sm_shots_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys")

	var/turf/safe = sm_room(TRUE)
	var/mob/living/carbon/human/H = new(locate(safe.x - 6, safe.y - 4, safe.z))
	H.mind_initialize()
	H.equipOutfit(/datum/outfit/job/assistant)
	H.status_flags |= GODMODE
	H.ckey = C.ckey
	sleep(3 SECONDS)
	// name, power, damage share
	var/list/states = list(list("rest", 0, 0), list("running", 1500, 0), list("hot", 5200, 0.1), list("damaged", 2000, 0.6), list("delaminating", 6500, 0.92))
	for(var/lit in list(FALSE, TRUE))
		var/turf/middle = sm_room(lit)
		C.perspective = EYE_PERSPECTIVE
		C.eye = middle
		var/obj/machinery/power/supermatter_crystal/S = new(middle)
		SSair.stop_processing_machine(S)
		for(var/list/state in states)
			S.power = state[2]
			S.damage = state[3] * S.explosion_point
			S.sm_update_looks(TRUE)
			for(var/look in list(FALSE, TRUE))
				if(look)
					for(var/name in S.sm_parts)
						S.vis_contents |= S.sm_parts[name]
				else
					S.vis_contents.Cut()
				sleep(look ? 3 SECONDS : 1 SECONDS)
				kc_log("[state[1]] [lit ? "lit" : "dark"] [look ? "new" : "old"]: power [S.power], damage [S.damage], key [S.sm_look_key], lens on [H.hud_used?.black_hole_lens_on]")
				sm_shot("[state[1]]_[lit ? "lit" : "dark"]_[look ? "after" : "before"]")
		qdel(S)
		sleep(1 SECONDS)

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
