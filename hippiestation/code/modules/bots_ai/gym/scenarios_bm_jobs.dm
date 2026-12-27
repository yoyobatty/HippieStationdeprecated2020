// Bot gym scenarios from the 2026-11-21 bot audit, jobs area.

// ---------------------------------------------------------------------------------------------
// A Bot Shift look at the supply shuttle's air: a note in the timeline each time its docking, its doors or its pressure band changes.
// Batch play1114b (Hippie Station, 4 of 6 shifts): the third arrival was airless and the cargo technician left the crates aboard (the
// silver for Science's lathe never came round: "cargo: a crate asked for at Science's console brought round" 5 of 12).
// ---------------------------------------------------------------------------------------------

/datum/bot_shift_check/supply_air
	name = "cargo: the supply shuttle's air through its trips (a look, not judged)"
	jobs = list("Cargo Technician", "Quartermaster")
	deadline = 600 MINUTES //never late: observation only
	var/last_key

/// list(what to say, a key that changes when something worth a line does)
/datum/bot_shift_check/supply_air/proc/look()
	var/obj/docking_port/mobile/supply/S = SSshuttle.supply
	if(!S?.shuttle_areas)
		return list("no supply shuttle", "none")
	var/docked = S.getDockedId() || (S.mode == SHUTTLE_IDLE ? "nowhere" : "flying")
	var/count = 0
	var/total = 0
	var/lowest
	var/airless = 0
	var/good = 0
	var/doors_open = 0
	var/doors = 0
	for(var/area/A as anything in S.shuttle_areas)
		for(var/turf/open/T in A)
			var/datum/gas_mixture/air = T.return_air()
			if(!air)
				continue
			var/kpa = air.return_pressure()
			total += kpa
			count++
			if(isnull(lowest) || kpa < lowest)
				lowest = kpa
			if(kpa < 20)
				airless++
			else if(kpa >= 90)
				good++
		for(var/obj/machinery/door/D in A)
			doors++
			if(!D.density)
				doors_open++
	var/mean = count ? total / count : 0
	var/band = mean >= 80 ? "good" : (mean >= 20 ? "thin" : "none")
	// The bay it unloads into, and the dock's own airlocks: where the air goes when the shuttle comes in airless
	var/bay_total = 0
	var/bay_count = 0
	var/area/bay = GLOB.areas_by_type[/area/quartermaster/storage]
	if(bay)
		for(var/turf/open/T in bay)
			var/datum/gas_mixture/air = T.return_air()
			if(air)
				bay_total += air.return_pressure()
				bay_count++
	var/dock_open = 0
	var/dock_total = 0
	for(var/obj/machinery/door/airlock/A in GLOB.airlocks)
		if(!findtext(A.name, "Supply Dock") && !findtext(A.name, "Supply Shuttle"))
			continue
		dock_total++
		if(!A.density)
			dock_open++
	var/bay_mean = bay_count ? bay_total / bay_count : 0
	var/bay_band = bay_mean >= 80 ? "good" : (bay_mean >= 20 ? "thin" : "none")
	return list("[docked], shuttle [round(mean)] kPa mean, [airless] of [count] floor tiles under 20 kPa and [good] over 90, [doors_open] of [doors] doors open; bay [round(bay_mean)] kPa; [dock_open] of [dock_total] dock and shuttle airlocks open", "[docked] [band] [airless] [doors_open] [bay_band] [dock_open]")

/datum/bot_shift_check/supply_air/poll()
	var/list/seen = look()
	if(seen[2] != last_key)
		last_key = seen[2]
		shift.note("supply shuttle: [seen[1]]")
	if(isnull(done_at))
		done_at = shift.elapsed() //observation only

/datum/bot_shift_check/supply_air/done()
	return TRUE

// ---------------------------------------------------------------------------------------------
// Pastimes while the station's in trouble (bot_duties.dm station_in_trouble()). Both go through the bot's own leisure round
// (run_duties), not the duty by hand as the older scenarios do.
// ---------------------------------------------------------------------------------------------

/// The scenarios that say the station's in trouble (bot_duties.dm station_in_trouble()): a gym bot's idea of it is its scenario's say-so.
GLOBAL_LIST_EMPTY(bot_trouble_drill)

/datum/bot_scenario/duty/leisure/smoke/rounds
	name = "pastimes: in a quiet shift a smoker's leisure round lights a cigarette"
	desc = "A pack and a lighter in the bag and nothing wrong anywhere. The bot's free-time round (run_duties) has it light up, as it always did."
	time_limit = 40 SECONDS

/datum/bot_scenario/duty/leisure/smoke/rounds/issue_goal()
	goal_attempts++
	for(var/datum/bot_duty/D as anything in brain.my_duties(BOT_DUTY_LEISURE))
		brain.duty_next_check[D] = 0 //every one of them due now
	if(brain.run_duties(BOT_DUTY_LEISURE))
		log_line("the leisure round started on [brain.current_goal ? brain.current_goal.type : "something"] (attempt [goal_attempts]/[max_goal_attempts])")

/datum/bot_scenario/duty/leisure/smoke/rounds/trouble
	name = "pastimes: with the station in trouble the same smoker's leisure round leaves the cigarette"
	desc = "The same bag, and the crew are dying: nothing in the free-time round starts for 25 seconds, though every duty in it is due."

/datum/bot_scenario/duty/leisure/smoke/rounds/trouble/setup()
	..()
	GLOB.bot_trouble_drill += src

/datum/bot_scenario/duty/leisure/smoke/rounds/trouble/release_run()
	GLOB.bot_trouble_drill -= src
	..()

/datum/bot_scenario/duty/leisure/smoke/rounds/trouble/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.current_goal || bot.wear_mask)
		fail_reason = "started on [brain.current_goal ? brain.current_goal.type : "a cigarette"] with the station in trouble"
		return BOT_GYM_FAIL
	return world.time > start_time + 25 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Cargo, a crate in a vacuum and no suit to be had (goals/cargo.dm try_suit_up_for_crates())
// ---------------------------------------------------------------------------------------------

/// Batch play1114b, Hippie Station: in 4 shifts of 6 the third supply shuttle arrived airless, EVA's storage was behind doors a cargo
/// technician's card doesn't open ("there's none I can get to"), Engineering was asked five and seven times, and the silver for Science
/// sat aboard to the end of the shift. A player with no way into EVA asks the HoP for it.
/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit
	name = "cargo: a crate in a vacuum and no space suit to be had, it asks the HoP for EVA access"
	desc = "The room past the airlock is a vacuum, there's no suit storage unit its card opens, and the HoP's stood at the near end. The cargo technician, who can't go in without a suit, leaves its card at the HoP's door for EVA access, as an explorer does, instead of just leaving the crate and calling Engineering."
	time_limit = 40 SECONDS
	layout = list(
		"###############",
		"#Q.........####",
		"#H.........enk#",
		"#..B.......#nn#",
		"###############")
	room_air = "TEMP=2.7"
	var/mob/living/carbon/human/hop

/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/setup()
	..()
	hop = second_bot(first_marker("H"), "Hollis Head")
	hop.mind.assigned_role = "Head of Personnel"

/// The cargo round's own first move for a crate in a vacuum, asked while it's idle
/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/before_unload()
	if(!hascall(brain, "try_suit_up_for_crates"))
		return FALSE
	if("bot_cargo_eva_asked_at" in GLOB.vars)
		GLOB.vars["bot_cargo_eva_asked_at"] = -INFINITY //runs side by side share it: each one's own first ask is the first
	if(call(brain, "try_suit_up_for_crates")(list(crate)))
		log_line("cargo: off to see about a suit for the crate")
		return TRUE
	return FALSE

/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_transcript_said("for EVA access to unload"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/on_timeout()
	fail_reason = "never asked for EVA access: left the crate in the vacuum"
	return BOT_GYM_FAIL

/// Three of them stood at the HoP's door in the live shift (jobs_s1: the Quartermaster and both technicians, one crate): the one ask is enough.
/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/two_techs
	name = "cargo: a crate in a vacuum and no suit to be had, two technicians, only one of them asks the HoP for EVA access"
	desc = "The same vacuum, and a second cargo technician beside the first, each with a card that opens no EVA door. Both look at the crate in the same second, and one leaves its card at the HoP's door for EVA access: not both, since the one the HoP gives it to is enough for the crate."
	time_limit = 30 SECONDS
	layout = list(
		"###############",
		"#Q.........####",
		"#H.........enk#",
		"#J.B.......#nn#",
		"###############")
	var/mob/living/carbon/human/other_tech

/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/two_techs/setup()
	..()
	other_tech = second_bot(first_marker("J"), "Jo Second")
	other_tech.mind.assigned_role = "Cargo Technician"
	var/obj/item/card/id/C = new(other_tech)
	C.registered_name = other_tech.real_name
	C.assignment = "Cargo Technician"
	C.access = list(ACCESS_CARGO)
	other_tech.equip_to_slot_or_del(C, ITEM_SLOT_ID)

/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/two_techs/before_unload()
	. = ..()
	if(other_tech?.bot_brain && hascall(other_tech.bot_brain, "try_suit_up_for_crates") && !other_tech.bot_brain.current_goal)
		call(other_tech.bot_brain, "try_suit_up_for_crates")(list(crate))

/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/two_techs/proc/asks()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "for EVA access to unload"))
			.++

/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/two_techs/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	var/count = asks()
	if(count >= 2)
		fail_reason = "both of them left their cards at the HoP's door"
		return BOT_GYM_FAIL
	return (world.time > start_time + 20 SECONDS && count == 1) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/fixes1112/crate_air/vacuum_no_suit/two_techs/on_timeout()
	fail_reason = "[asks()] of them asked for EVA access, not one"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Shut in behind a firelock (goals/acquire_tool.dm try_pry_my_way_out())
// ---------------------------------------------------------------------------------------------

/// jobs_s1: the Research Director was shut into the Toxins lab behind a heavy firelock five minutes in, with no crowbar, and walked the one room
/// for the rest of the shift with "no path" to everywhere. The call to be let out only knows airlocks.
/datum/bot_scenario/firelock_pocket
	name = "shut in: behind a firelock that's down with no crowbar, it takes one from the toolbox and pries its way out"
	desc = "A small room with a mechanical toolbox in it and a closed firelock in the one doorway, and the way on beyond. The bot has no crowbar, so no route through the firelock: it looks for one, takes the crowbar out of the toolbox, goes straight over and opens the firelock, and walks out. It used to walk the room for ever, and then stood with the crowbar till its next look round for a way out."
	job = "Research Director"
	time_limit = 60 SECONDS
	layout = list(
		"############",
		"#T.B...F..G#",
		"############")
	var/obj/machinery/door/firedoor/firelock
	var/looked = FALSE
	/// When the crowbar was first on it
	var/crowbar_at = 0

/datum/bot_scenario/firelock_pocket/setup()
	firelock = first_placed("F")

/datum/bot_scenario/firelock_pocket/post_spawn()
	give_job_id(list(ACCESS_RESEARCH))

/// One look for a way out, as it takes now and then, and on to where it was going once the firelock's open. The pry has to follow from
/// that one look: this used to look again each time a goal ended, which hid a bot standing with the crowbar till its next look, 40-70 s on
/// (under load the looks ran out and it stood 35 s, the crowbar in its pocket).
/datum/bot_scenario/firelock_pocket/issue_goal()
	if(firelock && !QDELETED(firelock) && firelock.density)
		if(looked || QDELETED(brain) || !hascall(brain, "try_pry_my_way_out"))
			return
		looked = TRUE
		brain.is_shut_in(TRUE)
		if(call(brain, "try_pry_my_way_out")())
			log_line("shut in behind the firelock: off for a crowbar")
		return
	..()

/datum/bot_scenario/firelock_pocket/check()
	. = ..()
	if(. != BOT_GYM_PENDING || !firelock || QDELETED(firelock) || !firelock.density)
		return
	if(!crowbar_at && (locate(/obj/item/crowbar) in bot.GetAllContents()))
		crowbar_at = world.time
		log_line("the crowbar's on it")
	if(crowbar_at && world.time > crowbar_at + 10 SECONDS)
		fail_reason = "stood [(world.time - crowbar_at) / 10] s with the crowbar, the firelock still shut"
		return BOT_GYM_FAIL

/// Bot Shift night2 run1, Jazzle: a clown shut behind the firelocks in a corner of Medbay, with a hole in the hull at the far end of the room,
/// stood still for 20 minutes. Every tile it could get to was in a room it kept out of, and each look round for a way out looked for a crowbar
/// twice.
/datum/bot_scenario/firelock_pocket/breached_room
	name = "shut in: behind firelocks in a room it knows is open to space, it walks about its corner and looks for a crowbar once, not twice a look"
	desc = "The same kind of corner, no toolbox, and the room known to be open to space. It strolls about the tiles it can get to. Two looks round for a way out a few seconds apart look for a crowbar once between them."
	job = "Clown"
	time_limit = 25 SECONDS
	var/next_stroll = 0
	var/asked = 0
	layout = list(
		"############",
		"#..B...F..G#",
		"#......F...#",
		"############")
	var/told_at = 0

/datum/bot_scenario/firelock_pocket/breached_room/post_spawn()
	give_job_id(list())
	brain.gym_asks_out = TRUE

/datum/bot_scenario/firelock_pocket/breached_room/issue_goal()
	if(told_at || QDELETED(brain))
		return
	told_at = world.time
	brain.learn_of_danger(arena_area, "open to space", first_marker("G"), 5 MINUTES, TRUE)
	log_line("told the room's open to space")

/datum/bot_scenario/firelock_pocket/breached_room/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!told_at)
		return BOT_GYM_PENDING
	// The look round for a way out comes once a minute or so, and the strolls when it's idle: both driven here, a few seconds apart
	if(asked < 2 && world.time >= told_at + (asked ? 6 SECONDS : 1 SECONDS))
		asked++
		brain.next_let_out_call = 0
		brain.maybe_ask_to_be_let_out()
	if(!brain.pursue_target && world.time >= next_stroll)
		next_stroll = world.time + 2 SECONDS
		brain.wander_fail_streak = 0
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, begin_wander_pick))
	var/looks = 0
	var/strolls = 0
	var/told_line = FALSE
	for(var/line in transcript)
		if(findtext(line, "told the room's open to space"))
			told_line = TRUE
		if(!told_line)
			continue
		if(findtext(line, "going to look for one"))
			looks++
		if(findtext(line, "wandering to") && findtext(line, "shut in here"))
			strolls++
	if(looks > 1)
		fail_reason = "looked for a crowbar [looks] times"
		return BOT_GYM_FAIL
	if(world.time < told_at + 20 SECONDS)
		return BOT_GYM_PENDING
	if(strolls < 2)
		fail_reason = "stood still in its corner ([strolls] strolls in 20 s)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A Curator with no books (bot_pursuits.dm pursuit_weights(), goals/quiet_jobs.dm bot_library_has_books())
// ---------------------------------------------------------------------------------------------

/// jobs_s1: the Curator did nothing but sit, smoke and wander the library for 25 minutes (98% of its time), and "library: a book read" failed
/// as it has in every batch: the random bookcases are stocked from the book database, and a round with none has empty shelves.
/datum/bot_scenario/curator_no_books
	name = "curator: with nothing on the library's shelves it's after exploring more than a lawyer is"
	desc = "No bookcase with a book in it anywhere. The Curator's want to go exploring is higher than the same bot's as a Lawyer, with the same nerve: it hasn't a library to look after, so it goes and looks for something else to curate."
	job = "Curator"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/curator_no_books/make_goal()
	return null

/datum/bot_scenario/curator_no_books/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/as_curator = brain.pursuit_weights()
	brain.standing_in_for = "Lawyer"
	var/list/as_lawyer = brain.pursuit_weights()
	brain.standing_in_for = null
	if(as_curator[BOT_PURSUIT_EXPLORE] <= as_lawyer[BOT_PURSUIT_EXPLORE])
		fail_reason = "explore weight [as_curator[BOT_PURSUIT_EXPLORE]] as a Curator, [as_lawyer[BOT_PURSUIT_EXPLORE]] as a Lawyer"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A powergaming HoP (goals/powergame.dm try_power_access())
// ---------------------------------------------------------------------------------------------

/// jobs_s1: the Head of Personnel, a powergamer, left its own ID card at the HoP's door "for robotics access", and stood there for it.
/datum/bot_scenario/powergame_access/hop_itself
	name = "powergame: the HoP who wants more access doesn't leave its own card at its own door"
	desc = "The same powergamer card that opens next to nothing, and the bot is the Head of Personnel: there's nobody else to ask, and it can't give itself access from the other side of its own desk. It doesn't put its card on the floor and wait for itself."
	job = "Head of Personnel"
	time_limit = 14 SECONDS

/datum/bot_scenario/powergame_access/hop_itself/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/card/id/C in range(1, bot))
		if(isturf(C.loc))
			fail_reason = "left its own card on the floor for the HoP (itself)"
			return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "access") && findtext(line, "for the HoP"))
			fail_reason = "asked the HoP (itself) for access: [line]"
			return BOT_GYM_FAIL
	return world.time > start_time + 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A doctor fetching somebody down in air nobody can breathe (goals/treat_patient.dm escort_to_sleeper, goals/refill_internals.dm)
// ---------------------------------------------------------------------------------------------

/// jobs_s2: the Chemist went down in crit in a room full of bad air and lay there five minutes. Three doctors each tried to take it to a sleeper,
/// and each turned it down ("Vic Sorrento is somewhere I can't breathe and I'm not suited up - not doing escort_to_sleeper", 10 times in the
/// last minute and a half) until it died. A player puts a mask on, opens the tank in the survival box and goes in.
/datum/bot_scenario/sleeper_check/toxic_air
	name = "medical rounds: somebody down in air nobody can breathe is fetched out on a mask and tank"
	desc = "A patient in crit behind a door, in a room full of nitrogen at 101 kPa and 20 C, a sleeper in clean air on the doctor's side, and a breath mask and an emergency oxygen tank in the doctor's bag. It puts the mask on and opens the tank before it goes in, brings them out to the sleeper, and shuts the valve and takes the mask off again after. It's never in the nitrogen with its tank shut. jobs_s2: a Chemist died in crit in a room of bad air with three doctors turning the rescue down five minutes running."
	// The clean side is long, and the room past the door two tiles: the nitrogen that comes out when the door's opened mixes into the
	// air on the doctor's side, and a small arena was left without the 16 kPa of oxygen to take the kit off in
	layout = list(
		"####################",
		"#Y.....B........DnP#",
		"####################")
	time_limit = 45 SECONDS
	kit_backpack = list(/obj/item/clothing/mask/breath, /obj/item/tank/internals/emergency_oxygen) //as a crew member's survival box has
	/// The air in the room past the door: 104 mol a tile is about 101 kPa at 20 C
	var/room_air = "n2=104;TEMP=293.15"
	var/setup_problem
	var/loaded_at

/datum/bot_scenario/sleeper_check/toxic_air/setup()
	..()
	if(!room_air)
		return
	for(var/char in list("n", "P"))
		for(var/turf/open/F in markers[char])
			F.air.parse_gas_string(room_air)
			F.update_visuals()
			SSair.add_to_active(F)

/datum/bot_scenario/sleeper_check/toxic_air/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	patient = stand_in(first_marker("P"), "Chet Chemist")
	ADD_TRAIT(patient, TRAIT_NOBREATH, "bm_jobs_gym") //it's the doctor's air that's being judged, not how long a patient lasts in it
	patient.adjustBruteLoss(120)
	var/turf/open/there = get_turf(patient)
	if(room_air && brain.turf_air_is_breathable(there))
		setup_problem = "setup: the air by the patient at [bot_coord(there)] can be breathed ([round(there.air.return_pressure(), 0.1)] kPa, [round(there.air.temperature)] K)"
	else if(!room_air && !brain.turf_air_is_breathable(there))
		setup_problem = "setup: the air by the patient at [bot_coord(there)] can't be breathed"

/datum/bot_scenario/sleeper_check/toxic_air/make_goal()
	return new /datum/bot_goal/escort_to_sleeper()

/// What it has on for the air
/datum/bot_scenario/sleeper_check/toxic_air/proc/kitted()
	return bot.internal || istype(bot.wear_mask, /obj/item/clothing/mask/breath)

/datum/bot_scenario/sleeper_check/toxic_air/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(!loaded_at)
		var/turf/open/here = get_turf(bot)
		if(room_air && istype(here) && !brain.turf_air_is_breathable(here) && !bot.internal)
			fail_reason = "in air it can't breathe at [bot_coord(here)] with its tank shut"
			return BOT_GYM_FAIL
		if(sleeper.occupant != patient)
			if(bot_transcript_said("can't breathe and I'm not suited up"))
				fail_reason = "turned the rescue down: it can't breathe there and isn't suited up"
				return BOT_GYM_FAIL
			return BOT_GYM_PENDING
		loaded_at = world.time
		log_line("[patient] is in [sleeper]")
		if(room_air && !bot_transcript_said("kitted out for the air at"))
			fail_reason = "got them out without kitting up for the air they were in"
			return BOT_GYM_FAIL
		if(!room_air && (bot_transcript_said("kitted out for the air at") || bot_transcript_said("opened the valve")))
			fail_reason = "put its mask on and opened its tank for a patient in air it could breathe"
			return BOT_GYM_FAIL
	// What a bot's own brain does once a second (mind_air_supply(), goals/refill_internals.dm): the kit off again once the work's done and it's
	// back in air it can breathe. A scripted gym bot between goals only minds its valve, so the scenario asks for it, as crate_air does
	brain.mind_air_kit()
	if(kitted())
		if(world.time > loaded_at + 20 SECONDS)
			fail_reason = "still kitted out 20 s after they were in the sleeper: tank [bot.internal ? "open" : "shut"], wearing [bot.wear_mask || "no mask"]"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/// The same, in air it can breathe: no mask and tank for it
/datum/bot_scenario/sleeper_check/toxic_air/clean
	name = "medical rounds: somebody down in air that can be breathed is fetched without a mask and tank"
	desc = "The same patient and sleeper with ordinary air in the room: the doctor doesn't kit up for it (the control for the nitrogen one)."
	room_air = null

// ---------------------------------------------------------------------------------------------
// A miner boarding the mining shuttle with thin air in its cabin (bot_doors.dm /obj/machinery/door/airlock/external/CanAStarPass())
// ---------------------------------------------------------------------------------------------

/// jobs_s2 (and four other batches on Hippie Station: a mech miner with one trip to Lavaland and nothing after, "ride_mining_shuttle ...
/// no path to the shuttle floor (Mining Shuttle)" 8 times, take_mech_down 17 to 25 tries): the shuttle came home with 27 kPa in its cabin and
/// the dock at 101, and the dock's external airlock turns back anybody not aboard already from air they can't breathe, a miner dressed for
/// Lavaland on its mask and tank as well. The station's own mining dock, so it runs alone and by name, on bot-map=hippiestation:
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "the shuttle's cabin has thin air" 1
/datum/bot_scenario/mining_cabin_air
	name = "mining: the shuttle's cabin has thin air in it, and a miner on its mask and tank still boards it"
	desc = "The mining shuttle sat at the station's dock with 28 kPa of air in its cabin (the dock hall's at 101), and a miner with its mask on and an emergency oxygen tank on its belt in the dock, sent to ride it down. It walks aboard through the dock's external airlock: a mask and a tank do for thin air, and nobody else is going to take it down. It's never turned back at the airlock for the cabin's air."
	job = "Shaft Miner"
	time_limit = 60 SECONDS
	max_goal_attempts = 6
	station_wide = TRUE //the station's own mining shuttle and dock
	layout = list(
		"#####",
		"#B..#",
		"#####")
	/// 28 kPa of ordinary air at 20 C on a 2500 litre tile, and what the cabin's given back after
	var/thin_air = "o2=6;n2=22.7;TEMP=293.15"
	var/normal_air = "o2=21.8;n2=82.1;TEMP=293.15"
	var/list/turf/open/thinned
	var/setup_problem
	var/not_applicable
	/// Its mask on and its tank on its belt, as a miner dressed for Lavaland is
	var/dressed = TRUE

/datum/bot_scenario/mining_cabin_air/setup()
	var/obj/docking_port/mobile/M = bot_mining_shuttle()
	if(!M || !SSshuttle.getDock("mining_home") || !GLOB.areas_by_type[/area/quartermaster/miningdock])
		not_applicable = TRUE //a map with no mining dock (the testbench): nothing here to judge, so a filter like "mining" doesn't fail on it
		return
	if(!bot_mining_shuttle_at("mining_home"))
		setup_problem = "setup: the mining shuttle isn't sat idle at the station's dock ([M.mode] at [M.getDockedId()])"
		return
	thinned = list()
	for(var/turf/open/T in M.return_turfs())
		if(!M.shuttle_areas[T.loc] || !T.air)
			continue
		T.air.parse_gas_string(thin_air)
		T.update_visuals()
		SSair.add_to_active(T)
		thinned += T

/datum/bot_scenario/mining_cabin_air/post_spawn()
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_CARGO, ACCESS_MAILSORTING))
	if(dressed)
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
		bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_BELT)
	if(setup_problem || not_applicable)
		return
	// Into the station's mining dock, a few tiles from the shuttle's door, beyond the dock hall and its two airlocks
	var/obj/docking_port/stationary/home = SSshuttle.getDock("mining_home")
	var/area/dock_area = GLOB.areas_by_type[/area/quartermaster/miningdock]
	var/turf/open/start
	if(home && dock_area)
		for(var/turf/open/floor/T in dock_area)
			if(T.z != home.z || is_blocked_turf(T, TRUE) || (locate(/obj/machinery/door) in range(1, T)) || (locate(/obj/machinery/conveyor) in T))
				continue
			if(!start || abs(get_dist(T, home) - 7) < abs(get_dist(start, home) - 7))
				start = T
	if(!start)
		setup_problem = "setup: no floor in the mining dock to start on"
		return
	bot.forceMove(start)
	log_line("bot moved to the mining dock at [bot_coord(start)]; the cabin's air is [round(thinned[1].air.return_pressure())] kPa, the dock's [round(start.air.return_pressure())]")
	if(dressed != brain.ready_for_lavaland())
		setup_problem = "setup: the miner [dressed ? "isn't" : "is"] ready for Lavaland"

/datum/bot_scenario/mining_cabin_air/make_goal()
	return new /datum/bot_goal/ride_mining_shuttle("mining_away")

/datum/bot_scenario/mining_cabin_air/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(not_applicable)
		log_line("not applicable: this map has no mining dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_aboard_mining_shuttle(bot))
		log_line("aboard the mining shuttle")
		brain.stop_pursuit()
		brain.drop_goals("the scenario's seen it aboard") //not on to send the shuttle away with the next scenario's dock
		return BOT_GYM_PASS
	if(bot_transcript_said("can't breathe and I'm not suited up"))
		fail_reason = "turned the ride down: it can't breathe at the console and isn't suited up"
		return BOT_GYM_FAIL
	if(bot_transcript_said("no path to the shuttle floor"))
		fail_reason = "no path to the shuttle floor: turned back at the dock's airlock for the cabin's air"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining_cabin_air/release_run()
	for(var/turf/open/T as anything in thinned)
		if(QDELETED(T) || !T.air)
			continue
		T.air.parse_gas_string(normal_air)
		T.update_visuals()
		SSair.add_to_active(T)
	. = ..()

/// The same cabin and a miner with no mask or tank on it: the airlock still turns it back, as it does anybody who'd walk into air they can't
/// breathe (the control for the one above)
/datum/bot_scenario/mining_cabin_air/undressed
	name = "mining: the shuttle's cabin has thin air in it, and a miner with no mask or tank doesn't board it"
	desc = "The same dock and cabin, and a miner with nothing to breathe from on it: the dock's airlock turns it back, and it isn't aboard 20 seconds on."
	dressed = FALSE

/datum/bot_scenario/mining_cabin_air/undressed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(not_applicable)
		log_line("not applicable: this map has no mining dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_aboard_mining_shuttle(bot))
		fail_reason = "boarded a shuttle full of air it can't breathe with no mask and tank on it"
		return BOT_GYM_FAIL
	return world.time > start_time + 20 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The gravity generator (goals/repair_damage.dm /datum/bot_duty/gravity)
// ---------------------------------------------------------------------------------------------

/// Once the gravity generator went offline nobody ever went near it, and the crew floated for the rest of the round (7 of 24 recent shifts
/// by the humanlike agent's count; the drill is grav-drill=1 in run_bot_shift.sh on bm/humanlike). An engineer's duty now looks at it, and
/// does what a player does: the breaker, or the four steps of its framework and then the breaker. The generator an admin can spawn has
/// no power of its own to lose, so what's judged is the engineer.
/datum/bot_scenario/duty/gravity
	name = "gravity: the generator's breaker is off, and an engineer switches it back on"
	desc = "The station's gravity generator switched off at its breaker (the engineer's duty notices it's off and nothing's bringing it back). It goes over and puts the breaker on, and the generator is charging again. It's the first thing in a shift that goes near it: the crew float till then."
	job = "Station Engineer"
	time_limit = 60 SECONDS
	// The generator takes the 3 by 3 above and either side of the G (its parts), so there's floor below it to stand on, as on the station
	layout = list(
		"###########",
		"#.........#",
		"#.........#",
		"#....G....#",
		"#B........#",
		"###########")
	var/obj/machinery/gravity_generator/main/station/admin/generator

/datum/bot_scenario/duty/gravity/setup()
	duty_type = text2path("/datum/bot_duty/gravity") // by name: a build without the fix has no such duty
	generator = new(first_marker("G"))
	break_it()

/// The generator off at its breaker, with nothing charging it
/datum/bot_scenario/duty/gravity/proc/break_it()
	generator.breaker = FALSE
	generator.charge_count = 0
	generator.set_power()
	generator.set_state(0)

/// Back on its way up: not broken, the breaker on, and on or charging
/datum/bot_scenario/duty/gravity/proc/back_on()
	return generator.breaker && !(generator.stat & BROKEN) && (generator.on || generator.charging_state)

/datum/bot_scenario/duty/gravity/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(generator))
		fail_reason = "the generator's gone"
		return BOT_GYM_FAIL
	return back_on() ? BOT_GYM_PASS : BOT_GYM_PENDING

/// What the drill does (run_bot_shift.sh grav-drill=1): set_state(FALSE) with the breaker still on and nothing to bring it back
/datum/bot_scenario/duty/gravity/stuck
	name = "gravity: the generator's off with its breaker still on, and an engineer cycles it"
	desc = "The generator off with its breaker on (it's what the shift drill does) and nothing charging it. The engineer switches the breaker off and on again, and it's charging."

/datum/bot_scenario/duty/gravity/stuck/break_it()
	generator.set_state(0)

/// A long walk to the far end of a hall in hand when the generator goes off: dropped for it, not finished first
/datum/bot_scenario/duty/gravity/busy
	name = "gravity: the generator's off in the middle of a long errand, and an engineer drops it for the generator"
	desc = "The breaker off while the engineer is on a walk to the far end of a long hall, forty tiles off. It drops the walk (the station floating is worth that, as a lone engineer's seven minutes on the particle accelerator's parts weren't) and puts the breaker on before it gets there."
	time_limit = 60 SECONDS
	layout = list(
		"##################################################",
		"#................................................#",
		"#................................................#",
		"#....G...........................................#",
		"#B..............................................W#",
		"##################################################")

/datum/bot_scenario/duty/gravity/busy
	var/walk_given = FALSE

/datum/bot_scenario/duty/gravity/busy/post_spawn()
	..()
	var/datum/bot_duty/D = bot_duty_of(duty_type)
	if(D)
		brain.gym_duties = list(D.type) //so that its walk can be dropped for it

/// The walk first; the duty is only asked once the bot is idle again, as the base duty scenario does
/datum/bot_scenario/duty/gravity/busy/issue_goal()
	if(!walk_given)
		walk_given = TRUE
		brain.assign_goal(new /datum/bot_goal/walk_up_to(first_marker("W")))
		log_line("sent on a walk to the far end of the hall")
		return
	..()

/datum/bot_scenario/duty/gravity/busy/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(generator))
		fail_reason = "the generator's gone"
		return BOT_GYM_FAIL
	if(back_on())
		return BOT_GYM_PASS
	if(get_dist(bot, first_marker("W")) <= 2)
		fail_reason = "finished its walk to the far end of the hall with the generator off"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// Four steps to mend it and then the breaker
/datum/bot_scenario/duty/gravity/broken
	name = "gravity: the generator's broken, and an engineer mends its framework and switches it on"
	desc = "The generator broken down (an explosion or a blob did it). The engineer, with a screwdriver, a welder, twenty plasteel and a wrench in its bag, secures the framework, welds it, adds the plating, wrenches it down, and puts the breaker on."
	kit_backpack = list(/obj/item/screwdriver, /obj/item/weldingtool, /obj/item/wrench, /obj/item/stack/sheet/plasteel/twenty)

/datum/bot_scenario/duty/gravity/broken/break_it()
	generator.set_broken()

/// A generator that's on needs nothing, and so does one with no power in its room (it charges up by itself when that's back)
/datum/bot_scenario/duty/gravity/fine
	name = "gravity: the generator's on, and an engineer leaves it alone"
	desc = "The generator running. The engineer doesn't go over and switch its breaker off, or anything else: after eight seconds the breaker's still on and the generator still on."

/datum/bot_scenario/duty/gravity/fine/break_it()
	return

/datum/bot_scenario/duty/gravity/fine/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!generator.breaker || !generator.on)
		fail_reason = "the generator's breaker or its state was changed: breaker [generator.breaker ? "on" : "off"], [generator.on ? "on" : "off"]"
		return BOT_GYM_FAIL
	if(bot_transcript_said("the gravity's off: started"))
		fail_reason = "set about the gravity generator that was running"
		return BOT_GYM_FAIL
	return world.time > start_time + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/gravity/no_power
	name = "gravity: no power in the generator's room, and an engineer doesn't go for its breaker"
	desc = "The generator down for want of power: that's the power's to be seen to, and it charges by itself when it's back. The engineer doesn't go and switch the breaker on and off."

/datum/bot_scenario/duty/gravity/no_power/break_it()
	generator.set_state(0)
	generator.stat |= NOPOWER

/datum/bot_scenario/duty/gravity/no_power/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("the gravity's off: started"))
		fail_reason = "set about a generator with no power in its room"
		return BOT_GYM_FAIL
	return world.time > start_time + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// What a janitor knows of (goals/janitor.dm knows_of_mess())
// ---------------------------------------------------------------------------------------------

/// The janitor picked every stain within sixty tiles of itself, seen or not, through bot_instances_of(). Now it picks what it can see, has seen
/// or was asked to come to (bot_knowledge.dm did the same for items and casualties).
/datum/bot_scenario/janitor_knows
	name = "janitor: it picks the stain in sight, and doesn't know of one forty tiles off until it's by it"
	desc = "Two blood stains in a long hall, one five tiles from the janitor and one forty. It picks the near one; with that mopped up it knows of nothing else (the far one's never been in sight); stood by the far one it picks that."
	job = "Janitor"
	time_limit = 20 SECONDS
	layout = list(
		"##############################################",
		"#B....n..................................f...#",
		"##############################################")
	var/obj/effect/decal/cleanable/blood/near
	var/obj/effect/decal/cleanable/blood/far
	var/stage = 0

/datum/bot_scenario/janitor_knows/setup()
	if("strict_mess" in vars)
		vars["strict_mess"] = TRUE //by name: a build without the fix has no such var
	near = new /obj/effect/decal/cleanable/blood/splatter(first_marker("n"))
	far = new /obj/effect/decal/cleanable/blood/splatter(first_marker("f"))

/datum/bot_scenario/janitor_knows/make_goal()
	return null

/datum/bot_scenario/janitor_knows/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(far))
		fail_reason = "the far stain's gone"
		return BOT_GYM_FAIL
	var/found = brain.pick_mess()
	switch(stage)
		if(0)
			if(found != near)
				fail_reason = "picked [found || "nothing"] with a stain in sight, not it"
				return BOT_GYM_FAIL
			stage = 1
			qdel(near)
			log_line("the stain in sight is mopped up")
		if(1)
			if(found)
				fail_reason = "knew of the stain forty tiles off that it had never seen: picked it"
				return BOT_GYM_FAIL
			stage = 2
			bot.forceMove(get_step(first_marker("f"), WEST))
			log_line("it's by the far stain")
		if(2)
			if(found != far)
				fail_reason = "stood by the far stain it didn't pick it (picked [found || "nothing"])"
				return BOT_GYM_FAIL
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A miner's tank (goals/refill_internals.dm take_back_refill_tank(), goals/mining.dm dress_for_lavaland)
// ---------------------------------------------------------------------------------------------

/// bm_early run3 (Hippie Station): a miner back from a ruin on Lavaland with a refilled tank in its hand lost it when the shuttle set off
/// (the launch knocks everybody aboard over and their hands empty), and from then on "dress_for_lavaland" failed on the spot every fifteen
/// seconds for thirty minutes: "0 ore delivered of 0 dug". The refill now puts the tank back on the body, and a miner with no tank fetches
/// one.
/datum/bot_scenario/refill_internals/on_the_body
	name = "refill_internals: the refilled tank goes back on the belt or in a pocket, not left in a hand"
	desc = "The same refill, and once it's out of the canister it isn't left in a hand: a hand gets emptied for the next thing or knocked empty at a shuttle's launch, and a miner's tank was lost that way."
	var/in_hand_since

/datum/bot_scenario/refill_internals/on_the_body/check()
	var/result = ..()
	if(result == BOT_GYM_FAIL)
		return result
	// Back from the canister and in a hand: given a moment to be put on, and then it was left there
	if(was_in_canister && !QDELETED(tank) && tank.loc == bot && !canister.holding && bot.is_holding(tank))
		in_hand_since ||= world.time
		if(world.time > in_hand_since + 3 SECONDS)
			fail_reason = "left the refilled tank in a hand"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	return result

/datum/bot_scenario/miner_lost_tank
	name = "mining: a miner with no tank on it fetches an emergency tank from the rack and dresses for Lavaland"
	desc = "A miner with its mask on and no tank anywhere on it, and an emergency oxygen tank on a rack eight tiles off. It fetches the tank and puts it on its belt: ready for Lavaland, not set down on the floor to wait for the next shuttle."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	layout = list(
		"#############",
		"#B.......k..#",
		"#############")

/datum/bot_scenario/miner_lost_tank/setup()
	new /obj/item/tank/internals/emergency_oxygen(first_marker("k"))
	var/obj/item/tank/internals/emergency_oxygen/spare = locate() in first_marker("k")
	if(spare)
		bot_note_mapped(spare) //laid out for the scenario: common knowledge, as what the map put on a rack is

/datum/bot_scenario/miner_lost_tank/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)

/datum/bot_scenario/miner_lost_tank/make_goal()
	return new /datum/bot_goal/dress_for_lavaland()

/datum/bot_scenario/miner_lost_tank/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.ready_for_lavaland())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// A tank down to 30% and no canister anywhere: the fresh one fetched from the rack goes on in its place (the goal that fetches it is
/// what's judged; what sends a bot after one is a minute's look at its gauge, which a scripted gym bot doesn't make).
/datum/bot_scenario/spare_tank_swap
	name = "mining: a miner's tank is down to 30% and there's no canister, so it fetches one from the rack and puts it on"
	desc = "A miner on its mask and a tank that's nearly gone, no oxygen canister about, and an emergency tank on a rack eight tiles off. It fetches the full tank and puts it on its belt in place of the old one, which goes in its bag, and the tank it breathes from is the full one."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	layout = list(
		"#############",
		"#B.......k..#",
		"#############")
	var/obj/item/tank/internals/old_tank
	var/obj/item/tank/internals/rack_tank

/datum/bot_scenario/spare_tank_swap/setup()
	rack_tank = new /obj/item/tank/internals/emergency_oxygen(first_marker("k"))
	bot_note_mapped(rack_tank)

/datum/bot_scenario/spare_tank_swap/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	old_tank = new /obj/item/tank/internals/emergency_oxygen(bot)
	bot.equip_to_slot_or_del(old_tank, ITEM_SLOT_BELT)
	old_tank.air_contents.moles[/datum/gas/oxygen] *= 0.3

/datum/bot_scenario/spare_tank_swap/make_goal()
	return new /datum/bot_goal/acquire_item_type/breathing_tank()

/datum/bot_scenario/spare_tank_swap/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(rack_tank) || QDELETED(old_tank))
		fail_reason = "a tank's gone"
		return BOT_GYM_FAIL
	// The fresh one on the body (a slot, not a hand) and the old one not: in its bag or on the floor
	if(rack_tank.loc == bot && !bot.is_holding(rack_tank))
		if(old_tank.loc == bot)
			fail_reason = "the old tank's still on it"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A goliath's tentacles (goals/mining.dm dodge_tentacles())
// ---------------------------------------------------------------------------------------------

/// Miners and explorers died to goliaths in the first five minutes on Lavaland in 5 of 18 shifts (bm_early run1, 5, 6; play1114b run1, 9): the
/// goliath digs its tentacles under somebody (four tiles, showing for a second), and whoever stands on one is stunned for ten seconds and
/// hurt while it walks up and beats them. Nobody stepped off it.
/datum/bot_scenario/mining/tentacles
	name = "miner: a goliath digs its tentacles under it, and it steps off them before they strike"
	desc = "A goliath seven tiles off with its AI off, and its tentacles dug under the miner (the tile it's on and three beside it, as the goliath's own attack does). The miner steps off before they grab: after four seconds it isn't stunned and has taken no damage."
	time_limit = 8 SECONDS
	kit_hands = list(/obj/item/pickaxe)
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser, /obj/item/gun/energy/kinetic_accelerator)
	layout = list(
		"###############",
		"#.............#",
		"#.............#",
		"#.....B.....y.#",
		"#.............#",
		"#.............#",
		"###############")
	var/mob/living/simple_animal/hostile/asteroid/goliath/goliath
	var/dug_at

/datum/bot_scenario/mining/tentacles/setup()
	..()
	goliath = new(first_marker("y"))
	goliath.toggle_ai(AI_OFF)

/datum/bot_scenario/mining/tentacles/make_goal()
	return null

/datum/bot_scenario/mining/tentacles/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!dug_at)
		dug_at = world.time
		new /obj/effect/temp_visual/goliath_tentacle/original(get_turf(bot), goliath)
		log_line("the goliath digs its tentacles under the miner")
		return BOT_GYM_PENDING
	if(world.time < dug_at + 4 SECONDS)
		return BOT_GYM_PENDING
	if(bot.IsStun() || bot.getBruteLoss() > 0)
		fail_reason = "held by the tentacles: [bot.IsStun() ? "stunned" : "not stunned"], [round(bot.getBruteLoss())] brute"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night7 run9, Ash Kowalski: running from a goliath, a tentacle came up under it, and the step off it stopped the walk. The run
/// was left with nothing walking it and given up, and the miner stood and drew on the goliath and a watcher till they killed it.
/datum/bot_scenario/mining/tentacles/mid_run
	name = "miner: a goliath's tentacles come up under it while it runs from the goliath, and it steps off them and runs on"
	desc = "A goliath three tiles off with its AI off, and the miner running from it. Two tiles into the run the goliath's tentacles come up under it. It steps off them and goes on with the run to its end, without giving it up."
	time_limit = 15 SECONDS
	layout = list(
		"########################",
		"#......................#",
		"#......................#",
		"#..y..B................#",
		"#......................#",
		"#......................#",
		"########################")

/datum/bot_scenario/mining/tentacles/mid_run/make_goal()
	return new /datum/bot_goal/run_from(goliath)

/datum/bot_scenario/mining/tentacles/mid_run/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/run_from"))
		fail_reason = "gave the run up at [bot_coord(get_turf(bot))], [get_dist(bot, goliath)] tiles from the goliath"
		return BOT_GYM_FAIL
	if(!dug_at)
		if(brain.pursuing_kind && get_dist(bot, first_marker("B")) >= 2)
			dug_at = world.time
			new /obj/effect/temp_visual/goliath_tentacle/original(get_turf(bot), goliath)
			log_line("the goliath digs its tentacles under the miner, [get_dist(bot, goliath)] tiles from it")
		return BOT_GYM_PENDING
	if(bot_transcript_said("goal /datum/bot_goal/run_from succeeded"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift night10b run4, Bailey Rourke: running from an ancient goliath, a miner ran into the Hierophant's arena and the Hierophant killed it.
/datum/bot_scenario/mining/tentacles/away_from_boss
	name = "miner: running from a goliath, it doesn't run towards a boss further on"
	desc = "A goliath three tiles off with its AI off, and a blood-drunk miner with its AI off twenty tiles on, the way away from the goliath. The run ends further from the goliath and more than twelve tiles from the boss."
	time_limit = 15 SECONDS
	layout = list(
		"###################################",
		"#.................................#",
		"#.................................#",
		"#..y..B...................M.......#",
		"#.................................#",
		"#.................................#",
		"###################################")
	var/mob/living/simple_animal/hostile/megafauna/boss

/datum/bot_scenario/mining/tentacles/away_from_boss/setup()
	..()
	boss = new /mob/living/simple_animal/hostile/megafauna/blood_drunk_miner(first_marker("M"))
	boss.toggle_ai(AI_OFF)
	boss.status_flags |= GODMODE

/datum/bot_scenario/mining/tentacles/away_from_boss/make_goal()
	return new /datum/bot_goal/run_from(goliath)

/datum/bot_scenario/mining/tentacles/away_from_boss/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/atom/spot = brain.current_goal?.target
	if(istype(brain.current_goal, /datum/bot_goal/run_from) && spot && get_dist(spot, boss) <= 12)
		fail_reason = "ran for [bot_coord(get_turf(spot))], [get_dist(spot, boss)] tiles from the boss"
		return BOT_GYM_FAIL
	if(get_dist(bot, boss) <= 12)
		fail_reason = "came within [get_dist(bot, boss)] tiles of the boss"
		return BOT_GYM_FAIL
	if(bot_transcript_said("goal /datum/bot_goal/run_from succeeded"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/tentacles/away_from_boss/release_run()
	QDEL_NULL(boss)
	return ..()

/// Bot Shift night7 run3, Kai Lindqvist: her step off a goliath's tentacles was a diagonal one, and Move() takes a diagonal by its north or
/// south tile first. That tile was lava and she burned to death in front of the goliath.
/datum/bot_scenario/mining/tentacles/lava_corner
	name = "miner: stepping diagonally off a goliath's tentacles with lava above and below it, it goes by the side and not through the lava"
	desc = "Lava on the tiles above and below the miner, and tentacles on its own tile and the two either side, so every step off is a diagonal one. It steps off by the side tile: after four seconds it isn't burnt, stunned or hurt."
	layout = list(
		"###############",
		"#.............#",
		"#.....l.......#",
		"#....aBj....y.#",
		"#.....l.......#",
		"#.............#",
		"###############")

/datum/bot_scenario/mining/tentacles/lava_corner/setup()
	..()
	for(var/turf/T in markers["l"])
		T.ChangeTurf(/turf/open/lava/smooth)

/datum/bot_scenario/mining/tentacles/lava_corner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.on_fire || bot.getFireLoss() > 0)
		fail_reason = "went through the lava: [bot.on_fire ? "on fire" : "not on fire"], [round(bot.getFireLoss())] burn at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	if(!dug_at)
		dug_at = world.time
		for(var/turf/T in list(get_turf(bot), first_marker("a"), first_marker("j")))
			new /obj/effect/temp_visual/goliath_tentacle(T, goliath)
		log_line("the goliath digs its tentacles under the miner and either side")
		return BOT_GYM_PENDING
	if(world.time < dug_at + 4 SECONDS)
		return BOT_GYM_PENDING
	if(bot.IsStun() || bot.getBruteLoss() > 0)
		fail_reason = "held by the tentacles: [bot.IsStun() ? "stunned" : "not stunned"], [round(bot.getBruteLoss())] brute"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Fighting a goliath (bot_fighting.dm fight_fauna())
// ---------------------------------------------------------------------------------------------

/// A goliath with its AI off, three tiles from the miner, which is made to know it's being attacked by it (as the goliath's first blow does).
/datum/bot_scenario/mining/goliath_fighting
	time_limit = 8 SECONDS
	layout = list(
		"#####################",
		"#...................#",
		"#...................#",
		"#.......B..y........#",
		"#...................#",
		"#...................#",
		"#####################")
	var/mob/living/simple_animal/hostile/asteroid/goliath/goliath
	var/started_at

/datum/bot_scenario/mining/goliath_fighting/setup()
	..()
	goliath = new(first_marker("y"))
	goliath.toggle_ai(AI_OFF)

/datum/bot_scenario/mining/goliath_fighting/make_goal()
	return null

/// Once, at the start: it has been hit
/datum/bot_scenario/mining/goliath_fighting/proc/start_fight()
	started_at = world.time
	brain.on_attacked(goliath, "attacked", null)
	log_line("the goliath's first blow: [get_dist(bot, goliath)] tiles off")

/datum/bot_scenario/mining/goliath_fighting/no_gun
	name = "miner: a goliath on it and no accelerator, it doesn't hit it with what's in its hand but makes for the outpost"
	desc = "A goliath three tiles off and a miner with a pickaxe and no kinetic accelerator, which has just been hit by it. It doesn't go at the goliath (not a scratch on it after six seconds), and it's six tiles or more from it by then."
	kit_hands = list(/obj/item/pickaxe)
	kit_backpack = list(/obj/item/t_scanner/adv_mining_scanner/lesser)

/datum/bot_scenario/mining/goliath_fighting/no_gun/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started_at)
		start_fight()
		return BOT_GYM_PENDING
	if(goliath.health < goliath.maxHealth)
		fail_reason = "hit the goliath with what it had in its hand"
		return BOT_GYM_FAIL
	if(world.time < started_at + 6 SECONDS)
		return BOT_GYM_PENDING
	if(get_dist(bot, goliath) < 6)
		fail_reason = "still [get_dist(bot, goliath)] tiles from the goliath six seconds on"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/mining/goliath_fighting/kiting
	name = "miner: its accelerator recharging with a goliath three tiles off, it moves away rather than stand there"
	desc = "A goliath three tiles off, the miner's accelerator empty and recharging. It keeps moving away from it for the second and a half the recharge takes: two seconds on it is five tiles or more from it."
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)

/datum/bot_scenario/mining/goliath_fighting/kiting/post_spawn()
	..()
	for(var/obj/item/gun/energy/kinetic_accelerator/KA in bot.GetAllContents())
		// The reload it started when it was put in the miner's hand empty (equipped()) called off: it loaded the gun 1.6 s in, and a miner
		// whose first look came after that, on a loaded server, shot from where it stood (every full gym's crowd from n25 on)
		deltimer(KA.recharge_timerid)
		KA.overheat = TRUE //recharging, and not done for the length of the scenario
		KA.empty()

/datum/bot_scenario/mining/goliath_fighting/kiting/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started_at)
		start_fight()
		return BOT_GYM_PENDING
	// Two seconds from its first look after the blow, which on a loaded server came 2.2 s after it (a full gym's crowd, night 2026-12-05):
	// timed from the blow, the two seconds ran out before it had looked at all
	var/first_look = kite_first_look()
	if(!first_look)
		if(world.time < started_at + 6 SECONDS)
			return BOT_GYM_PENDING
		fail_reason = "six seconds into the recharge it hadn't once looked at stepping back"
		return BOT_GYM_FAIL
	if(world.time < first_look + 2 SECONDS)
		return BOT_GYM_PENDING
	if(get_dist(bot, goliath) < 5)
		var/obj/item/gun/energy/kinetic_accelerator/KA = locate() in bot.GetAllContents()
		fail_reason = "two seconds after its first look it was still [get_dist(bot, goliath)] tiles from the goliath[KA?.can_shoot() ? " (setup: its accelerator had loaded)" : ""]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// When it first looked at stepping back from the goliath (its first "kiting:" line), as a world.time; 0 before it has
/datum/bot_scenario/mining/goliath_fighting/kiting/proc/kite_first_look()
	for(var/line in transcript)
		var/at = findtext(line, "s: ")
		if(at && findtext(line, "kiting:", at))
			return start_time + text2num(copytext(line, 1, at)) * 10
	return 0

/// Drew Halvorsen's death (Bot Shift batch real_b106_miner run4): on his way in from an ash storm he kited a goliath, the walk was given up,
/// he went the long way round and the ash burned him. Run by name: tools/bot_gym/run_bot_gym.sh "goes on with its walk" 1
/datum/bot_scenario/mining/goliath_fighting/kiting/walk_on
	name = "miner: a goliath at it on a walk, its accelerator recharging, it kites and then goes on with its walk"
	desc = "A miner walking to the far end, a goliath two tiles behind it and its accelerator recharging. It steps back from the goliath, which then goes, and it walks on to the end."
	time_limit = 15 SECONDS
	layout = list(
		"#####################",
		"#...................#",
		"#...................#",
		"#z.............B.y..#",
		"#...................#",
		"#...................#",
		"#####################")

/datum/bot_scenario/mining/goliath_fighting/kiting/walk_on
	var/kited = 0

/datum/bot_scenario/mining/goliath_fighting/kiting/walk_on/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("z"))

/datum/bot_scenario/mining/goliath_fighting/kiting/walk_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("has stalled with nothing walking it"))
		fail_reason = "the walk was given up after the goliath"
		return BOT_GYM_FAIL
	if(!QDELETED(goliath))
		// Once it's on its way, the goliath two tiles to its side and its look at it (mind_fauna()), which on its own comes once a second
		// and found the walk over first
		if(!kited)
			if(brain.pursuing_kind != "goal")
				if(world.time > start_time + 5 SECONDS)
					fail_reason = "never set off (setup)"
					return BOT_GYM_FAIL
				return BOT_GYM_PENDING
			var/turf/side = locate(bot.x, bot.y + 2, bot.z)
			if(!side || side.density)
				side = locate(bot.x, bot.y - 2, bot.z)
			goliath.forceMove(side)
			kited = world.time
			brain.mind_fauna()
			return BOT_GYM_PENDING
		if(!bot_transcript_said("kiting: a step back") && world.time < kited + 3 SECONDS)
			return BOT_GYM_PENDING
		log_line("kited at [get_dist(bot, goliath)] tiles; the goliath goes")
		QDEL_NULL(goliath)
		return BOT_GYM_PENDING
	if(get_dist(bot, first_marker("z")) <= 1)
		return BOT_GYM_PASS
	if(!brain.current_goal && !brain.goal_chain_pending)
		fail_reason = "stopped [get_dist(bot, first_marker("z"))] tiles short of the end"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/goliath_fighting/kiting/walk_on/release_run()
	if(!QDELETED(goliath))
		qdel(goliath)
	return ..()

/// Kiting into a corner a tentacle could hold it in: straight back took a miner into the corner of the tendril's room beside the tendril, two
/// ways off it, and the goliath's tentacles came up on both (gym, night 2026-12-05).
/datum/bot_scenario/mining/goliath_fighting/kiting/corner
	name = "miner: kiting a goliath, it doesn't back into a corner with rock beside it but steps off along the wall"
	desc = "A goliath four tiles west, the miner's accelerator recharging, and straight behind the miner a corner with a rock on its diagonal: two ways off it, both of which a goliath's tentacles cover. It steps away along the wall instead, and is five tiles off three seconds on."
	layout = list(
		"###########",
		"#.........#",
		"#.........#",
		"#.......#.#",
		"#...y...Bk#",
		"###########")
	var/cornered = FALSE

/datum/bot_scenario/mining/goliath_fighting/kiting/corner/setup()
	..()
	RegisterSignal(first_marker("k"), COMSIG_ATOM_ENTERED, PROC_REF(corner_entered))

/// Stood in, not passed over: a diagonal step is made as two (/atom/movable/Move()), and the step up past the rock goes over the corner
/datum/bot_scenario/mining/goliath_fighting/kiting/corner/proc/corner_entered(datum/source, atom/movable/AM)
	SIGNAL_HANDLER
	if(AM == bot)
		addtimer(CALLBACK(src, PROC_REF(stood_in_corner)), 1)

/datum/bot_scenario/mining/goliath_fighting/kiting/corner/proc/stood_in_corner()
	if(bot && get_turf(bot) == first_marker("k"))
		cornered = TRUE

/datum/bot_scenario/mining/goliath_fighting/kiting/corner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started_at)
		start_fight()
		return BOT_GYM_PENDING
	if(cornered)
		fail_reason = "backed into the corner, two ways off it with the rock beside it"
		return BOT_GYM_FAIL
	if(world.time < started_at + 3 SECONDS)
		return BOT_GYM_PENDING
	if(get_dist(bot, goliath) < 5)
		fail_reason = "three seconds on it was still [get_dist(bot, goliath)] tiles from the goliath"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/mining/goliath_fighting/kiting/corner/release_run()
	UnregisterSignal(first_marker("k"), COMSIG_ATOM_ENTERED)
	..()

/datum/bot_scenario/mining/goliath_fighting/ready_shot
	name = "miner: a goliath five tiles off and the accelerator ready, it steps in to the bolt's range and hits it"
	desc = "A goliath five tiles off that has just hit the miner, and a loaded kinetic accelerator. The bolt goes three tiles, and the miner used to fire from where it stood and hit nothing: it steps in to three and the goliath is hurt inside six seconds."
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)
	layout = list(
		"#####################",
		"#...................#",
		"#...................#",
		"#.......B....y......#",
		"#...................#",
		"#...................#",
		"#####################")

/datum/bot_scenario/mining/goliath_fighting/ready_shot/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started_at)
		start_fight()
		return BOT_GYM_PENDING
	if(goliath.health < goliath.maxHealth)
		return BOT_GYM_PASS
	if(world.time > started_at + 6 SECONDS)
		fail_reason = "the goliath's not been scratched six seconds on, [get_dist(bot, goliath)] tiles off"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// bm_early run1: a miner hurt to 74 health set off for a first-aid kit across Lavaland by a route that went by a goliath at three tiles, was
/// grabbed and beaten to death on the way. Routes keep three tiles clear of a conscious goliath now (bot_hazards.dm).
/datum/bot_scenario/mining/goliath_route
	name = "miner: the straight way past a goliath is three tiles from it, so it goes round"
	desc = "A hall with a goliath in the middle of it, its AI off, and the miner sent to the far end. The direct route goes right by the goliath; there's room to go round at four tiles. It never comes nearer than three."
	time_limit = 40 SECONDS
	layout = list(
		"###########################",
		"#.........................#",
		"#.........................#",
		"#.........................#",
		"#.........................#",
		"#B.........y............T.#",
		"#.........................#",
		"#.........................#",
		"#.........................#",
		"#.........................#",
		"###########################")
	var/mob/living/simple_animal/hostile/asteroid/goliath/goliath
	var/closest = 99

/datum/bot_scenario/mining/goliath_route/setup()
	..()
	goliath = new(first_marker("y"))
	goliath.toggle_ai(AI_OFF)
	bot_refresh_hazards() //the hazard map is redrawn every few seconds; the route's planned before the next

/datum/bot_scenario/mining/goliath_route/make_goal()
	var/datum/bot_goal/walk_up_to/G = new(first_marker("T"))
	return G

/datum/bot_scenario/mining/goliath_route/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	closest = min(closest, get_dist(bot, goliath))
	if(closest < 3)
		fail_reason = "went by the goliath at [closest] tiles"
		return BOT_GYM_FAIL
	return get_dist(bot, first_marker("T")) <= 1 ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// bm_final: a miner that never dressed, and a miner held by a tentacle it walked on to
// ---------------------------------------------------------------------------------------------

/// bm_final run11: a miner that had picked up a welder, a crowbar and a first-aid kit on its way to its locker had a full bag, the webbing on
/// its belt and a crowbar in a pocket. "dress_for_lavaland" failed on the spot four times, with the mask on and the tank in the survival box,
/// and it sat in the dock for the rest of the shift. The tank goes in a pocket, and what was there goes in the webbing, or on the floor.
/datum/bot_scenario/miner_full_kit
	name = "mining: a miner with a full bag and a crowbar in its pocket still puts its tank on, the crowbar going in the webbing"
	desc = "A miner with its mask on, the survival box (and the tank in it) in a bag that's full, the explorer's webbing on its belt with room in it, and a pocket crowbar and the ore satchel in its pockets. It makes room for the tank in a pocket: the crowbar into the webbing."
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#######")
	/// The webbing is full too: the crowbar can't go anywhere, and is left on the floor
	var/webbing_full = FALSE

/datum/bot_scenario/miner_full_kit/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	for(var/slot in list(ITEM_SLOT_BELT, ITEM_SLOT_BACK, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
		var/obj/item/old = bot.get_item_by_slot(slot)
		if(old)
			qdel(old)
	var/obj/item/storage/belt/mining/webbing = new(bot)
	bot.equip_to_slot_or_del(webbing, ITEM_SLOT_BELT)
	if(webbing_full)
		fill_with_flashlights(webbing)
	var/obj/item/storage/backpack/explorer/pack = new(bot)
	bot.equip_to_slot_or_del(pack, ITEM_SLOT_BACK)
	var/obj/item/storage/box/survival_mining/box = new(bot)
	for(var/obj/item/tank/internals/spare_tank in box)
		qdel(spare_tank) //the box has its own: the one under test is the one put in it here
	new /obj/item/tank/internals/emergency_oxygen(box)
	SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, box, null, TRUE)
	fill_with_flashlights(pack)
	bot.equip_to_slot_or_del(new /obj/item/crowbar/red(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/storage/bag/ore(bot), ITEM_SLOT_RPOCKET)
	ADD_TRAIT(bot, TRAIT_NOBREATH, "bot gym")

/// Flashlights in till it takes no more, then whatever's smaller.
/datum/bot_scenario/miner_full_kit/proc/fill_with_flashlights(obj/item/storage/S)
	for(var/i in 1 to 40)
		var/obj/item/filler = new /obj/item/flashlight(bot)
		if(!SEND_SIGNAL(S, COMSIG_TRY_STORAGE_INSERT, filler, null, TRUE))
			qdel(filler)
			break
	for(var/i in 1 to 40)
		var/obj/item/filler = new /obj/item/pen(bot)
		if(!SEND_SIGNAL(S, COMSIG_TRY_STORAGE_INSERT, filler, null, TRUE))
			qdel(filler)
			break

/datum/bot_scenario/miner_full_kit/make_goal()
	return new /datum/bot_goal/dress_for_lavaland()

/datum/bot_scenario/miner_full_kit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.ready_for_lavaland())
		if(!webbing_full && !(locate(/obj/item/crowbar) in bot.belt))
			fail_reason = "dressed, but the crowbar isn't in the webbing"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/miner_full_kit/webbing_full
	name = "mining: a miner with a full bag and a full webbing puts its tank on in a pocket, leaving the crowbar on the floor"
	desc = "The same, and the webbing is full as well. A tank to breathe from is worth more than a crowbar: it goes in the pocket and the crowbar on the floor."
	webbing_full = TRUE

/// bm_final run2: a miner dodged a goliath's tentacle, and the walk to its seam took it straight on to the one beside it, where it stood to
/// dig. A tentacle holds whoever's on it a second after it shows, not whoever walks through.
/datum/bot_scenario/mining/tentacle_ahead
	name = "miner: a goliath's tentacle showing where it's going to stand, it waits for it to let go and isn't held"
	desc = "A one-tile-wide tunnel and the miner sent to a spot in it, with a tentacle up on that very spot just as it sets off, as the goliath's attack leaves them for a second. It waits for the tentacle to go and then goes on to it: never stunned."
	time_limit = 20 SECONDS
	layout = list(
		"##############",
		"#B.........k.#",
		"##############")
	var/placed_at
	/// How far off the miner was when it went up (two, unless the watch was late)
	var/placed_dist

/datum/bot_scenario/mining/tentacle_ahead/post_spawn()
	..()
	// From the spawn: started at the first check(), which in a full gym's crowd came after the miner had got there, and the tentacle went up
	// under it (3 of the night's 4 latest full gyms, night 2026-12-06)
	watch()

/datum/bot_scenario/mining/tentacle_ahead/make_goal()
	var/datum/bot_goal/gym_reach/G = new
	G.target = first_marker("k")
	return G

/// Looked at every decisecond: the tentacle goes up on the tile as the miner gets within two of it, already wiggling, a third of a second from
/// grabbing: the one beside a tentacle it had just dodged was that (bm_final run2). A once-a-second look would miss the moment.
/datum/bot_scenario/mining/tentacle_ahead/proc/watch()
	if(placed_at || !bot || QDELETED(bot))
		return
	var/turf/spot = first_marker("k")
	if(get_dist(bot, spot) <= 2)
		placed_at = world.time
		placed_dist = get_dist(bot, spot)
		var/obj/effect/temp_visual/goliath_tentacle/tentacle = new(spot)
		tentacle.tripanim()
		return
	addtimer(CALLBACK(src, PROC_REF(watch)), 1)

/datum/bot_scenario/mining/tentacle_ahead/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!placed_at)
		return BOT_GYM_PENDING
	if(bot.IsStun() || bot.getBruteLoss() > 0)
		fail_reason = "held by the tentacle it stood on: [bot.IsStun() ? "stunned" : "not stunned"], [round(bot.getBruteLoss())] brute"
		if(placed_dist < 2)
			fail_reason = "SETUP: the tentacle went up with the miner [placed_dist] off, not two (nothing tested): [fail_reason]"
		return BOT_GYM_FAIL
	// Judged after the tentacle's had its second, not the moment it's stood on
	if(world.time < placed_at + 3 SECONDS)
		return BOT_GYM_PENDING
	return get_turf(bot) == first_marker("k") ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A janitor's rounds (goals/janitor.dm start_janitor_patrol())
// ---------------------------------------------------------------------------------------------

/// bm_final: with 73c218bd the janitor knew only of what it had seen or been radioed about, and one in twelve shifts mopped five tiles in
/// all, two more finished the first dozen minutes' worth late. A janitor goes round the halls and departments looking, as part of the job.
/datum/bot_scenario/janitor_patrol
	name = "janitor: with no stain in sight it goes round the halls and finds the first one within a couple of minutes"
	desc = "A hall in two parts with a wall between and a stain at the far end of the second, out of sight of the janitor and unknown to it. Nobody's called it. It goes round looking, and has the stain picked for mopping inside two minutes."
	job = "Janitor"
	time_limit = 120 SECONDS
	strict_mess = TRUE
	layout = list(
		"########################################",
		"#B.........#...........................#",
		"#..........#...........................#",
		"#..........#...........................#",
		"#......................................#",
		"#..........#...........................#",
		"#..........#...........................#",
		"#..........#.........................s.#",
		"########################################")
	var/obj/effect/decal/cleanable/blood/stain

/datum/bot_scenario/janitor_patrol/setup()
	stain = new /obj/effect/decal/cleanable/blood/splatter(first_marker("s"))
	// A mop and a bucket of water at its feet: a janitor with nothing to clean with goes on no rounds for stains (goals/janitor.dm start_janitor_patrol(), bm8)
	new /obj/item/mop(first_marker("B"))
	var/obj/item/reagent_containers/glass/bucket/pail = new(first_marker("B"))
	pail.reagents.add_reagent(/datum/reagent/water, 50)

/datum/bot_scenario/janitor_patrol/make_goal()
	return null

/datum/bot_scenario/janitor_patrol/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(stain) || istype(brain.current_goal, /datum/bot_goal/mop_mess) || brain.pick_mess() == stain)
		return BOT_GYM_PASS
	// The duty's own tick, which comes every few seconds on a station
	if(!(brain.state == BOT_STATE_GOAL && brain.current_goal))
		var/datum/bot_duty/janitor/duty = bot_duty_of(/datum/bot_duty/janitor)
		duty.try_start(brain)
	return BOT_GYM_PENDING

// Coordinator, 2026-11-21: audit batch bm_final3 run8. A miner on Lavaland with its emergency tank at 406 kPa set off for the base's canister,
// dropped it the same second for "sheltering from the storm can't wait", and again every second after, until the tank was empty and it
// suffocated. Lavaland, so the station's own map: MAP=hippiestation tools/bot_gym/run_bot_gym.sh "tank running low in an ash storm" 1
/datum/bot_scenario/storm_refill
	name = "lavaland: its tank running low in an ash storm, it goes on to the base's canister and isn't pulled off it for cover"
	desc = "A miner out on Lavaland, a few tiles from the base, its emergency tank low, as an ash storm starts. It walks in to the base's oxygen canister to refill: going for air isn't dropped for the storm, and the canister is under the base's roof anyway."
	job = "Shaft Miner"
	time_limit = 60 SECONDS
	station_wide = TRUE //Lavaland's own weather and the base's canister
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/obj/machinery/portable_atmospherics/canister/can
	var/turf/open/outside
	var/datum/weather/ash_storm/storm
	var/obj/item/tank/internals/emergency_oxygen/tank

/datum/bot_scenario/storm_refill/setup()
	for(var/obj/machinery/portable_atmospherics/canister/oxygen/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister/oxygen))
		var/area/A = get_area(C)
		if(QDELETED(C) || !is_mining_level(C.z) || A.outdoors || C.connected_port)
			continue
		for(var/turf/open/T in range(10, C))
			var/area/out = T.loc
			if(out.outdoors && !istype(T, /turf/open/lava) && !is_blocked_turf(T, TRUE) && get_dist(T, C) >= 5)
				outside = T
				break
		if(outside)
			can = C
			break
	if(!can)
		not_applicable = TRUE //a map with no Lavaland base canister (the testbench)

/datum/bot_scenario/storm_refill/make_goal()
	if(not_applicable)
		return null
	return new /datum/bot_goal/refill_internals()

/datum/bot_scenario/storm_refill/post_spawn()
	if(not_applicable)
		return
	give_job_id(list(ACCESS_MAINT_TUNNELS, ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_CARGO, ACCESS_MAILSORTING))
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	tank = new(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)
	tank.air_contents.remove_ratio(0.7)
	bot.internal = tank
	bot.forceMove(outside)
	brain.gym_duties = list(/datum/bot_duty/shelter_from_storm) //the storm may interrupt it, as it does any bot out there
	storm = new(list(can.z))
	storm.telegraph() //the start of it: thirty seconds before the ash itself, and it counts as the storm coming (bot_storm_over())
	log_line("out at [bot_coord(outside)] with [round(tank.air_contents.return_pressure())] kPa, the canister at [bot_coord(can)], the storm coming")

/datum/bot_scenario/storm_refill/check()
	if(not_applicable)
		log_line("no Lavaland base canister on this map: not applicable")
		return BOT_GYM_PASS
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/shelter_from_storm))
		fail_reason = "dropped going for air for the storm"
		return BOT_GYM_FAIL
	if(get_dist(bot, can) <= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_refill/release_run()
	if(storm)
		storm.end()
		storm = null
	. = ..()

// Bot Shift night2 run4, Ollie Strand: running from a goliath that had it at 40 health, a miner dropped the run for the ash storm and was
// grabbed by the goliath's tentacles where it stood. It needs Lavaland, which the station's own map has:
// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "with a goliath close by" 1
/datum/bot_scenario/storm_beast_close
	name = "lavaland: an ash storm doesn't pull a miner off what it's at with a goliath close by, and does once the goliath's dead"
	desc = "A miner out on Lavaland as an ash storm starts, a goliath three tiles off. The storm's call to shelter waits while the goliath's there. With it dead, the storm calls the miner in."
	job = "Shaft Miner"
	time_limit = 15 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/not_applicable
	var/turf/open/outside
	var/turf/open/beast_at
	var/datum/weather/ash_storm/storm
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast
	var/beast_killed = FALSE
	var/beast_dist = 3
	/// The goliath's after the miner
	var/after_it = FALSE

/// Kit Brannigan's death (Bot Shift batch real_b79_miner run4): a goliath seven tiles off and after it, the storm pulled the miner off its run
/// every time the goliath was past five tiles, and the run took it back every time the goliath hit it, every 0.4 s. Run by name:
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "seven tiles off and after it" 1
/datum/bot_scenario/storm_beast_close/far
	name = "lavaland: an ash storm doesn't pull a miner off what it's at with a goliath seven tiles off and after it"
	desc = "As the goliath case, the goliath seven tiles off and after the miner: a goliath's tentacles reach that far."
	beast_dist = 7
	after_it = TRUE

/datum/bot_scenario/storm_beast_close/setup()
	for(var/obj/machinery/portable_atmospherics/canister/oxygen/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister/oxygen))
		var/area/A = get_area(C)
		if(QDELETED(C) || !is_mining_level(C.z) || A.outdoors || C.connected_port)
			continue
		for(var/turf/open/T in range(12, C))
			if(get_dist(T, C) < 6 || !open_ground(T))
				continue
			for(var/turf/open/B in range(beast_dist, T))
				if(get_dist(B, T) == beast_dist && open_ground(B))
					beast_at = B
					break
			if(beast_at)
				outside = T
				break
		if(outside)
			break
	if(!outside)
		not_applicable = TRUE //a map with no Lavaland base canister (the testbench)

/datum/bot_scenario/storm_beast_close/proc/open_ground(turf/open/T)
	var/area/A = T.loc
	return A.outdoors && !istype(T, /turf/open/lava) && !istype(T, /turf/open/chasm) && !is_blocked_turf(T, TRUE)

/datum/bot_scenario/storm_beast_close/make_goal()
	return null

/datum/bot_scenario/storm_beast_close/post_spawn()
	if(not_applicable)
		return
	bot.forceMove(outside)
	beast = new(beast_at)
	beast.toggle_ai(AI_OFF)
	if(after_it)
		beast.target = bot
	storm = new(list(outside.z))
	storm.telegraph() //thirty seconds before the ash, and it counts as the storm coming (bot_storm_over())
	log_line("out at [bot_coord(outside)], a goliath at [bot_coord(beast_at)], the storm coming")

/datum/bot_scenario/storm_beast_close/check()
	if(not_applicable)
		log_line("no Lavaland base canister on this map: not applicable")
		return BOT_GYM_PASS
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 1 SECONDS)
		return BOT_GYM_PENDING
	var/datum/bot_duty/shelter_from_storm/duty = bot_duty_of(/datum/bot_duty/shelter_from_storm)
	if(!beast_killed)
		if(duty.should_interrupt(brain))
			fail_reason = "the storm would pull it off what it's at with the goliath [get_dist(bot, beast)] tiles off"
			return BOT_GYM_FAIL
		beast.death()
		beast_killed = TRUE
		log_line("the storm waits with the goliath there; the goliath dead now")
		return BOT_GYM_PENDING
	if(!duty.should_interrupt(brain))
		fail_reason = "with the goliath dead, the storm still doesn't call it in (this proves nothing)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/storm_beast_close/release_run()
	if(storm)
		storm.end()
		storm = null
	if(!QDELETED(beast))
		qdel(beast)
	. = ..()

/// The arena's shelter: under a roof, lit, and powered
/area/survivalpod/bot_gym_shelter
	name = "Gym Shelter"
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/// Bot Shift night4 run9, Ash Kowalski: in its capsule shelter through an ash storm, hurt by a goliath that had got in, it ran out of the door
/// into the storm and burned to death in seconds (storm_keeps_me_in(), goals/mining.dm). q the shelter, the rest out under the sky.
/datum/bot_scenario/storm_shelter_beast
	name = "lavaland: hurt in its shelter in an ash storm by a beast that got in, it doesn't run out into the storm"
	desc = "A miner at 45 health in a shelter with its door open, an ash storm blowing outside and a goliath two tiles off inside. Hurt that badly it would run, but every way out is into the storm: it stays under the roof and fights."
	job = "Shaft Miner"
	time_limit = 12 SECONDS
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	// The storm covers the gym's whole level, every arena on it. Named apart from the goliath cases: run with them, the storm stopped the
	// one that cuts a goliath's hide off (try_goliath_plates() waits a storm out)
	station_wide = TRUE
	layout = list(
		"#################",
		"#qqqqq#.........#",
		"#qKqBq..........#",
		"#qqqqq#.........#",
		"#################")
	var/area/survivalpod/bot_gym_shelter/shelter
	var/datum/weather/ash_storm/storm
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast

/datum/bot_scenario/storm_shelter_beast/make_goal()
	return null

/datum/bot_scenario/storm_shelter_beast/setup()
	arena_area.outdoors = TRUE
	shelter = new
	for(var/turf/T as anything in markers["q"] + markers["B"] + markers["K"])
		var/area/old_area = T.loc
		old_area.contents -= T
		shelter.contents += T
		T.change_area(old_area, shelter)
	var/turf/start = first_marker("B")
	storm = new(list(start.z))
	storm.stage = MAIN_STAGE
	SSweather.processing += storm

/datum/bot_scenario/storm_shelter_beast/post_spawn()
	for(var/i in 1 to 40) //a few at a time till it's there: the server's damage multiplier takes a share off each blow
		if(bot.health <= 45)
			break
		bot.adjustBruteLoss(min(5, bot.health - 45))
	log_line("at [bot.health] health")
	beast = new(first_marker("K"))
	beast.toggle_ai(AI_OFF) //it's the run that's tried here, not the fight
	beast.target = bot

/datum/bot_scenario/storm_shelter_beast/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/area/A = get_area(bot)
	if(A?.outdoors)
		fail_reason = "out of the shelter into the storm at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	if(world.time < start_time + 10 SECONDS)
		return BOT_GYM_PENDING
	if(!bot_transcript_said("getting away from"))
		fail_reason = "never tried to run (nothing tested)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/storm_shelter_beast/release_run()
	if(storm)
		SSweather.processing -= storm
		storm.stage = END_STAGE
		QDEL_NULL(storm)
	if(!QDELETED(beast))
		qdel(beast)
	return ..()

// Coordinator, 2026-11-21: audit batch bm_final3 run2. Lavaland sends a hurt miner home (time_to_head_back()), and the station sent it straight
// back down: 31 shuttle trips there and back, two seconds apart, for one miner at 24-35 health, who suffocated aboard.
/datum/bot_scenario/hurt_miner_stays_up
	name = "mining: a miner too hurt for the mine, up at the station, doesn't set off down to it again"
	desc = "A Shaft Miner at the station at 40% health, the mining round's next look due. It goes for healing (or nothing), not off on a mining errand: no shuttle ride down, no fetching its kit for the trip."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/looked = FALSE
	var/took

/datum/bot_scenario/hurt_miner_stays_up/make_goal()
	return null

/datum/bot_scenario/hurt_miner_stays_up/post_spawn()
	var/turf/station_floor
	var/list/station_zs = SSmapping.levels_by_trait(ZTRAIT_STATION)
	if(length(station_zs))
		for(var/turf/open/floor/T in block(locate(1, 1, station_zs[1]), locate(world.maxx, world.maxy, station_zs[1])))
			if(!is_blocked_turf(T, TRUE) && T.air && T.air.return_pressure() > 90)
				station_floor = T
				break
	if(station_floor)
		bot.forceMove(station_floor)
	bot.adjustBruteLoss(bot.maxHealth * 0.7)
	brain.bot_traitor = TRUE //only so that it isn't taken for the mech miner (is_mech_miner()): the miner on foot is the one that rode it
	// Everything for the trip down, so that nothing but its health stands in the way of the ride
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_BELT)
	bot.equip_to_slot_or_del(new /obj/item/storage/backpack/explorer(bot), ITEM_SLOT_BACK)
	bot.put_in_hands(new /obj/item/pickaxe(bot))
	bot.put_in_hands(new /obj/item/gun/energy/kinetic_accelerator(bot))
	bot.equip_to_slot_or_del(new /obj/item/t_scanner/adv_mining_scanner(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/survivalcapsule(bot), ITEM_SLOT_RPOCKET)
	log_line("at [bot_coord(bot)], health [bot.health] of [bot.maxHealth]")

/datum/bot_scenario/hurt_miner_stays_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!looked)
		looked = TRUE
		if(!is_station_level(bot.z))
			fail_reason = "setup: no station floor to stand it on"
			return BOT_GYM_FAIL
		var/datum/bot_duty/mining/duty = bot_duty_of(/datum/bot_duty/mining)
		log_line("the mining round's look returned [duty.try_start(brain)]")
	var/static/list/mining_errands = list(/datum/bot_goal/ride_mining_shuttle, /datum/bot_goal/acquire_item_type, /datum/bot_goal/dress_for_lavaland)
	var/datum/bot_goal/G = brain.current_goal
	if(G && is_type_in_list(G, mining_errands))
		fail_reason = "set off on a mining errand at [bot.health] health: [G.type]"
		return BOT_GYM_FAIL
	for(var/line in transcript) //one taken on and over within the tick shows only in its log
		if(findtext(line, "for /datum/bot_goal/ride_mining_shuttle") || findtext(line, "for /datum/bot_goal/dress_for_lavaland"))
			fail_reason = "set off on a mining errand at [bot.health] health: [line]"
			return BOT_GYM_FAIL
	return world.time > start_time + 3 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift night5 run12, Noel Abernathy: out on Lavaland in the dark, a watcher two tiles off was out of the miner's sight (a dark tile
/// further off than its eyes see in the dark). Each look either walked it to where it last saw the watcher, into its claws, or stepped it
/// back while the accelerator recharged, and it fired once in fifteen seconds before it was clawed down. Here the arena has real lighting
/// and no light in it. Letters: y the watcher.
/datum/bot_scenario/mining/watcher_in_the_dark
	name = "miner: a watcher at it in the dark, it keeps shooting it with the accelerator"
	desc = "The arena is dark (real lighting, no lamp). A watcher two tiles off, its AI off and too tough to kill, keeps hitting the miner. The miner has its accelerator in hand and fires at it three times or more in fifteen seconds (four on a quiet server, none before)."
	time_limit = 15 SECONDS
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)
	layout = list(
		"#####################",
		"#...................#",
		"#...................#",
		"#.......B.y.........#",
		"#...................#",
		"#...................#",
		"#####################")
	var/mob/living/simple_animal/hostile/asteroid/basilisk/watcher/beast
	var/next_blow = 0

/datum/bot_scenario/mining/watcher_in_the_dark/setup()
	..()
	arena_area.set_dynamic_lighting(DYNAMIC_LIGHTING_ENABLED)
	arena_area.luminosity = 0 //as an area that needs power has it (area/Initialize()), Lavaland's among them. At 1 the whole arena is lit to view().
	beast = new(first_marker("y"))
	beast.toggle_ai(AI_OFF)
	beast.maxHealth = 5000
	beast.health = 5000

/datum/bot_scenario/mining/watcher_in_the_dark/make_goal()
	return null

/// Its blows, every two seconds, as a watcher at it gives them
/datum/bot_scenario/mining/watcher_in_the_dark/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time >= next_blow)
		if(!next_blow)
			log_line("the watcher [brain.can_see_target(beast) ? "in sight" : "out of sight"] in the dark, [get_dist(bot, beast)] tiles off")
		next_blow = world.time + 2 SECONDS
		brain.on_attacked(beast, "attacked", null)
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/watcher_in_the_dark/on_timeout()
	var/shots = 0
	for(var/line in transcript)
		if(findtext(line, "firing the proto-kinetic accelerator at the watcher") || findtext(line, "firing the proto-kinetic accelerator back"))
			shots++
	log_line("[shots] shots at the watcher, its health [beast.health]")
	if(shots >= 3)
		return BOT_GYM_PASS
	fail_reason = "[shots] shots at the watcher in fifteen seconds"
	return BOT_GYM_FAIL

/datum/bot_scenario/mining/watcher_in_the_dark/release_run()
	if(!QDELETED(beast))
		qdel(beast)
	return ..()

/// Bot Shift night6 run1, Corey Ishikawa: the accelerator ready and a goliath five tiles off, it stepped in for its shot on to lava, twice,
/// and burned to death rolling there. Letters: l lava, g the goliath (its AI off, hitting it from where it stands, as on_attacked()).
/datum/bot_scenario/mining/no_step_into_lava
	name = "miner: a goliath across lava, it doesn't step in on to the lava for its shot"
	desc = "A one-wide strip with lava between the miner and a goliath five tiles off. The miner has its accelerator ready and the goliath's at it. It doesn't step on to the lava to get within three tiles."
	time_limit = 10 SECONDS
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)
	layout = list(
		"#########",
		"#.B.ll.g#",
		"#########")
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast
	var/next_blow = 0

/datum/bot_scenario/mining/no_step_into_lava/setup()
	..()
	for(var/turf/T in markers["l"])
		T.ChangeTurf(/turf/open/lava/smooth)
	beast = new(first_marker("g"))
	beast.toggle_ai(AI_OFF)
	beast.maxHealth = 5000
	beast.health = 5000

/datum/bot_scenario/mining/no_step_into_lava/make_goal()
	return null

/datum/bot_scenario/mining/no_step_into_lava/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(get_turf(bot), /turf/open/lava))
		fail_reason = "stepped on to the lava, [get_dist(bot, beast)] tiles from the goliath"
		return BOT_GYM_FAIL
	if(world.time >= next_blow)
		next_blow = world.time + 2 SECONDS
		brain.on_attacked(beast, "attacked", null)
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/no_step_into_lava/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/mining/no_step_into_lava/release_run()
	if(!QDELETED(beast))
		qdel(beast)
	return ..()

/// Bot Shift night6: 35 of 127 accelerator shots from three tiles off missed. The bolt flies three tiles in a straight line, and a goliath
/// three across and three up is more than four tiles off. The bot counted that as three and fired from there.
/datum/bot_scenario/mining/bolt_reach_diagonal
	name = "miner: a goliath three tiles off on the diagonal, it gets where its shots land"
	desc = "A goliath in the far corner of a small room from a miner with its accelerator charged, three across and three up. The bolt stops short of it from there. The goliath takes three hits, and no shot falls short."
	time_limit = 20 SECONDS
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)
	layout = list(
		"######",
		"#...g#",
		"#....#",
		"#....#",
		"#B...#",
		"######")
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast
	var/next_blow = 0
	var/hits = 0
	var/last_health = 5000
	/// How many shots were fired by the last look
	var/shots_before = 0

/datum/bot_scenario/mining/bolt_reach_diagonal/setup()
	..()
	beast = new(first_marker("g"))
	beast.toggle_ai(AI_OFF)
	beast.maxHealth = 5000
	beast.health = 5000

/datum/bot_scenario/mining/bolt_reach_diagonal/post_spawn()
	var/obj/item/gun/energy/kinetic_accelerator/KA = locate() in bot.held_items
	KA?.reload()

/datum/bot_scenario/mining/bolt_reach_diagonal/proc/shots()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "firing the proto-kinetic accelerator at the goliath"))
			.++

/datum/bot_scenario/mining/bolt_reach_diagonal/make_goal()
	return null

/datum/bot_scenario/mining/bolt_reach_diagonal/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// A bolt every second and a half at most, and this looks once a second. One fired since the last look can still be flying
	if(beast.health < last_health)
		hits++
		last_health = beast.health
	var/missed = shots_before - hits
	shots_before = shots()
	if(missed >= 1)
		fail_reason = "[missed] shots fell short, [hits] hit, the miner [abs(bot.x - beast.x)] across and [abs(bot.y - beast.y)] up from it"
		return BOT_GYM_FAIL
	if(hits >= 3)
		log_line("[hits] hits and [missed] short")
		return BOT_GYM_PASS
	if(world.time >= next_blow)
		next_blow = world.time + 2 SECONDS
		brain.on_attacked(beast, "attacked", null)
	return BOT_GYM_PENDING

/datum/bot_scenario/mining/bolt_reach_diagonal/on_timeout()
	fail_reason = "[hits] hits in 20 seconds, [shots() - hits] short"
	return BOT_GYM_FAIL

/datum/bot_scenario/mining/bolt_reach_diagonal/release_run()
	if(!QDELETED(beast))
		qdel(beast)
	return ..()

/// Harper Nwosu's death (Bot Shift batch hood_sweep3 run1): waiting an ash storm out in the outpost, she strolled out of its dock door, the
/// shuttle docked behind her and walled her into the rock, and the storm burned her to death. Run by name:
/// tools/bot_gym/run_bot_gym.sh "its strolls keep under the roof" 1
/datum/bot_scenario/storm_stroll_stays_in
	name = "lavaland: idle in the outpost in an ash storm, its strolls keep under the roof"
	desc = "A miner with nothing to do in a room whose door is open on a wide stretch of ground, an ash storm blowing. Fifteen strolls are picked for it, and every one is in the room, none out under the sky."
	job = "Shaft Miner"
	station_wide = TRUE
	lavaland_stand_in = TRUE
	time_limit = 30 SECONDS
	layout = list(
		"#########################",
		"#qqqq#..................#",
		"#qBqq...................#",
		"#qqqq#..................#",
		"#########################")
	var/area/survivalpod/bot_gym_shelter/shelter
	var/datum/weather/ash_storm/storm
	var/picks = 0
	var/next_pick = 0

/datum/bot_scenario/storm_stroll_stays_in/make_goal()
	return null

/datum/bot_scenario/storm_stroll_stays_in/setup()
	arena_area.outdoors = TRUE
	shelter = new
	for(var/turf/T as anything in markers["q"] + markers["B"])
		var/area/old_area = T.loc
		old_area.contents -= T
		shelter.contents += T
		T.change_area(old_area, shelter)
	var/turf/start = first_marker("B")
	storm = new(list(start.z))
	storm.stage = MAIN_STAGE
	SSweather.processing += storm

/datum/bot_scenario/storm_stroll_stays_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/area/A = get_area(bot)
	if(A?.outdoors)
		fail_reason = "strolled out into the storm at [bot_coord(get_turf(bot))]"
		return BOT_GYM_FAIL
	if(picks >= 15)
		return BOT_GYM_PASS
	if(world.time < next_pick)
		return BOT_GYM_PENDING
	// A stroll picked every half second, as when it has nothing on: the picks are what's tried, not the walks
	next_pick = world.time + 5
	brain.stop_pursuit()
	brain.wander_retry_count = 12
	brain.try_next_wander_candidate()
	var/turf/T = brain.pursue_target
	if(!isturf(T))
		return BOT_GYM_PENDING
	picks++
	if(get_area(T) != shelter)
		fail_reason = "picked a stroll out under the sky at [bot_coord(T)] (pick [picks])"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_stroll_stays_in/release_run()
	if(storm)
		SSweather.processing -= storm
		storm.stage = END_STAGE
		QDEL_NULL(storm)
	return ..()

/// Harper Nwosu's death again: walled in, the shuttle's hull a step away was the roof near enough not to pop the capsule for, and she never got
/// under it. Now a walk for a roof that finds no way in lets the capsule out. Run by name:
/// tools/bot_gym/run_bot_gym.sh "a roof beside it it can't get into" 1
/datum/bot_scenario/storm_walled_in_capsule
	name = "lavaland: walled into the rock in an ash storm, a roof beside it it can't get into, it pops its capsule"
	desc = "A miner in a pocket of open ground in an ash storm, a room on the far side of a wall with no door. It finds no way into the room and pops its capsule."
	job = "Shaft Miner"
	station_wide = TRUE
	lavaland_stand_in = TRUE
	time_limit = 40 SECONDS
	blast_margin = 3
	layout = list(
		"#################",
		"#.........#qqqqq#",
		"#.........#qqqqq#",
		"#.........#qqqqq#",
		"#....B....#qqqqq#",
		"#.........#qqqqq#",
		"#.........#qqqqq#",
		"#.........#qqqqq#",
		"#.........#qqqqq#",
		"#################")
	var/area/survivalpod/bot_gym_shelter/shelter
	var/datum/weather/ash_storm/storm
	var/obj/item/survivalcapsule/capsule

/datum/bot_scenario/storm_walled_in_capsule/make_goal()
	return null

/datum/bot_scenario/storm_walled_in_capsule/setup()
	arena_area.outdoors = TRUE
	shelter = new
	for(var/turf/T as anything in markers["q"])
		var/area/old_area = T.loc
		old_area.contents -= T
		shelter.contents += T
		T.change_area(old_area, shelter)
	var/turf/start = first_marker("B")
	storm = new(list(start.z))
	storm.stage = MAIN_STAGE
	SSweather.processing += storm

/datum/bot_scenario/storm_walled_in_capsule/post_spawn()
	capsule = new(bot)
	capsule.can_use_on_station = TRUE //the arenas aren't on the mining level, and off it a capsule only opens emagged
	bot.equip_to_slot_or_del(capsule, ITEM_SLOT_LPOCKET)
	brain.gym_scripted = FALSE

/datum/bot_scenario/storm_walled_in_capsule/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(capsule) || capsule.used)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_walled_in_capsule/on_timeout()
	fail_reason = "never popped the capsule"
	return BOT_GYM_FAIL

/datum/bot_scenario/storm_walled_in_capsule/release_run()
	if(storm)
		SSweather.processing -= storm
		storm.stage = END_STAGE
		QDEL_NULL(storm)
	if(!QDELETED(capsule))
		qdel(capsule)
	return ..()

/// Walled in by lava in an ash storm with a jaunter and no capsule. The outpost a few tiles off meant no jaunt, and the miner gave the walk
/// up thirty times till the ash burned it to death (Bot Shift batch real_b89_drake run3, Charlie Vasquez). Run by name:
/// tools/bot_gym/run_bot_gym.sh "it jaunts home" 1
/datum/bot_scenario/storm_walled_in_capsule/jaunter
	name = "lavaland: walled in by lava in an ash storm, a roof beside it it can't get into and a jaunter in its bag, it jaunts home"
	desc = "As the capsule case, with lava all round it where the walls were and a jaunter in place of the capsule. It finds no way into the room and jaunts out."
	layout = list(
		"#################",
		"#llllllllll#qqqqq#",
		"#l........l#qqqqq#",
		"#l........l#qqqqq#",
		"#l...B....l#qqqqq#",
		"#l........l#qqqqq#",
		"#l........l#qqqqq#",
		"#l........l#qqqqq#",
		"#llllllllll#qqqqq#",
		"#################")
	var/obj/item/wormhole_jaunter/jaunter

/// A jaunter that goes off in the gym. The arenas are on a reserved level, where a real one won't work. Its wormhole goes to gym_far, or
/// nowhere if that's not set.
/obj/item/wormhole_jaunter/bot_gym
	var/turf/gym_far

/obj/item/wormhole_jaunter/bot_gym/turf_check(mob/user)
	return TRUE

/obj/item/wormhole_jaunter/bot_gym/get_destinations(mob/user)
	return gym_far ? list(gym_far) : list()

/datum/bot_scenario/storm_walled_in_capsule/jaunter/setup()
	. = ..()
	for(var/turf/T as anything in markers["l"])
		T.ChangeTurf(/turf/open/lava/smooth/lava_land_surface)

/datum/bot_scenario/storm_walled_in_capsule/jaunter/post_spawn()
	jaunter = new /obj/item/wormhole_jaunter/bot_gym(bot)
	bot.equip_to_slot_or_del(jaunter, ITEM_SLOT_LPOCKET)
	brain.gym_scripted = FALSE

/datum/bot_scenario/storm_walled_in_capsule/jaunter/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "jaunting out: the storm on me"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/storm_walled_in_capsule/jaunter/on_timeout()
	fail_reason = "never jaunted out"
	return BOT_GYM_FAIL

/// Micah Pemberton's death (Bot Shift batch real_b79_drake run2): she tagged along with a friend straight off the arrivals shuttle to
/// Lavaland, never went by the lockers, and the mining duty sent her out to the rock with a flashlight. A watcher killed her. Run by name:
/// tools/bot_gym/run_bot_gym.sh "no pick and no accelerator" 1
/datum/bot_scenario/lavaland_no_pick
	name = "lavaland: a miner in the outpost with no pick and no accelerator takes the pick lying in the room, not the rock"
	desc = "A miner dressed for Lavaland in a room of the outpost, with no pick and no accelerator, a pick on a table in the room and open ground outside. The mining duty's next look has it fetch the pick, and it never sets off to dig without one."
	job = "Shaft Miner"
	station_wide = TRUE
	lavaland_stand_in = TRUE
	time_limit = 30 SECONDS
	layout = list(
		"#########################",
		"#qqqqq#.................#",
		"#qBqkq..................#",
		"#qqqqq#.................#",
		"#########################")
	var/area/survivalpod/bot_gym_shelter/shelter
	var/obj/item/pickaxe/pick
	var/next_look = 0
	/// No pick in the room: it heads back up for one
	var/with_pick = TRUE

/datum/bot_scenario/lavaland_no_pick/make_goal()
	return null

/datum/bot_scenario/lavaland_no_pick/setup()
	arena_area.outdoors = TRUE
	shelter = new
	for(var/turf/T in markers["q"] + markers["B"] + markers["k"]) //typed loop skips the null from a layout with no "k"
		var/area/old_area = T.loc
		old_area.contents -= T
		shelter.contents += T
		T.change_area(old_area, shelter)
	if(with_pick)
		pick = new(first_marker("k"))
		bot_note_mapped(pick)

/datum/bot_scenario/lavaland_no_pick/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	var/obj/item/tank/internals/emergency_oxygen/tank = new(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_BELT)

/datum/bot_scenario/lavaland_no_pick/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/area/A = get_area(bot)
	if(A?.outdoors)
		fail_reason = "went out on to the open ground at [bot_coord(get_turf(bot))] with nothing to dig with"
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/mine_ore))
		fail_reason = "set off to dig with no pick and no accelerator"
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "for /datum/bot_goal/mine_ore"))
			fail_reason = "went looking for a rock face to dig with no pick and no accelerator"
			return BOT_GYM_FAIL
	if(with_pick && pick && pick.loc == bot)
		return BOT_GYM_PASS
	if(!with_pick)
		for(var/line in transcript)
			if(findtext(line, "heading back up: no pick or gun on me"))
				return BOT_GYM_PASS
	// The mining duty's look, as its round makes it whenever the miner has nothing on
	if(!brain.current_goal && world.time >= next_look)
		next_look = world.time + 1 SECONDS
		var/datum/bot_duty/mining/duty = bot_duty_of(/datum/bot_duty/mining)
		if(!duty)
			fail_reason = "no mining duty"
			return BOT_GYM_FAIL
		duty.try_start(brain)
	return BOT_GYM_PENDING

/datum/bot_scenario/lavaland_no_pick/none_about
	name = "lavaland: a miner in the outpost with no pick and no accelerator, and none about, heads back up for one"
	desc = "As the pick in the room, but there's no pick anywhere. It heads back up to the lockers, and never sets off to dig without one."
	with_pick = FALSE

/datum/bot_scenario/jaunter_kept
	name = "miner: hands full and the jaunter in one, it takes the can it's sent for and keeps the jaunter"
	desc = "A miner set its wormhole jaunter down at the station for a hot coco, never had a hand free to go back for it, and went down to Lavaland without it. An ash storm and a goliath had it there with no way out (Bot Shift batch real_b79_miner run4, Kit Brannigan). A miner with the jaunter in one hand, a satchel in the other and its bag and pockets full is sent for a can. The jaunter's still on it at the end."
	job = "Shaft Miner"
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B..k.#",
		"#######")
	var/obj/item/wormhole_jaunter/jaunter
	var/obj/item/can
	var/sent_at = 0

/datum/bot_scenario/jaunter_kept/make_goal()
	return null

/datum/bot_scenario/jaunter_kept/setup()
	can = new /obj/item/reagent_containers/food/drinks/soda_cans/cola(first_marker("k"))

/datum/bot_scenario/jaunter_kept/post_spawn()
	var/obj/item/storage/backpack = bot.get_item_by_slot(ITEM_SLOT_BACK)
	for(var/n in 1 to 40)
		var/obj/item/salt = new /obj/item/reagent_containers/food/condiment/saltshaker(bot)
		if(!backpack || !SEND_SIGNAL(backpack, COMSIG_TRY_STORAGE_INSERT, salt, null, TRUE))
			qdel(salt)
			break
	for(var/slot in list(ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_BELT))
		if(!bot.get_item_by_slot(slot))
			bot.equip_to_slot_or_del(new /obj/item/reagent_containers/food/condiment/saltshaker(bot), slot)
	for(var/obj/item/held in bot.held_items)
		qdel(held)
	// The jaunter in the hand in use, the one that's emptied for a pick-up
	jaunter = new(bot)
	bot.put_in_hands(jaunter)
	bot.put_in_hands(new /obj/item/storage/bag/ore(bot))
	if(bot.get_active_held_item() != jaunter)
		bot.swap_hand()

/datum/bot_scenario/jaunter_kept/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!sent_at)
		sent_at = world.time
		brain.assign_goal(new /datum/bot_goal/take_item/exact(can))
		return BOT_GYM_PENDING
	for(var/line in transcript)
		if(findtext(line, "setting [jaunter] down"))
			fail_reason = "set the jaunter down for the can"
			return BOT_GYM_FAIL
	if(QDELETED(jaunter) || !(jaunter in bot.GetAllContents()))
		fail_reason = "the jaunter's not on it"
		return BOT_GYM_FAIL
	if(can.loc == bot || world.time > sent_at + 10 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Vic Sorrento's death (Bot Shift batch real_b89_miner run2): three minutes off the shuttle it went stocking up for a crowbar eighty tiles
/// out on the wastes, past a legion tendril, and the legions killed it. Run by name: tools/bot_gym/run_bot_gym.sh "lying out on the wastes" 1
/datum/bot_scenario/lavaland_no_pick/stock_up
	name = "lavaland: a miner in the outpost doesn't go stocking up for a crowbar lying out on the wastes"
	desc = "A miner whose kit wants a crowbar, in a room of the outpost with a pick on it, and a crowbar out on the open ground. Its stocking up leaves that one be."
	layout = list(
		"#########################",
		"#qqqqq#.................#",
		"#qBqqq...............j..#",
		"#qqqqq#.................#",
		"#########################")
	var/obj/item/crowbar/crowbar
	var/asked_at = 0

/datum/bot_scenario/lavaland_no_pick/stock_up/setup()
	with_pick = FALSE
	. = ..()
	crowbar = new(first_marker("j")) //not "k": the room's own markers go under its roof
	bot_note_mapped(crowbar)

/datum/bot_scenario/lavaland_no_pick/stock_up/post_spawn()
	. = ..()
	bot.put_in_hands(new /obj/item/pickaxe(bot))
	brain.playstyle = BOT_STYLE_ROBUST

/datum/bot_scenario/lavaland_no_pick/stock_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "stocking up: after /obj/item/crowbar"))
			fail_reason = "set off for the crowbar out on the wastes"
			return BOT_GYM_FAIL
	if(!asked_at && world.time > start_time + 1 SECONDS)
		asked_at = world.time
		var/datum/bot_duty/stock_up/duty = bot_duty_of(/datum/bot_duty/stock_up)
		if(!duty)
			fail_reason = "no stocking up duty"
			return BOT_GYM_FAIL
		duty.try_start(brain)
	if(asked_at && world.time > asked_at + 5 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Jude Marlowe's death (Bot Shift batch real_b89_drake run1): set alight by a watcher with a goliath on it, it rolled, and the goliath held
/// it down and beat it to death on the floor. Run by name: tools/bot_gym/run_bot_gym.sh "doesn't roll on the floor" 1
/datum/bot_scenario/mining/goliath_fighting/alight
	name = "miner: alight with a goliath after it, it doesn't roll on the floor beside it"
	desc = "A miner with its accelerator, alight, and a goliath three tiles off coming for it. It fights or gets away; it doesn't stop, drop and roll while the goliath's after it."
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator)
	kit_backpack = list(/obj/item/pickaxe)
	time_limit = 10 SECONDS
	var/goliath_after_it = TRUE

/// Remy Thackeray's and Reese Tanaka's deaths the same way (Bot Shift batches real_b89_colossus run2, real_b89_bubblegum run1)
/datum/bot_scenario/mining/goliath_fighting/alight/not_yet
	name = "miner: alight with a goliath three tiles off that isn't after it yet, it doesn't roll on the floor beside it"
	desc = "As the goliath case, the goliath standing still and not after the miner yet. It doesn't stop, drop and roll with the goliath that close."
	goliath_after_it = FALSE

/datum/bot_scenario/mining/goliath_fighting/alight/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started_at)
		if(goliath_after_it)
			goliath.toggle_ai(AI_ON)
			goliath.GiveTarget(bot)
		bot.adjust_fire_stacks(5)
		bot.IgniteMob()
		start_fight()
		return BOT_GYM_PENDING
	if(goliath.stat == DEAD)
		return BOT_GYM_PASS
	for(var/line in transcript)
		if(findtext(line, "stop, drop and roll"))
			fail_reason = "rolled with the goliath [get_dist(bot, goliath)] tiles off"
			return BOT_GYM_FAIL
	if(world.time > started_at + 8 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift n1213a run4, Bailey Rourke: a miner with its kinetic accelerator in one hand and a bruise pack in the other set the accelerator down
/// to pick up a regenerative core, went straight back to its trek without it, and a goliath killed it. The hand is freed for the core the way
/// a wanted pick-up does it (make_room_for_item()).
/datum/bot_scenario/core_keeps_the_gun
	name = "lavaland: freeing a hand for a regenerative core, the miner keeps its accelerator in hand"
	desc = "A miner holds its kinetic accelerator and a bruise pack, the bruise pack in its active hand, its bag and pockets full. It frees a hand for a regenerative core. The accelerator stays in hand."
	job = "Shaft Miner"
	layout = list(
		"#####",
		"#B..#",
		"#####")
	kit_hands = list(/obj/item/gun/energy/kinetic_accelerator, /obj/item/stack/medical/bruise_pack)
	time_limit = 5 SECONDS
	var/obj/item/gun/energy/kinetic_accelerator/gun
	var/freed = FALSE

/datum/bot_scenario/core_keeps_the_gun/post_spawn()
	gun = locate() in bot.held_items
	if(bot.get_active_held_item() == gun)
		bot.swap_hand() //the bruise pack in the active hand, as Bailey had it
	var/obj/item/storage/backpack/pack = bot.back
	if(istype(pack))
		for(var/i in 1 to 30)
			var/obj/item/stack/cable_coil/filler = new(bot)
			if(!SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, filler, bot, TRUE))
				qdel(filler)
				break
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)

/datum/bot_scenario/core_keeps_the_gun/make_goal()
	return null

/datum/bot_scenario/core_keeps_the_gun/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!gun)
		fail_reason = "no accelerator in hand to start with"
		return BOT_GYM_FAIL
	if(!freed)
		freed = TRUE
		brain.make_room_for_item(TRUE)
	if(!(gun in bot.held_items))
		fail_reason = "the accelerator went to [bot_item_where(bot, gun)] to free the hand"
		return BOT_GYM_FAIL
	return length(bot.get_empty_held_indexes()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/core_keeps_the_gun/on_timeout()
	fail_reason = "no hand freed, holding [english_list(bot.held_items)]"
	return BOT_GYM_FAIL
