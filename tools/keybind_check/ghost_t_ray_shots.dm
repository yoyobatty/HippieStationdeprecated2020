// The ghost's T-ray view with a real client: the Ghost tab's T-ray view and T-ray filter (hippiestation/code/game/objects/items/devices/
// t_ray.dm). Not part of the game: HARNESS=ghost_t_ray_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh ghosttray
// Pictures in data/previews/tray_ghost_*.png, checks in data/keycheck_ghosttray.txt. The ghost stands in the telecomms server room,
// over the heat pump's coil under the floor, then by the heat pump in the turbine room.

GLOBAL_VAR_INIT(keycheck_running, FALSE)

/datum/preferences/save_preferences()
	return FALSE

/datum/preferences/save_character()
	return FALSE

/proc/gt_log(text)
	text2file(text, "data/keycheck.txt")

/proc/gt_check(ok, text)
	gt_log("[ok ? "PASS" : "FAIL"] [text]")
	return ok

/client/New()
	. = ..()
	if(. && !GLOB.keycheck_running)
		GLOB.keycheck_running = TRUE
		spawn(50)
			ghost_tray_run(src)

/proc/gt_shot(name)
	text2file(name, "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)
	sleep(2)

/// What a T-ray view is showing, by kind: "cables 12, pipes 30, ..."
/proc/gt_kinds(datum/t_ray_view/V)
	var/list/counts = list()
	for(var/atom/thing as anything in V?.shown)
		var/kind = GLOB.t_ray_kinds[thing.type] || "other"
		counts[kind] = (counts[kind] || 0) + 1
	var/list/parts = list()
	for(var/kind in counts)
		parts += "[kind] [counts[kind]]"
	return parts.Join(", ")

/proc/gt_only(datum/t_ray_view/V, kind)
	for(var/atom/thing as anything in V?.shown)
		if(GLOB.t_ray_kinds[thing.type] != kind)
			return FALSE
	return length(V?.shown) > 0

/proc/ghost_tray_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	GLOB.master_mode = "extended"
	SSticker.start_immediately = TRUE
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(3 SECONDS)
	text2file("go", "data/keycheck_sendkeys") // starts shot.ps1
	var/obj/machinery/atmospherics/components/binary/heat_pump/pump = locate() in world
	var/z = pump ? pump.z : 2
	var/turf/spot = locate(100, 89, z) // the middle of the telecomms server room
	var/mob/dead/observer/G = new // its argument is a body to ghost from, not a place
	G.forceMove(spot)
	G.ckey = C.ckey
	sleep(3 SECONDS)
	G.tray_view()
	sleep(25)
	var/datum/t_ray_view/V = GLOB.t_ray_views[G]
	gt_check(V && V.range >= 7, "T-ray view turns on for the ghost (range [V?.range]: the edge of its screen, [C.view])")
	gt_check(length(V?.shown) > 10, "it shows what's under the floor ([length(V?.shown)] things: [gt_kinds(V)])")
	var/coil = 0
	for(var/obj/machinery/atmospherics/pipe/heat_exchanging/H in V?.shown)
		coil++
	gt_check(coil >= 20, "the heat pump's coil under the server room's floor shows ([coil] heat exchange pipes)")
	gt_shot("tray_ghost_1_telecomms")

	// Moving: it follows the ghost
	var/built = V?.built
	for(var/i in 1 to 4)
		G.forceMove(get_step(G, EAST))
		sleep(3)
	sleep(15)
	var/turf/now = get_turf(G)
	var/out_of_reach = 0
	for(var/thing in V?.shown)
		var/list/entry = V.shown[thing]
		if(get_dist(entry[3], now) > V.range)
			out_of_reach++
	gt_check(GLOB.t_ray_views[G] == V && !out_of_reach, "it follows the ghost 4 tiles east ([V ? V.built - built : "?"] images built, [out_of_reach] left out of reach)")
	gt_shot("tray_ghost_2_moved")

	// Filters
	G.tray_filter()
	sleep(15)
	gt_check(gt_only(V, "cables"), "T-ray filter: cables only ([gt_kinds(V)])")
	G.tray_filter()
	sleep(15)
	gt_check(gt_only(V, "pipes"), "T-ray filter: pipes only ([gt_kinds(V)])")
	gt_shot("tray_ghost_3_pipes_only")
	G.tray_filter()
	sleep(15)
	gt_check(gt_only(V, "disposals") || !length(V?.shown), "T-ray filter: disposals only ([gt_kinds(V)])")
	G.tray_filter()
	sleep(15)
	gt_check(length(V?.shown) > 10, "T-ray filter: back to everything ([gt_kinds(V)])")

	// The turbine room, by the heat pump
	if(pump)
		G.forceMove(locate(pump.x, pump.y - 1, pump.z))
		sleep(25)
		var/plates = 0
		for(var/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor/X in V?.shown)
			plates++
		gt_check(plates == 4, "by the heat pump, its four plate exchangers under the floor show ([plates])")
		gt_shot("tray_ghost_4_turbine_room")

	// Off: the view's own images all leave the client (a ghost's HUDs add images of their own all the while)
	var/list/tray_images = list()
	for(var/thing in V?.shown)
		var/list/entry = V.shown[thing]
		tray_images += entry[4]
	G.tray_view()
	sleep(15)
	var/left = 0
	for(var/image/I as anything in tray_images)
		if(I in C.images)
			left++
	gt_check(!GLOB.t_ray_views[G] && tray_images.len && !left, "T-ray view turns off and takes its images with it ([tray_images.len] were up, [left] left)")
	gt_shot("tray_ghost_5_off")

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	gt_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
