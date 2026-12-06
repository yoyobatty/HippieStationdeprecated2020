// Bot gym scenarios for the bot content push 2026-11-28, area "jobs" (goals/job_extras.dm).
//
// What's new in job_extras.dm is reached by name here (text2path, GLOB.vars), so a build without it still compiles and these fail on it.
// Layout letters: C a bounty console, Y the bay (a clear bit of floor to set things down on), s something the bounty's after, N a stop on a round.

/// The bounty board is the station's, not an arena's: these run alone, by name.
/datum/bot_scenario/duty/bm2_jobs
	station_wide = TRUE
	time_limit = 120 SECONDS
	max_goal_attempts = 40
	/// The bounties the board had before the scenario's own went on it
	var/list/old_bounties
	var/datum/bounty/item/test_bounty
	var/test_bounty_type = /datum/bounty/item/assistant/soap
	var/test_items_type = /obj/item/soap
	var/test_items = 3

/datum/bot_scenario/duty/bm2_jobs/proc/gvar(name)
	return (name in GLOB.vars) ? GLOB.vars[name] : null

/datum/bot_scenario/duty/bm2_jobs/proc/set_gvar(name, value)
	if(name in GLOB.vars)
		GLOB.vars[name] = value

/// The board is one list for the whole server: one of these scenarios has it at a time, the others wait their turn (the arenas are built, the clock isn't running).
GLOBAL_VAR_INIT(bm2_jobs_board_busy, FALSE)

/datum/bot_scenario/duty/bm2_jobs/setup()
	while(GLOB.bm2_jobs_board_busy)
		sleep(1 SECONDS)
	GLOB.bm2_jobs_board_busy = TRUE
	duty_type = text2path("/datum/bot_duty/bounty_work")
	old_bounties = GLOB.bounties_list
	test_bounty = new test_bounty_type
	GLOB.bounties_list = list(test_bounty)
	set_gvar("bot_bounty_plan", null)
	set_gvar("bot_bounty_next_look", 0)
	set_gvar("bot_bounty_hold_until", 0)
	var/turf/console_spot = first_marker("C")
	if(console_spot)
		place("C", new /obj/machinery/computer/bounty(console_spot))
	for(var/turf/T in markers["s"])
		if(test_items-- > 0)
			place("s", new test_items_type(T))

/datum/bot_scenario/duty/bm2_jobs/release_run()
	if(old_bounties)
		GLOB.bounties_list = old_bounties
		GLOB.bm2_jobs_board_busy = FALSE
	set_gvar("bot_bounty_plan", null)
	set_gvar("bot_bounty_hold_until", 0)
	. = ..()

/// How many of the bounty's things lie on or next to the Y tile (it arrives beside the spot, as anybody walking to a tile does)
/datum/bot_scenario/duty/bm2_jobs/proc/things_in_bay()
	. = 0
	var/turf/bay = first_marker("Y")
	for(var/obj/item/I in range(2, bay))
		if(isturf(I.loc) && test_bounty.applies_to(I))
			.++

// ---------------------------------------------------------------------------------------------
// Cargo bounties (job_extras.dm)
// ---------------------------------------------------------------------------------------------

/// Measured: bounties were never looked at in 18 Bot Shifts (job_time.py: Quartermaster 88% between jobs, Cargo Technician 73%).
/datum/bot_scenario/duty/bm2_jobs/bounty_fetch
	name = "bounty: it reads the board, fetches the three soaps it asks for, and sets them down in the bay"
	desc = "A bounty console with one bounty on it, three soaps for CentCom's bathrooms, and three soaps lying about the room. The cargo technician goes to the console, looks at the list, picks the bounty (it can get hold of all three), fetches the soaps one at a time, and sets each down in the bay."
	job = "Cargo Technician"
	time_limit = 150 SECONDS
	layout = list(
		"################",
		"#B...C.......s.#",
		"#..............#",
		"#.s.........s..#",
		"#.Y............#",
		"################")

/datum/bot_scenario/duty/bm2_jobs/bounty_fetch/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no bounty duty: a cargo technician doesn't work the board"
		return BOT_GYM_FAIL
	if(things_in_bay() >= 3 && brain.state == BOT_STATE_WANDER && !brain.current_goal)
		if(!bot_transcript_said("picked the bounty on"))
			fail_reason = "the soaps are in the bay and it never picked the bounty"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_jobs/bounty_fetch/on_timeout()
	fail_reason = ispath(duty_type) ? "[things_in_bay()] of 3 soaps in the bay in [time_limit / 10]s" : "no bounty duty: a cargo technician doesn't work the board"
	return BOT_GYM_FAIL

/// The control: a bounty for something there isn't any of. A person sees the board has nothing for them and goes back to what they were doing.
/datum/bot_scenario/duty/bm2_jobs/bounty_nothing
	name = "bounty: the bounty asks for soap and there's none about, so it doesn't go looking"
	desc = "The same console and bounty, and no soap anywhere in the room. The cargo technician looks at the board, sees nothing it can get hold of, and goes on with something else: no bounty picked, nothing fetched."
	job = "Cargo Technician"
	test_items = 0
	time_limit = 40 SECONDS
	layout = list(
		"################",
		"#B...C.........#",
		"#..............#",
		"#.Y............#",
		"################")

/datum/bot_scenario/duty/bm2_jobs/bounty_nothing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no bounty duty: a cargo technician doesn't work the board"
		return BOT_GYM_FAIL
	if(gvar("bot_bounty_plan"))
		fail_reason = "picked a bounty for soap with none to be had"
		return BOT_GYM_FAIL
	// It has looked at the board and come away
	if(bot_transcript_said("nothing on the bounty board") && brain.state == BOT_STATE_WANDER && !brain.current_goal)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_jobs/bounty_nothing/on_timeout()
	fail_reason = ispath(duty_type) ? "never went to look at the board" : "no bounty duty: a cargo technician doesn't work the board"
	return BOT_GYM_FAIL

/// A bounty that's been filled sits there until somebody presses Claim: the credits are only in the budget then.
/datum/bot_scenario/duty/bm2_jobs/bounty_claim
	name = "bounty: a filled bounty is claimed at the console, and the reward goes into the Cargo budget"
	desc = "A bounty the shuttle's already counted three soaps for, and the console it's claimed at. The cargo technician walks over and presses Claim: the bounty is claimed and the Cargo budget is up by the reward."
	job = "Cargo Technician"
	test_items = 0
	time_limit = 40 SECONDS
	layout = list(
		"################",
		"#B...C.........#",
		"#..............#",
		"################")
	var/budget_before

/datum/bot_scenario/duty/bm2_jobs/bounty_claim/setup()
	..()
	test_bounty.shipped_count = test_bounty.required_count
	var/datum/bank_account/budget = SSeconomy.get_dep_account(ACCOUNT_CAR)
	budget_before = budget?.account_balance

/datum/bot_scenario/duty/bm2_jobs/bounty_claim/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no bounty duty: a filled bounty is never claimed"
		return BOT_GYM_FAIL
	if(!test_bounty.claimed)
		return BOT_GYM_PENDING
	var/datum/bank_account/budget = SSeconomy.get_dep_account(ACCOUNT_CAR)
	if(budget?.account_balance < budget_before + test_bounty.reward)
		fail_reason = "claimed, and the budget's [budget?.account_balance] from [budget_before]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/bm2_jobs/bounty_claim/on_timeout()
	fail_reason = ispath(duty_type) ? "the filled bounty was never claimed" : "no bounty duty: a filled bounty is never claimed"
	return BOT_GYM_FAIL

/// The whole run on the station's own supply shuttle: three soaps already set down in the bay for the bounty, the shuttle at CentCom. The
/// technician calls it in, loads the three aboard one at a time, and nobody else sends it off meanwhile (goals/cargo.dm's hold); the scenario
/// sends it as the cargo round would, the shuttle's sale counts the soaps (supply.dm sell()), and the technician claims the bounty.
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "loads the soaps aboard" 1
/datum/bot_scenario/duty/bm2_jobs/bounty_shuttle
	name = "bounty: three soaps set down in the bay, it calls the supply shuttle, loads them aboard and claims the bounty when they've sold"
	desc = "The real supply shuttle at CentCom, three soaps in the bay and the bounty picked. The cargo technician calls the shuttle in, carries the soaps aboard one at a time (a second technician's cargo round doesn't send the shuttle off with the first one aboard), and once the shuttle's sold them the bounty is filled and the technician presses Claim: the Cargo budget is up by the reward."
	job = "Cargo Technician"
	time_limit = 420 SECONDS
	test_items = 0
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/setup_problem
	var/phase = 0
	var/budget_before
	var/mob/living/carbon/human/other_tech
	var/held_checked = FALSE

/datum/bot_scenario/duty/bm2_jobs/bounty_shuttle/proc/soaps_aboard()
	. = 0
	var/obj/docking_port/mobile/supply/S = SSshuttle.supply
	if(!S?.shuttle_areas)
		return
	for(var/area/A as anything in S.shuttle_areas)
		for(var/obj/item/soap/I in A)
			if(isturf(I.loc))
				.++

/datum/bot_scenario/duty/bm2_jobs/bounty_shuttle/setup()
	..()
	var/obj/docking_port/mobile/supply/S = SSshuttle.supply
	if(!S || !GLOB.areas_by_type[/area/quartermaster/storage] || !SSshuttle.getDock("supply_home"))
		not_applicable = TRUE //a map with no supply dock (the testbench): nothing here to judge, so a filter like "bounty" doesn't fail on it
		return
	if(S.mode != SHUTTLE_IDLE || S.getDockedId() != "supply_away")
		setup_problem = "setup: the supply shuttle isn't sat idle at CentCom ([S.mode] at [S.getDockedId()])"
		return
	SSshuttle.shoppinglist.Cut()
	var/datum/bank_account/budget = SSeconomy.get_dep_account(ACCOUNT_CAR)
	budget_before = budget?.account_balance

/// A clear bit of floor in the station's cargo bay, away from the doors: the bay proper, so a different one each time it's asked
/datum/bot_scenario/duty/bm2_jobs/bounty_shuttle/proc/bay_spot()
	var/area/bay = GLOB.areas_by_type[/area/quartermaster/storage]
	var/list/spots = list()
	for(var/turf/open/floor/T in bay)
		if(is_blocked_turf(T, TRUE) || (locate(/obj/machinery/door) in range(1, T)) || (locate(/obj/machinery/conveyor) in T) || (locate(/mob/living) in T) || (locate(/obj/item) in T))
			continue
		spots += T
	return length(spots) ? pick(spots) : null

/datum/bot_scenario/duty/bm2_jobs/bounty_shuttle/post_spawn()
	..()
	give_job_id(list(ACCESS_CARGO, ACCESS_MAILSORTING, ACCESS_MAINT_TUNNELS, ACCESS_QM))
	if(not_applicable || setup_problem)
		return
	var/path = text2path("/datum/bot_bounty_plan")
	if(!path || !ispath(duty_type))
		return //a build without it: the check says so
	var/turf/start = bay_spot()
	if(!start)
		setup_problem = "setup: no clear floor in the cargo bay"
		return
	bot.forceMove(start)
	var/datum/plan = new path(test_bounty, call(test_bounty, "bot_roots")())
	for(var/n in 1 to 3)
		var/turf/spot = bay_spot()
		var/obj/item/soap/S = new(spot)
		bot_note_mapped(S)
		plan.vars["staged"] += WEAKREF(S)
	set_gvar("bot_bounty_plan", plan)
	// A colleague on the same shift, whose own round would send the shuttle back the moment it's docked and empty of crates
	var/turf/by = bay_spot()
	other_tech = second_bot(by, "Jo Second")
	other_tech.mind.assigned_role = "Cargo Technician"
	var/obj/item/card/id/C = new(other_tech)
	C.registered_name = other_tech.real_name
	C.assignment = "Cargo Technician"
	C.access = list(ACCESS_CARGO, ACCESS_MAILSORTING, ACCESS_MAINT_TUNNELS, ACCESS_QM)
	other_tech.equip_to_slot_or_del(C, ITEM_SLOT_ID)

/datum/bot_scenario/duty/bm2_jobs/bounty_shuttle/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(not_applicable)
		log_line("not applicable: this map has no supply dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(!ispath(duty_type) || !text2path("/datum/bot_bounty_plan"))
		fail_reason = "no bounty duty: three soaps sit in the bay for good"
		return BOT_GYM_FAIL
	var/obj/docking_port/mobile/supply/S = SSshuttle.supply
	switch(phase)
		if(0)
			var/aboard = soaps_aboard()
			if(aboard >= 1 && !held_checked)
				// Mid-loading: the second technician's own round, at the shuttle's dock with it docked and no crates aboard
				held_checked = TRUE
				var/datum/bot_duty/cargo_round = bot_duty_of(/datum/bot_duty/cargo)
				if(cargo_round && S.mode == SHUTTLE_IDLE && S.getDockedId() == "supply_home")
					cargo_round.try_start(other_tech.bot_brain)
					var/datum/bot_goal/work_cargo_console/sends = other_tech.bot_brain.current_goal
					if(istype(sends) && sends.task == "send")
						fail_reason = "the second technician sent the shuttle away with the soaps still being loaded"
						return BOT_GYM_FAIL
			if(aboard >= 3)
				log_line("three soaps aboard: sending the shuttle as the cargo round would")
				held_checked = TRUE
				S.export_categories = EXPORT_CARGO
				SSshuttle.moveShuttle("supply", "supply_away", TRUE)
				phase = 1
		if(1)
			if(test_bounty.shipped_count >= test_bounty.required_count)
				log_line("the sale counted the soaps")
				phase = 2
		if(2)
			if(test_bounty.claimed)
				var/datum/bank_account/budget = SSeconomy.get_dep_account(ACCOUNT_CAR)
				if(budget?.account_balance < budget_before + test_bounty.reward)
					fail_reason = "claimed, and the budget's [budget?.account_balance] from [budget_before]"
					return BOT_GYM_FAIL
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_jobs/bounty_shuttle/on_timeout()
	if(!ispath(duty_type))
		fail_reason = "no bounty duty: three soaps sit in the bay for good"
	else
		fail_reason = "phase [phase]: [soaps_aboard()] soaps aboard, shuttle [SSshuttle.supply?.mode] at [SSshuttle.supply?.getDockedId()], bounty [test_bounty.shipped_count]/[test_bounty.required_count] [test_bounty.claimed ? "claimed" : "not claimed"]"
	return BOT_GYM_FAIL

/// A look at what the board offers a technician on the station's own map (not judged, only fails if there's no duty): of the bounties a
/// round's board is made up of, how many it finds it could fill from what it knows of. Run it a few times for different boards.
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "a look at what the board offers" 6
/datum/bot_scenario/duty/bm2_jobs/bounty_board_look
	name = "bounty: a look at what the board offers a technician in the cargo bay (not judged)"
	desc = "The station's own bounty board as a round generates it, a technician stood in the cargo bay. It counts the item bounties it could fill from what it knows of, and says which in the transcript."
	job = "Cargo Technician"
	time_limit = 30 SECONDS
	test_items = 0
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable

/datum/bot_scenario/duty/bm2_jobs/bounty_board_look/setup()
	..()
	GLOB.bounties_list = list() //a board as a round makes it
	if(!GLOB.areas_by_type[/area/quartermaster/storage])
		not_applicable = TRUE
		return
	setup_bounties()

/datum/bot_scenario/duty/bm2_jobs/bounty_board_look/post_spawn()
	..()
	if(not_applicable || !ispath(duty_type))
		return
	var/area/bay = GLOB.areas_by_type[/area/quartermaster/storage]
	for(var/turf/open/floor/T in bay)
		if(!is_blocked_turf(T, TRUE))
			bot.forceMove(T)
			break
	give_job_id(list(ACCESS_CARGO, ACCESS_MAILSORTING, ACCESS_MAINT_TUNNELS, ACCESS_QM, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_MINERAL_STOREROOM))

/datum/bot_scenario/duty/bm2_jobs/bounty_board_look/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(not_applicable)
		log_line("not applicable: this map has no cargo bay")
		return BOT_GYM_PASS
	if(!ispath(duty_type))
		fail_reason = "no bounty duty"
		return BOT_GYM_FAIL
	var/items = 0
	var/fillable = 0
	var/ordered = 0
	var/list/by_order = list()
	var/list/asked_for = list()
	var/list/names = list()
	brain.glance_at_items()
	for(var/datum/bounty/item/B in GLOB.bounties_list)
		items++
		var/list/roots = call(B, "bot_roots")()
		if(!length(roots) || B.required_count - B.shipped_count > 6)
			continue
		var/list/source = call(brain, "bounty_source")(B, roots)
		if(source[2] >= B.required_count - B.shipped_count)
			fillable++
			names += "[B.name] x[B.required_count] ([B.reward])"
			continue
		var/list/pack = call("/proc/bot_bounty_pack_for")(B, B.required_count - B.shipped_count)
		if(pack)
			var/datum/supply_pack/P = pack[1]
			ordered++
			by_order += "[B.name] x[B.required_count] ([B.reward]) from [pack[2]] x [P.name] ([P.cost])"
			continue
		var/list/dept = call("/proc/bot_bounty_askable")(B)
		if(dept)
			asked_for += "[B.name] x[B.required_count] ([B.reward], [dept[3]])"
	log_line("[length(GLOB.bounties_list)] bounties on the board, [items] for items, [fillable] it could fill from stock: [english_list(names)]; [ordered] more by ordering a crate: [english_list(by_order)]; [length(asked_for)] more a department could be asked for: [english_list(asked_for)]")
	// What a technician's look at the board costs the server, as a share of one tick (a tick is 50 ms): it looks once in five minutes
	var/start = TICK_USAGE
	call(brain, "bounty_pool")()
	log_line("the pool of what's in lockers took [round(TICK_USAGE - start, 0.1)]% of a tick")
	start = TICK_USAGE
	call(brain, "pick_bounty")()
	log_line("the first look at the board took [round(TICK_USAGE - start, 0.1)]% of a tick (it indexes the kinds on its first)")
	start = TICK_USAGE
	call(brain, "pick_bounty")()
	log_line("the next look at the board took [round(TICK_USAGE - start, 0.1)]% of a tick")
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Doctors going round the station (job_extras.dm ward_round)
// ---------------------------------------------------------------------------------------------

/// Measured: Medical Doctors were at work 13% of 353 bot-minutes over 18 shifts, between jobs 77%. N marks the stops a round makes in an arena.
/datum/bot_scenario/duty/bm2_ward
	job = "Medical Doctor"
	time_limit = 90 SECONDS
	max_goal_attempts = 20
	strict_casualties = TRUE //it knows of the hurt only by what it sees, as in a round
	var/mob/living/carbon/human/patient

/datum/bot_scenario/duty/bm2_ward/setup()
	duty_type = text2path("/datum/bot_duty/ward_round")

/datum/bot_scenario/duty/bm2_ward/post_spawn()
	patient = stand_in(first_marker("C"), "Pat Patient")
	patient.apply_damage(30, BRUTE, BODY_ZONE_CHEST)

/datum/bot_scenario/duty/bm2_ward/proc/patched_up()
	return patient.getBruteLoss() <= 10 && patient.getFireLoss() <= 10

/datum/bot_scenario/duty/bm2_ward/hurt_in_the_next_room
	name = "ward round: with nobody to treat, the doctor goes round the rooms, sees somebody hurt in one, and patches them up"
	desc = "A hurt crew member in a room the doctor can't see from where it's stood, and nobody calling for a doctor. It goes round its stops, sees them from the second, and bandages them: the one it had never seen is the one it treated."
	kit_backpack = list(/obj/item/stack/medical/bruise_pack)
	layout = list(
		"######################",
		"#B....#..............#",
		"#.....#.....N....C...#",
		"#....................#",
		"######################")

/datum/bot_scenario/duty/bm2_ward/hurt_in_the_next_room/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no ward round: the doctor stays where it is and the hurt crew member isn't seen"
		return BOT_GYM_FAIL
	if(!patched_up())
		return BOT_GYM_PENDING
	if(!bot_transcript_said("on my round"))
		fail_reason = "patched up without the round finding them"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/bm2_ward/hurt_in_the_next_room/on_timeout()
	fail_reason = ispath(duty_type) ? "never got to the hurt crew member in the next room" : "no ward round: the doctor stays where it is and the hurt crew member isn't seen"
	return BOT_GYM_FAIL

/// A look at where a round goes on the station's own map (not judged): three rounds' stops from Medbay, as areas.
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "where its stops are" 1
/datum/bot_scenario/duty/bm2_ward/stops_look
	name = "ward round: a look at where its stops are on the station's map (not judged)"
	desc = "A doctor stood in Medbay on the station's own map asks for its stops three times over. They're logged as the rooms they are: none its own, none in maintenance, and each one a room it can walk to."
	station_wide = TRUE
	time_limit = 60 SECONDS
	layout = list(
		"#####",
		"#B.C#",
		"#####")

/datum/bot_scenario/duty/bm2_ward/stops_look/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no ward round"
		return BOT_GYM_FAIL
	var/area/medbay = locate(/area/medical/medbay/central) in GLOB.sortedAreas
	if(!medbay)
		log_line("not applicable: this map has no Medbay")
		return BOT_GYM_PASS
	var/turf/start
	for(var/turf/open/floor/T in medbay)
		if(!is_blocked_turf(T, TRUE))
			start = T
			break
	if(!start)
		fail_reason = "no floor in Medbay"
		return BOT_GYM_FAIL
	bot.forceMove(start)
	give_job_id(list(ACCESS_MEDICAL, ACCESS_MORGUE, ACCESS_SURGERY, ACCESS_CHEMISTRY, ACCESS_MAINT_TUNNELS))
	brain.gym_run = null //a bot on the station, not in an arena
	var/list/seen = list()
	for(var/round in 1 to 3)
		var/list/stops = call(brain, "ward_round_stops")()
		var/list/names = list()
		for(var/turf/T as anything in stops)
			var/area/where = get_area(T)
			names += where.name
			if(istype(where, /area/medical) || istype(where, /area/maintenance))
				fail_reason = "a round through [where.name]"
		seen += "round [round]: [english_list(names)]"
	log_line(jointext(seen, "; "))
	brain.gym_run = src
	return fail_reason ? BOT_GYM_FAIL : BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// The Detective questions the people at the scene (job_extras.dm question_witnesses)
// ---------------------------------------------------------------------------------------------

/// The body's last-hit-by is nobody (a scan alone has nothing to go on); the one who saw it is stood by. K is the killer, who's moved off.
/datum/bot_scenario/duty/bm2_plain
	time_limit = 60 SECONDS
	max_goal_attempts = 10

/datum/bot_scenario/duty/bm2_plain/witness_names_killer
	name = "detective: it asks the man stood by the body who did it, and he saw it, so the killer's on the records"
	desc = "A body on the floor, nothing for a scan to go on, and a crew member beside it who saw the killing. The detective scans the body, asks him, and puts the killer he names down for murder: the killer stood well away in the room."
	duty_type = /datum/bot_duty/detective
	job = "Detective"
	layout = list(
		"###########",
		"#B...yN..K#",
		"###########")
	var/mob/living/carbon/human/body
	var/mob/living/carbon/human/witness
	var/mob/living/carbon/human/killer

/datum/bot_scenario/duty/bm2_plain/witness_names_killer/post_spawn()
	body = stand_in(first_marker("y"), "Dee Parted")
	body.mind_initialize()
	body.mind.assigned_role = "Assistant"
	killer = stand_in(first_marker("K"), "Kay Killer")
	killer.mind_initialize()
	killer.mind.assigned_role = "Assistant"
	witness = second_bot(first_marker("N"), "Wit Ness")
	witness.mind.assigned_role = "Assistant"
	witness.bot_brain.sociability = 0.9 //one who says what it saw
	body.death()
	witness.bot_brain.learn_fact(BOT_FACT_KILLED, killer, body, "the room", "murder")

/datum/bot_scenario/duty/bm2_plain/witness_names_killer/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_wanted/W = bot_get_wanted_entry(killer)
	if(W)
		if(!findtext(lowertext(W.details), "wit ness") && !findtext(lowertext(W.details), "told the detective"))
			fail_reason = "named the killer, but not off the witness: [W.details]"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(GLOB.bot_closed_cases[REF(body)] && brain.state == BOT_STATE_WANDER)
		fail_reason = "closed the case without naming the man the witness saw"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Every item bounty the game has, and the cheapest crate that would fill it (a measure, not judged)
/// tools/bot_gym/run_bot_gym.sh "every item bounty the game has" 1
/datum/bot_scenario/duty/bm2_jobs/bounty_pack_pairs
	name = "bounty: every item bounty the game has, and which a crate from the supply list would fill (not judged)"
	desc = "Walks the game's whole list of item bounties and asks bot_bounty_pack_for() of each, logging the pairs and how many of the bounties have one."
	job = "Cargo Technician"
	test_items = 0
	time_limit = 20 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/duty/bm2_jobs/bounty_pack_pairs/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no bounty duty"
		return BOT_GYM_FAIL
	var/total = 0
	var/filled = 0
	var/list/pairs = list()
	for(var/path in subtypesof(/datum/bounty/item))
		var/datum/bounty/item/B = new path
		if(!B.name || !length(B.wanted_types) || B.required_count > 6)
			qdel(B)
			continue
		total++
		var/list/pack = call("/proc/bot_bounty_pack_for")(B, B.required_count)
		if(pack)
			var/datum/supply_pack/P = pack[1]
			filled++
			pairs += "[B.name] x[B.required_count] ([B.reward]) <- [pack[2]] x [P.name] ([P.cost])"
		qdel(B)
	log_line("[total] item bounties of six or fewer, [filled] with a crate that'd fill them")
	for(var/line in pairs)
		log_line(line)
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A bounty the supply list can fill: the crate ordered, and taken out of when it's come in
// ---------------------------------------------------------------------------------------------

/// The crate it ordered for the bounty has come in and stands in the bay (K): it knows what's in it, opens it, and takes the toolboxes out
/// one at a time to the spot for them (Y), two of them wanted, six in the crate.
/datum/bot_scenario/duty/bm2_jobs/bounty_crate_in
	name = "bounty: the toolbox crate it ordered for the bounty has come in, and it takes the toolboxes out of it into the bay"
	desc = "A bounty for two toolboxes, a crate of six standing in the bay that the technician ordered for it (it was on the plan as ordered), and none loose anywhere. It opens the crate, takes a toolbox out and sets it down at the spot for them, and then the second."
	job = "Cargo Technician"
	test_bounty_type = /datum/bounty/item/assistant/toolbox
	test_items = 0
	time_limit = 150 SECONDS
	layout = list(
		"################",
		"#B....K........#",
		"#..............#",
		"#.Y............#",
		"################")
	var/obj/structure/closet/crate/crate

/datum/bot_scenario/duty/bm2_jobs/bounty_crate_in/setup()
	..()
	test_bounty.required_count = 2
	var/path = text2path("/datum/bot_bounty_plan")
	if(!path)
		return
	var/datum/plan = new path(test_bounty, call(test_bounty, "bot_roots")())
	var/datum/supply_pack/pack = SSshuttle.supply_packs[/datum/supply_pack/engineering/tools]
	plan.vars["order_pack"] = pack
	plan.vars["crates_needed"] = 1
	plan.vars["ordered"] = 1
	set_gvar("bot_bounty_plan", plan)
	crate = pack.generate(first_marker("K"))
	crate.close()

/datum/bot_scenario/duty/bm2_jobs/bounty_crate_in/proc/toolboxes_set()
	. = 0
	var/turf/bay = first_marker("Y")
	for(var/obj/item/storage/toolbox/T in range(2, bay))
		if(isturf(T.loc))
			.++

/datum/bot_scenario/duty/bm2_jobs/bounty_crate_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type) || !text2path("/datum/bot_bounty_plan"))
		fail_reason = "no bounty duty: the crate it ordered stays shut"
		return BOT_GYM_FAIL
	if(toolboxes_set() >= 2 && brain.state == BOT_STATE_WANDER && !brain.current_goal)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_jobs/bounty_crate_in/on_timeout()
	fail_reason = (ispath(duty_type) && text2path("/datum/bot_bounty_plan")) ? "[toolboxes_set()] of 2 toolboxes by the bay's spot" : "no bounty duty: the crate it ordered stays shut"
	return BOT_GYM_FAIL

/// At the real console: nothing about for the bounty and a crate that has what's wanted on the supply list, so it puts the order in.
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "puts the order in for the crate" 1
/datum/bot_scenario/duty/bm2_jobs/bounty_orders_crate
	name = "bounty: there's no toolbox about, so it puts the order in for the crate that has them"
	desc = "The bounty plan wants six toolboxes, with none known about and the Toolbox Crate on the supply list. The cargo technician goes to the supply console and orders the crate: it's on the shopping list and the plan says it's on order."
	job = "Cargo Technician"
	test_bounty_type = /datum/bounty/item/assistant/toolbox
	test_items = 0
	time_limit = 90 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/budget_before

/datum/bot_scenario/duty/bm2_jobs/bounty_orders_crate/setup()
	..()
	if(!SSshuttle.supply || !GLOB.areas_by_type[/area/quartermaster/storage])
		not_applicable = TRUE
		return
	SSshuttle.shoppinglist.Cut()
	var/path = text2path("/datum/bot_bounty_plan")
	if(!path)
		return
	// The real station has toolboxes lying about (the first run of this fetched six from where the map keeps them): what it looks for here
	// is a kind there aren't any of, so the crate's the only way
	var/datum/plan = new path(test_bounty, list(/obj/item/storage/toolbox/syndicate))
	plan.vars["order_pack"] = SSshuttle.supply_packs[/datum/supply_pack/engineering/tools]
	plan.vars["crates_needed"] = 1
	set_gvar("bot_bounty_plan", plan)

/datum/bot_scenario/duty/bm2_jobs/bounty_orders_crate/post_spawn()
	..()
	give_job_id(list(ACCESS_CARGO, ACCESS_MAILSORTING, ACCESS_MAINT_TUNNELS, ACCESS_QM))
	if(not_applicable || !text2path("/datum/bot_bounty_plan"))
		return
	// Where the supply console is, in the cargo office
	for(var/obj/machinery/computer/cargo/C in bot_instances_of(/obj/machinery/computer/cargo))
		if(C.requestonly || !istype(get_area(C), /area/quartermaster))
			continue
		for(var/turf/open/floor/T in range(2, C))
			if(!is_blocked_turf(T, TRUE))
				bot.forceMove(T)
				return

/datum/bot_scenario/duty/bm2_jobs/bounty_orders_crate/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(not_applicable)
		log_line("not applicable: this map has no supply console")
		return BOT_GYM_PASS
	if(!ispath(duty_type) || !text2path("/datum/bot_bounty_plan"))
		fail_reason = "no bounty duty: nobody orders the crate"
		return BOT_GYM_FAIL
	var/datum/plan = gvar("bot_bounty_plan")
	for(var/datum/supply_order/O in SSshuttle.shoppinglist)
		if(O.pack.type == /datum/supply_pack/engineering/tools && plan?.vars["ordered"] == 1)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_jobs/bounty_orders_crate/on_timeout()
	fail_reason = (ispath(duty_type) && text2path("/datum/bot_bounty_plan")) ? "the crate was never ordered ([length(SSshuttle.shoppinglist)] orders on the list)" : "no bounty duty: nobody orders the crate"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// The Clown and the Mime go where the crowd is (job_extras.dm entertain)
// ---------------------------------------------------------------------------------------------

/// Measured: Clown 5% at work and 80% between jobs, Mime 2% and 79%, over 18 shifts. E marks the stops a tour goes to in an arena.
/datum/bot_scenario/duty/bm2_plain/clown_tour
	name = "clown: nobody about, it goes to where the crowd is and puts the act on for them"
	desc = "The clown in one room with a horn in its bag, a crew member sat in another, out of sight. Where it stood there was never anybody to perform for. It goes to the other room (the tour's stop) and honks and tells a joke or two for them."
	duty_type = /datum/bot_duty/perform
	job = "Clown"
	kit_backpack = list(/obj/item/bikehorn)
	time_limit = 120 SECONDS
	layout = list(
		"######################",
		"#B....#..............#",
		"#.....#.....E....C...#",
		"#....................#",
		"######################")
	var/mob/living/carbon/human/audience

/datum/bot_scenario/duty/bm2_plain/clown_tour/setup()
	duty_type = text2path("/datum/bot_duty/entertain") || /datum/bot_duty/perform //before the tour there's only the act itself

/datum/bot_scenario/duty/bm2_plain/clown_tour/post_spawn()
	audience = stand_in(first_marker("C"), "Cory Crowd")

/datum/bot_scenario/duty/bm2_plain/clown_tour/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.shows_put_on && brain.state == BOT_STATE_WANDER)
		if(duty_type == /datum/bot_duty/perform)
			fail_reason = "performed, but only because the audience came to it"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_plain/clown_tour/on_timeout()
	fail_reason = "never put the act on: the only audience is in the next room"
	return BOT_GYM_FAIL

/datum/bot_scenario/duty/bm2_plain/mime_tour
	name = "mime: nobody about, it goes to where the crowd is and puts the act on for them"
	desc = "The mime in one room, a crew member in another, out of sight. It goes to the other room and mimes an invisible wall or two for them."
	job = "Mime"
	layout = list(
		"######################",
		"#B....#..............#",
		"#.....#.....E....C...#",
		"#....................#",
		"######################")
	duty_type = /datum/bot_duty/perform
	time_limit = 120 SECONDS
	var/mob/living/carbon/human/audience

/datum/bot_scenario/duty/bm2_plain/mime_tour/setup()
	duty_type = text2path("/datum/bot_duty/entertain") || /datum/bot_duty/perform

/datum/bot_scenario/duty/bm2_plain/mime_tour/post_spawn()
	bot.mind.miming = TRUE
	audience = stand_in(first_marker("C"), "Cory Crowd")

/datum/bot_scenario/duty/bm2_plain/mime_tour/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.shows_put_on && brain.state == BOT_STATE_WANDER)
		if(duty_type == /datum/bot_duty/perform)
			fail_reason = "performed, but only because the audience came to it"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_plain/mime_tour/on_timeout()
	fail_reason = "never put the act on: the only audience is in the next room"
	return BOT_GYM_FAIL

/// A look at where a tour goes on the station's own map (not judged): ten tours' first stops from the bar, as areas.
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "where its tours go" 1
/datum/bot_scenario/duty/bm2_plain/tour_look
	name = "clown: a look at where its tours go on the station's map (not judged)"
	desc = "A clown stood in the bar on the station's own map asks for its tour's stop ten times over; the areas are logged."
	station_wide = TRUE
	job = "Clown"
	time_limit = 60 SECONDS
	layout = list(
		"#####",
		"#B.C#",
		"#####")

/datum/bot_scenario/duty/bm2_plain/tour_look/setup()
	duty_type = text2path("/datum/bot_duty/entertain")

/datum/bot_scenario/duty/bm2_plain/tour_look/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no tours"
		return BOT_GYM_FAIL
	var/area/bar
	for(var/area_name in GLOB.teleportlocs)
		if(findtext(area_name, "Bar"))
			bar = GLOB.teleportlocs[area_name]
			break
	if(!bar)
		log_line("not applicable: this map has no bar")
		return BOT_GYM_PASS
	var/turf/start
	for(var/turf/open/floor/T in bar)
		if(!is_blocked_turf(T, TRUE))
			start = T
			break
	if(!start)
		fail_reason = "no floor in the bar"
		return BOT_GYM_FAIL
	bot.forceMove(start)
	give_job_id(list(ACCESS_THEATRE, ACCESS_BAR, ACCESS_MAINT_TUNNELS))
	brain.gym_run = null //a bot on the station, not in an arena
	var/list/seen = list()
	for(var/n in 1 to 10)
		var/list/stops = call(brain, "entertain_stops")()
		for(var/turf/T as anything in stops)
			var/area/where = get_area(T)
			seen[where.name] = (seen[where.name] || 0) + 1
	brain.gym_run = src
	var/list/parts = list()
	for(var/name in seen)
		parts += "[name] x[seen[name]]"
	log_line("ten tours: [english_list(parts)]")
	return BOT_GYM_PASS

/// Somebody stood about in a room on the round, not hurt: a doctor with an analyzer runs it over them on the way, and says they're fine.
/datum/bot_scenario/duty/bm2_ward/checkup
	name = "ward round: a doctor on its round runs the analyzer over somebody stood about, who's fine"
	desc = "A crew member in good health stood at the stop, and a health analyzer in the doctor's bag. On its round it goes up to them, scans them, and says all's well: it doesn't treat anybody, since nobody's hurt."
	kit_backpack = list(/obj/item/healthanalyzer)
	time_limit = 90 SECONDS
	layout = list(
		"######################",
		"#B....#..............#",
		"#.....#.....N..C.....#",
		"#....................#",
		"######################")

/datum/bot_scenario/duty/bm2_ward/checkup/post_spawn()
	patient = stand_in(first_marker("C"), "Fay Fine") //not hurt
	if("ward_checkup_odds" in brain.vars)
		brain.vars["ward_checkup_odds"] = 100 //the check-up itself is what this tests, not the dice

/datum/bot_scenario/duty/bm2_ward/checkup/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no ward round"
		return BOT_GYM_FAIL
	if(bot_transcript_said("ran the analyzer over"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_ward/checkup/on_timeout()
	fail_reason = ispath(duty_type) ? "never scanned the crew member at its stop" : "no ward round"
	return BOT_GYM_FAIL

/// What the scanner found is printed and left on the desk, the way the case's call-in is (job_extras.dm forensic_report): the paper's on the table.
/datum/bot_scenario/duty/bm2_plain/report_on_desk
	name = "detective: it prints the scanner's report after a case and leaves it on the desk in Security"
	desc = "A body on the floor, a table beyond it standing for the desk in Security, a forensic scanner in the detective's bag. It scans the body, asks round, calls it in, and then prints the scanner's log as a report and leaves the paper on the table."
	duty_type = /datum/bot_duty/detective
	job = "Detective"
	kit_backpack = list(/obj/item/detective_scanner)
	time_limit = 90 SECONDS
	layout = list(
		"#############",
		"#B....y...tt#",
		"#############")
	var/mob/living/carbon/human/body

/datum/bot_scenario/duty/bm2_plain/report_on_desk/post_spawn()
	body = stand_in(first_marker("y"), "Dee Parted")
	body.mind_initialize()
	body.mind.assigned_role = "Assistant"
	body.death()

/datum/bot_scenario/duty/bm2_plain/report_on_desk/proc/report_on_table()
	for(var/turf/T in markers["t"])
		for(var/obj/item/paper/P in T)
			if(findtext(P.name, "Forensic Record"))
				return TRUE
	return FALSE

/datum/bot_scenario/duty/bm2_plain/report_on_desk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(report_on_table())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_plain/report_on_desk/on_timeout()
	fail_reason = GLOB.bot_closed_cases[REF(body)] ? "closed the case and never left a report on the desk" : "never worked the case"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// The Lawyer and Security (job_extras.dm bot_lawyer_plea)
// ---------------------------------------------------------------------------------------------

/// A cell as the brig scenarios build one: a windoor opening south into it, a locker inside, the timer outside (scenarios_fixes1112.dm). The
/// Lawyer's in the room above with the Warden; the client's in the cell on a running timer.
/datum/bot_scenario/duty/bm2_plain/lawyer_answered
	name = "lawyer: it sees its client in the cell, pleads with the Warden on the radio, and the Warden answers"
	desc = "A prisoner in a cell on a running timer, a Warden in the brig office, and the Lawyer. It goes to the cell, says its piece to the Warden over the radio, and the Warden answers it a few seconds later: a reply, not a release: the timer's untouched."
	duty_type = /datum/bot_duty/lawyer
	job = "Lawyer"
	time_limit = 90 SECONDS
	layout = list(
		"#########",
		"#...Bi.a#",
		"####d####",
		"###.C.###",
		"###..l###",
		"#########")
	var/mob/living/carbon/human/prisoner
	var/mob/living/carbon/human/warden
	var/obj/machinery/door_timer/timer
	var/timer_before

/datum/bot_scenario/duty/bm2_plain/lawyer_answered/setup()
	var/id = "gymcell[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new(first_marker("d"))
	door.dir = SOUTH
	door.id = id
	place("d", door)
	var/obj/structure/closet/secure_closet/brig/locker = new(first_marker("l"))
	locker.id = id
	place("l", locker)
	timer = new(first_marker("i"))
	timer.id = id
	timer.targets = list(door, locker)
	timer.stat &= ~BROKEN
	place("i", timer)

/datum/bot_scenario/duty/bm2_plain/lawyer_answered/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG, ACCESS_COURT))
	prisoner = stand_in(first_marker("C"), "Pat Prisoner")
	prisoner.mind_initialize()
	prisoner.mind.assigned_role = "Assistant"
	warden = second_bot(first_marker("a"), "Wade Warden")
	warden.mind.assigned_role = "Warden"
	if(warden.bot_brain)
		warden.bot_brain.register_security()
	timer.set_timer(10 MINUTES)
	timer.timer_start()
	timer_before = timer.timer_duration

/datum/bot_scenario/duty/bm2_plain/lawyer_answered/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(timer.timer_duration != timer_before || !timer.timing)
		fail_reason = "the cell's timer was touched"
		return BOT_GYM_FAIL
	if(bot_transcript_said("answered the Lawyer about"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_plain/lawyer_answered/on_timeout()
	fail_reason = bot_transcript_said("seeing") ? "the Lawyer made its plea and the Warden never answered" : "the Lawyer never went to see its client"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A bounty only a department has the thing for: Cargo asks it, and it's brought round (job_extras.dm bounty_help)
// ---------------------------------------------------------------------------------------------

/// Measured: of about nineteen item bounties on a Hippie Station board, none could be filled from what a technician knows of lying about, in six
/// boards. The board asks for slime extracts, dishes, flowers and ore workings: things a department has.
/datum/bot_scenario/duty/bm2_jobs/bounty_asks_dept
	name = "bounty: nothing it knows of for a slime extract bounty, so Cargo asks Science, and the scientist who has one brings it to the desk"
	desc = "A bounty for a green slime extract. The technician can't see one anywhere; a scientist two rooms off has one and knows it. The technician reads the board, asks Science for it on the radio, and waits; the scientist, with a minute to spare, picks it up and puts it on Cargo's desk by the bay."
	job = "Cargo Technician"
	test_bounty_type = /datum/bounty/item/slime/green
	test_items = 0
	time_limit = 150 SECONDS
	layout = list(
		"####################",
		"#B....C...#........#",
		"#.........#........#",
		"#....Y..t.....H..e.#",
		"####################")
	var/mob/living/carbon/human/scientist
	var/obj/item/slime_extract/green/extract

/datum/bot_scenario/duty/bm2_jobs/bounty_asks_dept/post_spawn()
	..()
	// Laid out after the bot came, so it isn't "mapped": common knowledge to nobody, the scientist's alone
	extract = new(first_marker("e"))
	scientist = second_bot(first_marker("H"), "Sci Entist")
	scientist.mind.assigned_role = "Scientist"
	if(scientist.bot_brain)
		scientist.bot_brain.note_seen(extract, get_turf(extract))

/datum/bot_scenario/duty/bm2_jobs/bounty_asks_dept/proc/extract_at_desk()
	var/turf/desk = first_marker("Y")
	return !QDELETED(extract) && get_dist(extract, desk) <= 2 && isturf(extract.loc)

/datum/bot_scenario/duty/bm2_jobs/bounty_asks_dept/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type) || !text2path("/datum/bot_duty/bounty_help"))
		fail_reason = "no bounty duty for a department to answer"
		return BOT_GYM_FAIL
	// The scientist's own idle moment: the duty asks it as it would between jobs
	if(scientist?.bot_brain && !scientist.bot_brain.current_goal && scientist.bot_brain.state == BOT_STATE_WANDER)
		var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/bounty_help"))
		D?.try_start(scientist.bot_brain)
	if(extract_at_desk() && !(scientist.bot_brain.current_goal))
		if(!bot_transcript_said("has something for Cargo's bounty"))
			fail_reason = "the extract's at the desk, but not brought by the scientist"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_jobs/bounty_asks_dept/on_timeout()
	if(!ispath(duty_type) || !text2path("/datum/bot_duty/bounty_help"))
		fail_reason = "no bounty duty for a department to answer"
	else
		fail_reason = bot_transcript_said("picked the bounty") ? "Cargo asked, and the extract never got to the desk" : "Cargo never picked the bounty to ask Science for it"
	return BOT_GYM_FAIL

/// Somebody hurt in Medbay and nobody seeing to them: a doctor out on a round knows it and comes back, and knows when there isn't (the step that
/// asks is in job_extras.dm: this asks what it asks). On the station's own Medbay.
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "hurt in Medbay" 1
/datum/bot_scenario/duty/bm2_ward/medbay_call_back
	name = "ward round: somebody hurt lying in Medbay, a doctor out on its round knows to come back for them"
	desc = "A crew member with 40 brute lying in the station's Medbay and no doctor with them. The doctor's round asks whether Medbay wants a doctor: yes; and with them healed, no."
	station_wide = TRUE
	time_limit = 30 SECONDS
	layout = list(
		"#####",
		"#B.C#",
		"#####")

/datum/bot_scenario/duty/bm2_ward/medbay_call_back/post_spawn()
	return //the patient's in Medbay, made in check()

/datum/bot_scenario/duty/bm2_ward/medbay_call_back/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type) || !hascall(brain, "medbay_wants_a_doctor"))
		fail_reason = "no ward round: nothing asks whether Medbay wants a doctor"
		return BOT_GYM_FAIL
	var/area/medbay = locate(/area/medical/medbay/central) in GLOB.sortedAreas
	if(!medbay)
		log_line("not applicable: this map has no Medbay")
		return BOT_GYM_PASS
	var/turf/spot
	for(var/turf/open/floor/T in medbay)
		if(!is_blocked_turf(T, TRUE))
			spot = T
			break
	if(!spot)
		fail_reason = "no floor in Medbay"
		return BOT_GYM_FAIL
	patient = stand_in(spot, "Pat Medbay")
	patient.apply_damage(40, BRUTE, BODY_ZONE_CHEST)
	bot.forceMove(get_step(spot, pick(GLOB.cardinals))) //out on its round, on the station's level
	var/datum/bot_scenario/was = brain.gym_run
	brain.gym_run = null //a bot on the station, not in an arena
	var/before = call(brain, "medbay_wants_a_doctor")()
	patient.revive(full_heal = TRUE, admin_revive = TRUE)
	var/after = call(brain, "medbay_wants_a_doctor")()
	brain.gym_run = was
	if(!before)
		fail_reason = "somebody with 40 brute lying in Medbay and the round doesn't think it needs a doctor"
		return BOT_GYM_FAIL
	if(after)
		fail_reason = "the round wants a doctor in Medbay with nobody hurt there"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Somebody beaten up and the attacker on the records for assault, nobody dead: the detective goes to the one who was hurt, takes their
/// statement and runs the scanner over them, says it matches the file, and leaves the report on the desk.
/datum/bot_scenario/duty/bm2_plain/assault_statement
	name = "detective: an assault on the records and nobody dead, so it takes the victim's statement, scans them and leaves the report"
	desc = "A man beaten up in the next room, the one who did it on the wanted list for assault. The detective walks over, asks what happened, runs the scanner over him, says on the radio that his account matches the file, and leaves the forensic report on the table by the door."
	duty_type = /datum/bot_duty/detective
	job = "Detective"
	kit_backpack = list(/obj/item/detective_scanner)
	time_limit = 120 SECONDS
	layout = list(
		"#################",
		"#B..tt#.........#",
		"#.....#...Q..A..#",
		"#...............#",
		"#################")
	var/mob/living/carbon/human/victim
	var/mob/living/carbon/human/attacker

/datum/bot_scenario/duty/bm2_plain/assault_statement/post_spawn()
	victim = second_bot(first_marker("Q"), "Vic Tim")
	victim.mind.assigned_role = "Assistant"
	attacker = stand_in(first_marker("A"), "Al Attacker")
	attacker.mind_initialize()
	attacker.mind.assigned_role = "Assistant"
	victim.apply_damage(25, BRUTE, BODY_ZONE_CHEST)
	victim.bot_brain.learn_fact(BOT_FACT_ATTACKED, attacker, victim, "the room", "assault")
	brain.file_crime(attacker, "Assault", "Al Attacker beat Vic Tim up.", BOT_CRIME_MINOR, victim)

/datum/bot_scenario/duty/bm2_plain/assault_statement/proc/report_on_table()
	for(var/turf/T in markers["t"])
		for(var/obj/item/paper/P in T)
			if(findtext(P.name, "Forensic Record"))
				return TRUE
	return FALSE

/datum/bot_scenario/duty/bm2_plain/assault_statement/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(report_on_table())
		if(!bot_transcript_said("printed"))
			fail_reason = "a report on the table, but not from this case"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_plain/assault_statement/on_timeout()
	fail_reason = "never took up the assault: no statement, no report on the table"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Cargo orders what the station's short of (job_extras.dm staple_need())
// ---------------------------------------------------------------------------------------------

/// With nothing asked for, Cargo chose one of seven staples at random. The silo with nothing in it is short of both metal and glass: those two
/// crates are now about twice as likely as all the rest together would've been (8 of 13 against 2 of 7 before).
/datum/bot_scenario/cargo_staples
	name = "cargo: the silo's empty of metal and glass, so most of what it orders with nothing asked for is metal and glass"
	desc = "A technician with a budget it can spend and nothing asked for, choosing three hundred times what to put in for. Metal and glass are what the lathes run on and the silo's got none of either: over half the crates it picks are those, where a pick at random would give two in seven."
	job = "Cargo Technician"
	station_wide = TRUE //the Cargo budget is the station's
	time_limit = 30 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/budget_before

/datum/bot_scenario/cargo_staples/make_goal()
	return null //it chooses, in check()

/datum/bot_scenario/cargo_staples/setup()
	var/datum/bank_account/budget = SSeconomy.get_dep_account(ACCOUNT_CAR)
	budget_before = budget?.account_balance
	budget?.adjust_money(100000 - budget.account_balance) //plenty: every staple's one it can afford

/datum/bot_scenario/cargo_staples/release_run()
	var/datum/bank_account/budget = SSeconomy.get_dep_account(ACCOUNT_CAR)
	if(budget && !isnull(budget_before))
		budget.adjust_money(budget_before - budget.account_balance)
	. = ..()

/datum/bot_scenario/cargo_staples/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	GLOB.bot_cargo_saving_for = null
	var/metal_or_glass = 0
	var/picked = 0
	// What was ordered lately (goals/cargo.dm) set aside for the picks, all in this tick: a pack ordered a few minutes ago isn't picked again
	var/list/ordered_at = GLOB.vars["bot_cargo_pack_ordered_at"]
	var/list/ordered_before = islist(ordered_at) ? ordered_at.Copy() : null
	ordered_at?.Cut()
	for(var/i in 1 to 300)
		var/datum/supply_pack/P = brain.pick_supply_pack()
		if(!P)
			continue
		picked++
		if(istype(P, /datum/supply_pack/materials/metal50) || istype(P, /datum/supply_pack/materials/glass50))
			metal_or_glass++
	if(ordered_before)
		ordered_at.Cut()
		ordered_at += ordered_before
	if(picked < 250)
		fail_reason = "only picked [picked] of 300 times: the budget didn't cover it"
		return BOT_GYM_FAIL
	var/share = metal_or_glass / picked
	log_line("metal or glass in [round(share * 100)]% of [picked] picks")
	if(share < 0.5)
		fail_reason = "metal or glass in only [round(share * 100)]% of [picked] picks, with the silo out of both"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Two doctors on shift: one goes round with a kit and one stays in Medbay with the sleepers (it was both of them, and nobody home when a
/// patient was brought in).
/datum/bot_scenario/duty/bm2_plain/doctors_split
	name = "ward round: of two doctors on shift one goes round the station and the other stays in Medbay"
	desc = "Two doctors, the first the scenario's own bot and the other beside it. Each is asked whether it goes round with the kit: one does, and the other doesn't."
	job = "Medical Doctor"
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B.D..#",
		"#######")
	var/mob/living/carbon/human/other

/datum/bot_scenario/duty/bm2_plain/doctors_split/post_spawn()
	other = second_bot(first_marker("D"), "Dee Doctor")
	other.mind.assigned_role = "Medical Doctor"

/datum/bot_scenario/duty/bm2_plain/doctors_split/issue_goal()
	return //nothing to do: it's asked in check()

/datum/bot_scenario/duty/bm2_plain/doctors_split/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hascall(brain, "rovers_with_the_kit"))
		fail_reason = "every doctor goes round: nothing keeps one in Medbay"
		return BOT_GYM_FAIL
	var/mine = call(brain, "rovers_with_the_kit")()
	var/theirs = call(other.bot_brain, "rovers_with_the_kit")()
	if(!mine == !theirs)
		fail_reason = "[mine ? "both" : "neither"] of the two doctors goes round the station"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Security: a patrol of the halls (job_extras.dm patrol)
// ---------------------------------------------------------------------------------------------

/// Measured: Security Officers 20% at work and 67% between jobs, 22 of them over 18 shifts. N marks the stops of a patrol in an arena.
/datum/bot_scenario/duty/bm2_plain/officer_patrol
	name = "security: in a quiet shift an officer goes on a patrol and stops at each of its rooms"
	desc = "An officer with nothing to do and three rooms to look in a good way off from each other. It sets off on a patrol and stops at all three, one after another."
	job = "Security Officer"
	time_limit = 120 SECONDS
	layout = list(
		"##############################",
		"#B....#.........#............#",
		"#.....#....N....#.....N......#",
		"#.....................#......#",
		"#.N...#.........#............#",
		"##############################")
	var/list/reached = list()

/datum/bot_scenario/duty/bm2_plain/officer_patrol/setup()
	duty_type = text2path("/datum/bot_duty/patrol")

/datum/bot_scenario/duty/bm2_plain/officer_patrol/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no patrol: the officer stays where it is"
		return BOT_GYM_FAIL
	// Whose it is: the scenario asks the duty directly, so a job it isn't for would walk it all the same
	var/datum/bot_duty/patrol_duty = bot_duty_of(duty_type)
	if(!patrol_duty.applies_to(brain))
		fail_reason = "the patrol isn't a [job]'s: it went on one because the scenario asked it"
		return BOT_GYM_FAIL
	for(var/turf/T in markers["N"])
		if(get_dist(bot, T) <= 1)
			reached |= T
	if(length(reached) >= length(markers["N"]))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_plain/officer_patrol/on_timeout()
	fail_reason = ispath(duty_type) ? "stopped at [length(reached)] of [length(markers["N"])] places on its patrol" : "no patrol: the officer stays where it is"
	return BOT_GYM_FAIL

/// The detective goes on one too
/datum/bot_scenario/duty/bm2_plain/officer_patrol/detective
	name = "security: in a quiet shift a detective goes on a patrol and stops at each of its rooms"
	desc = "The same three rooms and a detective with nothing to work on: it goes on a patrol as an officer does."
	job = "Detective"

/// The control: at red alert an officer doesn't go for a stroll.
/datum/bot_scenario/duty/bm2_plain/officer_patrol/red_alert
	name = "security: with the crew dying an officer doesn't go on patrol"
	desc = "The same officer and rooms in a shift where the station's in trouble (the scenario says so). It stays where the work is: no patrol."
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/bm2_plain/officer_patrol/red_alert/setup()
	..()
	GLOB.bot_trouble_drill |= src

/datum/bot_scenario/duty/bm2_plain/officer_patrol/red_alert/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no patrol duty to hold back"
		return BOT_GYM_FAIL
	if(length(reached) || bot_transcript_said("going on patrol"))
		fail_reason = "went on patrol with the station in trouble"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_plain/officer_patrol/red_alert/on_timeout()
	return ispath(duty_type) ? BOT_GYM_PASS : ..()

/// The whole round on the station's own map: a doctor out of Medbay on the real doors and air, three rooms of the station, a stop at each. The
/// round's own stops are looked at in "where its stops are"; this walks them. A bot on the station is not in its arena: the scenario takes
/// it out of the gym's run for the walk (and puts it back).
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "walks its whole round on the station" 1
/datum/bot_scenario/duty/bm2_ward/walks_it_for_real
	name = "ward round: a doctor walks its whole round on the station's own map, three rooms, a stop at each"
	desc = "A doctor stood in Medbay on the station's own map with a medical ID, nobody hurt anywhere. It sets off on its round: three rooms of the station, each a clear spot it can walk to through the doors its ID opens, and it gets to all three."
	station_wide = TRUE
	time_limit = 300 SECONDS
	layout = list(
		"#####",
		"#B.C#",
		"#####")
	var/list/stops
	var/list/reached = list()
	var/started = FALSE
	var/not_applicable
	/// What it's started from: the place on the map it stands, the proc that picks its stops, its ID's access
	var/quiet_shift = FALSE
	var/area_type = /area/medical/medbay/central
	var/stops_proc = "ward_round_stops"
	var/list/ids = list(ACCESS_MEDICAL, ACCESS_MORGUE, ACCESS_SURGERY, ACCESS_CHEMISTRY, ACCESS_MAINT_TUNNELS)

/datum/bot_scenario/duty/bm2_ward/walks_it_for_real/post_spawn()
	return

/datum/bot_scenario/duty/bm2_ward/walks_it_for_real/issue_goal()
	return //started in check()

/datum/bot_scenario/duty/bm2_ward/walks_it_for_real/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ispath(duty_type))
		fail_reason = "no ward round"
		return BOT_GYM_FAIL
	if(not_applicable)
		return BOT_GYM_PASS
	if(!started)
		if(world.time < start_time + 20 SECONDS)
			return BOT_GYM_PENDING //the grid's still coming up for the first few seconds of the boot: the doors want power to open
		var/area/home = locate(area_type) in GLOB.sortedAreas
		if(!home)
			not_applicable = TRUE
			log_line("not applicable: this map has no [area_type]")
			return BOT_GYM_PASS
		var/turf/start
		for(var/turf/open/floor/T in home)
			if(!is_blocked_turf(T, TRUE))
				start = T
				break
		bot.forceMove(start)
		give_job_id(ids)
		brain.gym_run = null //a bot on the station, not in an arena
		if(quiet_shift)
			// The station a few seconds into its first round reads as in trouble (the grid's still coming up): this is about the walk, in a quiet shift
			GLOB.bot_trouble_found = FALSE
			GLOB.bot_trouble_looked_at = world.time + 30 SECONDS
		stops = call(brain, stops_proc)()
		log_line("stops: [length(stops)]")
		var/datum/bot_duty/D = bot_duty_of(duty_type)
		started = TRUE
		if(!length(stops) || !D.try_start(brain))
			var/trouble = brain.station_in_trouble()
			brain.gym_run = src
			fail_reason = "no round to set off on ([length(stops)] stops; station in trouble: [trouble ? "yes" : "no"], state [brain.state], health [bot.health])"
			return BOT_GYM_FAIL
		// the round it started picked its own stops: take those
		var/datum/bot_goal/G = brain.current_goal
		stops = ("stops" in G?.vars) ? G.vars["stops"] : list(G?.target)
		return BOT_GYM_PENDING
	for(var/turf/T as anything in stops)
		if(get_dist(bot, T) <= 1)
			reached |= T
	if(length(reached) >= length(stops) && length(stops))
		brain.gym_run = src
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/bm2_ward/walks_it_for_real/on_timeout()
	if(brain)
		brain.gym_run = src
	fail_reason = "reached [length(reached)] of [length(stops)] stops on its round in [time_limit / 10]s"
	return BOT_GYM_FAIL

/// The same on the station for an officer's patrol: its stops are the halls and common rooms, and it walks all three.
/datum/bot_scenario/duty/bm2_ward/walks_it_for_real/patrol
	name = "security: an officer walks its whole patrol on the station's own map, three rooms, a stop at each"
	desc = "An officer stood in the Brig on the station's own map with a security ID, in a quiet shift. It sets off on its patrol and gets to all three of its stops through the doors its ID opens."
	job = "Security Officer"
	quiet_shift = TRUE
	area_type = /area/security/main
	stops_proc = "patrol_stops"
	ids = list(ACCESS_SECURITY, ACCESS_BRIG, ACCESS_COURT, ACCESS_MAINT_TUNNELS)

/datum/bot_scenario/duty/bm2_ward/walks_it_for_real/patrol/setup()
	duty_type = text2path("/datum/bot_duty/patrol")

/// And a clown's tour: the one place it picks, and a wait there for an audience.
/datum/bot_scenario/duty/bm2_ward/walks_it_for_real/tour
	name = "clown: a clown walks its tour to the place it picks on the station's own map"
	desc = "A clown stood in the dormitories on the station's own map with a horn in its bag. It sets off to the place it picks for its tour, through the real doors, and gets there."
	job = "Clown"
	area_type = /area/crew_quarters/dorms
	stops_proc = "entertain_stops"
	kit_backpack = list(/obj/item/bikehorn)
	ids = list(ACCESS_THEATRE, ACCESS_MAINT_TUNNELS)

/datum/bot_scenario/duty/bm2_ward/walks_it_for_real/tour/setup()
	duty_type = text2path("/datum/bot_duty/entertain")

/// How long the station reads as "in trouble" at the start of a round (a look, not judged): patrols and tours wait while it does.
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "how long the station reads as in trouble" 1
/datum/bot_scenario/duty/bm2_plain/trouble_at_the_start
	name = "patrol: how long the station reads as in trouble from the start of the round (a look, not judged)"
	desc = "Samples bot_station_in_trouble() every five seconds for three minutes of a round's start on the station's own map, and says how many of them were yes, and which of the four causes."
	station_wide = TRUE
	job = "Security Officer"
	time_limit = 190 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/samples = 0
	var/yes = 0
	var/last_at = 0
	var/list/why = list()

/datum/bot_scenario/duty/bm2_plain/trouble_at_the_start/issue_goal()
	return

/datum/bot_scenario/duty/bm2_plain/trouble_at_the_start/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < last_at + 5 SECONDS)
		return BOT_GYM_PENDING
	last_at = world.time
	GLOB.bot_trouble_looked_at = -INFINITY //not the five-second cache
	samples++
	if(bot_station_in_trouble())
		yes++
		var/list/causes = list()
		if(bot_crew_dying_lately())
			causes += "crew dying"
		if(GLOB.security_level >= SEC_LEVEL_RED)
			causes += "red alert"
		if(bot_power_failing())
			causes += "power"
		if(bot_crystal_failing())
			causes += "crystal"
		why[jointext(causes, "+")]++
	if(world.time - start_time > 175 SECONDS)
		log_line("[yes] of [samples] samples in trouble: [json_encode(why)]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// A duty is asked directly in a duty scenario, whoever the bot is: so the job names in a duty's list are only checked here, against the
/// game's own list of jobs.
/datum/bot_scenario/duty/bm2_plain/job_names
	name = "jobs: every job a new duty is for is a job the game has"
	desc = "The Cargo, ward, tour, patrol and bounty-help duties' lists of jobs, each name looked up in the job list."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/duty/bm2_plain/job_names/issue_goal()
	return

/datum/bot_scenario/duty/bm2_plain/job_names/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/bad = list()
	var/checked = 0
	for(var/path_text in list("/datum/bot_duty/bounty_work", "/datum/bot_duty/bounty_help", "/datum/bot_duty/ward_round", "/datum/bot_duty/entertain", "/datum/bot_duty/patrol"))
		var/path = text2path(path_text)
		if(!path)
			bad += "[path_text] (no such duty)"
			continue
		var/datum/bot_duty/D = bot_duty_of(path)
		for(var/title in D.jobs)
			checked++
			if(!SSjob.GetJob(title))
				bad += "[title] ([path_text])"
	if(length(bad))
		fail_reason = "not jobs the game has: [english_list(bad)]"
		return BOT_GYM_FAIL
	log_line("[checked] job names looked up")
	return BOT_GYM_PASS

/// Three hundred picks with nothing asked for, all in this tick, what was ordered lately and what's asked for set aside and a budget that
/// covers every staple: list(picks of anything, picks of pack_type). All set here and put back: the scenarios on a server share them (a
/// cook's ask in the arena beside took all 300 picks; the first of two of these done put the budget back under the other).
/datum/bot_scenario/cargo_staples/proc/picks_of(pack_type)
	GLOB.bot_cargo_saving_for = null
	var/datum/bank_account/budget = SSeconomy.get_dep_account(ACCOUNT_CAR)
	var/balance_was = budget?.account_balance
	budget?.adjust_money(100000 - budget.account_balance)
	var/list/asks_before = GLOB.bot_cargo_requests.Copy()
	GLOB.bot_cargo_requests.Cut()
	var/list/ordered_at = GLOB.vars["bot_cargo_pack_ordered_at"]
	var/list/ordered_before = islist(ordered_at) ? ordered_at.Copy() : null
	ordered_at?.Cut()
	var/picked = 0
	var/of_it = 0
	var/list/tally = list()
	for(var/i in 1 to 300)
		var/datum/supply_pack/P = brain.pick_supply_pack()
		if(!P)
			continue
		picked++
		tally["[P.name]"] = (tally["[P.name]"] || 0) + 1
		if(istype(P, pack_type))
			of_it++
	var/list/said = list()
	for(var/name in tally)
		said += "[name] [tally[name]]"
	log_line("picks: [jointext(said, ", ")]")
	if(ordered_before)
		ordered_at.Cut()
		ordered_at += ordered_before
	budget?.adjust_money(balance_was - budget.account_balance)
	GLOB.bot_cargo_requests += asks_before
	return list(picked, of_it)

/// Medical's crate (2000 credits, the dearest staple) only once Medbay's NanoMed runs low (goals/job_extras.dm staple_need()). Letters: Y a NanoMed.
/datum/bot_scenario/cargo_staples/medbay_stocked
	name = "cargo: with Medbay's NanoMed stocked, the medical supplies crate isn't bought unasked"
	desc = "Bot Shift night24b crew 100: Cargo bought a 2000-credit medical supplies crate unasked at the start of the shift with Medbay's NanoMed full, then two crates of glass people asked for, and couldn't afford the silver Science asked for. A full NanoMed by the technician: choosing three hundred times what to put in for with nothing asked for, it never picks the medical crate."
	layout = list(
		"#####",
		"#BY.#",
		"#####")

/datum/bot_scenario/cargo_staples/medbay_stocked/setup()
	..()
	place("Y", new /obj/machinery/vending/medical(first_marker("Y")))

/datum/bot_scenario/cargo_staples/medbay_stocked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/counts = picks_of(/datum/supply_pack/medical/supplies)
	log_line("the medical crate in [counts[2]] of [counts[1]] picks")
	if(counts[1] < 250)
		fail_reason = "only picked [counts[1]] of 300 times"
		return BOT_GYM_FAIL
	if(counts[2])
		fail_reason = "picked the medical crate [counts[2]] times of [counts[1]], with Medbay's NanoMed full"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/cargo_staples/medbay_stocked/low
	name = "cargo: with Medbay's NanoMed out of bandages and ointment, the medical supplies crate is one it buys unasked"
	desc = "The same, the NanoMed's bandages, ointment and the like sold out: the medical crate comes up among the picks."

/datum/bot_scenario/cargo_staples/medbay_stocked/low/setup()
	..()
	var/obj/machinery/vending/medical/V = first_placed("Y")
	for(var/datum/data/vending_product/R in V.product_records)
		if(ispath(R.product_path, /obj/item/stack/medical))
			R.amount = 0

/datum/bot_scenario/cargo_staples/medbay_stocked/low/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/counts = picks_of(/datum/supply_pack/medical/supplies)
	log_line("the medical crate in [counts[2]] of [counts[1]] picks")
	if(!counts[2])
		fail_reason = "never picked the medical crate in [counts[1]] picks, with Medbay's NanoMed out"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
