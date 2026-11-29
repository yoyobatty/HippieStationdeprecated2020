// Paradise ports of 2026-11-29 with a real client: pool water (calm with a swimmer, the wave machine on strong, drained) and a
// lava pool on basalt (in the dark from across the room, a second later to see it flow, standing by it, lit by lamps). The same
// harness builds against the code before the port, for before and after pictures. Not part of the game:
// MAP=testbench HARNESS=port_shots_1129.dm SENDER=shot.ps1 tools/keybind_check/run.sh port1129
// (with CHECKOUT=<a copy of the old code> for the before pictures; the names say which). Pictures in data/previews/port1129_*.png.

GLOBAL_VAR_INIT(keycheck_running, FALSE)

/datum/preferences/save_preferences()
	return FALSE

/datum/preferences/save_character()
	return FALSE

/proc/kc_log(text)
	text2file(text, "data/keycheck.txt")

// Quiet: a test game makes no sound. The round starts before the client is in, so it doesn't get the round start's welcome
// (sent to the world with no preference to stop it)
/mob/playsound_local(turf/turf_source, soundin, vol as num, vary, frequency, falloff, channel = 0, pressure_affected = TRUE, sound/S, datum/gas_mixture/source_env)
	return

/client/playtitlemusic(vol = 85)
	return

/world/New()
	. = ..()
	spawn(0)
		// Set before the ticker is up, start_immediately and master_mode are overwritten by its init
		while(!SSticker.initialized)
			sleep(5)
		GLOB.master_mode = "extended"
		SSticker.start_immediately = TRUE

/client/New()
	. = ..()
	if(prefs)
		prefs.toggles &= ~(SOUND_ADMINHELP | SOUND_MIDI | SOUND_AMBIENCE | SOUND_LOBBY | SOUND_INSTRUMENTS | SOUND_SHIP_AMBIENCE | SOUND_PRAYERS | SOUND_ANNOUNCEMENTS)
	if(. && !GLOB.keycheck_running)
		GLOB.keycheck_running = TRUE
		spawn(50)
			port_shots_1129_run(src)

/// Shot names start with "before" or "after": whether this build has the port's lava planes
/proc/port1129_shot(name)
	var/prefix = text2path("/obj/screen/plane_master/lava_molten") ? "after" : "before"
	text2file("port1129_[prefix]_[name]", "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)

/proc/port1129_look(client/C, turf/T)
	C.perspective = EYE_PERSPECTIVE
	C.eye = T

/// A var by name, or "n/a" in a build that hasn't got it
/proc/port1129_var(datum/D, name)
	if(!D || !(name in D.vars))
		return "n/a"
	return D.vars[name]

/area/bot_gym/port_shots_1129
	name = "Port Shots 11-29"
	dynamic_lighting = DYNAMIC_LIGHTING_ENABLED

/// A room in a reserved block: `floor` inside, walls round it. Returns the room's bottom left floor tile
/proc/port1129_room(width, height, floor)
	var/datum/turf_reservation/res = SSmapping.RequestBlockReservation(width + 20, height + 20)
	var/area/bot_gym/port_shots_1129/A = new
	var/x0 = res.bottom_left_coords[1] + 10
	var/y0 = res.bottom_left_coords[2] + 10
	var/z = res.bottom_left_coords[3]
	for(var/turf/T in block(locate(res.bottom_left_coords[1], res.bottom_left_coords[2], z), locate(res.top_right_coords[1], res.top_right_coords[2], z)))
		var/area/old_area = T.loc
		old_area.contents -= T
		A.contents += T
		T.change_area(old_area, A)
		var/inside = T.x >= x0 && T.x < x0 + width && T.y >= y0 && T.y < y0 + height
		T.ChangeTurf(inside ? floor : /turf/closed/wall)
	return locate(x0, y0, z)

/proc/port_shots_1129_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	GLOB.master_mode = "extended"
	SSticker.start_immediately = TRUE
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys") //starts shot.ps1

	// ---- Pool water: a pool room with three lamps, as the 11-27 shots had it
	var/turf/corner = port1129_room(13, 9, /turf/open/floor/plasteel/white)
	var/x0 = corner.x
	var/y0 = corner.y
	var/z = corner.z
	for(var/lamp_x in list(x0 + 2, x0 + 6, x0 + 10))
		var/obj/machinery/light/lamp = new(locate(lamp_x, y0 + 8, z))
		lamp.setDir(NORTH)
		lamp.update(FALSE)
	for(var/turf/T in block(locate(x0 + 3, y0 + 2, z), locate(x0 + 9, y0 + 5, z)))
		T.ChangeTurf(/turf/open/pool)
	sleep(2 SECONDS)
	var/turf/open/pool/middle = locate(x0 + 6, y0 + 3, z)
	kc_log("pool: [middle.type] edge [middle.icon_state], caustics [json_encode(port1129_var(middle, "pool_caustics"))]")

	var/mob/living/carbon/human/H = new(locate(x0 + 6, y0 + 1, z))
	H.mind_initialize()
	H.equipOutfit(/datum/outfit/job/assistant)
	H.status_flags |= GODMODE
	H.ckey = C.ckey
	sleep(3 SECONDS)
	port1129_look(C, locate(x0 + 6, y0 + 4, z))
	kc_log("water effects on: [port1129_var(H.hud_used, "water_effects_on")], pool look sources: [length(port1129_var(H.hud_used, "pool_look_sources"))]")
	var/mob/living/carbon/human/swimmer = new(locate(x0 + 2, y0 + 4, z))
	swimmer.equipOutfit(/datum/outfit/job/assistant)
	swimmer.status_flags |= GODMODE
	swimmer.forceMove(locate(x0 + 5, y0 + 4, z))
	sleep(4 SECONDS)
	port1129_shot("pool_1_calm")
	sleep(7)
	port1129_shot("pool_2_calm_b")
	middle.waves?.set_machine(POOL_WAVES_STRONG)
	sleep(4 SECONDS)
	port1129_shot("pool_3_waves_strong")
	middle.waves?.set_machine(POOL_WAVES_OFF)
	for(var/turf/open/pool/T in block(locate(x0 + 3, y0 + 2, z), locate(x0 + 9, y0 + 5, z)))
		T.filled = FALSE
		T.update_icon()
	sleep(2 SECONDS)
	port1129_shot("pool_4_drained")

	// ---- Lava: a pool on basalt, no lamps
	corner = port1129_room(19, 13, /turf/open/floor/plating/asteroid/basalt)
	x0 = corner.x
	y0 = corner.y
	z = corner.z
	var/turf/centre = locate(x0 + 9, y0 + 6, z)
	var/lava_tiles = 0
	for(var/turf/T in block(locate(x0 + 2, y0 + 2, z), locate(x0 + 16, y0 + 10, z)))
		// A rough round pool with a bay and a spit of rock in it
		var/dx = (T.x - centre.x) / 6.5
		var/dy = (T.y - centre.y) / 4.2
		if(dx * dx + dy * dy > 1 + 0.12 * sin(T.x * 50 + T.y * 30))
			continue
		if(T.x == centre.x + 1 && T.y >= centre.y + 1)
			continue
		T.ChangeTurf(/turf/open/lava/smooth/airless)
		lava_tiles++
	sleep(4 SECONDS)
	var/turf/open/lava/smooth/sample = centre
	kc_log("lava: [lava_tiles] tiles, sample [sample.type] [sample.icon_state] plane [sample.plane] light [sample.light_range]/[sample.light_power] [sample.light_color]")
	H.forceMove(locate(x0 + 9, y0, z))
	port1129_look(C, centre)
	sleep(4 SECONDS)
	kc_log("lava effects on: [port1129_var(H.hud_used, "lava_effects_on")], heat haze on: [port1129_var(H.hud_used, "heat_haze_on")], heat screen: [!!H.screens["lava_heat"]]")
	port1129_shot("lava_1_dark")
	sleep(10)
	port1129_shot("lava_2_dark_b")
	// Standing by it: the heat at the screen's edges
	H.forceMove(locate(centre.x - 7, centre.y, z))
	sleep(3 SECONDS)
	port1129_look(C, locate(centre.x - 4, centre.y, z))
	sleep(2 SECONDS)
	kc_log("by the lava: heat screen [!!H.screens["lava_heat"]]")
	port1129_shot("lava_3_by_lava")
	// Lit
	for(var/lamp_x in list(x0 + 3, x0 + 9, x0 + 15))
		var/obj/machinery/light/lamp = new(locate(lamp_x, y0 + 12, z))
		lamp.setDir(NORTH)
		lamp.update(FALSE)
	H.forceMove(locate(x0 + 9, y0, z))
	port1129_look(C, centre)
	sleep(4 SECONDS)
	port1129_shot("lava_4_lit")

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
