// Bot Gym scenarios for the bar: the bartender mixing (goals/bartender.dm) and a customer drinking
// what's been poured (goals/eat_and_drink.dm).
//
// Layout letters used here: O a Booze-O-Mat, b the booze dispenser, s the soda dispenser, t the bar top.

/datum/bot_scenario/duty/bar
	duty_type = /datum/bot_duty/bartender
	job = "Bartender"
	time_limit = 90 SECONDS
	max_goal_attempts = 20

/datum/bot_scenario/duty/bar/setup()
	for(var/turf/T in markers["O"])
		place("O", new /obj/machinery/vending/boozeomat(T))
	for(var/turf/T in markers["b"])
		place("b", new /obj/machinery/chem_dispenser/drinks/beer(T))
	for(var/turf/T in markers["s"])
		place("s", new /obj/machinery/chem_dispenser/drinks(T))

/datum/bot_scenario/duty/bar/post_spawn()
	give_job_id(list(ACCESS_BAR))

/// Filled glasses on the bar top.
/datum/bot_scenario/duty/bar/proc/poured()
	. = list()
	for(var/turf/T in markers["t"])
		for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G in T)
			if(G.reagents.total_volume)
				. += G

/datum/bot_scenario/duty/bar/mixes_a_drink
	name = "bartender mixes a drink and puts it on the bar"
	desc = "A Booze-O-Mat, the two dispensers and a bar top. The bartender gets a glass, pours the spirit at one machine and the mixer at the other - glass in, button, glass out each time - and sets the drink down on the bar."
	layout = list(
		"###########",
		"#O.b.s.t..#",
		"#B........#",
		"###########")

/datum/bot_scenario/duty/bar/mixes_a_drink/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/reagent_containers/food/drinks/drinkingglass/G as anything in poured())
		if(G.reagents.total_volume < 25)
			fail_reason = "put out a glass with only [G.reagents.total_volume]u in it"
			return BOT_GYM_FAIL
		// Mixed: what's left of what the machines pour is a third of the glass at most (poured and never reacted, all of it would be). One
		// thing in the glass is a drink poured as it is (a beer). A drink made of other drinks leaves some of them.
		var/list/pours = ("bot_planned_sources" in GLOB.vars) ? GLOB.vars["bot_planned_sources"] : null
		var/unmixed = 0
		for(var/datum/reagent/R in G.reagents.reagent_list)
			if(length(pours) ? (R.type in pours) : TRUE)
				unmixed += R.volume
		if(length(G.reagents.reagent_list) != 1 && unmixed > G.reagents.total_volume * 0.34)
			fail_reason = "the glass holds [length(G.reagents.reagent_list)] separate things - it never mixed into a drink"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bar/glass_it_can_reach
	name = "bartender gets its glass from the Booze-O-Mat it can get to, not the nearer one walled off"
	desc = "Two Booze-O-Mats: one two steps off behind a wall, as the Speakeasy's is, and one across the bar. It went for the nearer, found at the end of its route search there was no way there, and gave up the drink."
	layout = list(
		"############",
		"#O#b.s.t...#",
		"###........#",
		"#B.........#",
		"#.........O#",
		"############")
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/bar/glass_it_can_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/fetch_glass"))
			fail_reason = "set off for the glass it had no way to"
			return BOT_GYM_FAIL
	return length(poured()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The one glass source is one it's resting from (bot_goals.dm goal_type_resting_on()): no drink started that can't get a glass.
/datum/bot_scenario/duty/bar/glass_source_resting
	name = "bartender doesn't start a drink for a glass from a Booze-O-Mat it's leaving alone"
	desc = "Bot Shift fin1205b run11: fetching a glass from the Booze-O-Mat had failed often enough that it was leaving that alone for a while, but the bar round still counted it as where the glass would come from: a drink started every few seconds and was given up at its first step, a glass it wasn't going to fetch (Sam Delacroix). The Booze-O-Mat is the only glass, and resting: no drink is started."
	layout = list(
		"###########",
		"#O.b.s.t..#",
		"#B........#",
		"###########")
	time_limit = 20 SECONDS

/datum/bot_scenario/duty/bar/glass_source_resting/post_spawn()
	..()
	var/obj/machinery/vending/boozeomat/V = first_placed("O")
	LAZYSET(brain.give_up_rests, "[/datum/bot_goal/fetch_glass] [REF(V)]", world.time + 10 MINUTES)

/datum/bot_scenario/duty/bar/glass_source_resting/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/mix_drink"))
		fail_reason = "started a drink with no glass to be had, and gave it up"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bar/glass_source_resting/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/duty/bar/dispensers_flat
	name = "bartender doesn't mix a drink at dispensers that have run flat"
	desc = "The bar's dispensers have poured all their cells will give. It walked over, put a glass in, got nothing, and gave the drink up, every time it came round."
	layout = list(
		"###########",
		"#O.b.s.t..#",
		"#B........#",
		"###########")
	time_limit = 20 SECONDS

/datum/bot_scenario/duty/bar/dispensers_flat/setup()
	..()
	for(var/obj/machinery/chem_dispenser/D in arena_area)
		D.cell.charge = 0

/datum/bot_scenario/duty/bar/dispensers_flat/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "wouldn't pour"))
			fail_reason = "went to a dispenser with nothing in its cell"
			return BOT_GYM_FAIL
	return world.time > start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/bar/customer
	name = "customer has the drink that's out on the bar"
	desc = "A gin and tonic on the bar and a machine further off. The bot walks to the bar, picks the glass up, drinks it a gulp at a time and puts the empty back on the bar."
	duty_type = /datum/bot_duty/have_a_drink
	job = "Assistant"
	layout = list(
		"###########",
		"#B...t...V#",
		"###########")
	time_limit = 120 SECONDS
	var/obj/item/reagent_containers/food/drinks/drinkingglass/glass

/datum/bot_scenario/duty/bar/customer/setup()
	..()
	glass = new(first_marker("t"))
	glass.reagents.add_reagent(/datum/reagent/consumable/ethanol/gintonic, 30)

/datum/bot_scenario/duty/bar/customer/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.drinks_drunk || brain.state != BOT_STATE_WANDER || brain.current_goal)
		return BOT_GYM_PENDING
	if(QDELETED(glass) || glass.reagents.total_volume)
		fail_reason = "had a drink, but not the one on the bar"
		return BOT_GYM_FAIL
	if(!isturf(glass.loc) || !(locate(/obj/structure/table) in glass.loc))
		fail_reason = "walked off with the empty glass"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The bar sign (barsigns.dm), dark at the start of a shift: the bartender puts it on, once, with a name off the sign's own list, at the sign.
/// "n" is the floor below it: the sign's on the wall above.
/datum/bot_scenario/duty/bar/names_the_bar
	name = "bartender puts the dark bar sign on with a name off its list, at the sign"
	desc = "The bar and a bar sign on its wall, dark as it is at the start of a shift. The bartender walks up to the sign, reads its list a few seconds, and picks a name: the sign shows it (chosen_sign). Before 2026-11-28 the sign stayed dark all shift on every shift with bot bartenders."
	time_limit = 60 SECONDS
	layout = list(
		"###########",
		"#O.b.s.tn.#",
		"#B........#",
		"###########")

/datum/bot_scenario/duty/bar/names_the_bar/setup()
	..()
	for(var/turf/T in markers["n"])
		place("N", new /obj/structure/sign/barsign(get_step(T, NORTH)))

/datum/bot_scenario/duty/bar/names_the_bar/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/sign/barsign/sign = first_placed("N")
	if(!sign?.chosen_sign)
		return BOT_GYM_PENDING
	if(!(sign.chosen_sign.name in get_bar_names()))
		fail_reason = "the sign shows [sign.chosen_sign.name], not a name off its list"
		return BOT_GYM_FAIL
	if(!bot_transcript_said("put the bar sign on")) //said at the sign, after the click (name_bar_sign: Adjacent() each click)
		fail_reason = "the sign came on but not by the bartender's click"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A sign somebody's put on already is theirs: the bartender doesn't change it.
/datum/bot_scenario/duty/bar/names_the_bar/already_on
	name = "bartender leaves a bar sign somebody's already put on as it is"
	desc = "The same bar with its sign already showing a name. The bartender gets on with the drinks and doesn't go and change it."
	time_limit = 40 SECONDS
	var/first_name

/datum/bot_scenario/duty/bar/names_the_bar/already_on/setup()
	..()
	var/obj/structure/sign/barsign/sign = first_placed("N")
	var/list/names = get_bar_names()
	first_name = names[1]
	sign.chosen_sign = sign.set_sign_by_name(first_name)

/datum/bot_scenario/duty/bar/names_the_bar/already_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/sign/barsign/sign = first_placed("N")
	if(sign?.chosen_sign?.name != first_name)
		fail_reason = "changed the sign from [first_name] to [sign?.chosen_sign?.name]"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bar/names_the_bar/already_on/on_timeout()
	if(bot_transcript_said("bar sign"))
		fail_reason = "went to the sign though it was on"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The drinks out and nobody waiting: the bartender goes and stands behind the bar, by its machines, and stays there.
/datum/bot_scenario/duty/bar/minds_the_bar
	name = "bartender with the drinks out and nobody waiting goes back behind the bar, by its machines, and stays"
	desc = "Four drinks on the bar and the bartender at the far end of the room. It walks back to stand by the dispensers and stays a while, rather than wandering off: bartenders were between jobs 62% of a shift (batch bm3_pairB)."
	time_limit = 60 SECONDS
	layout = list(
		"##############",
		"#O.b.s.t.....#",
		"#...........B#",
		"##############")
	var/by_machines_since = 0

/datum/bot_scenario/duty/bar/minds_the_bar/setup()
	..()
	var/list/tops = markers["t"]
	for(var/i in 1 to 4)
		var/obj/item/reagent_containers/food/drinks/drinkingglass/G = new(tops[1])
		G.reagents.add_reagent(/datum/reagent/consumable/ethanol/beer, 30)

/datum/bot_scenario/duty/bar/minds_the_bar/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/near = FALSE
	for(var/obj/machinery/chem_dispenser/drinks/D in range(1, bot))
		near = TRUE
	if(!near)
		if(by_machines_since)
			fail_reason = "went off again after [(world.time - by_machines_since) / 10]s"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(!by_machines_since)
		by_machines_since = world.time
	return (world.time - by_machines_since >= 20 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING
