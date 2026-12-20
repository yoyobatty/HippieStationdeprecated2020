// Bot Gym: what the crew night's four lots of work do to each other (2026-12-20). A cell out of a room that can wait
// (foundation/spare_cell.dm), and a borrowed tool that goes back to whoever lent it (foundation/another_way.dm, bot_loans.dm).
//
// Letters: a the dark APC, l the APC of the room next door, r that room's floor, k a loose cell, V somebody in there.

/area/medical/bot_gym_ward
	name = "Gym Ward"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/area/library/bot_gym_library
	name = "Gym Library"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/area/security/bot_gym_brig
	name = "Gym Brig"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/datum/bot_scenario/duty/apc_fix/spare_cell
	name = "together: Medbay's APC has no cell and there's none to be had, the one next door in the library has"
	desc = "The engineer takes the library's cell for Medbay, and shuts and locks the library's APC after it."
	with_metal = FALSE
	with_board = FALSE
	time_limit = 180 SECONDS
	layout = list(
		"#############",
		"#......#rrrr#",
		"#.B..a..rrlr#",
		"#..k...#rrVr#",
		"#############")
	var/next_door = /area/library/bot_gym_library
	var/robs_it = TRUE
	var/somebody_there = FALSE

/datum/bot_scenario/duty/apc_fix/spare_cell/proc/make_room(area/A, list/tiles)
	for(var/turf/T as anything in tiles)
		var/area/old_area = T.loc
		old_area.contents -= T
		A.contents += T
		T.change_area(old_area, A)

/datum/bot_scenario/duty/apc_fix/spare_cell/setup()
	var/area/ward = new /area/medical/bot_gym_ward
	make_room(ward, markers["B"] + markers["a"] + markers["."] + markers["k"])
	make_room(new next_door, markers["r"] + markers["l"] + markers["V"])
	..()
	var/turf/T = first_marker("l")
	new /obj/structure/cable(T)
	place("l", bot_gym_mapped_apc(T))

/datum/bot_scenario/duty/apc_fix/spare_cell/wreck(obj/machinery/power/apc/A)
	QDEL_NULL(A.cell)
	A.update()

/datum/bot_scenario/duty/apc_fix/spare_cell/post_spawn()
	..()
	if(somebody_there)
		stand_in(first_marker("V"), "Reed Booker")

/datum/bot_scenario/duty/apc_fix/spare_cell/check()
	. = ..()
	var/obj/machinery/power/apc/other = first_placed("l")
	if(!robs_it && !QDELETED(other) && !other.cell)
		fail_reason = "took a cell it should have left"
		return BOT_GYM_FAIL
	if(. == BOT_GYM_PASS && robs_it && (other.cell || other.opened || !other.locked))
		fail_reason = "the library's APC was left [other.opened ? "open" : other.cell ? "with its cell" : "unlocked"]"
		return BOT_GYM_FAIL

/datum/bot_scenario/duty/apc_fix/spare_cell/on_timeout()
	return robs_it || with_cell ? BOT_GYM_FAIL : BOT_GYM_PASS

/datum/bot_scenario/duty/apc_fix/spare_cell/one_lying_about
	name = "together: Medbay's APC has no cell and there's one on the floor, the library's is left alone"
	with_cell = TRUE
	robs_it = FALSE

/datum/bot_scenario/duty/apc_fix/spare_cell/brig
	name = "together: Medbay's APC has no cell, the only other one is the Brig's, and that's left alone"
	next_door = /area/security/bot_gym_brig
	robs_it = FALSE
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/apc_fix/spare_cell/reader
	name = "together: Medbay's APC has no cell, somebody's reading in the library, and its cell is left alone"
	robs_it = FALSE
	somebody_there = TRUE
	time_limit = 60 SECONDS

/// A borrowed crowbar used to be forgotten about
/datum/bot_scenario/duty/apc_cells/improvise/colleagues/gives_it_back
	name = "together: cell, no crowbar, it borrows a colleague's and gives it back when the APC's done"
	time_limit = 300 SECONDS

/datum/bot_scenario/duty/apc_cells/improvise/colleagues/gives_it_back/post_spawn()
	..()
	brain.greytider = FALSE

/datum/bot_scenario/duty/apc_cells/improvise/colleagues/gives_it_back/check()
	. = ..()
	if(. != BOT_GYM_PASS)
		return
	brain.gym_scripted = FALSE //its time's its own now
	if(brain.find_carried_tool(/obj/item/crowbar))
		var/datum/bot_promise/P = brain.promise_with(colleague, BOT_PROMISE_RETURN)
		if(!P && !colleague.bot_brain.find_carried_tool(/obj/item/crowbar))
			fail_reason = "doesn't remember whose crowbar it is"
			return BOT_GYM_FAIL
		if(P)
			P.due = min(P.due, world.time) //the five minutes it would leave it
		return BOT_GYM_PENDING
	return colleague.bot_brain.find_carried_tool(/obj/item/crowbar) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The same with a person, who puts it down when they're asked
/datum/bot_scenario/duty/apc_cells/improvise/player
	name = "together: cell, no crowbar, somebody who isn't a bot has one, it asks and they put it down"
	metal = FALSE
	var/mob/living/carbon/human/person
	var/says_no = FALSE
	var/answered = FALSE

/datum/bot_scenario/duty/apc_cells/improvise/player/post_spawn()
	..()
	person = stand_in(first_marker("C"), "Pat Player")
	if(!says_no)
		person.put_in_hands(new /obj/item/crowbar(person))

/datum/bot_scenario/duty/apc_cells/improvise/player/proc/asked()
	for(var/line in transcript)
		if(findtext(line, "said \"") && findtext(line, "borrow") && findtext(line, "crowbar"))
			return TRUE

/datum/bot_scenario/duty/apc_cells/improvise/player/check()
	if(!answered && asked())
		answered = TRUE
		if(says_no)
			person.say("Nope, haven't got one.")
		else
			person.say("Sure, here.")
			person.dropItemToGround(person.get_active_held_item() || person.get_inactive_held_item())
	return ..()

/datum/bot_scenario/duty/apc_cells/improvise/player/on_timeout()
	fail_reason = answered ? "asked, and didn't get the job done" : "never asked"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/apc_cells/improvise/player/no
	name = "together: cell, no crowbar, somebody who isn't a bot says they haven't one, it says so and leaves them be"
	says_no = TRUE
	time_limit = 90 SECONDS

/datum/bot_scenario/duty/apc_cells/improvise/player/no/on_timeout()
	if(!answered)
		fail_reason = "never asked"
		return BOT_GYM_FAIL
	var/asks = 0
	for(var/line in transcript)
		if(findtext(line, "said \"") && findtext(line, "borrow") && findtext(line, "off you") || findtext(line, "I could borrow?"))
			asks++
	if(asks > 2)
		fail_reason = "asked them [asks] times"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The shift's own: the vendor every engineer walked to was sold out (cc_hard_new run2)
/datum/bot_scenario/duty/apc_fix/spare_cell/sold_out
	name = "together: Medbay's APC has no cell, the Engi-Vend it walks to has sold out, and it takes the library's"

/datum/bot_scenario/duty/apc_fix/spare_cell/sold_out/setup()
	..()
	var/obj/machinery/vending/engivend/V = place("k", new /obj/machinery/vending/engivend(first_marker("k")))
	for(var/datum/data/vending_product/R in V.product_records + V.hidden_records + V.coin_records)
		if(ispath(R.product_path, /obj/item/stock_parts/cell))
			R.amount = 0

/// Crew Night crew_fin run2: the brain's Destroy() crashed halfway on the promises list, and an air alarm called on the dead brain later
/datum/bot_scenario/gibbed_with_a_promise
	name = "together: a bot gibbed with a promise open comes off every list"
	desc = "The only promise it has goes with it, and so does its place among the bots that hear the air alarms."
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#.B.k.#",
		"#######")
	var/datum/bot_brain/dead_brain

/datum/bot_scenario/gibbed_with_a_promise/check()
	if(dead_brain)
		if(dead_brain.promises || dead_brain.owner)
			fail_reason = "[dead_brain.promises ? "still holds its promises" : "still has its body"]"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(!bot?.bot_brain)
		return BOT_GYM_PENDING
	dead_brain = bot.bot_brain
	dead_brain.make_promise("meet", new /mob/living/carbon/human(first_marker("k")))
	GLOB.atmos_alert_bots |= dead_brain
	bot.gib()
	if(dead_brain in GLOB.atmos_alert_bots)
		fail_reason = "still hears the air alarms"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// MetaStation's Surgery in every hard challenge: let in at the first door, no way past the second, and the APC given up with the cell in hand
/datum/bot_scenario/duty/apc_fix/two_doors
	name = "together: the APC's behind two locked doors, and it only planned on the first"
	desc = "A colleague's card opens both. The engineer has the cell on it already."
	with_metal = FALSE
	with_board = FALSE
	time_limit = 240 SECONDS
	kit_backpack = list(/obj/item/crowbar, /obj/item/screwdriver, /obj/item/stock_parts/cell/high)
	layout = list(
		"######################",
		"#......#......#......#",
		"#B.....D......e...a..#",
		"#....C.#......#......#",
		"######################")

/datum/bot_scenario/duty/apc_fix/two_doors/wreck(obj/machinery/power/apc/A)
	QDEL_NULL(A.cell)
	A.update()

/datum/bot_scenario/duty/apc_fix/two_doors/setup()
	..()
	for(var/char in list("D", "e"))
		var/turf/T = first_marker(char)
		var/obj/machinery/door/airlock/A = (locate() in T) || place(char, new /obj/machinery/door/airlock(T))
		A.req_access = list(ACCESS_SURGERY)
		A.req_one_access = null

/datum/bot_scenario/duty/apc_fix/two_doors/post_spawn()
	..()
	var/mob/living/carbon/human/colleague = second_bot(first_marker("C"), "Cole League")
	colleague.mind.assigned_role = "Assistant"
	var/obj/item/card/id/card = new(colleague)
	card.access = list(ACCESS_SURGERY)
	colleague.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	var/turf/door = first_marker("D")
	brain.gym_scripted = FALSE
	brain.assign_goal(new /datum/bot_goal/repair_apc(first_placed("a"), list(get_step(door, WEST), locate(/obj/machinery/door/airlock) in door)))

/datum/bot_scenario/duty/apc_fix/two_doors/check()
	brain.gym_scripted = !(brain.current_goal || brain.suspended_goal || brain.goal_chain_pending) //it may call for somebody while it's on the job
	return ..()

/// Two runtimes out of the live rounds on the crew night's build (crew_live run2 and run3)
/datum/bot_scenario/live_round_runtimes
	name = "together: an emitter's beam is nobody for a honkbot to go after, and a gibbed traitor has no uplink"
	desc = "Neither crashes, and a person who hits the honkbot is still chased."
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#.B.k.#",
		"#######")

/datum/bot_scenario/live_round_runtimes/check()
	var/turf/T = first_marker("k")
	for(var/path in list(/mob/living/simple_animal/bot/honkbot, /mob/living/simple_animal/bot/secbot, /mob/living/simple_animal/bot/ed209))
		var/mob/living/simple_animal/bot/robot = new path(T)
		var/obj/machinery/power/emitter/E = new(T)
		try
			call(robot, "retaliate")(E)
			if(robot.vars["target"])
				fail_reason = "[robot] went after the emitter"
			call(robot, "retaliate")(bot)
			if(robot.vars["target"] != bot)
				fail_reason = "[robot] let whoever hit it go"
		catch(var/exception/e)
			fail_reason = "[robot]: [e.name]"
		qdel(E)
		qdel(robot)
	var/datum/mind/gone = new("nobody-at-all")
	try
		if(gone.find_syndicate_uplink())
			fail_reason = "found an uplink on nobody"
	catch(var/exception/e2)
		fail_reason = "the uplink: [e2.name]"
	qdel(gone)
	return fail_reason ? BOT_GYM_FAIL : BOT_GYM_PASS

/// An Assistant sat out a storm on the labour shuttle and couldn't get off it for five minutes (crew_m6 run10)
/datum/bot_scenario/labor_shuttle_shelter
	name = "together: in a radiation storm the labour shuttle isn't somewhere to shelter"
	desc = "The shuttle's the nearest cover, with the tunnel further off. It picks the tunnel."
	time_limit = 20 SECONDS
	layout = list(
		"###################",
		"#rrD..B.....e....k#",
		"###################")

/datum/bot_scenario/labor_shuttle_shelter/check()
	var/turf/cover = first_marker("r")
	for(var/area_type in list(/area/shuttle/labor, /area/maintenance/department/science))
		var/area/A = new area_type
		var/list/tiles = list()
		if(area_type == /area/shuttle/labor)
			tiles = markers["r"]
		else
			for(var/i in 1 to 4)
				tiles += get_step(i == 1 ? first_marker("e") : tiles[i - 1], EAST)
		for(var/turf/T as anything in tiles)
			var/area/old_area = T.loc
			old_area.contents -= T
			A.contents += T
			T.change_area(old_area, A)
	for(var/char in list("D", "e"))
		var/turf/T = first_marker(char)
		if(!(locate(/obj/machinery/door/airlock) in T))
			place(char, new /obj/machinery/door/airlock(T))
	var/datum/weather/rad_storm/W = new(list(bot.z))
	var/turf/shelter = brain.find_rad_shelter(W)
	qdel(W)
	if(!shelter)
		fail_reason = "found nowhere at all"
		return BOT_GYM_FAIL
	if(istype(get_area(shelter), /area/shuttle/labor) || get_dist(shelter, cover) < 5)
		fail_reason = "picked the labour shuttle"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
