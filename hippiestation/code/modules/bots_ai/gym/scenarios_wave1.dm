// Bot Gym scenarios for wave 1 of the jobs scope (2026-11-29): Assistant, Cargo, Clown and Bartender, the idlest jobs.

// ---------------------------------------------------------------------------------------------
// Assistants at the autolathe (goals/assistant_lathe.dm)
// ---------------------------------------------------------------------------------------------

/// Letters: A the autolathe, B the assistant, M a stack of metal on the floor.
/datum/bot_scenario/duty/assistant_lathe
	name = "assistant: no tools on it, feeds an empty autolathe metal it fetches and prints a crowbar"
	desc = "An assistant with nothing in its bag. The autolathe has no metal in it; a stack of 10 sheets lies across the room. It fetches the sheets, puts them in the lathe, presses Print and picks the crowbar up off the lathe."
	job = "Assistant"
	time_limit = 150 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#......A.#",
		"#.M......#",
		"##########")
	var/stock_metal = 0

/datum/bot_scenario/duty/assistant_lathe/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/assistant_lathe")

/datum/bot_scenario/duty/assistant_lathe/setup()
	for(var/turf/T in markers["A"])
		var/obj/machinery/autolathe/L = place("A", new /obj/machinery/autolathe(T))
		if(stock_metal)
			var/datum/component/material_container/materials = L.GetComponent(/datum/component/material_container)
			materials.insert_amount(stock_metal, MAT_METAL)
	for(var/turf/T in markers["M"])
		place("M", new /obj/item/stack/sheet/metal(T, 10))

/datum/bot_scenario/duty/assistant_lathe/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/crowbar/C = locate() in bot.GetAllContents()
	if(C && C.materials?[MAT_METAL]) //an autolathe print carries what it cost
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/assistant_lathe/release_run()
	for(var/obj/machinery/autolathe/L in placed["A"])
		qdel(L)
	for(var/obj/item/stack/sheet/metal/M in placed["M"])
		qdel(M)

/datum/bot_scenario/duty/assistant_lathe/stocked
	name = "assistant: no tools on it, prints a crowbar at an autolathe that has the metal already"
	desc = "The autolathe has metal in it. The assistant walks up, presses Print and takes the crowbar; the sheets on the floor stay where they are."
	stock_metal = 20000

/datum/bot_scenario/duty/assistant_lathe/stocked/check()
	. = ..()
	if(. == BOT_GYM_PASS)
		var/obj/item/stack/sheet/metal/M = first_placed("M")
		if(!M || M.loc != get_turf(M) || M.amount != 10)
			fail_reason = "took the floor's sheets when the lathe had metal"
			return BOT_GYM_FAIL

/datum/bot_scenario/duty/assistant_lathe/has_tools
	name = "assistant: with every tool on it already, leaves the autolathe alone"
	desc = "The assistant carries all seven tools an autolathe prints for it. It never goes for the lathe. Passes after twenty seconds."
	time_limit = 20 SECONDS
	kit_backpack = list(/obj/item/crowbar, /obj/item/flashlight, /obj/item/screwdriver, /obj/item/wrench, /obj/item/wirecutters, /obj/item/weldingtool, /obj/item/multitool)

/datum/bot_scenario/duty/assistant_lathe/has_tools/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, text2path("/datum/bot_goal/autolathe_print")))
		fail_reason = "went to print a tool it already had"
		return BOT_GYM_FAIL
	return world.time > start_time + 18 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING
