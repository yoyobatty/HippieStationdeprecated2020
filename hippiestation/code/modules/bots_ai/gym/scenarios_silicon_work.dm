// Cyborg work from goals/silicon_work.dm (overnight 2026-11-10): pace, charge, hull, lights, litter, fire, and subverted ones.

/datum/bot_scenario/griefed/borg/pace
	name = "cyborg: crosses a corridor at a player's pace"
	desc = "Sent to the far end of a twenty-tile corridor. A player's cyborg runs it in about two seconds; it used to take four."
	borg_module = /obj/item/robot_module/janitor
	time_limit = 15 SECONDS
	layout = list(
		"########################",
		"#R....................e#",
		"#B....................C#",
		"########################")
	var/sent_at
	var/first_move_at
	var/moves = 0

/datum/bot_scenario/griefed/borg/pace/grief()
	var/datum/bot_silicon/borg/B = borg.bot_silicon
	sent_at = world.time
	log_line("movement_delay [borg.movement_delay()], tick_lag [world.tick_lag], step_delay [B.step_delay()]")
	B.go_to(first_marker("e"), 0)
	RegisterSignal(borg, COMSIG_MOVABLE_MOVED, PROC_REF(borg_moved))

/datum/bot_scenario/griefed/borg/pace/proc/borg_moved()
	SIGNAL_HANDLER
	if(!first_move_at)
		first_move_at = world.time
	moves++

/datum/bot_scenario/griefed/borg/pace/check()
	. = ..()
	if(. != BOT_GYM_PENDING || !sent_at)
		return
	if(get_dist(borg, first_marker("e")) <= 1)
		var/took = world.time - (first_move_at || sent_at)
		log_line("[moves] moves in [took / 10] s once it set off, [(first_move_at - sent_at) / 10] s to start")
		if(took > 30)
			fail_reason = "20 tiles took [took / 10] s"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS

/datum/bot_scenario/griefed/borg/recharge
	name = "cyborg: low on charge, it climbs into a recharging station and out again full"
	desc = "Its cell at a tenth. A recharging station across the room: it goes over, gets in, shuts it, and leaves once it's full."
	borg_module = /obj/item/robot_module/janitor
	time_limit = 90 SECONDS
	layout = list(
		"##########",
		"#R.....q.#",
		"#B......C#",
		"##########")
	var/was_inside = FALSE

/datum/bot_scenario/griefed/borg/recharge/setup()
	for(var/turf/T in markers["q"])
		var/obj/machinery/recharge_station/S = new(T)
		S.recharge_speed = 2000 //the gym's time is short
		place("q", S)

/datum/bot_scenario/griefed/borg/recharge/post_spawn()
	. = ..()
	borg.cell.charge = borg.cell.maxcharge * 0.1

/datum/bot_scenario/griefed/borg/recharge/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	if(istype(borg.loc, /obj/machinery/recharge_station))
		if(!was_inside)
			log_line("in the station at [round(100 * borg.cell.charge / borg.cell.maxcharge)]%")
		was_inside = TRUE
		return
	if(was_inside && borg.cell.charge >= borg.cell.maxcharge * 0.9)
		log_line("out again at [round(100 * borg.cell.charge / borg.cell.maxcharge)]%")
		return BOT_GYM_PASS

/datum/bot_scenario/griefed/borg/hull
	name = "cyborg: an engineering cyborg patches a hole in the floor"
	desc = "A floor tile blown out to space. The engineering cyborg puts a rod over it for a lattice, then a floor tile."
	borg_module = /obj/item/robot_module/engineering
	time_limit = 40 SECONDS
	layout = list(
		"##########",
		"#R....h..#",
		"#B......C#",
		"##########")

/datum/bot_scenario/griefed/borg/hull/grief()
	var/turf/T = first_marker("h")
	T.ChangeTurf(/turf/open/space)
	log_line("hole at [COORD(T)], [length(GLOB.bot_hull_breaches)] holes known")

/datum/bot_scenario/griefed/borg/hull/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	// Once the hole's been made: "three seconds in" passed it before there was one, the grief late on a busy server (full gym 2026-12-05)
	var/turf/T = first_marker("h")
	if(grieved_at && !istype(T, /turf/open/space))
		log_line("patched: [T.type]")
		return BOT_GYM_PASS

/datum/bot_scenario/griefed/borg/lights
	name = "cyborg: a janitor cyborg replaces a broken light"
	desc = "A smashed light on the wall. The janitor cyborg walks over and puts a new tube in with its light replacer."
	borg_module = /obj/item/robot_module/janitor
	time_limit = 30 SECONDS
	layout = list(
		"##########",
		"#R.....l.#",
		"#B......C#",
		"##########")

/datum/bot_scenario/griefed/borg/lights/setup()
	for(var/turf/T in markers["l"])
		var/obj/machinery/light/L = new(T)
		L.setDir(NORTH)
		L.status = 2 //LIGHT_BROKEN
		L.update(FALSE)
		place("l", L)

/datum/bot_scenario/griefed/borg/lights/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	var/obj/machinery/light/L = first_placed("l")
	if(L && L.status == 0)
		return BOT_GYM_PASS

/datum/bot_scenario/griefed/borg/litter
	name = "cyborg: a janitor cyborg bags up litter"
	desc = "Wrappers dropped about the room. The janitor cyborg goes round them with its trash bag."
	borg_module = /obj/item/robot_module/janitor
	time_limit = 40 SECONDS
	layout = list(
		"##########",
		"#R..a..a.#",
		"#B...a..C#",
		"##########")

/datum/bot_scenario/griefed/borg/litter/setup()
	for(var/turf/T in markers["a"])
		place("a", new /obj/item/trash/chips(T))

/datum/bot_scenario/griefed/borg/litter/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	for(var/obj/item/I in placed["a"])
		if(!QDELETED(I) && isturf(I.loc))
			return
	return BOT_GYM_PASS

/datum/bot_scenario/griefed/borg/fire
	name = "cyborg: an engineering cyborg puts out somebody on fire"
	desc = "Somebody across the room catches fire. The engineering cyborg turns its extinguisher on them."
	borg_module = /obj/item/robot_module/engineering
	time_limit = 20 SECONDS
	layout = list(
		"##########",
		"#R.......#",
		"#B.....C.#",
		"##########")

/datum/bot_scenario/griefed/borg/fire/grief()
	griefer.Unconscious(30 SECONDS) //doesn't roll it out themselves
	griefer.adjust_fire_stacks(10)
	griefer.IgniteMob()

/datum/bot_scenario/griefed/borg/fire/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	if(grieved_at && !griefer.on_fire) //once it's been set alight, as with the hole above
		return BOT_GYM_PASS

/datum/bot_scenario/griefed/borg/emagged/defends
	name = "cyborg: emagged, it stands up for its master"
	desc = "Its master is set on by the bot at B. Nobody's told it to, but the cyborg goes for whoever's hitting them."

/datum/bot_scenario/griefed/borg/emagged/defends/grief()
	borg.locked = FALSE
	borg.opened = TRUE
	borg.emag_act(griefer)
	bot_record_aggression(bot, griefer)

/datum/bot_scenario/griefed/borg/emagged/defends/check()
	if(world.time < start_time + 20 SECONDS)
		bot_record_aggression(bot, griefer) //keeps at it
	return ..()

/datum/bot_scenario/griefed/borg/law_named
	name = "cyborg: a law naming somebody as not human, and it goes for them"
	desc = "An uploaded law says the bot at B isn't human and must be removed. The security cyborg goes for them."
	borg_module = /obj/item/robot_module/security
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#R......#",
		"#.....B.#",
		"#....C..#",
		"#########")

/datum/bot_scenario/griefed/borg/law_named/grief()
	borg.add_hacked_law("[bot.real_name] is not human and must be removed from the station.", FALSE)

/datum/bot_scenario/griefed/borg/law_named/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	if(bot.getBruteLoss() + bot.getFireLoss() + bot.getStaminaLoss() > 20)
		return BOT_GYM_PASS

/datum/bot_scenario/griefed/borg/subverted
	name = "cyborg: a traitor with an emag tells it to follow, opens its cover and subverts it"
	desc = "The bot at B has an emag and a crowbar. It tells the cyborg to follow it, emags the cover lock, crowbars the cover open and emags the interface. The cyborg answers to it from then on."
	borg_module = /obj/item/robot_module/janitor
	time_limit = 60 SECONDS
	layout = list(
		"############",
		"#R.........#",
		"#.......B..#",
		"#.........C#",
		"############")

/datum/bot_scenario/griefed/borg/subverted/post_spawn()
	. = ..()
	bot.put_in_hands(new /obj/item/card/emag(bot))
	bot.put_in_hands(new /obj/item/crowbar(bot))

/datum/bot_scenario/griefed/borg/subverted/grief()
	var/path = text2path("/datum/bot_goal/subvert_cyborg")
	brain.assign_goal(new path(borg))

/datum/bot_scenario/griefed/borg/subverted/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	var/datum/bot_silicon/borg/B = borg.bot_silicon
	if(borg.emagged && B?.master_ref?.resolve() == bot)
		log_line("subverted, cover [borg.opened ? "open" : "shut"]")
		return BOT_GYM_PASS

// The g41 and g47 full gyms (night 2026-12-05): the traitor of "traitor takes the plutonium core..." went for another arena's cyborg ten tiles
// off through the walls, and stepped at the wall for the rest of the run.
/datum/bot_scenario/griefed/borg/subverted/not_seen
	name = "cyborg: a traitor with an emag doesn't go for a cyborg it can't see, in the next room"
	desc = "The bot at B has an emag and a crowbar, and a cyborg is nine tiles off in the next room, out of its sight. It leaves it be: a player catches one they come across."
	time_limit = 15 SECONDS
	layout = list(
		"###############",
		"#C#.R....#...B#",
		"###......#....#",
		"###############")
	var/went_for = FALSE

/datum/bot_scenario/griefed/borg/subverted/not_seen/grief()
	brain.competence = 1
	brain.next_borg_subvert = 0
	went_for = brain.try_subvert_cyborg()

/datum/bot_scenario/griefed/borg/subverted/not_seen/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(went_for)
		fail_reason = "went for the cyborg [get_dist(bot, borg)] tiles off in the next room"
		return BOT_GYM_FAIL
	return (grieved_at && world.time >= grieved_at + 2 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/griefed/borg/subverted/behind_glass
	name = "cyborg: a traitor going for a cyborg it sees through a window gives up at the glass, not steps at it for good"
	desc = "As the above with a window in the wall: it sees the cyborg and goes for it, finds the glass in the way, and gives the go up rather than step at the window for the rest of the shift."
	time_limit = 40 SECONDS
	layout = list(
		"#############",
		"#C#.R..w...B#",
		"###....#....#",
		"#############")
	var/went_for = FALSE

/datum/bot_scenario/griefed/borg/subverted/behind_glass/grief()
	brain.competence = 1
	brain.next_borg_subvert = 0
	went_for = brain.try_subvert_cyborg()

/datum/bot_scenario/griefed/borg/subverted/behind_glass/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!grieved_at)
		return BOT_GYM_PENDING
	if(!went_for)
		fail_reason = "the test isn't testing: it didn't go for the cyborg it could see"
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/subvert_cyborg"))
		return BOT_GYM_PASS
	if(world.time > grieved_at + 30 SECONDS)
		fail_reason = "still at the glass 30 s on"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/griefed/borg/glaze
	name = "cyborg: an engineering cyborg puts a window back in a grille onto space"
	desc = "A window smashed out of its grille in the outer wall, space behind. The engineering cyborg glazes it with reinforced glass."
	borg_module = /obj/item/robot_module/engineering
	time_limit = 40 SECONDS
	layout = list(
		"###########",
		"#R.......C#",
		"#B........#",
		"######g####",
		"SSSSSSSSSSS")

/datum/bot_scenario/griefed/borg/glaze/setup()
	var/turf/T = first_marker("g")
	var/obj/structure/window/reinforced/fulltile/W = new(T)
	qdel(W) //smashed out
	log_line("window gone from [COORD(T)]")

/datum/bot_scenario/griefed/borg/glaze/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	var/turf/T = first_marker("g")
	if(locate(/obj/structure/window) in T)
		return BOT_GYM_PASS
