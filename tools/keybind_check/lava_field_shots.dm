// A wide field of smoothed lava with a real client, for how much it repeats and how the bubbles and sparks keep time: a 44 x 34
// pool on the test map, the player on a basalt rock in it, four pictures 0.7 s apart. Logs the bubble and spark kinds on screen.
// Not part of the game: MAP=testbench HARNESS=lava_field_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh lava_field
// LAVA_TAG=before|after names the pictures data/previews/lavafield_<tag>_<n>.png (from data/keycheck_tag, default "after").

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
			lava_field_run(src)

/proc/lava_field_shot(name)
	text2file(name, "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)

/area/bot_gym/lava_field
	name = "Lava Field"
	dynamic_lighting = DYNAMIC_LIGHTING_ENABLED

/proc/lava_field_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	var/tag = fexists("data/keycheck_tag") ? trim(file2text("data/keycheck_tag")) : "after"
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys")

	var/datum/turf_reservation/res = SSmapping.RequestBlockReservation(64, 54)
	var/area/bot_gym/lava_field/A = new
	var/x0 = res.bottom_left_coords[1] + 10
	var/y0 = res.bottom_left_coords[2] + 10
	var/z = res.bottom_left_coords[3]
	for(var/turf/T in block(locate(res.bottom_left_coords[1], res.bottom_left_coords[2], z), locate(res.top_right_coords[1], res.top_right_coords[2], z)))
		var/area/old_area = T.loc
		old_area.contents -= T
		A.contents += T
		T.change_area(old_area, A)
		var/inside = T.x >= x0 && T.x < x0 + 44 && T.y >= y0 && T.y < y0 + 34
		T.ChangeTurf(inside ? /turf/open/lava/smooth : /turf/closed/mineral/volcanic)
	var/turf/middle = locate(x0 + 22, y0 + 17, z)
	// A rock to stand on, off the middle so the view is mostly lava
	var/turf/rock = locate(middle.x - 6, middle.y - 5, z)
	rock.ChangeTurf(/turf/open/floor/plating/asteroid/basalt)
	var/mob/living/carbon/human/H = new(rock)
	H.mind_initialize()
	H.equipOutfit(/datum/outfit/job/miner)
	H.status_flags |= GODMODE
	H.ckey = C.ckey
	sleep(3 SECONDS)
	C.perspective = EYE_PERSPECTIVE
	C.eye = middle
	sleep(4 SECONDS)
	var/bubbles = 0
	var/list/kinds = list()
	for(var/turf/open/lava/smooth/L in range(9, middle))
		for(var/mutable_appearance/MA as anything in L.lava_glow)
			if(findtext(MA.icon_state, "bubble-") == 1)
				bubbles++
				kinds[MA.icon_state] = TRUE
	kc_log("[tag]: lava tiles on screen [length(range(9, middle))], bubbles [bubbles], bubble kinds [length(kinds)], lava effects on [H.hud_used?.lava_effects_on]")
	for(var/n in 1 to 4)
		lava_field_shot("lavafield_[tag]_[n]")
		sleep(7)

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
