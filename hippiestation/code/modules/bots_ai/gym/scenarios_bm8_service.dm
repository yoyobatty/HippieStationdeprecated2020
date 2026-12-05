// Bot gym scenarios from the 2026-12-05 bot round (bm8), area service: botany, the bar, the kitchen, the janitor, the clown and mime, job extras.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// The kitchen: glasses left standing about after earlier tries
// ---------------------------------------------------------------------------------------------

/// A cook whose first tries at a dish left glasses standing on the prep table, each with some soy milk, flour and sugar in it (a pour
/// from a glass moves a slice of everything in it), mixed the next try in them by pouring one into the other and back, 120 times in a row
/// (Bot Shift fin1205c run7 Elliot Mbeki, Sugar cookie: "pouring the glass of soy milk into the glass of ...what?" x120; fin1205b
/// Jesse Okafor x81 and x44).
/datum/bot_scenario/kitchen/stocked/glass_pingpong
	name = "kitchen engine: two leftover glasses of mixed batter on the prep table, the next batter is made in one of them and they aren't poured back and forth"
	desc = "The prep table has two glasses left from earlier tries, each with some soy milk, flour and sugar in it, near enough alike that each pour turns the one that was mostly soy milk into the one that is mostly flour. The Sugar cookie's batter (soy milk, flour, sugar) is mixed in one glass, a pour at a time: the cook doesn't empty one glass into the other over and over."
	dish_name = "Sugar cookie"
	time_limit = 300 SECONDS
	var/list/glass_one = list(/datum/reagent/consumable/soymilk = 6, /datum/reagent/consumable/flour = 5)
	var/list/glass_two = list(/datum/reagent/consumable/soymilk = 5, /datum/reagent/consumable/flour = 6)
	var/glass_pours = 0

/datum/bot_scenario/kitchen/stocked/glass_pingpong/setup()
	..()
	var/turf/prep = first_marker("b")
	for(var/list/contents_of in list(glass_one, glass_two))
		var/obj/item/reagent_containers/food/drinks/drinkingglass/G = new(prep)
		for(var/reagent in contents_of)
			G.reagents.add_reagent(reagent, contents_of[reagent])
		RegisterSignal(G, COMSIG_PARENT_ATTACKBY, PROC_REF(glass_used_on))

/datum/bot_scenario/kitchen/stocked/glass_pingpong/proc/glass_used_on(obj/item/reagent_containers/food/drinks/drinkingglass/target, obj/item/I, mob/living/user)
	SIGNAL_HANDLER
	if(istype(I, /obj/item/reagent_containers/food/drinks/drinkingglass))
		glass_pours++

/datum/bot_scenario/kitchen/stocked/glass_pingpong/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(glass_pours > 16)
		fail_reason = "a glass was poured into one of the leftover glasses [glass_pours] times (a batter takes a handful of pours)"
		return BOT_GYM_FAIL
	return served() >= dishes_wanted ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/kitchen/stocked/glass_pingpong/nearly_full
	name = "kitchen engine: a leftover glass of flour filled to the brim and one of soy milk on the prep table, the batter isn't poured into the full one a drop at a time"
	desc = "One glass on the prep table has nearly 50 units of flour in it (the rest of a dough), another has soy milk. The Sugar cookie's batter wants 15 of soy milk, 15 of flour and 5 of sugar mixed in one glass: the flour glass has no room to take the soy milk, so the cook doesn't keep pouring into it, a drop a time. It makes the batter in the soy milk glass, or a fresh one."
	glass_one = list(/datum/reagent/consumable/flour = 49.8)
	glass_two = list(/datum/reagent/consumable/soymilk = 30)

// ---------------------------------------------------------------------------------------------
// The janitor: no mop to be had
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run5, the janitor Blake Ferreira: her mop was on the floor of a maintenance corridor she had no way to, and for forty
/// minutes every round she set off on (38 of them) ended the moment a stain came in sight, with no mop to take it up, and was followed by
/// another round. Three tiles mopped in all. A janitor with no mop on the station goes on no rounds for stains (a dead tube is another thing).
/datum/bot_scenario/janitor_no_mop
	name = "janitor: with a stain in sight and no mop on the station it doesn't go on round after round"
	desc = "A room with a stain in it and no mop, no bucket and no tap: nothing the janitor could clean it with. It doesn't set off on a round of the halls every half minute only to stop at the sight of the stain."
	job = "Janitor"
	time_limit = 150 SECONDS
	strict_mess = TRUE
	layout = list(
		"#############",
		"#B.......o..#",
		"#...........#",
		"#############")
	var/patrols = 0
	var/last_due = 0

/datum/bot_scenario/janitor_no_mop/setup()
	place("o", new /obj/effect/decal/cleanable/blood(first_marker("o")))

/datum/bot_scenario/janitor_no_mop/make_goal()
	return null

/datum/bot_scenario/janitor_no_mop/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// A round that starts puts the next one 30 seconds on; one it won't start puts it minutes on
	var/due = brain.janitor_next_patrol
	if(due != last_due)
		if(due - world.time <= 31 SECONDS)
			patrols++
		last_due = due
	if(patrols >= 3)
		fail_reason = "went on [patrols] rounds of the halls with a stain in sight and nothing to clean it with"
		return BOT_GYM_FAIL
	// The duty's own tick, which comes every few seconds on a station
	if(!(brain.state == BOT_STATE_GOAL && brain.current_goal))
		var/datum/bot_duty/janitor/duty = bot_duty_of(/datum/bot_duty/janitor)
		duty.try_start(brain)
	return world.time - start_time >= 100 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The same janitor, called to a mess over the radio or in the corridor: it doesn't say it's on its way with no mop to be had.
/datum/bot_scenario/chat/request/janitor/no_mop
	name = "call: a janitor with no mop on the station doesn't say it's coming to a mess"
	desc = "A crew member by a pool of blood asks for the janitor, and there is no mop, no bucket and no tap in the place. The janitor leaves the call to someone who can do something about it, rather than saying it's coming."
	layout = list(
		"###########",
		"#B.....Co.#",
		"###########")
	time_limit = 40 SECONDS

/datum/bot_scenario/chat/request/janitor/no_mop/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(acknowledged())
		fail_reason = "said it was on its way to a mess with no mop to clean it with"
		return BOT_GYM_FAIL
	return world.time - start_time >= 25 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Botany: a project's plant that has stopped bearing
// ---------------------------------------------------------------------------------------------

/// Bot Gym "mutates bluespace tomatoes, two hops from the shelf" timed out at 580 s with the bluespace tomato plants harvested every half
/// minute, two tomatoes in the bag and none of them ever left on the counter: the plant's stats shift at every harvest and its yield had
/// gone to nothing, and a project waits for a growing plant for more than the two it keeps for itself. The plant here is alive, has the
/// project's species, and is a long way from ripe, so it never gives another one: the botanist leaves what it has on the counter after a while.
/datum/bot_scenario/botany/bm2/project/two_hops/plant_gives_no_more
	name = "bm2 botany: a project's plant that is growing and gives no more, the botanist leaves what it has on the counter"
	desc = "A bluespace tomato plant is in the first lab tray, young and not to ripen for a long while, and the botanist holds two bluespace tomatoes already: as many as it keeps for itself. It doesn't wait for the plant forever: after a few minutes it tells the station and leaves one on the counter."
	time_limit = 380 SECONDS

/datum/bot_scenario/botany/bm2/project/two_hops/plant_gives_no_more/setup()
	..()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/tomato/blue/bluespace)
	H.age = 1
	H.harvest = FALSE
	H.myseed.maturation = 400
	H.update_icon()

/datum/bot_scenario/botany/bm2/project/two_hops/plant_gives_no_more/post_spawn()
	..()
	if(!recipe)
		return
	var/obj/machinery/hydroponics/H = first_placed("H")
	brain.botany_project.lab_trays[H] = /obj/item/seeds/tomato/blue
	for(var/i in 1 to 2)
		var/obj/item/reagent_containers/food/snacks/grown/tomato/blue/bluespace/T = new(bot, new /obj/item/seeds/tomato/blue/bluespace)
		bot.equip_to_slot_or_del(T, ITEM_SLOT_BACKPACK)
