// Bot gym scenarios for the bot content push 2026-11-28, area "engineering" (goals/engineering_projects.dm).
// Every duty and goal of the push is reached by name (text2path), so "before" (a build without the fix) compiles and these fail on it.

// ---------------------------------------------------------------------------------------------
// The APC network (goals/engineering_projects.dm /datum/bot_duty/apc_upkeep)
// ---------------------------------------------------------------------------------------------

/// A mapped APC as the game starts it (apc.dm Initialize(mapload)): the board screwed in, a cell, a terminal under the floor tile, the
/// breaker on and the panel locked.
/proc/bot_gym_mapped_apc(turf/T)
	var/obj/machinery/power/apc/A = new(T)
	A.area = get_area(T)
	A.has_electronics = 2 //APC_ELECTRONICS_SECURED
	A.cell = new /obj/item/stock_parts/cell/upgraded(A)
	A.make_terminal()
	A.operating = TRUE
	A.locked = TRUE
	A.coverlocked = TRUE
	A.update()
	return A

/// Letters: a the APC (on plasteel over plating, with a cable under the tile), s metal sheets, b an APC board, k a cell, B the engineer.
/datum/bot_scenario/duty/apc_fix
	name = "unnamed"
	desc = "The bot is an engineer in a room with an APC that's wrong. The engineers' duty finds it, the bot brings what it needs and puts it right, a click at a time."
	duty_type = null //by name in New(): a build without the duty has none
	job = "Station Engineer"
	time_limit = 300 SECONDS
	kit_backpack = list(/obj/item/crowbar, /obj/item/screwdriver, /obj/item/wirecutters)
	layout = list(
		"############",
		"#B.........#",
		"#....a.....#",
		"#..s.b..k..#",
		"############")
	/// Laid out for the bot to fetch: sheets, a board, a cell
	var/with_metal = TRUE
	var/with_board = TRUE
	var/with_cell = FALSE

/datum/bot_scenario/duty/apc_fix/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/apc_upkeep")

/datum/bot_scenario/duty/apc_fix/setup()
	for(var/turf/T in markers["a"])
		new /obj/structure/cable(T)
		var/obj/machinery/power/apc/A = place("a", bot_gym_mapped_apc(T))
		wreck(A)
	if(with_metal)
		for(var/turf/T in markers["s"])
			place("s", new /obj/item/stack/sheet/metal(T, 10))
	if(with_board)
		for(var/turf/T in markers["b"])
			place("b", new /obj/item/electronics/apc(T))
	if(with_cell)
		for(var/turf/T in markers["k"])
			place("k", new /obj/item/stock_parts/cell/high(T))

/// What's wrong with it
/datum/bot_scenario/duty/apc_fix/proc/wreck(obj/machinery/power/apc/A)
	return

/datum/bot_scenario/duty/apc_fix/post_spawn()
	..()
	brain.diligence = 1
	bot.equip_to_slot_or_del(new /obj/item/clothing/gloves/color/yellow(bot), ITEM_SLOT_GLOVES)
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP))
	// The alarm's come up on the engineers' consoles already (by name: a build without the duty has no such list)
	var/list/alarms = GLOB.vars["bot_apc_alarms"]
	if(islist(alarms))
		for(var/obj/machinery/power/apc/A in placed["a"])
			alarms[REF(A)] = list("since" = world.time - 10 MINUTES, "notice" = 0)

/// Right again: nothing wrong, shut and locked, the breaker on, and the floor tile back over its terminal
/datum/bot_scenario/duty/apc_fix/proc/put_right(obj/machinery/power/apc/A)
	if(QDELETED(A) || (A.stat & (BROKEN|MAINT)) || A.opened || !A.locked || !A.operating || !A.cell || !A.terminal || A.has_electronics != 2 || A.failure_timer)
		return FALSE
	var/turf/T = get_turf(A)
	return T.intact

/datum/bot_scenario/duty/apc_fix/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/power/apc/A = first_placed("a")
	if(QDELETED(A))
		fail_reason = "the APC's gone"
		return BOT_GYM_FAIL
	return put_right(A) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/apc_fix/smashed
	name = "apc: a smashed APC is taken to bits and rebuilt, cell, board, cable and floor tile back, cover shut and locked"
	desc = "A bomb took the APC's cover off and cracked its frame (the room's dead till somebody fixes it, and nobody ever did). The engineer puts the frame right the way a player does: the cell out, the board unscrewed, the floor tile up, the terminal cut, the board out, a frame made from two metal sheets and put on, a new board, screwed down, cable, the cell back, the tile back, the cover shut, the breaker on, locked."

/datum/bot_scenario/duty/apc_fix/smashed/wreck(obj/machinery/power/apc/A)
	A.deconstruct(FALSE)

/datum/bot_scenario/duty/apc_fix/cracked
	name = "apc: a cracked APC with its cover still on is beaten open and rebuilt"
	desc = "Cracked but not knocked apart: the cover can't be prised off a broken frame (apc.dm crowbar_act()), so the engineer beats it open with what it's got and then rebuilds it as it would a bombed one."
	// Something to beat it with
	kit_hands = list(/obj/item/crowbar)

/datum/bot_scenario/duty/apc_fix/cracked/wreck(obj/machinery/power/apc/A)
	A.obj_integrity = 20
	A.obj_break()

/datum/bot_scenario/duty/apc_fix/breaker
	name = "apc: an APC with its breaker off is switched back on, ID swipe, the breaker button, ID swipe"
	desc = "Somebody switched the breaker off at the panel. The engineer swipes its ID to unlock the interface, presses the breaker, and locks it again."
	with_metal = FALSE
	with_board = FALSE

/datum/bot_scenario/duty/apc_fix/breaker/wreck(obj/machinery/power/apc/A)
	A.operating = FALSE
	A.update()

/datum/bot_scenario/duty/apc_fix/no_cell
	name = "apc: an APC with no cell gets one, from the floor, the cover opened with the panel's buttons and shut again"
	desc = "Its cell's been taken (a prod, a bomb, a prank). The engineer fetches a cell, unlocks the interface with its ID, takes the cover lock off, prises the cover up, puts the cell in, shuts it and locks it."
	with_metal = FALSE
	with_board = FALSE
	with_cell = TRUE

/datum/bot_scenario/duty/apc_fix/no_cell/wreck(obj/machinery/power/apc/A)
	QDEL_NULL(A.cell)
	A.update()

/datum/bot_scenario/duty/apc_fix/failed
	name = "apc: an APC that's lost power for a grid check is rebooted from its panel"
	desc = "A grid check set the APC's failure timer. The engineer presses the panel's Reboot button (no ID needed: it's what the panel allows while the APC's down)."
	with_metal = FALSE
	with_board = FALSE

/datum/bot_scenario/duty/apc_fix/failed/wreck(obj/machinery/power/apc/A)
	A.failure_timer = 600

/datum/bot_scenario/duty/apc_fix/frame_left
	name = "apc: a half-built APC frame somebody left is finished: board, screws, cable, cell, cover shut"
	desc = "A frame on the wall with nothing in it (apc.dm New(building)). The engineer fetches a board, a cell and cable, and builds it up in the game's order."
	with_cell = TRUE

/datum/bot_scenario/duty/apc_fix/frame_left/setup()
	for(var/turf/T in markers["a"])
		new /obj/structure/cable(T)
		var/obj/machinery/power/apc/A = place("a", new /obj/machinery/power/apc(T, SOUTH, 1))
		A.update()
	if(with_metal)
		for(var/turf/T in markers["s"])
			place("s", new /obj/item/stack/sheet/metal(T, 10))
	for(var/turf/T in markers["b"])
		place("b", new /obj/item/electronics/apc(T))
	for(var/turf/T in markers["k"])
		place("k", new /obj/item/stock_parts/cell/high(T))
	for(var/turf/T in markers["s"])
		place("c", new /obj/item/stack/cable_coil(T, 15))

/// The station's own APCs as the map loads them: none of them is wrong, so no engineer is sent to put one right on the first minute of a shift
/// (a false alarm here is an engineer rebuilding a working APC for the rest of the round). Run on the real maps: MAP=hippiestation, MAP=metastation.
/datum/bot_scenario/apc_station_start
	name = "apc: the station's own APCs have nothing wrong with them at the start of a shift"
	desc = "Every APC on the station z-levels, as the map loads them, is looked at by the engineers' trouble check (goals/engineering_projects.dm bot_apc_trouble()): none comes up. On a map with none (the test bench's) it passes with a count of zero."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B.G#",
		"#####")

/datum/bot_scenario/apc_station_start/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/total = 0
	var/list/wrong = list()
	for(var/obj/machinery/power/apc/A as anything in GLOB.apcs_list)
		if(!is_station_level(A.z))
			continue
		total++
		var/trouble = call("/proc/bot_apc_trouble")(A)
		if(trouble)
			wrong += "[A] ([get_area_name(A, TRUE)]): [trouble]"
	log_line("[total] APCs on the station, [length(wrong)] wrong")
	if(length(wrong))
		fail_reason = "[length(wrong)] of [total] APCs wrong: [english_list(wrong.Copy(1, min(6, length(wrong) + 1)))]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
