// The flames' colours with a real client: three rooms side by side burning plasma (the look fires had already), tritium (green)
// and plasma lit at 40000 K (searing, blue-white). Logs each room's fires: sizes, heat stage, fuel. Not part of the game:
// MAP=testbench HARNESS=fire_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh fire
// Pictures in data/previews/fire_*.png, log in data/keycheck.txt.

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
			fire_shots_run(src)

/proc/fire_shot(name)
	text2file("fire_[name]", "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)

/area/bot_gym/fire_shots
	name = "Fire Shots"
	dynamic_lighting = DYNAMIC_LIGHTING_ENABLED

/// Fills a block with wall and cuts rooms of 5 x 5 floor into it, side by side with a wall between; returns their middles
/proc/fire_rooms(count)
	var/datum/turf_reservation/res = SSmapping.RequestBlockReservation(6 * count + 25, 31)
	var/area/bot_gym/fire_shots/A = new
	var/x0 = res.bottom_left_coords[1] + 12
	var/y0 = res.bottom_left_coords[2] + 13
	var/z = res.bottom_left_coords[3]
	for(var/turf/T in block(locate(res.bottom_left_coords[1], res.bottom_left_coords[2], z), locate(res.top_right_coords[1], res.top_right_coords[2], z)))
		var/area/old_area = T.loc
		old_area.contents -= T
		A.contents += T
		T.change_area(old_area, A)
		var/room = round((T.x - x0) / 6)
		var/inside = T.x >= x0 && room < count && (T.x - x0) % 6 < 5 && T.y >= y0 && T.y < y0 + 5
		T.ChangeTurf(inside ? /turf/open/floor/plasteel : /turf/closed/wall)
	. = list()
	for(var/i in 0 to count - 1)
		. += locate(x0 + 6 * i + 2, y0 + 2, z)

/proc/fire_stats(label, turf/middle)
	var/list/sizes = list(0, 0, 0)
	var/list/hots = list(0, 0, 0)
	var/trit = 0
	var/n = 0
	var/heat = 0
	for(var/turf/T in range(3, middle))
		var/obj/effect/hotspot/H = locate() in T
		if(!H || !H.flames_merged)
			continue
		n++
		heat += H.temperature
		sizes[H.flame_size]++
		hots[H.flame_hot + 1]++
		if(H.flame_gas == "trit")
			trit++
	kc_log("[label]: [n] fires, small/middling/big [sizes[1]]/[sizes[2]]/[sizes[3]], heat 0/1/2 [hots[1]]/[hots[2]]/[hots[3]], tritium [trit], fire K [n ? round(heat / n) : 0], air K [round(middle.return_air().temperature)], air [(middle.return_air().moles[/datum/gas/plasma] || 0)] plasma [(middle.return_air().moles[/datum/gas/tritium] || 0)] tritium [(middle.return_air().moles[/datum/gas/oxygen] || 0)] oxygen")

/proc/fire_shots_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys")

	var/list/rooms = fire_rooms(3)
	var/turf/plasma = rooms[1]
	var/turf/trit = rooms[2]
	var/turf/searing = rooms[3]
	var/mob/living/carbon/human/H = new(locate(trit.x, trit.y - 2, trit.z))
	H.mind_initialize()
	H.equipOutfit(/datum/outfit/job/atmos)
	H.status_flags |= GODMODE
	H.ckey = C.ckey
	sleep(3 SECONDS)
	C.perspective = EYE_PERSPECTIVE
	C.eye = locate(trit.x, trit.y + 1, trit.z)
	for(var/turf/open/T in range(2, plasma))
		T.atmos_spawn_air("plasma=15;oxygen=60;TEMP=293")
	for(var/turf/open/T in range(2, trit))
		T.atmos_spawn_air("tritium=10;oxygen=80;TEMP=600")
	for(var/turf/open/T in range(2, searing))
		T.atmos_spawn_air("plasma=15;oxygen=60;TEMP=40000")
	plasma.hotspot_expose(1500, CELL_VOLUME)
	trit.hotspot_expose(1500, CELL_VOLUME)
	searing.hotspot_expose(40000, CELL_VOLUME)
	sleep(1 SECONDS)
	fire_stats("tritium after 1 s", trit)
	for(var/round in 1 to 3)
		sleep(4 SECONDS)
		fire_stats("plasma [round]", plasma)
		fire_stats("tritium [round]", trit)
		fire_stats("searing [round]", searing)
		for(var/i in 1 to 3)
			var/turf/middle = rooms[i]
			C.eye = locate(middle.x, middle.y + 1, middle.z)
			sleep(1.5 SECONDS)
			fire_shot("[list("plasma", "tritium", "searing")[i]]_[round]")

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
