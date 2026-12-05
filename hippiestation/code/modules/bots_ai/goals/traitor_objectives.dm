// Traitor objectives past killing and stealing (goals/traitor.dm).
//
//  - Download: the station's research on a technology disk. A disk comes off a protolathe (it's in every techweb from the start), and
//    the R&D console puts the research on it: the disk in, "Load Technology to Disk", the disk out. The tree has to have grown for it
//    to count, so it goes back every so often and copies it again, the way a player tops their disk up before the shuttle.
//
// Entry points: goal_for_objective() (goals/traitor.dm) hands a "download" objective to traitor_download; hijack_business() is asked by the
// evacuation duty (goals/evacuate.dm) for a hijacker aboard the shuttle, and starts the goals at the end of this file.

/// Between one copy and the next, while the station's research is still short of what the objective wants.
#define BOT_DOWNLOAD_AGAIN (8 MINUTES)
/// After a try that didn't come off: no lathe with the materials, no console it could get to.
#define BOT_DOWNLOAD_RETRY (2 MINUTES)

/// A technology disk it's carrying (in a hand, a bag or a pocket), or null.
/datum/bot_brain/proc/carried_tech_disk()
	return locate(/obj/item/disk/tech_disk) in owner.GetAllContents()

/// A protolathe that can print a technology disk right now.
/datum/bot_brain/proc/find_disk_lathe()
	var/datum/design/D = SSresearch.techweb_design_by_id("tech_disk")
	var/obj/machinery/rnd/production/protolathe/best
	var/best_dist
	for(var/obj/machinery/rnd/production/protolathe/L as anything in bot_instances_of(/obj/machinery/rnd/production/protolathe))
		if(QDELETED(L) || L.z != owner.z || L.panel_open || (L.stat & (BROKEN|NOPOWER)) || L.busy || !L.materials?.mat_container || L.materials.on_hold())
			continue
		if(gym_run && get_area(L) != get_area(owner)) //the arena next door is somebody else's
			continue
		if(L.requires_console && !L.linked_console?.stored_research?.researched_designs[D.id])
			continue
		// A department's own lathe prints only its department's designs, and the disk is Science's: in bm3_setL run3 a traitor
		// tried Engineering's protolathe fifteen times and never got a disk (user_try_print_id() turns it down)
		if(!isnull(L.allowed_department_flags) && !(D.departmental_flags & L.allowed_department_flags))
			continue
		if(!bot_lathe_can_afford(L, D, 1)) //goals/rnd_bench.dm
			continue
		var/dist = get_dist(owner, L)
		if(!best || dist < best_dist)
			best = L
			best_dist = dist
	return best

/// An R&D console on the station's research that will take a disk.
/datum/bot_brain/proc/find_download_console()
	var/obj/machinery/computer/rdconsole/best
	var/best_dist
	for(var/obj/machinery/computer/rdconsole/C as anything in bot_instances_of(/obj/machinery/computer/rdconsole))
		if(QDELETED(C) || C.z != owner.z || (C.stat & (BROKEN|NOPOWER)) || C.locked || C.stored_research != SSresearch.science_tech || C.t_disk)
			continue
		if(gym_run && get_area(C) != get_area(owner))
			continue
		var/dist = get_dist(owner, C)
		if(!best || dist < best_dist)
			best = C
			best_dist = dist
	return best

/// "Download N research nodes": a technology disk off a lathe, then the R&D console's "load technology to disk".
/datum/bot_goal/traitor_download
	doing = "on an errand"
	breaks_in = TRUE
	var/datum/objective/download/objective

/datum/bot_goal/traitor_download/New(datum/objective/download/O)
	. = ..()
	objective = O

/// No disk yet: a lathe to print one. With one: a console to put the research on it.
/datum/bot_goal/traitor_download/resolve_target(datum/bot_brain/bot)
	// No protolathe of Science's it can use: the disk's an autolathe design too (goals/assistant_lathe.dm)
	target = bot.carried_tech_disk() ? bot.find_download_console() : (bot.find_disk_lathe() || bot.find_public_autolathe(FALSE))

/// By the target: an autolathe prints the disk on its own errand; a protolathe is a walk and a print; a console is a walk and the copy.
/datum/bot_goal/traitor_download/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/traitor_download/S = new
	if(istype(target, /obj/machinery/autolathe))
		S.steps = list(new /datum/bot_step/disk_from_autolathe())
		return list(S)
	S.steps = list(new /datum/bot_step/move_to(), istype(target, /obj/machinery/computer/rdconsole) ? new /datum/bot_step/paced/copy_research() : new /datum/bot_step/paced/print_tech_disk())
	return list(S)

/// The disk off an autolathe: its own print errand, started next as a goal of its own (it fetches sheets for a dry lathe, and a goal
/// suspended for another can't suspend itself again for the sheets), and the download picked up again once the disk's on it.
/datum/bot_step/disk_from_autolathe/execute(datum/bot_brain/bot)
	if(bot.carried_tech_disk())
		return GOAL_STEP_SUCCESS
	var/obj/machinery/autolathe/L = bot.current_goal?.target
	if(!istype(L))
		return GOAL_STEP_FAIL
	var/datum/bot_goal/traitor_download/download = bot.current_goal
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_disk_print), L, istype(download) ? download.objective : null), TRUE)
	return GOAL_STEP_SUCCESS

/// An autolathe_print goal for a technology disk, which fetches its own sheets (a goal suspended for another can't suspend again). FALSE if it already has one.
/datum/bot_brain/proc/start_disk_print(obj/machinery/autolathe/L, datum/objective/download/O)
	if(QDELETED(L) || carried_tech_disk())
		return FALSE
	var/datum/bot_goal/autolathe_print/tech_disk/G = new(L, /obj/item/disk/tech_disk)
	G.objective = O
	G.lawful = FALSE
	G.breaks_in = TRUE //the only autolathe is behind Cargo's door on both maps
	G.doing = "on an errand"
	return assign_goal(G)

/// The disk print for a download objective. Given up (no way to the lathe, no sheets for it), the objective's left BOT_DOWNLOAD_RETRY, as the
/// download's own give-up leaves it: the download had "succeeded" in handing over to the print, and was taken up again at once, the same lathe,
/// the same give-up, every few seconds (Bot Shift fin1205b run10, Kai Lindqvist).
/datum/bot_goal/autolathe_print/tech_disk
	var/datum/objective/download/objective

/datum/bot_goal/autolathe_print/tech_disk/on_give_up(datum/bot_brain/bot)
	. = ..()
	if(objective)
		LAZYSET(bot.objectives_parked, objective, world.time + BOT_DOWNLOAD_RETRY)

/// After a copy at a console, the objective is left BOT_DOWNLOAD_AGAIN: the tree has to have grown before it counts for more.
/datum/bot_goal/traitor_download/on_success(datum/bot_brain/bot)
	if(istype(target, /obj/machinery/computer/rdconsole))
		LAZYSET(bot.objectives_parked, objective, world.time + BOT_DOWNLOAD_AGAIN) //disk printed: straight on to a console next time

/// Left BOT_DOWNLOAD_RETRY: no lathe with the materials, or no console it could get to.
/datum/bot_goal/traitor_download/on_give_up(datum/bot_brain/bot)
	LAZYSET(bot.objectives_parked, objective, world.time + BOT_DOWNLOAD_RETRY)

/datum/bot_strategy/traitor_download/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// The protolathe's print link for a technology disk, and the disk off its tile once it's out.
/datum/bot_step/paced/print_tech_disk
	max_clicks = 3
	var/printed = FALSE

/datum/bot_step/paced/print_tech_disk/start(datum/bot_brain/bot)
	printed = FALSE
	return bot.owner.Adjacent(bot.current_goal?.target)

/// The print link, a wait for the disk to come out, and the disk off the lathe's tile into the bag.
/datum/bot_step/paced/print_tech_disk/do_click(datum/bot_brain/bot)
	var/obj/machinery/rnd/production/protolathe/L = bot.current_goal?.target
	if(!istype(L) || QDELETED(L) || !bot.owner.Adjacent(L))
		return FALSE
	if(!printed)
		bot.human_pause(L)
		bot.owner.face_atom(L)
		bot.telemetry_ui_action(L, "print Technology Data Storage Disk")
		if(!L.user_try_print_id("tech_disk", 1))
			return FALSE
		printed = TRUE
		wait_for = 4 SECONDS //it takes a moment to come out
		return TRUE
	var/obj/item/disk/tech_disk/disk = locate() in get_turf(L)
	if(!disk)
		wait_for = 2 SECONDS
		return TRUE
	if(bot.try_pickup_target(disk))
		bot.stash_stolen(disk)
	return FALSE

/datum/bot_step/paced/print_tech_disk/finish(datum/bot_brain/bot)
	return bot.carried_tech_disk() ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// The disk in, the research onto it, the disk out and away: three clicks on the console, the way its menu has them.
/datum/bot_step/paced/copy_research
	max_clicks = 4
	var/stage = 0

/datum/bot_step/paced/copy_research/start(datum/bot_brain/bot)
	stage = 0
	return bot.owner.Adjacent(bot.current_goal?.target)

/// One click of the console's menu at a time: the disk in, "Load Technology to Disk", the disk out and into the bag (stage 0-2).
/datum/bot_step/paced/copy_research/do_click(datum/bot_brain/bot)
	var/obj/machinery/computer/rdconsole/C = bot.current_goal?.target
	if(!istype(C) || QDELETED(C) || !bot.owner.Adjacent(C) || (C.stat & (BROKEN|NOPOWER)))
		return FALSE
	bot.human_pause(C)
	bot.owner.face_atom(C)
	usr = bot.owner
	switch(stage)
		if(0)
			var/obj/item/disk/tech_disk/disk = bot.carried_tech_disk()
			if(!disk || !bot.ready_in_hand(disk))
				return FALSE
			bot.use_item_on(disk, C)
			if(C.t_disk != disk)
				return FALSE
		if(1)
			bot.telemetry_ui_action(C, "load technology to disk")
			C.Topic(null, list("copy_tech" = "1"))
		if(2)
			bot.telemetry_ui_action(C, "eject technology disk")
			var/obj/item/disk/tech_disk/disk = C.t_disk
			C.Topic(null, list("eject_tech" = "1"))
			if(disk && bot.try_pickup_target(disk))
				bot.stash_stolen(disk)
			stage++
			return FALSE
	stage++
	return TRUE

/// SUCCESS with the disk on it; the node count goes in the log and the telemetry.
/datum/bot_step/paced/copy_research/finish(datum/bot_brain/bot)
	var/obj/item/disk/tech_disk/disk = bot.carried_tech_disk()
	if(!disk)
		return GOAL_STEP_FAIL
	bot_log(bot, "copied the research: [length(disk.stored_research.researched_nodes)] nodes on the disk")
	bot.telemetry_event("download", list("nodes" = length(disk.stored_research.researched_nodes)))
	return GOAL_STEP_SUCCESS

#undef BOT_DOWNLOAD_AGAIN
#undef BOT_DOWNLOAD_RETRY

// ---------------------------------------------------------------------------------------------
// Hijack
// ---------------------------------------------------------------------------------------------
// The shuttle gets to CentCom with nobody loyal alive aboard it and out of custody (is_hijacked(), emergency.dm: the brig's red floor
// counts as custody). The traitor does its other business through the shift like anybody and boards with everybody else. Once the
// doors are about to shut it starts on whoever's aboard, nearest first, and keeps on through the flight: nobody new can get aboard by
// then, and Security on the station can't get to it.

/// How long before the shuttle leaves a hijacker starts on the people aboard.
#define BOT_HIJACK_START (45 SECONDS)

/datum/bot_brain
	/// Whether it's started on the people aboard.
	var/hijack_started = FALSE
	var/hijack_noted = FALSE

/// The hijack objective, if it has one (a traitor's).
/datum/bot_brain/proc/hijack_objective()
	var/datum/antagonist/traitor/T = owner.mind?.has_antag_datum(/datum/antagonist/traitor)
	return T && (locate(/datum/objective/hijack) in T.objectives)

/// Aboard, with the shuttle about to go or gone.
/datum/bot_brain/proc/hijack_time()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(!E || !bot_aboard_shuttle(owner) || !hijack_objective())
		return FALSE
	if(E.mode == SHUTTLE_IGNITING || E.mode == SHUTTLE_ESCAPE)
		return TRUE
	return E.mode == SHUTTLE_DOCKED && E.timeLeft(1) <= BOT_HIJACK_START

/// Everybody aboard who'd stop it counting as hijacked: loyal crew, alive, and not held in the brig.
/proc/bot_shuttle_loyalists()
	. = list()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(!E?.shuttle_areas)
		return
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.stat == DEAD || !H.mind || !E.shuttle_areas[get_area(H)] || H.mind.has_antag_datum(/datum/antagonist))
			continue
		var/turf/T = get_turf(H)
		if(istype(T, /turf/open/floor/plasteel/shuttle/red) || istype(T, /turf/open/floor/mineral/plastitanium/red/brig))
			continue
		. += H

/// From the evacuation duty, for a bot aboard (goals/evacuate.dm), which otherwise just has it sit tight.
/datum/bot_brain/proc/hijack_business()
	if(!hijack_time() || owner.incapacitated())
		return FALSE
	if(istype(current_goal, /datum/bot_goal/traitor_kill/robust/hijack))
		return TRUE
	// Its canister aboard and not alight yet (goals/hijack_plasma.dm): the fire first, under way, and the fight after
	if(hijack_canister() && bot_aboard_shuttle(hijack_canister()) && !hijack_lit)
		hijack_light_up()
		return TRUE
	var/list/aboard = bot_shuttle_loyalists()
	var/mob/living/carbon/human/nearest
	for(var/mob/living/carbon/human/H as anything in aboard)
		if(LAZYACCESS(robust_rested, WEAKREF(H)) > world.time)
			continue
		if(!nearest || get_dist(owner, H) < get_dist(owner, nearest))
			nearest = H
	if(!length(aboard))
		if(!hijack_noted)
			hijack_noted = TRUE
			log_game("BOT HIJACK: [owner.real_name] has the shuttle to itself (hijacked: [SSshuttle.emergency.is_hijacked() ? "yes" : "no"])")
		return FALSE
	if(!nearest)
		return FALSE
	if(!hijack_started)
		hijack_started = TRUE
		log_game("BOT HIJACK: [owner.real_name] starts on the shuttle, [length(aboard)] loyal aboard")
		var/obj/item/melee/transforming/energy/sword/S = find_carried_tool(/obj/item/melee/transforming/energy/sword)
		if(S && ready_in_hand(S) && !S.active)
			toggle_in_hand(S)
		say_something_hostile()
	return assign_goal(new /datum/bot_goal/traitor_kill/robust/hijack(null, nearest))

/// Going for the nearest of the loyal crew aboard once the shuttle's about to leave.
/datum/bot_goal/traitor_kill/robust/hijack
	doing = "taking the shuttle"
	// Into its own fire after them, suited and on its tank (goals/hijack_plasma.dm): batch hj7 had the hijacker turn down every one of the
	// last two for "somewhere I can't breathe and I'm not suited up", the cabin alight
	braves_bad_air = TRUE
	on_internals = TRUE

/// Rests that one 10 seconds and finds the next (hijack_business()).
/datum/bot_goal/traitor_kill/robust/hijack/on_give_up(datum/bot_brain/bot)
	if(mark_ref)
		LAZYSET(bot.robust_rested, mark_ref, world.time + 10 SECONDS) //somebody else first, then back to them
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, hijack_business)), TRUE)

/// On to the next one aboard.
/datum/bot_goal/traitor_kill/robust/hijack/on_success(datum/bot_brain/bot)
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, hijack_business)), TRUE)

#undef BOT_HIJACK_START

// ---------------------------------------------------------------------------------------------
// A plasma tank to fill for "Steal 28 moles of plasma": out of a tank dispenser
// ---------------------------------------------------------------------------------------------
// goals/anomalies.dm traitor_fill_plasma takes a plasma tank to a plasma canister and fills it. Where the tank comes from was only ever a loose
// one or one in a locker (acquire_item_type), and on the Hippie station there is none lying about: the plasma tanks are in the tank dispensers
// (Toxins', Atmospherics', Engineering's), which is where a player takes one from.

/// The nearest tank dispenser on this level with a plasma tank left in it.
/datum/bot_brain/proc/plasma_tank_dispenser()
	var/obj/structure/tank_dispenser/best
	for(var/obj/structure/tank_dispenser/D as anything in bot_instances_of(/obj/structure/tank_dispenser))
		if(QDELETED(D) || D.z != owner.z || D.plasmatanks <= 0 || istype(get_area(D), /area/shuttle/syndicate))
			continue
		if(gym_run && get_area(D) != get_area(owner))
			continue
		if(!best || get_dist(owner, D) < get_dist(owner, best))
			best = D
	return best

/// Whether there's a plasma tank to be had at all: one it's carrying, a dispenser with one in it, or a loose one, one in a locker or one in a
/// machine that it knows of (the same places the fetch looks, goals/acquire_item_type.dm).
/datum/bot_brain/proc/plasma_tank_source()
	if(carried_plasma_tank() || plasma_tank_dispenser())
		return TRUE
	for(var/obj/item/tank/internals/plasma/T as anything in bot_instances_of(/obj/item/tank/internals/plasma))
		if(gym_run && get_area(T) != get_area(owner))
			continue //the arenas share a level: another run's tank isn't this one's
		if(!QDELETED(T) && isturf(T.loc) && !T.anchored && T.z == owner.z && !on_a_shuttle_without_me(T) && knows_of(T))
			return TRUE
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet))
		if(QDELETED(C) || !isturf(C.loc) || C.z != owner.z || on_a_shuttle_without_me(C) || (C.secure && C.locked && !C.allowed(owner)))
			continue
		if(gym_run && get_area(C) != get_area(owner))
			continue
		if(knows_of_inside(C, /obj/item/tank/internals/plasma))
			return TRUE
	return length(vendors_selling(/obj/item/tank/internals/plasma)) > 0

/// Up to a dispenser and the Plasma button on its window, a plasma tank into a free hand. For the fill goal's fetch step: it goes on to the
/// canister from there.
/datum/bot_goal/plasma_from_dispenser
	breaks_in = TRUE
	doing = "getting a plasma tank"
	var/obj/structure/tank_dispenser/dispenser

/datum/bot_goal/plasma_from_dispenser/New(obj/structure/tank_dispenser/D)
	. = ..()
	dispenser = D
	target = D

/datum/bot_goal/plasma_from_dispenser/resolve_target(datum/bot_brain/bot)
	target = (QDELETED(dispenser) || dispenser.plasmatanks <= 0) ? null : dispenser

/datum/bot_goal/plasma_from_dispenser/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/plasma_from_dispenser/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(dispenser) || !H.Adjacent(dispenser))
		return GOAL_STEP_FAIL
	if(dispenser.plasmatanks <= 0)
		bot_log(bot, "[dispenser] is out of plasma tanks")
		return GOAL_STEP_FAIL
	bot.make_hand_free()
	bot.press_button(dispenser, "plasma") //tank_dispenser.dm ui_act(): the tank comes out into a hand
	var/obj/item/tank/internals/plasma/tank = locate() in H.held_items
	if(!tank)
		bot_log(bot, "nothing came out of [dispenser]")
		return GOAL_STEP_FAIL
	bot_log(bot, "took [tank] out of [dispenser]")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// The plutonium core and the supermatter sliver
// ---------------------------------------------------------------------------------------------
// Two of the steal objectives (objective_items.dm) had no bot code (the user's ruling, 2026-12-05: build them), and a traitor with one did
// nothing about it all shift: the core is in the self-destruct and the sliver in the crystal, neither lying about for traitor_steal to
// fetch. A player works them with the kit the objective puts in the bag (uplink_kits.dm, give_special_equipment()):
//  - the self-destruct in the vault (nuclearbomb.dm): the kit's screwdriver on the front panel's screws, a crowbar to the panel, a lit welder
//    through the inner plate, the crowbar to the plate, then the kit's container on the core;
//  - the supermatter crystal (supermatter.dm): the kit's scalpel scrapes a sliver off on to the crystal's tile, the kit's tongs pick it up,
//    and the tongs go into the kit's bin, which seals itself (theft_tools.dm). Nothing touches either bare-handed: the sliver dusts whoever
//    picks it up (try_pickup_target(), bot_items.dm, won't), the crystal whatever touches it.

/// What's in the kit a steal objective gave it, of exactly this type (the supermatter bin is a kind of core container too), wherever it's
/// carried: the kit's box in the bag is two deep, past find_carried_tool(). ready_in_hand() draws it out of there.
/datum/bot_brain/proc/kit_item(kit_type)
	for(var/obj/item/I in owner.GetAllContents())
		if(I.type == kit_type)
			return I
	return null

/// "Steal the plutonium core": out of the self-destruct, with the kit.
/datum/bot_goal/traitor_steal/nuke_core

/// The station's self-destruct on this level, still with its core in.
/datum/bot_goal/traitor_steal/nuke_core/resolve_target(datum/bot_brain/bot)
	target = null
	for(var/obj/machinery/nuclearbomb/selfdestruct/N in GLOB.nuke_list)
		if(QDELETED(N) || N.z != bot.owner.z || !N.core || N.deconstruction_state == NUKESTATE_CORE_REMOVED)
			continue
		if(bot.gym_run && get_area(N) != get_area(bot.owner))
			continue
		target = N
		return

/datum/bot_goal/traitor_steal/nuke_core/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/core_theft/S = new
	S.steps = list(new /datum/bot_step/fetch_tool(/obj/item/crowbar), new /datum/bot_step/fetch_tool(/obj/item/weldingtool), new /datum/bot_step/move_to(), new /datum/bot_step/paced/take_nuke_core())
	return list(S)

/datum/bot_goal/traitor_steal/nuke_core/on_success(datum/bot_brain/bot)
	bot_log(bot, "got the plutonium core")
	LAZYREMOVE(bot.objective_fails, objective)
	bot.stash_stolen(bot.kit_item(/obj/item/nuke_core_container))

/datum/bot_strategy/core_theft/is_feasible(datum/bot_brain/bot)
	return bot.kit_item(/obj/item/screwdriver/nuke) && bot.kit_item(/obj/item/nuke_core_container)

/// The self-destruct taken apart a tool at a time, as far as its core, and the core into the kit's container. Each click waits out the
/// tool's own time (use_tool(): 6 s of screws, 3 s a pry, 8 s of welding, 5 s loading).
/datum/bot_step/paced/take_nuke_core
	max_clicks = 8

/datum/bot_step/paced/take_nuke_core/start(datum/bot_brain/bot)
	var/obj/machinery/nuclearbomb/N = bot.current_goal?.target
	return istype(N) && N.core && bot.owner.Adjacent(N)

/datum/bot_step/paced/take_nuke_core/do_click(datum/bot_brain/bot)
	var/obj/machinery/nuclearbomb/N = bot.current_goal?.target
	if(QDELETED(N) || !bot.owner.Adjacent(N))
		return FALSE
	switch(N.deconstruction_state)
		if(NUKESTATE_INTACT)
			var/obj/item/screwdriver/nuke/S = bot.kit_item(/obj/item/screwdriver/nuke)
			if(!S)
				return FALSE
			bot_log(bot, "unscrewing [N]'s front panel")
			return bot.use_tool_on(S, N)
		if(NUKESTATE_UNSCREWED, NUKESTATE_WELDED)
			var/obj/item/crowbar/C = bot.find_carried_tool(/obj/item/crowbar)
			if(!C)
				return FALSE
			bot_log(bot, N.deconstruction_state == NUKESTATE_UNSCREWED ? "prying off [N]'s front panel" : "prying off [N]'s inner plate")
			return bot.use_tool_on(C, N)
		if(NUKESTATE_PANEL_REMOVED)
			var/obj/item/weldingtool/W = bot.find_carried_tool(/obj/item/weldingtool)
			if(!W || W.get_fuel() < 1)
				bot_log(bot, "no fuel in the welder for [N]'s inner plate")
				return FALSE
			bot.equip_welding_eye_protection()
			if(!W.isOn())
				bot.toggle_in_hand(W)
			if(!W.isOn())
				return FALSE
			bot_log(bot, "cutting through [N]'s inner plate")
			. = bot.use_tool_on(W, N)
			if(!QDELETED(W) && W.isOn())
				bot.toggle_in_hand(W)
			return
		if(NUKESTATE_CORE_EXPOSED)
			var/obj/item/nuke_core_container/box = bot.kit_item(/obj/item/nuke_core_container)
			if(!box || box.core)
				return FALSE
			bot_log(bot, "loading the plutonium core into [box]")
			return bot.use_tool_on(box, N)
	return FALSE

/datum/bot_step/paced/take_nuke_core/finish(datum/bot_brain/bot)
	var/obj/item/nuke_core_container/box = bot.kit_item(/obj/item/nuke_core_container)
	return box?.core ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// "A sliver of a supermatter crystal": scraped off the station's crystal with the kit.
/datum/bot_goal/traitor_steal/sliver

/// The station's crystal on this level.
/datum/bot_goal/traitor_steal/sliver/resolve_target(datum/bot_brain/bot)
	target = null
	var/obj/machinery/power/supermatter_crystal/SM = GLOB.main_supermatter_engine
	if(bot.gym_run)
		SM = locate() in get_area(bot.owner)
	if(QDELETED(SM) || SM.z != bot.owner.z || !isturf(SM.loc))
		return
	target = SM

/datum/bot_goal/traitor_steal/sliver/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/sliver_theft/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/take_sliver())
	return list(S)

/datum/bot_goal/traitor_steal/sliver/on_success(datum/bot_brain/bot)
	bot_log(bot, "got the supermatter sliver")
	LAZYREMOVE(bot.objective_fails, objective)
	bot.stash_stolen(bot.kit_item(/obj/item/nuke_core_container/supermatter))
	bot.stash_stolen(bot.kit_item(/obj/item/hemostat/supermatter))

/datum/bot_strategy/sliver_theft/is_feasible(datum/bot_brain/bot)
	var/obj/item/nuke_core_container/supermatter/bin = bot.kit_item(/obj/item/nuke_core_container/supermatter)
	var/obj/item/scalpel/supermatter/scalpel = bot.kit_item(/obj/item/scalpel/supermatter)
	return bin && !bin.sliver && bot.kit_item(/obj/item/hemostat/supermatter) && (scalpel?.usesLeft || bot.sliver_lying_by(get_turf(bot.current_goal?.target)))

/// A sliver scraped off and lying on or by the crystal's tile (a try that didn't get it into the bin).
/datum/bot_brain/proc/sliver_lying_by(turf/T)
	if(!T)
		return null
	for(var/obj/item/nuke_core/supermatter_sliver/S in range(1, T))
		if(isturf(S.loc))
			return S

/// The scalpel on the crystal (6 s), the tongs on the sliver it drops, and the tongs into the bin held in the other hand.
/datum/bot_step/paced/take_sliver
	max_clicks = 6

/datum/bot_step/paced/take_sliver/start(datum/bot_brain/bot)
	var/obj/machinery/power/supermatter_crystal/SM = bot.current_goal?.target
	return istype(SM) && bot.owner.Adjacent(SM)

/datum/bot_step/paced/take_sliver/do_click(datum/bot_brain/bot)
	var/obj/machinery/power/supermatter_crystal/SM = bot.current_goal?.target
	var/obj/item/hemostat/supermatter/tongs = bot.kit_item(/obj/item/hemostat/supermatter)
	var/obj/item/nuke_core_container/supermatter/bin = bot.kit_item(/obj/item/nuke_core_container/supermatter)
	if(QDELETED(SM) || !tongs || !bin || bin.sliver)
		return FALSE
	if(tongs.sliver)
		// The bin in one hand and the tongs in the other, as a player holds them to drop it in
		if(!(bin in bot.owner.held_items))
			if(!bot.ready_in_hand(bin))
				return FALSE
			bot.owner.swap_hand()
			bot.hand_beat()
		if(!(bin in bot.owner.held_items))
			return FALSE
		bot_log(bot, "putting the sliver in [bin]")
		return bot.use_item_on(tongs, bin)
	var/obj/item/nuke_core/supermatter_sliver/loose = bot.sliver_lying_by(get_turf(SM))
	if(loose && bot.owner.Adjacent(loose))
		bot_log(bot, "picking the sliver up with [tongs]")
		return bot.use_item_on(tongs, loose)
	var/obj/item/scalpel/supermatter/scalpel = bot.kit_item(/obj/item/scalpel/supermatter)
	if(!scalpel?.usesLeft || !bot.owner.Adjacent(SM))
		return FALSE
	bot_log(bot, "scraping a sliver off [SM]")
	return bot.use_item_on(scalpel, SM)

/datum/bot_step/paced/take_sliver/finish(datum/bot_brain/bot)
	var/obj/item/nuke_core_container/supermatter/bin = bot.kit_item(/obj/item/nuke_core_container/supermatter)
	return bin?.sliver ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
