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

// ---------------------------------------------------------------------------------------------
// Fixes found on the way (2026-11-29, bm3_setK/L)
// ---------------------------------------------------------------------------------------------

/// One shift ordered 50 glass four times in eight game minutes, and Science's silver then couldn't be paid for.
/datum/bot_scenario/cargo_staples/same_pack
	name = "cargo: glass ordered a few minutes ago isn't picked again as a staple"
	desc = "The silo's out of metal and glass, and a crate of glass was ordered two minutes ago. Choosing three hundred times what to put in for with nothing asked for, it never picks glass; metal still comes up most."

/datum/bot_scenario/cargo_staples/same_pack/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	GLOB.bot_cargo_saving_for = null
	var/glass = 0
	var/picked = 0
	var/list/ordered_at = GLOB.vars["bot_cargo_pack_ordered_at"] //by name: the fix adds it. Set and put back in this one tick.
	var/list/ordered_before = islist(ordered_at) ? ordered_at.Copy() : null
	if(ordered_before)
		ordered_at.Cut()
		ordered_at[/datum/supply_pack/materials/glass50] = world.time - 2 MINUTES
	for(var/i in 1 to 300)
		var/datum/supply_pack/P = brain.pick_supply_pack()
		if(!P)
			continue
		picked++
		if(istype(P, /datum/supply_pack/materials/glass50))
			glass++
	if(ordered_before)
		ordered_at.Cut()
		ordered_at += ordered_before
	if(picked < 250)
		fail_reason = "only picked [picked] of 300 times"
		return BOT_GYM_FAIL
	if(glass)
		fail_reason = "picked glass [glass] times of [picked], two minutes after ordering it"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A vending machine that counts the times it turns a card down.
/obj/machinery/vending/snack/bot_gym_counting
	var/refusals = 0

/obj/machinery/vending/snack/bot_gym_counting/say(message, bubble_type, list/spans = list(), sanitize = TRUE, datum/language/language = null, ignore_spam = FALSE, forced = null)
	if(findtext(message, "do not possess the funds"))
		refusals++
	return ..()

/// 68 refusals in 12 shifts: a quartermaster with 0 credits tried six seed packs in a second.
/datum/bot_scenario/vend_broke
	name = "vending: turned down for lack of money, it doesn't try the next thing on the list straight after"
	desc = "A bot with 5 credits on its card goes to buy three snacks one after another. The machine turns the first down; the other two aren't tried."
	job = "Assistant"
	time_limit = 30 SECONDS
	layout = list(
		"######",
		"#BQ..#",
		"######")
	var/done = FALSE

/datum/bot_scenario/vend_broke/make_goal()
	return null

/datum/bot_scenario/vend_broke/setup()
	for(var/turf/T in markers["Q"])
		var/obj/machinery/vending/snack/bot_gym_counting/V = place("Q", new /obj/machinery/vending/snack/bot_gym_counting(T))
		V.onstation = TRUE

/datum/bot_scenario/vend_broke/post_spawn()
	..()
	var/obj/item/card/id/C = give_job_id()
	C.registered_account.adjust_money(5 - C.registered_account.account_balance)
	INVOKE_ASYNC(src, PROC_REF(shop))

/datum/bot_scenario/vend_broke/proc/shop()
	var/obj/machinery/vending/V = first_placed("Q")
	var/list/snacks = list()
	for(var/datum/data/vending_product/R in V.product_records)
		if((R.custom_price || V.default_price) > 5 && R.amount > 0)
			snacks += R.product_path
		if(length(snacks) >= 3)
			break
	for(var/path in snacks)
		brain.vend_from(V, path)
	done = TRUE

/datum/bot_scenario/vend_broke/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!done)
		return BOT_GYM_PENDING
	var/obj/machinery/vending/snack/bot_gym_counting/V = first_placed("Q")
	if(V.refusals == 1)
		return BOT_GYM_PASS
	fail_reason = "turned down [V.refusals] times"
	return BOT_GYM_FAIL

/datum/bot_scenario/vend_broke/release_run()
	for(var/obj/machinery/vending/V in placed["Q"])
		qdel(V)

/// The new-ID duty was Security's alone: bm3_setK run2's only cargo technician came out of the brig with no card, couldn't get into the
/// cargo bay, and gave up on the supply console every few seconds for the rest of the shift.
/datum/bot_scenario/chat/officer_with_no_id_asks_the_hop/cargo
	name = "asks: a cargo technician who's lost its ID asks the HoP for a new one"
	desc = "A cargo technician with no card radios the HoP, who makes a card out in its name as a Cargo Technician with the cargo bay's access and brings it over."

/datum/bot_scenario/chat/officer_with_no_id_asks_the_hop/cargo/post_spawn()
	give_job_id(list(ACCESS_CHANGE_IDS, ACCESS_HEADS, ACCESS_HOP))
	brain.gym_scripted = FALSE
	visitor = second_bot(first_marker("C"), "Cass Cargo")
	visitor.mind.assigned_role = "Cargo Technician"
	for(var/obj/item/card/id/mine in visitor.GetAllContents())
		qdel(mine)
	manifest_entry = new
	manifest_entry.fields["name"] = visitor.real_name
	manifest_entry.fields["rank"] = "Cargo Technician"
	GLOB.data_core.general += manifest_entry
	addtimer(CALLBACK(src, PROC_REF(officer_looks)), looks_at)

/datum/bot_scenario/chat/officer_with_no_id_asks_the_hop/cargo/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/card/id/card in visitor.GetAllContents() + range(1, visitor))
		if(card.registered_name != visitor.real_name)
			continue
		if(card.assignment != "Cargo Technician" || !(ACCESS_CARGO in card.access))
			fail_reason = "made the card out as [card.assignment], [length(card.access)] accesses"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// As the officer's look, but only if the duty is one a cargo technician has at all (it used to be Security's alone).
/datum/bot_scenario/chat/officer_with_no_id_asks_the_hop/cargo/officer_looks()
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/new_id_from_hop)
	if(D && !QDELETED(visitor?.bot_brain) && !D.applies_to(visitor.bot_brain))
		log_line("the new-ID duty isn't a cargo technician's")
		return
	return ..()
