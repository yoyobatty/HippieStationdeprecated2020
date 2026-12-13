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

/// Letters: z a stack of metal walled in, seven of them, all nearer than M across the room.
/datum/bot_scenario/duty/assistant_lathe/walled_sheets
	name = "assistant: the seven nearest stacks of metal walled off, it fetches the one across the room for the autolathe"
	desc = "Bot Shift night25 crew 80: the Quartermaster at Cargo's empty autolathe knew of 18 stacks of metal, tried the nearest 6, every one behind another department's door, and gave up 8 times; the Auxiliary Tool Storage's was further off. Seven stacks walled in nearer than the one it can walk to."
	layout = list(
		"#################",
		"#z#z#z#z#z#z#z###",
		"#################",
		"#B.A...........M#",
		"#...............#",
		"#...............#",
		"#...............#",
		"#...............#",
		"#################")

/datum/bot_scenario/duty/assistant_lathe/walled_sheets/setup()
	..()
	for(var/turf/T in markers["z"])
		place("z", new /obj/item/stack/sheet/metal(T, 10))

/datum/bot_scenario/duty/assistant_lathe/walled_sheets/release_run()
	for(var/obj/item/stack/sheet/metal/M in placed["z"])
		qdel(M)
	return ..()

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

/// Bot Shift night6 run11, Lane Sorensen: turned down for a 42 cr cocoa with 15 cr on the card, the assistant then wouldn't buy a 10 cr snack,
/// and gave up on six snack machines in turn.
/datum/bot_scenario/vend_broke_buys_cheaper
	name = "vending: turned down for something dear, it still buys something it can afford"
	desc = "A bot with 15 credits is turned down at one machine for a 50 credit snack. It buys a 10 credit snack at the next machine, and doesn't try a second one there with 5 credits left."
	job = "Assistant"
	time_limit = 30 SECONDS
	layout = list(
		"#####",
		"#QBP#",
		"#####")
	var/done = FALSE
	var/obj/item/bought

/datum/bot_scenario/vend_broke_buys_cheaper/make_goal()
	return null

/datum/bot_scenario/vend_broke_buys_cheaper/setup()
	var/obj/machinery/vending/snack/bot_gym_counting/dear = place("Q", new /obj/machinery/vending/snack/bot_gym_counting(first_marker("Q")))
	dear.onstation = TRUE
	dear.default_price = 50
	var/obj/machinery/vending/snack/bot_gym_counting/cheap = place("P", new /obj/machinery/vending/snack/bot_gym_counting(first_marker("P")))
	cheap.onstation = TRUE
	cheap.default_price = 10

/datum/bot_scenario/vend_broke_buys_cheaper/post_spawn()
	..()
	var/obj/item/card/id/C = give_job_id()
	C.registered_account.adjust_money(15 - C.registered_account.account_balance)
	INVOKE_ASYNC(src, PROC_REF(shop))

/datum/bot_scenario/vend_broke_buys_cheaper/proc/shop()
	var/list/snacks = list()
	var/obj/machinery/vending/cheap = first_placed("P")
	for(var/datum/data/vending_product/R in cheap.product_records)
		if(!R.custom_price && R.amount > 0)
			snacks += R.product_path
		if(length(snacks) >= 2)
			break
	brain.vend_from(first_placed("Q"), snacks[1])
	bought = brain.vend_from(cheap, snacks[1])
	brain.vend_from(cheap, snacks[2])
	done = TRUE

/datum/bot_scenario/vend_broke_buys_cheaper/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!done)
		return BOT_GYM_PENDING
	var/obj/machinery/vending/snack/bot_gym_counting/dear = first_placed("Q")
	var/obj/machinery/vending/snack/bot_gym_counting/cheap = first_placed("P")
	if(dear.refusals != 1)
		fail_reason = "SETUP: the 50 cr machine turned it down [dear.refusals] times"
		return BOT_GYM_FAIL
	if(!bought)
		fail_reason = "didn't buy the 10 cr snack with 15 cr on its card"
		return BOT_GYM_FAIL
	if(cheap.refusals)
		fail_reason = "bought one, then was turned down for a second with 5 cr left"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night5 run1, Sam Delacroix: outside the AI satellite, with no gravity, a Chief Engineer set its RPED down for a moment to take
/// out a crowbar for an APC, and a moment later it was out of reach. The cell swap failed, twice in two trips.
/datum/bot_scenario/no_set_down_weightless
	name = "hands: with no gravity, it doesn't set what's in its hand down to free the hand"
	desc = "A bot in an arena with no gravity, a sheet of paper in its hand. Asked to set it down for a moment, it keeps hold of it."
	job = "Assistant"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/paper/sheet
	var/asked = FALSE

/datum/bot_scenario/no_set_down_weightless/make_goal()
	return null

/datum/bot_scenario/no_set_down_weightless/setup()
	weightless_arena()

/datum/bot_scenario/no_set_down_weightless/post_spawn()
	..()
	sheet = new(bot)
	bot.put_in_active_hand(sheet)

/datum/bot_scenario/no_set_down_weightless/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!asked)
		asked = TRUE
		if(sheet.loc != bot || bot.has_gravity())
			fail_reason = "SETUP: [sheet] not in its hand, or there's gravity here"
			return BOT_GYM_FAIL
		brain.set_down(sheet)
	if(sheet.loc != bot)
		fail_reason = "set [sheet] down with no gravity, at [bot_coord(get_turf(sheet))]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/no_set_down_weightless/release_run()
	if(!QDELETED(sheet))
		qdel(sheet)
	return ..()

/datum/bot_scenario/vend_broke_buys_cheaper/release_run()
	for(var/obj/machinery/vending/V in placed["Q"] + placed["P"])
		qdel(V)
	if(!QDELETED(bought))
		qdel(bought)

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

/// The HoP's PDA took in a cargo technician's card left for an access change (bm3_setK run2): the console never found it again, and the
/// technician spent the shift locked out of the cargo bay.
/datum/bot_scenario/pda_keeps_own_card
	name = "tidying: somebody else's ID in its hand doesn't go into its own PDA, its own does"
	desc = "A bot with an empty PDA holds a card in somebody else's name: its tidy-up leaves that card in its hand. Given its own card instead, the tidy-up puts that one in the PDA."
	job = "Head of Personnel"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/verdict

/datum/bot_scenario/pda_keeps_own_card/make_goal()
	return null

/datum/bot_scenario/pda_keeps_own_card/post_spawn()
	..()
	for(var/obj/item/card/id/mine in bot.GetAllContents())
		qdel(mine)
	var/obj/item/pda/P = new(bot)
	bot.equip_to_slot_or_del(P, ITEM_SLOT_BELT)
	var/obj/item/card/id/theirs = new(get_turf(bot))
	theirs.registered_name = "Cass Cargo"
	theirs.assignment = "Cargo Technician"
	bot.put_in_active_hand(theirs)
	brain.consolidate_id_into_pda()
	if(P.id == theirs)
		verdict = "put Cass Cargo's card into its own PDA"
		return
	var/obj/item/card/id/own = new(get_turf(bot))
	own.registered_name = bot.real_name
	own.assignment = "Head of Personnel"
	theirs.forceMove(get_turf(bot))
	bot.put_in_active_hand(own)
	brain.consolidate_id_into_pda()
	verdict = P.id == own ? "ok" : "didn't put its own card in its PDA"

/datum/bot_scenario/pda_keeps_own_card/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!verdict)
		return BOT_GYM_PENDING
	if(verdict == "ok")
		return BOT_GYM_PASS
	fail_reason = verdict
	return BOT_GYM_FAIL

/// An airlock that counts its access-denied buzzes.
/obj/machinery/door/airlock/bot_gym_counting
	var/denies = 0

/obj/machinery/door/airlock/bot_gym_counting/do_animate(animation)
	if(animation == "deny")
		denies++
	return ..()

/// 352 runs of three refusals in the same tick in 12 Bot Shifts (bm3_setK/L): a bot on an errand tried a door its card doesn't open, was
/// buzzed, and tried it twice more at once before giving it up.
/datum/bot_scenario/door_buzzes_once
	name = "doors: on an errand, a door its card doesn't open buzzes at it once, not three times running"
	desc = "A bot on a lawful walk to a table behind an airlock that wants Command access it hasn't got. The door turns it down once; it gives the door up and doesn't try it again straight after."
	job = "Assistant"
	time_limit = 20 SECONDS
	layout = list(
		"########",
		"#B..Q.t#",
		"########")
	var/obj/machinery/door/airlock/bot_gym_counting/door
	var/obj/item/card/id/card

/datum/bot_scenario/door_buzzes_once/setup()
	door = place("Q", new /obj/machinery/door/airlock/bot_gym_counting(first_marker("Q")))
	door.req_access = list(ACCESS_HEADS)

/datum/bot_scenario/door_buzzes_once/post_spawn()
	..()
	card = give_job_id(list(ACCESS_HEADS)) //the route's planned through the door with this...

/datum/bot_scenario/door_buzzes_once/make_goal()
	var/obj/structure/table/T = locate() in first_marker("t")
	// ...and the card's lost it by the time the bot's at the door, as a demotion does: when it has taken its first step, which is after the route is
	// planned. It was a 0.2 s timer, and the route search of a bot in a loaded gym (a hundred arenas) ran past it ("repath ... access=19", "no path to
	// the floor" a second on): planned with no access, the door isn't in the route, nothing buzzes, and the run read as a fail with no reason.
	gym_on_step(1, CALLBACK(src, PROC_REF(lose_access)))
	return new /datum/bot_goal/walk_up_to(T || first_marker("t"))

/datum/bot_scenario/door_buzzes_once/proc/lose_access()
	if(card)
		card.access = list()

/datum/bot_scenario/door_buzzes_once/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(door.denies > 1)
		fail_reason = "buzzed [door.denies] times"
		return BOT_GYM_FAIL
	return world.time > start_time + 15 SECONDS ? (door.denies == 1 ? BOT_GYM_PASS : BOT_GYM_FAIL) : BOT_GYM_PENDING

/datum/bot_scenario/door_buzzes_once/on_timeout()
	fail_reason = "buzzed [door.denies] times"
	return door.denies == 1 ? BOT_GYM_PASS : BOT_GYM_FAIL

/datum/bot_scenario/door_buzzes_once/release_run()
	qdel(door)

// ---------------------------------------------------------------------------------------------
// The clown's pranks (goals/clown_pranks.dm)
// ---------------------------------------------------------------------------------------------

/// Letters: B the clown, C the Captain.
/datum/bot_scenario/duty/clown_pie
	name = "clown: a cream pie in its bag, it walks up to the Captain and creams him"
	desc = "A clown with a cream pie in its bag and the Captain across the room. It gets within throwing range, takes the pie in hand and throws it: the Captain's creamed."
	job = "Clown"
	time_limit = 40 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/food/snacks/pie/cream, /obj/item/bikehorn)
	layout = list(
		"##########",
		"#B.......#",
		"#......C.#",
		"##########")
	var/mob/living/carbon/human/captain

/datum/bot_scenario/duty/clown_pie/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/clown_pie")

/datum/bot_scenario/duty/clown_pie/post_spawn()
	..()
	captain = second_bot(first_marker("C"), "Cal Captain")
	captain.mind.assigned_role = "Captain"

/datum/bot_scenario/duty/clown_pie/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return captain?.creamed ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/clown_pie/on_timeout()
	fail_reason = "the Captain's face is clean"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/clown_crayon
	name = "clown: a crayon in its bag, it draws something on the floor"
	desc = "A clown with a red crayon. It picks a drawing on the crayon's window and draws it on the arena floor."
	job = "Clown"
	time_limit = 30 SECONDS
	kit_backpack = list(/obj/item/toy/crayon/red)
	layout = list(
		"#########",
		"#B......#",
		"#.......#",
		"#########")

/datum/bot_scenario/duty/clown_crayon/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/clown_crayon")

/datum/bot_scenario/duty/clown_crayon/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/turf/T in arena_area)
		if(locate(/obj/effect/decal/cleanable/crayon) in T)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/clown_ambush
	name = "clown: hides in a locker, and jumps out at somebody walking past"
	desc = "A clown and an empty locker. It climbs in and pulls the door shut; once somebody comes up beside the locker it bursts out with a honk."
	job = "Clown"
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/bikehorn)
	layout = list(
		"#########",
		"#B......#",
		"#....Q..#",
		"#.......#",
		"#########")
	var/obj/structure/closet/locker
	var/mob/living/carbon/human/passer
	var/hid = FALSE

/datum/bot_scenario/duty/clown_ambush/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/clown_ambush")

/datum/bot_scenario/duty/clown_ambush/setup()
	locker = place("Q", new /obj/structure/closet(first_marker("Q")))

/datum/bot_scenario/duty/clown_ambush/post_spawn()
	..()
	passer = second_bot(first_marker("B"), "Pip Passer")
	passer.forceMove(locate(arena_area.x, arena_area.y, arena_area.z) || get_turf(passer))

/datum/bot_scenario/duty/clown_ambush/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.loc == locker && !hid)
		hid = TRUE
		addtimer(CALLBACK(src, PROC_REF(walk_past)), 3 SECONDS)
	if(hid && bot.loc != locker && locker.opened)
		return get_dist(bot, passer) <= 2 ? BOT_GYM_PASS : BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/clown_ambush/proc/walk_past()
	if(result != BOT_GYM_PENDING || QDELETED(passer))
		return
	var/turf/T = get_step(locker, WEST)
	passer.forceMove(T)

/datum/bot_scenario/duty/clown_ambush/on_timeout()
	fail_reason = hid ? "hid, but never came out at them" : "never got in the locker"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// The bartender's extras (goals/bartender_extras.dm)
// ---------------------------------------------------------------------------------------------

/// Letters: t a table (the counter, the one nearest the bartender), e an empty glass on the floor, T a second table with an empty on it.
/datum/bot_scenario/duty/bar_empties
	name = "bar: empty glasses left about the bar are gathered up and set back on the counter"
	desc = "Two empty glasses on the floor and one on a far table. The bartender picks them up, two at a time, and sets them on its counter."
	job = "Bartender"
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#Bt......#",
		"#...e..e.#",
		"#.......t#",
		"##########")

/datum/bot_scenario/duty/bar_empties/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/bar_empties")

/datum/bot_scenario/duty/bar_empties/setup()
	for(var/turf/T in markers["e"])
		place("e", new /obj/item/reagent_containers/food/drinks/drinkingglass(T))
	var/list/tables = markers["t"]
	var/turf/far = tables[length(tables)]
	place("e", new /obj/item/reagent_containers/food/drinks/drinkingglass(far))

/datum/bot_scenario/duty/bar_empties/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/tables = markers["t"]
	var/turf/counter = tables[1]
	var/on_counter = 0
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G in counter)
		on_counter++
	return on_counter >= 3 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/bar_empties/release_run()
	for(var/obj/item/I in placed["e"])
		qdel(I)

/// Letters: t the bar's table, k the kitchen's counter (two dishes on it), B the bartender.
/datum/bot_scenario/duty/kitchen_pass
	name = "bar: dishes the cook's put out on the kitchen counter are carried through to a bar table"
	desc = "Two dishes on the kitchen's counter at the far end and nothing to eat at the bar. The bartender takes one through to the bar's table."
	job = "Bartender"
	time_limit = 60 SECONDS
	layout = list(
		"###########",
		"#Bt..t..k.#",
		"#.......k.#",
		"###########")

/datum/bot_scenario/duty/kitchen_pass/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/kitchen_pass")

/datum/bot_scenario/duty/kitchen_pass/setup()
	for(var/turf/T in markers["k"])
		new /obj/structure/table(T)
		var/list/kitchen = GLOB.vars["bot_gym_kitchen_turfs"]
		kitchen?.Add(T)
		place("k", new /obj/item/reagent_containers/food/snacks/burger/plain(T))

/datum/bot_scenario/duty/kitchen_pass/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/turf/T in markers["t"])
		if(locate(/obj/item/reagent_containers/food/snacks/burger) in T)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/kitchen_pass/release_run()
	for(var/turf/T in markers["k"])
		var/list/kitchen = GLOB.vars["bot_gym_kitchen_turfs"]
		kitchen?.Remove(T)
		var/obj/structure/table/K = locate() in T
		qdel(K)
	for(var/obj/item/I in placed["k"])
		qdel(I)

/// A drink radioed in from across the station, carried over.
/datum/bot_scenario/drink_to_go
	name = "bar: a drink somebody radioed in for from elsewhere is carried over and set down beside them"
	desc = "A glass of gin and tonic on the counter, for a crewman at the far end of a long room. The bartender picks it up, walks it over and sets it down beside them."
	job = "Bartender"
	time_limit = 60 SECONDS
	layout = list(
		"#####################",
		"#Bt................C#",
		"#...................#",
		"#####################")
	var/obj/item/reagent_containers/food/drinks/drinkingglass/glass
	var/mob/living/carbon/human/customer

/datum/bot_scenario/drink_to_go/setup()
	var/list/tables = markers["t"]
	glass = new(tables[1])
	glass.reagents.add_reagent(/datum/reagent/consumable/ethanol/gin, 20)
	glass.reagents.add_reagent(/datum/reagent/consumable/tonic, 10)
	place("t", glass)

/datum/bot_scenario/drink_to_go/post_spawn()
	customer = stand_in(first_marker("C"), "Dee Drinker")
	..()

/datum/bot_scenario/drink_to_go/make_goal()
	var/path = text2path("/datum/bot_goal/drink_to_go")
	if(!path)
		return null
	return new path(glass, customer)

/datum/bot_scenario/drink_to_go/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(glass) || !isturf(glass.loc))
		return BOT_GYM_PENDING
	return get_dist(glass, customer) <= 1 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/drink_to_go/release_run()
	qdel(glass)

/// A fight in the bar: a warning first, then the shotgun.
/datum/bot_scenario/bar_keeps_order
	name = "bar: a fight in the bar gets a warning, and the same man still at it gets the bar's shotgun"
	desc = "Somebody's beating a customer up in the bar. The bartender tells him to take it outside; when he's at it again, it takes the shotgun off the table and steps in."
	job = "Bartender"
	time_limit = 30 SECONDS
	layout = list(
		"#########",
		"#B.t....#",
		"#....AV.#",
		"#########")
	var/mob/living/carbon/human/brawler
	var/mob/living/carbon/human/customer
	var/obj/item/gun/ballistic/shotgun/doublebarrel/gun
	var/warned = FALSE

/datum/bot_scenario/bar_keeps_order/make_goal()
	return null

/datum/bot_scenario/bar_keeps_order/setup()
	var/list/tables = markers["t"]
	gun = new(tables[1])
	place("t", gun)

/datum/bot_scenario/bar_keeps_order/post_spawn()
	..()
	brain.gym_scripted = FALSE
	brain.nerve = 0.2 //a timid bartender: without the bar to keep, it'd run from this
	brawler = second_bot(first_marker("A"), "Bram Brawler")
	customer = second_bot(first_marker("V"), "Cleo Customer")
	addtimer(CALLBACK(src, PROC_REF(fight)), 1 SECONDS)
	addtimer(CALLBACK(src, PROC_REF(fight)), 7 SECONDS)

/datum/bot_scenario/bar_keeps_order/proc/fight()
	if(result != BOT_GYM_PENDING || QDELETED(brain))
		return
	brain.next_witness_time = 0
	brain.on_saw_violence(brawler, customer)

/datum/bot_scenario/bar_keeps_order/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/warnings = list()
	for(var/line in transcript)
		if(findtext(line, "warned Bram Brawler"))
			warnings += line
	if(length(warnings) > 1)
		fail_reason = "warned him twice"
		return BOT_GYM_FAIL
	if(length(warnings) && (gun in bot.held_items) && brain.attacker == brawler)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bar_keeps_order/on_timeout()
	fail_reason = "[(gun in bot.held_items) ? "has the shotgun" : "no shotgun"], [brain.attacker == brawler ? "on him" : "not on him"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/bar_keeps_order/release_run()
	qdel(gun)

// ---------------------------------------------------------------------------------------------
// Security: two to a cell when the brig's full (goals/security_patrol.dm find_cell_to_share())
// ---------------------------------------------------------------------------------------------

/// The only cell has somebody in it, eight minutes to go. A second prisoner for a minor charge goes in with them, and the timer isn't
/// cut short for the first.
/datum/bot_scenario/brigged/shared
	name = "brig: the only cell has a prisoner in it, so the second goes in with them and the timer's not cut short"
	desc = "The brig's one cell is running, eight minutes left, with somebody in it. The officer brings Pat in on a minor charge: no free cell, so Pat goes in with the first prisoner, processed into orange as usual, and the timer still runs at least as long as the first had left."
	var/mob/living/carbon/human/first
	var/left_before

/datum/bot_scenario/brigged/shared/post_spawn()
	..()
	var/datum/bot_wanted/W = GLOB.bot_security_wanted[WEAKREF(prisoner)]
	if(W)
		W.crime = "Major Vandalism" //what most of the full-brig cases were in for: not violence
		W.severity = BOT_CRIME_MAJOR
	brain.register_security()
	first = stand_in(get_step(first_marker("l"), WEST), "Fran First")
	timer.set_timer(8 MINUTES)
	timer.timer_start()
	left_before = timer.time_left()
	GLOB.bot_brig_sentences[timer] = WEAKREF(first)

/datum/bot_scenario/brigged/shared/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/mates = GLOB.vars["bot_brig_cellmates"]
	var/datum/weakref/ref = islist(mates) ? mates[timer] : null
	if(ref?.resolve() != prisoner)
		return BOT_GYM_PENDING
	if(!timer.timing || timer.time_left() < left_before - (world.time - start_time) - 10)
		fail_reason = "the first prisoner's time was cut: [timer.time_left() / 10] s left"
		return BOT_GYM_FAIL
	var/list/interior = bot_get_cell_interior(timer)
	if(!(get_turf(prisoner) in interior) || !(get_turf(first) in interior))
		fail_reason = "not both in the cell"
		return BOT_GYM_FAIL
	if(!istype(prisoner.w_uniform, /obj/item/clothing/under/rank/prisoner))
		return BOT_GYM_PENDING
	return prisoner.handcuffed ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/brigged/shared/on_timeout()
	var/list/mates = GLOB.vars["bot_brig_cellmates"]
	var/datum/weakref/ref = islist(mates) ? mates[timer] : null
	if(ref?.resolve() != prisoner)
		fail_reason = "Pat never went in with the first prisoner"
	else
		fail_reason = "in with the first prisoner, but [prisoner.handcuffed ? "still cuffed" : "not in orange"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/brigged/shared/release_run()
	var/list/mates = GLOB.vars["bot_brig_cellmates"]
	if(islist(mates))
		mates -= timer
	return ..()

/// Red alert made lethal force fair against anybody: bm3_setK run3's Head of Security, at red for a traitor, put seven laser shots into an
/// engineer it had come to arrest for vandalism with a fire axe in his hands.
/datum/bot_scenario/griefed/officer/armed/lethal/axe_vandal/at_red
	name = "security: at red alert, an officer still doesn't go lethal on a vandal with a fire axe who hasn't hurt anybody"
	desc = "The vandal with the fire axe again, with the station at red alert. Greytiders are never killed (the user's ruling): red alert is no reason to shoot somebody who's only breaking things."
	station_wide = TRUE //the security level is the station's
	var/level_before

/datum/bot_scenario/griefed/officer/armed/lethal/axe_vandal/at_red/grief()
	..()
	level_before = GLOB.security_level
	GLOB.security_level = SEC_LEVEL_RED

/datum/bot_scenario/griefed/officer/armed/lethal/axe_vandal/at_red/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	GLOB.security_level = SEC_LEVEL_RED
	if(bot_transcript_said("Going lethal on"))
		fail_reason = "went lethal on a vandal at red alert"
		return BOT_GYM_FAIL
	return world.time > start_time + 12 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/griefed/officer/armed/lethal/axe_vandal/at_red/release_run()
	GLOB.security_level = isnull(level_before) ? SEC_LEVEL_GREEN : level_before
	return ..()

// ---------------------------------------------------------------------------------------------
// The HoP and Ian (goals/hop_extras.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/visit_ian
	name = "HoP: goes over to the corgi and gives him a few pats"
	desc = "A Head of Personnel and a corgi across the room. It walks over and pats him two or three times, a moment between each."
	job = "Head of Personnel"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#B......#",
		"#.....d.#",
		"#########")
	var/mob/living/simple_animal/pet/dog/corgi/dog
	var/pats = 0

/datum/bot_scenario/duty/visit_ian/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/visit_ian")

/datum/bot_scenario/duty/visit_ian/setup()
	dog = new(first_marker("d"))
	dog.wander = FALSE
	RegisterSignal(dog, COMSIG_ATOM_ATTACK_HAND, PROC_REF(patted))

/datum/bot_scenario/duty/visit_ian/proc/patted(datum/source, mob/user)
	SIGNAL_HANDLER
	if(user == bot)
		pats++

/datum/bot_scenario/duty/visit_ian/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return pats >= 2 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/visit_ian/release_run()
	qdel(dog)

// ---------------------------------------------------------------------------------------------
// Traitors: the research download (goals/traitor_objectives.dm)
// ---------------------------------------------------------------------------------------------

/// A traitor after the research with no Science lathe it can use: the technology disk off an autolathe. bm3_setL run3: a traitor tried
/// Engineering's protolathe fifteen times, which doesn't print Science's designs, and never got a disk.
/datum/bot_scenario/traitor_disk_autolathe
	name = "traitor: after the research with no Science lathe to use, it prints the technology disk at an autolathe"
	desc = "A traitor with a download objective, an empty autolathe, and metal and glass on the floor. It feeds the lathe both and prints the technology disk."
	job = "Atmospheric Technician"
	time_limit = 90 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#......A.#",
		"#.M..G...#",
		"##########")
	var/obj/machinery/autolathe/lathe

/datum/bot_scenario/traitor_disk_autolathe/setup()
	lathe = place("A", new /obj/machinery/autolathe(first_marker("A")))
	place("M", new /obj/item/stack/sheet/metal(first_marker("M"), 10))
	place("G", new /obj/item/stack/sheet/glass(first_marker("G"), 10))

/datum/bot_scenario/traitor_disk_autolathe/New()
	. = ..()
	max_goal_attempts = 6 //the download goal hands over to the print errand, and is issued again after

/datum/bot_scenario/traitor_disk_autolathe/make_goal()
	var/datum/objective/download/O = new
	O.target_amount = 10
	O.owner = bot.mind
	var/path = text2path("/datum/bot_goal/traitor_download")
	return new path(O)

/datum/bot_scenario/traitor_disk_autolathe/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (locate(/obj/item/disk/tech_disk) in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/traitor_disk_autolathe/release_run()
	qdel(lathe)
	for(var/obj/item/I in placed["M"] + placed["G"])
		qdel(I)

/// An assistant's radioed ask for a print: the cargo technician feeds the empty lathe, prints the crowbar and takes it over.
/datum/bot_scenario/duty/cargo_print_for
	name = "cargo: an assistant asked for a crowbar off the autolathe, and the technician prints it and brings it over"
	desc = "An assistant across the room has asked Cargo for a crowbar. The cargo technician fetches metal for the empty autolathe, prints the crowbar and sets it down beside the assistant."
	job = "Cargo Technician"
	time_limit = 120 SECONDS
	layout = list(
		"############",
		"#B.........#",
		"#.....A....#",
		"#.M.......C#",
		"############")
	var/obj/machinery/autolathe/lathe
	var/mob/living/carbon/human/asker
	var/datum/bot_request/request

/datum/bot_scenario/duty/cargo_print_for/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/cargo_print_for")

/datum/bot_scenario/duty/cargo_print_for/setup()
	lathe = place("A", new /obj/machinery/autolathe(first_marker("A")))
	place("M", new /obj/item/stack/sheet/metal(first_marker("M"), 10))

/datum/bot_scenario/duty/cargo_print_for/post_spawn()
	..()
	asker = second_bot(first_marker("C"), "Ash Asker")
	var/kind_type = text2path("/datum/bot_request_kind/lathe_print")
	var/datum/bot_request_kind/kind = kind_type ? (locate(kind_type) in GLOB.bot_request_kinds) : null
	var/list/asks = GLOB.vars["bot_lathe_asks"]
	if(!kind || !islist(asks))
		return
	request = bot_new_request(kind, asker, FREQ_COMMON, get_turf(asker))
	request.detail = /obj/item/crowbar
	asks[request] = TRUE

/datum/bot_scenario/duty/cargo_print_for/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/crowbar/C in range(1, asker))
		if(isturf(C.loc) && C.materials?[MAT_METAL])
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/cargo_print_for/release_run()
	var/list/asks = GLOB.vars["bot_lathe_asks"]
	if(islist(asks))
		asks -= request
	qdel(lathe)
	for(var/obj/item/I in placed["M"])
		qdel(I)

/// The drink brought over is drunk by whoever asked for it.
/datum/bot_scenario/drink_to_go/drunk
	name = "bar: a drink carried over to a crewman who asked for it is drunk by them"
	desc = "The same, the customer a crew member of its own: once the glass is set down beside them they pick it up and drink it."

/datum/bot_scenario/drink_to_go/drunk/post_spawn()
	customer = second_bot(first_marker("C"), "Dee Drinker")
	customer.bot_brain.gym_scripted = FALSE
	customer.bot_brain.next_wander_time = world.time + 10 MINUTES //stays where it is
	brain.gym_scripted = FALSE

/datum/bot_scenario/drink_to_go/drunk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(glass))
		return BOT_GYM_PASS
	return glass.reagents.total_volume < 30 && (glass in customer.held_items) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The detective's photos (goals/hop_extras.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/detective_photo
	name = "detective: with a camera, it photographs the body before it scans it"
	desc = "A body on the floor and a detective with a camera and its scanner. It takes a photo of the scene, then scans the body."
	job = "Detective"
	time_limit = 40 SECONDS
	kit_backpack = list(/obj/item/camera/detective, /obj/item/detective_scanner)
	layout = list(
		"#########",
		"#B......#",
		"#.....V.#",
		"#########")
	var/mob/living/carbon/human/body

/datum/bot_scenario/detective_photo/post_spawn()
	body = stand_in(first_marker("V"), "Vic Body")
	body.mind_initialize()
	body.mind.assigned_role = "Assistant"
	body.death()
	brain.note_casualty(body)
	..()

/datum/bot_scenario/detective_photo/make_goal()
	return new /datum/bot_goal/investigate_body(body)

/datum/bot_scenario/detective_photo/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/photo/P in bot.GetAllContents())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/detective_photo/release_run()
	GLOB.bot_closed_cases -= REF(body)

// ---------------------------------------------------------------------------------------------
// The firing range (goals/hop_extras.dm)
// ---------------------------------------------------------------------------------------------

/// A target that counts what hits it.
/obj/item/target/bot_gym_counting
	var/hits = 0

/obj/item/target/bot_gym_counting/bullet_act(obj/item/projectile/P)
	hits++
	return ..()

/datum/bot_scenario/duty/firing_range
	name = "security: a quiet shift, an officer goes to the range and puts a few shots into the target"
	desc = "An officer with a disabler and a target at the far end of the room. It stands a few tiles back and fires three to six shots at it, a moment apart."
	job = "Security Officer"
	time_limit = 40 SECONDS
	kit_backpack = list(/obj/item/gun/energy/disabler)
	layout = list(
		"###########",
		"#B........#",
		"#.......T.#",
		"###########")
	var/obj/item/target/bot_gym_counting/board

/datum/bot_scenario/duty/firing_range/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/firing_range")

/datum/bot_scenario/duty/firing_range/setup()
	for(var/obj/item/storage/toolbox/X in first_marker("T")) //T is a toolbox in the legend
		qdel(X)
	board = place("T", new /obj/item/target/bot_gym_counting(first_marker("T")))

/datum/bot_scenario/duty/firing_range/post_spawn()
	..()
	brain.register_security()

/datum/bot_scenario/duty/firing_range/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return board.hits >= 3 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/firing_range/release_run()
	qdel(board)

// ---------------------------------------------------------------------------------------------
// The Captain's inspections (goals/hop_extras.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/captain_inspection
	name = "captain: inspects a department, looks about, and finds the mess on the floor"
	desc = "A Captain and a room with blood on the floor in three places. It walks in, has a look about and notes the mess (the janitor's to be called for)."
	job = "Captain"
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#..o.o.o.#",
		"##########")

/datum/bot_scenario/duty/captain_inspection/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/captain_inspection")

/datum/bot_scenario/duty/captain_inspection/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "INSPECTION:"))
			if(findtext(line, "3 mess"))
				return BOT_GYM_PASS
			fail_reason = copytext(line, findtext(line, "INSPECTION:"))
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/captain_inspection/setup()
	for(var/turf/T in markers["o"])
		place("o", new /obj/effect/decal/cleanable/blood(T))

/datum/bot_scenario/duty/captain_inspection/release_run()
	for(var/obj/effect/decal/cleanable/C in placed["o"])
		qdel(C)

/// Behind the bar with nothing to do: a while on one spot, then along to another. It used to stand four minutes and more.
/datum/bot_scenario/duty/bar_moves_along
	name = "bar: nothing ordered and the counter full, the bartender doesn't stand on one tile two minutes"
	desc = "Four drinks out on the counter, two drinks dispensers, nobody ordering. The bartender stays behind the bar, a while in one spot and then another, never two minutes on the same tile."
	job = "Bartender"
	time_limit = 170 SECONDS
	layout = list(
		"##########",
		"#B.QQ....#",
		"#..t.....#",
		"##########")
	var/longest_still = 0
	var/still_since

/datum/bot_scenario/duty/bar_moves_along/New()
	. = ..()
	duty_type = /datum/bot_duty/bartender

/datum/bot_scenario/duty/bar_moves_along/setup()
	for(var/turf/T in markers["Q"])
		place("Q", new /obj/machinery/chem_dispenser/drinks(T))
	var/list/tables = markers["t"]
	for(var/i in 1 to 4)
		var/obj/item/reagent_containers/food/drinks/drinkingglass/G = new(tables[1])
		G.reagents.add_reagent(/datum/reagent/consumable/ethanol/beer, 30)
		place("t", G)

/datum/bot_scenario/duty/bar_moves_along/post_spawn()
	..()
	still_since = world.time
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(moved))

/datum/bot_scenario/duty/bar_moves_along/proc/moved()
	SIGNAL_HANDLER
	longest_still = max(longest_still, world.time - still_since)
	still_since = world.time

/datum/bot_scenario/duty/bar_moves_along/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/now_still = world.time - still_since
	if(max(longest_still, now_still) >= 2 MINUTES)
		fail_reason = "stood [round(max(longest_still, now_still) / 10)] s on one tile"
		return BOT_GYM_FAIL
	return world.time > start_time + 160 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/bar_moves_along/on_timeout()
	return check()

/datum/bot_scenario/duty/bar_moves_along/release_run()
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	for(var/obj/O in placed["Q"] + placed["t"])
		qdel(O)

// ---------------------------------------------------------------------------------------------
// Monsters on the station (goals/monster_response.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/monster_officer
	name = "monsters: a space carp in the room, an officer goes for it before it bites anybody"
	desc = "An officer with a baton and a carp at the far end of the room, held where it is. The officer takes it on."
	job = "Security Officer"
	time_limit = 20 SECONDS
	kit_hands = list(/obj/item/melee/baton/loaded)
	layout = list(
		"##########",
		"#B.......#",
		"#......X.#",
		"##########")
	var/mob/living/simple_animal/hostile/carp/carp

/datum/bot_scenario/monster_officer/make_goal()
	return null

/datum/bot_scenario/monster_officer/post_spawn()
	..()
	brain.gym_scripted = FALSE
	brain.register_security()
	carp = new(first_marker("X"))
	carp.AIStatus = AI_OFF //held where it is: it never goes for anybody, so a fight is the bot's own doing
	carp.toggle_ai(AI_OFF)

/datum/bot_scenario/monster_officer/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.attacker == carp)
		return BOT_GYM_PASS
	// Put down by the loose-creature duty (goals/sabotage_slimes.dm) is going for it too: in a full gym's crowd that came before the fight
	// (3 of the night's 27 full gyms, night 2026-12-06)
	return (carp && (QDELETED(carp) || carp.stat == DEAD)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/monster_officer/release_run()
	qdel(carp)

/datum/bot_scenario/monster_officer/assistant
	name = "monsters: a space carp in the room, a timid assistant gets clear of it"
	desc = "The same carp, and an assistant with nothing to hit it with and little nerve: it doesn't stand about by it, it gets away."
	job = "Assistant"
	kit_hands = null

/datum/bot_scenario/monster_officer/assistant/post_spawn()
	brain.gym_scripted = FALSE
	// The plain playstyle first: a hunter's (rolled at spawn) has nerve 0.7 at least and goes for monsters, and a timid hunter, which no
	// round makes, went for the carp with its fists in 2 of the night's full gyms (night 2026-12-06)
	brain.set_playstyle(BOT_STYLE_NORMAL)
	brain.nerve = 0.2
	carp = new(first_marker("X"))
	carp.toggle_ai(AI_OFF)
	bot.forceMove(get_step(get_step(carp, WEST), WEST)) //two tiles from it, with the room behind it to get away into

/datum/bot_scenario/monster_officer/assistant/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.attacker == carp)
		fail_reason = "went for it with nothing to hit it with"
		return BOT_GYM_FAIL
	return istype(brain.current_goal, /datum/bot_goal/run_from) || get_dist(bot, carp) >= 6 ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A dish carried over to a crewman who radioed for it, and eaten by them.
/datum/bot_scenario/meal_to_go
	name = "kitchen: a dish carried over to a crewman who radioed for it is eaten by them"
	desc = "A burger on the counter for a crewman at the far end of a long room. The cook takes it over and sets it down beside them; they eat it."
	job = "Cook"
	time_limit = 60 SECONDS
	layout = list(
		"#####################",
		"#Bt................C#",
		"#...................#",
		"#####################")
	var/obj/item/reagent_containers/food/snacks/burger/plain/dish
	var/mob/living/carbon/human/customer
	var/bites_before

/datum/bot_scenario/meal_to_go/setup()
	var/list/tables = markers["t"]
	dish = new(tables[1])
	place("t", dish)

/datum/bot_scenario/meal_to_go/post_spawn()
	..()
	customer = second_bot(first_marker("C"), "Hal Hungry")
	customer.bot_brain.gym_scripted = FALSE
	customer.bot_brain.next_wander_time = world.time + 10 MINUTES
	brain.gym_scripted = FALSE

/datum/bot_scenario/meal_to_go/make_goal()
	var/path = text2path("/datum/bot_goal/deliver_item")
	return path ? new path(dish, customer) : null

/datum/bot_scenario/meal_to_go/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(dish))
		return BOT_GYM_PASS //eaten up
	return (dish in customer.held_items) && dish.bitecount > 0 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/meal_to_go/release_run()
	qdel(dish)

// ---------------------------------------------------------------------------------------------
// Station bots in the way (bot_items.dm try_clear_obstruction())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/past_a_mule
	name = "doors: a MULE parked in a one-wide corridor, it goes the other way round instead of walking into it"
	desc = "A MULE, which can't be swapped with or pushed, stands in the short way to the far table. The bot gives that way up and goes round by the other corridor."
	job = "Assistant"
	time_limit = 30 SECONDS
	layout = list(
		"##########",
		"#B...X..t#",
		"#.######.#",
		"#........#",
		"##########")
	var/mob/living/simple_animal/bot/mulebot/mule

/datum/bot_scenario/past_a_mule/setup()
	mule = new(first_marker("X"))
	mule.on = FALSE

/datum/bot_scenario/past_a_mule/make_goal()
	var/obj/structure/table/T = locate() in first_marker("t")
	return new /datum/bot_goal/walk_up_to(T)

/datum/bot_scenario/past_a_mule/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return get_dist(bot, first_marker("t")) <= 1 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/past_a_mule/release_run()
	qdel(mule)

// ---------------------------------------------------------------------------------------------
// The death factory (goals/sabotage_deathtrap.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/deathtrap_emag
	name = "deathtrap: a traitor with an emag burns out the recycler's safety sensors"
	desc = "A traitor with an emag and the disposal room's recycler. It walks up to it, nobody about, and emags it: the bins kill now."
	job = "Janitor"
	time_limit = 30 SECONDS
	kit_backpack = list(/obj/item/card/emag)
	layout = list(
		"#########",
		"#B.....R#",
		"#########")
	var/obj/machinery/recycler/recycler

/datum/bot_scenario/deathtrap_emag/setup()
	recycler = place("R", new /obj/machinery/recycler(first_marker("R")))

/datum/bot_scenario/deathtrap_emag/make_goal()
	var/path = text2path("/datum/bot_goal/emag_recycler")
	return path ? new path(recycler) : null

/datum/bot_scenario/deathtrap_emag/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (recycler.obj_flags & EMAGGED) && brain.vars["deathtrap_ready"] ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/deathtrap_emag/release_run()
	qdel(recycler)

/// The trap set, a traitor stuffs somebody it has in cuffs, alive and awake, into the bin.
/datum/bot_scenario/disposals_prank/deathtrap
	name = "deathtrap: the recycler emagged, a traitor puts somebody it has in cuffs into the bin, alive"
	desc = "The trap's set. A traitor alone with a cuffed crewman, awake, and a bin nearby: it drags them over, stuffs them in and flushes."

/datum/bot_scenario/disposals_prank/deathtrap/post_spawn()
	victim = stand_in(first_marker("C"), "Casey Visitor")
	victim.handcuffed = new /obj/item/restraints/handcuffs(victim)
	victim.update_handcuffed()
	bot.mind.add_antag_datum(/datum/antagonist/traitor)
	if("deathtrap_ready" in brain.vars)
		brain.vars["deathtrap_ready"] = TRUE

/// Seen stuffing somebody alive into the bin: called in.
/datum/bot_scenario/disposals_prank/deathtrap/seen
	name = "deathtrap: somebody who sees a crewman stuffed alive into the bin calls it in"
	desc = "The same, with a crewman of the station looking on from across the room. Once the cuffed crewman goes in, the witness calls it in to Security."
	var/mob/living/carbon/human/witness

/datum/bot_scenario/disposals_prank/deathtrap/seen/post_spawn()
	..()
	witness = second_bot(locate(first_marker("o").x - 1, first_marker("o").y, first_marker("o").z), "Wes Witness")
	witness.bot_brain.gym_scripted = FALSE
	witness.bot_brain.next_wander_time = world.time + 10 MINUTES

/datum/bot_scenario/disposals_prank/deathtrap/seen/make_goal()
	// The trap's victim stuffed regardless of being seen: the witness is the point here
	if(goal_attempts > 1)
		return null
	var/path = text2path("/datum/bot_goal/stuff_in_bin")
	var/obj/machinery/disposal/bin/B = first_placed("n")
	return path ? new path(victim, B) : null

/datum/bot_scenario/disposals_prank/deathtrap/seen/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "called in") && findtext(line, "Attempted Murder")) //the arena has no Security for the record: the call's what counts
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The janitor's lizard is coded hostile (it hunts cockroaches) but harms nobody: left alone.
/datum/bot_scenario/monster_officer/lizard
	name = "monsters: the janitor's pet lizard isn't a monster: an officer leaves it alone"
	desc = "MetaStation's Wags-His-Tail: a hostile mob by its type, two damage at most. The officer doesn't go for it."
	time_limit = 10 SECONDS

/datum/bot_scenario/monster_officer/lizard/post_spawn()
	brain.gym_scripted = FALSE
	brain.register_security()
	carp = null
	lizard = new(first_marker("X"))
	lizard.toggle_ai(AI_OFF)

/datum/bot_scenario/monster_officer/lizard/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.attacker == lizard)
		fail_reason = "went for the lizard"
		return BOT_GYM_FAIL
	return world.time > start_time + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/monster_officer/lizard/release_run()
	qdel(lizard)

/datum/bot_scenario/monster_officer
	var/mob/living/simple_animal/hostile/lizard/lizard

/// In a fight, the trap set: the one it's knocked down goes in the bin alive, not finished on the floor.
/datum/bot_scenario/disposals_prank/deathtrap/fight
	name = "deathtrap: the trap set, a traitor in a fight with somebody it's knocked down puts them in the bin"
	desc = "The trap's set. A traitor fighting a crewman who's on the floor, stunned: it stops hitting, drags them to the bin and flushes them."

/datum/bot_scenario/disposals_prank/deathtrap/fight/post_spawn()
	victim = stand_in(first_marker("C"), "Casey Visitor")
	victim.Paralyze(40 SECONDS)
	bot.mind.add_antag_datum(/datum/antagonist/traitor)
	if("deathtrap_ready" in brain.vars)
		brain.vars["deathtrap_ready"] = TRUE
	brain.gym_scripted = FALSE
	brain.on_attacked(victim, "punched", null) //in the fight with them

/datum/bot_scenario/disposals_prank/deathtrap/fight/make_goal()
	return null

/// A fight that broke into a goal (a traitor_kill's strike) goes back to that goal once it's off, and assign_goal() turns the bin down
/// then: called off and turned down, handle_combat() went on with nobody to fight, "Cannot read null.stat" three times in half a second
/// (Bot Shift fin1205c run3, Perry Nakata). With a goal behind the fight, the bin isn't tried and the fight goes on.
/datum/bot_scenario/disposals_prank/deathtrap/fight/goal_behind
	name = "deathtrap: a fight that broke into a goal isn't called off for the bin"
	desc = "The trap's set and the traitor has somebody down, but the fight came in the middle of a goal it'll go back to: try_deathtrap_on() leaves the fight as it is."

/datum/bot_scenario/disposals_prank/deathtrap/fight/goal_behind
	/// What try_deathtrap_on() did in the fight's first moment (verdict_now())
	var/verdict

/datum/bot_scenario/disposals_prank/deathtrap/fight/goal_behind/post_spawn()
	..()
	brain.vars["deathtrap_ready"] = FALSE //verdict_now() asks try_deathtrap_on() itself, before the fight's own tick can
	// Judged here, in the fight's first moment: at the first check, in a full gym's crowd the bot's own first look had come first, seen the
	// victim down and left the fight (2 of the night's 24 full gyms, night 2026-12-06: "setup: not in the fight").
	verdict = verdict_now()

/datum/bot_scenario/disposals_prank/deathtrap/fight/goal_behind/proc/verdict_now()
	if(brain.attacker != victim)
		fail_reason = "setup: not in the fight with [victim]"
		return BOT_GYM_FAIL
	var/datum/bot_goal/old = brain.current_goal
	brain.current_goal = new /datum/bot_goal
	var/took = brain.try_deathtrap_on(victim)
	brain.current_goal = old
	if(took || brain.attacker != victim)
		fail_reason = "the fight was called off for the bin with a goal to go back to (attacker now [brain.attacker || "nobody"])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/disposals_prank/deathtrap/fight/goal_behind/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return verdict || verdict_now()

// ---------------------------------------------------------------------------------------------
// Re-airing a room (goals/atmos_reair.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/reair_room
	name = "atmos: a hole's just been shut and the room's thin, the technician brings an air canister and fills it"
	desc = "The room's at half pressure, its hole just patched. An air canister across the room: the atmos technician drags it over, sets it to one atmosphere, opens it, and shuts it again once the room's back up."
	job = "Atmospheric Technician"
	time_limit = 90 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#..X...Q.#",
		"#........#",
		"##########")
	var/obj/machinery/portable_atmospherics/canister/air/canister
	var/turf/hole

/datum/bot_scenario/duty/reair_room/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/reair_room")

/datum/bot_scenario/duty/reair_room/setup()
	canister = place("Q", new /obj/machinery/portable_atmospherics/canister/air(first_marker("Q")))
	hole = first_marker("X")
	for(var/turf/open/T in arena_area)
		var/datum/gas_mixture/G = T.return_air()
		for(var/gas in G.moles)
			G.moles[gas] *= 0.5
		T.air_update_turf()
	var/list/shut = GLOB.vars["bot_shut_holes"]
	if(islist(shut))
		shut[hole] = world.time

/datum/bot_scenario/duty/reair_room/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/gas_mixture/G = hole.return_air()
	if(G.return_pressure() >= 90 && !canister.valve_open && get_dist(canister, hole) <= 3)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/reair_room/on_timeout()
	var/datum/gas_mixture/G = hole.return_air()
	fail_reason = "the room at [round(G.return_pressure())] kPa, the canister [canister.valve_open ? "open" : "shut"], [get_dist(canister, hole)] tiles from the hole"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/reair_room/release_run()
	var/list/shut = GLOB.vars["bot_shut_holes"]
	if(islist(shut))
		shut -= hole
	qdel(canister)

/// Brigged, and a note on the record: when, where, how long, for what and by whom.
/datum/bot_scenario/brigged/record_note
	name = "brig: once the timer's started, the officer puts a note on the prisoner's security record"
	desc = "The usual brigging, with a security record for the prisoner: once sentenced, the record's notes say the cell, the minutes, the charge and the officer."
	var/datum/data/record/record

/datum/bot_scenario/brigged/record_note/post_spawn()
	..()
	// A name of its own: runs side by side share the records, and find_record() takes the first by name
	prisoner.real_name = "Pat Prisoner [run_index]"
	prisoner.name = prisoner.real_name
	var/obj/item/card/id/card = prisoner.wear_id
	if(istype(card))
		card.registered_name = prisoner.real_name
	record = new
	record.fields["name"] = prisoner.real_name
	record.fields["id"] = "gym[rand(1, 99999)]"
	record.fields["criminal"] = "*Arrest*"
	record.fields["mi_crim"] = list()
	record.fields["ma_crim"] = list()
	record.fields["notes"] = "No notes."
	GLOB.data_core.security += record

/datum/bot_scenario/brigged/record_note/check()
	. = ..()
	if(. != BOT_GYM_PASS)
		return
	if(!findtext(record.fields["notes"], "brigged in"))
		fail_reason = "notes: [record.fields["notes"]]"
		return BOT_GYM_FAIL

/datum/bot_scenario/brigged/record_note/release_run()
	GLOB.data_core.security -= record
	return ..()

// ---------------------------------------------------------------------------------------------
// The Captain's medals (goals/hop_extras.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/captain_medal
	name = "captain: opens the medal box with its ID and pins a medal on the crew's best worker"
	desc = "A Captain with its ID, the locked medal box on a table, an engineer who's patched five holes and an assistant who's done nothing. It unlocks the box, takes a medal out (not its own), walks to the engineer and pins it on the jumpsuit."
	job = "Captain"
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#B..t....#",
		"#......e.#",
		"#.a......#",
		"##########")
	var/mob/living/carbon/human/engineer
	var/mob/living/carbon/human/idler

/datum/bot_scenario/duty/captain_medal/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/captain_medal")

/datum/bot_scenario/duty/captain_medal/setup()
	place("t", new /obj/item/storage/lockbox/medal(first_marker("t")))

/datum/bot_scenario/duty/captain_medal/post_spawn()
	engineer = second_bot(first_marker("e"), "Tess Harlow")
	engineer.bot_brain.vars["hull_patched"] = 5
	idler = second_bot(first_marker("a"), "Joe Pell")
	give_job_id(list(ACCESS_CAPTAIN))
	..()

/datum/bot_scenario/duty/captain_medal/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/clothing/accessory/medal/M in idler.w_uniform)
		fail_reason = "pinned it on the idler"
		return BOT_GYM_FAIL
	for(var/obj/item/clothing/accessory/medal/M in engineer.w_uniform)
		if(istype(M, /obj/item/clothing/accessory/medal/gold/captain))
			fail_reason = "gave its own medal away"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/captain_medal/release_run()
	qdel(first_placed("t"))
	qdel(engineer)
	qdel(idler)

/// Shift w1c run 11: an officer at 13 health with 85 brute climbed into the Brig's sleeper, got 10u of kelotane (burn medicine) and
/// nothing more, and died in it.
/datum/bot_scenario/sleeper_doses_itself
	name = "sleeper: badly beaten, it doses itself for brute and keeps at it till it's well"
	desc = "A bot at 85 brute beside a sleeper. It climbs in, injects bicaridine (not kelotane), and keeps dosing from inside till it's over 80 health, alive."
	layout = list(
		"#######",
		"#B.2..#",
		"#######")
	time_limit = 120 SECONDS
	var/obj/machinery/sleeper/sleeper

/datum/bot_scenario/sleeper_doses_itself/setup()
	sleeper = place("2", new /obj/machinery/sleeper(first_marker("2")))

/datum/bot_scenario/sleeper_doses_itself/post_spawn()
	bot.adjustBruteLoss(85)

/datum/bot_scenario/sleeper_doses_itself/make_goal()
	return new /datum/bot_goal/seek_medbay_healing()

/datum/bot_scenario/sleeper_doses_itself/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.reagents.has_reagent(/datum/reagent/medicine/kelotane))
		fail_reason = "kelotane for brute"
		return BOT_GYM_FAIL
	return bot.health >= 80 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/sleeper_doses_itself/release_run()
	qdel(sleeper)

/// Bot Shift night3 run3, Shay Okonkwo: poisoned down to 15 health, it climbed into a stock sleeper, which has nothing for poison, and lay
/// there three minutes getting nothing.
/datum/bot_scenario/sleeper_doses_itself/poisoned
	name = "sleeper: poisoned, it doesn't lie in a sleeper that has nothing for poison"
	desc = "A bot at 70 toxin damage beside a stock sleeper (no antitoxin in it). It doesn't climb in."
	time_limit = 20 SECONDS

/datum/bot_scenario/sleeper_doses_itself/poisoned/post_spawn()
	bot.adjustToxLoss(70)

/datum/bot_scenario/sleeper_doses_itself/poisoned/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.loc == sleeper)
		fail_reason = "climbed into a sleeper with nothing in it for poison"
		return BOT_GYM_FAIL
	return world.time > start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The same sleeper with a beating on top: it's dosed for the brute, and climbs out once there's nothing more it gives and nothing working.
/datum/bot_scenario/sleeper_doses_itself/poisoned/and_beaten
	name = "sleeper: beaten and poisoned, it climbs out once the sleeper's done all it can"
	desc = "A bot at 30 brute and 60 toxin damage beside a stock sleeper. It climbs in for the brute and is dosed for it, and gets out once there's nothing left the sleeper gives it."
	time_limit = 150 SECONDS

/datum/bot_scenario/sleeper_doses_itself/poisoned/and_beaten/post_spawn()
	bot.adjustBruteLoss(30)
	bot.adjustToxLoss(60)

/datum/bot_scenario/sleeper_doses_itself/poisoned/and_beaten/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("climbed into"))
		return BOT_GYM_PENDING
	return bot.loc != sleeper ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The Warden's armory round (goals/warden_armory.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/armory_round
	name = "warden: counts the armory, calls in a missing gun, charges a flat one and racks it again"
	desc = "The shift's first count had two energy guns and a shotgun; one energy gun is gone, and the one left is at a fifth. The Warden counts, calls in the missing one, takes the flat one to the recharger and puts it back on its rack charged."
	job = "Warden"
	time_limit = 120 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#..k.k...#",
		"#.......q#",
		"##########")
	var/obj/item/gun/energy/e_gun/flat

/datum/bot_scenario/duty/armory_round/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/armory_round")

/datum/bot_scenario/duty/armory_round/setup()
	var/list/racks = markers["k"]
	place("k", new /obj/structure/rack(racks[1]))
	place("k", new /obj/structure/rack(racks[2]))
	flat = new(racks[1])
	place("k", flat)
	flat.cell.charge = flat.cell.maxcharge * 0.2
	flat.update_icon()
	place("k", new /obj/item/gun/ballistic/shotgun/riot(racks[2]))
	var/obj/machinery/recharger/R = place("q", new /obj/machinery/recharger(first_marker("q")))
	R.anchored = TRUE
	GLOB.vars["bot_armory_counts"][REF(arena_area)] = list(/obj/item/gun/energy/e_gun = 2, /obj/item/gun/ballistic/shotgun/riot = 1)

/datum/bot_scenario/duty/armory_round/post_spawn()
	..()
	brain.register_security()

/datum/bot_scenario/duty/armory_round/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/called = FALSE
	for(var/line in transcript)
		if(findtext(line, "ARMORY: short") && findtext(line, "energy gun"))
			called = TRUE
	if(!called)
		return BOT_GYM_PENDING
	var/list/racks = markers["k"]
	if(flat.loc == racks[1] && flat.cell.charge >= flat.cell.maxcharge * 0.9)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/armory_round/release_run()
	var/list/counts = GLOB.vars["bot_armory_counts"]
	counts -= REF(arena_area)
	for(var/atom/A in placed["k"] + placed["q"])
		qdel(A)
	return ..()

// Tonight's full gyms (night 2026-12-05): officers in other arenas had energy guns, and the one gone from this armory was taken for theirs.
/datum/bot_scenario/duty/armory_round/other_arena
	name = "warden: an officer of another of the gym's arenas with an energy gun doesn't stand for the one gone from this armory"
	desc = "As the armory round, with a Security Officer holding an energy gun behind the wall, a bot of another arena as in a full gym. The Warden still calls the missing gun in."
	layout = list(
		"##########",
		"#B.......#",
		"#..k.k...#",
		"#.......q#",
		"##########",
		"#o.......#",
		"##########")
	var/mob/living/carbon/human/officer

/datum/bot_scenario/duty/armory_round/other_arena/post_spawn()
	..()
	officer = second_bot(first_marker("o"), "Sam Elsewhere")
	officer.mind.assigned_role = "Security Officer"
	officer.bot_brain.gym_run = null //another arena's
	STOP_PROCESSING(SSprocessing, officer.bot_brain) //it stands there: only the gun in its hand matters
	officer.put_in_hands(new /obj/item/gun/energy/e_gun(get_turf(officer)))

/datum/bot_scenario/duty/armory_round/other_arena/release_run()
	if(!QDELETED(officer))
		qdel(officer)
	return ..()

// ---------------------------------------------------------------------------------------------
// Contraband sweeps (goals/contraband_sweep.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/contraband_sweep
	name = "sweep: an officer goes through the lockers, finds a stashed emag and puts it in evidence"
	desc = "Two shut lockers, an emag in one, and the evidence locker. The officer opens both, takes the emag, shuts them again, and puts the emag in the evidence locker."
	job = "Security Officer"
	time_limit = 90 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#..k..k..#",
		"#.......q#",
		"##########")
	var/obj/item/card/emag/stash

/datum/bot_scenario/duty/contraband_sweep/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/contraband_sweep")

/datum/bot_scenario/duty/contraband_sweep/setup()
	var/list/spots = markers["k"]
	var/obj/structure/closet/empty_one = place("k", new /obj/structure/closet(spots[1]))
	var/obj/structure/closet/stash_one = place("k", new /obj/structure/closet(spots[2]))
	empty_one.close()
	stash = new(stash_one)
	stash_one.close()
	var/obj/structure/closet/secure_closet/evidence/E = place("q", new /obj/structure/closet/secure_closet/evidence(first_marker("q")))
	E.locked = FALSE
	E.update_icon()

/datum/bot_scenario/duty/contraband_sweep/post_spawn()
	..()
	brain.register_security()

/datum/bot_scenario/duty/contraband_sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/closet/E = first_placed("q")
	if(stash.loc != E)
		return BOT_GYM_PENDING
	for(var/obj/structure/closet/C in placed["k"])
		if(C.opened)
			return BOT_GYM_PENDING //shut again first
	return BOT_GYM_PASS

/datum/bot_scenario/duty/contraband_sweep/release_run()
	var/list/swept = GLOB.vars["bot_swept_lockers"]
	for(var/atom/A in placed["k"] + placed["q"])
		swept -= REF(A)
		qdel(A)
	qdel(stash)

/datum/bot_scenario/duty/evidence_hand_in
	name = "sweep: an officer with an emag it picked up puts it in the evidence locker"
	desc = "An officer with a found emag in its bag and the evidence locker in the room, no lockers to sweep. It puts the emag in evidence."
	job = "Security Officer"
	time_limit = 60 SECONDS
	layout = list(
		"#######",
		"#B...q#",
		"#######")
	var/obj/item/card/emag/found

/datum/bot_scenario/duty/evidence_hand_in/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/contraband_sweep")

/datum/bot_scenario/duty/evidence_hand_in/setup()
	var/obj/structure/closet/secure_closet/evidence/E = place("q", new /obj/structure/closet/secure_closet/evidence(first_marker("q")))
	E.locked = FALSE
	E.update_icon()

/datum/bot_scenario/duty/evidence_hand_in/post_spawn()
	found = new(bot.back || get_turf(bot))
	..()
	brain.register_security()

/datum/bot_scenario/duty/evidence_hand_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return found.loc == first_placed("q") ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/evidence_hand_in/release_run()
	qdel(first_placed("q"))
	qdel(found)

// ---------------------------------------------------------------------------------------------
// ID checks (goals/security_id_check.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/id_check
	name = "id check: an officer at its post catches somebody wearing the Captain's ID, and lets the honest one by"
	desc = "An officer at its post; an assistant with its own ID and another wearing the Captain's. It asks both, lets the first go, and arrests the second for theft."
	job = "Security Officer"
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#B..a...#",
		"#...c...#",
		"#########")
	var/mob/living/carbon/human/honest
	var/mob/living/carbon/human/thief

/datum/bot_scenario/duty/id_check/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/id_check")

/datum/bot_scenario/duty/id_check/post_spawn()
	honest = second_bot(first_marker("a"), "Lou Varga")
	var/obj/item/card/id/mine = new(honest)
	mine.registered_name = honest.real_name
	mine.assignment = "Assistant"
	honest.equip_to_slot_or_del(mine, ITEM_SLOT_ID)
	thief = second_bot(first_marker("c"), "Dale Moss")
	var/obj/item/card/id/captains = new /obj/item/card/id/captains_spare(thief)
	captains.registered_name = "Rhea Stone"
	captains.assignment = "Captain"
	thief.equip_to_slot_or_del(captains, ITEM_SLOT_ID)
	..()
	brain.register_security()
	bot.equip_to_slot_or_del(new /obj/item/restraints/handcuffs(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/duty/id_check/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/honest_ok = FALSE
	for(var/line in transcript)
		if(findtext(line, "IDCHECK: Lou Varga") && findtext(line, "fine"))
			honest_ok = TRUE
		if(findtext(line, "IDCHECK: Lou Varga is wearing"))
			fail_reason = "took the honest one's own ID for somebody else's"
			return BOT_GYM_FAIL
	if(honest_ok && (thief.handcuffed || brain.state == BOT_STATE_ARREST && brain.arrest_suspect == thief))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/id_check/release_run()
	var/list/checked = GLOB.vars["bot_id_checked"]
	checked -= REF(honest)
	checked -= REF(thief)
	qdel(honest)
	qdel(thief)

/// Pool w1c+w1d: a late-joining officer bought a duffel bag off the SecDrobe on a stroll and held it, its back taken by its own bag.
/datum/bot_scenario/stroll_buys_a_snack_not_a_bag
	name = "vending: on a stroll it buys from the snack machine, never off the wardrobe beside it"
	desc = "A bot with money between a SecDrobe and a snack machine, a stroll's purchase due five times over. It buys snacks, and nothing off the wardrobe."
	layout = list(
		"#######",
		"#q.B.Q#",
		"#######")
	time_limit = 30 SECONDS
	var/tries = 0

/datum/bot_scenario/stroll_buys_a_snack_not_a_bag/setup()
	place("q", new /obj/machinery/vending/wardrobe/sec_wardrobe(first_marker("q")))
	var/obj/machinery/vending/snack/S = place("Q", new /obj/machinery/vending/snack(first_marker("Q")))
	S.onstation = TRUE

/datum/bot_scenario/stroll_buys_a_snack_not_a_bag/make_goal()
	return null

/datum/bot_scenario/stroll_buys_a_snack_not_a_bag/post_spawn()
	..()
	give_job_id()

/datum/bot_scenario/stroll_buys_a_snack_not_a_bag/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/I in bot.GetAllContents())
		if(istype(I, /obj/item/storage/backpack) && I != bot.back || istype(I, /obj/item/clothing) && !(I in bot.get_equipped_items()))
			fail_reason = "bought [I] off the wardrobe"
			return BOT_GYM_FAIL
	if(tries >= 5)
		for(var/line in transcript)
			if(findtext(line, "bought") && findtext(line, "Getmore"))
				return BOT_GYM_PASS
		fail_reason = "bought nothing off the snack machine either"
		return BOT_GYM_FAIL
	if(world.time > brain.mid_click_until)
		tries++
		brain.next_snack_time = 0
		brain.try_vend_snack()
	return BOT_GYM_PENDING

/datum/bot_scenario/stroll_buys_a_snack_not_a_bag/release_run()
	qdel(first_placed("q"))
	qdel(first_placed("Q"))

// ---------------------------------------------------------------------------------------------
// The HoP's paperwork (goals/hop_paperwork.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/hop_paperwork
	name = "hop: writes up the transfers it did, stamps the sheet and files it, the desk's pen and stamp put back"
	desc = "A HoP with two changes from its console to write up, a desk with a paper bin, a pen and the HoP's stamp, and a filing cabinet. It writes them on a sheet, stamps it, files it in the cabinet, and leaves the pen and stamp on the desk."
	job = "Head of Personnel"
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#B......#",
		"#..ttt..#",
		"#......q#",
		"#########")
	var/obj/item/pen/pen
	var/obj/item/stamp/hop/stamp
	var/obj/structure/filingcabinet/cabinet

/datum/bot_scenario/duty/hop_paperwork/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/hop_paperwork")

/datum/bot_scenario/duty/hop_paperwork/setup()
	var/list/desk = markers["t"]
	place("t", new /obj/item/paper_bin(desk[1]))
	pen = place("t", new /obj/item/pen(desk[2]))
	stamp = place("t", new /obj/item/stamp/hop(desk[3]))
	cabinet = place("q", new /obj/structure/filingcabinet(first_marker("q")))

/datum/bot_scenario/duty/hop_paperwork/post_spawn()
	..()
	call(brain, "note_paperwork")("Lou Varga: transferred to Botanist")
	call(brain, "note_paperwork")("Dale Moss: access to Hydroponics")

/datum/bot_scenario/duty/hop_paperwork/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/paper/P = locate() in cabinet
	if(!P)
		return BOT_GYM_PENDING
	if(!findtext(P.info, "Lou Varga") || !findtext(P.info, "Dale Moss"))
		fail_reason = "filed a sheet without both changes on it"
		return BOT_GYM_FAIL
	if(!LAZYLEN(P.stamped))
		fail_reason = "filed it unstamped"
		return BOT_GYM_FAIL
	var/list/desk = markers["t"]
	if(pen.loc != desk[2] || stamp.loc != desk[3])
		return BOT_GYM_PENDING //back on the desk first
	return BOT_GYM_PASS

/datum/bot_scenario/duty/hop_paperwork/release_run()
	for(var/atom/A in placed["t"] + placed["q"])
		qdel(A)

// ---------------------------------------------------------------------------------------------
// Capstone 4: hidden research off the evidence locker (goals/science_evidence.dm)
// ---------------------------------------------------------------------------------------------

/// The officer's the bot under test; the scientist who asks is a stand-in whose duty is run by hand.
/datum/bot_scenario/evidence_for_science
	name = "capstone 4: Science asks for the emag in evidence, an officer brings it, and Illegal Technology shows on the tree"
	desc = "An emag in the evidence locker, a scientist by the destructive analyzer and an officer. The scientist asks for it on the radio, the officer takes it out of the locker and brings it over, and once it's analysed the Syndicate node is on the tree."
	job = "Security Officer"
	time_limit = 90 SECONDS
	layout = list(
		"###########",
		"#B.......q#",
		"#.........#",
		"#.s.A.C...#",
		"###########")
	var/obj/machinery/computer/rdconsole/console
	var/obj/item/card/emag/emag
	var/mob/living/carbon/human/scientist
	var/asked = FALSE

/datum/bot_scenario/evidence_for_science/setup()
	place("A", new /obj/machinery/rnd/destructive_analyzer(first_marker("A")))
	console = new /obj/machinery/computer/rdconsole/core(first_marker("C"))
	console.stored_research = new /datum/techweb
	console.SyncRDevices()
	place("C", console)
	var/obj/structure/closet/secure_closet/evidence/E = place("q", new /obj/structure/closet/secure_closet/evidence(first_marker("q")))
	E.locked = FALSE
	emag = new(E)
	E.close()

/datum/bot_scenario/evidence_for_science/make_goal()
	return null

/datum/bot_scenario/evidence_for_science/post_spawn()
	..()
	brain.register_security()
	scientist = second_bot(first_marker("s"), "Ines Kowal")
	scientist.mind.assigned_role = "Scientist"

/datum/bot_scenario/evidence_for_science/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!asked)
		asked = TRUE
		var/datum/bot_duty/D = new /datum/bot_duty/ask_evidence_for_research
		if(!D.try_start(scientist.bot_brain))
			fail_reason = "the scientist didn't ask: [console.stored_research.hidden_nodes["syndicate_basic"] ? "" : "no hidden Syndicate node, "]worth=[bot_research_worth(emag, console.stored_research)]"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(!console.stored_research.hidden_nodes["syndicate_basic"])
		return BOT_GYM_PASS
	// Delivered: the scientist's analysis takes it from there (its duty, run by hand as it's a stand-in)
	if(isturf(emag.loc) && get_dist(emag, scientist) <= 1 && !brain.is_carried(emag) && !scientist.bot_brain.current_goal)
		var/datum/bot_duty/R = new /datum/bot_duty/rnd_analysis
		scientist.bot_brain.gym_scripted = FALSE
		R.try_start(scientist.bot_brain)
	return BOT_GYM_PENDING

/datum/bot_scenario/evidence_for_science/release_run()
	var/list/asked_list = GLOB.vars["bot_evidence_asked"]
	asked_list -= REF(emag)
	qdel(first_placed("q"))
	qdel(emag)
	qdel(scientist)

/// w1e: a face behind a mask read as "Unknown", so everybody masked was "wearing somebody else's ID", a Captain in a hardsuit among them.
/datum/bot_scenario/duty/id_check_masked
	name = "id check: somebody in a gas mask with their own ID is let by, not taken for a thief"
	desc = "An officer at its post and the Captain in a gas mask, wearing the Captain's own ID. It asks, can't see the face, and lets them by."
	job = "Security Officer"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#B..c...#",
		"#########")
	var/mob/living/carbon/human/masked

/datum/bot_scenario/duty/id_check_masked/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/id_check")

/datum/bot_scenario/duty/id_check_masked/post_spawn()
	masked = second_bot(first_marker("c"), "Rhea Stone")
	var/obj/item/card/id/captains = new /obj/item/card/id/captains_spare(masked)
	captains.registered_name = masked.real_name
	captains.assignment = "Captain"
	masked.equip_to_slot_or_del(captains, ITEM_SLOT_ID)
	masked.equip_to_slot_or_del(new /obj/item/clothing/mask/gas(masked), ITEM_SLOT_MASK)
	..()
	brain.register_security()
	bot.equip_to_slot_or_del(new /obj/item/restraints/handcuffs(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/duty/id_check_masked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "IDCHECK: ") && findtext(line, "is wearing"))
			fail_reason = copytext(line, findtext(line, "IDCHECK:"))
			return BOT_GYM_FAIL
		if(findtext(line, "face hidden"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/id_check_masked/release_run()
	var/list/checked = GLOB.vars["bot_id_checked"]
	checked -= REF(masked)
	qdel(masked)

/// w1e: the Warden called in "1 laser gun short" eight times, each one a laser an officer had drawn at red alert.
/datum/bot_scenario/duty/armory_round_drawn
	name = "warden: a gun an officer has drawn from the armory isn't called in as missing"
	desc = "The first count had a laser gun, and it's in an officer's hands now. The Warden counts, and calls nothing in."
	job = "Warden"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#B..k..o#",
		"#########")
	var/mob/living/carbon/human/officer

/datum/bot_scenario/duty/armory_round_drawn/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/armory_round")

/datum/bot_scenario/duty/armory_round_drawn/setup()
	place("k", new /obj/structure/rack(first_marker("k")))
	GLOB.vars["bot_armory_counts"][REF(arena_area)] = list(/obj/item/gun/energy/laser = 1)

/datum/bot_scenario/duty/armory_round_drawn/post_spawn()
	officer = second_bot(first_marker("o"), "Pat Greer")
	officer.mind.assigned_role = "Security Officer"
	officer.bot_brain.register_security()
	officer.put_in_hands(new /obj/item/gun/energy/laser(officer))
	..()
	brain.register_security()

/datum/bot_scenario/duty/armory_round_drawn/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "ARMORY: short"))
			fail_reason = copytext(line, findtext(line, "ARMORY:"))
			return BOT_GYM_FAIL
		if(findtext(line, "ARMORY: all there"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/armory_round_drawn/release_run()
	var/list/counts = GLOB.vars["bot_armory_counts"]
	counts -= REF(arena_area)
	qdel(first_placed("k"))
	qdel(officer)

// ---------------------------------------------------------------------------------------------
// A xeno nest (goals/xeno_nest.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/clear_xeno_nest
	name = "xeno nest: an officer with a fire axe clears the eggs first, then the weed node and the resin"
	desc = "Two alien eggs, a weed node and a resin wall in the room, no xeno about. The officer smashes the eggs, then the node, then the wall."
	job = "Security Officer"
	time_limit = 90 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#..e.e...#",
		"#....n.k.#",
		"##########")
	var/list/eggs = list()
	var/obj/structure/alien/weeds/node/node
	var/obj/structure/alien/resin/wall/wall
	var/egg_gone_at = 0
	var/node_gone_at = 0

/datum/bot_scenario/duty/clear_xeno_nest/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/clear_xeno_nest")

/datum/bot_scenario/duty/clear_xeno_nest/setup()
	for(var/turf/T in markers["e"])
		var/obj/structure/alien/egg/E = new(T)
		E.status = "growing"
		eggs += place("e", E)
	node = place("n", new /obj/structure/alien/weeds/node(first_marker("n")))
	wall = place("k", new /obj/structure/alien/resin/wall(first_marker("k")))

/datum/bot_scenario/duty/clear_xeno_nest/post_spawn()
	..()
	brain.register_security()
	bot.put_in_hands(new /obj/item/twohanded/fireaxe(bot))

/datum/bot_scenario/duty/clear_xeno_nest/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/eggs_left = 0
	for(var/obj/structure/alien/egg/E in eggs)
		if(!QDELETED(E) && E.status != "burst")
			eggs_left++
	if(!eggs_left && !egg_gone_at)
		egg_gone_at = world.time
	if(QDELETED(node) && !node_gone_at)
		node_gone_at = world.time
	if(node_gone_at && eggs_left)
		fail_reason = "went for the weed node with an egg still there"
		return BOT_GYM_FAIL
	if(!eggs_left && QDELETED(node) && QDELETED(wall))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/clear_xeno_nest/release_run()
	for(var/atom/A in placed["e"] + placed["n"] + placed["k"])
		qdel(A)
	for(var/turf/T in arena_area)
		for(var/obj/structure/alien/weeds/W in T)
			qdel(W)

/// Capstone 7: the slime that goes when the pens are full. Unit-style: the choice itself, on slimes made and gone in the same tick.
/datum/bot_scenario/slime_thinning_keeps_the_frontier
	name = "capstone 7: with the pens full, a dead-end colour goes before a commoner one that can still turn into something new"
	desc = "Two grey slimes (every child of grey seen already) and three orange (dark purple, yellow and red not seen yet). The grey goes, not the commoner orange."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/slime_thinning_keeps_the_frontier/make_goal()
	return null

/datum/bot_scenario/slime_thinning_keeps_the_frontier/check()
	var/list/seen = GLOB.vars["bot_slime_colours"]
	var/list/had = seen.Copy()
	for(var/c in list("grey", "orange", "metal", "blue", "purple"))
		seen[c] = TRUE
	for(var/c in list("red", "yellow", "dark purple"))
		seen -= c
	var/list/slimes = list()
	var/turf/T = get_turf(bot)
	for(var/c in list("grey", "grey", "orange", "orange", "orange"))
		var/mob/living/simple_animal/slime/S = new(T, c)
		S.set_nutrition(S.get_hunger_nutrition() + 100)
		slimes += S
	var/mob/living/simple_animal/slime/picked = bot_commonest_slime(slimes)
	var/colour = picked?.colour
	for(var/mob/living/simple_animal/slime/S in slimes)
		qdel(S)
	seen.Cut()
	seen += had
	if(colour == "grey")
		return BOT_GYM_PASS
	fail_reason = "thinned out [colour || "nothing"]"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Capstone 9: a healing virus (goals/capstone_virus.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/healing_strain
	name = "capstone 9: a virologist tests drops of plasma in the flu, keeps the good symptoms and mixes a strain of four"
	desc = "Virology's fridge (flu, plasma), two more bottles of plasma, a dropper, a beaker and the PanDEMIC. It tests, keeps a culture of each good new symptom, mixes four into one strain, names it and bottles it."
	job = "Virologist"
	time_limit = 300 SECONDS
	layout = list(
		"##########",
		"#B..k....#",
		"#..t..P..#",
		"##########")
	var/obj/machinery/computer/pandemic/pandemic

/datum/bot_scenario/duty/healing_strain/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/healing_strain")

/datum/bot_scenario/duty/healing_strain/setup()
	// The fridge's letter is "k": "f" is a welded firelock too (bot_gym.dm), and one stood under the fridge till night 2026-12-05
	place("k", new /obj/machinery/smartfridge/chemistry/virology/preloaded(first_marker("k")))
	pandemic = place("P", new /obj/machinery/computer/pandemic(first_marker("P")))
	var/turf/T = first_marker("t")
	place("t", new /obj/item/reagent_containers/glass/beaker/large(T))
	place("t", new /obj/item/reagent_containers/dropper(T))
	place("t", new /obj/item/reagent_containers/glass/bottle/plasma(T))
	place("t", new /obj/item/reagent_containers/glass/bottle/plasma(T))

/datum/bot_scenario/duty/healing_strain/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "CAPSTONE: virus strain"))
			return BOT_GYM_PASS
		if(findtext(line, "STRAIN: gave up") || findtext(line, "STRAIN: out of plasma"))
			fail_reason = copytext(line, findtext(line, "STRAIN:"))
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/healing_strain/release_run()
	GLOB.vars["bot_strain_made"] = FALSE
	for(var/atom/A in placed["k"] + placed["P"] + placed["t"])
		qdel(A)
	for(var/turf/T in arena_area)
		for(var/obj/item/reagent_containers/glass/bottle/B in T)
			qdel(B)

// Night 2026-12-05: the virologist never fetched the dropper on the table, tested 5u of plasma at a time, and ran out after 18 tests in 4
// of the night's 30 runs.
/datum/bot_scenario/duty/healing_strain/lab_plasma_only
	name = "capstone 9: only the lab's own bottle of plasma and a dropper on the table, it tests a drop at a time"
	desc = "As capstone 9 with no plasma on the table, only the fridge's one bottle (30u). A bottle pours no less than 5u, six tests; with the dropper it tests a drop at a time and has plasma enough for its strain of four."

/datum/bot_scenario/duty/healing_strain/lab_plasma_only/setup()
	..()
	for(var/obj/item/reagent_containers/glass/bottle/plasma/B in first_marker("t"))
		placed["t"] -= B
		qdel(B)

// The night's full gyms (night 2026-12-05): the cultures poured together lost a good symptom about one mix in three (over the symptom limit
// the game drops one at random, AddSymptom()), and the virologist bottled what came out: no strain of four, in 7 of 21 full gyms.
/datum/bot_scenario/duty/healing_strain/spoiled_mix
	name = "capstone 9: the cultures poured together lose a good symptom, and the virologist pours them again"
	desc = "As capstone 9, with the first pour losing one of its good symptoms, as the game's symptom limit drops one at random about one time in three. It empties the beaker and pours the cultures again, and makes its strain of four."

/datum/bot_scenario/duty/healing_strain/spoiled_mix/issue_goal()
	if(brain.strain_tried || brain.current_goal)
		return
	brain.strain_tried = TRUE
	goal_attempts++
	brain.assign_goal(new /datum/bot_goal/healing_strain/gym_spoiled_mix(first_placed("k"), pandemic))
	log_line("started on the strain, its first pour to lose a good symptom")

/datum/bot_scenario/duty/healing_strain/spoiled_mix/check()
	. = ..()
	if(. == BOT_GYM_PENDING && bot_transcript_said("goal /datum/bot_goal/healing_strain/gym_spoiled_mix succeeded"))
		fail_reason = "bottled the spoiled mix as it came"
		return BOT_GYM_FAIL

/// The first pour loses one of its good symptoms, as the symptom limit can drop one (AddSymptom())
/datum/bot_goal/healing_strain/gym_spoiled_mix
	var/spoiled = FALSE

/datum/bot_goal/healing_strain/gym_spoiled_mix/read_mix(obj/item/reagent_containers/C)
	var/datum/disease/advance/D = ..()
	if(D && !spoiled)
		spoiled = TRUE
		for(var/datum/symptom/S as anything in D.symptoms)
			if(GLOB.bot_good_symptoms[S.type])
				D.RemoveSymptom(S)
				break
	return D

/// Capstone 7: the mutators go on one line till it's certain to mutate, not one each round the pens. Unit-style, slimes made and gone.
/datum/bot_scenario/mutator_on_the_line_to_rainbow
	name = "capstone 7: a mutator goes on the slime already dosed and at 70%, not a fresh one with the same new colours to come"
	desc = "Two grey slimes, the same four unseen children: one at 30% to mutate and undosed, one at 70% with a mutator in it already. The mutator's worth more on the second."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/mutator_on_the_line_to_rainbow/make_goal()
	return null

/datum/bot_scenario/mutator_on_the_line_to_rainbow/check()
	var/turf/T = get_turf(bot)
	var/mob/living/simple_animal/slime/fresh = new(T, "grey")
	var/mob/living/simple_animal/slime/dosed = new(T, "grey")
	fresh.mutation_chance = 30
	dosed.mutation_chance = 70
	dosed.mutator_amount = 1
	var/a = call(text2path("/proc/bot_mutator_score"))(fresh)
	var/b = call(text2path("/proc/bot_mutator_score"))(dosed)
	qdel(fresh)
	qdel(dosed)
	if(b > a)
		return BOT_GYM_PASS
	fail_reason = "fresh [a], dosed [b]"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Capstone 1, first step: a tendril (goals/necropolis.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/tendril_raid
	name = "capstone 1: a miner shoots down a tendril, gets its chest clear before the ground goes, and opens it (or backs off alive, too hurt)"
	desc = "A goliath tendril at the far end of the room and a miner with a kinetic accelerator. It closes to three tiles, shoots the tendril down (fighting what comes out of it), pulls the chest clear of the collapse, opens it and takes what's inside."
	job = "Shaft Miner"
	time_limit = 180 SECONDS
	layout = list(
		"#############",
		"#B..........#",
		"#...........#",
		"#.........z.#",
		"#...........#",
		"#############")
	var/obj/structure/spawner/lavaland/tendril
	var/next_note = 0
	var/retreated = FALSE
	var/retreated_at = 0

/datum/bot_scenario/duty/tendril_raid/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/tendril_raid")

/datum/bot_scenario/duty/tendril_raid/setup()
	tendril = place("z", new /obj/structure/spawner/lavaland/goliath(first_marker("z")))
	// Lavaland's thin air: the accelerator does its full damage only under 50 kPa (lavaland_equipment_pressure_check())
	arena_area.outdoors = TRUE
	for(var/turf/open/T in arena_area)
		var/datum/gas_mixture/G = T.return_air()
		for(var/gas in G.moles)
			G.moles[gas] *= 0.3
		T.air_update_turf()

/datum/bot_scenario/duty/tendril_raid/post_spawn()
	ADD_TRAIT(bot, TRAIT_NOBREATH, "bot gym") //the thin air isn't what's tried here: before the duty looks
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK) //a miner's kit for Lavaland's air
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen/engi(bot), ITEM_SLOT_BELT)
	var/obj/item/old = bot.wear_suit
	if(old)
		qdel(old)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/hooded/explorer(bot), ITEM_SLOT_OCLOTHING) //what a miner goes out in
	..()
	bot.put_in_hands(new /obj/item/gun/energy/kinetic_accelerator(bot))
	brain.nerve = 0.8
	brain.ores_delivered = 50 //a miner whose first load is in (miner_ore_first(), goals/mining.dm): ore comes before a tendril

/datum/bot_scenario/duty/tendril_raid/check()
	if(world.time > next_note)
		next_note = world.time + 10 SECONDS
		var/list/mobs = list()
		for(var/mob/living/simple_animal/hostile/asteroid/A in arena_area)
			mobs += "[A.name] [A.health]/[A.maxHealth]"
		var/turf/T = get_turf(bot)
		log_line("tendril [QDELETED(tendril) ? "down" : tendril.obj_integrity], [english_list(mobs, "no fauna")], [round(T?.return_air()?.return_pressure())] kPa, bot [bot.health]")
	if(bot_lost())
		return BOT_GYM_FAIL
	var/down = FALSE
	var/last_word
	for(var/line in transcript)
		if(findtext(line, "CAPSTONE: necropolis chest"))
			return BOT_GYM_PASS
		if(findtext(line, "TENDRIL: too hurt"))
			retreated = TRUE
		if(findtext(line, "TENDRIL: down after") || findtext(line, "TENDRIL: it's down"))
			down = TRUE
		if(findtext(line, "TENDRIL: "))
			last_word = copytext(line, findtext(line, "TENDRIL:"))
		// Hurt with the goliath on it, the raid dropped and the miner getting away (fight_fauna(), bot_duties.dm): backed off as well,
		// the tendril or its chest let go
		if(findtext(line, "dropping /datum/bot_goal/tendril_raid") && findtext(line, "hurt"))
			retreated = TRUE
		if(findtext(line, "TENDRIL: ") && (findtext(line, "chasm") || findtext(line, "no time") || findtext(line, "still standing")))
			fail_reason = copytext(line, findtext(line, "TENDRIL:"))
			return BOT_GYM_FAIL
		// The tendril down and the raid given up on any other way: the chest's lost, nothing comes after it (it waited out its 180 s)
		if(down && !retreated && findtext(line, "giving up on /datum/bot_goal/tendril_raid"))
			fail_reason = "the chest given up: [last_word || "no word why"]"
			return BOT_GYM_FAIL
	// Backed off hurt (two goliaths on it can be too much for anybody) and still alive half a minute on: the right call, not a failure
	if(retreated && !retreated_at)
		retreated_at = world.time
	if(retreated_at && world.time > retreated_at + 30 SECONDS && bot.stat != DEAD)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/tendril_raid/release_run()
	qdel(tendril)
	for(var/turf/T in arena_area)
		for(var/atom/movable/AM in T)
			if(istype(AM, /mob/living/simple_animal/hostile/asteroid) || istype(AM, /obj/structure/closet/crate/necropolis) || istype(AM, /obj/effect/collapse))
				qdel(AM)
		if(istype(T, /turf/open/chasm))
			T.ChangeTurf(/turf/open/floor/plating)

/// Lane Sorensen's death (Bot Shift batch real_b124_bubblegum run3): the last shot went into the tendril with two watchers on the miner, and in
/// the five seconds to the collapse they knocked it down at the edge and it went in with the chest.
/datum/bot_scenario/duty/tendril_raid/watchers
	name = "capstone 1: a tendril one shot from down with a watcher by it, the miner deals with it before the last shot"
	desc = "As the tendril raid, the tendril down to 60 and a watcher beside it, the accelerator with two damage mods on as a miner out this far has. It doesn't put the last shot in with the watcher up, and the collapse doesn't get it."
	time_limit = 120 SECONDS
	var/watchers_checked = FALSE

/datum/bot_scenario/duty/tendril_raid/watchers/setup()
	..()
	tendril.obj_integrity = 60
	new /mob/living/simple_animal/hostile/asteroid/basilisk/watcher(locate(tendril.x - 2, tendril.y + 1, tendril.z))

/datum/bot_scenario/duty/tendril_raid/watchers/post_spawn()
	..()
	var/obj/item/gun/energy/kinetic_accelerator/KA = locate() in bot.held_items
	if(KA)
		for(var/i in 1 to 2)
			var/obj/item/borg/upgrade/modkit/damage/M = new(bot)
			M.install(KA, bot)

/datum/bot_scenario/duty/tendril_raid/watchers/check()
	// Its own last shot only: shots at the watcher and the goliath brought it down too ("down after 0 shots")
	var/own_shot = FALSE
	for(var/line in transcript)
		if(findtext(line, "TENDRIL: down after") && !findtext(line, "after 0 shots"))
			own_shot = TRUE
	if(!watchers_checked && own_shot)
		watchers_checked = TRUE
		var/up = 0
		for(var/mob/living/simple_animal/hostile/asteroid/basilisk/watcher/W in arena_area)
			if(W.stat == CONSCIOUS)
				up++
		log_line("it shot the tendril down with [up] watcher\s up, at [bot.health] health")
		if(up)
			fail_reason = "the last shot went in with [up] watcher\s up"
			return BOT_GYM_FAIL
	return ..()

// ---------------------------------------------------------------------------------------------
// Capstone 10: the hijacker's kit (goals/hijack_plasma.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/hijack_kit_from_fire_closet
	name = "capstone 10: a hijacker gets its fire suit, helmet, mask and tank out of a fire closet in one stop"
	desc = "A fire closet across the room. The hijacker opens it, takes the fire suit, the red hardhat, the gas mask and the oxygen tank, and shuts it."
	time_limit = 30 SECONDS
	layout = list(
		"#########",
		"#B.....q#",
		"#########")

/datum/bot_scenario/hijack_kit_from_fire_closet/setup()
	place("q", new /obj/structure/closet/firecloset(first_marker("q")))

/datum/bot_scenario/hijack_kit_from_fire_closet/make_goal()
	var/path = text2path("/datum/bot_goal/hijack_kit")
	return new path(first_placed("q"))

/datum/bot_scenario/hijack_kit_from_fire_closet/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/have = bot.GetAllContents()
	if((locate(/obj/item/clothing/suit/fire) in have) && (locate(/obj/item/clothing/head/hardhat/red) in have) && (locate(/obj/item/tank/internals) in have))
		var/obj/structure/closet/C = first_placed("q")
		return C.opened ? BOT_GYM_PENDING : BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/hijack_kit_from_fire_closet/release_run()
	qdel(first_placed("q"))

/// Check batch w2a run6: seven of the crew nose to tail in a one-wide maintenance corridor for some 160 seconds, one of them trying the
/// same step 403 times. Somebody in the way who won't or can't move: three tries, and it's off another way (or onto something else).
/datum/bot_scenario/corridor_blocked_by_somebody
	name = "corridor: somebody stood in a one-wide corridor who won't move, and it stops walking into them"
	desc = "A one-wide corridor, somebody standing in it who doesn't step aside, and a walk to the far end. It tries a few times, then gives that way up instead of walking into them for the rest of the shift."
	time_limit = 30 SECONDS
	layout = list(
		"#########",
		"#B..s..e#",
		"#########")
	var/mob/living/carbon/human/blocker

/datum/bot_scenario/corridor_blocked_by_somebody/post_spawn()
	blocker = stand_in(first_marker("s"), "Mo Pell")
	blocker.a_intent = INTENT_HARM //in a fight of their own, as the jam's were: no swapping places (living/MobBump())
	blocker.move_resist = MOVE_FORCE_OVERPOWERING //and not pushed along either
	..()

/datum/bot_scenario/corridor_blocked_by_somebody/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("e"))

/datum/bot_scenario/corridor_blocked_by_somebody/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "giving up - can't get past Mo Pell"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/corridor_blocked_by_somebody/release_run()
	qdel(blocker)

// ---------------------------------------------------------------------------------------------
// Brig and lockers (the user, watching a filmed round, 2026-11-30)
// ---------------------------------------------------------------------------------------------

/// A cell for a test: brig door at "d", timer at "i", locker at "l" if the layout has one, a bed at "b", a flasher at "f".
/datum/bot_scenario/proc/build_test_cell()
	var/id = "gymcell[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new(first_marker("d"))
	door.dir = SOUTH
	door.id = id
	place("d", door)
	var/list/targets = list(door)
	if(length(markers["l"]))
		var/obj/structure/closet/secure_closet/brig/locker = new(first_marker("l"))
		locker.id = id
		place("l", locker)
		targets += locker
	if(length(markers["b"]))
		place("b", new /obj/structure/bed(first_marker("b")))
	if(length(markers["f"]))
		var/obj/machinery/flasher/F = new(first_marker("f"))
		F.id = id
		place("f", F)
		targets += F
	var/obj/machinery/door_timer/timer = new(first_marker("i"))
	timer.id = id
	timer.targets = targets
	timer.stat &= ~BROKEN
	place("i", timer)
	return timer

/// The HoS and an officer stood in Cell 1 with its prisoner for good, "I want a lawyer": staff in a running cell walk out of it.
/datum/bot_scenario/staff_leave_running_cell
	name = "brig: the HoS in a cell with a sentence running in it doesn't count itself as doing the prisoner's time"
	desc = "A cell with a prisoner serving and its timer running, the HoS stood in it. It leaves the cell, and never talks like the prisoner."
	job = "Head of Security"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#...i...#",
		"####d####",
		"###B.p###",
		"###...###",
		"#########")
	var/obj/machinery/door_timer/timer
	var/mob/living/carbon/human/prisoner

/datum/bot_scenario/staff_leave_running_cell/setup()
	timer = build_test_cell()

/datum/bot_scenario/staff_leave_running_cell/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	prisoner = stand_in(first_marker("p"), "Lou Inmate")
	GLOB.bot_brig_sentences[timer] = WEAKREF(prisoner)
	timer.set_timer(5 MINUTES)
	timer.timer_start()
	..()

/datum/bot_scenario/staff_leave_running_cell/make_goal()
	return null

/datum/bot_scenario/staff_leave_running_cell/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// A gym bot with no goal runs only its reflexes, so the rule itself is asked: does it count itself as doing this cell's time (which
	// is what kept it there, pacing and talking like the prisoner), and will a stroll take it to a tile of the cell?
	if(brain.my_cell_timer())
		fail_reason = "the HoS counts itself as serving in [timer]"
		return BOT_GYM_FAIL
	var/list/inside = bot_get_cell_interior(timer)
	for(var/turf/T in inside)
		if(T != get_turf(bot) && brain.is_wanderable_turf(T))
			fail_reason = "a stroll would take it to [T] in the cell"
			return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/staff_leave_running_cell/release_run()
	GLOB.bot_brig_sentences -= timer
	qdel(prisoner)
	for(var/atom/A in placed["i"] + placed["d"])
		qdel(A)

/// The filmed miner went on a greytide raid: nobody with a real job rolls greytider.
/datum/bot_scenario/greytide_jobs
	name = "greytide: a Shaft Miner, an officer and an engineer never roll greytider; assistants still do"
	desc = "Personalities rolled 300 times each for a Shaft Miner, a Security Officer and a Station Engineer: never a greytider. For an assistant, about two in three."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/greytide_jobs/make_goal()
	return null

/datum/bot_scenario/greytide_jobs/check()
	var/old_role = bot.mind.assigned_role
	var/list/counts = list()
	for(var/role in list("Shaft Miner", "Security Officer", "Station Engineer", "Assistant"))
		bot.mind.assigned_role = role
		var/n = 0
		for(var/i in 1 to 300)
			brain.roll_personality()
			if(brain.greytider)
				n++
		counts[role] = n
	bot.mind.assigned_role = old_role
	brain.roll_personality()
	if(counts["Shaft Miner"] || counts["Security Officer"] || counts["Station Engineer"])
		fail_reason = "greytiders: miner [counts["Shaft Miner"]], officer [counts["Security Officer"]], engineer [counts["Station Engineer"]]"
		return BOT_GYM_FAIL
	if(counts["Assistant"] < 150)
		fail_reason = "assistants only [counts["Assistant"]] of 300"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Security and the heads never break in for gear, whatever their playstyle; greytiders still do.
/datum/bot_scenario/raid_jobs
	name = "raids: a powergamer officer or Captain doesn't break in for gloves; a greytide assistant does"
	desc = "The break-in-for-gear duty asked of a powergamer Security Officer, a powergamer Captain and a greytider assistant."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/raid_jobs/make_goal()
	return null

/datum/bot_scenario/raid_jobs/check()
	var/datum/bot_duty/raid/D = new
	var/old_role = bot.mind.assigned_role
	var/list/got = list()
	for(var/role in list("Security Officer", "Captain"))
		bot.mind.assigned_role = role
		brain.set_playstyle(BOT_STYLE_POWERGAMER)
		brain.greytider = FALSE
		got[role] = D.applies_to(brain)
	bot.mind.assigned_role = "Assistant"
	brain.greytider = TRUE
	got["Assistant"] = D.applies_to(brain)
	bot.mind.assigned_role = old_role
	if(got["Security Officer"] || got["Captain"] || !got["Assistant"])
		fail_reason = "officer [got["Security Officer"]], Captain [got["Captain"]], greytide assistant [got["Assistant"]]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Secure lockers stood open all shift: one it opens for something is shut and locked again.
/datum/bot_scenario/secure_locker_shut
	name = "lockers: an officer takes the HUD out of a security locker, then shuts and locks it"
	desc = "A locked security locker with a security HUD in it. The officer opens it, takes the HUD, and shuts and locks it again."
	job = "Security Officer"
	time_limit = 40 SECONDS
	layout = list(
		"########",
		"#B...q.#",
		"########")
	var/obj/structure/closet/secure_closet/security/locker

/datum/bot_scenario/secure_locker_shut/setup()
	locker = place("q", new /obj/structure/closet/secure_closet/security(first_marker("q")))

/datum/bot_scenario/secure_locker_shut/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	var/obj/item/glasses = bot.glasses
	if(glasses)
		qdel(glasses)
	..()

/datum/bot_scenario/secure_locker_shut/make_goal()
	return new /datum/bot_goal/acquire_item_type/sec_hud()

/datum/bot_scenario/secure_locker_shut/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!(locate(/obj/item/clothing/glasses/hud/security/sunglasses) in bot.GetAllContents()))
		return BOT_GYM_PENDING
	if(locker.opened || !locker.locked)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/secure_locker_shut/release_run()
	qdel(locker)

/// The Warden's locker sat full all shift: the Warden takes the security belt and sechailer out of it and puts them on.
/datum/bot_scenario/warden_locker_gear
	name = "warden: takes the security belt and the sechailer out of its locker and wears them, and shuts the locker"
	desc = "The Warden's own locker (locked, its access) and the Warden. It opens it, puts on the full security belt and the sechailer, and shuts and locks it."
	job = "Warden"
	time_limit = 60 SECONDS
	layout = list(
		"########",
		"#B...q.#",
		"########")
	var/obj/structure/closet/secure_closet/warden/locker

/datum/bot_scenario/warden_locker_gear/setup()
	locker = place("q", new /obj/structure/closet/secure_closet/warden(first_marker("q")))

/datum/bot_scenario/warden_locker_gear/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG, ACCESS_ARMORY))
	..()

/datum/bot_scenario/warden_locker_gear/make_goal()
	return new /datum/bot_goal/engineer_gear()

/datum/bot_scenario/warden_locker_gear/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!istype(bot.belt, /obj/item/storage/belt/security) || !istype(bot.wear_mask, /obj/item/clothing/mask/gas/sechailer))
		return BOT_GYM_PENDING
	return (locker.opened || !locker.locked) ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/warden_locker_gear/release_run()
	qdel(locker)

/// Somebody serving who goes for the cell: flashed from the timer, cuffed again and buckled to the bed.
/datum/bot_scenario/duty/rowdy_prisoner
	name = "brig: a prisoner going for the cell window is flashed, cuffed again and buckled to the cell's bed"
	desc = "A prisoner uncuffed in a running cell, down as having gone for the window. The officer flashes the cell from its timer, goes in, cuffs them and buckles them to the bed."
	job = "Security Officer"
	kit_backpack = list(/obj/item/restraints/handcuffs)
	time_limit = 60 SECONDS
	layout = list(
		"#########",
		"#B..i...#",
		"####d####",
		"###.p.###",
		"###f.b###",
		"#########")
	var/obj/machinery/door_timer/timer
	var/mob/living/carbon/human/prisoner

/datum/bot_scenario/duty/rowdy_prisoner/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/cell_order")

/datum/bot_scenario/duty/rowdy_prisoner/setup()
	timer = build_test_cell()

/datum/bot_scenario/duty/rowdy_prisoner/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	prisoner = stand_in(first_marker("p"), "Rex Rowdy")
	GLOB.bot_brig_sentences[timer] = WEAKREF(prisoner)
	timer.set_timer(5 MINUTES)
	timer.timer_start()
	var/list/rowdy = GLOB.vars["bot_rowdy_prisoners"]
	rowdy[WEAKREF(prisoner)] = world.time
	..()
	brain.register_security()

/datum/bot_scenario/duty/rowdy_prisoner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (prisoner.handcuffed && istype(prisoner.buckled, /obj/structure/bed)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/rowdy_prisoner/release_run()
	GLOB.bot_brig_sentences -= timer
	var/list/rowdy = GLOB.vars["bot_rowdy_prisoners"]
	rowdy -= WEAKREF(prisoner)
	qdel(prisoner)
	for(var/atom/A in placed["i"] + placed["d"] + placed["b"] + placed["f"])
		qdel(A)

/// Wall flashers: an officer beside a flasher's button, with the one it's after in the flasher's range, presses it.
/datum/bot_scenario/wall_flasher_pressed
	name = "flashers: an officer beside a wall flasher's button presses it with a suspect in the flasher's range"
	desc = "A wall flasher by a suspect, its button beside the officer (out of the flash's reach itself). Asked to take the suspect down, the officer presses the button, and the suspect's flashed down."
	job = "Security Officer"
	time_limit = 15 SECONDS
	layout = list(
		"###########",
		"#Bk....F.s#",
		"###########")
	var/mob/living/carbon/human/suspect
	var/pressed = FALSE

/datum/bot_scenario/wall_flasher_pressed/setup()
	var/id = "gymflash[rand(1, 99999)]"
	var/obj/machinery/flasher/F = place("F", new /obj/machinery/flasher(first_marker("F")))
	F.id = id
	var/obj/machinery/button/flasher/B = place("k", new /obj/machinery/button/flasher(first_marker("k")))
	var/obj/item/assembly/control/flasher/C = B.device
	C.id = id

/datum/bot_scenario/wall_flasher_pressed/post_spawn()
	suspect = stand_in(first_marker("s"), "Ned Nervy")
	..()
	brain.register_security()

/datum/bot_scenario/wall_flasher_pressed/make_goal()
	return null

/datum/bot_scenario/wall_flasher_pressed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!pressed)
		pressed = TRUE
		call(brain, "try_wall_flasher")(suspect)
		return BOT_GYM_PENDING
	if(suspect.IsParalyzed())
		return BOT_GYM_PASS
	fail_reason = "the suspect wasn't flashed"
	return BOT_GYM_FAIL

/datum/bot_scenario/wall_flasher_pressed/release_run()
	qdel(suspect)
	for(var/atom/A in placed["F"] + placed["k"])
		qdel(A)

/// A Research Director stood in Xenobiology's airlock 760 s (Bot Shift batch w3a, 2026-11-30): a strict bot "put right" a door the
/// cycling airlock's console had bolted open, and the console waited for good for the bolts it was owed, every button press ignored.
/datum/bot_scenario/cycled_airlock_left_alone
	name = "doors: a cycling airlock's door isn't taken for a department bolted open, and a cycle that can't finish is dropped"
	desc = "Two airlocks worked by an access console, and a plain one. The console's two aren't counted as doors to put right or bolt open; a plain door is. With the inner door's bolts lifted mid-cycle, the console is free again within about ten seconds."
	time_limit = 30 SECONDS
	layout = list(
		"#########",
		"#B..i.e.#",
		"#..k....#",
		"#.....p.#",
		"#########")
	var/obj/machinery/doorButtons/airlock_controller/console
	var/obj/machinery/door/airlock/inner
	var/obj/machinery/door/airlock/outer
	var/obj/machinery/door/airlock/plain
	var/checked = FALSE
	var/stuck_at = 0

/datum/bot_scenario/cycled_airlock_left_alone/setup()
	var/tag = "gymcycle[rand(1, 99999)]"
	inner = place("i", new /obj/machinery/door/airlock/research(first_marker("i")))
	inner.id_tag = "[tag]_in"
	outer = place("e", new /obj/machinery/door/airlock/research(first_marker("e")))
	outer.id_tag = "[tag]_out"
	plain = place("p", new /obj/machinery/door/airlock/research(first_marker("p")))
	plain.id_tag = "[tag]_plain"
	console = place("k", new /obj/machinery/doorButtons/airlock_controller(first_marker("k")))
	console.interiorAirlock = inner
	console.exteriorAirlock = outer

/datum/bot_scenario/cycled_airlock_left_alone/make_goal()
	return null

/datum/bot_scenario/cycled_airlock_left_alone/check()
	var/cycled = text2path("/proc/bot_cycled_airlock")
	if(!checked)
		checked = TRUE
		if(!cycled || !call(cycled)(inner) || !call(cycled)(outer))
			fail_reason = "a door the console works counts as a department door to bolt open or put right"
			return BOT_GYM_FAIL
		if(call(cycled)(plain))
			fail_reason = "a plain door with an id tag counts as cycled"
			return BOT_GYM_FAIL
		// Mid-cycle with the inner door's bolts lifted, as put_door_right() left it: the console waits for bolts it never gets
		console.busy = 4 //CYCLE_EXTERIOR
		inner.unbolt()
		stuck_at = world.time
		return BOT_GYM_PENDING
	if(!console.busy)
		return BOT_GYM_PASS
	if(world.time > stuck_at + 15 SECONDS)
		fail_reason = "the console was still cycling 15 s on, every button press ignored"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/cycled_airlock_left_alone/release_run()
	for(var/atom/A in placed["i"] + placed["e"] + placed["p"] + placed["k"])
		qdel(A)

/// A bleeding traitor was taken off the drip the moment it crossed the pale line, under it again seconds later, and put on and off
/// sixteen times in a minute by three doctors, told to hold still 90 s each time: it stood in Medbay seven minutes (batch w3a, 2026-11-30).
/datum/bot_scenario/give_blood/to_normal
	name = "medical rounds: blood goes in till they're back to normal, not just past pale, and they're free to go after"
	desc = "A patient a little under the pale line on a drip. The doctor keeps it going till their blood's back to normal (or the pack's run dry), and once the needle's out they aren't still being told to stay put."
	var/mob/living/carbon/human/sitter

/datum/bot_scenario/give_blood/to_normal/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	sitter = second_bot(first_marker("C"), "Pale Patient")
	patient = sitter
	patient.blood_volume = 450

/datum/bot_scenario/give_blood/to_normal/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(drip.attached == patient)
		given = TRUE
		return BOT_GYM_PENDING
	if(!given)
		return BOT_GYM_PENDING
	if(patient.blood_volume < BLOOD_VOLUME_NORMAL - 10 && drip.beaker?.reagents?.total_volume)
		fail_reason = "took them off the drip at [round(patient.blood_volume)] blood with [round(drip.beaker.reagents.total_volume)]u left in the pack"
		return BOT_GYM_FAIL
	if(patient.bot_brain && patient.bot_brain.stand_still_until > world.time)
		fail_reason = "the needle's out, and they're still told to stay put [round((patient.bot_brain.stand_still_until - world.time) / 10)] s more"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/give_blood/to_normal/release_run()
	qdel(sitter)

/// Officers in a cell subduing its prisoner were noted as rowdy themselves and cuffed by colleagues, and three officers settled the
/// same prisoner at once (Bot Shift batch w3a, 2026-11-30).
/datum/bot_scenario/duty/rowdy_prisoner/only_inmates
	name = "brig: an officer hitting out in a cell isn't taken for a rowdy prisoner, and one officer sees to a prisoner, not three"
	desc = "A running cell with its prisoner and an officer in it. The officer's swings aren't noted as rowdy; the prisoner's are. Once one officer's on the prisoner, a second doesn't take it on as well."
	var/mob/living/carbon/human/officer_in
	var/mob/living/carbon/human/second
	var/noted = FALSE

/datum/bot_scenario/duty/rowdy_prisoner/only_inmates/post_spawn()
	..() //the prisoner, the timer running, and the officer's ID
	var/list/rowdy = GLOB.vars["bot_rowdy_prisoners"]
	rowdy -= WEAKREF(prisoner) //noted below the way a fight notes it, not by hand
	officer_in = stand_in(get_step(first_marker("p"), EAST), "Ofc Inside")
	officer_in.mind_initialize()
	officer_in.mind.assigned_role = "Security Officer"
	second = second_bot(get_step(first_marker("B"), EAST), "Ofc Second")
	second.mind.assigned_role = "Security Officer"
	var/note = text2path("/proc/bot_note_rowdy")
	call(note)(officer_in, prisoner, "attacked")
	call(note)(officer_in, timer, "attacked")
	for(var/datum/weakref/ref as anything in rowdy)
		if(ref.resolve() == officer_in)
			fail_reason = "the officer in the cell was noted as a rowdy prisoner"
	call(note)(prisoner, first_placed("d"), "attacked")
	for(var/datum/weakref/ref as anything in rowdy)
		if(ref.resolve() == prisoner)
			noted = TRUE

/datum/bot_scenario/duty/rowdy_prisoner/only_inmates/check()
	if(fail_reason)
		return BOT_GYM_FAIL
	if(!noted)
		fail_reason = "the prisoner going for the cell door wasn't noted"
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.current_goal?.target != prisoner && brain.suspended_goal?.target != prisoner)
		return BOT_GYM_PENDING
	var/list/found = call(second.bot_brain, "rowdy_prisoner")()
	if(found)
		fail_reason = "a second officer took on [found[1]] as well"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/rowdy_prisoner/only_inmates/release_run()
	qdel(officer_in)
	qdel(second)
	..()

/// A miner shooting a goldgrub danced three tiles back and forth for a minute of a shift, kiting it as it would a goliath (batch w3b, 2026-11-30).
/datum/bot_scenario/mining/goldgrub_no_dance
	name = "miner: a goldgrub isn't kited: no stepping back from it while the accelerator recharges"
	desc = "A goldgrub (no claws, no shot) three tiles off, which the miner's taken on, its accelerator recharging. It doesn't step back from it as it does from a goliath: two seconds on it's no further off than it was."
	time_limit = 8 SECONDS
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)
	layout = list(
		"#####################",
		"#...................#",
		"#...................#",
		"#.......B..y........#",
		"#...................#",
		"#...................#",
		"#####################")
	var/mob/living/simple_animal/hostile/asteroid/goldgrub/grub
	var/started_at

/datum/bot_scenario/mining/goldgrub_no_dance/setup()
	..()
	grub = new(first_marker("y"))
	grub.toggle_ai(AI_OFF)

/datum/bot_scenario/mining/goldgrub_no_dance/post_spawn()
	..()
	for(var/obj/item/gun/energy/kinetic_accelerator/KA in bot.GetAllContents())
		KA.overheat = TRUE //recharging, and not done for the length of the scenario
		KA.empty()

/datum/bot_scenario/mining/goldgrub_no_dance/make_goal()
	return null

/datum/bot_scenario/mining/goldgrub_no_dance/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started_at)
		started_at = world.time
		brain.on_attacked(grub, "attacked", null)
		return BOT_GYM_PENDING
	if(world.time < started_at + 2 SECONDS)
		return BOT_GYM_PENDING
	if(get_dist(bot, grub) > 3)
		fail_reason = "backed off to [get_dist(bot, grub)] tiles from a goldgrub, as if it could hurt it"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/mining/goldgrub_no_dance/release_run()
	qdel(grub)

/// A miner in the Ripley "rode" the mining shuttle forty times in a minute without it moving: from inside, the console is never in reach,
/// and the step ended as if the shuttle were on its way (Bot Shift batch w3b, 2026-11-30). The station's own shuttle, so by name, on
/// bot-map=hippiestation: MAP=hippiestation tools/bot_gym/run_bot_gym.sh "out of the Ripley to work the shuttle" 1
/datum/bot_scenario/mech_at_shuttle_console
	name = "mining: a miner in the Ripley aboard the shuttle gets out of it to work the console"
	desc = "The mining shuttle in at the station, a miner in a Ripley aboard it beside the console, sent to ride it down. It climbs out to work the console. (It's stopped before it sends the shuttle, so the dock is left as it was.)"
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/mecha/working/ripley/ripley
	var/not_applicable
	var/setup_problem

/datum/bot_scenario/mech_at_shuttle_console/post_spawn()
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_CARGO, ACCESS_MAILSORTING))
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_BELT)
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	var/obj/machinery/computer/shuttle/mining/C = bot_mining_shuttle_console()
	if(!M || !C || !SSshuttle.getDock("mining_home"))
		not_applicable = TRUE
		return
	if(!bot_mining_shuttle_at("mining_home"))
		setup_problem = "setup: the mining shuttle isn't sat idle at the station's dock"
		return
	var/turf/open/spot
	for(var/turf/open/floor/T in orange(1, C))
		if(M.shuttle_areas[T.loc] && !is_blocked_turf(T, TRUE))
			spot = T
			break
	if(!spot)
		setup_problem = "setup: no free floor beside the shuttle console"
		return
	ripley = new(spot)
	bot.forceMove(spot)
	ripley.moved_inside(bot) //the bot's own way in (goals/rped_rounds.dm), from beside it
	if(brain.in_mech() != ripley)
		setup_problem = "setup: the miner didn't get into the Ripley"

/datum/bot_scenario/mech_at_shuttle_console/make_goal()
	return not_applicable || setup_problem ? null : new /datum/bot_goal/ride_mining_shuttle("mining_away")

/datum/bot_scenario/mech_at_shuttle_console/check()
	if(not_applicable)
		log_line("not applicable: this map has no mining shuttle")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.in_mech())
		brain.stop_pursuit()
		brain.drop_goals("the scenario's seen it out of the Ripley") //not on to send the shuttle away from the dock
		return bot_aboard_mining_shuttle(bot) ? BOT_GYM_PASS : BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mech_at_shuttle_console/release_run()
	if(ripley)
		ripley.go_out()
		qdel(ripley)
	. = ..()

/// A miner pressed send on the mining shuttle with its tank nearly gone, then went off for a fresh tank at the outpost's rack. The shuttle
/// went up with its Ripley and without it (Bot Shift orebox3 run11, Val Castillo). The station's own shuttle, so by name, on
/// bot-map=hippiestation: MAP=hippiestation tools/bot_gym/run_bot_gym.sh "stays aboard the shuttle it sent" 1
/datum/bot_scenario/miner_on_sent_shuttle
	name = "mining: a miner whose tank is running out stays aboard the shuttle it sent"
	desc = "A miner aboard the mining shuttle at the station, its tank down to a fifth, sends it down to Lavaland. Its gauge is looked at every moment of the ride, and it stays aboard till the shuttle's down."
	job = "Shaft Miner"
	time_limit = 90 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/setup_problem
	var/sent = FALSE

/datum/bot_scenario/miner_on_sent_shuttle/post_spawn()
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_CARGO, ACCESS_MAILSORTING))
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	var/obj/machinery/computer/shuttle/mining/C = bot_mining_shuttle_console()
	if(!M || !C || !SSshuttle.getDock("mining_home") || !SSshuttle.getDock("mining_away"))
		not_applicable = TRUE
		return
	if(!bot_mining_shuttle_at("mining_home"))
		setup_problem = "setup: the mining shuttle isn't sat idle at the station's dock"
		return
	var/turf/open/spot
	for(var/turf/open/floor/T in orange(1, C))
		if(M.shuttle_areas[T.loc] && !is_blocked_turf(T, TRUE))
			spot = T
			break
	if(!spot)
		setup_problem = "setup: no free floor beside the shuttle console"
		return
	bot.forceMove(spot)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	var/obj/item/tank/internals/emergency_oxygen/engi/tank = new(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	// the gauge read full when it was handed out (tank_needs_refill()), and it's down to a fifth now
	brain.last_seen_internals_tank = tank
	brain.internals_tank_max_pressure_seen = max(tank.air_contents.return_pressure(), 1000)
	tank.air_contents.parse_gas_string("o2=[round(0.15 * tank.volume / 6, 0.01)];TEMP=293.15")
	bot.internal = tank
	if(!brain.tank_running_out())
		setup_problem = "setup: the tank isn't running out"

/datum/bot_scenario/miner_on_sent_shuttle/make_goal()
	return not_applicable || setup_problem ? null : new /datum/bot_goal/ride_mining_shuttle("mining_away")

/datum/bot_scenario/miner_on_sent_shuttle/check()
	if(not_applicable)
		log_line("not applicable: this map has no mining shuttle")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	if(!sent && M.mode != SHUTTLE_IDLE)
		sent = TRUE
		log_line("the shuttle's sent")
	if(!sent)
		return BOT_GYM_PENDING
	if(!bot_aboard_mining_shuttle(bot))
		fail_reason = "went off the shuttle it had sent, at [bot_coord(bot)]"
		return BOT_GYM_FAIL
	if(bot_mining_shuttle_at("mining_away"))
		return BOT_GYM_PASS
	if(!istype(brain.current_goal, /datum/bot_goal/ride_mining_shuttle))
		fail_reason = "put the ride it had sent off for [brain.current_goal ? brain.current_goal.type : "nothing"]"
		return BOT_GYM_FAIL
	// The gauge's look, as off the Bot Gym (a gym bot only runs its scenario's errands)
	brain.gym_scripted = FALSE
	brain.next_air_trip_time = 0
	brain.mind_air_supply()
	brain.gym_scripted = TRUE
	return BOT_GYM_PENDING

/datum/bot_scenario/miner_on_sent_shuttle/on_timeout()
	fail_reason = sent ? "the shuttle never got down" : "never sent the shuttle"
	return BOT_GYM_FAIL

/datum/bot_scenario/miner_on_sent_shuttle/release_run()
	. = ..()
	// Back up for the next one that wants it at the station
	if(sent && bot_mining_shuttle_at("mining_away"))
		SSshuttle.moveShuttle("mining", "mining_home", FALSE)

/// The filmed mech miner rode the shuttle there and back every nine seconds on a near-empty tank: Lavaland sent it home for the tank, and
/// the station sent it straight back down without filling it (2026-11-30). The station's mining dock, so by name, on bot-map=hippiestation:
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "isn't sent down on a tank that's running out" 1
/datum/bot_scenario/miner_low_tank_stays_up
	name = "mining: a miner whose tank is running out isn't sent down on it, it fills it first"
	desc = "A miner in the station's mining dock with all its kit, its mask on and its tank down to a fifth. The mining round doesn't send it down to Lavaland on that (where it would turn straight back for its tank); it goes to fill it, or stays up."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	station_wide = TRUE
	kit_backpack = list(/obj/item/pickaxe, /obj/item/t_scanner/adv_mining_scanner, /obj/item/gun/energy/kinetic_accelerator, /obj/item/survivalcapsule)
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/setup_problem
	var/checked = FALSE

/datum/bot_scenario/miner_low_tank_stays_up/post_spawn()
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_CARGO, ACCESS_MAILSORTING))
	var/area/dock_area = GLOB.areas_by_type[/area/quartermaster/miningdock]
	if(!dock_area || !SSshuttle.getDock("mining_home"))
		not_applicable = TRUE
		return
	var/turf/open/start
	for(var/turf/open/floor/T in dock_area)
		if(!is_blocked_turf(T, TRUE))
			start = T
			break
	if(!start)
		setup_problem = "setup: no floor in the mining dock"
		return
	bot.forceMove(start)
	// The kit a miner wants before going down (miner_missing_gear()): in its hands and pockets, wherever its bag is
	for(var/path in list(/obj/item/pickaxe, /obj/item/gun/energy/kinetic_accelerator))
		if(!brain.find_carried_tool(path))
			bot.put_in_hands(new path(bot))
	if(!brain.find_carried_tool(/obj/item/t_scanner/adv_mining_scanner))
		bot.equip_to_slot_or_del(new /obj/item/t_scanner/adv_mining_scanner(bot), ITEM_SLOT_LPOCKET)
	if(!brain.find_carried_tool(/obj/item/survivalcapsule))
		bot.equip_to_slot_or_del(new /obj/item/survivalcapsule(bot), ITEM_SLOT_RPOCKET)
	if(!istype(bot.wear_mask, /obj/item/clothing/mask/gas))
		qdel(bot.wear_mask)
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	if(!brain.eva_tank())
		if(!bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen/engi(bot), ITEM_SLOT_SUITSTORE))
			bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen/engi(bot), ITEM_SLOT_BELT)
	var/obj/item/tank/internals/tank = brain.eva_tank()
	if(tank)
		// the gauge read full when it was handed out (tank_needs_refill()), and it's down to a fifth now
		brain.last_seen_internals_tank = tank
		brain.internals_tank_max_pressure_seen = max(tank.air_contents.return_pressure(), 1000)
		tank.air_contents.parse_gas_string("o2=[round(0.15 * tank.volume / 6, 0.01)];TEMP=293.15")
	if(!brain.ready_for_lavaland() || brain.miner_missing_gear() || !brain.tank_running_out())
		setup_problem = "setup: ready [brain.ready_for_lavaland()], missing [brain.miner_missing_gear()], tank running out [brain.tank_running_out()]"

/datum/bot_scenario/miner_low_tank_stays_up/make_goal()
	return null

/datum/bot_scenario/miner_low_tank_stays_up/check()
	if(not_applicable)
		log_line("not applicable: this map has no mining dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(!checked)
		checked = TRUE
		var/datum/bot_duty/mining/D = new
		D.try_start(brain)
		var/datum/bot_goal/G = brain.current_goal
		log_line("the mining round's next goal: [G ? G.type : "none"]")
		var/datum/bot_goal/ride_mining_shuttle/ride = G
		var/down = (istype(ride) && ride.destination == "mining_away") || istype(G, text2path("/datum/bot_goal/take_mech_down"))
		brain.stop_pursuit()
		brain.drop_goals("the scenario's seen what it chose")
		if(down)
			fail_reason = "sent down to Lavaland on a tank that's running out"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING
