// Bot gym scenarios for the bot content push 2026-11-28, area "engineering" (goals/engineering_projects.dm).
// The tells a run mustn't show: the default list, and hands that move faster than a person's (bot_telemetry.dm): a pickup in the instant
// something was let go of (instant_swap), two pickups in a breath (pickup_burst), a click in the instant of the draw it's for (instant_click).
#define BM2_ENG_TELLS list("tool_not_in_hand", "item_teleport", "equip_without_holding", "remote_pickup", "not_facing_target", "instant_swap", "pickup_burst", "instant_click")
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
	forbidden_tells = BM2_ENG_TELLS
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

/datum/bot_scenario/duty/apc_fix/channels
	name = "apc: an APC with its equipment and environment switched off is put back on auto, ID swipe, the channel buttons, ID swipe"
	desc = "Somebody switched the APC's Equipment and Environmental channels off at the panel while its cell's full: the room's machines and vents are dead. The engineer unlocks the panel, sets both to Auto, and locks it."
	with_metal = FALSE
	with_board = FALSE

/datum/bot_scenario/duty/apc_fix/channels/wreck(obj/machinery/power/apc/A)
	A.equipment = 0
	A.environ = 0
	A.cell.charge = A.cell.maxcharge
	A.update()

/datum/bot_scenario/duty/apc_fix/channels/put_right(obj/machinery/power/apc/A)
	return ..() && A.equipment >= 2 && A.environ >= 2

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

// ---------------------------------------------------------------------------------------------
// Machines a bomb took (goals/engineering_projects.dm /datum/bot_duty/rebuild_machines)
// ---------------------------------------------------------------------------------------------

/// Letters: M where the machine stood, j glass sheets, n cable, p spare parts (a part the wreck lost), B the engineer.
/datum/bot_scenario/duty/machine_wreck
	forbidden_tells = BM2_ENG_TELLS
	name = "unnamed"
	desc = "A machine destroyed: its frame, board and parts lie on the floor. The engineer puts it back together the way the game's frame asks for it."
	job = "Station Engineer"
	time_limit = 300 SECONDS
	kit_backpack = list(/obj/item/screwdriver, /obj/item/wrench, /obj/item/crowbar)
	layout = list(
		"############",
		"#B.........#",
		"#....M.....#",
		"#..j.n..p..#",
		"############")
	var/machine_type
	var/with_glass = FALSE
	var/with_cable = FALSE

/datum/bot_scenario/duty/machine_wreck/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/rebuild_machines")

/datum/bot_scenario/duty/machine_wreck/setup()
	if(with_glass)
		for(var/turf/T in markers["j"])
			new /obj/item/stack/sheet/glass(T, 10)
	if(with_cable)
		for(var/turf/T in markers["n"])
			new /obj/item/stack/cable_coil(T, 15)
	for(var/turf/T in markers["M"])
		var/obj/machinery/M = place("M", new machine_type(T))
		wreck(M, T)

/// What was done to it
/datum/bot_scenario/duty/machine_wreck/proc/wreck(obj/machinery/M, turf/T)
	M.deconstruct(FALSE)

/datum/bot_scenario/duty/machine_wreck/post_spawn()
	..()
	brain.diligence = 1
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP))

/datum/bot_scenario/duty/machine_wreck/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return machine_back(first_marker("M"), machine_type) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A machine of that kind stood on the tile again (a console with its screen still smashed isn't one; an SMES that comes up BROKEN for want
/// of a terminal is)
/// (a machine whose board builds its parent kind - a research tesla coil's is the plain one's - counts as back too)
/datum/bot_scenario/proc/machine_back(turf/T, path)
	for(var/obj/machinery/M in T)
		if(QDELETED(M) || !(ispath(path, M.type) || ispath(M.type, path)))
			continue
		if(!istype(M, /obj/machinery/computer) || !(M.stat & BROKEN))
			return TRUE
	return FALSE

/datum/bot_scenario/duty/machine_wreck/autolathe
	name = "rebuild: a destroyed autolathe's frame, board and parts on the floor are put back together"
	desc = "A bomb destroyed an autolathe: a wired frame, its board and each part lie on the floor. The engineer takes the board up and puts it in the frame, each part in turn, and screws it shut."
	machine_type = /obj/machinery/autolathe

/datum/bot_scenario/duty/machine_wreck/smes
	name = "rebuild: a destroyed SMES is put back: the board, five cells, cable and a capacitor, and screwed shut"
	desc = "A bomb destroyed an SMES. Its frame, board, cells, cable and capacitor lie on the floor. It puts the SMES back together."
	machine_type = /obj/machinery/power/smes

/// Bot Shift night4 run2, Jean Kovac: the bar's soda dispenser smashed. The engineer got there with the parts and gave it up at the first
/// click, four times in twelve minutes.
/datum/bot_scenario/duty/machine_wreck/soda
	name = "rebuild: the bar's smashed soda dispenser is put back together"
	desc = "The bar's soda dispenser was destroyed: frame, board and parts on the floor. The engineer puts it back."
	machine_type = /obj/machinery/chem_dispenser/drinks

/// On the bar counter, as it stands on the bar: the frame and its parts on a table
/datum/bot_scenario/duty/machine_wreck/soda/on_counter
	name = "rebuild: the bar's smashed soda dispenser on its counter is put back together"
	desc = "The soda dispenser stood on the bar counter, and its frame, board and parts are on the table now. The engineer puts it back."

/datum/bot_scenario/duty/machine_wreck/soda/on_counter/setup()
	for(var/turf/T in markers["M"])
		new /obj/structure/table(T)
	..()

/datum/bot_scenario/duty/machine_wreck/missing_part
	name = "rebuild: a machine that lost a part to the blast gets the part from a shelf"
	desc = "An autolathe's destroyed and one of its matter bins is gone. The engineer fetches another from where it's lying and finishes the machine."
	machine_type = /obj/machinery/autolathe

/datum/bot_scenario/duty/machine_wreck/missing_part/wreck(obj/machinery/M, turf/T)
	M.deconstruct(FALSE)
	var/obj/item/stock_parts/matter_bin/lost = locate() in T
	qdel(lost)
	for(var/turf/shelf in markers["p"])
		place("p", new /obj/item/stock_parts/matter_bin(shelf))

/// None of the part to be had anywhere: the wreck's left ten minutes, not taken up and dropped again every three. An atmos tech took the same
/// frame up and gave it up in the same instant every three minutes for a quarter of an hour (Bot Shift fixes_after_1202 run1, Harper Nwosu).
/datum/bot_scenario/duty/machine_wreck/missing_part/none_anywhere
	name = "rebuild: a machine that lost a part nobody has is left a good while, not taken up again every three minutes"
	desc = "An autolathe's destroyed, one of its matter bins gone, and no other to be had. The engineer gives it up and leaves it ten minutes."
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/machine_wreck/missing_part/none_anywhere/wreck(obj/machinery/M, turf/T)
	M.deconstruct(FALSE)
	for(var/obj/item/stock_parts/matter_bin/lost in T)
		qdel(lost)

/datum/bot_scenario/duty/machine_wreck/missing_part/none_anywhere/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/frame/F = locate() in first_marker("M")
	var/until = F ? LAZYACCESS(brain.machine_blocked, REF(F)) : 0
	if(!bot_transcript_said("giving up on /datum/bot_goal/rebuild_machine") || !until)
		return BOT_GYM_PENDING
	var/rest = round((until - world.time) / 600, 0.1)
	log_line("gave it up, left [rest] minutes")
	if(until - world.time < 9 MINUTES)
		fail_reason = "left only [rest] minutes with no part to be had"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/machine_wreck/console
	name = "rebuild: a destroyed computer's frame gets a new screen and is connected up"
	desc = "A bomb broke a medical console apart: the computer frame has its board and no glass. The engineer fetches two sheets of glass and screws the monitor back on."
	machine_type = /obj/machinery/computer/operating
	with_glass = TRUE

/datum/bot_scenario/duty/machine_wreck/console/wreck(obj/machinery/M, turf/T)
	M.obj_break("bomb")
	M.deconstruct(FALSE)

/datum/bot_scenario/duty/machine_wreck/smashed_console
	name = "rebuild: a smashed console is taken apart with a screwdriver and given a new screen"
	desc = "The screen's cracked (stat BROKEN). The engineer unscrews the monitor, which leaves the computer frame without glass, fits two new sheets and screws it back."
	machine_type = /obj/machinery/computer/operating
	with_glass = TRUE

/datum/bot_scenario/duty/machine_wreck/smashed_console/wreck(obj/machinery/M, turf/T)
	M.obj_break("bomb")

/datum/bot_scenario/duty/machine_wreck/unwired
	name = "rebuild: an empty machine frame is wired, given its board and parts, and finished"
	desc = "A frame with nothing in it, its board and parts beside it (somebody dismantled a machine and walked off). The engineer wires the frame, puts the board in, then the parts, and screws it shut."
	machine_type = /obj/machinery/autolathe
	with_cable = TRUE

/datum/bot_scenario/duty/machine_wreck/unwired/wreck(obj/machinery/M, turf/T)
	M.deconstruct(FALSE)
	var/obj/structure/frame/machine/F = locate() in T
	F.state = 1
	F.icon_state = "box_0"

/// A grid of machines of the game's own kinds, all destroyed, and the engineer rebuilds what it can: the share it gets right is the measure
/// (the log line "sweep: X of Y"). The boards are picked from the game's list by stride, so each sweep gets its own selection.
/datum/bot_scenario/duty/machine_sweep
	forbidden_tells = BM2_ENG_TELLS
	name = "sweep rebuild machines 1 of 9: kinds picked from the game's own circuit boards, all destroyed, and the engineer puts them back"
	desc = "Up to fifteen kinds of machine, every ninth board in the game's list (this is the first of nine such sets, which together cover every board), each destroyed to a frame and its parts. Passes when 80% come back. The log line 'sweep: X of Y' is the measure."
	job = "Station Engineer"
	time_limit = 420 SECONDS
	max_goal_attempts = 200
	kit_backpack = list(/obj/item/screwdriver, /obj/item/wrench, /obj/item/crowbar)
	layout = list(
		"##################",
		"#B...............#",
		"#..M..M..M..M..M.#",
		"#................#",
		"#................#",
		"#..M..M..M..M..M.#",
		"#................#",
		"#................#",
		"#..M..M..M..M..M.#",
		"#................#",
		"##################")
	/// Which boards: every Nth of the list, from this offset
	var/stride = 9
	var/offset = 0
	var/share_wanted = 0.8
	var/list/slots = list() //turf -> machine path
	var/list/skipped = list()
	var/computers = FALSE

/datum/bot_scenario/duty/machine_sweep/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/rebuild_machines")

/// The machines to try: those a board in the game's list builds, in a stable order
/datum/bot_scenario/duty/machine_sweep/proc/candidates()
	var/list/paths = list()
	var/board_root = /obj/item/circuitboard/machine
	if(computers)
		board_root = /obj/item/circuitboard/computer
	for(var/path in subtypesof(board_root))
		var/obj/item/circuitboard/board = path
		var/build = initial(board.build_path)
		if(!build || !ispath(build, /obj/machinery) || (build in paths))
			continue
		paths += build
	return paths

/datum/bot_scenario/duty/machine_sweep/setup()
	var/list/all = candidates()
	log_line("sweep: [length(all)] kinds of [computers ? "console" : "machine"] in the game's list, [length(markers["M"])] places to lay them out")
	var/list/wanted = list()
	var/at = 1 + offset
	while(at <= length(all) && length(wanted) < length(markers["M"]))
		wanted += all[at]
		at += stride
	var/i = 0
	for(var/turf/T in markers["M"])
		if(++i > length(wanted))
			break
		var/path = wanted[i]
		var/obj/machinery/M = new path(T)
		if(QDELETED(M) || (!computers && !length(M.component_parts)))
			skipped += "[path]"
			if(!QDELETED(M))
				qdel(M)
			continue
		slots[T] = path
		if(computers)
			M.obj_break("bomb") //a console that's destroyed had its screen smashed first
		M.deconstruct(FALSE)
		if(!(locate(/obj/structure/frame) in T)) //some leave nothing to rebuild (a console with no board, a machine with no parts): the game's own, not the engineer's
			skipped += "[path]"
			slots -= T
			continue

/datum/bot_scenario/duty/machine_sweep/post_spawn()
	..()
	brain.diligence = 1
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP))
	log_line("sweep: [length(slots)] wrecks laid out ([length(skipped)] kinds that leave no frame: [english_list(skipped)])")

/// How many of the slots have their machine back and working
/datum/bot_scenario/duty/machine_sweep/proc/rebuilt()
	. = 0
	for(var/turf/T as anything in slots)
		if(machine_back(T, slots[T]))
			.++

/datum/bot_scenario/duty/machine_sweep/proc/verdict()
	var/total = length(slots)
	var/got = rebuilt()
	var/list/missing = list()
	for(var/turf/T as anything in slots)
		if(!machine_back(T, slots[T]))
			missing += "[slots[T]]"
	log_line("sweep: [got] of [total] rebuilt[length(missing) ? ", not: [english_list(missing)]" : ""]")
	return list(got, total, missing)

/datum/bot_scenario/duty/machine_sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!length(slots))
		fail_reason = "nothing was laid out"
		return BOT_GYM_FAIL
	if(rebuilt() >= length(slots))
		verdict()
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/machine_sweep/on_timeout()
	var/list/v = verdict()
	if(v[1] >= v[2] * share_wanted)
		return BOT_GYM_PASS
	fail_reason = "[v[1]] of [v[2]] rebuilt in [time_limit / 10]s; not: [english_list(v[3])]"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/machine_sweep/set2
	name = "sweep rebuild machines 2 of 9: the next kinds from the game's circuit boards, destroyed and rebuilt"
	offset = 1
/datum/bot_scenario/duty/machine_sweep/set3
	name = "sweep rebuild machines 3 of 9: the next kinds from the game's circuit boards, destroyed and rebuilt"
	offset = 2
/datum/bot_scenario/duty/machine_sweep/set4
	name = "sweep rebuild machines 4 of 9: the next kinds from the game's circuit boards, destroyed and rebuilt"
	offset = 3
/datum/bot_scenario/duty/machine_sweep/set5
	name = "sweep rebuild machines 5 of 9: the next kinds from the game's circuit boards, destroyed and rebuilt"
	offset = 4
/datum/bot_scenario/duty/machine_sweep/set6
	name = "sweep rebuild machines 6 of 9: the next kinds from the game's circuit boards, destroyed and rebuilt"
	offset = 5
/datum/bot_scenario/duty/machine_sweep/set7
	name = "sweep rebuild machines 7 of 9: the next kinds from the game's circuit boards, destroyed and rebuilt"
	offset = 6
/datum/bot_scenario/duty/machine_sweep/set8
	name = "sweep rebuild machines 8 of 9: the next kinds from the game's circuit boards, destroyed and rebuilt"
	offset = 7
/datum/bot_scenario/duty/machine_sweep/set9
	name = "sweep rebuild machines 9 of 9: the next kinds from the game's circuit boards, destroyed and rebuilt"
	offset = 8

/// The consoles: every sixth of the game's computer boards, six sets. A console destroyed leaves its frame without glass, and the engineer brings two sheets.
/datum/bot_scenario/duty/machine_sweep/consoles
	name = "sweep rebuild consoles 1 of 6: kinds picked from the game's own computer boards, all destroyed, and the engineer puts them back"
	desc = "Up to fifteen kinds of console, every sixth board in the game's list (one of six sets), each destroyed. Glass sheets lie in the room. The log line 'sweep: X of Y' is the measure."
	stride = 6
	computers = TRUE

/datum/bot_scenario/duty/machine_sweep/consoles/setup()
	..()
	new /obj/item/stack/sheet/glass(get_step(first_marker("B"), EAST), 50)

/datum/bot_scenario/duty/machine_sweep/consoles/set2
	name = "sweep rebuild consoles 2 of 6: the next kinds from the game's computer boards, destroyed and rebuilt"
	offset = 1
/datum/bot_scenario/duty/machine_sweep/consoles/set3
	name = "sweep rebuild consoles 3 of 6: the next kinds from the game's computer boards, destroyed and rebuilt"
	offset = 2
/datum/bot_scenario/duty/machine_sweep/consoles/set4
	name = "sweep rebuild consoles 4 of 6: the next kinds from the game's computer boards, destroyed and rebuilt"
	offset = 3
/datum/bot_scenario/duty/machine_sweep/consoles/set5
	name = "sweep rebuild consoles 5 of 6: the next kinds from the game's computer boards, destroyed and rebuilt"
	offset = 4
/datum/bot_scenario/duty/machine_sweep/consoles/set6
	name = "sweep rebuild consoles 6 of 6: the next kinds from the game's computer boards, destroyed and rebuilt"
	offset = 5

/// What the map itself leaves lying: frames with a board beside them, and consoles with a smashed screen. Anything here is a job the engineers
/// would take on in the first minute of every shift (a frame left in maintenance, built into whatever its board says), so it's a list to read.
/datum/bot_scenario/rebuild_station_start
	name = "rebuild: the station's own map has no wrecked machines for the engineers to take on at the start of a shift"
	desc = "Every frame with a board, every smashed console and every pipe fitting that would fit a gap in a line, on the station z-levels as the map loads them, by the engineers' own tests (bot_rebuild_result(), bot_pipe_joins()). Run on the real maps: MAP=hippiestation, MAP=metastation."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B.G#",
		"#####")

/datum/bot_scenario/rebuild_station_start/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/found = list()
	for(var/path in list(/obj/structure/frame/machine, /obj/structure/frame/computer, /obj/machinery/computer))
		for(var/atom/A as anything in bot_instances_of(path))
			if(QDELETED(A) || !is_station_level(A.z))
				continue
			var/result = call("/proc/bot_rebuild_result")(A)
			if(result)
				found += "[A] ([get_area_name(A, TRUE)]) -> [result]"
	for(var/obj/item/pipe/P as anything in bot_instances_of(/obj/item/pipe))
		if(QDELETED(P) || !isturf(P.loc) || !is_station_level(P.z))
			continue
		if(call("/proc/bot_pipe_joins")(P) && call("/proc/bot_pipe_takes")(P))
			found += "[P] ([get_area_name(P, TRUE)]) fits a gap in a line"
	log_line("[length(found)] wrecks on the station map at the start")
	if(length(found))
		fail_reason = "[length(found)] wrecks on the map: [english_list(found.Copy(1, min(8, length(found) + 1)))]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Pipes a bomb took (goals/engineering_projects.dm /datum/bot_duty/fit_pipes)
// ---------------------------------------------------------------------------------------------

/// A pipe laid the way the game lays one (pipe/construction.dm on_construction()): joined to its neighbours, a pipenet built.
/proc/bot_gym_lay_pipe(path, turf/T, direction)
	var/obj/machinery/atmospherics/P = new path(T, FALSE, direction)
	P.on_construction(null, PIPING_LAYER_DEFAULT)
	return P

/// Letters: p a straight pipe (east to west), q the one the bomb takes, B the technician.
/datum/bot_scenario/duty/pipe_wreck
	forbidden_tells = BM2_ENG_TELLS
	name = "unnamed"
	desc = "A line of pipe with one piece destroyed: its fitting's on the floor and the line's open. The technician wrenches the fitting back where it lay."
	job = "Atmospheric Technician"
	time_limit = 200 SECONDS
	kit_backpack = list(/obj/item/wrench)
	layout = list(
		"############",
		"#B.........#",
		"#...ppqpp..#",
		"############")
	var/gap_type = /obj/machinery/atmospherics/pipe/simple/general/visible

/datum/bot_scenario/duty/pipe_wreck/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/fit_pipes")

/datum/bot_scenario/duty/pipe_wreck/setup()
	var/list/line = list()
	for(var/char in list("p", "q"))
		for(var/turf/T in markers[char])
			line[T] = char
	// west to east, the way a line's laid
	var/list/turf/ordered = list()
	for(var/turf/T as anything in line)
		var/at = 1
		while(at <= length(ordered))
			var/turf/placed_already = ordered[at]
			if(placed_already.x >= T.x)
				break
			at++
		ordered.Insert(at, T)
	for(var/turf/T as anything in ordered)
		var/obj/machinery/atmospherics/P = bot_gym_lay_pipe(line[T] == "q" ? gap_type : /obj/machinery/atmospherics/pipe/simple/general/visible, T, EAST)
		place(line[T], P)
	var/obj/machinery/atmospherics/gone = first_placed("q")
	gone.deconstruct(FALSE)

/datum/bot_scenario/duty/pipe_wreck/post_spawn()
	..()
	brain.diligence = 1

/// The line's whole again: a pipe of the kind at the gap, joined to something at each of its open ends
/datum/bot_scenario/duty/pipe_wreck/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/T = first_marker("q")
	for(var/obj/machinery/atmospherics/P in T)
		if(istype(P, gap_type) && P.dir == EAST && joined(P))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/pipe_wreck/proc/joined(obj/machinery/atmospherics/P)
	var/ends = 0
	for(var/node in P.nodes)
		if(node)
			ends++
	return ends >= 1

/datum/bot_scenario/duty/pipe_wreck/straight
	name = "pipes: a destroyed pipe's fitting is wrenched back into the gap in the line"
	desc = "Five pieces of straight pipe, the middle one destroyed. Its fitting lies on the floor in the gap. The technician wrenches it down, facing as it was, joined to both ends."

/datum/bot_scenario/duty/pipe_wreck/straight/joined(obj/machinery/atmospherics/P)
	var/ends = 0
	for(var/node in P.nodes)
		if(node)
			ends++
	return ends >= 2

/datum/bot_scenario/duty/pipe_wreck/pump
	name = "pipes: a destroyed pump in the line is put back, the right way round"
	desc = "A gas pump between two pipes, destroyed. Its fitting lies in the gap and the technician wrenches it down facing east, as it was."
	gap_type = /obj/machinery/atmospherics/components/binary/pump

/datum/bot_scenario/duty/pipe_wreck/pump/joined(obj/machinery/atmospherics/P)
	var/ends = 0
	for(var/node in P.nodes)
		if(node)
			ends++
	return ends >= 2

/// A pipe fitting lying about on its own, nowhere near a line: not a thing to wrench to the floor.
/datum/bot_scenario/duty/pipe_wreck/loose
	name = "pipes: a spare fitting lying where no line would take it is left alone"
	desc = "A pipe fitting by itself in a room with no pipes, as in a store. The technician leaves it where it is."
	layout = list(
		"############",
		"#B.........#",
		"#..........#",
		"#.....q....#",
		"############")
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/pipe_wreck/loose/setup()
	new /obj/item/pipe/binary(first_marker("q"), /obj/machinery/atmospherics/pipe/simple/general/visible, EAST)

/datum/bot_scenario/duty/pipe_wreck/loose/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(locate(/obj/machinery/atmospherics) in first_marker("q"))
		fail_reason = "built a pipe where there was no line"
		return BOT_GYM_FAIL
	if(goal_attempts)
		fail_reason = "went for a spare fitting"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/pipe_wreck/loose/on_timeout()
	return BOT_GYM_PASS

/// Every kind of fitting the game lays, destroyed in a cross of pipe, and put back: the share that come back facing as they were.
/datum/bot_scenario/duty/pipe_sweep
	forbidden_tells = BM2_ENG_TELLS
	name = "sweep pipes: each kind of pipe fitting, destroyed in a cross of pipe and put back by the technician"
	desc = "Pipes, manifolds, vents, scrubbers, pumps, valves, filters, mixers and connectors, each at the middle of four pipes, destroyed, and the technician wrenches each back. The 'sweep: X of Y' line is the measure."
	job = "Atmospheric Technician"
	time_limit = 500 SECONDS
	max_goal_attempts = 200
	kit_backpack = list(/obj/item/wrench)
	layout = list(
		"#####################",
		"#B..................#",
		"#...z...z...z...z...#",
		"#...................#",
		"#...................#",
		"#...z...z...z...z...#",
		"#...................#",
		"#...................#",
		"#...z...z...z...z...#",
		"#...................#",
		"#####################")
	var/list/kinds = list(
		/obj/machinery/atmospherics/pipe/simple/general/visible,
		/obj/machinery/atmospherics/pipe/manifold/general/visible,
		/obj/machinery/atmospherics/pipe/manifold4w/general/visible,
		/obj/machinery/atmospherics/components/unary/vent_pump,
		/obj/machinery/atmospherics/components/unary/vent_scrubber,
		/obj/machinery/atmospherics/components/binary/pump,
		/obj/machinery/atmospherics/components/binary/valve,
		/obj/machinery/atmospherics/components/binary/passive_gate,
		/obj/machinery/atmospherics/components/trinary/filter,
		/obj/machinery/atmospherics/components/trinary/mixer,
		/obj/machinery/atmospherics/components/unary/portables_connector,
		/obj/machinery/atmospherics/components/binary/volume_pump)
	var/list/slots = list() //turf -> list(path, dir)

/datum/bot_scenario/duty/pipe_sweep/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/fit_pipes")

/datum/bot_scenario/duty/pipe_sweep/setup()
	var/i = 0
	for(var/turf/T in markers["z"])
		if(++i > length(kinds))
			break
		var/path = kinds[i]
		// A pipe at each side, open towards the middle
		for(var/direction in GLOB.cardinals)
			var/turf/next = get_step(T, direction)
			bot_gym_lay_pipe(/obj/machinery/atmospherics/pipe/simple/general/visible, next, (direction & (EAST|WEST)) ? EAST : NORTH)
		var/obj/machinery/atmospherics/M = bot_gym_lay_pipe(path, T, EAST)
		slots[T] = list(path, M.dir)
		M.deconstruct(FALSE)

/datum/bot_scenario/duty/pipe_sweep/post_spawn()
	..()
	brain.diligence = 1
	log_line("sweep: [length(slots)] fittings laid out and destroyed")

/// Whether this slot's fitting is back: its kind at the tile, facing as it did
/datum/bot_scenario/duty/pipe_sweep/proc/back(turf/T)
	var/list/was = slots[T]
	for(var/obj/machinery/atmospherics/M in T)
		if(istype(M, was[1]) && M.dir == was[2])
			return TRUE
	return FALSE

/datum/bot_scenario/duty/pipe_sweep/proc/verdict()
	var/got = 0
	var/list/missing = list()
	for(var/turf/T as anything in slots)
		if(back(T))
			got++
		else
			missing += "[slots[T][1]]"
	log_line("sweep: [got] of [length(slots)] put back[length(missing) ? ", not: [english_list(missing)]" : ""]")
	return list(got, length(slots), missing)

/datum/bot_scenario/duty/pipe_sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/turf/T as anything in slots)
		if(!back(T))
			return BOT_GYM_PENDING
	verdict()
	return BOT_GYM_PASS

/datum/bot_scenario/duty/pipe_sweep/on_timeout()
	var/list/v = verdict()
	if(v[1] >= v[2] * 0.8)
		return BOT_GYM_PASS
	fail_reason = "[v[1]] of [v[2]] put back in [time_limit / 10]s; not: [english_list(v[3])]"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Floors a bomb took (goals/engineering_projects.dm /datum/bot_duty/lay_floors)
// ---------------------------------------------------------------------------------------------

/// Letters: z the floor tile that's damaged, y floor tiles lying to be had, B the engineer. A welder in the pack for damaged plating.
/datum/bot_scenario/duty/floor_wreck
	forbidden_tells = BM2_ENG_TELLS
	name = "unnamed"
	desc = "A tile of the hallway floor damaged by a blast. The engineer puts it right: a damaged tile prised up, damaged plating welded, a new tile laid."
	job = "Station Engineer"
	time_limit = 200 SECONDS
	kit_backpack = list(/obj/item/crowbar, /obj/item/weldingtool)
	layout = list(
		"############",
		"#B.........#",
		"#....z..y..#",
		"############")
	var/with_tiles = TRUE

/datum/bot_scenario/duty/floor_wreck/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/lay_floors")

/datum/bot_scenario/duty/floor_wreck/setup()
	if(with_tiles)
		for(var/turf/T in markers["y"])
			new /obj/item/stack/tile/plasteel(T, 20)

/// What the blast did
/datum/bot_scenario/duty/floor_wreck/proc/damage(turf/open/floor/T)
	return

/datum/bot_scenario/duty/floor_wreck/post_spawn()
	..()
	brain.diligence = 1
	// The blast happens now, with the crew about (the engineers' list only takes what happens while there's a crew)
	for(var/turf/T in markers["z"])
		damage(T)
	var/list/bad = GLOB.vars["bot_bad_floors"]
	if(islist(bad))
		for(var/turf/T in markers["z"])
			if(bad[T])
				bad[T]["notice"] = 0

/datum/bot_scenario/duty/floor_wreck/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/open/floor/F = first_marker("z")
	return (istype(F) && F.intact && !F.broken && !F.burnt) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/floor_wreck/scorched
	name = "floors: a scorched tile is prised up and a new one laid"
	desc = "A light blast scorched a floor tile. The engineer prises the damaged tile off with a crowbar (the broken plating, no tile) and lays a floor tile from the stack."

/datum/bot_scenario/duty/floor_wreck/scorched/damage(turf/open/floor/T)
	T.burn_tile()

/datum/bot_scenario/duty/floor_wreck/blown_off
	name = "floors: a tile blown off to bare plating gets a tile laid on it"
	desc = "A blast took a floor tile clean off, leaving bare plating in the hallway. The engineer lays a tile from the stack."

/datum/bot_scenario/duty/floor_wreck/blown_off/damage(turf/open/floor/T)
	T.make_plating()

/datum/bot_scenario/duty/floor_wreck/dented
	name = "floors: damaged plating is welded smooth and tiled over"
	desc = "A blast broke the tile and the plating under it. The engineer welds the dents out (a lit welder), then lays a tile."

/datum/bot_scenario/duty/floor_wreck/dented/damage(turf/open/floor/T)
	T.break_tile_to_plating()

/datum/bot_scenario/duty/floor_wreck/behind_window
	name = "floors: a tile it can only reach past a window is let go, not walked back to"
	desc = "Bare plating in a nook with a window on the side facing the room, and walls on the rest. The engineer can't reach it, so it drops it off the list instead of coming back every few minutes."
	time_limit = 60 SECONDS
	layout = list(
		"###########",
		"#B.....y.z#",
		"###########")
	var/went = FALSE

/datum/bot_scenario/duty/floor_wreck/behind_window/damage(turf/open/floor/T)
	new /obj/structure/window/reinforced(T, WEST)
	T.make_plating()

/datum/bot_scenario/duty/floor_wreck/behind_window/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/F = first_marker("z")
	if(get_dist(bot, F) <= 1)
		went = TRUE
	var/list/bad = GLOB.vars["bot_bad_floors"]
	if(went && !(F in bad) && !istype(brain.current_goal, text2path("/datum/bot_goal/fix_floor")))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/floor_wreck/behind_window/on_timeout()
	var/turf/F = first_marker("z")
	var/list/bad = GLOB.vars["bot_bad_floors"]
	fail_reason = went ? "still has the floor behind the window down as one to fix" : "never went for the floor"
	if(!(F in bad))
		fail_reason += " (it's off the list)"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/floor_wreck/no_tiles
	name = "floors: with no tiles in the room the engineer makes one from a sheet of metal"
	desc = "Bare plating where a tile was, and a stack of metal sheets lying about instead of tiles. The engineer makes tiles from the metal in the stack's menu and lays one."
	with_tiles = FALSE

/datum/bot_scenario/duty/floor_wreck/no_tiles/damage(turf/open/floor/T)
	T.make_plating()

/datum/bot_scenario/duty/floor_wreck/no_tiles/setup()
	..()
	for(var/turf/T in markers["y"])
		new /obj/item/stack/sheet/metal(T, 10)

/// Floors of the game's own kinds, each damaged one of four ways, and the engineer puts them right: the share that come out a sound floor is the measure.
/datum/bot_scenario/duty/floor_sweep
	forbidden_tells = BM2_ENG_TELLS
	name = "sweep floors: each of the game's tiled floors, scorched, cracked or blown off, and put right"
	desc = "Up to twelve kinds of tiled floor (every kind that comes from a tile in the game's list), each damaged in one of four ways, and the engineer puts them right. The 'sweep: X of Y' line is the measure."
	job = "Station Engineer"
	time_limit = 500 SECONDS
	max_goal_attempts = 200
	kit_backpack = list(/obj/item/crowbar, /obj/item/weldingtool)
	layout = list(
		"##################",
		"#B...............#",
		"#.z.z.z.z.z.z....#",
		"#.z.z.z.z.z.z....#",
		"#...........y....#",
		"##################")
	var/list/slots = list()

/datum/bot_scenario/duty/floor_sweep/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/lay_floors")

/datum/bot_scenario/duty/floor_sweep/setup()
	var/list/kinds = list()
	for(var/path in subtypesof(/turf/open/floor))
		var/turf/open/floor/F = path
		if(initial(F.floor_tile) && ispath(initial(F.floor_tile), /obj/item/stack/tile) && !(path in kinds) && !istype(path, /turf/open/floor/plating))
			kinds += path
	var/i = 0
	for(var/turf/T in markers["z"])
		if(++i > length(kinds))
			break
		var/turf/open/floor/F = T.ChangeTurf(kinds[i], list(/turf/open/space/basic, /turf/open/floor/plating), CHANGETURF_IGNORE_AIR)
		slots[F] = kinds[i]
	for(var/turf/T in markers["y"])
		new /obj/item/stack/tile/plasteel(T, 50)

/datum/bot_scenario/duty/floor_sweep/post_spawn()
	..()
	brain.diligence = 1
	var/i = 0
	for(var/turf/open/floor/F as anything in slots)
		switch(++i % 4)
			if(0)
				F.burn_tile()
			if(1)
				F.break_tile()
			if(2)
				F.make_plating()
			if(3)
				F.break_tile_to_plating()
	var/list/bad = GLOB.vars["bot_bad_floors"]
	if(islist(bad))
		for(var/turf/T as anything in bad)
			bad[T]["notice"] = 0
	log_line("sweep: [length(slots)] floors damaged")

/datum/bot_scenario/duty/floor_sweep/proc/floor_sound(turf/T)
	var/turf/open/floor/F = T
	return istype(F) && F.intact && !F.broken && !F.burnt

/datum/bot_scenario/duty/floor_sweep/proc/verdict()
	var/got = 0
	var/list/missing = list()
	for(var/turf/T as anything in slots)
		if(floor_sound(T))
			got++
		else
			missing += "[slots[T]]"
	log_line("sweep: [got] of [length(slots)] floors put right[length(missing) ? ", not: [english_list(missing)]" : ""]")
	return list(got, length(slots), missing)

/datum/bot_scenario/duty/floor_sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/turf/T as anything in slots)
		if(!floor_sound(T))
			return BOT_GYM_PENDING
	verdict()
	return BOT_GYM_PASS

/datum/bot_scenario/duty/floor_sweep/on_timeout()
	var/list/v = verdict()
	if(v[1] >= v[2] * 0.8)
		return BOT_GYM_PASS
	fail_reason = "[v[1]] of [v[2]] put right in [time_limit / 10]s; not: [english_list(v[3])]"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Cameras that are down (goals/engineering_projects.dm /datum/bot_duty/fix_cameras)
// ---------------------------------------------------------------------------------------------

/// Letters: o a camera, B the engineer.
/datum/bot_scenario/duty/camera_down
	forbidden_tells = BM2_ENG_TELLS
	name = "unnamed"
	desc = "A camera that's dead. The engineer opens its panel with a screwdriver, mends the wires with wirecutters (which switches it back on), and shuts the panel."
	job = "Station Engineer"
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/screwdriver, /obj/item/wirecutters)
	layout = list(
		"############",
		"#B.........#",
		"#.....o....#",
		"############")

/datum/bot_scenario/duty/camera_down/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/fix_cameras")

/datum/bot_scenario/duty/camera_down/setup()
	for(var/turf/T in markers["o"])
		var/obj/machinery/camera/C = place("o", new /obj/machinery/camera(T))
		kill(C)

/// How it went down
/datum/bot_scenario/duty/camera_down/proc/kill(obj/machinery/camera/C)
	C.toggle_cam(null, 0)

/datum/bot_scenario/duty/camera_down/post_spawn()
	..()
	brain.diligence = 1
	var/list/alarms = GLOB.vars["bot_wreck_alarms"]
	if(islist(alarms))
		for(var/obj/machinery/camera/C in placed["o"])
			alarms[REF(C)] = list("since" = world.time - 10 MINUTES, "notice" = 0)

/datum/bot_scenario/duty/camera_down/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/camera/C = first_placed("o")
	return (C && !QDELETED(C) && C.status && !C.panel_open) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/camera_down/switched_off
	name = "cameras: a camera that was switched off at the start of the shift is mended and shut up again"
	desc = "3% of the station's cameras start the shift off (camera.dm). The engineer mends one: panel open, wires mended, panel shut."

/datum/bot_scenario/duty/camera_down/smashed
	name = "cameras: a camera a blast broke (stat BROKEN, hurt) is mended and healed"
	desc = "A camera that was hit hard enough to break. The wires mended heals it (camera.dm wirecutter_act())."

/datum/bot_scenario/duty/camera_down/smashed/kill(obj/machinery/camera/C)
	C.obj_integrity = 5
	C.obj_break("bomb")

/datum/bot_scenario/duty/camera_down/working
	name = "cameras: a camera that's working is left alone"
	desc = "The wirecutters would switch a working camera off, so an engineer doesn't touch one. Passes after fifteen seconds with the camera still on."
	time_limit = 20 SECONDS

/datum/bot_scenario/duty/camera_down/working/kill(obj/machinery/camera/C)
	return

/datum/bot_scenario/duty/camera_down/working/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/camera/C = first_placed("o")
	if(!C?.status || C.panel_open || goal_attempts)
		fail_reason = "went at a working camera"
		return BOT_GYM_FAIL
	return world.time > start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A room of cameras, some switched off and some smashed: the share the engineer gets back on is the measure.
/datum/bot_scenario/duty/camera_sweep
	forbidden_tells = BM2_ENG_TELLS
	name = "sweep cameras: a room of cameras switched off or smashed, and the engineer mends them"
	desc = "Twelve cameras along the walls, half of them switched off and half smashed. The 'sweep: X of Y' line is how many are working again with their panels shut."
	job = "Station Engineer"
	time_limit = 300 SECONDS
	max_goal_attempts = 100
	kit_backpack = list(/obj/item/screwdriver, /obj/item/wirecutters)
	layout = list(
		"####################",
		"#B.................#",
		"#.o..o..o..o..o..o.#",
		"#..................#",
		"#.o..o..o..o..o..o.#",
		"####################")

/datum/bot_scenario/duty/camera_sweep/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/fix_cameras")

/datum/bot_scenario/duty/camera_sweep/setup()
	var/i = 0
	for(var/turf/T in markers["o"])
		var/obj/machinery/camera/C = place("o", new /obj/machinery/camera(T))
		if(++i % 2)
			C.toggle_cam(null, 0)
		else
			C.obj_integrity = 5
			C.obj_break("bomb")

/datum/bot_scenario/duty/camera_sweep/post_spawn()
	..()
	brain.diligence = 1
	var/list/alarms = GLOB.vars["bot_wreck_alarms"]
	if(islist(alarms))
		for(var/obj/machinery/camera/C in placed["o"])
			alarms[REF(C)] = list("since" = world.time - 10 MINUTES, "notice" = 0)
	log_line("sweep: [length(placed["o"])] cameras down")

/datum/bot_scenario/duty/camera_sweep/proc/working()
	. = 0
	for(var/obj/machinery/camera/C in placed["o"])
		if(!QDELETED(C) && C.status && !C.panel_open)
			.++

/datum/bot_scenario/duty/camera_sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(working() >= length(placed["o"]))
		log_line("sweep: [working()] of [length(placed["o"])] working again")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/camera_sweep/on_timeout()
	log_line("sweep: [working()] of [length(placed["o"])] working again")
	if(working() >= length(placed["o"]) * 0.8)
		return BOT_GYM_PASS
	fail_reason = "[working()] of [length(placed["o"])] mended in [time_limit / 10]s"
	return BOT_GYM_FAIL

/// The cameras the map starts the shift with dead: a measure of what the engineers have to do in the first minutes (the batch summaries'
/// "cameras broken a minute in"). Run on the real maps: MAP=hippiestation, MAP=metastation.
/datum/bot_scenario/cameras_at_start
	name = "cameras: how many of the station's cameras start the shift dead, and where (a count, never fails)"
	desc = "Counts the dead cameras on the station z-levels as the map loads them, and the engineers' duty finds the nearest from the middle of the station."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B.G#",
		"#####")

/datum/bot_scenario/cameras_at_start/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/total = 0
	var/dead = 0
	var/list/where = list()
	for(var/obj/machinery/camera/C as anything in GLOB.cameranet.cameras)
		if(QDELETED(C) || !is_station_level(C.z))
			continue
		total++
		if(!C.status)
			dead++
			where += "[get_area_name(C, TRUE)]"
	log_line("[dead] of [total] cameras on the station start dead: [english_list(where)]")
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Doors a bomb took (goals/engineering_projects.dm /datum/bot_duty/finish_doors)
// ---------------------------------------------------------------------------------------------

/// Letters: d the doorway (in a wall across the room), e airlock electronics lying about, q metal sheets, B the engineer.
/datum/bot_scenario/duty/door_wreck
	forbidden_tells = BM2_ENG_TELLS
	name = "unnamed"
	desc = "A doorway with its airlock destroyed: the frame stands in it, wired, with no electronics. The engineer brings electronics, sets them for the access the door had, puts them in and screws the door shut."
	job = "Station Engineer"
	time_limit = 240 SECONDS
	kit_backpack = list(/obj/item/wrench, /obj/item/screwdriver, /obj/item/stack/cable_coil)
	layout = list(
		"############",
		"#B....#....#",
		"#.....d....#",
		"#..e..#..q.#",
		"############")
	var/door_type = /obj/machinery/door/airlock/medical
	var/list/access_before
	var/with_metal = FALSE

/datum/bot_scenario/duty/door_wreck/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/finish_doors")

/datum/bot_scenario/duty/door_wreck/setup()
	for(var/turf/T in markers["e"])
		place("e", new /obj/item/electronics/airlock(T))
	if(with_metal)
		for(var/turf/T in markers["q"])
			new /obj/item/stack/sheet/metal(T, 10)
	for(var/turf/T in markers["d"])
		wreck(T)

/// The airlock that stood there goes
/datum/bot_scenario/duty/door_wreck/proc/wreck(turf/T)
	// What its access is, read off one that's been asked; the door that's destroyed hasn't been used, so nothing's made its access up yet
	var/obj/machinery/door/airlock/template = new door_type(null)
	template.gen_access()
	access_before = length(template.req_access) ? template.req_access.Copy() : (length(template.req_one_access) ? template.req_one_access.Copy() : list())
	qdel(template)
	var/obj/machinery/door/airlock/door = new door_type(T)
	door.deconstruct(FALSE)

/datum/bot_scenario/duty/door_wreck/post_spawn()
	..()
	brain.diligence = 1
	var/list/alarms = GLOB.vars["bot_wreck_alarms"]
	if(islist(alarms))
		for(var/obj/structure/door_assembly/DA in first_marker("d"))
			alarms[REF(DA)] = list("since" = world.time - 10 MINUTES, "notice" = 0)

/datum/bot_scenario/duty/door_wreck/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/airlock/door = locate() in first_marker("d")
	if(!door)
		return BOT_GYM_PENDING
	var/list/now = length(door.req_access) ? door.req_access : door.req_one_access
	if(length(access_before) && !(length(now) == length(access_before)))
		fail_reason = "the new door's access isn't the old one's ([length(now)] against [length(access_before)])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/door_wreck/medical
	name = "doors: a destroyed medical airlock is put back with the access it had"
	desc = "A bomb destroyed a Medbay airlock. The engineer takes airlock electronics, sets them to the Medbay's access (the panel's buttons), puts them in the frame and screws it shut: the new door has the old door's access."

/datum/bot_scenario/duty/door_wreck/engine
	name = "doors: a destroyed engineering airlock is put back with its access, a two-key one"
	desc = "As the medical one but an engineering airlock, whose access is a list."
	door_type = /obj/machinery/door/airlock/engineering

/// A frame nobody wired, or anchored: from the stack's menu, if need be
/datum/bot_scenario/duty/door_wreck/bare_doorway
	name = "doors: a doorway with nothing in it gets a frame from four sheets of metal, a wrench, wire, electronics and a screwdriver"
	desc = "A gap in the wall where a door ought to be, with sheets of metal, electronics and cable about. The engineer makes the frame on the tile from the stack's menu, steps off, wrenches it down, wires it, puts the electronics in, screws it shut."
	with_metal = TRUE

/datum/bot_scenario/duty/door_wreck/bare_doorway/wreck(turf/T)
	access_before = list()

/datum/bot_scenario/duty/door_wreck/bare_doorway/post_spawn()
	..()
	// Not a frame to be found: a doorway the project means a door for
	var/datum/bot_duty/D = bot_duty_of(duty_type)
	if(D)
		brain.gym_duties = list(D.type)

/datum/bot_scenario/duty/door_wreck/bare_doorway/issue_goal()
	var/datum/bot_goal/build = text2path("/datum/bot_goal/build_airlock")
	if(!build)
		log_line("no such goal")
		return
	goal_attempts++
	if(brain.assign_goal(new build(first_marker("d"), null)))
		log_line("sent to put a door in the doorway (attempt [goal_attempts])")

/// Frames from the game's own list: every kind of airlock assembly, destroyed airlock of each kind put back
/datum/bot_scenario/duty/door_sweep
	forbidden_tells = BM2_ENG_TELLS
	name = "sweep doors: each of the game's airlock kinds, destroyed in a doorway, and put back with its access"
	desc = "Up to twelve airlock kinds picked from the game's list (the first twelve of subtypesof airlock with an assembly), each destroyed in its own doorway of a long wall, and the engineer puts each back. The 'sweep: X of Y' line is the measure."
	job = "Station Engineer"
	time_limit = 500 SECONDS
	max_goal_attempts = 200
	kit_backpack = list(/obj/item/wrench, /obj/item/screwdriver, /obj/item/stack/cable_coil)
	layout = list(
		"#######################",
		"#B....................#",
		"#.....................#",
		"#.d.d.d.d.d.d.d.d.d.d.#",
		"#.....................#",
		"#...e.....e.....e.....#",
		"#######################")
	var/list/slots = list() //turf -> list(path, access)
	var/stride = 1
	var/offset = 0

/datum/bot_scenario/duty/door_sweep/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/finish_doors")

/datum/bot_scenario/duty/door_sweep/setup()
	var/list/kinds = list()
	for(var/path in subtypesof(/obj/machinery/door/airlock))
		var/obj/machinery/door/airlock/A = path
		if(initial(A.assemblytype) && !(path in kinds) && !ispath(path, /obj/machinery/door/airlock/external))
			kinds += path
	var/list/picked = list()
	var/at = 1 + offset
	while(at <= length(kinds) && length(picked) < 10)
		picked += kinds[at]
		at += max(1, stride)
	for(var/turf/T in markers["e"])
		for(var/i in 1 to 4)
			new /obj/item/electronics/airlock(T)
	var/i = 0
	for(var/turf/T in markers["d"])
		if(++i > length(picked))
			break
		var/door_path = picked[i]
		var/obj/machinery/door/airlock/template = new door_path(null)
		template.gen_access()
		slots[T] = list(door_path, length(template.req_access) ? template.req_access.Copy() : (length(template.req_one_access) ? template.req_one_access.Copy() : list()))
		qdel(template)
		var/obj/machinery/door/airlock/door = new door_path(T) //never used, so its access isn't made up yet
		door.deconstruct(FALSE)

/datum/bot_scenario/duty/door_sweep/post_spawn()
	..()
	brain.diligence = 1
	var/list/alarms = GLOB.vars["bot_wreck_alarms"]
	if(islist(alarms))
		for(var/turf/T as anything in slots)
			for(var/obj/structure/door_assembly/DA in T)
				alarms[REF(DA)] = list("since" = world.time - 10 MINUTES, "notice" = 0)
	log_line("sweep: [length(slots)] airlocks destroyed")

/// Whether this doorway has an airlock again, with the access its old one had
/datum/bot_scenario/duty/door_sweep/proc/back(turf/T)
	var/obj/machinery/door/airlock/door = locate() in T
	if(!door)
		return FALSE
	var/list/was = slots[T][2]
	var/list/now = length(door.req_access) ? door.req_access : door.req_one_access
	return length(now) == length(was)

/datum/bot_scenario/duty/door_sweep/proc/verdict()
	var/got = 0
	var/list/missing = list()
	for(var/turf/T as anything in slots)
		if(back(T))
			got++
		else
			missing += "[slots[T][1]]"
	log_line("sweep: [got] of [length(slots)] airlocks back with their access[length(missing) ? ", not: [english_list(missing)]" : ""]")
	return list(got, length(slots), missing)

/datum/bot_scenario/duty/door_sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!length(slots))
		fail_reason = "nothing was laid out"
		return BOT_GYM_FAIL
	for(var/turf/T as anything in slots)
		if(!back(T))
			return BOT_GYM_PENDING
	verdict()
	return BOT_GYM_PASS

/datum/bot_scenario/duty/door_sweep/on_timeout()
	var/list/v = verdict()
	if(v[1] >= v[2] * 0.8)
		return BOT_GYM_PASS
	fail_reason = "[v[1]] of [v[2]] back in [time_limit / 10]s; not: [english_list(v[3])]"
	return BOT_GYM_FAIL

/// What the maps start with: door frames with nothing in them, and where (a count, never fails; the batch summaries said 3 on Hippie's)
/datum/bot_scenario/door_frames_at_start
	name = "doors: how many empty door frames the station's map starts with, and where (a count, never fails)"
	desc = "Counts the door assemblies on the station z-levels as the map loads them."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B.G#",
		"#####")

/datum/bot_scenario/door_frames_at_start/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/where = list()
	for(var/obj/structure/door_assembly/DA as anything in bot_instances_of(/obj/structure/door_assembly))
		if(!QDELETED(DA) && is_station_level(DA.z))
			where += "[DA.name] in [get_area_name(DA, TRUE)] ([DA.x],[DA.y]) state [DA.state] anchored [DA.anchored]"
	log_line("[length(where)] door frames on the station at the start: [english_list(where)]")
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Telecomms (goals/engineering_projects.dm /datum/bot_duty/telecomms_upkeep)
// ---------------------------------------------------------------------------------------------

/// Letters: t the telecomms server, B the engineer.
/datum/bot_scenario/duty/telecomms_off
	forbidden_tells = BM2_ENG_TELLS
	name = "telecomms: a server switched off at its panel is switched back on with a multitool"
	desc = "Somebody switched a telecomms server off (a multitool, Power Status). The engineer takes a multitool, goes to it and presses the Power Status link: the machine's own Topic() switches it on."
	job = "Station Engineer"
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/multitool)
	layout = list(
		"############",
		"#B.........#",
		"#.....Q....#",
		"############")

/datum/bot_scenario/duty/telecomms_off/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/telecomms_upkeep")

/datum/bot_scenario/duty/telecomms_off/setup()
	for(var/turf/T in markers["Q"])
		var/obj/machinery/telecomms/server/S = place("Q", new /obj/machinery/telecomms/server(T))
		S.toggled = FALSE
		S.update_power()

/datum/bot_scenario/duty/telecomms_off/post_spawn()
	..()
	brain.diligence = 1
	var/list/alarms = GLOB.vars["bot_wreck_alarms"]
	if(islist(alarms))
		for(var/obj/machinery/telecomms/S in placed["Q"])
			alarms[REF(S)] = list("since" = world.time - 10 MINUTES, "notice" = 0)

/datum/bot_scenario/duty/telecomms_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/telecomms/S = first_placed("Q")
	return (S && !QDELETED(S) && S.toggled) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/telecomms_off/release_run()
	for(var/obj/machinery/telecomms/S in placed["Q"])
		qdel(S)

/// The message monitor console joins GLOB.telecomms_list too. Shift batches of 2026-11-28 caught about 20 bot exceptions a
/// shift from the engineers' look reading `toggled` off it ("undefined variable /obj/machinery/computer/message_monitor/var/toggled").
/datum/bot_scenario/duty/telecomms_off/beside_monitor
	name = "telecomms: a message monitor console in the list doesn't stop the engineer switching the server back on"
	desc = "A message monitor console goes into the telecomms list ahead of the switched-off server. The engineer's look goes past it and switches the server on."
	layout = list(
		"############",
		"#B.....M...#",
		"#.....Q....#",
		"############")

/datum/bot_scenario/duty/telecomms_off/beside_monitor/setup()
	for(var/turf/T in markers["M"])
		var/obj/machinery/computer/message_monitor/C = place("M", new /obj/machinery/computer/message_monitor(T))
		GLOB.telecomms_list -= C
		GLOB.telecomms_list.Insert(1, C)
	..()

/datum/bot_scenario/duty/telecomms_off/beside_monitor/release_run()
	for(var/obj/machinery/computer/message_monitor/C in placed["M"])
		qdel(C)
	..()

/datum/bot_scenario/duty/telecomms_off/is_on
	name = "telecomms: a server that's on is left alone (a multitool would switch it off)"
	desc = "The server's on. The engineer has nothing to do there and never goes for it. Passes after fifteen seconds."
	time_limit = 20 SECONDS

/datum/bot_scenario/duty/telecomms_off/is_on/setup()
	for(var/turf/T in markers["Q"])
		place("Q", new /obj/machinery/telecomms/server(T))

/datum/bot_scenario/duty/telecomms_off/is_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/telecomms/S = first_placed("Q")
	if(!S?.toggled || goal_attempts)
		fail_reason = "went at a server that was on"
		return BOT_GYM_FAIL
	return world.time > start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Firelocks a bomb took (goals/engineering_projects.dm /datum/bot_duty/finish_firelocks)
// ---------------------------------------------------------------------------------------------

/// Letters: o the doorway, e firelock electronics, B the engineer.
/datum/bot_scenario/duty/firelock_wreck
	forbidden_tells = BM2_ENG_TELLS
	name = "unnamed"
	desc = "A hallway's firelock destroyed: its frame stands in the doorway, cover plate off. The engineer pries the plate back in (crowbar) and bolts it down (wrench): the firelock's back."
	job = "Station Engineer"
	time_limit = 180 SECONDS
	kit_backpack = list(/obj/item/crowbar, /obj/item/wrench, /obj/item/stack/cable_coil)
	layout = list(
		"############",
		"#B....#....#",
		"#.....o....#",
		"#..e..#....#",
		"############")
	var/door_type = /obj/machinery/door/firedoor
	var/step_wanted = 0

/datum/bot_scenario/duty/firelock_wreck/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/finish_firelocks")

/datum/bot_scenario/duty/firelock_wreck/setup()
	for(var/turf/T in markers["e"])
		new /obj/item/electronics/firelock(T)
	for(var/turf/T in markers["o"])
		var/obj/machinery/door/firedoor/D = new door_type(T)
		D.deconstruct(FALSE)
		var/obj/structure/firelock_frame/F = locate() in T
		if(step_wanted && F)
			F.constructionStep = step_wanted
			F.update_icon()

/datum/bot_scenario/duty/firelock_wreck/post_spawn()
	..()
	brain.diligence = 1
	var/list/alarms = GLOB.vars["bot_wreck_alarms"]
	if(islist(alarms))
		for(var/obj/structure/firelock_frame/F in first_marker("o"))
			alarms[REF(F)] = list("since" = world.time - 10 MINUTES, "notice" = 0)

/datum/bot_scenario/duty/firelock_wreck/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (locate(/obj/machinery/door/firedoor) in first_marker("o")) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/firelock_wreck/destroyed
	name = "firelocks: a destroyed firelock's frame gets its cover plate prised in and is bolted down"
	desc = "The usual frame a bomb leaves: the cover plate's off and the wires show. A crowbar for the plate, a wrench for the bolts."

/datum/bot_scenario/duty/firelock_wreck/heavy
	name = "firelocks: a destroyed heavy firelock comes back heavy"
	desc = "A heavy firelock's frame is reinforced already: it comes back a heavy firelock."
	door_type = /obj/machinery/door/firedoor/heavy

/datum/bot_scenario/duty/firelock_wreck/gutted
	name = "firelocks: a frame with its wires pulled gets five lengths of cable, then the plate and the bolts"
	desc = "A frame further gone (somebody took its wires): the engineer wires it first."
	step_wanted = 3 //BOT_FIRELOCK_GUTTED

/datum/bot_scenario/duty/firelock_wreck/no_circuit
	name = "firelocks: a frame with no circuit board gets electronics, wires, the plate and the bolts"
	desc = "A frame stripped of its circuit: electronics from where they lie, then cable, the plate and the bolts."
	step_wanted = 4 //BOT_FIRELOCK_NOCIRCUIT

/// What the maps start with: firelock frames with no firelock (a count, never fails)
/datum/bot_scenario/firelock_frames_at_start
	name = "firelocks: how many firelock frames the station's map starts with (a count, never fails)"
	desc = "Counts the firelock frames on the station z-levels as the map loads them."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B.G#",
		"#####")

/datum/bot_scenario/firelock_frames_at_start/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/frames = 0
	for(var/obj/structure/firelock_frame/F as anything in bot_instances_of(/obj/structure/firelock_frame))
		if(!QDELETED(F) && is_station_level(F.z))
			frames++
	log_line("[frames] firelock frames on the station at the start")
	return BOT_GYM_PASS

/datum/bot_scenario/duty/machine_wreck/cracked_vendor
	name = "rebuild: a cracked vending machine is taken apart with a screwdriver and a crowbar and put together sound"
	desc = "A vending machine a blast cracked (stat BROKEN, its stock spilt) still stands. The engineer unscrews the panel, prises it apart into its frame, board and parts, and puts them back together: the new one's sound."
	machine_type = /obj/machinery/vending/cola

/datum/bot_scenario/duty/machine_wreck/cracked_vendor/wreck(obj/machinery/M, turf/T)
	M.obj_break("bomb")

/datum/bot_scenario/duty/machine_wreck/cracked_vendor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/M = locate(machine_type) in first_marker("M")
	return (M && !QDELETED(M) && !(M.stat & BROKEN)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/machine_wreck/cracked_lathe
	name = "rebuild: a cracked autolathe is taken apart and put together sound"
	desc = "As the cracked vending machine, with an autolathe, which has more parts to put back."
	machine_type = /obj/machinery/autolathe

/datum/bot_scenario/duty/machine_wreck/cracked_lathe/wreck(obj/machinery/M, turf/T)
	M.stat |= BROKEN

/datum/bot_scenario/duty/machine_wreck/cracked_lathe/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/M = locate(machine_type) in first_marker("M")
	return (M && !QDELETED(M) && !(M.stat & BROKEN)) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A walk round the station's wiring (goals/engineering_projects.dm /datum/bot_duty/wiring_walk)
// ---------------------------------------------------------------------------------------------

/// Letters: a APCs in different rooms (the arena's rooms are the arena: so far apart), B the engineer.
/datum/bot_scenario/duty/wiring_walk
	forbidden_tells = BM2_ENG_TELLS
	name = "rounds: an engineer with nothing broken walks round three APCs and a telecomms machine, a look at each"
	desc = "A keen engineer on a quiet shift. It walks out to three APCs along the walls and a telecomms server, stopping at each."
	job = "Station Engineer"
	time_limit = 180 SECONDS
	layout = list(
		"##############################",
		"#B...........................#",
		"#............................#",
		"#a.........Q.........a.......#",
		"#............................#",
		"#...........a................#",
		"##############################")
	var/list/visited = list()

/datum/bot_scenario/duty/wiring_walk/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/wiring_walk")

/datum/bot_scenario/duty/wiring_walk/setup()
	for(var/turf/T in markers["a"])
		var/obj/machinery/power/apc/A = place("a", bot_gym_mapped_apc(T))
		A.update()
	for(var/turf/T in markers["Q"])
		place("Q", new /obj/machinery/telecomms/server(T))

/datum/bot_scenario/duty/wiring_walk/post_spawn()
	..()
	brain.diligence = 1
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP))

/datum/bot_scenario/duty/wiring_walk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/atom/A in (placed["a"] + placed["Q"]))
		if(get_dist(bot, A) <= 2)
			visited[A] = TRUE
	return length(visited) >= length(placed["a"]) + length(placed["Q"]) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/wiring_walk/release_run()
	for(var/obj/machinery/telecomms/S in placed["Q"])
		qdel(S)

// ---------------------------------------------------------------------------------------------
// On the real map: what a blast does to Engineering, and what an engineer with a real ID can find to mend it
// ---------------------------------------------------------------------------------------------

/// Run on the real maps (MAP=hippiestation, MAP=metastation, MAP=boxstation), alone. The engineer is put down in the station's main
/// Engineering room with the Station Engineer's own access, and a camera, the APC, a firelock, a machine and a pipe in the room are
/// destroyed, two floor tiles taken up. It goes for the supplies where the map keeps them (boards, cell, cable, glass, sheets, tools in
/// lockers and vendors it has to walk to and open), so what's missing on a map shows here. The log lists what was and wasn't put right.
/datum/bot_scenario/duty/station_repairs
	forbidden_tells = BM2_ENG_TELLS
	name = "station: an engineer in the real Engineering room mends a camera, the APC, a firelock, a machine, a pipe and two floor tiles a blast took (a measure)"
	desc = "As on the real station: the job's own outfit and ID, the map's own lockers and vendors for parts. The log lists what was mended in nine minutes and what wasn't (a destroyed firelock can cut a hall off from the rest, and an APC behind a door the ID doesn't open stays: that is the map). Passes if it mended anything."
	job = "Station Engineer"
	time_limit = 540 SECONDS
	max_goal_attempts = 400
	station_wide = TRUE
	layout = list(
		"#####",
		"#B.G#",
		"#####")
	var/list/duty_names = list("/datum/bot_duty/apc_upkeep", "/datum/bot_duty/fix_cameras", "/datum/bot_duty/finish_firelocks", "/datum/bot_duty/finish_doors", "/datum/bot_duty/fit_pipes", "/datum/bot_duty/rebuild_machines", "/datum/bot_duty/lay_floors")
	var/obj/machinery/camera/camera
	var/obj/machinery/power/apc/apc
	var/turf/firelock_at
	var/turf/machine_at
	var/machine_path
	var/turf/pipe_at
	var/pipe_path
	var/list/turf/floors = list()
	var/area/room
	/// Laid out: the outfit's put on with pauses, and the judging runs meanwhile
	var/laid_out = FALSE
	/// A destroyed firelock's frame can shut a hall off from the rest of the room: the first variant does it, the second doesn't
	var/with_firelock = TRUE

/datum/bot_scenario/duty/station_repairs/post_spawn()
	..()
	try
		lay_out()
	catch(var/exception/e)
		log_line("laying it out failed: [e.name] at [e.file]:[e.line]")

/datum/bot_scenario/duty/station_repairs/proc/lay_out()
	brain.diligence = 1
	// The Engineering room, the biggest area of its kind
	var/best = 0
	for(var/area/A in GLOB.sortedAreas)
		if(!istype(A, /area/engine/engineering))
			continue
		var/size = 0
		for(var/turf/T in A)
			size++
		if(size > best)
			best = size
			room = A
	if(!room)
		log_line("no Engineering room on this map")
		return
	var/list/free = list()
	for(var/turf/open/floor/T in room)
		if(!T.density && !(locate(/obj/structure) in T) && !(locate(/obj/machinery) in T))
			free += T
	// What the job puts on an engineer: its belt of tools, gloves, bag and ID with the access
	var/datum/job/engineer = SSjob.GetJob("Station Engineer")
	bot.equipOutfit(engineer.outfit)
	var/obj/item/card/id/card = bot.get_idcard()
	if(card)
		card.registered_name = bot.real_name
		card.assignment = "Station Engineer"
	// Not just anywhere in the room: the biggest area takes in the engine chamber behind its shutters, where a bot dropped has no lawful way
	// out. A spot the engineer's ID gets from to both the room's APC and one of its cameras: where people work from.
	var/turf/start
	var/list/spots = shuffle(free.Copy())
	var/tried = 0
	for(var/turf/T as anything in spots)
		if(++tried > 40)
			break
		bot.forceMove(T)
		var/apc_ok = FALSE
		var/camera_ok = FALSE
		for(var/obj/machinery/power/apc/A as anything in GLOB.apcs_list)
			if(get_area(A) == room && brain.can_walk_lawfully_to(A))
				apc_ok = TRUE
				break
		for(var/obj/machinery/camera/C in room)
			if(C.status && brain.can_walk_lawfully_to(C))
				camera_ok = TRUE
				break
		if(apc_ok && camera_ok)
			start = T
			break
	if(!start)
		start = pick(free)
	bot.forceMove(start)
	if(!bot.gloves) //an engineer has its insulated gloves on by the time anything's blown up (goals/engineer_gear.dm)
		bot.equip_to_slot_or_del(new /obj/item/clothing/gloves/color/yellow(bot), ITEM_SLOT_GLOVES)
	for(var/obj/machinery/camera/C in room)
		if(C.status && brain.can_walk_lawfully_to(C))
			camera = C
			break
	camera?.toggle_cam(null, 0)
	for(var/obj/machinery/power/apc/A as anything in GLOB.apcs_list)
		if(get_area(A) == room && brain.can_walk_lawfully_to(A)) //the engine room's own APC is behind the radiation shutters: not a way the engineer's ID goes
			apc = A
			break
	apc?.deconstruct(FALSE)
	if(apc)
		log_line("APC [apc] at [apc.x],[apc.y] trouble [call("/proc/bot_apc_trouble")(apc)], gloves [brain.wears_insulated_gloves()], bad air [brain.in_bad_air(apc)], lawful [brain.can_walk_lawfully_to(apc)], needs allowed [apc.allowed(bot)]")
	for(var/obj/machinery/door/firedoor/F in room)
		if(!with_firelock || !brain.can_walk_lawfully_to(F))
			continue
		firelock_at = get_turf(F)
		F.deconstruct(FALSE)
		break
	for(var/obj/machinery/M in room)
		if(length(M.component_parts) && !istype(M, /obj/machinery/power) && !istype(M, /obj/machinery/atmospherics) && !istype(M, /obj/machinery/door) && !istype(M, /obj/machinery/computer) && brain.can_walk_lawfully_to(M))
			var/turf/where = get_turf(M)
			var/path = M.type
			M.deconstruct(FALSE)
			if(!(locate(/obj/structure/frame) in where)) //some leave nothing to rebuild (a machine with no parts): not this
				continue
			machine_at = where
			machine_path = path
			break
	for(var/obj/machinery/atmospherics/pipe/simple/P in room)
		if(!brain.can_walk_lawfully_to(P))
			continue
		pipe_at = get_turf(P)
		pipe_path = P.type
		P.deconstruct(FALSE)
		break
	var/i = 0
	for(var/turf/open/floor/T in free)
		if(T == start || get_dist(T, start) > 8 || T.type == /turf/open/floor/plating)
			continue
		T.make_plating()
		floors += T
		if(++i >= 2)
			break
	var/list/alarms = GLOB.vars["bot_wreck_alarms"]
	if(islist(alarms))
		for(var/obj/machinery/camera/C in room)
			alarms[REF(C)] = list("since" = world.time - 10 MINUTES, "notice" = 0)
		for(var/obj/structure/frame/F in room)
			alarms[REF(F)] = list("since" = world.time - 10 MINUTES, "notice" = 0)
		for(var/obj/item/pipe/P in room)
			alarms[REF(P)] = list("since" = world.time - 10 MINUTES, "notice" = 0)
		for(var/obj/structure/firelock_frame/F in room)
			alarms[REF(F)] = list("since" = world.time - 10 MINUTES, "notice" = 0)
		if(apc)
			alarms[REF(apc)] = list("since" = world.time - 10 MINUTES, "notice" = 0)
	var/list/bad = GLOB.vars["bot_bad_floors"]
	if(islist(bad))
		for(var/turf/T as anything in bad)
			bad[T]["notice"] = 0
	// Out of the arena's rules (the finders keep to the area the bot stands in for a gym bot, and it walks from room to room): the engineer
	// works as on the station, by what its ID reaches. A scripted bot with no goal still only runs its reflexes and what the scenario asks.
	brain.gym_run = null
	laid_out = TRUE
	log_line("in [room] at [start.x],[start.y]: camera [camera ? "down" : "none"], APC [apc ? "smashed" : "none"], firelock [firelock_at ? "destroyed" : "none"], machine [machine_path ? "[machine_path] destroyed" : "none"], pipe [pipe_at ? "destroyed" : "none"], [length(floors)] floor tiles up")

/datum/bot_scenario/duty/station_repairs/issue_goal()
	for(var/name in duty_names)
		var/duty_path = text2path(name)
		var/datum/bot_duty/D = duty_path ? bot_duty_of(duty_path) : null
		if(D?.try_start(brain))
			goal_attempts++
			log_line("[D.name]: started on [brain.current_goal ? brain.current_goal.type : "it"] (attempt [goal_attempts]/[max_goal_attempts])")
			return

/datum/bot_scenario/duty/station_repairs/proc/mark(list/done, list/undone, ok, what)
	if(ok)
		done += what
	else
		undone += what

/datum/bot_scenario/duty/station_repairs/proc/report()
	var/list/done = list()
	var/list/undone = list()
	if(camera)
		mark(done, undone, camera.status, "camera")
	if(apc)
		var/obj/machinery/power/apc/new_apc = locate() in room
		mark(done, undone, !QDELETED(new_apc) && !(new_apc.stat & BROKEN) && new_apc.cell && new_apc.operating, "APC")
	if(firelock_at)
		mark(done, undone, locate(/obj/machinery/door/firedoor) in firelock_at, "firelock")
	if(machine_at)
		mark(done, undone, locate(machine_path) in machine_at, "machine")
	if(pipe_at)
		mark(done, undone, locate(pipe_path) in pipe_at, "pipe")
	var/tiles = 0
	for(var/turf/open/floor/T as anything in floors)
		if(T.intact && !T.broken && !T.burnt)
			tiles++
	mark(done, undone, tiles >= length(floors), "floor tiles ([tiles] of [length(floors)])")
	return list(done, undone)

/datum/bot_scenario/duty/station_repairs/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!laid_out)
		return BOT_GYM_PENDING
	if(!room)
		fail_reason = "no Engineering room on this map"
		return BOT_GYM_FAIL
	var/list/r = report()
	if(!length(r[2]))
		log_line("mended: [english_list(r[1])]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// A measure (what the map lets one engineer do in nine minutes), not a verdict: it only fails if nothing could be laid out, or it mended nothing.
/datum/bot_scenario/duty/station_repairs/on_timeout()
	var/list/r = report()
	log_line("mended: [length(r[1]) ? english_list(r[1]) : "nothing"]; not: [english_list(r[2])]")
	if(!length(r[1]))
		fail_reason = "mended nothing of [length(r[2])]; not: [english_list(r[2])]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/station_repairs/no_firelock
	name = "station: an engineer in the real Engineering room mends a camera, the APC, a machine, a pipe and two floor tiles a blast took, no firelock (a measure)"
	desc = "As the one with a firelock, without the destroyed firelock whose frame can cut a hall off from the rest of the room."
	with_firelock = FALSE

// ---------------------------------------------------------------------------------------------
// Fire alarms that are broken (goals/engineering_projects.dm /datum/bot_duty/fix_firealarms)
// ---------------------------------------------------------------------------------------------

/// Letters: o a fire alarm, e a fire alarm circuit lying about, B the engineer.
/datum/bot_scenario/duty/firealarm_down
	forbidden_tells = BM2_ENG_TELLS
	name = "unnamed"
	desc = "A fire alarm that's wrong. The engineer goes through the alarm's own build stages: the panel, the wires, the destroyed circuit, a new one, cable, the panel shut."
	job = "Station Engineer"
	time_limit = 240 SECONDS
	kit_backpack = list(/obj/item/screwdriver, /obj/item/wirecutters, /obj/item/crowbar, /obj/item/stack/cable_coil)
	layout = list(
		"############",
		"#B.........#",
		"#.....o..eu#",
		"############")

/datum/bot_scenario/duty/firealarm_down/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/fix_firealarms")

/datum/bot_scenario/duty/firealarm_down/setup()
	for(var/turf/T in markers["e"])
		new /obj/item/electronics/firealarm(T)
	for(var/turf/T in markers["u"]) //no multitool in the pack: one's fetched for the detector
		new /obj/item/multitool(T)
	for(var/turf/T in markers["o"])
		var/obj/machinery/firealarm/F = place("o", new /obj/machinery/firealarm(T))
		break_it(F)

/datum/bot_scenario/duty/firealarm_down/proc/break_it(obj/machinery/firealarm/F)
	return

/datum/bot_scenario/duty/firealarm_down/post_spawn()
	..()
	brain.diligence = 1
	var/list/alarms = GLOB.vars["bot_wreck_alarms"]
	if(islist(alarms))
		for(var/obj/machinery/firealarm/F in placed["o"])
			alarms[REF(F)] = list("since" = world.time - 10 MINUTES, "notice" = 0)

/datum/bot_scenario/duty/firealarm_down/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/firealarm/F = first_placed("o")
	return (F && !QDELETED(F) && !(F.stat & BROKEN) && F.buildstage == 2 && F.detecting && !F.panel_open) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/firealarm_down/cracked
	name = "fire alarms: a cracked fire alarm gets its destroyed circuit pulled and a new one, cable and the panel shut"
	desc = "A blast cracked the alarm (stat BROKEN). Screwdriver, wirecutters, crowbar (the destroyed circuit comes out and the break's mended), a circuit from where it lies, five cable, the screwdriver."

/datum/bot_scenario/duty/firealarm_down/cracked/break_it(obj/machinery/firealarm/F)
	F.obj_break("bomb")

/datum/bot_scenario/duty/firealarm_down/detector_off
	name = "fire alarms: a fire alarm with its detector disconnected is reconnected with a multitool"
	desc = "Somebody put a multitool to the alarm's panel and disconnected its detector, so it never sees a fire. The engineer opens the panel, reconnects it and shuts the panel."

/datum/bot_scenario/duty/firealarm_down/detector_off/break_it(obj/machinery/firealarm/F)
	F.detecting = FALSE

/datum/bot_scenario/duty/firealarm_down/gutted
	name = "fire alarms: an alarm with no circuit in it gets one, then cable, and is shut"
	desc = "A fire alarm assembly with its circuit gone (build stage 0). The engineer fits a circuit, wires it and shuts it up."

/datum/bot_scenario/duty/firealarm_down/gutted/break_it(obj/machinery/firealarm/F)
	F.buildstage = 0
	F.panel_open = TRUE
	F.update_icon()

/// Bot Shift n1213a run8, Kit Brannigan: no fire alarm circuit anywhere it knew of. It set off for four gutted alarms in a row, came back
/// without a circuit for each and gave it up, one after the other.
/datum/bot_scenario/duty/firealarm_down/gutted/no_circuit
	name = "fire alarms: with no circuit to be had for one gutted alarm, it doesn't set off for the next one"
	desc = "Two alarms with their circuits gone, and no circuit anywhere. The engineer tries the first, can't get a circuit and gives it up. It leaves the second alone for now."
	time_limit = 40 SECONDS
	layout = list(
		"############",
		"#B.........#",
		"#..o....o..#",
		"############")
	var/list/tried_alarms = list()

/datum/bot_scenario/duty/firealarm_down/gutted/no_circuit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Each alarm given up is let be a while (machine_blocked)
	for(var/obj/machinery/firealarm/F in placed["o"])
		if(LAZYACCESS(brain.machine_blocked, REF(F)) > world.time)
			tried_alarms |= F
	if(length(tried_alarms) > 1)
		fail_reason = "set off for the second alarm with no circuit to be had"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/firealarm_down/gutted/no_circuit/on_timeout()
	if(!length(tried_alarms))
		fail_reason = "never tried either alarm"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// What the maps start with wrong that these duties would take on in the first minute: a fire alarm cracked, unfinished or with its detector
/// off, a machine left cracked, a frame or a fitting that'd fit a gap. Should be nothing: anything here is a job every shift starts with.
/// Run on the real maps: MAP=hippiestation, MAP=metastation, MAP=boxstation.
/datum/bot_scenario/engineering_start_wrong
	name = "engineering: the maps start with no cracked fire alarm, cracked machine, wrecked frame or pipe fitting for the engineers to take on"
	desc = "Counts, on the station z-levels as the map loads them, fire alarms cracked or unfinished or with the detector off, machines cracked, and what the rebuild and pipe duties would take on. Fails if there's any."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B.G#",
		"#####")

/datum/bot_scenario/engineering_start_wrong/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/found = list()
	for(var/obj/machinery/firealarm/F as anything in bot_instances_of(/obj/machinery/firealarm))
		if(QDELETED(F) || !is_station_level(F.z))
			continue
		var/trouble = call("/proc/bot_firealarm_trouble")(F)
		if(trouble)
			found += "fire alarm in [get_area_name(F, TRUE)]: [trouble]"
	for(var/path in list(/obj/structure/frame/machine, /obj/structure/frame/computer, /obj/machinery))
		for(var/atom/A as anything in bot_instances_of(path))
			if(QDELETED(A) || !is_station_level(A.z) || !isturf(A.loc))
				continue
			var/result = call("/proc/bot_rebuild_result")(A)
			if(result)
				found += "[A] in [get_area_name(A, TRUE)] -> [result]"
	for(var/obj/item/pipe/P as anything in bot_instances_of(/obj/item/pipe))
		if(QDELETED(P) || !isturf(P.loc) || !is_station_level(P.z))
			continue
		if(call("/proc/bot_pipe_joins")(P) && call("/proc/bot_pipe_takes")(P))
			found += "[P] in [get_area_name(P, TRUE)] fits a gap in a line"
	log_line("[length(found)] wrong at the start: [english_list(found.Copy(1, min(10, length(found) + 1)))]")
	if(length(found))
		fail_reason = "[length(found)] wrong at the start: [english_list(found.Copy(1, min(6, length(found) + 1)))]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The repair duties are the engineering staff's, not only the engineers': an Atmospheric Technician spent 52% of a shift between jobs.
/datum/bot_scenario/atmos_tech_repair_duties
	name = "engineering: an Atmospheric Technician takes the repair duties too (APCs, frames, doors, firelocks, cameras, floors, fire alarms, pipes)"
	desc = "Asks each repair duty whether it's the Atmospheric Technician's: all of them are, as they are the Station Engineers' (telecomms and the wiring walk stay the engineers')."
	job = "Atmospheric Technician"
	time_limit = 20 SECONDS
	layout = list(
		"#####",
		"#B.G#",
		"#####")

/datum/bot_scenario/atmos_tech_repair_duties/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/missing = list()
	for(var/name in list("apc_upkeep", "rebuild_machines", "finish_doors", "finish_firelocks", "fix_cameras", "lay_floors", "fix_firealarms", "fit_pipes"))
		var/duty_path = text2path("/datum/bot_duty/[name]")
		var/datum/bot_duty/D = duty_path ? bot_duty_of(duty_path) : null
		if(!D?.applies_to(brain))
			missing += name
	if(length(missing))
		fail_reason = "not the Atmospheric Technician's: [english_list(missing)]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// What one look for work costs on the real maps: each duty's finder run on the station with a blast's damage laid out, as an engineer does
/// every 30-90 seconds per duty. A measure, never fails. Run alone: MAP=hippiestation, metastation or boxstation.
/datum/bot_scenario/duty/station_repairs/costs
	name = "station: what one engineer's look for each kind of repair costs on the real map (a measure, never fails)"
	desc = "Runs every repair duty's finder once, with the Engineering room's damage laid out, and logs how long each took in milliseconds of server time (the tick's share of 50 ms)."
	time_limit = 60 SECONDS
	var/measured = FALSE

/datum/bot_scenario/duty/station_repairs/costs/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!laid_out)
		return BOT_GYM_PENDING
	if(measured)
		return BOT_GYM_PASS
	measured = TRUE
	var/list/finders = list("find_apc_to_fix", "find_wreck_to_rebuild", "find_pipe_to_fit", "find_floor_to_fix", "find_camera_to_fix", "find_door_to_build", "find_firelock_to_build", "find_firealarm_to_fix", "find_telecomms_to_switch_on")
	var/total = 0
	for(var/finder in finders)
		var/before = TICK_USAGE
		call(brain, finder)()
		var/used = (TICK_USAGE - before) * world.tick_lag
		total += used
		log_line("[finder]: [round(used, 0.01)] ms")
	log_line("all nine finders once: [round(total, 0.01)] ms (the server looks for each every 30-90 s per engineer, so a crew of six asks about [round(6 * 9 / 60, 0.1)] a second)")
	return BOT_GYM_PASS
