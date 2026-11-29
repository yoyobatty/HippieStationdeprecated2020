// Pictures of glow oddities with a real client, in the dark and lit, from one boot (the 2026-11-29 glow audit).
// Not part of the game: HARNESS=glow_audit_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh glowaudit
// Pictures in data/previews/glowaudit_*.png, notes in data/keycheck_glowaudit.txt (about 3 minutes, Hippie map).
//
// Strip "smes": ten SMES units on a hallway floor. Top row stopped and empty (charge 0, not outputting, trying to charge: the red
// and blinking yellow lamps), bottom row running (green, yellow, charge bar 3). Each column glows another way (GA_SMES_VARIANTS);
// column 1 is the game's own hook, so the same strip pictures the fix once it's in.
// Strip "lamps": other small lamps the audit looked at (fire alarm, air alarm on alert, cell charger, hydroponics tray), as the
// game draws them. Then the station's own SMES room as the game draws it.
// Each picture is taken twice a moment apart ("_a", "_b"): the stopped SMES's yellow lamp blinks.

GLOBAL_VAR_INIT(keycheck_running, FALSE)

/datum/preferences/save_preferences()
	return FALSE

/datum/preferences/save_character()
	return FALSE

/proc/kc_log(text)
	text2file(text, "data/keycheck.txt")

/client/New()
	. = ..()
	if(. && !GLOB.keycheck_running)
		GLOB.keycheck_running = TRUE
		spawn(50)
			ga_run(src)

/proc/ga_shot(name)
	text2file(name, "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)
	sleep(2)

/// Columns of the SMES strip: name, glow the lamps' cores (their "_glow" masks) or the whole lamp states, alpha, with bloom.
/// "hook" is whatever the game's own update_icon() does.
GLOBAL_LIST_INIT(ga_smes_variants, list(
	list("hook"),
	list("states_255", FALSE, 255, TRUE),
	list("cores_140", TRUE, 140, TRUE),
	list("cores_255", TRUE, 255, TRUE),
	list("cores_255_nobloom", TRUE, 255, FALSE)))

/// {SMES: variant} for the strip, re-applied after anything redraws them (the lights going off)
GLOBAL_LIST_EMPTY(ga_smes_shown)

/proc/ga_smes_set(obj/machinery/power/smes/S, running)
	STOP_PROCESSING(SSmachines, S)
	S.stat &= ~BROKEN // no terminal on a bare floor
	S.panel_open = FALSE
	S.input_attempt = TRUE
	S.charge = running ? S.capacity * 0.6 : 0
	S.outputting = running
	S.inputting = running

/proc/ga_smes_apply(obj/machinery/power/smes/S, list/variant)
	S.update_icon()
	if(length(variant) < 2)
		return
	var/cores = variant[2]
	var/alpha = variant[3]
	var/bloom = variant[4]
	var/list/states = list(S.outputting ? "smes-op1" : "smes-op0")
	if(S.inputting)
		states += "smes-oc1"
	else if(S.input_attempt)
		states += "smes-oc0"
	var/level = S.chargedisplay()
	if(level > 0)
		states += "smes-og[level]"
	var/list/lamps = list()
	for(var/state in states)
		var/glow_state = state
		if(cores && emissive_glow_state(S.icon, state))
			glow_state = emissive_glow_state(S.icon, state)
		var/list/pair = emissive_glow(S.icon, glow_state, SOUTH, alpha)
		if(bloom)
			lamps += pair
		else
			lamps += pair[1]
	S.set_emissive_glow(null, S.icon, lamps)

/proc/ga_reapply()
	for(var/obj/machinery/power/smes/S as anything in GLOB.ga_smes_shown)
		if(!QDELETED(S))
			ga_smes_apply(S, GLOB.ga_smes_shown[S])

/proc/ga_smes_strip(turf/spot)
	var/i = 0
	for(var/list/variant as anything in GLOB.ga_smes_variants)
		for(var/running in list(FALSE, TRUE))
			var/turf/T = locate(spot.x - 2 + i, spot.y + (running ? -1 : 1), spot.z)
			var/obj/machinery/power/smes/S = new(T)
			ga_smes_set(S, running)
			GLOB.ga_smes_shown[S] = variant
			ga_smes_apply(S, variant)
			kc_log("  smes [variant[1]] [running ? "running" : "stopped"] ([T.x],[T.y]): [length(S.emissive_glow_shown)] glow overlays, lum [S.luminosity]")
		i++

/proc/ga_lamps_strip(turf/spot)
	var/z = spot.z
	var/obj/machinery/firealarm/F = new(locate(spot.x - 2, spot.y + 1, z))
	F.pixel_x = 0
	F.pixel_y = 0
	F.update_icon()
	var/obj/machinery/airalarm/A = new(locate(spot.x - 1, spot.y + 1, z))
	A.pixel_x = 0
	A.pixel_y = 0
	A.danger_level = 2
	A.update_icon()
	var/obj/machinery/cell_charger/C = new(locate(spot.x, spot.y + 1, z))
	C.charging = new /obj/item/stock_parts/cell/high(C)
	C.charging.charge = C.charging.maxcharge / 2
	STOP_PROCESSING(SSmachines, C)
	C.update_icon()
	var/obj/machinery/hydroponics/constructable/H = new(locate(spot.x + 1, spot.y + 1, z))
	H.myseed = new /obj/item/seeds/tomato(H)
	H.waterlevel = 5
	H.harvest = TRUE
	H.plant_health = 1
	STOP_PROCESSING(SSmachines, H)
	H.update_icon()
	kc_log("  fire alarm [F.icon_state]: [length(F.managed_vis_overlays)] vis overlays; air alarm [A.icon_state]: glow [length(A.emissive_glow_shown)]; cell charger level [C.chargelevel]: glow [length(C.emissive_glow_shown)]; tray: glow [length(H.emissive_glow_shown)]")

/// A clear 5x3 strip of hallway floor, the first one found at least 12 tiles from each of avoid
/proc/ga_clear_strip(list/avoid)
	for(var/turf/open/floor/F in world)
		if(!is_station_level(F.z) || !istype(get_area(F), /area/hallway))
			continue
		var/clear = TRUE
		for(var/turf/T in block(locate(F.x - 2, F.y - 1, F.z), locate(F.x + 2, F.y + 1, F.z)))
			if(!istype(T, /turf/open/floor) || T.density || (locate(/obj/structure) in T) || (locate(/obj/machinery) in T))
				clear = FALSE
				break
		if(!clear)
			continue
		var/far = TRUE
		for(var/turf/other in avoid)
			if(get_dist(F, other) < 12)
				far = FALSE
		if(far)
			return F

/proc/ga_lights(turf/T, on)
	var/list/areas = list()
	for(var/turf/near in range(9, T))
		areas |= get_area(near)
	for(var/area/A as anything in areas)
		A.lightswitch = on
		A.power_change()
		for(var/obj/machinery/light_switch/L in A)
			L.update_icon()

/proc/ga_spot_shots(mob/living/carbon/human/H, turf/spot, name)
	H.forceMove(spot)
	sleep(3 SECONDS)
	ga_reapply()
	sleep(5)
	ga_shot("glowaudit_[name]_lit")
	ga_lights(spot, FALSE)
	sleep(3 SECONDS)
	ga_reapply()
	sleep(1 SECONDS)
	ga_shot("glowaudit_[name]_dark_a")
	sleep(3)
	ga_shot("glowaudit_[name]_dark_b")
	ga_lights(spot, TRUE)
	sleep(1 SECONDS)

/proc/ga_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	GLOB.master_mode = "extended"
	SSticker.start_immediately = TRUE
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys") //starts shot.ps1
	var/turf/smes_spot = ga_clear_strip(list())
	var/turf/lamps_spot = smes_spot && ga_clear_strip(list(smes_spot))
	if(!lamps_spot)
		kc_log("no clear hallway floor")
	else
		kc_log("smes strip ([smes_spot.x],[smes_spot.y]) in [get_area(smes_spot)]; lamps strip ([lamps_spot.x],[lamps_spot.y]) in [get_area(lamps_spot)]")
		ga_smes_strip(smes_spot)
		ga_lamps_strip(lamps_spot)
	var/mob/living/carbon/human/H = new(smes_spot || get_turf(C.mob))
	H.mind_initialize()
	H.equipOutfit(/datum/outfit/job/assistant)
	H.ckey = C.ckey
	sleep(3 SECONDS)
	kc_log("view [C.view], map size [winget(C, "mapwindow.map", "size")], icon-size [winget(C, "mapwindow.map", "icon-size")], zoom [winget(C, "mapwindow.map", "zoom")], graphics [C.prefs?.graphics_quality()], lighting v2 [GLOB.lighting_v2]")
	if(smes_spot)
		ga_spot_shots(H, smes_spot, "smes")
	if(lamps_spot)
		ga_spot_shots(H, lamps_spot, "lamps")
	// The station's own SMES room: stand south of the middle unit of the row
	var/list/station_smes = list()
	for(var/obj/machinery/power/smes/S in GLOB.machines)
		if(is_station_level(S.z) && !GLOB.ga_smes_shown[S] && istype(get_area(S), /area/engine))
			station_smes += S
	if(length(station_smes))
		var/obj/machinery/power/smes/mid = station_smes[round((length(station_smes) + 1) / 2)]
		for(var/obj/machinery/power/smes/S as anything in station_smes)
			kc_log("  station smes ([S.x],[S.y]) in [get_area(S)]: charge level [S.chargedisplay()], out [S.outputting], in [S.inputting], glow [length(S.emissive_glow_shown)]")
		ga_spot_shots(H, locate(mid.x, mid.y - 2, mid.z), "room")
	else
		kc_log("no station SMES in an engine area")

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
