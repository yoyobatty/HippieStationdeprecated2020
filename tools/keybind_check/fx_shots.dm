// fxgraph's exported effects in game, with a real client (tools/fxgraph): a room for each effect, laid out as its preview's shape,
// in the dark and lit, and a second shot a moment later to see it move. Needs the effects exported into the checkout first
// (python -m fxgraph export ... --dme). Not part of the game:
// MAP=testbench HARNESS=fx_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh fx
// Pictures in data/previews/fx_*.png, log in data/keycheck.txt.

GLOBAL_VAR_INIT(keycheck_running, FALSE)
GLOBAL_LIST_INIT(fx_shot_effects, list(
	"plasma_pool" = list(/turf/open/fx/plasma_pool, "pool"),
	"hologram_floor" = list(/turf/open/fx/hologram_floor, "pool"),
	"toxic_sludge" = list(/turf/open/fx/toxic_sludge, "river"),
	"void_floor" = list(/turf/open/fx/void_floor, "room"),
	// Not fxgraph's: the ported lava (its flows got the same fix) and pool water (its hidden planes moved to make room)
	"lava" = list(/turf/open/lava/smooth/airless, "pool"),
	"pool_water" = list(/turf/open/pool, "pool"),
))
GLOBAL_LIST_INIT(fx_shot_shapes, list(
	"pool" = list(
		"...............",
		"...............",
		"....######.....",
		"...#########...",
		"..###########..",
		"..###########..",
		"..##########...",
		"...#######.....",
		"....####.......",
		"...............",
		"..............."),
	"river" = list(
		"......####.....",
		".....####......",
		"....####.......",
		"....####.......",
		".....####......",
		"......####.....",
		".......####....",
		".......####....",
		"......####.....",
		".....####......",
		".....####......"),
	"room" = list(
		"...............",
		".#############.",
		".#############.",
		".#############.",
		".#############.",
		".#############.",
		".#############.",
		".#############.",
		".#############.",
		".#############.",
		"..............."),
))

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
			fx_shots_run(src)

/proc/fx_shot(name)
	text2file("fx_[name]", "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)

/area/bot_gym/fx_shots
	name = "FX Shots"
	dynamic_lighting = DYNAMIC_LIGHTING_ENABLED

/proc/fx_shots_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys")

	var/mob/living/carbon/human/H
	for(var/name in GLOB.fx_shot_effects)
		var/list/info = GLOB.fx_shot_effects[name]
		var/list/rows = GLOB.fx_shot_shapes[info[2]]
		var/datum/turf_reservation/res = SSmapping.RequestBlockReservation(35, 31)
		var/area/bot_gym/fx_shots/A = new
		var/x0 = res.bottom_left_coords[1] + 10
		var/y0 = res.bottom_left_coords[2] + 10
		var/z = res.bottom_left_coords[3]
		for(var/turf/T in block(locate(res.bottom_left_coords[1], res.bottom_left_coords[2], z), locate(res.top_right_coords[1], res.top_right_coords[2], z)))
			var/area/old_area = T.loc
			old_area.contents -= T
			A.contents += T
			T.change_area(old_area, A)
			var/inside = T.x >= x0 && T.x < x0 + 15 && T.y >= y0 && T.y < y0 + 11
			T.ChangeTurf(inside ? /turf/open/floor/plasteel/dark : /turf/closed/wall)
		var/tiles = 0
		for(var/row in 1 to length(rows))
			var/line = rows[row]
			for(var/col in 1 to length(line))
				if(copytext(line, col, col + 1) == "#")
					var/turf/T = locate(x0 + col - 1, y0 + 11 - row, z)
					T.ChangeTurf(info[1])
					tiles++
		if(!H)
			H = new(locate(x0 + 7, y0, z))
			H.mind_initialize()
			H.equipOutfit(/datum/outfit/job/assistant)
			H.status_flags |= GODMODE
			H.ckey = C.ckey
		H.forceMove(locate(x0, y0, z))
		C.perspective = EYE_PERSPECTIVE
		C.eye = locate(x0 + 7, y0 + 5, z)
		sleep(5 SECONDS)
		var/datum/hud/hud = H.hud_used
		var/on_var = "fx_[name]_on"
		kc_log("[name]: [tiles] tiles of [info[1]], effect on screen [(on_var in hud.vars) ? hud.vars[on_var] : "n/a"], planes on screen [fx_planes_shown(C, name)]")
		fx_shot("[name]_1_dark")
		sleep(7)
		fx_shot("[name]_2_dark_b")
		for(var/lamp_x in list(x0 + 2, x0 + 7, x0 + 12))
			var/obj/machinery/light/lamp = new(locate(lamp_x, y0 + 10, z))
			lamp.setDir(NORTH)
			lamp.update(FALSE)
		sleep(4 SECONDS)
		fx_shot("[name]_3_lit")

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)

/proc/fx_planes_shown(client/C, name)
	. = 0
	for(var/obj/screen/plane_master/P in C.screen)
		if(P.fx_graph == name)
			.++
