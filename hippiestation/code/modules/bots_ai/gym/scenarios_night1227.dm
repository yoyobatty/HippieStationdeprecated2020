// Gym scenarios for the night of 2026-12-27: what nine Bot Shifts (batch night_base) showed bots doing for minutes on end.
// Run: tools/bot_gym/run_bot_gym.sh "night1227" 3

// ---------------------------------------------------------------------------------------------
// Left in a cell with no sentence running (goals/prisoner.dm leave_idle_cell(), bot_brain.dm is_wanderable_turf())
// ---------------------------------------------------------------------------------------------

/// Letters: B the prisoner, d the cell's door, i its timer (never started), l its locker.
/datum/bot_scenario/night1227_cell
	name = "unnamed"
	desc = "Shut in a cell whose timer nobody started."
	job = "Cook"
	kit_backpack = list()
	layout = list(
		"#########",
		"#...i...#",
		"####d####",
		"###.B.###",
		"###..l###",
		"#########")
	time_limit = 90 SECONDS
	var/obj/machinery/door_timer/timer
	var/obj/machinery/door/window/brigdoor/cell_door

/datum/bot_scenario/night1227_cell/issue_goal()
	return

/datum/bot_scenario/night1227_cell/setup()
	var/id = "gymcell[rand(1, 99999)]"
	cell_door = new(first_marker("d"))
	cell_door.dir = SOUTH
	cell_door.id = id
	cell_door.req_access = list(ACCESS_BRIG)
	var/obj/structure/closet/secure_closet/brig/locker = new(first_marker("l"))
	locker.id = id
	timer = new(first_marker("i"))
	timer.id = id
	timer.targets = list(cell_door, locker)
	timer.stat &= ~BROKEN

/datum/bot_scenario/night1227_cell/post_spawn()
	brain.gym_scripted = FALSE

/// Batch night_base run7, Reese Tanaka: the officer booking it was killed before the timer was started. It picked its emag up off the cell
/// floor and stood on one tile for the last eight and a half minutes of the shift.
/datum/bot_scenario/night1227_cell/emag
	name = "night1227: a traitor left in a cell with its emag and no timer running swipes the door and gets out"
	desc = "The officer died before starting the timer, and the prisoner's cryptographic sequencer is back in its pocket. It swipes the cell door and walks out."

/datum/bot_scenario/night1227_cell/emag/post_spawn()
	..()
	brain.bot_traitor = TRUE
	bot.equip_to_slot_or_del(new /obj/item/card/emag(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/night1227_cell/emag/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (get_turf(bot) in bot_get_cell_interior(timer)) ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/night1227_cell/emag/on_timeout()
	fail_reason = "still in the cell, the door [cell_door.density ? "shut" : "open"]"
	return BOT_GYM_FAIL

/// The same with the sentence running: the user's ruling is that traitors try the cell when nobody's watching
/datum/bot_scenario/night1227_cell/emag/serving
	name = "night1227: a traitor serving a sentence with its emag still on it swipes the cell door when nobody's watching"
	desc = "The timer's running and a lazy officer missed the cryptographic sequencer. Nobody about: it swipes the door."

/datum/bot_scenario/night1227_cell/emag/serving/post_spawn()
	..()
	brain.next_escape_try = world.time + 2 SECONDS
	timer.set_timer(10 MINUTES)
	timer.timer_start()

/// Nobody but the sort that would: a cook with nothing against its name doesn't break out, emag or no
/datum/bot_scenario/night1227_cell/law_abiding
	name = "night1227: a quiet cook left in a cell walks about it, and doesn't break out"
	desc = "Left in a cell with no timer running. It has a look about the cell instead of standing on one tile (every tile of a cell was somewhere no stroll goes, the one it was in too), and leaves the door alone though it has a card for it."
	time_limit = 100 SECONDS
	var/list/stood_on = list()

/datum/bot_scenario/night1227_cell/law_abiding/post_spawn()
	..()
	brain.temper = 0.2
	brain.nerve = 0.3
	bot.equip_to_slot_or_del(new /obj/item/card/emag(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/night1227_cell/law_abiding/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	stood_on |= get_turf(bot)
	if(!cell_door.density)
		fail_reason = "the cell door's open"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/night1227_cell/law_abiding/on_timeout()
	if(length(stood_on) >= 3)
		return BOT_GYM_PASS
	fail_reason = "stood on [length(stood_on)] tile\s of the cell in [time_limit / 10] s"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Floor tiles (goals/engineering_projects.dm get_floor_tiles)
// ---------------------------------------------------------------------------------------------

/// Batch night_base run6: 50 give-ups between three engineers. One stack of floor tiles was known of, behind a door none of them opens, so a
/// sheet of metal was never thought of.
/datum/bot_scenario/duty/floor_wreck/tiles_out_of_reach
	name = "night1227: floors: the only tiles it knows of are out of reach, so it makes some from metal"
	desc = "Bare plating, a stack of floor tiles shut behind windows, and metal sheets lying in the room. The engineer makes a tile from the metal instead of giving the floor up."
	with_tiles = FALSE
	layout = list(
		"##############",
		"#B.........#y#",
		"#....z..m..#.#",
		"##############")

/datum/bot_scenario/duty/floor_wreck/tiles_out_of_reach/damage(turf/open/floor/T)
	T.make_plating()

/datum/bot_scenario/duty/floor_wreck/tiles_out_of_reach/post_spawn()
	..()
	brain.note_seen(new /obj/item/stack/tile/plasteel(first_marker("y"), 20))
	brain.note_seen(new /obj/item/stack/sheet/metal(first_marker("m"), 10))

/// With neither to be had it's one try, and the rest of the floors wait: not the next tile of the same hole a moment later
/datum/bot_scenario/duty/floor_wreck/nothing_to_lay
	name = "night1227: floors: no tiles and no metal to be had, it gives up once, not once a tile"
	desc = "Four tiles blown off, and nothing to mend them with. The engineer finds that out on the first and leaves floors alone for a while."
	with_tiles = FALSE
	time_limit = 60 SECONDS
	max_goal_attempts = 20
	layout = list(
		"############",
		"#B.........#",
		"#....zzzz..#",
		"############")

/datum/bot_scenario/duty/floor_wreck/nothing_to_lay/damage(turf/open/floor/T)
	T.make_plating()

/datum/bot_scenario/duty/floor_wreck/nothing_to_lay/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/fix_floor"))
			.++

/datum/bot_scenario/duty/floor_wreck/nothing_to_lay/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(give_ups() > 1)
		fail_reason = "gave up on [give_ups()] floors, one after another"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/floor_wreck/nothing_to_lay/on_timeout()
	if(give_ups() == 1)
		return BOT_GYM_PASS
	fail_reason = "never took a floor on"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A window from the wrong side (goals/repair_damage.dm)
// ---------------------------------------------------------------------------------------------

/// Batch night_base: 13 of the 16 window repairs it had the glass for ended "I'd shut myself out on this side of it". The grille was whole, the
/// nearest way to it was out through External Access, and out there it wouldn't glaze it.
/datum/bot_scenario/duty/repair/from_outside/grille_whole
	name = "night1227: repairs: out in space by a whole grille, it goes round by the airlock and glazes it from inside"
	desc = "Suited up and out in space beside a grille that wants its glass. There's no way through the grille: it goes in by the airlock and puts the window in from the room."
	time_limit = 90 SECONDS
	layout = list(
		"########",
		"#sBss###",
		"##g#D###",
		"#.....##",
		"########")

/datum/bot_scenario/duty/repair/from_outside/grille_whole/post_spawn()
	..()
	for(var/obj/structure/grille/G in window_spot)
		qdel(G)
	new /obj/structure/grille(window_spot)
	var/obj/item/clothing/suit/space/hardsuit/suit = bot.wear_suit
	suit.ToggleHelmet() //its first look for a way in goes by whether it can be out here

/// Batch night_after run2, Micah Pemberton: in through the gap from space, and the window put back from the one tile behind it. The way out of
/// there is a door their card doesn't open. Their tank ran out.
/datum/bot_scenario/duty/repair/from_outside/nook
	name = "night1227: repairs: a gap in the hull with one shut-off tile behind it, it doesn't wall itself up in there"
	desc = "Suited up and out in space by a gap in the hull. Behind it is a single tile with no other way out. It leaves that window rather than glaze itself in."
	time_limit = 20 SECONDS
	layout = list(
		"#########",
		"#ssBssss#",
		"###g#####",
		"###.#####",
		"#########")

/datum/bot_scenario/duty/repair/from_outside/nook/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/window/fulltile/W = locate() in window_spot
	if(W)
		fail_reason = "glazed it from [isspaceturf(get_turf(bot)) ? "out in space" : "the shut-off tile behind it"]"
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/repair_window))
		return BOT_GYM_PENDING
	return LAZYLEN(brain.wrecks_blocked) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The same indoors, where there is a good side to do it from
/datum/bot_scenario/duty/repair/shut_off_side
	name = "night1227: repairs: a window between a corridor and a shut-off tile, it's put in from the corridor"
	desc = "The grille's broken too, so the gap's a way through. The tile behind it has no other way out: it mends the grille and glazes it from the corridor."
	layout = list(
		"#########",
		"###.#####",
		"###g#####",
		"#B......#",
		"#########")

/datum/bot_scenario/duty/repair/shut_off_side/post_spawn()
	..()
	window_spot = first_marker("g")
	bot_note_wreckage(new /obj/structure/window/fulltile(window_spot))
	var/obj/structure/window/W = locate() in window_spot
	qdel(W)
	for(var/obj/structure/grille/G in window_spot)
		qdel(G)
	new /obj/structure/grille/broken(window_spot)

/datum/bot_scenario/duty/repair/shut_off_side/check()
	. = ..()
	if(. == BOT_GYM_PASS && bot.y > window_spot.y)
		fail_reason = "shut itself in behind it"
		return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Covering a job behind a door its card doesn't open (bot_hopping.dm)
// ---------------------------------------------------------------------------------------------

/// Batch night_base run8 (Blake Ferreira) and run9 (Sage Whitlock): assistants with the Head of Personnel gone, both covering Cook on a card that
/// opens maintenance. Every dish they set out to cook ended at the kitchen door.
/datum/bot_scenario/duty/hopper/no_way_in
	name = "night1227: hopper: with no HoP to change its card, it doesn't take up a kitchen it can't get into"
	desc = "Healing, chemistry, mopping and the trays are seen to and nobody's cooking. The card's an assistant's and there's nobody to change it."
	layout = list(
		"#######",
		"#B....#",
		"#.....#",
		"#mmmm.#",
		"#######")
	/// What its card opens
	var/list/card_access = list(ACCESS_MAINT_TUNNELS)
	/// What it should be doing by the end
	var/should_be = "Assistant"

/datum/bot_scenario/duty/hopper/no_way_in/post_spawn()
	..()
	var/obj/item/card/id/card = bot.get_idcard(FALSE)
	card.access = card_access.Copy()
	brain.competence = 0.5 //the engine's not for it
	var/list/seen_to = list("Medical Doctor", "Chemist", "Janitor", "Botanist")
	for(var/i in 1 to length(seen_to))
		var/mob/living/carbon/human/other = second_bot(markers["m"][i], "Crew [i]")
		other.mind.assigned_role = seen_to[i]
		other.bot_brain.duties = list() //only here to hold the job

/datum/bot_scenario/duty/hopper/no_way_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/doing = brain.work_role()
	if(doing == "Assistant")
		return BOT_GYM_PENDING
	if(doing == should_be)
		return BOT_GYM_PASS
	fail_reason = "took up [doing], card or no card"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/hopper/no_way_in/on_timeout()
	if(should_be == "Assistant" && brain.next_hop_time == 0)
		return BOT_GYM_PASS
	fail_reason = "still [brain.work_role()], not [should_be]"
	return BOT_GYM_FAIL

/// The other half: a card that does open it will do, HoP or no HoP
/datum/bot_scenario/duty/hopper/no_way_in/card_will_do
	name = "night1227: hopper: with no HoP, a card that opens the kitchen is enough to take up the cooking"
	desc = "As the first, with the kitchen on its card."
	card_access = list(ACCESS_MAINT_TUNNELS, ACCESS_KITCHEN)
	should_be = "Cook"

// ---------------------------------------------------------------------------------------------
// The upgrade round with no room for what's in the other hand (goals/rnd_bench.dm take_rped)
// ---------------------------------------------------------------------------------------------

/// Batch night_base: 121 times the RPED went down on the floor "for a moment", twice a machine, and 8 of the 15 upgrades given up were with it
/// out of reach. The other hand's thing had nowhere to go: an atmospheric technician wears a firefighter tank where the bag would be.
/datum/bot_scenario/duty/bench/round/busy_hand/bag_full
	name = "night1227: upgrades: no room for what's in its other hand, that goes down and the RPED stays in hand"
	desc = "The round of the busy hand, with a bag that takes nothing more and a firefighter tank in the off hand. The tank's what goes on the floor, once."
	kit_hands = list(/obj/item/watertank/atmos)
	kit_backpack = list(/obj/item/screwdriver, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/pen)

// ---------------------------------------------------------------------------------------------
// What goes round in a hand all shift (bot_human.dm leaves_behind())
// ---------------------------------------------------------------------------------------------

/// Between jobs, with the bag on its back: it puts the thing down rather than walk about with it
/datum/bot_scenario/carried_about
	name = "night1227: hands: a firefighter tank isn't carried round in a hand between jobs"
	desc = "An atmospheric technician with a backpack on and a firefighter tank in its hand, with nothing to do. It puts the tank down."
	job = "Atmospheric Technician"
	kit_hands = list(/obj/item/watertank/atmos)
	time_limit = 25 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#.....#",
		"#######")
	/// Whether it should have put it down by the end
	var/goes_down = TRUE

/datum/bot_scenario/carried_about/post_spawn()
	..()
	brain.gym_tidies_hands = TRUE

/datum/bot_scenario/carried_about/issue_goal()
	return

/datum/bot_scenario/carried_about/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/path = kit_hands[1]
	var/obj/item/held = locate(path) in bot.held_items
	if(held)
		return BOT_GYM_PENDING
	if(!goes_down)
		fail_reason = "put it down"
		return BOT_GYM_FAIL
	return world.time > start_time + 12 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING //and it's still down

/datum/bot_scenario/carried_about/on_timeout()
	if(!goes_down)
		return BOT_GYM_PASS
	fail_reason = "still carrying it"
	return BOT_GYM_FAIL

/datum/bot_scenario/carried_about/rped
	name = "night1227: hands: a scientist with no round on leaves the RPED in the lab"
	desc = "In Science with the RPED in hand and nothing to fit. It's put down there for the next one to want it."
	job = "Scientist"
	kit_hands = list(/obj/item/storage/part_replacer)

/datum/bot_scenario/carried_about/rped/away
	name = "night1227: hands: away from its department, the RPED isn't left behind"
	desc = "An engineer with the RPED somewhere that isn't Engineering: it keeps hold of it till it's back."
	job = "Station Engineer"
	arena_is_home = FALSE
	goes_down = FALSE

// ---------------------------------------------------------------------------------------------
// A walk ended by something it stopped for (bot_goals.dm, the stall in goal_watchdog)
// ---------------------------------------------------------------------------------------------

/// Batch night_base run4, Drew Halvorsen: the RPED picked back up on the way to a sleeper ended the walk, and the job was given up for it
/datum/bot_scenario/walk_cut_short
	name = "night1227: walks: its walk to something ended on the way, it sets off again rather than give the job up"
	desc = "Off to fetch a wrench at the far end of the room. Half way there its walk is ended, as picking something up on the way ends one. It goes on and gets the wrench."
	time_limit = 30 SECONDS
	max_goal_attempts = 1
	layout = list(
		"################",
		"#B............w#",
		"################")
	var/obj/item/wrench/wanted
	var/cut_short = FALSE

/datum/bot_scenario/walk_cut_short/setup()
	wanted = place("w", new /obj/item/wrench(first_marker("w")))

/datum/bot_scenario/walk_cut_short/make_goal()
	return new /datum/bot_goal/take_item/exact(wanted)

/datum/bot_scenario/walk_cut_short/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!cut_short)
		if(brain.is_carried(wanted))
			fail_reason = "setup: got there before the walk could be ended"
			return BOT_GYM_FAIL
		if(brain.pursuing_kind == "goal" && get_dist(bot, first_marker("B")) >= 3)
			cut_short = TRUE
			log_line("the walk ended [get_dist(bot, wanted)] tiles short")
			brain.stop_pursuit()
		return BOT_GYM_PENDING
	if(brain.is_carried(wanted))
		return BOT_GYM_PASS
	if(bot_transcript_said("giving up on /datum/bot_goal/take_item/exact"))
		fail_reason = "gave the job up, [get_dist(bot, wanted)] tiles from it"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Running from somebody who comes after it and keeps hitting (bot_brain.dm try_run_for_it(), keeps_running_from())
// ---------------------------------------------------------------------------------------------

/// Filmed 2026-12-27 (tools/testkit/film_action.py): a doctor on 2 health set off running from a traitor, turned to fight at the next blow and
/// swung empty-handed until it was dead. fixes1112/hurt_gets_away hits it once, so it never saw this.
/datum/bot_scenario/night1227_chased
	name = "night1227: badly hurt and running, it keeps running when it's hit again on the way"
	desc = "Attacked at 20 health by somebody who follows and keeps hitting, it runs for it and doesn't turn round to trade blows."
	job = "Assistant"
	kit_backpack = list()
	layout = list(
		"##############################",
		"#CB..........................#",
		"##############################")
	time_limit = 20 SECONDS
	var/mob/living/carbon/human/assailant
	/// Blows that land on it once it's running, and the pace of the chase
	var/blows_running = 0
	var/chase_pace = 3
	var/ran = FALSE

/datum/bot_scenario/night1227_chased/issue_goal()
	return

/datum/bot_scenario/night1227_chased/post_spawn()
	assailant = stand_in(first_marker("C"), "Casey Assailant")
	bot.adjustBruteLoss(80)
	gym_after(2 SECONDS, CALLBACK(src, PROC_REF(come_at_it)))

/// A step after it, and a blow when beside it: the blow is only logged, so nothing but what it does decides how this ends
/datum/bot_scenario/night1227_chased/proc/come_at_it()
	if(QDELETED(assailant) || QDELETED(bot))
		return
	if(!ran && bot_transcript_said("disengaging from [assailant]: running for it"))
		ran = TRUE
	if(assailant.Adjacent(bot))
		log_combat(assailant, bot, "punched")
		if(ran)
			blows_running++
			land_blow()
	else
		step_towards(assailant, bot)
	gym_after(chase_pace, CALLBACK(src, PROC_REF(come_at_it)))

/// Said after the running started: only that counts as turning back
/datum/bot_scenario/night1227_chased/proc/turned_back()
	var/running = FALSE
	for(var/line in transcript)
		if(findtext(line, "disengaging from [assailant]: running for it"))
			running = TRUE
		else if(running && findtext(line, "attacking [assailant]"))
			return TRUE
	return FALSE

/datum/bot_scenario/night1227_chased/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(turned_back())
		fail_reason = "ran for it, was hit again and turned back to fight at [bot.health] health"
		return BOT_GYM_FAIL
	if(blows_running && get_dist(bot, first_marker("B")) >= 12)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/night1227_chased/on_timeout()
	fail_reason = "[ran ? "ran" : "never ran"], hit [blows_running] time\s on the way, [get_dist(bot, first_marker("B"))] tiles from where it started"
	return BOT_GYM_FAIL

/// The other side of it: with nowhere left to go, it fights
/datum/bot_scenario/night1227_chased/cornered
	name = "night1227: badly hurt with nowhere to run, it fights rather than stands there"
	desc = "As above, in a closet of a room. A run that gets it nowhere is over, and it hits back."
	layout = list(
		"####",
		"#CB#",
		"####")

/datum/bot_scenario/night1227_chased/cornered/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return turned_back() ? BOT_GYM_PASS : BOT_GYM_PENDING

/// What a blow does to it on the way, beyond being logged
/datum/bot_scenario/night1227_chased/proc/land_blow()
	return

/// Batch run_after, 2026-12-27: 22 of the 43 who were taken for cornered had been kicked or shoved to the floor, and got up swinging.
/datum/bot_scenario/night1227_chased/knocked_down
	name = "night1227: badly hurt and running, knocked to the floor on the way it gets up and runs on"
	desc = "As above, and the first blow on the way puts it on the floor for three seconds, hit all the while. Lying there isn't being cornered."
	var/floored = FALSE

/datum/bot_scenario/night1227_chased/knocked_down/land_blow()
	if(floored)
		return
	floored = TRUE
	bot.Paralyze(3 SECONDS)
	log_line("knocked down at [bot_coord(get_turf(bot))]")

// ---------------------------------------------------------------------------------------------
// Badly hurt with no bandages and no sleeper to be had (goals/self_heal.dm try_wait_in_medbay())
// ---------------------------------------------------------------------------------------------

/// Filmed 2026-12-27: an engineer on 2 health, every sleeper taken or out of reach, went back to work for five minutes until it collapsed.
/// Over 72 shifts 87 of the crew were in that spot and 51 were never seen to.
/datum/bot_scenario/night1227_waits_in_medbay
	name = "night1227: badly hurt with nothing to treat it and no sleeper free, it goes to Medbay and waits there"
	desc = "At 25 health with no supplies and no sleeper anywhere, it walks to Medbay and stays by the door for a doctor instead of going back to work."
	job = "Station Engineer"
	kit_backpack = list()
	layout = list(
		"####################",
		"#B................M#",
		"####################")
	time_limit = 30 SECONDS
	var/there_since = 0

/datum/bot_scenario/night1227_waits_in_medbay/post_spawn()
	bot.adjustBruteLoss(75)
	brain.gym_medbay_spot = first_marker("M")
	brain.no_medical_supplies_until = world.time + 10 MINUTES

/datum/bot_scenario/night1227_waits_in_medbay/issue_goal()
	brain.try_self_heal_round()

/datum/bot_scenario/night1227_waits_in_medbay/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("M")) > 2)
		if(there_since)
			fail_reason = "left Medbay after [(world.time - there_since) / 10] seconds, still at [bot.health] health"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(!there_since)
		there_since = world.time
	return (world.time > there_since + 12 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/night1227_waits_in_medbay/on_timeout()
	fail_reason = "never went to Medbay: [get_dist(bot, first_marker("M"))] tiles from it at [bot.health] health"
	return BOT_GYM_FAIL

/// Seen to, it's done waiting
/datum/bot_scenario/night1227_waits_in_medbay/seen_to
	name = "night1227: waiting hurt in Medbay, it's done waiting once it's been treated"
	desc = "As above, and it's patched up while it waits. It doesn't stand there for the rest of its two minutes."
	var/treated_at = 0

/datum/bot_scenario/night1227_waits_in_medbay/seen_to/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!treated_at)
		if(get_dist(bot, first_marker("M")) <= 2)
			if(!there_since)
				there_since = world.time
			else if(world.time > there_since + 4 SECONDS)
				treated_at = world.time
				bot.adjustBruteLoss(-75)
		return BOT_GYM_PENDING
	if(brain.state != BOT_STATE_GOAL)
		return BOT_GYM_PASS
	if(world.time > treated_at + 8 SECONDS)
		fail_reason = "still waiting eight seconds after it was treated"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Batch run_waitmed, 2026-12-27: 36 times somebody at half health or less was told there was no way into Medbay to wait. The four spots
/// nearest as the crow flies were the only ones tried (goals/security_medevac.dm medbay_drop_spot()), and were behind Medbay's own doors.
/datum/bot_scenario/night1227_waits_in_medbay/way_round
	name = "night1227: hurt, with the nearest of Medbay walled off, it finds the part it can walk to and waits there"
	desc = "Six tiles of Medbay Central are shut away right beside it, the only one it can get to is at the far end of the corridor. It goes there to wait."
	station_wide = TRUE //its Medbay Central stands in for the station's own
	layout = list(
		"####################",
		"#B................M#",
		"####################",
		"##NNNNNN############",
		"####################")
	var/area/medical/medbay/central/stand_in_medbay
	var/area/stations_own

/datum/bot_scenario/night1227_waits_in_medbay/way_round/setup()
	..()
	stations_own = GLOB.areas_by_type[/area/medical/medbay/central]
	stand_in_medbay = new
	GLOB.areas_by_type[/area/medical/medbay/central] = stand_in_medbay
	for(var/turf/T as anything in markers["M"] + markers["N"])
		var/area/old_area = T.loc
		old_area.contents -= T
		stand_in_medbay.contents += T
		T.change_area(old_area, stand_in_medbay)

/datum/bot_scenario/night1227_waits_in_medbay/way_round/post_spawn()
	..()
	brain.gym_medbay_spot = null

/datum/bot_scenario/night1227_waits_in_medbay/way_round/release_run()
	if(GLOB.areas_by_type[/area/medical/medbay/central] == stand_in_medbay)
		GLOB.areas_by_type[/area/medical/medbay/central] = stations_own
	return ..()

/// Batch run_suits, 2026-12-27: a cook on 28 health gave up on the way, an engineer was called to the crystal on the way, and neither would set
/// off again for six minutes, the rest they'd have had from being there.
/datum/bot_scenario/night1227_waits_in_medbay/called_away
	name = "night1227: hurt and called away on the way to Medbay, it sets off again inside a minute or so"
	desc = "It sets off to wait in Medbay and is dropped off it half way there. The six minutes before it would wait again are for somebody who's been and waited."
	time_limit = 80 SECONDS
	var/dropped_at = 0

/datum/bot_scenario/night1227_waits_in_medbay/called_away/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!dropped_at)
		if(istype(brain.current_goal, /datum/bot_goal/see_a_doctor/hurt) && get_dist(bot, first_marker("B")) >= 4)
			dropped_at = world.time
			brain.drop_goals("called away, by the gym")
		return BOT_GYM_PENDING
	return get_dist(bot, first_marker("M")) <= 2 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/night1227_waits_in_medbay/called_away/on_timeout()
	fail_reason = dropped_at ? "not back on its way [(world.time - dropped_at) / 10] seconds after, and wouldn't be for another [(brain.next_medbay_wait - world.time) / 10]" : "never set off for Medbay"
	return BOT_GYM_FAIL

/// Batch run_engfix, 2026-12-27: 22 waits, nobody came to 18 of them, and nobody waiting said so on the radio.
/datum/bot_scenario/night1227_waits_in_medbay/radios
	name = "night1227: waiting hurt in Medbay, it calls for a doctor on the radio, however lately it last called"
	desc = "There's a doctor on the station, out of sight, and the engineer's next call isn't due for five minutes. It calls from Medbay all the same."
	layout = list(
		"####################",
		"#B................M#",
		"####################",
		"#d##################",
		"####################")

/datum/bot_scenario/night1227_waits_in_medbay/radios/post_spawn()
	..()
	var/mob/living/carbon/human/doctor = stand_in(first_marker("d"), "Medbay Doctor")
	doctor.mind_initialize()
	doctor.mind.assigned_role = "Medical Doctor" //somebody to hear it, or nobody's asked
	bot.equip_to_slot_or_del(new /obj/item/radio/headset(bot), ITEM_SLOT_EARS)
	brain.gym_scripted = FALSE //call_for() keeps a scripted bot quiet
	brain.next_call_time = world.time + 5 MINUTES

/datum/bot_scenario/night1227_waits_in_medbay/radios/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return bot_transcript_said("called for a medical") ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/night1227_waits_in_medbay/radios/on_timeout()
	fail_reason = "never called for a doctor, [get_dist(bot, first_marker("M"))] tiles from Medbay"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// The failing crystal's air alarm (goals/setup_supermatter.dm sm_vents_shut_off())
// ---------------------------------------------------------------------------------------------

/// A failing crystal (a hugbox shard at no power, standing in for the station's) and its chamber's air alarm, left on "Cycle", which shuts
/// the vents. With the loop back on after 20 seconds without pumps, a real one fell to 16% in four minutes like that and held at 69%
/// with its vents open (MetaStation, 2026-12-27).
/datum/bot_scenario/night1227_crystal_vents
	name = "night1227: the crystal's failing and its air alarm has the vents shut, so an engineer opens them again"
	desc = "The chamber's air alarm is on Cycle, which keeps the cold gas out. The engineer sets it back to filtering."
	job = "Station Engineer"
	station_wide = TRUE //it stands in for the station's own crystal while it runs
	time_limit = 25 SECONDS
	max_goal_attempts = 10
	layout = list(
		"#############",
		"#B........a##",
		"#############",
		"######Y##n###",
		"#############")
	var/obj/machinery/power/supermatter_crystal/crystal
	var/obj/machinery/power/supermatter_crystal/stations_own
	var/obj/machinery/airalarm/alarm
	var/starts_on = 4 //AALARM_MODE_REPLACEMENT

/datum/bot_scenario/night1227_crystal_vents/setup()
	crystal = place("Y", new /obj/machinery/power/supermatter_crystal/shard/hugbox(first_marker("Y")))
	crystal.anchored = TRUE
	SSair.stop_processing_machine(crystal) //only here to be failing
	crystal.power = 0 //no radiation round it, so no radiation suit in the plan
	crystal.damage = crystal.explosion_point * 0.3
	stations_own = GLOB.main_supermatter_engine
	GLOB.main_supermatter_engine = crystal

/datum/bot_scenario/night1227_crystal_vents/post_spawn()
	var/obj/machinery/atmospherics/components/unary/portables_connector/port = place("n", new /obj/machinery/atmospherics/components/unary/portables_connector(first_marker("n")))
	var/obj/machinery/portable_atmospherics/canister/nitrogen/can = place("n", new /obj/machinery/portable_atmospherics/canister/nitrogen(first_marker("n")))
	can.connect(port) //with none on the loop the alarm is left alone
	alarm = place("a", new /obj/machinery/airalarm(first_marker("a")))
	alarm.mode = starts_on
	bot_refresh_hazards()

/datum/bot_scenario/night1227_crystal_vents/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/crystal_emergency)
	if(D?.try_start(brain))
		goal_attempts++
		log_line("[D.name]: started on [brain.current_goal?.target || "it"] (attempt [goal_attempts]/[max_goal_attempts])")

/datum/bot_scenario/night1227_crystal_vents/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.sm_crystal_failing())
		fail_reason = "the crystal doesn't read as failing: nothing to do"
		return BOT_GYM_FAIL
	if(!brain.sm_nitrogen_on_loop(crystal))
		fail_reason = "no nitrogen reads as on the loop, so the alarm would be left alone"
		return BOT_GYM_FAIL
	return alarm.mode == 1 ? BOT_GYM_PASS : BOT_GYM_PENDING //AALARM_MODE_SCRUBBING

/datum/bot_scenario/night1227_crystal_vents/on_timeout()
	fail_reason = "left the air alarm in mode [alarm.mode], its vents shut"
	return BOT_GYM_FAIL

/datum/bot_scenario/night1227_crystal_vents/release_run()
	if(GLOB.main_supermatter_engine == crystal)
		GLOB.main_supermatter_engine = stations_own
	. = ..()
	bot_refresh_hazards()

/// Engineers used to set that cycle themselves
/datum/bot_scenario/night1227_crystal_vents/never_cycled
	name = "night1227: the crystal's failing in hot gas, and nobody sets its air alarm to cycle"
	desc = "The gas round the crystal is at 5,000 K and the air alarm is filtering. Fifteen seconds on, it still is."
	starts_on = 1 //AALARM_MODE_SCRUBBING
	var/started = 0

/datum/bot_scenario/night1227_crystal_vents/never_cycled/post_spawn()
	..()
	started = world.time
	heat()

/datum/bot_scenario/night1227_crystal_vents/never_cycled/proc/heat()
	var/turf/open/T = get_turf(crystal)
	T.air.temperature = 5000

/datum/bot_scenario/night1227_crystal_vents/never_cycled/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.sm_nitrogen_on_loop(crystal))
		fail_reason = "no nitrogen reads as on the loop, so this shows nothing"
		return BOT_GYM_FAIL
	if(alarm.mode != 1)
		fail_reason = "set the air alarm to mode [alarm.mode], which shuts the vents"
		return BOT_GYM_FAIL
	heat() //the walls take it out
	return world.time > started + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Batch run_engfix run14, 2026-12-27: the engine room's air had gone bad. In a radiation suit an engineer had no path through a room they'd
/// had to leave for want of air, in a hardsuit none through the radiation, and they went on changing suits until the crystal exploded.
/datum/bot_scenario/night1227_pump_in_bad_air
	name = "night1227: a failing crystal's pump in its radiation where there's no air, so an engineer goes in in the hardsuit they have on"
	desc = "The crystal's losing integrity and the pump beside it is off, in the radiation, in no air, in a room the engineer had to leave for want of it. The engineer has a sealed hardsuit on, and a radiation suit in their bag. They switch the pump on, and don't change suits."
	job = "Station Engineer"
	station_wide = TRUE //it stands in for the station's own crystal while it runs
	time_limit = 30 SECONDS
	max_goal_attempts = 20
	layout = list(
		"#############",
		"#B.vvvpvvvvv#",
		"#############",
		"######Y##n###",
		"#############")
	var/obj/machinery/power/supermatter_crystal/crystal
	var/obj/machinery/power/supermatter_crystal/stations_own
	var/obj/machinery/atmospherics/components/binary/pump/pump
	var/area/bot_gym/engine_room

/datum/bot_scenario/night1227_pump_in_bad_air/setup()
	crystal = place("Y", new /obj/machinery/power/supermatter_crystal/shard/hugbox(first_marker("Y")))
	crystal.anchored = TRUE
	SSair.stop_processing_machine(crystal) //only here to be failing, and for where its radiation would reach
	crystal.power = 160
	crystal.damage = crystal.explosion_point * 0.3
	stations_own = GLOB.main_supermatter_engine
	GLOB.main_supermatter_engine = crystal
	engine_room = new
	for(var/turf/T as anything in markers["v"] + markers["p"])
		var/area/old_area = T.loc
		old_area.contents -= T
		engine_room.contents += T
		T.change_area(old_area, engine_room)

/datum/bot_scenario/night1227_pump_in_bad_air/post_spawn()
	pump = place("p", new /obj/machinery/atmospherics/components/binary/pump(first_marker("p")))
	pump.name = "Gas to Chamber"
	pump.on = FALSE
	var/obj/machinery/atmospherics/components/unary/portables_connector/port = place("n", new /obj/machinery/atmospherics/components/unary/portables_connector(first_marker("n")))
	var/obj/machinery/portable_atmospherics/canister/nitrogen/can = place("n", new /obj/machinery/portable_atmospherics/canister/nitrogen(first_marker("n")))
	can.connect(port)
	var/obj/item/clothing/suit/space/hardsuit/engine/suit = new(bot)
	bot.dropItemToGround(bot.wear_suit)
	bot.equip_to_slot_or_del(suit, ITEM_SLOT_OCLOTHING)
	suit.ToggleHelmet()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.dropItemToGround(bot.shoes)
	bot.equip_to_slot_or_del(new /obj/item/clothing/shoes/magboots(bot), ITEM_SLOT_FEET)
	var/obj/item/tank/internals/oxygen/O = new(bot)
	bot.equip_to_slot_or_del(O, ITEM_SLOT_SUITSTORE)
	bot.internal = O
	new /obj/item/clothing/suit/radiation(bot.back)
	LAZYSET(brain.bad_air_areas, engine_room, world.time + 5 MINUTES)
	bot_refresh_hazards()

/datum/bot_scenario/night1227_pump_in_bad_air/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/crystal_emergency)
	if(D?.try_start(brain))
		goal_attempts++
		log_line("[D.name]: started on [brain.current_goal?.target || "it"] (attempt [goal_attempts]/[max_goal_attempts])")

/datum/bot_scenario/night1227_pump_in_bad_air/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(pump.on)
		return BOT_GYM_PASS
	if(!bot_in_crystal_rads(pump) || !brain.in_bad_air(pump))
		fail_reason = "SETUP: the pump isn't in the crystal's radiation in bad air"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/night1227_pump_in_bad_air/on_timeout()
	fail_reason = "the pump's still off, after [goal_attempts] tries; ready for bad air [brain.is_eva_ready()], wearing [bot.wear_suit]"
	return BOT_GYM_FAIL

/datum/bot_scenario/night1227_pump_in_bad_air/release_run()
	if(GLOB.main_supermatter_engine == crystal)
		GLOB.main_supermatter_engine = stations_own
	. = ..()
	bot_refresh_hazards()
