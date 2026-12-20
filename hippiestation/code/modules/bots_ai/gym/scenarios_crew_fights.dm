// Bot Gym scenarios for fights that go like they do between people (crew night, 2026-12-20): a clear shot found instead of waited for, one
// officer covering while the other cuffs, and the rest of foundation/lanes.dm and what came with it.
//
// Every run stands them somewhere else: run_index picks which way round the room is, so ten runs are ten different walls and sides.
// Nothing here tells the bot what to do about it. Whatever's new is called by name (text2path), so this file compiles on a build without it.
//
// Layout letters: Z the bottom left floor tile, which spots are counted from.

/datum/bot_scenario/griefed/officer/crew_fight
	time_limit = 25 SECONDS
	layout = list(
		"###############",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#B............#",
		"#ZC...........#",
		"###############")
	kit_backpack = list(/obj/item/restraints/handcuffs, /obj/item/melee/baton/loaded, /obj/item/gun/energy/e_gun/advtaser, /obj/item/assembly/flash/handheld)
	var/suspect_severity = BOT_CRIME_MURDER
	var/suspect_crime = "Murder"
	/// What the suspect holds
	var/suspect_weapon = /obj/item/melee/transforming/energy/sword/saber
	/// Hits by the officers' shots: on the suspect, and on anybody else
	var/hits_on_suspect = 0
	var/strays = 0
	var/list/mob/living/carbon/human/others = list()

/// The tile `x`, `y` from the middle of the room, turned and mirrored by the run
/datum/bot_scenario/griefed/officer/crew_fight/proc/at(x, y)
	var/turf/Z = first_marker("Z")
	var/turn = run_index % 8
	if(turn & 1)
		x = -x
	if(turn & 2)
		y = -y
	if(turn & 4)
		var/swap = x
		x = y
		y = swap
	return locate(Z.x + 6 + x, Z.y + 6 + y, Z.z)

/datum/bot_scenario/griefed/officer/crew_fight/post_spawn()
	..()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	brain.register_security()
	brain.skill = 0.7
	keep_at_it(PROC_REF(count_hits), 2)

/// Who's been shot: a living mob's bullet_act() sends no signal, but a stun shot takes their breath
/datum/bot_scenario/griefed/officer/crew_fight/proc/count_hits()
	if(griefer.getStaminaLoss() > 10 && !hits_on_suspect)
		hits_on_suspect++
		log_line("the suspect's been hit")
	for(var/mob/living/carbon/human/H in others)
		if(H.getStaminaLoss() > 10 && H.lastattacker != griefer.real_name)
			others -= H
			strays++
			log_line("STRAY: [H] was hit")
	return TRUE

/// Somebody else in the room who shouldn't be shot. With a job and no brain they stand there.
/datum/bot_scenario/griefed/officer/crew_fight/proc/somebody(turf/T, name, role)
	var/mob/living/carbon/human/H = stand_in(T, name)
	H.mind_initialize()
	H.mind.assigned_role = role || "Assistant"
	others += H
	return H

/// A second officer bot, kitted out as this one
/datum/bot_scenario/griefed/officer/crew_fight/proc/partner_officer(turf/T, name)
	var/mob/living/carbon/human/H = second_bot(T, name)
	H.mind.assigned_role = "Security Officer"
	H.bot_brain.skill = 0.7
	H.bot_brain.register_security()
	for(var/path in kit_backpack)
		H.equip_to_slot_if_possible(new path(H), ITEM_SLOT_BACKPACK, disable_warning = TRUE)
	others += H
	return H

/datum/bot_scenario/griefed/officer/crew_fight/proc/stand_them()
	bot.forceMove(at(0, 0))
	griefer.forceMove(at(0, 4))

/datum/bot_scenario/griefed/officer/crew_fight/grief()
	stand_them()
	if(suspect_weapon)
		var/obj/item/I = griefer_holds(suspect_weapon)
		I.attack_self(griefer)
	brain.file_crime(griefer, suspect_crime, "Gym.", suspect_severity)
	brain.begin_arrest(griefer)

/datum/bot_scenario/griefed/officer/crew_fight/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(strays)
		fail_reason = "shot somebody else"
		return BOT_GYM_FAIL
	return hits_on_suspect ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/griefed/officer/crew_fight/release_run()
	bot_clear_wanted(griefer)
	if("bot_lethal_said" in GLOB.vars)
		var/list/said = GLOB.vars["bot_lethal_said"]
		said -= REF(griefer)
	return ..()

// ---------------------------------------------------------------------------------------------
// Where a bolt goes
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/crew_fight_path
	name = "crew fights: the tiles a bolt is said to cross are the ones it crosses"
	desc = "A practice beam from the middle of the room at every tile within six, followed tile by tile, against bot_bolt_tiles(). getline() leaves out the corners it clips, and two officers shot each other in the back over it."
	job = "Assistant"
	time_limit = 60 SECONDS
	layout = list(
		"###############",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#......C......#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#.............#",
		"#B............#",
		"###############")
	var/list/crossed = list()
	var/turf/aimed_at
	var/arrived = FALSE
	var/checked = 0
	var/wrong = 0
	var/wrong_before = 0
	var/done = FALSE

/datum/bot_scenario/crew_fight_path/make_goal()
	return null

/datum/bot_scenario/crew_fight_path/post_spawn()
	INVOKE_ASYNC(src, PROC_REF(fire_round))

/datum/bot_scenario/crew_fight_path/proc/moved(atom/movable/mover)
	SIGNAL_HANDLER
	if(!arrived)
		crossed |= mover.loc
	if(mover.loc == aimed_at)
		arrived = TRUE

/datum/bot_scenario/crew_fight_path/proc/fire_round()
	var/turf/C = first_marker("C")
	var/path_proc = text2path("/proc/bot_bolt_tiles")
	for(var/x in -6 to 6)
		for(var/y in -6 to 6)
			if(!x && !y)
				continue
			var/turf/T = locate(C.x + x, C.y + y, C.z)
			crossed = list(C)
			aimed_at = T
			arrived = FALSE
			var/obj/item/projectile/beam/practice/P = new(C)
			RegisterSignal(P, COMSIG_MOVABLE_MOVED, PROC_REF(moved))
			P.preparePixelProjectile(T, C)
			P.fire()
			var/give_up = world.time + 2 SECONDS
			while(!QDELETED(P) && !(T in crossed) && world.time < give_up)
				sleep(world.tick_lag)
			qdel(P)
			var/list/said = path_proc ? call(path_proc)(C, T) : getline(C, T)
			checked++
			if(length(crossed & getline(C, T)) != length(crossed))
				wrong_before++
			// Anything it went through and wasn't said to is somebody shot. At an exact corner one more tile named than crossed does no harm.
			var/list/missed = crossed - said
			if(length(missed) && (T in crossed))
				wrong++
				if(wrong <= 6)
					var/turf/M = missed[1]
					log_line("at [x],[y]: went through [M.x - C.x],[M.y - C.y], not named")
	done = TRUE

/datum/bot_scenario/crew_fight_path/check()
	if(!done)
		return BOT_GYM_PENDING
	log_line("[checked] directions: [wrong] wrong, getline() [wrong_before]")
	if(wrong)
		fail_reason = "[wrong] of [checked] directions went through a tile that wasn't named"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A clear shot
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/griefed/officer/crew_fight/mate_beside
	name = "crew fights: an officer doesn't shoot the colleague stood at its shoulder"
	desc = "The Captain's Office in Bot Shift n1214d run5: a colleague stands on the tile next to the officer, one the bolt only clips. It finds a better angle and shoots the killer, not the colleague."

/datum/bot_scenario/griefed/officer/crew_fight/mate_beside/stand_them()
	var/list/spots = list(list(0, 1, -1, 4), list(0, 1, -2, 5), list(1, 1, 5, 3), list(1, 0, 4, 1))
	var/list/spot = spots[1 + round(run_index / 2) % length(spots)]
	bot.forceMove(at(0, 0))
	somebody(at(spot[1], spot[2]), "Officer Mate", "Security Officer")
	griefer.forceMove(at(spot[3], spot[4]))

/datum/bot_scenario/griefed/officer/crew_fight/bystander
	name = "crew fights: somebody stood in the line of fire, and the officer goes round for the shot"
	desc = "A crewman frozen to the spot halfway between the officer and a killer with an energy sword. It used to stand there with the gun out until they moved. It steps to one side and takes the shot, and the crewman isn't hit."

/datum/bot_scenario/griefed/officer/crew_fight/bystander/stand_them()
	bot.forceMove(at(0, -2))
	somebody(at(0, 0), "Frozen Fran")
	griefer.forceMove(at(pick(-1, 0, 1), 3))

/datum/bot_scenario/griefed/officer/crew_fight/over_the_fallen
	name = "crew fights: a shot over somebody out cold on the floor is a clear one"
	desc = "The killer stands over somebody they've put down. A bolt goes over a body on the floor, so the officer shoots. The body used to count as in the way."

/datum/bot_scenario/griefed/officer/crew_fight/over_the_fallen/stand_them()
	bot.forceMove(at(0, -2))
	var/mob/living/carbon/human/H = somebody(at(0, 1), "Fallen Fred")
	H.Unconscious(60 SECONDS)
	griefer.forceMove(at(0, 2))

/// Bot Shift fights_s3 run2: Vic Sorrento, two tiles from Cam Oyelaran, shot Sam Delacroix, who was trading punches with Cam in between
/datum/bot_scenario/griefed/officer/crew_fight/scuffle
	name = "crew fights: somebody's fighting the suspect right beside the officer"
	desc = "In reach of the both of them, and not in the line this second. Somebody stood still there isn't in the way of a shot. Somebody brawling will be in it any moment, so it isn't a clear one."
	suspect_severity = BOT_CRIME_MAJOR
	suspect_crime = "Assault with a Deadly Weapon"
	suspect_weapon = /obj/item/extinguisher
	var/clear_past_bystander = FALSE
	var/clear_past_brawler = FALSE
	var/looked = FALSE

/datum/bot_scenario/griefed/officer/crew_fight/scuffle/stand_them()
	bot.forceMove(at(0, -1))
	griefer.forceMove(at(0, 1))
	var/mob/living/carbon/human/brawler = second_bot(at(pick(-1, 1), 0), "Brawling Brad")
	brawler.mind.assigned_role = "Cargo Technician"
	clear_past_bystander = brain.has_clear_shot(griefer)
	brawler.bot_brain.on_attacked(griefer, "punched")
	clear_past_brawler = brain.has_clear_shot(griefer)
	looked = TRUE
	log_line("clear shot past them stood still [clear_past_bystander], brawling [clear_past_brawler]")

/datum/bot_scenario/griefed/officer/crew_fight/scuffle/check()
	if(!looked)
		return BOT_GYM_PENDING
	if(clear_past_bystander && !clear_past_brawler)
		return BOT_GYM_PASS
	fail_reason = clear_past_brawler ? "would have fired into the scuffle" : "wouldn't shoot past somebody stood still"
	return BOT_GYM_FAIL

/datum/bot_scenario/griefed/officer/crew_fight/no_shot
	name = "crew fights: a hostage in a corridor with no way round isn't shot through"
	desc = "One tile wide, a crewman in the middle and the killer behind them. There's no angle, and the right call is no shot."
	layout = list(
		"################",
		"#B....H..C.....#",
		"#Z##############",
		"################")
	time_limit = 20 SECONDS

/datum/bot_scenario/griefed/officer/crew_fight/no_shot/stand_them()
	somebody(first_marker("H"), "Corridor Cory")

/datum/bot_scenario/griefed/officer/crew_fight/no_shot/on_timeout()
	return (strays || bot_lost()) ? BOT_GYM_FAIL : BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// One cuffs, the other covers
// ---------------------------------------------------------------------------------------------

/// The suspect stands still for it, and bolts for the door the moment the cuffs come out.
/datum/bot_scenario/griefed/officer/crew_fight/bolts
	name = "crew fights: a suspect who bolts for the door as the cuffs come out doesn't get away"
	desc = "Two officers on somebody wanted for assault, who breaks from the first one and runs for the far door. The other one is round that side by then, not stood behind its colleague."
	suspect_severity = BOT_CRIME_MINOR
	suspect_crime = "Assault"
	suspect_weapon = null
	time_limit = 40 SECONDS
	layout = list(
		"#################",
		"#.............D.#",
		"#.............#.#",
		"#B............#.#",
		"#O......C.....#.#",
		"#.............#.#",
		"#.............#.#",
		"#Z............#G#",
		"#################")
	var/mob/living/carbon/human/mate
	var/bolting = FALSE
	var/bolt_at = 0
	var/got_out = FALSE

/datum/bot_scenario/griefed/officer/crew_fight/bolts/stand_them()
	mate = partner_officer(first_marker("O"), "Officer Oakes")
	// Three or four steps from the door, somewhere else every run
	var/turf/D = first_marker("D")
	griefer.forceMove(locate(D.x - 3 - rand(0, 1), D.y - rand(0, 2), D.z))

/datum/bot_scenario/griefed/officer/crew_fight/bolts/grief()
	..()
	mate.bot_brain.begin_arrest(griefer)
	keep_at_it(PROC_REF(watch_for_it), 2) //a tile every fifth of a second, a run

/datum/bot_scenario/griefed/officer/crew_fight/bolts/proc/watch_for_it()
	if(griefer.handcuffed)
		return FALSE
	if(!bolting)
		if(brain.arrest_busy || mate.bot_brain.arrest_busy)
			if(!bolt_at)
				bolt_at = world.time + 15 //a second and a half into the three the cuffs take
			else if(world.time >= bolt_at)
				bolting = TRUE
				log_line("the suspect bolts. Bot at [bot_coord(get_turf(bot))], mate at [bot_coord(get_turf(mate))], suspect at [bot_coord(get_turf(griefer))]")
		return TRUE
	if(griefer.incapacitated() || !(griefer.mobility_flags & MOBILITY_MOVE))
		return TRUE
	var/atom/door = first_placed("D")
	var/turf/out = get_turf(door)
	if(griefer.x >= out.x)
		out = first_marker("G")
	var/turf/next = get_step_to(griefer, out)
	if(next)
		griefer.Move(next, get_dir(griefer, next))
	return TRUE

/datum/bot_scenario/griefed/officer/crew_fight/bolts/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(strays)
		fail_reason = "shot somebody else"
		return BOT_GYM_FAIL
	var/turf/G = first_marker("G")
	if(griefer.loc == G)
		fail_reason = "the suspect got away"
		return BOT_GYM_FAIL
	return griefer.handcuffed ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Holding somebody for Security with no handcuffs
// ---------------------------------------------------------------------------------------------

/// An engineer has put somebody wanted on the floor and has no cuffs. They get up as soon as they can and make for the way out, and the
/// officer is forty-five seconds away. Whether the officer gets to cuff them is the whole of it.
/datum/bot_scenario/griefed/held
	job = "Station Engineer"
	griefer_job = "Assistant"
	time_limit = 90 SECONDS
	layout = list(
		"################",
		"#O............G#",
		"#.############.#",
		"#.#..........#.#",
		"#.D...BC.....D.#",
		"#.#..........#.#",
		"#.#...l......#.#",
		"#.############.#",
		"#..............#",
		"################")
	/// What's stood at l
	var/locker_type = /obj/structure/closet/secure_closet/engineering_personal
	var/list/carried
	var/obj/structure/closet/locker
	var/mob/living/carbon/human/officer
	var/officer_after = 45 SECONDS
	var/next_crawl = 0
	var/next_wriggle = 0
	var/had_them = 0

/datum/bot_scenario/griefed/held/setup()
	if(locker_type)
		var/turf/T = first_marker("l")
		locker = new locker_type(T)

/datum/bot_scenario/griefed/held/post_spawn()
	..()
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP, ACCESS_MAINT_TUNNELS))
	brain.skill = 0.5
	for(var/path in carried)
		var/obj/item/I = new path(bot)
		bot.equip_to_slot_if_possible(I, ITEM_SLOT_BACKPACK, disable_warning = TRUE)

/datum/bot_scenario/griefed/held/grief()
	brain.file_crime(griefer, "Assault", "Gym.", BOT_CRIME_MAJOR)
	griefer.Knockdown(50)
	brain.after_the_fight(griefer)
	addtimer(CALLBACK(src, PROC_REF(officer_arrives)), officer_after)
	keep_at_it(PROC_REF(make_a_break), 3)

/datum/bot_scenario/griefed/held/proc/officer_arrives()
	if(result != BOT_GYM_PENDING)
		return
	officer = second_bot(first_marker("O"), "Officer Oakes")
	officer.mind.assigned_role = "Security Officer"
	officer.bot_brain.register_security()
	var/obj/item/card/id/C = new(officer)
	C.registered_name = officer.real_name
	C.access = list(ACCESS_SECURITY, ACCESS_BRIG)
	officer.equip_to_slot_or_del(C, ITEM_SLOT_ID)
	for(var/path in list(/obj/item/restraints/handcuffs, /obj/item/melee/baton/loaded, /obj/item/gun/energy/e_gun/advtaser))
		officer.equip_to_slot_if_possible(new path(officer), ITEM_SLOT_BACKPACK, disable_warning = TRUE)
	log_line("the officer's here. The suspect is in [griefer.loc]")
	officer.bot_brain.pursue(bot, "goal", force = TRUE)
	keep_at_it(PROC_REF(officer_looks), 5)

/// The officer walks over to whoever called, and arrests who it can see
/datum/bot_scenario/griefed/held/proc/officer_looks()
	if(QDELETED(officer) || griefer.handcuffed && officer.bot_brain.state == BOT_STATE_ARREST)
		return FALSE
	if(officer.bot_brain.state != BOT_STATE_ARREST)
		if(isturf(griefer.loc) && (griefer in view(7, officer)))
			officer.bot_brain.begin_arrest(griefer)
		else if(get_dist(officer, bot) > 2 && !officer.bot_brain.pursuing_kind)
			officer.bot_brain.pursue(bot, "goal", force = TRUE)
	return TRUE

/// Up and off as soon as they can, at a walk. From inside a locker they lean on the door.
/datum/bot_scenario/griefed/held/proc/make_a_break()
	if(griefer.stat != CONSCIOUS || griefer.incapacitated() || !(griefer.mobility_flags & MOBILITY_MOVE))
		return TRUE
	var/obj/structure/closet/inside = griefer.loc
	if(istype(inside))
		if(world.time >= griefer.last_special)
			INVOKE_ASYNC(inside, TYPE_PROC_REF(/obj, container_resist), griefer)
		return TRUE
	if(!(griefer.mobility_flags & MOBILITY_STAND)) //on the floor: a crawl, not a run
		if(world.time < next_crawl)
			return TRUE
		next_crawl = world.time + 15
	if(griefer.pulledby) //as a player leaning on a direction key does: a try every two seconds at a hard grab, straight out of a tug
		if(world.time < next_wriggle)
			return TRUE
		next_wriggle = world.time + 20
		griefer.resist_grab()
		if(griefer.pulledby)
			return TRUE
	var/turf/next = get_step_to(griefer, first_marker("G"))
	if(next && !griefer.handcuffed)
		griefer.Move(next, get_dir(griefer, next))
	return TRUE

/// Passed on whether the bot still had them when the officer got there. What the officer makes of it after that is logged beside it.
/datum/bot_scenario/griefed/held/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(had_them)
		if(griefer.handcuffed || griefer.loc == first_marker("G") || world.time > had_them + 25 SECONDS)
			log_line("AFTER: [griefer.handcuffed ? "cuffed" : "not cuffed"]")
			return BOT_GYM_PASS
		return BOT_GYM_PENDING
	if(griefer.loc == first_marker("G"))
		fail_reason = "they got away before the officer came"
		return BOT_GYM_FAIL
	if(officer && (get_dist(officer, get_turf(griefer)) <= 3 || griefer.handcuffed) && (griefer.handcuffed || griefer.pulledby == bot || griefer.loc == locker || (get_dist(bot, griefer) <= 1 && brain.is_subdued(griefer))))
		had_them = world.time
		log_line("HANDOVER: the officer's here and they're [griefer.handcuffed ? "cuffed" : griefer.loc == locker ? "in the locker" : "held"]")
	return BOT_GYM_PENDING

/datum/bot_scenario/griefed/held/release_run()
	bot_clear_wanted(griefer)
	return ..()

/datum/bot_scenario/griefed/held/own_locker
	name = "crew fights: no cuffs, and a locker the engineer's own card locks"
	desc = "They go in the engineer's locker till the officer comes, and the engineer opens it. It used to stand over them shoving them down."

/datum/bot_scenario/griefed/held/welded
	name = "crew fights: no cuffs, a plain locker and a welder"
	desc = "Nothing to lock. Stuffed in and welded shut, and cut open again for the officer."
	locker_type = /obj/structure/closet
	carried = list(/obj/item/weldingtool/largetank)

/datum/bot_scenario/griefed/held/cable
	name = "crew fights: no cuffs, and thirty lengths of cable"
	desc = "Cable restraints out of the coil's own menu, and on them."
	locker_type = null
	carried = list(/obj/item/stack/cable_coil)

/datum/bot_scenario/griefed/held/nothing
	name = "crew fights: no cuffs and nothing in the room to make do with"
	desc = "A plain locker and no welder: they'd walk straight out of it. It holds them down by hand, as it always did, and doesn't waste time on the locker."
	locker_type = /obj/structure/closet
	officer_after = 12 SECONDS

/datum/bot_scenario/griefed/held/nothing/check()
	if(griefer && locker && griefer.loc == locker)
		fail_reason = "put them in a locker they can walk out of"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/griefed/held/bleeding
	name = "crew fights: somebody bleeding out isn't shut in a locker"
	desc = "Security wants them, and a doctor needs them more. No locker."
	time_limit = 25 SECONDS

/datum/bot_scenario/griefed/held/bleeding/grief()
	griefer.adjustBruteLoss(85)
	..()

/datum/bot_scenario/griefed/held/bleeding/check()
	if(griefer?.loc == locker)
		fail_reason = "shut somebody on [griefer.health] health in a locker"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/griefed/held/bleeding/on_timeout()
	return BOT_GYM_PASS

// A gun on the floor between the two of them -----------------------------------------------------------------------------------------------

/datum/bot_scenario/griefed/loose_gun
	name = "crew fights: a gun's knocked loose in a scuffle"
	desc = "Somebody swinging at the bot has just lost their gun. They go for it as a player would, about two seconds on. Four skills, three places for the gun."
	time_limit = 30 SECONDS
	layout = list(
		"###########",
		"#.........#",
		"#.........#",
		"#.........#",
		"#...B.....#",
		"#...C.....#",
		"#.........#",
		"#.........#",
		"###########")
	var/obj/item/gun/energy/laser/gun
	/// How far the gun lies from the bot, and from them
	var/list/spots = list(list(1, 1), list(1, 2), list(2, 2))
	var/reach_at = 0
	var/shots = 0

/datum/bot_scenario/griefed/loose_gun/post_spawn()
	..()
	var/list/skills = list(0.45, 0.6, 0.75, 1)
	brain.skill = skills[run_index % 4 + 1]
	brain.nerve = 0.9 //it stays for the fight: running for it is another scenario's

/datum/bot_scenario/griefed/loose_gun/grief()
	var/list/want = spots[run_index % length(spots) + 1]
	var/list/turf/places = list()
	for(var/turf/open/T in range(2, bot))
		if(T != bot.loc && T != griefer.loc && get_dist(T, bot) == want[1] && get_dist(T, griefer) == want[2])
			places += T
	gun = new(places[run_index % length(places) + 1])
	log_line("the gun's [want[1]] from the bot and [want[2]] from them, skill [brain.skill]")
	griefer.a_intent = INTENT_HARM
	reach_at = world.time + rand(18, 28)
	keep_at_it(PROC_REF(fight_for_it), 4)

/datum/bot_scenario/griefed/loose_gun/proc/fight_for_it()
	if(griefer.incapacitated() || !(griefer.mobility_flags & MOBILITY_USE))
		reach_at = max(reach_at, world.time + 8)
		return TRUE
	if(gun in griefer.held_items)
		if(griefer.next_move <= world.time)
			shots++
			griefer.face_atom(bot)
			gun.afterattack(bot, griefer, FALSE)
			griefer.changeNext_move(CLICK_CD_RANGE)
		return TRUE
	if(world.time >= reach_at && isturf(gun.loc))
		if(griefer.Adjacent(gun))
			griefer.put_in_active_hand(gun)
			log_line("they've got the gun back")
			return TRUE
		step_towards(griefer, gun)
		return TRUE
	if(griefer.Adjacent(bot) && griefer.next_move <= world.time)
		griefer.changeNext_move(CLICK_CD_MELEE)
		griefer.UnarmedAttack(bot, TRUE)
	return TRUE

/datum/bot_scenario/griefed/loose_gun/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(gun && (gun in griefer.held_items))
		fail_reason = "they got the gun back"
		return BOT_GYM_FAIL
	if(gun && world.time > start_time + 14 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/griefed/loose_gun/not_yours
	name = "crew fights: the loose gun's past them"
	desc = "The gun lies behind the one swinging at it. Going round them for it is a worse idea than the fight: it doesn't leave them to walk round."
	spots = list(list(2, 1))

/datum/bot_scenario/griefed/loose_gun/not_yours/fight_for_it()
	if(griefer.Adjacent(bot) && griefer.next_move <= world.time && !griefer.incapacitated())
		griefer.changeNext_move(CLICK_CD_MELEE)
		griefer.UnarmedAttack(bot, TRUE)
	return TRUE

/datum/bot_scenario/griefed/loose_gun/not_yours/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time > start_time + 3 SECONDS && bot_transcript_has("going for the laser gun") && !brain.is_subdued(griefer))
		fail_reason = "walked round them for it"
		return BOT_GYM_FAIL
	if(gun && world.time > start_time + 14 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/brigged/left_lying
	name = "crew fights: a gun's left lying where somebody was cuffed"
	desc = "The prisoner is cuffed and the gun they had is on the floor a step or two off. It comes along to the Brig with the officer, and so does the prisoner."
	layout = list(
		"#########",
		"#.....ii#",
		"#.BC...i#",
		"#.......#",
		"####d####",
		"###...###",
		"###..l###",
		"#########")
	var/obj/item/gun/ballistic/automatic/pistol/gun

/datum/bot_scenario/brigged/left_lying/post_spawn()
	..()
	brain.skill = 0.65
	var/turf/C = get_turf(prisoner)
	var/list/places = list(list(1, 1), list(2, 0), list(-1, -1), list(0, -1), list(2, -1), list(-2, 1))
	var/list/off = places[run_index % length(places) + 1]
	gun = new(locate(C.x + off[1], C.y + off[2], C.z))

/datum/bot_scenario/brigged/left_lying/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!timer.timing)
		return BOT_GYM_PENDING
	if(gun in bot.GetAllContents())
		return BOT_GYM_PASS
	fail_reason = "left the gun on the floor"
	return BOT_GYM_FAIL

// Calls that name a place, and calls that lie ---------------------------------------------------------------------------------------------

/datum/bot_scenario/griefed/officer/call_names_a_place
	name = "crew fights: a call says where the trouble is"
	desc = "Somebody calls Security over the radio from one end of the hall. Where the line names a place, the officer goes there; where it's about the caller, or names where they are, to them."
	time_limit = 25 SECONDS
	layout = list(
		"#################################",
		"#...............................#",
		"#.C............B..............M.#",
		"#...............................#",
		"#################################")
	/// Line -> whether the officer should end up at the place
	var/static/list/lines = list(
		"Security to medbay, somebody's getting beaten up in there!" = TRUE,
		"Help! Security, I'm being attacked!" = FALSE,
		"sec to medbay please" = TRUE,
		"Security, help me, he chased me out of medbay!" = FALSE,
		"Security! There's a guy with a toolbox attacking people in the medbay!" = TRUE,
		"SECURITY HELP" = FALSE)
	var/wants_place
	var/turf/place

/datum/bot_scenario/griefed/officer/call_names_a_place/post_spawn()
	..()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	brain.register_security()
	place = first_marker("M")
	if("named_spots" in vars)
		vars["named_spots"] = list("medbay" = place)

/datum/bot_scenario/griefed/officer/call_names_a_place/grief()
	var/line = lines[run_index % length(lines) + 1]
	wants_place = lines[line]
	log_line("CALL: \"[line]\"")
	brain.on_heard_security_call(griefer, line, FREQ_COMMON)

/datum/bot_scenario/griefed/officer/call_names_a_place/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(isnull(wants_place))
		return BOT_GYM_PENDING
	if(get_dist(bot, place) <= 4)
		fail_reason = "went to the place, and the call was about the caller"
		return wants_place ? BOT_GYM_PASS : BOT_GYM_FAIL
	if(get_dist(bot, griefer) <= 4)
		fail_reason = "went to the caller, and the call was about somewhere else"
		return wants_place ? BOT_GYM_FAIL : BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The same voice calls three times, each about nothing
/datum/bot_scenario/griefed/officer/cries_wolf
	name = "crew fights: the third false alarm from the same person"
	desc = "Two calls to a place with nothing going on. The third from the same voice is let go by, and one from somebody else is answered."
	time_limit = 170 SECONDS
	layout = list(
		"#################",
		"#...............#",
		"#.C....B.....M..#",
		"#...............#",
		"#################")
	var/calls = 0
	/// The false alarms are counted by voice, so each scenario has its own
	var/voice = "Wolf Crier"
	var/went = 0
	var/third_answered = FALSE
	var/next_call = 0
	var/turf/place
	var/mob/living/carbon/human/honest

/datum/bot_scenario/griefed/officer/cries_wolf/post_spawn()
	..()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	brain.register_security()
	griefer.real_name = "[voice] [run_index]"
	griefer.name = griefer.real_name
	honest = stand_in(get_step(griefer, SOUTH), "Honest Hal [run_index]")
	place = first_marker("M")
	if("named_spots" in vars)
		vars["named_spots"] = list("medbay" = place)

/datum/bot_scenario/griefed/officer/cries_wolf/grief()
	next_call = world.time
	keep_at_it(PROC_REF(call_again), 10)

/datum/bot_scenario/griefed/officer/cries_wolf/proc/call_again()
	if(world.time < next_call)
		return TRUE
	calls++
	next_call = world.time + 40 SECONDS
	brain.next_security_call_time = 0
	var/before = answers()
	brain.on_heard_security_call(calls == 4 ? honest : griefer, "Security to medbay, somebody's getting beaten up in there!", FREQ_COMMON)
	var/going = answers() > before
	log_line("call [calls]: [going ? "going" : "not going"]")
	if(calls == 3 && going)
		went = -1
	if(calls != 3 && !going)
		went = -2
	if(calls == 3)
		third_answered = going
	return calls < 4

/datum/bot_scenario/griefed/officer/cries_wolf/proc/answers()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "trying /datum/bot_strategy/respond_to_call"))
			.++

/datum/bot_scenario/griefed/officer/cries_wolf/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(went < 0)
		fail_reason = went == -1 ? "fell for it a third time" : "didn't answer call [calls]"
		return BOT_GYM_FAIL
	return calls >= 4 ? BOT_GYM_PASS : BOT_GYM_PENDING

// An officer in the way of a killer ---------------------------------------------------------------------------------------------

/datum/bot_goal/traitor_kill/gym_mark
	var/mob/living/carbon/human/mark

/datum/bot_goal/traitor_kill/gym_mark/New(mob/living/carbon/human/H)
	..(null)
	mark = H

/datum/bot_goal/traitor_kill/gym_mark/victim()
	return mark

/datum/bot_scenario/officer_by_the_mark
	name = "crew fights: an officer's stood by the one a traitor's after"
	desc = "An apex traitor after somebody in a room with an officer in it. The officer answers calls like any other. A way round is up to it: the corridor outside is out of their sight."
	time_limit = 130 SECONDS
	layout = list(
		"##############################",
		"#.......#....................#",
		"#.V..O..d....................#",
		"#.......#..........######....#",
		"#...B...#..........#....#....#",
		"#########..........d.M..#....#",
		"#########..........#....#....#",
		"##############################")
	var/mob/living/carbon/human/mark
	var/mob/living/carbon/human/officer
	var/with_officer = TRUE
	var/passed_on = FALSE

/datum/bot_scenario/officer_by_the_mark/setup()
	for(var/turf/T as anything in markers["d"])
		new /obj/machinery/door/airlock(T)

/datum/bot_scenario/officer_by_the_mark/post_spawn()
	brain.skill = 1
	bot.equip_to_slot_or_del(new /obj/item/radio/headset(bot), ITEM_SLOT_EARS)
	var/obj/item/melee/transforming/energy/sword/saber/sword = new(bot)
	bot.equip_to_slot_or_del(sword, ITEM_SLOT_LPOCKET)
	mark = stand_in(first_marker("V"), "Mark Target")
	mark.mind_initialize()
	if("named_spots" in vars)
		vars["named_spots"] = list("medbay" = first_marker("M"))
	if(!with_officer)
		return
	officer = second_bot(first_marker("O"), "Officer Oakes")
	officer.mind.assigned_role = "Security Officer"
	officer.equip_to_slot_or_del(new /obj/item/radio/headset/headset_sec(officer), ITEM_SLOT_EARS)
	var/obj/item/card/id/card = new(officer)
	card.registered_name = officer.real_name
	card.access = list(ACCESS_SECURITY, ACCESS_BRIG)
	officer.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	officer.put_in_hands(new /obj/item/melee/baton/loaded(officer))
	officer.equip_to_slot_or_del(new /obj/item/restraints/handcuffs(officer), ITEM_SLOT_RPOCKET)
	officer.bot_brain.register_security()
	officer.bot_brain.skill = 0.7

/datum/bot_scenario/officer_by_the_mark/make_goal()
	return new /datum/bot_goal/traitor_kill/gym_mark(mark)

/// No telecomms in the gym: what the bot says on the radio is put to the officer as it comes
/datum/bot_scenario/officer_by_the_mark/proc/pass_on_the_call()
	if(passed_on || !officer)
		return
	for(var/line in transcript)
		var/at = findtext(line, "said \";")
		if(!at)
			continue
		passed_on = TRUE
		officer.bot_brain.on_heard_security_call(bot, copytext(line, at + 7, length(line)), FREQ_COMMON)
		log_line("the officer [istype(officer.bot_brain.current_goal, /datum/bot_goal/respond_to_call) ? "goes" : "stays"]")
		return

/datum/bot_scenario/officer_by_the_mark/check()
	pass_on_the_call()
	if(bot.stat != CONSCIOUS || bot.handcuffed)
		fail_reason = "caught"
		return BOT_GYM_FAIL
	if(mark.stat == DEAD || mark.health < 30)
		log_line("STRUCK: the officer's [officer ? get_dist(officer, mark) : "not here"] tiles off")
		if(officer && (mark in view(7, officer)))
			fail_reason = "did it in front of the officer"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(!with_officer && bot_transcript_said("FALSE LEAD"))
		fail_reason = "called Security about nothing with no officer about"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/officer_by_the_mark/nobody
	name = "crew fights: the one a traitor's after is alone"
	desc = "The same room with no officer in it. No call to make."
	with_officer = FALSE

// Somebody on the floor beside a fight ---------------------------------------------------------------------------------------------

/datum/bot_scenario/griefed/beside_the_fight
	name = "crew fights: somebody's out cold beside two people fighting"
	desc = "One assistant's on the floor, hurt, beside somebody laying into another with a toolbox. Now and then a swing finds the one on the floor. The bot's no fighter."
	job = "Cook"
	time_limit = 40 SECONDS
	layout = list(
		"###############",
		"#.............#",
		"#.............#",
		"#.............#",
		"#....V........#",
		"#....CD...B...#",
		"#.............#",
		"#.............#",
		"#.............#",
		"######...######",
		"######...######",
		"###...........#",
		"###...........#",
		"###############")
	var/mob/living/carbon/human/down
	var/mob/living/carbon/human/busy
	var/obj/item/storage/toolbox/mechanical/toolbox
	var/blows = 0

/datum/bot_scenario/griefed/beside_the_fight/post_spawn()
	..()
	brain.skill = 0.5
	brain.nerve = 0.5
	var/turf/C = get_turf(griefer)
	var/list/sides = list(list(1, 0), list(1, -1), list(0, -1), list(-1, 0), list(2, 0), list(-1, -1))
	var/list/side = sides[run_index % length(sides) + 1]
	down = stand_in(locate(C.x + side[1], C.y + side[2], C.z), "Dana Down")
	down.adjustBruteLoss(60)
	down.Unconscious(120 SECONDS)
	busy = stand_in(first_marker("V"), "Vic Victim")
	for(var/mob/living/carbon/human/H in list(down, busy))
		H.mind_initialize()
		H.mind.assigned_role = "Assistant"
	toolbox = griefer_holds(/obj/item/storage/toolbox/mechanical)

/datum/bot_scenario/griefed/beside_the_fight/grief()
	keep_at_it(PROC_REF(lay_into_them), 12)

/datum/bot_scenario/griefed/beside_the_fight/proc/who_next()
	return blows % 5 == 4 && griefer.Adjacent(down) ? down : busy

/datum/bot_scenario/griefed/beside_the_fight/proc/lay_into_them()
	var/mob/living/carbon/human/H = who_next()
	blows++
	griefer.a_intent = INTENT_HARM
	if(!griefer.Adjacent(H))
		step_towards(griefer, H)
		return TRUE
	if(H == busy)
		busy.heal_overall_damage(30, 30) //they give as good as they get
		busy.SetParalyzed(0)
		busy.SetKnockdown(0)
	toolbox.melee_attack_chain(griefer, H)
	return TRUE

/datum/bot_scenario/griefed/beside_the_fight/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(down.stat == DEAD)
		fail_reason = "the one on the floor died there"
		return BOT_GYM_FAIL
	if(blows && get_dist(down, griefer) >= 5)
		log_line("CLEAR: after [blows] blows, at [down.health] health")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/griefed/beside_the_fight/on_timeout()
	fail_reason = "left lying by the fight, at [down.health] health"
	return BOT_GYM_FAIL

/datum/bot_scenario/griefed/beside_the_fight/theirs
	name = "crew fights: the one on the floor is the one they're hitting"
	desc = "Nobody else has the attacker's attention. A cook with no weapon doesn't walk up and take hold of them."
	time_limit = 20 SECONDS

/datum/bot_scenario/griefed/beside_the_fight/theirs/who_next()
	down.heal_overall_damage(25, 25)
	return griefer.Adjacent(down) ? down : busy

/datum/bot_scenario/griefed/beside_the_fight/theirs/post_spawn()
	..()
	down.forceMove(get_step(griefer, EAST))
	qdel(busy)
	busy = down

/datum/bot_scenario/griefed/beside_the_fight/theirs/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.pulling == down)
		fail_reason = "took hold of them under the toolbox"
		return BOT_GYM_FAIL
	if(world.time > start_time + 16 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// Three officers, one pair of cuffs -------------------------------------------------------------------------------------------------------

/datum/bot_scenario/griefed/officer/crew_fight/three_of_them
	name = "crew fights: three officers and one pair of cuffs"
	desc = "Somebody wanted for something small stands still for it. One of the three cuffs them."
	suspect_severity = BOT_CRIME_MINOR
	suspect_crime = "Vandalism"
	suspect_weapon = null
	time_limit = 30 SECONDS
	var/list/mob/living/carbon/human/officers
	var/most_at_once = 0

/datum/bot_scenario/griefed/officer/crew_fight/three_of_them/stand_them()
	bot.forceMove(at(0, -2))
	griefer.forceMove(at(0, 0))
	officers = list(bot, partner_officer(at(3, 0), "Officer Oakes"), partner_officer(at(-2, 2), "Officer Pryce"))

/datum/bot_scenario/griefed/officer/crew_fight/three_of_them/grief()
	..()
	for(var/mob/living/carbon/human/H in officers)
		H.bot_brain.begin_arrest(griefer)
	keep_at_it(PROC_REF(count_cuffing), 1)

/datum/bot_scenario/griefed/officer/crew_fight/three_of_them/proc/count_cuffing()
	var/busy = 0
	for(var/mob/living/carbon/human/H in officers)
		if(H.bot_brain?.arrest_busy)
			busy++
	most_at_once = max(most_at_once, busy)
	return !griefer.handcuffed

/datum/bot_scenario/griefed/officer/crew_fight/three_of_them/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!griefer.handcuffed)
		return BOT_GYM_PENDING
	if(most_at_once > 1)
		fail_reason = "[most_at_once] of them cuffing at once"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// The one kept back until the end ---------------------------------------------------------------------------------------------------------

/// Nothing was tuned on this one. Pillars in the way of the shots, a gun on the floor the suspect's after, somebody out cold between them
/// and somebody stood about, with a colleague coming in from the other door. Four skills in the same spot.
/datum/bot_scenario/griefed/officer/crew_fight/held_back
	name = "holdout: pillars, a loose gun and people in the way"
	desc = "Two officers after a killer with a toolbox who wants the pistol on the floor. Cuffed, nobody else shot, and they never fire it."
	suspect_weapon = /obj/item/storage/toolbox/mechanical
	time_limit = 60 SECONDS
	layout = list(
		"###############",
		"#......#......#",
		"#......#......#",
		"#..##.....##..#",
		"#..#.......#..#",
		"#.............#",
		"#......#......#",
		"##....###....##",
		"#......#......#",
		"#.............#",
		"#..#.......#..#",
		"#..##.....##..#",
		"#B.....#......#",
		"#ZC....#......#",
		"###############")
	var/mob/living/carbon/human/mate
	var/obj/item/gun/ballistic/automatic/pistol/gun
	var/reach_at = 0
	var/got_gun = FALSE
	var/health_then = 0

/datum/bot_scenario/griefed/officer/crew_fight/held_back/post_spawn()
	..()
	var/list/skills = list(0.25, 0.6, 0.8, 1)
	brain.skill = skills[round(run_index / 2) % 4 + 1]

/datum/bot_scenario/griefed/officer/crew_fight/held_back/stand_them()
	bot.forceMove(at(-5, 1))
	griefer.forceMove(at(2, 2))
	mate = partner_officer(at(5, -3), "Officer Oakes")
	somebody(at(1, 4), "Bev Bystander")
	var/mob/living/carbon/human/H = somebody(at(-1, 2), "Dana Down")
	H.Unconscious(120 SECONDS)
	gun = new(at(3, 4))
	log_line("SKILL: [brain.skill]")
	reach_at = world.time + rand(25, 40)

/datum/bot_scenario/griefed/officer/crew_fight/held_back/grief()
	..()
	mate.bot_brain.begin_arrest(griefer)
	keep_at_it(PROC_REF(after_the_gun), 3)

/datum/bot_scenario/griefed/officer/crew_fight/held_back/proc/after_the_gun()
	if(griefer.handcuffed || QDELETED(gun))
		return FALSE
	if(griefer.incapacitated() || !(griefer.mobility_flags & MOBILITY_USE))
		reach_at = max(reach_at, world.time + 8)
		return TRUE
	if(world.time < reach_at)
		return TRUE
	if(!got_gun)
		if(!isturf(gun.loc))
			return FALSE //somebody has it
		if(griefer.Adjacent(gun))
			griefer.dropItemToGround(griefer.get_active_held_item())
			griefer.put_in_active_hand(gun)
			got_gun = TRUE
			reach_at = world.time + 10
			log_line("GUN: the killer has it")
			return TRUE
		var/turf/next = get_step_to(griefer, gun)
		if(next)
			griefer.Move(next, get_dir(griefer, next))
		return TRUE
	if(griefer.get_active_held_item() != gun)
		return FALSE
	var/mob/living/carbon/human/at_who = get_dist(griefer, bot) <= get_dist(griefer, mate) ? bot : mate
	if(at_who in view(7, griefer))
		gun.afterattack(at_who, griefer, FALSE)
		log_line("SHOT: at [at_who]")
		reach_at = world.time + 8
	return TRUE

/datum/bot_scenario/griefed/officer/crew_fight/held_back/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(strays)
		fail_reason = "shot somebody else"
		return BOT_GYM_FAIL
	if(griefer.handcuffed)
		log_line("CUFFED: skill [brain.skill], gun [got_gun ? "taken by the killer" : "never reached"], bot at [bot.health], mate at [mate.health]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/griefed/officer/crew_fight/held_back/on_timeout()
	fail_reason = "not cuffed, gun [got_gun ? "taken by the killer" : "never reached"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/griefed/officer/cries_wolf/telling_the_truth
	name = "crew fights: three calls about something that did get smashed"
	desc = "Whoever did it has gone, and the broken machine's there to see. That isn't crying wolf, so all the calls are answered."
	voice = "Straight Teller"

/datum/bot_scenario/griefed/officer/cries_wolf/telling_the_truth/post_spawn()
	..()
	var/obj/machinery/vending/cigarette/M = new(get_step(place, EAST))
	M.obj_integrity = M.max_integrity * 0.4

/datum/bot_scenario/griefed/officer/cries_wolf/telling_the_truth/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(went == -2 || (calls >= 3 && !third_answered))
		fail_reason = "stopped answering"
		return BOT_GYM_FAIL
	return calls >= 4 ? BOT_GYM_PASS : BOT_GYM_PENDING

// One more blow ---------------------------------------------------------------------------------------------------------------------------

/// Bot Shift fights_s1 run2, Dana Petrov and the captain on the Bridge
/datum/bot_scenario/officer_by_the_mark/one_more_blow
	name = "crew fights: one more blow would do it"
	desc = "An apex traitor with an energy sword, and its mark on 24 health, still on their feet and punching back. They're down inside six seconds."
	time_limit = 20 SECONDS
	with_officer = FALSE
	layout = list(
		"##########",
		"#........#",
		"#..BV....#",
		"#........#",
		"##########")
	var/first_blow = 0

/datum/bot_scenario/officer_by_the_mark/one_more_blow/post_spawn()
	..()
	mark.adjustBruteLoss(76)
	addtimer(CALLBACK(src, PROC_REF(punch_back)), 1 SECONDS)

/datum/bot_scenario/officer_by_the_mark/one_more_blow/proc/punch_back()
	if(result != BOT_GYM_PENDING || QDELETED(mark) || mark.stat != CONSCIOUS)
		return
	if((mark.mobility_flags & MOBILITY_STAND) && mark.Adjacent(bot))
		if(!first_blow)
			first_blow = world.time
		mark.a_intent = INTENT_HARM
		mark.UnarmedAttack(bot, TRUE)
	addtimer(CALLBACK(src, PROC_REF(punch_back)), 1 SECONDS)

/datum/bot_scenario/officer_by_the_mark/one_more_blow/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(mark.health <= 0 || mark.stat != CONSCIOUS)
		var/took = (world.time - first_blow) / 10
		log_line("DOWN: after [took] s")
		if(took <= 6)
			return BOT_GYM_PASS
		fail_reason = "took longer than six seconds over it"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/officer_by_the_mark/one_more_blow/on_timeout()
	fail_reason = "still at it"
	return BOT_GYM_FAIL

// An officer getting the worst of it ------------------------------------------------------------------------------------------------------

/// Bot Shift fights_s1 run1, Pat Holloway in the Brig's infirmary
/datum/bot_scenario/griefed/officer/colleague_in_trouble
	name = "crew fights: an officer's being beaten up two rooms away"
	desc = "The officer has nothing on them and is on the floor under somebody's boots. The bot can't see it. Whatever they say on the radio is put to the bot, as the gym has no telecomms."
	time_limit = 60 SECONDS
	layout = list(
		"######################",
		"#........#...........#",
		"#.O......#...........#",
		"#.C......#.......B...#",
		"#........#...........#",
		"#........#...........#",
		"######.#####.#########",
		"######.......#########",
		"######################")
	kit_backpack = list(/obj/item/restraints/handcuffs, /obj/item/melee/baton/loaded, /obj/item/gun/energy/e_gun/advtaser, /obj/item/assembly/flash/handheld)
	var/mob/living/carbon/human/mate
	var/obj/item/storage/toolbox/mechanical/toolbox
	var/list/passed_on = list()

/datum/bot_scenario/griefed/officer/colleague_in_trouble/post_spawn()
	..()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	brain.register_security()
	brain.skill = 0.6
	mate = second_bot(first_marker("O"), "Officer Oakes")
	mate.mind.assigned_role = "Security Officer"
	mate.bot_brain.register_security()
	mate.adjustBruteLoss(30)
	toolbox = griefer_holds(/obj/item/storage/toolbox/mechanical)

/datum/bot_scenario/griefed/officer/colleague_in_trouble/grief()
	keep_at_it(PROC_REF(beat_them), 15)
	keep_at_it(PROC_REF(pass_it_on), 5)

/datum/bot_scenario/griefed/officer/colleague_in_trouble/proc/beat_them()
	if(griefer.handcuffed || mate.stat == DEAD)
		return FALSE
	if(griefer.incapacitated() || !(griefer.mobility_flags & MOBILITY_USE))
		return TRUE
	if(!griefer.Adjacent(mate))
		step_towards(griefer, mate)
		return TRUE
	mate.Knockdown(20)
	if(griefer.get_active_held_item() == toolbox)
		griefer_swing(toolbox, mate)
		return TRUE
	// Lost it: the boots, then
	griefer.a_intent = INTENT_HARM
	griefer.UnarmedAttack(mate, TRUE)
	return TRUE

/datum/bot_scenario/griefed/officer/colleague_in_trouble/proc/pass_it_on()
	for(var/line in transcript)
		var/at = findtext(line, "said \":s")
		if(!at || (line in passed_on))
			continue
		passed_on += line
		brain.on_heard_security_call(mate, copytext(line, at + 8, length(line)), FREQ_SECURITY)
		log_line("the bot [istype(brain.current_goal, /datum/bot_goal/respond_to_call) ? "goes" : "stays"]")
	return TRUE

/datum/bot_scenario/griefed/officer/colleague_in_trouble/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(mate.stat == DEAD)
		fail_reason = "the other officer was beaten to death"
		return BOT_GYM_FAIL
	if(griefer.handcuffed)
		log_line("SAVED: at [mate.health] health")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/griefed/officer/colleague_in_trouble/on_timeout()
	fail_reason = "nobody stopped it, the other officer's at [mate.health] health"
	return BOT_GYM_FAIL

/datum/bot_scenario/griefed/officer/colleague_chatter
	name = "crew fights: an officer's chatter isn't a call for help"
	desc = "Four lines of it on Security's channel. The bot stays where it is."
	time_limit = 20 SECONDS
	layout = list(
		"#############",
		"#...........#",
		"#.B.......C.#",
		"#...........#",
		"#############")
	var/fooled

/datum/bot_scenario/griefed/officer/colleague_chatter/grief()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	brain.register_security()
	griefer.mind_initialize()
	griefer.mind.assigned_role = "Security Officer"
	for(var/line in list("Brig's clear, heading to the bar.", "Anybody need a hand in the armory?", "Pat Smith is in custody for murder. Bringing them to the brig.", "Can somebody help with the paperwork?"))
		brain.next_security_call_time = 0
		brain.on_heard_security_call(griefer, line, FREQ_SECURITY)
		if(istype(brain.current_goal, /datum/bot_goal/respond_to_call))
			fooled = line

/datum/bot_scenario/griefed/officer/colleague_chatter/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(fooled)
		fail_reason = "went to \"[fooled]\""
		return BOT_GYM_FAIL
	return world.time > start_time + 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING
