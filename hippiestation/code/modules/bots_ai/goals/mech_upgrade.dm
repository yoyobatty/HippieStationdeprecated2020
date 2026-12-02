// The Ripley's diamond drill, by way of Science (the user's ask, 2026-11-30: "miners should also try to upgrade their mechs when possible
// and/or science for upgrades"). A player who mines in the Ripley wants the diamond drill (twice the drill's speed and it takes the hard
// rock): it's a techweb node, Exosuit Diamond Drill, after Advanced Mining, and the exosuit fabricator in Robotics prints it.
//
//  - the miner, between trips and with a Ripley about, asks Science on the radio to research it (the research request, goals/science.dm),
//    once a shift
//  - once it's researched, a Roboticist prints it at the fabricator and clicks it onto the Ripley left in Robotics (the drill it picks is the
//    diamond one: bot_mech_drill(), goals/mech_pilot.dm)
//
// Entry point: the "putting a diamond drill on the Ripley" duty (Roboticist), once the node is researched; the miner's side (asking Science for it) is
// in goals/mining_mech.dm and the research request kind in goals/science.dm.

/datum/bot_brain
	/// The miner has asked Science for the diamond drill this shift.
	var/diamond_drill_asked = FALSE
	/// Not before this world.time.
	var/next_diamond_ask = 0

/// Whether the Exosuit Diamond Drill design is researched.
/proc/bot_diamond_drill_researched()
	return !!SSresearch.science_tech?.researched_designs["mech_diamond_drill"]

/// The miner's side: Science asked once a shift, while there's a Ripley on the station or down there and no diamond drill to be had
/datum/bot_brain/proc/ask_for_diamond_drill()
	if(diamond_drill_asked || bot_diamond_drill_researched() || !is_miner())
		return FALSE
	var/obj/mecha/working/ripley/R = in_mech()
	if(!R)
		for(var/obj/mecha/working/ripley/any in GLOB.mechas_list)
			if(!QDELETED(any) && (is_station_level(any.z) || is_mining_level(any.z)))
				R = any
				break
	if(!R || istype(bot_mech_drill(R), /obj/item/mecha_parts/mecha_equipment/drill/diamonddrill))
		return FALSE
	diamond_drill_asked = TRUE
	bot_log(src, "MECH: asking Science for the exosuit diamond drill")
	return call_for(/datum/bot_request_kind/research, pick(";Science, could you research the exosuit diamond drill? It's for the Ripley.", ";RnD, any chance of researching the exosuit diamond drill for the mining mech?", ";Science, can you research the exosuit diamond drill? Mining would love it."))

/// A Ripley about the station with no diamond drill on it, nobody in it, near this fabricator
/proc/bot_ripley_wanting_diamond(obj/machinery/mecha_part_fabricator/F, area/only_in)
	for(var/obj/mecha/working/ripley/R in GLOB.mechas_list)
		// Anywhere on the station: by the mining dock, back from Lavaland, more often than in Robotics (mech_up1: 4 shifts researched it
		// and nobody fitted one, the Ripleys all at the dock)
		if(QDELETED(R) || R.occupant || R.z != F.z || (only_in && get_area(R) != only_in))
			continue
		if(istype(bot_mech_drill(R), /obj/item/mecha_parts/mecha_equipment/drill/diamonddrill))
			continue
		if(length(R.equipment) >= R.max_equip)
			continue
		return R
	return null

/datum/bot_duty/ripley_diamond_drill
	name = "putting a diamond drill on the Ripley"
	jobs = list("Roboticist")
	priority = 3
	interval_min = 2 MINUTES
	interval_max = 4 MINUTES

/datum/bot_duty/ripley_diamond_drill/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || world.time < bot.ripley_blocked_until)
		return FALSE
	var/obj/machinery/mecha_part_fabricator/F = bot.find_exofab()
	if(!F || !bot_diamond_drill_researched())
		bot_log_verbose(bot, "ripley_diamond_drill: [F ? "the diamond drill isn't researched" : "no fabricator"]")
		return FALSE
	var/obj/mecha/working/ripley/R = bot_ripley_wanting_diamond(F, bot.gym_run ? get_area(bot.owner) : null)
	if(!R)
		bot_log_verbose(bot, "ripley_diamond_drill: no Ripley by [F] wanting one")
		return FALSE
	// The diamond: the fabricator draws on the ore silo, which only has it once Mining has dug some and put it through the machine.
	// None, and none lying in the lab: Mining asked on the radio, as a roboticist does (the mining request, goals/mining_requests.dm).
	var/datum/design/D = SSresearch.techweb_design_by_id("mech_diamond_drill")
	if(D && !F.check_resources(D) && !bot.mech_part_lying(/obj/item/stack/sheet/mineral/diamond))
		if(world.time >= bot.next_diamond_ask)
			bot.next_diamond_ask = world.time + 20 MINUTES
			bot_log(bot, "RIPLEY: no diamond for the Ripley's diamond drill - asking Mining")
			bot.call_for(/datum/bot_request_kind/mining, pick(";Mining, Robotics needs some diamond for the Ripley's diamond drill.", ";Miners, any diamond going? It's for your Ripley's drill.", ";Mining, could you send some diamond up to the silo? Diamond drill for the Ripley."))
		return FALSE
	var/datum/bot_goal/build_ripley/diamond_drill/G = new(F)
	G.ripley = R
	return bot.assign_goal(G)

/// The fabricator's goal, a subtype so the Ripley step's helpers (printing, fetching, a click on the mech) all serve
/datum/bot_goal/build_ripley/diamond_drill
	doing = "putting a diamond drill on the Ripley"
	/// The Ripley the drill is for.
	var/obj/mecha/working/ripley/ripley

/datum/bot_goal/build_ripley/diamond_drill/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/work_on_ripley/diamond_drill())
	return list(S)

/datum/bot_goal/build_ripley/diamond_drill/on_give_up(datum/bot_brain/bot)
	bot.ripley_blocked_until = world.time + 10 MINUTES

/datum/bot_step/work_on_ripley/diamond_drill

/datum/bot_step/work_on_ripley/diamond_drill/execute(datum/bot_brain/bot)
	var/datum/bot_goal/build_ripley/diamond_drill/G = bot.current_goal
	var/obj/machinery/mecha_part_fabricator/F = G?.target
	if(!istype(G) || QDELETED(F) || QDELETED(G.ripley) || G.ripley.occupant)
		return GOAL_STEP_FAIL
	if(++actions > 120)
		return GOAL_STEP_FAIL
	var/obj/mecha/working/ripley/R = G.ripley
	if(istype(bot_mech_drill(R), /obj/item/mecha_parts/mecha_equipment/drill/diamonddrill))
		bot_log(bot, "RIPLEY: [R] has the diamond drill on")
		bot.telemetry_event("upgrade", list("what" = "mech diamond drill", "on" = "[R]"))
		bot_tally("ripley diamond drills fitted")
		return GOAL_STEP_SUCCESS
	var/obj/item/mecha_parts/mecha_equipment/drill/diamonddrill/D = bot.find_carried_tool(/obj/item/mecha_parts/mecha_equipment/drill/diamonddrill)
	if(D)
		return use(bot, D, R) //mecha attackby(): the equipment on, if there's a slot
	D = bot.mech_part_lying(/obj/item/mecha_parts/mecha_equipment/drill/diamonddrill)
	if(D)
		return fetch(bot, new /datum/bot_goal/take_item/exact(D))
	// Researched, and the fabricator doesn't know it yet: its Sync button, which copies from an R&D console in sight after a few seconds
	if(!F.stored_research.researched_designs["mech_diamond_drill"])
		if(++waits > 6)
			bot_log(bot, "RIPLEY: [F] won't sync the diamond drill (no R&D console in sight of it?)")
			return GOAL_STEP_FAIL
		if(!bot.owner.Adjacent(F))
			return fetch(bot, new /datum/bot_goal/walk_up_to(F))
		bot.human_pause(F)
		bot.telemetry_ui_action(F, "sync with R&D servers")
		INVOKE_ASYNC(F, TYPE_PROC_REF(/obj/machinery/mecha_part_fabricator, sync))
		return again(bot, 5 SECONDS)
	return print_at_fab(bot, F, "mech_diamond_drill")
