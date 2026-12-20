// Bot gym scenarios from the 2026-11-21 bot audit, antags area.

// ---------------------------------------------------------------------------------------------
// Space vines (goals/anomalies.dm)
// ---------------------------------------------------------------------------------------------

/// A botanist with a hatchet in a hall with vines in it, as the Spacevine event leaves them: it goes along them and cuts them all back.
/// Nobody on the crew did a thing about vines before: they spread across the halls all shift.
/datum/bot_scenario/duty/vines
	name = "vines: a botanist with a hatchet cuts back the vines in the hall"
	desc = "Three space vines along the hall and a botanist with a hatchet in its bag. It cuts them all down. Nobody did anything about the Spacevine event."
	job = "Botanist"
	kit_backpack = list(/obj/item/hatchet)
	layout = list(
		"##################",
		"#B.....1...2...3.#",
		"##################")
	time_limit = 75 SECONDS
	var/list/vines = list()

/datum/bot_scenario/duty/vines/setup()
	duty_type = text2path("/datum/bot_duty/cut_vines") //by name: a build without the duty has none
	for(var/n in list("1", "2", "3"))
		var/turf/T = first_marker(n)
		if(T)
			vines += new /obj/structure/spacevine(T)
	seen_vines()

/// Somebody's seen them, as a scripted bot in a gym arena doesn't look round to.
/datum/bot_scenario/duty/vines/proc/seen_vines()
	if(!("bot_vine_reports" in GLOB.vars))
		return //a build without the sighting list
	var/list/reports = GLOB.vars["bot_vine_reports"]
	for(var/obj/structure/spacevine/V in vines)
		reports[get_area(V)] = world.time

/datum/bot_scenario/duty/vines/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/structure/spacevine/V in vines)
		if(!QDELETED(V))
			return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/duty/vines/release_run()
	for(var/obj/structure/spacevine/V in vines)
		if(!QDELETED(V))
			qdel(V)
	vines = null
	return ..()

/// A hardened vine across a one-wide corridor (it's dense), and a keen assistant with a toolbox: it cuts through.
/datum/bot_scenario/duty/vines/hardened
	name = "vines: a hardened vine across the corridor, an assistant with a toolbox cuts through"
	desc = "A hardened (dense) vine stands across a corridor and an assistant who's got a toolbox in its bag is on its way past. It cuts the vine down, a swing at a time."
	job = "Assistant"
	kit_hands = list(/obj/item/storage/toolbox/mechanical) //it doesn't fit a backpack: kit_backpack would drop it
	layout = list(
		"##########",
		"#B..1....#",
		"##########")
	time_limit = 75 SECONDS

/datum/bot_scenario/duty/vines/hardened/setup()
	..()
	for(var/obj/structure/spacevine/V in vines)
		V.density = TRUE

/datum/bot_scenario/duty/vines/hardened/post_spawn()
	..()
	brain.diligence = 0.9 //keen: not every assistant gets round to it


/// Nothing to cut with, and no business with the vines: it doesn't wander off at them and it doesn't fail.
/datum/bot_scenario/duty/vines/bare_handed
	name = "vines: a clerk with nothing to cut with leaves them be"
	desc = "A keen assistant with empty hands and an empty bag, and vines in the hall. There's nothing it can cut them with, so it goes on as it was: nothing's started, nothing's cut."
	job = "Assistant"
	kit_backpack = null
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/vines/bare_handed/post_spawn()
	..()
	brain.diligence = 0.9

/datum/bot_scenario/duty/vines/bare_handed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/structure/spacevine/V in vines)
		if(QDELETED(V))
			fail_reason = "cut a vine with nothing to cut it with"
			return BOT_GYM_FAIL
	if("[brain.current_goal?.type]" == "/datum/bot_goal/cut_vines") //by name: a build without the duty has no such type
		fail_reason = "set off for the vines with nothing to cut them with"
		return BOT_GYM_FAIL
	return world.time >= start_time + 20 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Steal objectives with a condition (objective_items.dm check_special_completion): goals/traitor.dm
// ---------------------------------------------------------------------------------------------

/// "Steal 28 moles of plasma (full tank)" asks for any tank, but it only counts with the plasma in it. The traitor's goal took the nearest
/// tank of any kind and called it done: in a generated-map batch one bagged five oxygen tanks in two minutes, and the objective stayed undone.
/datum/bot_scenario/duty/traitor/plasma_tank
	name = "traitor: after a tank of plasma it takes the full plasma tank, not the oxygen tanks nearer"
	desc = "The objective is 28 moles of plasma in a tank. Two oxygen tanks lie near, a full plasma tank further off. It takes the plasma one and none of the others."
	layout = list(
		"###############",
		"#B..O.O......P#",
		"###############")
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/traitor/plasma_tank/setup()
	for(var/turf/T in markers["O"])
		place("O", new /obj/item/tank/internals/oxygen(T))
	for(var/turf/T in markers["P"])
		place("P", new /obj/item/tank/internals/plasma/full(T))

/datum/bot_scenario/duty/traitor/plasma_tank/proc/set_plasma_objective()
	var/datum/objective/steal/S = new //fills the list of what can be asked for
	S.owner = bot.mind
	for(var/datum/objective_item/I in GLOB.possible_items)
		if(I.targetitem == /obj/item/tank)
			S.targetinfo = I
	S.steal_target = /obj/item/tank
	S.explanation_text = "Steal [S.targetinfo?.name]"
	antag.objectives += S

/datum/bot_scenario/duty/traitor/plasma_tank/post_spawn()
	..()
	set_plasma_objective()

/datum/bot_scenario/duty/traitor/plasma_tank/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/tank/T in bot.GetAllContents())
		if(!istype(T, /obj/item/tank/internals/plasma))
			fail_reason = "took [T] for a plasma objective"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// And with only oxygen tanks about, it leaves them: nothing to take, and nothing in the bag after a minute.
/datum/bot_scenario/duty/traitor/plasma_tank/none
	name = "traitor: after a tank of plasma with only oxygen tanks about it takes none of them"
	desc = "The same objective and only oxygen tanks on the floor. It doesn't pocket one and call it done."
	layout = list(
		"##########",
		"#B..O.O..#",
		"##########")
	time_limit = 40 SECONDS

/datum/bot_scenario/duty/traitor/plasma_tank/none/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/tank/T in bot.GetAllContents())
		fail_reason = "took [T] for a plasma objective"
		return BOT_GYM_FAIL
	return world.time >= start_time + 25 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// "Steal the nuclear authentication disk" and the Captain has it in a pocket (where it's kept): the traitor can't walk up to it, so it
/// takes it off them. The steal goal only went for what lay about, and a traitor with this objective did nothing about it all shift.
/datum/bot_scenario/duty/traitor/disk_off_the_captain
	name = "traitor: after the disk the Captain's carrying, with the Captain alone, it puts them down and takes it"
	desc = "The objective is the nuclear disk and the Captain has it in a pocket, alone in the room. The traitor buys a sword, kills the Captain and takes the disk off the body."
	layout = list(
		"#########",
		"#B.....V#",
		"#########")
	var/mob/living/carbon/human/captain
	var/obj/item/disk/nuclear/disk

/datum/bot_scenario/duty/traitor/disk_off_the_captain/post_spawn()
	..()
	captain = stand_in(first_marker("V"), "Cap Tain")
	captain.mind_initialize()
	captain.mind.assigned_role = "Captain"
	disk = new(get_turf(captain))
	qdel(disk.GetComponent(/datum/component/stationloving)) //it would take itself back to the station, off the gym's z-level
	captain.equip_to_slot_or_del(disk, ITEM_SLOT_LPOCKET)
	var/datum/objective/steal/S = new //fills the list of what can be asked for
	S.owner = bot.mind
	for(var/datum/objective_item/I in GLOB.possible_items)
		if(I.targetitem == /obj/item/disk/nuclear)
			S.targetinfo = I
	S.steal_target = /obj/item/disk/nuclear
	S.explanation_text = "Steal [S.targetinfo?.name]"
	antag.objectives += S

/datum/bot_scenario/duty/traitor/disk_off_the_captain/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(captain) || captain.stat != DEAD)
		return BOT_GYM_PENDING
	return brain.find_carried_tool(/obj/item/disk/nuclear) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Midround events (bot_round_type.dm)
// ---------------------------------------------------------------------------------------------

/// An event wants players aboard (space vines 10) and counted only people with a client, so a round of bots and one person never had
/// one. The bot crew count now, in a live round: this switches the count on for the one check, and off again for the other.
/datum/bot_scenario/events_count
	name = "events: the bot crew count towards an event's minimum players"
	desc = "Space vines want ten players. With one fewer than that counted and the bot crew counting, the event can run; with them not counting, it can't."
	station_wide = TRUE
	job = "Assistant" //a station job is what counts as crew
	layout = list(
		"#####",
		"#B..#",
		"#####")
	time_limit = 20 SECONDS

/datum/bot_scenario/events_count/make_goal()
	return null //it's a check, not a walk

/datum/bot_scenario/events_count/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/round_event_control/vines
	for(var/datum/round_event_control/E in SSevents.control)
		if(E.typepath == /datum/round_event/spacevine)
			vines = E
	if(!vines)
		fail_reason = "no space vine event"
		return BOT_GYM_FAIL
	var/few = vines.min_players - 1
	var/early = vines.earliest_start //events don't start for twenty minutes: not the question here
	vines.earliest_start = 0
	GLOB.vars["bot_events_count_test"] = FALSE
	var/without = vines.canSpawnEvent(few, "extended")
	GLOB.vars["bot_events_count_test"] = TRUE
	var/with = vines.canSpawnEvent(few, "extended")
	GLOB.vars["bot_events_count_test"] = null
	vines.earliest_start = early
	if(without)
		fail_reason = "ran short of players with the bots not counting"
		return BOT_GYM_FAIL
	if(!with)
		fail_reason = "the bot crew weren't counted as players"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/events_count/release_run()
	GLOB.vars["bot_events_count_test"] = null
	return ..()

// ---------------------------------------------------------------------------------------------
// A rogue vending machine (goals/anomalies.dm)
// ---------------------------------------------------------------------------------------------

/// The Brand Intelligence event's first machine has just shouted its marketing a few tiles away from an engineer. It says so on the radio and
/// smashes it with its toolbox, which ends the event. Nobody did anything about it: the machines got up as mimics and killed 17 of 33 crew.
/datum/bot_scenario/duty/rogue_machine
	name = "vending: an engineer who hears the rogue machine shout calls it in and smashes it"
	desc = "The machine the Brand Intelligence event began with shouts its marketing six tiles from an engineer with a toolbox. The engineer goes and smashes it down."
	job = "Station Engineer"
	kit_hands = list(/obj/item/storage/toolbox/mechanical)
	layout = list(
		"############",
		"#B.....M...#",
		"############")
	time_limit = 90 SECONDS
	var/obj/machinery/vending/cola/machine
	var/datum/round_event/brand_intelligence/event
	var/shouted = FALSE

/datum/bot_scenario/duty/rogue_machine/setup()
	duty_type = text2path("/datum/bot_duty/silence_machine") //by name: a build without the duty has none
	machine = new /obj/machinery/vending/cola(first_marker("M"))
	machine.shoot_inventory = TRUE
	event = new /datum/round_event/brand_intelligence(FALSE) //not running: it's only there to say which machine is the one
	event.originMachine = machine

/datum/bot_scenario/duty/rogue_machine/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!shouted && world.time >= start_time + 3 SECONDS)
		shouted = TRUE
		machine.speak("Consume!")
	return QDELETED(machine) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/rogue_machine/release_run()
	event?.kill()
	event = null
	if(!QDELETED(machine))
		qdel(machine)
	return ..()

/// An ordinary machine that shouts a slogan, as every machine does, is nobody's business.
/datum/bot_scenario/duty/rogue_machine/ordinary
	name = "vending: a machine shouting its ordinary slogan is left alone"
	desc = "The same engineer, the same machine, but it isn't the event's: it only says what vending machines say. The engineer leaves it."
	time_limit = 25 SECONDS

/datum/bot_scenario/duty/rogue_machine/ordinary/setup()
	..()
	event.originMachine = null //nothing's gone rogue

/datum/bot_scenario/duty/rogue_machine/ordinary/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!shouted && world.time >= start_time + 3 SECONDS)
		shouted = TRUE
		machine.speak("Buy something!")
	if(QDELETED(machine) || machine.obj_integrity < machine.max_integrity)
		fail_reason = "went for a machine that had done nothing"
		return BOT_GYM_FAIL
	return world.time >= start_time + 20 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A carp coming at an officer whose e-gun is on disable, as it starts: the officer's attacked, so it's the ordinary fight and not a
/// loose creature called in. A disabler does nothing to a carp: it puts the gun on kill. (Before, a hybrid taser's electrodes went at
/// vending machines that had got up as mimics, 21 shots of 31.)
/datum/bot_scenario/animal_fight
	name = "creatures: attacked by a carp with its e-gun on disable, an officer switches to kill"
	desc = "A carp that's bitten the officer, who has an energy gun on disable, stands (stunned) six tiles off. It puts the gun on its kill setting and shoots the carp dead, and puts it back on stun once that's over."
	job = "Security Officer"
	kit_backpack = list(/obj/item/gun/energy/e_gun)
	layout = list(
		"############",
		"#B.....k...#",
		"############")
	time_limit = 60 SECONDS
	var/mob/living/simple_animal/hostile/carp/carp
	var/carp_killed_at = 0

/datum/bot_scenario/animal_fight/setup()
	carp = new(first_marker("k"))
	carp.Stun(100 SECONDS, ignore_canstun = TRUE) //it stays at range: this is about what the officer shoots it with, not a scrap up close

/datum/bot_scenario/animal_fight/post_spawn()
	..()
	brain.register_security()
	brain.on_attacked(carp, "bitten") //it's been bitten: the ordinary fight, not a creature called in

/datum/bot_scenario/animal_fight/make_goal()
	return null

/datum/bot_scenario/animal_fight/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.attacker == carp)
		brain.last_hit_by_attacker = world.time //a stunned carp doesn't bite again: it's still the same fight
	if(!QDELETED(carp) && carp.stat != DEAD)
		return BOT_GYM_PENDING
	var/obj/item/gun/energy/e_gun/G = locate() in bot.GetAllContents()
	if(!G)
		fail_reason = "lost its gun"
		return BOT_GYM_FAIL
	if(!carp_killed_at)
		if(brain.is_nonlethal_shot(G.ammo_type[G.select]))
			fail_reason = "beat it down with the gun still on disable"
			return BOT_GYM_FAIL
		carp_killed_at = world.time
	//and the gun back on stun a little after, for the next time it's a person it's up against
	if(brain.is_nonlethal_shot(G.ammo_type[G.select]))
		return BOT_GYM_PASS
	if(world.time > carp_killed_at + 25 SECONDS)
		fail_reason = "left the gun on its kill setting"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/animal_fight/release_run()
	if(!QDELETED(carp))
		qdel(carp)
	return ..()

/// The Captain's dead already (somebody else got there): the disk's on the body and the traitor goes and takes it off, not stalks a corpse.
/datum/bot_scenario/duty/traitor/disk_off_the_dead_captain
	name = "traitor: the Captain's dead with the disk in a pocket, it takes it off the body"
	desc = "The objective is the nuclear disk and the Captain lies dead with it in a pocket. The traitor goes over and takes it off the body."
	layout = list(
		"#########",
		"#B.....V#",
		"#########")
	var/mob/living/carbon/human/captain
	var/obj/item/disk/nuclear/disk

/datum/bot_scenario/duty/traitor/disk_off_the_dead_captain/post_spawn()
	..()
	captain = stand_in(first_marker("V"), "Cap Tain")
	captain.mind_initialize()
	captain.mind.assigned_role = "Captain"
	disk = new(get_turf(captain))
	qdel(disk.GetComponent(/datum/component/stationloving)) //it would take itself back to the station, off the gym's z-level
	captain.equip_to_slot_or_del(disk, ITEM_SLOT_LPOCKET)
	captain.death()
	var/datum/objective/steal/S = new //fills the list of what can be asked for
	S.owner = bot.mind
	for(var/datum/objective_item/I in GLOB.possible_items)
		if(I.targetitem == /obj/item/disk/nuclear)
			S.targetinfo = I
	S.steal_target = /obj/item/disk/nuclear
	S.explanation_text = "Steal [S.targetinfo?.name]"
	antag.objectives += S

/datum/bot_scenario/duty/traitor/disk_off_the_dead_captain/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return brain.find_carried_tool(/obj/item/disk/nuclear) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The announcement said the origin's a Robust Softdrinks, and there are two of those: an engineer goes and listens at the nearer, hears nothing,
/// goes on to the other, hears it shout, and smashes it. Anybody could be a long way from the one that began it.
/datum/bot_scenario/duty/rogue_machine/search
	name = "vending: told the origin was a Robust Softdrinks, an engineer listens at the nearer of two, then the other, and smashes the one that shouts"
	desc = "Two machines of the name the announcement gave, one five tiles off and one fifteen, out of earshot of each other, in a hall wide enough to get round them. The nearer's quiet; the far one shouts every so often. The engineer goes to the near one, listens, goes on to the far one, hears it and smashes it."
	layout = list(
		"#####################",
		"#B..................#",
		"#....d..........O...#",
		"#...................#",
		"#####################")
	time_limit = 170 SECONDS
	var/obj/machinery/vending/cola/decoy
	var/next_shout = 0

/datum/bot_scenario/duty/rogue_machine/search/setup()
	duty_type = text2path("/datum/bot_duty/listen_for_rogue_machine") //by name: a build without the duty has none
	machine = new /obj/machinery/vending/cola(first_marker("O"))
	decoy = new /obj/machinery/vending/cola(first_marker("d"))
	machine.shoot_inventory = TRUE
	event = new /datum/round_event/brand_intelligence(FALSE)
	event.originMachine = machine
	if("bot_rampant_suspect" in GLOB.vars)
		GLOB.vars["bot_rampant_suspect"] = machine.name
		GLOB.vars["bot_rampant_announced_at"] = world.time

/datum/bot_scenario/duty/rogue_machine/search/post_spawn()
	..()
	var/silence = text2path("/datum/bot_duty/silence_machine")
	if(silence)
		brain.gym_duties = list(silence) //so that it can drop the listening for the smashing

/datum/bot_scenario/duty/rogue_machine/search/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time >= start_time + 5 SECONDS && world.time >= next_shout)
		next_shout = world.time + 16 SECONDS
		machine.speak("Consume!")
	return QDELETED(machine) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/rogue_machine/search/release_run()
	if(!QDELETED(decoy))
		qdel(decoy)
	if("bot_rampant_suspect" in GLOB.vars)
		GLOB.vars["bot_rampant_suspect"] = null
	return ..()

/// "Steal the hypospray": it's the Chief Medical Officer's, and the CMO has picked it up, so it isn't where the map put it and the traitor had
/// nothing to go on (it knew of what lay about, and what was where the map left it). It knows who has it, as anybody does.
/datum/bot_scenario/duty/traitor/hypospray_off_the_cmo
	name = "traitor: the Chief Medical Officer is carrying the hypospray, alone, it puts them down and takes it"
	desc = "The objective is the CMO's hypospray and the CMO has it in hand, alone in the room. The traitor buys a sword, kills them and takes it."
	layout = list(
		"#########",
		"#B.....V#",
		"#########")
	var/mob/living/carbon/human/cmo

/datum/bot_scenario/duty/traitor/hypospray_off_the_cmo/post_spawn()
	..()
	cmo = stand_in(first_marker("V"), "Chief Doc")
	cmo.mind_initialize()
	cmo.mind.assigned_role = "Chief Medical Officer"
	var/obj/item/reagent_containers/hypospray/CMO/hypo = new(get_turf(cmo))
	cmo.put_in_hands(hypo)
	set_steal_objective(/obj/item/reagent_containers/hypospray/CMO)

/datum/bot_scenario/duty/traitor/hypospray_off_the_cmo/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(cmo) || cmo.stat != DEAD)
		return BOT_GYM_PENDING
	return (locate(/obj/item/reagent_containers/hypospray/CMO) in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Rules that ask for a client, and a bot has none (goals/revolution.dm, goals/cult.dm)
// ---------------------------------------------------------------------------------------------

/// The revolution promotes a member to head revolutionary when its leaders are thin on the ground (revolution.dm update_heads()), out of the
/// ones with a client. The bot revolutionaries had none, so a revolution of bots whose leaders were killed or locked up never got new ones.
/datum/bot_scenario/rev_promotion
	name = "revolution: with its leaders gone, a bot revolutionary is promoted to head revolutionary"
	desc = "A revolution with four heads of staff aboard and no head revolutionary left, and one bot revolutionary. The revolution's check for a new leader promotes the bot."
	station_wide = TRUE
	job = "Assistant"
	layout = list(
		"##########",
		"#B..1234.#",
		"##########")
	time_limit = 30 SECONDS
	var/datum/team/revolution/team
	var/asked = FALSE

/datum/bot_scenario/rev_promotion/make_goal()
	return null

/datum/bot_scenario/rev_promotion/setup()
	var/list/roles = list("1" = "Captain", "2" = "Head of Personnel", "3" = "Chief Engineer", "4" = "Research Director")
	for(var/n in roles)
		var/mob/living/carbon/human/head = stand_in(first_marker(n), "Head [n]")
		head.mind_initialize()
		head.mind.assigned_role = roles[n]

/datum/bot_scenario/rev_promotion/post_spawn()
	..()
	team = new
	bot.mind.add_antag_datum(new /datum/antagonist/rev, team)

/datum/bot_scenario/rev_promotion/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!asked)
		asked = TRUE
		team.update_heads()
	return bot.mind.has_antag_datum(/datum/antagonist/rev/head) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/rev_promotion/release_run()
	if(team)
		qdel(team)
		team = null
	return ..()

/// The Rite of Resurrection (runes.dm raise_dead/invoke()) took a cultist with no client for an inactive one: a dead bot cultist, once
/// revived, had its body put up for the ghosts to take over, and the rite failed. A bot reads as connected.
/datum/bot_scenario/rune_revive
	name = "cult: the Rite of Resurrection on a dead bot cultist wakes it in its own body"
	desc = "A dead cultist bot on a Revive rune with the sacrifices made, and another cultist beside it invoking it. The bot's alive, and the rite's over: it isn't left waiting on a poll of the ghosts."
	station_wide = TRUE
	job = "Assistant"
	layout = list(
		"#######",
		"#BI...#",
		"#######")
	time_limit = 30 SECONDS
	var/obj/effect/rune/raise_dead/rune
	var/mob/living/carbon/human/caster
	var/asked = FALSE
	/// Dead (the rite's for it) or alive and well (it isn't)
	var/dead = TRUE

/datum/bot_scenario/rune_revive/make_goal()
	return null

/datum/bot_scenario/rune_revive/setup()
	rune = new(first_marker("B"))
	for(var/i in 1 to 6)
		GLOB.sacrificed += "gym sacrifice [i]" //the rite wants sacrifices behind it

/datum/bot_scenario/rune_revive/post_spawn()
	..()
	bot.mind.add_antag_datum(/datum/antagonist/cult)
	caster = stand_in(first_marker("I"), "Cult Caster")
	caster.mind_initialize()
	caster.mind.add_antag_datum(/datum/antagonist/cult)

/datum/bot_scenario/rune_revive/check()
	if(!asked)
		asked = TRUE
		if(dead)
			bot.death()
		rune.invoke(list(caster))
	if(rune.rune_in_use)
		fail_reason = "the rite's left waiting (on the ghosts, for a bot's body)"
		return BOT_GYM_FAIL
	if(dead && bot.stat == DEAD)
		fail_reason = "the dead bot's still dead"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/rune_revive/release_run()
	GLOB.sacrificed.Cut()
	if(rune)
		qdel(rune)
	return ..()

/// And one that's alive and well isn't an inactive cultist for the rite to take over.
/datum/bot_scenario/rune_revive/alive
	name = "cult: the Rite of Resurrection leaves a live bot cultist alone"
	desc = "A live cultist bot on a Revive rune. It's no dead or inactive cultist, so the rite finds nobody on the rune and fizzles, and doesn't put its body up for the ghosts."
	dead = FALSE

// ---------------------------------------------------------------------------------------------
// The crew against a blob: the armory, and going in together (goals/blob.dm). By name where the fix adds a var or a proc, so the
// "before" of an A/B still compiles.
// ---------------------------------------------------------------------------------------------

/// A real blob core in the arena, an overmind nobody drives, and plain blob on blob_turfs: as scenarios_blob.dm builds them.
/datum/bot_scenario/proc/gym_blob_core(turf/core_at, list/blob_turfs)
	var/mob/camera/blob/overmind = new(core_at, 0)
	overmind.hud_used = new overmind.hud_type(overmind)
	var/obj/structure/blob/core/core = new(core_at, overmind, 1)
	overmind.blob_core = core //it can pulse before the rest of this is done
	qdel(core.GetComponent(/datum/component/stationloving)) //back to the station the moment it's off it, otherwise
	core.forceMove(core_at)
	core.overmind = overmind
	overmind.placed = TRUE
	overmind.blobs_legit |= core
	core.update_icon()
	for(var/turf/T in blob_turfs)
		new /obj/structure/blob/normal(T, overmind)
	return core

/// The blob gone with the run: its overmind keeps the shuttle from being called for as long as it's about.
/datum/bot_scenario/proc/gym_blob_release(obj/structure/blob/core/core)
	var/mob/camera/blob/overmind = core?.overmind
	if(overmind)
		for(var/obj/structure/blob/B as anything in overmind.blobs_legit.Copy())
			if(istype(B))
				qdel(B)
		qdel(overmind)
	if(!QDELETED(core))
		qdel(core)

/datum/bot_scenario/duty/armory_opens/blob
	name = "security: a blob announced and no red alert, the Warden opens the armory and an officer arms up from it"
	desc = "Nobody in a nanosuit, nobody killing: a blob core the whole station's been told of. A player answer to a blob is a laser's burn, so the Warden opens the armory without red alert and an officer with no armory access of its own walks in for a laser. Before, only a suit or a killer at large got the armory opened, and the officers fought a blob with welders and a baton."
	layout = list(
		"############",
		"#B.O...Dl..#",
		"#.##########",
		"##k#########",
		"############")
	time_limit = 40 SECONDS
	var/obj/structure/blob/core/core

/datum/bot_scenario/duty/armory_opens/blob/setup()
	..()
	core = gym_blob_core(first_marker("k"))
	if("bot_announced" in core.vars)
		core.vars["bot_announced"] = TRUE

/datum/bot_scenario/duty/armory_opens/blob/post_spawn()
	var/obj/item/card/id/C = bot.get_idcard(TRUE)
	if(!C)
		C = new /obj/item/card/id(bot)
		bot.equip_to_slot_or_del(C, ITEM_SLOT_ID)
	C.access |= list(ACCESS_ARMORY, ACCESS_SECURITY, ACCESS_BRIG)
	officer = second_bot(first_marker("O"), "Officer Oakes")
	officer.mind.assigned_role = "Security Officer"
	officer.bot_brain.register_security()
	INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(set_security_level), SEC_LEVEL_GREEN) //no red alert: that's the point

/datum/bot_scenario/duty/armory_opens/blob/release_run()
	gym_blob_release(core)
	return ..()

/// Volunteers sent to a blob from different places across a big room.
/datum/bot_scenario/blob_rally
	name = "blob: volunteers gather well back from the blob and go in together"
	desc = "Three crew sent at a blob from far apart across a hall. They meet well back from its edge and go in together: whoever's nearest isn't at the blob alone, a way ahead of the rest. Before, each walked straight to the edge as soon as it was sent, and the first was in reach of it with the others half a hall behind."
	job = "Assistant"
	kit_hands = list(/obj/item/weldingtool)
	layout = list(
		"##################################################",
		"#B...............................................#",
		"#................C......C..................bbk...#",
		"#................................................#",
		"##################################################")
	time_limit = 150 SECONDS
	var/obj/structure/blob/core/core
	var/list/volunteers = list()
	var/datum/bot_blob/roll_call
	var/called = FALSE

/datum/bot_scenario/blob_rally/issue_goal()
	return //they're sent by the blob's own roll call (post_spawn)

/datum/bot_scenario/blob_rally/setup()
	var/list/blob_turfs = list()
	for(var/turf/T in markers["b"])
		blob_turfs += T
	core = gym_blob_core(first_marker("k"), blob_turfs)

/datum/bot_scenario/blob_rally/post_spawn()
	brain.nerve = 0.8
	volunteers += bot
	var/n = 0
	for(var/turf/T in markers["C"])
		n++
		var/mob/living/carbon/human/H = second_bot(T, "Volunteer [n]")
		H.put_in_hands(new /obj/item/weldingtool(H))
		volunteers += H
	roll_call = new(core.overmind)
	if("hands_off" in roll_call.vars)
		roll_call.vars["hands_off"] = TRUE //its own growing and sending is for a real round: this sends the one wave

/// The roll call, once the bot's had its first look round. Made in the arena's first tick, as every arena of a full gym's part was built,
/// it found nowhere to gather and sent all three straight in (the g58 full gym, night 2026-12-06).
/datum/bot_scenario/blob_rally/proc/call_volunteers()
	roll_call.send_volunteers()
	var/turf/spot = roll_call.rally?.spot
	log_line(spot ? "the volunteers gather at [bot_coord(spot)], [get_dist(spot, core)] tiles off the core" : "nowhere for the volunteers to gather: they go straight in")

/datum/bot_scenario/blob_rally/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!called)
		if(!brain.first_look_at)
			return BOT_GYM_PENDING
		called = TRUE
		INVOKE_ASYNC(src, PROC_REF(call_volunteers)) //its route searches yield
		return BOT_GYM_PENDING
	for(var/mob/living/carbon/human/H as anything in volunteers)
		if(QDELETED(H) || !(locate(/obj/structure/blob) in range(2, H)))
			continue
		var/together = 0
		for(var/mob/living/carbon/human/other as anything in volunteers)
			if(!QDELETED(other) && get_dist(other, H) <= 6)
				together++
		if(together >= length(volunteers))
			return BOT_GYM_PASS
		fail_reason = "[H] got to the blob with only [together] of [length(volunteers)] within six tiles of it"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/blob_rally/release_run()
	gym_blob_release(core)
	return ..()

/// With no tank full of it about, the thing to do is fill one: a plasma tank from a plasma canister, release pressure to the top. Before,
/// the goal only looked for a tank that already had 28 moles in, and the objective stayed undone for the whole shift.
/datum/bot_scenario/duty/traitor/plasma_tank/fill
	name = "traitor: after 28 moles of plasma with no full tank about it fills a plasma tank from a canister"
	desc = "The objective is 28 moles of plasma in a tank. There's a plasma tank on the floor with a few moles in it and a plasma canister across the room. The traitor takes the tank to the canister, fills it and takes it out again with the 28 moles in."
	layout = list(
		"###############",
		"#B..t.......C.#",
		"###############")
	time_limit = 120 SECONDS

/datum/bot_scenario/duty/traitor/plasma_tank/fill/setup()
	for(var/turf/T in markers["t"])
		place("t", new /obj/item/tank/internals/plasma(T))
	for(var/turf/T in markers["C"])
		place("C", new /obj/machinery/portable_atmospherics/canister/toxins(T))

/datum/bot_scenario/duty/traitor/plasma_tank/fill/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/tank/internals/plasma/T in bot.GetAllContents())
		if(T.air_contents.moles[/datum/gas/plasma] >= 28)
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Breathing in a sealed suit
// ---------------------------------------------------------------------------------------------

/// Bots in a nanosuit (helmet and mask on, tank in the suit slot) died of pure suffocation in normal air in the early batch of 2026-11-21.
/datum/bot_scenario/sealed_suit_breathes
	name = "suits: a bot in a sealed nanosuit in good air doesn't suffocate"
	desc = "The bot puts on a nanosuit (helmet, mask and tank come with it), stands about in a room with normal air for a minute, and takes no suffocation damage."
	job = "Assistant"
	layout = list(
		"#######",
		"#B....#",
		"#######")
	time_limit = 90 SECONDS
	var/next_note = 0

/datum/bot_scenario/sealed_suit_breathes/issue_goal()
	return

/datum/bot_scenario/sealed_suit_breathes/post_spawn()
	var/obj/item/storage/box/syndie_kit/nanosuit/kit = new(get_turf(bot))
	bot.put_in_hands(kit)
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, put_on_nanosuit))

/datum/bot_scenario/sealed_suit_breathes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time >= next_note)
		next_note = world.time + 5 SECONDS
		var/turf/here = get_turf(bot)
		var/datum/gas_mixture/env = here.return_air()
		var/pressure = env ? round(env.return_pressure()) : -1
		log_line("oxy [bot.getOxyLoss()], internal [bot.internal], losebreath [bot.losebreath], health [bot.health], mask [bot.wear_mask], head [bot.head], air [pressure] kPa, lungs [bot.getorganslot(ORGAN_SLOT_LUNGS)]")
	if(bot.getOxyLoss() > 10)
		fail_reason = "took [bot.getOxyLoss()] suffocation damage in a nanosuit"
		return BOT_GYM_FAIL
	return world.time >= start_time + 60 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// What a doctor does for somebody in crit who's got a mask on: it won't breathe for them through it (do_cpr()), so it comes off first.
/// The doctors' first aid skipped CPR for anybody with their mouth covered, a breath mask included, and every bot goes about with one.
/datum/bot_scenario/griefed/first_aid/masked
	name = "a doctor with no sleeper for somebody in crit in a breath mask takes the mask off and gives them CPR"
	desc = "The same suffocating patient, with a breath mask on. CPR can't be given through it, and the doctor used to leave them to it: pen and patches for wounds they hadn't got, and the patient died. It takes the mask off and breathes for them."

/datum/bot_scenario/griefed/first_aid/masked/grief()
	griefer.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(griefer), ITEM_SLOT_MASK)
	..()

/// And where the air is too thin to breathe, the same sealed gear has its valve opened. Nothing to fix (the early batch's suffocation
/// deaths in good air were crit, not internals), kept so that it stays that way.
/datum/bot_scenario/sealed_gear_valve
	name = "suits: in a sealed helmet and mask in air too thin to breathe, it opens the valve on its tank"
	desc = "An assistant in a space helmet and a breath mask, an emergency tank on the belt, and air all round too thin to breathe. It turns its internals on within seconds and takes no suffocation damage."
	job = "Assistant"
	layout = list(
		"#######",
		"#B....#",
		"#######")
	time_limit = 30 SECONDS

/datum/bot_scenario/sealed_gear_valve/issue_goal()
	return

/datum/bot_scenario/sealed_gear_valve/setup()
	for(var/turf/open/F in markers["B"] + markers["."])
		F.air.parse_gas_string("o2=6;n2=82;TEMP=293.15")
		F.update_visuals()
		SSair.add_to_active(F)

/datum/bot_scenario/sealed_gear_valve/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen(bot), ITEM_SLOT_BELT)

/datum/bot_scenario/sealed_gear_valve/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	brain.mind_air_supply() //a scripted gym bot between goals only minds a refill job's valve: this is the once-a-second call a bot in a round makes (bot_brain.dm process())
	if(bot.getOxyLoss() > 20)
		fail_reason = "took [bot.getOxyLoss()] suffocation damage in a sealed helmet and mask with a tank on it"
		return BOT_GYM_FAIL
	if(bot.internal && world.time >= start_time + 10 SECONDS)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The fill cut short (a fight, a shout, anything that pulls it off the goal): the tank's left in the canister with the valve open. It
/// goes back for it, as it does for the tank off its own back (goals/refill_internals.dm).
/datum/bot_scenario/duty/traitor/plasma_tank/fill/cut_short
	name = "traitor: a plasma fill cut short leaves the tank in the canister, and it goes back and takes it out"
	desc = "The traitor starts filling a plasma tank at the canister and is pulled off it a few seconds in. The tank is left in the canister with the valve open. It goes back, shuts the valve and takes the tank out."
	var/cut = FALSE
	var/next_retrieve = 0

/datum/bot_scenario/duty/traitor/plasma_tank/fill/cut_short/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/portable_atmospherics/canister/can = locate() in view(20, bot)
	if(!cut)
		if(can?.holding)
			cut = TRUE
			brain.drop_goals("the gym calls it off")
		return BOT_GYM_PENDING
	if(can?.holding)
		if(world.time >= next_retrieve)
			next_retrieve = world.time + 3 SECONDS
			brain.try_refill_internals_round() //what a bot between errands does every few seconds (bot_brain.dm handle_wander()), which a scripted gym bot doesn't
		return BOT_GYM_PENDING
	for(var/obj/item/tank/internals/plasma/T in bot.GetAllContents())
		if(can?.valve_open)
			fail_reason = "took the tank out and left the valve open"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// The night's full gyms (night 2026-12-05): 53 runs of other scenarios fled another arena's blob bomb through the arenas' walls, and two
// chemistry scenarios dropped their one go at the job for it.
/datum/bot_scenario/blob_bomb_next_door
	name = "gym: a bomb set by the blob in another arena isn't run from, the arenas being on one level"
	desc = "A tank bomb set by a blob eight tiles off, outside this arena, is shouted on the radio. A gym's arenas share a map level, so this one is somebody else's scenario: the bot here carries on."
	// The blanks are this scenario's reserved ground outside its arena: the bomb goes there, eight tiles east of the bot, where no other
	// arena can be
	layout = list(
		"#######    ",
		"#B....#    ",
		"#######    ")
	time_limit = 8 SECONDS
	var/obj/item/transfer_valve/bomb

/datum/bot_scenario/blob_bomb_next_door/make_goal()
	return null

/datum/bot_scenario/blob_bomb_next_door/post_spawn()
	bomb = new(locate(bot.x + 8, bot.y, bot.z))
	bot_blob_bomb_heard(bomb, null)

/datum/bot_scenario/blob_bomb_next_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("a bomb by the blob"))
		fail_reason = "ran from the bomb in another arena"
		return BOT_GYM_FAIL
	return world.time > start_time + 4 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/blob_bomb_next_door/release_run()
	QDEL_NULL(bomb)
	return ..()
